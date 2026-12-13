// ============================================================================
// File: ascon_ad.sv
// Project: SecureCore-RV32I (Day 9 — Ascon-AEAD128 Associated Data Absorption)
// Description: Implements the NIST SP 800-232 Ascon-AEAD128 associated-data
//              absorption phase by reusing Day 7's ascon_permutation (Ascon-p[8]).
//
// Interface & Behavior:
//   - On start_i && !busy_o: captures initial_state_i and ad_empty_i.
//   - If ad_empty_i == 1: skips block absorption & p[8], applies domain
//     separation directly (S4 ^= 64'h8000_0000_0000_0000), pulses done_o.
//   - If ad_empty_i == 0: accepts 128-bit AD beats on (ad_valid_i && ad_ready_o).
//     * Non-last beat (ad_last_i == 0): absorbs 16 bytes into S0..S1, runs p[8].
//     * Last beat with ad_byte_count_i == 16: absorbs 16 bytes, runs p[8],
//       then absorbs extra padding block (0x01 || 0^120) and runs p[8].
//     * Last beat with ad_byte_count_i in 1..15: pads with 0x01 at byte
//       ad_byte_count_i, absorbs into S0..S1, runs p[8].
//   - After final p[8], applies domain separation (S4 ^= 64'h8000_0000_0000_0000)
//     and pulses done_o for 1 clock cycle.
// ============================================================================

`timescale 1ns / 1ps

module ascon_ad (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic         ad_empty_i,
    input  logic [319:0] initial_state_i,

    // 128-bit Associated Data streaming input (little-endian bytes)
    input  logic [127:0] ad_data_i,
    input  logic         ad_valid_i,
    output logic         ad_ready_o,
    input  logic         ad_last_i,
    input  logic [4:0]   ad_byte_count_i, // 1..16 valid when ad_last_i == 1

    output logic         busy_o,
    output logic         done_o,
    output logic [319:0] result_state_o
);

    localparam logic [63:0] DOMAIN_SEP_MASK = 64'h8000_0000_0000_0000;

    typedef enum logic [2:0] {
        ST_IDLE        = 3'd0,
        ST_WAIT_DATA   = 3'd1,
        ST_PERM_START  = 3'd2,
        ST_PERM_WAIT   = 3'd3,
        ST_PAD_EXTRA   = 3'd4,
        ST_DOMAIN_SEP  = 3'd5
    } ad_state_e;

    ad_state_e    fsm_q;
    logic [319:0] state_q;
    logic         last_seen_q;
    logic         need_extra_pad_q;
    logic         done_q;

    // Permutation interface
    logic         perm_start;
    logic         perm_busy;
    logic         perm_done;
    logic [319:0] perm_state_out;

    // Pad a 128-bit AD beat according to NIST SP 800-232 (little-endian)
    function automatic logic [127:0] pad_ad_block(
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
            pad_ad_block = res;
        end
    endfunction

    // XOR 128-bit rate block into S0 (bytes 0..7) and S1 (bytes 8..15); preserve S2..S4
    function automatic logic [319:0] absorb_rate(
        input logic [319:0] s_in,
        input logic [127:0] blk
    );
        logic [319:0] s_out;
        begin
            s_out          = s_in;
            s_out[319:256] = s_in[319:256] ^ blk[63:0];    // S0 ^= bytes 0..7
            s_out[255:192] = s_in[255:192] ^ blk[127:64];  // S1 ^= bytes 8..15
            absorb_rate    = s_out;
        end
    endfunction

    logic [127:0] padded_beat;
    assign padded_beat = pad_ad_block(ad_data_i, ad_byte_count_i, ad_last_i);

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
            fsm_q            <= ST_IDLE;
            state_q          <= 320'h0;
            last_seen_q      <= 1'b0;
            need_extra_pad_q <= 1'b0;
            done_q           <= 1'b0;
        end else begin
            done_q <= 1'b0;

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        state_q          <= initial_state_i;
                        last_seen_q      <= 1'b0;
                        need_extra_pad_q <= 1'b0;
                        if (ad_empty_i) begin
                            fsm_q <= ST_DOMAIN_SEP;
                        end else begin
                            fsm_q <= ST_WAIT_DATA;
                        end
                    end
                end

                ST_WAIT_DATA: begin
                    if (ad_valid_i) begin
                        state_q <= absorb_rate(state_q, padded_beat);
                        if (ad_last_i) begin
                            last_seen_q      <= 1'b1;
                            need_extra_pad_q <= (ad_byte_count_i >= 5'd16);
                        end
                        fsm_q <= ST_PERM_START;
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
                        end else if (need_extra_pad_q) begin
                            fsm_q <= ST_PAD_EXTRA;
                        end else begin
                            fsm_q <= ST_DOMAIN_SEP;
                        end
                    end
                end

                ST_PAD_EXTRA: begin
                    // Extra padding block for exact-multiple 16B AD: 0x01 at byte 0
                    state_q          <= absorb_rate(state_q, 128'h0000_0000_0000_0000_0000_0000_0000_0001);
                    need_extra_pad_q <= 1'b0;
                    fsm_q            <= ST_PERM_START;
                end

                ST_DOMAIN_SEP: begin
                    // Domain separation: S4 ^= 0x8000_0000_0000_0000
                    state_q[63:0] <= state_q[63:0] ^ DOMAIN_SEP_MASK;
                    done_q        <= 1'b1;
                    fsm_q         <= ST_IDLE;
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign ad_ready_o     = (fsm_q == ST_WAIT_DATA) && !clear_i;
    assign busy_o         = (fsm_q != ST_IDLE) || perm_busy;
    assign done_o         = done_q;
    assign result_state_o = state_q;

endmodule
