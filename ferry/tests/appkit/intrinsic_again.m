/* A view whose natural size follows another view's height, which the
 * constraint solve itself sets, takes that height in the same pass: the
 * constraints are solved again when a view's intrinsic size changes during
 * a solve (freemac 1.403; TextMate's line numbers stopped after the first
 * line until a click). */
#import <Cocoa/Cocoa.h>

@interface Follower : NSView
@property (assign) NSView *leader;
@property int asked;
@end
@implementation Follower
- (NSSize)intrinsicContentSize
{
    self.asked++;
    return NSMakeSize(20, self.leader ? NSHeight([self.leader frame]) : 10);
}
- (void)leaderMoved:(NSNotification *)n { [self invalidateIntrinsicContentSize]; }
@end

/* asks for a new size on every frame change, so solving again never settles */
@interface Restless : NSView
@property CGFloat h;
@end
@implementation Restless
- (NSSize)intrinsicContentSize { return NSMakeSize(10, self.h); }
- (void)setFrameSize:(NSSize)s
{
    [super setFrameSize:s];
    self.h += 1;
    [self invalidateIntrinsicContentSize];
}
@end

int main(void)
{
    @autoreleasepool {
        [NSApplication sharedApplication];
        NSWindow *w = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 300, 200)
                                                  styleMask:NSWindowStyleMaskTitled
                                                    backing:NSBackingStoreBuffered
                                                      defer:NO];
        NSView *content = [w contentView];

        /* a box placed by constraints, and inside it, by its autoresizing
         * mask, the view the follower measures */
        NSView *box = [[NSView alloc] initWithFrame:NSZeroRect];
        [box setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:box];
        NSView *inner = [[NSView alloc] initWithFrame:NSZeroRect];
        [inner setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
        [inner setPostsFrameChangedNotifications:YES];
        [box addSubview:inner];

        Follower *f = [[Follower alloc] initWithFrame:NSZeroRect];
        [f setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:f];
        f.leader = inner;
        [[NSNotificationCenter defaultCenter] addObserver:f
                                                 selector:@selector(leaderMoved:)
                                                     name:NSViewFrameDidChangeNotification
                                                   object:inner];

        Restless *r = [[Restless alloc] initWithFrame:NSZeroRect];
        [r setTranslatesAutoresizingMaskIntoConstraints:NO];
        [content addSubview:r];

        [NSLayoutConstraint activateConstraints:@[
            [[box leadingAnchor] constraintEqualToAnchor:[f trailingAnchor]],
            [[box trailingAnchor] constraintEqualToAnchor:[content trailingAnchor] constant:-20],
            [[box topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10],
            [[box bottomAnchor] constraintEqualToAnchor:[content bottomAnchor] constant:-10],
            [[f leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
            [[f topAnchor] constraintEqualToAnchor:[content topAnchor] constant:10],
            [[r leadingAnchor] constraintEqualToAnchor:[content leadingAnchor]],
            [[r bottomAnchor] constraintEqualToAnchor:[content bottomAnchor]],
        ]];

        [w makeKeyAndOrderFront:nil];
        [w displayIfNeeded];
        printf("inner view after the solve: %gx%g\n", NSWidth([inner frame]), NSHeight([inner frame]));
        printf("follower took its height in the same pass: %d\n", NSHeight([f frame]) == NSHeight([inner frame]));
        printf("the restless view stopped being solved again: %d\n", NSHeight([r frame]) < 10);

        /* a later resize of the window: the follower follows again */
        [w setContentSize:NSMakeSize(300, 260)];
        [w displayIfNeeded];
        printf("after the window grew: inner %g, follower %g\n", NSHeight([inner frame]), NSHeight([f frame]));
    }
    return 0;
}
