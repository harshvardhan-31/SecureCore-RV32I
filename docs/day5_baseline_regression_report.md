# Day 5 — Baseline Regression Verification and Sign-Off Report

## 1. Purpose and Scope
This report documents the complete baseline regression verification of the existing 5-stage RV32I SoC in `SecureCore-RV32I` prior to implementing any cryptographic or security RTL (Weeks 2–6). It covers all **16 unit testbenches** (`tb/processor/unit/`) and **5 system integration testbenches** (`tb/processor/system/`).

> [!NOTE]
> All security modules (`ascon`, `nonce_manager`, `key_manager`, `security_monitor`, `fault_detector`) remain **PROPOSED** and are **not implemented** in this baseline.

---

## 2. Simulator and Tool Versions
- **Simulator:** Icarus Verilog version `12.0 (devel) (s20150603-1110-g18392a46)` (`iverilog -g2012 -Wall`)
- **Runtime:** `vvp` (Icarus Verilog runtime)
- **Not Installed on `PATH`:** `verilator`, `yosys`, `make`, `riscv64-unknown-elf-gcc`

---

## 3. Repository Revision Tested
- **Repository:** `https://github.com/harshvardhan-31/SecureCore-RV32I`
- **Branch:** `main`
- **Commit:** `8d7cd35`

---

## 4. Exact Compilation and Execution Commands
Prerequisite: ensure `sim_out/` and `simulation/` exist (`New-Item -ItemType Directory -Force -Path sim_out,simulation`).

```powershell
# Core Unit Tests
iverilog -g2012 -Wall -o simulation/tb_alu.vvp tb/processor/unit/tb_alu.sv rtl/riscv_core/alu.sv && vvp simulation/tb_alu.vvp
iverilog -g2012 -Wall -o simulation/tb_register_file.vvp tb/processor/unit/tb_register_file.sv rtl/riscv_core/register_file.sv && vvp simulation/tb_register_file.vvp
iverilog -g2012 -Wall -o simulation/tb_instruction_decoder.vvp tb/processor/unit/tb_instruction_decoder.sv rtl/riscv_core/instruction_decoder.sv && vvp simulation/tb_instruction_decoder.vvp
iverilog -g2012 -Wall -o simulation/tb_immediate_generator.vvp tb/processor/unit/tb_immediate_generator.sv rtl/riscv_core/immediate_generator.sv && vvp simulation/tb_immediate_generator.vvp
iverilog -g2012 -Wall -o simulation/tb_control_unit.vvp tb/processor/unit/tb_control_unit.sv rtl/riscv_core/control_unit.sv && vvp simulation/tb_control_unit.vvp
iverilog -g2012 -Wall -o simulation/tb_pipeline_registers.vvp tb/processor/unit/tb_pipeline_registers.sv rtl/riscv_core/if_id_reg.sv rtl/riscv_core/id_ex_reg.sv rtl/riscv_core/ex_mem_reg.sv rtl/riscv_core/mem_wb_reg.sv && vvp simulation/tb_pipeline_registers.vvp
iverilog -g2012 -Wall -o simulation/tb_load_store_unit.vvp tb/processor/unit/tb_load_store_unit.sv rtl/riscv_core/load_store_unit.sv && vvp simulation/tb_load_store_unit.vvp
iverilog -g2012 -Wall -o simulation/tb_hazard_unit.vvp tb/processor/unit/tb_hazard_unit.sv rtl/riscv_core/hazard_unit.sv && vvp simulation/tb_hazard_unit.vvp
iverilog -g2012 -Wall -o simulation/tb_forwarding_unit.vvp tb/processor/unit/tb_forwarding_unit.sv rtl/riscv_core/forwarding_unit.sv && vvp simulation/tb_forwarding_unit.vvp

# Memory, Bus & Peripheral Unit Tests
iverilog -g2012 -Wall -o simulation/tb_instruction_memory.vvp tb/processor/unit/tb_instruction_memory.sv rtl/memory/instruction_memory.sv && vvp simulation/tb_instruction_memory.vvp
iverilog -g2012 -Wall -o simulation/tb_data_memory.vvp tb/processor/unit/tb_data_memory.sv rtl/memory/data_memory.sv && vvp simulation/tb_data_memory.vvp
iverilog -g2012 -Wall -o simulation/tb_bus_interconnect.vvp tb/processor/unit/tb_bus_interconnect.sv rtl/bus/bus_interconnect.sv && vvp simulation/tb_bus_interconnect.vvp
iverilog -g2012 -Wall -o simulation/tb_uart_controller.vvp tb/processor/unit/tb_uart_controller.sv rtl/peripherals/uart_controller.sv && vvp simulation/tb_uart_controller.vvp
iverilog -g2012 -Wall -o simulation/tb_spi_master.vvp tb/processor/unit/tb_spi_master.sv rtl/peripherals/spi_master.sv && vvp simulation/tb_spi_master.vvp
iverilog -g2012 -Wall -o simulation/tb_timer.vvp tb/processor/unit/tb_timer.sv rtl/peripherals/timer.sv && vvp simulation/tb_timer.vvp
iverilog -g2012 -Wall -o simulation/tb_interrupt_controller.vvp tb/processor/unit/tb_interrupt_controller.sv rtl/peripherals/interrupt_controller.sv && vvp simulation/tb_interrupt_controller.vvp

# System Integration Tests
iverilog -g2012 -Wall -o simulation/tb_cpu_core.vvp tb/processor/system/tb_cpu_core.sv rtl/riscv_core/*.sv tb/processor/models/*.sv && vvp simulation/tb_cpu_core.vvp
iverilog -g2012 -Wall -o simulation/tb_cpu_forwarding.vvp tb/processor/system/tb_cpu_forwarding.sv rtl/riscv_core/*.sv tb/processor/models/*.sv && vvp simulation/tb_cpu_forwarding.vvp
iverilog -g2012 -Wall -o simulation/tb_hazard_integration.vvp tb/processor/system/tb_hazard_integration.sv rtl/riscv_core/*.sv tb/processor/models/*.sv && vvp simulation/tb_hazard_integration.vvp
iverilog -g2012 -Wall -o simulation/tb_soc_bus_integration.vvp tb/processor/system/tb_soc_bus_integration.sv rtl/riscv_core/*.sv rtl/memory/*.sv rtl/bus/bus_interconnect.sv rtl/peripherals/*.sv && vvp simulation/tb_soc_bus_integration.vvp
iverilog -g2012 -Wall -o simulation/tb_rv32i_soc_top.vvp tb/processor/system/tb_rv32i_soc_top.sv rtl/riscv_core/*.sv rtl/memory/*.sv rtl/bus/bus_interconnect.sv rtl/peripherals/*.sv rtl/integration/rv32i_soc_top.sv && vvp simulation/tb_rv32i_soc_top.vvp
```

---

## 5. Testbench-by-Testbench Results

### Unit Testbenches (16/16 Passed)
| Testbench | Tests Executed | Passed | Failed | Notes / Warnings |
| :--- | :---: | :---: | :---: | :--- |
| `tb_alu` | 40 | 40 | 0 | Clean compile & run |
| `tb_register_file` | 68 | 68 | 0 | Clean compile & run |
| `tb_instruction_decoder` | 14 | 14 | 0 | Clean compile & run |
| `tb_immediate_generator` | 11 | 11 | 0 | `iverilog` `sorry:` constant-select warning |
| `tb_control_unit` | 13 | 13 | 0 | `iverilog` `sorry:` constant-select warning |
| `tb_pipeline_registers` | 4 | 4 | 0 | Clean compile & run |
| `tb_load_store_unit` | 11 | 11 | 0 | `iverilog` `sorry:` constant-select warning |
| `tb_hazard_unit` | 12 | 12 | 0 | Requires `sim_out/` directory for VCD |
| `tb_forwarding_unit` | 20 | 20 | 0 | Requires `sim_out/` directory for VCD |
| `tb_instruction_memory` | 7 | 7 | 0 | Clean compile & run |
| `tb_data_memory` | 10 | 10 | 0 | Clean compile & run |
| `tb_bus_interconnect` | 11 | 11 | 0 | `iverilog` `sorry:` constant-select warning |
| `tb_uart_controller` | 8 | 8 | 0 | Clean compile & run |
| `tb_spi_master` | 7 | 7 | 0 | Clean compile & run |
| `tb_timer` | 7 | 7 | 0 | Clean compile & run |
| `tb_interrupt_controller` | 10 | 10 | 0 | Clean compile & run |

### System Integration Testbenches (5/5 Passed)
| Testbench | Tests Executed | Passed | Failed | Notes / Warnings |
| :--- | :---: | :---: | :---: | :--- |
| `tb_cpu_core` | 10 | 10 | 0 | Core RV32I instrs, SW/LW, branch flush |
| `tb_cpu_forwarding` | 8 | 8 | 0 | EX/MEM, MEM/WB, JALR, SW, `x0`, load-use |
| `tb_hazard_integration` | 6 | 6 | 0 | 1-cycle load-use, `WAIT_CYCLES=2`, redirect during wait |
| `tb_soc_bus_integration` | 6 | 6 | 0 | DMEM + UART/SPI/Timer/INTC + unmapped error |
| `tb_rv32i_soc_top` | 6 | 6 | 0 | Full SoC SW/LW, Timer IRQ, 2-flop async sync |

---

## 6. Total Tests Summary
- **Testbenches Executed:** **21 / 21** passed (`100%`)
- **Total Individual Checks:** **289** executed, **289** passed, **0** failed

---

## 7. Important Warnings and Errors
- **Compilation Warnings:** `iverilog -g2012 -Wall` emits `sorry: constant selects in always_* processes are not currently supported (all bits will be included)` on `always_comb` bit-slices in `immediate_generator.sv`, `control_unit.sv`, `load_store_unit.sv`, and `bus_interconnect.sv`. This is an Icarus Verilog sensitivity-list informational warning with no functional impact.
- **Simulation Errors:** `0` functional failures.

---

## 8. Feature Verification Matrix

| Subsystem | Feature | Status |
| :--- | :--- | :--- |
| **Processor** | RV32I instruction execution (`ADD`, `SUB`, `AND`, `OR`, `XOR`, `SLLI`, `SLT`, `ADDI`, `LUI`, `LW`, `SW`, `BEQ`, `JALR`) | **Verified by an existing test** (`tb_cpu_core`, `tb_cpu_forwarding`) |
| **Processor** | Five-stage pipeline (`IF/ID/EX/MEM/WB`) | **Verified by an existing test** (`tb_pipeline_registers`, `tb_cpu_core`) |
| **Processor** | Hazard detection (load-use 1-cycle stall/bubble, `lsu_busy` freeze) | **Verified by an existing test** (`tb_hazard_unit`, `tb_hazard_integration`) |
| **Processor** | Data forwarding (`EX/MEM->EX`, `MEM/WB->EX`, `x0` protection, priority) | **Verified by an existing test** (`tb_forwarding_unit`, `tb_cpu_forwarding`) |
| **Processor** | Pipeline stalls & control-flow flush (EX redirect, wait-state redirect) | **Verified by an existing test** (`tb_hazard_integration`, `tb_cpu_core`) |
| **Memory & Bus** | Instruction & data memory access (word/byte/halfword, bounds/align errors) | **Verified by an existing test** (`tb_instruction_memory`, `tb_data_memory`) |
| **Memory & Bus** | Bus address decoding & 1M/5S request/response + unmapped error | **Verified by an existing test** (`tb_bus_interconnect`, `tb_soc_bus_integration`) |
| **Peripherals** | UART, SPI Master, Timer, Interrupt Controller | **Verified by an existing test** (`tb_uart_controller`, `tb_spi_master`, `tb_timer`, `tb_interrupt_controller`, `tb_rv32i_soc_top`) |
| **Security** | Ascon-AEAD128, Nonce Manager, Key Manager, Security Monitor, Fault Detector | **Not implemented** (Planned Weeks 2–6) |

---

## 9. Known Limitations and Untested Functionality
1. **RISC-V Architectural / Differential / Random Suites:** `software/phase5/` programs exist, but `verilator` and `riscv64-unknown-elf-gcc` are not installed in this environment.
2. **CPU Interrupt Input:** `cpu_core` has no `irq_i` port in baseline; `rv32i_soc_top.irq_o` drives only an external pin.
3. **Security Subsystem:** Not yet implemented or connected to `bus_interconnect`.

---

## 10. Reproducibility Issues
- **`sim_out/` Directory Requirement:** `tb_hazard_unit.sv` and `tb_forwarding_unit.sv` open `sim_out/*.vcd` for waveform dumping; if `sim_out/` does not exist, `vvp` fails with `Unable to open sim_out/...vcd`. Creating `sim_out/` (and ignoring it in `.gitignore`) resolves this cleanly without modifying RTL or testbenches.

---

## 11. Final Baseline Verification Status
- **Status:** **SIGNED OFF (Baseline RTL & 21/21 Testbenches Verified)**
- The existing 5-stage RV32I SoC, memory, custom bus, and peripherals are functionally verified and stable as the baseline for Week 2 security hardware development.
