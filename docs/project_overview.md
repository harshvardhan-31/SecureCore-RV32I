# Project Overview — SecureCore-RV32I

## 1. Project Title
**Design and Verification of an Attack-Aware Self-Protecting RV32I RISC-V Processor with Cryptographic Acceleration, Intelligent Nonce Management and Runtime Security Verification.**

## 2. Repository Information
- **Active Project Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I
- **Baseline Reference Repository:** https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification
- **Current Phase:** Day 1 — Existing SoC Exploration & Project Initialization

> [!NOTE]
> `SecureCore-RV32I` is an independent, new repository. All new RTL, verification environments, assertions, reports, and documentation are developed here without modifying the baseline reference repository.

## 3. Motivation
Embedded RISC-V processors deployed in IoT, edge computing, and security-sensitive systems face threats beyond functional bugs:
1. **Cryptographic Overhead:** Software-only authenticated encryption is slow and vulnerable to timing side-channels on a simple 32-bit in-order core.
2. **Nonce Reuse & Key Mismanagement:** AEAD schemes such as Ascon-AEAD128 suffer catastrophic confidentiality and integrity loss if a nonce is ever reused under the same key. Relying solely on software to guarantee nonce uniqueness is error-prone under resets, interrupts, or fault injection.
3. **Fault Injection & Control-Flow Attacks:** Clock/voltage glitching or memory corruption can hijack control flow, skip security checks, or corrupt cryptographic state.
4. **Lack of Runtime Self-Protection:** Traditional baseline SoCs lack hardware-enforced runtime monitoring, anomaly detection, and autonomous recovery.

## 4. Core Objectives
1. **Baseline Understanding:** Thoroughly document and verify the baseline 5-stage RV32I SoC architecture from `RV32I-RISC-V-SoC-Design-and-Verification`.
2. **NIST SP 800-232 Ascon-AEAD128 Accelerator (`PROPOSED`):** Design a hardware cryptographic accelerator implementing the standardized NIST SP 800-232 Ascon-AEAD128 algorithm with an MMIO interface.
3. **Intelligent Nonce Manager (`PROPOSED`):** Hardware-enforced monotonic/deterministic nonce generation, reuse prevention, and lock-out on exhaustion or tampering.
4. **Cryptographic Key Manager (`PROPOSED`):** Hardware-isolated key storage and controlled key provisioning so plaintext keys are shielded from unauthorized bus reads.
5. **Runtime Security Monitor (`PROPOSED`):** Continuous observation of pipeline/bus/crypto telemetry for anomalous behavior (e.g., illegal MMIO access, nonce-reuse attempts, unexpected control-flow jumps).
6. **Fault Detection & Recovery (`PROPOSED`):** Hardware fault detection triggers paired with a recovery controller capable of halting/isolating crypto operations, zeroizing sensitive state, or resetting the core safely.
7. **Formal & Simulation Verification (`PROPOSED`):** Comprehensive SystemVerilog/Verilog testbenches, SVA-style/concurrent assertions, negative security tests, and end-to-end SoC verification.

## 5. Directory Purpose Summary
| Directory | Purpose |
| :--- | :--- |
| `docs/` | Architecture specifications, Day 1 analysis, design decisions, and the 6-week roadmap. |
| `rtl/riscv_core/`, `memory/`, `bus/`, `peripherals/` | Baseline RV32I SoC RTL (to be imported and analyzed from the reference repo). |
| `rtl/ascon/` | Proposed NIST SP 800-232 Ascon-AEAD128 hardware accelerator. |
| `rtl/nonce_manager/` | Proposed hardware nonce generation and reuse-prevention unit. |
| `rtl/key_manager/` | Proposed key storage, isolation, and zeroization controller. |
| `rtl/security_monitor/` | Proposed runtime telemetry and attack-detection engine. |
| `rtl/fault_detector/` | Proposed fault detection and recovery controller. |
| `rtl/integration/` | Top-level SoC wrapper integrating core, bus, peripherals, and security subsystem. |
| `tb/` | Unit and SoC-level testbenches (`processor/`, `ascon/`, `security/`, `integration/`). |
| `assertions/` | Protocol, pipeline, and security invariant assertions. |
| `software/` | Bare-metal C/assembly test programs and security driver tests. |
| `simulation/` | Simulation scripts, filelists, and simulator configuration. |
| `reports/` | Verification, synthesis, and timing reports. |
