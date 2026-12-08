`timescale 1ns / 1ps

module tb_spi_fnd;
    logic clk = 0, reset;
    always #5 clk = ~clk;

    logic       m_start;
    logic [7:0] m_tx, m_rx;
    logic       m_busy, m_done;
    wire sclk, mosi, miso, ss_n;
    wire [3:0] fnd_com;
    wire [7:0] fnd_data;

    int errors = 0;
    logic [7:0] prev_tx;
    logic fast_scan = 0;

    // sim speed-up only: skip most of the 1 kHz divider count during the scan check
    always @(negedge clk)
        if (fast_scan && dut.U_FND_DISPLAY.U_CLK_DIV.counter_reg < 16'd49990)
            dut.U_FND_DISPLAY.U_CLK_DIV.counter_reg = 16'd49990;

    spi_master u_m (
        .clk(clk), .rst_n(~reset), .clk_div(8'd4), .start(m_start),
        .tx_data(m_tx), .rx_data(m_rx), .busy(m_busy), .done(m_done),
        .sclk(sclk), .mosi(mosi), .miso(miso), .ss_n(ss_n)
    );

    spi_fnd_controller dut (
        .clk(clk), .reset(reset),
        .sclk(sclk), .mosi(mosi), .miso(miso), .ss_n(ss_n),
        .fnd_com(fnd_com), .fnd_data(fnd_data)
    );

    function automatic [7:0] seg7(input [3:0] v);
        case (v)
            4'h0: seg7 = 8'hc0; 4'h1: seg7 = 8'hf9; 4'h2: seg7 = 8'ha4; 4'h3: seg7 = 8'hb0;
            4'h4: seg7 = 8'h99; 4'h5: seg7 = 8'h92; 4'h6: seg7 = 8'h82; 4'h7: seg7 = 8'hf8;
            4'h8: seg7 = 8'h80; 4'h9: seg7 = 8'h90; 4'ha: seg7 = 8'h88; 4'hb: seg7 = 8'h83;
            4'hc: seg7 = 8'hc6; 4'hd: seg7 = 8'ha1; 4'he: seg7 = 8'h7f; default: seg7 = 8'hff;
        endcase
    endfunction

    task automatic send(input [7:0] b);
        m_tx = b;
        m_start = 1;
        @(posedge clk);
        m_start = 0;
        wait (m_done);
        @(posedge clk);
        if (m_rx !== prev_tx) begin
            errors++;
            $display("  FAIL echo: sent %h, got %h (expect %h)", b, m_rx, prev_tx);
        end
        prev_tx = b;
        repeat (10) @(posedge clk);
    endtask

    task automatic frame(input [7:0] s1, s2, s3, s4);
        send(8'hA5); send(s1); send(s2); send(s3); send(s4);
    endtask

    // check internal display registers
    task automatic check_disp(input string name, input [4:0] e1, e2, e3, e4);
        if ({dut.U_FSM.disp1, dut.U_FSM.disp2, dut.U_FSM.disp3, dut.U_FSM.disp4} !== {e1, e2, e3, e4}) begin
            errors++;
            $display("FAIL %-22s disp = %h %h %h %h (expect %h %h %h %h)", name,
                dut.U_FSM.disp1, dut.U_FSM.disp2, dut.U_FSM.disp3, dut.U_FSM.disp4, e1, e2, e3, e4);
        end else
            $display("PASS %-22s disp = %h %h %h %h", name,
                dut.U_FSM.disp1, dut.U_FSM.disp2, dut.U_FSM.disp3, dut.U_FSM.disp4);
    endtask

    // check real FND pins over one full scan (8 positions)
    task automatic check_scan(input [4:0] e1, e2, e3, e4);
        logic [4:0] exp_seg [4];
        int idx, ok;
        exp_seg[0] = e4; exp_seg[1] = e3; exp_seg[2] = e2; exp_seg[3] = e1;   // com0 = rightmost
        ok = 1;
        for (int k = 0; k < 8; k++) begin
            @(dut.U_FND_DISPLAY.w_digit_sel);
            #100;
            idx = (fnd_com == 4'b1110) ? 0 : (fnd_com == 4'b1101) ? 1 : (fnd_com == 4'b1011) ? 2 : 3;
            if (dut.U_FND_DISPLAY.w_digit_sel < 4) begin
                if (fnd_data !== seg7(exp_seg[idx][3:0])) ok = 0;
            end else begin
                if (fnd_data !== (exp_seg[idx][4] ? 8'h7f : 8'hff)) ok = 0;
            end
        end
        if (!ok) begin errors++; $display("FAIL FND scan"); end
        else $display("PASS FND scan (pins match for all 8 positions)");
    endtask

    initial begin
        reset = 0; #1 reset = 1;
        m_start = 0; m_tx = 0; prev_tx = 8'h00;
        repeat (5) @(posedge clk); reset = 0;
        repeat (5) @(posedge clk);

        check_disp("after reset (blank)", 5'h0f, 5'h0f, 5'h0f, 5'h0f);

        frame(8'h01, 8'h02, 8'h03, 8'h04);
        check_disp("frame 1234", 5'h01, 5'h02, 5'h03, 5'h04);

        send(8'h09); send(8'h09);
        check_disp("data w/o header ignored", 5'h01, 5'h02, 5'h03, 5'h04);

        send(8'hA5); send(8'h07); send(8'h07);
        check_disp("partial frame no update", 5'h01, 5'h02, 5'h03, 5'h04);

        frame(8'h05, 8'h06, 8'h07, 8'h08);
        check_disp("resync after partial", 5'h05, 5'h06, 5'h07, 5'h08);

        frame(8'h01, 8'h12, 8'h03, 8'h04);
        check_disp("dot on 2nd digit (12.34)", 5'h01, 5'h12, 5'h03, 5'h04);

        fast_scan = 1;
        check_scan(5'h01, 5'h12, 5'h03, 5'h04);

        $display("errors = %0d", errors);
        $finish;
    end
endmodule