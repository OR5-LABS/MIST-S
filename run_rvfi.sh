#!/usr/bin/env bash
# Build & run the Paasha RVFI self-checking testbench under Icarus.
#   bash run_rvfi.sh            # normal run  -> RVFI: PASS
#   bash run_rvfi.sh 1..5       # negative control for checker k -> RVFI: FAIL
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
NEG="${1:-0}"

# reuse the existing capability smoke hex (built by build.sh); build it if absent
if [ ! -f programs/build/paasha_smoke.hex ]; then
  echo "smoke hex missing -> building via build.sh"; bash build.sh >/dev/null 2>&1 || true
fi

echo "Building Paasha RVFI testbench..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_paasha_rvfi \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/paasha_core.sv rtl/paasha_soc.sv tb/tb_paasha_rvfi.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Paasha RVFI checker (NEG=$NEG)..."
"$VVP" sim/tb_paasha_rvfi +IMEM="$(pwd)/programs/build/paasha_smoke.hex" +NEG="$NEG"
