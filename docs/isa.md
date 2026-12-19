# Instruction set

All instructions are 32 bits. The primary opcode is bits 31–26. A zero primary opcode selects an R-type instruction whose operation is identified by the function code in bits 5–0.

## Supported operations

| Family | Operations |
| --- | --- |
| R-type | `add`, `addu`, `sub`, `subu`, `and`, `or`, `xor`, `nor`, `slt`, `sltu` |
| Shift | `sll`, `srl`, `sra` |
| Register jump | `jr` |
| I-type | `addi`, `addiu`, `andi`, `ori`, `lw`, `sw`, `beq`, `bne`, `lui` |
| J-type | `j`, `jal` |

The execution model hardwires register zero to zero. `addi`, `add`, and `sub` currently use 32-bit wraparound arithmetic; signed overflow traps are not implemented. `addiu`, `addu`, and `subu` also wrap modulo (2^{32}). `addi`/`addiu`, memory offsets, and branch offsets use signed 16-bit values. `andi`, `ori`, and `lui` use unsigned 16-bit values. Branches use the educational no-delay-slot semantics and compute `PC + 4 + (signExtend(immediate) << 2)`. `j` and `jal` use the high four bits of `PC + 4`, the encoded target, and two zero alignment bits. Word loads and stores must be aligned and in range; invalid accesses fault and do not commit a register write, memory write, or PC update.

These are the implemented educational-subset semantics, not full MIPS32 exception or delay-slot behavior.
