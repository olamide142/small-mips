open Hardcaml

module type Program = Mips_memory.Instruction_rom.Contents
module type Memory = Mips_memory.Data_memory.Configuration

module Make (Program : Program) (Memory : Memory) = struct
  module Instruction_rom = Mips_memory.Instruction_rom.Make (Program)
  module Data_memory = Mips_memory.Data_memory.Make (Memory)

  module I = struct
    type 'a t = { clock : 'a [@bits 1]; reset : 'a [@bits 1] }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { program_counter : 'a [@bits 32]
      ; instruction : 'a [@bits 32]
      ; data_address : 'a [@bits 32]
      ; data_write_value : 'a [@bits 32]
      ; data_write_enable : 'a [@bits 1]
      ; data_read_enable : 'a [@bits 1]
      ; data_read_value : 'a [@bits 32]
      ; register_write_enable : 'a [@bits 1]
      ; register_write_address : 'a [@bits 5]
      ; register_write_data : 'a [@bits 32]
      ; instruction_fault : 'a [@bits 1]
      ; data_address_fault : 'a [@bits 1]
      ; illegal_instruction : 'a [@bits 1]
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
      Mips_cpu.Core.create scope
        { Mips_cpu.Core.I.clock = i.clock
        ; reset = i.reset
        ; instruction_data = instruction
        ; instruction_memory_fault = instruction_fault
        ; data_read_value
        ; data_address_fault
        }
    in
    let rom =
      Instruction_rom.create scope
        { Instruction_rom.I.address = core.instruction_address }
    in
    let instruction_bad = rom.misaligned |: rom.out_of_range in
    instruction <== rom.instruction;
    instruction_fault <== instruction_bad;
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
    { O.program_counter = core.instruction_address
    ; instruction = rom.instruction
    ; data_address = core.data_address
    ; data_write_value = core.data_write_value
    ; data_write_enable = core.data_write_enable
    ; data_read_enable = core.data_read_enable
    ; data_read_value = ram.read_data
    ; register_write_enable = core.register_write_enable
    ; register_write_address = core.register_write_address
    ; register_write_data = core.register_write_data
    ; instruction_fault = instruction_bad
    ; data_address_fault = ram.address_fault
    ; illegal_instruction = core.illegal_instruction
    }
end
