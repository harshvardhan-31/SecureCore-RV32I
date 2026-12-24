# Day 20 — Security Subsystem Integration and End-to-End Hardware Connectivity

**Project:** SecureCore-RV32I  
**Top-Level Integration Module:** `rtl/integration/secure_subsystem_top.sv` (adapting `rtl/security/` to the repository's existing `rtl/integration/` directory alongside `rv32i_soc_top.sv`)  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128`

---

## 1. Day 20 Objective & Module Inventory
Integrate all Days 7–19 cryptographic and security modules into a single synthesizable subsystem (`secure_subsystem_top`) without duplicating Ascon datapaths or modifying `cpu_core.sv`:
- **Access & Key:** `key_access_controller` (Day 19), `key_manager` (Day 18)
- **Nonce:** `nonce_manager` (Days 16–17)
- **Ascon-AEAD128:** `ascon_init` (Day 8), `ascon_ad` (Day 9), `ascon_encrypt` (Day 10), `ascon_decrypt` (Day 11), `ascon_finalize` (Day 12), `ascon_auth_controller` (Day 13)

---

## 2. Integrated Architecture Diagram

```mermaid
flowchart TD
    CMD["cmd_* + key_data_i (32-bit WO)"] --> KAC["key_access_controller"]
    CRYPTO["crypto_req_*"] --> FSM["Integration Control FSM"]
    FSM --> KAC
    KAC -->|"Gated load/lock/inval/zeroize"| KM["key_manager (8 x 128-bit)"]
    KM -->|"key_valid, key_epoch, rekey_pulse"| NM["nonce_manager"]
    FSM -->|"Encryption nonce req"| NM
    KM -->|"Internal active_key_o"| INIT["ascon_init"]
    KM -->|"Internal active_key_o"| FIN["ascon_finalize"]
    NM -->|"alloc_nonce (Enc)"| INIT
    RXN["crypto_rx_nonce_i (Dec)"] --> INIT
    INIT --> AD["ascon_ad"]
    AD --> ENC["ascon_encrypt"]
    AD --> DEC["ascon_decrypt (Provisional)"]
    ENC -->|"CT"| OUT["msg_out_* (CT or Auth PT)"]
    ENC --> FIN
    DEC -->|"Quarantined PT"| AUTH["ascon_auth_controller"]
    DEC --> FIN
    FIN -->|"expected_tag"| AUTH
    RXT["crypto_rx_tag_i"] --> AUTH
    AUTH -->|"Auth PT (only if tag valid)"| OUT
```

---

## 3. Centralized Control FSM (`secure_subsystem_top`)
`ST_IDLE` → `ST_AUTH_WAIT` → (`ST_NONCE_ALLOC` on Encrypt | `ST_INIT` on Decrypt) → `ST_AD` → `ST_DATA` → `ST_FINALIZE` → (`ST_AUTH_VERIFY` on Decrypt | `ST_DONE` on Encrypt) → `ST_IDLE` (with `ST_ERR` fail-closed path on authorization denial, nonce error/fault, or quarantine overflow).

---

## 4. Key-Access, Nonce, and Plaintext Protection Guarantees
- **Key Isolation:** `active_key_o` stays internal to `ascon_init`/`ascon_finalize`; `crypto_busy_sig` blocks key overwrite during active transactions.
- **Encryption vs. Decryption Nonce:** Encryption allocates a fresh unique nonce from `nonce_manager`; decryption uses `crypto_rx_nonce_i` without consuming a TX nonce.
- **Pre-Auth Quarantine:** `msg_out_valid_o` in decryption mode is driven solely by `ascon_auth_controller.auth_pt_valid_o` (never provisional plaintext).
- **Clock & Reset:** Single `clk_i` domain, synchronous active-low `rst_ni`.

---

## 5. Processor / SoC Connectivity & Day 21 Preparation
- **Implemented:** Complete internal security subsystem (`secure_subsystem_top.sv`).
- **Not Yet Implemented:** MMIO register wrapper connecting `secure_subsystem_top` as Slave 5 on `bus_interconnect.sv` (`rv32i_soc_top.sv`), and `security_monitor`/`fault_detector` RTL (Weeks 4–6).
- **Day 21 Scope:** Comprehensive Week 3 security-focused system verification across `secure_subsystem_top`.

---

## 6. Day 20 Completion Checklist
- [x] Correct repository verified (`SecureCore-RV32I`).
- [x] Days 7–19 modules inspected and inventoried.
- [x] `secure_subsystem_top.sv` implemented connecting `key_access_controller`, `key_manager`, `nonce_manager`, and Ascon-AEAD128.
- [x] Integration testbench (`tb_secure_subsystem_integration.sv`) created and passing (`34/34`).
- [x] Full Days 7–20 regression (`14/14` testbenches, `778/778` checks) verified.
- [x] No GitHub push performed without explicit approval.
