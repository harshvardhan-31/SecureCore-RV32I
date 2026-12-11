# Day 7 — Ascon 320-bit State and Permutation RTL Implementation

## 1. Day 7 Objective
Implement and independently verify the foundational **NIST SP 800-232** Ascon cryptographic datapath components in `SecureCore-RV32I`:
1. The 320-bit internal state module (`rtl/ascon/ascon_state.sv`) storing five 64-bit words (`S0..S4`).
2. The single-round combinational permutation module (`rtl/ascon/ascon_round.sv`) implementing $p_C \rightarrow p_S \rightarrow p_L$.
3. The iterative permutation controller (`rtl/ascon/ascon_permutation.sv`) supporting `Ascon-p[12]` and `Ascon-p[8]`.
4. A self-checking SystemVerilog unit testbench (`tb/ascon/tb_ascon_permutation.sv`).

> [!NOTE]
> All RTL paths use the repository's existing `rtl/ascon/` and `tb/ascon/` directories established on Day 1 rather than creating duplicate `rtl/crypto/` or `tb/crypto/` folders.

---

## 2. NIST SP 800-232 Reference
- **Specification:** NIST SP 800-232 (*Ascon-Based Lightweight Cryptography Standards for Constrained Devices*, Final, August 2025).
- **Little-Endian Word/Byte Convention:** Within each 64-bit state word `S_i`, byte `0` occupies `[7:0]` (LSB), matching RV32I little-endian memory and NIST SP 800-232 Section 2.

---

## 3. Ascon 320-Bit State Architecture & Five 64-Bit Words
| State Word | Width | Role in Ascon-AEAD128 | Packed Slice in `state[319:0]` |
| :--- | :---: | :--- | :--- |
| `S0` | 64 bits | Rate word 0 | `state[319:256]` |
| `S1` | 64 bits | Rate word 1 | `state[255:192]` |
| `S2` | 64 bits | Capacity word 0 (receives round constant $c_r$) | `state[191:128]` |
| `S3` | 64 bits | Capacity word 1 | `state[127:64]` |
| `S4` | 64 bits | Capacity word 2 (receives domain separation bit 63) | `state[63:0]` |
| **Total** | **320 bits** | **Five 64-bit words** | **`{S0, S1, S2, S3, S4}`** |

---

## 4. RTL State Representation (`rtl/ascon/ascon_state.sv`)
- **Storage:** Five explicit 64-bit flip-flop registers (`s0_q`..`s4_q`) updated on `posedge clk_i`.
- **Priority:** `!rst_ni || clear_i` (zeroize to `0`) > `load_en_i` (`load_state_i`) > `update_en_i` (`next_state_i`) > hold.
- **Outputs:** Packed `state_o[319:0]` and individual `s0_o..s4_o[63:0]` ports for clean integration with both `ascon_round` and future Day 8+ AEAD datapaths.

---

## 5. Round Constant Addition ($p_C$ in `rtl/ascon/ascon_round.sv`)
- Round index `round_idx_i[3:0]` drives `rc = {4'hF - round_idx_i, round_idx_i}`.
  - `Ascon-p[12]`: `round_idx_i = 0..11` → `0xf0, 0xe1, 0xd2, 0xc3, 0xb4, 0xa5, 0x96, 0x87, 0x78, 0x69, 0x5a, 0x4b`.
  - `Ascon-p[8]`: `round_idx_i = 4..11` → `0xb4, 0xa5, 0x96, 0x87, 0x78, 0x69, 0x5a, 0x4b`.
- XORed into the least-significant byte of `S2`: `pc_s2 = s2 ^ {56'h0, rc}`.

---

## 6. Nonlinear Substitution Layer ($p_S$ in `rtl/ascon/ascon_round.sv`)
Implements the 64-wide bit-sliced 5-bit S-box:
1. Pre-mix: `x0 = pc_s0 ^ pc_s4`, `x2 = pc_s2 ^ pc_s1`, `x4 = pc_s4 ^ pc_s3`.
2. Core nonlinear layer: `t[i] = x[i] ^ ((~x[(i+1)%5]) & x[(i+2)%5])`.
3. Post-mix: `ps_s1 = t1 ^ t0`, `ps_s0 = t0 ^ t4`, `ps_s3 = t3 ^ t2`, `ps_s2 = ~t2`, `ps_s4 = t4`.

---

## 7. Linear Diffusion Layer ($p_L$ in `rtl/ascon/ascon_round.sv`)
Uses unsigned 64-bit circular right-rotation `rotr64(x, n) = (x >> n) | (x << (64 - n))`:
- `pl_s0 = ps_s0 ^ rotr64(ps_s0, 19) ^ rotr64(ps_s0, 28)`
- `pl_s1 = ps_s1 ^ rotr64(ps_s1, 61) ^ rotr64(ps_s1, 39)`
- `pl_s2 = ps_s2 ^ rotr64(ps_s2,  1) ^ rotr64(ps_s2,  6)`
- `pl_s3 = ps_s3 ^ rotr64(ps_s3, 10) ^ rotr64(ps_s3, 17)`
- `pl_s4 = ps_s4 ^ rotr64(ps_s4,  7) ^ rotr64(ps_s4, 41)`

---

## 8. Permutation Architecture & Module Hierarchy (`rtl/ascon/ascon_permutation.sv`)
- **Architecture Choice:** **Iterative 1-round-per-cycle** (`ascon_permutation` instantiating `ascon_state` + `ascon_round`). Chosen over fully unrolled to keep combinational critical path short and area compact for the RV32I SoC (area/timing to be quantified during Week 6 synthesis).

```mermaid
flowchart LR
    IN["state_i[319:0]\nstart_i, rounds_12_i"] --> CTRL["Round Counter & Control FSM\n(round_idx_q: 0..11 or 4..11)"]
    CTRL -->|"load_en_i / update_en_i"| STATE["ascon_state\n(320-bit s0_q..s4_q)"]
    STATE -->|"state_o[319:0]"| ROUND["ascon_round\n(p_C -> p_S -> p_L)"]
    ROUND -->|"round_out[319:0]"| STATE
    STATE --> OUT["state_o[319:0], busy_o, done_o"]
```

---

## 9. Interface and Handshake Description (`ascon_permutation`)
- **Inputs:** `clk_i`, `rst_ni`, `clear_i`, `start_i`, `rounds_12_i` (`1`=12 rounds, `0`=8 rounds), `state_i[319:0]`.
- **Outputs:** `busy_o`, `done_o`, `state_o[319:0]`.
- **Handshake Rules:**
  - `start_i` is accepted **only** when `!busy_o && !clear_i` (ignored while `busy_o == 1`).
  - `state_i` is captured into `ascon_state` on `start_i && !busy_o`, asserting `busy_o <= 1`.
  - `Ascon-p[12]` executes 12 rounds (`round_idx_q = 0..11`); `Ascon-p[8]` executes 8 rounds (`4..11`).
  - On `round_idx_q == 11`, `busy_o <= 0` and `done_o` pulses high for **1 clock cycle** while `state_o` holds the final permuted state.
  - `!rst_ni` or `clear_i` aborts immediately and clears `state_o`, `busy_o`, and `done_o` to `0`.

---

## 10. Testbench Architecture, Verification & Results (`tb/ascon/tb_ascon_permutation.sv`)
- Self-checking SystemVerilog testbench with an **independent** NIST SP 800-232 reference model (`ref_round`, `ref_perm`).
- **Executed in `Icarus Verilog 12.0` (`iverilog -g2012 -Wall`) + `vvp`:** **29 / 29 Tests Passed, 0 Failures, 0 Warnings** (details in [day7_ascon_verification.md](../reports/day7_ascon_verification.md)).

---

## 11. Known Limitations, Design Decisions & Day 8 Preparation
- **Limitations:** Full AEAD FSM (Initialization, AD, PT/CT, Finalization, Tag check), NIST SP 800-232 KAT vectors, and MMIO wrapper are not implemented yet (planned Days 8–13). Synthesis/timing has not been run yet (Week 6).
- **Day 8 Preparation:** Day 8 will build the Ascon-AEAD128 initialization and control datapath on top of `ascon_permutation` using `state_i = {64'h0000_1000_808C_0001, key_i, nonce_i}`, `rounds_12_i = 1'b1`, and post-init key XOR into `S3..S4`.

---

## 12. Day 7 Completion Checklist
- [x] Existing repository inspected.
- [x] Day 6 documentation reviewed.
- [x] NIST SP 800-232 consulted.
- [x] 320-bit state representation documented.
- [x] Five 64-bit state words implemented.
- [x] State reset behavior implemented.
- [x] State load/update behavior implemented.
- [x] Round constant logic implemented.
- [x] Nonlinear substitution implemented.
- [x] Linear diffusion implemented.
- [x] Permutation-round structure implemented.
- [x] Permutation controller implemented.
- [x] Unit testbench created.
- [x] State loading tested.
- [x] Round transformation tested.
- [x] Permutation output checked against independent expected results.
- [x] Control and handshake behavior tested.
- [x] Simulation results documented.
- [x] README and roadmap reviewed.
- [x] Exactly three meaningful Git commits created.
- [x] Final Git status inspected.
- [ ] Remote synchronization verified (verified upon push).
