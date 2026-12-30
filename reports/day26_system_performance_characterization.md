# Day 26 — System-Level Performance Characterization Report

**Project:** SecureCore-RV32I  
**Date:** 2026-12-30  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)`  
**Command:** `powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1 -TestName tb_day26_system_performance`  
**Clock Assumption for Time Conversion:** 100 MHz (`10 ns` simulation period; analytical conversion only — no timing closure claimed).

---

## 1. Baseline Measurements (Unmodified RTL @ `a4ecb6a`)

| Benchmark Scenario | Input Configuration | Accel Cycles (`START`->`DONE`) | End-to-End CPU Cycles | Slave 5 Bus Tx | Measured Accel Throughput |
| :--- | :--- | :---: | :---: | :---: | :---: |
| **CPU Baseline Loop** | 16-iter ALU + DMEM `SW` | N/A | 112 | 0 | N/A |
| **Key Provisioning** | Slot 0 (`4 x 32`-bit words) | N/A | 31 | 7 | N/A |
| **Short Encrypt** | 0 B AD, 16 B PT | 66 | 109 | 24 | 0.242 B/cycle |
| **Medium Encrypt** | 16 B AD, 64 B PT | 157 | 260 | 57 | 0.408 B/cycle |
| **Long Encrypt** | 16 B AD, 128 B PT | 241 | 424 | 93 | 0.531 B/cycle |
| **Valid Decrypt (KAT #545)** | 16 B AD, 16 B CT | 88 | 158 | 33 | 0.182 B/cycle |
| **Invalid Tag Decrypt** | 16 B AD, 16 B CT | 88 | 138 | 29 | N/A |
| **Repeated 4x 16B Encrypt** | 4 x (0 B AD, 16 B PT) | N/A | 305 (76/msg) | — | — |
| **CPU Co-Execution** | 16 ALU ops + 0 B Enc | — | 59 | — | Zero CPU stall while Ascon busy |

---

## 2. Bottleneck Analysis
1. **Input Block Serialization (`security_mmio_wrapper.sv`):** In the baseline wrapper, `CRYPTO_DATA_IN` held only a single 128-bit pending block (`in_blk_pending_q`). While `ascon_init` (`p[12]`) and `ascon_ad` (`p[8]`) executed, `IN_READY` was deasserted after the first block, forcing `cpu_core` to stall polling `0x014` and then pay `~16` cycles to stream the next 4 words *after* Ascon became idle.
2. **CPU MMIO Word-Feeding Rate (Unresolved Architectural Limit):** Feeding 4 x 32-bit words via `cpu_core` `SW` + `IN_READY` polling takes `~20–24` cycles per 128-bit block, whereas `Ascon-p[8]` takes `8` cycles/block. Saturating `Ascon-p[8]` on multi-block streams would require a DMA engine (deferred beyond Day 26).
3. **Hardware Resource Utilization:** `yosys` and `verilator` are **NOT INSTALLED** on `PATH`; cell counts, FF/LUT totals, and $F_{\max}$ are **N/A (NOT RUN)**.
