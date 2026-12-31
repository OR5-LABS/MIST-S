# ============================================================================
# mist_s_regtag.S — directed test for the pointer marks of the registers.
#
# Under test: a 1-bit tag per integer register (a 32-bit tag file
# shadowing x0..x31). New custom-0 (opcode 0x0B, funct3=7) ops, sub-decoded by
# funct7:
#   CMKPTR     rd, rs1  f7=0 : mint a TAGGED pointer in rd from the in-bounds
#                              address rs1 (rd<=rs1, reg_tag[rd]<=1). FAULTS if
#                              rs1 is out of the bounds capability.
#   CLDCAP     rd, rs1  f7=1 : capability-CHECKED load through rs1. FAULTS if
#                              reg_tag[rs1]==0 (rs1 not a capability) OR OOB;
#                              on success rd<=mem[rs1] (rd tag CLEARED, data).
#   CSTCAP     rs2, rs1 f7=2 : capability-CHECKED store of rs2 through rs1. Same
#                              fault conditions (untagged base OR OOB).
#   CGETREGTAG rd, rs1  f7=3 : rd <= reg_tag[rs1] (pure query, never traps).
# Tag propagation: CMKPTR SETS reg_tag[rd]; every other rd-writing op (incl. an
# ordinary ADD, and CLDCAP itself) CLEARS reg_tag[rd].
#
# A capability fault SUPPRESSES the access and takes a trap (CAP_TRAP=1), whose handler goes on
# at the following instruction, or the program goes on directly (CAP_TRAP=0).
#
# tohost==1 -> PASS, tohost==2 -> FAIL.  Each mismatch jumps to `fail`.
# ============================================================================
#include "skip_trap.inc"
    .section .text.init, "ax"
    .globl _start
_start:
    SKIP_TRAPS
    li   sp, 0x80008000

    # Install a bounds capability [0x80000000, 0x80001000) via CSETBOUNDS (f3=0).
    li   a2, 0x80000000
    li   a3, 0x1000
    .insn r 0x0B, 0, 0, x0, a2, a3        # CSETBOUNDS: cap=[base,base+len)

    # ---- (1) tag file starts empty: CGETREGTAG of a plain reg reads 0 --------
    li   s0, 0x80000400                   # an in-bounds address, plain integer
    .insn r 0x0B, 7, 3, a0, s0, x0        # CGETREGTAG a0, s0  -> reg_tag[s0]==0
    bne  a0, x0, fail

    # ---- (2) CMKPTR mints a TAGGED pointer; its tag reads back 1 ------------
    .insn r 0x0B, 7, 0, s1, s0, x0        # CMKPTR s1, s0  : s1<=s0, tag[s1]=1
    bne  s1, s0, fail                     # minted pointer value == the address
    .insn r 0x0B, 7, 3, a0, s1, x0        # CGETREGTAG a0, s1 -> 1
    li   a1, 1
    bne  a0, a1, fail

    # ---- (3) a TAGGED pointer loads/stores fine (the good path) -------------
    li   s2, 0xCA9EF00D
    .insn r 0x0B, 7, 2, x0, s1, s2        # CSTCAP  s2 -> mem[s1]   (tagged store)
    .insn r 0x0B, 7, 1, s3, s1, x0        # CLDCAP  s3 <= mem[s1]   (tagged load)
    bne  s3, s2, fail                     # round-trips through the capability
    # CLDCAP result is plain DATA: its destination tag must be CLEARED.
    .insn r 0x0B, 7, 3, a0, s3, x0        # CGETREGTAG a0, s3 -> 0
    bne  a0, x0, fail

    # ---- (4) ordinary ARITHMETIC on a tagged pointer CLEARS its tag ---------
    # add 0 to the tagged pointer: value is unchanged but it is no longer a
    # capability (integer arithmetic invalidates the tag).
    addi s4, s1, 0                        # s4 = s1 (same address) but UNTAGGED
    bne  s4, s1, fail                     # value preserved
    .insn r 0x0B, 7, 3, a0, s4, x0        # CGETREGTAG a0, s4 -> 0 (tag cleared)
    bne  a0, x0, fail

    # ---- (5) THE NOOSE: dereferencing the now-UNTAGGED pointer FAULTS --------
    # Pre-seed the word through the still-tagged s1 so we have a known sentinel.
    li   s5, 0x5A17ED11                   # sentinel ("salted")
    .insn r 0x0B, 7, 2, x0, s1, s5        # CSTCAP via TAGGED s1 -> committed
    # Now attempt a checked store through the UNTAGGED s4 (same address).
    li   s6, 0xDEADDEAD                   # clobber that must NOT land
    .insn r 0x0B, 7, 2, x0, s4, s6        # CSTCAP via UNTAGGED s4 -> SUPPRESSED+trap
    # Read the word back through the tagged pointer: must still be the sentinel.
    .insn r 0x0B, 7, 1, s7, s1, x0        # CLDCAP s7 <= mem[s1]
    bne  s7, s5, fail                     # untagged store was suppressed
    # And a checked LOAD through the untagged pointer also faults (rd untouched).
    li   s8, 0x11112222                   # pre-load a marker into s8
    .insn r 0x0B, 7, 1, s8, s4, x0        # CLDCAP via UNTAGGED s4 -> SUPPRESSED+trap
    li   a1, 0x11112222
    bne  s8, a1, fail                     # rd NOT overwritten by the faulted load

    # ---- (6) OUT-OF-BOUNDS tagged access FAULTS -----------------------------
    # Mint a tagged pointer that is IN bounds, then bump it PAST the top with an
    # arithmetic op (which also clears its tag), re-mint... no: to test the
    # bounds path independently, mint at the very top-4 (in bounds) then try to
    # mint OOB and confirm CMKPTR itself refuses an address out of bounds.
    li   s9, 0x80001000                   # == cap top (exclusive) -> OOB
    li   s10, 0x33334444                  # marker to prove CMKPTR was suppressed
    add  s10, s10, x0                     # (keep s10 = 0x33334444, tag clear)
    .insn r 0x0B, 7, 0, s10, s9, x0       # CMKPTR OOB -> SUPPRESSED+trap, rd untouched
    li   a1, 0x33334444
    bne  s10, a1, fail                    # CMKPTR did not write rd (refused)
    .insn r 0x0B, 7, 3, a0, s10, x0       # and s10 got no tag
    bne  a0, x0, fail

    # Also: a genuinely tagged pointer whose bounds are then narrowed below it
    # faults on deref. Narrow cap to [0x80000000,0x80000100); s1 (0x80000400) is
    # now OOB even though still tagged.
    li   a2, 0x80000000
    li   a3, 0x100
    .insn r 0x0B, 0, 0, x0, a2, a3        # CSETBOUNDS narrower
    li   s11, 0x77778888                  # marker
    .insn r 0x0B, 7, 1, s11, s1, x0       # CLDCAP tagged but OOB -> SUPPRESSED+trap
    li   a1, 0x77778888
    bne  s11, a1, fail                    # rd untouched (OOB deref suppressed)

    # ---- all checks passed: report PASS -------------------------------------
    li   a2, 0x00000000
    li   a3, 0xFFFFFFFF                    # widen cap so tohost store is in-bounds
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   t0, 0x20000000
    li   t1, 1
    sw   t1, 0(t0)
1:  j    1b

fail:
    li   a2, 0x00000000
    li   a3, 0xFFFFFFFF
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   t0, 0x20000000
    li   t1, 2
    sw   t1, 0(t0)
2:  j    2b
