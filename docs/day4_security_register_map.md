# Day 4 — Security Peripheral Register Map and MMIO Interface Design

## 1. Day 4 Objective
Define the complete software-visible Memory-Mapped I/O (MMIO) register architecture for the proposed `SecureCore-RV32I` security subsystem (Ascon-AEAD128 accelerator, Intelligent Nonce Manager, Cryptographic Key Manager, Runtime Security Monitor, Fault Detection & Recovery Controller, and Security Interrupts), grounded in the verified Day 1–3 RV32I SoC bus and peripheral RTL.

> [!IMPORTANT]
> All registers, bit-fields, and bus behaviors specified in this document for the security subsystem are **PROPOSED** specifications for Weeks 2–6 RTL implementation. Existing baseline SoC facts are explicitly labeled `VERIFIED IN RTL`.

---

## 2. Previous Architecture Summary (Days 1–3)
- **Processor (`cpu_core`):** 5-stage in-order RV32I core (`IF/ID/EX/MEM/WB`), 32-bit addresses, 32-bit data words, EX-stage branch/jump resolution, `lsu_busy` whole-pipeline freeze on bus wait states.
- **Memory (`VERIFIED IN RTL`):** Harvard split — 64 KiB `instruction_memory` (`0x0000_0000 – 0x0000_FFFF`) on dedicated fetch port; 64 KiB `data_memory` (`0x1000_0000 – 0x1000_FFFF`) as Bus Slave 0.
- **Existing Peripherals (`VERIFIED IN RTL`):** `uart_controller` (`0x2000_0000`), `spi_master` (`0x2000_1000`), `timer` (`0x2000_2000`), `interrupt_controller` (`0x2000_3000`).
- **Provisional Security Base (`SECURITY_BASE`):** `0x2000_4000 – 0x2000_4FFF` (4 KiB aperture, proposed **Slave 5** on `bus_interconnect`). Marked **provisional** until `bus_interconnect.sv` is extended in Week 6.

---

## 3. Actual Bus Interface Summary (`VERIFIED IN RTL`)
From `rtl/bus/bus_interconnect.sv` and `rtl/riscv_core/load_store_unit.sv`:
- **Protocol:** Custom synchronous `req` / `ready` / `error` single-master bus (not AXI/AHB/APB/Wishbone).
- **Word Alignment:** `load_store_unit` drives `dmem_addr_o = {addr_i[31:2], 2'b00}` and 4-bit byte enables `dmem_be_o[3:0]`.

| Signal | Direction (wrt Slave 5) | Width | Purpose | RTL Verified |
| :--- | :--- | :--- | :--- | :--- |
| `clk_i` | Input | 1 | System clock | Yes (`bus_interconnect.sv`) |
| `rst_ni` | Input | 1 | Synchronous active-low reset | Yes (`bus_interconnect.sv`) |
| `s5_req_o` (`req_i`) | Input | 1 | One-hot slave transaction request | Yes (`bus_interconnect.sv`) |
| `s5_we_o` (`we_i`) | Input | 1 | Write enable (`1` = SW/SH/SB, `0` = LW/LH/LB) | Yes (`bus_interconnect.sv`) |
| `s5_addr_o` (`addr_i`) | Input | 32 | Word-aligned 32-bit byte address (`addr_i[11:0]` = offset) | Yes (`load_store_unit.sv`) |
| `s5_wdata_o` (`wdata_i`) | Input | 32 | 32-bit write data | Yes (`bus_interconnect.sv`) |
| `s5_be_o` (`be_i`) | Input | 4 | Byte-lane enables (`4'b1111` for `SW`) | Yes (`load_store_unit.sv`) |
| `s5_ready_i` (`ready_o`) | Output | 1 | Completion strobe (`0` inserts `lsu_busy` wait states) | Yes (`bus_interconnect.sv`) |
| `s5_rdata_i` (`rdata_o`) | Output | 32 | 32-bit read data (`0` on error) | Yes (`bus_interconnect.sv`) |
| `s5_error_i` (`error_o`) | Output | 1 | Bus error response (unmapped/illegal/WO-read) | Yes (`bus_interconnect.sv`) |

### Memory-Mapped Peripheral Architecture
1. **Base + Offset:** Software computes `effective_addr = SECURITY_BASE + offset`. `bus_interconnect` decodes upper bits (`addr_i[31:12]`) to assert `s5_req_o`; the security peripheral decodes `addr_i[11:0]` to select a 32-bit register.
2. **LW / SW Execution:** `LW` sets `we_i=0`; the peripheral drives `rdata_o` and `ready_o=1`, which `LSU` writes back to `rd`. `SW` sets `we_i=1, be_i=4'b1111`; the peripheral latches `wdata_i` on `posedge clk_i` and pulses `ready_o=1`.
3. **Reserved Bits:** Read as `0`, writes ignored (RAZ/WI) to preserve forward compatibility.

```mermaid
flowchart LR
    CPU["cpu_core (LW / SW in MEM)"] -->|"dmem_addr = SECURITY_BASE + offset\ndmem_req, dmem_we, dmem_wdata, dmem_be"| BUS["bus_interconnect\n(Decode addr[31:12])"]
    BUS -->|"s5_req=1, addr[11:0]"| MMIO["Security MMIO Decoder\n(Proposed Slave 5)"]
    MMIO --> REG_A["Global / Crypto Regs"]
    MMIO --> REG_B["Key / Nonce Regs"]
    MMIO --> REG_C["Monitor / Fault / IRQ Regs"]
    MMIO -->|"s5_ready, s5_rdata, s5_error"| BUS
```

---

## 4. Register Map Overview (Groups A–G)
- **Group A (`0x000–0x00C`):** Global Control & Status
- **Group B (`0x010–0x038`):** Cryptographic Accelerator (NIST SP 800-232 Ascon-AEAD128)
- **Group C (`0x040–0x050`):** Cryptographic Key Management
- **Group D (`0x060–0x078`):** Intelligent Nonce Management
- **Group E (`0x080–0x090`):** Runtime Security Event Monitoring
- **Group F (`0x094–0x0A0`):** Fault Detection & Recovery
- **Group G (`0x0A4–0x0AC`):** Security Interrupt Management

---

## 5. Complete Register Offset Table (Provisional `SECURITY_BASE = 0x2000_4000`)

| Offset | Register Name | Width | Access | Reset Value | Group | Description |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| `0x000` | `SECURITY_CTRL` | 32 | RW | `0x0000_0001` | A | Global security enable, lock, and soft-reset |
| `0x004` | `SECURITY_STATUS` | 32 | RO | `0x0000_0001` | A | Global ready, faulted, locked, alert summary |
| `0x008` | `SECURITY_VERSION` | 32 | RO | `0x0001_0000` | A | Hardware IP version (`v1.0.0`) |
| `0x00C` | `SECURITY_CAPABILITY` | 32 | RO | `0x0000_003F` | A | Feature presence bitmask |
| `0x010` | `CRYPTO_CTRL` | 32 | RW/W1P | `0x0000_0000` | B | Start, abort/reset, mode, data-last, IRQ enable |
| `0x014` | `CRYPTO_STATUS` | 32 | RO | `0x0000_0001` | B | Ready, busy, done, auth_fail, error, in/out_valid |
| `0x018` | `CRYPTO_CONFIG` | 32 | RW | `0x0000_0000` | B | Decrypt/encrypt, AD enable, key_id/nonce bind |
| `0x01C` | `CRYPTO_AD_LEN` | 32 | RW | `0x0000_0000` | B | Associated Data length in bytes |
| `0x020` | `CRYPTO_DATA_LEN` | 32 | RW | `0x0000_0000` | B | Plaintext/Ciphertext length in bytes |
| `0x024` | `CRYPTO_DATA_IN` | 32 | WO | `0x0000_0000` | B | 32-bit input word port (AD / PT / CT) |
| `0x028` | `CRYPTO_DATA_OUT` | 32 | RO | `0x0000_0000` | B | 32-bit output word port (CT / PT) |
| `0x02C` | `CRYPTO_TAG_OUT0` | 32 | RO | `0x0000_0000` | B | Generated 128-bit Tag output `[31:0]` (Encrypt) |
| `0x030` | `CRYPTO_TAG_OUT1` | 32 | RO | `0x0000_0000` | B | Generated 128-bit Tag output `[63:32]` (Encrypt) |
| `0x034` | `CRYPTO_TAG_OUT2` | 32 | RO | `0x0000_0000` | B | Generated 128-bit Tag output `[95:64]` (Encrypt) |
| `0x038` | `CRYPTO_TAG_OUT3` | 32 | RO | `0x0000_0000` | B | Generated 128-bit Tag output `[127:96]` (Encrypt) |
| `0x040` | `KEY_ID` | 32 | RW | `0x0000_0000` | C | Active key slot selector (`[2:0]`) |
| `0x044` | `KEY_STATUS` | 32 | RO | `0x0000_0000` | C | Key valid, locked, zeroized, load_err |
| `0x048` | `KEY_LOAD_CTRL` | 32 | WO/RW | `0x0000_0000` | C | Commit key, lock slot, zeroize key |
| `0x04C` | `KEY_EPOCH` | 32 | RO | `0x0000_0000` | C | Monotonic key epoch counter |
| `0x050` | `KEY_PROVISION_DATA` | 32 | WO | `0x0000_0000` | C | Write-only 32-bit key word provisioning port |
| `0x060` | `NONCE_CTRL` | 32 | RW | `0x0000_0001` | D | Auto-bind on encrypt, rekey-reset, lock |
| `0x064` | `NONCE_STATUS` | 32 | RO | `0x0000_0000` | D | Valid, allocated, exhausted, overflow, err |
| `0x068` | `NONCE_REQ` | 32 | W1P | `0x0000_0000` | D | Write `1` to allocate fresh 128-bit nonce |
| `0x06C` | `NONCE_DATA0` | 32 | RO | `0x0000_0000` | D | Allocated encryption nonce `[31:0]` (HW-managed) |
| `0x070` | `NONCE_DATA1` | 32 | RO | `0x0000_0000` | D | Allocated encryption nonce `[63:32]` (HW-managed) |
| `0x074` | `NONCE_DATA2` | 32 | RO | `0x0000_0000` | D | Allocated encryption nonce `[95:64]` (HW-managed) |
| `0x078` | `NONCE_DATA3` | 32 | RO | `0x0000_0000` | D | Allocated encryption nonce `[127:96]` (HW-managed) |
| `0x0B0` | `RX_NONCE_DATA0` | 32 | WO | `0x0000_0000` | D | Decryption receive-nonce input `[31:0]` |
| `0x0B4` | `RX_NONCE_DATA1` | 32 | WO | `0x0000_0000` | D | Decryption receive-nonce input `[63:32]` |
| `0x0B8` | `RX_NONCE_DATA2` | 32 | WO | `0x0000_0000` | D | Decryption receive-nonce input `[95:64]` |
| `0x0BC` | `RX_NONCE_DATA3` | 32 | WO | `0x0000_0000` | D | Decryption receive-nonce input `[127:96]` |
| `0x0C0` | `CRYPTO_TAG_IN0` | 32 | WO | `0x0000_0000` | B | Expected 128-bit Tag input `[31:0]` (Decrypt) |
| `0x0C4` | `CRYPTO_TAG_IN1` | 32 | WO | `0x0000_0000` | B | Expected 128-bit Tag input `[63:32]` (Decrypt) |
| `0x0C8` | `CRYPTO_TAG_IN2` | 32 | WO | `0x0000_0000` | B | Expected 128-bit Tag input `[95:64]` (Decrypt) |
| `0x0CC` | `CRYPTO_TAG_IN3` | 32 | WO | `0x0000_0000` | B | Expected 128-bit Tag input `[127:96]` (Decrypt) |
| `0x080` | `SECURITY_EVENT_STATUS` | 32 | RO | `0x0000_0000` | E | Sticky security event flags |
| `0x084` | `SECURITY_EVENT_MASK` | 32 | RW | `0x0000_00FF` | E | Event mask (`1` = enabled) |
| `0x088` | `SECURITY_EVENT_CLEAR` | 32 | W1C | `0x0000_0000` | E | Write-1-to-clear event flags |
| `0x08C` | `SECURITY_EVENT_COUNT` | 32 | RO | `0x0000_0000` | E | Saturating counter of detected events |
| `0x090` | `SECURITY_LAST_EVENT` | 32 | RO | `0x0000_0000` | E | Last event code + severity |
| `0x094` | `FAULT_STATUS` | 32 | RO | `0x0000_0000` | F | Sticky fault flags + safe_state indicator |
| `0x098` | `FAULT_CTRL` | 32 | RW | `0x0000_0003` | F | Auto-zeroize on fault, auto-lockout, recovery req |
| `0x09C` | `FAULT_CLEAR` | 32 | W1C | `0x0000_0000` | F | Write-1-to-clear recoverable faults |
| `0x0A0` | `RECOVERY_STATUS` | 32 | RO | `0x0000_0000` | F | Recovery FSM state, fault_counter, lockout |
| `0x0A4` | `IRQ_ENABLE` | 32 | RW | `0x0000_0000` | G | Per-source interrupt enable mask |
| `0x0A8` | `IRQ_PENDING` | 32 | RO | `0x0000_0000` | G | Sticky interrupt pending flags |
| `0x0AC` | `IRQ_CLEAR` | 32 | W1C | `0x0000_0000` | G | Write-1-to-clear interrupt pending flags |

---

## 6. Bit-Field Definitions, Access & Reset Behavior (Groups A–G)

### Group A: Global Control & Status
- **`SECURITY_CTRL` (`0x000`, RW, Reset `0x0000_0001`):**
  - `[0]` `SEC_EN`: Global subsystem enable (`1` = enabled).
  - `[1]` `MON_EN`: Runtime security monitor enable.
  - `[2]` `SOFT_RST` (W1P): Self-clearing soft reset of non-sticky crypto datapath.
  - `[31:3]` Reserved (RAZ/WI).
- **`SECURITY_STATUS` (`0x004`, RO, Reset `0x0000_0001`):**
  - `[0]` `READY`, `[1]` `FAULTED`, `[2]` `LOCKED`, `[3]` `ALERT_ACTIVE`, `[31:4]` Reserved.

### Group B: Cryptographic Accelerator (NIST SP 800-232 Ascon-AEAD128)
- **NIST SP 800-232 Parameters:** 128-bit key, 128-bit nonce, 128-bit tag, 128-bit rate ($r = 16$ bytes = four 32-bit words), $p^{12}$ initialization/finalization, $p^8$ intermediate permutation.
- **`CRYPTO_CTRL` (`0x010`, RW/W1P):**
  - `[0]` `START` (W1P): Starts AEAD operation if `KEY_STATUS.VALID`, `NONCE_STATUS.ALLOCATED` (for encrypt) or `RX_NONCE` loaded (for decrypt), and not `BUSY`/`LOCKED`.
  - `[1]` `ABORT` (W1P): Aborts active operation and clears internal Ascon state (any allocated nonce remains consumed).
  - `[2]` `IRQ_EN` (RW): Enables crypto completion/auth-fail interrupt.
  - `[3]` `TAG_VERIFY` (W1P): Triggers tag comparison in decryption mode (if not auto-verified at end of stream).
- **`CRYPTO_STATUS` (`0x014`, RO, Reset `0x0000_0001`):**
  - `[0]` `READY`, `[1]` `BUSY`, `[2]` `DONE` (sticky until next `START`), `[3]` `AUTH_FAIL` (decryption tag mismatch), `[4]` `ERR` (invalid command/length/missing nonce or key), `[5]` `IN_READY` (accepting 32-bit word on `CRYPTO_DATA_IN`), `[6]` `OUT_VALID` (32-bit word ready on `CRYPTO_DATA_OUT`).
- **`CRYPTO_CONFIG` (`0x018`, RW):**
  - `[0]` `OP_MODE` (`0` = Encrypt, `1` = Decrypt).
  - `[1]` `AD_EN` (`1` = Associated Data present; `0` = empty AD, AD phase skipped).
  - `[2]` `AUTO_NONCE` (`1` = Hardware automatically allocates nonce on Encrypt `START`).
- **`CRYPTO_AD_LEN` (`0x01C`, RW) & `CRYPTO_DATA_LEN` (`0x020`, RW):** 32-bit byte lengths (`0` is valid for empty AD or empty PT/CT).
  - **Byte Ordering & Partial Final Words:** Consistent with RV32I little-endian memory (`LW`/`SW`) and NIST SP 800-232 byte-to-lane mapping, byte `0` of each 32-bit word occupies bits `[7:0]`. For partial final words (`len % 4 != 0`), valid bytes occupy the least-significant bytes (`[7:0]`, `[15:0]`, or `[23:0]`), and hardware appends the NIST SP 800-232 `0x01` padding byte at index `len % 4`.
- **`CRYPTO_DATA_IN` (`0x024`, WO) & `CRYPTO_DATA_OUT` (`0x028`, RO):** 32-bit word-wide streaming ports (4 words = 128-bit rate block).
- **`CRYPTO_TAG_OUT0..3` (`0x02C–0x038`, RO):** Generated 128-bit tag (`TAG_OUT0` = `[31:0]` .. `TAG_OUT3` = `[127:96]`) valid after Encrypt `DONE == 1`.
- **`CRYPTO_TAG_IN0..3` (`0x0C0–0x0CC`, WO):** Expected 128-bit tag loaded by software before Decrypt `START`.
- **Authenticated Decryption Plaintext Release Policy (Architectural Requirement):** Unauthenticated plaintext **must not** be released to software as valid plaintext before tag verification succeeds. During Decryption (`OP_MODE=1`), decrypted plaintext is held in an internal buffer (or `OUT_VALID` is gated until tag verification passes). Only when `DONE == 1 && AUTH_FAIL == 0` is `OUT_VALID` asserted for `CRYPTO_DATA_OUT`; if `AUTH_FAIL == 1`, hardware **zeroizes** the buffered plaintext and blocks readout.

### Group C: Key Management (`0x040–0x050`)
> [!CAUTION]
> **Strict Key Protection:** Raw cryptographic keys are **never** readable via MMIO. `KEY_PROVISION_DATA` (`0x050`) is strictly write-only (`WO`); any read attempt returns `32'h0`, asserts `error_o=1`, and logs `UNAUTH_KEY_ACCESS` in `SECURITY_EVENT_STATUS`.
- **`KEY_ID` (`0x040`, RW):** `[2:0]` selects active key slot (`0..7`).
- **`KEY_STATUS` (`0x044`, RO):** `[0]` `KEY_VALID`, `[1]` `KEY_LOCKED`, `[2]` `ZEROIZED`, `[3]` `LOAD_ERR`, `[5:4]` `PROV_WORDS_CNT` (`0..3`).
- **`KEY_LOAD_CTRL` (`0x048`, WO/RW):** `[0]` `COMMIT` (W1P, finalizes 4-word key load and increments `KEY_EPOCH`), `[1]` `LOCK` (RW1S — write-1-to-lock until reset/zeroize), `[2]` `ZEROIZE` (W1P — wipes selected key slot and increments `KEY_EPOCH`).
- **`KEY_EPOCH` (`0x04C`, RO):** 32-bit monotonic counter incremented on every rekey or zeroization, binding nonces to the active key epoch.
- **`KEY_PROVISION_DATA` (`0x050`, WO):** Accepts 4 consecutive 32-bit writes (`[31:0]`..`[127:96]`) into the hardware-isolated key slot only when `!KEY_LOCKED`.

### Group D: Nonce Management (`0x060–0x078`, `0x0B0–0x0BC`)
- **Primary Security Invariant (Proposed Requirement):** *"A nonce used for encryption must never be reused with the same cryptographic key."* (This invariant is not enforced until Week 3 `nonce_manager` and `key_manager` RTL are implemented and verified.)
- **Hardware/Software Responsibility Split:** Hardware (`nonce_manager`) owns the monotonic encryption nonce generator and enforces uniqueness; software either triggers `NONCE_REQ` explicitly or uses `CRYPTO_CONFIG.AUTO_NONCE=1`.
- **Reset-Safe Nonce Strategy:** Clearing a volatile counter on reset while keeping the same key would cause catastrophic nonce reuse. Therefore, the proposed architecture enforces **defense-in-depth across resets**:
  1. **Mandatory Rekey / Key Invalidation on Reset:** Hard reset (`rst_ni == 0`) or power loss invalidates volatile key slots (`KEY_STATUS.KEY_VALID = 0`), preventing encryption until a fresh session key is provisioned (or, if non-volatile storage is available on target, a persistent monotonic counter / boot-epoch is restored).
  2. **Soft Reset Isolation:** `SECURITY_CTRL.SOFT_RST` resets only the Ascon datapath FSM—it **never** resets the monotonic nonce counter or `KEY_EPOCH`.
  3. **Power Interruption / Aborted Encryption:** A nonce is marked **consumed** upon allocation/start; aborted or interrupted operations **never** return a nonce to the pool.
  4. **Counter Exhaustion & Overflow:** Approaching the counter limit sets `NONCE_STATUS.EXHAUSTED`; reaching maximum count sets `NONCE_STATUS.OVERFLOW` and **locks out** encryption until rekeying (`KEY_EPOCH` increments).
- **`NONCE_CTRL` (`0x060`, RW):** `[0]` `AUTO_INC_EN`, `[1]` `LOCK_ON_OVERFLOW`.
- **`NONCE_STATUS` (`0x064`, RO):** `[0]` `VALID`, `[1]` `ALLOCATED` (ready for 1 encrypt), `[2]` `CONSUMED`, `[3]` `EXHAUSTED` (near limit), `[4]` `OVERFLOW` (lockout), `[5]` `ERR` (duplicate/invalid req).
- **`NONCE_REQ` (`0x068`, W1P):** Write `1` to allocate a fresh 128-bit encryption nonce bound to `(KEY_ID, KEY_EPOCH)`.
- **`NONCE_DATA0..3` (`0x06C–0x078`, strictly RO):** Read-only 128-bit allocated encryption nonce for software packet framing. Never writable by software.
- **`RX_NONCE_DATA0..3` (`0x0B0–0x0BC`, strictly WO):** Dedicated 128-bit receive-nonce input registers for Decryption (`OP_MODE=1`). Writing `RX_NONCE_DATA0..3` supplies the sender's nonce without modifying the hardware-managed encryption nonce counter.

### Group E: Security Event Monitoring (`0x080–0x090`)
- **`SECURITY_EVENT_STATUS` (`0x080`, RO):** Hardware-set sticky flags:
  - `[0]` `UNAUTH_KEY_ACCESS` (read of `KEY_PROVISION_DATA` or write when locked)
  - `[1]` `INVALID_MMIO_ACCESS` (invalid offset, sub-word access, or WO read)
  - `[2]` `DUP_NONCE_REQ` (attempt to reuse/re-allocate without consuming or while locked)
  - `[3]` `NONCE_OVERFLOW`
  - `[4]` `AUTH_TAG_FAIL` (Ascon decryption tag mismatch)
  - `[5]` `INVALID_CRYPTO_CMD` (start without key/nonce or while busy)
  - `[6]` `CONTROL_FAULT` (FSM illegal state / pipeline anomaly)
  - `[7]` `REPEATED_INVALID_OPS` (threshold exceeded)
- **`SECURITY_EVENT_MASK` (`0x084`, RW):** `[7:0]` enables interrupt/alert generation (`IRQ_PENDING.SEC_VIOLATION`) for each event bit. `SECURITY_EVENT_STATUS` **always records** detected events regardless of mask for auditability.
- **`SECURITY_EVENT_CLEAR` (`0x088`, W1C):** Write `1` to clear corresponding sticky bit in `SECURITY_EVENT_STATUS`. **Simultaneous HW event + SW W1C:** Hardware set takes priority (matches `interrupt_controller.sv` & `timer.sv` convention).
- **`SECURITY_EVENT_COUNT` (`0x08C`, RO):** 32-bit saturating event counter.
- **`SECURITY_LAST_EVENT` (`0x090`, RO):** `[7:0]` last event code, `[9:8]` severity (`00`=Info, `01`=Warn, `10`=High, `11`=Critical).

### Group F: Fault Detection & Recovery (`0x094–0x0A0`)
- **`FAULT_STATUS` (`0x094`, RO):** `[0]` `ILLEGAL_FSM_STATE`, `[1]` `INVALID_CMD_FAULT`, `[2]` `UNAUTH_ACCESS_FAULT`, `[3]` `NONCE_ALLOC_FAULT`, `[4]` `AUTH_FAIL_FAULT`, `[5]` `INJECTED_CTRL_FAULT`, `[31]` `SAFE_STATE` (`1` = crypto halted & keys zeroized).
- **`FAULT_CTRL` (`0x098`, RW, Reset `0x3`):** `[0]` `AUTO_ZEROIZE_EN`, `[1]` `AUTO_LOCKOUT_EN`, `[2]` `RECOVERY_REQ` (W1P).
- **`FAULT_CLEAR` (`0x09C`, W1C):** Clears recoverable fault flags when not in permanent lockout.
- **`RECOVERY_STATUS` (`0x0A0`, RO):** `[2:0]` `RECOVERY_STATE` (`IDLE`, `ISOLATE`, `ZEROIZE`, `SAFE_WAIT`, `RECOVERED`), `[3]` `LOCKOUT_ACTIVE`, `[15:8]` `FAULT_COUNT`.

### Group G: Interrupt Management (`0x0A4–0x0AC`)
- **Bit Mapping (`[5:0]`):** `[0]` `CRYPTO_DONE`, `[1]` `AUTH_FAIL`, `[2]` `NONCE_ERR`, `[3]` `SEC_VIOLATION`, `[4]` `FAULT_DETECTED`, `[5]` `RECOVERY_DONE`.
- **`IRQ_ENABLE` (`0x0A4`, RW)**, **`IRQ_PENDING` (`0x0A8`, RO)**, **`IRQ_CLEAR` (`0x0AC`, W1C)**.
- **SoC Interrupt Integration (`VERIFIED IN RTL` limitation):** `interrupt_controller.sv` currently has 4 inputs (`uart_irq_i`, `spi_irq_i`, `timer_irq_i`, `ext_irq_i`) and `cpu_core.sv` has **no** `irq_i` port (`rv32i_soc_top.irq_o` goes only to an external pin). Therefore, Week 6 integration will either expand `interrupt_controller` to 5 channels (adding `sec_irq_i` at bit 4) or require polling `IRQ_PENDING`/`CRYPTO_STATUS` until CPU trap/IRQ support is added.

| Proposed IRQ Source | `IRQ_PENDING` Bit | Aggregated Signal | Destination in SoC |
| :--- | :--- | :--- | :--- |
| Crypto Done / Auth Fail / Nonce Err / Sec Violation / Fault / Recovery | `[5:0]` | `sec_irq_o = \|(IRQ_PENDING & IRQ_ENABLE)` | Proposed `interrupt_controller` bit 4 (or `ext_irq` mux) |

---

## 7. Register Access, Reset, and Error Handling Summary
- **Existing Bus Behavior (`VERIFIED IN RTL`):** `bus_interconnect` returns `error=1, ready=1, rdata=0` for unmapped `addr[31:12]`; `timer`/`interrupt_controller`/`uart_controller` return `error=1` on unmapped `addr[11:0]` or WO reads.
- **Proposed Security Peripheral Behavior:**
  - **Invalid offset / Misaligned (`addr[1:0] != 0`) / Sub-word (`be_i != 4'b1111`):** Return `ready_o=1, error_o=1, rdata_o=0` and log `INVALID_MMIO_ACCESS`.
  - **Write to RO register:** Ignored; returns `ready_o=1, error_o=1`.
  - **Read of WO register (`CRYPTO_DATA_IN`, `KEY_PROVISION_DATA`):** Returns `rdata_o=0, ready_o=1, error_o=1` (and `UNAUTH_KEY_ACCESS` for `KEY_PROVISION_DATA`).
  - **Write during `BUSY`:** Control/config/data writes while `CRYPTO_STATUS.BUSY` (except `ABORT` / `SOFT_RST`) are rejected with `error_o=1` and `INVALID_CRYPTO_CMD`.

---

## 8. Conceptual RV32I Assembly Examples
*(Conceptual only using symbolic `SECURITY_BASE` = provisional `0x2000_4000`. Not executable until Week 2–6 security RTL and `bus_interconnect` Slave 5 integration exist.)*

```asm
# Conceptual Encrypt Sequence: Select Key 0, Request Nonce, Stream 1 Word PT, Read Tag
    lui  x1, 0x20004          # x1 = SECURITY_BASE (provisional 0x2000_4000)
    lw   x2, 0x004(x1)        # Read SECURITY_STATUS (check READY & !FAULTED)
    sw   x0, 0x040(x1)        # Select KEY_ID = 0
    addi x3, x0, 1
    sw   x3, 0x068(x1)        # NONCE_REQ = 1 (allocate fresh encryption nonce)
    lw   x4, 0x06C(x1)        # Read NONCE_DATA0 (repeat 0x070..0x078 for full 128b)
    sw   x0, 0x018(x1)        # CRYPTO_CONFIG: OP_MODE=0 (Encrypt), AD_EN=0
    sw   x0, 0x01C(x1)        # CRYPTO_AD_LEN = 0 (empty AD)
    addi x5, x0, 4
    sw   x5, 0x020(x1)        # CRYPTO_DATA_LEN = 4 bytes
    sw   x3, 0x010(x1)        # CRYPTO_CTRL.START = 1
wait_in:
    lw   x6, 0x014(x1)        # Read CRYPTO_STATUS
    andi x7, x6, 0x20         # Check IN_READY bit [5]
    beq  x7, x0, wait_in
    sw   x10, 0x024(x1)       # Write 32-bit plaintext word to CRYPTO_DATA_IN
wait_out:
    lw   x6, 0x014(x1)
    andi x7, x6, 0x40         # Check OUT_VALID bit [6]
    beq  x7, x0, wait_out
    lw   x11, 0x028(x1)       # Read 32-bit ciphertext from CRYPTO_DATA_OUT
wait_done:
    lw   x6, 0x014(x1)
    andi x7, x6, 0x04         # Check DONE bit [2]
    beq  x7, x0, wait_done
    lw   x12, 0x02C(x1)       # Read CRYPTO_TAG_OUT0 (and 0x030..0x038)
    sw   x3, 0x0AC(x1)        # Clear IRQ_PENDING bit 0 (W1C)
```

---

## 9. Future RTL Implementation Requirements
1. Implement `ascon_core` + `ascon_mmio` (Week 2) matching `0x010–0x038`.
2. Implement `nonce_manager` (Week 3) matching `0x060–0x078`.
3. Implement `key_manager` (Week 3) matching `0x040–0x050` with zero readable key paths.
4. Implement `security_monitor` & `fault_detector` (Weeks 4–5) matching `0x080–0x0AC`.
5. Extend `bus_interconnect.sv` (Slave 5) and `rv32i_soc_top.sv` (Week 6).

---

## 10. Day 4 Completion Summary & Checklist
Day 4 defined the complete 32-bit MMIO register map, access policies, reset/error semantics, and software programming model for the `SecureCore-RV32I` security peripheral.

- [x] Review Day 1 documentation.
- [x] Review Day 2 pipeline analysis.
- [x] Review Day 3 memory and bus analysis.
- [x] Verify actual bus interface.
- [x] Understand memory-mapped register architecture.
- [x] Define register grouping.
- [x] Design crypto control registers.
- [x] Design crypto status registers.
- [x] Design nonce management registers.
- [x] Design key management registers.
- [x] Design security monitor registers.
- [x] Design fault and recovery registers.
- [x] Design interrupt registers.
- [x] Define access permissions.
- [x] Define reset behavior.
- [x] Define error handling.
- [x] Prepare software access examples.
- [x] Create register map documentation.
- [x] Create access policy documentation.
- [x] Create software interface documentation.
- [x] Complete Day 4 report.
