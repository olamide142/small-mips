open Hardcaml

(* Which register fields an instruction actually reads. The rs and rt fields
   occupy fixed bit positions, but whether they name a source depends on the
   instruction family. A pipeline uses these bits to detect genuine
   read-after-write dependencies without stalling on false matches, such as
   an immediate instruction whose rt field is its destination. *)

module I = struct
  type 'a t =
    { opcode : 'a [@bits 6]
    ; funct : 'a [@bits 6]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { uses_rs : 'a [@bits 1]
    ; uses_rt : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let any signals = List.fold_left ( |: ) gnd signals in
  let is_opcode value = i.opcode ==: of_int ~width:6 value in
  let is_funct value = i.funct ==: of_int ~width:6 value in
  let r_type = is_opcode 0x00 in
  let fixed_shift = r_type &: any [ is_funct 0x00; is_funct 0x02; is_funct 0x03 ] in
  let r_both =
    r_type
    &: any
         [ is_funct 0x20; is_funct 0x21; is_funct 0x22; is_funct 0x23
         ; is_funct 0x24; is_funct 0x25; is_funct 0x26; is_funct 0x27
         ; is_funct 0x2a; is_funct 0x2b
         ]
  in
  let register_jump = r_type &: is_funct 0x08 in
  let immediate_rs =
    any [ is_opcode 0x08; is_opcode 0x09; is_opcode 0x0c; is_opcode 0x0d; is_opcode 0x23 ]
  in
  let store = is_opcode 0x2b in
  let branch = any [ is_opcode 0x04; is_opcode 0x05 ] in
  { O.uses_rs = any [ r_both; register_jump; immediate_rs; store; branch ]
  ; uses_rt = any [ r_both; fixed_shift; store; branch ]
  }
