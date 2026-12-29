# Day 25 — End-to-End Integration Verification Guide

**Project:** SecureCore-RV32I  
**Testbench:** [tb_day25_end_to_end_security.sv](../tb/integration/tb_day25_end_to_end_security.sv)  
**Software Reference:** [day25_end_to_end_security_demo.S](../software/examples/day25_end_to_end_security_demo.S)

---

## 1. Processor–Accelerator Transaction Flow
1. **Key Provisioning:** Trusted boot (`sec_admin_en_i=1`) writes `KEY_ID`, `KEY_LOAD_CTRL.LOAD`, and 4 words to `KEY_PROVISION_DATA` (`0x050`), then polls `KEY_STATUS.KEY_VALID`.
2. **Configuration:** Software writes `CRYPTO_CONFIG`, `CRYPTO_AD_LEN`, `CRYPTO_DATA_LEN` (plus `RX_NONCE_DATA0..3` and `CRYPTO_TAG_IN0..3` for decrypt), then writes `CRYPTO_CTRL.START=1`.
3. **32-bit Word Streaming:** Software polls `CRYPTO_STATUS.IN_READY` (`bit 5`) and writes 32-bit little-endian words to `CRYPTO_DATA_IN` (`0x024`). `security_mmio_wrapper` packs 128-bit beats into `ascon_ad` then `ascon_encrypt`/`ascon_decrypt`.
4. **Completion & Verification:** Software polls `CRYPTO_STATUS.DONE` (`bit 2`), checks `AUTH_OK` (`bit 7`) / `AUTH_FAIL` (`bit 3`), and pops 32-bit words from `CRYPTO_DATA_OUT` (`0x028`) (or `CRYPTO_TAG_OUT0..3` / `NONCE_DATA0..3`).

---

## 2. Verified Security Invariants
- `KEY_PROVISION_DATA` (`0x050`) reads always return `32'h0` and assert `s5_error=1`.
- Error responses (`s5_ready && s5_error`) always drive `s5_rdata = 32'h0`.
- Unauthenticated decryption plaintext is never emitted on `msg_out_valid_o` (`is_dec_q && msg_out_valid_o => auth_success_o`).
- `AUTH_OK` and `AUTH_FAIL` are mutually exclusive.

---

## 3. Reproduction Commands
```powershell
# Run Day 25 End-to-End Testbench
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1 -TestName tb_day25_end_to_end_security

# Run Full 39-Testbench Regression
powershell -ExecutionPolicy Bypass -File scripts/run_regression.ps1
```
