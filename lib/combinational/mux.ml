open Hardcaml

module type Width = sig
  val width : int
end

module Mux2 (W : Width) = struct
  module I = struct
    type 'a t =
      { select : 'a [@bits 1]
      ; input0 : 'a [@bits W.width]
      ; input1 : 'a [@bits W.width]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { output : 'a [@bits W.width] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    { O.output = Signal.mux2 i.select i.input1 i.input0 }
end

module Mux4 (W : Width) = struct
  module I = struct
    type 'a t =
      { select : 'a [@bits 2]
      ; input0 : 'a [@bits W.width]
      ; input1 : 'a [@bits W.width]
      ; input2 : 'a [@bits W.width]
      ; input3 : 'a [@bits W.width]
      }
    [@@deriving hardcaml] 
  end

  module O = struct
    type 'a t = { output : 'a [@bits W.width] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    { O.output = Signal.mux i.select [ i.input0; i.input1; i.input2; i.input3 ] }
end

module Mux8 (W : Width) = struct
  module I = struct
    type 'a t =
      { select : 'a [@bits 3]
      ; input0 : 'a [@bits W.width]
      ; input1 : 'a [@bits W.width]
      ; input2 : 'a [@bits W.width]
      ; input3 : 'a [@bits W.width]
      ; input4 : 'a [@bits W.width]
      ; input5 : 'a [@bits W.width]
      ; input6 : 'a [@bits W.width]
      ; input7 : 'a [@bits W.width]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { output : 'a [@bits W.width] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    { O.output =
        Signal.mux i.select
          [ i.input0; i.input1; i.input2; i.input3
          ; i.input4; i.input5; i.input6; i.input7
          ]
    }
end
