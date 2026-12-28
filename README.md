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

An **RV32IMAC** core that catches programming mistakes in memory accesses: the hardware checks every load, store and atomic against a base and a length set by software.

![diagram](diagram.svg)

---

## Overview

| | |
| :--- | :--- |
| **ISA** | `RV32IMAC_Zicsr_Zifencei_Zicntr` and capability instructions in the custom-0 opcode (`0x0B`) |
| **Microarchitecture** | Multi-cycle, one instruction at a time |
| **Memory Checking** | One pair of bounds, `cap_base` and `cap_len`, for all data accesses; a pointer mark for each register |
| **Refused Access** | No effect, exception, and a report on output signals |
| **Privilege Modes** | Machine (M) |
| **Interrupts** | Machine timer, software and external |
| **Bus Interfaces** | Separate instruction and data ports for synchronous memories, with a wait input |
| **Debug** | Debug port: halt, resume, single step, register and CSR access |
| **Target FPGA** | Digilent Arty A7-100T |

---

## Features

- **Checked before the access:** the decision comes from registers, and a refused access never appears on the bus
- **Misaligned loads and stores** complete in hardware; both words are checked before the first one is accessed
- **Traps:** instructions that do not exist and misaligned atomics trap
- **Verification port:** RISC-V Formal Interface (RVFI), with `-DRISCV_FORMAL`
- **Plain SystemVerilog** without proprietary IP

---

## Performance

Measured on a Digilent Arty A7-100T, code and data in on-chip block RAM, GCC 14.2.0. CoreMark uses the unmodified EEMBC sources and runs for more than 10 seconds; Dhrystone is built without inlining. The bounds are checked for every load and store; that takes one clock cycle for each.

| Benchmark | 100 MHz |
| :--- | :---: |
| CoreMark, `rv32im` | **164.6 CoreMark**, 1.646 CoreMark/MHz |
| Dhrystone 2.1 | **63.9 DMIPS**, 0.639 DMIPS/MHz |

Board logs and the steps to reproduce the scores: [fpga/arty_bench/](fpga/arty_bench/).

---

## FPGA Implementation

Core only, placed and routed in the benchmark SoC with AMD Vivado 2023.2 for the Artix-7 `xc7a100tcsg324-1` (slowest speed grade).

| | |
| :--- | :---: |
| Clock (timing met) | 100 MHz |
| LUTs | 2,249 |
| Registers | 987 |
| DSP blocks | 4 |

---

## Verification

| Method | Result |
| :--- | :--- |
| Formal proof: every byte of every access is inside the bounds | proved |
| RISC-V architecture tests (`riscv-arch-test`, Sail reference) | **145 / 145** |
| Random programs with capability instructions and interrupts compared with Spike and a model of the capabilities | 16,000,000 instructions, 0 differences |
| Random programs compared with a second model | 80,000,000 instructions, 0 differences |
| Upstream `riscv-tests` for RV32IMAC and machine mode | 76 / 78; the others test triggers and memory protection |

Details: [tests.md](tests.md).

---

## Requirements

| Tool | Version | Purpose |
| :--- | :--- | :--- |
| **Verilator** | 5.018 or later | Cycle-accurate RTL simulation |
| **Python** | 3.10 or later | Test-program builders |
| **RISC-V GCC** | 13.0 or later (`riscv-none-elf-*` or `riscv64-unknown-elf-*`) | Compiling test programs |

Set `RISCV_TC=/path/to/toolchain/bin` to point at a non-`PATH` toolchain.

---

## Build & Test

```bash
./build.sh            # smoke program
./build.sh cap        # capability rules, fault report, exceptions
./build.sh regtag     # pointer marks
./build.sh debug      # debug port
./build.sh rvfi       # RISC-V Formal Interface trace
./build.sh random     # random programs against a model
./run_tests.sh        # all of these, checked against tests/expected.txt
```

`make help` lists the shortcuts. The scripts test both values of `CAP_TRAP`.

---

## Memory Checking

Software sets the bounds with `CSETBOUNDS`. From then on, every byte of a load, store or atomic must lie in
`cap_base` ... `cap_base + cap_len - 1`, and in the address space; otherwise the access does not happen. After reset the
bounds are base 0 and length `0xFFFF_FFFF`: everything except the last byte. Instruction fetches are not checked.

The checks find mistakes such as a wrong index or a wrong length. They are not a barrier against hostile
code: there is one privilege level, and any program can change the bounds.

| Instruction | Encoding (custom-0, `funct3` / `funct7`) | Effect |
| :--- | :---: | :--- |
| `CSETBOUNDS rd, rs1, rs2` | 0 / 0 | Bounds become base `rs1`, length `rs2`, and valid; `rd` = old base |
| `CGETBASE rd`, `CGETLEN rd`, `CGETTAG rd` | 1, 2, 3 / 0 | Read base, length and valid bit |
| `CCHECK rd, rs1` | 4 / 0 | `rd` = 1 if the byte at `rs1` is inside the bounds, else 0; never refused |
| `CCLEARTAG rd`, `CSETTAG rd` | 5, 6 / 0 | Clear or set the valid bit; while it is clear, every data access is refused; `rd` = old valid bit |
| `CMKPTR rd, rs1` | 7 / 0 | `rd` = `rs1`, and `rd` is marked as a pointer; refused if the word at `rs1` is outside the bounds |
| `CLDCAP rd, rs1` | 7 / 1 | Load a word through a marked pointer |
| `CSTCAP rs2, rs1` | 7 / 2 | Store a word through a marked pointer |
| `CGETREGTAG rd, rs1` | 7 / 3 | `rd` = 1 if `rs1` is marked as a pointer |

Each register has a mark that says whether it holds a pointer made by `CMKPTR`. Every other instruction that
writes the register removes the mark. `CLDCAP` and `CSTCAP` are refused if the pointer is not marked, not aligned
or outside the bounds, so they catch an integer used as a pointer. Ordinary loads and stores check the
bounds only. Marks exist in registers, not in memory.

### Refused Accesses and Traps

A refused instruction reads and writes nothing, and the core takes an exception: `mcause` = 24, the first code for custom use,
and `mtval` = address.

The core also reports each instruction that was not executed for one clock cycle on `fault_valid`, `fault_cause`,
`fault_pc` and `fault_addr`, for the system to act on, for example with a reset.

| `fault_cause` | `mcause` | Meaning |
| :---: | :---: | :--- |
| 12 | 24 | Access outside the bounds, or `CLDCAP` / `CSTCAP` without a valid pointer |
| 2 | 2 | Instruction not implemented |
| 3, 11 | 3, 11 | `EBREAK` (after a debugger has set `dcsr.ebreakm` it halts the core instead), `ECALL` |
| 4, 6 | 4, 6 | Misaligned `LR`, misaligned `SC` or other atomic |

A trap handler runs with the bounds of the program. If it uses memory, it must open them first and restore them at the
end; `sw/trap_test.S` (check 9) shows this with one free register. A handler that saves and restores registers in memory
removes their marks: it must read them with `CGETREGTAG` and set them again with `CMKPTR`.

**Option without exception:** with the parameter `CAP_TRAP=0` a refused access does not trap. It still has no effect and is still
reported on the fault outputs, and the program goes on with the next instruction. All other faults trap as before. The tests cover both values.

---

## Repository Layout

```
MIST-S/
├── rtl/
│   ├── mist_s_core.sv          scalar core and capability unit, connected
│   ├── mist_s_cap.sv           capability unit: bounds, pointer marks, capability instructions
│   ├── mist_s_soc.sv           small SoC with memories, for the tests
│   └── files.sh                list of the RTL files, for the scripts
├── shared/mist_es/rtl/         the MIST-ES scalar core with atomics and an interface for the capability unit
├── fpga/arty_bench/            benchmark SoC for the Arty A7-100T
├── programs/, sw/              directed test programs
├── tb/                         testbenches
├── tests/                      expected results of the regression, formal proof
└── verif/                      architecture tests, comparison with Spike and with a second model
```

---

## License

Released under the [MIT License](LICENSE) — free for commercial, research, and academic use.
