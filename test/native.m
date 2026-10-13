#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import <WebKit/WebKit.h>
#import <QuartzCore/QuartzCore.h>

// Sample the actual Core Animation gradient raster, independently of its stop values.
double broder_test_layer_alpha(void *value, double x) {
    CALayer *layer = (__bridge CALayer *)value;
    unsigned char pixel[4] = {0};
    CGColorSpaceRef space = CGColorSpaceCreateDeviceRGB();
    CGContextRef context = CGBitmapContextCreate(pixel, 1, 1, 8, 4, space,
        kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(space);
    if (!context) return -1;
    CGContextTranslateCTM(context, -floor(x), -floor(CGRectGetMidY(layer.bounds)));
    [layer renderInContext:context];
    CGContextRelease(context);
    return pixel[3] / 255.0;
}

static BOOL hiddenTests;
static BOOL presentationGuardInstalled;
static NSUInteger unexpectedWindowOrders;
static BOOL inspectorGuardInstalled;
static NSUInteger inspectorPresentationAttempts;
static void (*originalOrderWindow)(id, SEL, NSWindowOrderingMode, NSInteger);
static void (*originalInspectorOrderWindow)(id, SEL, NSWindowOrderingMode, NSInteger);
static void hiddenInspectorFront(id window, SEL command, id sender) {
    inspectorPresentationAttempts += 1;
}
static void hiddenInspectorOrder(id window, SEL command, NSWindowOrderingMode order, NSInteger relativeTo) {
    if (order != NSWindowOut) {
        inspectorPresentationAttempts += 1;
        return;
    }
    originalInspectorOrderWindow(window, command, order, relativeTo);
}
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
    // The real inspector frontend still loads and connects; only presenting
    // its separate native window is suppressed in the test process.
    Class inspector = NSClassFromString(@"_WKInspectorWindow");
    if (!inspector) return;
    Method order = class_getInstanceMethod(inspector, selector);
    originalInspectorOrderWindow = (void *)method_getImplementation(order);
    BOOL orderGuard = class_addMethod(inspector, selector, (IMP)hiddenInspectorOrder, method_getTypeEncoding(order));
    SEL frontSelector = @selector(makeKeyAndOrderFront:);
    Method front = class_getInstanceMethod(inspector, frontSelector);
    BOOL frontGuard = class_addMethod(inspector, frontSelector, (IMP)hiddenInspectorFront, method_getTypeEncoding(front));
    inspectorGuardInstalled = orderGuard && frontGuard;
}

bool broder_test_inspector_guard_ready(void) { return !hiddenTests || inspectorGuardInstalled; }
bool broder_test_inspector_presentation_attempted(void) { return !hiddenTests || inspectorPresentationAttempts > 0; }

bool broder_test_desktop_isolated(void) {
    if (!hiddenTests) return true;
    if (!presentationGuardInstalled || unexpectedWindowOrders || NSApp.active || NSApp.activationPolicy != NSApplicationActivationPolicyProhibited) return false;
    for (NSWindow *window in NSApp.windows) {
        if (window.visible || window.keyWindow || window.mainWindow) return false;
    }
    return true;
}

// Exercise the registered WebKit delegate selector and its actual block ABI
// without asking NSMenu to enter a desktop popup/tracking loop.
@interface BroderTestHitResult : NSObject
@property(nonatomic, strong) NSURL *absoluteLinkURL;
@property(nonatomic) BOOL isContentEditable;
@end
@implementation BroderTestHitResult @end
@interface BroderTestContextElement : NSObject
@property(nonatomic, strong) BroderTestHitResult *hitTestResult;
@end
@implementation BroderTestContextElement @end
@protocol BroderTestContextDelegate
- (void)_webView:(WKWebView *)web getContextMenuFromProposedMenu:(NSMenu *)proposed
    forElement:(id)element userInfo:(id)info completionHandler:(void (^)(NSMenu *))completion;
@end
void *broder_test_context_menu(void *webValue, void *proposed, void *url, bool editable) {
    WKWebView *web = (__bridge WKWebView *)webValue;
    BroderTestContextElement *element = [BroderTestContextElement new];
    element.hitTestResult = [BroderTestHitResult new];
    element.hitTestResult.absoluteLinkURL = (__bridge NSURL *)url;
    element.hitTestResult.isContentEditable = editable;
    __block NSMenu *result;
    __block NSUInteger calls = 0;
    [(id<BroderTestContextDelegate>)web.UIDelegate _webView:web
        getContextMenuFromProposedMenu:(__bridge NSMenu *)proposed forElement:element userInfo:nil
        completionHandler:^(NSMenu *menu) { result = menu; calls += 1; }];
    return calls == 1 ? (__bridge_retained void *)result : NULL;
}

@interface BroderTestNavigationAction : NSObject
@property(nonatomic, strong) NSURLRequest *request;
@property(nonatomic) NSEventModifierFlags modifierFlags;
@property(nonatomic) WKNavigationType navigationType;
@end
@implementation BroderTestNavigationAction @end
bool broder_test_link_policy(void *webValue, void *url, NSUInteger modifiers) {
    WKWebView *web = (__bridge WKWebView *)webValue;
    BroderTestNavigationAction *action = [BroderTestNavigationAction new];
    action.request = [NSURLRequest requestWithURL:(__bridge NSURL *)url];
    action.modifierFlags = modifiers;
    action.navigationType = WKNavigationTypeLinkActivated;
    __block NSUInteger calls = 0;
    __block WKNavigationActionPolicy result = WKNavigationActionPolicyAllow;
    [web.navigationDelegate webView:web decidePolicyForNavigationAction:(id)action
        decisionHandler:^(WKNavigationActionPolicy policy) { result = policy; calls += 1; }];
    return calls == 1 && result == WKNavigationActionPolicyCancel;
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

extern void *broder_icon_fetch_protocol(void *, void *, void (*)(void *, void *), void *);
void *broder_test_icon_fetch(void *url, void *context, void (*done)(void *, void *)) {
    return broder_icon_fetch_protocol(url,context,done,(__bridge void *)BroderIconProtocol.class);
}

// Real WebKit cookie stores, with bounded main-run-loop pumping for completion.
bool broder_test_cookie_set(void *storeValue, const char *value) {
    WKHTTPCookieStore *store = [(__bridge WKWebsiteDataStore *)storeValue httpCookieStore];
    NSHTTPCookie *cookie = [NSHTTPCookie cookieWithProperties:@{
        NSHTTPCookieName: @"broder_private_fixture", NSHTTPCookieValue: @(value),
        NSHTTPCookieDomain: @"private.broder.test", NSHTTPCookiePath: @"/"
    }];
    __block BOOL done = NO;
    [store setCookie:cookie completionHandler:^{ done = YES; }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8];
    while (!done && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done;
}
int broder_test_cookie_has(void *storeValue, const char *value) {
    __block BOOL done = NO, found = NO;
    [[(__bridge WKWebsiteDataStore *)storeValue httpCookieStore] getAllCookies:^(NSArray<NSHTTPCookie *> *cookies) {
        for (NSHTTPCookie *cookie in cookies)
            if ([cookie.name isEqualToString:@"broder_private_fixture"] && [cookie.value isEqualToString:@(value)]) found = YES;
        done = YES;
    }];
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:8];
    while (!done && deadline.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return done ? (found ? 1 : 0) : -1;
}
// Implements only the WKDownload messages used by the routing test.
@interface BroderPrivateDownloadFixture : NSObject
@property(nonatomic, strong) NSURLRequest *originalRequest;
@property(nonatomic, weak) id delegate;
@end
@implementation BroderPrivateDownloadFixture
- (void)cancel:(void (^)(NSData *))completion { completion(nil); }
@end
void *broder_test_private_download(void) {
    BroderPrivateDownloadFixture *download = [BroderPrivateDownloadFixture new];
    download.originalRequest = [NSURLRequest requestWithURL:[NSURL URLWithString:@"https://private.broder.test/secret-download"]];
    return (__bridge_retained void *)download;
}

void *broder_test_private_server_start(int *port) {
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:@"/usr/bin/python3"];
    task.arguments = @[@"test/fixtures/browser-server.py"];
    NSPipe *output = [NSPipe pipe];
    task.standardOutput = output;
    NSError *error = nil;
    if (![task launchAndReturnError:&error]) return NULL;
    NSData *line = output.fileHandleForReading.availableData;
    *port = [[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] intValue];
    if (*port <= 0) { if (task.running) [task terminate]; [task waitUntilExit]; return NULL; }
    return (__bridge_retained void *)task;
}
void broder_test_private_server_stop(void *value) {
    NSTask *task = (__bridge_transfer NSTask *)value;
    if (task.running) [task terminate];
    [task waitUntilExit];
}
