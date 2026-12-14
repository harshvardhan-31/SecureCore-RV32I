# Day 10 — Ascon-AEAD128 Plaintext Processing and Encryption Datapath

## 1. Day 10 Objective
Implement and independently verify the **NIST SP 800-232 Ascon-AEAD128** plaintext processing and encryption datapath (`rtl/ascon/ascon_encrypt.sv`) reusing Day 7's `ascon_permutation` (`Ascon-p[8]`) and accepting the post-AD 320-bit state produced by Day 9's `ascon_ad`.

> [!NOTE]
> All RTL and testbench files use the repository's existing `rtl/ascon/` and `tb/ascon/` directories. Ciphertext decryption, finalization, and authentication tag generation/comparison are **not** implemented today (planned Days 11–13).

---

## 2. NIST SP 800-232 Reference & Algorithm
- **Specification:** NIST SP 800-232 (Final, August 2025), Section 4.1.1 & Algorithm 3: https://csrc.nist.gov/pubs/sp/800/232/final
- **Rate & Capacity:** $r = 128\text{ bits}$ (`S0 || S1`, 16 bytes little-endian), $c = 192\text{ bits}$ (`S2 || S3 || S4` preserved during XOR), permutation `Ascon-p[8]` (`rounds_12_i = 0`).
- **Complete 128-bit Block:** $S_r \leftarrow S_r \oplus P_i$, $C_i = S_r$, $S \leftarrow \text{Ascon-}p[8](S)$.
- **Final Padded Remainder ($\tilde{P}_t$, $0 \le \ell < 16$ bytes):** $S_r \leftarrow S_r \oplus \text{pad}(\tilde{P}_t, 128)$, $\tilde{C}_t = \lfloor S_r \rfloor_{\ell \text{ bytes}}$, **no trailing `Ascon-p[8]`**.
- **Empty & Exact-Multiple Handling:**
  - `0` bytes (`pt_empty_i = 1`): absorbs `0x01 || 0^{120}` into $S_r$, outputs `0` ciphertext bytes, `0` `p[8]` calls.
  - Exact multiples (`16, 32, 48...` bytes): processes $k$ full blocks (each outputting 16B CT + `Ascon-p[8]`), then enters `ST_PAD_EXTRA` to absorb `0x01 || 0^{120}` with **no** trailing `p[8]` and **no** extra CT output.

---

## 3. Module Interface & FSM (`rtl/ascon/ascon_encrypt.sv`)
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_IDLE: "start_i && pt_empty_i (S0^=1, done_o=1)"
    ST_IDLE --> ST_WAIT_DATA: "start_i && !pt_empty_i"
    ST_WAIT_DATA --> ST_ERROR: "pt_valid_i && invalid_last_len"
    ST_WAIT_DATA --> ST_OUTPUT_CT: "pt_valid_i && valid (XOR + mask CT)"
    ST_OUTPUT_CT --> ST_PERM_START: "ct_ready_i && is_full_blk_q"
    ST_OUTPUT_CT --> ST_IDLE: "ct_ready_i && !is_full_blk_q (done_o=1)"
    ST_PERM_START --> ST_PERM_WAIT: "perm_start=1, rounds_12=0"
    ST_PERM_WAIT --> ST_WAIT_DATA: "perm_done && !last_seen_q"
    ST_PERM_WAIT --> ST_PAD_EXTRA: "perm_done && last_seen_q"
    ST_PAD_EXTRA --> ST_IDLE: "S0^=1, done_o=1"
```

- **Inputs:** `clk_i`, `rst_ni`, `clear_i`, `start_i`, `pt_empty_i`, `initial_state_i[319:0]`, `pt_data_i[127:0]`, `pt_valid_i`, `pt_last_i`, `pt_byte_count_i[4:0]`, `ct_ready_i`.
- **Outputs:** `pt_ready_o`, `ct_data_o[127:0]`, `ct_valid_o`, `ct_last_o`, `ct_byte_count_o[4:0]`, `busy_o`, `done_o`, `error_o`, `result_state_o[319:0]`.
- **Backpressure & Padding Hygiene:** `ct_data_o`, `ct_last_o`, and `ct_byte_count_o` remain registered and stable while `ct_valid_o && !ct_ready_i`. `mask_ct_block()` zeroes all unused upper bytes (`>= ct_byte_count_o`) so padding bits never leak into ciphertext.

---

## 4. Verification & Day 11 Preparation
- **Self-Checking Testbench (`tb/ascon/tb_ascon_encrypt.sv`):** **69 / 69 Tests Passed, 0 Failures, 0 Warnings** across `0B, 1B, 7B, 15B, 16B, 17B, 31B, 32B, 33B, 47B, 48B`, input/output backpressure, `p[8]` invocation counts, mid-op reset, and invalid length error.
- **Day 7–10 Regression:** `tb_ascon_permutation` (`29/29`), `tb_ascon_init` (`16/16`), `tb_ascon_ad` (`60/60`), `tb_ascon_encrypt` (`69/69`). Details in [day10_ascon_encryption_verification.md](../reports/day10_ascon_encryption_verification.md).
- **Day 11 Preparation:** Implement ciphertext decryption (`P_i = S_r ^ C_i`, `S_r = C_i` for full blocks, `S_r ^= pad(P_tilde)` for final partial block) using the same `ascon_permutation` (`Ascon-p[8]`).
