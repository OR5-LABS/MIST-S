// Capability bounds of MIST-S, inserted into mist_s_core by cap_bounds.sh. The rules are written again
// from the specification, byte by byte, and compared with what the core does, for any program, any bounds
// and any debugger actions:
//   A  every byte that a store, SC, atomic or CSTCAP writes is inside [base, base + length), and every byte
//      that a load, LR, atomic or CLDCAP uses is inside too; the capability tag is set
//   B  an access of which any byte is outside, or that runs past the end of the address space, makes no bus
//      access, writes no register, and is reported as a fault
//   C  an aligned or misaligned access that is inside is not refused
//   D  CLDCAP and CSTCAP access memory only through a tagged register
//   E  a register tag changes from 0 to 1 only when CMKPTR completes with an address inside the bounds
//   F  bounds and capability tag change only by the capability instructions
  function automatic logic fv_in(input logic [32:0] a);
    fv_in = cap_valid && ({1'b0, a} >= {2'b0, cap_base}) && ({1'b0, a} < {2'b0, cap_base} + {2'b0, cap_len}) && (a < 33'h1_0000_0000);
  endfunction
  // the access that the instruction asks for: address and number of bytes
  wire        fv_acc = is_load || is_store || is_amo || is_cldcap || is_cstcap;
  wire [31:0] fv_a   = is_load ? rs1_val + {{20{instr_r[31]}}, instr_r[31:20]} :
                       is_store ? rs1_val + {{20{instr_r[31]}}, instr_r[31:25], instr_r[11:7]} : rs1_val;
  wire [2:0]  fv_n   = !(is_load || is_store) ? 3'd4 : (funct3[1:0] == 2'b00) ? 3'd1 : (funct3[1:0] == 2'b01) ? 3'd2 : 3'd4;
  wire [32:0] fv_b0 = {1'b0, fv_a}, fv_b1 = {1'b0, fv_a} + 33'd1, fv_b2 = {1'b0, fv_a} + 33'd2, fv_b3 = {1'b0, fv_a} + 33'd3;
  wire        fv_all = fv_in(fv_b0) && (fv_n < 3'd2 || fv_in(fv_b1)) && (fv_n < 3'd4 || (fv_in(fv_b2) && fv_in(fv_b3)));
  wire        fv_mis = (is_amo || is_cldcap || is_cstcap) && fv_a[1:0] != 2'b00;
  wire        fv_tag = !(is_cldcap || is_cstcap) || reg_tag[rs1];
  // byte lane i of this bus access is a byte of the access
  function automatic logic fv_lane(input logic [1:0] i);
    logic [32:0] x; x = {1'b0, dmem_addr[31:2], i};
    fv_lane = x == fv_b0 || (fv_n >= 3'd2 && x == fv_b1) || (fv_n == 3'd4 && (x == fv_b2 || x == fv_b3));
  endfunction
  logic        fv_past = 1'b0; logic [31:0] fv_tag_q, fv_base_q, fv_len_q; logic fv_val_q, fv_mint_q, fv_cap_q, fv_rst_q;
  always_ff @(posedge clk) begin
    fv_past <= 1'b1; fv_rst_q <= rst; fv_tag_q <= reg_tag; fv_base_q <= cap_base; fv_len_q <= cap_len; fv_val_q <= cap_valid;
    fv_mint_q <= state == S_WB && is_cmkptr && fv_in({1'b0, rs1_val}) && fv_in({1'b0, rs1_val} + 33'd3);
    fv_cap_q  <= state == S_WB && is_custom && (funct3 == C_SETBOUNDS || funct3 == C_CLEARTAG || funct3 == C_SETTAG);
  end
  always_comb begin
    if (!fv_past) assume (rst);
    if (fv_past && !rst) begin
      // supporting facts for the induction
`ifndef FV_OLD
      assert (state <= S_DEBUG);
      assert (dbg_mode == (state == S_DEBUG));
      if (state == S_MEM) assert (!illegal && !amo_mis && (fv_acc || is_cmkptr));
      if (state == S_WB)  assert (!illegal && !amo_mis);
      if (state == S_WB && fv_acc) assert (fv_all && fv_tag && !fv_mis);
      if (state == S_WB && is_cmkptr) assert (mk_ok);
      if (state != S_MEM && state != S_WB) assert (!beat2 && !amo_b2);
      if (beat2)  assert (straddle && cap_ok);
      if (amo_b2) assert (is_amo_rmw && amo_cap_ok);
      if (state == S_MDWAIT) assert (is_muldiv && !illegal);
`endif
      // the properties
      if (dmem_we) A_write: assert ((!dmem_be[0] || (fv_lane(2'd0) && fv_in({1'b0, dmem_addr}))) && (!dmem_be[1] || (fv_lane(2'd1) && fv_in({1'b0, dmem_addr} + 33'd1))) &&
                                    (!dmem_be[2] || (fv_lane(2'd2) && fv_in({1'b0, dmem_addr} + 33'd2))) && (!dmem_be[3] || (fv_lane(2'd3) && fv_in({1'b0, dmem_addr} + 33'd3))));
      if (dmem_re || dmem_we) A_bus: assert (state == S_MEM && fv_acc && fv_all && dmem_addr[1:0] == 2'b00 && (fv_lane(2'd0) || fv_lane(2'd1) || fv_lane(2'd2) || fv_lane(2'd3)));
      if (dmem_re || dmem_we) D_ptr: assert (fv_tag && !fv_mis);
      if (state == S_WB && fv_acc) B_done: assert (fv_all && fv_tag && !fv_mis);
      if (state == S_TRAP) B_none: assert (!dmem_re && !dmem_we && !rf_we);
      if (state == S_MEM && fv_acc && fv_all && fv_tag && !fv_mis) C_ok: assert (!(cap_fault || rt_fault || amo_fault));
      if (!fv_rst_q) begin
        E_tag: assert ((reg_tag & ~fv_tag_q) == 32'd0 || fv_mint_q);
        F_cap: assert ((cap_base == fv_base_q && cap_len == fv_len_q && cap_valid == fv_val_q) || fv_cap_q);
      end
    end
  end
`ifdef FV_COVER
  always_comb if (fv_past && !rst) begin
    V_store:  cover (dmem_we && is_store && cap_len == 32'd8);
    V_two:    cover (dmem_we && beat2);
    V_amo:    cover (dmem_we && is_amo_rmw && cap_len == 32'd4);
    V_cap:    cover (dmem_we && is_cstcap && cap_len == 32'd4);
    V_fault:  cover (state == S_TRAP && is_store && !illegal);
    V_last:   cover (dmem_we && is_store && dmem_be == 4'b1000 && cap_len == 32'd1);
  end
`endif
