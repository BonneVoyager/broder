// Small block-ABI boundary, like mindware/zig/mac/bridge.m. All browser policy
// and UI live in Zig; this file only adapts Objective-C completion blocks.
#import <WebKit/WebKit.h>
void broder_policy(void *block, long policy) { ((__bridge void (^)(WKNavigationActionPolicy))block)(policy); }
void broder_find(void *web, void *query, bool backwards, void *context, void (*done)(void *, bool)) {
    WKFindConfiguration *configuration = [WKFindConfiguration new];
    configuration.backwards = backwards;
    configuration.caseSensitive = NO;
    configuration.wraps = YES;
    [(__bridge WKWebView *)web findString:(__bridge NSString *)query withConfiguration:configuration completionHandler:^(WKFindResult *result) {
        done(context, result.matchFound);
    }];
}
void *broder_block_copy(void *block) { return (__bridge_retained void *)[(__bridge id)block copy]; }
void broder_block_release(void *block) { if (block) { id value = (__bridge_transfer id)block; (void)value; } }
void broder_alert_done(void *block) { ((__bridge void (^)(void))block)(); }
void broder_confirm_done(void *block, bool yes) { ((__bridge void (^)(BOOL))block)(yes); }
void broder_prompt_done(void *block, void *text) { ((__bridge void (^)(NSString *))block)((__bridge NSString *)text); }
void broder_context_menu_done(void *block, void *menu) { ((__bridge void (^)(NSMenu *))block)((__bridge NSMenu *)menu); }
void broder_destination(void *block, void *url) { ((__bridge void (^)(NSURL *))block)((__bridge NSURL *)url); }
void broder_permission(void *block, long decision) { ((__bridge void (^)(WKPermissionDecision))block)(decision); }
void broder_download_cancel(void *download, void *context, void (*done)(void *, void *)) {
    [(__bridge WKDownload *)download cancel:^(NSData *data) { done(context, (__bridge void *)data); }];
}
void broder_download_start(void *web, void *request, void *resume, void *context, void (*done)(void *, void *)) {
    void (^completion)(WKDownload *) = ^(WKDownload *download) { done(context, (__bridge void *)download); };
    if (resume) [(__bridge WKWebView *)web resumeDownloadFromResumeData:(__bridge NSData *)resume completionHandler:completion];
    else [(__bridge WKWebView *)web startDownloadUsingRequest:(__bridge NSURLRequest *)request completionHandler:completion];
}
void broder_fetch(void *url, void *context, void (*done)(void *, void *, void *)) {
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:(__bridge NSURL *)url cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:60];
    [[[NSURLSession sharedSession] dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!error && [(NSHTTPURLResponse *)response statusCode] != 200)
                done(context, NULL, (__bridge void *)@"HTTP request failed");
            else done(context, (__bridge void *)data, (__bridge void *)error.localizedDescription);
        });
    }] resume];
}
void broder_compile_rules(void *identifier, void *source, void *context, void (*done)(void *, void *, void *)) {
    [[WKContentRuleListStore defaultStore] compileContentRuleListForIdentifier:(__bridge NSString *)identifier encodedContentRuleList:(__bridge NSString *)source completionHandler:^(WKContentRuleList *list, NSError *error) {
        done(context, (__bridge void *)list, (__bridge void *)error.localizedDescription);
    }];
}
void broder_lookup_rules(void *identifier, void *context, void (*done)(void *, void *, void *)) {
    [[WKContentRuleListStore defaultStore] lookUpContentRuleListForIdentifier:(__bridge NSString *)identifier completionHandler:^(WKContentRuleList *list, NSError *error) {
        done(context, (__bridge void *)list, (__bridge void *)error.localizedDescription);
    }];
}
void broder_remove_rules(void *identifier) {
    [[WKContentRuleListStore defaultStore] removeContentRuleListForIdentifier:(__bridge NSString *)identifier completionHandler:^(NSError *error) {}];
}
void broder_evaluate(void *web, void *script, void *context, void (*done)(void *, void *, void *)) {
    [(__bridge WKWebView *)web evaluateJavaScript:(__bridge NSString *)script completionHandler:^(id result, NSError *error) {
        done(context, (__bridge void *)result, (__bridge void *)error);
    }];
}
