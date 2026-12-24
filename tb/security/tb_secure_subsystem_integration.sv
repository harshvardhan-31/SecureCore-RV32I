// ============================================================================
// File: tb_secure_subsystem_integration.sv
// Project: SecureCore-RV32I (Day 20 — Security Subsystem Integration Testbench)
// Description: End-to-end integration testbench exercising the real RTL
//              secure_subsystem_top (key_access_controller + key_manager +
//              nonce_manager + full NIST SP 800-232 Ascon-AEAD128 pipeline).
// ============================================================================

`timescale 1ns / 1ps

module tb_secure_subsystem_integration;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    initial begin
        #500000;
        $display("[FAIL] Watchdog timeout!");
        $fatal(1, "tb_secure_subsystem_integration timeout");
    end

    // ------------------------------------------------------------------------
    // Instance 1: Production Width Top-Level (NM_CTR_WIDTH=64)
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

    // Concurrent invariants on u_top
    always @(posedge clk) begin
        if (rst_n) begin
            if (done && error) begin
                $display("[FAIL] Invariant: done and error simultaneously high!");
                err_cnt++;
            end
            if (c_is_dec && msg_out_valid && !auth_ok) begin
                $display("[FAIL] Invariant: plaintext released before auth_success!");
                err_cnt++;
            end
        end
    end

    // ------------------------------------------------------------------------
    // Independent NIST SP 800-232 Reference Model (for crypto cross-check)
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

    task automatic ref_aead128(
        input  logic [127:0] k,
        input  logic [127:0] n,
        input  int           ad_len,
        input  logic [511:0] ad_b,
        input  int           pt_len,
        input  logic [511:0] pt_b,
        output logic [511:0] ct_b,
        output logic [127:0] tag_o
    );
        logic [63:0] s0, s1, s2, s3, s4, k0, k1, b0, b1;
        int pos, rem, i;
        k0 = k[63:0]; k1 = k[127:64];
        s0 = 64'h0000_1000_808C_0001;
        s1 = k0; s2 = k1; s3 = n[63:0]; s4 = n[127:64];
        ref_perm(s0, s1, s2, s3, s4, 12);
        s3 ^= k0; s4 ^= k1;

        if (ad_len > 0) begin
            pos = 0;
            while (pos + 16 <= ad_len) begin
                b0 = 64'h0; b1 = 64'h0;
                for (i = 0; i < 8; i = i + 1) begin
                    b0[i*8 +: 8] = ad_b[(pos+i)*8 +: 8];
                    b1[i*8 +: 8] = ad_b[(pos+8+i)*8 +: 8];
                end
                s0 ^= b0; s1 ^= b1;
                ref_perm(s0, s1, s2, s3, s4, 8);
                pos += 16;
            end
            rem = ad_len - pos;
            b0 = 64'h0; b1 = 64'h0;
            for (i = 0; i < rem; i = i + 1) begin
                if (i < 8) b0[i*8 +: 8]     = ad_b[(pos+i)*8 +: 8];
                else       b1[(i-8)*8 +: 8] = ad_b[(pos+i)*8 +: 8];
            end
            if (rem < 8) b0[rem*8 +: 8] = 8'h01; else b1[(rem-8)*8 +: 8] = 8'h01;
            s0 ^= b0; s1 ^= b1;
            ref_perm(s0, s1, s2, s3, s4, 8);
        end
        s4 ^= 64'h8000_0000_0000_0000;

        ct_b = 512'h0;
        pos  = 0;
        while (pos + 16 <= pt_len) begin
            b0 = 64'h0; b1 = 64'h0;
            for (i = 0; i < 8; i = i + 1) begin
                b0[i*8 +: 8] = pt_b[(pos+i)*8 +: 8];
                b1[i*8 +: 8] = pt_b[(pos+8+i)*8 +: 8];
            end
            s0 ^= b0; s1 ^= b1;
            for (i = 0; i < 8; i = i + 1) begin
                ct_b[(pos+i)*8 +: 8]   = s0[i*8 +: 8];
                ct_b[(pos+8+i)*8 +: 8] = s1[i*8 +: 8];
            end
            ref_perm(s0, s1, s2, s3, s4, 8);
            pos += 16;
        end
        rem = pt_len - pos;
        b0 = 64'h0; b1 = 64'h0;
        for (i = 0; i < rem; i = i + 1) begin
            if (i < 8) b0[i*8 +: 8]     = pt_b[(pos+i)*8 +: 8];
            else       b1[(i-8)*8 +: 8] = pt_b[(pos+i)*8 +: 8];
        end
        if (rem < 8) b0[rem*8 +: 8] = 8'h01; else b1[(rem-8)*8 +: 8] = 8'h01;
        s0 ^= b0; s1 ^= b1;
        for (i = 0; i < rem; i = i + 1) begin
            if (i < 8) ct_b[(pos+i)*8 +: 8] = s0[i*8 +: 8];
            else       ct_b[(pos+i)*8 +: 8] = s1[(i-8)*8 +: 8];
        end
        s2 ^= k0; s3 ^= k1;
        ref_perm(s0, s1, s2, s3, s4, 12);
        tag_o = {s4 ^ k1, s3 ^ k0};
    endtask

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

    task automatic check_eq128(input string name, input logic [127:0] got, input logic [127:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%032h exp=%032h", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_top();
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
        persist_valid = 1'b0;
        evt_clear     = 1'b0;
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
        output logic [511:0] msg_out_b,
        output int           msg_out_len,
        output logic [127:0] out_nonce,
        output logic [127:0] out_tag,
        output logic         got_err,
        output logic         got_aok,
        output logic         got_afail
    );
        int g = 0;
        int ad_beats, msg_beats, b, i, nbytes;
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

        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;

        ad_beats  = (ad_len + 15) / 16;
        msg_beats = (msg_len + 15) / 16;
        b = 0;
        // Drive AD + Message + Collect outputs until done or error
        begin : run_loop
            int ad_idx, m_idx;
            bit ad_sent, m_sent;
            ad_idx  = 0;
            m_idx   = 0;
            ad_sent = 1'b0;
            m_sent  = 1'b0;

            while (!done && !error && g < 600) begin
                @(posedge clk); #1;
                if (alloc_nonce_valid) out_nonce = alloc_nonce;
                if (msg_out_valid && msg_out_ready) begin
                    for (i = 0; i < msg_out_bytes; i = i + 1)
                        msg_out_b[(msg_out_len + i)*8 +: 8] = msg_out_data[i*8 +: 8];
                    msg_out_len += msg_out_bytes;
                end

                // Feed AD when ad_ready
                if (ad_len > 0 && ad_idx < ad_beats && ad_ready && !ad_valid) begin
                    nbytes = ((ad_idx + 1)*16 <= ad_len) ? 16 : (ad_len - ad_idx*16);
                    blk = 128'h0;
                    for (i = 0; i < nbytes; i = i + 1) blk[i*8 +: 8] = ad_b[(ad_idx*16+i)*8 +: 8];
                    @(negedge clk);
                    ad_data  = blk;
                    ad_bytes = nbytes[4:0];
                    ad_last  = (ad_idx == ad_beats - 1);
                    ad_valid = 1'b1;
                    ad_idx++;
                end else if (ad_valid) begin
                    @(negedge clk); ad_valid = 1'b0; ad_last = 1'b0;
                end

                // Feed Message when msg_in_ready
                if (msg_len > 0 && m_idx < msg_beats && msg_in_ready && !msg_in_valid) begin
                    nbytes = ((m_idx + 1)*16 <= msg_len) ? 16 : (msg_len - m_idx*16);
                    blk = 128'h0;
                    for (i = 0; i < nbytes; i = i + 1) blk[i*8 +: 8] = msg_in_b[(m_idx*16+i)*8 +: 8];
                    @(negedge clk);
                    msg_in_data  = blk;
                    msg_in_bytes = nbytes[4:0];
                    msg_in_last  = (m_idx == msg_beats - 1);
                    msg_in_valid = 1'b1;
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
        if (g >= 600) begin
            $display("[FAIL] exec_crypto timeout");
            err_cnt++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic         den, ge, aok, afail;
        logic [127:0] k1, k2, n0, n1, t0, t1, ref_tag;
        logic [511:0] ad_b, pt_b, ct_b, rec_pt, ref_ct;
        int           ct_len, pt_len, i;

        k1 = 128'h0F0E0D0C_0B0A0908_07060504_03020100;
        k2 = 128'hA5A5A5A5_5A5A5A5A_11223344_55667788;
        ad_b = 512'h0; pt_b = 512'h0;
        for (i = 0; i < 25; i = i + 1) pt_b[i*8 +: 8] = 8'h41 + i[7:0];
        for (i = 0; i < 11; i = i + 1) ad_b[i*8 +: 8] = 8'h30 + i[7:0];

        $display("=================================================================");
        $display("Starting Integration Test: tb_secure_subsystem_integration");
        $display("=================================================================");
        reset_top();

        // 1. Initial state & encryption before key load
        check_eq1("Reset: busy==0", busy, 1'b0);
        check_eq1("Reset: key_valid==0", (key_valid == 8'h0), 1'b1);
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 11, ad_b, 25, pt_b,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        check_eq1("NoKey: encryption rejected", ge, 1'b1);
        check_eq1("NoKey: no nonce allocated", alloc_nonce_valid, 1'b0);

        // 2. Unauthorized key load denied
        exec_cmd(3'd0, 3'd0, 2'd1, 2'b11, 1'b1, k1, den);
        check_eq1("Adversarial: CPU key load denied", den, 1'b1);
        check_eq1("Adversarial: key_valid still 0", (key_valid == 8'h0), 1'b1);

        // 3. Authorized key load (slot 0)
        exec_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k1, den);
        check_eq1("Functional: admin key load granted", den, 1'b0);
        check_eq1("Functional: key_valid[0]==1", key_valid[0], 1'b1);
        check_eq1("Functional: key_epoch==1", (key_epoch == 32'd1), 1'b1);

        // 4. Unauthorized encryption (UNTRUSTED priv) -> rejected, no nonce
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b00, 1'b1, 128'h0, 128'h0, 11, ad_b, 25, pt_b,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        check_eq1("Adversarial: untrusted enc rejected", ge, 1'b1);

        // 5. Authorized Encryption #1 (AD=11B, PT=25B) + NIST Reference Cross-Check
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 11, ad_b, 25, pt_b,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        ref_aead128(k1, n0, 11, ad_b, 25, pt_b, ref_ct, ref_tag);
        check_eq1("Enc #1: no error", ge, 1'b0);
        check_eq1("Enc #1: ct_len==25", (ct_len == 25), 1'b1);
        check_eq1("Enc #1: CT matches NIST SP 800-232 ref", (ct_b[199:0] === ref_ct[199:0]), 1'b1);
        check_eq128("Enc #1: Tag matches NIST SP 800-232 ref", t0, ref_tag);

        // 6. Authorized Decryption #1 (valid tag) -> releases 25B plaintext
        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0, 11, ad_b, 25, ct_b,
                    rec_pt, pt_len, n1, t1, ge, aok, afail);
        check_eq1("Dec #1 (valid): no error", ge, 1'b0);
        check_eq1("Dec #1 (valid): auth_success==1", aok, 1'b1);
        check_eq1("Dec #1 (valid): auth_failure==0", afail, 1'b0);
        check_eq1("Dec #1 (valid): PT len==25", (pt_len == 25), 1'b1);
        check_eq1("Dec #1 (valid): PT matches original", (rec_pt[199:0] === pt_b[199:0]), 1'b1);

        // 7. Authorized Encryption #2 (same key -> distinct nonce n1 != n0)
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 11, ad_b, 25, pt_b,
                    ct_b, ct_len, n1, t1, ge, aok, afail);
        check_eq1("Enc #2: no error", ge, 1'b0);
        check_eq1("Enc #2: distinct nonce (n1 != n0)", (n1 !== n0), 1'b1);

        // 8. Tampered-Tag Decryption -> auth_failure==1, 0 bytes released
        exec_crypto(1'b1, 3'd0, 2'd1, 2'b01, 1'b1, n0, t0 ^ 128'h1, 11, ad_b, 25, ct_b,
                    rec_pt, pt_len, n1, t1, ge, aok, afail);
        check_eq1("Dec (tamper tag): auth_success==0", aok, 1'b0);
        check_eq1("Dec (tamper tag): auth_failure==1", afail, 1'b1);
        check_eq1("Dec (tamper tag): 0 bytes released", (pt_len == 0), 1'b1);

        // 9. Key replacement (k2) -> epoch==2 + clean round-trip
        exec_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k2, den);
        check_eq1("Rekey: granted", den, 1'b0);
        check_eq1("Rekey: key_epoch==2", (key_epoch == 32'd2), 1'b1);
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 0, ad_b, 16, pt_b,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        ref_aead128(k2, n0, 0, ad_b, 16, pt_b, ref_ct, ref_tag);
        check_eq128("Rekey Enc: Tag matches ref", t0, ref_tag);

        // 10. Authorized invalidation -> encryption blocked
        exec_cmd(3'd2, 3'd0, 2'd0, 2'b11, 1'b1, 128'h0, den);
        check_eq1("Inval: granted", den, 1'b0);
        check_eq1("Inval: key_valid[0]==0", key_valid[0], 1'b0);
        exec_crypto(1'b0, 3'd0, 2'd1, 2'b01, 1'b1, 128'h0, 128'h0, 0, ad_b, 16, pt_b,
                    ct_b, ct_len, n0, t0, ge, aok, afail);
        check_eq1("Post-inval: encryption rejected", ge, 1'b1);

        // 11. Mid-operation reset during encryption
        exec_cmd(3'd0, 3'd0, 2'd0, 2'b11, 1'b1, k1, den);
        @(negedge clk);
        c_is_dec = 1'b0; c_kid = 3'd0; c_rid = 2'd1; c_priv = 2'b01; c_hw_auth = 1'b1;
        c_ad_empty = 1'b1; c_msg_empty = 1'b1; c_req_valid = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); c_req_valid = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-Enc: busy==0", busy, 1'b0);
        check_eq1("Reset mid-Enc: done==0", done, 1'b0);
        check_eq1("Reset mid-Enc: msg_out_valid==0", msg_out_valid, 1'b0);
        check_eq1("Reset mid-Enc: tag_valid==0", tag_valid, 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_secure_subsystem_integration failed");
        $finish;
    end

endmodule
