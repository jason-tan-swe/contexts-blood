#include "filter.h"
#include <string.h>

bool filter_claim(KeyFilter *filter, uint32_t held, uint32_t code, bool on) {
    for (uint32_t i = 0; i < filter->claim_count; i++) {
        if (filter->claims[i].held != held || filter->claims[i].code != code) continue;
        if (!on) filter->claims[i] = filter->claims[--filter->claim_count];
        return true;
    }
    if (!on) return true;
    if (filter->claim_count == MAX_CLAIMS) return false;
    filter->claims[filter->claim_count].held = held;
    filter->claims[filter->claim_count++].code = code;
    return true;
}

void filter_hold_keys(KeyFilter *filter, uint64_t until) { filter->hold_until = until; }

static bool claimed(const KeyFilter *filter, const KeyEvent *event) {
    for (uint32_t i = 0; i < filter->claim_count; i++) {
        if (filter->claims[i].held != event->held) continue;
        if (filter->claims[i].code == event->code) return true;
        if (filter->claims[i].code == ANY_CHARACTER && event->character) return true;
    }
    return false;
}

KeyVerdict filter_key(KeyFilter *filter, const KeyEvent *event) {
    if (event->code >= KEY_CODES) return KEY_PASSES;
    uint8_t *kept = &filter->kept[event->code];
    if (!event->down) {
        bool drop = *kept == KEPT_ALL;
        *kept = KEPT_NOTHING;
        return drop ? KEY_DROPPED : KEY_PASSES;
    }
    KeyVerdict verdict = KEY_PASSES;
    // Leftover letters come without Command or Control, and a quick Command-Tab must still work.
    uint32_t shortcut = LEFT_COMMAND | RIGHT_COMMAND | LEFT_CONTROL | RIGHT_CONTROL;
    if (claimed(filter, event)) verdict = KEY_CLAIMED;
    else if (event->now < filter->hold_until && !(event->held & shortcut)) verdict = KEY_DROPPED;
    if (!event->repeat) {
        *kept = verdict == KEY_PASSES ? KEPT_NOTHING : KEPT_ALL;
        return verdict;
    }
    // Once a repeat was kept from the app in front, the later ones are too. By then it may be another app.
    if (verdict == KEY_PASSES) return *kept ? KEY_DROPPED : KEY_PASSES;
    if (!*kept) *kept = KEPT_REPEATS;
    return verdict;
}

bool filter_needs_keys(const KeyFilter *filter, uint64_t now) {
    if (filter->claim_count || now < filter->hold_until) return true;
    for (int code = 0; code < KEY_CODES; code++)
        if (filter->kept[code]) return true;
    return false;
}

void filter_forget_keys(KeyFilter *filter) { memset(filter->kept, 0, sizeof filter->kept); }

void filter_hold_scroll(ScrollFilter *filter, bool on, uint32_t fingers) {
    if (on && fingers) {
        // What is still dropped after an earlier hold isn't news to any app.
        if (filter->hold == SCROLL_FREE) filter->app_waits = true;
        filter->hold = SCROLL_HELD;
    } else if (!on && filter->hold == SCROLL_HELD) {
        // An app can't do anything with the second half of a gesture.
        filter->hold = SCROLL_ENDING;
    }
}

void filter_lifted(ScrollFilter *filter) {
    if (filter->hold == SCROLL_HELD) filter->hold = SCROLL_ENDING;
}

bool filter_scroll(ScrollFilter *filter, ScrollEvent event) {
    if ((event.may_begin || event.began) && filter->hold == SCROLL_ENDING) filter->hold = SCROLL_FREE;
    // The app won't see this gesture begin. After `began` alone it may have seen `may_begin` before the hold.
    if (event.may_begin) filter->app_waits = false;
    if (filter->hold == SCROLL_FREE) return false;
    if (event.ended && filter->app_waits) {
        filter->app_waits = false;
        return false;
    }
    return true;
}

void filter_touches(Fingers *fingers, const Touch *touches, uint32_t count, void (*tell)(TouchCode phase, const Finger *finger, void *context), void *context) {
    for (uint32_t i = 0; i < count; i++) {
        const Touch *touch = &touches[i];
        uint32_t at = 0;
        while (at < fingers->count && fingers->fingers[at].key != touch->key) at++;
        Finger *finger = &fingers->fingers[at];
        bool lifts = touch->ended || touch->cancelled;
        if (at == fingers->count) {
            // Also a finger that was already there when the watch started.
            if (lifts || fingers->count == MAX_FINGERS) continue;
            fingers->count++;
            *finger = (Finger){touch->key, ++fingers->last_number, touch->device, touch->x, touch->y};
            tell(TouchCode_Began, finger, context);
            continue;
        }
        bool moved = finger->x != touch->x || finger->y != touch->y;
        finger->x = touch->x;
        finger->y = touch->y;
        if (lifts) {
            Finger gone = *finger;
            *finger = fingers->fingers[--fingers->count];
            tell(touch->ended ? TouchCode_Ended : TouchCode_Cancelled, &gone, context);
        } else if (moved) {
            tell(TouchCode_Moved, finger, context);
        }
    }
    // A finger that is missing from its trackpad's report lifted unseen, and would otherwise keep a hold on the
    // scrolling forever.
    for (uint32_t at = fingers->count; at-- > 0;) {
        Finger finger = fingers->fingers[at];
        bool same_trackpad = false, there = false;
        for (uint32_t i = 0; i < count; i++) {
            same_trackpad = same_trackpad || touches[i].device == finger.device;
            there = there || touches[i].key == finger.key;
        }
        if (there || !same_trackpad) continue;
        fingers->fingers[at] = fingers->fingers[--fingers->count];
        tell(TouchCode_Cancelled, &finger, context);
    }
}

enum { MOST_CUT_OFFS = 5 };
static const uint64_t CUT_OFFS_NS = REST_SECONDS * 1000000000ull;

bool filter_may_restart(CutOffs *cut_offs, uint64_t now) {
    if (now - cut_offs->since > CUT_OFFS_NS) *cut_offs = (CutOffs){.since = now};
    return ++cut_offs->count <= MOST_CUT_OFFS;
}

bool filter_resting(const CutOffs *cut_offs, uint64_t now) { return cut_offs->count > MOST_CUT_OFFS && now - cut_offs->since <= CUT_OFFS_NS; }
