// ============================================================================
// File: tb_rv32i_security_interface.sv
// Project: SecureCore-RV32I (Day 24 — RV32I Security Interface Verification)
// Description: Self-checking SoC-level hardware-software integration testbench
//              exercising rv32i_soc_top with actual RV32I machine-code routines
//              accessing Slave 5 (security_mmio_wrapper @ 0x2000_4000).
//
// Coverage:
//   A. Reset values, MMIO R/W, unmapped offset error, DMEM co-existence
//   B. RV32I-driven Key Provisioning (with sec_admin_en_i=1), Admin Lock,
//      Ascon-AEAD128 Encryption, Nonce Readout, Tag Readout, & Decryption
//   C. Security Boundaries: Key readback error, Unauthorized key load denial
//      after LOCK_ADMIN, Tampered-tag AUTH_FAIL & plaintext quarantine,
//      PRIV_DROP denial
//   D. Transaction Integrity: Back-to-back nonces, busy-state write error
// ============================================================================

`timescale 1ns / 1ps

module tb_rv32i_security_interface;

    logic clk;
    logic rst_n;

    logic        uart_rx, uart_tx;
    logic        spi_sclk, spi_mosi, spi_miso;
    logic [3:0]  spi_cs_n;
    logic        ext_irq, soc_irq;
    logic        sec_admin_en, sec_persist_valid, sec_event, sec_error;

    always #5 clk = ~clk;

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
    // RV32I Instruction Encoder Helpers
    // ------------------------------------------------------------------------
    function automatic logic [31:0] rv_lui(input [4:0] rd, input [19:0] imm20);
        rv_lui = {imm20, rd, 7'b0110111};
    endfunction

    function automatic logic [31:0] rv_addi(input [4:0] rd, input [4:0] rs1, input integer imm12);
        rv_addi = {imm12[11:0], rs1, 3'b000, rd, 7'b0010011};
    endfunction

    function automatic logic [31:0] rv_ori(input [4:0] rd, input [4:0] rs1, input integer imm12);
        rv_ori = {imm12[11:0], rs1, 3'b110, rd, 7'b0010011};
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

    // Emit LUI + ADDI to load any 32-bit immediate into rd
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

    // Emit polling loop: wait until ((LW(base + off) & mask) != 0)
    task automatic emit_poll_mask(input [4:0] base_reg, input integer off, input [4:0] tmp_reg, input integer mask);
        int loop_pc;
        loop_pc = pc_idx;
        emit(rv_lw(tmp_reg, base_reg, off));
        emit(rv_andi(tmp_reg, tmp_reg, mask));
        emit(rv_beq(tmp_reg, 5'd0, (loop_pc - pc_idx) * 4));
    endtask

    // Emit polling loop: wait until (LW(base + off) & 1) == 1
    task automatic emit_poll_bit0(input [4:0] base_reg, input integer off, input [4:0] tmp_reg);
        emit_poll_mask(base_reg, off, tmp_reg, 1);
    endtask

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

    // Track Slave 5 bus errors observed during CPU execution
    int s5_err_events = 0;
    always @(posedge clk) begin
        if (rst_n && dut.s5_ready && dut.s5_error) begin
            s5_err_events++;
        end
    end

    // DMEM scratch offsets (base 0x1000_0000):
    //   0x00: VERSION
    //   0x04: CAPABILITY
    //   0x08: DMEM canary
    //   0x10..0x1C: Encrypt Nonce 0..3
    //   0x20..0x2C: Encrypt CT 0..3
    //   0x30..0x3C: Encrypt Tag 0..3
    //   0x40..0x4C: Decrypt PT 0..3
    //   0x50: Decrypt CRYPTO_STATUS
    //   0x54: Tampered Decrypt CRYPTO_STATUS
    //   0x58: Tampered Read DATA_OUT result
    //   0x5C: Key Readback result (0x050)
    //   0x60: Key Epoch before unauth load
    //   0x64: Key Epoch after unauth load
    //   0x68: KEY_STATUS after unauth load
    //   0x6C: Nonce1 word0 (2nd encryption)
    //   0x70: CRYPTO_STATUS after PRIV_DROP

    localparam [31:0] SEC_BASE  = 32'h2000_4000;
    localparam [31:0] DMEM_BASE = 32'h1000_0000;

    // Register aliases:
    //   x10 = SEC_BASE (0x2000_4000)
    //   x11 = DMEM_BASE (0x1000_0000)
    //   x12..x15 = scratch / results
    localparam [4:0] R_SEC  = 5'd10;
    localparam [4:0] R_DMEM = 5'd11;
    localparam [4:0] R_T0   = 5'd12;
    localparam [4:0] R_T1   = 5'd13;
    localparam [4:0] R_T2   = 5'd14;
    localparam [4:0] R_DONE = 5'd31;

    function automatic logic [31:0] dmem_word(input int widx);
        dmem_word = {dut.u_data_memory.mem_b3[widx], dut.u_data_memory.mem_b2[widx],
                     dut.u_data_memory.mem_b1[widx], dut.u_data_memory.mem_b0[widx]};
    endfunction

    initial begin
        $display("=================================================================");
        $display("Starting Day 24 Integration Test: tb_rv32i_security_interface");
        $display("=================================================================");

        clk               = 1'b0;
        rst_n             = 1'b0;
        uart_rx           = 1'b1;
        spi_miso          = 1'b0;
        ext_irq           = 1'b0;
        sec_admin_en      = 1'b1; // Trusted boot window for key provisioning
        sec_persist_valid = 1'b1;

        for (int i = 0; i < 16384; i++) begin
            dut.u_instruction_memory.mem[i] = 32'h0000_0013; // NOP
        end

        pc_idx = 0;
        emit_li(R_SEC,  SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);

        // --------------------------------------------------------------------
        // Phase A: MMIO Identification & DMEM Co-existence
        // --------------------------------------------------------------------
        emit(rv_lw(R_T0, R_SEC, 12'h008)); // SECURITY_VERSION
        emit(rv_sw(R_T0, R_DMEM, 12'h000));
        emit(rv_lw(R_T0, R_SEC, 12'h00C)); // SECURITY_CAPABILITY
        emit(rv_sw(R_T0, R_DMEM, 12'h004));
        emit_li(R_T0, 32'hCAFE_BABE);
        emit(rv_sw(R_T0, R_DMEM, 12'h008));

        // Unmapped offset inside Slave 5 (0x2000_4300) -> triggers s5_error
        emit(rv_lw(R_T0, R_SEC, 12'h300));

        // --------------------------------------------------------------------
        // Phase B1: Authorized Key Provisioning (Slot 0) & Admin Lock
        // --------------------------------------------------------------------
        emit(rv_sw(5'd0, R_SEC, 12'h040));        // KEY_ID = 0
        emit(rv_addi(R_T0, 5'd0, 1));             // LOAD_REQ (bit 0)
        emit(rv_sw(R_T0, R_SEC, 12'h048));        // KEY_LOAD_CTRL = 1
        emit_poll_mask(R_SEC, 12'h044, R_T0, 4);  // Wait until !cmd_busy? Wait: bit 2 is cmd_busy; wait until KEY_STATUS bit 2 == 0 or just poll? Actually KAC takes 3 cycles, let's insert 4 NOPs then write 4 key words
        // Wait: emit_poll_mask waited for bit2==1, let's instead wait 4 cycles cleanly with NOPs since KAC enters ST_EXEC_WAIT in 3 cycles
        pc_idx = pc_idx - 3; // overwrite the 3-instr poll with 4 NOPs
        emit(32'h0000_0013);
        emit(32'h0000_0013);
        emit(32'h0000_0013);
        emit(32'h0000_0013);

        emit_li(R_T0, 32'h0302_0100); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0706_0504); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0B0A_0908); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0F0E_0D0C); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_poll_bit0(R_SEC, 12'h044, R_T0);     // Wait KEY_STATUS.KEY_VALID == 1

        // Lock admin path permanently via SECURITY_CTRL.LOCK_ADMIN (bit 3)
        emit(rv_addi(R_T0, 5'd0, 9));             // SEC_EN=1 | LOCK_ADMIN=1
        emit(rv_sw(R_T0, R_SEC, 12'h000));

        // --------------------------------------------------------------------
        // Phase B2: Encryption #1 (4B AD + 16B PT)
        // --------------------------------------------------------------------
        emit(rv_sw(5'd0, R_SEC, 12'h018));        // CRYPTO_CONFIG = 0 (Encrypt)
        emit(rv_addi(R_T0, 5'd0, 4));
        emit(rv_sw(R_T0, R_SEC, 12'h01C));        // AD_LEN = 4
        emit(rv_addi(R_T0, 5'd0, 16));
        emit(rv_sw(R_T0, R_SEC, 12'h020));        // DATA_LEN = 16
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // CRYPTO_CTRL.START = 1

        // Stream 4B AD
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32); // IN_READY (bit 5)
        emit_li(R_T0, 32'hAABB_CCDD);
        emit(rv_sw(R_T0, R_SEC, 12'h024));        // CRYPTO_DATA_IN (AD)

        // Stream 16B PT (4 words)
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'h1122_3344); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h5566_7788); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h99AA_BBCC); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hDDEE_FF00); emit(rv_sw(R_T0, R_SEC, 12'h024));

        // Poll DONE (bit 2 = 4)
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);

        // Save Nonce, Ciphertext, Tag to DMEM
        emit(rv_lw(R_T0, R_SEC, 12'h06C)); emit(rv_sw(R_T0, R_DMEM, 12'h010));
        emit(rv_lw(R_T0, R_SEC, 12'h070)); emit(rv_sw(R_T0, R_DMEM, 12'h014));
        emit(rv_lw(R_T0, R_SEC, 12'h074)); emit(rv_sw(R_T0, R_DMEM, 12'h018));
        emit(rv_lw(R_T0, R_SEC, 12'h078)); emit(rv_sw(R_T0, R_DMEM, 12'h01C));

        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h020));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h024));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h028));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h02C));

        emit(rv_lw(R_T0, R_SEC, 12'h02C)); emit(rv_sw(R_T0, R_DMEM, 12'h030));
        emit(rv_lw(R_T0, R_SEC, 12'h030)); emit(rv_sw(R_T0, R_DMEM, 12'h034));
        emit(rv_lw(R_T0, R_SEC, 12'h034)); emit(rv_sw(R_T0, R_DMEM, 12'h038));
        emit(rv_lw(R_T0, R_SEC, 12'h038)); emit(rv_sw(R_T0, R_DMEM, 12'h03C));

        // --------------------------------------------------------------------
        // Phase B3: Valid Authenticated Decryption (recover PT)
        // --------------------------------------------------------------------
        emit(rv_lw(R_T0, R_DMEM, 12'h010)); emit(rv_sw(R_T0, R_SEC, 12'h0B0)); // RX_NONCE0..3
        emit(rv_lw(R_T0, R_DMEM, 12'h014)); emit(rv_sw(R_T0, R_SEC, 12'h0B4));
        emit(rv_lw(R_T0, R_DMEM, 12'h018)); emit(rv_sw(R_T0, R_SEC, 12'h0B8));
        emit(rv_lw(R_T0, R_DMEM, 12'h01C)); emit(rv_sw(R_T0, R_SEC, 12'h0BC));

        emit(rv_lw(R_T0, R_DMEM, 12'h030)); emit(rv_sw(R_T0, R_SEC, 12'h0C0)); // TAG_IN0..3
        emit(rv_lw(R_T0, R_DMEM, 12'h034)); emit(rv_sw(R_T0, R_SEC, 12'h0C4));
        emit(rv_lw(R_T0, R_DMEM, 12'h038)); emit(rv_sw(R_T0, R_SEC, 12'h0C8));
        emit(rv_lw(R_T0, R_DMEM, 12'h03C)); emit(rv_sw(R_T0, R_SEC, 12'h0CC));

        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h018));        // CRYPTO_CONFIG = 1 (Decrypt)
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START

        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hAABB_CCDD); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit(rv_lw(R_T0, R_DMEM, 12'h020)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h024)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h028)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h02C)); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h050));

        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h040));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h044));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h048));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h04C));

        // --------------------------------------------------------------------
        // Phase C1: Tampered Tag Decryption -> AUTH_FAIL & Quarantine Block
        // --------------------------------------------------------------------
        emit(rv_lw(R_T0, R_DMEM, 12'h030));
        emit(rv_addi(R_T0, R_T0, 1));             // Flip LSB of TAG_IN0
        emit(rv_sw(R_T0, R_SEC, 12'h0C0));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START

        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hAABB_CCDD); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit(rv_lw(R_T0, R_DMEM, 12'h020)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h024)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h028)); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit(rv_lw(R_T0, R_DMEM, 12'h02C)); emit(rv_sw(R_T0, R_SEC, 12'h024));

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h054));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h058)); // Must return 0 + bus error

        // --------------------------------------------------------------------
        // Phase C2: Key Readback & Unauthorized Key Load Attempt
        // --------------------------------------------------------------------
        emit(rv_lw(R_T0, R_SEC, 12'h050)); emit(rv_sw(R_T0, R_DMEM, 12'h05C)); // KEY_PROV_DATA read -> 0
        emit(rv_lw(R_T0, R_SEC, 12'h04C)); emit(rv_sw(R_T0, R_DMEM, 12'h060)); // KEY_EPOCH before
        emit(rv_addi(R_T0, 5'd0, 4));             // INVAL_REQ (bit 2) after LOCK_ADMIN
        emit(rv_sw(R_T0, R_SEC, 12'h048));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 1);  // Wait for READY (cmd_busy cleared)
        emit(rv_lw(R_T0, R_SEC, 12'h04C)); emit(rv_sw(R_T0, R_DMEM, 12'h064)); // KEY_EPOCH after
        emit(rv_lw(R_T0, R_SEC, 12'h044)); emit(rv_sw(R_T0, R_DMEM, 12'h068)); // KEY_STATUS

        // --------------------------------------------------------------------
        // Phase D: Second Encryption (Monotonic Nonce) & PRIV_DROP Denial
        // --------------------------------------------------------------------
        emit(rv_sw(5'd0, R_SEC, 12'h018));        // Encrypt
        emit(rv_sw(5'd0, R_SEC, 12'h01C));        // AD_LEN = 0
        emit(rv_sw(5'd0, R_SEC, 12'h020));        // DATA_LEN = 0
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START
        // Busy-state write test immediately while BUSY == 1:
        emit(rv_sw(R_T0, R_SEC, 12'h018));        // Write CRYPTO_CONFIG while busy -> s5_error
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit(rv_lw(R_T0, R_SEC, 12'h06C)); emit(rv_sw(R_T0, R_DMEM, 12'h06C)); // Nonce1 word0

        // Drop privilege to PRIV_UNTRUSTED (SECURITY_CTRL bit 1)
        emit(rv_addi(R_T0, 5'd0, 3));             // SEC_EN=1 | PRIV_DROP=1
        emit(rv_sw(R_T0, R_SEC, 12'h000));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // Attempt START while untrusted -> denied
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16); // Wait for CRYPTO_STATUS.ERR (bit 4)
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h070)); // CRYPTO_STATUS

        // Signal completion
        $display("[INFO] Program end pc=0x%08h", pc_idx * 4);
        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));                    // Halt loop

        // Release reset and run until R_DONE == 1 or timeout
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        begin
            int cyc;
            cyc = 0;
            while (cyc < 5000 && dut.u_cpu_core.u_register_file.regs[31] != 32'h0000_0001) begin
                @(posedge clk);
                cyc = cyc + 1;
            end
            repeat (10) @(posedge clk);
        end
        check_cond("RV32I software routine completed within timeout",
                   dut.u_cpu_core.u_register_file.regs[31] == 32'h0000_0001);

        // Verify Phase A
        check_eq32("SECURITY_VERSION == 0x0001_0000", dmem_word(0), 32'h0001_0000);
        check_eq32("SECURITY_CAPABILITY == 0x0000_000F", dmem_word(1), 32'h0000_000F);
        check_eq32("Normal DMEM write preserved", dmem_word(2), 32'hCAFE_BABE);

        // Verify Phase B (Encrypt + Decrypt round-trip)
        check_cond("Encrypt Nonce1 incremented monotonically",
                   dmem_word(16'h6C >> 2) == (dmem_word(16'h10 >> 2) + 32'd1));
        check_cond("Valid Decrypt CRYPTO_STATUS: DONE=1, AUTH_OK=1, AUTH_FAIL=0",
                   (dmem_word(16'h50 >> 2) & 32'h0000_008C) == 32'h0000_0084);
        check_eq32("Recovered PT[0] matches original", dmem_word(16'h40 >> 2), 32'h1122_3344);
        check_eq32("Recovered PT[1] matches original", dmem_word(16'h44 >> 2), 32'h5566_7788);
        check_eq32("Recovered PT[2] matches original", dmem_word(16'h48 >> 2), 32'h99AA_BBCC);
        check_eq32("Recovered PT[3] matches original", dmem_word(16'h4C >> 2), 32'hDDEE_FF00);

        // Verify Phase C (Security boundaries)
        check_cond("Tampered Decrypt CRYPTO_STATUS: DONE=1, AUTH_FAIL=1, AUTH_OK=0, OUT_VALID=0",
                   (dmem_word(16'h54 >> 2) & 32'h0000_00CC) == 32'h0000_000C);
        check_eq32("Tampered CRYPTO_DATA_OUT read quarantined (returns 0)",
                   dmem_word(16'h58 >> 2), 32'h0000_0000);
        check_eq32("Key readback (0x050) blocked (returns 0)",
                   dmem_word(16'h5C >> 2), 32'h0000_0000);
        check_eq32("Unauthorized key inval did not change KEY_EPOCH",
                   dmem_word(16'h64 >> 2), dmem_word(16'h60 >> 2));
        check_cond("Unauthorized key inval flagged CMD_DENIED (bit 3)",
                   (dmem_word(16'h68 >> 2) & 32'h0000_0008) == 32'h0000_0008);
        check_cond("PRIV_DROP crypto start denied (ERR=1)",
                   (dmem_word(16'h70 >> 2) & 32'h0000_0010) == 32'h0000_0010);
        check_cond($sformatf("Slave 5 bus error asserted on illegal/WO/unmapped/busy accesses (got=%0d >=4)", s5_err_events),
                   s5_err_events >= 4);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_rv32i_security_interface FAILED");
        $finish;
    end

endmodule
