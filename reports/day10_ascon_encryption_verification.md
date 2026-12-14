# Day 10 — Ascon-AEAD128 Plaintext Encryption Verification Report

**Date:** 2026-12-14  
**Phase:** Day 10 — Ascon-AEAD128 Plaintext Processing & Encryption Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Command
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_encrypt.vvp tb/ascon/tb_ascon_encrypt.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_encrypt.sv
vvp simulation/tb_ascon_encrypt.vvp
```

---

## 2. Test Cases & Actual Results

| Test Case | Checks | `p[8]` Count | Result |
| :--- | :---: | :---: | :--- |
| Reset behavior (`busy, done, error, pt_ready, ct_valid, state`) | 6 | — | **PASS** |
| Empty plaintext (`0B`) | 5 | 0 | **PASS** |
| Partial plaintext (`1B`, `7B`, `15B`) | 15 | 0 each | **PASS** |
| Exact-multiple (`16B`→1, `32B`→2, `48B`→3 `p[8]` calls) | 15 | 1, 2, 3 | **PASS** |
| Mixed (`17B`→1, `31B`→1, `33B`→2, `47B`→2 `p[8]` calls) | 20 | 1, 1, 2, 2 | **PASS** |
| Input & output backpressure (`23B`, `ct_ready=0` hold) | 5 | 1 | **PASS** |
| Mid-operation reset & invalid `pt_byte_count=0` error | 3 | — | **PASS** |
| **Day 10 Total (`tb_ascon_encrypt`)** | **69** | — | **69 / 69 PASS (0 Failures)** |

### Day 7–10 Ascon Regression Summary
- `tb_ascon_permutation`: **29 / 29 PASS**
- `tb_ascon_init`: **16 / 16 PASS**
- `tb_ascon_ad`: **60 / 60 PASS**
- `tb_ascon_encrypt`: **69 / 69 PASS**
- **Warnings:** `0` compiler warnings under `iverilog -g2012 -Wall`.
- **Unresolved Scope:** End-to-end official NIST KAT vector matching awaits Day 11 (decryption) and Day 12 (finalization/tag generation).
