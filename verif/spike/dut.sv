// MIST-S with synchronous memories. The outputs are registered: they describe the
// instruction that finished in the previous cycle, and the state before it.
module dut #(parameter bit SECURE = 0, STALL = 0, CAP_TRAP = 1) (
  input wire clk, rst, input wire [2:0] irq,      // external, software, timer
  output logic rv, output logic [31:0] rpc, rin, output logic rwe, output logic [4:0] rrd, output logic [31:0] rval,
  output logic rtrap, rirq, output logic [2:0] rmip, rimip, rhigh,   // it trapped; an interrupt was taken before it; lines: seen by it, at the interrupt, high all the time
  output logic wv, output logic [31:0] wa, wd, output logic [3:0] wb,
  output logic [1:0] c_prv, output logic [31:0] c_mstatus, c_mie, c_mtvec, c_mscratch, c_mepc, c_mcause, c_mtval,
  output logic [2:0] c_mseccfg, output logic [63:0] c_pmpcfg, output logic [31:0] c_pmpaddr [0:7],
  output logic rref, rfv, output logic [3:0] rfc, output logic [31:0] rfpc, rfa,        // refused without a trap; fault report
  output wire [31:0] c_base, c_len, c_marks, output wire c_valid);                       // now, after the instruction
  wire [31:0] ia, da, dw; wire ien, dre, dwe; wire [3:0] dbe; wire cv, cwe; wire [31:0] cpc, cin, cval; wire [4:0] crd;
  // mem is written with the delay of the reports (below), memc is the memory of the core
  logic [31:0] mem [0:65535] /*verilator public_flat_rw*/, memc [0:65535] /*verilator public_flat_rw*/;
  // STALL=1: every access waits a random number of cycles (none in half of the cases). Read data is there for one
  // cycle, in all others there is garbage. An access while the memory is busy is a protocol error and is not done.
  logic [31:0] lfsr, ir, dr, iq, dq; logic busy, ip, dp; wire stall = busy;
  always_ff @(posedge clk) lfsr <= rst ? 32'h1 : {lfsr[30:0], lfsr[31] ^ lfsr[21] ^ lfsr[1] ^ lfsr[0]};
  wire wait_more = STALL && lfsr[0];
  always_ff @(posedge clk) begin
    ir <= 32'hDEAD_BEEF; dr <= 32'hDEAD_BEEF;
    if (rst) begin busy <= 1'b0; ip <= 1'b0; dp <= 1'b0; end
    else if (busy) begin
      if (ien || dre || dwe) begin $display("ACCESS WHILE THE MEMORY IS BUSY"); $stop; end
      if (!wait_more) begin busy <= 1'b0; if (ip) ir <= iq; if (dp) dr <= dq; end
    end else if (ien || dre || dwe) begin
      ip <= ien; dp <= dre; iq <= memc[ia[17:2]]; dq <= memc[da[17:2]];
      if (wait_more) busy <= 1'b1;
      else begin if (ien) ir <= memc[ia[17:2]]; if (dre) dr <= memc[da[17:2]]; end
    end
  end
  wire trap = c.u_core.trap, ev = !rst && cv;
  // A mark is written two cycles after the instruction has finished. So every report leaves the bench two cycles later;
  // no later instruction can have changed the marks or the bounds by then.
  logic x_rv, x_rwe, x_rtrap, x_rref, x_rirq, x_wv; logic [31:0] x_rpc, x_rin, x_rval, x_wa, x_wd; logic [4:0] x_rrd; logic [2:0] x_rmip, x_rimip, x_rhigh; logic [3:0] x_wb;
  logic [1:0] x_prv; logic [31:0] x_mstatus, x_mie, x_mtvec, x_mscratch, x_mepc, x_mcause, x_mtval;
  wire fv; wire [3:0] fc; wire [31:0] fpc, fa;      // of the core: already one cycle later
  always_ff @(posedge clk) begin
    rv <= x_rv && !rst; rpc <= x_rpc; rin <= x_rin; rwe <= x_rwe; rrd <= x_rrd; rval <= x_rval; rtrap <= x_rtrap; rref <= x_rref; rirq <= x_rirq; rmip <= x_rmip; rimip <= x_rimip; rhigh <= x_rhigh;
    c_prv <= x_prv; c_mstatus <= x_mstatus; c_mie <= x_mie; c_mtvec <= x_mtvec; c_mscratch <= x_mscratch; c_mepc <= x_mepc; c_mcause <= x_mcause; c_mtval <= x_mtval;
    rfv <= fv; rfc <= fc; rfpc <= fpc; rfa <= fa;
    wv <= x_wv && !rst; wa <= x_wa; wd <= x_wd; wb <= x_wb;
    if (x_wv && !rst) for (int i = 0; i < 4; i++) if (x_wb[i]) mem[x_wa[17:2]][8*i +: 8] <= x_wd[8*i +: 8];
  end
  assign c_mseccfg = 3'd0; assign c_pmpcfg = 64'd0; for (genvar i = 0; i < 8; i++) assign c_pmpaddr[i] = 32'd0;
  logic pend; logic [2:0] pmip, high;
  always_ff @(posedge clk) begin
    if (dwe && !rst) for (int i = 0; i < 4; i++) if (dbe[i]) memc[da[17:2]][8*i +: 8] <= dw[8*i +: 8];
    x_wv <= dwe && !rst; x_wa <= da; x_wd <= dw; x_wb <= dbe; x_rv <= ev; high <= ev ? '1 : high & irq;
    if (ev) begin
      x_rpc <= cpc; x_rin <= cin; x_rwe <= cwe; x_rrd <= crd; x_rval <= cval; x_rtrap <= trap; x_rref <= c.u_core.refuse; x_rmip <= irq; x_rimip <= pmip; x_rirq <= pend; x_rhigh <= high & irq; pend <= 1'b0;
      x_prv <= c.u_core.u_csr.priv; x_mie <= c.u_core.u_csr.mie; x_mtvec <= c.u_core.u_csr.mtvec; x_mscratch <= c.u_core.u_csr.mscratch; x_mepc <= c.u_core.u_csr.mepc; x_mcause <= c.u_core.u_csr.mcause; x_mtval <= c.u_core.u_csr.mtval;
      x_mstatus <= {1'b0, c.u_core.u_csr.mstatus[30:13], 2'b11, c.u_core.u_csr.mstatus[10:0]};   // as software reads it
    end
    if (c.u_core.take_irq) begin pend <= 1'b1; pmip <= irq; end
    if (rst) begin pend <= 1'b0; x_rirq <= 1'b0; x_rv <= 1'b0; x_wv <= 1'b0; high <= '0; end
  end
  mist_s_core #(.CAP_TRAP(CAP_TRAP)) c (.clk, .rst, .imem_addr(ia), .imem_en(ien), .imem_rdata(ir), .mem_stall(stall),
    .dmem_addr(da), .dmem_re(dre), .dmem_we(dwe), .dmem_be(dbe), .dmem_wdata(dw), .dmem_rdata(dr), .irq_timer(irq[0]), .irq_soft(irq[1]), .irq_ext(irq[2]),
    .retire_valid(cv), .retire_pc(cpc), .retire_instr(cin), .retire_rd_we(cwe), .retire_rd(crd), .retire_rd_val(cval),
    .dbg_haltreq(1'b0), .dbg_resumereq(1'b0), .dbg_halted(), .dbg_ar_valid(1'b0), .dbg_ar_write(1'b0), .dbg_ar_csr(1'b0),
    .dbg_ar_regno(12'd0), .dbg_ar_wdata(32'd0), .dbg_ar_rdata(), .dbg_ar_done(),
    .fault_valid(fv), .fault_cause(fc), .fault_pc(fpc), .fault_addr(fa));
  assign c_base = c.u_cap.base, c_len = c.u_cap.len, c_marks = c.u_cap.marks, c_valid = c.u_cap.valid;
endmodule
