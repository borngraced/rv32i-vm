int main() {
  int arr[5];
  for (int i = 0; i < 5; i++) {
    arr[i] = i << 2;
    arr[i] = arr[i] - i;
    arr[i] = arr[i] | i;
    arr[i] = arr[i] ^ i;
  }
}
