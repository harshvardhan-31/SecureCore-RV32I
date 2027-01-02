# Day 29 — Fault Coverage Matrix

| Fault ID | Module | Fault Model | Test Executed | Detected | Contained | Recovered | Result |
| :--- | :--- | :--- | :---: | :---: | :---: | :---: | :---: |
| **FI-001** | `nonce_manager` | `shadow_ctr_q[0]` `BIT_FLIP` | Yes | Yes | Yes | Yes (on reset) | **PASS** |
| **FI-002** | `nonce_manager` | `nonce_valid_q` `TRANSIENT_ASSERT` (idle) | Yes | **No** | Yes | Yes | **UNDETECTED** |
| **FI-003** | `key_manager` | `key_valid_q[0]` `STUCK_AT_0` | Yes | Yes | Yes | No (slot unprovisioned) | **FAIL** *(rec=0)* |
| **FI-004** | `key_access_controller` | `crypto_auth_grant_q` `TRANSIENT_ASSERT` | Yes | Yes | Yes | N/A | **PASS** |
| **FI-005** | `secure_subsystem_top` | `fsm_q` `STATE_CORRUPTION` (`4'd15`) | Yes | Yes | Yes | Yes (`ST_IDLE`) | **PASS** |
| **FI-006** | `ascon_auth_controller` | Single-rail `tag_compare` analysis | Analysis | **No** | No | No | **UNDETECTED** |
| **FI-007** | `security_mmio_wrapper` | WO read (`0x050`) + busy `SOFT_RST` | Yes | Yes | Yes | Yes | **PASS** |
| **FI-008** | `rv32i_soc_top` | Reset + `persist_valid=0` fail-closed | Yes | Yes | Yes | Yes | **PASS** |
| **FI-009** | `security_monitor` | Not implemented | No | N/A | N/A | N/A | **NOT_SUPPORTED** |
| **FI-010** | `fault_detector` | Not implemented | No | N/A | N/A | N/A | **NOT_SUPPORTED** |
