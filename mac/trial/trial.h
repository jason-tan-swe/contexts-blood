// The trial's own Mac calls: a helper app with test windows, made-up keys, and a second opinion on what is in
// front, so that the Mac layer isn't checked against itself.
#ifndef TRIAL_H
#define TRIAL_H
#include <stdbool.h>
#include <stdint.h>

void trial_begin(void);
// Runs the main thread's run loop, as Blood's UI does.
void trial_pump(int32_t ms);
uint64_t trial_now_ns(void);

// Starts this program again as a helper app and returns its pid.
int32_t trial_helper_start(void);
void trial_helper_stop(int32_t pid);
// Sends a helper one of the lines that `trial_helper` knows.
void trial_say(int32_t pid, const char *line);
void trial_helper(void);
// Starts this program again with an option, and returns its pid.
int32_t trial_start_again(const char *option);
// The same, but as macOS starts an app that a person opens.
int32_t trial_open_again(const char *option);
void trial_kill(int32_t pid, int32_t signal);
// The pid of the guard that a process started, or 0.
int32_t trial_guard_of(int32_t pid);

// The number of the window in front of all others on the screen.
uint32_t trial_front_window(void);
// How many of the app's windows are on the screen.
int32_t trial_windows_of(int32_t pid);

// Presses or lifts a key. `flags` are macOS's event flags.
void trial_key(int32_t code, uint64_t flags, int32_t down);
// macOS's flags for the modifiers that are down.
uint64_t trial_held(void);
void trial_scroll(int32_t lines);
// Counts the keys and the scrolling that get past the Mac layer to the apps.
int32_t trial_listen(void);
int32_t trial_passed_keys(void);
int32_t trial_passed_scrolls(void);

bool trial_hotkey_is_on(int32_t number);

// Puts a German keyboard on this Mac's list or takes it off, and says whether it is the one in use.
void trial_allow_german(bool on);
bool trial_types_german(void);

// Tells this process that the list of apps with the permission changed.
void trial_tell_permission(void);
// Tells this process that the Mac woke up.
void trial_wake(void);

#endif
