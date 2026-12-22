# Day 18 Verification Report — Secure Key Manager

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Primary Testbench:** `tb/security/tb_key_manager.sv`

---

## 1. Exact Simulation Command
```powershell
iverilog -g2012 -Wall -o tb_key_manager.vvp rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_init.sv rtl/nonce_manager/nonce_manager.sv rtl/key_manager/key_manager.sv tb/security/tb_key_manager.sv
vvp tb_key_manager.vvp
```

## 2. Unit & Integration Results (`tb_key_manager.sv`)
- **Total Checks:** `31` (`0` Failures, `0` Compiler Warnings)
- **Covered Categories:**
  - **Reset & No-Key Gating:** `active_key_valid_o==0`, `active_key_o==0`, `key_epoch_o==0`, and `nonce_manager` rejects (`PASS`).
  - **Partial-Load & Abort Protection:** 1-word load keeps slot invalid; `key_load_abort_i` asserts `ERR_ABORTED(3)` and zeroizes `staging_key_q` (`PASS`).
  - **Complete 4-Word Provisioning & Ascon-Init:** Atomic commit sets `key_valid_o[0]=1`, `key_epoch_o=1`, pulses `rekey_pulse_o[0]=1`, `nonce_manager` allocates `(epoch=1, ctr=0)`, and `ascon_init` completes (`PASS`).
  - **Overwrite & Lock Protection:** Overwrite while `crypto_busy_i==1` rejected with `ERR_IN_USE(2)`; locked slot overwrite rejected with `ERR_LOCKED(1)` (`PASS`).
  - **Invalidation & Zeroization:** Deferred invalidation while busy holds key valid until `!crypto_busy_i`, then clears `key_slots_q[0]` and asserts `key_zeroized_o[0]=1`; `zeroize_all_i` clears all 8 slots (`PASS`).
  - **Concurrent Invariant Monitors:** Verified `active_key_o == 0` when invalid and `active_key_o` stability during `crypto_busy_i` (`PASS`).

## 3. Full Day 7–18 Regression Results

| Suite | Testbenches | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16–17 Nonce Manager | `2` (`tb_nonce_manager*.sv`) | 0 | 59 | 0 |
| Day 18 Key Manager | `1` (`tb/security/tb_key_manager.sv`) | 0 | 31 | 0 |
| **Total** | **12 / 12 Testbenches** | **0** | **711** | **0** |

## 4. Known Limitations & Unverified Claims
- Volatile flip-flop storage does not persist across power loss or provide physical remanence/probing/side-channel resistance.
- Day 19 access-control / MMIO privilege gating is not yet implemented; `verilator`/`yosys` are not installed on `PATH`.
