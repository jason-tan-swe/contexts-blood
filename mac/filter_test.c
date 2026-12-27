// Tests for filter.c. tools/check.sh builds and runs them.
#include "filter.h"
#include "shim_types.h"
#include <stdio.h>
#include <stdlib.h>

#define CHECK(condition) \
    if (!(condition)) { fprintf(stderr, "filter_test.c:%d: %s\n", __LINE__, #condition); failures++; }

static int failures;
enum { S = 1, K = 40, UP_ARROW = 126 };

static KeyVerdict key(KeyFilter *filter, uint32_t code, uint32_t held, bool down, bool repeat, uint64_t now) {
    return filter_key(filter, &(KeyEvent){.code = code, .held = held, .character = code != UP_ARROW, .down = down, .repeat = repeat, .now = now});
}
static KeyVerdict press(KeyFilter *filter, uint32_t code, uint32_t held, uint64_t now) { return key(filter, code, held, true, false, now); }
static KeyVerdict repeat(KeyFilter *filter, uint32_t code, uint32_t held, uint64_t now) { return key(filter, code, held, true, true, now); }
static KeyVerdict lift(KeyFilter *filter, uint32_t code, uint64_t now) { return key(filter, code, 0, false, false, now); }

static void claims_need_exactly_their_modifiers(void) {
    KeyFilter filter = {0};
    CHECK(filter_claim(&filter, RIGHT_COMMAND, S, true));
    CHECK(press(&filter, S, RIGHT_COMMAND, 1) == KEY_CLAIMED);
    CHECK(press(&filter, S, LEFT_COMMAND, 1) == KEY_PASSES);
    CHECK(press(&filter, S, RIGHT_COMMAND | LEFT_SHIFT, 1) == KEY_PASSES);
    CHECK(press(&filter, S, 0, 1) == KEY_PASSES);
    CHECK(press(&filter, K, RIGHT_COMMAND, 1) == KEY_PASSES);
    // A press that was kept, whose lift nobody saw, says nothing about the next one.
    CHECK(press(&filter, S, RIGHT_COMMAND, 1) == KEY_CLAIMED);
    CHECK(press(&filter, S, 0, 2) == KEY_PASSES && lift(&filter, S, 3) == KEY_PASSES);
    // Of several claims, only the one that is let go ends.
    filter_claim(&filter, RIGHT_COMMAND, K, true);
    filter_claim(&filter, LEFT_OPTION, S, true);
    CHECK(filter_claim(&filter, RIGHT_COMMAND, S, false));
    CHECK(press(&filter, K, RIGHT_COMMAND, 1) == KEY_CLAIMED && press(&filter, S, LEFT_OPTION, 1) == KEY_CLAIMED);
    CHECK(press(&filter, S, RIGHT_COMMAND, 1) == KEY_PASSES);
}

static void a_claim_on_characters_leaves_other_keys(void) {
    KeyFilter filter = {0};
    filter_claim(&filter, FN_KEY, ANY_CHARACTER, true);
    CHECK(press(&filter, S, FN_KEY, 1) == KEY_CLAIMED);
    CHECK(press(&filter, K, FN_KEY, 1) == KEY_CLAIMED);
    CHECK(press(&filter, UP_ARROW, FN_KEY, 1) == KEY_PASSES);
    CHECK(press(&filter, S, 0, 1) == KEY_PASSES);
}

static void the_app_sees_all_of_a_press_or_none_of_it(void) {
    KeyFilter filter = {0};
    filter_claim(&filter, FN_KEY, S, true);
    CHECK(press(&filter, S, FN_KEY, 1) == KEY_CLAIMED);
    CHECK(repeat(&filter, S, FN_KEY, 2) == KEY_CLAIMED);
    // Fn lifts first, and the key repeats without it.
    CHECK(repeat(&filter, S, 0, 3) == KEY_DROPPED);
    CHECK(lift(&filter, S, 4) == KEY_DROPPED);
    CHECK(lift(&filter, S, 5) == KEY_PASSES);
    // A press from before the claim is the app's, and so is its release.
    CHECK(press(&filter, S, 0, 6) == KEY_PASSES);
    CHECK(repeat(&filter, S, FN_KEY, 7) == KEY_CLAIMED);
    CHECK(lift(&filter, S, 8) == KEY_PASSES);
}

static void repeats_kept_from_an_app_stay_kept(void) {
    KeyFilter filter = {0};
    // The key went to one app, which jumped to another while it was still down.
    CHECK(press(&filter, S, 0, 5) == KEY_PASSES);
    filter_hold_keys(&filter, 100);
    CHECK(repeat(&filter, S, 0, 90) == KEY_DROPPED);
    CHECK(filter_needs_keys(&filter, 110));
    CHECK(repeat(&filter, S, 0, 110) == KEY_DROPPED);
    CHECK(repeat(&filter, S, 0, 200) == KEY_DROPPED);
    CHECK(lift(&filter, S, 210) == KEY_PASSES);
    CHECK(!filter_needs_keys(&filter, 210));
    CHECK(press(&filter, S, 0, 220) == KEY_PASSES);
    CHECK(repeat(&filter, S, 0, 230) == KEY_PASSES);
    // The same after a claim that ends while the key is down.
    filter_claim(&filter, FN_KEY, S, true);
    CHECK(repeat(&filter, S, FN_KEY, 240) == KEY_CLAIMED);
    filter_claim(&filter, FN_KEY, S, false);
    CHECK(repeat(&filter, S, 0, 250) == KEY_DROPPED);
    CHECK(lift(&filter, S, 260) == KEY_PASSES);
}

static void held_keys_drop_until_the_time_is_up(void) {
    KeyFilter filter = {0};
    CHECK(press(&filter, S, 0, 5) == KEY_PASSES);
    filter_hold_keys(&filter, 100);
    CHECK(lift(&filter, S, 10) == KEY_PASSES);
    CHECK(press(&filter, K, LEFT_SHIFT, 99) == KEY_DROPPED);
    CHECK(repeat(&filter, K, 0, 150) == KEY_DROPPED);
    CHECK(filter_needs_keys(&filter, 150));
    CHECK(lift(&filter, K, 160) == KEY_DROPPED);
    CHECK(!filter_needs_keys(&filter, 160));
    CHECK(press(&filter, K, 0, 100) == KEY_PASSES);
}

static void shortcuts_work_while_keys_are_held(void) {
    KeyFilter filter = {0};
    filter_claim(&filter, FN_KEY, S, true);
    filter_hold_keys(&filter, 100);
    CHECK(press(&filter, S, LEFT_COMMAND, 1) == KEY_PASSES);
    CHECK(press(&filter, S, RIGHT_COMMAND, 1) == KEY_PASSES);
    CHECK(press(&filter, S, LEFT_CONTROL, 1) == KEY_PASSES);
    CHECK(press(&filter, S, RIGHT_CONTROL | LEFT_SHIFT, 1) == KEY_PASSES);
    CHECK(press(&filter, S, FN_KEY, 1) == KEY_CLAIMED);
    CHECK(press(&filter, S, LEFT_OPTION, 1) == KEY_DROPPED);
}

static void it_needs_keys_only_for_a_reason(void) {
    KeyFilter filter = {0};
    CHECK(!filter_needs_keys(&filter, 0));
    filter_claim(&filter, FN_KEY, S, true);
    // The same claim twice is one claim.
    filter_claim(&filter, FN_KEY, S, true);
    CHECK(filter_needs_keys(&filter, 0));
    press(&filter, S, FN_KEY, 1);
    filter_claim(&filter, FN_KEY, S, false);
    CHECK(filter_needs_keys(&filter, 0));
    filter_forget_keys(&filter);
    CHECK(!filter_needs_keys(&filter, 0));
    for (uint32_t i = 0; i < MAX_CLAIMS; i++) CHECK(filter_claim(&filter, FN_KEY, i, true));
    CHECK(!filter_claim(&filter, FN_KEY, MAX_CLAIMS, true));
    CHECK(filter_claim(&filter, FN_KEY, 3, true));
    CHECK(press(&filter, 70000, FN_KEY, 1) == KEY_PASSES);
    CHECK(filter_claim(&filter, FN_KEY, 4, false) && filter_claim(&filter, FN_KEY, KEY_CODES, true));
    CHECK(press(&filter, KEY_CODES, FN_KEY, 1) == KEY_PASSES);
}

static bool scrolls(ScrollFilter *filter) { return filter_scroll(filter, (ScrollEvent){0}) == SCROLL_PASSES; }
static bool begins(ScrollFilter *filter) { return filter_scroll(filter, (ScrollEvent){.began = true}) == SCROLL_PASSES; }
static bool rests(ScrollFilter *filter) { return filter_scroll(filter, (ScrollEvent){.may_begin = true}) == SCROLL_PASSES; }
static bool ends(ScrollFilter *filter) { return filter_scroll(filter, (ScrollEvent){.ended = true}) == SCROLL_PASSES; }

static void scrolling_stays_away_until_the_gesture_is_over(void) {
    ScrollFilter filter = {0};
    CHECK(begins(&filter) && scrolls(&filter) && ends(&filter));
    // With no finger down, nothing would ever let go.
    filter_hold_scroll(&filter, true, 0);
    CHECK(filter.hold == SCROLL_FREE && begins(&filter));
    // The app saw this scrolling begin, so it gets its end, and nothing else.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!scrolls(&filter));
    // The fingers lift, and the scrolling goes on by its momentum.
    filter_lifted(&filter);
    CHECK(ends(&filter));
    CHECK(!scrolls(&filter) && !scrolls(&filter));
    filter_hold_scroll(&filter, false, 0);
    CHECK(!scrolls(&filter));
    CHECK(begins(&filter) && scrolls(&filter));
    // Fingers that rested before the hold were told to the app, so it gets the end then too, and only once.
    CHECK(ends(&filter) && rests(&filter));
    filter_hold_scroll(&filter, true, 2);
    CHECK(!begins(&filter) && !scrolls(&filter) && ends(&filter) && !ends(&filter));
    // The next hold comes while the last one is still ending. There is nothing more to end for the app.
    filter_lifted(&filter);
    filter_hold_scroll(&filter, true, 2);
    CHECK(!ends(&filter));
    filter_lifted(&filter);
    CHECK(begins(&filter) && ends(&filter));
    // Nor does letting go of that next hold set free what is left of the last one.
    filter_hold_scroll(&filter, true, 2);
    filter_lifted(&filter);
    filter_hold_scroll(&filter, true, 2);
    filter_hold_scroll(&filter, false, 2);
    CHECK(!scrolls(&filter) && begins(&filter) && ends(&filter));
    // Nothing of a scroll that starts while it is held gets through.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!rests(&filter) && !begins(&filter) && !scrolls(&filter) && !ends(&filter) && !scrolls(&filter));
    filter_lifted(&filter);
    CHECK(rests(&filter) && begins(&filter) && ends(&filter));
}

static void scrolling_goes_on_when_it_was_no_gesture(void) {
    ScrollFilter filter = {0};
    // The app didn't see it begin, so what comes next has to say so.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!rests(&filter) && !begins(&filter) && !scrolls(&filter));
    filter_hold_scroll(&filter, false, 2);
    CHECK(filter_scroll(&filter, (ScrollEvent){0}) == SCROLL_PASSES_AS_BEGIN);
    CHECK(filter.hold == SCROLL_FREE && scrolls(&filter) && ends(&filter));
    // It ended before anything passed.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!rests(&filter) && !begins(&filter));
    filter_hold_scroll(&filter, false, 2);
    CHECK(!ends(&filter) && !scrolls(&filter) && begins(&filter));
    // The fingers lift, or begin again.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!begins(&filter));
    filter_hold_scroll(&filter, false, 2);
    filter_lifted(&filter);
    CHECK(!scrolls(&filter) && begins(&filter));
    // It ended while it was held, and one finger is still down. Its momentum is part of it.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!rests(&filter) && !ends(&filter));
    filter_hold_scroll(&filter, false, 1);
    CHECK(!scrolls(&filter));
    CHECK(begins(&filter));
    filter_hold_scroll(&filter, true, 2);
    CHECK(!begins(&filter));
    filter_hold_scroll(&filter, false, 2);
    CHECK(begins(&filter) && filter.hold == SCROLL_FREE);
    // It is held again before anything passed, and the app still hasn't seen it begin.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!rests(&filter));
    filter_hold_scroll(&filter, false, 2);
    filter_hold_scroll(&filter, true, 2);
    CHECK(!scrolls(&filter));
    filter_hold_scroll(&filter, false, 2);
    CHECK(filter_scroll(&filter, (ScrollEvent){0}) == SCROLL_PASSES_AS_BEGIN);
    // A scroll that the app saw begin just goes on.
    filter_hold_scroll(&filter, true, 2);
    CHECK(!scrolls(&filter));
    filter_hold_scroll(&filter, false, 2);
    CHECK(filter.hold == SCROLL_FREE && scrolls(&filter));
    filter = (ScrollFilter){0};
    filter_lifted(&filter);
    CHECK(filter.hold == SCROLL_FREE);
    filter_hold_scroll(&filter, false, 1);
    CHECK(filter.hold == SCROLL_FREE);
}

static struct { TouchCode phase; uint32_t number; float x, y; } told[64];
static uint32_t told_count;
static void tell(TouchCode phase, const Finger *finger, void *context) {
    (void)context;
    told[told_count].phase = phase;
    told[told_count].number = finger->number;
    told[told_count].y = finger->y;
    told[told_count++].x = finger->x;
}
static bool was_told(uint32_t at, TouchCode phase, uint32_t number, float x) {
    return at < told_count && told[at].phase == phase && told[at].number == number && told[at].x == x;
}
static uint32_t touch(Fingers *fingers, const Touch *touches, uint32_t count) {
    told_count = 0;
    filter_touches(fingers, touches, count, tell, NULL);
    return told_count;
}

static void each_finger_keeps_its_number(void) {
    Fingers fingers = {0};
    enum { A = 11, B = 12, C = 13, PAD = 1, OTHER_PAD = 2 };
    CHECK(touch(&fingers, (Touch[]){{.key = A, .device = PAD, .x = 0.25f}, {.key = B, .device = PAD, .x = 0.5f}}, 2) == 2);
    CHECK(was_told(0, TouchCode_Began, 1, 0.25f) && was_told(1, TouchCode_Began, 2, 0.5f));
    // Only what moved is told, sideways or up.
    CHECK(touch(&fingers, (Touch[]){{.key = B, .device = PAD, .x = 0.75f}, {.key = A, .device = PAD, .x = 0.25f}}, 2) == 1);
    CHECK(was_told(0, TouchCode_Moved, 2, 0.75f));
    CHECK(touch(&fingers, (Touch[]){{.key = B, .device = PAD, .x = 0.75f}, {.key = A, .device = PAD, .x = 0.25f, .y = 0.5f}}, 2) == 1);
    CHECK(was_told(0, TouchCode_Moved, 1, 0.25f) && told[0].y == 0.5f);
    CHECK(touch(&fingers, (Touch[]){{.key = B, .device = PAD, .x = 0.75f}, {.key = A, .device = PAD, .x = 0.25f, .y = 0.5f}}, 2) == 0);
    CHECK(touch(&fingers, (Touch[]){{.key = A, .device = PAD, .x = 0.3f, .ended = true}, {.key = B, .device = PAD, .x = 0.75f}}, 2) == 1);
    CHECK(was_told(0, TouchCode_Ended, 1, 0.3f) && fingers.count == 1);
    // A report about another trackpad says nothing about this one.
    CHECK(touch(&fingers, (Touch[]){{.key = C, .device = OTHER_PAD, .x = 0.1f}}, 1) == 1);
    CHECK(was_told(0, TouchCode_Began, 3, 0.1f) && fingers.count == 2);
    // B lifted without a word.
    CHECK(touch(&fingers, (Touch[]){{.key = A, .device = PAD, .x = 0.9f}}, 1) == 2);
    CHECK(was_told(0, TouchCode_Began, 4, 0.9f) && was_told(1, TouchCode_Cancelled, 2, 0.75f));
    CHECK(touch(&fingers, (Touch[]){{.key = A, .device = PAD, .x = 0.9f, .cancelled = true}}, 1) == 1);
    CHECK(was_told(0, TouchCode_Cancelled, 4, 0.9f) && fingers.count == 1);
    // One that ends without having begun was never there.
    CHECK(touch(&fingers, (Touch[]){{.key = A, .device = PAD, .ended = true}}, 1) == 0);
    fingers = (Fingers){0};
    Touch many[MAX_FINGERS + 1];
    for (uint32_t i = 0; i <= MAX_FINGERS; i++) many[i] = (Touch){.key = i + 1, .device = PAD};
    CHECK(touch(&fingers, many, MAX_FINGERS + 1) == MAX_FINGERS && fingers.count == MAX_FINGERS);
}

static void a_watch_that_keeps_being_cut_off_stays_off(void) {
    const uint64_t second = 1000000000;
    CutOffs cut_offs = {0};
    CHECK(!filter_resting(&cut_offs, 0));
    for (uint64_t i = 0; i < 20; i++) CHECK(filter_may_restart(&cut_offs, (100 + i * 3) * second));
    for (uint64_t i = 0; i < 5; i++) CHECK(filter_may_restart(&cut_offs, (1000 + i) * second));
    CHECK(!filter_resting(&cut_offs, 1005 * second));
    CHECK(!filter_may_restart(&cut_offs, 1005 * second));
    CHECK(filter_resting(&cut_offs, 1006 * second));
    CHECK(!filter_resting(&cut_offs, 1011 * second));
    CHECK(filter_may_restart(&cut_offs, 1011 * second));
}

int main(void) {
    claims_need_exactly_their_modifiers();
    a_claim_on_characters_leaves_other_keys();
    the_app_sees_all_of_a_press_or_none_of_it();
    repeats_kept_from_an_app_stay_kept();
    held_keys_drop_until_the_time_is_up();
    shortcuts_work_while_keys_are_held();
    it_needs_keys_only_for_a_reason();
    scrolling_stays_away_until_the_gesture_is_over();
    scrolling_goes_on_when_it_was_no_gesture();
    each_finger_keeps_its_number();
    a_watch_that_keeps_being_cut_off_stays_off();
    return failures ? EXIT_FAILURE : EXIT_SUCCESS;
}
