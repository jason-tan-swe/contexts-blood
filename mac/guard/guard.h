#ifndef GUARD_H
#define GUARD_H
#include <stdint.h>

// Both return the exit status.

// Puts back what a guard that was killed left behind, and says "ready". Then it switches shortcuts as standard
// input asks, one "NUMBER 0" or "NUMBER 1" to a line, and answers each with "NUMBER STATE FOUND": how it is now,
// and how it was before the first switch. When the input ends, it puts back what it found and returns.
int32_t guard_run(void);
// Puts back what a guard that was killed left behind.
int32_t guard_restore(void);

#endif
