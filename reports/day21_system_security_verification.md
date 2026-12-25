# Day 21 Verification Report — System-Level Security & Adversarial Testing

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Primary Testbench:** `tb/security/tb_secure_subsystem_security.sv`

---

## 1. Day 20 Integration Assessment
- **Connected Modules (`9`):** `key_access_controller`, `key_manager`, `nonce_manager`, `ascon_init`, `ascon_ad`, `ascon_encrypt`, `ascon_decrypt`, `ascon_finalize`, `ascon_auth_controller` inside `rtl/integration/secure_subsystem_top.sv` — **PASS**.
- **Unimplemented SoC Components:** `security_monitor`, `fault_detector`, and Slave 5 MMIO wrapper (`bus_interconnect.sv` <-> `secure_subsystem_top.sv`) — **NOT IMPLEMENTED**.

## 2. Security Finding & Fix Implemented
- **Finding `F-21-01` (Medium — Fixed):** `secure_subsystem_top.sv` latched `crypto_is_decrypt_i`, `crypto_key_id_i`, and `crypto_req_id_i` in `ST_IDLE`, but passed live `crypto_priv_i` and `crypto_hw_auth_i` into `u_kac` during `ST_AUTH_WAIT`.
- **Fix:** Added `active_priv_q` and `active_hw_auth_q` registers latched at `ST_IDLE` acceptance (`rtl/integration/secure_subsystem_top.sv`) and verified with an adversarial mid-flight escalation test (`F-21-01: mid-flight priv escalation rejected` — **PASS**).

## 3. Adversarial & Invariant Results (`tb_secure_subsystem_security.sv`)
- **Total Checks:** `23` (`0` Failures, `0` Compiler Warnings)
- **Verified Scenarios:**
  - Mid-flight privilege escalation (`F-21-01`) rejected with `0` nonce allocation (`PASS`).
  - Baseline encryption + backpressure-stalled authenticated decryption (`25B` recovered) (`PASS`).
  - Key-management attack: `cmd_ready_o == 0` blocks invalidation during active encryption; encryption finishes cleanly (`PASS`).
  - Authentication attacks: tampered CT, tampered AD, and wrong nonce all trigger `auth_failure_o==1` with `0` bytes released, followed by clean valid decryption recovery (`PASS`).
  - Nonce exhaustion (`u_exh`, `NM_CTR_WIDTH=4`): `16` encryptions succeed (`nonce_exhausted_o[0]==1`), `17th` blocked (`error_o==1`, `nonce_overflow_o[0]==1`) (`PASS`).
  - Protocol attacks: withdrawn command leaves `key_valid[0]==1`; mid-decryption reset clears `msg_out_valid_o`, `auth_valid_o`, `key_valid_o` (`PASS`).
- **Concurrent Monitors:** `done && error`, pre-auth `msg_out_valid`, `init_start` without valid key, encrypt `init_start` without `alloc_nonce_valid`, and `auth_ok && auth_fail` all remained `0` (`PASS`).

## 4. Full Day 7–21 Regression Results

| Suite | Testbenches | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16–17 Nonce Manager | `2` (`tb_nonce_manager*.sv`) | 0 | 59 | 0 |
| Day 18 Key Manager | `1` (`tb/security/tb_key_manager.sv`) | 0 | 31 | 0 |
| Day 19 Key Access Control | `1` (`tb/security/tb_key_access_controller.sv`) | 0 | 33 | 0 |
| Day 20 Subsystem Integration | `1` (`tb/security/tb_secure_subsystem_integration.sv`) | 0 | 34 | 0 |
| Day 21 System Security | `1` (`tb/security/tb_secure_subsystem_security.sv`) | 0 | 23 | 0 |
| **Total** | **15 / 15 Testbenches** | **0** | **801** | **0** |

## 5. Remaining Limitations & Tooling
- `verilator` linting, formal SVA proofs, and `yosys` synthesis are **NOT RUN** (`NOT FOUND` on `PATH`).
- Volatile flip-flops do not persist across power loss; `security_monitor` (Day 22) and `fault_detector` (Week 5) are not yet implemented.
