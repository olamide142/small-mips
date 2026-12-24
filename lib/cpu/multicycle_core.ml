open Hardcaml

(* Multicycle implementation of the educational ISA (Chapter 15).

   One instruction is in flight at a time. A finite-state controller walks it
   through Fetch, Decode, an execute state and, where needed, a memory and a
   writeback state. Intermediate values survive between cycles in the scratch
   registers IR, Seq, A, B, BT, ALUOut and MDR, and a single ALU instance is
   reused for PC + 4, the branch target, the effective address, the branch
   comparison and the instruction's own operation.

   The architectural PC stays at the current instruction until the
   instruction retires, so a fault discovered in a later state leaves the PC,
   the register file and data memory unchanged. *)

module I = Retiring_core.I
module O = Retiring_core.O

module Phase = struct
  type t =
    | Fetch
    | Decode
    | Execute_alu
    | Execute_address
    | Execute_branch
    | Execute_jump
    | Memory_read
    | Memory_write
    | Writeback_alu
    | Writeback_load
    | Fault

  let all =
    [ Fetch; Decode; Execute_alu; Execute_address; Execute_branch; Execute_jump
    ; Memory_read; Memory_write; Writeback_alu; Writeback_load; Fault
    ]

  let code = function
    | Fetch -> 0
    | Decode -> 1
    | Execute_alu -> 2
    | Execute_address -> 3
    | Execute_branch -> 4
    | Execute_jump -> 5
    | Memory_read -> 6
    | Memory_write -> 7
    | Writeback_alu -> 8
    | Writeback_load -> 9
    | Fault -> 10

  let width = 4
end

let create (scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let spec = Reg_spec.create ~clock:i.clock ~clear:i.reset () in
  (* Controller state. *)
  let next_q = wire Phase.width in
  let q = reg spec ~enable:vdd next_q in
  let state p = of_int ~width:Phase.width (Phase.code p) in
  let is p = q ==: state p in
  (* Feedback wires for the PC, the register file and the scratch registers.
     They are driven once the controller has been elaborated. *)
  let pc_next = wire 32 in
  let pc_enable = wire 1 in
  let rf_write_address = wire 5 in
  let rf_write_data = wire 32 in
  let rf_write_enable = wire 1 in
  let ir_enable = wire 1 in
  let seq_enable = wire 1 in
  let operands_enable = wire 1 in
  let bt_enable = wire 1 in
  let alu_out_enable = wire 1 in
  let mdr_enable = wire 1 in
  let alu_result = wire 32 in
  let pc =
    Mips_storage.Program_counter.create scope
      { Mips_storage.Program_counter.I.clock = i.clock
      ; reset = i.reset
      ; enable = pc_enable
      ; next_address = pc_next
      }
  in
  let ir = reg spec ~enable:ir_enable i.instruction_data in
  let seq = reg spec ~enable:seq_enable alu_result in
  let bt = reg spec ~enable:bt_enable alu_result in
  let alu_out = reg spec ~enable:alu_out_enable alu_result in
  let mdr = reg spec ~enable:mdr_enable i.data_read_value in
  (* Everything below decodes the held instruction, never the live ROM. *)
  let decoded =
    Mips_control.Instruction_decoder.create scope
      { Mips_control.Instruction_decoder.I.instruction = ir }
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
  let registers =
    Mips_storage.Register_file.create scope
      { Mips_storage.Register_file.I.clock = i.clock
      ; reset = i.reset
      ; read_address_1 = decoded.rs
      ; read_address_2 = decoded.rt
      ; write_address = rf_write_address
      ; write_data = rf_write_data
      ; write_enable = rf_write_enable
      }
  in
  let a = reg spec ~enable:operands_enable registers.read_data_1 in
  let b = reg spec ~enable:operands_enable registers.read_data_2 in
  let extended =
    Mips_combinational.Extender.Mips_immediate.create scope
      { Mips_combinational.Extender.Mips_immediate.I.value = decoded.immediate }
  in
  let immediate =
    mux2 control.imm_zero_extend extended.zero_extended extended.sign_extended
  in
  let branch_offset = sresize (concat_msb [ decoded.immediate; zero 2 ]) 32 in
  (* Shared ALU operand selection (Section 15.6). EA, EXA and EB all use the
     instruction's own ALU-control code: memory instructions decode to ADD
     with the sign-extended immediate, branches to SUB with B. *)
  let fetching = is Fetch in
  let decoding = is Decode in
  let alu_a = mux2 fetching pc.address (mux2 decoding seq a) in
  let alu_b =
    mux2 fetching (of_int ~width:32 4)
      (mux2 decoding branch_offset (mux2 control.alu_src immediate b))
  in
  let alu_operation =
    mux2 (fetching |: decoding) (zero 4) alu_control.operation
  in
  let alu =
    Mips_arithmetic.Alu.create scope
      { Mips_arithmetic.Alu.I.operand_a = alu_a
      ; operand_b = alu_b
      ; operation = alu_operation
      ; shift_amount = decoded.shamt
      }
  in
  alu_result <== alu.result;
  let branch =
    Mips_control.Branch_control.create scope
      { Mips_control.Branch_control.I.branch = control.branch
      ; branch_ne = control.branch_ne
      ; equal = alu.zero
      }
  in
  (* Instruction classification and the Decode routing network. *)
  let is_memory = control.mem_read |: control.mem_write in
  let classified = is_memory |: control.branch |: control.jump |: control.reg_write in
  let unsupported =
    control.illegal_instruction |: alu_control.illegal_instruction |: ~:classified
  in
  let decode_route =
    mux2 unsupported (state Fault)
      (mux2 is_memory (state Execute_address)
         (mux2 control.branch (state Execute_branch)
            (mux2 control.jump (state Execute_jump) (state Execute_alu))))
  in
  let transitions =
    Phase.
      [ Fetch, mux2 i.instruction_memory_fault (state Fault) (state Decode)
      ; Decode, decode_route
      ; Execute_alu, state Writeback_alu
      ; Execute_address, mux2 control.mem_read (state Memory_read) (state Memory_write)
      ; Execute_branch, state Fetch
      ; Execute_jump, state Fetch
      ; Memory_read, mux2 i.data_address_fault (state Fault) (state Writeback_load)
      ; Memory_write, mux2 i.data_address_fault (state Fault) (state Fetch)
      ; Writeback_alu, state Fetch
      ; Writeback_load, state Fetch
      ; Fault, state Fault
      ]
  in
  next_q
  <== List.fold_right
        (fun (p, candidate) fallback -> mux2 (is p) candidate fallback)
        transitions (state Phase.Fault);
  (* Phase-qualified faults and the commit equations (Section 15.8). *)
  let legal_state = List.fold_left ( |: ) gnd (List.map is Phase.all) in
  let memory_phase = is Memory_read |: is Memory_write in
  let fault_now =
    (fetching &: i.instruction_memory_fault)
    |: (decoding &: unsupported)
    |: (memory_phase &: i.data_address_fault)
    |: ~:legal_state
  in
  let in_fault = is Fault in
  let run = ~:(i.reset) &: ~:fault_now &: ~:in_fault in
  let terminal =
    is Writeback_alu |: is Writeback_load |: is Memory_write |: is Execute_branch
    |: is Execute_jump
  in
  let retire = run &: terminal in
  let writes_register =
    is Writeback_alu |: is Writeback_load |: (is Execute_jump &: control.link)
  in
  let register_request = retire &: writes_register in
  let memory_write = retire &: is Memory_write in
  let memory_read = run &: is Memory_read in
  (* Scratch-register enables, each gated by run. *)
  ir_enable <== (run &: fetching);
  seq_enable <== (run &: fetching);
  operands_enable <== (run &: decoding);
  bt_enable <== (run &: decoding &: control.branch);
  alu_out_enable <== (run &: (is Execute_alu |: is Execute_address));
  mdr_enable <== memory_read;
  (* Next PC and register writeback selection. *)
  let jump_address = concat_msb [ select seq 31 28; decoded.jump_target; zero 2 ] in
  let jump_next = mux2 control.jump_reg a jump_address in
  let branch_next = mux2 branch.take_branch bt seq in
  let next_pc =
    mux2 (is Execute_jump) jump_next (mux2 (is Execute_branch) branch_next seq)
  in
  let regular_destination = mux2 control.reg_dst decoded.rd decoded.rt in
  let destination = mux2 control.link (of_int ~width:5 31) regular_destination in
  let writeback_value =
    mux2 (is Execute_jump) seq (mux2 (is Writeback_load) mdr alu_out)
  in
  pc_next <== next_pc;
  pc_enable <== retire;
  rf_write_address <== destination;
  rf_write_data <== writeback_value;
  rf_write_enable <== register_request;
  let architectural_register_write = register_request &: (destination <>: zero 5) in
  { O.instruction_address = pc.address
  ; data_address = alu_out
  ; data_write_value = b
  ; data_write_enable = memory_write
  ; data_read_enable = memory_read
  ; register_write_enable = register_request
  ; register_write_address = destination
  ; register_write_data = writeback_value
  ; committed_pc = pc.address
  ; retire_valid = retire
  ; retire_pc = pc.address
  ; retire_instruction = ir
  ; retire_next_pc = next_pc
  ; retire_register_write = architectural_register_write
  ; retire_register_address = destination
  ; retire_register_data = writeback_value
  ; retire_memory_read = retire &: is Writeback_load
  ; retire_memory_write = memory_write
  ; retire_memory_address = alu_out
  ; retire_memory_read_value = mdr
  ; retire_memory_write_value = b
  ; fault_valid = ~:(i.reset) &: ~:in_fault &: fault_now
  ; fault_pc = pc.address
  ; halted = in_fault
  ; illegal_instruction = fault_now |: in_fault
  ; debug_phase = q
  ; debug_load_use_stall = gnd
  ; debug_memory_stall = gnd
  ; debug_redirect = gnd
  }
