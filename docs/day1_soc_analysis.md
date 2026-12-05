# Day 1 — Existing RV32I SoC Analysis & Project Initialization

## 1. Day 1 Objective
Establish the `SecureCore-RV32I` project repository, inspect the local development environment and available HDL toolchain, document the conceptual 5-stage RV32I pipeline and baseline analysis templates, and define the planned security subsystem architecture before importing or modifying any RTL.

> [!IMPORTANT]
> **Baseline RTL Availability Notice:**
> Upon inspecting `c:\Users\Harshvardhan\Downloads\SecureCore-RV32I`, the workspace was completely empty and did not contain the RTL or testbenches from the reference repository (`https://github.com/harshvardhan-31/RV32I-RISC-V-SoC-Design-and-Verification`).
> Per project rules, **no module names, filenames, port lists, bus protocols, or memory maps have been assumed or invented**. All baseline RTL entries below are marked `NOT FOUND` or `NEEDS CONFIRMATION` until the reference RTL is supplied/cloned into the workspace.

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
| Top-level SoC | `TBD` | `TBD` | Top-level SoC integration | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| CPU Core | `TBD` | `TBD` | 5-stage RV32I processor core | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Program Counter | `TBD` | `TBD` | Holds/updates instruction address | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Instruction Decoder | `TBD` | `TBD` | Decodes RV32I instruction fields | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Control Unit | `TBD` | `TBD` | Generates datapath/ALU/mem control | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Register File | `TBD` | `TBD` | 32x32-bit general purpose registers | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| ALU | `TBD` | `TBD` | Arithmetic and logic execution | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Immediate Generator | `TBD` | `TBD` | Sign/zero-extends RV32I immediates | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Instruction Memory | `TBD` | `TBD` | Stores/serves program instructions | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Data Memory | `TBD` | `TBD` | Stores/serves runtime data | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Hazard Detection Unit | `TBD` | `TBD` | Detects load-use/control hazards | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Forwarding Unit | `TBD` | `TBD` | Bypasses EX/MEM & MEM/WB results | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Branch Control | `TBD` | `TBD` | Evaluates branch/jump conditions | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Bus / Crossbar | `TBD` | `TBD` | Interconnects core, memory, MMIO | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Peripherals (UART/SPI/Timer/IRQ) | `TBD` | `TBD` | SoC I/O and interrupt support | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |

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

## 6. Memory Architecture
*Status: `NOT FOUND` — Awaiting reference RTL.*

Key questions to answer once RTL is available:
- Is memory Harvard-style (separate IMEM and DMEM) or unified/Von Neumann?
- What are the exact address widths, data widths (expected 32-bit), and memory sizes?
- Are memories synchronous (1-cycle latency) or combinational?
- How is program initialization handled (`$readmemh` / `.hex` / `.mem`)?

### Placeholder Memory Map
| Region | Base Address | End Address | Size | Access | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Instruction Memory | `TBD` | `TBD` | `TBD` | R/X | `NEEDS CONFIRMATION` |
| Data Memory | `TBD` | `TBD` | `TBD` | R/W | `NEEDS CONFIRMATION` |
| Peripheral Region | `TBD` | `TBD` | `TBD` | R/W | `NEEDS CONFIRMATION` |
| Security MMIO (Planned) | `TBD` | `TBD` | `TBD` | R/W | `PROPOSED` |

---

## 7. Bus and Crossbar Architecture
*Status: `NOT FOUND` — Awaiting reference RTL.*

To be determined from RTL:
- Bus protocol (e.g., Wishbone, AXI4-Lite, AHB-Lite, or custom valid/ready).
- Single-master vs. multi-master/crossbar topology.
- Address decoding logic and wait-state/stall propagation to the CPU pipeline.

---

## 8. Peripheral Inventory
*Status: `NOT FOUND` — Awaiting reference RTL.*

| Peripheral | Presence | Module Name | MMIO Base | Interrupts | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| UART | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| SPI | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Timer | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| GPIO | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |
| Interrupt Controller | `TBD` | `TBD` | `TBD` | `TBD` | `NOT FOUND` |

---

## 9. Verification Environment
*Status: `NOT FOUND` — Awaiting reference RTL and testbenches.*
- Local simulator verified available: `iverilog` + `vvp` + `gtkwave`.
- Reference testbench top module, simulation scripts, `.hex` test programs, assertions, and regression suites are not yet present in `SecureCore-RV32I`.

---

## 10. Baseline Simulation Status
- **Status:** **NOT ATTEMPTED** (no RTL or testbench files are present in the workspace yet).
- Detailed template recorded in [baseline_verification.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/reports/baseline_verification.md).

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
