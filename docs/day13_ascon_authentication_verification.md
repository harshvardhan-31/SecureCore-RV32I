# Day 13 — Ascon-AEAD128 Tag Comparison and Authentication Verification

## 1. Day 13 Objective
Implement and verify the **NIST SP 800-232 Ascon-AEAD128** constant-time 128-bit tag comparison (`ascon_tag_verify.sv`), authenticated plaintext quarantine guard (`ascon_plaintext_guard.sv`), and authentication controller (`ascon_auth_controller.sv`) so unauthenticated decrypted plaintext can never reach trusted consumers.

---

## 2. NIST SP 800-232 Reference & Authenticated Decryption
- **Specification:** NIST SP 800-232 (Final, August 2025): https://csrc.nist.gov/pubs/sp/800/232/final
- **Tag Generation vs. Tag Verification:** Day 12 (`ascon_finalize`) generates the 128-bit expected tag $T'$, whereas Day 13 (`ascon_tag_verify`) performs full-width comparison against the externally supplied tag $T_{\text{rcv}}$ and controls whether `ascon_plaintext_guard` releases or discards recovered plaintext.

---

## 3. Constant-Time 128-Bit Tag Comparison (`rtl/ascon/ascon_tag_verify.sv`)
- **Principle:** Evaluates all 128 bits simultaneously without early exit:
  ```systemverilog
  assign tag_difference = exp_tag_q ^ rcv_tag_q;
  assign tags_match     = ~(|tag_difference);
  ```
- **Handshake & Latency:** Captures `expected_tag_i` and `received_tag_i` on `start_i && !busy_o && !clear_i`; completes in a **fixed 2-cycle latency** (`ST_IDLE` → `ST_COMPARE` → `ST_IDLE`), pulsing `done_o` for 1 cycle with mutually exclusive `auth_success_o` and `auth_failure_o` (`auth_success_o && auth_failure_o` is impossible).
- **Important Caveat:** Fixed-latency digital RTL comparison eliminates data-dependent cycle variations in simulation; physical power/EM side-channel resistance is not claimed or tested.

---

## 4. Plaintext Quarantine & Authentication Controller (`ascon_plaintext_guard.sv`, `ascon_auth_controller.sv`)
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_BUFFER: "start_i (clear storage)"
    ST_BUFFER --> ST_RELEASE: "auth_valid_i && auth_success_i && !auth_failure_i"
    ST_BUFFER --> ST_DISCARD: "auth_valid_i && auth_failure_i"
    ST_RELEASE --> ST_IDLE: "last beat popped (done_o=1)"
    ST_DISCARD --> ST_IDLE: "zeroize FIFO, discarded_o=1, done_o=1"
```

- **Successful Authentication:** Enables `out_valid_o` in `ST_RELEASE`, draining buffered beats under `out_ready_i` backpressure.
- **Failed Authentication:** Never asserts `out_valid_o`, latches `auth_fail_latched_q` (cannot be overridden by a later success), zeroes all FIFO entries in `ST_DISCARD`, asserts `discarded_o = 1`, and raises `sec_auth_fail_event_o = 1` (future hook for Week 4 `security_monitor`; not yet wired to RV32I interrupt controller).
- **Reset & Stale-Data Protection:** `!rst_ni` or `clear_i` wipes all FIFO entries; `ascon_auth_controller` asserts `cmp_clear` on `start_i` so stale `auth_valid_o` from a prior transaction cannot leak.

---

## 5. Verification Summary & Day 14 Preparation
- **`tb_ascon_tag_verify`:** **47 / 47 PASS, 0 Failures** (Reset, Match all-zero/all-ones/nonzero, Fail LSB/mid/MSB/half/zero-vs-ones, fixed 2-cycle latency).
- **`tb_ascon_plaintext_guard`:** **31 / 31 PASS, 0 Failures** (Quarantine gating, backpressure, overflow, discard/zeroization, and full E2E `Init -> AD -> Enc -> Fin -> Dec -> Fin -> Auth` positive & tampered CT/AD/Tag negative tests).
- **Full Report:** [day13_ascon_authentication_verification.md](../reports/day13_ascon_authentication_verification.md).
- **Limitations:** `DEPTH = 8` beats (128B) internal buffer; full official NIST SP 800-232 KAT suite runs on **Day 14**.
