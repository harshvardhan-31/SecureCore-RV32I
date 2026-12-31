# Day 27 — Hardware Fault Injection Verification Report

**Project:** SecureCore-RV32I  
**Date:** 2026-12-31  
**Testbench:** [tb_day27_fault_injection.sv](../tb/security/tb_day27_fault_injection.sv)  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Cryptographic Authority:** NIST SP 800-232 Ascon-AEAD128 (August 2025)

---

## 1. Fault Model & Threat Assumptions
- **Scope:** Deterministic RTL simulation-level fault injection covering reset timing, bus/MMIO protocol violations, cryptographic data corruption, and controlled internal FSM / redundant-counter state injection.
- **Explicit Disclaimer:** Simulation-based fault injection verifies logical error detection, quarantine, and reset recovery in RTL. It **does not** prove resistance to physical voltage glitching, clock glitching, electromagnetic (EM) pulse, or laser fault-injection attacks.

---

## 2. Executed Fault-Injection Scenarios (`13 / 13` Checks Passed)

| Fault ID | Injection Point & Method | Expected Behavior | Actual Result | Recovery & Security Impact |
| :--- | :--- | :--- | :---: | :--- |
| **FI-01** | `rst_ni=0` during idle | Idle, non-done, `key_valid=0`, `sec_error=0` | **PASS** | Clean idle state |
| **FI-02** | `rst_ni=0` after 2/4 `KEY_PROVISION_DATA` writes | Partial key discarded (`key_valid[0]==0`, `prov_cnt==0`) | **PASS** | No partial key activation |
| **FI-03** | `rst_ni=0` mid-`ST_INIT`; post-reset `persist_valid=0` | Volatile state cleared; post-reset encrypt fails closed (`ERR=1`) | **PASS** | Prevents post-reset nonce reuse |
| **FI-04** | `rst_ni=0` mid-decrypt before `ST_AUTH_VERIFY` | `auth_ok=0`, `out_fifo_empty=1`, no plaintext release | **PASS** | Unauthenticated PT quarantined |
| **FI-05** | 7 bus/interface faults (WO read, RO write, idle `DATA_IN`, empty `DATA_OUT`, busy `CRYPTO_CONFIG`, busy `SOFT_RST`, tampered `DATA_OUT`) | `s5_error=1`, `rdata=0`, active op undisturbed | **PASS** | `s5_err_cnt == 7`; `0x050` returned `0` |
| **FI-06** | 1-bit flip in KAT #545 `CRYPTO_TAG_IN0` | `AUTH_FAIL=1, AUTH_OK=0`, `DATA_OUT` quarantined | **PASS** | Subsequent valid KAT #545 succeeded (`FI-08a`) |
| **FI-07a** | `force` `secure_subsystem_top.fsm_q = 4'd15` | `default: fsm_q <= ST_ERR` -> `ST_IDLE`, `err_sticky_q=1` | **PASS** | Safe FSM recovery |
| **FI-07b** | Corrupt `nonce_manager.shadow_ctr_q[0]` | `integrity_mismatch` -> `ST_SEC_FAULT`, `NONCE_STATUS.SEC_FAULT=1`, encrypt halted | **PASS** | Cleared on `rst_ni=0` (`FI-08b`) |

---

## 3. Reliability Improvement Implemented (`a13f9e8`)
- **Finding:** In `security_mmio_wrapper.sv`, `SECURITY_CTRL.SOFT_RST` (`bit 2`) cleared wrapper FIFOs even if `sub_busy || crypto_req_pending_q` was high, risking wrapper/accelerator desynchronization, and did not clear `prov_word_cnt_q` / `sub_key_load_abort` when idle.
- **Fix:** Added `if (sub_busy || crypto_req_pending_q) error_q <= 1'b1;` to reject `SOFT_RST` while active, and added `prov_word_cnt_q <= 2'd0; sub_key_load_abort <= 1'b1;` in the idle `SOFT_RST` branch. Verified by `FI-05` and full `41 / 41` regression.
