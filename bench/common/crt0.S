/* ============================================================================
 * crt0.S — Bare-metal startup for MIST-S benchmark targets (RV32IMAC).
 *
 * Memory layout (bench.ld):
 *   IMEM  0x00000000  code + rodata + .data LMA (load image)
 *   DRAM  0x80000000  .data VMA + .bss + stack
 *
 * Startup sequence:
 *   1. Set stack pointer to top of DRAM.
 *   2. Copy .data from LMA (IMEM) to VMA (DRAM).
 *   3. Zero .bss.
 *   4. Call main().
 *   5. Write return value to tohost and spin.
 * ============================================================================ */

    .section .text.init,"ax",@progbits
    .globl  _start
    .type   _start, @function
_start:
    /* ---- set stack pointer ------------------------------------------------ */
    la      sp, _stack_top

    /* ---- copy .data from LMA → VMA --------------------------------------- */
    la      a0, _data_lma       /* source: LMA in IMEM after .rodata */
    la      a1, _data_start     /* destination: VMA in DRAM */
    la      a2, _data_end
    beq     a1, a2, .Lbss_zero  /* skip if .data is empty */
.Ldata_copy:
    lw      t0, 0(a0)
    sw      t0, 0(a1)
    addi    a0, a0, 4
    addi    a1, a1, 4
    blt     a1, a2, .Ldata_copy

    /* ---- zero .bss -------------------------------------------------------- */
.Lbss_zero:
    la      a0, _bss_start
    la      a1, _bss_end
    beq     a0, a1, .Lcall_main
.Lbss_loop:
    sw      zero, 0(a0)
    addi    a0, a0, 4
    blt     a0, a1, .Lbss_loop

    /* ---- call main -------------------------------------------------------- */
.Lcall_main:
    li      a0, 0               /* argc = 0 */
    li      a1, 0               /* argv = NULL */
    call    main

    /* ---- exit: write tohost ----------------------------------------------- */
.Lexit:
    /* main() return value in a0:
     *   0 -> write 1 (PASS)
     *   nonzero -> write ((a0 << 1) | 1)
     */
    beqz    a0, .Lpass
    slli    a0, a0, 1
    ori     a0, a0, 1
    j       .Lwrite_tohost
.Lpass:
    li      a0, 1
.Lwrite_tohost:
    li      t0, 0x20000000      /* TOHOST_ADDR */
    sw      a0, 0(t0)
.Lspin:
    j       .Lspin

    .globl  _exit
    .type   _exit, @function
_exit:
    j       .Lexit

    /* ---- minimal default trap handler ------------------------------------ */
    .section .text.trap,"ax",@progbits
    .align  4
    .globl  _trap_handler
_trap_handler:
    /* Write failure code 0xDEADBEEF to tohost and spin */
    li      t0, 0x20000000
    li      t1, 0xDEADBEEF
    sw      t1, 0(t0)
.Ltrap_spin:
    j       .Ltrap_spin
