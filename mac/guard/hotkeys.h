// The switches for macOS's own shortcuts. A private call sets them, for every app and until the user logs
// out, so whoever switches one off has to see that it comes back.
//
// All of it is in this header because the guard, the Mac layer and its trial are separate packages.
#ifndef HOTKEYS_H
#define HOTKEYS_H
#include <stdbool.h>
#include <stdint.h>

// macOS's numbers for them. docs/probe.md says how they were found.
enum { HOTKEY_NEXT_APP = 1, HOTKEY_PREVIOUS_APP = 2, HOTKEY_NEXT_WINDOW = 27, HOTKEY_PREVIOUS_INPUT_SOURCE = 60, HOTKEY_SPOTLIGHT = 64, HOTKEY_LIMIT = 256 };

#ifdef __APPLE__
#include <dlfcn.h>

static inline void *hotkey_call(const char *name) {
    static void *library;
    if (!library) library = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_GLOBAL);
    return dlsym(RTLD_DEFAULT, name);
}

// Whether this macOS has the calls.
static inline bool hotkeys_work(void) { return hotkey_call("CGSSetSymbolicHotKeyEnabled") && hotkey_call("CGSIsSymbolicHotKeyEnabled"); }

static inline bool hotkey_is_on(int number) {
    bool (*is_enabled)(int) = (bool (*)(int))hotkey_call("CGSIsSymbolicHotKeyEnabled");
    return !is_enabled || is_enabled(number);
}

static inline void hotkey_set(int number, bool on) {
    int32_t (*set_enabled)(int, bool) = (int32_t (*)(int, bool))hotkey_call("CGSSetSymbolicHotKeyEnabled");
    if (set_enabled) set_enabled(number, on);
}

#else
// Stands in for macOS elsewhere: the shortcuts that are off are the files in $HOME/off, so like the real ones
// they outlive every process.
#include <fcntl.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

static inline const char *hotkey_path(int number) {
    static char path[1024];
    snprintf(path, sizeof path, "%s/off/%d", getenv("HOME"), number);
    return path;
}

static inline bool hotkeys_work(void) { return true; }
static inline bool hotkey_is_on(int number) { return access(hotkey_path(number), F_OK) != 0; }

static inline void hotkey_set(int number, bool on) {
    if (on) unlink(hotkey_path(number));
    else close(open(hotkey_path(number), O_CREAT | O_WRONLY, 0600));
}
#endif

#endif
