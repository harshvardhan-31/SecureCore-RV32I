// ============================================================================
// File: instruction_memory.sv
// Project: RV32I RISC-V SoC (Phase 4 — Memory Subsystem and Peripheral Integration)
// Description: Synthesizable 64 KiB Instruction RAM with single-cycle synchronous
//              read response. Accessible only through the dedicated CPU instruction
//              fetch port. Supports initialization via optional hex file.
//
// Memory Map:  0x0000_0000 - 0x0000_FFFF (64 KiB, 16384 x 32-bit words)
// ============================================================================

`timescale 1ns / 1ps

module instruction_memory #(
    parameter [31:0] BASE_ADDR      = 32'h0000_0000,
    parameter int    MEM_SIZE_BYTES = 65536,
    parameter        INIT_FILE      = ""
) (
    input  logic        clk_i,
    input  logic        rst_ni,

    // Instruction Fetch Port
    input  logic        req_i,
    input  logic [31:0] addr_i,
    output logic [31:0] rdata_o,
    output logic        ready_o,
    output logic        error_o
);

`ifdef USE_OPENRAM_2KB
    // 2 KiB OpenRAM Hard Macro Implementation (sky130_sram_2kbyte_1rw1r_32x512_8)
    // Used for SKY130 ASIC synthesis & physical design (512 x 32-bit words).
    localparam int EFF_SIZE_BYTES = 2048;

    logic [31:0] addr_offset;
    logic [32:0] addr_sub_ext;
    logic        addr_in_range;
    logic        addr_misaligned;
    logic        access_ok;
    logic [31:0] sram_dout;
    logic [31:0] sram_dout1_unused;

    assign addr_sub_ext    = {1'b0, addr_i} - {1'b0, BASE_ADDR};
    assign addr_offset     = addr_sub_ext[31:0];
    assign addr_in_range   = !addr_sub_ext[32] &&
                             (addr_offset < 32'(EFF_SIZE_BYTES));
    assign addr_misaligned = (addr_i[1:0] != 2'b00);
    assign access_ok       = req_i && addr_in_range && !addr_misaligned;

    sky130_sram_2kbyte_1rw1r_32x512_8 u_imem_sram (
        .clk0   (clk_i),
        .csb0   (!access_ok),
        .web0   (1'b1),
        .wmask0 (4'b0000),
        .addr0  (addr_offset[10:2]),
        .din0   (32'h0000_0000),
        .dout0  (sram_dout),
        .clk1   (1'b0),
        .csb1   (1'b1),
        .addr1  (9'd0),
        .dout1  (sram_dout1_unused)
    );

    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            ready_o <= 1'b0;
            error_o <= 1'b0;
        end else begin
            ready_o <= req_i;
            error_o <= req_i && (!addr_in_range || addr_misaligned);
        end
    end

    assign rdata_o = (ready_o && !error_o) ? sram_dout : 32'h0000_0000;
`else
    localparam int NUM_WORDS = MEM_SIZE_BYTES / 4;

    // 16,384 x 32-bit word storage array
    logic [31:0] mem [0:NUM_WORDS-1];

    // Optional firmware initialization from file (simulation & synthesis ROM inference)
    initial begin
        if (INIT_FILE != "") begin
            $readmemh(INIT_FILE, mem);
        end
    end

    // Address decoding & alignment checks
    logic [31:0] addr_offset;
    logic [32:0] addr_sub_ext;
    logic        addr_in_range;
    logic        addr_misaligned;

    // Keep the subtraction borrow explicitly so the parameterized memory
    // remains correct even when BASE_ADDR is non-zero and near 0xFFFF_FFFF.
    assign addr_sub_ext    = {1'b0, addr_i} - {1'b0, BASE_ADDR};
    assign addr_offset     = addr_sub_ext[31:0];
    assign addr_in_range   = !addr_sub_ext[32] &&
                             (addr_offset < 32'(MEM_SIZE_BYTES));
    assign addr_misaligned = (addr_i[1:0] != 2'b00);

    // Synchronous 1-cycle read response
    always_ff @(posedge clk_i) begin
        if (!rst_ni) begin
            ready_o <= 1'b0;
            error_o <= 1'b0;
            rdata_o <= 32'h0000_0000;
        end else begin
            if (req_i) begin
                ready_o <= 1'b1;
                if (addr_in_range && !addr_misaligned) begin
                    rdata_o <= mem[addr_offset[15:2]];
                    error_o <= 1'b0;
                end else begin
                    // Out-of-bounds or misaligned instruction fetch address
                    rdata_o <= 32'h0000_0000;
                    error_o <= 1'b1;
                end
            end else begin
                ready_o <= 1'b0;
                error_o <= 1'b0;
            end
        end
    end
`endif

endmodule
