/* p5_18_spi_transfer_config.S: SPI configuration registers */
.section .text
.globl _start
_start:
    lui   x1, 0x20001       /* SPI Base: 0x2000_1000 */

    /* Configure control register: Mode 0, 8-bit width, Prescaler = 4 */
    li    x2, 0x0408        /* Prescaler=4, bits=8 */
    sw    x2, 0(x1)         /* SPI_CTRL */
    lw    x3, 0(x1)
    bne   x2, x3, fail

    /* Select Chip Select 0 */
    li    x4, 0x01
    sw    x4, 12(x1)        /* SPI_CS */
    lw    x5, 12(x1)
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
