// Random programs on MIST-S and on an independent model: cosim <first seed> <seeds> <instructions>
// Build with CAP_TRAP = 0 or 1, like the core. The trap handler at 0x30000 opens the bounds, reads the length of
// the instruction that trapped, and restores the bounds. Every write to memory and every trap ends a reservation.
// Every retired instruction and every fault: PC, register result, memory writes, cause and address.
#include "Vdut.h"
#include "Vdut___024root.h"
#include "verilated.h"
#include <cstdio>
#include <cstdint>
#include <cstring>
#include <random>
#include <vector>
typedef uint32_t u; typedef int32_t s; typedef uint64_t U; typedef int64_t S;
static const u MB = 0x40000; static const U TOP = 1ull << 32;
struct M { uint8_t m[MB]; u x[32], pc; U b, l; bool v, t[32], rv; u ra; std::vector<std::pair<u, uint8_t>> w; int fault; u fa; bool we; u rd, val; u scr, epc, cau, tva, tve;
  u *csr(u n) { return n == 0x340 ? &scr : n == 0x341 ? &epc : n == 0x342 ? &cau : n == 0x343 ? &tva : n == 0x305 ? &tve : nullptr; }
  uint8_t &at(u a) { return m[a & (MB - 1)]; } u rd4(u a) { u r = 0; for (int i = 0; i < 4; i++) r |= (u)at(a + i) << 8 * i; return r; }
  bool in(u a, int n) { if (!v) return 0; for (int i = 0; i < n; i++) { U k = (U)a + i; if (k >= TOP || k < b || k >= b + l) return 0; } return 1; }
  void st(u a, u d, int n) { for (int i = 0; i < n; i++) { at(a + i) = d >> 8 * i; w.push_back({(a + i) & (MB - 1), (uint8_t)(d >> 8 * i)}); } }
  static u sx(u v, int n) { return (u)((s)(v << (32 - n)) >> (32 - n)); }
  static u ext(u c) { u f = c >> 13, r = c >> 7 & 31, q = c >> 2 & 31, rp = 8 + (c >> 2 & 7), r1 = 8 + (c >> 7 & 7); auto I = [](u i, u a, u f3, u d, u o) { return i << 20 | a << 15 | f3 << 12 | d << 7 | o; };   // the RVC subset that the generator uses
    u i6 = sx((c >> 12 & 1) << 5 | q, 6); switch (c & 3) {
    case 0: { u im = (c >> 5 & 1) << 6 | (c >> 10 & 7) << 3 | (c >> 6 & 1) << 2; if (f == 2) return I(im, r1, 2, rp, 3); if (f == 6) return (im >> 5) << 25 | rp << 20 | r1 << 15 | 2 << 12 | (im & 31) << 7 | 0x23; return 0; }
    case 1: if (f == 0) return I(i6 & 0xfff, r, 0, r, 0x13); if (f == 2) return I(i6 & 0xfff, 0, 0, r, 0x13); if (f == 4) { u k = c >> 10 & 3; if (k < 2 && !(c >> 12 & 1)) return I(q | (k ? 0x400 : 0), r1, 5, r1, 0x13); if (k == 2) return I(i6 & 0xfff, r1, 7, r1, 0x13);
        if (k == 3 && !(c >> 12 & 1)) { u o = c >> 5 & 3; return (o == 0 ? 0x20u << 25 : 0) | rp << 20 | r1 << 15 | (o == 0 ? 0 : o == 1 ? 4 : o == 2 ? 6 : 7) << 12 | r1 << 7 | 0x33; } } return 0;
    default: if (f == 0) return c >> 12 & 1 ? 0 : I(q, r, 1, r, 0x13); if (f == 4 && q) return (c >> 12 & 1) ? q << 20 | r << 15 | r << 7 | 0x33 : q << 20 | r << 7 | 0x33; return 0; } }
  void step() { w.clear(); fault = 0; we = 0; u h = at(pc) | at(pc + 1) << 8; bool c = (h & 3) != 3; u i = c ? ext(h) : rd4(pc); u n = pc + (c ? 2 : 4), op = i & 127, f3 = i >> 12 & 7, f7 = i >> 25, r1 = i >> 15 & 31, r2 = i >> 20 & 31; rd = i >> 7 & 31;
    u a = x[r1], y = x[r2], im = (u)((s)i >> 20); bool ok = 1, mk = 0; auto W = [&](u z) { we = 1; val = z; }; auto F = [&](int k, u ad) { fault = k; fa = ad; ok = 0; we = 0; };
    switch (op) {
    case 0x37: W(i & ~0xfffu); break; case 0x17: W(pc + (i & ~0xfffu)); break;
    case 0x6f: W(n); n = pc + sx((i >> 31) << 20 | (i >> 12 & 255) << 12 | (i >> 20 & 1) << 11 | (i >> 21 & 1023) << 1, 21); break;
    case 0x67: if (f3) { F(2, i); break; } W(n); n = (a + im) & ~1u; break;
    case 0x63: { bool t; switch (f3) { case 0: t = a == y; break; case 1: t = a != y; break; case 4: t = (s)a < (s)y; break; case 5: t = (s)a >= (s)y; break; case 6: t = a < y; break; case 7: t = a >= y; break; default: F(2, i); t = 0; }
        if (t) n = pc + sx((i >> 31) << 12 | (i >> 7 & 1) << 11 | (i >> 25 & 63) << 5 | (i >> 8 & 15) << 1, 13); break; }
    case 0x13: if (f3 == 1) { if (f7) F(2, i); else W(a << r2); } else if (f3 == 5) { if (f7 == 0) W(a >> r2); else if (f7 == 0x20) W((s)a >> r2); else F(2, i); } else W(f3 == 0 ? a + im : f3 == 2 ? (s)a < (s)im : f3 == 3 ? a < im : f3 == 4 ? a ^ im : f3 == 6 ? a | im : a & im); break;
    case 0x33: if (f7 == 1) { switch (f3) { case 0: W(a * y); break; case 1: W((U)((S)(s)a * (S)(s)y) >> 32); break; case 2: W((U)((S)(s)a * (S)(U)y) >> 32); break; case 3: W((U)a * y >> 32); break;
          case 4: W(!y ? ~0u : a == 1u << 31 && y == ~0u ? a : (u)((s)a / (s)y)); break; case 5: W(y ? a / y : ~0u); break; case 6: W(!y ? a : a == 1u << 31 && y == ~0u ? 0 : (u)((s)a % (s)y)); break; default: W(y ? a % y : a); } }
      else if (f7 == 0) W(f3 == 0 ? a + y : f3 == 1 ? a << (y & 31) : f3 == 2 ? (s)a < (s)y : f3 == 3 ? a < y : f3 == 4 ? a ^ y : f3 == 5 ? a >> (y & 31) : f3 == 6 ? a | y : a & y); else if (f7 == 0x20 && f3 == 0) W(a - y); else if (f7 == 0x20 && f3 == 5) W((s)a >> (y & 31)); else F(2, i); break;
    case 3: { if (f3 == 3 || f3 > 5) { F(2, i); break; } int z = 1 << (f3 & 3); u e = a + im; if (!in(e, z)) { F(12, e); break; } u d = rd4(e); W(f3 == 0 ? sx(d, 8) : f3 == 1 ? sx(d, 16) : f3 == 2 ? d : f3 == 4 ? d & 255 : d & 65535); break; }
    case 0x23: { if (f3 > 2) { F(2, i); break; } u e = a + sx(f7 << 5 | (i >> 7 & 31), 12); int z = 1 << f3; if (!in(e, z)) { F(12, e); break; } st(e, y, z); rv = 0; break; }
    case 0x0f: if (f3 > 1) F(2, i); break; case 0x73: if (i == 0x73) F(11, 0); else if (i == 0x100073) F(3, pc); else if (i == 0x30200073) n = epc; else if (i != 0x10500073) { u *q = csr(i >> 20), z = f3 > 4 ? r1 : a; if (!(f3 & 3) || !q) { F(2, i); break; } W(*q);
        if ((f3 & 3) == 1) *q = z; else if (r1) *q = (f3 & 3) == 2 ? *q | z : *q & ~z; if (q == &epc) *q &= ~1u; if (q == &tve) *q &= ~3u; } break;
    case 0x2f: { u g = i >> 27; bool lr = g == 2, sc = g == 3, kn = g == 0 || g == 1 || g == 4 || g == 8 || g == 12 || g == 16 || g == 20 || g == 24 || g == 28; if (f3 != 2 || !(kn || sc || (lr && !r2))) { F(2, i); break; } if (a & 3) { F(lr ? 4 : 6, a); break; } if (!in(a, 4)) { F(12, a); break; }
        u d = rd4(a); if (lr) { W(d); rv = 1; ra = a; break; } if (sc) { bool k = rv && ra == a; if (k) st(a, y, 4); W(!k); rv = 0; break; }
        u q = g == 1 ? y : g == 0 ? d + y : g == 4 ? d ^ y : g == 12 ? d & y : g == 8 ? d | y : g == 16 ? ((s)d < (s)y ? d : y) : g == 20 ? ((s)d > (s)y ? d : y) : g == 24 ? (d < y ? d : y) : (d > y ? d : y); st(a, q, 4); rv = 0; W(d); break; }
    case 0x0b: if (f3 == 7 ? f7 > 3 : f7 != 0) { F(2, i); break; } switch (f3) { case 0: W(b); b = a; l = y; v = 1; break; case 1: W(b); break; case 2: W(l); break; case 3: W(v); break; case 4: W(v && a >= b && a < b + l); break; case 5: W(v); v = 0; break; case 6: W(v); v = 1; break;
        default: if (f7 == 3) W(t[r1]); else if (f7 == 0) { if (in(a, 4)) { W(a); mk = 1; } else F(12, a); } else if (!t[r1] || (a & 3) || !in(a, 4)) F(12, a); else if (f7 == 1) W(rd4(a)); else { st(a, y, 4); rv = 0; } } break;
    default: F(2, i); }
    if (we && rd) { x[rd] = val; t[rd] = mk; } if (!rd) we = 0; if (ok) pc = n; else if (fault == 12 && !CAP_TRAP) pc += c ? 2 : 4; else { epc = pc; cau = fault == 12 ? 24 : fault; tva = fa; pc = tve; rv = 0; } } };
int main(int ac, char **av) { int s0 = atoi(av[1]), n = atoi(av[2]), N = atoi(av[3]); U tot = 0, fl[16] = {0}, acc = 0, edge = 0, ptr = 0;
  for (int sd = s0; sd < s0 + n; sd++) { std::mt19937 g(sd); auto R = [&](u k) { return g() % k; }; static M m; memset(&m, 0, sizeof m); m.l = 0xffffffff; m.v = 1; for (u i = 0; i < MB; i++) m.m[i] = g(); u p = 0;
    auto w32 = [&](u v) { for (int i = 0; i < 4; i++) m.m[p++] = v >> 8 * i; }; auto h = [&](u v) { m.m[p++] = v; m.m[p++] = v >> 8; }; auto li = [&](u r, u v) { w32(((v + 0x800) & ~0xfffu) | r << 7 | 0x37); w32((v & 0xfff) << 20 | r << 15 | r << 7 | 0x13); };
    // x8..x11: data addresses near the bounds, x12, x13: base and length, x14..x29 values, x30: back jump
    { // x1..x7 belong to the handler
      static const u H[] = {0x0000108b, 0x0000210b, 0x0000318b, 0x0040000b, 0x341022f3, 0x0002c303, 0x00337313, 0x00334313, 0x00228293, 0x00031463, 0x00228293, 0x34129073, 0x0020800b, 0x00019463, 0x0000500b, 0x30200073};
      p = 0x30000; for (u v : H) w32(v); p = 0; } for (u r = 1; r < 32; r++) li(r, r == 4 ? ~0u : r == 5 ? 0x30000 : 0); w32(0x30529073); u top = 0x20000; auto rd = [&] { return 14 + R(16); }; auto rs = [&] { return R(4) ? 14 + R(16) : R(32); }; auto ad = [&] { return 8 + R(4); };
    while (p < top) { switch (R(24)) {
      case 0: { static const u hi[] = {0x80000000u, 0x80000000u, 0x80000000u, 0xffffff00u}; u bb = hi[R(4)] + 0x20000 + 0x1f000 * 0 + R(200), ln = R(8) ? R(40) : R(2) ? 0xffffffffu : 0; if ((bb >> 28) == 0) bb = 0xffffffc0u + R(64); li(12, bb); li(13, ln); if (R(8)) w32(13 << 20 | 12 << 15 | (R(3) ? 0 : rd()) << 7 | 0x0b);
          for (u r = 8; r < 12; r++) { w32((R(48) - 6 & 0xfff) << 20 | 12 << 15 | r << 7 | 0x13); if (R(3) == 0) w32(0xffcu << 20 | r << 15 | 7 << 12 | r << 7 | 0x13); } break; }
      case 1: w32((5 + R(2)) << 12 | rd() << 7 | 0x0b); if (R(4)) w32(6 << 12 | 0x0b); break; case 2: w32(R(5) << 12 | (R(4) ? 0u : 0x02u << 25) * 0 | rs() << 15 | rd() << 7 | 0x0b | (0 << 25)); w32(13 << 20 | 12 << 15 | 0x0b); break;
      case 3: case 4: case 5: { static const u f[] = {0, 1, 2, 2, 4, 5, 2, 3}; w32((R(12) - 4 & 0xfff) << 20 | ad() << 15 | f[R(8)] << 12 | rd() << 7 | 3); break; } case 6: case 7: { u im = R(12) - 4 & 0xfff; w32((im >> 5) << 25 | rs() << 20 | ad() << 15 | (R(20) ? R(3) : 3) << 12 | (im & 31) << 7 | 0x23); break; }
      case 8: case 9: { static const u f[] = {0, 1, 4, 8, 12, 16, 20, 24, 28, 2, 2, 3, 3, 5}; u k = f[R(14)]; w32(k << 27 | R(4) << 25 | (k == 2 ? 0 : rs()) << 20 | ad() << 15 | 2 << 12 | rd() << 7 | 0x2f); break; }
      case 10: case 11: case 12: { u q = rd(), a = ad(); w32(7 << 12 | a << 15 | q << 7 | 0x0b); if (R(4) == 0) w32((R(2) ? 0 : 4) << 20 | q << 15 | q << 7 | 0x13); if (R(2)) w32(1u << 25 | q << 15 | 7 << 12 | rd() << 7 | 0x0b); else w32(2u << 25 | rs() << 20 | q << 15 | 7 << 12 | 0x0b); w32(3u << 25 | rs() << 15 | 7 << 12 | rd() << 7 | 0x0b); break; }
      case 13: w32((R(3) ? 0 : 0x20u << 25) | rs() << 20 | rs() << 15 | R(8) << 12 | rd() << 7 | 0x33); break; case 14: w32(1u << 25 | rs() << 20 | rs() << 15 | R(8) << 12 | rd() << 7 | 0x33); break;
      case 15: w32(g() << 20 | rs() << 15 | R(8) << 12 | rd() << 7 | 0x13); break; case 16: w32((g() & ~0xfffu) | rd() << 7 | (R(2) ? 0x37 : 0x17)); break;
      case 17: { u o = 8 + 4 * R(3); w32((o & 0x1e) << 7 | rs() << 20 | rs() << 15 | R(8) << 12 | 0x63); w32(0x13); w32(0x13); w32(0x13); break; } case 18: w32(8u << 20 | rd() << 7 | 0x6f); w32(0x13); break;
      case 19: { static const u q[] = {0x73, 0x100073, 0x18002573, 0xffffffff, 0x0000200f, 0x100f, 0x0f, 0x10500073}; w32(q[R(8)]); break; }
      case 20: h(1 | 2 << 13 | rd() << 7 | R(32) << 2 | R(2) << 12); h(2 | 4 << 13 | R(2) << 12 | rd() << 7 | rd() << 2); break; case 21: { u im = R(3); u e = im << 6 & 0x40; h(0 | (R(2) ? 2 : 6) << 13 | e | (8 + R(4) - 8) << 7 | (6 + R(2)) << 2); break; }
      case 22: h(1 | 4 << 13 | 3 << 10 | (6 + R(2)) << 7 | R(4) << 5 | (6 + R(2)) << 2); break; case 23: h(2 | rd() << 7 | R(32) << 2); break; } }
    { p &= ~1u; u o = 0u - p; if (p & 2) h(1); o = 0u - p; w32((o >> 20 & 1) << 31 | (o >> 1 & 1023) << 21 | (o >> 11 & 1) << 20 | (o >> 12 & 255) << 12 | 0x6f); }
    for (u i = 8; i < 12; i++) m.x[i] = 0; VerilatedContext cx; Vdut d{&cx}; auto &dm = d.rootp->dut__DOT__mem; for (u i = 0; i < MB / 4; i++) dm[i] = m.rd4(4 * i); std::vector<std::pair<u, uint8_t>> dw; d.rst = 1; int idle = 0;
    auto die = [&](const char *q, int k) { printf("DIFFERENCE seed %d instruction %d: %s | model pc %08x fault %d addr %08x we %d x%u=%08x | core retire %d pc %08x in %08x we %d x%d=%08x fault %d cause %d pc %08x addr %08x\n", sd, k, q, m.pc, m.fault, m.fa, m.we, m.rd, m.val, d.rv, d.rpc, d.rin, d.rwe, d.rrd, d.rval, d.fv, d.fc, d.fpc, d.fa); return 1; };
    for (int k = 0, c = 0; k < N; c++) { d.clk = 1; d.eval(); d.clk = 0; if (c == 4) d.rst = 0; d.eval(); if (c < 5) continue; if (d.wv) for (int i = 0; i < 4; i++) if (d.wb >> i & 1) dw.push_back({(d.wa + i) & (MB - 1), (uint8_t)(d.wd >> 8 * i)});
      if (!d.rv && !d.fv) { if (++idle > 500) return die("no progress", k); continue; } idle = 0; u pc = m.pc; if (!d.rv) return die("fault report without an instruction", k); m.step(); k++; tot++;
      if (d.fv) { fl[d.fc]++; if (!m.fault) return die("core faults, model does not", k); if ((int)d.fc != m.fault || d.fpc != pc || d.fa != m.fa || d.rpc != pc || d.rwe) return die("fault report", k); }
      else { if (m.fault) return die("model faults, core does not", k); if (d.rpc != pc) return die("pc", k); if ((bool)d.rwe != m.we || (m.we && (d.rrd != m.rd || d.rval != m.val))) return die("register", k); }
      if (dw != m.w) return die("memory writes", k); if (!m.w.empty()) acc++; dw.clear(); }
    for (u i = 0; i < MB; i++) if ((uint8_t)(dm[i / 4] >> 8 * (i & 3)) != m.m[i]) { printf("DIFFERENCE seed %d memory %05x\n", sd, i); return 1; } }
  printf("OK CAP_TRAP=%d seeds %d..%d: %lu instructions equal, %lu writes to memory, faults:", CAP_TRAP, s0, s0 + n - 1, tot, acc); for (int i = 0; i < 16; i++) if (fl[i]) printf(" cause %d %lu", i, fl[i]); puts(""); return 0; }
