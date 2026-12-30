#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <objc/runtime.h>
extern void *origami_internal_create(NSRect, const char *, void *, void (*)(void *,void *,void *,void *), void *(*)(void *));
extern void origami_internal_dispose(void *);
extern void origami_internal_load(void *,void *);
extern void origami_internal_notify(void *,void *);
extern void origami_internal_reply(void *,void *,void *,void *);
extern bool origami_internal_token_valid(void *);
extern void origami_internal_choose_directory(void *, void *, void *, void (*)(void *,void *,void *));
// Real NSOpenPanel configuration/completion ABI with presentation suppressed.
// Both replacements are restored before returning to the native test suite.
static NSOpenPanel *picker;
static NSWindow *pickerParent;
static void (^pickerCompletion)(NSModalResponse);
static IMP originalBegin, originalCancel;
static NSUInteger pickerCancels, directoryCallbacks;
static BOOL pickerInstalled;
static void hiddenBegin(NSOpenPanel *panel, SEL selector, NSWindow *parent, void (^completion)(NSModalResponse)) {
    picker = panel; pickerParent = parent; pickerCompletion = [completion copy];
}
static void hiddenCancel(NSOpenPanel *panel, SEL selector, id sender) {
    if (panel != picker) { ((void (*)(id,SEL,id))originalCancel)(panel,selector,sender); return; }
    pickerCancels++;
    void (^completion)(NSModalResponse) = pickerCompletion;
    pickerCompletion = nil;
    if (completion) completion(NSModalResponseCancel);
}
static void directoryFinished(void *web, void *token, void *url) { directoryCallbacks++; }
static void installPicker(void) {
    Method begin = class_getInstanceMethod(NSOpenPanel.class, @selector(beginSheetModalForWindow:completionHandler:));
    Method cancel = class_getInstanceMethod(NSOpenPanel.class, @selector(cancel:));
    originalBegin = method_getImplementation(begin); originalCancel = method_getImplementation(cancel);
    class_replaceMethod(NSOpenPanel.class, @selector(beginSheetModalForWindow:completionHandler:), (IMP)hiddenBegin, method_getTypeEncoding(begin));
    class_replaceMethod(NSOpenPanel.class, @selector(cancel:), (IMP)hiddenCancel, method_getTypeEncoding(cancel));
    pickerInstalled = YES; pickerCancels = directoryCallbacks = 0;
}
static void restorePicker(void) {
    if (!pickerInstalled) return;
    if (pickerCompletion) hiddenCancel(picker,@selector(cancel:),nil);
    class_replaceMethod(NSOpenPanel.class, @selector(beginSheetModalForWindow:completionHandler:), originalBegin, "v@:@@?");
    class_replaceMethod(NSOpenPanel.class, @selector(cancel:), originalCancel, "v@:@");
    pickerInstalled = NO; picker = nil; pickerParent = nil;
}
static NSUInteger dispatches;
static id heldToken;
static BOOL holdRequests;
static void dispatch(void *web, void *method, void *params, void *token) {
    dispatches++;
    if (holdRequests) { heldToken = (__bridge id)token; return; }
    origami_internal_reply(token, (__bridge void *)@{@"ok":@YES}, NULL, NULL);
    origami_internal_reply(token, (__bridge void *)@{@"ok":@NO}, NULL, NULL); // duplicate completion must be inert
}
static void *fixture(void *value) {
    NSString *key = (__bridge NSString *)value;
    NSString *source;
    if ([key hasSuffix:@"index.html"]) source = @"<!doctype html><html><head><meta charset='utf-8'><link rel='stylesheet' href='shared/style.css'></head><body><script>window.inlineExecuted=true;</script><script type='module' src='page.js'></script></body></html>";
    else if ([key hasSuffix:@"page.js"]) source = @"import { marker } from './shared/client.js'; globalThis.moduleLoaded=marker; globalThis.changes=0; globalThis.__origamiChanged=c=>{globalThis.change=c.kind;globalThis.changes++}; globalThis.initial=await window.webkit.messageHandlers.origami.postMessage({version:1,id:'initial',document:globalThis.__origamiDocument,method:location.host==='settings'?'settings.get':location.host==='extensions'?'extensions.get':'history.query',params:{}});";
    else if ([key isEqual:@"shared/client.js"]) source = @"export const marker=42;";
    else source = @"body { color: rgb(12, 34, 56) }";
    return (__bridge void *)[source dataUsingEncoding:NSUTF8StringEncoding];
}
static BOOL waitFor(BOOL (^predicate)(void), NSTimeInterval seconds) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:seconds];
    do {
        if (predicate()) return YES;
        [NSRunLoop.currentRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.004]];
    } while (until.timeIntervalSinceNow > 0);
    return predicate();
}
static id js(WKWebView *web, NSString *script) {
    __block BOOL done = NO;
    __block id result;
    __block NSError *failure;
    [web callAsyncJavaScript:script arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id value, NSError *error) { result=value; failure=error; done=YES; }];
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:10];
    while (!done && until.timeIntervalSinceNow > 0)
        [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
    if (!done || failure) {
        fprintf(stderr,"Internal host JavaScript failed: %s\n", failure.description.UTF8String ?: "timeout"); return nil;
    }
    return result;
}
#define REQUIRE(condition, label) do { if (!(condition)) { fprintf(stderr,"Internal host assertion: %s\n",label); ok=NO; goto cleanup; } } while(0)

bool origami_test_internal_host(void) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        BOOL ok = YES;
        dispatches = 0; heldToken = nil; holdRequests = NO;
        WKWebView *web = CFBridgingRelease(origami_internal_create(NSMakeRect(0,0,800,600), NULL, (__bridge void *)@"origami://settings/", dispatch, fixture));
        WKWebView *other;
        WKNavigation *obsolete;
        NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,800,600) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed = NO;
        window.contentView = web; // Hidden: never order this window onto the desktop.
        REQUIRE(waitFor(^BOOL { return dispatches >= 1; }, 20), "real module request reached dispatch");
        REQUIRE([js(web,@"return globalThis.moduleLoaded===42 && globalThis.initial.result.ok===true && !globalThis.inlineExecuted && getComputedStyle(document.body).color==='rgb(12, 34, 56)';") boolValue], "module imports, CSS and CSP inline denial");
        REQUIRE([js(web,@"try { eval('1'); return false; } catch { return true; }") boolValue], "CSP eval denial");
        REQUIRE([js(web,@"try { await fetch('https://example.com/'); return false; } catch { return true; }") boolValue], "CSP network denial");
        REQUIRE(!web.configuration.websiteDataStore.persistent && !web.configuration.webExtensionController, "isolated store and no extension controller");
        NSUInteger beforeReloads = dispatches;
        obsolete = [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"origami://settings/"]]];
        origami_internal_load((__bridge void *)web, (__bridge void *)@"origami://history/");
        origami_internal_load((__bridge void *)web, (__bridge void *)@"origami://settings/");
        origami_internal_load((__bridge void *)web, (__bridge void *)@"origami://settings/");
        REQUIRE(waitFor(^BOOL { return dispatches > beforeReloads; }, 15), "rapid replacement navigations commit latest document");
        // Deterministically deliver the older navigation's possible late events.
        // Its real WKNavigation identity must not authorize or revoke this load.
        [web.navigationDelegate webView:web didStartProvisionalNavigation:obsolete];
        [web.navigationDelegate webView:web didFailProvisionalNavigation:obsolete withError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
        [web.navigationDelegate webView:web didFailNavigation:obsolete withError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCancelled userInfo:nil]];
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'after-reloads',document:__origamiDocument,method:'settings.get',params:{}}); return r.result?.ok===true;") boolValue], "obsolete navigation callbacks cannot revoke current document");
        REQUIRE([js(web,@"return await new Promise(resolve=>{let s=document.createElement('script'); s.src='shared/unknown.js'; s.onerror=()=>resolve(true); s.onload=()=>resolve(false); document.head.append(s);});") boolValue], "unknown asset rejected by actual scheme handler");
        REQUIRE([js(web,@"return await new Promise(resolve=>{let s=document.createElement('script'); s.src='shared/%2fclient.js'; s.onerror=()=>resolve(true); s.onload=()=>resolve(false); document.head.append(s);});") boolValue], "encoded asset path rejected");
        // This fixture validates the page-method boundary. The service tests
        // independently validate patch keys/values and executable command names.
        NSUInteger beforeSettingsWrites = dispatches;
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'patch',document:__origamiDocument,method:'settings.patch',params:{'zoom.default':1.25}}); return r.result?.ok===true;") boolValue], "Settings accepts settings.patch");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'command',document:__origamiDocument,method:'commands.execute',params:{command:'system.openPrivacy'}}); return r.result?.ok===true;") boolValue], "Settings accepts commands.execute");
        REQUIRE(dispatches == beforeSettingsWrites + 2, "patch and command reach native dispatch");
        NSUInteger before = dispatches;
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'legacy-setter',document:__origamiDocument,method:'settings.setDefaultZoom',params:{level:1.25}}); return r.error.code==='unknown_method';") boolValue], "legacy Settings setter rejected");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'cross',document:__origamiDocument,method:'history.query',params:{}}); return r.error.code==='unknown_method';") boolValue], "page method authorization");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'stale',document:'old-generation',method:'settings.get',params:{}}); return r.error.code==='forbidden';") boolValue], "stale document authorization");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:true,id:'bad',document:__origamiDocument,method:'settings.get',params:{}}); return r.error.code==='invalid_request';") boolValue], "malformed version rejected");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'large',document:__origamiDocument,method:'settings.get',params:{x:'x'.repeat(65536)}}); return r.error.code==='invalid_request';") boolValue], "oversized request rejected");
        REQUIRE(dispatches == before, "invalid messages never dispatched");
        REQUIRE([js(web,@"let f=document.createElement('iframe'); f.src='origami://settings/'; document.body.append(f); await new Promise(r=>setTimeout(r,100)); return !f.contentDocument || f.contentDocument.URL==='about:blank';") boolValue], "subframes blocked");
        REQUIRE(dispatches == before, "subframe never dispatched");
        REQUIRE([js(web,@"return window.open('https://example.com/')===null;") boolValue], "popup blocked");
        [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"https://example.com/"]]];
        waitFor(^BOOL { return NO; }, .15);
        REQUIRE([web.URL.absoluteString isEqual:@"origami://settings/"], "external navigation rejected");
        [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"origami://history/"]]];
        waitFor(^BOOL { return NO; }, .15);
        REQUIRE([web.URL.absoluteString isEqual:@"origami://settings/"], "page cannot switch privilege");
        origami_internal_notify((__bridge void *)web, (__bridge void *)@"settings");
        origami_internal_notify((__bridge void *)web, (__bridge void *)@"settings");
        origami_internal_notify((__bridge void *)web, (__bridge void *)@"settings");
        REQUIRE([js(web,@"await new Promise(r=>setTimeout(r,50)); return globalThis.change==='settings' && globalThis.changes===1;") boolValue], "structured invalidation is coalesced per runloop turn");
        holdRequests = YES;
        js(web,@"globalThis.waiting=webkit.messageHandlers.origami.postMessage({version:1,id:'pending',document:__origamiDocument,method:'settings.get',params:{}}); return true;");
        REQUIRE(waitFor(^BOOL { return heldToken!=nil; }, 5), "pending native request captured");
        REQUIRE(origami_internal_token_valid((__bridge void *)heldToken), "pending token valid");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'pending',document:__origamiDocument,method:'settings.get',params:{}}); return r.error.code==='duplicate_id';") boolValue], "duplicate outstanding ID rejected");
        holdRequests = NO;
        origami_internal_notify((__bridge void *)web, (__bridge void *)@"settings");
        origami_internal_load((__bridge void *)web, (__bridge void *)@"origami://history/");
        REQUIRE(!origami_internal_token_valid((__bridge void *)heldToken), "navigation revoked old token");
        origami_internal_reply((__bridge void *)heldToken, (__bridge void *)@{}, NULL, NULL); // stale completion harmless
        heldToken = nil;
        REQUIRE(waitFor(^BOOL { return dispatches >= before + 2; }, 15), "new authorized history document loads");
        REQUIRE([js(web,@"return globalThis.changes===0;") boolValue], "queued invalidation does not cross document generations");
        NSUInteger beforeHistoryWrites = dispatches;
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'history-patch',document:__origamiDocument,method:'settings.patch',params:{'zoom.default':1.25}}); return r.error.code==='unknown_method';") boolValue], "History cannot patch Settings");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'history-command',document:__origamiDocument,method:'commands.execute',params:{command:'system.openPrivacy'}}); return r.error.code==='unknown_method';") boolValue], "History cannot execute Settings commands");
        REQUIRE(dispatches == beforeHistoryWrites, "History writes never reach native dispatch");
        NSUInteger beforeOther = dispatches;
        other = CFBridgingRelease(origami_internal_create(NSMakeRect(0,0,300,200), NULL, (__bridge void *)@"origami://extensions/", dispatch, fixture));
        REQUIRE(waitFor(^BOOL { return dispatches > beforeOther; }, 15), "second independent host loaded");
        REQUIRE([js(other,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'extension-list',document:__origamiDocument,method:'extensions.get',params:{}});return r.result?.ok===true;") boolValue], "Extensions method allowed on its own page");
        REQUIRE([js(other,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'no-paste',document:__origamiDocument,method:'extensions.prepare',params:{source:'https://example.com'}});return r.error.code==='unknown_method';") boolValue], "Extensions cannot submit arbitrary installation URLs");
        REQUIRE([js(other,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'no-settings',document:__origamiDocument,method:'settings.patch',params:{'zoom.default':2}});return r.error.code==='unknown_method';") boolValue], "Extensions page cannot mutate settings");
        REQUIRE([js(web,@"let r=await webkit.messageHandlers.origami.postMessage({version:1,id:'no-install',document:__origamiDocument,method:'extensions.install',params:{token:'arbitrary'}});return r.error.code==='unknown_method';") boolValue], "History cannot install extensions");
        REQUIRE(![js(other,@"return __origamiDocument;") isEqual:js(web,@"return __origamiDocument;")], "document nonces differ across hosts");
        REQUIRE(other.configuration.websiteDataStore != web.configuration.websiteDataStore && other.configuration.userContentController != web.configuration.userContentController, "independent host stores and handlers");
        holdRequests = YES;
        js(web,@"globalThis.waiting=webkit.messageHandlers.origami.postMessage({version:1,id:'close',document:__origamiDocument,method:'history.query',params:{}}); return true;");
        REQUIRE(waitFor(^BOOL { return heldToken!=nil; }, 5), "close request pending");
        installPicker();
        origami_internal_choose_directory((__bridge void *)web, (__bridge void *)heldToken, (__bridge void *)[NSURL fileURLWithPath:@"/tmp"], directoryFinished);
        REQUIRE(picker && pickerParent == window && picker.canChooseDirectories && !picker.canChooseFiles && picker.canCreateDirectories, "native folder picker configured without desktop presentation");
        REQUIRE(!picker.visible && !window.visible, "folder picker test remains hidden");
        origami_internal_dispose((__bridge void *)web);
        REQUIRE(pickerCancels == 1 && directoryCallbacks == 0 && !pickerCompletion, "disposing page cancels picker and suppresses stale callback");
        REQUIRE(!origami_internal_token_valid((__bridge void *)heldToken), "teardown revokes token");
        REQUIRE([js(web,@"return (await globalThis.waiting).error.code==='cancelled';") boolValue], "teardown settles promise");
        origami_internal_reply((__bridge void *)heldToken, (__bridge void *)@{}, NULL, NULL);
        REQUIRE(web.navigationDelegate == nil && web.UIDelegate == nil, "delegates detached");
    cleanup:
        holdRequests = NO; heldToken = nil;
        restorePicker();
        if (other) origami_internal_dispose((__bridge void *)other);
        origami_internal_dispose((__bridge void *)web);
        window.contentView = nil;
        [window close];
        return ok;
    }
}
#ifdef ORIGAMI_INTERNAL_STANDALONE
int main(void) { return origami_test_internal_host() ? 0 : 1; }
#endif
