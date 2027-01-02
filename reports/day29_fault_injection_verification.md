# Day 29 — Fault Injection Verification Report

**Project:** SecureCore-RV32I  
**Date:** 2027-01-02  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Waveform Evidence:** `sim_out/day29_fault_injection.vcd` (`1,189,038` bytes generated during `tb_fault_injection_top` execution)

---

## 1. Scoreboard Summary (`tb_fault_injection_top`, `10 / 10` Harness Checks Executed)

| Fault Category | Total | Pass | Fail | Undetected | Inconclusive | Not Supported |
| :--- | :---: | :---: | :---: | :---: | :---: | :---: |
| **Nonce manager** | 2 | 1 | 0 | 1 | 0 | 0 |
| **Key manager** | 1 | 0 | 1 | 0 | 0 | 0 |
| **Authorization** | 1 | 1 | 0 | 0 | 0 | 0 |
| **Crypto control** | 2 | 1 | 0 | 1 | 0 | 0 |
| **Security monitor** | 1 | 0 | 0 | 0 | 0 | 1 |
| **Recovery controller** | 1 | 0 | 0 | 0 | 0 | 1 |
| **Processor/bus** | 2 | 2 | 0 | 0 | 0 | 0 |

*(Note: `FI-003` (`Key manager`) was `det=1, cont=1, rec=0` because `key_valid_q[0]` was forced to `0` across provisioning before slot activation; `FI-002` and `FI-006` are honestly classified as `UNDETECTED`; `FI-009` and `FI-010` are `NOT_SUPPORTED`.)*

---

## 2. Full Regression Status (`scripts/run_regression.ps1`)
- **43 / 43 testbenches PASSED (`0` failed)**, **1137 / 1137 parsed numeric checks passed** + 4 status-only processor TBs (`exit 0`).
- Zero `key_leak_violations` and zero `unauth_pt_violations` observed across the entire campaign.
