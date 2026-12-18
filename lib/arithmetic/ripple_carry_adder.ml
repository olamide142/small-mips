open Hardcaml

let width = 32

module I = struct
  type 'a t =
    { a : 'a [@bits width]
    ; b : 'a [@bits width]
    ; carry_in : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { sum : 'a [@bits width]
    ; carry_out : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let rec add_bit bit carry sum_bits =
    if bit = width
    then { O.sum = concat_msb sum_bits; carry_out = carry }
    else
      let stage =
        Full_adder.create
          scope
          { Full_adder.I.a = select i.a ~high:bit ~low:bit
          ; b = select i.b ~high:bit ~low:bit
          ; carry_in = carry
          }
      in
      add_bit (bit + 1) stage.carry_out (stage.sum :: sum_bits)
  in
  add_bit 0 i.carry_in []
