# Day 28 — Formal Property Coverage Matrix

| Property ID | Requirement | Module | Formal Engine Status (`sby`) | Simulation Cross-Validation (`iverilog`) | Notes |
| :--- | :--- | :--- | :---: | :---: | :--- |
| **F-001** | One-hot slave request routing | `bus_interconnect` | Not supported by current tools | **Passed** (`tb_day28_formal_sim_crossval`) | `sby`/`yosys` absent |
| **F-002** | Idle bus zero outputs | `bus_interconnect` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-003** | Unmapped address error contract | `bus_interconnect` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-004** | Slave 5 `0x2000_4xxx` routing | `bus_interconnect` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-005** | Synchronous reset state cleanup | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-006** | Key readback (`0x050`) blocked | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-007** | Zero `rdata_o` on bus error | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-008** | Monotonic `PRIV_DROP` & `LOCK_ADMIN` | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-009** | `AUTH_OK` / `AUTH_FAIL` mutual exclusion | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-010** | `SOFT_RST` while busy returns error | `security_mmio_wrapper` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-011** | No unauthenticated PT release | `secure_subsystem_top` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-012** | `auth_success` / `auth_failure` mutex | `secure_subsystem_top` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-013** | `sub_done` implies `sub_busy` | `secure_subsystem_top` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
| **F-014** | `nonce_sec_fault` blocks `alloc_nonce` | `secure_subsystem_top` | Not supported by current tools | **Passed** | `sby`/`yosys` absent |
