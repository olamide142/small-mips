type error =
  | Out_of_range of string * int
  | Unknown_opcode of int
  | Unknown_function of int
  | Invalid_encoding of string

let field value width name =
  if value < 0 || value >= (1 lsl width) then Error (Out_of_range (name, value))
  else Ok value

let reg r = field r 5 "register"
let immediate16 i =
  if i < -32768 || i > 65535 then Error (Out_of_range ("immediate", i))
  else Ok (i land 0xffff)
let signed16 v = if v land 0x8000 <> 0 then v - 0x10000 else v

let word op rs rt rd shamt funct =
  Int32.logor (Int32.shift_left (Int32.of_int op) 26)
    (Int32.logor (Int32.shift_left (Int32.of_int rs) 21)
       (Int32.logor (Int32.shift_left (Int32.of_int rt) 16)
          (Int32.logor (Int32.shift_left (Int32.of_int rd) 11)
             (Int32.logor (Int32.shift_left (Int32.of_int shamt) 6) (Int32.of_int funct)))))

let encode (ins : Instruction.t) : (int32, error) result =
  let open Instruction in
  let ( let* ) = Result.bind in
  match ins with
  | R { op; rd; rs; rt } ->
      let* rs = reg rs in let* rt = reg rt in let* rd = reg rd in
      let fn = match op with
        | RAdd -> Funct.Add | RAddu -> Funct.Addu | RSub -> Funct.Sub | RSubu -> Funct.Subu
        | RAnd -> Funct.And | ROr -> Funct.Or | RXor -> Funct.Xor | RNor -> Funct.Nor
        | RSlt -> Funct.Slt | RSltu -> Funct.Sltu in
      Ok (word 0 rs rt rd 0 (Funct.to_int fn))
  | Shift { op; rd; rt; amount } ->
      let* rt = reg rt in let* rd = reg rd in let* sh = field amount 5 "shift amount" in
      let fn = match op with
        | Shift_left -> Funct.Sll | Shift_right -> Funct.Srl
        | Shift_arithmetic_right -> Funct.Sra in
      Ok (word 0 0 rt rd sh (Funct.to_int fn))
  | Jr { rs } -> let* rs = reg rs in Ok (word 0 rs 0 0 0 (Funct.to_int Funct.Jr))
  | I { op; rs; rt; immediate } ->
      let* rs = reg rs in let* rt = reg rt in
      let* imm = if op = IAndi || op = IOri then field immediate 16 "unsigned immediate"
        else if immediate < -32768 || immediate > 32767 then Error (Out_of_range ("signed immediate", immediate))
        else Ok (immediate land 0xffff) in
      let opcode = match op with
        | IAddi -> Opcode.Addi | IAddiu -> Opcode.Addiu | IAndi -> Opcode.Andi | IOri -> Opcode.Ori
        | ILw -> Opcode.Lw | ISw -> Opcode.Sw | IBeq -> Opcode.Beq | IBne -> Opcode.Bne in
      Ok (word (Opcode.to_int opcode) rs rt 0 0 imm)
  | Lui { rt; immediate } ->
      let* rt = reg rt in let* imm = field immediate 16 "unsigned immediate" in
      Ok (word (Opcode.to_int Opcode.Lui) 0 rt 0 0 imm)
  | J { op; target } ->
      let* target = field target 26 "jump target" in
      let opcode = match op with Jump -> Opcode.J | Jump_link -> Opcode.Jal in
      Ok (word (Opcode.to_int opcode) 0 0 0 0 target)

let decode (bits : int32) : (Instruction.t, error) result =
  let open Instruction in
  let get shift mask =
    Int32.to_int (Int32.logand (Int32.shift_right_logical bits shift) (Int32.of_int mask))
  in
  let opcode_bits = get 26 0x3f and rs = get 21 31 and rt = get 16 31
  and rd = get 11 31 and sh = get 6 31 and funct_bits = get 0 0x3f in
  match Opcode.of_int opcode_bits with
  | None -> Error (Unknown_opcode opcode_bits)
  | Some Opcode.R_type ->
      (match Funct.of_int funct_bits with
       | None -> Error (Unknown_function funct_bits)
       | Some f ->
           let decoded = match f with
           | Funct.Add -> R {op=RAdd;rd;rs;rt} | Funct.Addu -> R {op=RAddu;rd;rs;rt}
           | Funct.Sub -> R {op=RSub;rd;rs;rt} | Funct.Subu -> R {op=RSubu;rd;rs;rt}
           | Funct.And -> R {op=RAnd;rd;rs;rt} | Funct.Or -> R {op=ROr;rd;rs;rt}
           | Funct.Xor -> R {op=RXor;rd;rs;rt} | Funct.Nor -> R {op=RNor;rd;rs;rt}
           | Funct.Slt -> R {op=RSlt;rd;rs;rt} | Funct.Sltu -> R {op=RSltu;rd;rs;rt}
           | Funct.Sll -> Shift {op=Shift_left;rd;rt;amount=sh}
           | Funct.Srl -> Shift {op=Shift_right;rd;rt;amount=sh}
           | Funct.Sra -> Shift {op=Shift_arithmetic_right;rd;rt;amount=sh}
           | Funct.Jr -> Jr {rs} in
           Ok decoded)
  | Some opcode ->
      let imm = get 0 0xffff in
      (match opcode with
       | Opcode.J -> Ok (J {op=Jump;target=get 0 0x3ffffff})
       | Opcode.Jal -> Ok (J {op=Jump_link;target=get 0 0x3ffffff})
       | Opcode.Lui -> Ok (Lui {rt;immediate=imm})
       | Opcode.Beq | Opcode.Bne | Opcode.Addi | Opcode.Addiu | Opcode.Andi | Opcode.Ori | Opcode.Lw | Opcode.Sw ->
           let operation = match opcode with
             | Opcode.Beq -> IBeq | Opcode.Bne -> IBne | Opcode.Addi -> IAddi | Opcode.Addiu -> IAddiu | Opcode.Andi -> IAndi
             | Opcode.Ori -> IOri | Opcode.Lw -> ILw | Opcode.Sw -> ISw | _ -> assert false in
           let value = if opcode = Opcode.Andi || opcode = Opcode.Ori then imm else signed16 imm in
           Ok (I {op=operation;rs;rt;immediate=value})
       | Opcode.R_type -> assert false)
