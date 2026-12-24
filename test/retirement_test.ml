open Hardcaml
module Model = Architectural_model

(* Retirement-aligned verification of the multicycle (Chapter 15) and
   pipelined (Chapter 16) cores.

   The reference model advances once per retiring instruction, not once per
   clock cycle. On every cycle the checker also confirms that the physical
   register-file and RAM write enables agree with the retirement event, so a
   core cannot report one thing on its debug ports and do another. *)

let fail fmt = Printf.ksprintf (fun message -> failwith ("retirement_test: " ^ message)) fmt

let check32 label expected actual =
  if not (Int32.equal expected actual)
  then fail "%s: expected 0x%08lx, got 0x%08lx" label expected actual

let check_int label expected actual =
  if expected <> actual then fail "%s: expected %d, got %d" label expected actual

let encode instruction =
  match Mips_isa.Encoding.encode instruction with
  | Ok word -> word
  | Error _ -> fail "test instruction failed to encode"

let i op rs rt immediate = encode (Mips_isa.Instruction.I { op; rs; rt; immediate })
let r op rd rs rt = encode (Mips_isa.Instruction.R { op; rd; rs; rt })
let shift op rd rt amount = encode (Mips_isa.Instruction.Shift { op; rd; rt; amount })
let lui rt immediate = encode (Mips_isa.Instruction.Lui { rt; immediate })
let j op target = encode (Mips_isa.Instruction.J { op; target })
let jr rs = encode (Mips_isa.Instruction.Jr { rs })
let unsupported_word = Int32.shift_left 0x3fl 26

let memory_words = 16

module type System = sig
  module I : Interface.S
  module O : Interface.S

  val create : Scope.t -> Signal.t I.t -> Signal.t O.t
end

module type Design = sig
  val name : string

  module Make
      (_ : Mips_memory.Instruction_rom.Contents)
      (_ : Mips_memory.Data_memory.Configuration) : System
end

module Multicycle = struct
  let name = "multicycle"

  module Make = Mips_system.Multicycle_system.Make
end

module Pipeline = struct
  let name = "pipeline"

  module Make = Mips_system.Pipeline_system.Make
end

type sim =
  { cycle : unit -> unit (* evaluate before the edge, then clock *)
  ; before : unit -> unit
  ; edge : unit -> unit
  ; reset : unit -> unit
  ; port : string -> Bits.t ref (* sampled before the edge *)
  ; after : string -> Bits.t ref (* sampled after the edge *)
  }

let make_sim (module D : Design) program =
  let module Program = struct let words = program end in
  let module Ram = struct let word_count = memory_words end in
  let module S = D.Make (Program) (Ram) in
  let module C = Circuit.With_interface (S.I) (S.O) in
  let circuit = C.create_exn ~name:D.name (fun inputs -> S.create (Scope.create ()) inputs) in
  let sim = Cyclesim.create circuit in
  let clock = Cyclesim.in_port sim "clock" in
  let reset_port = Cyclesim.in_port sim "reset" in
  let before () = Cyclesim.cycle_before_clock_edge sim in
  let edge () =
    Cyclesim.cycle_at_clock_edge sim;
    Cyclesim.cycle_after_clock_edge sim
  in
  let reset () =
    reset_port := Bits.vdd;
    before ();
    edge ();
    reset_port := Bits.gnd
  in
  clock := Bits.gnd;
  reset ();
  { cycle = (fun () -> before (); edge ())
  ; before
  ; edge
  ; reset
  ; port = Cyclesim.out_port ~clock_edge:Side.Before sim
  ; after = Cyclesim.out_port ~clock_edge:Side.After sim
  }

type outcome =
  { model : Model.t
  ; retired : int
  ; cycles : int
  ; retire_cycles : int list (* cycle number, from 1, of each retirement *)
  ; fault : int32 option
  ; load_use_stalls : int
  ; memory_stalls : int
  ; redirects : int
  }

(* Run until [retirements] instructions retire or a fault reaches the
   retirement point. Every cycle is checked against the reference model. *)
let check_run ?(cycle_budget = 2000) ~label sim model ~retirements =
  let p = sim.port in
  let bit name = Bits.to_int !(p name) = 1 in
  let word name = Bits.to_int32 !(p name) in
  let small name = Bits.to_int !(p name) in
  let committed_after = sim.after "committed_pc" in
  let halted_after = sim.after "halted" in
  let retired = ref 0 and cycles = ref 0 and fault = ref None in
  let retire_cycles = ref [] in
  let load_use = ref 0 and memory_stalls = ref 0 and redirects = ref 0 in
  while !retired < retirements && Option.is_none !fault do
    if !cycles >= cycle_budget
    then fail "%s: only %d of %d retirements within %d cycles" label !retired retirements
        cycle_budget;
    incr cycles;
    sim.before ();
    let physical_register_write =
      bit "register_write_enable" && small "register_write_address" <> 0
    in
    let physical_memory_write = bit "data_write_enable" in
    if bit "debug_load_use_stall" then incr load_use;
    if bit "debug_memory_stall" then incr memory_stalls;
    if bit "debug_redirect" then incr redirects;
    let tag what = Printf.sprintf "%s cycle %d: %s" label !cycles what in
    if bit "retire_valid"
    then begin
      if bit "fault_valid" then fail "%s" (tag "retirement and fault on the same edge");
      check32 (tag "retiring PC") model.Model.pc (word "retire_pc");
      let bits, effects =
        match Model.step model with
        | Ok result -> result
        | Error f ->
          fail "%s" (tag ("hardware retired an instruction the model faults on: "
                         ^ Model.fault_to_string f))
      in
      check32 (tag "retired instruction") bits (word "retire_instruction");
      check32 (tag "next PC") effects.next_pc (word "retire_next_pc");
      (match effects.register_write with
       | None ->
         if bit "retire_register_write" then fail "%s" (tag "unexpected register write");
         if physical_register_write then fail "%s" (tag "unexpected physical register write")
       | Some (register, value) ->
         if not (bit "retire_register_write") then fail "%s" (tag "missing register write");
         if not physical_register_write then fail "%s" (tag "missing physical register write");
         check_int (tag "register address") register (small "retire_register_address");
         check_int (tag "physical register address") register
           (small "register_write_address");
         check32 (tag "register value") value (word "retire_register_data");
         check32 (tag "physical register value") value (word "register_write_data"));
      (match effects.memory_read with
       | None -> if bit "retire_memory_read" then fail "%s" (tag "unexpected memory read")
       | Some (index, value) ->
         if not (bit "retire_memory_read") then fail "%s" (tag "missing memory read");
         check32 (tag "read address") (Int32.of_int (index * 4))
           (word "retire_memory_address");
         check32 (tag "read value") value (word "retire_memory_read_value"));
      (match effects.memory_write with
       | None ->
         if bit "retire_memory_write" then fail "%s" (tag "unexpected memory write");
         if physical_memory_write then fail "%s" (tag "unexpected physical memory write")
       | Some (index, value) ->
         let address = Int32.of_int (index * 4) in
         if not (bit "retire_memory_write") then fail "%s" (tag "missing memory write");
         if not physical_memory_write then fail "%s" (tag "missing physical memory write");
         check32 (tag "write address") address (word "retire_memory_address");
         check32 (tag "physical write address") address (word "data_address");
         check32 (tag "write value") value (word "retire_memory_write_value");
         check32 (tag "physical write value") value (word "data_write_value"));
      sim.edge ();
      Model.commit model effects;
      incr retired;
      retire_cycles := !cycles :: !retire_cycles
    end
    else if bit "fault_valid"
    then begin
      check32 (tag "fault PC") model.pc (word "fault_pc");
      (match Model.step model with
       | Error _ -> ()
       | Ok _ -> fail "%s" (tag "hardware faulted on an instruction the model executes"));
      if physical_register_write || physical_memory_write
      then fail "%s" (tag "faulting cycle wrote architectural state");
      sim.edge ();
      if Bits.to_int !halted_after <> 1 then fail "%s" (tag "fault did not halt the core");
      fault := Some model.pc
    end
    else begin
      if physical_register_write || physical_memory_write
      then fail "%s" (tag "architectural write without retirement");
      sim.edge ()
    end;
    check32 (tag "committed PC after edge") model.pc (Bits.to_int32 !committed_after)
  done;
  { model
  ; retired = !retired
  ; cycles = !cycles
  ; retire_cycles = List.rev !retire_cycles
  ; fault = !fault
  ; load_use_stalls = !load_use
  ; memory_stalls = !memory_stalls
  ; redirects = !redirects
  }

let run ?cycle_budget design ~label program ~retirements =
  let module D = (val design : Design) in
  let label = D.name ^ " " ^ label in
  let sim = make_sim design program in
  let model = Model.create ~program ~memory_words in
  check_run ?cycle_budget ~label sim model ~retirements

let expect_no_fault label outcome =
  match outcome.fault with
  | None -> ()
  | Some pc -> fail "%s: unexpected fault at PC 0x%08lx" label pc

let expect_fault label ~pc ~retired outcome =
  (match outcome.fault with
   | Some fault_pc -> check32 (label ^ " fault PC") pc fault_pc
   | None -> fail "%s: expected a fault" label);
  check_int (label ^ " retirements before fault") retired outcome.retired

let designs : (module Design) list = [ (module Multicycle); (module Pipeline) ]

(* ------------------------------------------------------------ programs *)

let sum_program =
  [ i IAddiu 0 8 10
  ; i IAddiu 0 9 0
  ; r RAddu 9 9 8
  ; i IAddiu 8 8 (-1)
  ; i IBne 8 0 (-3)
  ; i ISw 0 9 0
  ; i ILw 0 10 0
  ; j Jump 7
  ]

let link_program =
  [ i IAddiu 0 8 1
  ; i IAddiu 0 9 1
  ; i IBeq 8 9 1
  ; i IAddiu 0 10 99
  ; j Jump_link 7
  ; i ISw 0 31 4
  ; j Jump 9
  ; i IAddiu 0 2 7
  ; jr 31
  ; j Jump 9
  ]

let nth_retire_cycle outcome n = List.nth outcome.retire_cycles (n - 1)

(* Programs whose final architectural state and cycle counts the book derives. *)
let book_programs () =
  List.iter
    (fun design ->
      let module D = (val design : Design) in
      let sum = run design ~label:"sum" sum_program ~retirements:45 in
      expect_no_fault "sum" sum;
      let expected_cycles = if D.name = "multicycle" then 127 else 57 in
      check_int (D.name ^ " sum cycles through the load") expected_cycles
        (nth_retire_cycle sum 34);
      check32 (D.name ^ " sum counter") 0l sum.model.registers.(8);
      check32 (D.name ^ " sum accumulator") 55l sum.model.registers.(9);
      check32 (D.name ^ " sum loaded value") 55l sum.model.registers.(10);
      check32 (D.name ^ " sum memory word") 55l sum.model.memory.(0);
      check32 (D.name ^ " sum self-loop PC") 28l sum.model.pc;
      if D.name = "multicycle"
      then
        (* A jump to itself still retires, every three cycles. *)
        check_int "multicycle self-loop retirement interval" 3
          (nth_retire_cycle sum 45 - nth_retire_cycle sum 44);
      let link = run design ~label:"branch and link" link_program ~retirements:15 in
      expect_no_fault "link" link;
      let expected_cycles = if D.name = "multicycle" then 49 else 39 in
      check_int (D.name ^ " link cycles") expected_cycles link.cycles;
      check32 (D.name ^ " link return address") 20l link.model.registers.(31);
      check32 (D.name ^ " link subroutine result") 7l link.model.registers.(2);
      check32 (D.name ^ " link skipped instruction") 0l link.model.registers.(10);
      check32 (D.name ^ " link stored return address") 20l link.model.memory.(1);
      check32 (D.name ^ " link final PC") 36l link.model.pc)
    designs

(* Precise faults: older effects commit, the faulting and younger ones do not. *)
let fault_programs () =
  List.iter
    (fun design ->
      let module D = (val design : Design) in
      let label what = D.name ^ " " ^ what in
      let misaligned_store =
        run design ~label:"misaligned store"
          [ i IAddiu 0 8 55; i ISw 0 8 2; i IAddiu 0 9 1 ] ~retirements:10
      in
      expect_fault (label "misaligned store") ~pc:4l ~retired:1 misaligned_store;
      check32 (label "misaligned store left memory") 0l misaligned_store.model.memory.(0);
      let illegal = run design ~label:"unsupported" [ unsupported_word ] ~retirements:5 in
      expect_fault (label "unsupported opcode") ~pc:0l ~retired:0 illegal;
      let older_store =
        run design ~label:"older store, younger bad load"
          [ i IAddiu 0 8 55; i ISw 0 8 0; i ILw 0 9 2; i ISw 0 8 4; j Jump 4 ]
          ~retirements:10
      in
      expect_fault (label "older store") ~pc:8l ~retired:2 older_store;
      check32 (label "older store committed") 55l older_store.model.memory.(0);
      check32 (label "younger store suppressed") 0l older_store.model.memory.(1);
      let out_of_range_load =
        run design ~label:"out-of-range load"
          [ i ILw 0 8 (memory_words * 4); j Jump 1 ] ~retirements:5
      in
      expect_fault (label "out-of-range load") ~pc:0l ~retired:0 out_of_range_load;
      (* jr to an address the ROM cannot serve: the jump retires, the next
         fetch faults at the target. *)
      let bad_target =
        run design ~label:"jr to invalid fetch"
          [ i IAddiu 0 8 400; jr 8; i IAddiu 0 9 1 ] ~retirements:10
      in
      expect_fault (label "jr to invalid fetch") ~pc:400l ~retired:2 bad_target;
      let misaligned_target =
        run design ~label:"jr to misaligned fetch" [ i IAddiu 0 8 6; jr 8; j Jump 2 ]
          ~retirements:10
      in
      expect_fault (label "jr to misaligned fetch") ~pc:6l ~retired:2 misaligned_target)
    designs

(* Directed pipeline timing and hazard cases from Section 16.15. Every run
   is also fully checked against the reference model. *)
let pipeline_hazards () =
  let design = (module Pipeline : Design) in
  let case ?(retirements = 0) ~label ~load_use ~memory_stalls program =
    let retirements = if retirements = 0 then List.length program - 1 else retirements in
    let outcome = run design ~label program ~retirements in
    expect_no_fault label outcome;
    check_int ("pipeline " ^ label ^ " load-use stalls") load_use outcome.load_use_stalls;
    check_int ("pipeline " ^ label ^ " memory-port stalls") memory_stalls
      outcome.memory_stalls;
    outcome
  in
  let self n = j Jump n in
  let independent =
    case ~label:"independent stream" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 1; i IAddiu 0 9 2; i IAddiu 0 10 3; i IAddiu 0 11 4; self 4 ]
  in
  check_int "pipeline independent stream cycles" 8 independent.cycles;
  let forwarded =
    case ~label:"EX/MEM, MEM/WB and WB-to-ID forwarding" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 5 (* producer *)
      ; r RAddu 9 8 8 (* distance 1: EX/MEM *)
      ; r RAddu 10 8 0 (* distance 2: MEM/WB *)
      ; r RAddu 11 0 8 (* distance 3: WB-to-ID bypass *)
      ; self 4
      ]
  in
  check32 "distance 1" 10l forwarded.model.registers.(9);
  check32 "distance 2" 5l forwarded.model.registers.(10);
  check32 "distance 3" 5l forwarded.model.registers.(11);
  check_int "forwarding needs no extra cycles" 8 forwarded.cycles;
  let youngest =
    case ~label:"youngest producer wins" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 1; i IAddiu 8 8 2; r RAddu 9 8 0; self 3 ]
  in
  check32 "youngest producer" 3l youngest.model.registers.(9);
  let two_sources =
    case ~label:"rs and rt from different producers" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 7; i IAddiu 0 9 3; r RSubu 10 8 9; self 3 ]
  in
  check32 "independent bypasses" 4l two_sources.model.registers.(10);
  let load_use =
    case ~label:"load then dependent ALU" ~load_use:1 ~memory_stalls:1
      [ i IAddiu 0 8 42; i ISw 0 8 0; i ILw 0 9 0; r RAddu 10 9 9; self 4 ]
  in
  check32 "loaded value forwarded" 84l load_use.model.registers.(10);
  ignore
    (case ~label:"load then overwrite of the same rt" ~load_use:0 ~memory_stalls:0
       [ i ILw 0 8 0; i IAddiu 0 8 7; self 2 ]);
  ignore
    (case ~label:"load then lui of the same rt" ~load_use:0 ~memory_stalls:0
       [ i ILw 0 8 0; lui 8 3; self 2 ]);
  let shifted =
    case ~label:"load then dependent shift" ~load_use:1 ~memory_stalls:1
      [ i IAddiu 0 8 3; i ISw 0 8 0; i ILw 0 9 0; shift Shift_left 10 9 3; self 4 ]
  in
  check32 "shifted loaded value" 24l shifted.model.registers.(10);
  let store_data =
    case ~label:"load then dependent store data" ~load_use:1 ~memory_stalls:1
      [ i IAddiu 0 8 9; i ISw 0 8 0; i ILw 0 9 0; i ISw 0 9 4; self 4 ]
  in
  check32 "stored loaded value" 9l store_data.model.memory.(1);
  let store_base =
    case ~label:"load then dependent store base" ~load_use:1 ~memory_stalls:1
      [ i IAddiu 0 8 8; i ISw 0 8 0; i ILw 0 9 0; i ISw 9 8 4; self 4 ]
  in
  check32 "store through loaded base" 8l store_base.model.memory.(3);
  ignore
    (case ~label:"load to $zero then use" ~load_use:0 ~memory_stalls:0
       [ i ILw 0 0 0; r RAddu 8 0 0; self 2 ]);
  let zero_write =
    case ~label:"write to $zero then dependent-looking use" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 0 5; r RAddu 8 0 0; self 2 ]
  in
  check32 "$zero stays zero" 0l zero_write.model.registers.(8);
  let adjacent_stores =
    (* S1 (WB) blocks S2 (MEM), then S2 (WB) blocks the load (MEM). *)
    case ~label:"adjacent stores" ~load_use:0 ~memory_stalls:2
      [ i IAddiu 0 8 1; i IAddiu 0 9 2; i ISw 0 8 0; i ISw 0 9 0; i ILw 0 10 0; self 5 ]
  in
  check32 "stores commit in order" 2l adjacent_stores.model.registers.(10);
  let alu_branch =
    case ~label:"ALU producer then bne" ~load_use:0 ~memory_stalls:0
      (* Two no-ops keep the final self-loop jump out of EX before the
         third retirement, so only the branch's redirect is counted. *)
      [ i IAddiu 0 8 1; i IBne 8 0 1; i IAddiu 0 9 99; i IAddiu 0 10 7; 0l; 0l; self 6 ]
      ~retirements:3
  in
  check32 "branch used forwarded operand" 0l alu_branch.model.registers.(9);
  check_int "one taken branch redirect" 1 alu_branch.redirects;
  let alu_jr =
    case ~label:"ALU producer then jr" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 12; jr 8; i IAddiu 0 9 99; self 3 ] ~retirements:3
  in
  check32 "jr used forwarded target" 0l alu_jr.model.registers.(9);
  let load_branch =
    case ~label:"load then dependent beq" ~load_use:1 ~memory_stalls:0
      [ i ILw 0 8 0; i IBeq 8 0 1; i IAddiu 0 9 99; i IAddiu 0 10 7; self 4 ]
      ~retirements:4
  in
  check32 "branch on loaded value" 0l load_branch.model.registers.(9);
  let untaken =
    case ~label:"untaken branch" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 1; i IBeq 8 0 1; i IAddiu 0 9 99; 0l; 0l; self 5 ] ~retirements:3
  in
  check_int "untaken branch does not redirect" 0 untaken.redirects;
  check32 "untaken successor retired" 99l untaken.model.registers.(9);
  let wrong_path_store =
    case ~label:"taken branch over a store" ~load_use:0 ~memory_stalls:0
      [ i IAddiu 0 8 5; i IBeq 0 0 2; i ISw 0 8 0; i ISw 0 8 4; i IAddiu 0 9 1; self 5 ]
      ~retirements:4
  in
  check32 "no speculative store (word 0)" 0l wrong_path_store.model.memory.(0);
  check32 "no speculative store (word 1)" 0l wrong_path_store.model.memory.(1);
  ignore
    (case ~label:"jump over an unsupported word" ~load_use:0 ~memory_stalls:0
       [ j Jump 2; unsupported_word; i IAddiu 0 8 1; self 3 ] ~retirements:3);
  (* Sequential fetch runs past the end of the ROM before the final jump
     resolves; the faulting fetch token must be flushed. *)
  ignore
    (case ~label:"wrong-path fetch past the ROM" ~load_use:0 ~memory_stalls:0
       [ i IAddiu 8 8 1; j Jump 0 ] ~retirements:20);
  let zero_word =
    case ~label:"all-zero word is sll, not a bubble" ~load_use:0 ~memory_stalls:0
      [ 0l; 0l; i IAddiu 0 8 1; self 3 ]
  in
  check_int "zero words retire" 3 zero_word.retired;
  let link =
    case ~label:"jal and jr" ~load_use:0 ~memory_stalls:0
      [ j Jump_link 3; i IAddiu 0 9 5; self 2; i IAddiu 0 8 4; jr 31 ] ~retirements:5
  in
  check32 "link register" 4l link.model.registers.(31);
  check32 "returned and continued" 5l link.model.registers.(9)

(* Reset while every stage holds work: the core restarts from a clean
   architectural state and no stale token retires. *)
let reset_mid_flight () =
  List.iter
    (fun design ->
      let module D = (val design : Design) in
      let sim = make_sim design sum_program in
      for _ = 1 to 13 do
        sim.cycle ()
      done;
      sim.reset ();
      let model = Model.create ~program:sum_program ~memory_words in
      let outcome =
        check_run ~label:(D.name ^ " after mid-flight reset") sim model ~retirements:34
      in
      expect_no_fault "reset" outcome;
      check32 (D.name ^ " sum after reset") 55l outcome.model.registers.(10))
    designs

(* Random straight-line programs with forward branches, dense register reuse
   and loads/stores, compared retirement by retirement with the model. *)
let random_programs () =
  let state = Random.State.make [| 2026 |] in
  let pick list = List.nth list (Random.State.int state (List.length list)) in
  let reg () = Random.State.int state 6 (* $zero and five live registers *) in
  let generate length =
    List.init length (fun index ->
      if index = length - 1
      then j Jump index
      else
        let remaining = length - index - 2 in
        match Random.State.int state 12 with
        | 0 | 1 | 2 ->
          r
            (pick Mips_isa.Instruction.[ RAdd; RAddu; RSub; RSubu; RAnd; ROr; RXor; RNor; RSlt; RSltu ])
            (reg ()) (reg ()) (reg ())
        | 3 ->
          shift
            (pick Mips_isa.Instruction.[ Shift_left; Shift_right; Shift_arithmetic_right ])
            (reg ()) (reg ()) (Random.State.int state 32)
        | 4 | 5 ->
          i (pick Mips_isa.Instruction.[ IAddi; IAddiu ]) (reg ()) (reg ())
            (Random.State.int state 65536 - 32768)
        | 6 ->
          i (pick Mips_isa.Instruction.[ IAndi; IOri ]) (reg ()) (reg ())
            (Random.State.int state 65536)
        | 7 -> lui (reg ()) (Random.State.int state 65536)
        | 8 | 9 -> i ILw 0 (reg ()) (4 * Random.State.int state memory_words)
        | 10 -> i ISw 0 (reg ()) (4 * Random.State.int state memory_words)
        | _ ->
          i (pick Mips_isa.Instruction.[ IBeq; IBne ]) (reg ()) (reg ())
            (Random.State.int state (remaining + 1)))
  in
  for trial = 1 to 150 do
    let program = generate (10 + Random.State.int state 30) in
    List.iter
      (fun design ->
        let outcome =
          run design ~label:(Printf.sprintf "random program %d" trial) program
            ~retirements:60
        in
        expect_no_fault "random" outcome)
      designs
  done

let () =
  book_programs ();
  fault_programs ();
  pipeline_hazards ();
  reset_mid_flight ();
  random_programs ();
  print_endline
    "retirement_test: multicycle and pipeline match the reference model (book programs, \
     faults, hazards, reset, 150 random programs)"
