open Hardcaml

module I = struct
  type 'a t = { instruction : 'a [@bits 32] } [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { opcode : 'a [@bits 6]
    ; rs : 'a [@bits 5]
    ; rt : 'a [@bits 5]
    ; rd : 'a [@bits 5]
    ; shamt : 'a [@bits 5]
    ; funct : 'a [@bits 6]
    ; immediate : 'a [@bits 16]
    ; jump_target : 'a [@bits 26]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  { O.opcode = select i.instruction 31 26
  ; rs = select i.instruction 25 21
  ; rt = select i.instruction 20 16
  ; rd = select i.instruction 15 11
  ; shamt = select i.instruction 10 6
  ; funct = select i.instruction 5 0
  ; immediate = select i.instruction 15 0
  ; jump_target = select i.instruction 25 0
  }
