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
