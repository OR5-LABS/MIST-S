#!/usr/bin/env bash
# build.sh — build and run MIST-S (RV32IMAC with bounds checking) in Verilator.
#   ./build.sh [sim]                          smoke program, with CAP_TRAP = 0 and 1
#   ./build.sh cap|regtag|debug|rvfi|random   the script run_<name>.sh
#   ./build.sh all                            all of them
#   ./build.sh clean
set -euo pipefail
cd "$(dirname "$0")"
ACTION="${1:-sim}"; ALL="cap regtag debug rvfi random"
smoke() {
  . tests/verdict.sh
  build_prog programs/mist_s_smoke.S mist_s_smoke
  for t in 0 1; do
    build_sim smoke$t tb_mist_s $t rtl/mist_s_soc.sv tb/tb_mist_s.sv
    sim_expect_pass '^\[TB\] PASS$' sim/smoke$t/run +IMEM=programs/build/mist_s_smoke.hex
  done
}
case "$ACTION" in
  sim) smoke;;
  all) smoke; for s in $ALL; do bash run_$s.sh; done;;
  cap|regtag|debug|rvfi|random) bash run_$ACTION.sh;;
  clean) rm -rf sim build programs/build; echo "Cleaned.";;
  *) echo "usage: ./build.sh [sim|cap|regtag|debug|rvfi|random|all|clean]"; exit 1;;
esac
