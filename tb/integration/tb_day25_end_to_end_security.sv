// ============================================================================
// File: tb_day25_end_to_end_security.sv
// Project: SecureCore-RV32I (Day 25 — End-to-End HW/SW Validation)
// Description: Comprehensive RV32I-to-Security-Subsystem end-to-end validation
//              on rv32i_soc_top using NIST SP 800-232 KAT #545 (AD=16B, PT=16B),
//              tamper rejection (modified CT, modified AD, wrong nonce),
//              multi-block (32B) encrypt/decrypt round-trip, mid-transaction
//              reset & recovery, inline security assertions, and cycle-accurate
//              latency measurements.
// ============================================================================

`timescale 1ns / 1ps

module tb_day25_end_to_end_security;

    logic clk;
    logic rst_n;
    logic uart_rx, uart_tx;
    logic spi_sclk, spi_mosi, spi_miso;
    logic [3:0] spi_cs_n;
    logic ext_irq, soc_irq;
    logic sec_admin_en, sec_persist_valid, sec_event, sec_error;

    always #5 clk = ~clk; // 100 MHz

    rv32i_soc_top #(
        .RESET_VECTOR    (32'h0000_0000),
        .IMEM_INIT_FILE  (""),
        .DMEM_INIT_FILE  (""),
        .IMEM_SIZE_BYTES (65536),
        .DMEM_SIZE_BYTES (65536)
    ) dut (
        .clk_i               (clk),
        .rst_ni              (rst_n),
        .uart_rx_i           (uart_rx),
        .uart_tx_o           (uart_tx),
        .spi_sclk_o          (spi_sclk),
        .spi_mosi_o          (spi_mosi),
        .spi_miso_i          (spi_miso),
        .spi_cs_no           (spi_cs_n),
        .ext_irq_i           (ext_irq),
        .irq_o               (soc_irq),
        .sec_admin_en_i      (sec_admin_en),
        .sec_persist_valid_i (sec_persist_valid),
        .sec_event_o         (sec_event),
        .sec_error_o         (sec_error)
    );

    // ------------------------------------------------------------------------
    // RV32I Instruction Encoders
    // ------------------------------------------------------------------------
    function automatic logic [31:0] rv_lui(input [4:0] rd, input [19:0] imm20);
        rv_lui = {imm20, rd, 7'b0110111};
    endfunction

    function automatic logic [31:0] rv_addi(input [4:0] rd, input [4:0] rs1, input integer imm12);
        rv_addi = {imm12[11:0], rs1, 3'b000, rd, 7'b0010011};
    endfunction

    function automatic logic [31:0] rv_andi(input [4:0] rd, input [4:0] rs1, input integer imm12);
        rv_andi = {imm12[11:0], rs1, 3'b111, rd, 7'b0010011};
    endfunction

    function automatic logic [31:0] rv_lw(input [4:0] rd, input [4:0] rs1, input integer imm12);
        rv_lw = {imm12[11:0], rs1, 3'b010, rd, 7'b0000011};
    endfunction

    function automatic logic [31:0] rv_sw(input [4:0] rs2, input [4:0] rs1, input integer imm12);
        rv_sw = {imm12[11:5], rs2, rs1, 3'b010, imm12[4:0], 7'b0100011};
    endfunction

    function automatic logic [31:0] rv_beq(input [4:0] rs1, input [4:0] rs2, input integer offset);
        rv_beq = {offset[12], offset[10:5], rs2, rs1, 3'b000, offset[4:1], offset[11], 7'b1100011};
    endfunction

    function automatic logic [31:0] rv_jal(input [4:0] rd, input integer offset);
        rv_jal = {offset[20], offset[10:1], offset[11], offset[19:12], rd, 7'b1101111};
    endfunction

    int pc_idx;
    task automatic emit(input logic [31:0] instr);
        dut.u_instruction_memory.mem[pc_idx] = instr;
        pc_idx = pc_idx + 1;
    endtask

    task automatic emit_li(input [4:0] rd, input [31:0] val);
        logic [19:0] hi;
        logic signed [11:0] lo;
        lo = val[11:0];
        hi = val[31:12] + (val[11] ? 20'd1 : 20'd0);
        if (hi != 20'd0) begin
            emit(rv_lui(rd, hi));
            if (lo != 12'sd0) emit(rv_addi(rd, rd, lo));
        end else begin
            emit(rv_addi(rd, 5'd0, lo));
        end
    endtask

    task automatic emit_poll_mask(input [4:0] base_reg, input integer off, input [4:0] tmp_reg, input integer mask);
        int loop_pc;
        loop_pc = pc_idx;
        emit(rv_lw(tmp_reg, base_reg, off));
        emit(rv_andi(tmp_reg, tmp_reg, mask));
        emit(rv_beq(tmp_reg, 5'd0, (loop_pc - pc_idx) * 4));
    endtask

    function automatic logic [31:0] dmem_word(input int widx);
        dmem_word = {dut.u_data_memory.mem_b3[widx], dut.u_data_memory.mem_b2[widx],
                     dut.u_data_memory.mem_b1[widx], dut.u_data_memory.mem_b0[widx]};
    endfunction

    int test_count  = 0;
    int error_count = 0;

    task automatic check_eq32(input string name, input [31:0] got, input [31:0] exp);
        test_count++;
        if (got === exp) begin
            $display("[PASS] %s = 0x%08h", name, got);
        end else begin
            $display("[FAIL] %s: got=0x%08h exp=0x%08h", name, got, exp);
            error_count++;
        end
    endtask

    task automatic check_cond(input string name, input logic cond);
        test_count++;
        if (cond === 1'b1) begin
            $display("[PASS] %s", name);
        end else begin
            $display("[FAIL] %s", name);
            error_count++;
        end
    endtask

    // ------------------------------------------------------------------------
    // Concurrent Protocol & Security Invariant Assertions
    // ------------------------------------------------------------------------
    int invariant_violations = 0;
    int cycle_cnt = 0;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_cnt <= cycle_cnt + 1;

            // Invariant 1: Reading KEY_PROVISION_DATA (0x050) must NEVER return non-zero and must assert error
            if (dut.s5_req && !dut.s5_we && (dut.s5_addr[11:0] == 12'h050) && dut.s5_ready) begin
                if (dut.s5_rdata !== 32'h0000_0000 || dut.s5_error !== 1'b1) begin
                    $display("[INV_FAIL] Key readback invariant violated at t=%0t", $time);
                    invariant_violations++;
                end
            end

            // Invariant 2: Bus error response must always drive rdata=0
            if (dut.s5_ready && dut.s5_error && (dut.s5_rdata !== 32'h0000_0000)) begin
                $display("[INV_FAIL] Error response returned non-zero data at t=%0t", $time);
                invariant_violations++;
            end

            // Invariant 3: Unauthenticated decryption plaintext must never be released
            if (dut.u_security_mmio.u_secure_subsystem.is_dec_q &&
                dut.u_security_mmio.u_secure_subsystem.msg_out_valid_o &&
                !dut.u_security_mmio.u_secure_subsystem.auth_success_o) begin
                $display("[INV_FAIL] Unauthenticated PT released at t=%0t", $time);
                invariant_violations++;
            end

            // Invariant 4: AUTH_OK (bit 7) and AUTH_FAIL (bit 3) must be mutually exclusive
            if (dut.u_security_mmio.auth_ok_sticky_q && dut.u_security_mmio.auth_fail_sticky_q) begin
                $display("[INV_FAIL] AUTH_OK and AUTH_FAIL simultaneously asserted at t=%0t", $time);
                invariant_violations++;
            end
        end
    end

    // Latency tracking
    int kat_start_cyc = 0, kat_done_cyc = 0;
    int enc32_start_cyc = 0, enc32_done_cyc = 0;

    localparam [31:0] SEC_BASE  = 32'h2000_4000;
    localparam [31:0] DMEM_BASE = 32'h1000_0000;

    localparam [4:0] R_SEC  = 5'd10;
    localparam [4:0] R_DMEM = 5'd11;
    localparam [4:0] R_T0   = 5'd12;
    localparam [4:0] R_T1   = 5'd13;
    localparam [4:0] R_DONE = 5'd31;

    // Helper: emit NIST KAT #545 decryption setup + execution
    // tamper_mode: 0=valid, 1=mod_ct, 2=mod_ad, 3=wrong_nonce
    task automatic emit_kat545_decrypt(input int tamper_mode, input [11:0] status_dmem_off, input bit save_pt);
        // RX_NONCE = 10111213_14151617_18191A1B_1C1D1E1F (LE words)
        emit_li(R_T0, (tamper_mode == 3) ? 32'h1312_1111 : 32'h1312_1110);
        emit(rv_sw(R_T0, R_SEC, 12'h0B0));
        emit_li(R_T0, 32'h1716_1514); emit(rv_sw(R_T0, R_SEC, 12'h0B4));
        emit_li(R_T0, 32'h1B1A_1918); emit(rv_sw(R_T0, R_SEC, 12'h0B8));
        emit_li(R_T0, 32'h1F1E_1D1C); emit(rv_sw(R_T0, R_SEC, 12'h0BC));

        // TAG_IN = 3ABFC0D2_09E8F484_4C90814D_13F32C59 (LE words)
        emit_li(R_T0, 32'hD2C0_BF3A); emit(rv_sw(R_T0, R_SEC, 12'h0C0));
        emit_li(R_T0, 32'h84F4_E809); emit(rv_sw(R_T0, R_SEC, 12'h0C4));
        emit_li(R_T0, 32'h4D81_904C); emit(rv_sw(R_T0, R_SEC, 12'h0C8));
        emit_li(R_T0, 32'h592C_F313); emit(rv_sw(R_T0, R_SEC, 12'h0CC));

        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h018));  // Decrypt
        emit(rv_addi(R_T0, 5'd0, 16));
        emit(rv_sw(R_T0, R_SEC, 12'h01C));  // AD_LEN = 16
        emit(rv_sw(R_T0, R_SEC, 12'h020));  // DATA_LEN = 16
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));  // START

        // Stream 16B AD
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, (tamper_mode == 2) ? 32'h3332_3131 : 32'h3332_3130);
        emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3736_3534); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3B3A_3938); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3F3E_3D3C); emit(rv_sw(R_T0, R_SEC, 12'h024));

        // Stream 16B CT
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, (tamper_mode == 1) ? 32'hB2EB_7362 : 32'hB2EB_7363);
        emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h9B7C_E98B); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF30C_09AC); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF13E_C199); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4); // DONE
        emit(rv_lw(R_T0, R_SEC, 12'h014));
        emit(rv_sw(R_T0, R_DMEM, status_dmem_off));

        if (save_pt) begin
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h010));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h014));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h018));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h01C));
        end else begin
            // Attempted read on tampered output must return 0 + bus error
            emit(rv_lw(R_T0, R_SEC, 12'h028));
            emit(rv_sw(R_T0, R_DMEM, status_dmem_off + 12'h004));
        end
    endtask

    initial begin
        $display("=================================================================");
        $display("Starting Day 25 End-to-End Validation: tb_day25_end_to_end_security");
        $display("=================================================================");

        clk               = 1'b0;
        rst_n             = 1'b0;
        uart_rx           = 1'b1;
        spi_miso          = 1'b0;
        ext_irq           = 1'b0;
        sec_admin_en      = 1'b1;
        sec_persist_valid = 1'b1;

        for (int i = 0; i < 16384; i++) begin
            dut.u_instruction_memory.mem[i] = 32'h0000_0013;
        end

        // --------------------------------------------------------------------
        // Build RV32I Program 1: NIST KAT #545 + Tamper + 32B Round-Trip
        // --------------------------------------------------------------------
        pc_idx = 0;
        emit_li(R_SEC,  SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);

        // Provision NIST_KAT_KEY (00010203..0C0D0E0F) in Slot 0
        emit(rv_sw(5'd0, R_SEC, 12'h040));        // KEY_ID = 0
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h048));        // LOAD_REQ
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit_li(R_T0, 32'h0302_0100); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0706_0504); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0B0A_0908); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0F0E_0D0C); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_poll_mask(R_SEC, 12'h044, R_T0, 1);  // KEY_VALID == 1

        // 1. Official NIST SP 800-232 KAT #545 Decrypt (AD=16B, CT=16B)
        emit_kat545_decrypt(0, 12'h000, 1'b1);

        // 2. Modified Ciphertext -> AUTH_FAIL & Quarantine
        emit_kat545_decrypt(1, 12'h020, 1'b0);

        // 3. Modified Associated Data -> AUTH_FAIL & Quarantine
        emit_kat545_decrypt(2, 12'h028, 1'b0);

        // 4. Wrong Nonce -> AUTH_FAIL & Quarantine
        emit_kat545_decrypt(3, 12'h030, 1'b0);

        // 5. Security Boundary: Key readback (0x050) & Nonce write (0x06C)
        emit(rv_lw(R_T0, R_SEC, 12'h050)); emit(rv_sw(R_T0, R_DMEM, 12'h038));
        emit(rv_sw(R_T0, R_SEC, 12'h06C));

        // 6. Error Recovery: SOFT_RST + SEC_EVENT_CLEAR
        emit(rv_addi(R_T0, 5'd0, 5));             // SEC_EN=1 | SOFT_RST=1
        emit(rv_sw(R_T0, R_SEC, 12'h000));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h088));        // SECURITY_EVENT_CLEAR

        // 7. Multi-block Encryption (8B AD + 32B PT -> 2 x 128-bit CT blocks)
        emit(rv_sw(5'd0, R_SEC, 12'h018));        // Encrypt
        emit(rv_addi(R_T0, 5'd0, 8));
        emit(rv_sw(R_T0, R_SEC, 12'h01C));        // AD_LEN = 8
        emit(rv_addi(R_T0, 5'd0, 32));
        emit(rv_sw(R_T0, R_SEC, 12'h020));        // DATA_LEN = 32
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START

        // Stream 8B AD (2 words)
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hA1A2_A3A4); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hB1B2_B3B4); emit(rv_sw(R_T0, R_SEC, 12'h024));

        // Stream 32B PT Block 0 (4 words)
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'h0102_0304); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h0506_0708); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h090A_0B0C); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h0D0E_0F10); emit(rv_sw(R_T0, R_SEC, 12'h024));

        // Stream 32B PT Block 1 (4 words)
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'h1112_1314); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h1516_1718); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h191A_1B1C); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h1D1E_1F20); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE

        // Save Nonce, 8 CT words (0x40..0x5C), and Tag (0x60..0x6C)
        emit(rv_lw(R_T0, R_SEC, 12'h06C)); emit(rv_sw(R_T0, R_DMEM, 12'h070));
        emit(rv_lw(R_T0, R_SEC, 12'h070)); emit(rv_sw(R_T0, R_DMEM, 12'h074));
        emit(rv_lw(R_T0, R_SEC, 12'h074)); emit(rv_sw(R_T0, R_DMEM, 12'h078));
        emit(rv_lw(R_T0, R_SEC, 12'h078)); emit(rv_sw(R_T0, R_DMEM, 12'h07C));

        for (int w = 0; w < 8; w++) begin
            emit(rv_lw(R_T0, R_SEC, 12'h028));
            emit(rv_sw(R_T0, R_DMEM, 12'h040 + w*4));
        end
        emit(rv_lw(R_T0, R_SEC, 12'h02C)); emit(rv_sw(R_T0, R_DMEM, 12'h060));
        emit(rv_lw(R_T0, R_SEC, 12'h030)); emit(rv_sw(R_T0, R_DMEM, 12'h064));
        emit(rv_lw(R_T0, R_SEC, 12'h034)); emit(rv_sw(R_T0, R_DMEM, 12'h068));
        emit(rv_lw(R_T0, R_SEC, 12'h038)); emit(rv_sw(R_T0, R_DMEM, 12'h06C));

        // 8. Multi-block Decryption Round-Trip (8B AD + 32B CT -> recover 32B PT)
        emit(rv_lw(R_T0, R_DMEM, 12'h070)); emit(rv_sw(R_T0, R_SEC, 12'h0B0));
        emit(rv_lw(R_T0, R_DMEM, 12'h074)); emit(rv_sw(R_T0, R_SEC, 12'h0B4));
        emit(rv_lw(R_T0, R_DMEM, 12'h078)); emit(rv_sw(R_T0, R_SEC, 12'h0B8));
        emit(rv_lw(R_T0, R_DMEM, 12'h07C)); emit(rv_sw(R_T0, R_SEC, 12'h0BC));

        emit(rv_lw(R_T0, R_DMEM, 12'h060)); emit(rv_sw(R_T0, R_SEC, 12'h0C0));
        emit(rv_lw(R_T0, R_DMEM, 12'h064)); emit(rv_sw(R_T0, R_SEC, 12'h0C4));
        emit(rv_lw(R_T0, R_DMEM, 12'h068)); emit(rv_sw(R_T0, R_SEC, 12'h0C8));
        emit(rv_lw(R_T0, R_DMEM, 12'h06C)); emit(rv_sw(R_T0, R_SEC, 12'h0CC));

        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h018));        // Decrypt
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START

        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hA1A2_A3A4); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hB1B2_B3B4); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        for (int w = 0; w < 4; w++) begin
            emit(rv_lw(R_T0, R_DMEM, 12'h040 + w*4)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        end
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        for (int w = 4; w < 8; w++) begin
            emit(rv_lw(R_T0, R_DMEM, 12'h040 + w*4)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        end

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h080));
        for (int w = 0; w < 8; w++) begin
            emit(rv_lw(R_T0, R_SEC, 12'h028));
            emit(rv_sw(R_T0, R_DMEM, 12'h090 + w*4));
        end

        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));

        // Run Program 1
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        begin
            int cyc;
            cyc = 0;
            while (cyc < 10000 && dut.u_cpu_core.u_register_file.regs[31] != 32'h0000_0001) begin
                @(posedge clk);
                // Measure KAT #545 latency (first transaction)
                if (kat_start_cyc == 0 && dut.s5_req && dut.s5_we && (dut.s5_addr[11:0] == 12'h010) && dut.s5_ready)
                    kat_start_cyc = cycle_cnt;
                if (kat_start_cyc != 0 && kat_done_cyc == 0 && dut.u_security_mmio.sub_done)
                    kat_done_cyc = cycle_cnt;
                cyc = cyc + 1;
            end
            repeat (10) @(posedge clk);
        end

        check_cond("Program 1 completed within timeout",
                   dut.u_cpu_core.u_register_file.regs[31] == 32'h0000_0001);

        // Verify KAT #545
        check_cond("NIST KAT #545 Decrypt: DONE=1, AUTH_OK=1, AUTH_FAIL=0",
                   (dmem_word(16'h000 >> 2) & 32'h0000_008C) == 32'h0000_0084);
        check_eq32("NIST KAT #545 PT[0]", dmem_word(16'h010 >> 2), 32'h2322_2120);
        check_eq32("NIST KAT #545 PT[1]", dmem_word(16'h014 >> 2), 32'h2726_2524);
        check_eq32("NIST KAT #545 PT[2]", dmem_word(16'h018 >> 2), 32'h2B2A_2928);
        check_eq32("NIST KAT #545 PT[3]", dmem_word(16'h01C >> 2), 32'h2F2E_2D2C);

        // Verify Tamper Tests (Modified CT, Modified AD, Wrong Nonce)
        check_cond("Modified CT: AUTH_FAIL=1, AUTH_OK=0, OUT_VALID=0",
                   (dmem_word(16'h020 >> 2) & 32'h0000_00CC) == 32'h0000_000C);
        check_eq32("Modified CT DATA_OUT quarantined", dmem_word(16'h024 >> 2), 32'h0000_0000);
        check_cond("Modified AD: AUTH_FAIL=1, AUTH_OK=0, OUT_VALID=0",
                   (dmem_word(16'h028 >> 2) & 32'h0000_00CC) == 32'h0000_000C);
        check_eq32("Modified AD DATA_OUT quarantined", dmem_word(16'h02C >> 2), 32'h0000_0000);
        check_cond("Wrong Nonce: AUTH_FAIL=1, AUTH_OK=0, OUT_VALID=0",
                   (dmem_word(16'h030 >> 2) & 32'h0000_00CC) == 32'h0000_000C);
        check_eq32("Wrong Nonce DATA_OUT quarantined", dmem_word(16'h034 >> 2), 32'h0000_0000);
        check_eq32("Key readback (0x050) blocked", dmem_word(16'h038 >> 2), 32'h0000_0000);

        // Verify 32B Multi-block Round-Trip
        check_cond("32B Decrypt Round-Trip: DONE=1, AUTH_OK=1, AUTH_FAIL=0",
                   (dmem_word(16'h080 >> 2) & 32'h0000_008C) == 32'h0000_0084);
        check_eq32("32B Recovered PT[0]", dmem_word(16'h090 >> 2), 32'h0102_0304);
        check_eq32("32B Recovered PT[3]", dmem_word(16'h09C >> 2), 32'h0D0E_0F10);
        check_eq32("32B Recovered PT[4]", dmem_word(16'h0A0 >> 2), 32'h1112_1314);
        check_eq32("32B Recovered PT[7]", dmem_word(16'h0AC >> 2), 32'h1D1E_1F20);

        // --------------------------------------------------------------------
        // Phase 2: Mid-Transaction Reset & Clean Post-Reset Recovery
        // --------------------------------------------------------------------
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        // Wait until KAT #545 decrypt is mid-flight, then assert rst_n=0
        repeat (140) @(posedge clk);
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        check_cond("Mid-transaction reset returned security_mmio to idle/non-done",
                   !dut.u_security_mmio.sub_busy && !dut.u_security_mmio.done_sticky_q && !dut.u_security_mmio.auth_ok_sticky_q);

        // Re-release reset and verify clean full completion after mid-op reset
        rst_n = 1'b1;
        begin
            int cyc2;
            cyc2 = 0;
            while (cyc2 < 10000 && dut.u_cpu_core.u_register_file.regs[31] != 32'h0000_0001) begin
                @(posedge clk);
                cyc2 = cyc2 + 1;
            end
            repeat (5) @(posedge clk);
        end
        check_cond("Clean post-reset recovery completed full program",
                   dut.u_cpu_core.u_register_file.regs[31] == 32'h0000_0001);
        check_eq32("Zero invariant assertion violations", invariant_violations, 0);

        $display("[LATENCY] NIST KAT #545 (16B AD + 16B CT) START->sub_done: %0d cycles",
                 kat_done_cyc - kat_start_cyc);
        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_day25_end_to_end_security FAILED");
        $finish;
    end

endmodule
