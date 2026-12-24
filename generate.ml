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

type core = Single_cycle | Multicycle | Pipeline

let parse_arguments () =
  let usage () =
    prerr_endline
      "usage: dune exec ./generate.exe -- [--core single|multicycle|pipeline] [program.hex] \
       [output.v]";
    exit 2
  in
  let rec parse core positional = function
    | "--core" :: name :: rest ->
      let core =
        match name with
        | "single" -> Single_cycle
        | "multicycle" -> Multicycle
        | "pipeline" -> Pipeline
        | _ -> usage ()
      in
      parse core positional rest
    | "--core" :: [] -> usage ()
    | argument :: rest -> parse core (argument :: positional) rest
    | [] -> core, List.rev positional
  in
  match parse Single_cycle [] (List.tl (Array.to_list Sys.argv)) with
  | core, [] -> core, "program.hex", "small_mips.v"
  | core, [ program ] -> core, program, "small_mips.v"
  | core, [ program; output ] -> core, program, output
  | _ -> usage ()

module type System = sig
  module I : Hardcaml.Interface.S
  module O : Hardcaml.Interface.S

  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end

let () =
  let core, program_path, output_path = parse_arguments () in
  try
    let module Program = struct let words = read_program program_path end in
    let module Data_memory = struct let word_count = 256 end in
    let system : (module System) =
      match core with
      | Single_cycle -> (module Mips_system.System.Make (Program) (Data_memory))
      | Multicycle -> (module Mips_system.Multicycle_system.Make (Program) (Data_memory))
      | Pipeline -> (module Mips_system.Pipeline_system.Make (Program) (Data_memory))
    in
    let module System = (val system) in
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
