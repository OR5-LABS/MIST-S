#!/usr/bin/env bash
# ============================================================================
# build.sh — build & run MIST-S (capability RV32IMAC) under Icarus Verilog.
#
#   ./build.sh [sim|all|debug|regtag|rvfi|arch|arch-sim|dhrystone|coremark|bench|clean]
#
#   sim / default   build & run capability smoke test under Icarus Verilog
#   all             run all directed testbenches (smoke, debug, regtag, rvfi)
#   debug           build & run JTAG / Debug-Module testbench
#   regtag          build & run register-tag capability directed testbench
#   rvfi            build & run RVFI interface testbench
#   arch            build the Verilator model and run the RISC-V Architecture Test suite
#   arch-sim        build only the architecture-test simulator
#   dhrystone       run Dhrystone 2.1 benchmark (cycle-accurate Verilator)
#   coremark        run CoreMark 1.0 benchmark (10 iterations via Verilator)
#   bench           run full Verilator benchmark suite (CoreMark + Dhrystone + report)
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

# ---- Official RISC-V Architecture Test (riscv-arch-test 2.7.4) --------------
if [[ "$ACTION" == "arch-sim" || "$ACTION" == "arch" ]]; then
  echo "Building MIST-S architecture-test simulator (Verilator)..."
  verilator --binary -j 0 -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -Wno-BLKLOOPINIT -Wno-PINMISSING --timescale 1ns/1ps \
    --Mdir sim/arch_obj -o ../tb_mist_s_arch -I"$G" -Irtl \
    "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv" \
    "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv" \
    rtl/mist_s_core.sv tb/tb_mist_s_arch.sv
  if [[ "$ACTION" == "arch" ]]; then
    echo "Running RISC-V Architecture Test suite..."
    "$PYTHON" arch-test/run_arch_test.py
    exit $?
  fi
  exit 0
fi

# ---- Benchmark Targets -----------------------------------------------------
if [[ "$ACTION" == "dhrystone" ]]; then
  bash dhrystone/run_dhrystone.sh
  exit $?
fi

if [[ "$ACTION" == "coremark" ]]; then
  bash coremark/run_coremark_10.sh
  exit $?
fi

if [[ "$ACTION" == "bench" ]]; then
  echo "Running MIST-S benchmark suite (CoreMark + Dhrystone) via Verilator..."
  make -C bench all \
    ${ITERATIONS:+ITERATIONS="$ITERATIONS"} \
    ${NUM_RUNS:+NUM_RUNS="$NUM_RUNS"}
  exit $?
fi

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
  bash run_rvfi.sh
  exit 0
fi

echo "Unknown action: $ACTION"
echo "Usage: ./build.sh [sim|all|debug|regtag|rvfi|arch|arch-sim|dhrystone|coremark|bench|clean]"
exit 1
