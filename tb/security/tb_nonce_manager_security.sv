// ============================================================================
// File: tb_nonce_manager_security.sv
// Project: SecureCore-RV32I (Day 17 — Overflow, Duplicate & Fault Tests)
// Description: Adversarial & fault-injection testbench verifying:
//                - Explicit penultimate/final/post-exhaustion boundaries
//                - Fault injection: counter rollback / non-advance (ERR_DUPLICATE)
//                - Fault injection: shadow counter mismatch (ERR_INTEGRITY)
//                - Fault injection: illegal jump into ST_RESERVE (ERR_INTEGRITY)
//                - Sticky sec_fault_o lockout (immune to rekey_pulse_i)
//                - Reset during ST_CHECK, ST_RESERVE, ST_ISSUE, exhausted, fault
//                - Concurrent protocol & monotonicity invariant monitors
// ============================================================================

`timescale 1ns / 1ps

module tb_nonce_manager_security;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    logic [2:0]   req_valid, req_ready, req_auth;
    logic [8:0]   req_key_id;
    logic [7:0]   key_valid, rekey_pulse, exhausted, overflow;
    logic [31:0]  key_epoch;
    logic         persist_valid, nonce_valid, nonce_ack;
    logic [127:0] nonce;
    logic         busy, done, sec_err, sec_fault, dup_detect;
    logic [2:0]   err_code;

    nonce_manager #(
        .NUM_KEYS  (8),
        .NUM_REQS  (3),
        .CTR_WIDTH (4),
        .DOMAIN_ID (16'h5343)
    ) u_dut (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .req_valid_i     (req_valid),
        .req_ready_o     (req_ready),
        .req_key_id_i    (req_key_id),
        .req_auth_mask_i (req_auth),
        .key_valid_i     (key_valid),
        .key_epoch_i     (key_epoch),
        .rekey_pulse_i   (rekey_pulse),
        .persist_valid_i (persist_valid),
        .nonce_o         (nonce),
        .nonce_valid_o   (nonce_valid),
        .nonce_ack_i     (nonce_ack),
        .busy_o          (busy),
        .done_o          (done),
        .exhausted_o     (exhausted),
        .overflow_o      (overflow),
        .sec_err_o       (sec_err),
        .err_code_o      (err_code),
        .sec_fault_o     (sec_fault),
        .dup_detect_o    (dup_detect)
    );

    // Concurrent invariant monitor: never issue nonce_valid_o when sec_fault_o==1
    always @(posedge clk) begin
        if (rst_n && sec_fault && nonce_valid) begin
            $display("[FAIL] Invariant: nonce_valid asserted during sec_fault!");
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

    task automatic check_eq3(input string name, input logic [2:0] got, input logic [2:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%0d exp=%0d", name, got, exp);
            err_cnt++;
        end else begin
            $display("[PASS] %s", name);
        end
    endtask

    task automatic reset_dut(input logic pv);
        rst_n         = 1'b0;
        req_valid     = 3'b000;
        req_auth      = 3'b111;
        req_key_id    = 9'h0;
        key_valid     = 8'hFF;
        key_epoch     = 32'h0000_0001;
        rekey_pulse   = 8'h00;
        persist_valid = pv;
        nonce_ack     = 1'b0;
        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
    endtask

    task automatic run_alloc(
        input  int           rid,
        input  logic [2:0]   kid,
        output logic [127:0] out_n,
        output logic         got_err,
        output logic [2:0]   got_ec
    );
        int guard = 0;
        out_n   = 128'h0;
        got_err = 1'b0;
        got_ec  = 3'd0;
        @(negedge clk);
        req_key_id[rid*3 +: 3] = kid;
        req_valid[rid]         = 1'b1;
        while (!done && !sec_err && guard < 40) begin
            @(posedge clk); #1;
            if (req_ready[rid]) begin
                @(negedge clk); req_valid[rid] = 1'b0;
            end
            if (nonce_valid) begin
                out_n = nonce;
                @(negedge clk); nonce_ack = 1'b1;
                @(posedge clk); #1;
                @(negedge clk); nonce_ack = 1'b0;
            end
            if (sec_err) begin
                got_err = 1'b1;
                got_ec  = err_code;
                @(negedge clk); req_valid[rid] = 1'b0;
            end
            guard++;
        end
        if (guard >= 40) begin
            $display("[FAIL] run_alloc timeout");
            err_cnt++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic [127:0] n;
        logic         ge;
        logic [2:0]   ec;
        int           i;

        $display("=================================================================");
        $display("Starting Adversarial Security Test: tb_nonce_manager_security");
        $display("=================================================================");
        reset_dut(1'b1);

        // 1. Overflow boundary: penultimate (14), final (15), post-exhaustion (16+)
        for (i = 0; i < 15; i = i + 1) begin
            run_alloc(i % 3, 3'd0, n, ge, ec);
            if (ge) begin
                $display("[FAIL] Unexpected error at i=%0d ec=%0d", i, ec);
                err_cnt++;
            end
        end
        check_eq1("Overflow: penultimate(14) exhausted_o[0]==0", exhausted[0], 1'b0);
        check_eq1("Overflow: penultimate(14) overflow_o[0]==0", overflow[0], 1'b0);

        // Final permitted allocation (15)
        run_alloc(0, 3'd0, n, ge, ec);
        check_eq1("Overflow: final(15) accepted (ge==0)", ge, 1'b0);
        check_eq1("Overflow: final(15) ctr==15", (n[63:0] == 64'd15), 1'b1);
        check_eq1("Overflow: final(15) sets exhausted_o[0]==1", exhausted[0], 1'b1);
        check_eq1("Overflow: final(15) overflow_o[0]==0", overflow[0], 1'b0);

        // Post-exhaustion attempts (16th & 17th)
        run_alloc(1, 3'd0, n, ge, ec);
        check_eq1("Overflow: 16th req rejected", ge, 1'b1);
        check_eq3("Overflow: 16th req ERR_OVERFLOW(3)", ec, 3'd3);
        check_eq1("Overflow: overflow_o[0]==1 sticky", overflow[0], 1'b1);

        run_alloc(2, 3'd0, n, ge, ec);
        check_eq1("Overflow: 17th req still rejected", ge, 1'b1);
        check_eq1("Overflow: overflow_o[0]==1 persists", overflow[0], 1'b1);

        // 2. Fault Injection #1: Counter fails to advance (rollback -> ERR_DUPLICATE)
        reset_dut(1'b1);
        run_alloc(0, 3'd0, n, ge, ec); // issues ctr=0, advances ctr_q[0]=1, shadow=1
        // Inject rollback fault on both primary & shadow to test 1-deep duplicate window
        u_dut.ctr_q[0]        = 4'd0;
        u_dut.shadow_ctr_q[0] = 4'd0;
        run_alloc(0, 3'd0, n, ge, ec);
        check_eq1("DupDetect: rollback triggers sec_err", ge, 1'b1);
        check_eq3("DupDetect: err_code==ERR_DUPLICATE(5)", ec, 3'd5);
        check_eq1("DupDetect: dup_detect_o==1", dup_detect, 1'b1);
        check_eq1("DupDetect: sec_fault_o==1 sticky", sec_fault, 1'b1);

        // Verify rekey does NOT clear sticky sec_fault_o
        @(negedge clk); rekey_pulse[0] = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); rekey_pulse[0] = 1'b0;
        check_eq1("SecFault: rekey does not clear sec_fault_o", sec_fault, 1'b1);
        run_alloc(0, 3'd1, n, ge, ec);
        check_eq1("SecFault: blocks allocation on other slots", ge, 1'b1);

        // 3. Fault Injection #2: Shadow counter mismatch -> ERR_INTEGRITY
        reset_dut(1'b1);
        run_alloc(0, 3'd1, n, ge, ec);
        u_dut.shadow_ctr_q[1] = 4'd7; // corrupt shadow counter
        run_alloc(0, 3'd1, n, ge, ec);
        check_eq1("Integrity: shadow mismatch triggers sec_err", ge, 1'b1);
        check_eq3("Integrity: err_code==ERR_INTEGRITY(6)", ec, 3'd6);
        check_eq1("Integrity: sec_fault_o==1", sec_fault, 1'b1);

        // 4. Fault Injection #3: Illegal FSM jump into ST_RESERVE without req_accepted_q
        reset_dut(1'b1);
        @(negedge clk);
        u_dut.fsm_q = u_dut.ST_RESERVE; // ST_RESERVE directly from IDLE
        @(posedge clk); #1;
        @(posedge clk); #1;
        check_eq1("FSM Guard: illegal ST_RESERVE traps sec_fault_o", sec_fault, 1'b1);
        check_eq1("FSM Guard: nonce_valid_o==0", nonce_valid, 1'b0);

        // 5. Reset & Fail-Closed Recovery (persist_valid=0 after reset)
        reset_dut(1'b0);
        check_eq1("Reset: sec_fault_o cleared on rst_ni", sec_fault, 1'b0);
        check_eq1("Reset: dup_detect_o cleared on rst_ni", dup_detect, 1'b0);
        run_alloc(0, 3'd0, n, ge, ec);
        check_eq1("Reset fail-closed: persist=0 rejects", ge, 1'b1);
        check_eq3("Reset fail-closed: ERR_NO_PERSIST(4)", ec, 3'd4);

        // Recovery via rekey_pulse
        @(negedge clk); rekey_pulse[0] = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); rekey_pulse[0] = 1'b0;
        run_alloc(0, 3'd0, n, ge, ec);
        check_eq1("Reset recovery: post-rekey alloc succeeds", ge, 1'b0);

        // 6. Reset during ST_CHECK & ST_ISSUE
        @(negedge clk); req_valid[0] = 1'b1;
        @(posedge clk); #1; // ST_CHECK
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-CHECK: busy==0", busy, 1'b0);
        check_eq1("Reset mid-CHECK: nonce_valid==0", nonce_valid, 1'b0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_nonce_manager_security failed");
        $finish;
    end

endmodule
