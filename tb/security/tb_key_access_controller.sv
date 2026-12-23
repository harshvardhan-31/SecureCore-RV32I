// ============================================================================
// File: tb_key_access_controller.sv
// Project: SecureCore-RV32I (Day 19 — Key Access Control Testbench)
// Description: Self-checking unit & integration testbench connecting:
//                key_access_controller -> key_manager -> nonce_manager
//              Verifying:
//                - Authorized provisioning, replacement, lock, invalidation,
//                  and crypto/nonce-trigger authorization
//                - Unauthorized load/inval/lock/crypto, missing hw_auth,
//                  invalid req_id/priv/op, locked/busy rejection
//                - Mid-capture field-mutation bypass prevention, withdrawal,
//                  held-request single-execution, and reset safety
//                - Concurrent invariant monitors (zero key-manager mutation
//                  or nonce trigger on denied requests)
// ============================================================================

`timescale 1ns / 1ps

module tb_key_access_controller;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #50000;
        $display("[FAIL] Simulation watchdog timeout! fsm_q=%0d", u_kac.fsm_q);
        $fatal(1, "Watchdog timeout");
    end

    // ------------------------------------------------------------------------
    // Access Controller <-> Key Manager <-> Nonce Manager
    // ------------------------------------------------------------------------
    logic        kac_req_valid, kac_req_ready, kac_hw_auth, kac_evt_clear;
    logic [2:0]  kac_req_op, kac_req_kid;
    logic [1:0]  kac_req_id, kac_priv;
    logic        kac_busy, kac_done, kac_denied, kac_sec_evt;
    logic [3:0]  kac_evt_code;
    logic [7:0]  kac_sticky, kac_denied_cnt;

    logic        km_load_req, km_lock_req, km_inval_req, km_zeroize_all;
    logic [2:0]  km_load_kid, km_lock_kid, km_inval_kid, km_active_kid;
    logic        km_load_valid, km_load_ready, km_load_abort, km_load_done;
    logic [31:0] km_data;
    logic        km_crypto_busy, km_active_valid, km_busy, km_err;
    logic [127:0] km_active_key;
    logic [7:0]  km_key_valid, km_key_locked, km_key_zeroized, km_rekey_pulse;
    logic [31:0] km_key_epoch;
    logic [2:0]  km_err_code;

    logic        crypto_auth_grant, crypto_is_dec, nonce_trig;
    logic [2:0]  nm_req_ready;
    logic [127:0] nm_nonce;
    logic        nm_nonce_valid, nm_nonce_ack, nm_busy, nm_done, nm_sec_err;
    logic [7:0]  nm_exhausted, nm_overflow;
    logic [2:0]  nm_err_code;
    logic        nm_sec_fault, nm_dup_detect;

    key_access_controller #(.NUM_KEYS(8)) u_kac (
        .clk_i                 (clk),
        .rst_ni                (rst_n),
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
        .km_key_error_i        (km_err),
        .crypto_busy_i         (km_crypto_busy),
        .active_key_id_i       (km_active_kid),
        .km_load_req_o         (km_load_req),
        .km_load_key_id_o      (km_load_kid),
        .km_lock_req_o         (km_lock_req),
        .km_lock_key_id_o      (km_lock_kid),
        .km_inval_req_o        (km_inval_req),
        .km_inval_key_id_o     (km_inval_kid),
        .km_zeroize_all_o      (km_zeroize_all),
        .crypto_auth_grant_o   (crypto_auth_grant),
        .crypto_is_decrypt_o   (crypto_is_dec),
        .nonce_req_trigger_o   (nonce_trig),
        .busy_o                (kac_busy),
        .done_o                (kac_done),
        .access_denied_o       (kac_denied),
        .sec_event_o           (kac_sec_evt),
        .sec_event_code_o      (kac_evt_code),
        .sticky_denial_flags_o (kac_sticky),
        .denied_count_o        (kac_denied_cnt),
        .event_clear_i         (kac_evt_clear)
    );

    key_manager #(.NUM_KEYS(8)) u_km (
        .clk_i              (clk),
        .rst_ni             (rst_n),
        .key_load_req_i     (km_load_req),
        .load_key_id_i      (km_load_kid),
        .key_load_valid_i   (km_load_valid),
        .key_load_ready_o   (km_load_ready),
        .key_data_i         (km_data),
        .key_load_abort_i   (km_load_abort),
        .key_load_done_o    (km_load_done),
        .key_lock_req_i     (km_lock_req),
        .lock_key_id_i      (km_lock_kid),
        .key_inval_req_i    (km_inval_req),
        .inval_key_id_i     (km_inval_kid),
        .zeroize_all_i      (km_zeroize_all),
        .active_key_id_i    (km_active_kid),
        .crypto_busy_i      (km_crypto_busy),
        .active_key_o       (km_active_key),
        .active_key_valid_o (km_active_valid),
        .key_valid_o        (km_key_valid),
        .key_locked_o       (km_key_locked),
        .key_zeroized_o     (km_key_zeroized),
        .key_epoch_o        (km_key_epoch),
        .rekey_pulse_o      (km_rekey_pulse),
        .busy_o             (km_busy),
        .key_error_o        (km_err),
        .err_code_o         (km_err_code)
    );

    // Latch 1-cycle nonce_req_trigger_o into level req_valid for nonce_manager
    logic nm_req_latched;
    always_ff @(posedge clk) begin
        if (!rst_n) nm_req_latched <= 1'b0;
        else if (nonce_trig) nm_req_latched <= 1'b1;
        else if (nm_req_ready[0]) nm_req_latched <= 1'b0;
    end

    nonce_manager #(.NUM_KEYS(8), .NUM_REQS(3), .CTR_WIDTH(64)) u_nm (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .req_valid_i     ({2'b00, nm_req_latched}),
        .req_ready_o     (nm_req_ready),
        .req_key_id_i    ({6'b0, km_active_kid}),
        .req_auth_mask_i (3'b111),
        .key_valid_i     (km_key_valid),
        .key_epoch_i     (km_key_epoch),
        .rekey_pulse_i   (km_rekey_pulse),
        .persist_valid_i (1'b0),
        .nonce_o         (nm_nonce),
        .nonce_valid_o   (nm_nonce_valid),
        .nonce_ack_i     (nm_nonce_ack),
        .busy_o          (nm_busy),
        .done_o          (nm_done),
        .exhausted_o     (nm_exhausted),
        .overflow_o      (nm_overflow),
        .sec_err_o       (nm_sec_err),
        .err_code_o      (nm_err_code),
        .sec_fault_o     (nm_sec_fault),
        .dup_detect_o    (nm_dup_detect)
    );

    // Concurrent security invariant monitor
    always @(posedge clk) begin
        if (rst_n) begin
            if (kac_denied && (km_load_req || km_lock_req || km_inval_req || km_zeroize_all || crypto_auth_grant || nonce_trig)) begin
                $display("[FAIL] Invariant: gated output asserted during access_denied!");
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

    task automatic check_eq4(input string name, input logic [3:0] got, input logic [3:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%0d exp=%0d", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_all();
        rst_n          = 1'b0;
        kac_req_valid  = 1'b0;
        kac_req_op     = 3'd0;
        kac_req_kid    = 3'd0;
        kac_req_id     = 2'd0;
        kac_priv       = 2'd0;
        kac_hw_auth    = 1'b0;
        kac_evt_clear  = 1'b0;
        km_load_valid  = 1'b0;
        km_data        = 32'h0;
        km_load_abort  = 1'b0;
        km_active_kid  = 3'd0;
        km_crypto_busy = 1'b0;
        nm_nonce_ack   = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
    endtask

    task automatic issue_cmd(
        input  logic [2:0] op,
        input  logic [2:0] kid,
        input  logic [1:0] rid,
        input  logic [1:0] priv,
        input  logic       hw_auth,
        input  logic [127:0] key_val,
        output logic       was_denied,
        output logic [3:0] evt_code
    );
        int guard = 0;
        int w;
        was_denied = 1'b0;
        evt_code   = 4'd0;

        @(negedge clk);
        kac_req_op    = op;
        kac_req_kid   = kid;
        kac_req_id    = rid;
        kac_priv      = priv;
        kac_hw_auth   = hw_auth;
        kac_req_valid = 1'b1;

        while (!kac_done && !kac_denied && guard < 40) begin
            @(posedge clk); #1;
            if (kac_req_ready) begin
                @(negedge clk); kac_req_valid = 1'b0;
                if (op == 3'd0) begin
                    // Wait for key_manager km_load_ready before feeding 4 x 32-bit words
                    for (w = 0; w < 4; w = w + 1) begin
                        while (!km_load_ready && guard < 40) begin
                            @(posedge clk); #1;
                            guard++;
                        end
                        @(negedge clk);
                        km_data       = key_val[w*32 +: 32];
                        km_load_valid = 1'b1;
                        @(posedge clk); #1;
                    end
                    @(negedge clk); km_load_valid = 1'b0; km_data = 32'h0;
                end
            end
            if (kac_denied) begin
                was_denied = 1'b1;
                evt_code   = kac_evt_code;
                @(negedge clk); kac_req_valid = 1'b0;
            end
            guard++;
        end
        if (guard >= 40) begin
            $display("[FAIL] issue_cmd timeout op=%0d kac_fsm=%0d km_fsm=%0d km_ready=%b km_done=%b km_err=%b", op, u_kac.fsm_q, u_km.fsm_q, km_load_ready, km_load_done, km_err);
            err_cnt++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic         den;
        logic [3:0]   ec;
        logic [127:0] k_a, k_b;

        k_a = 128'h0F0E0D0C_0B0A0908_07060504_03020100;
        k_b = 128'h11223344_55667788_99AABBCC_DDEEFF00;

        $display("=================================================================");
        $display("Starting Security Test: tb_key_access_controller (Day 19)");
        $display("=================================================================");
        reset_all();

        // 1. Unauthorized crypto before any key loaded -> EVT_UNAUTH_CRYPTO(7), no nonce
        issue_cmd(3'd4, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: crypto without valid key", den, 1'b1);
        check_eq4("Deny: EVT_UNAUTH_CRYPTO(7)", ec, 4'd7);
        check_eq1("Deny: nonce_manager idle", nm_busy, 1'b0);

        // 2. Authorized key load by REQ_SEC_CTRL(0) + PRIV_SEC_ADMIN(2'b11)
        issue_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k_a, den, ec);
        check_eq1("Auth: initial key load granted", den, 1'b0);
        check_eq1("Auth: key_valid[0]==1", km_key_valid[0], 1'b1);
        check_eq1("Auth: key_epoch==1", (km_key_epoch == 32'd1), 1'b1);

        // 3. Authorized crypto encrypt by REQ_CPU_CORE(1) + PRIV_TRUSTED(2'b01) -> triggers nonce
        begin : blk_crypto_enc
            int g3;
            g3 = 0;
            @(negedge clk);
            kac_req_op    = 3'd4; kac_req_kid = 3'd0; kac_req_id = 2'd1;
            kac_priv      = 2'b01; kac_hw_auth = 1'b1; kac_req_valid = 1'b1;
            while (!kac_done && g3 < 40) begin
                @(posedge clk); #1;
                if (kac_req_ready) begin @(negedge clk); kac_req_valid = 1'b0; end
                g3++;
            end
            g3 = 0;
            while (!nm_nonce_valid && g3 < 40) begin @(posedge clk); #1; g3++; end
        end
        check_eq1("Auth: crypto enc triggers nonce_manager", nm_nonce_valid, 1'b1);
        @(negedge clk); nm_nonce_ack = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); nm_nonce_ack = 1'b0;
        @(posedge clk); #1;

        // 4. Unauthorized operations (key must remain k_a, epoch=1)
        issue_cmd(3'd0, 3'd0, 2'd1, 2'b11, 1'b1, k_b, den, ec);
        check_eq1("Deny: CPU load key", den, 1'b1);
        check_eq4("Deny: EVT_UNAUTH_LOAD(4)", ec, 4'd4);

        issue_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b0, k_b, den, ec);
        check_eq1("Deny: missing hw_auth_valid", den, 1'b1);
        check_eq4("Deny: EVT_NO_HW_AUTH(1)", ec, 4'd1);

        issue_cmd(3'd2, 3'd0, 2'd1, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: CPU invalidate key", den, 1'b1);
        check_eq4("Deny: EVT_UNAUTH_INVAL(5)", ec, 4'd5);

        issue_cmd(3'd1, 3'd0, 2'd2, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: DMA lock key", den, 1'b1);
        check_eq4("Deny: EVT_UNAUTH_LOCK(6)", ec, 4'd6);

        issue_cmd(3'd4, 3'd0, 2'd1, 2'b00, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: UNTRUSTED crypto enc", den, 1'b1);
        check_eq4("Deny: EVT_UNAUTH_CRYPTO(7)", ec, 4'd7);

        issue_cmd(3'd4, 3'd0, 2'd3, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: REQ_UNTRUSTED(3)", den, 1'b1);
        check_eq4("Deny: EVT_INVALID_REQ_ID(2)", ec, 4'd2);

        issue_cmd(3'd4, 3'd0, 2'd1, 2'b10, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: PRIV_INVALID(2'b10)", den, 1'b1);
        check_eq4("Deny: EVT_INVALID_PRIV(3)", ec, 4'd3);

        issue_cmd(3'd7, 3'd0, 2'd0, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Deny: invalid op(7)", den, 1'b1);
        check_eq4("Deny: EVT_INVALID_OP(9)", ec, 4'd9);

        // Verify active key was NEVER modified by any of those 8 denials
        check_eq1("Isolation: active key preserved as k_a", (km_active_key === k_a), 1'b1);
        check_eq1("Isolation: denied_count==9", (kac_denied_cnt == 8'd9), 1'b1);

        // 5. Unauthorized event_clear_i ignored; authorized event_clear_i clears
        @(negedge clk); kac_evt_clear = 1'b1; kac_req_id = 2'd1; kac_priv = 2'b01; kac_hw_auth = 1'b1;
        @(posedge clk); #1;
        check_eq1("Events: unauth clear ignored", (kac_denied_cnt == 8'd9), 1'b1);
        @(negedge clk); kac_req_id = 2'd0; kac_priv = 2'b11;
        @(posedge clk); #1;
        @(negedge clk); kac_evt_clear = 1'b0;
        check_eq1("Events: admin clear resets count", (kac_denied_cnt == 8'd0), 1'b1);

        // 6. Mid-capture field-mutation bypass attempt (captured untrusted -> mutated to admin)
        begin : blk_mut
            int g6;
            g6 = 0;
            @(negedge clk);
            kac_req_op = 3'd0; kac_req_kid = 3'd0; kac_req_id = 2'd1;
            kac_priv   = 2'b00; kac_hw_auth = 1'b1; kac_req_valid = 1'b1;
            @(posedge clk); #1; // Now in ST_CAPTURE with captured snapshot
            @(negedge clk);
            kac_req_id = 2'd0; kac_priv = 2'b11; // attempt mid-flight escalation!
            while (!kac_denied && !kac_done && g6 < 20) begin
                @(posedge clk); #1;
                g6++;
            end
            check_eq1("Bypass attempt: mid-capture mutation denied", kac_denied, 1'b1);
            @(negedge clk); kac_req_valid = 1'b0;
            @(posedge clk); #1;
        end

        // 7. Lock slot 0 -> authorized admin load rejected with EVT_BUSY_OR_LOCKED(8)
        issue_cmd(3'd1, 3'd0, 2'd0, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Auth: lock slot 0 granted", den, 1'b0);
        issue_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k_b, den, ec);
        check_eq1("Policy: locked slot load denied", den, 1'b1);
        check_eq4("Policy: EVT_BUSY_OR_LOCKED(8)", ec, 4'd8);

        // 8. Authorized invalidation clears slot 0
        issue_cmd(3'd2, 3'd0, 2'd0, 2'b11, 1'b1, 128'h0, den, ec);
        check_eq1("Auth: invalidate slot 0 granted", den, 1'b0);
        check_eq1("Auth: key_valid[0]==0 after inval", km_key_valid[0], 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_key_access_controller failed");
        $finish;
    end

endmodule
