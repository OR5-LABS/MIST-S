#!/usr/bin/env bash
# ./sim.sh <firmware.mem>   run the benchmark SoC in Verilator (no board needed)
# SIM_DIR: where to build (default build/sim).
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd); R=$D/../../rtl; G=$D/../../shared/mist_es/rtl; O=${SIM_DIR:-$D/build/sim}; mkdir -p $O; M=$(realpath "$1")
F=; for m in pkg alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc core; do F="$F $G/mist_es_$m.sv"; done
verilator --cc --exe --build -j ${JOBS:-2} -O3 -fno-life --x-assign fast --x-initial fast --noassert -CFLAGS -O2 -GBAUD=12500000 ${VARGS:-} --top arty_soc -Wno-fatal -Wno-lint \
  -I$G -I$R --Mdir $O/obj -o sim $F $R/mist_s_cap.sv $R/mist_s_core.sv \
  $D/rtl/arty_soc.sv $D/sim/main.cpp > $O/verilate.log 2>&1 || { grep -m10 %Error $O/verilate.log; tail -5 $O/verilate.log; exit 1; }
W=$(mktemp -d); trap 'rm -rf $W' EXIT; cp "$M" $W/firmware.mem; cd $W && $O/obj/sim
