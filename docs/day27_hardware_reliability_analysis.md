# Day 27 — Hardware Reliability Analysis

**Project:** SecureCore-RV32I  
**Baseline Revision:** `main` @ `a13f9e8`

---

## 1. Implemented Reliability & Error-Handling Mechanisms
- **Processor (`cpu_core.sv`):** Baseline 5-stage RV32I core has synchronous `rst_ni` reset and `lsu_busy` bus-wait freeze; it does **not** implement hardware ECC, parity, instruction/bus trap exceptions, or a watchdog timer.
- **Bus & MMIO Wrapper (`bus_interconnect.sv`, `security_mmio_wrapper.sv`):**
  - Unmapped addresses, write-only reads (`0x050`, `0x024`, `0x0B0..0x0CC`), read-only writes (`0x06C..0x078`), empty `CRYPTO_DATA_OUT` reads, and busy-state writes (`CRYPTO_CONFIG`, `AD_LEN`, `DATA_LEN`, `KEY_ID`, `START`, `SOFT_RST`) assert `s5_error=1` with `rdata=0`.
- **Security Subsystem (`secure_subsystem_top.sv`, `nonce_manager.sv`, `key_manager.sv`, `ascon_auth_controller.sv`):**
  - `secure_subsystem_top.fsm_q` has a `default: fsm_q <= ST_ERR` recovery branch that clears `tag_out_q`, `rx_nonce_q`, `active_nonce_q`, and asserts `error_o` & `sec_error_o`.
  - `nonce_manager` maintains redundant `shadow_ctr_q` per key slot and transitions to sticky `ST_SEC_FAULT` on mismatch.
  - `ascon_auth_controller` quarantines decrypted plaintext and discards it on authentication failure.

---

## 2. Unimplemented / Remaining Reliability Gaps
1. **No Autonomous `fault_detector` (`AUD-02`):** Scheduled for Week 5 (`rtl/fault_detector/fault_detector.sv`); currently there is no autonomous cross-module watchdog or automatic `zeroize_all_i` trigger on `ST_SEC_FAULT` without software/reset action.
2. **No `security_monitor` (`AUD-01`):** Scheduled next; bus errors (`s5_error`) are signaled per transaction on `dmem_error_i` (not aggregated into a dedicated monitor peripheral yet).
3. **No Physical Fault Countermeasures:** Dual-rail logic, glitch detectors, and masking against physical voltage/clock/EM/laser injection are outside the scope of this RTL architecture.
