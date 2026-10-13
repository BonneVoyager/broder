#import <AppKit/AppKit.h>

// Native test events stay inside the test process; no system input is posted.
void *broder_test_key_event(void *window, const char *characters, NSUInteger modifiers, unsigned short code) {
    NSString *text = [NSString stringWithUTF8String:characters];
    NSEvent *event = [NSEvent keyEventWithType:NSEventTypeKeyDown location:NSZeroPoint
        modifierFlags:modifiers timestamp:0 windowNumber:((__bridge NSWindow *)window).windowNumber
        context:nil characters:text charactersIgnoringModifiers:text isARepeat:NO keyCode:code];
    return (__bridge_retained void *)event;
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
