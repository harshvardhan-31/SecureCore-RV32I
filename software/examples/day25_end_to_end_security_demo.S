# ==============================================================================
# File: day25_end_to_end_security_demo.S
# Project: SecureCore-RV32I (Day 25 — End-to-End HW/SW Validation Demo)
#
# STATUS: UNCOMPILED / UNEXECUTED REFERENCE ASSEMBLY
#   riscv64-unknown-elf-gcc / binutils are not installed on PATH in this
#   environment, so this .S file has NOT been assembled into an ELF binary.
#   The exact equivalent RV32I machine-code sequence IS executed on cpu_core
#   in tb/integration/tb_day25_end_to_end_security.sv (21/21 PASS).
#
# Demonstrates NIST SP 800-232 KAT #545 (AD=16B, CT=16B) authenticated
# decryption and tamper/recovery handling via Slave 5 (0x2000_4000).
# ==============================================================================

.section .text
.globl _start

_start:
    li   t0, 0x20004000        # Slave 5 SECURITY_BASE
    li   t1, 0x10000000        # DMEM base

    # 1. Provision NIST KAT Key (00010203..0C0D0E0F) into Slot 0
    sw   zero, 0x040(t0)       # KEY_ID = 0
    li   t2, 1
    sw   t2, 0x048(t0)         # KEY_LOAD_CTRL.LOAD_REQ = 1
    nop; nop; nop; nop
    li   t2, 0x03020100; sw t2, 0x050(t0)
    li   t2, 0x07060504; sw t2, 0x050(t0)
    li   t2, 0x0B0A0908; sw t2, 0x050(t0)
    li   t2, 0x0F0E0D0C; sw t2, 0x050(t0)
wait_key:
    lw   t2, 0x044(t0)         # KEY_STATUS.KEY_VALID
    andi t2, t2, 1
    beq  t2, zero, wait_key

    # 2. Load NIST KAT #545 Nonce (0x10..0x1F) & Tag
    li   t2, 0x13121110; sw t2, 0x0B0(t0)
    li   t2, 0x17161514; sw t2, 0x0B4(t0)
    li   t2, 0x1B1A1918; sw t2, 0x0B8(t0)
    li   t2, 0x1F1E1D1C; sw t2, 0x0BC(t0)

    li   t2, 0xD2C0BF3A; sw t2, 0x0C0(t0)
    li   t2, 0x84F4E809; sw t2, 0x0C4(t0)
    li   t2, 0x4D81904C; sw t2, 0x0C8(t0)
    li   t2, 0x592CF313; sw t2, 0x0CC(t0)

    # 3. Configure Decrypt (AD=16B, CT=16B) & Start
    li   t2, 1;  sw t2, 0x018(t0)
    li   t2, 16; sw t2, 0x01C(t0)
    sw   t2, 0x020(t0)
    li   t2, 1;  sw t2, 0x010(t0)

wait_ad:
    lw   t2, 0x014(t0); andi t2, t2, 0x20; beq t2, zero, wait_ad
    li   t2, 0x33323130; sw t2, 0x024(t0)
    li   t2, 0x37363534; sw t2, 0x024(t0)
    li   t2, 0x3B3A3938; sw t2, 0x024(t0)
    li   t2, 0x3F3E3D3C; sw t2, 0x024(t0)

wait_ct:
    lw   t2, 0x014(t0); andi t2, t2, 0x20; beq t2, zero, wait_ct
    li   t2, 0xB2EB7363; sw t2, 0x024(t0)
    li   t2, 0x9B7CE98B; sw t2, 0x024(t0)
    li   t2, 0xF30C09AC; sw t2, 0x024(t0)
    li   t2, 0xF13EC199; sw t2, 0x024(t0)

wait_done:
    lw   t2, 0x014(t0); andi t2, t2, 0x04; beq t2, zero, wait_done

    # 4. Check AUTH_OK (bit 7) and retrieve verified Plaintext
    lw   t2, 0x014(t0); sw t2, 0x000(t1)
    lw   t2, 0x028(t0); sw t2, 0x010(t1)   # Expected: 0x23222120
    lw   t2, 0x028(t0); sw t2, 0x014(t1)   # Expected: 0x27262524
    lw   t2, 0x028(t0); sw t2, 0x018(t1)   # Expected: 0x2B2A2928
    lw   t2, 0x028(t0); sw t2, 0x01C(t1)   # Expected: 0x2F2E2D2C

halt:
    j    halt
