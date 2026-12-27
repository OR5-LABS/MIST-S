<div align="center">

# MIST-S

<p align="center">
  <img src="https://img.shields.io/badge/ISA-RV32IMAC-orange" alt="ISA"/>
  <img src="https://img.shields.io/badge/Specialty-Bounds%20checking-purple" alt="Specialty"/>
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License"/>
  <a href="https://www.linkedin.com/company/open-risc-v/"><img src="https://img.shields.io/badge/LinkedIn-Follow-0077B5" alt="LinkedIn Follow"/></a>
  <a href="https://or5.org"><img src="https://img.shields.io/badge/Visit-or5.org-brightgreen?logo=google-chrome" alt="Visit or5.org"/></a>
</p>

</div>

A compact **RV32IMAC** core that catches programming mistakes in memory accesses: the hardware checks every load, store and atomic against a base and a length set by software.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zifencei`, no CSRs, and custom capability instructions |
| **Microarchitecture** | Multi-cycle FSM, non-pipelined, deterministic |
| **Memory checking** | One pair of bounds, `cap_base` and `cap_len`, for all data accesses |
| **Faults** | A forbidden or unknown instruction has no effect and is reported on output signals; the program continues |
| **Atomics** | Full `RV32A`: `LR.W` / `SC.W` + all 9 `AMO<op>.W` operations |
| **Bus Interfaces** | Separate instruction and data ports, read data in the same cycle |
| **Debug** | Simple debug port (`-DRISCV_DEBUG`): halt, resume, register access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Compressed code:** 16-bit instructions are expanded in fetch; a 32-bit instruction that crosses a word boundary takes one extra fetch
- **Misaligned loads and stores** complete in hardware as two memory accesses, without a trap
- **Verification port:** RISC-V Formal Interface (RVFI) retirement trace
- **Plain SystemVerilog** without proprietary IP

---

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof: every byte of every access is inside the bounds | proved |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference), unprivileged | **89 / 89** |
| Upstream `riscv-tests` for RV32IMAC | 62 / 62 |
| Random programs compared with an instruction-set model | 3,000,000 instructions, 0 differences |

Details: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Icarus Verilog** | 12.0 or later | Core simulation (`iverilog` / `vvp`) |
| **Python** | 3.10 or later | Test-program builders and co-simulation |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling test programs |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh            # capability smoke test
./build.sh debug      # debug port test
./build.sh regtag     # register capability tag directed test
./build.sh cap        # capability rules and fault report
./build.sh rvfi       # RISC-V Formal Interface trace self-check
./build.sh all        # run all directed tests (smoke, debug, regtag, cap, rvfi)
./build.sh clean      # remove build artifacts
./run_tests.sh        # full regression battery checked against tests/expected.txt
```

`make` runs the smoke test; `make help` lists the shortcuts for the other scripts.

Every script exits non-zero unless the test prints its `PASS` verdict.

---

## Memory Checking

Software sets the bounds with `CSETBOUNDS`. From then on, every byte of a load, store or atomic must lie in
`cap_base` ... `cap_base + cap_len - 1`; otherwise the access does not happen. The check takes no extra clock cycle.
Instruction fetches are not checked.

The checks find mistakes such as a wrong index or a wrong length. They are not a barrier against hostile
code: there is one privilege level, and any program can change the bounds.

| Instruction | Encoding (custom-0, `funct3` / `funct7`) | Effect |
| :--- | :---: | :--- |
| `CSETBOUNDS rd, rs1, rs2` | 0 / 0 | Bounds become base `rs1`, length `rs2`, and valid; `rd` = old base |
| `CGETBASE rd`, `CGETLEN rd`, `CGETTAG rd` | 1, 2, 3 / 0 | Read base, length and valid bit |
| `CCHECK rd, rs1` | 4 / 0 | `rd` = 1 if the byte at `rs1` is inside the bounds, else 0; never faults |
| `CCLEARTAG rd`, `CSETTAG rd` | 5, 6 / 0 | Clear or set the valid bit; while it is clear, every data access faults; `rd` = old valid bit |
| `CMKPTR rd, rs1` | 7 / 0 | `rd` = `rs1`, and `rd` is marked as a pointer; faults if the word at `rs1` is outside the bounds |
| `CLDCAP rd, rs1` | 7 / 1 | Load a word through a marked pointer |
| `CSTCAP rs2, rs1` | 7 / 2 | Store a word through a marked pointer |
| `CGETREGTAG rd, rs1` | 7 / 3 | `rd` = 1 if `rs1` is marked as a pointer |

Each register has a mark that says whether it holds a pointer made by `CMKPTR`. Every other instruction that
writes the register removes the mark. `CLDCAP` and `CSTCAP` fault if the pointer is not marked, not aligned
or outside the bounds, so they catch an integer used as a pointer. Ordinary loads and stores check the
bounds only. Marks exist in registers, not in memory.

### Faults

An instruction that faults reads and writes nothing, and the program continues with the next one. The
core has no trap handler; it reports each fault for one clock cycle on `fault_valid`, `fault_cause`,
`fault_pc` and `fault_addr`, for the system to act on, for example with a reset.

| Cause | Meaning |
| :---: | :--- |
| 12 | Access outside the bounds, or `CLDCAP` / `CSTCAP` without a valid pointer |
| 2 | Instruction not implemented |
| 3, 11 | `EBREAK` (with the debug port it halts the core instead), `ECALL` |
| 4, 6 | Misaligned `LR`, misaligned `SC` or other atomic |

---

## Repository Layout

```
MIST-S/
├── rtl/
│   ├── mist_s_core.sv          multi-cycle RV32IMAC datapath, bounds check
│   └── mist_s_soc.sv           simulation SoC wrapper (IMEM, DRAM, tohost)
├── shared/                     shared leaf cells (ALU, MulDiv, RegFile, ImmGen, RVC)
├── tb/                         testbenches (tb_mist_s.sv, debug, RVFI, regtag)
├── tests/                      regression list (expected.txt), formal proof
├── programs/                   smoke and register-tag programs
├── sw/                         capability and fault tests, binary-to-hex utility, linker script
├── verif/                      architecture tests and random programs: set-up and results
└── tools/                      test verdict gates
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
