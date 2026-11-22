
.section .text.init
.global _start

_start:
    li sp, 0x00010000
    call main            
    li a7, 10
    li a0, 0
    ecall

main: 
      li     a7, 4
      lui  a0, %hi(string)
      addi a0, a0, %lo(string)
      # la     a0, greeting
      ecall
      ret

greeting:
        .string     "Hello World"
