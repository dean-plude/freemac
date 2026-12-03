/* SPDX-License-Identifier: GPL-3.0-or-later
 * Ferry's Foundation: NSAppleScript. There is no AppleScript here, and no
 * Mac applications to send its Apple events to, so a script keeps its
 * source and is never compiled or run: compiling answers NO and running
 * answers nil, each with the error dictionary Apple documents, and the
 * first time a program tries, Ferry says so once on standard error. A
 * program that checks for the error carries on without the script's
 * result.
 *
 * Written from Apple's public documentation of NSAppleScript; no Apple code
 * was used. */
#import "FInternal.h"
#import <Foundation/NSAppleScript.h>

NSString *const NSAppleScriptErrorMessage = @"NSAppleScriptErrorMessage";
NSString *const NSAppleScriptErrorNumber = @"NSAppleScriptErrorNumber";
NSString *const NSAppleScriptErrorAppName = @"NSAppleScriptErrorAppName";
NSString *const NSAppleScriptErrorBriefMessage = @"NSAppleScriptErrorBriefMessage";
NSString *const NSAppleScriptErrorRange = @"NSAppleScriptErrorRange";

/* errOSASystemError, the Open Scripting Architecture's general failure */
enum { F_OSA_SYSTEM_ERROR = -1750 };

static void say_once(void)
{
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        fprintf(stderr, "ferry: AppleScript isn't supported; NSAppleScript runs no scripts and answers an error\n");
    });
}

@implementation NSAppleScript {
    NSString *_source;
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
    if (!s) {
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
- (BOOL)isCompiled { return NO; }

- (NSDictionary *)_ferryError
{
    say_once();
    NSString *message = @"AppleScript isn't available in Ferry, so the script can't be compiled or run.";
    return @{
        NSAppleScriptErrorMessage : message,
        NSAppleScriptErrorBriefMessage : @"AppleScript isn't available.",
        NSAppleScriptErrorNumber : @(F_OSA_SYSTEM_ERROR),
        NSAppleScriptErrorAppName : [[NSProcessInfo processInfo] processName] ?: @"",
        NSAppleScriptErrorRange : [NSValue valueWithRange:NSMakeRange(0, [_source length])],
    };
}
- (BOOL)compileAndReturnError:(NSDictionary<NSString *, id> **)errorInfo
{
    NSDictionary *e = [self _ferryError];
    if (errorInfo)
        *errorInfo = e;
    return NO;
}
- (NSAppleEventDescriptor *)executeAndReturnError:(NSDictionary<NSString *, id> **)errorInfo
{
    NSDictionary *e = [self _ferryError];
    if (errorInfo)
        *errorInfo = e;
    return nil;
}
- (NSAppleEventDescriptor *)executeAppleEvent:(NSAppleEventDescriptor *)event error:(NSDictionary<NSString *, id> **)errorInfo
{
    return [self executeAndReturnError:errorInfo];
}
- (NSString *)description
{
    return [NSString stringWithFormat:@"<NSAppleScript %p, %lu characters of source, not compiled>", self,
                                      (unsigned long)[_source length]];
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
