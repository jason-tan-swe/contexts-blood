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

static pid_t front_app(void) { return NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier; }

// Puts the Finder in front, so that a check starts from another app as a switch does.
static BOOL leave_helper(NSMutableString *detail) {
    NSURL *finder = [NSWorkspace.sharedWorkspace URLForApplicationWithBundleIdentifier:@"com.apple.finder"];
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.activates = YES;
    if (finder) [NSWorkspace.sharedWorkspace openApplicationAtURL:finder configuration:configuration completionHandler:nil];
    BOOL left = wait_for(3, ^{
        return [NSWorkspace.sharedWorkspace.frontmostApplication.bundleIdentifier isEqual:@"com.apple.finder"];
    });
    if (!left) [detail appendFormat:@"couldn't put the Finder in front, %@ stayed. ",
                                    NSWorkspace.sharedWorkspace.frontmostApplication.localizedName];
    // The Finder opens a window when it has none. That has to be over before the check goes on.
    wait_for(1.5, ^{ return NO; });
    return left;
}

static BOOL enter_helper(pid_t helper, NSMutableString *detail) {
    AXError error = AXUIElementSetAttributeValue((__bridge AXUIElementRef)app_element(helper), kAXFrontmostAttribute, kCFBooleanTrue);
    BOOL entered = wait_for(3, ^{ return (BOOL)(front_app() == helper); });
    if (!entered) [detail appendFormat:@"couldn't put the helper in front (error %d), %@ stayed. ", error,
                                       NSWorkspace.sharedWorkspace.frontmostApplication.localizedName];
    return entered;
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

// Reaches an app's windows by element number, without its window list.
static NSArray *windows_by_number(AXUIElementRef (*_AXUIElementCreateWithRemoteToken)(CFDataRef), pid_t helper) {
    NSMutableArray *found = [NSMutableArray array];
    for (uint64_t number = 0; number < 1000; number++) {
        struct __attribute__((packed)) { int32_t pid, zero; uint32_t magic; uint64_t element; } token = {helper, 0, 0x636f636f, number};
        NSData *data = [NSData dataWithBytes:&token length:sizeof token];
        id element = CFBridgingRelease(_AXUIElementCreateWithRemoteToken((__bridge CFDataRef)data));
        if (!element) continue;
        AXUIElementSetMessagingTimeout((__bridge AXUIElementRef)element, 1);
        if ([copy_attribute((__bridge AXUIElementRef)element, kAXRoleAttribute) isEqual:(id)kAXWindowRole]) [found addObject:element];
    }
    return found;
}

static int32_t remote_token(pid_t helper, NSMutableString *detail) {
    USE(AXUIElementRef, _AXUIElementCreateWithRemoteToken, CFDataRef);
    NEED_PERMISSION();
    NSUInteger found = windows_by_number(_AXUIElementCreateWithRemoteToken, helper).count;
    [detail appendFormat:@"%lu windows found", found];
    return found == 2 ? WORKS : FAILS;
}

static void note_report(AXObserverRef observer, AXUIElementRef element, CFStringRef name, void *context) {
    (void)observer;
    (void)element;
    [(__bridge NSMutableSet *)context addObject:(__bridge NSString *)name];
}

// The helper opens a third window, renames it and closes it. The list depends on hearing about each.
static int32_t change_reports(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    static NSMutableSet<NSString *> *heard;
    heard = [NSMutableSet set];
    AXObserverRef made = NULL;
    AXError error = AXObserverCreate(helper, note_report, &made);
    if (error != kAXErrorSuccess) {
        [detail appendFormat:@"observer error %d", error];
        return FAILS;
    }
    CFRunLoopAddSource(CFRunLoopGetCurrent(), AXObserverGetRunLoopSource(made), kCFRunLoopDefaultMode);
    id app = app_element(helper);
    NSArray *names = @[(id)kAXWindowCreatedNotification, (id)kAXFocusedWindowChangedNotification,
                       (id)kAXTitleChangedNotification, (id)kAXUIElementDestroyedNotification];
    for (NSString *name in [names subarrayWithRange:NSMakeRange(0, 3)])
        AXObserverAddNotification(made, (__bridge AXUIElementRef)app, (__bridge CFStringRef)name, (__bridge void *)heard);
    kill(helper, SIGHUP);
    // A window has to be watched itself to hear that it closed.
    __block id third = nil;
    wait_for(2, ^{ return (BOOL)((third = window_titled(helper, @"Probe C")) != nil); });
    if (third)
        AXObserverAddNotification(made, (__bridge AXUIElementRef)third, kAXUIElementDestroyedNotification, (__bridge void *)heard);
    BOOL all = wait_for(4, ^{ return [[NSSet setWithArray:names] isSubsetOfSet:heard]; });
    [detail appendFormat:@"heard %@", [heard.allObjects componentsJoinedByString:@", "]];
    CFRelease(made);
    return all ? WORKS : FAILS;
}

static int32_t minimize_window(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    id found = window_titled(helper, @"Probe A");
    if (!found) return FAILS;
    AXUIElementRef window = (__bridge_retained AXUIElementRef)found;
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

// The helper's own Dock badge says 7.
static int32_t dock_badges(pid_t helper, NSMutableString *detail) {
    (void)helper;
    NEED_PERMISSION();
    NSRunningApplication *dock = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
    if (!dock) {
        [detail appendString:@"the Dock isn't running"];
        return FAILS;
    }
    id app = app_element(dock.processIdentifier);
    __block NSUInteger items = 0;
    __block NSMutableArray *badges;
    BOOL found = wait_for(5, ^{
        items = 0;
        badges = [NSMutableArray array];
        for (id list in copy_attribute((__bridge AXUIElementRef)app, kAXChildrenAttribute)) {
            for (id item in copy_attribute((__bridge AXUIElementRef)list, kAXChildrenAttribute)) {
                items++;
                id badge = copy_attribute((__bridge AXUIElementRef)item, CFSTR("AXStatusLabel"));
                if ([badge isKindOfClass:NSString.class] && [badge length] > 0) [badges addObject:badge];
            }
        }
        return [badges containsObject:@"7"];
    });
    [detail appendFormat:@"%lu Dock items, badges: %@", items, [badges componentsJoinedByString:@", "]];
    return found ? WORKS : FAILS;
}

// MARK: Raising a window

// Whether the helper is the app in front and this is its front window. A full-screen window has a second,
// bar-shaped one above it, which Accessibility doesn't list and this skips.
static BOOL is_front(pid_t helper, NSNumber *window) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    for (NSDictionary *each in all) {
        if ([each[(id)kCGWindowLayer] intValue] != 0) continue;
        BOOL helpers = [each[(id)kCGWindowOwnerPID] intValue] == helper;
        if (helpers && [each[(id)kCGWindowBounds][@"Height"] doubleValue] < 100) continue;
        return helpers && [each[(id)kCGWindowNumber] isEqual:window] && NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier == helper;
    }
    return NO;
}

static CGWindowID focused_window(pid_t helper) {
    AXError (*_AXUIElementGetWindow)(AXUIElementRef, CGWindowID *) = find("_AXUIElementGetWindow");
    id focus = copy_attribute((__bridge AXUIElementRef)app_element(helper), kAXFocusedWindowAttribute);
    CGWindowID number = 0;
    if (_AXUIElementGetWindow && focus) _AXUIElementGetWindow((__bridge AXUIElementRef)focus, &number);
    return number;
}

// The first windows on the screen with their sizes, front first.
static NSString *front_windows(void) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    NSMutableArray *found = [NSMutableArray array];
    for (NSDictionary *window in all) {
        if ([window[(id)kCGWindowLayer] intValue] == 0 && found.count < 4)
            [found addObject:[NSString stringWithFormat:@"%@ %@ (%@ by %@)", window[(id)kCGWindowOwnerName],
                                       window[(id)kCGWindowNumber], window[(id)kCGWindowBounds][@"Width"],
                                       window[(id)kCGWindowBounds][@"Height"]]];
    }
    return [found componentsJoinedByString:@", "];
}

// The private way to raise one window. The private calls name the window and give it the keyboard, and
// the Accessibility action moves it in front of the app's other windows. The detail gives what was in
// front after each step.
static BOOL bring_forward(pid_t helper, id window, uint32_t number, NSMutableString *detail) {
    CGError (*_SLPSSetFrontProcessWithOptions)(ProcessSerialNumber *, uint32_t, uint32_t) = find("_SLPSSetFrontProcessWithOptions");
    CGError (*SLPSPostEventRecordTo)(ProcessSerialNumber *, uint8_t *) = find("SLPSPostEventRecordTo");
    OSStatus (*GetProcessForPID)(pid_t, ProcessSerialNumber *) = find("GetProcessForPID");
    if (!_SLPSSetFrontProcessWithOptions || !SLPSPostEventRecordTo || !GetProcessForPID) {
        [detail appendString:@"a private call is missing"];
        return NO;
    }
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
    BOOL app_first = wait_for(1, ^{ return (BOOL)(front_app() == helper); });
    BOOL keyboard = wait_for(1, ^{ return (BOOL)(focused_window(helper) == number); });
    BOOL alone = wait_for(0.5, ^{ return is_front(helper, @(number)); });
    AXError raised = AXUIElementPerformAction((__bridge AXUIElementRef)window, kAXRaiseAction);
    BOOL front = wait_for(3, ^{ return is_front(helper, @(number)); });
    BOOL kept = wait_for(2, ^{ return (BOOL)(focused_window(helper) == number); });
    [detail appendFormat:@"private calls (errors %d, %d): app in front %d, window has the keyboard %d and is in front %d. After the raise action (error %d): keyboard %d, in front %d. ",
                         (int)status, error, app_first, keyboard, alone, raised, kept, front];
    [detail appendFormat:@"Wanted %u, front first: %@. ", number, front_windows()];
    return app_first && front && kept;
}

static id window_numbered(NSArray *windows, uint32_t number) {
    AXError (*_AXUIElementGetWindow)(AXUIElementRef, CGWindowID *) = find("_AXUIElementGetWindow");
    for (id window in windows) {
        CGWindowID each = 0;
        if (_AXUIElementGetWindow && _AXUIElementGetWindow((__bridge AXUIElementRef)window, &each) == kAXErrorSuccess && each == number)
            return window;
    }
    return nil;
}

// From the Finder to the helper's back window.
static int32_t raise_exact(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    if (!leave_helper(detail)) return FAILS;
    uint32_t number = window_numbers(helper).lastObject.unsignedIntValue;
    id window = window_numbered(app_windows(helper), number);
    if (!window) return FAILS;
    return bring_forward(helper, window, number, detail) ? WORKS : FAILS;
}

// The public way, also from the Finder: ask Accessibility for the window and then for the app.
static int32_t raise_public(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    if (!leave_helper(detail)) return FAILS;
    uint32_t number = window_numbers(helper).lastObject.unsignedIntValue;
    id window = window_numbered(app_windows(helper), number);
    if (!window) return FAILS;
    AXError raised = AXUIElementPerformAction((__bridge AXUIElementRef)window, kAXRaiseAction);
    [[NSRunningApplication runningApplicationWithProcessIdentifier:helper] activateWithOptions:0];
    BOOL activated = wait_for(1, ^{ return (BOOL)(front_app() == helper); });
    AXError fronted = kAXErrorSuccess;
    if (!activated)
        fronted = AXUIElementSetAttributeValue((__bridge AXUIElementRef)app_element(helper), kAXFrontmostAttribute, kCFBooleanTrue);
    BOOL front = wait_for(3, ^{ return is_front(helper, @(number)); });
    [detail appendFormat:@"raise error %d, NSRunningApplication brought the app forward %d, Accessibility error %d, window in front %d",
                         raised, activated, fronted, front];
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

// Makes window A full screen, which gives it a Space of its own and leaves window B on another one. Then
// it goes from A to B, and from the Finder, which is on B's Space, back to A.
static int32_t other_space(pid_t helper, NSMutableString *detail) {
    USE(int, SLSMainConnectionID, void);
    USE(CFArrayRef, SLSCopySpacesForWindows, int, int, CFArrayRef);
    USE(AXUIElementRef, _AXUIElementCreateWithRemoteToken, CFDataRef);
    USE(AXError, _AXUIElementGetWindow, AXUIElementRef, CGWindowID *);
    NEED_PERMISSION();
    id a = window_titled(helper, @"Probe A"), b = window_titled(helper, @"Probe B");
    if (!a || !b) return FAILS;
    CGWindowID a_number = 0, b_number = 0;
    _AXUIElementGetWindow((__bridge AXUIElementRef)a, &a_number);
    _AXUIElementGetWindow((__bridge AXUIElementRef)b, &b_number);
    NSNumber *(^space_of)(CGWindowID) = ^(CGWindowID window) {
        NSArray *spaces = CFBridgingRelease(SLSCopySpacesForWindows(SLSMainConnectionID(), 7, (__bridge CFArrayRef)@[@(window)]));
        return (NSNumber *)spaces.firstObject;
    };
    AXUIElementSetAttributeValue((__bridge AXUIElementRef)a, CFSTR("AXFullScreen"), kCFBooleanTrue);
    BOOL apart = wait_for(5, ^{
        return (BOOL)(space_of(a_number) && space_of(b_number) && ![space_of(a_number) isEqual:space_of(b_number)] &&
                      ![window_numbers(helper) containsObject:@(b_number)]);
    });
    // Lets the animation end.
    wait_for(1, ^{ return NO; });
    NSArray *listed = app_windows(helper), *numbered = windows_by_number(_AXUIElementCreateWithRemoteToken, helper);
    id reached = window_numbered(numbered, b_number);
    [detail appendFormat:@"on another Space %d. The app's own list has %lu windows, this one %d. By number there are %lu, this one %d. ",
                         apart, listed.count, window_numbered(listed, b_number) != nil, numbered.count, reached != nil];
    [detail appendFormat:@"On the screen: %@. ", front_windows()];
    BOOL raised = reached && bring_forward(helper, reached, b_number, detail);
    BOOL left = leave_helper(detail) && ![window_numbers(helper) containsObject:@(a_number)];
    id full = window_numbered(windows_by_number(_AXUIElementCreateWithRemoteToken, helper), a_number);
    [detail appendFormat:@"From the Finder, with the full-screen window out of sight %d: ", left];
    BOOL returned = left && full && bring_forward(helper, full, a_number, detail);
    AXUIElementSetAttributeValue((__bridge AXUIElementRef)a, CFSTR("AXFullScreen"), kCFBooleanFalse);
    BOOL back = wait_for(5, ^{ return [space_of(a_number) isEqual:space_of(b_number)]; });
    wait_for(1, ^{ return NO; });
    [detail appendFormat:@"Back together %d", back];
    return apart && raised && returned && back ? WORKS : FAILS;
}

// MARK: macOS shortcuts

static const struct { const char *name; int number; uint16_t key; uint32_t flags; } shortcuts[] = {
    {"Command-Tab", 1, kVK_Tab, NSEventModifierFlagCommand},
    {"Command-Shift-Tab", 2, kVK_Tab, NSEventModifierFlagCommand | NSEventModifierFlagShift},
    {"Command-Backquote", 27, kVK_ANSI_Grave, NSEventModifierFlagCommand},
    {"Command-Space", 64, kVK_Space, NSEventModifierFlagCommand},
    {"Control-Space", 60, kVK_Space, NSEventModifierFlagControl},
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

static void press_with(CGEventFlags flags, CGKeyCode key) {
    for (int down = 1; down >= 0; down--) {
        CGEventRef event = CGEventCreateKeyboardEvent(NULL, key, down);
        CGEventSetFlags(event, flags);
        CGEventPost(kCGHIDEventTap, event);
        CFRelease(event);
    }
}

static void hold_command(bool down) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, kVK_Command, down);
    CGEventSetFlags(event, down ? kCGEventFlagMaskCommand : 0);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

// Presses Command-Tab with the helper in front and the Finder used just before it. macOS should switch
// to the Finder while its shortcut is on, and do nothing while it is off.
static int32_t command_tab_stops(pid_t helper, NSMutableString *detail) {
    USE(CGError, CGSSetSymbolicHotKeyEnabled, int, bool);
    NEED_PERMISSION();
    BOOL (^start)(void) = ^{ return (BOOL)(leave_helper(detail) && enter_helper(helper, detail)); };
    BOOL (^switches)(void) = ^{
        wait_for(0.5, ^{ return NO; });
        hold_command(true);
        press_with(kCGEventFlagMaskCommand, kVK_Tab);
        wait_for(0.3, ^{ return NO; });
        hold_command(false);
        return wait_for(2, ^{ return (BOOL)(front_app() != helper); });
    };
    if (!start()) return FAILS;
    BOOL while_on = switches();
    if (!start()) return FAILS;
    CGSSetSymbolicHotKeyEnabled(1, false);
    BOOL while_off = switches();
    CGSSetSymbolicHotKeyEnabled(1, true);
    if (!start()) return FAILS;
    BOOL again = switches();
    [detail appendFormat:@"macOS switched apps with it on %d, off %d, on again %d", while_on, while_off, again];
    return while_on && !while_off && again ? WORKS : FAILS;
}

// MARK: Watching input

typedef struct {
    CFMachPortRef tap;
    int seen;
    int64_t keys[4];
    CGEventFlags flags[4];
    bool drop;
} Seen;

static CGEventRef on_event(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    Seen *seen = context;
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        CGEventTapEnable(seen->tap, true);
        return event;
    }
    if (seen->seen < 4) {
        seen->keys[seen->seen] = CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode);
        seen->flags[seen->seen] = CGEventGetFlags(event);
    }
    seen->seen++;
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
    press(kVK_Command);
    press(kVK_RightCommand);
    wait_for(3, ^{ return (BOOL)(seen.seen >= 4); });
    [detail appendString:@"left then right Command, each down and up: "];
    for (int i = 0; i < 4 && i < seen.seen; i++) [detail appendFormat:@"key %lld flags 0x%llx. ", seen.keys[i], seen.flags[i]];
    BOOL sides = seen.keys[0] == kVK_Command && seen.keys[1] == kVK_Command && seen.keys[2] == kVK_RightCommand && seen.keys[3] == kVK_RightCommand;
    BOOL held = (seen.flags[0] & kCGEventFlagMaskCommand) && !(seen.flags[1] & kCGEventFlagMaskCommand);
    return seen.seen == 4 && sides && held ? WORKS : FAILS;
}

// Sends one kind of event twice to two watches. The first watch lets one through and drops the other, so
// the second watch should get exactly one.
static int32_t drops(CGEventMask mask, void (^send)(void), NSMutableString *detail) {
    static Seen first = {.drop = true}, second;
    if (!watch(&second, kCGTailAppendEventTap, mask) || !watch(&first, kCGHeadInsertEventTap, mask)) return NEEDS_PERMISSION;
    first.drop = false;
    send();
    BOOL through = wait_for(3, ^{ return (BOOL)(second.seen == 1); });
    first.drop = true;
    send();
    BOOL reached = wait_for(3, ^{ return (BOOL)(first.seen == 2); });
    wait_for(0.5, ^{ return NO; });
    [detail appendFormat:@"let through %d, dropped %d, got past in all %d", through, reached, second.seen];
    return through && reached && second.seen == 1 ? WORKS : FAILS;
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
    [detail appendString:@"The watch starts, but only a trackpad can show whether touches arrive"];
    return CANT_TELL;
}

// The helper turns Secure Input on, as an app does while a password field has the keyboard.
// macOS names the app in front, so the helper has to be there.
static int32_t secure_input(pid_t helper, NSMutableString *detail) {
    NEED_PERMISSION();
    if (!enter_helper(helper, detail)) return FAILS;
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
    {"Windows: reach them by element number (private)", remote_token},
    {"Windows: hear when one opens, closes, gets the keyboard or a new title", change_reports},
    {"Raise: one exact window of another app (private)", raise_exact},
    {"Raise: the public fallback", raise_public},
    {"Spaces: list them (private)", list_spaces},
    {"Spaces: which one a window is on (private)", space_of_window},
    {"Spaces: windows on them (private)", windows_of_space},
    {"Shortcuts: numbers of the macOS shortcuts (private)", shortcut_numbers},
    {"Shortcuts: switch their settings (private)", switch_shortcuts},
    {"Shortcuts: macOS leaves Command-Tab alone while it is off (private)", command_tab_stops},
    {"Input: watch modifier keys", modifier_watch},
    {"Input: drop key presses", drop_keys},
    {"Input: drop scrolling", drop_scrolling},
    {"Input: watch trackpad gestures", gesture_watch},
    {"Input: which app holds Secure Input", secure_input},
    {"Dock: read a badge", dock_badges},
    // These change the helper's windows, so they come last.
    {"Spaces: reach and raise a window on another one (private)", other_space},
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

// One digit for each shortcut, 1 for on. Empty when macOS lacks the call.
void probe_shortcuts(uint8_t *text, size_t cap) {
    bool (*CGSIsSymbolicHotKeyEnabled)(int) = (bool (*)(int))find("CGSIsSymbolicHotKeyEnabled");
    NSMutableString *states = [NSMutableString string];
    for (int i = 0; CGSIsSymbolicHotKeyEnabled && i < SHORTCUTS; i++)
        [states appendString:CGSIsSymbolicHotKeyEnabled(shortcuts[i].number) ? @"1" : @"0"];
    put(text, cap, states);
}

void probe_set_shortcuts(const uint8_t *text, size_t length) {
    CGError (*CGSSetSymbolicHotKeyEnabled)(int, bool) = (CGError (*)(int, bool))find("CGSSetSymbolicHotKeyEnabled");
    for (size_t i = 0; CGSSetSymbolicHotKeyEnabled && i < length && i < SHORTCUTS; i++)
        CGSSetSymbolicHotKeyEnabled(shortcuts[i].number, text[i] == '1');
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
                                                                     NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];
            window.title = title;
            window.releasedWhenClosed = NO;
            window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
            [window makeKeyAndOrderFront:nil];
            [windows addObject:window];
        }
        app.dockTile.badgeLabel = @"7";
        // The checks ask by signal for what only the app itself can do.
        static dispatch_source_t on, off, third;
        signal(SIGHUP, SIG_IGN);
        signal(SIGUSR1, SIG_IGN);
        signal(SIGUSR2, SIG_IGN);
        on = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR1, 0, dispatch_get_main_queue());
        off = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGUSR2, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(on, ^{ EnableSecureEventInput(); });
        dispatch_source_set_event_handler(off, ^{ DisableSecureEventInput(); });
        third = dispatch_source_create(DISPATCH_SOURCE_TYPE_SIGNAL, SIGHUP, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(third, ^{
            NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(300, 300, 200, 100)
                                                           styleMask:NSWindowStyleMaskTitled
                                                             backing:NSBackingStoreBuffered
                                                               defer:NO];
            window.title = @"Probe C";
            window.releasedWhenClosed = NO;
            [window makeKeyAndOrderFront:nil];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{ window.title = @"Probe D"; });
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{ [window close]; });
        });
        dispatch_resume(third);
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
