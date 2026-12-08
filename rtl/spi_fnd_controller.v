`timescale 1ns / 1ps

// SPI FND Controller
//   Frame : [CMD=0xA5] [SEG1] [SEG2] [SEG3] [SEG4]   (5 SPI bytes)
//   SEGn  : [4] dot on/off, [3:0] value (0~9, A~D hex, E = dot only, F = blank)
//   SEG1 = leftmost digit, SEG4 = rightmost digit
//   MISO  : echoes the previously received byte

module spi_fnd_controller (
    input        clk,
    input        reset,      // active high (Basys3 button)
    // SPI
    input        sclk,
    input        mosi,
    output       miso,
    input        ss_n,
    // FND
    output [3:0] fnd_com,
    output [7:0] fnd_data
);

    wire [7:0] w_rx_data;
    wire       w_done;
    wire       w_busy;
    wire [4:0] w_seg1, w_seg2, w_seg3, w_seg4;

    spi_slave U_SPI_SLAVE (
        .clk    (clk),
        .rst_n  (~reset),
        .tx_data(w_rx_data),   // echo
        .rx_data(w_rx_data),
        .busy   (w_busy),
        .done   (w_done),
        .sclk   (sclk),
        .mosi   (mosi),
        .miso   (miso),
        .ss_n   (ss_n)
    );

    fnd_frame_fsm U_FSM (
        .clk    (clk),
        .reset  (reset),
        .rx_data(w_rx_data),
        .done   (w_done),
        .seg1   (w_seg1),
        .seg2   (w_seg2),
        .seg3   (w_seg3),
        .seg4   (w_seg4)
    );

    fnd_display U_FND_DISPLAY (
        .clk     (clk),
        .reset   (reset),
        .seg1    (w_seg1),
        .seg2    (w_seg2),
        .seg3    (w_seg3),
        .seg4    (w_seg4),
        .fnd_com (fnd_com),
        .fnd_data(fnd_data)
    );

endmodule



// IDLE -> SEG1 -> SEG2 -> SEG3 -> SEG4 -> IDLE
module fnd_frame_fsm (
    input            clk,
    input            reset,
    input      [7:0] rx_data,
    input            done,
    output     [4:0] seg1,
    output     [4:0] seg2,
    output     [4:0] seg3,
    output     [4:0] seg4
);
    localparam CMD = 8'hA5;
    localparam IDLE = 3'd0, SEG1 = 3'd1, SEG2 = 3'd2, SEG3 = 3'd3, SEG4 = 3'd4;

    reg [2:0] state;
    reg [4:0] buf1, buf2, buf3;          // shadow (frame in progress)
    reg [4:0] disp1, disp2, disp3, disp4; // shown on FND

    assign seg1 = disp1;
    assign seg2 = disp2;
    assign seg3 = disp3;
    assign seg4 = disp4;

    always @(posedge clk or posedge reset) begin
        if (reset) begin
            state <= IDLE;
            buf1  <= 0; buf2 <= 0; buf3 <= 0;
            disp1 <= 5'h0f; disp2 <= 5'h0f; disp3 <= 5'h0f; disp4 <= 5'h0f;  // blank
        end else if (done) begin
            if (rx_data == CMD) begin
                state <= SEG1;                 // header always restarts a frame
            end else begin
                case (state)
                    IDLE: state <= IDLE;       // ignore data until header
                    SEG1: begin buf1 <= rx_data[4:0]; state <= SEG2; end
                    SEG2: begin buf2 <= rx_data[4:0]; state <= SEG3; end
                    SEG3: begin buf3 <= rx_data[4:0]; state <= SEG4; end
                    SEG4: begin                // frame complete -> update all 4 at once
                        disp1 <= buf1;
                        disp2 <= buf2;
                        disp3 <= buf3;
                        disp4 <= rx_data[4:0];
                        state <= IDLE;
                    end
                    default: state <= IDLE;
                endcase
            end
        end
    end

endmodule



// Display path reused from fnd_controller.v
// (clk_div, counter_8, decoder_2x4, mux_8x1, bcd)
module fnd_display (
    input        clk,
    input        reset,
    input  [4:0] seg1,   // leftmost
    input  [4:0] seg2,
    input  [4:0] seg3,
    input  [4:0] seg4,   // rightmost
    output [3:0] fnd_com,
    output [7:0] fnd_data
);
    wire       w_1khz;
    wire [2:0] w_digit_sel;
    wire [3:0] w_bcd;

    clk_div U_CLK_DIV (
        .clk   (clk),
        .reset (reset),
        .o_1khz(w_1khz)
    );

    counter_8 U_COUNTER_8 (
        .clk      (w_1khz),
        .reset    (reset),
        .digit_sel(w_digit_sel)
    );

    decoder_2x4 U_DECODER_2X4 (
        .digit_sel(w_digit_sel[1:0]),
        .fnd_com  (fnd_com)
    );

    // sel 0~3 : digit value, sel 4~7 : dot overlay on the same digit
    mux_8x1 U_MUX_8X1 (
        .sel    (w_digit_sel),
        .in0    (seg4[3:0]),
        .in1    (seg3[3:0]),
        .in2    (seg2[3:0]),
        .in3    (seg1[3:0]),
        .in4    (seg4[4] ? 4'he : 4'hf),
        .in5    (seg3[4] ? 4'he : 4'hf),
        .in6    (seg2[4] ? 4'he : 4'hf),
        .in7    (seg1[4] ? 4'he : 4'hf),
        .mux_out(w_bcd)
    );

    bcd U_BCD (
        .bcd_in (w_bcd),
        .bcd_out(fnd_data)
    );

endmodule