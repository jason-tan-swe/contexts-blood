// The checks. Each runs in a process of its own (see main.blood) and may use a private macOS call,
// which it looks up while it runs, so that a missing one is a result and not a failed launch.
//
// The private calls' shapes come from yabai (MIT licence) and from what they return here.
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <signal.h>
#include <sys/sysctl.h>
#include "probe.h"

typedef int32_t (*Check)(pid_t helper, NSMutableString *detail);

// MARK: Private calls

static void *find(const char *name) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL);
    });
    return dlsym(RTLD_DEFAULT, name);
}

// Declares a function pointer named like the call, or ends the check when macOS doesn't have it.
#define USE(result, name, ...)                                  \
    result (*name)(__VA_ARGS__) = (result (*)(__VA_ARGS__))find(#name); \
    if (!name) {                                                \
        [detail appendString:@"missing: " #name];               \
        return FAILS;                                           \
    }

#define NEED_PERMISSION()                                       \
    if (!AXIsProcessTrusted()) return NEEDS_PERMISSION;

// MARK: Helpers for the checks

// Lets macOS deliver events until `done` says yes. Returns whether it did in time.
static BOOL wait_for(NSTimeInterval seconds, BOOL (^done)(void)) {
    NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!done()) {
        if (end.timeIntervalSinceNow <= 0) return NO;
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
    return YES;
}

// The helper's window numbers, front first, from the public window list.
static NSArray<NSNumber *> *window_numbers(pid_t pid) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    NSMutableArray *found = [NSMutableArray array];
    for (NSDictionary *window in all) {
        if ([window[(id)kCGWindowOwnerPID] intValue] == pid && [window[(id)kCGWindowLayer] intValue] == 0)
            [found addObject:window[(id)kCGWindowNumber]];
    }
    return found;
}

static id copy_attribute(AXUIElementRef element, CFStringRef name) {
    CFTypeRef value = NULL;
    AXError error = AXUIElementCopyAttributeValue(element, name, &value);
    return error == kAXErrorSuccess ? CFBridgingRelease(value) : nil;
}

static id app_element(pid_t pid) {
    id app = CFBridgingRelease(AXUIElementCreateApplication(pid));
    AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)app, 2);
    return app;
}

static NSArray *app_windows(pid_t pid) {
    return copy_attribute((__bridge AXUIElementRef)app_element(pid), kAXWindowsAttribute);
}

static id window_titled(pid_t pid, NSString *title) {
    for (id window in app_windows(pid)) {
        if ([copy_attribute((__bridge AXUIElementRef)window, kAXTitleAttribute) isEqual:title]) return window;
    }
    return nil;
}

// MARK: Permissions

static int32_t accessibility(pid_t helper, NSMutableString *detail) {
    (void)helper;
    (void)detail;
    return AXIsProcessTrusted() ? WORKS : NEEDS_PERMISSION;
}

static int32_t listen_permission(pid_t helper, NSMutableString *detail) {
    (void)helper;
    (void)detail;
    return CGPreflightListenEventAccess() ? WORKS : NEEDS_PERMISSION;
}

static int32_t post_permission(pid_t helper, NSMutableString *detail) {
    (void)helper;
    (void)detail;
    return CGPreflightPostEventAccess() ? WORKS : NEEDS_PERMISSION;
}

// MARK: Windows through Accessibility

static int32_t list_windows(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    NSArray *windows = app_windows(helper);
    for (id window in windows)
        [detail appendFormat:@"%@ ", copy_attribute((__bridge AXUIElementRef)window, kAXTitleAttribute)];
    return windows.count == 2 ? WORKS : FAILS;
}

static int32_t window_number(pid_t helper, NSMutableString *detail) {
    USE(AXError, _AXUIElementGetWindow, AXUIElementRef, CGWindowID *);
    NEED_PERMISSION();
    NSArray *numbers = window_numbers(helper);
    NSUInteger matched = 0;
    for (id window in app_windows(helper)) {
        CGWindowID number = 0;
        AXError error = _AXUIElementGetWindow((__bridge AXUIElementRef)window, &number);
        if (error == kAXErrorSuccess && [numbers containsObject:@(number)]) matched++;
    }
    [detail appendFormat:@"%lu of %lu windows matched", matched, numbers.count];
    return matched == 2 ? WORKS : FAILS;
}

// Finds windows that kAXWindows leaves out, which is how windows on other Spaces are reached.
static int32_t remote_token(pid_t helper, NSMutableString *detail) {
    USE(AXUIElementRef, _AXUIElementCreateWithRemoteToken, CFDataRef);
    NEED_PERMISSION();
    NSUInteger found = 0;
    uint64_t last = 0;
    for (uint64_t number = 0; number < 2000 && found < 2; number++) {
        struct __attribute__((packed)) { int32_t pid, zero; uint32_t magic; uint64_t element; } token = {helper, 0, 0x636f636f, number};
        NSData *data = [NSData dataWithBytes:&token length:sizeof token];
        id element = CFBridgingRelease(_AXUIElementCreateWithRemoteToken((__bridge CFDataRef)data));
        if (!element) continue;
        if ([copy_attribute((__bridge AXUIElementRef)element, kAXSubroleAttribute) isEqual:(id)kAXStandardWindowSubrole]) {
            found++;
            last = number;
        }
    }
    [detail appendFormat:@"%lu windows found, the last at element %llu", found, last];
    return found == 2 ? WORKS : FAILS;
}

static void count_report(AXObserverRef observer, AXUIElementRef element, CFStringRef name, void *count) {
    (void)observer;
    (void)element;
    (void)name;
    ++*(int *)count;
}

static int32_t change_reports(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    AXObserverRef made = NULL;
    AXError error = AXObserverCreate(helper, count_report, &made);
    if (error != kAXErrorSuccess) {
        [detail appendFormat:@"observer error %d", error];
        return FAILS;
    }
    id observer = CFBridgingRelease(made);
    static int reports;
    id window = window_titled(helper, @"Probe A");
    error = AXObserverAddNotification(made, (__bridge AXUIElementRef)window, kAXMovedNotification, &reports);
    if (error != kAXErrorSuccess) {
        [detail appendFormat:@"notification error %d", error];
        return FAILS;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(made), kCFRunLoopDefaultMode);
    CGPoint point = {140, 140};
    id position = CFBridgingRelease(AXValueCreate(kAXValueTypeCGPoint, &point));
    AXUIElementSetAttributeValue((__bridge AXUIElementRef)window, kAXPositionAttribute, (__bridge CFTypeRef)position);
    BOOL told = wait_for(3, ^{ return (BOOL)(reports > 0); });
    [detail appendFormat:@"%d reports after moving a window", reports];
    (void)observer;
    return told ? WORKS : FAILS;
}

static int32_t minimize_window(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    AXUIElementRef window = (__bridge AXUIElementRef)window_titled(helper, @"Probe A");
    if (!window) return FAILS;
    CFRetain(window);
    BOOL (^minimized)(void) = ^{ return [copy_attribute(window, kAXMinimizedAttribute) boolValue]; };
    AXError error = AXUIElementSetAttributeValue(window, kAXMinimizedAttribute, kCFBooleanTrue);
    BOOL down = wait_for(3, minimized);
    AXUIElementSetAttributeValue(window, kAXMinimizedAttribute, kCFBooleanFalse);
    BOOL up = wait_for(3, ^{ return (BOOL)!minimized(); });
    [detail appendFormat:@"error %d, minimized %d, restored %d", error, down, up];
    CFRelease(window);
    return down && up ? WORKS : FAILS;
}

static int32_t close_window(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    id window = window_titled(helper, @"Probe B");
    id button = window ? copy_attribute((__bridge AXUIElementRef)window, kAXCloseButtonAttribute) : nil;
    if (!button) return FAILS;
    AXError error = AXUIElementPerformAction((__bridge AXUIElementRef)button, kAXPressAction);
    BOOL gone = wait_for(3, ^{ return (BOOL)(app_windows(helper).count == 1); });
    [detail appendFormat:@"error %d", error];
    return gone ? WORKS : FAILS;
}

static int32_t dock_badges(pid_t helper, NSMutableString *detail) {
    (void)helper;
    NEED_PERMISSION();
    NSRunningApplication *dock = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
    if (!dock) {
        [detail appendString:@"the Dock isn't running"];
        return FAILS;
    }
    NSArray *lists = copy_attribute((__bridge AXUIElementRef)app_element(dock.processIdentifier), kAXChildrenAttribute);
    NSUInteger items = 0, with_badge = 0;
    for (id item in copy_attribute((__bridge AXUIElementRef)lists.firstObject, kAXChildrenAttribute)) {
        CFArrayRef names = NULL;
        if (AXUIElementCopyAttributeNames((__bridge AXUIElementRef)item, &names) != kAXErrorSuccess) continue;
        items++;
        if ([(NSArray *)CFBridgingRelease(names) containsObject:@"AXStatusLabel"]) with_badge++;
    }
    [detail appendFormat:@"%lu of %lu Dock items have a badge attribute", with_badge, items];
    return with_badge > 0 ? WORKS : FAILS;
}

// MARK: Raising a window

static BOOL is_front(pid_t helper, NSNumber *window) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *each in all) {
        if ([each[(id)kCGWindowLayer] intValue] != 0) continue;
        BOOL ours = [each[(id)kCGWindowOwnerPID] intValue] == helper && [each[(id)kCGWindowNumber] isEqual:window];
        return ours && NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier == helper;
    }
    return NO;
}

// Raises the helper's back window: the private calls name the window and give it the keyboard, and the
// Accessibility action moves it to the front. The detail says how far the private calls got alone.
static int32_t raise_exact(pid_t helper, NSMutableString *detail) {
    USE(CGError, _SLPSSetFrontProcessWithOptions, ProcessSerialNumber *, uint32_t, uint32_t);
    USE(CGError, SLPSPostEventRecordTo, ProcessSerialNumber *, uint8_t *);
    USE(OSStatus, GetProcessForPID, pid_t, ProcessSerialNumber *);
    USE(AXError, _AXUIElementGetWindow, AXUIElementRef, CGWindowID *);
    NSNumber *back = window_numbers(helper).lastObject;
    uint32_t number = back.unsignedIntValue;
    ProcessSerialNumber process = {0, 0};
    OSStatus status = GetProcessForPID(helper, &process);
    CGError error = _SLPSSetFrontProcessWithOptions(&process, number, 0x200);
    // A made-up click record, down then up, that gives the window the keyboard.
    uint8_t record[0xf8] = {[0x04] = 0xf8, [0x3a] = 0x10};
    memcpy(record + 0x3c, &number, sizeof number);
    memset(record + 0x20, 0xff, 0x10);
    for (uint8_t press = 1; press <= 2; press++) {
        record[0x08] = press;
        SLPSPostEventRecordTo(&process, record);
    }
    BOOL alone = back && wait_for(1, ^{ return is_front(helper, back); });
    [detail appendFormat:@"window %u, errors %d and %d, in front without Accessibility %d", number, (int)status, error, alone];
    NEED_PERMISSION();

    AXError raised = kAXErrorFailure;
    CGWindowID focused = 0;
    for (id window in app_windows(helper)) {
        CGWindowID each = 0;
        _AXUIElementGetWindow((__bridge AXUIElementRef)window, &each);
        if (each == number) raised = AXUIElementPerformAction((__bridge AXUIElementRef)window, kAXRaiseAction);
    }
    BOOL front = back && wait_for(3, ^{ return is_front(helper, back); });
    id focus = copy_attribute((__bridge AXUIElementRef)app_element(helper), kAXFocusedWindowAttribute);
    if (focus) _AXUIElementGetWindow((__bridge AXUIElementRef)focus, &focused);
    [detail appendFormat:@", with it %d (error %d), keyboard in window %u", front, raised, focused];
    return front && focused == number ? WORKS : FAILS;
}

// The public way: bring the app forward, then raise the window through Accessibility.
static int32_t raise_public(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    NSNumber *back = window_numbers(helper).lastObject;
    NSString *title = nil;
    NSArray *all = app_windows(helper);
    // Accessibility lists windows front to back too, so the last one is the back one.
    AXError error = AXUIElementPerformAction((__bridge AXUIElementRef)all.lastObject, kAXRaiseAction);
    title = copy_attribute((__bridge AXUIElementRef)all.lastObject, kAXTitleAttribute);
    BOOL activated = [[NSRunningApplication runningApplicationWithProcessIdentifier:helper] activateWithOptions:0];
    BOOL front = back && wait_for(3, ^{ return is_front(helper, back); });
    [detail appendFormat:@"%@, error %d, activated %d", title, error, activated];
    return front ? WORKS : FAILS;
}

// MARK: Spaces

static int32_t list_spaces(pid_t helper, NSMutableString *detail) {
    (void)helper;
    USE(int, SLSMainConnectionID, void);
    USE(CFArrayRef, SLSCopyManagedDisplaySpaces, int);
    NSArray *displays = CFBridgingRelease(SLSCopyManagedDisplaySpaces(SLSMainConnectionID()));
    NSUInteger spaces = 0;
    for (NSDictionary *display in displays) spaces += [display[@"Spaces"] count];
    [detail appendFormat:@"%lu displays, %lu Spaces", displays.count, spaces];
    return displays.count > 0 && spaces > 0 ? WORKS : FAILS;
}

static NSArray<NSNumber *> *all_spaces(NSArray *displays) {
    NSMutableArray *ids = [NSMutableArray array];
    for (NSDictionary *display in displays)
        for (NSDictionary *space in display[@"Spaces"]) [ids addObject:space[@"id64"]];
    return ids;
}

static int32_t space_of_window(pid_t helper, NSMutableString *detail) {
    USE(int, SLSMainConnectionID, void);
    USE(CFArrayRef, SLSCopyManagedDisplaySpaces, int);
    USE(CFArrayRef, SLSCopySpacesForWindows, int, int, CFArrayRef);
    int connection = SLSMainConnectionID();
    NSArray *window = @[window_numbers(helper).firstObject ?: @0];
    NSArray *spaces = CFBridgingRelease(SLSCopySpacesForWindows(connection, 7, (__bridge CFArrayRef)window));
    NSArray *known = all_spaces(CFBridgingRelease(SLSCopyManagedDisplaySpaces(connection)));
    [detail appendFormat:@"window %@ is on Space %@", window.firstObject, [spaces componentsJoinedByString:@", "]];
    return spaces.count == 1 && [known containsObject:spaces.firstObject] ? WORKS : FAILS;
}

static int32_t windows_of_space(pid_t helper, NSMutableString *detail) {
    USE(int, SLSMainConnectionID, void);
    USE(CFArrayRef, SLSCopyManagedDisplaySpaces, int);
    USE(CFArrayRef, SLSCopyWindowsWithOptionsAndTags, int, uint32_t, CFArrayRef, uint32_t, uint64_t *, uint64_t *);
    int connection = SLSMainConnectionID();
    NSArray *spaces = all_spaces(CFBridgingRelease(SLSCopyManagedDisplaySpaces(connection)));
    uint64_t set = 0, clear = 0;
    NSArray *windows = CFBridgingRelease(
        SLSCopyWindowsWithOptionsAndTags(connection, 0, (__bridge CFArrayRef)spaces, 0x7, &set, &clear));
    NSUInteger ours = 0;
    for (NSNumber *number in window_numbers(helper)) ours += [windows containsObject:number];
    [detail appendFormat:@"%lu windows, %lu of them the helper's", windows.count, ours];
    return ours == 2 ? WORKS : FAILS;
}

// MARK: macOS shortcuts

static const struct { const char *name; int number; uint16_t key; uint32_t flags; } shortcuts[] = {
    {"Command-Tab", 1, kVK_Tab, NSEventModifierFlagCommand},
    {"Command-Shift-Tab", 2, kVK_Tab, NSEventModifierFlagCommand | NSEventModifierFlagShift},
    {"Command-Backquote", 27, kVK_ANSI_Grave, NSEventModifierFlagCommand},
    {"Command-Space", 64, kVK_Space, NSEventModifierFlagCommand},
};
enum { SHORTCUTS = sizeof shortcuts / sizeof *shortcuts, HIGHEST_NUMBER = 500 };

// Looks each shortcut up by its keys, so a number that moved in a new macOS shows where it went.
static int32_t shortcut_numbers(pid_t helper, NSMutableString *detail) {
    (void)helper;
    USE(CGError, CGSGetSymbolicHotKeyValue, int, uint16_t *, uint16_t *, uint32_t *);
    int32_t verdict = WORKS;
    for (int i = 0; i < SHORTCUTS; i++) {
        BOOL expected = NO;
        [detail appendFormat:@"%s is", shortcuts[i].name];
        for (int number = 0; number <= HIGHEST_NUMBER; number++) {
            // More room than each value should need, in case the private call writes more.
            uint16_t character[4] = {0}, key[4] = {0};
            uint32_t flags[4] = {0};
            if (CGSGetSymbolicHotKeyValue(number, character, key, flags) != kCGErrorSuccess) continue;
            if (key[0] != shortcuts[i].key || flags[0] != shortcuts[i].flags) continue;
            [detail appendFormat:@" %d", number];
            if (number == shortcuts[i].number) expected = YES;
        }
        [detail appendFormat:@" (expected %d). ", shortcuts[i].number];
        if (!expected) verdict = FAILS;
    }
    return verdict;
}

static int32_t switch_shortcuts(pid_t helper, NSMutableString *detail) {
    (void)helper;
    USE(CGError, CGSSetSymbolicHotKeyEnabled, int, bool);
    USE(bool, CGSIsSymbolicHotKeyEnabled, int);
    int32_t verdict = WORKS;
    for (int i = 0; i < SHORTCUTS; i++) {
        int number = shortcuts[i].number;
        bool before = CGSIsSymbolicHotKeyEnabled(number);
        CGError error = CGSSetSymbolicHotKeyEnabled(number, !before);
        bool changed = CGSIsSymbolicHotKeyEnabled(number) != before;
        CGSSetSymbolicHotKeyEnabled(number, before);
        bool restored = CGSIsSymbolicHotKeyEnabled(number) == before;
        if (!changed || !restored) verdict = FAILS;
        [detail appendFormat:@"%d: error %d, changed %d, restored %d. ", number, error, changed, restored];
    }
    return verdict;
}

// MARK: Watching input

typedef struct {
    CFMachPortRef tap;
    int seen;
    int64_t last_key;
    CGEventFlags last_flags;
    bool drop;
} Seen;

static CGEventRef on_event(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    Seen *seen = context;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        CGEventTapEnable(seen->tap, true);
        return event;
    }
    seen->seen++;
    seen->last_key = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
    seen->last_flags = CGEventGetFlags(event);
    return seen->drop ? NULL : event;
}

static bool watch(Seen *seen, CGEventTapPlacement place, CGEventMask mask) {
    CGEventTapOptions options = seen->drop ? kCGEventTapOptionDefault : kCGEventTapOptionListenOnly;
    seen->tap = CGEventTapCreate(kCGSessionEventTap, place, options, mask, on_event, seen);
    if (!seen->tap) return false;
    CFRunLoopSourceRef source = CFMachPortCreateRunLoopSource(NULL, seen->tap, 0);
    CFRunLoopAddSource(CFRunLoopGetCurrent(), source, kCFRunLoopDefaultMode);
    CFRelease(source);
    CGEventTapEnable(seen->tap, true);
    return CGEventTapIsEnabled(seen->tap);
}

static void press(CGKeyCode key) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, down);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }
}

static int32_t modifier_watch(pid_t helper, NSMutableString *detail) {
    (void)helper;
    static Seen seen;
    if (!watch(&seen, kCGTailAppendEventTap, CGEventMaskBit(kCGEventFlagsChanged))) return NEEDS_PERMISSION;
    press(kVK_RightCommand);
    BOOL both = wait_for(3, ^{ return (BOOL)(seen.seen >= 2); });
    [detail appendFormat:@"%d changes after pressing right Command, last key %lld, flags 0x%llx", seen.seen, seen.last_key, seen.last_flags];
    return both && seen.last_key == kVK_RightCommand ? WORKS : FAILS;
}

// Drops one kind of event and checks that a second watch, further along, doesn't get it.
static int32_t drops(CGEventMask mask, void (^send)(void), NSMutableString *detail) {
    static Seen first = {.drop = true}, second;
    if (!watch(&second, kCGTailAppendEventTap, mask) || !watch(&first, kCGHeadInsertEventTap, mask)) return NEEDS_PERMISSION;
    send();
    BOOL reached = wait_for(3, ^{ return (BOOL)(first.seen > 0); });
    wait_for(0.3, ^{ return (BOOL)(second.seen > 0); });
    [detail appendFormat:@"%d dropped, %d got past", first.seen, second.seen];
    return reached && second.seen == 0 ? WORKS : FAILS;
}

static int32_t drop_keys(pid_t helper, NSMutableString *detail) {
    (void)helper;
    return drops(CGEventMaskBit(kCGEventKeyDown), ^{ press(kVK_F13); }, detail);
}

static int32_t drop_scrolling(pid_t helper, NSMutableString *detail) {
    (void)helper;
    return drops(CGEventMaskBit(kCGEventScrollWheel), ^{
        CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, 1);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }, detail);
}

static int32_t gesture_watch(pid_t helper, NSMutableString *detail) {
    (void)helper;
    static Seen seen;
    if (!watch(&seen, kCGHeadInsertEventTap, NSEventMaskGesture)) return NEEDS_PERMISSION;
    [detail appendString:@"The watch starts. Only a trackpad can show whether touches arrive"];
    return WORKS;
}

// The helper turns Secure Input on, as an app does while a password field has the keyboard.
static int32_t secure_input(pid_t helper, NSMutableString *detail) {
    BOOL before = IsSecureEventInputEnabled();
    __block NSNumber *owner = nil;
    BOOL (^helper_owns)(void) = ^{
        NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
        owner = session[@"kCGSSessionSecureInputPID"];
        return (BOOL)(owner.intValue == helper);
    };
    kill(helper, SIGUSR1);
    BOOL named = wait_for(3, helper_owns);
    BOOL on = IsSecureEventInputEnabled();
    kill(helper, SIGUSR2);
    BOOL off = wait_for(3, ^{ return (BOOL)!IsSecureEventInputEnabled(); });
    [detail appendFormat:@"on before %d, on %d, owner %@ of %d, off again %d", before, on, owner, helper, off];
    return named && on && off ? WORKS : FAILS;
}

// MARK: What main.blood calls

static const struct { const char *name; Check run; } checks[] = {
    {"Permission: Accessibility", accessibility},
    {"Permission: watch input", listen_permission},
    {"Permission: send input", post_permission},
    {"Windows: list an app's windows", list_windows},
    {"Windows: number of a listed window (private)", window_number},
    {"Windows: find windows that the list leaves out (private)", remote_token},
    {"Windows: reports of changes", change_reports},
    {"Raise: one exact window (private)", raise_exact},
    {"Raise: public fallback", raise_public},
    {"Spaces: list them (private)", list_spaces},
    {"Spaces: which one a window is on (private)", space_of_window},
    {"Spaces: windows on them (private)", windows_of_space},
    {"Shortcuts: numbers of the four macOS shortcuts (private)", shortcut_numbers},
    {"Shortcuts: switch them off and on (private)", switch_shortcuts},
    {"Input: watch modifier keys", modifier_watch},
    {"Input: drop key presses", drop_keys},
    {"Input: drop scrolling", drop_scrolling},
    {"Input: watch trackpad gestures", gesture_watch},
    {"Input: which app holds Secure Input", secure_input},
    {"Dock: badges", dock_badges},
    // These change the helper's windows, so they come last.
    {"Windows: minimize and restore", minimize_window},
    {"Windows: close", close_window},
};

static void put(uint8_t *text, size_t cap, NSString *value) { strlcpy((char *)text, value.UTF8String, cap); }

void probe_program(uint8_t *text, size_t cap) {
    uint32_t size = (uint32_t)cap;
    if (_NSGetExecutablePath((char *)text, &size) != 0) text[0] = 0;
}

void probe_system(uint8_t *text, size_t cap) {
    char model[64] = "";
    size_t size = sizeof model;
    sysctlbyname("hw.model", model, &size, NULL, 0);
    put(text, cap, [NSString stringWithFormat:@"macOS %@ on %s", NSProcessInfo.processInfo.operatingSystemVersionString, model]);
}

int32_t probe_count(void) { return sizeof checks / sizeof *checks; }

void probe_name(int32_t check, uint8_t *text, size_t cap) { put(text, cap, @(checks[check].name)); }

int32_t probe_check(int32_t check, int32_t helper, uint8_t *detail, size_t cap) {
    @autoreleasepool {
        // Connects to the window server, as an app without a Dock icon.
        [NSApplication sharedApplication];
        NSMutableString *text = [NSMutableString string];
        int32_t verdict = checks[check].run(helper, text);
        put(detail, cap, text);
        return verdict;
    }
}

void probe_helper(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [app finishLaunching];
        NSMutableArray *windows = [NSMutableArray array];
        for (NSString *title in @[@"Probe A", @"Probe B"]) {
            CGFloat offset = 100 + 60 * windows.count;
            NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(offset, offset, 300, 200)
                                                           styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                                                                     NSWindowStyleMaskMiniaturizable
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];
            window.title = title;
            window.releasedWhenClosed = NO;
            [window makeKeyAndOrderFront:nil];
            [windows addObject:window];
        }
        // The Secure Input check asks for it on and off by signal.
        static dispatch_source_t on, off;
        signal(SIGUSR1, SIG_IGN);
        signal(SIGUSR2, SIG_IGN);
        on = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
        off = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR2, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(on, ^{ EnableSecureEventInput(); });
        dispatch_source_set_event_handler(off, ^{ DisableSecureEventInput(); });
        dispatch_resume(on);
        dispatch_resume(off);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            puts("ready");
            fflush(stdout);
        });
        // If the parent is gone, nobody ends this process, so it ends itself.
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 600 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ exit(0); });
        [app run];
    }
}
