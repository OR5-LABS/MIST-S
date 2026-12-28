# Verification of MIST-S against reference models

Three set-ups: the RISC-V Architectural Certification Tests, whose expected values come from the Sail reference model, random
programs on the core and on Spike at the same time, and random programs on the core and on a small model written for MIST-S. The
tests are directed tests, not a full verification. Results are in `results/`, with the commit they belong to.

| Path | Purpose |
|---|---|
| `tb/` | The core with a 16 MB RAM and test devices, an ELF loader and an instruction trace |
| `act/mkconfig.py` | Describes the core to the test suite: the list of its architectural choices |
| `act/run.sh` | Runs every compiled test and counts the results |
| `spike/` | Random programs with interrupts on the core and on Spike, compared after every instruction, with and without wait states |
| `lockstep/` | Random programs with accesses close to the bounds, on the core and on an independent instruction-set model; `run_random.sh` uses it |

The suite itself is not copied here. Needed: riscv-arch-test `ff048d2af0f435591255c37d2cd07a2f4b2b7c26` with its Python
packages in an active virtual environment, the Sail RISC-V model 0.17.1, GCC 15 and Verilator. `$W` is a work directory on
a file system that can execute files, `$ACT` the riscv-arch-test checkout. For `CAP_TRAP=1`, add `-GCAP_TRAP=1` to the first line.

```bash
verif/tb/build.sh . $W/vt
python3 verif/act/mkconfig.py $ACT $W/cfg 0 <gcc prefix> <sail_riscv_sim>
(cd $ACT && CONFIG_FILES=$W/cfg/test_config.yaml WORKDIR=$W/actwork make)
verif/act/run.sh $W/vt/obj/vtop $W/actwork/mist-s/elfs $W/results
```

Spike does not know the capabilities. `spike/cap.h` is a model of them, which works on the registers of Spike: for a capability
instruction Spike executes a NOP, for a refused access an ECALL whose cause and value the bench replaces (`CAP_TRAP=1`) or whose
effects it takes back (`CAP_TRAP=0`). After every instruction the bench compares the bounds, the valid bit, all marks and the
fault report too.

Comparison with Spike (`7d673bdd2582a39e39d128167c80d0e068124f5d`, built as static libraries), then with the small model
(work directory, first seed, seeds, instructions, `CAP_TRAP`, wait states):

```bash
verif/spike/run.sh $SPIKE $SPIKE/build $W/spike 1000 500 8000
verif/lockstep/run.sh $W/ls 1000 150 20000 0 0
```
