# MIST-S test report

All results belong to RTL commit `345a14c`. The architecture tests, the proof, the long random runs and the planted bugs used the RTL of `c5f2460`; the
two differ in the default value of `CAP_TRAP`, and every one of these tests sets this parameter itself.

## 1. Summary

| Test | What it checks | Amount | Result | Section |
| :--- | :--- | :--- | :--- | :---: |
| Repository regression | Bounds, marks, traps, debug port, trace | 6 scripts | 6 / 6 | 2 |
| RISC-V architecture tests | ISA, traps, interrupts, CSRs | 145 tests, both values of `CAP_TRAP` | **145 / 145** | 4 |
| Random programs against Spike and a model of the capabilities | Every instruction, trap, interrupt, bound and mark | 16,000,000 instructions | 0 differences | 5 |
| Random programs against a second model | Accesses close to the bounds | 80,000,000 instructions | 0 differences | 5 |
| Upstream `riscv-tests` | ISA and machine mode | 78 tests, both values of `CAP_TRAP` | 76 / 78 | 6 |
| Formal proof of the bounds | Every access of any program | Unbounded | proved, both values of `CAP_TRAP` | 7 |
| Check of all instruction codes | Legal codes run, others trap | Every 16-bit and 32-bit code | no difference | 8 |
| Planted bugs | Quality of the tests | 25 bugs | 25 found | 9 |
| CoreMark and Dhrystone | Speed on the board, 100 MHz | 30.4 s and 4.5 s | 1.646 CoreMark/MHz, 0.639 DMIPS/MHz | 10 |

Tools: Verilator 5.036, Spike `7d673bd`, `riscv-arch-test` `ff048d2` with the Sail RISC-V model 0.17.1, `riscv-tests` `d11abcf`, yosys with slang and Boolector,
GCC 14.2.0 (architecture tests: GCC 15), Vivado 2023.2.

## 2. Repository regression

`./run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with `tests/expected.txt`. The FAIL lines come from
negative controls, which must fail.

| Script | What it checks | `CAP_TRAP` | PASS lines | FAIL lines | Result |
| :--- | :--- | :---: | :---: | :---: | :---: |
| `build.sh` | Smoke program: bounds, atomics, misaligned accesses | 0, 1 | 2 | 0 | pass |
| `run_cap.sh` | Capability rules, report of 12 faults (cause, `pc`, address), exceptions | 0, 1 | 6 | 0 | pass |
| `run_regtag.sh` | Pointer marks, 2 negative controls | 0, 1 | 2 | 8 | pass |
| `run_debug.sh` | Halt, resume, register and CSR access; a register written by the debugger loses its mark; 1 negative control | 1 | 1 | 4 | pass |
| `run_rvfi.sh` | Consistency of the retirement trace, 5 negative controls | 0, 1 | 2 | 647 | pass |
| `run_random.sh` | 40 random programs of 20,000 instructions against a model, with and without wait states | 0, 1 | 4 | 0 | pass |

## 3. Directed tests

`sw/cap_test.S`:

| Check | Rule |
| :---: | :--- |
| 0 | Accesses inside the bounds work, aligned and misaligned |
| 1, 2, 3 | Loads and stores of 1, 2 and 4 bytes that begin before or end after the bounds have no effect, also when only one byte is outside |
| 4 | Length 0 and length 3 allow no word access; the same for bounds of 0 and 2 bytes at address 0 |
| 5 | An access that wraps around the end of the address space is outside every bound |
| 6 | `CLDCAP` and `CSTCAP` with a pointer that is not aligned have no effect |
| 7 | `CLDCAP` and `CSTCAP` follow later changes of the bounds; `CMKPTR` makes no pointer to an address outside |
| 8 | Every kind of instruction that writes a register removes the pointer mark; an integer is not accepted as pointer |
| 9 | `LR`, `SC` and the other atomics obey the bounds; an earlier reservation does not help |
| 10, 13 | Misaligned atomics and illegal encodings have no effect; compressed HINTs are legal |
| 11 | While the valid bit is clear, no access happens |
| 12 | `CCHECK` is exact |

`sw/trap_test.S`:

| Check | Rule |
| :---: | :--- |
| 0, 1, 2 | Refused loads, stores, atomics and pointer instructions: no trap with `CAP_TRAP=0`; with `CAP_TRAP=1` cause 24, address and PC |
| 3 | They wrote nothing |
| 4 | Illegal instructions, misaligned atomics and `ECALL` trap for both values, also while the valid bit is clear |
| 5 | An unused code of the capability opcode does not change the bounds |
| 6 | A refused store or `SC` does not touch a reservation, a refused `LR` makes none; a trap ends it |
| 7 | `minstret` does not count a refused access |
| 8 | `EBREAK` traps with its address |
| 9 | Code with one free register can open the bounds, use memory and restore them |

`sw/fault_test.S` provokes 12 faults and compares cause, `pc` and address of each with `sw/fault_test.expected`: refused accesses, misaligned `LR` and atomic,
illegal codes, `ECALL` and `EBREAK`.

## 4. RISC-V architecture tests

`riscv-arch-test` commit `ff048d2`. Every test compares its results with values computed by the Sail model. The table holds for `CAP_TRAP=0` and `CAP_TRAP=1`.

| Group | Tests | Passed |
| :--- | :---: | :---: |
| I | 39 | 39 |
| M | 8 | 8 |
| Zmmul | 4 | 4 |
| Zaamo | 9 | 9 |
| Zalrsc | 2 | 2 |
| Zca | 26 | 26 |
| Zicsr | 6 | 6 |
| Zicntr | 2 | 2 |
| Zifencei | 1 | 1 |
| Exceptions | 7 | 7 |
| Interrupts | 12 | 12 |
| Machine-mode CSRs and trap return (Sm) | 29 | 29 |
| **Total** | **145** | **145** |

## 5. Random programs against models

### Spike with a model of the capabilities

Random programs run at the same time on the RTL and on Spike, configured as RV32IMAC. A model in C++ (`verif/spike/cap.h`) decides about each access and executes the
capability instructions on the registers of Spike. After every instruction the bench compares the `pc`, the register result, the memory
writes, the trap state, the bounds, the valid bit, all marks and the fault report.

- **Generator** (`verif/spike/gen.h`): arithmetic, multiply and divide, atomics, LR/SC pairs, compressed code, branches, loops, calls, self-modifying code, misaligned accesses,
  CSR accesses, `MRET`, illegal codes, and capability instructions with bounds close to the data and at the end of the address space.
- **Programs:** 500 programs of 8,000 instructions (seeds 1000 to 1499) in each of four configurations.

| `CAP_TRAP` | Wait states | Instructions | Traps | Interrupts | Differences |
| :---: | :---: | ---: | ---: | ---: | :---: |
| 0 | no | 4,000,000 | 91,486 | 287,098 | **0** |
| 0 | random | 4,000,000 | 90,678 | 296,516 | **0** |
| 1 | no | 4,000,000 | 166,461 | 254,123 | **0** |
| 1 | random | 4,000,000 | 165,645 | 259,591 | **0** |

| What the programs contained, all four runs | Count |
| :--- | ---: |
| Capability instructions | 1,030,577 |
| Refused loads and stores | 247,597 |
| Refused atomics | 85,246 |
| Refused `CMKPTR`, `CLDCAP`, `CSTCAP` | 166,274 |
| Refused although a part of the bytes is inside | 11,088 |
| Refused at the end of the address space | 680 |
| Unused codes of the capability opcode | 25,979 |

Differences that the specification allows are accepted and counted:

| Accepted | Count |
| :--- | ---: |
| Misaligned `LR`, `SC` or atomic: misaligned exception instead of an access fault | 29,546 |
| `SC` fails after another store, atomic, trap or return since the `LR` | 4,978 |
| `mcycle` counts clock cycles | 4,908 |
| `marchid` is chosen by the implementation | 1,519 |
| `misa.X` is set for the capability instructions | 1,302 |
| `mtvec.MODE`: direct mode | 1,000 |
| `mip` shows the interrupt lines | 520 |

### Second model

Programs with data addresses close to randomly chosen bounds, also at the end of the address space, against an independently written instruction-set
model (`verif/lockstep/`). Each configuration runs the same 1,000 programs of 20,000 instructions (seeds 1000 to 1999).

| `CAP_TRAP` | Wait states | Instructions | Refused accesses | Other faults | Memory writes | Differences |
| :---: | :---: | ---: | ---: | ---: | ---: | :---: |
| 0 | no | 20,000,000 | 2,043,127 | 654,184 | 260,732 | **0** |
| 0 | random | 20,000,000 | 2,043,127 | 654,184 | 260,732 | **0** |
| 1 | no | 20,000,000 | 805,514 | 258,000 | 103,929 | **0** |
| 1 | random | 20,000,000 | 805,514 | 258,000 | 103,929 | **0** |

## 6. Upstream riscv-tests

Commit `d11abcf`, the same result for both values of `CAP_TRAP`.

| Group | Passed |
| :--- | :---: |
| `rv32ui` | 43 / 43 |
| `rv32um` | 8 / 8 |
| `rv32ua` | 10 / 10 |
| `rv32uc` | 1 / 1 |
| `rv32mi` | 14 / 16 |
| **Total** | **76 / 78** |

| Test | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | Tests trigger registers |
| `rv32mi/pmpaddr` | Tests physical memory protection |

## 7. Formal proof of the capability bounds

| | |
| :--- | :--- |
| Method | k-induction, k = 3, base case 8 steps; the result holds for any number of cycles |
| Tools | yosys with the slang frontend, yosys-smtbmc, Boolector |
| `CAP_TRAP=0` | **proved** |
| `CAP_TRAP=1` | **proved** |
| Reachability | 9 of 9 cases reached for each value: allowed and refused accesses of every kind |

`tests/formal/cap_bounds.sh` proves with k-induction, for any program, any bounds, any wait states, any interrupts and any debugger
actions, and for both values of `CAP_TRAP`:

- every byte that a load, store, atomic, `CLDCAP` or `CSTCAP` uses or changes is inside the bounds;
- an access with any byte outside makes no bus access, writes no register and is reported as a fault with its address; it traps
  if and only if `CAP_TRAP=1`;
- an access that is allowed is not refused;
- `CLDCAP` and `CSTCAP` access memory only through a marked pointer; only `CMKPTR` sets a mark, and every other register write,
  also by the debugger, removes it;
- other faults are never reported or trapped as a refused access;
- the bounds change only by the capability instructions.

The rules in the proof are written separately from the RTL, byte by byte. The multiply and divide unit and the register file are
replaced by ones with arbitrary results, because no property depends on them.

The scalar core in `shared/mist_es` with `CAP=0` is formally equivalent to the one of MIST-EP2 (`0014505`), checked with yosys `equiv_induct` for three sets of parameters.

## 8. Check of all instruction codes

Every 16-bit code and every 32-bit code (2^30) goes through the decode logic of the core, commit `4a8c10a`. The illegal-instruction signal is compared with a reference made
from `riscv-opcodes` for RV32IMAC with Zicsr and Zifencei. The reference itself was compared with Spike for every code.

| Codes | Legal codes that trap | Other codes that run |
| :--- | :---: | :---: |
| All 16-bit codes | 0 | 0 |
| All 32-bit codes outside the capability opcode | 0 | 0 |

The random programs and the proof cover the capability opcode.

## 9. Planted bugs

25 bugs were planted, one at a time, in copies of the RTL. Every bug was found by at least one method:

| Planted bug | Directed | Model | Spike | Proof |
| :--- | :---: | :---: | :---: | :---: |
| A refused load or store still accesses memory | yes | yes | yes | yes |
| A refused `SC` writes memory | yes | no | yes | yes |
| A refused atomic reads memory, without using the value | no | no | no | yes |
| Atomics are not checked | yes | yes | yes | yes |
| `minstret` counts a refused access | yes | no | yes | no |
| A trap after a refused access gets cause 24 added | yes | yes | yes | yes |
| `mtval` and `fault_addr` are 0 for a refused access | yes | yes | yes | yes |
| A refused `SC` ends the reservation (`CAP_TRAP=0`) | yes | no | no | no |
| A refused `LR` makes a reservation | yes | no | yes | no |
| A refused access writes `rd` | yes | yes | yes | yes |
| `fault_pc` is the next PC | yes | yes | yes | yes |
| A refused access after an interrupt is reported like an interrupt | no | no | no | yes |
| An access may run past the end of the address space | yes | yes | yes | yes |
| The last byte of a word is not checked | yes | yes | yes | yes |
| The first byte inside the bounds is refused | yes | yes | yes | yes |
| Limit not clamped at 0 for very small bounds | yes | yes | yes | yes |
| The valid bit is ignored | yes | yes | yes | yes |
| `CLDCAP` and `CSTCAP` accept a pointer that is not aligned | yes | yes | yes | yes |
| `CSTCAP` accepts a pointer without mark | yes | yes | yes | yes |
| Other instructions do not remove the mark | yes | yes | yes | yes |
| A refused `CMKPTR` sets the mark | yes | yes | yes | yes |
| `CSETBOUNDS` does not set the valid bit | yes | yes | yes | no |
| `CCHECK` checks four bytes | yes | yes | yes | yes |
| An unused `funct7` is accepted | yes | no | no | yes |
| `CLDCAP` does not wait for the memory | no | yes | yes | no |

"Directed": `build.sh`, `run_cap.sh`, `run_regtag.sh`, `run_debug.sh`, `run_rvfi.sh`. "Model": `run_random.sh`. "Spike": up to 60 programs for each of the four configurations.
Five entries were "no" at first and led to better tests; their "yes" comes from the repeated runs.

## 10. Benchmarks on the board

Digilent Arty A7-100T, `CAP_TRAP=1`, 100 MHz, code and data in block RAM. The cycle counter of the SoC times each run; a PC records when each line of the
report arrives.

| | CoreMark 1.0 | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Iterations | 5,000 | 500,000 |
| Clock cycles | 3,036,971,154 | 445,000,042 |
| Time from the cycle counter | 30.37 s | 4.45 s |
| Time measured by the PC | 30.37 s | 4.46 s |
| Score | 164.6 CoreMark | 63.9 DMIPS |
| Score per MHz | **1.646** | **0.639** |
| Result check | Checksums correct, "Correct operation validated" | "Correct operation validated" |

Compiler options: `-march=rv32im_zicsr -O3`.

## 11. FPGA implementation

Vivado 2023.2, `xc7a100tcsg324-1`, benchmark SoC, after place and route:

| `CAP_TRAP` | Clock | Setup slack | Hold slack | LUTs of the core | Registers of the core | DSP blocks |
| :---: | :---: | :---: | :---: | ---: | ---: | :---: |
| 1 | 100 MHz | +0.427 ns | +0.103 ns | 2,249 | 987 | 4 |
| 0 | 100 MHz | +0.381 ns | +0.152 ns | 2,251 | 986 | 4 |

Parts with `CAP_TRAP=1`:

| Part | LUTs | Registers | DSP blocks | Block RAM (36 Kbit) |
| :--- | ---: | ---: | :---: | :---: |
| Scalar core | 2,120 | 814 | 4 | – |
| Capability unit | 154 | 173 | – | – |
| Whole SoC with 64 KB program and 32 KB data memory | 2,307 | 1,128 | 4 | 24 |

## 12. Tool versions

| Round | Verilator | GCC | Tests | Result |
| :--- | :--- | :--- | :--- | :---: |
| Main round | 5.036 | 14.2.0 | All of this report | see section 1 |
| Versions of Ubuntu 24.04, as on GitHub, fresh clone of `b574503` | 5.020 | 13.2 | Repository regression | 6 / 6 |

## 13. Errors found and fixed

| Error | Covered by | Fixed in |
| :--- | :--- | :--- |
| A word access could go past the end of the bounds | `cap_test.S`, proof | `53b8421` |
| Accesses that wrap around the end of the address space passed | `cap_test.S`, proof | `53b8421` |
| `CLDCAP` and `CSTCAP` with an unaligned pointer reached bytes before the bounds | `cap_test.S`, proof | `53b8421` |
| A register written by the debugger stayed marked as a pointer | `run_debug.sh`, proof | `53b8421` |
| Load data was taken too late | Random programs | `53b8421` |
| Misaligned atomics and illegal codes were executed | `cap_test.S`, `trap_test.S` | `53b8421` |

## 14. Reproducing the results

```bash
./run_tests.sh                          # section 2: Verilator, Python and a RISC-V GCC
tests/formal/cap_bounds.sh <work dir>   # section 7: yosys with slang and Boolector
fpga/arty_bench/bench.sh                # section 10: Vivado and the board; -b dhrystone for Dhrystone
```

Sections 4 and 5: [verif/README.md](verif/README.md).
