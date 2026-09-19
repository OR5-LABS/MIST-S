# Paasha

**Capability-security RV32IMAC core**. Part of the OR5 Labs AstraV core family.

[![CI](https://github.com/OR5-LABS/paasha/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/paasha/actions/workflows/ci.yml)

> **Status: research prototype.** It builds, passes its own self-checking simulations, and passes the official riscv-tests RV32IMAC user-mode suites (see [Test status](#test-status)). It has not been through RISCOF architectural compliance testing, formal verification or silicon, and is not yet production-ready.

## Purpose

The family's memory-safety core: capability checks on memory accesses, on a complete RV32IMAC base.

| | |
|---|---|
| ISA | RV32IMAC (machine mode only; **no Zicsr** — see [Known limitations](#known-limitations)) |
| Specialty | Capability-based memory safety. |
| License | MIT |

## Microarchitecture

- Multi-cycle datapath with LR/SC and all nine AMO operations as a MEM-stage read-modify-write.
- 16-bit compressed instructions expanded in fetch; PC steps by 2 or 4.
- Misaligned loads and stores complete in hardware as a two-beat access (no trap).
- An architectural capability register `{base, length, tag}` inside the core bounds **every** data access: plain loads and stores, atomics, and the register-tag capability ops. An out-of-bounds or untagged access is suppressed and takes a precise capability-fault trap.
- Register capability tags shadow `x0..x31` (`run_regtag.sh`).

## Build and test

Requirements: Icarus Verilog 12, Python 3, and a RISC-V GCC. Scripts look for `riscv-none-elf-gcc` on `PATH`, or in the directory given by `RISCV_TC`. On Ubuntu, `gcc-riscv64-unknown-elf` works once aliased to the `riscv-none-elf-` prefix (see `.github/workflows/ci.yml`).

```bash
./run_tests.sh             # run every test and compare with tests/expected.txt
./run_tests.sh --baseline  # re-record the baseline after an intended change
./run_isa.sh               # official riscv-tests ISA suites, per-test results
```

`run_tests.sh` compares each script's exit code and PASS/FAIL verdict counts with the recorded baseline. Each test script now also gates its own exit code on the testbench verdict through `tests/verdict.sh`: a run that prints `FAIL`, `TIMEOUT`, `MISMATCH`, an error, or no PASS verdict at all makes the script exit non-zero, and a deliberate negative control that *stops* failing is reported as a vacuous check rather than a pass. Some tests run negative controls on purpose, so the baseline contains expected FAIL lines.

## Test status

Recorded in an Ubuntu 24.04 container (Icarus Verilog 12, GCC 13.2 for RISC-V) on 20 September 2026.

| Script | Exit | PASS lines | FAIL lines | Result |
|---|---|---|---|---|
| `build.sh` | 0 | 1 | 0 | Pass (capability smoke) |
| `run_debug.sh` | 0 | 1 | 0 | Pass (Debug Module) |
| `run_isa.sh` | 0 | 61 | 0 | Pass (official riscv-tests) |
| `run_regtag.sh` | 0 | 1 | 4 | Pass (1 real run + 2 negative controls) |
| `run_rvfi.sh` | 0 | 1 | 559 | Pass (1 real run + 5 negative controls) |

The FAIL lines in the last two rows are the negative controls reporting failure as designed; `run_tests.sh` compares those counts against `tests/expected.txt`.

### ISA test results

`./run_isa.sh` builds the official [riscv-tests](https://github.com/riscv-software-src/riscv-tests) sources vendored under `third_party/compliance/riscv-tests/` against the "p" (physical, machine-mode) environment adapted to this SoC in `third_party/compliance/env/`, and runs each one on `tb/tb_paasha_isa.sv` over the unmodified `rtl/paasha_soc.sv`.

**61 passed, 0 failed, 16 skipped of 77.**

| Suite | Pass | Fail | Skip |
|---|---|---|---|
| `rv32ui` | 42 | 0 | 0 |
| `rv32um` | 8 | 0 | 0 |
| `rv32ua` | 10 | 0 | 0 |
| `rv32uc` | 1 | 0 | 0 |
| `rv32mi` | 0 | 0 | 16 |

All 16 skips are `rv32mi`. Every one of them needs a machine-mode CSR file and `mtvec` trap delivery, which this core does not have; `run_isa.sh` prints each test's full reason (several additionally need an illegal-instruction exception, a misaligned-address exception, PMP, debug triggers, the counters, or S-mode). Nothing is dropped silently — the printed total always accounts for all 77 vendored sources.

`run_isa.sh` ends with a negative control: it corrupts the expected result of `rv32ui/add` test case 2 in a scratch copy and requires the core to report `tohost=5` (`(2<<1)|1`). That proves the harness really executes the test bodies rather than falling through to the PASS path.

## Fixed in this revision

Three RTL defects were found by the new ISA suites and directed tests, and each fix is backed by a test that fails before it and passes after:

1. **`paasha_soc` silently dropped data-side writes to IMEM.** The data port decoded `in_imem` for reads but had no IMEM case on the write path, so a store into the instruction-memory region was neither written nor faulted. `rv32uc/rvc` failed at test case 6 (`tohost=0x0000000d`) because its `data` block is assembled inline in `.text`; it passes with the write path added.
2. **`paasha_soc` aliased every fetch address into IMEM.** `imem_idx` truncated the fetch address, so a jump to the DRAM window fetched IMEM instead of the real target. `rv32ui/fence_i` failed (`unexpected trap reached the env trap vector`) because it executes code from its `.data` section; it passes now that fetch decodes the DRAM window like the data port does.
3. **Atomics bypassed the capability bounds check.** `cap_fault` covered only `is_load || is_store`, so `AMO<op>.W`, `LR.W` and `SC.W` could read and write outside the installed capability — a hole in the core's own security claim. Check (7) added to `programs/paasha_smoke.S` aims an out-of-bounds `amoswap.w`/`amoadd.w` at a sentinel word; it reported `tohost=2` before the fix and passes now, with `rv32ua` still fully passing.

## Known limitations

- **No Zicsr.** `paasha_core` has no CSR file and executes every SYSTEM opcode (`CSRRW`/`CSRRS`/`CSRRC` and their immediate forms, `ECALL`, `EBREAK`, `MRET`) as a no-op. There is no `mtvec`, so the only exception is the in-pipeline capability fault, which resumes at the following instruction instead of vectoring to a handler. Adding the CSR file, architectural trap delivery and the exceptions the `rv32mi` suite expects (illegal instruction, misaligned address, PMP, triggers, counters) is a core-sized change and was not attempted here. This is why the ISA table above shows 16 `rv32mi` skips, and why the ISA line in the table at the top of this README reads RV32IMAC rather than RV32IMAC + Zicsr.
- Unknown and reserved opcodes execute as no-ops rather than raising an illegal-instruction exception.
- Instruction fetch is not capability-bounds-checked; the capability bounds data accesses only.
- The capability model is custom and not CHERI-compatible.
- `paasha_soc` is a simulation harness (two 32 KiB RAMs and a tohost mailbox), not a bus-based SoC; there is no UART, interrupt controller or AXI interface.
- No riscv-arch-test (RISCOF) results, riscv-formal proofs, coverage data, FPGA timing closure or ASIC results are published yet. The RVFI port is checked by the testbench in `run_rvfi.sh`, not by a formal engine.

## Vendored dependencies

- Stateless datapath leaf cells from the AstraV-era Gandiva (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/gandiva/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/gandiva](https://github.com/OR5-LABS/gandiva).
- Common test programs, linker script and `bin2hex.py` from the AstraV tree are vendored in `shared/sw/`.
- The official riscv-tests ISA sources are vendored unmodified in `third_party/compliance/riscv-tests/` under their own BSD license (`third_party/compliance/riscv-tests/LICENSE`). Only the suites this core targets and the `rv64*` bodies those suites `#include` are included. The environment in `third_party/compliance/env/` is OR5 Labs' own adaptation, not upstream.

## Design notes

The original author notes are in [`docs/design-notes.md`](docs/design-notes.md). They have not been re-verified; where they disagree with this README, this README and the tests are authoritative.

## The AstraV family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
