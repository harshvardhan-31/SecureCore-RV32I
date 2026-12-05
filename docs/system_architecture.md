# System Architecture — SecureCore-RV32I

> [!IMPORTANT]
> **Status Legend:**
> - `EXISTING` — Confirmed in inspected RTL.
> - `PROPOSED` — Planned future implementation (not yet implemented).
> - `UNKNOWN` — Baseline block not yet inspected locally (awaiting RTL from `RV32I-RISC-V-SoC-Design-and-Verification`).

## 1. Conceptual SoC & Security Subsystem Architecture

```mermaid
flowchart TB
    subgraph Baseline_SoC["Baseline RV32I SoC (Status: UNKNOWN - Pending RTL Inspection)"]
        CORE["RV32I 5-Stage Core\n(IF / ID / EX / MEM / WB)\n[UNKNOWN]"]
        IMEM["Instruction Memory\n[UNKNOWN]"]
        DMEM["Data Memory\n[UNKNOWN]"]
        BUS["System Bus / Crossbar\n[UNKNOWN]"]
        PERIPH["Existing Peripherals\n(UART / Timer / GPIO / etc.)\n[UNKNOWN]"]

        CORE <--> IMEM
        CORE <--> BUS
        BUS <--> DMEM
        BUS <--> PERIPH
    end

    subgraph Security_Subsystem["Planned Security Subsystem (Status: PROPOSED)"]
        SMMIO["Security MMIO Interface\n[PROPOSED]"]
        ASCON["Ascon-AEAD128 Accelerator\n(NIST SP 800-232)\n[PROPOSED]"]
        NONCE["Intelligent Nonce Manager\n[PROPOSED]"]
        KEYMGR["Cryptographic Key Manager\n[PROPOSED]"]
        SECMON["Runtime Security Monitor\n[PROPOSED]"]
        FAULT["Fault Detection & Recovery Controller\n[PROPOSED]"]

        BUS <--> SMMIO
        SMMIO <--> ASCON
        SMMIO <--> NONCE
        SMMIO <--> KEYMGR
        NONCE --> ASCON
        KEYMGR --> ASCON
        CORE -. "Pipeline / PC / Fault Telemetry" .-> SECMON
        SMMIO -. "Access & Violation Events" .-> SECMON
        NONCE -. "Reuse / Exhaustion Alerts" .-> SECMON
        SECMON --> FAULT
        FAULT -. "Halt / Zeroize / Reset" .-> ASCON
        FAULT -. "Zeroize Keys" .-> KEYMGR
        FAULT -. "Stall / Trap / Reset" .-> CORE
    end
```

## 2. Planned Security Components (PROPOSED)

1. **Ascon-AEAD128 Cryptographic Accelerator (`PROPOSED`)**
   - Implements the standardized **NIST SP 800-232** Ascon-AEAD128 specification (128-bit key, 128-bit nonce, 128-bit tag, 128-bit rate, 12-round initialization/finalization, 8-round intermediate permutation).
   - Supports authenticated encryption and decryption with associated data (AD).

2. **Intelligent Nonce Manager (`PROPOSED`)**
   - Hardware-enforced nonce generation and tracking to guarantee nonce uniqueness per key.
   - Blocks encryption requests and raises a security alert if software attempts nonce reuse or if the nonce counter approaches exhaustion.

3. **Cryptographic Key Manager (`PROPOSED`)**
   - Isolates secret keys from general-purpose memory and readable MMIO registers.
   - Feeds keys directly to the Ascon engine over dedicated internal wires and supports immediate hardware zeroization upon tamper/fault detection.

4. **Security MMIO Interface (`PROPOSED`)**
   - Memory-mapped control/status, data input/output, and interrupt/alert registers connecting the baseline bus to the security subsystem.
   - Exact base address and bus protocol will be finalized after inspecting the baseline bus/crossbar RTL.

5. **Runtime Security Monitor (`PROPOSED`)**
   - Observes CPU execution signals (e.g., PC progression, illegal states, privilege/access violations) and security subsystem events.
   - Classifies alerts by severity and triggers countermeasures.

6. **Fault Detection & Recovery Controller (`PROPOSED`)**
   - Detects hardware anomalies (e.g., FSM illegal state transitions, redundant check mismatches, unexpected crypto aborts).
   - Coordinates safe recovery: stalling/trapping the core, zeroizing keys/crypto state, and logging fault status.

## 3. Baseline Memory Map (Placeholder)
> [!NOTE]
> No baseline RTL is present in the workspace yet. Do not assume addresses or bus protocols until the reference RTL is inspected.

| Region | Base Address | End Address | Size | Target | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Instruction Memory | `TBD` | `TBD` | `TBD` | `UNKNOWN` | `NEEDS CONFIRMATION` |
| Data Memory | `TBD` | `TBD` | `TBD` | `UNKNOWN` | `NEEDS CONFIRMATION` |
| Existing Peripherals | `TBD` | `TBD` | `TBD` | `UNKNOWN` | `NEEDS CONFIRMATION` |
| Security MMIO Subsystem | `TBD` | `TBD` | `TBD` | `PROPOSED` | `PROPOSED` |
