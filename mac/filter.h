// Which key presses and which scrolling the app keeps from other apps, and which finger is which. It is plain C
// that knows nothing of macOS, so that Linux can test it. One thread uses it: the one that watches the input.
#ifndef FILTER_H
#define FILTER_H
#include <stdbool.h>
#include <stdint.h>
#include "shim_types.h"

enum { MAX_CLAIMS = 256, KEY_CODES = 128 };

// KEPT_REPEATS: the app got the press, so it also gets the release.
enum { KEPT_NOTHING = 0, KEPT_ALL = 1, KEPT_REPEATS = 2 };

typedef uint32_t KeyVerdict;
enum { KEY_PASSES = 0, KEY_DROPPED = 1, KEY_CLAIMED = 2 };

typedef struct {
    struct { uint32_t held, code; } claims[MAX_CLAIMS];
    uint32_t claim_count;
    // Until when presses are dropped. 0 when they aren't.
    uint64_t hold_until;
    // What the app in front doesn't get of a key that is down.
    uint8_t kept[KEY_CODES];
} KeyFilter;

typedef struct {
    uint32_t code;
    // `Modifiers` bits.
    uint32_t held;
    bool character;
    bool down;
    bool repeat;
    uint64_t now;
} KeyEvent;

// Adds or removes a claim. `code` is a key code or ANY_CHARACTER. Returns false when there is no room.
bool filter_claim(KeyFilter *filter, uint32_t held, uint32_t code, bool on);
// Drops presses until `until`.
void filter_hold_keys(KeyFilter *filter, uint64_t until);
KeyVerdict filter_key(KeyFilter *filter, const KeyEvent *event);
// Whether the filter still has to see every key.
bool filter_needs_keys(const KeyFilter *filter, uint64_t now);
// Forgets which keys were kept, for when presses or releases may have been missed.
void filter_forget_keys(KeyFilter *filter);

// SCROLL_ENDING: the fingers have lifted, and what is left of the scrolling that was held is still dropped.
// SCROLL_RESUMING: the hold is over while fingers still scroll, and no app saw that scrolling begin.
enum { SCROLL_FREE = 0, SCROLL_HELD = 1, SCROLL_ENDING = 2, SCROLL_RESUMING = 3 };

typedef uint32_t ScrollVerdict;
enum { SCROLL_PASSES = 0, SCROLL_DROPPED = 1, SCROLL_PASSES_AS_BEGIN = 2 };

typedef struct {
    uint32_t hold;
    // Since the hold started: the last scrolling's beginning was dropped, and it has ended.
    bool dropped_begin, over;
    // The scrolling that is dropped now began before the hold, so an app is still waiting for its end.
    bool app_waits;
} ScrollFilter;

// may_begin: fingers rest on the trackpad. A scroll may begin with it or without it.
typedef struct { bool may_begin, began, ended; } ScrollEvent;

// `fingers`: how many are on the trackpad. With none there is nothing to hold.
void filter_hold_scroll(ScrollFilter *filter, bool on, uint32_t fingers);
// The last finger lifted.
void filter_lifted(ScrollFilter *filter);
// Scrolling on the trackpad.
ScrollVerdict filter_scroll(ScrollFilter *filter, ScrollEvent event);

enum { MAX_FINGERS = 32 };

typedef struct {
    // What macOS and the core know it by, and which trackpad it is on.
    uint32_t key, number, device;
    float x, y;
} Finger;

typedef struct {
    Finger fingers[MAX_FINGERS];
    uint32_t count, last_number;
} Fingers;

typedef struct {
    uint32_t key, device;
    float x, y;
    bool ended, cancelled;
} Touch;

// Takes in one report of the trackpad, which has every finger on it, and tells what changed.
void filter_touches(Fingers *fingers, const Touch *touches, uint32_t count, void (*tell)(TouchCode phase, const Finger *finger, void *context), void *context);

enum { REST_SECONDS = 10 };

// How often macOS cut a watch off since a time, for REST_SECONDS after it.
typedef struct { uint64_t since; uint32_t count; } CutOffs;

// Counts one, and says whether to start the watch again. One that is cut off over and over is slow or forbidden,
// and then it would hold up the keyboard each time.
bool filter_may_restart(CutOffs *cut_offs, uint64_t now);
// Whether the watch has to stay off for now, whoever asks for it.
bool filter_resting(const CutOffs *cut_offs, uint64_t now);

#endif
