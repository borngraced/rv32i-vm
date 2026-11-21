#include <stdint.h>

int printf(const char *, ...);

int main() {
  int8_t val = -10;
  int result = 0;
  for (int8_t i = -10; i < 0; i++)
    result = i;

  printf("%d\n", result);
}
