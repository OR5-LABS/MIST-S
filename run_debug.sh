#!/usr/bin/env bash
# run_debug.sh — build & run the Paasha RISC-V Debug-Module testbench.
# Builds paasha_core with -DRISCV_DEBUG (the abstract debug port) and drives it
# from tb_paasha_debug.sv (halt / abstract GPR read+write / resume, plus a
# load-bearing negative control). Reports "DEBUG: PASS" or "DEBUG: FAIL".
set -uo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
mkdir -p sim

echo "Building Paasha debug TB (-DRISCV_DEBUG)..."
"$IVL" -g2012 -DRISCV_DEBUG -I "$G" -I rtl -o sim/tb_paasha_debug \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/paasha_core.sv tb/tb_paasha_debug.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Paasha debug TB..."
"$VVP" sim/tb_paasha_debug
