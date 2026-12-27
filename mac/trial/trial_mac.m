#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <Carbon/Carbon.h>
#include <signal.h>
#include <sys/sysctl.h>
#include "../guard/hotkeys.h"
#include "trial.h"

// The pipes to the helpers, by pid.
static NSMutableDictionary<NSNumber *, NSPipe *> *orders;

void trial_begin(void) {
    [NSApplication sharedApplication];
    [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    [NSApp finishLaunching];
}

void trial_pump(int32_t ms) {
    @autoreleasepool {
        NSDate *end = [NSDate dateWithTimeIntervalSinceNow:ms / 1000.0];
        do {
            NSEvent *event = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:end inMode:NSDefaultRunLoopMode dequeue:YES];
            if (event) [NSApp sendEvent:event];
        } while (end.timeIntervalSinceNow > 0);
    }
}

uint64_t trial_now_ns(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW); }

// MARK: Other processes

int32_t trial_helper_start(void) {
    // In a bundle, so that it has a name, a Dock icon and a badge like any other app.
    NSString *folder = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent;
    NSTask *helper = [NSTask new];
    helper.executableURL = [NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"Trial Helper.app/Contents/MacOS/trial"]];
    helper.arguments = @[@"--helper"];
    NSPipe *pipe = [NSPipe pipe];
    helper.standardInput = pipe;
    if (![helper launchAndReturnError:nil]) return 0;
    if (!orders) orders = [NSMutableDictionary dictionary];
    orders[@(helper.processIdentifier)] = pipe;
    return helper.processIdentifier;
}

void trial_helper_stop(int32_t pid) {
    [orders[@(pid)].fileHandleForWriting closeFile];
    [orders removeObjectForKey:@(pid)];
}

void trial_say(int32_t pid, const char *line) {
    [orders[@(pid)].fileHandleForWriting writeData:[[@(line) stringByAppendingString:@"\n"] dataUsingEncoding:NSUTF8StringEncoding] error:nil];
}

int32_t trial_start_again(const char *option) {
    static NSMutableArray *tasks;
    if (!tasks) tasks = [NSMutableArray array];
    NSTask *task = [NSTask new];
    task.executableURL = NSBundle.mainBundle.executableURL;
    task.arguments = @[@(option)];
    [tasks addObject:task];
    return [task launchAndReturnError:nil] ? task.processIdentifier : 0;
}

int32_t trial_open_again(const char *option) {
    NSString *folder = NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent;
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.arguments = @[@(option)];
    configuration.createsNewApplicationInstance = YES;
    __block _Atomic int32_t pid = -1;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:[NSURL fileURLWithPath:[folder stringByAppendingPathComponent:@"Trial Helper.app"]]
                                        configuration:configuration
                                    completionHandler:^(NSRunningApplication *opened, NSError *error) {
                                        if (error) NSLog(@"%@", error);
                                        pid = opened.processIdentifier;
                                    }];
    for (int tries = 0; pid == -1 && tries < 1000; tries++) trial_pump(10);
    return pid;
}

void trial_kill(int32_t pid, int32_t signal) {
    if (pid > 1) kill(pid, signal);
}

int32_t trial_guard_of(int32_t pid) {
    int query[] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL};
    size_t size = 0;
    if (sysctl(query, 3, NULL, &size, NULL, 0) != 0) return 0;
    NSMutableData *data = [NSMutableData dataWithLength:size + 64 * sizeof(struct kinfo_proc)];
    size = data.length;
    if (sysctl(query, 3, data.mutableBytes, &size, NULL, 0) != 0) return 0;
    const struct kinfo_proc *all = data.bytes;
    if (pid == 0) pid = getpid();
    for (size_t i = 0; i < size / sizeof *all; i++)
        if (all[i].kp_eproc.e_ppid == pid && all[i].kp_proc.p_stat != SZOMB && strncmp(all[i].kp_proc.p_comm, "contexts-blood-g", 16) == 0)
            return all[i].kp_proc.p_pid;
    return 0;
}

// MARK: The screen

static NSArray<NSDictionary *> *plain_windows(void) {
    NSArray *all = CFBridgingRelease(CGWindowListCopyWindowInfo(
        kCGWindowListOptionOnScreenOnly | kCGWindowListExcludeDesktopElements, kCGNullWindowID));
    NSMutableArray *plain = [NSMutableArray array];
    // A full-screen window has a second one above it, a bar less than 50 points high.
    for (NSDictionary *window in all)
        if ([window[(id)kCGWindowLayer] intValue] == 0 && [window[(id)kCGWindowBounds][@"Height"] doubleValue] >= 50) [plain addObject:window];
    return plain;
}

uint32_t trial_front_window(void) { return [plain_windows().firstObject[(id)kCGWindowNumber] unsignedIntValue]; }

int32_t trial_windows_of(int32_t pid) {
    int32_t count = 0;
    for (NSDictionary *window in plain_windows()) count += [window[(id)kCGWindowOwnerPID] intValue] == pid;
    return count;
}

// MARK: Input

void trial_key(int32_t code, uint64_t flags, int32_t down) {
    CGEventRef event = CGEventCreateKeyboardEvent(NULL, (CGKeyCode)code, down);
    CGEventSetFlags(event, flags);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

uint64_t trial_held(void) { return CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState); }

void trial_scroll(int32_t lines) {
    CGEventRef event = CGEventCreateScrollWheelEvent(NULL, kCGScrollEventUnitLine, 1, lines);
    CGEventPost(kCGHIDEventTap, event);
    CFRelease(event);
}

static int32_t keys, scrolls;

static CGEventRef on_passed(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *context) {
    (void)proxy;
    (void)context;
    if (type == kCGEventKeyDown || type == kCGEventKeyUp) keys++;
    if (type == kCGEventScrollWheel) scrolls++;
    return event;
}

int32_t trial_listen(void) {
    CFMachPortRef tap = CGEventTapCreate(kCGSessionEventTap, kCGTailAppendEventTap, kCGEventTapOptionListenOnly,
                                         CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventKeyUp) | CGEventMaskBit(kCGEventScrollWheel), on_passed, NULL);
    if (!tap) return 0;
    CFRunLoopAddSource(CFRunLoopGetMain(), CFMachPortCreateRunLoopSource(NULL, tap, 0), kCFRunLoopDefaultMode);
    return 1;
}

int32_t trial_passed_keys(void) {
    int32_t count = keys;
    keys = 0;
    return count;
}

int32_t trial_passed_scrolls(void) {
    int32_t count = scrolls;
    scrolls = 0;
    return count;
}

bool trial_hotkey_is_on(int32_t number) { return hotkey_is_on(number); }

static id german(void) {
    NSArray *all = CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)@{(__bridge id)kTISPropertyInputSourceID : @"com.apple.keylayout.German"}, true));
    return all.firstObject;
}

void trial_allow_german(bool on) {
    TISInputSourceRef source = (__bridge TISInputSourceRef)german();
    if (source) on ? TISEnableInputSource(source) : TISDisableInputSource(source);
}

bool trial_types_german(void) {
    TISInputSourceRef now = TISCopyCurrentKeyboardInputSource();
    BOOL is = [(__bridge NSString *)TISGetInputSourceProperty(now, kTISPropertyInputSourceID) isEqual:@"com.apple.keylayout.German"];
    CFRelease(now);
    return is;
}

void trial_tell_permission(void) {
    [NSDistributedNotificationCenter.defaultCenter postNotificationName:@"com.apple.accessibility.api" object:nil userInfo:nil deliverImmediately:YES];
}

void trial_wake(void) {
    [NSWorkspace.sharedWorkspace.notificationCenter postNotificationName:NSWorkspaceDidWakeNotification object:NSWorkspace.sharedWorkspace];
}

// MARK: The helper app

@interface Helper : NSObject <NSApplicationDelegate> {
@public
    NSMutableArray<NSWindow *> *windows;
    NSWindow *sheet;
}
@end

@implementation Helper

- (NSWindow *)make:(NSString *)title {
    CGFloat offset = 100 + 40 * (windows.count % 5);
    NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(offset, offset, 320, 200)
                                                   styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable | NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskResizable
                                                     backing:NSBackingStoreBuffered
                                                       defer:NO];
    window.title = title;
    window.releasedWhenClosed = NO;
    window.collectionBehavior = NSWindowCollectionBehaviorFullScreenPrimary;
    window.tabbingMode = NSWindowTabbingModeDisallowed;
    [windows addObject:window];
    return window;
}

- (NSWindow *)find:(NSString *)title {
    for (NSWindow *window in windows)
        if ([window.title isEqual:title]) return window;
    return nil;
}

// What a click on the Dock icon asks of an app without windows.
- (BOOL)applicationShouldHandleReopen:(NSApplication *)sender hasVisibleWindows:(BOOL)visible {
    (void)sender;
    if (!visible) [[self make:@"Reopened"] makeKeyAndOrderFront:nil];
    return NO;
}

- (void)obey:(NSString *)line {
    NSArray<NSString *> *words = [line componentsSeparatedByString:@" "];
    NSString *what = words[0], *first = words.count > 1 ? words[1] : @"", *second = words.count > 2 ? words[2] : @"";
    NSWindow *window = [self find:first];
    if ([what isEqual:@"open"]) [[self make:first] makeKeyAndOrderFront:nil];
    else if ([what isEqual:@"behind"]) [[self make:first] orderBack:nil];
    else if ([what isEqual:@"everywhere"]) {
        NSWindow *everywhere = [self make:first];
        everywhere.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces;
        [everywhere makeKeyAndOrderFront:nil];
    } else if ([what isEqual:@"flash"]) {
        // Windows that are gone again before anyone had a good look at them.
        for (int i = 0; i < first.intValue; i++) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, i * 60 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                NSWindow *flash = [self make:@"Flash"];
                [flash makeKeyAndOrderFront:nil];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (5 + i * 10) * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                    [flash close];
                    [self->windows removeObject:flash];
                });
            });
        }
    }
    else if ([what isEqual:@"palette"]) {
        NSPanel *panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(500, 100, 200, 200)
                                                    styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskUtilityWindow
                                                      backing:NSBackingStoreBuffered
                                                        defer:NO];
        panel.title = first;
        [panel orderFront:nil];
        [windows addObject:panel];
    } else if ([what isEqual:@"close"]) {
        [window close];
        [windows removeObject:window];
    } else if ([what isEqual:@"keep"]) [window close];
    else if ([what isEqual:@"title"]) window.title = second;
    else if ([what isEqual:@"front"]) [window makeKeyAndOrderFront:nil];
    else if ([what isEqual:@"minimize"]) [window miniaturize:nil];
    else if ([what isEqual:@"restore"]) [window deminiaturize:nil];
    else if ([what isEqual:@"full"]) [window toggleFullScreen:nil];
    else if ([what isEqual:@"tab"]) {
        NSWindow *tab = [self make:second];
        window.tabbingMode = tab.tabbingMode = NSWindowTabbingModePreferred;
        [window addTabbedWindow:tab ordered:NSWindowAbove];
        [tab makeKeyAndOrderFront:nil];
    } else if ([what isEqual:@"merge"]) {
        NSWindow *other = [self find:second];
        window.tabbingMode = other.tabbingMode = NSWindowTabbingModePreferred;
        [window addTabbedWindow:other ordered:NSWindowAbove];
        [other makeKeyAndOrderFront:nil];
    } else if ([what isEqual:@"sheet"]) {
        sheet = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 80) styleMask:NSWindowStyleMaskTitled backing:NSBackingStoreBuffered defer:NO];
        [window beginSheet:sheet completionHandler:nil];
    } else if ([what isEqual:@"unsheet"]) [window endSheet:sheet];
    // Not from here, because no more orders would arrive while it runs.
    else if ([what isEqual:@"modal"]) [NSApp performSelector:@selector(runModalForWindow:) withObject:[self make:first] afterDelay:0];
    else if ([what isEqual:@"unmodal"]) {
        [NSApp stopModal];
        [window close];
        [windows removeObject:window];
    }
    else if ([what isEqual:@"regular"]) [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    else if ([what isEqual:@"accessory"]) [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    else if ([what isEqual:@"badge"]) NSApp.dockTile.badgeLabel = first;
    else if ([what isEqual:@"secure"]) [first isEqual:@"on"] ? EnableSecureEventInput() : DisableSecureEventInput();
    else if ([what isEqual:@"hang"]) sleep((unsigned)first.intValue);
    else if ([what isEqual:@"activate"]) [NSApp activateIgnoringOtherApps:YES];
}

@end

void trial_helper(void) {
    @autoreleasepool {
        NSApplication *app = [NSApplication sharedApplication];
        static Helper *delegate;
        delegate = [Helper new];
        delegate->windows = [NSMutableArray array];
        app.delegate = delegate;
        [app setActivationPolicy:NSApplicationActivationPolicyRegular];
        [NSThread detachNewThreadWithBlock:^{
            char line[256];
            while (fgets(line, sizeof line, stdin)) {
                line[strcspn(line, "\n")] = 0;
                NSString *order = @(line);
                dispatch_async(dispatch_get_main_queue(), ^{ [delegate obey:order]; });
            }
            // The trial is gone.
            exit(0);
        }];
        [app run];
    }
}
