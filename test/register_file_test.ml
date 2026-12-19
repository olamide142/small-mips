open Hardcaml

let data_width = 32
let register_count = 32

let fail message = failwith ("register_file_test: " ^ message)

let expect_int32 label expected actual =
  if not (Int32.equal expected actual)
  then
    fail
      (Printf.sprintf "%s: expected 0x%08lx, got 0x%08lx" label expected actual)

let random_int32 state =
  let byte () = Random.State.int state 256 |> Int32.of_int in
  Int32.logor (Int32.shift_left (byte ()) 24)
    (Int32.logor (Int32.shift_left (byte ()) 16)
       (Int32.logor (Int32.shift_left (byte ()) 8) (byte ())))

let () =
  let module C = Circuit.With_interface (Mips_storage.Register_file.I) (Mips_storage.Register_file.O) in
  let circuit =
    C.create_exn ~name:"register_file_test" (fun inputs ->
      Mips_storage.Register_file.create (Scope.create ()) inputs)
  in
  let sim = Cyclesim.create circuit in
  let clock = Cyclesim.in_port sim "clock" in
  let reset = Cyclesim.in_port sim "reset" in
  let read_address_1 = Cyclesim.in_port sim "read_address_1" in
  let read_address_2 = Cyclesim.in_port sim "read_address_2" in
  let write_address = Cyclesim.in_port sim "write_address" in
  let write_data = Cyclesim.in_port sim "write_data" in
  let write_enable = Cyclesim.in_port sim "write_enable" in
  let read_data_1 = Cyclesim.out_port sim "read_data_1" in
  let read_data_2 = Cyclesim.out_port sim "read_data_2" in
  let registers = Array.make register_count 0l in
  let put port width value = port := Bits.of_int ~width value in
  let put32 port value = port := Bits.of_int32 ~width:data_width value in
  let get32 port = Bits.to_int32 !port in
  let prepare_reads address1 address2 =
    put read_address_1 5 address1;
    put read_address_2 5 address2;
    Cyclesim.cycle_before_clock_edge sim;
    Cyclesim.cycle_after_clock_edge sim
  in
  let advance () =
    Cyclesim.cycle_before_clock_edge sim;
    Cyclesim.cycle_at_clock_edge sim;
    Cyclesim.cycle_after_clock_edge sim
  in
  let check_reads address1 address2 =
    prepare_reads address1 address2;
    expect_int32 "read port 1" registers.(address1) (get32 read_data_1);
    expect_int32 "read port 2" registers.(address2) (get32 read_data_2)
  in
  put clock 1 0;
  put reset 1 1;
  put write_enable 1 0;
  put write_address 5 0;
  put32 write_data 0l;
  advance ();
  put reset 1 0;
  for address = 0 to register_count - 1 do
    check_reads address address
  done;

  (* A write becomes visible at the active edge, not before it. *)
  put write_enable 1 1;
  put write_address 5 5;
  put32 write_data 0x1234_5678l;
  prepare_reads 5 0;
  expect_int32 "old value before write edge" 0l (get32 read_data_1);
  Cyclesim.cycle_at_clock_edge sim;
  registers.(5) <- 0x1234_5678l;
  Cyclesim.cycle_after_clock_edge sim;
  expect_int32 "new value after write edge" registers.(5) (get32 read_data_1);

  (* Disabled writes and writes to register zero do not alter stored state. *)
  put write_enable 1 0;
  put write_address 5 5;
  put32 write_data 0x7654_3210l;
  advance ();
  check_reads 5 0;
  put write_enable 1 1;
  put write_address 5 0;
  put32 write_data 0xdead_beefl;
  advance ();
  check_reads 0 5;

  (* Both read ports work at once, and changing their addresses needs no edge. *)
  put write_address 5 6;
  put32 write_data 0x0bad_f00dl;
  advance ();
  registers.(6) <- 0x0bad_f00dl;
  put write_enable 1 0;
  prepare_reads 5 6;
  expect_int32 "concurrent read port 1" registers.(5) (get32 read_data_1);
  expect_int32 "concurrent read port 2" registers.(6) (get32 read_data_2);
  prepare_reads 6 5;
  expect_int32 "combinational address change port 1" registers.(6) (get32 read_data_1);
  expect_int32 "combinational address change port 2" registers.(5) (get32 read_data_2);

  (* Deterministic randomized write/read checks against a software model. *)
  let state = Random.State.make [| 0x51a7 |] in
  for _iteration = 0 to 499 do
    let address1 = Random.State.int state register_count in
    let address2 = Random.State.int state register_count in
    let write_index = Random.State.int state register_count in
    let enabled = Random.State.bool state in
    let data = random_int32 state in
    put read_address_1 5 address1;
    put read_address_2 5 address2;
    put write_address 5 write_index;
    put write_enable 1 (if enabled then 1 else 0);
    put32 write_data data;
    Cyclesim.cycle_before_clock_edge sim;
    Cyclesim.cycle_after_clock_edge sim;
    expect_int32 "random pre-edge read 1" registers.(address1) (get32 read_data_1);
    expect_int32 "random pre-edge read 2" registers.(address2) (get32 read_data_2);
    Cyclesim.cycle_at_clock_edge sim;
    if enabled && write_index <> 0 then registers.(write_index) <- data;
    Cyclesim.cycle_after_clock_edge sim;
    expect_int32 "random post-edge read 1" registers.(address1) (get32 read_data_1);
    expect_int32 "random post-edge read 2" registers.(address2) (get32 read_data_2)
  done;
  Printf.printf "register_file_test: passed 500 randomized cycles and directed scenarios\n"
