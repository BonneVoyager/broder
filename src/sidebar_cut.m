// With "Cut unused sidebar space" on, a window with vertical tabs leaves out
// the part of the sidebar below its last row, so whatever is behind the window
// shows there.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

static NSString *const BRCutMove = @"origami.cut";

// Holds the window's background layers (desktop blur, glass, tint, grain) so
// one mask shapes them all without touching the page above them. A window
// with a cut is clear, so this view paints the window color instead.
@interface OrigamiWindowBackground : NSView
@property(strong, nonatomic) NSColor *fill;
@end

@implementation OrigamiWindowBackground
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }
- (BOOL)wantsUpdateLayer { return YES; }
// AppKit calls this again when the appearance changes, which a color set on
// the layer once would miss.
- (void)updateLayer { self.layer.backgroundColor = self.fill.CGColor; }
- (void)setFill:(NSColor *)fill {
    _fill = fill;
    self.needsDisplay = YES;
}
@end

NSView *origami_window_background(NSView *root) {
    OrigamiWindowBackground *view = [[OrigamiWindowBackground alloc] initWithFrame:root.bounds];
    view.wantsLayer = YES;
    [root addSubview:view positioned:NSWindowBelow relativeTo:nil];
    return view;
}

void origami_window_background_fill(NSView *view, NSColor *color) {
    OrigamiWindowBackground *background = (OrigamiWindowBackground *)view;
    if (background.fill != color && ![background.fill isEqual:color]) background.fill = color;
}

// The view without `cut`, which reaches its left and bottom edges. `outer`
// rounds the two corners the cut leaves on the window's outline, `inner` the
// corner between them. Coordinates are y-down, as in the flipped views.
static CGPathRef cutOutline(CGSize size, CGRect cut, CGFloat outer, CGFloat inner) CF_RETURNS_RETAINED {
    const CGFloat right = CGRectGetMaxX(cut), top = CGRectGetMinY(cut);
    CGMutablePathRef path = CGPathCreateMutable();
    CGPathMoveToPoint(path, NULL, 0, 0);
    CGPathAddLineToPoint(path, NULL, size.width, 0);
    CGPathAddLineToPoint(path, NULL, size.width, size.height);
    CGPathAddArcToPoint(path, NULL, right, size.height, right, top, outer);
    CGPathAddArcToPoint(path, NULL, right, top, 0, top, inner);
    CGPathAddArcToPoint(path, NULL, 0, top, 0, 0, outer);
    CGPathCloseSubpath(path);
    return path;
}

/// Masks a flipped view to its bounds without `cut`; an empty cut shows all
/// of it again. The window server follows the new shape with the shadow.
void origami_sidebar_cut_shape(NSView *view, CGRect cut, double outer, double inner, bool animate) {
    if (!view) return;
    view.wantsLayer = YES;
    CAShapeLayer *mask = [view.layer.mask isKindOfClass:CAShapeLayer.class] ? (CAShapeLayer *)view.layer.mask : nil;
    if (CGRectIsEmpty(cut)) {
        view.layer.mask = nil;
        return;
    }
    CGPathRef path = cutOutline(view.bounds.size, cut, outer, inner);
    if (mask && CGPathEqualToPath(mask.path, path)) {
        CGPathRelease(path);
        return;
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (!mask) {
        mask = [CAShapeLayer layer];
        view.layer.mask = mask;
        animate = false;
    }
    if (animate) {
        // Matches the tab rows, which move with the same curve and duration.
        CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"path"];
        CAShapeLayer *shown = mask.presentationLayer ?: mask;
        move.fromValue = (__bridge id)shown.path;
        move.toValue = (__bridge id)path;
        move.duration = 0.28;
        move.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1];
        [mask addAnimation:move forKey:BRCutMove];
    } else [mask removeAnimationForKey:BRCutMove];
    mask.frame = view.layer.bounds;
    mask.path = path;
    [CATransaction commit];
    CGPathRelease(path);
}

// macOS still delivers clicks in the see-through part to this window. While
// the pointer is over it, the window ignores the mouse so clicks reach
// whatever shows there. An ignoring window hears nothing about the pointer,
// so a timer watches for it leaving.
@interface OrigamiSidebarCut : NSView
@end

@implementation OrigamiSidebarCut {
    NSTrackingArea *_area;
    NSTimer *_timer;
    __weak NSWindow *_passing;
}

- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)point { return nil; }

- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (_area) [self removeTrackingArea:_area];
    _area = [[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:_area];
}

- (BOOL)pointerInside {
    if (self.hidden || !self.window) return NO;
    NSPoint point = [self convertPoint:[self.window convertPointFromScreen:NSEvent.mouseLocation] fromView:nil];
    return NSPointInRect(point, self.bounds);
}

- (void)stop {
    [_timer invalidate];
    _timer = nil;
    _passing.ignoresMouseEvents = NO;
    _passing = nil;
}

- (void)watch {
    if (![self pointerInside]) return [self stop];
    // A drag that crosses the cut, such as a tab being reordered, keeps the mouse.
    if (!_passing && NSEvent.pressedMouseButtons == 0) {
        _passing = self.window;
        _passing.ignoresMouseEvents = YES;
    }
}

- (void)mouseEntered:(NSEvent *)event {
    if (_timer) return;
    __weak OrigamiSidebarCut *weak = self;
    _timer = [NSTimer timerWithTimeInterval:1.0 / 30 repeats:YES block:^(NSTimer *timer) {
        OrigamiSidebarCut *view = weak;
        if (view) [view watch]; else [timer invalidate];
    }];
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self watch];
}

- (void)viewDidHide {
    [super viewDidHide];
    [self stop];
}

- (void)viewWillMoveToWindow:(NSWindow *)window {
    [super viewWillMoveToWindow:window];
    [self stop];
}

- (void)dealloc {
    [_timer invalidate];
    _passing.ignoresMouseEvents = NO;
}
@end

NSView *origami_sidebar_cut(NSView *root) {
    OrigamiSidebarCut *view = [[OrigamiSidebarCut alloc] initWithFrame:NSZeroRect];
    view.hidden = YES;
    [root addSubview:view];
    return view;
}
