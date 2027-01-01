# Day 28 — Security & Formal Property Specification

**Project:** SecureCore-RV32I  
**Cryptographic Authority:** NIST SP 800-232 Ascon-AEAD128 (August 2025)

| Prop ID | Category | Module / Scope | Formal Requirement | Environmental Assumptions |
| :--- | :--- | :--- | :--- | :--- |
| **F-001** | Interface | `bus_interconnect` | Strict one-hot slave request (`s0+s1+s2+s3+s4+s5 <= 1`) | `rst_ni == 1` |
| **F-002** | Interface | `bus_interconnect` | Idle bus (`!m_req_i`) drives no slave reqs, `ready=0`, `error=0`, `rdata=0` | `rst_ni == 1` |
| **F-003** | Interface | `bus_interconnect` | Unmapped address returns `m_ready_o=1`, `m_error_o=1`, `m_rdata_o=0` | `rst_ni == 1` |
| **F-004** | Interface | `bus_interconnect` | `0x2000_4xxx` routes strictly to `s5_req_o` and `m_rdata_o == s5_rdata_i` | `rst_ni == 1` |
| **F-005** | Reset | `security_mmio_wrapper` | Synchronous `!rst_ni` clears `ready_o`, `error_o`, `priv_drop_q`, `lock_admin_q`, `auth_*_sticky_q` | Initial reset (`!init_done => !rst_ni`) |
| **F-006** | Confidentiality | `security_mmio_wrapper` | Reading `KEY_PROVISION_DATA` (`0x050`) returns `rdata_o == 0` & `error_o == 1` | `rst_ni == 1` |
| **F-007** | Safety | `security_mmio_wrapper` | Any `ready_o && error_o` drives `rdata_o == 0` | `rst_ni == 1` |
| **F-008** | Authorization | `security_mmio_wrapper` | `priv_drop_q` and `lock_admin_q` are monotonic sticky until `!rst_ni` | `rst_ni == 1` |
| **F-009** | Crypto Safety | `security_mmio_wrapper` | `auth_ok_sticky_q` and `auth_fail_sticky_q` are mutually exclusive | `rst_ni == 1` |
| **F-010** | Safety | `security_mmio_wrapper` | `SOFT_RST` (`0x000[2]`) while `sub_busy || crypto_req_pending_q` asserts `error_o == 1` | `rst_ni == 1` |
| **F-011** | Auth Safety | `secure_subsystem_top` | Decryption never emits `msg_out_valid_o` unless `auth_success_o == 1` | `rst_ni == 1` |
| **F-012** | Auth Safety | `secure_subsystem_top` | `auth_success_o` and `auth_failure_o` are mutually exclusive | `rst_ni == 1` |
| **F-013** | Control | `secure_subsystem_top` | `sub_done` never asserts while `sub_busy == 0` | `rst_ni == 1` |
| **F-014** | Nonce Safety | `secure_subsystem_top` | Sticky `nonce_sec_fault_o` prevents `alloc_nonce_valid_o` | `rst_ni == 1` |
