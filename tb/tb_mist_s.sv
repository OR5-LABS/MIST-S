// tb_mist_s.sv — smoke testbench for the MIST-S capability-security SoC.
//   run +IMEM=programs/build/mist_s_smoke.hex
// tohost == 1 -> PASS, else FAIL.
`timescale 1ns/1ps
module tb_mist_s #(parameter bit CAP_TRAP = 1'b1);
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  wire fv; wire [3:0] fc; wire [31:0] fpc, fa;
  mist_s_soc #(.CAP_TRAP(CAP_TRAP)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval),
    .fault_valid(fv), .fault_cause(fc), .fault_pc(fpc), .fault_addr(fa)
  );

  // +FAULTS prints every fault that the core reports
  bit show = 1'b0;
  initial show = $test$plusargs("FAULTS");
  always @(posedge clk) if (!rst && show && fv) $display("[FAULT] cause %0d pc %08x address %08x", fc, fpc, fa);

  string imem_file; integer i;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[TB] Loading IMEM from: %s", imem_file);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released");
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      if (tohost == 32'd1) $display("[TB] PASS"); else $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 20000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
