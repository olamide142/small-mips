open Ast

exception Parse_error of int * string

let register token line_number =
  let bad () = raise (Parse_error (line_number, "invalid register " ^ token)) in
  if String.length token < 2 || token.[0] <> '$' then bad ();
  let name = String.sub token 1 (String.length token - 1) |> String.lowercase_ascii in
  let aliases =
    [ "zero", 0; "at", 1; "v0", 2; "v1", 3
    ; "a0", 4; "a1", 5; "a2", 6; "a3", 7
    ; "t0", 8; "t1", 9; "t2", 10; "t3", 11
    ; "t4", 12; "t5", 13; "t6", 14; "t7", 15
    ; "s0", 16; "s1", 17; "s2", 18; "s3", 19
    ; "s4", 20; "s5", 21; "s6", 22; "s7", 23
    ; "t8", 24; "t9", 25; "k0", 26; "k1", 27
    ; "gp", 28; "sp", 29; "fp", 30; "s8", 30; "ra", 31
    ]
  in
  match List.assoc_opt name aliases with
  | Some number -> number
  | None ->
      (match int_of_string_opt name with
       | Some number when number >= 0 && number < 32 -> number
       | _ -> bad ())

let operand token line_number =
  if String.length token > 0 && token.[0] = '$'
  then Register (register token line_number)
  else
    match int_of_string_opt token with
    | Some value -> Number value
    | None -> Symbol token

let parse_line line_number source =
  let label, body =
    try Lexer.split_label source with
    | Invalid_argument message -> raise (Parse_error (line_number, message))
  in
  let tokens = Lexer.tokens body in
  let instruction =
    match tokens with
    | [] -> None
    | mnemonic :: args ->
        let mnemonic = String.lowercase_ascii mnemonic in
        if List.mem mnemonic [ ".text"; ".globl"; ".global"; ".ent"; ".end" ]
        then None
        else if String.length mnemonic > 0 && mnemonic.[0] = '.'
        then raise (Parse_error (line_number, "unsupported assembler directive " ^ mnemonic))
        else
        let operands =
          match mnemonic, args with
          | ("lw" | "sw"), [ reg; offset; base ] ->
              [ Register (register reg line_number)
              ; Memory { base = register base line_number; offset =
                           (match int_of_string_opt offset with
                            | Some n -> n
                            | None -> raise (Parse_error (line_number, "invalid memory offset " ^ offset)))
                         }
              ]
          | ("lw" | "sw"), _ ->
              raise (Parse_error (line_number, mnemonic ^ " expects rt, offset(base)"))
          | _, args -> List.map (fun arg -> operand arg line_number) args
        in
        Some { mnemonic; operands; line_number }
  in
  { label; instruction; line_number }

let parse_lines lines = List.mapi (fun index line -> parse_line (index + 1) line) lines
