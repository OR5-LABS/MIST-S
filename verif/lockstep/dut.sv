module dut (input wire clk, rst, output wire rv, output wire [31:0] rpc, rin, output wire rwe, output wire [4:0] rrd, output wire [31:0] rval, output wire fv, output wire [3:0] fc, output wire [31:0] fpc, fa,
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb);
  wire [31:0] ia, da, dw; wire dre, dwe; wire [3:0] dbe; logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  mist_s_core c (.clk, .rst, .imem_addr(ia), .imem_rdata(mem[ia[17:2]]), .dmem_addr(da), .dmem_re(dre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dre ? mem[da[17:2]] : 32'hDEADBEEF),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rin), .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval), .fault_valid(fv), .fault_cause(fc), .fault_pc(fpc), .fault_addr(fa),
    .rvfi_valid(), .rvfi_order(), .rvfi_insn(), .rvfi_trap(), .rvfi_halt(), .rvfi_intr(), .rvfi_mode(), .rvfi_ixl(), .rvfi_rs1_addr(), .rvfi_rs2_addr(), .rvfi_rs1_rdata(), .rvfi_rs2_rdata(), .rvfi_rd_addr(), .rvfi_rd_wdata(),
    .rvfi_pc_rdata(), .rvfi_pc_wdata(), .rvfi_mem_addr(), .rvfi_mem_rmask(), .rvfi_mem_wmask(), .rvfi_mem_rdata(), .rvfi_mem_wdata());
  always_ff @(posedge clk) begin if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) mem[da[17:2]][8*i +: 8] <= dw[8*i +: 8]; wv <= dwe && !rst; wa <= da; wd <= dw; wb <= dbe; end
endmodule
