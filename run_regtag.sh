#!/usr/bin/env bash
# Build & run the Paasha REGISTER-CAPABILITY-TAG directed test under Icarus.
#   bash run_regtag.sh          # normal run  -> [TB] PASS  (tohost==1)
#   bash run_regtag.sh <NEG>    # negative control: corrupt one expected value
#
# The directed test exercises the register tag file: CMKPTR mints a tagged
# pointer, ordinary arithmetic clears the tag, and a capability-checked
# CLDCAP/CSTCAP faults when the base register is untagged or out of bounds.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
NEG="${1:-0}"
mkdir -p sim programs/build

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/paasha_regtag.S -o programs/build/paasha_regtag.elf
"$OBJCOPY" -O binary -j .text programs/build/paasha_regtag.elf programs/build/paasha_regtag.bin
python shared/sw/bin2hex.py programs/build/paasha_regtag.bin programs/build/paasha_regtag.hex

echo "Building Paasha register-tag directed test..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_paasha_regtag \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/paasha_core.sv rtl/paasha_soc.sv tb/tb_paasha_regtag.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Paasha register-tag directed test (NEG=$NEG)..."
"$VVP" sim/tb_paasha_regtag +IMEM="$(pwd)/programs/build/paasha_regtag.hex" +NEG="$NEG"
