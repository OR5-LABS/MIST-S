#!/usr/bin/env bash
# run_isa.sh — build & run the OFFICIAL riscv-tests ISA suites on MIST-S.
#
# Suites: rv32ui rv32um rv32ua rv32uc rv32mi — i.e. the RV32IMAC base this core
# claims, plus the machine-mode suite so its unmet requirements are reported
# rather than quietly ignored.
#
# The upstream test sources are vendored unmodified under
# third_party/compliance/riscv-tests (see its LICENSE). They are built against
# the riscv-tests "p" (physical, machine-mode) environment adapted to the
# MIST-S SoC in third_party/compliance/env:
#   * entry point _start at IMEM address 0 (mist_s_core resets pc to 0)
#   * verdict written to the tohost mailbox at 0x2000_0000
#   * .text linked into IMEM @0x0, every writable section into DRAM
#     @0x8000_0000, because the SoC's data port cannot write IMEM
# and run on tb/tb_mist_s_isa.sv over rtl/mist_s_soc.sv.
#
# A test that cannot run on this core is reported as SKIP with its reason (see
# the SKIP table below) — never silently dropped.
#
# Usage: ./run_isa.sh [suite ...]        (default: all suites above)
# Prints per-test PASS/FAIL/SKIP, a total, and exits non-zero on any failure.
set -uo pipefail
cd "$(dirname "$0")"

IVL="${IVERILOG:-iverilog}"; VVP="${VVP:-vvp}"
TC="${RISCV_TC:-}"
GCC=""
OBJCOPY=""

if [[ -n "$TC" && -x "$TC/riscv-none-elf-gcc" ]]; then
  GCC="$TC/riscv-none-elf-gcc"
  OBJCOPY="$TC/riscv-none-elf-objcopy"
elif [[ -n "$TC" && -x "$TC/riscv64-unknown-elf-gcc" ]]; then
  GCC="$TC/riscv64-unknown-elf-gcc"
  OBJCOPY="$TC/riscv64-unknown-elf-objcopy"
elif command -v riscv-none-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv-none-elf-gcc)
  OBJCOPY=$(command -v riscv-none-elf-objcopy)
elif command -v riscv64-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv64-unknown-elf-objcopy)
elif command -v riscv64-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv64-elf-gcc)
  OBJCOPY=$(command -v riscv64-elf-objcopy)
elif command -v riscv32-unknown-elf-gcc &>/dev/null; then
  GCC=$(command -v riscv32-unknown-elf-gcc)
  OBJCOPY=$(command -v riscv32-unknown-elf-objcopy)
fi

if [[ -z "$GCC" ]]; then
  echo "ERROR: RISC-V GCC not found."
  exit 1
fi
PY="${PYTHON:-python3}"
G=shared/gandiva/rtl
CMP=third_party/compliance
ENVDIR=$CMP/env
SUITES="${*:-rv32ui rv32um rv32ua rv32uc rv32mi}"
OUT=build/isa
mkdir -p "$OUT" sim

# ---------------------------------------------------------------------------
# Tests that cannot run on this core / harness, with the reason. Reported as
# SKIP so the suite total always accounts for every vendored source file.
# ---------------------------------------------------------------------------
# Every rv32mi test needs at minimum a machine-mode CSR file and architectural
# trap delivery through mtvec. mist_s_core implements neither: it has no CSRs
# and executes every SYSTEM opcode (CSRR*/ECALL/EBREAK/MRET) as a no-op, and
# its only exception is the in-pipeline capability fault, which resumes at the
# next instruction instead of vectoring. The reasons below name that plus what
# else each test additionally requires.
skip_reason() {
  local zicsr="needs a machine-mode CSR file and mtvec trap delivery (mist_s_core has no CSRs; SYSTEM opcodes are no-ops)"
  case "$1" in
    rv32mi/breakpoint)       echo "$zicsr, plus debug triggers (tdata1/tdata2)" ;;
    rv32mi/csr)              echo "$zicsr, plus S-mode and U-mode (this core is machine-mode only)" ;;
    rv32mi/illegal)          echo "$zicsr, plus an illegal-instruction exception; mist_s_core executes unknown opcodes as no-ops" ;;
    rv32mi/shamt)            echo "$zicsr, plus an illegal-instruction exception for an RV32 shift with shamt[5] set; mist_s_core ignores that bit" ;;
    rv32mi/instret_overflow) echo "$zicsr, plus the minstret counter" ;;
    rv32mi/zicntr)           echo "$zicsr, plus the cycle/time/instret counters" ;;
    rv32mi/mcsr)             echo "$zicsr, plus the machine identity CSRs (misa/mvendorid/marchid/mimpid)" ;;
    rv32mi/pmpaddr)          echo "$zicsr, plus PMP (pmpcfg/pmpaddr are not implemented in mist_s_core)" ;;
    rv32mi/sbreak)           echo "$zicsr, plus an EBREAK exception" ;;
    rv32mi/scall)            echo "$zicsr, plus an ECALL exception" ;;
    rv32mi/ma_fetch)         echo "$zicsr, plus an instruction-address-misaligned exception" ;;
    rv32mi/ma_addr|rv32mi/lh-misaligned|rv32mi/lw-misaligned|rv32mi/sh-misaligned|rv32mi/sw-misaligned)
      echo "$zicsr, plus a load/store-address-misaligned exception; mist_s_core completes misaligned accesses in hardware instead (rv32ui/ma_data passes)" ;;
    rv32mi/*)                echo "$zicsr" ;;
    *) echo "" ;;
  esac
}

# ---------------------------------------------------------------------------
# Build the ISA testbench once.
# ---------------------------------------------------------------------------
echo "== Building tb_mist_s_isa =="
if ! "$IVL" -g2012 -I "$G" -I rtl -o sim/tb_mist_s_isa \
      "$G/gandiva_pkg.sv" "$G/gandiva_alu.sv" "$G/gandiva_regfile.sv" \
      "$G/gandiva_muldiv.sv" "$G/gandiva_immgen.sv" "$G/gandiva_rvc.sv" \
      rtl/mist_s_core.sv rtl/mist_s_soc.sv tb/tb_mist_s_isa.sv \
      > "$OUT/build.log" 2>&1; then
  grep -viE "sorry|warning" "$OUT/build.log" || true
  echo "iverilog failed to build tb_mist_s_isa (see $OUT/build.log)"; exit 1
fi
ln -sf tb_mist_s_isa sim/tb_paasha_isa 2>/dev/null || true

# ---------------------------------------------------------------------------
# build_one <suite> <test> <src> <elf-prefix> -> 0 on success
# Splits the linked ELF into the IMEM (.text) and DRAM (.data) images.
# ---------------------------------------------------------------------------
build_one() {
  local d="$1" t="$2" src="$3" pre="$4" march
  case "$d" in
    rv32uc) march=rv32imac_zicsr_zifencei ;;
    *)      march=rv32ima_zicsr_zifencei ;;
  esac
  if ! "$GCC" -march=$march -mabi=ilp32 -nostdlib -nostartfiles -static -fno-pic \
        -fvisibility=hidden -Wl,--no-relax \
        -I "$ENVDIR" -I "$CMP/riscv-tests/isa/macros/scalar" \
        -T "$ENVDIR/link.ld" "$src" -o "$pre.elf" 2> "$pre.cc.log"; then
    return 1
  fi
  "$OBJCOPY" -O binary -j .text "$pre.elf" "$pre.text.bin" 2>> "$pre.cc.log" || return 1
  "$PY" shared/sw/bin2hex.py "$pre.text.bin" "$pre.text.hex" > /dev/null || return 1
  # .data is optional: a test with no initialized data produces an empty image.
  "$OBJCOPY" -O binary -j .data "$pre.elf" "$pre.data.bin" 2>> "$pre.cc.log" || true
  if [ -s "$pre.data.bin" ]; then
    "$PY" shared/sw/bin2hex.py "$pre.data.bin" "$pre.data.hex" > /dev/null || return 1
  else
    rm -f "$pre.data.hex"
  fi
  return 0
}

# run_one <elf-prefix> <logfile> -> 0 if the testbench printed [ISA] PASS
run_one() {
  local pre="$1" log="$2" args
  args="+IMEM=$pre.text.hex"
  [ -f "$pre.data.hex" ] && args="$args +DRAM=$pre.data.hex"
  # shellcheck disable=SC2086
  "$VVP" sim/tb_mist_s_isa $args > "$log" 2>&1
  grep -q '^\[ISA\] PASS$' "$log" && ! grep -qE '^\[ISA\] (FAIL|TIMEOUT)' "$log"
}

pass=0; fail=0; skip=0; failed=""
for d in $SUITES; do
  srcdir="$CMP/riscv-tests/isa/$d"
  if [ ! -d "$srcdir" ]; then
    echo "  $d: no vendored sources"; fail=$((fail+1)); failed="$failed $d(missing)"; continue
  fi
  echo "== $d =="
  for src in "$srcdir"/*.S; do
    [ -f "$src" ] || continue
    t=$(basename "$src" .S)
    reason=$(skip_reason "$d/$t")
    if [ -n "$reason" ]; then
      printf "  %-22s SKIP (%s)\n" "$d/$t" "$reason"; skip=$((skip+1)); continue
    fi
    pre="$OUT/$d-$t"
    if ! build_one "$d" "$t" "$src" "$pre"; then
      printf "  %-22s FAIL [build error, see %s]\n" "$d/$t" "$pre.cc.log"
      fail=$((fail+1)); failed="$failed $d/$t"; continue
    fi
    if run_one "$pre" "$pre.sim.log"; then
      printf "  %-22s PASS\n" "$d/$t"; pass=$((pass+1))
    else
      why=$(grep -oE '\[ISA\] (FAIL|TIMEOUT).*' "$pre.sim.log" | head -1)
      printf "  %-22s FAIL [%s]\n" "$d/$t" "${why:-no verdict; see $pre.sim.log}"
      fail=$((fail+1)); failed="$failed $d/$t"
    fi
  done
done

echo "==== ISA: $pass passed, $fail failed, $skip skipped of $((pass+fail+skip)) ===="

# ---------------------------------------------------------------------------
# Negative control — proves the harness really executes the test bodies rather
# than falling through to RVTEST_PASS. rv32ui/add test 2 expects 0+0==0; we
# corrupt the expected value to 1 in a copy and require the core to report test
# case 2 failing (tohost = (2<<1)|1 = 5).
# ---------------------------------------------------------------------------
neg_ok=0
negsrc="$OUT/neg_add.S"
sed 's/TEST_RR_OP( 2,  add, 0x00000000, 0x00000000, 0x00000000 )/TEST_RR_OP( 2,  add, 0x00000001, 0x00000000, 0x00000000 )/' \
  "$CMP/riscv-tests/isa/rv64ui/add.S" > "$OUT/neg_add_body.S"
if cmp -s "$OUT/neg_add_body.S" "$CMP/riscv-tests/isa/rv64ui/add.S"; then
  echo "negative control BROKEN: could not corrupt rv64ui/add test 2"
  failed="$failed negative-control"
else
  printf '#include "riscv_test.h"\n#undef RVTEST_RV64U\n#define RVTEST_RV64U RVTEST_RV32U\n#include "neg_add_body.S"\n' > "$negsrc"
  if build_one rv32ui neg_add "$negsrc" "$OUT/neg_add" && [ -f "$OUT/neg_add.text.hex" ]; then
    run_one "$OUT/neg_add" "$OUT/neg_add.sim.log" || true
    grep -q '^\[ISA\] FAIL (test case 2, tohost=0x00000005)$' "$OUT/neg_add.sim.log" && neg_ok=1
  fi
  if [ "$neg_ok" = 1 ]; then
    echo "negative control (corrupted rv32ui/add test 2): correctly reported tohost=5"
  else
    echo "negative control UNEXPECTED: corrupted rv32ui/add was not reported as test 2 failing"
    failed="$failed negative-control"
  fi
fi

if [ -n "$failed" ]; then echo "FAILED:$failed"; exit 1; fi
[ "$pass" -gt 0 ] || { echo "no tests ran"; exit 1; }
exit 0
