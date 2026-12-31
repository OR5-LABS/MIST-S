<div align="center">

# MIST-S

**An RV32IMAC multi-cycle core that checks every data access against bounds set by software, to catch programming mistakes in memory accesses**

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Pipeline-Multi--cycle-purple" alt="Pipeline"/>
  <img src="https://img.shields.io/badge/CoreMark%2FMHz-1.65-0969da" alt="CoreMark/MHz"/>
  <img src="https://img.shields.io/badge/DMIPS%2FMHz-0.64-0969da" alt="DMIPS/MHz"/>
  <img src="https://img.shields.io/badge/Artix--7-100%20MHz-0969da" alt="Artix-7 clock"/>
  <a href="https://github.com/OR5-LABS/MIST-S/actions/workflows/ci.yml"><img src="https://github.com/OR5-LABS/MIST-S/actions/workflows/ci.yml/badge.svg" alt="CI"/></a>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen" alt="or5.org"/></a>
</p>

</div>

![Block diagram of MIST-S: fetch, execute, memory with bounds check, multiply and divide, capability unit](diagram.svg)

## Overview

MIST-S compares the address of every load, store and atomic with a base and a length before the access is made. An access outside the
bounds has no effect and raises an exception. A mark for each register shows whether it holds a pointer made by `CMKPTR`, so that an
integer used as a pointer is caught too.

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei`, counters `cycle` and `instret`, capability instructions in the custom-0 opcode (`0x0B`) |
| **Microarchitecture** | Multi-cycle, one instruction at a time |
| **Memory checking** | One pair of bounds, `cap_base` and `cap_len`, for all data accesses; a pointer mark for each register |
| **Refused access** | No effect, exception with `mcause` = 24, and a report on output signals |
| **Privilege modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external |
| **Memory interface** | Separate synchronous instruction and data ports with a wait input |
| **Debug** | Debug port: halt, resume, single step, register and CSR access |
| **Target FPGA** | Digilent Arty A7-100T |

## Features

- **Checked before the access:** the decision comes from registers; the bus sees allowed accesses only
- **All bytes checked:** every byte of 1-, 2- and 4-byte accesses, misaligned ones and wrap-around included
- **Pointer marks:** `CLDCAP` and `CSTCAP` accept only an aligned pointer that is marked and inside the bounds
- **Fault report:** cause, `pc` and address of each instruction that was not executed, on output signals
- **Two reactions:** exception (`CAP_TRAP=1`, default) or report and continue (`CAP_TRAP=0`)
- **Misaligned loads and stores** complete in hardware
- **Verification port:** RISC-V Formal Interface (RVFI), with `-DRISCV_FORMAL`

## Performance

Measured on the Digilent Arty A7-100T with code and data in on-chip block RAM, GCC 14.2.0. Benchmark design and commands: [fpga/arty_bench](fpga/arty_bench/).

| Benchmark | Per MHz | At 100 MHz |
| :--- | :---: | :---: |
| CoreMark, `rv32im` | **1.646 CoreMark/MHz** | 164.6 CoreMark |
| Dhrystone 2.1 | **0.639 DMIPS/MHz** | 63.9 DMIPS |

## FPGA Implementation

The core in the benchmark SoC, placed and routed with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1`.

| | |
| :--- | :---: |
| Clock | 100 MHz |
| LUTs | 2,249 |
| Registers | 987 |
| DSP blocks | 4 |

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof: every byte of every data access is inside the bounds | proved |
| RISC-V architecture tests, Sail reference | **145 / 145** |
| Random programs compared with Spike and a model of the capabilities | 16,000,000 instructions, 0 differences |
| Random programs compared with a second model | 80,000,000 instructions, 0 differences |
| Upstream `riscv-tests` | 76 / 78 |

Full report: [tests.md](tests.md)

## Getting Started

### Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| Verilator | 5.020 or later | Simulation |
| Python | 3.10 or later | Test-program builders |
| RISC-V GCC | 13.2 or later, `riscv-none-elf-*` or `riscv64-unknown-elf-*` | Test programs and firmware |
| Vivado | 2023.2 | FPGA builds |

`RISCV_TC=/path/to/toolchain/bin` selects a toolchain that is not on `PATH`.

### Build and test

```bash
./build.sh            # smoke program
./build.sh cap        # capability rules, fault report, exceptions
./build.sh regtag     # pointer marks
./build.sh debug      # debug port
./build.sh rvfi       # retirement trace
./build.sh random     # random programs against a model
./run_tests.sh        # all of these, compared with tests/expected.txt
./build.sh clean      # remove simulation files
```

## Capability Instructions

After reset the base is 0 and the length `0xFFFF_FFFF`. `CSETBOUNDS` sets the pair of bounds that applies to the whole program.

| Instruction | `funct3` / `funct7` | Effect |
| :--- | :---: | :--- |
| `CSETBOUNDS rd, rs1, rs2` | 0 / 0 | Base = `rs1`, length = `rs2`, valid; `rd` = old base |
| `CGETBASE rd`, `CGETLEN rd`, `CGETTAG rd` | 1, 2, 3 / 0 | Read base, length, valid bit |
| `CCHECK rd, rs1` | 4 / 0 | `rd` = 1 if the byte at `rs1` is inside the bounds, else 0 |
| `CCLEARTAG rd`, `CSETTAG rd` | 5, 6 / 0 | Clear or set the valid bit; `rd` = old value |
| `CMKPTR rd, rs1` | 7 / 0 | `rd` = `rs1`, marked as a pointer |
| `CLDCAP rd, rs1` | 7 / 1 | Load a word through a marked pointer |
| `CSTCAP rs2, rs1` | 7 / 2 | Store a word through a marked pointer |
| `CGETREGTAG rd, rs1` | 7 / 3 | `rd` = mark of `rs1` |

Rules, fault causes and trap handlers: [docs/design-notes.md](docs/design-notes.md#memory-checking).

## Repository Layout

```
MIST-S/
├── rtl/
│   ├── mist_s_core.sv          scalar core and capability unit, connected
│   ├── mist_s_cap.sv           capability unit: bounds, pointer marks, capability instructions
│   ├── mist_s_soc.sv           small SoC with memories, for the tests
│   └── files.sh                list of the RTL files, for the scripts
├── shared/mist_es/rtl/         MIST-ES scalar core with atomics and an interface for the capability unit
├── tb/                         testbenches
├── programs/, sw/              directed test programs
├── tests/                      expected results, formal proof
├── verif/                      architecture tests, comparison with Spike and with a second model
├── fpga/arty_bench/            benchmark SoC for the Arty A7-100T
└── docs/                       design notes
```

## Documentation

- [tests.md](tests.md): test report
- [docs/design-notes.md](docs/design-notes.md): memory checking, traps, timing, microarchitecture
- [verif/README.md](verif/README.md): architecture tests and comparison with the models
- [fpga/arty_bench/README.md](fpga/arty_bench/README.md): benchmarks on the board

## License

Released under the [MIT License](LICENSE).
