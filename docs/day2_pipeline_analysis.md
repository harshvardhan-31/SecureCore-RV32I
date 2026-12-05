# Day 2 — Detailed RV32I Pipeline and RTL Analysis

## 1. Day 2 Objective
Perform a verified, RTL-level analysis of the baseline RV32I processor core (`cpu_core` and its 13 submodules in `rtl/riscv_core/`) to understand instruction flow, pipeline registers, control signals, data/control hazard handling, forwarding, stalls/flushes, and future security monitoring integration points.

> [!NOTE]
> Every module name, filename, port, and signal behavior in this document has been **directly verified** by inspecting the imported RTL in `rtl/riscv_core/`.

---

## 2. Existing Processor Pipeline Architecture
The baseline processor (`cpu_core` in `rtl/riscv_core/cpu_core.sv`) is a **5-stage, in-order, 32-bit RV32I pipeline** (`IF`, `ID`, `EX`, `MEM`, `WB`) with:
- **Synchronous 1-cycle Instruction Fetch** (`instruction_memory`) paired with a **1-entry IF skid buffer** (`if_skid_*`) inside `cpu_core`.
- **Combinational Register File Read + WB→ID Bypass** (`id_rs1_fwd`, `id_rs2_fwd`) in `ID`.
- **EX-stage Forwarding** (`EX/MEM → EX` and `MEM/WB → EX`), **ALU execution**, and **EX-stage Branch/Jump Resolution** (`redirect_valid`, 2-cycle branch/jump penalty).
- **MEM-stage Load-Store Unit** (`load_store_unit`) with byte/halfword/word steering and whole-pipeline freeze (`lsu_busy`) during bus wait states.

```mermaid
flowchart LR
    PC["IF: pc_unit\n+ IF Skid Buffer"] --> IFID["if_id_reg"]
    IFID --> ID["ID: instruction_decoder\ncontrol_unit\nimmediate_generator\nregister_file (+WB->ID bypass)"]
    ID --> IDEX["id_ex_reg"]
    IDEX --> EX["EX: forwarding_unit\nALU Operand Muxes\nalu + Branch/Jump Target"]
    EX --> EXMEM["ex_mem_reg"]
    EXMEM --> MEM["MEM: load_store_unit\n(dmem_* bus master)"]
    MEM --> MEMWB["mem_wb_reg"]
    MEMWB --> WB["WB: wb_data -> register_file"]

    EX -. "redirect_valid / redirect_pc" .-> PC
    EX -. "redirect_valid" .-> HZ["hazard_unit"]
    HZ -. "stall_if / stall_id / bubble_id_ex / flush_if_id" .-> IFID
    HZ -. "bubble_id_ex" .-> IDEX
    EXMEM -. "EX/MEM -> EX (mem_alu_result)" .-> EX
    MEMWB -. "MEM/WB -> EX (wb_data)" .-> EX
    MEM -. "lsu_busy" .-> HZ
```

---

## 3. Pipeline Stage Analysis

### Stage 1: IF — Instruction Fetch
- **RTL Modules:** `pc_unit` (`rtl/riscv_core/pc_unit.sv`) + IF skid/valid logic inside `cpu_core` (`rtl/riscv_core/cpu_core.sv`).
- **Inputs (`pc_unit`):** `clk_i`, `rst_ni`, `stall_i` (`pc_stall = lsu_busy || hz_stall_if`), `redirect_i` (`redirect_valid`), `redirect_pc_i` (`redirect_pc`).
- **Outputs (`pc_unit`):** `pc_o` (`if_pc`), `pc_plus4_o` (`if_pc_plus4`), `imem_req_o` (`rst_ni`), `imem_addr_o` (`pc_q`).
- **Key Internal Signals:** `pc_q`, `next_pc`, `if_fetch_valid_q`, `if_fetch_pc_q`, `if_skid_valid_q`, `if_skid_pc_q`, `if_skid_instr_q`, `if_valid`, `if_latch_pc`, `if_latch_instr`.
- **Operation:**
  1. On `!rst_ni`, `pc_q` resets to `RESET_VECTOR` (`32'h0000_0000`) and `imem_req_o` is deasserted (`rst_ni`).
  2. Next-PC priority in `pc_unit`: `stall_i` (hold `pc_q`) > `redirect_i` (`redirect_pc_i`) > `pc_plus4_o` (`pc_q + 4`).
  3. Because `instruction_memory` has 1-cycle synchronous read latency, `if_fetch_valid_q` and `if_fetch_pc_q` track the in-flight request. If `if_id_stall` asserts while `imem_ready_i` returns an instruction, `if_skid_*` captures it so it is not lost. On `redirect_valid && !pc_stall`, both `if_fetch_valid_q` and `if_skid_valid_q` are squashed.

### Stage 2: ID — Instruction Decode
- **RTL Modules:** `instruction_decoder` (`instruction_decoder.sv`), `control_unit` (`control_unit.sv`), `immediate_generator` (`immediate_generator.sv`), `register_file` (`register_file.sv`), plus WB→ID bypass in `cpu_core.sv`.
- **Inputs:** `id_instr`, `id_pc`, `id_pc_plus4`, `id_valid` (from `if_id_reg`); `wb_valid`, `wb_rd_addr`, `wb_reg_write`, `wb_data` (from `mem_wb_reg`).
- **Outputs (to `id_ex_reg`):** `id_imm`, `id_rs1_fwd`, `id_rs2_fwd`, `id_rs1`, `id_rs2`, `id_rd`, `id_funct3`, and all `control_unit` signals.
- **Operation:**
  1. `instruction_decoder` slices `opcode`, `rd`, `funct3`, `rs1`, `rs2`, `funct7`, `funct12`, sets `rs1_used_o`/`rs2_used_o`/`rd_used_o`, and flags `illegal_instr_o` for invalid opcodes or `funct3`/`funct7` encodings.
  2. `control_unit` maps `opcode_i`, `funct3_i`, `funct7_i`, `funct12_i`, and `illegal_instr_i` to datapath controls. When `illegal_instr_i == 1`, all write/branch/jump enables remain `0` (benign NOP-like behavior).
  3. `immediate_generator` extracts and sign-extends I, S, B, U, or J immediates based on `imm_type_i`.
  4. `register_file` (31 registers `x1`–`x31`, `x0` hardwired to `0`) provides two combinational read ports (`id_rs1_data`, `id_rs2_data`). `cpu_core` adds a **WB→ID bypass** (`id_rs1_fwd`, `id_rs2_fwd`) when `wb_valid && wb_reg_write && (wb_rd_addr != 0) && (wb_rd_addr == id_rs1/2)` so same-cycle write-backs are captured into `id_ex_reg`.

### Stage 3: EX — Execute
- **RTL Modules:** `forwarding_unit` (`forwarding_unit.sv`), `alu` (`alu.sv`), plus forwarding/operand muxes and branch/jump target logic in `cpu_core.sv`.
- **Inputs:** `id_ex_reg` outputs (`ex_*`), `mem_*` (from `ex_mem_reg`), `wb_*` (from `mem_wb_reg`).
- **Outputs:** `ex_alu_result`, `fwd_rs2_val` (store data), `redirect_valid`, `redirect_pc`.
- **Operation:**
  1. `forwarding_unit` selects `fwd_sel_a` and `fwd_sel_b` (`2'b10` = `EX/MEM`, `2'b01` = `MEM/WB`, `2'b00` = `ID/EX` register value).
  2. Operand muxes choose `alu_op_a = ex_alu_src_a ? ex_pc : fwd_rs1_val` and `alu_op_b = ex_alu_src_b ? ex_imm : fwd_rs2_val`.
  3. `alu` computes `result_o` (`ADD`, `SUB`, `SLL`, `SLT`, `SLTU`, `XOR`, `SRL`, `SRA`, `OR`, `AND`, `PASS_B`) and `branch_taken_o` (`BEQ`, `BNE`, `BLT`, `BGE`, `BLTU`, `BGEU`).
  4. `branch_target = ex_pc + ex_imm` and `jalr_target = (fwd_rs1_val + ex_imm) & ~32'd1`. `redirect_valid` asserts when `ex_valid && (ex_jump || (ex_branch && ex_branch_taken))`.

### Stage 4: MEM — Memory Access
- **RTL Module:** `load_store_unit` (`rtl/riscv_core/load_store_unit.sv`).
- **Inputs:** `mem_valid`, `mem_mem_read`, `mem_mem_write`, `mem_funct3`, `mem_alu_result` (`addr_i`), `mem_rs2_data` (`wdata_i`), `dmem_ready_i`, `dmem_rdata_i`, `dmem_error_i`.
- **Outputs:** `mem_load_data` (`load_data_o`), `lsu_busy` (`busy_o`), `lsu_error` (`error_o`), `dmem_req_o`, `dmem_addr_o` (`{addr_i[31:2], 2'b00}`), `dmem_we_o`, `dmem_wdata_o`, `dmem_be_o`.
- **Operation:**
  1. Asserts `dmem_req_o = valid_i && (mem_read_i || mem_write_i)`.
  2. Generates byte-enables (`dmem_be_o`) and replicated write data (`dmem_wdata_o`) for `SB`, `SH`, `SW`.
  3. Extracts and sign/zero-extends `LB`, `LH`, `LW`, `LBU`, `LHU` from `dmem_rdata_i` using `addr_i[1:0]`.
  4. `busy_o = req_active && !dmem_ready_i`, which freezes the entire pipeline (`pc_stall`, `if_id_stall`, `id_ex_stall`, `exmem_stall`, `memwb_stall`).

### Stage 5: WB — Write Back
- **RTL Modules:** `mem_wb_reg` (`mem_wb_reg.sv`) + write-back port of `register_file` (`register_file.sv`).
- **Operation:**
  1. `mem_wb_reg` performs the write-back mux combinationally (`WB_ALU=2'b00` → `alu_result_i`, `WB_MEM=2'b01` → `load_data_i`, `WB_PC4=2'b10` → `pc_plus4_i`) and registers `wb_data_o`, `wb_rd_addr_o`, `wb_reg_write_o`, and `wb_valid_o`.
  2. `register_file` writes `wb_data` to `regs[wb_rd_addr]` on `posedge clk_i` when `wb_valid && wb_reg_write && (wb_rd_addr != 5'd0)`.

---

## 4. Pipeline Register Analysis

All four pipeline registers are implemented as dedicated synchronous modules (`always_ff @(posedge clk_i)`) with priority: `!rst_ni` > `flush_i` > `!stall_i` (hold when `stall_i == 1`).

| Register | Module / File | Stored Signals | Reset / Flush Behavior | Stall Condition |
| :--- | :--- | :--- | :--- | :--- |
| **IF/ID** | `if_id_reg` (`if_id_reg.sv`) | `valid_o`, `pc_o`, `pc_plus4_o`, `instr_o` | `valid_o<=0`, `pc*<=0`, `instr_o<=32'h0000_0013` (NOP) | `lsu_busy \|\| hz_stall_id` |
| **ID/EX** | `id_ex_reg` (`id_ex_reg.sv`) | `valid_o`, `pc_o`, `pc_plus4_o`, `rs1_data_o`, `rs2_data_o`, `imm_o`, `rs1_addr_o`, `rs2_addr_o`, `rd_addr_o`, `funct3_o`, `alu_op_o`, `alu_src_a_o`, `alu_src_b_o`, `branch_o`, `jump_o`, `jalr_o`, `mem_read_o`, `mem_write_o`, `reg_write_o`, `wb_sel_o` | All outputs cleared to `0` (bubble) | `lsu_busy` |
| **EX/MEM** | `ex_mem_reg` (`ex_mem_reg.sv`) | `valid_o`, `pc_plus4_o`, `alu_result_o`, `rs2_data_o`, `rd_addr_o`, `funct3_o`, `mem_read_o`, `mem_write_o`, `reg_write_o`, `wb_sel_o` | All outputs cleared to `0` (`flush_i` tied to `1'b0` in `cpu_core`) | `lsu_busy` |
| **MEM/WB** | `mem_wb_reg` (`mem_wb_reg.sv`) | `valid_o`, `rd_addr_o`, `reg_write_o`, `wb_data_o` (muxed from `alu_result_i`, `load_data_i`, `pc_plus4_i`) | All outputs cleared to `0` (`flush_i` tied to `1'b0` in `cpu_core`) | `lsu_busy` |

---

## 5. Control Signal Analysis

| Signal | Source Module | Destination Module(s) | Function | Verified |
| :--- | :--- | :--- | :--- | :--- |
| `imm_type_o[2:0]` | `control_unit` | `immediate_generator` | Selects I/S/B/U/J immediate extraction (`000`–`100`) | Yes |
| `alu_op_o[3:0]` | `control_unit` | `id_ex_reg` → `alu` | Selects ALU operation (`ADD`..`PASS_B`) | Yes |
| `alu_src_a_o` | `control_unit` | `id_ex_reg` → `cpu_core` mux | `0`: forwarded `rs1`, `1`: `ex_pc` (`AUIPC`) | Yes |
| `alu_src_b_o` | `control_unit` | `id_ex_reg` → `cpu_core` mux | `0`: forwarded `rs2`, `1`: `ex_imm` | Yes |
| `mem_read_o` | `control_unit` | `id_ex_reg` → `hazard_unit`, `ex_mem_reg` → `load_store_unit`, `forwarding_unit` | Indicates load instruction | Yes |
| `mem_write_o` | `control_unit` | `id_ex_reg` → `ex_mem_reg` → `load_store_unit` | Indicates store instruction | Yes |
| `reg_write_o` | `control_unit` | `id_ex_reg` → `ex_mem_reg` → `mem_wb_reg` → `register_file`, `forwarding_unit` | Enables `rd` write-back | Yes |
| `wb_sel_o[1:0]` | `control_unit` | `id_ex_reg` → `ex_mem_reg` → `mem_wb_reg` | `00`: ALU, `01`: MEM, `10`: `PC+4` | Yes |
| `branch_o` | `control_unit` | `id_ex_reg` → `cpu_core` redirect logic | Enables conditional branch redirect | Yes |
| `jump_o` | `control_unit` | `id_ex_reg` → `cpu_core` redirect logic | Unconditional jump (`JAL`/`JALR`) | Yes |
| `jalr_o` | `control_unit` | `id_ex_reg` → `cpu_core` redirect logic | `1`: `jalr_target`, `0`: `branch_target` | Yes |
| `sys_ecall_o`, `sys_ebreak_o`, `sys_fence_o` | `control_unit` | `cpu_core` (`_unused_ok`) | Decoded system flags (unused in baseline) | Yes |

---

## 6. Data Hazard Analysis
Consider consecutive dependent instructions:
```asm
add x5, x1, x2   # writes x5
sub x6, x5, x3   # reads x5 (1-cycle RAW -> resolved by EX/MEM forwarding)
and x7, x6, x4   # reads x6 (1-cycle RAW -> resolved by EX/MEM forwarding)
```
And a load-use dependency:
```asm
lw  x5, 0(x1)    # load result only available after MEM
sub x6, x5, x3   # needs x5 in EX -> 1-cycle stall + bubble, then MEM/WB forwarding
```

| Hazard Type | Detection Logic (`hazard_unit` / `forwarding_unit`) | Register Comparison | Pipeline Action |
| :--- | :--- | :--- | :--- |
| **EX/MEM RAW (non-load)** | `forwarding_unit`: `ex_mem_valid_i && ex_mem_reg_write_i && (ex_mem_rd_addr_i != 0) && !ex_mem_mem_read_i` | `ex_mem_rd_addr_i == ex_rs1/2_addr_i` | Forward `mem_alu_result` (`2'b10`) to EX, zero stalls |
| **MEM/WB RAW** | `forwarding_unit`: `mem_wb_valid_i && mem_wb_reg_write_i && (mem_wb_rd_addr_i != 0)` | `mem_wb_rd_addr_i == ex_rs1/2_addr_i` | Forward `wb_data` (`2'b01`) to EX, zero stalls |
| **WB→ID Same-Cycle RAW** | `cpu_core`: `wb_valid && wb_reg_write && (wb_rd_addr != 0)` | `wb_rd_addr == id_rs1/2` | Bypass `wb_data` into `id_rs1_fwd`/`id_rs2_fwd` |
| **Load-Use RAW** | `hazard_unit`: `id_ex_valid_i && id_ex_mem_read_i && (id_ex_rd_i != 0) && if_id_valid_i` | `(if_id_rs1_used_i && if_id_rs1_i == id_ex_rd_i) \|\| (if_id_rs2_used_i && if_id_rs2_i == id_ex_rd_i)` | Stall `PC` & `IF/ID` 1 cycle; insert bubble (`0`) into `ID/EX`; next cycle `MEM/WB` forwards loaded data |

---

## 7. Forwarding Unit Analysis (`forwarding_unit.sv`)
- **Paths Supported:**
  1. `EX/MEM → EX` (`2'b10`, Priority 1): Routes `mem_alu_result` to `fwd_rs1_val` / `fwd_rs2_val`. Blocked when `ex_mem_mem_read_i == 1` (load data not yet ready).
  2. `MEM/WB → EX` (`2'b01`, Priority 2): Routes `wb_data` to `fwd_rs1_val` / `fwd_rs2_val`.
  3. `ID/EX RegFile` (`2'b00`, Priority 3): Default `ex_rs1_data` / `ex_rs2_data`.
- **Example (`add x5, x1, x2` followed by `sub x6, x5, x3`):** When `sub` is in EX, `add` is in MEM (`ex_mem_reg_write_i=1`, `ex_mem_rd_addr_i=5`, `ex_mem_mem_read_i=0`). `forwarding_unit` outputs `fwd_sel_a = 2'b10`, so `sub` receives `mem_alu_result` directly without waiting for WB.
- **Note:** Forwarded `fwd_rs2_val` also feeds `ex_mem_reg.rs2_data_i` (for `SW` store data) and `fwd_rs1_val` feeds `jalr_target`.

```mermaid
flowchart LR
    IDEX_RS["ID/EX: ex_rs1_data / ex_rs2_data\n(2'b00)"] --> MUX_A["Forwarding Muxes\nfwd_sel_a / fwd_sel_b"]
    EXMEM_ALU["EX/MEM: mem_alu_result\n(2'b10, Priority 1)"] --> MUX_A
    MEMWB_DATA["MEM/WB: wb_data\n(2'b01, Priority 2)"] --> MUX_A
    MUX_A --> ALU["alu + jalr_target + ex_mem_reg(rs2)"]
```

---

## 8. Control Hazard Analysis
- **Resolution Stage:** **EX stage** (`cpu_core.sv` lines 465–485).
- **Condition & Target:**
  - `JAL`: `redirect_valid = 1`, `redirect_pc = ex_pc + ex_imm`.
  - `JALR`: `redirect_valid = 1`, `redirect_pc = (fwd_rs1_val + ex_imm) & ~32'd1`.
  - Conditional Branches (`BEQ/BNE/BLT/BGE/BLTU/BGEU`): `alu.branch_taken_o` evaluates `fwd_rs1_val` vs `fwd_rs2_val`. If `ex_valid && ex_branch && ex_branch_taken`, `redirect_valid = 1`, `redirect_pc = ex_pc + ex_imm`.
- **Wrong-Path Handling:** `hazard_unit` asserts `flush_if_id_o = 1` and `bubble_id_ex_o = 1`, flushing the two wrong-path instructions in `IF/ID` and `ID/EX` (2-cycle penalty) while `cpu_core` squashes `if_fetch_valid_q` and `if_skid_valid_q` and `pc_unit` loads `redirect_pc`.

```mermaid
flowchart TD
    EX_EVAL["EX Stage: Branch / Jump Eval"] -->|"Not Taken"| SEQ["Continue Sequential Fetch (PC+4)"]
    EX_EVAL -->|"Taken / JAL / JALR (redirect_valid=1)"| REDIR["pc_unit <= redirect_pc"]
    EX_EVAL -->|"redirect_valid=1"| FLUSH["hazard_unit: flush_if_id=1, bubble_id_ex=1\ncpu_core: squash if_fetch_valid_q & if_skid_valid_q"]
```

---

## 9. Stall and Flush Analysis

| Condition | Detection Logic | Pipeline Response | RTL Location |
| :--- | :--- | :--- | :--- |
| **Bus Wait (`lsu_busy`)** | `req_active && !dmem_ready_i` | `pc_stall=1`, `if_id_stall=1`, `id_ex_stall=1`, `exmem_stall=1`, `memwb_stall=1` (entire pipeline frozen; no flushes) | `load_store_unit.sv`, `hazard_unit.sv`, `cpu_core.sv` |
| **Load-Use Hazard** | `id_ex_mem_read_i && (id_ex_rd_i != 0)` matching `if_id_rs1/2` | `hz_stall_if=1` (hold PC), `hz_stall_id=1` (hold `IF/ID`), `hz_bubble_id_ex=1` (clear `ID/EX` to 0) | `hazard_unit.sv` |
| **Branch/Jump Redirect** | `ex_valid && (ex_jump \|\| (ex_branch && ex_branch_taken))` | `pc_unit` loads `redirect_pc`; `hz_flush_if_id=1` (`IF/ID` → NOP); `hz_bubble_id_ex=1` (`ID/EX` → 0); IF skid/fetch squashed | `cpu_core.sv`, `hazard_unit.sv`, `pc_unit.sv` |

- **Stall vs. Flush:** A **stall** freezes upstream registers so the same instruction remains in place (e.g., `lsu_busy` or `load_use_hazard` holding `IF/ID`), whereas a **flush/bubble** overwrites a pipeline register with a benign `valid=0` / NOP state to discard speculative wrong-path instructions or create a 1-cycle gap.

---

## 10. Instruction Execution Walkthroughs (Verified in RTL)

| Instruction | Format | Decode (`control_unit`) | Register Reads | EX (`alu` / Target) | MEM (`load_store_unit`) | WB (`mem_wb_reg`) |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **ADD** | R-type | `alu_op=ALU_ADD`, `alu_src_a=0`, `alu_src_b=0`, `reg_write=1`, `wb_sel=WB_ALU` | `rs1`, `rs2` | `op_a + op_b` | Idle | `regs[rd] <= alu_result` |
| **SUB** | R-type | `alu_op=ALU_SUB` (`funct7[5]=1`), `alu_src_a=0`, `alu_src_b=0`, `reg_write=1`, `wb_sel=WB_ALU` | `rs1`, `rs2` | `op_a - op_b` | Idle | `regs[rd] <= alu_result` |
| **AND** | R-type | `alu_op=ALU_AND`, `alu_src_a=0`, `alu_src_b=0`, `reg_write=1`, `wb_sel=WB_ALU` | `rs1`, `rs2` | `op_a & op_b` | Idle | `regs[rd] <= alu_result` |
| **OR** | R-type | `alu_op=ALU_OR`, `alu_src_a=0`, `alu_src_b=0`, `reg_write=1`, `wb_sel=WB_ALU` | `rs1`, `rs2` | `op_a \| op_b` | Idle | `regs[rd] <= alu_result` |
| **ADDI** | I-type | `imm_type=IMM_I`, `alu_op=ALU_ADD`, `alu_src_b=1`, `reg_write=1`, `wb_sel=WB_ALU` | `rs1` | `op_a + signext(imm12)` | Idle | `regs[rd] <= alu_result` |
| **LW** | I-type | `imm_type=IMM_I`, `alu_op=ALU_ADD`, `alu_src_b=1`, `mem_read=1`, `reg_write=1`, `wb_sel=WB_MEM` | `rs1` | Effective addr `rs1 + imm` | `dmem_req_o=1`, `dmem_we_o=0`, `load_data_o=dmem_rdata_i` | `regs[rd] <= load_data` |
| **SW** | S-type | `imm_type=IMM_S`, `alu_op=ALU_ADD`, `alu_src_b=1`, `mem_write=1`, `reg_write=0` | `rs1`, `rs2` | Effective addr `rs1 + imm`; `fwd_rs2_val` latched | `dmem_req_o=1`, `dmem_we_o=1`, `dmem_be_o=4'b1111` | No WB |
| **BEQ** | B-type | `imm_type=IMM_B`, `alu_op=ALU_SUB`, `branch=1`, `reg_write=0` | `rs1`, `rs2` | `branch_taken = (op_a == op_b)`; if taken, `redirect_pc = ex_pc + imm` | Idle (flushes IF/ID & ID/EX if taken) | No WB |
| **JAL** | J-type | `imm_type=IMM_J`, `jump=1`, `jalr=0`, `reg_write=1`, `wb_sel=WB_PC4` | None | `redirect_valid=1`, `redirect_pc = ex_pc + imm` | Idle (flushes IF/ID & ID/EX) | `regs[rd] <= pc_plus4` |

---

## 11. RTL Module Dependency Map
`rv32i_soc_top` → `cpu_core` → { `pc_unit`, `if_id_reg`, `instruction_decoder`, `control_unit`, `immediate_generator`, `register_file`, `id_ex_reg`, `hazard_unit`, `forwarding_unit`, `alu`, `ex_mem_reg`, `load_store_unit`, `mem_wb_reg` }.

---

## 12. Important Observations
1. **Clean Separation of `lsu_busy`:** Because `lsu_busy` freezes all 5 pipeline stages (`pc_stall`..`memwb_stall`), adding a multi-cycle Security MMIO slave on `bus_interconnect` will naturally stall the CPU without corrupting pipeline state.
2. **Untapped Fault/Exception Signals:** `id_illegal_instr`, `id_sys_ecall`, `id_sys_ebreak`, `imem_error_i`, and `lsu_error` already exist in `cpu_core` but are currently tied to `_unused_ok`.
3. **Skid Buffer Interaction:** Any future core stall/halt signal from a Fault Recovery Controller must respect `pc_stall` and `if_skid_valid_q` so instruction fetch state stays coherent.

---

## 13. Unverified Implementation Details
- Individual peripheral internals (`uart_controller.sv`, `spi_master.sv`, `timer.sv`, `interrupt_controller.sv`) have not yet been read line-by-line (planned for Day 3).
- Full Phase 5 architectural/differential test suites have not yet been executed in `SecureCore-RV32I`.

---

## 14. Potential Security Integration Points
Documented in detail in [security_integration_observations.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/security_integration_observations.md).

---

## 15. Day 2 Completion Summary & Checklist
Day 2 completed a full RTL inspection of `cpu_core` and all 13 core submodules, documenting every stage, pipeline register, control signal, hazard/forwarding path, stall/flush condition, and instruction walkthrough.

- [x] Review Day 1 documentation.
- [x] Identify actual pipeline stages.
- [x] Analyze instruction fetch.
- [x] Analyze instruction decode.
- [x] Analyze execute stage.
- [x] Analyze memory stage.
- [x] Analyze write-back stage.
- [x] Analyze pipeline registers.
- [x] Identify control signals.
- [x] Analyze data hazards.
- [x] Analyze forwarding logic.
- [x] Analyze control hazards.
- [x] Analyze stall and flush behavior.
- [x] Complete instruction walkthroughs.
- [x] Document security integration observations.
- [x] Complete Day 2 report.
