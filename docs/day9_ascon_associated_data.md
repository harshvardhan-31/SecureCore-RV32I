# Day 9 — Ascon-AEAD128 Associated Data Absorption

## 1. Day 9 Objective
Implement and independently verify the **NIST SP 800-232 Ascon-AEAD128** Associated Data (AD) absorption module (`rtl/ascon/ascon_ad.sv`) reusing Day 7's `ascon_permutation` (`Ascon-p[8]`) and accepting the initialized 320-bit state produced by Day 8's `ascon_init`.

> [!NOTE]
> All RTL and testbench files use the repository's existing `rtl/ascon/` and `tb/ascon/` directories. Plaintext encryption, ciphertext decryption, and finalization/tag verification are **not** implemented today (planned Day 10).

---

## 2. NIST SP 800-232 Reference & AD Overview
- **Specification:** NIST SP 800-232 (Final, August 2025), Section 4 (Ascon-AEAD128).
- **Parameters:** State = `320 bits` (`5 x 64 bits`), Rate $r = 128\text{ bits}$ (`S0 || S1`, 16 bytes), Capacity $c = 192\text{ bits}$ (`S2 || S3 || S4`), Intermediate Permutation = `Ascon-p[8]` (8 rounds, `rounds_12_i = 0`).

---

## 3. Input Interface, Rate Mapping & Padding (`rtl/ascon/ascon_ad.sv`)
- **Control Inputs:** `clk_i`, `rst_ni`, `clear_i`, `start_i`, `ad_empty_i`, `initial_state_i[319:0]`.
- **128-Bit Streaming Interface:** `ad_data_i[127:0]`, `ad_valid_i`, `ad_ready_o`, `ad_last_i`, `ad_byte_count_i[4:0]` (`1..16` valid when `ad_last_i == 1`).
- **Outputs:** `busy_o`, `done_o` (1-cycle pulse), `result_state_o[319:0]`.
- **Rate & Capacity Mapping (Little-Endian):**
  `S0 = state[319:256] ^ blk[63:0]` (bytes `0..7`), `S1 = state[255:192] ^ blk[127:64]` (bytes `8..15`); `S2..S4` (`[191:0]`) are preserved during rate XOR.
- **Empty AD (`ad_empty_i == 1`):** Skips block absorption and `Ascon-p[8]` entirely; proceeds directly to `ST_DOMAIN_SEP`.
- **Partial Final Block (`1..15` bytes):** `pad_ad_block()` copies bytes `0..(ad_byte_count_i - 1)`, places `8'h01` at byte index `ad_byte_count_i`, and zeroes upper bytes, followed by `Ascon-p[8]`.
- **Exact-Multiple Block (`16, 32, 48...` bytes):** When `ad_last_i == 1 && ad_byte_count_i == 16`, after absorbing the final 16-byte block and running `Ascon-p[8]`, the FSM enters `ST_PAD_EXTRA` to absorb `0x01 || 0^{120}` and run one additional `Ascon-p[8]`.
- **Domain Separation:** In `ST_DOMAIN_SEP`, `S4[63:0] <= S4[63:0] ^ 64'h8000_0000_0000_0000`.

---

## 4. FSM & Handshake Architecture
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_DOMAIN_SEP: "start_i && ad_empty_i"
    ST_IDLE --> ST_WAIT_DATA: "start_i && !ad_empty_i"
    ST_WAIT_DATA --> ST_PERM_START: "ad_valid_i (absorb + pad)"
    ST_PERM_START --> ST_PERM_WAIT: "perm_start=1, rounds_12=0"
    ST_PERM_WAIT --> ST_WAIT_DATA: "perm_done && !last_seen_q"
    ST_PERM_WAIT --> ST_PAD_EXTRA: "perm_done && last_seen_q && need_extra_pad_q"
    ST_PERM_WAIT --> ST_DOMAIN_SEP: "perm_done && last_seen_q && !need_extra_pad_q"
    ST_PAD_EXTRA --> ST_PERM_START: "absorb 0x01 || 0^120"
    ST_DOMAIN_SEP --> ST_IDLE: "S4 ^= 0x8000_0000_0000_0000, done_o=1"
```

---

## 5. Testbench, Reference Methodology & Results (`tb/ascon/tb_ascon_ad.sv`)
- Self-checking unit testbench with an independent NIST SP 800-232 `Ascon-p[8]` + AD reference (`ref_perm8`, `ref_ad_bytes`), covering Test Groups A–J: empty AD (`0B`), partial (`1B, 2B, 7B, 15B`), exact multiples (`16B, 32B, 48B`), mixed (`17B, 23B, 47B`), handshake stalls, input mutation, and back-to-back runs.
- **Executed in `Icarus Verilog 12.0` (`iverilog -g2012 -Wall`) + `vvp`:** **43 / 43 Tests Passed, 0 Failures, 0 Warnings** (details in [day9_ascon_verification.md](../reports/day9_ascon_verification.md)).

---

## 6. Known Limitations & Day 10 Preparation
- **Limitations:** Covers AD phase only; end-to-end NIST KAT vector comparison requires PT/CT and Finalization (Days 10–12).
- **Day 10 Preparation:** `result_state_o` from `ascon_ad` feeds directly into the Day 10 Plaintext/Ciphertext processing stage (`S_r ^= P_i` / `C_i`, `Ascon-p[8]` on full non-final blocks).

---

## 7. Day 9 Completion Checklist
- [x] Repository inspected.
- [x] Day 7 permutation reviewed.
- [x] Day 8 initialization reviewed.
- [x] Day 7 and Day 8 verification results checked.
- [x] NIST SP 800-232 consulted.
- [x] Associated-data algorithm understood.
- [x] Rate and capacity mapping verified.
- [x] Input interface implemented.
- [x] Input handshake implemented and documented.
- [x] Complete-block absorption implemented.
- [x] Partial-block handling implemented.
- [x] Padding implemented and verified.
- [x] Empty-AD behavior verified.
- [x] Exact-multiple lengths verified.
- [x] Domain separation implemented and verified.
- [x] p[8] integration verified.
- [x] Self-checking testbench created.
- [x] Boundary-length tests executed.
- [x] Handshake tests executed.
- [x] Independent reference comparisons completed.
- [x] Verification report created.
- [x] README and roadmap reviewed.
- [x] Exactly three meaningful Git commits created.
- [x] Final Git status checked.
- [ ] Remote synchronization verified (verified upon push).
