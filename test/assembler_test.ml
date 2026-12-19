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

let () =
  let lines = Parser.parse_lines (read_lines "../samples/program.s") in
  let symbols = Symbols.build lines in
  let words = Encoder.assemble symbols lines in
  let expected =
    [ 0x2408_000al; 0x2409_0000l; 0x0128_4821l; 0x2508_ffffl
    ; 0x1500_fffdl; 0xac09_0000l; 0x8c0a_0000l; 0x0800_0007l
    ]
  in
  if words <> expected then
    failwith
      (Printf.sprintf "assembler_test: got [%s], expected [%s]"
         (String.concat ", " (List.map (Printf.sprintf "%08lx") words))
         (String.concat ", " (List.map (Printf.sprintf "%08lx") expected)));
  Printf.printf "assembler_test: assembled samples/program.s into 8 expected words\n"
