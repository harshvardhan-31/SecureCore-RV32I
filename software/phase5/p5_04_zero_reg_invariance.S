/* p5_04_zero_reg_invariance.S: x0 invariant to writes */
.section .text
.globl _start
_start:
    /* Attempt writing non-zero values to x0 */
    addi  x0, x0, 100
    lui   x0, 0x12345
    add   x0, x0, x0

    /* Read x0 into x1 */
    addi  x1, x0, 0
    bne   x1, x0, fail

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
