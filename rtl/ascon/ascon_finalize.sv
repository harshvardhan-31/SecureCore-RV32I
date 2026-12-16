// ============================================================================
// File: ascon_finalize.sv
// Project: SecureCore-RV32I (Day 12 — Ascon-AEAD128 Finalization Module)
// Description: Implements the NIST SP 800-232 Ascon-AEAD128 finalization and
//              128-bit authentication-tag generation datapath by reusing
//              Day 7's ascon_permutation (Ascon-p[12]):
//                1. Capture 320-bit post-message state and 128-bit key on
//                   start_i && !busy_o.
//                2. Final key injection: S ^= (0^128 || K || 0^64)
//                     S2 ^= key[63:0], S3 ^= key[127:64].
//                3. Execute 12-round Ascon-p[12] permutation.
//                4. Generate 128-bit authentication tag:
//                     tag_out[63:0]   = S3 ^ key[63:0]
//                     tag_out[127:64] = S4 ^ key[127:64]
//                5. Pulse done_o for 1 cycle; hold tag_out_o stable until next
//                   accepted start_i or reset/clear.
// ============================================================================

`timescale 1ns / 1ps

module ascon_finalize (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic [319:0] state_i,
    input  logic [127:0] key_i,

    output logic         busy_o,
    output logic         done_o,
    output logic [127:0] tag_out_o,
    output logic [319:0] final_state_o
);

    typedef enum logic [1:0] {
        ST_IDLE       = 2'b00,
        ST_PERM_START = 2'b01,
        ST_PERM_WAIT  = 2'b10
    } fin_state_e;

    fin_state_e   fsm_q;
    logic [319:0] state_q;
    logic [127:0] key_q;
    logic [127:0] tag_out_q;
    logic [319:0] final_state_q;
    logic         done_q;

    // Permutation interface
    logic         perm_start;
    logic         perm_busy;
    logic         perm_done;
    logic [319:0] perm_state_in;
    logic [319:0] perm_state_out;

    // Step 1: Final key injection S ^= (0^128 || K || 0^64)
    assign perm_state_in = {
        state_q[319:192],
        state_q[191:128] ^ key_q[63:0],
        state_q[127:64]  ^ key_q[127:64],
        state_q[63:0]
    };

    assign perm_start = (fsm_q == ST_PERM_START) && !clear_i;

    // Step 2: Reuse Day 7 permutation in Ascon-p[12] mode (rounds_12_i = 1)
    ascon_permutation u_ascon_perm (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .clear_i     (clear_i),
        .start_i     (perm_start),
        .rounds_12_i (1'b1),
        .state_i     (perm_state_in),
        .busy_o      (perm_busy),
        .done_o      (perm_done),
        .state_o     (perm_state_out)
    );

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q         <= ST_IDLE;
            state_q       <= 320'h0;
            key_q         <= 128'h0;
            tag_out_q     <= 128'h0;
            final_state_q <= 320'h0;
            done_q        <= 1'b0;
        end else begin
            done_q <= 1'b0;

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        state_q <= state_i;
                        key_q   <= key_i;
                        fsm_q   <= ST_PERM_START;
                    end
                end

                ST_PERM_START: begin
                    fsm_q <= ST_PERM_WAIT;
                end

                ST_PERM_WAIT: begin
                    if (perm_done) begin
                        // Step 3: T = S[192:319] ^ K (little-endian S3, S4)
                        tag_out_q[63:0]   <= perm_state_out[127:64] ^ key_q[63:0];
                        tag_out_q[127:64] <= perm_state_out[63:0]   ^ key_q[127:64];
                        final_state_q     <= perm_state_out;
                        state_q           <= 320'h0;
                        key_q             <= 128'h0;
                        done_q            <= 1'b1;
                        fsm_q             <= ST_IDLE;
                    end
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign busy_o        = (fsm_q != ST_IDLE) || perm_busy;
    assign done_o        = done_q;
    assign tag_out_o     = tag_out_q;
    assign final_state_o = final_state_q;

endmodule
