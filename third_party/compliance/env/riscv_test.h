// ============================================================================
// riscv_test.h — bare-metal "p" (physical, machine-mode) environment for the
// OFFICIAL riscv-tests ISA suite, ADAPTED TO THE MIST-S SoC.
//
// This file is OR5 Labs' own adaptation layer; the test bodies it serves are
// the upstream riscv-tests sources vendored under ../riscv-tests/ (see
// ../riscv-tests/LICENSE).
//
// MIST-S SoC memory map (rtl/mist_s_soc.sv):
//   IMEM   @0x0000_0000, 32 KiB, instruction fetch + read-only data reads
//   tohost @0x2000_0000, write-only mailbox watched by the testbench
//   DRAM   @0x8000_0000, 32 KiB, read/write data
// The core fetches only from IMEM and the data side cannot WRITE to IMEM, so
// link.ld puts .text in IMEM and every writable section in DRAM; run_isa.sh
// loads the two images into dut.imem / dut.dram separately.
//
// Verdict convention (matches the family testbenches):
//   tohost == 1                 -> PASS
//   tohost == (TESTNUM << 1)|1  -> the numbered test case failed
//   tohost == 0x1337            -> an unexpected trap reached _mist_s_trap
//
// Entry point is _start at IMEM address 0 because mist_s_core resets pc to 0.
//
// NOTE ON TRAPS: mist_s_core implements no Zicsr CSR file and no mtvec, so the
// trap vector below cannot be installed; it exists only so a trapping build of
// the core would land somewhere deliberate. Suites that need architectural
// trap delivery (rv32mi) are reported as SKIP by run_isa.sh with that reason.
// ============================================================================
#ifndef _ENV_MIST_S_TEST_H
#define _ENV_MIST_S_TEST_H

#define TESTNUM gp

#define MIST_S_TOHOST 0x20000000
#define PAASHA_TOHOST MIST_S_TOHOST

// ISA selectors appear as bare leading tokens in the upstream test bodies.
// MIST-S always executes in machine mode, which can run the U/M test code, so
// they are all no-ops here.
#define RVTEST_RV32U
#define RVTEST_RV64U
#define RVTEST_RV32M
#define RVTEST_RV64M
#define RVTEST_RV32S
#define RVTEST_RV64S
#define RVTEST_RV32UF
#define RVTEST_RV64UF

#define RVTEST_CODE_BEGIN           \
        .section .text.init, "ax";  \
        .align 6;                   \
        .globl _start;              \
_start:                             \
        j    _mist_s_test;          \
        .align 2;                   \
_mist_s_trap:                       \
        li   t1, MIST_S_TOHOST;     \
        li   t2, 0x1337;            \
        sw   t2, 0(t1);             \
1:      j    1b;                    \
        .align 2;                   \
_mist_s_test:

#define RVTEST_CODE_END

#define RVTEST_PASS                 \
        li   t1, MIST_S_TOHOST;     \
        li   t2, 1;                 \
        sw   t2, 0(t1);             \
1:      j    1b;

#define RVTEST_FAIL                 \
        li   t1, MIST_S_TOHOST;     \
        slli t2, TESTNUM, 1;        \
        ori  t2, t2, 1;             \
        sw   t2, 0(t1);             \
1:      j    1b;

#define RVTEST_DATA_BEGIN .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END   .align 4; .global end_signature;   end_signature:

#endif
