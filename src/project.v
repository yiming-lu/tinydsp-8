// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module tt_um_yiminglu_tinydsp8 (
    input wire [7:0] ui_in,
    output reg [7:0] uo_out,
    input wire [7:0] uio_in,
    output wire [7:0] uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    localparam IDLE = 2'd0, MULTIPLY = 2'd1, COMMIT = 2'd2;

    wire [2:0] addr = uio_in[2:0];
    wire write_cycle = ena && uio_in[3];
    reg [1:0] state;
    reg [7:0] operand_a, operand_b;
    reg [7:0] config_reg;
    reg mac, done, overflow;
    reg [15:0] saved_product;
    reg signed [23:0] accumulator;

    wire command = rst_n && write_cycle && addr == 3'd3 && state == IDLE;
    wire start = command && (ui_in == 8'd1 || ui_in == 8'd2);
    wire last;
    wire [15:0] product;
    wire _unused_mul_busy;
    mul8_iter mul (
        .clk(clk), .rst_n(rst_n), .ena(ena), .start(start),
        .a(operand_a), .b(operand_b),
        .busy(_unused_mul_busy), .last(last), .product(product)
    );

    wire [23:0] product_ext = {{8{saved_product[15]}}, saved_product};
    wire [23:0] sum = (mac ? accumulator : 24'b0) + product_ext;
    wire sum_overflow = mac && accumulator[23] == product_ext[23]
                             && sum[23] != accumulator[23];
    wire [23:0] limit = accumulator[23] ? 24'h800000 : 24'h7fffff;
    wire signed [23:0] shifted = accumulator >>> config_reg[4:0];
    wire signed [23:0] activated = config_reg[5] && shifted[23] ? 24'sd0 : shifted;
    wire [23:0] result = !config_reg[7] ? activated :
                         activated > 24'sd127 ? 24'h00007f :
                         activated < -24'sd128 ? 24'hffff80 : activated;

    always @(posedge clk) begin
        if (!rst_n) begin
            state <= IDLE;
            operand_a <= 0;
            operand_b <= 0;
            config_reg <= 0;
            mac <= 0;
            done <= 0;
            overflow <= 0;
            saved_product <= 0;
            accumulator <= 0;
        end else if (ena) begin
            case (state)
                IDLE: if (write_cycle) begin
                    case (addr)
                        3'd0: operand_a <= ui_in;
                        3'd1: operand_b <= ui_in;
                        3'd2: config_reg <= ui_in;
                        3'd3: case (ui_in)
                            8'd1, 8'd2: begin
                                mac <= ui_in == 8'd2;
                                state <= MULTIPLY;
                                done <= 0;
                                overflow <= 0;
                            end
                            8'd3: begin
                                accumulator <= 0;
                                done <= 0;
                                overflow <= 0;
                            end
                            default: begin end
                        endcase
                        default: begin end
                    endcase
                end
                MULTIPLY: if (last) begin
                    saved_product <= product;
                    state <= COMMIT;
                end
                COMMIT: begin
                    accumulator <= config_reg[6] && sum_overflow ? limit : sum;
                    done <= 1;
                    overflow <= sum_overflow;
                    state <= IDLE;
                end
                default: state <= IDLE;
            endcase
        end
    end

    always @* begin
        case (addr)
            3'd0: uo_out = result[7:0];
            3'd1: uo_out = result[15:8];
            3'd2: uo_out = result[23:16];
            3'd3: uo_out = {5'b0, overflow, done, state != IDLE};
            3'd4: uo_out = accumulator[7:0];
            3'd5: uo_out = accumulator[15:8];
            3'd6: uo_out = accumulator[23:16];
            3'd7: uo_out = config_reg;
        endcase
    end

    assign uio_out = {2'b0, done, state != IDLE, 4'b0};
    assign uio_oe = 8'b00110000;
    wire _unused = &{uio_in[7:4], 1'b0};
endmodule

`default_nettype wire
