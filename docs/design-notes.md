# MIST-S design notes

The scalar core is the MIST-ES core with atomics; the capability unit is a module of its own. The instructions are described in the
[README](../README.md).

## Scalar core

`shared/mist_es/rtl/mist_es_core.sv`: one instruction at a time, a fetch and an execute cycle for most instructions. Memories are
synchronous: address in one cycle, data in the next. Interrupts are taken between instructions. The parameters `CAP` and
`CAP_TRAP` connect the capability unit; with `CAP=0` the module is the one of the other cores of the family.

## Bounds check

| Cycle | Load or store | Atomic |
| :---: | :--- | :--- |
| Execute | Address to a register; the unit prepares the limit for this number of bytes | the same |
| Next | Two comparisons from registers: `cap_base` <= address < limit. The access is presented in this cycle only if both hold | the same |

- **Limit:** the smaller of `cap_base + cap_len` and the end of the address space, minus the number of bytes, plus 1. So one
  comparison covers the last byte, wrap-around included.
- **Misaligned accesses:** the check covers all bytes of the access before the first word is accessed.
- **Cost:** one clock cycle for each load and store; none for atomics.

## Capability unit

`rtl/mist_s_cap.sv` holds base, length, valid bit and 31 marks. A capability instruction takes the core from its execute state to
`S_VEC`, where it waits for the unit: first decode and read the mark, then check and finish. `CLDCAP` takes one more cycle for the data.
A mark is written together with the register, so every register write removes it unless the write comes from `CMKPTR`.

## Refused access

No memory access, no register write, no change of an LR/SC reservation, and `minstret` does not count the instruction. With `CAP_TRAP=0`
the core fetches the next instruction again, one cycle later than usual. With `CAP_TRAP=1` it takes a trap, which ends a
reservation like every trap. A write to memory by any instruction ends a reservation too.

| Instruction | Clock cycles |
| :--- | :---: |
| ALU, branch, jump, CSR | 2 |
| Store / misaligned over two words | 3 / 4 |
| Load / misaligned over two words | 4 / 5 |
| `LR` / `SC` / other atomics | 4 / 3 / 6 |
| Multiply / divide | 4 / 37 to 38 |
| Capability instructions / `CLDCAP` | 4 / 5 |

Measured in simulation without wait states. A 32-bit instruction that starts in the middle of a word takes one more cycle to fetch.
