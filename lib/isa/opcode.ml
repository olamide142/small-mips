type t =
  | R_type
  | J | Jal
  | Beq | Bne
  | Addi | Addiu | Andi | Ori | Lui
  | Lw | Sw

let to_int = function
  | R_type -> 0x00 | J -> 0x02 | Jal -> 0x03
  | Beq -> 0x04 | Bne -> 0x05
  | Addi -> 0x08 | Addiu -> 0x09 | Andi -> 0x0c | Ori -> 0x0d | Lui -> 0x0f
  | Lw -> 0x23 | Sw -> 0x2b

let of_int = function
  | 0x00 -> Some R_type | 0x02 -> Some J | 0x03 -> Some Jal
  | 0x04 -> Some Beq | 0x05 -> Some Bne
  | 0x08 -> Some Addi | 0x09 -> Some Addiu | 0x0c -> Some Andi | 0x0d -> Some Ori
  | 0x0f -> Some Lui | 0x23 -> Some Lw | 0x2b -> Some Sw
  | _ -> None
