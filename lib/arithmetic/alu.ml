open Hardcaml

let width = 32

module I = struct
  type 'a t =
    { operation : 'a [@bits 3]
    ; a : 'a [@bits width]
    ; b : 'a [@bits width]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { result : 'a [@bits width]
    ; zero : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

(* operation encodings: 0 add, 1 subtract, 2 AND, 3 OR, 4 XOR, 5 pass A. *)
let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let result =
    mux i.operation
      [ i.a +: i.b
      ; i.a -: i.b
      ; i.a &: i.b
      ; i.a |: i.b
      ; i.a ^: i.b
      ; i.a
      ; zero width
      ; zero width
      ]
  in
  { O.result; zero = (result ==: zero width) }
