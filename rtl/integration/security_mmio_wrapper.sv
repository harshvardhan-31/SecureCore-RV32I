// ============================================================================
// File: security_mmio_wrapper.sv
// Project: SecureCore-RV32I (Day 24 — RV32I Security Peripheral Interface)
// Description: Slave 5 memory-mapped I/O wrapper (0x2000_4000 - 0x2000_4FFF)
//              bridging the RV32I custom synchronous bus (req/we/addr/wdata/be
//              -> ready/rdata/error) to secure_subsystem_top.
//
// Security Guarantees Preserved:
//   - Raw cryptographic keys are never readable via MMIO (reading 0x050
//     returns 32'h0 and asserts error_o=1).
//   - Key admin commands (LOAD/LOCK/INVAL/ZEROIZE) require hardware admin
//     authority (sec_admin_en_i && !lock_admin_q); otherwise routed with
//     REQ_CPU_CORE so key_access_controller denies unauthorized access.
//   - Encryption always allocates a fresh nonce via nonce_manager; writing
//     NONCE_DATA0..3 asserts error_o=1.
//   - Decryption plaintext is quarantined in secure_subsystem_top until tag
//     verification succeeds; reading CRYPTO_DATA_OUT while empty asserts error_o.
// ============================================================================

`timescale 1ns / 1ps

module security_mmio_wrapper #(
    parameter int NUM_KEYS         = 8,
    parameter int NUM_REQS         = 3,
    parameter int NM_CTR_WIDTH     = 64,
    parameter int QUARANTINE_DEPTH = 8
) (
    input  logic        clk_i,
    input  logic        rst_ni,

    // Custom SoC Bus Slave Interface (Slave 5: 0x2000_4000 - 0x2000_4FFF)
    input  logic        req_i,
    input  logic        we_i,
    input  logic [31:0] addr_i,
    input  logic [31:0] wdata_i,
    input  logic [3:0]  be_i,
    output logic        ready_o,
    output logic [31:0] rdata_o,
    output logic        error_o,

    // Hardware Security Authority & Persistence Sideband
    input  logic        sec_admin_en_i,
    input  logic        persist_valid_i,
    output logic        sec_event_o,
    output logic        sec_error_o
);

    // ------------------------------------------------------------------------
    // Register Offset Map (aligned with Day 4 specification)
    // ------------------------------------------------------------------------
    localparam logic [11:0] ADDR_SECURITY_CTRL      = 12'h000;
    localparam logic [11:0] ADDR_SECURITY_STATUS    = 12'h004;
    localparam logic [11:0] ADDR_SECURITY_VERSION   = 12'h008;
    localparam logic [11:0] ADDR_SECURITY_CAP       = 12'h00C;

    localparam logic [11:0] ADDR_CRYPTO_CTRL        = 12'h010;
    localparam logic [11:0] ADDR_CRYPTO_STATUS      = 12'h014;
    localparam logic [11:0] ADDR_CRYPTO_CONFIG      = 12'h018;
    localparam logic [11:0] ADDR_CRYPTO_AD_LEN      = 12'h01C;
    localparam logic [11:0] ADDR_CRYPTO_DATA_LEN    = 12'h020;
    localparam logic [11:0] ADDR_CRYPTO_DATA_IN     = 12'h024;
    localparam logic [11:0] ADDR_CRYPTO_DATA_OUT    = 12'h028;
    localparam logic [11:0] ADDR_CRYPTO_TAG_OUT0    = 12'h02C;
    localparam logic [11:0] ADDR_CRYPTO_TAG_OUT1    = 12'h030;
    localparam logic [11:0] ADDR_CRYPTO_TAG_OUT2    = 12'h034;
    localparam logic [11:0] ADDR_CRYPTO_TAG_OUT3    = 12'h038;

    localparam logic [11:0] ADDR_KEY_ID             = 12'h040;
    localparam logic [11:0] ADDR_KEY_STATUS         = 12'h044;
    localparam logic [11:0] ADDR_KEY_LOAD_CTRL      = 12'h048;
    localparam logic [11:0] ADDR_KEY_EPOCH          = 12'h04C;
    localparam logic [11:0] ADDR_KEY_PROV_DATA      = 12'h050;

    localparam logic [11:0] ADDR_NONCE_STATUS       = 12'h064;
    localparam logic [11:0] ADDR_NONCE_DATA0        = 12'h06C;
    localparam logic [11:0] ADDR_NONCE_DATA1        = 12'h070;
    localparam logic [11:0] ADDR_NONCE_DATA2        = 12'h074;
    localparam logic [11:0] ADDR_NONCE_DATA3        = 12'h078;

    localparam logic [11:0] ADDR_SEC_EVENT_STATUS   = 12'h080;
    localparam logic [11:0] ADDR_SEC_EVENT_CLEAR    = 12'h088;

    localparam logic [11:0] ADDR_RX_NONCE_DATA0     = 12'h0B0;
    localparam logic [11:0] ADDR_RX_NONCE_DATA1     = 12'h0B4;
    localparam logic [11:0] ADDR_RX_NONCE_DATA2     = 12'h0B8;
    localparam logic [11:0] ADDR_RX_NONCE_DATA3     = 12'h0BC;

    localparam logic [11:0] ADDR_CRYPTO_TAG_IN0     = 12'h0C0;
    localparam logic [11:0] ADDR_CRYPTO_TAG_IN1     = 12'h0C4;
    localparam logic [11:0] ADDR_CRYPTO_TAG_IN2     = 12'h0C8;
    localparam logic [11:0] ADDR_CRYPTO_TAG_IN3     = 12'h0CC;

    // Privilege / requester encodings matching key_access_controller
    localparam logic [1:0] REQ_SEC_CTRL   = 2'd0;
    localparam logic [1:0] REQ_CPU_CORE   = 2'd1;
    localparam logic [11:0] UNUSED_MASK   = 12'h000;
    localparam logic [1:0] PRIV_UNTRUSTED = 2'b00;
    localparam logic [1:0] PRIV_TRUSTED   = 2'b01;
    localparam logic [1:0] PRIV_SEC_ADMIN = 2'b11;

    // ------------------------------------------------------------------------
    // Subsystem Signals
    // ------------------------------------------------------------------------
    logic         sub_cmd_valid, sub_cmd_ready;
    logic [2:0]   sub_cmd_op, sub_cmd_key_id;
    logic [1:0]   sub_cmd_req_id, sub_cmd_priv;
    logic         sub_cmd_hw_auth;
    logic         sub_cmd_done, sub_cmd_denied;

    logic         sub_key_load_valid, sub_key_load_ready, sub_key_load_abort;
    logic [31:0]  sub_key_data;

    logic         sub_crypto_req_valid, sub_crypto_req_ready;
    logic         sub_crypto_is_decrypt, sub_crypto_ad_empty, sub_crypto_msg_empty;
    logic [2:0]   sub_crypto_key_id;
    logic [1:0]   sub_crypto_req_id, sub_crypto_priv;
    logic         sub_crypto_hw_auth;
    logic [127:0] sub_crypto_rx_nonce, sub_crypto_rx_tag;

    logic [127:0] sub_ad_data, sub_msg_in_data, sub_msg_out_data;
    logic         sub_ad_valid, sub_ad_ready, sub_ad_last;
    logic [4:0]   sub_ad_byte_count;
    logic         sub_msg_in_valid, sub_msg_in_ready, sub_msg_in_last;
    logic [4:0]   sub_msg_in_byte_count;
    logic         sub_msg_out_valid, sub_msg_out_ready, sub_msg_out_last;
    logic [4:0]   sub_msg_out_byte_count;

    logic [127:0] sub_alloc_nonce, sub_tag_out;
    logic         sub_alloc_nonce_valid, sub_tag_valid;
    logic         sub_auth_valid, sub_auth_success, sub_auth_failure;
    logic         sub_busy, sub_done, sub_error;

    logic         sub_event_clear;
    logic [NUM_KEYS-1:0] sub_key_valid, sub_key_locked;
    logic [31:0]  sub_key_epoch;
    logic [NUM_KEYS-1:0] sub_nonce_exhausted, sub_nonce_overflow;
    logic         sub_nonce_sec_fault, sub_sec_event, sub_sec_error;
    logic [3:0]   sub_sec_event_code;
    logic [7:0]   sub_sticky_denial_flags, sub_denied_count;

    // ------------------------------------------------------------------------
    // MMIO Registers & Streaming Buffers
    // ------------------------------------------------------------------------
    logic         sec_en_q, priv_drop_q, lock_admin_q;
    logic         is_decrypt_q;
    logic [2:0]   key_id_q;
    logic [15:0]  ad_len_q, data_len_q;
    logic [127:0] rx_nonce_q, rx_tag_q;

    // Key admin command staging
    logic         cmd_pending_q, cmd_denied_sticky_q;
    logic [2:0]   cmd_op_q;
    logic         cmd_use_admin_q;
    logic [1:0]   prov_word_cnt_q;

    // Crypto sticky status
    logic         crypto_req_pending_q;
    logic         done_sticky_q, auth_ok_sticky_q, auth_fail_sticky_q, err_sticky_q;
    logic         tag_valid_sticky_q, alloc_nonce_valid_sticky_q;
    logic [127:0] tag_out_latch_q, alloc_nonce_latch_q;

    // Input 128-bit packing buffer + 4-entry Input Block FIFO (overlaps CPU writes with Ascon permutation)
    localparam int IN_FIFO_DEPTH = 4;
    logic [15:0]  ad_rem_q, msg_rem_q;
    logic [31:0]  in_words_q [0:3];
    logic [1:0]   in_word_idx_q;
    logic [127:0] in_fifo_data_q   [0:IN_FIFO_DEPTH-1];
    logic [4:0]   in_fifo_bytes_q  [0:IN_FIFO_DEPTH-1];
    logic         in_fifo_is_ad_q  [0:IN_FIFO_DEPTH-1];
    logic         in_fifo_last_q   [0:IN_FIFO_DEPTH-1];
    logic [1:0]   in_fifo_wr_ptr_q, in_fifo_rd_ptr_q;
    logic [2:0]   in_fifo_cnt_q;
    wire          in_fifo_empty = (in_fifo_cnt_q == 3'd0);
    wire          in_fifo_full  = (in_fifo_cnt_q == IN_FIFO_DEPTH[2:0]);

    // Output 32-bit FIFO (stores up to QUARANTINE_DEPTH 128-bit blocks as 32-bit words)
    localparam int OUT_WORD_DEPTH = QUARANTINE_DEPTH * 4;
    logic [31:0]  out_words_q [0:OUT_WORD_DEPTH-1];
    logic [5:0]   out_wr_ptr_q, out_rd_ptr_q, out_word_cnt_q;
    wire          out_fifo_empty = (out_word_cnt_q == 6'd0);
    wire          out_fifo_has_room = (out_word_cnt_q <= (OUT_WORD_DEPTH - 4));

    // Bus response registers
    logic         ready_q, error_q;
    logic [31:0]  rdata_q;
    assign ready_o = ready_q;
    assign rdata_o = rdata_q;
    assign error_o = error_q;

    assign sec_event_o = sub_sec_event;
    assign sec_error_o = sub_sec_error;

    // ------------------------------------------------------------------------
    // Instantiate secure_subsystem_top
    // ------------------------------------------------------------------------
    secure_subsystem_top #(
        .NUM_KEYS         (NUM_KEYS),
        .NUM_REQS         (NUM_REQS),
        .NM_CTR_WIDTH     (NM_CTR_WIDTH),
        .QUARANTINE_DEPTH (QUARANTINE_DEPTH)
    ) u_secure_subsystem (
        .clk_i                 (clk_i),
        .rst_ni                (rst_ni),

        .cmd_valid_i           (sub_cmd_valid),
        .cmd_ready_o           (sub_cmd_ready),
        .cmd_op_i              (sub_cmd_op),
        .cmd_key_id_i          (sub_cmd_key_id),
        .cmd_req_id_i          (sub_cmd_req_id),
        .cmd_priv_i            (sub_cmd_priv),
        .cmd_hw_auth_i         (sub_cmd_hw_auth),
        .cmd_done_o            (sub_cmd_done),
        .cmd_denied_o          (sub_cmd_denied),

        .key_load_valid_i      (sub_key_load_valid),
        .key_load_ready_o      (sub_key_load_ready),
        .key_data_i            (sub_key_data),
        .key_load_abort_i      (sub_key_load_abort),

        .crypto_req_valid_i    (sub_crypto_req_valid),
        .crypto_req_ready_o    (sub_crypto_req_ready),
        .crypto_is_decrypt_i   (sub_crypto_is_decrypt),
        .crypto_key_id_i       (sub_crypto_key_id),
        .crypto_req_id_i       (sub_crypto_req_id),
        .crypto_priv_i         (sub_crypto_priv),
        .crypto_hw_auth_i      (sub_crypto_hw_auth),
        .crypto_ad_empty_i     (sub_crypto_ad_empty),
        .crypto_msg_empty_i    (sub_crypto_msg_empty),
        .crypto_rx_nonce_i     (sub_crypto_rx_nonce),
        .crypto_rx_tag_i       (sub_crypto_rx_tag),

        .ad_data_i             (sub_ad_data),
        .ad_valid_i            (sub_ad_valid),
        .ad_ready_o            (sub_ad_ready),
        .ad_last_i             (sub_ad_last),
        .ad_byte_count_i       (sub_ad_byte_count),

        .msg_in_data_i         (sub_msg_in_data),
        .msg_in_valid_i        (sub_msg_in_valid),
        .msg_in_ready_o        (sub_msg_in_ready),
        .msg_in_last_i         (sub_msg_in_last),
        .msg_in_byte_count_i   (sub_msg_in_byte_count),

        .msg_out_data_o        (sub_msg_out_data),
        .msg_out_valid_o       (sub_msg_out_valid),
        .msg_out_ready_i       (sub_msg_out_ready),
        .msg_out_last_o        (sub_msg_out_last),
        .msg_out_byte_count_o  (sub_msg_out_byte_count),

        .alloc_nonce_o         (sub_alloc_nonce),
        .alloc_nonce_valid_o   (sub_alloc_nonce_valid),
        .tag_out_o             (sub_tag_out),
        .tag_valid_o           (sub_tag_valid),
        .auth_valid_o          (sub_auth_valid),
        .auth_success_o        (sub_auth_success),
        .auth_failure_o        (sub_auth_failure),
        .busy_o                (sub_busy),
        .done_o                (sub_done),
        .error_o               (sub_error),

        .persist_valid_i       (persist_valid_i),
        .event_clear_i         (sub_event_clear),
        .key_valid_o           (sub_key_valid),
        .key_locked_o          (sub_key_locked),
        .key_epoch_o           (sub_key_epoch),
        .nonce_exhausted_o     (sub_nonce_exhausted),
        .nonce_overflow_o      (sub_nonce_overflow),
        .nonce_sec_fault_o     (sub_nonce_sec_fault),
        .sec_event_o           (sub_sec_event),
        .sec_event_code_o      (sub_sec_event_code),
        .sticky_denial_flags_o (sub_sticky_denial_flags),
        .denied_count_o        (sub_denied_count),
        .sec_error_o           (sub_sec_error)
    );

    // ------------------------------------------------------------------------
    // Combinational Wiring to secure_subsystem_top
    // ------------------------------------------------------------------------
    wire [1:0] cpu_priv_eff = priv_drop_q ? PRIV_UNTRUSTED : PRIV_TRUSTED;

    assign sub_cmd_valid   = cmd_pending_q;
    assign sub_cmd_op      = cmd_op_q;
    assign sub_cmd_key_id  = key_id_q;
    assign sub_cmd_req_id  = cmd_use_admin_q ? REQ_SEC_CTRL   : REQ_CPU_CORE;
    assign sub_cmd_priv    = cmd_use_admin_q ? PRIV_SEC_ADMIN : cpu_priv_eff;
    assign sub_cmd_hw_auth = cmd_use_admin_q ? 1'b1           : !priv_drop_q;

    assign sub_crypto_req_valid  = crypto_req_pending_q;
    assign sub_crypto_is_decrypt = is_decrypt_q;
    assign sub_crypto_key_id     = key_id_q;
    assign sub_crypto_req_id     = REQ_CPU_CORE;
    assign sub_crypto_priv       = cpu_priv_eff;
    assign sub_crypto_hw_auth    = sec_en_q;
    assign sub_crypto_ad_empty   = (ad_len_q == 16'd0);
    assign sub_crypto_msg_empty  = (data_len_q == 16'd0);
    assign sub_crypto_rx_nonce   = rx_nonce_q;
    assign sub_crypto_rx_tag     = rx_tag_q;

    assign sub_ad_data       = in_fifo_data_q[in_fifo_rd_ptr_q];
    assign sub_ad_valid      = !in_fifo_empty && in_fifo_is_ad_q[in_fifo_rd_ptr_q];
    assign sub_ad_last       = in_fifo_last_q[in_fifo_rd_ptr_q];
    assign sub_ad_byte_count = in_fifo_bytes_q[in_fifo_rd_ptr_q];

    assign sub_msg_in_data       = in_fifo_data_q[in_fifo_rd_ptr_q];
    assign sub_msg_in_valid      = !in_fifo_empty && !in_fifo_is_ad_q[in_fifo_rd_ptr_q];
    assign sub_msg_in_last       = in_fifo_last_q[in_fifo_rd_ptr_q];
    assign sub_msg_in_byte_count = in_fifo_bytes_q[in_fifo_rd_ptr_q];

    assign sub_msg_out_ready = out_fifo_has_room;

    // ------------------------------------------------------------------------
    // Sequential Control, Streaming Packing, Output FIFO & Bus Handler
    // ------------------------------------------------------------------------
    wire [11:0] reg_offset = {addr_i[11:2], 2'b00};
    wire        in_ready_sig = !in_fifo_full && ((ad_rem_q != 16'd0) || (msg_rem_q != 16'd0));
    wire        in_fifo_pop  = !in_fifo_empty &&
                               ((in_fifo_is_ad_q[in_fifo_rd_ptr_q] && sub_ad_ready) ||
                                (!in_fifo_is_ad_q[in_fifo_rd_ptr_q] && sub_msg_in_ready));

    integer idx;
    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            sec_en_q                   <= 1'b1;
            priv_drop_q                <= 1'b0;
            lock_admin_q               <= 1'b0;
            is_decrypt_q               <= 1'b0;
            key_id_q                   <= 3'd0;
            ad_len_q                   <= 16'd0;
            data_len_q                 <= 16'd0;
            rx_nonce_q                 <= 128'h0;
            rx_tag_q                   <= 128'h0;

            cmd_pending_q              <= 1'b0;
            cmd_denied_sticky_q        <= 1'b0;
            cmd_op_q                   <= 3'd0;
            cmd_use_admin_q            <= 1'b0;
            prov_word_cnt_q            <= 2'd0;

            sub_key_load_valid         <= 1'b0;
            sub_key_data               <= 32'h0;
            sub_key_load_abort         <= 1'b0;
            sub_event_clear            <= 1'b0;

            crypto_req_pending_q       <= 1'b0;
            done_sticky_q              <= 1'b0;
            auth_ok_sticky_q           <= 1'b0;
            auth_fail_sticky_q         <= 1'b0;
            err_sticky_q               <= 1'b0;
            tag_valid_sticky_q         <= 1'b0;
            alloc_nonce_valid_sticky_q <= 1'b0;
            tag_out_latch_q            <= 128'h0;
            alloc_nonce_latch_q        <= 128'h0;

            ad_rem_q                   <= 16'd0;
            msg_rem_q                  <= 16'd0;
            in_word_idx_q              <= 2'd0;
            in_fifo_wr_ptr_q           <= 2'd0;
            in_fifo_rd_ptr_q           <= 2'd0;
            in_fifo_cnt_q              <= 3'd0;
            for (idx = 0; idx < 4; idx = idx + 1) in_words_q[idx] <= 32'h0;
            for (idx = 0; idx < IN_FIFO_DEPTH; idx = idx + 1) begin
                in_fifo_data_q[idx]  <= 128'h0;
                in_fifo_bytes_q[idx] <= 5'd0;
                in_fifo_is_ad_q[idx] <= 1'b0;
                in_fifo_last_q[idx]  <= 1'b0;
            end

            out_wr_ptr_q               <= 6'd0;
            out_rd_ptr_q               <= 6'd0;
            out_word_cnt_q             <= 6'd0;
            for (idx = 0; idx < OUT_WORD_DEPTH; idx = idx + 1) out_words_q[idx] <= 32'h0;

            ready_q                    <= 1'b0;
            error_q                    <= 1'b0;
            rdata_q                    <= 32'h0;
        end else begin
            // Single-cycle pulse defaults
            ready_q            <= 1'b0;
            error_q            <= 1'b0;
            sub_key_load_valid <= 1'b0;
            sub_key_load_abort <= 1'b0;
            sub_event_clear    <= 1'b0;

            // Handshake completions
            if (cmd_pending_q && (sub_cmd_ready || sub_cmd_done || sub_cmd_denied)) begin
                cmd_pending_q <= 1'b0;
            end
            if (sub_cmd_denied) begin
                cmd_denied_sticky_q <= 1'b1;
            end

            if (crypto_req_pending_q && sub_crypto_req_ready) begin
                crypto_req_pending_q <= 1'b0;
            end

            if (in_fifo_pop) begin
                in_fifo_rd_ptr_q <= in_fifo_rd_ptr_q + 2'd1;
                in_fifo_cnt_q    <= in_fifo_cnt_q - 3'd1;
            end

            // Subsystem status latches (gated by !crypto_req_pending_q && sub_busy to ignore stale ST_IDLE outputs)
            if (!crypto_req_pending_q && sub_busy) begin
                if (sub_alloc_nonce_valid) begin
                    alloc_nonce_latch_q        <= sub_alloc_nonce;
                    alloc_nonce_valid_sticky_q <= 1'b1;
                end
                if (sub_tag_valid) begin
                    tag_out_latch_q    <= sub_tag_out;
                    tag_valid_sticky_q <= 1'b1;
                end
                if (sub_auth_valid && tag_valid_sticky_q) begin
                    if (sub_auth_success) auth_ok_sticky_q   <= 1'b1;
                    if (sub_auth_failure) auth_fail_sticky_q <= 1'b1;
                end
                if (sub_done)  done_sticky_q <= 1'b1;
            end
            if (sub_error || sub_sec_error) err_sticky_q <= 1'b1;

            // Capture 128-bit output blocks into 32-bit word FIFO (only emitted on valid encrypt or auth-verified decrypt)
            if (sub_msg_out_valid && out_fifo_has_room) begin
                int words_in_blk;
                words_in_blk = (sub_msg_out_byte_count == 5'd0) ? 0 : ((sub_msg_out_byte_count + 5'd3) >> 2);
                if (words_in_blk > 0) begin
                    for (int w = 0; w < 4; w = w + 1) begin
                        if (w < words_in_blk) begin
                            out_words_q[(out_wr_ptr_q + w) % OUT_WORD_DEPTH] <= sub_msg_out_data[w*32 +: 32];
                        end
                    end
                    out_wr_ptr_q   <= (out_wr_ptr_q + words_in_blk[5:0]) % OUT_WORD_DEPTH;
                    out_word_cnt_q <= out_word_cnt_q + words_in_blk[5:0];
                end
            end

            // Bus Transaction Handling (1-cycle synchronous response; guard !ready_q against double-sampling)
            if (req_i && !ready_q) begin
                ready_q <= 1'b1;
                rdata_q <= 32'h0000_0000;

                if (we_i) begin
                    // -------------------- WRITE --------------------
                    case (reg_offset)
                        ADDR_SECURITY_CTRL: begin
                            sec_en_q <= wdata_i[0];
                            if (wdata_i[1]) priv_drop_q  <= 1'b1;
                            if (wdata_i[3]) lock_admin_q <= 1'b1;
                            if (wdata_i[2]) begin
                                if (sub_busy || crypto_req_pending_q) begin
                                    // Reject wrapper soft-reset while accelerator is active to prevent desync
                                    error_q <= 1'b1;
                                end else begin
                                    // Soft reset of wrapper streaming/sticky status & abort any partial key load
                                    ad_rem_q                   <= 16'd0;
                                    msg_rem_q                  <= 16'd0;
                                    in_word_idx_q              <= 2'd0;
                                    in_fifo_wr_ptr_q           <= 2'd0;
                                    in_fifo_rd_ptr_q           <= 2'd0;
                                    in_fifo_cnt_q              <= 3'd0;
                                    out_wr_ptr_q               <= 6'd0;
                                    out_rd_ptr_q               <= 6'd0;
                                    out_word_cnt_q             <= 6'd0;
                                    done_sticky_q              <= 1'b0;
                                    auth_ok_sticky_q           <= 1'b0;
                                    auth_fail_sticky_q         <= 1'b0;
                                    err_sticky_q               <= 1'b0;
                                    tag_valid_sticky_q         <= 1'b0;
                                    alloc_nonce_valid_sticky_q <= 1'b0;
                                    prov_word_cnt_q            <= 2'd0;
                                    sub_key_load_abort         <= 1'b1;
                                end
                            end
                        end

                        ADDR_CRYPTO_CTRL: begin
                            if (wdata_i[1]) begin
                                out_wr_ptr_q   <= 6'd0;
                                out_rd_ptr_q   <= 6'd0;
                                out_word_cnt_q <= 6'd0;
                            end
                            if (wdata_i[0]) begin
                                if (sub_busy || crypto_req_pending_q) begin
                                    error_q <= 1'b1;
                                end else begin
                                    crypto_req_pending_q       <= 1'b1;
                                    done_sticky_q              <= 1'b0;
                                    auth_ok_sticky_q           <= 1'b0;
                                    auth_fail_sticky_q         <= 1'b0;
                                    err_sticky_q               <= 1'b0;
                                    tag_valid_sticky_q         <= 1'b0;
                                    alloc_nonce_valid_sticky_q <= 1'b0;
                                    tag_out_latch_q            <= 128'h0;
                                    alloc_nonce_latch_q        <= 128'h0;
                                    ad_rem_q                   <= ad_len_q;
                                    msg_rem_q                  <= data_len_q;
                                    in_word_idx_q              <= 2'd0;
                                    in_fifo_wr_ptr_q           <= 2'd0;
                                    in_fifo_rd_ptr_q           <= 2'd0;
                                    in_fifo_cnt_q              <= 3'd0;
                                    out_wr_ptr_q               <= 6'd0;
                                    out_rd_ptr_q               <= 6'd0;
                                    out_word_cnt_q             <= 6'd0;
                                end
                            end
                        end

                        ADDR_CRYPTO_CONFIG:   if (!sub_busy && !crypto_req_pending_q) is_decrypt_q <= wdata_i[0]; else error_q <= 1'b1;
                        ADDR_CRYPTO_AD_LEN:   if (!sub_busy && !crypto_req_pending_q) ad_len_q     <= wdata_i[15:0]; else error_q <= 1'b1;
                        ADDR_CRYPTO_DATA_LEN: if (!sub_busy && !crypto_req_pending_q) data_len_q   <= wdata_i[15:0]; else error_q <= 1'b1;

                        ADDR_CRYPTO_DATA_IN: begin
                            if (!in_ready_sig) begin
                                error_q <= 1'b1;
                            end else if (ad_rem_q != 16'd0) begin
                                logic [15:0] cur_blk_total;
                                logic [1:0]  last_word_idx;
                                logic [127:0] next_blk_data;
                                in_words_q[in_word_idx_q] <= wdata_i;
                                cur_blk_total = (ad_rem_q > 16'd16) ? 16'd16 : ad_rem_q;
                                last_word_idx = (cur_blk_total[4:0] - 5'd1) >> 2;
                                if (in_word_idx_q == last_word_idx) begin
                                    next_blk_data = {in_words_q[3], in_words_q[2], in_words_q[1], in_words_q[0]};
                                    next_blk_data[in_word_idx_q*32 +: 32] = wdata_i;
                                    in_fifo_data_q[in_fifo_wr_ptr_q]  <= next_blk_data;
                                    in_fifo_bytes_q[in_fifo_wr_ptr_q] <= cur_blk_total[4:0];
                                    in_fifo_is_ad_q[in_fifo_wr_ptr_q] <= 1'b1;
                                    in_fifo_last_q[in_fifo_wr_ptr_q]  <= (ad_rem_q <= 16'd16);
                                    in_fifo_wr_ptr_q                  <= in_fifo_wr_ptr_q + 2'd1;
                                    in_fifo_cnt_q                     <= in_fifo_pop ? in_fifo_cnt_q : (in_fifo_cnt_q + 3'd1);
                                    ad_rem_q                          <= ad_rem_q - cur_blk_total;
                                    in_word_idx_q                     <= 2'd0;
                                end else begin
                                    in_word_idx_q <= in_word_idx_q + 2'd1;
                                end
                            end else begin
                                logic [15:0] cur_blk_total;
                                logic [1:0]  last_word_idx;
                                logic [127:0] next_blk_data;
                                in_words_q[in_word_idx_q] <= wdata_i;
                                cur_blk_total = (msg_rem_q > 16'd16) ? 16'd16 : msg_rem_q;
                                last_word_idx = (cur_blk_total[4:0] - 5'd1) >> 2;
                                if (in_word_idx_q == last_word_idx) begin
                                    next_blk_data = {in_words_q[3], in_words_q[2], in_words_q[1], in_words_q[0]};
                                    next_blk_data[in_word_idx_q*32 +: 32] = wdata_i;
                                    in_fifo_data_q[in_fifo_wr_ptr_q]  <= next_blk_data;
                                    in_fifo_bytes_q[in_fifo_wr_ptr_q] <= cur_blk_total[4:0];
                                    in_fifo_is_ad_q[in_fifo_wr_ptr_q] <= 1'b0;
                                    in_fifo_last_q[in_fifo_wr_ptr_q]  <= (msg_rem_q <= 16'd16);
                                    in_fifo_wr_ptr_q                  <= in_fifo_wr_ptr_q + 2'd1;
                                    in_fifo_cnt_q                     <= in_fifo_pop ? in_fifo_cnt_q : (in_fifo_cnt_q + 3'd1);
                                    msg_rem_q                         <= msg_rem_q - cur_blk_total;
                                    in_word_idx_q                     <= 2'd0;
                                end else begin
                                    in_word_idx_q <= in_word_idx_q + 2'd1;
                                end
                            end
                        end

                        ADDR_KEY_ID: if (!sub_busy && !crypto_req_pending_q) key_id_q <= wdata_i[2:0]; else error_q <= 1'b1;

                        ADDR_KEY_LOAD_CTRL: begin
                            if (wdata_i[4]) begin
                                sub_key_load_abort <= 1'b1;
                                prov_word_cnt_q    <= 2'd0;
                            end else if (cmd_pending_q) begin
                                error_q <= 1'b1;
                            end else begin
                                cmd_use_admin_q     <= sec_admin_en_i && !lock_admin_q;
                                cmd_denied_sticky_q <= 1'b0;
                                if (wdata_i[0]) begin
                                    cmd_op_q        <= 3'd0;
                                    cmd_pending_q   <= 1'b1;
                                    prov_word_cnt_q <= 2'd0;
                                end else if (wdata_i[1]) begin
                                    cmd_op_q      <= 3'd1;
                                    cmd_pending_q <= 1'b1;
                                end else if (wdata_i[2]) begin
                                    cmd_op_q      <= 3'd2;
                                    cmd_pending_q <= 1'b1;
                                end else if (wdata_i[3]) begin
                                    cmd_op_q      <= 3'd3;
                                    cmd_pending_q <= 1'b1;
                                end else begin
                                    error_q <= 1'b1;
                                end
                            end
                        end

                        ADDR_KEY_PROV_DATA: begin
                            if (!sub_key_load_ready || !sec_admin_en_i || lock_admin_q) begin
                                error_q <= 1'b1;
                            end else begin
                                sub_key_load_valid <= 1'b1;
                                sub_key_data       <= wdata_i;
                                prov_word_cnt_q    <= prov_word_cnt_q + 2'd1;
                            end
                        end

                        ADDR_SEC_EVENT_CLEAR: begin
                            if (wdata_i[0]) begin
                                sub_event_clear     <= 1'b1;
                                cmd_denied_sticky_q <= 1'b0;
                                err_sticky_q        <= 1'b0;
                            end
                        end

                        ADDR_RX_NONCE_DATA0: rx_nonce_q[31:0]   <= wdata_i;
                        ADDR_RX_NONCE_DATA1: rx_nonce_q[63:32]  <= wdata_i;
                        ADDR_RX_NONCE_DATA2: rx_nonce_q[95:64]  <= wdata_i;
                        ADDR_RX_NONCE_DATA3: rx_nonce_q[127:96] <= wdata_i;

                        ADDR_CRYPTO_TAG_IN0: rx_tag_q[31:0]     <= wdata_i;
                        ADDR_CRYPTO_TAG_IN1: rx_tag_q[63:32]    <= wdata_i;
                        ADDR_CRYPTO_TAG_IN2: rx_tag_q[95:64]    <= wdata_i;
                        ADDR_CRYPTO_TAG_IN3: rx_tag_q[127:96]   <= wdata_i;

                        default: error_q <= 1'b1; // RO or unmapped register write
                    endcase
                end else begin
                    // -------------------- READ --------------------
                    case (reg_offset)
                        ADDR_SECURITY_CTRL:    rdata_q <= {28'h0, lock_admin_q, 1'b0, priv_drop_q, sec_en_q};
                        ADDR_SECURITY_STATUS:  rdata_q <= {25'h0, persist_valid_i, !priv_drop_q, (sec_admin_en_i && !lock_admin_q), sub_nonce_sec_fault, sub_sec_error, sub_busy, !sub_busy};
                        ADDR_SECURITY_VERSION: rdata_q <= 32'h0001_0000;
                        ADDR_SECURITY_CAP:     rdata_q <= 32'h0000_000F;

                        ADDR_CRYPTO_STATUS: rdata_q <= {
                            22'h0,
                            alloc_nonce_valid_sticky_q,
                            tag_valid_sticky_q,
                            auth_ok_sticky_q,
                            !out_fifo_empty,
                            in_ready_sig,
                            err_sticky_q,
                            auth_fail_sticky_q,
                            done_sticky_q,
                            sub_busy,
                            (!sub_busy && sub_crypto_req_ready)
                        };
                        ADDR_CRYPTO_CONFIG:   rdata_q <= {31'h0, is_decrypt_q};
                        ADDR_CRYPTO_AD_LEN:   rdata_q <= {16'h0, ad_len_q};
                        ADDR_CRYPTO_DATA_LEN: rdata_q <= {16'h0, data_len_q};

                        ADDR_CRYPTO_DATA_OUT: begin
                            if (out_fifo_empty) begin
                                rdata_q <= 32'h0000_0000;
                                error_q <= 1'b1;
                            end else begin
                                rdata_q        <= out_words_q[out_rd_ptr_q];
                                out_rd_ptr_q   <= (out_rd_ptr_q + 6'd1) % OUT_WORD_DEPTH;
                                // Adjust count accounting for any simultaneous 128-bit push
                                if (!(sub_msg_out_valid && out_fifo_has_room && sub_msg_out_byte_count != 5'd0)) begin
                                    out_word_cnt_q <= out_word_cnt_q - 6'd1;
                                end else begin
                                    int words_in_blk_r;
                                    words_in_blk_r = (sub_msg_out_byte_count + 5'd3) >> 2;
                                    out_word_cnt_q <= out_word_cnt_q + words_in_blk_r[5:0] - 6'd1;
                                end
                            end
                        end

                        ADDR_CRYPTO_TAG_OUT0: rdata_q <= tag_out_latch_q[31:0];
                        ADDR_CRYPTO_TAG_OUT1: rdata_q <= tag_out_latch_q[63:32];
                        ADDR_CRYPTO_TAG_OUT2: rdata_q <= tag_out_latch_q[95:64];
                        ADDR_CRYPTO_TAG_OUT3: rdata_q <= tag_out_latch_q[127:96];

                        ADDR_KEY_ID:     rdata_q <= {29'h0, key_id_q};
                        ADDR_KEY_STATUS: rdata_q <= {8'h0, sub_key_locked, sub_key_valid, 2'b00, prov_word_cnt_q, cmd_denied_sticky_q, cmd_pending_q, sub_key_locked[key_id_q], sub_key_valid[key_id_q]};
                        ADDR_KEY_EPOCH:  rdata_q <= sub_key_epoch;

                        ADDR_NONCE_STATUS: rdata_q <= {8'h0, sub_nonce_overflow, sub_nonce_exhausted, 4'h0, sub_nonce_sec_fault, (|sub_nonce_overflow), (|sub_nonce_exhausted), alloc_nonce_valid_sticky_q};
                        ADDR_NONCE_DATA0:  rdata_q <= alloc_nonce_latch_q[31:0];
                        ADDR_NONCE_DATA1:  rdata_q <= alloc_nonce_latch_q[63:32];
                        ADDR_NONCE_DATA2:  rdata_q <= alloc_nonce_latch_q[95:64];
                        ADDR_NONCE_DATA3:  rdata_q <= alloc_nonce_latch_q[127:96];

                        ADDR_SEC_EVENT_STATUS: rdata_q <= {10'h0, sub_nonce_sec_fault, sub_sec_error, sub_denied_count, sub_sticky_denial_flags, sub_sec_event_code};

                        default: begin
                            // Includes WO registers (KEY_PROVISION_DATA, CRYPTO_DATA_IN, RX_NONCE*, TAG_IN*) & unmapped
                            rdata_q <= 32'h0000_0000;
                            error_q <= 1'b1;
                        end
                    endcase
                end
            end
        end
    end

    logic _unused_ok;
    assign _unused_ok = &{1'b0, be_i, addr_i[31:12], addr_i[1:0], sub_cmd_done, sub_msg_out_last, UNUSED_MASK};

endmodule
