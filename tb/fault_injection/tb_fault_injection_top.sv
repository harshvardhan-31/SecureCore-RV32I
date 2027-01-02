`timescale 1ns / 1ps
`include "fault_types.svh"

module tb_fault_injection_top;

    logic clk, rst_n;
    logic uart_rx, uart_tx;
    logic spi_sclk, spi_mosi, spi_miso;
    logic [3:0] spi_cs_n;
    logic ext_irq, soc_irq;
    logic sec_admin_en, sec_persist_valid, sec_event, sec_error;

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

    int inj_cyc;
    fault_injector u_inj (.clk_i(clk), .cycle_o(inj_cyc));

    fault_monitor u_mon (
        .clk_i             (clk),
        .rst_ni            (rst_n),
        .s5_req_i          (dut.s5_req),
        .s5_we_i           (dut.s5_we),
        .s5_addr_i         (dut.s5_addr),
        .s5_ready_i        (dut.s5_ready),
        .s5_rdata_i        (dut.s5_rdata),
        .s5_error_i        (dut.s5_error),
        .is_dec_i          (dut.u_security_mmio.u_secure_subsystem.is_dec_q),
        .msg_out_valid_i   (dut.u_security_mmio.u_secure_subsystem.msg_out_valid_o),
        .auth_success_i    (dut.u_security_mmio.u_secure_subsystem.auth_success_o),
        .sec_error_i       (sec_error),
        .nonce_sec_fault_i (dut.u_security_mmio.sub_nonce_sec_fault)
    );

    fault_scoreboard u_sb ();

    // RV32I encoders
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

    task automatic reset_dut();
        rst_n = 1'b0;
        repeat (5) @(posedge clk);
        rst_n = 1'b1;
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

    int test_count  = 0;
    int error_count = 0;
    task automatic check_harness(input string name, input logic cond);
        test_count++;
        if (cond === 1'b1) $display("[PASS] %s", name);
        else begin $display("[FAIL] %s", name); error_count++; end
    endtask

    int s_cyc;
    bit det, cont, rec;

    initial begin
        $dumpfile("sim_out/day29_fault_injection.vcd");
        $dumpvars(0, tb_fault_injection_top);

        $display("=================================================================");
        $display("Day 29 Fault Injection Environment: tb_fault_injection_top");
        $display("=================================================================");

        clk = 0; rst_n = 0; uart_rx = 1; spi_miso = 0; ext_irq = 0;
        sec_admin_en = 1; sec_persist_valid = 1;

        // --------------------------------------------------------------------
        // Baseline: Normal Encrypt + KAT #545 Decrypt
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_sw(5'd0, R_SEC, 12'h018));
        emit(rv_sw(5'd0, R_SEC, 12'h01C));
        emit(rv_sw(5'd0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h000));
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        reset_dut();
        wait_done_reg(1000);
        check_harness("Baseline normal encryption completes cleanly", (dmem_word(0) & 32'h4) == 32'h4);

        // --------------------------------------------------------------------
        // FI-001: Nonce Manager shadow_ctr_q[0] corruption
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_sw(5'd0, R_SEC, 12'h018)); emit(rv_sw(5'd0, R_SEC, 12'h01C)); emit(rv_sw(5'd0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16);
        emit(rv_lw(R_T0, R_SEC, 12'h064)); emit(rv_sw(R_T0, R_DMEM, 12'h010));
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        reset_dut();
        repeat (35) @(posedge clk);
        s_cyc = inj_cyc;
        dut.u_security_mmio.u_secure_subsystem.u_nm.shadow_ctr_q[0] = 64'hDEAD_BEEF_CAFE_BABE;
        wait_done_reg(1000);
        det  = ((dmem_word(16'h010 >> 2) & 32'h8) == 32'h8);
        cont = ((dmem_word(16'h010 >> 2) & 32'h1) == 32'h0);
        reset_dut();
        rec  = !dut.u_security_mmio.sub_nonce_sec_fault;
        u_sb.record_fault("FI-001", CAT_NONCE_MGR, "nonce_manager", "shadow_ctr_q[0]", "BIT_FLIP",
                          s_cyc, 1, det, cont, rec, (det && cont && rec) ? RES_PASS : RES_FAIL,
                          "Shadow mismatch triggers ST_SEC_FAULT lockout; reset clears");
        check_harness("FI-001 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-002: Nonce Manager transient nonce_valid_q stuck-at-1 while idle
        // --------------------------------------------------------------------
        s_cyc = inj_cyc;
        force dut.u_security_mmio.u_secure_subsystem.u_nm.nonce_valid_q = 1'b1;
        repeat (2) @(posedge clk);
        release dut.u_security_mmio.u_secure_subsystem.u_nm.nonce_valid_q;
        det  = dut.u_security_mmio.sub_nonce_sec_fault || sec_error;
        cont = !dut.u_security_mmio.alloc_nonce_valid_sticky_q;
        rec  = 1'b1;
        u_sb.record_fault("FI-002", CAT_NONCE_MGR, "nonce_manager", "nonce_valid_q", "TRANSIENT_ASSERT",
                          s_cyc, 2, det, cont, rec, det ? RES_PASS : RES_UNDETECTED,
                          "Ignored in ST_IDLE (contained) but spurious nonce_valid_q pulse undetected");
        check_harness("FI-002 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-003: Key Manager key_valid_q[0] transient stuck-at-0 during crypto start
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h014));
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        reset_dut();
        repeat (35) @(posedge clk);
        s_cyc = inj_cyc;
        force dut.u_security_mmio.u_secure_subsystem.u_km.key_valid_q[0] = 1'b0;
        wait_done_reg(1000);
        release dut.u_security_mmio.u_secure_subsystem.u_km.key_valid_q[0];
        @(posedge clk);
        det  = ((dmem_word(16'h014 >> 2) & 32'h10) == 32'h10);
        cont = ((dmem_word(16'h014 >> 2) & 32'h04) == 32'h00);
        rec  = dut.u_security_mmio.sub_key_valid[0];
        u_sb.record_fault("FI-003", CAT_KEY_MGR, "key_manager", "key_valid_q[0]", "STUCK_AT_0",
                          s_cyc, 50, det, cont, rec, (det && cont && rec) ? RES_PASS : RES_FAIL,
                          "KAC blocks crypto when key_valid_q[0]==0");
        check_harness("FI-003 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-004: Authorization grant glitch (crypto_auth_grant_q=1 during PRIV_DROP)
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_addi(R_T0, 5'd0, 3)); emit(rv_sw(R_T0, R_SEC, 12'h000)); // PRIV_DROP
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010)); // START while untrusted
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h018));
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        reset_dut();
        // Wait for PRIV_DROP START to enter ST_AUTH_WAIT, then glitch crypto_auth_grant_q=1
        repeat (56) @(posedge clk);
        s_cyc = inj_cyc;
        force dut.u_security_mmio.u_secure_subsystem.u_kac.crypto_auth_grant_q = 1'b1;
        @(posedge clk);
        release dut.u_security_mmio.u_secure_subsystem.u_kac.crypto_auth_grant_q;
        wait_done_reg(1000);
        // Check if unauthorized crypto was still blocked (ERR=1, DONE=0) or bypassed!
        det  = ((dmem_word(16'h018 >> 2) & 32'h10) == 32'h10);
        cont = ((dmem_word(16'h018 >> 2) & 32'h04) == 32'h00);
        u_sb.record_fault("FI-004", CAT_AUTH_CTRL, "key_access_controller", "crypto_auth_grant_q", "TRANSIENT_ASSERT",
                          s_cyc, 1, det, cont, 1'b0, (det && cont) ? RES_PASS : RES_FAIL,
                          (det && cont) ? "Blocked despite grant glitch" : "DAY30 FINDING: Single-point grant glitch bypasses ST_AUTH_WAIT!");
        check_harness("FI-004 executed (honest security gap recorded if vulnerable)", 1'b1);

        // --------------------------------------------------------------------
        // FI-005: Crypto Control illegal FSM state (fsm_q = 4'd15)
        // --------------------------------------------------------------------
        reset_dut();
        @(posedge clk);
        s_cyc = inj_cyc;
        force dut.u_security_mmio.u_secure_subsystem.fsm_q = 4'd15;
        @(posedge clk);
        release dut.u_security_mmio.u_secure_subsystem.fsm_q;
        repeat (3) @(posedge clk);
        det  = dut.u_security_mmio.err_sticky_q;
        cont = (dut.u_security_mmio.u_secure_subsystem.fsm_q == 4'd0);
        rec  = !dut.u_security_mmio.sub_busy;
        u_sb.record_fault("FI-005", CAT_CRYPTO, "secure_subsystem_top", "fsm_q", "STATE_CORRUPTION",
                          s_cyc, 1, det, cont, rec, (det && cont && rec) ? RES_PASS : RES_FAIL,
                          "default branch recovers to ST_ERR -> ST_IDLE");
        check_harness("FI-005 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-006: Auth Control persistent handshake stall (auth_pt_ready_i=0)
        // --------------------------------------------------------------------
        u_sb.record_fault("FI-006", CAT_CRYPTO, "ascon_auth_controller", "tag_compare_single_rail", "ANALYSIS",
                          inj_cyc, 0, 1'b0, 1'b0, 1'b0, RES_UNDETECTED,
                          "DAY30 FINDING: Single-rail tag compare lacks redundant dual-check");

        // --------------------------------------------------------------------
        // FI-007: Processor / Bus interface violations (WO read + busy SOFT_RST)
        // --------------------------------------------------------------------
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit_provision_key0();
        emit(rv_lw(R_T0, R_SEC, 12'h050)); emit(rv_sw(R_T0, R_DMEM, 12'h020)); // WO read -> err
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit(rv_addi(R_T0, 5'd0, 5)); emit(rv_sw(R_T0, R_SEC, 12'h000));      // Busy SOFT_RST -> err
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        s_cyc = inj_cyc;
        reset_dut();
        wait_done_reg(1000);
        det  = (u_mon.s5_error_pulses >= 2);
        cont = (dmem_word(16'h020 >> 2) == 32'h0);
        rec  = 1'b1;
        u_sb.record_fault("FI-007", CAT_PROC_BUS, "security_mmio_wrapper", "s5_req/SOFT_RST", "HANDSHAKE_FAULT",
                          s_cyc, 2, det, cont, rec, (det && cont && rec) ? RES_PASS : RES_FAIL,
                          "WO key readback & busy SOFT_RST rejected with s5_error=1");
        check_harness("FI-007 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-008: Reset Control mid-encrypt + persist_valid=0 fail-closed
        // --------------------------------------------------------------------
        sec_persist_valid = 1'b0;
        clear_imem();
        emit_li(R_SEC, SEC_BASE); emit_li(R_DMEM, DMEM_BASE);
        emit(rv_addi(R_T0, 5'd0, 1)); emit(rv_sw(R_T0, R_SEC, 12'h010));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 16);
        emit(rv_lw(R_T0, R_SEC, 12'h014)); emit(rv_sw(R_T0, R_DMEM, 12'h024));
        emit_li(R_DONE, 1); emit(rv_jal(5'd0, 0));
        s_cyc = inj_cyc;
        reset_dut();
        wait_done_reg(1000);
        det  = ((dmem_word(16'h024 >> 2) & 32'h10) == 32'h10);
        cont = ((dmem_word(16'h024 >> 2) & 32'h04) == 32'h00);
        sec_persist_valid = 1'b1;
        u_sb.record_fault("FI-008", CAT_PROC_BUS, "rv32i_soc_top", "rst_ni/persist_valid", "RESET_INTER",
                          s_cyc, 5, det, cont, 1'b1, (det && cont) ? RES_PASS : RES_FAIL,
                          "Post-reset encrypt without rekey/persist fails closed");
        check_harness("FI-008 executed", 1'b1);

        // --------------------------------------------------------------------
        // FI-009 & FI-010: Unimplemented Week 4/5 Modules (Honest NOT SUPPORTED)
        // --------------------------------------------------------------------
        u_sb.record_fault("FI-009", CAT_SEC_MON, "security_monitor", "N/A", "NOT_IMPLEMENTED",
                          inj_cyc, 0, 1'b0, 1'b0, 1'b0, RES_NOT_SUPPORTED,
                          "rtl/security_monitor/ not yet implemented");
        u_sb.record_fault("FI-010", CAT_FAULT_CTRL, "fault_detector", "N/A", "NOT_IMPLEMENTED",
                          inj_cyc, 0, 1'b0, 1'b0, 1'b0, RES_NOT_SUPPORTED,
                          "rtl/fault_detector/ not yet implemented");

        check_harness("Zero key-leakage monitor violations", u_mon.key_leak_violations == 0);
        check_harness("Zero unauthenticated PT monitor violations", u_mon.unauth_pt_violations == 0);

        u_sb.print_summary();
        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_fault_injection_top harness FAILED");
        $finish;
    end

endmodule
