# MIST-S Processor Core — Benchmark Report

Comprehensive performance evaluation and benchmark methodology for the **MIST-S** (RV32IMAC) capability-security multi-cycle processor core.

---

## Executive Summary

| Benchmark | Workload / Scale | Metric | Status |
| :--- | :--- | :--- | :---: |
| **EEMBC CoreMark** | 10 iterations (cycle-accurate) | **0.7043 CoreMark/MHz** (1,419,839.2 cycles/iter) | **PASS** (CRCs Validated) |
| **Dhrystone v2.1** | 1,000 runs | **0.250 DMIPS/MHz** (440 Dhrystones/sec/MHz, CPI = 4.615) | **PASS** (Self-check clean) |
| **Capability Engine** | In-pipeline bounds checking | **0 cycle overhead** for in-bounds accesses; precise trap on violation | **PASS** (Smoke & RegTag) |
| **Atomic Memory Ops** | RV32A LR/SC + 9 AMOs | 2-beat read-modify-write in MEM stage | **PASS** (10/10 ISA tests) |
| **Compressed Instructions** | RV32C 16-bit expansion | Combinational fetch-stage decompression | **PASS** (rv32uc/rvc) |

All benchmarks are compiled with the standard embedded toolchain:
```bash
riscv64-unknown-elf-gcc -O2 -march=rv32imac -mabi=ilp32
```
All numbers are measured in cycle-accurate **Verilator 5.020** RTL simulation using the exact synthesizable core and memory model.

---

## 1. EEMBC CoreMark

CoreMark measures core pipeline and FSM control efficiency, memory access sequencing, integer ALU speed, and compiler code generation quality through three synthetic workloads: linked-list manipulation, matrix multiplication, and state-machine execution.

### Environment & Compilation
- **Workload:** EEMBC CoreMark v1.0
- **Compiler:** `riscv64-unknown-elf-gcc (GCC 13.2.0)`
- **Optimization:** `-O2 -march=rv32imac -mabi=ilp32`
- **Memory Allocation:** Static allocation (`MEM_METHOD=MEM_STATIC`), Harvard-mapped RAM (`bench.ld`)
- **Simulation Harness:** Cycle-accurate Verilator driver (`bench/verilator/main.cpp`)

### Simulation Results (10 Iterations)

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

### Metrics Summary

| Parameter | Value | Analysis |
| :--- | :--- | :--- |
| **Iterations** | 10 | Standard rapid cycle-accurate simulation window |
| **Total Ticks (Timed Window)** | 14,198,392 | Hardware CLINT timer ticks between `start_time()` and `stop_time()` |
| **Cycles / Iteration** | **1,419,839.2** | Clean multi-cycle FSM sequencing with MEM-stage capability checks |
| **CoreMark / MHz** | **0.7043** | Consistent multi-cycle execution with zero pipeline stall penalties |
| **CRC Validation** | **PASS** | Validated across list, matrix, and state machine workloads |

### Reproduction Commands

```bash
# Run CoreMark simulation via top-level Makefile
make coremark

# Or directly via shell script
./coremark/run_coremark_10.sh
```

---

## 2. Dhrystone v2.1

Dhrystone evaluates integer computing and control flow throughput using string operations, structure assignments, pointer chasing, and arithmetic expressions.

### Environment & Compilation
- **Workload:** Dhrystone 2.1 (1,000 runs)
- **Compiler:** `riscv64-unknown-elf-gcc -O2 -march=rv32imac -mabi=ilp32`
- **Timer Mechanism:** Hardware CLINT timer (`mtime` at `0x0200_BFF8`, `minstret` at `0x0200_BFF0`)

### Simulation Results (1,000 Runs)

```text
Number_Of_Runs: 1000
User_Time: 2271140 cycles, 492031 insn
Cycles_Per_Instruction: 4.615
Dhrystones_Per_Second_Per_MHz: 440
DMIPS_Per_MHz: 0.250
[BENCH] dhrystone                 sim_cycles=2535756       PASS
```

### Metrics Summary

| Metric | Result | Target Standard |
| :--- | :--- | :--- |
| **User Time (Cycles)** | 2,271,140 | 1,000 benchmark loops |
| **Retired Instructions** | 492,031 | Total instruction execution count |
| **CPI (Cycles / Instruction)** | **4.615** | State machine traversal (FETCH, DECODE, EXEC, MEM, WB) |
| **IPC (Instructions / Cycle)** | **0.217** | Inverse of CPI |
| **Dhrystones / sec / MHz** | **440** | Raw throughput per megahertz |
| **DMIPS / MHz** | **0.250** | Normalized to 1757 Dhrystones/VAX MIPS |

### Reproduction Commands

```bash
# Run Dhrystone simulation via top-level Makefile
make dhrystone

# Or directly via shell script
./dhrystone/run_dhrystone.sh
```

---

## 3. Microarchitectural Analysis

### Multi-Cycle State Machine
MIST-S avoids complex forwarding and hazard detection hardware by employing a sequential multi-cycle FSM:
1. **FETCH / FETCH2:** Instruction fetch from 64 KB IMEM or DRAM; compressed RVC instructions expanded combinationally.
2. **DECODE:** Register read, immediate decoding, capability tag lookup.
3. **EXECUTE:** ALU / multiplier computation, effective address calculation.
4. **MEM:** Data access with architectural capability `{base, length}` bounds enforcement; AMO atomic read-modify-write.
5. **WB:** Register writeback.

### Hardware Capability Security
Every memory reference is checked against `{cap_base, cap_len}`:
- Out-of-bounds or untagged accesses are suppressed in hardware.
- A precise capability fault is triggered without modifying architectural state.
- In-bounds accesses proceed with **zero added cycle penalty**.
