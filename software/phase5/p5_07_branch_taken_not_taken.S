/* p5_07_branch_taken_not_taken.S: Branch prediction and flush resolution */
.section .text
.globl _start
_start:
    li    x1, 10
    li    x2, 20

    /* Branch not taken (static not-taken predict right, no flush) */
    beq   x1, x2, fail
    addi  x3, x0, 1

    /* Branch taken (static not-taken predict wrong, flush IF/ID and ID/EX) */
    bne   x1, x2, target_taken
    addi  x3, x0, 99        /* Must be flushed */
    j fail

target_taken:
    bne   x3, x0, pass_check
    j fail

pass_check:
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
