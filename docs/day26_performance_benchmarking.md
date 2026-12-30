# Day 26 — Performance Benchmarking Guide

**Testbench:** [tb_day26_system_performance.sv](../tb/performance/tb_day26_system_performance.sv)  
**Manifest Entry:** `tb_day26_system_performance` in [test_manifest.json](../scripts/test_manifest.json)

---

## 1. Measurement Methodology
`tb_day26_system_performance` runs inline RV32I machine-code benchmarks on `cpu_core` inside `rv32i_soc_top` (`100 MHz` simulation clock) and captures exact `posedge clk` cycle counts (`cycle_cnt`) and Slave 5 bus transaction counts (`s5_tx_cnt`) via milestone markers written to `x30` (`R_MARK`):
- **Accelerator Latency:** `mark_base + 1` (immediately after `CRYPTO_CTRL.START`) to `mark_base + 2` (immediately after `CRYPTO_STATUS.DONE` poll).
- **End-to-End Latency:** `mark_base` (start of config) to `mark_base + 3` (after `CRYPTO_DATA_OUT`, `TAG_OUT`, and `NONCE_DATA0` readout).

---

## 2. Reproduction Commands
```powershell
# Run Day 26 Performance Benchmark
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1 -TestName tb_day26_system_performance
vvp sim_out/vvp/tb_day26_system_performance.vvp

# Run Full 40-Testbench Functional, Security, & Performance Regression
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1
```
