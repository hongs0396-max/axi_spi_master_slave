`timescale 1ns / 1ps

module tb_axi_spi;
    logic clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    logic [3:0]  awaddr, araddr;
    logic        awvalid, wvalid, bready, arvalid, rready;
    logic [31:0] wdata;
    logic        awready, wready, bvalid, arready, rvalid;
    logic [1:0]  bresp, rresp;
    logic [31:0] rdata;
    wire sclk, mosi, ss_n;

    int start_cnt = 0;
    int errors = 0;

    spi_master_v1_0 dut (
        .sclk(sclk), .mosi(mosi), .miso(mosi), .ss_n(ss_n),
        .s00_axi_aclk(clk), .s00_axi_aresetn(rst_n),
        .s00_axi_awaddr(awaddr), .s00_axi_awprot(3'b0), .s00_axi_awvalid(awvalid), .s00_axi_awready(awready),
        .s00_axi_wdata(wdata), .s00_axi_wstrb(4'hf), .s00_axi_wvalid(wvalid), .s00_axi_wready(wready),
        .s00_axi_bresp(bresp), .s00_axi_bvalid(bvalid), .s00_axi_bready(bready),
        .s00_axi_araddr(araddr), .s00_axi_arprot(3'b0), .s00_axi_arvalid(arvalid), .s00_axi_arready(arready),
        .s00_axi_rdata(rdata), .s00_axi_rresp(rresp), .s00_axi_rvalid(rvalid), .s00_axi_rready(rready)
    );

    // count start pulses
    always @(posedge clk) if (dut.start) start_cnt++;

    task automatic axi_write(input [3:0] addr, input [31:0] data);
        @(posedge clk);
        awaddr <= addr; awvalid <= 1; wdata <= data; wvalid <= 1; bready <= 1;
        do @(posedge clk); while (!(awready && wready));
        awvalid <= 0; wvalid <= 0;
        while (!bvalid) @(posedge clk);
        @(posedge clk); bready <= 0;
    endtask

    task automatic axi_read(input [3:0] addr, output [31:0] data);
        @(posedge clk);
        araddr <= addr; arvalid <= 1; rready <= 1;
        do @(posedge clk); while (!arready);
        arvalid <= 0;
        while (!rvalid) @(posedge clk);
        data = rdata;
        @(posedge clk); rready <= 0;
    endtask

    task automatic spi_xfer(input [7:0] tx);
        logic [31:0] sr, rd;
        int cnt0;
        cnt0 = start_cnt;
        axi_write(4'h8, tx);                    // TDR write -> start
        do axi_read(4'h4, sr); while (sr[0]);   // poll busy
        axi_read(4'hC, rd);                     // RDR
        if (rd[7:0] !== tx || start_cnt - cnt0 != 1) begin
            errors++;
            $display("FAIL tx=%h rx=%h starts=%0d", tx, rd[7:0], start_cnt - cnt0);
        end else
            $display("PASS tx=%h rx=%h starts=%0d", tx, rd[7:0], start_cnt - cnt0);
    endtask

    initial begin
        logic [31:0] cr;
        {awvalid, wvalid, bready, arvalid, rready} = 0;
        awaddr = 0; araddr = 0; wdata = 0;
        repeat (5) @(posedge clk); rst_n = 1;

        axi_write(4'h0, 32'd4);           // CR: clk_div = 4
        axi_read (4'h0, cr);
        $display("CR readback = %0d", cr);

        spi_xfer(8'hAA);
        spi_xfer(8'h55);
        spi_xfer(8'h3C);
        spi_xfer(8'hFF);
        spi_xfer(8'h00);

        // idle check: no extra transfers after the last one
        repeat (200) @(posedge clk);
        $display("total starts = %0d (expect 5), errors = %0d", start_cnt, errors);
        $finish;
    end
endmodule