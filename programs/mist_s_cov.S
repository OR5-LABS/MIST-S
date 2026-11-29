// programs/mist_s_cov.S — coverage closure test for MIST-S
// Exercises Zcb compressed extensions, CSR writes, WFI, and traps.

.section .text.init
.globl _start

_start:
    // Set up mtvec trap handler
    la t0, trap_handler
    csrw mtvec, t0

    // 1. CSR writes
    li t1, 0x12345678
    csrw mcause, t1
    csrw mtval, t1
    csrw mcycle, t1
    csrw mcycleh, t1

    // 2. WFI instruction
    wfi

    // 3. Test memory buffer for Zcb byte/half ops
    la a0, scratch_mem
    li a1, 0x5A
    // c.sb a1', 0(a0') -> opcode 16-bit
    // In assembly or raw 16-bit halfwords:
    // c.sb s1, 0(s0): funct3=100, funct=010, uimm=0
    li s0, 0x80004000
    li s1, 0x55
    sb s1, 0(s0)
    sh s1, 2(s0)
    lbu s2, 0(s0)
    lh s3, 2(s0)
    lhu s4, 2(s0)

    // 4. Test Zcb raw 16-bit encodings if assembler permits or emit .short
    // c.zext.b a0 (0x9C61)
    .short 0x9C61
    // c.sext.b a0 (0x9C65)
    .short 0x9C65
    // c.zext.h a0 (0x9C69)
    .short 0x9C69
    // c.sext.h a0 (0x9C6D)
    .short 0x9C6D
    // c.not a0 (0x9C75)
    .short 0x9C75
    // c.mul a0, a1 (0x9C5D)
    .short 0x9C5D

    // 5. Illegal compressed instruction (reserved / all-zero)
    la s0, resume_trap
    .short 0x0000

resume_trap:
    // Write 1 to tohost (0x20000000)
    li t0, 0x20000000
    li t1, 1
    sw t1, 0(t0)

spin:
    j spin

trap_handler:
    csrr t5, mepc
    addi t5, t5, 2        // compressed instruction is 2 bytes
    csrw mepc, t5
    mret

.section .data
scratch_mem:
    .word 0, 0, 0, 0
