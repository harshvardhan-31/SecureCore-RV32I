// ============================================================================
// File: ascon_permutation.sv
// Project: SecureCore-RV32I (Day 7 — Iterative Ascon Permutation Controller)
// Description: Iterative 1-round-per-cycle NIST SP 800-232 Ascon-p engine
//              supporting Ascon-p[12] (rounds_12_i=1, 12 rounds) and
//              Ascon-p[8] (rounds_12_i=0, 8 rounds).
//
// Handshake:
//   - start_i is accepted only when !busy_o (ignored while busy_o == 1).
//   - On start_i && !busy_o: state_i is loaded into ascon_state, busy_o <= 1.
//   - Each subsequent cycle executes 1 round via ascon_round (round_idx 0..11
//     for p[12], 4..11 for p[8]).
//   - On final round (round_idx == 11): busy_o <= 0 and done_o pulses high
//     for 1 clock cycle when state_o holds the final permuted 320-bit state.
//   - rst_ni == 0 or clear_i == 1 aborts immediately and clears state/control.
// ============================================================================

`timescale 1ns / 1ps

module ascon_permutation (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic         rounds_12_i,  // 1: Ascon-p[12], 0: Ascon-p[8]
    input  logic [319:0] state_i,

    output logic         busy_o,
    output logic         done_o,
    output logic [319:0] state_o
);

    logic        busy_q;
    logic        done_q;
    logic [3:0]  round_idx_q;

    logic        state_load_en;
    logic        state_update_en;
    logic [319:0] round_out;

    assign state_load_en   = start_i && !busy_q && !clear_i;
    assign state_update_en = busy_q && !clear_i;

    ascon_state u_ascon_state (
        .clk_i        (clk_i),
        .rst_ni       (rst_ni),
        .clear_i      (clear_i),
        .load_en_i    (state_load_en),
        .update_en_i  (state_update_en),
        .load_state_i (state_i),
        .next_state_i (round_out),
        .state_o      (state_o),
        .s0_o         (),
        .s1_o         (),
        .s2_o         (),
        .s3_o         (),
        .s4_o         ()
    );

    ascon_round u_ascon_round (
        .state_i     (state_o),
        .round_idx_i (round_idx_q),
        .state_o     (round_out)
    );

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            busy_q      <= 1'b0;
            done_q      <= 1'b0;
            round_idx_q <= 4'd0;
        end else begin
            done_q <= 1'b0; // Default: 1-cycle pulse

            if (start_i && !busy_q) begin
                busy_q      <= 1'b1;
                round_idx_q <= rounds_12_i ? 4'd0 : 4'd4;
            end else if (busy_q) begin
                if (round_idx_q == 4'd11) begin
                    busy_q      <= 1'b0;
                    done_q      <= 1'b1;
                    round_idx_q <= 4'd0;
                end else begin
                    round_idx_q <= round_idx_q + 4'd1;
                end
            end
        end
    end

    assign busy_o = busy_q;
    assign done_o = done_q;

endmodule
