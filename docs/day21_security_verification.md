# Day 21 — System-Level Security Verification & Adversarial Testing

**Project:** SecureCore-RV32I  
**System Under Test:** `rtl/integration/secure_subsystem_top.sv`  
**Primary Testbench:** `tb/security/tb_secure_subsystem_security.sv`  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128`

---

## 1. Security Architecture & Threat-Model Boundaries
- **In-Scope RTL Protections:** Authorization gating (`key_access_controller`), isolated 8-slot key storage (`key_manager`), monotonic per-key nonce allocation & overflow/duplicate checks (`nonce_manager`), and pre-authentication plaintext quarantine (`ascon_auth_controller`).
- **Out-of-Scope / Unverified:** Physical side-channel attacks (power/EM), invasive probing, hardware fault injection beyond simulated RTL checks, non-volatile counter persistence across power cycles, and RISC-V `M/S/U` privilege modes (absent from `cpu_core.sv`).

---

## 2. System-Level Security Invariants Evaluated
- **Key Protection (A1–A6):** No crypto start without valid key (`A1`), unauthorized provisioning rejected, no external key readback, active key protected during transactions (`cmd_ready_o == 0` while busy), reset clears key state.
- **Nonce Security (B1–B6):** No encryption `init_start` without `alloc_nonce_valid` (`B1`), unique monotonic nonces per encryption, exhaustion blocks 17th encryption (`NM_CTR_WIDTH=4`), decryption uses `crypto_rx_nonce_i` without consuming a TX nonce.
- **Authenticated Decryption (C1–C7):** Modified CT, AD, nonce, or tag triggers `auth_failure_o` with `0` plaintext bytes released (`C5`/`C6`); clean recovery after failures.
- **Authorization & Integrity (D1–D5, E1–E6):** Mid-flight privilege escalation (`F-21-01`) blocked via latched `active_priv_q`/`active_hw_auth_q`, withdrawn commands ignored, backpressure preserved, mid-decryption reset releases `0` plaintext.

---

## 3. Instructions to Reproduce
```powershell
iverilog -g2012 -Wall -o tb_secure_subsystem_security.vvp rtl/ascon/*.sv rtl/nonce_manager/nonce_manager.sv rtl/key_manager/*.sv rtl/integration/secure_subsystem_top.sv tb/security/tb_secure_subsystem_security.sv
vvp tb_secure_subsystem_security.vvp
```
