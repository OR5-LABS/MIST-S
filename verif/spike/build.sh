#!/usr/bin/env bash
# build.sh <spike source> <spike build> <work dir> <bench dir of the core (core.h, dut.sv)> "<verilator options and RTL files>" ["<C++ defines>"]
set -euo pipefail
S=$1 B=$2 W=$3 C=$(realpath "$4") V=$5 D=${6:-}; H=$(cd "$(dirname "$0")" && pwd); mkdir -p "$W"
INC="-iquote $H -iquote $C -iquote $B -iquote $S -iquote $S/riscv -iquote $S/softfloat -iquote $S/fesvr -iquote $S/disasm"
verilator --cc --exe --build -j 1 -O3 --noassert --top dut -Wno-fatal -Wno-lint -CFLAGS "-std=c++20 -O2 -w -fno-access-control $INC $D" \
  -LDFLAGS "$B/libriscv.a $B/libdisasm.a $B/libsoftfloat.a $B/libfesvr.a -ldl -lpthread" --Mdir "$W" -o sim $V "$C/dut.sv" "$H/cosim.cpp" > "$W.log" 2>&1 || { grep -m12 -E 'rror|undefined' "$W.log"; exit 1; }
