// The macOS side of the bridge: the hub, the commands' way to the other files, and the scan.
#import "shim_mac.h"
#include <dlfcn.h>

dispatch_queue_t hub;
// Counts starts and stops. What was set off in one run changes nothing in the next.
static uint32_t run;
static BOOL scanned;
static NSMutableArray *observers;

// How long a scan waits for the apps. One that takes longer is stalled, and its windows follow when it answers.
static const NSTimeInterval SCAN_SECONDS = 0.8;

void on_hub(void (^block)(void)) { on_hub_after(0, block); }

void on_hub_after(NSTimeInterval seconds, void (^block)(void)) {
    uint32_t mine = __atomic_load_n(&run, __ATOMIC_ACQUIRE);
    void (^checked)(void) = ^{
        if (run == mine) block();
    };
    if (seconds > 0) dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(seconds * NSEC_PER_SEC)), hub, checked);
    else dispatch_async(hub, checked);
}

void on_main(void (^block)(void)) {
    uint32_t mine = __atomic_load_n(&run, __ATOMIC_ACQUIRE);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (__atomic_load_n(&run, __ATOMIC_ACQUIRE) == mine) block();
    });
}

static uint32_t trial_wants, private_pushes, public_pushes;

BOOL trial_is(uint32_t what) { return __atomic_load_n(&trial_wants, __ATOMIC_ACQUIRE) == what; }

void trial_count_push(BOOL privately) { __atomic_add_fetch(privately ? &private_pushes : &public_pushes, 1, __ATOMIC_ACQ_REL); }

uint32_t shim_trial(uint32_t what) {
    __atomic_store_n(&trial_wants, what, __ATOMIC_RELEASE);
    if (what == TRIAL_CUT_OFF) input_cut_off();
    // The rest is noticed as always.
    if (what == TRIAL_PERMISSION) on_hub(^{ permission_check(); });
    uint32_t privately = __atomic_exchange_n(&private_pushes, 0, __ATOMIC_ACQ_REL);
    return privately << 16 | __atomic_exchange_n(&public_pushes, 0, __ATOMIC_ACQ_REL);
}

void report(RawEvent event, NSString *text0, NSString *text1, NSString *text2) {
    if (scanned) shim_post(event, text0.UTF8String, text1.UTF8String, text2.UTF8String);
}

void *private_call(const char *name) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL);
    });
    return dlsym(RTLD_DEFAULT, name);
}

// MARK: The scan

static void send_scan(void) {
    scanned = YES;
    shim_post((RawEvent){.kind = EventCode_ScanStarted}, NULL, NULL, NULL);
    spaces_scan();
    apps_scan();
    badges_scan();
    windows_scan();
    input_scan();
    system_scan();
    shim_post((RawEvent){.kind = EventCode_ScanEnded}, NULL, NULL, NULL);
}

static void scan(Finish finish) {
    permission_check();
    secure_input_check();
    spaces_refresh();
    dispatch_group_t apps = dispatch_group_create();
    apps_refresh(apps);
    __block BOOL sent = NO;
    void (^send)(void) = ^{
        if (sent) return;
        sent = YES;
        send_scan();
        if (finish) finish(OutcomeCode_Ok);
    };
    uint32_t mine = run;
    dispatch_group_notify(apps, hub, ^{
        if (run == mine) send();
    });
    on_hub_after(SCAN_SECONDS, send);
}

// MARK: What macOS announces

// The main thread's run loop delivers these, and Blood's UI runs it.
static void observe(NSNotificationCenter *center, NSString *name, void (^block)(NSNotification *note)) {
    [observers addObject:@[center, [center addObserverForName:name object:nil queue:nil usingBlock:block]]];
}

static pid_t app_of(NSNotification *note) {
    return [note.userInfo[NSWorkspaceApplicationKey] processIdentifier];
}

static void observe_all(void) {
    observers = [NSMutableArray array];
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    observe(workspace, NSWorkspaceDidActivateApplicationNotification, ^(NSNotification *note) {
        pid_t pid = app_of(note);
        on_hub(^{
            apps_activated(pid);
            system_look();
        });
    });
    observe(workspace, NSWorkspaceDidHideApplicationNotification, ^(NSNotification *note) {
        pid_t pid = app_of(note);
        on_hub(^{ apps_hidden(pid, YES); });
    });
    observe(workspace, NSWorkspaceDidUnhideApplicationNotification, ^(NSNotification *note) {
        pid_t pid = app_of(note);
        on_hub(^{ apps_hidden(pid, NO); });
    });
    observe(workspace, NSWorkspaceActiveSpaceDidChangeNotification, ^(NSNotification *note) {
        (void)note;
        on_hub(^{
            spaces_refresh();
            apps_moved();
            // A full-screen Space closes only after macOS has moved away from it.
            spaces_refresh_later();
        });
    });
    observe(workspace, NSWorkspaceWillSleepNotification, ^(NSNotification *note) {
        (void)note;
        on_hub(^{ report((RawEvent){.kind = EventCode_Slept}, nil, nil, nil); });
    });
    void (^woke)(BOOL) = ^(BOOL slept) {
        on_hub(^{
            if (slept) report((RawEvent){.kind = EventCode_Woke}, nil, nil, nil);
            input_catch_up();
            spaces_refresh();
            apps_moved();
            system_look();
        });
    };
    observe(workspace, NSWorkspaceDidWakeNotification, ^(NSNotification *note) { (void)note; woke(YES); });
    // Back from another user's session.
    observe(workspace, NSWorkspaceSessionDidBecomeActiveNotification, ^(NSNotification *note) { (void)note; woke(NO); });
}

// MARK: What queue.c calls

void shim_platform_start(void) {
    hub = dispatch_queue_create("contexts-blood.hub", dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0));
    __atomic_add_fetch(&run, 1, __ATOMIC_ACQ_REL);
    observe_all();
    input_start();
    on_hub(^{
        NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
        shim_post((RawEvent){.kind = EventCode_Started, .x = os.majorVersion, .y = os.minorVersion, .width = os.patchVersion}, NULL, NULL, NULL);
        spaces_start();
        system_start();
        apps_start();
        scan(nil);
    });
}

void shim_platform_send(uint64_t ticket, RawCommand command, const char *text) {
    uint32_t mine = __atomic_load_n(&run, __ATOMIC_ACQUIRE);
    Finish finish = ^(OutcomeCode outcome) {
        dispatch_async(hub, ^{
            if (run == mine) shim_done(ticket, outcome);
        });
    };
    BOOL on = command.on != 0;
    // The input thread takes these itself, so that nothing on the hub delays them.
    switch (command.kind) {
    case CommandCode_SetWatch: input_watch(command.code, on, finish); return;
    case CommandCode_ClaimKeys: input_claim(command.code, (uint32_t)command.id, on, finish); return;
    case CommandCode_HoldKeys: input_hold_keys(command.code, finish); return;
    case CommandCode_HoldScroll: input_hold_scroll(on, finish); return;
    }
    NSString *source = @(text) ?: @"";
    CGWindowID window = (CGWindowID)command.id;
    pid_t app = (pid_t)command.id;
    on_hub(^{
        switch (command.kind) {
        case CommandCode_Rescan: scan(finish); break;
        case CommandCode_RaiseWindow: window_raise(window, finish); break;
        case CommandCode_CloseWindow: window_close(window, finish); break;
        case CommandCode_MinimizeWindow: window_minimize(window, on, finish); break;
        case CommandCode_ActivateApp: app_activate(app, finish); break;
        case CommandCode_HideApp: app_hide(app, on, finish); break;
        case CommandCode_QuitApp: app_quit(app, finish); break;
        case CommandCode_SetSystemShortcut: system_shortcut(command.code, on, finish); break;
        case CommandCode_SetBadges: system_badges(on, finish); break;
        case CommandCode_UseInputSource: system_input_source(source, finish); break;
        case CommandCode_SetLoginItem: system_login_item(on, finish); break;
        case CommandCode_OpenSettings: system_open_settings(command.code, finish); break;
        default: finish(OutcomeCode_Unsupported);
        }
    });
}

void shim_platform_stop(void) {
    for (NSArray *each in observers) [each[0] removeObserver:each[1]];
    observers = nil;
    system_input_source_back();
    dispatch_sync(hub, ^{
        // Every block that still waits on the hub sees this and does nothing.
        __atomic_add_fetch(&run, 1, __ATOMIC_ACQ_REL);
        scanned = NO;
        apps_stop();
        spaces_stop();
        system_stop();
    });
    input_stop();
}
