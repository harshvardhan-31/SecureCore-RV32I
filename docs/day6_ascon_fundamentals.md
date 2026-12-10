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
