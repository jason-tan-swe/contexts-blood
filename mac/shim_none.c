// Stands in for macOS elsewhere, so that the queue and the program around it can be tested. It is a
// computer with no apps: it reports the end of its first scan from another thread, as macOS would.
#include "shim.h"
#include <pthread.h>

static pthread_t scanner;

static void *scan(void *unused) {
    (void)unused;
    shim_post((RawEvent){.kind = EventCode_Started}, NULL, NULL, NULL);
    shim_post((RawEvent){.kind = EventCode_Ready}, NULL, NULL, NULL);
    return NULL;
}

void shim_platform_start(void) { pthread_create(&scanner, NULL, scan, NULL); }

void shim_platform_send(uint64_t ticket, RawCommand command, const char *text) {
    (void)command;
    (void)text;
    shim_done(ticket, OutcomeCode_Unsupported);
}

void shim_platform_stop(void) { pthread_join(scanner, NULL); }
