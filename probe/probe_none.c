// Three made-up checks, so that the program around them can be tested off macOS.
#include "probe.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

static void put(uint8_t *text, size_t cap, const char *value) { snprintf((char *)text, cap, "%s", value); }

// Stands for macOS's own setting, which outlives the process. The checks here never change it.
void probe_shortcuts(uint8_t *text, size_t cap) { put(text, cap, "10"); }
void probe_set_shortcuts(const uint8_t *text, size_t length) {
    if (length == 2 && memcmp(text, "10", 2) == 0) fputs("shortcuts put back\n", stderr);
}

static const char *names[] = {"Finds the helper", "Crashes", "Needs a permission"};

void probe_program(uint8_t *text, size_t cap) {
    ssize_t n = readlink("/proc/self/exe", (char *)text, cap - 1);
    text[n < 0 ? 0 : n] = 0;
}

void probe_system(uint8_t *text, size_t cap) { put(text, cap, "not a Mac"); }
int32_t probe_count(void) { return 3; }
void probe_name(int32_t check, uint8_t *text, size_t cap) { put(text, cap, names[check]); }

int32_t probe_check(int32_t check, int32_t helper, uint8_t *detail, size_t cap) {
    if (check == 1) abort();
    put(detail, cap, check == 0 ? "a|b" : "");
    return check == 2 ? NEEDS_PERMISSION : helper > 0 ? WORKS : FAILS;
}

void probe_helper(void) {
    puts("ready");
    fflush(stdout);
    sleep(300);
}
