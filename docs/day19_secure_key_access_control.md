# Day 19 — Secure Key Provisioning and Unauthorized Access Protection

**Project:** SecureCore-RV32I  
**RTL Module:** `rtl/key_manager/key_access_controller.sv`  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128`

---

## 1. Day 19 Objectives & Processor Privilege Context
- Inspecting `rtl/riscv_core/cpu_core.sv` confirms the baseline RV32I processor has **no** RISC-V Machine/Supervisor/User privilege modes (`M/S/U`) or privilege CSRs.
- Accordingly, Day 19 implements a **hardware security-controller authorization interface** (`key_access_controller`) rather than claiming RISC-V privilege-mode compliance.

---

## 2. Trust Boundaries & Threat Model
- **Trust Boundary:** External requesters (`REQ_CPU_CORE`, `REQ_DMA`, `REQ_UNTRUSTED`) and the Trusted Provisioning Authority (`REQ_SEC_CTRL`) must pass through `key_access_controller` before reaching `key_manager` or triggering `nonce_manager`.
- **Bypass Qualification:** `key_manager` retains direct RTL ports (`key_load_req_i`, `key_inval_req_i`, etc.) for modular testing; **system-level SoC integration (Week 6)** must connect `key_manager` exclusively through `key_access_controller` so no unguarded MMIO bypass path exists.

---

## 3. Privilege Policy & Access-Control FSM (`key_access_controller`)

| Operation (`req_op_i`) | Required `requester_id_i` | Required `priv_level_i` | Additional Gate |
|---|---|---|---|
| `OP_LOAD_KEY` (`3'd0`) | `REQ_SEC_CTRL` (`2'd0`) | `PRIV_SEC_ADMIN` (`2'b11`) | `hw_auth_valid_i==1`, `!locked`, `!in_use` |
| `OP_LOCK_KEY` (`3'd1`) | `REQ_SEC_CTRL` (`2'd0`) | `PRIV_SEC_ADMIN` (`2'b11`) | `hw_auth_valid_i==1`, `key_valid[id]` |
| `OP_INVAL_KEY` / `OP_ZEROIZE_ALL` | `REQ_SEC_CTRL` (`2'd0`) | `PRIV_TRUSTED` or `PRIV_SEC_ADMIN` | `hw_auth_valid_i==1` |
| `OP_CRYPTO_ENC` / `OP_CRYPTO_DEC` | Any valid (`0,1,2`) | `!= PRIV_UNTRUSTED` & `!= PRIV_INVALID` | `hw_auth_valid_i==1`, `key_valid[id]` |

- **FSM (`ST_IDLE -> ST_CAPTURE -> ST_CHECK_AUTH -> ST_EXEC_WAIT / ST_DENIED -> ST_COMPLETE`):**
  - `ST_IDLE` latches a snapshot (`op_q`, `key_id_q`, `req_id_q`, `priv_q`, `hw_auth_q`) so mid-flight input mutation cannot bypass authorization.
  - Denied requests assert `access_denied_o`, pulse `sec_event_o` with `sec_event_code_o`, latch `sticky_denial_flags_o`, increment `denied_count_o`, and **never** assert `km_*_req_o`, `crypto_auth_grant_o`, or `nonce_req_trigger_o`.
  - `OP_CRYPTO_ENC` grant pulses `nonce_req_trigger_o` so authorized encryption coordinates with `nonce_manager`.

---

## 4. Day 20 Preparation
`sec_event_o`, `sec_event_code_o[3:0]`, `sticky_denial_flags_o[7:0]`, and `denied_count_o[7:0]` provide direct telemetry inputs for **Day 20 Runtime Security Monitoring**.
