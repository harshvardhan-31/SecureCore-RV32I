/* p5_12_jalr_target_gen.S: JALR target generation with base register forwarding */
.section .text
.globl _start
_start:
    /* Target address calculated dynamically */
    la    x1, target_func
    /* Immediately jump using x1 (tests forwarding into JALR ALU target calculation) */
    jalr  x2, x1, 0
    j fail

target_func:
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
