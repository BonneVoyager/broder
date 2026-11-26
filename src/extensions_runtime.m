#import "extensions_runtime.h"
#import "extension_package.h"
#import "extension_patterns.h"
#import "extension_diagnostics.h"
#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <CommonCrypto/CommonDigest.h>
#import <sys/stat.h>

static NSError *BRError(NSString *message) { return [NSError errorWithDomain:@"BroderExtensions" code:1 userInfo:@{NSLocalizedDescriptionKey:message}]; }
static id BRValue(id value) { return value == NSNull.null ? nil : value; }
static BOOL BRWebsite(NSURL *url) { return [@[@"http", @"https"] containsObject:url.scheme.lowercaseString] || [[url.absoluteString componentsSeparatedByString:@"#"].firstObject isEqual:@"about:blank"]; }
static NSSet<NSString *> *BRSupportedPermissions(void) {
    static NSSet *permissions; static dispatch_once_t once;
    dispatch_once(&once, ^{ permissions=[NSSet setWithArray:@[@"activeTab",@"tabs",@"scripting",@"storage",WKWebExtensionPermissionCookies,@"contextMenus",@"menus",@"sidePanel",@"alarms",@"webNavigation",@"webRequest",@"declarativeNetRequest",@"declarativeNetRequestWithHostAccess",@"declarativeNetRequestFeedback",@"clipboardRead",@"clipboardWrite",@"unlimitedStorage",@"identity",@"offscreen",@"idle",@"system.display",@"notifications"]]; });
    return permissions;
}
// An extension installed before Broder used Chromium's scheme keeps WebKit's,
// because its pages' stored data belongs to the address it was installed under.
// New installs get Chromium's: store extensions build chrome-extension:// addresses
// themselves, and bundlers find an extension's own files by looking for that scheme.
static NSArray<NSString *> *BRExtensionSchemes(void) { return @[@"webkit-extension",@"chrome-extension"]; }
static BOOL BRKeys(NSDictionary *params, NSArray *keys) { return [params isKindOfClass:NSDictionary.class] && params.count == keys.count && [[NSSet setWithArray:params.allKeys] isEqual:[NSSet setWithArray:keys]]; }
static NSString *BRIcon(NSImage *image) {
    NSData *tiff = image.TIFFRepresentation;
    if (!tiff) return nil;
    NSData *png = [[NSBitmapImageRep imageRepWithData:tiff] representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return png.length && png.length <= 512 * 1024 ? [@"data:image/png;base64," stringByAppendingString:[png base64EncodedStringWithOptions:0]] : nil;
}
static BOOL BRDirectory(NSURL *url, NSError **error) {
    if (!url.isFileURL) { if (error) *error = BRError(@"Extension storage must be a local directory."); return NO; }
    struct stat info;
    if (lstat(url.fileSystemRepresentation, &info) == 0 && (!S_ISDIR(info.st_mode) || S_ISLNK(info.st_mode))) { if (error) *error = BRError(@"Extension storage is not a regular directory."); return NO; }
    return [NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:@{NSFilePosixPermissions:@0700} error:error];
}
// Chromium APIs the system WebKit lacks. extension_compat.js defines them in an
// extension's worker and pages, and asks Broder over the native-message channel,
// which WebKit only opens to an extension holding the nativeMessaging permission.
static NSString * const BRCompatHost=@"org.libred.broder.extensions";
static NSString * const BRCompatLoaderMark=@"// Broder loads its extension compatibility script ahead of this worker's own script.\n";
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wc23-extensions"
static const char BRCompatScript[]={
#embed "extension_compat.js"
,0};
#pragma clang diagnostic pop
static BOOL BRWriteFile(NSURL *url, NSData *data, NSError **error) {
    if ([[NSData dataWithContentsOfURL:url] isEqualToData:data]) return YES;
    return [data writeToURL:url options:NSDataWritingAtomic error:error] && [NSFileManager.defaultManager setAttributes:@{NSFilePosixPermissions:@0600} ofItemAtPath:url.path error:error];
}
// WebKit has no hook that runs before a service worker's own script. The
// worker file therefore becomes a loader for the compatibility script and for
// the extension's script, which moves beside it so that its relative paths hold.
// Chrome reserves names starting with "_", so no store package has a _broder folder.
static BOOL BRInstallCompat(NSURL *package, NSError **error) {
    NSData *manifestData=[NSData dataWithContentsOfURL:[package URLByAppendingPathComponent:@"manifest.json"] options:0 error:error];
    NSDictionary *manifest=manifestData ? [NSJSONSerialization JSONObjectWithData:manifestData options:0 error:error] : nil;
    if (![manifest isKindOfClass:NSDictionary.class]) return NO;
    NSData *script=[NSData dataWithBytes:BRCompatScript length:sizeof BRCompatScript-1];
    uint8_t digest[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(script.bytes,(CC_LONG)script.length,digest);
    // The name carries the script's hash, so the loader changes whenever the script
    // does and a worker can never keep an older copy that was cached with it.
    NSString *name=[NSString stringWithFormat:@"compat-%02x%02x%02x%02x%02x%02x%02x%02x.js",digest[0],digest[1],digest[2],digest[3],digest[4],digest[5],digest[6],digest[7]];
    NSURL *folder=[package URLByAppendingPathComponent:@"_broder" isDirectory:YES];
    if (!BRDirectory(folder,error) || !BRWriteFile([folder URLByAppendingPathComponent:name],script,error)) return NO;
    for (NSURL *stale in [NSFileManager.defaultManager contentsOfDirectoryAtURL:folder includingPropertiesForKeys:nil options:0 error:nil]) if (![stale.lastPathComponent isEqual:name]) [NSFileManager.defaultManager removeItemAtURL:stale error:nil];
    NSDictionary *background=[manifest[@"background"] isKindOfClass:NSDictionary.class] ? manifest[@"background"] : nil;
    NSString *path=[background[@"service_worker"] isKindOfClass:NSString.class] ? background[@"service_worker"] : nil;
    if (!path.length) return YES;
    NSArray<NSString *> *parts=[path componentsSeparatedByString:@"/"];
    if ([path hasPrefix:@"/"] || [parts containsObject:@".."] || [parts containsObject:@""]) { if (error) *error=BRError(@"The extension's service worker path is not a package file."); return NO; }
    NSURL *worker=[package URLByAppendingPathComponent:path];
    NSString *extension=path.pathExtension, *movedPath=[[path stringByDeletingPathExtension] stringByAppendingFormat:@".broder-original%@%@",extension.length ? @"." : @"",extension];
    NSURL *moved=[package URLByAppendingPathComponent:movedPath];
    struct stat info;
    BOOL workerExists=lstat(worker.fileSystemRepresentation,&info)==0;
    if (workerExists && !S_ISREG(info.st_mode)) { if (error) *error=BRError(@"The extension's service worker is not a regular file."); return NO; }
    NSData *current=workerExists ? [NSData dataWithContentsOfURL:worker] : nil;
    NSData *mark=[BRCompatLoaderMark dataUsingEncoding:NSUTF8StringEncoding];
    BOOL loader=current.length>=mark.length && [[current subdataWithRange:NSMakeRange(0,mark.length)] isEqualToData:mark];
    if (workerExists && !loader) {
        // The extension's own script: move it aside, replacing a copy left by an interrupted run.
        [NSFileManager.defaultManager removeItemAtURL:moved error:nil];
        if (![NSFileManager.defaultManager moveItemAtURL:worker toURL:moved error:error]) return NO;
    } else if (lstat(moved.fileSystemRepresentation,&info)!=0 || !S_ISREG(info.st_mode)) { if (error) *error=BRError(@"The extension's service worker is missing."); return NO; }
    NSString *(^quoted)(NSString *)=^NSString *(NSString *resource) {
        NSString *encoded=[@"/" stringByAppendingString:[resource stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet] ?: @""];
        return [[NSString alloc] initWithData:[NSJSONSerialization dataWithJSONObject:encoded options:NSJSONWritingFragmentsAllowed|NSJSONWritingWithoutEscapingSlashes error:nil] encoding:NSUTF8StringEncoding];
    };
    NSString *compat=quoted([@"_broder/" stringByAppendingString:name]), *original=quoted(movedPath);
    NSString *body=[background[@"type"] isEqual:@"module"] ? [NSString stringWithFormat:@"import %@;\nimport %@;\n",compat,original] : [NSString stringWithFormat:@"importScripts(%@, %@);\n",compat,original];
    return BRWriteFile(worker,[[BRCompatLoaderMark stringByAppendingString:body] dataUsingEncoding:NSUTF8StringEncoding],error);
}
// Runtime-checked WebKit sidebar SPI. macOS 27 ships the older willOpenSidebar
// selector; newer WebKit adds the explicitly scoped user-interaction variant.
// Signatures: WebKit safari-7623.1.14.10-branch and main, _WKWebExtensionSidebar.h,
// WKWebExtensionContextPrivate.h, WKWebExtensionControllerDelegatePrivate.h.
@protocol BRSidebarSPI <NSObject>
@property(readonly) WKWebExtensionContext *webExtensionContext;
@property(readonly) id<WKWebExtensionTab> associatedTab;
@property(readonly) id<WKWebExtensionWindow> associatedWindow;
@property(readonly) NSString *title;
@property(readonly,getter=isEnabled) BOOL enabled;
@property(readonly) WKWebView *webView;
- (void)willOpenSidebar;
- (void)willOpenSidebarFromUserInteraction:(BOOL)userInteraction;
- (void)willCloseSidebar;
@end
@interface WKWebExtensionContext (BroderSidebarSPI)
- (id<BRSidebarSPI>)sidebarForTab:(id<WKWebExtensionTab>)tab;
@end
@protocol BRFeatureSPI <NSObject>
@property(readonly) NSString *key;
@end
@interface WKPreferences (BroderSidebarFeatureSPI)
+ (NSArray<id<BRFeatureSPI>> *)_features;
- (void)_setEnabled:(BOOL)enabled forFeature:(id<BRFeatureSPI>)feature;
@end
static id<BRFeatureSPI> BRSidebarFeature(void) {
    if (![WKPreferences respondsToSelector:@selector(_features)] || ![WKPreferences instancesRespondToSelector:@selector(_setEnabled:forFeature:)]) return nil;
    for (id<BRFeatureSPI> feature in [WKPreferences _features]) if ([feature respondsToSelector:@selector(key)] && [feature.key isEqual:@"WebExtensionSidebarEnabled"]) return feature;
    return nil;
}
static BOOL BRSidebarAvailable(void) {
    Class type=NSClassFromString(@"_WKWebExtensionSidebar");
    // Apple ships the class shell even when ENABLE(WK_WEB_EXTENSIONS_SIDEBAR)
    // is compiled out. Require its actual implementation and feature, not selectors alone.
    return BRSidebarFeature() && [type instancesRespondToSelector:NSSelectorFromString(@"_apiObject")] && [WKWebExtensionContext instancesRespondToSelector:@selector(sidebarForTab:)] && [type instancesRespondToSelector:@selector(webView)] && [type instancesRespondToSelector:@selector(associatedTab)] && [type instancesRespondToSelector:@selector(willCloseSidebar)] && ([type instancesRespondToSelector:@selector(willOpenSidebar)] || [type instancesRespondToSelector:@selector(willOpenSidebarFromUserInteraction:)]);
}
@class BREManager, BREWindow, BREToolbar, BREPanel;
@interface BRETab : NSObject <WKWebExtensionTab>
@property(copy) NSString *identifier;
@property(weak) BREManager *manager;
@property(weak) BREWindow *window;
@property(weak) WKWebView *web;
@property(copy) NSString *title;
@property(copy) NSURL *url;
@property BOOL loading;
@end
@interface BREWindow : NSObject <WKWebExtensionWindow>
@property(copy) NSString *identifier;
@property(weak) BREManager *manager;
@property(weak) NSWindow *native;
@property BOOL popup;
@property(strong) NSArray<BRETab *> *tabs;
@property(weak) BRETab *active;
@end
@interface BREEntry : NSObject
@property(copy) NSString *identifier;
@property(strong) NSMutableDictionary *metadata;
@property(strong) WKWebExtension *extension;
@property(strong) WKWebExtensionContext *context;
@property BOOL enabled;
@property BOOL restartRequired;
@property BOOL loading;
@property(copy) NSString *failure;
@end
@implementation BREEntry @end
// The pop-up window behind identity.launchWebAuthFlow. It ends when its page
// heads for the extension's redirect address, or when the window closes first.
@interface BREAuthFlow : NSObject
@property(copy) NSString *extension;
@property(copy) NSString *tab;
@property(copy) NSString *host;
@property(copy) void (^reply)(id,NSError *);
@end
@implementation BREAuthFlow @end
// The hidden page behind chrome.offscreen: at most one per extension, as in Chromium.
@interface BREOffscreen : NSObject
@property(strong) WKWebView *web;
@property(copy) NSString *identifier;
@property(copy) void (^loaded)(id,NSError *);
@end
@implementation BREOffscreen @end
@interface BREReply : NSObject
@property void *token;
@property BroderExtensionsReply callback;
@property BOOL done;
@property(weak) BREManager *manager;
- (void)finish:(id)result error:(NSError *)error;
@end
@interface BREManager : NSObject <WKWebExtensionControllerDelegate, NSPopoverDelegate, NSWindowDelegate, WKNavigationDelegate, WKUIDelegate>
@property(strong) NSURL *directory;
@property(strong) NSURL *packages;
@property(strong) NSURL *staging;
@property(strong) NSUUID *storageID;
@property(strong) WKWebExtensionController *controller;
@property NSTimeInterval controllerCreatedAt;
@property(strong) NSMutableDictionary<NSString *, BREEntry *> *entries;
@property(strong) NSMutableDictionary<NSString *, BREWindow *> *windows;
@property(strong) NSMutableDictionary<NSString *, BRETab *> *tabs;
@property(strong) NSArray<BREWindow *> *orderedWindows;
@property(weak) BREWindow *focused;
@property(strong) NSMapTable<NSWindow *, BREToolbar *> *toolbars;
@property(strong) NSMutableSet<BREReply *> *replies;
@property BroderExtensionsChanged changed;
@property BroderExtensionsNavigate navigate;
@property BOOL disposed;
@property BOOL busy;
@property(copy) NSString *installError;
@property(strong) NSMutableDictionary *pending;
@property(strong) NSURL *preparedDirectory;
@property(strong) NSProgress *progress;
@property NSUInteger preparation;
@property(strong) NSPopover *popover;
@property BOOL presentingPopup;
@property(weak) NSPopover *popupFocusCheck;
@property(strong) id popupEventMonitor;
@property(strong) id popupDeactivateObserver;
@property(strong) WKWebExtensionAction *popupAction;
@property(weak) BRETab *popupTab;
@property(strong) NSMutableDictionary<NSString *, NSWindow *> *options;
@property(strong) NSMutableDictionary<NSString *, BREPanel *> *sidebars;
@property(strong) BRExtensionDiagnostics *diagnostics;
@property(strong) NSMutableArray<BREAuthFlow *> *authFlows;
@property(strong) NSTimer *authKeepAlive;
@property(strong) NSMutableDictionary<NSString *, BREOffscreen *> *offscreen;
@property(strong) NSMutableArray<NSWindow *> *pages;
@property(strong) NSMutableDictionary<NSString *, NSMutableOrderedSet<NSString *> *> *notifications;
- (void)finishAuthFlow:(BREAuthFlow *)flow url:(NSURL *)url failure:(NSString *)failure;
- (void)closeOffscreen:(NSString *)identifier failure:(NSString *)failure;
- (NSDictionary *)snapshot;
- (BOOL)save:(NSError **)error;
- (void)publish;
- (void)loadEntry:(BREEntry *)entry completion:(void (^)(NSError *))completion;
- (void)loadEntry:(BREEntry *)entry startupResume:(BOOL)startupResume completion:(void (^)(NSError *))completion;
- (void)prepareFromWindow:(BREWindow *)window;
- (void)acceptDirectory:(NSURL *)directory identifier:(NSString *)identifier metadata:(NSDictionary *)metadata completion:(void (^)(NSError *))completion;
- (void)cancelPrepared;
- (void)closePopup;
- (BOOL)popupOwnsFocus;
- (void)checkPopupFocusAfterTransition;
- (void)monitorPopupInteraction;
- (void)performEntry:(BREEntry *)entry window:(BREWindow *)window anchor:(NSView *)anchor;
- (BREWindow *)windowForNative:(NSWindow *)native;
- (BOOL)liveTab:(BRETab *)tab;
- (void)openOptions:(BREEntry *)entry completion:(void (^)(NSError *))completion;
- (void)reportError:(NSError *)error entry:(BREEntry *)entry event:(NSString *)event;
- (NSError *)showSidebar:(id<BRSidebarSPI>)sidebar context:(WKWebExtensionContext *)context window:(BREWindow *)window userInteraction:(BOOL)userInteraction;
- (void)closeSidebarForWindow:(BREWindow *)window;
- (void)refreshSidebars;
- (NSMenu *)tabMenu:(BRETab *)tab;
@end
@interface BREToolbar : NSView
@property(weak) BREManager *manager;
@property(weak) NSWindow *native;
@property(strong) NSMutableDictionary<NSString *, NSButton *> *buttons;
@property(strong) NSButton *add;
@property(strong) NSButton *more;
@property(strong) NSGlassEffectView *glass;
- (void)refresh;
- (double)desiredWidth;
- (NSMenu *)menuForExtension:(NSString *)identifier;
@end
@interface BREActionButton : NSButton
@property(weak) BREToolbar *toolbar;
@end
@implementation BREActionButton
- (NSMenu *)menuForEvent:(NSEvent *)event { return [self.toolbar menuForExtension:self.identifier]; }
- (NSRect)focusRingMaskBounds { return self.bounds; }
- (void)drawFocusRingMask { CGFloat radius=NSHeight(self.bounds)/2; [[NSBezierPath bezierPathWithRoundedRect:self.bounds xRadius:radius yRadius:radius] fill]; }
@end
@interface BREPanel : NSView
@property(weak) BREManager *manager;
@property(strong) BREWindow *owner;
@property(weak) BREEntry *entry;
@property(strong) id<BRSidebarSPI> sidebar;
@property(strong) WKWebView *web;
@property(strong) NSTextField *heading;
@property(strong) NSButton *closeButton;
@end
@implementation BREPanel
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.wantsLayer=YES; self.layer.backgroundColor=NSColor.windowBackgroundColor.CGColor;
        self.heading=[NSTextField labelWithString:@"Extension Sidebar"]; self.heading.font=[NSFont systemFontOfSize:12 weight:NSFontWeightSemibold]; [self addSubview:self.heading];
        self.closeButton=[NSButton buttonWithTitle:@"" target:self action:@selector(closeClicked:)]; self.closeButton.image=[NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close extension sidebar"]; self.closeButton.bezelStyle=NSBezelStyleTexturedRounded; self.closeButton.accessibilityLabel=@"Close extension sidebar"; [self addSubview:self.closeButton];
    } return self;
}
- (void)setFrameSize:(NSSize)size {
    [super setFrameSize:size]; self.heading.frame=NSMakeRect(12,9,MAX(0,size.width-58),20); self.closeButton.frame=NSMakeRect(MAX(0,size.width-36),4,30,28); self.web.frame=NSMakeRect(1,38,MAX(0,size.width-1),MAX(0,size.height-38));
}
- (void)closeClicked:(id)sender { [self.manager closeSidebarForWindow:self.owner]; }
@end
@implementation BREReply
- (void)finish:(id)result error:(NSError *)error {
    if (self.done) return;
    self.done = YES;
    [self.manager.replies removeObject:self];
    if (error) [self.manager.diagnostics recordExtension:nil event:@"request.error" message:error.localizedDescription];
    self.callback(self.token, (__bridge void *)(result ?: @{}), error ? (__bridge void *)@"extension_error" : NULL, (__bridge void *)error.localizedDescription);
}
@end
@implementation BRETab
- (id<WKWebExtensionWindow>)windowForWebExtensionContext:(WKWebExtensionContext *)context { return self.window; }
- (NSUInteger)indexInWindowForWebExtensionContext:(WKWebExtensionContext *)context { return [self.window.tabs indexOfObjectIdenticalTo:self]; }
- (WKWebView *)webViewForWebExtensionContext:(WKWebExtensionContext *)context { return [self.manager liveTab:self] ? self.web : nil; }
- (NSString *)titleForWebExtensionContext:(WKWebExtensionContext *)context { return [self.manager liveTab:self] ? self.title : nil; }
- (NSURL *)urlForWebExtensionContext:(WKWebExtensionContext *)context { return [self.manager liveTab:self] ? self.url : nil; }
- (BOOL)isLoadingCompleteForWebExtensionContext:(WKWebExtensionContext *)context { return !self.loading; }
- (BOOL)isSelectedForWebExtensionContext:(WKWebExtensionContext *)context { return self.window.active == self; }
- (BOOL)shouldGrantPermissionsOnUserGestureForWebExtensionContext:(WKWebExtensionContext *)context { return [self.manager liveTab:self]; }
- (BOOL)shouldBypassPermissionsForWebExtensionContext:(WKWebExtensionContext *)context { return NO; }
- (CGSize)sizeForWebExtensionContext:(WKWebExtensionContext *)context { return self.web.bounds.size; }
- (void)loadURL:(NSURL *)url forWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    if (![self.manager liveTab:self] || !BRWebsite(url)) { completion(BRError(@"Only regular HTTP(S) pages and blank tabs can be opened.")); return; }
    void *result = self.manager.navigate(0, (__bridge void *)self.window.native, (__bridge void *)self.identifier, (__bridge void *)url);
    completion(result ? nil : BRError(@"The browser could not navigate this tab."));
}
- (void)activateForWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    completion([self.manager liveTab:self] && self.manager.navigate(2, (__bridge void *)self.window.native, (__bridge void *)self.identifier, NULL) ? nil : BRError(@"This tab is no longer available."));
}
- (void)closeForWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    completion([self.manager liveTab:self] && self.manager.navigate(3, (__bridge void *)self.window.native, (__bridge void *)self.identifier, NULL) ? nil : BRError(@"This tab is no longer available."));
}
- (void)reloadFromOrigin:(BOOL)origin forWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    if (![self.manager liveTab:self] || !self.web) { completion(BRError(@"This tab is no longer available.")); return; }
    if (origin) [self.web reloadFromOrigin]; else [self.web reload]; completion(nil);
}
- (void)goBackForWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion { completion(BRError(@"Extension-driven back navigation is not supported.")); }
- (void)goForwardForWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion { completion(BRError(@"Extension-driven forward navigation is not supported.")); }
@end
@implementation BREWindow
- (WKWebExtensionWindowType)windowTypeForWebExtensionContext:(WKWebExtensionContext *)context { return self.popup ? WKWebExtensionWindowTypePopup : WKWebExtensionWindowTypeNormal; }
- (NSArray<id<WKWebExtensionTab>> *)tabsForWebExtensionContext:(WKWebExtensionContext *)context { return self.tabs ?: @[]; }
- (id<WKWebExtensionTab>)activeTabForWebExtensionContext:(WKWebExtensionContext *)context { return self.active; }
- (BOOL)isPrivateForWebExtensionContext:(WKWebExtensionContext *)context { return NO; }
- (CGRect)frameForWebExtensionContext:(WKWebExtensionContext *)context { return self.native.frame; }
- (CGRect)screenFrameForWebExtensionContext:(WKWebExtensionContext *)context { return self.native.screen.frame; }
- (void)focusForWebExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    if (!self.active || ![self.manager liveTab:self.active]) { completion(BRError(@"No accessible tab in this window.")); return; }
    [self.active activateForWebExtensionContext:context completionHandler:completion];
}
@end

// Match the 30-point tab cells, centered at y=20 in the 40-point strip.
static const CGFloat BRToolbarHeight=30;
static const CGFloat BRToolbarButtonWidth=30;
static const CGFloat BRToolbarGap=4;
static const CGFloat BRToolbarLeading=6;
static const CGFloat BRToolbarInstallWidth=120;
static CGFloat BRToolbarWidth(NSUInteger count) { return BRToolbarLeading+count*BRToolbarButtonWidth+(count ? count-1 : 0)*BRToolbarGap; }
@implementation BREToolbar
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.buttons=[NSMutableDictionary new]; self.accessibilityLabel=@"Extensions";
        self.clipsToBounds=YES;
        self.wantsLayer=YES; self.layer.masksToBounds=YES;
        self.glass=[[NSGlassEffectView alloc] initWithFrame:NSZeroRect];
        self.glass.style=NSGlassEffectViewStyleRegular; self.glass.cornerRadius=BRToolbarHeight/2;
        self.glass.effectIsInteractive=YES; self.glass.accessibilityElement=NO;
        self.glass.contentView=[[NSView alloc] initWithFrame:NSZeroRect];
        [self addSubview:self.glass];
    }
    return self;
}
- (BOOL)isFlipped { return YES; }
- (NSArray<BREEntry *> *)actions {
    NSMutableArray *result = [NSMutableArray new];
    for (NSString *key in [self.manager.entries.allKeys sortedArrayUsingSelector:@selector(compare:)]) { BREEntry *entry = self.manager.entries[key]; if (entry.enabled && entry.context.loaded) [result addObject:entry]; }
    return result;
}
- (BOOL)canInstall {
    BREWindow *window = [self.manager windowForNative:self.native];
    NSURL *url = window.active.web.URL;
    return window.active && !window.active.web.loading && [url.scheme isEqual:@"https"] && BRChromeWebStoreID(url.absoluteString) != nil;
}
- (double)desiredWidth { return [self canInstall] ? BRToolbarLeading+BRToolbarInstallWidth+BRToolbarGap+BRToolbarButtonWidth : BRToolbarWidth(MIN((NSUInteger)4,[self actions].count)+1); }
- (void)setFrameSize:(NSSize)size { [super setFrameSize:size]; [self refresh]; }
- (NSButton *)button:(NSString *)label action:(SEL)action {
    BREActionButton *button = [BREActionButton buttonWithTitle:label target:self action:action];
    button.bordered=NO; button.buttonType=NSButtonTypeMomentaryChange;
    button.font=[NSFont systemFontOfSize:12]; button.accessibilityLabel=label;
    button.contentTintColor=NSColor.labelColor; button.imageScaling=NSImageScaleProportionallyDown;
    [self.glass.contentView addSubview:button]; return button;
}
- (void)placeButton:(NSButton *)button x:(CGFloat)x width:(CGFloat)width {
    button.frame=NSMakeRect(x,0,width,BRToolbarHeight);
}
- (void)refresh {
    if (!self.manager || self.manager.disposed) return;
    BOOL install = [self canInstall];
    if (!self.add) self.add = [self button:@"Add to Broder" action:@selector(addClicked:)];
    CGFloat available=MAX(0,NSWidth(self.bounds)-BRToolbarLeading);
    NSUInteger slots=(NSUInteger)floor((available+BRToolbarGap)/(BRToolbarButtonWidth+BRToolbarGap));
    CGFloat addWidth=MIN(BRToolbarInstallWidth,MAX(0,available-BRToolbarButtonWidth-BRToolbarGap));
    self.add.hidden = !install || slots<2; self.add.enabled = !self.manager.busy;
    self.add.title=addWidth>=110 ? @"Add to Broder" : @"";
    self.add.image=addWidth>=110 ? nil : [NSImage imageWithSystemSymbolName:@"plus" accessibilityDescription:nil];
    self.add.imagePosition=addWidth>=110 ? NSNoImage : NSImageOnly;
    self.add.toolTip=@"Add to Broder";
    [self placeButton:self.add x:0 width:addWidth];
    BREWindow *window = [self.manager windowForNative:self.native];
    NSArray *actions = [self actions];
    NSUInteger visible = install ? 0 : MIN(MIN((NSUInteger)4,actions.count),slots ? slots-1 : 0);
    NSMutableSet *shown = [NSMutableSet new];
    for (NSUInteger index = 0; index < visible; index++) {
        BREEntry *entry = actions[index]; [shown addObject:entry.identifier];
        NSButton *button = self.buttons[entry.identifier];
        if (!button) { button=[self button:@"" action:@selector(actionClicked:)]; ((BREActionButton *)button).toolbar=self; button.identifier = entry.identifier; self.buttons[entry.identifier] = button; }
        WKWebExtensionAction *action = [entry.context actionForTab:window.active];
        NSImage *icon=[[action iconForSize:CGSizeMake(20,20)] ?: [entry.extension iconForSize:CGSizeMake(20,20)] ?: [NSImage imageWithSystemSymbolName:@"puzzlepiece.extension" accessibilityDescription:nil] copy];
        if (icon.size.width>0 && icon.size.height>0) { CGFloat scale=20/MAX(icon.size.width,icon.size.height); icon.size=NSMakeSize(icon.size.width*scale,icon.size.height*scale); }
        button.image=icon;
        button.imagePosition = NSImageOnly; button.imageScaling = NSImageScaleProportionallyDown;
        button.accessibilityLabel = action.label.length ? action.label : entry.extension.displayName;
        button.toolTip = action.badgeText.length ? [NSString stringWithFormat:@"%@ (%@)",button.accessibilityLabel, action.badgeText] : button.accessibilityLabel;
        if (entry.failure.length || entry.context.errors.count) { button.toolTip=entry.failure.length ? entry.failure : entry.context.errors.firstObject.localizedDescription; button.accessibilityHelp=button.toolTip; } else button.accessibilityHelp=nil;
        button.enabled = action.enabled && [self.manager liveTab:window.active]; button.hidden = NO;
        [self placeButton:button x:index*(BRToolbarButtonWidth+BRToolbarGap) width:BRToolbarButtonWidth];
    }
    for (NSString *key in self.buttons) if (![shown containsObject:key]) self.buttons[key].hidden = YES;
    if (!self.more) self.more = [self button:@"" action:@selector(moreClicked:)];
    self.more.image = [NSImage imageWithSystemSymbolName:actions.count > visible ? @"ellipsis" : @"puzzlepiece.extension" accessibilityDescription:@"Manage Extensions"];
    self.more.imagePosition=NSImageOnly;
    self.more.symbolConfiguration=[NSImageSymbolConfiguration configurationWithPointSize:16 weight:NSFontWeightRegular];
    self.more.accessibilityLabel = @"Extensions menu"; self.more.toolTip = @"Extensions";
    self.more.hidden=slots==0;
    [self placeButton:self.more x:install && !self.add.hidden ? addWidth+BRToolbarGap : visible*(BRToolbarButtonWidth+BRToolbarGap) width:BRToolbarButtonWidth];
    self.glass.hidden=slots==0;
    self.glass.frame=NSMakeRect(BRToolbarLeading,(NSHeight(self.bounds)-BRToolbarHeight)/2,slots ? NSMaxX(self.more.frame) : 0,BRToolbarHeight);
    self.glass.contentView.frame=self.glass.bounds;
}
- (void)addClicked:(id)sender { [self.manager prepareFromWindow:[self.manager windowForNative:self.native]]; }
- (void)actionClicked:(NSButton *)sender { [self.manager performEntry:self.manager.entries[sender.identifier] window:[self.manager windowForNative:self.native] anchor:sender]; }
- (void)menuAction:(NSMenuItem *)sender { [self.manager performEntry:self.manager.entries[sender.representedObject] window:[self.manager windowForNative:self.native] anchor:self.more]; }
- (NSMenu *)menuForExtension:(NSString *)identifier {
    BREEntry *entry=self.manager.entries[identifier]; BREWindow *window=[self.manager windowForNative:self.native];
    if (!entry.context.loaded || ![self.manager liveTab:window.active]) return nil;
    NSMenu *menu=[NSMenu new];
    for (NSMenuItem *item in [entry.context actionForTab:window.active].menuItems) [menu addItem:item.copy];
    if (BRSidebarAvailable()) {
        id<BRSidebarSPI> sidebar=[entry.context sidebarForTab:window.active];
        if (sidebar.enabled) { if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem]; NSMenuItem *item=[[NSMenuItem alloc] initWithTitle:@"Open Sidebar" action:@selector(openSidebar:) keyEquivalent:@""]; item.target=self; item.representedObject=identifier; [menu addItem:item]; }
    }
    return menu.numberOfItems ? menu : nil;
}
- (void)openSidebar:(NSMenuItem *)sender {
    BREEntry *entry=self.manager.entries[sender.representedObject]; BREWindow *window=[self.manager windowForNative:self.native];
    if (!BRSidebarAvailable() || ![self.manager liveTab:window.active]) return;
    NSError *error=[self.manager showSidebar:[entry.context sidebarForTab:window.active] context:entry.context window:window userInteraction:YES];
    if (error) [self.manager reportError:error entry:entry event:@"sidebar"];
}
- (void)manage:(id)sender { if (!self.manager.disposed) self.manager.navigate(5, (__bridge void *)self.native, NULL, NULL); }
- (void)moreClicked:(NSButton *)sender {
    NSMenu *menu = [NSMenu new];
    if (self.canInstall && self.add.hidden) { NSMenuItem *install=[[NSMenuItem alloc] initWithTitle:@"Add to Broder" action:@selector(addClicked:) keyEquivalent:@""]; install.target=self; install.enabled=!self.manager.busy; [menu addItem:install]; }
    for (BREEntry *entry in [self actions]) { NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:entry.extension.displayName ?: entry.identifier action:@selector(menuAction:) keyEquivalent:@""]; item.target = self; item.representedObject = entry.identifier; item.enabled = [self.manager liveTab:[self.manager windowForNative:self.native].active]; NSMenu *extra=[self menuForExtension:entry.identifier]; if (extra) { NSMenuItem *open=item.copy; open.title=@"Open"; [extra insertItem:NSMenuItem.separatorItem atIndex:0]; [extra insertItem:open atIndex:0]; item.submenu=extra; } [menu addItem:item]; }
    if (menu.numberOfItems) [menu addItem:NSMenuItem.separatorItem];
    NSMenuItem *manage = [[NSMenuItem alloc] initWithTitle:@"Manage Extensions…" action:@selector(manage:) keyEquivalent:@""]; manage.target=self; [menu addItem:manage];
    [menu popUpMenuPositioningItem:nil atLocation:NSMakePoint(0,NSMaxY(sender.bounds)) inView:sender];
}
@end

@implementation BREManager
- (instancetype)init {
    if ((self = [super init])) {
        _entries=[NSMutableDictionary new]; _windows=[NSMutableDictionary new]; _tabs=[NSMutableDictionary new]; _orderedWindows=@[];
        _sidebars=[NSMutableDictionary new]; _toolbars=[NSMapTable weakToStrongObjectsMapTable]; _replies=[NSMutableSet new]; _options=[NSMutableDictionary new]; _installError=@"";
        _authFlows=[NSMutableArray new]; _offscreen=[NSMutableDictionary new]; _notifications=[NSMutableDictionary new]; _pages=[NSMutableArray new];
    } return self;
}
- (BREWindow *)windowForNative:(NSWindow *)native { for (BREWindow *window in self.orderedWindows) if (window.native==native) return window; return nil; }
- (BOOL)liveTab:(BRETab *)tab {
    if (!tab || self.disposed || self.tabs[tab.identifier]!=tab || !tab.window || !BRWebsite(tab.url)) return NO;
    if (tab.web && !BRWebsite(tab.web.URL ?: tab.url)) return NO;
    return !tab.web || tab.web.configuration.webExtensionController==self.controller;
}
- (void)publish {
    if (self.disposed) return;
    for (BREToolbar *toolbar in self.toolbars.objectEnumerator) [toolbar refresh];
    if (self.changed) self.changed();
}
- (NSDictionary *)snapshot {
    NSMutableArray *items=[NSMutableArray new];
    for (NSString *key in [self.entries.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        BREEntry *entry=self.entries[key]; NSMutableDictionary *item=[entry.metadata mutableCopy];
        item[@"logPath"]=[self.diagnostics pathForExtension:key] ?: (id)NSNull.null; item[@"id"]=key; item[@"enabled"]=@(entry.enabled); item[@"active"]=@(entry.enabled && entry.context.loaded); item[@"restartRequired"]=@(entry.restartRequired); item[@"error"]=entry.failure ?: @"";
        if (entry.context.errors.count) item[@"error"]=[[entry.context.errors valueForKey:@"localizedDescription"] componentsJoinedByString:@"\n"];
        [items addObject:item];
    }
    return @{@"logPath":[self.diagnostics pathForExtension:nil] ?: (id)NSNull.null,@"items":items,@"busy":@(self.busy),@"private":@NO,@"pending":self.pending ?: (id)NSNull.null,@"installError":self.installError ?: @""};
}
- (BOOL)save:(NSError **)error {
    NSMutableArray *items=[NSMutableArray new];
    for (NSString *key in [self.entries.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        BREEntry *entry=self.entries[key];
        [items addObject:@{@"id":key,@"enabled":@(entry.enabled),@"metadata":entry.metadata}];
    }
    NSData *data=[NSJSONSerialization dataWithJSONObject:@{@"version":@1,@"controller":self.storageID.UUIDString,@"items":items} options:NSJSONWritingSortedKeys error:error];
    if (items.count>100 || data.length>8*1024*1024) { if (error) *error=BRError(@"Extension registry capacity exceeded."); return NO; }
    return data && [data writeToURL:[self.directory URLByAppendingPathComponent:@"registry.json"] options:NSDataWritingAtomic error:error];
}
- (void)cancelPrepared {
    self.preparation++;
    [self.progress cancel]; self.progress=nil;
    if (self.preparedDirectory) [NSFileManager.defaultManager removeItemAtURL:self.preparedDirectory error:nil];
    self.preparedDirectory=nil; self.pending=nil; self.busy=NO;
}
- (NSMutableDictionary *)metadata:(WKWebExtension *)extension package:(NSDictionary *)package identifier:(NSString *)identifier {
    NSMutableArray *warnings=[NSMutableArray arrayWithArray:package[@"warnings"] ?: @[]];
    [warnings addObject:@"WebKit supports a subset of Chromium extension APIs. Native messaging, browser settings, sync services and automatic updates are unavailable."];
    [warnings addObject:@"Extensions run only on regular HTTP(S) tabs. Private tabs, internal pages and local files are excluded. Reload existing pages after enabling or disabling an extension."];
    for (NSError *error in extension.errors) [warnings addObject:error.localizedDescription];
    NSArray *permissions=package[@"permissions"] ?: [extension.requestedPermissions.allObjects sortedArrayUsingSelector:@selector(compare:)];
    NSArray *origins=package[@"grantableHostPermissions"] ?: @[];
    if (!BRSidebarAvailable() && ([permissions containsObject:@"sidePanel"] || extension.manifest[@"side_panel"] || extension.manifest[@"sidebar_action"])) [warnings addObject:@"This installed WebKit build does not implement sidebarAction / sidePanel. Extension sidebars cannot open on this system."];
    NSMutableArray *denied=[NSMutableArray new]; for (NSString *permission in permissions) if (![BRSupportedPermissions() containsObject:permission]) [denied addObject:permission];
    if (denied.count) [warnings addObject:[@"Requested permissions unavailable in Broder: " stringByAppendingString:[denied componentsJoinedByString:@", "]]];
    if ([package[@"optionalPermissions"] count] || [package[@"optionalHostPermissions"] count]) [warnings addObject:@"Optional permissions are not granted. Runtime permission requests are currently denied."];
    [warnings addObject:@"New tabs are appended to the tab strip. Tab positioning, opener relationships and multiple selection are unsupported."];
    NSMutableDictionary *item=[@{@"scheme":BRExtensionSchemes()[1],@"id":identifier,@"name":extension.displayName ?: package[@"name"] ?: identifier,@"version":extension.version ?: package[@"version"] ?: @"",@"description":extension.displayDescription ?: package[@"description"] ?: @"",@"enabled":@NO,@"icon":BRIcon([extension iconForSize:CGSizeMake(48,48)]) ?: (id)NSNull.null,@"permissions":permissions,@"origins":origins,@"warnings":warnings,@"error":@""} mutableCopy];
    NSArray *unsupported=@[@"nativeMessaging",@"debugger",@"proxy",@"management",@"webRequestBlocking"];
    NSMutableArray *required=[NSMutableArray new]; for (NSString *permission in permissions) if ([unsupported containsObject:permission]) [required addObject:permission];
    if (required.count) item[@"error"]=[@"Requires unsupported permissions: " stringByAppendingString:[required componentsJoinedByString:@", "]];
    if (extension.manifestVersion!=3) item[@"error"]=@"Only Manifest V3 extensions can be installed.";
    if ([item[@"error"] length]) [warnings addObject:item[@"error"]];
    if (package[@"packageSHA256"]) item[@"packageSHA256"]=package[@"packageSHA256"];
    return item;
}
- (void)acceptDirectory:(NSURL *)directory identifier:(NSString *)identifier metadata:(NSDictionary *)package completion:(void (^)(NSError *))completion {
    NSUInteger generation=self.preparation;
    __weak BREManager *weakSelf=self;
    [WKWebExtension extensionWithResourceBaseURL:directory completionHandler:^(WKWebExtension *extension,NSError *error) {
        BREManager *manager=weakSelf;
        if (!manager || manager.disposed || generation!=manager.preparation) { [NSFileManager.defaultManager removeItemAtURL:directory error:nil]; completion(BRError(@"Preparation was cancelled.")); return; }
        if (!extension) { [NSFileManager.defaultManager removeItemAtURL:directory error:nil]; completion(error ?: BRError(@"WebKit could not read this extension.")); return; }
        BRExtensionHostAccess *access=BRParseExtensionHostAccess(extension.manifest,&error);
        NSArray *grants=access ? BRResolveExtensionHostGrants(package[@"grantableHostPermissions"] ?: @[],access,&error) : nil;
        if (!grants) { [NSFileManager.defaultManager removeItemAtURL:directory error:nil]; completion(error); return; }
        NSMutableDictionary *validated=[package mutableCopy];
        validated[@"grantableHostPermissions"]=[grants valueForKey:@"string"];
        manager.preparedDirectory=directory;
        manager.pending=[manager metadata:extension package:validated identifier:identifier];
        manager.pending[@"token"]=NSUUID.UUID.UUIDString;
        [manager.diagnostics recordExtension:identifier event:@"prepare" message:@"Verified package parsed and ready for permission review."];
        NSString *reviewToken=manager.pending[@"token"];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * 60 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            BREManager *current=weakSelf;
            if (current && !current.disposed && !current.busy && current.preparation==generation && [current.pending[@"token"] isEqual:reviewToken]) { [current cancelPrepared]; [current publish]; }
        });
        completion(nil);
    }];
}
- (void)prepareFromWindow:(BREWindow *)window {
    if (self.disposed || self.busy || !window.active || ![self liveTab:window.active]) return;
    // Source comes only from the selected view's committed URL at native click.
    NSURL *url=window.active.web.URL;
    if (window.active.web.loading || ![url.scheme isEqual:@"https"] || !BRChromeWebStoreID(url.absoluteString)) return;
    [self cancelPrepared]; self.busy=YES; self.installError=@"";
    [self.diagnostics recordExtension:nil event:@"prepare" message:@"Preparing package selected from the native Chrome Web Store toolbar."];
    NSUInteger generation=self.preparation;
    self.navigate(5,(__bridge void *)window.native,NULL,NULL);
    [self publish];
    __weak BREManager *weakSelf=self;
    self.progress=BRPrepareChromeWebStorePackage(url.absoluteString,self.staging,^(NSURL *directory,NSString *identifier,NSDictionary *metadata,NSError *error) {
        BREManager *manager=weakSelf;
        if (!manager || manager.disposed || generation!=manager.preparation) { if (directory) [NSFileManager.defaultManager removeItemAtURL:directory error:nil]; return; }
        manager.progress=nil;
        if (error) { [manager.diagnostics recordExtension:nil event:@"prepare.error" message:error.localizedDescription]; manager.busy=NO; manager.installError=error.localizedDescription; [manager publish]; return; }
        [manager acceptDirectory:directory identifier:identifier metadata:metadata completion:^(NSError *parseError) {
            BREManager *current=weakSelf;
            if (!current || current.disposed || generation!=current.preparation) return;
            current.busy=NO; current.installError=parseError.localizedDescription ?: @""; [current publish];
        }];
    });
}
- (void)loadEntry:(BREEntry *)entry completion:(void (^)(NSError *))completion {
    [self loadEntry:entry startupResume:NO completion:completion];
}
- (void)loadEntry:(BREEntry *)entry startupResume:(BOOL)startupResume completion:(void (^)(NSError *))completion {
    if (self.disposed) { completion(BRError(@"Extension runtime closed.")); return; }
    NSURL *directory=[self.packages URLByAppendingPathComponent:entry.identifier isDirectory:YES];
    NSError *compatError=nil;
    if (!BRInstallCompat(directory,&compatError)) {
        entry.failure=compatError.localizedDescription ?: @"Broder could not prepare this extension's compatibility script.";
        [self.diagnostics recordExtension:entry.identifier event:@"load-error" message:entry.failure];
        completion(compatError ?: BRError(entry.failure)); return;
    }
    entry.loading=YES;
    __weak BREManager *weakSelf=self;
    [WKWebExtension extensionWithResourceBaseURL:directory completionHandler:^(WKWebExtension *extension,NSError *error) {
        BREManager *manager=weakSelf; entry.loading=NO;
        if (!manager || manager.disposed || manager.entries[entry.identifier]!=entry) { completion(BRError(@"Extension runtime closed.")); return; }
        if (!extension) { entry.failure=error.localizedDescription ?: @"WebKit could not read the installed extension."; completion(error ?: BRError(entry.failure)); return; }
        BRExtensionHostAccess *access=BRParseExtensionHostAccess(extension.manifest,&error);
        NSArray<WKWebExtensionMatchPattern *> *grants=access ? BRResolveExtensionHostGrants(entry.metadata[@"origins"],access,&error) : nil;
        if (!grants) {
            entry.failure=error.localizedDescription;
            [manager.diagnostics recordExtension:entry.identifier event:@"permissions.invalid" message:entry.failure];
            completion(error); return;
        }
        entry.metadata[@"origins"]=[grants valueForKey:@"string"];
        WKWebExtensionContext *context=[WKWebExtensionContext contextForExtension:extension];
        context.uniqueIdentifier=entry.identifier;
        NSString *scheme=[entry.metadata[@"scheme"] isEqual:BRExtensionSchemes()[1]] ? BRExtensionSchemes()[1] : BRExtensionSchemes()[0];
        context.baseURL=[NSURL URLWithString:[NSString stringWithFormat:@"%@://%@/",scheme,entry.identifier]];
        context.hasAccessToPrivateData=NO; context.inspectable=YES;
        [manager.diagnostics observeContext:context];
        context.unsupportedAPIs=[NSSet setWithArray:@[@"storage.sync",@"runtime.connectNative",@"bookmarks",@"history",@"downloads",@"sessions",@"management",@"tabs.move",@"tabs.captureVisibleTab",@"tabs.duplicate",@"tabs.group",@"tabs.ungroup",@"windows.update",@"windows.remove"]];
        if (!BRSidebarAvailable()) context.unsupportedAPIs=[context.unsupportedAPIs setByAddingObjectsFromArray:@[@"sidePanel",@"sidebarAction"]];
        NSSet *supported=BRSupportedPermissions();
        NSSet *reviewed=[NSSet setWithArray:entry.metadata[@"permissions"] ?: @[]];
        for (NSString *permission in extension.requestedPermissions) [context setPermissionStatus:[supported containsObject:permission] && [reviewed containsObject:permission] && (![permission isEqual:@"sidePanel"] || BRSidebarAvailable()) ? WKWebExtensionContextPermissionStatusGrantedExplicitly : WKWebExtensionContextPermissionStatusDeniedExplicitly forPermission:permission];
        // extension_compat.js reaches Broder through runtime.sendNativeMessage,
        // which WebKit hides without this permission. No extension that asks for
        // it itself can be installed, and no other host name is ever answered.
        [context setPermissionStatus:WKWebExtensionContextPermissionStatusGrantedExplicitly forPermission:WKWebExtensionPermissionNativeMessaging];
        // Older registries could grant unlimitedStorage without a manifest
        // request. Revoke that retired override, including persisted grants.
        if (![extension.requestedPermissions containsObject:WKWebExtensionPermissionUnlimitedStorage] || ![reviewed containsObject:WKWebExtensionPermissionUnlimitedStorage])
            [context setPermissionStatus:WKWebExtensionContextPermissionStatusDeniedExplicitly forPermission:WKWebExtensionPermissionUnlimitedStorage];
        // Replace the entire set so stale WebKit grants cannot outlive review.
        NSMutableDictionary *hostGrants=[NSMutableDictionary new];
        for (WKWebExtensionMatchPattern *pattern in grants) hostGrants[pattern]=NSDate.distantFuture;
        context.grantedPermissionMatchPatterns=hostGrants;
        // WebKit considers a controller fresh for five seconds. Restoring an
        // installed extension afterward can fire another installation event.
        // Leave a conservative margin and fail closed after slow disk parsing.
        if (startupResume && NSProcessInfo.processInfo.systemUptime-manager.controllerCreatedAt>=4.0) {
            entry.restartRequired=YES;
            entry.failure=@"Startup took too long to safely restore this extension. Restart Broder to retry; its saved data has been preserved.";
            [manager.diagnostics recordExtension:entry.identifier event:@"load.deferred" message:entry.failure];
            [manager.diagnostics forgetContext:context];
            completion(BRError(entry.failure)); [manager publish]; return;
        }
        if (![manager.controller loadExtensionContext:context error:&error]) { [manager.diagnostics recordExtension:entry.identifier event:@"load-error" message:error.localizedDescription]; [manager.diagnostics forgetContext:context]; entry.failure=error.localizedDescription ?: @"Extension loading failed."; completion(error ?: BRError(entry.failure)); return; }
        entry.extension=extension; entry.context=context; entry.failure=@""; entry.restartRequired=NO;
        NSMutableArray *warnings=[NSMutableArray new];
        // Reviews saved before Broder answered these APIs still say it does not.
        NSArray *answered=@[@"The requested identity API is not supported by Broder.",@"The requested offscreen API is not supported by Broder.",@"Compatibility of the requested idle API has not been verified in Broder.",@"Compatibility of the requested system.display API has not been verified in Broder."];
        for (NSString *warning in entry.metadata[@"warnings"]) if (![warning hasPrefix:@"Requested permissions unavailable in Broder:"] && ![answered containsObject:warning]) [warnings addObject:[warning stringByReplacingOccurrencesOfString:@"sync services, context menus and automatic updates" withString:@"sync services and automatic updates"]];
        NSMutableArray *unavailable=[NSMutableArray new]; for (NSString *permission in reviewed) if (![supported containsObject:permission] || ([permission isEqual:@"sidePanel"] && !BRSidebarAvailable())) [unavailable addObject:permission];
        if (unavailable.count) [warnings addObject:[@"Requested permissions unavailable in Broder: " stringByAppendingString:[unavailable componentsJoinedByString:@", "]]];
        if (!BRSidebarAvailable() && ([reviewed containsObject:@"sidePanel"] || extension.manifest[@"side_panel"] || extension.manifest[@"sidebar_action"])) {
            NSString *warning=@"This installed WebKit build does not implement sidebarAction / sidePanel. Extension sidebars cannot open on this system.";
            if (![warnings containsObject:warning]) [warnings addObject:warning];
            [manager.diagnostics recordExtension:entry.identifier event:@"sidebar.unavailable" message:warning];
        }
        entry.metadata[@"warnings"]=warnings;
        [manager.diagnostics recordExtension:entry.identifier event:@"load" message:@"Extension context loaded."];
        completion(nil); [manager publish];
    }];
}
- (BOOL)popupOwnsFocus {
    NSWindow *popupWindow=self.popupAction.popupWebView.window;
    return self.presentingPopup || (popupWindow && NSApp.keyWindow==popupWindow && self.popover.shown);
}
- (void)checkPopupFocusAfterTransition {
    NSPopover *popover=self.popover;
    if (!popover || self.popupFocusCheck==popover) return;
    self.popupFocusCheck=popover;
    __weak BREManager *weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        BREManager *manager=weakSelf;
        if (!manager || manager.disposed || manager.popover!=popover || manager.popupFocusCheck!=popover) return;
        manager.popupFocusCheck=nil;
        BRETab *tab=manager.popupTab;
        if ([manager liveTab:tab] && tab.window.active==tab &&
            ([manager popupOwnsFocus] || NSApp.keyWindow==tab.window.native)) return;
        [manager.diagnostics recordExtension:manager.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.focus" message:@"Closed popup after native focus moved away."];
        [manager closePopup];
        // A private window or another application can own focus without an
        // adapter. Never retain the temporary logical popup focus in that case.
        if (manager.focused==tab.window) { manager.focused=nil; [manager.controller didFocusWindow:nil]; [manager refreshSidebars]; }
    });
}
- (void)monitorPopupInteraction {
    if (!self.popover.shown || self.popupEventMonitor) return;
    __weak BREManager *weakSelf=self;
    __weak NSPopover *weakPopover=self.popover;
    self.popupEventMonitor=[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown|NSEventMaskRightMouseDown|NSEventMaskOtherMouseDown|NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        BREManager *manager=weakSelf; NSPopover *popover=weakPopover;
        if (!manager || manager.disposed || !popover || manager.popover!=popover) return event;
        if (event.type==NSEventTypeKeyDown) {
            if (event.keyCode!=53) return event;
            [manager.diagnostics recordExtension:manager.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.close" message:@"Closed popup with Escape."];
            [manager closePopup]; return nil;
        }
        NSWindow *popupWindow=manager.popupAction.popupWebView.window;
        if (event.window==popupWindow) return event;
        // Child windows can host native controls created by popup content.
        for (NSWindow *parent=event.window.parentWindow; parent; parent=parent.parentWindow) if (parent==popupWindow) return event;
        [manager.diagnostics recordExtension:manager.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.close" message:@"Closed popup after an outside click."];
        [manager closePopup]; return event;
    }];
    self.popupDeactivateObserver=[NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidResignActiveNotification object:NSApp queue:nil usingBlock:^(NSNotification *notification) {
        (void)notification;
        BREManager *manager=weakSelf; NSPopover *popover=weakPopover;
        if (!manager || manager.disposed || !popover || manager.popover!=popover) return;
        [manager.diagnostics recordExtension:manager.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.close" message:@"Closed popup because Broder became inactive."];
        [manager closePopup];
    }];
}
- (void)closePopup {
    self.popupFocusCheck=nil;
    if (self.popupEventMonitor) { [NSEvent removeMonitor:self.popupEventMonitor]; self.popupEventMonitor=nil; }
    if (self.popupDeactivateObserver) { [NSNotificationCenter.defaultCenter removeObserver:self.popupDeactivateObserver]; self.popupDeactivateObserver=nil; }
    NSPopover *popover=self.popover; self.popover=nil; popover.delegate=nil; [popover close];
    [self.popupAction closePopup];
    if (self.popupTab) for (BREEntry *entry in self.entries.allValues) [entry.context clearUserGestureInTab:self.popupTab];
    self.popupAction=nil; self.popupTab=nil;
}
- (void)reportError:(NSError *)error entry:(BREEntry *)entry event:(NSString *)event {
    if (!error || self.disposed) return;
    if (entry) entry.failure=error.localizedDescription; else self.installError=error.localizedDescription;
    [self.diagnostics recordExtension:entry.identifier event:event message:error.localizedDescription];
    [self publish];
}
- (NSMenu *)tabMenu:(BRETab *)tab {
    if (![self liveTab:tab]) return nil;
    NSMenu *menu=[NSMenu new];
    for (NSString *identifier in [self.entries.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        BREEntry *entry=self.entries[identifier]; if (!entry.enabled || !entry.context.loaded) continue;
        for (NSMenuItem *item in [entry.context menuItemsForTab:tab]) [menu addItem:item.copy];
    }
    return menu.numberOfItems ? menu : nil;
}
- (NSError *)showSidebar:(id<BRSidebarSPI>)sidebar context:(WKWebExtensionContext *)context window:(BREWindow *)window userInteraction:(BOOL)userInteraction {
    if (self.disposed || !BRSidebarAvailable()) return BRError(@"This WebKit build does not support extension sidebars.");
    if (!context || !window) return BRError(@"The sidebar context or window is no longer available.");
    BREEntry *entry=self.entries[context.uniqueIdentifier]; BRETab *tab=window.active;
    if (!self.focused || !entry || entry.context!=context || !context.loaded || ![self liveTab:tab] || self.windows[window.identifier]!=window || !sidebar || sidebar.webExtensionContext!=context || !sidebar.enabled) return BRError(@"The extension sidebar is unavailable on this tab.");
    id associated=sidebar.associatedTab;
    if (associated && associated!=tab) return BRError(@"The sidebar belongs to a different tab.");
    BREPanel *existing=self.sidebars[window.identifier];
    if (existing.sidebar==sidebar && existing.web==sidebar.webView) { existing.heading.stringValue=sidebar.title ?: entry.extension.displayName ?: @"Extension Sidebar"; return nil; }
    if (existing) [self closeSidebarForWindow:window];
    BOOL hadGesture=[context hasActiveUserGestureInTab:tab];
    if ([sidebar respondsToSelector:@selector(willOpenSidebarFromUserInteraction:)]) [sidebar willOpenSidebarFromUserInteraction:userInteraction];
    else { [sidebar willOpenSidebar]; if (!userInteraction && !hadGesture) [context clearUserGestureInTab:tab]; }
    WKWebView *web=sidebar.webView;
    if (!web || web.configuration.webExtensionController!=self.controller) { [sidebar willCloseSidebar]; return BRError(@"WebKit could not create an isolated sidebar view."); }
    // WebKit owns the sidebar view/delegates and its extension-only configuration.
    BREPanel *panel=[[BREPanel alloc] initWithFrame:NSMakeRect(0,0,360,600)]; panel.manager=self; panel.owner=window; panel.entry=entry; panel.sidebar=sidebar; panel.web=web;
    panel.heading.stringValue=sidebar.title ?: entry.extension.displayName ?: @"Extension Sidebar"; web.inspectable=YES; [panel addSubview:web]; [panel setFrameSize:panel.frame.size]; self.sidebars[window.identifier]=panel;
    [self.diagnostics recordExtension:entry.identifier event:@"sidebar" message:@"Opened extension sidebar in a regular browser window."];
    [self publish];
    if (window.native.visible) [window.native makeFirstResponder:web];
    return nil;
}
- (void)closeSidebarForWindow:(BREWindow *)window {
    BREPanel *panel=window ? self.sidebars[window.identifier] : nil; if (!panel) return;
    [self.sidebars removeObjectForKey:window.identifier];
    [panel.sidebar willCloseSidebar]; [panel.web removeFromSuperview]; [panel removeFromSuperview];
    [self.diagnostics recordExtension:panel.entry.identifier event:@"sidebar" message:@"Closed extension sidebar."];
    panel.sidebar=nil; panel.web=nil; [self publish];
}
- (void)refreshSidebars {
    for (BREPanel *panel in self.sidebars.allValues) {
        BREWindow *window=panel.owner;
        if (!self.focused || !window || self.windows[window.identifier]!=window || ![self liveTab:window.active] || !panel.entry.context.loaded) { [self closeSidebarForWindow:window]; continue; }
        id<BRSidebarSPI> current=[panel.entry.context sidebarForTab:window.active];
        if (!current.enabled) { [self closeSidebarForWindow:window]; continue; }
        NSError *error=[self showSidebar:current context:panel.entry.context window:window userInteraction:NO];
        if (error) { [self closeSidebarForWindow:window]; [self reportError:error entry:panel.entry event:@"sidebar"]; }
    }
}
- (void)_webExtensionController:(WKWebExtensionController *)controller presentSidebar:(id<BRSidebarSPI>)sidebar forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    BRETab *tab=[sidebar.associatedTab isKindOfClass:BRETab.class] ? (BRETab *)sidebar.associatedTab : nil;
    BREWindow *window=tab.window;
    if (!window && [sidebar respondsToSelector:@selector(associatedWindow)] && [sidebar.associatedWindow isKindOfClass:BREWindow.class]) window=(BREWindow *)sidebar.associatedWindow;
    if (!window) window=self.focused;
    if (!tab && BRSidebarAvailable() && [self liveTab:window.active]) sidebar=[context sidebarForTab:window.active];
    NSError *error=[self showSidebar:sidebar context:context window:window userInteraction:NO];
    if (error) [self reportError:error entry:self.entries[context.uniqueIdentifier] event:@"sidebar"];
    completion(error);
}
- (void)_webExtensionController:(WKWebExtensionController *)controller closeSidebar:(id<BRSidebarSPI>)sidebar forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    for (BREPanel *panel in self.sidebars.allValues) if (panel.entry.context==context && (panel.sidebar==sidebar || (sidebar.associatedTab && panel.owner==((BRETab *)sidebar.associatedTab).window))) [self closeSidebarForWindow:panel.owner];
    completion(nil);
}
- (void)_webExtensionController:(WKWebExtensionController *)controller didUpdateSidebar:(id<BRSidebarSPI>)sidebar forExtensionContext:(WKWebExtensionContext *)context { [self refreshSidebars]; }
- (void)_webExtensionController:(WKWebExtensionController *)controller didInvalidateSidebar:(id<BRSidebarSPI>)sidebar forExtensionContext:(WKWebExtensionContext *)context { [self refreshSidebars]; }
- (NSInteger)_webExtensionController:(WKWebExtensionController *)controller sidebarSideForExtensionContext:(WKWebExtensionContext *)context { return 1; }
- (void)popoverDidClose:(NSNotification *)notification {
    if (notification.object!=self.popover) return;
    [self.diagnostics recordExtension:self.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.close" message:@"Native popover dismissed."];
    [self closePopup];
}
- (void)performEntry:(BREEntry *)entry window:(BREWindow *)window anchor:(NSView *)anchor {
    if (self.disposed) return;
    if (!entry.context.loaded || !window.active || self.windows[window.identifier]!=window || window.active.window!=window || ![self liveTab:window.active]) { [self reportError:BRError(@"Extension actions require an active regular webpage.") entry:entry event:@"action"]; return; }
    [self closePopup];
    // An explicit toolbar action is an interaction with this browser window.
    // A popover shown by AXPress while our application is inactive otherwise
    // dismisses on its first mouse click as AppKit activates the application.
    // Never order hidden test windows, and never activate from routine sync.
    if (window.native.visible) { [NSApp activate]; [window.native makeKeyAndOrderFront:nil]; }
    // AXPress can invoke a visible toolbar while the app itself is not key.
    // The explicit native action identifies its regular owner; establish that
    // logical extension focus before the worker queries lastFocusedWindow.
    // Do not activate the application or order any native windows. The next
    // authoritative root snapshot still revokes this focus/gesture as needed.
    if (self.focused!=window) {
        BRETab *previous=self.focused.active;
        if (previous) for (BREEntry *loaded in self.entries.allValues) [loaded.context clearUserGestureInTab:previous];
        self.focused=window;
        [self.controller didFocusWindow:window];
    }
    entry.failure=@"";
    self.popupTab=window.active;
    [self.diagnostics recordExtension:entry.identifier event:@"action" message:@"Native toolbar action invoked."];
    [entry.context userGesturePerformedInTab:window.active];
    [entry.context performActionForTab:window.active];
}
- (void)openOptions:(BREEntry *)entry completion:(void (^)(NSError *))completion {
    if (!entry.context.loaded || !entry.context.optionsPageURL) { completion(BRError(@"This enabled extension has no options page.")); return; }
    NSWindow *window=self.options[entry.identifier];
    if (!window) {
        WKWebViewConfiguration *configuration=entry.context.webViewConfiguration;
        if (!configuration) { completion(BRError(@"Extension options configuration is unavailable.")); return; }
        WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,800,650) configuration:configuration];
        web.navigationDelegate=self; web.UIDelegate=self;
        window=[[NSWindow alloc] initWithContentRect:web.frame styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
        window.releasedWhenClosed=NO; window.title=entry.extension.displayName ?: @"Extension Options"; window.contentView=web; window.delegate=self;
        self.options[entry.identifier]=window;
        [web loadRequest:[NSURLRequest requestWithURL:entry.context.optionsPageURL]];
    }
    if (self.focused.native.visible) [window makeKeyAndOrderFront:nil];
    completion(nil);
}
// An extension's own page, asked for as a tab: its welcome or dashboard page.
// A regular tab never loads an extension address in its main frame, so the
// page gets a window of its own, as an options page does.
- (NSError *)openPage:(NSURL *)url entry:(BREEntry *)entry {
    WKWebViewConfiguration *configuration=entry.context.webViewConfiguration;
    if (!entry.context.loaded || !configuration) return BRError(@"The extension's page is unavailable.");
    NSUInteger open=0; for (NSWindow *page in self.pages) if ([page.identifier isEqual:entry.identifier]) open++;
    if (open>=8) return BRError(@"This extension already has eight pages open.");
    WKWebView *web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,960,720) configuration:configuration];
    web.navigationDelegate=self; web.UIDelegate=self; web.inspectable=YES;
    NSWindow *window=[[NSWindow alloc] initWithContentRect:web.frame styleMask:NSWindowStyleMaskTitled|NSWindowStyleMaskClosable|NSWindowStyleMaskMiniaturizable|NSWindowStyleMaskResizable backing:NSBackingStoreBuffered defer:NO];
    window.releasedWhenClosed=NO; window.title=entry.extension.displayName ?: @"Extension"; window.contentView=web; window.delegate=self; window.identifier=entry.identifier;
    [self.pages addObject:window];
    [self.diagnostics recordExtension:entry.identifier event:@"page" message:@"Opened one of the extension's own pages in a window."];
    [web loadRequest:[NSURLRequest requestWithURL:url]];
    if (self.focused.native.visible) { [window center]; [window makeKeyAndOrderFront:nil]; }
    return nil;
}
- (void)windowWillClose:(NSNotification *)notification {
    for (NSString *key in self.options.allKeys) if (self.options[key]==notification.object) { WKWebView *web=(WKWebView *)self.options[key].contentView; [web stopLoading]; web.navigationDelegate=nil; web.UIDelegate=nil; [self.options removeObjectForKey:key]; }
    if ([self.pages containsObject:notification.object]) { WKWebView *web=(WKWebView *)((NSWindow *)notification.object).contentView; [web stopLoading]; web.navigationDelegate=nil; web.UIDelegate=nil; [self.pages removeObject:notification.object]; }
}
- (void)webView:(WKWebView *)web decidePolicyForNavigationAction:(WKNavigationAction *)action decisionHandler:(void (^)(WKNavigationActionPolicy))completion {
    WKWebExtensionContext *context=nil;
    for (NSString *identifier in self.options) if (self.options[identifier].contentView==web) { context=self.entries[identifier].context; break; }
    for (NSWindow *page in self.pages) if (page.contentView==web) context=self.entries[page.identifier].context;
    NSString *offscreen=[self offscreenOwner:web];
    if (offscreen) context=self.entries[offscreen].context;
    NSURL *url=action.request.URL;
    BOOL own=context.loaded && [url.scheme isEqual:context.baseURL.scheme] && [url.host isEqual:context.baseURL.host];
    // An offscreen document may frame a website, which is one of Chromium's
    // reasons for having one, but it never becomes that website or opens a tab.
    if (offscreen) { completion(own || (action.targetFrame && !action.targetFrame.mainFrame && BRWebsite(url)) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel); return; }
    completion(own ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
    if (!own && BRWebsite(url) && action.targetFrame.mainFrame && self.focused) self.navigate(1,(__bridge void *)self.focused.native,NULL,(__bridge void *)url);
}
- (WKWebView *)webView:(WKWebView *)web createWebViewWithConfiguration:(WKWebViewConfiguration *)configuration forNavigationAction:(WKNavigationAction *)action windowFeatures:(WKWindowFeatures *)features {
    if (BRWebsite(action.request.URL) && self.focused && ![self offscreenOwner:web]) self.navigate(1,(__bridge void *)self.focused.native,NULL,(__bridge void *)action.request.URL);
    return nil;
}
- (NSArray<id<WKWebExtensionWindow>> *)webExtensionController:(WKWebExtensionController *)controller openWindowsForExtensionContext:(WKWebExtensionContext *)context { return self.orderedWindows; }
- (id<WKWebExtensionWindow>)webExtensionController:(WKWebExtensionController *)controller focusedWindowForExtensionContext:(WKWebExtensionContext *)context { return self.focused; }
- (void)webExtensionController:(WKWebExtensionController *)controller openNewTabUsingConfiguration:(WKWebExtensionTabConfiguration *)configuration forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(id<WKWebExtensionTab>,NSError *))completion {
    BREWindow *window=[configuration.window isKindOfClass:BREWindow.class] ? (BREWindow *)configuration.window : self.focused ?: self.orderedWindows.firstObject;
    if (window.popup) { completion(nil,BRError(@"Popup windows cannot contain additional tabs.")); return; }
    NSURL *url=configuration.url ?: [NSURL URLWithString:@"about:blank"];
    BREEntry *entry=self.entries[context.uniqueIdentifier];
    // The page is no tab, so the extension is handed none and tabs.create resolves with null.
    if (entry.context==context && [url.scheme isEqual:context.baseURL.scheme] && [url.host isEqual:context.baseURL.host]) { completion(nil,[self openPage:url entry:entry]); return; }
    if (!window || self.windows[window.identifier]!=window || !BRWebsite(url) || configuration.shouldBePinned || configuration.shouldBeMuted) { completion(nil,BRError(@"Requested tab configuration is unsupported.")); return; }
    WKWebView *web=(__bridge WKWebView *)self.navigate(configuration.shouldBeActive ? 1 : 6,(__bridge void *)window.native,NULL,(__bridge void *)url);
    if (!web) { completion(nil,BRError(@"The browser could not create this tab.")); return; }
    BRETab *tab=nil; for (BRETab *candidate in self.tabs.allValues) if (candidate.web==web) { tab=candidate; break; }
    
    completion(tab,tab ? nil : BRError(@"The browser could not create this tab."));
}
- (void)webExtensionController:(WKWebExtensionController *)controller openNewWindowUsingConfiguration:(WKWebExtensionWindowConfiguration *)configuration forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(id<WKWebExtensionWindow>,NSError *))completion {
    if (configuration.shouldBePrivate || configuration.tabs.count || configuration.tabURLs.count>1) { completion(nil,BRError(@"Only one-page regular extension windows are supported.")); return; }
    NSURL *url=configuration.tabURLs.firstObject ?: [NSURL URLWithString:@"about:blank"];
    if (!BRWebsite(url)) { completion(nil,BRError(@"This URL is not permitted.")); return; }
    NSWindow *native=(__bridge NSWindow *)self.navigate(4,(__bridge void *)self.focused.native,NULL,(__bridge void *)url);
    BREWindow *window=[self windowForNative:native]; completion(window,window ? nil : BRError(@"The browser could not create a window."));
}
- (void)webExtensionController:(WKWebExtensionController *)controller openOptionsPageForExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion { [self openOptions:self.entries[context.uniqueIdentifier] completion:completion]; }
- (void)webExtensionController:(WKWebExtensionController *)controller didUpdateAction:(WKWebExtensionAction *)action forExtensionContext:(WKWebExtensionContext *)context { [self publish]; }
- (void)webExtensionController:(WKWebExtensionController *)controller presentPopupForAction:(WKWebExtensionAction *)action forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSError *))completion {
    BRETab *tab=[action.associatedTab isKindOfClass:BRETab.class] ? (BRETab *)action.associatedTab : self.focused.active;
    if (!tab || ![self liveTab:tab] || (self.focused!=tab.window && self.popupTab!=tab) || tab.window.active!=tab || !context.loaded || !action.popupWebView) { NSError *error=BRError(@"No regular active tab for this extension action."); [self reportError:error entry:self.entries[context.uniqueIdentifier] event:@"popup"]; completion(error); return; }
    if (self.popupAction || self.popupTab!=tab) [self closePopup];
    self.popupAction=action; self.popupTab=tab;
    [self.diagnostics recordExtension:context.uniqueIdentifier event:@"popup" message:@"Presenting extension action popup."];
    WKWebView *web=action.popupWebView;
    // WebKit's popover tracks extension content size. Manage dismissal here:
    // AppKit's semitransient behavior can dismiss before a popup click reaches
    // WebKit when accessibility first gives focus to the owning browser window.
    NSPopover *popover=action.popupPopover;
    if (!popover) { [self closePopup]; NSError *error=BRError(@"WebKit could not create the extension popup."); [self reportError:error entry:self.entries[context.uniqueIdentifier] event:@"popup"]; completion(error); return; }
    popover.behavior=NSPopoverBehaviorApplicationDefined; popover.delegate=self; self.popover=popover;
    BREToolbar *toolbar=[self.toolbars objectForKey:tab.window.native]; NSView *anchor=toolbar.buttons[context.uniqueIdentifier] ?: toolbar.more;
    if (tab.window.native.visible && anchor.window) { self.presentingPopup=YES; [popover showRelativeToRect:anchor.bounds ofView:anchor preferredEdge:NSRectEdgeMinY]; [web.window makeKeyWindow]; [web.window makeFirstResponder:web]; self.presentingPopup=NO; [self monitorPopupInteraction]; }
    completion(nil);
}
- (void)webExtensionController:(WKWebExtensionController *)controller promptForPermissions:(NSSet *)permissions inTab:(id<WKWebExtensionTab>)tab forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSSet<WKWebExtensionPermission> *,NSDate * _Nullable))completion { completion([NSSet set],nil); }
- (void)webExtensionController:(WKWebExtensionController *)controller promptForPermissionToAccessURLs:(NSSet *)urls inTab:(id<WKWebExtensionTab>)tab forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSSet<NSURL *> *,NSDate * _Nullable))completion { completion([NSSet set],nil); }
- (void)webExtensionController:(WKWebExtensionController *)controller promptForPermissionMatchPatterns:(NSSet *)patterns inTab:(id<WKWebExtensionTab>)tab forExtensionContext:(WKWebExtensionContext *)context completionHandler:(void (^)(NSSet<WKWebExtensionMatchPattern *> *,NSDate * _Nullable))completion { completion([NSSet set],nil); }
- (void)webExtensionController:(WKWebExtensionController *)controller sendMessage:(id)message toApplicationWithIdentifier:(NSString *)identifier forExtensionContext:(WKWebExtensionContext *)context replyHandler:(void (^)(id,NSError *))reply {
    BREEntry *entry=self.entries[context.uniqueIdentifier];
    // The channel exists for extension_compat.js alone; Broder runs no native hosts.
    if (self.disposed || ![identifier isEqual:BRCompatHost] || !entry || entry.context!=context || !context.loaded || ![message isKindOfClass:NSDictionary.class]) { reply(nil,BRError(@"Specified native messaging host not found.")); return; }
    [self answerCompat:message entry:entry reply:reply];
}
- (void)answerCompat:(NSDictionary *)message entry:(BREEntry *)entry reply:(void (^)(id,NSError *))reply {
    NSString *method=[message[@"method"] isKindOfClass:NSString.class] ? message[@"method"] : @"";
    NSDictionary *parameters=[message[@"parameters"] isKindOfClass:NSDictionary.class] ? message[@"parameters"] : @{};
    NSString *permission=nil;
    for (NSString *candidate in @[@"identity",@"offscreen",@"idle",@"system.display",@"notifications"]) if ([method hasPrefix:[candidate stringByAppendingString:@"."]]) permission=candidate;
    // An extension's page can send these messages without the script, so the
    // permissions the user reviewed decide here, not what the script defined.
    if (!permission || ![entry.metadata[@"permissions"] containsObject:permission]) { reply(nil,BRError(@"This extension was not granted that API.")); return; }
    NSString *identifier=entry.identifier;
    if ([method isEqual:@"identity.launchWebAuthFlow"]) { [self launchAuthFlow:parameters entry:entry reply:reply]; return; }
    if ([method isEqual:@"offscreen.createDocument"]) { [self createOffscreen:parameters entry:entry reply:reply]; return; }
    if ([method isEqual:@"offscreen.closeDocument"]) {
        if (!self.offscreen[identifier]) { reply(nil,BRError(@"No current offscreen document.")); return; }
        [self closeOffscreen:identifier failure:@"The offscreen document was closed before it loaded."]; reply(@{},nil); return;
    }
    if ([method isEqual:@"offscreen.document"]) {
        BREOffscreen *document=self.offscreen[identifier];
        reply(document.web.URL ? @{@"url":document.web.URL.absoluteString,@"identifier":document.identifier} : @{},nil); return;
    }
    if ([method isEqual:@"idle.queryState"]) {
        NSDictionary *session=CFBridgingRelease(CGSessionCopyCurrentDictionary());
        double threshold=MAX(15,[parameters[@"seconds"] isKindOfClass:NSNumber.class] ? [parameters[@"seconds"] doubleValue] : 0);
        double idle=CGEventSourceSecondsSinceLastEventType(kCGEventSourceStateCombinedSessionState,kCGAnyInputEventType);
        reply(@{@"state":[session[@"CGSSessionScreenIsLocked"] boolValue] ? @"locked" : idle>=threshold ? @"idle" : @"active"},nil); return;
    }
    if ([method isEqual:@"system.display.getInfo"]) {
        // Chromium measures from the top left of the primary display.
        CGFloat top=NSMaxY(NSScreen.screens.firstObject.frame); NSMutableArray *displays=[NSMutableArray new];
        NSDictionary *(^bounds)(NSRect)=^(NSRect frame) { return @{@"left":@(NSMinX(frame)),@"top":@(top-NSMaxY(frame)),@"width":@(NSWidth(frame)),@"height":@(NSHeight(frame))}; };
        for (NSScreen *screen in NSScreen.screens) {
            CGDirectDisplayID display=[screen.deviceDescription[@"NSScreenNumber"] unsignedIntValue];
            [displays addObject:@{@"id":[NSString stringWithFormat:@"%u",display],@"name":screen.localizedName ?: @"",@"bounds":bounds(screen.frame),@"workArea":bounds(screen.visibleFrame),@"isPrimary":@(screen==NSScreen.screens.firstObject),@"isInternal":@(CGDisplayIsBuiltin(display)!=0),@"isEnabled":@YES,@"rotation":@(CGDisplayRotation(display)),@"dpiX":@(72*screen.backingScaleFactor),@"dpiY":@(72*screen.backingScaleFactor),@"mirroringSourceId":@"",@"overscan":@{@"left":@0,@"top":@0,@"right":@0,@"bottom":@0}}];
        }
        reply(@{@"displays":displays},nil); return;
    }
    // Broder keeps an extension's notifications in its log and does not show them yet.
    NSMutableOrderedSet<NSString *> *shown=self.notifications[identifier] ?: (self.notifications[identifier]=[NSMutableOrderedSet new]);
    NSString *notification=[parameters[@"identifier"] isKindOfClass:NSString.class] ? parameters[@"identifier"] : @"";
    if ([method isEqual:@"notifications.create"] && notification.length && notification.length<=512) {
        [shown removeObject:notification]; [shown addObject:notification];
        while (shown.count>64) [shown removeObjectAtIndex:0];
        NSString *title=[parameters[@"title"] isKindOfClass:NSString.class] ? parameters[@"title"] : @"", *text=[parameters[@"message"] isKindOfClass:NSString.class] ? parameters[@"message"] : @"";
        [self.diagnostics recordExtension:identifier event:@"notification" message:[NSString stringWithFormat:@"%@: %@",title,text]];
        reply(@{},nil); return;
    }
    if ([method isEqual:@"notifications.clear"]) { BOOL cleared=[shown containsObject:notification]; [shown removeObject:notification]; reply(@{@"cleared":@(cleared)},nil); return; }
    if ([method isEqual:@"notifications.getAll"]) { reply(@{@"identifiers":shown.array},nil); return; }
    if ([method isEqual:@"notifications.getPermissionLevel"]) { reply(@{@"level":@"granted"},nil); return; }
    reply(nil,BRError(@"Broder does not answer that request."));
}
- (void)launchAuthFlow:(NSDictionary *)parameters entry:(BREEntry *)entry reply:(void (^)(id,NSError *))reply {
    NSURL *url=[parameters[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:parameters[@"url"]] : nil;
    if (![@[@"http",@"https"] containsObject:url.scheme.lowercaseString] || !url.host.length) { reply(nil,BRError(@"The authorization page must be an HTTP(S) address.")); return; }
    // A silent attempt needs a page that redirects by itself. Broder only shows the page.
    if (![parameters[@"interactive"] isEqual:@YES]) { reply(nil,BRError(@"User interaction required.")); return; }
    for (BREAuthFlow *open in self.authFlows) if ([open.extension isEqual:entry.identifier]) { reply(nil,BRError(@"This extension already has a sign-in window open.")); return; }
    NSSet *before=[NSSet setWithArray:self.orderedWindows];
    BREWindow *owner=self.focused ?: self.orderedWindows.firstObject;
    id native=(__bridge id)self.navigate(7,(__bridge void *)owner.native,NULL,(__bridge void *)url);
    BREWindow *window=[native isKindOfClass:NSWindow.class] ? [self windowForNative:native] : nil;
    BRETab *tab=window.active ?: window.tabs.firstObject;
    // The flow closes its tab when it ends, so it must own a window it opened.
    if (!tab || [before containsObject:window]) { reply(nil,BRError(@"The browser could not open a sign-in window.")); return; }
    BREAuthFlow *flow=[BREAuthFlow new]; flow.extension=entry.identifier; flow.tab=tab.identifier; flow.reply=reply;
    flow.host=[entry.identifier stringByAppendingString:@".chromiumapp.org"];
    [self.authFlows addObject:flow];
    [self.diagnostics recordExtension:entry.identifier event:@"identity" message:@"Opened a sign-in window for the extension."];
    if (self.authKeepAlive) return;
    // WebKit stops an idle worker after 30 seconds, and the worker waiting for
    // this sign-in receives no events while the user types. Asking for its
    // background content restarts that countdown without running anything.
    __weak BREManager *weakSelf=self;
    self.authKeepAlive=[NSTimer timerWithTimeInterval:15 repeats:YES block:^(NSTimer *timer) {
        BREManager *manager=weakSelf;
        if (!manager || manager.disposed) { [timer invalidate]; return; }
        for (BREAuthFlow *waiting in manager.authFlows) [manager.entries[waiting.extension].context loadBackgroundContentWithCompletionHandler:^(NSError *error) { (void)error; }];
    }];
    [NSRunLoop.mainRunLoop addTimer:self.authKeepAlive forMode:NSRunLoopCommonModes];
}
- (void)finishAuthFlow:(BREAuthFlow *)flow url:(NSURL *)url failure:(NSString *)failure {
    if (![self.authFlows containsObject:flow]) return;
    [self.authFlows removeObject:flow];
    if (!self.authFlows.count) { [self.authKeepAlive invalidate]; self.authKeepAlive=nil; }
    // The redirect address carries the sign-in's secret and is never logged.
    [self.diagnostics recordExtension:flow.extension event:@"identity" message:url ? @"The sign-in window reached the extension's redirect address." : failure];
    flow.reply(url ? @{@"url":url.absoluteString} : nil,url ? nil : BRError(failure));
    // WebKit may still be asking about this tab's navigation, so close it afterwards.
    NSString *identifier=flow.tab; __weak BREManager *weakSelf=self;
    dispatch_async(dispatch_get_main_queue(), ^{
        BREManager *manager=weakSelf; BRETab *tab=manager.tabs[identifier];
        if (manager && !manager.disposed && tab.window.native) manager.navigate(3,(__bridge void *)tab.window.native,(__bridge void *)identifier,NULL);
    });
}
- (void)createOffscreen:(NSDictionary *)parameters entry:(BREEntry *)entry reply:(void (^)(id,NSError *))reply {
    if (self.offscreen[entry.identifier]) { reply(nil,BRError(@"Only a single offscreen document may be created.")); return; }
    NSURL *base=entry.context.baseURL;
    NSURL *url=[parameters[@"url"] isKindOfClass:NSString.class] ? [NSURL URLWithString:parameters[@"url"] relativeToURL:base].absoluteURL : nil;
    WKWebViewConfiguration *configuration=entry.context.webViewConfiguration;
    if (!configuration || !url || ![url.scheme isEqual:base.scheme] || ![url.host isEqual:base.host]) { reply(nil,BRError(@"Invalid URL.")); return; }
    BREOffscreen *document=[BREOffscreen new]; document.identifier=NSUUID.UUID.UUIDString; document.loaded=reply;
    document.web=[[WKWebView alloc] initWithFrame:NSMakeRect(0,0,800,600) configuration:configuration];
    document.web.navigationDelegate=self; document.web.UIDelegate=self; document.web.inspectable=YES;
    self.offscreen[entry.identifier]=document;
    [self.diagnostics recordExtension:entry.identifier event:@"offscreen" message:@"Opened the extension's offscreen document."];
    [document.web loadRequest:[NSURLRequest requestWithURL:url]];
}
- (void)closeOffscreen:(NSString *)identifier failure:(NSString *)failure {
    BREOffscreen *document=self.offscreen[identifier]; if (!document) return;
    [self.offscreen removeObjectForKey:identifier];
    document.web.navigationDelegate=nil; document.web.UIDelegate=nil; [document.web stopLoading];
    [self.diagnostics recordExtension:identifier event:@"offscreen" message:@"Closed the extension's offscreen document."];
    if (document.loaded) { void (^loaded)(id,NSError *)=document.loaded; document.loaded=nil; loaded(nil,BRError(failure)); }
}
- (NSString *)offscreenOwner:(WKWebView *)web { for (NSString *identifier in self.offscreen) if (self.offscreen[identifier].web==web) return identifier; return nil; }
// Chromium answers createDocument once the document has loaded, which is when
// an extension expects the document's message listeners to exist.
- (void)webView:(WKWebView *)web didFinishNavigation:(WKNavigation *)navigation {
    BREOffscreen *document=self.offscreen[[self offscreenOwner:web] ?: @""];
    if (document.loaded) { void (^loaded)(id,NSError *)=document.loaded; document.loaded=nil; loaded(@{},nil); }
}
- (void)webView:(WKWebView *)web didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self closeOffscreen:[self offscreenOwner:web] failure:@"The offscreen document could not be loaded."]; }
- (void)webView:(WKWebView *)web didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error { [self closeOffscreen:[self offscreenOwner:web] failure:@"The offscreen document could not be loaded."]; }
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)web { [self closeOffscreen:[self offscreenOwner:web] failure:@"The offscreen document stopped."]; }
@end

static BOOL BRIdentifier(id value) {
    if (![value isKindOfClass:NSString.class] || [value length]!=32) return NO;
    return [value rangeOfCharacterFromSet:[[NSCharacterSet characterSetWithCharactersInString:@"abcdefghijklmnop"] invertedSet]].location==NSNotFound;
}
static void BRCloseOptions(BREManager *manager, BREEntry *entry) {
    for (NSWindow *page in manager.pages.copy) if ([page.identifier isEqual:entry.identifier]) {
        WKWebView *web=(WKWebView *)page.contentView;
        [web stopLoading]; web.navigationDelegate=nil; web.UIDelegate=nil; page.delegate=nil;
        [page close]; [manager.pages removeObject:page];
    }
    NSWindow *window=manager.options[entry.identifier];
    if (!window) return;
    WKWebView *web=(WKWebView *)window.contentView;
    [web stopLoading]; web.navigationDelegate=nil; web.UIDelegate=nil; window.delegate=nil;
    [window close]; [manager.options removeObjectForKey:entry.identifier];
}
static BOOL BRUnload(BREManager *manager, BREEntry *entry, NSError **error) {
    for (BREPanel *panel in manager.sidebars.allValues) if (panel.entry==entry) [manager closeSidebarForWindow:panel.owner];
    [manager.diagnostics recordExtension:entry.identifier event:@"unload" message:@"Unloading extension context."];
    [manager.diagnostics forgetContext:entry.context];
    [manager closePopup]; BRCloseOptions(manager,entry);
    for (BREAuthFlow *flow in manager.authFlows.copy) if ([flow.extension isEqual:entry.identifier]) [manager finishAuthFlow:flow url:nil failure:@"The extension stopped before its sign-in finished."];
    [manager closeOffscreen:entry.identifier failure:@"The extension stopped."]; [manager.notifications removeObjectForKey:entry.identifier];
    if (entry.context.loaded && ![manager.controller unloadExtensionContext:entry.context error:error]) return NO;
    entry.context=nil; entry.extension=nil; return YES;
}
void *broder_extensions_create(void *profileURL, void *dataStore, BroderExtensionsChanged changed, BroderExtensionsNavigate navigate) {
    NSCAssert(NSThread.isMainThread,@"Extension runtime is main-thread only");
    if (!profileURL || !dataStore || !navigate) return NULL;
    BREManager *manager=[BREManager new]; manager.changed=changed; manager.navigate=navigate;
    manager.directory=[(__bridge NSURL *)profileURL URLByAppendingPathComponent:@"Extensions" isDirectory:YES];
    manager.packages=[manager.directory URLByAppendingPathComponent:@"Packages" isDirectory:YES];
    manager.staging=[manager.directory URLByAppendingPathComponent:@"Staging" isDirectory:YES];
    NSError *error;
    if (!BRDirectory(manager.directory,&error) || !BRDirectory(manager.packages,&error) || !BRDirectory(manager.staging,&error)) return NULL;
    manager.diagnostics=[[BRExtensionDiagnostics alloc] initWithDirectoryURL:manager.directory];
    __weak BREManager *weakManager=manager;
    manager.diagnostics.errorsDidChange=^(NSString *identifier) { (void)identifier; BREManager *current=weakManager; if (!current || current.disposed) return; [current publish]; };
    // Staged candidates are never loaded on startup; consent does not survive a crash.
    for (NSURL *child in [NSFileManager.defaultManager contentsOfDirectoryAtURL:manager.staging includingPropertiesForKeys:nil options:0 error:nil]) [NSFileManager.defaultManager removeItemAtURL:child error:nil];
    NSURL *registry=[manager.directory URLByAppendingPathComponent:@"registry.json"];
    NSDictionary *saved=nil;
    NSDictionary *attributes=[NSFileManager.defaultManager attributesOfItemAtPath:registry.path error:nil];
    if (attributes && (![attributes[NSFileType] isEqual:NSFileTypeRegular] || [attributes[NSFileSize] unsignedLongLongValue]>8*1024*1024)) return NULL;
    NSData *data=[NSData dataWithContentsOfURL:registry];
    if (attributes && !data) return NULL;
    if (data) {
        saved=[NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
        if (![saved isKindOfClass:NSDictionary.class] || ![saved[@"version"] isEqual:@1] || ![saved[@"controller"] isKindOfClass:NSString.class] || ![saved[@"items"] isKindOfClass:NSArray.class] || [saved[@"items"] count]>100) return NULL;
        manager.storageID=[[NSUUID alloc] initWithUUIDString:saved[@"controller"]]; if (!manager.storageID) return NULL;
    } else manager.storageID=NSUUID.UUID;
    WKWebsiteDataStore *store=(__bridge WKWebsiteDataStore *)dataStore;
    [WKWebExtensionMatchPattern registerCustomURLScheme:BRExtensionSchemes()[1]];
    WKWebExtensionControllerConfiguration *configuration=store.persistent ? [WKWebExtensionControllerConfiguration configurationWithIdentifier:manager.storageID] : WKWebExtensionControllerConfiguration.nonPersistentConfiguration;
    configuration.defaultWebsiteDataStore=store;
    // This configuration is the base of extension pages alone: popups, options,
    // sidebars and offscreen documents. Ordinary, internal and private browser
    // web views never use it. A worker gets the same script from its loader.
    WKWebViewConfiguration *extensionConfiguration=configuration.webViewConfiguration;
    [extensionConfiguration.userContentController addUserScript:[[WKUserScript alloc] initWithSource:[NSString stringWithUTF8String:BRCompatScript] injectionTime:WKUserScriptInjectionTimeAtDocumentStart forMainFrameOnly:NO]];
    if (BRSidebarAvailable()) [extensionConfiguration.preferences _setEnabled:YES forFeature:BRSidebarFeature()];
    configuration.webViewConfiguration=extensionConfiguration;
    manager.controllerCreatedAt=NSProcessInfo.processInfo.systemUptime;
    manager.controller=[[WKWebExtensionController alloc] initWithConfiguration:configuration]; manager.controller.delegate=manager;
    for (id record in saved[@"items"]) {
        if (![record isKindOfClass:NSDictionary.class] || !BRIdentifier(record[@"id"]) || ![record[@"metadata"] isKindOfClass:NSDictionary.class] || ![record[@"enabled"] isKindOfClass:NSNumber.class] || manager.entries[record[@"id"]]) { manager.controller.delegate=nil; return NULL; }
        NSDictionary *metadata=record[@"metadata"];
        if (![metadata[@"origins"] isKindOfClass:NSArray.class] || ![metadata[@"permissions"] isKindOfClass:NSArray.class] || ![metadata[@"warnings"] isKindOfClass:NSArray.class]) { manager.controller.delegate=nil; return NULL; }
        for (id origin in metadata[@"origins"]) if (![origin isKindOfClass:NSString.class]) { manager.controller.delegate=nil; return NULL; }
        BREEntry *entry=[BREEntry new]; entry.identifier=record[@"id"]; entry.metadata=[metadata mutableCopy]; entry.enabled=[record[@"enabled"] boolValue]; manager.entries[entry.identifier]=entry;
        id unlimited=record[@"storageQuotaUnlimited"];
        if (unlimited && (![unlimited isKindOfClass:NSNumber.class] || CFGetTypeID((__bridge CFTypeRef)unlimited)!=CFBooleanGetTypeID())) { manager.controller.delegate=nil; return NULL; }
        // Validate the retired field for migration, but never restore its grant.
        // The save below drops it without touching extension storage.
        NSURL *directory=[manager.packages URLByAppendingPathComponent:entry.identifier isDirectory:YES];
        struct stat status;
        if (lstat(directory.fileSystemRepresentation,&status)!=0 || !S_ISDIR(status.st_mode) || S_ISLNK(status.st_mode)) { entry.enabled=NO; entry.failure=@"The installed extension package is missing or unsafe."; }
    }
    if (![manager save:&error]) { manager.controller.delegate=nil; return NULL; }
    for (BREEntry *entry in manager.entries.allValues) if (entry.enabled) [manager loadEntry:entry startupResume:YES completion:^(NSError *loadError) { if (loadError) { entry.failure=loadError.localizedDescription; [manager publish]; } }];
    return (__bridge_retained void *)manager;
}
void broder_extensions_destroy(void *pointer) {
    if (!pointer) return;
    BREManager *manager=(__bridge_transfer BREManager *)pointer;
    manager.disposed=YES; manager.changed=NULL; [manager cancelPrepared]; [manager closePopup];
    for (BREReply *reply in manager.replies.allObjects) [reply finish:nil error:BRError(@"Extension runtime closed.")];
    for (BREEntry *entry in manager.entries.allValues) BRUnload(manager,entry,NULL);
    [manager.authKeepAlive invalidate]; manager.authKeepAlive=nil;
    [manager.diagnostics close]; manager.controller.delegate=nil;
    for (BREToolbar *toolbar in manager.toolbars.objectEnumerator) { toolbar.manager=nil; toolbar.glass.effectIsInteractive=NO; toolbar.add.enabled=NO; toolbar.more.enabled=NO; for (NSButton *button in toolbar.buttons.allValues) button.enabled=NO; }
    [manager.entries removeAllObjects]; [manager.tabs removeAllObjects]; [manager.windows removeAllObjects]; manager.orderedWindows=@[]; manager.focused=nil;
}
void *broder_extensions_controller(void *pointer) { return (__bridge void *)((__bridge BREManager *)pointer).controller; }
void broder_extensions_sync(void *pointer, void *snapshot) {
    BREManager *manager=(__bridge BREManager *)pointer;
    if (!manager || manager.disposed || ![(__bridge id)snapshot isKindOfClass:NSArray.class]) return;
    NSDictionary *oldWindows=[manager.windows copy], *oldTabs=[manager.tabs copy];
    BREWindow *oldFocused=manager.focused;
    NSMutableDictionary *oldActive=[NSMutableDictionary new], *oldLocations=[NSMutableDictionary new], *changed=[NSMutableDictionary new];
    for (BREWindow *window in oldWindows.allValues) {
        oldActive[window.identifier]=window.active ?: (id)NSNull.null;
        for (NSUInteger i=0;i<window.tabs.count;i++) oldLocations[window.tabs[i].identifier]=@[window,@(i)];
    }
    NSMutableDictionary *windows=[NSMutableDictionary new], *tabs=[NSMutableDictionary new]; NSMutableArray *ordered=[NSMutableArray new]; BREWindow *focused=nil;
    for (id record in (__bridge NSArray *)snapshot) {
        if (![record isKindOfClass:NSDictionary.class] || ![record[@"id"] isKindOfClass:NSString.class] || ![record[@"native"] isKindOfClass:NSWindow.class] || ![record[@"tabs"] isKindOfClass:NSArray.class] || windows[record[@"id"]]) continue;
        BREWindow *window=oldWindows[record[@"id"]] ?: [BREWindow new]; window.identifier=record[@"id"]; window.manager=manager; window.native=record[@"native"];
        window.popup=[record[@"popup"] boolValue];
        NSMutableArray *children=[NSMutableArray new];
        for (id child in record[@"tabs"]) {
            if (![child isKindOfClass:NSDictionary.class] || ![child[@"id"] isKindOfClass:NSString.class] || tabs[child[@"id"]]) continue;
            NSString *address=[child[@"url"] isKindOfClass:NSString.class] ? child[@"url"] : nil;
            NSURL *url=address ? [NSURL URLWithString:address.length ? address : @"about:blank"] : nil; WKWebView *web=BRValue(child[@"web"]);
            // WebKit discards every tab of a window whose active tab is missing from
            // its tab list. A tab extensions may not see (an internal page, a foreign
            // or private view) therefore keeps its place, without page, address or title.
            if (!BRWebsite(url) || (web && (![web isKindOfClass:WKWebView.class] || web.configuration.webExtensionController!=manager.controller || !BRWebsite(web.URL ?: url)))) { url=nil; web=nil; }
            BRETab *tab=oldTabs[child[@"id"]] ?: [BRETab new];
            NSString *title=url && [child[@"title"] isKindOfClass:NSString.class] ? child[@"title"] : @"";
            NSUInteger properties=0;
            if (tab.url!=url && ![tab.url isEqual:url]) properties|=WKWebExtensionTabChangedPropertiesURL;
            if (![tab.title isEqual:title]) properties|=WKWebExtensionTabChangedPropertiesTitle;
            if (tab.loading!=web.loading) properties|=WKWebExtensionTabChangedPropertiesLoading;
            tab.identifier=child[@"id"]; tab.manager=manager; tab.window=window; tab.web=web; tab.url=url; tab.title=title; tab.loading=web.loading;
            tabs[tab.identifier]=tab; [children addObject:tab]; if (properties) changed[tab.identifier]=@(properties);
        }
        window.tabs=children; id selected=BRValue(record[@"selected"]); window.active=[selected isKindOfClass:NSString.class] ? tabs[selected] : nil;
        if (window.active.window!=window) window.active=nil;
        windows[window.identifier]=window; [ordered addObject:window]; if ([record[@"focused"] boolValue]) focused=window;
    }
    manager.windows=windows; manager.tabs=tabs; manager.orderedWindows=ordered;
    if (!focused && [manager liveTab:manager.popupTab] && manager.popupTab.window.active==manager.popupTab) {
        if ([manager popupOwnsFocus]) focused=manager.popupTab.window;
        else if (manager.popover.shown && !NSApp.keyWindow) {
            // AppKit resigns the owner before making the popup key. Preserve
            // this one transition, then validate its destination next turn.
            focused=manager.popupTab.window;
            [manager checkPopupFocusAfterTransition];
        }
    }
    manager.focused=focused;
    if (manager.popupTab && (!focused || ![manager liveTab:manager.popupTab] || manager.popupTab.window.active!=manager.popupTab || manager.popupTab.window!=focused)) {
        [manager.diagnostics recordExtension:manager.popupAction.webExtensionContext.uniqueIdentifier event:@"popup.focus" message:@"Closed popup because its regular active tab or focused window changed."];
        [manager closePopup];
    }
    for (BREWindow *window in oldWindows.allValues) {
        BRETab *previous=BRValue(oldActive[window.identifier]);
        if (previous && (((BREWindow *)windows[window.identifier]).active!=previous || !focused || oldFocused!=focused)) for (BREEntry *entry in manager.entries.allValues) [entry.context clearUserGestureInTab:previous];
    }
    for (BREWindow *window in ordered) if (!oldWindows[window.identifier]) [manager.controller didOpenWindow:window];
    for (BRETab *tab in tabs.allValues) {
        NSArray *location=oldLocations[tab.identifier];
        if (!oldTabs[tab.identifier]) [manager.controller didOpenTab:tab];
        else if (location && (location[0]!=tab.window || [location[1] unsignedIntegerValue]!=[tab.window.tabs indexOfObjectIdenticalTo:tab])) [manager.controller didMoveTab:tab fromIndex:[location[1] unsignedIntegerValue] inWindow:location[0]];
        if (changed[tab.identifier]) [manager.controller didChangeTabProperties:[changed[tab.identifier] unsignedIntegerValue] forTab:tab];
    }
    for (BRETab *tab in oldTabs.allValues) if (!tabs[tab.identifier]) [manager.controller didCloseTab:tab windowIsClosing:windows[tab.window.identifier]==nil];
    for (BREWindow *window in oldWindows.allValues) if (!windows[window.identifier]) [manager.controller didCloseWindow:window];
    for (BREWindow *window in ordered) if (window.active && BRValue(oldActive[window.identifier])!=window.active) [manager.controller didActivateTab:window.active previousActiveTab:BRValue(oldActive[window.identifier])];
    if (oldFocused!=focused) [manager.controller didFocusWindow:focused];
    // Chromium's wording, which extensions match to tell a cancelled sign-in from a failed one.
    for (BREAuthFlow *flow in manager.authFlows.copy) if (!tabs[flow.tab]) [manager finishAuthFlow:flow url:nil failure:@"The user did not approve access."];
    [manager refreshSidebars];
    for (BREToolbar *toolbar in manager.toolbars.objectEnumerator) [toolbar refresh];
}
void *broder_extensions_toolbar(void *pointer, void *native) {
    BREManager *manager=(__bridge BREManager *)pointer; NSWindow *window=(__bridge NSWindow *)native;
    if (!manager || manager.disposed || !window) return NULL;
    BREToolbar *toolbar=[manager.toolbars objectForKey:window];
    if (!toolbar) { toolbar=[[BREToolbar alloc] initWithFrame:NSMakeRect(0,0,BRToolbarWidth(1),40)]; toolbar.manager=manager; toolbar.native=window; [manager.toolbars setObject:toolbar forKey:window]; }
    [toolbar refresh]; return (__bridge_retained void *)toolbar;
}
double broder_extensions_toolbar_width(void *pointer, void *native) {
    BREManager *manager=(__bridge BREManager *)pointer;
    BREToolbar *toolbar=[manager.toolbars objectForKey:(__bridge NSWindow *)native];
    return toolbar ? [toolbar desiredWidth] : BRToolbarWidth(1);
}
void broder_extensions_request(void *pointer, void *methodPointer, void *paramsPointer, void *token, BroderExtensionsReply callback) {
    BREManager *manager=(__bridge BREManager *)pointer; NSString *method=(__bridge NSString *)methodPointer; NSDictionary *params=(__bridge NSDictionary *)paramsPointer;
    BREReply *reply=[BREReply new]; reply.token=token; reply.callback=callback; reply.manager=manager;
    if (!callback) return;
    if (!manager || manager.disposed) { [reply finish:nil error:BRError(@"Extension runtime closed.")]; return; }
    [manager.replies addObject:reply];
    if ([method isEqual:@"extensions.revealLog"]) {
        NSString *identifier=nil;
        if (BRKeys(params,@[@"id"]) && BRIdentifier(params[@"id"]) && manager.entries[params[@"id"]]) identifier=params[@"id"];
        else if (!BRKeys(params,@[])) { [reply finish:nil error:BRError(@"Invalid extension log request.")]; return; }
        NSError *error=nil; BOOL revealed=[manager.diagnostics revealExtension:identifier error:&error]; [reply finish:@{} error:revealed ? nil : error ?: BRError(@"The log file is unavailable.")]; return;
    }
    if ([method isEqual:@"extensions.get"] && BRKeys(params,@[])) { [reply finish:[manager snapshot] error:nil]; return; }
    if ([method isEqual:@"extensions.cancel"] && BRKeys(params,@[@"token"]) && [params[@"token"] isKindOfClass:NSString.class]) {
        if (![params[@"token"] isEqual:manager.pending[@"token"]] || manager.busy) { [reply finish:nil error:BRError(@"This review is no longer available.")]; return; }
        [manager cancelPrepared]; [manager publish]; [reply finish:@{} error:nil]; return;
    }
    if ([method isEqual:@"extensions.install"] && BRKeys(params,@[@"token"]) && [params[@"token"] isKindOfClass:NSString.class]) {
        if (manager.busy || !manager.preparedDirectory || ![params[@"token"] isEqual:manager.pending[@"token"]]) { [reply finish:nil error:BRError(@"This review is no longer available.")]; return; }
        if ([manager.pending[@"error"] length]) { [reply finish:nil error:BRError(manager.pending[@"error"])]; return; }
        if (manager.entries.count>=100) { [reply finish:nil error:BRError(@"At most 100 extensions can be installed.")]; return; }
        NSString *identifier=manager.pending[@"id"];
        [manager.diagnostics recordExtension:identifier event:@"install" message:@"Installing extension after permission review."];
        if (!BRIdentifier(identifier) || manager.entries[identifier]) { [reply finish:nil error:BRError(@"This extension is already installed.")]; return; }
        NSError *error; NSURL *destination=[manager.packages URLByAppendingPathComponent:identifier isDirectory:YES];
        if (![NSFileManager.defaultManager moveItemAtURL:manager.preparedDirectory toURL:destination error:&error]) { [reply finish:nil error:error]; return; }
        BREEntry *entry=[BREEntry new]; entry.identifier=identifier; entry.metadata=[manager.pending mutableCopy]; [entry.metadata removeObjectForKey:@"token"]; entry.enabled=NO;
        manager.entries[identifier]=entry; manager.preparedDirectory=nil; manager.pending=nil; manager.busy=YES;
        if (![manager save:&error]) { [manager.entries removeObjectForKey:identifier]; [NSFileManager.defaultManager removeItemAtURL:destination error:nil]; manager.busy=NO; [reply finish:nil error:error]; [manager publish]; return; }
        __weak BREManager *weakManager=manager;
        [manager loadEntry:entry completion:^(NSError *loadError) {
            BREManager *current=weakManager; if (!current || current.disposed) { [reply finish:nil error:BRError(@"Extension runtime closed.")]; return; }
            current.busy=NO; entry.enabled=loadError==nil; NSError *saveError;
            if (![current save:&saveError]) { BRUnload(current,entry,NULL); entry.enabled=NO; entry.failure=saveError.localizedDescription; }
            current.installError=(loadError ?: saveError).localizedDescription ?: @"";
            [current.diagnostics recordExtension:entry.identifier event:@"install" message:(loadError ?: saveError).localizedDescription ?: @"Extension installed and enabled."];
            [reply finish:[current snapshot] error:loadError ?: saveError]; [current publish];
        }];
        [manager publish]; return;
    }
    BOOL enable=[method isEqual:@"extensions.setEnabled"];
    if ((enable && BRKeys(params,@[@"id",@"enabled"]) && [params[@"enabled"] isKindOfClass:NSNumber.class] && CFGetTypeID((__bridge CFTypeRef)params[@"enabled"])==CFBooleanGetTypeID()) || (([method isEqual:@"extensions.remove"] || [method isEqual:@"extensions.options"]) && BRKeys(params,@[@"id"]))) {
        if (!BRIdentifier(params[@"id"])) { [reply finish:nil error:BRError(@"Invalid extension identifier.")]; return; }
        BREEntry *entry=manager.entries[params[@"id"]];
        if (!entry || entry.loading || manager.busy) { [reply finish:nil error:BRError(@"The extension is unavailable or busy.")]; return; }
        if ([method isEqual:@"extensions.options"]) { [manager openOptions:entry completion:^(NSError *error) { [reply finish:@{} error:error]; }]; return; }
        if (enable && [params[@"enabled"] boolValue]) {
            if (entry.context.loaded || entry.restartRequired) { [reply finish:[manager snapshot] error:nil]; return; }
            // WebKit currently reports every late load on an existing controller
            // as runtime.onInstalled({reason:"install"}), including re-enables.
            // Extensions may clear authentication in that handler. Persist the
            // requested state and load only with the fresh controller at startup.
            BOOL previousEnabled=entry.enabled; NSString *previousFailure=entry.failure;
            entry.enabled=YES; entry.restartRequired=YES; entry.failure=@"";
            NSError *error=nil;
            if (![manager save:&error]) { entry.enabled=previousEnabled; entry.restartRequired=NO; entry.failure=previousFailure; [reply finish:nil error:error]; return; }
            [manager.diagnostics recordExtension:entry.identifier event:@"enable.pending" message:@"Extension will enable after restarting Broder, preserving its stored data."];
            [reply finish:[manager snapshot] error:nil]; [manager publish]; return;
        }
        NSError *error; BOOL wasEnabled=entry.enabled; BOOL requiredRestart=entry.restartRequired;
        [manager.diagnostics recordExtension:entry.identifier event:enable ? @"disable" : @"remove" message:enable ? @"Disabling extension." : @"Removing extension and its stored data."];
        // Persist disabled/removed state before releasing code, so a crash cannot re-enable it.
        entry.enabled=NO; entry.restartRequired=NO; if (!enable) [manager.entries removeObjectForKey:entry.identifier];
        if (![manager save:&error]) { entry.enabled=wasEnabled; entry.restartRequired=requiredRestart; manager.entries[entry.identifier]=entry; [reply finish:nil error:error]; return; }
        if (!BRUnload(manager,entry,&error)) { entry.failure=error.localizedDescription; manager.entries[entry.identifier]=entry; [manager save:nil]; [reply finish:nil error:error]; [manager publish]; return; }
        if (!enable) {
            [NSFileManager.defaultManager removeItemAtURL:[manager.packages URLByAppendingPathComponent:entry.identifier] error:&error];
            if (error) { [reply finish:nil error:error]; [manager publish]; return; }
            manager.busy=YES; __weak BREManager *weakManager=manager;
            // Unloading above already releases the in-memory session store.
            // Asking WebKit to delete session data after its context is gone
            // produces SessionStorageFailed; remove the remaining disk stores.
            NSSet *persistentTypes=[NSSet setWithObjects:WKWebExtensionDataTypeLocal,WKWebExtensionDataTypeSynchronized,nil];
            [manager.controller fetchDataRecordsOfTypes:persistentTypes completionHandler:^(NSArray<WKWebExtensionDataRecord *> *records) {
                BREManager *current=weakManager; if (!current || current.disposed) { [reply finish:nil error:BRError(@"Extension runtime closed.")]; return; }
                NSMutableArray *matching=[NSMutableArray new]; for (WKWebExtensionDataRecord *record in records) if ([record.uniqueIdentifier isEqual:entry.identifier]) [matching addObject:record];
                NSMutableSet *present=[NSMutableSet new]; for (WKWebExtensionDataRecord *record in matching) [present unionSet:record.containedDataTypes]; [present intersectSet:persistentTypes];
                [current.controller removeDataOfTypes:present fromDataRecords:matching completionHandler:^{
                    BREManager *live=weakManager; if (!live || live.disposed) { [reply finish:nil error:BRError(@"Extension runtime closed.")]; return; }
                    live.busy=NO; NSError *failure=nil; for (WKWebExtensionDataRecord *record in matching) if (record.errors.count) failure=record.errors.firstObject;
                    [reply finish:[live snapshot] error:failure]; [live publish];
                }];
            }];
            [manager publish]; return;
        }
        [reply finish:[manager snapshot] error:error]; [manager publish]; return;
    }
    [reply finish:nil error:BRError(@"Unknown extension operation or invalid parameters.")];
}

bool broder_extensions_claims_navigation(void *pointer, void *webPointer, void *urlPointer) {
    BREManager *manager=(__bridge BREManager *)pointer; WKWebView *web=(__bridge WKWebView *)webPointer; NSURL *url=(__bridge NSURL *)urlPointer;
    if (!manager || manager.disposed || !manager.authFlows.count || !web || ![url isKindOfClass:NSURL.class] || ![url.scheme.lowercaseString isEqual:@"https"]) return false;
    for (BREAuthFlow *flow in manager.authFlows.copy) {
        if (manager.tabs[flow.tab].web!=web || ![url.host.lowercaseString isEqual:flow.host]) continue;
        [manager finishAuthFlow:flow url:url failure:nil]; return true;
    }
    return false;
}

void *broder_extensions_sidebar(void *pointer, void *native) {
    BREManager *manager=(__bridge BREManager *)pointer; BREWindow *window=[manager windowForNative:(__bridge NSWindow *)native];
    if (!manager || manager.disposed || ![manager liveTab:window.active]) return NULL;
    return (__bridge void *)manager.sidebars[window.identifier];
}
double broder_extensions_sidebar_width(void *pointer, void *native) { return broder_extensions_sidebar(pointer,native) ? 360 : 0; }
void *broder_extensions_tab_menu(void *pointer, void *identifier) {
    BREManager *manager=(__bridge BREManager *)pointer;
    if (!manager || manager.disposed || ![(__bridge id)identifier isKindOfClass:NSString.class]) return NULL;
    return (__bridge_retained void *)[manager tabMenu:manager.tabs[(__bridge NSString *)identifier]];
}

bool broder_extensions_allows_subframe(void *pointer, void *webPointer, void *urlPointer) {
    BREManager *manager=(__bridge BREManager *)pointer; WKWebView *web=(__bridge WKWebView *)webPointer; NSURL *url=(__bridge NSURL *)urlPointer;
    if (!manager || manager.disposed || ![web isKindOfClass:WKWebView.class] || ![url isKindOfClass:NSURL.class] || ![BRExtensionSchemes() containsObject:url.scheme ?: @""] || url.user.length || url.password.length || url.port) return false;
    BRETab *tab=nil; for (BRETab *candidate in manager.tabs.allValues) if (candidate.web==web && [manager liveTab:candidate]) { tab=candidate; break; }
    NSURL *top=web.URL;
    WKWebExtensionContext *context=[manager.controller extensionContextForURL:url];
    BOOL allowed=tab && [@[@"http",@"https"] containsObject:top.scheme.lowercaseString] && context.loaded && manager.entries[context.uniqueIdentifier].context==context && [context hasAccessToURL:top inTab:tab];
    // No page URL or arbitrary extension path is written to the diagnostic log.
    [manager.diagnostics recordExtension:context.uniqueIdentifier event:@"subframe" message:allowed ? @"Allowed extension resource subframe on an authorized regular website." : @"Rejected extension resource subframe without a live regular tab and website grant."];
    return allowed;
}
