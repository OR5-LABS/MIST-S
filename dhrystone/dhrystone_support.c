#include "dhry.h"
#include <stddef.h>
#include <stdint.h>

/* Minimal bare-metal support for Dhrystone on MIST-S (RV32IMAC) */

/* 1. Malloc replacement (Dhrystone only allocates two structs at the beginning) */
Rec_Type rec1, rec2;
void* malloc(size_t size) {
    static int alloc_count = 0;
    if (alloc_count == 0) { alloc_count++; return &rec1; }
    if (alloc_count == 1) { alloc_count++; return &rec2; }
    return NULL;
}

/*
 * 2. Timer and instruction counter functions using MIST-S's memory-mapped CLINT.
 * MIST-S has no Zicsr, so mtime and minstret are read via standard load instructions.
 */
#define CLINT_BASE     0x02000000UL
#define CLINT_MINSTRET (CLINT_BASE + 0xBFF0UL)
#define CLINT_MTIME    (CLINT_BASE + 0xBFF8UL)

long time(long* tloc) {
    volatile uint32_t* mtime_ptr = (volatile uint32_t*)CLINT_MTIME;
    uint32_t cycles = *mtime_ptr;
    if (tloc) *tloc = (long)cycles;
    return (long)cycles;
}

long insn(long* tloc) {
    volatile uint32_t* minstret_ptr = (volatile uint32_t*)CLINT_MINSTRET;
    uint32_t instret = *minstret_ptr;
    if (tloc) *tloc = (long)instret;
    return (long)instret;
}
