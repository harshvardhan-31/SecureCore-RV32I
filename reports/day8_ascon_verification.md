# Day 8 — Ascon-AEAD128 Initialization Verification Report

**Date:** 2026-12-12  
**Phase:** Day 8 — Ascon-AEAD128 Initialization RTL Verification  
**Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Compilation & Simulation Commands
```powershell
iverilog -g2012 -Wall -o simulation/tb_ascon_init.vvp tb/ascon/tb_ascon_init.sv rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_init.sv
vvp simulation/tb_ascon_init.vvp
```

---

## 2. Tests Executed & Results

| Test Group | Checks | Expected Result | Actual Result | Status |
| :--- | :---: | :--- | :--- | :---: |
| Group A — Reset behavior | 3 | `busy=0, done=0, state=0` | `busy=0, done=0, state=0` | **PASS** |
| Group B — Input capture (mutated `key`/`nonce`) | Verified via E | Uses captured `k1, n1` | Matches `ref_ascon_init(k1, n1)` | **PASS** |
| Group C — Initial 320-bit state `{IV, K0, K1, N0, N1}` | 1 | Exact 320-bit layout | Exact match | **PASS** |
| Group D — `Ascon-p[12]` handshake & output | 2 | `perm_start=1`, 12-round state matches `ref_perm12` | Exact match | **PASS** |
| Group E — Post-perm key injection (`S3^=K0, S4^=K1`) | 1 | Matches `ref_ascon_init(k1, n1)` | Exact match | **PASS** |
| Group F — `busy`, `done` 1-cycle pulse, back-to-back (`K=0,N=0`), mid-op reset | 9 | Proper handshake, zeroized on reset | All 9 checks passed | **PASS** |
| **Total** | **16** | **16 / 16 Pass** | **16 Tests, 0 Failures** | **PASS** |

---

## 3. Warnings, Known Issues & Reference Details
- **Compiler Warnings:** `0` warnings under `iverilog -g2012 -Wall`.
- **Reference Model:** Independent NIST SP 800-232 functions (`ref_round`, `ref_perm12`, `ref_init_state`, `ref_ascon_init`) inside `tb_ascon_init.sv`.
- **Known Scope:** Covers initialization only; full AEAD128 KAT verification will be performed on Days 11–12.
