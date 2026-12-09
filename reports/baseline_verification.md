# Baseline Verification Report — SecureCore-RV32I

**Date:** 2026-12-09  
**Phase:** Day 5 — Baseline Regression Verification & Sign-Off  
**Target:** Baseline RV32I SoC (imported from `RV32I-RISC-V-SoC-Design-and-Verification`)

---

## 1. Execution Summary
- **Simulation Status:** **SIGNED OFF (21/21 Testbenches Passed, 289/289 Checks Passed, 0 Failures)**
- **Simulator:** Icarus Verilog `12.0` (`iverilog -g2012 -Wall`) + `vvp`
- **Full Regression Report:** See [day5_baseline_regression_report.md](../docs/day5_baseline_regression_report.md) for per-testbench results, commands, and feature matrix.

---

## 2. Verification Environment Inventory

| Item | Value / Status | Notes |
| :--- | :--- | :--- |
| **Testbench Files** | `tb/processor/unit/*.sv`, `tb/processor/system/*.sv`, `tb/processor/models/*.sv` | Imported from reference repo |
| **Testbench Top Modules** | `tb_rv32i_soc_top`, `tb_bus_interconnect`, etc. | Located in `tb/processor/` |
| **Supported Simulator** | `iverilog` + `vvp` | Verified working (`C:\iverilog\bin\`) |
| **Waveform Viewer** | `gtkwave` | Verified installed (`C:\iverilog\gtkwave\bin\`) |
| **Test Programs** | `software/` (`asm/`, `hex/`, `phase5/`, `linker/`) | Imported from reference repo |

---

## 3. Executed Baseline Simulation Commands

```powershell
# Bus Interconnect Unit Test
iverilog -g2012 -Wall -o simulation/tb_bus_interconnect.vvp tb/processor/unit/tb_bus_interconnect.sv rtl/bus/bus_interconnect.sv
vvp simulation/tb_bus_interconnect.vvp

# Full SoC Top-Level System Test
iverilog -g2012 -Wall -o simulation/tb_rv32i_soc_top.vvp tb/processor/system/tb_rv32i_soc_top.sv rtl/riscv_core/*.sv rtl/memory/*.sv rtl/bus/bus_interconnect.sv rtl/peripherals/*.sv rtl/integration/rv32i_soc_top.sv
vvp simulation/tb_rv32i_soc_top.vvp
```

---

## 4. Test Case Results

| Test ID | Testbench | Scope | Expected Output | Observed Output | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `BASE-001` | `tb_bus_interconnect` | 5-slave address decode + unmapped error | 11/11 pass | `11 Tests, 0 Failures` | **PASS** |
| `BASE-002` | `tb_rv32i_soc_top` | CPU store/load, Timer MMIO IRQ, 2-flop sync | 6/6 pass | `6 Tests, 0 Failures` | **PASS** |

---

## 5. Toolchain Notes
- `iverilog` emits benign `sorry: constant selects in always_* processes are not currently supported` warnings on `always_comb` bit-slices; simulation semantics and results are unaffected.
- `verilator`, `yosys`, `make`, and `riscv64-unknown-elf-gcc` are not currently on `PATH`.
