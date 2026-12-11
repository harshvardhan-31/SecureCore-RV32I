// ============================================================================
// File: tb_ascon_permutation.sv
// Project: SecureCore-RV32I (Day 7 — Ascon State & Permutation Testbench)
// Description: Self-checking unit testbench for ascon_state, ascon_round,
//              and ascon_permutation against an independent NIST SP 800-232
//              reference model.
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_permutation;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic         rounds_12;
    logic [319:0] state_in;
    logic         busy;
    logic         done;
    logic [319:0] state_out;

    // Standalone state module signals (Test B)
    logic         st_clear, st_load, st_upd;
    logic [319:0] st_load_val, st_next_val, st_out;

    // Standalone round module signals (Test C)
    logic [319:0] rnd_in, rnd_out;
    logic [3:0]   rnd_idx;

    int err_cnt  = 0;
    int test_cnt = 0;

    // Clock: 10ns period
    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_state u_dut_state (
        .clk_i        (clk),
        .rst_ni       (rst_n),
        .clear_i      (st_clear),
        .load_en_i    (st_load),
        .update_en_i  (st_upd),
        .load_state_i (st_load_val),
        .next_state_i (st_next_val),
        .state_o      (st_out),
        .s0_o (), .s1_o (), .s2_o (), .s3_o (), .s4_o ()
    );

    ascon_round u_dut_round (
        .state_i     (rnd_in),
        .round_idx_i (rnd_idx),
        .state_o     (rnd_out)
    );

    ascon_permutation u_dut_perm (
        .clk_i       (clk),
        .rst_ni      (rst_n),
        .clear_i     (clear),
        .start_i     (start),
        .rounds_12_i (rounds_12),
        .state_i     (state_in),
        .busy_o      (busy),
        .done_o      (done),
        .state_o     (state_out)
    );

    // ========================================================================
    // Independent NIST SP 800-232 Reference Model (for self-checking)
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
            x0 = s_in[319:256];
            x1 = s_in[255:192];
            x2 = s_in[191:128];
            x3 = s_in[127:64];
            x4 = s_in[63:0];

            // Constant addition (NIST SP 800-232: 0xf0..0x4b for r=0..11)
            rc = ((8'h0F - r_idx[7:0]) << 4) | r_idx[7:0];
            x2 = x2 ^ {56'h0, rc};

            // Substitution layer
            x0 = x0 ^ x4; x4 = x4 ^ x3; x2 = x2 ^ x1;
            t0 = x0 ^ ((~x1) & x2);
            t1 = x1 ^ ((~x2) & x3);
            t2 = x2 ^ ((~x3) & x4);
            t3 = x3 ^ ((~x4) & x0);
            t4 = x4 ^ ((~x0) & x1);
            t1 = t1 ^ t0; t0 = t0 ^ t4; t3 = t3 ^ t2; t2 = ~t2;

            // Linear diffusion
            x0 = t0 ^ ref_rotr(t0, 19) ^ ref_rotr(t0, 28);
            x1 = t1 ^ ref_rotr(t1, 61) ^ ref_rotr(t1, 39);
            x2 = t2 ^ ref_rotr(t2,  1) ^ ref_rotr(t2,  6);
            x3 = t3 ^ ref_rotr(t3, 10) ^ ref_rotr(t3, 17);
            x4 = t4 ^ ref_rotr(t4,  7) ^ ref_rotr(t4, 41);

            ref_round = {x0, x1, x2, x3, x4};
        end
    endfunction

    function automatic logic [319:0] ref_perm(
        input logic [319:0] s_in,
        input bit is_12
    );
        logic [319:0] s;
        int start_r;
        begin
            s = s_in;
            start_r = is_12 ? 0 : 4;
            for (int r = start_r; r < 12; r++) begin
                s = ref_round(s, r);
            end
            ref_perm = s;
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

    logic [319:0] vec_init_zero;
    logic [319:0] vec_init_pat;
    logic [319:0] exp_s;
    int cyc;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_permutation (NIST SP 800-232)");
        $display("=================================================================");

        // Init signals
        rst_n = 1'b0; clear = 1'b0; start = 1'b0; rounds_12 = 1'b1; state_in = 320'h0;
        st_clear = 1'b0; st_load = 1'b0; st_upd = 1'b0;
        st_load_val = 320'h0; st_next_val = 320'h0;
        rnd_in = 320'h0; rnd_idx = 4'd0;

        // A. Reset testing
        @(posedge clk); #1;
        check_eq1("Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Reset: done_o == 0", done, 1'b0);
        check_eq320("Reset: perm state_o == 0", state_out, 320'h0);
        check_eq320("Reset: ascon_state st_out == 0", st_out, 320'h0);

        @(negedge clk); rst_n = 1'b1;

        // B. State loading, update, and clear testing
        st_load_val = 320'h00001000808c0001_0123456789abcdef_fedcba9876543210_1111222233334444_5555666677778888;
        st_load = 1'b1;
        @(posedge clk); #1;
        st_load = 1'b0;
        check_eq320("State load: stores 320-bit vector", st_out, st_load_val);

        st_next_val = ~st_load_val;
        st_upd = 1'b1;
        @(posedge clk); #1;
        st_upd = 1'b0;
        check_eq320("State update: updates from next_state_i", st_out, ~st_load_val);

        st_clear = 1'b1;
        @(posedge clk); #1;
        st_clear = 1'b0;
        check_eq320("State clear: synchronous zeroization", st_out, 320'h0);

        // C. Single-round testing (all 12 round indices 0..11)
        rnd_in = st_load_val;
        for (int r = 0; r < 12; r++) begin
            rnd_idx = r[3:0];
            #1;
            check_eq320($sformatf("Single round r=%0d", r), rnd_out, ref_round(rnd_in, r));
            rnd_in = rnd_out;
        end

        // D1. Full Ascon-p[12] on NIST SP 800-232 IV || 0 || 0
        vec_init_zero = {64'h0000_1000_808C_0001, 128'h0, 128'h0};
        exp_s = ref_perm(vec_init_zero, 1'b1);
        @(negedge clk);
        state_in  = vec_init_zero;
        rounds_12 = 1'b1;
        start     = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;
        check_eq1("Ascon-p[12]: busy_o asserted after start", busy, 1'b1);

        cyc = 0;
        while (!done && cyc < 20) begin
            @(posedge clk); #1;
            cyc++;
        end
        check_eq1("Ascon-p[12]: done_o asserted", done, 1'b1);
        check_eq1("Ascon-p[12]: busy_o deasserted at done", busy, 1'b0);
        check_eq320("Ascon-p[12]: final state matches reference", state_out, exp_s);

        @(posedge clk); #1;
        check_eq1("Ascon-p[12]: done_o is 1-cycle pulse", done, 1'b0);

        // D2. Full Ascon-p[8] on non-zero pattern
        vec_init_pat = st_load_val;
        exp_s = ref_perm(vec_init_pat, 1'b0);
        @(negedge clk);
        state_in  = vec_init_pat;
        rounds_12 = 1'b0;
        start     = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;

        // E1. Start while busy must be ignored
        @(negedge clk);
        state_in = 320'hDEAD_BEEF;
        start    = 1'b1;
        @(posedge clk); #1;
        start    = 1'b0;

        cyc = 0;
        while (!done && cyc < 20) begin
            @(posedge clk); #1;
            cyc++;
        end
        check_eq1("Ascon-p[8]: done_o asserted despite start-while-busy", done, 1'b1);
        check_eq320("Ascon-p[8]: final state uncorrupted by start-while-busy", state_out, exp_s);

        // E2. Reset during active operation
        @(negedge clk);
        state_in  = vec_init_zero;
        rounds_12 = 1'b1;
        start     = 1'b1;
        @(posedge clk); #1;
        start = 1'b0;
        @(posedge clk); #1;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Mid-op reset: busy_o == 0", busy, 1'b0);
        check_eq1("Mid-op reset: done_o == 0", done, 1'b0);
        check_eq320("Mid-op reset: state_o == 0", state_out, 320'h0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_permutation FAILED");
        $finish;
    end

endmodule
