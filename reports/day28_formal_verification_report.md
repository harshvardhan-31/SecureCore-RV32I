# Day 28 — Formal Verification Report

**Project:** SecureCore-RV32I  
**Date:** 2027-01-01  
**Formal Engine Status:** SymbiYosys (`sby`), `yosys`, `boolector`, and `z3` are **NOT INSTALLED** on `PATH`.  
**Available Verification Engine:** `Icarus Verilog version 12.0 (devel)` (`iverilog -g2012 -Wall` + `vvp`) used for syntax/elaboration checks and dynamic assertion cross-validation.

---

## 1. Formal Architecture & Readiness Package
- **Configurations (`formal/config/`):** [rv32i_bus.sby](../formal/config/rv32i_bus.sby) (`bmc` depth 40, `prove` depth 20) and [security_interface.sby](../formal/config/security_interface.sby) (`bmc` depth 50, `prove` depth 25) targeting `smtbmc boolector`.
- **Harnesses (`formal/harnesses/`):** [rv32i_bus_formal_harness.sv](../formal/harnesses/rv32i_bus_formal_harness.sv) and [security_interface_formal_harness.sv](../formal/harnesses/security_interface_formal_harness.sv) (with `ifdef FORMAL` initial reset assumption).
- **Properties (`formal/properties/`):** `F-001`–`F-014` across [processor_properties.sv](../formal/properties/processor_properties.sv), [security_properties.sv](../formal/properties/security_properties.sv), and [cryptographic_safety_properties.sv](../formal/properties/cryptographic_safety_properties.sv).
- **Runner:** [run_formal.ps1](../formal/scripts/run_formal.ps1) checks formal tool availability, reports `[NOT RUN]` when `sby`/`yosys` are absent, and runs `tb_day28_formal_sim_crossval` in `iverilog`/`vvp`.

---

## 2. Proof Status & Honest Distinction
- **Formal Proofs (`sby` BMC / k-induction):** **NOT EXECUTED** (`sby`/`yosys`/`boolector`/`z3` not installed). Zero properties are claimed formally proven.
- **Simulation Assertion Cross-Validation (`tb_day28_formal_sim_crossval`):** **5 / 5 checks PASSED** (`0` violations across `F-001`–`F-014` under directed normal + adversarial stimuli).
- **Full Regression (`scripts/run_regression.ps1`):** **42 / 42 testbenches PASSED** (`1127 / 1127` parsed numeric checks + 4 status-only processor TBs).
