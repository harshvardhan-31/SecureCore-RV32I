# Day 24 — RV32I Security Hardware-Software Interface Specification

**Project:** SecureCore-RV32I  
**Slave Aperture:** Bus Slave 5 (`0x2000_4000 – 0x2000_4FFF`, 4 KiB)  
**Implementing RTL:** `rtl/bus/bus_interconnect.sv`, `rtl/integration/security_mmio_wrapper.sv`, `rtl/integration/rv32i_soc_top.sv`  
**Cryptographic Standard:** NIST SP 800-232 Ascon-AEAD128 (August 2025)

---

## 1. Bus & Processor Connection (`IMPLEMENTED`)
- **Processor (`cpu_core.sv`):** Unmodified 5-stage RV32I core. `load_store_unit` issues word-aligned 32-bit `LW`/`SW` transactions on `dmem_*`.
- **Interconnect (`bus_interconnect.sv`):** Extended from 5 to 6 slaves (`s5_req_o = m_req_i && (m_addr_i[31:12] == 20'h20004)`).
- **Slave Handshake (`security_mmio_wrapper.sv`):** Single-cycle synchronous `req_i && !ready_q` response (`ready_o`, `rdata_o`, `error_o`).
- **Interrupts:** Not wired to `cpu_core` in Day 24 (`cpu_core` has no `irq_i` port); software uses polling on `CRYPTO_STATUS` (`0x014`) and `KEY_STATUS` (`0x044`).

---

## 2. Register Map (`BASE = 0x2000_4000`)

| Offset | Register | Width | Access | Reset | Description |
| :--- | :--- | :---: | :---: | :---: | :--- |
| `0x000` | `SECURITY_CTRL` | 32 | RW/W1S/W1P | `0x0000_0001` | `[0]` `SEC_EN`, `[1]` `PRIV_DROP` (sticky W1S), `[2]` `SOFT_RST` (W1P), `[3]` `LOCK_ADMIN` (sticky W1S) |
| `0x004` | `SECURITY_STATUS` | 32 | RO | `0x0000_0061` | `[0]` `READY`, `[1]` `BUSY`, `[2]` `SEC_ERROR`, `[3]` `NONCE_SEC_FAULT`, `[4]` `ADMIN_ACTIVE`, `[5]` `PRIV_TRUSTED`, `[6]` `PERSIST_VALID` |
| `0x008` | `SECURITY_VERSION` | 32 | RO | `0x0001_0000` | Hardware IP version (`v1.0.0`) |
| `0x00C` | `SECURITY_CAPABILITY` | 32 | RO | `0x0000_000F` | Bitmask: Ascon + NonceMgr + KeyMgr + KAC present |
| `0x010` | `CRYPTO_CTRL` | 32 | WO/W1P | `0x0000_0000` | `[0]` `START` (W1P), `[1]` `CLEAR_FIFOS` (W1P) |
| `0x014` | `CRYPTO_STATUS` | 32 | RO | `0x0000_0001` | `[0]` `READY`, `[1]` `BUSY`, `[2]` `DONE`, `[3]` `AUTH_FAIL`, `[4]` `ERR`, `[5]` `IN_READY`, `[6]` `OUT_VALID`, `[7]` `AUTH_OK`, `[8]` `TAG_VALID`, `[9]` `NONCE_VALID` |
| `0x018` | `CRYPTO_CONFIG` | 32 | RW | `0x0000_0000` | `[0]` `IS_DECRYPT` (`0`=Encrypt, `1`=Decrypt) |
| `0x01C` | `CRYPTO_AD_LEN` | 32 | RW | `0x0000_0000` | `[15:0]` Associated Data length in bytes (`0..65535`) |
| `0x020` | `CRYPTO_DATA_LEN` | 32 | RW | `0x0000_0000` | `[15:0]` Plaintext/Ciphertext length in bytes |
| `0x024` | `CRYPTO_DATA_IN` | 32 | WO | `0x0000_0000` | 32-bit little-endian streaming input (AD first, then PT/CT); read asserts `error_o=1` |
| `0x028` | `CRYPTO_DATA_OUT` | 32 | RO | `0x0000_0000` | 32-bit little-endian streaming output (CT or auth-verified PT); read when empty asserts `error_o=1` |
| `0x02C–0x038` | `CRYPTO_TAG_OUT0..3` | 32 | RO | `0x0000_0000` | Generated 128-bit authentication tag `[31:0]`..`[127:96]` |
| `0x040` | `KEY_ID` | 32 | RW | `0x0000_0000` | `[2:0]` Active key slot (`0..7`) |
| `0x044` | `KEY_STATUS` | 32 | RO | `0x0000_0000` | `[0]` `KEY_VALID`, `[1]` `KEY_LOCKED`, `[2]` `CMD_BUSY`, `[3]` `CMD_DENIED`, `[5:4]` `PROV_CNT`, `[15:8]` `KEY_VALID[7:0]`, `[23:16]` `KEY_LOCKED[7:0]` |
| `0x048` | `KEY_LOAD_CTRL` | 32 | WO/W1P | `0x0000_0000` | `[0]` `LOAD`, `[1]` `LOCK`, `[2]` `INVAL`, `[3]` `ZEROIZE_ALL`, `[4]` `LOAD_ABORT` |
| `0x04C` | `KEY_EPOCH` | 32 | RO | `0x0000_0000` | Monotonic key epoch counter |
| `0x050` | `KEY_PROVISION_DATA` | 32 | WO | `0x0000_0000` | Write-only 32-bit key provisioning word; read returns `0` and asserts `error_o=1` |
| `0x064` | `NONCE_STATUS` | 32 | RO | `0x0000_0000` | `[0]` `NONCE_VALID`, `[1]` `EXHAUSTED`, `[2]` `OVERFLOW`, `[3]` `SEC_FAULT`, `[15:8]` per-key exhausted, `[23:16]` per-key overflow |
| `0x06C–0x078` | `NONCE_DATA0..3` | 32 | RO | `0x0000_0000` | Hardware-allocated encryption nonce `[31:0]`..`[127:96]`; write asserts `error_o=1` |
| `0x080` | `SECURITY_EVENT_STATUS` | 32 | RO | `0x0000_0000` | `[3:0]` `EVENT_CODE`, `[11:4]` `STICKY_DENIALS`, `[19:12]` `DENIED_CNT`, `[20]` `SEC_ERR`, `[21]` `NONCE_FAULT` |
| `0x088` | `SECURITY_EVENT_CLEAR` | 32 | W1C | `0x0000_0000` | `[0]` Clear wrapper sticky errors & request `event_clear_i` |
| `0x0B0–0x0BC` | `RX_NONCE_DATA0..3` | 32 | WO | `0x0000_0000` | Decryption receive-nonce `[31:0]`..`[127:96]`; read asserts `error_o=1` |
| `0x0C0–0x0CC` | `CRYPTO_TAG_IN0..3` | 32 | WO | `0x0000_0000` | Expected decryption tag `[31:0]`..`[127:96]`; read asserts `error_o=1` |

Unmapped offsets in `0x2000_4000–0x2000_4FFF` return `ready_o=1, rdata_o=32'h0, error_o=1`.

---

## 3. Data Transfer, Byte Ordering, & Security Boundaries
- **Word/Byte Ordering:** Little-endian RV32I word order (`word 0 = [31:0]` .. `word 3 = [127:96]`). Each 32-bit `SW` to `CRYPTO_DATA_IN` packs into a 128-bit rate beat (`AD` while `ad_rem_q > 0`, then `PT`/`CT` while `msg_rem_q > 0`).
- **Output Buffering:** `security_mmio_wrapper` includes an `8 x 128`-bit (`32 x 32`-bit word) output FIFO matching `QUARANTINE_DEPTH = 8` (`128` bytes max per decryption message). During decryption, `secure_subsystem_top` releases plaintext **only after** tag verification succeeds (`AUTH_OK=1`).
- **Key & Privilege Isolation:**
  - `KEY_PROVISION_DATA` (`0x050`) is write-only; any read returns `0` + `error_o=1`.
  - Key-admin commands (`0x048`) use `REQ_SEC_CTRL / PRIV_SEC_ADMIN` **only** when `sec_admin_en_i && !lock_admin_q`; otherwise they are routed as `REQ_CPU_CORE` and denied by `key_access_controller`.
  - `SECURITY_CTRL.PRIV_DROP` is sticky (`RW1S`) until reset; once set, `CRYPTO_CTRL.START` is rejected with `ERR=1`.
- **Busy-State Guard:** Writing `CRYPTO_CONFIG`, `CRYPTO_AD_LEN`, `CRYPTO_DATA_LEN`, `KEY_ID`, or `CRYPTO_CTRL.START` while `sub_busy || crypto_req_pending_q` returns `error_o=1` without corrupting active state.

---

## 4. Known Limitations
1. `cpu_core` does not yet have a hardware `priv_level` CSR or `irq_i` trap port (baseline RV32I core).
2. `security_monitor` (`AUD-01`) and `fault_detector` (`AUD-02`) are scheduled for Weeks 4–5 and are not yet implemented.
3. Single-message decryption plaintext output is bounded by `QUARANTINE_DEPTH = 8` (`128` bytes).
