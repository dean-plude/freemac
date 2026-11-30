/* SPDX-License-Identifier: GPL-3.0-or-later
 * Making apps faster (freemac 1.293), with no display: a window whose
 * table draws pop-up cells is not marked to draw again by drawing them
 * (Hex Fiend's data inspector drew itself over and over while idle); a
 * pop-up cell chosen again changes nothing; the call stack a program
 * asks NSThread for; and FERRY_PROFILE, which the test is run with,
 * writing where the processor's time went. */
#import <Cocoa/Cocoa.h>
#include <time.h>

static const char *yes(BOOL b) { return b ? "yes" : "no"; }

@interface CountingTable : NSTableView
@property int draws;
@end
@implementation CountingTable
- (void)drawRect:(NSRect)r
{
    self.draws++;
    [super drawRect:r];
}
@end

@interface Source : NSObject <NSTableViewDataSource>
@end
@implementation Source
- (NSInteger)numberOfRowsInTableView:(NSTableView *)t { return 3; }
- (id)tableView:(NSTableView *)t objectValueForTableColumn:(NSTableColumn *)c row:(NSInteger)row
{
    return [[c identifier] isEqual:@"kind"] ? @(row % 2) : [NSString stringWithFormat:@"row %ld", (long)row];
}
@end

static double now(void)
{
    struct timespec ts;
    clock_gettime(CLOCK_MONOTONIC, &ts);
    return ts.tv_sec + ts.tv_nsec / 1e9;
}

static unsigned long busy(double seconds)
{
    unsigned long n = 0;
    for (double end = now() + seconds; now() < end;)
        for (int i = 0; i < 100000; i++)
            n += (unsigned long)i * 2654435761u;
    return n;
}

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];

        /* a pop-up cell chosen again */
        NSPopUpButtonCell *cell = [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO];
        [cell addItemsWithTitles:@[@"Signed", @"Unsigned"]];
        NSView *host = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 30)];
        NSWindow *w0 = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 100, 30) styleMask:NSWindowStyleMaskTitled
                                                     backing:NSBackingStoreBuffered defer:NO];
        [w0 setContentView:host];
        [cell setControlView:host];
        [cell selectItemAtIndex:1];
        [w0 displayIfNeeded];
        [cell selectItemAtIndex:1];
        printf("the same item chosen again marks the view: %s\n", yes([host needsDisplay]));
        [cell setObjectValue:@1];
        printf("the same value set again marks the view: %s\n", yes([host needsDisplay]));
        [cell setObjectValue:@0];
        printf("another value marks the view: %s, chosen %ld, its item on: %s\n", yes([host needsDisplay]),
               (long)[cell indexOfSelectedItem], yes([[cell itemAtIndex:0] state] == NSControlStateValueOn));

        /* a table drawing pop-up cells */
        CountingTable *table = [[CountingTable alloc] initWithFrame:NSMakeRect(0, 0, 200, 80)];
        NSTableColumn *name = [[NSTableColumn alloc] initWithIdentifier:@"name"];
        NSTableColumn *kind = [[NSTableColumn alloc] initWithIdentifier:@"kind"];
        [name setWidth:100];
        [kind setWidth:100];
        NSPopUpButtonCell *kindCell = [[NSPopUpButtonCell alloc] initTextCell:@"" pullsDown:NO];
        [kindCell addItemsWithTitles:@[@"Little", @"Big"]];
        [kind setDataCell:kindCell];
        [table addTableColumn:name];
        [table addTableColumn:kind];
        Source *source = [Source new];
        [table setDataSource:source];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 200, 80) styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered defer:NO];
        [w setContentView:table];
        [table reloadData];
        [w display];
        printf("first drawing: the table drew %d time, needs drawing again: %s\n", table.draws, yes([table needsDisplay]));
        int before = table.draws;
        for (int i = 0; i < 5; i++)
            [w displayIfNeeded];
        printf("five more turns: the table drew %d more times\n", table.draws - before);
        [table setNeedsDisplay:YES];
        before = table.draws;
        [w displayIfNeeded];
        printf("marked by the program: drew %d more time\n", table.draws - before);

        /* the call stack */
        NSArray *symbols = [NSThread callStackSymbols];
        NSArray *addresses = [NSThread callStackReturnAddresses];
        printf("call stack: %s, as many addresses as lines: %s, numbered from 0: %s\n", yes([symbols count] > 0),
               yes([addresses count] == [symbols count]), yes([[symbols firstObject] hasPrefix:@"0 "]));

        /* FERRY_PROFILE=0,0.4,FILE: busy for longer than it samples, then
         * what it wrote */
        const char *profile = getenv("FERRY_PROFILE");
        if (profile && strchr(profile, ',') && strchr(strchr(profile, ',') + 1, ',')) {
            const char *path = strchr(strchr(profile, ',') + 1, ',') + 1;
            volatile unsigned long sink = busy(0.8);
            (void)sink;
            NSString *text = nil;
            for (int i = 0; i < 40 && ![text containsString:@"total:"]; i++) {
                usleep(50000);
                text = [NSString stringWithContentsOfFile:@(path) encoding:NSUTF8StringEncoding error:NULL];
            }
            int samples = 0;
            sscanf([text UTF8String] ?: "", "ferry profile: %d samples", &samples);
            printf("profile written: %s, with samples: %s, where they fell: %s, by function: %s\n", yes(text != nil),
                   yes(samples > 20), yes([text containsString:@"self:"]), yes([text containsString:@"appkit_idle_redraw main"]));
        } else
            printf("profile: not asked for\n");
    }
    return 0;
}
