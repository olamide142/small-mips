open Hardcaml

let fail message = failwith ("core_test: " ^ message)

let check32 label expected actual =
  if not (Int32.equal expected actual)
  then fail (Printf.sprintf "%s: expected 0x%08lx, got 0x%08lx" label expected actual)

let encode instruction =
  match Mips_isa.Encoding.encode instruction with
  | Ok word -> word
  | Error _ -> fail "test instruction failed to encode"

let i op rs rt immediate = Mips_isa.Instruction.I { op; rs; rt; immediate }
let r op rd rs rt = Mips_isa.Instruction.R { op; rd; rs; rt }
let j op target = Mips_isa.Instruction.J { op; target }

module Sum_program = struct
  let words =
    List.map encode
      [ i IAddiu 0 8 10
      ; i IAddiu 0 9 0
      ; r RAddu 9 9 8
      ; i IAddiu 8 8 (-1)
      ; i IBne 8 0 (-3)
      ; i ISw 0 9 0
      ; i ILw 0 10 0
      ; j Jump 7
      ]
end

module Small_ram = struct let word_count = 16 end
module Sum_system = Mips_system.System.Make (Sum_program) (Small_ram)

module Link_program = struct
  let words =
    List.map encode
      [ i IAddiu 0 8 1
      ; i IAddiu 0 9 1
      ; i IBeq 8 9 1
      ; i IAddiu 0 10 99
      ; j Jump_link 7
      ; i ISw 0 31 4
      ; j Jump 9
      ; i IAddiu 0 2 7
      ; Mips_isa.Instruction.Jr { rs = 31 }
      ; j Jump 9
      ]
end

module Link_system = Mips_system.System.Make (Link_program) (Small_ram)

module Fault_program = struct
  let words =
    List.map encode
      [ i IAddiu 0 8 55
      ; i ISw 0 8 2
      ; i IAddiu 0 9 1
      ]
end

module Fault_system = Mips_system.System.Make (Fault_program) (Small_ram)

module Illegal_program = struct
  let words = [ Int32.shift_left 0x3fl 26 ]
end

module Illegal_system = Mips_system.System.Make (Illegal_program) (Small_ram)

module type Hardware_system = sig
  module I : Interface.S
  module O : Interface.S
  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end

module Sim (System : Hardware_system) = struct
  let create () =
    let module C = Circuit.With_interface (System.I) (System.O) in
    let circuit =
      C.create_exn ~name:"core_test" (fun inputs -> System.create (Scope.create ()) inputs)
    in
    let sim = Cyclesim.create circuit in
    let clock = Cyclesim.in_port sim "clock" in
    let reset = Cyclesim.in_port sim "reset" in
    let pc = Cyclesim.out_port sim "program_counter" in
    let instruction = Cyclesim.out_port sim "instruction" in
    let data_address = Cyclesim.out_port sim "data_address" in
    let data_write_value = Cyclesim.out_port sim "data_write_value" in
    let data_write_enable = Cyclesim.out_port sim "data_write_enable" in
    let data_read_enable = Cyclesim.out_port sim "data_read_enable" in
    let data_read_value = Cyclesim.out_port sim "data_read_value" in
    let register_write_enable = Cyclesim.out_port sim "register_write_enable" in
    let register_write_address = Cyclesim.out_port sim "register_write_address" in
    let register_write_data = Cyclesim.out_port sim "register_write_data" in
    let illegal = Cyclesim.out_port sim "illegal_instruction" in
    let set port width value = port := Bits.of_int ~width value in
    let step () =
      Cyclesim.cycle_before_clock_edge sim;
      Cyclesim.cycle_at_clock_edge sim;
      Cyclesim.cycle_after_clock_edge sim
    in
    set clock 1 0;
    set reset 1 1;
    step ();
    set reset 1 0;
    step, pc, instruction, data_address, data_write_value, data_write_enable,
    data_read_enable, data_read_value, register_write_enable,
    register_write_address, register_write_data, illegal
end

type model = { registers : int32 array; memory : int32 array; mutable pc : int32 }

type effects =
  { next_pc : int32
  ; register_write : (int * int32) option
  ; memory_read : (int * int32) option
  ; memory_write : (int * int32) option
  }

let new_model () = { registers = Array.make 32 0l; memory = Array.make 16 0l; pc = 0l }

let unsigned32 value = Int64.logand (Int64.of_int32 value) 0xffff_ffffL

let execute_model model bits =
  let open Mips_isa.Instruction in
  let instruction =
    match Mips_isa.Encoding.decode bits with
    | Ok instruction -> instruction
    | Error _ -> fail "reference model could not decode instruction"
  in
  let pc4 = Int32.add model.pc 4l in
  let next_pc = ref pc4 in
  let register_write = ref None in
  let memory_read = ref None in
  let memory_write = ref None in
  let read register = model.registers.(register) in
  let write register value =
    if register <> 0 then register_write := Some (register, value)
  in
  let memory_index address =
    let address_int = Int32.to_int address in
    if address_int < 0 || address_int mod 4 <> 0 || address_int >= Array.length model.memory * 4
    then fail "reference program used invalid data address";
    address_int / 4
  in
  (match instruction with
   | Mips_isa.Instruction.R { op; rd; rs; rt } ->
       let a = read rs and b = read rt in
       let value =
         match op with
         | RAdd | RAddu -> Int32.add a b
         | RSub | RSubu -> Int32.sub a b
         | RAnd -> Int32.logand a b
         | ROr -> Int32.logor a b
         | RXor -> Int32.logxor a b
         | RNor -> Int32.lognot (Int32.logor a b)
         | RSlt -> if a < b then 1l else 0l
         | RSltu -> if unsigned32 a < unsigned32 b then 1l else 0l
       in
       write rd value
   | Shift { op; rd; rt; amount } ->
       let source = read rt in
       let value =
         match op with
         | Shift_left -> Int32.shift_left source amount
         | Shift_right -> Int32.shift_right_logical source amount
         | Shift_arithmetic_right -> Int32.shift_right source amount
       in
       write rd value
   | Jr { rs } -> next_pc := read rs
   | I { op; rs; rt; immediate } ->
       let a = read rs and b = read rt in
       (match op with
        | IAddi | IAddiu -> write rt (Int32.add a (Int32.of_int immediate))
        | IAndi -> write rt (Int32.logand a (Int32.of_int immediate))
        | IOri -> write rt (Int32.logor a (Int32.of_int immediate))
        | ILw ->
            let address = Int32.add a (Int32.of_int immediate) in
            let index = memory_index address in
            memory_read := Some (index, model.memory.(index));
            write rt model.memory.(index)
        | ISw ->
            let address = Int32.add a (Int32.of_int immediate) in
            memory_write := Some (memory_index address, b)
        | IBeq when Int32.equal a b ->
            next_pc := Int32.add pc4 (Int32.of_int (immediate * 4))
        | IBne when not (Int32.equal a b) ->
            next_pc := Int32.add pc4 (Int32.of_int (immediate * 4))
        | IBeq | IBne -> ())
   | Lui { rt; immediate } ->
       write rt (Int32.shift_left (Int32.of_int immediate) 16)
   | J { op; target } ->
       let address =
         Int32.logor (Int32.logand pc4 0xf000_0000l)
           (Int32.shift_left (Int32.of_int target) 2)
       in
       (match op with
        | Jump -> next_pc := address
        | Jump_link -> write 31 pc4; next_pc := address));
  { next_pc = !next_pc
  ; register_write = !register_write
  ; memory_read = !memory_read
  ; memory_write = !memory_write
  }

let commit_model model effects =
  (match effects.register_write with
   | None -> ()
   | Some (register, value) -> model.registers.(register) <- value);
  (match effects.memory_write with
   | None -> ()
   | Some (address, value) -> model.memory.(address) <- value);
  model.pc <- effects.next_pc

let run_against_model ~name ~steps model step pc instruction data_address data_write_value
    data_write_enable data_read_enable data_read_value register_write_enable
    register_write_address register_write_data illegal =
  for cycle = 0 to steps - 1 do
    check32 (name ^ " pre-edge PC") model.pc (Bits.to_int32 !pc);
    let effects = execute_model model (Bits.to_int32 !instruction) in
    let expected_reg_enable = if Option.is_some effects.register_write then 1 else 0 in
    if Bits.to_int !register_write_enable <> expected_reg_enable
    then fail (name ^ ": wrong register write enable");
    (match effects.register_write with
     | None -> ()
     | Some (register, value) ->
         if Bits.to_int !register_write_address <> register
         then fail (name ^ ": wrong register write address");
         check32 (name ^ " register write data") value (Bits.to_int32 !register_write_data));
    let expected_read_enable = if Option.is_some effects.memory_read then 1 else 0 in
    let expected_write_enable = if Option.is_some effects.memory_write then 1 else 0 in
    if Bits.to_int !data_read_enable <> expected_read_enable
    then fail (name ^ ": wrong memory read enable");
    if Bits.to_int !data_write_enable <> expected_write_enable
    then fail (name ^ ": wrong memory write enable");
    (match effects.memory_read with
     | None -> ()
     | Some (address, value) ->
         check32 (name ^ " read address") (Int32.of_int (address * 4)) (Bits.to_int32 !data_address);
         check32 (name ^ " read value") value (Bits.to_int32 !data_read_value));
    (match effects.memory_write with
     | None -> ()
     | Some (address, value) ->
         check32 (name ^ " write address") (Int32.of_int (address * 4)) (Bits.to_int32 !data_address);
         check32 (name ^ " write value") value (Bits.to_int32 !data_write_value));
    if Bits.to_int !illegal <> 0 then fail (name ^ ": unexpected illegal instruction");
    step ();
    commit_model model effects;
    check32 (Printf.sprintf "%s post-edge PC at cycle %d" name cycle)
      model.pc (Bits.to_int32 !pc)
  done

let () =
  let module Sum_sim = Sim (Sum_system) in
  let (sum_step, sum_pc, sum_instruction, sum_address, sum_write_value,
       sum_write_enable, sum_read_enable, sum_read_value, sum_reg_write_enable,
       sum_reg_write_address, sum_reg_write_data, sum_illegal) =
    Sum_sim.create ()
  in
  let sum_model = new_model () in
  run_against_model ~name:"sum program" ~steps:45 sum_model sum_step sum_pc
    sum_instruction sum_address sum_write_value sum_write_enable sum_read_enable
    sum_read_value sum_reg_write_enable sum_reg_write_address sum_reg_write_data sum_illegal;
  check32 "sum final accumulator" 55l sum_model.registers.(9);
  check32 "sum final counter" 0l sum_model.registers.(8);
  check32 "sum loaded result" 55l sum_model.registers.(10);
  check32 "sum stored memory word" 55l sum_model.memory.(0);

  let module Link_sim = Sim (Link_system) in
  let (link_step, link_pc, link_instruction, link_address, link_data,
       link_write_enable, link_read_enable, link_read_value, link_reg_write_enable,
       link_reg_write_address, link_reg_write_data, link_illegal) =
    Link_sim.create ()
  in
  let link_model = new_model () in
  run_against_model ~name:"branch and link program" ~steps:15 link_model link_step link_pc
    link_instruction link_address link_data link_write_enable link_read_enable
    link_read_value link_reg_write_enable link_reg_write_address link_reg_write_data link_illegal;
  check32 "jal return address" 20l link_model.registers.(31);
  check32 "subroutine result" 7l link_model.registers.(2);
  check32 "jal return address stored" 20l link_model.memory.(1);
  check32 "beq skipped the untaken path" 0l link_model.registers.(10);

  let module Fault_sim = Sim (Fault_system) in
  let (fault_step, fault_pc, _fault_instruction, _fault_address, _fault_data,
       fault_write_enable, _fault_read_enable, _fault_read_value, _fault_reg_write_enable,
       _fault_reg_write_address, _fault_reg_write_data, fault_illegal) =
    Fault_sim.create ()
  in
  fault_step ();
  check32 "misaligned store instruction address" 4l (Bits.to_int32 !fault_pc);
  if Bits.to_int !fault_illegal <> 1 then fail "misaligned store did not fault";
  if Bits.to_int !fault_write_enable <> 0 then fail "faulting store asserted write enable";
  fault_step ();
  check32 "PC holds on memory fault" 4l (Bits.to_int32 !fault_pc);
  if Bits.to_int !fault_write_enable <> 0 then fail "faulting store kept asserting write enable";

  let module Illegal_sim = Sim (Illegal_system) in
  let (illegal_step, illegal_pc, _illegal_instruction, _illegal_address,
       _illegal_data, illegal_write_enable, _illegal_read_enable, _illegal_read_value,
       illegal_reg_write_enable, _illegal_reg_write_address, _illegal_reg_write_data,
       illegal_flag) =
    Illegal_sim.create ()
  in
  if Bits.to_int !illegal_flag <> 1 then fail "unknown opcode did not raise illegal_instruction";
  if Bits.to_int !illegal_write_enable <> 0 then fail "unknown opcode asserted memory write";
  if Bits.to_int !illegal_reg_write_enable <> 0 then fail "unknown opcode asserted register write";
  illegal_step ();
  check32 "PC holds on unknown opcode" 0l (Bits.to_int32 !illegal_pc);
  Printf.printf "core_test: passed reference-model programs and fault side-effect checks\n"
