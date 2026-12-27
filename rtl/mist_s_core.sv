// ============================================================================
// mist_s_core.sv — MIST-S: a CAPABILITY-SECURITY RV32IMAC core.
//
// ISA-COMPLETION (RV32IMAC):
//   * 'A' (atomics): LR.W / SC.W with an in-core reservation register + valid
//     bit, and all nine AMO<op>.W (swap/add/and/or/xor/min/max/minu/maxu) as a
//     MEM-stage read-modify-write. AMO addresses are word-aligned; the RMW is a
//     2-beat load-then-store inside S_MEM (beat0 reads the word, beat1 writes
//     op(old,rs2) back). SC.W succeeds only while the reservation is still
//     valid and matches. Decoded from the AMO opcode 0101111 (funct3=010).
//   * 'C' (compressed): 16-bit instructions are expanded to 32-bit by the shared
//     stateless three_sipp_esr_rvc leaf in the fetch path, so the rest of the multi-
//     cycle datapath is untouched. PC advances by 2 for a compressed instruction
//     and by 4 otherwise. A 32-bit instruction whose two halfwords straddle a
//     word boundary (its low half is the HIGH halfword of the word containing
//     PC) is assembled over an extra fetch beat (S_FETCH2) that grabs the next
//     word's low halfword.
//
// DISTINCT microarchitecture: a compact MULTI-CYCLE FSM engine
// (FETCH -> DECODE -> EXECUTE -> MEM -> WB), one architectural state machine
// walking every instruction, so there are no pipeline hazards to forward.
// Only the STATELESS math leaf cells (alu / muldiv / immgen / regfile)
// are reused; the pipeline, control, and the capability datapath are original.
//
// SPECIALTY — bounds checking of data accesses, against programming mistakes:
//   * A capability register pair {cap_base, cap_len} inside the core bounds every
//     data-memory access. Any program can change it with CSETBOUNDS.
//   * On EVERY load, store and atomic, every byte of the access is checked in the MEM
//     stage against [cap_base, cap_base+cap_len). If any byte is outside, nothing is
//     read or written, no register changes, the fault_* outputs report cause, PC and
//     address, and the core goes on with the next instruction.
//   * custom-0 (opcode 0x0B) instructions install / read the capability:
//       CSETBOUNDS rd, rs1, rs2  funct3=0 funct7=0 : cap_base<=rs1, cap_len<=rs2,
//                                                     rd <= old cap_base
//       CGETBASE   rd            funct3=1          : rd <= cap_base
//       CGETLEN    rd            funct3=2          : rd <= cap_len
//       CGETTAG    rd            funct3=3          : rd <= {31'b0, cap_valid}
//       CCHECK     rd, rs1       funct3=4          : rd <= 1 if rs1 in bounds
//                                                          else 0 (pure query,
//                                                          never traps)
//   After reset the bounds span all of memory except its last byte (base=0,
//   len=0xFFFF_FFFF) and are valid, so ordinary code runs until software narrows them.
//
// Interface matches the family tohost/mem convention so mist_s_soc can host it.
// ============================================================================
`include "three_sipp_esr_pkg.sv"

module mist_s_core
  import three_sipp_esr_pkg::*;
(
  input  logic              clk,
  input  logic              rst,
  // instruction memory (word addressed, combinational read)
  output logic [XLEN-1:0]   imem_addr,
  input  logic [XLEN-1:0]   imem_rdata,
  // data memory (byte-enabled, combinational read)
  output logic [XLEN-1:0]   dmem_addr,
  output logic              dmem_re,
  output logic              dmem_we,
  output logic [3:0]        dmem_be,
  output logic [XLEN-1:0]   dmem_wdata,
  input  logic [XLEN-1:0]   dmem_rdata,
  // retire monitor (family convention)
  output logic              retire_valid,
  output logic [XLEN-1:0]   retire_pc,
  output logic [XLEN-1:0]   retire_instr,
  output logic              retire_rd_we,
  output logic [4:0]        retire_rd,
  output logic [XLEN-1:0]   retire_rd_val,
  // fault report: one pulse for every instruction that was not executed. The core goes on
  // with the next instruction; the system decides what to do (reset, log, interrupt).
  output logic              fault_valid,
  output logic [3:0]        fault_cause,    // 12 capability, 2 illegal, 3 EBREAK, 4 / 6 misaligned atomic, 11 ECALL
  output logic [XLEN-1:0]   fault_pc,
  output logic [XLEN-1:0]   fault_addr,     // data address; for cause 2 the instruction
`ifdef RISCV_DEBUG
  // ==========================================================================
  // RISC-V external Debug-Module abstract port (gated entirely behind
  // RISCV_DEBUG so the compliance / SoC build is byte-for-byte unaffected).
  //   * dbg_haltreq   : request the hart enter Debug Mode at the next
  //                     instruction boundary (S_FETCH).
  //   * dbg_resumereq : leave Debug Mode; refetch at dpc.
  //   * dbg_halted    : the hart is parked in Debug Mode (== dbg_mode).
  //   * abstract GPR access (only meaningful while halted):
  //       dbg_ar_valid  : pulse to perform one abstract register access
  //       dbg_ar_write  : 1 = write dbg_ar_wdata into GPR[dbg_ar_regno]
  //                       0 = read GPR[dbg_ar_regno] onto dbg_ar_rdata
  //       dbg_ar_regno  : GPR index 0..31
  //       dbg_ar_done   : the requested access has completed (rdata valid)
  // ==========================================================================
  input  logic              dbg_haltreq,
  input  logic              dbg_resumereq,
  output logic              dbg_halted,
  input  logic              dbg_ar_valid,
  input  logic              dbg_ar_write,
  input  logic [4:0]        dbg_ar_regno,
  input  logic [XLEN-1:0]   dbg_ar_wdata,
  output logic [XLEN-1:0]   dbg_ar_rdata,
  output logic              dbg_ar_done,
  output logic [XLEN-1:0]   dbg_dpc,
  output logic [2:0]        dbg_dcsr_cause,
`endif
  // ==========================================================================
  // RVFI retirement port (RISC-V Formal Interface, single channel).
  // mist_s is a MULTI-CYCLE FSM core: at most ONE instruction retires per S_WB
  // (or is taken as a trap in S_TRAP), so a single RVFI channel is exact — there
  // is no multi-issue to serialize. Every committing/trapping instruction is
  // reported here in program (== commit) order, so rvfi_order stays monotonic.
  // ==========================================================================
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
);
  // ==========================================================================
  // custom-0 capability opcode + selects
  // ==========================================================================
  localparam logic [6:0] OP_CUSTOM0 = 7'b0001011;  // 0x0B
  localparam logic [2:0] C_SETBOUNDS = 3'd0;
  localparam logic [2:0] C_GETBASE   = 3'd1;
  localparam logic [2:0] C_GETLEN    = 3'd2;
  localparam logic [2:0] C_GETTAG    = 3'd3;
  localparam logic [2:0] C_CHECK     = 3'd4;
  localparam logic [2:0] C_CLEARTAG  = 3'd5;  // invalidate the capability tag
  localparam logic [2:0] C_SETTAG    = 3'd6;  // re-validate the capability tag

  // ==========================================================================
  // REGISTER CAPABILITY TAGS.
  // A 32-bit tag file shadows x0..x31: reg_tag[i]==1 means register xi holds a
  // valid capability (a tagged pointer). funct3==7 selects a family of
  // register-tag ops, sub-decoded by funct7:
  //   CMKPTR     rd, rs1  f3=7 f7=0 : capability-LOAD. Mints a TAGGED pointer in
  //         rd from the in-bounds address in rs1 (the bounds capability is the
  //         minting authority). rd <= rs1 and reg_tag[rd] <= 1. FAULTS if rs1 is
  //         outside [cap_base,cap_base+cap_len). This is THE op that SETS a destination tag.
  //   CLDCAP     rd, rs1  f3=7 f7=1 : capability-CHECKED LOAD through the pointer
  //         in rs1. FAULTS if rs1 is NOT a tagged capability (reg_tag[rs1]==0 ->
  //         using a plain integer as a pointer), if rs1 is not aligned, OR the word
  //         [rs1,rs1+4) is out of bounds. On success loads mem[rs1] into rd (rd's tag CLEARED — it
  //         is plain loaded data, not a capability).
  //   CSTCAP     rs2, rs1 f3=7 f7=2 : capability-CHECKED STORE of rs2 through the
  //         pointer in rs1. Same fault conditions (untagged base OR OOB); no rd.
  //   CGETREGTAG rd, rs1  f3=7 f7=3 : rd <= {31'b0, reg_tag[rs1]} (pure query,
  //         never traps) — lets software/tests observe a register's tag.
  // TAG PROPAGATION: a CMKPTR SETS reg_tag[rd]; EVERY other rd-writing
  // instruction (ALU/opimm/op/lui/auipc/muldiv/jal/jalr/plain-load/amo/cap-
  // getter/CLDCAP) CLEARS reg_tag[rd] — integer arithmetic on a capability
  // invalidates it, so an add on a tagged pointer yields an untagged integer.
  // ==========================================================================
  localparam logic [2:0] C_REGTAG    = 3'd7;  // funct3 for register-tag ops
  localparam logic [6:0] RT_MKPTR    = 7'd0;  // funct7=0: CMKPTR (sets rd tag)
  localparam logic [6:0] RT_LDCAP    = 7'd1;  // funct7=1: CLDCAP (checked load)
  localparam logic [6:0] RT_STCAP    = 7'd2;  // funct7=2: CSTCAP (checked store)
  localparam logic [6:0] RT_GETTAG   = 7'd3;  // funct7=3: CGETREGTAG

  // RV32 'A' (atomics): AMO opcode 0101111, funct3=010 (word). funct5=instr[31:27]
  localparam logic [6:0] OP_AMO      = 7'b0101111;

  // capability-fault trap cause (family causes 2/3/11 are taken; pick a free code)
  localparam logic [3:0] CAUSE_CAP_FAULT = 4'd12;

  // ==========================================================================
  // FSM
  // ==========================================================================
  typedef enum logic [3:0] {
    S_FETCH, S_FETCH2, S_DECODE, S_EXEC, S_MDWAIT, S_MEM, S_WB, S_TRAP,
    S_DEBUG   // parked in Debug Mode (only reachable when RISCV_DEBUG is set)
  } state_e;
  state_e state;

  // architectural state
  logic [XLEN-1:0] pc;
  logic [31:0]     instr_r;      // latched (already 32-bit-expanded) instruction
  logic            instr_c_r;    // latched: the retiring instruction was compressed
                                 // (so sequential PC advances by 2, not 4)

  // capability architectural register (INSIDE the core)
  logic [XLEN-1:0] cap_base;
  logic [XLEN-1:0] cap_len;
  logic            cap_valid;

  // REGISTER capability-tag file: one tag bit shadowing each of x0..x31.
  // reg_tag[i]==1 means register xi currently holds a valid capability
  // (a tagged pointer). reg_tag[0] is pinned to 0 (x0 can never be a cap).
  logic [31:0]     reg_tag;

  // trap CSRs (minimal machine-mode subset for capability faults)
  logic [XLEN-1:0] mepc_r, mtval_r, mcause_r;
  logic [XLEN-1:0] cap_fault_addr;   // sticky last bad address (custom CSR-ish)
  logic            cap_fault_sticky;
  assign fault_valid = (state == S_TRAP);
  assign fault_cause = mcause_r[3:0];
  assign fault_pc    = mepc_r;
  assign fault_addr  = mtval_r;

  // ==========================================================================
  // Decode (combinational, on latched instr_r)
  // ==========================================================================
  wire [6:0] opcode = instr_r[6:0];
  wire [4:0] rd     = instr_r[11:7];
  wire [2:0] funct3 = instr_r[14:12];
  wire [4:0] rs1    = instr_r[19:15];
  wire [4:0] rs2    = instr_r[24:20];
  wire [6:0] funct7 = instr_r[31:25];

  wire [XLEN-1:0] imm_i, imm_s, imm_b, imm_u, imm_j;
  three_sipp_esr_immgen u_imm (
    .instr(instr_r), .imm_i(imm_i), .imm_s(imm_s),
    .imm_b(imm_b), .imm_u(imm_u), .imm_j(imm_j)
  );

  // register file (stateless leaf). Multi-cycle: no WB->ID transparency needed
  // (write happens in S_WB, read is stable in S_EXEC), so WRITE_FIRST=0.
  logic            rf_we;
  logic [4:0]      rf_wa;
  logic [XLEN-1:0] rf_wd;
  wire  [XLEN-1:0] rs1_val, rs2_val;

  // Read-port-1 address: normally rs1. While parked in Debug Mode an abstract
  // command steals port 1 to read any GPR (async read appears on rs1_val, which
  // is exported as dbg_ar_rdata). Outside RISCV_DEBUG this is just rs1.
`ifdef RISCV_DEBUG
  logic            dbg_mode;               // hart parked in Debug Mode
  wire  [4:0]      rf_ra1 = (dbg_mode && dbg_ar_valid && !dbg_ar_write)
                            ? dbg_ar_regno : rs1;
`else
  wire  [4:0]      rf_ra1 = rs1;
`endif
  three_sipp_esr_regfile #(.WRITE_FIRST(0)) u_rf (
    .clk(clk), .ra1(rf_ra1), .ra2(rs2), .rd1(rs1_val), .rd2(rs2_val),
    .we(rf_we), .wa(rf_wa), .wd(rf_wd)
  );

  // instruction-class predicates
  wire is_lui    = (opcode == OP_LUI);
  wire is_auipc  = (opcode == OP_AUIPC);
  wire is_jal    = (opcode == OP_JAL);
  wire is_jalr   = (opcode == OP_JALR);
  wire is_branch = (opcode == OP_BRANCH);
  wire is_load   = (opcode == OP_LOAD);
  wire is_store  = (opcode == OP_STORE);
  wire is_opimm  = (opcode == OP_OPIMM);
  wire is_op     = (opcode == OP_OP);
  wire is_system = (opcode == OP_SYSTEM);
  wire is_fence  = (opcode == OP_FENCE);
  wire is_custom = (opcode == OP_CUSTOM0);
  wire is_muldiv = is_op && (funct7 == 7'b0000001);
  // EBREAK = 0x00100073 (SYSTEM, funct3=0, imm=1). Used only by the debug path.
  wire is_ecall  = (instr_r == 32'h0000_0073);
  wire is_ebreak = is_system && (funct3 == 3'b000) && (instr_r[31:20] == 12'h001);

  // ---- register-tag capability ops (custom-0, funct3==7) -------------------
  wire is_regtag   = is_custom && (funct3 == C_REGTAG);
  wire is_cmkptr   = is_regtag && (funct7 == RT_MKPTR);     // mint tagged ptr
  wire is_cldcap   = is_regtag && (funct7 == RT_LDCAP);     // tagged-ptr LOAD
  wire is_cstcap   = is_regtag && (funct7 == RT_STCAP);     // tagged-ptr STORE
  wire is_cgetrtag = is_regtag && (funct7 == RT_GETTAG);    // read reg_tag[rs1]
  // a memory-touching capability op (does a real bus access in S_MEM)
  wire is_capmem   = is_cldcap || is_cstcap;

  // ---- RV32 'A' atomics decode (AMO opcode 0101111, funct3=010=word) --------
  wire [4:0] amo_f5   = instr_r[31:27];        // funct5 selects the AMO op
  wire       is_amo   = (opcode == OP_AMO) && (funct3 == 3'b010);
  wire       is_lr    = is_amo && (amo_f5 == 5'b00010);   // LR.W  (rs2 must be 0)
  wire       is_sc    = is_amo && (amo_f5 == 5'b00011);   // SC.W
  wire       is_amo_rmw = is_amo && !is_lr && !is_sc;      // AMO<op>.W

  // Encodings that this core does not implement. They fault like a forbidden access: no
  // register, memory or capability changes, mcause 2.
  wire amo_known = is_amo && ((is_lr && rs2 == 5'd0) || is_sc || amo_f5 == 5'b00001 || amo_f5 == 5'b00000 || amo_f5 == 5'b00100 ||
                   amo_f5 == 5'b01100 || amo_f5 == 5'b01000 || amo_f5 == 5'b10000 || amo_f5 == 5'b10100 || amo_f5 == 5'b11000 || amo_f5 == 5'b11100);
  logic illegal;
  always_comb begin
    unique case (opcode)
      OP_LUI, OP_AUIPC, OP_JAL: illegal = 1'b0;
      OP_JALR:    illegal = (funct3 != 3'b000);
      OP_BRANCH:  illegal = (funct3 == 3'b010) || (funct3 == 3'b011);
      OP_LOAD:    illegal = (funct3 == 3'b011) || (funct3 == 3'b110) || (funct3 == 3'b111);
      OP_STORE:   illegal = (funct3 > 3'b010);
      OP_OPIMM:   illegal = (funct3 == 3'b001 && funct7 != 7'd0) || (funct3 == 3'b101 && funct7 != 7'd0 && funct7 != 7'b0100000);
      OP_OP:      illegal = !(funct7 == 7'd0 || funct7 == 7'd1 || (funct7 == 7'b0100000 && (funct3 == 3'b000 || funct3 == 3'b101)));
      OP_FENCE:   illegal = (funct3[2:1] != 2'b00);
      OP_SYSTEM:  illegal = !(instr_r == 32'h0000_0073 || instr_r == 32'h0010_0073 || instr_r == 32'h1050_0073);   // ECALL, EBREAK, WFI
      OP_AMO:     illegal = !amo_known;
      OP_CUSTOM0: illegal = (funct3 == C_REGTAG) ? (funct7 > RT_GETTAG) : (funct7 != 7'd0);
      default:    illegal = 1'b1;
    endcase
  end

  // ==========================================================================
  // ALU operand + op select
  // ==========================================================================
  alu_op_e alu_op;
  always_comb begin
    // default add (used for loads/stores/AUIPC/JAL target math)
    alu_op = ALU_ADD;
    if (is_opimm) begin
      unique case (funct3)
        3'b000: alu_op = ALU_ADD;                          // ADDI
        3'b010: alu_op = ALU_SLT;                          // SLTI
        3'b011: alu_op = ALU_SLTU;                         // SLTIU
        3'b100: alu_op = ALU_XOR;                          // XORI
        3'b110: alu_op = ALU_OR;                           // ORI
        3'b111: alu_op = ALU_AND;                          // ANDI
        3'b001: alu_op = ALU_SLL;                          // SLLI
        3'b101: begin if (funct7[5]) alu_op = ALU_SRA; else alu_op = ALU_SRL; end // SRAI/SRLI
        default: alu_op = ALU_ADD;
      endcase
    end else if (is_op && !is_muldiv) begin
      unique case (funct3)
        3'b000: begin if (funct7[5]) alu_op = ALU_SUB; else alu_op = ALU_ADD; end // SUB/ADD
        3'b001: alu_op = ALU_SLL;
        3'b010: alu_op = ALU_SLT;
        3'b011: alu_op = ALU_SLTU;
        3'b100: alu_op = ALU_XOR;
        3'b101: begin if (funct7[5]) alu_op = ALU_SRA; else alu_op = ALU_SRL; end
        3'b110: alu_op = ALU_OR;
        3'b111: alu_op = ALU_AND;
        default: alu_op = ALU_ADD;
      endcase
    end else if (is_lui) begin
      alu_op = ALU_PASS_B;
    end
  end

  logic [XLEN-1:0] alu_a, alu_b;
  always_comb begin
    // a operand
    if (is_lui)            alu_a = 32'd0;
    else if (is_auipc)     alu_a = pc;
    else                   alu_a = rs1_val;
    // b operand
    if (is_opimm)          alu_b = imm_i;
    else if (is_lui || is_auipc) alu_b = imm_u;
    else                   alu_b = rs2_val;
  end

  wire [XLEN-1:0] alu_y;
  three_sipp_esr_alu u_alu (.op(alu_op), .a(alu_a), .b(alu_b), .y(alu_y));

  // effective data address for loads/stores
  wire [XLEN-1:0] mem_ea = rs1_val + (is_store ? imm_s : imm_i);

  // ==========================================================================
  // Capability bounds check (the "binding noose")
  // Access spans [ea, ea+size). Both first and last accessed byte must lie
  // within [cap_base, cap_base+cap_len). The sums have 33 bits. An access must also
  // end within the address space: its second beat would wrap around to address 0.
  // ==========================================================================
  // number of bytes accessed: 1, 2 or 4
  wire [2:0] acc_sz = (funct3[1:0] == 2'b00) ? 3'd1 : (funct3[1:0] == 2'b01) ? 3'd2 : 3'd4;
  wire [32:0] cap_lo   = {1'b0, cap_base};
  wire [32:0] cap_hi   = {1'b0, cap_base} + {1'b0, cap_len};   // exclusive top
  wire [32:0] acc_lo   = {1'b0, mem_ea};
  wire [32:0] acc_hi   = {1'b0, mem_ea} + {30'b0, acc_sz};     // exclusive
  localparam logic [32:0] TOP = 33'h1_0000_0000;               // end of the address space
  wire        cap_ok   = cap_valid &&
                         (acc_lo >= cap_lo) && (acc_hi <= cap_hi) && (acc_hi <= TOP);
  wire        cap_fault = (is_load || is_store) && !cap_ok;

  // ---- register-tag capability checks --------------------------------------
  // All three ops use rs1_val as the address, a full 32-bit WORD access (4B).
  //   * bounds: the word [rs1,rs1+4) must lie in [cap_base,cap_base+cap_len).
  //   * tag: CLDCAP/CSTCAP additionally require reg_tag[rs1]==1 (rs1 must be a
  //     tagged capability — dereferencing a plain integer is the noose-bite).
  //   * CMKPTR only requires bounds (it MINTS a tag from the bounds authority).
  //   * CLDCAP/CSTCAP access one aligned word; a pointer that is not aligned faults.
  wire [32:0] rt_acc_lo = {1'b0, rs1_val};
  wire [32:0] rt_acc_hi = {1'b0, rs1_val} + 33'd4;           // exclusive top
  wire        rt_base_tagged = reg_tag[rs1];                 // rs1 is a capability?
  wire        rt_bounds_ok    = cap_valid &&
                               (rt_acc_lo >= cap_lo) && (rt_acc_hi <= cap_hi) && (rt_acc_hi <= TOP);
  // mint (CMKPTR): bounds only.  deref (CLDCAP/CSTCAP): tagged base AND bounds.
  wire        mk_ok    = rt_bounds_ok;
  wire        rt_ok    = rt_base_tagged && rt_bounds_ok && (rs1_val[1:0] == 2'b00);
  wire        mk_fault = is_cmkptr && !mk_ok;                // address out of bounds
  wire        rt_fault = (is_capmem && !rt_ok) || mk_fault;  // the noose bites

  // Address reported in mtval / the sticky cap-fault register. Register-tag ops
  // and atomics address memory through rs1 rather than through mem_ea.
  wire [XLEN-1:0] trap_addr = illegal ? instr_r : (rt_fault || (opcode == OP_AMO)) ? rs1_val : mem_ea;

  // pure-query bounds check for CCHECK (single byte at rs1_val, no width)
  wire [32:0] q_lo    = {1'b0, rs1_val};
  wire        ccheck_in = cap_valid && (q_lo >= cap_lo) && (q_lo < cap_hi);

  // ==========================================================================
  // Branch resolution
  // ==========================================================================
  logic branch_taken;
  always_comb begin
    unique case (funct3)
      3'b000: branch_taken = (rs1_val == rs2_val);                 // BEQ
      3'b001: branch_taken = (rs1_val != rs2_val);                 // BNE
      3'b100: branch_taken = ($signed(rs1_val) <  $signed(rs2_val));// BLT
      3'b101: branch_taken = ($signed(rs1_val) >= $signed(rs2_val));// BGE
      3'b110: branch_taken = (rs1_val <  rs2_val);                 // BLTU
      3'b111: branch_taken = (rs1_val >= rs2_val);                 // BGEU
      default: branch_taken = 1'b0;
    endcase
  end

  // next-PC target for control transfers. For a compressed instruction the
  // fall-through and the JAL/JALR link value are pc+2 (not pc+4).
  wire [XLEN-1:0] pc_incr   = instr_c_r ? 32'd2 : 32'd4;
  wire [XLEN-1:0] pc4       = pc + pc_incr;
  wire [XLEN-1:0] br_tgt    = pc + imm_b;
  wire [XLEN-1:0] jal_tgt   = pc + imm_j;
  wire [XLEN-1:0] jalr_tgt  = (rs1_val + imm_i) & ~32'd1;

  // ==========================================================================
  // Muldiv (stateless-ish leaf: its own start/busy/done handshake)
  // ==========================================================================
  logic            md_start;
  wire             md_busy, md_done;
  wire [XLEN-1:0]  md_result;
  md_op_e          md_op;
  always_comb begin
    unique case (funct3)
      3'b000: md_op = MD_MUL;
      3'b001: md_op = MD_MULH;
      3'b010: md_op = MD_MULHSU;
      3'b011: md_op = MD_MULHU;
      3'b100: md_op = MD_DIV;
      3'b101: md_op = MD_DIVU;
      3'b110: md_op = MD_REM;
      default: md_op = MD_REMU;
    endcase
  end
  three_sipp_esr_muldiv u_md (
    .clk(clk), .rst(rst), .start(md_start), .op(md_op),
    .a(rs1_val), .b(rs2_val), .busy(md_busy), .done(md_done),
    .result(md_result)
  );
  logic [XLEN-1:0] md_result_r;

  // ==========================================================================
  // Misaligned 2-beat support (family recipe). The SoC memory always returns
  // the WORD-ALIGNED word at (dmem_addr>>2). A sub-word or word access at byte
  // offset off = mem_ea[1:0] whose last byte crosses into the next word must be
  // split into two beats: beat0 reads/writes the low word {mem_ea[31:2],00},
  // beat2 reads/writes the high word at +4. We assemble an 8-byte window so a
  // load shifts {word1,word0} down by off*8, and a store places the bytes in an
  // 8-byte lane split into low/high word enables.
  // ==========================================================================
  wire [2:0]  mem_off = {1'b0, mem_ea[1:0]};             // 0..3
  wire        straddle = (is_load || is_store) &&
                         ( (funct3[1:0]==2'b01 && mem_ea[1:0]==2'b11)   // half @ off 3
                        || (funct3[1:0]==2'b10 && mem_ea[1:0]!=2'b00) );// word @ off !=0
  logic beat2;   // registered: S_MEM is driving the 2nd (high-word) beat

  // Load: build 8-byte value, low word captured on beat0 into ld_w0, high word
  // combinational on beat2. Then shift down by off*8 and width-extend.
  logic [31:0]     ld_w0;
  // Read data is taken in S_MEM, the only state that asserts dmem_re: mem_q holds the last word
  // read. A straddling load has its low word in ld_w0 and its high word in mem_q.
  logic [31:0]     mem_q;
  wire  [63:0]     ld_comb = beat2 ? {mem_q, ld_w0} : {32'b0, mem_q};
  wire  [31:0]     ld_shift = ld_comb[8*mem_off +: 32];
  logic [XLEN-1:0] load_data;
  always_comb begin
    unique case (funct3)
      3'b000: load_data = {{24{ld_shift[7]}},  ld_shift[7:0]};   // LB
      3'b001: load_data = {{16{ld_shift[15]}}, ld_shift[15:0]};  // LH
      3'b010: load_data = ld_shift;                              // LW
      3'b100: load_data = {24'd0, ld_shift[7:0]};                // LBU
      3'b101: load_data = {16'd0, ld_shift[15:0]};               // LHU
      default: load_data = ld_shift;
    endcase
  end

  // store byte-enables / data: build an 8-byte window with the store bytes
  // placed at byte offset off; low 4 bytes go to beat0's word, high 4 to beat2.
  wire [2:0]  st_nbytes = (funct3[1:0]==2'b00) ? 3'd1 :
                          (funct3[1:0]==2'b01) ? 3'd2 : 3'd4;
  wire [7:0]  be_mask   = (st_nbytes==3'd1) ? 8'h01 :
                          (st_nbytes==3'd2) ? 8'h03 : 8'h0F;
  wire [63:0] st_win    = {32'b0, rs2_val} << (8*mem_off);
  wire [7:0]  be_win    = be_mask << mem_off;
  logic [3:0]      st_be;
  logic [XLEN-1:0] st_wdata;
  always_comb begin
    if (beat2) begin
      st_be    = be_win[7:4];
      st_wdata = st_win[63:32];
    end else begin
      st_be    = be_win[3:0];
      st_wdata = st_win[31:0];
    end
  end

  // ==========================================================================
  // RV32 'A' atomics datapath.
  //   * Address = rs1_val, word-aligned (AMOs are always naturally aligned).
  //   * LR.W: 1-beat load in S_MEM, arms the reservation, writes back the word.
  //   * SC.W: stores rs2 iff the reservation is still valid & matches; writes
  //           back 0 (success) / 1 (fail); always clears the reservation.
  //   * AMO<op>.W: 2-beat RMW inside S_MEM — beat0 loads the old word into
  //           amo_ld_r, beat1 stores op(amo_ld_r, rs2); writes back the OLD word.
  //   Reservation is single-hart: LR arms, SC / any plain store clears it.
  // ==========================================================================
  logic            resv_valid;
  logic [XLEN-1:0] resv_addr;
  logic [XLEN-1:0] amo_ld_r;         // captured old word for the AMO<op> RMW
  logic            amo_b2;           // registered: S_MEM is driving the RMW store beat

  wire [XLEN-1:0]  amo_addr_al = {rs1_val[XLEN-1:2], 2'b00};
  wire             sc_ok       = resv_valid && (resv_addr == amo_addr_al);

  // The noose binds ATOMICS too. An AMO<op>.W / LR.W / SC.W is a load and a
  // store, so the capability must bound it exactly like a plain load/store.
  // Its address is the word-aligned rs1 (NOT mem_ea: for the AMO opcode
  // instr[31:20] is funct5/aq/rl/rs2, so imm_i is meaningless), and the access
  // is always a full naturally-aligned word. Same 33-bit wrap-safe compare.
  wire [32:0] amo_lo     = {1'b0, amo_addr_al};
  wire [32:0] amo_hi     = {1'b0, amo_addr_al} + 33'd4;      // exclusive top
  wire        amo_cap_ok = cap_valid && (amo_lo >= cap_lo) && (amo_hi <= cap_hi);
  wire        amo_mis    = is_amo && (rs1_val[1:0] != 2'b00);      // atomics must be aligned
  wire        amo_fault  = is_amo && !amo_cap_ok;

  // op(old, rs2) written back on the AMO<op> store beat
  logic [XLEN-1:0] amo_res;
  always_comb unique case (amo_f5)
    5'b00001: amo_res = rs2_val;                                              // SWAP
    5'b00000: amo_res = amo_ld_r + rs2_val;                                   // ADD
    5'b00100: amo_res = amo_ld_r ^ rs2_val;                                   // XOR
    5'b01100: amo_res = amo_ld_r & rs2_val;                                   // AND
    5'b01000: amo_res = amo_ld_r | rs2_val;                                   // OR
    5'b10000: amo_res = ($signed(amo_ld_r) < $signed(rs2_val)) ? amo_ld_r : rs2_val; // MIN
    5'b10100: amo_res = ($signed(amo_ld_r) > $signed(rs2_val)) ? amo_ld_r : rs2_val; // MAX
    5'b11000: amo_res = (amo_ld_r < rs2_val) ? amo_ld_r : rs2_val;            // MINU
    5'b11100: amo_res = (amo_ld_r > rs2_val) ? amo_ld_r : rs2_val;            // MAXU
    default:  amo_res = rs2_val;
  endcase

  // AMO memory strobes (asserted only in S_MEM):
  // (gated by amo_cap_ok: an out-of-capability atomic drives NOTHING on the bus,
  //  exactly like a suppressed plain load/store)
  wire amo_do_load  = (state == S_MEM) && is_amo && amo_cap_ok &&
                      (is_lr || (is_amo_rmw && !amo_b2));            // LR or RMW load beat
  wire amo_do_store = (state == S_MEM) && amo_cap_ok &&
                      ((is_sc && sc_ok) || (is_amo_rmw && amo_b2)); // SC(ok) or RMW store beat

  // AMO writeback: LR -> loaded word; SC -> 0/1; AMO<op> -> old word.
  wire [XLEN-1:0] amo_wb_val = is_lr ? mem_q
                             : is_sc ? (sc_ok ? 32'd0 : 32'd1)
                             :         amo_ld_r;

  // ==========================================================================
  // custom-0 capability results
  // ==========================================================================
  logic [XLEN-1:0] cap_rd_val;
  always_comb begin
    unique case (funct3)
      C_SETBOUNDS: cap_rd_val = cap_base;             // return OLD base
      C_GETBASE:   cap_rd_val = cap_base;
      C_GETLEN:    cap_rd_val = cap_len;
      C_GETTAG:    cap_rd_val = {31'b0, cap_valid};
      C_CHECK:     cap_rd_val = {31'b0, ccheck_in};
      C_CLEARTAG:  cap_rd_val = {31'b0, cap_valid};   // return OLD tag
      C_SETTAG:    cap_rd_val = {31'b0, cap_valid};   // return OLD tag
      // register-tag family (funct3==7), sub-decoded by funct7:
      C_REGTAG: begin
        unique case (funct7)
          RT_MKPTR:  cap_rd_val = rs1_val;                 // CMKPTR: rd <= the pointer
          RT_LDCAP:  cap_rd_val = mem_q;                   // CLDCAP: loaded word
          RT_GETTAG: cap_rd_val = {31'b0, reg_tag[rs1]};   // CGETREGTAG
          default:   cap_rd_val = 32'd0;                   // CSTCAP writes no rd
        endcase
      end
      default:     cap_rd_val = 32'd0;
    endcase
  end

  // ==========================================================================
  // Writeback value + destination selection (combinational, used in S_WB)
  // ==========================================================================
  logic [XLEN-1:0] wb_val;
  logic            wb_we;
  always_comb begin
    wb_we  = 1'b0;
    wb_val = 32'd0;
    if (is_lui || is_auipc || is_opimm || (is_op && !is_muldiv)) begin
      wb_we = 1'b1; wb_val = alu_y;
    end else if (is_muldiv) begin
      wb_we = 1'b1; wb_val = md_result_r;
    end else if (is_jal || is_jalr) begin
      wb_we = 1'b1; wb_val = pc4;
    end else if (is_load) begin
      wb_we = 1'b1; wb_val = load_data;
    end else if (is_amo) begin
      wb_we = 1'b1; wb_val = amo_wb_val;   // LR/SC/AMO<op> all write rd
    end else if (is_cstcap) begin
      wb_we = 1'b0;                          // CSTCAP writes no rd
    end else if (is_custom) begin
      wb_we = 1'b1; wb_val = cap_rd_val;
    end
  end

  // ==========================================================================
  // Data-memory outputs (only asserted in S_MEM for load/store, and only when
  // the capability check passes — a faulting access drives NOTHING).
  // ==========================================================================
  // Word-aligned per-beat address: base word on beat0, +4 on the 2nd beat.
  // AMOs override the address (word-aligned rs1), byte-enables (full word),
  // and write data (SC/swap store rs2 via amo_res; RMW stores op(old,rs2)).
  // Register-tag capmem accesses are single-beat, naturally word-aligned, full
  // word: address {rs1_val[31:2],00}, wdata=rs2_val, be=1111, gated by rt_ok.
  wire [XLEN-1:0] rt_addr_al = {rs1_val[XLEN-1:2], 2'b00};
  assign dmem_addr  = is_capmem ? rt_addr_al
                    : is_amo    ? amo_addr_al
                                : {mem_ea[XLEN-1:2], 2'b00} + (beat2 ? 32'd4 : 32'd0);
  assign dmem_wdata = is_capmem ? rs2_val : is_amo ? amo_res : st_wdata;
  assign dmem_be    = (is_capmem || is_amo) ? 4'b1111 : st_be;
  assign dmem_re    = ((state == S_MEM) && is_load   && cap_ok) || amo_do_load
                    || ((state == S_MEM) && is_cldcap && rt_ok);
  assign dmem_we    = ((state == S_MEM) && is_store   && cap_ok) || amo_do_store
                    || ((state == S_MEM) && is_cstcap && rt_ok);

  // instruction fetch address. Compressed instructions live on 2-byte
  // boundaries, so the containing word is at {pc[31:2],2'b00}. For a 32-bit
  // instruction that straddles a word boundary (its low half is the HIGH
  // halfword of the word at pc), S_FETCH2 requests the NEXT word to obtain the
  // instruction's high halfword.
  assign imem_addr = (state == S_FETCH2) ? ({pc[XLEN-1:2], 2'b00} + 32'd4)
                                         : {pc[XLEN-1:2], 2'b00};

  // ==========================================================================
  // Retire monitor
  // ==========================================================================
  logic            retire_v_r;
  logic [XLEN-1:0] retire_pc_r, retire_instr_r, retire_val_r;
  logic            retire_we_r;
  logic [4:0]      retire_rd_r;

  // ==========================================================================
  // RVFI accumulators. Memory fields are captured on the FIRST S_MEM beat (the
  // low, naturally-addressed word) so they survive to S_WB regardless of any
  // extra straddle / AMO-RMW beats. For a straddling (word-boundary-crossing)
  // access this single 4-bit mask + word reflects the LOW-word beat only; that
  // is the documented single-channel limitation. Naturally-aligned accesses
  // (all of rv32ui/rv32um and this smoke's stores/loads) are reported exactly.
  // ==========================================================================
  logic [3:0]      rvfi_memrmask_r, rvfi_memwmask_r;
  logic [XLEN-1:0] rvfi_memaddr_r, rvfi_memrdata_r, rvfi_memwdata_r;
  logic            rvfi_mem_seen;   // a memory beat was observed for this instr

  // rmask for a plain load (byte lanes touched by the low-word beat)
  wire [3:0] ld_rmask = (funct3[1:0]==2'b00) ? (4'b0001 << mem_ea[1:0])   // byte
                      : (funct3[1:0]==2'b01) ? (4'b0011 << mem_ea[1:0])   // half
                      :                         4'b1111;                   // word

  assign retire_valid   = retire_v_r;
  assign retire_pc      = retire_pc_r;
  assign retire_instr   = retire_instr_r;
  assign retire_rd_we   = retire_we_r;
  assign retire_rd      = retire_rd_r;
  assign retire_rd_val  = retire_val_r;

  // ==========================================================================
  // RVFI registered record. Driven from the SAME S_WB commit (or S_TRAP take)
  // as the retire monitor, so exactly one RVFI beat per architectural event and
  // rvfi_order counts commit order. Traps are modelled the riscv-formal way: a
  // trapping (capability-fault) load/store IS a valid retirement with trap=1,
  // no rd write, and pc_wdata = the resume PC (pc+incr) — which keeps the PC
  // chain continuous across the trap for the next retired instruction.
  // ==========================================================================
  logic            rvfi_v_r, rvfi_trap_r, rvfi_intr_r;
  logic [63:0]     rvfi_order_r;   // order emitted with the current beat
  logic [63:0]     ret_cnt;        // retirements so far (pre-increment source)
  logic [31:0]     rvfi_insn_r;
  logic [4:0]      rvfi_rs1a_r, rvfi_rs2a_r, rvfi_rda_r;
  logic [XLEN-1:0] rvfi_rs1v_r, rvfi_rs2v_r, rvfi_rdv_r;
  logic [XLEN-1:0] rvfi_pcr_r, rvfi_pcw_r;

  assign rvfi_valid     = rvfi_v_r;
  assign rvfi_order     = rvfi_order_r;
  assign rvfi_insn      = rvfi_insn_r;
  assign rvfi_trap      = rvfi_trap_r;
  assign rvfi_halt      = 1'b0;
  assign rvfi_intr      = rvfi_intr_r;
  assign rvfi_mode      = 2'b11;          // machine mode
  assign rvfi_ixl       = 2'b01;          // XLEN=32
  assign rvfi_rs1_addr  = rvfi_rs1a_r;
  assign rvfi_rs2_addr  = rvfi_rs2a_r;
  assign rvfi_rs1_rdata = rvfi_rs1v_r;
  assign rvfi_rs2_rdata = rvfi_rs2v_r;
  assign rvfi_rd_addr   = rvfi_rda_r;
  assign rvfi_rd_wdata  = rvfi_rdv_r;
  assign rvfi_pc_rdata  = rvfi_pcr_r;
  assign rvfi_pc_wdata  = rvfi_pcw_r;
  assign rvfi_mem_addr  = rvfi_memaddr_r;
  assign rvfi_mem_rmask = rvfi_memrmask_r;
  assign rvfi_mem_wmask = rvfi_memwmask_r;
  assign rvfi_mem_rdata = rvfi_memrdata_r;
  assign rvfi_mem_wdata = rvfi_memwdata_r;

  // register-file write port (driven combinationally IN S_WB so the write
  // lands on the posedge that leaves S_WB, while instr_r/wb_val are still the
  // retiring instruction's — a later-registered commit would race the next
  // fetch overwriting instr_r).
`ifdef RISCV_DEBUG
  // Debug abstract WRITE: while parked, a valid write access drives the regfile
  // sync write port (one posedge later the GPR holds dbg_ar_wdata). x0 stays 0
  // via the leaf's wa!=0 guard. Otherwise the normal S_WB commit owns the port.
  wire dbg_ar_wr_now = dbg_mode && dbg_ar_valid && dbg_ar_write;
  assign rf_we = dbg_ar_wr_now ? (dbg_ar_regno != 5'd0)
                               : ((state == S_WB) && wb_we && (rd != 5'd0));
  assign rf_wa = dbg_ar_wr_now ? dbg_ar_regno : rd;
  assign rf_wd = dbg_ar_wr_now ? dbg_ar_wdata : wb_val;
`else
  assign rf_we = (state == S_WB) && wb_we && (rd != 5'd0);
  assign rf_wa = rd;
  assign rf_wd = wb_val;
`endif

  // ==========================================================================
  // Compressed-instruction fetch front-end (RV32C).
  //   In S_FETCH, imem_rdata is the word at {pc[31:2],00}. The instruction
  //   begins at halfword pc[1]:
  //     * pc[1]==0: low half = imem_rdata[15:0]. If 32-bit, whole instr =
  //       imem_rdata[31:0] (no straddle).
  //     * pc[1]==1: low half = imem_rdata[31:16]. If 32-bit, its high half is in
  //       the NEXT word (straddle) — fetched in S_FETCH2.
  //   A compressed (low half [1:0]!=11) instruction is expanded by three_sipp_esr_rvc.
  // ==========================================================================
  logic [15:0] fetch_lo_r;      // latched low halfword across a straddle fetch
  wire  [15:0] fetch_hw   = pc[1] ? imem_rdata[31:16] : imem_rdata[15:0];
  wire         fetch_is_c = (fetch_hw[1:0] != 2'b11);
  wire         fetch_straddle = !fetch_is_c && pc[1];   // 32-bit hi-half instr

  // decompressor (stateless shared leaf) on the fetched low halfword
  wire [31:0]  decomp32;
  wire         decomp_is_c, decomp_illegal;
  three_sipp_esr_rvc u_rvc (
    .instr16(fetch_hw), .instr32(decomp32),
    .is_compressed(decomp_is_c), .decomp_illegal(decomp_illegal)
  );

  // Assembled 32-bit instruction presented to S_DECODE:
  //   * compressed          -> expanded decomp32
  //   * 32-bit, no straddle -> imem_rdata aligned to pc[1] (lo at word start)
  //   * 32-bit, straddle     -> {next-word low half, latched low half} (in S_FETCH2)
  wire [31:0]  instr_aligned = pc[1] ? {imem_rdata[15:0], fetch_lo_r}   // straddle assemble
                                     : imem_rdata;                       // aligned 32-bit

`ifdef RISCV_DEBUG
  // ==========================================================================
  // Debug-Module architectural state + combinational outputs.
  //   dpc            : saved PC on debug entry (resume address)
  //   dcsr_cause     : 1=ebreak, 3=haltreq (subset of the spec's causes)
  //   dcsr_ebreakm   : when set, an EBREAK in M-mode enters Debug Mode
  //   dbg_ar_done_r  : registered "abstract access complete" pulse
  // Abstract GPR READ is combinational: rf_ra1 is steered to dbg_ar_regno, so
  // rs1_val already holds GPR[regno]; export it as dbg_ar_rdata.
  // ==========================================================================
  logic [XLEN-1:0] dpc;
  logic [2:0]      dcsr_cause;
  logic            dcsr_ebreakm;
  logic            dbg_ar_done_r;

  assign dbg_halted     = dbg_mode;
  assign dbg_ar_rdata   = rs1_val;                 // async GPR[dbg_ar_regno]
  assign dbg_ar_done    = dbg_ar_done_r;
  assign dbg_dpc        = dpc;
  assign dbg_dcsr_cause = dcsr_cause;

  // Enter debug at an instruction boundary because of an external haltreq...
  wire dbg_enter_halt = dbg_haltreq && !dbg_mode;
  // ...or because of an EBREAK executed while dcsr.ebreakm is set.
  wire dbg_enter_ebrk = is_ebreak && dcsr_ebreakm && !dbg_mode;
`endif

  // ==========================================================================
  // Main sequential control
  // ==========================================================================
  always_ff @(posedge clk) begin
    if (rst) begin
      state            <= S_FETCH;
      pc               <= 32'd0;
      instr_r          <= 32'h0000_0013;   // NOP
      instr_c_r        <= 1'b0;
      fetch_lo_r       <= 16'd0;
      cap_base         <= 32'd0;
      cap_len          <= 32'hFFFF_FFFF;    // reset cap spans all memory
      cap_valid        <= 1'b1;
      reg_tag          <= 32'd0;            // no register holds a capability at reset
      mepc_r           <= 32'd0;
      mtval_r          <= 32'd0;
      mcause_r         <= 32'd0;
      cap_fault_addr   <= 32'd0;
      cap_fault_sticky <= 1'b0;
      md_start         <= 1'b0;
      md_result_r      <= 32'd0;
      retire_v_r       <= 1'b0;
      beat2            <= 1'b0;
      ld_w0            <= 32'd0;
      mem_q            <= 32'd0;
      resv_valid       <= 1'b0;
      resv_addr        <= 32'd0;
      amo_ld_r         <= 32'd0;
      amo_b2           <= 1'b0;
      rvfi_v_r         <= 1'b0;
      rvfi_trap_r      <= 1'b0;
      rvfi_intr_r      <= 1'b0;
      rvfi_order_r     <= 64'd0;
      ret_cnt          <= 64'd0;
      rvfi_insn_r      <= 32'd0;
      rvfi_rs1a_r      <= 5'd0;
      rvfi_rs2a_r      <= 5'd0;
      rvfi_rda_r       <= 5'd0;
      rvfi_rs1v_r      <= 32'd0;
      rvfi_rs2v_r      <= 32'd0;
      rvfi_rdv_r       <= 32'd0;
      rvfi_pcr_r       <= 32'd0;
      rvfi_pcw_r       <= 32'd0;
      rvfi_memaddr_r   <= 32'd0;
      rvfi_memrmask_r  <= 4'd0;
      rvfi_memwmask_r  <= 4'd0;
      rvfi_memrdata_r  <= 32'd0;
      rvfi_memwdata_r  <= 32'd0;
      rvfi_mem_seen    <= 1'b0;
`ifdef RISCV_DEBUG
      dbg_mode         <= 1'b0;
      dpc              <= 32'd0;
      dcsr_cause       <= 3'd0;
      dcsr_ebreakm     <= 1'b1;   // ebreak-enters-debug enabled by default here
      dbg_ar_done_r    <= 1'b0;
`endif
    end else begin
      md_start   <= 1'b0;
      retire_v_r <= 1'b0;
      rvfi_v_r   <= 1'b0;   // single-cycle pulse per retirement/trap

      unique case (state)
        // -------------------------------------------------------------
        S_FETCH: begin
`ifdef RISCV_DEBUG
          if (dbg_enter_halt) begin
            // External haltreq at a clean instruction boundary: park in Debug
            // Mode with dpc = the not-yet-fetched PC (the resume point) and
            // dcsr.cause=3 (haltreq). No instruction is fetched/retired.
            dpc        <= pc;
            dcsr_cause <= 3'd3;
            dbg_mode   <= 1'b1;
            state      <= S_DEBUG;
          end else
`endif
          if (fetch_is_c) begin
            // 16-bit compressed: expand now, advance PC by 2.
            instr_r   <= decomp32;
            instr_c_r <= 1'b1;
            state     <= S_DECODE;
          end else if (fetch_straddle) begin
            // 32-bit instruction straddling a word boundary: latch its low half
            // (this word's high halfword) and fetch the next word for the high
            // half in S_FETCH2.
            fetch_lo_r <= imem_rdata[31:16];
            instr_c_r  <= 1'b0;
            state      <= S_FETCH2;
          end else begin
            // aligned 32-bit instruction (pc[1]==0): whole word is the instr.
            instr_r   <= imem_rdata;
            instr_c_r <= 1'b0;
            state     <= S_DECODE;
          end
        end
        // -------------------------------------------------------------
        S_FETCH2: begin
          // high half of a straddling 32-bit instruction is imem_rdata[15:0].
          instr_r <= {imem_rdata[15:0], fetch_lo_r};
          state   <= S_DECODE;
        end
        // -------------------------------------------------------------
        S_DECODE: begin
          // operands are read async this cycle; nothing to latch besides
          // kicking multi-cycle muldiv early.
          if (is_muldiv && !illegal) md_start <= 1'b1;
          rvfi_mem_seen <= 1'b0;   // fresh instruction: no memory beat captured yet
          rvfi_memrmask_r <= 4'd0; rvfi_memwmask_r <= 4'd0;
          state <= S_EXEC;
        end
        // -------------------------------------------------------------
        S_EXEC: begin
`ifdef RISCV_DEBUG
          if (dbg_enter_ebrk) begin
            // EBREAK with dcsr.ebreakm set enters Debug Mode, parking at the
            // EBREAK's own PC (dpc=pc, dcsr.cause=1) without retiring it.
            dpc        <= pc;
            dcsr_cause <= 3'd1;
            dbg_mode   <= 1'b1;
            state      <= S_DEBUG;
          end else
`endif
          if (illegal || amo_mis || is_ecall || is_ebreak) begin
            mepc_r   <= pc;
            mtval_r  <= is_ecall ? 32'd0 : is_ebreak ? pc : trap_addr;
            mcause_r <= illegal ? 32'd2 : is_ecall ? 32'd11 : is_ebreak ? 32'd3 : is_lr ? 32'd4 : 32'd6;
            state    <= S_TRAP;
          end else if (is_muldiv) begin
            state <= S_MDWAIT;
          end else if (is_load || is_store || is_amo || is_capmem || is_cmkptr) begin
            // capmem (CLDCAP/CSTCAP) and CMKPTR all resolve their tag/bounds
            // check (and possible capability-fault trap) in S_MEM. CMKPTR makes
            // no bus access there; it only evaluates mk_fault and, if clean,
            // falls through to S_WB where reg_tag[rd] is set.
            state <= S_MEM;
          end else begin
            state <= S_WB;
          end
        end
        // -------------------------------------------------------------
        S_MDWAIT: begin
          if (md_done) begin
            md_result_r <= md_result;
            state       <= S_WB;
          end
        end
        // -------------------------------------------------------------
        S_MEM: begin
          if (dmem_re) mem_q <= dmem_rdata;
          // ---- RVFI memory capture ----------------------------------------
          // Latch the committed memory effect on the FIRST live bus beat of this
          // instruction (dmem_re/we are already cap_ok-gated, so a suppressed /
          // faulting access latches nothing). The low, naturally-addressed word
          // is captured; extra straddle/RMW beats do not overwrite it.
          if (!rvfi_mem_seen && (dmem_re || dmem_we)) begin
            rvfi_mem_seen   <= 1'b1;
            rvfi_memaddr_r  <= dmem_addr;                  // word-aligned bus addr
            if (dmem_re) begin
              rvfi_memrmask_r <= (is_amo || is_capmem) ? 4'b1111 : ld_rmask;
              rvfi_memrdata_r <= dmem_rdata;
            end
            if (dmem_we) begin
              rvfi_memwmask_r <= dmem_be;
              rvfi_memwdata_r <= dmem_wdata;
            end
          end
          // AMO<op> also writes on its store beat: record the wmask/wdata too.
          if (is_amo_rmw && amo_do_store) begin
            rvfi_memwmask_r <= dmem_be;
            rvfi_memwdata_r <= dmem_wdata;
          end

          // The noose: if the effective address is out of the capability,
          // suppress the access (dmem_re/we already gated by cap_ok) and trap.
          // Register-tag capmem ops trap identically when rt_fault (untagged
          // base register used as a pointer, OR out of the bounds capability);
          // their attempted pointer is rs1_val.
          if (cap_fault || rt_fault || amo_fault) begin
            mepc_r           <= pc;
            mtval_r          <= trap_addr;
            mcause_r         <= {28'd0, CAUSE_CAP_FAULT};
            cap_fault_addr   <= trap_addr;
            cap_fault_sticky <= 1'b1;
            state            <= S_TRAP;
          end else if (is_amo_rmw && !amo_b2) begin
            // AMO<op> beat0: dmem_re asserted this cycle -> latch the old word,
            // stay in S_MEM to drive the store beat next cycle.
            amo_ld_r <= dmem_rdata;
            amo_b2   <= 1'b1;
            state    <= S_MEM;
          end else if (straddle && !beat2) begin
            // 1st beat of a word-boundary-crossing access: capture the low word
            // (for loads) and stay in S_MEM one extra cycle to do the 2nd beat
            // at addr+4. Stores drove beat0's byte-enables this cycle.
            ld_w0 <= dmem_rdata;
            beat2 <= 1'b1;
            state <= S_MEM;
          end else begin
            // beat2 (if set) is HELD through S_WB for the load-combine window; it is
            // cleared when S_WB commits.
            state <= S_WB;
          end
        end
        // -------------------------------------------------------------
        S_WB: begin
          // register write is committed via the combinational rf_we in S_WB.

          // capability install (custom-0 CSETBOUNDS) is architectural: apply now
          if (is_custom && funct3 == C_SETBOUNDS) begin
            cap_base  <= rs1_val;
            cap_len   <= rs2_val;
            cap_valid <= 1'b1;
          end else if (is_custom && funct3 == C_CLEARTAG) begin
            cap_valid <= 1'b0;   // clear the tag: capability now untagged
          end else if (is_custom && funct3 == C_SETTAG) begin
            cap_valid <= 1'b1;   // re-validate the tag
          end

          // ---- REGISTER capability-tag propagation ------------------------
          // A CMKPTR SETS the destination register's tag (it just minted a
          // capability). EVERY other rd-writing instruction CLEARS the tag —
          // integer arithmetic/loads invalidate any capability that was in rd.
          // Only fires when a real architectural write happens (wb_we, rd!=x0);
          // reg_tag[0] therefore stays 0 forever.
          if (wb_we && (rd != 5'd0)) begin
            reg_tag[rd] <= is_cmkptr ? 1'b1 : 1'b0;
          end

          // LR/SC reservation (single hart): LR arms it; SC and any plain store
          // clear it. Applied as the atomic retires.
          if (is_lr) begin
            resv_valid <= 1'b1;
            resv_addr  <= amo_addr_al;
          end else if (is_sc) begin
            resv_valid <= 1'b0;
          end else if (is_store && cap_ok) begin
            resv_valid <= 1'b0;  // a normal store to any address breaks the reservation
          end

          // retire monitor snapshot
          retire_v_r     <= 1'b1;
          retire_pc_r    <= pc;
          retire_instr_r <= instr_r;
          retire_we_r    <= wb_we && (rd != 5'd0);
          retire_rd_r    <= rd;
          retire_val_r   <= wb_val;

          // ---- RVFI record (normal, non-trapping retirement) --------------
          rvfi_v_r     <= 1'b1;
          rvfi_order_r <= ret_cnt;          // emit pre-increment order
          ret_cnt      <= ret_cnt + 64'd1;
          rvfi_trap_r  <= 1'b0;
          rvfi_intr_r  <= 1'b0;
          rvfi_insn_r  <= instr_r;
          rvfi_rs1a_r  <= rs1;
          rvfi_rs2a_r  <= rs2;
          rvfi_rs1v_r  <= rs1_val;
          rvfi_rs2v_r  <= rs2_val;
          // x0 sink: rd_addr==0 must carry wdata==0 (invariant b)
          rvfi_rda_r   <= (wb_we && rd != 5'd0) ? rd     : 5'd0;
          rvfi_rdv_r   <= (wb_we && rd != 5'd0) ? wb_val : 32'd0;
          rvfi_pcr_r   <= pc;
          rvfi_pcw_r   <= is_jal                     ? jal_tgt
                        : is_jalr                    ? jalr_tgt
                        : (is_branch && branch_taken)? br_tgt
                        :                              pc4;
          // memory masks are only meaningful when a beat was captured this instr
          if (!rvfi_mem_seen) begin
            rvfi_memrmask_r <= 4'd0;
            rvfi_memwmask_r <= 4'd0;
          end

          // next PC
          if (is_jal)                     pc <= jal_tgt;
          else if (is_jalr)               pc <= jalr_tgt;
          else if (is_branch && branch_taken) pc <= br_tgt;
          else                            pc <= pc4;

          beat2  <= 1'b0;  // 2-beat access retires here; drop the high-beat flag
          amo_b2 <= 1'b0;  // AMO<op> RMW retires here; drop its store-beat flag
          state  <= S_FETCH;
        end
        // -------------------------------------------------------------
        S_TRAP: begin
          // An instruction that is not implemented comes here from S_EXEC with nothing done.
          // Precise capability-fault trap. The access was already suppressed
          // (dmem_re/we held low by cap_ok) and mepc/mtval/mcause + the sticky
          // cap-fault register captured the violation in S_MEM. With no handler
          // installed we resume at the NEXT instruction (skip the faulting
          // load/store) so the program makes progress; the observable effect is
          // that the memory was NOT touched and the faulting op did NOT retire.

          // ---- RVFI record (trapping retirement, riscv-formal semantics) ---
          // The faulting load/store IS reported as a valid RVFI beat with
          // trap=1, no architectural rd write, and no memory effect (the access
          // was suppressed). pc_wdata is the resume PC (pc+incr) so the PC chain
          // stays continuous into the next retired instruction. This keeps
          // rvfi_order monotonic and covers the capability-fault path.
          rvfi_v_r        <= 1'b1;
          rvfi_order_r    <= ret_cnt;       // emit pre-increment order
          ret_cnt         <= ret_cnt + 64'd1;
          rvfi_trap_r     <= 1'b1;
          rvfi_intr_r     <= 1'b0;
          rvfi_insn_r     <= instr_r;
          rvfi_rs1a_r     <= rs1;
          rvfi_rs2a_r     <= rs2;
          rvfi_rs1v_r     <= rs1_val;
          rvfi_rs2v_r     <= rs2_val;
          rvfi_rda_r      <= 5'd0;     // a trapped op makes no register write
          rvfi_rdv_r      <= 32'd0;
          rvfi_pcr_r      <= pc;
          rvfi_pcw_r      <= pc + pc_incr;
          rvfi_memrmask_r <= 4'd0;     // access suppressed -> no committed mem
          rvfi_memwmask_r <= 4'd0;

          pc    <= pc + pc_incr;
          state <= S_FETCH;
        end
`ifdef RISCV_DEBUG
        // -------------------------------------------------------------
        S_DEBUG: begin
          // Parked in Debug Mode. Retire monitor & RVFI stay quiet (both were
          // cleared at the top of this else-block), so no architectural event
          // is reported while halted — the hart is stopped.
          //
          // Abstract command: a valid access completes in a single cycle.
          //   * READ : rf_ra1 is already steered to dbg_ar_regno, so rs1_val ==
          //            GPR[regno] combinationally and dbg_ar_rdata reflects it.
          //   * WRITE: rf_we/rf_wa/rf_wd drove the regfile sync write this cycle;
          //            the new value is committed on this posedge.
          // dbg_ar_done pulses for exactly the cycle the access is presented.
          dbg_ar_done_r <= dbg_ar_valid;
          // the debugger writes an integer: the register is no longer a capability
          if (dbg_ar_wr_now) reg_tag[dbg_ar_regno] <= 1'b0;

          if (dbg_resumereq) begin
            // Resume: leave Debug Mode and refetch at dpc (which a debugger may
            // have overwritten — not exposed here, but the mechanism restores
            // whatever dpc holds). Any debug-written GPR is already in effect.
            dbg_mode <= 1'b0;
            pc       <= dpc;
            state    <= S_FETCH;
          end else begin
            state <= S_DEBUG;
          end
        end
`endif
        // -------------------------------------------------------------
        default: state <= S_FETCH;
      endcase
    end
  end

  // silence lint on intentionally-unused decode helpers
  wire _unused = &{1'b0, is_system, is_fence, funct7, imm_u[0],
                   md_busy, mepc_r[0], mtval_r[0], mcause_r[0],
                   cap_fault_addr[0], cap_fault_sticky, acc_hi[32], cap_hi[32],
                   decomp_is_c, decomp_illegal,
                   is_cgetrtag, rt_acc_hi[32]};
endmodule
