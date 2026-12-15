// ============================================================================
// File: ascon_decrypt.sv
// Project: SecureCore-RV32I (Day 11 — Ascon-AEAD128 Ciphertext Decryption)
// Description: Implements the NIST SP 800-232 Ascon-AEAD128 ciphertext
//              absorption and plaintext recovery datapath (Algorithm 4) by
//              reusing Day 7's ascon_permutation (Ascon-p[8]) and accepting the
//              320-bit state from Day 9's ascon_ad.
//
// Security (Unauthenticated Plaintext Protection):
//   - auth_pt_valid_o is permanently tied to 1'b0 in this module (tag
//     verification is implemented on Day 13).
//   - Recovered plaintext is staged in an internal quarantine FIFO
//     (STAGING_DEPTH beats) and is only drained on the provisional port
//     (prov_pt_*) when prov_release_en_i == 1.
//   - Asserting quarantine_discard_i immediately zeroizes all staged plaintext.
// ============================================================================

`timescale 1ns / 1ps

module ascon_decrypt #(
    parameter int STAGING_DEPTH = 8
) (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic         ct_empty_i,
    input  logic [319:0] initial_state_i,

    // 128-bit Ciphertext streaming input (little-endian bytes)
    input  logic [127:0] ct_data_i,
    input  logic         ct_valid_i,
    output logic         ct_ready_o,
    input  logic         ct_last_i,
    input  logic [4:0]   ct_byte_count_i, // 1..16 valid when ct_last_i == 1

    // Quarantine & Provisional Plaintext Output (NOT authenticated)
    input  logic         prov_release_en_i,
    input  logic         quarantine_discard_i,
    output logic [127:0] prov_pt_data_o,
    output logic         prov_pt_valid_o,
    input  logic         prov_pt_ready_i,
    output logic         prov_pt_last_o,
    output logic [4:0]   prov_pt_byte_count_o,
    output logic         auth_pt_valid_o,       // Always 0 until Day 13 tag pass
    output logic         quarantine_overflow_o,

    output logic         busy_o,
    output logic         done_o,
    output logic         error_o,
    output logic [319:0] result_state_o
);

    typedef enum logic [2:0] {
        ST_IDLE       = 3'd0,
        ST_WAIT_DATA  = 3'd1,
        ST_PERM_START = 3'd2,
        ST_PERM_WAIT  = 3'd3,
        ST_PAD_EXTRA  = 3'd4,
        ST_ERROR      = 3'd5
    } dec_state_e;

    dec_state_e   fsm_q;
    logic [319:0] state_q;
    logic         last_seen_q;
    logic         done_q;
    logic         error_q;

    // Internal quarantine FIFO for recovered plaintext beats
    localparam int PTR_W = $clog2(STAGING_DEPTH);
    logic [127:0]           fifo_data_q  [0:STAGING_DEPTH-1];
    logic                   fifo_last_q  [0:STAGING_DEPTH-1];
    logic [4:0]             fifo_bytes_q [0:STAGING_DEPTH-1];
    logic [PTR_W-1:0]       wr_ptr_q, rd_ptr_q;
    logic [PTR_W:0]         fifo_cnt_q;
    logic                   overflow_q;

    // Permutation interface
    logic         perm_start;
    logic         perm_busy;
    logic         perm_done;
    logic [319:0] perm_state_out;

    // Recover plaintext P_i = (S_r ^ C_i) masked to valid_bytes (no padding leak)
    function automatic logic [127:0] recover_pt_block(
        input logic [319:0] s_in,
        input logic [127:0] ct_in,
        input logic [4:0]   valid_bytes
    );
        logic [127:0] rate_in;
        logic [127:0] res;
        int i;
        begin
            rate_in = {s_in[255:192], s_in[319:256]}; // {S1 (8..15), S0 (0..7)}
            res     = 128'h0;
            for (i = 0; i < 16; i = i + 1) begin
                if (i < int'(valid_bytes)) begin
                    res[i*8 +: 8] = rate_in[i*8 +: 8] ^ ct_in[i*8 +: 8];
                end
            end
            recover_pt_block = res;
        end
    endfunction

    // Update state for decryption:
    //   - Complete block: S0..S1 replaced by C_i
    //   - Partial final block (1..15B): valid bytes replaced by C_tilde, S[ell] ^= 0x01
    function automatic logic [319:0] update_dec_state(
        input logic [319:0] s_in,
        input logic [127:0] ct_in,
        input logic [4:0]   valid_bytes,
        input logic         is_full
    );
        logic [127:0] rate_cur;
        logic [127:0] rate_new;
        logic [319:0] s_out;
        int i;
        begin
            rate_cur = {s_in[255:192], s_in[319:256]};
            if (is_full) begin
                rate_new = ct_in;
            end else begin
                rate_new = rate_cur;
                for (i = 0; i < 16; i = i + 1) begin
                    if (i < int'(valid_bytes)) begin
                        rate_new[i*8 +: 8] = ct_in[i*8 +: 8];
                    end else if (i == int'(valid_bytes)) begin
                        rate_new[i*8 +: 8] = rate_cur[i*8 +: 8] ^ 8'h01;
                    end
                end
            end
            s_out          = s_in;
            s_out[319:256] = rate_new[63:0];
            s_out[255:192] = rate_new[127:64];
            update_dec_state = s_out;
        end
    endfunction

    logic [4:0]   eff_bytes;
    logic         is_full_beat;
    logic         invalid_last_len;
    logic [127:0] rec_pt_beat;
    logic [319:0] next_dec_state;
    logic         push_fifo;
    logic         pop_fifo;

    assign eff_bytes        = ct_last_i ? ct_byte_count_i : 5'd16;
    assign is_full_beat     = !ct_last_i || (ct_byte_count_i == 5'd16);
    assign invalid_last_len = ct_last_i && ((ct_byte_count_i == 5'd0) || (ct_byte_count_i > 5'd16));
    assign rec_pt_beat      = recover_pt_block(state_q, ct_data_i, eff_bytes);
    assign next_dec_state   = update_dec_state(state_q, ct_data_i, eff_bytes, is_full_beat);

    assign push_fifo = (fsm_q == ST_WAIT_DATA) && ct_valid_i && !invalid_last_len && !clear_i && !quarantine_discard_i;
    assign pop_fifo  = prov_release_en_i && (fifo_cnt_q != 0) && prov_pt_ready_i && !clear_i && !quarantine_discard_i;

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

    integer idx;
    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q       <= ST_IDLE;
            state_q     <= 320'h0;
            last_seen_q <= 1'b0;
            done_q      <= 1'b0;
            error_q     <= 1'b0;
            wr_ptr_q    <= '0;
            rd_ptr_q    <= '0;
            fifo_cnt_q  <= '0;
            overflow_q  <= 1'b0;
            for (idx = 0; idx < STAGING_DEPTH; idx = idx + 1) begin
                fifo_data_q[idx]  <= 128'h0;
                fifo_last_q[idx]  <= 1'b0;
                fifo_bytes_q[idx] <= 5'd0;
            end
        end else begin
            done_q <= 1'b0;

            // Quarantine FIFO management (discard wipes all staged plaintext)
            if (quarantine_discard_i) begin
                wr_ptr_q   <= '0;
                rd_ptr_q   <= '0;
                fifo_cnt_q <= '0;
                overflow_q <= 1'b0;
                for (idx = 0; idx < STAGING_DEPTH; idx = idx + 1) begin
                    fifo_data_q[idx]  <= 128'h0;
                    fifo_last_q[idx]  <= 1'b0;
                    fifo_bytes_q[idx] <= 5'd0;
                end
            end else begin
                if (push_fifo && (fifo_cnt_q < STAGING_DEPTH[PTR_W:0])) begin
                    fifo_data_q[wr_ptr_q]  <= rec_pt_beat;
                    fifo_last_q[wr_ptr_q]  <= ct_last_i;
                    fifo_bytes_q[wr_ptr_q] <= eff_bytes;
                    wr_ptr_q               <= wr_ptr_q + 1'b1;
                end else if (push_fifo) begin
                    overflow_q <= 1'b1;
                end

                if (pop_fifo) begin
                    fifo_data_q[rd_ptr_q]  <= 128'h0;
                    fifo_last_q[rd_ptr_q]  <= 1'b0;
                    fifo_bytes_q[rd_ptr_q] <= 5'd0;
                    rd_ptr_q               <= rd_ptr_q + 1'b1;
                end

                if (push_fifo && (fifo_cnt_q < STAGING_DEPTH[PTR_W:0]) && !pop_fifo) begin
                    fifo_cnt_q <= fifo_cnt_q + 1'b1;
                end else if (pop_fifo && !(push_fifo && (fifo_cnt_q < STAGING_DEPTH[PTR_W:0]))) begin
                    fifo_cnt_q <= fifo_cnt_q - 1'b1;
                end
            end

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        error_q     <= 1'b0;
                        last_seen_q <= 1'b0;
                        if (ct_empty_i) begin
                            // Empty ciphertext: S0 ^= 1, 0 PT bytes, 0 p[8]
                            state_q        <= initial_state_i;
                            state_q[319:256] <= initial_state_i[319:256] ^ 64'h0000_0000_0000_0001;
                            done_q         <= 1'b1;
                            fsm_q          <= ST_IDLE;
                        end else begin
                            state_q <= initial_state_i;
                            fsm_q   <= ST_WAIT_DATA;
                        end
                    end
                end

                ST_WAIT_DATA: begin
                    if (ct_valid_i) begin
                        if (invalid_last_len) begin
                            error_q <= 1'b1;
                            fsm_q   <= ST_ERROR;
                        end else begin
                            state_q     <= next_dec_state;
                            last_seen_q <= ct_last_i;
                            if (is_full_beat) begin
                                fsm_q <= ST_PERM_START;
                            end else begin
                                // Partial final block: NO trailing Ascon-p[8]
                                done_q <= 1'b1;
                                fsm_q  <= ST_IDLE;
                            end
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
                            fsm_q <= ST_PAD_EXTRA;
                        end
                    end
                end

                ST_PAD_EXTRA: begin
                    // Exact-multiple 16B ciphertext: empty padded final remainder (S0 ^= 1)
                    state_q[319:256] <= state_q[319:256] ^ 64'h0000_0000_0000_0001;
                    done_q           <= 1'b1;
                    fsm_q            <= ST_IDLE;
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

    assign ct_ready_o            = (fsm_q == ST_WAIT_DATA) && !clear_i;
    assign prov_pt_valid_o       = prov_release_en_i && (fifo_cnt_q != 0) && !clear_i && !quarantine_discard_i;
    assign prov_pt_data_o        = fifo_data_q[rd_ptr_q];
    assign prov_pt_last_o        = fifo_last_q[rd_ptr_q];
    assign prov_pt_byte_count_o  = fifo_bytes_q[rd_ptr_q];
    assign auth_pt_valid_o       = 1'b0; // Never released as authenticated before Day 13 tag verify
    assign quarantine_overflow_o = overflow_q;
    assign busy_o                = ((fsm_q != ST_IDLE) && (fsm_q != ST_ERROR)) || perm_busy;
    assign done_o                = done_q;
    assign error_o               = error_q;
    assign result_state_o        = state_q;

endmodule
