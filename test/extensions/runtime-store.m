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
    if ([url.scheme isEqual:@"webkit-extension"]) {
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
int main(int argc,const char *argv[]) { @autoreleasepool {
    if (argc!=3 && argc!=4) return 2;
    BOOL arena=argc==4 && strcmp(argv[3],"arena")==0;
    [NSApplication sharedApplication];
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
            BREToolbar *toolbar=CFBridgingRelease(broder_extensions_toolbar(handle,(__bridge void *)window)); [toolbar actionClicked:toolbar.buttons[identifier]];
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
