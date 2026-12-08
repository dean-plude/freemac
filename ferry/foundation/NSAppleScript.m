/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Foundation: NSAppleScript. Ferry has its own AppleScript, the
 * stand-in for the Mac's osascript (src/osascript.c, freemac 1.326), and a
 * script runs there: compiling reads the script without running it, and
 * running answers what the script came to, as text, or nil with the error
 * dictionary Apple documents (the message, the number and where in the
 * source it happened). Before 1.326 a script never ran (freemac 1.213).
 *
 * Written from Apple's public documentation of NSAppleScript; no Apple code
 * was used. */
#import "FInternal.h"
#import <Foundation/NSAppleScript.h>
#include <unistd.h>

NSString *const NSAppleScriptErrorMessage = @"NSAppleScriptErrorMessage";
NSString *const NSAppleScriptErrorNumber = @"NSAppleScriptErrorNumber";
NSString *const NSAppleScriptErrorAppName = @"NSAppleScriptErrorAppName";
NSString *const NSAppleScriptErrorBriefMessage = @"NSAppleScriptErrorBriefMessage";
NSString *const NSAppleScriptErrorRange = @"NSAppleScriptErrorRange";

/* errOSASystemError, the Open Scripting Architecture's general failure */
enum { F_OSA_SYSTEM_ERROR = -1750 };

/* An error's details, read back in the order they are given, the message
 * first: OpenBoard shows the first of an error's values as the text of an
 * alert, when a script it runs as it quits fails (freemac 1.393), and a
 * number there ended it. */
@interface FScriptErrorInfo : NSDictionary {
    NSArray *_keys, *_values;
}
@end
@implementation FScriptErrorInfo
- (instancetype)initWithObjects:(const id[])objects forKeys:(const id<NSCopying>[])keys count:(NSUInteger)count
{
    _keys = [[NSArray alloc] initWithObjects:(const id *)keys count:count];
    _values = [[NSArray alloc] initWithObjects:objects count:count];
    return self;
}
- (void)dealloc
{
    [_keys release];
    [_values release];
    [super dealloc];
}
- (NSUInteger)count { return [_keys count]; }
- (id)objectForKey:(id)key
{
    NSUInteger at = key ? [_keys indexOfObject:key] : NSNotFound;
    return at == NSNotFound ? nil : [_values objectAtIndex:at];
}
- (NSEnumerator *)keyEnumerator { return [_keys objectEnumerator]; }
- (NSArray *)allKeys { return _keys; }
- (NSArray *)allValues { return _values; }
@end

static NSDictionary *script_error(NSString *message, NSInteger number, NSRange range)
{
    id keys[] = {NSAppleScriptErrorMessage, NSAppleScriptErrorBriefMessage, NSAppleScriptErrorNumber,
                 NSAppleScriptErrorAppName, NSAppleScriptErrorRange};
    id values[] = {message, message, @(number), [[NSProcessInfo processInfo] processName] ?: @"",
                   [NSValue valueWithRange:range]};
    return [[[FScriptErrorInfo alloc] initWithObjects:values forKeys:keys count:5] autorelease];
}

/* Runs the source through osascript (or only reads it, with check). On
 * success answers YES and what it printed; otherwise the error, read from
 * osascript's last line: "START:END: execution error: MESSAGE (NUMBER)". */
static BOOL run_osascript(NSString *source, BOOL check, NSString **output, NSDictionary **error)
{
    NSString *dir = NSTemporaryDirectory();
    NSString *base = [NSString stringWithFormat:@"ferry-applescript-%d-%u", getpid(), arc4random()];
    NSString *scriptPath = [dir stringByAppendingPathComponent:[base stringByAppendingString:@".applescript"]];
    NSString *errPath = [dir stringByAppendingPathComponent:[base stringByAppendingString:@".err"]];
    NSRange whole = NSMakeRange(0, [source length]);
    if (![source ?: @"" writeToFile:scriptPath atomically:NO encoding:NSUTF8StringEncoding error:NULL] ||
        ![[NSFileManager defaultManager] createFileAtPath:errPath contents:nil attributes:nil]) {
        *error = script_error(@"The script couldn't be handed to AppleScript.", F_OSA_SYSTEM_ERROR, whole);
        return NO;
    }
    NSTask *task = [[[NSTask alloc] init] autorelease];
    [task setLaunchPath:@"/usr/bin/osascript"];
    [task setArguments:check ? @[ @"--check", scriptPath ] : @[ scriptPath ]];
    NSPipe *out = [NSPipe pipe];
    [task setStandardOutput:out];
    [task setStandardError:[NSFileHandle fileHandleForWritingAtPath:errPath]];
    [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
    NSError *launchError = nil;
    BOOL ok = NO;
    if ([task launchAndReturnError:&launchError]) {
        NSData *data = [[out fileHandleForReading] readDataToEndOfFile];
        [task waitUntilExit];
        NSString *text = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease] ?: @"";
        if ([text hasSuffix:@"\n"])
            text = [text substringToIndex:[text length] - 1];
        if ([task terminationStatus] == 0) {
            *output = text;
            ok = YES;
        } else {
            NSString *errs = [NSString stringWithContentsOfFile:errPath encoding:NSUTF8StringEncoding error:NULL] ?: @"";
            /* what the script logged comes first; the error is the last line */
            NSArray *lines = [[errs stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]]
                componentsSeparatedByString:@"\n"];
            NSString *last = [lines lastObject] ?: @"";
            NSString *message = last;
            NSInteger number = F_OSA_SYSTEM_ERROR;
            NSRange range = whole;
            unsigned long from = 0, to = 0;
            int used = 0;
            const char *c = [last UTF8String];
            if (c && sscanf(c, "%lu:%lu: %n", &from, &to, &used) == 2 && used > 0) {
                NSString *rest = [last substringFromIndex:[[NSString stringWithUTF8String:c] length] -
                                                          [[NSString stringWithUTF8String:c + used] length]];
                for (NSString *kind in @[ @"execution error: ", @"syntax error: " ])
                    if ([rest hasPrefix:kind]) {
                        rest = [rest substringFromIndex:[kind length]];
                        break;
                    }
                NSRange open = [rest rangeOfString:@" (" options:NSBackwardsSearch];
                if (open.location != NSNotFound && [rest hasSuffix:@")"]) {
                    number = [[rest substringWithRange:NSMakeRange(NSMaxRange(open), [rest length] - NSMaxRange(open) - 1)]
                        integerValue];
                    rest = [rest substringToIndex:open.location];
                }
                message = rest;
                if (from <= to && to <= [source length])
                    range = NSMakeRange(from, to - from);
            }
            if (![message length])
                message = @"The script couldn't be run.";
            *error = script_error(message, number, range);
        }
    } else {
        *error = script_error(@"AppleScript couldn't be started.", F_OSA_SYSTEM_ERROR, whole);
    }
    [[NSFileManager defaultManager] removeItemAtPath:scriptPath error:NULL];
    [[NSFileManager defaultManager] removeItemAtPath:errPath error:NULL];
    return ok;
}

@implementation NSAppleScript {
    NSString *_source;
    BOOL _compiled;
}

- (instancetype)initWithSource:(NSString *)source
{
    if ((self = [super init]))
        _source = [source copy];
    return self;
}
- (instancetype)init { return [self initWithSource:nil]; }
- (instancetype)initWithContentsOfURL:(NSURL *)url error:(NSDictionary<NSString *, id> **)errorInfo
{
    NSString *s = [url isFileURL] ? [NSString stringWithContentsOfFile:[url path] encoding:NSUTF8StringEncoding
                                                                  error:NULL]
                                  : nil;
    if (!s || [s hasPrefix:@"FasdUAS"]) {
        /* a compiled script (.scpt) or a file that can't be read */
        if (errorInfo)
            *errorInfo = @{
                NSAppleScriptErrorMessage : @"The script couldn't be read.",
                NSAppleScriptErrorBriefMessage : @"The script couldn't be read.",
                NSAppleScriptErrorNumber : @(-43), /* fnfErr */
                NSAppleScriptErrorAppName : [[NSProcessInfo processInfo] processName] ?: @"",
            };
        [self release];
        return nil;
    }
    return [self initWithSource:s];
}
- (void)dealloc
{
    [_source release];
    [super dealloc];
}
- (id)copyWithZone:(NSZone *)zone { return [[NSAppleScript allocWithZone:zone] initWithSource:_source]; }

- (NSString *)source { return _source; }
- (BOOL)isCompiled { return _compiled; }

- (BOOL)compileAndReturnError:(NSDictionary<NSString *, id> **)errorInfo
{
    if (_compiled)
        return YES;
    NSString *output = nil;
    NSDictionary *e = nil;
    _compiled = run_osascript(_source, YES, &output, &e);
    if (!_compiled && errorInfo)
        *errorInfo = e;
    return _compiled;
}
- (NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary<NSString *, id> **)errorInfo
{
    NSString *output = nil;
    NSDictionary *e = nil;
    if (!run_osascript(_source, NO, &output, &e)) {
        if (errorInfo)
            *errorInfo = e;
        return nil;
    }
    _compiled = YES;
    /* a script that comes to nothing answers the null descriptor */
    return [output length] ? [NSAppleEventDescriptor descriptorWithString:output]
                           : [NSAppleEventDescriptor nullDescriptor];
}
- (NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary<NSString *, id> **)errorInfo
{
    return [self executeAndReturnError:errorInfo];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<NSAppleScript %p, %lu characters of source, %@>", self,
                                      (unsigned long)[_source length], _compiled ? @"compiled" : @"not compiled"];
}
@end

/* ---- NSScriptCommand (freemac 1.221, Ferry 0.45.0) ---- */

@implementation NSScriptCommand {
    NSScriptCommandDescription *_description;
    id _direct, _expected;
    NSDictionary *_arguments;
    NSInteger _errorNumber;
    NSString *_errorString;
    NSAppleEventDescriptor *_offending;
    BOOL _suspended;
}
+ (NSScriptCommand *)currentCommand { return nil; }
- (instancetype)initWithCommandDescription:(NSScriptCommandDescription *)commandDef
{
    if ((self = [super init]))
        _description = [(id)commandDef retain];
    return self;
}
- (instancetype)init { return [self initWithCommandDescription:nil]; }
- (instancetype)initWithCoder:(NSCoder *)coder { return [self init]; }
- (void)encodeWithCoder:(NSCoder *)coder {}
- (void)dealloc
{
    [(id)_description release];
    [_direct release];
    [_expected release];
    [_arguments release];
    [_errorString release];
    [_offending release];
    [super dealloc];
}
- (NSScriptCommandDescription *)commandDescription { return _description; }
- (id)directParameter { return _direct; }
- (void)setDirectParameter:(id)p
{
    [p retain];
    [_direct release];
    _direct = p;
}
- (NSDictionary *)arguments { return _arguments ?: @{}; }
- (void)setArguments:(NSDictionary *)a
{
    id wasArguments = _arguments;
    _arguments = [a copy];
    [wasArguments release];
}
/* no object specifiers to evaluate: the arguments as they are */
- (NSDictionary *)evaluatedArguments { return [self arguments]; }
- (id)evaluatedReceivers { return nil; }
- (BOOL)isWellFormed { return YES; }
- (NSInteger)scriptErrorNumber { return _errorNumber; }
- (void)setScriptErrorNumber:(NSInteger)n { _errorNumber = n; }
- (NSString *)scriptErrorString { return _errorString; }
- (void)setScriptErrorString:(NSString *)s
{
    id wasErrorString = _errorString;
    _errorString = [s copy];
    [wasErrorString release];
}
- (id)scriptErrorExpectedTypeDescriptor { return _expected; }
- (void)setScriptErrorExpectedTypeDescriptor:(id)d
{
    [d retain];
    [_expected release];
    _expected = d;
}
- (NSAppleEventDescriptor *)scriptErrorOffendingObjectDescriptor { return _offending; }
- (void)setScriptErrorOffendingObjectDescriptor:(NSAppleEventDescriptor *)d
{
    [d retain];
    [_offending release];
    _offending = d;
}
- (NSAppleEventDescriptor *)appleEvent { return nil; }
- (id)performDefaultImplementation { return nil; }
- (id)executeCommand { return [self performDefaultImplementation]; }
- (void)suspendExecution { _suspended = YES; }
- (void)resumeExecutionWithResult:(id)result { _suspended = NO; }
@end

/* ---- the Standard Suite's commands (freemac 1.309, UTM) ----
 * Scriptable apps subclass these to make, copy and delete their own
 * objects; with no AppleScript to send them they only need to exist. */
@implementation NSCloneCommand
- (void)setReceiversSpecifier:(NSScriptObjectSpecifier *)receiversRef {}
- (NSScriptObjectSpecifier *)keySpecifier { return nil; }
@end
@implementation NSCloseCommand
- (NSInteger)saveOptions { return 0; }
@end
@implementation NSCountCommand
@end
@implementation NSCreateCommand
- (NSScriptClassDescription *)createClassDescription { return nil; }
- (NSDictionary *)resolvedKeyDictionary { return [self evaluatedArguments]; }
@end
@implementation NSDeleteCommand
- (void)setReceiversSpecifier:(NSScriptObjectSpecifier *)receiversRef {}
- (NSScriptObjectSpecifier *)keySpecifier { return nil; }
@end
@implementation NSExistsCommand
@end
@implementation NSGetCommand
@end
@implementation NSMoveCommand
- (void)setReceiversSpecifier:(NSScriptObjectSpecifier *)receiversRef {}
- (NSScriptObjectSpecifier *)keySpecifier { return nil; }
@end
@implementation NSQuitCommand
- (NSInteger)saveOptions { return 0; }
@end
@implementation NSSetCommand
- (void)setReceiversSpecifier:(NSScriptObjectSpecifier *)receiversRef {}
- (NSScriptObjectSpecifier *)keySpecifier { return nil; }
@end

/* ---- NSScriptKeyValueCoding (freemac 1.309, UTM) ----
 * The element calls scripting goes through, on top of key-value coding;
 * UTM swaps its own versions in as it starts, so they must be there. */
static NSString *key_suffix(NSString *key)
{
    if (![key length])
        return key;
    return [[[key substringToIndex:1] uppercaseString] stringByAppendingString:[key substringFromIndex:1]];
}

@implementation NSObject (FerryScriptKeyValueCoding)
- (id)valueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key
{
    id all = [self valueForKey:key];
    if (![all respondsToSelector:@selector(objectAtIndex:)] || index >= [all count])
        return nil;
    return [all objectAtIndex:index];
}
- (id)valueWithName:(NSString *)name inPropertyWithKey:(NSString *)key
{
    for (id o in [self valueForKey:key])
        if ([o respondsToSelector:@selector(name)] && [[o valueForKey:@"name"] isEqual:name])
            return o;
    return nil;
}
- (id)valueWithUniqueID:(id)uniqueID inPropertyWithKey:(NSString *)key
{
    for (id o in [self valueForKey:key])
        if ([o respondsToSelector:@selector(uniqueID)] && [[o valueForKey:@"uniqueID"] isEqual:uniqueID])
            return o;
    return nil;
}
- (void)insertValue:(id)value atIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key
{
    SEL s = NSSelectorFromString([NSString stringWithFormat:@"insertIn%@:atIndex:", key_suffix(key)]);
    if ([self respondsToSelector:s])
        ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(self, s, value, index);
    else
        [[self mutableArrayValueForKey:key] insertObject:value atIndex:index];
}
- (void)insertValue:(id)value inPropertyWithKey:(NSString *)key
{
    SEL s = NSSelectorFromString([NSString stringWithFormat:@"insertIn%@:", key_suffix(key)]);
    if ([self respondsToSelector:s])
        ((void (*)(id, SEL, id))objc_msgSend)(self, s, value);
    else
        [[self mutableArrayValueForKey:key] addObject:value];
}
- (void)removeValueAtIndex:(NSUInteger)index fromPropertyWithKey:(NSString *)key
{
    SEL s = NSSelectorFromString([NSString stringWithFormat:@"removeFrom%@AtIndex:", key_suffix(key)]);
    if ([self respondsToSelector:s])
        ((void (*)(id, SEL, NSUInteger))objc_msgSend)(self, s, index);
    else
        [[self mutableArrayValueForKey:key] removeObjectAtIndex:index];
}
- (void)replaceValueAtIndex:(NSUInteger)index inPropertyWithKey:(NSString *)key withValue:(id)value
{
    SEL s = NSSelectorFromString([NSString stringWithFormat:@"replaceIn%@:atIndex:", key_suffix(key)]);
    if ([self respondsToSelector:s])
        ((void (*)(id, SEL, id, NSUInteger))objc_msgSend)(self, s, value, index);
    else
        [[self mutableArrayValueForKey:key] replaceObjectAtIndex:index withObject:value];
}
- (id)coerceValue:(id)value forKey:(NSString *)key { return value; }
@end
