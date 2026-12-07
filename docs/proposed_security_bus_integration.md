# Proposed Security Peripheral Bus Integration (`PROPOSED`)

> [!IMPORTANT]
> This document specifies how the planned Week 2–6 security subsystem will attach to the existing `bus_interconnect` and `rv32i_soc_top`. **No security RTL has been implemented yet.**

---

## 1. Bus Compatibility & Extensibility
Inspection of `rtl/bus/bus_interconnect.sv` confirms the existing SoC uses a clean **1-master, 5-slave synchronous `req`/`ready`/`error` bus** with 4 KiB peripheral apertures:
- Slave 0 (`0x1000_0000 – 0x1000_FFFF`): `data_memory`
- Slave 1 (`0x2000_0000 – 0x2000_0FFF`): `uart_controller`
- Slave 2 (`0x2000_1000 – 0x2000_1FFF`): `spi_master`
- Slave 3 (`0x2000_2000 – 0x2000_2FFF`): `timer`
- Slave 4 (`0x2000_3000 – 0x2000_3FFF`): `interrupt_controller`

`bus_interconnect` can directly support a **Slave 5** (`s5_*`) for the unified Security Subsystem without changing the CPU's `load_store_unit` interface.

---

## 2. Required Interface Signals (Slave 5 Port)
Matching Slaves 0–4 in `bus_interconnect.sv`:
- **Inputs to Security MMIO:** `clk_i`, `rst_ni`, `s5_req_i`, `s5_we_i`, `s5_addr_i[31:0]`, `s5_wdata_i[31:0]`, `s5_be_i[3:0]`
- **Outputs from Security MMIO:** `s5_ready_o`, `s5_rdata_o[31:0]`, `s5_error_o`
- **Sideband Outputs:** `sec_irq_o` (to `interrupt_controller` or dedicated alert line), `sec_halt_o` / `sec_reset_req_o` (to `cpu_core` / `fault_detector`)

---

## 3. Address Decoding Changes
- **Candidate Aperture:** `0x2000_4000 – 0x2000_4FFF` (4 KiB, `m_addr_i[31:12] == 20'h20004`) — contiguous with Slaves 1–4 and currently unmapped (returns `error=1` in baseline). *(Final base address to be locked in Week 1 Day 6–7).*
- **Changes in `bus_interconnect.sv`:**
  1. Add `sel_sec` decode (`m_addr_i[31:12] == 20'h20004`).
  2. Broadcast `s5_addr_o`, `s5_we_o`, `s5_wdata_o`, `s5_be_o` and drive `s5_req_o = m_req_i && sel_sec`.
  3. Add `else if (sel_sec)` branch in the response multiplexer.

---

## 4. Read/Write Transaction Handling
- **Control/Status Registers:** 1-cycle synchronous `s5_ready_o` response (identical to `timer` and `interrupt_controller`).
- **Multi-Cycle Crypto / Fault States:** If a register access requires wait states, holding `s5_ready_o = 0` automatically asserts `lsu_busy` in `cpu_core`, freezing the pipeline safely.
- **Security Error Responses:** Reading write-only key registers or writing locked/invalid offsets asserts `s5_ready_o = 1` and `s5_error_o = 1` with `s5_rdata_o = 32'h0`.

---

## 5. Interrupt & Reset Integration
- **Interrupts:** `interrupt_controller` currently handles 4 channels (`0=UART`, `1=SPI`, `2=Timer`, `3=External`). In `rv32i_soc_top`, `sec_irq_o` can either be OR-ed into an alert/external channel or `interrupt_controller` can be expanded to 5 channels (`[4:0]`) in Week 6.
- **Reset & Zeroization:** `rst_ni` synchronously resets all security FSMs and clears volatile registers; `fault_detector` can assert an internal `sec_zeroize` pulse independently of `rst_ni` to wipe keys/Ascon state on tamper.

---

## 6. Software-Visible Register Access (Planned Sub-Blocks)
Within the 4 KiB Slave 5 aperture (`addr_i[11:0]`):
- **Ascon-AEAD128:** Control, Status, Key/Nonce/AD/Data input & output, Tag output/verify.
- **Nonce Manager:** Nonce status, monotonic counter/exhaustion flags, nonce-request/lock.
- **Key Manager:** Write-only key slot load, lock, zeroize trigger, key-valid status (no key readback).
- **Security Monitor & Fault Controller:** Alert status, severity, fault flags, W1C acknowledge (where permitted).
