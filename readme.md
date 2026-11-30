RISCV(32I) Emulator in Zig. Currently can run bare-metal C/Rust/Zig programs that uses the Standard and Compressed instructions rv32.. at the end, I expect the Emulator to be able to run any programs/games/tiny os :D. 

## Compiling C programs.
Install (https://github.com/johnwinans/riscv-toolchain-install-guide)[https://github.com/johnwinans/riscv-toolchain-install-guide]
Write a simple C program and compile with
```c
#include <stdint.h>

int main() {
    volatile uint32_t acc = 0;
      for (int i = 0; i < 8; i++) {
         acc = i * 3;
      }
      if (acc == 108) {
        acc = 0;
      } else {
        acc = 1;
      }

      return 0;
    }
```
```shell
rv32 gcc -O0 -march=rv32i -mabi=ilp32 -nostdlib -Ttext=0x0 start.s  assets/prog2.c -o assets/prog2.elf
```
then to text bin
```shell
rv32 objcopy -O binary assets/cext.elf assets/cext.bin
```
and run the program using the emulator
```shell
zig run src/main.zig -- assets/cext.bin -freference-trace=1
```

### FOR EDUCATIONAL PURPOSE ONLY. NO AI WAS USED. FOLLOW LIVE CODING VIDEOS HERE (https://www.youtube.com/@stackpointersp/videos)[https://www.youtube.com/@stackpointersp/videos]
