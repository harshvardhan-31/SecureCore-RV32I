# Day 26 Performance & Full Regression Report — SecureCore-RV32I

**Execution Date:** 2026-12-30  
**Command:** `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Artifacts:** [latest_regression.json](regression/latest_regression.json) | [latest_regression.csv](regression/latest_regression.csv)

---

## 1. Post-Optimization Regression Summary

| Category | Testbenches | Passed | Failed | Parsed Checks |
| :--- | :---: | :---: | :---: | :--- |
| `processor_unit` | 16 | 16 | 0 | 236 / 236 (14 TBs; 2 status-only `exit 0`) |
| `processor_system` | 5 | 5 | 0 | 26 / 26 (3 TBs; 2 status-only `exit 0`) |
| `crypto` (Ascon-AEAD128) | 9 | 9 | 0 | 621 / 621 (`tb_ascon_aead128_kat`: 241/241) |
| `security` | 3 | 3 | 0 | 94 / 94 |
| `adversarial` | 3 | 3 | 0 | 69 / 69 |
| `integration` (incl. Day 24–26) | 4 | 4 | 0 | 78 / 78 (`tb_day26_system_performance`: 6/6) |
| **Total** | **40** | **40** | **0** | **1109 / 1109 parsed checks passed + 4 status-only TBs (`exit 0`)** |

---

## 2. Unavailable Checks (`NOT RUN`)
- `verilator --lint-only`: **NOT RUN** (`verilator` not installed on `PATH`).
- `yosys` synthesis / timing: **NOT RUN** (`yosys` not installed on `PATH`).
