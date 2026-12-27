# Requirements Verification Matrix — SecureCore-RV32I

**Baseline Revision:** Day 23 (`scripts/run_regression.ps1` verified `37 / 37` testbenches)  
**Authoritative Crypto Standard:** NIST SP 800-232 (August 2025)

| Req ID | Requirement Summary | Implementing RTL | Verifying Testbench(es) | Latest Status | Evidence / Notes |
| :--- | :--- | :--- | :--- | :---: | :--- |
| **REQ-CPU-01** | 5-stage RV32I pipeline execution, ALU, regfile, decoder, immgen, LSU | `rtl/riscv_core/*.sv` | `tb_alu`, `tb_register_file`, `tb_instruction_decoder`, `tb_immediate_generator`, `tb_control_unit`, `tb_pipeline_registers`, `tb_load_store_unit`, `tb_cpu_core` | **VERIFIED** | 8/8 TBs pass (`175/175` parsed checks) |
| **REQ-CPU-02** | Data forwarding (EX/MEM, MEM/WB, `x0` protection) and hazard stalls/flushes | `forwarding_unit.sv`, `hazard_unit.sv`, `cpu_core.sv` | `tb_hazard_unit`, `tb_forwarding_unit`, `tb_cpu_forwarding`, `tb_hazard_integration` | **VERIFIED** | 4/4 TBs exit `0` (`PASS`; numeric check count not printed by TB) |
| **REQ-SOC-01** | 64 KiB IMEM/DMEM, 1-master/5-slave `bus_interconnect`, UART, SPI, Timer, INTC | `rtl/memory/*.sv`, `rtl/bus/bus_interconnect.sv`, `rtl/peripherals/*.sv`, `rv32i_soc_top.sv` | `tb_instruction_memory`, `tb_data_memory`, `tb_bus_interconnect`, `tb_uart_controller`, `tb_spi_master`, `tb_timer`, `tb_interrupt_controller`, `tb_soc_bus_integration`, `tb_rv32i_soc_top` | **VERIFIED** | 9/9 TBs pass (`75/75` checks) |
| **REQ-CRYPTO-01** | Ascon 320-bit state and `Ascon-p[12]` / `Ascon-p[8]` permutation | `ascon_state.sv`, `ascon_round.sv`, `ascon_permutation.sv` | `tb_ascon_permutation` | **VERIFIED** | `29/29` checks pass |
| **REQ-CRYPTO-02** | Ascon-AEAD128 init, AD absorption, plaintext encrypt, ciphertext decrypt, finalization | `ascon_init.sv`, `ascon_ad.sv`, `ascon_encrypt.sv`, `ascon_decrypt.sv`, `ascon_finalize.sv` | `tb_ascon_init`, `tb_ascon_ad`, `tb_ascon_encrypt`, `tb_ascon_decrypt`, `tb_ascon_finalize` | **VERIFIED** | 5/5 TBs pass (`273/273` checks) |
| **REQ-CRYPTO-03** | Constant-time tag compare & pre-auth plaintext quarantine/release | `ascon_tag_verify.sv`, `ascon_plaintext_guard.sv`, `ascon_auth_controller.sv` | `tb_ascon_tag_verify`, `tb_ascon_plaintext_guard` | **VERIFIED** | 2/2 TBs pass (`78/78` checks); `128 B` (`QUARANTINE_DEPTH=8`) limit documented |
| **REQ-CRYPTO-04** | End-to-end NIST SP 800-232 KATs & tamper rejection | `rtl/ascon/*.sv` | `tb_ascon_aead128_kat` | **VERIFIED** | `241/241` checks pass |
| **REQ-SEC-01** | Monotonic per-key nonce allocation, reserve-before-issue, overflow & duplicate protection | `rtl/nonce_manager/nonce_manager.sv` | `tb_nonce_manager`, `tb_nonce_manager_security` | **VERIFIED** | 2/2 TBs pass (`59/59` checks); volatile counter requires post-reset rekey |
| **REQ-SEC-02** | Isolated 8-slot key storage, lifecycle FSM, privilege/requester access control | `rtl/key_manager/key_manager.sv`, `key_access_controller.sv` | `tb_key_manager`, `tb_key_access_controller` | **VERIFIED** | 2/2 TBs pass (`64/64` checks) |
| **REQ-SEC-03** | Integrated `secure_subsystem_top` security, fail-closed auth, & hardening invariants | `rtl/integration/secure_subsystem_top.sv` | `tb_secure_subsystem_integration`, `tb_secure_subsystem_security`, `tb_secure_subsystem_hardening` | **VERIFIED** | 3/3 TBs pass (`74/74` checks) |
| **REQ-MON-01** | Runtime security monitor (`security_monitor.sv`) | *Not yet implemented* | *Planned Week 4* | **PLANNED (Week 4)** | Tracked as `AUD-01` |
| **REQ-FLT-01** | Fault detection & autonomous zeroization/recovery (`fault_detector.sv`) | *Not yet implemented* | *Planned Week 5* | **PLANNED (Week 5)** | Tracked as `AUD-02` |
| **REQ-INT-01** | Slave 5 MMIO wrapper (`0x2000_4000`) & `cpu_core` IRQ wiring | *Not yet implemented* | *Planned Week 6* | **PLANNED (Week 6)** | Tracked as `AUD-03`, `AUD-04` |
