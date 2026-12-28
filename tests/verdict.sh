# tests/verdict.sh — shared PASS/FAIL gate for the MIST-S test scripts.
#
# Testbenches almost always end with $finish, so the simulator exits 0 whether the
# run passed, failed, timed out or never reached a verdict at all. Every test
# script therefore routes its simulator runs through the helpers below, which
# turn the testbench's printed verdict into the script's exit code.
#
# This file lives in tests/ rather than the repository root on purpose:
# run_tests.sh globs the root's *.sh as the list of test scripts, and this is a
# library, not a test.
#
#   sim_expect_pass <pass-regex> <cmd...>
#       Echo the run's output; succeed only if the command exited 0, printed a
#       line matching <pass-regex>, and printed no failure line.
#
#   sim_expect_fail <fail-regex> <cmd...>
#       For a DELIBERATE negative control: echo the output and succeed only if
#       the run printed a line matching <fail-regex>, i.e. the control really
#       did fail the way it is designed to. A control that silently "passes" is
#       a broken check and is reported as an error.
#
# Any line matching VERDICT_BAD_RE counts as a failure line. It is intentionally
# broad (FAIL, TIMEOUT, MISMATCH, ERROR, FATAL, $stop or a runtime
# error) so a testbench that reports trouble in a new way still fails the build.
# It is case-sensitive so ordinary prose such as "errors=0" does not match.

VERDICT_BAD_RE='FAIL|TIMEOUT|MISMATCH|ERROR|FATAL|Assertion|\$stop'

# _sim_run <outvar> <cmd...> -> sets <outvar> to the output, returns the rc
_sim_run() {
  local __var="$1"; shift
  local __out __rc
  __out=$("$@" 2>&1); __rc=$?
  printf '%s\n' "$__out"
  printf -v "$__var" '%s' "$__out"
  return $__rc
}

sim_expect_pass() {
  local want="$1"; shift
  local out rc
  _sim_run out "$@"; rc=$?
  if [ "$rc" -ne 0 ]; then
    echo "VERDICT: simulator exited $rc (expected 0) for: $*"
    return 1
  fi
  if printf '%s\n' "$out" | grep -qE "$VERDICT_BAD_RE"; then
    echo "VERDICT: testbench reported a failure line for: $*"
    return 1
  fi
  if ! printf '%s\n' "$out" | grep -qE "$want"; then
    echo "VERDICT: no '$want' verdict in the output of: $*"
    return 1
  fi
  return 0
}

sim_expect_fail() {
  local want="$1"; shift
  local out
  _sim_run out "$@" || true
  if ! printf '%s\n' "$out" | grep -qE "$want"; then
    echo "VERDICT: negative control did NOT report '$want' — the check it is"
    echo "VERDICT: meant to prove is vacuous. Command: $*"
    return 1
  fi
  echo "VERDICT: negative control behaved as designed (matched '$want')"
  return 0
}

# build_sim <name> <top module> <CAP_TRAP> <verilator options and files after the RTL of the core...>
# Builds sim/<name>/run with Verilator; the script fails if the build fails.
build_sim() {
  local n="$1" top="$2" ct="$3"; shift 3
  mkdir -p sim
  ${VERILATOR:-verilator} --binary --timing -j 2 -fno-life -Wno-fatal -Wno-lint -I$K -GCAP_TRAP=$ct --top-module "$top" --Mdir "sim/$n" -o run $F "$@" > "sim/$n.log" 2>&1 \
    || { tail -20 "sim/$n.log"; echo "VERDICT: the build of $n failed"; return 1; }
}

# build_prog <source file> <name> [gcc options]: programs/build/<name>.hex, for the 32 KB program memory at 0
build_prog() {
  local src="$1" n="$2" p pre=""; shift 2
  for p in ${RISCV_TC:+"$RISCV_TC/riscv-none-elf-"} riscv-none-elf- riscv64-unknown-elf- riscv64-elf- riscv32-unknown-elf-; do command -v "${p}gcc" > /dev/null && { pre=$p; break; }; done
  [ -n "$pre" ] || { echo "ERROR: RISC-V GCC not found."; return 1; }
  mkdir -p programs/build
  "${pre}gcc" -march=rv32ima_zicsr -mabi=ilp32 -nostdlib -nostartfiles -Wl,--no-relax -Isw "$@" -T sw/link.ld "$src" -o "programs/build/$n.elf" &&
  "${pre}objcopy" -O binary -j .text "programs/build/$n.elf" "programs/build/$n.bin" &&
  python3 sw/bin2hex.py "programs/build/$n.bin" "programs/build/$n.hex" > /dev/null
}
. rtl/files.sh
