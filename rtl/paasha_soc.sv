// ============================================================================
// paasha_soc.sv — Compatibility wrapper for mist_s_soc
// ============================================================================
`include "gandiva_pkg.sv"
`include "mist_s_soc.sv"

module paasha_soc
  import gandiva_pkg::*;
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
  output logic [XLEN-1:0]   retire_rd_val
);
  mist_s_soc #(
    .IMEM_WORDS(IMEM_WORDS),
    .DRAM_WORDS(DRAM_WORDS),
    .TOHOST_ADDR(TOHOST_ADDR),
    .DRAM_BASE(DRAM_BASE)
  ) u_mist_s_soc (
    .*
  );
endmodule
