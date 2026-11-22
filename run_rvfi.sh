#!/usr/bin/env bash
# Build & run the MIST-S RVFI self-checking testbench under Icarus.
#   bash run_rvfi.sh            # normal run + all five negative controls
#   bash run_rvfi.sh <NEG>      # one specific run: 0 = normal, 1..5 = controls
#
# With no argument the script runs all six cases and exits non-zero unless
#   NEG=0    -> "RVFI: PASS"   (all five riscv-formal invariants hold)
#   NEG=1..5 -> "RVFI: FAIL"   (each control corrupts one observed field and
#                               MUST trip exactly the checker it targets)
# so a checker that stopped being load-bearing fails the build instead of
# quietly passing.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
NEG="${1:-all}"

# reuse the existing capability smoke hex (built by build.sh); build it if absent
if [ ! -f programs/build/mist_s_smoke.hex ]; then
  echo "smoke hex missing -> building via build.sh"
  bash build.sh > /dev/null 2>&1 || true
fi
if [ ! -f programs/build/mist_s_smoke.hex ]; then
  echo "VERDICT: could not produce programs/build/mist_s_smoke.hex"; exit 1
fi

echo "Building MIST-S RVFI testbench..."
build_sim sim/tb_mist_s_rvfi -g2012 -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/mist_s_core.sv rtl/mist_s_soc.sv tb/tb_mist_s_rvfi.sv
ln -sf tb_mist_s_rvfi sim/tb_paasha_rvfi 2>/dev/null || true

HEX="$(pwd)/programs/build/mist_s_smoke.hex"

run_case() {  # $1 = NEG value
  echo "Running MIST-S RVFI checker (NEG=$1)..."
  if [ "$1" = 0 ]; then
    sim_expect_pass '^RVFI: PASS$' "$VVP" sim/tb_mist_s_rvfi "+IMEM=$HEX" "+NEG=$1"
  else
    sim_expect_fail '^RVFI: FAIL' "$VVP" sim/tb_mist_s_rvfi "+IMEM=$HEX" "+NEG=$1"
  fi
}

if [ "$NEG" = all ]; then
  for k in 0 1 2 3 4 5; do run_case "$k"; done
else
  run_case "$NEG"
fi
