// ============================================================================
// File: tb_nonce_manager.sv
// Project: SecureCore-RV32I (Day 16 — Nonce Manager Verification)
// Description: Self-checking unit & integration-compatibility testbench for
//              rtl/nonce_manager/nonce_manager.sv:
//                - Production 64-bit counter format & Ascon-init handshake
//                - Handshake edge cases (held req, withdrawn req, backpressure,
//                  busy-state req, consecutive allocations)
//                - Security checks (unauth, invalid key, fail-closed reset)
//                - Parameterized 4-bit boundary & exhaustion (no wraparound)
//                - Mid-operation resets & concurrent invariant monitors
// ============================================================================

`timescale 1ns / 1ps

module tb_nonce_manager;

    logic clk, rst_n;
    int test_cnt = 0;
    int err_cnt  = 0;

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // ------------------------------------------------------------------------
    // Instance 1: Production Width (CTR_WIDTH=64) + Ascon-init Compatibility
    // ------------------------------------------------------------------------
    logic [2:0]   p_req_valid, p_req_ready, p_req_auth;
    logic [8:0]   p_req_key_id;
    logic [7:0]   p_key_valid, p_rekey_pulse, p_overflow;
    logic [31:0]  p_key_epoch;
    logic         p_persist_valid, p_nonce_valid, p_nonce_ack;
    logic [127:0] p_nonce;
    logic         p_busy, p_done, p_sec_err;
    logic [2:0]   p_err_code;

    nonce_manager #(
        .NUM_KEYS  (8),
        .NUM_REQS  (3),
        .CTR_WIDTH (64),
        .DOMAIN_ID (16'h5343)
    ) u_prod (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .req_valid_i     (p_req_valid),
        .req_ready_o     (p_req_ready),
        .req_key_id_i    (p_req_key_id),
        .req_auth_mask_i (p_req_auth),
        .key_valid_i     (p_key_valid),
        .key_epoch_i     (p_key_epoch),
        .rekey_pulse_i   (p_rekey_pulse),
        .persist_valid_i (p_persist_valid),
        .nonce_o         (p_nonce),
        .nonce_valid_o   (p_nonce_valid),
        .nonce_ack_i     (p_nonce_ack),
        .busy_o          (p_busy),
        .done_o          (p_done),
        .overflow_o      (p_overflow),
        .sec_err_o       (p_sec_err),
        .err_code_o      (p_err_code)
    );

    logic         ascon_start, ascon_busy, ascon_done;
    logic [319:0] ascon_init_state;

    ascon_init u_ascon_init (
        .clk_i               (clk),
        .rst_ni              (rst_n),
        .clear_i             (1'b0),
        .start_i             (ascon_start),
        .key_i               (128'h0F0E0D0C0B0A0908_0706050403020100),
        .nonce_i             (p_nonce),
        .busy_o              (ascon_busy),
        .done_o              (ascon_done),
        .initialized_state_o (ascon_init_state)
    );

    // ------------------------------------------------------------------------
    // Instance 2: Boundary Test Width (CTR_WIDTH=4, 16 nonces: 0..15)
    // ------------------------------------------------------------------------
    logic [2:0]   b_req_valid, b_req_ready, b_req_auth;
    logic [8:0]   b_req_key_id;
    logic [7:0]   b_key_valid, b_rekey_pulse, b_overflow;
    logic [31:0]  b_key_epoch;
    logic         b_persist_valid, b_nonce_valid, b_nonce_ack;
    logic [127:0] b_nonce;
    logic         b_busy, b_done, b_sec_err;
    logic [2:0]   b_err_code;

    nonce_manager #(
        .NUM_KEYS  (8),
        .NUM_REQS  (3),
        .CTR_WIDTH (4),
        .DOMAIN_ID (16'h5343)
    ) u_dut (
        .clk_i           (clk),
        .rst_ni          (rst_n),
        .req_valid_i     (b_req_valid),
        .req_ready_o     (b_req_ready),
        .req_key_id_i    (b_req_key_id),
        .req_auth_mask_i (b_req_auth),
        .key_valid_i     (b_key_valid),
        .key_epoch_i     (b_key_epoch),
        .rekey_pulse_i   (b_rekey_pulse),
        .persist_valid_i (b_persist_valid),
        .nonce_o         (b_nonce),
        .nonce_valid_o   (b_nonce_valid),
        .nonce_ack_i     (b_nonce_ack),
        .busy_o          (b_busy),
        .done_o          (b_done),
        .overflow_o      (b_overflow),
        .sec_err_o       (b_sec_err),
        .err_code_o      (b_err_code)
    );

    // ------------------------------------------------------------------------
    // Concurrent Invariant Monitors on u_dut
    // ------------------------------------------------------------------------
    logic         prev_nvalid, prev_nack;
    logic [127:0] prev_nonce;
    logic [7:0]   prev_ovf;
    bit           monitor_en;

    always @(posedge clk) begin
        if (!rst_n || !monitor_en) begin
            prev_nvalid <= 1'b0;
            prev_nack   <= 1'b0;
            prev_nonce  <= 128'h0;
            prev_ovf    <= 8'h0;
        end else begin
            // Invariant: output remains stable while valid and stalled
            if (prev_nvalid && !prev_nack) begin
                if (!b_nonce_valid || (b_nonce !== prev_nonce)) begin
                    $display("[FAIL] Invariant: nonce changed or dropped while stalled!");
                    err_cnt++;
                end
            end
            // Invariant: sticky overflow never clears without rekey
            for (int k = 0; k < 8; k = k + 1) begin
                if (prev_ovf[k] && !b_rekey_pulse[k] && !b_overflow[k]) begin
                    $display("[FAIL] Invariant: overflow_o[%0d] cleared without rekey!", k);
                    err_cnt++;
                end
            end
            prev_nvalid <= b_nonce_valid;
            prev_nack   <= b_nonce_ack;
            prev_nonce  <= b_nonce;
            prev_ovf    <= b_overflow;
        end
    end

    // ------------------------------------------------------------------------
    // Helper Tasks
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

    task automatic check_eq3(input string name, input logic [2:0] got, input logic [2:0] exp);
        test_cnt++;
        if (got !== exp) begin
            $display("[FAIL] %s: got=%0d exp=%0d", name, got, exp);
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

    task automatic reset_all();
        monitor_en      = 1'b0;
        rst_n           = 1'b0;
        p_req_valid     = 3'b000;
        p_req_auth      = 3'b111;
        p_req_key_id    = 9'h0;
        p_key_valid     = 8'hFF;
        p_key_epoch     = 32'h0000_0001;
        p_rekey_pulse   = 8'h00;
        p_persist_valid = 1'b1;
        p_nonce_ack     = 1'b0;
        ascon_start     = 1'b0;

        b_req_valid     = 3'b000;
        b_req_auth      = 3'b111;
        b_req_key_id    = 9'h0;
        b_key_valid     = 8'hFF;
        b_key_epoch     = 32'h0000_000A;
        b_rekey_pulse   = 8'h00;
        b_persist_valid = 1'b1;
        b_nonce_ack     = 1'b0;

        repeat (3) @(posedge clk);
        rst_n = 1'b1;
        @(posedge clk); #1;
        monitor_en = 1'b1;
    endtask

    task automatic alloc_dut(
        input  int           req_id,
        input  logic [2:0]   kid,
        input  int           stall_cycles,
        output logic [127:0] got_nonce,
        output logic         got_err,
        output logic [2:0]   got_ecode
    );
        int guard = 0;
        int ready_cnt = 0;
        got_nonce = 128'h0;
        got_err   = 1'b0;
        got_ecode = 3'd0;

        @(negedge clk);
        b_req_key_id[req_id*3 +: 3] = kid;
        b_req_valid[req_id]         = 1'b1;
        b_nonce_ack                 = 1'b0;

        while (!b_done && !b_sec_err && guard < 50) begin
            @(posedge clk); #1;
            if (b_req_ready[req_id]) begin
                ready_cnt++;
                @(negedge clk);
                b_req_valid[req_id] = 1'b0;
            end
            if (b_nonce_valid) begin
                got_nonce = b_nonce;
                if (stall_cycles > 0) begin
                    repeat (stall_cycles) @(posedge clk);
                    stall_cycles = 0;
                end
                @(negedge clk);
                b_nonce_ack = 1'b1;
                @(posedge clk); #1;
                @(negedge clk);
                b_nonce_ack = 1'b0;
            end
            if (b_sec_err) begin
                got_err   = 1'b1;
                got_ecode = b_err_code;
                @(negedge clk);
                b_req_valid[req_id] = 1'b0;
            end
            guard++;
        end
        if (guard >= 50) begin
            $display("[FAIL] alloc_dut timeout");
            err_cnt++;
        end
        @(posedge clk); #1;
    endtask

    initial begin
        logic [127:0] n0, n1, n2, n_prev, exp_n;
        logic         g_err;
        logic [2:0]   g_ecode;
        logic [127:0] seen [0:15];
        int           i, j, ready_pulses;

        $display("=================================================================");
        $display("Starting Unit Test: tb_nonce_manager (Day 16)");
        $display("=================================================================");
        reset_all();

        // 1. Reset & initial state
        check_eq1("Reset: u_prod busy==0", p_busy, 1'b0);
        check_eq1("Reset: u_prod done==0", p_done, 1'b0);
        check_eq1("Reset: u_prod nonce_valid==0", p_nonce_valid, 1'b0);
        check_eq128("Reset: u_prod nonce==0", p_nonce, 128'h0);
        check_eq1("Reset: u_prod sec_err==0", p_sec_err, 1'b0);

        // 2. Production 64-bit allocation + Ascon-init integration check
        @(negedge clk);
        p_req_key_id[0*3 +: 3] = 3'd2;
        p_req_valid[0]         = 1'b1;
        while (!p_nonce_valid) begin
            @(posedge clk); #1;
            if (p_req_ready[0]) begin
                @(negedge clk); p_req_valid[0] = 1'b0;
            end
        end
        exp_n = {16'h5343, 4'h0, 4'h2, 8'h00, 32'h0000_0001, 64'h0};
        check_eq128("Prod: 1st structured nonce (key=2, ctr=0)", p_nonce, exp_n);

        // Feed allocated nonce directly to ascon_init
        @(negedge clk); ascon_start = 1'b1;
        @(negedge clk); ascon_start = 1'b0;
        p_nonce_ack = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); p_nonce_ack = 1'b0;
        while (!ascon_done) @(posedge clk);
        check_eq1("Ascon-init compat: ascon_done==1", ascon_done, 1'b1);
        check_eq1("Ascon-init compat: state non-zero", (ascon_init_state != 320'h0), 1'b1);

        // 3. Handshake: held req_valid high for multiple cycles (only 1 allocation)
        ready_pulses = 0;
        @(negedge clk);
        b_req_key_id[0*3 +: 3] = 3'd0;
        b_req_valid[0]         = 1'b1;
        while (!b_nonce_valid) begin
            @(posedge clk); #1;
            if (b_req_ready[0]) ready_pulses++;
        end
        check_eq1("Handshake held-req: exactly 1 req_ready pulse", (ready_pulses == 1), 1'b1);
        n0 = b_nonce;
        // Backpressure stall for 4 cycles while req_valid[0] remains high
        repeat (4) @(posedge clk);
        #1;
        check_eq128("Handshake backpressure: nonce stable while stalled", b_nonce, n0);
        @(negedge clk);
        b_nonce_ack    = 1'b1;
        b_req_valid[0] = 1'b0;
        @(posedge clk); #1;
        @(negedge clk); b_nonce_ack = 1'b0;
        @(posedge clk); #1;

        // 4. Handshake: request deasserted before acceptance (in ST_CHECK)
        @(negedge clk); b_req_valid[0] = 1'b1;
        @(posedge clk); #1; // Now in ST_CHECK
        @(negedge clk); b_req_valid[0] = 1'b0;
        repeat (3) @(posedge clk); #1;
        check_eq1("Handshake withdrawn: busy==0", b_busy, 1'b0);
        check_eq1("Handshake withdrawn: sec_err==0", b_sec_err, 1'b0);

        // 5. Security rejections (unauth, bad key, fail-closed post-reset)
        b_req_auth[1] = 1'b0;
        alloc_dut(1, 3'd0, 0, n1, g_err, g_ecode);
        check_eq1("Security: unauth sec_err==1", g_err, 1'b1);
        check_eq3("Security: err_code==ERR_UNAUTH(1)", g_ecode, 3'd1);
        b_req_auth[1] = 1'b1;

        b_key_valid[3] = 1'b0;
        alloc_dut(0, 3'd3, 0, n1, g_err, g_ecode);
        check_eq1("Security: bad key sec_err==1", g_err, 1'b1);
        check_eq3("Security: err_code==ERR_BAD_KEY(2)", g_ecode, 3'd2);
        b_key_valid[3] = 1'b1;

        // Fail-closed post-reset when persist_valid_i=0
        b_persist_valid = 1'b0;
        alloc_dut(0, 3'd4, 0, n1, g_err, g_ecode);
        check_eq1("Security: no persist sec_err==1", g_err, 1'b1);
        check_eq3("Security: err_code==ERR_NO_PERSIST(4)", g_ecode, 3'd4);
        // Rekey arms slot 4
        @(negedge clk); b_rekey_pulse[4] = 1'b1;
        @(posedge clk); #1;
        @(negedge clk); b_rekey_pulse[4] = 1'b0;
        alloc_dut(0, 3'd4, 0, n1, g_err, g_ecode);
        check_eq1("Security: post-rekey allocation succeeds", g_err, 1'b0);
        b_persist_valid = 1'b1;

        // 6. Boundary & Exhaustion (u_dut CTR_WIDTH=4 on key=0: ctr 0 was used once above -> 1..15 remain)
        seen[0] = n0;
        for (i = 1; i < 16; i = i + 1) begin
            alloc_dut(i % 3, 3'd0, 0, seen[i], g_err, g_ecode);
            if (g_err) begin
                $display("[FAIL] Boundary alloc i=%0d unexpected error=%0d", i, g_ecode);
                err_cnt++;
            end
        end
        // Verify all 16 nonces are distinct and final is ctr=15
        begin : uniq_chk
            bit dup;
            dup = 1'b0;
            for (i = 0; i < 16; i = i + 1)
                for (j = i + 1; j < 16; j = j + 1)
                    if (seen[i] === seen[j]) dup = 1'b1;
            check_eq1("Boundary: all 16 nonces unique", dup, 1'b0);
        end
        check_eq1("Boundary: final CTR_MAX=15 allocated", (seen[15][63:0] == 64'd15), 1'b1);

        // 17th request must fail with ERR_OVERFLOW and never wrap to 0
        alloc_dut(0, 3'd0, 0, n2, g_err, g_ecode);
        check_eq1("Exhaustion: 17th req sec_err==1", g_err, 1'b1);
        check_eq3("Exhaustion: err_code==ERR_OVERFLOW(3)", g_ecode, 3'd3);
        check_eq1("Exhaustion: overflow_o[0]==1", b_overflow[0], 1'b1);
        check_eq128("Exhaustion: nonce_o==0 (no wrap)", n2, 128'h0);

        // Separate key slot 1 remains operational
        alloc_dut(0, 3'd1, 0, n2, g_err, g_ecode);
        check_eq1("Per-key isolation: key=1 succeeds", g_err, 1'b0);
        check_eq1("Per-key isolation: key=1 starts at ctr=0", (n2[63:0] == 64'd0), 1'b1);

        // 7. Reset during pending output (ST_ISSUE)
        @(negedge clk); b_req_valid[0] = 1'b1; b_req_key_id[2:0] = 3'd1;
        while (!b_nonce_valid) begin
            @(posedge clk); #1;
            if (b_req_ready[0]) begin @(negedge clk); b_req_valid[0] = 1'b0; end
        end
        rst_n = 1'b0; @(posedge clk); #1;
        check_eq1("Reset mid-ISSUE: nonce_valid==0", b_nonce_valid, 1'b0);
        check_eq1("Reset mid-ISSUE: busy==0", b_busy, 1'b0);
        check_eq128("Reset mid-ISSUE: nonce==0", b_nonce, 128'h0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_cnt, err_cnt);
        $display("-----------------------------------------------------------------");
        if (err_cnt != 0) $fatal(1, "tb_nonce_manager failed");
        $finish;
    end

endmodule
