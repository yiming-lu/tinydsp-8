// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module mul8_iter (
    input wire clk, rst_n, ena, start,
    input wire [7:0] a, b,
    output wire last,
    output wire [15:0] product
);
    reg busy;
    reg [2:0] bit_index;
    reg [7:0] multiplicand;
    reg [15:0] partial;

    // In each iteration, the bottom bit is the next bit of B.
    // The last bit has negative weight, so subtract its contribution.
    // The ninth sum bit preserves the sign through the right shift.
    assign last = busy && (&bit_index);
    wire [8:0] upper = {partial[15], partial[15:8]};
    wire [8:0] term = partial[0] ? {multiplicand[7], multiplicand} : 9'b0;
    wire [8:0] signed_term = term ^ {9{last}};
    wire [8:0] sum = upper + signed_term + {8'b0, last};
    assign product = {sum, partial[7:1]};

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 0;
            bit_index <= 0;
            multiplicand <= 0;
            partial <= 0;
        end else if (ena) begin
            if (start) begin
                busy <= 1;
                bit_index <= 0;
                multiplicand <= a;
                partial <= {8'b0, b};
            end else if (busy) begin
                if (last) begin
                    busy <= 0;
                end else begin
                    bit_index <= bit_index + 1'b1;
                    partial <= product;
                end
            end
        end
    end
endmodule

`default_nettype wire
