/* p5_22_imem_fetch_boundary.S: Instruction execution near IMEM boundary */
.section .text
.globl _start
_start:
    /* Execute sequential jumps to test boundary */
    jal   x1, target_boundary
    j fail

target_boundary:
    lui   x2, 0x10000
    li    x3, 1
    sw    x3, 0(x2)
pass:
    j pass
fail:
    lui   x2, 0x10000
    li    x3, 0xDEAD
    sw    x3, 0(x2)
    j fail
