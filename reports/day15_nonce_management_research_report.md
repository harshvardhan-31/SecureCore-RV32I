# Day 15 Research Report — Nonce Reuse Vulnerabilities & Hardware Nonce Management

**Project:** SecureCore-RV32I  
**Reference Standard:** NIST SP 800-232 (August 2025), *Ascon-AEAD128*  
**Architecture Specification:** [day15_nonce_management_architecture.md](../docs/day15_nonce_management_architecture.md)

---

## 1. Sources Studied
- **NIST SP 800-232 (August 2025):** `Ascon-AEAD128` initialization, `128`-bit key/nonce uniqueness requirement, and keystream derivation.
- **Repository RTL & Docs:** `rtl/ascon/ascon_init.sv` (external `key_i`/`nonce_i` ports), `docs/day4_security_register_map.md` (Group C `KEY_ID[2:0]`, `KEY_EPOCH`, Group D `NONCE_*` vs. `RX_NONCE_*`).

## 2. Key Technical Findings
1. **Ascon-AEAD128 Nonce Sensitivity:** Nonces are public (`128` bits) and do not require unpredictability, but `(K, N)` must **never** repeat for encryption. Reusing `(K, N)` yields identical initialization state and identical first-block keystream, breaking confidentiality (`P1 ^ P2 = C1 ^ C2`) even with a 128-bit authentication tag.
2. **Existing RTL Gap:** `ascon_init.sv` has no internal nonce counter or reuse guard; all protection must reside in a dedicated `nonce_manager` + `key_manager` subsystem.
3. **Reset Hazard:** Volatile flip-flops reset to `0` on power-on/warm reset; without persistent storage or mandatory post-reset key rotation, counter reset guarantees `(K, N)` reuse.

## 3. Architecture Decision & Trade-Offs
- **Selected:** **Structured Monotonic Nonce Generator** (`{domain_id, requester_id, key_id, reserved, key_epoch, tx_counter[63:0]}`) with `8` per-key counters, atomic round-robin arbitration, reserve-before-issue FSM, and sticky `CTR_MAX` lockout.
- **Rejected:** Pure TRNG/DRBG (requires analog entropy + SP 800-90B health tests unavailable on baseline FPGA/sim) and naive global counter (couples unrelated key lifecycles).

## 4. Security Requirements Summary (`NR-01` to `NR-07`)
- `NR-01` Unique `(key_id, key_epoch, nonce)` per accepted encryption.
- `NR-02` Reserve-before-issue (`ST_RESERVE` commits `ctr + 1` before `ST_ISSUE`) prevents reuse after aborts.
- `NR-03` Sticky `overflow_o[k]` lockout prohibits silent wraparound.
- `NR-04` Unauthorized/invalid requests reject without mutating counters.
- `NR-05` Fail-closed reset (`persist_valid_i` / mandatory rekey) blocks post-reset reuse.
- `NR-06` Atomic single-grant arbitration prevents multi-requester duplicates.
- `NR-07` `RX_NONCE` decryption path is isolated from TX counters.

## 5. Unresolved Design Decisions
- Choice between external NVM counter persistence vs. mandatory session rekeying on reset (`persist_valid_i` policy) for final SoC deployment.
- Final `domain_id` provisioning source (tie-off parameter vs. fuse/strap pins).
