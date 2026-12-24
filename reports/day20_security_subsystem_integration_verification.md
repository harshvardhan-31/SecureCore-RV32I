# Day 20 Verification Report — Security Subsystem Integration

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Primary Testbench:** `tb/security/tb_secure_subsystem_integration.sv`

---

## 1. Exact Simulation Command
```powershell
iverilog -g2012 -Wall -o tb_secure_subsystem_integration.vvp rtl/ascon/*.sv rtl/nonce_manager/nonce_manager.sv rtl/key_manager/*.sv rtl/integration/secure_subsystem_top.sv tb/security/tb_secure_subsystem_integration.sv
vvp tb_secure_subsystem_integration.vvp
```

## 2. Integration Results (`tb_secure_subsystem_integration.sv`)
- **Total Checks:** `34` (`0` Failures, `0` Compiler Warnings)
- **Functional & Cryptographic Checks:**
  - Reset & initial state (`busy_o==0`, `key_valid_o==0`) (`PASS`)
  - Authorized key provisioning (`OP_LOAD_KEY` -> `key_valid[0]==1`, `key_epoch==1`) (`PASS`)
  - Authorized Encryption #1 (`AD=11B`, `PT=25B`): allocates `nonce_0`, ciphertext & tag match independent NIST SP 800-232 reference model (`PASS`)
  - Authorized Decryption #1 (valid tag): `auth_success_o==1`, `25B` recovered plaintext matches original (`PASS`)
  - Authorized Encryption #2: allocates distinct `nonce_1 != nonce_0` (`PASS`)
  - Key replacement (`key_epoch==2`) + encryption tag cross-check (`PASS`)
  - Authorized invalidation (`key_valid[0]==0`) blocks subsequent encryption (`PASS`)
- **Adversarial & Reset Checks:**
  - Encryption before key load rejected, no nonce allocated (`PASS`)
  - Unauthorized CPU key load denied, `key_valid` unchanged (`PASS`)
  - Unauthorized untrusted encryption rejected (`PASS`)
  - Tampered-tag decryption: `auth_failure_o==1`, `0` bytes released (`PASS`)
  - Mid-operation reset during encryption clears `busy_o`, `done_o`, `msg_out_valid_o`, `tag_valid_o` (`PASS`)
- **Concurrent Invariants:** `done && error` never simultaneous; `msg_out_valid` never high during decryption while `!auth_success_o` (`PASS`).

## 3. Defects Discovered & Corrected
1. `secure_subsystem_top.sv` initially used `typedef enum` for `fsm_q`, causing 2 `iverilog -Wall` implicit-wire warnings in port expressions; replaced with `localparam logic [3:0]` (`0` warnings).
2. `secure_subsystem_top.sv` omitted continuous `assign` statements for `key_valid_o`, `key_locked_o`, and `key_epoch_o`; added them and re-verified (`34/34` PASS).

## 4. Full Day 7–20 Regression Results

| Suite | Testbenches | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16–17 Nonce Manager | `2` (`tb_nonce_manager*.sv`) | 0 | 59 | 0 |
| Day 18 Key Manager | `1` (`tb/security/tb_key_manager.sv`) | 0 | 31 | 0 |
| Day 19 Key Access Control | `1` (`tb/security/tb_key_access_controller.sv`) | 0 | 33 | 0 |
| Day 20 Subsystem Integration | `1` (`tb/security/tb_secure_subsystem_integration.sv`) | 0 | 34 | 0 |
| **Total** | **14 / 14 Testbenches** | **0** | **778** | **0** |

## 5. Known Limitations
- SoC MMIO Slave 5 wrapper (`bus_interconnect.sv` <-> `secure_subsystem_top.sv`) and `security_monitor`/`fault_detector` RTL are not yet implemented.
- Quarantine depth is `8` beats (`128 B`). `verilator`/`yosys` are not installed on `PATH`.
