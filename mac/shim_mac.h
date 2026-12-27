// What the Objective-C files share. shim_mac.m starts them, routes commands and puts scans together.
#ifndef SHIM_MAC_H
#define SHIM_MAC_H
#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#include "shim.h"

// MARK: The hub

// What is known about apps, windows, Spaces and the system is read and changed only on this serial queue, and
// events about it are sent from there. Nothing on it waits for another app.
extern dispatch_queue_t hub;

// Both do nothing once the Mac layer has stopped.
void on_hub(void (^block)(void));
void on_hub_after(NSTimeInterval seconds, void (^block)(void));

// Seconds since the Mac started, not counting sleep. The clock on the wall can jump.
static inline NSTimeInterval uptime(void) { return clock_gettime_nsec_np(CLOCK_UPTIME_RAW) / 1e9; }

// Like on_hub, for what only works on the main thread.
void on_main(void (^block)(void));

// Whether the trial asked for this. See shim.h.
BOOL trial_is(uint32_t what);
// Counts a push of a raise for the trial.
void trial_count_push(BOOL privately);

// Hub only. Sends an event, unless the first scan is still to come and will tell it.
void report(RawEvent event, NSString *text0, NSString *text1, NSString *text2);

typedef void (^Finish)(OutcomeCode outcome);

// Declares a pointer to a private macOS call by its own name. It is NULL when this macOS lacks the call.
#define PRIVATE_CALL(result, name, ...)                                                                          \
    static void *name##_found;                                                                                   \
    static dispatch_once_t name##_once;                                                                          \
    dispatch_once(&name##_once, ^{ name##_found = private_call(#name); });                                       \
    result (*name)(__VA_ARGS__) = (result (*)(__VA_ARGS__))name##_found

void *private_call(const char *name);

// MARK: windows_mac.m. Hub only, like all that follows unless it says otherwise.

@interface Window : NSObject {
@public
    CGWindowID number;
    id element;
    NSString *title;
    BOOL minimized, fullscreen, everywhere;
    uint64_t space;
    CGDirectDisplayID display;
    // None of its Spaces shows. For a window on every Space, that is while a full-screen Space shows.
    BOOL out_of_sight;
    // It is on a Space that macOS doesn't list yet.
    BOOL strange;
    // It will be looked at again soon.
    BOOL due;
    // Since when the app no longer lists it although it still exists, or 0.
    NSTimeInterval doubted;
    // What the core was last told.
    RawEvent told;
    NSString *told_title;
}
@end

void apps_start(void);
void apps_stop(void);
// Asks every app for its windows, inside the group.
void apps_refresh(dispatch_group_t group);
void apps_scan(void);
void windows_scan(void);
// The running apps may have changed.
void apps_changed(void);
void apps_activated(pid_t pid);
void apps_hidden(pid_t pid, BOOL hidden);
// The Spaces or displays may have changed, so windows may be on others.
void apps_moved(void);
// The Accessibility permission came or went.
void apps_permission(void);
// Makes sure the core knows this app.
void apps_introduce(pid_t pid);
// The file name of each app's bundle, by pid.
NSDictionary<NSNumber *, NSString *> *apps_files(void);

void window_raise(CGWindowID number, Finish finish);
void window_close(CGWindowID number, Finish finish);
void window_minimize(CGWindowID number, BOOL on, Finish finish);
void app_activate(pid_t pid, Finish finish);
void app_hide(pid_t pid, BOOL on, Finish finish);
void app_quit(pid_t pid, Finish finish);

// MARK: spaces_mac.m

void spaces_start(void);
void spaces_stop(void);
void spaces_refresh(void);
// Looks once more a second from now, for a change that macOS makes slowly and doesn't announce.
void spaces_refresh_later(void);
void spaces_scan(void);
// Fills in the Space and the display of each window.
void spaces_place(NSArray<Window *> *windows);
// Whether a window that its app doesn't list now is only out of sight, on a Space that isn't showing.
BOOL spaces_hide(Window *window);
// Those of these windows that still exist, whether or not they show.
NSSet<NSNumber *> *spaces_existing(NSSet<NSNumber *> *numbers);
// The numbers of an app's windows on Spaces that aren't showing.
NSSet<NSNumber *> *spaces_hidden_windows(pid_t pid);
// Whether a window on a Space that isn't showing is a Mac tab behind another, or one that its app closed and kept.
// macOS doesn't show such a window, although neither the window is minimized nor the app hidden.
BOOL spaces_tab_behind(Window *window, BOOL app_hidden);

// MARK: input_mac.m. Any thread may call these.

void input_start(void);
void input_stop(void);
void input_scan(void);
void input_watch(WatchCode watch, BOOL on, Finish finish);
void input_claim(uint32_t held, uint32_t code, BOOL on, Finish finish);
void input_hold_keys(uint32_t ms, Finish finish);
void input_hold_scroll(BOOL on, Finish finish);
// The permission is gone. A watch that may change events would freeze the keyboard without it.
void input_forbidden(void);
// Events may have been missed, as during sleep.
void input_catch_up(void);
// Releases may have been missed, as while a password field had the keyboard.
void input_held_again(void);
void input_cut_off(void);

// MARK: system_mac.m

void system_start(void);
// Waits until the macOS shortcuts are back.
void system_stop(void);
void badges_scan(void);
void system_scan(void);
// Looks again at whatever macOS doesn't report by itself. Cheap enough for every switch between apps.
void system_look(void);
// What was last seen. Hub only.
BOOL permission_granted(void);
// Asks macOS. Any thread.
BOOL permission_now(void);
// Looks whether that changed.
void permission_check(void);
void secure_input_check(void);

void system_shortcut(ShortcutCode shortcut, BOOL on, Finish finish);
void system_badges(BOOL on, Finish finish);
void system_input_source(NSString *identifier, Finish finish);
// Main thread only. For the end, so that the keyboard doesn't stay switched.
void system_input_source_back(void);
void system_login_item(BOOL on, Finish finish);
void system_open_settings(PageCode page, Finish finish);

#endif
