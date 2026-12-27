#!/usr/bin/env bash
# cap_bounds.sh <work dir> [repo dir] [cover] : unbounded proof (k-induction) of cap_bounds.sv. "cover" instead
# shows that the interesting cases can really happen. OLD=1: without the supporting facts, for RTL that does not
# have these signals. The multiply/divide unit is replaced by one that answers anything at any time: no property
# depends on it. Needs yosys with the slang frontend, yosys-smtbmc and an SMT solver (SOLVER, default boolector).
set -uo pipefail
W=$1; H=$(cd "$(dirname "$0")" && pwd); R=${2:-$H/../..}; M=${3:-prove}; K=${K:-2}; T=${T:-6}; S=${SOLVER:-boolector}; rm -rf "$W"; mkdir -p "$W"
G=$R/shared/three_sipp_esr/rtl; cp "$G"/three_sipp_esr_{pkg,alu,regfile,immgen,rvc}.sv "$R/rtl/mist_s_core.sv" "$W/"
cat > "$W/muldiv.sv" <<'X'
module three_sipp_esr_muldiv import three_sipp_esr_pkg::*; (input logic clk, rst, start, input md_op_e op, input logic [31:0] a, b, output logic busy, done, output logic [31:0] result);
  wire [33:0] any_value; assign {busy, done, result} = any_value;
endmodule
X
python3 - "$W/mist_s_core.sv" "$H/cap_bounds.sv" <<'PY'
import sys
s = open(sys.argv[1]).read(); i = s.rindex("endmodule"); open(sys.argv[1], "w").write(s[:i] + open(sys.argv[2]).read() + s[i:])
PY
D="-D RISCV_DEBUG"; [ $M = cover ] && D="$D -D FV_COVER"; [ -n "${OLD:-}" ] && D="$D -D FV_OLD"
yosys -q -l $W/yosys.log -p "read_slang --single-unit --allow-use-before-declare --top mist_s_core $D -I $W $W/three_sipp_esr_pkg.sv $W/three_sipp_esr_alu.sv $W/three_sipp_esr_regfile.sv $W/three_sipp_esr_immgen.sv $W/three_sipp_esr_rvc.sv $W/muldiv.sv $W/mist_s_core.sv; prep -flatten -top mist_s_core; setundef -undriven -anyseq; chformal -lower; memory_map -formal; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires $W/m.smt2" > /dev/null 2>&1 || { echo "ELABORATION FAILED"; grep -m5 -i error $W/yosys.log; exit 1; }
if [ $M = cover ]; then yosys-smtbmc --noprogress -s $S -c -t 30 $W/m.smt2 > $W/cover.txt 2>&1; grep -E 'Reached|Unreached|Status' $W/cover.txt; exit; fi
yosys-smtbmc --noprogress -s $S -t $T --dump-vcd $W/base.vcd $W/m.smt2 > $W/base.txt 2>&1; b=$(grep -oE 'Status: \w+' $W/base.txt | tail -1)
yosys-smtbmc --noprogress -s $S -i -t $K --dump-vcd $W/ind.vcd $W/m.smt2 > $W/ind.txt 2>&1; i=$(grep -oE 'Status: \w+' $W/ind.txt | tail -1)
grep -h 'Assert failed' $W/base.txt $W/ind.txt | head -4
[ "$b $i" = "Status: PASSED Status: PASSED" ] && { echo "Capability bounds: PROVED (k=$K)"; exit 0; }; echo "Capability bounds: NOT PROVED (base ${b#Status: }, induction ${i#Status: }, k=$K)"; exit 1
