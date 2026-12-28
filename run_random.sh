#!/usr/bin/env bash
# run_random.sh — random programs on the core and on an independent model in C++ (verif/lockstep), with CAP_TRAP = 0 and 1,
# with and without wait states. SEEDS=<n>: programs of 20,000 instructions for each of the four runs (default 10).
set -uo pipefail
cd "$(dirname "$0")"
one() { bash verif/lockstep/run.sh sim/random$1$2 1 ${SEEDS:-10} 20000 $1 $2 > sim/random$1$2.txt 2>&1; }
mkdir -p sim; st=0
one 0 0 & one 1 0 & wait; one 0 1 & one 1 1 & wait
for r in 00 10 01 11; do
  cat sim/random$r.txt; if grep -q '^OK ' sim/random$r.txt; then echo "RANDOM $r: PASS"; else echo "RANDOM $r: FAIL"; st=1; fi
done
exit $st
