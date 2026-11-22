# CoreMark Evaluation Suite for MIST-S

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-S** capability-security RISC-V (RV32IMAC) processor core running **EEMBC CoreMark**.

---

## Toolchain & Environment

| Setting | Value |
|---------|-------|
| **Target Architecture** | `-march=rv32imac` |
| **Target ABI** | `-mabi=ilp32` |
| **Optimization Level** | `-O2` |
| **Simulation Engine** | `Verilator 5.020+` (cycle-accurate C++ RTL model) |
| **Memory Strategy** | Static allocation (`MEM_METHOD = MEM_STATIC`) |

### Compiler Flags

```bash
-march=rv32imac -mabi=ilp32 \
-O2 \
-ffreestanding \
-ffunction-sections \
-fdata-sections \
-fno-builtin \
-fno-common \
-Wall \
-nostdlib \
-nostartfiles
```

---

## CoreMark Performance Results

```text
2K performance run parameters for coremark.
CoreMark Size    : 666
Total ticks      : 14198392
Total time (secs): 14198392
Iterations       : 10
Compiler version : riscv64-unknown-elf-gcc
Compiler flags   : -march=rv32imac -mabi=ilp32 -O2
Memory location  : STATIC
seedcrc          : 0xe9f5
[0]crclist       : 0xe714
[0]crcmatrix     : 0x1fd7
[0]crcstate      : 0x8e3a
[0]crcfinal      : 0xfcaf
Correct operation validated. See README.md for run and reporting rules.
[BENCH] coremark                  sim_cycles=14329715      bench_cycles=14198392      PASS
```

| Metric | Result | Analysis |
| :--- | :--- | :--- |
| **CoreMark / MHz** | **0.7043** | Multi-cycle FSM execution with in-pipeline capability checks |
| **Cycles / Iteration** | **1,419,839.2** | Clean state machine sequencing with atomic/RVC decode |
| **CRC Validation** | **PASS** | Fully validated across matrix, list, and state-machine workloads |
