/* p5_05_all_imm_types.S: All RISC-V immediate formats */
.section .text
.globl _start
_start:
    /* I-type (12-bit signed) */
    addi  x1, x0, -2048
    addi  x2, x0, 2047

    /* U-type (20-bit upper) */
    lui   x3, 0xABCDE
    auipc x4, 0x00001

    /* S-type (12-bit store offset) */
    lui   x5, 0x10000
    sw    x1, 100(x5)
    lw    x6, 100(x5)
    bne   x1, x6, fail

    /* B-type and J-type tested via control flow */
    jal   x7, target_jal
fail:
    lui   x5, 0x10000
    li    x6, 0xDEAD
    sw    x6, 0(x5)
    j fail
target_jal:
    lui   x5, 0x10000
    li    x6, 1
    sw    x6, 0(x5)
pass:
    j pass
