type t =
  | Sll | Srl | Sra | Jr
  | Add | Addu | Sub | Subu
  | And | Or | Xor | Nor | Slt | Sltu

let to_int = function
  | Sll -> 0x00 | Srl -> 0x02 | Sra -> 0x03 | Jr -> 0x08
  | Add -> 0x20 | Addu -> 0x21 | Sub -> 0x22 | Subu -> 0x23
  | And -> 0x24 | Or -> 0x25 | Xor -> 0x26 | Nor -> 0x27
  | Slt -> 0x2a | Sltu -> 0x2b

let of_int = function
  | 0x00 -> Some Sll | 0x02 -> Some Srl | 0x03 -> Some Sra | 0x08 -> Some Jr
  | 0x20 -> Some Add | 0x21 -> Some Addu | 0x22 -> Some Sub
  | 0x23 -> Some Subu | 0x24 -> Some And | 0x25 -> Some Or
  | 0x26 -> Some Xor | 0x27 -> Some Nor | 0x2a -> Some Slt
  | 0x2b -> Some Sltu | _ -> None
