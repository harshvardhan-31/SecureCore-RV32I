# Day 25 — End-to-End Hardware–Software Validation Report

**Project:** SecureCore-RV32I  
**Date:** 2026-12-29  
**Simulator:** `Icarus Verilog version 12.0 (devel)` (`iverilog -g2012 -Wall` + `vvp`)  
**Cryptographic Authority:** NIST SP 800-232 Ascon-AEAD128 (August 2025)

---

## 1. Validation Objectives & System Path
This validation confirms end-to-end execution of RV32I machine-code routines on `cpu_core` inside `rv32i_soc_top` driving `security_mmio_wrapper` (Slave 5, `0x2000_4000 – 0x2000_4FFF`) and `secure_subsystem_top` (`key_access_controller`, `key_manager`, `nonce_manager`, and Ascon-AEAD128).

---

## 2. Test Scenarios Executed (`tb/integration/tb_day25_end_to_end_security.sv`)
1. **NIST SP 800-232 KAT #545 (`AD=16B, PT=16B`):** Provisioned `NIST_KAT_KEY`, loaded `NIST_KAT_NONCE` & `KAT_TAG`, streamed `16B` AD + `16B` CT via `SW` to `CRYPTO_DATA_IN`, verified `AUTH_OK=1 && AUTH_FAIL=0`, and recovered exact `NIST_KAT_PT` (`0x23222120`, `0x27262524`, `0x2B2A2928`, `0x2F2E2D2C`).
2. **Tamper & Forgery Rejection:** Tested 1-bit **modified ciphertext**, 1-bit **modified AD**, and 1-bit **wrong nonce** against KAT #545 — all three asserted `AUTH_FAIL=1`, kept `AUTH_OK=0` / `OUT_VALID=0`, and quarantined `CRYPTO_DATA_OUT` (`32'h0` + bus error).
3. **Multi-Block (`8B AD + 32B PT`) Round-Trip:** Encrypted `32` bytes (`2 x 128`-bit rate blocks) with hardware-allocated nonce and decrypted back to all 8 expected 32-bit plaintext words.
4. **Security Boundaries & Assertions:** Verified `0` violations across 4 concurrent invariants (`KEY_PROVISION_DATA` readback blocked, error responses drive `rdata=0`, no unauthenticated PT release, `AUTH_OK` & `AUTH_FAIL` mutual exclusion).
5. **Mid-Transaction Reset & Recovery:** Asserted `rst_ni=0` mid-flight during KAT #545 decryption; verified immediate return to non-busy/non-done state and full clean program completion after reset release.

---

## 3. Measured Performance & Latency
- **NIST KAT #545 (`16B AD + 16B CT` decrypt) `CRYPTO_CTRL.START` -> `sub_done`:** **`85` clock cycles** (`850 ns` at 100 MHz simulation clock), including RV32I polling and 32-bit word streaming over `bus_interconnect`.
- **Slave 5 MMIO Register Read/Write Latency:** `1` synchronous clock cycle (`req_i && !ready_q` -> `ready_o`), matching baseline `timer` / `interrupt_controller`.
- **Synthesis / Area / Fmax:** **NOT MEASURED** (`yosys` and `verilator` are not installed on `PATH`).

---

## 4. Remaining Limitations
1. `security_monitor` (`AUD-01`) and `fault_detector` (`AUD-02`) are not yet implemented (scheduled next).
2. `riscv64-unknown-elf-gcc` is not installed; `software/examples/day25_end_to_end_security_demo.S` is uncompiled reference assembly (its exact machine-code equivalent was executed in `tb_day25_end_to_end_security.sv`).
3. `cpu_core` has no hardware privilege CSRs or `irq_i` port; polling is used.
