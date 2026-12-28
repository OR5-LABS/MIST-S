#!/usr/bin/env bash
# run_cap.sh - the capability rules (sw/cap_test.S), the fault report (sw/fault_test.S, compared with
# sw/fault_test.expected) and the exceptions (sw/trap_test.S), with CAP_TRAP = 0 and 1.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
build_prog sw/cap_test.S cap_test; build_prog sw/fault_test.S fault_test
for t in 0 1; do
  echo "== CAP_TRAP=$t =="
  build_prog sw/trap_test.S trap_test$t -DCAP_TRAP=$t
  build_sim smoke$t tb_mist_s $t rtl/mist_s_soc.sv tb/tb_mist_s.sv
  sim_expect_pass '^\[TB\] PASS$' sim/smoke$t/run +IMEM=programs/build/cap_test.hex
  sim_expect_pass '^\[TB\] PASS$' sim/smoke$t/run +IMEM=programs/build/trap_test$t.hex
  sim/smoke$t/run +IMEM=programs/build/fault_test.hex +FAULTS | grep '^\[FAULT\]' > sim/fault_test$t.txt || true
  if diff sw/fault_test.expected sim/fault_test$t.txt; then echo "FAULTS: PASS"; else echo "FAULTS: FAIL"; exit 1; fi
done
