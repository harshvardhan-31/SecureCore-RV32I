/* p5_03_signed_unsigned_comp.S: Signed vs unsigned comparisons */
.section .text
.globl _start
_start:
    li    x1, -1            /* 0xFFFFFFFF: signed -1, unsigned 4294967295 */
    li    x2, 1             /* 0x00000001 */

    /* Signed SLT: -1 < 1 -> 1 */
    slt   x3, x1, x2
    /* Unsigned SLTU: 4294967295 < 1 -> 0 */
    sltu  x4, x1, x2

    bne   x3, x2, fail      /* x3 must be 1 */
    bne   x4, x0, fail      /* x4 must be 0 */

    /* Branch signed BLT: x1 < x2 (taken) */
    blt   x1, x2, branch_ok
    j fail
branch_ok:
    /* Branch unsigned BLTU: x1 < x2 (not taken) */
    bltu  x1, x2, fail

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
