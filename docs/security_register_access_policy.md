# Security Register Access Policy (`PROPOSED`)

> [!IMPORTANT]
> This policy defines the proposed hardware-enforced access control rules for the future `SecureCore-RV32I` security peripheral. See [day4_security_register_map.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/day4_security_register_map.md) for exact offsets and bit-fields.

---

## 1. Access Classification Table

| Classification | Registers | SW Read | SW Write | Unauthorized Access Response |
| :--- | :--- | :--- | :--- | :--- |
| **Read-Only (RO)** | `SECURITY_STATUS`, `SECURITY_VERSION`, `SECURITY_CAPABILITY`, `CRYPTO_STATUS`, `CRYPTO_DATA_OUT`, `KEY_STATUS`, `KEY_EPOCH`, `NONCE_STATUS`, `NONCE_DATA0..3` (Encrypt), `SECURITY_EVENT_STATUS/COUNT/LAST_EVENT`, `FAULT_STATUS`, `RECOVERY_STATUS`, `IRQ_PENDING` | Permitted | Denied (`error_o=1`) | Write ignored; logs `INVALID_MMIO_ACCESS` |
| **Write-Only (WO)** | `CRYPTO_DATA_IN`, `KEY_PROVISION_DATA` | Denied (`0` + `error_o=1`) | Permitted (subject to lock/busy) | Logs `INVALID_MMIO_ACCESS` (and `UNAUTH_KEY_ACCESS` for `KEY_PROVISION_DATA`) |
| **Read/Write (RW)** | `SECURITY_CTRL`, `CRYPTO_CONFIG`, `CRYPTO_AD_LEN`, `CRYPTO_DATA_LEN`, `KEY_ID`, `NONCE_CTRL`, `SECURITY_EVENT_MASK`, `FAULT_CTRL`, `IRQ_ENABLE` | Permitted | Permitted (when unlocked/idle) | Writes during `BUSY` or `LOCKED` return `error_o=1` |
| **Write-1-to-Clear (W1C)** | `SECURITY_EVENT_CLEAR`, `FAULT_CLEAR`, `IRQ_CLEAR` | Reads `0` | Writing `1` clears sticky bit | HW set overrides simultaneous SW clear |
| **Write-1-Pulse (W1P)** | `CRYPTO_CTRL` (`START/ABORT/TAG_VERIFY`), `NONCE_REQ`, `KEY_LOAD_CTRL` (`COMMIT/ZEROIZE`) | Control bits read `0` | Triggers 1-cycle HW action | Invalid state triggers `INVALID_CRYPTO_CMD` / `DUP_NONCE_REQ` |
| **Hardware-Only (Internal)** | Raw 128-bit key storage arrays, internal Ascon 320-bit permutation state, internal nonce counter | **Never** | **Never** (via MMIO) | Isolated inside `key_manager` / `ascon` / `nonce_manager` |
| **Reserved** | Unallocated offsets & reserved bit-fields | Reads `0` | Ignored | Unallocated offsets return `error_o=1` + `INVALID_MMIO_ACCESS` |

---

## 2. Key Protection Rules
1. **Zero Key Readback:** Raw key bits are never mapped to any readable MMIO address.
2. **Write-Once / Lockable Provisioning:** `KEY_PROVISION_DATA` (`0x050`) only accepts 4 consecutive 32-bit writes when `KEY_STATUS.KEY_LOCKED == 0`. Once `KEY_LOAD_CTRL.LOCK` is set, writes to `KEY_PROVISION_DATA` return `error_o=1` and raise `UNAUTH_KEY_ACCESS`.
3. **Zeroize on Fault:** On `FAULT_STATUS` critical fault (when `FAULT_CTRL.AUTO_ZEROIZE_EN == 1`) or `KEY_LOAD_CTRL.ZEROIZE`, hardware wipes the key slot and increments `KEY_EPOCH`.

---

## 3. Unauthorized Access & Sub-Word Restrictions
- **Word-Only Access:** Because `load_store_unit` uses `dmem_be_o[3:0]`, any security MMIO access with `addr[1:0] != 2'b00` or `be_i != 4'b1111` is rejected with `error_o=1` and logged as `INVALID_MMIO_ACCESS`.
- **Sticky Security Events:** `SECURITY_EVENT_STATUS` bits remain set until explicitly cleared via `SECURITY_EVENT_CLEAR` (W1C). Repeated violations increment `SECURITY_EVENT_COUNT` and can trigger `REPEATED_INVALID_OPS`.
