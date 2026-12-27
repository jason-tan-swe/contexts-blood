// The macOS side of the bridge. For now it only proves the connection: it reports the macOS version
// from another thread, and answers every command with Unsupported.
#import <Foundation/Foundation.h>
#include "shim.h"

static dispatch_queue_t worker;

void shim_platform_start(void) {
    worker = dispatch_queue_create("contexts-blood.shim", DISPATCH_QUEUE_SERIAL);
    dispatch_async(worker, ^{
        NSOperatingSystemVersion os = NSProcessInfo.processInfo.operatingSystemVersion;
        shim_post((RawEvent){.kind = EventCode_Started, .x = os.majorVersion, .y = os.minorVersion, .width = os.patchVersion},
                  NULL, NULL, NULL);
        shim_post((RawEvent){.kind = EventCode_ScanStarted}, NULL, NULL, NULL);
        shim_post((RawEvent){.kind = EventCode_ScanEnded}, NULL, NULL, NULL);
    });
}

void shim_platform_send(uint64_t ticket, RawCommand command, const char *text) {
    (void)command;
    (void)text;
    shim_done(ticket, OutcomeCode_Unsupported);
}

void shim_platform_stop(void) {
    dispatch_sync(worker, ^{});
    worker = nil;
}
