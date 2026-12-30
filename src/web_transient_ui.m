#import <WebKit/WebKit.h>

@interface OrigamiFrameTreeNode : NSObject
@property (nonatomic, readonly) WKFrameInfo *info;
@property (nonatomic, readonly) NSArray<OrigamiFrameTreeNode *> *childFrames;
@end

@interface WKWebView (OrigamiTransientUI)
- (void)_frames:(void (^)(OrigamiFrameTreeNode *))completion;
- (void)_dismissContentRelativeChildWindows;
@end

static void blurControl(WKWebView *web, WKFrameInfo *frame) {
    // Native responder changes do not blur the DOM control. WebCore's blur
    // handlers close select menus and datalist suggestions and notify the UI
    // process, keeping its popup state consistent for the next interaction.
    // Use an isolated world so a website cannot replace the DOM methods here.
    [web evaluateJavaScript:@"(() => { let e = document.activeElement; while (e?.shadowRoot?.activeElement) e = e.shadowRoot.activeElement; if (e instanceof HTMLElement) HTMLElement.prototype.blur.call(e); })()"
                   inFrame:frame inContentWorld:WKContentWorld.defaultClientWorld
         completionHandler:nil];
}

static void blurChildFrames(WKWebView *web, OrigamiFrameTreeNode *node) {
    for (OrigamiFrameTreeNode *child in node.childFrames) {
        blurControl(web, child.info);
        blurChildFrames(web, child);
    }
}

void origami_web_dismiss_transient_ui(void *value) {
    WKWebView *web = (__bridge WKWebView *)value;
    if (!web) return;
    if ([web respondsToSelector:@selector(_dismissContentRelativeChildWindows)])
        [web _dismissContentRelativeChildWindows];
    blurControl(web, nil);
    // Evaluate in each frame's own world, including cross-origin frames.
    if ([web respondsToSelector:@selector(_frames:)]) {
        __weak WKWebView *weakWeb = web;
        [web _frames:^(OrigamiFrameTreeNode *root) {
            WKWebView *owner = weakWeb;
            if (owner) blurChildFrames(owner, root);
        }];
    }
}
