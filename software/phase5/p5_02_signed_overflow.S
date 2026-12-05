/* p5_02_signed_overflow.S: 32-bit signed overflow and wraparound */
.section .text
.globl _start
_start:
    lui   x1, 0x80000
    addi  x1, x1, -1        /* x1 = 0x7FFFFFFF */
    addi  x2, x1, 1         /* Overflow: 0x7FFFFFFF + 1 -> 0x80000000 */

    lui   x3, 0x80000       /* x3 = 0x80000000 */
    addi  x4, x3, -1        /* Underflow: 0x80000000 - 1 -> 0x7FFFFFFF */

    /* Check results */
    bne   x2, x3, fail
    bne   x4, x1, fail

    lui   x5, 0x10000
    li    x6, 1
    sw    x6, 0(x5)
pass:
    j pass
fail:
    lui   x5, 0x10000
    li    x6, 0xDEAD
    sw    x6, 0(x5)
    j fail
