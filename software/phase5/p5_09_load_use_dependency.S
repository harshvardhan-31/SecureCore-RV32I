/* p5_09_load_use_dependency.S: 1-cycle stall bubble on load-use hazard */
.section .text
.globl _start
_start:
    lui   x1, 0x10000
    li    x2, 0x42
    sw    x2, 0(x1)

    /* Load into x3 followed immediately by dependent instruction reading x3 */
    lw    x3, 0(x1)
    addi  x4, x3, 10        /* Hardware must stall ID stage for 1 cycle and forward */

    li    x5, 0x4C          /* 0x42 + 10 = 0x4C */
    bne   x4, x5, fail

    li    x6, 1
    sw    x6, 4(x1)
pass:
    j pass
fail:
    lui   x1, 0x10000
    li    x6, 0xDEAD
    sw    x6, 4(x1)
    j fail
