// DeadDialect fingerprint guard (core independent).
//
// Watches the instruction stream after the core leaves reset and decides,
// as register_decode_instruction() in integration/register_mapping.h does,
// whether the program carries the session fingerprint: two consecutive
// "addi x0,x0,N" words whose 12-bit immediates form the 24-bit fingerprint.
//
//   keyring active + matching pair   -> run
//   keyring active + wrong pair      -> block
//   keyring active + no pair         -> block   (standard binary)
//   keyring empty  + pair            -> block   (remapped binary, no keyring)
//   keyring empty  + no pair         -> run
//
// QEMU looks for the pair within the first 8 instructions (window = 8). In
// strict mode, with the keyring active, any non-fingerprint word before the
// pair is blocked at once, so no instruction of an unfingerprinted program
// executes; the rewriter places the pair at .text+0, the reset vector.
//
// `insn` is the fetched word after the opcode layer (dd_remap.insn_op_only).
// `block_now` is combinational: the core adapter must replace the current
// word with an illegal instruction when it is set.
module dd_fp_guard (
    input  logic        clk,
    input  logic        rst,          // held while the core is in reset
    input  logic        fp_active,    // keyring has a fingerprint
    input  logic [23:0] fp_key,
    input  logic        strict,
    input  logic [3:0]  window,       // 1..8 instructions (QEMU: 8)
    input  logic        fetch,        // one completed instruction fetch
    input  logic [31:0] insn,
    output logic        block_now,
    output logic        blocked,      // sticky
    output logic        checked,
    output logic [23:0] bin_fp,
    output logic        bin_fp_valid
);
  logic        got0;
  logic [11:0] imm0;
  logic [3:0]  seen;

  wire        is_fp   = insn[19:0] == 20'h00013;    // addi x0, x0, imm
  wire [11:0] imm     = insn[31:20];
  wire [3:0]  seen_nx = seen + 4'd1;

  // Decision taken on this fetch: {decide, block}
  logic decide, block_dec;
  always_comb begin
    decide = 1'b0;
    block_dec = 1'b0;
    if (fetch && !checked) begin
      if (got0 && is_fp) begin
        decide = 1'b1;
        block_dec = !fp_active || {imm0, imm} != fp_key;
      end else if (!is_fp && strict && fp_active) begin
        decide = 1'b1;
        block_dec = 1'b1;
      end else if (!is_fp && seen_nx >= window) begin
        decide = 1'b1;
        block_dec = fp_active;
      end
    end
  end

  assign block_now = fetch && (blocked || block_dec);

  always_ff @(posedge clk) begin
    if (rst) begin
      got0 <= 1'b0;
      imm0 <= '0;
      seen <= '0;
      checked <= 1'b0;
      blocked <= 1'b0;
      bin_fp <= '0;
      bin_fp_valid <= 1'b0;
    end else if (fetch && !checked) begin
      seen <= seen_nx;
      if (decide) begin
        checked <= 1'b1;
        blocked <= block_dec;
        if (got0 && is_fp) begin
          bin_fp <= {imm0, imm};
          bin_fp_valid <= 1'b1;
        end
      end else begin
        got0 <= is_fp;
        if (is_fp) imm0 <= imm;
      end
    end
  end
endmodule
