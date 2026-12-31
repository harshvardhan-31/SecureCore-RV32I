# Day 27 Reliability & Full Regression Report — SecureCore-RV32I

**Execution Date:** 2026-12-31  
**Command:** `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Artifacts:** [latest_regression.json](regression/latest_regression.json) | [latest_regression.csv](regression/latest_regression.csv)

---

## 1. Regression Summary (`a13f9e8`)

| Category | Testbenches | Passed | Failed | Parsed Checks |
| :--- | :---: | :---: | :---: | :--- |
| `processor_unit` | 16 | 16 | 0 | 236 / 236 (14 TBs; 2 status-only `exit 0`) |
| `processor_system` | 5 | 5 | 0 | 26 / 26 (3 TBs; 2 status-only `exit 0`) |
| `crypto` (Ascon-AEAD128) | 9 | 9 | 0 | 621 / 621 (`tb_ascon_aead128_kat`: 241/241) |
| `security` | 3 | 3 | 0 | 94 / 94 |
| `adversarial` (incl. Day 27) | 4 | 4 | 0 | 82 / 82 (`tb_day27_fault_injection`: 13/13) |
| `integration` (incl. Day 24–26) | 4 | 4 | 0 | 78 / 78 |
| **Total** | **41** | **41** | **0** | **1122 / 1122 parsed checks passed + 4 status-only TBs (`exit 0`)** |

---

## 2. Unavailable Toolchain Checks (`NOT RUN`)
- `verilator --lint-only`: **NOT RUN** (`verilator` not installed on `PATH`).
- `yosys` synthesis: **NOT RUN** (`yosys` not installed on `PATH`).
