# Day 23 Automated Regression Report — SecureCore-RV32I

**Execution Date:** 2026-12-27  
**Command:** `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1`  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Machine-Readable Artifacts:** [latest_regression.json](regression/latest_regression.json) | [latest_regression.csv](regression/latest_regression.csv)

---

## 1. Executive Summary

| Metric | Value |
| :--- | :---: |
| **Total Testbenches Executed** | **37** |
| **Testbenches Passed** | **37 / 37 (100%)** |
| **Testbenches Failed / Timed Out / Compile-Failed** | **0** |
| **Parsed Numeric Checks Passed** | **1065 / 1065** (across 33 check-reporting TBs; 4 TBs report status-only `exit 0`) |
| **Lint (`scripts/run_lint.ps1`)** | `iverilog -g2012 -Wall`: **37 / 37** compiled; `verilator` & `yosys`: **NOT RUN** (not installed) |

---

## 2. Category Breakdown

| Category | Testbenches | Passed | Failed | Parsed Numeric Checks |
| :--- | :---: | :---: | :---: | :---: |
| `processor_unit` | 16 | 16 | 0 | 236 / 236 (14 TBs; 2 status-only) |
| `processor_system` | 5 | 5 | 0 | 26 / 26 (3 TBs; 2 status-only) |
| `crypto` | 9 | 9 | 0 | 621 / 621 |
| `security` | 3 | 3 | 0 | 94 / 94 |
| `integration` | 1 | 1 | 0 | 34 / 34 |
| `adversarial` | 3 | 3 | 0 | 69 / 69 |
| **Total** | **37** | **37** | **0** | **1065 / 1065** *(note: `tb_hazard_unit`, `tb_forwarding_unit`, `tb_cpu_forwarding`, `tb_hazard_integration` exit 0 without numeric check counters)* |

---

## 3. Detailed Testbench Results

| Testbench | Category | Status | Checks (Pass/Exec) | Duration (ms) |
| :--- | :--- | :---: | :---: | :---: |
| `tb_alu` | `processor_unit` | PASS | 40 / 40 | 331 |
| `tb_register_file` | `processor_unit` | PASS | 68 / 68 | 266 |
| `tb_instruction_decoder` | `processor_unit` | PASS | 14 / 14 | 287 |
| `tb_immediate_generator` | `processor_unit` | PASS | 11 / 11 | 349 |
| `tb_control_unit` | `processor_unit` | PASS | 13 / 13 | 276 |
| `tb_pipeline_registers` | `processor_unit` | PASS | 4 / 4 | 255 |
| `tb_load_store_unit` | `processor_unit` | PASS | 11 / 11 | 264 |
| `tb_hazard_unit` | `processor_unit` | PASS | `exit 0` (status-only) | 257 |
| `tb_forwarding_unit` | `processor_unit` | PASS | `exit 0` (status-only) | 254 |
| `tb_instruction_memory` | `processor_unit` | PASS | 7 / 7 | 286 |
| `tb_data_memory` | `processor_unit` | PASS | 10 / 10 | 265 |
| `tb_bus_interconnect` | `processor_unit` | PASS | 11 / 11 | 261 |
| `tb_uart_controller` | `processor_unit` | PASS | 8 / 8 | 267 |
| `tb_spi_master` | `processor_unit` | PASS | 7 / 7 | 265 |
| `tb_timer` | `processor_unit` | PASS | 7 / 7 | 270 |
| `tb_interrupt_controller` | `processor_unit` | PASS | 10 / 10 | 269 |
| `tb_cpu_core` | `processor_system` | PASS | 14 / 14 | 432 |
| `tb_cpu_forwarding` | `processor_system` | PASS | `exit 0` (status-only) | 456 |
| `tb_hazard_integration` | `processor_system` | PASS | `exit 0` (status-only) | 447 |
| `tb_soc_bus_integration` | `processor_system` | PASS | 6 / 6 | 333 |
| `tb_rv32i_soc_top` | `processor_system` | PASS | 6 / 6 | 347 |
| `tb_ascon_permutation` | `crypto` | PASS | 29 / 29 | 283 |
| `tb_ascon_init` | `crypto` | PASS | 16 / 16 | 278 |
| `tb_ascon_ad` | `crypto` | PASS | 60 / 60 | 377 |
| `tb_ascon_encrypt` | `crypto` | PASS | 69 / 69 | 334 |
| `tb_ascon_decrypt` | `crypto` | PASS | 73 / 73 | 432 |
| `tb_ascon_finalize` | `crypto` | PASS | 55 / 55 | 386 |
| `tb_ascon_tag_verify` | `crypto` | PASS | 47 / 47 | 266 |
| `tb_ascon_plaintext_guard` | `crypto` | PASS | 31 / 31 | 472 |
| `tb_ascon_aead128_kat` | `crypto` | PASS | 241 / 241 | 1541 |
| `tb_nonce_manager` | `security` | PASS | 30 / 30 | 313 |
| `tb_nonce_manager_security` | `adversarial` | PASS | 29 / 29 | 291 |
| `tb_key_manager` | `security` | PASS | 31 / 31 | 416 |
| `tb_key_access_controller` | `security` | PASS | 33 / 33 | 328 |
| `tb_secure_subsystem_integration` | `integration` | PASS | 34 / 34 | 519 |
| `tb_secure_subsystem_security` | `adversarial` | PASS | 23 / 23 | 930 |
| `tb_secure_subsystem_hardening` | `adversarial` | PASS | 17 / 17 | 522 |
