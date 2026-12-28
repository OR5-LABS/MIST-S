// cap_test.S - the capability rules of MIST-S: bounds, register tags, atomics.
// An instruction that is refused changes nothing. The program goes on behind it, directly (CAP_TRAP=0) or
// through the trap handler, so every check looks at the destination register and at the memory. tohost = 1 when all checks pass, else bit n+1 is
// set for each check n that failed.
#include "skip_trap.inc"
    .option norvc
    .equ BUF, 0x80000100
    .equ OLD, 0x5A5A5A5A
.macro CHECK n, reg, val
    li   t5, \val
    beq  \reg, t5, 77f
    li   t5, 1 << (\n + 1)
    or   s11, s11, t5
77:
.endm
.macro CSETBOUNDS rd, base, len
    .insn r 0x0B, 0, 0, \rd, \base, \len
.endm
.macro CGETBASE rd
    .insn r 0x0B, 1, 0, \rd, x0, x0
.endm
.macro CGETLEN rd
    .insn r 0x0B, 2, 0, \rd, x0, x0
.endm
.macro CGETTAG rd
    .insn r 0x0B, 3, 0, \rd, x0, x0
.endm
.macro CCHECK rd, addr
    .insn r 0x0B, 4, 0, \rd, \addr, x0
.endm
.macro CCLEARTAG
    .insn r 0x0B, 5, 0, x0, x0, x0
.endm
.macro CMKPTR rd, addr
    .insn r 0x0B, 7, 0, \rd, \addr, x0
.endm
.macro CLDCAP rd, ptr
    .insn r 0x0B, 7, 1, \rd, \ptr, x0
.endm
.macro CSTCAP ptr, val
    .insn r 0x0B, 7, 2, x0, \ptr, \val
.endm
.macro CGETREGTAG rd, r
    .insn r 0x0B, 7, 3, \rd, \r, x0
.endm
.macro BOUNDS base, len          // new bounds; the program's own data is not touched while they are narrow
    li   t0, \base
    li   t1, \len
    CSETBOUNDS x0, t0, t1
.endm
.macro ALL                       // bounds as after reset
    li   t0, 0
    li   t1, -1
    CSETBOUNDS x0, t0, t1
.endm
.macro FILL                      // BUF-16 .. BUF+31: 0x11111111, 0x22222222, ...
    ALL
    li   t0, BUF - 16
    li   t1, 0x11111111
    li   t2, 0x11111111
    li   t3, 12
76: sw   t1, 0(t0)
    add  t1, t1, t2
    addi t0, t0, 4
    addi t3, t3, -1
    bnez t3, 76b
.endm
.macro DENIED_LOAD n, code       // the load must leave a0 alone
    li   a0, OLD
    \code
    CHECK \n, a0, OLD
.endm
    .section .text.init, "ax"
    .globl _start
_start:
    SKIP_TRAPS
    li   s11, 0
    li   s1, BUF
    li   s2, 0x99999999
    FILL

    // 0: inside the bounds everything works: BUF .. BUF+7
    BOUNDS BUF, 8
    lw   a0, 0(s1)
    CHECK 0, a0, 0x55555555
    lw   a0, 4(s1)
    CHECK 0, a0, 0x66666666
    lhu  a0, 6(s1)
    CHECK 0, a0, 0x6666
    lbu  a0, 7(s1)
    CHECK 0, a0, 0x66
    lw   a0, 2(s1)
    CHECK 0, a0, 0x66665555

    // 1: loads that end after the last byte
    DENIED_LOAD 1, "lw a0, 8(s1)"
    DENIED_LOAD 1, "lw a0, 7(s1)"
    DENIED_LOAD 1, "lw a0, 6(s1)"
    DENIED_LOAD 1, "lw a0, 5(s1)"
    DENIED_LOAD 1, "lh a0, 8(s1)"
    DENIED_LOAD 1, "lh a0, 7(s1)"
    DENIED_LOAD 1, "lb a0, 8(s1)"
    // 2: loads that start before the first byte
    DENIED_LOAD 2, "lw a0, -4(s1)"
    DENIED_LOAD 2, "lw a0, -1(s1)"
    DENIED_LOAD 2, "lh a0, -1(s1)"
    DENIED_LOAD 2, "lb a0, -1(s1)"
    // 3: the same for stores; nothing is written, also not the part inside
    sw   s2, 8(s1)
    sw   s2, 7(s1)
    sw   s2, 5(s1)
    sh   s2, 7(s1)
    sb   s2, 8(s1)
    sw   s2, -4(s1)
    sw   s2, -1(s1)
    sh   s2, -1(s1)
    ALL
    lw   a0, -4(s1)
    CHECK 3, a0, 0x44444444
    lw   a0, 0(s1)
    CHECK 3, a0, 0x55555555
    lw   a0, 4(s1)
    CHECK 3, a0, 0x66666666
    lw   a0, 8(s1)
    CHECK 3, a0, 0x77777777

    // 4: length 0 and length 3 allow no word access
    BOUNDS BUF, 0
    DENIED_LOAD 4, "lw a0, 0(s1)"
    DENIED_LOAD 4, "lb a0, 0(s1)"
    sw   s2, 0(s1)
    BOUNDS BUF, 3
    DENIED_LOAD 4, "lw a0, 0(s1)"
    sw   s2, 0(s1)
    BOUNDS 0, 0                   // also at the start of the address space
    DENIED_LOAD 4, "lb a0, 0(x0)"
    DENIED_LOAD 4, "lw a0, 0(x0)"
    BOUNDS 0, 2
    DENIED_LOAD 4, "lw a0, 0(x0)"
    ALL
    lw   a0, 0(s1)
    CHECK 4, a0, 0x55555555

    // 5: an access that wraps around the end of the address space is outside every bound
    li   t2, 0x0badc0de
    li   t3, 0x7ff0
    sw   t2, 0(t3)
    BOUNDS 0x80000000, 0xFFFFFFFF
    li   s3, 0xFFFFFFFE
    DENIED_LOAD 5, "lw a0, 0(s3)"
    li   s3, 0xFFFFFFFF
    DENIED_LOAD 5, "lh a0, 0(s3)"
    ALL
    lw   s4, 0(x0)
    BOUNDS 0x80000000, 0xFFFFFFFF
    li   s3, 0xFFFFFFFE
    sw   s2, 0(s3)
    ALL
    lw   a0, 0(x0)
    beq  a0, s4, 1f
    li   t5, 1 << 6
    or   s11, s11, t5
1:

    // 6: CLDCAP and CSTCAP access exactly the word at the pointer, or nothing: a pointer that
    // is not aligned must not reach the bytes before it
    FILL
    BOUNDS BUF + 2, 4
    addi t3, s1, 2
    CMKPTR s5, t3
    DENIED_LOAD 6, "CLDCAP a0, s5"
    CSTCAP s5, s2
    ALL
    lw   a0, 0(s1)
    CHECK 6, a0, 0x55555555
    lw   a0, 4(s1)
    CHECK 6, a0, 0x66666666

    // 7: tagged pointers work inside, and fault outside, the bounds
    BOUNDS BUF, 8
    addi t3, s1, 4
    CMKPTR s5, t3
    CLDCAP a0, s5
    CHECK 7, a0, 0x66666666
    CSTCAP s5, s2
    lw   a0, 4(s1)
    CHECK 7, a0, 0x99999999
    BOUNDS BUF, 4                 // the bounds shrink: the old pointer is outside
    DENIED_LOAD 7, "CLDCAP a0, s5"
    CSTCAP s5, x0
    ALL
    lw   a0, 4(s1)
    CHECK 7, a0, 0x99999999
    BOUNDS BUF, 8
    li   s5, OLD                  // no pointer from an address outside
    addi t3, s1, 5
    CMKPTR s5, t3
    CGETREGTAG a0, s5
    CHECK 7, a0, 0
    CHECK 7, s5, OLD

    // 8: only CMKPTR sets a tag: every other instruction that writes the register clears it
.macro UNTAGS code
    CMKPTR s5, s1
    \code
    CGETREGTAG a0, s5
    CHECK 8, a0, 0
.endm
    CMKPTR s6, s1
    UNTAGS "mv s5, s6"
    UNTAGS "addi s5, s5, 0"
    UNTAGS "add s5, s6, x0"
    UNTAGS "lui s5, 0x80000"
    UNTAGS "auipc s5, 0"
    UNTAGS "mul s5, s6, s6"
    UNTAGS "lw s5, 0(s1)"
    UNTAGS "CLDCAP s5, s6"
    UNTAGS "CGETBASE s5"
    UNTAGS "lr.w s5, (s1)"
    UNTAGS "sc.w s5, x0, (s1)"
    UNTAGS "amoadd.w s5, x0, (s1)"
    UNTAGS "jal s5, 78f; 78:"
    li   s5, 0x80000100           // an integer is not a pointer
    DENIED_LOAD 8, "CLDCAP a0, s5"

    // 9: atomics
    FILL
    BOUNDS BUF, 4
    addi s3, s1, 4
    addi s4, s1, -4
    DENIED_LOAD 9, "lr.w a0, (s3)"
    DENIED_LOAD 9, "sc.w a0, s2, (s3)"
    DENIED_LOAD 9, "amoswap.w a0, s2, (s3)"
    DENIED_LOAD 9, "amoadd.w a0, s2, (s4)"
    lr.w a0, (s1)                 // a reservation from before does not help
    BOUNDS BUF + 4, 4
    DENIED_LOAD 9, "sc.w a0, s2, (s1)"
    BOUNDS BUF, 2
    DENIED_LOAD 9, "amoswap.w a0, s2, (s1)"
    ALL
    lw   a0, -4(s1)
    CHECK 9, a0, 0x44444444
    lw   a0, 0(s1)
    CHECK 9, a0, 0x55555555
    lw   a0, 4(s1)
    CHECK 9, a0, 0x66666666

    // 10: atomics must be aligned; reserved encodings do nothing
    addi s3, s1, 2
    DENIED_LOAD 10, "amoswap.w a0, s2, (s3)"
    DENIED_LOAD 10, "lr.w a0, (s3)"
    DENIED_LOAD 10, ".insn r 0x2F, 2, 0x14, a0, s1, s2"   // funct5 = 00101
    lw   a0, 0(s1)
    CHECK 10, a0, 0x55555555
    DENIED_LOAD 10, ".insn i 0x03, 3, a0, s1, 0"          // funct3 = 3
    .insn s 0x23, 3, s2, 0(s1)
    lw   a0, 0(s1)
    CHECK 10, a0, 0x55555555
    DENIED_LOAD 10, ".insn r 0x33, 1, 0x20, a0, s1, s1"   // funct7 of SUB with SLL
    DENIED_LOAD 10, ".insn r 0x33, 0, 0x02, a0, s1, s1"
    DENIED_LOAD 10, ".insn r 0x0B, 0, 0x7F, a0, s1, s1"   // CSETBOUNDS with another funct7
    CGETLEN a0
    CHECK 10, a0, 0xFFFFFFFF

    // 13: compressed encodings of Zcb do nothing either; a shift by zero is a legal HINT
    addi a4, s1, 0
    DENIED_LOAD 13, ".half 0x8308, 0x0001"        // c.lbu a0, 0(a4)
    li   a0, 0x1234
    .half 0x9d61, 0x0001                          // c.zext.b a0
    CHECK 13, a0, 0x1234
    .half 0x0502, 0x0001                          // c.slli a0, 0
    CHECK 13, a0, 0x1234

    // 11: without the capability tag there is no access at all
    CCLEARTAG
    DENIED_LOAD 11, "lw a0, 0(s1)"
    DENIED_LOAD 11, "lr.w a0, (s1)"
    sw   s2, 0(s1)
    CCHECK a0, s1
    CHECK 11, a0, 0
    ALL
    lw   a0, 0(s1)
    CHECK 11, a0, 0x55555555

    // 12: CCHECK is exact for one byte
    BOUNDS BUF, 1
    CCHECK a0, s1
    CHECK 12, a0, 1
    addi t3, s1, 1
    CCHECK a0, t3
    CHECK 12, a0, 0
    ALL

    li   t0, 0x20000000
    li   t1, 1
    beqz s11, 1f
    mv   t1, s11
1:  sw   t1, 0(t0)
2:  j    2b
