# Day 18 — Secure Key Storage and Cryptographic Key Lifecycle Architecture

**Project:** SecureCore-RV32I  
**RTL Module:** `rtl/key_manager/key_manager.sv` (adapting `rtl/security/` to the repository's existing `rtl/key_manager/` directory)  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128` (`128`-bit key)

---

## 1. Day 18 Objectives
Implement the foundational `key_manager` RTL providing:
- `8 x 128`-bit internal key slots (`key_slots_q`) with **no external readback port**.
- `4 x 32`-bit write-only key provisioning into an isolated `staging_key_q` register.
- Key lifecycle FSM (`ST_NO_KEY`, `ST_KEY_LOADING`, `ST_KEY_READY`, `ST_KEY_IN_USE`, `ST_KEY_ERROR`).
- Lock protection (`key_lock_req_i`) and active-transaction overwrite protection (`crypto_busy_i`).
- Explicit per-slot invalidation (`key_inval_req_i`, deferred if slot is busy) and emergency `zeroize_all_i`.
- Monotonic `32`-bit `key_epoch_o` and per-slot `rekey_pulse_o` driving `nonce_manager`.

---

## 2. Key-Management Threat Model
- **RTL-Mitigated Threats:** Unauthorized/accidental external key readback (write-only provisioning, no read port), partial key activation (isolated `staging_key_q`), mid-transaction key overwrite (`ERR_IN_USE`), locked-slot overwrite (`ERR_LOCKED`), overlapping load (`ERR_OVERLAP`), stale key exposure after invalidation (`active_key_o = 0` when invalid), and unsafe nonce reuse across rekeying (`key_epoch_o` + `rekey_pulse_o`).
- **System / Physical Threats Outside RTL Scope:** Physical probing, silicon remanence, power/EM side-channel attacks, hardware root-of-trust fuses, and non-volatile key storage across power loss.

---

## 3. Key Storage, Provisioning & Lifecycle FSM
1. **Provisioning (`ST_KEY_LOADING`):** `key_load_req_i` latches `load_key_id_i` (rejecting with `ERR_LOCKED` or `ERR_IN_USE` if locked or busy). Four 32-bit words (`key_load_valid_i && key_load_ready_o`) populate `staging_key_q[95:0]` and atomically commit `{key_data_i, staging_key_q[95:0]}` to `key_slots_q[load_id_q]` on word 3 while clearing `staging_key_q <= 128'h0`.
2. **Abort Protection:** `key_load_abort_i` clears `staging_key_q <= 128'h0` and pulses `ERR_ABORTED` without activating the slot.
3. **Invalidation & Zeroization:** `key_inval_req_i` clears `key_slots_q[k]`, `key_valid_q[k]`, and `key_locked_q[k]` immediately when idle, or defers via `pending_inval_q[k]` until `!crypto_busy_i`. `zeroize_all_i` clears all `8` slots and `staging_key_q` in 1 cycle.
   - *Qualification:* RTL register clearing is **not** physical zeroization against silicon remanence or physical probing.

---

## 4. Nonce-Manager & Ascon-AEAD128 Integration
- `key_manager` drives `nonce_manager` (`key_valid_o -> key_valid_i`, `key_epoch_o -> key_epoch_i`, `rekey_pulse_o -> rekey_pulse_i`) and drives `ascon_init.key_i` / `ascon_finalize.key_i` via `active_key_o[127:0]`.
- Rekeying increments `key_epoch_o` and pulses `rekey_pulse_o[k]`, establishing a fresh nonce domain in `nonce_manager` only when a complete new 128-bit key is committed.

---

## 5. Day 19 Boundary & Limitations
- **Day 19 Scope:** Access control, privilege gating, and MMIO/bus-master authorization for `key_load_req_i`, `key_lock_req_i`, `key_inval_req_i`, and `zeroize_all_i`.
- **Limitations:** Volatile flip-flops lose keys on `rst_ni == 0` / power loss (no NVM/PUF root of trust).
