// ============================================================================
// File: ascon_encrypt.sv
// Project: SecureCore-RV32I (Day 10 — Ascon-AEAD128 Plaintext Encryption)
// Description: Implements the NIST SP 800-232 Ascon-AEAD128 plaintext
//              processing phase (Algorithm 3 / Sec. 4.1.1) by reusing Day 7's
//              ascon_permutation (Ascon-p[8]) and accepting the 320-bit state
//              from Day 9's ascon_ad.
//
// Interface & NIST SP 800-232 Behavior:
//   - On start_i && !busy_o: captures initial_state_i and pt_empty_i.
//   - If pt_empty_i == 1 (0 bytes): absorbs empty padded final remainder
//     (S0 ^= 64'h1), outputs 0 ciphertext bytes, 0 p[8] calls, pulses done_o.
//   - If pt_empty_i == 0: accepts 128-bit plaintext beats on
//     (pt_valid_i && pt_ready_o):
//     * Complete block (!pt_last_i || pt_byte_count_i == 16):
//         XORs 16B into S0..S1, outputs 16B ciphertext (holds stable under
//         ct_ready_i backpressure), then runs Ascon-p[8].
//         If pt_last_i && pt_byte_count_i == 16: after p[8], absorbs empty
//         padded final remainder (S0 ^= 64'h1, NO trailing p[8]) -> done_o.
//     * Partial final block (pt_last_i && pt_byte_count_i in 1..15):
//         Pads with 0x01 at byte pt_byte_count_i, XORs into S0..S1, outputs
//         masked ciphertext (only valid bytes, padding bits zeroed), NO p[8]
//         -> done_o.
// ============================================================================

`timescale 1ns / 1ps

module ascon_encrypt (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic         pt_empty_i,
    input  logic [319:0] initial_state_i,

    // 128-bit Plaintext streaming input (little-endian bytes)
    input  logic [127:0] pt_data_i,
    input  logic         pt_valid_i,
    output logic         pt_ready_o,
    input  logic         pt_last_i,
    input  logic [4:0]   pt_byte_count_i, // 1..16 valid when pt_last_i == 1

    // 128-bit Ciphertext streaming output (little-endian bytes)
    output logic [127:0] ct_data_o,
    output logic         ct_valid_o,
    input  logic         ct_ready_i,
    output logic         ct_last_o,
    output logic [4:0]   ct_byte_count_o,

    output logic         busy_o,
    output logic         done_o,
    output logic         error_o,
    output logic [319:0] result_state_o
);

    typedef enum logic [2:0] {
        ST_IDLE       = 3'd0,
        ST_WAIT_DATA  = 3'd1,
        ST_OUTPUT_CT  = 3'd2,
        ST_PERM_START = 3'd3,
        ST_PERM_WAIT  = 3'd4,
        ST_PAD_EXTRA  = 3'd5,
        ST_ERROR      = 3'd6
    } enc_state_e;

    enc_state_e   fsm_q;
    logic [319:0] state_q;
    logic [127:0] ct_data_q;
    logic         ct_last_q;
    logic [4:0]   ct_bytes_q;
    logic         is_full_blk_q;
    logic         last_seen_q;
    logic         done_q;
    logic         error_q;

    // Permutation interface
    logic         perm_start;
    logic         perm_busy;
    logic         perm_done;
    logic [319:0] perm_state_out;

    // Pad 128-bit plaintext beat (little-endian 0x01 at byte valid_bytes)
    function automatic logic [127:0] pad_pt_block(
        input logic [127:0] data_in,
        input logic [4:0]   valid_bytes,
        input logic         is_last
    );
        logic [127:0] res;
        int i;
        begin
            if (!is_last || (valid_bytes >= 5'd16)) begin
                res = data_in;
            end else begin
                res = 128'h0;
                for (i = 0; i < 16; i = i + 1) begin
                    if (i < int'(valid_bytes)) begin
                        res[i*8 +: 8] = data_in[i*8 +: 8];
                    end else if (i == int'(valid_bytes)) begin
                        res[i*8 +: 8] = 8'h01;
                    end
                end
            end
            pad_pt_block = res;
        end
    endfunction

    // Mask ciphertext output so only valid bytes are exposed (no padding bits)
    function automatic logic [127:0] mask_ct_block(
        input logic [319:0] s_in,
        input logic [4:0]   valid_bytes
    );
        logic [127:0] raw_rate;
        logic [127:0] res;
        int i;
        begin
            raw_rate = {s_in[255:192], s_in[319:256]}; // {S1 (bytes 8..15), S0 (bytes 0..7)}
            res      = 128'h0;
            for (i = 0; i < 16; i = i + 1) begin
                if (i < int'(valid_bytes)) begin
                    res[i*8 +: 8] = raw_rate[i*8 +: 8];
                end
            end
            mask_ct_block = res;
        end
    endfunction

    // XOR 128-bit block into S0..S1; preserve capacity S2..S4
    function automatic logic [319:0] absorb_rate(
        input logic [319:0] s_in,
        input logic [127:0] blk
    );
        logic [319:0] s_out;
        begin
            s_out          = s_in;
            s_out[319:256] = s_in[319:256] ^ blk[63:0];
            s_out[255:192] = s_in[255:192] ^ blk[127:64];
            absorb_rate    = s_out;
        end
    endfunction

    logic [4:0]   eff_bytes;
    logic [127:0] padded_pt;
    logic [319:0] next_absorbed;
    logic         invalid_last_len;

    assign eff_bytes        = pt_last_i ? pt_byte_count_i : 5'd16;
    assign invalid_last_len = pt_last_i && ((pt_byte_count_i == 5'd0) || (pt_byte_count_i > 5'd16));
    assign padded_pt        = pad_pt_block(pt_data_i, pt_byte_count_i, pt_last_i);
    assign next_absorbed    = absorb_rate(state_q, padded_pt);

    assign perm_start = (fsm_q == ST_PERM_START) && !clear_i;

    // Reuse Day 7 permutation in Ascon-p[8] mode (rounds_12_i = 0)
    ascon_permutation u_ascon_perm (
        .clk_i       (clk_i),
        .rst_ni      (rst_ni),
        .clear_i     (clear_i),
        .start_i     (perm_start),
        .rounds_12_i (1'b0),
        .state_i     (state_q),
        .busy_o      (perm_busy),
        .done_o      (perm_done),
        .state_o     (perm_state_out)
    );

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q         <= ST_IDLE;
            state_q       <= 320'h0;
            ct_data_q     <= 128'h0;
            ct_last_q     <= 1'b0;
            ct_bytes_q    <= 5'd0;
            is_full_blk_q <= 1'b0;
            last_seen_q   <= 1'b0;
            done_q        <= 1'b0;
            error_q       <= 1'b0;
        end else begin
            done_q <= 1'b0;

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        error_q       <= 1'b0;
                        last_seen_q   <= 1'b0;
                        is_full_blk_q <= 1'b0;
                        if (pt_empty_i) begin
                            // Empty plaintext: absorb empty padded final remainder (S0 ^= 1), 0 CT bytes, 0 p[8]
                            state_q <= absorb_rate(initial_state_i, 128'h0000_0000_0000_0000_0000_0000_0000_0001);
                            done_q  <= 1'b1;
                            fsm_q   <= ST_IDLE;
                        end else begin
                            state_q <= initial_state_i;
                            fsm_q   <= ST_WAIT_DATA;
                        end
                    end
                end

                ST_WAIT_DATA: begin
                    if (pt_valid_i) begin
                        if (invalid_last_len) begin
                            error_q <= 1'b1;
                            fsm_q   <= ST_ERROR;
                        end else begin
                            state_q       <= next_absorbed;
                            ct_data_q     <= mask_ct_block(next_absorbed, eff_bytes);
                            ct_last_q     <= pt_last_i;
                            ct_bytes_q    <= eff_bytes;
                            is_full_blk_q <= (!pt_last_i || (pt_byte_count_i == 5'd16));
                            last_seen_q   <= pt_last_i;
                            fsm_q         <= ST_OUTPUT_CT;
                        end
                    end
                end

                ST_OUTPUT_CT: begin
                    if (ct_ready_i) begin
                        if (is_full_blk_q) begin
                            // Complete block always invokes Ascon-p[8]
                            fsm_q <= ST_PERM_START;
                        end else begin
                            // Partial final block: NO trailing Ascon-p[8]
                            done_q <= 1'b1;
                            fsm_q  <= ST_IDLE;
                        end
                    end
                end

                ST_PERM_START: begin
                    fsm_q <= ST_PERM_WAIT;
                end

                ST_PERM_WAIT: begin
                    if (perm_done) begin
                        state_q <= perm_state_out;
                        if (!last_seen_q) begin
                            fsm_q <= ST_WAIT_DATA;
                        end else begin
                            // Exact-multiple 16B message: absorb empty padded final remainder
                            fsm_q <= ST_PAD_EXTRA;
                        end
                    end
                end

                ST_PAD_EXTRA: begin
                    // S0 ^= 0x01; NO trailing Ascon-p[8], NO extra CT output
                    state_q <= absorb_rate(state_q, 128'h0000_0000_0000_0000_0000_0000_0000_0001);
                    done_q  <= 1'b1;
                    fsm_q   <= ST_IDLE;
                end

                ST_ERROR: begin
                    if (start_i) begin
                        error_q <= 1'b0;
                        fsm_q   <= ST_IDLE;
                    end
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign pt_ready_o      = (fsm_q == ST_WAIT_DATA) && !clear_i;
    assign ct_valid_o      = (fsm_q == ST_OUTPUT_CT) && !clear_i;
    assign ct_data_o       = ct_data_q;
    assign ct_last_o       = ct_last_q;
    assign ct_byte_count_o = ct_bytes_q;
    assign busy_o          = ((fsm_q != ST_IDLE) && (fsm_q != ST_ERROR)) || perm_busy;
    assign done_o          = done_q;
    assign error_o         = error_q;
    assign result_state_o  = state_q;

endmodule
