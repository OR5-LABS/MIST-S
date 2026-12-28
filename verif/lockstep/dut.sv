// MIST-S with synchronous memories. The outputs are registered: they describe the instruction that finished in the
// previous cycle; the fault report of the core belongs to the same cycle.
// STALL=1: every access waits a random number of cycles. Read data is there for one cycle, else there is garbage.
module dut #(parameter bit CAP_TRAP = 0, STALL = 0) (input wire clk, rst, output logic rv, output logic [31:0] rpc, rin, output logic rwe, output logic [4:0] rrd, output logic [31:0] rval,
  output wire fv, output wire [3:0] fc, output wire [31:0] fpc, fa, output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb);
  wire [31:0] ia, da, dw; wire ien, dre, dwe; wire [3:0] dbe; wire cv, cwe; wire [31:0] cpc, cin, cval; wire [4:0] crd;
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/;
  logic [31:0] lfsr, ir, dr, iq, dq; logic busy, ip, dp;
  always_ff @(posedge clk) lfsr <= rst ? 32'h1 : {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
  wire wait_more = STALL && lfsr[0];
  always_ff @(posedge clk) begin
    ir <= 32'hDEAD_BEEF; dr <= 32'hDEAD_BEEF;
    if (rst) begin busy <= 1'b0; ip <= 1'b0; dp <= 1'b0; end
    else if (busy) begin
      if (ien || dre || dwe) begin $display("ACCESS WHILE THE MEMORY IS BUSY"); $stop; end
      if (!wait_more) begin busy <= 1'b0; if (ip) ir <= iq; if (dp) dr <= dq; end
    end else if (ien || dre || dwe) begin
      ip <= ien; dp <= dre; iq <= mem[ia[17:2]]; dq <= mem[da[17:2]];
      if (wait_more) busy <= 1'b1;
      else begin if (ien) ir <= mem[ia[17:2]]; if (dre) dr <= mem[da[17:2]]; end
    end
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) mem[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    wv <= dwe && !rst; wa <= da; wd <= dw; wb <= dbe;
    rv <= cv && !rst; rpc <= cpc; rin <= cin; rwe <= cwe; rrd <= crd; rval <= cval;
  end
  mist_s_core #(.CAP_TRAP(CAP_TRAP)) c (.clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(ir), .mem_stall(busy),
    .dmem_addr(da), .dmem_re(dre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dr), .irq_timer(1'b0), .irq_soft(1'b0), .irq_ext(1'b0),
    .retire_valid(cv), .retire_pc(cpc), .retire_instr(cin), .retire_rd_we(cwe), .retire_rd(crd), .retire_rd_val(cval),
    .fault_valid(fv), .fault_cause(fc), .fault_pc(fpc), .fault_addr(fa),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done());
endmodule
