char ptr[13] = "Hello World";

int main() {
  asm volatile("mv a0, %0" : : "r"(ptr) : "0");
  asm volatile("li a7, 4");
  asm volatile("ecall");

  asm volatile("li a7, 1");
  asm volatile("andi a0, a0, 0");
  asm volatile("addi a0, a0, 34");
  asm volatile("ecall");
}
