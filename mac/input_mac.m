// Watches the keyboard and the trackpad.
//
// macOS calls into this for every modifier key, and for every key while the app claims some. Whatever is slow
// here slows down typing, so it only looks things up, passes them on, and leaves the thinking to the core.
#import "shim_mac.h"
#import <Carbon/Carbon.h>
#include <IOKit/hidsystem/IOLLEvent.h>
#include <os/lock.h>
#include <time.h>
#include "filter.h"

static NSThread *thread;

// The thread's run loop, under this lock. NULL while there is none.
static os_unfair_lock loop_lock = OS_UNFAIR_LOCK_INIT;
static CFRunLoopRef loop;

// Everything up to the next heading is only used on that thread.
static CFMachPortRef modifiers_tap, keys_tap, touches_tap, scroll_tap;
static CFRunLoopTimerRef keys_timer, scroll_timer;
static KeyFilter filter;
static ScrollFilter scrolls;
static Fingers fingers;
// By watch, like the next one: it was cut off and starts again in a moment.
static CutOffs cut_offs[2];
static BOOL restarting[2];
// The core asked for the watch.
static BOOL wanted[2];
static BOOL fn_down;
// The numbers that stand for macOS's identities of touches and trackpads.
static NSMapTable<id, NSNumber *> *touch_keys;
static uint32_t last_touch_key;

// MARK: Shared with the hub, under this lock

static os_unfair_lock lock = OS_UNFAIR_LOCK_INIT;
static BOOL watching[2];
static uint32_t held;

// Shared with the main thread, under this lock: what each key types without a modifier.
static os_unfair_lock typed_lock = OS_UNFAIR_LOCK_INIT;
static struct { char text[16]; BOOL character; } typed[KEY_CODES];

// MARK: The thread

// Does nothing once the thread has ended.
static void on_input(void (^block)(void)) {
    os_unfair_lock_lock(&loop_lock);
    if (loop) {
        CFRunLoopPerformBlock(loop, kCFRunLoopDefaultMode, block);
        CFRunLoopWakeUp(loop);
    }
    os_unfair_lock_unlock(&loop_lock);
}

static uint64_t now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

static CFMachPortRef make_tap(CGEventTapPlacement place, CGEventTapOptions options, CGEventMask mask, CGEventTapCallBack callback) {
    CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, place, options, mask, callback, NULL);
    if (!tap) return NULL;
    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRelease(source);
    return tap;
}

static void drop_tap(CFMachPortRef *tap) {
    if (!*tap) return;
    CGEventTapEnable(*tap, false);
    // This also takes its source off the run loop.
    CFMachPortInvalidate(*tap);
    CFRelease(*tap);
    *tap = NULL;
}

// MARK: Modifiers

static const struct { CGEventFlags any, left, right; uint32_t left_bit, right_bit; } sides[] = {
    {kCGEventFlagMaskCommand, NX_DEVICELCMDKEYMASK, NX_DEVICERCMDKEYMASK, LEFT_COMMAND, RIGHT_COMMAND},
    {kCGEventFlagMaskAlternate, NX_DEVICELALTKEYMASK, NX_DEVICERALTKEYMASK, LEFT_OPTION, RIGHT_OPTION},
    {kCGEventFlagMaskControl, NX_DEVICELCTLKEYMASK, NX_DEVICERCTLKEYMASK, LEFT_CONTROL, RIGHT_CONTROL},
    {kCGEventFlagMaskShift, NX_DEVICELSHIFTKEYMASK, NX_DEVICERSHIFTKEYMASK, LEFT_SHIFT, RIGHT_SHIFT},
};

// `before`: what was held until now. It tells the side of a key that the flags give no side for.
static uint32_t held_in(CGEventFlags flags, uint32_t before, BOOL fn) {
    uint32_t bits = fn ? FN_KEY : 0;
    for (size_t i = 0; i < sizeof sides / sizeof *sides; i++) {
        if (!(flags & sides[i].any)) continue;
        uint32_t both = sides[i].left_bit | sides[i].right_bit;
        if (flags & sides[i].left) bits |= sides[i].left_bit;
        if (flags & sides[i].right) bits |= sides[i].right_bit;
        if (!(bits & both)) bits |= before & both ? before & both : sides[i].left_bit;
    }
    return bits;
}

// The keys that are down right now, whatever events were missed. macOS can say for any key whether it is down, but
// takes the right Command for the left one there. So this goes by the flags, except for Fn, which arrow keys set too.
// Under the lock.
static uint32_t held_now(void) {
    // Without a watch, what was held is old.
    uint32_t before = watching[WatchCode_Modifiers] ? held : 0;
    CGEventFlags flags = CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState);
    BOOL fn = CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, kVK_Function) || (before & FN_KEY && flags & kCGEventFlagMaskSecondaryFn);
    return held_in(flags, before, fn);
}

static void post_held_locked(uint32_t bits, uint64_t time_ns, BOOL always) {
    if (!always && held == bits) return;
    held = bits;
    shim_post((RawEvent){.kind = EventCode_ModifiersChanged, .code = bits, .time_ns = time_ns}, NULL, NULL, NULL);
}

static void post_held(uint32_t bits, uint64_t time_ns) {
    os_unfair_lock_lock(&lock);
    post_held_locked(bits, time_ns, NO);
    os_unfair_lock_unlock(&lock);
}

static void post_watch(WatchCode watch, BOOL on) {
    os_unfair_lock_lock(&lock);
    watching[watch] = on;
    shim_post((RawEvent){.kind = EventCode_WatchChanged, .code = watch, .flags = on ? FLAG_ON : 0}, NULL, NULL, NULL);
    os_unfair_lock_unlock(&lock);
}

static void tell_held_now(BOOL always) {
    os_unfair_lock_lock(&lock);
    uint32_t bits = held_now();
    post_held_locked(bits, now_ns(), always);
    os_unfair_lock_unlock(&lock);
    fn_down = (bits & FN_KEY) != 0;
}

static void read_held_again(void) {
    filter_forget_keys(&filter);
    tell_held_now(YES);
}

// MARK: Keys

// The watch that may drop keys sees every key press, so it only runs while there is something to drop.
static void update_keys_tap(void) {
    if (!keys_tap) return;
    uint64_t now = now_ns();
    bool needed = filter_needs_keys(&filter, now);
    if (needed != CGEventTapIsEnabled(keys_tap)) CGEventTapEnable(keys_tap, needed);
    if (now < filter.hold_until) CFRunLoopTimerSetNextFireDate(keys_timer, CFAbsoluteTimeGetCurrent() + (filter.hold_until - now) / 1e9 + 0.001);
}

static void hold_over(CFRunLoopTimerRef timer, void *context) {
    (void)timer;
    (void)context;
    update_keys_tap();
}

// Whether this is no event but word that the watch stopped.
static BOOL is_notice(CGEventType type) { return type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput; }

// Whether macOS stopped the watch, because an answer took too long or for a reason of its own. The notice also
// comes when this file stops it, and then it changes nothing.
static BOOL was_cut_off(CFMachPortRef tap, BOOL wanted) { return tap && wanted && !CGEventTapIsEnabled(tap); }

static void stop_modifiers(void);
static void stop_touches(void);

static void restart_modifiers(void) {
    if (!modifiers_tap) return;
    // Without the permission it would only freeze the keyboard again.
    if (!permission_now()) return stop_modifiers();
    post_watch(WatchCode_Modifiers, NO);
    CGEventTapEnable(modifiers_tap, true);
    update_keys_tap();
    post_watch(WatchCode_Modifiers, YES);
    read_held_again();
}

static void restart_touches(void);

static void cut_off(WatchCode watch) {
    // Both taps of a watch say it.
    if (restarting[watch]) return;
    restarting[watch] = YES;
    BOOL again = filter_may_restart(&cut_offs[watch], now_ns());
    // Not from inside the watch's own callback, because this may take the watch away.
    on_input(^{
        restarting[watch] = NO;
        if (watch == WatchCode_Modifiers) again ? restart_modifiers() : stop_modifiers();
        else again ? restart_touches() : stop_touches();
        // Once its rest is over it tries again by itself.
        if (!again) on_hub_after(REST_SECONDS, ^{
            on_input(^{
                if (wanted[watch]) input_watch(watch, YES, ^(OutcomeCode outcome) { (void)outcome; });
            });
        });
    });
}

// Arrow keys carry the Fn flag too, so only the Fn key itself says that it is down. But any event without the flag
// says that it is up, also when its release was never seen, as while a password field has the keyboard.
static void note_fn(CGEventRef event) {
    if (!(CGEventGetFlags(event) & kCGEventFlagMaskSecondaryFn)) fn_down = NO;
    else if (CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == kVK_Function) fn_down = YES;
}

static CGEventRef on_modifiers(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    (void)context;
    if (is_notice(type)) {
        if (was_cut_off(modifiers_tap, YES)) cut_off(WatchCode_Modifiers);
        return event;
    }
    note_fn(event);
    post_held(held_in(CGEventGetFlags(event), 0, fn_down), CGEventGetTimestamp(event));
    return event;
}

static CGEventRef on_key(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    (void)context;
    if (is_notice(type)) {
        if (was_cut_off(keys_tap, filter_needs_keys(&filter, now_ns()))) cut_off(WatchCode_Modifiers);
        return event;
    }
    BOOL fn_was_down = fn_down;
    note_fn(event);
    if (type == kCGEventFlagsChanged) return event;
    if (fn_was_down != fn_down) post_held(held_in(CGEventGetFlags(event), 0, fn_down), CGEventGetTimestamp(event));
    KeyEvent key = {
        .code = (uint32_t)CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode),
        .held = held_in(CGEventGetFlags(event), 0, fn_down),
        .down = type == kCGEventKeyDown,
        .repeat = CGEventGetIntegerValueField(event, kCGKeyboardEventAutorepeat) != 0,
        .now = now_ns(),
    };
    char text[sizeof typed->text] = "";
    if (key.code < KEY_CODES) {
        os_unfair_lock_lock(&typed_lock);
        key.character = typed[key.code].character;
        memcpy(text, typed[key.code].text, sizeof text);
        os_unfair_lock_unlock(&typed_lock);
    }
    KeyVerdict verdict = filter_key(&filter, &key);
    if (verdict == KEY_CLAIMED)
        shim_post((RawEvent){.kind = EventCode_KeyPressed, .id = key.code, .code = key.held, .flags = key.repeat ? FLAG_ON : 0, .time_ns = CGEventGetTimestamp(event)}, text, NULL, NULL);
    // The last key that was kept from the app may just have come up.
    if (!key.down) update_keys_tap();
    return verdict == KEY_PASSES ? event : NULL;
}

// MARK: Touches

static void update_scroll_tap(void) {
    bool needed = scrolls.hold != SCROLL_FREE;
    if (scroll_tap && needed != CGEventTapIsEnabled(scroll_tap)) CGEventTapEnable(scroll_tap, needed);
    // Normally the next scrolling ends it. This is for when there is none.
    if (scrolls.hold == SCROLL_ENDING) CFRunLoopTimerSetNextFireDate(scroll_timer, CFAbsoluteTimeGetCurrent() + 5);
}

static void scroll_over(CFRunLoopTimerRef timer, void *context) {
    (void)timer;
    (void)context;
    if (scrolls.hold == SCROLL_ENDING && !fingers.count) scrolls.hold = SCROLL_FREE;
    update_scroll_tap();
}

static void forget_fingers(void) {
    fingers.count = 0;
    [touch_keys removeAllObjects];
    scrolls = (ScrollFilter){0};
    update_scroll_tap();
}

static void restart_touches(void) {
    if (!touches_tap) return;
    if (!permission_now()) return stop_touches();
    post_watch(WatchCode_Touches, NO);
    forget_fingers();
    CGEventTapEnable(touches_tap, true);
    post_watch(WatchCode_Touches, YES);
}

static uint32_t key_for(id identity) {
    if (!identity) return 0;
    // A map table compares them as macOS means it, and doesn't copy them, which a trackpad may not allow.
    NSNumber *key = [touch_keys objectForKey:identity];
    if (!key) [touch_keys setObject:key = @(++last_touch_key) forKey:identity];
    return key.unsignedIntValue;
}

static void post_touch(TouchCode phase, const Finger *finger, void *event) {
    shim_post((RawEvent){.kind = EventCode_Touched, .id = finger->number, .code = phase, .x = finger->x, .y = finger->y, .time_ns = CGEventGetTimestamp(event)}, NULL, NULL, NULL);
}

static CGEventRef on_touches(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    (void)context;
    if (is_notice(type)) {
        if (was_cut_off(touches_tap, YES)) cut_off(WatchCode_Touches);
        return event;
    }
    @autoreleasepool {
        NSEvent *gesture = [NSEvent eventWithCGEvent:event];
        if (gesture.type != NSEventTypeGesture) return event;
        Touch touches[MAX_FINGERS];
        uint32_t count = 0;
        for (NSTouch *touch in gesture.allTouches) {
            if (touch.type != NSTouchTypeIndirect || count == MAX_FINGERS) continue;
            NSPoint at = touch.normalizedPosition;
            touches[count++] = (Touch){.key = key_for(touch.identity), .device = key_for(touch.device), .x = at.x, .y = at.y,
                                       .ended = touch.phase == NSTouchPhaseEnded, .cancelled = touch.phase == NSTouchPhaseCancelled};
        }
        filter_touches(&fingers, touches, count, post_touch, event);
        if (!fingers.count) {
            [touch_keys removeAllObjects];
            filter_lifted(&scrolls);
            update_scroll_tap();
        }
    }
    return event;
}

static CGEventRef on_scroll(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    (void)context;
    if (is_notice(type)) {
        if (was_cut_off(scroll_tap, scrolls.hold != SCROLL_FREE)) cut_off(WatchCode_Touches);
        return event;
    }
    int64_t phase = CGEventGetIntegerValueField(event, kCGScrollWheelEventScrollPhase);
    int64_t momentum = CGEventGetIntegerValueField(event, kCGScrollWheelEventMomentumPhase);
    // A mouse wheel has no phases, and is never part of a gesture.
    if (!phase && !momentum) return event;
    ScrollVerdict verdict = filter_scroll(&scrolls, (ScrollEvent){.may_begin = (phase & kCGScrollPhaseMayBegin) != 0, .began = (phase & kCGScrollPhaseBegan) != 0,
                                                                  .ended = (phase & (kCGScrollPhaseEnded | kCGScrollPhaseCancelled)) != 0});
    if (scrolls.hold == SCROLL_FREE) update_scroll_tap();
    if (verdict == SCROLL_PASSES_AS_BEGIN) CGEventSetIntegerValueField(event, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    return verdict == SCROLL_DROPPED ? NULL : event;
}

// MARK: Turning watches on and off

static void stop_modifiers(void) {
    if (!modifiers_tap) return;
    drop_tap(&modifiers_tap);
    drop_tap(&keys_tap);
    filter_forget_keys(&filter);
    filter_hold_keys(&filter, 0);
    fn_down = NO;
    os_unfair_lock_lock(&lock);
    held = 0;
    os_unfair_lock_unlock(&lock);
    post_watch(WatchCode_Modifiers, NO);
}

static void stop_touches(void) {
    if (!touches_tap) return;
    drop_tap(&touches_tap);
    forget_fingers();
    drop_tap(&scroll_tap);
    post_watch(WatchCode_Touches, NO);
}

static BOOL start_modifiers(void) {
    if (modifiers_tap) return YES;
    modifiers_tap = make_tap(kCGHeadInsertEventTap, kCGEventTapOptionListenOnly, CGEventMaskBit(kCGEventFlagsChanged), on_modifiers);
    keys_tap = make_tap(kCGHeadInsertEventTap, kCGEventTapOptionDefault,
                        CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventFlagsChanged), on_key);
    if (!modifiers_tap || !keys_tap) {
        drop_tap(&modifiers_tap);
        drop_tap(&keys_tap);
        return NO;
    }
    update_keys_tap();
    post_watch(WatchCode_Modifiers, YES);
    read_held_again();
    return YES;
}

static BOOL start_touches(void) {
    if (touches_tap) return YES;
    touches_tap = make_tap(kCGHeadInsertEventTap, kCGEventTapOptionListenOnly, NSEventMaskGesture, on_touches);
    scroll_tap = make_tap(kCGHeadInsertEventTap, kCGEventTapOptionDefault, CGEventMaskBit(kCGEventScrollWheel), on_scroll);
    if (!touches_tap || !scroll_tap) {
        drop_tap(&touches_tap);
        drop_tap(&scroll_tap);
        return NO;
    }
    update_scroll_tap();
    post_watch(WatchCode_Touches, YES);
    return YES;
}

// MARK: What each key types

static void read_layout(void) {
    TISInputSourceRef source = TISCopyCurrentKeyboardLayoutInputSource();
    if (!source) return;
    NSData *layout = (__bridge NSData *)TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData);
    NSCharacterSet *characters = NSCharacterSet.alphanumericCharacterSet;
    for (uint16_t code = 0; layout && code < KEY_CODES; code++) {
        UInt32 dead = 0;
        UniChar units[4];
        UniCharCount count = 0;
        UCKeyTranslate(layout.bytes, code, kUCKeyActionDisplay, 0, LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 4, &count, units);
        // Keys such as the arrows and Return give control characters.
        NSString *text = count && units[0] >= ' ' && units[0] != 0x7f && !(units[0] >= 0xf700 && units[0] <= 0xf8ff)
                             ? [NSString stringWithCharacters:units length:count] : @"";
        os_unfair_lock_lock(&typed_lock);
        strlcpy(typed[code].text, text.UTF8String ?: "", sizeof typed[code].text);
        typed[code].character = text.length && [characters characterIsMember:units[0]];
        os_unfair_lock_unlock(&typed_lock);
    }
    CFRelease(source);
}

static void layout_changed(CFNotificationCenterRef center, void *observer, CFNotificationName name, const void *object, CFDictionaryRef info) {
    (void)center; (void)observer; (void)name; (void)object; (void)info;
    read_layout();
}

// MARK: What the other files call

void input_start(void) {
    dispatch_semaphore_t started = dispatch_semaphore_create(0);
    thread = [[NSThread alloc] initWithBlock:^{
        CFRunLoopRef mine = CFRunLoopGetCurrent();
        touch_keys = [NSMapTable strongToStrongObjectsMapTable];
        keys_timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 1e10, 1e10, 0, 0, hold_over, NULL);
        scroll_timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + 1e10, 1e10, 0, 0, scroll_over, NULL);
        // They also keep the run loop alive while there is no watch.
        CFRunLoopAddTimer(mine, keys_timer, kCFRunLoopDefaultMode);
        CFRunLoopAddTimer(mine, scroll_timer, kCFRunLoopDefaultMode);
        os_unfair_lock_lock(&loop_lock);
        loop = mine;
        os_unfair_lock_unlock(&loop_lock);
        dispatch_semaphore_signal(started);
        CFRunLoopRun();
        os_unfair_lock_lock(&loop_lock);
        loop = NULL;
        os_unfair_lock_unlock(&loop_lock);
        CFRelease(keys_timer);
        CFRelease(scroll_timer);
        dispatch_semaphore_signal(started);
    }];
    thread.name = @"contexts-blood.input";
    thread.qualityOfService = NSQualityOfServiceUserInteractive;
    thread.threadDictionary[@"ended"] = started;
    filter = (KeyFilter){0};
    scrolls = (ScrollFilter){0};
    fingers = (Fingers){0};
    memset(cut_offs, 0, sizeof cut_offs);
    memset(restarting, 0, sizeof restarting);
    memset(wanted, 0, sizeof wanted);
    held = 0;
    [thread start];
    dispatch_semaphore_wait(started, DISPATCH_TIME_FOREVER);
    // The input source calls only work on the main thread, and so does hearing that it changed.
    void (^read)(void) = ^{
        CFNotificationCenterAddObserver(CFNotificationCenterGetDistributedCenter(), &loop, layout_changed,
                                        kTISNotifySelectedKeyboardInputSourceChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        read_layout();
    };
    if (NSThread.isMainThread) read();
    else dispatch_async(dispatch_get_main_queue(), read);
}

void input_stop(void) {
    CFNotificationCenterRemoveObserver(CFNotificationCenterGetDistributedCenter(), &loop, kTISNotifySelectedKeyboardInputSourceChanged, NULL);
    // Before the thread ends, because its dictionary ends with it.
    dispatch_semaphore_t ended = thread.threadDictionary[@"ended"];
    on_input(^{
        stop_modifiers();
        stop_touches();
        CFRunLoopStop(CFRunLoopGetCurrent());
    });
    dispatch_semaphore_wait(ended, DISPATCH_TIME_FOREVER);
    thread = nil;
}

void input_scan(void) {
    os_unfair_lock_lock(&lock);
    post_held_locked(held_now(), now_ns(), YES);
    for (WatchCode watch = WatchCode_Modifiers; watch <= WatchCode_Touches; watch++)
        shim_post((RawEvent){.kind = EventCode_WatchChanged, .code = watch, .flags = watching[watch] ? FLAG_ON : 0}, NULL, NULL, NULL);
    os_unfair_lock_unlock(&lock);
}

void input_watch(WatchCode watch, BOOL on, Finish finish) {
    on_input(^{
        wanted[watch] = on;
        BOOL done = YES, ran = modifiers_tap != NULL;
        if (!on) watch == WatchCode_Modifiers ? stop_modifiers() : stop_touches();
        else done = permission_now() && !filter_resting(&cut_offs[watch], now_ns()) && (watch == WatchCode_Modifiers ? start_modifiers() : start_touches());
        // The core asks this way what is held. A watch that just started has already said it.
        if (on && watch == WatchCode_Modifiers && (ran || !done)) tell_held_now(YES);
        finish(done ? OutcomeCode_Ok : OutcomeCode_Refused);
    });
}

void input_claim(uint32_t with, uint32_t code, BOOL on, Finish finish) {
    on_input(^{
        BOOL done = filter_claim(&filter, with, code, on);
        update_keys_tap();
        finish(done ? OutcomeCode_Ok : OutcomeCode_Unsupported);
    });
}

void input_hold_keys(uint32_t ms, Finish finish) {
    on_input(^{
        if (keys_tap) filter_hold_keys(&filter, now_ns() + (uint64_t)MIN(ms, (uint32_t)MAX_HOLD_KEYS_MS) * NSEC_PER_MSEC);
        update_keys_tap();
        finish(keys_tap ? OutcomeCode_Ok : OutcomeCode_Refused);
    });
}

void input_hold_scroll(BOOL on, Finish finish) {
    on_input(^{
        filter_hold_scroll(&scrolls, on, fingers.count);
        update_scroll_tap();
        finish(scroll_tap || !on ? OutcomeCode_Ok : OutcomeCode_Refused);
    });
}

void input_forbidden(void) {
    on_input(^{
        stop_modifiers();
        stop_touches();
    });
}

void input_catch_up(void) {
    on_input(^{
        if (modifiers_tap) restart_modifiers();
        if (touches_tap) restart_touches();
    });
}

void input_held_again(void) {
    on_input(^{
        if (modifiers_tap) tell_held_now(NO);
    });
}

void input_cut_off(void) {
    on_input(^{
        CFMachPortRef taps[] = {modifiers_tap, keys_tap, touches_tap, scroll_tap};
        for (int i = 0; i < 4; i++)
            if (taps[i] && CGEventTapIsEnabled(taps[i])) CGEventTapEnable(taps[i], false);
    });
}
