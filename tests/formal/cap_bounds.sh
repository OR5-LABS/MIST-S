#!/usr/bin/env bash
# cap_bounds.sh <work dir> [repo dir] [cover] : unbounded proof (k-induction) of cap_bounds.sv, for CAP_TRAP=0 and 1. "cover"
# instead shows that the interesting cases can really happen. T01=<0|1>: only this value. The multiply/divide unit and the
# register file are replaced by ones that answer anything at any time: no property depends on them. Needs yosys with the slang
# frontend, yosys-smtbmc and an SMT solver (SOLVER, default boolector).
set -uo pipefail
W0=$1; H=$(cd "$(dirname "$0")" && pwd); R=$(cd "${2:-$H/../..}" && pwd); M=${3:-prove}; K=${K:-3}; T=${T:-8}; S=${SOLVER:-boolector}; mkdir -p "$W0"; W0=$(cd "$W0" && pwd); st=0
for c in ${T01:-0 1}; do
W=$W0/$c; rm -rf "$W"; mkdir -p "$W"; G=$R/shared/mist_es/rtl
for m in pkg alu branch csr decode immgen rvc core; do cp "$G/mist_es_$m.sv" "$W/"; done; cp "$R"/rtl/mist_s_{cap,core}.sv "$W/"
cat > "$W/any.sv" <<'X'
module mist_es_muldiv import mist_es_pkg::*; (input logic clk, rst, start, input md_op_e op, input logic [31:0] a, b, output logic busy, done, output logic [31:0] result);
  wire [33:0] any_value; assign {busy, done, result} = any_value;
endmodule
module mist_es_regfile import mist_es_pkg::*; #(parameter bit WRITE_FIRST = 1) (input logic clk, input logic [4:0] ra1, ra2, output logic [31:0] rd1, rd2, input logic we, input logic [4:0] wa, input logic [31:0] wd);
  wire [63:0] any_value; assign {rd1, rd2} = any_value;
endmodule
X
python3 - "$W/mist_s_core.sv" "$H/cap_bounds.sv" <<'PY'
import sys
s = open(sys.argv[1]).read(); i = s.rindex("endmodule"); open(sys.argv[1], "w").write(s[:i] + open(sys.argv[2]).read() + s[i:])
PY
D=""; [ $M = cover ] && D="-D FV_COVER"; F=""; for m in pkg alu branch csr decode immgen rvc; do F="$F $W/mist_es_$m.sv"; done
yosys ${YOSYS_ARGS:-} -q -l $W/yosys.log -p "read_slang --single-unit --allow-use-before-declare --top mist_s_core -G CAP_TRAP=$c $D -I $W $F $W/any.sv $W/mist_es_core.sv $W/mist_s_cap.sv $W/mist_s_core.sv; prep -flatten -top mist_s_core; setundef -undriven -anyseq; chformal -lower; memory_map -formal; opt -full; async2sync; dffunmap; opt_clean; write_smt2 -wires $W/m.smt2" > /dev/null 2>&1 || { echo "ELABORATION FAILED"; grep -m5 -i error $W/yosys.log; exit 1; }
if [ $M = cover ]; then echo "CAP_TRAP=$c"; yosys-smtbmc --noprogress -s $S -c -t 30 $W/m.smt2 > $W/cover.txt 2>&1; grep -E 'Reached|Unreached|Status' $W/cover.txt; grep -q 'Status: PASSED' $W/cover.txt || st=1; continue; fi
yosys-smtbmc --noprogress -s $S -t $T --dump-vcd $W/base.vcd $W/m.smt2 > $W/base.txt 2>&1; b=$(grep -oE 'Status: \w+' $W/base.txt | tail -1)
yosys-smtbmc --noprogress -s $S -i -t $K --dump-vcd $W/ind.vcd $W/m.smt2 > $W/ind.txt 2>&1; i=$(grep -oE 'Status: \w+' $W/ind.txt | tail -1)
grep -h 'Assert failed' $W/base.txt $W/ind.txt | head -4
if [ "$b $i" = "Status: PASSED Status: PASSED" ]; then echo "Capability bounds, CAP_TRAP=$c: PROVED (k=$K)"; else echo "Capability bounds, CAP_TRAP=$c: NOT PROVED (base ${b#Status: }, induction ${i#Status: }, k=$K)"; st=1; fi
done; exit $st
