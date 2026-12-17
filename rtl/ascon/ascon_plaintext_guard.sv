// ============================================================================
// File: ascon_plaintext_guard.sv
// Project: SecureCore-RV32I (Day 13 — Authenticated Plaintext Quarantine Guard)
// Description: Buffers recovered plaintext beats from Day 11 ascon_decrypt in
//              protected internal storage and prevents any external plaintext
//              visibility (out_valid_o == 0) until authentication succeeds:
//                - auth_valid_i && auth_success_i && !auth_failure_i:
//                    Drains buffered plaintext beats on out_* with valid/ready
//                    backpressure, then clears storage and pulses done_o.
//                - auth_valid_i && auth_failure_i (or failure override):
//                    Never asserts out_valid_o, synchronously zeroes all
//                    buffered entries, asserts discarded_o, and pulses done_o.
// ============================================================================

`timescale 1ns / 1ps

module ascon_plaintext_guard #(
    parameter int DEPTH = 8
) (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,

    // Provisional plaintext input (from ascon_decrypt)
    input  logic [127:0] in_data_i,
    input  logic         in_valid_i,
    output logic         in_ready_o,
    input  logic         in_last_i,
    input  logic [4:0]   in_byte_count_i,

    // Authentication decision (from ascon_tag_verify)
    input  logic         auth_valid_i,
    input  logic         auth_success_i,
    input  logic         auth_failure_i,

    // Authenticated plaintext output (gated until auth_success)
    output logic [127:0] out_data_o,
    output logic         out_valid_o,
    input  logic         out_ready_i,
    output logic         out_last_o,
    output logic [4:0]   out_byte_count_o,

    output logic         busy_o,
    output logic         done_o,
    output logic         discarded_o,
    output logic         overflow_o
);

    localparam int PTR_W = $clog2(DEPTH);

    typedef enum logic [2:0] {
        ST_IDLE    = 3'd0,
        ST_BUFFER  = 3'd1,
        ST_RELEASE = 3'd2,
        ST_DISCARD = 3'd3
    } guard_state_e;

    guard_state_e     fsm_q;
    logic [127:0]     buf_data_q  [0:DEPTH-1];
    logic             buf_last_q  [0:DEPTH-1];
    logic [4:0]       buf_bytes_q [0:DEPTH-1];
    logic [PTR_W-1:0] wr_ptr_q, rd_ptr_q;
    logic [PTR_W:0]   cnt_q;
    logic             overflow_q;
    logic             discarded_q;
    logic             done_q;
    logic             auth_fail_latched_q;

    integer i;
    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q               <= ST_IDLE;
            wr_ptr_q            <= '0;
            rd_ptr_q            <= '0;
            cnt_q               <= '0;
            overflow_q          <= 1'b0;
            discarded_q         <= 1'b0;
            done_q              <= 1'b0;
            auth_fail_latched_q <= 1'b0;
            for (i = 0; i < DEPTH; i = i + 1) begin
                buf_data_q[i]  <= 128'h0;
                buf_last_q[i]  <= 1'b0;
                buf_bytes_q[i] <= 5'd0;
            end
        end else begin
            done_q <= 1'b0;

            // Failure cannot be overridden by a later success in the same txn
            if (auth_valid_i && auth_failure_i) begin
                auth_fail_latched_q <= 1'b1;
            end

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        wr_ptr_q            <= '0;
                        rd_ptr_q            <= '0;
                        cnt_q               <= '0;
                        overflow_q          <= 1'b0;
                        discarded_q         <= 1'b0;
                        auth_fail_latched_q <= 1'b0;
                        for (i = 0; i < DEPTH; i = i + 1) begin
                            buf_data_q[i]  <= 128'h0;
                            buf_last_q[i]  <= 1'b0;
                            buf_bytes_q[i] <= 5'd0;
                        end
                        fsm_q <= ST_BUFFER;
                    end
                end

                ST_BUFFER: begin
                    if (in_valid_i) begin
                        if (cnt_q < DEPTH[PTR_W:0]) begin
                            buf_data_q[wr_ptr_q]  <= in_data_i;
                            buf_last_q[wr_ptr_q]  <= in_last_i;
                            buf_bytes_q[wr_ptr_q] <= in_byte_count_i;
                            wr_ptr_q              <= wr_ptr_q + 1'b1;
                            cnt_q                 <= cnt_q + 1'b1;
                        end else begin
                            overflow_q <= 1'b1;
                        end
                    end

                    if (auth_valid_i) begin
                        if (auth_failure_i || !auth_success_i || auth_fail_latched_q) begin
                            fsm_q <= ST_DISCARD;
                        end else if (cnt_q == 0 && !in_valid_i) begin
                            // Empty plaintext authenticated cleanly
                            done_q <= 1'b1;
                            fsm_q  <= ST_IDLE;
                        end else begin
                            fsm_q <= ST_RELEASE;
                        end
                    end
                end

                ST_RELEASE: begin
                    if (auth_fail_latched_q || (auth_valid_i && auth_failure_i)) begin
                        fsm_q <= ST_DISCARD;
                    end else if (cnt_q == 0) begin
                        done_q <= 1'b1;
                        fsm_q  <= ST_IDLE;
                    end else if (out_ready_i) begin
                        buf_data_q[rd_ptr_q]  <= 128'h0;
                        buf_last_q[rd_ptr_q]  <= 1'b0;
                        buf_bytes_q[rd_ptr_q] <= 5'd0;
                        rd_ptr_q              <= rd_ptr_q + 1'b1;
                        cnt_q                 <= cnt_q - 1'b1;
                        if (cnt_q == 1) begin
                            done_q <= 1'b1;
                            fsm_q  <= ST_IDLE;
                        end
                    end
                end

                ST_DISCARD: begin
                    // Clear all buffered plaintext and signal failure
                    for (i = 0; i < DEPTH; i = i + 1) begin
                        buf_data_q[i]  <= 128'h0;
                        buf_last_q[i]  <= 1'b0;
                        buf_bytes_q[i] <= 5'd0;
                    end
                    wr_ptr_q    <= '0;
                    rd_ptr_q    <= '0;
                    cnt_q       <= '0;
                    discarded_q <= 1'b1;
                    done_q      <= 1'b1;
                    fsm_q       <= ST_IDLE;
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign in_ready_o       = (fsm_q == ST_BUFFER) && (cnt_q < DEPTH[PTR_W:0]) && !clear_i;
    assign out_valid_o      = (fsm_q == ST_RELEASE) && (cnt_q != 0) && !auth_fail_latched_q && !clear_i;
    assign out_data_o       = buf_data_q[rd_ptr_q];
    assign out_last_o       = buf_last_q[rd_ptr_q];
    assign out_byte_count_o = buf_bytes_q[rd_ptr_q];
    assign busy_o           = (fsm_q != ST_IDLE);
    assign done_o           = done_q;
    assign discarded_o      = discarded_q;
    assign overflow_o       = overflow_q;

endmodule
