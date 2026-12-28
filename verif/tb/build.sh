#!/usr/bin/env bash
# build.sh <repo root> <out dir on an executable file system> [extra verilator args]
set -euo pipefail
R=$(realpath "$1"); O=$2; shift 2; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$O"; K=$R/shared/mist_es/rtl; F=$K/mist_es_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc core; do F="$F $K/mist_es_$m.sv"; done
verilator --cc --exe --build -j "${J:-1}" -O3 -fno-life --assert -DRISCV_FORMAL -CFLAGS -O2 --top vtop -Wno-fatal -Wno-lint "$@" \
  -I$K --Mdir "$O/obj" -o vtop $F $R/rtl/mist_s_cap.sv $R/rtl/mist_s_core.sv $H/vtop.sv $H/vtop.cpp > "$O/build.log" 2>&1 || { grep -m12 rror "$O/build.log"; exit 1; }
