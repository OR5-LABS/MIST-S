#!/usr/bin/env bash
# run_regtag.sh — marks of registers (programs/mist_s_regtag.S), with CAP_TRAP = 0 and 1, and two negative controls:
#   NEG=1  every register is always marked           NEG=2  the same, only while CLDCAP or CSTCAP is executed
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
build_prog programs/mist_s_regtag.S mist_s_regtag
for t in 0 1; do
  build_sim regtag$t tb_mist_s_regtag $t rtl/mist_s_soc.sv tb/tb_mist_s_regtag.sv
  sim_expect_pass '^\[TB\] PASS$' sim/regtag$t/run +IMEM=programs/build/mist_s_regtag.hex +NEG=0
  for n in 1 2; do sim_expect_fail '^\[TB\] FAIL' sim/regtag$t/run +IMEM=programs/build/mist_s_regtag.hex +NEG=$n; done
done
