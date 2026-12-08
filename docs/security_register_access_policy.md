# Security Register Access Policy (`PROPOSED`)

> [!IMPORTANT]
> This policy defines the proposed hardware-enforced access control rules for the future `SecureCore-RV32I` security peripheral. See [day4_security_register_map.md](day4_security_register_map.md) for exact offsets and bit-fields.

---

## 1. Access Classification Table

| Classification | Registers | SW Read | SW Write | Unauthorized Access / Error Response |
| :--- | :--- | :--- | :--- | :--- |
| **Read-Only (RO)** | `SECURITY_STATUS`, `SECURITY_VERSION`, `SECURITY_CAPABILITY`, `CRYPTO_STATUS`, `CRYPTO_DATA_OUT`, `CRYPTO_TAG_OUT0..3`, `KEY_STATUS`, `KEY_EPOCH`, `NONCE_STATUS`, `NONCE_DATA0..3`, `SECURITY_EVENT_STATUS/COUNT/LAST_EVENT`, `FAULT_STATUS`, `RECOVERY_STATUS`, `IRQ_PENDING` | Permitted | Denied (`ready_o=1, error_o=1`) | Write ignored; logs `INVALID_MMIO_ACCESS` |
| **Write-Only (WO)** | `CRYPTO_DATA_IN`, `CRYPTO_TAG_IN0..3`, `RX_NONCE_DATA0..3`, `KEY_PROVISION_DATA` | Denied (`rdata_o=0, ready_o=1, error_o=1`) | Permitted (subject to lock/busy) | Read logs `INVALID_MMIO_ACCESS` (and `UNAUTH_KEY_ACCESS` for `KEY_PROVISION_DATA`) |
| **Read/Write (RW)** | `SECURITY_CTRL`, `CRYPTO_CONFIG`, `CRYPTO_AD_LEN`, `CRYPTO_DATA_LEN`, `KEY_ID`, `NONCE_CTRL`, `SECURITY_EVENT_MASK`, `FAULT_CTRL`, `IRQ_ENABLE` | Permitted | Permitted (when unlocked & idle) | Writes during `BUSY` or `LOCKOUT` return `error_o=1` |
| **Write-1-to-Clear (W1C)** | `SECURITY_EVENT_CLEAR`, `FAULT_CLEAR`, `IRQ_CLEAR` | Reads `0` | Writing `1` clears sticky bit | Simultaneous HW set overrides SW clear |
| **Write-1-Pulse (W1P)** | `CRYPTO_CTRL` (`START/ABORT/TAG_VERIFY`), `NONCE_REQ`, `KEY_LOAD_CTRL` (`COMMIT/ZEROIZE`) | Pulse bits read `0` | Triggers 1-cycle HW action | Invalid state triggers `INVALID_CRYPTO_CMD` / `DUP_NONCE_REQ` |
| **Hardware-Only (Internal)** | Raw 128-bit key storage arrays, internal Ascon 320-bit permutation state, internal nonce counter, decrypted plaintext buffer (pre-auth) | **Never** | **Never** (via MMIO) | Isolated inside `key_manager` / `ascon` / `nonce_manager` |
| **Reserved / Unimplemented** | Reserved bit-fields; unallocated offsets in `0x000–0xFFF` | Reserved bits: RAZ (`0`); Unimplemented offset: `0` + `error_o=1` | Reserved bits: WI; Unimplemented offset: `error_o=1` | Unimplemented offsets log `INVALID_MMIO_ACCESS` |

---

## 2. Key & Nonce Protection Rules
1. **Zero Key Readback:** Raw key bits are never mapped to any readable MMIO address.
2. **Write-Once / Lockable Provisioning:** `KEY_PROVISION_DATA` (`0x050`) only accepts 4 consecutive 32-bit writes when `KEY_STATUS.KEY_LOCKED == 0`. Once `KEY_LOAD_CTRL.LOCK` is set, writes return `error_o=1` and raise `UNAUTH_KEY_ACCESS`.
3. **Separate TX/RX Nonce Paths:** `NONCE_DATA0..3` (`0x06C–0x078`) is strictly `RO` for hardware-allocated encryption nonces; `RX_NONCE_DATA0..3` (`0x0B0–0x0BC`) is strictly `WO` for decryption and never modifies the encryption nonce counter.
4. **Reset Side Effects:** Hard reset (`rst_ni == 0`) invalidates volatile key slots (`KEY_STATUS.KEY_VALID = 0`), requiring rekeying (or persistent NVM counter/epoch restoration) before encryption can resume. `SECURITY_CTRL.SOFT_RST` resets only the Ascon datapath FSM and never resets the monotonic nonce counter or `KEY_EPOCH`.

---

## 3. Event Recording, BUSY, Lockout & Sub-Word Rules
- **Event Mask vs. Recording:** `SECURITY_EVENT_STATUS` **always records** all detected events for auditability; `SECURITY_EVENT_MASK` gates only interrupt/alert generation (`IRQ_PENDING.SEC_VIOLATION`).
- **Simultaneous HW Event + SW W1C:** Hardware event set takes priority over a same-cycle software `W1C` write.
- **Accelerator `BUSY` Behavior:** While `CRYPTO_STATUS.BUSY == 1`, writes to configuration, length, tag, nonce, or control registers (except `CRYPTO_CTRL.ABORT` and `SECURITY_CTRL.SOFT_RST`) return `error_o=1` and log `INVALID_CRYPTO_CMD`.
- **Global Lockout Behavior:** When `RECOVERY_STATUS.LOCKOUT_ACTIVE == 1` or `FAULT_STATUS.SAFE_STATE == 1`, all `START` and `NONCE_REQ` commands are rejected (`error_o=1`), keys are zeroized/locked, and only status/clear/recovery registers remain accessible.
- **Word-Only Access:** Any security MMIO access with `addr[1:0] != 2'b00` or `be_i != 4'b1111` returns `ready_o=1, error_o=1, rdata_o=0` and logs `INVALID_MMIO_ACCESS`.
