// What macOS says about itself, and the switches for it: its own shortcuts, Dock badges, the permission,
// Secure Input, the keyboard's input source, start at login, and System Settings.
#import "shim_mac.h"
#import <Carbon/Carbon.h>
#import <ServiceManagement/ServiceManagement.h>
#include <crt_externs.h>
#include <poll.h>
#include <spawn.h>
#include <sys/wait.h>
#include "guard/hotkeys.h"

// MARK: macOS's shortcuts, by way of the guard

enum { SHORTCUTS = 5 };
static const int hotkeys[SHORTCUTS] = {
    [ShortcutCode_NextApp] = HOTKEY_NEXT_APP, [ShortcutCode_PreviousApp] = HOTKEY_PREVIOUS_APP, [ShortcutCode_NextWindow] = HOTKEY_NEXT_WINDOW,
    [ShortcutCode_Spotlight] = HOTKEY_SPOTLIGHT, [ShortcutCode_PreviousInputSource] = HOTKEY_PREVIOUS_INPUT_SOURCE,
};

@interface Request : NSObject {
@public
    ShortcutCode shortcut;
    BOOL on;
    Finish finish;
}
@end
@implementation Request
@end

// The process that does the switching, and puts everything back when this one ends. See mac/guard/.
static pid_t guard;
static int to_guard = -1, from_guard = -1;
static dispatch_source_t answers;
// It has put back what an earlier run left, and has the record. Until then it hasn't switched anything.
static BOOL guard_ready;
// For questions that take a while, and don't matter much.
static dispatch_queue_t slow;
static char unread[256];
static size_t unread_size;
static NSMutableArray<Request *> *requests;
// How the guard found each shortcut that it switched, for when it dies and no other can start.
static NSMutableDictionary<NSNumber *, NSNumber *> *found;
static BOOL told_on[SHORTCUTS];

static void tell_shortcut(ShortcutCode shortcut, BOOL always) {
    BOOL on = hotkey_is_on(hotkeys[shortcut]);
    if (!always && on == told_on[shortcut]) return;
    told_on[shortcut] = on;
    report((RawEvent){.kind = EventCode_SystemShortcutChanged, .code = shortcut, .flags = on ? FLAG_ON : 0}, nil, nil, nil);
}

static void close_guard(void) {
    if (!guard) return;
    dispatch_source_cancel(answers);
    answers = nil;
    if (to_guard >= 0) close(to_guard);
    to_guard = from_guard = -1;
    pid_t ended = guard;
    dispatch_async(slow, ^{ waitpid(ended, NULL, 0); });
    guard = 0;
    guard_ready = NO;
    unread_size = 0;
}

static void tell_shortcuts(void) {
    for (ShortcutCode shortcut = 0; shortcut < SHORTCUTS; shortcut++) tell_shortcut(shortcut, NO);
}

static BOOL start_guard(void);
static void give_back(void);

// If the guard is gone, its answers end too, and that ends the request.
static void order(Request *request) { dprintf(to_guard, "%d %d\n", hotkeys[request->shortcut], request->on); }

// The guard ended although this process still runs. The shortcuts must not stay off without it, so another one
// puts back what is on record. One that couldn't even begin won't do better the next time.
static void guard_died(void) {
    BOOL another = guard_ready;
    close_guard();
    if (another && start_guard()) {
        for (Request *request in requests) order(request);
        return;
    }
    for (Request *request in requests) {
        // It may have been switched off already, with no word of how it was.
        if (!request->on && !found[@(request->shortcut)]) found[@(request->shortcut)] = @YES;
        request->finish(OutcomeCode_Refused);
    }
    [requests removeAllObjects];
    for (NSNumber *shortcut in found) hotkey_set(hotkeys[shortcut.intValue], found[shortcut].boolValue);
    [found removeAllObjects];
    tell_shortcuts();
}

// One line of the guard: "ready", or how a shortcut is now and how the guard found it, as "NUMBER STATE FOUND".
static void take_answer(const char *line) {
    if (strcmp(line, "ready") == 0) {
        guard_ready = YES;
        [found removeAllObjects];
        return tell_shortcuts();
    }
    // The guard answers in the order it was asked.
    Request *request = requests.firstObject;
    int number, is_on, was_on;
    if (!request || sscanf(line, "%d %d %d", &number, &is_on, &was_on) != 3) return;
    [requests removeObjectAtIndex:0];
    found[@(request->shortcut)] = @(was_on);
    tell_shortcut(request->shortcut, NO);
    request->finish(!is_on == !request->on ? OutcomeCode_Ok : OutcomeCode_Refused);
    // The permission went while the guard was busy.
    if (!permission_granted() && !is_on && was_on) give_back();
}

static void read_answers(void) {
    ssize_t count = read(from_guard, unread + unread_size, sizeof unread - 1 - unread_size);
    if (count < 0 && errno == EINTR) return;
    if (count <= 0) return guard_died();
    unread_size += (size_t)count;
    unread[unread_size] = 0;
    char *line = unread, *end;
    while ((end = strchr(line, '\n'))) {
        *end = 0;
        take_answer(line);
        line = end + 1;
    }
    unread_size = strlen(line);
    memmove(unread, line, unread_size);
}

static BOOL start_guard(void) {
    if (guard) return YES;
    if (trial_is(TRIAL_NO_GUARD)) return NO;
    NSString *path = [NSBundle.mainBundle.executablePath.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"contexts-blood-guard"];
    int in[2], out[2];
    if (pipe(in) != 0) return NO;
    if (pipe(out) != 0) {
        close(in[0]);
        close(in[1]);
        return NO;
    }
    // No other process may hold the guard's input open, or it wouldn't notice that this one ended.
    for (int i = 0; i < 2; i++) {
        fcntl(in[i], F_SETFD, FD_CLOEXEC);
        fcntl(out[i], F_SETFD, FD_CLOEXEC);
    }
    fcntl(in[1], F_SETNOSIGPIPE, 1);
    posix_spawn_file_actions_t files;
    posix_spawn_file_actions_init(&files);
    posix_spawn_file_actions_adddup2(&files, in[0], STDIN_FILENO);
    posix_spawn_file_actions_adddup2(&files, out[1], STDOUT_FILENO);
    posix_spawnattr_t attributes;
    posix_spawnattr_init(&attributes);
    // A session of its own, so that what ends this process and its group spares the guard.
    posix_spawnattr_setflags(&attributes, POSIX_SPAWN_CLOEXEC_DEFAULT | POSIX_SPAWN_SETSID);
    char *arguments[] = {(char *)path.fileSystemRepresentation, NULL};
    int error = posix_spawn(&guard, path.fileSystemRepresentation, &files, &attributes, arguments, *_NSGetEnviron());
    posix_spawn_file_actions_destroy(&files);
    posix_spawnattr_destroy(&attributes);
    close(in[0]);
    close(out[1]);
    if (error) {
        guard = 0;
        close(in[1]);
        close(out[0]);
        return NO;
    }
    to_guard = in[1];
    from_guard = out[0];
    answers = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, (uintptr_t)from_guard, 0, hub);
    int descriptor = from_guard;
    dispatch_source_set_event_handler(answers, ^{ read_answers(); });
    dispatch_source_set_cancel_handler(answers, ^{ close(descriptor); });
    dispatch_resume(answers);
    return YES;
}

void system_shortcut(ShortcutCode shortcut, BOOL on, Finish finish) {
    if (shortcut >= SHORTCUTS || !hotkeys_work()) return finish(OutcomeCode_Unsupported);
    // Without a guard nothing would put it back, so it stays as it is.
    if (!start_guard()) return finish(OutcomeCode_Unsupported);
    // Without the permission the app can't switch to anything, so macOS has to.
    BOOL was_off = found[@(shortcut)] && !found[@(shortcut)].boolValue;
    if (!on && !was_off && !permission_granted()) return finish(OutcomeCode_Refused);
    Request *request = [Request new];
    request->shortcut = shortcut;
    request->on = on;
    request->finish = finish;
    [requests addObject:request];
    order(request);
}

// Leaves macOS its own shortcuts, as they were found.
static void give_back(void) {
    for (NSNumber *shortcut in found.allKeys) system_shortcut(shortcut.unsignedIntValue, found[shortcut].boolValue, ^(OutcomeCode outcome) { (void)outcome; });
}

// The guard puts the shortcuts back when its input ends, and then ends itself.
static void stop_guard(void) {
    if (!guard) return;
    close(to_guard);
    to_guard = -1;
    char ignored[256];
    struct pollfd end = {.fd = from_guard, .events = POLLIN};
    while (poll(&end, 1, 3000) > 0 && read(from_guard, ignored, sizeof ignored) > 0) {}
    close_guard();
    // Unless it was killed just now.
    for (NSNumber *shortcut in found)
        if (hotkey_is_on(hotkeys[shortcut.intValue]) != found[shortcut].boolValue) hotkey_set(hotkeys[shortcut.intValue], found[shortcut].boolValue);
}

// MARK: Dock badges

// The Dock tells nobody when a badge changes, so while badges are on they are read this often, and at every
// switch between apps. Nothing else in the Mac layer looks at something over and over.
static const NSTimeInterval BADGE_SECONDS = 5;

static BOOL badges_on, badges_reading, badges_due;
static NSMutableDictionary<NSNumber *, NSString *> *badges;

// The rest is only used on this queue: the Dock icons of running apps, by the file name of the app.
static dispatch_queue_t dock;
static NSDictionary<NSString *, id> *icons;
// Which apps those are for. Finding an app's icon means asking every icon. Nil to look again.
static NSSet<NSString *> *icons_for;

static id copy(id element, CFStringRef attribute) {
    CFTypeRef value = NULL;
    return AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, attribute, &value) == kAXErrorSuccess ? CFBridgingRelease(value) : nil;
}

static void find_icons(NSSet<NSString *> *files) {
    NSMutableDictionary *found_icons = [NSMutableDictionary dictionary];
    NSRunningApplication *running = [NSRunningApplication runningApplicationsWithBundleIdentifier:@"com.apple.dock"].firstObject;
    id app = running ? CFBridgingRelease(AXUIElementCreateApplication(running.processIdentifier)) : nil;
    for (id list in app ? copy(app, kAXChildrenAttribute) : nil) {
        for (id item in copy(list, kAXChildrenAttribute)) {
            id url = copy(item, kAXURLAttribute);
            NSString *file = [url isKindOfClass:NSURL.class] ? [url lastPathComponent] : nil;
            if (file && [files containsObject:file]) found_icons[file] = item;
        }
    }
    icons = found_icons;
    // An app that is just starting may not have its icon yet.
    icons_for = found_icons.count == files.count ? files : nil;
}

// The text on each icon that has one.
static NSDictionary<NSString *, NSString *> *read_badges(NSSet<NSString *> *files) {
    if (![icons_for isEqual:files]) find_icons(files);
    NSMutableDictionary *read = [NSMutableDictionary dictionary];
    for (NSString *file in icons) {
        CFTypeRef value = NULL;
        AXError error = AXUIElementCopyAttributeValue((__bridge AXUIElementRef)icons[file], CFSTR("AXStatusLabel"), &value);
        id text = error == kAXErrorSuccess ? CFBridgingRelease(value) : nil;
        if ([text isKindOfClass:NSString.class] && [text length]) read[file] = text;
        // The icon moved or the Dock started again. The next look finds it.
        if (error == kAXErrorInvalidUIElement || error == kAXErrorCannotComplete) icons_for = nil;
    }
    return read;
}

static void badges_look(void) {
    if (!badges_on || badges_reading || !permission_granted()) return;
    badges_reading = YES;
    NSDictionary<NSNumber *, NSString *> *files = apps_files();
    dispatch_async(dock, ^{
        @autoreleasepool {
            NSDictionary *read = read_badges([NSSet setWithArray:files.allValues]);
            on_hub(^{
                badges_reading = NO;
                if (!badges_on) return;
                NSMutableDictionary *now = [NSMutableDictionary dictionary];
                for (NSNumber *pid in files) {
                    now[pid] = read[files[pid]];
                    if (![now[pid] ?: @"" isEqual:badges[pid] ?: @""])
                        report((RawEvent){.kind = EventCode_AppBadge, .id = pid.unsignedLongLongValue}, now[pid], nil, nil);
                }
                badges = now;
            });
        }
    });
}

static void badges_look_later(void) {
    if (badges_due) return;
    badges_due = YES;
    on_hub_after(BADGE_SECONDS, ^{
        badges_due = NO;
        if (!badges_on) return;
        badges_look();
        badges_look_later();
    });
}

void system_badges(BOOL on, Finish finish) {
    badges_on = on;
    if (on) badges_look_later();
    // The core must not go on showing what nobody reads any more.
    for (NSNumber *pid in on ? nil : badges) report((RawEvent){.kind = EventCode_AppBadge, .id = pid.unsignedLongLongValue}, nil, nil, nil);
    if (!on) [badges removeAllObjects];
    badges_look();
    finish(permission_granted() || !on ? OutcomeCode_Ok : OutcomeCode_Refused);
}

void badges_scan(void) {
    for (NSNumber *pid in badges) report((RawEvent){.kind = EventCode_AppBadge, .id = pid.unsignedLongLongValue}, badges[pid], nil, nil);
}

// MARK: The permission

static BOOL granted;
static id permission_observer;

BOOL permission_granted(void) { return granted; }

BOOL permission_now(void) { return trial_is(TRIAL_PERMISSION) || (!trial_is(TRIAL_NO_PERMISSION) && AXIsProcessTrusted()); }

void permission_check(void) {
    BOOL now = permission_now();
    if (now == granted) return;
    granted = now;
    // First, because a watch that may change events blocks them once the permission is gone.
    if (!granted) input_forbidden();
    report((RawEvent){.kind = EventCode_PermissionChanged, .flags = granted ? FLAG_ON : 0}, nil, nil, nil);
    if (granted) apps_permission();
    else give_back();
}

// MARK: Secure Input

static BOOL told_secure, secure_due;
static pid_t told_owner;

static void look_at_secure_input(void) {
    BOOL on = IsSecureEventInputEnabled();
    pid_t owner = 0;
    if (on) {
        NSDictionary *session = CFBridgingRelease(CGSessionCopyCurrentDictionary());
        owner = [session[@"kCGSSessionSecureInputPID"] intValue];
    }
    if (on == told_secure && owner == told_owner) return;
    told_secure = on;
    told_owner = owner;
    // The keyboard watch sees nothing while it is on.
    input_held_again();
    if (owner) apps_introduce(owner);
    report((RawEvent){.kind = EventCode_SecureInputChanged, .id = (uint64_t)owner, .flags = on ? FLAG_ON : 0}, nil, nil, nil);
}

// macOS doesn't announce it. It changes when the keyboard moves to or from a password field, and the app
// may take a moment to say so.
void secure_input_check(void) {
    look_at_secure_input();
    if (secure_due) return;
    secure_due = YES;
    on_hub_after(0.2, ^{
        secure_due = NO;
        look_at_secure_input();
    });
}

// MARK: Start at login

// Asking takes a while, and macOS doesn't announce changes.
static BOOL login_known, login_on;

static void login_read(void) {
    dispatch_async(slow, ^{
        BOOL on = SMAppService.mainAppService.status == SMAppServiceStatusEnabled;
        on_hub(^{
            if (login_known && on == login_on) return;
            login_known = YES;
            login_on = on;
            report((RawEvent){.kind = EventCode_LoginItemChanged, .flags = on ? FLAG_ON : 0}, nil, nil, nil);
        });
    });
}

void system_login_item(BOOL on, Finish finish) {
    dispatch_async(slow, ^{
        SMAppService *app = SMAppService.mainAppService;
        // Only an app in a bundle can be a login item.
        if (!NSBundle.mainBundle.bundleIdentifier) return finish(OutcomeCode_Unsupported);
        if (on) [app registerAndReturnError:nil];
        else [app unregisterAndReturnError:nil];
        // Registering can succeed and still wait for the user's approval in System Settings.
        BOOL (^done)(void) = ^{ return (BOOL)((app.status == SMAppServiceStatusEnabled) == on); };
        for (int tries = 0; tries < 10 && !done(); tries++) usleep(50000);
        login_read();
        finish(done() ? OutcomeCode_Ok : OutcomeCode_Refused);
    });
}

// MARK: The input source

// The one to go back to. macOS takes a moment to switch, and then an older switch can win over a newer one, so
// going back is looked at again before this is forgotten. The input source calls only work on the main thread, and
// so does this.
static id input_source_before, input_source_used;
// Counts the switches, so that a look is only about the last one.
static uint32_t input_source_switch;

void system_input_source_back(void) {
    for (int looks = 0; looks < 8 && NSThread.isMainThread && input_source_before; looks++) {
        id now = CFBridgingRelease(TISCopyCurrentKeyboardInputSource());
        if (looks == 0 || ![now isEqual:input_source_before]) TISSelectInputSource((__bridge TISInputSourceRef)input_source_before);
        CFRunLoopRunInMode(kCFRunLoopDefaultMode, 0.03, false);
    }
    input_source_before = nil;
    input_source_switch++;
}

void system_input_source(NSString *identifier, Finish finish) {
    on_main(^{
        id wanted = nil;
        if (identifier.length) {
            NSArray *sources = CFBridgingRelease(TISCreateInputSourceList((__bridge CFDictionaryRef)@{(__bridge id)kTISPropertyInputSourceID : identifier}, false));
            wanted = sources.firstObject;
            if (!wanted) return finish(OutcomeCode_Unsupported);
            if (!input_source_before) input_source_before = CFBridgingRelease(TISCopyCurrentKeyboardInputSource());
            input_source_used = wanted;
        } else {
            wanted = input_source_before;
            if (!wanted) return finish(OutcomeCode_Ok);
        }
        uint32_t mine = ++input_source_switch;
        finish(TISSelectInputSource((__bridge TISInputSourceRef)wanted) == noErr ? OutcomeCode_Ok : OutcomeCode_Refused);
        if (identifier.length) return;
        on_hub_after(0.2, ^{
            on_main(^{
                if (input_source_switch != mine) return;
                // Anything else is a choice of the user or of macOS.
                id now = CFBridgingRelease(TISCopyCurrentKeyboardInputSource());
                if ([now isEqual:input_source_used]) TISSelectInputSource((__bridge TISInputSourceRef)wanted);
                input_source_before = nil;
            });
        });
    });
}

// MARK: System Settings

void system_open_settings(PageCode page, Finish finish) {
    NSString *address = page == PageCode_Permission ? @"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
                                                    : @"x-apple.systempreferences:com.apple.Keyboard-Settings.extension?Shortcuts";
    finish([NSWorkspace.sharedWorkspace openURL:[NSURL URLWithString:address]] ? OutcomeCode_Ok : OutcomeCode_Refused);
}

// MARK: Starting, stopping and scans

void system_start(void) {
    requests = [NSMutableArray array];
    found = [NSMutableDictionary dictionary];
    badges = [NSMutableDictionary dictionary];
    badges_on = badges_reading = badges_due = secure_due = told_secure = login_known = NO;
    told_owner = 0;
    dock = dispatch_queue_create("contexts-blood.dock", DISPATCH_QUEUE_SERIAL);
    slow = dispatch_queue_create("contexts-blood.slow", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_UTILITY, 0));
    granted = permission_now();
    // Undocumented, but the only word that the list of allowed apps changed. The answer follows a little later.
    permission_observer = [NSDistributedNotificationCenter.defaultCenter addObserverForName:@"com.apple.accessibility.api" object:nil queue:nil usingBlock:^(NSNotification *note) {
        (void)note;
        for (NSNumber *delay in @[@0, @0.2, @1, @3]) on_hub_after(delay.doubleValue, ^{ permission_check(); });
    }];
    login_read();
    // If the last run and its guard were both killed, the new guard puts back what they left behind.
    start_guard();
}

void system_stop(void) {
    [NSDistributedNotificationCenter.defaultCenter removeObserver:permission_observer];
    permission_observer = nil;
    stop_guard();
}

void system_look(void) {
    permission_check();
    secure_input_check();
    badges_look();
    // The user may have been in System Settings.
    if (hotkeys_work()) tell_shortcuts();
}

void system_scan(void) {
    report((RawEvent){.kind = EventCode_PermissionChanged, .flags = granted ? FLAG_ON : 0}, nil, nil, nil);
    if (told_owner) apps_introduce(told_owner);
    report((RawEvent){.kind = EventCode_SecureInputChanged, .id = (uint64_t)told_owner, .flags = told_secure ? FLAG_ON : 0}, nil, nil, nil);
    for (ShortcutCode shortcut = 0; hotkeys_work() && shortcut < SHORTCUTS; shortcut++) tell_shortcut(shortcut, YES);
    if (login_known) report((RawEvent){.kind = EventCode_LoginItemChanged, .flags = login_on ? FLAG_ON : 0}, nil, nil, nil);
    // Changed in System Settings since, maybe.
    login_read();
}
