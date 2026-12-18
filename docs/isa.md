# Instruction set

All instructions are 32 bits. The primary opcode is bits 31–26. A zero primary opcode selects an R-type instruction whose operation is identified by the function code in bits 5–0.

## Supported operations

| Family | Operations |
| --- | --- |
| R-type | `add`, `addu`, `sub`, `subu`, `and`, `or`, `xor`, `nor`, `slt`, `sltu` |
| Shift | `sll`, `srl` |
| Register jump | `jr` |
| I-type | `addi`, `andi`, `ori`, `lw`, `sw`, `beq`, `bne`, `lui` |
| J-type | `j`, `jal` |

Registers are numbered 0–31. The model treats register zero like any other register number; architectural write suppression belongs to execution semantics. `addi`, memory offsets, and branch offsets use signed 16-bit values. `andi`, `ori`, and `lui` use unsigned 16-bit values. `j` and `jal` carry the raw unsigned 26-bit target field. Branch offsets are encoded as supplied; no PC-relative address calculation occurs here.

The module models encodings only. It does not assert arithmetic overflow behavior, alignment, branch target calculation, or memory semantics.
