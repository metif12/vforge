// vforge SanCov runtime shim.
//
// This file is linked into the *target*, not into the engine, so it stays a
// small C shim. The engine is pure V.
//
// Portable build (works on Windows/MinGW, Linux and macOS):
//   clang -O1 -g -fsanitize-coverage=trace-pc,trace-cmp target.c vfrt.c -o target
//
// Guard build (ELF/Mach-O, where the linker synthesizes the guard section):
//   clang -O1 -g -fsanitize-coverage=trace-pc-guard,trace-cmp target.c vfrt.c -o target
//
// The engine sets:
//   VF_MAP_PATH  path of the coverage file written on normal exit
//   VF_MAP_SIZE  bitmap size in bytes (default 65536)
//   VF_CMP_PATH  path of the comparison log written on normal exit
//
// Both files are written by a destructor, so a target that crashes or aborts
// produces neither. Crashes are handled by the engine separately.

#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#if defined(_WIN32)
#include <windows.h>
#else
#include <dlfcn.h>
#endif

#define VF_CMP_MAX 4096

struct vf_cmp_entry {
	uint64_t a;
	uint64_t b;
	uint8_t width;
};

static uint8_t *vf_counters = 0;
static uint32_t vf_map_size = 65536;
static uint32_t vf_prev = 0;
static uint32_t vf_next_guard = 1;
static uintptr_t vf_base = 0;
static const char *vf_map_path = 0;

static struct vf_cmp_entry vf_cmps[VF_CMP_MAX];
static uint32_t vf_cmp_count = 0;
static const char *vf_cmp_path = 0;

__attribute__((constructor)) static void vf_init(void) {
	vf_map_path = getenv("VF_MAP_PATH");
	vf_cmp_path = getenv("VF_CMP_PATH");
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

static void vf_write_native(FILE *f, uint64_t v, uint8_t width) {
	switch (width) {
	case 1: {
		uint8_t x = (uint8_t)v;
		fwrite(&x, 1, 1, f);
		break;
	}
	case 2: {
		uint16_t x = (uint16_t)v;
		fwrite(&x, 1, 2, f);
		break;
	}
	case 4: {
		uint32_t x = (uint32_t)v;
		fwrite(&x, 1, 4, f);
		break;
	}
	default: {
		fwrite(&v, 1, 8, f);
		break;
	}
	}
}

__attribute__((destructor)) static void vf_dump(void) {
	if (vf_counters && vf_map_path) {
		FILE *f = fopen(vf_map_path, "wb");
		if (f) {
			fwrite(vf_counters, 1, vf_map_size, f);
			fclose(f);
		}
	}
	free(vf_counters);
	vf_counters = 0;
	if (vf_cmp_path && vf_cmp_count > 0) {
		FILE *f = fopen(vf_cmp_path, "wb");
		if (f) {
			for (uint32_t i = 0; i < vf_cmp_count; i++) {
				struct vf_cmp_entry *e = &vf_cmps[i];
				fputc(e->width, f);
				vf_write_native(f, e->a, e->width);
				vf_write_native(f, e->b, e->width);
			}
			fclose(f);
		}
	}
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

// trace-cmp mode: record comparison operands so the engine can grow its
// dictionary and do input-to-state replacement.
static void vf_record_cmp(uint64_t a, uint64_t b, uint8_t width) {
	if (a == b || !vf_cmp_path || vf_cmp_count >= VF_CMP_MAX) {
		return;
	}
	if (width != 1 && width != 2 && width != 4 && width != 8) {
		return;
	}
	vf_cmps[vf_cmp_count].a = a;
	vf_cmps[vf_cmp_count].b = b;
	vf_cmps[vf_cmp_count].width = width;
	vf_cmp_count++;
}

void __sanitizer_cov_trace_cmp1(uint8_t a, uint8_t b) {
	vf_record_cmp(a, b, 1);
}

void __sanitizer_cov_trace_cmp2(uint16_t a, uint16_t b) {
	vf_record_cmp(a, b, 2);
}

void __sanitizer_cov_trace_cmp4(uint32_t a, uint32_t b) {
	vf_record_cmp(a, b, 4);
}

void __sanitizer_cov_trace_cmp8(uint64_t a, uint64_t b) {
	vf_record_cmp(a, b, 8);
}

void __sanitizer_cov_trace_const_cmp1(uint8_t a, uint8_t b) {
	vf_record_cmp(a, b, 1);
}

void __sanitizer_cov_trace_const_cmp2(uint16_t a, uint16_t b) {
	vf_record_cmp(a, b, 2);
}

void __sanitizer_cov_trace_const_cmp4(uint32_t a, uint32_t b) {
	vf_record_cmp(a, b, 4);
}

void __sanitizer_cov_trace_const_cmp8(uint64_t a, uint64_t b) {
	vf_record_cmp(a, b, 8);
}

void __sanitizer_cov_trace_switch(uint64_t val, uint64_t *cases) {
	uint64_t n = cases[0];
	uint64_t bits = cases[1];
	uint8_t width = (uint8_t)(bits / 8);
	if (width == 0 || width > 8) {
		return;
	}
	for (uint64_t i = 0; i < n && i < 16; i++) {
		vf_record_cmp(val, cases[i + 2], width);
	}
}
