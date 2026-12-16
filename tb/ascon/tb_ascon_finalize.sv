// ============================================================================
// File: tb_ascon_finalize.sv
// Project: SecureCore-RV32I (Day 12 — Ascon-AEAD128 Finalization Testbench)
// Description: Self-checking SystemVerilog testbench for ascon_finalize and
//              end-to-end Encrypt/Decrypt -> Finalize tag symmetry against an
//              independent NIST SP 800-232 reference model.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_finalize;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         fin_start;
    logic [319:0] fin_state_in;
    logic [127:0] fin_key;
    logic         fin_busy;
    logic         fin_done;
    logic [127:0] fin_tag_out;
    logic [319:0] fin_final_state;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_finalize u_dut_fin (
        .clk_i         (clk),
        .rst_ni        (rst_n),
        .clear_i       (clear),
        .start_i       (fin_start),
        .state_i       (fin_state_in),
        .key_i         (fin_key),
        .busy_o        (fin_busy),
        .done_o        (fin_done),
        .tag_out_o     (fin_tag_out),
        .final_state_o (fin_final_state)
    );

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model (Full AEAD128)
    // ========================================================================
    function automatic logic [63:0] ref_rotr(input logic [63:0] v, input int n);
        ref_rotr = (v >> n) | (v << (64 - n));
    endfunction

    function automatic logic [319:0] ref_round(input logic [319:0] s_in, input int r_idx);
        logic [63:0] x0, x1, x2, x3, x4, t0, t1, t2, t3, t4;
        logic [7:0]  rc;
        begin
            {x0, x1, x2, x3, x4} = s_in;
            rc = ((8'h0F - r_idx[7:0]) << 4) | r_idx[7:0];
            x2 = x2 ^ {56'h0, rc};
            x0 = x0 ^ x4; x4 = x4 ^ x3; x2 = x2 ^ x1;
            t0 = x0 ^ ((~x1) & x2);
            t1 = x1 ^ ((~x2) & x3);
            t2 = x2 ^ ((~x3) & x4);
            t3 = x3 ^ ((~x4) & x0);
            t4 = x4 ^ ((~x0) & x1);
            t1 = t1 ^ t0; t0 = t0 ^ t4; t3 = t3 ^ t2; t2 = ~t2;
            x0 = t0 ^ ref_rotr(t0, 19) ^ ref_rotr(t0, 28);
            x1 = t1 ^ ref_rotr(t1, 61) ^ ref_rotr(t1, 39);
            x2 = t2 ^ ref_rotr(t2,  1) ^ ref_rotr(t2,  6);
            x3 = t3 ^ ref_rotr(t3, 10) ^ ref_rotr(t3, 17);
            x4 = t4 ^ ref_rotr(t4,  7) ^ ref_rotr(t4, 41);
            ref_round = {x0, x1, x2, x3, x4};
        end
    endfunction

    function automatic logic [319:0] ref_perm(input logic [319:0] s_in, input bit is_12);
        logic [319:0] s;
        int start_r;
        begin
            s = s_in;
            start_r = is_12 ? 0 : 4;
            for (int r = start_r; r < 12; r++) s = ref_round(s, r);
            ref_perm = s;
        end
    endfunction

    task automatic ref_aead_encrypt(
        input  logic [127:0] k,
        input  logic [127:0] n,
        input  int           ad_len,
        input  logic [511:0] ad_bytes,
        input  int           pt_len,
        input  logic [511:0] pt_bytes,
        output logic [511:0] ct_bytes,
        output logic [319:0] pre_fin_state,
        output logic [319:0] post_fin_state,
        output logic [127:0] tag_out
    );
        logic [319:0] s;
        logic [127:0] blk, rate_out;
        int offset, rem;
        begin
            // 1. Initialization
            s = ref_perm({64'h0000_1000_808C_0001, k[63:0], k[127:64], n[63:0], n[127:64]}, 1'b1);
            s[127:64] ^= k[63:0];
            s[63:0]   ^= k[127:64];

            // 2. Associated Data
            if (ad_len > 0) begin
                offset = 0;
                while (offset < ad_len) begin
                    rem = ad_len - offset;
                    blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = ad_bytes[(offset+b)*8 +: 8];
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        s = ref_perm(s, 1'b0);
                        offset += 16;
                        if (rem == 16) begin
                            s[319:256] ^= 64'h1;
                            s = ref_perm(s, 1'b0);
                        end
                    end else begin
                        for (int b = 0; b < rem; b++) blk[b*8 +: 8] = ad_bytes[(offset+b)*8 +: 8];
                        blk[rem*8 +: 8] = 8'h01;
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        s = ref_perm(s, 1'b0);
                        offset += rem;
                    end
                end
            end
            s[63:0] ^= 64'h8000_0000_0000_0000;

            // 3. Plaintext Encryption
            ct_bytes = 512'h0;
            if (pt_len == 0) begin
                s[319:256] ^= 64'h1;
            end else begin
                offset = 0;
                while (offset < pt_len) begin
                    rem = pt_len - offset;
                    blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = pt_bytes[(offset+b)*8 +: 8];
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        rate_out = {s[255:192], s[319:256]};
                        for (int b = 0; b < 16; b++) ct_bytes[(offset+b)*8 +: 8] = rate_out[b*8 +: 8];
                        s = ref_perm(s, 1'b0);
                        offset += 16;
                        if (rem == 16) s[319:256] ^= 64'h1;
                    end else begin
                        for (int b = 0; b < rem; b++) blk[b*8 +: 8] = pt_bytes[(offset+b)*8 +: 8];
                        blk[rem*8 +: 8] = 8'h01;
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        rate_out = {s[255:192], s[319:256]};
                        for (int b = 0; b < rem; b++) ct_bytes[(offset+b)*8 +: 8] = rate_out[b*8 +: 8];
                        offset += rem;
                    end
                end
            end
            pre_fin_state = s;

            // 4. Finalization
            s[191:128] ^= k[63:0];
            s[127:64]  ^= k[127:64];
            s = ref_perm(s, 1'b1);
            post_fin_state = s;
            tag_out[63:0]   = s[127:64] ^ k[63:0];
            tag_out[127:64] = s[63:0]   ^ k[127:64];
        end
    endtask

    task automatic ref_aead_decrypt_state(
        input  logic [127:0] k,
        input  logic [127:0] n,
        input  int           ad_len,
        input  logic [511:0] ad_bytes,
        input  int           ct_len,
        input  logic [511:0] ct_bytes,
        output logic [319:0] pre_fin_state
    );
        logic [319:0] s;
        logic [127:0] blk, r_cur;
        int offset, rem;
        begin
            s = ref_perm({64'h0000_1000_808C_0001, k[63:0], k[127:64], n[63:0], n[127:64]}, 1'b1);
            s[127:64] ^= k[63:0]; s[63:0] ^= k[127:64];
            if (ad_len > 0) begin
                offset = 0;
                while (offset < ad_len) begin
                    rem = ad_len - offset; blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = ad_bytes[(offset+b)*8 +: 8];
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        s = ref_perm(s, 1'b0); offset += 16;
                        if (rem == 16) begin s[319:256] ^= 64'h1; s = ref_perm(s, 1'b0); end
                    end else begin
                        for (int b = 0; b < rem; b++) blk[b*8 +: 8] = ad_bytes[(offset+b)*8 +: 8];
                        blk[rem*8 +: 8] = 8'h01;
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        s = ref_perm(s, 1'b0); offset += rem;
                    end
                end
            end
            s[63:0] ^= 64'h8000_0000_0000_0000;
            if (ct_len == 0) begin
                s[319:256] ^= 64'h1;
            end else begin
                offset = 0;
                while (offset < ct_len) begin
                    rem = ct_len - offset; r_cur = {s[255:192], s[319:256]}; blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = ct_bytes[(offset+b)*8 +: 8];
                        s[319:256] = blk[63:0]; s[255:192] = blk[127:64];
                        s = ref_perm(s, 1'b0); offset += 16;
                        if (rem == 16) s[319:256] ^= 64'h1;
                    end else begin
                        for (int b = 0; b < rem; b++) r_cur[b*8 +: 8] = ct_bytes[(offset+b)*8 +: 8];
                        r_cur[rem*8 +: 8] ^= 8'h01;
                        s[319:256] = r_cur[63:0]; s[255:192] = r_cur[127:64];
                        offset += rem;
                    end
                end
            end
            pre_fin_state = s;
        end
    endtask

    task automatic check_eq320(input string name, input logic [319:0] got, input logic [319:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s\n  GOT: %080h\n  EXP: %080h", name, got, exp);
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

    task automatic check_eq1(input string name, input logic got, input logic exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic run_kat_finalize(
        input string        label,
        input logic [127:0] k,
        input logic [127:0] n,
        input int           ad_len,
        input int           pt_len,
        input bit           mutate_test
    );
        logic [511:0] ad_buf, pt_buf, ct_buf;
        logic [319:0] pre_enc_s, pre_dec_s, exp_post_s;
        logic [127:0] exp_tag, enc_tag, dec_tag;
        logic [319:0] enc_post_s, dec_post_s;
        int cyc;
        begin
            ad_buf = 512'h0; pt_buf = 512'h0;
            for (int i = 0; i < ad_len; i++) ad_buf[i*8 +: 8] = 8'(8'h10 + i);
            for (int i = 0; i < pt_len; i++) pt_buf[i*8 +: 8] = 8'(8'h80 + i);

            ref_aead_encrypt(k, n, ad_len, ad_buf, pt_len, pt_buf, ct_buf, pre_enc_s, exp_post_s, exp_tag);
            ref_aead_decrypt_state(k, n, ad_len, ad_buf, pt_len, ct_buf, pre_dec_s);

            // 1. Finalize Encryption state
            @(negedge clk);
            fin_state_in = pre_enc_s;
            fin_key      = k;
            fin_start    = 1'b1;
            @(posedge clk); #1;
            fin_start = 1'b0;
            if (mutate_test) begin
                fin_state_in = ~pre_enc_s;
                fin_key      = ~k;
            end
            check_eq1({label, " (busy_o)"}, fin_busy, 1'b1);
            cyc = 0;
            while (!fin_done && cyc < 25) begin @(posedge clk); #1; cyc++; end
            check_eq1({label, " (done_o)"}, fin_done, 1'b1);
            check_eq128({label, " (Enc Tag)"}, fin_tag_out, exp_tag);
            check_eq320({label, " (Enc PostState)"}, fin_final_state, exp_post_s);
            enc_tag    = fin_tag_out;
            enc_post_s = fin_final_state;

            // Check tag stability for 2 idle cycles
            repeat (2) @(posedge clk); #1;
            check_eq128({label, " (Tag Stable)"}, fin_tag_out, exp_tag);

            // 2. Finalize Decryption state & verify identical tag
            @(negedge clk);
            fin_state_in = pre_dec_s;
            fin_key      = k;
            fin_start    = 1'b1;
            @(posedge clk); #1;
            fin_start = 1'b0;
            cyc = 0;
            while (!fin_done && cyc < 25) begin @(posedge clk); #1; cyc++; end
            dec_tag    = fin_tag_out;
            dec_post_s = fin_final_state;
            check_eq128({label, " (Dec Tag == Enc Tag)"}, dec_tag, enc_tag);
            check_eq320({label, " (Dec PostState == Enc PostState)"}, dec_post_s, enc_post_s);
        end
    endtask

    logic [127:0] k_vec, n_vec;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_finalize (NIST SP 800-232)");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; fin_start = 1'b0;
        fin_state_in = 320'h0; fin_key = 128'h0;

        // 1. Reset behavior
        @(posedge clk); #1;
        check_eq1("Reset: busy_o == 0", fin_busy, 1'b0);
        check_eq1("Reset: done_o == 0", fin_done, 1'b0);
        check_eq128("Reset: tag_out_o == 0", fin_tag_out, 128'h0);
        check_eq320("Reset: final_state_o == 0", fin_final_state, 320'h0);

        @(negedge clk); rst_n = 1'b1;

        k_vec = 128'h00010203_04050607_08090a0b_0c0d0e0f;
        n_vec = 128'h10111213_14151617_18191a1b_1c1d1e1f;

        // Known-Answer & Enc/Dec Symmetry Tests
        run_kat_finalize("KAT1: Empty AD(0B), Empty PT(0B)",    k_vec, n_vec,  0,  0, 1'b1);
        run_kat_finalize("KAT2: AD(7B), Empty PT(0B)",          k_vec, n_vec,  7,  0, 1'b0);
        run_kat_finalize("KAT3: Empty AD(0B), PT(13B)",         k_vec, n_vec,  0, 13, 1'b0);
        run_kat_finalize("KAT4: AD(0B), Partial PT(5B)",        k_vec, n_vec,  0,  5, 1'b0);
        run_kat_finalize("KAT5: AD(0B), Exact 16B PT",          k_vec, n_vec,  0, 16, 1'b0);
        run_kat_finalize("KAT6: AD(0B), Multi-block PT(33B)",   k_vec, n_vec,  0, 33, 1'b0);
        run_kat_finalize("KAT7: AD(21B) + Multi-block PT(32B)", k_vec, n_vec, 21, 32, 1'b0);

        // Mid-operation reset
        @(negedge clk);
        fin_state_in = 320'hDEAD; fin_key = k_vec; fin_start = 1'b1;
        @(posedge clk); #1; fin_start = 1'b0;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Mid-op reset: busy_o == 0", fin_busy, 1'b0);
        check_eq128("Mid-op reset: tag_out_o == 0", fin_tag_out, 128'h0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_finalize FAILED");
        $finish;
    end

endmodule
