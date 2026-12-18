# Day 14 Verification Report — Ascon-AEAD128 Known-Answer Testing

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**OS Environment:** Windows (PowerShell 5.1)  
**Authoritative Standard:** NIST SP 800-232 (August 2025)

---

## 1. Vector Source & Identification
- **Official Source:** `ascon/ascon-c` (`https://github.com/ascon/ascon-c`), `crypto_aead/asconaead128/LWC_AEAD_KAT_128_128.txt`
- **Official Counts Verified (`15`):** `1, 2, 16, 17, 18, 33, 34, 232, 496, 529, 545, 562, 1024, 1057, 1089`
- **Independent Reference Vectors (`4`):** `REF-KAT #1` (`AD=17B, PT=33B`), `REF-KAT #2` (`AD=33B, PT=80B`), `REF-KAT #3` (`AD=0B, PT=65B` with backpressure), `REF-KAT #4` (`AD=48B, PT=0B`)

## 2. Exact Compilation & Simulation Commands
```powershell
iverilog -g2012 -Wall -Itb/ascon -o tb_ascon_aead128_kat.vvp rtl/ascon/*.sv tb/ascon/tb_ascon_aead128_kat.sv
vvp tb_ascon_aead128_kat.vvp
```

## 3. Day 14 KAT & E2E Results (`tb_ascon_aead128_kat.sv`)
- **Total Checks:** `241`
- **Passed:** `241`
- **Failed:** `0`
- **Compiler Warnings:** `0`
- **Verified Categories:**
  - All `15` official `ascon-c` KATs: Encrypt length, full ciphertext bytes, 128-bit tag, Decrypt zero pre-auth leak, `auth_success_o==1`, `auth_failure_o==0`, and full recovered plaintext bytes (`PASS`).
  - All `4` `REF-KAT` vectors (`33B`, `65B`, `80B`, `48B` AD) with distinct keys/nonces and backpressure (`PASS`).
  - All `12` authentication/tampering scenarios (wrong tag, bit 0, bit 127, bit 64, multi-bit, half-tag, full-tag invert, CT bit 0, AD bit 0, wrong key, wrong nonce) + clean post-failure recovery (`PASS`).
  - Handshake (`start_i` while busy), quarantine overflow (`144B > 128B`), and mid-op resets across Init, AD, Encrypt, Decrypt, and Finalize (`PASS`).

## 4. Full Day 7–14 Ascon Regression Table

| Day | Testbench | Compile (`-g2012 -Wall`) | Warnings | Passed | Failed |
|---|---|---|---:|---:|---:|
| Day 7 | `tb/ascon/tb_ascon_permutation.sv` | PASS | 0 | 29 | 0 |
| Day 8 | `tb/ascon/tb_ascon_init.sv` | PASS | 0 | 16 | 0 |
| Day 9 | `tb/ascon/tb_ascon_ad.sv` | PASS | 0 | 60 | 0 |
| Day 10 | `tb/ascon/tb_ascon_encrypt.sv` | PASS | 0 | 69 | 0 |
| Day 11 | `tb/ascon/tb_ascon_decrypt.sv` | PASS | 0 | 73 | 0 |
| Day 12 | `tb/ascon/tb_ascon_finalize.sv` | PASS | 0 | 55 | 0 |
| Day 13 | `tb/ascon/tb_ascon_tag_verify.sv` | PASS | 0 | 47 | 0 |
| Day 13 | `tb/ascon/tb_ascon_plaintext_guard.sv` | PASS | 0 | 31 | 0 |
| Day 14 | `tb/ascon/tb_ascon_aead128_kat.sv` | PASS | 0 | 241 | 0 |
| **Total** | **9 / 9 Testbenches** | **PASS** | **0** | **621** | **0** |

## 5. Defects & Corrections
- No cryptographic or security defects were found in `rtl/ascon/*.sv`.
- During Day 14 testbench bring-up, two testbench-only issues were resolved:
  1. Icarus Verilog 12.0 does not support unpacked arrays inside `typedef struct` or subroutine ports; refactored `ascon_kat_vectors.svh` and `tb_ascon_aead128_kat.sv` to packed `logic [1023:0]` byte vectors.
  2. Mid-operation synchronous reset checks initially sampled `busy_o` at `@(posedge clk)` before NBA settlement; updated sampling to `@(posedge clk); #1;`.

## 6. Known Limitations
- Quarantine buffer depth (`DEPTH=8`) limits single-pass authenticated decryption to `128 B`.
- `verilator` linting and `yosys` synthesis remain not run (`NOT FOUND` on `PATH`).
