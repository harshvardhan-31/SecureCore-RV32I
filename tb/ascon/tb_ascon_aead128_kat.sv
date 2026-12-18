// ============================================================================
// File: tb_ascon_aead128_kat.sv
// Project: SecureCore-RV32I (Day 14 — NIST SP 800-232 KAT & E2E Testbench)
// Description: Reusable self-checking Known-Answer Test (KAT) environment
//              exercising the complete Ascon-AEAD128 pipeline:
//                ascon_init -> ascon_ad -> ascon_encrypt / ascon_decrypt
//                -> ascon_finalize -> ascon_auth_controller.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_aead128_kat;

    `include "ascon_kat_vectors.svh"

    logic clk, rst_n, clear;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // ------------------------------------------------------------------------
    // DUT Instances: Init -> AD -> Encrypt / Decrypt -> Finalize -> AuthCtrl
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

    // ------------------------------------------------------------------------
    // Assertion & Reset Helpers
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

    task automatic check_eq128(input string name, input logic [127:0] got, input logic [127:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%032h exp=%032h", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic check_bytes(
        input string         name,
        input logic [1023:0] got,
        input logic [1023:0] exp,
        input int            len
    );
        int i;
        bit ok;
        test_cnt++;
        ok = 1'b1;
        for (i = 0; i < len; i = i + 1) begin
            if (got[i*8 +: 8] !== exp[i*8 +: 8]) begin
                $display("[FAIL] %s: byte[%0d] got=%02h exp=%02h", name, i, got[i*8 +: 8], exp[i*8 +: 8]);
                ok = 1'b0;
            end
        end
        if (!ok) err_cnt++;
        else     $display("[PASS] %s (%0d bytes)", name, len);
    endtask

    task automatic reset_dut();
        rst_n        = 1'b0;
        clear        = 1'b0;
        init_start   = 1'b0;
        ad_start     = 1'b0;
        ad_empty     = 1'b0;
        ad_valid     = 1'b0;
        ad_last      = 1'b0;
        ad_data      = 128'h0;
        ad_bytes     = 5'd0;
        enc_start    = 1'b0;
        enc_empty    = 1'b0;
        enc_valid    = 1'b0;
        enc_last     = 1'b0;
        enc_pt_data  = 128'h0;
        enc_pt_bytes = 5'd0;
        enc_ct_ready = 1'b1;
        dec_start    = 1'b0;
        dec_empty    = 1'b0;
        dec_ct_valid = 1'b0;
        dec_ct_last  = 1'b0;
        dec_ct_data  = 128'h0;
        dec_ct_bytes = 5'd0;
        fin_start    = 1'b0;
        fin_state_in = 320'h0;
        ac_start     = 1'b0;
        ac_rcv_valid = 1'b0;
        ac_rcv_tag   = 128'h0;
        ac_pt_ready  = 1'b1;
        key          = 128'h0;
        nonce        = 128'h0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk);
    endtask

    // ------------------------------------------------------------------------
    // Reusable Pipeline Drivers (Init -> AD -> Encrypt / Decrypt -> Finalize)
    // ------------------------------------------------------------------------
    task automatic run_init(input logic [127:0] k, input logic [127:0] n);
        int guard = 0;
        key   = k;
        nonce = n;
        @(negedge clk); init_start = 1'b1;
        @(negedge clk); init_start = 1'b0;
        while (!init_done && guard < 200) begin
            @(posedge clk);
            guard++;
        end
        if (!init_done) begin
            $display("[FAIL] run_init timeout");
            err_cnt++;
        end
    endtask

    task automatic run_ad(input int ad_len, input logic [1023:0] ad_buf);
        int num_beats, b, i, nbytes, guard;
        logic [127:0] blk;
        @(negedge clk);
        ad_start = 1'b1;
        ad_empty = (ad_len == 0);
        @(negedge clk);
        ad_start = 1'b0;
        if (ad_len > 0) begin
            num_beats = (ad_len + 15) / 16;
            for (b = 0; b < num_beats; b = b + 1) begin
                nbytes = ((b + 1) * 16 <= ad_len) ? 16 : (ad_len - b * 16);
                blk = 128'h0;
                for (i = 0; i < nbytes; i = i + 1)
                    blk[i*8 +: 8] = ad_buf[(b*16 + i)*8 +: 8];
                guard = 0;
                while (!ad_ready && guard < 200) begin @(posedge clk); guard++; end
                @(negedge clk);
                ad_data  = blk;
                ad_bytes = nbytes[4:0];
                ad_last  = (b == num_beats - 1);
                ad_valid = 1'b1;
                @(posedge clk);
                @(negedge clk);
                ad_valid = 1'b0;
                ad_last  = 1'b0;
            end
        end
        guard = 0;
        while (!ad_done && guard < 200) begin @(posedge clk); guard++; end
        if (!ad_done) begin
            $display("[FAIL] run_ad timeout");
            err_cnt++;
        end
    endtask

    task automatic run_encrypt(
        input  int            pt_len,
        input  logic [1023:0] pt_buf,
        output logic [1023:0] ct_buf,
        output int            ct_out_len,
        input  bit            backpressure
    );
        int num_beats, b, i, nbytes, guard;
        logic [127:0] blk;
        ct_buf     = 1024'h0;
        ct_out_len = 0;
        @(negedge clk);
        enc_start    = 1'b1;
        enc_empty    = (pt_len == 0);
        enc_ct_ready = 1'b1;
        @(negedge clk);
        enc_start = 1'b0;
        if (pt_len > 0) begin
            num_beats = (pt_len + 15) / 16;
            for (b = 0; b < num_beats; b = b + 1) begin
                nbytes = ((b + 1) * 16 <= pt_len) ? 16 : (pt_len - b * 16);
                blk = 128'h0;
                for (i = 0; i < nbytes; i = i + 1)
                    blk[i*8 +: 8] = pt_buf[(b*16 + i)*8 +: 8];
                guard = 0;
                while (!enc_ready && guard < 200) begin @(posedge clk); guard++; end
                @(negedge clk);
                enc_pt_data  = blk;
                enc_pt_bytes = nbytes[4:0];
                enc_last     = (b == num_beats - 1);
                enc_valid    = 1'b1;
                @(posedge clk);
                @(negedge clk);
                enc_valid = 1'b0;
                enc_last  = 1'b0;

                if (backpressure) begin
                    enc_ct_ready = 1'b0;
                    repeat (2) @(posedge clk);
                    @(negedge clk);
                    enc_ct_ready = 1'b1;
                end

                guard = 0;
                while (!enc_ct_valid && guard < 200) begin @(posedge clk); guard++; end
                for (i = 0; i < enc_ct_bytes; i = i + 1)
                    ct_buf[(ct_out_len + i)*8 +: 8] = enc_ct_data[i*8 +: 8];
                ct_out_len += enc_ct_bytes;
                @(posedge clk);
            end
        end
        guard = 0;
        while (!enc_done && guard < 200) begin @(posedge clk); guard++; end
        if (!enc_done) begin
            $display("[FAIL] run_encrypt timeout");
            err_cnt++;
        end
    endtask

    task automatic run_finalize(input logic [319:0] st_in, output logic [127:0] tag_out);
        int guard = 0;
        @(negedge clk);
        fin_state_in = st_in;
        fin_start    = 1'b1;
        @(negedge clk);
        fin_start    = 1'b0;
        while (!fin_done && guard < 200) begin @(posedge clk); guard++; end
        tag_out = fin_tag_out;
        if (!fin_done) begin
            $display("[FAIL] run_finalize timeout");
            err_cnt++;
        end
    endtask

    task automatic run_decrypt_auth(
        input  int            ct_len,
        input  logic [1023:0] ct_buf,
        input  logic [127:0]  rcv_tag,
        output logic [1023:0] pt_out,
        output int            pt_out_len,
        output logic          auth_ok,
        output logic          auth_fail,
        output logic          pre_auth_leak,
        input  bit            out_backpressure
    );
        int num_beats, b, i, nbytes, guard;
        logic [127:0] blk;

        pt_out        = 1024'h0;
        pt_out_len    = 0;
        pre_auth_leak = 1'b0;

        @(negedge clk);
        ac_start     = 1'b1;
        ac_pt_ready  = !out_backpressure;
        dec_start    = 1'b1;
        dec_empty    = (ct_len == 0);
        @(negedge clk);
        ac_start  = 1'b0;
        dec_start = 1'b0;

        if (ct_len > 0) begin
            num_beats = (ct_len + 15) / 16;
            for (b = 0; b < num_beats; b = b + 1) begin
                nbytes = ((b + 1) * 16 <= ct_len) ? 16 : (ct_len - b * 16);
                blk = 128'h0;
                for (i = 0; i < nbytes; i = i + 1)
                    blk[i*8 +: 8] = ct_buf[(b*16 + i)*8 +: 8];
                guard = 0;
                while (!dec_ct_ready && guard < 200) begin
                    @(posedge clk);
                    if (ac_pt_valid || dec_auth_pt_valid) pre_auth_leak = 1'b1;
                    guard++;
                end
                @(negedge clk);
                dec_ct_data  = blk;
                dec_ct_bytes = nbytes[4:0];
                dec_ct_last  = (b == num_beats - 1);
                dec_ct_valid = 1'b1;
                @(posedge clk);
                if (ac_pt_valid || dec_auth_pt_valid) pre_auth_leak = 1'b1;
                @(negedge clk);
                dec_ct_valid = 1'b0;
                dec_ct_last  = 1'b0;
            end
        end

        guard = 0;
        while (!dec_done && guard < 400) begin
            @(posedge clk);
            if (ac_pt_valid || dec_auth_pt_valid) pre_auth_leak = 1'b1;
            guard++;
        end

        // Finalize decryption state (u_fin.done_o drives u_auth_ctrl.expected_tag_valid_i)
        @(negedge clk);
        fin_state_in = dec_state;
        fin_start    = 1'b1;
        ac_rcv_tag   = rcv_tag;
        ac_rcv_valid = 1'b1;
        @(negedge clk);
        fin_start    = 1'b0;
        ac_rcv_valid = 1'b0;

        guard = 0;
        while (!ac_auth_valid && guard < 400) begin
            @(posedge clk);
            if (ac_pt_valid || dec_auth_pt_valid) pre_auth_leak = 1'b1;
            guard++;
        end
        auth_ok   = ac_auth_ok;
        auth_fail = ac_auth_fail;

        if (out_backpressure && auth_ok) begin
            repeat (2) @(posedge clk);
            @(negedge clk);
            ac_pt_ready = 1'b1;
        end

        // Drain released plaintext if authenticated, or wait for discard if failed
        guard = 0;
        while (!ac_done && guard < 400) begin
            @(posedge clk);
            if (ac_pt_valid && ac_pt_ready) begin
                for (i = 0; i < ac_pt_bytes; i = i + 1)
                    pt_out[(pt_out_len + i)*8 +: 8] = ac_pt_data[i*8 +: 8];
                pt_out_len += ac_pt_bytes;
            end
            guard++;
        end
        if (!ac_done) begin
            $display("[FAIL] run_decrypt_auth timeout");
            err_cnt++;
        end
    endtask

    // ------------------------------------------------------------------------
    // Independent NIST SP 800-232 Reference Model (for >32B / multi-key tests)
    // ------------------------------------------------------------------------
    function automatic logic [63:0] rotr64(input logic [63:0] x, input int n);
        return (x >> n) | (x << (64 - n));
    endfunction

    task automatic ref_perm(inout logic [63:0] s0, inout logic [63:0] s1,
                            inout logic [63:0] s2, inout logic [63:0] s3,
                            inout logic [63:0] s4, input int rounds);
        int r, start_r;
        logic [63:0] t0, t1, t2, t3, t4, x0, x1, x2, x3, x4;
        logic [7:0] rc;
        start_r = 12 - rounds;
        for (r = start_r; r < 12; r = r + 1) begin
            rc = {4'hF - r[3:0], r[3:0]};
            s2[7:0] = s2[7:0] ^ rc;
            x0 = s0 ^ s4; x1 = s1; x2 = s2 ^ s1; x3 = s3; x4 = s4 ^ s3;
            t0 = x0 ^ ((~x1) & x2);
            t1 = x1 ^ ((~x2) & x3);
            t2 = x2 ^ ((~x3) & x4);
            t3 = x3 ^ ((~x4) & x0);
            t4 = x4 ^ ((~x0) & x1);
            t1 = t1 ^ t0; t0 = t0 ^ t4; t3 = t3 ^ t2; t2 = ~t2;
            s0 = t0 ^ rotr64(t0, 19) ^ rotr64(t0, 28);
            s1 = t1 ^ rotr64(t1, 61) ^ rotr64(t1, 39);
            s2 = t2 ^ rotr64(t2,  1) ^ rotr64(t2,  6);
            s3 = t3 ^ rotr64(t3, 10) ^ rotr64(t3, 17);
            s4 = t4 ^ rotr64(t4,  7) ^ rotr64(t4, 41);
        end
    endtask

    task automatic ref_ascon_aead128(
        input  logic [127:0]  k,
        input  logic [127:0]  n,
        input  int            ad_len,
        input  logic [1023:0] ad_buf,
        input  int            pt_len,
        input  logic [1023:0] pt_buf,
        output logic [1023:0] ct_buf,
        output logic [127:0]  tag_out
    );
        logic [63:0] s0, s1, s2, s3, s4, k0, k1, blk0, blk1;
        int pos, rem, i;
        k0 = k[63:0]; k1 = k[127:64];
        s0 = 64'h0000_1000_808C_0001;
        s1 = k0; s2 = k1; s3 = n[63:0]; s4 = n[127:64];
        ref_perm(s0, s1, s2, s3, s4, 12);
        s3 = s3 ^ k0; s4 = s4 ^ k1;

        if (ad_len > 0) begin
            pos = 0;
            while (pos + 16 <= ad_len) begin
                blk0 = 64'h0; blk1 = 64'h0;
                for (i = 0; i < 8; i = i + 1) begin
                    blk0[i*8 +: 8] = ad_buf[(pos + i)*8 +: 8];
                    blk1[i*8 +: 8] = ad_buf[(pos + 8 + i)*8 +: 8];
                end
                s0 = s0 ^ blk0; s1 = s1 ^ blk1;
                ref_perm(s0, s1, s2, s3, s4, 8);
                pos = pos + 16;
            end
            rem = ad_len - pos;
            blk0 = 64'h0; blk1 = 64'h0;
            for (i = 0; i < rem; i = i + 1) begin
                if (i < 8) blk0[i*8 +: 8]     = ad_buf[(pos + i)*8 +: 8];
                else       blk1[(i-8)*8 +: 8] = ad_buf[(pos + i)*8 +: 8];
            end
            if (rem < 8) blk0[rem*8 +: 8]     = 8'h01;
            else         blk1[(rem-8)*8 +: 8] = 8'h01;
            s0 = s0 ^ blk0; s1 = s1 ^ blk1;
            ref_perm(s0, s1, s2, s3, s4, 8);
        end
        s4 = s4 ^ 64'h8000_0000_0000_0000;

        ct_buf = 1024'h0;
        pos = 0;
        while (pos + 16 <= pt_len) begin
            blk0 = 64'h0; blk1 = 64'h0;
            for (i = 0; i < 8; i = i + 1) begin
                blk0[i*8 +: 8] = pt_buf[(pos + i)*8 +: 8];
                blk1[i*8 +: 8] = pt_buf[(pos + 8 + i)*8 +: 8];
            end
            s0 = s0 ^ blk0; s1 = s1 ^ blk1;
            for (i = 0; i < 8; i = i + 1) begin
                ct_buf[(pos + i)*8 +: 8]     = s0[i*8 +: 8];
                ct_buf[(pos + 8 + i)*8 +: 8] = s1[i*8 +: 8];
            end
            ref_perm(s0, s1, s2, s3, s4, 8);
            pos = pos + 16;
        end
        rem = pt_len - pos;
        blk0 = 64'h0; blk1 = 64'h0;
        for (i = 0; i < rem; i = i + 1) begin
            if (i < 8) blk0[i*8 +: 8]     = pt_buf[(pos + i)*8 +: 8];
            else       blk1[(i-8)*8 +: 8] = pt_buf[(pos + i)*8 +: 8];
        end
        if (rem < 8) blk0[rem*8 +: 8]     = 8'h01;
        else         blk1[(rem-8)*8 +: 8] = 8'h01;
        s0 = s0 ^ blk0; s1 = s1 ^ blk1;
        for (i = 0; i < rem; i = i + 1) begin
            if (i < 8) ct_buf[(pos + i)*8 +: 8] = s0[i*8 +: 8];
            else       ct_buf[(pos + i)*8 +: 8] = s1[(i-8)*8 +: 8];
        end

        s2 = s2 ^ k0; s3 = s3 ^ k1;
        ref_perm(s0, s1, s2, s3, s4, 12);
        tag_out = {s4 ^ k1, s3 ^ k0};
    endtask

    // ------------------------------------------------------------------------
    // Reusable Official KAT Runner
    // ------------------------------------------------------------------------
    task automatic run_kat_vector(input int idx);
        int            count_id, ad_len, pt_len;
        string         label;
        logic [127:0]  k, n, exp_tag, got_tag;
        logic [1023:0] ad_b, pt_b, exp_ct, got_ct, got_pt;
        int            got_ct_len, got_pt_len;
        logic          a_ok, a_fail, leak;

        load_official_kat(idx, count_id, label, k, n, ad_len, ad_b, pt_len, pt_b, exp_ct, exp_tag);

        // 1. Encrypt path
        run_init(k, n);
        run_ad(ad_len, ad_b);
        run_encrypt(pt_len, pt_b, got_ct, got_ct_len, 1'b0);
        run_finalize(enc_state, got_tag);

        check_eq1({label, " Enc len"}, (got_ct_len == pt_len), 1'b1);
        if (pt_len > 0) check_bytes({label, " Enc CT"}, got_ct, exp_ct, pt_len);
        check_eq128({label, " Enc Tag"}, got_tag, exp_tag);

        // 2. Decrypt + Authenticate path
        run_init(k, n);
        run_ad(ad_len, ad_b);
        run_decrypt_auth(pt_len, exp_ct, exp_tag, got_pt, got_pt_len, a_ok, a_fail, leak, 1'b0);

        check_eq1({label, " Dec no pre-auth leak"}, leak, 1'b0);
        check_eq1({label, " Dec auth_success"}, a_ok, 1'b1);
        check_eq1({label, " Dec auth_failure"}, a_fail, 1'b0);
        check_eq1({label, " Dec PT len"}, (got_pt_len == pt_len), 1'b1);
        if (pt_len > 0) check_bytes({label, " Dec PT"}, got_pt, pt_b, pt_len);
    endtask

    // ------------------------------------------------------------------------
    // Independent Reference-Model KAT Runner (for >32B & multi-key/nonce)
    // ------------------------------------------------------------------------
    task automatic run_ref_kat(
        input string         label,
        input logic [127:0]  k,
        input logic [127:0]  n,
        input int            ad_len,
        input logic [1023:0] ad_b,
        input int            pt_len,
        input logic [1023:0] pt_b,
        input bit            bp_mode
    );
        logic [1023:0] exp_ct, got_ct, got_pt;
        logic [127:0]  exp_tag, got_tag;
        int            got_ct_len, got_pt_len;
        logic          a_ok, a_fail, leak;

        ref_ascon_aead128(k, n, ad_len, ad_b, pt_len, pt_b, exp_ct, exp_tag);

        run_init(k, n);
        run_ad(ad_len, ad_b);
        run_encrypt(pt_len, pt_b, got_ct, got_ct_len, bp_mode);
        run_finalize(enc_state, got_tag);

        check_eq1({label, " Enc len"}, (got_ct_len == pt_len), 1'b1);
        if (pt_len > 0) check_bytes({label, " Enc CT"}, got_ct, exp_ct, pt_len);
        check_eq128({label, " Enc Tag"}, got_tag, exp_tag);

        run_init(k, n);
        run_ad(ad_len, ad_b);
        run_decrypt_auth(pt_len, exp_ct, exp_tag, got_pt, got_pt_len, a_ok, a_fail, leak, bp_mode);

        check_eq1({label, " Dec no pre-auth leak"}, leak, 1'b0);
        check_eq1({label, " Dec auth_success"}, a_ok, 1'b1);
        check_eq1({label, " Dec auth_failure"}, a_fail, 1'b0);
        check_eq1({label, " Dec PT len"}, (got_pt_len == pt_len), 1'b1);
        if (pt_len > 0) check_bytes({label, " Dec PT"}, got_pt, pt_b, pt_len);
    endtask

    // ------------------------------------------------------------------------
    // Negative Authentication & Tampering Runner
    // ------------------------------------------------------------------------
    task automatic run_tamper_case(
        input string         label,
        input logic [127:0]  k_dec,
        input logic [127:0]  n_dec,
        input int            ad_len,
        input logic [1023:0] ad_b_dec,
        input int            ct_len,
        input logic [1023:0] ct_b_dec,
        input logic [127:0]  rcv_tag_dec
    );
        logic [1023:0] got_pt;
        int            got_pt_len;
        logic          a_ok, a_fail, leak;

        run_init(k_dec, n_dec);
        run_ad(ad_len, ad_b_dec);
        run_decrypt_auth(ct_len, ct_b_dec, rcv_tag_dec, got_pt, got_pt_len, a_ok, a_fail, leak, 1'b0);

        check_eq1({label, " no pre-auth leak"}, leak, 1'b0);
        check_eq1({label, " auth_success==0"}, a_ok, 1'b0);
        check_eq1({label, " auth_failure==1"}, a_fail, 1'b1);
        check_eq1({label, " PT released len==0"}, (got_pt_len == 0), 1'b1);
        check_eq1({label, " discarded_o==1"}, ac_disc, 1'b1);
        check_eq1({label, " sec_auth_fail_event_o==1"}, ac_sec_evt, 1'b1);
    endtask

    initial begin
        int            idx, i;
        int            base_cnt, base_ad_len, base_pt_len;
        string         base_lbl;
        logic [127:0]  k_alt, n_alt, base_k, base_n, base_tag;
        logic [1023:0] ad_buf, pt_buf, base_ad, base_pt, base_ct;
        logic [1023:0] mod_ad, mod_ct;

        $display("=================================================================");
        $display("Ascon-AEAD128 Full KAT & E2E Verification (NIST SP 800-232)");
        $display("=================================================================");
        reset_dut();

        // --------------------------------------------------------------------
        // 1. Official NIST SP 800-232 ascon-c KATs (15 vectors, 0B..32B)
        // --------------------------------------------------------------------
        for (idx = 0; idx < 15; idx = idx + 1) begin
            run_kat_vector(idx);
        end

        // --------------------------------------------------------------------
        // 2. Independent NIST SP 800-232 Reference KATs (>32B, >64B, Multi-Key)
        // --------------------------------------------------------------------
        ad_buf = 1024'h0;
        pt_buf = 1024'h0;
        for (i = 0; i < 80; i = i + 1) begin
            ad_buf[i*8 +: 8] = 8'hA0 ^ i[7:0];
            pt_buf[i*8 +: 8] = 8'h5A + i[7:0];
        end
        k_alt = 128'hCAFEBABE_DEADBEEF_01234567_89ABCDEF;
        n_alt = 128'h11223344_55667788_99AABBCC_DDEEFF00;

        run_ref_kat("REF-KAT #1 (AD=17B, PT=33B)", k_alt, n_alt, 17, ad_buf, 33, pt_buf, 1'b0);
        run_ref_kat("REF-KAT #2 (AD=33B, PT=80B >64B)", k_alt ^ 128'h1, n_alt ^ 128'h2, 33, ad_buf, 80, pt_buf, 1'b0);
        run_ref_kat("REF-KAT #3 (AD=0B, PT=65B >64B, BP)", k_alt ^ 128'h3, n_alt ^ 128'h4, 0, ad_buf, 65, pt_buf, 1'b1);
        run_ref_kat("REF-KAT #4 (AD=48B, PT=0B)", k_alt ^ 128'h5, n_alt ^ 128'h6, 48, ad_buf, 0, pt_buf, 1'b0);

        // --------------------------------------------------------------------
        // 3. Authentication & Tampering Tests (12 cases + clean recovery)
        // --------------------------------------------------------------------
        load_official_kat(10, base_cnt, base_lbl, base_k, base_n, base_ad_len, base_ad, base_pt_len, base_pt, base_ct, base_tag);

        // 3.1 Correct tag (positive control)
        run_kat_vector(10);

        // 3.2-3.8 Tag bit-flip & tampering cases
        run_tamper_case("Tamper: Completely wrong tag", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, ~base_tag);
        run_tamper_case("Tamper: First tag bit (bit 0)", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ 128'h1);
        run_tamper_case("Tamper: Last tag bit (bit 127)", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ (128'h1 << 127));
        run_tamper_case("Tamper: Mid tag bit (bit 64)", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ (128'h1 << 64));
        run_tamper_case("Tamper: Multi-bit tag", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ 128'h0001_0000_0000_0010_0000_0008_0000_0001);
        run_tamper_case("Tamper: Half tag bits", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ 128'hFFFF_FFFF_FFFF_FFFF_0000_0000_0000_0000);
        run_tamper_case("Tamper: Entire tag inverted", base_k, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag ^ 128'hFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF);

        // 3.9 Ciphertext modified
        mod_ct = base_ct;
        mod_ct[0] = ~mod_ct[0];
        run_tamper_case("Tamper: Ciphertext bit 0", base_k, base_n, base_ad_len, base_ad, base_pt_len, mod_ct, base_tag);

        // 3.10 Associated data modified
        mod_ad = base_ad;
        mod_ad[0] = ~mod_ad[0];
        run_tamper_case("Tamper: AD bit 0", base_k, base_n, base_ad_len, mod_ad, base_pt_len, base_ct, base_tag);

        // 3.11 Wrong key
        run_tamper_case("Tamper: Wrong key", base_k ^ 128'h1, base_n, base_ad_len, base_ad, base_pt_len, base_ct, base_tag);

        // 3.12 Wrong nonce
        run_tamper_case("Tamper: Wrong nonce", base_k, base_n ^ 128'h1, base_ad_len, base_ad, base_pt_len, base_ct, base_tag);

        // 3.13 Back-to-back valid transaction after failed auth (no stale failure/PT)
        run_kat_vector(14);

        // --------------------------------------------------------------------
        // 4. Boundary, Handshake, Overflow & Mid-Operation Reset Tests
        // --------------------------------------------------------------------
        // 4.1 Start-while-busy ignored on u_init
        run_init(base_k, base_n);
        @(negedge clk); init_start = 1'b1;
        @(negedge clk); init_start = 1'b0;
        repeat (3) @(posedge clk);
        @(negedge clk); init_start = 1'b1; // spurious start while busy
        @(negedge clk); init_start = 1'b0;
        while (!init_done) @(posedge clk);
        check_eq1("Handshake: start-while-busy init completes", init_done, 1'b1);

        // 4.2 Quarantine buffer-full overflow (>128B / >8 beats)
        reset_dut();
        run_init(base_k, base_n);
        run_ad(0, 1024'h0);
        @(negedge clk);
        ac_start  = 1'b1;
        dec_start = 1'b1;
        dec_empty = 1'b0;
        @(negedge clk);
        ac_start  = 1'b0;
        dec_start = 1'b0;
        for (i = 0; i < 9; i = i + 1) begin
            while (!dec_ct_ready) @(posedge clk);
            @(negedge clk);
            dec_ct_data  = 128'h1111_2222_3333_4444_5555_6666_7777_8888 + i;
            dec_ct_bytes = 5'd16;
            dec_ct_last  = (i == 8);
            dec_ct_valid = 1'b1;
            @(posedge clk);
            @(negedge clk);
            dec_ct_valid = 1'b0;
            dec_ct_last  = 1'b0;
        end
        repeat (4) @(posedge clk);
        check_eq1("Boundary: quarantine overflow_o==1 on 9th beat (144B > 128B)", ac_ovf, 1'b1);

        // 4.3 Mid-operation reset tests across pipeline stages
        // Reset during Init
        reset_dut();
        @(negedge clk); key = base_k; nonce = base_n; init_start = 1'b1;
        @(negedge clk); init_start = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-Init: busy==0", init_busy, 1'b0);
        check_eq1("Reset mid-Init: done==0", init_done, 1'b0);

        // Reset during AD
        reset_dut();
        run_init(base_k, base_n);
        @(negedge clk); ad_start = 1'b1; ad_empty = 1'b0;
        @(negedge clk); ad_start = 1'b0; ad_data = 128'hAA; ad_bytes = 5'd16; ad_last = 1'b1; ad_valid = 1'b1;
        @(posedge clk); @(negedge clk); ad_valid = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-AD: busy==0", ad_busy, 1'b0);
        check_eq1("Reset mid-AD: done==0", ad_done, 1'b0);

        // Reset during Encrypt
        reset_dut();
        run_init(base_k, base_n);
        run_ad(0, 1024'h0);
        @(negedge clk); enc_start = 1'b1; enc_empty = 1'b0;
        @(negedge clk); enc_start = 1'b0; enc_pt_data = 128'hBB; enc_pt_bytes = 5'd16; enc_last = 1'b0; enc_valid = 1'b1;
        @(posedge clk); @(negedge clk); enc_valid = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-Encrypt: busy==0", enc_busy, 1'b0);
        check_eq1("Reset mid-Encrypt: done==0", enc_done, 1'b0);

        // Reset during Decrypt + Quarantine
        reset_dut();
        run_init(base_k, base_n);
        run_ad(0, 1024'h0);
        @(negedge clk); ac_start = 1'b1; dec_start = 1'b1; dec_empty = 1'b0;
        @(negedge clk); ac_start = 1'b0; dec_start = 1'b0;
        dec_ct_data = 128'hCC; dec_ct_bytes = 5'd16; dec_ct_last = 1'b1; dec_ct_valid = 1'b1;
        @(posedge clk); @(negedge clk); dec_ct_valid = 1'b0;
        repeat (2) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-Decrypt: dec_busy==0", dec_busy, 1'b0);
        check_eq1("Reset mid-Decrypt: ac_busy==0", ac_busy, 1'b0);
        check_eq1("Reset mid-Decrypt: ac_pt_valid==0", ac_pt_valid, 1'b0);

        // Reset during Finalize
        reset_dut();
        @(negedge clk); fin_state_in = 320'h1234; fin_start = 1'b1;
        @(negedge clk); fin_start = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-Finalize: busy==0", fin_busy, 1'b0);
        check_eq1("Reset mid-Finalize: tag_out==0", (fin_tag_out == 128'h0), 1'b1);

        // Final clean post-reset KAT transaction
        reset_dut();
        run_kat_vector(6);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "Ascon-AEAD128 KAT suite failed");
        $finish;
    end

endmodule
