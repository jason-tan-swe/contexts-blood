#ifndef PROBE_H
#define PROBE_H
#include <stddef.h>
#include <stdint.h>

// The numbers that main.blood reads back as `Verdict`.
enum { WORKS = 0, FAILS = 1, NEEDS_PERMISSION = 2, CANT_TELL = 3 };

// Text goes out NUL-terminated, cut to fit.

// The path of this program.
void probe_program(uint8_t *text, size_t cap);
// The macOS version and the kind of Mac.
void probe_system(uint8_t *text, size_t cap);
int32_t probe_count(void);
void probe_name(int32_t check, uint8_t *text, size_t cap);
// Runs one check against the windows of the helper with this pid.
int32_t probe_check(int32_t check, int32_t helper, uint8_t *detail, size_t cap);
// Whether each macOS shortcut that the checks touch is on, and the way to put that back.
void probe_shortcuts(uint8_t *text, size_t cap);
void probe_set_shortcuts(const uint8_t *text, size_t length);
// Opens two plain windows for the checks to work on, prints "ready", and stays until it is ended.
void probe_helper(void);

#endif
