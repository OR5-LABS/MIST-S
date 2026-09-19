# tests/verdict.sh — shared PASS/FAIL gate for the Paasha test scripts.
#
# Icarus testbenches almost always end with $finish, so vvp exits 0 whether the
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
# broad (FAIL, TIMEOUT, MISMATCH, ERROR, FATAL, an Icarus $stop or runtime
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

# build_sim <output-binary> <iverilog-args...>
# Builds with Icarus, filtering its "sorry"/"warning" chatter but FAILING the
# script if iverilog itself returns non-zero (the old `| grep ... || true`
# pipelines threw that status away).
build_sim() {
  local out="$1"; shift
  local log="${out}.buildlog"
  mkdir -p "$(dirname "$out")"
  if ! "${IVERILOG:-iverilog}" "$@" -o "$out" > "$log" 2>&1; then
    grep -viE "sorry|warning" "$log" || true
    echo "VERDICT: iverilog failed to build $out (see $log)"
    return 1
  fi
  grep -viE "sorry|warning" "$log" || true
  return 0
}
