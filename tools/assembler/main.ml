open Mips_assembler

let read_lines path =
  let channel = open_in path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () ->
      let rec loop acc =
        match input_line channel with
        | line -> loop (line :: acc)
        | exception End_of_file -> List.rev acc
      in
      loop [])

let output_path input =
  try Filename.chop_extension input ^ ".hex" with
  | Invalid_argument _ -> input ^ ".hex"

let () =
  if Array.length Sys.argv < 2 || Array.length Sys.argv > 4 then begin
    prerr_endline "usage: mips-assembler INPUT.s [-o OUTPUT.hex]";
    exit 2
  end;
  let input = Sys.argv.(1) in
  let output =
    if Array.length Sys.argv = 4 && Sys.argv.(2) = "-o" then Sys.argv.(3)
    else if Array.length Sys.argv = 2 then output_path input
    else begin prerr_endline "usage: mips-assembler INPUT.s [-o OUTPUT.hex]"; exit 2 end
  in
  try
    let lines = Parser.parse_lines (read_lines input) in
    let symbols = Symbols.build lines in
    let words = Encoder.assemble symbols lines in
    let channel = open_out output in
    Fun.protect
      ~finally:(fun () -> close_out channel)
      (fun () -> List.iter (fun word -> Printf.fprintf channel "%08lx\n" word) words);
    Printf.printf "assembled %d instruction(s) into %s\n" (List.length words) output
  with
  | Parser.Parse_error (line, message)
  | Symbols.Symbol_error (line, message)
  | Encoder.Encode_error (line, message) ->
      prerr_endline (Printf.sprintf "%s:%d: %s" input line message);
      exit 1
  | Sys_error message -> prerr_endline message; exit 1
