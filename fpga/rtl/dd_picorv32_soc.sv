// PicoRV32 core adapter for DeadDialect.
//
// The un-permuter sits on the native memory bus: read data of instruction
// fetches (mem_instr = 1) passes through dd_remap before the core latches it;
// data loads and stores are untouched. PicoRV32 itself is unmodified upstream
// RTL. A fetch the fingerprint guard rejects is replaced with 0x00000000,
// an illegal instruction, so the core traps (CATCH_ILLINSN) and halts.
//
// Memory: one 32-bit port of a block RAM with one-cycle read latency, byte
// addressed, shared with the PS through its other port. Addresses beyond
// MEM_BYTES complete with zero data so a wild access cannot stall the bus.
module dd_picorv32_soc #(
    parameter int          MEM_BYTES = 64 * 1024,
    parameter logic [31:0] STACKADDR = 32'h0000_FF00   // below the mailbox
) (
    input  logic        clk,
    input  logic        rstn,
    // Configuration and status (dd_ctrl_axil)
    input  logic        core_run,
    input  logic        remap_en,
    input  logic        fp_active,
    input  logic        strict,
    input  logic [3:0]  window,
    input  logic [23:0] fp_key,
    input  logic [128*7-1:0] op_rev,
    input  logic [32*5-1:0]  reg_rev,
    output logic        trap,
    output logic        blocked,
    output logic        fp_checked,
    output logic [23:0] bin_fp,
    output logic        bin_fp_valid,
    output logic        fetch,
    output logic        block_now,
    // Block RAM port
    output logic [31:0] ram_addr,
    output logic        ram_en,
    output logic [3:0]  ram_we,
    output logic [31:0] ram_wdata,
    input  logic [31:0] ram_rdata
);
  wire core_resetn = rstn && core_run;

  logic        mem_valid, mem_instr, mem_ready;
  logic [31:0] mem_addr, mem_wdata, mem_rdata;
  logic [3:0]  mem_wstrb;

  picorv32 #(
      .ENABLE_COUNTERS  (1),
      .ENABLE_REGS_16_31(1),
      .BARREL_SHIFTER   (1),
      .COMPRESSED_ISA   (0),   // DeadDialect does not remap RVC yet
      .ENABLE_MUL       (0),
      .ENABLE_DIV       (0),
      .ENABLE_IRQ       (0),
      .CATCH_MISALIGN   (1),
      .CATCH_ILLINSN    (1),
      .PROGADDR_RESET   (32'h0000_0000),
      .STACKADDR        (STACKADDR)
  ) cpu (
      .clk      (clk),
      .resetn   (core_resetn),
      .trap     (trap),
      .mem_valid(mem_valid),
      .mem_instr(mem_instr),
      .mem_ready(mem_ready),
      .mem_addr (mem_addr),
      .mem_wdata(mem_wdata),
      .mem_wstrb(mem_wstrb),
      .mem_rdata(mem_rdata),
      .mem_la_read(), .mem_la_write(), .mem_la_addr(), .mem_la_wdata(), .mem_la_wstrb(),
      .pcpi_valid(), .pcpi_insn(), .pcpi_rs1(), .pcpi_rs2(),
      .pcpi_wr(1'b0), .pcpi_rd(32'b0), .pcpi_wait(1'b0), .pcpi_ready(1'b0),
      .irq(32'b0), .eoi(),
      .trace_valid(), .trace_data()
  );

  // One-cycle block RAM handshake, as in PicoSoC.
  wire in_ram = mem_addr < MEM_BYTES;
  always_ff @(posedge clk) begin
    if (!core_resetn) mem_ready <= 1'b0;
    else              mem_ready <= mem_valid && !mem_ready;
  end
  assign ram_addr  = mem_addr;
  assign ram_en    = mem_valid && !mem_ready && in_ram;
  assign ram_we    = ram_en ? mem_wstrb : 4'b0;
  assign ram_wdata = mem_wdata;

  // Hold the out-of-range flag for the response cycle.
  logic resp_in_ram;
  always_ff @(posedge clk) if (mem_valid && !mem_ready) resp_in_ram <= in_ram;
  wire [31:0] raw = resp_in_ram ? ram_rdata : 32'b0;

  // DeadDialect fetch filter
  logic [31:0] insn_std, insn_op;
  dd_remap remap (
      .insn_in     (raw),
      .op_rev      (op_rev),
      .reg_rev     (reg_rev),
      .insn_out    (insn_std),
      .insn_op_only(insn_op)
  );

  assign fetch = mem_valid && mem_instr && mem_ready;
  dd_fp_guard guard (
      .clk         (clk),
      .rst         (!core_resetn),
      .fp_active   (fp_active),
      .fp_key      (fp_key),
      .strict      (strict),
      .window      (window),
      .fetch       (fetch),
      .insn        (remap_en ? insn_op : raw),
      .block_now   (block_now),
      .blocked     (blocked),
      .checked     (fp_checked),
      .bin_fp      (bin_fp),
      .bin_fp_valid(bin_fp_valid)
  );

  always_comb begin
    mem_rdata = raw;
    if (mem_instr) begin
      if (block_now)     mem_rdata = 32'h0000_0000;
      else if (remap_en) mem_rdata = insn_std;
    end
  end
endmodule
