# Verification Framework — SecureCore-RV32I

## 1. Purpose
This document defines the standardized, reproducible verification workflow for **SecureCore-RV32I** across processor, cryptographic, security, integration, and adversarial test suites.

---

## 2. Single Source of Truth (`scripts/test_manifest.json`)
All active testbenches are registered in [scripts/test_manifest.json](../scripts/test_manifest.json) with:
- `name`: Testbench identifier
- `category`: `processor_unit`, `processor_system`, `crypto`, `security`, `integration`, or `adversarial`
- `suite`: `unit`, `system`, `crypto`, or `security`
- `tb`: Testbench SystemVerilog path
- `include_dirs`: Compiler `-I` include directories (e.g., `tb/ascon` for `tb_ascon_aead128_kat`)
- `sources`: Exact RTL and behavioral model source paths
- `timeout_sec`: Per-testbench simulation timeout guard against hangs

---

## 3. Verification Scripts (`scripts/`)

| Script | Purpose | Command |
| :--- | :--- | :--- |
| `scripts/run_compile.ps1` | Compile all or filtered testbenches with `iverilog -g2012 -Wall` into `sim_out/vvp/` | `powershell -ExecutionPolicy Bypass -File scripts/run_compile.ps1` |
| `scripts/run_lint.ps1` | Check `verilator`/`yosys` availability (reporting `[NOT RUN]` if absent) and run full `iverilog -g2012 -Wall` compile check | `powershell -ExecutionPolicy Bypass -File scripts/run_lint.ps1` |
| `scripts/run_unit_tests.ps1` | Execute `processor_unit` (`16`) and `crypto` (`9`) testbenches | `powershell -ExecutionPolicy Bypass -File scripts/run_unit_tests.ps1` |
| `scripts/run_security_tests.ps1` | Execute `security` (`3`), `integration` (`1`), and `adversarial` (`3`) testbenches | `powershell -ExecutionPolicy Bypass -File scripts/run_security_tests.ps1` |
| `scripts/run_regression.ps1` | Execute all `37` testbenches, enforce timeouts, parse pass/fail counts, and export JSON/CSV reports | `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1` |

---

## 4. Failure Classification & Exit Codes
`scripts/run_regression.ps1` classifies each testbench into one of five states and returns exit code `1` on any non-`PASS` result:
1. `PASS`: `iverilog` exit `0`, `vvp` exit `0`, no `[FAIL]`/`TEST FAILED`/`FATAL` markers, and `checks_failed == 0`.
2. `COMPILE_FAIL`: `iverilog` exited nonzero.
3. `TIMEOUT`: `vvp` exceeded `timeout_sec` and was terminated.
4. `SIM_FAIL`: `vvp` exited nonzero.
5. `ASSERT_FAIL`: `vvp` exited `0` but output contained failure markers or `checks_failed > 0`.

---

## 5. Regression Artifacts & CI
- **Local Machine-Readable Summaries:** `reports/regression/latest_regression.json` and `reports/regression/latest_regression.csv`.
- **Simulation Build Outputs:** Compiled `.vvp` binaries and `.vcd` waveforms are written under `sim_out/` (ignored by `.gitignore`).
- **CI Workflow:** [.github/workflows/regression.yml](../.github/workflows/regression.yml) defines an `ubuntu-latest` GitHub Actions job using `iverilog` and `scripts/test_manifest.json`. *(Note: This workflow is committed as a CI definition and has not been remotely triggered locally.)*
