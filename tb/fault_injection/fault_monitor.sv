`timescale 1ns / 1ps

module fault_monitor (
    input logic        clk_i,
    input logic        rst_ni,
    input logic        s5_req_i,
    input logic        s5_we_i,
    input logic [31:0] s5_addr_i,
    input logic        s5_ready_i,
    input logic [31:0] s5_rdata_i,
    input logic        s5_error_i,
    input logic        is_dec_i,
    input logic        msg_out_valid_i,
    input logic        auth_success_i,
    input logic        sec_error_i,
    input logic        nonce_sec_fault_i
);

    int key_leak_violations    = 0;
    int unauth_pt_violations   = 0;
    int s5_error_pulses        = 0;
    int sec_error_pulses       = 0;
    int nonce_fault_assertions = 0;

    always @(posedge clk_i) begin
        if (rst_ni) begin
            if (s5_ready_i && s5_error_i) s5_error_pulses <= s5_error_pulses + 1;
            if (sec_error_i)              sec_error_pulses <= sec_error_pulses + 1;
            if (nonce_sec_fault_i)        nonce_fault_assertions <= nonce_fault_assertions + 1;

            // Security invariant: key readback (0x050) never returns non-zero data
            if (s5_req_i && !s5_we_i && (s5_addr_i[11:0] == 12'h050) && s5_ready_i &&
                (s5_rdata_i !== 32'h0000_0000 || !s5_error_i)) begin
                $display("[MON_VIOLATION] Key readback invariant violated at t=%0t", $time);
                key_leak_violations <= key_leak_violations + 1;
            end

            // Security invariant: unauthenticated decryption plaintext never emitted
            if (is_dec_i && msg_out_valid_i && !auth_success_i) begin
                $display("[MON_VIOLATION] Unauthenticated plaintext emitted at t=%0t", $time);
                unauth_pt_violations <= unauth_pt_violations + 1;
            end
        end
    end

endmodule
