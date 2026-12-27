#!/usr/bin/env bash
# run.sh <work dir on an executable file system> <first seed> <seeds> <instructions per seed>
# Random programs on MIST-S and on the independent instruction-set model in cosim.cpp. Needs Verilator.
set -euo pipefail
W=$1 a=$2 n=$3 N=$4; H=$(cd "$(dirname "$0")" && pwd); R=$H/../..; G=$R/shared/three_sipp_esr/rtl; mkdir -p "$W"
F=$G/three_sipp_esr_pkg.sv; for m in alu regfile muldiv immgen rvc; do F="$F $G/three_sipp_esr_$m.sv"; done
verilator --cc --exe --build -j "${J:-1}" -O3 -fno-life --noassert -CFLAGS "-O2 -w" --top dut -Wno-fatal -Wno-lint -I$G --Mdir "$W/obj" -o sim $F $R/rtl/mist_s_core.sv $H/dut.sv $H/cosim.cpp > "$W/build.log" 2>&1 || { grep -m12 rror "$W/build.log"; exit 1; }
"$W/obj/sim" $a $n $N
