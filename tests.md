# Verification and test report: MIST-S

MIST-S is a multi-cycle RV32IMAC core that checks every data access against bounds set by software. It has
no CSRs and no trap handler. All results below belong to RTL commit `53b8421`. Simulators: Verilator 5.036
and Icarus Verilog 12.

## 1. Summary

| Method | Result |
| :--- | :--- |
| Formal proof of the capability bounds | proved, for any program and any bounds |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference), unprivileged | **89 / 89** |
| Upstream `riscv-tests` (`d11abcf`) | 62 / 62 |
| Random programs compared with an instruction-set model | 3,000,000 instructions, 0 differences |
| Repository regression (`run_tests.sh`) | 5 / 5 scripts |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. FAIL lines come from negative controls, which must fail.

| Script | What it checks | PASS lines | FAIL lines |
| :--- | :--- | :---: | :---: |
| `build.sh` | Smoke program: bounds, atomics, misaligned accesses | 1 | 0 |
| `run_cap.sh` | The rules in the table below, and the report of 12 faults: cause, PC and address | 2 | 0 |
| `run_debug.sh` | Halt, resume, register access; a register written by the debugger is no pointer | 1 | 0 |
| `run_regtag.sh` | Pointer marks, with 2 negative controls | 1 | 4 |
| `run_rvfi.sh` | Consistency of the retirement trace, with 5 negative controls | 1 | 545 |

`sw/cap_test.S`:

| Check | Rule |
| :---: | :--- |
| 0 | Accesses inside the bounds work, aligned and misaligned |
| 1, 2, 3 | Loads and stores of 1, 2 and 4 bytes that begin before or end after the bounds have no effect, also when only one byte is outside |
| 4 | Length 0 and length 3 allow no word access |
| 5 | An access that wraps around the end of the address space is outside every bound |
| 6 | `CLDCAP` and `CSTCAP` with a pointer that is not aligned have no effect |
| 7 | `CLDCAP` and `CSTCAP` follow later changes of the bounds; `CMKPTR` makes no pointer to an address outside |
| 8 | Every kind of instruction that writes a register removes the pointer mark; an integer is not accepted as pointer |
| 9 | `LR`, `SC` and the other atomics obey the bounds; an earlier reservation does not help |
| 10, 13 | Misaligned atomics and encodings that are not implemented have no effect; compressed HINTs are legal |
| 11 | While the valid bit is clear, no access happens |
| 12 | `CCHECK` is exact |

## 3. Formal proof of the capability bounds

`tests/formal/cap_bounds.sh` proves with k-induction, for any program, any bounds and any debugger actions:

- every byte that a load, store, atomic, `CLDCAP` or `CSTCAP` uses or changes is inside the bounds;
- an access with any byte outside makes no bus access, writes no register and is reported as a fault;
- an access that is allowed is not refused;
- `CLDCAP` and `CSTCAP` access memory only through a marked pointer, and only `CMKPTR` sets a mark;
- the bounds change only by the capability instructions.

The rules in the proof are written separately from the RTL, byte by byte. The multiply and divide unit is
replaced by one with arbitrary results, because no property depends on it.

## 4. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model. The privileged tests need
CSRs and traps, which this core does not have.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M, Zmmul | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 |
| Zca | 26 / 26 |
| Zifencei | 1 / 1 |
| **Total** | **89 / 89** |

## 5. Upstream riscv-tests

`rv32ui`, `rv32um`, `rv32ua` and `rv32uc`: 62 of 62 pass. The usual environment of these tests needs CSRs, so
a small one was used that starts the test directly and reports the result with a store.

## 6. Random programs

Random programs run at the same time on the RTL and on an independently written instruction-set model
(`verif/lockstep/`). After every instruction the bench compares the address, the register result, the memory
writes, and for a fault its cause and address. Data addresses lie close to randomly chosen bounds, including
bounds at the end of the address space.

| Instructions | Faults, bounds or pointer | Faults, other causes | Memory writes | Differences |
| ---: | ---: | ---: | ---: | :---: |
| 3,000,000 | 604,531 | 193,904 | 77,284 | 0 |

Six bugs planted in copies of the RTL, among them the missing check of the end of a word access, were all found.

## 7. Instruction timing

Clock cycles, measured in simulation with a memory that answers in the same cycle:

| Instruction | Cycles |
| :--- | :---: |
| ALU, branch, jump | 4 |
| Load, store, `LR`, `SC` | 5, misaligned over two words 6 |
| Other atomics | 6 |
| Multiply | 6 |
| Divide, remainder | 38, by zero 6 |
| `CMKPTR`, `CLDCAP`, `CSTCAP` | 5 |

The bounds check is part of the memory cycle and takes no extra one. A 32-bit instruction that starts in the middle of a word takes one more cycle to fetch.

## 8. Reproducing the results

```bash
./run_tests.sh                          # section 2, needs Icarus Verilog and a RISC-V GCC
tests/formal/cap_bounds.sh <work dir>   # section 3, needs yosys with slang and Boolector
```

Architecture tests and random programs: [verif/README.md](verif/README.md).
