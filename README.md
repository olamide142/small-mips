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

## Architectural assumptions

The supported instruction subset and execution rules are listed in [docs/isa.md](docs/isa.md). In particular, execution has no branch delay slots, arithmetic wraps at 32 bits, and aligned in-range word accesses are required. Full MIPS32 overflow exceptions and other privileged features are outside this educational model.

The Hardcaml components elaborate hardware; the assembler is an ordinary OCaml executable. The current simulation tests cover individual components and the integrated processor.

## TODO
Muticycle Processor
Pipelined Processor
