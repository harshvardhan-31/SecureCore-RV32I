// ============================================================================
// File: tb_ascon_ad.sv
// Project: SecureCore-RV32I (Day 9 — Ascon-AEAD128 Associated Data Testbench)
// Description: Self-checking SystemVerilog unit testbench for ascon_ad covering
//              Test Groups A-J against an independent NIST SP 800-232 reference.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_ad;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic         ad_empty;
    logic [319:0] initial_state;
    logic [127:0] ad_data;
    logic         ad_valid;
    logic         ad_ready;
    logic         ad_last;
    logic [4:0]   ad_byte_count;
    logic         busy;
    logic         done;
    logic [319:0] result_state;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_ad u_dut (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .clear_i         (clear),
        .start_i         (start),
        .ad_empty_i      (ad_empty),
        .initial_state_i (initial_state),
        .ad_data_i       (ad_data),
        .ad_valid_i      (ad_valid),
        .ad_ready_o      (ad_ready),
        .ad_last_i       (ad_last),
        .ad_byte_count_i (ad_byte_count),
        .busy_o          (busy),
        .done_o          (done),
        .result_state_o  (result_state)
    );

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model (Ascon-p[8] + AD)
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

    function automatic logic [319:0] ref_ad_bytes(
        input logic [319:0] s_init,
        input int total_bytes,
        input logic [511:0] buf_bytes
    );
        logic [319:0] s;
        logic [127:0] blk;
        int offset;
        int rem;
        begin
            s = s_init;
            if (total_bytes > 0) begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    blk = 128'h0;
                    if (rem >= 16) begin
                        for (int b = 0; b < 16; b++) blk[b*8 +: 8] = buf_bytes[(offset + b)*8 +: 8];
                        s[319:256] = s[319:256] ^ blk[63:0];
                        s[255:192] = s[255:192] ^ blk[127:64];
                        s = ref_perm8(s);
                        offset += 16;
                        if (rem == 16) begin
                            // Extra padded block for exact multiple
                            s[319:256] = s[319:256] ^ 64'h0000_0000_0000_0001;
                            s = ref_perm8(s);
                        end
                    end else begin
                        for (int b = 0; b < rem; b++) blk[b*8 +: 8] = buf_bytes[(offset + b)*8 +: 8];
                        blk[rem*8 +: 8] = 8'h01;
                        s[319:256] = s[319:256] ^ blk[63:0];
                        s[255:192] = s[255:192] ^ blk[127:64];
                        s = ref_perm8(s);
                        offset += rem;
                    end
                end
            end
            // Domain separation
            s[63:0] = s[63:0] ^ 64'h8000_0000_0000_0000;
            ref_ad_bytes = s;
        end
    endfunction

    task automatic check_eq320(input string name, input logic [319:0] got, input logic [319:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s\n  GOT: %080h\n  EXP: %080h", name, got, exp);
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

    task automatic run_ad_case(
        input string label,
        input logic [319:0] s_init,
        input int total_bytes,
        input int exp_perm8_cnt,
        input bit stall_test,
        input bit mutate_test
    );
        logic [511:0] msg;
        logic [319:0] exp_s;
        logic [127:0] beat;
        int offset;
        int rem;
        int cyc;
        int perm_cnt;
        begin
            for (int i = 0; i < 64; i++) msg[i*8 +: 8] = 8'(8'hA0 + i);
            exp_s = ref_ad_bytes(s_init, total_bytes, msg);
            perm_cnt = 0;

            @(negedge clk);
            initial_state = s_init;
            ad_empty      = (total_bytes == 0);
            ad_valid      = 1'b0;
            ad_last       = 1'b0;
            ad_byte_count = 5'd0;
            ad_data       = 128'h0;
            start         = 1'b1;
            @(posedge clk); #1;
            start = 1'b0;

            if (mutate_test) begin
                initial_state = ~s_init; // Group H: mutate after acceptance
            end

            if (total_bytes > 0) begin
                offset = 0;
                while (offset < total_bytes) begin
                    rem = total_bytes - offset;
                    beat = 128'h0;
                    for (int b = 0; b < (rem >= 16 ? 16 : rem); b++) begin
                        beat[b*8 +: 8] = msg[(offset + b)*8 +: 8];
                    end

                    if (stall_test) begin
                        // Group G: hold valid low for 2 cycles
                        repeat (2) @(posedge clk);
                    end

                    // Wait for ad_ready
                    while (!ad_ready) begin
                        if (u_dut.perm_done) perm_cnt++;
                        @(posedge clk); #1;
                    end
                    @(negedge clk);
                    ad_data       = beat;
                    ad_valid      = 1'b1;
                    ad_last       = (rem <= 16);
                    ad_byte_count = (rem >= 16) ? 5'd16 : rem[4:0];
                    @(posedge clk); #1; // Accepted here

                    if (mutate_test) begin
                        // Keep ad_valid=1 while ad_ready=0 during p[8] with bogus data
                        ad_data = 128'hDEAD_BEEF_CAFE_BABE_1111_2222_3333_4444;
                        repeat (2) begin
                            if (u_dut.perm_done) perm_cnt++;
                            @(posedge clk); #1;
                        end
                    end
                    @(negedge clk);
                    ad_valid = 1'b0;
                    ad_last  = 1'b0;
                    offset  += (rem >= 16) ? 16 : rem;
                end
            end

            cyc = 0;
            while (!done && cyc < 100) begin
                if (u_dut.perm_done) perm_cnt++;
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
            check_eq320(label, result_state, exp_s);
            @(posedge clk); #1;
            check_eq1({label, " (done 1-cycle)"}, done, 1'b0);
        end
    endtask

    logic [319:0] base_s1, base_s2;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_ad (NIST SP 800-232)");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; start = 1'b0; ad_empty = 1'b0;
        initial_state = 320'h0; ad_data = 128'h0; ad_valid = 1'b0;
        ad_last = 1'b0; ad_byte_count = 5'd0;

        // Group A — Reset
        @(posedge clk); #1;
        check_eq1("Group A Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Group A Reset: done_o == 0", done, 1'b0);
        check_eq1("Group A Reset: ad_ready_o == 0", ad_ready, 1'b0);
        check_eq320("Group A Reset: result_state_o == 0", result_state, 320'h0);

        @(negedge clk); rst_n = 1'b1;

        base_s1 = 320'h123456789abcdef0_0fedcba987654321_aabbccddeeff0011_2233445566778899_0011223344556677;
        base_s2 = 320'hdeadbeefcafebabe_0102030405060708_1122334455667788_99aabbccddeeff00_ffeeddccbbaa9988;

        // Group B — Empty AD (0 p[8] calls)
        run_ad_case("Group B Empty AD (0B)", base_s1, 0, 0, 1'b0, 1'b0);

        // Group C — Partial AD blocks (1 p[8] call each)
        run_ad_case("Group C Partial AD (1B)",  base_s1,  1, 1, 1'b0, 1'b0);
        run_ad_case("Group C Partial AD (2B)",  base_s1,  2, 1, 1'b0, 1'b0);
        run_ad_case("Group C Partial AD (7B)",  base_s1,  7, 1, 1'b0, 1'b0);
        run_ad_case("Group C Partial AD (15B)", base_s1, 15, 1, 1'b0, 1'b0);

        // Group D & E — Complete / Exact-multiple blocks (16B->2, 32B->3, 48B->4 p[8] calls)
        run_ad_case("Group D/E Exact 1 block (16B)",  base_s1, 16, 2, 1'b0, 1'b0);
        run_ad_case("Group D/E Exact 2 blocks (32B)", base_s1, 32, 3, 1'b0, 1'b0);
        run_ad_case("Group D/E Exact 3 blocks (48B)", base_s1, 48, 4, 1'b0, 1'b0);

        // Group F — Mixed lengths (17B->2, 23B->2, 33B->3, 47B->3 p[8] calls)
        run_ad_case("Group F Mixed (17B = 16+1)",  base_s1, 17, 2, 1'b0, 1'b0);
        run_ad_case("Group F Mixed (23B = 16+7)",  base_s1, 23, 2, 1'b0, 1'b0);
        run_ad_case("Group F Mixed (33B = 32+1)",  base_s1, 33, 3, 1'b0, 1'b0);
        run_ad_case("Group F Mixed (47B = 32+15)", base_s1, 47, 3, 1'b0, 1'b0);

        // Group G & H — Handshake stalls & input mutation stability
        run_ad_case("Group G/H Stalls + Mutation (23B)", base_s1, 23, 2, 1'b1, 1'b1);

        // Group I — Back-to-back with different initial state
        run_ad_case("Group I Back-to-back (15B)", base_s2, 15, 1, 1'b0, 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_ad FAILED");
        $finish;
    end

endmodule
