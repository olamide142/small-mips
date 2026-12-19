open Hardcaml

let width = 32

module I = struct
  type 'a t =
    { clock : 'a [@bits 1]
    ; reset : 'a [@bits 1]
    ; write_enable : 'a [@bits 1]
    ; data : 'a [@bits width]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t = { value : 'a [@bits width] } [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let spec = Signal.Reg_spec.create ~clock:i.clock ~clear:i.reset () in
  let value = Signal.reg spec ~enable:i.write_enable i.data in
  { O.value }
 