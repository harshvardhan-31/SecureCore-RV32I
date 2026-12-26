# Project Verification Audit — SecureCore-RV32I (Day 1–Day 22)

**Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I  
**Audited Revision:** `main` @ `3ad1a86`  
**Simulator Used:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`

---

## 1. Executed Regression Summary (Observed in This Audit)
All **37** SystemVerilog testbenches across the repository (`21` baseline RV32I SoC + `9` Ascon + `7` Security/Integration) were freshly compiled (`iverilog -g2012 -Wall`) and executed (`vvp`) during this audit:

| Suite | Testbenches | Compile Exit | Sim Exit | Warnings | Observed Checks | Status |
|---|---:|---:|---:|---:|---:|---|
| **Baseline RV32I Unit (`tb/processor/unit/`)** | 16 | 0 | 0 | 28 (`sorry:` constant-selects in 4 modules) | 253 / 253* | **PASS** |
| **Baseline RV32I System (`tb/processor/system/`)** | 5 | 0 | 0 | 134 (`sorry:` constant-selects) | 36 / 36* | **PASS** |
| **Ascon-AEAD128 (`tb/ascon/`)** | 9 | 0 | 0 | **0** | **621 / 621** | **PASS** |
| **Security & Integration (`tb/security/`)** | 7 | 0 | 0 | **0** | **197 / 197** | **PASS** |
| **Total** | **37 / 37** | **0** | **0** | **162 (baseline only)** | **1,107 / 1,107*** | **PASS** |

*\*Note: All `21` baseline testbenches exited with `vvp` code `0` (`$finish`); per-test counts (`289`) match `docs/day5_baseline_regression_report.md`.*

---

## 2. Detailed Ascon & Security Testbench Inventory (Observed)

| Testbench | Target | Warnings | Checks | Result |
|---|---|---:|---:|---|
| `tb/ascon/tb_ascon_permutation.sv` | `ascon_state`, `ascon_round`, `ascon_permutation` | 0 | 29 / 29 | **PASS** |
| `tb/ascon/tb_ascon_init.sv` | `ascon_init` | 0 | 16 / 16 | **PASS** |
| `tb/ascon/tb_ascon_ad.sv` | `ascon_ad` | 0 | 60 / 60 | **PASS** |
| `tb/ascon/tb_ascon_encrypt.sv` | `ascon_encrypt` | 0 | 69 / 69 | **PASS** |
| `tb/ascon/tb_ascon_decrypt.sv` | `ascon_decrypt` | 0 | 73 / 73 | **PASS** |
| `tb/ascon/tb_ascon_finalize.sv` | `ascon_finalize` | 0 | 55 / 55 | **PASS** |
| `tb/ascon/tb_ascon_tag_verify.sv` | `ascon_tag_verify` | 0 | 47 / 47 | **PASS** |
| `tb/ascon/tb_ascon_plaintext_guard.sv` | `ascon_plaintext_guard`, `ascon_auth_controller` | 0 | 31 / 31 | **PASS** |
| `tb/ascon/tb_ascon_aead128_kat.sv` | Full Ascon-AEAD128 (`15` official `ascon-c` KATs + `4` ref + `12` tamper + reset) | 0 | 241 / 241 | **PASS** |
| `tb/security/tb_nonce_manager.sv` | `nonce_manager` + `ascon_init` | 0 | 30 / 30 | **PASS** |
| `tb/security/tb_nonce_manager_security.sv` | `nonce_manager` overflow, duplicate, integrity faults | 0 | 29 / 29 | **PASS** |
| `tb/security/tb_key_manager.sv` | `key_manager` + `nonce_manager` + `ascon_init` | 0 | 31 / 31 | **PASS** |
| `tb/security/tb_key_access_controller.sv` | `key_access_controller` + `key_manager` + `nonce_manager` | 0 | 33 / 33 | **PASS** |
| `tb/security/tb_secure_subsystem_integration.sv` | `secure_subsystem_top` E2E | 0 | 34 / 34 | **PASS** |
| `tb/security/tb_secure_subsystem_security.sv` | `secure_subsystem_top` adversarial | 0 | 23 / 23 | **PASS** |
| `tb/security/tb_secure_subsystem_hardening.sv` | `secure_subsystem_top` + `key_manager` hardening | 0 | 17 / 17 | **PASS** |

---

## 3. Toolchain & Verification Gaps
- **`verilator`:** `NOT FOUND` — static lint not executed.
- **`yosys`:** `NOT FOUND` — synthesis, LUT/FF count, and static timing not executed.
- **`riscv64-unknown-elf-gcc` & `make`:** `NOT FOUND` — `software/phase5/` bare-metal ELF tests not executed.
- **Formal SVA & Functional Coverage (`covergroup`):** Not supported by Icarus Verilog 12.0 (`NOT RUN`); simulation-time `always @(posedge clk)` monitors are used instead.
