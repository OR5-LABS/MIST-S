// ============================================================================
// mist_s_cap.sv — capability unit of MIST-S: one pair of bounds for all data
// accesses, one mark (tag) for each register, and the capability instructions.
//
// An access of n bytes at address a is allowed if the valid bit is set, base <= a,
// a + n <= base + length, and a + n does not run past the end of the address space.
// The check works from registers only: the core has the address in a register before
// it presents anything to the memory, and `top` = base + length is kept ready.
//
// Instructions, opcode custom-0 (0x0B); funct7 = 0 unless noted, other codes are illegal:
//   funct3 0  CSETBOUNDS rd, rs1, rs2   rd = base; base = rs1, length = rs2, valid = 1
//          1  CGETBASE rd               2  CGETLEN rd             3  CGETTAG rd (valid bit)
//          4  CCHECK rd, rs1            rd = 1 if the byte at rs1 is inside, else 0; never refused
//          5  CCLEARTAG rd              rd = valid; valid = 0
//          6  CSETTAG rd                rd = valid; valid = 1
//          7  funct7 0  CMKPTR rd, rs1  rd = rs1 and mark rd; the word at rs1 must be inside
//             funct7 1  CLDCAP rd, rs1  load a word   \  rs1 must be marked and aligned,
//             funct7 2  CSTCAP rs2, rs1 store a word  /  and the word inside
//             funct7 3  CGETREGTAG rd, rs1   rd = mark of rs1
// Every write of a register, also by the debugger, removes its mark; only CMKPTR sets it.
//
// The core hands over an instruction by staying in S_VEC (`active`), with instr and the
// operands in registers and rs1 in the address register from the second cycle on:
//   c1  decode, read the mark      c2  check; result, or access      c3  CLDCAP: take the data
// ============================================================================
module mist_s_cap (
  input  logic         clk, rst,
  input  logic [31:0]  addr,             // address register of the core
  input  logic [1:0]   size,             // loads, stores and atomics: 0, 1, 2 for 1, 2, 4 bytes
  output logic         deny,             // this access is not allowed
  input  logic         active,
  input  logic [31:0]  instr, rs1_val, rs2_val,
  output logic         done,             // the core finishes the instruction in this cycle
  output logic         trap,             // with done: it is not executed
  output logic         refuse,           // with trap: because of the bounds or the mark; else it is illegal
  output logic         rd_we,
  output logic [31:0]  rd_val,
  output logic         mem_re, mem_we,   // word access at addr
  input  logic [31:0]  mem_rdata,
  input  logic         mem_stall,
  input  logic         wr_we,            // register writes of the core
  input  logic [4:0]   wr_rd
);
  logic [31:0] base, len;
  logic [32:0] top;                      // base + len, one cycle after they change
  logic        valid;
  logic [31:0] marks;

  typedef enum logic [1:0] { U_IDLE, U_C2, U_C3 } u_e;
  u_e          u;
  wire         c2 = (u == U_C2), c3 = (u == U_C3);
  logic        q_ill, q_mk, q_ld, q_st, q_check, q_mark;

  // ---- the check ------------------------------------------------------------------
  wire [1:0]   n1   = c2 ? {2{!q_check}} : {size[1], |size};           // number of bytes - 1
  wire [32:0]  last = {1'b0, addr} + {31'd0, n1};
  assign deny = !valid || (addr < base) || last[32] || !(top[32] || last[31:0] < top[31:0]);

  // ---- the instructions -----------------------------------------------------------
  wire [2:0]   f3 = instr[14:12];
  wire [6:0]   f7 = instr[31:25];
  wire         legal = (instr[6:0] == 7'b0001011) && ((f3 == 3'd7) ? (f7 <= 7'd3) : (f7 == 7'd0));
  assign refuse = c2 && !q_ill && (((q_mk || q_ld || q_st) && deny) || ((q_ld || q_st) && (!q_mark || addr[1:0] != 2'b00)));
  assign trap   = refuse || (c2 && q_ill);
  assign done   = (c2 && (!q_ld || trap)) || (c3 && !mem_stall);
  assign mem_re = c2 && q_ld && !refuse;
  assign mem_we = c2 && q_st && !refuse;
  assign rd_we  = !q_st;                 // the core ignores it if the instruction traps
  always_comb
    unique case (f3)
      3'd0, 3'd1: rd_val = base;
      3'd2:       rd_val = len;
      3'd4:       rd_val = {31'd0, !deny};
      3'd7:       rd_val = q_ld ? mem_rdata : q_mk ? rs1_val : {31'd0, q_mark};
      default:    rd_val = {31'd0, valid};
    endcase

  logic mint;                            // the register write of this cycle comes from CMKPTR
  always_ff @(posedge clk) begin
    top <= {1'b0, base} + {1'b0, len};
    if (rst) begin
      u <= U_IDLE; mint <= 1'b0; marks <= 32'd0;
      base <= 32'd0; len <= 32'hFFFF_FFFF; top <= 33'h0_FFFF_FFFF; valid <= 1'b1;
    end else begin
      unique case (u)
        U_IDLE:  if (active) u <= U_C2;
        U_C2:    u <= mem_re ? U_C3 : U_IDLE;
        default: if (!mem_stall) u <= U_IDLE;
      endcase
      if (c2 && !q_ill)
        case (f3)
          3'd0: begin base <= rs1_val; len <= rs2_val; valid <= 1'b1; end
          3'd5: valid <= 1'b0;
          3'd6: valid <= 1'b1;
          default: ;
        endcase
      mint <= c2 && q_mk && !refuse;
      if (wr_we && wr_rd != 5'd0) marks[wr_rd] <= mint;
    end
    if (u == U_IDLE) begin
      q_ill   <= !legal;
      q_mk    <= legal && f3 == 3'd7 && f7[1:0] == 2'd0;
      q_ld    <= legal && f3 == 3'd7 && f7[1:0] == 2'd1;
      q_st    <= legal && f3 == 3'd7 && f7[1:0] == 2'd2;
      q_check <= f3 == 3'd4;
      q_mark  <= marks[instr[19:15]];
    end
  end
endmodule
