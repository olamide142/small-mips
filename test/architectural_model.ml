(* Sequential reference model of the educational ISA.

   One [step] executes one architectural instruction. The model fetches from
   its own copy of the program image using its own PC, so a checker never
   trusts the hardware's choice of instruction. It knows nothing about
   pipeline stages, forwarding or hazards: a microarchitectural bug cannot be
   repeated here. Faults are returned as values so fault tests can be checked
   differentially, not only by directed assertions. *)

type t =
  { program : int32 array
  ; registers : int32 array
  ; memory : int32 array
  ; mutable pc : int32
  }

type effects =
  { next_pc : int32
  ; register_write : (int * int32) option
  ; memory_read : (int * int32) option (* word index, value *)
  ; memory_write : (int * int32) option (* word index, value *)
  }

type fault =
  | Fetch_fault
  | Unsupported_instruction
  | Data_address_fault

let fault_to_string = function
  | Fetch_fault -> "fetch fault"
  | Unsupported_instruction -> "unsupported instruction"
  | Data_address_fault -> "data address fault"

let create ~program ~memory_words =
  { program = Array.of_list program
  ; registers = Array.make 32 0l
  ; memory = Array.make memory_words 0l
  ; pc = 0l
  }

let unsigned32 value = Int64.logand (Int64.of_int32 value) 0xffff_ffffL

let fetch model =
  let pc = unsigned32 model.pc in
  if Int64.rem pc 4L <> 0L || Int64.div pc 4L >= Int64.of_int (Array.length model.program)
  then Error Fetch_fault
  else Ok model.program.(Int64.to_int (Int64.div pc 4L))

exception Fault of fault

let execute model bits =
  let open Mips_isa.Instruction in
  let instruction =
    match Mips_isa.Encoding.decode bits with
    | Ok instruction -> instruction
    | Error _ -> raise (Fault Unsupported_instruction)
  in
  let pc4 = Int32.add model.pc 4l in
  let next_pc = ref pc4 in
  let register_write = ref None in
  let memory_read = ref None in
  let memory_write = ref None in
  let read register = model.registers.(register) in
  let write register value = if register <> 0 then register_write := Some (register, value) in
  let memory_index address =
    let address = unsigned32 address in
    if Int64.rem address 4L <> 0L
       || Int64.div address 4L >= Int64.of_int (Array.length model.memory)
    then raise (Fault Data_address_fault);
    Int64.to_int (Int64.div address 4L)
  in
  (match instruction with
   | R { op; rd; rs; rt } ->
     let a = read rs and b = read rt in
     write rd
       (match op with
        | RAdd | RAddu -> Int32.add a b
        | RSub | RSubu -> Int32.sub a b
        | RAnd -> Int32.logand a b
        | ROr -> Int32.logor a b
        | RXor -> Int32.logxor a b
        | RNor -> Int32.lognot (Int32.logor a b)
        | RSlt -> if Int32.compare a b < 0 then 1l else 0l
        | RSltu -> if Int64.compare (unsigned32 a) (unsigned32 b) < 0 then 1l else 0l)
   | Shift { op; rd; rt; amount } ->
     let source = read rt in
     write rd
       (match op with
        | Shift_left -> Int32.shift_left source amount
        | Shift_right -> Int32.shift_right_logical source amount
        | Shift_arithmetic_right -> Int32.shift_right source amount)
   | Jr { rs } -> next_pc := read rs
   | I { op; rs; rt; immediate } ->
     let a = read rs and b = read rt in
     let offset = Int32.of_int immediate in
     (match op with
      | IAddi | IAddiu -> write rt (Int32.add a offset)
      | IAndi -> write rt (Int32.logand a offset)
      | IOri -> write rt (Int32.logor a offset)
      | ILw ->
        let index = memory_index (Int32.add a offset) in
        memory_read := Some (index, model.memory.(index));
        write rt model.memory.(index)
      | ISw -> memory_write := Some (memory_index (Int32.add a offset), b)
      | IBeq when Int32.equal a b -> next_pc := Int32.add pc4 (Int32.mul offset 4l)
      | IBne when not (Int32.equal a b) -> next_pc := Int32.add pc4 (Int32.mul offset 4l)
      | IBeq | IBne -> ())
   | Lui { rt; immediate } -> write rt (Int32.shift_left (Int32.of_int immediate) 16)
   | J { op; target } ->
     let address =
       Int32.logor (Int32.logand pc4 0xf000_0000l) (Int32.shift_left (Int32.of_int target) 2)
     in
     (match op with
      | Jump -> next_pc := address
      | Jump_link ->
        write 31 pc4;
        next_pc := address));
  { next_pc = !next_pc
  ; register_write = !register_write
  ; memory_read = !memory_read
  ; memory_write = !memory_write
  }

(* The instruction word at the model's PC and the effects it would commit. *)
let step model =
  match fetch model with
  | Error fault -> Error fault
  | Ok bits ->
    (match execute model bits with
     | effects -> Ok (bits, effects)
     | exception Fault fault -> Error fault)

let commit model effects =
  Option.iter (fun (register, value) -> model.registers.(register) <- value)
    effects.register_write;
  Option.iter (fun (index, value) -> model.memory.(index) <- value) effects.memory_write;
  model.pc <- effects.next_pc
