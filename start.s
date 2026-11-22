.section .text.init
.global _start

_start:
    li sp, 0x00010000
    call main            
    li a7, 10
    li a0, 0
    ecall

printf:
    li a7, 4
