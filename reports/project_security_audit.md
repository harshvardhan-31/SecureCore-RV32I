# Project Security Audit — SecureCore-RV32I (Day 1–Day 22)

**Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), *Ascon-AEAD128*

---

## 1. Cryptographic Correctness (NIST SP 800-232)
- **Status:** **PASS (Verified via `15` official `ascon/ascon-c` `LWC_AEAD_KAT_128_128.txt` vectors + `4` multi-block ref vectors in `tb_ascon_aead128_kat.sv`, `241/241`).**
- Verified `IV = 64'h0000_1000_808C_0001`, little-endian byte-to-64-bit-word ordering, `p[12]`/`p[8]` round constants, `0x01` padding, domain separation (`S4[63] ^= 1`), and finalization tag extraction.

## 2. Key Management & Authorization
- **Strengths:** `8 x 128`-bit slots in `key_manager.sv` have **no external read port**; `4 x 32`-bit provisioning stages in an isolated buffer; `key_access_controller.sv` snapshots request attributes in `ST_IDLE` and enforces `hw_auth_valid_i`, `requester_id_i`, and `priv_level_i`; `F-22-03` blocks reload during `pending_inval_q`.
- **Weaknesses / Boundaries:**
  - `key_manager.sv` exposes direct ports (`key_load_req_i`, etc.) at module level; SoC integration must route exclusively through `key_access_controller`.
  - Baseline `cpu_core.sv` has no `M/S/U` privilege CSRs; authorization relies on trusted hardware `hw_auth_valid_i`/`priv_level_i` inputs.
  - Volatile flip-flops lose keys on reset/power loss (no NVM/PUF root of trust).

## 3. Nonce Management
- **Strengths:** `nonce_manager.sv` enforces per-key monotonic counters, reserve-before-issue FSM (`ST_RESERVE` commits before `ST_ISSUE`), sticky `overflow_o` lockout (zero wraparound), redundant `shadow_ctr_q` integrity checks, 1-deep duplicate window (`ERR_DUPLICATE`), and sticky `ST_SEC_FAULT` lockout.
- **Limitations:**
  - **No Power-Cycle Persistence:** Volatile counters reset to `0` on `rst_ni==0`; relies on `persist_valid_i==0` fail-closed gate requiring `rekey_pulse_i`.
  - **1-Deep Duplicate Window:** Detects non-monotonicity/rollback relative to the last issued `(ctr, epoch)` per key, not arbitrary historical repeats across power cycles.

## 4. Authenticated Decryption & Quarantine
- **Strengths:** `ascon_tag_verify.sv` performs fixed 2-cycle full-width XOR comparison; `ascon_auth_controller.sv` quarantines provisional plaintext (`msg_out_valid_o == 0` until `auth_success_o == 1`) and discards on failure; `F-22-01` & `F-22-02` clear stale `auth`/`tag` state and wipe submodules on `ST_ERR`.
- **Limitation:** Fixed `QUARANTINE_DEPTH = 8` (`128 B` max authenticated decryption payload per transaction).

## 5. Out-of-Scope Physical Claims
RTL register clearing and fixed-latency simulation do **not** prove resistance to physical power/EM side-channel attacks, laser/EM fault injection, silicon remanence, or invasive probing.
