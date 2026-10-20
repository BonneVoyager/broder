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
@property(strong) NSEvent *pinchSource;
@property(strong) NSMutableArray<NSEvent *> *pendingPinch;
@property(strong) NSTimer *timer;
@property CGFloat target;
@property CGFloat committedScale;
@property CFTimeInterval deadline;
@property BOOL started;
@property BOOL committing;
@property BOOL resetPending;
@property NSUInteger generation;
- (void)sendPhase:(NSEventPhase)phase amount:(CGFloat)amount source:(NSEvent *)source;
- (void)forwardPinch:(NSEvent *)event;
- (void)finish;
- (void)waitForCommit;
- (void)tick;
@end

@implementation BroderWebZoom
- (void)forwardPinch:(NSEvent *)event {
    // An active native wheel gesture would consume a pinch before WebCore sees
    // it. Preserve the entire sequence until that gesture has committed.
    if (self.committing) {
        if (!self.pendingPinch) self.pendingPinch = [NSMutableArray new];
        [self.pendingPinch addObject:event];
    } else [self.web magnifyWithEvent:event];
}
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
        NSArray<NSEvent *> *pendingPinch = zoom.pendingPinch;
        zoom.pendingPinch = nil;
        for (NSEvent *event in pendingPinch) [zoom forwardPinch:event];
        if (zoom.source) [zoom tick];
    }];
}
- (void)finish {
    if (self.pinchSource) {
        BroderMagnifyEvent *event = [[BroderMagnifyEvent alloc] _initWithCGEvent:self.pinchSource.CGEvent eventRef:NULL];
        event.zoomLocation = self.pinchSource.locationInWindow;
        event.zoomWindow = self.web.window;
        event.zoomPhase = NSEventPhaseCancelled;
        [self forwardPinch:event];
        self.pinchSource = nil;
    }
    if (self.started) {
        self.committedScale = self.web.magnification;
        self.committing = YES;
        NSUInteger generation = ++self.generation;
        NSEvent *ending = self.source;
        __weak BroderWebZoom *weak = self;
        // Wheel-zoom geometry may still be in flight when the burst is cancelled
        // or Actual Size is pressed. End after that reply so WebKit cannot lose
        // the end event and leave its native gesture active indefinitely.
        [self.web _doAfterNextPresentationUpdate:^{
            BroderWebZoom *zoom = weak;
            if (!zoom || zoom.generation != generation) return;
            [zoom sendPhase:NSEventPhaseEnded amount:0 source:ending];
            [zoom waitForCommit];
        }];
    }
    self.started = NO;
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
    if (CACurrentMediaTime() >= self.deadline && fabs(web.magnification - self.target) < 0.000001)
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

static char forwardedZoomKey;
bool broder_web_zoom_key_forwarded(void *eventValue) {
    NSEvent *event = (__bridge NSEvent *)eventValue;
    if (objc_getAssociatedObject(event, &forwardedZoomKey)) return true;
    objc_setAssociatedObject(event, &forwardedZoomKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return false;
}

void broder_web_zoom_send_wheel(void *value, void *eventValue) {
    [(__bridge WKWebView *)value scrollWheel:(__bridge NSEvent *)eventValue];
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
    zoom.pendingPinch = nil;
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
    return zoom.pinchSource != nil;
}

void broder_web_zoom_event(void *value, void *eventValue) {
    WKWebView *web = (__bridge WKWebView *)value;
    NSEvent *event = (__bridge NSEvent *)eventValue;
    BroderWebZoom *zoom = controller(web);
    if (event.type == NSEventTypeMagnify) {
        if (!isfinite(event.magnification)) return;
        if (event.phase & NSEventPhaseBegan) [zoom finish];
        BOOL ended = event.phase & (NSEventPhaseEnded | NSEventPhaseCancelled);
        if (ended && zoom.pinchSource) {
            // Keep the last gesture anchor when the pointer leaves the view.
            BroderMagnifyEvent *ending = [[BroderMagnifyEvent alloc] _initWithCGEvent:event.CGEvent eventRef:NULL];
            ending.zoomLocation = zoom.pinchSource.locationInWindow;
            ending.zoomWindow = web.window;
            ending.zoomAmount = event.magnification;
            ending.zoomPhase = event.phase;
            event = ending;
        }
        zoom.pinchSource = ended ? nil : event;
        // This includes Command-wheel remapped to a pinch by mouse utilities.
        // WebKit must dispatch DOM gesture events before choosing native zoom.
        [zoom forwardPinch:event];
        return;
    }
    CGFloat delta = event.scrollingDeltaY;
    if (!isfinite(delta)) return;
    if (!delta) return;
    BOOL beginning = !zoom.source;
    if (beginning) {
        zoom.target = zoom.resetPending ? 1 : zoom.committing ? zoom.committedScale : web.magnification;
        zoom.timer = [NSTimer timerWithTimeInterval:1.0 / 120 target:zoom selector:@selector(tick) userInfo:nil repeats:YES];
        [NSRunLoop.mainRunLoop addTimer:zoom.timer forMode:NSRunLoopCommonModes];
    }
    zoom.source = event;
    CGFloat factor = exp(delta * (event.hasPreciseScrollingDeltas ? 0.005 : 0.1));
    zoom.target = fmax(1, fmin(3, zoom.target * factor));
    zoom.deadline = CACurrentMediaTime() + 0.15;
    // The first tick is immediate; later events coalesce to at most 120 Hz.
    if (beginning) [zoom tick];
}
