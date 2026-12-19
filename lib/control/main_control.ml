open Hardcaml

module I = struct
  type 'a t =
    { opcode : 'a [@bits 6]
    ; funct : 'a [@bits 6]
    }
  [@@deriving hardcaml]
end

module O = struct
  type 'a t =
    { reg_write : 'a [@bits 1]
    ; reg_dst : 'a [@bits 1]
    ; alu_src : 'a [@bits 1]
    ; alu_op : 'a [@bits 2]
    ; mem_read : 'a [@bits 1]
    ; mem_write : 'a [@bits 1]
    ; mem_to_reg : 'a [@bits 1]
    ; branch : 'a [@bits 1]
    ; branch_ne : 'a [@bits 1]
    ; jump : 'a [@bits 1]
    ; link : 'a [@bits 1]
    ; jump_reg : 'a [@bits 1]
    ; imm_zero_extend : 'a [@bits 1]
    ; illegal_instruction : 'a [@bits 1]
    }
  [@@deriving hardcaml]
end

let create (_scope : Scope.t) (i : Signal.t I.t) : Signal.t O.t =
  let open Signal in
  let is_opcode opcode = i.opcode ==: of_int ~width:6 opcode in
  let is_funct funct = i.funct ==: of_int ~width:6 funct in
  let any signals = List.fold_left ( |: ) gnd signals in
  let opcode_r = is_opcode 0x00 in
  let opcode_j = is_opcode 0x02 in
  let opcode_jal = is_opcode 0x03 in
  let opcode_beq = is_opcode 0x04 in
  let opcode_bne = is_opcode 0x05 in
  let opcode_addi = is_opcode 0x08 in
  let opcode_addiu = is_opcode 0x09 in
  let opcode_andi = is_opcode 0x0c in
  let opcode_ori = is_opcode 0x0d in
  let opcode_lui = is_opcode 0x0f in
  let opcode_lw = is_opcode 0x23 in
  let opcode_sw = is_opcode 0x2b in
  let r_arithmetic =
    any
      [ is_funct 0x20; is_funct 0x21; is_funct 0x22; is_funct 0x23
      ; is_funct 0x24; is_funct 0x25; is_funct 0x26; is_funct 0x27
      ; is_funct 0x2a; is_funct 0x2b; is_funct 0x00; is_funct 0x02
      ; is_funct 0x03
      ]
  in
  let r_jump = is_funct 0x08 in
  let valid_r = opcode_r &: any [ r_arithmetic; r_jump ] in
  let r_alu = opcode_r &: r_arithmetic in
  let is_branch = any [ opcode_beq; opcode_bne ] in
  let is_immediate_logic = any [ opcode_andi; opcode_ori ] in
  let is_memory_access = any [ opcode_lw; opcode_sw ] in
  let is_valid =
    any
      [ valid_r; opcode_j; opcode_jal; is_branch; opcode_addi; opcode_addiu; opcode_andi
      ; opcode_ori; opcode_lui; opcode_lw; opcode_sw
      ]
  in
  let alu_category_bit_1 = r_alu |: is_immediate_logic in
  let alu_category_bit_0 = is_branch |: is_immediate_logic in
  { O.reg_write =
      any [ r_alu; opcode_addi; opcode_addiu; opcode_andi; opcode_ori; opcode_lui; opcode_lw; opcode_jal ]
  ; reg_dst = r_alu
  ; alu_src = any [ opcode_addi; opcode_addiu; opcode_andi; opcode_ori; opcode_lui; is_memory_access ]
  ; alu_op = concat_msb [ alu_category_bit_1; alu_category_bit_0 ]
  ; mem_read = opcode_lw
  ; mem_write = opcode_sw
  ; mem_to_reg = opcode_lw
  ; branch = is_branch
  ; branch_ne = opcode_bne
  ; jump = any [ opcode_j; opcode_jal; opcode_r &: r_jump ]
  ; link = opcode_jal
  ; jump_reg = opcode_r &: r_jump
  ; imm_zero_extend = is_immediate_logic
  ; illegal_instruction = ~:is_valid
  }
