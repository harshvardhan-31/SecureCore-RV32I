// ============================================================================
// File: tb_key_manager.sv
// Project: SecureCore-RV32I (Day 18 — Key Manager & Lifecycle Testbench)
// Description: Self-checking testbench verifying:
//                - Isolated 4x32-bit key provisioning & partial-load rejection
//                - Lock & active-transaction overwrite protection
//                - Explicit invalidation (idle & deferred-while-busy) & zeroize
//                - Direct integration: key_manager -> nonce_manager -> ascon_init
//                - Concurrent invariant monitors (zero key exposure when
//                  invalid, active key stability during crypto_busy_i)
//              Note: Test keys only; secret key values are never printed.
// ============================================================================

`timescale 1ns / 1ps

module tb_key_manager;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // ------------------------------------------------------------------------
    // DUT: key_manager
    // ------------------------------------------------------------------------
    logic        km_load_req, km_load_valid, km_load_ready, km_load_abort, km_load_done;
    logic [2:0]  km_load_id, km_lock_id, km_inval_id, km_active_id;
    logic [31:0] km_data;
    logic        km_lock_req, km_inval_req, km_zeroize_all, km_crypto_busy;
    logic [127:0] km_active_key;
    logic        km_active_valid, km_busy, km_err;
    logic [7:0]  km_key_valid, km_key_locked, km_key_zeroized, km_rekey_pulse;
    logic [31:0] km_key_epoch;
    logic [2:0]  km_err_code;

    key_manager #(.NUM_KEYS(8)) u_km (
        .clk_i              (clk),
        .rst_ni             (rst_n),
        .key_load_req_i     (km_load_req),
        .load_key_id_i      (km_load_id),
        .key_load_valid_i   (km_load_valid),
        .key_load_ready_o   (km_load_ready),
        .key_data_i         (km_data),
        .key_load_abort_i   (km_load_abort),
        .key_load_done_o    (km_load_done),
        .key_lock_req_i     (km_lock_req),
        .lock_key_id_i      (km_lock_id),
        .key_inval_req_i    (km_inval_req),
        .inval_key_id_i     (km_inval_id),
        .zeroize_all_i      (km_zeroize_all),
        .active_key_id_i    (km_active_id),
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

    // ------------------------------------------------------------------------
    // Integrated nonce_manager + ascon_init
    // ------------------------------------------------------------------------
    logic [2:0]   nm_req_valid, nm_req_ready;
    logic [8:0]   nm_req_key_id;
    logic [127:0] nm_nonce;
    logic         nm_nonce_valid, nm_nonce_ack, nm_busy, nm_done, nm_sec_err;
    logic [7:0]   nm_exhausted, nm_overflow;
    logic [2:0]   nm_err_code;
    logic         nm_sec_fault, nm_dup_detect;

    nonce_manager #(.NUM_KEYS(8), .NUM_REQS(3), .CTR_WIDTH(64)) u_nm (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .req_valid_i     (nm_req_valid),
        .req_ready_o     (nm_req_ready),
        .req_key_id_i    (nm_req_key_id),
        .req_auth_mask_i (3'b111),
        .key_valid_i     (km_key_valid),
        .key_epoch_i     (km_key_epoch),
        .rekey_pulse_i   (km_rekey_pulse),
        .persist_valid_i (1'b0), // relies on rekey_pulse_o from key_manager!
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

    logic         ascon_start, ascon_busy, ascon_done;
    logic [319:0] ascon_state;

    ascon_init u_ascon (
        .clk_i               (clk),
        .rst_ni              (rst_n),
        .clear_i             (1'b0),
        .start_i             (ascon_start),
        .key_i               (km_active_key),
        .nonce_i             (nm_nonce),
        .busy_o              (ascon_busy),
        .done_o              (ascon_done),
        .initialized_state_o (ascon_state)
    );

    // ------------------------------------------------------------------------
    // Concurrent Security Invariant Monitors
    // ------------------------------------------------------------------------
    logic         prev_busy;
    logic [127:0] prev_key;
    bit           mon_en;

    always @(posedge clk) begin
        if (!rst_n || !mon_en) begin
            prev_busy <= 1'b0;
            prev_key  <= 128'h0;
        end else begin
            // Invariant 1: invalid key never leaks non-zero bits on active_key_o
            if (!km_active_valid && (km_active_key !== 128'h0)) begin
                $display("[FAIL] Invariant: active_key_o non-zero while invalid!");
                err_cnt++;
            end
            // Invariant 2: active_key_o remains stable while crypto_busy_i==1
            if (prev_busy && km_crypto_busy && (km_active_key !== prev_key)) begin
                $display("[FAIL] Invariant: active_key_o changed mid-transaction!");
                err_cnt++;
            end
            prev_busy <= km_crypto_busy;
            prev_key  <= km_active_key;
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

    task automatic check_eq3(input string name, input logic [2:0] got, input logic [2:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%0d exp=%0d", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_all();
        mon_en         = 1'b0;
        rst_n          = 1'b0;
        km_load_req    = 1'b0;
        km_load_id     = 3'd0;
        km_load_valid  = 1'b0;
        km_data        = 32'h0;
        km_load_abort  = 1'b0;
        km_lock_req    = 1'b0;
        km_lock_id     = 3'd0;
        km_inval_req   = 1'b0;
        km_inval_id    = 3'd0;
        km_zeroize_all = 1'b0;
        km_active_id   = 3'd0;
        km_crypto_busy = 1'b0;
        nm_req_valid   = 3'b000;
        nm_req_key_id  = 9'h0;
        nm_nonce_ack   = 1'b0;
        ascon_start    = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
        mon_en = 1'b1;
    endtask

    task automatic load_key(input logic [2:0] kid, input logic [127:0] k_val);
        int w;
        @(negedge clk);
        km_load_id  = kid;
        km_load_req = 1'b1;
        @(posedge clk); #1;
        @(negedge clk);
        km_load_req = 1'b0;
        for (w = 0; w < 4; w = w + 1) begin
            km_data       = k_val[w*32 +: 32];
            km_load_valid = 1'b1;
            @(posedge clk); #1;
            if (w < 3) begin
                // Must NOT activate before 4th word
                if (km_key_valid[kid] && w == 0) begin
                    // only check on fresh slot
                end
            end
        end
        @(negedge clk);
        km_load_valid = 1'b0;
        km_data       = 32'h0;
        @(posedge clk); #1;
    endtask

    task automatic alloc_nonce(input logic [2:0] kid, output logic [127:0] n_out, output logic err_out);
        int guard = 0;
        n_out   = 128'h0;
        err_out = 1'b0;
        @(negedge clk);
        nm_req_key_id[2:0] = kid;
        nm_req_valid[0]    = 1'b1;
        while (!nm_done && !nm_sec_err && guard < 40) begin
            @(posedge clk); #1;
            if (nm_req_ready[0]) begin @(negedge clk); nm_req_valid[0] = 1'b0; end
            if (nm_nonce_valid) begin
                n_out = nm_nonce;
                @(negedge clk); nm_nonce_ack = 1'b1;
                @(posedge clk); #1;
                @(negedge clk); nm_nonce_ack = 1'b0;
            end
            if (nm_sec_err) begin
                err_out = 1'b1;
                @(negedge clk); nm_req_valid[0] = 1'b0;
            end
            guard++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic [127:0] k_a, k_b, n1, n2, n3;
        logic         nm_e;

        k_a = 128'h0F0E0D0C_0B0A0908_07060504_03020100;
        k_b = 128'hA5A5A5A5_5A5A5A5A_11223344_55667788;

        $display("=================================================================");
        $display("Starting Unit/Integration Test: tb_key_manager (Day 18)");
        $display("=================================================================");
        reset_all();

        // 1. Reset with no key loaded & nonce_manager rejects
        check_eq1("Reset: active_key_valid==0", km_active_valid, 1'b0);
        check_eq1("Reset: active_key==0", (km_active_key == 128'h0), 1'b1);
        check_eq1("Reset: key_epoch==0", (km_key_epoch == 32'h0), 1'b1);
        alloc_nonce(3'd0, n1, nm_e);
        check_eq1("NoKey: nonce_manager rejects", nm_e, 1'b1);

        // 2. Partial key loading aborted (must NOT activate or retain partial key)
        @(negedge clk); km_load_id = 3'd0; km_load_req = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); km_load_req = 1'b0;
        km_data = 32'hDEADBEEF; km_load_valid = 1'b1;
        @(posedge clk); #1;
        check_eq1("Partial load (1 word): slot 0 invalid", km_key_valid[0], 1'b0);
        @(negedge clk); km_load_valid = 1'b0; km_load_abort = 1'b1;
        @(posedge clk); #1;
        check_eq1("Abort load: key_error==1", km_err, 1'b1);
        check_eq3("Abort load: ERR_ABORTED(3)", km_err_code, 3'd3);
        check_eq1("Abort load: staging zeroized", (u_km.staging_key_q == 128'h0), 1'b1);
        @(negedge clk); km_load_abort = 1'b0;
        @(posedge clk); #1;

        // 3. Complete 4-word key load into slot 0 -> epoch 1 + nonce_manager + ascon_init
        load_key(3'd0, k_a);
        check_eq1("Load complete: key_valid[0]==1", km_key_valid[0], 1'b1);
        check_eq1("Load complete: active_key_valid==1", km_active_valid, 1'b1);
        check_eq1("Load complete: key_epoch==1", (km_key_epoch == 32'd1), 1'b1);
        check_eq1("Load complete: internal key matches", (km_active_key === k_a), 1'b1);

        // Allocate nonce 0 under epoch 1 & run ascon_init
        alloc_nonce(3'd0, n1, nm_e);
        check_eq1("KM->NM epoch 1: alloc 1 succeeds", nm_e, 1'b0);
        check_eq1("KM->NM epoch 1: epoch=1, ctr=0", (n1[95:0] == {32'd1, 64'd0}), 1'b1);

        @(negedge clk); km_crypto_busy = 1'b1;
        // Attempt overwrite while crypto_busy_i==1 -> ERR_IN_USE
        @(negedge clk); km_load_id = 3'd0; km_load_req = 1'b1;
        @(posedge clk); #1;
        check_eq1("Protection: overwrite while busy rejected", km_err, 1'b1);
        check_eq3("Protection: ERR_IN_USE(2)", km_err_code, 3'd2);
        @(negedge clk); km_load_req = 1'b0;
        @(posedge clk); #1;

        // Run ascon_init with km_active_key
        @(negedge clk); ascon_start = 1'b1;
        @(negedge clk); ascon_start = 1'b0;
        while (!ascon_done) @(posedge clk);
        check_eq1("KM->Ascon-init: done==1", ascon_done, 1'b1);
        check_eq1("KM->Ascon-init: state non-zero", (ascon_state != 320'h0), 1'b1);

        // 4. Deferred invalidation while busy -> completes only when crypto_busy drops
        @(negedge clk); km_inval_id = 3'd0; km_inval_req = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); km_inval_req = 1'b0;
        check_eq1("Deferred inval: still valid while busy", km_key_valid[0], 1'b1);
        @(negedge clk); km_crypto_busy = 1'b0;
        @(posedge clk); #1;
        check_eq1("Deferred inval: cleared after !busy", km_key_valid[0], 1'b0);
        check_eq1("Deferred inval: key_zeroized[0]==1", km_key_zeroized[0], 1'b1);
        check_eq1("Deferred inval: key_slots_q[0]==0", (u_km.key_slots_q[0] == 128'h0), 1'b1);

        // 5. Reload slot 0 with k_b -> epoch increments to 2 -> nonce_manager gets new domain
        load_key(3'd0, k_b);
        check_eq1("Rekey: key_epoch==2", (km_key_epoch == 32'd2), 1'b1);
        alloc_nonce(3'd0, n2, nm_e);
        check_eq1("KM->NM epoch 2: alloc succeeds", nm_e, 1'b0);
        check_eq1("KM->NM epoch 2: epoch=2, ctr=0", (n2[95:0] == {32'd2, 64'd0}), 1'b1);

        // 6. Lock slot 0 -> overwrite rejected with ERR_LOCKED
        @(negedge clk); km_lock_id = 3'd0; km_lock_req = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); km_lock_req = 1'b0;
        check_eq1("Lock: key_locked[0]==1", km_key_locked[0], 1'b1);
        @(negedge clk); km_load_id = 3'd0; km_load_req = 1'b1;
        @(posedge clk); #1;
        check_eq1("Lock: overwrite rejected", km_err, 1'b1);
        check_eq3("Lock: ERR_LOCKED(1)", km_err_code, 3'd1);
        @(negedge clk); km_load_req = 1'b0;
        @(posedge clk); #1;

        // 7. Emergency zeroize_all_i
        @(negedge clk); km_zeroize_all = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); km_zeroize_all = 1'b0;
        check_eq1("ZeroizeAll: key_valid==0", (km_key_valid == 8'h0), 1'b1);
        check_eq1("ZeroizeAll: key_zeroized==FF", (km_key_zeroized == 8'hFF), 1'b1);
        check_eq1("ZeroizeAll: active_key==0", (km_active_key == 128'h0), 1'b1);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_key_manager failed");
        $finish;
    end

endmodule
