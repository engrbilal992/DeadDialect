// ZCU102 top: the PS block design (program RAM, AXI-Lite to the keyring
// registers, clock and reset) plus the DeadDialect PicoRV32 SoC.
// No PL pins are used; the PS loads programs and keyrings and reads results.
module dd_zcu102_top;
  logic        clk, resetn;
  logic [31:0] bram_addr, bram_din, bram_dout;
  logic        bram_en;
  logic [3:0]  bram_we;
  logic [31:0] awaddr, araddr, wdata, rdata;
  logic        awvalid, awready, wvalid, wready, bvalid, bready;
  logic        arvalid, arready, rvalid, rready;
  logic [3:0]  wstrb;
  logic [1:0]  bresp, rresp;

  dd_bd_wrapper bd (
      .clk(clk), .resetn(resetn),
      .BRAM_PORTB_addr(bram_addr), .BRAM_PORTB_clk(clk), .BRAM_PORTB_din(bram_din),
      .BRAM_PORTB_dout(bram_dout), .BRAM_PORTB_en(bram_en), .BRAM_PORTB_rst(1'b0),
      .BRAM_PORTB_we(bram_we),
      .M_AXI_CTRL_awaddr(awaddr), .M_AXI_CTRL_awvalid(awvalid), .M_AXI_CTRL_awready(awready),
      .M_AXI_CTRL_wdata(wdata), .M_AXI_CTRL_wstrb(wstrb), .M_AXI_CTRL_wvalid(wvalid),
      .M_AXI_CTRL_wready(wready), .M_AXI_CTRL_bresp(bresp), .M_AXI_CTRL_bvalid(bvalid),
      .M_AXI_CTRL_bready(bready), .M_AXI_CTRL_araddr(araddr), .M_AXI_CTRL_arvalid(arvalid),
      .M_AXI_CTRL_arready(arready), .M_AXI_CTRL_rdata(rdata), .M_AXI_CTRL_rresp(rresp),
      .M_AXI_CTRL_rvalid(rvalid), .M_AXI_CTRL_rready(rready));

  logic core_run, remap_en, fp_active, strict;
  logic [3:0] window;
  logic [23:0] fp_key, bin_fp;
  logic [128*7-1:0] op_rev;
  logic [32*5-1:0] reg_rev;
  logic trap, blocked, fp_checked, bin_fp_valid, fetch, block_now;

  dd_ctrl_axil ctrl (
      .clk(clk), .rstn(resetn),
      .s_axi_awaddr(awaddr[11:0]), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
      .s_axi_wdata(wdata), .s_axi_wstrb(wstrb), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
      .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
      .s_axi_araddr(araddr[11:0]), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
      .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
      .core_run(core_run), .remap_en(remap_en), .fp_active(fp_active), .strict(strict),
      .window(window), .fp_key(fp_key), .op_rev(op_rev), .reg_rev(reg_rev),
      .trap(trap), .blocked(blocked), .fp_checked(fp_checked), .bin_fp(bin_fp),
      .bin_fp_valid(bin_fp_valid), .fetch(fetch), .block_now(block_now));

  dd_picorv32_soc soc (
      .clk(clk), .rstn(resetn), .core_run(core_run), .remap_en(remap_en),
      .fp_active(fp_active), .strict(strict), .window(window), .fp_key(fp_key),
      .op_rev(op_rev), .reg_rev(reg_rev), .trap(trap), .blocked(blocked),
      .fp_checked(fp_checked), .bin_fp(bin_fp), .bin_fp_valid(bin_fp_valid), .fetch(fetch), .block_now(block_now),
      .ram_addr(bram_addr), .ram_en(bram_en), .ram_we(bram_we), .ram_wdata(bram_din),
      .ram_rdata(bram_dout));
endmodule
