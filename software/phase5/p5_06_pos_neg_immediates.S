/* p5_06_pos_neg_immediates.S: Sign extension of positive & negative immediates */
.section .text
.globl _start
_start:
    /* Small positive immediate */
    addi  x1, x0, 15
    /* Negative immediate sign-extended to 32 bits */
    addi  x2, x0, -15

    add   x3, x1, x2        /* 15 + (-15) == 0 */
    bne   x3, x0, fail

    /* Negative bitwise AND immediate */
    andi  x4, x2, 0xFF      /* Sign-extended -15 & 0x0FF = 0x000000F1 */
    li    x5, 0xF1
    bne   x4, x5, fail

    lui   x6, 0x10000
    li    x7, 1
    sw    x7, 0(x6)
pass:
    j pass
fail:
    lui   x6, 0x10000
    li    x7, 0xDEAD
    sw    x7, 0(x6)
    j fail
