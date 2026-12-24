(* The five-stage pipeline of Chapter 16 attached to the instruction ROM and data RAM. *)
module Make = Retiring_system.Make (Mips_cpu.Pipeline_core)
