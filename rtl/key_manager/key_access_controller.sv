// ============================================================================
// File: key_access_controller.sv
// Project: SecureCore-RV32I (Day 19 — Secure Key Provisioning & Access Control)
// Description: Hardware authorization gate protecting key_manager and crypto
//              start paths against unauthorized provisioning, replacement,
//              invalidation, and invalid-key use:
//                - Captures request attributes atomically (prevents mid-check
//                  field mutation bypass)
//                - Enforces fail-closed hw_auth_valid_i, requester_id_i, and
//                  priv_level_i policy (note: baseline RV32I cpu_core has no
//                  M/S/U privilege CSRs; this enforces security-controller policy)
//                - Routes authorized load/lock/inval/zeroize to key_manager
//                - Gates crypto start & encryption nonce_req_trigger_o
//                - Reports pulses + sticky event flags for Day 20 monitor
// ============================================================================

`timescale 1ns / 1ps

module key_access_controller #(
    parameter int NUM_KEYS = 8
) (
    input  logic                  clk_i,
    input  logic                  rst_ni,

    // Requester command interface
    input  logic                  req_valid_i,
    output logic                  req_ready_o,
    input  logic [2:0]            req_op_i,
    input  logic [2:0]            req_key_id_i,
    input  logic [1:0]            requester_id_i,
    input  logic [1:0]            priv_level_i,
    input  logic                  hw_auth_valid_i,

    // Key-manager status feedback
    input  logic [NUM_KEYS-1:0]   km_key_valid_i,
    input  logic [NUM_KEYS-1:0]   km_key_locked_i,
    input  logic                  km_load_done_i,
    input  logic                  km_key_error_i,
    input  logic                  crypto_busy_i,
    input  logic [2:0]            active_key_id_i,

    // Gated control outputs to key_manager
    output logic                  km_load_req_o,
    output logic [2:0]            km_load_key_id_o,
    output logic                  km_lock_req_o,
    output logic [2:0]            km_lock_key_id_o,
    output logic                  km_inval_req_o,
    output logic [2:0]            km_inval_key_id_o,
    output logic                  km_zeroize_all_o,

    // Gated crypto & nonce-allocation authorization outputs
    output logic                  crypto_auth_grant_o,
    output logic                  crypto_is_decrypt_o,
    output logic                  nonce_req_trigger_o,

    // Status & Day-20-ready security event reporting
    output logic                  busy_o,
    output logic                  done_o,
    output logic                  access_denied_o,
    output logic                  sec_event_o,
    output logic [3:0]            sec_event_code_o,
    output logic [7:0]            sticky_denial_flags_o,
    output logic [7:0]            denied_count_o,
    input  logic                  event_clear_i
);

    // Operation encodings
    localparam logic [2:0] OP_LOAD_KEY    = 3'd0;
    localparam logic [2:0] OP_LOCK_KEY    = 3'd1;
    localparam logic [2:0] OP_INVAL_KEY   = 3'd2;
    localparam logic [2:0] OP_ZEROIZE_ALL = 3'd3;
    localparam logic [2:0] OP_CRYPTO_ENC  = 3'd4;
    localparam logic [2:0] OP_CRYPTO_DEC  = 3'd5;

    // Requester IDs
    localparam logic [1:0] REQ_SEC_CTRL   = 2'd0;
    localparam logic [1:0] REQ_CPU_CORE   = 2'd1;
    localparam logic [1:0] REQ_DMA        = 2'd2;
    localparam logic [1:0] REQ_UNTRUSTED  = 2'd3;

    // Security-controller privilege encodings
    localparam logic [1:0] PRIV_UNTRUSTED = 2'b00;
    localparam logic [1:0] PRIV_TRUSTED   = 2'b01;
    localparam logic [1:0] PRIV_INVALID   = 2'b10;
    localparam logic [1:0] PRIV_SEC_ADMIN = 2'b11;

    // Security event codes
    localparam logic [3:0] EVT_NONE           = 4'd0;
    localparam logic [3:0] EVT_NO_HW_AUTH     = 4'd1;
    localparam logic [3:0] EVT_INVALID_REQ_ID = 4'd2;
    localparam logic [3:0] EVT_INVALID_PRIV   = 4'd3;
    localparam logic [3:0] EVT_UNAUTH_LOAD    = 4'd4;
    localparam logic [3:0] EVT_UNAUTH_INVAL   = 4'd5;
    localparam logic [3:0] EVT_UNAUTH_LOCK    = 4'd6;
    localparam logic [3:0] EVT_UNAUTH_CRYPTO  = 4'd7;
    localparam logic [3:0] EVT_BUSY_OR_LOCKED = 4'd8;
    localparam logic [3:0] EVT_INVALID_OP     = 4'd9;

    typedef enum logic [2:0] {
        ST_IDLE       = 3'd0,
        ST_CAPTURE    = 3'd1,
        ST_CHECK_AUTH = 3'd2,
        ST_EXEC_WAIT  = 3'd3,
        ST_COMPLETE   = 3'd4,
        ST_DENIED     = 3'd5
    } kac_state_e;

    kac_state_e fsm_q;

    // Captured request snapshot
    logic [2:0] op_q;
    logic [2:0] key_id_q;
    logic [1:0] req_id_q;
    logic [1:0] priv_q;
    logic       hw_auth_q;

    // Registered outputs & event counters
    logic       req_ready_q;
    logic       km_load_req_q;
    logic       km_lock_req_q;
    logic       km_inval_req_q;
    logic       km_zeroize_all_q;
    logic       crypto_auth_grant_q;
    logic       crypto_is_decrypt_q;
    logic       nonce_req_trigger_q;
    logic       done_q;
    logic       access_denied_q;
    logic       sec_event_q;
    logic [3:0] sec_event_code_q;
    logic [3:0] pending_evt_q;
    logic [7:0] sticky_flags_q;
    logic [7:0] denied_cnt_q;

    // Combinational authorization decision on captured snapshot
    logic       auth_ok;
    logic [3:0] auth_err_code;
    logic [2:0] auth_flag_bit;

    always @(*) begin
        auth_ok       = 1'b0;
        auth_err_code = EVT_NONE;
        auth_flag_bit = 3'd0;

        if (!hw_auth_q) begin
            auth_err_code = EVT_NO_HW_AUTH;
            auth_flag_bit = 3'd0;
        end else if (req_id_q == REQ_UNTRUSTED) begin
            auth_err_code = EVT_INVALID_REQ_ID;
            auth_flag_bit = 3'd1;
        end else if (priv_q == PRIV_INVALID) begin
            auth_err_code = EVT_INVALID_PRIV;
            auth_flag_bit = 3'd2;
        end else begin
            case (op_q)
                OP_LOAD_KEY: begin
                    if ((req_id_q != REQ_SEC_CTRL) || (priv_q != PRIV_SEC_ADMIN)) begin
                        auth_err_code = EVT_UNAUTH_LOAD;
                        auth_flag_bit = 3'd3;
                    end else if (km_key_locked_i[key_id_q] || (crypto_busy_i && (active_key_id_i == key_id_q))) begin
                        auth_err_code = EVT_BUSY_OR_LOCKED;
                        auth_flag_bit = 3'd7;
                    end else begin
                        auth_ok = 1'b1;
                    end
                end

                OP_LOCK_KEY: begin
                    if ((req_id_q != REQ_SEC_CTRL) || (priv_q != PRIV_SEC_ADMIN)) begin
                        auth_err_code = EVT_UNAUTH_LOCK;
                        auth_flag_bit = 3'd4;
                    end else if (!km_key_valid_i[key_id_q]) begin
                        auth_err_code = EVT_UNAUTH_LOCK;
                        auth_flag_bit = 3'd4;
                    end else begin
                        auth_ok = 1'b1;
                    end
                end

                OP_INVAL_KEY,
                OP_ZEROIZE_ALL: begin
                    if ((req_id_q != REQ_SEC_CTRL) || (priv_q == PRIV_UNTRUSTED)) begin
                        auth_err_code = EVT_UNAUTH_INVAL;
                        auth_flag_bit = 3'd5;
                    end else begin
                        auth_ok = 1'b1;
                    end
                end

                OP_CRYPTO_ENC,
                OP_CRYPTO_DEC: begin
                    if (priv_q == PRIV_UNTRUSTED) begin
                        auth_err_code = EVT_UNAUTH_CRYPTO;
                        auth_flag_bit = 3'd6;
                    end else if (!km_key_valid_i[key_id_q]) begin
                        auth_err_code = EVT_UNAUTH_CRYPTO;
                        auth_flag_bit = 3'd6;
                    end else begin
                        auth_ok = 1'b1;
                    end
                end

                default: begin
                    auth_err_code = EVT_INVALID_OP;
                    auth_flag_bit = 3'd7;
                end
            endcase
        end
    end

    // Sequential Access-Control FSM
    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            fsm_q               <= ST_IDLE;
            op_q                <= 3'd0;
            key_id_q            <= 3'd0;
            req_id_q            <= 2'd0;
            priv_q              <= 2'd0;
            hw_auth_q           <= 1'b0;
            req_ready_q         <= 1'b0;
            km_load_req_q       <= 1'b0;
            km_lock_req_q       <= 1'b0;
            km_inval_req_q      <= 1'b0;
            km_zeroize_all_q    <= 1'b0;
            crypto_auth_grant_q <= 1'b0;
            crypto_is_decrypt_q <= 1'b0;
            nonce_req_trigger_q <= 1'b0;
            done_q              <= 1'b0;
            access_denied_q     <= 1'b0;
            sec_event_q         <= 1'b0;
            sec_event_code_q    <= EVT_NONE;
            pending_evt_q       <= EVT_NONE;
            sticky_flags_q      <= 8'h00;
            denied_cnt_q        <= 8'h00;
        end else begin
            // Default single-cycle pulses
            req_ready_q         <= 1'b0;
            km_load_req_q       <= 1'b0;
            km_lock_req_q       <= 1'b0;
            km_inval_req_q      <= 1'b0;
            km_zeroize_all_q    <= 1'b0;
            crypto_auth_grant_q <= 1'b0;
            nonce_req_trigger_q <= 1'b0;
            done_q              <= 1'b0;
            sec_event_q         <= 1'b0;
            sec_event_code_q    <= EVT_NONE;

            // Authorized administrative event clear only
            if (event_clear_i && hw_auth_valid_i && (requester_id_i == REQ_SEC_CTRL) && (priv_level_i == PRIV_SEC_ADMIN)) begin
                sticky_flags_q <= 8'h00;
                denied_cnt_q   <= 8'h00;
            end

            case (fsm_q)
                ST_IDLE: begin
                    access_denied_q <= 1'b0;
                    if (req_valid_i) begin
                        op_q      <= req_op_i;
                        key_id_q  <= req_key_id_i;
                        req_id_q  <= requester_id_i;
                        priv_q    <= priv_level_i;
                        hw_auth_q <= hw_auth_valid_i;
                        fsm_q     <= ST_CAPTURE;
                    end
                end

                ST_CAPTURE: begin
                    if (!req_valid_i) begin
                        // Request withdrawn before authorization check
                        fsm_q <= ST_IDLE;
                    end else begin
                        fsm_q <= ST_CHECK_AUTH;
                    end
                end

                ST_CHECK_AUTH: begin
                    if (!req_valid_i) begin
                        fsm_q <= ST_IDLE;
                    end else if (auth_ok) begin
                        req_ready_q <= 1'b1;
                        case (op_q)
                            OP_LOAD_KEY: begin
                                km_load_req_q <= 1'b1;
                                fsm_q         <= ST_EXEC_WAIT;
                            end
                            OP_LOCK_KEY: begin
                                km_lock_req_q <= 1'b1;
                                done_q        <= 1'b1;
                                fsm_q         <= ST_COMPLETE;
                            end
                            OP_INVAL_KEY: begin
                                km_inval_req_q <= 1'b1;
                                done_q         <= 1'b1;
                                fsm_q          <= ST_COMPLETE;
                            end
                            OP_ZEROIZE_ALL: begin
                                km_zeroize_all_q <= 1'b1;
                                done_q           <= 1'b1;
                                fsm_q            <= ST_COMPLETE;
                            end
                            OP_CRYPTO_ENC: begin
                                crypto_auth_grant_q <= 1'b1;
                                crypto_is_decrypt_q <= 1'b0;
                                nonce_req_trigger_q <= 1'b1;
                                done_q              <= 1'b1;
                                fsm_q               <= ST_COMPLETE;
                            end
                            OP_CRYPTO_DEC: begin
                                crypto_auth_grant_q <= 1'b1;
                                crypto_is_decrypt_q <= 1'b1;
                                done_q              <= 1'b1;
                                fsm_q               <= ST_COMPLETE;
                            end
                            default: begin
                                pending_evt_q <= EVT_INVALID_OP;
                                fsm_q         <= ST_DENIED;
                            end
                        endcase
                    end else begin
                        pending_evt_q                <= auth_err_code;
                        sticky_flags_q[auth_flag_bit] <= 1'b1;
                        if (denied_cnt_q != 8'hFF) begin
                            denied_cnt_q <= denied_cnt_q + 8'd1;
                        end
                        fsm_q <= ST_DENIED;
                    end
                end

                ST_EXEC_WAIT: begin
                    // Wait for key_manager 4-word load completion or abort/error
                    if (km_load_done_i || km_key_error_i) begin
                        done_q <= 1'b1;
                        fsm_q  <= ST_COMPLETE;
                    end
                end

                ST_COMPLETE: begin
                    fsm_q <= ST_IDLE;
                end

                ST_DENIED: begin
                    access_denied_q  <= 1'b1;
                    sec_event_q      <= 1'b1;
                    sec_event_code_q <= pending_evt_q;
                    fsm_q            <= ST_IDLE;
                end

                default: begin
                    fsm_q <= ST_IDLE;
                end
            endcase
        end
    end

    assign req_ready_o           = req_ready_q;
    assign km_load_req_o         = km_load_req_q;
    assign km_load_key_id_o      = key_id_q;
    assign km_lock_req_o         = km_lock_req_q;
    assign km_lock_key_id_o      = key_id_q;
    assign km_inval_req_o        = km_inval_req_q;
    assign km_inval_key_id_o     = key_id_q;
    assign km_zeroize_all_o      = km_zeroize_all_q;
    assign crypto_auth_grant_o   = crypto_auth_grant_q;
    assign crypto_is_decrypt_o   = crypto_is_decrypt_q;
    assign nonce_req_trigger_o   = nonce_req_trigger_q;
    assign busy_o                = (fsm_q != ST_IDLE);
    assign done_o                = done_q;
    assign access_denied_o       = access_denied_q;
    assign sec_event_o           = sec_event_q;
    assign sec_event_code_o      = sec_event_code_q;
    assign sticky_denial_flags_o = sticky_flags_q;
    assign denied_count_o        = denied_cnt_q;

endmodule
