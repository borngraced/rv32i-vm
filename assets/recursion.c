int recursion(int initial) {
  if (initial == 0) {
    return 0;
  }
  return recursion(initial - 1) + initial;
}

int main() { recursion(5); }
