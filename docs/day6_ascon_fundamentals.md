# Day 6 — Ascon-AEAD128 Fundamentals and NIST SP 800-232 Specification Analysis

## 1. Day 6 Objective
Develop a complete, specification-accurate understanding of the standardized **Ascon-AEAD128** authenticated encryption algorithm defined in **NIST SP 800-232** before implementing the 320-bit state and permutation RTL on Day 7.

> [!IMPORTANT]
> Day 6 is strictly an algorithm study, hardware planning, and verification planning day. **No Ascon or security RTL is implemented today.**

---

## 2. Official NIST SP 800-232 Reference
- **Primary Standard:** NIST Special Publication 800-232 (*Ascon-Based Lightweight Cryptography Standards for Constrained Devices*, Final, August 2025): https://csrc.nist.gov/pubs/sp/800/232/final
- **Target Primitive:** **Ascon-AEAD128** (Section 4 of NIST SP 800-232).

### Critical Differences Between NIST SP 800-232 and Older Ascon v1.2
Implementing Ascon v1.2 constants or byte ordering will fail NIST SP 800-232 test vectors. Key changes in the finalized NIST standard include:

| Feature | Older Ascon v1.2 (Submission) | Standardized NIST SP 800-232 (Ascon-AEAD128) |
| :--- | :--- | :--- |
| **Byte & Bit Ordering** | Big-endian | **Little-endian** (byte 0 in LSB `[7:0]`, matching RV32I memory) |
| **Intermediate Permutation ($p^b$)** | `Ascon-p[6]` (6 rounds) | **`Ascon-p[8]` (8 rounds)** |
| **Initialization Vector (`IV`)** | `0x80400c0600000000` | **`0x00001000808c0001`** (little-endian encoding of $a=12, b=8, r=128, k=128$) |
| **Round Constants ($c_r$)** | Defined for 12 rounds (`0xf0..0x4b`) | Extended to **16 rounds** (`0x3c..0x4b`, `p[12]` uses `0xf0..0x4b`, `p[8]` uses `0xb4..0x4b`) |
| **Domain Separation Bit** | `0x0000000000000001` (LSB of $S_4$) | **`0x8000000000000000`** (MSB of $S_4$, bit 63) |
| **Padding Byte** | `0x80` (big-endian `1 \|\| 0*`) | **`0x01`** at byte index `len % 8` (little-endian `1 \|\| 0*`) |

---

## 3. Authenticated Encryption with Associated Data (AEAD) Fundamentals
- **Confidentiality:** Plaintext ($P$) is transformed into Ciphertext ($C$) so unauthorized observers cannot recover $P$.
- **Integrity & Authentication:** A cryptographic **Authentication Tag ($T$)** binds the Ciphertext, Secret Key ($K$), Nonce ($N$), and Associated Data ($A$) so any bit-flip, truncation, or forgery is detected during decryption.
- **Why Encryption Alone Is Insufficient:** Unauthenticated encryption (e.g., raw stream ciphers or CTR mode) provides confidentiality but **no integrity**—an attacker can flip bits in $C$ to cause predictable changes in $P$ (malleability) or replay/forge packets.
- **Encryption vs. Decryption vs. AEAD:**
  - *Plain Encryption/Decryption:* Transforms $P \leftrightarrow C$ without verifying authenticity.
  - *Authenticated Encryption (AE):* $(K, N, A, P) \rightarrow (C, T)$.
  - *Authenticated Decryption (AD):* $(K, N, A, C, T) \rightarrow P$ if tag matches, or $\bot$ (`AUTH_FAIL`) if verification fails.
- **Proposed `SecureCore-RV32I` Use Case (`PROPOSED`):** Firmware configures `CRYPTO_CONFIG`, requests a fresh nonce via `NONCE_REQ`, streams $A$ and $P$ through `CRYPTO_DATA_IN`, reads $C$ from `CRYPTO_DATA_OUT`, and reads $T$ from `CRYPTO_TAG_OUT0..3` (as specified in Day 4).

---

## 4. Verified Ascon-AEAD128 Parameter Table

| Parameter | Value | Specification Reference | Verified |
| :--- | :--- | :--- | :--- |
| **Key Size ($k$)** | 128 bits (16 bytes) | NIST SP 800-232, Sec. 4 | Yes |
| **Nonce Size ($n$)** | 128 bits (16 bytes) | NIST SP 800-232, Sec. 4 | Yes |
| **Internal State Size** | 320 bits (five 64-bit words $S_0..S_4$) | NIST SP 800-232, Sec. 3 | Yes |
| **Rate ($r$)** | 128 bits (16 bytes = $S_0 \parallel S_1$) | NIST SP 800-232, Sec. 4 | Yes |
| **Capacity ($c$)** | 192 bits (24 bytes = $S_2 \parallel S_3 \parallel S_4$) | NIST SP 800-232, Sec. 4 | Yes |
| **Tag Size ($t$)** | 128 bits (16 bytes) | NIST SP 800-232, Sec. 4 | Yes |
| **Initialization Vector (`IV`)** | `64'h0000_1000_808C_0001` | NIST SP 800-232, Sec. 4 | Yes |
| **Init / Final Permutation** | `Ascon-p[12]` (12 rounds, $a = 12$) | NIST SP 800-232, Sec. 3 & 4 | Yes |
| **Intermediate Permutation** | `Ascon-p[8]` (8 rounds, $b = 8$) | NIST SP 800-232, Sec. 3 & 4 | Yes |
| **Byte / Bit Ordering** | Little-endian (LSB first) | NIST SP 800-232, Sec. 2 | Yes |
| **Padding Rule** | Append `1` bit (`0x01` byte) then `0` bits to 128-bit block | NIST SP 800-232, Sec. 4 | Yes |

- **Why 320-bit State?** In a sponge/duplex construction, security against generic attacks requires capacity $c \ge 2k$ (or $c = 192$ bits for 128-bit security with keyed sponge bounds), while $r = 128$ bits enables high throughput ($16$ bytes per `Ascon-p[8]`). $128 + 192 = 320$ bits maps cleanly to five 64-bit registers (`X0..X4`).

---

## 5. 320-Bit Internal State Organization
In NIST SP 800-232, the 320-bit state $S$ is partitioned into five 64-bit words $(S_0, S_1, S_2, S_3, S_4)$:
- **Rate ($S_r$, 128 bits):** $S_0 \parallel S_1$ — absorbs AD/Plaintext/Ciphertext and squeezes Ciphertext/Plaintext.
- **Capacity ($S_c$, 192 bits):** $S_2 \parallel S_3 \parallel S_4$ — preserves secret state, key injection, domain separation, and tag extraction.

```mermaid
flowchart TB
    subgraph State["Conceptual 320-Bit Ascon State S (NIST SP 800-232)"]
        direction LR
        subgraph Rate["Rate S_r (128 bits)"]
            X0["S0 / X0 (64 bits)"]
            X1["S1 / X1 (64 bits)"]
        end
        subgraph Cap["Capacity S_c (192 bits)"]
            X2["S2 / X2 (64 bits)"]
            X3["S3 / X3 (64 bits)"]
            X4["S4 / X4 (64 bits)"]
        end
    end
```

- **Planned Day 7 SystemVerilog Representation (`PROPOSED`):** Five 64-bit registers `logic [63:0] x0_q, x1_q, x2_q, x3_q, x4_q;` (or packed `logic [4:0][63:0] state_q`).

---

## 6. Initialization Phase
1. **State Construction (Concatenation):**
   $$S \leftarrow \text{IV} \parallel K_0 \parallel K_1 \parallel N_0 \parallel N_1$$
   where $S_0 = \text{0x0000\_1000\_808C\_0001}$, $(S_1, S_2) = K[127:0]$, $(S_3, S_4) = N[127:0]$ (little-endian 64-bit words).
2. **Initial Permutation:** Apply `Ascon-p[12]` ($S \leftarrow p^{12}(S)$).
3. **Post-Init Key Injection (XOR):**
   $$S \leftarrow S \oplus (0^{192} \parallel K_0 \parallel K_1) \quad \text{i.e., } S_3 \leftarrow S_3 \oplus K_0,\; S_4 \leftarrow S_4 \oplus K_1$$

```mermaid
flowchart LR
    INIT["Load S = IV || K || N"] --> P12["Apply Ascon-p[12]"]
    P12 --> KINJ["S3 ^= K0, S4 ^= K1"]
    KINJ --> AD["Proceed to AD / PT Phase"]
```

---

## 7. Associated Data (AD) Processing
Associated Data ($A$) is authenticated (bound into the tag) **without** being encrypted.
- **Empty AD ($|A| = 0$):** Skip block absorption and `Ascon-p[8]` entirely; **still apply domain separation**.
- **Non-Empty AD ($|A| > 0$):**
  1. Pad $A$ with `0x01` followed by zero bits to a multiple of 128 bits ($16$ bytes): $A_1, \dots, A_s$.
  2. For each 128-bit block $A_i = (A_{i,0}, A_{i,1})$:
     $$S_0 \leftarrow S_0 \oplus A_{i,0}, \quad S_1 \leftarrow S_1 \oplus A_{i,1}, \quad S \leftarrow p^8(S)$$
  3. **Partial Final Block:** Valid bytes occupy LSBs; `0x01` is XORed at byte index $|A| \bmod 16$.
- **Domain Separation (Always Executed After AD Phase):**
  $$S_4 \leftarrow S_4 \oplus \text{0x8000\_0000\_0000\_0000}$$

---

## 8. Plaintext Processing (Encryption)
Split $P$ into full 128-bit blocks $P_1 \dots P_{t-1}$ and a final block $\tilde{P}_t$ of length $0 \le \ell < 16$ bytes (for $|P| = 0$, $\tilde{P}_t$ is empty with $\ell = 0$):
   - **Full blocks ($i = 1 \dots t-1$):**
     $$S_0 \leftarrow S_0 \oplus P_{i,0},\quad S_1 \leftarrow S_1 \oplus P_{i,1},\quad C_i = (S_0, S_1),\quad S \leftarrow p^8(S)$$
   - **Final block ($\tilde{P}_t$, padded with `0x01` at byte $\ell$):**
     $$S_r \leftarrow S_r \oplus \text{pad}(\tilde{P}_t), \quad \tilde{C}_t = \lfloor S_r \rfloor_{\ell \text{ bytes}}$$
     (No $p^8$ after the final block; proceed directly to Finalization.)

```mermaid
flowchart LR
    P["Plaintext Block Pi"] --> XOR_E["Sr ^= Pi"]
    XOR_E --> C["Output Ci = Sr (truncated on final)"]
    XOR_E -->|"If full non-final block"| P8_E["Apply Ascon-p[8]"]
    XOR_E -->|"If final block"| FIN_E["To Finalization"]
```

---

## 9. Ciphertext Processing (Decryption)
1. **Full blocks ($i = 1 \dots t-1$):**
   $$P_i = (S_0 \oplus C_{i,0},\; S_1 \oplus C_{i,1}), \quad S_0 \leftarrow C_{i,0},\; S_1 \leftarrow C_{i,1},\quad S \leftarrow p^8(S)$$
2. **Final block ($\tilde{C}_t$ of $\ell$ bytes):**
   $$\tilde{P}_t = \lfloor S_r \rfloor_{\ell \text{ bytes}} \oplus \tilde{C}_t, \quad S_r \leftarrow S_r \oplus \text{pad}(\tilde{P}_t)$$
   *(Note: In decryption, the rate $S_r$ is **replaced** by ciphertext $C_i$ for full blocks, whereas in encryption $S_r$ is XORed with $P_i$.)*

```mermaid
flowchart LR
    C["Ciphertext Block Ci"] --> XOR_D["Pi = Sr ^ Ci"]
    C -->|"Full block: Sr = Ci"| P8_D["Apply Ascon-p[8]"]
    XOR_D -->|"Final block: Sr ^= pad(Pi)"| FIN_D["To Finalization & Tag Check"]
```

---

## 10. Finalization
1. **Key Injection:**
   $$S \leftarrow S \oplus (0^{128} \parallel K_0 \parallel K_1 \parallel 0^{64}) \quad \text{i.e., } S_2 \leftarrow S_2 \oplus K_0,\; S_3 \leftarrow S_3 \oplus K_1$$
2. **Final Permutation:** Apply `Ascon-p[12]` ($S \leftarrow p^{12}(S)$).
3. **Tag Extraction:**
   $$T = (S_3 \oplus K_0) \parallel (S_4 \oplus K_1)$$

---

## 11. Authentication & Plaintext Release Policy
- **Standardized Behavior:** During decryption, hardware computes $T' = (S_3 \oplus K_0) \parallel (S_4 \oplus K_1)$ and compares $T' == T_{\text{in}}$ in constant time. If $T' \ne T_{\text{in}}$, authentication fails (`AUTH_FAIL = 1`).
- **SoC Protective Behavior (`PROPOSED`):** Unauthenticated plaintext must **never** be exposed to software as valid data before tag verification succeeds; `CRYPTO_DATA_OUT` is gated/buffered and zeroized on `AUTH_FAIL == 1`.

---

## 12. Ascon Permutation (`Ascon-p`)
Each round applies three sequential transformations: $p = p_L \circ p_S \circ p_C$.

---

## 13. Round Constants ($p_C$)
For round index $r \in [0, 15]$, NIST SP 800-232 defines $c_r = ((0\text{x}0\text{f} - r) \ll 4) \mid r$, XORed into the LSB of $S_2$ ($S_2 \leftarrow S_2 \oplus c_r$):
- **`Ascon-p[12]` ($r = 0..11$):** `0xf0`, `0xe1`, `0xd2`, `0xc3`, `0xb4`, `0xa5`, `0x96`, `0x87`, `0x78`, `0x69`, `0x5a`, `0x4b`.
- **`Ascon-p[8]` ($r = 4..11$):** `0xb4`, `0xa5`, `0x96`, `0x87`, `0x78`, `0x69`, `0x5a`, `0x4b`.

---

## 14. Substitution Layer ($p_S$)
Bit-sliced 5-bit nonlinear S-box applied in parallel across all 64 bit-positions of $(x_0, x_1, x_2, x_3, x_4)$:
1. **Pre-mix:** $x_0 \leftarrow x_0 \oplus x_4$; $\; x_4 \leftarrow x_4 \oplus x_3$; $\; x_2 \leftarrow x_2 \oplus x_1$.
2. **Core Nonlinear Step ($\chi$-like):**
   $$t_i = x_i \oplus (\neg x_{(i+1)\bmod 5} \land x_{(i+2)\bmod 5}) \quad \text{for } i = 0..4$$
3. **Post-mix:** $t_1 \leftarrow t_1 \oplus t_0$; $\; t_0 \leftarrow t_0 \oplus t_4$; $\; t_3 \leftarrow t_3 \oplus t_2$; $\; t_2 \leftarrow \neg t_2$.

---

## 15. Linear Diffusion Layer ($p_L$)
Independent 64-bit right-rotations ($\ggg$) and XORs provide full bit diffusion across each word:
- $S_0 \leftarrow S_0 \oplus (S_0 \ggg 19) \oplus (S_0 \ggg 28)$
- $S_1 \leftarrow S_1 \oplus (S_1 \ggg 61) \oplus (S_1 \ggg 39)$
- $S_2 \leftarrow S_2 \oplus (S_2 \ggg 1) \oplus (S_2 \ggg 6)$
- $S_3 \leftarrow S_3 \oplus (S_3 \ggg 10) \oplus (S_3 \ggg 17)$
- $S_4 \leftarrow S_4 \oplus (S_4 \ggg 7) \oplus (S_4 \ggg 41)$

---

## 16. Permutation Round Configuration

| Permutation | Number of Rounds | Purpose in Ascon-AEAD128 | Verified |
| :--- | :---: | :--- | :--- |
| `Ascon-p[12]` | 12 | Initialization and Finalization | Yes (NIST SP 800-232) |
| `Ascon-p[8]` | 8 | Associated Data and Plaintext/Ciphertext block absorption | Yes (NIST SP 800-232) |

---

## 17. Hardware Implementation Requirements (`PROPOSED` for Day 7+)

| Hardware Block | Purpose | Required Inputs | Required Outputs | Day 7 Implementation |
| :--- | :--- | :--- | :--- | :--- |
| **320-bit State Register** | Stores five 64-bit state words (`x0..x4`) | `clk_i`, `rst_ni`, `state_we`, `next_state[319:0]` | `state_q[319:0]` | Yes |
| **Round Counter** | Tracks permutation round index (`0..11` or `4..11`) | `clk_i`, `rst_ni`, `start_i`, `num_rounds` | `round_idx[3:0]`, `done_o` | Yes |
| **Round Constant Gen ($p_C$)** | Generates `c_r = ((4'hF - r) << 4) \| r` | `round_idx[3:0]` | `rc[7:0]` (XORed into `x2[7:0]`) | Yes |
| **Substitution Layer ($p_S$)** | 64-wide bit-sliced 5-bit nonlinear S-box | `x0..x4` (64b each) | `t0..t4` (64b each) | Yes |
| **Linear Diffusion ($p_L$)** | 5 independent 64-bit rotate-XOR networks | `t0..t4` (64b each) | `next_x0..x4` (64b each) | Yes |
| **Permutation Datapath** | Combines $p_C \rightarrow p_S \rightarrow p_L$ in 1 round | `state_q`, `round_idx` | `round_out[319:0]` | Yes |
| **AEAD Control FSM** | Sequences Init, AD, PT/CT, Finalization, Tag | `start`, `mode`, `ad_len`, `data_len` | `in_ready`, `out_valid`, `done` | Week 2 (Day 8–10) |

---

## 18. Hardware Architecture Trade-Offs

| Architecture | Area | Latency | Throughput | Control & Verification Complexity |
| :--- | :--- | :--- | :--- | :--- |
| **1. Fully Unrolled** (8 or 12 rounds combinational) | Very High (8–12x S-box + diffusion) | 1 cycle per `Ascon-p` | Very High (single-cycle) | Simple FSM, long critical path (hurts RV32I `f_max`) |
| **2. Iterative (1 round/cycle)** *(Recommended)* | Low (1x `p_round`) | 12 cycles (`p[12]`), 8 cycles (`p[8]`) | Moderate | Clean round counter, short critical path, easy to verify |
| **3. Partially Unrolled** (2 or 4 rounds/cycle) | Medium (2–4x `p_round`) | 3–6 cycles | High | Moderate FSM + deeper combinational path |

*Trade-off Note:* For an embedded RV32I SoC (`SecureCore-RV32I`), the **iterative 1-round-per-cycle** architecture offers the best area/timing balance and avoids degrading the processor's clock frequency. Final selection will be confirmed on Day 7.

---

## 19. Nonce and Key Security Requirements (`PROPOSED`)
- **Algorithm Requirement:** Never reuse a nonce $(N)$ with the same secret key $(K)$ under Ascon-AEAD128; reuse leaks XOR of plaintexts and enables state/key recovery.
- **SoC Subsystem Responsibilities:**
  - `ascon`: Pure cryptographic engine; refuses `START` if key/nonce invalid.
  - `nonce_manager`: Monotonic 128-bit nonce allocation, never returns aborted nonces, locks on overflow, reset-safe rekeying policy.
  - `key_manager`: Write-only key provisioning, zero readable MMIO key paths, hardware zeroization on fault.
  - `security_monitor` & `fault_detector`: Detect illegal MMIO/FSM states and trigger key zeroization + safe core halt.

---

## 20. Future Verification Strategy (Week 2)

| Test Category | Input Condition | Expected Result | Planned Day |
| :--- | :--- | :--- | :---: |
| **Permutation Unit** | Known 320-bit state + `p[12]` / `p[8]` | Exact match with NIST SP 800-232 `Ascon-p` | Day 7 |
| **NIST KATs (Full Blocks)** | Official NIST SP 800-232 vectors | Exact $(C, T)$ match on Encrypt; $(P, \text{pass})$ on Decrypt | Day 11–12 |
| **Empty AD / Empty PT** | `AD_LEN = 0` and/or `DATA_LEN = 0` | Correct domain separation & tag | Day 12 |
| **Partial Final Blocks** | Lengths `1..15`, `17..31` bytes | Correct `0x01` padding & truncated output | Day 12 |
| **Authentication Failure** | Modified $C$, modified $A$, or bad $T$ | `AUTH_FAIL = 1`, buffered plaintext zeroized | Day 12 |

---

## 21. Important Observations & Unverified Details
- **Observations:** NIST SP 800-232 little-endian ordering aligns naturally with RV32I little-endian `LW`/`SW` memory layout, avoiding byte-swapping overhead in hardware.
- **Unverified Details:** Exact official NIST SP 800-232 KAT hex vectors will be downloaded/generated in Python on Day 11 to cross-check the RTL bit-for-bit.

---

## 22. Day 7 Implementation Preparation
1. Implement `rtl/ascon/ascon_round.sv` ($p_C \rightarrow p_S \rightarrow p_L$) and `rtl/ascon/ascon_perm.sv` (320-bit state register + iterative round controller).
2. Build `tb/ascon/tb_ascon_perm.sv` to verify `Ascon-p[12]` and `Ascon-p[8]` in `iverilog`/`vvp`.

---

## 23. Day 6 Completion Summary
Day 6 completed the full study of **NIST SP 800-232 Ascon-AEAD128**, documenting all standardized parameters, 320-bit state organization, AEAD phases, permutation equations, hardware trade-offs, and verification planning. **Zero RTL files were created or modified on Day 6.**
