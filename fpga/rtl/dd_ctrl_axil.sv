// DeadDialect control and keyring registers (AXI4-Lite slave, 4 KiB).
//
//   0x000 CTRL     rw  [0] core_run (0 holds the core in reset)
//                      [1] remap_en (0: tables bypassed, standard machine)
//                      [2] fp_active (keyring has a fingerprint)
//                      [3] strict (block before any unfingerprinted insn)
//                      [7:4] window (fingerprint search, 1..8; reset 8)
//   0x004 STATUS   ro  [0] trap  [1] blocked  [2] fp_checked  [3] bin_fp_valid
//   0x008 FP       rw  [23:0] keyring fingerprint
//   0x00C BIN_FP   ro  [23:0] fingerprint found in the running binary
//   0x010 FETCHES  ro  instruction fetches since core_run rose
//   0x014 CYCLES   ro  clock cycles since core_run rose
//   0x018 ID       ro  0x44440001 ("DD", version 1)
//   0x01C DELIVERED ro instruction words passed to the core unblocked
//   0x200+4*i OPMAP[i] rw [6:0] standard opcode for remapped opcode i (0..127)
//   0x400+4*i REGMAP[i] rw [4:0] standard register for remapped register i (0..31)
// Tables reset to identity. Write them while core_run is 0; rewriting them
// and pulsing core_run is the hardware equivalent of a session rotation.
module dd_ctrl_axil (
    input  logic        clk,
    input  logic        rstn,
    // AXI4-Lite slave
    input  logic [11:0] s_axi_awaddr,
    input  logic        s_axi_awvalid,
    output logic        s_axi_awready,
    input  logic [31:0] s_axi_wdata,
    input  logic [3:0]  s_axi_wstrb,
    input  logic        s_axi_wvalid,
    output logic        s_axi_wready,
    output logic [1:0]  s_axi_bresp,
    output logic        s_axi_bvalid,
    input  logic        s_axi_bready,
    input  logic [11:0] s_axi_araddr,
    input  logic        s_axi_arvalid,
    output logic        s_axi_arready,
    output logic [31:0] s_axi_rdata,
    output logic [1:0]  s_axi_rresp,
    output logic        s_axi_rvalid,
    input  logic        s_axi_rready,
    // To the core / remap unit
    output logic        core_run,
    output logic        remap_en,
    output logic        fp_active,
    output logic        strict,
    output logic [3:0]  window,
    output logic [23:0] fp_key,
    output logic [128*7-1:0] op_rev,
    output logic [32*5-1:0]  reg_rev,
    // Status
    input  logic        trap,
    input  logic        blocked,
    input  logic        fp_checked,
    input  logic [23:0] bin_fp,
    input  logic        bin_fp_valid,
    input  logic        fetch,
    input  logic        block_now
);
  logic [31:0] fetches, cycles, delivered;
  logic [11:0] awaddr;
  logic        aw_ok, w_ok;
  logic [31:0] wdata;

  // Write channel: accept address and data in any order, respond once both are in.
  assign s_axi_awready = !aw_ok && !s_axi_bvalid;
  assign s_axi_wready  = !w_ok && !s_axi_bvalid;
  assign s_axi_bresp   = 2'b00;
  assign s_axi_rresp   = 2'b00;

  integer i;
  always_ff @(posedge clk) begin
    if (!rstn) begin
      aw_ok <= 1'b0; w_ok <= 1'b0; s_axi_bvalid <= 1'b0;
      core_run <= 1'b0; remap_en <= 1'b0; fp_active <= 1'b0; strict <= 1'b0;
      window <= 4'd8; fp_key <= '0;
      for (i = 0; i < 128; i = i + 1) op_rev[i*7 +: 7] <= i[6:0];
      for (i = 0; i < 32; i = i + 1) reg_rev[i*5 +: 5] <= i[4:0];
    end else begin
      if (s_axi_awvalid && s_axi_awready) begin aw_ok <= 1'b1; awaddr <= s_axi_awaddr; end
      if (s_axi_wvalid && s_axi_wready) begin w_ok <= 1'b1; wdata <= s_axi_wdata; end
      if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 1'b0;
      if (aw_ok && w_ok) begin
        aw_ok <= 1'b0; w_ok <= 1'b0; s_axi_bvalid <= 1'b1;
        case (awaddr[11:9])
          3'b000: case (awaddr[8:2])
            7'h00: {window, strict, fp_active, remap_en, core_run} <= wdata[7:0];
            7'h02: fp_key <= wdata[23:0];
            default: ;
          endcase
          3'b001: op_rev[awaddr[8:2]*7 +: 7] <= wdata[6:0];
          3'b010: if (awaddr[8:7] == 2'b00) reg_rev[awaddr[6:2]*5 +: 5] <= wdata[4:0];
          default: ;
        endcase
      end
    end
  end

  // Read channel: one outstanding read.
  assign s_axi_arready = !s_axi_rvalid;
  always_ff @(posedge clk) begin
    if (!rstn) begin
      s_axi_rvalid <= 1'b0; s_axi_rdata <= '0;
    end else if (s_axi_arvalid && s_axi_arready) begin
      s_axi_rvalid <= 1'b1;
      s_axi_rdata <= '0;
      case (s_axi_araddr[11:9])
        3'b000: case (s_axi_araddr[8:2])
          7'h00: s_axi_rdata <= {24'b0, window, strict, fp_active, remap_en, core_run};
          7'h01: s_axi_rdata <= {28'b0, bin_fp_valid, fp_checked, blocked, trap};
          7'h02: s_axi_rdata <= {8'b0, fp_key};
          7'h03: s_axi_rdata <= {8'b0, bin_fp};
          7'h04: s_axi_rdata <= fetches;
          7'h05: s_axi_rdata <= cycles;
          7'h06: s_axi_rdata <= 32'h44440001;
          7'h07: s_axi_rdata <= delivered;
          default: ;
        endcase
        3'b001: s_axi_rdata <= {25'b0, op_rev[s_axi_araddr[8:2]*7 +: 7]};
        3'b010: if (s_axi_araddr[8:7] == 2'b00) s_axi_rdata <= {27'b0, reg_rev[s_axi_araddr[6:2]*5 +: 5]};
        default: ;
      endcase
    end else if (s_axi_rvalid && s_axi_rready) begin
      s_axi_rvalid <= 1'b0;
    end
  end

  always_ff @(posedge clk) begin
    if (!rstn || !core_run) begin
      fetches <= '0; cycles <= '0; delivered <= '0;
    end else begin
      cycles <= cycles + 1;
      if (fetch) fetches <= fetches + 1;
      if (fetch && !block_now) delivered <= delivered + 1;
    end
  end
endmodule
