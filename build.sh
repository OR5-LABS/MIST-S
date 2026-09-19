#!/usr/bin/env bash
# Build & run the Paasha capability-security ("binding-noose") smoke under Icarus.
set -euo pipefail
cd "$(dirname "$0")"
IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
G=shared/gandiva/rtl
TC="${RISCV_TC:-$(dirname "$(command -v riscv-none-elf-gcc || echo /opt/riscv/bin/riscv-none-elf-gcc)")}"
GCC="$TC/riscv-none-elf-gcc"; OBJCOPY="$TC/riscv-none-elf-objcopy"
mkdir -p sim programs/build

# compile the smoke (.text.init at IMEM 0 via the shared link.ld)
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/paasha_smoke.S -o programs/build/paasha_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/paasha_smoke.elf programs/build/paasha_smoke.bin
python shared/sw/bin2hex.py programs/build/paasha_smoke.bin programs/build/paasha_smoke.hex

echo "Building Paasha SoC (DISTINCT paasha_core capability engine)..."
"$IVL" -g2012 -I "$G" -I rtl -o sim/tb_paasha \
  "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
  "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
  rtl/paasha_core.sv rtl/paasha_soc.sv tb/tb_paasha.sv 2>&1 | grep -viE "sorry|warning" || true

echo "Running Paasha capability smoke..."
"$VVP" sim/tb_paasha +IMEM="$(pwd)/programs/build/paasha_smoke.hex"
