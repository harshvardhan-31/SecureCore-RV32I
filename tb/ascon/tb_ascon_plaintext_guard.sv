// ============================================================================
// File: tb_ascon_plaintext_guard.sv
// Project: SecureCore-RV32I (Day 13 — Quarantine Guard & E2E Auth Testbench)
// Description: Self-checking testbench verifying:
//                - Group E: Plaintext quarantine, auth release, auth fail
//                  discard/zeroization, backpressure, overflow, reset.
//                - Group F: Full End-to-End NIST SP 800-232 chain:
//                    Init -> AD -> Encrypt -> Finalize -> Decrypt -> Finalize
//                    -> Auth Controller (positive & negative tampered CT/AD/Tag).
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_plaintext_guard;

    logic clk, rst_n, clear;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // ------------------------------------------------------------------------
    // Standalone Guard Signals (Group E)
    // ------------------------------------------------------------------------
    logic         g_start, g_in_valid, g_in_ready, g_in_last;
    logic [127:0] g_in_data, g_out_data;
    logic [4:0]   g_in_bytes, g_out_bytes;
    logic         g_auth_valid, g_auth_ok, g_auth_fail;
    logic         g_out_valid, g_out_ready, g_out_last;
    logic         g_busy, g_done, g_discarded, g_overflow;

    ascon_plaintext_guard #(.DEPTH(4)) u_guard (
        .clk_i            (clk),
        .rst_ni           (rst_n),
        .clear_i          (clear),
        .start_i          (g_start),
        .in_data_i        (g_in_data),
        .in_valid_i       (g_in_valid),
        .in_ready_o       (g_in_ready),
        .in_last_i        (g_in_last),
        .in_byte_count_i  (g_in_bytes),
        .auth_valid_i     (g_auth_valid),
        .auth_success_i   (g_auth_ok),
        .auth_failure_i   (g_auth_fail),
        .out_data_o       (g_out_data),
        .out_valid_o      (g_out_valid),
        .out_ready_i      (g_out_ready),
        .out_last_o       (g_out_last),
        .out_byte_count_o (g_out_bytes),
        .busy_o           (g_busy),
        .done_o           (g_done),
        .discarded_o      (g_discarded),
        .overflow_o       (g_overflow)
    );

    // ------------------------------------------------------------------------
    // End-to-End Chain Instances (Group F)
    // ------------------------------------------------------------------------
    logic         init_start, init_busy, init_done;
    logic [127:0] key, nonce;
    logic [319:0] init_state;

    ascon_init u_init (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(init_start),
        .key_i(key), .nonce_i(nonce),
        .busy_o(init_busy), .done_o(init_done), .initialized_state_o(init_state)
    );

    logic         ad_start, ad_empty, ad_valid, ad_ready, ad_last, ad_busy, ad_done;
    logic [127:0] ad_data;
    logic [4:0]   ad_bytes;
    logic [319:0] ad_state;

    ascon_ad u_ad (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(ad_start),
        .ad_empty_i(ad_empty), .initial_state_i(init_state),
        .ad_data_i(ad_data), .ad_valid_i(ad_valid), .ad_ready_o(ad_ready),
        .ad_last_i(ad_last), .ad_byte_count_i(ad_bytes),
        .busy_o(ad_busy), .done_o(ad_done), .result_state_o(ad_state)
    );

    logic         enc_start, enc_empty, enc_valid, enc_ready, enc_last;
    logic [127:0] enc_pt_data, enc_ct_data;
    logic [4:0]   enc_pt_bytes, enc_ct_bytes;
    logic         enc_ct_valid, enc_ct_ready, enc_ct_last, enc_busy, enc_done, enc_err;
    logic [319:0] enc_state;

    ascon_encrypt u_enc (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(enc_start),
        .pt_empty_i(enc_empty), .initial_state_i(ad_state),
        .pt_data_i(enc_pt_data), .pt_valid_i(enc_valid), .pt_ready_o(enc_ready),
        .pt_last_i(enc_last), .pt_byte_count_i(enc_pt_bytes),
        .ct_data_o(enc_ct_data), .ct_valid_o(enc_ct_valid), .ct_ready_i(enc_ct_ready),
        .ct_last_o(enc_ct_last), .ct_byte_count_o(enc_ct_bytes),
        .busy_o(enc_busy), .done_o(enc_done), .error_o(enc_err), .result_state_o(enc_state)
    );

    logic         dec_start, dec_empty, dec_ct_valid, dec_ct_ready, dec_ct_last;
    logic [127:0] dec_ct_data, dec_prov_data;
    logic [4:0]   dec_ct_bytes, dec_prov_bytes;
    logic         dec_prov_valid, dec_prov_ready, dec_prov_last;
    logic         dec_auth_pt_valid, dec_q_ovf, dec_busy, dec_done, dec_err;
    logic [319:0] dec_state;

    ascon_decrypt #(.STAGING_DEPTH(8)) u_dec (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(dec_start),
        .ct_empty_i(dec_empty), .initial_state_i(ad_state),
        .ct_data_i(dec_ct_data), .ct_valid_i(dec_ct_valid), .ct_ready_o(dec_ct_ready),
        .ct_last_i(dec_ct_last), .ct_byte_count_i(dec_ct_bytes),
        .prov_release_en_i(1'b1), .quarantine_discard_i(1'b0),
        .prov_pt_data_o(dec_prov_data), .prov_pt_valid_o(dec_prov_valid),
        .prov_pt_ready_i(dec_prov_ready), .prov_pt_last_o(dec_prov_last),
        .prov_pt_byte_count_o(dec_prov_bytes),
        .auth_pt_valid_o(dec_auth_pt_valid), .quarantine_overflow_o(dec_q_ovf),
        .busy_o(dec_busy), .done_o(dec_done), .error_o(dec_err), .result_state_o(dec_state)
    );

    logic         fin_start, fin_busy, fin_done;
    logic [319:0] fin_state_in, fin_final_state;
    logic [127:0] fin_tag_out;

    ascon_finalize u_fin (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(fin_start),
        .state_i(fin_state_in), .key_i(key),
        .busy_o(fin_busy), .done_o(fin_done), .tag_out_o(fin_tag_out), .final_state_o(fin_final_state)
    );

    logic         ac_start, ac_rcv_valid;
    logic [127:0] ac_rcv_tag, ac_pt_data;
    logic         ac_pt_valid, ac_pt_ready, ac_pt_last;
    logic [4:0]   ac_pt_bytes;
    logic         ac_auth_valid, ac_auth_ok, ac_auth_fail, ac_sec_evt, ac_disc, ac_ovf, ac_busy, ac_done;

    ascon_auth_controller #(.DEPTH(8)) u_auth_ctrl (
        .clk_i(clk), .rst_ni(rst_n), .clear_i(clear), .start_i(ac_start),
        .expected_tag_i(fin_tag_out), .expected_tag_valid_i(fin_done),
        .received_tag_i(ac_rcv_tag), .received_tag_valid_i(ac_rcv_valid),
        .prov_pt_data_i(dec_prov_data), .prov_pt_valid_i(dec_prov_valid),
        .prov_pt_ready_o(dec_prov_ready), .prov_pt_last_i(dec_prov_last),
        .prov_pt_byte_count_i(dec_prov_bytes),
        .auth_pt_data_o(ac_pt_data), .auth_pt_valid_o(ac_pt_valid),
        .auth_pt_ready_i(ac_pt_ready), .auth_pt_last_o(ac_pt_last),
        .auth_pt_byte_count_o(ac_pt_bytes),
        .auth_valid_o(ac_auth_valid), .auth_success_o(ac_auth_ok),
        .auth_failure_o(ac_auth_fail), .sec_auth_fail_event_o(ac_sec_evt),
        .discarded_o(ac_disc), .overflow_o(ac_ovf),
        .busy_o(ac_busy), .done_o(ac_done)
    );

    task automatic check_eq1(input string name, input logic got, input logic exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic check_eq128(input string name, input logic [127:0] got, input logic [127:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s\n  GOT: %032h\n  EXP: %032h", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    // Helper: run Init -> AD -> Encrypt -> Finalize to produce CT and Tag
    task automatic run_e2e_aead(
        input string        label,
        input logic [255:0] pt_msg,
        input logic [127:0] ad_msg,
        input bit           tamper_ct,
        input bit           tamper_ad,
        input bit           tamper_tag,
        input bit           exp_auth_ok
    );
        logic [255:0] ct_buf, rec_pt;
        logic [127:0] enc_tag;
        logic [127:0] held_pt;
        int beat_idx;
        begin
            ct_buf = 256'h0; rec_pt = 256'h0;

            // 1. Init
            @(negedge clk); init_start = 1'b1; @(posedge clk); #1; init_start = 1'b0;
            while (!init_done) @(posedge clk);

            // 2. AD (11 bytes)
            @(negedge clk); ad_empty = 1'b0; ad_start = 1'b1; @(posedge clk); #1; ad_start = 1'b0;
            while (!ad_ready) @(posedge clk);
            @(negedge clk); ad_data = ad_msg; ad_valid = 1'b1; ad_last = 1'b1; ad_bytes = 5'd11;
            @(posedge clk); #1;
            @(negedge clk); ad_valid = 1'b0; ad_last = 1'b0;
            while (!ad_done) @(posedge clk);

            // 3. Encrypt (25 bytes = 16B + 9B)
            @(negedge clk); enc_empty = 1'b0; enc_start = 1'b1; @(posedge clk); #1; enc_start = 1'b0;
            for (int b = 0; b < 2; b++) begin
                while (!enc_ready) @(posedge clk);
                @(negedge clk);
                enc_pt_data  = (b == 0) ? pt_msg[127:0] : pt_msg[255:128];
                enc_valid    = 1'b1;
                enc_last     = (b == 1);
                enc_pt_bytes = (b == 0) ? 5'd16 : 5'd9;
                @(posedge clk); #1;
                @(negedge clk); enc_valid = 1'b0; enc_last = 1'b0;
                while (!enc_ct_valid) @(posedge clk);
                if (b == 0) ct_buf[127:0]   = enc_ct_data;
                else        ct_buf[255:128] = enc_ct_data;
                @(posedge clk); #1;
            end
            while (!enc_done) @(posedge clk);

            // 4. Finalize Encryption -> enc_tag
            @(negedge clk); fin_state_in = enc_state; fin_start = 1'b1; @(posedge clk); #1; fin_start = 1'b0;
            while (!fin_done) @(posedge clk);
            enc_tag = fin_tag_out;

            // 5. Re-run Init + AD (optionally tampered AD) for Decryption
            @(negedge clk); init_start = 1'b1; @(posedge clk); #1; init_start = 1'b0;
            while (!init_done) @(posedge clk);

            @(negedge clk); ad_empty = 1'b0; ad_start = 1'b1; @(posedge clk); #1; ad_start = 1'b0;
            while (!ad_ready) @(posedge clk);
            @(negedge clk);
            ad_data  = tamper_ad ? (ad_msg ^ 128'h1) : ad_msg;
            ad_valid = 1'b1; ad_last = 1'b1; ad_bytes = 5'd11;
            @(posedge clk); #1;
            @(negedge clk); ad_valid = 1'b0; ad_last = 1'b0;
            while (!ad_done) @(posedge clk);

            // 6. Start Auth Controller + Decrypt (optionally tampered CT)
            @(negedge clk);
            ac_start     = 1'b1;
            ac_rcv_tag   = tamper_tag ? (enc_tag ^ 128'h80) : enc_tag;
            ac_rcv_valid = 1'b1;
            ac_pt_ready  = 1'b1;
            dec_empty    = 1'b0;
            dec_start    = 1'b1;
            @(posedge clk); #1;
            ac_start = 1'b0; ac_rcv_valid = 1'b0; dec_start = 1'b0;

            for (int b = 0; b < 2; b++) begin
                while (!dec_ct_ready) @(posedge clk);
                @(negedge clk);
                dec_ct_data  = (b == 0) ? (tamper_ct ? (ct_buf[127:0] ^ 128'h4) : ct_buf[127:0]) : ct_buf[255:128];
                dec_ct_valid = 1'b1;
                dec_ct_last  = (b == 1);
                dec_ct_bytes = (b == 0) ? 5'd16 : 5'd9;
                @(posedge clk); #1;
                @(negedge clk); dec_ct_valid = 1'b0; dec_ct_last = 1'b0;
            end
            while (!dec_done) @(posedge clk);

            // Ensure no authenticated plaintext is visible before fin_done
            check_eq1({label, " (No PT before tag verify)"}, ac_pt_valid, 1'b0);

            // 7. Finalize Decryption -> triggers ascon_auth_controller
            @(negedge clk); fin_state_in = dec_state; fin_start = 1'b1; @(posedge clk); #1; fin_start = 1'b0;
            while (!fin_done) @(posedge clk);

            // Wait for auth_valid (and sample after NBA settles)
            while (!ac_auth_valid) @(posedge clk);
            #1;
            check_eq1({label, " (auth_success)"}, ac_auth_ok, exp_auth_ok);
            check_eq1({label, " (auth_failure)"}, ac_auth_fail, ~exp_auth_ok);
            check_eq1({label, " (sec_auth_fail_event)"}, ac_sec_evt, ~exp_auth_ok);

            beat_idx = 0;
            while (!ac_done) begin
                if (ac_pt_valid) begin
                    if (!exp_auth_ok) begin
                        $display("[FAIL] %s: PT leaked on auth failure!", label);
                        err_cnt++;
                    end
                    if (beat_idx == 0) rec_pt[127:0]   = ac_pt_data;
                    else               rec_pt[255:128] = ac_pt_data;
                    beat_idx++;
                end
                @(posedge clk); #1;
            end

            if (exp_auth_ok) begin
                check_eq128({label, " (PT beat 0)"}, rec_pt[127:0], pt_msg[127:0]);
                check_eq128({label, " (PT beat 1)"}, rec_pt[255:128], pt_msg[255:128]);
            end else begin
                check_eq1({label, " (discarded_o)"}, ac_disc, 1'b1);
            end
        end
    endtask

    initial begin
        $display("=================================================================");
        $display("Starting Unit/E2E Test: tb_ascon_plaintext_guard");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0;
        g_start = 0; g_in_valid = 0; g_in_last = 0; g_in_bytes = 0; g_in_data = 0;
        g_auth_valid = 0; g_auth_ok = 0; g_auth_fail = 0; g_out_ready = 1;
        init_start = 0; ad_start = 0; ad_empty = 0; ad_valid = 0; ad_last = 0; ad_bytes = 0; ad_data = 0;
        enc_start = 0; enc_empty = 0; enc_valid = 0; enc_last = 0; enc_pt_bytes = 0; enc_pt_data = 0; enc_ct_ready = 1;
        dec_start = 0; dec_empty = 0; dec_ct_valid = 0; dec_ct_last = 0; dec_ct_bytes = 0; dec_ct_data = 0;
        ac_start = 0; ac_rcv_valid = 0; ac_rcv_tag = 0; ac_pt_ready = 1;
        fin_start = 0; fin_state_in = 0;
        key   = 128'h00010203_04050607_08090a0b_0c0d0e0f;
        nonce = 128'h10111213_14151617_18191a1b_1c1d1e1f;

        @(posedge clk); #1;
        check_eq1("Group E Reset: out_valid == 0", g_out_valid, 1'b0);
        @(negedge clk); rst_n = 1'b1;

        // Group E1 — Quarantine + Backpressure + Auth Success Release (2 beats)
        @(negedge clk); g_start = 1'b1; @(posedge clk); #1; g_start = 1'b0;
        @(negedge clk); g_in_data = 128'h1111_2222; g_in_valid = 1'b1; g_in_last = 1'b0; g_in_bytes = 5'd16; @(posedge clk); #1;
        check_eq1("Group E Quarantine: out_valid == 0 pre-auth", g_out_valid, 1'b0);
        @(negedge clk); g_in_data = 128'h3333_4444; g_in_valid = 1'b1; g_in_last = 1'b1; g_in_bytes = 5'd4;  @(posedge clk); #1;
        @(negedge clk); g_in_valid = 1'b0; g_out_ready = 1'b0;
        g_auth_valid = 1'b1; g_auth_ok = 1'b1; g_auth_fail = 1'b0; @(posedge clk); #1;
        @(negedge clk); g_auth_valid = 1'b0; g_auth_ok = 1'b0;
        check_eq1("Group E Auth OK: out_valid == 1", g_out_valid, 1'b1);
        check_eq128("Group E Backpressure: beat 0 held", g_out_data, 128'h1111_2222);
        @(negedge clk); g_out_ready = 1'b1; @(posedge clk); #1;
        check_eq128("Group E Release: beat 1", g_out_data, 128'h3333_4444);
        @(posedge clk); #1;
        check_eq1("Group E Release: done_o", g_done, 1'b1);

        // Group E2 — Auth Failure Discard & Zeroization + Overflow test
        @(negedge clk); g_start = 1'b1; @(posedge clk); #1; g_start = 1'b0;
        for (int b = 0; b < 5; b++) begin
            @(negedge clk); g_in_data = 128'hDEAD_0000 + b; g_in_valid = 1'b1; g_in_last = (b==4); g_in_bytes = 5'd16;
            @(posedge clk); #1;
        end
        @(negedge clk); g_in_valid = 1'b0;
        check_eq1("Group E Buffer-full: overflow_o == 1", g_overflow, 1'b1);
        @(negedge clk); g_auth_valid = 1'b1; g_auth_ok = 1'b0; g_auth_fail = 1'b1; @(posedge clk); #1;
        @(negedge clk); g_auth_valid = 1'b0; g_auth_fail = 1'b0;
        @(posedge clk); #1;
        check_eq1("Group E Auth Fail: discarded_o == 1", g_discarded, 1'b1);
        check_eq1("Group E Auth Fail: out_valid == 0", g_out_valid, 1'b0);
        check_eq128("Group E Auth Fail: buf[0] zeroized", u_guard.buf_data_q[0], 128'h0);

        // Group F — End-to-End Positive & Negative Authentication
        run_e2e_aead("E2E Positive (AD=11B, PT=25B)",
            256'h00000000_00000018_17161514_13121110_0f0e0d0c_0b0a0908_07060504_03020100,
            128'h00000000_000a0908_07060504_03020100, 1'b0, 1'b0, 1'b0, 1'b1);

        run_e2e_aead("E2E Negative: Tampered CT",
            256'h00000000_00000018_17161514_13121110_0f0e0d0c_0b0a0908_07060504_03020100,
            128'h00000000_000a0908_07060504_03020100, 1'b1, 1'b0, 1'b0, 1'b0);

        run_e2e_aead("E2E Negative: Tampered AD",
            256'h00000000_00000018_17161514_13121110_0f0e0d0c_0b0a0908_07060504_03020100,
            128'h00000000_000a0908_07060504_03020100, 1'b0, 1'b1, 1'b0, 1'b0);

        run_e2e_aead("E2E Negative: Tampered Tag",
            256'h00000000_00000018_17161514_13121110_0f0e0d0c_0b0a0908_07060504_03020100,
            128'h00000000_000a0908_07060504_03020100, 1'b0, 1'b0, 1'b1, 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_plaintext_guard FAILED");
        $finish;
    end

endmodule
