// ============================================================================
// mist_s_soc.sv — MIST-S: a capability-security SoC built around mist_s_core.
//
// MIST-S is a CAPABILITY-SECURITY processor core. The capability lives
// INSIDE the core as an architectural {base,length} register, and EVERY load /
// store is bounds-checked in the core's MEM stage. An out-of-bounds access is
// suppressed and raises a precise capability-fault trap. custom-0 instructions
// install / query the capability (see mist_s_core.sv header).
//
// This SoC is a clean simulation harness: instruction RAM, data RAM, and a tohost
// mailbox. All the capability enforcement is in-pipeline, not memory-mapped.
//
// Address map:  IMEM @0 · tohost @0x2000_0000 · DRAM @0x8000_0000.
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_s_soc
  import three_sipp_esr_pkg::*;
#(
  parameter int unsigned IMEM_WORDS = 8192,
  parameter int unsigned DRAM_WORDS = 8192,
  parameter logic [XLEN-1:0] TOHOST_ADDR = 32'h2000_0000,
  parameter logic [XLEN-1:0] DRAM_BASE   = 32'h8000_0000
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
  output logic              fault_valid,     // see mist_s_core.sv
  output logic [3:0]        fault_cause,
  output logic [XLEN-1:0]   fault_pc,
  output logic [XLEN-1:0]   fault_addr
);
  logic [XLEN-1:0] imem [0:IMEM_WORDS-1];
  logic [XLEN-1:0] dram [0:DRAM_WORDS-1];

  logic [XLEN-1:0] imem_addr, imem_rdata;
  logic [XLEN-1:0] dmem_addr, dmem_wdata, dmem_rdata;
  logic            dmem_re, dmem_we;
  logic [3:0]      dmem_be;

  // ---- DISTINCT capability-security core -----------------------------------
  mist_s_core u_core (
    .clk(clk), .rst(rst),
    .imem_addr(imem_addr), .imem_rdata(imem_rdata),
    .dmem_addr(dmem_addr), .dmem_re(dmem_re), .dmem_we(dmem_we),
    .dmem_be(dmem_be), .dmem_wdata(dmem_wdata), .dmem_rdata(dmem_rdata),
    .retire_valid(retire_valid), .retire_pc(retire_pc),
    .retire_instr(retire_instr), .retire_rd_we(retire_rd_we),
    .retire_rd(retire_rd), .retire_rd_val(retire_rd_val),
    .fault_valid(fault_valid), .fault_cause(fault_cause), .fault_pc(fault_pc), .fault_addr(fault_addr)
  );

  // ---- instruction fetch decode --------------------------------------------
  // The fetch address is a full 32-bit address, so it has to be DECODED, not
  // just truncated: indexing imem[] with imem_addr[14:2] alone would silently
  // alias a fetch from the DRAM window back into IMEM (a jump to 0x8000_0000
  // would fetch IMEM[0]). Fetch therefore sees the same two RAMs the data port
  // does, which is also what lets code execute out of DRAM.
  wire [$clog2(IMEM_WORDS)-1:0] imem_idx = imem_addr[$clog2(IMEM_WORDS)+1:2];
  wire fetch_in_dram = (imem_addr >= DRAM_BASE) && (imem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] fetch_dram_idx =
        imem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  assign imem_rdata = fetch_in_dram ? dram[fetch_dram_idx] : imem[imem_idx];

  // ---- data memory decode --------------------------------------------------
  wire in_dram = (dmem_addr >= DRAM_BASE) && (dmem_addr < DRAM_BASE + DRAM_WORDS*4);
  wire [$clog2(DRAM_WORDS)-1:0] dram_idx =
        dmem_addr[$clog2(DRAM_WORDS)+1:2] - DRAM_BASE[$clog2(DRAM_WORDS)+1:2];
  wire in_imem = (dmem_addr < IMEM_WORDS*4);
  wire [$clog2(IMEM_WORDS)-1:0] imem_didx = dmem_addr[$clog2(IMEM_WORDS)+1:2];

  assign dmem_rdata = in_dram ? dram[dram_idx]
                    : in_imem ? imem[imem_didx] : 32'h0;

  logic            tohost_we_r;
  logic [XLEN-1:0] tohost_r;
  assign tohost    = tohost_r;
  assign tohost_we = tohost_we_r;

  // byte-enable merge of the store data over the word currently held
  function automatic logic [XLEN-1:0] merge_be(input logic [XLEN-1:0] cur);
    merge_be = {
      dmem_be[3] ? dmem_wdata[31:24] : cur[31:24],
      dmem_be[2] ? dmem_wdata[23:16] : cur[23:16],
      dmem_be[1] ? dmem_wdata[15:8]  : cur[15:8],
      dmem_be[0] ? dmem_wdata[7:0]   : cur[7:0]
    };
  endfunction

  wire [XLEN-1:0] cur_dram = dram[dram_idx];
  wire [XLEN-1:0] cur_imem = imem[imem_didx];

  always_ff @(posedge clk) begin
    tohost_we_r <= 1'b0;
    if (rst) begin
      tohost_r <= 32'h0;
    end else if (dmem_we) begin
      if (in_dram) dram[dram_idx] <= merge_be(cur_dram);
      // The data port READS the IMEM region (see dmem_rdata above), so it must
      // WRITE it too: this is one unified RAM seen through two ports, and a
      // store that lands here used to be silently swallowed. Making it stick
      // also lets self-modifying code (Zifencei) work, since the fetch port
      // reads the same array combinationally.
      else if (in_imem) imem[imem_didx] <= merge_be(cur_imem);
      else if (dmem_addr == TOHOST_ADDR) begin
        tohost_r <= dmem_wdata; tohost_we_r <= 1'b1;
      end
    end
  end
endmodule
