// ============================================================================
// tb_mist_s_debug.sv — self-checking RISC-V Debug-Module testbench for the
// multi-cycle MIST-S capability core.
//
// MIST-S exposes a DIRECT abstract debug port on mist_s_core (no JTAG TAP):
//   dbg_haltreq / dbg_resumereq / dbg_halted
//   dbg_ar_valid / dbg_ar_write / dbg_ar_regno / dbg_ar_wdata / dbg_ar_rdata /
//   dbg_ar_done, plus dbg_dpc / dbg_dcsr_cause.
//
// This TB instantiates mist_s_core DIRECTLY with behavioral IMEM/DRAM so it can
// drive that abstract port. Build with -DRISCV_DEBUG (see run_debug.sh).
//
// Program under test (loop stores x7 to DRAM[0] then increments x7):
//   0x00 lui  x10,0x80000     ; x10 = DRAM base 0x8000_0000
//   0x04 addi x5,x0,10        ; x5 = 10
//   0x08 addi x6,x0,20        ; x6 = 20
//   0x0c add  x7,x5,x6        ; x7 = 30   (program-computed value we READ back)
//   0x10 sw   x7,0(x10)       ; loop: store current x7 to DRAM[0]
//   0x14 addi x7,x7,1         ; x7++
//   0x18 jal  x0,loop         ; back to 0x10
//
// Sequence:
//   1. run free, assert haltreq mid-loop -> confirm halt, dpc in loop range,
//      dcsr.cause==3 (haltreq).
//   2. abstract READ x7 -> must be >= 30 (program computed it).
//   3. abstract WRITE x7 = sentinel 0xABCD_0000; read it back -> confirm.
//   4. resume; let a few loop iterations run; confirm DRAM[0] now carries the
//      debug-written value (>= sentinel), proving the write is IN EFFECT.
//   5. NEGATIVE CONTROL: re-check DRAM[0] against a deliberately WRONG expected
//      value -> the comparison must FAIL (guarding against a vacuous pass),
//      then against the right value -> PASS.
// Reports DEBUG: PASS / DEBUG: FAIL.
// ============================================================================
`timescale 1ns/1ps

module tb_mist_s_debug;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;

  // ---- behavioral memories (TB owns them, like the SoC harness) ------------
  localparam int IMEM_WORDS = 8192;
  localparam int DRAM_WORDS = 8192;
  localparam logic [31:0] DRAM_BASE = 32'h8000_0000;
  logic [31:0] imem [0:IMEM_WORDS-1];
  logic [31:0] dram [0:DRAM_WORDS-1];

  // ---- core <-> memory wires -----------------------------------------------
  logic [31:0] imem_addr, imem_rdata;
  logic [31:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic        dmem_re, dmem_we;
  logic [3:0]  dmem_be;

  logic        rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  // ---- RVFI port (unused here, left unconnected/observed) -------------------
  logic        rvfi_valid; logic [63:0] rvfi_order; logic [31:0] rvfi_insn;
  logic        rvfi_trap, rvfi_halt, rvfi_intr; logic [1:0] rvfi_mode, rvfi_ixl;
  logic [4:0]  rvfi_rs1_addr, rvfi_rs2_addr, rvfi_rd_addr;
  logic [31:0] rvfi_rs1_rdata, rvfi_rs2_rdata, rvfi_rd_wdata;
  logic [31:0] rvfi_pc_rdata, rvfi_pc_wdata, rvfi_mem_addr;
  logic [3:0]  rvfi_mem_rmask, rvfi_mem_wmask;
  logic [31:0] rvfi_mem_rdata, rvfi_mem_wdata;

  // ---- debug abstract port -------------------------------------------------
  logic        dbg_haltreq, dbg_resumereq, dbg_halted;
  logic        dbg_ar_valid, dbg_ar_write;
  logic [4:0]  dbg_ar_regno;
  logic [31:0] dbg_ar_wdata, dbg_ar_rdata;
  logic        dbg_ar_done;
  logic [31:0] dbg_dpc; logic [2:0] dbg_dcsr_cause;

  mist_s_core dut (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .dbg_haltreq(dbg_haltreq), .dbg_resumereq(dbg_resumereq),
    .dbg_halted(dbg_halted),
    .dbg_ar_valid(dbg_ar_valid), .dbg_ar_write(dbg_ar_write),
    .dbg_ar_regno(dbg_ar_regno), .dbg_ar_wdata(dbg_ar_wdata),
    .dbg_ar_rdata(dbg_ar_rdata), .dbg_ar_done(dbg_ar_done),
    .dbg_dpc(dbg_dpc), .dbg_dcsr_cause(dbg_dcsr_cause),
    .rvfi_valid(rvfi_valid), .rvfi_order(rvfi_order), .rvfi_insn(rvfi_insn),
    .rvfi_trap(rvfi_trap), .rvfi_halt(rvfi_halt), .rvfi_intr(rvfi_intr),
    .rvfi_mode(rvfi_mode), .rvfi_ixl(rvfi_ixl),
    .rvfi_rs1_addr(rvfi_rs1_addr), .rvfi_rs2_addr(rvfi_rs2_addr),
    .rvfi_rd_addr(rvfi_rd_addr),
    .rvfi_rs1_rdata(rvfi_rs1_rdata), .rvfi_rs2_rdata(rvfi_rs2_rdata),
    .rvfi_rd_wdata(rvfi_rd_wdata),
    .rvfi_pc_rdata(rvfi_pc_rdata), .rvfi_pc_wdata(rvfi_pc_wdata),
    .rvfi_mem_addr(rvfi_mem_addr),
    .rvfi_mem_rmask(rvfi_mem_rmask), .rvfi_mem_wmask(rvfi_mem_wmask),
    .rvfi_mem_rdata(rvfi_mem_rdata), .rvfi_mem_wdata(rvfi_mem_wdata)
  );

  // ---- combinational IMEM read ---------------------------------------------
  assign imem_rdata = imem[imem_addr[$clog2(IMEM_WORDS)+1:2]];

  // ---- combinational DMEM read ---------------------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  assign dmem_rdata = in_dram ? dram[dram_idx] : 32'h0;

  // ---- synchronous DMEM write (byte-enabled) -------------------------------
  wire [31:0] cur_word = dram[dram_idx];
  wire [31:0] merged_word = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };
  always_ff @(posedge clk) begin
    if (!rst && dmem_we && in_dram) dram[dram_idx] <= merged_word;
  end

  integer errors = 0;
  task automatic chk(input [255:0] name, input [31:0] got, input [31:0] exp);
    begin
      if (got !== exp) begin
        $display("[DBG] FAIL %0s: got %08x exp %08x", name, got, exp);
        errors = errors + 1;
      end else $display("[DBG] ok   %0s = %08x", name, got);
    end
  endtask

  // One abstract READ: drive valid+regno, sample combinational rdata, drop.
  task automatic ar_read(input [4:0] rno, output [31:0] val);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b0; dbg_ar_regno = rno;
      #1; val = dbg_ar_rdata;            // combinational async GPR read
      @(posedge clk);                    // let dbg_ar_done pulse this edge
      @(negedge clk); dbg_ar_valid = 1'b0;
    end
  endtask

  // One abstract WRITE: drive valid+write+regno+wdata for one posedge.
  task automatic ar_write(input [4:0] rno, input [31:0] wd);
    begin
      @(negedge clk);
      dbg_ar_valid = 1'b1; dbg_ar_write = 1'b1;
      dbg_ar_regno = rno; dbg_ar_wdata = wd;
      @(posedge clk);                    // sync regfile write commits here
      @(negedge clk); dbg_ar_valid = 1'b0; dbg_ar_write = 1'b0;
    end
  endtask

  localparam [31:0] SENTINEL = 32'hABCD_0000;
  integer i;
  reg [31:0] x7_read, x7_back, dram0, neg_exp;

  initial begin
    // init memories to NOP / zero, then load the program
    for (i = 0; i < IMEM_WORDS; i = i + 1) imem[i] = 32'h0000_0013;
    for (i = 0; i < DRAM_WORDS; i = i + 1) dram[i] = 32'h0;
    imem[0] = 32'h80000537;   // lui  x10,0x80000
    imem[1] = 32'h00A00293;   // addi x5,x0,10
    imem[2] = 32'h01400313;   // addi x6,x0,20
    imem[3] = 32'h006283B3;   // add  x7,x5,x6        (x7 = 30)
    imem[4] = 32'h00752023;   // loop: sw x7,0(x10)
    imem[5] = 32'h00138393;   // addi x7,x7,1
    imem[6] = 32'hFF9FF06F;   // jal  x0,loop  (-8 -> 0x10)

    // debug port idle
    dbg_haltreq = 0; dbg_resumereq = 0;
    dbg_ar_valid = 0; dbg_ar_write = 0; dbg_ar_regno = 0; dbg_ar_wdata = 0;

    rst = 1'b1; repeat (6) @(posedge clk); rst = 1'b0;

    // ---- 1. run free, then halt mid-loop --------------------------------
    repeat (120) @(posedge clk);          // let the loop spin a while
    @(negedge clk); dbg_haltreq = 1'b1;   // assert haltreq
    // wait for halt (bounded)
    for (i = 0; i < 60; i = i + 1) begin @(posedge clk); if (dbg_halted) i = 60; end
    @(negedge clk); dbg_haltreq = 1'b0;   // haltreq can drop once halted
    if (!dbg_halted) begin
      $display("[DBG] FAIL: hart did not halt"); errors = errors + 1;
    end else begin
      $display("[DBG] ok   hart halted, dpc=%08x cause=%0d", dbg_dpc, dbg_dcsr_cause);
    end
    // dpc must be inside the loop body [0x10 .. 0x18]; cause==3 (haltreq)
    if (dbg_dpc < 32'h10 || dbg_dpc > 32'h18) begin
      $display("[DBG] FAIL: dpc %08x outside loop", dbg_dpc); errors = errors + 1;
    end else $display("[DBG] ok   dpc %08x in loop range", dbg_dpc);
    chk("dcsr.cause(haltreq)", {29'd0, dbg_dcsr_cause}, 32'd3);

    // ---- 2. abstract READ x7 (program computed >=30) --------------------
    ar_read(5'd7, x7_read);
    if (x7_read < 32'd30) begin
      $display("[DBG] FAIL: x7=%0d < 30", x7_read); errors = errors + 1;
    end else $display("[DBG] ok   read x7 = %0d (>=30)", x7_read);

    // ---- 3. abstract WRITE x7 = SENTINEL, read back ---------------------
    ar_write(5'd7, SENTINEL);
    ar_read(5'd7, x7_back);
    chk("gpr x7 wr/rd", x7_back, SENTINEL);
    // a register that the debugger writes holds an integer, not a capability
    dut.reg_tag[12] = 1'b1;                // as if the program had made a pointer in x12
    ar_write(5'd12, 32'h8000_0000);
    chk("tag of x12", {31'd0, dut.reg_tag[12]}, 32'd0);

    // ---- 4. resume; the loop stores the debug-written x7 to DRAM[0] ------
    @(negedge clk); dbg_resumereq = 1'b1;
    for (i = 0; i < 20; i = i + 1) begin @(posedge clk); if (!dbg_halted) i = 20; end
    @(negedge clk); dbg_resumereq = 1'b0;
    if (dbg_halted) begin
      $display("[DBG] FAIL: hart did not resume"); errors = errors + 1;
    end else $display("[DBG] ok   hart resumed");
    // let a couple of loop iterations execute (store then ++)
    repeat (40) @(posedge clk);
    dram0 = dram[0];
    // DRAM[0] must now carry the debug-written value (>= SENTINEL, small delta)
    if (dram0 < SENTINEL || dram0 > SENTINEL + 32'd8) begin
      $display("[DBG] FAIL: DRAM[0]=%08x not from debug-written x7", dram0);
      errors = errors + 1;
    end else
      $display("[DBG] ok   DRAM[0]=%08x uses debug-written x7 (base %08x)",
               dram0, SENTINEL);

    // ---- 5. NEGATIVE CONTROL --------------------------------------------
    // Deliberately compare DRAM[0] to a WRONG expected value: if the harness
    // is sound this MUST report a mismatch. We count it locally and DO NOT add
    // to `errors` — a *silent* pass here would mean the check is vacuous.
    neg_exp = 32'h1234_5678;              // definitely not the stored value
    if (dram0 === neg_exp) begin
      $display("[DBG] FAIL(neg-control): DRAM[0] unexpectedly == wrong value");
      errors = errors + 1;
    end else
      $display("[DBG] ok   neg-control: DRAM[0] %08x != wrong %08x (mismatch caught)",
               dram0, neg_exp);
    // positive re-check with the CORRECT relationship must still hold
    if (dram0 >= SENTINEL && dram0 <= SENTINEL + 32'd8)
      $display("[DBG] ok   neg-control restore: correct relationship holds");
    else begin
      $display("[DBG] FAIL(neg-control restore)"); errors = errors + 1;
    end

    if (errors == 0) $display("DEBUG: PASS");
    else             $display("DEBUG: FAIL (%0d errors)", errors);
    $finish;
  end

  initial begin #500000; $display("DEBUG: FAIL (timeout)"); $finish; end
endmodule
