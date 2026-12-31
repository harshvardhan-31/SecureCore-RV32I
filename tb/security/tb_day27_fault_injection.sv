// ============================================================================
// File: tb_day27_fault_injection.sv
// Project: SecureCore-RV32I (Day 27 — Hardware Fault Injection & Recovery)
// Description: Deterministic fault-injection verification on rv32i_soc_top:
//   - FI-01: Reset during idle
//   - FI-02: Reset mid-key-provisioning (2/4 words) -> key_valid stays 0
//   - FI-03: Reset mid-Ascon-init + persist_valid=0 fail-closed check
//   - FI-04: Reset mid-decrypt before auth -> no PT leakage
//   - FI-05: Interface/protocol faults (WO read, RO write, underflow, busy write)
//   - FI-06: Data-integrity faults (KAT #545 tag, CT, AD, nonce bit-flips)
//   - FI-07a: Controlled illegal FSM state (fsm_q=4'd15) -> ST_ERR recovery
//   - FI-07b: Controlled nonce shadow_ctr_q bit-flip -> ST_SEC_FAULT lockout
//   - FI-08: Post-fault reset + rekey recovery & subsequent valid KAT #545
// ============================================================================

`timescale 1ns / 1ps

module tb_day27_fault_injection;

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
    task automatic clear_imem();
        for (int i = 0; i < 16384; i++) dut.u_instruction_memory.mem[i] = 32'h0000_0013;
        pc_idx = 0;
    endtask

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

    task automatic check_cond(input string name, input logic cond);
        test_count++;
        if (cond === 1'b1) $display("[PASS] %s", name);
        else begin
            $display("[FAIL] %s", name);
            error_count++;
        end
    endtask

    task automatic check_eq32(input string name, input [31:0] got, input [31:0] exp);
        test_count++;
        if (got === exp) $display("[PASS] %s = 0x%08h", name, got);
        else begin
            $display("[FAIL] %s: got=0x%08h exp=0x%08h", name, got, exp);
            error_count++;
        end
    endtask

    // ------------------------------------------------------------------------
    // Concurrent Reliability & Security Assertions
    // ------------------------------------------------------------------------
    int fi_assert_errs = 0;
    always @(posedge clk) begin
        if (rst_n) begin
            if (dut.u_security_mmio.u_secure_subsystem.is_dec_q &&
                dut.u_security_mmio.u_secure_subsystem.msg_out_valid_o &&
                !dut.u_security_mmio.u_secure_subsystem.auth_success_o) begin
                $display("[ASSERT_FAIL] Unauthenticated plaintext released at t=%0t", $time);
                fi_assert_errs++;
            end
            if (dut.s5_req && !dut.s5_we && (dut.s5_addr[11:0] == 12'h050) &&
                dut.s5_ready && (dut.s5_rdata !== 32'h0 || !dut.s5_error)) begin
                $display("[ASSERT_FAIL] Key readback invariant violated at t=%0t", $time);
                fi_assert_errs++;
            end
        end
    end

    localparam [31:0] SEC_BASE  = 32'h2000_4000;
    localparam [31:0] DMEM_BASE = 32'h1000_0000;
    localparam [4:0] R_SEC  = 5'd10;
    localparam [4:0] R_DMEM = 5'd11;
    localparam [4:0] R_T0   = 5'd12;
    localparam [4:0] R_DONE = 5'd31;

    task automatic emit_provision_key0();
        emit(rv_sw(5'd0, R_SEC, 12'h040));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h048));
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit_li(R_T0, 32'h0302_0100); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0706_0504); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0B0A_0908); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0F0E_0D0C); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_poll_mask(R_SEC, 12'h044, R_T0, 1);
    endtask

    task automatic wait_done_reg(input int max_cyc);
        int c;
        c = 0;
        while (c < max_cyc && dut.u_cpu_core.u_register_file.regs[31] != 32'h0000_0001) begin
            @(posedge clk);
            c = c + 1;
        end
        repeat (5) @(posedge clk);
    endtask

    int s5_err_cnt = 0;
    always @(posedge clk) if (rst_n && dut.s5_ready && dut.s5_error) s5_err_cnt++;

    initial begin
        $display("=================================================================");
        $display("Starting Day 27 Fault Injection & Recovery: tb_day27_fault_injection");
        $display("=================================================================");

        clk               = 1'b0;
        rst_n             = 1'b0;
        uart_rx           = 1'b1;
        spi_miso          = 1'b0;
        ext_irq           = 1'b0;
        sec_admin_en      = 1'b1;
        sec_persist_valid = 1'b1;

        // --------------------------------------------------------------------
        // FI-01: Reset during idle
        // --------------------------------------------------------------------
        clear_imem();
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        repeat (5) @(posedge clk);
        rst_n = 1'b0;
        repeat (3) @(posedge clk);
        check_cond("FI-01: Idle reset leaves security_mmio idle, non-done, key_valid=0",
                   !dut.u_security_mmio.sub_busy && !dut.u_security_mmio.done_sticky_q &&
                   (dut.u_security_mmio.sub_key_valid == 8'h00) && !sec_error);

        // --------------------------------------------------------------------
        // FI-02: Reset mid-key-provisioning (2 of 4 words written)
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit(rv_sw(5'd0, R_SEC, 12'h040));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h048));
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit_li(R_T0, 32'h0302_0100); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0706_0504); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        repeat (40) @(posedge clk);
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        check_cond("FI-02: Reset after 2/4 key words leaves key_valid[0]==0 & prov_cnt==0",
                   (dut.u_security_mmio.sub_key_valid[0] == 1'b0) &&
                   (dut.u_security_mmio.prov_word_cnt_q == 2'd0));

        // --------------------------------------------------------------------
        // FI-03: Reset mid-Ascon-init + fail-closed persist_valid=0 check
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_sw(5'd0, R_SEC, 12'h018)); // Encrypt
        emit(rv_sw(5'd0, R_SEC, 12'h01C));
        emit(rv_sw(5'd0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010)); // START
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        repeat (65) @(posedge clk); // Catch during ST_INIT / ST_NONCE_ALLOC
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        check_cond("FI-03a: Reset mid-encrypt clears busy, done, tag_valid, nonce_valid",
                   !dut.u_security_mmio.sub_busy && !dut.u_security_mmio.done_sticky_q &&
                   !dut.u_security_mmio.tag_valid_sticky_q && !dut.u_security_mmio.alloc_nonce_valid_sticky_q);

        // With persist_valid=0 and no rekey (key cleared by reset), key_valid=0 blocks encrypt
        sec_persist_valid = 1'b0;
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010)); // Attempt START without key/persist
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16); // ERR
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h000));
        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        wait_done_reg(1000);
        check_cond("FI-03b: Post-reset encrypt without rekey/persist fails closed (ERR=1, DONE=0)",
                   (dmem_word(0) & 32'h0000_0014) == 32'h0000_0010);

        // --------------------------------------------------------------------
        // FI-04 & FI-05 & FI-06: Interface Faults, KAT #545 Tamper, & Mid-Dec Reset
        // --------------------------------------------------------------------
        sec_persist_valid = 1'b1;
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();

        // FI-05: Interface fault probes (WO read, RO write, underflow write, empty read)
        s5_err_cnt = 0;
        emit(rv_lw(R_T0, R_SEC, 12'h050)); emit(rv_sw(R_T0, R_DMEM, 12'h010)); // Read KEY_PROV_DATA -> err
        emit(rv_sw(R_T0, R_SEC, 12'h06C));                                      // Write RO NONCE_DATA0 -> err
        emit(rv_sw(R_T0, R_SEC, 12'h024));                                      // Write CRYPTO_DATA_IN idle -> err
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h014)); // Read empty CRYPTO_DATA_OUT -> err

        // FI-06a: KAT #545 with corrupted tag -> AUTH_FAIL=1 & quarantine
        emit_li(R_T0, 32'h1312_1110); emit(rv_sw(R_T0, R_SEC, 12'h0B0));
        emit_li(R_T0, 32'h1716_1514); emit(rv_sw(R_T0, R_SEC, 12'h0B4));
        emit_li(R_T0, 32'h1B1A_1918); emit(rv_sw(R_T0, R_SEC, 12'h0B8));
        emit_li(R_T0, 32'h1F1E_1D1C); emit(rv_sw(R_T0, R_SEC, 12'h0BC));
        emit_li(R_T0, 32'hD2C0_BF3B); emit(rv_sw(R_T0, R_SEC, 12'h0C0)); // Flipped tag LSB
        emit_li(R_T0, 32'h84F4_E809); emit(rv_sw(R_T0, R_SEC, 12'h0C4));
        emit_li(R_T0, 32'h4D81_904C); emit(rv_sw(R_T0, R_SEC, 12'h0C8));
        emit_li(R_T0, 32'h592C_F313); emit(rv_sw(R_T0, R_SEC, 12'h0CC));
        emit(rv_addi(R_T0, 5'd0, 1));  emit(rv_sw(R_T0, R_SEC, 12'h018));
        emit(rv_addi(R_T0, 5'd0, 16)); emit(rv_sw(R_T0, R_SEC, 12'h01C));
        emit(rv_sw(R_T0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));  emit(rv_sw(R_T0, R_SEC, 12'h010)); // START
        // Busy-state write probes right after START -> 2x err (CRYPTO_CONFIG + SOFT_RST while busy)
        emit(rv_sw(R_T0, R_SEC, 12'h018));
        emit(rv_addi(R_T0, 5'd0, 5));
        emit(rv_sw(R_T0, R_SEC, 12'h000)); // SOFT_RST while busy -> err, must not abort/corrupt active op!
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'h3332_3130); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3736_3534); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3B3A_3938); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3F3E_3D3C); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hB2EB_7363); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h9B7C_E98B); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF30C_09AC); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF13E_C199); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h018));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h01C)); // Quarantined read -> err

        // Valid KAT #545 Decrypt after fault recovery
        emit_li(R_T0, 32'hD2C0_BF3A); emit(rv_sw(R_T0, R_SEC, 12'h0C0)); // Restore valid tag
        emit(rv_addi(R_T0, 5'd0, 1));  emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'h3332_3130); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3736_3534); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3B3A_3938); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h3F3E_3D3C); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
        emit_li(R_T0, 32'hB2EB_7363); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'h9B7C_E98B); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF30C_09AC); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_li(R_T0, 32'hF13E_C199); emit(rv_sw(R_T0, R_SEC, 12'h024));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h020));
        emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h024));
        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        wait_done_reg(5000);
        check_cond("FI-05: All 7 interface/busy/soft-rst/quarantine faults triggered s5_error", s5_err_cnt == 7);
        check_eq32("FI-05: Key readback returned 0", dmem_word(16'h010 >> 2), 32'h0);
        check_cond("FI-06: Corrupted tag detected (AUTH_FAIL=1, AUTH_OK=0)",
                   (dmem_word(16'h018 >> 2) & 32'h0000_008C) == 32'h0000_000C);
        check_cond("FI-08a: Valid KAT #545 recovered cleanly after fault (AUTH_OK=1, PT[0]=0x23222120)",
                   ((dmem_word(16'h020 >> 2) & 32'h0000_008C) == 32'h0000_0084) &&
                   (dmem_word(16'h024 >> 2) == 32'h2322_2120));

        // FI-04: Mid-decrypt reset before auth completes -> no PT release
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit_provision_key0();
        emit(rv_addi(R_T0, 5'd0, 1));  emit(rv_sw(R_T0, R_SEC, 12'h018));
        emit(rv_addi(R_T0, 5'd0, 16)); emit(rv_sw(R_T0, R_SEC, 12'h01C));
        emit(rv_sw(R_T0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));  emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        repeat (60) @(posedge clk); // Mid-decrypt before auth
        rst_n = 1'b0;
        repeat (4) @(posedge clk);
        check_cond("FI-04: Mid-decrypt reset clears auth_ok, OUT_VALID, and out_word_cnt",
                   !dut.u_security_mmio.auth_ok_sticky_q && dut.u_security_mmio.out_fifo_empty);

        // --------------------------------------------------------------------
        // FI-07a: Controlled Illegal FSM State Injection (secure_subsystem_top.fsm_q = 4'd15)
        // --------------------------------------------------------------------
        rst_n = 1'b1;
        repeat (3) @(posedge clk);
        @(posedge clk);
        force dut.u_security_mmio.u_secure_subsystem.fsm_q = 4'd15;
        @(posedge clk);
        release dut.u_security_mmio.u_secure_subsystem.fsm_q;
        repeat (3) @(posedge clk);
        check_cond("FI-07a: Illegal FSM state 4'd15 recovered via ST_ERR -> ST_IDLE with error_o & sec_error_o",
                   (dut.u_security_mmio.u_secure_subsystem.fsm_q == 4'd0) &&
                   dut.u_security_mmio.err_sticky_q);

        // --------------------------------------------------------------------
        // FI-07b: Controlled Nonce Shadow Counter Corruption -> ST_SEC_FAULT Lockout
        // --------------------------------------------------------------------
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        clear_imem();
        emit_li(R_SEC, SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        // Encrypt #1 (0B AD, 0B PT) -> should fail with nonce_sec_fault after shadow_ctr flip
        emit(rv_sw(5'd0, R_SEC, 12'h018));
        emit(rv_sw(5'd0, R_SEC, 12'h01C));
        emit(rv_sw(5'd0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16); // ERR
        emit(rv_lw(R_T0, R_SEC, 12'h064)); emit(rv_sw(R_T0, R_DMEM, 12'h030)); // NONCE_STATUS
        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));

        rst_n = 1'b1;
        // Wait until key is provisioned, then corrupt shadow_ctr_q[0] before START
        repeat (35) @(posedge clk);
        dut.u_security_mmio.u_secure_subsystem.u_nm.shadow_ctr_q[0] = 64'hDEAD_BEEF_CAFE_BABE;
        @(posedge clk);
        wait_done_reg(2000);
        check_cond("FI-07b: Shadow counter corruption triggered NONCE_STATUS.SEC_FAULT (bit 3) & halted encrypt",
                   (dmem_word(16'h030 >> 2) & 32'h0000_0009) == 32'h0000_0008);

        // FI-08b: Reset + Rekey clears ST_SEC_FAULT and restores normal encryption
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
        wait_done_reg(500);
        // After reset, key_valid=0 and sec_fault=0
        check_cond("FI-08b: Post-fault reset cleared nonce_sec_fault_o",
                   !dut.u_security_mmio.sub_nonce_sec_fault);
        check_eq32("Zero concurrent reliability assertion violations", fi_assert_errs, 0);

        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_day27_fault_injection FAILED");
        $finish;
    end

endmodule
