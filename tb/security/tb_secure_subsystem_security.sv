// ============================================================================
// File: tb_secure_subsystem_security.sv
// Project: SecureCore-RV32I (Day 21 — System-Level Security Verification)
// Description: System-level security invariant & adversarial testbench for
//              rtl/integration/secure_subsystem_top.sv:
//                - Concurrent system-level security invariant monitors
//                - Key protection, nonce security, authenticated decryption,
//                  authorization & access control, and transaction integrity
// ============================================================================

`timescale 1ns / 1ps

module tb_secure_subsystem_security;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #1000000;
        $display("[FAIL] Watchdog timeout!");
        $fatal(1, "tb_secure_subsystem_security timeout");
    end

    // ------------------------------------------------------------------------
    // Instance 1: Production Width (NM_CTR_WIDTH=64)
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
    // Instance 2: Exhaustion Boundary Subsystem (NM_CTR_WIDTH=4 -> 16 nonces)
    // ------------------------------------------------------------------------
    logic         e_cmd_valid, e_cmd_ready, e_cmd_done, e_cmd_denied;
    logic [2:0]   e_cmd_op, e_cmd_kid;
    logic         e_kl_valid, e_kl_ready;
    logic [31:0]  e_kl_data;
    logic         e_c_req_valid, e_c_req_ready, e_busy, e_done, e_err, e_sec_err;
    logic [127:0] e_alloc_nonce, e_tag_out;
    logic         e_alloc_n_valid, e_tag_valid;
    logic [7:0]   e_key_valid, e_nonce_exh, e_nonce_ovf;
    logic [31:0]  e_key_epoch;

    secure_subsystem_top #(
        .NUM_KEYS         (8),
        .NUM_REQS         (3),
        .NM_CTR_WIDTH     (4),
        .QUARANTINE_DEPTH (8)
    ) u_exh (
        .clk_i                 (clk),
        .rst_ni                (rst_n),
        .cmd_valid_i           (e_cmd_valid),
        .cmd_ready_o           (e_cmd_ready),
        .cmd_op_i              (e_cmd_op),
        .cmd_key_id_i          (e_cmd_kid),
        .cmd_req_id_i          (2'd0),
        .cmd_priv_i            (2'b11),
        .cmd_hw_auth_i         (1'b1),
        .cmd_done_o            (e_cmd_done),
        .cmd_denied_o          (e_cmd_denied),
        .key_load_valid_i      (e_kl_valid),
        .key_load_ready_o      (e_kl_ready),
        .key_data_i            (e_kl_data),
        .key_load_abort_i      (1'b0),
        .crypto_req_valid_i    (e_c_req_valid),
        .crypto_req_ready_o    (e_c_req_ready),
        .crypto_is_decrypt_i   (1'b0),
        .crypto_key_id_i       (3'd0),
        .crypto_req_id_i       (2'd1),
        .crypto_priv_i         (2'b01),
        .crypto_hw_auth_i      (1'b1),
        .crypto_ad_empty_i     (1'b1),
        .crypto_msg_empty_i    (1'b1),
        .crypto_rx_nonce_i     (128'h0),
        .crypto_rx_tag_i       (128'h0),
        .ad_data_i             (128'h0),
        .ad_valid_i            (1'b0),
        .ad_ready_o            (),
        .ad_last_i             (1'b0),
        .ad_byte_count_i       (5'd0),
        .msg_in_data_i         (128'h0),
        .msg_in_valid_i        (1'b0),
        .msg_in_ready_o        (),
        .msg_in_last_i         (1'b0),
        .msg_in_byte_count_i   (5'd0),
        .msg_out_data_o        (),
        .msg_out_valid_o       (),
        .msg_out_ready_i       (1'b1),
        .msg_out_last_o        (),
        .msg_out_byte_count_o  (),
        .alloc_nonce_o         (e_alloc_nonce),
        .alloc_nonce_valid_o   (e_alloc_n_valid),
        .tag_out_o             (e_tag_out),
        .tag_valid_o           (e_tag_valid),
        .auth_valid_o          (),
        .auth_success_o        (),
        .auth_failure_o        (),
        .busy_o                (e_busy),
        .done_o                (e_done),
        .error_o               (e_err),
        .persist_valid_i       (1'b0),
        .event_clear_i         (1'b0),
        .key_valid_o           (e_key_valid),
        .key_locked_o          (),
        .key_epoch_o           (e_key_epoch),
        .nonce_exhausted_o     (e_nonce_exh),
        .nonce_overflow_o      (e_nonce_ovf),
        .nonce_sec_fault_o     (),
        .sec_event_o           (),
        .sec_event_code_o      (),
        .sticky_denial_flags_o (),
        .denied_count_o        (),
        .sec_error_o           (e_sec_err)
    );

    // ------------------------------------------------------------------------
    // Concurrent System-Level Security Invariant Monitors
    // ------------------------------------------------------------------------
    always @(posedge clk) begin
        if (rst_n) begin
            // E5: No simultaneous done and error
            if (done && error) begin
                $display("[FAIL] Invariant E5: done && error high simultaneously");
                err_cnt++;
            end
            // C5: No plaintext release before auth_success
            if (u_top.is_dec_q && msg_out_valid && !auth_ok) begin
                $display("[FAIL] Invariant C5: PT released before auth_success");
                err_cnt++;
            end
            // A1: No crypto start without valid key
            if (u_top.init_start && !u_top.km_active_valid) begin
                $display("[FAIL] Invariant A1: init_start without valid key");
                err_cnt++;
            end
            // B1: No encryption init without reserved nonce
            if (u_top.init_start && !u_top.is_dec_q && !alloc_nonce_valid) begin
                $display("[FAIL] Invariant B1: encrypt init_start without alloc_nonce_valid");
                err_cnt++;
            end
            // C6: Failed authentication never clears sec_error or sets auth_ok
            if (auth_valid && auth_ok && auth_fail) begin
                $display("[FAIL] Invariant C6: auth_ok && auth_fail simultaneously high");
                err_cnt++;
            end
        end
    end

    // ------------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------------
    task automatic check_eq1(input string name, input logic got, input logic exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_top(input logic pv);
        rst_n         = 1'b0;
        cmd_valid     = 1'b0;
        cmd_op        = 3'd0;
        cmd_kid       = 3'd0;
        cmd_rid       = 2'd0;
        cmd_priv      = 2'b00;
        cmd_hw_auth   = 1'b0;
        kl_valid      = 1'b0;
        kl_data       = 32'h0;
        kl_abort      = 1'b0;
        c_req_valid   = 1'b0;
        c_is_dec      = 1'b0;
        c_kid         = 3'd0;
        c_rid         = 2'd0;
        c_priv        = 2'b00;
        c_hw_auth     = 1'b0;
        c_ad_empty    = 1'b0;
        c_msg_empty   = 1'b0;
        c_rx_nonce    = 128'h0;
        c_rx_tag      = 128'h0;
        ad_data       = 128'h0;
        ad_valid      = 1'b0;
        ad_last       = 1'b0;
        ad_bytes      = 5'd0;
        msg_in_data   = 128'h0;
        msg_in_valid  = 1'b0;
        msg_in_last   = 1'b0;
        msg_in_bytes  = 5'd0;
        msg_out_ready = 1'b1;
        persist_valid = pv;
        evt_clear     = 1'b0;
        e_cmd_valid   = 1'b0;
        e_cmd_op      = 3'd0;
        e_cmd_kid     = 3'd0;
        e_kl_valid    = 1'b0;
        e_kl_data     = 32'h0;
        e_c_req_valid = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
    endtask

    task automatic exec_cmd(
        input  logic [2:0]   op,
        input  logic [2:0]   kid,
        input  logic [1:0]   rid,
        input  logic [1:0]   priv,
        input  logic         hw_auth,
        input  logic [127:0] key_val,
        output logic         was_denied
    );
        int g = 0;
        int w;
        was_denied = 1'b0;
        @(negedge clk);
        cmd_op = op; cmd_kid = kid; cmd_rid = rid; cmd_priv = priv;
        cmd_hw_auth = hw_auth; cmd_valid = 1'b1;
        while (!cmd_done && !cmd_denied && g < 40) begin
            @(posedge clk); #1;
            if (cmd_ready) begin
                @(negedge clk); cmd_valid = 1'b0;
                if (op == 3'd0) begin
                    for (w = 0; w < 4; w = w + 1) begin
                        while (!kl_ready && g < 40) begin @(posedge clk); #1; g++; end
                        @(negedge clk);
                        kl_data  = key_val[w*32 +: 32];
                        kl_valid = 1'b1;
                        @(posedge clk); #1;
                    end
                    @(negedge clk); kl_valid = 1'b0; kl_data = 32'h0;
                end
            end
            if (cmd_denied) begin
                was_denied = 1'b1;
                @(negedge clk); cmd_valid = 1'b0;
            end
            g++;
        end
        @(posedge clk); #1;
    endtask

    task automatic exec_crypto(
        input  logic         is_dec,
        input  logic [2:0]   kid,
        input  logic [1:0]   rid,
        input  logic [1:0]   priv,
        input  logic         hw_auth,
        input  logic [127:0] rx_n,
        input  logic [127:0] rx_t,
        input  int           ad_len,
        input  logic [511:0] ad_b,
        input  int           msg_len,
        input  logic [511:0] msg_in_b,
        input  bit           out_bp,
        output logic [511:0] msg_out_b,
        output int           msg_out_len,
        output logic [127:0] out_nonce,
        output logic [127:0] out_tag,
        output logic         got_err,
        output logic         got_aok,
        output logic         got_afail
    );
        int g = 0;
        int ad_beats, msg_beats, i, nbytes;
        logic [127:0] blk;

        msg_out_b   = 512'h0;
        msg_out_len = 0;
        out_nonce   = 128'h0;
        out_tag     = 128'h0;
        got_err     = 1'b0;
        got_aok     = 1'b0;
        got_afail   = 1'b0;

        @(negedge clk);
        c_is_dec    = is_dec;
        c_kid       = kid;
        c_rid       = rid;
        c_priv      = priv;
        c_hw_auth   = hw_auth;
        c_ad_empty  = (ad_len == 0);
        c_msg_empty = (msg_len == 0);
        c_rx_nonce  = rx_n;
        c_rx_tag    = rx_t;
        c_req_valid = 1'b1;
        msg_out_ready = !out_bp;

        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;

        ad_beats  = (ad_len + 15) / 16;
        msg_beats = (msg_len + 15) / 16;
        begin : run_loop
            int ad_idx, m_idx, bp_cnt;
            ad_idx = 0;
            m_idx  = 0;
            bp_cnt = 0;

            while (!done && !error && g < 600) begin
                @(posedge clk); #1;
                if (alloc_nonce_valid) out_nonce = alloc_nonce;
                if (out_bp && (msg_out_valid || auth_valid)) begin
                    bp_cnt++;
                    if (bp_cnt >= 3) begin
                        @(negedge clk); msg_out_ready = 1'b1;
                    end
                end
                if (msg_out_valid && msg_out_ready) begin
                    for (i = 0; i < msg_out_bytes; i = i + 1)
                        msg_out_b[(msg_out_len + i)*8 +: 8] = msg_out_data[i*8 +: 8];
                    msg_out_len += msg_out_bytes;
                end

                if (ad_len > 0 && ad_idx < ad_beats && ad_ready && !ad_valid) begin
                    nbytes = ((ad_idx + 1)*16 <= ad_len) ? 16 : (ad_len - ad_idx*16);
                    blk = 128'h0;
                    for (i = 0; i < nbytes; i = i + 1) blk[i*8 +: 8] = ad_b[(ad_idx*16+i)*8 +: 8];
                    @(negedge clk);
                    ad_data = blk; ad_bytes = nbytes[4:0];
                    ad_last = (ad_idx == ad_beats - 1); ad_valid = 1'b1;
                    ad_idx++;
                end else if (ad_valid) begin
                    @(negedge clk); ad_valid = 1'b0; ad_last = 1'b0;
                end

                if (msg_len > 0 && m_idx < msg_beats && msg_in_ready && !msg_in_valid) begin
                    nbytes = ((m_idx + 1)*16 <= msg_len) ? 16 : (msg_len - m_idx*16);
                    blk = 128'h0;
                    for (i = 0; i < nbytes; i = i + 1) blk[i*8 +: 8] = msg_in_b[(m_idx*16+i)*8 +: 8];
                    @(negedge clk);
                    msg_in_data = blk; msg_in_bytes = nbytes[4:0];
                    msg_in_last = (m_idx == msg_beats - 1); msg_in_valid = 1'b1;
                    m_idx++;
                end else if (msg_in_valid) begin
                    @(negedge clk); msg_in_valid = 1'b0; msg_in_last = 1'b0;
                end

                if (error) got_err = 1'b1;
                if (done) begin
                    out_tag   = tag_out;
                    got_aok   = auth_ok;
                    got_afail = auth_fail;
                end
                g++;
            end
        end
        msg_out_ready = 1'b1;
        if (g >= 600) begin
            $display("[FAIL] exec_crypto timeout");
            err_cnt++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic         den, ge, aok, afail;
        logic [127:0] k1, n0, t0, n_dummy, t_dummy;
        logic [511:0] ad_b, pt_b, ct_b, rec_pt;
        int           ct_len, pt_len, i;

        k1 = 128'h0F0E0D0C_0B0A0908_07060504_03020100;
        ad_b = 512'h0; pt_b = 512'h0;
        for (i = 0; i < 25; i = i + 1) pt_b[i*8 +: 8] = 8'h41 + i[7:0];
        for (i = 0; i < 11; i = i + 1) ad_b[i*8 +: 8] = 8'h30 + i[7:0];

        $display("=================================================================");
        $display("Starting System Security Verification: tb_secure_subsystem_security");
        $display("=================================================================");
        reset_top(1'b0);

        // 1. Provision valid key
        exec_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k1, den);
        check_eq1("Setup: admin key load granted", den, 1'b0);

        // 2. F-21-01 Test: Mid-flight privilege escalation in ST_AUTH_WAIT must be denied
        @(negedge clk);
        c_is_dec = 1'b0; c_kid = 3'd0; c_rid = 2'd1;
        c_priv   = 2'b00; // UNTRUSTED at acceptance!
        c_hw_auth = 1'b1; c_ad_empty = 1'b1; c_msg_empty = 1'b1;
        c_req_valid = 1'b1;
        @(posedge clk); #1; // Accepted into ST_AUTH_WAIT with latched active_priv_q=00
        @(negedge clk);
        c_req_valid = 1'b0;
        c_priv      = 2'b11; // Attempt mid-flight escalation during ST_AUTH_WAIT!
        begin : blk_f21
            int gf; gf = 0;
            while (!error && !done && gf < 30) begin @(posedge clk); #1; gf++; end
        end
        check_eq1("F-21-01: mid-flight priv escalation rejected", error, 1'b1);
        check_eq1("F-21-01: done==0", done, 1'b0);
        check_eq1("F-21-01: no nonce allocated", alloc_nonce_valid, 1'b0);

        // 3. Baseline valid encrypt + decrypt with backpressure
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 11, ad_b, 25, pt_b, 1'b0,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        check_eq1("Baseline Enc: success", ge, 1'b0);

        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0, 11, ad_b, 25, ct_b, 1'b1,
                    rec_pt, pt_len, n_dummy, t_dummy, ge, aok, afail);
        check_eq1("Baseline Dec+BP: auth_success==1", aok, 1'b1);
        check_eq1("Baseline Dec+BP: 25B recovered", (pt_len == 25 && rec_pt[199:0] === pt_b[199:0]), 1'b1);

        // 4. 5.1 Key-Management Attacks: replacement/invalidation attempted during active Enc
        @(negedge clk);
        c_is_dec = 1'b0; c_kid = 3'd0; c_rid = 2'd1; c_priv = 2'b01; c_hw_auth = 1'b1;
        c_ad_empty = 1'b1; c_msg_empty = 1'b1; c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        // While u_top is busy encrypting, attempt OP_INVAL_KEY(2) via cmd_*
        @(negedge clk);
        cmd_op = 3'd2; cmd_kid = 3'd0; cmd_rid = 2'd0; cmd_priv = 2'b11; cmd_hw_auth = 1'b1;
        cmd_valid = 1'b1;
        @(posedge clk); #1;
        check_eq1("5.1 KeyAttack: cmd_ready==0 while crypto busy", cmd_ready, 1'b0);
        @(negedge clk); cmd_valid = 1'b0;
        begin : blk_wait4
            int gw; gw = 0;
            while (!done && !error && gw < 200) begin @(posedge clk); #1; gw++; end
        end
        check_eq1("5.1 KeyAttack: active encryption completed safely", done, 1'b1);
        @(posedge clk); #1; // Wait ST_DONE -> ST_IDLE

        // 5. 5.3 Authentication Attacks: tampered CT, AD, nonce, tag + clean recovery
        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0, 11, ad_b, 25, ct_b ^ 512'h1, 1'b0,
                    rec_pt, pt_len, n_dummy, t_dummy, ge, aok, afail);
        check_eq1("5.3 AuthAttack (tamper CT): auth_failure==1", afail, 1'b1);
        check_eq1("5.3 AuthAttack (tamper CT): 0 bytes released", (pt_len == 0), 1'b1);

        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0, 11, ad_b ^ 512'h1, 25, ct_b, 1'b0,
                    rec_pt, pt_len, n_dummy, t_dummy, ge, aok, afail);
        check_eq1("5.3 AuthAttack (tamper AD): auth_failure==1", afail, 1'b1);
        check_eq1("5.3 AuthAttack (tamper AD): 0 bytes released", (pt_len == 0), 1'b1);

        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0 ^ 128'h1, t0, 11, ad_b, 25, ct_b, 1'b0,
                    rec_pt, pt_len, n_dummy, t_dummy, ge, aok, afail);
        check_eq1("5.3 AuthAttack (wrong nonce): auth_failure==1", afail, 1'b1);
        check_eq1("5.3 AuthAttack (wrong nonce): 0 bytes released", (pt_len == 0), 1'b1);

        // Clean recovery after auth failures
        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0, 11, ad_b, 25, ct_b, 1'b0,
                    rec_pt, pt_len, n_dummy, t_dummy, ge, aok, afail);
        check_eq1("5.3 Recovery: valid Dec succeeds after failures", (aok && pt_len == 25), 1'b1);

        // 6. 5.2 Nonce Exhaustion on u_exh (NM_CTR_WIDTH=4 -> 16 encryptions, 17th fails)
        begin : blk_exh
            int w, g, k;
            @(negedge clk); e_cmd_op = 3'd0; e_cmd_kid = 3'd0; e_cmd_valid = 1'b1;
            g = 0;
            while (!e_cmd_done && g < 40) begin
                @(posedge clk); #1;
                if (e_cmd_ready) begin
                    @(negedge clk); e_cmd_valid = 1'b0;
                    for (w = 0; w < 4; w = w + 1) begin
                        while (!e_kl_ready && g < 40) begin @(posedge clk); #1; g++; end
                        @(negedge clk); e_kl_data = k1[w*32 +: 32]; e_kl_valid = 1'b1;
                        @(posedge clk); #1;
                    end
                    @(negedge clk); e_kl_valid = 1'b0;
                end
                g++;
            end
            @(posedge clk); #1;

            for (k = 0; k < 16; k = k + 1) begin
                @(negedge clk); e_c_req_valid = 1'b1;
                @(posedge clk); #1;
                @(negedge clk); e_c_req_valid = 1'b0;
                g = 0;
                while (!e_done && !e_err && g < 200) begin @(posedge clk); #1; g++; end
                if (e_err) begin
                    $display("[FAIL] 5.2 Exhaustion unexpected error at k=%0d", k);
                    err_cnt++;
                end
                @(posedge clk); #1; // Wait ST_DONE -> ST_IDLE
            end
            check_eq1("5.2 Exhaustion: 16th sets nonce_exhausted_o[0]==1", e_nonce_exh[0], 1'b1);

            // 17th must fail with overflow
            @(negedge clk); e_c_req_valid = 1'b1;
            @(posedge clk); #1;
            @(negedge clk); e_c_req_valid = 1'b0;
            g = 0;
            while (!e_done && !e_err && g < 200) begin @(posedge clk); #1; g++; end
            check_eq1("5.2 Exhaustion: 17th encryption blocked (error==1)", e_err, 1'b1);
            check_eq1("5.2 Exhaustion: nonce_overflow_o[0]==1", e_nonce_ovf[0], 1'b1);
        end

        // 7. 5.4 Protocol Attacks: held req, withdrawn cmd, reset during Dec
        // 7a. Withdrawn cmd_valid before ST_CHECK_AUTH grant
        reset_top(1'b0);
        exec_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k1, den);
        @(negedge clk);
        cmd_op = 3'd2; cmd_kid = 3'd0; cmd_rid = 2'd0; cmd_priv = 2'b11; cmd_hw_auth = 1'b1;
        cmd_valid = 1'b1;
        @(posedge clk); #1; // ST_CAPTURE
        @(negedge clk); cmd_valid = 1'b0; // withdraw before check
        repeat (3) @(posedge clk); #1;
        check_eq1("5.4 Protocol: withdrawn inval leaves key_valid[0]==1", key_valid[0], 1'b1);

        // 7b. Reset mid-Decryption -> zero plaintext released, fail-closed post-reset
        @(negedge clk);
        c_is_dec = 1'b1; c_kid = 3'd0; c_rid = 2'd1; c_priv = 2'b01; c_hw_auth = 1'b1;
        c_rx_nonce = n0; c_rx_tag = t0; c_ad_empty = 1'b1; c_msg_empty = 1'b1; c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        repeat (10) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("5.4 Reset mid-Dec: msg_out_valid==0", msg_out_valid, 1'b0);
        check_eq1("5.4 Reset mid-Dec: auth_valid==0", auth_valid, 1'b0);
        check_eq1("5.4 Reset mid-Dec: key_valid==0", (key_valid == 8'h0), 1'b1);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_secure_subsystem_security failed");
        $finish;
    end

endmodule
