# Comprehensive Technical Verification Audit — SecureCore-RV32I (Day 6 to Day 13)

**Project:** SecureCore-RV32I — Design and Verification of an Attack-Aware Self-Protecting RV32I RISC-V Processor with Cryptographic Acceleration, Intelligent Nonce Management and Runtime Security Verification  
**Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I  
**Branch / Revision Audited:** `main` @ `ccd1fcc` (synchronized with `origin/main`)  
**Cryptographic Authority:** NIST SP 800-232 (August 2025), *Ascon-Based Lightweight Cryptography Standards for Constrained Devices* (`Ascon-AEAD128`)  
**Audit Mode:** Independent static inspection + fresh `iverilog -g2012 -Wall` / `vvp` execution + Git history verification (no RTL edits, no history rewrites, no GitHub push)

---

## A. Executive Summary

| Audit Dimension | Classification | Summary |
|---|---|---|
| **Overall Day 6–13 Cryptographic Datapath** | **PASS** | All 11 Ascon RTL modules (`rtl/ascon/*.sv`) are implemented, compile cleanly with zero `-Wall` warnings, and pass `380/380` self-checking simulation assertions across `8/8` testbenches. |
| **NIST SP 800-232 Algorithmic Alignment** | **PASS** | `IV = 64'h0000_1000_808C_0001`, 320-bit state `{S0..S4}`, `p[12]`/`p[8]` round constants, S-box, linear diffusion, little-endian `0x01` padding, domain separation (`S4 ^= 64'h8000_0000_0000_0000`), and finalization key injection/tag extraction match NIST SP 800-232. |
| **External NIST KAT Vector Cross-Check** | **NOT VERIFIED** | Testbenches verify against an independent SystemVerilog NIST SP 800-232 reference model inside each testbench, not yet against externally parsed official NIST SP 800-232 KAT vectors (scheduled for Day 14). |
| **Security Controls (Day 13)** | **PARTIAL** | Constant-time tag compare (`ascon_tag_verify`), pre-auth quarantine (`ascon_plaintext_guard`), and failure zeroization work as specified, but quarantine depth is fixed at `DEPTH=8` beats (`128 B`) and `sec_auth_fail_event_o` is not yet wired to `security_monitor` / `interrupt_controller`. |
| **Documentation & Roadmap Consistency** | **PARTIAL** | All `README.md`, `docs/*.md`, and `reports/*.md` files exist with zero broken links, but two stale text entries remain: `README.md` line 123 still states `Phase: Day 6`, and `docs/six_week_roadmap.md` line 20 still lists Day 9 as `43/43` instead of `60/60`. |
| **Git History & Baseline Integrity** | **PARTIAL** | Working tree is clean, `main` matches `origin/main`, baseline SoC RTL (`rtl/riscv_core`, `rtl/memory`, `rtl/bus`, `rtl/peripherals`, `rtl/integration`) has **0** changes since Day 5 (`4acdc35`), and Days 6–8 & 10–13 each have 3 meaningful commits; **Day 9 has 4 commits** due to a follow-up edge-case verification commit (`273db09`). |
| **Linting & Synthesis (`verilator`, `yosys`)** | **BLOCKED** | `verilator`, `yosys`, `make`, and `riscv64-unknown-elf-gcc` are not installed on `PATH` in this environment. |

**Day 14 Readiness Verdict:** **READY WITH LIMITATIONS** (see Section L).

---

## B. Day-by-Day Verification Table (Day 6 to Day 13)

| Day | Scope | Primary Deliverables | Testbench & Observed Result | Commits | Status |
|---|---|---|---|---|---|
| **Day 6** | NIST SP 800-232 & Ascon-AEAD128 fundamentals | `docs/day6_ascon_fundamentals.md`, `docs/six_week_roadmap.md`, `README.md` | Documentation-only day (no RTL) | 3 (`286b466`, `2cbe9fe`, `bd713f6`) | **PASS** |
| **Day 7** | 320-bit state & permutation (`p[12]` / `p[8]`) | `rtl/ascon/ascon_state.sv`, `ascon_round.sv`, `ascon_permutation.sv`, `docs/day7_ascon_state_permutation.md`, `reports/day7_ascon_verification.md` | `tb/ascon/tb_ascon_permutation.sv`: **29/29 PASS** | 3 (`861b9a1`, `c8ceb83`, `8c00ef3`) | **PASS** |
| **Day 8** | Ascon-AEAD128 initialization | `rtl/ascon/ascon_init.sv`, `docs/day8_ascon_initialization.md`, `reports/day8_ascon_verification.md` | `tb/ascon/tb_ascon_init.sv`: **16/16 PASS** | 3 (`2890d96`, `9ded5b8`, `4f65fe4`) | **PASS** |
| **Day 9** | Associated-data (AD) absorption & domain sep | `rtl/ascon/ascon_ad.sv`, `docs/day9_ascon_associated_data.md`, `reports/day9_ascon_verification.md` | `tb/ascon/tb_ascon_ad.sv`: **60/60 PASS** | 4 (`0b7aa2f`, `d6dbdb3`, `2f1efcc`, `273db09`) | **PARTIAL** *(4 commits vs 3; roadmap says `43/43`)* |
| **Day 10** | Plaintext processing & encryption datapath | `rtl/ascon/ascon_encrypt.sv`, `docs/day10_ascon_plaintext_encryption.md`, `reports/day10_ascon_encryption_verification.md` | `tb/ascon/tb_ascon_encrypt.sv`: **69/69 PASS** | 3 (`c4aac60`, `8066606`, `105b22b`) | **PASS** |
| **Day 11** | Ciphertext absorption & decryption datapath | `rtl/ascon/ascon_decrypt.sv`, `docs/day11_ascon_ciphertext_decryption.md`, `reports/day11_ascon_decryption_verification.md` | `tb/ascon/tb_ascon_decrypt.sv`: **73/73 PASS** | 3 (`1e4cdbc`, `c7cf582`, `b2d1c22`) | **PASS** |
| **Day 12** | Finalization & 128-bit tag generation | `rtl/ascon/ascon_finalize.sv`, `docs/day12_ascon_finalization.md`, `reports/day12_ascon_finalization_verification.md` | `tb/ascon/tb_ascon_finalize.sv`: **55/55 PASS** | 3 (`928e629`, `8732c78`, `99b0741`) | **PASS** |
| **Day 13** | Tag comparison & plaintext quarantine guard | `rtl/ascon/ascon_tag_verify.sv`, `ascon_plaintext_guard.sv`, `ascon_auth_controller.sv`, `docs/day13_ascon_authentication_verification.md`, `reports/day13_ascon_authentication_verification.md` | `tb/ascon/tb_ascon_tag_verify.sv`: **47/47 PASS**<br>`tb/ascon/tb_ascon_plaintext_guard.sv`: **31/31 PASS** | 3 (`b8f8145`, `04e187d`, `ccd1fcc`) | **PASS** |

---

## C. RTL Architecture Audit

1. **Directory Convention:** All Ascon RTL resides in `rtl/ascon/` and testbenches in `tb/ascon/`, matching the Day 1 repository structure (`README.md`) rather than `rtl/crypto/ascon/`.
2. **Module Inventory (`11` SystemVerilog modules in `rtl/ascon/`):**
   - `ascon_state.sv`: 320-bit state `{s0_q, s1_q, s2_q, s3_q, s4_q}` (`state[319:256]=S0` .. `state[63:0]=S4`), synchronous reset/clear priority (`!rst_ni || clear_i > load_en_i > update_en_i`).
   - `ascon_round.sv`: Pure combinational single-round transform (`p_C`, `p_S`, `p_L`).
   - `ascon_permutation.sv`: Iterative 1-round/cycle controller (`rounds_12_i=1` -> rounds `0..11`; `0` -> rounds `4..11`).
   - `ascon_init.sv`: Constructs `{IV, K0, K1, N0, N1}`, runs `Ascon-p[12]`, applies `S3 ^= K0`, `S4 ^= K1`.
   - `ascon_ad.sv`: 128-bit streaming AD absorption (`ad_empty_i`, `ad_last_i`, `ad_byte_count_i`), `Ascon-p[8]`, `ST_PAD_EXTRA` for exact 16B multiples, domain separation `S4 ^= 64'h8000_0000_0000_0000`.
   - `ascon_encrypt.sv`: 128-bit streaming PT->CT (`pt_empty_i`), `mask_ct_block()` zeroes padding bytes, `Ascon-p[8]` after full blocks, `ST_PAD_EXTRA` (`S0 ^= 1`, no trailing `p[8]`).
   - `ascon_decrypt.sv`: 128-bit streaming CT->quarantine FIFO (`STAGING_DEPTH=8`), `auth_pt_valid_o=1'b0` permanently, `quarantine_discard_i` zeroizes FIFO.
   - `ascon_finalize.sv`: `S2 ^= K0`, `S3 ^= K1`, `Ascon-p[12]`, `tag_out = {S4 ^ K1, S3 ^ K0}`.
   - `ascon_tag_verify.sv`: Fixed 2-cycle latency full-width `exp_tag_q ^ rcv_tag_q`, `tags_match = ~(|tag_difference)`, mutually exclusive `auth_success_o` / `auth_failure_o`.
   - `ascon_plaintext_guard.sv`: `DEPTH=8` quarantine FIFO (`128 B`), `out_valid_o=0` until `auth_valid_i && auth_success_i`, `ST_DISCARD` zeroizes FIFO on auth failure.
   - `ascon_auth_controller.sv`: Coordinates `ascon_tag_verify` (with `cmp_clear` on `start_i`) and `ascon_plaintext_guard`.
3. **Baseline SoC Non-Interference:** `git diff --stat 4acdc35..HEAD -- rtl/riscv_core rtl/memory rtl/bus rtl/peripherals rtl/integration` returned **empty** (0 files modified).

---

## D. Cryptographic Correctness Audit (NIST SP 800-232)

| Parameter / Step | NIST SP 800-232 Requirement | Implemented RTL Behavior | Audit Verdict |
|---|---|---|---|
| **IV (`Ascon-AEAD128`)** | `0x00001000808c0001` | `IV = 64'h0000_1000_808C_0001` in `ascon_init.sv` | **PASS** |
| **Round Constants (`p_C`)** | `c_r = 0xf0 - r*0x0f` (`r=0..11`) XORed into `S2[7:0]` | `rc = {4'hF - round_idx_i, round_idx_i}` in `ascon_round.sv` | **PASS** |
| **Substitution (`p_S`) & Diffusion (`p_L`)** | 5-bit S-box + `rotr64` pairs `(19,28), (61,39), (1,6), (10,17), (7,41)` | Bit-sliced `p_S` + `rotr64` `p_L` in `ascon_round.sv` | **PASS** |
| **Initialization** | `p[12]` then `S[192:319] ^= K` | `S3 ^= key[63:0], S4 ^= key[127:64]` in `ascon_init.sv` | **PASS** |
| **AD Processing** | `p[8]` per block, `0x01` pad (incl. extra block on 16B multiple), domain sep `S4[63] ^= 1` | `ascon_ad.sv` `ST_PAD_EXTRA` + `S4 ^= 64'h8000_0000_0000_0000` | **PASS** |
| **Encryption / Decryption** | `p[8]` after non-final 128-bit blocks; no trailing `p[8]` after final padded block | `ascon_encrypt.sv` & `ascon_decrypt.sv` | **PASS** |
| **Finalization** | `S ^= (0^128 \|\| K \|\| 0^64)`, `p[12]`, `T = S[192:319] ^ K` | `S2 ^= K0, S3 ^= K1`, `p[12]`, `tag_out[63:0]=S3^K0, [127:64]=S4^K1` | **PASS** |

---

## E. Verification & Simulation Audit

All 8 Ascon testbenches were freshly recompiled and executed in this audit using `Icarus Verilog version 12.0 (devel) (s20150603-1110-g18392a46)` with `iverilog -g2012 -Wall` and `vvp`:

| Testbench | Compile (`-g2012 -Wall`) | Warnings | Executed Checks | Failures | Verdict |
|---|---|---:|---:|---:|---|
| `tb/ascon/tb_ascon_permutation.sv` | PASS (`exit=0`) | 0 | 29 | 0 | **PASS** |
| `tb/ascon/tb_ascon_init.sv` | PASS (`exit=0`) | 0 | 16 | 0 | **PASS** |
| `tb/ascon/tb_ascon_ad.sv` | PASS (`exit=0`) | 0 | 60 | 0 | **PASS** |
| `tb/ascon/tb_ascon_encrypt.sv` | PASS (`exit=0`) | 0 | 69 | 0 | **PASS** |
| `tb/ascon/tb_ascon_decrypt.sv` | PASS (`exit=0`) | 0 | 73 | 0 | **PASS** |
| `tb/ascon/tb_ascon_finalize.sv` | PASS (`exit=0`) | 0 | 55 | 0 | **PASS** |
| `tb/ascon/tb_ascon_tag_verify.sv` | PASS (`exit=0`) | 0 | 47 | 0 | **PASS** |
| `tb/ascon/tb_ascon_plaintext_guard.sv` | PASS (`exit=0`, requires all `rtl/ascon/*.sv`) | 0 | 31 | 0 | **PASS** |
| **Total (Ascon Suite)** | **8 / 8 PASS** | **0** | **380** | **0** | **PASS** |

**Verification Observations:**
- Compiling `tb_ascon_plaintext_guard.sv` with only the Day 13 RTL files fails elaboration because it instantiates `ascon_init`, `ascon_ad`, `ascon_encrypt`, `ascon_decrypt`, and `ascon_finalize` for E2E negative/positive tests; it requires `rtl/ascon/*.sv`.
- Reference vectors in Day 7–13 testbenches are generated by an independent SystemVerilog reference model inside the testbenches rather than externally parsed NIST SP 800-232 KAT files.

---

## F. Security Architecture Audit

- **Constant-Time Tag Comparison (`ascon_tag_verify.sv`):** Fixed 2-cycle latency regardless of mismatch bit position (verified at LSB bit 0, bit 64, MSB bit 127, half-tag, and all-zero vs all-ones). **PASS**.
- **Pre-Authentication Plaintext Isolation (`ascon_decrypt.sv`, `ascon_plaintext_guard.sv`):** `auth_pt_valid_o` is tied `0` in `ascon_decrypt.sv`, and `ascon_plaintext_guard.sv` holds `out_valid_o=0` until `auth_valid_i && auth_success_i`. **PASS**.
- **Zeroization on Authentication Failure (`ascon_plaintext_guard.sv`):** `ST_DISCARD` clears the quarantine FIFO and asserts `discarded_o` on `auth_failure_i`. **PASS**.
- **Buffer Capacity Limitation:** Quarantine FIFO depth is `DEPTH=8` (`128 B`); messages exceeding `128 B` assert `overflow_o`. **PARTIAL**.
- **Unimplemented Security Subsystems:** `key_manager`, `nonce_manager`, `security_monitor`, `fault_detector`, and wiring of `sec_auth_fail_event_o` to `interrupt_controller` remain future roadmap items (Weeks 3–5). **NOT VERIFIED / FUTURE**.

---

## G. SoC & Future Integration Audit

- `ascon_init`, `ascon_ad`, `ascon_encrypt`, `ascon_decrypt`, `ascon_finalize`, and `ascon_auth_controller` currently exist as modular phase blocks.
- A unified top-level `ascon_core` wrapper, MMIO register bank (`docs/day4_security_register_map.md`), and Slave 5 `bus_interconnect` integration (`docs/proposed_security_bus_integration.md`) are not yet implemented (planned for Week 6 / integration phase).

---

## H. Git & Repository Audit

- **Working Tree:** Clean (`nothing to commit, working tree clean`).
- **Branch & Remote:** `main` @ `ccd1fcc`, up to date with `origin/main` (`https://github.com/harshvardhan-31/SecureCore-RV32I.git`).
- **History Integrity:** No squashing, rebasing, amending, or rewriting observed; all daily commits are intact.
- **Commit Count Check (Expected 3 per day):**
  - Day 6: **3** (`286b466`, `2cbe9fe`, `bd713f6`) — PASS
  - Day 7: **3** (`861b9a1`, `c8ceb83`, `8c00ef3`) — PASS
  - Day 8: **3** (`2890d96`, `9ded5b8`, `4f65fe4`) — PASS
  - Day 9: **4** (`0b7aa2f`, `d6dbdb3`, `2f1efcc`, `273db09`) — **DISCREPANCY** (4th commit added for follow-up AD block/p[8]/33B edge-case verification; all 4 commits are meaningful)
  - Day 10: **3** (`c4aac60`, `8066606`, `105b22b`) — PASS
  - Day 11: **3** (`1e4cdbc`, `c7cf582`, `b2d1c22`) — PASS
  - Day 12: **3** (`928e629`, `8732c78`, `99b0741`) — PASS
  - Day 13: **3** (`b8f8145`, `04e187d`, `ccd1fcc`) — PASS

---

## I. Defect Register

| ID | Severity | Classification | Location | Observed Evidence | Impact |
|---|---|---|---|---|---|
| **DEF-01** | Low | **PARTIAL** | `README.md:123` | Line 123 states `Phase: Day 6 — Ascon-AEAD128 Fundamentals...` while line 5 states `Current phase: Day 13`. | Conflicting status summary in root README. |
| **DEF-02** | Low | **PARTIAL** | `docs/six_week_roadmap.md:20` | Day 9 entry lists `43/43 pass` while `tb_ascon_ad.sv` and `README.md:6` have `60/60 pass`. | Stale test count in roadmap. |
| **DEF-03** | Info | **PARTIAL** | Git history (`273db09`) | Day 9 has 4 commits instead of the 3-commit convention. | Minor process deviation (all 4 commits are substantive). |
| **DEF-04** | Medium | **PARTIAL** | `rtl/ascon/ascon_decrypt.sv`, `ascon_plaintext_guard.sv`, `ascon_auth_controller.sv` | Quarantine FIFO `DEPTH = 8` limits buffered decryption to `128 B` (`overflow_o` on larger messages). | Larger authenticated payloads require streaming/re-keyed framing or larger `DEPTH`. |
| **DEF-05** | Medium | **NOT VERIFIED** | `tb/ascon/*.sv` | Vectors are checked against an internal SV reference model, not external official NIST SP 800-232 KAT files. | External KAT cross-check still required on Day 14. |
| **DEF-06** | Medium | **BLOCKED** | Toolchain environment | `verilator`, `yosys`, `make`, and `riscv64-unknown-elf-gcc` are not installed on `PATH`. | Lint, synthesis, and bare-metal ELF compilation remain unexecuted. |

---

## J. Missing Work Before Day 14 / Week 3

1. External **NIST SP 800-232 Known-Answer Test (KAT)** vector verification across the full Init -> AD -> Encrypt/Decrypt -> Finalize -> Tag Verify chain (**Day 14**).
2. Minor documentation cleanup for **DEF-01** (`README.md:123`) and **DEF-02** (`docs/six_week_roadmap.md:20`).
3. Optional unified `ascon_core` top-level datapath wrapper (or explicit Day 14 E2E harness) to simplify SoC MMIO integration in Week 6.

---

## K. Recommended Correction Sequence

1. **During Day 14:** Execute full NIST SP 800-232 KAT regression against official test vectors (`DEF-05`).
2. **During Day 14 doc update:** Fix `README.md:123` (`DEF-01`) and `docs/six_week_roadmap.md:20` (`DEF-02`), and document the `128 B` (`DEPTH=8`) quarantine limit (`DEF-04`) in the integration constraints.
3. **Week 3–6:** Implement `nonce_manager`, `key_manager`, `security_monitor`, `fault_detector`, and wire `sec_auth_fail_event_o` into the SoC bus/interrupt architecture.

---

## L. Day 14 Readiness Assessment

**Verdict: READY WITH LIMITATIONS**

- **Why Ready:** All 11 Ascon RTL modules (`ascon_state` through `ascon_auth_controller`) compile cleanly with `iverilog -g2012 -Wall` (`0` warnings) and pass `380/380` checks across `8/8` testbenches, with zero unintended changes to the baseline RV32I SoC.
- **Limitations:** Official external NIST SP 800-232 KAT vectors have not yet been run (`DEF-05`, which is the exact objective of Day 14), quarantine depth is bounded at `128 B` (`DEF-04`), two minor doc text items (`DEF-01`, `DEF-02`) are stale, and `verilator`/`yosys` remain unavailable on `PATH` (`DEF-06`).
