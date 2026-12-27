#!/usr/bin/env bash
# build.sh <repo root> <out dir on an executable file system> [extra verilator args]
set -euo pipefail
R=$(realpath "$1"); O=$2; shift 2; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"; G=$R/shared/three_sipp_esr/rtl; F=$G/three_sipp_esr_pkg.sv; for m in alu regfile muldiv immgen rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
verilator --cc --exe --build -j "${J:-1}" -O3 -fno-life --assert -CFLAGS -O2 --top vtop -Wno-fatal -Wno-lint "$@" \
  -I$G -I$R/rtl --Mdir "$O/obj" -o vtop $F $R/rtl/mist_s_core.sv $H/vtop.sv $H/vtop.cpp > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
