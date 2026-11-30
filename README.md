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

A compact **RV32IMAC** capability-security core written in SystemVerilog. Built around a deterministic multi-cycle state machine with zero pipeline or hazard overhead, it targets memory-safe embedded systems, capability-based secure enclaves, tamper-resistant control planes, and resource-constrained FPGA soft-cores.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC` (Machine Mode, capability extensions) |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Security & Memory Protection** | In-pipeline architectural capability bounds checking (`{cap_base, cap_len}`) |
| **Pointer Provenance** | Shadow register capability tags on `x0`–`x31` (`CMKPTR`, `CLDCAP`, `CSTCAP`) |
| **Atomics** | Full `RV32A`: `LR.W` / `SC.W` + all 9 `AMO<op>.W` operations |
| **Bus Interfaces** | Harvard memory architecture with integrated CLINT |
| **Debug** | RISC-V Abstract Debug Port (`-DRISCV_DEBUG`): halt, resume, GPR access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Predictable, Zero-Hazard Execution:** Single instruction walks a short FSM (`FETCH` → `DECODE` → `EXEC` → `MEM` → `WB`) with zero pipeline hazards and no forwarding complexity
- **Hardware-Enforced Capability Bounds:** Every load, store, and atomic is checked against an architectural `{cap_base, cap_len}` pair inside the core. Out-of-bounds or untagged accesses are suppressed and raise a precise capability-fault trap, with zero cycle penalty for in-bounds accesses
- **Register Capability Tags:** 32 shadow tag bits bind pointers held in `x0`–`x31`. The custom `CMKPTR`, `CLDCAP`, and `CSTCAP` instructions mint, query, and enforce pointer provenance
- **Complete RV32A Atomics:** `LR.W`, `SC.W`, and all nine AMO operations executed as atomic read-modify-write sequences in the `MEM` stage
- **Full RV32C Support:** 16-bit compressed instructions are expanded combinationally in fetch; word-straddling 32-bit instructions take one extra fetch beat
- **Hardware-Resolved Misalignment:** Unaligned loads and stores are handled natively in hardware as two memory beats without raising exceptions
- **RISC-V Formal Interface (RVFI):** Built-in retirement trace signals for formal verification
- **Clean Synthesizable RTL:** Pure SystemVerilog with no proprietary IP, verified across Icarus Verilog, Verilator, and Vivado

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** targeting the **Arty A7-100T** (`xc7a100tcsg324-1`) evaluation board.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-S Core** (OOC) | 2,677 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | FPGA (Arty A7-100T @ 50 MHz) |
| :--- | :--- |
| **CoreMark 1.0** (10 iter) | **0.7124 CoreMark/MHz** |
| **Dhrystone 2.1** (1,000 runs) | **0.244 DMIPS/MHz** |

Detailed results: **[tests.md](tests.md)**

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling firmware and test programs |
| **Vivado** | 2023.2 *(optional)* | FPGA synthesis and implementation for Digilent Arty A7-100T (xc7a100tcsg324-1) |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

A single top-level **Makefile** covers the most common workflows. For fine-grained control every action is also available directly through `build.sh`.

### Makefile targets

```bash
make              # compile RTL + run self-checking capability smoke test
make debug        # Abstract Debug Port verification
make regtag       # register-tag capability suite
make rvfi         # RISC-V Formal Interface trace verification
make clean        # remove simulation and build artifacts
make help         # list all targets
```

### All `build.sh` actions

```bash
./build.sh            # capability smoke test
./build.sh debug      # Abstract Debug Port bit-bang verification
./build.sh regtag     # register capability tag directed test
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh all        # run all directed tests (smoke, debug, regtag, rvfi)
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

Every action exits non-zero if the testbench reports `FAIL`, `TIMEOUT`, `MISMATCH`, or does not print its `PASS` verdict.

For in depth results and per-test details: **[tests.md](tests.md)**.

---

## Memory Safety & Capability Architecture

MIST-S implements architectural capability-based security inspired by the CHERI and ARM Morello models, optimized for low-area embedded systems:

| Mechanism | Implementation | Security Benefit |
| :--- | :--- | :--- |
| **In-Pipeline Bounds** | Architectural `{cap_base, cap_len}` registers inside the core | Prevents spatial memory violations (buffer overflows, out-of-bounds indexing) |
| **MEM-Stage Enforcement** | Bounds check executed synchronously on loads, stores, and atomics | Suppresses illegal writes before memory commit; zero in-bounds penalty |
| **Register Capability Tags** | 32 shadow 1-bit tags tracking valid pointer provenance | Prevents pointer forgery, arbitrary pointer arithmetic, and type confusion |
| **Tagged Memory Instructions** | `CMKPTR`, `CLDCAP`, `CSTCAP` custom instructions | Enforces capability propagation across register loads and stores |
| **Atomic Memory Safety** | `LR.W` / `SC.W` and 9 AMO RMW operations pass through bounds checker | Closes TOCTOU race condition vulnerabilities during atomic memory updates |

---

## Repository Layout

```
MIST-S/
├── Makefile                    top-level build & test entry point
├── build.sh                    fine-grained simulation & test driver
├── tests.md                    comprehensive verification & test report
├── rtl/
│   ├── mist_s_core.sv          multi-cycle RV32IMAC datapath & capability FSM
│   └── mist_s_soc.sv           simulation SoC wrapper (IMEM, DRAM, CLINT, tohost)
├── shared/                     shared leaf cells (ALU, MulDiv, RegFile, ImmGen, RVC)
├── tb/                         testbenches (tb_mist_s.sv, debug, RVFI, regtag)
├── tests/                      regression test baseline (expected.txt)
├── programs/                   assembly smoke test builders
├── sw/                         firmware, binary-to-hex utilities, linker script
└── tools/                      test verdict gates
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
