// ============================================================================
// File: secure_subsystem_top.sv
// Project: SecureCore-RV32I (Day 20 — Integrated Security Subsystem)
// Description: Top-level hardware integration of:
//                - key_access_controller (Day 19 authorization gate)
//                - key_manager (Day 18 protected 8x128-bit key storage)
//                - nonce_manager (Day 16/17 monotonic nonce & fault guard)
//                - NIST SP 800-232 Ascon-AEAD128 pipeline (Days 7-13):
//                    ascon_init -> ascon_ad -> ascon_encrypt / ascon_decrypt
//                    -> ascon_finalize -> ascon_auth_controller
//              Enforces:
//                - Key provisioning & lifecycle gated by key_access_controller
//                - Encryption always allocates a fresh nonce via nonce_manager
//                - Decryption uses externally supplied rx_nonce & rx_tag
//                - Unauthenticated plaintext is quarantined & never released
//                - Key overwrite blocked while crypto transaction is active
// ============================================================================

`timescale 1ns / 1ps

module secure_subsystem_top #(
    parameter int NUM_KEYS         = 8,
    parameter int NUM_REQS         = 3,
    parameter int NM_CTR_WIDTH     = 64,
    parameter int QUARANTINE_DEPTH = 8
) (
    input  logic         clk_i,
    input  logic         rst_ni,

    // ------------------------------------------------------------------------
    // Key-Management Command Interface (routed through key_access_controller)
    // ------------------------------------------------------------------------
    input  logic         cmd_valid_i,
    output logic         cmd_ready_o,
    input  logic [2:0]   cmd_op_i,       // 0=LOAD, 1=LOCK, 2=INVAL, 3=ZEROIZE
    input  logic [2:0]   cmd_key_id_i,
    input  logic [1:0]   cmd_req_id_i,
    input  logic [1:0]   cmd_priv_i,
    input  logic         cmd_hw_auth_i,
    output logic         cmd_done_o,
    output logic         cmd_denied_o,

    // Write-only 32-bit key provisioning data port
    input  logic         key_load_valid_i,
    output logic         key_load_ready_o,
    input  logic [31:0]  key_data_i,
    input  logic         key_load_abort_i,

    // ------------------------------------------------------------------------
    // Cryptographic AEAD Transaction Interface
    // ------------------------------------------------------------------------
    input  logic         crypto_req_valid_i,
    output logic         crypto_req_ready_o,
    input  logic         crypto_is_decrypt_i,
    input  logic [2:0]   crypto_key_id_i,
    input  logic [1:0]   crypto_req_id_i,
    input  logic [1:0]   crypto_priv_i,
    input  logic         crypto_hw_auth_i,
    input  logic         crypto_ad_empty_i,
    input  logic         crypto_msg_empty_i,
    input  logic [127:0] crypto_rx_nonce_i,
    input  logic [127:0] crypto_rx_tag_i,

    // Streaming Associated Data Input
    input  logic [127:0] ad_data_i,
    input  logic         ad_valid_i,
    output logic         ad_ready_o,
    input  logic         ad_last_i,
    input  logic [4:0]   ad_byte_count_i,

    // Streaming Message Input (PT on encrypt, CT on decrypt)
    input  logic [127:0] msg_in_data_i,
    input  logic         msg_in_valid_i,
    output logic         msg_in_ready_o,
    input  logic         msg_in_last_i,
    input  logic [4:0]   msg_in_byte_count_i,

    // Streaming Message Output (CT on encrypt, Authenticated PT on decrypt)
    output logic [127:0] msg_out_data_o,
    output logic         msg_out_valid_o,
    input  logic         msg_out_ready_i,
    output logic         msg_out_last_o,
    output logic [4:0]   msg_out_byte_count_o,

    // Cryptographic Outputs & Status
    output logic [127:0] alloc_nonce_o,
    output logic         alloc_nonce_valid_o,
    output logic [127:0] tag_out_o,
    output logic         tag_valid_o,
    output logic         auth_valid_o,
    output logic         auth_success_o,
    output logic         auth_failure_o,
    output logic         busy_o,
    output logic         done_o,
    output logic         error_o,

    // Security Status & Event Reporting (Day 20/22 monitor boundary)
    input  logic         persist_valid_i,
    input  logic         event_clear_i,
    output logic [NUM_KEYS-1:0] key_valid_o,
    output logic [NUM_KEYS-1:0] key_locked_o,
    output logic [31:0]  key_epoch_o,
    output logic [NUM_KEYS-1:0] nonce_exhausted_o,
    output logic [NUM_KEYS-1:0] nonce_overflow_o,
    output logic         nonce_sec_fault_o,
    output logic         sec_event_o,
    output logic [3:0]   sec_event_code_o,
    output logic [7:0]   sticky_denial_flags_o,
    output logic [7:0]   denied_count_o,
    output logic         sec_error_o
);

    localparam logic [3:0] ST_IDLE        = 4'd0;
    localparam logic [3:0] ST_AUTH_WAIT   = 4'd1;
    localparam logic [3:0] ST_NONCE_ALLOC = 4'd2;
    localparam logic [3:0] ST_INIT        = 4'd3;
    localparam logic [3:0] ST_AD          = 4'd4;
    localparam logic [3:0] ST_DATA        = 4'd5;
    localparam logic [3:0] ST_FINALIZE    = 4'd6;
    localparam logic [3:0] ST_AUTH_VERIFY = 4'd7;
    localparam logic [3:0] ST_DONE        = 4'd8;
    localparam logic [3:0] ST_ERR         = 4'd9;

    logic [3:0] fsm_q;

    // Latched crypto transaction parameters
    logic         is_dec_q;
    logic [2:0]   active_key_id_q;
    logic [1:0]   active_req_id_q;
    logic [1:0]   active_priv_q;
    logic         active_hw_auth_q;
    logic         ad_empty_q, msg_empty_q;
    logic [127:0] rx_nonce_q, rx_tag_q, active_nonce_q;
    logic         alloc_nonce_valid_q;
    logic [127:0] tag_out_q;
    logic         tag_valid_q;
    logic         done_q, error_q, sec_error_q;
    logic         sub_clear_q, ac_clear_q;

    // ------------------------------------------------------------------------
    // Key Access Controller Arbitration (crypto FSM vs external cmd_*)
    // ------------------------------------------------------------------------
    logic        kac_req_valid, kac_req_ready, kac_hw_auth;
    logic [2:0]  kac_req_op, kac_req_kid;
    logic [1:0]  kac_req_id, kac_priv;
    logic        kac_busy, kac_done, kac_denied;
    logic        kac_crypto_auth_grant, kac_crypto_is_dec, kac_nonce_trig;
    logic        kac_req_from_crypto_q;
    logic        crypto_kac_req;

    assign crypto_kac_req = (fsm_q == ST_AUTH_WAIT) && !kac_req_from_crypto_q && !kac_busy;

    // External cmd_* is accepted only when crypto FSM is idle
    logic cmd_active_path;
    assign cmd_active_path = (fsm_q == ST_IDLE);

    assign kac_req_valid = (fsm_q == ST_AUTH_WAIT) ? 1'b1 : (cmd_active_path ? cmd_valid_i : 1'b0);
    assign kac_req_op    = (fsm_q == ST_AUTH_WAIT) ? (is_dec_q ? 3'd5 : 3'd4) : cmd_op_i;
    assign kac_req_kid   = (fsm_q == ST_AUTH_WAIT) ? active_key_id_q : cmd_key_id_i;
    assign kac_req_id    = (fsm_q == ST_AUTH_WAIT) ? active_req_id_q : cmd_req_id_i;
    assign kac_priv      = (fsm_q == ST_AUTH_WAIT) ? active_priv_q : cmd_priv_i;
    assign kac_hw_auth   = (fsm_q == ST_AUTH_WAIT) ? active_hw_auth_q : cmd_hw_auth_i;

    assign cmd_ready_o   = cmd_active_path ? kac_req_ready : 1'b0;
    assign cmd_done_o    = (fsm_q == ST_IDLE) ? kac_done : 1'b0;
    assign cmd_denied_o  = (fsm_q == ST_IDLE) ? kac_denied : 1'b0;

    // ------------------------------------------------------------------------
    // Key Manager Signals
    // ------------------------------------------------------------------------
    logic        km_load_req, km_lock_req, km_inval_req, km_zeroize_all;
    logic [2:0]  km_load_kid, km_lock_kid, km_inval_kid;
    logic        km_load_done, km_key_error, km_busy;
    logic [127:0] km_active_key;
    logic        km_active_valid;
    logic [NUM_KEYS-1:0] km_key_valid, km_key_locked, km_key_zeroized, km_rekey_pulse;
    logic [31:0] km_key_epoch;
    logic [2:0]  km_err_code;
    logic        crypto_busy_sig;

    assign crypto_busy_sig = (fsm_q != ST_IDLE) && (fsm_q != ST_DONE) && (fsm_q != ST_ERR);

    key_access_controller #(.NUM_KEYS(NUM_KEYS)) u_kac (
        .clk_i                 (clk_i),
        .rst_ni                (rst_ni),
        .req_valid_i           (kac_req_valid),
        .req_ready_o           (kac_req_ready),
        .req_op_i              (kac_req_op),
        .req_key_id_i          (kac_req_kid),
        .requester_id_i        (kac_req_id),
        .priv_level_i          (kac_priv),
        .hw_auth_valid_i       (kac_hw_auth),
        .km_key_valid_i        (km_key_valid),
        .km_key_locked_i       (km_key_locked),
        .km_load_done_i        (km_load_done),
        .km_key_error_i        (km_key_error),
        .crypto_busy_i         (crypto_busy_sig),
        .active_key_id_i       (active_key_id_q),
        .km_load_req_o         (km_load_req),
        .km_load_key_id_o      (km_load_kid),
        .km_lock_req_o         (km_lock_req),
        .km_lock_key_id_o      (km_lock_kid),
        .km_inval_req_o        (km_inval_req),
        .km_inval_key_id_o     (km_inval_kid),
        .km_zeroize_all_o      (km_zeroize_all),
        .crypto_auth_grant_o   (kac_crypto_auth_grant),
        .crypto_is_decrypt_o   (kac_crypto_is_dec),
        .nonce_req_trigger_o   (kac_nonce_trig),
        .busy_o                (kac_busy),
        .done_o                (kac_done),
        .access_denied_o       (kac_denied),
        .sec_event_o           (sec_event_o),
        .sec_event_code_o      (sec_event_code_o),
        .sticky_denial_flags_o (sticky_denial_flags_o),
        .denied_count_o        (denied_count_o),
        .event_clear_i         (event_clear_i)
    );

    key_manager #(.NUM_KEYS(NUM_KEYS)) u_km (
        .clk_i              (clk_i),
        .rst_ni             (rst_ni),
        .key_load_req_i     (km_load_req),
        .load_key_id_i      (km_load_kid),
        .key_load_valid_i   (key_load_valid_i),
        .key_load_ready_o   (key_load_ready_o),
        .key_data_i         (key_data_i),
        .key_load_abort_i   (key_load_abort_i),
        .key_load_done_o    (km_load_done),
        .key_lock_req_i     (km_lock_req),
        .lock_key_id_i      (km_lock_kid),
        .key_inval_req_i    (km_inval_req),
        .inval_key_id_i     (km_inval_kid),
        .zeroize_all_i      (km_zeroize_all),
        .active_key_id_i    (active_key_id_q),
        .crypto_busy_i      (crypto_busy_sig),
        .active_key_o       (km_active_key),
        .active_key_valid_o (km_active_valid),
        .key_valid_o        (km_key_valid),
        .key_locked_o       (km_key_locked),
        .key_zeroized_o     (km_key_zeroized),
        .key_epoch_o        (km_key_epoch),
        .rekey_pulse_o      (km_rekey_pulse),
        .busy_o             (km_busy),
        .key_error_o        (km_key_error),
        .err_code_o         (km_err_code)
    );

    // ------------------------------------------------------------------------
    // Nonce Manager
    // ------------------------------------------------------------------------
    logic [NUM_REQS-1:0]  nm_req_valid, nm_req_ready;
    logic [NUM_REQS*3-1:0] nm_req_key_id;
    logic [127:0]         nm_nonce;
    logic                 nm_nonce_valid, nm_nonce_ack, nm_busy, nm_done;
    logic                 nm_sec_err, nm_dup_detect;
    logic [2:0]           nm_err_code;
    logic                 nm_req_pending_q;

    always @(*) begin
        nm_req_valid  = {NUM_REQS{1'b0}};
        nm_req_key_id = {(NUM_REQS*3){1'b0}};
        if (nm_req_pending_q) begin
            nm_req_valid[active_req_id_q]             = 1'b1;
            nm_req_key_id[active_req_id_q*3 +: 3]     = active_key_id_q;
        end
    end

    nonce_manager #(
        .NUM_KEYS  (NUM_KEYS),
        .NUM_REQS  (NUM_REQS),
        .CTR_WIDTH (NM_CTR_WIDTH)
    ) u_nm (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .req_valid_i     (nm_req_valid),
        .req_ready_o     (nm_req_ready),
        .req_key_id_i    (nm_req_key_id),
        .req_auth_mask_i ({NUM_REQS{1'b1}}),
        .key_valid_i     (km_key_valid),
        .key_epoch_i     (km_key_epoch),
        .rekey_pulse_i   (km_rekey_pulse),
        .persist_valid_i (persist_valid_i),
        .nonce_o         (nm_nonce),
        .nonce_valid_o   (nm_nonce_valid),
        .nonce_ack_i     (nm_nonce_ack),
        .busy_o          (nm_busy),
        .done_o          (nm_done),
        .exhausted_o     (nonce_exhausted_o),
        .overflow_o      (nonce_overflow_o),
        .sec_err_o       (nm_sec_err),
        .err_code_o      (nm_err_code),
        .sec_fault_o     (nonce_sec_fault_o),
        .dup_detect_o    (nm_dup_detect)
    );

    // ------------------------------------------------------------------------
    // Ascon-AEAD128 Pipeline Instances
    // ------------------------------------------------------------------------
    logic         init_start, init_busy, init_done;
    logic [319:0] init_state;

    ascon_init u_init (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .clear_i             (sub_clear_q),
        .start_i             (init_start),
        .key_i               (km_active_key),
        .nonce_i             (active_nonce_q),
        .busy_o              (init_busy),
        .done_o              (init_done),
        .initialized_state_o (init_state)
    );

    logic         ad_start, ad_busy, ad_done;
    logic [319:0] ad_state;

    ascon_ad u_ad (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .clear_i         (sub_clear_q),
        .start_i         (ad_start),
        .ad_empty_i      (ad_empty_q),
        .initial_state_i (init_state),
        .ad_data_i       (ad_data_i),
        .ad_valid_i      ((fsm_q == ST_AD) ? ad_valid_i : 1'b0),
        .ad_ready_o      (ad_ready_o),
        .ad_last_i       (ad_last_i),
        .ad_byte_count_i (ad_byte_count_i),
        .busy_o          (ad_busy),
        .done_o          (ad_done),
        .result_state_o  (ad_state)
    );

    logic         enc_start, enc_busy, enc_done, enc_err;
    logic [127:0] enc_ct_data;
    logic         enc_ct_valid, enc_ct_last, enc_pt_ready;
    logic [4:0]   enc_ct_bytes;
    logic [319:0] enc_state;

    ascon_encrypt u_enc (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .clear_i         (sub_clear_q),
        .start_i         (enc_start),
        .pt_empty_i      (msg_empty_q),
        .initial_state_i (ad_state),
        .pt_data_i       (msg_in_data_i),
        .pt_valid_i      ((fsm_q == ST_DATA && !is_dec_q) ? msg_in_valid_i : 1'b0),
        .pt_ready_o      (enc_pt_ready),
        .pt_last_i       (msg_in_last_i),
        .pt_byte_count_i (msg_in_byte_count_i),
        .ct_data_o       (enc_ct_data),
        .ct_valid_o      (enc_ct_valid),
        .ct_ready_i      ((!is_dec_q) ? msg_out_ready_i : 1'b0),
        .ct_last_o       (enc_ct_last),
        .ct_byte_count_o (enc_ct_bytes),
        .busy_o          (enc_busy),
        .done_o          (enc_done),
        .error_o         (enc_err),
        .result_state_o  (enc_state)
    );

    logic         dec_start, dec_busy, dec_done, dec_err, dec_ct_ready;
    logic [127:0] dec_prov_data;
    logic         dec_prov_valid, dec_prov_ready, dec_prov_last;
    logic [4:0]   dec_prov_bytes;
    logic         dec_auth_pt_valid_unused, dec_q_ovf;
    logic [319:0] dec_state;

    ascon_decrypt #(.STAGING_DEPTH(QUARANTINE_DEPTH)) u_dec (
        .clk_i                 (clk_i),
        .rst_ni                (rst_ni),
        .clear_i               (sub_clear_q),
        .start_i               (dec_start),
        .ct_empty_i            (msg_empty_q),
        .initial_state_i       (ad_state),
        .ct_data_i             (msg_in_data_i),
        .ct_valid_i            ((fsm_q == ST_DATA && is_dec_q) ? msg_in_valid_i : 1'b0),
        .ct_ready_o            (dec_ct_ready),
        .ct_last_i             (msg_in_last_i),
        .ct_byte_count_i       (msg_in_byte_count_i),
        .prov_release_en_i     (1'b1),
        .quarantine_discard_i  (1'b0),
        .prov_pt_data_o        (dec_prov_data),
        .prov_pt_valid_o       (dec_prov_valid),
        .prov_pt_ready_i       (dec_prov_ready),
        .prov_pt_last_o        (dec_prov_last),
        .prov_pt_byte_count_o  (dec_prov_bytes),
        .auth_pt_valid_o       (dec_auth_pt_valid_unused),
        .quarantine_overflow_o (dec_q_ovf),
        .busy_o                (dec_busy),
        .done_o                (dec_done),
        .error_o               (dec_err),
        .result_state_o        (dec_state)
    );

    logic         fin_start, fin_busy, fin_done;
    logic [127:0] fin_tag_out;
    logic [319:0] fin_final_state;

    ascon_finalize u_fin (
        .clk_i         (clk_i),
        .rst_ni        (rst_ni),
        .clear_i       (sub_clear_q),
        .start_i       (fin_start),
        .state_i       (is_dec_q ? dec_state : enc_state),
        .key_i         (km_active_key),
        .busy_o        (fin_busy),
        .done_o        (fin_done),
        .tag_out_o     (fin_tag_out),
        .final_state_o (fin_final_state)
    );

    logic         ac_start, ac_rcv_valid;
    logic [127:0] ac_pt_data;
    logic         ac_pt_valid, ac_pt_last;
    logic [4:0]   ac_pt_bytes;
    logic         ac_auth_valid, ac_auth_ok, ac_auth_fail, ac_sec_evt;
    logic         ac_disc, ac_ovf, ac_busy, ac_done;

    ascon_auth_controller #(.DEPTH(QUARANTINE_DEPTH)) u_auth (
        .clk_i                  (clk_i),
        .rst_ni                 (rst_ni),
        .clear_i                (ac_clear_q),
        .start_i                (ac_start),
        .expected_tag_i         (fin_tag_out),
        .expected_tag_valid_i   (is_dec_q ? fin_done : 1'b0),
        .received_tag_i         (rx_tag_q),
        .received_tag_valid_i   (ac_rcv_valid),
        .prov_pt_data_i         (dec_prov_data),
        .prov_pt_valid_i        (dec_prov_valid),
        .prov_pt_ready_o        (dec_prov_ready),
        .prov_pt_last_i         (dec_prov_last),
        .prov_pt_byte_count_i   (dec_prov_bytes),
        .auth_pt_data_o         (ac_pt_data),
        .auth_pt_valid_o        (ac_pt_valid),
        .auth_pt_ready_i        (is_dec_q ? msg_out_ready_i : 1'b0),
        .auth_pt_last_o         (ac_pt_last),
        .auth_pt_byte_count_o   (ac_pt_bytes),
        .auth_valid_o           (ac_auth_valid),
        .auth_success_o         (ac_auth_ok),
        .auth_failure_o         (ac_auth_fail),
        .sec_auth_fail_event_o  (ac_sec_evt),
        .discarded_o            (ac_disc),
        .overflow_o             (ac_ovf),
        .busy_o                 (ac_busy),
        .done_o                 (ac_done)
    );

    // ------------------------------------------------------------------------
    // Centralized Integration Control FSM
    // ------------------------------------------------------------------------
    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            fsm_q                 <= ST_IDLE;
            is_dec_q              <= 1'b0;
            active_key_id_q       <= 3'd0;
            active_req_id_q       <= 2'd0;
            active_priv_q         <= 2'b00;
            active_hw_auth_q      <= 1'b0;
            ad_empty_q            <= 1'b0;
            msg_empty_q           <= 1'b0;
            rx_nonce_q            <= 128'h0;
            rx_tag_q              <= 128'h0;
            active_nonce_q        <= 128'h0;
            alloc_nonce_valid_q   <= 1'b0;
            tag_out_q             <= 128'h0;
            tag_valid_q           <= 1'b0;
            done_q                <= 1'b0;
            error_q               <= 1'b0;
            sec_error_q           <= 1'b0;
            sub_clear_q           <= 1'b0;
            ac_clear_q            <= 1'b0;
            kac_req_from_crypto_q <= 1'b0;
            nm_req_pending_q      <= 1'b0;
            nm_nonce_ack          <= 1'b0;
            init_start            <= 1'b0;
            ad_start              <= 1'b0;
            enc_start             <= 1'b0;
            dec_start             <= 1'b0;
            fin_start             <= 1'b0;
            ac_start              <= 1'b0;
            ac_rcv_valid          <= 1'b0;
        end else begin
            // Default 1-cycle pulses
            done_q       <= 1'b0;
            error_q      <= 1'b0;
            sec_error_q  <= 1'b0;
            sub_clear_q  <= 1'b0;
            ac_clear_q   <= 1'b0;
            nm_nonce_ack <= 1'b0;
            init_start   <= 1'b0;
            ad_start     <= 1'b0;
            enc_start    <= 1'b0;
            dec_start    <= 1'b0;
            fin_start    <= 1'b0;
            ac_start     <= 1'b0;
            ac_rcv_valid <= 1'b0;

            if (nm_req_ready[active_req_id_q]) begin
                nm_req_pending_q <= 1'b0;
            end

            case (fsm_q)
                ST_IDLE: begin
                    alloc_nonce_valid_q   <= 1'b0;
                    kac_req_from_crypto_q <= 1'b0;
                    nm_req_pending_q      <= 1'b0;
                    if (crypto_req_valid_i && !kac_busy && !km_busy) begin
                        tag_valid_q     <= 1'b0;
                        is_dec_q         <= crypto_is_decrypt_i;
                        active_key_id_q  <= crypto_key_id_i;
                        active_req_id_q  <= crypto_req_id_i;
                        active_priv_q    <= crypto_priv_i;
                        active_hw_auth_q <= crypto_hw_auth_i;
                        ad_empty_q       <= crypto_ad_empty_i;
                        msg_empty_q     <= crypto_msg_empty_i;
                        rx_nonce_q      <= crypto_rx_nonce_i;
                        rx_tag_q        <= crypto_rx_tag_i;
                        fsm_q           <= ST_AUTH_WAIT;
                    end
                end

                ST_AUTH_WAIT: begin
                    if (kac_denied) begin
                        sub_clear_q <= 1'b1;
                        ac_clear_q  <= 1'b1;
                        fsm_q       <= ST_ERR;
                    end else if (kac_crypto_auth_grant) begin
                        if (is_dec_q) begin
                            active_nonce_q <= rx_nonce_q;
                            init_start     <= 1'b1;
                            ac_start       <= 1'b1;
                            fsm_q          <= ST_INIT;
                        end else begin
                            ac_clear_q       <= 1'b1; // clear prior decrypt auth status
                            nm_req_pending_q <= 1'b1;
                            fsm_q            <= ST_NONCE_ALLOC;
                        end
                    end
                end

                ST_NONCE_ALLOC: begin
                    if (nm_sec_err || nonce_sec_fault_o) begin
                        nm_req_pending_q <= 1'b0;
                        sub_clear_q      <= 1'b1;
                        ac_clear_q       <= 1'b1;
                        fsm_q            <= ST_ERR;
                    end else if (nm_nonce_valid) begin
                        active_nonce_q      <= nm_nonce;
                        alloc_nonce_valid_q <= 1'b1;
                        nm_nonce_ack        <= 1'b1;
                    end else if (nm_done) begin
                        init_start <= 1'b1;
                        fsm_q      <= ST_INIT;
                    end
                end

                ST_INIT: begin
                    if (init_done) begin
                        ad_start <= 1'b1;
                        fsm_q    <= ST_AD;
                    end
                end

                ST_AD: begin
                    if (ad_done) begin
                        if (is_dec_q) dec_start <= 1'b1;
                        else          enc_start <= 1'b1;
                        fsm_q <= ST_DATA;
                    end
                end

                ST_DATA: begin
                    if ((is_dec_q && (dec_err || dec_q_ovf || ac_ovf)) || (!is_dec_q && enc_err)) begin
                        sub_clear_q <= 1'b1;
                        ac_clear_q  <= 1'b1;
                        fsm_q       <= ST_ERR;
                    end else if ((is_dec_q && dec_done) || (!is_dec_q && enc_done)) begin
                        fin_start <= 1'b1;
                        if (is_dec_q) ac_rcv_valid <= 1'b1;
                        fsm_q <= ST_FINALIZE;
                    end
                end

                ST_FINALIZE: begin
                    if (fin_done) begin
                        tag_out_q   <= fin_tag_out;
                        tag_valid_q <= 1'b1;
                        if (is_dec_q) begin
                            fsm_q <= ST_AUTH_VERIFY;
                        end else begin
                            done_q <= 1'b1;
                            fsm_q  <= ST_DONE;
                        end
                    end
                end

                ST_AUTH_VERIFY: begin
                    if (ac_done) begin
                        if (ac_auth_fail) sec_error_q <= 1'b1;
                        done_q <= 1'b1;
                        fsm_q  <= ST_DONE;
                    end
                end

                ST_DONE: begin
                    rx_nonce_q <= 128'h0;
                    rx_tag_q   <= 128'h0;
                    fsm_q      <= ST_IDLE;
                end

                ST_ERR: begin
                    tag_valid_q    <= 1'b0;
                    tag_out_q      <= 128'h0;
                    rx_nonce_q     <= 128'h0;
                    rx_tag_q       <= 128'h0;
                    active_nonce_q <= 128'h0;
                    error_q        <= 1'b1;
                    sec_error_q    <= 1'b1;
                    fsm_q          <= ST_IDLE;
                end

                default: begin
                    fsm_q <= ST_ERR;
                end
            endcase
        end
    end

    assign crypto_req_ready_o   = (fsm_q == ST_IDLE) && !kac_busy && !km_busy;
    assign msg_in_ready_o       = (fsm_q == ST_DATA) ? (is_dec_q ? dec_ct_ready : enc_pt_ready) : 1'b0;
    assign msg_out_data_o       = is_dec_q ? ac_pt_data  : enc_ct_data;
    assign msg_out_valid_o      = is_dec_q ? ac_pt_valid : enc_ct_valid;
    assign msg_out_last_o       = is_dec_q ? ac_pt_last  : enc_ct_last;
    assign msg_out_byte_count_o = is_dec_q ? ac_pt_bytes : enc_ct_bytes;

    assign alloc_nonce_o       = active_nonce_q;
    assign alloc_nonce_valid_o = alloc_nonce_valid_q;
    assign tag_out_o           = tag_out_q;
    assign tag_valid_o         = tag_valid_q;
    assign auth_valid_o        = ac_auth_valid;
    assign auth_success_o      = ac_auth_ok;
    assign auth_failure_o      = ac_auth_fail;
    assign busy_o              = (fsm_q != ST_IDLE) || kac_busy || km_busy;
    assign done_o              = done_q;
    assign error_o             = error_q;
    assign sec_error_o         = sec_error_q || kac_denied || nm_sec_err || ac_sec_evt;
    assign key_valid_o         = km_key_valid;
    assign key_locked_o        = km_key_locked;
    assign key_epoch_o         = km_key_epoch;

endmodule
