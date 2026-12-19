open Hardcaml

let register_count = 32
let address_width = 5
let data_width = 32

module I = struct
  type 'a t =
    { clock : 'a [@bits 1]
    ; reset : 'a [@bits 1]
    ; read_address_1 : 'a [@bits address_width]
    ; read_address_2 : 'a [@bits address_width]
    ; write_address : 'a [@bits address_width]
    ; write_data : 'a [@bits data_width]
    ; write_enable : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { read_data_1 : 'a [@bits data_width]
    ; read_data_2 : 'a [@bits data_width]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let spec = Reg_spec.create ~clock:i.clock ~clear:i.reset () in
  (* Register zero is a constant and is intentionally excluded from storage. *)
  let writable_registers =
    List.init (register_count - 1) (fun index ->
      let register_number = index + 1 in
      let selected = i.write_address ==: of_int ~width:address_width register_number in
      let write_enable = i.write_enable &: selected in
      reg spec ~enable:write_enable i.write_data)
  in
  let register_values = zero data_width :: writable_registers in
  { O.read_data_1 = mux i.read_address_1 register_values
  ; read_data_2 = mux i.read_address_2 register_values
  }
