# Day 12 — Ascon-AEAD128 Finalization Verification Report

**Date:** 2026-12-16  
**Phase:** Day 12 — Ascon-AEAD128 Finalization & Tag Generation Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Command
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_finalize.vvp tb/ascon/tb_ascon_finalize.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_finalize.sv
vvp simulation/tb_ascon_finalize.vvp
```

---

## 2. Test Cases & Actual Results

| Test Case | Checks | Expected Result | Actual Result | Status |
| :--- | :---: | :--- | :--- | :--- |
| Reset behavior (`busy, done, tag_out, final_state`) | 4 | All zero | All zero | **PASS** |
| KAT1: Empty AD (`0B`), Empty PT (`0B`) + input mutation | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT2: Non-empty AD (`7B`), Empty PT (`0B`) | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT3: Empty AD (`0B`), Non-empty PT (`13B`) | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT4: Partial final PT (`5B`) | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT5: Exact `16B` PT | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT6: Multi-block PT (`33B`) | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| KAT7: AD (`21B`) + Multi-block PT (`32B`) | 7 | Match `ref_aead_encrypt` & `Dec==Enc` | Exact match | **PASS** |
| Mid-operation reset (`rst_ni = 0`) | 2 | `busy=0, tag_out=0` | `busy=0, tag_out=0` | **PASS** |
| **Day 12 Total (`tb_ascon_finalize`)** | **55** | **55 / 55 Pass** | **55 / 55 PASS (0 Failures)** | **PASS** |

### Day 7–12 Ascon Regression Summary
- `tb_ascon_permutation`: **29 / 29 PASS**
- `tb_ascon_init`: **16 / 16 PASS**
- `tb_ascon_ad`: **60 / 60 PASS**
- `tb_ascon_encrypt`: **69 / 69 PASS**
- `tb_ascon_decrypt`: **73 / 73 PASS**
- `tb_ascon_finalize`: **55 / 55 PASS**
- **Total:** **302 / 302 Checks Passed, 0 Failures, 0 Warnings** under `iverilog -g2012 -Wall`.
