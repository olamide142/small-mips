open Hardcaml

let read_program path =
  let channel = open_in path in
  Fun.protect
    ~finally:(fun () -> close_in channel)
    (fun () ->
      let rec read_lines line_number words =
        match input_line channel with
        | line ->
          let line = String.trim line in
          if line = "" || String.starts_with ~prefix:"#" line
          then read_lines (line_number + 1) words
          else
            let literal = if String.starts_with ~prefix:"0x" line then line else "0x" ^ line in
            (match Int32.of_string_opt literal with
             | Some word -> read_lines (line_number + 1) (word :: words)
             | None ->
               failwith
                 (Printf.sprintf "%s:%d: expected a 32-bit hexadecimal instruction" path
                    line_number))
        | exception End_of_file ->
          (match List.rev words with
           | [] -> failwith (path ^ ": no instructions found")
           | words -> words)
      in
      read_lines 1 [])

let () =
  if Array.length Sys.argv > 3 then begin
    prerr_endline "usage: dune exec ./generate.exe -- [program.hex] [output.v]";
    exit 2
  end;
  let program_path = if Array.length Sys.argv >= 2 then Sys.argv.(1) else "program.hex" in
  let output_path = if Array.length Sys.argv = 3 then Sys.argv.(2) else "small_mips.v" in
  try
    let module Program = struct let words = read_program program_path end in
    let module Data_memory = struct let word_count = 256 end in
    let module System = Mips_system.System.Make (Program) (Data_memory) in
    let module Circuit = Circuit.With_interface (System.I) (System.O) in
    let circuit =
      Circuit.create_exn ~name:"small_mips"
        (fun inputs -> System.create (Scope.create ()) inputs)
    in
    Rtl.output ~output_mode:(Rtl.Output_mode.To_file output_path) Rtl.Language.Verilog
      circuit;
    Printf.printf "generated %s from %s (%d instruction(s), 256 data words)\n" output_path
      program_path (List.length Program.words)
  with
  | Sys_error message -> prerr_endline message; exit 1
  | Failure message -> prerr_endline message; exit 1
