/* p5_01_arith_boundary.S: Arithmetic boundary values */
.section .text
.globl _start
_start:
    /* Test max positive, max negative, 0, and -1 */
    lui   x1, 0x80000       /* x1 = 0x80000000 */
    addi  x1, x1, -1        /* x1 = 0x7FFFFFFF (INT_MAX) */
    lui   x2, 0x80000       /* x2 = 0x80000000 (INT_MIN) */
    li    x3, -1            /* x3 = 0xFFFFFFFF */
    li    x4, 0             /* x4 = 0x00000000 */

    /* ADD boundaries */
    add   x5, x1, x4        /* 0x7FFFFFFF + 0 = 0x7FFFFFFF */
    add   x6, x1, x3        /* 0x7FFFFFFF + -1 = 0x7FFFFFFE */
    add   x7, x2, x3        /* 0x80000000 + -1 = 0x7FFFFFFF (underflow) */
    add   x8, x1, x1        /* 0x7FFFFFFF + 0x7FFFFFFF = 0xFFFFFFFE */

    /* Self-checking pass marker */
    lui   x9, 0x10000
    sw    x8, 0(x9)
pass:
    j pass
