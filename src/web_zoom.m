#import <WebKit/WebKit.h>
#import <objc/runtime.h>
#include <math.h>

// NSEvent has no public magnify-event constructor. Keep a real event backing,
// as WebKit's native gesture tests do, and override only the gesture fields.
@interface NSEvent (OrigamiMagnifyBacking)
- (instancetype)_initWithCGEvent:(CGEventRef)event eventRef:(void *)eventRef;
@end
@interface WKWebView (OrigamiNativeMagnification)
- (void)_doAfterNextPresentationUpdate:(void (^)(void))completion;
@end
@interface OrigamiMagnifyEvent : NSEvent
@property NSPoint zoomLocation;
@property CGFloat zoomAmount;
@property NSEventPhase zoomPhase;
@property(weak) NSWindow *zoomWindow;
@end
@implementation OrigamiMagnifyEvent
- (NSEventType)type { return NSEventTypeMagnify; }
- (NSPoint)locationInWindow { return self.zoomLocation; }
- (CGFloat)magnification { return self.zoomAmount; }
- (NSEventPhase)phase { return self.zoomPhase; }
- (NSWindow *)window { return self.zoomWindow; }
- (NSInteger)windowNumber { return self.zoomWindow.windowNumber; }
@end

// Normalize Command-wheel into the same gesture stream as a physical pinch.
// WebKit owns DOM cancellation, native magnification, limits and anchoring.
@interface OrigamiWebZoom : NSObject
@property(weak) WKWebView *web;
@property(strong) NSMutableArray *events;
@property(strong) NSEvent *wheel;
@property(strong) NSEvent *pinch;
@property(strong) NSTimer *timer;
@property BOOL waiting;
@property NSUInteger generation;
- (void)enqueue:(id)event;
- (void)drain;
- (void)finish;
@end

static NSEvent *magnify(NSEvent *source, WKWebView *web, NSEventPhase phase, CGFloat amount) {
    OrigamiMagnifyEvent *event = [[OrigamiMagnifyEvent alloc] _initWithCGEvent:source.CGEvent eventRef:NULL];
    event.zoomLocation = source.locationInWindow;
    event.zoomWindow = web.window;
    event.zoomAmount = amount;
    event.zoomPhase = phase;
    return event;
}

@implementation OrigamiWebZoom
- (void)enqueue:(id)event {
    if (!self.events) self.events = [NSMutableArray new];
    NSEvent *previous = self.events.lastObject;
    if ([event isKindOfClass:NSEvent.class] && [previous isKindOfClass:NSEvent.class]
        && [(NSEvent *)event phase] == NSEventPhaseChanged && previous.phase == NSEventPhaseChanged) {
        // WebKit drops redundant pending gesturechange events. Combine their
        // incremental scales before delivery, rather than losing wheel ticks.
        event = magnify(event, self.web, NSEventPhaseChanged,
            (1 + previous.magnification) * (1 + [(NSEvent *)event magnification]) - 1);
        [self.events removeLastObject];
    }
    [self.events addObject:event];
    [self drain];
}
- (void)afterPresentation:(NSUInteger)count generation:(NSUInteger)generation {
    __weak OrigamiWebZoom *weak = self;
    [self.web _doAfterNextPresentationUpdate:^{
        OrigamiWebZoom *zoom = weak;
        if (!zoom || zoom.generation != generation) return;
        if (count > 1) {
            [zoom afterPresentation:count - 1 generation:generation];
            return;
        }
        zoom.waiting = NO;
        [zoom drain];
    }];
}
- (void)drain {
    while (!self.waiting && self.events.count) {
        id item = self.events.firstObject;
        [self.events removeObjectAtIndex:0];
        if (item == NSNull.null) {
            self.web.magnification = 1;
            continue;
        }
        NSEvent *event = item;
        [self.web magnifyWithEvent:event];
        self.waiting = YES;
        // Begin crosses WebCore for cancellation, then gathers native zoom
        // geometry. End commits compositor zoom before another gesture or
        // Actual Size can start. Changes are coalesced at presentation cadence.
        BOOL boundary = event.phase & (NSEventPhaseBegan | NSEventPhaseEnded | NSEventPhaseCancelled);
        [self afterPresentation:boundary ? 2 : 1 generation:self.generation];
    }
}
- (void)endWheel {
    [self.timer invalidate];
    self.timer = nil;
    if (!self.wheel) return;
    [self enqueue:magnify(self.wheel, self.web, NSEventPhaseEnded, 0)];
    self.wheel = nil;
}
- (void)finish {
    [self endWheel];
    if (!self.pinch) return;
    [self enqueue:magnify(self.pinch, self.web, NSEventPhaseCancelled, 0)];
    self.pinch = nil;
}
@end

static char zoomKey;
static OrigamiWebZoom *controller(WKWebView *web) {
    OrigamiWebZoom *zoom = objc_getAssociatedObject(web, &zoomKey);
    if (!zoom) {
        zoom = [OrigamiWebZoom new];
        zoom.web = web;
        objc_setAssociatedObject(web, &zoomKey, zoom, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return zoom;
}

void origami_web_zoom_cancel(void *value) {
    [objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey) finish];
}
void origami_web_zoom_discard(void *value) {
    OrigamiWebZoom *zoom = objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey);
    [zoom finish];
    zoom.generation += 1;
    zoom.waiting = NO;
    [zoom.events removeAllObjects];
}
void origami_web_zoom_reset(void *value) {
    WKWebView *web = (__bridge WKWebView *)value;
    if (!web) return;
    OrigamiWebZoom *zoom = controller(web);
    [zoom finish];
    [zoom enqueue:NSNull.null];
}
bool origami_web_zoom_is_pinching(void *value) {
    OrigamiWebZoom *zoom = objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey);
    return zoom.pinch != nil;
}
bool origami_web_zoom_is_idle(void *value) {
    OrigamiWebZoom *zoom = objc_getAssociatedObject((__bridge WKWebView *)value, &zoomKey);
    return !zoom || (!zoom.wheel && !zoom.pinch && !zoom.waiting && !zoom.events.count);
}

void origami_web_zoom_event(void *value, void *eventValue) {
    WKWebView *web = (__bridge WKWebView *)value;
    NSEvent *event = (__bridge NSEvent *)eventValue;
    OrigamiWebZoom *zoom = controller(web);
    if (event.type == NSEventTypeMagnify) {
        if (!isfinite(event.magnification)) return;
        if (event.phase & NSEventPhaseBegan) [zoom finish];
        BOOL ended = event.phase & (NSEventPhaseEnded | NSEventPhaseCancelled);
        if (ended && zoom.pinch)
            event = magnify(zoom.pinch, web, event.phase, event.magnification);
        zoom.pinch = ended ? nil : event;
        [zoom enqueue:event];
        return;
    }
    CGFloat delta = event.scrollingDeltaY;
    if (!isfinite(delta) || !delta) return;
    if (!zoom.wheel) {
        [zoom finish];
        [zoom enqueue:magnify(event, web, NSEventPhaseBegan, 0)];
    }
    zoom.wheel = event;
    CGFloat exponent = delta * (event.hasPreciseScrollingDeltas ? 0.005 : 0.1);
    [zoom enqueue:magnify(event, web, NSEventPhaseChanged, exp(fmax(-20, fmin(20, exponent))) - 1)];
    [zoom.timer invalidate];
    zoom.timer = [NSTimer timerWithTimeInterval:0.15 target:zoom selector:@selector(endWheel) userInfo:nil repeats:NO];
    [NSRunLoop.mainRunLoop addTimer:zoom.timer forMode:NSRunLoopCommonModes];
}
