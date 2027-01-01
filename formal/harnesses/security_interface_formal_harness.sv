`timescale 1ns / 1ps

module security_interface_formal_harness (
    input  logic        clk_i,
    input  logic        rst_ni,
    input  logic        req_i,
    input  logic        we_i,
    input  logic [31:0] addr_i,
    input  logic [31:0] wdata_i,
    input  logic [3:0]  be_i,
    input  logic        sec_admin_en_i,
    input  logic        persist_valid_i,
    output logic        ready_o,
    output logic [31:0] rdata_o,
    output logic        error_o,
    output logic        sec_event_o,
    output logic        sec_error_o,
    output int          sec_prop_err_o,
    output int          crypto_prop_err_o
);

`ifdef FORMAL
    // Initial reset assumption for formal engine
    reg init_done = 0;
    always @(posedge clk_i) init_done <= 1;
    always @(*) if (!init_done) assume(!rst_ni);
`endif

    security_mmio_wrapper u_dut (
        .clk_i           (clk_i),
        .rst_ni          (rst_ni),
        .req_i           (req_i),
        .we_i            (we_i),
        .addr_i          (addr_i),
        .wdata_i         (wdata_i),
        .be_i            (be_i),
        .ready_o         (ready_o),
        .rdata_o         (rdata_o),
        .error_o         (error_o),
        .sec_admin_en_i  (sec_admin_en_i),
        .persist_valid_i (persist_valid_i),
        .sec_event_o     (sec_event_o),
        .sec_error_o     (sec_error_o)
    );

    security_properties u_sec_props (
        .clk_i                (clk_i),
        .rst_ni               (rst_ni),
        .req_i                (req_i),
        .we_i                 (we_i),
        .addr_i               (addr_i),
        .wdata_i              (wdata_i),
        .ready_o              (ready_o),
        .rdata_o              (rdata_o),
        .error_o              (error_o),
        .priv_drop_q          (u_dut.priv_drop_q),
        .lock_admin_q         (u_dut.lock_admin_q),
        .auth_ok_sticky_q     (u_dut.auth_ok_sticky_q),
        .auth_fail_sticky_q   (u_dut.auth_fail_sticky_q),
        .sub_busy             (u_dut.sub_busy),
        .crypto_req_pending_q (u_dut.crypto_req_pending_q),
        .err_cnt_o            (sec_prop_err_o)
    );

    cryptographic_safety_properties u_crypto_props (
        .clk_i               (clk_i),
        .rst_ni              (rst_ni),
        .is_dec_q            (u_dut.u_secure_subsystem.is_dec_q),
        .msg_out_valid_o     (u_dut.u_secure_subsystem.msg_out_valid_o),
        .auth_success_o      (u_dut.u_secure_subsystem.auth_success_o),
        .auth_failure_o      (u_dut.u_secure_subsystem.auth_failure_o),
        .sub_busy            (u_dut.sub_busy),
        .sub_done            (u_dut.sub_done),
        .nonce_sec_fault_o   (u_dut.sub_nonce_sec_fault),
        .alloc_nonce_valid_o (u_dut.sub_alloc_nonce_valid),
        .err_cnt_o           (crypto_prop_err_o)
    );

endmodule
