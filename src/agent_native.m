// The agent realm and its child processes. Policy lives in agent.zig: this
// file only hosts the hidden WebKit page that runs resources/agent/server,
// relays its messages, and owns NSTask plumbing. All entry points and
// callbacks are main-thread.
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

typedef void *(*OrigamiAgentAsset)(void *);
typedef void (*OrigamiAgentReceive)(void *);
typedef void (*OrigamiAgentProcessEvent)(long, int, void *, long);

static NSString *const realmBase = @"origami-agent://realm/";
static NSString *const realmDocument = @"origami-agent://realm/index.html";
// The realm runs bundled modules and nothing else: no network, frames or forms.
static NSString *const realmPolicy = @"default-src 'none'; script-src 'self'; connect-src 'none'; frame-src 'none'; object-src 'none'; base-uri 'none'; form-action 'none'";

@interface OrigamiAgentRealm : NSObject <WKURLSchemeHandler, WKNavigationDelegate, WKScriptMessageHandler>
@property(strong) WKWebView *web;
@property OrigamiAgentAsset asset;
@property OrigamiAgentReceive receive;
@property(copy) NSDictionary *config;
@property(strong) NSMutableArray<NSDictionary *> *queue;
@property BOOL permitsLoad;
@property BOOL ready;
@property BOOL closed;
@end

@implementation OrigamiAgentRealm
- (void)load {
    self.ready = NO;
    self.permitsLoad = YES;
    [self.web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:realmDocument]]];
}
- (void)evaluate:(NSString *)body argument:(NSString *)name value:(id)value {
    [self.web callAsyncJavaScript:body arguments:@{name: value} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id result, NSError *error) {
        if (error) NSLog(@"Origami agent: %@", error.localizedDescription);
    }];
}
// Messages sent before the realm has booted wait here, in order.
- (void)send:(NSDictionary *)message {
    if (self.closed) return;
    if (!self.ready) {
        if (self.queue.count < 4096) [self.queue addObject:message];
        return;
    }
    [self evaluate:@"globalThis.__agent.dispatch(message)" argument:@"message" value:message];
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))decision {
    BOOL allowed = !self.closed && self.permitsLoad && action.targetFrame.mainFrame && [action.request.URL.absoluteString isEqual:realmDocument];
    if (allowed) self.permitsLoad = NO;
    decision(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
// A crashed realm loses every chat. Tell the owner, then boot a fresh one.
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web {
    if (self.closed) return;
    self.ready = NO;
    [self.queue removeAllObjects];
    self.receive((__bridge void *)@{@"op": @"reset"});
    [self load];
}
- (void)webView:(WKWebView *)web startURLSchemeTask:(id<WKURLSchemeTask>)task {
    NSString *address = task.request.URL.absoluteString;
    NSData *data = nil;
    // Exact names from the bundled table: no decoding, queries or traversal.
    if (!self.closed && [task.request.HTTPMethod isEqual:@"GET"] && [address hasPrefix:realmBase])
        data = (__bridge NSData *)self.asset((__bridge void *)[address substringFromIndex:realmBase.length]);
    if (!data) {
        [task didFailWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorResourceUnavailable userInfo:nil]];
        return;
    }
    NSString *type = [address hasSuffix:@".html"] ? @"text/html; charset=utf-8" : @"text/javascript; charset=utf-8";
    NSHTTPURLResponse *response = [[NSHTTPURLResponse alloc] initWithURL:task.request.URL statusCode:200 HTTPVersion:@"HTTP/1.1" headerFields:@{@"Content-Type": type, @"Content-Security-Policy": realmPolicy, @"X-Content-Type-Options": @"nosniff", @"Cache-Control": @"no-store"}];
    [task didReceiveResponse:response];
    [task didReceiveData:data];
    [task didFinish];
}
- (void)webView:(WKWebView *)web stopURLSchemeTask:(id<WKURLSchemeTask>)task {}
- (void)userContentController:(WKUserContentController *)controller didReceiveScriptMessage:(WKScriptMessage *)message {
    WKSecurityOrigin *origin = message.frameInfo.securityOrigin;
    if (self.closed || message.webView != self.web || !message.frameInfo.mainFrame || ![origin.protocol isEqual:@"origami-agent"] || ![origin.host isEqual:@"realm"]) return;
    NSDictionary *body = [message.body isKindOfClass:NSDictionary.class] ? message.body : nil;
    NSString *op = [body[@"op"] isKindOfClass:NSString.class] ? body[@"op"] : nil;
    if (!op) return;
    if ([op isEqual:@"ready"]) {
        if (self.ready) return;
        self.ready = YES;
        [self evaluate:@"globalThis.__agent.start(config)" argument:@"config" value:self.config];
        NSArray<NSDictionary *> *queued = [self.queue copy];
        [self.queue removeAllObjects];
        for (NSDictionary *item in queued) [self send:item];
    } else if (self.ready) {
        self.receive((__bridge void *)body);
    }
}
@end

void *origami_agent_realm_create(void *config, OrigamiAgentAsset asset, OrigamiAgentReceive receive, bool inspectable) {
    NSCAssert(NSThread.isMainThread, @"The agent realm is main-thread confined");
    OrigamiAgentRealm *realm = [OrigamiAgentRealm new];
    realm.asset = asset;
    realm.receive = receive;
    realm.config = (__bridge NSDictionary *)config;
    realm.queue = [NSMutableArray new];
    WKWebViewConfiguration *configuration = [WKWebViewConfiguration new];
    configuration.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    configuration.userContentController = [WKUserContentController new];
    [configuration setURLSchemeHandler:realm forURLScheme:@"origami-agent"];
    [configuration.userContentController addScriptMessageHandler:realm contentWorld:WKContentWorld.pageWorld name:@"agent"];
    realm.web = [[WKWebView alloc] initWithFrame:NSZeroRect configuration:configuration];
    realm.web.navigationDelegate = realm;
    realm.web.inspectable = inspectable;
    [realm load];
    return (__bridge_retained void *)realm;
}
void origami_agent_realm_send(void *value, void *message) {
    [(__bridge OrigamiAgentRealm *)value send:(__bridge NSDictionary *)message];
}
void origami_agent_realm_destroy(void *value) {
    OrigamiAgentRealm *realm = (__bridge_transfer OrigamiAgentRealm *)value;
    realm.closed = YES;
    [realm.queue removeAllObjects];
    [realm.web stopLoading];
    [realm.web.configuration.userContentController removeScriptMessageHandlerForName:@"agent" contentWorld:WKContentWorld.pageWorld];
    realm.web.navigationDelegate = nil;
    realm.web = nil;
}

// One harness child. Output is forwarded as whole UTF-8 lines; the exit event
// follows the last output, or a short grace period if a pipe stays open.
@interface OrigamiAgentProcess : NSObject
@property long handle;
@property OrigamiAgentProcessEvent event;
@property(strong) NSTask *task;
@property(strong) NSFileHandle *input;
@property(strong) dispatch_queue_t writes;
@property NSUInteger openPipes;
@property BOOL terminated;
@property BOOL finished;
@end

static NSMutableDictionary<NSNumber *, OrigamiAgentProcess *> *processes;

@implementation OrigamiAgentProcess
- (void)watch:(NSFileHandle *)file kind:(int)kind {
    NSMutableData *partial = [NSMutableData new];
    self.openPipes++;
    file.readabilityHandler = ^(NSFileHandle *source) {
        NSData *data = source.availableData;
        if (data.length == 0) {
            source.readabilityHandler = nil;
            dispatch_async(dispatch_get_main_queue(), ^{
                self.openPipes--;
                [self settle];
            });
            return;
        }
        [partial appendData:data];
        const char *bytes = partial.bytes;
        NSUInteger end = partial.length;
        while (end > 0 && bytes[end - 1] != '\n') end--;
        // A line that never ends is forwarded in pieces rather than held forever.
        if (end == 0 && partial.length < (8 << 20)) return;
        if (end == 0) end = partial.length;
        NSString *text = [[NSString alloc] initWithBytes:bytes length:end encoding:NSUTF8StringEncoding];
        [partial replaceBytesInRange:NSMakeRange(0, end) withBytes:NULL length:0];
        if (!text) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.finished) self.event(self.handle, kind, (__bridge void *)text, 0);
        });
    };
}
- (void)settle {
    if (self.terminated && self.openPipes == 0) [self finish];
}
- (void)finish {
    if (self.finished) return;
    self.finished = YES;
    [processes removeObjectForKey:@(self.handle)];
    self.event(self.handle, 2, NULL, self.task.terminationStatus);
}
@end

/// Returns nil on success, or why the executable could not be started.
void *origami_agent_process_spawn(long handle, void *executable, void *arguments, void *environment, void *directory, OrigamiAgentProcessEvent event) {
    NSCAssert(NSThread.isMainThread, @"Agent processes are main-thread confined");
    if (!processes) processes = [NSMutableDictionary new];
    if (processes[@(handle)]) return (__bridge void *)@"That process already exists.";
    OrigamiAgentProcess *process = [OrigamiAgentProcess new];
    process.handle = handle;
    process.event = event;
    process.writes = dispatch_queue_create("org.libred.origami.agent.stdin", DISPATCH_QUEUE_SERIAL);
    NSTask *task = [NSTask new];
    task.executableURL = [NSURL fileURLWithPath:(__bridge NSString *)executable];
    task.arguments = (__bridge NSArray *)arguments;
    task.environment = (__bridge NSDictionary *)environment;
    task.currentDirectoryURL = [NSURL fileURLWithPath:(__bridge NSString *)directory isDirectory:YES];
    NSPipe *input = NSPipe.pipe, *output = NSPipe.pipe, *errors = NSPipe.pipe;
    task.standardInput = input;
    task.standardOutput = output;
    task.standardError = errors;
    // The task must not own its process record: that record owns the task.
    __weak OrigamiAgentProcess *record = process;
    task.terminationHandler = ^(NSTask *ended) {
        dispatch_async(dispatch_get_main_queue(), ^{
            record.terminated = YES;
            [record settle];
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [record finish]; });
        });
    };
    NSError *failure = nil;
    if (![task launchAndReturnError:&failure]) return (__bridge void *)(failure.localizedDescription ?: @"The agent could not be started.");
    process.task = task;
    process.input = input.fileHandleForWriting;
    processes[@(handle)] = process;
    [process watch:output.fileHandleForReading kind:0];
    [process watch:errors.fileHandleForReading kind:1];
    return NULL;
}
void origami_agent_process_write(long handle, void *text) {
    OrigamiAgentProcess *process = processes[@(handle)];
    NSData *data = [(__bridge NSString *)text dataUsingEncoding:NSUTF8StringEncoding];
    if (!process || !data) return;
    NSFileHandle *input = process.input;
    // A full pipe must stall this queue, never the main thread.
    dispatch_async(process.writes, ^{ [input writeData:data error:nil]; });
}
void origami_agent_process_kill(long handle) {
    [processes[@(handle)].task terminate];
}
unsigned long origami_agent_process_count(void) {
    return processes.count;
}
/// Ends every child without reporting further events.
void origami_agent_processes_stop(void) {
    for (OrigamiAgentProcess *process in processes.allValues) {
        process.finished = YES;
        [process.task terminate];
    }
    [processes removeAllObjects];
}
