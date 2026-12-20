#include <stdio.h>

// Reference implementation for differential tests: consumes stdin and always
// exits 0, so any crash in the target shows up as a divergence.
int main(void) {
	char buf[256];
	while (fread(buf, 1, sizeof(buf), stdin) > 0) {
	}
	return 0;
}
