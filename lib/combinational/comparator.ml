open Hardcaml

module type Width = sig
  val width : int
end

module Make (W : Width) = struct
  module I = struct
    type 'a t =
      { a : 'a [@bits W.width]
      ; b : 'a [@bits W.width]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { equal : 'a [@bits 1]
      ; not_equal : 'a [@bits 1]
      ; signed_less_than : 'a [@bits 1]
      ; unsigned_less_than : 'a [@bits 1]
      }
    [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let open Signal in
    { O.equal = i.a ==: i.b
    ; not_equal = i.a <>: i.b
    ; signed_less_than =
        Signal.Signed.(to_signal (of_signal i.a <: of_signal i.b))
    ; unsigned_less_than =
        Signal.Unsigned.(to_signal (of_signal i.a <: of_signal i.b))
    }
end
