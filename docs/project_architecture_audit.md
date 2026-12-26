# Project Architecture Audit — SecureCore-RV32I (Day 1–Day 22)

**Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I  
**Audited Revision:** `main` @ `3ad1a86`

---

## 1. Actual Implemented Architecture Overview
SecureCore-RV32I currently consists of **two unbridged hardware islands** plus **unimplemented future subsystems**:

```mermaid
flowchart TD
    subgraph "Island 1: Baseline RV32I SoC (Verified)"
        CPU["cpu_core (5-stage RV32I, no M/S/U CSRs)"] --> BUS["bus_interconnect (1-master, 5-slave)"]
        BUS --> IMEM["instruction_memory (64 KiB)"]
        BUS --> DMEM["data_memory (64 KiB)"]
        BUS --> UART["uart_controller"]
        BUS --> SPI["spi_master"]
        BUS --> TMR["timer"]
        BUS --> INTC["interrupt_controller"]
    end

    subgraph "Island 2: Security Subsystem (Verified Standalone)"
        KAC["key_access_controller"] --> KM["key_manager (8x128b)"]
        KM --> NM["nonce_manager (8x64b + shadow)"]
        KM --> ASCON["Ascon-AEAD128 Pipeline (9 modules)"]
        NM --> ASCON
        TOP["secure_subsystem_top"] --> KAC
        TOP --> NM
        TOP --> ASCON
    end

    subgraph "Unimplemented Subsystems (Week 4-6)"
        SM["security_monitor (.gitkeep)"]
        FD["fault_detector (.gitkeep)"]
        MMIO["Slave 5 MMIO Wrapper (NOT IMPLEMENTED)"]
    end

    BUS -. "Planned Slave 5" .-> MMIO
    MMIO -.-> TOP
    TOP -. "Event telemetry" .-> SM
    SM -.-> FD
```

---

## 2. Module Inventory & Integration Status

| Domain | Module(s) | File Path(s) | Integration Status | Verification Status |
|---|---|---|---|---|
| **RV32I Core** | `cpu_core` + 12 submodules | `rtl/riscv_core/*.sv` | Integrated in `rv32i_soc_top` | **Verified** (`14` unit + system TBs) |
| **Memory & Bus** | `instruction_memory`, `data_memory`, `bus_interconnect` | `rtl/memory/*.sv`, `rtl/bus/bus_interconnect.sv` | Integrated in `rv32i_soc_top` | **Verified** (`3` unit + `2` system TBs) |
| **Peripherals** | `uart_controller`, `spi_master`, `timer`, `interrupt_controller` | `rtl/peripherals/*.sv` | Integrated in `rv32i_soc_top` | **Verified** (`4` unit + `2` system TBs) |
| **Ascon-AEAD128** | `ascon_state`, `ascon_round`, `ascon_permutation`, `ascon_init`, `ascon_ad`, `ascon_encrypt`, `ascon_decrypt`, `ascon_finalize`, `ascon_tag_verify`, `ascon_plaintext_guard`, `ascon_auth_controller` | `rtl/ascon/*.sv` | Integrated in `secure_subsystem_top` | **Verified** (`9` TBs, `621/621` checks, incl. `15` official NIST SP 800-232 KATs) |
| **Nonce Manager** | `nonce_manager` | `rtl/nonce_manager/nonce_manager.sv` | Integrated in `secure_subsystem_top` | **Verified** (`2` TBs, `59/59` checks) |
| **Key Manager** | `key_manager`, `key_access_controller` | `rtl/key_manager/*.sv` | Integrated in `secure_subsystem_top` | **Verified** (`2` TBs, `64/64` checks) |
| **Security Top** | `secure_subsystem_top` | `rtl/integration/secure_subsystem_top.sv` | Standalone top (not on SoC bus yet) | **Verified** (`3` TBs, `74/74` checks) |
| **Monitor / Fault** | `security_monitor`, `fault_detector` | `rtl/security_monitor/.gitkeep`, `rtl/fault_detector/.gitkeep` | **Not Implemented** | **Not Applicable** |
| **Assertions** | SVA bind/property files | `assertions/.gitkeep` | **Not Implemented** | **Not Applicable** |

---

## 3. Missing Connections & Architectural Weaknesses
1. **No SoC-to-Security Bridge:** `rv32i_soc_top.sv` (`bus_interconnect.sv`) has 5 slaves and does **not** yet instantiate `secure_subsystem_top.sv` or implement the Day 4 MMIO register map (`0x2000_4000`).
2. **No Hardware Privilege Modes in `cpu_core.sv`:** Baseline RV32I lacks `M/S/U` modes and CSRs; `key_access_controller` relies on external `hw_auth_valid_i`/`priv_level_i` inputs.
3. **Quarantine Depth Limit (`128 B`):** `ascon_decrypt`, `ascon_plaintext_guard`, and `secure_subsystem_top` buffer at most `DEPTH=8` 128-bit beats (`128 B`) before asserting `overflow_o`.
4. **IRQ Disconnect:** `interrupt_controller.sv` exists in `rv32i_soc_top`, but `cpu_core.sv` has no `irq_i` input port in the baseline design.
5. **Unwired Event Telemetry:** `secure_subsystem_top` exposes `sec_event_o`, `nonce_sec_fault_o`, and `sec_error_o`, but `security_monitor` and `fault_detector` do not yet exist to consume them.
