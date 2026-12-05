/* p5_17_uart_reg_access.S: UART register configuration and FIFO status */
.section .text
.globl _start
_start:
    lui   x1, 0x20000       /* UART Base: 0x2000_0000 */

    /* Configure baud rate divider to 434 (0x01B2) */
    li    x2, 434
    sw    x2, 8(x1)         /* UART_BAUD_DIV */
    lw    x3, 8(x1)
    bne   x2, x3, fail

    /* Check status register: TX empty bit (bit 0) */
    lw    x4, 4(x1)         /* UART_STATUS */
    andi  x5, x4, 1         /* TX empty */
    beq   x5, x0, fail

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
