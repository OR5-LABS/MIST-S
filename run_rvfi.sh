#!/usr/bin/env bash
# run_rvfi.sh — consistency of the RVFI trace over the smoke program, with CAP_TRAP = 0 and 1, and five negative
# controls: each damages one field that the bench observes, and the check of this field must notice.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
build_prog programs/mist_s_smoke.S mist_s_smoke
for t in 0 1; do
  build_sim rvfi$t tb_mist_s_rvfi $t -DRISCV_FORMAL rtl/mist_s_soc.sv tb/tb_mist_s_rvfi.sv
  sim_expect_pass '^RVFI: PASS$' sim/rvfi$t/run +IMEM=programs/build/mist_s_smoke.hex
done
for n in 1 2 3 4 5; do sim_expect_fail '^RVFI: FAIL' sim/rvfi0/run +IMEM=programs/build/mist_s_smoke.hex +NEG=$n; done
