# Verification and test report: MIST-S

MIST-S is a multi-cycle RV32IMAC core with Zicsr, Zifencei and Zicntr, machine mode only, that checks every data access against
bounds set by software. A refused access raises an exception (`CAP_TRAP=1`, the default); with `CAP_TRAP=0` the program goes on.
All results below belong to RTL commit `345a14c`. The proof, the long runs and the planted bugs
(sections 3 to 8) used the RTL of `c5f2460`, which differs only in the default of `CAP_TRAP`; those tests set this parameter themselves. Simulator: Verilator 5.036.

## 1. Summary

| Method | Result |
| :--- | :--- |
| Formal proof of the capability bounds | proved, for any program and any bounds, for both values of `CAP_TRAP` |
| Random programs compared with Spike and a model of the capabilities, interrupts included | 16,000,000 instructions, 0 differences |
| Random programs compared with a second model | 80,000,000 instructions, 0 differences |
| RISC-V architecture tests (`riscv-arch-test` `ff048d2`, Sail 0.17.1 reference) | **145 / 145**, for both values of `CAP_TRAP` |
| Upstream `riscv-tests` (`d11abcf`) | 76 / 78, for both values of `CAP_TRAP` |
| Repository regression (`run_tests.sh`) | 6 / 6 scripts |

## 2. Repository regression

`run_tests.sh` compares the exit code and the number of PASS and FAIL lines of every script with
`tests/expected.txt`. FAIL lines come from negative controls, which must fail. All scripts except `run_debug.sh` test both values of
`CAP_TRAP`.

| Script | What it checks | PASS lines | FAIL lines |
| :--- | :--- | :---: | :---: |
| `build.sh` | Smoke program: bounds, atomics, misaligned accesses | 2 | 0 |
| `run_cap.sh` | The rules in the first table below, the report of 12 faults (cause, PC, address), and the exceptions in the second table | 6 | 0 |
| `run_regtag.sh` | Pointer marks, with 2 negative controls | 2 | 8 |
| `run_debug.sh` | Halt, resume, register and CSR access; a register written by the debugger is no pointer; with a negative control | 1 | 4 |
| `run_rvfi.sh` | Consistency of the RVFI trace, with 5 negative controls | 2 | 647 |
| `run_random.sh` | 40 random programs of 20,000 instructions against a model, with and without wait states | 4 | 0 |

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
| 10, 13 | Misaligned atomics and encodings that are not implemented have no effect; compressed HINTs are legal |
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

## 3. Formal proof of the capability bounds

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
replaced by ones with arbitrary results, because no property depends on them. With `CAP=0` the scalar core in `shared/mist_es` is
formally equivalent to the one of MIST-EP2 (`0014505`).

## 4. Comparison with Spike

Random programs run at the same time on the RTL and on Spike, the RISC-V reference simulator, configured as RV32IMAC. A model in
C++ (`verif/spike/cap.h`) decides about each access and executes the capability instructions on the registers of Spike. After every
instruction the bench compares the address, the register result, the memory writes, the trap state, the bounds, the valid bit, all
marks and the fault report.

| | |
| :--- | ---: |
| Instructions, half of them with wait states, half with `CAP_TRAP=1` | 16,000,000 |
| Traps | 514,270 |
| Interrupts | 1,097,328 |
| Capability instructions | 1,030,577 |
| Refused: loads and stores / atomics / `CMKPTR`, `CLDCAP`, `CSTCAP` | 247,597 / 85,246 / 166,274 |
| Refused although a part of the bytes is inside | 11,088 |
| Refused at the end of the address space | 680 |
| Unused codes of the capability opcode | 25,979 |
| Differences | 0 |

The same 500 programs of 8,000 instructions run in each of the four configurations.

## 5. Comparison with a second model

Shorter programs with data addresses close to randomly chosen bounds, also at the end of the address space, against an independently
written instruction-set model (`verif/lockstep/`), without interrupts. Half of the runs have wait states.

| `CAP_TRAP` | Wait states | Instructions | Refused accesses | Other faults | Memory writes | Differences |
| :---: | :---: | ---: | ---: | ---: | ---: | :---: |
| 0 | no | 20,000,000 | 2,043,127 | 654,184 | 260,732 | 0 |
| 0 | yes | 20,000,000 | 2,043,127 | 654,184 | 260,732 | 0 |
| 1 | no | 20,000,000 | 805,514 | 258,000 | 103,929 | 0 |
| 1 | yes | 20,000,000 | 805,514 | 258,000 | 103,929 | 0 |

The same 1,000 programs of 20,000 instructions run in each configuration.

## 6. Planted bugs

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

"Directed": `build.sh`, `run_cap.sh`, `run_regtag.sh`, `run_debug.sh`, `run_rvfi.sh`. "Model": `run_random.sh`. "Spike": up to 60 programs for
each of the four configurations.

Five entries were "no" at first and led to better tests: the proof now also covers the removal of marks and the cause of other faults,
and the directed tests cover a refused `SC`, a refused `LR` and bounds at address 0. Their "yes" comes from the repeated runs.

## 7. RISC-V architecture tests

Every test compares its results with values computed by the Sail RISC-V model.

| Group | Passed |
| :--- | :---: |
| I | 39 / 39 |
| M, Zmmul | 12 / 12 |
| Zaamo, Zalrsc | 11 / 11 |
| Zca | 26 / 26 |
| Zicsr, Zicntr, Zifencei | 9 / 9 |
| Exceptions | 7 / 7 |
| Interrupts | 12 / 12 |
| Machine-mode CSRs and trap return (Sm) | 29 / 29 |
| **Total** | **145 / 145** |

## 8. Upstream riscv-tests

`rv32ui`, `rv32um`, `rv32ua`, `rv32uc` and `rv32mi`: 76 / 78 pass.

| Test | Reason |
| :--- | :--- |
| `rv32mi/breakpoint` | Tests trigger registers, which this core does not have |
| `rv32mi/pmpaddr` | Tests physical memory protection, which this core does not have |

## 9. FPGA implementation

AMD Vivado 2023.2, benchmark SoC with code and data in block RAM on the Arty A7-100T (`xc7a100tcsg324-1`), after place and route, without
timing exceptions for paths in the core:

| `CAP_TRAP` | Clock | Setup slack | Hold slack | LUTs of the core | Registers of the core | DSP blocks |
| :---: | :---: | :---: | :---: | ---: | ---: | :---: |
| 1 | 100 MHz | +0.427 ns | +0.103 ns | 2,249 | 987 | 4 |
| 0 | 100 MHz | +0.381 ns | +0.152 ns | 2,251 | 986 | 4 |

Digilent Arty A7-100T, `CAP_TRAP` = 1, 100 MHz, code and data in block RAM. Each run is timed by the cycle counter of the SoC and by the
PC that receives the report:

| | CoreMark | Dhrystone 2.1 |
| :--- | :---: | :---: |
| Score | **164.6 CoreMark**, 1.646 per MHz | **63.9 DMIPS**, 0.639 per MHz |
| Iterations | 5,000 | 500,000 |
| Cycles | 3,036,971,154 | 445,000,042 |
| Time from the cycle counter | 30.37 s | 4.45 s |
| Time measured by the PC | 30.37 s | 4.46 s |
| Result check | Checksums correct | Correct |

Logs and reports: [fpga/arty_bench/results/](fpga/arty_bench/results/).

## 10. Reproducing the results

```bash
./run_tests.sh                          # section 2, needs Verilator, Python and a RISC-V GCC
tests/formal/cap_bounds.sh <work dir>   # section 3, needs yosys with slang and Boolector
```

Architecture tests and random programs: [verif/README.md](verif/README.md). FPGA: [fpga/arty_bench/](fpga/arty_bench/).
