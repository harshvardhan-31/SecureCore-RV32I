# Day 9 — Ascon-AEAD128 Associated Data Verification Report

**Date:** 2026-12-13  
**Phase:** Day 9 — Ascon-AEAD128 Associated Data Absorption Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Commands
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_ad.vvp tb/ascon/tb_ascon_ad.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_ad.sv
vvp simulation/tb_ascon_ad.vvp
```

---

## 2. Tests Executed & Results

| Test Group | Case | Checks | Result |
| :--- | :--- | :---: | :--- |
| Group A | Reset (`busy=0, done=0, ad_ready=0, state=0`) | 4 | **PASS** |
| Group B | Empty AD (`0B`, `p[8]` count = 0, domain sep only) | 4 | **PASS** |
| Group C | Partial blocks (`1B`, `2B`, `7B`, `15B`; `p[8]` count = 1 each) | 16 | **PASS** |
| Group D/E | Exact-multiple blocks (`16B`→2, `32B`→3, `48B`→4 `p[8]` calls) | 12 | **PASS** |
| Group F | Mixed lengths (`17B`→2, `23B`→2, `33B`→3, `47B`→3 `p[8]` calls) | 16 | **PASS** |
| Group G/H | Handshake stalls (`ad_valid=0`, `ad_valid=1` while `ad_ready=0`) & input mutation (`23B`→2) | 4 | **PASS** |
| Group I | Back-to-back operation with distinct `initial_state` (`15B`→1) | 4 | **PASS** |
| **Total** | **All Groups A–J (including `p[8]` invocation counts & `33B` edge case)** | **60** | **60 / 60 PASS (0 Failures)** |

---

## 3. Warnings, Known Issues & Reference Details
- **Compiler Warnings:** `0` warnings under `iverilog -g2012 -Wall`.
- **Reference Model:** Independent NIST SP 800-232 `Ascon-p[8]` + AD reference (`ref_perm8`, `ref_ad_bytes`) inside `tb_ascon_ad.sv`.
- **Known Scope:** Covers AD absorption only; end-to-end AEAD KATs will run on Days 11–12.
