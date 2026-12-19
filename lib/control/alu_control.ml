open Hardcaml

let any signals = List.fold_left Signal.( |: ) Signal.gnd signals

module I = struct
  type 'a t =
    { alu_op : 'a [@bits 2]
    ; opcode : 'a [@bits 6]
    ; funct : 'a [@bits 6]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { operation : 'a [@bits 4]
    ; illegal_instruction : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let op value = i.alu_op ==: of_int ~width:2 value in
  let opcode value = i.opcode ==: of_int ~width:6 value in
  let funct value = i.funct ==: of_int ~width:6 value in
  let add_category = op 0 in
  let sub_category = op 1 in
  let r_category = op 2 in
  let immediate_logic_category = op 3 in
  let r_type = opcode 0 in
  let register_jump_valid = add_category &: r_type &: funct 0x08 in
  let is_lui = opcode 0x0f in
  let r_operations =
    [ 0x20, 0; 0x21, 0; 0x22, 1; 0x23, 1
    ; 0x24, 2; 0x25, 3; 0x26, 4; 0x27, 5
    ; 0x2a, 6; 0x2b, 7; 0x00, 8; 0x02, 9; 0x03, 10
    ]
  in
  let r_matches = List.map (fun (code, alu_code) -> funct code, alu_code) r_operations in
  let r_valid =
    List.fold_left (fun acc (condition, _) -> acc |: condition) (funct 0x08) r_matches
  in
  let r_valid = r_category &: r_type &: r_valid in
  let supported_add_opcodes = any [ opcode 0x08; opcode 0x09; opcode 0x23; opcode 0x2b ] in
  let add_valid = add_category &: (supported_add_opcodes |: is_lui) in
  let no_alu_valid = add_category &: any [ opcode 0x02; opcode 0x03 ] in
  let branch_valid = sub_category &: any [ opcode 0x04; opcode 0x05 ] in
  let immediate_valid =
    immediate_logic_category &: any [ opcode 0x0c; opcode 0x0d ]
  in
  let valid =
    add_valid |: no_alu_valid |: branch_valid |: r_valid |: immediate_valid
    |: register_jump_valid
  in
  let selected_codes =
    [ add_valid &: ~:is_lui, 0
    ; add_valid &: is_lui, 11
    ; branch_valid, 1
    ; immediate_logic_category &: opcode 0x0c, 2
    ; immediate_logic_category &: opcode 0x0d, 3
    ]
    @ List.map
        (fun (condition, code) -> r_category &: r_type &: condition, code)
        r_matches
  in
  let selected_codes =
    (register_jump_valid, 0) :: selected_codes
  in
  let bit n =
    List.fold_left
      (fun acc (condition, code) ->
        if code land (1 lsl n) = 0 then acc else acc |: condition)
      gnd selected_codes
  in
  { O.operation = concat_msb [ bit 3; bit 2; bit 1; bit 0 ]
  ; illegal_instruction = ~:valid
  }
