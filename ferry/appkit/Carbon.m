/* SPDX-License-Identifier: GPL-3.0-or-later
 * The few Carbon and Accessibility calls that Cocoa apps still make, served
 * from AppKit's file (Carbon links here, as Cocoa does), written from
 * Apple's public documentation of each call.
 *
 * - Global hotkeys (RegisterEventHotKey), from freemac 1.215 (Ferry
 *   0.41.0): on freemac's own compositor, Strata registers the combination
 *   (AWayfire.m) and each press reaches the app's Carbon event handlers as
 *   kEventHotKeyPressed and then kEventHotKeyReleased, and its global event
 *   monitors (NSEvent.m) as a key-down. Only the combinations the app
 *   registered are ever seen, never other keys. Elsewhere (no Wayfire, or a
 *   Wayfire without Strata) a hotkey is accepted but never pressed, as
 *   before: Wayland doesn't let one app see the keys pressed in another.
 * - Keyboard layouts (TIS..., UCKeyTranslate), from freemac 1.221 (Ferry
 *   0.45.0): the current input source is the layout Strata has selected;
 *   while it is English (US) its key layout data lets UCKeyTranslate turn
 *   key codes into characters (with Shift, Caps Lock and Control). Other
 *   layouts have no layout data, and apps then fall back to their own
 *   tables.
 * - Accessibility (AX...), from freemac 1.215 (Ferry 0.41.0): enough of
 *   the API for a window manager such as Spectacle or ShiftIt to find the
 *   focused app and its focused window, read their titles and move and
 *   resize the window, through Wayfire's window-rules calls. As on a Mac,
 *   this needs the user's say: AXIsProcessTrustedWithOptions with the
 *   prompt option asks once (freemac-allow-control, from freemac's shell),
 *   the answer is kept in ~/.config/freemac/window-control.json, and Dials >
 *   Privacy & Security can turn it off again. Until then every call answers
 *   kAXErrorAPIDisabled, as a Mac does before the user allows the app.
 * - Processes (GetCurrentProcess, TransformProcessType...): the process
 *   itself only. */
#import "AInternal.h"
#import "AWayfire.h"
#include <Carbon/Carbon.h>
#include <math.h>
#include <errno.h>
#include <signal.h>
#include <unistd.h>

/* Something to hand out where Carbon hands out an opaque reference. */
@interface ACarbonRef : NSObject
@end
@implementation ACarbonRef
@end

/* ---- the Carbon Event Manager, as far as hotkeys need it ------------------------ */

@interface ACarbonTarget : NSObject {
@public
    NSMutableArray *handlers;    /* the newest first, as Carbon calls them */
}
@end
@implementation ACarbonTarget
- (instancetype)init
{
    if ((self = [super init]))
        handlers = [[NSMutableArray alloc] init];
    return self;
}
@end

@interface ACarbonHandler : NSObject {
@public
    EventHandlerUPP proc;
    void *userData;
    NSMutableData *types;
    ACarbonTarget *target;       /* not retained: the target keeps the handler */
}
@end
@implementation ACarbonHandler
- (BOOL)wantsClass:(UInt32)cls kind:(UInt32)kind
{
    const EventTypeSpec *t = [types bytes];
    for (NSUInteger i = 0; i < [types length] / sizeof *t; i++)
        if (t[i].eventClass == cls && t[i].eventKind == kind)
            return YES;
    return NO;
}
- (void)dealloc
{
    [types release];
    [super dealloc];
}
@end

@interface ACarbonEvent : NSObject {
@public
    UInt32 cls, kind;
    EventHotKeyID hotKey;
    EventTime time;
    NSMutableDictionary *params; /* name: @[type, bytes], from SetEventParameter */
}
@end
@implementation ACarbonEvent
- (void)dealloc
{
    [params release];
    [super dealloc];
}
@end

/* What a handler is given as its call reference: where it is in the chain,
 * so that CallNextEventHandler can go on from there. */
@interface ACarbonCall : NSObject {
@public
    NSArray *chain;
    NSUInteger index;
    BOOL passedOn;
}
@end
@implementation ACarbonCall
- (void)dealloc
{
    [chain release];
    [super dealloc];
}
@end

static ACarbonTarget *application_target, *dispatcher_target, *monitor_target;

static ACarbonTarget *named_target(ACarbonTarget **slot)
{
    if (!*slot)
        *slot = [[ACarbonTarget alloc] init];
    return *slot;
}

EventTargetRef GetApplicationEventTarget(void) { return (EventTargetRef)named_target(&application_target); }
EventTargetRef GetEventDispatcherTarget(void) { return (EventTargetRef)named_target(&dispatcher_target); }
EventTargetRef GetEventMonitorTarget(void) { return (EventTargetRef)named_target(&monitor_target); }

EventHandlerUPP NewEventHandlerUPP(EventHandlerProcPtr proc) { return proc; }
void DisposeEventHandlerUPP(EventHandlerUPP upp) {}
OSStatus InvokeEventHandlerUPP(EventHandlerCallRef call, EventRef event, void *userData, EventHandlerUPP upp)
{
    return upp ? upp(call, event, userData) : eventNotHandledErr;
}

static BOOL is_target(void *target)
{
    return target && (target == application_target || target == dispatcher_target || target == monitor_target);
}

OSStatus InstallEventHandler(EventTargetRef target, EventHandlerUPP proc, ItemCount count, const EventTypeSpec *types,
                             void *userData, EventHandlerRef *outRef)
{
    ACarbonHandler *h = [[ACarbonHandler alloc] init];
    h->proc = proc;
    h->userData = userData;
    h->types = [[NSMutableData alloc] initWithBytes:types length:types ? count * sizeof *types : 0];
    /* a window's target or another of Carbon's is accepted; only the three
     * above are ever sent anything */
    if (is_target(target)) {
        h->target = (ACarbonTarget *)target;
        [h->target->handlers insertObject:h atIndex:0];
        [h release];
    }
    if (outRef)
        *outRef = (EventHandlerRef)h;
    return noErr;
}
OSStatus RemoveEventHandler(EventHandlerRef ref)
{
    ACarbonHandler *h = (ACarbonHandler *)ref;
    if (!h)
        return paramErr;
    if (h->target)
        [h->target->handlers removeObjectIdenticalTo:h];
    else
        [h release];
    return noErr;
}
OSStatus AddEventTypesToHandler(EventHandlerRef ref, ItemCount count, const EventTypeSpec *types)
{
    if (!ref || (count && !types))
        return paramErr;
    [((ACarbonHandler *)ref)->types appendBytes:types length:count * sizeof *types];
    return noErr;
}
OSStatus RemoveEventTypesFromHandler(EventHandlerRef ref, ItemCount count, const EventTypeSpec *types)
{
    if (!ref || (count && !types))
        return paramErr;
    NSMutableData *kept = [NSMutableData data];
    const EventTypeSpec *have = [((ACarbonHandler *)ref)->types bytes];
    for (NSUInteger i = 0; i < [((ACarbonHandler *)ref)->types length] / sizeof *have; i++) {
        BOOL drop = NO;
        for (UInt32 j = 0; j < count; j++)
            drop |= have[i].eventClass == types[j].eventClass && have[i].eventKind == types[j].eventKind;
        if (!drop)
            [kept appendBytes:&have[i] length:sizeof *have];
    }
    [((ACarbonHandler *)ref)->types setData:kept];
    return noErr;
}

/* Calls the chain's handlers from index on, until one handles the event
 * (answers anything but eventNotHandledErr) or passes it on itself. */
static OSStatus run_chain(NSArray *chain, NSUInteger from, ACarbonEvent *event)
{
    for (NSUInteger i = from; i < [chain count]; i++) {
        ACarbonHandler *h = chain[i];
        if (!h->proc)
            continue;
        ACarbonCall *call = [[ACarbonCall alloc] init];
        call->chain = [chain retain];
        call->index = i;
        OSStatus r = eventNotHandledErr;
        A_REPORTING(r = h->proc((EventHandlerCallRef)call, (EventRef)event, h->userData);)
        BOOL passed = call->passedOn;
        [call release];
        if (passed || r != eventNotHandledErr)
            return r;
    }
    return eventNotHandledErr;
}

OSStatus CallNextEventHandler(EventHandlerCallRef ref, EventRef event)
{
    ACarbonCall *call = (ACarbonCall *)ref;
    if (!call || !event)
        return paramErr;
    call->passedOn = YES;
    return run_chain(call->chain, call->index + 1, (ACarbonEvent *)event);
}

/* The event dispatcher's handlers see an event first, then its target's,
 * then the application's. */
static OSStatus send_carbon_event(ACarbonEvent *event, ACarbonTarget *target)
{
    NSMutableArray *chain = [NSMutableArray array];
    NSMutableArray *targets = [NSMutableArray array];
    for (ACarbonTarget *t in @[ named_target(&dispatcher_target), target ?: named_target(&application_target),
                                named_target(&application_target) ])
        if (![targets containsObject:t])
            [targets addObject:t];
    for (ACarbonTarget *t in targets)
        for (ACarbonHandler *h in t->handlers)
            if ([h wantsClass:event->cls kind:event->kind])
                [chain addObject:h];
    return [chain count] ? run_chain(chain, 0, event) : eventNotHandledErr;
}

OSStatus GetEventParameter(EventRef ref, EventParamName name, EventParamType type, EventParamType *outType,
                           ByteCount size, ByteCount *outSize, void *data)
{
    ACarbonEvent *event = (ACarbonEvent *)ref;
    if (!event || ![(id)event isKindOfClass:[ACarbonEvent class]])
        return paramErr;
    NSArray *set = event->params[@(name)];
    if (set) {
        EventParamType have = [set[0] unsignedIntValue];
        if (type != have && type != typeWildCard)
            return eventParameterNotFoundErr;
        NSData *bytes = set[1];
        if (outType)
            *outType = have;
        if (outSize)
            *outSize = [bytes length];
        if (data)
            memcpy(data, [bytes bytes], size < [bytes length] ? size : [bytes length]);
        return noErr;
    }
    if (event->cls == kEventClassKeyboard && name == kEventParamDirectObject &&
        (type == typeEventHotKeyID || type == typeWildCard)) {
        if (outType)
            *outType = typeEventHotKeyID;
        if (outSize)
            *outSize = sizeof(EventHotKeyID);
        if (data)
            memcpy(data, &event->hotKey, size < sizeof(EventHotKeyID) ? size : sizeof(EventHotKeyID));
        return noErr;
    }
    return eventParameterNotFoundErr;
}
UInt32 GetEventClass(EventRef ref)
{
    return ref && [(id)ref isKindOfClass:[ACarbonEvent class]] ? ((ACarbonEvent *)ref)->cls : 0;
}
UInt32 GetEventKind(EventRef ref)
{
    return ref && [(id)ref isKindOfClass:[ACarbonEvent class]] ? ((ACarbonEvent *)ref)->kind : 0;
}
EventTime GetEventTime(EventRef ref)
{
    return ref && [(id)ref isKindOfClass:[ACarbonEvent class]] ? ((ACarbonEvent *)ref)->time : 0;
}
EventRef RetainEvent(EventRef ref) { return (EventRef)[(id)ref retain]; }
void ReleaseEvent(EventRef ref) { [(id)ref release]; }

/* Events a program makes itself, sent to its own handlers. There is one
 * event queue, the main thread's; an event posted to it reaches the
 * handlers from the main run loop. Events from the window system come
 * through AppKit, never through ReceiveNextEvent. */
EventTime GetCurrentEventTime(void) { return [[NSProcessInfo processInfo] systemUptime]; }

static BOOL is_event(EventRef ref) { return ref && [(id)ref isKindOfClass:[ACarbonEvent class]]; }

OSStatus CreateEvent(CFAllocatorRef allocator, UInt32 cls, UInt32 kind, EventTime when, EventAttributes flags,
                     EventRef *out)
{
    (void)allocator;
    (void)flags;
    if (!out)
        return paramErr;
    ACarbonEvent *e = [[ACarbonEvent alloc] init];
    e->cls = cls;
    e->kind = kind;
    e->time = when ? when : GetCurrentEventTime();
    *out = (EventRef)e;
    return noErr;
}

EventRef CopyEvent(EventRef ref)
{
    if (!is_event(ref))
        return NULL;
    ACarbonEvent *from = (ACarbonEvent *)ref, *e = [[ACarbonEvent alloc] init];
    e->cls = from->cls;
    e->kind = from->kind;
    e->hotKey = from->hotKey;
    e->time = from->time;
    e->params = [from->params mutableCopy];
    return (EventRef)e;
}

OSStatus SetEventParameter(EventRef ref, EventParamName name, EventParamType type, ByteCount size, const void *data)
{
    if (!is_event(ref) || (size && !data))
        return paramErr;
    ACarbonEvent *e = (ACarbonEvent *)ref;
    if (!e->params)
        e->params = [[NSMutableDictionary alloc] init];
    e->params[@(name)] = @[ @(type), [NSData dataWithBytes:data length:size] ];
    return noErr;
}

OSStatus SetEventTime(EventRef ref, EventTime when)
{
    if (!is_event(ref))
        return paramErr;
    ((ACarbonEvent *)ref)->time = when;
    return noErr;
}

static ACarbonRef *main_queue;
EventQueueRef GetMainEventQueue(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{ main_queue = [[ACarbonRef alloc] init]; });
    return (EventQueueRef)main_queue;
}
EventQueueRef GetCurrentEventQueue(void) { return [NSThread isMainThread] ? GetMainEventQueue() : NULL; }

OSStatus PostEventToQueue(EventQueueRef queue, EventRef ref, EventPriority priority)
{
    (void)priority;
    if (!queue || !is_event(ref))
        return paramErr;
    ACarbonEvent *e = [(id)ref retain];
    dispatch_async(dispatch_get_main_queue(), ^{
        send_carbon_event(e, nil);
        [e release];
    });
    return noErr;
}

OSStatus SendEventToEventTargetWithOptions(EventRef ref, EventTargetRef target, OptionBits options)
{
    (void)options;
    if (!is_event(ref))
        return paramErr;
    return send_carbon_event((ACarbonEvent *)ref, is_target(target) ? (ACarbonTarget *)target : nil);
}
OSStatus SendEventToEventTarget(EventRef ref, EventTargetRef target)
{
    return SendEventToEventTargetWithOptions(ref, target, 0);
}

/* No Carbon events come from outside, so there is never one to receive. */
OSStatus ReceiveNextEvent(ItemCount count, const EventTypeSpec *list, EventTimeout timeout, Boolean pull, EventRef *out)
{
    (void)count;
    (void)list;
    (void)pull;
    if (out)
        *out = NULL;
    if (timeout > 0 && timeout < 1)
        usleep((useconds_t)(timeout * 1e6));
    return -9875; /* eventLoopTimedOutErr */
}
EventRef GetCurrentEvent(void) { return NULL; }

/* Secure input (password fields): while any app has it on, Strata hands no
 * app's key tap a key (freemac 1.325), as on a Mac; an app that quits with
 * it on has it off. */
static int secure_input;
static void tell_strata_secure(BOOL on)
{
    if (!AWayfireAvailable())
        return;
    NSString *socket = AWayfireEventSocket();
    if (socket)
        AWayfireCall(@"strata/secure-input", @{@"socket" : socket, @"on" : @(on)});
}
OSStatus EnableSecureEventInput(void)
{
    if (secure_input++ == 0)
        tell_strata_secure(YES);
    return noErr;
}
OSStatus DisableSecureEventInput(void)
{
    if (secure_input && --secure_input == 0)
        tell_strata_secure(NO);
    return noErr;
}
Boolean IsSecureEventInputEnabled(void) { return secure_input > 0; }

OSStatus SetApplicationIsDaemon(Boolean daemon) { (void)daemon; return noErr; }

/* Text input documents. An app has one active document, the text it is
 * typing into; a program sets properties on it, such as the keyboard
 * layouts allowed while a password is typed. Input methods here don't
 * read them, but they are kept, so that one set can be read back and
 * removed. Firefox and Thunderbird ask for the active document as a
 * password field takes the keyboard, and ended when there was no such
 * call (freemac 1.448). */
#define TSM_PROPERTIES 16
static struct { OSType tag; UInt32 size; void *data; } tsm_property[TSM_PROPERTIES];
static char tsm_document;   /* its address is the document */

void *TSMGetActiveDocument(void) { return &tsm_document; }

static int tsm_find(OSType tag)
{
    for (int i = 0; i < TSM_PROPERTIES; i++)
        if (tsm_property[i].data && tsm_property[i].tag == tag)
            return i;
    return -1;
}
OSStatus TSMSetDocumentProperty(void *doc, OSType tag, UInt32 size, void *data)
{
    if (!doc || (size && !data))
        return paramErr;
    int i = tsm_find(tag);
    for (int k = 0; i < 0 && k < TSM_PROPERTIES; k++)
        if (!tsm_property[k].data)
            i = k;
    if (i < 0)
        return memFullErr;
    void *copy = malloc(size ? size : 1);
    if (!copy)
        return memFullErr;
    if (size)
        memcpy(copy, data, size);
    free(tsm_property[i].data);
    tsm_property[i].tag = tag;
    tsm_property[i].size = size;
    tsm_property[i].data = copy;
    return noErr;
}
OSStatus TSMGetDocumentProperty(void *doc, OSType tag, UInt32 size, UInt32 *actual, void *data)
{
    int i = doc ? tsm_find(tag) : -1;
    if (i < 0)
        return -2528;   /* tsmDocPropertyNotFoundErr */
    if (actual)
        *actual = tsm_property[i].size;
    if (data && size < tsm_property[i].size)
        return -2529;   /* tsmDocPropertyBufferTooSmallErr */
    if (data)
        memcpy(data, tsm_property[i].data, tsm_property[i].size);
    return noErr;
}
OSStatus TSMRemoveDocumentProperty(void *doc, OSType tag)
{
    int i = doc ? tsm_find(tag) : -1;
    if (i < 0)
        return -2528;
    free(tsm_property[i].data);
    tsm_property[i].data = NULL;
    return noErr;
}

/* The last keyboard used: the same kind LMGetKbdType gives. */
uint8_t LMGetKbdLast(void) { return 40; }

/* Zoom (an accessibility feature) is never on here. */
Boolean UAZoomEnabled(void) { return false; }
OSStatus UAZoomChangeFocus(const CGRect *rect, const CGRect *highlight, UInt32 type)
{
    (void)rect; (void)highlight; (void)type;
    return noErr;
}

OSStatus CopySymbolicHotKeys(CFArrayRef *out)
{
    if (out)
        *out = (CFArrayRef)[[NSArray alloc] init];
    return noErr;
}

/* ---- global hotkeys --------------------------------------------------------------- */

@interface ACarbonHotKey : NSObject {
@public
    UInt32 keyCode, modifiers;
    EventHotKeyID hotKeyID;
    ACarbonTarget *target;
    int64_t strataID, tag;
}
@end
@implementation ACarbonHotKey
@end

static NSMutableDictionary *hotkeys;        /* tag -> ACarbonHotKey */
static int64_t next_tag = 1;

/* A Mac virtual key code's Linux key number (AMacKeyCode, read backwards). */
static int linux_key_for(UInt32 mac)
{
    static int16_t table[128];
    static BOOL made;
    if (!made) {
        for (int i = 0; i < 128; i++)
            table[i] = -1;
        for (int key = 1; key < 128; key++) {
            unsigned short code = AMacKeyCode((uint16_t)(key + 8));
            if (code < 128 && table[code] < 0)
                table[code] = (int16_t)key;
        }
        table[0] = 30;     /* A */
        made = YES;
    }
    return mac < 128 ? table[mac] : -1;
}

static NSArray *modifier_names(UInt32 m)
{
    NSMutableArray *names = [NSMutableArray array];
    if (m & cmdKey)
        [names addObject:@"command"];
    if (m & (optionKey | (1 << 14)))       /* rightOptionKey */
        [names addObject:@"option"];
    if (m & (controlKey | (1 << 15)))      /* rightControlKey */
        [names addObject:@"control"];
    if (m & (shiftKey | (1 << 13)))        /* rightShiftKey */
        [names addObject:@"shift"];
    return names;
}

static NSEventModifierFlags flags_for(UInt32 m)
{
    NSEventModifierFlags f = 0;
    if (m & cmdKey)
        f |= NSEventModifierFlagCommand;
    if (m & (optionKey | (1 << 14)))
        f |= NSEventModifierFlagOption;
    if (m & (controlKey | (1 << 15)))
        f |= NSEventModifierFlagControl;
    if (m & (shiftKey | (1 << 13)))
        f |= NSEventModifierFlagShift;
    return f;
}

/* The characters a key types, for the key-down a global monitor is given:
 * the letters, digits and function keys hotkeys are made of. */
static NSString *characters_for(UInt32 mac)
{
    static const char ansi[0x33] = "asdfhgzxcv\0bqweryt123465=97-80]ou[ip\rlj'k;\\,/nm.\t `";
    unichar c = 0;
    switch (mac) {
    case 0x7B: c = NSLeftArrowFunctionKey; break;
    case 0x7C: c = NSRightArrowFunctionKey; break;
    case 0x7D: c = NSDownArrowFunctionKey; break;
    case 0x7E: c = NSUpArrowFunctionKey; break;
    case 0x73: c = NSHomeFunctionKey; break;
    case 0x77: c = NSEndFunctionKey; break;
    case 0x74: c = NSPageUpFunctionKey; break;
    case 0x79: c = NSPageDownFunctionKey; break;
    case 0x33: c = NSDeleteCharacter; break;
    case 0x35: c = 0x1b; break;
    case 0x7A: c = NSF1FunctionKey; break;
    case 0x78: c = NSF2FunctionKey; break;
    case 0x63: c = NSF3FunctionKey; break;
    case 0x76: c = NSF4FunctionKey; break;
    case 0x60: c = NSF5FunctionKey; break;
    case 0x61: c = NSF6FunctionKey; break;
    case 0x62: c = NSF7FunctionKey; break;
    case 0x64: c = NSF8FunctionKey; break;
    case 0x65: c = NSF9FunctionKey; break;
    case 0x6D: c = NSF10FunctionKey; break;
    case 0x67: c = NSF11FunctionKey; break;
    case 0x6F: c = NSF12FunctionKey; break;
    default:
        if (mac < sizeof ansi)
            c = (unsigned char)ansi[mac];
    }
    return c ? [NSString stringWithCharacters:&c length:1] : @"";
}

static void hotkey_pressed(int64_t tag)
{
    ACarbonHotKey *hk = [[hotkeys[@(tag)] retain] autorelease];
    if (getenv("FERRY_HOTKEY_TRACE"))
        fprintf(stderr, "hotkey %lld pressed (%s)\n", (long long)tag, hk ? "known" : "unknown");
    if (!hk)
        return;
    /* its modifiers count as held until Strata says they are let go, and
     * the app sees them go down before its shortcut comes */
    ACGEventTapsModifiersPressed((CGEventFlags)flags_for(hk->modifiers));
    EventTime now = [[NSProcessInfo processInfo] systemUptime];
    for (UInt32 kind = kEventHotKeyPressed; kind <= kEventHotKeyReleased; kind++) {
        ACarbonEvent *event = [[ACarbonEvent alloc] init];
        event->cls = kEventClassKeyboard;
        event->kind = kind;
        event->hotKey = hk->hotKeyID;
        event->time = now;
        send_carbon_event(event, hk->target);
        [event release];
    }
    NSString *chars = characters_for(hk->keyCode);
    for (NSEventType type = NSEventTypeKeyDown; type <= NSEventTypeKeyUp; type++) {
        NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:flags_for(hk->modifiers)
                                     timestamp:now windowNumber:0 context:nil characters:chars
                   charactersIgnoringModifiers:chars isARepeat:NO keyCode:(unsigned short)hk->keyCode];
        AGlobalMonitorsDeliver(e);
    }
    AWindowsNeedUpdate();
}

/* The hotkey's Command, Option and Control keys were let go: a switcher
 * that stays open while they are held (AltTab) learns it from its event
 * tap (CGServices.m; freemac 1.299). */
static void hotkey_released(int64_t tag)
{
    ACarbonHotKey *hk = hotkeys[@(tag)];
    if (getenv("FERRY_HOTKEY_TRACE"))
        fprintf(stderr, "hotkey %lld released (%s)\n", (long long)tag, hk ? "known" : "unknown");
    if (!hk)
        return;
    ACGEventTapsModifiersReleased((CGEventFlags)flags_for(hk->modifiers));
    AWindowsNeedUpdate();
}

static void hotkeys_unavailable(void)
{
    AWarnOnce("global keyboard shortcuts (the app's shortcut is kept but never pressed)");
}

OSStatus RegisterEventHotKey(UInt32 keyCode, UInt32 modifiers, EventHotKeyID hotKeyID, EventTargetRef target,
                             OptionBits options, EventHotKeyRef *outRef)
{
    if (outRef)
        *outRef = NULL;
    ACarbonHotKey *hk = [[ACarbonHotKey alloc] init];
    hk->keyCode = keyCode;
    hk->modifiers = modifiers;
    hk->hotKeyID = hotKeyID;
    hk->target = is_target(target) ? (ACarbonTarget *)target : named_target(&application_target);
    hk->tag = next_tag++;
    int key = linux_key_for(keyCode);
    NSString *socket = AWayfireAvailable() ? AWayfireHotkeySocket(hotkey_pressed) : nil;
    AWayfireSetHotkeyReleaseHandler(hotkey_released);
    if (!socket) {
        hotkeys_unavailable();
    } else if (key < 0) {
        [hk release];
        return eventHotKeyInvalidErr;
    } else {
        id reply = AWayfireCall(@"strata/hotkeys/register", @{
            @"key" : @(key),
            @"modifiers" : modifier_names(modifiers),
            @"socket" : socket,
            @"tag" : @(hk->tag),
        });
        NSString *error = AWayfireError(reply);
        if (getenv("FERRY_HOTKEY_TRACE"))
            fprintf(stderr, "hotkey %lld: key %u (linux %d) mods 0x%x -> %s\n", (long long)hk->tag,
                    (unsigned)keyCode, key, (unsigned)modifiers, error ? error.UTF8String : "ok");
        if ([error isEqual:@"taken"]) {
            [hk release];
            return eventHotKeyExistsErr;
        }
        if (error && [error hasPrefix:@"No such method"]) {
            hotkeys_unavailable();      /* a Wayfire without Strata */
        } else if (error) {
            [hk release];
            return eventHotKeyInvalidErr;
        } else {
            hk->strataID = [reply[@"id"] longLongValue];
            if (!hotkeys)
                hotkeys = [[NSMutableDictionary alloc] init];
            hotkeys[@(hk->tag)] = hk;
        }
    }
    if (outRef)
        *outRef = (EventHotKeyRef)hk;
    else
        [hk autorelease];
    return noErr;
}

OSStatus UnregisterEventHotKey(EventHotKeyRef ref)
{
    ACarbonHotKey *hk = (ACarbonHotKey *)ref;
    if (!hk)
        return paramErr;
    if (hk->strataID)
        AWayfireCall(@"strata/hotkeys/unregister", @{@"id" : @(hk->strataID)});
    [hotkeys removeObjectForKey:@(hk->tag)];
    [hk release];
    return noErr;
}

/* ---- keyboard input sources (freemac 1.221, Ferry 0.45.0) ---------------------------
 * The current input source is the keyboard layout Strata says is selected
 * (English (US) when there is no Strata to ask). An English (US) source
 * carries key layout data in the form Apple documents for a 'uchr'
 * resource, which a program may read itself: Flameshot's QHotkey looks
 * through its key tables for the key that types a shortcut's letter
 * (freemac 1.351). It holds four tables of what each key types: plain,
 * with Shift, with Caps Lock and with Control; UCKeyTranslate knows the
 * data by Ferry's mark after the header and answers from the rules below,
 * which also made the tables. */

@interface ATISInputSource : NSObject {
@public
    NSDictionary *properties;
}
@end
@implementation ATISInputSource
- (void)dealloc
{
    [properties release];
    [super dealloc];
}
- (NSString *)description { return [NSString stringWithFormat:@"<TISInputSource %@>", properties[@"id"]]; }
@end

#define LAYOUT_MARK 0x46525553u /* "FRUS" */
#define LAYOUT_TABLES 4
#define LAYOUT_MODIFIER_STATES 32   /* Command, Shift, Caps Lock, Option, Control */
struct ferry_key_layout {
    UCKeyboardLayout header;
    uint32_t mark, version;
    struct {
        UInt16 format, defaultTableNum;
        UInt32 modifiersCount;
        UInt8 tableNum[LAYOUT_MODIFIER_STATES];
    } modifiers;
    struct {
        UInt32 format;  /* the format, then the size of a table, as two UInt16s */
        UInt32 count;
        UInt32 offsets[LAYOUT_TABLES];
    } index;
    UInt16 tables[LAYOUT_TABLES][128];
};

/* What each key of an English (US) keyboard types without Shift, by Mac key
 * code; keys that type nothing printable are 0. */
static const unsigned char us_plain[128] = {
    [0x00] = 'a', [0x01] = 's', [0x02] = 'd', [0x03] = 'f', [0x04] = 'h', [0x05] = 'g', [0x06] = 'z', [0x07] = 'x',
    [0x08] = 'c', [0x09] = 'v', [0x0A] = 0xa7, [0x0B] = 'b', [0x0C] = 'q', [0x0D] = 'w', [0x0E] = 'e',
    [0x0F] = 'r', [0x10] = 'y', [0x11] = 't', [0x12] = '1', [0x13] = '2', [0x14] = '3', [0x15] = '4',
    [0x16] = '6', [0x17] = '5', [0x18] = '=', [0x19] = '9', [0x1A] = '7', [0x1B] = '-', [0x1C] = '8',
    [0x1D] = '0', [0x1E] = ']', [0x1F] = 'o', [0x20] = 'u', [0x21] = '[', [0x22] = 'i', [0x23] = 'p',
    [0x25] = 'l', [0x26] = 'j', [0x27] = '\'', [0x28] = 'k', [0x29] = ';', [0x2A] = '\\', [0x2B] = ',',
    [0x2C] = '/', [0x2D] = 'n', [0x2E] = 'm', [0x2F] = '.', [0x32] = '`',
    [0x41] = '.', [0x43] = '*', [0x45] = '+', [0x4B] = '/', [0x4E] = '-', [0x51] = '=', [0x52] = '0',
    [0x53] = '1', [0x54] = '2', [0x55] = '3', [0x56] = '4', [0x57] = '5', [0x58] = '6', [0x59] = '7',
    [0x5B] = '8', [0x5C] = '9',
};
/* ... and with Shift, for the keys that aren't letters. */
static const char us_shifted_from[] = "1234567890-=[]\\;',./`", us_shifted_to[] = "!@#$%^&*()_+{}|:\"<>?~";

/* The control characters the other keys type, as a Mac's layouts give them. */
static UniChar us_special(UInt16 key)
{
    switch (key) {
    case 0x24: return 0x0D;                                    /* Return */
    case 0x4C: return 0x03;                                    /* Enter */
    case 0x30: return 0x09;                                    /* Tab */
    case 0x31: return ' ';
    case 0x33: return 0x08;                                    /* Delete */
    case 0x35: case 0x47: return 0x1B;                         /* Escape, keypad Clear */
    case 0x75: return 0x7F;                                    /* Forward Delete */
    case 0x73: return 0x01;                                    /* Home */
    case 0x77: return 0x04;                                    /* End */
    case 0x74: return 0x0B;                                    /* Page Up */
    case 0x79: return 0x0C;                                    /* Page Down */
    case 0x72: return 0x05;                                    /* Help */
    case 0x7B: return 0x1C;                                    /* the arrows */
    case 0x7C: return 0x1D;
    case 0x7E: return 0x1E;
    case 0x7D: return 0x1F;
    case 0x7A: case 0x78: case 0x63: case 0x76: case 0x60: case 0x61: case 0x62: case 0x64: case 0x65:
    case 0x6D: case 0x67: case 0x6F: case 0x69: case 0x6B: case 0x71: case 0x6A: case 0x40: case 0x4F:
    case 0x50: case 0x5A:
        return 0x10;                                           /* the function keys */
    default: return 0;
    }
}

static NSString *selected_layout_name(void)
{
    id reply = AWayfireCall(@"strata/input-source", nil);
    id names = [reply isKindOfClass:[NSDictionary class]] ? reply[@"names"] : nil;
    if (![names isKindOfClass:[NSArray class]] || ![names count])
        return @"English (US)";
    NSUInteger i = [reply[@"index"] unsignedIntegerValue];
    id name = i < [names count] ? names[i] : nil;
    return [name isKindOfClass:[NSString class]] ? name : @"English (US)";
}

static NSData *us_layout_data(void);

static ATISInputSource *make_source(NSString *name)
{
    ATISInputSource *src = [[ATISInputSource alloc] init];
    BOOL us = [name isEqual:@"English (US)"];
    NSMutableDictionary *p = [NSMutableDictionary dictionary];
    p[@"name"] = name;
    NSString *compact = [[name componentsSeparatedByCharactersInSet:[[NSCharacterSet alphanumericCharacterSet]
                                                                        invertedSet]] componentsJoinedByString:@""];
    p[@"id"] = us ? @"com.apple.keylayout.US" : [@"org.freemac.keylayout." stringByAppendingString:compact];
    p[@"languages"] = us ? @[ @"en" ] : @[];
    if (us)
        p[@"layout"] = us_layout_data();
    src->properties = [p copy];
    return src;
}

/* A Mac keeps one object for each input source, so a program may hold the
 * current one without retaining it (ShortcutRecorder does): each source is
 * made once and kept, and handed out retained (freemac 1.224). */
static ATISInputSource *source_named(NSString *name)
{
    static NSMutableDictionary *made;
    @synchronized([ATISInputSource class]) {
        if (!made)
            made = [[NSMutableDictionary alloc] init];
        ATISInputSource *src = made[name];
        if (!src) {
            src = make_source(name);
            made[name] = src;
            [src release];
        }
        return [src retain];
    }
}

static ATISInputSource *current_source(void) { return source_named(selected_layout_name()); }

TISInputSourceRef TISCopyCurrentKeyboardInputSource(void) { return (TISInputSourceRef)current_source(); }
TISInputSourceRef TISCopyCurrentKeyboardLayoutInputSource(void) { return (TISInputSourceRef)current_source(); }
/* Every layout freemac offers types Latin letters, so the current one is
 * also the current ASCII-capable one. */
TISInputSourceRef TISCopyCurrentASCIICapableKeyboardInputSource(void) { return (TISInputSourceRef)current_source(); }
TISInputSourceRef TISCopyCurrentASCIICapableKeyboardLayoutInputSource(void)
{
    return (TISInputSourceRef)current_source();
}
TISInputSourceRef TISCopyInputSourceForLanguage(CFStringRef language)
{
    NSString *l = (NSString *)language;
    if ([l isEqual:@"en"] || [l hasPrefix:@"en-"] || [l hasPrefix:@"en_"])
        return (TISInputSourceRef)source_named(@"English (US)");
    return NULL;
}

static NSArray *all_sources(void)
{
    NSMutableArray *list = [NSMutableArray array];
    id reply = AWayfireCall(@"strata/input-source", nil);
    id names = [reply isKindOfClass:[NSDictionary class]] ? reply[@"names"] : nil;
    if (![names isKindOfClass:[NSArray class]] || ![names count])
        names = @[ @"English (US)" ];
    for (id n in names)
        if ([n isKindOfClass:[NSString class]])
            [list addObject:[source_named(n) autorelease]];
    return list;
}

CFArrayRef TISCreateInputSourceList(CFDictionaryRef filter, Boolean includeAllInstalled)
{
    NSMutableArray *out = [[NSMutableArray alloc] init];
    NSDictionary *want = (NSDictionary *)filter;
    for (ATISInputSource *src in all_sources()) {
        BOOL ok = YES;
        for (id key in want) {
            id have = (id)TISGetInputSourceProperty((TISInputSourceRef)src, (CFStringRef)key);
            if (!have || ![have isEqual:want[key]])
                ok = NO;
        }
        if (ok)
            [out addObject:src];
    }
    return (CFArrayRef)out;
}

CFArrayRef TISCreateASCIICapableInputSourceList(void) { return TISCreateInputSourceList(NULL, false); }

/* Choosing the layout is the user's, in Topline. */
OSStatus TISSelectInputSource(TISInputSourceRef source) { return paramErr; }

CFTypeID TISInputSourceGetTypeID(void) { return (CFTypeID)(uintptr_t)[ATISInputSource class]; }

void *TISGetInputSourceProperty(TISInputSourceRef ref, CFStringRef key)
{
    ATISInputSource *src = (ATISInputSource *)ref;
    if (!src || ![src isKindOfClass:[ATISInputSource class]] || !key)
        return NULL;
    NSString *k = (NSString *)key;
    NSDictionary *p = src->properties;
    if ([k isEqual:(NSString *)kTISPropertyUnicodeKeyLayoutData])
        return p[@"layout"];
    if ([k isEqual:(NSString *)kTISPropertyInputSourceID])
        return p[@"id"];
    if ([k isEqual:(NSString *)kTISPropertyLocalizedName])
        return p[@"name"];
    if ([k isEqual:(NSString *)kTISPropertyInputSourceType])
        return (void *)kTISTypeKeyboardLayout;
    if ([k isEqual:(NSString *)kTISPropertyInputSourceCategory])
        return (void *)kTISCategoryKeyboardInputSource;
    if ([k isEqual:(NSString *)kTISPropertyInputSourceLanguages])
        return p[@"languages"];
    if ([k isEqual:(NSString *)kTISPropertyInputSourceIsASCIICapable] ||
        [k isEqual:(NSString *)kTISPropertyInputSourceIsEnabled] ||
        [k isEqual:(NSString *)kTISPropertyInputSourceIsSelectCapable] ||
        [k isEqual:(NSString *)kTISPropertyInputSourceIsEnableCapable])
        return (void *)kCFBooleanTrue;
    if ([k isEqual:(NSString *)kTISPropertyInputModeID])
        return NULL; /* a keyboard layout has no input mode */
    if ([k isEqual:(NSString *)kTISPropertyInputSourceIsSelected])
        return (void *)([p[@"name"] isEqual:selected_layout_name()] ? kCFBooleanTrue : kCFBooleanFalse);
    return NULL;
}

/* The characters a key types, from Ferry's English (US) layout data. The
 * modifier state is Carbon's modifier bits shifted right by 8. Option types
 * what the key types without it, and no key is a dead key. Caps Lock makes
 * letters capitals with or without Shift, as on a Mac. A key going up names
 * the same characters as going down, as a Mac's layouts do: Eclipse's SWT
 * asks with the key-up action for the key of a typed character, and its
 * shortcuts (Command-A in DBeaver's editor) go by that key (freemac 1.NEXT). */
/* What one English (US) key types with these modifiers, or 0. */
static UniChar us_key(UInt16 key, BOOL shift, BOOL caps, BOOL control, BOOL display)
{
    if (key >= 128)
        return 0;
    UniChar c = us_plain[key];
    if (!c)
        c = us_special(key);
    else if (c >= 'a' && c <= 'z') {
        if (control && !display)
            c = (UniChar)(c - 'a' + 1);
        else if (shift || caps)
            c = (UniChar)(c - 'a' + 'A');
    } else if (shift && key < 0x41) {
        const char *at = c < 128 ? strchr(us_shifted_from, (int)c) : NULL;
        if (at)
            c = (UniChar)(unsigned char)us_shifted_to[at - us_shifted_from];
        else if (c == 0xa7)
            c = 0xb1; /* the ISO key: section sign, and plus-minus with Shift */
    }
    return c;
}

static NSData *us_layout_data(void)
{
    struct ferry_key_layout *l = calloc(1, sizeof *l);
    l->header.keyLayoutHeaderFormat = kUCKeyLayoutHeaderFormat;
    l->header.keyboardTypeCount = 1;
    l->header.keyboardTypeList[0].keyboardTypeLast = 0xFF;
    l->header.keyboardTypeList[0].keyModifiersToTableNumOffset = offsetof(struct ferry_key_layout, modifiers);
    l->header.keyboardTypeList[0].keyToCharTableIndexOffset = offsetof(struct ferry_key_layout, index);
    l->mark = LAYOUT_MARK;
    l->version = 2;
    l->modifiers.format = kUCKeyModifiersToTableNumFormat;
    l->modifiers.modifiersCount = LAYOUT_MODIFIER_STATES;
    for (int m = 0; m < LAYOUT_MODIFIER_STATES; m++)    /* bits: Command 1, Shift 2, Caps Lock 4, Option 8, Control 16 */
        l->modifiers.tableNum[m] = (m & 16) ? 3 : (m & 2) ? 1 : (m & 4) ? 2 : 0;
    UInt16 format_and_size[2] = {kUCKeyToCharTableIndexFormat, 128};
    memcpy(&l->index.format, format_and_size, sizeof format_and_size);
    l->index.count = LAYOUT_TABLES;
    for (int t = 0; t < LAYOUT_TABLES; t++) {
        l->index.offsets[t] = (UInt32)(offsetof(struct ferry_key_layout, tables) + t * sizeof l->tables[0]);
        for (int k = 0; k < 128; k++) {
            UniChar c = us_key((UInt16)k, t == 1, t == 2, t == 3, NO);
            l->tables[t][k] = c ? c : 0xFFFF;   /* types nothing */
        }
    }
    return [NSData dataWithBytesNoCopy:l length:sizeof *l freeWhenDone:YES];
}

/* The characters a key types, from Ferry's English (US) layout data. The
 * modifier state is Carbon's modifier bits shifted right by 8. Option types
 * what the key types without it, and no key is a dead key. Caps Lock makes
 * letters capitals with or without Shift, as on a Mac. A key going up names
 * the same characters as going down, as a Mac's layouts do: Eclipse's SWT
 * asks with the key-up action for the key of a typed character, and its
 * shortcuts (Command-A in DBeaver's editor) go by that key (freemac 1.NEXT). */
OSStatus UCKeyTranslate(const UCKeyboardLayout *layoutPtr, UInt16 key, UInt16 action, UInt32 modifiers,
                        UInt32 kbdType, OptionBits options, UInt32 *deadKeyState, UniCharCount max,
                        UniCharCount *actualLength, UniChar *chars)
{
    const struct ferry_key_layout *layout = (const struct ferry_key_layout *)layoutPtr;
    if (actualLength)
        *actualLength = 0;
    if (!layout || layout->header.keyLayoutHeaderFormat != kUCKeyLayoutHeaderFormat || layout->mark != LAYOUT_MARK ||
        !deadKeyState || !actualLength || (max && !chars) || action > kUCKeyActionDisplay)
        return paramErr;
    *deadKeyState = 0;
    BOOL shift = (modifiers & ((shiftKey | rightShiftKey) >> 8)) != 0;
    BOOL caps = (modifiers & (alphaLock >> 8)) != 0;
    BOOL control = (modifiers & ((controlKey | rightControlKey) >> 8)) != 0;
    UniChar c = us_key(key, shift, caps, control, action == kUCKeyActionDisplay);
    if (!c || max < 1)
        return noErr;
    chars[0] = c;
    *actualLength = 1;
    return noErr;
}

/* freemac's input methods bring no keyboard layout of their own. */
TISInputSourceRef TISCopyInputMethodKeyboardLayoutOverride(void) { return NULL; }

/* What a key event's key types with other modifiers held: the current
 * layout's characters for its key code, as UCKeyTranslate gives them. */
@implementation NSEvent (FerryApplyingModifiers)
- (NSString *)charactersByApplyingModifiers:(NSEventModifierFlags)flags
{
    if ([self type] != NSEventTypeKeyDown && [self type] != NSEventTypeKeyUp)
        [NSException raise:NSInternalInconsistencyException format:@"not a key event"];
    TISInputSourceRef src = TISCopyCurrentKeyboardLayoutInputSource();
    CFDataRef data = src ? TISGetInputSourceProperty(src, kTISPropertyUnicodeKeyLayoutData) : NULL;
    if (!data) {
        if (src)
            CFRelease(src);
        return [self charactersIgnoringModifiers];
    }
    UInt32 mods = 0;
    if (flags & NSEventModifierFlagShift)
        mods |= shiftKey >> 8;
    if (flags & NSEventModifierFlagCapsLock)
        mods |= alphaLock >> 8;
    if (flags & NSEventModifierFlagControl)
        mods |= controlKey >> 8;
    if (flags & NSEventModifierFlagOption)
        mods |= optionKey >> 8;
    if (flags & NSEventModifierFlagCommand)
        mods |= cmdKey >> 8;
    UInt32 dead = 0;
    UniChar chars[8];
    UniCharCount n = 0;
    UCKeyTranslate((const UCKeyboardLayout *)CFDataGetBytePtr(data), [self keyCode], kUCKeyActionDown, mods,
                   LMGetKbdType(), kUCKeyTranslateNoDeadKeysMask, &dead, 8, &n, chars);
    CFRelease(src);
    return [NSString stringWithCharacters:chars length:n];
}
@end

/* An ANSI keyboard (40 among the keyboard type numbers). */
uint8_t LMGetKbdType(void) { return 40; }
/* The physical layout of a kind of keyboard: ANSI, as LMGetKbdType's 40 is
 * (kKeyboardANSI 40, ISO 41, JIS 42). Firefox asks it on the first key
 * press (freemac 1.273). */
uint32_t KBGetLayoutType(int16_t keyboardType)
{
    (void)keyboardType;
    return 40;
}

/* ---- the system's own hotkeys and the keyboard's state ------------------------------- */

static OptionBits symbolic_mode;
void *PushSymbolicHotKeyMode(OptionBits options)
{
    OptionBits *token = malloc(sizeof *token);
    if (token)
        *token = symbolic_mode;
    symbolic_mode = options;
    return token;
}
void PopSymbolicHotKeyMode(void *token)
{
    if (token) {
        symbolic_mode = *(OptionBits *)token;
        free(token);
    }
}
OptionBits GetSymbolicHotKeyMode(void) { return symbolic_mode; }

/* NSEvent's modifier flags in Carbon's bits. */
UInt32 GetCurrentEventKeyModifiers(void)
{
    NSEventModifierFlags f = [NSEvent modifierFlags];
    UInt32 m = 0;
    if (f & NSEventModifierFlagCommand)
        m |= cmdKey;
    if (f & NSEventModifierFlagShift)
        m |= shiftKey;
    if (f & NSEventModifierFlagCapsLock)
        m |= alphaLock;
    if (f & NSEventModifierFlagOption)
        m |= optionKey;
    if (f & NSEventModifierFlagControl)
        m |= controlKey;
    return m;
}
UInt32 GetCurrentKeyModifiers(void) { return GetCurrentEventKeyModifiers(); }
/* Whether mouse moves that arrive faster than the app reads them are merged
 * into one. Drawing apps turn merging off while a stroke is drawn so that
 * every point of the stroke reaches them. Ferry hands the app each move the
 * display server sends, so the switch is only remembered and reported. */
static Boolean mouse_coalescing = true;
OSStatus SetMouseCoalescingEnabled(Boolean enabled, Boolean *was)
{
    if (was)
        *was = mouse_coalescing;
    mouse_coalescing = enabled;
    return noErr;
}
Boolean IsMouseCoalescingEnabled(void) { return mouse_coalescing; }
/* Which keys are held: Wayland tells an app only of the keys pressed in its
 * own windows, which it hears as events, so none are reported here. */
void GetKeys(KeyMap keys)
{
    if (keys)
        memset(keys, 0, sizeof(KeyMap));
}

int16_t GetMBarHeight(void) { return 0; }

/* ---- processes ----------------------------------------------------------------- */

/* The one process an app sees is itself, numbered kCurrentProcess. */
static BOOL is_self(const ProcessSerialNumber *psn)
{
    return psn && psn->highLongOfPSN == 0 && psn->lowLongOfPSN == kCurrentProcess;
}
static pid_t other_pid(const ProcessSerialNumber *psn)
{
    if (!psn || psn->highLongOfPSN != 1 || !psn->lowLongOfPSN || psn->lowLongOfPSN == (UInt32)getpid())
        return 0;
    return (pid_t)psn->lowLongOfPSN;
}
static NSRunningApplication *other_app(const ProcessSerialNumber *psn)
{
    pid_t pid = other_pid(psn);
    return pid ? [NSRunningApplication runningApplicationWithProcessIdentifier:pid] : nil;
}
OSErr GetCurrentProcess(ProcessSerialNumber *psn)
{
    if (!psn)
        return paramErr;
    psn->highLongOfPSN = 0;
    psn->lowLongOfPSN = kCurrentProcess;
    return noErr;
}
OSErr GetFrontProcess(ProcessSerialNumber *psn) { return GetCurrentProcess(psn); }
/* From kNoProcess, the app itself; after it, no more. */
OSErr GetNextProcess(ProcessSerialNumber *psn)
{
    if (!psn)
        return paramErr;
    if (psn->highLongOfPSN == 0 && psn->lowLongOfPSN == kNoProcess)
        return GetCurrentProcess(psn);
    psn->highLongOfPSN = 0;
    psn->lowLongOfPSN = kNoProcess;
    return procNotFound;
}
OSStatus GetProcessPID(const ProcessSerialNumber *psn, pid_t *pid)
{
    if (!pid)
        return paramErr;
    if (is_self(psn)) {
        *pid = getpid();
        return noErr;
    }
    pid_t other = other_pid(psn);
    if (!other)
        return procNotFound;
    *pid = other;
    return noErr;
}
/* Another process's number is {1, its pid} (freemac 1.274: Hammerspoon
 * brings another app forward by it). */
OSStatus GetProcessForPID(pid_t pid, ProcessSerialNumber *psn)
{
    if (pid == getpid())
        return GetCurrentProcess(psn);
    if (!psn)
        return paramErr;
    if (pid <= 0 || (kill(pid, 0) != 0 && errno != EPERM && ![NSRunningApplication runningApplicationWithProcessIdentifier:pid]))
        return procNotFound;
    psn->highLongOfPSN = 1;
    psn->lowLongOfPSN = (UInt32)pid;
    return noErr;
}
OSErr SameProcess(const ProcessSerialNumber *a, const ProcessSerialNumber *b, Boolean *result)
{
    if (!a || !b || !result)
        return paramErr;
    *result = a->highLongOfPSN == b->highLongOfPSN && a->lowLongOfPSN == b->lowLongOfPSN;
    return noErr;
}
static NSString *process_name(void)
{
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    for (NSString *k in @[ @"CFBundleName", @"CFBundleExecutable" ])
        if ([info[k] isKindOfClass:[NSString class]] && [info[k] length])
            return info[k];
    return [[NSProcessInfo processInfo] processName];
}
/* The app's name (as a Pascal string, if asked for), its type 'APPL' and
 * the creator code in its Info.plist ('????' when it has none). */
OSErr GetProcessInformation(const ProcessSerialNumber *psn, ProcessInfoRec *info)
{
    if (!info)
        return paramErr;
    if (!is_self(psn))
        return procNotFound;
    @autoreleasepool {
        if (info->processName) {
            const char *name = [process_name() UTF8String] ?: "";
            size_t n = strlen(name);
            if (n > 31)
                n = 31;
            info->processName[0] = (unsigned char)n;
            memcpy(info->processName + 1, name, n);
        }
        info->processNumber = *psn;
        info->processType = 'APPL';
        NSString *creator = [[NSBundle mainBundle] infoDictionary][@"CFBundleSignature"];
        OSType sig = 0x3f3f3f3f; /* '????' */
        if ([creator isKindOfClass:[NSString class]] && [creator length] == 4) {
            const char *c = [creator UTF8String];
            if (strlen(c) == 4)
                sig = ((OSType)(unsigned char)c[0] << 24) | ((OSType)(unsigned char)c[1] << 16) |
                      ((OSType)(unsigned char)c[2] << 8) | (unsigned char)c[3];
        }
        info->processSignature = sig;
        info->processMode = modeCanBackground | modeHighLevelEventAware | modeNeedSuspendResume;
        info->processLocation = NULL;
        info->processSize = info->processFreeMem = 0;
        info->processLauncher.highLongOfPSN = 0;
        info->processLauncher.lowLongOfPSN = kNoProcess;
        info->processLaunchDate = info->processActiveTime = 0;
        if (info->processAppRef) {
            NSString *path = [[NSBundle mainBundle] bundlePath];
            if (FSPathMakeRef((const UInt8 *)[path fileSystemRepresentation], info->processAppRef, NULL) != noErr)
                memset(info->processAppRef, 0, sizeof(FSRef));
        }
    }
    return noErr;
}
OSStatus CopyProcessName(const ProcessSerialNumber *psn, CFStringRef *name)
{
    if (!name)
        return paramErr;
    if (!is_self(psn))
        return procNotFound;
    *name = (CFStringRef)[process_name() copy];
    return noErr;
}
/* The app's activation policy, as a Mac changes it (freemac 1.224, Ferry
 * 0.48.0). */
OSStatus TransformProcessType(const ProcessSerialNumber *psn, UInt32 type)
{
    if (!is_self(psn))
        return procNotFound;
    [NSApplication sharedApplication];
    if (type == kProcessTransformToForegroundApplication)
        [NSApp setActivationPolicy:NSApplicationActivationPolicyRegular];
    else if (type == kProcessTransformToUIElementApplication)
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
    else if (type == kProcessTransformToBackgroundApplication)
        [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    return noErr;
}
OSErr SetFrontProcess(const ProcessSerialNumber *psn)
{
    if (is_self(psn))
        return noErr;
    NSRunningApplication *app = other_app(psn);
    return !app ? procNotFound : [app activateWithOptions:0] ? noErr : procNotFound;
}
/* CoreProcessServices, the older private names for the same calls, which
 * SWT still uses to name the app before its menu bar exists (freemac 1.NEXT,
 * DBeaver). The serial numbers are laid out as ProcessSerialNumber. */
OSErr CPSGetCurrentProcess(ProcessSerialNumber *psn) { return GetCurrentProcess(psn); }
OSErr CPSSetFrontProcess(ProcessSerialNumber *psn) { return SetFrontProcess(psn); }
OSErr CPSEnableForegroundOperation(ProcessSerialNumber *psn, UInt32 a, UInt32 b, UInt32 c, UInt32 d)
{
    return TransformProcessType(psn, kProcessTransformToForegroundApplication);
}
OSErr CPSSetProcessName(ProcessSerialNumber *psn, const char *name)
{
    if (!is_self(psn))
        return procNotFound;
    if (name && *name)
        [[NSProcessInfo processInfo] setProcessName:[NSString stringWithUTF8String:name]];
    return noErr;
}
OSErr SetFrontProcessWithOptions(const ProcessSerialNumber *psn, OptionBits options) { return SetFrontProcess(psn); }
OSErr ShowHideProcess(const ProcessSerialNumber *psn, Boolean visible)
{
    if (!is_self(psn)) {
        NSRunningApplication *app = other_app(psn);
        if (!app)
            return procNotFound;
        return (visible ? [app unhide] : [app hide]) ? noErr : procNotFound;
    }
    if (visible)
        [NSApp unhide:nil];
    else
        [NSApp hide:nil];
    return noErr;
}
Boolean IsProcessVisible(const ProcessSerialNumber *psn) { return is_self(psn) && ![NSApp isHidden]; }
/* The keys a Mac answers for the app itself. */
CFDictionaryRef ProcessInformationCopyDictionary(const ProcessSerialNumber *psn, UInt32 mask)
{
    if (!is_self(psn))
        return NULL;
    @autoreleasepool {
        NSBundle *b = [NSBundle mainBundle];
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        d[@"pid"] = @(getpid());
        d[@"CFBundleName"] = process_name();
        if ([b bundleIdentifier])
            d[@"CFBundleIdentifier"] = [b bundleIdentifier];
        if ([b executablePath])
            d[@"CFBundleExecutable"] = [b executablePath];
        if ([b bundlePath])
            d[@"BundlePath"] = [b bundlePath];
        d[@"FileType"] = @"APPL";
        return (CFDictionaryRef)[d copy];
    }
}
/* No other application can be launched or ended this way here. */
OSErr LaunchApplication(LaunchPBPtr params) { return procNotFound; }
OSErr KillProcess(const ProcessSerialNumber *psn) { return procNotFound; }
/* GetMacOSStatusErrorString and its comment are Core Services', in FSRefs.m (freemac 1.NEXT). */

/* ---- Accessibility: the user's say ------------------------------------------------ */

/* The app as the user's answer is kept: its bundle identifier, or its
 * program's path when it isn't in a bundle. */
static NSString *app_key(void)
{
    NSBundle *b = [NSBundle mainBundle];
    NSString *identifier = [b bundleIdentifier];
    if ([identifier length])
        return identifier;
    NSString *exe = [b executablePath] ?: [[[NSProcessInfo processInfo] arguments] firstObject];
    return [exe length] ? [exe stringByStandardizingPath] : [[NSProcessInfo processInfo] processName];
}

static NSString *app_name(void)
{
    NSDictionary *info = [[NSBundle mainBundle] infoDictionary];
    for (NSString *k in @[ @"CFBundleDisplayName", @"CFBundleName" ])
        if ([info[k] isKindOfClass:[NSString class]] && [info[k] length])
            return info[k];
    return [[NSProcessInfo processInfo] processName];
}

static NSString *grants_path(void)
{
    const char *config = getenv("XDG_CONFIG_HOME");
    NSString *base = config && *config ? @(config) : [NSHomeDirectory() stringByAppendingPathComponent:@".config"];
    return [base stringByAppendingPathComponent:@"freemac/window-control.json"];
}

/* 1 allowed, 0 not allowed, -1 not asked yet. */
static int stored_answer(void)
{
    NSData *d = [NSData dataWithContentsOfFile:grants_path()];
    id j = d ? [NSJSONSerialization JSONObjectWithData:d options:0 error:NULL] : nil;
    id apps = [j isKindOfClass:[NSDictionary class]] ? j[@"apps"] : nil;
    id entry = [apps isKindOfClass:[NSDictionary class]] ? apps[app_key()] : nil;
    id allowed = [entry isKindOfClass:[NSDictionary class]] ? entry[@"allowed"] : nil;
    if (![allowed isKindOfClass:[NSNumber class]])
        return -1;
    return [allowed boolValue] ? 1 : 0;
}

/* Asks the user, once, with freemac's own dialog (freemac-allow-control,
 * which keeps the answer). The app is told it isn't trusted meanwhile, as
 * on a Mac, and finds out by asking again. */
static void ask_user_now(void)
{
    const char *forced = getenv("FERRY_ACCESS_ASKER");
    const char *wl = getenv("WAYLAND_DISPLAY"), *x = getenv("DISPLAY");
    if (!(forced && *forced) && !(wl && *wl) && !(x && *x))
        return;    /* no display to ask on */
    char *found = forced && *forced ? NULL : g_find_program_in_path("freemac-allow-control");
    NSString *asker = forced && *forced ? @(forced) : found ? @(found) : nil;
    if (found)
        g_free(found);
    if (!asker) {
        fflush(stdout);
        fprintf(stderr, "AppKit (Ferry): can't ask whether %s may control other windows "
                        "(freemac-allow-control isn't installed)\n", [app_name() UTF8String]);
        return;
    }
    char *argv[] = {(char *)[asker fileSystemRepresentation], "--app-id", (char *)[app_key() UTF8String], "--name",
                    (char *)[app_name() UTF8String], NULL};
    GError *error = NULL;
    g_spawn_async(NULL, argv, NULL, G_SPAWN_STDOUT_TO_DEV_NULL, NULL, NULL, NULL, &error);
    if (error)
        g_error_free(error);
}

static void ask_user(void)
{
    static BOOL asked;
    if (asked)
        return;
    asked = YES;
    ask_user_now();
}

/* An app opening System Settings at Privacy > Accessibility so the user can
 * allow it, like Quicksilver's setup: freemac asks there and then, with the
 * same dialog, which also lets the user change an earlier answer
 * (freemac 1.NEXT). */
BOOL FerryOpenAccessibilitySettings(void)
{
    if (stored_answer() != 1)
        ask_user_now();
    return YES;
}

Boolean AXIsProcessTrusted(void) { return stored_answer() == 1; }

Boolean AXIsProcessTrustedWithOptions(CFDictionaryRef options)
{
    int answer = stored_answer();
    id prompt = options ? [(NSDictionary *)options objectForKey:(id)kAXTrustedCheckOptionPrompt] : nil;
    if (answer < 0 && [prompt respondsToSelector:@selector(boolValue)] && [prompt boolValue])
        ask_user();
    return answer == 1;
}

/* Before 10.9 a Mac had one switch for every app; here it is this app's. */
Boolean AXAPIEnabled(void) { return AXIsProcessTrusted(); }

/* ---- Accessibility: elements and values ------------------------------------------- */

/* A window's title-bar buttons are elements of their own (freemac 1.301):
 * window managers such as AeroSpace tile a window only when it has an
 * enabled full-screen button, as a Mac's resizable windows do, and close
 * a window by pressing its close button. */
enum { AX_SYSTEM_WIDE, AX_APPLICATION, AX_WINDOW, AX_BUTTON };
enum { AX_CLOSE, AX_MINIMIZE, AX_ZOOM, AX_FULLSCREEN };
static NSString *const button_names[] = {@"AXCloseButton", @"AXMinimizeButton", @"AXZoomButton",
                                         @"AXFullScreenButton"};

@interface AAXElement : NSObject {
@public
    int kind;
    pid_t pid;              /* the application's, 0 when only its app id is known */
    NSString *appID;
    int64_t view;           /* the window's Wayfire view */
    int button;             /* which of the window's buttons */
}
@end
@implementation AAXElement
- (BOOL)isEqual:(id)o
{
    if (o == self)
        return YES;
    if (![o isKindOfClass:[AAXElement class]])
        return NO;
    AAXElement *e = o;
    if (e->kind != kind)
        return NO;
    if (kind == AX_WINDOW)
        return e->view == view;
    if (kind == AX_BUTTON)
        return e->view == view && e->button == button;
    if (kind == AX_APPLICATION)
        return (pid && e->pid == pid) || (!pid && !e->pid && [appID isEqual:e->appID]);
    return YES;
}
- (NSUInteger)hash
{
    return (NSUInteger)kind * 31 + (NSUInteger)(kind == AX_WINDOW || kind == AX_BUTTON ? view * 4 + button : pid);
}
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[AAXElement class]; }
- (NSString *)description
{
    static const char *names[] = {"system-wide", "application", "window", "button"};
    return [NSString stringWithFormat:@"<AXUIElement %s pid %d view %lld>", names[kind], (int)pid, (long long)view];
}
- (void)dealloc
{
    [appID release];
    [super dealloc];
}
@end

@interface AAXValue : NSObject {
@public
    AXValueType type;
    union {
        CGPoint point;
        CGSize size;
        CGRect rect;
        CFRange range;
        AXError error;
    } v;
}
@end
@implementation AAXValue
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[AAXValue class]; }
- (BOOL)isEqual:(id)o
{
    return [o isKindOfClass:[AAXValue class]] && ((AAXValue *)o)->type == type &&
           !memcmp(&((AAXValue *)o)->v, &v, sizeof v);
}
- (NSUInteger)hash { return type; }
- (NSString *)description
{
    switch (type) {
    case kAXValueTypeCGPoint: return [NSString stringWithFormat:@"<AXValue point {%g, %g}>", v.point.x, v.point.y];
    case kAXValueTypeCGSize:
        return [NSString stringWithFormat:@"<AXValue size {%g, %g}>", v.size.width, v.size.height];
    default: return [NSString stringWithFormat:@"<AXValue type %u>", type];
    }
}
@end

static size_t value_size(AXValueType type)
{
    switch (type) {
    case kAXValueTypeCGPoint: return sizeof(CGPoint);
    case kAXValueTypeCGSize: return sizeof(CGSize);
    case kAXValueTypeCGRect: return sizeof(CGRect);
    case kAXValueTypeCFRange: return sizeof(CFRange);
    case kAXValueTypeAXError: return sizeof(AXError);
    default: return 0;
    }
}

CFTypeID AXValueGetTypeID(void) { return (CFTypeID)[AAXValue class]; }
AXValueRef AXValueCreate(AXValueType type, const void *value)
{
    size_t n = value_size(type);
    if (!n || !value)
        return NULL;
    AAXValue *v = [[AAXValue alloc] init];
    v->type = type;
    memcpy(&v->v, value, n);
    return (AXValueRef)v;
}
AXValueType AXValueGetType(AXValueRef value)
{
    return value && [(id)value isKindOfClass:[AAXValue class]] ? ((AAXValue *)value)->type : kAXValueTypeIllegal;
}
Boolean AXValueGetValue(AXValueRef value, AXValueType type, void *out)
{
    if (!value || ![(id)value isKindOfClass:[AAXValue class]] || ((AAXValue *)value)->type != type || !out)
        return false;
    memcpy(out, &((AAXValue *)value)->v, value_size(type));
    return true;
}

CFTypeID AXUIElementGetTypeID(void) { return (CFTypeID)[AAXElement class]; }

static AAXElement *new_element(int kind, pid_t pid, NSString *appID, int64_t view)
{
    AAXElement *e = [[AAXElement alloc] init];
    e->kind = kind;
    e->pid = pid;
    e->appID = [appID copy];
    e->view = view;
    return e;
}

AXUIElementRef AXUIElementCreateSystemWide(void) { return (AXUIElementRef)new_element(AX_SYSTEM_WIDE, 0, nil, 0); }
AXUIElementRef AXUIElementCreateApplication(pid_t pid)
{
    return (AXUIElementRef)new_element(AX_APPLICATION, pid, nil, 0);
}

/* ---- Accessibility: the windows, from Wayfire -------------------------------------- */

/* Where a window was last put, kept a second: Wayfire may still report the
 * old place until the app has drawn the new one, and a window manager
 * usually sets the size, then the position, then the size again. */
@interface APendingPlace : NSObject {
@public
    NSRect local;
    int64_t output;
    NSTimeInterval when;
}
@end
@implementation APendingPlace
@end
static NSMutableDictionary *pending_places;

static NSTimeInterval uptime(void) { return [[NSProcessInfo processInfo] systemUptime]; }

static NSRect json_rect(id j)
{
    if (![j isKindOfClass:[NSDictionary class]])
        return NSZeroRect;
    return NSMakeRect([j[@"x"] doubleValue], [j[@"y"] doubleValue], [j[@"width"] doubleValue],
                      [j[@"height"] doubleValue]);
}

static BOOL is_window(id v)
{
    if (![v isKindOfClass:[NSDictionary class]])
        return NO;
    id kind = v[@"role"] ?: v[@"type"];
    id mapped = v[@"mapped"];
    return [kind isEqual:@"toplevel"] && (!mapped || [mapped boolValue]);
}

static NSArray *wayfire_windows(void)
{
    id list = AWayfireCall(@"window-rules/list-views", nil);
    if (![list isKindOfClass:[NSArray class]])
        return nil;
    NSMutableArray *out = [NSMutableArray array];
    for (id v in list)
        if (is_window(v))
            [out addObject:v];
    /* the most recently focused first */
    [out sortUsingComparator:^NSComparisonResult(id a, id b) {
        double ta = [a[@"last-focus-timestamp"] doubleValue], tb = [b[@"last-focus-timestamp"] doubleValue];
        return ta > tb ? NSOrderedAscending : ta < tb ? NSOrderedDescending : NSOrderedSame;
    }];
    return out;
}

static NSDictionary *window_by_id(NSArray *windows, int64_t view)
{
    for (NSDictionary *v in windows)
        if ([v[@"id"] longLongValue] == view)
            return v;
    return nil;
}

/* {view id: process id} from Strata, or nil (plain Wayfire doesn't say). */
static NSDictionary *window_pids(void)
{
    id reply = AWayfireCall(@"strata/view-pids", nil);
    id views = [reply isKindOfClass:[NSDictionary class]] ? reply[@"views"] : nil;
    if (![views isKindOfClass:[NSArray class]])
        return nil;
    NSMutableDictionary *out = [NSMutableDictionary dictionary];
    for (id v in views)
        if ([v isKindOfClass:[NSDictionary class]] && v[@"id"] && v[@"pid"])
            out[@([v[@"id"] longLongValue])] = v[@"pid"];
    return out;
}

static int64_t focused_view(void)
{
    id reply = AWayfireCall(@"window-rules/get-focused-view", nil);
    id info = [reply isKindOfClass:[NSDictionary class]] ? reply[@"info"] : nil;
    return is_window(info) ? [info[@"id"] longLongValue] : 0;
}

static BOOL belongs_to(NSDictionary *window, AAXElement *app, NSDictionary *pids)
{
    if (app->pid && pids)
        return [pids[@([window[@"id"] longLongValue])] intValue] == app->pid;
    return app->appID && [window[@"app-id"] isEqual:app->appID];
}

static AAXElement *application_of(NSDictionary *window, NSDictionary *pids)
{
    pid_t pid = pids ? [pids[@([window[@"id"] longLongValue])] intValue] : 0;
    id appID = [window[@"app-id"] isKindOfClass:[NSString class]] ? window[@"app-id"] : nil;
    return [new_element(AX_APPLICATION, pid, appID, 0) autorelease];
}

static NSArray *windows_of(AAXElement *app, NSArray *windows)
{
    NSDictionary *pids = app->pid ? window_pids() : nil;
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *v in windows)
        if (belongs_to(v, app, pids))
            [out addObject:v];
    return out;
}

static NSDictionary *output_by_id(NSArray *outputs, int64_t output)
{
    for (NSDictionary *o in outputs)
        if ([o[@"id"] longLongValue] == output)
            return o;
    return [outputs firstObject];
}

/* A window's place in Wayfire: its output and its rectangle there. */
static NSRect local_place(NSDictionary *window, int64_t *output)
{
    int64_t view = [window[@"id"] longLongValue];
    APendingPlace *p = pending_places[@(view)];
    if (p && uptime() - p->when < 1.0) {
        *output = p->output;
        return p->local;
    }
    *output = [window[@"output-id"] longLongValue];
    return json_rect(window[@"geometry"]);
}

/* The Accessibility API's rectangle: from the main display's top left,
 * with y running down. */
static NSRect ax_frame(NSDictionary *window, NSArray *outputs)
{
    int64_t output;
    NSRect r = local_place(window, &output);
    NSRect main = [[outputs firstObject][@"frame"] rectValue];
    NSRect of = [output_by_id(outputs, output)[@"frame"] rectValue];
    r.origin.x += of.origin.x - main.origin.x;
    r.origin.y += of.origin.y - main.origin.y;
    return r;
}

static AXError put_window(NSDictionary *window, NSArray *outputs, NSRect ax)
{
    if (ax.size.width < 1 || ax.size.height < 1 || !isfinite(ax.origin.x) || !isfinite(ax.origin.y))
        return kAXErrorIllegalArgument;
    int64_t from;
    local_place(window, &from);
    NSRect main = [[outputs firstObject][@"frame"] rectValue];
    NSRect layout = NSOffsetRect(ax, main.origin.x, main.origin.y);
    NSPoint centre = NSMakePoint(NSMidX(layout), NSMidY(layout));
    NSDictionary *to = nil;
    for (NSDictionary *o in outputs)
        if (NSPointInRect(centre, [o[@"frame"] rectValue]))
            to = o;
    for (NSDictionary *o in outputs)
        if (!to && NSPointInRect(layout.origin, [o[@"frame"] rectValue]))
            to = o;
    if (!to)
        to = output_by_id(outputs, from);
    NSRect of = [to[@"frame"] rectValue];
    NSRect local = NSMakeRect(round(layout.origin.x - of.origin.x), round(layout.origin.y - of.origin.y),
                              round(layout.size.width), round(layout.size.height));
    int64_t view = [window[@"id"] longLongValue], output = [to[@"id"] longLongValue];
    NSMutableDictionary *data = [NSMutableDictionary dictionaryWithDictionary:@{
        @"id" : @(view),
        @"geometry" : @{
            @"x" : @((long long)local.origin.x),
            @"y" : @((long long)local.origin.y),
            @"width" : @((long long)local.size.width),
            @"height" : @((long long)local.size.height),
        },
    }];
    if (output != from)
        data[@"output_id"] = @(output);
    id reply = AWayfireCall(@"window-rules/configure-view", data);
    if (!reply)
        return kAXErrorCannotComplete;
    if (AWayfireError(reply))
        return kAXErrorInvalidUIElement;
    if (!pending_places)
        pending_places = [[NSMutableDictionary alloc] init];
    APendingPlace *p = [[APendingPlace alloc] init];
    p->local = local;
    p->output = output;
    p->when = uptime();
    pending_places[@(view)] = p;
    [p release];
    return kAXErrorSuccess;
}

static id copy_value(id value) { return value ? [value retain] : nil; }

static id ax_bool(BOOL b) { return b ? (id)kCFBooleanTrue : (id)kCFBooleanFalse; }

static BOOL window_minimized(NSDictionary *w);
static AXValueRef point_value(CGPoint p) { return AXValueCreate(kAXValueTypeCGPoint, &p); }
static AXValueRef size_value(CGSize s) { return AXValueCreate(kAXValueTypeCGSize, &s); }

/* Every call checks the user's say first, then that there is a Wayfire to
 * ask. */
static AXError usable(AXUIElementRef element)
{
    if (!element || ![(id)element isKindOfClass:[AAXElement class]])
        return kAXErrorIllegalArgument;
    if (!AXIsProcessTrusted())
        return kAXErrorAPIDisabled;
    if (!AWayfireAvailable())
        return kAXErrorCannotComplete;
    return kAXErrorSuccess;
}

static NSArray *names_for(AAXElement *e)
{
    switch (e->kind) {
    case AX_SYSTEM_WIDE: return @[ @"AXRole", @"AXFocusedApplication", @"AXFocusedUIElement" ];
    case AX_APPLICATION:
        return @[ @"AXRole", @"AXTitle", @"AXWindows", @"AXFocusedWindow", @"AXMainWindow", @"AXFrontmost",
                  @"AXHidden" ];
    case AX_BUTTON: return @[ @"AXRole", @"AXSubrole", @"AXEnabled", @"AXParent", @"AXWindow" ];
    default:
        return @[ @"AXRole", @"AXSubrole", @"AXTitle", @"AXPosition", @"AXSize", @"AXMinimized", @"AXFullScreen",
                  @"AXMain", @"AXFocused", @"AXParent", @"AXCloseButton", @"AXMinimizeButton", @"AXZoomButton",
                  @"AXFullScreenButton" ];
    }
}

AXError AXUIElementCopyAttributeNames(AXUIElementRef element, CFArrayRef *names)
{
    AXError r = usable(element);
    if (r)
        return r;
    if (names)
        *names = (CFArrayRef)[names_for((AAXElement *)element) copy];
    return kAXErrorSuccess;
}

/* A window with a parent among the windows is a dialog: a sheet or a
 * panel of that window. */
static BOOL window_is_dialog(NSDictionary *w, NSArray *windows)
{
    id parent = w[@"parent"];
    return [parent isKindOfClass:[NSNumber class]] && [parent longLongValue] >= 0 &&
           window_by_id(windows, [parent longLongValue]) != nil;
}

static AXError button_attribute(AAXElement *e, NSString *a, id *out)
{
    if ([a isEqual:@"AXRole"]) {
        *out = [@"AXButton" retain];
        return kAXErrorSuccess;
    }
    if ([a isEqual:@"AXSubrole"]) {
        *out = [button_names[e->button] retain];
        return kAXErrorSuccess;
    }
    NSArray *windows = wayfire_windows();
    if (!windows)
        return kAXErrorCannotComplete;
    NSDictionary *w = window_by_id(windows, e->view);
    if (!w)
        return kAXErrorInvalidUIElement;
    if ([a isEqual:@"AXEnabled"])
        /* a dialog is not made bigger: its zoom and full-screen buttons are off, as on a Mac */
        *out = ax_bool(e->button == AX_CLOSE || e->button == AX_MINIMIZE || !window_is_dialog(w, windows));
    else if ([a isEqual:@"AXParent"] || [a isEqual:@"AXWindow"])
        *out = new_element(AX_WINDOW, e->pid, e->appID, e->view);
    else
        return kAXErrorAttributeUnsupported;
    return kAXErrorSuccess;
}

static AXError window_attribute(AAXElement *e, NSString *a, id *out)
{
    NSArray *windows = wayfire_windows();
    if (!windows)
        return kAXErrorCannotComplete;
    NSDictionary *w = window_by_id(windows, e->view);
    if (!w)
        return kAXErrorInvalidUIElement;
    if ([a isEqual:@"AXRole"])
        *out = [@"AXWindow" retain];
    else if ([a isEqual:@"AXSubrole"])
        *out = [(window_is_dialog(w, windows) ? @"AXDialog" : @"AXStandardWindow") retain];
    else if ([a hasSuffix:@"Button"]) {
        for (int b = AX_CLOSE; b <= AX_FULLSCREEN; b++)
            if ([a isEqual:button_names[b]]) {
                AAXElement *button = new_element(AX_BUTTON, e->pid, e->appID, e->view);
                button->button = b;
                *out = button;
                return kAXErrorSuccess;
            }
        return kAXErrorAttributeUnsupported;
    } else if ([a isEqual:@"AXTitle"])
        *out = [([w[@"title"] isKindOfClass:[NSString class]] ? w[@"title"] : @"") retain];
    else if ([a isEqual:@"AXPosition"] || [a isEqual:@"AXSize"]) {
        NSArray *outputs = AWayfireOutputs();
        if (!outputs)
            return kAXErrorCannotComplete;
        NSRect f = ax_frame(w, outputs);
        *out = [a isEqual:@"AXPosition"] ? (id)point_value(f.origin) : (id)size_value(f.size);
    } else if ([a isEqual:@"AXMinimized"]) {
        id state = w[@"state"];
        id m = w[@"minimized"] ?: ([state isKindOfClass:[NSDictionary class]] ? state[@"minimized"] : nil);
        *out = ax_bool([m boolValue]);
    } else if ([a isEqual:@"AXFullScreen"])
        *out = ax_bool([w[@"fullscreen"] boolValue]);
    else if ([a isEqual:@"AXMain"] || [a isEqual:@"AXFocused"])
        *out = ax_bool(focused_view() == e->view);
    else if ([a isEqual:@"AXParent"]) {
        NSDictionary *pids = window_pids();
        *out = [application_of(w, pids) retain];
    } else
        return kAXErrorAttributeUnsupported;
    return kAXErrorSuccess;
}

static AXError application_attribute(AAXElement *e, NSString *a, id *out)
{
    if ([a isEqual:@"AXRole"]) {
        *out = [@"AXApplication" retain];
        return kAXErrorSuccess;
    }
    NSArray *windows = wayfire_windows();
    if (!windows)
        return kAXErrorCannotComplete;
    NSArray *mine = windows_of(e, windows);
    /* hidden: it has windows and every one is minimized (freemac 1.274) */
    if ([a isEqual:@"AXHidden"]) {
        BOOL hidden = [mine count] > 0;
        for (NSDictionary *w in mine)
            if (!window_minimized(w))
                hidden = NO;
        *out = ax_bool(hidden);
        return kAXErrorSuccess;
    }
    if ([a isEqual:@"AXTitle"]) {
        NSString *title = e->pid == getpid() ? app_name() : e->appID ?: [mine firstObject][@"app-id"];
        *out = [([title isKindOfClass:[NSString class]] ? title : @"") retain];
    } else if ([a isEqual:@"AXWindows"]) {
        NSMutableArray *list = [NSMutableArray array];
        for (NSDictionary *v in mine)
            [list addObject:[new_element(AX_WINDOW, e->pid, e->appID, [v[@"id"] longLongValue]) autorelease]];
        *out = [list copy];
    } else if ([a isEqual:@"AXFocusedWindow"] || [a isEqual:@"AXMainWindow"]) {
        /* the most recently focused of the app's windows */
        NSDictionary *w = [mine firstObject];
        if (!w)
            return kAXErrorNoValue;
        *out = new_element(AX_WINDOW, e->pid, e->appID, [w[@"id"] longLongValue]);
    } else if ([a isEqual:@"AXFrontmost"]) {
        int64_t f = focused_view();
        BOOL front = NO;
        for (NSDictionary *v in mine)
            front |= [v[@"id"] longLongValue] == f;
        *out = ax_bool(front);
    } else
        return kAXErrorAttributeUnsupported;
    return kAXErrorSuccess;
}

static AXError system_wide_attribute(AAXElement *e, NSString *a, id *out)
{
    if ([a isEqual:@"AXRole"]) {
        *out = [@"AXSystemWide" retain];
        return kAXErrorSuccess;
    }
    if (![a isEqual:@"AXFocusedApplication"] && ![a isEqual:@"AXFocusedUIElement"])
        return kAXErrorAttributeUnsupported;
    NSArray *windows = wayfire_windows();
    if (!windows)
        return kAXErrorCannotComplete;
    int64_t f = focused_view();
    NSDictionary *w = f ? window_by_id(windows, f) : nil;
    if (!w)
        return kAXErrorNoValue;
    AAXElement *app = application_of(w, window_pids());
    if ([a isEqual:@"AXFocusedApplication"])
        *out = [app retain];
    else
        *out = new_element(AX_WINDOW, app->pid, app->appID, f);
    return kAXErrorSuccess;
}

AXError AXUIElementCopyAttributeValue(AXUIElementRef element, CFStringRef attribute, CFTypeRef *value)
{
    if (value)
        *value = NULL;
    AXError r = usable(element);
    if (r)
        return r;
    if (!attribute || !value)
        return kAXErrorIllegalArgument;
    AAXElement *e = (AAXElement *)element;
    NSString *a = (NSString *)attribute;
    id out = nil;
    @autoreleasepool {
        r = e->kind == AX_WINDOW        ? window_attribute(e, a, &out)
            : e->kind == AX_BUTTON      ? button_attribute(e, a, &out)
            : e->kind == AX_APPLICATION ? application_attribute(e, a, &out)
                                        : system_wide_attribute(e, a, &out);
    }
    if (r == kAXErrorSuccess && (out == (id)kCFBooleanTrue || out == (id)kCFBooleanFalse))
        out = copy_value(out);
    *value = (CFTypeRef)out;
    return r;
}

AXError AXUIElementGetAttributeValueCount(AXUIElementRef element, CFStringRef attribute, CFIndex *count)
{
    CFTypeRef value = NULL;
    AXError r = AXUIElementCopyAttributeValue(element, attribute, &value);
    if (r)
        return r;
    if (count)
        *count = [(id)value isKindOfClass:[NSArray class]] ? (CFIndex)[(NSArray *)value count] : 1;
    CFRelease(value);
    return kAXErrorSuccess;
}

AXError AXUIElementCopyAttributeValues(AXUIElementRef element, CFStringRef attribute, CFIndex index,
                                       CFIndex maxValues, CFArrayRef *values)
{
    if (values)
        *values = NULL;
    CFTypeRef value = NULL;
    AXError r = AXUIElementCopyAttributeValue(element, attribute, &value);
    if (r)
        return r;
    if (![(id)value isKindOfClass:[NSArray class]]) {
        CFRelease(value);
        return kAXErrorIllegalArgument;
    }
    NSArray *all = (NSArray *)value;
    NSUInteger from = index < 0 ? 0 : MIN((NSUInteger)index, [all count]);
    NSUInteger n = maxValues < 0 ? 0 : MIN((NSUInteger)maxValues, [all count] - from);
    if (values)
        *values = (CFArrayRef)[[all subarrayWithRange:NSMakeRange(from, n)] copy];
    CFRelease(value);
    return kAXErrorSuccess;
}

static BOOL settable(AAXElement *e, NSString *a)
{
    if (e->kind == AX_WINDOW)
        return [@[ @"AXPosition", @"AXSize", @"AXMinimized", @"AXFullScreen", @"AXMain", @"AXFocused" ]
            containsObject:a];
    return e->kind == AX_APPLICATION && ([a isEqual:@"AXFrontmost"] || [a isEqual:@"AXHidden"]);
}

AXError AXUIElementIsAttributeSettable(AXUIElementRef element, CFStringRef attribute, Boolean *result)
{
    if (result)
        *result = false;
    AXError r = usable(element);
    if (r)
        return r;
    if (!attribute || !result)
        return kAXErrorIllegalArgument;
    if (![names_for((AAXElement *)element) containsObject:(NSString *)attribute])
        return kAXErrorAttributeUnsupported;
    *result = settable((AAXElement *)element, (NSString *)attribute);
    return kAXErrorSuccess;
}

static AXError focus(int64_t view)
{
    id reply = AWayfireCall(@"window-rules/focus-view", @{@"id" : @(view)});
    return !reply ? kAXErrorCannotComplete : AWayfireError(reply) ? kAXErrorInvalidUIElement : kAXErrorSuccess;
}

static AXError set_window_attribute(AAXElement *e, NSString *a, id value)
{
    NSArray *windows = wayfire_windows();
    if (!windows)
        return kAXErrorCannotComplete;
    NSDictionary *w = window_by_id(windows, e->view);
    if (!w)
        return kAXErrorInvalidUIElement;
    if ([a isEqual:@"AXPosition"] || [a isEqual:@"AXSize"]) {
        NSArray *outputs = AWayfireOutputs();
        if (!outputs)
            return kAXErrorCannotComplete;
        NSRect f = ax_frame(w, outputs);
        CGPoint p;
        CGSize s;
        if ([a isEqual:@"AXPosition"] && AXValueGetValue((AXValueRef)value, kAXValueTypeCGPoint, &p))
            f.origin = p;
        else if ([a isEqual:@"AXSize"] && AXValueGetValue((AXValueRef)value, kAXValueTypeCGSize, &s))
            f.size = s;
        else
            return kAXErrorIllegalArgument;
        return put_window(w, outputs, f);
    }
    if (![value respondsToSelector:@selector(boolValue)])
        return kAXErrorIllegalArgument;
    BOOL on = [value boolValue];
    id reply;
    if ([a isEqual:@"AXMinimized"])
        reply = AWayfireCall(@"wm-actions/set-minimized", @{@"view_id" : @(e->view), @"state" : @(on)});
    else if ([a isEqual:@"AXFullScreen"])
        reply = AWayfireCall(@"wm-actions/set-fullscreen", @{@"view_id" : @(e->view), @"state" : @(on)});
    else if ([a isEqual:@"AXMain"] || [a isEqual:@"AXFocused"])
        return on ? focus(e->view) : kAXErrorSuccess;
    else
        return kAXErrorAttributeUnsupported;
    return !reply ? kAXErrorCannotComplete : AWayfireError(reply) ? kAXErrorCannotComplete : kAXErrorSuccess;
}

AXError AXUIElementSetAttributeValue(AXUIElementRef element, CFStringRef attribute, CFTypeRef value)
{
    AXError r = usable(element);
    if (r)
        return r;
    if (!attribute || !value)
        return kAXErrorIllegalArgument;
    AAXElement *e = (AAXElement *)element;
    NSString *a = (NSString *)attribute;
    @autoreleasepool {
        if (e->kind == AX_WINDOW)
            return set_window_attribute(e, a, (id)value);
        if (e->kind == AX_APPLICATION && [a isEqual:@"AXFrontmost"]) {
            if (![(id)value boolValue])
                return kAXErrorSuccess;
            NSArray *windows = wayfire_windows();
            NSDictionary *w = [windows_of(e, windows) firstObject];
            return !windows ? kAXErrorCannotComplete : w ? focus([w[@"id"] longLongValue]) : kAXErrorNoValue;
        }
        /* an app is hidden by minimizing its windows, and shown by bringing them back */
        if (e->kind == AX_APPLICATION && [a isEqual:@"AXHidden"]) {
            NSArray *windows = wayfire_windows();
            if (!windows)
                return kAXErrorCannotComplete;
            BOOL on = [(id)value boolValue];
            for (NSDictionary *w in windows_of(e, windows))
                if (window_minimized(w) != on &&
                    AWayfireError(AWayfireCall(@"wm-actions/set-minimized", @{@"view_id" : w[@"id"], @"state" : @(on)})))
                    return kAXErrorCannotComplete;
            return kAXErrorSuccess;
        }
        return [names_for(e) containsObject:a] ? kAXErrorIllegalArgument : kAXErrorAttributeUnsupported;
    }
}

/* What a click on one of a window's buttons does. */
static AXError press_button(AAXElement *e)
{
    id reply = nil;
    @autoreleasepool {
        NSArray *windows = wayfire_windows();
        if (!windows)
            return kAXErrorCannotComplete;
        NSDictionary *w = window_by_id(windows, e->view);
        if (!w)
            return kAXErrorInvalidUIElement;
        switch (e->button) {
        case AX_CLOSE: reply = AWayfireCall(@"strata/close", @{@"id" : @(e->view)}); break;
        case AX_MINIMIZE:
            reply = AWayfireCall(@"wm-actions/set-minimized", @{@"view_id" : @(e->view), @"state" : @YES});
            break;
        case AX_ZOOM: reply = AWayfireCall(@"strata/zoom", @{@"id" : @(e->view)}); break;
        default:
            reply = AWayfireCall(@"wm-actions/set-fullscreen",
                                 @{@"view_id" : @(e->view), @"state" : @(![w[@"fullscreen"] boolValue])});
        }
        return !reply ? kAXErrorCannotComplete : AWayfireError(reply) ? kAXErrorCannotComplete : kAXErrorSuccess;
    }
}

AXError AXUIElementCopyActionNames(AXUIElementRef element, CFArrayRef *names)
{
    AXError r = usable(element);
    if (r)
        return r;
    if (names)
        *names = (CFArrayRef)[(((AAXElement *)element)->kind == AX_WINDOW   ? @[ @"AXRaise" ]
                               : ((AAXElement *)element)->kind == AX_BUTTON ? @[ @"AXPress" ]
                                                                            : @[]) copy];
    return kAXErrorSuccess;
}

AXError AXUIElementPerformAction(AXUIElementRef element, CFStringRef action)
{
    AXError r = usable(element);
    if (r)
        return r;
    AAXElement *e = (AAXElement *)element;
    if (e->kind == AX_BUTTON && [(NSString *)action isEqual:@"AXPress"])
        return press_button(e);
    if (e->kind != AX_WINDOW || ![(NSString *)action isEqual:@"AXRaise"])
        return kAXErrorActionUnsupported;
    return focus(e->view);
}

AXError AXUIElementGetPid(AXUIElementRef element, pid_t *pid)
{
    if (!element || ![(id)element isKindOfClass:[AAXElement class]] || !pid)
        return kAXErrorIllegalArgument;
    AAXElement *e = (AAXElement *)element;
    if (e->kind == AX_SYSTEM_WIDE)
        return kAXErrorIllegalArgument;
    pid_t found = e->pid;
    if (!found && (e->kind == AX_WINDOW || e->kind == AX_BUTTON) && AWayfireAvailable())
        found = [window_pids()[@(e->view)] intValue];
    if (!found)
        return kAXErrorCannotComplete;
    *pid = found;
    return kAXErrorSuccess;
}

/* The window number of a window element, as CGWindowListCopyWindowInfo
 * numbers the window (kCGWindowNumber). A Mac's private call, which window
 * managers such as Rectangle use to match the two (freemac 1.260). */
AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *out)
{
    if (!element || ![(id)element isKindOfClass:[AAXElement class]] || !out)
        return kAXErrorIllegalArgument;
    AAXElement *e = (AAXElement *)element;
    if (e->kind != AX_WINDOW)
        return kAXErrorIllegalArgument;
    *out = ACGWindowNumberForView(e->view);
    return kAXErrorSuccess;
}

AXError AXUIElementSetMessagingTimeout(AXUIElementRef element, float timeout)
{
    return element && timeout >= 0 ? kAXErrorSuccess : kAXErrorIllegalArgument;
}

/* Ferry doesn't look inside other apps' windows, so there is no element at
 * a point to give. */
AXError AXUIElementCopyElementAtPosition(AXUIElementRef application, float x, float y, AXUIElementRef *element)
{
    if (element)
        *element = NULL;
    AXError r = usable(application);
    return r ? r : kAXErrorNoValue;
}

/* ---- several attributes at once, parameterized attributes (freemac 1.274) ---------- */

AXError AXUIElementCopyMultipleAttributeValues(AXUIElementRef element, CFArrayRef attributes,
                                               AXCopyMultipleAttributeOptions options,
                                               CFArrayRef *values)
{
    if (!values || !attributes)
        return kAXErrorIllegalArgument;
    *values = NULL;
    AXError r = usable(element);
    if (r)
        return r;
    NSMutableArray *out = [NSMutableArray array];
    for (NSString *a in (NSArray *)attributes) {
        CFTypeRef v = NULL;
        AXError e = AXUIElementCopyAttributeValue(element, (CFStringRef)a, &v);
        if (e) {
            if (options & 1) /* kAXCopyMultipleAttributeOptionStopOnError */
                return e;
            AXValueRef err = AXValueCreate(kAXValueTypeAXError, &e);
            [out addObject:(id)err];
            [(id)err release];
        } else {
            [out addObject:v ? (id)v : [NSNull null]];
            if (v)
                [(id)v release];
        }
    }
    *values = (CFArrayRef)[out copy];
    return kAXErrorSuccess;
}

/* Ferry looks at other apps' windows, not inside them, so there are no
 * parameterized attributes (text ranges and the like). */
AXError AXUIElementCopyParameterizedAttributeNames(AXUIElementRef element, CFArrayRef *names)
{
    AXError r = usable(element);
    if (r)
        return r;
    if (names)
        *names = (CFArrayRef)[@[] copy];
    return kAXErrorSuccess;
}

AXError AXUIElementCopyParameterizedAttributeValue(AXUIElementRef element, CFStringRef attribute, CFTypeRef parameter,
                                                   CFTypeRef *result)
{
    if (result)
        *result = NULL;
    AXError r = usable(element);
    return r ? r : kAXErrorParameterizedAttributeUnsupported;
}

AXError AXUIElementCopyActionDescription(AXUIElementRef element, CFStringRef action, CFStringRef *description)
{
    AXError r = usable(element);
    if (r)
        return r;
    if (((AAXElement *)element)->kind == AX_BUTTON && [(NSString *)action isEqual:@"AXPress"]) {
        if (description)
            *description = (CFStringRef)[@"press" copy];
        return kAXErrorSuccess;
    }
    if (((AAXElement *)element)->kind != AX_WINDOW || ![(NSString *)action isEqual:@"AXRaise"])
        return kAXErrorActionUnsupported;
    if (description)
        *description = (CFStringRef)[@"raise" copy];
    return kAXErrorSuccess;
}

/* ---- AXObserver: what happens to other apps' windows (freemac 1.274) ---------------
 *
 * A Mac app learns of other apps' windows opening, closing, moving and
 * taking focus from an AXObserver, one for each app it watches. Ferry
 * hears of none of this from Wayfire as it happens, so one timer, shared by
 * every observer, looks at Wayfire's windows four times a second and tells
 * each observer what changed in its app since the last look. */

typedef void (*FerryAXObserverCallback)(id observer, id element, CFStringRef notification, void *refcon);
typedef void (*FerryAXObserverInfoCallback)(id observer, id element, CFStringRef notification,
                                            CFDictionaryRef info, void *refcon);

@interface AAXRegistration : NSObject {
@public
    AAXElement *element;
    NSString *notification;
    void *refcon;
}
@end
@implementation AAXRegistration
- (void)dealloc
{
    [element release];
    [notification release];
    [super dealloc];
}
@end

@interface AAXObserver : NSObject {
@public
    pid_t pid;
    FerryAXObserverCallback callback;
    FerryAXObserverInfoCallback info_callback;
    NSMutableArray *registrations;
    CFRunLoopSourceRef source;
    NSDictionary *last;   /* view id: what the window was at the last look */
    int64_t last_focus;   /* this app's focused window then, or 0 */
    BOOL was_frontmost, looked;
}
@end

/* The observers with something to watch, not retained: each takes itself
 * off when it goes. */
static AAXObserver **live_observers;
static size_t live_count, live_room;
static NSTimer *observer_timer;
/* Observers are made, given notifications and dropped on any thread (AltTab
 * does it on threads of its own, an app at a time); their lists are kept
 * under this lock, and callbacks are made outside it (freemac 1.299). */
static pthread_mutex_t observer_mutex;
static pthread_once_t observer_mutex_once = PTHREAD_ONCE_INIT;
static void make_observer_mutex(void)
{
    pthread_mutexattr_t a;
    pthread_mutexattr_init(&a);
    pthread_mutexattr_settype(&a, PTHREAD_MUTEX_RECURSIVE);
    pthread_mutex_init(&observer_mutex, &a);
    pthread_mutexattr_destroy(&a);
}
static void observers_lock(void) { pthread_once(&observer_mutex_once, make_observer_mutex); pthread_mutex_lock(&observer_mutex); }
static void observers_unlock(void) { pthread_mutex_unlock(&observer_mutex); }

static BOOL is_live(AAXObserver *o)
{
    for (size_t i = 0; i < live_count; i++)
        if (live_observers[i] == o)
            return YES;
    return NO;
}

static void set_live(AAXObserver *o, BOOL on)
{
    if (on == is_live(o))
        return;
    if (on) {
        if (live_count == live_room) {
            live_room = live_room ? live_room * 2 : 8;
            live_observers = realloc(live_observers, live_room * sizeof *live_observers);
        }
        live_observers[live_count++] = o;
        return;
    }
    for (size_t i = 0; i < live_count; i++)
        if (live_observers[i] == o) {
            live_observers[i] = live_observers[--live_count];
            return;
        }
}

@implementation AAXObserver
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[AAXObserver class]; }
- (void)dealloc
{
    observers_lock();
    set_live(self, NO);
    observers_unlock();
    [registrations release];
    [last release];
    if (source) {
        CFRunLoopSourceInvalidate(source);
        CFRelease(source);
    }
    [super dealloc];
}
@end

CFTypeID AXObserverGetTypeID(void) { return (CFTypeID)[AAXObserver class]; }

static void source_perform(void *info) {}

static AXError new_observer(pid_t pid, void *callback, void *info_callback, id *out)
{
    if (!out || pid <= 0 || (!callback && !info_callback))
        return kAXErrorIllegalArgument;
    *out = nil;
    if (!AXIsProcessTrusted())
        return kAXErrorAPIDisabled;
    AAXObserver *o = [[AAXObserver alloc] init];
    o->pid = pid;
    o->callback = (FerryAXObserverCallback)callback;
    o->info_callback = (FerryAXObserverInfoCallback)info_callback;
    o->registrations = [[NSMutableArray alloc] init];
    CFRunLoopSourceContext ctx = {0};
    ctx.info = o;
    ctx.perform = source_perform;
    o->source = CFRunLoopSourceCreate(NULL, 0, &ctx);
    *out = o;
    return kAXErrorSuccess;
}

AXError AXObserverCreate(pid_t application, AXObserverCallback callback, AXObserverRef *outObserver)
{
    return new_observer(application, (void *)callback, NULL, (id *)outObserver);
}

AXError AXObserverCreateWithInfoCallback(pid_t application, AXObserverCallbackWithInfo callback,
                                         AXObserverRef *outObserver)
{
    return new_observer(application, NULL, (void *)callback, (id *)outObserver);
}

CFRunLoopSourceRef AXObserverGetRunLoopSource(AXObserverRef observer)
{
    return [(id)observer isKindOfClass:[AAXObserver class]] ? ((AAXObserver *)observer)->source : NULL;
}

static NSString *window_title(NSDictionary *w)
{
    return [w[@"title"] isKindOfClass:[NSString class]] ? w[@"title"] : @"";
}

static BOOL window_minimized(NSDictionary *w)
{
    id state = w[@"state"];
    id m = w[@"minimized"] ?: ([state isKindOfClass:[NSDictionary class]] ? state[@"minimized"] : nil);
    return [m boolValue];
}

/* What the observer's app has now: view id: {title, frame, minimized}. */
static NSDictionary *app_windows(AAXObserver *o, NSArray *windows, NSDictionary *pids)
{
    NSMutableDictionary *now = [NSMutableDictionary dictionary];
    for (NSDictionary *w in windows) {
        int64_t view = [w[@"id"] longLongValue];
        if ([pids[@(view)] intValue] != o->pid)
            continue;
        NSRect f = json_rect(w[@"geometry"]);
        now[@(view)] = @{
            @"title" : window_title(w),
            @"origin" : [NSValue valueWithPoint:f.origin],
            @"size" : [NSValue valueWithSize:f.size],
            @"minimized" : @(window_minimized(w)),
        };
    }
    return now;
}

static void deliver(AAXObserver *o, AAXElement *target, NSString *notification)
{
    /* copied, as a callback may remove registrations */
    observers_lock();
    NSArray *registered = [[o->registrations copy] autorelease];
    observers_unlock();
    for (AAXRegistration *r in registered) {
        if (![r->notification isEqual:notification])
            continue;
        AAXElement *on = r->element;
        BOOL match = [on isEqual:target] ||
                     (on->kind == AX_APPLICATION && target->kind == AX_WINDOW && on->pid == o->pid);
        if (!match)
            continue;
        if (o->info_callback)
            o->info_callback(o, target, (CFStringRef)notification, (CFDictionaryRef)@{}, r->refcon);
        else
            o->callback(o, target, (CFStringRef)notification, r->refcon);
    }
}

/* What changed for the observer's app since its last look, as
 * [element, notification] pairs to deliver; the look is kept. Called under
 * observers_lock(). */
static NSArray *look(AAXObserver *o, NSArray *windows, NSDictionary *pids, int64_t focus)
{
    NSDictionary *now = app_windows(o, windows, pids);
    BOOL mine = [pids[@(focus)] intValue] == o->pid;
    int64_t my_focus = mine ? focus : 0;
    if (!o->looked) {
        o->looked = YES;
        o->last = [now retain];
        o->last_focus = my_focus;
        o->was_frontmost = mine;
        return @[];
    }
    NSMutableArray *out = [NSMutableArray array];
    NSDictionary *before = o->last;
    AAXElement *app = [new_element(AX_APPLICATION, o->pid, nil, 0) autorelease];
    for (NSNumber *view in now) {
        NSDictionary *n = now[view], *b = before[view];
        AAXElement *w = [new_element(AX_WINDOW, o->pid, nil, [view longLongValue]) autorelease];
        if (!b)
            [out addObject:@[ w, @"AXWindowCreated" ]];
        else {
            if (![n[@"origin"] isEqual:b[@"origin"]])
                [out addObject:@[ w, @"AXWindowMoved" ]];
            if (![n[@"size"] isEqual:b[@"size"]])
                [out addObject:@[ w, @"AXWindowResized" ]];
            if (![n[@"title"] isEqual:b[@"title"]])
                [out addObject:@[ w, @"AXTitleChanged" ]];
            if ([n[@"minimized"] boolValue] != [b[@"minimized"] boolValue])
                [out addObject:@[ w, [n[@"minimized"] boolValue] ? @"AXWindowMiniaturized" : @"AXWindowDeminiaturized" ]];
        }
    }
    for (NSNumber *view in before)
        if (!now[view])
            [out addObject:@[ [new_element(AX_WINDOW, o->pid, nil, [view longLongValue]) autorelease],
                              @"AXUIElementDestroyed" ]];
    if (my_focus && my_focus != o->last_focus) {
        AAXElement *w = [new_element(AX_WINDOW, o->pid, nil, my_focus) autorelease];
        [out addObject:@[ w, @"AXFocusedWindowChanged" ]];
        [out addObject:@[ w, @"AXMainWindowChanged" ]];
    }
    if (mine != o->was_frontmost)
        [out addObject:@[ app, mine ? @"AXApplicationActivated" : @"AXApplicationDeactivated" ]];
    [o->last release];
    o->last = [now retain];
    o->last_focus = my_focus;
    o->was_frontmost = mine;
    return out;
}

@interface AAXObserverTimer : NSObject
@end
@implementation AAXObserverTimer
+ (void)fire:(NSTimer *)t
{
    if (!live_count || !AWayfireAvailable())
        return;
    /* While Wayfire's events are watched, it is asked only after one, and
     * every 2 seconds besides (a title can change without one): an app that
     * watches windows (AeroSpace) costs a 4 GB PC nothing while nothing
     * happens (freemac 1.301). */
    static unsigned long seen;
    static CFAbsoluteTime asked;
    unsigned long now_count = AWayfireEventCount();
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (AWayfireWatching() && now_count == seen && now - asked < 2)
        return;
    seen = now_count;
    asked = now;
    @autoreleasepool {
        NSArray *windows = wayfire_windows();
        NSDictionary *pids = window_pids();
        if (!windows || !pids)
            return;
        int64_t focus = focused_view();
        /* each observer's changes, found under the lock and delivered
         * outside it, as a callback may make or drop observers */
        NSMutableArray *observers = [NSMutableArray array], *changes = [NSMutableArray array];
        observers_lock();
        for (size_t i = 0; i < live_count; i++) {
            [observers addObject:live_observers[i]];
            [changes addObject:look(live_observers[i], windows, pids, focus)];
        }
        observers_unlock();
        for (NSUInteger i = 0; i < [observers count]; i++)
            for (NSArray *c in changes[i])
                deliver(observers[i], c[0], c[1]);
    }
}
@end

AXError AXObserverAddNotification(AXObserverRef observer, AXUIElementRef element, CFStringRef notification,
                                  void *refcon)
{
    if (![(id)observer isKindOfClass:[AAXObserver class]])
        return kAXErrorInvalidUIElementObserver;
    if (!notification)
        return kAXErrorIllegalArgument;
    AXError r = usable(element);
    if (r)
        return r;
    AAXObserver *o = (AAXObserver *)observer;
    observers_lock();
    for (AAXRegistration *x in o->registrations)
        if ([x->element isEqual:(id)element] && [x->notification isEqual:(NSString *)notification]) {
            observers_unlock();
            return kAXErrorNotificationAlreadyRegistered;
        }
    AAXRegistration *x = [[AAXRegistration alloc] init];
    x->element = [(id)element retain];
    x->notification = [(NSString *)notification copy];
    x->refcon = refcon;
    [o->registrations addObject:x];
    [x release];
    set_live(o, YES);
    BOOL first = !o->looked;
    observers_unlock();
    if (first && AWayfireAvailable()) {
        NSArray *windows = wayfire_windows();
        NSDictionary *pids = window_pids();
        int64_t focus = focused_view();
        observers_lock();
        if (windows && pids && !o->looked)
            look(o, windows, pids, focus);    /* the first look only notes what there is */
        observers_unlock();
    }
    static dispatch_once_t timer_once;
    AWayfireWatchEvents();
    dispatch_once(&timer_once, ^{
        void (^start)(void) = ^{
            observer_timer = [[NSTimer timerWithTimeInterval:0.25 target:[AAXObserverTimer class]
                                                    selector:@selector(fire:) userInfo:nil repeats:YES] retain];
            [[NSRunLoop mainRunLoop] addTimer:observer_timer forMode:NSRunLoopCommonModes];
        };
        if (pthread_main_np())
            start();
        else
            dispatch_async(dispatch_get_main_queue(), start);
    });
    return kAXErrorSuccess;
}

AXError AXObserverRemoveNotification(AXObserverRef observer, AXUIElementRef element, CFStringRef notification)
{
    if (![(id)observer isKindOfClass:[AAXObserver class]])
        return kAXErrorInvalidUIElementObserver;
    AAXObserver *o = (AAXObserver *)observer;
    observers_lock();
    for (NSUInteger i = 0; i < [o->registrations count]; i++) {
        AAXRegistration *x = o->registrations[i];
        if ([x->element isEqual:(id)element] && [x->notification isEqual:(NSString *)notification]) {
            [o->registrations removeObjectAtIndex:i];
            if (![o->registrations count])
                set_live(o, NO);
            observers_unlock();
            return kAXErrorSuccess;
        }
    }
    observers_unlock();
    return kAXErrorNotificationNotRegistered;
}

/* The keys these calls take, defined where the calls are (a program that
 * checks for a call before using it weak-links its key too). */
const CFStringRef kAXTrustedCheckOptionPrompt = (CFStringRef)@"AXTrustedCheckOptionPrompt";
const CFStringRef kTISPropertyUnicodeKeyLayoutData = (CFStringRef)@"TISPropertyUnicodeKeyLayoutData";
const CFStringRef kTISPropertyInputSourceID = (CFStringRef)@"TISPropertyInputSourceID";
const CFStringRef kTISPropertyLocalizedName = (CFStringRef)@"TISPropertyLocalizedName";
const CFStringRef kTISNotifySelectedKeyboardInputSourceChanged =
    (CFStringRef)@"TISNotifySelectedKeyboardInputSourceChanged";
const CFStringRef kTISNotifyEnabledKeyboardInputSourcesChanged =
    (CFStringRef)@"TISNotifyEnabledKeyboardInputSourcesChanged";
const CFStringRef kTISPropertyInputSourceType = (CFStringRef)@"TISPropertyInputSourceType";
const CFStringRef kTISPropertyInputSourceCategory = (CFStringRef)@"TISPropertyInputSourceCategory";
const CFStringRef kTISPropertyInputSourceLanguages = (CFStringRef)@"TISPropertyInputSourceLanguages";
const CFStringRef kTISPropertyInputSourceIsASCIICapable = (CFStringRef)@"TISPropertyInputSourceIsASCIICapable";
const CFStringRef kTISPropertyInputSourceIsEnabled = (CFStringRef)@"TISPropertyInputSourceIsEnabled";
const CFStringRef kTISPropertyInputSourceIsEnableCapable = (CFStringRef)@"TISPropertyInputSourceIsEnableCapable";
const CFStringRef kTISPropertyInputModeID = (CFStringRef)@"TISPropertyInputModeID";
const CFStringRef kTISPropertyInputSourceIsSelected = (CFStringRef)@"TISPropertyInputSourceIsSelected";
const CFStringRef kTISPropertyInputSourceIsSelectCapable = (CFStringRef)@"TISPropertyInputSourceIsSelectCapable";
const CFStringRef kTISPropertyBundleID = (CFStringRef)@"TISPropertyBundleID";
const CFStringRef kTISCategoryKeyboardInputSource = (CFStringRef)@"TISCategoryKeyboardInputSource";
const CFStringRef kTISTypeKeyboardLayout = (CFStringRef)@"TISTypeKeyboardLayout";
const CFStringRef kHISymbolicHotKeyCode = (CFStringRef)@"kHISymbolicHotKeyCode";
const CFStringRef kHISymbolicHotKeyModifiers = (CFStringRef)@"kHISymbolicHotKeyModifiers";
const CFStringRef kHISymbolicHotKeyEnabled = (CFStringRef)@"kHISymbolicHotKeyEnabled";

/* ---- a Carbon event as an NSEvent (freemac 1.225, Ferry 0.49.0) ----------------------- */

/* A hot key's event is a key down of the hot key's key and modifiers, at
 * the moment it came; any other Carbon event has no NSEvent. */
@implementation NSEvent (FerryCarbonEvents)
static char carbon_ref_key;
+ (NSEvent *)eventWithEventRef:(const void *)ref
{
    ACarbonEvent *event = (ACarbonEvent *)ref;
    if (!event || ![(id)event isKindOfClass:[ACarbonEvent class]] || event->cls != kEventClassKeyboard)
        return nil;
    for (ACarbonHotKey *hk in [hotkeys allValues]) {
        if (hk->hotKeyID.signature != event->hotKey.signature || hk->hotKeyID.id != event->hotKey.id)
            continue;
        NSString *chars = characters_for(hk->keyCode);
        NSEventType type = event->kind == kEventHotKeyReleased ? NSEventTypeKeyUp : NSEventTypeKeyDown;
        NSEvent *e = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:flags_for(hk->modifiers)
                                     timestamp:event->time windowNumber:0 context:nil characters:chars
                   charactersIgnoringModifiers:chars isARepeat:NO keyCode:(unsigned short)hk->keyCode];
        objc_setAssociatedObject(e, &carbon_ref_key, event, OBJC_ASSOCIATION_RETAIN);
        return e;
    }
    return nil;
}
/* A key event's Carbon form, made the first time it is asked for: Qt 4
 * reads the key's code, characters and modifiers from it, and typed only
 * the letter a without it (Natron, freemac 1.361). */
/* A mouse event's Carbon form holds the buttons held once it happened
 * (its chord), the button, the click count and where it was on the screen:
 * Qt 4 takes the buttons from it, and without them its pop-up lists saw a
 * press with no button held and never opened (Natron, freemac 1.361). */
static void mouse_event_ref(NSEvent *self, ACarbonEvent *e, NSEventType type)
{
    UInt32 bit = 1u << ([self buttonNumber] & 31), chord = (UInt32)[NSEvent pressedMouseButtons];
    switch (type) {
    case NSEventTypeLeftMouseDown: case NSEventTypeRightMouseDown: case NSEventTypeOtherMouseDown:
        e->kind = 1 /* kEventMouseDown */;
        chord |= bit;
        break;
    case NSEventTypeLeftMouseUp: case NSEventTypeRightMouseUp: case NSEventTypeOtherMouseUp:
        e->kind = 2 /* kEventMouseUp */;
        chord &= ~bit;
        break;
    case NSEventTypeLeftMouseDragged: case NSEventTypeRightMouseDragged: case NSEventTypeOtherMouseDragged:
        e->kind = 6 /* kEventMouseDragged */;
        chord |= bit;
        break;
    default:
        e->kind = 5 /* kEventMouseMoved */;
        break;
    }
    UInt16 button = (UInt16)([self buttonNumber] + 1);
    UInt32 clicks = type == NSEventTypeMouseMoved ? 0 : (UInt32)[self clickCount];
    NSPoint at = [self locationInWindow], local = at;
    NSWindow *w = [self window];
    if (w) {
        at = [w convertRectToScreen:NSMakeRect(at.x, at.y, 0, 0)].origin;
        local.y = NSHeight([[w contentView] frame]) - local.y;
    }
    CGFloat top = NSMaxY([[[NSScreen screens] firstObject] frame]);
    CGPoint global = CGPointMake(at.x, top - at.y), inwin = CGPointMake(local.x, local.y);
    SetEventParameter((EventRef)e, 'chor' /* kEventParamMouseChord */, 'magn', sizeof chord, &chord);
    SetEventParameter((EventRef)e, 'mbtn' /* kEventParamMouseButton */, 'mbtn', sizeof button, &button);
    SetEventParameter((EventRef)e, 'ccnt' /* kEventParamClickCount */, 'magn', sizeof clicks, &clicks);
    SetEventParameter((EventRef)e, 'mloc' /* kEventParamMouseLocation */, 'hipt', sizeof global, &global);
    SetEventParameter((EventRef)e, 'wmou' /* kEventParamWindowMouseLocation */, 'hipt', sizeof inwin, &inwin);
}

static BOOL is_mouse_type(NSEventType type)
{
    switch (type) {
    case NSEventTypeLeftMouseDown: case NSEventTypeLeftMouseUp: case NSEventTypeRightMouseDown:
    case NSEventTypeRightMouseUp: case NSEventTypeOtherMouseDown: case NSEventTypeOtherMouseUp:
    case NSEventTypeLeftMouseDragged: case NSEventTypeRightMouseDragged: case NSEventTypeOtherMouseDragged:
    case NSEventTypeMouseMoved:
        return YES;
    default:
        return NO;
    }
}

- (const void *)eventRef
{
    const void *ref = objc_getAssociatedObject(self, &carbon_ref_key);
    NSEventType type = [self type];
    BOOL mouse = is_mouse_type(type);
    if (ref || (!mouse && type != NSEventTypeKeyDown && type != NSEventTypeKeyUp && type != NSEventTypeFlagsChanged))
        return ref;
    ACarbonEvent *e = [[ACarbonEvent alloc] init];
    e->time = [self timestamp];
    if (mouse) {
        e->cls = 'mous' /* kEventClassMouse */;
        mouse_event_ref(self, e, type);
    } else {
        e->cls = kEventClassKeyboard;
        e->kind = type == NSEventTypeFlagsChanged ? kEventRawKeyModifiersChanged
                : type == NSEventTypeKeyUp       ? kEventRawKeyUp
                : [self isARepeat]               ? kEventRawKeyRepeat
                                                 : kEventRawKeyDown;
    }
    NSEventModifierFlags f = [self modifierFlags];
    UInt32 mods = 0;
    if (f & NSEventModifierFlagCommand)
        mods |= cmdKey;
    if (f & NSEventModifierFlagShift)
        mods |= shiftKey;
    if (f & NSEventModifierFlagCapsLock)
        mods |= alphaLock;
    if (f & NSEventModifierFlagOption)
        mods |= optionKey;
    if (f & NSEventModifierFlagControl)
        mods |= controlKey;
    SetEventParameter((EventRef)e, kEventParamKeyModifiers, 'magn' /* typeUInt32 */, sizeof mods, &mods);
    if (!mouse && type != NSEventTypeFlagsChanged) {
        UInt32 code = [self keyCode], kbd = LMGetKbdType();
        NSString *chars = [self characters] ?: @"";
        unichar u[16];
        NSUInteger n = MIN([chars length], (NSUInteger)16);
        [chars getCharacters:u range:NSMakeRange(0, n)];
        char c = n && u[0] < 128 ? (char)u[0] : 0;
        SetEventParameter((EventRef)e, kEventParamKeyCode, 'magn', sizeof code, &code);
        SetEventParameter((EventRef)e, kEventParamKeyboardType, 'magn', sizeof kbd, &kbd);
        SetEventParameter((EventRef)e, kEventParamKeyMacCharCodes, 'TEXT' /* typeChar */, n ? 1 : 0, &c);
        SetEventParameter((EventRef)e, kEventParamKeyUnicodes, 'utxt' /* typeUnicodeText */, n * sizeof(unichar), u);
    }
    objc_setAssociatedObject(self, &carbon_ref_key, e, OBJC_ASSOCIATION_RETAIN);
    [e release];
    return e;
}
@end

/* ---- text markers (freemac 1.274) ----------------------------------------------------
 * An app's opaque note of a place in its text, which Ferry only keeps: it doesn't look
 * inside other apps' text, so none comes from it. */

@interface AAXTextMarker : NSObject {
@public
    NSData *bytes;
}
@end
@implementation AAXTextMarker
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[AAXTextMarker class]; }
- (BOOL)isEqual:(id)o { return [o isKindOfClass:[AAXTextMarker class]] && [bytes isEqual:((AAXTextMarker *)o)->bytes]; }
- (NSUInteger)hash { return [bytes hash]; }
- (void)dealloc
{
    [bytes release];
    [super dealloc];
}
@end

@interface AAXTextMarkerRange : NSObject {
@public
    AAXTextMarker *start, *end;
}
@end
@implementation AAXTextMarkerRange
- (CFTypeID)_ferryCFTypeID { return (CFTypeID)[AAXTextMarkerRange class]; }
- (void)dealloc
{
    [start release];
    [end release];
    [super dealloc];
}
@end

CFTypeID AXTextMarkerGetTypeID(void) { return (CFTypeID)[AAXTextMarker class]; }
CFTypeID AXTextMarkerRangeGetTypeID(void) { return (CFTypeID)[AAXTextMarkerRange class]; }

CFTypeRef AXTextMarkerCreate(CFAllocatorRef allocator, const UInt8 *bytes, CFIndex length)
{
    if (length < 0 || (length && !bytes))
        return NULL;
    AAXTextMarker *m = [[AAXTextMarker alloc] init];
    m->bytes = [[NSData alloc] initWithBytes:bytes length:(NSUInteger)length];
    return m;
}

CFIndex AXTextMarkerGetLength(CFTypeRef marker)
{
    return [(id)marker isKindOfClass:[AAXTextMarker class]] ? (CFIndex)[((AAXTextMarker *)marker)->bytes length] : 0;
}

const UInt8 *AXTextMarkerGetBytePtr(CFTypeRef marker)
{
    return [(id)marker isKindOfClass:[AAXTextMarker class]] ? [((AAXTextMarker *)marker)->bytes bytes] : NULL;
}

CFTypeRef AXTextMarkerRangeCreate(CFAllocatorRef allocator, CFTypeRef start, CFTypeRef end)
{
    if (![(id)start isKindOfClass:[AAXTextMarker class]] || ![(id)end isKindOfClass:[AAXTextMarker class]])
        return NULL;
    AAXTextMarkerRange *r = [[AAXTextMarkerRange alloc] init];
    r->start = [(id)start retain];
    r->end = [(id)end retain];
    return r;
}

CFTypeRef AXTextMarkerRangeCopyStartMarker(CFTypeRef range)
{
    return [(id)range isKindOfClass:[AAXTextMarkerRange class]] ? [((AAXTextMarkerRange *)range)->start retain] : NULL;
}

CFTypeRef AXTextMarkerRangeCopyEndMarker(CFTypeRef range)
{
    return [(id)range isKindOfClass:[AAXTextMarkerRange class]] ? [((AAXTextMarkerRange *)range)->end retain] : NULL;
}

/* ---- more of Carbon, for Qt 4 (freemac 1.361, Natron) ----------------------------------
 * Qt 4's Cocoa port still looks into the event queue, keeps timers on the
 * event loop, asks which Aqua variant is in use and walks the window list. */

/* Events posted to the queue are handed straight to the main run loop (see
 * PostEventToQueue), so the queue never holds one to count, find or take. */
UInt32 GetNumEventsInQueue(EventQueueRef queue) { return 0; }
EventRef FindSpecificEventInQueue(EventQueueRef queue, void *comparator, void *data) { return NULL; }
OSStatus RemoveEventFromQueue(EventQueueRef queue, EventRef ref) { return -9880; /* eventNotInQueueErr */ }

/* An event loop timer: a run loop timer on that loop, in the common modes,
 * calling the handler with the timer and its data. */
typedef void (*AEventLoopTimerProc)(void *timer, void *data);
@interface ACarbonTimer : NSObject {
@public
    CFRunLoopTimerRef timer;
    AEventLoopTimerProc handler;
    void *data;
}
@end
@implementation ACarbonTimer
@end

static void carbon_timer_fired(CFRunLoopTimerRef t, void *info)
{
    ACarbonTimer *ct = info;
    if (ct->handler)
        ct->handler(ct, ct->data);
}

OSStatus InstallEventLoopTimer(void *loop, double delay, double interval, AEventLoopTimerProc handler, void *data,
                               void **out)
{
    if (!handler)
        return paramErr;
    ACarbonTimer *ct = [[ACarbonTimer alloc] init];
    ct->handler = handler;
    ct->data = data;
    CFRunLoopTimerContext ctx = {0, ct, NULL, NULL, NULL};
    ct->timer = CFRunLoopTimerCreate(NULL, CFAbsoluteTimeGetCurrent() + delay, interval > 0 ? interval : 0, 0, 0,
                                     carbon_timer_fired, &ctx);
    CFRunLoopAddTimer(loop ? (CFRunLoopRef)loop : CFRunLoopGetCurrent(), ct->timer, kCFRunLoopCommonModes);
    if (out)
        *out = ct;
    return noErr;
}

OSStatus RemoveEventLoopTimer(void *ref)
{
    ACarbonTimer *ct = (ACarbonTimer *)ref;
    if (!ct)
        return paramErr;
    if (ct->timer) {
        CFRunLoopTimerInvalidate(ct->timer);
        CFRelease(ct->timer);
        ct->timer = NULL;
    }
    [ct release];
    return noErr;
}

OSStatus SetEventLoopTimerNextFireTime(void *ref, double next)
{
    ACarbonTimer *ct = (ACarbonTimer *)ref;
    if (!ct || !ct->timer)
        return paramErr;
    CFRunLoopTimerSetNextFireDate(ct->timer, CFAbsoluteTimeGetCurrent() + next);
    return noErr;
}

/* The Aqua variant in use: freemac's own look stands where Aqua is. */
OSStatus CopyThemeIdentifier(CFStringRef *outIdentifier)
{
    if (!outIdentifier)
        return paramErr;
    *outIdentifier = CFSTR("com.apple.theme.appearance.aqua");
    return noErr;
}

/* The window list, front to back, as window numbers. */
void NSCountWindows(NSInteger *count)
{
    if (count)
        *count = (NSInteger)[[NSApp orderedWindows] count];
}

void NSWindowList(NSInteger size, NSInteger list[])
{
    NSInteger i = 0;
    for (NSWindow *w in [NSApp orderedWindows]) {
        if (i >= size)
            break;
        list[i++] = w.windowNumber;
    }
}

/* Component Manager: no components (QuickTime codecs, Script Editor's
 * scripting components) are installed. */
void *OpenDefaultComponent(OSType componentType, OSType componentSubType) { return NULL; }
OSErr CloseComponent(void *instance) { return instance ? noErr : -2002; /* badComponentInstance */ }

/* Open Scripting Architecture: no scripting component, so nothing compiles
 * or runs through it (Ferry's osascript program runs scripts itself). */
#define A_OSA_NO_COMPONENT (-1750) /* errOSASystemError */
OSStatus OSACompile(void *component, const void *source, SInt32 modeFlags, UInt32 *scriptID) { return A_OSA_NO_COMPONENT; }
OSStatus OSAExecute(void *component, UInt32 scriptID, UInt32 contextID, SInt32 modeFlags, UInt32 *resultID)
{
    return A_OSA_NO_COMPONENT;
}
OSStatus OSADisplay(void *component, UInt32 valueID, OSType desiredType, SInt32 modeFlags, void *resultText)
{
    return A_OSA_NO_COMPONENT;
}
OSStatus OSADispose(void *component, UInt32 scriptID) { return A_OSA_NO_COMPONENT; }
OSStatus OSAScriptError(void *component, OSType selector, OSType desiredType, void *result) { return A_OSA_NO_COMPONENT; }
