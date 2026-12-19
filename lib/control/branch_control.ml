open Hardcaml

module I = struct
  type 'a t =
    { branch : 'a [@bits 1]
    ; branch_ne : 'a [@bits 1]
    ; equal : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t = { take_branch : 'a [@bits 1] } [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let not_equal = Signal.(~: (i.equal)) in
  let condition = Signal.mux2 i.branch_ne not_equal i.equal in
  { O.take_branch = Signal.(i.branch &: condition) }
