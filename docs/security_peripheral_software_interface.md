# Security Peripheral Software Interface (`PROPOSED`)

> [!IMPORTANT]
> This document describes the planned software programming model for the `SecureCore-RV32I` security peripheral. Full register definitions are in [day4_security_register_map.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/day4_security_register_map.md).

---

## 1. MMIO Access Conventions
- **Provisional Base Address:** `SECURITY_BASE = 0x2000_4000` (4 KiB aperture, Slave 5).
- **Access Width:** Strict 32-bit aligned `LW` / `SW` transfers (`be_i = 4'b1111`).
- **Word Ordering:** 128-bit quantities (`TAG0..3`, `NONCE_DATA0..3`, `KEY_PROVISION_DATA`) use little-endian 32-bit word order (`word 0` = `[31:0]`, `word 3` = `[127:96]`).

---

## 2. Encryption Programming Sequence (Ascon-AEAD128)
1. **Verify Ready:** Poll `SECURITY_STATUS` (`0x004`) until `READY == 1` and `FAULTED == 0`.
2. **Select/Verify Key:** Write slot to `KEY_ID` (`0x040`) and confirm `KEY_STATUS.KEY_VALID == 1`.
3. **Allocate Nonce:** Write `1` to `NONCE_REQ` (`0x068`) (or set `CRYPTO_CONFIG.AUTO_NONCE=1`), then read `NONCE_DATA0..3` (`0x06C–0x078`) for packet framing.
4. **Configure Operation:** Write `CRYPTO_CONFIG` (`0x018`: `OP_MODE=0`, `AD_EN=0/1`), `CRYPTO_AD_LEN` (`0x01C`), and `CRYPTO_DATA_LEN` (`0x020`).
5. **Start & Stream Data:** Write `CRYPTO_CTRL.START=1` (`0x010`). Poll `CRYPTO_STATUS.IN_READY` and write AD + Plaintext words to `CRYPTO_DATA_IN` (`0x024`); poll `OUT_VALID` and read Ciphertext words from `CRYPTO_DATA_OUT` (`0x028`).
6. **Read Tag:** Wait for `CRYPTO_STATUS.DONE == 1`, then read `CRYPTO_TAG0..3` (`0x02C–0x038`).

---

## 3. Decryption Programming Sequence (Ascon-AEAD128)
1. **Verify Ready & Key:** Confirm `SECURITY_STATUS.READY == 1` and `KEY_STATUS.KEY_VALID == 1`.
2. **Load Expected Tag & Received Nonce:** Write received tag to `CRYPTO_TAG0..3` (`0x02C–0x038`) and received nonce to `NONCE_DATA0..3` (in Decrypt mode).
3. **Configure & Start:** Set `CRYPTO_CONFIG.OP_MODE=1` (`0x018`), lengths (`0x01C`, `0x020`), and write `CRYPTO_CTRL.START=1` (`0x010`).
4. **Stream & Verify:** Stream AD + Ciphertext to `CRYPTO_DATA_IN`, read Plaintext from `CRYPTO_DATA_OUT`, wait for `DONE == 1`, and **check `CRYPTO_STATUS.AUTH_FAIL` (`bit 3`)**. If `AUTH_FAIL == 1`, discard plaintext immediately.

---

## 4. Interrupt & Error Handling Sequence
- **Interrupts:** On `IRQ_PENDING` (`0x0A8`) non-zero, read `CRYPTO_STATUS`, `SECURITY_EVENT_STATUS` (`0x080`), and `FAULT_STATUS` (`0x094`); handle the event, then write the handled bit mask to `IRQ_CLEAR` (`0x0AC`), `SECURITY_EVENT_CLEAR` (`0x088`), or `FAULT_CLEAR` (`0x09C`).
- **Errors:** If `CRYPTO_STATUS.ERR == 1` or a bus error occurs, inspect `SECURITY_LAST_EVENT` (`0x090`), abort any partial operation (`CRYPTO_CTRL.ABORT=1`), and never reuse an allocated nonce.
