# Security Peripheral Software Interface (`PROPOSED`)

> [!IMPORTANT]
> This document describes the planned software programming model for the `SecureCore-RV32I` security peripheral. Full register definitions are in [day4_security_register_map.md](day4_security_register_map.md), and access rules are in [security_register_access_policy.md](security_register_access_policy.md).

---

## 1. MMIO Access Conventions
- **Provisional Base Address:** `SECURITY_BASE = 0x2000_4000` (4 KiB aperture, proposed Slave 5 — not yet decoded in `bus_interconnect.sv`).
- **Access Width:** Strict 32-bit aligned `LW` / `SW` transfers (`be_i = 4'b1111`).
- **Byte & Word Ordering (NIST SP 800-232 + RV32I Little-Endian):** 128-bit quantities (`CRYPTO_TAG_OUT0..3`, `CRYPTO_TAG_IN0..3`, `NONCE_DATA0..3`, `RX_NONCE_DATA0..3`, `KEY_PROVISION_DATA`) use little-endian 32-bit word order (`word 0` = `[31:0]`, `word 3` = `[127:96]`). Within each 32-bit streaming word, byte `0` occupies `[7:0]`. For partial final words (`len % 4 != 0`), valid bytes occupy the least-significant bytes (`[7:0]`, `[15:0]`, or `[23:0]`), and hardware appends the NIST SP 800-232 `0x01` padding byte.

---

## 2. Encryption Programming Sequence (Ascon-AEAD128)
1. **Verify Ready:** Poll `SECURITY_STATUS` (`0x004`) until `READY == 1`, `FAULTED == 0`, and `LOCKED == 0`.
2. **Select/Verify Key:** Write slot to `KEY_ID` (`0x040`) and confirm `KEY_STATUS.KEY_VALID == 1`. (After hard reset, a fresh key must be provisioned via `KEY_PROVISION_DATA` unless persistent NVM state is present.)
3. **Allocate Encryption Nonce:** Write `1` to `NONCE_REQ` (`0x068`) (or set `CRYPTO_CONFIG.AUTO_NONCE=1`), then read `NONCE_DATA0..3` (`0x06C–0x078`, `RO`) for packet framing.
4. **Configure Lengths & Mode:** Write `CRYPTO_CONFIG` (`0x018`: `OP_MODE=0`, `AD_EN=0/1`), `CRYPTO_AD_LEN` (`0x01C`, `0` if empty AD), and `CRYPTO_DATA_LEN` (`0x020`, `0` if empty PT).
5. **Start & Stream Data:** Write `CRYPTO_CTRL.START=1` (`0x010`). If `AD_LEN > 0`, stream AD words to `CRYPTO_DATA_IN` (`0x024`) when `IN_READY == 1`. If `DATA_LEN > 0`, stream Plaintext words to `CRYPTO_DATA_IN` and read Ciphertext words from `CRYPTO_DATA_OUT` (`0x028`) when `OUT_VALID == 1`.
6. **Read Generated Tag:** Wait for `CRYPTO_STATUS.DONE == 1`, then read `CRYPTO_TAG_OUT0..3` (`0x02C–0x038`, `RO`).

---

## 3. Decryption Programming Sequence (Ascon-AEAD128)
1. **Verify Ready & Key:** Confirm `SECURITY_STATUS.READY == 1` and `KEY_STATUS.KEY_VALID == 1`.
2. **Load Expected Tag & Received Nonce:** Write expected tag to `CRYPTO_TAG_IN0..3` (`0x0C0–0x0CC`, `WO`) and received nonce to `RX_NONCE_DATA0..3` (`0x0B0–0x0BC`, `WO`). This never modifies the encryption nonce counter.
3. **Configure & Start:** Set `CRYPTO_CONFIG.OP_MODE=1` (`0x018`), `CRYPTO_AD_LEN` (`0x01C`), `CRYPTO_DATA_LEN` (`0x020`), and write `CRYPTO_CTRL.START=1` (`0x010`).
4. **Stream Input:** Stream AD and Ciphertext words to `CRYPTO_DATA_IN` (`0x024`) when `IN_READY == 1`.
5. **Verify Tag Before Plaintext Release:** Wait for `CRYPTO_STATUS.DONE == 1` and check `CRYPTO_STATUS.AUTH_FAIL` (`bit 3`):
   - **If `AUTH_FAIL == 0`:** `OUT_VALID` releases authenticated plaintext on `CRYPTO_DATA_OUT` (`0x028`).
   - **If `AUTH_FAIL == 1`:** Hardware zeroizes the internal plaintext buffer and blocks `CRYPTO_DATA_OUT` readout; software must treat the packet as forged/corrupted.
   - **Quarantine Buffer Capacity (`AUD-07`):** The current hardware `ascon_plaintext_guard` quarantine FIFO defaults to `QUARANTINE_DEPTH = 8` 128-bit rate blocks (128 bytes max per unverified decryption message). Software must chunk messages exceeding 128 bytes or monitor quarantine overflow status once wired in the Week 6 MMIO wrapper.

---

## 4. Interrupt & Error Handling Sequence
- **Interrupts:** On `IRQ_PENDING` (`0x0A8`) non-zero, inspect `CRYPTO_STATUS`, `SECURITY_EVENT_STATUS` (`0x080`), and `FAULT_STATUS` (`0x094`); handle the event, then write the handled bit mask to `IRQ_CLEAR` (`0x0AC`), `SECURITY_EVENT_CLEAR` (`0x088`), or `FAULT_CLEAR` (`0x09C`). *(Note: `cpu_core` and `interrupt_controller` do not yet wire `sec_irq_o` in baseline RTL; polling is required until Week 6 integration.)*
- **Errors:** If `CRYPTO_STATUS.ERR == 1` or a bus error occurs, inspect `SECURITY_LAST_EVENT` (`0x090`), abort any partial operation (`CRYPTO_CTRL.ABORT=1`), and never reuse an allocated nonce.
