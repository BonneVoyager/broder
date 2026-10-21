// Development-only WebExtensions compatibility host. Never linked into Broder's
// application target. All stores are ephemeral; fixture traffic stays loopback.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <arpa/inet.h>
#import <poll.h>
#import <stdatomic.h>
#import <sys/socket.h>
#import <unistd.h>

static BOOL BRUntil(NSTimeInterval seconds, BOOL (^ready)(void)) {
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!ready() && deadline.timeIntervalSinceNow > 0)
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    return ready();
}

static id BREvaluate(WKWebView *web, NSString *script, BOOL asynchronous) {
    __block BOOL finished = NO;
    __block id result = nil;
    void (^completion)(id, NSError *) = ^(id value, NSError *error) {
        if (!error) result = value;
        finished = YES;
    };
    if (asynchronous) [web callAsyncJavaScript:script arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:completion];
    else [web evaluateJavaScript:script completionHandler:completion];
    return BRUntil(5, ^BOOL{ return finished; }) ? result : nil;
}

// A tiny bounded loopback HTTP fixture avoids external network and Python/server
// lifetime dependencies inside the native test runner.
@interface BRExtensionServer : NSObject {
    int _socket;
    atomic_bool _stopping;
    dispatch_group_t _group;
}
@property NSUInteger port;
- (BOOL)start;
- (void)stop;
@end
@implementation BRExtensionServer
- (BOOL)start {
    _socket = socket(AF_INET, SOCK_STREAM, 0);
    if (_socket < 0) return NO;
    struct sockaddr_in address = { .sin_family = AF_INET, .sin_addr.s_addr = htonl(INADDR_LOOPBACK) };
    if (bind(_socket, (struct sockaddr *)&address, sizeof(address)) || listen(_socket, 16)) { close(_socket); return NO; }
    socklen_t length = sizeof(address);
    if (getsockname(_socket, (struct sockaddr *)&address, &length)) { close(_socket); return NO; }
    self.port = ntohs(address.sin_port);
    atomic_store(&_stopping, false);
    _group = dispatch_group_create();
    dispatch_group_async(_group, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        while (!atomic_load(&self->_stopping)) {
            struct pollfd poller = { .fd = self->_socket, .events = POLLIN };
            if (poll(&poller, 1, 100) <= 0) continue;
            int client = accept(self->_socket, NULL, NULL);
            if (client < 0) continue;
            struct timeval timeout = { .tv_sec = 1 };
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof(timeout));
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, sizeof(timeout));
            int noSignal = 1;
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSignal, sizeof(noSignal));
            char request[4096];
            if (recv(client, request, sizeof(request), 0) > 0) {
                const char *body = "<!doctype html><html><head><title>Extension fixture</title></head><body>Local fixture</body></html>";
                char response[1024];
                int count = snprintf(response, sizeof(response), "HTTP/1.1 200 OK\r\nContent-Type: text/html\r\nCache-Control: no-store\r\nConnection: close\r\nContent-Length: %zu\r\n\r\n%s", strlen(body), body);
                send(client, response, (size_t)count, 0);
            }
            close(client);
        }
    });
    return YES;
}
- (void)stop {
    atomic_store(&_stopping, true);
    dispatch_group_wait(_group, DISPATCH_TIME_FOREVER);
    close(_socket);
}
@end

@class BRExtensionWindow;
@interface BRExtensionTab : NSObject <WKWebExtensionTab>
@property WKWebView *web;
@property NSString *titleOverride;
@property (weak) BRExtensionWindow *window;
@end
@interface BRExtensionWindow : NSObject <WKWebExtensionWindow>
@property NSMutableArray<BRExtensionTab *> *tabs;
@property BRExtensionTab *active;
@end
@implementation BRExtensionTab
- (id<WKWebExtensionWindow>)windowForWebExtensionContext:(WKWebExtensionContext *)context { return self.window; }
- (NSUInteger)indexInWindowForWebExtensionContext:(WKWebExtensionContext *)context { return [self.window.tabs indexOfObjectIdenticalTo:self]; }
- (WKWebView *)webViewForWebExtensionContext:(WKWebExtensionContext *)context { return self.web; }
- (NSString *)titleForWebExtensionContext:(WKWebExtensionContext *)context { return self.titleOverride ?: self.web.title; }
- (NSURL *)urlForWebExtensionContext:(WKWebExtensionContext *)context { return self.web.URL; }
- (BOOL)isLoadingCompleteForWebExtensionContext:(WKWebExtensionContext *)context { return !self.web.loading; }
- (BOOL)isSelectedForWebExtensionContext:(WKWebExtensionContext *)context { return self.window.active == self; }
- (BOOL)shouldGrantPermissionsOnUserGestureForWebExtensionContext:(WKWebExtensionContext *)context { return YES; }
- (BOOL)shouldBypassPermissionsForWebExtensionContext:(WKWebExtensionContext *)context { return NO; }
- (void)loadURL:(NSURL *)URL forWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    // Production must use the central browser command policy. The prototype
    // refuses privileged and external schemes, and only serves fixture hosts.
    BOOL allowed = [URL.scheme isEqual:@"http"] && ([URL.host isEqual:@"127.0.0.1"] || [URL.host isEqual:@"localhost"]);
    if (!allowed) { completion([NSError errorWithDomain:@"BroderExtensionPrototype" code:1 userInfo:@{NSLocalizedDescriptionKey:@"Destination denied"}]); return; }
    [self.web loadRequest:[NSURLRequest requestWithURL:URL]];
    completion(nil);
}
@end
@implementation BRExtensionWindow
- (NSArray<id<WKWebExtensionTab>> *)tabsForWebExtensionContext:(WKWebExtensionContext *)context { return [self.tabs copy]; }
- (id<WKWebExtensionTab>)activeTabForWebExtensionContext:(WKWebExtensionContext *)context { return self.active; }
- (BOOL)isPrivateForWebExtensionContext:(WKWebExtensionContext *)context { return NO; }
- (CGRect)frameForWebExtensionContext:(WKWebExtensionContext *)context { return CGRectMake(0, 0, 800, 600); }
- (CGRect)screenFrameForWebExtensionContext:(WKWebExtensionContext *)context { return CGRectMake(0, 0, 1920, 1080); }
@end

@interface BRExtensionHost : NSObject <WKWebExtensionControllerDelegate>
@property BRExtensionWindow *window;
@property NSMutableArray<BRExtensionWindow *> *windows;
@property WKWebView *popup;
@end
@implementation BRExtensionHost
- (NSArray<id<WKWebExtensionWindow>> *)webExtensionController:(WKWebExtensionController *)controller openWindowsForExtensionContext:(WKWebExtensionContext *)context { return [self.windows copy]; }
- (id<WKWebExtensionWindow>)webExtensionController:(WKWebExtensionController *)controller focusedWindowForExtensionContext:(WKWebExtensionContext *)context { return self.window; }
- (void)webExtensionController:(WKWebExtensionController *)controller presentPopupForAction:(WKWebExtensionAction *)action forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    self.popup = action.popupWebView;
    // The hidden fixture verifies action dispatch and page execution, not native
    // popover presentation/focus/accessibility.
    completion(nil);
}
@end

@interface BRExtensionInternalScheme : NSObject <WKURLSchemeHandler>
@end
@implementation BRExtensionInternalScheme
- (void)webView:(WKWebView *)web startURLSchemeTask:(id<WKURLSchemeTask>)task {
    NSData *body = [@"<!doctype html><title>Internal fixture</title><body>Internal fixture</body>" dataUsingEncoding:NSUTF8StringEncoding];
    [task didReceiveResponse:[[NSURLResponse alloc] initWithURL:task.request.URL MIMEType:@"text/html" expectedContentLength:body.length textEncodingName:@"utf-8"]];
    [task didReceiveData:body];
    [task didFinish];
}
- (void)webView:(WKWebView *)web stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
@end

static WKWebView *BRView(WKWebExtensionController *controller, WKWebsiteDataStore *store) {
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = store;
    configuration.webExtensionController = controller;
    return [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 800, 600) configuration:configuration];
}
static BOOL BRLoaded(WKWebView *web) {
    return BRUntil(8, ^BOOL{ return !web.loading && web.URL != nil; });
}
static NSDictionary *BRContentResult(WKWebView *web) {
    __block NSDictionary *result = nil;
    BRUntil(8, ^BOOL{
        id value = BREvaluate(web, @"JSON.parse(document.documentElement.dataset.extensionResult || 'null')", NO);
        if ([value isKindOfClass:NSDictionary.class]) result = value;
        return result != nil;
    });
    return result;
}
static NSDictionary *BRRequests(WKWebView *web) {
    return BREvaluate(web, @"const blocked = async p => { try { await fetch(p + '?r=' + Math.random()); return false; } catch { return true; } }; return {dnr: await blocked('/dnr-blocked'), easylist: await blocked('/easylist-blocked'), control: await blocked('/control')};", YES);
}

void *broder_extensions_smoke(void *directoryValue) {
    NSCAssert(NSThread.isMainThread, @"Extension fixture requires the main thread");
    NSMutableDictionary *report = [@{@"fixtureVersion":@"1.0.0", @"passed":@NO} mutableCopy];
    NSURL *ruleDirectory = [[NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES] URLByAppendingPathComponent:[@"broder-extension-rules-" stringByAppendingString:NSUUID.UUID.UUIDString] isDirectory:YES];
    BRExtensionServer *server = [BRExtensionServer new];
    if (![server start]) { report[@"failure"] = @"Loopback fixture could not start"; return (__bridge_retained void *)report; }
    @try {
        __block BOOL parsed = NO;
        __block WKWebExtension *extension;
        __block NSError *parseError;
        [WKWebExtension extensionWithResourceBaseURL:(__bridge NSURL *)directoryValue completionHandler:^(WKWebExtension *value, NSError *error) {
            extension = value; parseError = error; parsed = YES;
        }];
        if (!BRUntil(8, ^BOOL{ return parsed; }) || !extension) {
            report[@"failure"] = parseError.localizedDescription ?: @"Manifest parsing timed out";
            return (__bridge_retained void *)report;
        }
        WKWebsiteDataStore *websiteStore = WKWebsiteDataStore.nonPersistentDataStore;
        WKWebExtensionControllerConfiguration *configuration = WKWebExtensionControllerConfiguration.nonPersistentConfiguration;
        configuration.defaultWebsiteDataStore = websiteStore;
        WKWebExtensionController *controller = [[WKWebExtensionController alloc] initWithConfiguration:configuration];
        WKWebExtensionContext *context = [WKWebExtensionContext contextForExtension:extension];
        context.uniqueIdentifier = NSUUID.UUID.UUIDString;
        context.hasAccessToPrivateData = NO;
        for (NSString *permission in extension.requestedPermissions)
            [context setPermissionStatus:WKWebExtensionContextPermissionStatusGrantedExplicitly forPermission:permission];
        for (WKWebExtensionMatchPattern *pattern in extension.requestedPermissionMatchPatterns)
            [context setPermissionStatus:WKWebExtensionContextPermissionStatusGrantedExplicitly forMatchPattern:pattern];
        BRExtensionHost *host = [BRExtensionHost new];
        host.window = [BRExtensionWindow new];
        host.windows = [NSMutableArray arrayWithObject:host.window];
        host.window.tabs = [NSMutableArray new];
        controller.delegate = host;
        BRExtensionTab *tab = [BRExtensionTab new];
        tab.window = host.window;
        tab.web = BRView(controller, websiteStore);
        [host.window.tabs addObject:tab];
        host.window.active = tab;
        NSError *loadError;
        if (![controller loadExtensionContext:context error:&loadError]) {
            report[@"failure"] = loadError.localizedDescription ?: @"Extension load failed";
            return (__bridge_retained void *)report;
        }
        report[@"loaded"] = @YES;
        __block BOOL backgroundReady = NO;
        __block NSError *backgroundError;
        [context loadBackgroundContentWithCompletionHandler:^(NSError *error) { backgroundError = error; backgroundReady = YES; }];
        report[@"backgroundStarted"] = @(BRUntil(8, ^BOOL{ return backgroundReady; }) && !backgroundError);
        NSString *root = [NSString stringWithFormat:@"http://127.0.0.1:%lu/", (unsigned long)server.port];
        [controller didOpenWindow:host.window];
        [controller didOpenTab:tab];
        [controller didActivateTab:tab previousActiveTab:nil];
        [controller didFocusWindow:host.window];
        [tab.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:root]]];
        BRLoaded(tab.web);
        NSDictionary *content = BRContentResult(tab.web);
        report[@"contentScript"] = @([BREvaluate(tab.web, @"document.documentElement.dataset.extensionInjected", NO) isEqual:@"yes"]);
        BRUntil(2, ^BOOL{
            return [BREvaluate(tab.web, @"getComputedStyle(document.body).borderTopColor", NO) isEqual:@"rgb(17, 34, 51)"];
        });
        report[@"cssValue"] = BREvaluate(tab.web, @"getComputedStyle(document.body).borderTopColor", NO) ?: @"missing";
        report[@"contentCSS"] = @([report[@"cssValue"] isEqual:@"rgb(17, 34, 51)"]);
        report[@"runtimeMessaging"] = @([content[@"message"] isEqual:@"worker-reply"]);
        report[@"storageLocal"] = @([content[@"storage"] isEqual:@"stored-by-worker"]);
        report[@"tabsAndWindows"] = @([content[@"tabs"] count] == 1 && [content[@"windows"] integerValue] == 1);
        report[@"internalNavigationDenied"] = content[@"internalNavigationDenied"] ?: @NO;
        if (!content) report[@"contentError"] = BREvaluate(tab.web, @"document.documentElement.dataset.extensionError || 'No worker response'", NO) ?: @"Renderer unavailable";
        BRExtensionWindow *secondWindow = [BRExtensionWindow new];
        secondWindow.tabs = [NSMutableArray new];
        [host.windows addObject:secondWindow];
        [controller didOpenWindow:secondWindow];
        [host.windows removeObjectIdenticalTo:secondWindow];
        [controller didCloseWindow:secondWindow];

        // A different, ungranted host tests activeTab without a permanent grant.
        BRExtensionTab *active = [BRExtensionTab new];
        active.window = host.window;
        active.web = BRView(controller, websiteStore);
        [host.window.tabs addObject:active];
        [controller didOpenTab:active];
        NSURL *ungranted = [NSURL URLWithString:[NSString stringWithFormat:@"http://localhost:%lu/", (unsigned long)server.port]];
        [active.web loadRequest:[NSURLRequest requestWithURL:ungranted]];
        BRLoaded(active.web);
        BOOL before = [context hasAccessToURL:ungranted inTab:active];
        [context userGesturePerformedInTab:active];
        BOOL granted = [context hasAccessToURL:ungranted inTab:active];
        [context clearUserGestureInTab:active];
        BOOL revoked = ![context hasAccessToURL:ungranted inTab:active];
        report[@"activeTabGrantRevocation"] = @(!before && granted && revoked);

        // Stable adapters: move the same object, activate, update, then close it.
        host.window.active = active;
        [controller didActivateTab:active previousActiveTab:tab];
        [host.window.tabs exchangeObjectAtIndex:0 withObjectAtIndex:1];
        [controller didMoveTab:active fromIndex:1 inWindow:host.window];
        active.titleOverride = @"Changed fixture title";
        [controller didChangeTabProperties:WKWebExtensionTabChangedPropertiesTitle forTab:active];
        BRUntil(0.2, ^BOOL{ return NO; });
        [host.window.tabs removeObjectIdenticalTo:active];
        host.window.active = tab;
        [controller didCloseTab:active windowIsClosing:NO];
        [context performActionForTab:tab];
        BRUntil(8, ^BOOL{ return host.popup != nil; });
        __block NSDictionary *popupResult;
        if (host.popup) BRUntil(5, ^BOOL{
            id value = BREvaluate(host.popup, @"JSON.parse(document.documentElement.dataset.popupResult || 'null')", NO);
            if ([value isKindOfClass:NSDictionary.class]) popupResult = value;
            return popupResult != nil;
        });
        report[@"popup"] = @([popupResult[@"stored"] isEqual:@"stored-by-worker"]);
        NSArray *events = popupResult[@"events"] ?: @[];
        report[@"observedEvents"] = events;
        report[@"tabLifecycle"] = @([events containsObject:@"opened"] && [events containsObject:@"closed"] && [events containsObject:@"activated"] && [events containsObject:@"moved"] && [events containsObject:@"updated"]);
        report[@"windowLifecycle"] = @([events containsObject:@"windowOpened"] && [events containsObject:@"windowClosed"]);
        report[@"stableTabIdentity"] = @([popupResult[@"tabs"] count] == 1 && [[popupResult[@"tabs"] firstObject] isEqual:[content[@"tabs"] firstObject][@"id"]]);
        report[@"noInternalBridgeInPopup"] = @(host.popup && [BREvaluate(host.popup, @"typeof window.webkit?.messageHandlers?.broder === 'undefined'", NO) boolValue]);

        NSDictionary *initial = BRRequests(tab.web);
        report[@"declarativeNetRequest"] = @([initial[@"dnr"] boolValue] && ![initial[@"control"] boolValue] && ![initial[@"easylist"] boolValue]);
        // Representative EasyList-style block rule, not the entire downloaded
        // list. Use a uniquely named rule store and remove it after the fixture.
        NSString *ruleID = [@"broder-extension-prototype-" stringByAppendingString:NSUUID.UUID.UUIDString];
        NSString *ruleSource = @"[{\"trigger\":{\"url-filter\":\"easylist-blocked\"},\"action\":{\"type\":\"block\"}}]";
        [NSFileManager.defaultManager createDirectoryAtURL:ruleDirectory withIntermediateDirectories:YES attributes:nil error:nil];
        WKContentRuleListStore *ruleStore = [WKContentRuleListStore storeWithURL:ruleDirectory];
        __block WKContentRuleList *rule;
        __block BOOL compiled = NO;
        [ruleStore compileContentRuleListForIdentifier:ruleID encodedContentRuleList:ruleSource completionHandler:^(WKContentRuleList *value, NSError *error) { rule = value; compiled = YES; }];
        BRUntil(5, ^BOOL{ return compiled; });
        if (rule) [tab.web.configuration.userContentController addContentRuleList:rule];
        NSDictionary *enabled = BRRequests(tab.web);
        report[@"ruleListCoexistence"] = @(rule && [enabled[@"dnr"] boolValue] && [enabled[@"easylist"] boolValue] && ![enabled[@"control"] boolValue]);
        if (rule) [tab.web.configuration.userContentController removeContentRuleList:rule];
        NSDictionary *disabled = BRRequests(tab.web);
        report[@"ownedRuleRemoval"] = @(rule && [disabled[@"dnr"] boolValue] && ![disabled[@"easylist"] boolValue] && ![disabled[@"control"] boolValue]);
        [tab.web.configuration.userContentController removeAllContentRuleLists];
        NSDictionary *removeAll = BRRequests(tab.web);
        report[@"removeAllPreservesDNR"] = @([removeAll[@"dnr"] boolValue] && ![removeAll[@"control"] boolValue]);
        __block BOOL ruleRemoved = NO;
        [ruleStore removeContentRuleListForIdentifier:ruleID completionHandler:^(NSError *error) { ruleRemoved = YES; }];
        BRUntil(5, ^BOOL{ return ruleRemoved; });

        // These views never join the adapter list or receive the controller.
        // Broad grants must not implicitly attach extension content to them.
        [context setPermissionStatus:WKWebExtensionContextPermissionStatusGrantedExplicitly forMatchPattern:WKWebExtensionMatchPattern.allURLsMatchPattern];
        WKWebView *private = BRView(nil, WKWebsiteDataStore.nonPersistentDataStore);
        [private loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:root]]];
        BRLoaded(private);
        WKWebViewConfiguration *internalConfig = [WKWebViewConfiguration new];
        internalConfig.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
        [internalConfig setURLSchemeHandler:[BRExtensionInternalScheme new] forURLScheme:@"broder"];
        WKWebView *internal = [[WKWebView alloc] initWithFrame:CGRectMake(0, 0, 800, 600) configuration:internalConfig];
        [internal loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"broder://history/"]]];
        BRLoaded(internal);
        report[@"isolatedConfigurations"] = @(!configuration.persistent && configuration.defaultWebsiteDataStore == websiteStore && !context.hasAccessToPrivateData && !private.configuration.webExtensionController && !internal.configuration.webExtensionController);
        report[@"privateNoInjection"] = @([BREvaluate(private, @"!document.documentElement.dataset.extensionInjected && typeof window.browser === 'undefined'", NO) boolValue]);
        report[@"internalNoInjection"] = @([BREvaluate(internal, @"!document.documentElement.dataset.extensionInjected && typeof window.browser === 'undefined'", NO) boolValue]);
        report[@"isolatedViewsNotEnumerated"] = @(context.openTabs.count == 1 && [context.openTabs containsObject:tab]);
        [[context actionForTab:tab] closePopup];
        [controller didCloseTab:tab windowIsClosing:YES];
        [controller didCloseWindow:host.window];
        NSError *unloadError;
        report[@"unloaded"] = @([controller unloadExtensionContext:context error:&unloadError] && !context.loaded);
        [tab.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[root stringByAppendingString:@"disabled"]]]];
        BRLoaded(tab.web);
        report[@"disabledNoInjection"] = @([BREvaluate(tab.web, @"!document.documentElement.dataset.extensionInjected", NO) boolValue]);
        NSError *reloadError;
        BOOL reloaded = [controller loadExtensionContext:context error:&reloadError];
        if (reloaded) {
            __block BOOL restarted = NO;
            [context loadBackgroundContentWithCompletionHandler:^(NSError *error) { restarted = YES; }];
            BRUntil(8, ^BOOL{ return restarted; });
            [tab.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:[root stringByAppendingString:@"reloaded"]]]];
            BRLoaded(tab.web);
        }
        NSDictionary *reloadedContent = reloaded ? BRContentResult(tab.web) : nil;
        report[@"reloadWorkerMessaging"] = @([reloadedContent[@"message"] isEqual:@"worker-reply"]);
        [controller unloadExtensionContext:context error:nil];
        report[@"errors"] = [context.errors valueForKey:@"localizedDescription"];
        NSArray *required = @[@"loaded", @"backgroundStarted", @"contentScript", @"contentCSS", @"runtimeMessaging", @"storageLocal", @"tabsAndWindows", @"internalNavigationDenied", @"activeTabGrantRevocation", @"popup", @"tabLifecycle", @"windowLifecycle", @"stableTabIdentity", @"noInternalBridgeInPopup", @"declarativeNetRequest", @"ruleListCoexistence", @"ownedRuleRemoval", @"isolatedConfigurations", @"privateNoInjection", @"internalNoInjection", @"isolatedViewsNotEnumerated", @"unloaded", @"disabledNoInjection", @"reloadWorkerMessaging"];
        NSMutableArray *failed = [NSMutableArray new];
        for (NSString *check in required) if (![report[check] boolValue]) [failed addObject:check];
        report[@"failedChecks"] = failed;
        report[@"passed"] = @(failed.count == 0);
        NSMutableArray *coreFailures = [failed mutableCopy];
        // CSS is an exploratory compatibility probe with a recorded unresolved
        // failure. Never turn it into an asserted support claim.
        [coreFailures removeObject:@"contentCSS"];
        report[@"corePassed"] = @(coreFailures.count == 0);
        [private stopLoading]; [internal stopLoading]; [active.web stopLoading]; [tab.web stopLoading];
    } @finally {
        [server stop];
        [NSFileManager.defaultManager removeItemAtURL:ruleDirectory error:nil];
    }
    return (__bridge_retained void *)report;
}
