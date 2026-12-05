# Day 1 — Existing RV32I SoC Analysis & Project Initialization

## 1. Day 1 Objective
Establish the `SecureCore-RV32I` project repository, inspect the local development environment and available HDL toolchain, document the conceptual 5-stage RV32I pipeline and baseline analysis templates, and define the planned security subsystem architecture before importing or modifying any RTL.

> [!NOTE]
> **Baseline RTL Imported & Inspected (Day 2 Update):**
> The baseline RV32I SoC RTL, testbenches, and software hex programs from `https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification` have been imported into `SecureCore-RV32I` (`rtl/riscv_core/`, `rtl/memory/`, `rtl/bus/`, `rtl/peripherals/`, `rtl/integration/`, `tb/processor/`, `software/`).
> Top-level SoC, CPU core, memory, and bus interconnect modules have been inspected in RTL (`VERIFIED IN RTL`); individual core submodules and peripheral internals are cataloged as `FOUND BUT NOT ANALYZED` pending deep-dive.

---

## 2. Repository Overview
- **New Project Repository:** https://github.com/harshvardhan-31/SecureCore-RV32I
- **Reference Baseline Repository:** https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification
- **Local Workspace:** `c:\Users\Harshvardhan\Downloads\SecureCore-RV32I`
- **Git Status:** Initialized locally (`git init`) with remote `origin` configured to `https://github.com/harshvardhan-31/SecureCore-RV32I.git`. No commits pushed.

### Available Simulation & Development Tools
Checked on `PATH`:
- **Icarus Verilog (`iverilog`):** Available (`C:\iverilog\bin\iverilog.exe`)
- **Icarus Runtime (`vvp`):** Available (`C:\iverilog\bin\vvp.exe`)
- **GTKWave (`gtkwave`):** Available (`C:\iverilog\gtkwave\bin\gtkwave.exe`)
- **Python (`python`):** Available
- **Verilator (`verilator`):** `NOT FOUND`
- **Yosys (`yosys`):** `NOT FOUND`
- **Make (`make`):** `NOT FOUND`
- **RISC-V GCC (`riscv64-unknown-elf-gcc`):** `NOT FOUND`

---

## 3. Existing RTL Module Inventory
Status definitions:
- `VERIFIED IN RTL`: Inspected directly in RTL source files.
- `FOUND BUT NOT ANALYZED`: File located, not yet read in detail.
- `NOT FOUND`: Not present in the local workspace yet.
- `NEEDS CONFIRMATION`: Requires inspection of the reference repository.

| Component | Module Name | RTL Filename | Purpose | Inputs | Outputs | Key Internal Signals | Dependencies | Status |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| Top-level SoC | `rv32i_soc_top` | `rtl/integration/rv32i_soc_top.sv` | Top-level SoC integration & 2-flop async sync | `clk_i`, `rst_ni`, `uart_rx_i`, `spi_miso_i`, `ext_irq_i` | `uart_tx_o`, `spi_sclk_o`, `spi_mosi_o`, `spi_cs_no[3:0]`, `irq_o` | `imem_*`, `dmem_*`, `s0_*`..`s4_*`, `*_sync` | `cpu_core`, `instruction_memory`, `bus_interconnect`, `data_memory`, peripherals | `VERIFIED IN RTL` |
| CPU Core | `cpu_core` | `rtl/riscv_core/cpu_core.sv` | 5-stage in-order RV32I core + IF skid buffer | `clk_i`, `rst_ni`, `imem_rdata_i/ready_i/error_i`, `dmem_ready_i/rdata_i/error_i` | `imem_req_o/addr_o`, `dmem_req_o/addr_o/we_o/wdata_o/be_o` | `pc_stall`, `if_id_stall/flush`, `id_ex_stall/bubble`, `redirect_valid/pc`, `lsu_busy` | Core submodules (`pc_unit`..`forwarding_unit`) | `VERIFIED IN RTL` |
| Program Counter | `pc_unit` | `rtl/riscv_core/pc_unit.sv` | Holds/updates instruction address | `clk_i`, `rst_ni`, `stall_i`, `redirect_i`, `redirect_pc_i` | `pc_o`, `pc_plus4_o`, `imem_req_o`, `imem_addr_o` | `RESET_VECTOR = 32'h0000_0000` | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Instruction Decoder | `instruction_decoder` | `rtl/riscv_core/instruction_decoder.sv` | Decodes RV32I instruction fields | `instr_i` (via `if_id_reg`) | Decoded fields | `opcode`, `rd`, `rs1`, `rs2`, `funct3`, `funct7` | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Control Unit | `control_unit` | `rtl/riscv_core/control_unit.sv` | Generates datapath/ALU/mem control | Decoded opcode/funct | Control signals | ALU/Mem/WB/Branch control | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Register File | `register_file` | `rtl/riscv_core/register_file.sv` | 32x32-bit general purpose registers | `rs1`, `rs2`, `rd`, `wdata`, `we` | `rdata1`, `rdata2` | `x0` hardwired to 0 | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| ALU | `alu` | `rtl/riscv_core/alu.sv` | Arithmetic, logic, shift, comparison | Operands A/B, `alu_op` | `result`, flags | EX-stage combinational datapath | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Immediate Generator | `immediate_generator` | `rtl/riscv_core/immediate_generator.sv` | Sign/zero-extends RV32I immediates | `instr_i` | 32-bit `imm_o` | I/S/B/U/J formats | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Instruction Memory | `instruction_memory` | `rtl/memory/instruction_memory.sv` | 64 KiB dedicated fetch RAM (`0x0000_0000`) | `clk_i`, `rst_ni`, `req_i`, `addr_i` | `rdata_o`, `ready_o`, `error_o` | `BASE_ADDR`, `MEM_SIZE_BYTES = 65536` | `rv32i_soc_top` | `VERIFIED IN RTL` |
| Data Memory | `data_memory` | `rtl/memory/data_memory.sv` | 64 KiB byte-masked RAM (`0x1000_0000`) | `clk_i`, `rst_ni`, `req_i`, `we_i`, `addr_i`, `wdata_i`, `be_i[3:0]` | `rdata_o`, `ready_o`, `error_o` | `BASE_ADDR = 32'h1000_0000` | `bus_interconnect` (Slave 0) | `VERIFIED IN RTL` |
| Hazard Detection Unit | `hazard_unit` | `rtl/riscv_core/hazard_unit.sv` | Load-use stall & control-hazard flush | ID/EX/LSU signals | `hz_stall_if/id`, `hz_bubble_id_ex`, `hz_flush_if_id` | Load-use 1-bubble + EX redirect 2-cycle flush | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Forwarding Unit | `forwarding_unit` | `rtl/riscv_core/forwarding_unit.sv` | EX/MEM & MEM/WB -> EX RAW forwarding | `rs1/rs2` in EX, `rd/we` in MEM/WB | Forward select signals | EX/MEM priority over MEM/WB; `x0` never forwarded | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Load/Store Unit | `load_store_unit` | `rtl/riscv_core/load_store_unit.sv` | Handles byte/half/word DMEM bus txns | EX/MEM mem req, `dmem_ready_i/rdata_i` | `dmem_req_o/addr_o/we_o/wdata_o/be_o`, `lsu_busy` | Freezes pipeline on wait states | `cpu_core` | `FOUND BUT NOT ANALYZED` |
| Bus Interconnect | `bus_interconnect` | `rtl/bus/bus_interconnect.sv` | 1-master, 5-slave address decoder & mux | `m_req/addr/we/wdata/be`, `s0..s4_ready/rdata/error` | `m_ready/rdata/error`, `s0..s4_req/addr/we/wdata/be` | `sel_dmem`, `sel_uart`, `sel_spi`, `sel_timer`, `sel_irq` | `rv32i_soc_top` | `VERIFIED IN RTL` |
| Peripherals | `uart_controller`, `spi_master`, `timer`, `interrupt_controller` | `rtl/peripherals/*.sv` | UART (8-N-1), SPI (Modes 0-3), Timer, 4-ch IntCtrl | Bus slave IF (`s1..s4`), external I/O | `ready_o`, `rdata_o`, `error_o`, `irq_o` | Slaves 1–4 at `0x2000_0000`–`0x2000_3FFF` | `bus_interconnect`, `rv32i_soc_top` | `FOUND BUT NOT ANALYZED` |

---

## 4. Five-Stage Pipeline Explanation (Conceptual Reference)
> [!NOTE]
> The diagram and description below represent the **standard conceptual 5-stage RV32I pipeline**. Exact pipeline register names, control signal polarities, and branch resolution stage (ID vs. EX) must be verified once the reference RTL is inspected.

```mermaid
flowchart LR
    IF["IF: Instruction Fetch\n(PC, IMEM Read, PC+4)"] --> IF_ID["IF/ID\nPipeline Reg"]
    IF_ID --> ID["ID: Instruction Decode\n(Decode, RegFile Read, ImmGen, Control)"]
    ID --> ID_EX["ID/EX\nPipeline Reg"]
    ID_EX --> EX["EX: Execute\n(ALU, Branch Eval, Addr Calc, Forwarding Mux)"]
    EX --> EX_MEM["EX/MEM\nPipeline Reg"]
    EX_MEM --> MEM["MEM: Memory Access\n(DMEM / Bus Read & Write)"]
    MEM --> MEM_WB["MEM/WB\nPipeline Reg"]
    MEM_WB --> WB["WB: Write Back\n(Result Mux -> RegFile Write)"]

    EX -. "Branch/Jump Target & Flush" .-> IF
    MEM -. "Forwarding Path" .-> EX
    WB -. "Forwarding Path" .-> EX
    ID -. "Hazard Stall (PC / IF_ID Hold)" .-> IF
```

### Stage-by-Stage Breakdown
1. **IF — Instruction Fetch**
   - **Instruction Fetching:** Reads the 32-bit instruction word addressed by the Program Counter (`PC`) from Instruction Memory.
   - **Program Counter:** Increments sequentially (`PC + 4`) on normal cycles, holds its value during pipeline stalls, or loads a branch/jump target on control-flow changes.
   - **Instruction Memory Interface:** Requests instruction word; may be single-cycle combinational/synchronous BRAM or bus-backed (`NEEDS CONFIRMATION` in RTL).

2. **ID — Instruction Decode**
   - **Instruction Decoding:** Extracts `opcode`, `rd`, `rs1`, `rs2`, `funct3`, and `funct7` fields.
   - **Register Reading:** Reads source operands `rs1` and `rs2` from the 32x32-bit Register File (`x0` hardwired to 0).
   - **Immediate Generation & Control:** Generates sign-extended immediates (I, S, B, U, J formats) and produces control signals for ALU, memory, branch, and write-back.

3. **EX — Execute**
   - **ALU Operations:** Executes arithmetic, logical, shift, and comparison operations on operands (selected from ID/EX registers, immediates, PC, or forwarded results).
   - **Branch Comparisons:** Evaluates branch conditions (`BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`) and computes branch/jump targets (`NEEDS CONFIRMATION` whether resolved in ID or EX in the reference RTL).
   - **Address Calculation:** Computes effective memory addresses (`rs1 + imm`) for `LW`/`SW` and `AUIPC`/`JALR`.

4. **MEM — Memory Access**
   - **Load & Store Operations:** Issues read/write transactions to Data Memory or MMIO peripherals via the system bus.
   - **Data Memory Interface:** Handles byte/halfword/word alignment and write-strobes (`NEEDS CONFIRMATION` on byte-enable support in RTL).

5. **WB — Write Back**
   - **Result Selection:** Selects between ALU output, loaded memory data, or `PC + 4` (for `JAL`/`JALR`).
   - **Register Write-Back:** Writes the selected 32-bit value into destination register `rd` (when `RegWrite` is asserted and `rd != x0`).

---

## 5. Hazard and Forwarding Architecture (Conceptual Reference)
- **Data Hazards (RAW — Read After Write):** Occur when an instruction in ID/EX depends on the result of an instruction still in EX, MEM, or WB.
- **Forwarding (Bypassing):** Routes results from `EX/MEM` and `MEM/WB` pipeline registers directly to the ALU input multiplexers in EX, eliminating most ALU-to-ALU stalls.
- **Pipeline Stalls (Load-Use Hazard):** When a load instruction in EX writes a register needed immediately by the instruction in ID, forwarding from MEM is too late for EX. The Hazard Detection Unit stalls `PC` and `IF/ID` for one cycle and injects a bubble (NOP) into `ID/EX`.
- **Control Hazards & Flushing:** Branches and jumps alter sequential execution. Until the target and decision are resolved, fetched instructions in IF (and possibly ID) are speculative and must be flushed (converted to NOPs) on a taken branch/jump.

> [!NOTE]
> Confirm in the reference RTL: (1) whether `x0` forwarding is guarded, (2) whether register file supports internal write-before-read forwarding, and (3) exact flush/stall signal names.

---

## 6. Memory Architecture (`VERIFIED IN RTL`)
- **Harvard Architecture:** Separate dedicated instruction fetch port (`instruction_memory`) and data/MMIO bus (`bus_interconnect` -> `data_memory` / peripherals).
- **Address & Data Width:** 32-bit addresses, 32-bit data words, 4-bit byte-enable (`be_i[3:0]`) on data bus.
- **Latency:** Single-cycle synchronous read on `instruction_memory` (paired with a 1-entry skid buffer in `cpu_core`) and single-cycle synchronous read/write on `data_memory`.

### Verified Memory Map
| Region | Base Address | End Address | Size | Access | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Instruction Memory | `0x0000_0000` | `0x0000_FFFF` | 64 KiB | R/X (Dedicated Port) | `VERIFIED IN RTL` |
| Data Memory (Slave 0) | `0x1000_0000` | `0x1000_FFFF` | 64 KiB | R/W (`be_i[3:0]`) | `VERIFIED IN RTL` |
| UART Controller (Slave 1) | `0x2000_0000` | `0x2000_0FFF` | 4 KiB | R/W MMIO | `VERIFIED IN RTL` |
| SPI Master (Slave 2) | `0x2000_1000` | `0x2000_1FFF` | 4 KiB | R/W MMIO | `VERIFIED IN RTL` |
| Timer (Slave 3) | `0x2000_2000` | `0x2000_2FFF` | 4 KiB | R/W MMIO | `VERIFIED IN RTL` |
| Interrupt Controller (Slave 4) | `0x2000_3000` | `0x2000_3FFF` | 4 KiB | R/W MMIO | `VERIFIED IN RTL` |
| Security MMIO (Planned Slave 5) | `0x2000_4000` (Proposed) | `0x2000_4FFF` (Proposed) | 4 KiB | R/W MMIO | `PROPOSED` |

---

## 7. Bus and Crossbar Architecture (`VERIFIED IN RTL`)
- **Topology:** Custom single-master (`cpu_core` LSU), 5-slave interconnect (`bus_interconnect.sv`).
- **Protocol:** Synchronous request/ready handshake (`req`, `we`, `addr[31:0]`, `wdata[31:0]`, `be[3:0]` -> `ready`, `rdata[31:0]`, `error`).
- **Decoding & Error Handling:** Full combinational address decode generating strictly one-hot `s0_req_o`..`s4_req_o`. Unmapped addresses immediately return `ready=1`, `error=1`, `rdata=32'h0`.
- **Pipeline Wait-State Support:** When a slave deasserts `ready`, `lsu_busy` in `cpu_core` freezes all 5 pipeline stages.

---

## 8. Peripheral Inventory (`FOUND BUT NOT ANALYZED` in detail; instantiated in `rv32i_soc_top.sv`)

| Peripheral | Presence | Module Name | MMIO Base | Interrupts | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| UART | Present (Slave 1) | `uart_controller` | `0x2000_0000` | `uart_irq` | `FOUND BUT NOT ANALYZED` |
| SPI | Present (Slave 2) | `spi_master` | `0x2000_1000` | `spi_irq` | `FOUND BUT NOT ANALYZED` |
| Timer | Present (Slave 3) | `timer` | `0x2000_2000` | `timer_irq` | `FOUND BUT NOT ANALYZED` |
| Interrupt Controller | Present (Slave 4) | `interrupt_controller` | `0x2000_3000` | Aggregates `uart/spi/timer/ext_irq` -> `irq_o` | `FOUND BUT NOT ANALYZED` |

---

## 9. Verification Environment
- **Local Simulator:** `iverilog` + `vvp` + `gtkwave` (verified working).
- **Imported Testbenches:** Unit tests (`tb/processor/unit/*.sv`), system tests (`tb/processor/system/*.sv`), and bus/memory models (`tb/processor/models/*.sv`).
- **Imported Software:** Assembly and `.hex` test programs in `software/`.

---

## 10. Baseline Simulation Status
- **Status:** **PASSED (Baseline Subset Verified)**
- `tb_bus_interconnect`: **11 Tests, 0 Failures**
- `tb_rv32i_soc_top`: **6 Tests, 0 Failures**
- Full details recorded in [baseline_verification.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/reports/baseline_verification.md).

---

## 11. Existing Design Limitations
1. **Baseline RTL Not Yet Imported:** Cannot audit timing, hazard edge cases, or bus wait-state behavior until the reference RTL is inspected.
2. **No Cryptographic Hardware:** Baseline RV32I lacks hardware acceleration for NIST SP 800-232 Ascon-AEAD128.
3. **No Hardware Nonce/Key Protection:** No hardware enforcement against nonce reuse or unauthorized key reads.
4. **No Runtime Security Monitoring or Fault Recovery:** No pipeline/bus anomaly detection, fault detection, or automated zeroization/recovery.

---

## 12. Proposed Security Integration
See [system_architecture.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/system_architecture.md) for the block diagram and component breakdown:
1. **Ascon-AEAD128 Accelerator (`PROPOSED`)** — NIST SP 800-232 compliant.
2. **Intelligent Nonce Manager (`PROPOSED`)** — Monotonic/deterministic nonce generation + reuse lock.
3. **Cryptographic Key Manager (`PROPOSED`)** — Hardware-isolated key storage + zeroization.
4. **Runtime Security Monitor (`PROPOSED`)** — Pipeline, bus, and crypto telemetry monitoring.
5. **Fault Detection & Recovery Controller (`PROPOSED`)** — Hardware fault detection + safe halt/zeroize/reset.
6. **Security MMIO Interface (`PROPOSED`)** — Bus-attached control/status/data interface.
7. **Security Verification Environment (`PROPOSED`)** — Unit, negative-security, and assertion-based tests.

---

## 13. Questions Requiring Further Investigation
1. What are the exact RTL files and top-level module in `RV32I-RISC-V-SoC-Design-and-Verification`?
2. Which bus protocol and address map does the baseline SoC use?
3. Does the CPU pipeline support bus wait-states (`stall` from memory/MMIO), which will be needed for multi-cycle or polled security MMIO accesses?
4. Are there existing CSRs, traps, or interrupt lines that the Security Monitor / Fault Controller can hook into?
5. Which RISC-V compiler toolchain (if any) was used to build software tests for the baseline SoC?

---

## 14. Day 1 Completion Summary & Checklist

### Summary
Day 1 successfully established the `SecureCore-RV32I` repository structure, initialized Git with the correct GitHub remote, verified the local `iverilog`/`vvp`/`gtkwave`/`python` toolchain, documented the conceptual 5-stage RV32I pipeline and security architecture, and created the baseline analysis and verification templates. Because the reference RTL is not yet in the workspace, no RTL modules were fabricated and no baseline simulation was claimed.

### Day 1 Completion Checklist
- [x] New GitHub repository created.
- [x] Development workspace inspected.
- [x] Correct GitHub remote verified.
- [x] Project directory structure created.
- [ ] Existing processor repository reviewed.
- [ ] Top-level module identified.
- [ ] CPU architecture understood.
- [x] Five-stage pipeline documented.
- [ ] Hazard and forwarding logic investigated.
- [ ] Memory architecture investigated.
- [ ] Bus architecture investigated.
- [ ] Peripheral inventory prepared.
- [ ] Testbench identified.
- [ ] Baseline simulation attempted.
- [x] Security architecture proposed.
- [x] README created.
- [x] Day 1 report completed.
