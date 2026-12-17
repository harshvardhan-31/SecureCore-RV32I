# Day 13 — Ascon-AEAD128 Authentication Verification Report

**Date:** 2026-12-17  
**Phase:** Day 13 — Tag Comparison & Authenticated Plaintext Release Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Commands
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_tag_verify.vvp tb/ascon/tb_ascon_tag_verify.sv rtl/ascon/ascon_tag_verify.sv
vvp simulation/tb_ascon_tag_verify.vvp

iverilog -g2012 -Wall -o simulation/tb_ascon_plaintext_guard.vvp tb/ascon/tb_ascon_plaintext_guard.sv rtl/ascon/*.sv
vvp simulation/tb_ascon_plaintext_guard.vvp
```

---

## 2. Day 13 Test Results

| Test category | Tests executed | Passed | Failed | Status |
|---|---:|---:|---:|---|
| Reset (`tb_ascon_tag_verify` + `tb_ascon_plaintext_guard`) | 8 | 8 | 0 | **PASS** |
| Successful tag verification | 15 | 15 | 0 | **PASS** |
| Failed tag verification | 20 | 20 | 0 | **PASS** |
| Constant-time comparison (fixed 2-cycle latency) | 5 | 5 | 0 | **PASS** |
| Plaintext quarantine (gating, backpressure, overflow, discard) | 9 | 9 | 0 | **PASS** |
| End-to-end authentication (Positive + Tampered CT/AD/Tag) | 21 | 21 | 0 | **PASS** |
| **Day 13 Total** | **78** | **78** | **0** | **PASS** |

---

## 3. Day 7–13 Ascon Regression Summary
- `tb_ascon_permutation`: **29 / 29 PASS**
- `tb_ascon_init`: **16 / 16 PASS**
- `tb_ascon_ad`: **60 / 60 PASS**
- `tb_ascon_encrypt`: **69 / 69 PASS**
- `tb_ascon_decrypt`: **73 / 73 PASS**
- `tb_ascon_finalize`: **55 / 55 PASS**
- `tb_ascon_tag_verify`: **47 / 47 PASS**
- `tb_ascon_plaintext_guard`: **31 / 31 PASS**
- **Grand Total:** **380 / 380 Checks Passed, 0 Failures, 0 Warnings** under `iverilog -g2012 -Wall`.
- **Known Limitations:** `DEPTH = 8` beats (128B) internal quarantine; `sec_auth_fail_event_o` is not yet wired to the RV32I SoC interrupt controller; full official NIST KAT vector regression is scheduled for Day 14.
