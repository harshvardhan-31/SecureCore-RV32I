`timescale 1ns / 1ps
`include "fault_types.svh"

module fault_injector (
    input  logic clk_i,
    output int   cycle_o
);

    int cyc_q = 0;
    always @(posedge clk_i) cyc_q <= cyc_q + 1;
    assign cycle_o = cyc_q;

    task automatic wait_cycles(input int n);
        repeat (n) @(posedge clk_i);
    endtask

endmodule
