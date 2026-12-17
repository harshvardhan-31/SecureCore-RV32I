// ============================================================================
// File: ascon_auth_controller.sv
// Project: SecureCore-RV32I (Day 13 — Authentication Verification Controller)
// Description: Coordinates ascon_tag_verify and ascon_plaintext_guard:
//                - Buffers provisional plaintext from Day 11 ascon_decrypt.
//                - Waits for expected_tag_i (from Day 12 ascon_finalize) and
//                  received_tag_i (external).
//                - Triggers constant-time 128-bit tag comparison.
//                - Releases authenticated plaintext on match or discards/clears
//                  quarantined plaintext and flags sec_auth_fail_event_o on fail.
// ============================================================================

`timescale 1ns / 1ps

module ascon_auth_controller #(
    parameter int DEPTH = 8
) (
    input  logic         clk_i,
    input  logic         rst_ni,
    input  logic         clear_i,
    input  logic         start_i,

    // Tag inputs
    input  logic [127:0] expected_tag_i,
    input  logic         expected_tag_valid_i,
    input  logic [127:0] received_tag_i,
    input  logic         received_tag_valid_i,

    // Provisional plaintext input (from Day 11 ascon_decrypt)
    input  logic [127:0] prov_pt_data_i,
    input  logic         prov_pt_valid_i,
    output logic         prov_pt_ready_o,
    input  logic         prov_pt_last_i,
    input  logic [4:0]   prov_pt_byte_count_i,

    // Authenticated plaintext output (to trusted consumer)
    output logic [127:0] auth_pt_data_o,
    output logic         auth_pt_valid_o,
    input  logic         auth_pt_ready_i,
    output logic         auth_pt_last_o,
    output logic [4:0]   auth_pt_byte_count_o,

    // Authentication status & security event
    output logic         auth_valid_o,
    output logic         auth_success_o,
    output logic         auth_failure_o,
    output logic         sec_auth_fail_event_o,
    output logic         discarded_o,
    output logic         overflow_o,
    output logic         busy_o,
    output logic         done_o
);

    typedef enum logic [2:0] {
        ST_IDLE       = 3'd0,
        ST_WAIT_TAGS  = 3'd1,
        ST_VERIFY_TAG = 3'd2,
        ST_WAIT_GUARD = 3'd3
    } auth_ctrl_e;

    auth_ctrl_e   fsm_q;
    logic [127:0] exp_tag_q;
    logic [127:0] rcv_tag_q;
    logic         exp_seen_q;
    logic         rcv_seen_q;
    logic         done_q;

    logic cmp_start, cmp_clear, cmp_busy, cmp_done;
    logic cmp_valid, cmp_success, cmp_failure;

    logic guard_start, guard_busy, guard_done;

    assign cmp_start   = (fsm_q == ST_WAIT_TAGS) && exp_seen_q && rcv_seen_q && !cmp_busy && !clear_i;
    assign cmp_clear   = clear_i || ((fsm_q == ST_IDLE) && start_i);
    assign guard_start = (fsm_q == ST_IDLE) && start_i && !clear_i;

    ascon_tag_verify u_tag_verify (
        .clk_i          (clk_i),
        .rst_ni         (rst_ni),
        .clear_i        (cmp_clear),
        .start_i        (cmp_start),
        .expected_tag_i (exp_tag_q),
        .received_tag_i (rcv_tag_q),
        .busy_o         (cmp_busy),
        .done_o         (cmp_done),
        .auth_valid_o   (cmp_valid),
        .auth_success_o (cmp_success),
        .auth_failure_o (cmp_failure)
    );

    ascon_plaintext_guard #(.DEPTH(DEPTH)) u_pt_guard (
        .clk_i            (clk_i),
        .rst_ni           (rst_ni),
        .clear_i          (clear_i),
        .start_i          (guard_start),
        .in_data_i        (prov_pt_data_i),
        .in_valid_i       (prov_pt_valid_i),
        .in_ready_o       (prov_pt_ready_o),
        .in_last_i        (prov_pt_last_i),
        .in_byte_count_i  (prov_pt_byte_count_i),
        .auth_valid_i     (cmp_valid),
        .auth_success_i   (cmp_success),
        .auth_failure_i   (cmp_failure),
        .out_data_o       (auth_pt_data_o),
        .out_valid_o      (auth_pt_valid_o),
        .out_ready_i      (auth_pt_ready_i),
        .out_last_o       (auth_pt_last_o),
        .out_byte_count_o (auth_pt_byte_count_o),
        .busy_o           (guard_busy),
        .done_o           (guard_done),
        .discarded_o      (discarded_o),
        .overflow_o       (overflow_o)
    );

    always_ff @(posedge clk_i) begin
        if (!rst_ni || clear_i) begin
            fsm_q      <= ST_IDLE;
            exp_tag_q  <= 128'h0;
            rcv_tag_q  <= 128'h0;
            exp_seen_q <= 1'b0;
            rcv_seen_q <= 1'b0;
            done_q     <= 1'b0;
        end else begin
            done_q <= 1'b0;

            if (expected_tag_valid_i && (fsm_q == ST_WAIT_TAGS || (fsm_q == ST_IDLE && start_i))) begin
                exp_tag_q  <= expected_tag_i;
                exp_seen_q <= 1'b1;
            end
            if (received_tag_valid_i && (fsm_q == ST_WAIT_TAGS || (fsm_q == ST_IDLE && start_i))) begin
                rcv_tag_q  <= received_tag_i;
                rcv_seen_q <= 1'b1;
            end

            case (fsm_q)
                ST_IDLE: begin
                    if (start_i) begin
                        if (!expected_tag_valid_i) exp_seen_q <= 1'b0;
                        if (!received_tag_valid_i) rcv_seen_q <= 1'b0;
                        fsm_q <= ST_WAIT_TAGS;
                    end
                end

                ST_WAIT_TAGS: begin
                    if (exp_seen_q && rcv_seen_q) begin
                        fsm_q <= ST_VERIFY_TAG;
                    end
                end

                ST_VERIFY_TAG: begin
                    if (cmp_done) begin
                        exp_tag_q <= 128'h0;
                        rcv_tag_q <= 128'h0;
                        fsm_q     <= ST_WAIT_GUARD;
                    end
                end

                ST_WAIT_GUARD: begin
                    if (guard_done || !guard_busy) begin
                        done_q <= 1'b1;
                        fsm_q  <= ST_IDLE;
                    end
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign auth_valid_o          = cmp_valid;
    assign auth_success_o        = cmp_success;
    assign auth_failure_o        = cmp_failure;
    assign sec_auth_fail_event_o = cmp_valid && cmp_failure;
    assign busy_o                = (fsm_q != ST_IDLE) || guard_busy;
    assign done_o                = done_q;

endmodule
