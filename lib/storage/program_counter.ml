open Hardcaml

let width = 32

module I = struct
  type 'a t =
    { clock : 'a [@bits 1]
    ; reset : 'a [@bits 1]
    ; enable : 'a [@bits 1]
    ; next_address : 'a [@bits width]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t = 
  { 
    address : 'a [@bits width] 
  } 
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let spec = Reg_spec.create ~clock:i.clock ~clear:i.reset () in
  { O.address = Signal.reg spec ~enable:i.enable i.next_address }
