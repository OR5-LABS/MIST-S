# MIST-S architecture tests

Core: RV32IMAC plus custom capability instructions. No CSR file and no trap delivery (SYSTEM opcodes do not vector
to mtvec).

## Running

    ./build.sh arch        # build the Verilator model, run the suites
    make arch              # same, via the top-level Makefile
    python3 arch-test/run_arch_test.py [--suite S] [--test NAME] [-v]

The suite (riscv-arch-test 2.7.4, legacy framework, in-repo reference
signatures) is cloned on demand into `arch-test/riscv-arch-test`; the
`riscv-test-suite` and `riscv-test-env` links and `build/` are not tracked.
The testbench (`tb/tb_mist_s_arch.sv`) loads a flat image at address 0, runs until the
store to `tohost` (0x2000_0000) and dumps the words between `begin_signature`
and `end_signature`. The upstream suite, reference signatures and compare logic
are not modified.

riscv-arch-test 2.7.4 has no A (atomics) and no B/Zb* suite. Custom
instructions are outside the suite and are not covered here.
## Suites

| Suite | Tests | Passed | Failed | Skipped |
|---|---|---|---|---|
| I | 38 | 38 | 0 | 0 |
| M | 8 | 8 | 0 | 0 |
| C (-march=rv32imc_zicsr) | 27 | 26 | 0 | 1 |

## Not run

- privilege: needs mtvec/mcause trap delivery and CSRs; mist_s_core has neither.
- Zifencei: not part of the claimed ISA.
- F, K: not in the ISA.
- A, B/Zb*: not covered by this suite version.
- Custom instructions: outside the suite.

## Skipped

`C/cebreak-01`: installs a trap handler and compares the EBREAK trap record
(mtvec/mcause); mist_s_core has no CSR file or trap delivery.
