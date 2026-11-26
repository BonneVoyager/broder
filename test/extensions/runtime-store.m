// Opt-in, isolated compatibility observation. Never part of offline test runs.
#define main BroderOriginalFixtureMain
#import "runtime.m"
#undef main
@interface StoreNavigationProbe : NSObject <WKNavigationDelegate>
@property(weak) BREManager *manager;
@property(strong) WKFrameInfo *extensionFrame;
@property(copy) NSString *extensionURL;
@end
@implementation StoreNavigationProbe
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))completion {
    NSURL *url=action.request.URL;
    if ([BRExtensionSchemes() containsObject:url.scheme ?: @""]) {
        BOOL allowed=!action.targetFrame.mainFrame && broder_extensions_allows_subframe((__bridge void *)self.manager,(__bridge void *)web,(__bridge void *)url);
        if (allowed) { self.extensionFrame=action.targetFrame; self.extensionURL=url.absoluteString; }
        completion(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel); return;
    }
    completion(WKNavigationActionPolicyAllow);
}
@end
static id EvalFrame(WKWebView *web, WKFrameInfo *frame, NSString *script) {
    if (!frame) return nil;
    __block BOOL done=NO; __block id result;
    [web evaluateJavaScript:script inFrame:frame inContentWorld:WKContentWorld.pageWorld completionHandler:^(id value,NSError *error){result=value;done=YES;}];
    return Until(8,^BOOL{return done;}) ? result : nil;
}
// Fireflies needs the Chromium APIs of extension_compat.js to start at all:
// install reasons, an offscreen document and a sign-in window. Nothing here
// signs in; the sign-in window is closed as a user would cancel it.
static int Fireflies(NSURL *profile,NSString *page) {
    NSString *identifier=@"meimoidfecamngeoanhnpdjjdcefoldn";
    WKWebsiteDataStore *store=WKWebsiteDataStore.nonPersistentDataStore;
    void *handle=broder_extensions_create((__bridge void *)profile,(__bridge void *)store,NULL,Navigate); BREManager *manager=(__bridge BREManager *)handle;
    if (!manager) return 3;
    NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,800,600) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];window.releasedWhenClosed=NO;
    WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];configuration.websiteDataStore=store;configuration.webExtensionController=manager.controller;
    WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,800,600) configuration:configuration];window.contentView=web;
    [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:page]]]; Until(15,^BOOL{return web.URL && !web.loading;});
    // As in the browser: a website tab behind the selected Extensions page, and a
    // controller old enough that WebKit reports the load as an installation.
    Sync(manager,SnapshotBehindInternal(window,web,page));
    Until(6,^BOOL{return NO;});
    __block BOOL prepared=NO; __block NSError *failure; __block NSDictionary *package;
    NSProgress *progress=BRPrepareChromeWebStorePackage([@"https://chromewebstore.google.com/detail/fireflies-ai-meeting-note/" stringByAppendingString:identifier],manager.staging,^(NSURL *directory,NSString *extensionID,NSDictionary *metadata,NSError *error){
        package=metadata; if (error) { failure=error; prepared=YES; return; }
        [manager acceptDirectory:directory identifier:extensionID metadata:metadata completion:^(NSError *error){failure=error;prepared=YES;}];
    });
    if (!Until(90,^BOOL{return prepared;})) { [progress cancel]; failure=BRError(@"Store preparation timed out"); }
    NSMutableDictionary *report=[NSMutableDictionary new]; report[@"version"]=package[@"version"] ?: @""; report[@"packageSHA256"]=package[@"packageSHA256"] ?: @"";
    BREEntry *entry=nil;
    if (failure) report[@"error"]=failure.localizedDescription;
    else {
        report[@"installError"]=Request(manager,@"extensions.install",@{@"token":manager.pending[@"token"] ?: @""})[@"error"];
        entry=manager.entries[identifier]; report[@"loaded"]=@(entry.context.loaded);
    }
    if (entry.context.loaded) {
        // runtime.onInstalled opens the welcome page; the worker opens its offscreen document.
        report[@"welcomePage"]=@(Until(20,^BOOL{return manager.pages.count==1;}) && Until(20,^BOOL{NSString *text=Eval((WKWebView *)manager.pages.firstObject.contentView,@"document.body?.innerText");return [text isKindOfClass:NSString.class] && [text containsString:@"Fireflies"];}));
        report[@"offscreenDocument"]=@(Until(20,^BOOL{return manager.offscreen[identifier].web.URL && !manager.offscreen[identifier].loaded;}));
        __block NSString *sent;
        Until(10,^BOOL{
            __block BOOL done=NO;
            [web callAsyncJavaScript:@"try { await Promise.race([browser.runtime.sendMessage({name:'broder-probe'}), new Promise(resolve => setTimeout(resolve, 500))]); return 'delivered' } catch (error) { return String(error) }" arguments:@{} inFrame:nil inContentWorld:[WKContentWorld worldWithName:[@"WebExtension-" stringByAppendingString:identifier]] completionHandler:^(id value,NSError *error){sent=value ?: error.localizedDescription;done=YES;}];
            return Until(8,^BOOL{return done;});
        });
        report[@"contentScriptMessage"]=sent ?: @"";
        Sync(manager,Snapshot(window,web,page,@"tab",YES));
        BREToolbar *toolbar=CFBridgingRelease(broder_extensions_toolbar(handle,(__bridge void *)window)); toolbar.frame=NSMakeRect(0,0,300,40);
        [toolbar actionClicked:toolbar.buttons[identifier]];
        Until(20,^BOOL{return manager.popupAction.popupWebView!=nil;}); WKWebView *popup=manager.popupAction.popupWebView;
        NSString *signIn=@"(()=>{const control=Array.from(document.querySelectorAll('button,a,[role=button]')).find(node=>/continue with google/i.test(node.textContent)); if(!control) return false; control.click(); return true;})()";
        __block NSURL *address; __block NSWindow *signInWindow; __block WKWebView *signInWeb;
        OpenWindow=^NSWindow *(NSURL *url) {
            address=url; signInWindow=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,400,300) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO]; signInWindow.releasedWhenClosed=NO;
            signInWeb=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,400,300) configuration:configuration]; signInWindow.contentView=signInWeb;
            Sync(manager,[Snapshot(window,web,page,@"tab",NO) arrayByAddingObject:@{@"id":@"sign-in-window",@"native":signInWindow,@"selected":@"sign-in-tab",@"focused":@YES,@"tabs":@[@{@"id":@"sign-in-tab",@"web":signInWeb,@"url":url.absoluteString,@"title":@"Sign in"}]}]);
            return signInWindow;
        };
        // The popup closes as soon as the sign-in window takes focus, so the click may not report back.
        __block BOOL clicked=NO;
        report[@"signInWindow"]=@(Until(30,^BOOL{ if (!clicked && !manager.authFlows.count) clicked=[Eval(popup,signIn) boolValue]; return manager.authFlows.count==1; }));
        // Only where the sign-in page lives, never its one-time parameters.
        report[@"signInHost"]=address.host ?: @"";
        NSURLComponents *components=address ? [NSURLComponents componentsWithURL:address resolvingAgainstBaseURL:NO] : nil; NSString *redirect=nil;
        for (NSURLQueryItem *item in components.queryItems) if ([item.name isEqual:@"redirect_uri"]) redirect=item.value;
        report[@"redirectIsExtensionAddress"]=@([redirect isEqual:[NSString stringWithFormat:@"https://%@.chromiumapp.org/oauth2",identifier]]);
        Sync(manager,Snapshot(window,web,page,@"tab",YES));
        report[@"cancelEndsSignIn"]=@(Until(8,^BOOL{return manager.authFlows.count==0;}));
        OpenWindow=nil; Until(2,^BOOL{return NO;});
        report[@"errors"]=[entry.context.errors valueForKey:@"localizedDescription"] ?: @[];
        report[@"hidden"]=@(!window.visible && !manager.popover.shown && !manager.pages.firstObject.visible);
        [manager closePopup]; [web stopLoading]; window.contentView=[NSView new]; [window close]; Sync(manager,@[]);
    }
    broder_extensions_destroy(handle); manager=nil;
    report[@"scope"]=@"Hidden isolated installation, welcome page, offscreen document, content-script messaging, popup and sign-in window. Signing in and capturing a meeting require a separate visible test with an account.";
    NSData *json=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:nil]; fwrite(json.bytes,1,json.length,stdout);fputc('\n',stdout);
    BOOL passed=YES;
    for (NSString *key in @[@"loaded",@"welcomePage",@"offscreenDocument",@"signInWindow",@"redirectIsExtensionAddress",@"cancelEndsSignIn",@"hidden"]) passed=passed && [report[key] boolValue];
    return passed && [report[@"contentScriptMessage"] isEqual:@"delivered"] && [report[@"errors"] count]==0 ? 0 : 1;
}
int main(int argc,const char *argv[]) { @autoreleasepool {
    if (argc!=3 && argc!=4) return 2;
    BOOL arena=argc==4 && strcmp(argv[3],"arena")==0;
    [NSApplication sharedApplication];
    if (argc==4 && strcmp(argv[3],"fireflies")==0) return Fireflies([NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES],[NSString stringWithUTF8String:argv[2]]);
    NSURL *profile=[NSURL fileURLWithPath:[NSString stringWithUTF8String:argv[1]] isDirectory:YES]; NSString *page=[NSString stringWithUTF8String:argv[2]];
    WKWebsiteDataStore *store=WKWebsiteDataStore.nonPersistentDataStore;
    void *handle=broder_extensions_create((__bridge void *)profile,(__bridge void *)store,NULL,Navigate); BREManager *manager=(__bridge BREManager *)handle;
    if (!manager) return 3;
    __block BOOL prepared=NO; __block NSError *failure; __block NSDictionary *package;
    NSString *identifier=arena ? @"lkihjlcipnbgeokmfnpogjfflofbfhga" : @"eimadpbcbfnmbkopoojfekhnkhdbieeh";
    NSString *source=arena ? @"https://chromewebstore.google.com/detail/arena/lkihjlcipnbgeokmfnpogjfflofbfhga" : @"https://chromewebstore.google.com/detail/dark-reader/eimadpbcbfnmbkopoojfekhnkhdbieeh";
    NSProgress *progress=BRPrepareChromeWebStorePackage(source,manager.staging,^(NSURL *directory,NSString *extensionID,NSDictionary *metadata,NSError *error){
        package=metadata; if (error) { failure=error; prepared=YES; return; }
        [manager acceptDirectory:directory identifier:extensionID metadata:metadata completion:^(NSError *error){failure=error;prepared=YES;}];
    });
    if (!Until(90,^BOOL{return prepared;})) { [progress cancel]; failure=BRError(@"Store preparation timed out"); }
    NSMutableDictionary *report=[NSMutableDictionary new]; report[@"package"]=package ?: @{};
    if (failure) { report[@"error"]=failure.localizedDescription; }
    else {
        NSDictionary *installed=Request(manager,@"extensions.install",@{@"token":manager.pending[@"token"] ?: @""}); report[@"installError"]=installed[@"error"];
        BREEntry *entry=manager.entries[identifier]; report[@"loaded"]=@(entry.context.loaded);
        if (entry.context.loaded) {
            NSWindow *window=[[NSWindow alloc] initWithContentRect:NSMakeRect(0,0,800,600) styleMask:NSWindowStyleMaskBorderless backing:NSBackingStoreBuffered defer:NO];window.releasedWhenClosed=NO;
            WKWebViewConfiguration *configuration=[WKWebViewConfiguration new];configuration.websiteDataStore=store;configuration.webExtensionController=manager.controller;
            WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,800,600) configuration:configuration];window.contentView=web;
            StoreNavigationProbe *navigation=[StoreNavigationProbe new];navigation.manager=manager;
            if (arena) web.navigationDelegate=navigation;
            Sync(manager,Snapshot(window,web,page,@"tab",YES));
            [web loadRequest:[NSURLRequest requestWithURL:[NSURL URLWithString:page]]]; Until(15,^BOOL{return web.URL && !web.loading;}); Sync(manager,Snapshot(window,web,page,@"tab",YES));
            __block id injected;
            BOOL content=NO;
            if (!arena) {
                content=Until(20,^BOOL{injected=Eval(web,@"document.querySelectorAll('style.darkreader,style[class*=darkreader]').length");return [injected isKindOfClass:NSNumber.class] && [injected intValue]>0;});
                report[@"darkReaderStylesInjected"]=@(content); report[@"styleCount"]=injected ?: NSNull.null;
            } else {
                __block NSMenuItem *item;
                report[@"contextMenuCreated"]=@(Until(15,^BOOL{NSMenu *menu=CFBridgingRelease(broder_extensions_tab_menu(handle,(__bridge void *)@"tab")); item=FindMenuItem(menu,@"Add to Are.na");return item!=nil;}));
            }
            // A toolbar at its initial width keeps every action in the overflow menu.
            BREToolbar *toolbar=CFBridgingRelease(broder_extensions_toolbar(handle,(__bridge void *)window)); toolbar.frame=NSMakeRect(0,0,300,40); [toolbar actionClicked:toolbar.buttons[identifier]];
            BOOL popupCreated=!arena && Until(20,^BOOL{return manager.popupAction.popupWebView!=nil;}); WKWebView *popup=manager.popupAction.popupWebView;
            __block NSString *text; BOOL rendered=popupCreated && Until(20,^BOOL{text=Eval(popup,@"document.body?.innerText");return [text isKindOfClass:NSString.class] && text.length>30;});
            report[@"popupCreated"]=@(popupCreated); report[@"popupRendered"]=@(rendered); report[@"popupText"]=text ?: @"";
            report[@"popupBridgeAbsent"]=@(!popup || [Eval(popup,@"typeof globalThis.webkit?.messageHandlers?.broder") isEqual:@"undefined"]);
            if (arena) {
                report[@"scope"]=@"Hidden isolated package, menu, toolbar action and iframe shell smoke. Login rendering and authentication require a separate visible-app test.";
                report[@"authenticationTested"]=@NO;
                report[@"overlayCreated"]=@(Until(20,^BOOL{return [navigation.extensionURL hasPrefix:entry.context.baseURL.absoluteString];}));
                report[@"overlayURL"]=navigation.extensionURL ?: @"";
                __block NSString *frameText;
                __block NSDictionary *document;
                NSString *visibleText=@"(()=>{const body=document.body?.cloneNode(true);body?.querySelectorAll('script,style,noscript').forEach(node=>node.remove());return body?.textContent?.trim() || '';})()";
                report[@"overlayShellLoaded"]=@(Until(20,^BOOL{
                    frameText=EvalFrame(web,navigation.extensionFrame,visibleText);
                    document=EvalFrame(web,navigation.extensionFrame,@"({url:location.href,ready:document.readyState,htmlLength:document.body?.innerHTML?.length,controls:Array.from(document.querySelectorAll('input,button,a')).map(node=>({tag:node.tagName,type:node.type || '',text:node.textContent?.slice(0,100)}))})");
                    return [frameText isKindOfClass:NSString.class] && [frameText containsString:@"Are.na"] && [document[@"ready"] isEqual:@"complete"] && [document[@"url"] isEqual:navigation.extensionURL] && [document[@"controls"] count]>=2;
                }));
                report[@"overlayDocument"]=document ?: @{};
                report[@"overlayText"]=frameText ?: @"";
                report[@"overlayBridgeAbsent"]=@([EvalFrame(web,navigation.extensionFrame,@"typeof globalThis.webkit?.messageHandlers?.broder") isEqual:@"undefined"]);
                report[@"noManufacturedPopup"]=@(manager.popupAction==nil);
                report[@"regularPageBridgeAbsent"]=@([Eval(web,@"typeof globalThis.webkit?.messageHandlers?.broder") isEqual:@"undefined"]);
                report[@"activeTabGesture"]=@([entry.context hasActiveUserGestureInTab:manager.tabs[@"tab"]]);
            }
            report[@"errors"]=[entry.context.errors valueForKey:@"localizedDescription"] ?: @[]; report[@"hidden"]=@(!window.visible && !manager.popover.shown);
            [manager closePopup]; [web stopLoading]; window.contentView=[NSView new]; [window close]; Sync(manager,@[]);
        }
    }
    broder_extensions_destroy(handle); manager=nil;
    NSData *json=[NSJSONSerialization dataWithJSONObject:report options:NSJSONWritingPrettyPrinted|NSJSONWritingSortedKeys error:nil]; fwrite(json.bytes,1,json.length,stdout);fputc('\n',stdout);
    BOOL behavior=arena ? [report[@"contextMenuCreated"] boolValue] && [report[@"overlayCreated"] boolValue] && [report[@"overlayShellLoaded"] boolValue] && [report[@"overlayBridgeAbsent"] boolValue] && [report[@"noManufacturedPopup"] boolValue] && [report[@"regularPageBridgeAbsent"] boolValue] && [report[@"activeTabGesture"] boolValue] : [report[@"popupRendered"] boolValue] && [report[@"darkReaderStylesInjected"] boolValue] && [report[@"popupBridgeAbsent"] boolValue];
    return [report[@"loaded"] boolValue] && behavior && [report[@"hidden"] boolValue] && [report[@"errors"] count]==0 ? 0 : 1;
} }
