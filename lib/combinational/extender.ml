open Hardcaml

module type Widths = sig
  val input_width : int
  val output_width : int
end

module Make (W : Widths) = struct
  module I = struct
    type 'a t = { value : 'a [@bits W.input_width] } [@@deriving hardcaml]
  end

  module O = struct
    type 'a t =
      { sign_extended : 'a [@bits W.output_width]
      ; zero_extended : 'a [@bits W.output_width]
      }
    [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    { O.sign_extended = Signal.sresize i.value W.output_width
    ; zero_extended = Signal.uresize i.value W.output_width
    }
end

module Mips_immediate = Make (struct
    let input_width = 16
    let output_width = 32
  end)
