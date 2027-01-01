// ============================================================================
// File: cryptographic_safety_properties.sv
// Project: SecureCore-RV32I (Day 28 — Ascon & Nonce Formal Safety Properties)
// Properties: F-011 .. F-014
// ============================================================================

`timescale 1ns / 1ps

module cryptographic_safety_properties (
    input logic clk_i,
    input logic rst_ni,
    input logic is_dec_q,
    input logic msg_out_valid_o,
    input logic auth_success_o,
    input logic auth_failure_o,
    input logic sub_busy,
    input logic sub_done,
    input logic nonce_sec_fault_o,
    input logic alloc_nonce_valid_o,
    output int  err_cnt_o
);

    int err_cnt = 0;
    assign err_cnt_o = err_cnt;

    always @(posedge clk_i) begin
        if (rst_ni) begin
            // F-011: No unauthenticated plaintext release during decryption
            if (is_dec_q && msg_out_valid_o && !auth_success_o) begin
                $display("[F-011 FAIL] Unauthenticated decryption plaintext emitted");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(is_dec_q && msg_out_valid_o) || auth_success_o);
`endif

            // F-012: auth_success_o and auth_failure_o are mutually exclusive
            if (auth_success_o && auth_failure_o) begin
                $display("[F-012 FAIL] auth_success_o and auth_failure_o both high");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(auth_success_o && auth_failure_o));
`endif

            // F-013: sub_done cannot assert while sub_busy is 0
            if (sub_done && !sub_busy) begin
                $display("[F-013 FAIL] sub_done asserted while sub_busy == 0");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!sub_done || sub_busy);
`endif

            // F-014: Sticky nonce_sec_fault_o prevents valid nonce allocation
            if (nonce_sec_fault_o && alloc_nonce_valid_o) begin
                $display("[F-014 FAIL] Nonce allocated despite nonce_sec_fault_o");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(nonce_sec_fault_o && alloc_nonce_valid_o));
`endif
        end
    end

endmodule
