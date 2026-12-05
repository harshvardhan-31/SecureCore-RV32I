# Phase 5 Directed Test Programs

This directory contains 22 directed, self-checking RV32I assembly test programs specifically targeting architectural corner cases, pipeline hazards, bus boundaries, and peripheral MMIO operations.

## Test Program Index
1. `p5_01_arith_boundary.S`: Arithmetic boundary values (0x7FFFFFFF, 0x80000000, 0xFFFFFFFF, 0x0)
2. `p5_02_signed_overflow.S`: Signed 32-bit overflow and wraparound verification
3. `p5_03_signed_unsigned_comp.S`: SLT vs. SLTU, BLT vs. BLTU, BGE vs. BGEU
4. `p5_04_zero_reg_invariance.S`: Hardwired x0 invariance under write attempts
5. `p5_05_all_imm_types.S`: I-type, S-type, B-type, U-type, J-type immediate encodings
6. `p5_06_pos_neg_immediates.S`: Sign extension of positive and negative 12-bit/20-bit immediates
7. `p5_07_branch_taken_not_taken.S`: Conditional branch prediction and pipeline flush resolution
8. `p5_08_forwarding_priority.S`: Back-to-back producer priority (EX hazard vs. MEM hazard)
9. `p5_09_load_use_dependency.S`: Single-cycle bubble insertion on load-use hazard
10. `p5_10_branch_after_reg_dep.S`: Branch condition resolution with forwarded operands
11. `p5_11_jal_link_address.S`: JAL link register (PC + 4) verification
12. `p5_12_jalr_target_gen.S`: JALR target calculation with register forwarding
13. `p5_13_byte_halfword_load_store.S`: LB, LBU, LH, LHU, SB, SH byte lane alignment
14. `p5_14_data_mem_boundary.S`: Read/write access at Data Memory boundaries (0x1000_0000 and 0x1000_FFFC)
15. `p5_15_bus_wait_state.S`: Multi-cycle peripheral wait-state bus transactions
16. `p5_16_mem_access_errors.S`: Bus unmapped address error detection
17. `p5_17_uart_reg_access.S`: UART control, status, baud divider, and FIFO registers
18. `p5_18_spi_transfer_config.S`: SPI mode, clock divider, and chip select configuration
19. `p5_19_timer_compare.S`: 64-bit real-time counter increment and compare match
20. `p5_20_intc_pending_clear.S`: Interrupt controller enable, status, and W1C pending clearance
21. `p5_21_invalid_instruction.S`: Unsupported instruction opcode handling
22. `p5_22_imem_fetch_boundary.S`: Instruction fetch at boundary of 64 KiB Instruction Memory
