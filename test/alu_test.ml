open Hardcaml

let fail label expected actual =
  failwith (Printf.sprintf "%s: expected 0x%08lx, got 0x%08lx" label expected actual)

let () =
  let module C = Circuit.With_interface (Mips_arithmetic.Alu.I) (Mips_arithmetic.Alu.O) in
  let circuit =
    C.create_exn ~name:"alu_test" (fun inputs ->
      Mips_arithmetic.Alu.create (Scope.create ()) inputs)
  in
  let sim = Cyclesim.create circuit in
  let operand_a = Cyclesim.in_port sim "operand_a" in
  let operand_b = Cyclesim.in_port sim "operand_b" in
  let operation = Cyclesim.in_port sim "operation" in
  let shift_amount = Cyclesim.in_port sim "shift_amount" in
  let result = Cyclesim.out_port sim "result" in
  let zero = Cyclesim.out_port sim "zero" in
  let carry = Cyclesim.out_port sim "carry" in
  let overflow = Cyclesim.out_port sim "overflow" in
  let set port width value = port := Bits.of_int ~width value in
  let set32 port value = port := Bits.of_int32 ~width:32 value in
  let check name op a b sh expected expected_zero expected_carry expected_overflow =
    set32 operand_a a;
    set32 operand_b b;
    set operation 4 op;
    set shift_amount 5 sh;
    Cyclesim.cycle sim;
    let got = Bits.to_int32 !result in
    if not (Int32.equal got expected) then fail name expected got;
    if Bits.to_int !zero <> expected_zero then failwith (name ^ ": wrong zero flag");
    if Bits.to_int !carry <> expected_carry then failwith (name ^ ": wrong carry flag");
    if Bits.to_int !overflow <> expected_overflow then failwith (name ^ ": wrong overflow flag")
  in
  check "add" 0 10l 20l 0 30l 0 0 0;
  check "add carry wrap" 0 0xffff_ffffl 1l 0 0l 1 1 0;
  check "signed add overflow" 0 0x7fff_ffffl 1l 0 0x8000_0000l 0 0 1;
  check "subtract" 1 10l 20l 0 0xffff_fff6l 0 0 0;
  check "and" 2 0xff00l 0x0ff0l 0 0x0f00l 0 0 0;
  check "or" 3 0xff00l 0x0ff0l 0 0xfff0l 0 0 0;
  check "xor" 4 43690l 21845l 0 0xffffl 0 0 0;
  check "nor" 5 0l 0l 0 0xffff_ffffl 0 0 0;
  check "signed less than" 6 0xffff_ffffl 1l 0 1l 0 0 0;
  check "unsigned less than" 7 0xffff_ffffl 1l 0 0l 1 0 0;
  check "shift left" 8 0l 1l 31 0x8000_0000l 0 0 0;
  check "logical shift right" 9 0l 0x8000_0000l 1 0x4000_0000l 0 0 0;
  check "arithmetic shift right" 10 0l 0x8000_0000l 1 0xc000_0000l 0 0 0;
  check "lui" 11 0l 0xff80l 0 0xff80_0000l 0 0 0;
  Printf.printf "alu_test: passed directed ALU operations and flag checks\n"
