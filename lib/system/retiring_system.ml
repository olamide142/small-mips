open Hardcaml

(* Connects a core with the retirement interface (multicycle or pipelined) to
   the same combinational-read instruction ROM and register-based data RAM
   used by the single-cycle [System]. *)

module type Program = Mips_memory.Instruction_rom.Contents
module type Memory = Mips_memory.Data_memory.Configuration

module Make (Core : Mips_cpu.Retiring_core.S) (Program : Program) (Memory : Memory) =
struct
  module Instruction_rom = Mips_memory.Instruction_rom.Make (Program)
  module Data_memory = Mips_memory.Data_memory.Make (Memory)

  module I = struct
    type 'a t = { clock : 'a [@bits 1]; reset : 'a [@bits 1] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { fetch_address : 'a [@bits 32]
      ; instruction : 'a [@bits 32]
      ; instruction_fault : 'a [@bits 1]
      ; data_address : 'a [@bits 32]
      ; data_write_value : 'a [@bits 32]
      ; data_write_enable : 'a [@bits 1]
      ; data_read_enable : 'a [@bits 1]
      ; data_read_value : 'a [@bits 32]
      ; data_address_fault : 'a [@bits 1]
      ; register_write_enable : 'a [@bits 1]
      ; register_write_address : 'a [@bits 5]
      ; register_write_data : 'a [@bits 32]
      ; committed_pc : 'a [@bits 32]
      ; retire_valid : 'a [@bits 1]
      ; retire_pc : 'a [@bits 32]
      ; retire_instruction : 'a [@bits 32]
      ; retire_next_pc : 'a [@bits 32]
      ; retire_register_write : 'a [@bits 1]
      ; retire_register_address : 'a [@bits 5]
      ; retire_register_data : 'a [@bits 32]
      ; retire_memory_read : 'a [@bits 1]
      ; retire_memory_write : 'a [@bits 1]
      ; retire_memory_address : 'a [@bits 32]
      ; retire_memory_read_value : 'a [@bits 32]
      ; retire_memory_write_value : 'a [@bits 32]
      ; fault_valid : 'a [@bits 1]
      ; fault_pc : 'a [@bits 32]
      ; halted : 'a [@bits 1]
      ; illegal_instruction : 'a [@bits 1]
      ; debug_phase : 'a [@bits 4]
      ; debug_load_use_stall : 'a [@bits 1]
      ; debug_memory_stall : 'a [@bits 1]
      ; debug_redirect : 'a [@bits 1]
      }
    [@@deriving hardcaml]
  end

  let create (scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let open Signal in
    let instruction = wire 32 in
    let instruction_fault = wire 1 in
    let data_read_value = wire 32 in
    let data_address_fault = wire 1 in
    let core =
      Core.create scope
        { Mips_cpu.Retiring_core.I.clock = i.clock
        ; reset = i.reset
        ; instruction_data = instruction
        ; instruction_memory_fault = instruction_fault
        ; data_read_value
        ; data_address_fault
        }
    in
    let rom =
      Instruction_rom.create scope { Instruction_rom.I.address = core.instruction_address }
    in
    instruction <== rom.instruction;
    instruction_fault <== (rom.misaligned |: rom.out_of_range);
    let ram =
      Data_memory.create scope
        { Data_memory.I.clock = i.clock
        ; reset = i.reset
        ; address = core.data_address
        ; write_data = core.data_write_value
        ; write_enable = core.data_write_enable
        ; read_enable = core.data_read_enable
        }
    in
    data_read_value <== ram.read_data;
    data_address_fault <== ram.address_fault;
    { O.fetch_address = core.instruction_address
    ; instruction = rom.instruction
    ; instruction_fault
    ; data_address = core.data_address
    ; data_write_value = core.data_write_value
    ; data_write_enable = core.data_write_enable
    ; data_read_enable = core.data_read_enable
    ; data_read_value = ram.read_data
    ; data_address_fault = ram.address_fault
    ; register_write_enable = core.register_write_enable
    ; register_write_address = core.register_write_address
    ; register_write_data = core.register_write_data
    ; committed_pc = core.committed_pc
    ; retire_valid = core.retire_valid
    ; retire_pc = core.retire_pc
    ; retire_instruction = core.retire_instruction
    ; retire_next_pc = core.retire_next_pc
    ; retire_register_write = core.retire_register_write
    ; retire_register_address = core.retire_register_address
    ; retire_register_data = core.retire_register_data
    ; retire_memory_read = core.retire_memory_read
    ; retire_memory_write = core.retire_memory_write
    ; retire_memory_address = core.retire_memory_address
    ; retire_memory_read_value = core.retire_memory_read_value
    ; retire_memory_write_value = core.retire_memory_write_value
    ; fault_valid = core.fault_valid
    ; fault_pc = core.fault_pc
    ; halted = core.halted
    ; illegal_instruction = core.illegal_instruction
    ; debug_phase = core.debug_phase
    ; debug_load_use_stall = core.debug_load_use_stall
    ; debug_memory_stall = core.debug_memory_stall
    ; debug_redirect = core.debug_redirect
    }
end
