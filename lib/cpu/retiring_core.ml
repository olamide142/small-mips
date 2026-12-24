open Hardcaml

(* Port contract shared by the multicycle and pipelined cores.

   The memory ports and physical write enables describe what the hardware is
   doing on the current clock edge. In those cores the physical ports can
   belong to different instructions (or to no instruction at all), so the
   retire_* fields describe the single instruction, if any, that commits on
   the coming edge. A checker steps the architectural reference model once
   per asserted retire_valid instead of once per clock cycle. *)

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

module type S = sig
  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end
