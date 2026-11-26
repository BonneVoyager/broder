// Hidden integration fixture deliberately compiles the runtime in this translation
// unit to prepare original local assets without adding an unpacked-install API.
#pragma clang diagnostic ignored "-Wnullability-completeness"
#pragma clang diagnostic ignored "-Wnonnull"
#import "../../src/extensions_runtime.m"
#import <objc/runtime.h>
#import "../../src/extension_diagnostics.h"
static BOOL Until(double seconds, BOOL (^ready)(void)) {
    NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:seconds];
    while (!ready() && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:.01]];
    return ready();
}
static id Eval(WKWebView *web,NSString *script) {
    if (!web) return nil;
    __block BOOL done=NO; __block id result;
    [web evaluateJavaScript:script completionHandler:^(id value,NSError *error) { result=value; done=YES; }];
    return Until(8,^BOOL{return done;}) ? result : nil;
}
static id AsyncEval(WKWebView *web,NSString *script) {
    if (!web) return nil;
    __block BOOL done=NO; __block id result;
    [web callAsyncJavaScript:script arguments:@{} inFrame:nil inContentWorld:WKContentWorld.pageWorld completionHandler:^(id value,NSError *error) { result=value; done=YES; }];
    return Until(10,^BOOL{return done;}) ? result : nil;
}
static void Reply(void *token,void *result,void *code,void *message) {
    NSMutableDictionary *state=(__bridge NSMutableDictionary *)token;
    state[@"count"]=@([state[@"count"] integerValue]+1); state[@"result"]=(__bridge id)result ?: NSNull.null; state[@"error"]=(__bridge id)message ?: NSNull.null;
}
static NSMutableDictionary *Request(BREManager *manager,NSString *method,NSDictionary *params) {
    NSMutableDictionary *state=[@{@"count":@0} mutableCopy];
    broder_extensions_request((__bridge void *)manager,(__bridge void *)method,(__bridge void *)params,(__bridge void *)state,Reply);
    Until(15,^BOOL{return [state[@"count"] integerValue]>0;}); return state;
}
@interface FixtureWeb : WKWebView
@property(copy) NSURL *fixtureURL;
@end
@implementation FixtureWeb
- (NSURL *)URL { return self.fixtureURL; }
- (BOOL)isLoading { return NO; }
@end
static NSString *LastIdentifier; static int LastOperation=-1;
// Stands in for the browser opening a window: set while a test expects one.
static NSWindow *(^OpenWindow)(NSURL *);
static void *Navigate(int operation,void *window,void *identifier,void *url) {
    LastOperation=operation; LastIdentifier=(__bridge NSString *)identifier;
    if (operation==7 && OpenWindow) return (__bridge void *)OpenWindow((__bridge NSURL *)url);
    return identifier ?: window;
}
static NSUInteger Checks,Failures;
static void Check(BOOL pass,NSString *name) { Checks++; if (!pass) { Failures++; fprintf(stderr,"FAIL %s\n",name.UTF8String); } else fprintf(stdout,"PASS %s\n",name.UTF8String); }
static NSArray *Snapshot(NSWindow *native,WKWebView *web,NSString *url,id selected,BOOL focused) {
    return @[@{@"id":@"window",@"native":native,@"selected":selected ?: NSNull.null,@"focused":@(focused),@"tabs":@[@{@"id":@"tab",@"web":web ?: (id)NSNull.null,@"url":url,@"title":@"Fixture"}]}];
}
// The window as the browser reports it while an internal page is selected in
// front of the website tab: a second tab with no page, address or title.
static NSArray *SnapshotBehindInternal(NSWindow *native,WKWebView *web,NSString *url) {
    return @[@{@"id":@"window",@"native":native,@"selected":@"internal",@"focused":@YES,@"tabs":@[@{@"id":@"tab",@"web":web ?: (id)NSNull.null,@"url":url,@"title":@"Fixture"},@{@"id":@"internal"}]}];
}
static BOOL Concealed(BREManager *manager,NSString *identifier) {
    BRETab *tab=manager.tabs[identifier];
    return tab && ![manager liveTab:tab] && ![tab webViewForWebExtensionContext:nil] && ![tab urlForWebExtensionContext:nil] && ![tab titleForWebExtensionContext:nil].length;
}
static void Sync(BREManager *manager,NSArray *snapshot) { broder_extensions_sync((__bridge void *)manager,(__bridge void *)snapshot); }
static NSMenuItem *FindMenuItem(NSMenu *menu, NSString *title) {
    for (NSMenuItem *item in menu.itemArray) {
        if ([item.title isEqual:title]) return item;
        NSMenuItem *nested=FindMenuItem(item.submenu,title); if (nested) return nested;
    }
    return nil;
}
static WKWebView *FindWebView(NSView *view) {
    if ([view isKindOfClass:WKWebView.class]) return (WKWebView *)view;
    for (NSView *child in view.subviews) { WKWebView *web=FindWebView(child); if (web) return web; }
    return nil;
}
static BOOL SimulatedPopupFocus;
@interface FixtureManager : BREManager @end
@implementation FixtureManager
- (BOOL)popupOwnsFocus { return SimulatedPopupFocus || [super popupOwnsFocus]; }
@end
// Model the native popover's shown state during a key-window handoff without
// opening a desktop window. Its contents remain the actual WebKit action view.
@interface FixtureShownPopover : NSPopover @end
@implementation FixtureShownPopover
- (BOOL)isShown { return YES; }
@end
static void TestDiagnostics(NSURL *profile) {
    NSURL *root=[profile URLByAppendingPathComponent:@"diagnostic-fixture" isDirectory:YES];
    BRExtensionDiagnostics *journal=[[BRExtensionDiagnostics alloc] initWithDirectoryURL:root];
    NSString *identifier=@"cccccccccccccccccccccccccccccccc";
    Check(![journal pathForExtension:@"../escaped"] && ![journal pathForExtension:@"https://example.test"],@"diagnostic paths reject arbitrary identifiers and traversal");
    [journal recordExtension:identifier event:@"fixture.error" message:@"https://example.test/path?token=query-secret#fragment Bearer bearer-secret password=password-secret person@example.test"];
    NSString *path=[journal pathForExtension:identifier];
    NSString *text=[NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:nil];
    NSDictionary *line=[NSJSONSerialization JSONObjectWithData:[text dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil];
    Check([line[@"event"] isEqual:@"fixture.error"] && [text containsString:@"redacted"] && ![text containsString:@"query-secret"] && ![text containsString:@"bearer-secret"] && ![text containsString:@"password-secret"] && ![text containsString:@"person@example.test"],@"persistent diagnostic records redact query credentials bearer tokens and email");
    struct stat info; stat(path.fileSystemRepresentation,&info);
    Check((info.st_mode & 0777)==0600,@"diagnostic file has private permissions");
    NSString *worstCase=[[@"z" stringByPaddingToLength:8000 withString:@"z" startingAtIndex:0] stringByAppendingString:@"@invalid :// password=redact-this"];
    NSDate *scrubStart=NSDate.date;
    [journal recordExtension:identifier event:@"fixture.long-input" message:worstCase];
    Check(-scrubStart.timeIntervalSinceNow<3,@"bounded diagnostic scrub handles long malformed address and URL text promptly");
    NSMutableData *nearLimit=[NSMutableData dataWithLength:2*1024*1024-1];
    [nearLimit writeToFile:path atomically:NO];
    [journal recordExtension:identifier event:@"fixture.rotation" message:@"Record crosses the bounded journal threshold."];
    NSString *previous=[path stringByAppendingString:@".1"];
    struct stat current,old;
    Check(!stat(path.fileSystemRepresentation,&current) && !stat(previous.fileSystemRepresentation,&old) && current.st_size<=2*1024*1024 && old.st_size<=2*1024*1024,@"diagnostic rotation bounds current and previous journal files");
    NSString *linkedID=@"dddddddddddddddddddddddddddddddd";
    NSURL *linked=[root URLByAppendingPathComponent:[@"Logs/" stringByAppendingFormat:@"%@.jsonl",linkedID]];
    link(path.fileSystemRepresentation,linked.fileSystemRepresentation);
    Check(![journal pathForExtension:linkedID],@"diagnostic writer rejects hard-linked files");
    unlink(linked.fileSystemRepresentation);
    symlink(path.fileSystemRepresentation,linked.fileSystemRepresentation);
    Check(![journal pathForExtension:linkedID],@"diagnostic writer rejects symlink destinations");
    [journal close];
    journal=[[BRExtensionDiagnostics alloc] initWithDirectoryURL:root];
    Check([[journal pathForExtension:identifier] isEqual:path] && [NSFileManager.defaultManager fileExistsAtPath:previous],@"diagnostic history remains available after logger restart");
    NSURL *broken=[root URLByAppendingPathComponent:@"broken-worker" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:broken withIntermediateDirectories:YES attributes:nil error:nil];
    NSDictionary *manifest=@{@"manifest_version":@3,@"name":@"Original missing worker fixture",@"version":@"1",@"background":@{@"service_worker":@"missing-worker.js"}};
    [[NSJSONSerialization dataWithJSONObject:manifest options:0 error:nil] writeToURL:[broken URLByAppendingPathComponent:@"manifest.json"] atomically:YES];
    __block BOOL parsed=NO; __block WKWebExtension *extension;
    [WKWebExtension extensionWithResourceBaseURL:broken completionHandler:^(WKWebExtension *value,NSError *error){extension=value;parsed=YES;}];
    Until(10,^BOOL{return parsed;});
    WKWebExtensionContext *context=extension ? [WKWebExtensionContext contextForExtension:extension] : nil;
    context.uniqueIdentifier=@"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee";
    [journal observeContext:context];
    WKWebExtensionControllerConfiguration *configuration=WKWebExtensionControllerConfiguration.nonPersistentConfiguration;
    configuration.defaultWebsiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    WKWebExtensionController *controller=[[WKWebExtensionController alloc] initWithConfiguration:configuration];
    NSError *loadError;
    if (context) [controller loadExtensionContext:context error:&loadError];
    __block BOOL finished=NO;
    [context loadBackgroundContentWithCompletionHandler:^(NSError *error){finished=YES;}];
    Until(10,^BOOL{return finished && context.errors.count>0;});
    NSString *errorText=[NSString stringWithContentsOfFile:[journal pathForExtension:context.uniqueIdentifier] encoding:NSUTF8StringEncoding error:nil];
    Check(context.errors.count>0 && [errorText containsString:@"runtime.error"],@"actual WebKit missing-worker runtime error persists in extension diagnostics");
    if (context.loaded) [controller unloadExtensionContext:context error:nil];
    [journal forgetContext:context];
    [journal close];
}
static WKWebView *LifecycleView(BREEntry *entry) {
    if (!entry.context.loaded) return nil;
    WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,400,300) configuration:entry.context.webViewConfiguration];
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:@"popup.html" relativeToURL:entry.context.baseURL]]];
    Until(10,^BOOL{return [Eval(web,@"typeof browser") isEqual:@"object"];});
    return web;
}
static BOOL SeedCookie(WKWebsiteDataStore *store, NSString *domain, NSString *name, NSString *value) {
    NSHTTPCookie *cookie=[NSHTTPCookie cookieWithProperties:@{NSHTTPCookieDomain:domain,NSHTTPCookiePath:@"/",NSHTTPCookieName:name,NSHTTPCookieValue:value,NSHTTPCookieSecure:@"TRUE",@"HttpOnly":@"TRUE"}];
    if (!cookie) return NO;
    __block BOOL done=NO;
    [store.httpCookieStore setCookie:cookie completionHandler:^{done=YES;}];
    return Until(5,^BOOL{return done;});
}
// An extension installed before Broder used Chromium's scheme has no scheme in
// its saved review. It keeps the address its stored data was written under.
static void TestSavedAddress(NSURL *profile, NSURL *fixture) { @autoreleasepool {
    NSString *identifier=@"cccccccccccccccccccccccccccccccc";
    NSURL *root=[profile URLByAppendingPathComponent:@"saved-address" isDirectory:YES];
    NSURL *extensions=[root URLByAppendingPathComponent:@"Extensions" isDirectory:YES];
    NSURL *packages=[extensions URLByAppendingPathComponent:@"Packages" isDirectory:YES];
    [NSFileManager.defaultManager createDirectoryAtURL:packages withIntermediateDirectories:YES attributes:nil error:nil];
    [NSFileManager.defaultManager copyItemAtURL:fixture toURL:[packages URLByAppendingPathComponent:identifier isDirectory:YES] error:nil];
    NSDictionary *metadata=@{@"name":@"Original earlier install",@"permissions":@[@"storage"],@"origins":@[@"http://127.0.0.1/*"],@"warnings":@[@"The requested identity API is not supported by Broder.",@"Original warning"]};
    NSDictionary *registry=@{@"version":@1,@"controller":NSUUID.UUID.UUIDString,@"items":@[@{@"id":identifier,@"enabled":@YES,@"metadata":metadata}]};
    NSURL *registryURL=[extensions URLByAppendingPathComponent:@"registry.json"];
    [[NSJSONSerialization dataWithJSONObject:registry options:0 error:nil] writeToURL:registryURL atomically:YES];
    void *handle=broder_extensions_create((__bridge void *)root,(__bridge void *)WKWebsiteDataStore.nonPersistentDataStore,NULL,Navigate);
    BREManager *manager=(__bridge BREManager *)handle; BREEntry *entry=manager.entries[identifier];
    Check(manager && Until(10,^BOOL{return entry.context.loaded;}) && [entry.context.baseURL.absoluteString isEqual:[NSString stringWithFormat:@"webkit-extension://%@/",identifier]],@"extension installed before the Chromium scheme keeps its WebKit address");
    Check([entry.metadata[@"warnings"] containsObject:@"Original warning"] && ![entry.metadata[@"warnings"] containsObject:@"The requested identity API is not supported by Broder."],@"saved review drops only the warnings about APIs Broder now answers");
    NSError *saveError=nil; [manager save:&saveError];
    NSDictionary *saved=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:registryURL] options:0 error:nil];
    Check(!saveError && !saved[@"items"][0][@"metadata"][@"scheme"],@"saving an earlier install does not move it to another address");
    broder_extensions_destroy(handle);
}}
static void TestHostGrantRestoration(NSURL *profile, NSURL *fixture) {
    NSString *identifier=@"dddddddddddddddddddddddddddddddd";
    NSArray *invalidGrants=@[@[@"http://127.0.0.1/*",@"https://user@bad.test/*"],@[@"file:///*"],@[@"<all_urls>"],@[@"https://not-requested.test/*"]];
    for (NSUInteger index=0; index<invalidGrants.count; index++) { @autoreleasepool {
        NSURL *root=[profile URLByAppendingPathComponent:[NSString stringWithFormat:@"pattern-restore-%lu",(unsigned long)index] isDirectory:YES];
        NSURL *extensions=[root URLByAppendingPathComponent:@"Extensions" isDirectory:YES];
        NSURL *packages=[extensions URLByAppendingPathComponent:@"Packages" isDirectory:YES];
        [NSFileManager.defaultManager createDirectoryAtURL:packages withIntermediateDirectories:YES attributes:nil error:nil];
        NSURL *installed=[packages URLByAppendingPathComponent:identifier isDirectory:YES];
        [NSFileManager.defaultManager copyItemAtURL:fixture toURL:installed error:nil];
        NSDictionary *metadata=@{@"name":@"Original invalid grants fixture",@"permissions":@[],@"origins":invalidGrants[index],@"warnings":@[]};
        NSDictionary *record=@{@"id":identifier,@"enabled":@YES,@"metadata":metadata};
        NSDictionary *registry=@{@"version":@1,@"controller":NSUUID.UUID.UUIDString,@"items":@[record]};
        [[NSJSONSerialization dataWithJSONObject:registry options:0 error:nil] writeToURL:[extensions URLByAppendingPathComponent:@"registry.json"] atomically:YES];
        WKWebsiteDataStore *store=WKWebsiteDataStore.nonPersistentDataStore;
        void *handle=broder_extensions_create((__bridge void *)root,(__bridge void *)store,NULL,Navigate);
        BREManager *manager=(__bridge BREManager *)handle;
        Check(manager && Until(10,^BOOL{return manager.entries[identifier].failure.length>0;}) && !manager.entries[identifier].context && !manager.controller.extensionContexts.count && [NSFileManager.defaultManager fileExistsAtPath:installed.path],@"invalid, excluded or undeclared saved patterns refuse the entire context and preserve the package");
        NSString *log=[NSString stringWithContentsOfFile:[manager.diagnostics pathForExtension:identifier] encoding:NSUTF8StringEncoding error:nil];
        Check([log containsString:@"permissions.invalid"],@"saved pattern failure is explicit in extension diagnostics");
        // The same invalid grant must also fail before a review token is issued.
        NSURL *candidate=[manager.staging URLByAppendingPathComponent:@"invalid-review" isDirectory:YES];
        [NSFileManager.defaultManager copyItemAtURL:fixture toURL:candidate error:nil];
        __block BOOL completed=NO; __block NSError *failure=nil;
        [manager acceptDirectory:candidate identifier:@"eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" metadata:@{@"permissions":@[],@"grantableHostPermissions":invalidGrants[index],@"warnings":@[]} completion:^(NSError *error){failure=error;completed=YES;}];
        Check(Until(10,^BOOL{return completed;}) && failure && !manager.pending && ![NSFileManager.defaultManager fileExistsAtPath:candidate.path],@"preparation rejects the same invalid grants without publishing a partial review");
        broder_extensions_destroy(handle);
    }}
}
static void TestCookies(BREManager *manager, BREEntry *entry, WKWebView *view, WKWebsiteDataStore *store) {
    WKWebsiteDataStore *privateStore=WKWebsiteDataStore.nonPersistentDataStore;
    Check(SeedCookie(store,@"cookies.example.test",@"native-cookie",@"regular-sentinel") && SeedCookie(store,@"blocked.example.test",@"blocked-cookie",@"blocked-sentinel") && SeedCookie(privateStore,@"cookies.example.test",@"native-cookie",@"private-sentinel") && SeedCookie(privateStore,@"cookies.example.test",@"private-only-cookie",@"private-only-sentinel"),@"cookie regression seeds only disposable regular and private stores");
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,400,300) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; window.releasedWhenClosed=NO;
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new]; configuration.websiteDataStore=privateStore;
    WKWebView *privateWeb=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,400,300) configuration:configuration]; window.contentView=privateWeb;
    Sync(manager,Snapshot(window,privateWeb,@"https://cookies.example.test/",@"tab",YES));
    Check(Concealed(manager,@"tab") && !entry.context.hasAccessToPrivateData,@"cookie permission does not expose a private tab or grant private data access");
    WKWebViewConfiguration *regularConfiguration=[WKWebViewConfiguration new]; regularConfiguration.websiteDataStore=store; regularConfiguration.webExtensionController=manager.controller;
    FixtureWeb *regularWeb=[[FixtureWeb alloc] initWithFrame:privateWeb.frame configuration:regularConfiguration]; regularWeb.fixtureURL=[NSURL URLWithString:@"https://cookies.example.test/"];
    Sync(manager,Snapshot(window,regularWeb,regularWeb.URL.absoluteString,@"tab",YES));
    NSDictionary *result=AsyncEval(view,@"return await browser.runtime.sendMessage('regression-cookies');");
    Check([entry.context hasPermission:WKWebExtensionPermissionCookies] && [result[@"available"] boolValue],@"reviewed cookies permission exposes the native API in the worker");
    Check([AsyncEval(view,@"const cookie=await browser.cookies.get({url:'https://cookies.example.test/',name:'native-cookie'});return cookie?.value==='regular-sentinel';") boolValue],@"extension page cookie reads use the same permitted regular store as the worker");
    Check([result[@"nativeRead"] boolValue] && [result[@"callbackRead"] boolValue],@"worker promise and callback cookie reads use the regular store including Secure and HttpOnly cookies");
    Check([result[@"crud"] boolValue],@"worker cookie set get getAll and remove round trip");
    Check([result[@"blockedRead"] boolValue] && [result[@"blockedWrite"] boolValue] && [result[@"blockedRemove"] boolValue] && [result[@"filtered"] boolValue],@"cookie operations and enumeration enforce reviewed website permissions");
    Check([result[@"privateHidden"] boolValue] && [result[@"invalidStoreDenied"] boolValue],@"private cookie values and stores remain inaccessible even for a permitted website");
    if (NSProcessInfo.processInfo.environment[@"BRODER_TEST_COOKIE_EVENTS"]) {
        __block NSArray *events;
        Check(Until(5,^BOOL{events=AsyncEval(view,@"return await browser.runtime.sendMessage('regression-cookie-events');");return [events containsObject:@{@"removed":@NO}] && [events containsObject:@{@"removed":@YES}];}),@"worker receives native cookie changeInfo for writes and removal");
        fprintf(stdout,"cookie event payload flags: %s\n",events.description.UTF8String);
    }
    if (!result || [[result allValues] containsObject:@NO]) fprintf(stderr,"cookie regression flags: %s\n",result.description.UTF8String);
    Sync(manager,@[]); window.contentView=[NSView new]; [window close];
}
static void TestPersistentLifecycle(NSURL *profile, NSURL *fixture) {
    NSUUID *storeIdentifier=NSUUID.UUID;
    @autoreleasepool {
        WKWebsiteDataStore *store=[WKWebsiteDataStore dataStoreForIdentifier:storeIdentifier];
        NSURL *directory=[profile URLByAppendingPathComponent:@"persistent-lifecycle" isDirectory:YES];
        void *handle=broder_extensions_create((__bridge void *)directory,(__bridge void *)store,NULL,Navigate);
        BREManager *manager=(__bridge BREManager *)handle;
        NSDictionary *ownedStores=@{@"controller":manager.storageID.UUIDString,@"website":storeIdentifier.UUIDString};
        [[NSJSONSerialization dataWithJSONObject:ownedStores options:0 error:nil] writeToURL:[profile URLByAppendingPathComponent:@"lifecycle-cleanup.json"] atomically:YES];
        Check(manager.controller.configuration.persistent && store.persistent,@"lifecycle regression uses unique persistent controller and website store");
        // WebKit treats loads during its initial controller startup window as
        // restoration. A user-reviewed new install occurs after that window.
        Until(6,^BOOL{return NO;});
        NSString *identifier=@"ffffffffffffffffffffffffffffffff";
        NSURL *candidate=[manager.staging URLByAppendingPathComponent:@"lifecycle-fixture" isDirectory:YES];
        [NSFileManager.defaultManager copyItemAtURL:fixture toURL:candidate error:nil];
        __block BOOL prepared=NO; __block NSError *error;
        [manager acceptDirectory:candidate identifier:identifier metadata:@{@"permissions":@[@"storage",@"tabs",@"activeTab",@"cookies",@"contextMenus",@"sidePanel",@"declarativeNetRequest"],@"grantableHostPermissions":@[@"http://127.0.0.1/*",@"https://cookies.example.test/*"],@"warnings":@[]} completion:^(NSError *failure){error=failure;prepared=YES;}];
        Until(15,^BOOL{return prepared;});
        Check(!error && Request(manager,@"extensions.install",@{@"token":manager.pending[@"token"] ?: @""})[@"error"]==NSNull.null,@"persistent lifecycle fixture installs through review path");
        __block NSDictionary *state;
        @autoreleasepool {
        WKWebView *view=LifecycleView(manager.entries[identifier]);
        Check(Until(8,^BOOL{state=AsyncEval(view,@"return await browser.runtime.sendMessage('regression-lifecycle');");return [state[@"installCount"] intValue]==1;}) && [state[@"installReasons"] isEqual:@[@"install"]],@"first installation emits exactly one real runtime.onInstalled install event");
        if ([state[@"installCount"] intValue]!=1) fprintf(stderr,"initial lifecycle state: %s\n",state.description.UTF8String);
        if (!NSProcessInfo.processInfo.environment[@"BRODER_TEST_STORAGE_QUOTA"]) TestCookies(manager,manager.entries[identifier],view,store);
        AsyncEval(view,@"await browser.storage.local.set({lifecycleSentinel:'preserve-on-enable-and-restart'}); return true;");
        WKWebExtensionContext *quotaContext=manager.entries[identifier].context;
        Check(![quotaContext hasPermission:WKWebExtensionPermissionUnlimitedStorage],@"storage permission alone keeps the native quota");
        Check(Request(manager,@"extensions.setStorageQuotaUnlimited",@{@"id":identifier,@"enabled":@YES})[@"error"]!=NSNull.null && ![quotaContext hasPermission:WKWebExtensionPermissionUnlimitedStorage],@"retired quota endpoint cannot grant unlimited storage");
        NSDictionary *bounded=AsyncEval(view,@"try { await browser.storage.local.set({quotaTooLarge:'x'.repeat(browser.storage.local.QUOTA_BYTES+1)}); return {rejected:false}; } catch(e) {const data=await browser.storage.local.get(['quotaTooLarge','lifecycleSentinel']);return {rejected:true,absent:!('quotaTooLarge' in data),sentinel:data.lifecycleSentinel};}");
        Check([bounded[@"rejected"] boolValue] && [bounded[@"absent"] boolValue] && [bounded[@"sentinel"] isEqual:@"preserve-on-enable-and-restart"],@"native quota rejects oversized writes without changing existing stored values");
        if (NSProcessInfo.processInfo.environment[@"BRODER_TEST_STORAGE_QUOTA"]) {
            NSString *probe=[NSString stringWithContentsOfURL:[fixture URLByAppendingPathComponent:@"storage-quota-regressions.js"] encoding:NSUTF8StringEncoding error:nil];
            NSArray *results=probe ? AsyncEval(view,probe) : nil;
            Check([results isKindOfClass:NSArray.class] && results.count>=6,@"strict storage quota probe completes all cases");
            for (NSDictionary *result in results) {
                Check([result[@"pass"] boolValue],result[@"name"]);
                if (![result[@"pass"] boolValue]) fprintf(stderr,"  %s\n",[result[@"detail"] description].UTF8String);
            }
        }
        // Emulate the retired release's grant before migrating its registry.
        [quotaContext setPermissionStatus:WKWebExtensionContextPermissionStatusGrantedExplicitly forPermission:WKWebExtensionPermissionUnlimitedStorage];
        Check([quotaContext hasPermission:WKWebExtensionPermissionUnlimitedStorage],@"migration fixture begins with the legacy permission grant");
        [view stopLoading]; view=nil;
        }
        NSDictionary *disabled=Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@NO});
        NSDictionary *enabled=Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@YES});
        NSDictionary *pending=[Request(manager,@"extensions.get",@{})[@"result"][@"items"] firstObject];
        Check(disabled[@"error"]==NSNull.null && enabled[@"error"]==NSNull.null && [pending[@"restartRequired"] boolValue] && ![pending[@"active"] boolValue] && !manager.entries[identifier].context.loaded && manager.controller.extensionContexts.count==0,@"re-enable stays unloaded until restart so WebKit cannot redispatch installation");
        NSDictionary *cancelled=Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@NO});
        pending=[Request(manager,@"extensions.get",@{})[@"result"][@"items"] firstObject];
        Check(cancelled[@"error"]==NSNull.null && ![pending[@"restartRequired"] boolValue] && !manager.entries[identifier].enabled && !manager.entries[identifier].context.loaded,@"disabling a pending re-enable cancels restart activation without loading code");
        Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@YES});
        manager.controllerCreatedAt=NSProcessInfo.processInfo.systemUptime-5;
        manager.entries[identifier].restartRequired=NO;
        manager.entries[identifier].failure=@"";
        __block BOOL expiredFinished=NO; __block NSError *expiredError;
        [manager loadEntry:manager.entries[identifier] startupResume:YES completion:^(NSError *failure){expiredError=failure;expiredFinished=YES;}];
        Check(Until(15,^BOOL{return expiredFinished;}) && expiredError && manager.entries[identifier].restartRequired && manager.entries[identifier].failure.length && !manager.entries[identifier].context.loaded && manager.controller.extensionContexts.count==0,@"expired startup restoration refuses to load code and requires restart before another install event");
        NSURL *registryURL=[manager.directory URLByAppendingPathComponent:@"registry.json"];
        broder_extensions_destroy(handle); manager=nil;
        NSMutableDictionary *legacy=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:registryURL] options:NSJSONReadingMutableContainers error:nil];
        legacy[@"items"][0][@"storageQuotaUnlimited"]=@YES;
        [[NSJSONSerialization dataWithJSONObject:legacy options:0 error:nil] writeToURL:registryURL atomically:YES];
        handle=broder_extensions_create((__bridge void *)directory,(__bridge void *)store,NULL,Navigate); manager=(__bridge BREManager *)handle;
        Until(15,^BOOL{return manager.entries[identifier].context.loaded;});
        @autoreleasepool {
        WKWebView *view=LifecycleView(manager.entries[identifier]);
        Until(.25,^BOOL{return NO;});
        NSDictionary *migrated=[NSJSONSerialization JSONObjectWithData:[NSData dataWithContentsOfURL:registryURL] options:0 error:nil];
        Check(manager.entries[identifier].context.loaded && ![manager.entries[identifier].context hasPermission:WKWebExtensionPermissionUnlimitedStorage] && !migrated[@"items"][0][@"storageQuotaUnlimited"],@"migration removes the legacy quota override and revokes its grant without removing the extension");
        state=AsyncEval(view,@"return await browser.runtime.sendMessage('regression-lifecycle');");
        Check([state[@"installCount"] intValue]==1 && [state[@"installReasons"] isEqual:@[@"install"]] && [state[@"lifecycleSentinel"] isEqual:@"preserve-on-enable-and-restart"],@"fresh controller preserves storage and install count after deferred enable and refused expired restoration");
        [view stopLoading]; view=nil;
        }
        NSDictionary *cleanup=Request(manager,@"extensions.remove",@{@"id":identifier});
        if (cleanup[@"error"]!=NSNull.null) fprintf(stderr,"lifecycle extension cleanup: %s\n",[cleanup[@"error"] description].UTF8String);
        Check(cleanup[@"error"]==NSNull.null,@"persistent lifecycle fixture removes extension data before cleanup");
        broder_extensions_destroy(handle); manager=nil; store=nil;
    }
    __block BOOL removed=NO; __block NSError *removalError;
    [WKWebsiteDataStore removeDataStoreForIdentifier:storeIdentifier completionHandler:^(NSError *error){removalError=error;removed=YES;}];
    Check(Until(15,^BOOL{return removed;}) && !removalError,@"unique persistent lifecycle website store is removed after regression");
    if (removalError) fprintf(stderr,"lifecycle store cleanup %s: %s\n",storeIdentifier.UUIDString.UTF8String,removalError.description.UTF8String);
}
int main(int argc,const char *argv[]) { @autoreleasepool {
    setvbuf(stdout,NULL,_IOLBF,0);
    if (argc!=4) return 2;
    [NSApplication sharedApplication];
    NSURL *profile=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES];
    NSURL *fixture=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[2]] isDirectory:YES];
    if (NSProcessInfo.processInfo.environment[@"BRODER_TEST_STORAGE_QUOTA"] || NSProcessInfo.processInfo.environment[@"BRODER_TEST_COOKIE_EVENTS"]) {
        TestPersistentLifecycle(profile,fixture);
        fprintf(stdout,"%lu checks, %lu failures\n",(unsigned long)Checks,(unsigned long)Failures);
        return Failures ? 1 : 0;
    }
    NSString *page=[NSString stringWithUTF8String:argv[3]];
    WKWebsiteDataStore *store=WKWebsiteDataStore.nonPersistentDataStore;
    void *handle=broder_extensions_create((__bridge void *)profile,(__bridge void *)store,NULL,Navigate);
    BREManager *manager=(__bridge BREManager *)handle;
    Check(manager && manager.controller && !manager.controller.configuration.persistent,@"isolated runtime creates with nonpersistent fixture store");
    if (!manager) return 1;
    object_setClass(manager,FixtureManager.class);
    Check([Request(manager,@"extensions.get",@{})[@"result"][@"items"] count]==0,@"empty registry");
    Check(Request(manager,@"extensions.prepare",@{@"source":@"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"})[@"error"]!=NSNull.null,@"no privileged page prepare operation");
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,640,480) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; window.releasedWhenClosed=NO;
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new]; configuration.websiteDataStore=store; configuration.webExtensionController=manager.controller;
    WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,640,480) configuration:configuration]; window.contentView=web;
    Sync(manager,Snapshot(window,nil,@"",@"tab",YES)); BRETab *stable=manager.tabs[@"tab"];
    __block NSError *operationError;
    [stable activateForWebExtensionContext:nil completionHandler:^(NSError *error){operationError=error;}];
    Check(!operationError && LastOperation==2 && [LastIdentifier isEqual:@"tab"],@"blank tab callback uses stable identity");
    [stable loadURL:[NSURL URLWithString:@"file:///secret"] forWebExtensionContext:nil completionHandler:^(NSError *error){operationError=error;}]; Check(operationError!=nil,@"file navigation rejected by adapter");
    Sync(manager,Snapshot(window,web,page,@"tab",YES)); Check(manager.tabs[@"tab"]==stable,@"allocated view preserves adapter identity");
    Sync(manager,Snapshot(window,web,@"broder://settings/",@"tab",YES)); Check(Concealed(manager,@"tab") && manager.tabs[@"tab"]==stable,@"internal URL in a malformed root snapshot leaves a tab without page, address or title");
    WKWebViewConfiguration *privateConfiguration=[WKWebViewConfiguration new]; privateConfiguration.websiteDataStore=WKWebsiteDataStore.nonPersistentDataStore;
    WKWebView *privateWeb=[[WKWebView alloc] initWithFrame:web.frame configuration:privateConfiguration];
    Sync(manager,Snapshot(window,privateWeb,page,@"tab",YES)); Check(Concealed(manager,@"tab"),@"controller-free private view is never handed to an extension");
    Sync(manager,SnapshotBehindInternal(window,web,page)); BREWindow *adapter=manager.orderedWindows.firstObject;
    // WebKit drops every tab of a window whose active tab is not among its tabs.
    Check(adapter.tabs.count==2 && [adapter.tabs containsObject:adapter.active] && Concealed(manager,@"internal") && [manager liveTab:manager.tabs[@"tab"]],@"internal selected tab stays in the window's tab list as an empty tab");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    BREToolbar *toolbar=CFBridgingRelease(broder_extensions_toolbar(handle,(__bridge void *)window));
    [window.contentView addSubview:toolbar];
    Check([toolbar desiredWidth]==36 && !toolbar.canInstall,@"empty toolbar keeps one management action");
    NSGlassEffectView *glass=toolbar.glass;
    Check(glass && glass.cornerRadius==15 && glass.effectIsInteractive && NSEqualSizes(glass.frame.size,NSMakeSize(30,30)) && NSMinY(glass.frame)==5 && !toolbar.more.bordered,@"shared glass matches the tab's 30-point height and five-point top inset");
    FixtureWeb *storeWeb=[[FixtureWeb alloc] initWithFrame:web.frame configuration:configuration];
    NSString *storeURL=@"https://chromewebstore.google.com/detail/fixture/abcdefghijklmnopabcdefghijklmnop";
    storeWeb.fixtureURL=[NSURL URLWithString:storeURL]; Sync(manager,Snapshot(window,storeWeb,storeURL,@"tab",YES));
    toolbar.frame=NSMakeRect(0,0,[toolbar desiredWidth],40);
    Check(toolbar.canInstall && [toolbar desiredWidth]==160,@"trusted committed CWS listing exposes native Add to Broder");
    Check(toolbar.add.superview==glass.contentView && toolbar.more.superview==glass.contentView && NSMidY(toolbar.add.frame)==NSMidY(toolbar.more.frame) && NSMaxX(toolbar.add.frame)<NSMinX(toolbar.more.frame) && NSWidth(glass.frame)==154,@"store install and management buttons share one fitted capsule without overlap");
    NSString *searchURL=@"https://chromewebstore.google.com/search/mymind";
    storeWeb.fixtureURL=[NSURL URLWithString:searchURL]; Sync(manager,Snapshot(window,storeWeb,searchURL,@"tab",YES)); [toolbar refresh];
    Check(!toolbar.canInstall && toolbar.add.hidden,@"CWS search page does not offer installation without an extension identity");
    NSString *mymindURL=@"https://chromewebstore.google.com/detail/mymind-%E2%80%94-an-extension-for/nmgcefdhjpjefhgcpocffdlibknajbmj?hl=en-US";
    storeWeb.fixtureURL=[NSURL URLWithString:mymindURL]; Sync(manager,Snapshot(window,storeWeb,mymindURL,@"tab",YES)); [toolbar refresh];
    Check(toolbar.canInstall && !toolbar.add.hidden && toolbar.add.enabled && [toolbar desiredWidth]==160,@"search to Unicode mymind listing reveals enabled native Add to Broder and reserves toolbar width");
    storeWeb.fixtureURL=[NSURL URLWithString:searchURL]; Sync(manager,Snapshot(window,storeWeb,searchURL,@"tab",YES)); [toolbar refresh];
    Check(!toolbar.canInstall && toolbar.add.hidden && [toolbar desiredWidth]==36,@"returning from listing to CWS search hides the install action");
    storeWeb.fixtureURL=[NSURL URLWithString:@"https://chromewebstore.google.com.evil.test/detail/fixture/abcdefghijklmnopabcdefghijklmnop"];
    Check(!toolbar.canInstall,@"lookalike store origin cannot expose install control");
    storeWeb.fixtureURL=[NSURL URLWithString:@"https://chromewebstore.google.com/detail/fixture/abcdefghijklmnopabcdefghijklmnop#bad"];
    Check(!toolbar.canInstall,@"malformed store listing cannot expose install control");
    // An install always happens with the Extensions page selected.
    Sync(manager,SnapshotBehindInternal(window,web,page));
    NSURL *candidate=[manager.staging URLByAppendingPathComponent:@"original-fixture" isDirectory:YES]; __block NSError *error;
    [NSFileManager.defaultManager copyItemAtURL:fixture toURL:candidate error:&error];
    __block BOOL prepared=NO;
    NSString *identifier=@"abcdefghijklmnopabcdefghijklmnop";
    [manager acceptDirectory:candidate identifier:identifier metadata:@{@"permissions":@[@"storage",@"tabs",@"activeTab",@"contextMenus",@"sidePanel",@"declarativeNetRequest",@"identity",@"offscreen",@"idle",@"system.display",@"notifications"],@"grantableHostPermissions":@[@"http://127.0.0.1/*"],@"warnings":@[]} completion:^(NSError *failure){ error=failure; prepared=YES; }];
    Check(Until(15,^BOOL{return prepared;}) && !error && manager.pending && manager.controller.extensionContexts.count==0,@"prepare parses without loading or granting code");
    NSString *token=manager.pending[@"token"];
    Check(Request(manager,@"extensions.install",@{@"token":@"wrong"})[@"error"]!=NSNull.null,@"stale review token rejected");
    NSDictionary *installed=Request(manager,@"extensions.install",@{@"token":token ?: @""});
    if (installed[@"error"]!=NSNull.null) fprintf(stderr,"install: %s\n",[installed[@"error"] description].UTF8String);
    BREEntry *entry=manager.entries[identifier];
    Check(installed[@"error"]==NSNull.null && [installed[@"count"] intValue]==1 && entry.context.loaded && entry.enabled && !manager.pending,@"review token installs exactly once");
    if (!entry.context.loaded) { broder_extensions_destroy(handle); return 1; }
    Check([entry.context.baseURL.absoluteString isEqual:[NSString stringWithFormat:@"chrome-extension://%@/",identifier]] && [entry.metadata[@"scheme"] isEqual:@"chrome-extension"],@"new installation is served from Chromium's extension address");
    NSURL *installedPackage=[manager.packages URLByAppendingPathComponent:identifier isDirectory:YES];
    NSString *loader=[NSString stringWithContentsOfURL:[installedPackage URLByAppendingPathComponent:@"background.js"] encoding:NSUTF8StringEncoding error:nil];
    NSArray *compatFiles=[NSFileManager.defaultManager contentsOfDirectoryAtPath:[installedPackage URLByAppendingPathComponent:@"_broder"].path error:nil];
    Check([loader hasPrefix:BRCompatLoaderMark] && [loader containsString:@"importScripts(\"/_broder/compat-"] && [loader containsString:@"\"/background.broder-original.js\""] && compatFiles.count==1 && [[NSString stringWithContentsOfURL:[installedPackage URLByAppendingPathComponent:@"background.broder-original.js"] encoding:NSUTF8StringEncoding error:nil] containsString:@"compatRegressionMessage"],@"installed worker loads the compatibility script and then the extension's own script");
    [@"stale" writeToURL:[installedPackage URLByAppendingPathComponent:@"_broder/compat-0000000000000000.js"] atomically:YES encoding:NSUTF8StringEncoding error:nil];
    NSError *repeatError=nil;
    Check(BRInstallCompat(installedPackage,&repeatError) && [[NSString stringWithContentsOfURL:[installedPackage URLByAppendingPathComponent:@"background.js"] encoding:NSUTF8StringEncoding error:nil] isEqual:loader] && [[NSFileManager.defaultManager contentsOfDirectoryAtPath:[installedPackage URLByAppendingPathComponent:@"_broder"].path error:nil] isEqual:compatFiles],@"preparing an installed package again keeps one loader and removes an outdated script");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    NSURL *registryURL=[manager.directory URLByAppendingPathComponent:@"registry.json"];
    NSData *savedRegistry=[NSData dataWithContentsOfURL:registryURL]; NSDictionary *originalMetadata=[entry.metadata copy];
    entry.metadata[@"description"]=[@"x" stringByPaddingToLength:8*1024*1024 withString:@"x" startingAtIndex:0];
    NSError *capacityError=nil;
    Check(![manager save:&capacityError] && capacityError && [[NSData dataWithContentsOfURL:registryURL] isEqual:savedRegistry],@"oversized registry rejected without replacing enabled persisted state");
    entry.metadata=[originalMetadata mutableCopy];
    NSMutableDictionary *originalEntries=[manager.entries mutableCopy];
    for (NSUInteger index=0;index<101;index++) manager.entries[[NSString stringWithFormat:@"capacity-%lu",(unsigned long)index]]=entry;
    capacityError=nil;
    Check(![manager save:&capacityError] && capacityError && [[NSData dataWithContentsOfURL:registryURL] isEqual:savedRegistry],@"registry entry limit matches reader and leaves persisted state intact");
    manager.entries=originalEntries;
    Check(!entry.context.hasAccessToPrivateData && entry.context.grantedPermissionMatchPatterns.count==1,@"only reviewed HTTP grant and no private grant");
    Check(![entry.context hasAccessToURL:[NSURL URLWithString:@"file:///secret"]] && ![entry.context hasAccessToURL:[NSURL URLWithString:@"broder://settings/"]],@"file and internal origins denied");
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:page]]];
    Check(Until(15,^BOOL{return !web.loading && web.URL!=nil;}),@"regular fixture navigation completes");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    __block NSString *probe;
    Check(Until(15,^BOOL{ probe=Eval(web,@"document.documentElement.dataset.extensionResult");return [probe isKindOfClass:NSString.class] && probe.length>0;}),@"installed content script communicates with background worker");
    NSDictionary *response=probe ? [NSJSONSerialization JSONObjectWithData:[probe dataUsingEncoding:NSUTF8StringEncoding] options:0 error:nil] : nil;
    if (![response[@"storage"] isEqual:@"stored-by-worker"] || ![response[@"internalNavigationDenied"] boolValue] || [response[@"tabs"] count]!=1) fprintf(stderr,"worker response: %s (raw %s)\n",response.description.UTF8String,probe.UTF8String);
    Check([response[@"storage"] isEqual:@"stored-by-worker"] && [response[@"internalNavigationDenied"] boolValue] && [response[@"tabs"] count]==1,@"worker storage and regular-only tabs API, from a tab that was behind an internal page at install");
    NSURL *extensionFrameURL=[NSURL URLWithString:@"popup.html" relativeToURL:entry.context.baseURL].absoluteURL;
    Check(broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)extensionFrameURL),@"loaded extension resource iframe allowed on reviewed regular website");
    Check(!broder_extensions_allows_subframe(handle,(__bridge void *)privateWeb,(__bridge void *)extensionFrameURL) && !broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)[NSURL URLWithString:@"file:///secret"]),@"extension iframe policy rejects private views and file schemes");
    Check(!broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)[NSURL URLWithString:@"webkit-extension://not-installed/popup.html"]) && !broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)[NSURL URLWithString:[extensionFrameURL.absoluteString stringByReplacingOccurrencesOfString:@"://" withString:@"://user@"]]),@"extension iframe policy rejects unknown identities and URL credentials");
    [entry.context setPermissionStatus:WKWebExtensionContextPermissionStatusDeniedExplicitly forURL:web.URL];
    Check(!broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)extensionFrameURL),@"extension iframe policy requires the current top-level website grant");
    [entry.context setPermissionStatus:WKWebExtensionContextPermissionStatusUnknown forURL:web.URL];
    Sync(manager,Snapshot(window,web,@"broder://settings/",@"tab",YES));
    Check(!broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)extensionFrameURL),@"extension iframe policy rejects internal selection even while old website remains allocated");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    toolbar.frame=NSMakeRect(0,0,[toolbar desiredWidth],40);
    [toolbar refresh]; Check(toolbar.buttons[identifier] && [toolbar desiredWidth]==70,@"installed action has native toolbar button");
    BREActionButton *actionButton=(BREActionButton *)toolbar.buttons[identifier];
    Check(toolbar.subviews.count==1 && actionButton.superview==glass.contentView && toolbar.more.superview==glass.contentView && NSEqualSizes(glass.frame.size,NSMakeSize(64,30)) && NSMidY(glass.frame)==20 && MAX(actionButton.image.size.width,actionButton.image.size.height)==20 && !actionButton.bordered,@"extension and management icons share exactly one tab-height glass capsule");
    NSPoint actionCenter=[actionButton convertPoint:NSMakePoint(NSMidX(actionButton.bounds),NSMidY(actionButton.bounds)) toView:toolbar];
    [toolbar layoutSubtreeIfNeeded];
    Check([toolbar hitTest:actionCenter]==actionButton,@"glass content preserves the extension button hit target and popup anchor");
    NSPoint menuCenter=[toolbar.more convertPoint:NSMakePoint(NSMidX(toolbar.more.bounds),NSMidY(toolbar.more.bounds)) toView:toolbar];
    Check([toolbar hitTest:menuCenter]==toolbar.more,@"shared glass keeps the management button's hit target independent");
    actionButton.enabled=NO;
    Check(glass.effectIsInteractive && toolbar.more.enabled,@"disabling an extension does not disable the shared capsule or its menu");
    toolbar.frame=NSMakeRect(0,0,36,48);
    Check(actionButton.hidden && !glass.hidden && !toolbar.more.hidden && NSMidY(glass.frame)==24 && NSWidth(glass.frame)==30 && NSMaxX(glass.frame)<=36,@"narrow toolbar moves actions into overflow and shrinks and recenters the shared capsule");
    toolbar.frame=NSMakeRect(0,0,20,40);
    Check(glass.hidden && toolbar.more.hidden && actionButton.hidden,@"insufficient room hides the capsule and all controls without clipping");
    toolbar.frame=NSMakeRect(0,0,[toolbar desiredWidth],40);
    Check(!actionButton.hidden && actionButton.enabled && !glass.hidden && NSMidY(glass.frame)==20 && NSWidth(glass.frame)==64,@"resizing restores the action and expands the same shared capsule");
    [toolbar actionClicked:toolbar.buttons[identifier]];
    Check(Until(15,^BOOL{return manager.popupAction.popupWebView!=nil;}),@"native action creates extension popup");
    WKWebView *popup=manager.popupAction.popupWebView;
    __block NSString *popupResult;
    Check(Until(12,^BOOL{popupResult=popup ? Eval(popup,@"document.documentElement.dataset.popupResult") : nil; return popupResult.length>0;}),@"popup executes extension scripts and runtime messaging");
    Check([entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]],@"initial popup presentation preserves user gesture grant");
    Check(popup && [Eval(popup,@"typeof globalThis.webkit?.messageHandlers?.broder") isEqual:@"undefined"] && !window.visible && !manager.popover.shown,@"popup has no internal bridge and never shows test desktop UI");
    SimulatedPopupFocus=YES;
    Sync(manager,Snapshot(window,web,page,@"tab",NO));
    Check(manager.popupAction && manager.focused==manager.tabs[@"tab"].window && [entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]],@"focus inside extension popup preserves parent tab and activeTab gesture");
    Eval(popup,@"document.getElementById('regression-increment').click();");
    Check(Until(8,^BOOL{return [Eval(popup,@"document.documentElement.dataset.popupClickCount") isEqual:@"1"];}) && manager.popupAction.popupWebView==popup && [AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-click-count');") intValue]==1,@"popup DOM interaction completes storage and worker round trip while owner window is unfocused");
    NSPopover *nativePopover=manager.popover;
    manager.popover=[FixtureShownPopover new];
    SimulatedPopupFocus=NO;
    Sync(manager,Snapshot(window,web,page,@"tab",NO));
    Check(manager.popupAction.popupWebView==popup && [entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]],@"shown popup survives synchronous nil-key-window focus handoff");
    SimulatedPopupFocus=YES;
    Until(.05,^BOOL{return NO;});
    Eval(popup,@"document.getElementById('regression-increment').click();");
    Check(Until(8,^BOOL{return [Eval(popup,@"document.documentElement.dataset.popupClickCount") isEqual:@"2"];}) && manager.popupAction.popupWebView==popup && [AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-click-count');") intValue]==2,@"popup becoming focused after deferred reconciliation completes real DOM storage interaction");
    [manager popoverDidClose:[NSNotification notificationWithName:NSPopoverDidCloseNotification object:[NSPopover new]]];
    Check(manager.popupAction.popupWebView==popup,@"stale close notification cannot dismiss a newer popup");
    manager.popover=nativePopover;
    SimulatedPopupFocus=NO;
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    Check([AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-menu-create');") boolValue],@"real contextMenus create and removeAll callbacks complete");
    NSMenu *tabMenu=CFBridgingRelease(broder_extensions_tab_menu(handle,(__bridge void *)@"tab"));
    NSMenuItem *command=FindMenuItem(tabMenu,@"Original context command");
    Check(command && command.action && command.target,@"native tab context menu exposes extension command");
    Check([AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-menu-update');") boolValue],@"real contextMenus update resolves");
    tabMenu=CFBridgingRelease(broder_extensions_tab_menu(handle,(__bridge void *)@"tab")); command=FindMenuItem(tabMenu,@"Updated context command");
    Check(command && !FindMenuItem(tabMenu,@"Original context command"),@"native context menu rebuild sees changed title");
    BOOL dispatched=command && [NSApp sendAction:command.action to:command.target from:command];
    __block NSDictionary *menuState;
    Check(dispatched && Until(8,^BOOL{menuState=AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-state');");return [menuState[@"menuClicks"] count]==1;}),@"native context selection delivers exactly one real extension callback");
    NSDictionary *menuEvent=[menuState[@"menuClicks"] firstObject];
    Check([menuEvent[@"id"] isEqual:@"fixture-menu"] && [menuEvent[@"tab"] isKindOfClass:NSNumber.class],@"context callback identifies selected command and regular tab");
    Check([AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-menu-remove');") boolValue],@"contextMenus removeAll resolves after selection");
    tabMenu=CFBridgingRelease(broder_extensions_tab_menu(handle,(__bridge void *)@"tab"));
    Check(!FindMenuItem(tabMenu,@"Updated context command"),@"removed extension commands disappear from native menu");
    manager.popover=[FixtureShownPopover new];
    [manager monitorPopupInteraction];
    Check(manager.popupEventMonitor && manager.popupDeactivateObserver,@"shown popup registers scoped interaction and application-deactivation observers");
    Sync(manager,Snapshot(window,web,page,@"tab",NO));
    Check(Until(2,^BOOL{return manager.popupAction==nil;}) && ![entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]] && !manager.popupEventMonitor && !manager.popupDeactivateObserver,@"unresolved key-window loss closes popup revokes activeTab and removes observers after deferred reconciliation");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
    Until(10,^BOOL{return manager.popupAction.popupWebView!=nil;});
    BRETab *formerTab=manager.tabs[@"tab"];
    Sync(manager,Snapshot(window,web,page,NSNull.null,NO)); Check(!manager.popupAction && !manager.popupTab,@"selection into internal/private context closes popup and clears gesture");
    Check(![entry.context hasActiveUserGestureInTab:formerTab] && !broder_extensions_tab_menu(handle,(__bridge void *)@"missing"),@"selection isolation clears activeTab and refuses unknown tab menus");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    NSDictionary *options=Request(manager,@"extensions.options",@{@"id":identifier});
    Check(options[@"error"]==NSNull.null && manager.options[identifier] && !manager.options[identifier].visible,@"options opens isolated hidden extension view");
    WKWebView *optionsWeb=(WKWebView *)manager.options[identifier].contentView;
    Until(10,^BOOL{return [Eval(optionsWeb,@"typeof browser") isEqual:@"object"];});
    Check([AsyncEval(optionsWeb,@"await browser.action.setPopup({popup:''}); return true;") boolValue],@"fixture switches to popup-free toolbar action");
    [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
    __block NSDictionary *actionState;
    Check(Until(8,^BOOL{actionState=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-state');");return [actionState[@"actionClicks"] count]==1;}) && !manager.popupAction,@"popup-free toolbar action invokes action.onClicked without manufacturing popup");
    Check([entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]],@"popup-free action keeps the regular tab user gesture");
    Sync(manager,Snapshot(window,web,page,@"tab",NO));
    Check(!manager.focused,@"background application snapshot has no focused regular window before native action");
    [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
    BOOL backgroundAction=Until(8,^BOOL{actionState=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-state');");return [actionState[@"actionClicks"] count]==2;});
    NSDictionary *backgroundEvent=[actionState[@"actionClicks"] lastObject];
    NSArray *activeTabs=backgroundEvent[@"activeTabs"];
    Check(backgroundAction && activeTabs.count==1 && [activeTabs.firstObject[@"url"] isEqual:page] && [activeTabs.firstObject[@"id"] isEqual:backgroundEvent[@"id"]] && manager.focused==manager.tabs[@"tab"].window,@"background native action exposes its owner active tab to lastFocusedWindow query");
    BRETab *actionTab=manager.tabs[@"tab"];
    Sync(manager,Snapshot(window,web,page,NSNull.null,NO));
    Check(!manager.focused && ![entry.context hasActiveUserGestureInTab:actionTab] && !manager.popupTab,@"private or internal selection revokes focus and gesture established by background native action");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    if (BRSidebarAvailable()) {
        AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-sidebar-arm');");
        [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
        Check(Until(12,^BOOL{return broder_extensions_sidebar(handle,(__bridge void *)window)!=NULL;}),@"real sidePanel.open presents sidebar from toolbar user gesture");
        if (!broder_extensions_sidebar(handle,(__bridge void *)window)) fprintf(stderr,"sidebar worker state: %s\n",[AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-state');") description].UTF8String);
        NSView *panel=(__bridge NSView *)broder_extensions_sidebar(handle,(__bridge void *)window);
        WKWebView *sidebarWeb=FindWebView(panel);
        Check(sidebarWeb && broder_extensions_sidebar_width(handle,(__bridge void *)window)>0,@"sidebar owns extension web view and reserves native layout width");
        Check(Until(10,^BOOL{return [Eval(sidebarWeb,@"typeof browser") isEqual:@"object"];}) && [Eval(sidebarWeb,@"typeof globalThis.webkit?.messageHandlers?.broder") isEqual:@"undefined"],@"sidebar executes extension APIs without the internal privileged bridge");
        BREPanel *ownedPanel=manager.sidebars[@"window"];
        [ownedPanel.closeButton performClick:nil];
        Check(!broder_extensions_sidebar(handle,(__bridge void *)window) && !ownedPanel.web,@"native sidebar close button releases owned extension view");
        [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
        Until(10,^BOOL{return broder_extensions_sidebar(handle,(__bridge void *)window)!=NULL;});
        Sync(manager,Snapshot(window,web,@"broder://settings/",@"tab",YES));
        Check(!broder_extensions_sidebar(handle,(__bridge void *)window) && broder_extensions_sidebar_width(handle,(__bridge void *)window)==0,@"internal navigation closes sidebar and releases reserved width");
        Sync(manager,Snapshot(window,web,page,@"tab",YES));
        [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
        Check(Until(10,^BOOL{return broder_extensions_sidebar(handle,(__bridge void *)window)!=NULL;}),@"sidebar reopens on regular tab after isolated context closes it");
        Sync(manager,Snapshot(window,privateWeb,page,@"tab",YES));
        Check(!broder_extensions_sidebar(handle,(__bridge void *)window) && manager.tabs.count==0,@"controller-free private view cannot retain sidebar attachment");
        Sync(manager,Snapshot(window,web,page,@"tab",YES));
        AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-sidebar-disarm');");
    } else {
        Check([Eval(optionsWeb,@"typeof browser.sidePanel") isEqual:@"undefined"] && ![entry.context hasPermission:@"sidePanel"],@"compiled-out sidebar API stays unavailable and receives no permission grant");
        BOOL warned=NO; for (NSString *warning in entry.metadata[@"warnings"]) warned |= [warning containsString:@"sidePanel"];
        Check(warned,@"unavailable sidebar support is stated in extension compatibility warnings");
        Check([manager showSidebar:nil context:entry.context window:manager.orderedWindows.firstObject userInteraction:YES]!=nil && !broder_extensions_sidebar(handle,(__bridge void *)window),@"unavailable sidebar presentation returns an error without creating a pane");
    }
    AsyncEval(optionsWeb,@"await browser.action.setPopup({popup:'popup.html'}); return true;");
    // Chromium APIs that extension_compat.js adds, as a store extension's worker uses them.
    NSDictionary *compat=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-compat');");
    if (![compat isKindOfClass:NSDictionary.class]) fprintf(stderr,"compat: %s errors: %s\n",[compat description].UTF8String,[[entry.context.errors valueForKey:@"localizedDescription"] description].UTF8String);
    Check([compat[@"reasons"][@"CHROME_UPDATE"] isEqual:@"chrome_update"] && [compat[@"reasons"][@"INSTALL"] isEqual:@"install"] && [compat[@"updateEvent"] isEqual:@"function"],@"worker has Chromium's install reasons and update event");
    Check([compat[@"redirect"] isEqual:[NSString stringWithFormat:@"https://%@.chromiumapp.org/oauth2",identifier]] && [@[@"active",@"idle",@"locked"] containsObject:compat[@"idle"]] && [compat[@"primaryDisplays"] intValue]==1,@"worker reads its redirect address, the idle state and the displays");
    NSString *journal=[NSString stringWithContentsOfFile:[manager.diagnostics pathForExtension:identifier] encoding:NSUTF8StringEncoding error:nil];
    Check([compat[@"notification"] isEqual:@"fixture-notice"] && [compat[@"shown"] isEqual:@[@"fixture-notice"]] && [compat[@"cleared"] boolValue] && [journal containsString:@"Original title: Original message"],@"notification is accepted, listed, cleared and kept in the extension's log");
    Check([compat[@"foreignHost"] containsString:@"host not found"],@"no native host answers but Broder's own compatibility channel");
    Check([Eval(optionsWeb,@"chrome.runtime.OnInstalledReason?.UPDATE + '/' + typeof chrome.identity?.launchWebAuthFlow + '/' + typeof chrome.offscreen?.createDocument") isEqual:@"update/function/function"],@"extension pages receive the same compatibility script as the worker");
    NSDictionary *offscreen=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-offscreen');");
    if (![offscreen isKindOfClass:NSDictionary.class] || !offscreen[@"callbackError"]) fprintf(stderr,"offscreen: %s errors: %s\n",[offscreen description].UTF8String,[[entry.context.errors valueForKey:@"localizedDescription"] description].UTF8String);
    Check(![offscreen[@"before"] boolValue] && [offscreen[@"open"] boolValue] && [offscreen[@"contexts"] count]==1 && [offscreen[@"contexts"][0][@"documentUrl"] isEqual:[entry.context.baseURL.absoluteString stringByAppendingString:@"popup.html"]] && [offscreen[@"otherContexts"] intValue]==0,@"offscreen document opens hidden and is the context getContexts reports");
    Check([offscreen[@"second"] containsString:@"Only a single offscreen document"] && [offscreen[@"foreign"] containsString:@"Invalid URL"] && [offscreen[@"closed"] boolValue] && [offscreen[@"callbackError"] containsString:@"No current offscreen document"] && !manager.offscreen.count,@"offscreen document is single, local to the extension and closes with Chromium's errors");
    Check([AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-auth-silent');") containsString:@"User interaction required"] && !manager.authFlows.count,@"silent web auth flow is refused and opens nothing");
    __block NSWindow *authWindow; __block WKWebView *authWeb; __block NSURL *authURL;
    OpenWindow=^NSWindow *(NSURL *url) {
        authURL=url; authWindow=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,400,300) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; authWindow.releasedWhenClosed=NO;
        authWeb=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,400,300) configuration:configuration]; authWindow.contentView=authWeb;
        Sync(manager,[Snapshot(window,web,page,@"tab",NO) arrayByAddingObject:@{@"id":@"auth-window",@"native":authWindow,@"selected":@"auth-tab",@"focused":@YES,@"tabs":@[@{@"id":@"auth-tab",@"web":authWeb,@"url":url.absoluteString,@"title":@"Sign in"}]}]);
        return authWindow;
    };
    AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-auth-start');");
    Check(Until(8,^BOOL{return manager.authFlows.count==1;}) && [authURL.host isEqual:@"auth.example.test"] && manager.authKeepAlive.valid && LastOperation==7,@"interactive web auth flow opens its page in a pop-up window and keeps the worker awake");
    NSURL *redirect=[NSURL URLWithString:[NSString stringWithFormat:@"https://%@.chromiumapp.org/oauth2?code=fixture-code",identifier]];
    Check(!broder_extensions_claims_navigation(handle,(__bridge void *)authWeb,(__bridge void *)[NSURL URLWithString:@"https://auth.example.test/consent"]) && !broder_extensions_claims_navigation(handle,(__bridge void *)web,(__bridge void *)redirect) && !broder_extensions_claims_navigation(handle,(__bridge void *)authWeb,(__bridge void *)[NSURL URLWithString:@"https://bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.chromiumapp.org/oauth2"]) && manager.authFlows.count==1,@"only the sign-in tab's own redirect address ends a web auth flow");
    LastOperation=-1;
    Check(broder_extensions_claims_navigation(handle,(__bridge void *)authWeb,(__bridge void *)redirect) && !manager.authFlows.count && !manager.authKeepAlive,@"redirect address is claimed instead of loaded");
    __block NSDictionary *auth;
    Check(Until(8,^BOOL{auth=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-auth-result');");return [auth isKindOfClass:NSDictionary.class];}) && [auth[@"url"] isEqual:redirect.absoluteString] && Until(5,^BOOL{return LastOperation==3 && [LastIdentifier isEqual:@"auth-tab"];}),@"extension receives the redirect address and its sign-in tab closes");
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-auth-start');");
    Until(8,^BOOL{return manager.authFlows.count==1;});
    Sync(manager,Snapshot(window,web,page,@"tab",YES));
    Check(Until(8,^BOOL{auth=AsyncEval(optionsWeb,@"return await browser.runtime.sendMessage('regression-auth-result');");return [auth isKindOfClass:NSDictionary.class];}) && [auth[@"failure"] containsString:@"did not approve"] && !manager.authFlows.count,@"closing the sign-in tab reports Chromium's cancellation through runtime.lastError");
    OpenWindow=nil;
    journal=[NSString stringWithContentsOfFile:[manager.diagnostics pathForExtension:identifier] encoding:NSUTF8StringEncoding error:nil];
    Check([journal containsString:@"\"identity\""] && ![journal containsString:@"fixture-code"],@"sign-in is journaled without its redirect address");
    id created=AsyncEval(optionsWeb,@"try { return (await browser.tabs.create({url: browser.runtime.getURL('popup.html')})) == null; } catch (error) { return String(error); }");
    Check([created isEqual:@YES] && manager.pages.count==1 && !manager.pages.firstObject.visible && Until(10,^BOOL{return [Eval((WKWebView *)manager.pages.firstObject.contentView,@"typeof browser.runtime.getManifest") isEqual:@"function"];}),@"extension's own page opens in a hidden window of its own, not in a tab");
    [manager.pages.firstObject close];
    Check(!manager.pages.count,@"closing an extension page window releases it");
    Check(Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@2})[@"error"]!=NSNull.null,@"enabled requires a real JSON boolean");
    // Two installed identities share a browser data store but never extension storage.
    NSString *secondID=@"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    NSURL *secondCandidate=[manager.staging URLByAppendingPathComponent:@"second-fixture" isDirectory:YES]; [NSFileManager.defaultManager copyItemAtURL:fixture toURL:secondCandidate error:nil]; prepared=NO;
    [manager acceptDirectory:secondCandidate identifier:secondID metadata:@{@"permissions":@[@"storage",@"tabs",@"activeTab",@"contextMenus",@"sidePanel",@"declarativeNetRequest"],@"grantableHostPermissions":@[@"http://127.0.0.1/*"],@"warnings":@[]} completion:^(NSError *failure){error=failure;prepared=YES;}];
    Until(15,^BOOL{return prepared;});
    Check(Request(manager,@"extensions.install",@{@"token":manager.pending[@"token"] ?: @""})[@"error"]==NSNull.null,@"second independent extension identity installs");
    toolbar.frame=NSMakeRect(82,0,[toolbar desiredWidth],40);
    [toolbar refresh];
    NSUInteger visibleActions=0;
    for (NSButton *button in toolbar.buttons.allValues) if (!button.hidden) visibleActions++;
    Check(visibleActions==2,@"wide header displays both loaded extension actions");
    toolbar.frame=NSMakeRect(82,0,70,40);
    visibleActions=0;
    for (NSButton *button in toolbar.buttons.allValues) if (!button.hidden) {
        visibleActions++;
        Check(NSMaxX(button.frame)<=NSMinX(toolbar.more.frame),@"visible extension action stays before the menu");
    }
    Check(visibleActions==1 && toolbar.actions.count==2 && !toolbar.more.hidden && NSMaxX(toolbar.glass.frame)<=NSWidth(toolbar.bounds) && toolbar.clipsToBounds,
        @"bounded sidebar header hides overflow while retaining every action in the extension menu source");
    toolbar.frame=NSMakeRect(82,0,[toolbar desiredWidth],40);
    Check(![entry.context hasPermission:WKWebExtensionPermissionUnlimitedStorage] && ![manager.entries[secondID].context hasPermission:WKWebExtensionPermissionUnlimitedStorage],@"independent storage permissions do not acquire unlimited quota");
    [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
    Until(10,^BOOL{return manager.popupAction.popupWebView!=nil;}); popup=manager.popupAction.popupWebView;
    Until(10,^BOOL{return [Eval(popup,@"typeof browser") isEqual:@"object"];});
    Check([AsyncEval(popup,@"await browser.storage.local.set({isolation:'first-only'}); return await browser.runtime.sendMessage('regression-isolation');") isEqual:@"first-only"],@"first popup and worker share their extension storage");
    BREEntry *second=manager.entries[secondID]; [manager performEntry:second window:manager.orderedWindows.firstObject anchor:toolbar];
    Until(10,^BOOL{return manager.popupAction.popupWebView!=nil;}); popup=manager.popupAction.popupWebView;
    Until(10,^BOOL{return [Eval(popup,@"typeof browser") isEqual:@"object"];});
    Check([AsyncEval(popup,@"await browser.storage.local.set({isolation:'second-only'}); return await browser.runtime.sendMessage('regression-isolation');") isEqual:@"second-only"],@"second popup and worker share only second extension storage");
    Check(![second.context hasPermission:WKWebExtensionPermissionCookies] && [Eval(popup,@"typeof browser.cookies") isEqual:@"undefined"] && ![AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-cookies');")[@"available"] boolValue],@"manifest cookie request without a reviewed grant stays unavailable in popup and worker");
    Check([AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-unreviewed');") containsString:@"not granted"],@"compatibility API in the manifest stays refused without a reviewed grant");
    [manager performEntry:entry window:manager.orderedWindows.firstObject anchor:toolbar];
    Until(10,^BOOL{return manager.popupAction.popupWebView!=nil;}); popup=manager.popupAction.popupWebView;
    Until(10,^BOOL{return [Eval(popup,@"typeof browser") isEqual:@"object"];});
    id preserved=AsyncEval(popup,@"return await browser.runtime.sendMessage('regression-isolation');");
    if (![preserved isEqual:@"first-only"]) fprintf(stderr,"first storage after second extension: %s\n",[preserved description].UTF8String);
    Check([preserved isEqual:@"first-only"],@"second extension cannot overwrite first extension storage");
    Check(Request(manager,@"extensions.remove",@{@"id":secondID})[@"error"]==NSNull.null,@"second extension cleanup");
    NSString *baseURL=entry.context.baseURL.absoluteString; NSString *storageID=manager.storageID.UUIDString;
    Check(Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@NO})[@"error"]==NSNull.null && !entry.context && !manager.options[identifier],@"disable unloads code and closes options");
    Check(!broder_extensions_allows_subframe(handle,(__bridge void *)web,(__bridge void *)extensionFrameURL),@"extension iframe policy rejects unloaded extension identities");
    NSDictionary *reenabled=Request(manager,@"extensions.setEnabled",@{@"id":identifier,@"enabled":@YES});
    Check(reenabled[@"error"]==NSNull.null && !entry.context.loaded && entry.enabled,@"re-enable schedules context restoration for a fresh browser controller");
    [web stopLoading]; web=nil; window.contentView=[NSView new]; Sync(manager,@[]);
    broder_extensions_destroy(handle); manager=nil;
    handle=broder_extensions_create((__bridge void *)profile,(__bridge void *)store,NULL,Navigate); manager=(__bridge BREManager *)handle;
    Check(Until(15,^BOOL{return manager.entries[identifier].context.loaded;}),@"enabled registry reloads installed package");
    Check([manager.storageID.UUIDString isEqual:storageID] && [manager.entries[identifier].context.baseURL.absoluteString isEqual:baseURL],@"controller and extension identity persist across restart");
    Check(Request(manager,@"extensions.remove",@{@"id":identifier})[@"error"]==NSNull.null && !manager.entries[identifier] && ![NSFileManager.defaultManager fileExistsAtPath:[manager.packages URLByAppendingPathComponent:identifier].path],@"remove unloads, deletes registry/package and storage");
    // In-flight parse completion remains exactly once after manager teardown.
    NSURL *late=[manager.staging URLByAppendingPathComponent:@"late" isDirectory:YES]; [NSFileManager.defaultManager copyItemAtURL:fixture toURL:late error:nil]; prepared=NO;
    [manager acceptDirectory:late identifier:identifier metadata:@{@"permissions":@[],@"grantableHostPermissions":@[],@"warnings":@[]} completion:^(NSError *failure){prepared=YES;}];
    broder_extensions_destroy(handle); manager=nil;
    Check(Until(10,^BOOL{return prepared;}) && ![NSFileManager.defaultManager fileExistsAtPath:late.path],@"teardown cancels and cleans asynchronous preparation");
    handle=broder_extensions_create((__bridge void *)profile,(__bridge void *)store,NULL,Navigate); manager=(__bridge BREManager *)handle;
    late=[manager.staging URLByAppendingPathComponent:@"reply" isDirectory:YES]; [NSFileManager.defaultManager copyItemAtURL:fixture toURL:late error:nil]; prepared=NO;
    [manager acceptDirectory:late identifier:identifier metadata:@{@"permissions":@[],@"grantableHostPermissions":@[],@"warnings":@[]} completion:^(NSError *failure){prepared=YES;}];
    Until(10,^BOOL{return prepared;});
    NSMutableDictionary *inflight=[@{@"count":@0} mutableCopy]; NSDictionary *installParams=@{@"token":manager.pending[@"token"] ?: @""};
    broder_extensions_request(handle,(__bridge void *)@"extensions.install",(__bridge void *)installParams,(__bridge void *)inflight,Reply);
    broder_extensions_destroy(handle); manager=nil;
    Until(.5,^BOOL{return NO;});
    Check([inflight[@"count"] intValue]==1 && inflight[@"error"]!=NSNull.null,@"destroy completes an in-flight install reply exactly once");
    Check(!window.visible,@"all integration windows remained hidden");
    TestDiagnostics(profile);
    TestSavedAddress(profile,fixture);
    TestHostGrantRestoration(profile,fixture);
    TestPersistentLifecycle(profile,fixture);
    [window close]; fprintf(stdout,"%lu checks, %lu failures\n",(unsigned long)Checks,(unsigned long)Failures); return Failures ? 1 : 0;
} }
