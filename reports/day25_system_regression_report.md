# Day 25 System Regression Report — SecureCore-RV32I

**Execution Date:** 2026-12-29  
**Command:** `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Artifacts:** [latest_regression.json](regression/latest_regression.json) | [latest_regression.csv](regression/latest_regression.csv)

---

## 1. Regression Summary

| Suite / Category | Testbenches | Passed | Failed | Notes |
| :--- | :---: | :---: | :---: | :--- |
| `processor_unit` | 16 | 16 | 0 | 236/236 parsed checks (14 TBs; 2 status-only `exit 0`) |
| `processor_system` | 5 | 5 | 0 | 26/26 parsed checks (3 TBs; 2 status-only `exit 0`) |
| `crypto` (Ascon-AEAD128) | 9 | 9 | 0 | 621/621 checks (`tb_ascon_aead128_kat`: 241/241) |
| `security` | 3 | 3 | 0 | 94/94 checks (`tb_nonce_manager`, `tb_key_manager`, `tb_key_access_controller`) |
| `adversarial` | 3 | 3 | 0 | 69/69 checks (`tb_nonce_manager_security`, `tb_secure_subsystem_security`, `tb_secure_subsystem_hardening`) |
| `integration` | 3 | 3 | 0 | 72/72 checks (`tb_secure_subsystem_integration`: 34/34, `tb_rv32i_security_interface`: 17/17, `tb_day25_end_to_end_security`: 21/21) |
| **Total** | **39** | **39** | **0** | **1103 / 1103 parsed numeric checks passed + 4 status-only TBs (`exit 0`)** |

---

## 2. Unavailable Toolchain Checks (`NOT RUN`)
- `verilator --lint-only`: **NOT RUN** (`verilator` not installed on `PATH`).
- `yosys` synthesis: **NOT RUN** (`yosys` not installed on `PATH`).
- `riscv64-unknown-elf-gcc` ELF build: **NOT RUN** (toolchain not installed on `PATH`).
