#!/usr/bin/env bash
# run.sh <work dir on an executable file system> <first seed> <seeds> <instructions per seed> [CAP_TRAP] [wait states 0|1]
# Random programs on MIST-S and on the independent instruction-set model in cosim.cpp. Needs Verilator.
set -euo pipefail
W=$1 a=$2 n=$3 N=$4 T=${5:-1} S=${6:-0}; H=$(cd "$(dirname "$0")" && pwd); cd "$H/../.."; . rtl/files.sh; mkdir -p "$W"; W=$(cd "$W" && pwd)
[ -n "${NOBUILD:-}" ] || ${VERILATOR:-verilator} --cc --exe --build -j "${J:-1}" -O3 -fno-life --noassert -CFLAGS "-O2 -w -DCAP_TRAP=$T" -GCAP_TRAP=$T -GSTALL=$S --top dut -Wno-fatal -Wno-lint -I$K --Mdir "$W/obj" -o sim $F $H/dut.sv $H/cosim.cpp > "$W/build.log" 2>&1 || { grep -m12 rror "$W/build.log"; exit 1; }
"$W/obj/sim" $a $n $N
