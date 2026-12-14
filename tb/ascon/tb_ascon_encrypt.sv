// ============================================================================
// File: tb_ascon_encrypt.sv
// Project: SecureCore-RV32I (Day 10 — Ascon-AEAD128 Plaintext Encryption TB)
// Description: Self-checking SystemVerilog unit testbench for ascon_encrypt.
//              Verifies all mandatory NIST SP 800-232 plaintext lengths
//              (0B, 1B, 7B, 15B, 16B, 17B, 31B, 32B, 33B, 47B, 48B),
//              input/output backpressure, p[8] counts, padding masking,
//              invalid length error, and mid-op reset against an independent
//              NIST SP 800-232 reference model.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_encrypt;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic         pt_empty;
    logic [319:0] initial_state;
    logic [127:0] pt_data;
    logic         pt_valid;
    logic         pt_ready;
    logic         pt_last;
    logic [4:0]   pt_byte_count;
    logic [127:0] ct_data;
    logic         ct_valid;
    logic         ct_ready;
    logic         ct_last;
    logic [4:0]   ct_byte_count;
    logic         busy;
    logic         done;
    logic         error;
    logic [319:0] result_state;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_encrypt u_dut (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .clear_i         (clear),
        .start_i         (start),
        .pt_empty_i      (pt_empty),
        .initial_state_i (initial_state),
        .pt_data_i       (pt_data),
        .pt_valid_i      (pt_valid),
        .pt_ready_o      (pt_ready),
        .pt_last_i       (pt_last),
        .pt_byte_count_i (pt_byte_count),
        .ct_data_o       (ct_data),
        .ct_valid_o      (ct_valid),
        .ct_ready_i      (ct_ready),
        .ct_last_o       (ct_last),
        .ct_byte_count_o (ct_byte_count),
        .busy_o          (busy),
        .done_o          (done),
        .error_o         (error),
        .result_state_o  (result_state)
    );

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model (Ascon-p[8] + PT Encrypt)
    // ========================================================================
    function automatic logic [63:0] ref_rotr(input logic [63:0] v, input int n);
        ref_rotr = (v >> n) | (v << (64 - n));
    endfunction

    function automatic logic [319:0] ref_round(input logic [319:0] s_in, input int r_idx);
        logic [63:0] x0, x1, x2, x3, x4;
        logic [63:0] t0, t1, t2, t3, t4;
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
        logic [127:0] blk;
        logic [127:0] rate_out;
        int offset;
        int rem;
        begin
            s        = s_init;
            ct_bytes = 512'h0;
            if (total_bytes == 0) begin
                s[319:256] = s[319:256] ^ 64'h0000_0000_0000_0001;
            end else begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = pt_bytes[(offset + b)*8 +: 8];
                        s[319:256] = s[319:256] ^ blk[63:0];
                        s[255:192] = s[255:192] ^ blk[127:64];
                        rate_out   = {s[255:192], s[319:256]};
                        for (int b = 0; b < 16; b++) ct_bytes[(offset + b)*8 +: 8] = rate_out[b*8 +: 8];
                        s = ref_perm8(s);
                        offset += 16;
                        if (rem == 16) begin
                            s[319:256] = s[319:256] ^ 64'h0000_0000_0000_0001;
                        end
                    end else begin
                        for (int b = 0; b < rem; b++) blk[b*8 +: 8] = pt_bytes[(offset + b)*8 +: 8];
                        blk[rem*8 +: 8] = 8'h01;
                        s[319:256] = s[319:256] ^ blk[63:0];
                        s[255:192] = s[255:192] ^ blk[127:64];
                        rate_out   = {s[255:192], s[319:256]};
                        for (int b = 0; b < rem; b++) ct_bytes[(offset + b)*8 +: 8] = rate_out[b*8 +: 8];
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

    task automatic run_enc_case(
        input string label,
        input logic [319:0] s_init,
        input int total_bytes,
        input int exp_perm8_cnt,
        input bit bp_test
    );
        logic [511:0] pt_buf;
        logic [511:0] exp_ct;
        logic [511:0] got_ct;
        logic [319:0] exp_s;
        logic [127:0] beat;
        logic [127:0] held_ct;
        int offset;
        int rem;
        int got_bytes;
        int perm_cnt;
        int cyc;
        begin
            pt_buf   = 512'h0;
            got_ct   = 512'h0;
            got_bytes = 0;
            perm_cnt = 0;
            for (int i = 0; i < total_bytes; i++) pt_buf[i*8 +: 8] = 8'(8'h30 + i);
            ref_encrypt(s_init, total_bytes, pt_buf, exp_ct, exp_s);

            @(negedge clk);
            initial_state = s_init;
            pt_empty      = (total_bytes == 0);
            pt_valid      = 1'b0;
            pt_last       = 1'b0;
            pt_byte_count = 5'd0;
            pt_data       = 128'h0;
            ct_ready      = 1'b1;
            start         = 1'b1;
            @(posedge clk); #1;
            start = 1'b0;

            if (total_bytes > 0) begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    beat = 128'h0;
                    for (int b = 0; b < (rem >= 16 ? 16 : rem); b++) begin
                        beat[b*8 +: 8] = pt_buf[(offset + b)*8 +: 8];
                    end

                    if (bp_test) repeat (2) @(posedge clk); // Input stall

                    while (!pt_ready) begin
                        if (u_dut.perm_done) perm_cnt++;
                        @(posedge clk); #1;
                    end
                    @(negedge clk);
                    pt_data       = beat;
                    pt_valid      = 1'b1;
                    pt_last       = (rem <= 16);
                    pt_byte_count = (rem >= 16) ? 5'd16 : rem[4:0];
                    ct_ready      = bp_test ? 1'b0 : 1'b1;
                    @(posedge clk); #1; // Accepted PT beat
                    @(negedge clk);
                    pt_valid = 1'b0;
                    pt_last  = 1'b0;

                    // Wait for CT valid
                    while (!ct_valid) begin
                        if (u_dut.perm_done) perm_cnt++;
                        @(posedge clk); #1;
                    end

                    if (bp_test) begin
                        // Hold ct_ready=0 for 2 cycles and verify ct_data stability
                        held_ct = ct_data;
                        repeat (2) begin
                            @(posedge clk); #1;
                            if (ct_data !== held_ct || !ct_valid) begin
                                $display("[FAIL] %s: CT unstable under backpressure", label);
                                err_cnt++;
                            end
                        end
                        @(negedge clk); ct_ready = 1'b1;
                    end

                    // Sample CT beat
                    for (int b = 0; b < int'(ct_byte_count); b++) begin
                        got_ct[(got_bytes + b)*8 +: 8] = ct_data[b*8 +: 8];
                    end
                    // Check unused upper bytes are strictly zero (no padding leak)
                    for (int b = int'(ct_byte_count); b < 16; b++) begin
                        if (ct_data[b*8 +: 8] !== 8'h00) begin
                            $display("[FAIL] %s: padding leak in CT byte %0d", label, b);
                            err_cnt++;
                        end
                    end
                    got_bytes += int'(ct_byte_count);
                    @(posedge clk); #1; // CT handshake completes
                    offset += (rem >= 16) ? 16 : rem;
                end
            end

            cyc = 0;
            while (!done && cyc < 100) begin
                if (u_dut.perm_done) perm_cnt++;
                if (total_bytes == 0 && ct_valid) begin
                    $display("[FAIL] %s: ct_valid asserted for empty PT", label);
                    err_cnt++;
                end
                @(posedge clk); #1;
                cyc++;
            end

            test_cnt++;
            if (got_bytes !== total_bytes) begin
                $display("[FAIL] %s (CT len): got=%0d exp=%0d", label, got_bytes, total_bytes);
                err_cnt++;
            end else begin
                $display("[PASS] %s (CT len=%0d)", label, got_bytes);
            end

            test_cnt++;
            if (perm_cnt !== exp_perm8_cnt) begin
                $display("[FAIL] %s (p[8] count): got=%0d exp=%0d", label, perm_cnt, exp_perm8_cnt);
                err_cnt++;
            end else begin
                $display("[PASS] %s (p[8] count=%0d)", label, perm_cnt);
            end

            check_eq1({label, " (done_o)"}, done, 1'b1);
            check_eq512({label, " (CT)"}, got_ct, exp_ct);
            check_eq320({label, " (State)"}, result_state, exp_s);
        end
    endtask

    logic [319:0] base_s;
    int cyc;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_encrypt (NIST SP 800-232)");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; start = 1'b0; pt_empty = 1'b0;
        initial_state = 320'h0; pt_data = 128'h0; pt_valid = 1'b0;
        pt_last = 1'b0; pt_byte_count = 5'd0; ct_ready = 1'b1;

        // 1. Reset behavior
        @(posedge clk); #1;
        check_eq1("Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Reset: done_o == 0", done, 1'b0);
        check_eq1("Reset: error_o == 0", error, 1'b0);
        check_eq1("Reset: pt_ready_o == 0", pt_ready, 1'b0);
        check_eq1("Reset: ct_valid_o == 0", ct_valid, 1'b0);
        check_eq320("Reset: result_state_o == 0", result_state, 320'h0);

        @(negedge clk); rst_n = 1'b1;
        base_s = 320'h1122334455667788_99aabbccddeeff00_0102030405060708_fedcba9876543210_8000000000000001;

        // 2-8. Mandatory NIST SP 800-232 plaintext lengths + p[8] counts
        run_enc_case("PT 0B (empty)",      base_s,  0, 0, 1'b0);
        run_enc_case("PT 1B (partial)",    base_s,  1, 0, 1'b0);
        run_enc_case("PT 7B (partial)",    base_s,  7, 0, 1'b0);
        run_enc_case("PT 15B (partial)",   base_s, 15, 0, 1'b0);
        run_enc_case("PT 16B (1 full)",    base_s, 16, 1, 1'b0);
        run_enc_case("PT 17B (1 full+1B)", base_s, 17, 1, 1'b0);
        run_enc_case("PT 31B (1 full+15B)",base_s, 31, 1, 1'b0);
        run_enc_case("PT 32B (2 full)",    base_s, 32, 2, 1'b0);
        run_enc_case("PT 33B (2 full+1B)", base_s, 33, 2, 1'b0);
        run_enc_case("PT 47B (2 full+15B)",base_s, 47, 2, 1'b0);
        run_enc_case("PT 48B (3 full)",    base_s, 48, 3, 1'b0);

        // 9-10. Input & Output Backpressure
        run_enc_case("Backpressure (23B)", base_s, 23, 1, 1'b1);

        // 13. Mid-operation reset
        @(negedge clk);
        initial_state = base_s; pt_empty = 1'b0; start = 1'b1;
        @(posedge clk); #1; start = 1'b0;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Mid-op reset: busy_o == 0", busy, 1'b0);
        check_eq320("Mid-op reset: result_state_o == 0", result_state, 320'h0);
        @(negedge clk); rst_n = 1'b1;

        // 14. Invalid pt_byte_count == 0 with pt_last == 1
        @(negedge clk);
        initial_state = base_s; pt_empty = 1'b0; start = 1'b1;
        @(posedge clk); #1; start = 1'b0;
        @(negedge clk);
        pt_valid = 1'b1; pt_last = 1'b1; pt_byte_count = 5'd0;
        @(posedge clk); #1;
        pt_valid = 1'b0; pt_last = 1'b0;
        check_eq1("Invalid last len=0: error_o == 1", error, 1'b1);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_encrypt FAILED");
        $finish;
    end

endmodule
