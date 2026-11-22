/* ============================================================================
 * core_portme.h — CoreMark port header for MIST-FE bare-metal target.
 *
 * CoreMark requires this file to define timing types, iteration counts,
 * memory allocation strategy, and a handful of compile-time switches.
 * ============================================================================ */

#ifndef CORE_PORTME_H
#define CORE_PORTME_H

#include <stdint.h>
#include <stddef.h>

/* ---- Standard data types for CoreMark ------------------------------------ */
typedef uint8_t   ee_u8;
typedef uint16_t  ee_u16;
typedef uint32_t  ee_u32;
typedef int16_t   ee_s16;
typedef int32_t   ee_s32;
typedef uint32_t  ee_ptr_int;
typedef size_t    ee_size_t;

/* ---- Timing type ---------------------------------------------------------
 * We use the 64-bit mcycle counter as our timer tick.
 */
typedef uint64_t CORETIMETYPE;
#define CORE_TICKS CORETIMETYPE

/* Convert raw ticks to seconds for the CoreMark score formula.
 * Return ticks / CLOCKS_PER_SEC where CLOCKS_PER_SEC = 1 → raw cycles. */
typedef ee_u32 secs_ret;
#define CLOCKS_PER_SEC  ((CORETIMETYPE)1)

/* ---- Iteration count -----------------------------------------------------
 * Can be overridden at compile time: -DITERATIONS=N
 * Default: 1000 */
#ifndef ITERATIONS
#define ITERATIONS      1000
#endif

/* Force CoreMark to use our hardcoded iterations instead of auto-detecting */
#ifndef SEED_METHOD
#define SEED_METHOD     SEED_VOLATILE
#endif

/* ---- Memory allocation ---------------------------------------------------
 * MEM_STATIC: CoreMark uses statically-allocated arrays.
 */
#define MEM_METHOD      MEM_STATIC
#define MEM_LOCATION    "STATIC"
#define align_mem(x)    (void *)(4 + (((ee_ptr_int)(x) - 1) & ~3))

/* ---- Parallel / threading ------------------------------------------------ */
#define MULTITHREAD     1
#define default_num_contexts 1
#define USE_FORK        0
#define USE_PTHREAD     0
#define USE_SOCKET      0
#define MAIN_HAS_NOARGC 0
#define MAIN_HAS_NORETURN 0

/* ---- HW capability flags ------------------------------------------------- */
#define HAS_FLOAT       0
#define HAS_TIME_H      0
#define USE_CLOCK       0
#define HAS_STDIO       0
#define HAS_PRINTF      1

/* Rename core_main.c's main to core_main so we can wrap it */
#define main core_main

int printf(const char *fmt, ...);
int ee_printf(const char *fmt, ...);

/* ---- Compiler switches --------------------------------------------------- */
#ifndef COMPILER_VERSION
#define COMPILER_VERSION "riscv64-unknown-elf-gcc"
#endif

#ifndef COMPILER_FLAGS
#define COMPILER_FLAGS "-march=rv32imac -mabi=ilp32 -O2"
#endif

/* ---- Portable data structure --------------------------------------------- */
typedef struct {
    uint32_t portable_id;
} core_portable;

/* ---- Prototypes ---------------------------------------------------------- */
void portable_init(core_portable *p, int *argc, char *argv[]);
void portable_fini(core_portable *p);

#endif /* CORE_PORTME_H */
