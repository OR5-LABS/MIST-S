// trap_test.S - exceptions of MIST-S: cause, value and address of each, and what a refused access leaves unchanged.
// Assembled twice: CAP_TRAP=0, refused accesses do not trap; CAP_TRAP=1, they trap with cause 24.
// tohost = 1 when all checks pass, else bit n+1 is set for each check n that failed.
    .option norvc
    .equ BUF, 0x80000100
.macro FAILS n                    // if the branch before did not skip it
    li   t5, 1 << (\n + 1)
    or   s11, s11, t5
.endm
.macro EXPECT n, cause, value, code      // the instruction traps with this cause and mtval; cause 0: no trap
    li   s8, 0
    li   s9, 0
    la   s7, 78f
    li   s10, 0
78: \code
    li   t5, \cause
    bne  s8, t5, 76f
    beqz t5, 77f
    li   t5, \value
    bne  s9, t5, 76f
    beq  s10, s7, 77f
76: FAILS \n
77:
.endm
.macro REFUSED n, value, code
.if CAP_TRAP
    EXPECT \n, 24, \value, "\code"
.else
    EXPECT \n, 0, 0, "\code"
.endif
.endm
.macro BOUNDS base, len
    li   t0, \base
    li   t1, \len
    .insn r 0x0B, 0, 0, x0, t0, t1
.endm
    .section .text.init, "ax"
    .globl _start
_start:
    la   t0, handler
    csrw mtvec, t0
    li   s11, 0
    li   s1, BUF
    li   s2, 0x12345678
    sw   s2, 0(s1)
    sw   s2, 4(s1)
    li   s3, 0x99999999

    // 0: refused loads and stores, aligned and misaligned; mtval is the address of the first byte
    BOUNDS BUF, 8
    REFUSED 0, BUF + 8, "lw a0, 8(s1)"
    REFUSED 0, BUF + 5, "lw a0, 5(s1)"
    REFUSED 0, BUF - 1, "lh a0, -1(s1)"
    REFUSED 0, BUF + 8, "lbu a0, 8(s1)"
    REFUSED 0, BUF + 7, "sw s3, 7(s1)"
    REFUSED 0, BUF - 3, "sw s3, -3(s1)"
    REFUSED 0, BUF + 8, "sb s3, 8(s1)"
    EXPECT  0, 0, 0, "lw a0, 1(s1)"
    // 1: refused atomics
    addi a1, s1, 8
    REFUSED 1, BUF + 8, "lr.w a0, (a1)"
    REFUSED 1, BUF + 8, "sc.w a0, s3, (a1)"
    REFUSED 1, BUF + 8, "amoadd.w a0, s3, (a1)"
    // 2: pointers: not marked, outside, not aligned; CMKPTR outside
    REFUSED 2, BUF, ".insn r 0x0B, 7, 1, a0, s1, x0"
    REFUSED 2, BUF, ".insn r 0x0B, 7, 2, x0, s1, s3"
    REFUSED 2, BUF + 8, ".insn r 0x0B, 7, 0, a2, a1, x0"
    addi a3, s1, 2
    .insn r 0x0B, 7, 0, a2, a3, x0
    REFUSED 2, BUF + 2, ".insn r 0x0B, 7, 1, a0, a2, x0"
    .insn r 0x0B, 7, 0, a2, s1, x0
    EXPECT  2, 0, 0, ".insn r 0x0B, 7, 1, a0, a2, x0"
    // 3: nothing was written
    lw   a0, 0(s1)
    bne  a0, s2, 1f
    lw   a0, 4(s1)
    beq  a0, s2, 2f
1:  FAILS 3
2:
    // 4: illegal instructions, misaligned atomics, ECALL, EBREAK trap in both cases, also with the valid bit clear
    .insn r 0x0B, 5, 0, x0, x0, x0
    EXPECT 4, 2, 0xffffffff, ".word 0xffffffff"
    EXPECT 4, 2, 0x18002573, "csrr a0, satp"
    EXPECT 4, 2, 0x0200050B, ".insn r 0x0B, 0, 1, a0, x0, x0"       // CSETBOUNDS with another funct7
    EXPECT 4, 2, 0x0800750B, ".insn r 0x0B, 7, 4, a0, x0, x0"
    EXPECT 4, 2, 0x00802573, "csrr a0, 0x008"                       // vector state does not exist
    EXPECT 4, 4, BUF + 2, "lr.w a0, (a3)"
    EXPECT 4, 6, BUF + 2, "sc.w a0, s3, (a3)"
    EXPECT 4, 6, BUF + 2, "amoor.w a0, s3, (a3)"
    EXPECT 4, 11, 0, "ecall"
    REFUSED 4, BUF, "lw a0, 0(s1)"
    .insn r 0x0B, 6, 0, x0, x0, x0
    // 5: an illegal code of the capability opcode did not change the bounds
    .insn r 0x0B, 1, 0, a0, x0, x0
    bne  a0, s1, 1f
    .insn r 0x0B, 2, 0, a0, x0, x0
    li   a1, 8
    beq  a0, a1, 2f
1:  FAILS 5
2:
    // 6: a refused store does not touch a reservation, but a trap clears it
    lr.w a0, (s1)
    sw   s3, 8(s1)
    sc.w a0, s3, (s1)
    li   a1, CAP_TRAP
    beq  a0, a1, 1f
    FAILS 6
1:  lr.w a0, (s1)                          // the same for a refused SC
    addi a2, s1, 8
    sc.w a0, s3, (a2)
    sc.w a0, s2, (s1)
    li   a1, CAP_TRAP
    beq  a0, a1, 1f
    FAILS 6
1:  sc.w a0, s2, (s1)                      // no reservation now; a refused LR makes none
    lr.w a0, (a2)
    BOUNDS BUF, 12
    sc.w a0, s2, (a2)
    li   a1, 1
    beq  a0, a1, 1f
    FAILS 6
1:  BOUNDS BUF, 8
    // 7: a refused access does not count as an executed instruction
    csrr a0, minstret
    lw   a2, 8(s1)
    csrr a1, minstret
    sub  a1, a1, a0
    li   a0, 1 + 6 * CAP_TRAP              // the csrr, and the handler
    beq  a0, a1, 1f
    FAILS 7
1:
    // 8: the address of an EBREAK
    li   s8, 0
9:  ebreak
    la   a0, 9b
    li   a1, 3
    bne  s8, a1, 1f
    beq  s9, a0, 2f
1:  FAILS 8
2:
    // 9: a handler can open the bounds with one saved register, and close them again
    BOUNDS BUF, 4
    csrw mscratch, t0
    .insn r 0x0B, 2, 0, t0, x0, x0         // length
    csrw mtval, t0
    li   t0, -1
    .insn r 0x0B, 0, 0, t0, x0, t0         // everything; t0 = old base
    csrw mepc, t0
    lw   a0, 4(s1)
    csrr t0, mtval
    csrw mcause, a1
    csrr a1, mepc
    .insn r 0x0B, 0, 0, x0, a1, t0
    .insn r 0x0B, 1, 0, a1, x0, x0
    .insn r 0x0B, 2, 0, a2, x0, x0
    addi a2, a2, -4
    bne  a0, s2, 1f
    bne  a1, s1, 1f
    beqz a2, 2f
1:  FAILS 9
2:
    BOUNDS 0, 0xffffffff
    li   t0, 0x20000000
    li   t1, 1
    beqz s11, 1f
    mv   t1, s11
1:  sw   t1, 0(t0)
2:  j    2b

    .balign 4
handler:                                   // s8 cause, s9 value, s10 address; go on behind the instruction
    csrr s8, mcause
    csrr s9, mtval
    csrr s10, mepc
    addi t6, s10, 4
    csrw mepc, t6
    mret
