# Day 16 Verification Report — Secure Nonce Manager

**Project:** SecureCore-RV32I  
**Simulator:** `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` + `vvp`  
**Testbench:** `tb/security/tb_nonce_manager.sv`

---

## 1. Exact Simulation Commands
```powershell
iverilog -g2012 -Wall -o tb_nonce_manager.vvp rtl/ascon/ascon_state.sv rtl/ascon/ascon_round.sv rtl/ascon/ascon_permutation.sv rtl/ascon/ascon_init.sv rtl/nonce_manager/nonce_manager.sv tb/security/tb_nonce_manager.sv
vvp tb_nonce_manager.vvp
```

## 2. Unit & Integration Results (`tb_nonce_manager.sv`)
- **Total Checks:** `30` (`0` Failures, `0` Compiler Warnings)
- **Covered Categories:**
  - **Reset & Initial State:** `busy_o=0`, `done_o=0`, `nonce_valid_o=0`, `nonce_o=0`, `sec_err_o=0` (`PASS`).
  - **Production 64-bit Format & `ascon_init` Compatibility:** Verified `{16'h5343, 4'h0, 4'h2, 8'h00, epoch=1, ctr=0}` and direct `ascon_init` completion (`PASS`).
  - **Handshake & Backpressure:** Held `req_valid` (single `req_ready` pulse), withdrawn `req_valid` in `ST_CHECK` (clean return to `ST_IDLE`), 4-cycle `nonce_ack_i=0` stall (`nonce_o` stable) (`PASS`).
  - **Security Rejections:** Unauthorized requester (`ERR_UNAUTH`), invalid key (`ERR_BAD_KEY`), fail-closed post-reset (`ERR_NO_PERSIST`), and post-rekey recovery (`PASS`).
  - **4-bit Boundary & Exhaustion (`CTR_WIDTH=4`):** All `16` nonces (`0..15`) verified unique, final `CTR_MAX=15` permitted, `17th` request rejected with `ERR_OVERFLOW`, `overflow_o[0]==1`, zero wraparound, independent key slot `1` unaffected (`PASS`).
  - **Mid-Op Reset & Concurrent Monitors:** Reset during `ST_ISSUE` clears `nonce_valid_o`, `busy_o`, `nonce_o`; concurrent `always @(posedge clk)` monitors verified stall stability and sticky `overflow_o` (`PASS`).

## 3. Full Day 7–16 Regression Results

| Suite | Testbench | Warnings | Passed | Failed |
|---|---|---:|---:|---:|
| Day 7–14 Ascon Suite | `9` testbenches (`tb_ascon_*.sv`) | 0 | 621 | 0 |
| Day 16 Nonce Manager | `tb/security/tb_nonce_manager.sv` | 0 | 30 | 0 |
| **Total** | **10 / 10 Testbenches** | **0** | **651** | **0** |

## 4. Defects & Known Limitations
- **Testbench Warning Fixed:** Removed static variable initialization warning in `tb_nonce_manager.sv:375` (`bit dup = 1'b0;` -> `bit dup; dup = 1'b0;`).
- **Known Limitations:** Volatile counter registers do not persist across power loss (`persist_valid_i=0` fails closed until `rekey_pulse_i`); `verilator`/`yosys` not installed on `PATH`; full processor-wide MMIO integration and Day 17 duplicate/advanced overflow checks remain future work.
