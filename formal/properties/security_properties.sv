// ============================================================================
// File: security_properties.sv
// Project: SecureCore-RV32I (Day 28 — Security Interface Formal Properties)
// Properties: F-005 .. F-010
// ============================================================================

`timescale 1ns / 1ps

module security_properties (
    input logic        clk_i,
    input logic        rst_ni,
    input logic        req_i,
    input logic        we_i,
    input logic [31:0] addr_i,
    input logic [31:0] wdata_i,
    input logic        ready_o,
    input logic [31:0] rdata_o,
    input logic        error_o,
    input logic        priv_drop_q,
    input logic        lock_admin_q,
    input logic        auth_ok_sticky_q,
    input logic        auth_fail_sticky_q,
    input logic        sub_busy,
    input logic        crypto_req_pending_q,
    output int         err_cnt_o
);

    int err_cnt = 0;
    assign err_cnt_o = err_cnt;

    logic prev_rst_ni;
    logic prev_priv_drop_q, prev_lock_admin_q;
    logic prev_soft_rst_while_busy;

    always @(posedge clk_i) begin
        prev_rst_ni      <= rst_ni;
        prev_priv_drop_q <= priv_drop_q;
        prev_lock_admin_q <= lock_admin_q;
        prev_soft_rst_while_busy <= rst_ni && req_i && !ready_o && we_i &&
                                    ({addr_i[11:2], 2'b00} == 12'h000) && wdata_i[2] &&
                                    (sub_busy || crypto_req_pending_q);

        if (!rst_ni) begin
            // F-005: Synchronous reset clears response & sticky flags
            if (prev_rst_ni === 1'b0 && (ready_o || error_o || priv_drop_q || lock_admin_q || auth_ok_sticky_q || auth_fail_sticky_q)) begin
                $display("[F-005 FAIL] Post-reset security_mmio_wrapper state not cleared");
                err_cnt <= err_cnt + 1;
            end
        end else begin
            // F-006: KEY_PROVISION_DATA (0x050) readback blocked
            if (req_i && !we_i && ({addr_i[11:2], 2'b00} == 12'h050) && ready_o && (rdata_o !== 32'h0 || !error_o)) begin
                $display("[F-006 FAIL] Key readback (0x050) leaked data or missed error");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(req_i && !we_i && {addr_i[11:2], 2'b00} == 12'h050 && ready_o) || (rdata_o == 32'h0 && error_o));
`endif

            // F-007: Any bus error response drives rdata_o == 0
            if (ready_o && error_o && (rdata_o !== 32'h0)) begin
                $display("[F-007 FAIL] Bus error returned non-zero rdata");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(ready_o && error_o) || (rdata_o == 32'h0));
`endif

            // F-008: PRIV_DROP & LOCK_ADMIN are sticky monotonic while rst_ni == 1
            if (prev_rst_ni === 1'b1 && ((prev_priv_drop_q && !priv_drop_q) || (prev_lock_admin_q && !lock_admin_q))) begin
                $display("[F-008 FAIL] Sticky privilege/admin lock cleared without reset");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            if (prev_rst_ni) begin
                assert(!prev_priv_drop_q || priv_drop_q);
                assert(!prev_lock_admin_q || lock_admin_q);
            end
`endif

            // F-009: AUTH_OK and AUTH_FAIL are mutually exclusive
            if (auth_ok_sticky_q && auth_fail_sticky_q) begin
                $display("[F-009 FAIL] AUTH_OK and AUTH_FAIL simultaneously set");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(auth_ok_sticky_q && auth_fail_sticky_q));
`endif

            // F-010: SOFT_RST while active must return error_o == 1
            if (prev_soft_rst_while_busy && (!ready_o || !error_o)) begin
                $display("[F-010 FAIL] SOFT_RST while busy did not assert error_o");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            if (prev_rst_ni && prev_soft_rst_while_busy) assert(ready_o && error_o);
`endif
        end
    end

endmodule
