# mist_s_smoke.S — exercises the mist_s_core capability datapath.
#
# The capability {base,length} is an ARCHITECTURAL register INSIDE the core, and
# every load/store is hardware bounds-checked before the access. custom-0
# (opcode 0x0B) instructions install/query the capability:
#   CSETBOUNDS rd,rs1,rs2  f3=0 f7=0 : base<=rs1, len<=rs2, rd<=OLD base
#   CGETBASE   rd          f3=1      : rd <= base
#   CGETLEN    rd          f3=2      : rd <= len
#   CGETTAG    rd          f3=3      : rd <= cap_valid
#   CCHECK     rd,rs1      f3=4      : rd <= (rs1 in [base,base+len)) ? 1 : 0
#
# An OOB load/store is SUPPRESSED (memory untouched) and takes a trap
# (CAP_TRAP=1), whose handler goes on at the following instruction. With CAP_TRAP=0
# the program goes on directly.
#
# Checks (each mismatch -> `fail`, storing 2 to tohost):
#   (0)  arithmetic + branch + M-extension self-check
#   (0d) DRAM load/store round-trip (default cap = whole memory, in-bounds)
#   (1)  CGETBASE/CGETLEN read the reset capability (base=0, len=0xFFFFFFFF)
#   (1t) CGETTAG reads 1 (reset cap is valid)
#   (2)  CSETBOUNDS base=0x80000000 len=0x1000; returned rd == OLD base (0)
#   (2r) CGETBASE/CGETLEN now read the freshly installed values
#   (3a) CCHECK base+0x800  -> 1 (in bounds)
#   (3b) CCHECK base        -> 1 (inclusive base, in bounds)
#   (3c) CCHECK base+0x1000 -> 0 (== top, exclusive, OOB)
#   (3d) CCHECK base-4      -> 0 (below base, OOB)
#   (4)  an in-bounds store then load inside the capability succeeds
#   (5)  THE NOOSE: an OOB store is SUPPRESSED. We pre-seed a DRAM word (via a
#        wide cap), narrow the cap so that word is OOB, attempt to overwrite it
#        (suppressed + trap-resume), widen again and load it back: it must still
#        hold the pre-seeded value, proving the store never landed.
#include "skip_trap.inc"
    .section .text.init, "ax"
    .globl _start
_start:
    SKIP_TRAPS
    li   sp, 0x80008000

    # ---- (0) arithmetic + M-extension self-check --------------------------
    li   a1, 7
    li   a2, 6
    mul  a3, a1, a2            # 42
    li   a4, 100
    li   a5, 58
    sub  a6, a4, a5            # 42
    add  a3, a3, a6            # 84
    li   a7, 0x0F0
    srli a7, a7, 3             # 30
    sub  a3, a3, a7            # 54
    li   a0, 54
    bne  a3, a0, fail
    li   t1, 100
    li   t2, 7
    div  t3, t1, t2           # 14
    rem  t4, t1, t2           # 2
    li   a0, 14
    bne  t3, a0, fail
    li   a0, 2
    bne  t4, a0, fail
    li   t1, 5
    li   t2, 5
    beq  t1, t2, br_ok
    j    fail
br_ok:
    li   t2, 6
    blt  t1, t2, br2_ok
    j    fail
br2_ok:

    # ---- (0d) DRAM round-trip (default cap covers all memory) -------------
    li   t3, 0x80000100
    li   t4, 0xDEADBEEF
    sw   t4, 0(t3)
    lw   t5, 0(t3)
    bne  t5, t4, fail
    li   t6, 0x0000CAFE
    sh   t6, 0(t3)            # low half -> 0xCAFE, high half stays 0xDEAD
    lw   t5, 0(t3)
    li   a0, 0xDEADCAFE
    bne  t5, a0, fail

    # ---- (1) reset capability: base=0, len=0xFFFFFFFF ---------------------
    .insn r 0x0B, 1, 0, a0, x0, x0    # CGETBASE a0
    bne  a0, x0, fail
    .insn r 0x0B, 2, 0, a0, x0, x0    # CGETLEN a0
    li   a1, 0xFFFFFFFF
    bne  a0, a1, fail
    # ---- (1t) reset cap valid tag == 1 ------------------------------------
    .insn r 0x0B, 3, 0, a0, x0, x0    # CGETTAG a0
    li   a1, 1
    bne  a0, a1, fail

    # ---- (2) CSETBOUNDS base=0x80000000 len=0x1000, rd == OLD base(0) ------
    li   a2, 0x80000000
    li   a3, 0x1000
    .insn r 0x0B, 0, 0, a4, a2, a3    # CSETBOUNDS a4, a2, a3
    bne  a4, x0, fail                 # returned OLD base must be 0

    # ---- (2r) read back the installed capability --------------------------
    .insn r 0x0B, 1, 0, a0, x0, x0    # CGETBASE
    bne  a0, a2, fail
    .insn r 0x0B, 2, 0, a0, x0, x0    # CGETLEN
    bne  a0, a3, fail

    # ---- (3) CCHECK bounds probing (non-trapping) -------------------------
    li   a5, 0x80000800
    .insn r 0x0B, 4, 0, a0, a5, x0    # base+0x800 -> in bounds (1)
    li   a1, 1
    bne  a0, a1, fail
    li   a5, 0x80000000
    .insn r 0x0B, 4, 0, a0, a5, x0    # base -> in bounds (1)
    bne  a0, a1, fail
    li   a5, 0x80001000
    .insn r 0x0B, 4, 0, a0, a5, x0    # top -> OOB (0)
    bne  a0, x0, fail
    li   a5, 0x7FFFFFFC
    .insn r 0x0B, 4, 0, a0, a5, x0    # base-4 -> OOB (0)
    bne  a0, x0, fail

    # ---- (4) in-bounds store/load inside the capability -------------------
    li   a5, 0x80000200            # inside [0x80000000, 0x80001000)
    li   a6, 0x1234ABCD
    sw   a6, 0(a5)                 # cap_ok -> committed
    lw   a7, 0(a5)
    bne  a7, a6, fail

    # ---- (5) THE NOOSE: OOB store suppressed, memory untouched ------------
    # Pre-seed a DRAM word at 0x80002000 with a known sentinel using a wide cap.
    li   a2, 0x80000000
    li   a3, 0x8000               # cap = [0x80000000, 0x80008000): word in range
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   s0, 0x80002000
    li   s1, 0x600DF00D           # sentinel ("good food")
    sw   s1, 0(s0)                # in-bounds -> committed
    # Narrow the cap so 0x80002000 is now OUT of bounds.
    li   a2, 0x80000000
    li   a3, 0x1000               # cap = [0x80000000, 0x80001000)
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   s2, 0xBADC0DE0           # the clobber value that must NOT land
    sw   s2, 0(s0)                # OOB -> SUPPRESSED + trap-resume
    # Widen cap again and read the word back: it must still be the sentinel.
    li   a2, 0x80000000
    li   a3, 0x8000
    .insn r 0x0B, 0, 0, x0, a2, a3
    lw   s3, 0(s0)
    bne  s3, s1, fail             # store was suppressed -> still sentinel

    # ---- (6) TAGGED MEMORY: untagged (tag-cleared) access FAULTS ----------
    # New instructions:
    #   CCLEARTAG rd  f3=5 : cap_valid <- 0, rd <- OLD tag
    #   CSETTAG   rd  f3=6 : cap_valid <- 1, rd <- OLD tag
    # Enforcement: cap_ok = cap_valid && in-bounds. With the tag cleared, EVERY
    # load/store is suppressed and takes a precise capability-fault trap that
    # resumes at the following instruction, even when the address is in-bounds.
    #
    # Hand-computed expected values:
    #   cap = [0x80000000, 0x80001000) installed valid (tag=1).
    #   addr 0x80000300 is IN bounds.
    #   (6a) tag==1 store 0xABADCAFE then load -> reads 0xABADCAFE (tagged OK).
    #   (6b) CCLEARTAG returns OLD tag == 1; CGETTAG now reads 0.
    #   (6c) store 0x0BADBAD0 through the UNTAGGED cap to the SAME in-bounds
    #        addr -> SUPPRESSED + trap-resume (memory untouched despite in-bounds).
    #   (6d) CSETTAG returns OLD tag == 0; CGETTAG now reads 1.
    #   (6e) load back -> must still be 0xABADCAFE, proving the untagged store
    #        never landed.  Negative control: if the tag were ignored, the load
    #        would return 0x0BADBAD0 and (6e) would `fail`.
    li   a2, 0x80000000
    li   a3, 0x1000
    .insn r 0x0B, 0, 0, x0, a2, a3        # CSETBOUNDS valid cap, tag=1
    li   s4, 0x80000300                   # in-bounds address
    li   s5, 0xABADCAFE
    sw   s5, 0(s4)                        # (6a) tagged store -> committed
    lw   s6, 0(s4)
    bne  s6, s5, fail                     # tagged load reads it back
    .insn r 0x0B, 3, 0, a0, x0, x0        # CGETTAG -> 1
    li   a1, 1
    bne  a0, a1, fail
    .insn r 0x0B, 5, 0, a0, x0, x0        # (6b) CCLEARTAG -> OLD tag == 1
    bne  a0, a1, fail
    .insn r 0x0B, 3, 0, a0, x0, x0        # CGETTAG now -> 0
    bne  a0, x0, fail
    li   s7, 0x0BADBAD0                   # clobber that must NOT land
    sw   s7, 0(s4)                        # (6c) untagged store -> SUPPRESSED+trap
    .insn r 0x0B, 6, 0, a0, x0, x0        # (6d) CSETTAG -> OLD tag == 0
    bne  a0, x0, fail
    .insn r 0x0B, 3, 0, a0, x0, x0        # CGETTAG now -> 1
    bne  a0, a1, fail
    lw   s6, 0(s4)                        # (6e) load back through re-tagged cap
    bne  s6, s5, fail                     # must still be 0xABADCAFE (sentinel)

    # ---- (7) THE NOOSE ON ATOMICS: an OOB AMO must be suppressed too -------
    # An AMO<op>.W is BOTH a load and a store, so the capability must bound it
    # exactly like a plain load/store does. Pre-seed a DRAM word through a wide
    # cap, narrow the cap so that word is OOB, aim AMOSWAP.W and AMOADD.W at it,
    # then widen again and read back.
    #   (7a) the memory word must be untouched (still the sentinel), and
    #   (7b) the AMO's rd must be untouched, because a trapped op makes no
    #        register write -- an AMO that slipped past the check would have
    #        written the OLD memory word into rd.
    li   a2, 0x80000000
    li   a3, 0x8000               # wide cap = [0x80000000, 0x80008000)
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   s0, 0x80002100
    li   s1, 0x5EED0007           # sentinel
    sw   s0, 0(s0)                # (scratch write to prove the addr is writable)
    sw   s1, 0(s0)                # in-bounds -> committed
    li   a2, 0x80000000
    li   a3, 0x1000               # narrow cap: 0x80002100 is now OOB
    .insn r 0x0B, 0, 0, x0, a2, a3
    li   s2, 0xDEAD0001           # the AMO operand that must NOT land
    li   s8, 0x11112222           # marker parked in both AMO destinations
    mv   s9, s8
    mv   s10, s8
    amoswap.w s9,  s2, (s0)       # OOB -> must be SUPPRESSED + trap-resume
    amoadd.w  s10, s2, (s0)       # OOB -> must be SUPPRESSED + trap-resume
    li   a2, 0x80000000
    li   a3, 0x8000               # widen the cap again to read the word back
    .insn r 0x0B, 0, 0, x0, a2, a3
    lw   s3, 0(s0)
    bne  s3, s1, fail             # (7a) memory untouched -> still the sentinel
    bne  s9, s8, fail             # (7b) amoswap rd untouched
    bne  s10, s8, fail            # (7b) amoadd  rd untouched

    # ---- all checks passed: report PASS -----------------------------------
    li   a2, 0x00000000
    li   a3, 0xFFFFFFFF           # widen cap so tohost store is in-bounds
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
