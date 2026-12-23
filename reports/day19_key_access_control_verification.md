# Day 19 Verification Report — Secure Key Provisioning & Access Control

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Primary Testbench:** `tb/security/tb_key_access_controller.sv`

---

## 1. Exact Simulation Command
```powershell
iverilog -g2012 -Wall -o tb_key_access_controller.vvp rtl/nonce_manager/nonce_manager.sv rtl/key_manager/key_manager.sv rtl/key_manager/key_access_controller.sv tb/security/tb_key_access_controller.sv
vvp tb_key_access_controller.vvp
```

## 2. Unit & Integration Results (`tb_key_access_controller.sv`)
- **Total Checks:** `33` (`0` Failures, `0` Compiler Warnings)
- **Covered Categories:**
  - **Authorized Operations:** Initial key provisioning (`REQ_SEC_CTRL + PRIV_SEC_ADMIN`), authorized crypto encrypt (`REQ_CPU_CORE + PRIV_TRUSTED`) triggering `nonce_manager`, slot lock (`OP_LOCK_KEY`), and invalidation (`OP_INVAL_KEY`) (`PASS`).
  - **Unauthorized Operations (`9` cases):** CPU load (`EVT_UNAUTH_LOAD`), missing `hw_auth_valid_i` (`EVT_NO_HW_AUTH`), CPU invalidate (`EVT_UNAUTH_INVAL`), DMA lock (`EVT_UNAUTH_LOCK`), untrusted crypto (`EVT_UNAUTH_CRYPTO`), invalid key crypto (`EVT_UNAUTH_CRYPTO`), `REQ_UNTRUSTED` (`EVT_INVALID_REQ_ID`), `PRIV_INVALID` (`EVT_INVALID_PRIV`), invalid opcode (`EVT_INVALID_OP`), and locked-slot load (`EVT_BUSY_OR_LOCKED`) (`PASS`).
  - **Adversarial & Isolation Checks:** Active key preserved unchanged across all denials; `denied_count_o` tracks denials; unauthorized `event_clear_i` ignored; mid-capture field-mutation escalation denied (`PASS`).
  - **Concurrent Invariant Monitor:** Verified zero gated outputs (`km_*_req_o`, `crypto_auth_grant_o`, `nonce_req_trigger_o`) assert during `access_denied_o` (`PASS`).

## 3. Defects Discovered & Corrected
- **Defect Found During Integration:** `rtl/key_manager/key_manager.sv` registered `load_done_q` internally but omitted `assign key_load_done_o = load_done_q;`, leaving `key_load_done_o` undriven (`x`) and stalling `key_access_controller.ST_EXEC_WAIT`.
- **Correction:** Added `assign key_load_done_o = load_done_q;` in `rtl/key_manager/key_manager.sv:259` and re-ran both `tb_key_manager` (`31/31`) and `tb_key_access_controller` (`33/33`).

## 4. Full Day 7–19 Regression Results

| Suite | Testbenches | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16–17 Nonce Manager | `2` (`tb_nonce_manager*.sv`) | 0 | 59 | 0 |
| Day 18 Key Manager | `1` (`tb/security/tb_key_manager.sv`) | 0 | 31 | 0 |
| Day 19 Key Access Control | `1` (`tb/security/tb_key_access_controller.sv`) | 0 | 33 | 0 |
| **Total** | **13 / 13 Testbenches** | **0** | **744** | **0** |

## 5. Known Limitations
- Baseline `cpu_core` lacks RISC-V `M/S/U` privilege CSRs; access control relies on `hw_auth_valid_i` / `priv_level_i` from the security controller boundary.
- `verilator`/`yosys` are not installed on `PATH`.
