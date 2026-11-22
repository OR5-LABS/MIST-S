/* ============================================================================
 * core_portme.c — CoreMark port implementation for MIST-S bare-metal.
 * ============================================================================ */

#include "coremark.h"
#include "../../common/mist_s_io.h"

/* Global timing state */
CORETIMETYPE start_time_val;
CORETIMETYPE stop_time_val;

/* Required by SEED_METHOD = SEED_VOLATILE in core_portme.h */
volatile ee_s32 seed1_volatile = 0x0;
volatile ee_s32 seed2_volatile = 0x0;
volatile ee_s32 seed3_volatile = 0x66;
volatile ee_s32 seed4_volatile = ITERATIONS;
volatile ee_s32 seed5_volatile = 0;

/* ---- CoreMark timing API ------------------------------------------------- */

void start_time(void)
{
    start_time_val = read_mcycle64();
}

void stop_time(void)
{
    stop_time_val = read_mcycle64();
}

CORETIMETYPE get_time(void)
{
    return stop_time_val - start_time_val;
}

secs_ret time_in_secs(CORETIMETYPE ticks)
{
    return (secs_ret)ticks;
}

/* ---- Portable init / fini ------------------------------------------------ */

void portable_init(core_portable *p, int *argc, char *argv[])
{
    (void)argc; (void)argv;
    p->portable_id = 0x4D495355u; /* 'MIST-FE' */
}

void portable_fini(core_portable *p)
{
    (void)p;
}

/* =========================================================================
 * main() — CoreMark entry point.
 * ========================================================================= */
extern int core_main(void);

#undef main
int main(void)
{
    int rc = core_main();

    /* Report firmware cycle side-channel for CoreMark */
    report_cycles(get_time());
    write_tohost(rc == 0 ? 1u : 2u);
    return rc;
}
