open Hardcaml

(* Combinational helpers for the pipeline's dependency logic (Sections 16.6
   and 16.7). They build gates at elaboration time; nothing here searches a
   list of in-flight instructions while the processor runs. *)

(* A token that will write a general-purpose register other than zero. *)
let producer ~valid ~fault ~reg_write ~dest =
  let open Signal in
  valid &: ~:fault &: reg_write &: (dest <>: zero 5)

(* EX-stage operand selection. The younger EX/MEM producer takes priority
   over MEM/WB. Register zero always reads as zero. [unavailable] reports a
   match against an EX/MEM load whose word does not exist yet; the load-use
   interlock guarantees that an advancing consumer never observes it. *)
let bypass_operand ~source ~original ~mem_producer ~mem_dest ~mem_is_load ~mem_value
    ~wb_producer ~wb_dest ~wb_value =
  let open Signal in
  let nonzero = source <>: zero 5 in
  let mem_match = nonzero &: mem_producer &: (mem_dest ==: source) in
  let wb_match = nonzero &: wb_producer &: (wb_dest ==: source) in
  let value =
    mux2 nonzero (mux2 mem_match mem_value (mux2 wb_match wb_value original)) (zero 32)
  in
  value, mem_match &: mem_is_load

(* The register file writes on the clock edge, so an instruction reading in
   ID during the same cycle that WB retires the producer would see the stale
   value. Substitute the value being written. *)
let decode_bypass ~source ~register_value ~write_enable ~write_address ~write_data =
  let open Signal in
  mux2 (write_enable &: (write_address ==: source) &: (source <>: zero 5))
    write_data register_value

(* A load in EX whose destination is read by the instruction in ID. The
   loaded word only exists after MEM, so ID must hold for one cycle. *)
let load_use ~ex_valid ~ex_fault ~ex_mem_read ~ex_reg_write ~ex_dest ~id_valid ~id_fault
    ~id_rs ~id_rt ~uses_rs ~uses_rt =
  let open Signal in
  let load_producer =
    producer ~valid:ex_valid ~fault:ex_fault ~reg_write:ex_reg_write ~dest:ex_dest
    &: ex_mem_read
  in
  let dependency =
    (uses_rs &: (id_rs ==: ex_dest)) |: (uses_rt &: (id_rt ==: ex_dest))
  in
  load_producer &: id_valid &: ~:id_fault &: dependency
