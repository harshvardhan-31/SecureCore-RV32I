/* p5_11_jal_link_address.S: JAL link address verification */
.section .text
.globl _start
_start:
    /* JAL to function, x1 receives PC + 4 */
jal_instr:
    jal   x1, test_target
after_jal:
    /* Should resume here */
    lui   x5, 0x10000
    li    x6, 1
    sw    x6, 0(x5)
pass:
    j pass

test_target:
    /* Return to address in x1 */
    jalr  x0, x1, 0
    /* Unreachable */
fail:
    lui   x5, 0x10000
    li    x6, 0xDEAD
    sw    x6, 0(x5)
    j fail
