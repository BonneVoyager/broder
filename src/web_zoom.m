#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#include <math.h>

// NSEvent has no public magnify-event constructor. Keep a real event backing,
// as WebKit's native gesture tests do, and override only the gesture fields.
@interface NSEvent (BroderMagnifyBacking)
- (instancetype)_initWithCGEvent:(CGEventRef)event eventRef:(void *)eventRef;
@end
@interface WKWebView (BroderNativeMagnification)
- (void)_gestureEventWasNotHandledByWebCore:(NSEvent *)event;
- (void)_doAfterNextPresentationUpdate:(void (^)(void))completion;
@end
@interface BroderMagnifyEvent : NSEvent
@property NSPoint zoomLocation;
@property CGFloat zoomAmount;
@property NSEventPhase zoomPhase;
@property(weak) NSWindow *zoomWindow;
@end
@implementation BroderMagnifyEvent
- (NSEventType)type { return NSEventTypeMagnify; }
- (NSPoint)locationInWindow { return self.zoomLocation; }
- (CGFloat)magnification { return self.zoomAmount; }
- (NSEventPhase)phase { return self.zoomPhase; }
- (NSWindow *)window { return self.zoomWindow; }
- (NSInteger)windowNumber { return self.zoomWindow.windowNumber; }
@end

@interface BroderWebZoom : NSObject
@property(weak) WKWebView *web;
@property(strong) NSEvent *source;
@property(strong) NSTimer *timer;
@property CGFloat target;
@property CGFloat committedScale;
@property CFTimeInterval deadline;
@property BOOL started;
@property BOOL committing;
@property BOOL pinching;
@property BOOL resetPending;
@property NSUInteger generation;
- (void)sendPhase:(NSEventPhase)phase amount:(CGFloat)amount source:(NSEvent *)source;
- (void)finish;
- (void)waitForCommit;
- (void)tick;
@end

@implementation BroderWebZoom
- (void)sendPhase:(NSEventPhase)phase amount:(CGFloat)amount source:(NSEvent *)source {
    WKWebView *web = self.web;
    if (!source || !web) return;
    BroderMagnifyEvent *event = [[BroderMagnifyEvent alloc] _initWithCGEvent:source.CGEvent eventRef:NULL];
    event.zoomLocation = source.locationInWindow;
    event.zoomWindow = web.window;
    event.zoomAmount = amount;
    event.zoomPhase = phase;
    // Create WebKit's gesture controller without dispatching a DOM gesture.
    // Its native fallback updates the compositor without a web-process round
    // trip per frame, including on pages that cancel their DOM gesture events.
    if (phase == NSEventPhaseBegan) {
        event.zoomPhase = NSEventPhaseNone;
        [web magnifyWithEvent:event];
        event.zoomPhase = phase;
    }
    [web _gestureEventWasNotHandledByWebCore:event];
}
- (void)waitForCommit {
    __weak BroderWebZoom *weak = self;
    NSUInteger generation = self.generation;
    [self.web _doAfterNextPresentationUpdate:^{
        BroderWebZoom *zoom = weak;
        if (!zoom || !zoom.committing || zoom.generation != generation) return;
        // Older WebKit versions briefly report the pre-gesture scale while
        // committing. Starting another gesture then loses input or snaps back.
        if (fabs(zoom.web.magnification - zoom.committedScale) > 0.000001) {
            [zoom waitForCommit];
            return;
        }
        zoom.committing = NO;
        if (zoom.resetPending) {
            zoom.resetPending = NO;
            zoom.web.magnification = 1;
        }
        if (zoom.source) [zoom tick];
    }];
}
- (void)finish {
    if (self.started) {
        self.committedScale = self.web.magnification;
        self.committing = YES;
        NSUInteger generation = ++self.generation;
        NSEvent *ending = self.source;
        __weak BroderWebZoom *weak = self;
        // Geometry setup may still be in flight when a pinch is cancelled or
        // Actual Size is pressed. End after that reply so WebKit cannot lose
        // the end event and leave its native gesture active indefinitely.
        [self.web _doAfterNextPresentationUpdate:^{
            BroderWebZoom *zoom = weak;
            if (!zoom || zoom.generation != generation) return;
            [zoom sendPhase:NSEventPhaseEnded amount:0 source:ending];
            [zoom waitForCommit];
        }];
    }
    self.started = NO;
    self.pinching = NO;
    [self.timer invalidate];
    self.timer = nil;
    self.source = nil;
}
- (void)tick {
    WKWebView *web = self.web;
    if (!web || !web.window || web.hidden) { [self finish]; return; }
    if (self.committing) return;
    if (!self.started) {
        [self sendPhase:NSEventPhaseBegan amount:0 source:self.source];
        self.started = YES;
    }
    // Retry the accumulated target while initial geometry is pending. Input
    // arriving during that one asynchronous setup must never be discarded.
    CGFloat current = web.magnification;
    if (fabs(current - self.target) > 0.0000001)
        [self sendPhase:NSEventPhaseChanged amount:self.target / current - 1 source:self.source];
    if (!self.pinching && CACurrentMediaTime() >= self.deadline && fabs(web.magnification - self.target) < 0.000001)
        [self finish];
}
@end

static char zoomKey;
static BroderWebZoom *controller(WKWebView *web) {
    BroderWebZoom *zoom = objc_getAssociatedObject(web, &zoomKey);
    if (!zoom) {
        zoom = [BroderWebZoom new];
        zoom.web = web;
        objc_setAssociatedObject(web, &zoomKey, zoom, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return zoom;
}

void broder_web_zoom_cancel(void *value) {
    [objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey) finish];
}
void broder_web_zoom_discard(void *value) {
    BroderWebZoom *zoom = objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey);
    [zoom finish];
    zoom.generation += 1;
    zoom.committing = NO;
    zoom.resetPending = NO;
}
void broder_web_zoom_reset(void *value) {
    WKWebView *web = (__bridge WKWebView *)value;
    if (!web) return;
    BroderWebZoom *zoom = controller(web);
    [zoom finish];
    // Reset after the native commit so its completion cannot undo Actual Size.
    if (zoom.committing) zoom.resetPending = YES;
    else web.magnification = 1;
}
bool broder_web_zoom_is_pinching(void *value) {
    BroderWebZoom *zoom = objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey);
    return zoom.pinching;
}

void broder_web_zoom_event(void *value, void *eventValue) {
    WKWebView *web = (__bridge WKWebView *)value;
    NSEvent *event = (__bridge NSEvent *)eventValue;
    BroderWebZoom *zoom = controller(web);
    BOOL pinch = event.type == NSEventTypeMagnify;
    BOOL ended = pinch && (event.phase & (NSEventPhaseEnded | NSEventPhaseCancelled));
    CGFloat delta = pinch ? event.magnification : event.scrollingDeltaY;
    if (!isfinite(delta)) return;
    if (ended) {
        zoom.pinching = NO;
        zoom.deadline = CACurrentMediaTime();
        return; // Preserve the last anchor if the cursor left the page.
    }
    if (!pinch && !delta) return;
    BOOL beginning = !zoom.source;
    if (beginning) {
        zoom.target = zoom.resetPending ? 1 : zoom.committing ? zoom.committedScale : web.magnification;
        zoom.timer = [NSTimer timerWithTimeInterval:1.0 / 120 target:zoom selector:@selector(tick) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:zoom.timer forMode:NSRunLoopCommonModes];
    }
    zoom.source = event;
    zoom.pinching = pinch;
    CGFloat factor = pinch ? fmax(0.01, 1 + delta) : exp(delta * (event.hasPreciseScrollingDeltas ? 0.005 : 0.1));
    zoom.target = fmax(1, fmin(3, zoom.target * factor));
    zoom.deadline = CACurrentMediaTime() + 0.15;
    // The first tick is immediate; later events coalesce to at most 120 Hz.
    if (beginning) [zoom tick];
}
