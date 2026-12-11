// ============================================================================
// File: ascon_state.sv
// Project: SecureCore-RV32I (Day 7 — Ascon 320-bit State Module)
// Description: Synthesizable 320-bit internal state register for NIST SP 800-232
//              Ascon-AEAD128. Stores five 64-bit words (S0..S4):
//                state[319:256] = S0 (Rate word 0)
//                state[255:192] = S1 (Rate word 1)
//                state[191:128] = S2 (Capacity word 0)
//                state[127:64]  = S3 (Capacity word 1)
//                state[63:0]    = S4 (Capacity word 2)
//              Priority (posedge clk_i): !rst_ni > clear_i > load_en_i > update_en_i
// ============================================================================

`timescale 1ns / 1ps

module ascon_state (
    input  logic         clk_i,
    input  logic         rst_ni,       // Synchronous active-low reset
    input  logic         clear_i,      // Synchronous zeroization
    input  logic         load_en_i,    // Load initial/external 320-bit state
    input  logic         update_en_i,  // Update from permutation round output
    input  logic [319:0] load_state_i,
    input  logic [319:0] next_state_i,

    output logic [319:0] state_o,
    output logic [63:0]  s0_o,
    output logic [63:0]  s1_o,
    output logic [63:0]  s2_o,
    output logic [63:0]  s3_o,
    output logic [63:0]  s4_o
);

    logic [63:0] s0_q, s1_q, s2_q, s3_q, s4_q;

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            s0_q <= 64'h0000_0000_0000_0000;
            s1_q <= 64'h0000_0000_0000_0000;
            s2_q <= 64'h0000_0000_0000_0000;
            s3_q <= 64'h0000_0000_0000_0000;
            s4_q <= 64'h0000_0000_0000_0000;
        end else if (load_en_i) begin
            s0_q <= load_state_i[319:256];
            s1_q <= load_state_i[255:192];
            s2_q <= load_state_i[191:128];
            s3_q <= load_state_i[127:64];
            s4_q <= load_state_i[63:0];
        end else if (update_en_i) begin
            s0_q <= next_state_i[319:256];
            s1_q <= next_state_i[255:192];
            s2_q <= next_state_i[191:128];
            s3_q <= next_state_i[127:64];
            s4_q <= next_state_i[63:0];
        end
    end

    assign s0_o    = s0_q;
    assign s1_o    = s1_q;
    assign s2_o    = s2_q;
    assign s3_o    = s3_q;
    assign s4_o    = s4_q;
    assign state_o = {s0_q, s1_q, s2_q, s3_q, s4_q};

endmodule
