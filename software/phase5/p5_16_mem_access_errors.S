/* p5_16_mem_access_errors.S: Unmapped address access handling */
.section .text
.globl _start
_start:
    /* Access unmapped address space (e.g., 0x3000_0000) */
    /* Bus interconnect must return ready=1 and error=1 without hanging */
    lui   x1, 0x30000
    lw    x2, 0(x1)         /* Should return 0x00000000 on error */

    /* Verify pipeline proceeds to valid DMEM */
    lui   x3, 0x10000
    li    x4, 1
    sw    x4, 0(x3)
pass:
    j pass
