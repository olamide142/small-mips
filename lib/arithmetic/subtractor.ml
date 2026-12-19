open Hardcaml

let data_width = 32

module I = struct
  type 'a t =
    { a : 'a [@bits data_width]
    ; b : 'a [@bits data_width]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { difference : 'a [@bits data_width]
    ; borrow : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  (* Extending before subtraction preserves the unsigned borrow bit. *)
  let difference_ext = (uresize i.a (data_width + 1)) -: (uresize i.b (data_width + 1)) in
  { O.difference = select difference_ext (data_width - 1) 0
  ; borrow = select difference_ext data_width data_width
  }
