/* p5_10_branch_after_reg_dep.S: Branch with forwarded operands */
.section .text
.globl _start
_start:
    addi  x1, x0, 5
    addi  x2, x1, 5         /* x2 = 10 (EX stage) */
    /* Branch reading x2 immediately (forwarded into branch condition evaluator in EX) */
    li    x3, 10
    beq   x2, x3, branch_correct
    j fail

branch_correct:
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
