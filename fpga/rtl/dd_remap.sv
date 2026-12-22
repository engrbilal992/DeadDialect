// DeadDialect instruction un-permuter (core independent, combinational).
//
// Hardware equivalent of the QEMU hooks isa_decode_instruction()
// (trigger-remapping/isa_mapping.h) and the register part of
// register_decode_instruction() (integration/register_mapping.h):
//   1. opcode:   std_opcode = op_rev[insn[6:0]]
//   2. register: rd/rs1/rs2 = reg_rev[field], only for fields that are
//                registers under the *standard* opcode (OPCODE_FIELDS).
// The rewriter applies the layers in the opposite order (registers on the
// standard opcode, then the opcode permutation), so this order inverts it.
// 16-bit (compressed) encodings pass through unchanged, as in QEMU.
//
// op_rev / reg_rev are flattened tables: entry i occupies bits [7*i +: 7]
// and [5*i +: 5]. Identity tables make the unit transparent.
module dd_remap (
    input  logic [31:0]     insn_in,
    input  logic [128*7-1:0] op_rev,
    input  logic [32*5-1:0]  reg_rev,
    output logic [31:0]     insn_out,
    output logic [31:0]     insn_op_only   // after the opcode layer only
);
  logic [6:0] std_op;
  logic has_rd, has_rs1, has_rs2;

  always @* begin
    std_op = op_rev[insn_in[6:0]*7 +: 7];
    insn_op_only = {insn_in[31:7], std_op};

    // OPCODE_FIELDS from integration/isa_integrate.py and register_mapping.h
    {has_rd, has_rs1, has_rs2} = 3'b000;
    case (std_op)
      7'h33, 7'h3B, 7'h2F, 7'h53, 7'h43, 7'h47, 7'h4B, 7'h4F:
        {has_rd, has_rs1, has_rs2} = 3'b111;
      7'h13, 7'h1B, 7'h03, 7'h67, 7'h07:
        {has_rd, has_rs1, has_rs2} = 3'b110;
      7'h0F:
        {has_rd, has_rs1, has_rs2} = 3'b010;
      7'h23, 7'h27, 7'h63:
        {has_rd, has_rs1, has_rs2} = 3'b011;
      7'h37, 7'h17, 7'h6F:
        {has_rd, has_rs1, has_rs2} = 3'b100;
      default:
        {has_rd, has_rs1, has_rs2} = 3'b000;
    endcase

    insn_out = insn_op_only;
    if (has_rd)  insn_out[11:7]  = reg_rev[insn_op_only[11:7]  * 5 +: 5];
    if (has_rs1) insn_out[19:15] = reg_rev[insn_op_only[19:15] * 5 +: 5];
    if (has_rs2) insn_out[24:20] = reg_rev[insn_op_only[24:20] * 5 +: 5];

    if (insn_in[1:0] != 2'b11) begin
      insn_out = insn_in;
      insn_op_only = insn_in;
    end
  end
endmodule
