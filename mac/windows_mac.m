// Running apps and their windows, through Accessibility: listing them, hearing about changes, and acting on
// them.
//
// Every question to another app can take as long as that app likes, up to a time limit. So each app has a
// queue of its own for them, and what comes back is put together on the hub.
//
// The shapes of the private calls come from yabai (MIT licence) and from docs/probe.md.
#import "shim_mac.h"

// How long one question to an app may take.
static const float ANSWER_SECONDS = 1;
// How long to look for an app's windows on other Spaces, once for each window.
static const NSTimeInterval SEARCH_SECONDS = 0.4;
// An app that doesn't answer is asked again, more and more slowly.
static const NSTimeInterval FIRST_RETRY_SECONDS = 0.1, LAST_RETRY_SECONDS = 8;
enum { MOST_RETRIES = 10 };
// After that, one that hangs is only asked this often.
static const NSTimeInterval HANGING_RETRY_SECONDS = 60;
// How long macOS may take to move a window.
static const NSTimeInterval DOUBT_SECONDS = 1;

@implementation Window
@end

@interface App : NSObject {
@public
    pid_t pid;
    NSRunningApplication *running;
    dispatch_queue_t queue;
    id element;
    // Only used on the app's queue. Set once the app reports its changes.
    id observer;
    // The rest is for the hub.
    BOOL gone, hidden, stalled;
    // It is being read, and has to be read again after that.
    BOOL reading, again;
    int failures;
    NSMutableArray<dispatch_group_t> *waiting, *served;
    NSMutableDictionary<NSNumber *, Window *> *windows;
    // Windows on other Spaces that a search didn't find. They turn up when their Space shows.
    NSMutableSet<NSNumber *> *not_found;
    // Windows that closed while the app was being read, so that the reading doesn't bring them back.
    NSMutableSet<NSNumber *> *buried;
    CGWindowID focused;
    NSArray *told;
    // Count the retries set and the moves heard of, so that only the newest one leads to something.
    uint32_t retries, moves;
}
@end
@implementation App
@end

typedef enum { ANSWERED, FAILED, TIMED_OUT, FORBIDDEN } Answer;

// What one look at an app found.
@interface Reading : NSObject {
@public
    Answer answer;
    NSMutableArray<Window *> *listed;
    // Known windows that the app doesn't list now: those that still exist, those that still exist but no longer
    // look like windows to list, and those that are gone.
    NSMutableArray<Window *> *unlisted;
    NSMutableArray<NSNumber *> *changed, *closed, *not_found;
    // Those of `listed` that only the search found.
    NSMutableSet<NSNumber *> *searched;
    CGWindowID focused;
}
@end
@implementation Reading
@end

static NSMutableDictionary<NSNumber *, App *> *apps;
// Apps whose kind can still change, such as one that gets a Dock icon later.
static NSMutableDictionary<NSNumber *, NSRunningApplication *> *watched;
static pid_t front;
// When that changed, or rather when word of it came.
static NSTimeInterval front_since;
static CGWindowID told_focus;
// For raising and the other actions, which must not wait behind a slow app.
static dispatch_queue_t actions;
static uint32_t last_raise;
// What that raise is for.
static CGWindowID raised_window;
static pid_t raised_app;

// MARK: Asking an app

static id copy(id element, CFStringRef attribute, AXError *error) {
    CFTypeRef value = NULL;
    AXError result = AXUIElementCopyAttributeValue((__bridge AXUIElementRef)element, attribute, &value);
    if (error) *error = result;
    return result == kAXErrorSuccess ? CFBridgingRelease(value) : nil;
}

static AXError set(id element, CFStringRef attribute, BOOL on) {
    return AXUIElementSetAttributeValue((__bridge AXUIElementRef)element, attribute, on ? kCFBooleanTrue : kCFBooleanFalse);
}

static CGWindowID number_of(id element) {
    PRIVATE_CALL(AXError, _AXUIElementGetWindow, AXUIElementRef, CGWindowID *);
    CGWindowID number = 0;
    if (!element || !_AXUIElementGetWindow || _AXUIElementGetWindow((__bridge AXUIElementRef)element, &number) != kAXErrorSuccess) return 0;
    return number;
}

// The app's window that has the keyboard. When a sheet in it has, that is the window under the sheet.
static id focused_window(id app, AXError *error) {
    id element = copy(app, kAXFocusedWindowAttribute, error);
    for (int up = 0; up < 3 && element && ![copy(element, kAXRoleAttribute, NULL) isEqual:(id)kAXWindowRole]; up++) element = copy(element, kAXParentAttribute, NULL);
    return element;
}

// Returns nil when this isn't a window to list, or with an error.
static Window *look_at(id element, AXError *error) {
    NSArray *names = @[(id)kAXRoleAttribute, (id)kAXSubroleAttribute, (id)kAXTitleAttribute, (id)kAXMinimizedAttribute, @"AXFullScreen"];
    CFArrayRef copied = NULL;
    *error = AXUIElementCopyMultipleAttributeValues((__bridge AXUIElementRef)element, (__bridge CFArrayRef)names, 0, &copied);
    if (*error != kAXErrorSuccess) return nil;
    NSArray *values = CFBridgingRelease(copied);
    if (values.count != names.count) return nil;
    BOOL (^yes)(id) = ^(id value) { return (BOOL)([value isKindOfClass:NSNumber.class] && [value boolValue]); };
    BOOL plain = [values[1] isEqual:(id)kAXStandardWindowSubrole] || [values[1] isEqual:(id)kAXDialogSubrole];
    BOOL fullscreen = yes(values[4]);
    // Palettes, tooltips and the like are windows too.
    if (![values[0] isEqual:(id)kAXWindowRole] || !(plain || fullscreen)) return nil;
    Window *window = [Window new];
    window->number = number_of(element);
    window->element = element;
    window->title = [values[2] isKindOfClass:NSString.class] ? values[2] : @"";
    window->minimized = yes(values[3]);
    window->fullscreen = fullscreen;
    return window->number ? window : nil;
}

// The app's own list leaves out windows on Spaces that aren't showing. Each element of an app has a number,
// so this tries the numbers from 0 up.
static void search(App *app, NSMutableSet<NSNumber *> *wanted, Reading *reading) {
    PRIVATE_CALL(AXUIElementRef, _AXUIElementCreateWithRemoteToken, CFDataRef);
    NSTimeInterval end = uptime() + SEARCH_SECONDS;
    if (trial_is(TRIAL_FIND_NOTHING)) end = 0;
    for (uint64_t number = 0; _AXUIElementCreateWithRemoteToken && wanted.count && uptime() < end; number++) {
        struct __attribute__((packed)) { int32_t pid, zero; uint32_t magic; uint64_t element; } token = {app->pid, 0, 0x636f636f, number};
        id element = CFBridgingRelease(_AXUIElementCreateWithRemoteToken((__bridge CFDataRef)[NSData dataWithBytes:&token length:sizeof token]));
        if (!element) continue;
        AXError error;
        if (![copy(element, kAXRoleAttribute, &error) isEqual:(id)kAXWindowRole]) {
            // The app is too busy, so this says nothing about the windows. The next look searches again.
            if (error == kAXErrorCannotComplete) return;
            continue;
        }
        Window *window = look_at(element, &error);
        if (!window || ![wanted containsObject:@(window->number)]) continue;
        [wanted removeObject:@(window->number)];
        [reading->listed addObject:window];
        [reading->searched addObject:@(window->number)];
    }
    [reading->not_found addObjectsFromArray:wanted.allObjects];
}

static void hear(pid_t pid, CGWindowID number, NSString *what);
static void tell_focus(void);

static void heard(AXObserverRef observer, AXUIElementRef element, CFStringRef name, void *number) {
    (void)observer;
    pid_t pid = 0;
    AXUIElementGetPid(element, &pid);
    NSString *what = (__bridge NSString *)name;
    on_hub(^{ hear(pid, (CGWindowID)(uintptr_t)number, what); });
}

// The run loop that delivers the apps' reports. They only pass through it on their way to the hub.
static CFRunLoopRef reports_loop(void) {
    static CFRunLoopRef loop;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dispatch_semaphore_t started = dispatch_semaphore_create(0);
        NSThread *thread = [[NSThread alloc] initWithBlock:^{
            loop = (CFRunLoopRef)CFRetain(CFRunLoopGetCurrent());
            // A run loop with nothing to wait for would end.
            [NSRunLoop.currentRunLoop addPort:[NSMachPort port] forMode:NSDefaultRunLoopMode];
            dispatch_semaphore_signal(started);
            for (;;) @autoreleasepool { CFRunLoopRunInMode(kCFRunLoopDefaultMode, 1e10, false); }
        }];
        thread.name = @"contexts-blood.reports";
        thread.qualityOfService = NSQualityOfServiceUserInteractive;
        [thread start];
        dispatch_semaphore_wait(started, DISPATCH_TIME_FOREVER);
    });
    return loop;
}

static AXError subscribe(id observer, id element, CGWindowID number, NSArray<NSString *> *names) {
    for (NSString *name in names) {
        AXError error = AXObserverAddNotification((__bridge AXObserverRef)observer, (__bridge AXUIElementRef)element, (__bridge CFStringRef)name, (void *)(uintptr_t)number);
        // Not every app has every report.
        if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled || error == kAXErrorInvalidUIElement) return error;
    }
    return kAXErrorSuccess;
}

static AXError observe_app(App *app) {
    if (app->observer) return kAXErrorSuccess;
    AXObserverRef created = NULL;
    AXError error = AXObserverCreate(app->pid, heard, &created);
    if (error != kAXErrorSuccess) return error;
    id observer = CFBridgingRelease(created);
    error = subscribe(observer, app->element, 0, @[(id)kAXWindowCreatedNotification, (id)kAXFocusedWindowChangedNotification,
                                                   (id)kAXMainWindowChangedNotification, (id)kAXFocusedUIElementChangedNotification]);
    if (error != kAXErrorSuccess) return error;
    CFRunLoopAddSource(reports_loop(), AXObserverGetRunLoopSource((__bridge AXObserverRef)observer), kCFRunLoopDefaultMode);
    app->observer = observer;
    return kAXErrorSuccess;
}

static void unobserve_app(App *app) {
    if (app->observer) CFRunLoopRemoveSource(reports_loop(), AXObserverGetRunLoopSource((__bridge AXObserverRef)app->observer), kCFRunLoopDefaultMode);
    app->observer = nil;
}

// On the app's queue. `known` are the elements of the windows that the core has, and `wanted` the windows on other
// Spaces to search for.
static Reading *read_app(App *app, NSDictionary<NSNumber *, id> *known, NSMutableSet<NSNumber *> *wanted) {
    Reading *reading = [Reading new];
    reading->listed = [NSMutableArray array];
    reading->unlisted = [NSMutableArray array];
    reading->changed = [NSMutableArray array];
    reading->closed = [NSMutableArray array];
    reading->not_found = [NSMutableArray array];
    reading->searched = [NSMutableSet set];
    __block NSTimeInterval start = uptime();
    Reading *(^failed)(AXError) = ^(AXError error) {
        if (error == kAXErrorAPIDisabled) reading->answer = FORBIDDEN;
        // An app that is still starting fails at once. One that hangs takes all the time there is.
        else reading->answer = uptime() - start > ANSWER_SECONDS * 0.9 ? TIMED_OUT : FAILED;
        return reading;
    };

    AXError error = observe_app(app);
    if (error != kAXErrorSuccess) return failed(error);
    NSArray *elements = copy(app->element, kAXWindowsAttribute, &error);
    if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled) return failed(error);

    NSMutableSet<NSNumber *> *seen = [NSMutableSet set];
    for (id element in elements) {
        Window *window = look_at(element, &error);
        if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled) return failed(error);
        if (!window || [seen containsObject:@(window->number)]) continue;
        [seen addObject:@(window->number)];
        [reading->listed addObject:window];
    }
    for (NSNumber *number in known) {
        if ([seen containsObject:number]) continue;
        Window *window = look_at(known[number], &error);
        if (error == kAXErrorCannotComplete || error == kAXErrorAPIDisabled) return failed(error);
        if (window && window->number == number.unsignedIntValue) [reading->unlisted addObject:window];
        else [error == kAXErrorInvalidUIElement ? reading->closed : reading->changed addObject:number];
    }
    // This doesn't wait for the search, which takes a while.
    reading->focused = number_of(focused_window(app->element, &error));
    if (error == kAXErrorCannotComplete) return failed(error);
    [wanted minusSet:seen];
    if (wanted.count) {
        CGWindowID focused = reading->focused;
        on_hub(^{
            if (app->gone || app->again) return;
            app->focused = focused;
            tell_focus();
        });
        search(app, wanted, reading);
        start = uptime();
    }

    for (Window *window in [reading->listed copy]) {
        if (known[@(window->number)]) continue;
        error = subscribe(app->observer, window->element, window->number,
                          @[(id)kAXUIElementDestroyedNotification, (id)kAXTitleChangedNotification, (id)kAXWindowMiniaturizedNotification,
                            (id)kAXWindowDeminiaturizedNotification, (id)kAXWindowResizedNotification, (id)kAXWindowMovedNotification]);
        // It closed since, and nothing would report that any more.
        if (error == kAXErrorInvalidUIElement) [reading->listed removeObject:window];
        else if (error != kAXErrorSuccess) return failed(error);
    }
    reading->answer = ANSWERED;
    return reading;
}

// MARK: Telling the core

static void tell_app(App *app) {
    NSString *name = app->running.localizedName ?: app->running.executableURL.lastPathComponent ?: @"";
    BOOL background = app->running.activationPolicy != NSApplicationActivationPolicyRegular;
    NSArray *now = @[name, app->running.bundleIdentifier ?: @"", app->running.bundleURL.path ?: @"", @(app->hidden), @(background)];
    if ([now isEqualToArray:app->told]) return;
    app->told = now;
    report((RawEvent){.kind = EventCode_AppUpdated, .id = (uint64_t)app->pid, .flags = (app->hidden ? FLAG_HIDDEN : 0) | (background ? FLAG_BACKGROUND : 0)},
           now[0], now[1], now[2]);
}

static void tell_window(App *app, Window *window) {
    RawEvent now = {.kind = EventCode_WindowUpdated, .id = window->number, .owner = app->pid, .space = window->space, .display = window->display,
                    .flags = (window->minimized ? FLAG_MINIMIZED : 0) | (window->fullscreen ? FLAG_FULLSCREEN : 0) | (window->everywhere ? FLAG_EVERY_SPACE : 0)};
    if (memcmp(&now, &window->told, sizeof now) == 0 && [window->title isEqual:window->told_title]) return;
    window->told = now;
    window->told_title = window->title;
    // A minimized window doesn't have the keyboard, so when it does again, the core has to hear it.
    if (window->minimized && told_focus == window->number) told_focus = 0;
    report(now, window->title, nil, nil);
}

static void tell_focus(void) {
    App *app = apps[@(front)];
    if (!app || !app->focused || app->focused == told_focus || !app->windows[@(app->focused)]) return;
    told_focus = app->focused;
    report((RawEvent){.kind = EventCode_WindowFocused, .id = told_focus}, nil, nil, nil);
}

static void close_known(App *app, NSNumber *number) {
    if (!app->windows[number]) return;
    [app->windows removeObjectForKey:number];
    if (told_focus == number.unsignedIntValue) told_focus = 0;
    report((RawEvent){.kind = EventCode_WindowClosed, .id = number.unsignedLongLongValue}, nil, nil, nil);
}

// MARK: Keeping the list

static void refresh(App *app, dispatch_group_t group);

// Takes over what a look found. That a window exists doesn't mean that its app still lists it. A window that the core doesn't know yet becomes known.
static void take(App *app, NSArray<Window *> *looks) {
    NSMutableArray<Window *> *taken = [NSMutableArray array];
    for (Window *look in looks) {
        Window *window = app->windows[@(look->number)];
        if (!window) app->windows[@(look->number)] = window = look;
        window->element = look->element;
        window->title = look->title;
        window->minimized = look->minimized;
        window->fullscreen = look->fullscreen;
        [app->not_found removeObject:@(look->number)];
        [taken addObject:window];
    }
    spaces_place(taken);
    for (Window *window in taken) {
        // A Space may have opened or closed with it, also one that doesn't show.
        if (window->told.id && (window->told.space != window->space || !window->fullscreen != !(window->told.flags & FLAG_FULLSCREEN))) spaces_refresh_later();
        tell_window(app, window);
    }
}

static void stall(App *app, BOOL stalled) {
    if (app->stalled == stalled) return;
    app->stalled = stalled;
    report((RawEvent){.kind = EventCode_AppStalled, .id = (uint64_t)app->pid, .flags = stalled ? FLAG_ON : 0}, nil, nil, nil);
}

// These windows still exist, but the app doesn't list them now. Either another Mac tab took the window's place,
// or the app closed it and kept it for later, or macOS is moving it, as on its way to full screen. Only the last
// one comes back.
static void doubt(App *app, NSArray<NSNumber *> *numbers, NSSet<NSNumber *> *spaces_of_newcomers) {
    NSTimeInterval now = uptime();
    for (NSNumber *number in numbers) {
        Window *window = app->windows[number];
        if (!window) continue;
        if ([spaces_of_newcomers containsObject:@(window->space)] || (window->doubted && now - window->doubted >= DOUBT_SECONDS)) {
            close_known(app, number);
        } else if (!window->doubted) {
            window->doubted = now;
            on_hub_after(DOUBT_SECONDS + 0.05, ^{
                if (window->doubted) refresh(app, nil);
            });
        }
    }
}

static void apply(App *app, Reading *reading) {
    switch (reading->answer) {
    case ANSWERED: {
        app->failures = 0;
        stall(app, NO);
        tell_app(app);
        NSMutableArray<Window *> *newcomers = [NSMutableArray array];
        for (Window *window in [reading->listed copy]) {
            NSNumber *number = @(window->number);
            if ([app->buried containsObject:number]) [reading->listed removeObject:window];
            else if ([reading->searched containsObject:number]) {
                if (!spaces_tab_behind(window, app->hidden)) continue;
                [reading->listed removeObject:window];
                [reading->not_found addObject:number];
            } else if (!app->windows[number]) [newcomers addObject:window];
        }
        take(app, reading->listed);
        for (Window *window in reading->listed) app->windows[@(window->number)]->doubted = 0;
        NSMutableSet<NSNumber *> *spaces_of_newcomers = [NSMutableSet set];
        for (Window *window in newcomers)
            if (window->space) [spaces_of_newcomers addObject:@(window->space)];
        for (NSNumber *number in reading->closed) close_known(app, number);
        // A window that is hidden, minimized or on another Space may be missing from the app's list.
        NSMutableArray *hidden = [NSMutableArray array], *doubtful = reading->changed;
        for (Window *window in reading->unlisted) {
            Window *known = app->windows[@(window->number)];
            if (!known) continue;
            spaces_place(@[known]);
            if (window->minimized || app->hidden || spaces_hide(known)) [hidden addObject:window];
            else [doubtful addObject:@(window->number)];
        }
        take(app, hidden);
        for (Window *window in hidden) app->windows[@(window->number)]->doubted = 0;
        doubt(app, doubtful, spaces_of_newcomers);
        [app->not_found addObjectsFromArray:reading->not_found];
        // Something happened since this reading started, so its focus may be an old one.
        if (!app->again) {
            app->focused = reading->focused;
            tell_focus();
        }
        break;
    }
    case FORBIDDEN:
        permission_check();
        break;
    case TIMED_OUT:
        stall(app, YES);
        __attribute__((fallthrough));
    case FAILED:
        app->failures++;
        // Some background programs never answer. One that hangs may come back.
        if (app->failures > MOST_RETRIES && !app->stalled) break;
        uint32_t retry = ++app->retries;
        on_hub_after(MIN(FIRST_RETRY_SECONDS * (1 << MIN(app->failures - 1, 10)), app->failures > MOST_RETRIES ? HANGING_RETRY_SECONDS : LAST_RETRY_SECONDS), ^{
            if (retry == app->retries) refresh(app, nil);
        });
        break;
    }
}

static void leave_all(NSMutableArray<dispatch_group_t> *groups) {
    for (dispatch_group_t each in groups) dispatch_group_leave(each);
    [groups removeAllObjects];
}

// Reads the app's windows on its own queue. With a group, stays in it until a reading that started after this.
static void refresh(App *app, dispatch_group_t group) {
    if (app->gone || !permission_granted()) return leave_all(app->waiting);
    if (group) {
        dispatch_group_enter(group);
        [app->waiting addObject:group];
    }
    if (app->reading) {
        app->again = YES;
        return;
    }
    app->reading = YES;
    app->again = NO;
    app->served = app->waiting;
    app->waiting = [NSMutableArray array];
    [app->buried removeAllObjects];
    NSMutableDictionary<NSNumber *, id> *known = [NSMutableDictionary dictionary];
    for (NSNumber *number in app->windows) known[number] = app->windows[number]->element;
    NSMutableSet *wanted = [spaces_hidden_windows(app->pid) mutableCopy];
    [wanted minusSet:[NSSet setWithArray:known.allKeys]];
    [wanted minusSet:app->not_found];
    dispatch_async(app->queue, ^{
        @autoreleasepool {
            Reading *reading = read_app(app, known, wanted);
            on_hub(^{
                app->reading = NO;
                if (!app->gone) apply(app, reading);
                leave_all(app->served);
                if (app->again) refresh(app, nil);
            });
        }
    });
}

// Looks at one window again after a moment, once for all the reports that come until then.
static void look_soon(App *app, Window *window) {
    if (!window || window->due) return;
    window->due = YES;
    on_hub_after(0.05, ^{
        window->due = NO;
        id element = window->element;
        dispatch_async(app->queue, ^{
            @autoreleasepool {
                AXError error;
                Window *look = look_at(element, &error);
                on_hub(^{
                    if (app->gone || app->windows[@(window->number)] != window) return;
                    if (look && look->number == window->number) take(app, @[look]);
                    else refresh(app, nil);
                });
            }
        });
    });
}

static void hear(pid_t pid, CGWindowID number, NSString *what) {
    App *app = apps[@(pid)];
    if (!app) return;
    if ([what isEqual:(id)kAXFocusedUIElementChangedNotification]) {
        // A password field may have the keyboard now.
        if (pid == front) secure_input_check();
        return;
    }
    // NULL for a window that the core no longer has, such as a Mac tab behind another.
    Window *window = app->windows[@(number)];
    if ([what isEqual:(id)kAXUIElementDestroyedNotification]) {
        close_known(app, @(number));
        if (app->reading) {
            [app->buried addObject:@(number)];
            app->again = YES;
        }
    } else if ([what isEqual:(id)kAXTitleChangedNotification]) look_soon(app, window);
    else if ([what isEqual:(id)kAXWindowMovedNotification] || [what isEqual:(id)kAXWindowResizedNotification]) {
        // These come for every step while a window is dragged, so this waits for the last one. It may also have become
        // a Mac tab of another window, and that isn't reported in any other way.
        uint32_t move = ++app->moves;
        on_hub_after(0.2, ^{
            if (move == app->moves) refresh(app, nil);
        });
    }
    else refresh(app, nil);
}

// MARK: Which apps run

// Hears when apps start, end, or change their kind. macOS announces some of them no other way.
@interface AppsWatcher : NSObject
@end
@implementation AppsWatcher
- (void)observeValueForKeyPath:(NSString *)path ofObject:(id)object change:(NSDictionary *)change context:(void *)context {
    (void)path; (void)object; (void)change; (void)context;
    on_hub(^{ apps_changed(); });
}
@end
static AppsWatcher *watcher;

static BOOL listable(NSRunningApplication *running) {
    return running.processIdentifier > 0 && running.processIdentifier != getpid() && !running.terminated &&
           running.activationPolicy != NSApplicationActivationPolicyProhibited;
}

static App *add_app(NSRunningApplication *running) {
    App *app = [App new];
    app->pid = running.processIdentifier;
    app->running = running;
    app->queue = dispatch_queue_create("contexts-blood.app", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INITIATED, 0));
    app->element = CFBridgingRelease(AXUIElementCreateApplication(app->pid));
    app->hidden = running.hidden;
    app->waiting = [NSMutableArray array];
    app->windows = [NSMutableDictionary dictionary];
    app->not_found = [NSMutableSet set];
    app->buried = [NSMutableSet set];
    apps[@(app->pid)] = app;
    tell_app(app);
    // It may have come to the front before it was known, and then the core couldn't take that in.
    if (app->pid == front) report((RawEvent){.kind = EventCode_AppFocused, .id = (uint64_t)front}, nil, nil, nil);
    return app;
}

static void remove_app(App *app) {
    app->gone = YES;
    leave_all(app->waiting);
    for (NSNumber *number in app->windows.allKeys) close_known(app, number);
    [apps removeObjectForKey:@(app->pid)];
    dispatch_async(app->queue, ^{ unobserve_app(app); });
    report((RawEvent){.kind = EventCode_AppClosed, .id = (uint64_t)app->pid}, nil, nil, nil);
}

void apps_changed(void) {
    NSMutableDictionary<NSNumber *, NSRunningApplication *> *now = [NSMutableDictionary dictionary];
    for (NSRunningApplication *running in NSWorkspace.sharedWorkspace.runningApplications) now[@(running.processIdentifier)] = running;
    for (NSNumber *pid in watched.allKeys) {
        if ([now[pid] isEqual:watched[pid]]) continue;
        [watched[pid] removeObserver:watcher forKeyPath:@"activationPolicy"];
        [watched removeObjectForKey:pid];
    }
    for (NSNumber *pid in now) {
        if (watched[pid]) continue;
        watched[pid] = now[pid];
        [now[pid] addObserver:watcher forKeyPath:@"activationPolicy" options:0 context:NULL];
    }
    for (App *app in apps.allValues)
        if (![now[@(app->pid)] isEqual:app->running] || !listable(app->running)) remove_app(app);
    for (NSNumber *pid in now) {
        if (apps[pid]) tell_app(apps[pid]);
        else if (listable(now[pid])) refresh(add_app(now[pid]), nil);
    }
    // A password field goes with its app.
    secure_input_check();
}

void apps_start(void) {
    // Without this a question to an app that hangs takes six seconds.
    AXUIElementRef everything = AXUIElementCreateSystemWide();
    AXUIElementSetMessagingTimeout(everything, ANSWER_SECONDS);
    CFRelease(everything);
    actions = dispatch_queue_create("contexts-blood.actions", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_CONCURRENT, QOS_CLASS_USER_INTERACTIVE, 0));
    apps = [NSMutableDictionary dictionary];
    watched = [NSMutableDictionary dictionary];
    watcher = [AppsWatcher new];
    told_focus = 0;
    front_since = 0;
    front = NSWorkspace.sharedWorkspace.frontmostApplication.processIdentifier;
    [NSWorkspace.sharedWorkspace addObserver:watcher forKeyPath:@"runningApplications" options:0 context:NULL];
    apps_changed();
}

void apps_stop(void) {
    [NSWorkspace.sharedWorkspace removeObserver:watcher forKeyPath:@"runningApplications"];
    for (NSRunningApplication *running in watched.allValues) [running removeObserver:watcher forKeyPath:@"activationPolicy"];
    for (App *app in apps.allValues) {
        app->gone = YES;
        leave_all(app->waiting);
        leave_all(app->served);
        dispatch_async(app->queue, ^{ unobserve_app(app); });
    }
    // A raise that is under way stops trying.
    __atomic_add_fetch(&last_raise, 1, __ATOMIC_ACQ_REL);
    apps = nil;
    watched = nil;
}

void apps_refresh(dispatch_group_t group) {
    for (App *app in apps.allValues) refresh(app, group);
}

void apps_activated(pid_t pid) {
    front = pid;
    front_since = uptime();
    told_focus = 0;
    report((RawEvent){.kind = EventCode_AppFocused, .id = (uint64_t)pid}, nil, nil, nil);
    App *app = apps[@(pid)];
    if (!app) return;
    app->failures = 0;
    // The keyboard may have moved within the app since the last look, so what it told then doesn't count.
    app->focused = 0;
    refresh(app, nil);
}

void apps_hidden(pid_t pid, BOOL hidden) {
    App *app = apps[@(pid)];
    if (!app) return;
    app->hidden = hidden;
    tell_app(app);
    refresh(app, nil);
}

// Front first.
static NSArray<NSDictionary *> *screen_windows(CGWindowListOption which) {
    return CFBridgingRelease(CGWindowListCopyWindowInfo(which | kCGWindowListExcludeDesktopElements, kCGNullWindowID)) ?: @[];
}

void apps_moved(void) {
    // Apps with a window on the screen that the core doesn't have, such as one that opened out of sight.
    NSMutableSet<NSNumber *> *strangers = [NSMutableSet set];
    for (NSDictionary *window in screen_windows(kCGWindowListOptionOnScreenOnly)) {
        App *app = apps[window[(id)kCGWindowOwnerPID]];
        if (app && [window[(id)kCGWindowLayer] intValue] == 0 && !app->windows[window[(id)kCGWindowNumber]]) [strangers addObject:@(app->pid)];
    }
    for (App *app in apps.allValues) {
        spaces_place(app->windows.allValues);
        for (Window *window in app->windows.allValues) tell_window(app, window);
        NSSet *hidden = spaces_hidden_windows(app->pid);
        if (app->not_found.count) [app->not_found intersectSet:spaces_existing(app->not_found)];
        NSMutableSet *unknown = [hidden mutableCopy];
        [unknown minusSet:[NSSet setWithArray:app->windows.allKeys]];
        [unknown minusSet:app->not_found];
        if (app->pid == front || unknown.count || [strangers containsObject:@(app->pid)]) refresh(app, nil);
    }
}

void apps_permission(void) {
    for (App *app in apps.allValues) {
        app->failures = 0;
        refresh(app, nil);
    }
}

void apps_introduce(pid_t pid) {
    if (apps[@(pid)]) return;
    NSRunningApplication *running = [NSRunningApplication runningApplicationWithProcessIdentifier:pid];
    if (!running) return;
    report((RawEvent){.kind = EventCode_AppUpdated, .id = (uint64_t)pid, .flags = FLAG_BACKGROUND},
           running.localizedName ?: @"", running.bundleIdentifier, running.bundleURL.path);
}

NSDictionary<NSNumber *, NSString *> *apps_files(void) {
    NSMutableDictionary *files = [NSMutableDictionary dictionary];
    for (App *app in apps.allValues)
        if (app->running.activationPolicy == NSApplicationActivationPolicyRegular) files[@(app->pid)] = app->running.bundleURL.lastPathComponent;
    return files;
}

// MARK: The scan

void apps_scan(void) {
    for (App *app in apps.allValues) {
        app->told = nil;
        tell_app(app);
    }
    for (App *app in apps.allValues)
        if (app->stalled) report((RawEvent){.kind = EventCode_AppStalled, .id = (uint64_t)app->pid, .flags = FLAG_ON}, nil, nil, nil);
}

void windows_scan(void) {
    NSMutableDictionary<NSNumber *, App *> *left = [NSMutableDictionary dictionary];
    for (App *app in apps.allValues)
        for (NSNumber *number in app->windows) left[number] = app;
    void (^tell)(NSNumber *) = ^(NSNumber *number) {
        App *app = left[number];
        if (!app) return;
        [left removeObjectForKey:number];
        Window *window = app->windows[number];
        window->told = (RawEvent){0};
        tell_window(app, window);
    };
    // What shows comes first, then the rest: minimized, hidden, or on other Spaces.
    for (NSDictionary *window in screen_windows(kCGWindowListOptionOnScreenOnly)) tell(window[(id)kCGWindowNumber]);
    for (NSDictionary *window in screen_windows(kCGWindowListOptionAll)) tell(window[(id)kCGWindowNumber]);
    for (NSNumber *number in left.allKeys) tell(number);
    if (front) report((RawEvent){.kind = EventCode_AppFocused, .id = (uint64_t)front}, nil, nil, nil);
    told_focus = 0;
    tell_focus();
}

// MARK: Acting

static OutcomeCode outcome_of(AXError error) {
    switch (error) {
    case kAXErrorSuccess: return OutcomeCode_Ok;
    case kAXErrorInvalidUIElement: return OutcomeCode_Gone;
    case kAXErrorCannotComplete: return OutcomeCode_TimedOut;
    case kAXErrorNoValue:
    case kAXErrorAttributeUnsupported:
    case kAXErrorActionUnsupported: return OutcomeCode_Unsupported;
    default: return OutcomeCode_Refused;
    }
}

static App *app_with(CGWindowID number) {
    for (App *app in apps.allValues)
        if (app->windows[@(number)]) return app;
    return nil;
}

// Runs an action on a window away from the hub, or ends with Gone.
static void act(CGWindowID number, Finish finish, OutcomeCode (^action)(id element)) {
    App *app = app_with(number);
    if (!app) return finish(OutcomeCode_Gone);
    id element = app->windows[@(number)]->element;
    dispatch_async(actions, ^{
        @autoreleasepool { finish(action(element)); }
        // Some apps keep a window that they closed, and then nothing reports it. One that is gone has to go too.
        on_hub(^{ refresh(app, nil); });
    });
}

void window_close(CGWindowID number, Finish finish) {
    act(number, finish, ^(id element) {
        AXError error;
        id button = copy(element, kAXCloseButtonAttribute, &error);
        return outcome_of(button ? AXUIElementPerformAction((__bridge AXUIElementRef)button, kAXPressAction) : error);
    });
}

// Whatever brings windows to the front stops trying.
static void end_raise(void) { __atomic_add_fetch(&last_raise, 1, __ATOMIC_ACQ_REL); }

void window_minimize(CGWindowID number, BOOL on, Finish finish) {
    if (on && number == raised_window) end_raise();
    act(number, finish, ^(id element) { return outcome_of(set(element, kAXMinimizedAttribute, on)); });
}

// The private way names the exact window and gives it the keyboard. It puts the window in front of its app's
// other windows only together with the Accessibility action, which `push` does after it.
static BOOL push_privately(pid_t pid, uint32_t number) {
    PRIVATE_CALL(CGError, _SLPSSetFrontProcessWithOptions, ProcessSerialNumber *, uint32_t, uint32_t);
    PRIVATE_CALL(CGError, SLPSPostEventRecordTo, ProcessSerialNumber *, uint8_t *);
    PRIVATE_CALL(OSStatus, GetProcessForPID, pid_t, ProcessSerialNumber *);
    if (!_SLPSSetFrontProcessWithOptions || !SLPSPostEventRecordTo || !GetProcessForPID) return NO;
    ProcessSerialNumber process = {0, 0};
    if (GetProcessForPID(pid, &process) != noErr) return NO;
    if (_SLPSSetFrontProcessWithOptions(&process, number, 0x200) != kCGErrorSuccess) return NO;
    // A made-up click record, down then up, that gives the window the keyboard.
    uint8_t record[0xf8] = {[0x04] = 0xf8, [0x3a] = 0x10};
    memcpy(record + 0x3c, &number, sizeof number);
    memset(record + 0x20, 0xff, 0x10);
    for (uint8_t press = 1; press <= 2; press++) {
        record[0x08] = press;
        SLPSPostEventRecordTo(&process, record);
    }
    return YES;
}

// `over`: whether another switch has come in between. An app that hangs can hold any of these up for a second.
static AXError push(App *app, id element, CGWindowID number, BOOL first, BOOL (^over)(void)) {
    if (over() || trial_is(TRIAL_RAISE_NEVER) || (trial_is(TRIAL_RAISE_LATE) && first)) return kAXErrorSuccess;
    BOOL pushed = !trial_is(TRIAL_RAISE_PUBLICLY) && push_privately(app->pid, number);
    trial_count_push(pushed);
    AXError raised = AXUIElementPerformAction((__bridge AXUIElementRef)element, kAXRaiseAction);
    if (!pushed && !over()) {
        [app->running activateWithOptions:0];
        set(app->element, kAXFrontmostAttribute, YES);
        set(element, kAXMainAttribute, YES);
    }
    return raised;
}

// Whether the window shows in front of every other window that the core knows, or only of those of other apps.
static BOOL in_front(CGWindowID number, App *app, BOOL of_others) {
    NSArray *windows = screen_windows(kCGWindowListOptionOnScreenOnly);
    __block BOOL first = NO;
    dispatch_sync(hub, ^{
        for (NSDictionary *window in windows) {
            CGWindowID each = [window[(id)kCGWindowNumber] unsignedIntValue];
            // Panels and the like float above, and don't count.
            App *owner = each == number ? app : [window[(id)kCGWindowLayer] intValue] == 0 ? app_with(each) : nil;
            first = each == number;
            if (first || (owner && !(of_others && owner == app))) break;
        }
    });
    return first;
}

// Whether another app than this one came to the front after that time.
static BOOL left_since(pid_t pid, NSTimeInterval time) {
    __block BOOL left;
    dispatch_sync(hub, ^{ left = front != pid && front_since > time; });
    return left;
}

// A raise can lose, for example to an app that is still opening a window. So this looks at what is in front
// afterwards, and pushes again after these times.
static const NSTimeInterval PUSHES[] = {0, 0.3, 1, 2}, GIVE_UP_SECONDS = 3, LOOK_SECONDS = 0.02;
// Word that another app came to the front takes a moment, so what arrives this soon is about an earlier switch.
static const NSTimeInterval OLD_NEWS_SECONDS = 0.25;

static OutcomeCode raise_until_front(App *app, id element, CGWindowID number, BOOL minimized, NSTimeInterval start, uint32_t mine) {
    AXError raised = kAXErrorSuccess;
    BOOL had_keyboard = NO;
    int with_keyboard = 0, without_keyboard = 0, behind_dialog = 0;
    // A newer switch wins, whether the core asked for it or the user made it.
    BOOL (^over)(void) = ^{ return (BOOL)(__atomic_load_n(&last_raise, __ATOMIC_ACQUIRE) != mine || left_since(app->pid, start + OLD_NEWS_SECONDS)); };
    for (int pushes = 0;; usleep(LOOK_SECONDS * USEC_PER_SEC)) {
        NSTimeInterval passed = uptime() - start;
        if (over()) return OutcomeCode_Ok;
        if (passed > GIVE_UP_SECONDS) return raised == kAXErrorSuccess ? OutcomeCode_Refused : outcome_of(raised);
        if (pushes < (int)(sizeof PUSHES / sizeof *PUSHES) && passed >= PUSHES[pushes]) {
            // The first push goes by what is known, because asking takes time.
            if (pushes ? [copy(element, kAXMinimizedAttribute, NULL) boolValue] : minimized) set(element, kAXMinimizedAttribute, NO);
            if (app->running.hidden) [app->running unhide];
            raised = push(app, element, number, pushes == 0, over);
            if (raised == kAXErrorInvalidUIElement) return OutcomeCode_Gone;
            pushes++;
            with_keyboard = 0;
        }
        if (![copy(app->element, kAXFrontmostAttribute, NULL) boolValue]) continue;
        id focused = focused_window(app->element, NULL);
        BOOL has_keyboard = number_of(focused) == number;
        with_keyboard = has_keyboard ? with_keyboard + 1 : 0;
        // An app may keep a window of its own in front of the one that has the keyboard. It counts when another push
        // hasn't changed that for longer than a change of Spaces takes.
        if (has_keyboard && in_front(number, app, pushes > 1 && with_keyboard >= 20)) return OutcomeCode_Ok;
        // The app is in front and lets nobody past a dialog of its own.
        behind_dialog = focused && !has_keyboard && [copy(focused, kAXModalAttribute, NULL) boolValue] ? behind_dialog + 1 : 0;
        if (behind_dialog >= 5) return OutcomeCode_Refused;
        // The user went on to another window of the same app.
        had_keyboard = had_keyboard || has_keyboard;
        without_keyboard = has_keyboard ? 0 : without_keyboard + 1;
        if (had_keyboard && without_keyboard == 5) return OutcomeCode_Ok;
    }
}

void window_raise(CGWindowID number, Finish finish) {
    App *app = app_with(number);
    if (!app) return finish(OutcomeCode_Gone);
    if (!permission_granted()) return finish(OutcomeCode_Refused);
    Window *window = app->windows[@(number)];
    id element = window->element;
    BOOL minimized = window->minimized;
    NSTimeInterval start = uptime();
    raised_window = number;
    raised_app = app->pid;
    uint32_t mine = __atomic_add_fetch(&last_raise, 1, __ATOMIC_ACQ_REL);
    dispatch_async(actions, ^{
        OutcomeCode outcome;
        @autoreleasepool { outcome = raise_until_front(app, element, number, minimized, start, mine); }
        finish(outcome);
        if (outcome != OutcomeCode_Ok) on_hub(^{ refresh(app, nil); });
    });
}

void app_activate(pid_t pid, Finish finish) {
    App *app = apps[@(pid)];
    if (!app || app->running.terminated) return finish(OutcomeCode_Gone);
    end_raise();
    NSURL *bundle = app->running.bundleURL;
    // Of two copies of an app, opening it could bring the other one.
    int copies = 0;
    for (App *each in apps.allValues) copies += [each->running.bundleURL isEqual:bundle];
    if (!bundle || copies > 1) {
        [app->running activateWithOptions:NSApplicationActivateAllWindows];
        // macOS may ignore that from an app that isn't in front itself.
        dispatch_async(actions, ^{ finish(outcome_of(set(app->element, kAXFrontmostAttribute, YES))); });
        return;
    }
    // Opening an app that already runs is what a click on its Dock icon does: it also asks an app without
    // windows to open one.
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    configuration.activates = YES;
    configuration.addsToRecentItems = NO;
    [NSWorkspace.sharedWorkspace openApplicationAtURL:bundle configuration:configuration completionHandler:^(NSRunningApplication *opened, NSError *error) {
        (void)opened;
        finish(error ? OutcomeCode_Refused : OutcomeCode_Ok);
    }];
}

void app_hide(pid_t pid, BOOL on, Finish finish) {
    App *app = apps[@(pid)];
    if (!app) return finish(OutcomeCode_Gone);
    if (on && pid == raised_app) end_raise();
    id element = app->element;
    dispatch_async(actions, ^{ finish(outcome_of(set(element, kAXHiddenAttribute, on))); });
}

void app_quit(pid_t pid, Finish finish) {
    App *app = apps[@(pid)];
    if (!app) return finish(OutcomeCode_Gone);
    finish([app->running terminate] ? OutcomeCode_Ok : OutcomeCode_Refused);
}
