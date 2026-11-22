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
G=shared/gandiva/rtl
mkdir -p sim

echo "Building MIST-S debug TB (-DRISCV_DEBUG)..."
build_sim sim/tb_mist_s_debug -g2012 -DRISCV_DEBUG -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/mist_s_core.sv tb/tb_mist_s_debug.sv
ln -sf tb_mist_s_debug sim/tb_paasha_debug 2>/dev/null || true

echo "Running MIST-S debug TB..."
sim_expect_pass '^DEBUG: PASS$' "$VVP" sim/tb_mist_s_debug
