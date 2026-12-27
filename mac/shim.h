// The C side of the Mac layer. queue.c carries events to Blood. One platform file does the rest:
// shim_mac.m on macOS, shim_none.c elsewhere.
#ifndef SHIM_H
#define SHIM_H
#include "shim_types.h"

// Blood calls these from one thread.

// Returns a descriptor that is readable while an event waits, or a negative errno.
int32_t shim_start(void);
// Copies the oldest event and its text, and returns 1. Returns 0 when there is none.
int32_t shim_next(RawEvent *event, uint8_t *text, size_t text_cap);
// Returns the ticket that the matching Done event will carry.
uint64_t shim_send(const RawCommand *command, const uint8_t *text, size_t text_len);
void shim_stop(void);

// The platform file calls these from any thread. Neither blocks on Blood.

// Queues one event. Text may be NULL. Past the limit, events are dropped and Blood gets one Lost for each gap.
void shim_post(RawEvent event, const char *text0, const char *text1, const char *text2);
// Ends a command. Call it exactly once for each ticket. It is never dropped.
void shim_done(uint64_t ticket, OutcomeCode outcome);

// The platform file implements these. queue.c calls them on Blood's thread, so they must not wait.

void shim_platform_start(void);
// text is NUL-terminated and valid only during the call.
void shim_platform_send(uint64_t ticket, RawCommand command, const char *text);
// No shim_post or shim_done may follow its return.
void shim_platform_stop(void);

#endif
