# Day 26 — Performance Optimization Report

**Project:** SecureCore-RV32I  
**Optimized File:** [security_mmio_wrapper.sv](../rtl/integration/security_mmio_wrapper.sv)  
**Baseline Commit:** `a4ecb6a` | **Optimized Commit:** `2e86436`

---

## 1. Optimization Implemented
- **Observed Bottleneck:** Single-entry `in_blk_pending_q` serialized CPU `CRYPTO_DATA_IN` writes behind `Ascon-p[12]` / `Ascon-p[8]` completion.
- **Change:** Replaced `in_blk_pending_q` in `security_mmio_wrapper.sv` with a **4-entry (`4 x 128`-bit) Input Block FIFO** (`IN_FIFO_DEPTH = 4`) storing `{data, byte_count, is_ad, is_last}`. `IN_READY` remains asserted whenever `!in_fifo_full`, allowing `cpu_core` to pipeline AD and initial PT/CT blocks while `ascon_init` and `ascon_ad` execute.
- **Security & Correctness Preserved:** Zero changes to `cpu_core.sv`, `ascon/*`, `nonce_manager.sv`, `key_manager.sv`, `key_access_controller.sv`, or `secure_subsystem_top.sv`. FIFO pointers and counts clear on `!rst_ni`, `SOFT_RST`, and `CRYPTO_CTRL.START`.

---

## 2. Before-and-After Comparison (Measured in `tb_day26_system_performance`)

| Metric | Baseline (`a4ecb6a`) | Optimized (`2e86436`) | Difference |
| :--- | :---: | :---: | :---: |
| **Enc (0 B AD, 16 B PT) Accel / E2E** | 66 / 109 cyc | 66 / 109 cyc | 0 / 0 cyc (0.0%) |
| **Enc (16 B AD, 64 B PT) Accel** | 157 cyc | **141 cyc** | **-16 cyc (-10.2%)** |
| **Enc (16 B AD, 64 B PT) E2E** | 260 cyc | **244 cyc** | **-16 cyc (-6.2%)** |
| **Enc (16 B AD, 128 B PT) Accel** | 241 cyc | **225 cyc** | **-16 cyc (-6.6%)** |
| **Enc (16 B AD, 128 B PT) E2E** | 424 cyc | **408 cyc** | **-16 cyc (-3.8%)** |
| **Dec KAT #545 (16 B, 16 B) Accel / E2E** | 88 / 158 cyc | 88 / 158 cyc | 0 / 0 cyc (0.0%) |
| **Processor Baseline (16-iter loop)** | 112 cyc | 112 cyc | 0 cyc (0.0%) |
| **Resource Utilization (LUT/FF/Fmax)** | N/A (`yosys` absent) | N/A (`yosys` absent) | N/A |

---

## 3. Remaining Limitations
- Without DMA, `cpu_core` MMIO word writes (`~20–24` cycles/block) remain slower than `Ascon-p[8]` (`8` cycles/block) after the initial buffered blocks drain.
- Synthesis area overhead of the `4 x 128`-bit FIFO could not be measured (`yosys` not installed).
