#!/usr/bin/env bash
# run_debug.sh — build & run the MIST-S RISC-V Debug-Module testbench.
# Builds mist_s_core with -DRISCV_DEBUG (the abstract debug port) and drives it
# from tb_mist_s_debug.sv (halt / abstract GPR read+write / resume, plus a
# load-bearing negative control). Exits non-zero unless the testbench prints
# "DEBUG: PASS" and no failure line.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/three_sipp_esr/rtl
mkdir -p sim

echo "Building MIST-S debug TB (-DRISCV_DEBUG)..."
build_sim sim/tb_mist_s_debug -g2012 -DRISCV_DEBUG -I "$G" -I rtl \
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
  rtl/mist_s_core.sv tb/tb_mist_s_debug.sv

echo "Running MIST-S debug TB..."
sim_expect_pass '^DEBUG: PASS$' "$VVP" sim/tb_mist_s_debug
