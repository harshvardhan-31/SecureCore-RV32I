// ============================================================================
// File: ascon_round.sv
// Project: SecureCore-RV32I (Day 7 — Ascon Single-Round Combinational Datapath)
// Description: Implements one round of the NIST SP 800-232 Ascon-p permutation:
//                p = p_L o p_S o p_C
//              Round index round_idx_i[3:0] (0..11):
//                - Ascon-p[12]: round_idx_i = 0..11 (rc = 0xf0..0x4b)
//                - Ascon-p[8]:  round_idx_i = 4..11 (rc = 0xb4..0x4b)
// ============================================================================

`timescale 1ns / 1ps

module ascon_round (
    input  logic [319:0] state_i,
    input  logic [3:0]   round_idx_i,
    output logic [319:0] state_o
);

    // Unsigned 64-bit circular right rotation
    function automatic logic [63:0] rotr64(
        input logic [63:0] x,
        input int unsigned n
    );
        rotr64 = (x >> n) | (x << (64 - n));
    endfunction

    // Unpack 320-bit state into five 64-bit words
    logic [63:0] s0, s1, s2, s3, s4;
    assign {s0, s1, s2, s3, s4} = state_i;

    // ------------------------------------------------------------------------
    // 1. Constant-Addition Layer (p_C): c_r = ((4'hF - r) << 4) | r
    // ------------------------------------------------------------------------
    logic [7:0]  rc;
    logic [63:0] pc_s0, pc_s1, pc_s2, pc_s3, pc_s4;

    assign rc    = {4'hF - round_idx_i, round_idx_i};
    assign pc_s0 = s0;
    assign pc_s1 = s1;
    assign pc_s2 = s2 ^ {56'h0, rc};
    assign pc_s3 = s3;
    assign pc_s4 = s4;

    // ------------------------------------------------------------------------
    // 2. Nonlinear Substitution Layer (p_S): 64-wide bit-sliced 5-bit S-box
    // ------------------------------------------------------------------------
    logic [63:0] x0, x1, x2, x3, x4;
    logic [63:0] t0, t1, t2, t3, t4;
    logic [63:0] ps_s0, ps_s1, ps_s2, ps_s3, ps_s4;

    // Pre-mix
    assign x0 = pc_s0 ^ pc_s4;
    assign x1 = pc_s1;
    assign x2 = pc_s2 ^ pc_s1;
    assign x3 = pc_s3;
    assign x4 = pc_s4 ^ pc_s3;

    // Core nonlinear chi-like layer
    assign t0 = x0 ^ ((~x1) & x2);
    assign t1 = x1 ^ ((~x2) & x3);
    assign t2 = x2 ^ ((~x3) & x4);
    assign t3 = x3 ^ ((~x4) & x0);
    assign t4 = x4 ^ ((~x0) & x1);

    // Post-mix
    assign ps_s1 = t1 ^ t0;
    assign ps_s0 = t0 ^ t4;
    assign ps_s3 = t3 ^ t2;
    assign ps_s2 = ~t2;
    assign ps_s4 = t4;

    // ------------------------------------------------------------------------
    // 3. Linear Diffusion Layer (p_L): NIST SP 800-232 64-bit rotations
    // ------------------------------------------------------------------------
    logic [63:0] pl_s0, pl_s1, pl_s2, pl_s3, pl_s4;

    assign pl_s0 = ps_s0 ^ rotr64(ps_s0, 19) ^ rotr64(ps_s0, 28);
    assign pl_s1 = ps_s1 ^ rotr64(ps_s1, 61) ^ rotr64(ps_s1, 39);
    assign pl_s2 = ps_s2 ^ rotr64(ps_s2,  1) ^ rotr64(ps_s2,  6);
    assign pl_s3 = ps_s3 ^ rotr64(ps_s3, 10) ^ rotr64(ps_s3, 17);
    assign pl_s4 = ps_s4 ^ rotr64(ps_s4,  7) ^ rotr64(ps_s4, 41);

    assign state_o = {pl_s0, pl_s1, pl_s2, pl_s3, pl_s4};

endmodule
