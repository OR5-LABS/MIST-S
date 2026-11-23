#!/bin/bash
set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" &> /dev/null && pwd)"
MISTS_DIR="$(dirname "$SCRIPT_DIR")"

# Detect RISC-V GCC
TC="${RISCV_TC:-}"
if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
    RISCV_GCC="$TC/riscv-none-elf-gcc"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
    RISCV_GCC="$TC/riscv64-unknown-elf-gcc"
elif command -v riscv-none-elf-gcc &>/dev/null; then
    RISCV_GCC="riscv-none-elf-gcc"
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
    RISCV_GCC="riscv64-unknown-elf-gcc"
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
    RISCV_GCC="riscv32-unknown-elf-gcc"
elif command -v riscv64-elf-gcc &>/dev/null; then
    RISCV_GCC="riscv64-elf-gcc"
else
    echo "ERROR: No RISC-V GCC found."
    exit 1
fi
echo "[BUILD] Toolchain: $RISCV_GCC"

cd "$MISTS_DIR/bench"

echo "========================================="
echo " Building and Running CoreMark Simulation"
echo " (1000 iterations: ~7M cycles, approx. 2–5 secs)"
echo "========================================="

rm -f build/coremark.hex build/coremark.elf

make coremark ITERATIONS=1000 RISCV_GCC="$RISCV_GCC"
make run-mist-s-coremark TIMEOUT_CYCLES=2000000000

echo ""
echo "========================================="
echo " CoreMark Results"
echo "========================================="
python3 -c '
import re

log_path = "results/mist_s/coremark.log"
try:
    text = open(log_path).read()
    ticks_match = re.search(r"Total ticks\s*:\s*(\d+)", text)
    iter_match = re.search(r"Iterations\s*:\s*(\d+)", text)
    if ticks_match and iter_match:
        ticks = int(ticks_match.group(1))
        iterations = int(iter_match.group(1))
        cycles_per_iter = ticks / iterations
        coremark_per_mhz = 1000000.0 / cycles_per_iter
        print(f"Iterations:          {iterations}")
        print(f"Total Ticks:         {ticks:,}")
        print(f"Cycles / Iteration:  {cycles_per_iter:,.1f}")
        print(f"CoreMark / MHz:      {coremark_per_mhz:.4f}")
        if "Correct operation validated" in text:
            print("Validation:          PASS (CRC valid)")
        else:
            print("Validation:          FAIL")
except Exception as e:
    print(f"Error parsing log: {e}")
'
