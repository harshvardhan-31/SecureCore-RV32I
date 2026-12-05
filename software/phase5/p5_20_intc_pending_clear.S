/* p5_20_intc_pending_clear.S: Interrupt controller enable & W1C */
.section .text
.globl _start
_start:
    lui   x1, 0x20003       /* INTC Base: 0x2000_3000 */

    /* Enable IRQ 0 (Timer) and IRQ 1 (UART RX) */
    li    x2, 0x03
    sw    x2, 4(x1)         /* INT_ENABLE */
    lw    x3, 4(x1)
    bne   x2, x3, fail

    /* Clear pending status via write-1-to-clear */
    sw    x2, 0(x1)         /* INT_STATUS (W1C) */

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
