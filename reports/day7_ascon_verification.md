# Day 7 — Ascon State & Permutation Verification Report

**Date:** 2026-12-11  
**Phase:** Day 7 — Ascon 320-bit State and Permutation RTL Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Commands
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_permutation.vvp tb/ascon/tb_ascon_permutation.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv
vvp simulation/tb_ascon_permutation.vvp
```

---

## 2. Tests Executed & Results

| Test Category | Checks | Expected Result | Actual Result | Status |
| :--- | :---: | :--- | :--- | :---: |
| Reset behavior (`ascon_permutation`, `ascon_state`) | 4 | `busy=0, done=0, state=0` | `busy=0, done=0, state=0` | **PASS** |
| State load, update, and synchronous `clear_i` | 3 | Exact 320-bit store/update/clear | Exact match | **PASS** |
| Single-round `ascon_round` (`r=0..11`) | 12 | Match independent NIST SP 800-232 `ref_round` | All 12 rounds matched | **PASS** |
| Full `Ascon-p[12]` (`IV \|\| 0 \|\| 0`) + handshake | 5 | `busy` high, 1-cycle `done`, exact 320b output | Exact match | **PASS** |
| Full `Ascon-p[8]` + `start`-while-`busy` ignored | 2 | Uncorrupted output, `start` ignored when busy | Exact match | **PASS** |
| Mid-operation reset (`rst_ni = 0`) | 3 | Immediate abort (`busy=0, done=0, state=0`) | Exact match | **PASS** |
| **Total** | **29** | **29 / 29 Pass** | **29 Tests, 0 Failures** | **PASS** |

---

## 3. Warnings & Known Issues
- **Compiler Warnings:** `0` warnings under `iverilog -g2012 -Wall`.
- **Known Issues / Scope:** Covers `ascon_state`, `ascon_round`, and `ascon_permutation` against an independent NIST SP 800-232 reference model. Full AEAD128 encryption/decryption and official NIST KAT JSON/vector regression are scheduled for Days 8–12.
