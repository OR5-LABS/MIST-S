// ============================================================================
// tb_mist_s_rvfi.sv — self-checking RVFI testbench for the MULTI-CYCLE MIST-S
// capability-security core (mist_s_core).
//
//   run +IMEM=programs/build/mist_s_smoke.hex
//   run +IMEM=... +NEG=<1..5>   (negative-control mode)
//
// MIST-S finishes at most ONE instruction per cycle, so its RVFI is a single,
// exact channel — no multi-issue to serialize. This TB reaches into dut.u_core.rvfi_* and asserts, over the WHOLE
// smoke run (hundreds of retires), the core riscv-formal invariants:
//   (a) rvfi_order increments by exactly 1 on each rvfi_valid.
//   (b) rvfi_rd_addr==0  =>  rvfi_rd_wdata==0.
//   (c) PC continuity: prev.rvfi_pc_wdata == cur.rvfi_pc_rdata. An
//       instruction that traps is a valid beat whose pc_wdata is mtvec; for a
//       refused access with CAP_TRAP=0 it is the next instruction.
//   (d) rvfi_insn equals the instruction word actually at rvfi_pc_rdata in IMEM
//       (the smoke is built -march=rv32im: every instr is a 4-byte word, so the
//       expanded rvfi_insn == the raw IMEM word — no RVC expansion to model).
//   (e) on a committed store, rvfi_mem_wmask/addr/wdata reflect the write that
//       actually landed in memory (cross-checked against the SoC data memory).
//
// NEGATIVE CONTROL (proves each checker is load-bearing): +NEG=k deliberately
// corrupts exactly one observed field before the k-th checker so that checker
// MUST fire. With no +NEG the run is clean (RVFI: PASS); with +NEG=k it prints
// RVFI: FAIL. Restoring (dropping +NEG) returns to PASS.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_s_rvfi #(parameter bit CAP_TRAP = 1'b0);
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  mist_s_soc #(.CAP_TRAP(CAP_TRAP)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .fault_valid(), .fault_cause(), .fault_pc(), .fault_addr()
  );

  string  imem_file; integer i, errors = 0, checked = 0;
  integer neg = 0;    // negative-control selector (0 = off)

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    if ($value$plusargs("NEG=%d", neg)) ;  // optional negative-control selector
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[RVFI] Loading IMEM from: %s  (NEG=%0d)", imem_file, neg);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  // the RVFI port of the core, one cycle later: a store is in the memory then
  logic        v = 1'b0, trap;
  logic [63:0] order;
  logic [31:0] insn, rd_w, pc_r, pc_w, m_addr, m_wd;
  logic [4:0]  rd_a;
  logic [3:0]  m_rm, m_wm;
  always @(posedge clk) begin
    v <= dut.u_core.rvfi_valid && !rst; order <= dut.u_core.rvfi_order; insn <= dut.u_core.rvfi_insn; trap <= dut.u_core.rvfi_trap;
    rd_a <= dut.u_core.rvfi_rd_addr; rd_w <= dut.u_core.rvfi_rd_wdata; pc_r <= dut.u_core.rvfi_pc_rdata; pc_w <= dut.u_core.rvfi_pc_wdata;
    m_addr <= dut.u_core.rvfi_mem_addr; m_rm <= dut.u_core.rvfi_mem_rmask; m_wm <= dut.u_core.rvfi_mem_wmask; m_wd <= dut.u_core.rvfi_mem_wdata;
  end

  logic [63:0] expect_order = 64'd0;
  logic [31:0] prev_pc_wdata; logic have_prev = 1'b0;

  // expected instruction word at a byte-PC (smoke is all 4-byte instructions,
  // .text.init linked at IMEM base 0, so imem[pc>>2] is the encoded word).
  function [31:0] imem_word(input [31:0] byte_pc);
    imem_word = dut.imem[byte_pc[31:2]];
  endfunction

  // expected data word currently in the SoC memory at a word address.
  function [31:0] dram_word(input [31:0] word_addr);
    begin
      if (word_addr >= 32'h8000_0000 && word_addr < (32'h8000_0000 + 8192*4))
        dram_word = dut.dram[(word_addr - 32'h8000_0000) >> 2];
      else if (word_addr < 8192*4)
        dram_word = dut.imem[word_addr >> 2];
      else
        dram_word = (word_addr == 32'h2000_0000) ? dut.tohost : 32'h0;
    end
  endfunction

  task fail(input [511:0] msg);
    begin $display("[RVFI] FAIL: %0s (order %0d, pc %08x)", msg, order, pc_r);
          errors = errors + 1; end
  endtask

  always @(posedge clk) begin
    if (!rst && v) begin
      checked = checked + 1;

      // Snapshot observed values; the negative control perturbs exactly one.
      // NOTE: declarations must NOT use inline initializers here — an inline
      // "logic x = expr" in a procedural block initializes ONCE at time 0, not
      // per entry. Assign procedurally on every beat instead.
      begin : check_block
        logic [63:0] o_order;
        logic [4:0]  o_rd_a;
        logic [31:0] o_rd_w;
        logic [31:0] o_pc_r;
        logic [31:0] o_insn;
        logic [3:0]  o_wm;
        logic [31:0] o_wd;
        o_order = order;
        o_rd_a  = rd_a;
        o_rd_w  = rd_w;
        o_pc_r  = pc_r;
        o_insn  = insn;
        o_wm    = m_wm;
        o_wd    = m_wd;

        if (neg == 1) o_order = o_order + 64'd7;               // break (a)
        if (neg == 2 && o_rd_a == 5'd0) o_rd_w = 32'hDEAD_BEEF;// break (b)
        if (neg == 3 && have_prev)      o_pc_r = o_pc_r ^ 32'h4;// break (c)
        if (neg == 4) o_insn = ~o_insn;                        // break (d)
        if (neg == 5 && !trap && o_wm != 4'd0) o_wd = ~o_wd;   // break (e)

        // (a) order contiguous
        if (o_order !== expect_order) fail("order not contiguous");
        expect_order = o_order + 64'd1;

        // (b) x0 sink carries zero
        if (o_rd_a == 5'd0 && o_rd_w != 32'd0) fail("x0 wdata != 0");

        // (c) PC continuity (holds across traps by construction)
        if (have_prev && (o_pc_r !== prev_pc_wdata))
          fail("pc_rdata != prev pc_wdata");
        prev_pc_wdata = pc_w; have_prev = 1'b1;

        // (d) rvfi_insn matches the IMEM word at pc_rdata, and is not X
        if (^o_insn === 1'bx) fail("insn is X");
        else if (o_insn !== imem_word(o_pc_r)) fail("insn != IMEM[pc]");

        // (f) only loads and atomics read, only stores and atomics write
        if ((m_rm != 4'd0 && insn[6:0] != 7'h03 && insn[6:0] != 7'h2F && insn[6:0] != 7'h0B) ||
            (m_wm != 4'd0 && insn[6:0] != 7'h23 && insn[6:0] != 7'h2F && insn[6:0] != 7'h0B)) fail("memory mask of another instruction");

        // (e) committed store cross-check against SoC memory. A trapping beat
        // has wmask==0 (access suppressed) so it is correctly skipped here.
        if (!trap && o_wm != 4'd0) begin
          logic [31:0] cur;
          cur = dram_word(m_addr);
          for (i = 0; i < 4; i = i + 1) begin
            if (o_wm[i]) begin
              if (cur[8*i +: 8] !== o_wd[8*i +: 8])
                fail("store byte not reflected in memory");
            end
          end
        end
      end
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[RVFI] retires checked=%0d, errors=%0d, tohost=0x%08x", checked, errors, tohost);
      if (errors == 0 && tohost == 32'd1 && checked > 0) $display("RVFI: PASS");
      else $display("RVFI: FAIL");
      $finish;
    end
    if (cycle > 200000) begin $display("RVFI: FAIL (timeout)"); $finish; end
  end
endmodule
