# Architecture

This repository starts with a software model of a small, MIPS-like 32-bit ISA. The modules in `lib/isa` are the shared boundary between a future assembler, simulator, and hardware implementation:

- `Opcode` maps the six-bit primary opcode field to instruction families.
- `Funct` maps the six-bit function field used when the primary opcode is zero.
- `Instruction` describes decoded operations with constructors whose operands match their encoding shape.
- `Encoding` converts an instruction to/from an `int32`, rejecting values that do not fit.

The initial subset covers common integer arithmetic/logical R-type operations, shifts and `jr`, immediate arithmetic/logical operations, `lui`, loads/stores, conditional branches, and direct jumps. It intentionally does not model execution, memory, registers, delay slots, or hardware.

Encode then decode a canonical instruction using `Encoding.encode` and `Encoding.decode`. Both return `result`; compare successful decoded values with `Instruction.equal`. Signed immediates decode to signed OCaml integers; `andi`, `ori`, and `lui` immediates decode unsigned. Jump targets are the raw 26-bit field, not a full byte address.
