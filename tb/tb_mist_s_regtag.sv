// ============================================================================
// tb_mist_s_regtag.sv — self-checking testbench for the REGISTER capability
// tag deepening of mist_s_core.
//
//   vvp sim/tb_mist_s_regtag +IMEM=programs/build/mist_s_regtag.hex
//   vvp sim/tb_mist_s_regtag +IMEM=... +NEG=1   (negative control)
//
// The directed program (mist_s_regtag.S) drives tohost=1 on PASS, 2 on the
// first mismatch. The whole feature is exercised architecturally: CMKPTR mints
// a tagged pointer, an ADD clears the tag, and CLDCAP/CSTCAP fault when the
// base register is untagged or the access is out of bounds.
//
// NEGATIVE CONTROL (+NEG=1) — proves the register-tag CHECK is load-bearing:
// it forces the DUT's register tag file to ALL-ONES on every cycle, so NO
// register is ever untagged. With tags always valid, the "untagged pointer
// deref FAULTS" step no longer suppresses the store, the clobber value lands,
// and the program's readback check jumps to `fail` (tohost=2). With NEG=0 the
// tag file behaves normally and the program PASSes (tohost=1). Restoring
// (dropping +NEG) returns to PASS — the checker is not vacuous.
// ============================================================================
`timescale 1ns/1ps
module tb_mist_s_regtag;
  logic clk = 1'b0; always #5 clk = ~clk;
  logic rst;
  logic [31:0] tohost; logic tohost_we;
  logic rv; logic [31:0] rpc, rins, rval; logic rwe; logic [4:0] rrd;

  mist_s_soc dut(
    .clk(clk), .rst(rst), .tohost(tohost), .tohost_we(tohost_we),
    .retire_valid(rv), .retire_pc(rpc), .retire_instr(rins),
    .retire_rd_we(rwe), .retire_rd(rrd), .retire_rd_val(rval)
  );

  string imem_file; integer i; integer neg = 0;
  initial begin
    if (!$value$plusargs("IMEM=%s", imem_file)) begin $display("FATAL: no +IMEM"); $finish; end
    if ($value$plusargs("NEG=%d", neg)) ;
    for (i = 0; i < 8192; i = i + 1) begin dut.imem[i] = 32'h0000_0013; dut.dram[i] = 32'h0; end
    $display("[TB] Loading IMEM from: %s  (NEG=%0d)", imem_file, neg);
    $readmemh(imem_file, dut.imem);
    rst = 1'b1; repeat (4) @(posedge clk); rst = 1'b0;
    $display("[TB] Reset released");
  end

  // NEGATIVE CONTROLS (each proves the register-tag enforcement is load-bearing):
  //   NEG=1 : force the WHOLE tag file to all-ones every cycle. No register is
  //           ever untagged, so the very first "fresh register reads tag 0"
  //           check already mismatches -> FAIL. Coarse but conclusive: the tag
  //           file's contents are observed by the program.
  //   NEG=2 : SURGICAL. Force the tag file to all-ones ONLY while a register-tag
  //           memory op (CLDCAP/CSTCAP) is being checked in S_MEM. Checks 1..4
  //           run normally (tags behave), but at step 5 the deref through the
  //           UNTAGGED pointer is (wrongly) allowed, the clobber store lands,
  //           and the sentinel readback mismatches -> FAIL. This isolates the
  //           enforcement (noose) path itself. Dropping +NEG returns to PASS.
  always @(posedge clk) begin
    if (!rst) begin
      if (neg == 1) dut.u_core.reg_tag <= 32'hFFFF_FFFF;
      else if (neg == 2 && dut.u_core.state == dut.u_core.S_EXEC
                        && dut.u_core.is_capmem)
        dut.u_core.reg_tag <= 32'hFFFF_FFFF;   // valid by the time S_MEM checks
    end
  end

  integer cycle = 0;
  always @(posedge clk) begin
    if (!rst) cycle <= cycle + 1;
    if (tohost_we) begin
      $display("[TB] tohost = 0x%08x at cycle %0d", tohost, cycle);
      if (tohost == 32'd1) $display("[TB] PASS"); else $display("[TB] FAIL (code %0d)", tohost);
      $finish;
    end
    if (cycle > 40000) begin $display("[TB] TIMEOUT"); $finish; end
  end
endmodule
