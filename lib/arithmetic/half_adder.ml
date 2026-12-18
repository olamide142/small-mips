open Hardcaml

module I = struct
  type 'a t =
    { a : 'a [@bits 1]
    ; b : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { sum : 'a [@bits 1]
    ; carry : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  { O.sum = i.a ^: i.b; carry = i.a &: i.b }
