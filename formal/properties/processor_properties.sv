// ============================================================================
// File: processor_properties.sv
// Project: SecureCore-RV32I (Day 28 — Processor & Bus Formal Properties)
// Properties: F-001 .. F-004
// ============================================================================

`timescale 1ns / 1ps

module processor_properties (
    input logic        clk_i,
    input logic        rst_ni,
    input logic        m_req_i,
    input logic [31:0] m_addr_i,
    input logic        m_ready_o,
    input logic [31:0] m_rdata_o,
    input logic        m_error_o,
    input logic        s0_req_o,
    input logic        s1_req_o,
    input logic        s2_req_o,
    input logic        s3_req_o,
    input logic        s4_req_o,
    input logic        s5_req_o,
    input logic [31:0] s5_rdata_i,
    output int         err_cnt_o
);

    int err_cnt = 0;
    assign err_cnt_o = err_cnt;

    wire [2:0] onehot_sum = {2'b0, s0_req_o} + {2'b0, s1_req_o} + {2'b0, s2_req_o} +
                            {2'b0, s3_req_o} + {2'b0, s4_req_o} + {2'b0, s5_req_o};
    wire is_mapped_addr = (m_addr_i[31:16] == 16'h1000)  ||
                          (m_addr_i[31:12] == 20'h20000) ||
                          (m_addr_i[31:12] == 20'h20001) ||
                          (m_addr_i[31:12] == 20'h20002) ||
                          (m_addr_i[31:12] == 20'h20003) ||
                          (m_addr_i[31:12] == 20'h20004);

    always @(posedge clk_i) begin
        if (rst_ni) begin
            // F-001: Strict one-hot slave request routing
            if (onehot_sum > 3'd1) begin
                $display("[F-001 FAIL] Multiple slaves selected simultaneously");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(onehot_sum <= 3'd1);
`endif

            // F-002: Idle bus drives no slave requests, no ready, no error, zero rdata
            if (!m_req_i && (onehot_sum != 3'd0 || m_ready_o || m_error_o || m_rdata_o != 32'h0)) begin
                $display("[F-002 FAIL] Idle bus asserted outputs");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(m_req_i || (onehot_sum == 3'd0 && !m_ready_o && !m_error_o && m_rdata_o == 32'h0));
`endif

            // F-003: Unmapped address returns immediate ready=1, error=1, rdata=0
            if (m_req_i && !is_mapped_addr && (!m_ready_o || !m_error_o || m_rdata_o != 32'h0)) begin
                $display("[F-003 FAIL] Unmapped address error contract violated");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(m_req_i && !is_mapped_addr) || (m_ready_o && m_error_o && m_rdata_o == 32'h0));
`endif

            // F-004: Slave 5 decode routes 0x2000_4xxx strictly to s5_req_o
            if (m_req_i && (m_addr_i[31:12] == 20'h20004) && (!s5_req_o || m_rdata_o !== s5_rdata_i)) begin
                $display("[F-004 FAIL] Slave 5 routing mismatch");
                err_cnt <= err_cnt + 1;
            end
`ifdef FORMAL
            assert(!(m_req_i && m_addr_i[31:12] == 20'h20004) || (s5_req_o && m_rdata_o == s5_rdata_i));
`endif
        end
    end

endmodule
