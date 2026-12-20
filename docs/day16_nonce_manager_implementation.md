# Day 16 — Secure Nonce Counter and Allocation Handshake Implementation

**Project:** SecureCore-RV32I  
**RTL Module:** `rtl/nonce_manager/nonce_manager.sv` (adapting `rtl/security/` to the repository's existing `rtl/nonce_manager/` directory)  
**Architecture Reference:** [day15_nonce_management_architecture.md](day15_nonce_management_architecture.md)  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), `Ascon-AEAD128`

---

## 1. Day 16 Objectives
Implement the foundational synthesizable `nonce_manager` RTL featuring:
- Per-key monotonic counter bank (`NUM_KEYS = 8`, `CTR_WIDTH = 64` default)
- Atomic round-robin multi-requester handshake (`NUM_REQS = 3`)
- Reserve-before-issue FSM (`ST_IDLE -> ST_CHECK -> ST_RESERVE -> ST_ISSUE -> ST_COMPLETE`)
- Sticky exhaustion/overflow lockout (`CTR_MAX` permitted once, zero wraparound)
- Fail-closed post-reset gate (`persist_valid_i` or `rekey_pulse_i[k]`)
- `128`-bit structured nonce output compatible with `rtl/ascon/ascon_init.sv`

---

## 2. Counter & 128-Bit Nonce Construction
- **Parameters:** `NUM_KEYS = 8`, `NUM_REQS = 3`, `CTR_WIDTH = 64` (parameterized to `4` in boundary tests), `DOMAIN_ID = 16'h5343` (`"SC"`).
- **128-bit Output (`nonce_o` when `nonce_valid_o == 1`):**
  - `nonce_o[127:112]`: `DOMAIN_ID` (`16` bits)
  - `nonce_o[111:108]`: `{2'b00, req_id_q}` (`4` bits)
  - `nonce_o[107:104]`: `{1'b0, key_id_q}` (`4` bits)
  - `nonce_o[103:96]`: `8'h00` (reserved)
  - `nonce_o[95:64]`: `epoch_q` (`32` bits `key_epoch_i`)
  - `nonce_o[63:0]`: zero-extended `issued_ctr_q` (`64` bits)

---

## 3. Interface & Handshake Timing

| Signal | Dir | Width | Description |
|---|---|---:|---|
| `clk_i`, `rst_ni` | In | 1 | Rising-edge clock, synchronous active-low reset |
| `req_valid_i`, `req_ready_o` | In/Out | `NUM_REQS` | Per-requester request & 1-cycle grant in `ST_CHECK` |
| `req_key_id_i` | In | `NUM_REQS*3` | Target key slot (`0..7`) per requester |
| `req_auth_mask_i` | In | `NUM_REQS` | Authorized requester enable bitmask |
| `key_valid_i`, `rekey_pulse_i` | In | `NUM_KEYS` | Key slot validity & per-key rekey reset pulse |
| `key_epoch_i` | In | 32 | Active key epoch from `key_manager` |
| `persist_valid_i` | In | 1 | Post-reset persistence / session-freshness policy |
| `nonce_o`, `nonce_valid_o`, `nonce_ack_i` | Out/Out/In | 128/1/1 | Consumer handshake; `nonce_o` held stable until `nonce_ack_i` |
| `busy_o`, `done_o` | Out | 1/1 | Allocator busy (`fsm_q != ST_IDLE`) & 1-cycle completion pulse |
| `overflow_o`, `sec_err_o`, `err_code_o` | Out | `NUM_KEYS`/1/3 | Sticky per-key overflow, 1-cycle error pulse, reason code |

**Cycle-by-Cycle Behavior:**
1. **`ST_IDLE`:** Round-robin arbiter selects winning `req_valid_i[r]`, latches `req_id_q`, `key_id_q`, `epoch_q`, enters `ST_CHECK`.
2. **`ST_CHECK`:** If `req_valid_i[req_id_q]` dropped, returns cleanly to `ST_IDLE`. Checks `req_auth_mask_i`, `key_valid_i`, `persist_valid_i || rekeyed_q`, and `exhausted_q || overflow_q`. On pass, pulses `req_ready_o[req_id_q]` for 1 cycle and enters `ST_RESERVE`.
3. **`ST_RESERVE`:** Captures `issued_ctr_q <= ctr_q[k]`. If `ctr_q[k] == CTR_MAX`, sets `exhausted_q[k] <= 1`; otherwise increments `ctr_q[k]`. Asserts `nonce_valid_o <= 1` and enters `ST_ISSUE`.
4. **`ST_ISSUE`:** Holds `nonce_o` and `nonce_valid_o` stable until `nonce_ack_i == 1`, then pulses `done_o` in `ST_COMPLETE` -> `ST_IDLE`.

---

## 4. Reset, Persistence & Day 17 Scope
- **Limitation:** Baseline FPGA/simulation flip-flops reset to `0` on `rst_ni == 0`. `nonce_manager` enforces fail-closed behavior (`ERR_NO_PERSIST`) when `persist_valid_i == 0` until `rekey_pulse_i[k]` arms the slot.
- **Ascon Boundary:** Verified direct connection from `nonce_o` into `ascon_init.nonce_i[127:0]` without modifying `rtl/ascon/*.sv`.
- **Deferred to Day 17:** Advanced duplicate-history checks, exhaustion stress/fault recovery, and persistent-state failure injection.
