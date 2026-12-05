/* p5_19_timer_compare.S: 64-bit Timer configuration and compare */
.section .text
.globl _start
_start:
    lui   x1, 0x20002       /* Timer Base: 0x2000_2000 */

    /* Set compare value low to 500 cycles */
    li    x2, 500
    sw    x2, 16(x1)        /* TIMER_CMP_LOW */
    sw    x0, 20(x1)        /* TIMER_CMP_HIGH = 0 */

    /* Enable timer and auto-reload */
    li    x3, 0x03          /* EN=1, AUTO_RELOAD=1 */
    sw    x3, 24(x1)        /* TIMER_CTRL */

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
