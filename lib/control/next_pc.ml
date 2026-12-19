open Hardcaml

module I = struct
  type 'a t =
    { pc : 'a [@bits 32]
    ; branch_immediate : 'a [@bits 16]
    ; branch_taken : 'a [@bits 1]
    ; jump : 'a [@bits 1]
    ; jump_reg : 'a [@bits 1]
    ; jump_target : 'a [@bits 26]
    ; register_target : 'a [@bits 32]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { sequential_address : 'a [@bits 32]
    ; branch_address : 'a [@bits 32]
    ; jump_address : 'a [@bits 32]
    ; next_address : 'a [@bits 32]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let sequential_address = i.pc +: of_int ~width:32 4 in
  (* Appending two zero bits implements the MIPS word-aligned branch offset.
     Sign-extending the resulting 18-bit value preserves negative offsets. *)
  let shifted_branch_immediate = concat_msb [ i.branch_immediate; zero 2 ] in
  let branch_offset = sresize shifted_branch_immediate 32 in
  let branch_address = sequential_address +: branch_offset in
  let jump_address =
    concat_msb [ select sequential_address 31 28; i.jump_target; zero 2 ]
  in
  let sequential_or_branch = mux2 i.branch_taken branch_address sequential_address in
  let sequential_branch_or_jump = mux2 i.jump jump_address sequential_or_branch in
  let next_address = mux2 i.jump_reg i.register_target sequential_branch_or_jump in
  { O.sequential_address; branch_address; jump_address; next_address }
