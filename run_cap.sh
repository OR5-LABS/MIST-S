#!/usr/bin/env bash
# run_cap.sh - the capability rules (sw/cap_test.S) and the fault report (sw/fault_test.S, compared with
# sw/fault_test.expected).
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"; G=shared/three_sipp_esr/rtl; mkdir -p sim programs/build
PRE=""; for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf- riscv32-unknown-elf-; do command -v "${p}gcc" > /dev/null && { PRE=$p; break; }; done
[ -n "$PRE" ] || { echo "ERROR: RISC-V GCC not found."; exit 1; }
build_sim sim/tb_mist_s_cap -g2012 -I "$G" -I rtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/mist_s_core.sv rtl/mist_s_soc.sv tb/tb_mist_s.sv
for t in cap_test fault_test; do
  "${PRE}gcc" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -Wl,-Ttext=0 sw/$t.S -o programs/build/$t.elf
  "${PRE}objcopy" -O binary -j .text programs/build/$t.elf programs/build/$t.bin
  python3 sw/bin2hex.py programs/build/$t.bin programs/build/$t.hex > /dev/null
done
sim_expect_pass '^\[TB\] PASS$' "$VVP" sim/tb_mist_s_cap "+IMEM=$(pwd)/programs/build/cap_test.hex"
"$VVP" sim/tb_mist_s_cap "+IMEM=$(pwd)/programs/build/fault_test.hex" +FAULTS | grep '^\[FAULT\]' > sim/fault_test.txt || true
if diff sw/fault_test.expected sim/fault_test.txt; then echo "FAULTS: PASS"; else echo "FAULTS: FAIL"; exit 1; fi
