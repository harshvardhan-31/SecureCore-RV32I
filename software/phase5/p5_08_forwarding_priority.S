/* p5_08_forwarding_priority.S: EX vs MEM forwarding priority */
.section .text
.globl _start
_start:
    /* Older producer writing x1 */
    addi  x1, x0, 10
    /* Newer producer writing x1 */
    addi  x1, x0, 20
    /* Consumer reading x1: EX stage producer (20) must take priority over MEM stage (10) */
    add   x2, x1, x0

    li    x3, 20
    bne   x2, x3, fail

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
