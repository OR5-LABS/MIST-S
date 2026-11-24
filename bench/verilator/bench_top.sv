// =============================================================================
// bench_top.sv — Benchmark SoC wrapper for Verilator (MIST-S RV32IMAC).
//
// Wraps mist_s_core with:
//   • IMEM enlarged to 64 KB (16384 words) /* verilator public_flat_rw */
//   • DRAM enlarged to 64 KB (16384 words) at 0x8000_0000 /* verilator public_flat_rw */
//   • Hardware CLINT timer & insn counter (minstret @ 0x0200_BFF0, mtime @ 0x0200_BFF8)
//   • tohost mailbox at 0x2000_0000
//
// Address map:
//   IMEM   0x0000_0000 – 0x0000_FFFF  (64 KB)
//   CLINT  0x0200_0000 – 0x0200_FFFF  (minstret @ 0x0200_BFF0, mtime @ 0x0200_BFF8)
//   tohost 0x2000_0000
//   DRAM   0x8000_0000 – 0x8000_FFFF  (64 KB)
// =============================================================================
`include "three_sipp_esr_pkg.sv"

module bench_top
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 16384,   // 64 KB
  parameter int unsigned DRAM_WORDS = 16384,   // 64 KB
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000
)(
  input  logic clk,
  input  logic rst,
  // JTAG / dummy pins for interface compatibility
  input  logic tck,
  input  logic tms,
  input  logic tdi,
  output logic tdo,
  // Benchmark outputs
  output logic [XLEN-1:0] tohost,
  output logic            tohost_we,
  output logic            retire_valid,
  output logic [XLEN-1:0] retire_pc
);
  assign tdo = 1'b0;

  // ---- Memories (exposed for Verilator C++ loader) -------------------------
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1] /* verilator public_flat_rw */;
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1] /* verilator public_flat_rw */;

  // ---- Core wires ----------------------------------------------------------
  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  logic [XLEN-1:0] retire_instr, retire_rd_val;
  logic            retire_rd_we;
  logic [4:0]      retire_rd;

  mist_s_core u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val)
  );

  // ---- IMEM fetch decode ---------------------------------------------------
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  wire fetch_in_dram = (imem_addr >= DRAM_BASE) && (imem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] fetch_dram_idx =
        imem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  assign imem_rdata = fetch_in_dram ? dram[fetch_dram_idx] : imem[imem_idx];

  // ---- DMEM decode ---------------------------------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];

  // CLINT timer & instruction counters (0x0200_xxxx)
  wire in_clint = (dmem_addr >= 32'h0200_0000) && (dmem_addr < 32'h0201_0000);
  logic [63:0] mtime;
  logic [63:0] minstret;
  wire [31:0] clint_rdata =
        (dmem_addr[15:0] == 16'hBFF0) ? minstret[31:0]  :
        (dmem_addr[15:0] == 16'hBFF4) ? minstret[63:32] :
        (dmem_addr[15:0] == 16'hBFF8) ? mtime[31:0]     :
        (dmem_addr[15:0] == 16'hBFFC) ? mtime[63:32]    : 32'h0;

  assign dmem_rdata = in_dram  ? dram[dram_idx] :
                      in_clint ? clint_rdata :
                      in_imem  ? imem[imem_didx] : 32'h0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  wire [XLEN-1:0] cur_word = in_dram ? dram[dram_idx] : imem[imem_didx];
  wire [XLEN-1:0] merged_word = {
    dmem_be[3] ? dmem_wdata[31:24] : cur_word[31:24],
    dmem_be[2] ? dmem_wdata[23:16] : cur_word[23:16],
    dmem_be[1] ? dmem_wdata[15:8]  : cur_word[15:8],
    dmem_be[0] ? dmem_wdata[7:0]   : cur_word[7:0]
  };

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      mtime <= 64'd0;
      minstret <= 64'd0;
      tohost_r <= 32'h0;
    end else begin
      mtime <= mtime + 64'd1;
      if (retire_valid) minstret <= minstret + 64'd1;
    end
    if (dmem_we) begin
      if (in_dram)       dram[dram_idx]   <= merged_word;
      else if (in_imem)  imem[imem_didx]  <= merged_word;
      else if (dmem_addr == TOHOST_ADDR) begin
        tohost_r <= dmem_wdata;
        tohost_we_r <= 1'b1;
      end
    end
  end

endmodule
