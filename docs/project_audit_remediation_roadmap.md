# Project Audit Remediation Roadmap — SecureCore-RV32I

**Audited Revision:** `main` @ `3ad1a86` (Day 22)

This remediation roadmap prioritizes findings from the Day 1–Day 22 Comprehensive Audit without altering the existing 42-day roadmap milestones.

| Finding ID | Priority | Required Change | Affected Modules / Files | Dependencies | Suggested Day | Verification Requirement | Completion Criteria |
|---|---|---|---|---|---|---|---|
| **AUD-01** | **HIGH** | Implement `security_monitor` telemetry & event aggregation | `rtl/security_monitor/security_monitor.sv` | `secure_subsystem_top.sv` | Week 4 (Day 23–26) | Unit & attack-sim TBs (`tb/security/`) | All crypto/bus/access events captured with sticky status & mask |
| **AUD-02** | **HIGH** | Implement `fault_detector` & autonomous zeroization/recovery | `rtl/fault_detector/fault_detector.sv` | `security_monitor`, `key_manager` | Week 5 (Day 29–31) | Fault-injection TBs | Fault triggers `zeroize_all_i` and safe core stall/trap |
| **AUD-03** | **HIGH** | Build Slave 5 MMIO wrapper connecting `bus_interconnect` to `secure_subsystem_top` | `rtl/integration/rv32i_soc_top.sv`, `rtl/bus/bus_interconnect.sv` | Day 4 register map, `secure_subsystem_top` | Week 6 (Day 36) | SoC E2E integration TBs (`tb/integration/`) | RV32I SW drives Ascon AEAD via `0x2000_4000` MMIO |
| **AUD-04** | **MEDIUM** | Wire `interrupt_controller` IRQ output into `cpu_core` trap/IRQ port (if SW IRQ desired) | `rtl/riscv_core/cpu_core.sv`, `rtl/integration/rv32i_soc_top.sv` | Baseline SoC | Week 6 (Day 36) | `tb_rv32i_soc_top` + IRQ E2E test | Security/Timer IRQs handled by RV32I core |
| **AUD-05** | **MEDIUM** | Install/run `verilator --lint-only`, `yosys` synthesis, and `riscv64-unknown-elf-gcc` ELF tests | Toolchain / `software/phase5/` | Host environment | Week 5–6 (Day 34, 40) | Lint + synthesis + ELF regression | 0 lint errors, measured LUT/FF/Fmax, passing C tests |
| **AUD-06** | **LOW** | Clean up `.vvp` binary artifacts from `simulation/` & verify `*.vvp` ignored | `simulation/*.vvp`, `.gitignore` | None | **Day 23 (Done)** | `git status` clean | `.gitignore` ignores `*.vvp`; local `.vvp` artifacts cleaned |
| **AUD-07** | **LOW** | Clarify `128 B` quarantine limit (`QUARANTINE_DEPTH=8`) in Week 6 SW driver spec | `docs/security_peripheral_software_interface.md` | Day 13/20 | **Day 23 (Done)** | SW driver bounds check | Documented `128 B` (`QUARANTINE_DEPTH=8`) chunking/overflow requirement |
