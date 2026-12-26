// ============================================================================
// File: key_manager.sv
// Project: SecureCore-RV32I (Day 18 — Secure Cryptographic Key Manager)
// Description: Hardware-isolated key storage & lifecycle controller for
//              NIST SP 800-232 Ascon-AEAD128:
//                - 8 x 128-bit internal key slots (no external readback port)
//                - 4 x 32-bit word provisioning into isolated staging buffer
//                  (partial loads never activate or touch key_slots_q)
//                - Key lock & active-transaction protection (blocks overwrite
//                  while slot is locked or crypto_busy_i is asserted)
//                - Explicit per-slot invalidation & emergency zeroize_all_i
//                - Monotonic 32-bit key_epoch_o and per-slot rekey_pulse_o
//                  for direct nonce_manager integration
// ============================================================================

`timescale 1ns / 1ps

module key_manager #(
    parameter int NUM_KEYS = 8
) (
    input  logic                  clk_i,
    input  logic                  rst_ni,

    // Write-only 32-bit word key provisioning interface
    input  logic                  key_load_req_i,
    input  logic [2:0]            load_key_id_i,
    input  logic                  key_load_valid_i,
    output logic                  key_load_ready_o,
    input  logic [31:0]           key_data_i,
    input  logic                  key_load_abort_i,
    output logic                  key_load_done_o,

    // Key lifecycle control (lock, invalidate, emergency zeroize)
    input  logic                  key_lock_req_i,
    input  logic [2:0]            lock_key_id_i,
    input  logic                  key_inval_req_i,
    input  logic [2:0]            inval_key_id_i,
    input  logic                  zeroize_all_i,

    // Crypto engine activity & slot selection
    input  logic [2:0]            active_key_id_i,
    input  logic                  crypto_busy_i,

    // Internal-only cryptographic datapath output (no public readback)
    output logic [127:0]          active_key_o,
    output logic                  active_key_valid_o,

    // Nonce-manager & status interface
    output logic [NUM_KEYS-1:0]   key_valid_o,
    output logic [NUM_KEYS-1:0]   key_locked_o,
    output logic [NUM_KEYS-1:0]   key_zeroized_o,
    output logic [31:0]           key_epoch_o,
    output logic [NUM_KEYS-1:0]   rekey_pulse_o,
    output logic                  busy_o,
    output logic                  key_error_o,
    output logic [2:0]            err_code_o
);

    // Error codes
    localparam logic [2:0] ERR_NONE       = 3'd0;
    localparam logic [2:0] ERR_LOCKED     = 3'd1;
    localparam logic [2:0] ERR_IN_USE     = 3'd2;
    localparam logic [2:0] ERR_ABORTED    = 3'd3;
    localparam logic [2:0] ERR_OVERLAP    = 3'd4;

    typedef enum logic [2:0] {
        ST_NO_KEY        = 3'd0,
        ST_KEY_LOADING   = 3'd1,
        ST_KEY_READY     = 3'd2,
        ST_KEY_IN_USE    = 3'd3,
        ST_KEY_INVAL     = 3'd4,
        ST_KEY_ERROR     = 3'd5
    } km_state_e;

    km_state_e fsm_q;

    // Protected internal key storage (NO external MMIO read path)
    logic [127:0]        key_slots_q [0:NUM_KEYS-1];
    logic [NUM_KEYS-1:0] key_valid_q;
    logic [NUM_KEYS-1:0] key_locked_q;
    logic [NUM_KEYS-1:0] key_zeroized_q;
    logic [NUM_KEYS-1:0] pending_inval_q;

    // Staging buffer for 4 x 32-bit word provisioning
    logic [127:0]        staging_key_q;
    logic [1:0]          word_idx_q;
    logic [2:0]          load_id_q;

    // Monotonic key epoch counter
    logic [31:0]         key_epoch_q;

    // Registered outputs
    logic                load_done_q;
    logic [NUM_KEYS-1:0] rekey_pulse_q;
    logic                key_error_q;
    logic [2:0]          err_code_q;

    always_ff @(posedge clk_i) begin
        int k;
        if (!rst_ni) begin
            fsm_q           <= ST_NO_KEY;
            staging_key_q   <= 128'h0;
            word_idx_q      <= 2'd0;
            load_id_q       <= 3'd0;
            key_epoch_q     <= 32'h0;
            key_valid_q     <= {NUM_KEYS{1'b0}};
            key_locked_q    <= {NUM_KEYS{1'b0}};
            key_zeroized_q  <= {NUM_KEYS{1'b0}};
            pending_inval_q <= {NUM_KEYS{1'b0}};
            load_done_q     <= 1'b0;
            rekey_pulse_q   <= {NUM_KEYS{1'b0}};
            key_error_q     <= 1'b0;
            err_code_q      <= ERR_NONE;
            for (k = 0; k < NUM_KEYS; k = k + 1) begin
                key_slots_q[k] <= 128'h0;
            end
        end else begin
            // Default single-cycle pulses
            load_done_q   <= 1'b0;
            rekey_pulse_q <= {NUM_KEYS{1'b0}};
            key_error_q   <= 1'b0;
            err_code_q    <= ERR_NONE;

            // Emergency zeroization takes highest priority
            if (zeroize_all_i) begin
                staging_key_q   <= 128'h0;
                word_idx_q      <= 2'd0;
                key_valid_q     <= {NUM_KEYS{1'b0}};
                key_locked_q    <= {NUM_KEYS{1'b0}};
                key_zeroized_q  <= {NUM_KEYS{1'b1}};
                pending_inval_q <= {NUM_KEYS{1'b0}};
                for (k = 0; k < NUM_KEYS; k = k + 1) begin
                    key_slots_q[k] <= 128'h0;
                end
                fsm_q <= ST_NO_KEY;
            end else begin
                // Deferred invalidation completes as soon as active slot is idle
                for (k = 0; k < NUM_KEYS; k = k + 1) begin
                    if (pending_inval_q[k] && !(crypto_busy_i && (active_key_id_i == k[2:0]))) begin
                        key_slots_q[k]     <= 128'h0;
                        key_valid_q[k]     <= 1'b0;
                        key_locked_q[k]    <= 1'b0;
                        key_zeroized_q[k]  <= 1'b1;
                        pending_inval_q[k] <= 1'b0;
                    end
                end

                // Lock request (only on valid slot)
                if (key_lock_req_i && key_valid_q[lock_key_id_i]) begin
                    key_locked_q[lock_key_id_i] <= 1'b1;
                end

                // Explicit slot invalidation request
                if (key_inval_req_i) begin
                    if (crypto_busy_i && (active_key_id_i == inval_key_id_i)) begin
                        // Defer register clear until active crypto transaction finishes
                        pending_inval_q[inval_key_id_i] <= 1'b1;
                    end else begin
                        key_slots_q[inval_key_id_i]    <= 128'h0;
                        key_valid_q[inval_key_id_i]    <= 1'b0;
                        key_locked_q[inval_key_id_i]   <= 1'b0;
                        key_zeroized_q[inval_key_id_i] <= 1'b1;
                    end
                end

                case (fsm_q)
                    ST_NO_KEY,
                    ST_KEY_READY,
                    ST_KEY_IN_USE: begin
                        if (key_load_req_i) begin
                            if (key_locked_q[load_key_id_i]) begin
                                key_error_q <= 1'b1;
                                err_code_q  <= ERR_LOCKED;
                                fsm_q       <= ST_KEY_ERROR;
                            end else if ((crypto_busy_i && (active_key_id_i == load_key_id_i)) || pending_inval_q[load_key_id_i]) begin
                                key_error_q <= 1'b1;
                                err_code_q  <= ERR_IN_USE;
                                fsm_q       <= ST_KEY_ERROR;
                            end else begin
                                load_id_q     <= load_key_id_i;
                                word_idx_q    <= 2'd0;
                                staging_key_q <= 128'h0;
                                fsm_q         <= ST_KEY_LOADING;
                            end
                        end else if (crypto_busy_i && key_valid_q[active_key_id_i]) begin
                            fsm_q <= ST_KEY_IN_USE;
                        end else if (|key_valid_q) begin
                            fsm_q <= ST_KEY_READY;
                        end else begin
                            fsm_q <= ST_NO_KEY;
                        end
                    end

                    ST_KEY_LOADING: begin
                        if (key_load_abort_i) begin
                            staging_key_q <= 128'h0;
                            word_idx_q    <= 2'd0;
                            key_error_q   <= 1'b1;
                            err_code_q    <= ERR_ABORTED;
                            fsm_q         <= ST_KEY_ERROR;
                        end else if (key_load_req_i) begin
                            // Reject overlapping load request
                            staging_key_q <= 128'h0;
                            word_idx_q    <= 2'd0;
                            key_error_q   <= 1'b1;
                            err_code_q    <= ERR_OVERLAP;
                            fsm_q         <= ST_KEY_ERROR;
                        end else if (key_load_valid_i) begin
                            case (word_idx_q)
                                2'd0: begin
                                    staging_key_q[31:0] <= key_data_i;
                                    word_idx_q          <= 2'd1;
                                end
                                2'd1: begin
                                    staging_key_q[63:32] <= key_data_i;
                                    word_idx_q           <= 2'd2;
                                end
                                2'd2: begin
                                    staging_key_q[95:64] <= key_data_i;
                                    word_idx_q           <= 2'd3;
                                end
                                2'd3: begin
                                    // Commit complete 128-bit key atomically & clear staging
                                    key_slots_q[load_id_q]     <= {key_data_i, staging_key_q[95:0]};
                                    staging_key_q              <= 128'h0;
                                    word_idx_q                 <= 2'd0;
                                    key_valid_q[load_id_q]     <= 1'b1;
                                    key_zeroized_q[load_id_q]  <= 1'b0;
                                    pending_inval_q[load_id_q] <= 1'b0;
                                    key_epoch_q                <= key_epoch_q + 32'd1;
                                    rekey_pulse_q[load_id_q]   <= 1'b1;
                                    load_done_q                <= 1'b1;
                                    fsm_q                      <= ST_KEY_READY;
                                end
                            endcase
                        end
                    end

                    ST_KEY_ERROR: begin
                        if (crypto_busy_i && key_valid_q[active_key_id_i]) begin
                            fsm_q <= ST_KEY_IN_USE;
                        end else if (|key_valid_q) begin
                            fsm_q <= ST_KEY_READY;
                        end else begin
                            fsm_q <= ST_NO_KEY;
                        end
                    end

                    default: begin
                        fsm_q <= ST_NO_KEY;
                    end
                endcase
            end
        end
    end

    // Ready to accept 32-bit key words only in ST_KEY_LOADING
    assign key_load_ready_o = (fsm_q == ST_KEY_LOADING) && !key_load_abort_i && !zeroize_all_i;
    assign key_load_done_o  = load_done_q;

    // Gate internal key output strictly by key_valid_q & !zeroize_all_i
    assign active_key_valid_o = key_valid_q[active_key_id_i] && !zeroize_all_i;
    assign active_key_o       = active_key_valid_o ? key_slots_q[active_key_id_i] : 128'h0;

    assign key_valid_o    = key_valid_q;
    assign key_locked_o   = key_locked_q;
    assign key_zeroized_o = key_zeroized_q;
    assign key_epoch_o    = key_epoch_q;
    assign rekey_pulse_o  = rekey_pulse_q;
    assign busy_o         = (fsm_q == ST_KEY_LOADING) || (fsm_q == ST_KEY_IN_USE);
    assign key_error_o    = key_error_q;
    assign err_code_o     = err_code_q;

endmodule
