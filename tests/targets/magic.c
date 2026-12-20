#include <stdio.h>
#include <string.h>

// A tiny coverage-guided demo target. Reaching the four magic bytes takes a
// blackbox fuzzer a very long time; with edge coverage each matching prefix
// is a new path and the search converges quickly.
int main(void) {
	char buf[256] = {0};
	size_t n = fread(buf, 1, sizeof(buf) - 1, stdin);
	if (n > 3 && buf[0] == 'M' && buf[1] == 'A' && buf[2] == 'G' && buf[3] == 'C') {
		volatile int *p = (int *)0;
		*p = 42;
	}
	return 0;
}
