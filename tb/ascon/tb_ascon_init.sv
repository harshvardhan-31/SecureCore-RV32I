// ============================================================================
// File: tb_ascon_init.sv
// Project: SecureCore-RV32I (Day 8 — Ascon-AEAD128 Initialization Testbench)
// Description: Self-checking SystemVerilog unit testbench for ascon_init.
//              Verifies reset, input capture, initial 320-bit state layout,
//              12-round permutation handshake, post-permutation key injection,
//              busy/done/back-to-back control, and mid-op reset against an
//              independent NIST SP 800-232 reference model.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_init;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic [127:0] key;
    logic [127:0] nonce;
    logic         busy;
    logic         done;
    logic [319:0] initialized_state;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_init u_dut (
        .clk_i               (clk),
        .rst_ni              (rst_n),
        .clear_i             (clear),
        .start_i             (start),
        .key_i               (key),
        .nonce_i             (nonce),
        .busy_o              (busy),
        .done_o              (done),
        .initialized_state_o (initialized_state)
    );

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model
    // ========================================================================
    function automatic logic [63:0] ref_rotr(input logic [63:0] v, input int n);
        ref_rotr = (v >> n) | (v << (64 - n));
    endfunction

    function automatic logic [319:0] ref_round(
        input logic [319:0] s_in,
        input int r_idx
    );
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

    function automatic logic [319:0] ref_perm12(input logic [319:0] s_in);
        logic [319:0] s;
        begin
            s = s_in;
            for (int r = 0; r < 12; r++) begin
                s = ref_round(s, r);
            end
            ref_perm12 = s;
        end
    endfunction

    function automatic logic [319:0] ref_init_state(
        input logic [127:0] k,
        input logic [127:0] n
    );
        ref_init_state = {
            64'h0000_1000_808C_0001,
            k[63:0],
            k[127:64],
            n[63:0],
            n[127:64]
        };
    endfunction

    function automatic logic [319:0] ref_ascon_init(
        input logic [127:0] k,
        input logic [127:0] n
    );
        logic [319:0] s;
        begin
            s = ref_perm12(ref_init_state(k, n));
            s[127:64] = s[127:64] ^ k[63:0];
            s[63:0]   = s[63:0]   ^ k[127:64];
            ref_ascon_init = s;
        end
    endfunction

    task automatic check_eq320(
        input string name,
        input logic [319:0] got,
        input logic [319:0] exp
    );
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s\n  GOT: %080h\n  EXP: %080h", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic check_eq1(
        input string name,
        input logic got,
        input logic exp
    );
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    logic [127:0] k1, n1, k2, n2;
    logic [319:0] exp_init1, exp_perm1, exp_final1, exp_final2;
    int cyc;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_init (NIST SP 800-232)");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; start = 1'b0;
        key = 128'h0; nonce = 128'h0;

        // Test Group A — Reset
        @(posedge clk); #1;
        check_eq1("Group A Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Group A Reset: done_o == 0", done, 1'b0);
        check_eq320("Group A Reset: initialized_state_o == 0", initialized_state, 320'h0);

        @(negedge clk); rst_n = 1'b1;

        // Test Groups B, C, D, E, F — Capture, Initial State, Perm, Key Inj, Busy/Done
        k1 = 128'h00010203_04050607_08090a0b_0c0d0e0f;
        n1 = 128'h10111213_14151617_18191a1b_1c1d1e1f;
        exp_init1  = ref_init_state(k1, n1);
        exp_perm1  = ref_perm12(exp_init1);
        exp_final1 = ref_ascon_init(k1, n1);

        @(negedge clk);
        key   = k1;
        nonce = n1;
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;

        // Mutate external key/nonce immediately after capture (Test Group B)
        key   = 128'hFFFFFFFF_FFFFFFFF_FFFFFFFF_FFFFFFFF;
        nonce = 128'hAAAAAAAA_AAAAAAAA_AAAAAAAA_AAAAAAAA;

        check_eq1("Group F Control: busy_o asserted after start", busy, 1'b1);
        check_eq320("Group C Initial state: {IV, K0, K1, N0, N1} matches", u_dut.perm_state_in, exp_init1);
        check_eq1("Group D Handshake: perm_start asserted", u_dut.perm_start, 1'b1);

        // Start while busy must be ignored (Test Group F)
        @(negedge clk);
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;

        cyc = 0;
        while (!done && cyc < 25) begin
            if (u_dut.perm_done) begin
                check_eq320("Group D Perm output: 12-round state matches", u_dut.perm_state_out, exp_perm1);
            end
            @(posedge clk); #1;
            cyc++;
        end

        check_eq1("Group F Control: done_o asserted", done, 1'b1);
        check_eq1("Group F Control: busy_o deasserted at done", busy, 1'b0);
        check_eq320("Group E Final state: post-perm key injection matches", initialized_state, exp_final1);

        @(posedge clk); #1;
        check_eq1("Group F Control: done_o is 1-cycle pulse", done, 1'b0);

        // Test Group F — Back-to-back second initialization (all-zero K, N)
        k2 = 128'h0;
        n2 = 128'h0;
        exp_final2 = ref_ascon_init(k2, n2);

        @(negedge clk);
        key   = k2;
        nonce = n2;
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;

        cyc = 0;
        while (!done && cyc < 25) begin
            @(posedge clk); #1;
            cyc++;
        end
        check_eq1("Group F Back-to-back: done_o asserted", done, 1'b1);
        check_eq320("Group F Back-to-back: all-zero K/N initialized state matches", initialized_state, exp_final2);

        // Test Group F — Mid-operation reset
        @(negedge clk);
        key   = k1;
        nonce = n1;
        start = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;
        @(posedge clk); #1;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Group F Mid-op reset: busy_o == 0", busy, 1'b0);
        check_eq1("Group F Mid-op reset: done_o == 0", done, 1'b0);
        check_eq320("Group F Mid-op reset: initialized_state_o == 0", initialized_state, 320'h0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_init FAILED");
        $finish;
    end

endmodule
