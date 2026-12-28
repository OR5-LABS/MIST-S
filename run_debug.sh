#!/usr/bin/env bash
# run_debug.sh — halt, register and CSR access, resume, EBREAK into debug mode, marks of registers that the
# debugger writes; then the same with one write left out, which the test must notice.
set -euo pipefail
cd "$(dirname "$0")"
. tests/verdict.sh
build_sim debug tb_mist_s_debug 1 tb/tb_mist_s_debug.sv
sim_expect_pass '^DEBUG: PASS$' sim/debug/run
sim_expect_fail '^DEBUG: FAIL' sim/debug/run +NEG=1
