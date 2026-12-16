# Day 12 — Ascon-AEAD128 Finalization and Authentication-Tag Generation

## 1. Day 12 Objective
Implement and independently verify the **NIST SP 800-232 Ascon-AEAD128** finalization and 128-bit authentication-tag generation datapath (`rtl/ascon/ascon_finalize.sv`) reusing Day 7's `ascon_permutation` (`Ascon-p[12]`) and shared by both Day 10 encryption (`ascon_encrypt`) and Day 11 decryption (`ascon_decrypt`).

> [!IMPORTANT]
> `ascon_finalize` generates the 128-bit authentication tag $T$ **without** performing tag comparison or asserting an authenticated-success signal; constant-time tag verification and plaintext release belong to **Day 13**.

---

## 2. NIST SP 800-232 Finalization Algorithm & RTL Bit Mapping
1. **Final Key Injection ($S \leftarrow S \oplus (0^{128} \parallel K \parallel 0^{64})$):**
   - `S0`, `S1` (`state_q[319:192]`): unchanged.
   - `S2` (`state_q[191:128]`): XORed with `key_q[63:0]` ($K_0$).
   - `S3` (`state_q[127:64]`): XORed with `key_q[127:64]` ($K_1$).
   - `S4` (`state_q[63:0]`): unchanged.
2. **12-Round Permutation:** `ascon_permutation` executes `Ascon-p[12]` (`rounds_12_i = 1'b1`).
3. **Authentication-Tag Extraction ($T = S[192:319] \oplus K$):**
   - `tag_out_o[63:0]   = perm_state_out[127:64] ^ key_q[63:0]` ($S_3 \oplus K_0$).
   - `tag_out_o[127:64] = perm_state_out[63:0]   ^ key_q[127:64]` ($S_4 \oplus K_1$).

---

## 3. RTL Architecture, Handshake & Reset (`rtl/ascon/ascon_finalize.sv`)
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_PERM_START: "start_i (capture state_q, key_q)"
    ST_PERM_START --> ST_PERM_WAIT: "perm_start=1, rounds_12=1 (S2^=K0, S3^=K1)"
    ST_PERM_WAIT --> ST_IDLE: "perm_done (tag_out=(S3^K0)||(S4^K1), clear key_q, done_o=1)"
```

- **Inputs:** `clk_i`, `rst_ni`, `clear_i`, `start_i`, `state_i[319:0]`, `key_i[127:0]`.
- **Outputs:** `busy_o`, `done_o` (1-cycle pulse), `tag_out_o[127:0]`, `final_state_o[319:0]`.
- **Handshake & Security:** `start_i` is ignored while `busy_o == 1`; `tag_out_o` remains stable until the next accepted `start_i` or `!rst_ni || clear_i`; `key_q` is cleared immediately upon completion or reset and never exposed.

---

## 4. Shared Encryption/Decryption Finalization & Verification
- Both `ascon_encrypt.result_state_o` and `ascon_decrypt.result_state_o` produce identical pre-finalization states for matching $(K, N, A, P)$, so `ascon_finalize` produces identical `final_state_o` and `tag_out_o` for both paths.
- **Verification (`tb/ascon/tb_ascon_finalize.sv`):** **55 / 55 Tests Passed, 0 Failures, 0 Warnings** across 7 KAT scenarios (`0B/0B`, `7B/0B`, `0B/13B`, `0B/5B`, `0B/16B`, `0B/33B`, `21B/32B`), Enc==Dec symmetry, tag stability, and mid-op reset. Details in [day12_ascon_finalization_verification.md](../reports/day12_ascon_finalization_verification.md).
- **Limitations:** Constant-time tag comparison, `AUTH_FAIL` signaling, and official published NIST SP 800-232 JSON/KAT file parsing are scheduled for Days 13–14.
