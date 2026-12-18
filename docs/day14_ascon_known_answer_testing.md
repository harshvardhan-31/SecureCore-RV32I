# Day 14 — Ascon-AEAD128 Known-Answer Testing and End-to-End Verification

**Project:** SecureCore-RV32I  
**Standard:** NIST SP 800-232 (August 2025) — *Ascon-Based Lightweight Cryptography Standards for Constrained Devices* (`Ascon-AEAD128`)  
**Primary Testbench:** `tb/ascon/tb_ascon_aead128_kat.sv`  
**Vector Package:** `tb/ascon/ascon_kat_vectors.svh`

---

## 1. Day 14 Objective
Verify that the complete Day 7–13 Ascon-AEAD128 RTL pipeline (`ascon_init` -> `ascon_ad` -> `ascon_encrypt` / `ascon_decrypt` -> `ascon_finalize` -> `ascon_auth_controller`) produces exact cryptographic outputs matching independent **NIST SP 800-232** Known-Answer Test (KAT) vectors and enforces pre-authentication plaintext quarantine under tampering, boundary, backpressure, and mid-operation reset conditions.

## 2. NIST SP 800-232 Reference & Byte/Bit Ordering
- **Algorithm:** `Ascon-AEAD128` (`128`-bit key, `128`-bit nonce, `128`-bit tag, `320`-bit state `{S0..S4}`, `128`-bit rate, `p[12]` init/final, `p[8]` data).
- **IV:** `64'h0000_1000_808C_0001`.
- **Byte/Word Ordering:** Little-endian byte-to-64-bit-word mapping per NIST SP 800-232; byte `B[i]` maps to bits `[i*8 +: 8]` of the 128-bit `{word1, word0}` block.

## 3. Test-Vector Sources and Provenance
1. **Authoritative Official Vectors (`15` curated vectors):**
   - **Source:** Ascon Reference C Implementation (`https://github.com/ascon/ascon-c`)
   - **File:** `crypto_aead/asconaead128/LWC_AEAD_KAT_128_128.txt` (NIST SP 800-232 `Ascon-AEAD128`)
   - **Counts Covered:** `Count = 1, 2, 16, 17, 18, 33, 34, 232, 496, 529, 545, 562, 1024, 1057, 1089` (spanning `0B..32B` AD and `0B..32B` PT).
   - **Independence:** Expected ciphertexts and tags are stored verbatim in `tb/ascon/ascon_kat_vectors.svh` and were never generated from the DUT.
2. **Independent NIST SP 800-232 SV Reference Vectors (`4` vectors):**
   - Used for payloads exceeding `32B` (`33B`, `65B`, `80B`, `48B` AD) and distinct keys/nonces (`REF-KAT #1..#4`), clearly distinguished from the official `ascon-c` KAT file.

## 4. Testbench Architecture (`tb/ascon/tb_ascon_aead128_kat.sv`)
- Instantiates the full RTL chain: `ascon_init`, `ascon_ad`, `ascon_encrypt`, `ascon_decrypt #(.STAGING_DEPTH(8))`, `ascon_finalize`, and `ascon_auth_controller #(.DEPTH(8))`.
- Provides reusable BFM tasks: `run_init`, `run_ad`, `run_encrypt`, `run_finalize`, `run_decrypt_auth`, `run_kat_vector`, `run_ref_kat`, and `run_tamper_case`.

## 5. Coverage Summary
- **Empty Inputs:** `(0B AD, 0B PT)`, `(AD>0, 0B PT)`, `(0B AD, PT>0)`.
- **Partial & Exact Blocks:** `1B`, `7B`, `15B`, `16B`, `17B`, `31B`, `32B`, `33B`, `65B`, `80B` (`>64B`).
- **Authentication & Tampering (`12` cases):** Valid tag, completely wrong tag, bit 0 flip, bit 127 flip, bit 64 flip, multi-bit flip, half-tag flip, full-tag invert, tampered CT, tampered AD, wrong key, wrong nonce, plus back-to-back clean recovery.
- **Boundary, Handshake & Reset:** `start_i` while busy, input/output backpressure, quarantine buffer-full (`overflow_o` at `144B > 128B`), and mid-operation `rst_ni` across Init, AD, Encrypt, Decrypt/Quarantine, and Finalize.

## 6. Comparator & Side-Channel Scope
`ascon_tag_verify.sv` compares all 128 bits (`exp_tag_q ^ rcv_tag_q`) with fixed 2-cycle latency and no data-dependent early exit. This verifies logical fixed-latency behavior in simulation; physical power/EM side-channel resistance and formal cryptographic certification are **not** claimed.

## 7. Simulator & Results
- **Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`
- **Day 14 KAT & E2E Result:** **241 / 241 checks PASS**, **0** failures, **0** compiler warnings.
- **Full Day 7–14 Regression:** **9 / 9 testbenches**, **621 / 621 checks PASS**, **0** failures.

## 8. Known Limitations & Unresolved Issues
- Quarantine FIFO (`DEPTH = 8`) caps single-transaction buffered decryption at `128 B` (`overflow_o` asserts beyond `128 B`).
- `verilator`, `yosys`, `make`, and `riscv64-unknown-elf-gcc` are not installed on `PATH`, so lint and synthesis remain unexecuted.
- SoC MMIO wrapper (`ascon_core`) and `nonce_manager` / `key_manager` integration begin in Week 3 (Day 15 onward).
