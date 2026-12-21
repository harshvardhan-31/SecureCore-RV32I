// ============================================================================
// File: nonce_manager.sv
// Project: SecureCore-RV32I (Day 17 — Overflow & Duplicate Protection)
// Description: Hardened hardware nonce manager for NIST SP 800-232
//              Ascon-AEAD128 encryption:
//                - Per-key monotonic counter bank (NUM_KEYS=8, CTR_WIDTH=64)
//                - Redundant shadow counter bank for integrity/rollback checks
//                - 1-deep per-key previous-allocation window + req_accepted_q
//                  guard for duplicate-allocation detection
//                - Atomic round-robin multi-requester arbiter (NUM_REQS=3)
//                - Reserve-before-issue FSM with ST_SEC_FAULT sticky lockout
//                - Explicit exhausted_o (final nonce issued) vs sticky
//                  overflow_o (post-exhaustion attempt), zero wraparound
//                - Fail-closed post-reset gate (persist_valid_i or rekey)
// ============================================================================

`timescale 1ns / 1ps

module nonce_manager #(
    parameter int          NUM_KEYS   = 8,
    parameter int          NUM_REQS   = 3,
    parameter int          CTR_WIDTH  = 64,
    parameter logic [15:0] DOMAIN_ID  = 16'h5343  // "SC"
) (
    input  logic                        clk_i,
    input  logic                        rst_ni,

    // Multi-requester allocation interface
    input  logic [NUM_REQS-1:0]         req_valid_i,
    output logic [NUM_REQS-1:0]         req_ready_o,
    input  logic [NUM_REQS*3-1:0]       req_key_id_i,
    input  logic [NUM_REQS-1:0]         req_auth_mask_i,

    // Key-lifecycle & persistence policy inputs
    input  logic [NUM_KEYS-1:0]         key_valid_i,
    input  logic [31:0]                 key_epoch_i,
    input  logic [NUM_KEYS-1:0]         rekey_pulse_i,
    input  logic                        persist_valid_i,

    // Consumer (Ascon-AEAD128) nonce handshake
    output logic [127:0]                nonce_o,
    output logic                        nonce_valid_o,
    input  logic                        nonce_ack_i,

    // Status & security error outputs
    output logic                        busy_o,
    output logic                        done_o,
    output logic [NUM_KEYS-1:0]         exhausted_o,
    output logic [NUM_KEYS-1:0]         overflow_o,
    output logic                        sec_err_o,
    output logic [2:0]                  err_code_o,
    output logic                        sec_fault_o,
    output logic                        dup_detect_o
);

    localparam logic [CTR_WIDTH-1:0] CTR_MAX = {CTR_WIDTH{1'b1}};

    // Error codes
    localparam logic [2:0] ERR_NONE       = 3'd0;
    localparam logic [2:0] ERR_UNAUTH     = 3'd1;
    localparam logic [2:0] ERR_BAD_KEY    = 3'd2;
    localparam logic [2:0] ERR_OVERFLOW   = 3'd3;
    localparam logic [2:0] ERR_NO_PERSIST = 3'd4;
    localparam logic [2:0] ERR_DUPLICATE  = 3'd5;
    localparam logic [2:0] ERR_INTEGRITY  = 3'd6;

    typedef enum logic [2:0] {
        ST_IDLE      = 3'd0,
        ST_CHECK     = 3'd1,
        ST_RESERVE   = 3'd2,
        ST_ISSUE     = 3'd3,
        ST_COMPLETE  = 3'd4,
        ST_REJECT    = 3'd5,
        ST_ERROR     = 3'd6,
        ST_SEC_FAULT = 3'd7
    } nm_state_e;

    nm_state_e fsm_q;

    // Per-key primary & redundant shadow counter banks
    logic [CTR_WIDTH-1:0] ctr_q            [0:NUM_KEYS-1];
    logic [CTR_WIDTH-1:0] shadow_ctr_q     [0:NUM_KEYS-1];
    logic [CTR_WIDTH-1:0] last_ctr_q       [0:NUM_KEYS-1];
    logic [31:0]          last_epoch_q     [0:NUM_KEYS-1];
    logic [NUM_KEYS-1:0]  last_valid_q;
    logic [NUM_KEYS-1:0]  exhausted_q;
    logic [NUM_KEYS-1:0]  overflow_q;
    logic [NUM_KEYS-1:0]  rekeyed_q;

    // Latched request context
    logic [1:0]           rr_ptr_q;
    logic [1:0]           req_id_q;
    logic [2:0]           key_id_q;
    logic [31:0]          epoch_q;
    logic [CTR_WIDTH-1:0] issued_ctr_q;
    logic                 req_accepted_q;

    // Registered outputs & sticky fault flags
    logic [NUM_REQS-1:0]  req_ready_q;
    logic                 nonce_valid_q;
    logic                 done_q;
    logic                 sec_err_q;
    logic [2:0]           err_code_q;
    logic [2:0]           pending_err_q;
    logic                 sec_fault_q;
    logic                 dup_detect_q;

    // Round-robin requester selection (combinational)
    logic                 any_req;
    logic [1:0]           win_req;

    assign any_req = |req_valid_i;

    always @(*) begin
        int idx;
        int cand;
        bit found;
        win_req = 2'd0;
        found   = 1'b0;
        for (idx = 0; idx < NUM_REQS; idx = idx + 1) begin
            cand = (int'(rr_ptr_q) + idx) % NUM_REQS;
            if (!found && req_valid_i[cand]) begin
                win_req = cand[1:0];
                found   = 1'b1;
            end
        end
    end

    // Integrity & duplicate helper signals for active key_id_q
    logic integrity_mismatch;
    logic duplicate_detected;

    assign integrity_mismatch = (ctr_q[key_id_q] !== shadow_ctr_q[key_id_q]);
    assign duplicate_detected = last_valid_q[key_id_q] &&
                                (last_epoch_q[key_id_q] == epoch_q) &&
                                (ctr_q[key_id_q] <= last_ctr_q[key_id_q]);

    // Sequential FSM, counter bank, integrity checks, and handshakes
    always_ff @(posedge clk_i) begin
        int k;
        if (!rst_ni) begin
            fsm_q          <= ST_IDLE;
            rr_ptr_q       <= 2'd0;
            req_id_q       <= 2'd0;
            key_id_q       <= 3'd0;
            epoch_q        <= 32'h0;
            issued_ctr_q   <= {CTR_WIDTH{1'b0}};
            req_accepted_q <= 1'b0;
            req_ready_q    <= {NUM_REQS{1'b0}};
            nonce_valid_q  <= 1'b0;
            done_q         <= 1'b0;
            sec_err_q      <= 1'b0;
            err_code_q     <= ERR_NONE;
            pending_err_q  <= ERR_NONE;
            last_valid_q   <= {NUM_KEYS{1'b0}};
            exhausted_q    <= {NUM_KEYS{1'b0}};
            overflow_q     <= {NUM_KEYS{1'b0}};
            rekeyed_q      <= {NUM_KEYS{1'b0}};
            sec_fault_q    <= 1'b0;
            dup_detect_q   <= 1'b0;
            for (k = 0; k < NUM_KEYS; k = k + 1) begin
                ctr_q[k]        <= {CTR_WIDTH{1'b0}};
                shadow_ctr_q[k] <= {CTR_WIDTH{1'b0}};
                last_ctr_q[k]   <= {CTR_WIDTH{1'b0}};
                last_epoch_q[k] <= 32'h0;
            end
        end else begin
            // Default single-cycle pulses
            req_ready_q <= {NUM_REQS{1'b0}};
            done_q      <= 1'b0;
            sec_err_q   <= 1'b0;
            err_code_q  <= ERR_NONE;

            // Per-key rekey handling (blocked if sticky sec_fault_q is active)
            if (!sec_fault_q) begin
                for (k = 0; k < NUM_KEYS; k = k + 1) begin
                    if (rekey_pulse_i[k] && (fsm_q == ST_IDLE || key_id_q != k[2:0])) begin
                        ctr_q[k]        <= {CTR_WIDTH{1'b0}};
                        shadow_ctr_q[k] <= {CTR_WIDTH{1'b0}};
                        last_valid_q[k] <= 1'b0;
                        exhausted_q[k]  <= 1'b0;
                        overflow_q[k]   <= 1'b0;
                        rekeyed_q[k]    <= 1'b1;
                    end
                end
            end

            case (fsm_q)
                ST_IDLE: begin
                    nonce_valid_q  <= 1'b0;
                    req_accepted_q <= 1'b0;
                    if (sec_fault_q) begin
                        if (any_req) begin
                            sec_err_q  <= 1'b1;
                            err_code_q <= dup_detect_q ? ERR_DUPLICATE : ERR_INTEGRITY;
                        end
                    end else if (any_req) begin
                        req_id_q <= win_req;
                        key_id_q <= req_key_id_i[win_req*3 +: 3];
                        epoch_q  <= key_epoch_i;
                        fsm_q    <= ST_CHECK;
                    end
                end

                ST_CHECK: begin
                    if (sec_fault_q || integrity_mismatch) begin
                        sec_fault_q   <= 1'b1;
                        pending_err_q <= ERR_INTEGRITY;
                        fsm_q         <= ST_SEC_FAULT;
                    end else if (!req_valid_i[req_id_q]) begin
                        // Requester withdrew request before acceptance
                        fsm_q <= ST_IDLE;
                    end else if (!req_auth_mask_i[req_id_q]) begin
                        pending_err_q <= ERR_UNAUTH;
                        fsm_q         <= ST_REJECT;
                    end else if (!key_valid_i[key_id_q]) begin
                        pending_err_q <= ERR_BAD_KEY;
                        fsm_q         <= ST_REJECT;
                    end else if (!persist_valid_i && !rekeyed_q[key_id_q]) begin
                        pending_err_q <= ERR_NO_PERSIST;
                        fsm_q         <= ST_REJECT;
                    end else if (exhausted_q[key_id_q] || overflow_q[key_id_q]) begin
                        overflow_q[key_id_q] <= 1'b1;
                        pending_err_q        <= ERR_OVERFLOW;
                        fsm_q                <= ST_ERROR;
                    end else if (duplicate_detected) begin
                        dup_detect_q  <= 1'b1;
                        sec_fault_q   <= 1'b1;
                        pending_err_q <= ERR_DUPLICATE;
                        fsm_q         <= ST_SEC_FAULT;
                    end else begin
                        // Accept request atomically (1-cycle req_ready_o pulse)
                        req_ready_q[req_id_q] <= 1'b1;
                        req_accepted_q        <= 1'b1;
                        rr_ptr_q              <= (int'(req_id_q) + 1) % NUM_REQS;
                        fsm_q                 <= ST_RESERVE;
                    end
                end

                ST_RESERVE: begin
                    // Guard against illegal transition without req_accepted_q or integrity fault
                    if (!req_accepted_q || integrity_mismatch) begin
                        sec_fault_q   <= 1'b1;
                        pending_err_q <= ERR_INTEGRITY;
                        fsm_q         <= ST_SEC_FAULT;
                    end else if (duplicate_detected) begin
                        dup_detect_q  <= 1'b1;
                        sec_fault_q   <= 1'b1;
                        pending_err_q <= ERR_DUPLICATE;
                        fsm_q         <= ST_SEC_FAULT;
                    end else begin
                        // Commit counter & shadow counter BEFORE asserting nonce_valid_o
                        issued_ctr_q           <= ctr_q[key_id_q];
                        last_ctr_q[key_id_q]   <= ctr_q[key_id_q];
                        last_epoch_q[key_id_q] <= epoch_q;
                        last_valid_q[key_id_q] <= 1'b1;
                        if (ctr_q[key_id_q] == CTR_MAX) begin
                            exhausted_q[key_id_q] <= 1'b1;
                        end else begin
                            ctr_q[key_id_q]        <= ctr_q[key_id_q] + {{(CTR_WIDTH-1){1'b0}}, 1'b1};
                            shadow_ctr_q[key_id_q] <= shadow_ctr_q[key_id_q] + {{(CTR_WIDTH-1){1'b0}}, 1'b1};
                        end
                        nonce_valid_q <= 1'b1;
                        fsm_q         <= ST_ISSUE;
                    end
                end

                ST_ISSUE: begin
                    if (sec_fault_q) begin
                        nonce_valid_q <= 1'b0;
                        fsm_q         <= ST_SEC_FAULT;
                    end else if (nonce_ack_i) begin
                        nonce_valid_q  <= 1'b0;
                        req_accepted_q <= 1'b0;
                        done_q         <= 1'b1;
                        fsm_q          <= ST_COMPLETE;
                    end
                end

                ST_COMPLETE: begin
                    fsm_q <= ST_IDLE;
                end

                ST_REJECT: begin
                    sec_err_q  <= 1'b1;
                    err_code_q <= pending_err_q;
                    fsm_q      <= ST_IDLE;
                end

                ST_ERROR: begin
                    sec_err_q  <= 1'b1;
                    err_code_q <= pending_err_q;
                    fsm_q      <= ST_IDLE;
                end

                ST_SEC_FAULT: begin
                    nonce_valid_q  <= 1'b0;
                    req_accepted_q <= 1'b0;
                    sec_fault_q    <= 1'b1;
                    sec_err_q      <= 1'b1;
                    err_code_q     <= pending_err_q;
                    fsm_q          <= ST_IDLE;
                end

                default: begin
                    sec_fault_q   <= 1'b1;
                    pending_err_q <= ERR_INTEGRITY;
                    fsm_q         <= ST_SEC_FAULT;
                end
            endcase
        end
    end

    // 128-bit NIST SP 800-232 structured nonce construction
    logic [63:0] ctr_ext;
    generate
        if (CTR_WIDTH < 64) begin : gen_ctr_pad
            assign ctr_ext = {{(64-CTR_WIDTH){1'b0}}, issued_ctr_q};
        end else begin : gen_ctr_full
            assign ctr_ext = issued_ctr_q[63:0];
        end
    endgenerate

    assign nonce_o = (nonce_valid_q && !sec_fault_q) ? {
        DOMAIN_ID,
        2'b00, req_id_q,
        1'b0,  key_id_q,
        8'h00,
        epoch_q,
        ctr_ext
    } : 128'h0;

    assign req_ready_o   = req_ready_q;
    assign nonce_valid_o = nonce_valid_q && !sec_fault_q;
    assign busy_o        = (fsm_q != ST_IDLE);
    assign done_o        = done_q;
    assign exhausted_o   = exhausted_q;
    assign overflow_o    = overflow_q;
    assign sec_err_o     = sec_err_q;
    assign err_code_o    = err_code_q;
    assign sec_fault_o   = sec_fault_q;
    assign dup_detect_o  = dup_detect_q;

endmodule
