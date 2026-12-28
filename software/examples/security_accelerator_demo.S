# ==============================================================================
# File: security_accelerator_demo.S
# Project: SecureCore-RV32I (Day 24 — Software Interface Reference Example)
#
# STATUS: UNEXECUTED REFERENCE ASSEMBLY
#   riscv64-unknown-elf-gcc / binutils are not installed on PATH in this
#   environment, so this .S file has NOT been assembled into an ELF binary.
#   The equivalent RV32I machine-code sequence IS assembled inline and
#   executed in tb/integration/tb_rv32i_security_interface.sv (17/17 PASS).
#
# Security Peripheral Base: 0x2000_4000 (Slave 5)
# ==============================================================================

.section .text
.globl _start

_start:
    li   t0, 0x20004000        # Slave 5 SECURITY_BASE
    li   t1, 0x10000000        # DMEM scratch base

    # 1. Read hardware version & capability
    lw   t2, 0x008(t0)         # SECURITY_VERSION (0x0001_0000)
    sw   t2, 0x000(t1)
    lw   t2, 0x00C(t0)         # SECURITY_CAPABILITY (0x0000_000F)
    sw   t2, 0x004(t1)

    # 2. Provision Key Slot 0 (requires sec_admin_en_i=1 & !LOCK_ADMIN)
    sw   zero, 0x040(t0)       # KEY_ID = 0
    li   t2, 1
    sw   t2, 0x048(t0)         # KEY_LOAD_CTRL.LOAD_REQ = 1
    nop
    nop
    nop
    nop
    li   t2, 0x03020100; sw t2, 0x050(t0)
    li   t2, 0x07060504; sw t2, 0x050(t0)
    li   t2, 0x0B0A0908; sw t2, 0x050(t0)
    li   t2, 0x0F0E0D0C; sw t2, 0x050(t0)
wait_key:
    lw   t2, 0x044(t0)         # KEY_STATUS
    andi t2, t2, 1
    beq  t2, zero, wait_key

    # Lock admin provisioning until reset (SEC_EN=1 | LOCK_ADMIN=1)
    li   t2, 9
    sw   t2, 0x000(t0)

    # 3. Encrypt 4B AD + 16B Plaintext
    sw   zero, 0x018(t0)       # CRYPTO_CONFIG = 0 (Encrypt)
    li   t2, 4;  sw t2, 0x01C(t0) # AD_LEN = 4
    li   t2, 16; sw t2, 0x020(t0) # DATA_LEN = 16
    li   t2, 1;  sw t2, 0x010(t0) # CRYPTO_CTRL.START = 1

wait_in_ad:
    lw   t2, 0x014(t0)
    andi t2, t2, 0x20          # IN_READY
    beq  t2, zero, wait_in_ad
    li   t2, 0xAABBCCDD
    sw   t2, 0x024(t0)         # CRYPTO_DATA_IN (AD)

wait_in_pt:
    lw   t2, 0x014(t0)
    andi t2, t2, 0x20
    beq  t2, zero, wait_in_pt
    li   t2, 0x11223344; sw t2, 0x024(t0)
    li   t2, 0x55667788; sw t2, 0x024(t0)
    li   t2, 0x99AABBCC; sw t2, 0x024(t0)
    li   t2, 0xDDEEFF00; sw t2, 0x024(t0)

wait_done:
    lw   t2, 0x014(t0)
    andi t2, t2, 0x04          # DONE
    beq  t2, zero, wait_done

    # 4. Read allocated Nonce, Ciphertext, and Authentication Tag
    lw   t2, 0x06C(t0); sw t2, 0x010(t1) # NONCE_DATA0
    lw   t2, 0x028(t0); sw t2, 0x020(t1) # CRYPTO_DATA_OUT[0]
    lw   t2, 0x02C(t0); sw t2, 0x030(t1) # CRYPTO_TAG_OUT0

halt:
    j    halt
