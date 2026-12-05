# Baseline Verification Report — SecureCore-RV32I

**Date:** 2026-12-05  
**Phase:** Day 1 — Baseline Environment & Verification Setup  
**Target:** Existing RV32I SoC (`RV32I-RISC-V-SoC-Design-and-Verification` reference)

---

## 1. Execution Summary
- **Simulation Status:** **NOT ATTEMPTED**
- **Reason:** No baseline RTL or testbench files are currently present in `c:\Users\Harshvardhan\Downloads\SecureCore-RV32I`.

---

## 2. Verification Environment Inventory

| Item | Value / Status | Notes |
| :--- | :--- | :--- |
| **Testbench Files** | `NOT FOUND` | Awaiting import from reference repo |
| **Testbench Top Module** | `TBD` | To be identified after RTL inspection |
| **Simulation Scripts** | `NOT FOUND` | Will be placed in `simulation/` |
| **Supported Simulator** | `iverilog` + `vvp` | Verified installed (`C:\iverilog\bin\`) |
| **Waveform Viewer** | `gtkwave` | Verified installed (`C:\iverilog\gtkwave\bin\`) |
| **Test Programs** | `NOT FOUND` | Will be placed in `software/` |
| **Existing Assertions** | `NOT FOUND` | Will be placed in `assertions/` |
| **Regression Suite** | `NOT FOUND` | To be configured after baseline run |

---

## 3. Baseline Simulation Commands (Template)
Once the baseline RTL and testbench are imported into `rtl/` and `tb/processor/`, simulation with Icarus Verilog will follow:

```powershell
# Compile RTL and testbench (replace <filelist> and <tb_top> after inspection)
iverilog -g2012 -o simulation/baseline_sim.vvp -f simulation/baseline.f

# Run simulation
vvp simulation/baseline_sim.vvp

# Inspect waveforms (optional)
gtkwave simulation/baseline.vcd
```

---

## 4. Test Case Results (Placeholder)

| Test ID | Test Name | Type | Expected Output | Observed Output | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `BASE-001` | `TBD` | Functional | `TBD` | `N/A` | `NOT RUN` |

---

## 5. Toolchain Limitations & Notes
- `verilator`, `yosys`, `make`, and `riscv64-unknown-elf-gcc` are not currently on `PATH`.
- Baseline Verilog/SystemVerilog simulation is fully supported via `iverilog` (`-g2012`) and `vvp`.
- If C/assembly firmware compilation is needed in later weeks, a RISC-V GCC toolchain (or precompiled `.hex` generator via Python) will need to be configured.
