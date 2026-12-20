// vforge SanCov runtime shim.
//
// This file is linked into the *target*, not into the engine, so it stays a
// small C shim. The engine is pure V.
//
// Portable build (works on Windows/MinGW, Linux and macOS):
//   clang -O1 -g -fsanitize-coverage=trace-pc target.c vfrt.c -o target
//
// Guard build (ELF/Mach-O, where the linker synthesizes the guard section):
//   clang -O1 -g -fsanitize-coverage=trace-pc-guard target.c vfrt.c -o target
//
// The engine sets:
//   VF_MAP_PATH  path of the coverage file written on normal exit
//   VF_MAP_SIZE  bitmap size in bytes (default 65536)
//
// The map is written by a destructor, so a target that crashes or aborts
// produces no coverage file. Crashes are handled by the engine separately.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#if defined(_WIN32)
#include <windows.h>
#else
#include <dlfcn.h>
#endif

static uint8_t *vf_counters = 0;
static uint32_t vf_map_size = 65536;
static uint32_t vf_prev = 0;
static uint32_t vf_next_guard = 1;
static uintptr_t vf_base = 0;
static const char *vf_map_path = 0;

__attribute__((constructor)) static void vf_init(void) {
	vf_map_path = getenv("VF_MAP_PATH");
	const char *size = getenv("VF_MAP_SIZE");
	if (size) {
		uint32_t parsed = (uint32_t)atoi(size);
		if (parsed) {
			vf_map_size = parsed;
		}
	}
	vf_counters = (uint8_t *)calloc(vf_map_size, 1);
#if defined(_WIN32)
	vf_base = (uintptr_t)GetModuleHandleA(NULL);
#else
	Dl_info info;
	if (dladdr((void *)&vf_init, &info) && info.dli_fbase) {
		vf_base = (uintptr_t)info.dli_fbase;
	}
#endif
}

__attribute__((destructor)) static void vf_dump(void) {
	if (!vf_counters || !vf_map_path) {
		return;
	}
	FILE *f = fopen(vf_map_path, "wb");
	if (f) {
		fwrite(vf_counters, 1, vf_map_size, f);
		fclose(f);
	}
	free(vf_counters);
	vf_counters = 0;
}

// trace-pc mode: normalize the return address by the module base so ASLR does
// not change the bitmap between runs.
void __sanitizer_cov_trace_pc(void) {
	if (!vf_counters) {
		return;
	}
	uintptr_t pc = (uintptr_t)__builtin_return_address(0);
	if (vf_base && pc > vf_base) {
		pc -= vf_base;
	}
	uint32_t cur = (uint32_t)((pc >> 4) ^ (pc >> 16)) % vf_map_size;
	uint32_t idx = (cur ^ vf_prev) % vf_map_size;
	vf_prev = cur >> 1;
	vf_counters[idx]++;
}

// trace-pc-guard mode.
void __sanitizer_cov_trace_pc_guard_init(uint32_t *start, uint32_t *stop) {
	if (start == stop) {
		return;
	}
	for (uint32_t *guard = start; guard < stop; guard++) {
		*guard = vf_next_guard++;
	}
}

void __sanitizer_cov_trace_pc_guard(uint32_t *guard) {
	if (!vf_counters || !guard || !*guard) {
		return;
	}
	uint32_t cur = *guard % vf_map_size;
	uint32_t idx = (cur ^ vf_prev) % vf_map_size;
	vf_prev = cur >> 1;
	vf_counters[idx]++;
}
