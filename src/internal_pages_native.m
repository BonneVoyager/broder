#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>

typedef void (*BroderInternalDispatch)(void *, void *, void *, void *);
typedef void *(*BroderInternalAsset)(void *);
typedef void (*BroderDirectoryCompletion)(void *, void *, void *);
extern void broder_present_page(WKWebView *web, WKNavigation *navigation);
static char hostKey;
static NSString *const policy = @"default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'";

static BOOL documentURL(NSURL *url) {
    return [@[@"broder://settings/", @"broder://history/", @"broder://extensions/", @"broder://bookmarks/"] containsObject:url.absoluteString];
}
static NSString *assetKey(NSURL *url) {
    // Compare exact serialization, not decoded filesystem paths. Encodings, ports,
    // credentials, queries and fragments are deliberately outside the allowlist.
    for (NSString *host in @[@"settings", @"history", @"extensions", @"bookmarks"]) {
        NSString *base = [NSString stringWithFormat:@"broder://%@/", host];
        if ([url.absoluteString isEqual:base]) return [host stringByAppendingString:@"/index.html"];
        for (NSString *path in @[@"page.js", @"shared/client.js", @"shared/style.css"]) {
            if ([url.absoluteString isEqual:[base stringByAppendingString:path]])
                return [path hasPrefix:@"shared/"] ? path : [host stringByAppendingFormat:@"/%@", path];
        }
    }
    return nil;
}
@class BroderInternalHost;
@interface BroderInternalReply : NSObject
@property(copy) NSString *identifier;
@property(copy) NSString *generation;
@property(copy) void (^completion)(id, NSString *);
@property(weak) BroderInternalHost *host;
@property(strong) NSTimer *timer;
@end
@implementation BroderInternalReply
@end

@interface BroderInternalHost : NSObject <WKURLSchemeHandler, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandlerWithReply>
@property(weak) WKWebView *web;
@property BroderInternalDispatch dispatch;
@property BroderInternalAsset asset;
@property(copy) NSString *route;
@property(copy) NSString *generation;
@property(strong) WKNavigation *navigation;
@property BOOL disposed;
@property BOOL active;
@property BOOL permitsNavigation;
@property BOOL notificationScheduled;
@property NSUInteger notificationTicket;
@property(copy) NSString *notificationKind;
@property(strong) NSMutableSet<BroderInternalReply *> *pending;
@property(strong) NSHashTable *tasks;
@property(strong) NSOpenPanel *panel;
@property(weak) BroderInternalReply *panelToken;
- (void)loadRoute:(NSString *)route;
- (void)cancel;
- (void)notifyKind:(NSString *)kind;
- (void)finish:(BroderInternalReply *)token result:(id)result code:(NSString *)code message:(NSString *)message;
@end
@implementation BroderInternalHost
- (instancetype)init {
    if ((self = [super init])) {
        _pending = [NSMutableSet new];
        _tasks = [NSHashTable hashTableWithOptions:NSPointerFunctionsStrongMemory | NSPointerFunctionsObjectPointerPersonality];
    }
    return self;
}
- (void)cancel {
    self.active = NO;
    self.notificationTicket++;
    self.notificationScheduled = NO;
    self.notificationKind = nil;
    NSOpenPanel *panel = self.panel;
    self.panel = nil;
    [panel cancel:nil];
    for (BroderInternalReply *token in self.pending.allObjects)
        [self finish:token result:nil code:@"cancelled" message:@"The internal document closed or changed."];
}
- (void)notifyKind:(NSString *)kind {
    if (!self.active || self.disposed || ![kind isEqual:[NSURL URLWithString:self.route].host]) return;
    self.notificationKind = kind;
    if (self.notificationScheduled) return;
    self.notificationScheduled = YES;
    NSUInteger ticket = ++self.notificationTicket;
    NSString *generation = self.generation;
    __weak BroderInternalHost *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        BroderInternalHost *host = weakSelf;
        if (!host || host.notificationTicket != ticket) return;
        host.notificationScheduled = NO;
        NSString *currentKind = host.notificationKind;
        host.notificationKind = nil;
        if (!host.active || host.disposed || ![host.generation isEqual:generation] || !currentKind) return;
        // Evaluation can itself cross a navigation boundary after queuing IPC;
        // check the destination document again inside the fixed script.
        [host.web callAsyncJavaScript:@"if (globalThis.__broderDocument === generation && typeof window.__broderChanged === 'function') window.__broderChanged(change);" arguments:@{@"generation":generation, @"change":@{@"kind":currentKind}} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:nil];
    });
}
- (void)loadRoute:(NSString *)route {
    if (self.disposed || !documentURL([NSURL URLWithString:route])) return;
    [self cancel];
    self.route = route;
    self.generation = NSUUID.UUID.UUIDString;
    WKUserContentController *controller = self.web.configuration.userContentController;
    [controller removeAllUserScripts];
    // A fresh token identifies the actual document, including queued messages
    // from an older load of the same URL. It contains only a native UUID.
    NSString *source = [NSString stringWithFormat:@"Object.defineProperty(globalThis,'__broderDocument',{value:'%@',writable:false,configurable:false});", self.generation];
    [controller addUserScript:[[WKUserScript alloc] initWithSource:source injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:YES]];
    self.permitsNavigation = YES;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:[NSURL URLWithString:route]];
    // Navigation policy callbacks do not expose WKNavigation identity. Bind the
    // browser-created request as well, so an older same-URL action cannot consume
    // a newer load's one-shot navigation permission.
    [request setValue:self.generation forHTTPHeaderField:@"X-Broder-Document"];
    self.navigation = [self.web loadRequest:request];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    BOOL same = [action.request.URL.absoluteString isEqual:self.route];
    BOOL main = action.targetFrame && action.targetFrame.mainFrame;
    if (!self.disposed && main && same && self.permitsNavigation && [[action.request valueForHTTPHeaderField:@"X-Broder-Document"] isEqual:self.generation]) {
        self.permitsNavigation = NO;
        decision(WKNavigationActionPolicyAllow);
        return;
    }
    decision(WKNavigationActionPolicyCancel);
    if (!self.disposed && main && same && action.navigationType == WKNavigationTypeReload) {
        __weak BroderInternalHost *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf loadRoute:weakSelf.route]; });
    }
}
- (void)webView:(WKWebView *)web didStartProvisionalNavigation:(WKNavigation *)navigation {
    if (navigation == self.navigation) [self cancel];
}
- (void)webView:(WKWebView *)web didCommitNavigation:(WKNavigation *)navigation {
    if (navigation == self.navigation) self.active = !self.disposed && [web.URL.absoluteString isEqual:self.route];
}
- (void)_webView:(WKWebView *)web renderingProgressDidChange:(NSUInteger)events {
    broder_present_page(web, nil);
}
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    if (navigation == self.navigation) broder_present_page(web, nil);
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (navigation == self.navigation) [self cancel];
}
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error {
    if (navigation == self.navigation) [self cancel];
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { [self loadRoute:self.route]; }
- (WKWebView *)webView:(WKWebView *)web createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features { return nil; }
- (void)webView:(WKWebView *)web requestMediaCapturePermissionForOrigin:(WKSecurityOrigin *)origin initiatedByFrame:(WKFrameInfo *)frame type:(WKMediaCaptureType)type decisionHandler:(void (^)(WKPermissionDecision))decision { decision(WKPermissionDecisionDeny); }
- (void)webView:(WKWebView *)web requestGeolocationPermissionForOrigin:(WKSecurityOrigin *)origin initiatedByFrame:(WKFrameInfo *)frame decisionHandler:(void (^)(WKPermissionDecision))decision { decision(WKPermissionDecisionDeny); }
- (void)webView:(WKWebView *)web startURLSchemeTask:(id<WKURLSchemeTask>)task {
    if (self.disposed) return;
    [self.tasks addObject:task];
    NSURL *url = task.request.URL;
    NSString *key = assetKey(url);
    NSData *data = key ? (__bridge NSData *)self.asset((__bridge void *)key) : nil;
    if (!data || ![task.request.HTTPMethod isEqual:@"GET"]) {
        [self.tasks removeObject:task];
        [task didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]];
        return;
    }
    NSString *type = [key hasSuffix:@".html"] ? @"text/html; charset=utf-8" : [key hasSuffix:@".css"] ? @"text/css; charset=utf-8" : @"text/javascript; charset=utf-8";
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:url statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type":type, @"Content-Security-Policy":policy, @"X-Content-Type-Options":@"nosniff", @"Cache-Control":@"no-store"}];
    [task didReceiveResponse:response];
    if (![self.tasks containsObject:task]) return;
    [task didReceiveData:data];
    if (![self.tasks containsObject:task]) return;
    [self.tasks removeObject:task];
    [task didFinish];
}
- (void)webView:(WKWebView *)web stopURLSchemeTask:(id<WKURLSchemeTask>)task { [self.tasks removeObject:task]; }
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message replyHandler:(void (^)(id, NSString *))replyHandler {
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : nil;
    NSString *identifier = [body[@"id"] isKindOfClass:NSString.class] ? body[@"id"] : @"";
    void (^reject)(NSString *, NSString *) = ^(NSString *code, NSString *text) {
        replyHandler(@{@"id":identifier, @"error":@{@"code":code, @"message":text}}, nil);
    };
    if (self.disposed || !self.active || message.webView != self.web || controller != self.web.configuration.userContentController || !message.frameInfo.mainFrame || ![message.frameInfo.securityOrigin.protocol isEqual:@"broder"] || ![message.frameInfo.securityOrigin.host isEqual:[NSURL URLWithString:self.route].host] || message.frameInfo.securityOrigin.port != 0 || ![message.frameInfo.request.URL.absoluteString isEqual:self.route] || ![self.web.URL.absoluteString isEqual:self.route] || ![body[@"document"] isKindOfClass:NSString.class] || ![body[@"document"] isEqual:self.generation]) {
        reject(@"forbidden", @"This document is not authorized."); return;
    }
    NSData *json = body && [NSJSONSerialization isValidJSONObject:body] ? [NSJSONSerialization dataWithJSONObject:body options:0 error:nil] : nil;
    NSString *method = [body[@"method"] isKindOfClass:NSString.class] ? body[@"method"] : nil;
    id version = body[@"version"];
    if (!json || json.length > 65536 || !identifier.length || identifier.length > 128 || ![version isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)version) == CFBooleanGetTypeID() || [version doubleValue] != 1 || ![body[@"params"] isKindOfClass:NSDictionary.class] || !method) {
        reject(@"invalid_request", @"Malformed or oversized request."); return;
    }
    NSArray *allowed = [self.route isEqual:@"broder://settings/"] ? @[@"settings.get", @"settings.patch", @"commands.execute"] :
        [self.route isEqual:@"broder://extensions/"] ? @[@"extensions.get", @"extensions.install", @"extensions.cancel", @"extensions.setEnabled", @"extensions.remove", @"extensions.options", @"extensions.openStore", @"extensions.revealLog"] :
        [self.route isEqual:@"broder://bookmarks/"] ? @[@"bookmarks.get", @"bookmarks.open", @"bookmarks.createGroup", @"bookmarks.update", @"bookmarks.delete"] : @[@"history.query", @"history.open", @"history.delete"];
    if (![allowed containsObject:method]) { reject(@"unknown_method", @"This method is not available on this page."); return; }
    for (BroderInternalReply *pending in self.pending) {
        if ([pending.identifier isEqual:identifier]) { reject(@"duplicate_id", @"Request ID is already pending."); return; }
    }
    if (self.pending.count >= 64) { reject(@"busy", @"Too many pending requests."); return; }
    BroderInternalReply *token = [BroderInternalReply new];
    token.identifier = identifier;
    token.generation = self.generation;
    token.completion = replyHandler;
    token.host = self;
    [self.pending addObject:token];
    // Weak timer does not keep completed requests or a closed host alive.
    __weak BroderInternalReply *weakToken = token;
    token.timer = [NSTimer timerWithTimeInterval:120 repeats:NO block:^(NSTimer *timer) {
        BroderInternalReply *pending = weakToken;
        [pending.host finish:pending result:nil code:@"timeout" message:@"The native request timed out."];
    }];
    [NSRunLoop.mainRunLoop addTimer:token.timer forMode:NSRunLoopCommonModes];
    self.dispatch((__bridge void *)self.web, (__bridge void *)method, (__bridge void *)body[@"params"], (__bridge void *)token);
}
- (void)finish:(BroderInternalReply *)token result:(id)result code:(NSString *)code message:(NSString *)message {
    if (!token || !token.completion || ![self.pending containsObject:token]) return;
    void (^completion)(id, NSString *) = token.completion;
    token.completion = nil;
    [token.timer invalidate];
    token.timer = nil;
    [self.pending removeObject:token];
    token.host = nil;
    if (self.panelToken == token) {
        NSOpenPanel *panel = self.panel;
        self.panel = nil; self.panelToken = nil;
        [panel cancel:nil];
    }
    NSDictionary *response = code ? @{@"id":token.identifier, @"error":@{@"code":code, @"message":message ?: @"Request failed."}} : @{@"id":token.identifier, @"result":result ?: @{}};
    if (![NSJSONSerialization isValidJSONObject:response]) response = @{@"id":token.identifier, @"error":@{@"code":@"invalid_result", @"message":@"Native result is not JSON-compatible."}};
    completion(response, nil);
}
@end

void *broder_internal_create(NSRect frame, const char *className, void *routeValue, BroderInternalDispatch dispatch, BroderInternalAsset asset) {
    NSCAssert(NSThread.isMainThread, @"Internal pages are main-thread confined");
    NSString *route = (__bridge NSString *)routeValue;
    if (!documentURL([NSURL URLWithString:route]) || !dispatch || !asset) return NULL;
    BroderInternalHost *host = [BroderInternalHost new];
    host.dispatch = dispatch; host.asset = asset;
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    configuration.userContentController = [WKUserContentController new];
    [configuration setURLSchemeHandler:host forURLScheme:@"broder"];
    [configuration.userContentController addScriptMessageHandlerWithReply:host contentWorld:WKContentWorld.pageWorld name:@"broder"];
    Class cls = className ? NSClassFromString([NSString stringWithUTF8String:className]) : WKWebView.class;
    if (![cls isSubclassOfClass:WKWebView.class]) return NULL;
    WKWebView *web = [[cls alloc] initWithFrame:frame configuration:configuration];
    host.web = web;
    objc_setAssociatedObject(web, &hostKey, host, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    web.navigationDelegate = host; web.UIDelegate = host;
    [host loadRoute:route];
    return (__bridge_retained void *)web;
}
void broder_internal_dispose(void *value) {
    WKWebView *web = (__bridge WKWebView *)value;
    BroderInternalHost *host = objc_getAssociatedObject(web, &hostKey);
    if (!host || host.disposed) return;
    host.disposed = YES;
    [host cancel];
    [host.tasks removeAllObjects];
    host.navigation = nil;
    [web stopLoading];
    [web.configuration.userContentController removeScriptMessageHandlerForName:@"broder" contentWorld:WKContentWorld.pageWorld];
    [web.configuration.userContentController removeAllUserScripts];
    web.navigationDelegate = nil; web.UIDelegate = nil;
    objc_setAssociatedObject(web, &hostKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}
void broder_internal_load(void *value, void *route) { [objc_getAssociatedObject((__bridge id)value, &hostKey) loadRoute:(__bridge NSString *)route]; }
void broder_internal_notify(void *value, void *kindValue) {
    [objc_getAssociatedObject((__bridge id)value, &hostKey) notifyKind:(__bridge NSString *)kindValue];
}
bool broder_internal_token_valid(void *value) {
    BroderInternalReply *token = (__bridge BroderInternalReply *)value;
    BroderInternalHost *host = token.host;
    return token && token.completion && host && host.active && !host.disposed && [token.generation isEqual:host.generation];
}
void broder_internal_reply(void *value, void *result, void *code, void *message) {
    BroderInternalReply *token = (__bridge BroderInternalReply *)value;
    [token.host finish:token result:(__bridge id)result code:(__bridge NSString *)code message:(__bridge NSString *)message];
}
void broder_internal_choose_directory(void *value, void *tokenValue, void *initialValue, BroderDirectoryCompletion completion) {
    WKWebView *web = (__bridge WKWebView *)value;
    BroderInternalReply *token = (__bridge BroderInternalReply *)tokenValue;
    BroderInternalHost *host = objc_getAssociatedObject(web, &hostKey);
    if (!broder_internal_token_valid(tokenValue) || token.host != host) return;
    if (host.panel || !web.window) { [host finish:token result:nil code:@"unavailable" message:@"A folder picker cannot open in this window."]; return; }
    NSOpenPanel *panel = NSOpenPanel.openPanel;
    panel.canChooseDirectories = YES; panel.canChooseFiles = NO; panel.canCreateDirectories = YES; panel.allowsMultipleSelection = NO;
    id initial = (__bridge id)initialValue;
    panel.directoryURL = [initial isKindOfClass:NSURL.class] ? initial : [initial isKindOfClass:NSString.class] ? [NSURL fileURLWithPath:initial] : nil;
    host.panel = panel;
    host.panelToken = token;
    __weak WKWebView *weakWeb = web;
    __weak BroderInternalHost *weakHost = host;
    [panel beginSheetModalForWindow:web.window completionHandler:^(NSModalResponse response) {
        BroderInternalHost *current = weakHost;
        if (current.panel == panel) { current.panel = nil; current.panelToken = nil; }
        if (!broder_internal_token_valid((__bridge void *)token)) return;
        completion((__bridge void *)weakWeb, (__bridge void *)token, response == NSModalResponseOK ? (__bridge void *)panel.URL : NULL);
    }];
}
