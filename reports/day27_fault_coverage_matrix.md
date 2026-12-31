# Day 27 — Fault Coverage Matrix

| Fault Category | Injection Scenario | Expected Detection | Recovery Behavior | Status |
| :--- | :--- | :--- | :--- | :---: |
| **Reset** | Reset during idle (`FI-01`) | Synchronous reset state | Ready for new ops | **Passed** |
| **Reset** | Reset mid-key-load (`FI-02`) | `key_valid=0`, `prov_cnt=0` | Full 4-word reload required | **Passed** |
| **Reset** | Reset mid-init + `persist_valid=0` (`FI-03`) | Fail-closed (`ERR=1`) | Rekey or valid persistence required | **Passed** |
| **Reset** | Reset mid-decrypt before auth (`FI-04`) | `auth_ok=0`, `out_fifo_empty=1` | No plaintext leaked | **Passed** |
| **Interface** | WO read / RO write / underflow / busy `SOFT_RST` (`FI-05`) | `s5_error=1`, `rdata=0` | Active op undisturbed | **Passed** |
| **Cryptographic** | Corrupted KAT #545 tag (`FI-06`) | `AUTH_FAIL=1, AUTH_OK=0` | Plaintext quarantined; next valid op passes | **Passed** |
| **Internal FSM** | Illegal `fsm_q = 4'd15` (`FI-07a`) | `ST_ERR` -> `err_sticky_q=1` | Returns to `ST_IDLE` | **Passed** |
| **Integrity** | `nonce_manager.shadow_ctr_q` flip (`FI-07b`) | `ST_SEC_FAULT`, `SEC_FAULT=1` | Sticky until `rst_ni=0` (`FI-08b`) | **Passed** |
| **Architecture** | Autonomous `fault_detector` zeroization (`AUD-02`) | N/A | N/A | **Not implemented** (Week 5) |
| **Physical** | Voltage / clock / EM / laser glitching | N/A | N/A | **Not testable** in RTL sim |
