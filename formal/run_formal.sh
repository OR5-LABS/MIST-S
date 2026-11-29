#!/usr/bin/env bash
# formal/run_formal.sh — Run SymbiYosys BMC / Verilator formal elaboration check
set -euo pipefail
cd "$(dirname "$0")/.."

if command -v sby &>/dev/null; then
  echo "Running SymbiYosys bounded model check..."
  sby -f formal/mist_s.sby
else
  echo "sby not on PATH; running Verilator --lint-only formal SVA elaboration check..."
  verilator --lint-only -Wall -DFORMAL -DRISCV_FORMAL \
    -Wno-WIDTHEXPAND -Wno-WIDTHTRUNC -Wno-UNUSEDSIGNAL -Wno-UNUSEDPARAM -Wno-PINMISSING -Wno-TIMESCALEMOD -Wno-UNDRIVEN \
    -Ishared/three_sipp_esr/rtl -Irtl \
    shared/three_sipp_esr/rtl/three_sipp_esr_pkg.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_alu.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_regfile.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_muldiv.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_immgen.sv \
    shared/three_sipp_esr/rtl/three_sipp_esr_rvc.sv \
    rtl/mist_s_core.sv formal/mist_s_formal.sv --top-module mist_s_formal
  echo "FORMAL ELABORATION: PASS (install sby + z3 to execute full BMC depth=25)"
fi
