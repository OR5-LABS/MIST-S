#!/usr/bin/env bash
# ============================================================================
# build.sh — build & run MIST-S (capability RV32IMAC) under Icarus Verilog.
#
#   ./build.sh [sim|all|debug|regtag|cap|rvfi|clean]
#
#   sim / default   build & run capability smoke test under Icarus Verilog
#   all             run all directed testbenches (smoke, debug, regtag, rvfi)
#   debug           build & run debug port testbench
#   regtag          build & run register-tag capability directed testbench
#   cap             capability rules and fault report
#   rvfi            build & run RVFI interface testbench
#   clean           remove simulation and build artifacts
# ============================================================================
set -euo pipefail
cd "$(dirname "$0")"

. tests/verdict.sh

IVL="${IVERILOG:-iverilog}"
VVP="${VVP:-vvp}"
PYTHON="${PYTHON:-$(command -v python3 || command -v python)}"
ACTION="${1:-sim}"
G=shared/three_sipp_esr/rtl

# ---- Toolchain Auto-Detection ----------------------------------------------
TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""

if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="$TC/riscv-none-elf-gcc"
  OBJCOPY="$TC/riscv-none-elf-objcopy"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="$TC/riscv64-unknown-elf-gcc"
  OBJCOPY="$TC/riscv64-unknown-elf-objcopy"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv-none-elf-gcc)
  OBJCOPY=$(command -v riscv-none-elf-objcopy)
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-elf-gcc)
  OBJCOPY=$(command -v riscv64-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

if [[ "$ACTION" == "clean" ]]; then
  rm -rf sim build programs/build *.vcd
  echo "Cleaned build and simulation artifacts."
  exit 0
fi

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found. Install gcc-riscv64-unknown-elf or set RISCV_TC."
  exit 1
fi

mkdir -p sim build programs/build

# ---- Debug Target ----------------------------------------------------------
if [[ "$ACTION" == "debug" ]]; then
  bash run_debug.sh
  exit $?
fi

# ---- Register Tag Target ---------------------------------------------------
if [[ "$ACTION" == "regtag" ]]; then
  bash run_regtag.sh
  exit $?
fi

# ---- Capability rules -------------------------------------------------------
if [[ "$ACTION" == "cap" ]]; then
  bash run_cap.sh
  exit $?
fi

# ---- RVFI Target -----------------------------------------------------------
if [[ "$ACTION" == "rvfi" ]]; then
  bash run_rvfi.sh
  exit $?
fi

# ---- Smoke Simulation Target (Default / sim) -------------------------------
build_smoke() {
  "$GCC" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
    -T shared/sw/link.ld programs/mist_s_smoke.S -o programs/build/mist_s_smoke.elf
  "$OBJCOPY" -O binary -j .text programs/build/mist_s_smoke.elf programs/build/mist_s_smoke.bin
  "$PYTHON" sw/bin2hex.py programs/build/mist_s_smoke.bin programs/build/mist_s_smoke.hex

  echo "Building MIST-S SoC (mist_s_core capability engine)..."
  build_sim sim/tb_mist_s -g2012 -I "$G" -I rtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
    rtl/mist_s_core.sv rtl/mist_s_soc.sv tb/tb_mist_s.sv

  echo "Running MIST-S capability smoke..."
  sim_expect_pass '^\[TB\] PASS$' \
    "$VVP" sim/tb_mist_s "+IMEM=$(pwd)/programs/build/mist_s_smoke.hex"
}

if [[ "$ACTION" == "sim" ]]; then
  build_smoke
  exit $?
fi

if [[ "$ACTION" == "all" ]]; then
  build_smoke
  bash run_debug.sh
  bash run_regtag.sh
  bash run_cap.sh
  bash run_rvfi.sh
  exit 0
fi

echo "Unknown action: $ACTION"
echo "Usage: ./build.sh [sim|all|debug|regtag|cap|rvfi|clean]"
exit 1
