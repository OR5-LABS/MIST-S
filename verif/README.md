# Architecture tests and random programs for MIST-S

The RISC-V Architectural Certification Tests check themselves; their expected values come from the Sail
reference model. MIST-S has no CSRs and no traps, so only the unprivileged groups apply. They are
directed tests, not a full verification. Results are in `results/`, each with the commit it belongs to.

| Path | Purpose |
|---|---|
| `tb/` | The core with a 16 MB RAM and test devices, an ELF loader and an instruction trace. Read data is valid only while the core asks for it |
| `act/run.sh` | Runs every compiled test and counts the results |
| `lockstep/` | Random programs on the core and on an independent instruction-set model: `lockstep/run.sh $W/ls 1000 150 20000` |
| `riscv-tests/riscv_test.h` | Environment for the upstream `riscv-tests` without CSRs and traps |

The tests are compiled with the riscv-arch-test commit `ff048d2af0f435591255c37d2cd07a2f4b2b7c26` for an
RV32IMAC core with 16 MB of RAM at `0x8000_0000`; copy the groups `I`, `M`, `Zmmul`, `Zaamo`, `Zalrsc`, `Zca`
and `Zifencei` to one directory. `$W` is a work directory on a file system that can execute files.

```bash
verif/tb/build.sh . $W/vt
verif/act/run.sh $W/vt/obj/vtop <directory with the ELF files> $W/results
```
