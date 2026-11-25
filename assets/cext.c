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
