# Dhrystone v2.1 Evaluation Suite for MIST-S

This document details the toolchain, compiler options, execution parameters, score calculations, and benchmark results for the **MIST-S** capability-security RISC-V (RV32IMAC) processor core running the **Dhrystone v2.1** benchmark.

---

## Toolchain & Environment

| Setting | Value |
|---------|-------|
| **Target Architecture** | `-march=rv32imac` |
| **Target ABI** | `-mabi=ilp32` |
| **Optimization Level** | `-O2` |
| **Simulation Engine** | `Verilator 5.020+` (cycle-accurate C++ RTL model) |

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
-nostartfiles \
-std=gnu99 \
-DNUM_RUNS=1000 \
-DTIME \
-DRISCV \
-Wno-implicit-int \
-Wno-return-type \
-Wno-implicit-function-declaration
```

### Linker Script

```bash
-T ../bench/common/bench.ld -Wl,--gc-sections -lgcc
```

---

## Benchmark Results

```text
Number_Of_Runs: 1000
User_Time: 2271140 cycles, 492031 insn
Cycles_Per_Instruction: 4.615
Dhrystones_Per_Second_Per_MHz: 440
DMIPS_Per_MHz: 0.250
[BENCH] dhrystone                 sim_cycles=2535756       PASS
```

| Metric | Result | Analysis |
| :--- | :--- | :--- |
| **DMIPS/MHz** | **0.250** | Multi-cycle execution with MEM-stage capability enforcement |
| **Dhrystones/sec/MHz** | **440** | Normalized to 1757 Dhrystones/VAX MIPS |
| **CPI (Cycles/Insn)** | **4.615** | Non-pipelined multi-cycle FSM execution |
