open Hardcaml

let width = 32

module I = struct
  type 'a t =
    { a : 'a [@bits width]
    ; b : 'a [@bits width]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { difference : 'a [@bits width]
    ; borrow : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  (* Extending before subtraction preserves the unsigned borrow bit. *)
  let difference_ext = (uresize i.a (width + 1)) -: (uresize i.b (width + 1)) in
  { O.difference = select difference_ext ~high:(width - 1) ~low:0
  ; borrow = select difference_ext ~high:width ~low:width
  }
