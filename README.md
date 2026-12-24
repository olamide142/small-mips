# small-mips
In an attempt to learn Hardcaml i wrote this MIPS-like processor built from OCaml and Hardcaml. The project separates arithmetic, combinational logic, control, storage, memory, CPU integration, ISA software, and assembler tooling into Dune libraries.

## Build and run checks

```sh
dune build
dune runtest
```

## Assemble a program

The assembler supports the instruction subset in [docs/isa.md](docs/isa.md), labels, `$zero`–`$ra` register aliases, comments beginning with `#`, and word accesses such as `lw $t0, 4($sp)`.

```sh
dune exec tools/assembler/main.exe -- samples/program.s
```

This writes `samples/program.hex`. Use the words from that file as the `int32 list` for the instruction ROM when elaborating a system.

## Hardware structure

- `Mips_cpu.Core` is the single-cycle datapath and control integration. Its instruction and data memory ports are explicit.
- `Mips_system.System.Make (Program) (Memory)` connects the core to a combinational-read instruction ROM and a small register-based data RAM.
- `Program.words` supplies the ROM contents as 32-bit `int32` words. `Memory.word_count` sets the RAM size.

For example, instantiate the system with a module whose `words` value is the assembler output and a memory module with `word_count = 256`.

### Multicycle and pipelined cores

Two further microarchitectures implement the same ISA and share the port contract in `Mips_cpu.Retiring_core`:

- `Mips_cpu.Multicycle_core` (book chapter 15) runs one instruction at a time through an 11-state controller (Fetch, Decode, execute, memory, writeback, Fault). The IR, Seq, A, B, BT, ALUOut and MDR scratch registers carry values between cycles, and a single ALU is reused for PC + 4, branch targets, addresses and the instruction's own operation. The PC is held until the instruction retires. Instructions take 3–5 cycles.
- `Mips_cpu.Pipeline_core` (book chapter 16) is a five-stage, in-order pipeline (IF, ID, EX, MEM, WB). It has EX/MEM, MEM/WB and WB-to-ID forwarding, a one-cycle load-use interlock, and predicts PC + 4, redirecting from EX with a two-cycle flush. Stores write RAM in WB and win the single data port over a younger load or store. Faults travel down the pipeline as tokens and stop the machine precisely when they reach WB.

`Mips_system.Multicycle_system.Make` and `Mips_system.Pipeline_system.Make` take the same `Program` and `Memory` arguments as `System.Make`. Both cores expose `retire_*` ports that describe the instruction committing on the next edge, plus `committed_pc`, `fault_valid`, `fault_pc` and `halted`. `test/retirement_test.ml` uses these ports to step the reference model in `test/architectural_model.ml` once per retirement.

To generate Verilog for a particular core:

```sh
dune exec ./generate.exe -- --core pipeline program.hex small_mips_pipeline.v
```

`--core` accepts `single` (the default), `multicycle` or `pipeline`.

## Architectural assumptions

The supported instruction subset and execution rules are listed in [docs/isa.md](docs/isa.md). In particular, execution has no branch delay slots, arithmetic wraps at 32 bits, and aligned in-range word accesses are required. Full MIPS32 overflow exceptions and other privileged features are outside this educational model.

The Hardcaml components elaborate hardware; the assembler is an ordinary OCaml executable. The simulation tests cover individual components, the integrated single-cycle processor and the multicycle and pipelined cores. Those last two are checked against the reference model on the sample programs, on precise-fault cases, on directed hazard cases, on a reset in mid-flight and on 150 random programs.
