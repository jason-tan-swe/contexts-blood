// Stands in for macOS elsewhere, so that the queue and the program around it can be tested. It is a
// computer with no apps: it reports the end of its first scan from another thread, as macOS would.
#include "shim.h"
#include <pthread.h>
#include <string.h>

static pthread_t scanner;
static RawCommand last_command;
static char last_text[64];

// For the tests: what the last command was when it got here.
void shim_none_last(RawCommand *command, uint8_t *text, size_t cap) {
    *command = last_command;
    memcpy(text, last_text, cap < sizeof last_text ? cap : sizeof last_text);
}

static void *scan(void *unused) {
    (void)unused;
    shim_post((RawEvent){.kind = EventCode_Started}, NULL, NULL, NULL);
    shim_post((RawEvent){.kind = EventCode_ScanStarted}, NULL, NULL, NULL);
    shim_post((RawEvent){.kind = EventCode_ScanEnded}, NULL, NULL, NULL);
    return NULL;
}

void shim_platform_start(void) { pthread_create(&scanner, NULL, scan, NULL); }

void shim_platform_send(uint64_t ticket, RawCommand command, const char *text) {
    last_command = command;
    strncpy(last_text, text, sizeof last_text - 1);
    shim_done(ticket, OutcomeCode_Unsupported);
}

void shim_platform_stop(void) { pthread_join(scanner, NULL); }
