# Instruction formats

Fields are numbered by bit position, with bit 31 most significant.

## R-type

```text
31       26 25    21 20    16 15    11 10     6 5       0
+----------+--------+--------+--------+--------+---------+
| opcode=0 |   rs   |   rt   |   rd   | shamt  | funct   |
+----------+--------+--------+--------+--------+---------+
```

Three-register operations use `rd`, `rs`, and `rt`, with `shamt=0`. Shifts use `rt`, `rd`, and `shamt`, with `rs=0`. `jr` uses `rs`; its other operand fields are zero.

## I-type

```text
31       26 25    21 20    16 15                         0
+----------+--------+--------+----------------------------+
| opcode   |   rs   |   rt   | immediate                  |
+----------+--------+--------+----------------------------+
```

Arithmetic, logical, load/store, and branch instructions use this field structure. `lui` is I-shaped but has no source register, so its `rs` field is encoded as zero and its software constructor stores only `rt` and `immediate`.

## J-type

```text
31       26 25                                          0
+----------+---------------------------------------------+
| opcode   | target                                      |
+----------+---------------------------------------------+
```

The target is preserved as a 26-bit field. Address formation (including high PC bits and alignment) is outside this encoding module.
