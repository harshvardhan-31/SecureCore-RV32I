/* p5_15_bus_wait_state.S: Bus wait-state transactions */
.section .text
.globl _start
_start:
    /* Access Timer register (multi-cycle peripheral bus response) */
    lui   x1, 0x20002       /* Timer MMIO base 0x2000_2000 */
    lw    x2, 0(x1)         /* Read TIMER_VAL_LOW */
    lw    x3, 0(x1)         /* Consecutive read */

    /* Store value into Timer reload register */
    li    x4, 0x1000
    sw    x4, 8(x1)         /* TIMER_RELOAD_LOW */
    lw    x5, 8(x1)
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
