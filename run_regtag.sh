#!/usr/bin/env bash
# Build & run the Paasha REGISTER-CAPABILITY-TAG directed test under Icarus.
#   bash run_regtag.sh          # normal run + both negative controls
#   bash run_regtag.sh <NEG>    # one specific run: 0 = normal, 1/2 = controls
#
# The directed test exercises the register tag file: CMKPTR mints a tagged
# pointer, ordinary arithmetic clears the tag, and a capability-checked
# CLDCAP/CSTCAP faults when the base register is untagged or out of bounds.
#
# With no argument the script runs all three cases and exits non-zero unless
#   NEG=0 -> "[TB] PASS"          (the feature works)
#   NEG=1 -> "[TB] FAIL"          (coarse control: tag file forced all-ones)
#   NEG=2 -> "[TB] FAIL"          (surgical control: enforcement path defeated)
# so a control that stopped being load-bearing fails the build instead of
# quietly passing.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
NEG="${1:-all}"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/paasha_regtag.S -o programs/build/paasha_regtag.elf
"$OBJCOPY" -O binary -j .text programs/build/paasha_regtag.elf programs/build/paasha_regtag.bin
python shared/sw/bin2hex.py programs/build/paasha_regtag.bin programs/build/paasha_regtag.hex

echo "Building Paasha register-tag directed test..."
build_sim sim/tb_paasha_regtag -g2012 -I "$G" -I rtl \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/paasha_core.sv rtl/paasha_soc.sv tb/tb_paasha_regtag.sv

HEX="$(pwd)/programs/build/paasha_regtag.hex"

run_case() {  # $1 = NEG value
  echo "Running Paasha register-tag directed test (NEG=$1)..."
  if [ "$1" = 0 ]; then
    sim_expect_pass '^\[TB\] PASS$' "$VVP" sim/tb_paasha_regtag "+IMEM=$HEX" "+NEG=$1"
  else
    sim_expect_fail '^\[TB\] FAIL' "$VVP" sim/tb_paasha_regtag "+IMEM=$HEX" "+NEG=$1"
  fi
}

if [ "$NEG" = all ]; then
  run_case 0
  run_case 1
  run_case 2
else
  run_case "$NEG"
fi
