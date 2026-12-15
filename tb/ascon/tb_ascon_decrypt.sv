// ============================================================================
// File: tb_ascon_decrypt.sv
// Project: SecureCore-RV32I (Day 11 — Ascon-AEAD128 Ciphertext Decryption TB)
// Description: Self-checking SystemVerilog unit testbench for ascon_decrypt.
//              Verifies all mandatory NIST SP 800-232 lengths (0B..48B),
//              p[8] invocation counts, backpressure, quarantine discard,
//              auth_pt_valid_o == 0 invariant, mid-op reset, and invalid len
//              against an independent NIST SP 800-232 reference model.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_decrypt;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic         ct_empty;
    logic [319:0] initial_state;
    logic [127:0] ct_data;
    logic         ct_valid;
    logic         ct_ready;
    logic         ct_last;
    logic [4:0]   ct_byte_count;
    logic         prov_release_en;
    logic         quarantine_discard;
    logic [127:0] prov_pt_data;
    logic         prov_pt_valid;
    logic         prov_pt_ready;
    logic         prov_pt_last;
    logic [4:0]   prov_pt_byte_count;
    logic         auth_pt_valid;
    logic         quarantine_overflow;
    logic         busy;
    logic         done;
    logic         error;
    logic [319:0] result_state;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_decrypt #(.STAGING_DEPTH(8)) u_dut (
        .clk_i                 (clk),
        .rst_ni                (rst_n),
        .clear_i               (clear),
        .start_i               (start),
        .ct_empty_i            (ct_empty),
        .initial_state_i       (initial_state),
        .ct_data_i             (ct_data),
        .ct_valid_i            (ct_valid),
        .ct_ready_o            (ct_ready),
        .ct_last_i             (ct_last),
        .ct_byte_count_i       (ct_byte_count),
        .prov_release_en_i     (prov_release_en),
        .quarantine_discard_i  (quarantine_discard),
        .prov_pt_data_o        (prov_pt_data),
        .prov_pt_valid_o       (prov_pt_valid),
        .prov_pt_ready_i       (prov_pt_ready),
        .prov_pt_last_o        (prov_pt_last),
        .prov_pt_byte_count_o  (prov_pt_byte_count),
        .auth_pt_valid_o       (auth_pt_valid),
        .quarantine_overflow_o (quarantine_overflow),
        .busy_o                (busy),
        .done_o                (done),
        .error_o               (error),
        .result_state_o        (result_state)
    );

    // Continuous security invariant: auth_pt_valid_o must NEVER assert on Day 11
    always @(posedge clk) begin
        if (rst_n && auth_pt_valid !== 1'b0) begin
            $display("[FAIL] Security invariant violated: auth_pt_valid_o asserted!");
            err_cnt++;
        end
    end

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model (Encrypt + Decrypt)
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

    function automatic logic [319:0] ref_perm8(input logic [319:0] s_in);
        logic [319:0] s;
        begin
            s = s_in;
            for (int r = 4; r < 12; r++) s = ref_round(s, r);
            ref_perm8 = s;
        end
    endfunction

    task automatic ref_encrypt(
        input  logic [319:0] s_init,
        input  int           total_bytes,
        input  logic [511:0] pt_bytes,
        output logic [511:0] ct_bytes,
        output logic [319:0] s_final
    );
        logic [319:0] s;
        logic [127:0] blk, rate_out;
        int offset, rem;
        begin
            s = s_init; ct_bytes = 512'h0;
            if (total_bytes == 0) begin
                s[319:256] = s[319:256] ^ 64'h1;
            end else begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = pt_bytes[(offset+b)*8 +: 8];
                        s[319:256] ^= blk[63:0]; s[255:192] ^= blk[127:64];
                        rate_out = {s[255:192], s[319:256]};
                        for (int b = 0; b < 16; b++) ct_bytes[(offset+b)*8 +: 8] = rate_out[b*8 +: 8];
                        s = ref_perm8(s);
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
            s_final = s;
        end
    endtask

    task automatic ref_decrypt(
        input  logic [319:0] s_init,
        input  int           total_bytes,
        input  logic [511:0] ct_bytes,
        output logic [511:0] pt_bytes,
        output logic [319:0] s_final
    );
        logic [319:0] s;
        logic [127:0] c_blk, r_cur, p_blk;
        int offset, rem;
        begin
            s = s_init; pt_bytes = 512'h0;
            if (total_bytes == 0) begin
                s[319:256] ^= 64'h1;
            end else begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    r_cur = {s[255:192], s[319:256]};
                    c_blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) c_blk[b*8 +: 8] = ct_bytes[(offset+b)*8 +: 8];
                        p_blk = r_cur ^ c_blk;
                        for (int b = 0; b < 16; b++) pt_bytes[(offset+b)*8 +: 8] = p_blk[b*8 +: 8];
                        s[319:256] = c_blk[63:0];
                        s[255:192] = c_blk[127:64];
                        s = ref_perm8(s);
                        offset += 16;
                        if (rem == 16) s[319:256] ^= 64'h1;
                    end else begin
                        for (int b = 0; b < rem; b++) begin
                            c_blk[b*8 +: 8] = ct_bytes[(offset+b)*8 +: 8];
                            pt_bytes[(offset+b)*8 +: 8] = r_cur[b*8 +: 8] ^ c_blk[b*8 +: 8];
                            r_cur[b*8 +: 8] = c_blk[b*8 +: 8];
                        end
                        r_cur[rem*8 +: 8] ^= 8'h01;
                        s[319:256] = r_cur[63:0];
                        s[255:192] = r_cur[127:64];
                        offset += rem;
                    end
                end
            end
            s_final = s;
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

    task automatic check_eq512(input string name, input logic [511:0] got, input logic [511:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s\n  GOT: %0128h\n  EXP: %0128h", name, got, exp);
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

    task automatic run_dec_case(
        input string label,
        input logic [319:0] s_init,
        input int total_bytes,
        input int exp_perm8_cnt,
        input bit bp_test,
        input bit discard_test
    );
        logic [511:0] orig_pt, ct_buf, exp_pt, got_pt;
        logic [319:0] exp_enc_s, exp_dec_s;
        logic [127:0] beat, held_pt;
        int offset, rem, got_bytes, perm_cnt, cyc;
        begin
            orig_pt = 512'h0; got_pt = 512'h0; got_bytes = 0; perm_cnt = 0;
            for (int i = 0; i < total_bytes; i++) orig_pt[i*8 +: 8] = 8'(8'h41 + i);

            // Generate ciphertext via independent ref_encrypt, then verify via independent ref_decrypt
            ref_encrypt(s_init, total_bytes, orig_pt, ct_buf, exp_enc_s);
            ref_decrypt(s_init, total_bytes, ct_buf, exp_pt, exp_dec_s);

            @(negedge clk);
            initial_state      = s_init;
            ct_empty           = (total_bytes == 0);
            ct_valid           = 1'b0;
            ct_last            = 1'b0;
            ct_byte_count      = 5'd0;
            ct_data            = 128'h0;
            prov_release_en    = 1'b0; // Keep quarantined during decrypt!
            prov_pt_ready      = 1'b0;
            quarantine_discard = 1'b0;
            start              = 1'b1;
            @(posedge clk); #1;
            start = 1'b0;

            if (total_bytes > 0) begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    beat = 128'h0;
                    for (int b = 0; b < (rem >= 16 ? 16 : rem); b++) begin
                        beat[b*8 +: 8] = ct_buf[(offset+b)*8 +: 8];
                    end
                    if (bp_test) repeat (2) @(posedge clk);
                    while (!ct_ready) begin
                        if (u_dut.perm_done) perm_cnt++;
                        @(posedge clk); #1;
                    end
                    @(negedge clk);
                    ct_data       = beat;
                    ct_valid      = 1'b1;
                    ct_last       = (rem <= 16);
                    ct_byte_count = (rem >= 16) ? 5'd16 : rem[4:0];
                    @(posedge clk); #1;
                    @(negedge clk);
                    ct_valid = 1'b0; ct_last = 1'b0;
                    offset  += (rem >= 16) ? 16 : rem;
                end
            end

            cyc = 0;
            while (!done && cyc < 100) begin
                if (u_dut.perm_done) perm_cnt++;
                // Ensure prov_pt_valid stays 0 while prov_release_en == 0
                if (prov_pt_valid !== 1'b0) begin
                    $display("[FAIL] %s: unauthenticated PT leaked while quarantined!", label);
                    err_cnt++;
                end
                @(posedge clk); #1;
                cyc++;
            end

            test_cnt++;
            if (perm_cnt !== exp_perm8_cnt) begin
                $display("[FAIL] %s (p[8] count): got=%0d exp=%0d", label, perm_cnt, exp_perm8_cnt);
                err_cnt++;
            end else begin
                $display("[PASS] %s (p[8] count=%0d)", label, perm_cnt);
            end

            check_eq1({label, " (done_o)"}, done, 1'b1);
            check_eq320({label, " (State)"}, result_state, exp_dec_s);
            check_eq320({label, " (Enc==Dec State)"}, result_state, exp_enc_s);

            if (discard_test) begin
                @(negedge clk); quarantine_discard = 1'b1;
                @(posedge clk); #1;
                @(negedge clk); quarantine_discard = 1'b0; prov_release_en = 1'b1; prov_pt_ready = 1'b1;
                @(posedge clk); #1;
                check_eq1({label, " (Quarantine wiped)"}, prov_pt_valid, 1'b0);
            end else if (total_bytes > 0) begin
                // Drain provisional FIFO and verify recovered plaintext
                @(negedge clk); prov_release_en = 1'b1; prov_pt_ready = bp_test ? 1'b0 : 1'b1;
                #1;
                if (bp_test) begin
                    held_pt = prov_pt_data;
                    repeat (2) begin
                        @(posedge clk); #1;
                        if (prov_pt_data !== held_pt || !prov_pt_valid) begin
                            $display("[FAIL] %s: prov_pt unstable under backpressure", label);
                            err_cnt++;
                        end
                    end
                    @(negedge clk); prov_pt_ready = 1'b1;
                end
                while (prov_pt_valid) begin
                    for (int b = 0; b < int'(prov_pt_byte_count); b++) begin
                        got_pt[(got_bytes + b)*8 +: 8] = prov_pt_data[b*8 +: 8];
                    end
                    for (int b = int'(prov_pt_byte_count); b < 16; b++) begin
                        if (prov_pt_data[b*8 +: 8] !== 8'h00) begin
                            $display("[FAIL] %s: padding leak in PT byte %0d", label, b);
                            err_cnt++;
                        end
                    end
                    got_bytes += int'(prov_pt_byte_count);
                    @(posedge clk); #1;
                end
                check_eq512({label, " (Recovered PT == Orig PT)"}, got_pt, orig_pt);
            end
            @(negedge clk); prov_release_en = 1'b0;
        end
    endtask

    logic [319:0] base_s;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_decrypt (NIST SP 800-232)");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; start = 1'b0; ct_empty = 1'b0;
        initial_state = 320'h0; ct_data = 128'h0; ct_valid = 1'b0;
        ct_last = 1'b0; ct_byte_count = 5'd0;
        prov_release_en = 1'b0; quarantine_discard = 1'b0; prov_pt_ready = 1'b0;

        // 1. Reset behavior
        @(posedge clk); #1;
        check_eq1("Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Reset: done_o == 0", done, 1'b0);
        check_eq1("Reset: error_o == 0", error, 1'b0);
        check_eq1("Reset: auth_pt_valid_o == 0", auth_pt_valid, 1'b0);
        check_eq1("Reset: prov_pt_valid_o == 0", prov_pt_valid, 1'b0);
        check_eq320("Reset: result_state_o == 0", result_state, 320'h0);

        @(negedge clk); rst_n = 1'b1;
        base_s = 320'h1122334455667788_99aabbccddeeff00_0102030405060708_fedcba9876543210_8000000000000001;

        // 2-8. Mandatory lengths + p[8] counts + round-trip PT match
        run_dec_case("CT 0B (empty)",       base_s,  0, 0, 1'b0, 1'b0);
        run_dec_case("CT 1B (partial)",     base_s,  1, 0, 1'b0, 1'b0);
        run_dec_case("CT 7B (partial)",     base_s,  7, 0, 1'b0, 1'b0);
        run_dec_case("CT 15B (partial)",    base_s, 15, 0, 1'b0, 1'b0);
        run_dec_case("CT 16B (1 full)",     base_s, 16, 1, 1'b0, 1'b0);
        run_dec_case("CT 17B (1 full+1B)",  base_s, 17, 1, 1'b0, 1'b0);
        run_dec_case("CT 31B (1 full+15B)", base_s, 31, 1, 1'b0, 1'b0);
        run_dec_case("CT 32B (2 full)",     base_s, 32, 2, 1'b0, 1'b0);
        run_dec_case("CT 33B (2 full+1B)",  base_s, 33, 2, 1'b0, 1'b0);
        run_dec_case("CT 47B (2 full+15B)", base_s, 47, 2, 1'b0, 1'b0);
        run_dec_case("CT 48B (3 full)",     base_s, 48, 3, 1'b0, 1'b0);

        // 9-10. Input & Output Backpressure
        run_dec_case("Backpressure (23B)",  base_s, 23, 1, 1'b1, 1'b0);

        // 16. Quarantine discard (simulates Day 13 AUTH_FAIL)
        run_dec_case("Quarantine Discard (19B)", base_s, 19, 1, 1'b0, 1'b1);

        // 12. Mid-op reset
        @(negedge clk);
        initial_state = base_s; ct_empty = 1'b0; start = 1'b1;
        @(posedge clk); #1; start = 1'b0;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Mid-op reset: busy_o == 0", busy, 1'b0);
        check_eq320("Mid-op reset: result_state_o == 0", result_state, 320'h0);
        @(negedge clk); rst_n = 1'b1;

        // Invalid last byte count = 0
        @(negedge clk);
        initial_state = base_s; ct_empty = 1'b0; start = 1'b1;
        @(posedge clk); #1; start = 1'b0;
        @(negedge clk);
        ct_valid = 1'b1; ct_last = 1'b1; ct_byte_count = 5'd0;
        @(posedge clk); #1;
        ct_valid = 1'b0; ct_last = 1'b0;
        check_eq1("Invalid last len=0: error_o == 1", error, 1'b1);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_decrypt FAILED");
        $finish;
    end

endmodule
