// The capability instructions and the bounds check of MIST-S, which Spike does not have: a model of its own, byte by byte.
#pragma once
struct Cap {
  uint64_t base, len; bool valid, mark[32];
  void reset() { base = 0; len = 0xffffffffu; valid = true; memset(mark, 0, sizeof mark); }
  bool byte_ok(uint64_t a) const { return valid && a >= base && a < base + len && a <= 0xffffffffull; }
  bool inside(u32 a, int n) const { for (int i = 0; i < n; i++) if (!byte_ok((uint64_t)a + i)) return false; return true; }
  static bool opcode(u32 i) { return (i & 0x7f) == 0x0b; }
  static bool legal(u32 i) { u32 f3 = i >> 12 & 7, f7 = i >> 25; return opcode(i) && (f3 == 7 ? f7 < 4 : f7 == 0); }
  static const char *name(u32 i) { static const char *n[] = {"CSETBOUNDS", "CGETBASE", "CGETLEN", "CGETTAG", "CCHECK", "CCLEARTAG", "CSETTAG"}, *p[] = {"CMKPTR", "CLDCAP", "CSTCAP", "CGETREGTAG"}; u32 f = i >> 12 & 7; return f == 7 ? p[i >> 25 & 3] : n[f]; }
  // The data access of an ordinary instruction: false if it has none. An atomic that is not aligned traps before the check.
  static bool access(u32 i, const u32 *x, u32 &a, int &n) {
    auto sx = [](u32 v, int b) { return (u32)((s32)(v << (32 - b)) >> (32 - b)); };
    if ((i & 3) == 3) { u32 op = i & 0x7f, f3 = i >> 12 & 7, r = x[i >> 15 & 31], k = i >> 27;
      if (op == 0x03) { if (f3 == 3 || f3 > 5) return false; a = r + sx(i >> 20, 12); n = 1 << (f3 & 3); return true; }
      if (op == 0x23) { if (f3 > 2) return false; a = r + sx((i >> 25) << 5 | (i >> 7 & 31), 12); n = 1 << f3; return true; }
      if (op == 0x2f && f3 == 2) { if (!(k < 5 || k == 8 || k == 12 || k == 16 || k == 20 || k == 24 || k == 28) || (k == 2 && (i >> 20 & 31)) || (r & 3)) return false; a = r; n = 4; return true; }
      return false; }
    u32 q = i & 3, f = i >> 13 & 7; n = 4;
    if (q == 0 && (f == 2 || f == 6)) { a = x[8 + (i >> 7 & 7)] + ((i >> 5 & 1) << 6 | (i >> 10 & 7) << 3 | (i >> 6 & 1) << 2); return true; }
    if (q == 2 && f == 2 && (i >> 7 & 31)) { a = x[2] + ((i >> 2 & 3) << 6 | (i >> 12 & 1) << 5 | (i >> 4 & 7) << 2); return true; }
    if (q == 2 && f == 6) { a = x[2] + ((i >> 7 & 3) << 6 | (i >> 9 & 15) << 2); return true; }
    return false; }
  // A capability instruction. mem reads a word; returns: 0 done, 1 refused (address in a). we: x[rd] = out; st: a word is stored at a.
  template <class M> int run(u32 i, const u32 *x, M mem, bool &we, u32 &out, bool &st, u32 &a, bool &mk) {
    u32 f3 = i >> 12 & 7, f7 = i >> 25, d = i >> 7 & 31, r1 = i >> 15 & 31, r2 = i >> 20 & 31; a = x[r1]; we = true; st = mk = false;
    switch (f3) {
      case 0: out = base; base = a; len = x[r2]; valid = true; break;
      case 1: out = base; break; case 2: out = len; break; case 3: out = valid; break; case 4: out = byte_ok(a); break;
      case 5: out = valid; valid = false; break; case 6: out = valid; valid = true; break;
      default: if (f7 == 3) { out = mark[r1]; break; }
        if (!inside(a, 4) || (f7 && (!mark[r1] || (a & 3)))) { we = false; return 1; }
        if (f7 == 0) { out = a; mk = true; } else if (f7 == 1) out = mem(a); else { we = false; st = true; out = x[r2]; } }
    we = we && d; return 0; }
};
static Cap cap;
