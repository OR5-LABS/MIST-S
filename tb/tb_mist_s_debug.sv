// ============================================================================
// tb_mist_s_debug.sv — self-checking RISC-V Debug-Module testbench for the
// multi-cycle MIST-S core.  See run_debug.sh.
//   run            (add +NEG=1 for the negative control)
//
// MIST-S exposes a DIRECT Debug-Module abstract interface (dbg_haltreq /
// dbg_resumereq / dbg_ar_* — no on-core JTAG TAP), so this TB drives those
// ports directly rather than bit-banging a scan chain.  It exercises the full
// minimal-but-real DM contract on a REAL running program:
//   1. HALT      : assert haltreq -> core enters debug mode at a fetch
//                  boundary, saves pc->dpc (checked sane), sets dcsr.cause=3.
//   2. GPR READ  : while halted, abstract-read x5 (a counter the program was
//                  incrementing) and confirm it is nonzero / in range.
//   3. GPR WRITE : abstract-write a fresh MAGIC value into x5, and set the
//                  loop-exit flag x6, then read x5 back and confirm the write.
//   4. RESUME    : deassert haltreq, pulse resumereq -> pc<-dpc, the program
//                  continues, breaks out of the spin loop, and STORES x5 to
//                  DRAM.  The stored word must equal the debug-written MAGIC,
//                  proving the debug write is truly in effect after resume.
//   5. EBREAK->DEBUG: with dcsr.ebreakm set, an EBREAK re-enters debug mode
//                  (cause=1) instead of trapping — checked as a bonus.
//
// NEGATIVE CONTROL (+NEG=1): skip the x5 debug write.  The program then stores
// its own (small) counter value instead of MAGIC, so the MAGIC check MUST fail
// -> proves the store check is load-bearing.
//
// Reports DEBUG: PASS / DEBUG: FAIL.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_s_debug #(parameter bit CAP_TRAP = 1'b0);
  localparam int XLEN = 32;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- inline memory model (word-addressed) --------------------------------
  localparam int IMEM_WORDS = 4096;
  localparam int DRAM_WORDS  = 4096;
  localparam logic [31:0] DRAM_BASE = 32'h8000_0000;
  logic [31:0] imem [0:IMEM_WORDS-1];
  logic [31:0] dram [0:DRAM_WORDS-1];

  // ---- core <-> memory nets ------------------------------------------------
  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        imem_en, dmem_re, dmem_we;
  logic [3:0]  dmem_be;
  logic        rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  // ---- debug-module ports (direct) -----------------------------------------
  logic              dbg_haltreq, dbg_resumereq, dbg_halted;
  logic              dbg_ar_valid, dbg_ar_write, dbg_ar_csr;
  logic [11:0]       dbg_ar_regno;
  logic [31:0]       dbg_ar_wdata, dbg_ar_rdata;
  logic              dbg_ar_done;

  mist_s_core #(.CAP_TRAP(CAP_TRAP)) dut (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_en(imem_en), .imem_rdata(imem_rdata),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq),
    .dbg_halted(dbg_halted),
    .dbg_ar_valid(dbg_ar_valid), .dbg_ar_write(dbg_ar_write),
    .dbg_ar_csr(dbg_ar_csr), .dbg_ar_regno(dbg_ar_regno),
    .dbg_ar_wdata(dbg_ar_wdata), .dbg_ar_rdata(dbg_ar_rdata),
    .dbg_ar_done(dbg_ar_done),
    .fault_valid(), .fault_cause(), .fault_pc(), .fault_addr()
  );

  // imem read (synchronous, word-aligned)
  always_ff @(posedge clk) if (imem_en) imem_rdata <= imem[imem_addr[$clog2(IMEM_WORDS)+1:2]];

  // dmem read (synchronous): DRAM window, else IMEM window
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  always_ff @(posedge clk) if (dmem_re) dmem_rdata <= in_dram ? dram[dram_idx] :
                      in_imem ? imem[dmem_addr[$clog2(IMEM_WORDS)+1:2]] : 32'h0;

  // dmem write (synchronous, byte-masked into DRAM)
  wire [31:0] cur_word = dram[dram_idx];
  wire [31:0] merged = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };
  always_ff @(posedge clk)
    if (dmem_we && in_dram) dram[dram_idx] <= merged;

  // ---------------------------------------------------------------------------
  // Abstract-command helpers (drive the direct DM interface).
  // A request is a single-cycle dbg_ar_valid pulse; the core pulses dbg_ar_done
  // the same/next cycle.  We wait for done, latch rdata, then drop valid.
  // ---------------------------------------------------------------------------
  integer errors = 0;

  task automatic ar_read(input [11:0] regno, input bit is_csr, output [31:0] data);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b0; dbg_ar_csr = is_csr;
      dbg_ar_regno = regno; dbg_ar_wdata = 32'h0;
      // wait for completion pulse
      @(posedge clk);
      while (!dbg_ar_done) @(posedge clk);
      data = dbg_ar_rdata;
      @(negedge clk);
      dbg_ar_valid = 1'b0;
      @(posedge clk);            // let busy clear
    end
  endtask

  task automatic ar_write(input [11:0] regno, input bit is_csr, input [31:0] data);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b1; dbg_ar_csr = is_csr;
      dbg_ar_regno = regno; dbg_ar_wdata = data;
      @(posedge clk);
      while (!dbg_ar_done) @(posedge clk);
      @(negedge clk);
      dbg_ar_valid = 1'b0;
      @(posedge clk);
    end
  endtask

  task automatic check(input [255:0] name, input [31:0] got, input [31:0] exp);
    begin
      if (got !== exp) begin
        $display("[DBG] FAIL %0s: got %08x exp %08x", name, got, exp);
        errors = errors + 1;
      end else $display("[DBG] ok   %0s = %08x", name, got);
    end
  endtask

  // ---- test-program constants ----------------------------------------------
  localparam [31:0] MAGIC     = 32'h0000_0BEE;  // debug-written x5 value
  localparam [31:0] STORE_OFF = 32'h0000_0040;  // DRAM offset for the store (x8 base)
  integer i, neg = 0;
  reg [31:0] x5v, dpcv, dcsrv, memv, x5_after;
  reg [31:0] v;
  integer halted_ok;

  // ============================================================================
  // Test program (hand-assembled, byte PC shown).
  //   x5 : loop counter the debugger inspects AND overwrites (proves live GPR
  //        read + write on a running program's register).
  //   x6 : spin-loop exit flag; the debugger sets it to 1 to break the loop.
  //   x9 : the value STORED to memory after resume.  The loop never touches x9,
  //        so the stored word is EXACTLY the debug-written value regardless of
  //        which instruction the halt landed on — a clean, timing-independent
  //        observation that the debug write is in effect after resume.
  //   x8 : store base pointer (DRAM_BASE + STORE_OFF).
  //
  //   00: lui  x8, 0x80000        ; x8 = 0x8000_0000
  //   04: addi x8, x8, 0x040      ; x8 = DRAM_BASE + 0x40   (store address)
  //   08: addi x5, x0, 0          ; x5 = 0   (counter)
  //   0C: addi x6, x0, 0          ; x6 = 0   (loop-exit flag; DM sets it to 1)
  //  loop:
  //   10: addi x5, x5, 1          ; x5++     (halt lands around here)
  //   14: beq  x6, x0, loop       ; while (x6 == 0) spin   (offset -4 -> 0x10)
  //   18: sw   x9, 0(x8)          ; DRAM[x8] = x9   (x9 = debug-written MAGIC)
  //   1C: ebreak                  ; re-enter debug (dcsr.ebreakm) OR trap
  //   20: jal  x0, 0              ; spin (only reached if ebreak traps away)
  // ============================================================================
  task automatic load_program;
    begin
      for (i = 0; i < IMEM_WORDS; i = i + 1) imem[i] = 32'h0000_0013; // NOP
      for (i = 0; i < DRAM_WORDS;  i = i + 1) dram[i]  = 32'h0;
      imem[0] = 32'h80000437;   // lui  x8, 0x80000
      imem[1] = 32'h04040413;   // addi x8, x8, 0x40
      imem[2] = 32'h00000293;   // addi x5, x0, 0
      imem[3] = 32'h00000313;   // addi x6, x0, 0
      imem[4] = 32'h00128293;   // loop: addi x5, x5, 1
      imem[5] = 32'hFE030EE3;   // beq  x6, x0, loop   (branch -4 to 0x10)
      imem[6] = 32'h00942023;   // sw   x9, 0(x8)
      imem[7] = 32'h00100073;   // ebreak
      imem[8] = 32'h0000006F;   // jal  x0, 0  (self-loop)
    end
  endtask

  initial begin
    if ($value$plusargs("NEG=%d", neg)) $display("[DBG] NEG mode = %0d", neg);
    dbg_haltreq = 1'b0; dbg_resumereq = 1'b0;
    dbg_ar_valid = 1'b0; dbg_ar_write = 1'b0; dbg_ar_csr = 1'b0;
    dbg_ar_regno = 12'h0; dbg_ar_wdata = 32'h0;
    load_program;

    rst = 1'b1; repeat (6) @(posedge clk); rst = 1'b0;

    // let the program spin in the loop a bit so x5 has counted up
    repeat (60) @(posedge clk);

    // ---- 1. HALT ------------------------------------------------------------
    @(negedge clk); dbg_haltreq = 1'b1;
    halted_ok = 0;
    for (i = 0; i < 200; i = i + 1) begin
      @(posedge clk);
      if (dbg_halted) begin halted_ok = 1; i = 200; end
    end
    if (!halted_ok) begin
      $display("[DBG] FAIL: core did not halt on haltreq"); errors = errors + 1;
    end else $display("[DBG] ok   core halted (dbg_halted asserted)");

    // dpc must point inside the loop (0x10 or 0x14 region), i.e. small & sane.
    ar_read(12'h7b1, 1'b1, dpcv);     // dpc
    if (dpcv > 32'h20) begin
      $display("[DBG] FAIL: dpc=%08x out of program range", dpcv); errors = errors + 1;
    end else $display("[DBG] ok   dpc = %08x (in range)", dpcv);

    // dcsr.cause must be 3 (haltreq).  dcsr layout: cause in bits[8:6].
    ar_read(12'h7b0, 1'b1, dcsrv);    // dcsr
    check("dcsr.cause(haltreq)", (dcsrv >> 6) & 32'h7, 32'd3);

    // ---- 2. GPR READ (x5 counter) ------------------------------------------
    ar_read(12'd5, 1'b0, x5v);        // read x5
    if (x5v == 32'd0) begin
      $display("[DBG] FAIL: x5 counter is 0 (expected progress)"); errors = errors + 1;
    end else $display("[DBG] ok   x5 (counter at halt) = %0d", x5v);

    // ---- 3. GPR WRITE --------------------------------------------------------
    //   (a) x5 <- MAGIC and read back  -> proves abstract WRITE hits a live GPR.
    //   (b) x9 <- MAGIC                -> the post-resume store observable (the
    //       loop never touches x9, so DRAM[x8] will be EXACTLY MAGIC).
    //   (c) x6 <- 1                    -> break the spin loop on resume.
    // NEGATIVE CONTROL: skip the x9 write, so x9 stays 0 and the stored word is
    // NOT MAGIC -> the store check MUST fail.
    ar_write(12'd5, 1'b0, MAGIC);       // x5 = MAGIC (live-counter overwrite)
    ar_read (12'd5, 1'b0, v);
    check("x5 readback after write", v, MAGIC);

    if (neg == 0) begin
      ar_write(12'd9, 1'b0, MAGIC);     // x9 = MAGIC  (stored after resume)
    end else begin
      $display("[DBG] NEG: skipping x9 debug write (x9 stays 0)");
    end
    ar_write(12'd6, 1'b0, 32'd1);       // x6 = 1  (break the spin on resume)

    // a register that the debugger writes holds an integer, not a pointer; another one keeps its mark
    @(negedge clk); dut.u_cap.marks = 32'h0000_3000;       // as if the program had made pointers in x12 and x13
    ar_write(12'd12, 1'b0, 32'h8000_0000);
    @(posedge clk);
    check("marks after a write of x12", dut.u_cap.marks, 32'h0000_2000);

    // enable dcsr.ebreakm (bit 15) so the program's trailing EBREAK re-enters
    // debug mode (cause=1) instead of trapping — exercised in step 5.
    ar_write(12'h7b0, 1'b1, 32'h0000_8000);   // dcsr.ebreakm = 1

    // ---- 4. RESUME ----------------------------------------------------------
    @(negedge clk); dbg_haltreq = 1'b0;         // deassert level haltreq first
    @(negedge clk); dbg_resumereq = 1'b1;       // pulse resume
    @(posedge clk); @(negedge clk); dbg_resumereq = 1'b0;

    // wait for the store to land: program exits loop, does sw x9,0(x8), ebreak.
    for (i = 0; i < 400; i = i + 1) @(posedge clk);

    // Load-bearing check: the SAME assertion runs in both modes.  In the normal
    // run x9 was debug-written to MAGIC, so the store equals MAGIC and this
    // passes.  Under +NEG=1 the x9 write was skipped (x9==0), so this exact
    // assertion FAILS — proving the store check actually detects a missing debug
    // write (a debug write that silently did nothing would slip past otherwise).
    memv = dram[(STORE_OFF) >> 2];
    check("DRAM[x8] == debug-written x9", memv, MAGIC);
    if (neg != 0)
      $display("[DBG] (NEG) the store check above is EXPECTED to fail -> DEBUG: FAIL");

    // ---- 5. EBREAK -> DEBUG -------------------------------------------------
    // After the store the program hits EBREAK at 0x1C. dcsr.ebreakm is set, so
    // the core must re-enter debug mode with dcsr.cause==1 and park (dpc=0x1C).
    if (!dbg_halted) begin
      $display("[DBG] FAIL: core did not re-halt on EBREAK (ebreakm set)");
      errors = errors + 1;
    end else begin
      $display("[DBG] ok   core re-halted via EBREAK (dbg_halted asserted)");
      ar_read(12'h7b0, 1'b1, dcsrv);
      check("dcsr.cause(ebreak)", (dcsrv >> 6) & 32'h7, 32'd1);
      ar_read(12'h7b1, 1'b1, dpcv);          // dpc should be the EBREAK's PC 0x1C
      check("dpc(ebreak)", dpcv, 32'h0000_001C);
    end

    if (errors == 0) $display("DEBUG: PASS");
    else             $display("DEBUG: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin #2000000; $display("DEBUG: FAIL (timeout)"); $finish; end
endmodule
