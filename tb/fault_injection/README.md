# Fault Injection Environment (`tb/fault_injection/`)

## Components
- [fault_types.svh](fault_types.svh) — Fault type, category, and result enums.
- [fault_injector.sv](fault_injector.sv) — Cycle counter and deterministic injection scheduling.
- [fault_monitor.sv](fault_monitor.sv) — Concurrent key-leakage and pre-auth plaintext monitor.
- [fault_scoreboard.sv](fault_scoreboard.sv) — Detection/Containment/Recovery scoreboard.
- [tb_fault_injection_top.sv](tb_fault_injection_top.sv) — Top-level `rv32i_soc_top` fault-injection campaign (`FI-001`–`FI-010`).

## Execution & Waveform Generation
```powershell
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1 -TestName tb_fault_injection_top
vvp sim_out/vvp/tb_fault_injection_top.vvp
```
Waveform output: `sim_out/day29_fault_injection.vcd` (ignored by `.gitignore`).
