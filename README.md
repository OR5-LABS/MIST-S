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

A compact **RV32IMAC** capability-security core for memory-safe embedded systems, secure enclaves and resource-constrained FPGA soft-cores.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC` (Machine Mode, capability extensions) |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Security & Memory Protection** | In-pipeline architectural capability bounds checking (`{cap_base, cap_len}`) |
| **Atomics** | Full `RV32A`: `LR.W` / `SC.W` + all 9 `AMO<op>.W` operations |
| **Bus Interfaces** | Harvard memory architecture with integrated CLINT |
| **Debug** | RISC-V Abstract Debug Port (`-DRISCV_DEBUG`): halt, resume, GPR access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Compressed code:** 16-bit instructions are expanded in fetch; a 32-bit instruction that crosses a word boundary takes one extra fetch
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Verification port:** RISC-V Formal Interface (RVFI) retirement trace
- **Plain SystemVerilog** without proprietary IP

---

## Resource Utilization

Synthesized and implemented using **AMD Vivado** for the `xc7a100tcsg324-1`.

| Configuration | LUTs | BRAM | DSP |
| :--- | :---: | :---: | :---: |
| **MIST-S Core** (OOC) | 2,677 | 0 | 12 |

---

## Benchmark Metrics

Measured on FPGA **Arty A7-100T**.

| Benchmark | At 50 MHz |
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
| **Vivado** | 2023.2 *(optional)* | FPGA builds |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh            # capability smoke test
./build.sh debug      # Abstract Debug Port bit-bang verification
./build.sh regtag     # register capability tag directed test
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh all        # run all directed tests (smoke, debug, regtag, rvfi)
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

Every script exits non-zero unless the test prints its `PASS` verdict.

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
