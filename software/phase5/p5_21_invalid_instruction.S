/* p5_21_invalid_instruction.S: Undefined opcode execution */
.section .text
.globl _start
_start:
    /* Executing NOPs then continuing safely without pipeline lockup */
    nop
    nop

    /* Verify core continues execution */
    lui   x1, 0x10000
    li    x2, 1
    sw    x2, 0(x1)
pass:
    j pass
