# SecureCore-RV32I

**Design and Verification of an Attack-Aware Self-Protecting RV32I RISC-V Processor with Cryptographic Acceleration, Intelligent Nonce Management and Runtime Security Verification.**

> **Project Status:** **Current phase: Day 29 — Fault Injection Environment & Hardware Security Fault Analysis (Complete)**  
> This project is actively under development. Automated regression (`scripts/run_regression.ps1`) verifies **43 / 43** testbenches (`1137 / 1137` parsed numeric checks + 4 status-only processor TBs, `0` failures) including the reusable `tb/fault_injection/` environment (`tb_fault_injection_top`: `10/10` harness checks, `0` monitor violations). **Day 30 redundant fault-detection RTL (`security_monitor` / `fault_detector`) is NOT yet implemented.**

- **Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I
- **Baseline Reference Project:** https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification

---

## Motivation
Modern embedded RISC-V processors require more than functional correctness. Software-only cryptography on a 32-bit in-order core is slow and vulnerable to timing variation, nonce reuse can catastrophically break AEAD security, and physical or logical fault injection can bypass security checks or leak secret keys. `SecureCore-RV32I` extends a baseline 5-stage RV32I SoC with hardware-enforced cryptographic acceleration, nonce/key protection, runtime monitoring, and autonomous fault recovery.

## Objectives
1. Analyze and document the baseline 5-stage RV32I SoC architecture from `RV32I-RISC-V-SoC-Design-and-Verification`.
2. Design and verify a **NIST SP 800-232 Ascon-AEAD128** hardware cryptographic accelerator (`PROPOSED`).
3. Implement an **Intelligent Nonce Manager** to prevent nonce reuse and track nonce exhaustion in hardware (`PROPOSED`).
4. Implement a **Cryptographic Key Manager** for hardware-isolated key storage and immediate zeroization (`PROPOSED`).
5. Build a **Runtime Security Monitor** to detect illegal MMIO accesses, nonce/key violations, and control-flow anomalies (`PROPOSED`).
6. Build a **Fault Detection & Recovery Controller** to halt compromised operations, zeroize secrets, and safely recover the core (`PROPOSED`).
7. Verify the complete SoC using unit testbenches, fault-injection tests, security assertions, and end-to-end bare-metal software tests (`PROPOSED`).

## Existing Processor Baseline
- Derived from the reference repository: https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification
- Verified architecture (`rv32i_soc_top`): 5-stage pipelined RV32I processor (`cpu_core` with IF skid buffer, WB→ID bypass, EX/MEM & MEM/WB forwarding, load-use hazard stall, EX-stage branch/jump redirect, and `lsu_busy` bus-wait freeze), 64 KiB IMEM (`0x0000_0000`), 64 KiB DMEM (`0x1000_0000`), custom 1-master/5-slave `bus_interconnect`, and peripherals (UART, SPI, Timer, Interrupt Controller).
- **Current Inspection & Simulation Status:**
  - Baseline RTL imported and analyzed in [day1_soc_analysis.md](docs/day1_soc_analysis.md), [day2_pipeline_analysis.md](docs/day2_pipeline_analysis.md), and [day3_memory_bus_analysis.md](docs/day3_memory_bus_analysis.md).
  - Baseline `iverilog`/`vvp` checks passing (`tb_bus_interconnect`: 11/11, `tb_rv32i_soc_top`: 6/6); see [baseline_verification.md](reports/baseline_verification.md).

## Proposed Security Architecture
- **Ascon-AEAD128 Accelerator (`PROPOSED`):** Hardware authenticated encryption/decryption per NIST SP 800-232.
- **Intelligent Nonce Manager (`PROPOSED`):** Hardware-enforced unique nonce generation and reuse lockout.
- **Cryptographic Key Manager (`PROPOSED`):** Isolated key storage with hardware-only internal datapath to Ascon and zeroization support.
- **Runtime Security Monitor (`PROPOSED`):** Continuous observation of core, bus, and crypto telemetry.
- **Fault Detection & Recovery (`PROPOSED`):** Anomaly/fault triggers driving key zeroization and core stall/trap/reset.
- **Security MMIO Interface (`PROPOSED`):** Bus-mapped control, status, and data interface.

See [system_architecture.md](docs/system_architecture.md) for the conceptual block diagram.

## Technology Stack
- **HDL:** Verilog / SystemVerilog
- **Simulation & Waveforms:** Icarus Verilog (`iverilog`, `vvp`), GTKWave (`gtkwave`)
- **Scripting & Test Vectors:** Python
- **Version Control:** Git & GitHub

## Repository Structure
```text
SecureCore-RV32I/
├── README.md
├── .gitignore
├── docs/
│   ├── project_overview.md
│   ├── system_architecture.md
│   ├── day1_soc_analysis.md
│   ├── day2_pipeline_analysis.md
│   ├── day3_memory_bus_analysis.md
│   ├── day3_security_integration_points.md
│   ├── day4_security_register_map.md
│   ├── day5_baseline_regression_report.md
│   ├── day5_verification_audit.md
│   ├── day6_ascon_fundamentals.md
│   ├── day7_ascon_state_permutation.md
│   ├── day8_ascon_initialization.md
│   ├── day9_ascon_associated_data.md
│   ├── day10_ascon_plaintext_encryption.md
│   ├── day11_ascon_ciphertext_decryption.md
│   ├── day12_ascon_finalization.md
│   ├── day13_ascon_authentication_verification.md
│   ├── day14_ascon_known_answer_testing.md
│   ├── day15_nonce_management_architecture.md
│   ├── day16_nonce_manager_implementation.md
│   ├── day17_nonce_overflow_and_duplicate_protection.md
│   ├── day18_secure_key_management_architecture.md
│   ├── day19_secure_key_access_control.md
│   ├── day20_security_subsystem_integration.md
│   ├── day21_security_verification.md
│   ├── day22_security_hardening.md
│   ├── proposed_security_bus_integration.md
│   ├── security_integration_observations.md
│   ├── security_register_access_policy.md
│   ├── security_peripheral_software_interface.md
│   ├── design_decisions.md
│   └── six_week_roadmap.md
├── rtl/
│   ├── riscv_core/
│   ├── memory/
│   ├── bus/
│   ├── peripherals/
│   ├── ascon/
│   ├── nonce_manager/
│   ├── key_manager/
│   ├── security_monitor/
│   ├── fault_detector/
│   └── integration/
├── tb/
│   ├── processor/
│   ├── ascon/
│   ├── security/
│   └── integration/
├── assertions/
├── scripts/
├── software/
├── simulation/
└── reports/
```

## Automated Regression
Run all 37 testbenches locally with Icarus Verilog (`iverilog 12.0` + `vvp`):
```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1
```
See [verification_framework.md](docs/verification_framework.md) and [day23_regression_report.md](reports/day23_regression_report.md) for suite filters, lint checks, and machine-readable JSON/CSV outputs.

## Six-Week Development Roadmap
1. **Week 1:** Existing SoC analysis and architecture
2. **Week 2:** Ascon-AEAD128 cryptographic accelerator (NIST SP 800-232)
3. **Week 3:** Intelligent nonce management and key management
4. **Week 4:** Runtime security monitor and attack detection
5. **Week 5:** Fault detection, recovery, assertions, and verification
6. **Week 6:** SoC integration, end-to-end verification, synthesis, timing analysis, and final documentation

Full daily breakdown: [six_week_roadmap.md](docs/six_week_roadmap.md).

## Baseline Verification Status
- **Simulator Used:** Icarus Verilog `12.0` (`iverilog -g2012 -Wall`) + `vvp`
- **Available Testbenches:** 16 unit testbenches (`tb/processor/unit/`) and 5 system integration testbenches (`tb/processor/system/`).
- **Actual Regression Results:** **21 / 21 testbenches passed (`289 / 289` checks passed, `0` failures)** — covering core RV32I execution, pipeline registers, hazard/forwarding, `instruction_memory`, `data_memory`, `bus_interconnect`, `uart_controller`, `spi_master`, `timer`, `interrupt_controller`, and `rv32i_soc_top`.
- **Full Report:** [day5_baseline_regression_report.md](docs/day5_baseline_regression_report.md)
- **Known Limitations:** `verilator`, `yosys`, and `riscv64-unknown-elf-gcc` are not installed on `PATH`, so `software/phase5/` architectural/differential tests were not executed; `cpu_core` has no `irq_i` port in baseline; security modules are not yet implemented.

## Verification Strategy
- **Baseline Regression:** Verify unmodified RV32I core functionality before adding security hardware.
- **Cryptographic KATs:** Validate Ascon-AEAD128 against official NIST SP 800-232 test vectors.
- **Negative Security & Fault Injection:** Test nonce-reuse attempts, unauthorized key reads, illegal MMIO accesses, and active fault injection.
- **Assertions & End-to-End SoC Tests:** Enforce hardware security invariants and run integrated bare-metal workloads.

## Current Development Status
- **Phase:** Day 29 — Fault Injection Environment and Hardware Security Fault Analysis (Week 5)
- **Completed:**
  - Day 1: Repository initialization, directory structure, conceptual architecture, and 6-week roadmap.
  - Day 2: Baseline SoC RTL & testbench import, full 5-stage pipeline/hazard/forwarding analysis ([day2_pipeline_analysis.md](docs/day2_pipeline_analysis.md)), and security integration observations ([security_integration_observations.md](docs/security_integration_observations.md)).
  - Day 3: Instruction/data memory, `bus_interconnect` protocol/transactions, and peripheral MMIO analysis ([day3_memory_bus_analysis.md](docs/day3_memory_bus_analysis.md)), security integration points ([day3_security_integration_points.md](docs/day3_security_integration_points.md)), and proposed Slave 5 bus interface ([proposed_security_bus_integration.md](docs/proposed_security_bus_integration.md)).
  - Day 4: Complete MMIO register map ([day4_security_register_map.md](docs/day4_security_register_map.md)), access policy ([security_register_access_policy.md](docs/security_register_access_policy.md)), and software interface ([security_peripheral_software_interface.md](docs/security_peripheral_software_interface.md)).
  - Day 5: Full baseline regression verification (`21/21` testbenches, `289/289` checks passed) and independent audit ([day5_baseline_regression_report.md](docs/day5_baseline_regression_report.md), [day5_verification_audit.md](docs/day5_verification_audit.md)).
  - Day 6: NIST SP 800-232 Ascon-AEAD128 specification study, 320-bit state, permutation math, hardware trade-offs, and verification plan ([day6_ascon_fundamentals.md](docs/day6_ascon_fundamentals.md)).
  - Day 7: Implemented Ascon 320-bit state (`rtl/ascon/ascon_state.sv`), single-round datapath (`rtl/ascon/ascon_round.sv`), iterative `Ascon-p[12]`/`Ascon-p[8]` controller (`rtl/ascon/ascon_permutation.sv`), and self-checking unit testbench (`tb/ascon/tb_ascon_permutation.sv`, `29/29` pass); see [day7_ascon_state_permutation.md](docs/day7_ascon_state_permutation.md) and [day7_ascon_verification.md](reports/day7_ascon_verification.md).
  - Day 8: Implemented Ascon-AEAD128 initialization (`rtl/ascon/ascon_init.sv`) reusing `ascon_permutation` (`Ascon-p[12]` + post-init key injection) and self-checking unit testbench (`tb/ascon/tb_ascon_init.sv`, `16/16` pass); see [day8_ascon_initialization.md](docs/day8_ascon_initialization.md) and [day8_ascon_verification.md](reports/day8_ascon_verification.md).
  - Day 9: Implemented Ascon-AEAD128 associated-data absorption (`rtl/ascon/ascon_ad.sv`) with `Ascon-p[8]`, `0x01` padding, exact-multiple handling, domain separation, and self-checking unit testbench (`tb/ascon/tb_ascon_ad.sv`, `60/60` pass); see [day9_ascon_associated_data.md](docs/day9_ascon_associated_data.md) and [day9_ascon_verification.md](reports/day9_ascon_verification.md).
  - Day 10: Implemented Ascon-AEAD128 plaintext encryption datapath (`rtl/ascon/ascon_encrypt.sv`) with `Ascon-p[8]`, `0x01` padding, exact-multiple/empty PT handling, backpressure, and self-checking unit testbench (`tb/ascon/tb_ascon_encrypt.sv`, `69/69` pass); see [day10_ascon_plaintext_encryption.md](docs/day10_ascon_plaintext_encryption.md) and [day10_ascon_encryption_verification.md](reports/day10_ascon_encryption_verification.md).
  - Day 11: Implemented Ascon-AEAD128 ciphertext decryption datapath (`rtl/ascon/ascon_decrypt.sv`) with `Ascon-p[8]`, quarantine FIFO, `auth_pt_valid_o=0` pre-auth protection, and self-checking unit testbench (`tb/ascon/tb_ascon_decrypt.sv`, `73/73` pass); see [day11_ascon_ciphertext_decryption.md](docs/day11_ascon_ciphertext_decryption.md) and [day11_ascon_decryption_verification.md](reports/day11_ascon_decryption_verification.md).
  - Day 12: Implemented Ascon-AEAD128 finalization & tag generation (`rtl/ascon/ascon_finalize.sv`: `Ascon-p[12]`, key injection, 128-bit tag output) and self-checking unit testbench (`tb/ascon/tb_ascon_finalize.sv`, `55/55` pass); see [day12_ascon_finalization.md](docs/day12_ascon_finalization.md) and [day12_ascon_finalization_verification.md](reports/day12_ascon_finalization_verification.md).
  - Day 13: Implemented constant-time 128-bit tag comparison (`ascon_tag_verify.sv`), plaintext quarantine guard (`ascon_plaintext_guard.sv`), and auth controller (`ascon_auth_controller.sv`) with unit + E2E positive/negative verification (`78/78` pass); see [day13_ascon_authentication_verification.md](docs/day13_ascon_authentication_verification.md) and [day13_ascon_authentication_verification.md](reports/day13_ascon_authentication_verification.md).
  - Day 14: Verified the complete Ascon-AEAD128 pipeline against `15` official `ascon/ascon-c` NIST SP 800-232 KAT vectors, `4` multi-block (>32B/>64B) reference vectors, `12` tampering/auth cases, quarantine overflow, and mid-op resets (`tb/ascon/tb_ascon_aead128_kat.sv`, `241/241` pass; `621/621` across all `9` Ascon testbenches); see [day14_ascon_known_answer_testing.md](docs/day14_ascon_known_answer_testing.md) and [day14_ascon_known_answer_verification.md](reports/day14_ascon_known_answer_verification.md).
  - Day 15: Researched NIST SP 800-232 nonce-reuse vulnerabilities, compared nonce-generation strategies, and designed the `nonce_manager` architecture, atomic reserve-before-issue FSM, reset-safe persistence policy, and security invariants (`NR-01`–`NR-07`); see [day15_nonce_management_architecture.md](docs/day15_nonce_management_architecture.md) and [day15_nonce_management_research_report.md](reports/day15_nonce_management_research_report.md).
  - Day 16: Implemented foundational `rtl/nonce_manager/nonce_manager.sv` (8 per-key monotonic counters, round-robin arbiter, reserve-before-issue FSM, `CTR_MAX` sticky lockout, fail-closed post-reset gate) and verified `30/30` checks (`tb/security/tb_nonce_manager.sv`, `651/651` across Days 7–16); see [day16_nonce_manager_implementation.md](docs/day16_nonce_manager_implementation.md) and [day16_nonce_manager_verification.md](reports/day16_nonce_manager_verification.md).
  - Day 17: Hardened `rtl/nonce_manager/nonce_manager.sv` with explicit `exhausted_o` vs `overflow_o`, redundant `shadow_ctr_q` integrity checks, 1-deep per-key duplicate detection, `req_accepted_q` FSM guard, and sticky `ST_SEC_FAULT` lockout (`tb/security/tb_nonce_manager_security.sv`, `29/29` pass; `680/680` across Days 7–17); see [day17_nonce_overflow_and_duplicate_protection.md](docs/day17_nonce_overflow_and_duplicate_protection.md) and [day17_nonce_security_verification.md](reports/day17_nonce_security_verification.md).
  - Day 18: Implemented `rtl/key_manager/key_manager.sv` (`8 x 128`-bit isolated key slots, `4 x 32`-bit staging provisioning, lock & in-use overwrite protection, deferred/emergency invalidation, `key_epoch_o` & `rekey_pulse_o` integration with `nonce_manager` and `ascon_init`) and verified `31/31` checks (`tb/security/tb_key_manager.sv`, `711/711` across Days 7–18); see [day18_secure_key_management_architecture.md](docs/day18_secure_key_management_architecture.md) and [day18_key_manager_verification.md](reports/day18_key_manager_verification.md).
  - Day 19: Implemented `rtl/key_manager/key_access_controller.sv` (snapshot-captured authorization FSM, fail-closed `hw_auth_valid_i`/`priv_level_i`/`requester_id_i` policy, crypto/nonce gating, and Day-20-ready event reporting) and fixed `key_load_done_o` in `key_manager.sv` (`tb/security/tb_key_access_controller.sv`, `33/33` pass; `744/744` across Days 7–19); see [day19_secure_key_access_control.md](docs/day19_secure_key_access_control.md) and [day19_key_access_control_verification.md](reports/day19_key_access_control_verification.md).
  - Day 20: Integrated `key_access_controller`, `key_manager`, `nonce_manager`, and the complete NIST SP 800-232 Ascon-AEAD128 pipeline in `rtl/integration/secure_subsystem_top.sv` (`tb/security/tb_secure_subsystem_integration.sv`, `34/34` pass; `778/778` across Days 7–20); see [day20_security_subsystem_integration.md](docs/day20_security_subsystem_integration.md) and [day20_security_subsystem_integration_verification.md](reports/day20_security_subsystem_integration_verification.md).
  - Day 21: Executed system-level security & adversarial verification on `secure_subsystem_top.sv` (`tb/security/tb_secure_subsystem_security.sv`, `23/23` pass; `801/801` across `15` Ascon/security testbenches) and fixed mid-flight privilege latching (`F-21-01`); see [day21_security_verification.md](docs/day21_security_verification.md) and [day21_system_security_verification.md](reports/day21_system_security_verification.md).
  - Day 22: Hardened `secure_subsystem_top.sv` (`F-22-01` stale `auth`/`tag` clear, `F-22-02` `sub_clear_q` wipe on `ST_ERR`/overflow) and `key_manager.sv` (`F-22-03` pending-invalidation load guard) (`tb/security/tb_secure_subsystem_hardening.sv`, `17/17` pass; `818/818` across `16` testbenches); see [day22_security_hardening.md](docs/day22_security_hardening.md) and [day22_security_hardening_report.md](reports/day22_security_hardening_report.md).
  - Day 23: Remediated Day 1–22 audit findings (`AUD-06` clean `simulation/`, `AUD-07` `128 B` quarantine note), built unified `scripts/` verification & regression framework (`37/37` TBs pass in `scripts/run_regression.ps1`), and added [verification_framework.md](docs/verification_framework.md), [requirements_verification_matrix.md](docs/requirements_verification_matrix.md), and [day23_regression_report.md](reports/day23_regression_report.md).
  - Day 24: Integrated `secure_subsystem_top` into `rv32i_soc_top` via Slave 5 (`0x2000_4000`) `security_mmio_wrapper.sv` and `bus_interconnect.sv`, verified with RV32I machine-code integration test (`tb_rv32i_security_interface`: `17/17` pass; full regression `38/38` TBs pass); see [day24_security_hardware_software_interface.md](docs/day24_security_hardware_software_interface.md) and [day24_rv32i_security_integration.md](reports/day24_rv32i_security_integration.md).
  - Day 25: Completed end-to-end HW/SW validation of RV32I + Slave 5 security subsystem against NIST SP 800-232 KAT #545, tamper rejection (CT/AD/nonce), 32B multi-block round-trip, mid-op reset/recovery, and inline invariants (`tb_day25_end_to_end_security`: `21/21` pass; full regression `39/39` TBs pass); see [day25_end_to_end_integration_verification.md](docs/day25_end_to_end_integration_verification.md) and [day25_end_to_end_hardware_software_validation.md](reports/day25_end_to_end_hardware_software_validation.md).
  - Day 26: Characterized RV32I + Ascon-AEAD128 system latency across 9 benchmarks (`tb_day26_system_performance`: `6/6` pass), implemented a 4-entry input block FIFO in `security_mmio_wrapper.sv` (-16 cycles on 64B/128B encrypt), and verified `40/40` TBs (`1109/1109` checks); see [day26_performance_benchmarking.md](docs/day26_performance_benchmarking.md) and [day26_performance_optimization_report.md](reports/day26_performance_optimization_report.md).
  - Day 27: Executed deterministic RTL fault injection across reset, interface, KAT #545 tamper, illegal FSM state, and `shadow_ctr_q` corruption (`tb_day27_fault_injection`: `13/13` pass), hardened `SOFT_RST` busy guard in `security_mmio_wrapper.sv`, and verified `41/41` TBs (`1122/1122` checks); see [day27_hardware_reliability_analysis.md](docs/day27_hardware_reliability_analysis.md) and [day27_fault_injection_verification.md](reports/day27_fault_injection_verification.md).
  - Day 28: Created SymbiYosys formal configs (`formal/config/*.sby`), harnesses, and 14 safety/security properties (`F-001`–`F-014`); `sby`/`yosys` not installed (`NOT RUN` for formal proofs), while simulation assertion cross-validation (`tb_day28_formal_sim_crossval`: `5/5` pass) and full regression (`42/42` TBs, `1127/1127` checks) passed; see [day28_security_property_specification.md](docs/day28_security_property_specification.md) and [day28_formal_verification_report.md](reports/day28_formal_verification_report.md).
  - Day 29: Built reusable `tb/fault_injection/` environment (`fault_injector`, `fault_monitor`, `fault_scoreboard`, `tb_fault_injection_top`), ran `FI-001`–`FI-010` with VCD capture, documented undetected gaps (`FI-002`, `FI-006`) for Day 30, and verified `43/43` TBs (`1137/1137` checks); see [day29_fault_injection_architecture.md](docs/day29_fault_injection_architecture.md) and [day29_fault_injection_verification.md](reports/day29_fault_injection_verification.md).
- **Next (Day 30):** Redundant Checking and Selected Fault-Detection RTL (`fault_detector` / `security_monitor`).
