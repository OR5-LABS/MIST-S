// skip_trap.inc - trap handler for the directed programs: go on behind the instruction that trapped (all are
// 4 bytes long). It uses no memory: the bounds are still in force in the handler.
.macro SKIP_TRAPS
    la   t0, skip_trap
    csrw mtvec, t0
    .pushsection .text
    .balign 4
skip_trap:
    csrw mscratch, t6
    csrr t6, mepc
    addi t6, t6, 4
    csrw mepc, t6
    csrr t6, mscratch
    mret
    .popsection
.endm
