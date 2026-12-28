# Day 24 Integration Report — RV32I Processor and Security Subsystem

**Project:** SecureCore-RV32I  
**Date:** 2026-12-28  
**Simulator:** `Icarus Verilog version 12.0 (devel)` (`iverilog -g2012 -Wall` + `vvp`)

---

## 1. Initial Architecture Assessment
- **Processor (`cpu_core.sv`):** 5-stage RV32I pipeline with synchronous `dmem_*` master interface (`req`/`we`/`addr`/`wdata`/`be` -> `ready`/`rdata`/`error`). No privilege CSRs or `irq_i` port in baseline.
- **Bus (`bus_interconnect.sv`):** 1-master, 5-slave synchronous interconnect (`0x1000_0000` DMEM, `0x2000_0000..0x2000_3FFF` UART/SPI/Timer/INTC).
- **Security Subsystem (`secure_subsystem_top.sv`):** 128-bit streaming Ascon-AEAD128 + `key_access_controller` + `key_manager` + `nonce_manager`.

---

## 2. Implemented Integration Changes
1. **`rtl/bus/bus_interconnect.sv` (`IMPLEMENTED`):** Added Slave 5 (`s5_*`, `0x2000_4000 – 0x2000_4FFF`, `m_addr_i[31:12] == 20'h20004`).
2. **`rtl/integration/security_mmio_wrapper.sv` (`IMPLEMENTED`):** Created Slave 5 MMIO bridge translating 32-bit `LW`/`SW` accesses into `secure_subsystem_top` key commands, 128-bit AD/PT/CT rate packing, and `32 x 32`-bit output FIFO readout.
3. **`rtl/integration/rv32i_soc_top.sv` (`IMPLEMENTED`):** Instantiated `security_mmio_wrapper` as Slave 5 with sideband `sec_admin_en_i`, `sec_persist_valid_i`, `sec_event_o`, and `sec_error_o` (zero changes to `cpu_core.sv`).

---

## 3. Defects Discovered & Fixed During Integration Verification
During bring-up of `tb/integration/tb_rv32i_security_interface.sv`, four real wrapper/integration edge cases were caught and resolved:
1. **Double-Sampling on `req_i`:** Added `if (req_i && !ready_q)` (matching `timer.sv`) so back-to-back `SW`/`LW` instructions never double-execute.
2. **1-Cycle `START` Busy Window:** Guarded `CRYPTO_CONFIG`, `CRYPTO_AD_LEN`, `CRYPTO_DATA_LEN`, and `KEY_ID` writes with `(!sub_busy && !crypto_req_pending_q)`.
3. **Denied `kac` Command Completion:** Cleared `cmd_pending_q` on `(sub_cmd_ready || sub_cmd_done || sub_cmd_denied)` so denied admin requests never re-trigger `kac`.
4. **Stale `AUTH_OK` Re-Latch:** Gated `sub_auth_valid` latching with `(!crypto_req_pending_q && sub_busy && tag_valid_sticky_q)` so prior transaction `auth_success_o` cannot leak into a subsequent tampered decryption.

---

## 4. Verification & Full Regression Results
- **New Integration Testbench (`tb/integration/tb_rv32i_security_interface.sv`):** **17 / 17 checks PASSED** (`0` failures), executing RV32I machine code on `cpu_core` inside `rv32i_soc_top` for MMIO ID, DMEM coexistence, key provisioning + `LOCK_ADMIN`, Ascon-AEAD128 encrypt + decrypt round-trip, monotonic nonce increment, tampered-tag `AUTH_FAIL` + quarantine, `0x050` key readback denial, unauthorized key invalidation denial, `PRIV_DROP` crypto denial, busy-state write error, and unmapped offset error.
- **Full Automated Regression (`scripts/run_regression.ps1`):** **38 / 38 testbenches PASSED** (`0` failed), **1082 / 1082** parsed numeric checks passed across 34 check-reporting testbenches + clean `exit 0` across 4 status-only processor testbenches (`tb_hazard_unit`, `tb_forwarding_unit`, `tb_cpu_forwarding`, `tb_hazard_integration`).
- **Synthesis / Toolchain Status:** `yosys`, `verilator`, and `riscv64-unknown-elf-gcc` are **NOT INSTALLED** (`NOT RUN`); hardware area/Fmax impact is not measured.
