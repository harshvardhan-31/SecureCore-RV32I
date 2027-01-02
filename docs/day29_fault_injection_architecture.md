# Day 29 — Fault Injection Architecture & Fault Analysis

**Project:** SecureCore-RV32I  
**Date:** 2027-01-02  
**Cryptographic Authority:** NIST SP 800-232 Ascon-AEAD128 (August 2025)

---

## 1. Repository Inspection & Existing Architecture
- **Implemented & Verified:** `rv32i_soc_top` (`cpu_core`, `bus_interconnect` Slaves 0–5, `security_mmio_wrapper`, `secure_subsystem_top`, `key_access_controller`, `key_manager`, `nonce_manager`, and NIST SP 800-232 Ascon-AEAD128 pipeline).
- **Not Yet Implemented:** `rtl/security_monitor/` (`AUD-01`) and `rtl/fault_detector/` (`AUD-02`).

---

## 2. Fault Models & Architecture (`tb/fault_injection/`)
- **`fault_types.svh`:** Defines fault types (`BIT_FLIP`, `STUCK_AT_0`, `STUCK_AT_1`, `TRANSIENT_ASSERT`, `TRANSIENT_DEASSERT`, `STATE_CORRUPTION`, `HANDSHAKE_FAULT`, `RESET_INTER`), target categories, and scoreboard classifications (`PASS`, `FAIL`, `UNDETECTED`, `INCONCLUSIVE`, `NOT_SUPPORTED`).
- **`fault_injector.sv`:** Deterministic cycle-scheduled injection helper using simulation-only `force`/`release` (scalar/packed targets) and procedural assignment (unpacked array targets in `iverilog`). Production RTL is **unmodified**.
- **`fault_monitor.sv`:** Concurrent invariant monitor checking `0x050` key readback isolation and pre-auth plaintext quarantine.
- **`fault_scoreboard.sv`:** Separately tracks **Detection**, **Containment**, and **Recovery** per fault ID and category.

---

## 3. Simulation Limitations & Day 30 Preparation
- RTL simulation fault injection **does not** prove resistance to physical voltage, clock, EM, or laser fault attacks.
- **Day 30 Priorities (from actual Day 29 findings):**
  1. Redundant / dual-rail `ascon_tag_verify` comparison (`FI-006`: `UNDETECTED`).
  2. Spurious `nonce_valid_q` assertion detection outside `ST_ISSUE` (`FI-002`: `UNDETECTED`).
  3. Dedicated `fault_detector` & `security_monitor` RTL (`FI-009`, `FI-010`: `NOT_SUPPORTED`).
