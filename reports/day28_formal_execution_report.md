# Day 28 — Formal & Regression Execution Report

**Execution Date:** 2027-01-01  
**Artifacts:** [latest_regression.json](regression/latest_regression.json) | [latest_regression.csv](regression/latest_regression.csv)

---

## 1. Tool Availability & Commands Executed
1. **Formal Runner (`powershell -ExecutionPolicy Bypass -File formal/scripts/run_formal.ps1`):**
   - `sby`: **NOT INSTALLED**
   - `yosys`: **NOT INSTALLED**
   - `boolector`: **NOT INSTALLED**
   - `z3`: **NOT INSTALLED**
   - Fallback simulation cross-validation (`tb_day28_formal_sim_crossval`): **5 / 5 checks PASSED** (`exit 0`).
2. **Full Regression (`powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`):**
   - Simulator: `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`
   - Result: **42 / 42 testbenches PASSED (`0` failed)**, **1127 / 1127 parsed numeric checks passed** + 4 status-only processor TBs (`exit 0`).

---

## 2. Reproduction Instructions
Once SymbiYosys (`sby`), `yosys`, and `boolector` are installed on `PATH`, run:
```powershell
sby -f formal/config/rv32i_bus.sby
sby -f formal/config/security_interface.sby
```
Without `sby`, run assertion simulation cross-validation via:
```powershell
powershell -ExecutionPolicy Bypass -File formal/scripts/run_formal.ps1
```
