// Testbench: dd_ctrl_axil + dd_picorv32_soc + 64 KiB block RAM model.
// Plusargs: +img=<hex words> +cfg=<"addr data" hex lines, AXI-Lite writes>
//           +max=<cycles>. Prints one RESULT line for run_scenarios.py.
`timescale 1ns/1ps
module tb_dd;
  localparam WORDS = 64 * 1024 / 4;
  logic clk = 0, rstn = 0;
  always #5 clk = ~clk;

  // AXI-Lite
  logic [11:0] awaddr, araddr; logic awvalid, awready, wvalid, wready, bvalid, bready;
  logic arvalid, arready, rvalid, rready; logic [31:0] wdata, rdata; logic [1:0] bresp, rresp;

  logic core_run, remap_en, fp_active, strict; logic [3:0] window; logic [23:0] fp_key;
  logic [128*7-1:0] op_rev; logic [32*5-1:0] reg_rev;
  logic trap, blocked, fp_checked, bin_fp_valid, fetch, block_now; logic [23:0] bin_fp;
  logic [31:0] ram_addr, ram_wdata, ram_rdata; logic ram_en; logic [3:0] ram_we;

  dd_ctrl_axil ctrl (
    .clk(clk), .rstn(rstn),
    .s_axi_awaddr(awaddr), .s_axi_awvalid(awvalid), .s_axi_awready(awready),
    .s_axi_wdata(wdata), .s_axi_wstrb(4'hF), .s_axi_wvalid(wvalid), .s_axi_wready(wready),
    .s_axi_bresp(bresp), .s_axi_bvalid(bvalid), .s_axi_bready(bready),
    .s_axi_araddr(araddr), .s_axi_arvalid(arvalid), .s_axi_arready(arready),
    .s_axi_rdata(rdata), .s_axi_rresp(rresp), .s_axi_rvalid(rvalid), .s_axi_rready(rready),
    .core_run(core_run), .remap_en(remap_en), .fp_active(fp_active), .strict(strict),
    .window(window), .fp_key(fp_key), .op_rev(op_rev), .reg_rev(reg_rev),
    .trap(trap), .blocked(blocked), .fp_checked(fp_checked), .bin_fp(bin_fp),
    .bin_fp_valid(bin_fp_valid), .fetch(fetch), .block_now(block_now));

  dd_picorv32_soc soc (
    .clk(clk), .rstn(rstn), .core_run(core_run), .remap_en(remap_en),
    .fp_active(fp_active), .strict(strict), .window(window), .fp_key(fp_key),
    .op_rev(op_rev), .reg_rev(reg_rev), .trap(trap), .blocked(blocked),
    .fp_checked(fp_checked), .bin_fp(bin_fp), .bin_fp_valid(bin_fp_valid), .fetch(fetch), .block_now(block_now),
    .ram_addr(ram_addr), .ram_en(ram_en), .ram_we(ram_we), .ram_wdata(ram_wdata),
    .ram_rdata(ram_rdata));

  // Block RAM, one-cycle read, write-first
  logic [31:0] mem [0:WORDS-1];
  wire [13:0] wa = ram_addr[15:2];
  always_ff @(posedge clk) if (ram_en) begin
    if (ram_we[0]) mem[wa][7:0]   <= ram_wdata[7:0];
    if (ram_we[1]) mem[wa][15:8]  <= ram_wdata[15:8];
    if (ram_we[2]) mem[wa][23:16] <= ram_wdata[23:16];
    if (ram_we[3]) mem[wa][31:24] <= ram_wdata[31:24];
    ram_rdata <= mem[wa];
  end

  always @(posedge clk) if (fetch && $test$plusargs("trace"))
    $display("FETCH %08h raw %08h -> core %08h block %0d", soc.mem_addr, soc.raw, soc.mem_rdata, soc.block_now);

  // Hash of the instruction words the core received, after the fetch filter.
  logic [31:0] ihash = 0;
  always @(posedge clk) if (fetch) ihash <= {ihash[30:0], ihash[31]} ^ soc.mem_rdata;

  task automatic axi_write(input [11:0] a, input [31:0] d);
    @(negedge clk); awaddr = a; wdata = d; awvalid = 1; wvalid = 1; bready = 1;
    while (awvalid || wvalid) begin
      @(posedge clk);
      if (awready) awvalid <= 0;
      if (wready) wvalid <= 0;
      @(negedge clk);
    end
    while (!bvalid) @(negedge clk);
    @(posedge clk); @(negedge clk); bready = 0;
  endtask

  task automatic axi_read(input [11:0] a, output [31:0] d);
    @(negedge clk); araddr = a; arvalid = 1; rready = 1;
    @(posedge clk); while (!arready) @(posedge clk);
    @(negedge clk); arvalid = 0;
    while (!rvalid) @(negedge clk);
    d = rdata; @(posedge clk); @(negedge clk); rready = 0;
  endtask

  integer i, f, n, maxc, cyc; reg [1023:0] img, cfg; reg [31:0] a, d, st, bfp, fet, ctl, dlv;
  reg [8*240-1:0] msg; integer c;
  initial begin
    {awvalid, wvalid, bready, arvalid, rready} = 0;
    if (!$value$plusargs("img=%s", img)) $fatal(1, "+img");
    if (!$value$plusargs("cfg=%s", cfg)) $fatal(1, "+cfg");
    if (!$value$plusargs("max=%d", maxc)) maxc = 200000;
    for (i = 0; i < WORDS; i = i + 1) mem[i] = 0;
    $readmemh(img, mem);
    repeat (5) @(posedge clk); rstn = 1; repeat (2) @(posedge clk);
    axi_read(12'h018, d);
    if (d !== 32'h44440001) $fatal(1, "bad ID %h", d);
    f = $fopen(cfg, "r");
    while ($fscanf(f, "%h %h\n", a, d) == 2) axi_write(a[11:0], d);
    $fclose(f);
    // Read back one table entry to check the register path
    axi_read(12'h000, ctl);
    for (cyc = 0; cyc < maxc && mem[16'hFFFC >> 2] !== 32'h4B4F4444 && !trap; cyc = cyc + 1)
      @(posedge clk);
    repeat (4) @(posedge clk);
    axi_read(12'h004, st); axi_read(12'h00C, bfp); axi_read(12'h010, fet); axi_read(12'h01C, dlv);
    msg = 0;
    for (c = 0; c < 240; c = c + 1) begin
      d = mem[(16'hFF00 + c) >> 2] >> (8 * (c % 4));
      if (d[7:0] == 0) c = 240; else msg = {msg[8*239-1:0], d[7:0]};
    end
    $display("RESULT ctrl=%h done=%0d trap=%0d blocked=%0d checked=%0d binfp_valid=%0d binfp=%06h fetches=%0d delivered=%0d issued=%0d ihash=%08h cycles=%0d result=%08h msg=%0s",
             ctl, mem[16'hFFFC >> 2] === 32'h4B4F4444, st[0], st[1], st[2], st[3], bfp[23:0], fet, dlv, soc.cpu.count_instr[31:0], ihash, cyc,
             mem[16'hFFF0 >> 2], msg);
    $finish;
  end
endmodule
