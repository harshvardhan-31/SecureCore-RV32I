# Day 3 — Memory & Bus Security Integration Points (`PROPOSED`)

> [!IMPORTANT]
> All items below are **future design proposals** based on the verified baseline RTL. The existing `bus_interconnect`, `instruction_memory`, and `data_memory` do **not** provide hardware security isolation on their own.

---

## A. Protected Memory Access
- **Existing RTL Module:** `data_memory`, `instruction_memory`, `bus_interconnect`
- **Relevant Signals:** `imem_req_o`, `imem_addr_o`, `imem_error_i`, `dmem_req_o`, `dmem_addr_o`, `dmem_we_o`, `m_error_o`
- **Proposed Security Functionality:** Monitor `dmem_addr_o` and `imem_addr_o` for out-of-bounds, unmapped, or protected-region accesses (e.g., writes to reserved key/secure buffers or fetches outside IMEM).
- **Required Modifications:** Tap `m_req_i`, `m_addr_i`, `m_we_i`, `m_error_o`, and `imem_error_i` into `security_monitor`.
- **Potential Hardware Overhead:** Low (combinational range comparators + sticky alert flip-flops).
- **Verification Requirements:** Negative tests issuing unmapped/misaligned/unauthorized reads & writes and verifying `security_monitor` flags the event.

## B. Peripheral Access Monitoring
- **Existing RTL Module:** `bus_interconnect`, `uart_controller`, `spi_master`, `timer`, `interrupt_controller`
- **Relevant Signals:** `s1_req_o`..`s4_req_o`, `s*_we_o`, `s*_addr_o`, `s*_error_i`
- **Proposed Security Functionality:** Observe peripheral MMIO accesses, detect repeated error-inducing probes (e.g., disabled UART TX writes, WO register reads, unmapped peripheral offsets), and log suspicious peripheral activity.
- **Required Modifications:** Route slave select/error pulses (`sel_*`, `s*_error_i`) to `security_monitor`.
- **Potential Hardware Overhead:** Very low (few gates per slave).
- **Verification Requirements:** Confirm normal UART/SPI/Timer/INTC driver traffic produces zero false positives.

## C. Security Peripheral Integration
- **Existing RTL Module:** `bus_interconnect`, `rv32i_soc_top`
- **Relevant Signals:** `m_req_i`, `m_addr_i`, `m_we_i`, `m_wdata_i`, `m_be_i`, `m_ready_o`, `m_rdata_o`, `m_error_o`
- **Proposed Security Functionality:** Attach the Ascon-AEAD128 accelerator, Nonce Manager, Key Manager, Security Monitor, and Fault Controller as a unified **Slave 5** MMIO subsystem.
- **Required Modifications:** Extend `bus_interconnect` from 5 slaves to 6 slaves and wire `s5_*` in `rv32i_soc_top`.
- **Potential Hardware Overhead:** Moderate (1 additional 20-bit address comparator + 6-to-1 response mux).
- **Verification Requirements:** Unit test `tb_bus_interconnect` updated for Slave 5 decode + existing Slaves 0–4 regression.

## D. Address Access Control
- **Existing RTL Module:** `bus_interconnect`, `load_store_unit`
- **Relevant Signals:** `sel_*`, `m_addr_i`, `m_we_i`, `m_error_o`
- **Proposed Security Functionality:** Gate writes/reads to sensitive Security MMIO registers (e.g., key-lock / nonce-lock / fault-clear) when the subsystem is in a locked or faulted state, returning `s5_error_o = 1`.
- **Required Modifications:** Implement lock/state-aware gating inside the Security MMIO wrapper (Slave 5).
- **Potential Hardware Overhead:** Low (state-gated MMIO decode).
- **Verification Requirements:** Negative tests attempting key readback or locked-register overwrite.

## E. Bus Transaction Monitoring
- **Existing RTL Module:** `bus_interconnect`, `load_store_unit`
- **Relevant Signals:** `m_req_i`, `m_ready_o`, `m_error_o`, `lsu_busy`
- **Proposed Security Functionality:** Detect hung bus transactions (watchdog timeout if `lsu_busy` stays high beyond a threshold) or unexpected bus error bursts.
- **Required Modifications:** Cycle counter in `security_monitor` observing `dmem_req_o && !dmem_ready_i`.
- **Potential Hardware Overhead:** Low (16-bit saturating timeout counter).
- **Verification Requirements:** Fault-injection test holding `ready=0` to verify timeout detection.

## F. Data Integrity Monitoring
- **Existing RTL Module:** `load_store_unit`, `data_memory`, `ex_mem_reg`
- **Relevant Signals:** `dmem_wdata_o`, `dmem_rdata_i`, `dmem_be_o`
- **Proposed Security Functionality:** Optional parity/integrity checks on sensitive data paths or Ascon AD/plaintext/tag transfers over MMIO.
- **Required Modifications:** Add integrity/tag verification status registers in the Ascon/Security MMIO wrapper.
- **Potential Hardware Overhead:** Low–Moderate depending on parity vs. hardware tag checks.
- **Verification Requirements:** Corrupted ciphertext/tag tests verifying Ascon authentication failure and `security_monitor` alert.
