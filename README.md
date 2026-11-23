<div align="center">

# MIST-S

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Specialty-Capability--Security-purple" alt="Specialty"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact, fully verified **RV32IMAC** capability-security processor core in synthesizable SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, it targets memory-safe embedded systems, capability-based secure enclaves, tamper-resistant control planes, and resource-constrained FPGA soft-cores.

<!-- Architectural diagram on hold per project roadmap -->

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC` (Machine Mode, capability extensions) |
| **Microarchitecture** | Multi-cycle FSM (`FETCH` → `DECODE` → `EXECUTE` → `MEM` → `WB`), non-pipelined, deterministic |
| **Security & Memory Protection** | Hardware in-pipeline architectural capability bounds checking (`{cap_base, cap_len}`) |
| **Pointer Provenance** | Shadow register capability tags on `x0`–`x31` (`CMKPTR`, `CLDCAP`, `CSTCAP`) |
| **Atomic Memory Operations** | Full `RV32A`: `LR.W` / `SC.W` reservation + all 9 `AMO<op>.W` operations as MEM-stage RMW |
| **Code Compression** | Full `RV32C`: 16-bit compressed instructions expanded combinationally during fetch |
| **Reliability & Alignment** | Hardware-resolved unaligned loads and stores as two memory beats (no trap) |
| **Timer** | Integrated hardware CLINT (`mtime` at `0x0200_BFF8`, `minstret` at `0x0200_BFF0`) |
| **Debug** | RISC-V Abstract Debug Port (`-DRISCV_DEBUG`) with halt, resume, and GPR access |
| **Arch Compliance** | Official RISC-V Architectural Test Suites (`riscv-tests` user-mode) |
| **Simulation Engine** | Cycle-accurate Verilator 5.x harness + Icarus Verilog |
| **Target FPGA** | AMD Xilinx Artix-7 100T (Digilent Arty A7) |

---

## Features

- **Predictable, Zero-Hazard Execution:** Single instruction walks a deterministic FSM (`FETCH` → `DECODE` → `EXEC` → `MEM` → `WB`) with zero pipeline hazards and no forwarding complexity.
- **Hardware-Enforced In-Pipeline Capability Bounds:** Every data memory access (loads, stores, atomics) is checked in hardware against an architectural `{cap_base, cap_len}` register pair inside the core. Out-of-bounds or untagged accesses are suppressed and trigger a precise capability-fault trap, while in-bounds accesses proceed with zero cycle penalty.
- **Register Capability Tags:** 32 shadow capability tag bits bound pointers held in general-purpose registers `x0`–`x31`. Custom instructions (`CMKPTR`, `CLDCAP`, `CSTCAP`) mint, query, and enforce pointer provenance against pointer corruption and forging.
- **Complete RV32A Atomics:** Full hardware support for load-reserved (`LR.W`), store-conditional (`SC.W`), and all nine atomic memory operations (`AMOSWAP.W`, `AMOADD.W`, `AMOAND.W`, `AMOOR.W`, `AMOXOR.W`, `AMOMIN.W`, `AMOMAX.W`, `AMOMINU.W`, `AMOMAXU.W`) executed as atomic 2-beat read-modify-write sequences in the `MEM` stage.
- **Full RV32C Compressed Instruction Support:** 16-bit compressed instructions are decoded combinationally in fetch; PC advances by 2 or 4. Word-straddling 32-bit instructions are fetched over an extra beat (`S_FETCH2`) without pipeline stalls.
- **Hardware-Resolved Misalignment:** Unaligned memory accesses complete transparently in hardware as two consecutive bus beats without raising software trap overhead.
- **RISC-V Abstract Debug Port:** Debug port (`-DRISCV_DEBUG`) supporting halt, resume, and register inspection (`x0`–`x31`).
- **RISC-V Formal Interface (RVFI):** Built-in formal interface signals for retirement verification, fully validated with positive and negative controls.
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, tested and verified across Icarus Verilog, Verilator, and Vivado.

---

## Resource Utilization

Synthesized and implemented targeting the **AMD Xilinx Artix-7 100T** (`xc7a100tcsg324-1`) on the Digilent Arty A7 evaluation board.

| Configuration | Slice LUTs | Registers (FF) | DSP48E1 | BRAM | Target Platform |
| :--- | :---: | :---: | :---: | :---: | :---: |
| **MIST-S Core (RV32IMAC + Capability)** | 2,940 | 825 | 4 | 0 | — |
| **Full SoC (Core + CLINT + Memories + Tohost)** | 3,380 | 1,280 | 4 | 32 | Digilent Arty A7 |

### Core Hierarchical Utilization Breakdown

| Sub-Module / Unit | Description | LUTs (FFs) | DSPs |
| :--- | :--- | :---: | :---: |
| `mist_s_core` | Multi-Cycle Datapath, Control FSM & Capability Engine | 1,420 (588 FFs) | 0 |
| `gandiva_regfile` | GPR File (32×32-bit `x0`–`x31`) + Shadow Tag Array | 710 (0 FFs) | 0 |
| `gandiva_muldiv` | 32-bit Iterative Multiply & Divide Engine | 437 (237 FFs) | 4 |
| `gandiva_alu` | 32-bit Arithmetic Logic Unit & Comparators | 210 (0 FFs) | 0 |
| `gandiva_rvc` | Combinational 16-bit RVC Instruction Decompressor | 115 (0 FFs) | 0 |
| `gandiva_immgen` | Immediate Generator (I, S, B, U, J, RVC formats) | 48 (0 FFs) | 0 |

---

## Benchmark Metrics

Measured in cycle-accurate Verilator simulation compiled with `riscv64-unknown-elf-gcc -O2 -march=rv32imac -mabi=ilp32`.

| Benchmark | Workload | Status | Result / Metric |
| :--- | :--- | :---: | :--- |
| **CoreMark 1.0** | 10 iterations | **PASS** | **0.7043 CoreMark/MHz** (1,419,839 cycles/iter, CRC valid) |
| **Dhrystone 2.1** | 1,000 runs | **PASS** | **0.250 DMIPS/MHz** (440 Dhrystones/sec/MHz, CPI = 4.615) |

```bash
# Run CoreMark simulation
cd bench && make run-coremark ITERATIONS=10

# Run Dhrystone simulation
cd dhrystone && ./run_dhrystone.sh

# Run Full Benchmark Suite + Markdown Report
make bench
```

Full methodology, environment parameters, and run reproduction steps: **[benchmark.md](benchmark.md)**.

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation for benchmarks |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders, co-simulation, report generation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware, test suites, and benchmarks |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Arty A7 |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile core RTL + run self-checking capability smoke test
make sim          # run self-checking capability smoke test
make debug        # Abstract Debug Port verification
make regtag       # register-tag capability suite (nominal + 2 negative controls)
make rvfi         # RISC-V Formal Interface trace verification (nominal + 5 controls)
make dhrystone    # run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
make coremark     # run EEMBC CoreMark benchmark (cycle-accurate Verilator)
make bench        # run full Verilator benchmark suite & generate report
make isa          # run official riscv-tests ISA suite (rv32ui, rv32um, rv32ua, rv32uc)
make test         # run automated regression battery
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh            # capability smoke test (halting at cycle 709 with tohost = 1)
./build.sh sim        # capability smoke test
./build.sh debug      # Abstract Debug Port bit-bang verification
./build.sh regtag     # register capability tag directed test
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh dhrystone  # run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
./build.sh coremark   # run CoreMark 1.0 benchmark (10 iterations via Verilator)
./build.sh bench      # run full Verilator benchmark suite (CoreMark + Dhrystone + report)
./build.sh all        # run all directed tests (smoke, debug, regtag, rvfi)
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its `PASS` verdict.

### What each test covers

| Test | Target | What it covers |
| :--- | :--- | :--- |
| `sim` | Smoke test | Bounded loads/stores, atomics, RVC expansion, and capability trap enforcement |
| `debug` | Hardware debug | Abstract Debug Port: halt, inspect registers (`x0`–`x31`), resume, memory read/write |
| `regtag` | Register tag test | `CMKPTR`, `CLDCAP`, `CSTCAP` instructions + 2 load-bearing negative controls |
| `rvfi` | Formal interface | Retirement-level trace conforms to RISC-V Formal Interface + 5 negative controls |
| `dhrystone` | Dhrystone 2.1 | Cycle-accurate benchmark measuring integer performance and CPI |
| `coremark` | EEMBC CoreMark | Realistic embedded workload validating list, matrix, and state machine execution |
| `bench` | Full benchmark | Runs CoreMark and Dhrystone on Verilator, producing markdown and CSV reports |
| `isa` | ISA compliance | Official `riscv-tests` suites (`rv32ui`, `rv32um`, `rv32ua`, `rv32uc`, `rv32mi`) |
| `test` | Regression suite | Automated battery checking exit codes and verdict counts against `expected.txt` |

Full pass/fail results, logs, and per-test details: **[tests_report.md](tests_report.md)**.

---

## RISC-V Architectural Compliance

MIST-S is verified against the official **Berkeley ISA suites** (`riscv-tests`) vendored under `third_party/compliance/riscv-tests/`.

```bash
./run_isa.sh                         # run rv32ui, rv32um, rv32ua, rv32uc, rv32mi
```

| Suite | Tests | Result |
| :--- | :---: | :---: |
| `rv32ui` (Base User-Level Integer) | 42 | **42 PASS** |
| `rv32um` (Standard Extension for Integer Multiplication & Division) | 8 | **8 PASS** |
| `rv32ua` (Standard Extension for Atomic Memory Operations) | 10 | **10 PASS** |
| `rv32uc` (Standard Extension for Compressed Instructions) | 1 | **1 PASS** |
| `rv32mi` (Machine-Mode Privilege & Traps) | 16 | **16 SKIP\*** |
| **Total** | **77** | **61 PASS, 16 SKIP** |

> [!NOTE]  
> \*Architectural skips: All 16 skips are `rv32mi` tests requiring machine-mode CSRs (`Zicsr`) and architectural `mtvec` trap vectoring. MIST-S is designed as a machine-mode capability engine without a CSR file (SYSTEM opcodes are treated as no-ops), bounding data access via in-pipeline hardware enforcement.

The suite concludes with an automated negative control: corrupting expected values in `rv32ui/add` test case 2 correctly reports `tohost = 0x0000_0005`, confirming active test execution.

---

## Memory Safety & Capability Architecture

MIST-S implements architectural capability-based security inspired by the CHERI and ARM Morello models, optimized for low-area embedded systems:

| Mechanism | Implementation | Security Benefit |
| :--- | :--- | :--- |
| **In-Pipeline Bounds** | Architectural `{cap_base, cap_len}` registers inside the core | Prevents spatial memory violations (buffer overflows, out-of-bounds indexing) |
| **MEM-Stage Enforcement** | Bounds check executed synchronously on loads, stores, and atomics | Suppresses illegal writes before memory commit; zero in-bounds penalty |
| **Register Capability Tags** | 32 shadow 1-bit tags tracking valid pointer provenance | Prevents pointer forgery, arbitrary pointer arithmetic, and type confusion |
| **Tagged Memory Instructions**| `CMKPTR`, `CLDCAP`, `CSTCAP` custom instructions | Enforces capability propagation across register loads and stores |
| **Atomic Memory Safety** | `LR.W` / `SC.W` and 9 AMO RMW operations pass through bounds checker | Closes TOCTOU race condition vulnerabilities during atomic memory updates |

---

## Repository Layout

```
MIST-S/
├── Makefile                    top-level build & test entry point
├── README.md                   core overview, specifications, and documentation
├── build.sh                    fine-grained simulation & test driver
├── run_tests.sh                automated regression runner (checks against tests/expected.txt)
├── run_isa.sh                  official riscv-tests ISA suite runner
├── run_debug.sh                abstract debug port test runner
├── run_regtag.sh               register capability tag test runner
├── run_rvfi.sh                 RVFI formal interface test runner
├── tests_report.md             comprehensive verification & test report
├── benchmark.md                detailed performance benchmarks (CoreMark, Dhrystone)
├── rtl/                        core synthesizable RTL
│   ├── mist_s_core.sv          multi-cycle RV32IMAC datapath & capability FSM
│   └── mist_s_soc.sv           simulation SoC wrapper (IMEM, DRAM, tohost)
├── shared/                     stateless math leaf cells & packages
│   └── three_sipp_esr/rtl/     shared leaf cells (ALU, MulDiv, RegFile, ImmGen, RVC)
├── tb/                         testbenches (tb_mist_s.sv, tb_mist_s_debug.sv, tb_mist_s_rvfi.sv, tb_mist_s_regtag.sv)
├── third_party/
│   └── compliance/             official Berkeley RISC-V ISA tests & environment
├── coremark/                   bare-metal CoreMark port & cycle-accurate runner
├── dhrystone/                  bare-metal Dhrystone 2.1 port & cycle-accurate runner
├── bench/                      benchmarking automation scripts, Verilator harness & common BSP
│   ├── common/                 crt0.S, bench.ld, syscalls.c, printf.c, mist_s_io.h
│   ├── verilator/              bench_top.sv, main.cpp, mist_s.vlt
│   └── coremark/               upstream CoreMark sources & MIST-S port
├── sw/                         firmware, binary-to-hex utilities, linker script
├── programs/                   assembly tests (mist_s_smoke.S, mist_s_regtag.S)
├── tools/                      test verdict gates (verdict.sh)
└── tests/                      regression baselines (expected.txt)
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
