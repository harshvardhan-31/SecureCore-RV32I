/* p5_14_data_mem_boundary.S: DMEM address boundary accesses */
.section .text
.globl _start
_start:
    /* Bottom boundary: 0x1000_0000 */
    lui   x1, 0x10000
    li    x2, 0x11223344
    sw    x2, 0(x1)
    lw    x3, 0(x1)
    bne   x2, x3, fail

    /* Top boundary: 0x1000_FFFC (last 4-byte word of 64 KiB DMEM) */
    lui   x4, 0x10010
    addi  x4, x4, -4        /* x4 = 0x1000FFFC */
    li    x5, 0x55667788
    sw    x5, 0(x4)
    lw    x6, 0(x4)
    bne   x5, x6, fail

    li    x7, 1
    sw    x7, 4(x1)
pass:
    j pass
fail:
    lui   x1, 0x10000
    li    x7, 0xDEAD
    sw    x7, 4(x1)
    j fail
