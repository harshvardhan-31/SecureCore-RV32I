// ============================================================================
// File: tb_ascon_tag_verify.sv
// Project: SecureCore-RV32I (Day 13 — Constant-Time Tag Verification TB)
// Description: Self-checking testbench for ascon_tag_verify covering
//              Test Groups A-D (Reset, Success, Failure, Constant-Time Latency).
// ============================================================================

`timescale 1ns / 1ps

module tb_ascon_tag_verify;

    logic         clk;
    logic         rst_n;
    logic         clear;
    logic         start;
    logic [127:0] expected_tag;
    logic [127:0] received_tag;
    logic         busy;
    logic         done;
    logic         auth_valid;
    logic         auth_success;
    logic         auth_failure;

    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    ascon_tag_verify u_dut (
        .clk_i          (clk),
        .rst_ni         (rst_n),
        .clear_i        (clear),
        .start_i        (start),
        .expected_tag_i (expected_tag),
        .received_tag_i (received_tag),
        .busy_o         (busy),
        .done_o         (done),
        .auth_valid_o   (auth_valid),
        .auth_success_o (auth_success),
        .auth_failure_o (auth_failure)
    );

    // Continuous mutual-exclusion invariant
    always @(posedge clk) begin
        if (rst_n && auth_success && auth_failure) begin
            $display("[FAIL] Mutual exclusion violated: auth_success && auth_failure!");
            err_cnt++;
        end
    end

    task automatic check_eq1(input string name, input logic got, input logic exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%b exp=%b", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic run_cmp(
        input string        label,
        input logic [127:0] exp_t,
        input logic [127:0] rcv_t,
        input bit           exp_ok,
        input int           exp_lat
    );
        int cyc;
        begin
            @(negedge clk);
            expected_tag = exp_t;
            received_tag = rcv_t;
            start        = 1'b1;
            cyc          = 0;
            @(posedge clk); #1;
            start = 1'b0;
            cyc++;

            while (!done && cyc < 10) begin
                @(posedge clk); #1;
                cyc++;
            end

            test_cnt++;
            if (cyc !== exp_lat) begin
                $display("[FAIL] %s latency: got=%0d exp=%0d", label, cyc, exp_lat);
                err_cnt++;
            end else begin
                $display("[PASS] %s (latency=%0d cycles)", label, cyc);
            end

            check_eq1({label, " (done_o)"}, done, 1'b1);
            check_eq1({label, " (auth_valid_o)"}, auth_valid, 1'b1);
            check_eq1({label, " (auth_success_o)"}, auth_success, exp_ok);
            check_eq1({label, " (auth_failure_o)"}, auth_failure, ~exp_ok);
        end
    endtask

    logic [127:0] t_nonzero;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_ascon_tag_verify");
        $display("=================================================================");

        rst_n = 1'b0; clear = 1'b0; start = 1'b0;
        expected_tag = 128'h0; received_tag = 128'h0;

        // Group A — Reset
        @(posedge clk); #1;
        check_eq1("Group A Reset: busy_o == 0", busy, 1'b0);
        check_eq1("Group A Reset: done_o == 0", done, 1'b0);
        check_eq1("Group A Reset: auth_valid_o == 0", auth_valid, 1'b0);
        check_eq1("Group A Reset: auth_success_o == 0", auth_success, 1'b0);
        check_eq1("Group A Reset: auth_failure_o == 0", auth_failure, 1'b0);

        @(negedge clk); rst_n = 1'b1;
        t_nonzero = 128'hA5A5_5A5A_0123_4567_89AB_CDEF_CAFE_BABE;

        // Group B — Successful tag verification
        run_cmp("Group B Match all-zero", 128'h0, 128'h0, 1'b1, 2);
        run_cmp("Group B Match all-ones", {128{1'b1}}, {128{1'b1}}, 1'b1, 2);
        run_cmp("Group B Match nonzero",  t_nonzero, t_nonzero, 1'b1, 2);

        // Group C & D — Failed tag verification & constant-time 2-cycle latency
        run_cmp("Group C/D Fail LSB bit 0",    t_nonzero, t_nonzero ^ 128'h1, 1'b0, 2);
        run_cmp("Group C/D Fail mid bit 64",   t_nonzero, t_nonzero ^ (128'h1 << 64), 1'b0, 2);
        run_cmp("Group C/D Fail MSB bit 127",  t_nonzero, t_nonzero ^ (128'h1 << 127), 1'b0, 2);
        run_cmp("Group C/D Fail half-tag",     t_nonzero, {t_nonzero[127:64], ~t_nonzero[63:0]}, 1'b0, 2);
        run_cmp("Group C/D Fail zero vs ones", 128'h0, {128{1'b1}}, 1'b0, 2);

        // Group A — Mid-operation reset
        @(negedge clk);
        expected_tag = t_nonzero; received_tag = t_nonzero; start = 1'b1;
        @(posedge clk); #1; start = 1'b0;
        @(negedge clk); rst_n = 1'b0;
        @(posedge clk); #1;
        check_eq1("Group A Mid-op reset: busy_o == 0", busy, 1'b0);
        check_eq1("Group A Mid-op reset: auth_valid_o == 0", auth_valid, 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_ascon_tag_verify FAILED");
        $finish;
    end

endmodule
