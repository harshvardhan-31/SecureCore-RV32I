# Six-Week Development Roadmap — SecureCore-RV32I

This roadmap covers all 42 days across six structured engineering phases. Only completed days/tasks are checked; future tasks remain unchecked.

---

## Week 1: Existing SoC Analysis and Architecture
- [x] **Day 1:** Inspect development environment, initialize `SecureCore-RV32I` repository, verify Git remote, create directory structure, and document baseline templates & proposed security architecture.
- [x] **Day 2:** Import/inspect reference RV32I SoC RTL from `RV32I-RISC-V-SoC-Design-and-Verification`, catalog all core/memory/bus/peripheral modules, and complete detailed 5-stage pipeline, control, hazard, and forwarding analysis (`docs/day2_pipeline_analysis.md`).
- [x] **Day 3:** Analyze instruction/data memory, `bus_interconnect`, read/write transactions, arbitration, and peripheral MMIO (`uart_controller`, `spi_master`, `timer`, `interrupt_controller`); document security integration points and proposed Slave 5 bus interface (`docs/day3_memory_bus_analysis.md`).
- [x] **Day 4:** **Security Peripheral Register Design** — *Learning:* Memory-mapped register architecture, peripheral access permissions, register offsets, hardware/software interface design, cryptographic accelerator control interface. *Implementation/Documentation:* Complete security register map, bit-field specification, access permissions, reset/error behavior, and software programming sequences (`docs/day4_security_register_map.md`, `docs/security_register_access_policy.md`, `docs/security_peripheral_software_interface.md`).
- [ ] **Day 5:** Run full baseline unit & system testbench suite (`tb_cpu_core`, `tb_cpu_forwarding`, `tb_hazard_integration`, `tb_soc_bus_integration`, peripheral unit tests) and complete baseline verification sign-off (`reports/baseline_verification.md`).
- [ ] **Day 6:** Define Security MMIO register map, bus integration strategy, and pipeline telemetry tap points.
- [ ] **Day 7:** Week 1 architecture review, finalize interface specifications in `docs/system_architecture.md`, and freeze baseline integration plan.

---

## Week 2: Ascon-AEAD128 Cryptographic Accelerator (NIST SP 800-232)
- [ ] **Day 8:** Study NIST SP 800-232 Ascon-AEAD128 specification (IV, padding, permutation $p^a$/$p^b$, round constants) and design RTL architecture.
- [ ] **Day 9:** Implement Ascon permutation round (`p_round`) with constant addition, substitution layer (S-box), and linear diffusion layer.
- [ ] **Day 10:** Implement Ascon-AEAD128 control FSM (Initialization, Associated Data, Plaintext/Ciphertext, Finalization, Tag verification).
- [ ] **Day 11:** Build standalone Ascon testbench (`tb/ascon/`) and generate NIST SP 800-232 Known Answer Test (KAT) vectors using Python.
- [ ] **Day 12:** Verify encryption, decryption, and tag authentication against NIST SP 800-232 test vectors; debug edge cases (empty AD, empty plaintext, partial blocks).
- [ ] **Day 13:** Design and implement the Ascon MMIO wrapper and CSR/register interface for bus attachment.
- [ ] **Day 14:** Week 2 verification milestone: run full Ascon unit regression and document throughput, latency, and cycle counts.

---

## Week 3: Intelligent Nonce Management and Key Management
- [ ] **Day 15:** Define threat model and hardware requirements for the Intelligent Nonce Manager and Cryptographic Key Manager.
- [ ] **Day 16:** Implement `nonce_manager` RTL: monotonic/deterministic 128-bit nonce generation, session tracking, and reuse-prevention lock.
- [ ] **Day 17:** Implement nonce exhaustion warning, wrap-around lockout, and hardware-enforced nonce-freshness handshake with the Ascon core.
- [ ] **Day 18:** Implement `key_manager` RTL: hardware-isolated key storage, write-once/lockable key slots, and zeroization interface.
- [ ] **Day 19:** Connect `key_manager` and `nonce_manager` directly to Ascon internal ports (bypassing readable MMIO paths for secret keys).
- [ ] **Day 20:** Develop negative security testbenches (`tb/security/`) attempting nonce reuse, unauthorized key readback, and post-lock key modification.
- [ ] **Day 21:** Week 3 milestone: verify nonce/key isolation invariants and document security guarantees.

---

## Week 4: Runtime Security Monitor and Attack Detection
- [ ] **Day 22:** Design Runtime Security Monitor (`security_monitor`) telemetry bus: pipeline PC/instruction/stall taps, bus access violations, and crypto alerts.
- [ ] **Day 23:** Implement illegal MMIO access detection and unauthorized security-register write/read traps.
- [ ] **Day 24:** Implement control-flow anomaly and unexpected execution state monitors (e.g., invalid PC alignment, unexpected privilege/region jumps).
- [ ] **Day 25:** Implement cryptographic anomaly monitoring (nonce-reuse attempt alerts, premature crypto abort detection, key-lock violation flags).
- [ ] **Day 26:** Design alert severity classification, sticky security status registers, and interrupt/trap signaling to the RV32I core.
- [ ] **Day 27:** Write attack-simulation testbenches (simulating illegal MMIO probes, nonce-reuse attacks, and control-flow corruption).
- [ ] **Day 28:** Week 4 milestone: verify runtime detection latency and false-positive-free normal execution.

---

## Week 5: Fault Detection, Recovery, Assertions, and Verification
- [ ] **Day 29:** Design Fault Detection & Recovery Controller (`fault_detector`) covering FSM illegal-state detection and redundant/parity checks.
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
