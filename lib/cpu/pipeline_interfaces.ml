(* Payloads of the four pipeline registers (Section 16.4).

   Each bundle describes one dynamic instruction in flight. Occupancy is held
   in a separate valid bit per stage so that a bubble is never confused with
   the legal all-zero instruction word (sll $zero, $zero, 0). A token with
   [fault] set is valid but can never retire, redirect fetch, request memory
   or forward a register value. *)

module If_id = struct
  type 'a t =
    { fault : 'a [@bits 1]
    ; pc : 'a [@bits 32]
    ; instruction : 'a [@bits 32]
    ; pc4 : 'a [@bits 32]
    }
  [@@deriving hardcaml]
end

(* The two register operands are registered separately from this bundle
   because a held ID/EX token may refresh them from the retiring WB result. *)
module Id_ex = struct
  type 'a t =
    { fault : 'a [@bits 1]
    ; pc : 'a [@bits 32]
    ; pc4 : 'a [@bits 32]
    ; instruction : 'a [@bits 32]
    ; rs : 'a [@bits 5]
    ; rt : 'a [@bits 5]
    ; uses_rs : 'a [@bits 1]
    ; uses_rt : 'a [@bits 1]
    ; dest : 'a [@bits 5]
    ; reg_write : 'a [@bits 1]
    ; alu_operation : 'a [@bits 4]
    ; alu_src : 'a [@bits 1]
    ; immediate : 'a [@bits 32]
    ; shamt : 'a [@bits 5]
    ; branch : 'a [@bits 1]
    ; branch_ne : 'a [@bits 1]
    ; jump : 'a [@bits 1]
    ; jump_reg : 'a [@bits 1]
    ; link : 'a [@bits 1]
    ; branch_immediate : 'a [@bits 16]
    ; jump_target : 'a [@bits 26]
    ; mem_read : 'a [@bits 1]
    ; mem_write : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module Ex_mem = struct
  type 'a t =
    { fault : 'a [@bits 1]
    ; pc : 'a [@bits 32]
    ; instruction : 'a [@bits 32]
    ; next_pc : 'a [@bits 32]
    ; dest : 'a [@bits 5]
    ; reg_write : 'a [@bits 1]
    ; ex_value : 'a [@bits 32]
    ; mem_read : 'a [@bits 1]
    ; mem_write : 'a [@bits 1]
    ; address : 'a [@bits 32]
    ; store_data : 'a [@bits 32]
    }
  [@@deriving hardcaml]
end

module Mem_wb = struct
  type 'a t =
    { fault : 'a [@bits 1]
    ; pc : 'a [@bits 32]
    ; instruction : 'a [@bits 32]
    ; next_pc : 'a [@bits 32]
    ; dest : 'a [@bits 5]
    ; reg_write : 'a [@bits 1]
    ; writeback_value : 'a [@bits 32]
    ; load : 'a [@bits 1]
    ; store : 'a [@bits 1]
    ; address : 'a [@bits 32]
    ; read_value : 'a [@bits 32]
    ; store_data : 'a [@bits 32]
    }
  [@@deriving hardcaml]
end
