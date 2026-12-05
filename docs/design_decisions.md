# Design Decisions Log — SecureCore-RV32I

This document records architectural and verification decisions made throughout the six-week project, along with their rationale and constraints.

## Day 1 Decisions

### DD-001: Clean Separation Between Baseline and SecureCore Repositories
- **Decision:** Keep `SecureCore-RV32I` as a completely separate repository from `RV32I-RISC-V-SoC-Design-and-Verification`.
- **Rationale:** Preserves the baseline project untouched as a known-good reference while allowing clean version history, modular security additions, and independent verification in `SecureCore-RV32I`.

### DD-002: Baseline-First Analysis Before Security RTL
- **Decision:** Do not write cryptographic or security RTL on Day 1. First inspect and document the baseline RV32I core, pipeline, memory, bus, peripherals, and testbench.
- **Rationale:** The security MMIO interface, pipeline telemetry taps, and fault-recovery hooks depend directly on the exact bus protocol, address map, and pipeline control signals of the baseline SoC.

### DD-003: Standardized Ascon-AEAD128 (NIST SP 800-232)
- **Decision:** Target the finalized **NIST SP 800-232** Ascon-AEAD128 standard rather than earlier NIST competition drafts.
- **Rationale:** Ensures alignment with the official standard (including exact IV constants, padding rules, and permutation round counts) and enables validation against official NIST SP 800-232 test vectors.

### DD-004: Primary Open-Source Simulation Toolchain
- **Decision:** Use **Icarus Verilog (`iverilog` / `vvp`)** and **GTKWave** (verified installed on this machine) as the baseline simulation and waveform inspection toolchain, alongside Python for test vector generation and regression automation.
- **Rationale:** `iverilog`, `vvp`, `gtkwave`, and `python` are already installed and available in the development environment. If SystemVerilog assertions (SVA) or synthesis tools (`verilator`, `yosys`) are added later, they will be documented as toolchain extensions.

### DD-005: Strict Evidence-Based Module Tracking
- **Decision:** Every baseline RTL module will be tracked with explicit verification status (`VERIFIED IN RTL`, `FOUND BUT NOT ANALYZED`, `NOT FOUND`, `NEEDS CONFIRMATION`) and never inferred from memory.
- **Rationale:** Prevents architectural mismatches when integrating the bus, hazard logic, and security monitor.
