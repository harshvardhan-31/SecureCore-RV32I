# Six-Week Development Roadmap — SecureCore-RV32I

This roadmap covers all 42 days across six structured engineering phases. Only completed days/tasks are checked; future tasks remain unchecked.

---

## Week 1: Existing SoC Analysis and Architecture
- [x] **Day 1:** Inspect development environment, initialize `SecureCore-RV32I` repository, verify Git remote, create directory structure, and document baseline templates & proposed security architecture.
- [x] **Day 2:** Import/inspect reference RV32I SoC RTL from `RV32I-RISC-V-SoC-Design-and-Verification`, catalog all core/memory/bus/peripheral modules, and complete detailed 5-stage pipeline, control, hazard, and forwarding analysis (`docs/day2_pipeline_analysis.md`).
- [x] **Day 3:** Analyze instruction/data memory, `bus_interconnect`, read/write transactions, arbitration, and peripheral MMIO (`uart_controller`, `spi_master`, `timer`, `interrupt_controller`); document security integration points and proposed Slave 5 bus interface (`docs/day3_memory_bus_analysis.md`).
- [x] **Day 4:** **Security Peripheral Register Design** — *Learning:* Memory-mapped register architecture, peripheral access permissions, register offsets, hardware/software interface design, cryptographic accelerator control interface. *Implementation/Documentation:* Complete security register map, bit-field specification, access permissions, reset/error behavior, and software programming sequences (`docs/day4_security_register_map.md`, `docs/security_register_access_policy.md`, `docs/security_peripheral_software_interface.md`).
- [x] **Day 5:** Full baseline verification and regression sign-off (`21/21` testbenches, `289/289` checks passed in `iverilog`/`vvp`; `docs/day5_baseline_regression_report.md`, `reports/baseline_verification.md`).
- [x] **Day 6:** Ascon fundamentals and NIST SP 800-232 specification study (AEAD128 parameters, `IV = 0x00001000808c0001`, little-endian padding, `p[12]`/`p[8]` equations, and hardware trade-offs in `docs/day6_ascon_fundamentals.md`).
- [x] **Day 7:** Ascon 320-bit state (`ascon_state.sv`), single-round datapath (`ascon_round.sv`), iterative `p[12]`/`p[8]` controller (`ascon_permutation.sv`), and self-checking unit testbench (`29/29` pass in `iverilog`/`vvp`).

---

## Week 2: Ascon-AEAD128 Cryptographic Accelerator (NIST SP 800-232)
- [x] **Day 8:** Implement Ascon-AEAD128 initialization (`rtl/ascon/ascon_init.sv`: `IV || K0 || K1 || N0 || N1`, `Ascon-p[12]`, post-init key injection) and self-checking unit testbench (`16/16` pass in `iverilog`/`vvp`).
- [x] **Day 9:** Implement Ascon-AEAD128 associated-data (AD) absorption (`rtl/ascon/ascon_ad.sv`: `Ascon-p[8]`, `0x01` padding, exact-multiple handling, domain separation) and self-checking unit testbench (`60/60` pass in `iverilog`/`vvp`).
- [x] **Day 10:** Implement Ascon-AEAD128 plaintext encryption datapath (`rtl/ascon/ascon_encrypt.sv`: `Ascon-p[8]`, `0x01` padding, exact-multiple/empty PT handling, backpressure) and self-checking testbench (`69/69` pass in `iverilog`/`vvp`).
- [x] **Day 11:** Implement Ascon-AEAD128 ciphertext absorption and decryption datapath (`rtl/ascon/ascon_decrypt.sv`: `Ascon-p[8]`, quarantine FIFO, `auth_pt_valid_o=0`, `0x01` padding) and self-checking testbench (`73/73` pass in `iverilog`/`vvp`).
- [x] **Day 12:** Implement Ascon-AEAD128 finalization and authentication tag generation (`rtl/ascon/ascon_finalize.sv`: `Ascon-p[12]`, `S2^=K0, S3^=K1`, `T=(S3^K0)||(S4^K1)`) and self-checking testbench (`55/55` pass in `iverilog`/`vvp`).
- [x] **Day 13:** Implement constant-time authentication tag comparison (`ascon_tag_verify.sv`), plaintext quarantine guard (`ascon_plaintext_guard.sv`), and auth controller (`ascon_auth_controller.sv`) with self-checking & E2E tests (`78/78` pass in `iverilog`/`vvp`).
- [x] **Day 14:** Complete Ascon-AEAD128 Known-Answer Testing (KAT) and cryptographic functional verification across full AEAD chain (`tb/ascon/tb_ascon_aead128_kat.sv`: `241/241` pass; `621/621` across all `9` Ascon testbenches in `iverilog`/`vvp`).

---

## Week 3: Intelligent Nonce Management and Key Management
- [x] **Day 15:** Research NIST SP 800-232 nonce-reuse vulnerabilities, compare generation strategies, and design the `nonce_manager` architecture, FSM, reset/overflow policy, and security invariants (`docs/day15_nonce_management_architecture.md`, `reports/day15_nonce_management_research_report.md`).
- [x] **Day 16:** Implement `nonce_manager` RTL (`rtl/nonce_manager/nonce_manager.sv`: 8 per-key monotonic counters, atomic round-robin handshake, reserve-before-issue FSM, basic `CTR_MAX` lockout) and unit testbench (`tb/security/tb_nonce_manager.sv`: `30/30` pass in `iverilog`/`vvp`).
- [x] **Day 17:** Implement nonce exhaustion warning (`exhausted_o`), sticky `overflow_o`, redundant shadow counter integrity checks, 1-deep duplicate-allocation detection, and `ST_SEC_FAULT` lockout (`tb/security/tb_nonce_manager_security.sv`: `29/29` pass in `iverilog`/`vvp`).
- [x] **Day 18:** Implement `key_manager` RTL (`rtl/key_manager/key_manager.sv`: 8x128-bit isolated slots, 4x32-bit staging provisioning, lock/in-use protection, invalidation/zeroize, `key_epoch_o`/`rekey_pulse_o`) and testbench (`tb/security/tb_key_manager.sv`: `31/31` pass in `iverilog`/`vvp`).
- [x] **Day 19:** Implement `key_access_controller` RTL (`rtl/key_manager/key_access_controller.sv`: snapshot authorization FSM, `hw_auth_valid_i`/`priv_level_i`/`requester_id_i` policy, crypto/nonce gating, sticky denial events) and testbench (`tb/security/tb_key_access_controller.sv`: `33/33` pass in `iverilog`/`vvp`).
- [x] **Day 20:** Integrate `key_access_controller`, `key_manager`, `nonce_manager`, and the Ascon-AEAD128 pipeline in `rtl/integration/secure_subsystem_top.sv` and verify end-to-end (`tb/security/tb_secure_subsystem_integration.sv`: `34/34` pass; `778/778` across Days 7–20 in `iverilog`/`vvp`).
- [x] **Day 21:** Week 3 milestone: system-level security & adversarial verification of `secure_subsystem_top.sv` (`tb/security/tb_secure_subsystem_security.sv`: `23/23` pass; `801/801` across `15` Ascon/security testbenches; `F-21-01` fixed).

---

## Week 4: Runtime Security Monitor and Attack Detection
- [x] **Day 22:** Security hardening & remediation (`F-22-01` stale auth/tag clear, `F-22-02` `sub_clear_q` datapath wipe, `F-22-03` pending-invalidation load guard; `tb/security/tb_secure_subsystem_hardening.sv`: `17/17` pass; `818/818` across `16` testbenches).
- [x] **Day 23:** Audit remediation (`AUD-06`, `AUD-07`) & automated verification infrastructure (`scripts/run_regression.ps1`, `37/37` TBs pass, `docs/verification_framework.md`, `docs/requirements_verification_matrix.md`).
- [x] **Day 24:** RV32I processor & security subsystem MMIO integration (`bus_interconnect.sv` Slave 5 `0x2000_4000`, `security_mmio_wrapper.sv`, `rv32i_soc_top.sv`, `tb_rv32i_security_interface.sv`: `17/17` pass; full regression `38/38` TBs pass).
- [x] **Day 25:** End-to-end hardware–software validation of RV32I security subsystem (NIST SP 800-232 KAT #545, tamper/nonce/AD/CT rejection, 32B round-trip, mid-op reset, inline invariants; `tb_day25_end_to_end_security.sv`: `21/21` pass; full regression `39/39` TBs pass).
- [x] **Day 26:** System-level performance characterization & optimization (`tb_day26_system_performance.sv`: `6/6` pass; 4-entry input FIFO in `security_mmio_wrapper.sv` reduced 64B/128B encrypt accel latency by `16` cycles; full regression `40/40` TBs pass).
- [x] **Day 27:** Hardware fault injection, reliability, and recovery verification (`tb_day27_fault_injection.sv`: `13/13` pass covering reset, interface, KAT #545 tamper, illegal FSM `fsm_q=4'd15`, and `shadow_ctr_q` corruption; hardened `SOFT_RST` busy guard in `security_mmio_wrapper.sv`; full regression `41/41` TBs pass).
- [x] **Day 28:** Formal verification & security property validation (`formal/config/*.sby`, `formal/properties/*`, `formal/harnesses/*` for `F-001`..`F-014`; `sby`/`yosys` not installed so formal proofs `NOT RUN`; simulation assertion cross-validation `tb_day28_formal_sim_crossval`: `5/5` pass; full regression `42/42` TBs pass).

---

## Week 5: Fault Detection, Recovery, Assertions, and Verification
- [x] **Day 29:** Reusable fault-injection environment & hardware security fault analysis (`tb/fault_injection/`, `tb_fault_injection_top`: `10/10` harness checks, VCD `sim_out/day29_fault_injection.vcd`; honest `UNDETECTED` findings `FI-002`/`FI-006` and `NOT_SUPPORTED` `FI-009`/`FI-010` documented for Day 30; full regression `43/43` TBs pass).
- [ ] **Day 30:** Implement autonomous hardware countermeasures: crypto halt, immediate key/state zeroization, and safe core stall/trap/reset.
- [ ] **Day 31:** Implement fault-injection testbenches (`tb/security/`) injecting bit-flips and state corruptions during active Ascon encryption.
- [ ] **Day 32:** Write protocol, pipeline, and security invariant assertions in `assertions/` (e.g., no key leakage, no nonce reuse, zeroize-on-fault).
- [ ] **Day 33:** Run assertion-guided simulation and close coverage gaps on fault-recovery transitions.
- [ ] **Day 34:** Develop bare-metal C/assembly security driver & self-test programs in `software/`.
- [ ] **Day 35:** Week 5 milestone: complete security subsystem unit + fault-injection + assertion verification.

---

## Week 6: SoC Integration, End-to-End Verification, Synthesis, Timing, and Final Documentation
- [ ] **Day 36:** Integrate all security modules with the baseline RV32I SoC in `rtl/integration/`.
- [ ] **Day 37:** Run end-to-end SoC simulations (`tb/integration/`) executing baseline RV32I programs alongside hardware-accelerated Ascon AEAD operations.
- [ ] **Day 38:** Run full SoC-level attack and fault-injection scenarios; verify core recovery and zeroization end-to-end.
- [ ] **Day 39:** Execute full regression suite across `processor`, `ascon`, `security`, and `integration` testbenches.
- [ ] **Day 40:** Perform synthesis, resource utilization, and static timing analysis (documenting critical paths and area overhead).
- [ ] **Day 41:** Compile final verification, security, and synthesis reports in `reports/`.
- [ ] **Day 42:** Final repository audit, update `README.md` and `docs/`, and tag the release.
