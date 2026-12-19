open Hardcaml

module I = struct
  type 'a t =
    { clock : 'a [@bits 1]
    ; reset : 'a [@bits 1]
    ; instruction_data : 'a [@bits 32]
    ; instruction_memory_fault : 'a [@bits 1]
    ; data_read_value : 'a [@bits 32]
    ; data_address_fault : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { instruction_address : 'a [@bits 32]
    ; data_address : 'a [@bits 32]
    ; data_write_value : 'a [@bits 32]
    ; data_write_enable : 'a [@bits 1]
    ; data_read_enable : 'a [@bits 1]
    ; register_write_enable : 'a [@bits 1]
    ; register_write_address : 'a [@bits 5]
    ; register_write_data : 'a [@bits 32]
    ; illegal_instruction : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  (* These wires close the feedback paths from the datapath to its stateful
     components without making the register file depend on the CPU library. *)
  let next_address = wire 32 in
  let pc_enable = wire 1 in
  let write_address = wire 5 in
  let write_data = wire 32 in
  let write_enable = wire 1 in
  let pc =
    Mips_storage.Program_counter.create scope
      { Mips_storage.Program_counter.I.clock = i.clock
      ; reset = i.reset
      ; enable = pc_enable
      ; next_address
      }
  in
  let decoded =
    Mips_control.Instruction_decoder.create scope
      { Mips_control.Instruction_decoder.I.instruction = i.instruction_data }
  in
  let control =
    Mips_control.Main_control.create scope
      { Mips_control.Main_control.I.opcode = decoded.opcode
      ; funct = decoded.funct
      }
  in
  let registers =
    Mips_storage.Register_file.create scope
      { Mips_storage.Register_file.I.clock = i.clock
      ; reset = i.reset
      ; read_address_1 = decoded.rs
      ; read_address_2 = decoded.rt
      ; write_address
      ; write_data
      ; write_enable
      }
  in
  let extended =
    Mips_combinational.Extender.Mips_immediate.create scope
      { Mips_combinational.Extender.Mips_immediate.I.value = decoded.immediate }
  in
  let immediate =
    mux2 control.imm_zero_extend extended.zero_extended extended.sign_extended
  in
  let operand_b = mux2 control.alu_src immediate registers.read_data_2 in
  let alu_control =
    Mips_control.Alu_control.create scope
      { Mips_control.Alu_control.I.alu_op = control.alu_op
      ; opcode = decoded.opcode
      ; funct = decoded.funct
      }
  in
  let alu =
    Mips_arithmetic.Alu.create scope
      { Mips_arithmetic.Alu.I.operand_a = registers.read_data_1
      ; operand_b
      ; operation = alu_control.operation
      ; shift_amount = decoded.shamt
      }
  in
  let branch =
    Mips_control.Branch_control.create scope
      { Mips_control.Branch_control.I.branch = control.branch
      ; branch_ne = control.branch_ne
      ; equal = alu.zero
      }
  in
  let next_pc =
    Mips_control.Next_pc.create scope
      { Mips_control.Next_pc.I.pc = pc.address
      ; branch_immediate = decoded.immediate
      ; branch_taken = branch.take_branch
      ; jump = control.jump
      ; jump_reg = control.jump_reg
      ; jump_target = decoded.jump_target
      ; register_target = registers.read_data_1
      }
  in
  let unsupported = control.illegal_instruction |: alu_control.illegal_instruction in
  let memory_request = control.mem_read |: control.mem_write in
  let memory_fault = memory_request &: i.data_address_fault in
  let illegal_instruction =
    unsupported |: i.instruction_memory_fault |: memory_fault
  in
  let regular_destination = mux2 control.reg_dst decoded.rd decoded.rt in
  let destination = mux2 control.link (of_int ~width:5 31) regular_destination in
  let memory_or_alu = mux2 control.mem_to_reg i.data_read_value alu.result in
  let writeback = mux2 control.link next_pc.sequential_address memory_or_alu in
  let safe_register_write = control.reg_write &: ~:illegal_instruction in
  let safe_memory_request =
    ~:unsupported &: ~: (i.instruction_memory_fault) &: ~: (i.data_address_fault)
  in
  write_address <== destination;
  write_data <== writeback;
  write_enable <== safe_register_write;
  next_address <== next_pc.next_address;
  pc_enable <== ~:illegal_instruction;
  { O.instruction_address = pc.address
  ; data_address = alu.result
  ; data_write_value = registers.read_data_2
  ; data_write_enable = control.mem_write &: safe_memory_request
  ; data_read_enable = control.mem_read &: safe_memory_request
  ; register_write_enable = safe_register_write
  ; register_write_address = destination
  ; register_write_data = writeback
  ; illegal_instruction
  }
