/* SPDX-License-Identifier: GPL-3.0-or-later
 * What Thunderbird 162 (and Firefox) ask as a password is typed and while
 * something loads (freemac 1.448, Ferry 0.263.0).
 *
 * As a password field takes the keyboard, Mozilla's widget code asks Text
 * Services for the active document and sets a property on it: the
 * keyboard layouts allowed while the password is typed. Ferry had the
 * calls that set and remove a property and not the one that gives the
 * document, and Thunderbird ended at its "Enter your password" prompt.
 *
 * The CSS cursor "progress" is +[NSCursor busyButClickableCursor], a name
 * AppKit doesn't publish. Thunderbird shows it while a calendar loads. */
#import <Cocoa/Cocoa.h>
#import <Carbon/Carbon.h>

int main(void)
{
    @autoreleasepool {
        void *doc = TSMGetActiveDocument();
        printf("an active text document: %d, the same one each time: %d\n", doc != NULL, doc == TSMGetActiveDocument());
        OSType tag = 'tisl';
        UInt32 got = 0, size = 0;
        printf("a property not set is not found: %d\n", TSMGetDocumentProperty(doc, tag, sizeof got, &size, &got) != noErr);
        UInt32 value = 0x46455252;
        printf("set: %d\n", (int)TSMSetDocumentProperty(doc, tag, sizeof value, &value));
        OSStatus r = TSMGetDocumentProperty(doc, tag, sizeof got, &size, &got);
        printf("read back: %d, %u bytes, the value kept: %d\n", (int)r, (unsigned)size, got == value);
        value = 7;
        TSMSetDocumentProperty(doc, tag, sizeof value, &value);
        TSMGetDocumentProperty(doc, tag, sizeof got, &size, &got);
        printf("set again replaces it: %d\n", got == 7);
        unsigned char small = 0;
        printf("too small a buffer is refused: %d\n", TSMGetDocumentProperty(doc, tag, sizeof small, &size, &small) != noErr);
        printf("removed: %d, and then not found: %d, nor removable: %d\n", (int)TSMRemoveDocumentProperty(doc, tag),
               TSMGetDocumentProperty(doc, tag, sizeof got, &size, &got) != noErr,
               TSMRemoveDocumentProperty(doc, tag) != noErr);

        printf("secure input while a password is typed: %d", (int)EnableSecureEventInput());
        printf(" on %d", IsSecureEventInputEnabled());
        DisableSecureEventInput();
        printf(" off %d\n", !IsSecureEventInputEnabled());

        SEL busy = NSSelectorFromString(@"busyButClickableCursor");
        NSCursor *c = [NSCursor respondsToSelector:busy] ? [NSCursor performSelector:busy] : nil;
        printf("the progress cursor: %d\n", [c isKindOfClass:[NSCursor class]]);
    }
    return 0;
}
