/* p5_13_byte_halfword_load_store.S: LB, LBU, LH, LHU, SB, SH operations */
.section .text
.globl _start
_start:
    lui   x1, 0x10000
    li    x2, 0xAABBCCDD
    sw    x2, 0(x1)

    /* Test Byte Loads */
    lb    x3, 0(x1)         /* Little-endian byte 0: 0xDD -> sign-extended to 0xFFFFFFDD */
    lbu   x4, 0(x1)         /* 0xDD -> zero-extended to 0x000000DD */
    li    x5, 0xFFFFFFDD
    li    x6, 0x000000DD
    bne   x3, x5, fail
    bne   x4, x6, fail

    /* Test Halfword Loads */
    lh    x7, 0(x1)         /* Halfword 0: 0xCCDD -> sign-extended to 0xFFFFCCDD */
    lhu   x8, 0(x1)         /* 0xCCDD -> zero-extended to 0x0000CCDD */
    li    x9, 0xFFFFCCDD
    li    x10, 0x0000CCDD
    bne   x7, x9, fail
    bne   x8, x10, fail

    /* Store byte overwrite */
    li    x11, 0x55
    sb    x11, 0(x1)
    lw    x12, 0(x1)
    li    x13, 0xAABBCC55
    bne   x12, x13, fail

    li    x14, 1
    sw    x14, 4(x1)
pass:
    j pass
fail:
    lui   x1, 0x10000
    li    x14, 0xDEAD
    sw    x14, 4(x1)
    j fail
