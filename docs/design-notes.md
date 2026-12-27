<p align="center"><a href="https://or5.org"><img src="assets/or5-logo.png" alt="OR5 Labs" width="120"></a></p>

# MIST-S

**RV32IMAC core with hardware bounds checking**. Part of the OR5 Labs core family.

[![CI](https://github.com/OR5-LABS/mist_s/actions/workflows/ci.yml/badge.svg)](https://github.com/OR5-LABS/mist_s/actions/workflows/ci.yml)

> **Status: research prototype.** What has been tested is in [tests.md](../tests.md).

## Purpose

The core of the family that catches programming mistakes in memory accesses, on a complete RV32IMAC base.

| | |
|---|---|
| ISA | RV32IMAC_Zifencei, no CSRs |
| Specialty | Bounds checking of every load, store and atomic. |
| License | MIT |

## Microarchitecture

- Multi-cycle datapath with LR/SC and all nine AMO operations as a MEM-stage read-modify-write.
- 16-bit compressed instructions expanded in fetch; PC steps by 2 or 4.
- Bounds check in the MEM state, before the bus access; pointer marks for the 32 registers.
- An instruction that faults goes to a TRAP state, which reports it and continues with the next instruction.

## Vendored dependencies

- Stateless datapath leaf cells from the OR5-era Three-SIPP-ESR (ALU, multiply/divide, register file, immediate generator and related packages) are vendored in `shared/three_sipp_esr/rtl/`. They are an older snapshot and are **not** kept in sync with [OR5-LABS/three_sipp_esr](https://github.com/OR5-LABS/three_sipp_esr).
- Common test programs, linker script and `bin2hex.py` from the OR5 tree are vendored in `shared/sw/`.

## The OR5 family

See [or5.org](https://or5.org) and the other OR5-LABS repositories. Each core has a distinct role; pick the one whose purpose matches your workload.

## License

MIT. See [LICENSE](LICENSE).
