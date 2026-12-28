#!/usr/bin/env bash
# run.sh <spike source> <spike build> <work dir> <first seed> <seeds> <instructions per seed>
# MIST-S against Spike (linked as a library) and a model of the capability instructions, with random programs:
# CAP_TRAP = 0 and 1, without and with wait states. CONFIGS="00 11": only these pairs (CAP_TRAP, wait states).
set -uo pipefail
S=$(realpath "$1") B=$(realpath "$2") W=$(mkdir -p "$3" && realpath "$3") a=$4 n=$5 N=$6; H=$(cd "$(dirname "$0")" && pwd); R=$(realpath "$H/../.."); export OBJCACHE=
K=$R/shared/mist_es/rtl; F=$K/mist_es_pkg.sv; for m in alu branch csr decode immgen muldiv pmp regfile regfile_ecc rvc core; do F="$F $K/mist_es_$m.sv"; done
for c in ${CONFIGS:-00 01 10 11}; do t=${c:0:1} w=${c:1:1}; bash "$H/build.sh" "$S" "$B" "$W/c$c" "$H" "-fno-life -GCAP_TRAP=$t -GSTALL=$w -I$K $F $R/rtl/mist_s_cap.sv $R/rtl/mist_s_core.sv" "-DSECURE=0 -DCAP_TRAP=$t" && { echo "== CAP_TRAP=$t wait states=$w"; "$W/c$c/sim" $a $n $N; }; done
