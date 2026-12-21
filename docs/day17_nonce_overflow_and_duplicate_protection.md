# Day 17 — Advanced Nonce Overflow Protection and Duplicate-Allocation Detection

**Project:** SecureCore-RV32I  
**RTL Module:** `rtl/nonce_manager/nonce_manager.sv`  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128`

---

## 1. Day 17 Objectives
Strengthen the Day 16 `nonce_manager` with:
- Explicit distinction between final valid allocation (`exhausted_o[k]`), post-exhaustion rejection (`overflow_o[k]`), and sticky security faults (`sec_fault_o`, `dup_detect_o`).
- Redundant shadow counter bank (`shadow_ctr_q[0:NUM_KEYS-1]`) for counter integrity / rollback detection (`ERR_INTEGRITY`).
- 1-deep per-key previous-allocation window (`last_ctr_q`, `last_epoch_q`, `last_valid_q`) + `req_accepted_q` guard for duplicate-allocation and illegal-transition detection (`ERR_DUPLICATE`).
- Sticky `ST_SEC_FAULT` lockout immune to `rekey_pulse_i` and normal requests.

---

## 2. Overflow & Exhaustion Architecture
- **Penultimate & Final Allocation:** When `ctr_q[k] == CTR_MAX` (`2^CTR_WIDTH - 1`) and `exhausted_q[k] == 0`, the final nonce is permitted and `exhausted_q[k]` latches to `1` without incrementing or wrapping `ctr_q[k]`.
- **Post-Exhaustion Rejection:** Any subsequent request for slot `k` while `exhausted_q[k] || overflow_q[k]` transitions to `ST_ERROR`, latches sticky `overflow_o[k] <= 1'b1`, and pulses `sec_err_o` (`ERR_OVERFLOW = 3'd3`).
- **Recovery:** `exhausted_q[k]` and `overflow_q[k]` clear **only** when `rekey_pulse_i[k]` installs a fresh key (and only if `sec_fault_q == 0`).

---

## 3. Duplicate-Allocation & Counter Integrity Mechanisms
1. **Redundant Shadow Counter (`shadow_ctr_q`):** Updated in lockstep with `ctr_q` in `ST_RESERVE` and on `rekey_pulse_i`. Any mismatch (`ctr_q[k] !== shadow_ctr_q[k]`) in `ST_CHECK` or `ST_RESERVE` traps to `ST_SEC_FAULT` (`ERR_INTEGRITY = 3'd6`).
2. **1-Deep Per-Key Previous-Allocation Window:** `last_ctr_q[k]`, `last_epoch_q[k]`, and `last_valid_q[k]` record the most recent accepted allocation per key. If `last_valid_q[k] && (last_epoch_q[k] == epoch_q) && (ctr_q[k] <= last_ctr_q[k])`, `duplicate_detected` traps to `ST_SEC_FAULT` (`ERR_DUPLICATE = 3'd5`, `dup_detect_o = 1`).
   - **Documented Limit:** This window detects 1-step non-monotonicity / counter-advance failure / rollback relative to the last issued `(ctr, epoch)` per key; it is **not** a full multi-gigabyte historical table.
3. **FSM Transition Guard (`req_accepted_q`):** `ST_RESERVE` requires `req_accepted_q == 1` (set only on `ST_CHECK` grant); illegal entry traps to `ST_SEC_FAULT`.
4. **Sticky Fault Lockout:** `sec_fault_o` blocks all allocations across all key slots and suppresses `nonce_valid_o = 0` and `nonce_o = 0`. **`rekey_pulse_i` does NOT clear `sec_fault_o`**; recovery requires `rst_ni == 0` followed by `persist_valid_i` or post-reset rekey.

---

## 4. Reset, Persistence & Day 18 Boundary
- Volatile flip-flops do **not** survive power loss. On `rst_ni == 0`, `rekeyed_q` clears to `0`, enforcing fail-closed `ERR_NO_PERSIST` if `persist_valid_i == 0` until `rekey_pulse_i[k]`.
- **Day 18 Scope:** `key_manager` will provide hardware-isolated key slots, key epochs, and controlled `rekey_pulse_i` generation.
