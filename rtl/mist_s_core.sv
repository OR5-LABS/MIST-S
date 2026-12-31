// ============================================================================
// mist_s_core.sv — RV32IMAC with bounds checking of every data access: the MIST-ES core (fast
// version with atomics, shared/mist_es/rtl, CAP=1) and the capability unit mist_s_cap.sv.
//
// An access outside the bounds reads and writes nothing and changes no register. Then
//   CAP_TRAP=1  (default) the core takes an exception: mcause 24 (the first code for custom use), mtval = address;
//   CAP_TRAP=0  the program goes on with the next instruction.
// Illegal instructions, misaligned atomics, ECALL and EBREAK are exceptions in both cases. The fault
// outputs report each of them, and each refused access, for one clock cycle.
//
// Memories are synchronous: a cycle with imem_en or dmem_re = 1 presents an address,
// the data is used in the next cycle. dmem_we writes at the end of its cycle.
// mem_stall = 1: the memory has not finished what was presented before; the core
// waits and takes read data in the first cycle with mem_stall = 0.
// ============================================================================
`include "mist_es_pkg.sv"

module mist_s_core
  import mist_es_pkg::*;
#(
  parameter logic [XLEN-1:0] RESET_PC = 32'h0000_0000,
  parameter bit              CAP_TRAP = 1'b1
)(
  input  logic              clk,
  input  logic              rst,
  output logic [XLEN-1:0]   imem_addr,
  output logic              imem_en,
  input  logic [XLEN-1:0]   imem_rdata,
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,
  input  logic              irq_timer, irq_soft, irq_ext,      // tie 0 if unused
  input  logic              mem_stall,
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  output logic              fault_valid,    // an instruction was not executed
  output logic [3:0]        fault_cause,    // 12 bounds or mark, 2 illegal, 3 EBREAK, 4 / 6 misaligned atomic, 11 ECALL
  output logic [XLEN-1:0]   fault_pc,
  output logic [XLEN-1:0]   fault_addr,     // data address; for cause 2 the instruction
  // debug port: see mist_es_core.sv (tie the inputs to 0 without a debug module)
  input  logic              dbg_haltreq, dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid, dbg_ar_write, dbg_ar_csr,
  input  logic [11:0]       dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done
`ifdef RISCV_FORMAL
  ,
  // RISC-V Formal Interface (riscv-formal). Sampled when rvfi_valid=1. It has the
  // signals that riscv-formal needs; the test benches use it as a trace.
  // Enabled only under -DRISCV_FORMAL (no synthesis cost).
  output logic              rvfi_valid,
  output logic [63:0]       rvfi_order,
  output logic [31:0]       rvfi_insn,
  output logic              rvfi_trap,
  output logic              rvfi_halt,
  output logic              rvfi_intr,
  output logic [1:0]        rvfi_mode,
  output logic [1:0]        rvfi_ixl,
  output logic [4:0]        rvfi_rs1_addr,
  output logic [4:0]        rvfi_rs2_addr,
  output logic [XLEN-1:0]   rvfi_rs1_rdata,
  output logic [XLEN-1:0]   rvfi_rs2_rdata,
  output logic [4:0]        rvfi_rd_addr,
  output logic [XLEN-1:0]   rvfi_rd_wdata,
  output logic [XLEN-1:0]   rvfi_pc_rdata,
  output logic [XLEN-1:0]   rvfi_pc_wdata,
  output logic [XLEN-1:0]   rvfi_mem_addr,
  output logic [3:0]        rvfi_mem_rmask,
  output logic [3:0]        rvfi_mem_wmask,
  output logic [XLEN-1:0]   rvfi_mem_rdata,
  output logic [XLEN-1:0]   rvfi_mem_wdata
`endif
);
  wire        u_active, u_done, u_trap, u_refuse, u_rd_we, u_re, u_we, a_deny, w_we;
  wire [31:0] u_instr, u_rs1, u_rs2, u_rd_val, a_addr;
  wire [1:0]  a_size;
  wire [4:0]  w_rd;

  mist_es_core #(.RESET_PC(RESET_PC), .SECURE(1'b0), .ATOMIC(1'b1), .VEC(1'b1), .VS(1'b0), .CAP(1'b1), .CAP_TRAP(CAP_TRAP)) u_core (
    .clk, .rst, .imem_addr, .imem_en, .imem_rdata, .dmem_addr, .dmem_re, .dmem_we, .dmem_be, .dmem_wdata, .dmem_rdata,
    .irq_timer, .irq_soft, .irq_ext, .mem_stall,
    .retire_valid, .retire_pc, .retire_instr, .retire_rd_we, .retire_rd, .retire_rd_val, .wr_we(w_we), .wr_rd(w_rd), .wr_val(),
    .dbg_haltreq, .dbg_resumereq, .dbg_halted, .dbg_ar_valid, .dbg_ar_write, .dbg_ar_csr, .dbg_ar_regno, .dbg_ar_wdata, .dbg_ar_rdata, .dbg_ar_done,
    .vec_active(u_active), .vec_instr(u_instr), .vec_rs1(u_rs1), .vec_rs2(u_rs2), .vec_vs_off(),
    .vec_done(u_done), .vec_trap(u_trap), .vec_refuse(u_refuse), .vec_cause(4'd2), .vec_rd_we(u_rd_we), .vec_rd_val(u_rd_val), .vec_dirty(1'b0),
    .vec_addr(a_addr), .vec_re(u_re), .vec_we(u_we), .vec_wdata(u_rs2),
    .acc_addr(a_addr), .acc_size(a_size), .acc_deny(a_deny), .fault_valid, .fault_cause, .fault_pc, .fault_addr
`ifdef RISCV_FORMAL
    , .rvfi_valid, .rvfi_order, .rvfi_insn, .rvfi_trap, .rvfi_halt, .rvfi_intr, .rvfi_mode, .rvfi_ixl, .rvfi_rs1_addr, .rvfi_rs2_addr, .rvfi_rs1_rdata, .rvfi_rs2_rdata, .rvfi_rd_addr, .rvfi_rd_wdata, .rvfi_pc_rdata, .rvfi_pc_wdata, .rvfi_mem_addr, .rvfi_mem_rmask, .rvfi_mem_wmask, .rvfi_mem_rdata, .rvfi_mem_wdata
`endif
  );

  mist_s_cap u_cap (
    .clk, .rst, .addr(a_addr), .size(a_size), .deny(a_deny), .active(u_active), .instr(u_instr), .rs1_val(u_rs1), .rs2_val(u_rs2),
    .done(u_done), .trap(u_trap), .refuse(u_refuse), .rd_we(u_rd_we), .rd_val(u_rd_val), .mem_re(u_re), .mem_we(u_we),
    .mem_rdata(dmem_rdata), .mem_stall, .wr_we(w_we), .wr_rd(w_rd));
endmodule
