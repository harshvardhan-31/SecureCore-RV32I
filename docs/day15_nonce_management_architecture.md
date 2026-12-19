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

---

## 8. Proposed Nonce-Manager Block Diagram (`rtl/nonce_manager/nonce_manager.sv`)

```mermaid
flowchart TD
    REQ["Multi-Requester Inputs (CPU / DMA / SecCtrl)"] --> ARB["Atomic Round-Robin Arbiter + Allowlist"]
    KM["Key Manager Status (key_valid, key_locked, key_epoch, rekey_pulse)"] --> VAL["Request & Key-Context Validator"]
    ARB --> VAL
    VAL --> FSM["Nonce Allocation FSM (IDLE -> CHECK -> RESERVE -> ISSUE -> COMPLETE)"]
    FSM --> CTR["Per-Key Monotonic Counter Bank (8 x 64-bit)"]
    CTR --> OV["Overflow & Exhaustion Detector (Sticky Lockout)"]
    OV --> FSM
    FSM --> FMT["128-bit Nonce Formatter (Domain || ReqID || KeyID || Epoch || Ctr)"]
    FMT --> ASCON["Ascon Init Interface (nonce_o, nonce_valid_o)"]
    OV --> MON["Security Monitor Alerts (overflow, reuse_attempt, unauth_req)"]
    NVM["Optional Persistent Counter / Boot-Epoch Provisioning"] -.-> CTR
```

---

## 9. Proposed Module Interface Table (`nonce_manager`)

Architectural parameterization:
- `NUM_KEYS = 8` -> `KEY_ID_WIDTH = 3` (matches `KEY_ID[2:0]` at `0x040` in `docs/day4_security_register_map.md`).
- `NUM_REQS = 3` -> `REQ_ID_WIDTH = 2` (`2'd0`: RV32I CPU, `2'd1`: DMA, `2'd2`: Security Controller).
- `CTR_WIDTH = 64` (parameterizable for simulation boundary testing).

| Signal | Direction | Width | Purpose | Timing / Handshake |
|---|---:|---:|---|---|
| `clk_i` | Input | 1 | System clock | Rising-edge synchronous |
| `rst_ni` | Input | 1 | Active-low synchronous reset | Clears FSM; triggers fail-closed lock if persistence unverified |
| `req_valid_i` | Input | `NUM_REQS` | Per-requester allocation request | Level/pulse held until `req_ready_o[r]` |
| `req_ready_o` | Output | `NUM_REQS` | Grant / acceptance to winning requester | 1-cycle grant on `ST_CHECK` pass |
| `req_key_id_i` | Input | `NUM_REQS*3` | Target key slot per requester | Sampled on `req_valid_i && req_ready_o` |
| `req_auth_mask_i` | Input | `NUM_REQS` | Authorized requester enable bitmask | Static/config from `SECURITY_CTRL` |
| `key_valid_i` | Input | `NUM_KEYS` | Key slot holds valid provisioned key | From `key_manager` |
| `key_epoch_i` | Input | `32` | Active monotonic key epoch | From `key_manager` |
| `rekey_pulse_i` | Input | `NUM_KEYS` | Pulses when slot `k` receives a fresh key | Resets slot `k` counter & clears overflow |
| `persist_valid_i` | Input | 1 | Boot persistence / fresh-key policy satisfied | Must be `1` or slot must rekey after reset |
| `nonce_o` | Output | 128 | Allocated 128-bit NIST SP 800-232 nonce | Valid when `nonce_valid_o == 1` |
| `nonce_valid_o` | Output | 1 | Allocated nonce ready for `ascon_init` | Held until `nonce_ack_i` |
| `nonce_ack_i` | Input | 1 | Consumer (`ascon_init`) accepted nonce | Completes `ST_ISSUE` -> `ST_COMPLETE` |
| `busy_o` | Output | 1 | Allocator busy | `1` outside `ST_IDLE` |
| `done_o` | Output | 1 | Allocation transaction complete | 1-cycle pulse in `ST_COMPLETE` |
| `overflow_o` | Output | `NUM_KEYS` | Sticky counter-exhaustion flag per key | Latched; cleared only by `rekey_pulse_i[k]` |
| `sec_err_o` | Output | 1 | Security error pulse (unauth, invalid key, overflow) | 1-cycle pulse to `security_monitor` |
| `err_code_o` | Output | 3 | Encoded error reason (`NONE`, `UNAUTH`, `BAD_KEY`, `OVERFLOW`, `NO_PERSIST`) | Valid with `sec_err_o` |

---

## 10. Nonce Allocation FSM Design

```mermaid
stateDiagram-v2
    [*] --> ST_IDLE
    ST_IDLE --> ST_CHECK : "req_valid_i != 0"
    ST_CHECK --> ST_REJECT : "unauth || !key_valid || !persist_ok"
    ST_CHECK --> ST_ERROR : "ctr == CTR_MAX || overflow_q[k]"
    ST_CHECK --> ST_RESERVE : "valid && !overflow"
    ST_RESERVE --> ST_ISSUE : "ctr[k] <= ctr[k] + 1 (committed)"
    ST_ISSUE --> ST_COMPLETE : "nonce_ack_i == 1"
    ST_COMPLETE --> ST_IDLE : "done_o=1 (1 cycle)"
    ST_REJECT --> ST_IDLE : "sec_err_o=1"
    ST_ERROR --> ST_IDLE : "overflow_o[k]=1, sec_err_o=1"
```

**Critical Reservation Rule (Abort/Interrupt Safety):**  
The per-key counter `ctr[k]` is **incremented and committed in `ST_RESERVE` BEFORE `nonce_valid_o` is asserted in `ST_ISSUE`**. Consequently, if `ascon_init` or the encryption datapath later aborts, stalls, or encounters a bus fault, the issued nonce is **already consumed** and can never be reallocated to another encryption under the same `(key_id, key_epoch)`.

---

## 11. Reset & Persistence Protection Strategy

1. **Volatile Register Reality:** Standard FPGA/ASIC flip-flops reset to `0` on power-on or hardware reset (`rst_ni == 0`). **Do NOT assume registers survive power loss.**
2. **Fail-Closed Reset Policy:** On `rst_ni == 0`, all key slots enter a **post-reset unverified state** (`persist_ok = 0`) unless either:
   - *(Option A — Persistent Counter)* A verified non-volatile monotonic counter (OTP/MRAM/Flash wear-leveled block) restores `ctr_q[k] >= last_committed + 1`, OR
   - *(Option B — Mandatory Rekey on Reset, Selected Baseline for FPGA/Sim)* `key_manager` enforces fresh key provisioning (`rekey_pulse_i[k]`) or increments `key_epoch` with a fresh session key after reset before `nonce_manager` permits encryption.
3. **Mid-Allocation Reset:** If `rst_ni` asserts during `ST_ISSUE`, the unacknowledged nonce is treated as burned; post-reset operation requires rekeying or persisted counter recovery.

---

## 12. Multi-Requester Arbitration & Protection
- **Atomic Arbitration:** A round-robin arbiter selects at most one requester `r` per allocation cycle (`ST_IDLE -> ST_CHECK`).
- **Requester Allowlist:** `req_auth_mask_i[r]` must be `1`; unauthorized requesters transition to `ST_REJECT`, assert `sec_err_o`, and **do not modify any counter**.
- **Domain Separation:** Embedding `requester_id[1:0]` in `nonce_o[111:110]` (or combining with atomic `tx_counter[63:0]`) guarantees that even across back-to-back grants to CPU and DMA, no two requesters can ever observe the same nonce.

---

## 13. Counter Overflow & Duplicate-Prevention Policy
- **Maximum & Final Valid Allocation:** For `CTR_WIDTH = W`, `CTR_MAX = (2^W) - 1`. When `ctr_q[k] == CTR_MAX`, that final value is **never** silently wrapped to `0`.
- **Sticky Lockout:** Attempting allocation when `ctr_q[k] == CTR_MAX` transitions to `ST_ERROR`, latches `overflow_o[k] <= 1'b1`, asserts `sec_err_o` (`ERR_OVERFLOW`), and blocks all further encryption under key slot `k` until `rekey_pulse_i[k]` installs a new key.
- **Zero Silent Wraparound:** Wraparound from `CTR_MAX` to `0` is **strictly prohibited**.

---

## 14. Key & Nonce Lifecycle Relationship (Preparing for Day 18)
- **Per-Key State:** Each of the `8` key slots maintains its own `(ctr_q[k], overflow_q[k], epoch_q[k])` tuple; keys do **not** share one global counter.
- **Safe Rekeying:** Only when `key_manager` commits a **genuinely new** 128-bit key to slot `k` and increments `key_epoch` may `rekey_pulse_i[k]` reset `ctr_q[k]` to `0` and clear `overflow_q[k]`.
- **In-Flight Old-Key Transactions:** A key slot cannot be overwritten (`key_locked == 1`) while `nonce_manager` or `ascon_init` is busy using that slot.

---

## 15. Explicit Security Invariants (Future RTL Verification Targets)

| ID | Security Invariant | Enforcing Mechanism |
|---|---|---|
| **NR-01** | Every accepted allocation produces a strictly unique `(key_id, key_epoch, nonce)` | Per-key monotonic `ctr_q[k]` + epoch prefix |
| **NR-02** | A reserved/issued nonce is never reallocated even after abort/fault | `ST_RESERVE` commits `ctr_q[k] + 1` before `ST_ISSUE` |
| **NR-03** | Counter exhaustion never wraps around to `0` | `CTR_MAX` check + sticky `overflow_o[k]` lockout |
| **NR-04** | Invalid or unauthorized requests never consume or mutate counter state | `ST_CHECK -> ST_REJECT` bypasses `ST_RESERVE` |
| **NR-05** | Reset cannot silently reuse a prior `(K, N)` range | Fail-closed `persist_valid_i` / mandatory rekey gate |
| **NR-06** | Competing requesters cannot receive duplicate nonces | Single-grant atomic arbiter + `ST_IDLE` lock |
| **NR-07** | Decryption `RX_NONCE` writes cannot alter encryption counters | Separate WO MMIO path (`0x0B0–0x0BC`) |

---

## 16. Verification Matrix (Future Plan — Days 16, 17, 20, 21)

> **Note:** All items below are **planned future verification tests** and have **not** been executed yet.

| Scenario | Target Invariant | Planned Day | Expected Behavior |
|---|---|---|---|
| Normal allocation & back-to-back requests | NR-01 | Day 16 | Strictly increasing nonces; `done_o` 1-cycle pulse |
| `nonce_ack_i` backpressure stall | NR-01, NR-02 | Day 16 | `nonce_valid_o` & `nonce_o` held stable until `nonce_ack_i` |
| Concurrent multi-requester requests | NR-06 | Day 16 | Atomic round-robin grant; zero duplicate nonces |
| Unauthorized requester (`req_auth_mask_i=0`) | NR-04 | Day 16 | `ST_REJECT`, `sec_err_o=1`, counter unchanged |
| Counter near `CTR_MAX` & exhaustion | NR-03 | Day 17 | Sticky `overflow_o[k]=1`, `sec_err_o=1`, zero wraparound |
| Duplicate detection & abort after `ST_RESERVE` | NR-02 | Day 17 | Reserved nonce never reissued after mid-op abort |
| Reset during/after allocation (`persist_valid_i=0`) | NR-05 | Day 17 / 20 | Fail-closed lockout until `rekey_pulse_i` or recovery |
| Multi-key context switching & rekeying | NR-01, NR-07 | Day 20 / 21 | Independent counters; `rekey_pulse_i` resets only target slot |

---

## 17. Day 16 Implementation Requirements
Day 16 (`rtl/nonce_manager/nonce_manager.sv` + `tb/security/tb_nonce_manager.sv`) will implement:
1. Parameterized `NUM_KEYS=8`, `NUM_REQS=3`, `CTR_WIDTH` (default `64`, small parameter e.g. `8` for fast overflow testing in Day 17).
2. Round-robin multi-requester arbiter + `req_auth_mask_i` check.
3. Allocation FSM (`ST_IDLE`, `ST_CHECK`, `ST_RESERVE`, `ST_ISSUE`, `ST_COMPLETE`, `ST_REJECT`, `ST_ERROR`).
4. Per-key monotonic counter bank + `CTR_MAX` sticky overflow check.
5. `nonce_valid_o` / `nonce_ack_i` handshake compatible with `ascon_init`.
6. Deferred to **Day 17**: advanced duplicate-detection assertions, exhaustion stress tests, persistent-state failure injection, and fault-handling hooks.

---

## 18. Known Limitations & Unresolved Design Decisions
- **Non-Volatile Storage:** Baseline FPGA/simulation targets lack on-chip NVM; `persist_valid_i` assumes mandatory post-reset rekeying (`key_manager`, Day 18) unless an external NVM controller is added later.
- **DMA/Peripheral Requesters:** Only `cpu_core` exists as a bus master today; `NUM_REQS=3` prepares ports for future DMA/security-controller integration.
- **No Hardware Enforcement Yet:** `nonce_manager` RTL does not exist on Day 15.

---

## 19. Day 15 Completion Summary
Day 15 established the NIST SP 800-232 nonce-reuse threat model, evaluated monotonic/random/structured strategies, and specified the `nonce_manager` interface, atomic FSM, per-key counter policy, reset-safe fail-closed behavior, and Day 16–21 verification plan.
