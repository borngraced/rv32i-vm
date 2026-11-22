char ptr[13] = "Hello World";

int main() {
  asm volatile("mv a0, %0" : : "r"(ptr) : "0");
  asm volatile("li a7, 4");
  asm volatile("ecall");
}
