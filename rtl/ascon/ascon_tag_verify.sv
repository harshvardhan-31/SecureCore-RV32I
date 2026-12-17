// ============================================================================
// File: ascon_tag_verify.sv
// Project: SecureCore-RV32I (Day 13 — Constant-Time 128-Bit Tag Comparator)
// Description: Compares the 128-bit expected tag (from Day 12 ascon_finalize)
//              against the 128-bit received tag in fixed latency without
//              early-exit logic:
//                tag_diff   = exp_tag_q ^ rcv_tag_q
//                tags_match = ~(|tag_diff)
//              - start_i accepted only when !busy_o && !clear_i.
//              - Fixed 2-cycle latency from start_i to auth_valid_o & done_o.
//              - auth_success_o and auth_failure_o are mutually exclusive.
//              - Status outputs clear on reset, clear_i, or new start_i.
// ============================================================================

`timescale 1ns / 1ps

module ascon_tag_verify (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,
    input  logic [127:0] expected_tag_i,
    input  logic [127:0] received_tag_i,

    output logic         busy_o,
    output logic         done_o,
    output logic         auth_valid_o,
    output logic         auth_success_o,
    output logic         auth_failure_o
);

    typedef enum logic [1:0] {
        ST_IDLE    = 2'b00,
        ST_COMPARE = 2'b01
    } cmp_state_e;

    cmp_state_e   fsm_q;
    logic [127:0] exp_tag_q;
    logic [127:0] rcv_tag_q;
    logic         done_q;
    logic         auth_valid_q;
    logic         auth_success_q;
    logic         auth_failure_q;

    // Full-width constant-time combinational comparison (no early exit)
    logic [127:0] tag_difference;
    logic         tags_match;

    assign tag_difference = exp_tag_q ^ rcv_tag_q;
    assign tags_match     = ~(|tag_difference);

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q          <= ST_IDLE;
            exp_tag_q      <= 128'h0;
            rcv_tag_q      <= 128'h0;
            done_q         <= 1'b0;
            auth_valid_q   <= 1'b0;
            auth_success_q <= 1'b0;
            auth_failure_q <= 1'b0;
        end else begin
            done_q <= 1'b0; // 1-cycle pulse

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        exp_tag_q      <= expected_tag_i;
                        rcv_tag_q      <= received_tag_i;
                        auth_valid_q   <= 1'b0;
                        auth_success_q <= 1'b0;
                        auth_failure_q <= 1'b0;
                        fsm_q          <= ST_COMPARE;
                    end
                end

                ST_COMPARE: begin
                    auth_valid_q   <= 1'b1;
                    auth_success_q <= tags_match;
                    auth_failure_q <= ~tags_match;
                    done_q         <= 1'b1;
                    exp_tag_q      <= 128'h0;
                    rcv_tag_q      <= 128'h0;
                    fsm_q          <= ST_IDLE;
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign busy_o         = (fsm_q != ST_IDLE);
    assign done_o         = done_q;
    assign auth_valid_o   = auth_valid_q;
    assign auth_success_o = auth_success_q;
    assign auth_failure_o = auth_failure_q;

endmodule
