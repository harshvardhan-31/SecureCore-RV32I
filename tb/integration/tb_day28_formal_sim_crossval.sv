// ============================================================================
// File: tb_day28_formal_sim_crossval.sv
// Project: SecureCore-RV32I (Day 28 — Formal Assertion Simulation Cross-Validation)
// Description: Exercises rv32i_bus_formal_harness and
//              security_interface_formal_harness in simulation to dynamically
//              cross-validate formal properties F-001..F-014 when SymbiYosys is
//              unavailable. (Explicitly NOT a formal proof.)
// ============================================================================

`timescale 1ns / 1ps

module tb_day28_formal_sim_crossval;

    logic clk, rst_n;
    always #5 clk = ~clk;

    // Bus harness signals
    logic        m_req, m_we, m_ready, m_error;
    logic [31:0] m_addr, m_wdata, m_rdata;
    logic [31:0] s5_rdata_stub;
    int          bus_prop_errs;

    rv32i_bus_formal_harness u_bus_harness (
        .clk_i          (clk),
        .rst_ni         (rst_n),
        .m_req_i        (m_req),
        .m_addr_i       (m_addr),
        .m_we_i         (m_we),
        .m_wdata_i      (m_wdata),
        .m_be_i         (4'hF),
        .s0_ready_i(1'b1), .s0_rdata_i(32'h1111_0000), .s0_error_i(1'b0),
        .s1_ready_i(1'b1), .s1_rdata_i(32'h2222_0000), .s1_error_i(1'b0),
        .s2_ready_i(1'b1), .s2_rdata_i(32'h3333_0000), .s2_error_i(1'b0),
        .s3_ready_i(1'b1), .s3_rdata_i(32'h4444_0000), .s3_error_i(1'b0),
        .s4_ready_i(1'b1), .s4_rdata_i(32'h5555_0000), .s4_error_i(1'b0),
        .s5_ready_i(1'b1), .s5_rdata_i(s5_rdata_stub), .s5_error_i(1'b0),
        .m_ready_o      (m_ready),
        .m_rdata_o      (m_rdata),
        .m_error_o      (m_error),
        .prop_err_cnt_o (bus_prop_errs)
    );

    // Security interface harness signals
    logic        sec_req, sec_we, sec_ready, sec_error, sec_event, sec_err_out;
    logic [31:0] sec_addr, sec_wdata, sec_rdata;
    int          sec_prop_errs, crypto_prop_errs;

    security_interface_formal_harness u_sec_harness (
        .clk_i             (clk),
        .rst_ni            (rst_n),
        .req_i             (sec_req),
        .we_i              (sec_we),
        .addr_i            (sec_addr),
        .wdata_i           (sec_wdata),
        .be_i              (4'hF),
        .sec_admin_en_i    (1'b1),
        .persist_valid_i   (1'b1),
        .ready_o           (sec_ready),
        .rdata_o           (sec_rdata),
        .error_o           (sec_error),
        .sec_event_o       (sec_event),
        .sec_error_o       (sec_err_out),
        .sec_prop_err_o    (sec_prop_errs),
        .crypto_prop_err_o (crypto_prop_errs)
    );

    task automatic sec_tx(input logic we, input logic [11:0] off, input logic [31:0] wdata, output logic [31:0] rdata, output logic err);
        @(posedge clk);
        sec_req   <= 1'b1;
        sec_we    <= we;
        sec_addr  <= {20'h20004, off};
        sec_wdata <= wdata;
        @(posedge clk);
        while (!sec_ready) @(posedge clk);
        rdata = sec_rdata;
        err   = sec_error;
        sec_req <= 1'b0;
    endtask

    int test_count  = 0;
    int error_count = 0;

    task automatic check_cond(input string name, input logic cond);
        test_count++;
        if (cond) $display("[PASS] %s", name);
        else begin $display("[FAIL] %s", name); error_count++; end
    endtask

    logic [31:0] rd;
    logic        er;

    initial begin
        $display("=================================================================");
        $display("Day 28 Formal Assertion Simulation Cross-Validation");
        $display("=================================================================");

        clk = 0; rst_n = 0;
        m_req = 0; m_addr = 0; m_we = 0; m_wdata = 0; s5_rdata_stub = 32'hCAFE_1234;
        sec_req = 0; sec_we = 0; sec_addr = 0; sec_wdata = 0;

        repeat (4) @(posedge clk);
        rst_n = 1;

        // 1. Bus properties (F-001..F-004)
        @(posedge clk); m_req <= 1; m_addr <= 32'h1000_0000; @(posedge clk);
        @(posedge clk); m_addr <= 32'h2000_4008; @(posedge clk);
        @(posedge clk); m_addr <= 32'h4000_0000; @(posedge clk); // Unmapped
        @(posedge clk); m_req <= 0; @(posedge clk);
        check_cond("Bus formal properties F-001..F-004 (0 violations)", bus_prop_errs == 0);

        // 2. Security interface & crypto properties (F-005..F-014)
        // Provision key
        sec_tx(1, 12'h040, 32'd0, rd, er);
        sec_tx(1, 12'h048, 32'd1, rd, er);
        repeat (4) @(posedge clk);
        sec_tx(1, 12'h050, 32'h0302_0100, rd, er);
        sec_tx(1, 12'h050, 32'h0706_0504, rd, er);
        sec_tx(1, 12'h050, 32'h0B0A_0908, rd, er);
        sec_tx(1, 12'h050, 32'h0F0E_0D0C, rd, er);
        repeat (4) @(posedge clk);

        // F-006 / F-007: Attempt key readback (0x050)
        sec_tx(0, 12'h050, 32'h0, rd, er);
        check_cond("F-006/F-007: Key readback blocked (rdata=0, error=1)", rd == 32'h0 && er == 1'b1);

        // F-008: Set LOCK_ADMIN (bit 3)
        sec_tx(1, 12'h000, 32'h9, rd, er);

        // F-010: Start 0B Encrypt & attempt SOFT_RST while busy
        sec_tx(1, 12'h018, 32'h0, rd, er);
        sec_tx(1, 12'h01C, 32'h0, rd, er);
        sec_tx(1, 12'h020, 32'h0, rd, er);
        sec_tx(1, 12'h010, 32'h1, rd, er);
        sec_tx(1, 12'h000, 32'h5, rd, er); // SOFT_RST while busy -> error
        check_cond("F-010: SOFT_RST while busy rejected with error=1", er == 1'b1);

        // Wait for completion
        do sec_tx(0, 12'h014, 32'h0, rd, er); while ((rd & 32'h4) == 0);

        // F-008: Set PRIV_DROP (bit 1)
        sec_tx(1, 12'h000, 32'h3, rd, er);

        check_cond("Security formal properties F-005..F-010 (0 violations)", sec_prop_errs == 0);
        check_cond("Crypto safety properties F-011..F-014 (0 violations)", crypto_prop_errs == 0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_day28_formal_sim_crossval FAILED");
        $finish;
    end

endmodule
