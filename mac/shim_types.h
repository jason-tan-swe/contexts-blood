// Generated from mac/wire/wire.blood. To change it, edit that file and run: blood run mac.header.main
#ifndef SHIM_TYPES_H
#define SHIM_TYPES_H
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

typedef uint32_t EventCode;
enum { EventCode_Started = 0, EventCode_Ready = 1, EventCode_Lost = 2, EventCode_AppUpdated = 3, EventCode_AppClosed = 4, EventCode_AppFocused = 5, EventCode_AppStalled = 6, EventCode_AppBadge = 7, EventCode_WindowUpdated = 8, EventCode_WindowClosed = 9, EventCode_WindowFocused = 10, EventCode_SpaceUpdated = 11, EventCode_SpaceClosed = 12, EventCode_DisplayUpdated = 13, EventCode_DisplayClosed = 14, EventCode_ModifiersChanged = 15, EventCode_Touched = 16, EventCode_WatchChanged = 17, EventCode_PermissionChanged = 18, EventCode_SecureInputChanged = 19, EventCode_SystemShortcutChanged = 20, EventCode_LoginItemChanged = 21, EventCode_Slept = 22, EventCode_Woke = 23, EventCode_Done = 24 };
_Static_assert(sizeof(EventCode) == 4, "EventCode: size");
_Static_assert(_Alignof(EventCode) == 4, "EventCode: align");

typedef uint32_t CommandCode;
enum { CommandCode_Rescan = 0, CommandCode_RaiseWindow = 1, CommandCode_CloseWindow = 2, CommandCode_MinimizeWindow = 3, CommandCode_ActivateApp = 4, CommandCode_HideApp = 5, CommandCode_QuitApp = 6, CommandCode_SetSystemShortcut = 7, CommandCode_SetWatch = 8, CommandCode_SetBadges = 9, CommandCode_HoldScroll = 10, CommandCode_HoldKeys = 11, CommandCode_UseInputSource = 12, CommandCode_SetLoginItem = 13, CommandCode_OpenPermissionSettings = 14 };
_Static_assert(sizeof(CommandCode) == 4, "CommandCode: size");
_Static_assert(_Alignof(CommandCode) == 4, "CommandCode: align");

typedef uint32_t ShortcutCode;
enum { ShortcutCode_NextApp = 0, ShortcutCode_PreviousApp = 1, ShortcutCode_NextWindow = 2, ShortcutCode_Spotlight = 3 };
_Static_assert(sizeof(ShortcutCode) == 4, "ShortcutCode: size");
_Static_assert(_Alignof(ShortcutCode) == 4, "ShortcutCode: align");

typedef uint32_t WatchCode;
enum { WatchCode_Modifiers = 0, WatchCode_Touches = 1 };
_Static_assert(sizeof(WatchCode) == 4, "WatchCode: size");
_Static_assert(_Alignof(WatchCode) == 4, "WatchCode: align");

typedef uint32_t TouchCode;
enum { TouchCode_Began = 0, TouchCode_Moved = 1, TouchCode_Ended = 2, TouchCode_Cancelled = 3 };
_Static_assert(sizeof(TouchCode) == 4, "TouchCode: size");
_Static_assert(_Alignof(TouchCode) == 4, "TouchCode: align");

typedef uint32_t OutcomeCode;
enum { OutcomeCode_Ok = 0, OutcomeCode_Gone = 1, OutcomeCode_TimedOut = 2, OutcomeCode_Refused = 3, OutcomeCode_Unsupported = 4 };
_Static_assert(sizeof(OutcomeCode) == 4, "OutcomeCode: size");
_Static_assert(_Alignof(OutcomeCode) == 4, "OutcomeCode: align");

enum { FLAG_ON = 1, FLAG_HIDDEN = 2, FLAG_MINIMIZED = 4, FLAG_FULLSCREEN = 8, FLAG_EVERY_SPACE = 16 };

enum { TEXT_MAX = 4096, MAX_HOLD_KEYS_MS = 1000 };

enum { LEFT_COMMAND = 1, RIGHT_COMMAND = 2, LEFT_OPTION = 4, RIGHT_OPTION = 8, LEFT_CONTROL = 16, RIGHT_CONTROL = 32, LEFT_SHIFT = 64, RIGHT_SHIFT = 128, FN_KEY = 256 };

typedef struct RawEvent {
    uint32_t kind;
    uint32_t flags;
    uint64_t id;
    uint64_t space;
    uint64_t time_ns;
    int32_t owner;
    uint32_t display;
    uint32_t tabs;
    uint32_t code;
    float x;
    float y;
    float width;
    float height;
    uint32_t text0;
    uint32_t text1;
    uint32_t text2;
    uint32_t pad;
} RawEvent;
_Static_assert(sizeof(RawEvent) == 80, "RawEvent: size");
_Static_assert(_Alignof(RawEvent) == 8, "RawEvent: align");
_Static_assert(offsetof(RawEvent, kind) == 0, "RawEvent.kind: offset");
_Static_assert(offsetof(RawEvent, flags) == 4, "RawEvent.flags: offset");
_Static_assert(offsetof(RawEvent, id) == 8, "RawEvent.id: offset");
_Static_assert(offsetof(RawEvent, space) == 16, "RawEvent.space: offset");
_Static_assert(offsetof(RawEvent, time_ns) == 24, "RawEvent.time_ns: offset");
_Static_assert(offsetof(RawEvent, owner) == 32, "RawEvent.owner: offset");
_Static_assert(offsetof(RawEvent, display) == 36, "RawEvent.display: offset");
_Static_assert(offsetof(RawEvent, tabs) == 40, "RawEvent.tabs: offset");
_Static_assert(offsetof(RawEvent, code) == 44, "RawEvent.code: offset");
_Static_assert(offsetof(RawEvent, x) == 48, "RawEvent.x: offset");
_Static_assert(offsetof(RawEvent, y) == 52, "RawEvent.y: offset");
_Static_assert(offsetof(RawEvent, width) == 56, "RawEvent.width: offset");
_Static_assert(offsetof(RawEvent, height) == 60, "RawEvent.height: offset");
_Static_assert(offsetof(RawEvent, text0) == 64, "RawEvent.text0: offset");
_Static_assert(offsetof(RawEvent, text1) == 68, "RawEvent.text1: offset");
_Static_assert(offsetof(RawEvent, text2) == 72, "RawEvent.text2: offset");
_Static_assert(offsetof(RawEvent, pad) == 76, "RawEvent.pad: offset");

typedef struct RawCommand {
    CommandCode kind;
    uint32_t code;
    uint64_t id;
    uint32_t on;
    uint32_t pad;
} RawCommand;
_Static_assert(sizeof(RawCommand) == 24, "RawCommand: size");
_Static_assert(_Alignof(RawCommand) == 8, "RawCommand: align");
_Static_assert(offsetof(RawCommand, kind) == 0, "RawCommand.kind: offset");
_Static_assert(offsetof(RawCommand, code) == 4, "RawCommand.code: offset");
_Static_assert(offsetof(RawCommand, id) == 8, "RawCommand.id: offset");
_Static_assert(offsetof(RawCommand, on) == 16, "RawCommand.on: offset");
_Static_assert(offsetof(RawCommand, pad) == 20, "RawCommand.pad: offset");

#endif
