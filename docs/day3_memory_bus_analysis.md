# Day 3 — Memory, Bus, and Crossbar Architecture Analysis

## 1. Day 3 Objective
Perform a complete, RTL-verified analysis of the memory subsystem (`instruction_memory`, `data_memory`), custom bus interconnect (`bus_interconnect`), address decoding, read/write transaction handshakes, arbitration, peripheral connectivity (`uart_controller`, `spi_master`, `timer`, `interrupt_controller`), and future security bus integration points.

> [!NOTE]
> All module names, address ranges, register offsets, and signal behaviors in this report are **verified directly in RTL** (`rtl/memory/`, `rtl/bus/`, `rtl/peripherals/`, `rtl/integration/rv32i_soc_top.sv`, `rtl/riscv_core/load_store_unit.sv`).

---

## 2. Instruction Memory Analysis (`instruction_memory.sv`)
- **Module Name:** `instruction_memory` (`rtl/memory/instruction_memory.sv`)
- **Topology:** Dedicated Harvard instruction fetch port connected directly to `cpu_core` (`u_pc_unit` / IF skid logic) in `rv32i_soc_top.sv` (not behind `bus_interconnect`).
- **Depth & Organization:** Parameterized `MEM_SIZE_BYTES = 65536` (64 KiB = `NUM_WORDS = 16,384` x 32-bit words; optional `USE_OPENRAM_2KB` macro for 2 KiB Sky130 SRAM).
- **Addressing & Alignment:** 32-bit byte address (`addr_i[31:0]`); checks `addr_in_range` (`BASE_ADDR = 32'h0000_0000` to `0x0000_FFFF`) and word alignment (`addr_i[1:0] == 2'b00`), indexing `mem[addr_offset[15:2]]`.
- **Clocking, Reset & Latency:** Synchronous 1-cycle read on `posedge clk_i`. On `!rst_ni`, `ready_o <= 0`, `error_o <= 0`, `rdata_o <= 0`. Out-of-bounds or misaligned fetches assert `error_o <= 1`, `ready_o <= 1`, `rdata_o <= 0`.
- **Initialization:** `initial` block loads `INIT_FILE` via `$readmemh(INIT_FILE, mem)` when `INIT_FILE != ""`.

### Instruction Memory Interface Table
| Signal | Direction | Width | Function | RTL Verified |
| :--- | :--- | :--- | :--- | :--- |
| `clk_i` | Input | 1 | System clock | Yes |
| `rst_ni` | Input | 1 | Synchronous active-low reset | Yes |
| `req_i` | Input | 1 | Instruction fetch request (`pc_unit.imem_req_o = rst_ni`) | Yes |
| `addr_i` | Input | 32 | 32-bit byte fetch address (`pc_unit.imem_addr_o = pc_q`) | Yes |
| `rdata_o` | Output | 32 | 32-bit fetched instruction word (registered, 1-cycle latency) | Yes |
| `ready_o` | Output | 1 | Fetch completion strobe (1 cycle after `req_i`) | Yes |
| `error_o` | Output | 1 | Asserted if out-of-range or `addr_i[1:0] != 2'b00` | Yes |

---

## 3. Data Memory Analysis (`data_memory.sv`)
- **Module Name:** `data_memory` (`rtl/memory/data_memory.sv`)
- **Topology:** Connected as **Slave 0** (`s0_*`) of `bus_interconnect` (`BASE_ADDR = 32'h1000_0000`, `MEM_SIZE_BYTES = 65536` / 64 KiB).
- **Storage Organization:** Four 8-bit byte-lane arrays (`mem_b0`..`mem_b3`, each `16,384` entries) enabling single-cycle byte-masked writes (`SB`, `SH`, `SW`) and little-endian word reads (`LB`/`LH`/`LW`/`LBU`/`LHU` extracted by `load_store_unit`).
- **Clocking, Reset & Latency:** Single-cycle synchronous read/write on `req_i && !ready_o`. On `!rst_ni`, `ready_o <= 0`, `error_o <= 0`, `rdata_o <= 0`. Out-of-bounds or misaligned `addr_i[1:0] != 2'b00` asserts `error_o <= 1` with `ready_o <= 1`.
- **Initialization:** Optional `$readmemh(INIT_FILE, temp_mem)` split across byte lanes `mem_b0`..`mem_b3`.

### Data Memory Interface Table
| Signal | Direction | Width | Function | RTL Verified |
| :--- | :--- | :--- | :--- | :--- |
| `clk_i` / `rst_ni` | Input | 1 | System clock / synchronous active-low reset | Yes |
| `req_i` | Input | 1 | Bus slave request (`s0_req_o`) | Yes |
| `we_i` | Input | 1 | Write enable (`1` = store, `0` = load) | Yes |
| `addr_i` | Input | 32 | Word-aligned byte address (`{addr_i[31:2], 2'b00}` from LSU) | Yes |
| `wdata_i` | Input | 32 | Write data (lane-replicated by LSU for `SB`/`SH`) | Yes |
| `be_i` | Input | 4 | Byte-lane write enables (`mem_b0`..`mem_b3`) | Yes |
| `rdata_o` | Output | 32 | Little-endian 32-bit read data (`0` on write/error) | Yes |
| `ready_o` | Output | 1 | 1-cycle completion pulse | Yes |
| `error_o` | Output | 1 | Out-of-range or misaligned address error | Yes |

### Representative Load/Store Paths (`load_store_unit.sv`)
- **LW:** `EX` computes `mem_alu_result = rs1 + imm` → `LSU` drives `dmem_req_o=1`, `dmem_we_o=0`, `dmem_addr_o={addr[31:2], 2'b00}` → `data_memory` returns `rdata_o` on next clock with `ready_o=1` → `LSU` passes `dmem_rdata_i` to `mem_load_data` → `mem_wb_reg` selects `WB_MEM` and writes `regs[rd]`.
- **SW:** `EX` computes `mem_alu_result = rs1 + imm` and forwards `fwd_rs2_val` into `ex_mem_reg.rs2_data_o` → `LSU` drives `dmem_req_o=1`, `dmem_we_o=1`, `dmem_be_o=4'b1111`, `dmem_wdata_o=wdata_i` → `data_memory` writes all 4 byte lanes on `posedge clk_i` and pulses `ready_o=1`.

---

## 4. Memory Addressing & Memory Map
- **CPU Address Width:** 32-bit byte-addressed (`32'h0000_0000` – `32'hFFFF_FFFF`).
- **Harvard Split:** Instruction fetches go directly to `instruction_memory`; data loads/stores go through `load_store_unit` → `bus_interconnect`.
- **Peripheral vs. Memory Distinction:** `bus_interconnect.sv` performs full combinational address decoding on `m_addr_i[31:16]` (for DMEM) and `m_addr_i[31:12]` (for 4 KiB peripheral apertures).

| Component | Start Address | End Address | Size | Target / Slave | Status |
| :--- | :--- | :--- | :--- | :--- | :--- |
| Instruction Memory | `0x0000_0000` | `0x0000_FFFF` | 64 KiB | `instruction_memory` (Dedicated Port) | `VERIFIED IN RTL` |
| Data Memory | `0x1000_0000` | `0x1000_FFFF` | 64 KiB | `data_memory` (Slave 0) | `VERIFIED IN RTL` |
| UART Controller | `0x2000_0000` | `0x2000_0FFF` | 4 KiB | `uart_controller` (Slave 1) | `VERIFIED IN RTL` |
| SPI Master | `0x2000_1000` | `0x2000_1FFF` | 4 KiB | `spi_master` (Slave 2) | `VERIFIED IN RTL` |
| Timer | `0x2000_2000` | `0x2000_2FFF` | 4 KiB | `timer` (Slave 3) | `VERIFIED IN RTL` |
| Interrupt Controller | `0x2000_3000` | `0x2000_3FFF` | 4 KiB | `interrupt_controller` (Slave 4) | `VERIFIED IN RTL` |
| Security MMIO (Proposed) | `TBD` (e.g., `0x2000_4000`) | `TBD` (e.g., `0x2000_4FFF`) | 4 KiB | Proposed Slave 5 | `PROPOSED` |
| All Other Addresses | Unmapped | Unmapped | — | `bus_interconnect` returns `ready=1, error=1, rdata=0` | `VERIFIED IN RTL` |

---

## 5. System Bus / Interconnect Architecture (`bus_interconnect.sv`)
- **Module Name:** `bus_interconnect` (`rtl/bus/bus_interconnect.sv`).
- **Topology:** **1-Master, 5-Slave custom synchronous point-to-multipoint bus** (not a multi-master crossbar; not AXI/AHB/Wishbone).
- **Request Broadcast & One-Hot Select:** `addr`, `we`, `wdata`, `be` are broadcast to all 5 slaves, while `s0_req_o`..`s4_req_o` are strictly one-hot (`m_req_i && sel_*`).
- **Response Mux:** Combinational mux selects `ready`, `rdata`, `error` from the decoded slave. Unmapped addresses return `m_ready_o=1`, `m_error_o=1`, `m_rdata_o=0`.

```mermaid
flowchart LR
    CPU["cpu_core (LSU Master)"] -->|"m_req, m_addr, m_we,\nm_wdata, m_be"| BUS["bus_interconnect\n(1M x 5S Decoder & Mux)"]
    BUS -->|"s0 (0x1000_0000)"| DMEM["Slave 0: data_memory"]
    BUS -->|"s1 (0x2000_0000)"| UART["Slave 1: uart_controller"]
    BUS -->|"s2 (0x2000_1000)"| SPI["Slave 2: spi_master"]
    BUS -->|"s3 (0x2000_2000)"| TMR["Slave 3: timer"]
    BUS -->|"s4 (0x2000_3000)"| INTC["Slave 4: interrupt_controller"]
    BUS -. "Proposed s5" .-> SEC["Slave 5: Security MMIO\n[PROPOSED]"]
```

---

## 6. Read & Write Transaction Analysis (Custom Valid/Ready + Wait States)
The bus uses a **custom synchronous `req` / `ready` / `error` handshake**:
- **Cycle 0 (Request):** `cpu_core` LSU asserts `dmem_req_o=1`, `dmem_addr_o`, `dmem_we_o`, `dmem_wdata_o`, `dmem_be_o`. Since `dmem_ready_i=0`, `lsu_busy=1` freezes all 5 pipeline stages. `bus_interconnect` decodes the address combinationally and asserts `sN_req_o=1`.
- **Cycle 1+ (Wait States / Completion):**
  - **Single-cycle slaves (`data_memory`, `timer`, `interrupt_controller`):** Sample `req_i && !ready_q` on `posedge clk_i`, perform the read/write, and assert `ready_o=1` (+ `rdata_o`/`error_o`) for 1 cycle.
  - **Multi-cycle wait-state slaves (e.g., `uart_controller` on `TXDATA` write while `tx_holding_valid == 1`):** Hold `ready_o=0` until ready; `lsu_busy` keeps the CPU stalled and request lines stable.
- **Completion:** When `m_ready_o=1` reaches `LSU`, `lsu_busy` drops to `0`, allowing the pipeline to advance on the next clock edge.

```mermaid
sequenceDiagram
    participant CPU as cpu_core (LSU)
    participant BUS as bus_interconnect
    participant SLV as Target Slave
    CPU->>BUS: Cycle 0: m_req=1, m_addr, m_we, m_wdata, m_be (lsu_busy=1)
    BUS->>SLV: sN_req=1 (decoded)
    Note over SLV: Optional wait states (ready=0, lsu_busy=1)
    SLV-->>BUS: Cycle 1+: sN_ready=1, sN_rdata, sN_error
    BUS-->>CPU: m_ready=1, m_rdata, m_error (lsu_busy=0)
```

---

## 7. Bus Arbitration & Access Control
- **Arbitration:** **None implemented** — not required because there is only **1 bus master** (`cpu_core` LSU).
- **Existing Access Restrictions:** None beyond basic address-range/alignment error reporting (`error_o=1` on unmapped/misaligned/WO-read/disabled-TX). There is **no** privilege-level isolation, PMP, or memory protection in the baseline bus.

---

## 8. Peripheral Connectivity Table (`VERIFIED IN RTL`)

| Peripheral | Module / File | Base Address (4 KiB) | Key Registers (Offsets) | Wait States / Errors | IRQ Output |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **UART** | `uart_controller` (`uart_controller.sv`) | `0x2000_0000` | `0x00` TXDATA (WO), `0x04` RXDATA (RO), `0x08` STATUS (RO), `0x0C` CONTROL (RW), `0x10` BAUD_DIV (RW) | Stalls if TX busy; error on disabled TX or WO read | `uart_irq` |
| **SPI Master** | `spi_master` (`spi_master.sv`) | `0x2000_1000` | `0x00` TXDATA, `0x04` RXDATA, `0x08` STATUS, `0x0C` CONTROL, `0x10` CLK_DIV, `0x14` CS | 1-cycle reg access; `spi_cs_no[3:0]` | `spi_irq` |
| **Timer** | `timer` (`timer.sv`) | `0x2000_2000` | `0x00` COUNT (RO), `0x04` COMPARE (RW), `0x08` CONTROL (RW), `0x0C` IRQ_STATUS (W1C) | 1-cycle; error on unaligned/unmapped | `timer_irq` |
| **Interrupt Controller** | `interrupt_controller` (`interrupt_controller.sv`) | `0x2000_3000` | `0x00` PENDING (RO), `0x04` ENABLE (RW), `0x08` CLEAR (W1C), `0x0C` PRIORITY (Rsvd) | 1-cycle; sticky pending, `irq_o = \|(PENDING & ENABLE)` | `irq_o` (SoC top) |

---

## 9. Complete Data Flow Walkthroughs
1. **Instruction Fetch:** `pc_unit` drives `imem_req_o=rst_ni`, `imem_addr_o=pc_q` → `instruction_memory` reads `mem[addr[15:2]]` → next cycle `imem_ready_i=1`, `imem_rdata_i` enters `if_id_reg` (or `if_skid_*` if stalled).
2. **Load from Data Memory:** `LSU` drives `dmem_req_o=1, dmem_we_o=0, dmem_addr_o` → `bus_interconnect` decodes `16'h1000` → `s0_req_o=1` → `data_memory` assembles `{mem_b3..mem_b0}` → `s0_ready=1` → `LSU` sign/zero-extends → `mem_wb_reg` writes `register_file`.
3. **Store to Data Memory:** `LSU` drives `dmem_req_o=1, dmem_we_o=1, dmem_be_o, dmem_wdata_o` → `bus_interconnect` selects `s0_req_o=1` → `data_memory` writes masked byte lanes → `s0_ready=1`.
4. **CPU Accessing Peripheral (e.g., Timer):** `SW` to `0x2000_2004` (`COMPARE`) → `bus_interconnect` decodes `20'h20002` → `s3_req_o=1` → `timer` updates `compare_reg` and pulses `s3_ready=1`.
5. **Peripheral Read Returning to CPU:** `LW` from `0x2000_3000` (`PENDING`) → `bus_interconnect` selects `s4_req_o=1` → `interrupt_controller` returns `{28'h0, pending_reg}` on `s4_rdata` with `s4_ready=1` → `m_rdata_o` → `LSU.load_data_o` → `mem_wb_reg` → `register_file`.

---

## 10. Security Integration Opportunities & Proposed Bus Interface
- Detailed security integration points: [day3_security_integration_points.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/day3_security_integration_points.md)
- Proposed Slave 5 Security MMIO bus specification: [proposed_security_bus_integration.md](file:///c:/Users/Harshvardhan/Downloads/SecureCore-RV32I/docs/proposed_security_bus_integration.md)

---

## 11. Unverified Implementation Details & Important Observations
1. **Unverified:** `cpu_core` ties off `imem_error_i` and `lsu_error` to `_unused_ok` — bus/memory errors do not yet trap the CPU.
2. **Important Observation:** `bus_interconnect.sv` is clean, modular, and easily extensible to Slave 5 (`0x2000_4000–0x2000_4FFF`), and `lsu_busy` already supports arbitrary multi-cycle wait states for cryptographic operations.
3. **No Baseline Isolation:** Currently any instruction can access any peripheral or DMEM address; `security_monitor` and `key_manager` must enforce hardware isolation.

---

## 12. Day 3 Completion Summary & Checklist
Day 3 verified the complete memory, bus, and peripheral architecture directly from RTL.

- [x] Review Day 1 and Day 2 documentation.
- [x] Identify instruction memory.
- [x] Analyze instruction memory interface.
- [x] Identify data memory.
- [x] Analyze data memory interface.
- [x] Identify address width.
- [x] Investigate memory mapping.
- [x] Identify bus architecture.
- [x] Analyze address decoding.
- [x] Analyze read transactions.
- [x] Analyze write transactions.
- [x] Investigate arbitration.
- [x] Analyze peripheral connectivity.
- [x] Trace CPU-to-memory data flow.
- [x] Identify security integration points.
- [x] Document proposed security bus integration.
- [x] Complete Day 3 report.
