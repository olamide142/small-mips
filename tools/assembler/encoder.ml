open Ast
open Mips_isa

exception Encode_error of int * string

let expect_register line = function
  | Register register -> register
  | _ -> raise (Encode_error (line, "expected register operand"))

let expect_number line = function
  | Number number -> number
  | _ -> raise (Encode_error (line, "expected numeric immediate"))

let expect_symbol line symbols = function
  | Symbol name -> Symbols.find symbols line name
  | _ -> raise (Encode_error (line, "expected label"))

let arith = function
  | "add" -> Some Instruction.RAdd | "addu" -> Some Instruction.RAddu
  | "sub" -> Some Instruction.RSub | "subu" -> Some Instruction.RSubu
  | "and" -> Some Instruction.RAnd | "or" -> Some Instruction.ROr
  | "xor" -> Some Instruction.RXor | "nor" -> Some Instruction.RNor
  | "slt" -> Some Instruction.RSlt | "sltu" -> Some Instruction.RSltu
  | _ -> None

let assemble_instruction symbols pc (ins : instruction) =
  let line = ins.line_number in
  let bad_arity expected =
    raise (Encode_error (line, Printf.sprintf "%s expects %s operand(s)" ins.mnemonic expected))
  in
  let ops = ins.operands in
  let encoded_instruction =
    match arith ins.mnemonic, ops with
    | Some op, [ rd; rs; rt ] ->
        Instruction.R
          { op; rd = expect_register line rd; rs = expect_register line rs
          ; rt = expect_register line rt
          }
    | Some _, _ -> bad_arity "3"
    | _, [ rd; rt; amount ] when ins.mnemonic = "sll" || ins.mnemonic = "srl" || ins.mnemonic = "sra" ->
        let op = match ins.mnemonic with
          | "sll" -> Instruction.Shift_left
          | "srl" -> Instruction.Shift_right
          | _ -> Instruction.Shift_arithmetic_right
        in
        Instruction.Shift
          { op; rd = expect_register line rd; rt = expect_register line rt
          ; amount = expect_number line amount
          }
    | _, [ rs ] when ins.mnemonic = "jr" -> Instruction.Jr { rs = expect_register line rs }
    | _, [ rt; immediate ] when ins.mnemonic = "lui" ->
        Instruction.Lui { rt = expect_register line rt; immediate = expect_number line immediate }
    | _, [ rt; rs; immediate ] when List.mem ins.mnemonic [ "addi"; "addiu"; "andi"; "ori" ] ->
        let op = match ins.mnemonic with
          | "addi" -> Instruction.IAddi | "addiu" -> Instruction.IAddiu
          | "andi" -> Instruction.IAndi | _ -> Instruction.IOri
        in
        Instruction.I
          { op; rt = expect_register line rt; rs = expect_register line rs
          ; immediate = expect_number line immediate
          }
    | _, [ rt; Memory { base; offset } ] when ins.mnemonic = "lw" || ins.mnemonic = "sw" ->
        Instruction.I
          { op = (if ins.mnemonic = "lw" then Instruction.ILw else Instruction.ISw)
          ; rt = expect_register line rt; rs = base; immediate = offset
          }
    | _, [ rs; rt; target ] when ins.mnemonic = "beq" || ins.mnemonic = "bne" ->
        let target_address = expect_symbol line symbols target in
        let delta = target_address - (pc + 4) in
        if delta mod 4 <> 0 then raise (Encode_error (line, "branch target is not word aligned"));
        let immediate = delta / 4 in
        let op = if ins.mnemonic = "beq" then Instruction.IBeq else Instruction.IBne in
        Instruction.I
          { op; rs = expect_register line rs; rt = expect_register line rt; immediate }
    | _, [ target ] when ins.mnemonic = "j" || ins.mnemonic = "jal" ->
        let address = expect_symbol line symbols target in
        if address land 3 <> 0 then raise (Encode_error (line, "jump target is not word aligned"));
        Instruction.J
          { op = (if ins.mnemonic = "j" then Instruction.Jump else Instruction.Jump_link)
          ; target = address lsr 2
          }
    | _ ->
        if ins.mnemonic = "sll" || ins.mnemonic = "srl" || ins.mnemonic = "sra" then bad_arity "3";
        raise (Encode_error (line, "unsupported instruction or operand form: " ^ ins.mnemonic))
  in
  match Encoding.encode encoded_instruction with
  | Ok word -> word
  | Error (Encoding.Out_of_range (field, value)) ->
      raise (Encode_error (line, Printf.sprintf "%s value %d is out of range" field value))
  | Error _ -> raise (Encode_error (line, "could not encode instruction"))

let assemble symbols lines =
  let pc = ref 0 in
  List.filter_map
    (fun (line : Ast.line) ->
      match line.instruction with
      | None -> None
      | Some instruction ->
          let word = assemble_instruction symbols !pc instruction in
          pc := !pc + 4;
          Some word)
    lines
