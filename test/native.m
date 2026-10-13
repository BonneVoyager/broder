#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static BOOL hiddenTests;
static BOOL presentationGuardInstalled;
static NSUInteger unexpectedWindowOrders;
static void (*originalOrderWindow)(id, SEL, NSWindowOrderingMode, NSInteger);
static void hiddenOrderWindow(id window, SEL command, NSWindowOrderingMode order, NSInteger relativeTo) {
    if (order != NSWindowOut) {
        // Fail verification without ever exposing a stray test window to the user.
        unexpectedWindowOrders += 1;
        return;
    }
    originalOrderWindow(window, command, order, relativeTo);
}
void broder_test_prepare(void *windowClass, bool hidden) {
    hiddenTests = hidden;
    if (!hidden) return;
    [NSApp setActivationPolicy:NSApplicationActivationPolicyProhibited];
    Class cls = (__bridge Class)windowClass;
    SEL selector = @selector(orderWindow:relativeTo:);
    Method method = class_getInstanceMethod(cls, selector);
    originalOrderWindow = (void *)method_getImplementation(method);
    presentationGuardInstalled = class_addMethod(cls, selector, (IMP)hiddenOrderWindow, method_getTypeEncoding(method));
}

bool broder_test_desktop_isolated(void) {
    if (!hiddenTests) return true;
    if (!presentationGuardInstalled || unexpectedWindowOrders || NSApp.active || NSApp.activationPolicy != NSApplicationActivationPolicyProhibited) return false;
    for (NSWindow *window in NSApp.windows) {
        if (window.visible || window.keyWindow || window.mainWindow) return false;
    }
    return true;
}

// Coordinates are local to reference, never screen coordinates. Verify the real
// hit-test target before delivering a down/up pair to the native responder.
// Queue mouse-up first because NSButton's mouseDown runs a nested tracking loop.
bool broder_test_click(void *referenceValue, double x, double y, void *expectedValue, NSUInteger modifiers) {
    NSView *reference = (__bridge NSView *)referenceValue;
    __attribute__((objc_precise_lifetime)) NSView *expected = (__bridge NSView *)expectedValue;
    NSWindow *window = reference.window;
    if (!window || expected.window != window) return false;
    [window.contentView layoutSubtreeIfNeeded];
    NSPoint point = [reference convertPoint:NSMakePoint(x, y) toView:nil];
    NSPoint rootPoint = [window.contentView.superview convertPoint:point fromView:nil];
    __attribute__((objc_precise_lifetime)) NSView *hit = [window.contentView hitTest:rootPoint];
    // A control can contain labels/images that forward mouseDown to it. Keep
    // that real responder path; an unrelated overlapping view is a failure.
    if (!hit || (hit != expected && ![hit isDescendantOf:expected])) return false;
    NSTimeInterval timestamp = NSProcessInfo.processInfo.systemUptime;
    NSEvent *down = [NSEvent mouseEventWithType:NSEventTypeLeftMouseDown location:point
        modifierFlags:modifiers timestamp:timestamp windowNumber:window.windowNumber context:nil
        eventNumber:1 clickCount:1 pressure:1];
    NSEvent *up = [NSEvent mouseEventWithType:NSEventTypeLeftMouseUp location:point
        modifierFlags:modifiers timestamp:timestamp + 0.001 windowNumber:window.windowNumber context:nil
        eventNumber:2 clickCount:1 pressure:0];
    [NSApp postEvent:up atStart:YES];
    // NSWindow drops clicks for unordered windows. Start at its actual hit-test
    // responder instead; this still executes NSButton/NSCell mouse tracking.
    [hit mouseDown:down];
    // Controls normally consume this while tracking. Views without a tracking
    // loop receive the queued release here instead; no event leaks into a test.
    NSEvent *remaining = [NSApp nextEventMatchingMask:NSEventMaskLeftMouseUp untilDate:NSDate.distantPast
        inMode:NSEventTrackingRunLoopMode dequeue:YES];
    if (remaining && remaining != up) {
        [NSApp postEvent:remaining atStart:YES];
        return false;
    }
    if (remaining) [hit mouseUp:remaining];
    return broder_test_desktop_isolated();
}

// Native test events stay inside the test process; no system input is posted.
void *broder_test_key_event(void *window, const char *characters, NSUInteger modifiers, unsigned short code) {
    NSString *text = [NSString stringWithUTF8String:characters];
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:modifiers timestamp:0 windowNumber:((__bridge NSWindow *)window).windowNumber
        context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
    return (__bridge_retained void *)event;
}

bool broder_test_key(void *windowValue, const char *characters, NSUInteger modifiers, unsigned short code) {
    NSWindow *window = (__bridge NSWindow *)windowValue;
    NSEvent *event = (__bridge_transfer NSEvent *)broder_test_key_event(windowValue, characters, modifiers, code);
    // Dequeuing establishes NSApp.currentEvent, just as the normal event loop
    // does. Native text delegates must see this event's modifiers, not an old click.
    [NSApp postEvent:event atStart:YES];
    event = [NSApp nextEventMatchingMask:NSEventMaskKeyDown untilDate:NSDate.distantPast
        inMode:NSDefaultRunLoopMode dequeue:YES];
    if (!event) return false;
    if (![window performKeyEquivalent:event]) {
        if (!window.firstResponder) return false;
        [window.firstResponder keyDown:event];
    }
    return broder_test_desktop_isolated();
}

#include <time.h>
double broder_test_clock(void) {
    struct timespec time;
    clock_gettime(CLOCK_MONOTONIC_RAW, &time);
    return time.tv_sec + time.tv_nsec / 1e9;
}

// Exercise the production ephemeral session without network/DNS dependencies.
#import <stdatomic.h>
static NSData *iconFixture;
static atomic_int iconRequests;
@interface BroderIconProtocol : NSURLProtocol @end
@implementation BroderIconProtocol
+ (BOOL)canInitWithRequest:(NSURLRequest *)request { return iconFixture && [request.URL.host isEqualToString:@"broder.test"]; }
+ (NSURLRequest *)canonicalRequestForRequest:(NSURLRequest *)request { return request; }
- (void)startLoading {
    atomic_fetch_add(&iconRequests, 1);
    BOOL missing = [self.request.URL.path isEqualToString:@"/missing.png"];
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:self.request.URL statusCode:missing ? 404 : 200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":@"image/png"}];
    [self.client URLProtocol:self didReceiveResponse:response cacheStoragePolicy:NSURLCacheStorageNotAllowed];
    if (!missing) [self.client URLProtocol:self didLoadData:iconFixture];
    [self.client URLProtocolDidFinishLoading:self];
}
- (void)stopLoading {}
@end
void broder_test_icons_start(void *data) {
    iconFixture = (__bridge NSData *)data;
    atomic_store(&iconRequests,0);
    [NSURLProtocol registerClass:BroderIconProtocol.class];
}
void broder_test_icons_stop(void) { [NSURLProtocol unregisterClass:BroderIconProtocol.class]; iconFixture = nil; }
int broder_test_icon_requests(void) { return atomic_load(&iconRequests); }

extern void broder_icon_fetch_protocol(void *, void *, void (*)(void *, void *), void *);
void broder_test_icon_fetch(void *url, void *context, void (*done)(void *, void *)) {
    broder_icon_fetch_protocol(url,context,done,(__bridge void *)BroderIconProtocol.class);
}
