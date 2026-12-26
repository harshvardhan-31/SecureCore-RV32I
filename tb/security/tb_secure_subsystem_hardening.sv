// ============================================================================
// File: tb_secure_subsystem_hardening.sv
// Project: SecureCore-RV32I (Day 22 — Security Hardening Regression)
// Description: Verifies Day 22 hardening remediations & invariants:
//                - F-22-01: Stale auth_valid/auth_success/tag_valid cleared
//                  on ST_ERR and on new encryption start
//                - F-22-02: Quarantine overflow (>128B) triggers ST_ERR +
//                  sub_clear_q/ac_clear_q wipe, followed by clean recovery
//                - F-22-03: key_manager blocks key_load_req while
//                  pending_inval_q[k]==1 (ERR_IN_USE)
//                - Concurrent security invariant monitors
// ============================================================================

`timescale 1ns / 1ps

module tb_secure_subsystem_hardening;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #500000;
        $display("[FAIL] Watchdog timeout!");
        $fatal(1, "tb_secure_subsystem_hardening timeout");
    end

    // ------------------------------------------------------------------------
    // Instance 1: Hardened secure_subsystem_top
    // ------------------------------------------------------------------------
    logic         cmd_valid, cmd_ready, cmd_hw_auth, cmd_done, cmd_denied;
    logic [2:0]   cmd_op, cmd_kid;
    logic [1:0]   cmd_rid, cmd_priv;
    logic         kl_valid, kl_ready, kl_abort;
    logic [31:0]  kl_data;

    logic         c_req_valid, c_req_ready, c_is_dec, c_hw_auth, c_ad_empty, c_msg_empty;
    logic [2:0]   c_kid;
    logic [1:0]   c_rid, c_priv;
    logic [127:0] c_rx_nonce, c_rx_tag;

    logic [127:0] ad_data, msg_in_data, msg_out_data, alloc_nonce, tag_out;
    logic         ad_valid, ad_ready, ad_last;
    logic         msg_in_valid, msg_in_ready, msg_in_last;
    logic         msg_out_valid, msg_out_ready, msg_out_last;
    logic [4:0]   ad_bytes, msg_in_bytes, msg_out_bytes;
    logic         alloc_nonce_valid, tag_valid, auth_valid, auth_ok, auth_fail;
    logic         busy, done, error, sec_error, persist_valid, evt_clear, sec_evt;
    logic [7:0]   key_valid, key_locked, nonce_exh, nonce_ovf, sticky_flags, denied_cnt;
    logic [31:0]  key_epoch;
    logic         nonce_sec_fault;
    logic [3:0]   sec_evt_code;

    secure_subsystem_top #(
        .NUM_KEYS         (8),
        .NUM_REQS         (3),
        .NM_CTR_WIDTH     (64),
        .QUARANTINE_DEPTH (8)
    ) u_top (
        .clk_i                 (clk),
        .rst_ni                (rst_n),
        .cmd_valid_i           (cmd_valid),
        .cmd_ready_o           (cmd_ready),
        .cmd_op_i              (cmd_op),
        .cmd_key_id_i          (cmd_kid),
        .cmd_req_id_i          (cmd_rid),
        .cmd_priv_i            (cmd_priv),
        .cmd_hw_auth_i         (cmd_hw_auth),
        .cmd_done_o            (cmd_done),
        .cmd_denied_o          (cmd_denied),
        .key_load_valid_i      (kl_valid),
        .key_load_ready_o      (kl_ready),
        .key_data_i            (kl_data),
        .key_load_abort_i      (kl_abort),
        .crypto_req_valid_i    (c_req_valid),
        .crypto_req_ready_o    (c_req_ready),
        .crypto_is_decrypt_i   (c_is_dec),
        .crypto_key_id_i       (c_kid),
        .crypto_req_id_i       (c_rid),
        .crypto_priv_i         (c_priv),
        .crypto_hw_auth_i      (c_hw_auth),
        .crypto_ad_empty_i     (c_ad_empty),
        .crypto_msg_empty_i    (c_msg_empty),
        .crypto_rx_nonce_i     (c_rx_nonce),
        .crypto_rx_tag_i       (c_rx_tag),
        .ad_data_i             (ad_data),
        .ad_valid_i            (ad_valid),
        .ad_ready_o            (ad_ready),
        .ad_last_i             (ad_last),
        .ad_byte_count_i       (ad_bytes),
        .msg_in_data_i         (msg_in_data),
        .msg_in_valid_i        (msg_in_valid),
        .msg_in_ready_o        (msg_in_ready),
        .msg_in_last_i         (msg_in_last),
        .msg_in_byte_count_i   (msg_in_bytes),
        .msg_out_data_o        (msg_out_data),
        .msg_out_valid_o       (msg_out_valid),
        .msg_out_ready_i       (msg_out_ready),
        .msg_out_last_o        (msg_out_last),
        .msg_out_byte_count_o  (msg_out_bytes),
        .alloc_nonce_o         (alloc_nonce),
        .alloc_nonce_valid_o   (alloc_nonce_valid),
        .tag_out_o             (tag_out),
        .tag_valid_o           (tag_valid),
        .auth_valid_o          (auth_valid),
        .auth_success_o        (auth_ok),
        .auth_failure_o        (auth_fail),
        .busy_o                (busy),
        .done_o                (done),
        .error_o               (error),
        .persist_valid_i       (persist_valid),
        .event_clear_i         (evt_clear),
        .key_valid_o           (key_valid),
        .key_locked_o          (key_locked),
        .key_epoch_o           (key_epoch),
        .nonce_exhausted_o     (nonce_exh),
        .nonce_overflow_o      (nonce_ovf),
        .nonce_sec_fault_o     (nonce_sec_fault),
        .sec_event_o           (sec_evt),
        .sec_event_code_o      (sec_evt_code),
        .sticky_denial_flags_o (sticky_flags),
        .denied_count_o        (denied_cnt),
        .sec_error_o           (sec_error)
    );

    // ------------------------------------------------------------------------
    // Instance 2: Standalone key_manager for F-22-03 pending_inval check
    // ------------------------------------------------------------------------
    logic        km2_load_req, km2_load_valid, km2_load_ready, km2_load_done;
    logic        km2_inval_req, km2_crypto_busy, km2_err, km2_act_valid;
    logic [31:0] km2_data;
    logic [7:0]  km2_valid;
    logic [2:0]  km2_err_code;

    key_manager #(.NUM_KEYS(8)) u_km_chk (
        .clk_i              (clk),
        .rst_ni             (rst_n),
        .key_load_req_i     (km2_load_req),
        .load_key_id_i      (3'd0),
        .key_load_valid_i   (km2_load_valid),
        .key_load_ready_o   (km2_load_ready),
        .key_data_i         (km2_data),
        .key_load_abort_i   (1'b0),
        .key_load_done_o    (km2_load_done),
        .key_lock_req_i     (1'b0),
        .lock_key_id_i      (3'd0),
        .key_inval_req_i    (km2_inval_req),
        .inval_key_id_i     (3'd0),
        .zeroize_all_i      (1'b0),
        .active_key_id_i    (3'd0),
        .crypto_busy_i      (km2_crypto_busy),
        .active_key_o       (),
        .active_key_valid_o (km2_act_valid),
        .key_valid_o        (km2_valid),
        .key_locked_o       (),
        .key_zeroized_o     (),
        .key_epoch_o        (),
        .rekey_pulse_o      (),
        .busy_o             (),
        .key_error_o        (km2_err),
        .err_code_o         (km2_err_code)
    );

    // Concurrent security invariant monitors on u_top
    always @(posedge clk) begin
        if (rst_n) begin
            if (error && (tag_valid || auth_valid || auth_ok)) begin
                $display("[FAIL] Invariant F-22-01: stale tag/auth valid during error!");
                err_cnt++;
            end
            if (done && error) begin
                $display("[FAIL] Invariant: done && error simultaneous!");
                err_cnt++;
            end
            if (u_top.is_dec_q && msg_out_valid && !auth_ok) begin
                $display("[FAIL] Invariant: PT released without auth_success!");
                err_cnt++;
            end
        end
    end

    task automatic check_eq1(input string name, input logic got, input logic exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_all();
        rst_n         = 1'b0;
        cmd_valid     = 1'b0; cmd_op = 3'd0; cmd_kid = 3'd0; cmd_rid = 2'd0;
        cmd_priv      = 2'b00; cmd_hw_auth = 1'b0;
        kl_valid      = 1'b0; kl_data = 32'h0; kl_abort = 1'b0;
        c_req_valid   = 1'b0; c_is_dec = 1'b0; c_kid = 3'd0; c_rid = 2'd0;
        c_priv        = 2'b00; c_hw_auth = 1'b0; c_ad_empty = 1'b0; c_msg_empty = 1'b0;
        c_rx_nonce    = 128'h0; c_rx_tag = 128'h0;
        ad_data       = 128'h0; ad_valid = 1'b0; ad_last = 1'b0; ad_bytes = 5'd0;
        msg_in_data   = 128'h0; msg_in_valid = 1'b0; msg_in_last = 1'b0; msg_in_bytes = 5'd0;
        msg_out_ready = 1'b1; persist_valid = 1'b0; evt_clear = 1'b0;
        km2_load_req  = 1'b0; km2_load_valid = 1'b0; km2_data = 32'h0;
        km2_inval_req = 1'b0; km2_crypto_busy = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
    endtask

    task automatic provision_k1();
        int g = 0; int w;
        logic [127:0] k1 = 128'h0F0E0D0C_0B0A0908_07060504_03020100;
        @(negedge clk);
        cmd_op = 3'd0; cmd_kid = 3'd0; cmd_rid = 2'd0; cmd_priv = 2'b11; cmd_hw_auth = 1'b1;
        cmd_valid = 1'b1;
        while (!cmd_done && g < 40) begin
            @(posedge clk); #1;
            if (cmd_ready) begin
                @(negedge clk); cmd_valid = 1'b0;
                for (w = 0; w < 4; w = w + 1) begin
                    while (!kl_ready && g < 40) begin @(posedge clk); #1; g++; end
                    @(negedge clk); kl_data = k1[w*32 +: 32]; kl_valid = 1'b1;
                    @(posedge clk); #1;
                end
                @(negedge clk); kl_valid = 1'b0;
            end
            g++;
        end
        @(posedge clk); #1;
    endtask

    task automatic run_16b_crypto(
        input  logic         is_dec,
        input  logic [127:0] rx_n,
        input  logic [127:0] rx_t,
        input  logic [127:0] in_blk,
        output logic [127:0] out_blk,
        output logic [127:0] out_n,
        output logic [127:0] out_t,
        output logic         got_err,
        output logic         got_aok
    );
        int g = 0; bit sent = 1'b0;
        out_blk = 128'h0; out_n = 128'h0; out_t = 128'h0;
        got_err = 1'b0; got_aok = 1'b0;
        @(negedge clk);
        c_is_dec = is_dec; c_kid = 3'd0; c_rid = 2'd1; c_priv = 2'b01; c_hw_auth = 1'b1;
        c_ad_empty = 1'b1; c_msg_empty = 1'b0; c_rx_nonce = rx_n; c_rx_tag = rx_t;
        c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        while (!done && !error && g < 300) begin
            @(posedge clk); #1;
            if (alloc_nonce_valid) out_n = alloc_nonce;
            if (msg_out_valid) out_blk = msg_out_data;
            if (!sent && msg_in_ready) begin
                @(negedge clk); msg_in_data = in_blk; msg_in_bytes = 5'd16;
                msg_in_last = 1'b1; msg_in_valid = 1'b1; sent = 1'b1;
            end else if (msg_in_valid) begin
                @(negedge clk); msg_in_valid = 1'b0; msg_in_last = 1'b0;
            end
            if (error) got_err = 1'b1;
            if (done) begin out_t = tag_out; got_aok = auth_ok; end
            g++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic [127:0] pt, ct, rec_pt, n0, t0, n_d, t_d;
        logic         ge, aok;
        int           w, g;

        pt = 128'h2F2E2D2C_2B2A2928_27262524_23222120;
        $display("=================================================================");
        $display("Starting Day 22 Hardening Regression: tb_secure_subsystem_hardening");
        $display("=================================================================");
        reset_all();
        provision_k1();

        // 1. F-22-01: Valid Enc -> Valid Dec -> Denied Enc (must clear auth_valid/auth_ok/tag_valid)
        run_16b_crypto(1'b0, 128'h0, 128'h0, pt, ct, n0, t0, ge, aok);
        check_eq1("F-22-01 Setup Enc: success", ge, 1'b0);

        run_16b_crypto(1'b1, n0, t0, ct, rec_pt, n_d, t_d, ge, aok);
        check_eq1("F-22-01 Setup Dec: auth_success==1", aok, 1'b1);
        check_eq1("F-22-01 Setup Dec: auth_valid==1", auth_valid, 1'b1);

        // Now trigger ST_ERR via untrusted request -> stale auth_valid/auth_ok/tag_valid MUST clear!
        @(negedge clk);
        c_is_dec = 1'b0; c_priv = 2'b00; c_hw_auth = 1'b1; c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        g = 0; while (!error && g < 30) begin @(posedge clk); #1; g++; end
        check_eq1("F-22-01 ST_ERR: error==1", error, 1'b1);
        check_eq1("F-22-01 ST_ERR: auth_valid cleared", auth_valid, 1'b0);
        check_eq1("F-22-01 ST_ERR: auth_success cleared", auth_ok, 1'b0);
        check_eq1("F-22-01 ST_ERR: tag_valid cleared", tag_valid, 1'b0);
        @(posedge clk); #1;

        // Valid Dec -> Valid Enc (new Enc must clear prior Dec auth_valid/auth_ok)
        run_16b_crypto(1'b1, n0, t0, ct, rec_pt, n_d, t_d, ge, aok);
        check_eq1("F-22-01 Dec->Enc: Dec auth_valid==1", auth_valid, 1'b1);
        run_16b_crypto(1'b0, 128'h0, 128'h0, pt, ct, n0, t0, ge, aok);
        check_eq1("F-22-01 Dec->Enc: auth_valid cleared by Enc", auth_valid, 1'b0);
        check_eq1("F-22-01 Dec->Enc: auth_success cleared by Enc", auth_ok, 1'b0);

        // 2. F-22-02: Quarantine overflow (9 beats = 144B > 128B) -> ST_ERR + wipe + clean recovery
        @(negedge clk);
        c_is_dec = 1'b1; c_kid = 3'd0; c_rid = 2'd1; c_priv = 2'b01; c_hw_auth = 1'b1;
        c_ad_empty = 1'b1; c_msg_empty = 1'b0; c_rx_nonce = n0; c_rx_tag = t0;
        c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        begin : blk_ovf
            int b; b = 0; g = 0;
            while (!error && g < 500) begin
                @(posedge clk); #1;
                if (b < 9 && msg_in_ready && !msg_in_valid) begin
                    @(negedge clk);
                    msg_in_data = 128'h1111_2222_3333_4444_5555_6666_7777_8888 + b;
                    msg_in_bytes = 5'd16; msg_in_last = (b == 8); msg_in_valid = 1'b1;
                    b++;
                end else if (msg_in_valid) begin
                    @(negedge clk); msg_in_valid = 1'b0; msg_in_last = 1'b0;
                end
                g++;
            end
        end
        check_eq1("F-22-02 Overflow: error==1", error, 1'b1);
        check_eq1("F-22-02 Overflow: msg_out_valid==0", msg_out_valid, 1'b0);
        @(posedge clk); #1;
        // Clean recovery after overflow wipe
        run_16b_crypto(1'b1, n0, t0, ct, rec_pt, n_d, t_d, ge, aok);
        check_eq1("F-22-02 Recovery: valid Dec succeeds after wipe", (aok && rec_pt === pt), 1'b1);

        // 3. F-22-03: key_manager blocks key_load_req while pending_inval_q[0]==1
        @(negedge clk); km2_load_req = 1'b1;
        @(posedge clk); #1; @(negedge clk); km2_load_req = 1'b0;
        for (w = 0; w < 4; w = w + 1) begin
            while (!km2_load_ready) @(posedge clk);
            @(negedge clk); km2_data = 32'hAABB0000 + w; km2_load_valid = 1'b1;
            @(posedge clk); #1;
        end
        @(negedge clk); km2_load_valid = 1'b0;
        @(posedge clk); #1;
        check_eq1("F-22-03 Setup: u_km_chk slot 0 valid", km2_valid[0], 1'b1);

        @(negedge clk); km2_crypto_busy = 1'b1; km2_inval_req = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); km2_inval_req = 1'b0;
        // Now pending_inval_q[0]==1; attempt key_load_req on slot 0 -> ERR_IN_USE(2)
        @(negedge clk); km2_load_req = 1'b1;
        @(posedge clk); #1;
        check_eq1("F-22-03 Guard: load blocked during pending_inval", km2_err, 1'b1);
        check_eq1("F-22-03 Guard: ERR_IN_USE(2)", (km2_err_code == 3'd2), 1'b1);
        @(negedge clk); km2_load_req = 1'b0; km2_crypto_busy = 1'b0;
        repeat (2) @(posedge clk); #1;
        check_eq1("F-22-03 Cleanup: slot 0 invalidated after !busy", km2_valid[0], 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_secure_subsystem_hardening failed");
        $finish;
    end

endmodule
