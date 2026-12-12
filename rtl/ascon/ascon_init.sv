// ============================================================================
// File: ascon_init.sv
// Project: SecureCore-RV32I (Day 8 — Ascon-AEAD128 Initialization Module)
// Description: Implements the NIST SP 800-232 Ascon-AEAD128 initialization
//              phase by reusing Day 7's ascon_permutation (Ascon-p[12]):
//                1. Capture 128-bit key and 128-bit nonce on start_i && !busy_o.
//                2. Construct 320-bit initial state:
//                     {IV, K0, K1, N0, N1} where K0=key[63:0], K1=key[127:64]
//                     (NIST SP 800-232 little-endian word order).
//                3. Execute 12-round Ascon-p[12] permutation.
//                4. Perform post-permutation key injection:
//                     S3 ^= K0, S4 ^= K1.
//                5. Output initialized_state_o and pulse done_o for 1 cycle.
// ============================================================================

`timescale 1ns / 1ps

module ascon_init (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic [127:0] key_i,
    input  logic [127:0] nonce_i,

    output logic         busy_o,
    output logic         done_o,
    output logic [319:0] initialized_state_o
);

    // NIST SP 800-232 Ascon-AEAD128 Initialization Vector
    localparam logic [63:0] ASCON_AEAD128_IV = 64'h0000_1000_808C_0001;

    typedef enum logic [1:0] {
        ST_IDLE       = 2'b00,
        ST_PERM_START = 2'b01,
        ST_PERM_WAIT  = 2'b10
    } init_state_e;

    init_state_e  fsm_q;
    logic [127:0] key_q;
    logic [127:0] nonce_q;
    logic [319:0] initialized_state_q;
    logic         done_q;

    // Permutation interface signals
    logic         perm_start;
    logic         perm_busy;
    logic         perm_done;
    logic [319:0] perm_state_in;
    logic [319:0] perm_state_out;

    // Initial 320-bit state: S = IV || K0 || K1 || N0 || N1 (little-endian words)
    assign perm_state_in = {
        ASCON_AEAD128_IV,
        key_q[63:0],
        key_q[127:64],
        nonce_q[63:0],
        nonce_q[127:64]
    };

    assign perm_start = (fsm_q == ST_PERM_START) && !clear_i;

    // Reuse Day 7 iterative permutation module (Ascon-p[12])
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
            fsm_q               <= ST_IDLE;
            key_q               <= 128'h0;
            nonce_q             <= 128'h0;
            initialized_state_q <= 320'h0;
            done_q              <= 1'b0;
        end else begin
            done_q <= 1'b0; // Default: 1-cycle pulse

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        key_q   <= key_i;
                        nonce_q <= nonce_i;
                        fsm_q   <= ST_PERM_START;
                    end
                end

                ST_PERM_START: begin
                    // perm_start is asserted combinationally this cycle
                    fsm_q <= ST_PERM_WAIT;
                end

                ST_PERM_WAIT: begin
                    if (perm_done) begin
                        // Post-permutation key injection: S3 ^= K0, S4 ^= K1
                        initialized_state_q[319:128] <= perm_state_out[319:128];
                        initialized_state_q[127:64]  <= perm_state_out[127:64] ^ key_q[63:0];
                        initialized_state_q[63:0]    <= perm_state_out[63:0]   ^ key_q[127:64];
                        key_q   <= 128'h0;
                        nonce_q <= 128'h0;
                        done_q  <= 1'b1;
                        fsm_q   <= ST_IDLE;
                    end
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign busy_o              = (fsm_q != ST_IDLE) || perm_busy;
    assign done_o              = done_q;
    assign initialized_state_o = initialized_state_q;

endmodule
