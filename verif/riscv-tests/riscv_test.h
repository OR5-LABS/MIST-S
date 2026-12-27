// Environment of riscv-tests for a core without CSRs and traps: a test ends with a store to tohost.
#ifndef _ENV_PHYSICAL_SINGLE_CORE_H
#define _ENV_PHYSICAL_SINGLE_CORE_H
#define TESTNUM gp
#define RVTEST_RV32U .macro init; .endm
#define RVTEST_RV64U .macro init; .endm
#define RVTEST_CODE_BEGIN .section .text.init; .globl _start; _start: li TESTNUM, 0; init
#define RVTEST_CODE_END
#define RVTEST_PASS fence; li t1, 1; la t0, tohost; sw t1, 0(t0); 1: j 1b;
#define RVTEST_FAIL fence; slli t1, TESTNUM, 1; ori t1, t1, 1; la t0, tohost; sw t1, 0(t0); 1: j 1b;
#define EXTRA_DATA
#define RVTEST_DATA_BEGIN EXTRA_DATA .pushsection .tohost, "aw", @progbits; .align 6; .global tohost; tohost: .dword 0; .popsection; .align 4; .global begin_signature; begin_signature:
#define RVTEST_DATA_END .align 4; .global end_signature; end_signature:
#endif
