// ============================================================================
// File: tb_day26_system_performance.sv
// Project: SecureCore-RV32I (Day 26 — System-Level Performance Characterization)
// Description: Reproducible performance benchmark suite measuring:
//   1. Processor baseline ALU + DMEM loop throughput
//   2. Security subsystem key provisioning latency
//   3. Short-message (0B AD, 16B PT) encryption (accel-only vs E2E CPU)
//   4. Medium-message (16B AD, 64B PT) encryption (accel-only vs E2E CPU)
//   5. Long-message (16B AD, 128B PT) encryption (accel-only vs E2E CPU)
//   6. Valid NIST KAT #545 decryption (16B AD, 16B CT)
//   7. Invalid-tag rejection latency (16B AD, 16B CT)
//   8. Repeated back-to-back encryptions (4 x 16B PT)
//   9. Non-blocking CPU co-execution cycles during active Ascon operation
// ============================================================================

`timescale 1ns / 1ps

module tb_day26_system_performance;

    logic clk;
    logic rst_n;
    logic uart_rx, uart_tx;
    logic spi_sclk, spi_mosi, spi_miso;
    logic [3:0] spi_cs_n;
    logic ext_irq, soc_irq;
    logic sec_admin_en, sec_persist_valid, sec_event, sec_error;

    always #5 clk = ~clk; // 100 MHz (10 ns period)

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
    function automatic logic [31:0] rv_bne(input [4:0] rs1, input [4:0] rs2, input integer offset);
        rv_bne = {offset[12], offset[10:5], rs2, rs1, 3'b001, offset[4:1], offset[11], 7'b1100011};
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
    // Cycle & Performance Assertions
    // ------------------------------------------------------------------------
    int cycle_cnt;
    int s5_tx_cnt;
    int perf_assert_errs = 0;

    always @(posedge clk) begin
        if (rst_n) begin
            cycle_cnt <= cycle_cnt + 1;
            if (dut.s5_req && dut.s5_ready) s5_tx_cnt <= s5_tx_cnt + 1;

            // Performance assertion: ready_o and done_o must not contradict busy_o
            if (dut.u_security_mmio.sub_done && !dut.u_security_mmio.sub_busy) begin
                $display("[PERF_ASSERT_FAIL] sub_done asserted while sub_busy=0 at cyc=%0d", cycle_cnt);
                perf_assert_errs++;
            end
        end
    end

    localparam [31:0] SEC_BASE  = 32'h2000_4000;
    localparam [31:0] DMEM_BASE = 32'h1000_0000;

    localparam [4:0] R_SEC  = 5'd10;
    localparam [4:0] R_DMEM = 5'd11;
    localparam [4:0] R_T0   = 5'd12;
    localparam [4:0] R_T1   = 5'd13;
    localparam [4:0] R_T2   = 5'd14;
    localparam [4:0] R_MARK = 5'd30;
    localparam [4:0] R_DONE = 5'd31;

    // Emit milestone marker write to x30 (triggers cycle capture in TB)
    task automatic emit_mark(input integer m);
        emit(rv_addi(R_MARK, 5'd0, m));
    endtask

    // Emit encryption of ad_bytes + pt_bytes (multiples of 4) with markers
    task automatic emit_encrypt_bench(input integer ad_bytes, input integer pt_bytes, input integer mark_base);
        int ad_words, pt_words, ad_blks, pt_blks, w;
        ad_words = ad_bytes / 4;
        pt_words = pt_bytes / 4;

        emit_mark(mark_base); // E2E start
        emit(rv_sw(5'd0, R_SEC, 12'h018));        // Encrypt
        emit_li(R_T0, ad_bytes);  emit(rv_sw(R_T0, R_SEC, 12'h01C));
        emit_li(R_T0, pt_bytes);  emit(rv_sw(R_T0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START
        emit_mark(mark_base + 1);                 // Accel start

        // Stream AD in chunks of 4 words
        for (w = 0; w < ad_words; w++) begin
            if ((w % 4) == 0) emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
            emit_li(R_T0, 32'hA000_0000 + w);
            emit(rv_sw(R_T0, R_SEC, 12'h024));
        end

        // Stream PT in chunks of 4 words
        for (w = 0; w < pt_words; w++) begin
            if ((w % 4) == 0) emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
            emit_li(R_T0, 32'h1000_0000 + w);
            emit(rv_sw(R_T0, R_SEC, 12'h024));
        end

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit_mark(mark_base + 2);                 // Accel done

        // Read CT + Tag + Nonce
        for (w = 0; w < pt_words; w++) begin
            emit(rv_lw(R_T0, R_SEC, 12'h028));
            emit(rv_sw(R_T0, R_DMEM, (w % 16) * 4));
        end
        emit(rv_lw(R_T0, R_SEC, 12'h02C));
        emit(rv_lw(R_T0, R_SEC, 12'h030));
        emit(rv_lw(R_T0, R_SEC, 12'h034));
        emit(rv_lw(R_T0, R_SEC, 12'h038));
        emit(rv_lw(R_T0, R_SEC, 12'h06C));
        emit_mark(mark_base + 3);                 // E2E done
    endtask

    // Emit KAT #545 decrypt (valid or tampered tag)
    task automatic emit_kat545_dec_bench(input bit bad_tag, input integer mark_base);
        emit_mark(mark_base);
        emit_li(R_T0, 32'h1312_1110); emit(rv_sw(R_T0, R_SEC, 12'h0B0));
        emit_li(R_T0, 32'h1716_1514); emit(rv_sw(R_T0, R_SEC, 12'h0B4));
        emit_li(R_T0, 32'h1B1A_1918); emit(rv_sw(R_T0, R_SEC, 12'h0B8));
        emit_li(R_T0, 32'h1F1E_1D1C); emit(rv_sw(R_T0, R_SEC, 12'h0BC));

        emit_li(R_T0, bad_tag ? 32'hD2C0_BF3B : 32'hD2C0_BF3A); emit(rv_sw(R_T0, R_SEC, 12'h0C0));
        emit_li(R_T0, 32'h84F4_E809); emit(rv_sw(R_T0, R_SEC, 12'h0C4));
        emit_li(R_T0, 32'h4D81_904C); emit(rv_sw(R_T0, R_SEC, 12'h0C8));
        emit_li(R_T0, 32'h592C_F313); emit(rv_sw(R_T0, R_SEC, 12'h0CC));

        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h018));
        emit(rv_addi(R_T0, 5'd0, 16));
        emit(rv_sw(R_T0, R_SEC, 12'h01C));
        emit(rv_sw(R_T0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START
        emit_mark(mark_base + 1);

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

        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);  // DONE
        emit_mark(mark_base + 2);
        emit(rv_lw(R_T0, R_SEC, 12'h014));
        emit(rv_sw(R_T0, R_DMEM, bad_tag ? 12'h104 : 12'h100));
        if (!bad_tag) begin
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h110));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h114));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h118));
            emit(rv_lw(R_T0, R_SEC, 12'h028)); emit(rv_sw(R_T0, R_DMEM, 12'h11C));
        end
        emit_mark(mark_base + 3);
    endtask

    int mark_cyc[0:63];
    int mark_s5[0:63];
    logic [31:0] prev_mark;

    initial begin
        $display("=================================================================");
        $display("Starting Day 26 Performance Benchmark: tb_day26_system_performance");
        $display("=================================================================");

        clk               = 1'b0;
        rst_n             = 1'b0;
        uart_rx           = 1'b1;
        spi_miso          = 1'b0;
        ext_irq           = 1'b0;
        sec_admin_en      = 1'b1;
        sec_persist_valid = 1'b1;
        cycle_cnt         = 0;
        s5_tx_cnt         = 0;
        prev_mark         = 32'h0;
        for (int i = 0; i < 64; i++) begin mark_cyc[i] = 0; mark_s5[i] = 0; end

        for (int i = 0; i < 16384; i++) dut.u_instruction_memory.mem[i] = 32'h0000_0013;

        pc_idx = 0;
        emit_li(R_SEC,  SEC_BASE);
        emit_li(R_DMEM, DMEM_BASE);

        // 1. CPU Baseline: 16-iteration ALU + DMEM store loop
        emit_mark(1);
        emit(rv_addi(R_T0, 5'd0, 16));
        emit(rv_addi(R_T1, 5'd0, 0));
        begin
            int lp;
            lp = pc_idx;
            emit(rv_sw(R_T1, R_DMEM, 12'h080));
            emit(rv_addi(R_T1, R_T1, 1));
            emit(rv_bne(R_T1, R_T0, (lp - pc_idx) * 4));
        end
        emit_mark(2);

        // 2. Key Provisioning Initialization (Slot 0)
        emit_mark(3);
        emit(rv_sw(5'd0, R_SEC, 12'h040));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit(rv_sw(R_T0, R_SEC, 12'h048));
        emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013); emit(32'h0000_0013);
        emit_li(R_T0, 32'h0302_0100); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0706_0504); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0B0A_0908); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_li(R_T0, 32'h0F0E_0D0C); emit(rv_sw(R_T0, R_SEC, 12'h050));
        emit_poll_mask(R_SEC, 12'h044, R_T0, 1);
        emit_mark(4);

        // 3. Short Encrypt: 0B AD, 16B PT (marks 10..13)
        emit_encrypt_bench(0, 16, 10);

        // 4. Medium Encrypt: 16B AD, 64B PT (marks 14..17)
        emit_encrypt_bench(16, 64, 14);

        // 5. Long Encrypt: 16B AD, 128B PT (marks 18..21)
        emit_encrypt_bench(16, 128, 18);

        // 6. Valid NIST KAT #545 Decrypt: 16B AD, 16B CT (marks 22..25)
        emit_kat545_dec_bench(1'b0, 22);

        // 7. Invalid Tag Decrypt: 16B AD, 16B CT (marks 26..29)
        emit_kat545_dec_bench(1'b1, 26);

        // 8. Repeated 4x 16B Encryptions (marks 30..31)
        emit_mark(30);
        for (int r = 0; r < 4; r++) begin
            emit(rv_sw(5'd0, R_SEC, 12'h018));
            emit(rv_sw(5'd0, R_SEC, 12'h01C));
            emit(rv_addi(R_T0, 5'd0, 16));
            emit(rv_sw(R_T0, R_SEC, 12'h020));
            emit(rv_addi(R_T0, 5'd0, 1));
            emit(rv_sw(R_T0, R_SEC, 12'h010));
            emit_poll_mask(R_SEC, 12'h014, R_T0, 32);
            emit(rv_sw(R_T0, R_SEC, 12'h024));
            emit(rv_sw(R_T0, R_SEC, 12'h024));
            emit(rv_sw(R_T0, R_SEC, 12'h024));
            emit(rv_sw(R_T0, R_SEC, 12'h024));
            emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        end
        emit_mark(31);

        // 9. CPU Co-Execution during active 0B AD + 0B PT encryption (marks 32..33)
        emit(rv_sw(5'd0, R_SEC, 12'h018));
        emit(rv_sw(5'd0, R_SEC, 12'h01C));
        emit(rv_sw(5'd0, R_SEC, 12'h020));
        emit(rv_addi(R_T0, 5'd0, 1));
        emit_mark(32);
        emit(rv_sw(R_T0, R_SEC, 12'h010));        // START
        // Execute 16 independent ALU ops while Ascon runs in parallel
        emit(rv_addi(R_T1, 5'd0, 0));
        for (int k = 0; k < 16; k++) emit(rv_addi(R_T1, R_T1, 1));
        emit(rv_sw(R_T1, R_DMEM, 12'h120));
        emit_poll_mask(R_SEC, 12'h014, R_T0, 4);
        emit_mark(33);

        emit_li(R_DONE, 32'h0000_0001);
        emit(rv_jal(5'd0, 0));

        // Execute
        repeat (5) @(posedge clk);
        rst_n = 1'b1;

        begin
            int cyc;
            cyc = 0;
            while (cyc < 20000 && dut.u_cpu_core.u_register_file.regs[31] != 32'h0000_0001) begin
                @(posedge clk);
                if (dut.u_cpu_core.u_register_file.regs[30] != prev_mark) begin
                    logic [31:0] mk;
                    mk = dut.u_cpu_core.u_register_file.regs[30];
                    if (mk < 64) begin
                        mark_cyc[mk] = cycle_cnt;
                        mark_s5[mk]  = s5_tx_cnt;
                    end
                    prev_mark = mk;
                end
                cyc = cyc + 1;
            end
            repeat (5) @(posedge clk);
        end

        // Correctness & Performance Checks
        check_cond("Benchmark suite completed within timeout", dut.u_cpu_core.u_register_file.regs[31] == 32'h0000_0001);
        check_cond("NIST KAT #545 Decrypt AUTH_OK=1", (dmem_word(16'h100 >> 2) & 32'h0000_008C) == 32'h0000_0084);
        check_cond("NIST KAT #545 PT[0]==0x23222120", dmem_word(16'h110 >> 2) == 32'h2322_2120);
        check_cond("Invalid Tag Decrypt AUTH_FAIL=1", (dmem_word(16'h104 >> 2) & 32'h0000_00CC) == 32'h0000_000C);
        check_cond("CPU co-execution completed 16 ops", dmem_word(16'h120 >> 2) == 32'd16);
        check_cond("Zero performance assertion violations", perf_assert_errs == 0);

        $display("-----------------------------------------------------------------");
        $display("[PERF] CPU 16-iter ALU+DMEM loop : %0d cycles", mark_cyc[2] - mark_cyc[1]);
        $display("[PERF] Key Provisioning (Slot 0) : %0d cycles (%0d s5_tx)", mark_cyc[4] - mark_cyc[3], mark_s5[4] - mark_s5[3]);
        $display("[PERF] Enc (0B AD, 16B PT)       : accel=%0d cyc | E2E=%0d cyc (%0d s5_tx)",
                 mark_cyc[12] - mark_cyc[11], mark_cyc[13] - mark_cyc[10], mark_s5[13] - mark_s5[10]);
        $display("[PERF] Enc (16B AD, 64B PT)      : accel=%0d cyc | E2E=%0d cyc (%0d s5_tx)",
                 mark_cyc[16] - mark_cyc[15], mark_cyc[17] - mark_cyc[14], mark_s5[17] - mark_s5[14]);
        $display("[PERF] Enc (16B AD, 128B PT)     : accel=%0d cyc | E2E=%0d cyc (%0d s5_tx)",
                 mark_cyc[20] - mark_cyc[19], mark_cyc[21] - mark_cyc[18], mark_s5[21] - mark_s5[18]);
        $display("[PERF] Dec KAT #545 (16B,16B)    : accel=%0d cyc | E2E=%0d cyc (%0d s5_tx)",
                 mark_cyc[24] - mark_cyc[23], mark_cyc[25] - mark_cyc[22], mark_s5[25] - mark_s5[22]);
        $display("[PERF] Dec Bad Tag (16B,16B)     : accel=%0d cyc | E2E=%0d cyc (%0d s5_tx)",
                 mark_cyc[28] - mark_cyc[27], mark_cyc[29] - mark_cyc[26], mark_s5[29] - mark_s5[26]);
        $display("[PERF] 4x Repeated 16B Encrypt   : %0d cycles total (%0d cyc/msg)",
                 mark_cyc[31] - mark_cyc[30], (mark_cyc[31] - mark_cyc[30]) / 4);
        $display("[PERF] Co-exec 16 ALU + 0B Enc   : %0d cycles", mark_cyc[33] - mark_cyc[32]);
        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_day26_system_performance FAILED");
        $finish;
    end

endmodule
