# SecureCore-RV32I

**Design and Verification of an Attack-Aware Self-Protecting RV32I RISC-V Processor with Cryptographic Acceleration, Intelligent Nonce Management and Runtime Security Verification.**

> **Project Status:** **Current phase: Day 1 — Existing SoC Exploration**  
> This project is actively under development. Security modules, RTL, and verification suites described below are planned additions unless explicitly marked as verified.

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
- Target architecture: 5-stage pipelined RV32I processor (`IF`, `ID`, `EX`, `MEM`, `WB`) with hazard detection, forwarding, memory, bus interconnect, and peripherals.
- **Current Inspection Status:** Baseline RTL has not yet been imported into `SecureCore-RV32I`; module-level verification is tracked in [day1_soc_analysis.md](docs/day1_soc_analysis.md).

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
├── software/
├── simulation/
└── reports/
```

## Six-Week Development Roadmap
1. **Week 1:** Existing SoC analysis and architecture
2. **Week 2:** Ascon-AEAD128 cryptographic accelerator (NIST SP 800-232)
3. **Week 3:** Intelligent nonce management and key management
4. **Week 4:** Runtime security monitor and attack detection
5. **Week 5:** Fault detection, recovery, assertions, and verification
6. **Week 6:** SoC integration, end-to-end verification, synthesis, timing analysis, and final documentation

Full daily breakdown: [six_week_roadmap.md](docs/six_week_roadmap.md).

## Verification Strategy
- **Baseline Regression:** Verify unmodified RV32I core functionality before adding security hardware.
- **Cryptographic KATs:** Validate Ascon-AEAD128 against official NIST SP 800-232 test vectors.
- **Negative Security & Fault Injection:** Test nonce-reuse attempts, unauthorized key reads, illegal MMIO accesses, and active fault injection.
- **Assertions & End-to-End SoC Tests:** Enforce hardware security invariants and run integrated bare-metal workloads.

## Current Development Status
- **Phase:** Day 1 — Existing SoC Exploration
- **Completed:** Repository initialization, directory structure, Day 1 analysis templates, conceptual architecture, and 6-week roadmap.
- **Next:** Import and inspect the reference RV32I SoC RTL and run the baseline simulation.
