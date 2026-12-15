# Day 11 — Ascon-AEAD128 Ciphertext Decryption Verification Report

**Date:** 2026-12-15  
**Phase:** Day 11 — Ascon-AEAD128 Ciphertext Absorption & Decryption Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Command
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_decrypt.vvp tb/ascon/tb_ascon_decrypt.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_decrypt.sv
vvp simulation/tb_ascon_decrypt.vvp
```

---

## 2. Test Cases & Actual Results

| Test Case | Checks | `p[8]` Count | Result |
| :--- | :---: | :---: | :--- |
| Reset behavior (`busy, done, error, auth_pt_valid, prov_pt_valid, state`) | 6 | — | **PASS** |
| Empty ciphertext (`0B`) + `Enc==Dec` state check | 4 | 0 | **PASS** |
| Partial ciphertext (`1B`, `7B`, `15B`) + PT recovery | 15 | 0 each | **PASS** |
| Exact-multiple (`16B`→1, `32B`→2, `48B`→3 `p[8]` calls) | 15 | 1, 2, 3 | **PASS** |
| Mixed (`17B`→1, `31B`→1, `33B`→2, `47B`→2 `p[8]` calls) | 20 | 1, 1, 2, 2 | **PASS** |
| Input & output backpressure (`23B`, `prov_pt_ready=0` hold) | 5 | 1 | **PASS** |
| Quarantine discard (`19B`, `quarantine_discard_i=1` wipes FIFO) | 5 | 1 | **PASS** |
| Mid-operation reset & invalid `ct_byte_count=0` error | 3 | — | **PASS** |
| **Day 11 Total (`tb_ascon_decrypt`)** | **73** | — | **73 / 73 PASS (0 Failures)** |

### Day 7–11 Ascon Regression Summary
- `tb_ascon_permutation`: **29 / 29 PASS**
- `tb_ascon_init`: **16 / 16 PASS**
- `tb_ascon_ad`: **60 / 60 PASS**
- `tb_ascon_encrypt`: **69 / 69 PASS**
- `tb_ascon_decrypt`: **73 / 73 PASS**
- **Warnings:** `0` compiler warnings under `iverilog -g2012 -Wall`.
- **Unresolved Scope:** Tag generation/comparison and official NIST KAT regression are scheduled for Days 12–14.
