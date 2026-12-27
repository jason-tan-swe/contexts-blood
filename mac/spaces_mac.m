// Displays, Spaces, and which of them each window is on.
//
// The shapes of the private calls come from yabai (MIT licence) and from docs/probe.md.
#import "shim_mac.h"

// What the core was last told, by number.
static NSMutableDictionary<NSNumber *, NSValue *> *displays, *spaces;
static NSSet<NSNumber *> *visible;
// In Split View each half is a Space inside the full-screen one, which this gives for it.
static NSMutableDictionary<NSNumber *, NSNumber *> *tiles;
// The windows on Spaces that aren't showing, by the pid of their app.
static NSDictionary<NSNumber *, NSMutableSet<NSNumber *> *> *hidden_windows;
// Those of them that would be on the screen if their Space showed. Nil if this macOS can't say.
static NSSet<NSNumber *> *would_show;
static NSTimeInterval hidden_read, spaces_read;
static BOOL refresh_due;

// MARK: Reading

static NSValue *boxed(RawEvent event) { return [NSValue valueWithBytes:&event objCType:@encode(RawEvent)]; }

static RawEvent unboxed(NSValue *value) {
    RawEvent event;
    [value getValue:&event size:sizeof event];
    return event;
}

static NSMutableDictionary *read_displays(void) {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    CGDirectDisplayID ids[32];
    uint32_t count = 0;
    CGGetActiveDisplayList(32, ids, &count);
    for (uint32_t i = 0; i < count; i++) {
        CGRect bounds = CGDisplayBounds(ids[i]);
        found[@(ids[i])] = boxed((RawEvent){.kind = EventCode_DisplayUpdated, .id = ids[i], .flags = CGDisplayIsMain(ids[i]) ? FLAG_ON : 0,
                                            .x = bounds.origin.x, .y = bounds.origin.y, .width = bounds.size.width, .height = bounds.size.height});
    }
    return found;
}

static int connection(void) {
    PRIVATE_CALL(int, SLSMainConnectionID, void);
    return SLSMainConnectionID ? SLSMainConnectionID() : 0;
}

// macOS names a display by UUID here, or "Main" when all displays share their Spaces.
static CGDirectDisplayID display_named(NSString *name) {
    CFUUIDRef uuid = CFUUIDCreateFromString(NULL, (__bridge CFStringRef)name);
    if (!uuid) return CGMainDisplayID();
    CGDirectDisplayID display = CGDisplayGetDisplayIDFromUUID(uuid);
    CFRelease(uuid);
    return display ?: CGMainDisplayID();
}

static NSMutableDictionary *read_spaces(NSMutableSet *showing) {
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    tiles = [NSMutableDictionary dictionary];
    PRIVATE_CALL(CFArrayRef, SLSCopyManagedDisplaySpaces, int);
    if (!SLSCopyManagedDisplaySpaces) return found;
    for (NSDictionary *display in CFBridgingRelease(SLSCopyManagedDisplaySpaces(connection()))) {
        NSNumber *current = display[@"Current Space"][@"id64"];
        uint32_t index = 0;
        for (NSDictionary *space in display[@"Spaces"]) {
            NSNumber *number = space[@"id64"];
            if (!number) continue;
            for (NSDictionary *tile in space[@"TileLayoutManager"][@"TileSpaces"])
                if (tile[@"id64"]) tiles[tile[@"id64"]] = number;
            BOOL shows = [number isEqual:current];
            if (shows) [showing addObject:number];
            // 4 is the type of a full-screen Space.
            found[number] = boxed((RawEvent){.kind = EventCode_SpaceUpdated, .id = number.unsignedLongLongValue,
                                             .display = display_named(display[@"Display Identifier"]), .code = index++,
                                             .flags = (shows ? FLAG_ON : 0) | ([space[@"type"] intValue] == 4 ? FLAG_FULLSCREEN : 0)});
        }
    }
    return found;
}

// What macOS says about these windows, in any order. Windows that are gone are left out.
static NSArray<NSDictionary *> *describe(NSArray<NSNumber *> *numbers) {
    if (!numbers.count) return @[];
    CFMutableArrayRef ids = CFArrayCreateMutable(NULL, (CFIndex)numbers.count, NULL);
    for (NSNumber *number in numbers) CFArrayAppendValue(ids, (void *)(uintptr_t)number.unsignedIntValue);
    NSArray *described = CFBridgingRelease(CGWindowListCreateDescriptionFromArray(ids));
    CFRelease(ids);
    return described ?: @[];
}

// Windows open and close out of sight without a word, so this reads them again for each look at an app, but only
// once for looks at the same moment.
static void read_hidden_windows(void) {
    if (hidden_windows && uptime() - hidden_read < 0.05) return;
    hidden_read = uptime();
    hidden_windows = @{};
    would_show = nil;
    PRIVATE_CALL(CFArrayRef, SLSCopyWindowsWithOptionsAndTags, int, uint32_t, CFArrayRef, uint32_t, uint64_t *, uint64_t *);
    if (!SLSCopyWindowsWithOptionsAndTags) return;
    NSMutableArray *out_of_sight = [NSMutableArray array];
    for (NSNumber *space in spaces)
        if (![visible containsObject:space]) [out_of_sight addObject:space];
    for (NSNumber *tile in tiles)
        if (![visible containsObject:tiles[tile]]) [out_of_sight addObject:tile];
    NSArray<NSNumber *> *(^windows)(uint32_t) = ^NSArray<NSNumber *> *(uint32_t options) {
        uint64_t set = 0, clear = 0;
        if (!out_of_sight.count) return @[];
        return CFBridgingRelease(SLSCopyWindowsWithOptionsAndTags(connection(), 0, (__bridge CFArrayRef)out_of_sight, options, &set, &clear));
    };
    // 2 leaves out what wouldn't show: minimized windows, those of hidden apps, and Mac tabs behind another.
    NSArray<NSNumber *> *showing = windows(0x2);
    would_show = showing ? [NSSet setWithArray:showing] : nil;
    NSMutableDictionary *found = [NSMutableDictionary dictionary];
    for (NSDictionary *window in describe(windows(0x7) ?: @[])) {
        if ([window[(id)kCGWindowLayer] intValue] != 0 || [window[(id)kCGWindowAlpha] doubleValue] == 0) continue;
        NSNumber *pid = window[(id)kCGWindowOwnerPID];
        if (!found[pid]) found[pid] = [NSMutableSet set];
        [found[pid] addObject:window[(id)kCGWindowNumber]];
    }
    hidden_windows = found;
}

// MARK: Keeping up

static void tell_changes(NSDictionary<NSNumber *, NSValue *> *before, NSDictionary<NSNumber *, NSValue *> *now) {
    for (NSNumber *number in now)
        if (![now[number] isEqualToValue:before[number] ?: @0]) report(unboxed(now[number]), nil, nil, nil);
}

static void tell_closed(NSDictionary *before, NSDictionary *now, EventCode kind) {
    for (NSNumber *number in before)
        if (!now[number]) report((RawEvent){.kind = kind, .id = number.unsignedLongLongValue}, nil, nil, nil);
}

void spaces_refresh(void) {
    spaces_read = uptime();
    NSMutableSet *showing = [NSMutableSet set];
    NSMutableDictionary *new_displays = read_displays(), *new_spaces = read_spaces(showing);
    NSDictionary *old_displays = displays, *old_spaces = spaces;
    displays = new_displays;
    spaces = new_spaces;
    visible = showing;
    hidden_windows = nil;
    tell_changes(old_displays, displays);
    tell_changes(old_spaces, spaces);
    tell_closed(old_spaces, spaces, EventCode_SpaceClosed);
    tell_closed(old_displays, displays, EventCode_DisplayClosed);
}

void spaces_refresh_later(void) {
    if (refresh_due) return;
    refresh_due = YES;
    on_hub_after(1, ^{
        refresh_due = NO;
        spaces_refresh();
        apps_moved();
    });
}

// macOS calls this once for each display that a change touches, several times for one change.
static void displays_changed(CGDirectDisplayID display, CGDisplayChangeSummaryFlags flags, void *context) {
    (void)display;
    (void)context;
    if (flags & kCGDisplayBeginConfigurationFlag) return;
    on_hub(^{
        spaces_refresh();
        apps_moved();
        spaces_refresh_later();
    });
}

void spaces_start(void) {
    refresh_due = NO;
    CGDisplayRegisterReconfigurationCallback(displays_changed, NULL);
}

void spaces_stop(void) {
    CGDisplayRemoveReconfigurationCallback(displays_changed, NULL);
    displays = spaces = nil;
    visible = nil;
    hidden_windows = nil;
    would_show = nil;
}

void spaces_scan(void) {
    tell_changes(@{}, displays);
    tell_changes(@{}, spaces);
}

// MARK: Windows

static CGDirectDisplayID display_under(CGRect bounds) {
    CGDirectDisplayID best = 0;
    CGFloat most = 0;
    for (NSNumber *number in displays) {
        RawEvent display = unboxed(displays[number]);
        CGRect shared = CGRectIntersection(bounds, CGRectMake(display.x, display.y, display.width, display.height));
        CGFloat area = CGRectIsNull(shared) ? 0 : shared.size.width * shared.size.height;
        if (area > most) {
            most = area;
            best = number.unsignedIntValue;
        }
    }
    return best;
}

void spaces_place(NSArray<Window *> *windows) {
    BOOL strange = NO;
    PRIVATE_CALL(CFArrayRef, SLSCopySpacesForWindows, int, int, CFArrayRef);
    NSMutableDictionary<NSNumber *, Window *> *by_number = [NSMutableDictionary dictionary];
    for (Window *window in windows) by_number[@(window->number)] = window;
    for (NSDictionary *described in describe(by_number.allKeys)) {
        CGRect bounds = CGRectZero;
        CGRectMakeWithDictionaryRepresentation((__bridge CFDictionaryRef)described[(id)kCGWindowBounds], &bounds);
        Window *window = by_number[described[(id)kCGWindowNumber]];
        if (window) window->display = display_under(bounds);
    }
    for (Window *window in windows) {
        // 7 asks about every kind of Space.
        NSArray<NSNumber *> *on = !SLSCopySpacesForWindows ? nil
            : CFBridgingRelease(SLSCopySpacesForWindows(connection(), 7, (__bridge CFArrayRef)@[@(window->number)]));
        NSMutableSet<NSNumber *> *mine = [NSMutableSet set];
        for (NSNumber *part in on) [mine addObject:tiles[part] ?: part];
        window->everywhere = mine.count > 1;
        window->space = mine.count == 1 ? mine.allObjects.firstObject.unsignedLongLongValue : 0;
        window->out_of_sight = mine.count > 0;
        window->strange = NO;
        for (NSNumber *space in mine) {
            window->out_of_sight = window->out_of_sight && ![visible containsObject:space];
            window->strange = window->strange || !spaces[space];
        }
        strange = strange || window->strange;
    }
    // A Space that the user just made, which macOS announces only when it shows.
    if (strange && uptime() - spaces_read > 0.5) {
        spaces_refresh();
        spaces_place(windows);
    }
}

BOOL spaces_hide(Window *window) { return window->out_of_sight && (window->strange || window->everywhere || !spaces_tab_behind(window, NO)); }

NSSet<NSNumber *> *spaces_existing(NSSet<NSNumber *> *numbers) {
    NSMutableSet *existing = [NSMutableSet set];
    for (NSDictionary *window in describe(numbers.allObjects)) [existing addObject:window[(id)kCGWindowNumber]];
    return existing;
}

NSSet<NSNumber *> *spaces_hidden_windows(pid_t pid) {
    read_hidden_windows();
    return hidden_windows[@(pid)] ?: [NSSet set];
}

BOOL spaces_tab_behind(Window *window, BOOL app_hidden) {
    read_hidden_windows();
    return would_show && !window->minimized && !app_hidden && ![would_show containsObject:@(window->number)];
}
