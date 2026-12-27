#include "guard.h"
#include "hotkeys.h"
#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

enum { UNTOUCHED = -1, OFF = 0, ON = 1 };
enum { DONE = 0, FAILED = 1, BUSY = 2 };

// How each shortcut was before it was switched.
static int found[HOTKEY_LIMIT];
// The same on disk, one "NUMBER STATE" to a line, for when this process is killed too. Whoever has the
// file locked is the one guard.
static int record = -1;
enum { RECORD_SIZE = HOTKEY_LIMIT * 8 };

static void open_record(void) {
    const char *home = getenv("HOME");
    char path[1024];
    if (!home || snprintf(path, sizeof path, "%s/Library/Application Support/contexts-blood/shortcuts", home) >= (int)sizeof path) return;
    for (char *slash = strchr(path + strlen(home) + 1, '/'); slash; slash = strchr(slash + 1, '/')) {
        *slash = 0;
        mkdir(path, 0700);
        *slash = '/';
    }
    record = open(path, O_RDWR | O_CREAT | O_CLOEXEC, 0600);
}

// A guard that is just finishing needs a moment.
static bool lock_record(void) {
    for (int tries = 0; tries < 60; tries++) {
        if (flock(record, LOCK_EX | LOCK_NB) == 0) return true;
        usleep(50000);
    }
    return false;
}

static void read_record(void) {
    for (int i = 0; i < HOTKEY_LIMIT; i++) found[i] = UNTOUCHED;
    char text[RECORD_SIZE + 1];
    ssize_t size = pread(record, text, sizeof text - 1, 0);
    text[size > 0 ? size : 0] = 0;
    for (char *line = strtok(text, "\n"); line; line = strtok(NULL, "\n")) {
        int number, state;
        if (sscanf(line, "%d %d", &number, &state) == 2 && number >= 0 && number < HOTKEY_LIMIT) found[number] = state ? ON : OFF;
    }
}

// Always all of it in one go, filled up with empty lines, so that no end can leave half of an old one behind.
static bool write_record(void) {
    char text[RECORD_SIZE + 1];
    memset(text, '\n', sizeof text);
    size_t size = 0;
    for (int i = 0; i < HOTKEY_LIMIT; i++) {
        if (found[i] == UNTOUCHED) continue;
        size += (size_t)snprintf(text + size, sizeof text - size, "%d %d\n", i, found[i]);
        text[size] = '\n';
    }
    return pwrite(record, text, RECORD_SIZE, 0) == RECORD_SIZE && fsync(record) == 0;
}

// Returns whether everything is as it was. What isn't stays on record for the next guard.
static bool put_back(void) {
    bool all = true;
    for (int i = 0; i < HOTKEY_LIMIT; i++) {
        if (found[i] == UNTOUCHED) continue;
        for (int tries = 0; tries < 5 && hotkey_is_on(i) != found[i]; tries++) {
            if (tries) usleep(50000);
            hotkey_set(i, found[i]);
        }
        if (hotkey_is_on(i) == found[i]) found[i] = UNTOUCHED;
        else all = false;
    }
    return write_record() && all;
}

static void obey(const char *line) {
    int number, wanted;
    if (sscanf(line, "%d %d", &number, &wanted) != 2 || number < 0 || number >= HOTKEY_LIMIT) return;
    bool is_on = hotkey_is_on(number);
    if (is_on != (wanted != 0)) {
        bool first = found[number] == UNTOUCHED;
        if (first) found[number] = is_on;
        // It is on record before it changes, or it doesn't change.
        if (!first || write_record()) hotkey_set(number, wanted);
        else found[number] = UNTOUCHED;
    }
    bool now = hotkey_is_on(number);
    dprintf(STDOUT_FILENO, "%d %d %d\n", number, now, found[number] == UNTOUCHED ? now : found[number]);
}

static int signalled[2];

static void on_signal(int number) {
    (void)number;
    int saved = errno;
    if (write(signalled[1], "", 1) < 0) {}
    errno = saved;
}

int32_t guard_run(void) {
    signal(SIGPIPE, SIG_IGN);
    if (pipe(signalled) != 0) return FAILED;
    signal(SIGTERM, on_signal);
    signal(SIGINT, on_signal);
    signal(SIGHUP, on_signal);
    // The app starts this from a thread that blocks signals, and that would hold here too.
    sigset_t none;
    sigemptyset(&none);
    sigprocmask(SIG_SETMASK, &none, NULL);
    open_record();
    if (record < 0 || !hotkeys_work()) return FAILED;
    if (!lock_record()) return BUSY;
    read_record();
    put_back();
    dprintf(STDOUT_FILENO, "ready\n");

    char text[256];
    size_t size = 0;
    struct pollfd inputs[] = {{.fd = STDIN_FILENO, .events = POLLIN}, {.fd = signalled[0], .events = POLLIN}};
    for (;;) {
        if (poll(inputs, 2, -1) < 0) {
            if (errno == EINTR) continue;
            break;
        }
        if (inputs[1].revents) break;
        ssize_t count = read(STDIN_FILENO, text + size, sizeof text - 1 - size);
        if (count < 0 && errno == EINTR) continue;
        if (count <= 0) break;
        size += (size_t)count;
        text[size] = 0;
        char *line = text, *end;
        while ((end = strchr(line, '\n'))) {
            *end = 0;
            obey(line);
            line = end + 1;
        }
        size = strlen(line);
        // No line is this long.
        if (size == sizeof text - 1) size = 0;
        memmove(text, line, size);
    }
    return put_back() ? DONE : FAILED;
}

int32_t guard_restore(void) {
    open_record();
    if (record < 0 || !hotkeys_work()) return FAILED;
    // A guard still at work keeps its own record, and puts everything back again when it ends.
    bool busy = flock(record, LOCK_EX | LOCK_NB) != 0;
    read_record();
    if (!busy) return put_back() ? DONE : FAILED;
    for (int i = 0; i < HOTKEY_LIMIT; i++)
        if (found[i] != UNTOUCHED) hotkey_set(i, found[i]);
    return DONE;
}
