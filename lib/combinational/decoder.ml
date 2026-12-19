open Hardcaml

module Decoder2to4 = struct
  module I = struct
    type 'a t =
      { enable : 'a [@bits 1]
      ; select : 'a [@bits 2]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { decoded : 'a [@bits 4] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let choices = List.init 4 (fun index ->
      Signal.mux2 i.enable
        (Signal.of_int ~width:4 (1 lsl index)) (Signal.zero 4))
    in
    { O.decoded = Signal.mux i.select choices }
end

module Decoder3to8 = struct
  module I = struct
    type 'a t =
      { enable : 'a [@bits 1]
      ; select : 'a [@bits 3]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { decoded : 'a [@bits 8] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let choices = List.init 8 (fun index ->
      Signal.mux2 i.enable
        (Signal.of_int ~width:8 (1 lsl index)) (Signal.zero 8))
    in
    { O.decoded = Signal.mux i.select choices }
end

module Decoder5to32 = struct
  module I = struct
    type 'a t =
      { enable : 'a [@bits 1]
      ; select : 'a [@bits 5]
      }
    [@@deriving hardcaml]
  end

  module O = struct
    type 'a t = { decoded : 'a [@bits 32] } [@@deriving hardcaml]
  end

  let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
    let choices = List.init 32 (fun index ->
      Signal.mux2 i.enable
        (Signal.of_int ~width:32 (1 lsl index)) (Signal.zero 32))
    in
    { O.decoded = Signal.mux i.select choices }
end
