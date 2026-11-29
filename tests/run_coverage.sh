#!/usr/bin/env bash
# ==============================================================================
# tests/run_coverage.sh — Aggregated RTL Line Coverage for MIST-S (Verilator)
# ==============================================================================
set -euo pipefail
cd "$(dirname "$0")/.."

COVDIR="sim/cov"
mkdir -p "$COVDIR/dats"
rm -f "$COVDIR"/dats/*.dat

G="shared/three_sipp_esr/rtl"
R="rtl"
CELLS=(
  "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" "$G/three_sipp_esr_regfile.sv"
  "$G/three_sipp_esr_muldiv.sv" "$G/three_sipp_esr_immgen.sv" "$G/three_sipp_esr_rvc.sv"
)
VFLAGS="--binary --timing --coverage-line -Wno-fatal -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNOPTFLAT -Wno-TIMESCALEMOD -Wno-MULTIDRIVEN -Wno-PINMISSING -I$G -I$R"

build_cov() {
  local name="$1"; shift
  verilator $VFLAGS --Mdir "$COVDIR/${name}_obj" -o "../tb_${name}" "$@" > /dev/null
}

echo "[COV-BUILD] Building coverage simulators..."
build_cov soc     "${CELLS[@]}" "$R/mist_s_core.sv" "$R/mist_s_soc.sv" tb/tb_mist_s.sv --top-module tb_mist_s
build_cov dbg     -DRISCV_DEBUG "${CELLS[@]}" "$R/mist_s_core.sv" tb/tb_mist_s_debug.sv --top-module tb_mist_s_debug
build_cov isa     "${CELLS[@]}" "$R/mist_s_core.sv" "$R/mist_s_soc.sv" tb/tb_mist_s_isa.sv --top-module tb_mist_s_isa
build_cov regtag  "${CELLS[@]}" "$R/mist_s_core.sv" "$R/mist_s_soc.sv" tb/tb_mist_s_regtag.sv --top-module tb_mist_s_regtag
build_cov rvfi    "${CELLS[@]}" "$R/mist_s_core.sv" "$R/mist_s_soc.sv" tb/tb_mist_s_rvfi.sv --top-module tb_mist_s_rvfi
build_cov arch    "${CELLS[@]}" "$R/mist_s_core.sv" tb/tb_mist_s_arch.sv --top-module tb_mist_s_arch
build_cov alu     "$G/three_sipp_esr_pkg.sv" "$G/three_sipp_esr_alu.sv" tb/tb_three_sipp_esr_alu.sv --top-module tb_three_sipp_esr_alu

# 1. Compile test programs
TCP=$(command -v riscv-none-elf-gcc || command -v riscv32-unknown-elf-gcc || command -v riscv64-unknown-elf-gcc)
TCP_DIR=$(dirname "$TCP")
PREFIX=$(basename "$TCP" | sed 's/-gcc$//')
GCC="$TCP_DIR/$PREFIX-gcc"
OBJCOPY="$TCP_DIR/$PREFIX-objcopy"

mkdir -p programs/build
"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_s_smoke.S -o programs/build/mist_s_smoke.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_s_smoke.elf programs/build/mist_s_smoke.bin
python3 shared/sw/bin2hex.py programs/build/mist_s_smoke.bin programs/build/mist_s_smoke.hex > /dev/null

"$GCC" -march=rv32im_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_s_regtag.S -o programs/build/mist_s_regtag.elf
"$OBJCOPY" -O binary -j .text programs/build/mist_s_regtag.elf programs/build/mist_s_regtag.bin
python3 shared/sw/bin2hex.py programs/build/mist_s_regtag.bin programs/build/mist_s_regtag.hex > /dev/null

"$GCC" -march=rv32imac_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax \
  -T shared/sw/link.ld programs/mist_s_cov.S -o programs/build/mist_s_cov.elf
"$OBJCOPY" -O binary -j .text -j .data programs/build/mist_s_cov.elf programs/build/mist_s_cov.bin
python3 shared/sw/bin2hex.py programs/build/mist_s_cov.bin programs/build/mist_s_cov.hex > /dev/null

# 2. Run SoC and feature tests
echo "[COV-RUN] Executing SoC, Debug, RegTag, RVFI, and Closure tests..."
./"$COVDIR"/tb_soc    +IMEM=programs/build/mist_s_smoke.hex  +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/smoke.dat > /dev/null
./"$COVDIR"/tb_soc    +IMEM=programs/build/mist_s_cov.hex    +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/cov.dat > /dev/null
./"$COVDIR"/tb_regtag +IMEM=programs/build/mist_s_regtag.hex +NEG=0 +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/regtag.dat > /dev/null
./"$COVDIR"/tb_dbg    +verilator+coverage+file+"$COVDIR"/dats/dbg.dat > /dev/null
./"$COVDIR"/tb_rvfi   +IMEM=programs/build/mist_s_smoke.hex  +NEG=0 +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/rvfi.dat > /dev/null
./"$COVDIR"/tb_alu    +verilator+coverage+file+"$COVDIR"/dats/alu.dat > /dev/null

# 3. Run ISA tests
echo "[COV-RUN] Executing ISA compliance tests..."
for h in build/isa/*.hex; do
  [ -f "$h" ] || continue
  stem=$(basename "$h" .hex)
  ./"$COVDIR"/tb_isa +IMEM="$h" +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/isa_${stem}.dat > /dev/null || true
done

# 4. Run Arch tests (if available)
if ls arch-test/build/*/*/*.hex &>/dev/null; then
  echo "[COV-RUN] Executing RISC-V arch-test suite..."
  i=0
  for h in arch-test/build/*/*/*.hex; do
    [ -f "$h" ] || continue
    i=$((i+1))
    ./"$COVDIR"/tb_arch +IMEM="$h" +SIG=/dev/null +MAXCYC=100000 +verilator+coverage+file+"$COVDIR"/dats/arch_${i}.dat > /dev/null || true
  done
fi

rm -rf "$COVDIR/ann_all"
verilator_coverage --annotate-all --annotate "$COVDIR/ann_all" --annotate-min 1 "$COVDIR"/dats/*.dat > /dev/null

python3 - << 'PY'
import os, re
ann_dir = "sim/cov/ann_all"
tot_i = 0; tot_c = 0
for fn in sorted(os.listdir(ann_dir)):
    if not fn.endswith(".sv") or fn.startswith("tb_"): continue
    inst = 0; cov = 0
    for l in open(os.path.join(ann_dir, fn)):
        m = re.match(r'^([%~ ])(\d+)\s', l)
        if m:
            inst += 1
            if int(m.group(2)) > 0: cov += 1
    if inst > 0:
        tot_i += inst; tot_c += cov
        print(f"{fn:28s}: {cov:4d}/{inst:4d} ({100*cov/inst:6.2f}%)")
print("-" * 45)
print(f"{'TOTAL RTL':28s}: {tot_c:4d}/{tot_i:4d} ({100*tot_c/tot_i:6.2f}%)")
PY
