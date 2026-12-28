// fault_test.S - every kind of fault, in the order of sw/fault_test.expected
#include "skip_trap.inc"
    .option norvc
    .section .text.init, "ax"
    .globl _start
_start:
    SKIP_TRAPS
    li   s1, 0x80000100
    li   t1, 8
    .insn r 0x0B, 0, 0, x0, s1, t1        // CSETBOUNDS: 8 bytes at s1
    lw   a0, 5(s1)                        // capability, load
    sw   a0, -4(s1)                       // capability, store
    addi a1, s1, 8
    amoadd.w a0, a0, (a1)                 // capability, atomic
    .insn r 0x0B, 7, 1, a0, s1, x0        // CLDCAP through an integer
    .insn r 0x0B, 7, 0, a2, a1, x0        // CMKPTR outside the bounds
    lw   a0, 0(s1)                        // no fault
    addi a1, s1, 2
    lr.w a0, (a1)                         // misaligned
    amoswap.w a0, a0, (a1)
    csrr a0, satp                         // not implemented
    .word 0xffffffff
    .half 0x0000, 0x0001                  // illegal compressed instruction, then c.nop
    ecall
    ebreak
    li   t0, 0
    li   t1, -1
    .insn r 0x0B, 0, 0, x0, t0, t1
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b
