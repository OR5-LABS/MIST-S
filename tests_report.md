# MIST-S Processor Core — Comprehensive Verification & Test Report

**Core Under Test:** MIST-S (RV32IMAC Multi-Cycle RISC-V Capability-Security Core)  
**Toolchains & Simulators:**
- **GCC:** `riscv64-unknown-elf-gcc 13.2.0` (`-march=rv32imac -mabi=ilp32`)
- **Simulation Engines:** `Icarus Verilog 12.0` (`iverilog` / `vvp`), `Verilator 5.020`

---

## Executive Summary

Every test target across the MIST-S repository was executed systematically. All tests passed with **zero failures** and **zero regressions**.

| Test Category | Total Targets | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **Core Functional & Capability Tests** | 4 | 4 | 0 | 0 | **PASS** |
| **Official ISA Suites (`riscv-tests`)** | 77 | 61 | 0 | 16* | **PASS** |
| **Industry Benchmarks (Verilator)** | 2 | 2 | 0 | 0 | **PASS** |
| **Automated Regression Suite (`run_tests.sh`)** | 5 | 5 | 0 | 0 | **PASS** |

> [!NOTE]  
> *Architectural skips in `riscv-tests`: All 16 skips are `rv32mi` tests requiring machine-mode CSRs (`Zicsr`) and architectural `mtvec` trap vectoring. MIST-S is designed as a machine-mode capability engine without a CSR file (SYSTEM opcodes are treated as no-ops), bounding data access via in-pipeline hardware enforcement.

---

## 1. Core Functional & Capability Microarchitecture Tests

These targets test the core datapath, FSM control logic, CHERI/Morello-style `{base, length}` capability enforcement, register capability tags, atomic operations, compressed instructions, debug module, and RVFI formal interface.

| Target | Command | Test Type | Cycles / Details | Verdict |
| :--- | :--- | :--- | :--- | :---: |
| **Capability Smoke Test** | `./build.sh sim` | In-pipeline capability bounds check (`programs/mist_s_smoke.S`) | Halts at **cycle 709** with `tohost = 0x0000_0001` | **PASS** |
| **Hardware Debug Module** | `./build.sh debug` | Abstract debug port verification (`tb/tb_mist_s_debug.sv`) | Halt, resume, GPR inspection/modification pass | **PASS** |
| **Register Tag Directed Test** | `./build.sh regtag` | Register-tag capability operations (`programs/mist_s_regtag.S`) | 1 nominal run (PASS) + 2 negative controls (FAIL as designed) | **PASS** |
| **RVFI Formal Interface** | `./build.sh rvfi` | RISC-V Formal Interface invariant checking | 1 nominal run (PASS) + 5 negative controls (FAIL as designed) | **PASS** |

---

## 2. Official Architectural Compliance (`riscv-tests`)

Executed via `./run_isa.sh`. Evaluated against the official RISC-V architectural test suites vendored under `third_party/compliance/riscv-tests/`.

| Suite | Tests Run | Passed | Failed | Skipped | Status |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **`rv32ui` (Base Integer)** | 42 | 42 | 0 | 0 | **PASS** |
| **`rv32um` (Hardware Multiply & Divide)** | 8 | 8 | 0 | 0 | **PASS** |
| **`rv32ua` (Atomic Memory Operations)** | 10 | 10 | 0 | 0 | **PASS** |
| **`rv32uc` (Compressed Instructions)** | 1 | 1 | 0 | 0 | **PASS** |
| **`rv32mi` (Machine-Mode CSR & Traps)** | 16 | 0 | 0 | 16 | **SKIP** |
| **Total** | **77** | **61** | **0** | **16** | **PASS** |

### Atomic Operations (`rv32ua`) Detail

| Test | Instructions Covered | Verdict |
| :--- | :--- | :---: |
| `rv32ua-amoadd_w` | Atomic memory add | **PASS** |
| `rv32ua-amoand_w` | Atomic bitwise AND | **PASS** |
| `rv32ua-amomax_w` | Atomic signed maximum | **PASS** |
| `rv32ua-amomaxu_w`| Atomic unsigned maximum | **PASS** |
| `rv32ua-amomin_w` | Atomic signed minimum | **PASS** |
| `rv32ua-amominu_w`| Atomic unsigned minimum | **PASS** |
| `rv32ua-amoor_w`  | Atomic bitwise OR | **PASS** |
| `rv32ua-amoswap_w`| Atomic memory word swap | **PASS** |
| `rv32ua-amoxor_w` | Atomic bitwise XOR | **PASS** |
| `rv32ua-lrsc`     | Load-reserved / Store-conditional pair | **PASS** |

### Compressed Instructions (`rv32uc`) Detail
- `rv32uc-rvc`: All RVC compressed forms (C.ADDI, C.LW, C.SW, C.J, etc.) pass via fetch-stage decompressor (`three_sipp_esr_rvc`).

### Negative Control
- Corrupted `rv32ui/add` test case 2 correctly reports `tohost = 0x0000_0005`, confirming the simulation harness actively executes test bodies rather than falling through.

---

## 3. Industry Benchmarks (Cycle-Accurate Verilator)

Executed via `./build.sh bench` or `make bench`.

| Benchmark | Configuration | Metric | Status |
| :--- | :--- | :--- | :---: |
| **CoreMark 1.0** | 10 iterations, `-O2`, static memory | **0.7043 CoreMark/MHz** (1,419,839.2 cycles/iter) | **PASS** (CRC Validated) |
| **Dhrystone 2.1** | 1,000 runs, `-O2`, inline support | **0.250 DMIPS/MHz** (440 Dhrystones/sec/MHz, CPI = 4.615) | **PASS** |

---

## 4. Automated Regression Status (`run_tests.sh`)

Automated validation against `tests/expected.txt`:

```text
PASS    build.sh
PASS    run_debug.sh
PASS    run_isa.sh
PASS    run_regtag.sh
PASS    run_rvfi.sh
```

All 5 test scripts match their recorded exit codes, PASS counts, and negative control FAIL counts with 100% precision.
