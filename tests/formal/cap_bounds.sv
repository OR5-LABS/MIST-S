// Capability bounds of MIST-S, inserted into mist_s_core by cap_bounds.sh. The rules are written again
// from the specification, byte by byte, and compared with what the core does, for any program, any bounds,
// any wait states, any interrupts and any debugger actions:
//   A  every byte that a store, SC, atomic or CSTCAP writes is inside [base, base + length), and every byte
//      that a load, LR, atomic or CLDCAP uses is inside too; the valid bit is set
//   B  an access of which any byte is outside, or that runs past the end of the address space, makes no bus
//      access, writes no register, and is reported as a fault with its address; CAP_TRAP=1: it also traps, with
//      cause 24 and the address, CAP_TRAP=0: it does not trap
//   C  an aligned or misaligned access that is inside is not refused
//   D  CLDCAP and CSTCAP access memory only through a marked register
//   E  a mark changes from 0 to 1 only when CMKPTR completes with an address inside the bounds
//   G  every other register write, by an instruction or the debugger, removes the mark
//   H  a fault that is not a refused access is not reported or trapped as one
//   F  bounds and valid bit change only by the capability instructions
  wire [4:0]  s = u_core.state;
  wire [31:0] i = u_core.instr, x1 = u_core.rdata1;
  wire [2:0]  f3 = i[14:12];
  wire [6:0]  op = i[6:0], f7 = i[31:25];
  wire        c2 = u_cap.u == 2'd1, c3 = u_cap.u == 2'd2;
  function automatic logic fv_in(input logic [32:0] a);
    fv_in = u_cap.valid && ({1'b0, a} >= {2'b0, u_cap.base}) && ({1'b0, a} < {2'b0, u_cap.base} + {2'b0, u_cap.len}) && (a < 33'h1_0000_0000);
  endfunction
  // the access that the instruction asks for: address and number of bytes
  wire        is_load = op == 7'h03 && f3 != 3'd3 && f3 < 3'd6, is_store = op == 7'h23 && f3 < 3'd3;
  wire [4:0]  f5 = i[31:27];
  wire        is_amo = op == 7'h2F && f3 == 3'd2 && (f5 < 5'd2 || (f5 == 5'd2 && i[24:20] == 5'd0) || f5 == 5'd3 || f5[1:0] == 2'd0);
  wire        is_rmw = is_amo && f5 != 5'd2 && f5 != 5'd3;
  wire        is_cap = op == 7'h0B && (f3 == 3'd7 ? f7 < 7'd4 : f7 == 7'd0);
  wire        is_mk = is_cap && f3 == 3'd7 && f7 == 7'd0, is_ld = is_cap && f3 == 3'd7 && f7 == 7'd1, is_st = is_cap && f3 == 3'd7 && f7 == 7'd2;
  wire        fv_acc = is_load || is_store || is_amo || is_ld || is_st;
  wire [31:0] fv_a   = is_load ? x1 + {{20{i[31]}}, i[31:20]} : is_store ? x1 + {{20{i[31]}}, i[31:25], i[11:7]} : x1;
  wire [2:0]  fv_n   = !(is_load || is_store) ? 3'd4 : (f3[1:0] == 2'b00) ? 3'd1 : (f3[1:0] == 2'b01) ? 3'd2 : 3'd4;
  wire [32:0] fv_b0 = {1'b0, fv_a}, fv_b1 = {1'b0, fv_a} + 33'd1, fv_b2 = {1'b0, fv_a} + 33'd2, fv_b3 = {1'b0, fv_a} + 33'd3;
  wire        fv_all = fv_in(fv_b0) && (fv_n < 3'd2 || fv_in(fv_b1)) && (fv_n < 3'd4 || (fv_in(fv_b2) && fv_in(fv_b3)));
  wire        amo_mis = is_amo && fv_a[1:0] != 2'b00;                      // traps before the check, cause 4 or 6
  wire        fv_ptr = !(is_ld || is_st) || (u_cap.marks[i[19:15]] && fv_a[1:0] == 2'b00);
  wire        fv_ok  = fv_all && fv_ptr && !amo_mis;                       // the access is allowed
  // byte lane k of this bus access is a byte of the access
  function automatic logic fv_lane(input logic [1:0] k);
    logic [32:0] x; x = {1'b0, dmem_addr[31:2], k};
    fv_lane = x == fv_b0 || (fv_n >= 3'd2 && x == fv_b1) || (fv_n == 3'd4 && (x == fv_b2 || x == fv_b3));
  endfunction
  wire        two = ({1'b0, fv_a[1:0]} + fv_n) > 3'd4;                     // over two words
  wire        ends = u_core.commit, not_done = u_core.trap || u_core.refuse;
  wire        irq_or_exec = s == 5'd1 && (u_core.ex_trap);                 // illegal, ECALL, EBREAK, misaligned atomic
  logic        fv_past = 1'b0, fv_rst_q, fv_val_q, fv_mint, fv_mint_q, fv_cap_q, fv_bad_q, fv_badt_q, fv_end_q;
  logic [31:0] fv_marks_q, fv_base_q, fv_len_q, fv_a_q, fv_pc_q, fv_a_q2; logic fv_bad_q2;
  always_ff @(posedge clk) begin
    fv_past <= 1'b1; fv_rst_q <= rst; fv_marks_q <= u_cap.marks; fv_base_q <= u_cap.base; fv_len_q <= u_cap.len; fv_val_q <= u_cap.valid;
    fv_mint   <= !rst && s == 5'd20 && ends && is_mk && fv_in({1'b0, x1}) && fv_in({1'b0, x1} + 33'd3);
    fv_mint_q <= !rst && fv_mint;
    fv_cap_q  <= !rst && s == 5'd20 && ends && is_cap && (f3 == 3'd0 || f3 == 3'd5 || f3 == 3'd6);
    fv_bad_q  <= !rst && ends && ((fv_acc && !amo_mis && !fv_ok) || (is_mk && !fv_all_mk));     // a refused access ended
    fv_end_q  <= !rst && ends && not_done; fv_a_q <= fv_a; fv_pc_q <= u_core.pc;
  end
  logic fv_wr_q; logic [4:0] fv_wrd_q;
  always_ff @(posedge clk) begin fv_wr_q <= !rst && u_core.wr_we; fv_wrd_q <= u_core.wr_rd; end
  wire fv_all_mk = fv_in(fv_b0) && fv_in(fv_b1) && fv_in(fv_b2) && fv_in(fv_b3);
  // the limit that the unit must have prepared, from the bounds
  wire [33:0] fv_top = {2'b0, u_cap.base} + {2'b0, u_cap.len};
  wire [1:0]  fv_n1  = op == 7'h0B ? (f3 == 3'd4 ? 2'd0 : 2'd3) : (f3[1:0] == 2'b00) ? 2'd0 : (f3[1:0] == 2'b01) ? 2'd1 : 2'd3;
  wire [33:0] fv_max = fv_top > 34'h1_0000_0000 ? 34'h1_0000_0000 : fv_top;
  wire [33:0] fv_lim = fv_max < {32'd0, fv_n1} ? 34'd0 : fv_max - {32'd0, fv_n1};
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
      // supporting facts for the induction
`ifndef FV_OLD
      assert (s <= 5'd20 && !(s == 5'd10 || s == 5'd11 || s == 5'd12));
      assert (u_core.dbg_mode == (s == 5'd7));
      assert (u_cap.u <= 2'd2 && (u_cap.u == 2'd0 || s == 5'd20));
      assert (fv_cap_q || {1'b0, u_cap.top} == fv_top);
      assert (!fv_cap_q || s == 5'd0);
      assert (!u_core.rf_we_eff || s == 5'd0 || s == 5'd7 || s == 5'd8);
      assert (!u_cap.mint || (s == 5'd0 && u_core.rf_we_eff == (u_core.rf_wa != 5'd0)));
      assert (!u_cap.mint || fv_mint);
      assert (!u_core.if_fault);
      if (s == 5'd9)  assert ((is_load || is_store) && u_core.ea_q == fv_a);
      if (s == 5'd2)  assert ((is_load || (is_amo && f5 == 5'd2)) && fv_ok && u_core.ea_q == fv_a);
      if (s == 5'd5)  assert (is_load && two && fv_ok && u_core.ea_q == fv_a);
      if (s == 5'd6)  assert (is_store && two && fv_ok && u_core.ea_q == fv_a);
      if (s == 5'd16) assert (is_amo && !amo_mis && u_core.ea_q == fv_a);
      if (s == 5'd17 || s == 5'd18 || s == 5'd19) assert (is_rmw && fv_ok && u_core.ea_q == fv_a);
      if (s == 5'd3)  assert (op == 7'h33);
      if (s == 5'd9 || s == 5'd16 || c2) assert ({1'b0, u_cap.limit} == fv_lim);
      if (c2 || c3) assert (u_core.ea_q == x1 && u_cap.q_ill == !is_cap && u_cap.q_mk == is_mk && u_cap.q_ld == is_ld && u_cap.q_st == is_st && u_cap.q_mark == u_cap.marks[i[19:15]]);
      if (c3) assert (is_ld && u_cap.q_refuse == !fv_ok);
`endif
      // the properties
      G_x0: assert (!u_cap.marks[0]);
      if (dmem_we) A_write: assert ((!dmem_be[0] || (fv_lane(2'd0) && fv_in({1'b0, dmem_addr}))) && (!dmem_be[1] || (fv_lane(2'd1) && fv_in({1'b0, dmem_addr} + 33'd1))) &&
                                    (!dmem_be[2] || (fv_lane(2'd2) && fv_in({1'b0, dmem_addr} + 33'd2))) && (!dmem_be[3] || (fv_lane(2'd3) && fv_in({1'b0, dmem_addr} + 33'd3))));
      if (dmem_re || dmem_we) A_bus: assert (fv_acc && fv_all && dmem_addr[1:0] == 2'b00 && (fv_lane(2'd0) || fv_lane(2'd1) || fv_lane(2'd2) || fv_lane(2'd3)));
      if (dmem_re || dmem_we) D_ptr: assert (fv_ptr && !amo_mis);
      if (ends && fv_acc && !fv_ok) B_none: assert (not_done && !u_core.rf_we);
      if (ends && is_mk) B_mint: assert (not_done == !fv_all_mk && u_core.rf_we == (fv_all_mk && i[11:7] != 5'd0));
      if (ends && fv_acc && fv_ok) C_ok: assert (!not_done);
      if (!fv_rst_q) begin
        B_fault: assert (fault_valid == fv_end_q);
        if (fv_bad_q) B_report: assert (fault_valid && fault_cause == 4'd12 && fault_addr == fv_a_q && fault_pc == fv_pc_q);
        if (fv_bad_q) B_trap: assert (s == (CAP_TRAP ? 5'd13 : 5'd8) && u_core.tr_trap && !u_core.tr_irq && u_core.tr_cap && u_core.tr_cause == 4'd8 && u_core.tr_tval == fv_a_q && (CAP_TRAP || u_core.pc == fv_pc_q + {29'd0, u_core.instr_len}));
        if (fv_end_q && !fv_bad_q) H_other: assert (fault_cause != 4'd12 && !u_core.tr_cap && s == 5'd13);
        if (fv_wr_q && !fv_mint_q) G_mark: assert (!u_cap.marks[fv_wrd_q]);
        E_mark: assert ((u_cap.marks & ~fv_marks_q) == 32'd0 || fv_mint_q);
        F_cap: assert ((u_cap.base == fv_base_q && u_cap.len == fv_len_q && u_cap.valid == fv_val_q) || fv_cap_q);
      end
    end
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_store:  cover (dmem_we && is_store && u_cap.len == 32'd8);
    V_two:    cover (dmem_we && s == 5'd6);
    V_amo:    cover (dmem_we && is_rmw && u_cap.len == 32'd4);
    V_cap:    cover (dmem_we && is_st && u_cap.len == 32'd4);
    V_load:   cover (ends && is_ld && fv_ok);
    V_fault:  cover (fv_bad_q && is_store);
    V_faultp: cover (fv_bad_q && is_ld && u_cap.marks[i[19:15]]);
    V_last:   cover (dmem_we && is_store && dmem_be == 4'b1000 && u_cap.len == 32'd1);
    V_high:   cover (dmem_we && is_store && fv_top > 34'h1_0000_0000 && fv_a == 32'hFFFF_FFFC);
  end
`endif
