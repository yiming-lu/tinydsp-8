// SPDX-License-Identifier: Apache-2.0
`default_nettype none

module mul8_iter (
    input wire clk, rst_n, ena, start,
    input wire [7:0] a, b,
    output reg busy,
    output wire last,
    output wire [15:0] product
);
    reg [2:0] bit_index;
    reg [15:0] term, partial;
    reg [7:0] multiplier;

    assign last = busy && (&bit_index);
    // The sign bit of B has weight -128 in two's complement.
    wire [15:0] addend = multiplier[0] ? term : 16'b0;
    wire [15:0] signed_term = addend ^ {16{last}};
    assign product = partial + signed_term + {15'b0, last};

    always @(posedge clk) begin
        if (!rst_n) begin
            busy <= 0;
            bit_index <= 0;
            term <= 0;
            partial <= 0;
            multiplier <= 0;
        end else if (ena) begin
            if (start) begin
                busy <= 1;
                bit_index <= 0;
                term <= {{8{a[7]}}, a};
                multiplier <= b;
                partial <= 0;
            end else if (busy) begin
                if (last) begin
                    busy <= 0;
                end else begin
                    bit_index <= bit_index + 1'b1;
                    partial <= product;
                    term <= term << 1;
                    multiplier <= multiplier >> 1;
                end
            end
        end
    end
endmodule

`default_nettype wire
