# Day 11 — Ascon-AEAD128 Ciphertext Absorption and Decryption Datapath

## 1. Day 11 Objective
Implement and independently verify the **NIST SP 800-232 Ascon-AEAD128** ciphertext absorption and plaintext recovery datapath (`rtl/ascon/ascon_decrypt.sv`) reusing Day 7's `ascon_permutation` (`Ascon-p[8]`), accepting the post-AD 320-bit state from Day 9's `ascon_ad`, and enforcing **quarantine protection** so unauthenticated plaintext is never released as trusted data before Day 13 tag verification.

---

## 2. NIST SP 800-232 Reference & Decryption Algorithm
- **Specification:** NIST SP 800-232 (Final, August 2025), Algorithm 4: https://csrc.nist.gov/pubs/sp/800/232/final
- **Complete Non-Final 128-bit Block ($C_i$):**
  $$P_i = S_r \oplus C_i, \quad S_r \leftarrow C_i, \quad S \leftarrow \text{Ascon-}p[8](S)$$
- **Final Partial Remainder ($\tilde{C}_t$, $0 \le \ell < 16$ bytes):**
  $$\tilde{P}_t = \lfloor S_r \rfloor_{\ell \text{ bytes}} \oplus \tilde{C}_t, \quad S_r[0:\ell-1] \leftarrow \tilde{C}_t, \quad S_r[\ell] \leftarrow S_r[\ell] \oplus \text{0x01}$$
  **No trailing `Ascon-p[8]`** after the final padded remainder.
- **Empty & Exact-Multiple Handling:**
  - `0` bytes (`ct_empty_i = 1`): `S0 ^= 64'h1`, `0` plaintext bytes, `0` `p[8]` calls.
  - Exact multiples (`16, 32, 48...` bytes): processes $k$ full blocks ($k$ `p[8]` calls), then enters `ST_PAD_EXTRA` (`S0 ^= 64'h1`, `0` trailing `p[8]`).

---

## 3. Module Interface, FSM & Unauthenticated Plaintext Protection (`rtl/ascon/ascon_decrypt.sv`)
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_IDLE: "start_i && ct_empty_i (S0^=1, done_o=1)"
    ST_IDLE --> ST_WAIT_DATA: "start_i && !ct_empty_i"
    ST_WAIT_DATA --> ST_ERROR: "ct_valid_i && invalid_last_len"
    ST_WAIT_DATA --> ST_PERM_START: "ct_valid_i && is_full_beat (push PT to quarantine)"
    ST_WAIT_DATA --> ST_IDLE: "ct_valid_i && !is_full_beat (push PT, done_o=1)"
    ST_PERM_START --> ST_PERM_WAIT: "perm_start=1, rounds_12=0"
    ST_PERM_WAIT --> ST_WAIT_DATA: "perm_done && !last_seen_q"
    ST_PERM_WAIT --> ST_PAD_EXTRA: "perm_done && last_seen_q"
    ST_PAD_EXTRA --> ST_IDLE: "S0^=1, done_o=1"
```

### Quarantine & Provisional Plaintext Architecture
- **`auth_pt_valid_o`:** Permanently `1'b0` in `ascon_decrypt` (authenticated plaintext release is permitted only after Day 13 tag verification passes).
- **Internal Quarantine FIFO (`STAGING_DEPTH = 8` beats = 128 bytes default):** Recovered plaintext beats are buffered internally. When `prov_release_en_i == 0`, `prov_pt_valid_o` stays `0`.
- **Discard on `AUTH_FAIL`:** Asserting `quarantine_discard_i` synchronously zeroizes all staged FIFO entries and resets pointers.
- **Overflow Protection:** Messages exceeding `STAGING_DEPTH` assert `quarantine_overflow_o = 1` without corrupting earlier buffered beats (for larger messages, `STAGING_DEPTH` can be parameterized or paired with an external encrypted/quarantined SRAM region).

---

## 4. Day 12 Interface & Verification Summary
- **Day 12 Interface:** `result_state_o[319:0]` matches `ascon_encrypt.result_state_o` bit-for-bit across all lengths, ready for Day 12 Finalization (`S2^=K0, S3^=K1`, `Ascon-p[12]`, `T = (S3^K0) || (S4^K1)`).
- **Verification (`tb/ascon/tb_ascon_decrypt.sv`):** **73 / 73 Tests Passed, 0 Failures, 0 Warnings** (`0B..48B`, `p[8]` counts, `Enc==Dec` state symmetry, backpressure, `auth_pt_valid_o == 0`, quarantine discard, mid-op reset, invalid length error). Details in [day11_ascon_decryption_verification.md](../reports/day11_ascon_decryption_verification.md).
