# Day 15 — Nonce Reuse Vulnerabilities and Intelligent Nonce-Manager Architecture

**Project:** SecureCore-RV32I  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), *Ascon-Based Lightweight Cryptography Standards for Constrained Devices* (`Ascon-AEAD128`)  
**Target RTL Path (Day 16, Not Yet Implemented):** `rtl/nonce_manager/nonce_manager.sv` (adapting the generic `rtl/security/` suggestion to the existing `rtl/nonce_manager/` repository directory)

> **Status Notice:** Day 15 is a security-research and architecture-design milestone. No `nonce_manager` RTL is implemented today, and **nonce uniqueness is NOT yet enforced in hardware**.

---

## 1. Day 15 Objective
Analyze the cryptographic consequences of nonce reuse in **Ascon-AEAD128 (NIST SP 800-232)**, evaluate hardware nonce-generation strategies, and specify a synthesizable, fail-closed **Intelligent Nonce Manager** (`nonce_manager`) architecture ready for incremental RTL implementation on Days 16–21.

---

## 2. NIST SP 800-232 Reference & Baseline Inspection Findings
Inspection of the current repository (`main` @ `b422d52`) confirms:
- `rtl/ascon/ascon_init.sv` accepts external `key_i[127:0]` and `nonce_i[127:0]` ports with no internal nonce counter, allocator, or reuse check.
- `rtl/nonce_manager/`, `rtl/key_manager/`, `rtl/security_monitor/`, and `rtl/fault_detector/` currently contain only `.gitkeep` (no RTL).
- `docs/day4_security_register_map.md` already defines **Group C** (`KEY_ID[2:0]` at `0x040`, supporting up to `8` key slots, and `KEY_EPOCH` at `0x04C`) and **Group D** (`NONCE_CTRL`, `NONCE_STATUS`, `NONCE_REQ`, `NONCE_DATA0..3` for HW-managed encryption nonces, plus `RX_NONCE_DATA0..3` for decryption receive nonces).
- Because the RV32I `cpu_core` (and any future DMA or security controller) can issue repeated or reset-interrupted encryption requests, **hardware-enforced nonce management** is required at the SoC security boundary.

---

## 3. Nonce Requirements for Ascon-AEAD128 (NIST SP 800-232)

| Parameter | NIST SP 800-232 Specification | Distinction / Policy Note |
|---|---|---|
| **Algorithm** | `Ascon-AEAD128` | Authenticated Encryption with Associated Data |
| **Secret Key (`K`)** | `128` bits | Must remain confidential; isolated in hardware (`key_manager`) |
| **Nonce (`N`)** | `128` bits | **Public** value (does **not** need to be secret); transmitted with ciphertext |
| **Core Uniqueness Invariant** | `(K, N)` pair must **never** repeat for encryption | **Algorithm requirement:** Every encryption under a given key `K` must use a distinct `N` |
| **Uniqueness vs. Unpredictability** | Uniqueness required; unpredictability **not** required by Ascon-AEAD128 | A deterministic monotonic counter satisfies Ascon-AEAD128 uniqueness |
| **Reuse vs. Random Collision** | Reuse = deterministic/accidental repeat (e.g., reset to 0); Collision = birthday bound | 128-bit random nonces have ~\(2^{-64}\) collision risk, whereas counter reset causes **certain** reuse |

**Why Authentication Does Not Make Nonce Reuse Safe:**  
In Ascon-AEAD128, initialization computes `S = Ascon-p[12](IV || K || N) ^ (0^192 || K)`. If `(K, N)` repeats across two encryptions, the initialized state `S` and first-block keystream `S[0:127]` (when AD also matches) are **identical**, directly exposing `P1 ^ P2 = C1 ^ C2` regardless of the 128-bit tag.

---

## 4. Nonce Reuse Vulnerabilities

1. **Confidentiality Break (Keystream Reuse):** Identical `(K, N, AD)` produces identical first-block keystream `S[0:127]`, leaking `P1 ^ P2` (many-time pad failure). Even with different AD, the initial state after `Ascon-init(K, N)` is identical.
2. **Integrity & Authentication Degradation:** Repeated `(K, N)` enables differential/algebraic state-recovery observations across forged or chosen-plaintext/AD queries, weakening AEAD security guarantees.
3. **Counter Reset Vulnerability:** Volatile counters in FPGA flip-flops reset to `0` on power-on, brown-out, or warm reset. If the same static key `K` is retained, nonce `0, 1, 2, ...` are immediately reused.
4. **Multi-Requester Race Conditions:** If RV32I software, DMA, and a security controller request encryption concurrently without atomic arbitration, two transactions can read/receive the same nonce.
5. **Interrupted / Aborted Transactions:** If a nonce is issued and an encryption aborts mid-way (reset, bus fault, software abort), **recycling** that nonce risks partial ciphertext/tag leakage under the same `(K, N)`.
6. **Replay Protection Is Separate:** Nonce uniqueness prevents *keystream reuse*; preventing an attacker from replaying an old valid `(AD, CT, Tag)` packet requires protocol-level sequence validation above the AEAD primitive.

---

## 5. Threat Model Table

| Threat | Possible Cause | Security Impact | Proposed Protection |
|---|---|---|---|
| **Nonce reuse on reset** | Volatile counter resets to 0 while key `K` persists | Catastrophic confidentiality & AEAD break | Persistent counter / key-epoch rotation / fail-closed lock on state loss |
| **Duplicate allocation** | Concurrent requests from CPU, DMA, or controller | Two encryptions share `(K, N)` | Single-cycle atomic round-robin arbiter + reservation lock |
| **Counter overflow / wrap** | Exhausted counter wraps from `MAX` back to `0` | Guaranteed reuse of earlier `(K, N)` | Sticky `exhausted`/`overflow` lockout; prohibit silent wraparound |
| **Interrupted transaction** | Warm reset, abort, or fault after nonce issue | Ambiguous state; recycling leaks `(K, N)` | Reserve-before-issue rule; never recycle an allocated nonce |
| **Unauthorized request** | Unprivileged or rogue bus master requests nonce | DoS (counter exhaustion) or misuse | Requester ID allowlist + `NONCE_CTRL` lock & security monitor alert |
| **Decryption path tampering** | Software writes `RX_NONCE` into TX counter | Corrupts TX counter or forces TX reuse | Strict hardware separation between `NONCE_DATA` (RO) and `RX_NONCE` (WO) |

---

## 6. Nonce-Generation Strategies & Comparison

### A. Monotonic Counter (`64`-bit per-key counter + `64`-bit structured prefix)
- **Mechanism:** Hardware increments a monotonic counter on every accepted encryption request.
- **Pros:** Deterministic uniqueness (zero collision probability up to \(2^{64}\) encryptions per key), minimal logic, zero entropy-source dependency, instant startup.
- **Risks:** Volatile registers lose state on power loss unless paired with NVM persistence or mandatory key rotation (rekeying) on reset.

### B. Random Nonce Generation (TRNG / DRBG)
- **Mechanism:** Samples a 128-bit True Random Number Generator (or NIST SP 800-90A DRBG) per request.
- **Pros:** No counter persistence needed across resets.
- **Risks:** Requires certified physical entropy source, continuous health tests (NIST SP 800-90B), startup warm-up latency, and non-zero collision probability; an ordinary LFSR/PRNG is **cryptographically unsafe** (predictable/short-cycle).

### C. Structured Nonce (`Domain/Device ID || Key Epoch || Monotonic Counter`)
- **Mechanism:** Partitions the 128-bit nonce into:
  - `nonce[127:96]` (`32` bits): `domain_id` / `device_id` + `requester_id` + `key_id`
  - `nonce[95:64]` (`32` bits): `key_epoch` (monotonically incremented across rekeys/boots)
  - `nonce[63:0]` (`64` bits): per-key monotonic `tx_counter`
- **Pros:** Combines deterministic per-key uniqueness with multi-device/multi-requester domain separation and explicit boot/key-epoch tracking.

| Strategy | Uniqueness Guarantee | Hardware Complexity | Persistence Requirement | Main Risks |
|---|---|---|---|---|
| **Pure Monotonic Counter** | Deterministic (`0` collisions up to `2^N`) | **Low** (adder + comparator) | High (counter must survive reset or rekey) | Reset-to-0 reuse if key persists; overflow |
| **Random (TRNG/DRBG)** | Probabilistic (~`2^-64` at 128b) | **High** (TRNG + health test + DRBG) | None | Entropy starvation, weak PRNG misuse |
| **Structured Monotonic** | Deterministic across `(domain, epoch, key, ctr)` | **Low–Medium** | Medium (epoch/rekey or NVM counter) | Requires disciplined epoch/rekey policy on reset |

---

## 7. Selected Architecture for SecureCore-RV32I
**Decision:** **Structured Monotonic Nonce Generator** (`{domain_id[15:0], requester_id[3:0], key_id[3:0], reserved[7:0], key_epoch[31:0], tx_counter[63:0]}` = `128` bits) with **per-key monotonic `tx_counter`** (`64` bits, or parameterized `CTR_WIDTH` for fast boundary simulation) and **fail-closed reset/overflow lockout**.

**Justification:**
1. Zero dependency on unimplemented analog TRNG hardware (suitable for FPGA and Icarus Verilog simulation).
2. Deterministic, provable uniqueness per `(key_id, key_epoch)` with explicit domain/requester separation.
3. Directly integrates with Day 4's `KEY_ID[2:0]` (`0x040`), `KEY_EPOCH` (`0x04C`), and Group D `NONCE_*` registers.
