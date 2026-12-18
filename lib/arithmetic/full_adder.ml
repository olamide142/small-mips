open Hardcaml

module I = struct
  type 'a t =
    { a : 'a [@bits 1]
    ; b : 'a [@bits 1]
    ; carry_in : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { sum : 'a [@bits 1]
    ; carry_out : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let propagate = i.a ^: i.b in
  { O.sum = propagate ^: i.carry_in
  ; carry_out = (i.a &: i.b) |: (propagate &: i.carry_in)
  }
