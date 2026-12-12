# Day 8 — Ascon-AEAD128 Initialization RTL Implementation

## 1. Day 8 Objective
Implement and independently verify the **NIST SP 800-232 Ascon-AEAD128** initialization stage (`rtl/ascon/ascon_init.sv`) by reusing Day 7's `ascon_permutation` (`Ascon-p[12]`) and verifying key/nonce capture, initial 320-bit state construction, 12-round permutation execution, and post-permutation key injection.

> [!NOTE]
> All RTL and testbench files use the repository's existing `rtl/ascon/` and `tb/ascon/` directories. Associated-data absorption, encryption/decryption, and tag generation are **not** implemented today (planned Days 9–10).

---

## 2. NIST SP 800-232 Reference & Parameters
- **Specification:** NIST SP 800-232 (Final, August 2025), Section 4 (Ascon-AEAD128).
- **Parameters:** Secret key = `128 bits`, Nonce = `128 bits`, State = `320 bits` (`5 x 64 bits`), Initialization Vector = `64'h0000_1000_808C_0001`, Permutation = `Ascon-p[12]` (12 rounds).

---

## 3. Initialization Process, IV, State Construction & Key/Nonce Placement
1. **Initial 320-Bit State Construction:**
   $$S_{\text{init}} = \text{IV} \parallel K_0 \parallel K_1 \parallel N_0 \parallel N_1$$
   In NIST SP 800-232 little-endian word order, `K0 = key_q[63:0]`, `K1 = key_q[127:64]`, `N0 = nonce_q[63:0]`, `N1 = nonce_q[127:64]`, mapped to `{S0, S1, S2, S3, S4}`.
2. **12-Round Permutation:** `ascon_permutation` runs `Ascon-p[12]` (`rounds_12_i = 1'b1`).
3. **Post-Permutation Key Injection:**
   $$S_3 \leftarrow S_3 \oplus K_0, \quad S_4 \leftarrow S_4 \oplus K_1$$
   (`S0`, `S1`, `S2` pass through unmodified from `perm_state_out[319:128]`).

---

## 4. RTL Module Architecture & FSM (`rtl/ascon/ascon_init.sv`)
```mermaid
stateDiagram-v2
    [*] --> ST_IDLE: "!rst_ni || clear_i"
    ST_IDLE --> ST_PERM_START: "start_i (capture key_q, nonce_q)"
    ST_PERM_START --> ST_PERM_WAIT: "perm_start=1, rounds_12=1"
    ST_PERM_WAIT --> ST_IDLE: "perm_done (S3^=K0, S4^=K1, done_o=1)"
```

- **Inputs:** `clk_i`, `rst_ni`, `clear_i`, `start_i`, `key_i[127:0]`, `nonce_i[127:0]`.
- **Outputs:** `busy_o`, `done_o` (1-cycle pulse), `initialized_state_o[319:0]`.
- **Security Hygiene:** Captures `key_q`/`nonce_q` on `start_i && !busy_o` (external input changes mid-operation have no effect), ignores `start_i` while `busy_o == 1`, clears `key_q`/`nonce_q` upon completion or `!rst_ni || clear_i`, and exposes no raw key debug ports.

---

## 5. Testbench Architecture, Reference Methodology & Results (`tb/ascon/tb_ascon_init.sv`)
- Self-checking unit testbench with an independent NIST SP 800-232 reference model (`ref_init_state`, `ref_perm12`, `ref_ascon_init`) covering Test Groups A–G.
- **Executed in `Icarus Verilog 12.0` (`iverilog -g2012 -Wall`) + `vvp`:** **16 / 16 Tests Passed, 0 Failures, 0 Warnings** (details in [day8_ascon_verification.md](../reports/day8_ascon_verification.md)).

---

## 6. Known Limitations, Design Decisions & Day 9 Preparation
- **Limitations:** Covers initialization only; official NIST KAT end-to-end AEAD vector verification requires AD, PT/CT, and Finalization (Days 9–12).
- **Design Decision:** Added `ST_PERM_START` (1 cycle) after capturing `key_q`/`nonce_q` so `perm_state_in` is registered and glitch-free before asserting `perm_start`.
- **Day 9 Preparation:** `initialized_state_o` feeds directly into the Day 9 Associated Data (AD) absorption module (`S_r ^= A_i`, `Ascon-p[8]`, and domain separation `S4 ^= 0x8000_0000_0000_0000`).

---

## 7. Day 8 Completion Checklist
- [x] Repository inspected.
- [x] Day 7 RTL reviewed.
- [x] Day 7 verification results reviewed.
- [x] NIST SP 800-232 consulted.
- [x] Initialization procedure understood.
- [x] Initialization vector verified.
- [x] Key and nonce placement verified.
- [x] Initial 320-bit state implemented.
- [x] Initialization module implemented.
- [x] Day 7 permutation reused.
- [x] Twelve-round execution verified.
- [x] Post-permutation key injection implemented.
- [x] FSM and handshake behavior implemented.
- [x] Self-checking testbench created.
- [x] Input capture tested.
- [x] Initial state tested.
- [x] Permutation output tested.
- [x] Key injection tested.
- [x] Final initialized state independently checked.
- [x] Simulation report created.
- [x] README and roadmap reviewed.
- [x] Exactly three meaningful Git commits created.
- [x] Final Git status checked.
- [ ] Remote synchronization verified (verified upon push).
