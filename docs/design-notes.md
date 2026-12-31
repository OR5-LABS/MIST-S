# MIST-S design notes

The scalar core is the MIST-ES core with atomics; the capability unit is a module of its own.

## Memory checking

Software sets the bounds with `CSETBOUNDS`. From then on, every byte of a load, store or atomic must lie in
`cap_base` ... `cap_base + cap_len - 1`, and in the address space; otherwise the access does not happen. After reset the
bounds are base 0 and length `0xFFFF_FFFF`: everything except the last byte. The check applies to data accesses.

The checks find mistakes such as a wrong index or a wrong length in trusted code: all code runs in Machine mode, and
`CSETBOUNDS` sets the one pair of bounds that applies to the whole program.

| Instruction | Encoding (custom-0, `funct3` / `funct7`) | Effect |
| :--- | :---: | :--- |
| `CSETBOUNDS rd, rs1, rs2` | 0 / 0 | Bounds become base `rs1`, length `rs2`, and valid; `rd` = old base |
| `CGETBASE rd`, `CGETLEN rd`, `CGETTAG rd` | 1, 2, 3 / 0 | Read base, length and valid bit |
| `CCHECK rd, rs1` | 4 / 0 | `rd` = 1 if the byte at `rs1` is inside the bounds, else 0; never refused |
| `CCLEARTAG rd`, `CSETTAG rd` | 5, 6 / 0 | Clear or set the valid bit; while it is clear, every data access is refused; `rd` = old valid bit |
| `CMKPTR rd, rs1` | 7 / 0 | `rd` = `rs1`, and `rd` is marked as a pointer; refused if the word at `rs1` is outside the bounds |
| `CLDCAP rd, rs1` | 7 / 1 | Load a word through a marked pointer |
| `CSTCAP rs2, rs1` | 7 / 2 | Store a word through a marked pointer |
| `CGETREGTAG rd, rs1` | 7 / 3 | `rd` = 1 if `rs1` is marked as a pointer |

Each register has a mark that says whether it holds a pointer made by `CMKPTR`. Every other instruction that
writes the register removes the mark. `CLDCAP` and `CSTCAP` are refused if the pointer is not marked, not aligned
or outside the bounds, so they catch an integer used as a pointer. Ordinary loads and stores check the
bounds only. Marks belong to registers; memory holds plain words.

### Refused accesses and traps

A refused instruction reads and writes nothing, and the core takes an exception: `mcause` = 24, the first code for custom use,
and `mtval` = address.

The core also reports each instruction that was not executed for one clock cycle on `fault_valid`, `fault_cause`,
`fault_pc` and `fault_addr`, for the system to act on, for example with a reset.

| `fault_cause` | `mcause` | Meaning |
| :---: | :---: | :--- |
| 12 | 24 | Access outside the bounds, or `CLDCAP` / `CSTCAP` without a valid pointer |
| 2 | 2 | Illegal instruction |
| 3, 11 | 3, 11 | `EBREAK` (after a debugger has set `dcsr.ebreakm` it halts the core instead), `ECALL` |
| 4, 6 | 4, 6 | Misaligned `LR`, misaligned `SC` or other atomic |

A trap handler runs with the bounds of the program. If it uses memory, it must open them first and restore them at the
end; `sw/trap_test.S` (check 9) shows this with one free register. A handler that saves and restores registers in memory
removes their marks: it must read them with `CGETREGTAG` and set them again with `CMKPTR`.

**Option without exception:** with the parameter `CAP_TRAP=0` a refused access does not trap. It still has no effect and is still
reported on the fault outputs, and the program goes on with the next instruction. All other faults trap as before. The tests cover both values.

## Scalar core

`shared/mist_es/rtl/mist_es_core.sv`: one instruction at a time, a fetch and an execute cycle for most instructions. Memories are
synchronous: address in one cycle, data in the next. Interrupts are taken between instructions. The parameters `CAP` and
`CAP_TRAP` connect the capability unit; with `CAP=0` it is formally equivalent to the scalar core of MIST-EP2 (`0014505`).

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

No memory access, no register write, and `minstret` does not count the instruction. The core takes a
trap, which ends a reservation like every trap. With `CAP_TRAP=0` the reservation stays, and the core fetches the next instruction again,
one cycle later than usual. A write to memory by any instruction ends a reservation too.

| Instruction | Clock cycles |
| :--- | :---: |
| ALU, branch, jump, CSR | 2 |
| Store / misaligned over two words | 3 / 4 |
| Load / misaligned over two words | 4 / 5 |
| `LR` / `SC` / other atomics | 4 / 3 / 6 |
| Multiply / divide | 4 / 37 to 38 |
| Capability instructions / `CLDCAP` | 4 / 5 |

Measured in simulation without wait states. A 32-bit instruction that starts in the middle of a word takes one more cycle to fetch.
