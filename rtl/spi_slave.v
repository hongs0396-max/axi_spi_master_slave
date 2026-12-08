`timescale 1ns / 1ps

module spi_slave(
    input  wire clk,
    input  wire rst_n,
    // internal signal
    input  wire [7:0] tx_data,   // byte to send back to master (latched at ss_n falling)
    output wire [7:0] rx_data,
    output wire busy,
    output wire done,            // 1-clock pulse when 8 bits received
    // external port
    input  wire sclk,
    input  wire mosi,
    output wire miso,
    input  wire ss_n
    );
    localparam IDLE = 0, DATA = 1;
    reg state;

    // 3-stage synchronizers (async SCLK/MOSI/SS_n -> clk domain)
    reg [2:0] sclk_sync, ss_sync;
    reg [1:0] mosi_sync;

    always @(posedge clk, negedge rst_n) begin
        if(!rst_n) begin
            sclk_sync <= 3'b000;
            ss_sync   <= 3'b111;
            mosi_sync <= 2'b11;
        end else begin
            sclk_sync <= {sclk_sync[1:0], sclk};
            ss_sync   <= {ss_sync[1:0],   ss_n};
            mosi_sync <= {mosi_sync[0],   mosi};
        end
    end

    wire sclk_rise = (sclk_sync[2:1] == 2'b01);
    wire sclk_fall = (sclk_sync[2:1] == 2'b10);
    wire ss_fall   = (ss_sync[2:1]   == 2'b10);
    wire ss_rise   = (ss_sync[2:1]   == 2'b01);
    wire mosi_s    = mosi_sync[1];

    reg busy_r, done_r, miso_r;
    reg [7:0] tx_shift_reg, rx_shift_reg;
    reg [7:0] rx_data_r;
    reg [2:0] bit_cnt;

    assign busy    = busy_r;
    assign done    = done_r;
    assign miso    = miso_r;
    assign rx_data = rx_data_r;

    always @(posedge clk, negedge rst_n) begin
        if(!rst_n) begin
            state        <= IDLE;
            busy_r       <= 1'b0;
            done_r       <= 1'b0;
            miso_r       <= 1'b1;
            tx_shift_reg <= 0;
            rx_shift_reg <= 0;
            rx_data_r    <= 0;
            bit_cnt      <= 0;
        end else begin
            done_r <= 1'b0;
            case(state)
                IDLE: begin
                    busy_r <= 1'b0;
                    miso_r <= 1'b1;
                    if(ss_fall) begin
                        state        <= DATA;
                        busy_r       <= 1'b1;
                        bit_cnt      <= 0;
                        // first bit must be on MISO before the first SCLK rising edge
                        miso_r       <= tx_data[7];
                        tx_shift_reg <= {tx_data[6:0], 1'b0};
                    end
                end
                DATA: begin
                    if(ss_rise) begin                 // master aborted / finished
                        state <= IDLE;
                    end else if(sclk_rise) begin      // receive (sample MOSI)
                        rx_shift_reg <= {rx_shift_reg[6:0], mosi_s};
                        if(bit_cnt == 7) begin
                            rx_data_r <= {rx_shift_reg[6:0], mosi_s};
                            done_r    <= 1'b1;
                            state     <= IDLE;
                        end else begin
                            bit_cnt <= bit_cnt + 1;
                        end
                    end else if(sclk_fall) begin      // transmit (shift MISO)
                        miso_r       <= tx_shift_reg[7];
                        tx_shift_reg <= {tx_shift_reg[6:0], 1'b0};
                    end
                end
                default: state <= IDLE;
            endcase
        end
    end

endmodule