open Hardcaml
open Pipeline_interfaces

(* Five-stage, in-order, single-issue pipeline (Chapter 16).

   IF   fetches at the fetch PC (FPC) and predicts PC + 4.
   ID   decodes, reads the register file (with a WB-to-ID bypass) and turns
        unsupported words into fault tokens.
   EX   forwards operands from EX/MEM and MEM/WB, runs the ALU and resolves
        the actual next PC; a misprediction redirects FPC and flushes IF/ID
        and ID/EX (two-cycle penalty).
   MEM  validates the data address and performs loads. Stores are validated
        here but write RAM only in WB.
   WB   is the single retirement point: register writes, RAM writes and the
        committed PC (CPC) change only here, in program order. A faulting
        token reaching WB stops the machine precisely.

   One controller derives mutually exclusive modes in priority order (Section
   16.11): reset, halted, WB fault, data-port conflict, EX redirect, load-use
   interlock, normal advance. *)

module I = Retiring_core.I
module O = Retiring_core.O

let create (scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let spec = Reg_spec.create ~clock:i.clock ~clear:i.reset () in
  let reg_with_wires width =
    let d = wire width in
    let enable = wire 1 in
    reg spec ~enable d, d, enable
  in
  let four = of_int ~width:32 4 in
  (* Architectural and control state. *)
  let fpc, fpc_d, fpc_enable = reg_with_wires 32 in
  let cpc, cpc_d, cpc_enable = reg_with_wires 32 in
  let halted, halted_d, halted_enable = reg_with_wires 1 in
  let saved_fault_pc, saved_fault_pc_d, saved_fault_pc_enable = reg_with_wires 32 in
  (* Pipeline registers: one valid bit plus a payload bundle per stage. *)
  let f_valid, f_valid_d, f_valid_enable = reg_with_wires 1 in
  let f_d = If_id.Of_signal.wires () in
  let f_enable = wire 1 in
  let f = If_id.Of_signal.reg ~enable:f_enable spec f_d in
  let e_valid, e_valid_d, e_valid_enable = reg_with_wires 1 in
  let e_d = Id_ex.Of_signal.wires () in
  let e_enable = wire 1 in
  let e = Id_ex.Of_signal.reg ~enable:e_enable spec e_d in
  let e_rs_value, e_rs_value_d, e_operands_enable = reg_with_wires 32 in
  let e_rt_value_d = wire 32 in
  let e_rt_value = reg spec ~enable:e_operands_enable e_rt_value_d in
  let m_valid, m_valid_d, m_valid_enable = reg_with_wires 1 in
  let m_d = Ex_mem.Of_signal.wires () in
  let m_enable = wire 1 in
  let m = Ex_mem.Of_signal.reg ~enable:m_enable spec m_d in
  let w_valid, w_valid_d, w_valid_enable = reg_with_wires 1 in
  let w_d = Mem_wb.Of_signal.wires () in
  let w_enable = wire 1 in
  let w = Mem_wb.Of_signal.reg ~enable:w_enable spec w_d in
  (* ---------------------------------------------------------------- WB *)
  let active = ~:(i.reset) &: ~:halted in
  let wb_fault = w_valid &: w.fault in
  let retire_valid = active &: w_valid &: ~:(w.fault) in
  let register_write_enable = retire_valid &: w.reg_write &: (w.dest <>: zero 5) in
  let data_write_enable = retire_valid &: w.store in
  let wb_producer =
    Pipeline_hazards.producer ~valid:w_valid ~fault:w.fault ~reg_write:w.reg_write
      ~dest:w.dest
  in
  (* ---------------------------------------------------------------- ID *)
  let decoded =
    Mips_control.Instruction_decoder.create scope
      { Mips_control.Instruction_decoder.I.instruction = f.instruction }
  in
  let control =
    Mips_control.Main_control.create scope
      { Mips_control.Main_control.I.opcode = decoded.opcode; funct = decoded.funct }
  in
  let alu_control =
    Mips_control.Alu_control.create scope
      { Mips_control.Alu_control.I.alu_op = control.alu_op
      ; opcode = decoded.opcode
      ; funct = decoded.funct
      }
  in
  let usage =
    Mips_control.Source_usage.create scope
      { Mips_control.Source_usage.I.opcode = decoded.opcode; funct = decoded.funct }
  in
  let registers =
    Mips_storage.Register_file.create scope
      { Mips_storage.Register_file.I.clock = i.clock
      ; reset = i.reset
      ; read_address_1 = decoded.rs
      ; read_address_2 = decoded.rt
      ; write_address = w.dest
      ; write_data = w.writeback_value
      ; write_enable = register_write_enable
      }
  in
  let id_operand source register_value =
    Pipeline_hazards.decode_bypass ~source ~register_value
      ~write_enable:register_write_enable ~write_address:w.dest
      ~write_data:w.writeback_value
  in
  let id_rs_value = id_operand decoded.rs registers.read_data_1 in
  let id_rt_value = id_operand decoded.rt registers.read_data_2 in
  let extended =
    Mips_combinational.Extender.Mips_immediate.create scope
      { Mips_combinational.Extender.Mips_immediate.I.value = decoded.immediate }
  in
  let classified =
    control.mem_read |: control.mem_write |: control.branch |: control.jump
    |: control.reg_write
  in
  let id_fault =
    f.fault |: control.illegal_instruction |: alu_control.illegal_instruction
    |: ~:classified
  in
  let regular_destination = mux2 control.reg_dst decoded.rd decoded.rt in
  let id_bundle =
    { Id_ex.fault = id_fault
    ; pc = f.pc
    ; pc4 = f.pc4
    ; instruction = f.instruction
    ; rs = decoded.rs
    ; rt = decoded.rt
    ; uses_rs = usage.uses_rs
    ; uses_rt = usage.uses_rt
    ; dest = mux2 control.link (of_int ~width:5 31) regular_destination
    ; reg_write = control.reg_write
    ; alu_operation = alu_control.operation
    ; alu_src = control.alu_src
    ; immediate =
        mux2 control.imm_zero_extend extended.zero_extended extended.sign_extended
    ; shamt = decoded.shamt
    ; branch = control.branch
    ; branch_ne = control.branch_ne
    ; jump = control.jump
    ; jump_reg = control.jump_reg
    ; link = control.link
    ; branch_immediate = decoded.immediate
    ; jump_target = decoded.jump_target
    ; mem_read = control.mem_read
    ; mem_write = control.mem_write
    }
  in
  (* ---------------------------------------------------------------- EX *)
  let mem_producer =
    Pipeline_hazards.producer ~valid:m_valid ~fault:m.fault ~reg_write:m.reg_write
      ~dest:m.dest
  in
  let forward source original =
    Pipeline_hazards.bypass_operand ~source ~original ~mem_producer ~mem_dest:m.dest
      ~mem_is_load:m.mem_read ~mem_value:m.ex_value ~wb_producer ~wb_dest:w.dest
      ~wb_value:w.writeback_value
  in
  let a_forward, _a_unavailable = forward e.rs e_rs_value in
  let b_forward, _b_unavailable = forward e.rt e_rt_value in
  let alu =
    Mips_arithmetic.Alu.create scope
      { Mips_arithmetic.Alu.I.operand_a = a_forward
      ; operand_b = mux2 e.alu_src e.immediate b_forward
      ; operation = e.alu_operation
      ; shift_amount = e.shamt
      }
  in
  let branch =
    Mips_control.Branch_control.create scope
      { Mips_control.Branch_control.I.branch = e.branch
      ; branch_ne = e.branch_ne
      ; equal = alu.zero
      }
  in
  let next_pc =
    Mips_control.Next_pc.create scope
      { Mips_control.Next_pc.I.pc = e.pc
      ; branch_immediate = e.branch_immediate
      ; branch_taken = branch.take_branch
      ; jump = e.jump
      ; jump_reg = e.jump_reg
      ; jump_target = e.jump_target
      ; register_target = a_forward
      }
  in
  let actual_next_pc = next_pc.next_address in
  let redirect_candidate = e_valid &: ~:(e.fault) &: (actual_next_pc <>: e.pc4) in
  let ex_bundle =
    { Ex_mem.fault = e.fault
    ; pc = e.pc
    ; instruction = e.instruction
    ; next_pc = actual_next_pc
    ; dest = e.dest
    ; reg_write = e.reg_write
    ; ex_value = mux2 e.link e.pc4 alu.result
    ; mem_read = e.mem_read
    ; mem_write = e.mem_write
    ; address = alu.result
    ; store_data = b_forward
    }
  in
  let stall_load_use =
    Pipeline_hazards.load_use ~ex_valid:e_valid ~ex_fault:e.fault
      ~ex_mem_read:e.mem_read ~ex_reg_write:e.reg_write ~ex_dest:e.dest
      ~id_valid:f_valid ~id_fault ~id_rs:decoded.rs ~id_rt:decoded.rt
      ~uses_rs:usage.uses_rs ~uses_rt:usage.uses_rt
  in
  (* --------------------------------------------------------------- MEM *)
  (* A retiring WB store owns the single data-memory port. *)
  let wb_store = active &: w_valid &: ~:(w.fault) &: w.store in
  let mem_access = m_valid &: ~:(m.fault) &: (m.mem_read |: m.mem_write) in
  let stall_mem = wb_store &: mem_access in
  let data_address = mux2 wb_store w.address m.address in
  let mem_owns_port = ~:wb_store in
  let mem_fault = mem_access &: mem_owns_port &: i.data_address_fault in
  let mem_bundle =
    { Mem_wb.fault = m.fault |: mem_fault
    ; pc = m.pc
    ; instruction = m.instruction
    ; next_pc = m.next_pc
    ; dest = m.dest
    ; reg_write = m.reg_write
    ; writeback_value = mux2 m.mem_read i.data_read_value m.ex_value
    ; load = m.mem_read
    ; store = m.mem_write
    ; address = m.address
    ; read_value = i.data_read_value
    ; store_data = m.store_data
    }
  in
  (* -------------------------------------------------------- controller *)
  let trap = active &: wb_fault in
  let live = active &: ~:wb_fault in
  let memory_hold = live &: stall_mem in
  let can_advance_ex = live &: ~:stall_mem in
  let redirect = can_advance_ex &: redirect_candidate in
  let decode_hold = can_advance_ex &: ~:redirect_candidate &: stall_load_use in
  let normal = can_advance_ex &: ~:redirect_candidate &: ~:stall_load_use in
  let data_read_enable =
    live &: mem_owns_port &: m_valid &: ~:(m.fault) &: m.mem_read
    &: ~:(i.data_address_fault)
  in
  (* Fetch PC. *)
  fpc_enable <== (trap |: redirect |: normal);
  fpc_d <== mux2 trap w.pc (mux2 redirect actual_next_pc (fpc +: four));
  (* IF/ID: hold on a memory conflict or load-use interlock; clear on a
     redirect, a trap or while halted; otherwise capture the fetch. *)
  f_valid_enable <== ~:(memory_hold |: decode_hold);
  f_valid_d <== normal;
  f_enable <== normal;
  If_id.Of_signal.( <== ) f_d
    { If_id.fault = i.instruction_memory_fault
    ; pc = fpc
    ; instruction = i.instruction_data
    ; pc4 = fpc +: four
    };
  (* ID/EX: hold (and refresh operands) on a memory conflict; insert a bubble
     on a load-use interlock; clear on a redirect or trap. *)
  e_valid_enable <== ~:memory_hold;
  e_valid_d <== (normal &: f_valid);
  e_enable <== normal;
  Id_ex.Of_signal.( <== ) e_d id_bundle;
  e_operands_enable <== (normal |: memory_hold);
  let refresh source fresh held =
    mux2 normal fresh
      (Pipeline_hazards.decode_bypass ~source ~register_value:held
         ~write_enable:register_write_enable ~write_address:w.dest
         ~write_data:w.writeback_value)
  in
  e_rs_value_d <== refresh e.rs id_rs_value e_rs_value;
  e_rt_value_d <== refresh e.rt id_rt_value e_rt_value;
  (* EX/MEM: hold on a memory conflict; otherwise transfer EX. *)
  m_valid_enable <== ~:memory_hold;
  m_valid_d <== (can_advance_ex &: e_valid);
  m_enable <== can_advance_ex;
  Ex_mem.Of_signal.( <== ) m_d ex_bundle;
  (* MEM/WB: a bubble on a memory conflict, so the retiring store drains. *)
  w_valid_enable <== vdd;
  w_valid_d <== (can_advance_ex &: m_valid);
  w_enable <== can_advance_ex;
  Mem_wb.Of_signal.( <== ) w_d mem_bundle;
  (* Committed PC, sticky halt and saved fault address. *)
  cpc_enable <== retire_valid;
  cpc_d <== w.next_pc;
  halted_enable <== trap;
  halted_d <== vdd;
  saved_fault_pc_enable <== trap;
  saved_fault_pc_d <== w.pc;
  { O.instruction_address = fpc
  ; data_address
  ; data_write_value = w.store_data
  ; data_write_enable
  ; data_read_enable
  ; register_write_enable
  ; register_write_address = w.dest
  ; register_write_data = w.writeback_value
  ; committed_pc = cpc
  ; retire_valid
  ; retire_pc = w.pc
  ; retire_instruction = w.instruction
  ; retire_next_pc = w.next_pc
  ; retire_register_write = register_write_enable
  ; retire_register_address = w.dest
  ; retire_register_data = w.writeback_value
  ; retire_memory_read = retire_valid &: w.load
  ; retire_memory_write = data_write_enable
  ; retire_memory_address = w.address
  ; retire_memory_read_value = w.read_value
  ; retire_memory_write_value = w.store_data
  ; fault_valid = trap
  ; fault_pc = mux2 trap w.pc saved_fault_pc
  ; halted
  ; illegal_instruction = trap |: halted
  ; debug_phase = zero 4
  ; debug_load_use_stall = decode_hold
  ; debug_memory_stall = memory_hold
  ; debug_redirect = redirect
  }
