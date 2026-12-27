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

// Only the trial calls this, to see that the Mac layer copes with what a hosted Mac doesn't do by itself. One of
// these holds until the next call:
//
//     TRIAL_NOTHING           all as always
//     TRIAL_RAISE_PUBLICLY    raises go without the private calls
//     TRIAL_RAISE_LATE        the first push of a raise is lost
//     TRIAL_RAISE_NEVER       every push of a raise is lost
//     TRIAL_FIND_NOTHING      no search finds a window on another Space
//     TRIAL_NO_PERMISSION     macOS says that the permission is gone
//     TRIAL_PERMISSION        macOS says that it is there
//     TRIAL_NO_GUARD          no guard can start
//     TRIAL_CUT_OFF           cuts the running watches off once, as macOS does with slow ones
enum {
    TRIAL_NOTHING, TRIAL_RAISE_PUBLICLY, TRIAL_RAISE_LATE, TRIAL_RAISE_NEVER, TRIAL_FIND_NOTHING, TRIAL_NO_PERMISSION, TRIAL_PERMISSION,
    TRIAL_NO_GUARD, TRIAL_CUT_OFF
};
// Returns how often raises pushed since the last call: privately in the upper 16 bits, publicly in the lower.
uint32_t shim_trial(uint32_t what);

#endif
