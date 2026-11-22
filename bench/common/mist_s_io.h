/* ============================================================================
 * mist_s_io.h — Hardware I/O macros for MIST-S bare-metal benchmarks.
 *
 * MIST-S RV32IMAC capability processor core.
 * Hardware addresses used:
 *   0x2000_0000  tohost       — benchmark control / status mailbox
 *   0x0200_BFF8  mtime (lo)   — 64-bit hardware CLINT timer low 32 bits
 *   0x0200_BFFC  mtime (hi)   — 64-bit hardware CLINT timer high 32 bits
 * ============================================================================ */

#ifndef MIST_S_IO_H
#define MIST_S_IO_H

#include <stdint.h>

/* ---- tohost ---------------------------------------------------------------- */
#define TOHOST_ADDR  0x20000000UL

static inline void write_tohost(uint32_t val)
{
    volatile uint32_t* p = (volatile uint32_t*)TOHOST_ADDR;
    *p = val;
}

/* ---- 64-bit cycle counter (CLINT timer) ----------------------------------- */
#define CLINT_BASE     0x02000000UL
#define CLINT_MTIME_LO (CLINT_BASE + 0xBFF8UL)
#define CLINT_MTIME_HI (CLINT_BASE + 0xBFFCUL)

static inline uint64_t read_mcycle64(void)
{
    volatile uint32_t* lo_ptr = (volatile uint32_t*)CLINT_MTIME_LO;
    volatile uint32_t* hi_ptr = (volatile uint32_t*)CLINT_MTIME_HI;
    uint32_t lo, hi, hi_check;
    do {
        hi = *hi_ptr;
        lo = *lo_ptr;
        hi_check = *hi_ptr;
    } while (hi != hi_check);
    return ((uint64_t)hi << 32) | lo;
}

static inline uint32_t read_mcycle(void)
{
    volatile uint32_t* lo_ptr = (volatile uint32_t*)CLINT_MTIME_LO;
    return *lo_ptr;
}

/* ---- side-channel cycle report (used by the CoreMark port) ---------------- */
/*
 * Reports a 60-bit cycle count via two tohost writes before the final PASS:
 *   tohost = 0xC0000000 | upper_30_bits   (marker = 2'b11)
 *   tohost = 0x80000000 | lower_30_bits   (marker = 2'b10)
 * The Verilator harness reconstructs the 64-bit value.
 */
static inline void report_cycles(uint64_t cycles)
{
    uint32_t hi = (uint32_t)((cycles >> 30) & 0x3FFFFFFFu);
    uint32_t lo = (uint32_t)(cycles & 0x3FFFFFFFu);
    write_tohost(0xC0000000u | hi);
    write_tohost(0x80000000u | lo);
}

#endif /* MIST_S_IO_H */
