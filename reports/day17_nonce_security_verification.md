# Day 17 Verification Report — Nonce Overflow & Duplicate Protection

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Primary Testbench:** `tb/security/tb_nonce_manager_security.sv`

---

## 1. Exact Simulation Commands
```powershell
iverilog -g2012 -Wall -o tb_nonce_manager_security.vvp rtl/nonce_manager/nonce_manager.sv tb/security/tb_nonce_manager_security.sv
vvp tb_nonce_manager_security.vvp
```

## 2. Adversarial & Fault-Injection Results (`tb_nonce_manager_security.sv`)
- **Total Checks:** `29` (`0` Failures, `0` Compiler Warnings)
- **Overflow Boundary (`CTR_WIDTH=4`):**
  - Penultimate (`14`): `exhausted_o[0]==0`, `overflow_o[0]==0` (`PASS`)
  - Final (`15`): accepted, `ctr==15`, `exhausted_o[0]==1`, `overflow_o[0]==0` (`PASS`)
  - Post-exhaustion (`16th`, `17th`): rejected with `ERR_OVERFLOW(3)`, sticky `overflow_o[0]==1` (`PASS`)
- **Duplicate & Integrity Fault Injection:**
  - Counter rollback (`ctr_q[0]` + `shadow_ctr_q[0]` forced to `0`): `ERR_DUPLICATE(5)`, `dup_detect_o==1`, `sec_fault_o==1` sticky (`PASS`)
  - Sticky `sec_fault_o` immune to `rekey_pulse_i` and blocks other key slots (`PASS`)
  - Shadow counter mismatch (`shadow_ctr_q[1]` corrupted): `ERR_INTEGRITY(6)`, `sec_fault_o==1` (`PASS`)
  - Illegal FSM jump into `ST_RESERVE` without `req_accepted_q`: traps to `ST_SEC_FAULT`, `nonce_valid_o==0` (`PASS`)
- **Reset & Recovery:**
  - `rst_ni` clears `sec_fault_o`/`dup_detect_o` and enters fail-closed `ERR_NO_PERSIST(4)` when `persist_valid_i=0`; `rekey_pulse_i` arms slot (`PASS`)
  - Reset during `ST_CHECK` clears `busy_o` and `nonce_valid_o` (`PASS`)
- **Concurrent Monitor:** Verified `nonce_valid_o` is never asserted while `sec_fault_o==1` (`PASS`).

## 3. Full Day 7–17 Regression Results

| Suite | Testbenches | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16 Nonce Manager | `tb/security/tb_nonce_manager.sv` | 0 | 30 | 0 |
| Day 17 Nonce Security | `tb/security/tb_nonce_manager_security.sv` | 0 | 29 | 0 |
| **Total** | **11 / 11 Testbenches** | **0** | **680** | **0** |

## 4. Defects, Coverage & Limitations
- **Testbench Compile Fix:** Updated `u_dut.fsm_q = 3'd2` to `u_dut.fsm_q = u_dut.ST_RESERVE` for SystemVerilog enum type safety in `tb_nonce_manager_security.sv:216`.
- **Coverage:** Functional coverage (`covergroup`) is not supported in Icarus Verilog 12.0 (`NOT RUN`).
- **Known Limitations:** 1-deep per-key duplicate window detects non-monotonicity/rollback relative to the last issued `(ctr, epoch)`, not arbitrary historical repeats across power cycles; `verilator`/`yosys` are not installed on `PATH`.
