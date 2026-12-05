# Security Integration Observations — SecureCore-RV32I

> [!IMPORTANT]
> All items below are **proposed integration ideas** identified from inspecting the baseline RTL. No security RTL has been implemented yet.

---

## 1. Instruction Execution & Illegal Opcode Monitoring (`PROPOSED`)
- **Existing RTL Module:** `cpu_core` (`instruction_decoder`, `control_unit`)
- **Relevant Signals:** `id_valid`, `id_pc`, `id_instr`, `id_illegal_instr`, `id_sys_ecall`, `id_sys_ebreak`
- **Potential Security Use:** Detect injected or glitched illegal instructions (`id_valid && id_illegal_instr`) and unexpected `ECALL`/`EBREAK` execution at runtime instead of silently treating them as benign NOPs.
- **Required Design Changes:** Export an observation struct/bus from `cpu_core` to the proposed `security_monitor` rather than tying `id_sys_*` to `_unused_ok`.
- **Verification Considerations:** Ensure flushed wrong-path instructions (`id_valid == 0`) do not trigger false-positive illegal-instruction alerts.

## 2. Program Counter & Control-Flow Integrity (CFI) Monitoring (`PROPOSED`)
- **Existing RTL Module:** `cpu_core` (`pc_unit`, EX redirect logic)
- **Relevant Signals:** `if_pc`, `ex_pc`, `redirect_valid`, `redirect_pc`, `ex_branch`, `ex_jump`, `ex_jalr`
- **Potential Security Use:** Monitor for out-of-bounds PC fetches (outside `0x0000_0000`–`0x0000_FFFF`), misaligned targets, or unexpected control-flow redirects caused by fault injection.
- **Required Design Changes:** Tap `imem_addr_o`, `imem_error_i`, and `redirect_valid`/`redirect_pc` from `cpu_core` to `security_monitor`.
- **Verification Considerations:** Account for speculative `if_pc` increments before EX redirects flush wrong-path fetches.

## 3. Memory & Peripheral Access Monitoring (`PROPOSED`)
- **Existing RTL Module:** `bus_interconnect`, `load_store_unit`
- **Relevant Signals:** `dmem_req_o`, `dmem_addr_o`, `dmem_we_o`, `dmem_be_o`, `dmem_error_i`, `lsu_error`, `s0_req_o`..`s4_req_o`
- **Potential Security Use:** Detect unmapped bus accesses (`m_error_o`), unauthorized writes to protected regions, or illegal access attempts to the proposed Security MMIO slave (`0x2000_4000`–`0x2000_4FFF`).
- **Required Design Changes:** Add Slave 5 decode in `bus_interconnect.sv` and route bus access telemetry + `lsu_error` to `security_monitor`.
- **Verification Considerations:** Verify `lsu_busy` wait-state protocol holds request signals stable when the Security MMIO slave takes multiple cycles.

## 4. Register Write-Back & Sensitive State Isolation (`PROPOSED`)
- **Existing RTL Module:** `mem_wb_reg`, `register_file`
- **Relevant Signals:** `wb_valid`, `wb_rd_addr`, `wb_reg_write`, `wb_data`
- **Potential Security Use:** Observe unexpected writes or verify that cryptographic keys in `key_manager` never enter general-purpose registers (`regs[1:31]`) via MMIO readback.
- **Required Design Changes:** Keep `key_manager` key registers write-only from MMIO and wired directly to `ascon` internally.
- **Verification Considerations:** Add SVA/concurrent assertions confirming `wb_data` never matches protected key values during unauthorized MMIO reads.

## 5. Autonomous Stall, Trap & Fault Recovery Hooks (`PROPOSED`)
- **Existing RTL Module:** `cpu_core` (`hazard_unit`, `pc_unit`, pipeline registers)
- **Relevant Signals:** `pc_stall`, `if_id_stall`, `id_ex_stall`, `exmem_stall`, `memwb_stall`, `rst_ni`
- **Potential Security Use:** Allow `fault_detector` to immediately freeze the pipeline, zeroize crypto/key state, or assert a clean security reset upon detecting tampering or FSM faults.
- **Required Design Changes:** Add a `sec_halt_i` / `sec_reset_i` input to `cpu_core` OR-ed with `lsu_busy` / `rst_ni` cleanly.
- **Verification Considerations:** Verify `if_skid_valid_q` and outstanding `dmem_req_o` transactions behave safely when `sec_halt_i` asserts.
