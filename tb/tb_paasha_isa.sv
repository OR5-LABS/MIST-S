// ============================================================================
// tb_paasha_isa.sv — testbench for running the OFFICIAL riscv-tests ISA suites
// on the unmodified paasha_soc.
//
//   vvp sim/tb_paasha_isa +IMEM=<text.hex> [+DRAM=<data.hex>] [+MAXCYC=<n>]
//
// paasha_soc is split-memory (fetch from IMEM at 0x0, writable data in DRAM at
// 0x8000_0000), so the linked test image arrives as TWO hex files: the .text
// image for dut.imem and the .data image for dut.dram. +DRAM is optional —
// a test whose .data section is empty produces no second image.
//
// Verdict (see third_party/compliance/env/riscv_test.h):
//   tohost == 1                -> [ISA] PASS
//   tohost == (TESTNUM<<1)|1   -> [ISA] FAIL, test case TESTNUM
//   tohost == 0x1337           -> [ISA] FAIL (unexpected trap)
//   no tohost write in MAXCYC  -> [ISA] TIMEOUT
//
// The testbench always ends with exactly one verdict line, and exits non-zero
// (via $fatal) on anything other than PASS so run_isa.sh cannot mistake a
// crashed or hung run for a pass.
// ============================================================================
`timescale 1ns/1ps
module tb_paasha_isa;
  localparam int IMEM_WORDS = 8192;
  localparam int DRAM_WORDS = 8192;

  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  paasha_soc #(.IMEM_WORDS(IMEM_WORDS), .DRAM_WORDS(DRAM_WORDS)) dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string  imem_file, dram_file;
  integer i;
  integer maxcyc = 400000;

  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin
      $display("[ISA] FAIL (no +IMEM given)");
      $fatal(1, "no +IMEM");
    end
    if (!$value$plusargs("DRAM=%s", dram_file)) dram_file = "";
    if ($value$plusargs("MAXCYC=%d", maxcyc)) ;

    for (i = 0; i < IMEM_WORDS; i = i + 1) dut.imem[i] = 32'h0000_0013;  // NOP
    for (i = 0; i < DRAM_WORDS; i = i + 1) dut.dram[i] = 32'h0;

    $display("[ISA] IMEM <- %s", imem_file);
    $readmemh(imem_file, dut.imem);
    if (dram_file != "") begin
      $display("[ISA] DRAM <- %s", dram_file);
      $readmemh(dram_file, dut.dram);
    end

    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;

    if (tohost_we) begin
      $display("[ISA] tohost = 0x%08x at cycle %0d", tohost, cycle);
      if (tohost == 32'd1) begin
        $display("[ISA] PASS");
        $finish;
      end else if (tohost == 32'h1337) begin
        $display("[ISA] FAIL (unexpected trap reached the env trap vector)");
        $fatal(1, "unexpected trap");
      end else begin
        $display("[ISA] FAIL (test case %0d, tohost=0x%08x)", tohost >> 1, tohost);
        $fatal(1, "test case failed");
      end
    end

    if (cycle > maxcyc) begin
      $display("[ISA] TIMEOUT after %0d cycles (pc=0x%08x)", cycle, dut.u_core.pc);
      $fatal(1, "timeout");
    end
  end
endmodule
