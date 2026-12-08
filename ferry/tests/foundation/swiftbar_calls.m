/* SPDX-License-Identifier: GPL-3.0-or-later
 * What SwiftBar 2.1.1 asks of Foundation (freemac 1.398): +[NSDate now],
 * and NSRelativeDateTimeFormatter, which writes "Updated 5 seconds ago"
 * under each plugin's menu. */
#import <Foundation/Foundation.h>
#include <stdio.h>

static void show(const char *what, NSString *s) { printf("%s=%s\n", what, s ? [s UTF8String] : "(nil)"); }

int main(void)
{
    @autoreleasepool {
        NSDate *a = [NSDate now], *b = [NSDate date];
        printf("now is a date close to date=%d\n", [a isKindOfClass:[NSDate class]] && fabs([a timeIntervalSinceDate:b]) < 5);

        NSCalendar *cal = [[NSCalendar alloc] initWithCalendarIdentifier:NSCalendarIdentifierGregorian];
        [cal setTimeZone:[NSTimeZone timeZoneForSecondsFromGMT:0]];
        NSDate *ref = [NSDate dateWithTimeIntervalSince1970:1765000000];   /* a Saturday, Dec 6 2025 */
        NSRelativeDateTimeFormatter *f = [[NSRelativeDateTimeFormatter alloc] init];
        [f setCalendar:cal];
        printf("default styles=%ld %ld\n", (long)[f dateTimeStyle], (long)[f unitsStyle]);
        double gaps[] = {-5, -1, 0, 30, -90, -3600 * 3, 3600 * 26, -86400 * 1, -86400 * 9, 86400 * 40, -86400 * 800};
        const char *names[] = {"full", "spell out", "short", "abbreviated"};
        for (int style = 0; style < 4; style++) {
            [f setUnitsStyle:style];
            for (int named = 0; named < 2; named++) {
                [f setDateTimeStyle:named];
                NSMutableArray *out = [NSMutableArray array];
                for (size_t i = 0; i < sizeof gaps / sizeof gaps[0]; i++)
                    [out addObject:[f localizedStringForDate:[ref dateByAddingTimeInterval:gaps[i]] relativeToDate:ref]];
                printf("%s%s: %s\n", names[style], named ? " named" : "", [[out componentsJoinedByString:@" | "] UTF8String]);
            }
        }
        [f setUnitsStyle:NSRelativeDateTimeFormatterUnitsStyleFull];
        [f setDateTimeStyle:NSRelativeDateTimeFormatterStyleNumeric];
        [f setFormattingContext:NSFormattingContextBeginningOfSentence];
        show("beginning of a sentence", [f localizedStringForDate:[ref dateByAddingTimeInterval:-120] relativeToDate:ref]);
        [f setFormattingContext:NSFormattingContextUnknown];
        NSDateComponents *c = [[NSDateComponents alloc] init];
        [c setHour:-2];
        [c setMinute:-30];
        show("from components", [f localizedStringFromDateComponents:c]);
        show("from an interval", [f localizedStringFromTimeInterval:-10]);
        NSRelativeDateTimeFormatter *g = [f copy];
        printf("a copy keeps the calendar=%d\n", [[g calendar] isEqual:cal]);
        show("not a date", [f stringForObjectValue:@"x"]);
        /* SwiftBar: "Updated " + the formatter's words, capitalized */
        show("swiftbar", [@"Updated " stringByAppendingString:[[f localizedStringForDate:[NSDate dateWithTimeIntervalSinceNow:-3]
                                                                         relativeToDate:[NSDate date]] capitalizedString]]);
    }
    return 0;
}
