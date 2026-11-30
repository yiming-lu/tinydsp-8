// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module tt_um_yiminglu_tinydsp8 (
    input wire [7:0] ui_in,
    output reg [7:0] uo_out,
    input wire [7:0] uio_in,
    output wire [7:0] uio_out, uio_oe,
    input wire ena, clk, rst_n
);
    localparam IDLE = 2'd0, MULTIPLY = 2'd1, COMMIT = 2'd2, REDUCE = 2'd3;
    localparam CMD_MUL = 8'd1, CMD_MAC = 8'd2, CMD_CLEAR = 8'd3,
               CMD_PAIR_MUL = 8'd4, CMD_PAIR_MAC = 8'd5, CMD_FIR = 8'd6,
               CMD_CLEAR_HISTORY = 8'd7, CMD_ROUND_ON = 8'd8, CMD_ROUND_OFF = 8'd9;

    wire [2:0] addr = uio_in[2:0];
    wire write_cycle = ena && uio_in[3];
    reg [1:0] state;
    reg [7:0] operand_a, operand_b;
    reg [7:0] config_reg;
    reg round_enable;
    reg [7:0] operand_c, operand_d;
    reg [1:0] coefficient_index;
    reg [7:0] coefficient_0, coefficient_1, coefficient_2, coefficient_3;
    reg [7:0] history_1, history_2, history_3;
    reg mac, pair_mode, fir_mode, fir_second, done, overflow;
    reg [15:0] saved_product, saved_product_b;
    reg signed [16:0] first_pair;
    reg signed [17:0] reduced_product;
    reg signed [23:0] accumulator;

    wire command = rst_n && write_cycle && addr == 3'd3 && state == IDLE;
    wire start_single = command && (ui_in == CMD_MUL || ui_in == CMD_MAC);
    wire start_pair = command && (ui_in == CMD_PAIR_MUL || ui_in == CMD_PAIR_MAC);
    wire start_fir = command && ui_in == CMD_FIR;
    wire next_fir = rst_n && ena && state == REDUCE && fir_mode && !fir_second;
    wire last, last_b;
    wire [15:0] product, product_b;
    mul8_iter mul (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .start(start_single || start_pair || start_fir || next_fir),
        .a(next_fir ? history_2 : operand_a),
        .b(next_fir ? coefficient_2 : start_fir ? coefficient_0 : operand_b),
        .last(last), .product(product)
    );
    mul8_iter mul_b (
        .clk(clk), .rst_n(rst_n), .ena(ena),
        .start(start_pair || start_fir || next_fir),
        .a(next_fir ? history_3 : start_fir ? history_1 : operand_c),
        .b(next_fir ? coefficient_3 : start_fir ? coefficient_1 : operand_d),
        .last(last_b), .product(product_b)
    );

    wire signed [16:0] pair_sum = $signed({saved_product[15], saved_product})
                                 + $signed({saved_product_b[15], saved_product_b});
    wire signed [17:0] pair_ext = {pair_sum[16], pair_sum};
    wire signed [17:0] first_ext = {first_pair[16], first_pair};
    wire [23:0] product_ext = pair_mode ?
                             {{6{reduced_product[17]}}, reduced_product} :
                             {{8{saved_product[15]}}, saved_product};
    wire [23:0] sum = (mac ? accumulator : 24'b0) + product_ext;
    wire sum_overflow = mac && accumulator[23] == product_ext[23]
                             && sum[23] != accumulator[23];
    wire [23:0] limit = accumulator[23] ? 24'h800000 : 24'h7fffff;
    // The extra low bit lets the same shifter produce the integer and guard bit.
    // A guard of one rounds upward, including an exact half-LSB tie.
    wire signed [24:0] shift_with_guard = $signed({accumulator, 1'b0})
                                          >>> config_reg[4:0];
    wire signed [23:0] shifted = $signed(shift_with_guard[24:1])
                                 + $signed({23'b0, round_enable && shift_with_guard[0]});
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
            round_enable <= 0;
            operand_c <= 0;
            operand_d <= 0;
            coefficient_index <= 0;
            coefficient_0 <= 0;
            coefficient_1 <= 0;
            coefficient_2 <= 0;
            coefficient_3 <= 0;
            history_1 <= 0;
            history_2 <= 0;
            history_3 <= 0;
            mac <= 0;
            pair_mode <= 0;
            fir_mode <= 0;
            fir_second <= 0;
            done <= 0;
            overflow <= 0;
            saved_product <= 0;
            saved_product_b <= 0;
            first_pair <= 0;
            reduced_product <= 0;
            accumulator <= 0;
        end else if (ena) begin
            case (state)
                IDLE: if (write_cycle) begin
                    case (addr)
                        3'd0: operand_a <= ui_in;
                        3'd1: operand_b <= ui_in;
                        3'd2: config_reg <= ui_in;
                        3'd3: case (ui_in)
                            CMD_MUL, CMD_MAC, CMD_PAIR_MUL, CMD_PAIR_MAC, CMD_FIR: begin
                                mac <= ui_in == CMD_MAC || ui_in == CMD_PAIR_MAC;
                                pair_mode <= start_pair || start_fir;
                                fir_mode <= start_fir;
                                fir_second <= 0;
                                state <= MULTIPLY;
                                done <= 0;
                                overflow <= 0;
                            end
                            CMD_CLEAR: begin
                                accumulator <= 0;
                                done <= 0;
                                overflow <= 0;
                            end
                            CMD_ROUND_ON: round_enable <= 1;
                            CMD_ROUND_OFF: round_enable <= 0;
                            CMD_CLEAR_HISTORY: begin
                                history_1 <= 0;
                                history_2 <= 0;
                                history_3 <= 0;
                            end
                            default: begin end
                        endcase
                        3'd4: operand_c <= ui_in;
                        3'd5: operand_d <= ui_in;
                        3'd6: coefficient_index <= ui_in[1:0];
                        3'd7: case (coefficient_index)
                            2'd0: coefficient_0 <= ui_in;
                            2'd1: coefficient_1 <= ui_in;
                            2'd2: coefficient_2 <= ui_in;
                            2'd3: coefficient_3 <= ui_in;
                        endcase
                    endcase
                end
                MULTIPLY: if (last && (!pair_mode || last_b)) begin
                    saved_product <= product;
                    if (pair_mode) begin
                        saved_product_b <= product_b;
                        state <= REDUCE;
                    end else begin
                        state <= COMMIT;
                    end
                end
                REDUCE: begin
                    if (next_fir) begin
                        first_pair <= pair_sum;
                        history_3 <= history_2;
                        history_2 <= history_1;
                        history_1 <= operand_a;
                        fir_second <= 1;
                        state <= MULTIPLY;
                    end else begin
                        reduced_product <= fir_mode ? first_ext + pair_ext : pair_ext;
                        state <= COMMIT;
                    end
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
