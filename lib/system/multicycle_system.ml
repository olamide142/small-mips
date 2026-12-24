(* The multicycle core of Chapter 15 attached to the instruction ROM and data RAM. *)
module Make = Retiring_system.Make (Mips_cpu.Multicycle_core)
