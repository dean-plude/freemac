/* SPDX-License-Identifier: GPL-3.0-or-later
 * The Mac's defaults command, for Mac programs that run it to read or
 * change settings: Gramps asks it for AppleLocale and AppleLanguages as it
 * starts (freemac 1.343). It reads and writes the settings Ferry keeps for each
 * program, in ~/.config/ferry/preferences/DOMAIN.plist, and the global
 * domain (-g) in .GlobalPreferences.plist there.
 *
 *   defaults read [DOMAIN [KEY]]       defaults read-type DOMAIN KEY
 *   defaults write DOMAIN KEY VALUE    defaults write DOMAIN KEY -TYPE VALUE...
 *   defaults write DOMAIN PLIST        defaults delete DOMAIN [KEY]
 *   defaults domains                   defaults export DOMAIN PATH|-
 *   defaults import DOMAIN PATH|-      defaults rename DOMAIN OLD NEW
 *
 * A DOMAIN is a program's identifier, -g (or -globalDomain, NSGlobalDomain)
 * for the settings every program sees, or the path of a plist file. */
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <string.h>

static NSString *preferences_folder(void)
{
    const char *x = getenv("XDG_CONFIG_HOME");
    NSString *config = x && x[0] == '/' ? [NSString stringWithUTF8String:x]
                                        : [NSHomeDirectory() stringByAppendingPathComponent:@".config"];
    return [[config stringByAppendingPathComponent:@"ferry"] stringByAppendingPathComponent:@"preferences"];
}

static BOOL is_global(NSString *domain)
{
    return [domain isEqualToString:@"-g"] || [domain isEqualToString:@"-globalDomain"] ||
           [domain isEqualToString:@"NSGlobalDomain"] || [domain isEqualToString:@"Apple Global Domain"];
}

/* the file a domain's settings are kept in */
static NSString *domain_file(NSString *domain)
{
    if (is_global(domain))
        return [preferences_folder() stringByAppendingPathComponent:@".GlobalPreferences.plist"];
    if ([domain hasPrefix:@"/"] || [domain hasPrefix:@"~"]) {
        NSString *path = [domain stringByExpandingTildeInPath];
        if (![[path pathExtension] isEqualToString:@"plist"] && ![[NSFileManager defaultManager] fileExistsAtPath:path])
            path = [path stringByAppendingPathExtension:@"plist"];
        return path;
    }
    return [preferences_folder() stringByAppendingPathComponent:[domain stringByAppendingPathExtension:@"plist"]];
}

/* how errors name the global domain, as a Mac's does */
static NSString *domain_name(NSString *domain)
{
    return is_global(domain) ? @"kCFPreferencesAnyApplication" : domain;
}

/* What the domain holds: its file, and for the global domain what the
 * system keeps there too (the user's languages and locale). */
static NSDictionary *read_domain(NSString *domain)
{
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    if (is_global(domain)) {
        NSDictionary *system = [[NSUserDefaults standardUserDefaults] persistentDomainForName:NSGlobalDomain];
        if (system)
            [d addEntriesFromDictionary:system];
    }
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:domain_file(domain)];
    if (saved)
        [d addEntriesFromDictionary:saved];
    return [d count] || saved ? d : nil;
}

static BOOL write_domain(NSString *domain, NSDictionary *values)
{
    NSString *file = domain_file(domain);
    [[NSFileManager defaultManager] createDirectoryAtPath:[file stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES attributes:nil error:NULL];
    NSError *error = nil;
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:values format:NSPropertyListXMLFormat_v1_0
                                                             options:0 error:&error];
    if (!data || ![data writeToFile:file atomically:YES]) {
        fprintf(stderr, "Could not write domain %s\n", [domain_name(domain) UTF8String]);
        return NO;
    }
    return YES;
}

/* the settings the domain's file alone holds, to change and write back */
static NSMutableDictionary *saved_domain(NSString *domain)
{
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:domain_file(domain)];
    return saved ? [[saved mutableCopy] autorelease] : [NSMutableDictionary dictionary];
}

/* ---- printing, in the old-style property list form the command prints ---- */

static BOOL bare(NSString *s)
{
    if (![s length])
        return NO;
    for (NSUInteger i = 0; i < [s length]; i++) {
        unichar c = [s characterAtIndex:i];
        if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')))
            return NO;
    }
    return YES;
}

static void append_string(NSMutableString *out, NSString *s)
{
    if (bare(s)) {
        [out appendString:s];
        return;
    }
    [out appendString:@"\""];
    for (NSUInteger i = 0; i < [s length]; i++) {
        unichar c = [s characterAtIndex:i];
        switch (c) {
        case '"': [out appendString:@"\\\""]; break;
        case '\\': [out appendString:@"\\\\"]; break;
        case '\n': [out appendString:@"\\n"]; break;
        case '\t': [out appendString:@"\\t"]; break;
        default: [out appendFormat:@"%C", c];
        }
    }
    [out appendString:@"\""];
}

static void indent(NSMutableString *out, int level)
{
    for (int i = 0; i < level; i++)
        [out appendString:@"    "];
}

static BOOL is_bool(id v)
{
    return [v isKindOfClass:[NSNumber class]] && (v == (id)kCFBooleanTrue || v == (id)kCFBooleanFalse ||
                                                  !strcmp([v objCType], @encode(BOOL)) || !strcmp([v objCType], "B"));
}

static void append_value(NSMutableString *out, id v, int level)
{
    if ([v isKindOfClass:[NSString class]]) {
        append_string(out, v);
    } else if ([v isKindOfClass:[NSNumber class]]) {
        if (is_bool(v))
            [out appendString:[v boolValue] ? @"1" : @"0"];
        else
            [out appendString:[v stringValue]];
    } else if ([v isKindOfClass:[NSDate class]]) {
        NSDateFormatter *f = [[[NSDateFormatter alloc] init] autorelease];
        [f setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
        [f setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
        [f setDateFormat:@"yyyy-MM-dd HH:mm:ss '+0000'"];
        append_string(out, [f stringFromDate:v]);
    } else if ([v isKindOfClass:[NSData class]]) {
        NSData *d = v;
        const unsigned char *b = [d bytes];
        [out appendFormat:@"{length = %lu, bytes = 0x", (unsigned long)[d length]];
        for (NSUInteger i = 0; i < [d length]; i++)
            [out appendFormat:@"%02x", b[i]];
        [out appendString:@"}"];
    } else if ([v isKindOfClass:[NSArray class]]) {
        if (level)
            indent(out, level);
        [out appendString:@"(\n"];
        NSUInteger n = [v count], i = 0;
        for (id item in v) {
            indent(out, level + 1);
            append_value(out, item, level + 1);
            [out appendString:++i < n ? @",\n" : @"\n"];
        }
        indent(out, level);
        [out appendString:@")"];
    } else if ([v isKindOfClass:[NSDictionary class]]) {
        if (level)
            indent(out, level);
        [out appendString:@"{\n"];
        NSArray *keys = [[v allKeys] sortedArrayUsingSelector:@selector(compare:)];
        for (NSString *k in keys) {
            indent(out, level + 1);
            append_string(out, [k description]);
            [out appendString:@" = "];
            append_value(out, [v objectForKey:k], level + 1);
            [out appendString:@";\n"];
        }
        indent(out, level);
        [out appendString:@"}"];
    } else {
        append_string(out, [v description]);
    }
}

static void print_value(id v)
{
    NSMutableString *out = [NSMutableString string];
    if ([v isKindOfClass:[NSString class]])
        [out appendString:v];   /* a string alone prints as it is */
    else
        append_value(out, v, 0);
    printf("%s\n", [out UTF8String]);
}

static const char *type_name(id v)
{
    if ([v isKindOfClass:[NSString class]])
        return "string";
    if (is_bool(v))
        return "boolean";
    if ([v isKindOfClass:[NSNumber class]])
        return strchr("fd", *[v objCType]) ? "float" : "integer";
    if ([v isKindOfClass:[NSDate class]])
        return "date";
    if ([v isKindOfClass:[NSData class]])
        return "data";
    if ([v isKindOfClass:[NSArray class]])
        return "array";
    if ([v isKindOfClass:[NSDictionary class]])
        return "dictionary";
    return "unknown";
}

/* ---- values given on the command line ---- */

static id parse_plist(NSString *text)
{
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    return [NSPropertyListSerialization propertyListWithData:data options:NSPropertyListImmutable format:NULL error:NULL];
}

static id typed_value(NSString *type, NSString *text, BOOL *ok)
{
    *ok = YES;
    if ([type isEqualToString:@"-string"])
        return text;
    if ([type isEqualToString:@"-int"] || [type isEqualToString:@"-integer"]) {
        NSScanner *s = [NSScanner scannerWithString:text];
        long long n;
        if ([s scanLongLong:&n] && [s isAtEnd])
            return [NSNumber numberWithLongLong:n];
    } else if ([type isEqualToString:@"-float"]) {
        NSScanner *s = [NSScanner scannerWithString:text];
        double d;
        if ([s scanDouble:&d] && [s isAtEnd])
            return [NSNumber numberWithDouble:d];
    } else if ([type isEqualToString:@"-bool"] || [type isEqualToString:@"-boolean"]) {
        NSString *t = [text lowercaseString];
        if ([t isEqualToString:@"yes"] || [t isEqualToString:@"true"] || [t isEqualToString:@"1"])
            return [NSNumber numberWithBool:YES];
        if ([t isEqualToString:@"no"] || [t isEqualToString:@"false"] || [t isEqualToString:@"0"])
            return [NSNumber numberWithBool:NO];
    } else if ([type isEqualToString:@"-date"]) {
        NSDateFormatter *f = [[[NSDateFormatter alloc] init] autorelease];
        [f setLocale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
        [f setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
        for (NSString *form in @[ @"yyyy-MM-dd'T'HH:mm:ss'Z'", @"yyyy-MM-dd HH:mm:ss Z", @"yyyy-MM-dd HH:mm:ss", @"yyyy-MM-dd" ]) {
            [f setDateFormat:form];
            NSDate *d = [f dateFromString:text];
            if (d)
                return d;
        }
    } else if ([type isEqualToString:@"-data"]) {
        if ([text length] % 2 == 0) {
            NSMutableData *d = [NSMutableData data];
            const char *hex = [text UTF8String];
            BOOL good = YES;
            for (size_t i = 0; hex[i] && good; i += 2) {
                unsigned b;
                good = sscanf(hex + i, "%2x", &b) == 1;
                unsigned char c = (unsigned char)b;
                [d appendBytes:&c length:1];
            }
            if (good)
                return d;
        }
    }
    *ok = NO;
    return nil;
}

/* a value given with no type: a property list where it reads as an array
 * or a dictionary, a string otherwise, as the Mac's command takes it */
static id untyped_value(NSString *text)
{
    if ([text hasPrefix:@"("] || [text hasPrefix:@"{"] || [text hasPrefix:@"<"]) {
        id v = parse_plist(text);
        if (v)
            return v;
    }
    return text;
}

/* "-array a b", "-dict k v ..." and the rest, from argv[i] on */
static id value_from(int argc, char **argv, int i, BOOL *add)
{
    *add = NO;
    if (i >= argc)
        return nil;
    NSString *first = [NSString stringWithUTF8String:argv[i]];
    if ([first isEqualToString:@"-array"] || [first isEqualToString:@"-array-add"]) {
        *add = [first hasSuffix:@"-add"];
        NSMutableArray *a = [NSMutableArray array];
        for (int k = i + 1; k < argc; k++) {
            NSString *t = [NSString stringWithUTF8String:argv[k]];
            if ([t hasPrefix:@"-"] && k + 1 < argc) {
                BOOL ok;
                id v = typed_value(t, [NSString stringWithUTF8String:argv[k + 1]], &ok);
                if (ok) {
                    [a addObject:v];
                    k++;
                    continue;
                }
            }
            [a addObject:untyped_value(t)];
        }
        return a;
    }
    if ([first isEqualToString:@"-dict"] || [first isEqualToString:@"-dict-add"]) {
        *add = [first hasSuffix:@"-add"];
        NSMutableDictionary *d = [NSMutableDictionary dictionary];
        for (int k = i + 1; k + 1 < argc; k += 2) {
            NSString *key = [NSString stringWithUTF8String:argv[k]];
            NSString *t = [NSString stringWithUTF8String:argv[k + 1]];
            if ([t hasPrefix:@"-"] && k + 2 < argc) {
                BOOL ok;
                id v = typed_value(t, [NSString stringWithUTF8String:argv[k + 2]], &ok);
                if (ok) {
                    [d setObject:v forKey:key];
                    k++;
                    continue;
                }
            }
            [d setObject:untyped_value(t) forKey:key];
        }
        return d;
    }
    if ([first hasPrefix:@"-"] && i + 1 < argc) {
        BOOL ok;
        id v = typed_value(first, [NSString stringWithUTF8String:argv[i + 1]], &ok);
        if (!ok)
            fprintf(stderr, "defaults: %s is not a %s value\n", argv[i + 1], argv[i] + 1);
        return v;
    }
    return untyped_value(first);
}

static void usage(FILE *f)
{
    fputs("defaults: reads and changes the settings Mac programs keep (Ferry's defaults)\n\n"
          "  defaults read [DOMAIN [KEY]]          print a setting, a domain or every domain\n"
          "  defaults read-type DOMAIN KEY         print a setting's type\n"
          "  defaults write DOMAIN KEY VALUE       set a setting\n"
          "  defaults write DOMAIN DICTIONARY      replace a whole domain\n"
          "  defaults rename DOMAIN OLD NEW        give a setting another key\n"
          "  defaults delete DOMAIN [KEY]          remove a setting, or a whole domain\n"
          "  defaults import DOMAIN FILE|-         replace a domain from a property list\n"
          "  defaults export DOMAIN FILE|-         save a domain as a property list\n"
          "  defaults domains                      list the domains\n"
          "  defaults find WORD                    list the settings that mention WORD\n\n"
          "DOMAIN: a program's identifier, -app NAME, -g for every program's, or a plist's path.\n"
          "VALUE: text or a property list, or -string, -int, -float, -bool, -date or -data\n"
          "followed by one value, or -array, -array-add, -dict or -dict-add followed by several.\n",
          f);
}

static NSArray *domain_names(void)
{
    NSMutableArray *names = [NSMutableArray array];
    for (NSString *f in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:preferences_folder() error:NULL])
        if ([[f pathExtension] isEqualToString:@"plist"] && ![f hasPrefix:@"."])
            [names addObject:[f stringByDeletingPathExtension]];
    [names sortUsingSelector:@selector(compare:)];
    return names;
}

static BOOL contains_word(id v, NSString *word)
{
    if ([v isKindOfClass:[NSString class]])
        return [v rangeOfString:word options:NSCaseInsensitiveSearch].location != NSNotFound;
    if ([v isKindOfClass:[NSArray class]]) {
        for (id item in v)
            if (contains_word(item, word))
                return YES;
    } else if ([v isKindOfClass:[NSDictionary class]]) {
        for (id k in v)
            if (contains_word(k, word) || contains_word([v objectForKey:k], word))
                return YES;
    }
    return NO;
}

static int run(int argc, char **argv)
{
    int i = 1;
    while (i < argc && (!strcmp(argv[i], "-currentHost") || !strcmp(argv[i], "-host"))) {
        i += !strcmp(argv[i], "-host") ? 2 : 1;
    }
    if (i >= argc) {
        usage(stderr);
        return 1;
    }
    NSString *cmd = [NSString stringWithUTF8String:argv[i++]];
    NSString *domain = nil;
    if (i < argc) {
        if (!strcmp(argv[i], "-app") && i + 1 < argc) {
            /* an app by its name: its identifier, where its Info.plist says */
            NSString *name = [NSString stringWithUTF8String:argv[i + 1]];
            NSString *path = [name hasPrefix:@"/"] ? name : [@"/Applications" stringByAppendingPathComponent:name];
            if (![[path pathExtension] isEqualToString:@"app"])
                path = [path stringByAppendingPathExtension:@"app"];
            domain = [[NSBundle bundleWithPath:path] bundleIdentifier];
            if (!domain) {
                fprintf(stderr, "Couldn't find an application named \"%s\"; defaults unchanged\n", argv[i + 1]);
                return 1;
            }
            i += 2;
        } else {
            domain = [NSString stringWithUTF8String:argv[i++]];
        }
    }

    if ([cmd isEqualToString:@"help"]) {
        usage(stdout);
        return 0;
    }
    if ([cmd isEqualToString:@"domains"]) {
        printf("%s\n", [[domain_names() componentsJoinedByString:@", "] UTF8String]);
        return 0;
    }
    if ([cmd isEqualToString:@"read"] && !domain) {
        NSMutableDictionary *all = [NSMutableDictionary dictionary];
        [all setObject:read_domain(@"-g") ?: @{} forKey:@"NSGlobalDomain"];
        for (NSString *n in domain_names()) {
            NSDictionary *d = read_domain(n);
            if (d)
                [all setObject:d forKey:n];
        }
        print_value(all);
        return 0;
    }
    if ([cmd isEqualToString:@"find"] && domain) {
        NSString *word = domain;
        NSMutableArray *names = [NSMutableArray arrayWithObject:@"-g"];
        [names addObjectsFromArray:domain_names()];
        for (NSString *n in names) {
            NSDictionary *d = read_domain(n);
            NSMutableDictionary *hits = [NSMutableDictionary dictionary];
            for (NSString *k in d)
                if (contains_word(k, word) || contains_word([d objectForKey:k], word))
                    [hits setObject:[d objectForKey:k] forKey:k];
            if ([hits count]) {
                printf("Found %lu keys in domain '%s': ", (unsigned long)[hits count],
                       [(is_global(n) ? @"Apple Global Domain" : n) UTF8String]);
                print_value(hits);
            }
        }
        return 0;
    }
    if (!domain) {
        usage(stderr);
        return 1;
    }
    const char *dn = [domain_name(domain) UTF8String];

    if ([cmd isEqualToString:@"read"] || [cmd isEqualToString:@"read-type"]) {
        NSDictionary *d = read_domain(domain);
        if (i >= argc) {
            if (!d || [cmd isEqualToString:@"read-type"]) {
                fprintf(stderr, "\nDomain %s does not exist\n", dn);
                return 1;
            }
            print_value(d);
            return 0;
        }
        id v = [d objectForKey:[NSString stringWithUTF8String:argv[i]]];
        if (!v) {
            fprintf(stderr, "\nThe domain/default pair of (%s, %s) does not exist\n", dn, argv[i]);
            return 1;
        }
        if ([cmd isEqualToString:@"read-type"])
            printf("Type is %s\n", type_name(v));
        else
            print_value(v);
        return 0;
    }
    if ([cmd isEqualToString:@"write"]) {
        if (i >= argc) {
            usage(stderr);
            return 1;
        }
        if (i + 1 >= argc) {
            /* a whole domain, as a property list */
            id v = parse_plist([NSString stringWithUTF8String:argv[i]]);
            if (![v isKindOfClass:[NSDictionary class]]) {
                fprintf(stderr, "Rep argument is not a dictionary\nDefaults have not been changed.\n");
                return 1;
            }
            return write_domain(domain, v) ? 0 : 1;
        }
        NSString *key = [NSString stringWithUTF8String:argv[i]];
        BOOL add;
        id v = value_from(argc, argv, i + 1, &add);
        if (!v)
            return 1;
        NSMutableDictionary *values = saved_domain(domain);
        id old = [values objectForKey:key];
        if (add && [v isKindOfClass:[NSArray class]] && [old isKindOfClass:[NSArray class]])
            v = [old arrayByAddingObjectsFromArray:v];
        else if (add && [v isKindOfClass:[NSDictionary class]] && [old isKindOfClass:[NSDictionary class]]) {
            NSMutableDictionary *m = [[old mutableCopy] autorelease];
            [m addEntriesFromDictionary:v];
            v = m;
        }
        [values setObject:v forKey:key];
        return write_domain(domain, values) ? 0 : 1;
    }
    if ([cmd isEqualToString:@"rename"] && i + 1 < argc) {
        NSMutableDictionary *values = saved_domain(domain);
        NSString *from = [NSString stringWithUTF8String:argv[i]], *to = [NSString stringWithUTF8String:argv[i + 1]];
        id v = [values objectForKey:from];
        if (!v) {
            fprintf(stderr, "Key %s does not exist in domain %s; leaving defaults unchanged\n", argv[i], dn);
            return 1;
        }
        [values setObject:v forKey:to];
        [values removeObjectForKey:from];
        return write_domain(domain, values) ? 0 : 1;
    }
    if ([cmd isEqualToString:@"delete"]) {
        NSString *file = domain_file(domain);
        if (![[NSFileManager defaultManager] fileExistsAtPath:file]) {
            fprintf(stderr, "\nDomain (%s) not found.\nDefaults have not been changed.\n", dn);
            return 1;
        }
        if (i >= argc)
            return [[NSFileManager defaultManager] removeItemAtPath:file error:NULL] ? 0 : 1;
        NSMutableDictionary *values = saved_domain(domain);
        NSString *key = [NSString stringWithUTF8String:argv[i]];
        if (![values objectForKey:key]) {
            fprintf(stderr, "\nDomain (%s) not found.\nDefaults have not been changed.\n", dn);
            return 1;
        }
        [values removeObjectForKey:key];
        return write_domain(domain, values) ? 0 : 1;
    }
    if ([cmd isEqualToString:@"export"] && i < argc) {
        NSDictionary *d = read_domain(domain);
        if (!d) {
            fprintf(stderr, "\nDomain %s does not exist\n", dn);
            return 1;
        }
        BOOL out = !strcmp(argv[i], "-");
        NSData *data = [NSPropertyListSerialization dataWithPropertyList:d
                                                                  format:out ? NSPropertyListXMLFormat_v1_0
                                                                             : NSPropertyListBinaryFormat_v1_0
                                                                 options:0 error:NULL];
        if (out) {
            fwrite([data bytes], 1, [data length], stdout);
            return 0;
        }
        return [data writeToFile:[NSString stringWithUTF8String:argv[i]] atomically:YES] ? 0 : 1;
    }
    if ([cmd isEqualToString:@"import"] && i < argc) {
        NSData *data;
        if (!strcmp(argv[i], "-"))
            data = [[NSFileHandle fileHandleWithStandardInput] readDataToEndOfFile];
        else
            data = [NSData dataWithContentsOfFile:[NSString stringWithUTF8String:argv[i]]];
        id v = data ? [NSPropertyListSerialization propertyListWithData:data options:0 format:NULL error:NULL] : nil;
        if (![v isKindOfClass:[NSDictionary class]]) {
            fprintf(stderr, "Could not read a property list from %s\n", argv[i]);
            return 1;
        }
        return write_domain(domain, v) ? 0 : 1;
    }
    usage(stderr);
    return 1;
}

int main(int argc, char **argv)
{
    @autoreleasepool {
        return run(argc, argv);
    }
}
