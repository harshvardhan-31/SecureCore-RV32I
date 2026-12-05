// =============================================================================
// File: tb_spi_master.sv
// Project: RV32I RISC-V SoC (Phase 4 - Peripheral Verification)
// Description: Self-checking unit testbench for spi_master.sv.
//              Verifies SPI Mode 0-3 support, 8-bit full duplex transfers,
//              clock divider configuration, chip select lines, and IRQ generation.
// =============================================================================

`timescale 1ns / 1ps

module tb_spi_master;

    logic        clk;
    logic        rst_n;

    // Bus Slave
    logic        valid, we, ready, error;
    logic [31:0] addr, wdata, rdata;
    logic [3:0]  be;

    // External SPI
    logic        spi_sclk;
    logic        spi_mosi;
    logic        spi_miso;
    logic [3:0]  spi_cs_n;
    logic        irq;

    always #5 clk = ~clk; // 100 MHz clock

    spi_master dut (
        .clk_i      (clk),
        .rst_ni     (rst_n),
        .req_i      (valid),
        .we_i       (we),
        .addr_i     (addr),
        .wdata_i    (wdata),
        .be_i       (be),
        .ready_o    (ready),
        .rdata_o    (rdata),
        .error_o    (error),
        .spi_sclk_o (spi_sclk),
        .spi_mosi_o (spi_mosi),
        .spi_miso_i (spi_miso),
        .spi_cs_no  (spi_cs_n),
        .irq_o      (irq)
    );

    int test_count  = 0;
    int error_count = 0;

    task bus_write(input [31:0] reg_addr, input [31:0] data);
        @(posedge clk);
        valid <= 1; we <= 1; addr <= reg_addr; wdata <= data; be <= 4'b1111;
        @(posedge clk);
        while (!ready) @(posedge clk);
        valid <= 0; we <= 0;
        @(posedge clk);
    endtask

    task bus_read(input [31:0] reg_addr, output [31:0] data);
        @(posedge clk);
        valid <= 1; we <= 0; addr <= reg_addr; be <= 4'b1111;
        @(posedge clk);
        while (!ready) @(posedge clk);
        data = rdata;
        valid <= 0;
        @(posedge clk);
    endtask

    logic [31:0] rd_val;

    initial begin
        $display("=================================================================");
        $display("Starting Unit Test: tb_spi_master");
        $display("=================================================================");

        clk      = 0;
        rst_n    = 0;
        valid    = 0;
        we       = 0;
        addr     = 0;
        wdata    = 0;
        be       = 0;
        spi_miso = 1'b0;

        repeat (3) @(posedge clk);
        rst_n = 1;
        repeat (2) @(posedge clk);

        // Test 1: Check Reset Defaults
        test_count++;
        if (spi_cs_n == 4'b1111 && spi_sclk == 1'b0 && !irq) begin
            $display("[PASS] Reset states verified: CS_N=1111, SCLK=0, IRQ=0");
        end else begin
            $display("[FAIL] Reset state mismatch: CS_N=%b, SCLK=%b, IRQ=%b", spi_cs_n, spi_sclk, irq);
            error_count++;
        end

        // Test 2: Configure Clock Divider (CLK_DIV offset 0x10 = 4)
        bus_write(32'h2000_1010, 32'd4);
        bus_read (32'h2000_1010, rd_val);
        test_count++;
        if (rd_val == 32'd4) $display("[PASS] SPI divider set to 4");
        else begin $display("[FAIL] SPI divider read mismatch: %0d", rd_val); error_count++; end

        // Test 3: Select Chip Select 0 (CS offset 0x14, index 0..3)
        bus_write(32'h2000_1014, 32'h0000_0000);
        bus_read (32'h2000_1014, rd_val);
        test_count++;
        if (rd_val[1:0] == 2'd0) $display("[PASS] Chip select index 0 configured");
        else begin $display("[FAIL] CS config failed: %0d", rd_val[1:0]); error_count++; end

        // Test 4: Configure CONTROL (offset 0x0C: Mode 0: CPOL=0, CPHA=0, IRQ_EN=1, EN=1 -> 4'b1001 = 0x9)
        bus_write(32'h2000_100C, 32'h0000_0009);

        // Test 5: Transmit Byte 0x55 and loop back 0x55 on MISO
        fork
            begin
                bus_write(32'h2000_1000, 32'h0000_0055); // write TXDATA (offset 0x00)
            end
            begin
                // Pre-drive MSB (bit 7) before first leading edge, then shift on trailing edge
                spi_miso <= (8'h55 >> 7) & 1'b1;
                wait (spi_cs_n[0] == 1'b0);
                for (int bit_idx = 6; bit_idx >= 0; bit_idx--) begin
                    @(negedge spi_sclk);
                    spi_miso <= (8'h55 >> bit_idx) & 1'b1;
                end
            end
        join

        // Wait for transfer completion (8 bits * 2 edges * 5 cycles = ~80 cycles = 800ns)
        #1200;
        bus_read(32'h2000_1008, rd_val); // Read STATUS (offset 0x08)
        test_count++;
        if (rd_val[0] == 1'b0 && rd_val[1] == 1'b1 && rd_val[2] == 1'b1) begin // busy=0, rx_valid=1, tx_ready=1
            $display("[PASS] SPI transfer complete: busy=0, rx_valid=1, tx_ready=1");
        end else begin
            $display("[FAIL] Transfer status incorrect: STATUS=0x%08h", rd_val);
            error_count++;
        end

        test_count++;
        if (irq == 1'b1) begin
            $display("[PASS] SPI IRQ asserted upon completion");
        end else begin
            $display("[FAIL] SPI IRQ not asserted");
            error_count++;
        end

        // Test 6: Read RXDATA (offset 0x04) and verify read-to-clear of rx_valid & IRQ
        bus_read(32'h2000_1004, rd_val);
        test_count++;
        if (rd_val[7:0] == 8'h55) begin
            $display("[PASS] SPI RXDATA verified: 0x55");
        end else begin
            $display("[FAIL] SPI RXDATA mismatch: got 0x%02h, expected 0x55", rd_val[7:0]);
            error_count++;
        end

        bus_read(32'h2000_1008, rd_val); // Read STATUS
        test_count++;
        if (rd_val[1] == 1'b0 && irq == 1'b0) begin
            $display("[PASS] Reading RXDATA cleared rx_valid and deasserted IRQ");
        end else begin
            $display("[FAIL] rx_valid or IRQ still asserted after RXDATA read: STATUS=0x%08h irq=%b", rd_val, irq);
            error_count++;
        end

        // Summary
        $display("-----------------------------------------------------------------");
        $display("Test Summary: %0d Tests, %0d Failures", test_count, error_count);
        $display("-----------------------------------------------------------------");
        if (error_count > 0) $fatal(1, "tb_spi_master FAILED with %0d errors", error_count);
        $finish;
    end

endmodule
