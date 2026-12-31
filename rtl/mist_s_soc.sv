// ============================================================================
// mist_s_soc.sv — SoC with memories for the tests of MIST-S.
// Address map matches the family: IMEM @0, tohost @0x2000_0000, DRAM @0x8000_0000.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_s_soc
  import mist_es_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter logic [XLEN-1:0] RESET_PC    = 32'h0000_0000,
  parameter bit CAP_TRAP = 1'b1
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   tohost,
  output logic              tohost_we,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  output logic              fault_valid,
  output logic [3:0]        fault_cause,
  output logic [XLEN-1:0]   fault_pc,
  output logic [XLEN-1:0]   fault_addr
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            imem_en, dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  mist_s_core #(.RESET_PC(RESET_PC), .CAP_TRAP(CAP_TRAP)) u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_en(imem_en), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val),
    .fault_valid(fault_valid), .fault_cause(fault_cause), .fault_pc(fault_pc), .fault_addr(fault_addr),
    .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0), .mem_stall(1'b0),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done()
  );

  // Both memories are visible on both ports: programs can run from the data memory and change their own code.
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  wire fetch_in_dram = (imem_addr >= DRAM_BASE) && (imem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] fetch_dram_idx = imem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  always_ff @(posedge clk) if (imem_en) imem_rdata <= fetch_in_dram ? dram[fetch_dram_idx] : imem[imem_idx];     // synchronous read

  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx = dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];
  always_ff @(posedge clk) if (dmem_re) dmem_rdata <= in_dram ? dram[dram_idx] : in_imem ? imem[imem_didx] : 32'h0;

  function automatic logic [XLEN-1:0] merge_be(input logic [XLEN-1:0] cur);     // byte enables
    for (int i = 0; i < 4; i++) merge_be[8*i +: 8] = dmem_be[i] ? dmem_wdata[8*i +: 8] : cur[8*i +: 8];
  endfunction
  wire [XLEN-1:0] cur_dram = dram[dram_idx];
  wire [XLEN-1:0] cur_imem = imem[imem_didx];

  always_ff @(posedge clk) begin
    tohost_we <= 1'b0;
    if (rst) tohost <= '0;
    else if (dmem_we) begin
      if (in_dram)      dram[dram_idx]  <= merge_be(cur_dram);
      else if (in_imem) imem[imem_didx] <= merge_be(cur_imem);
      else if (dmem_addr == TOHOST_ADDR) begin tohost <= dmem_wdata; tohost_we <= 1'b1; end
    end
  end
endmodule
