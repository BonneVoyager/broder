#import <AppKit/AppKit.h>

static BOOL changingDefaultBrowser = NO;

bool origami_is_default_browser(void) {
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    NSURL *application = NSBundle.mainBundle.bundleURL;
    if (!application) return false;
    for (NSString *scheme in @[@"http", @"https"]) {
        NSURL *handler = [workspace URLForApplicationToOpenURL:[NSURL URLWithString:
            [scheme stringByAppendingString:@"://example.com/"]]];
        if (![handler isEqual:application]) return false;
    }
    return true;
}

bool origami_default_browser_pending(void) {
    return changingDefaultBrowser;
}

void origami_set_default_browser(void (*completed)(void *error)) {
    if (changingDefaultBrowser) return;
    NSURL *application = NSBundle.mainBundle.bundleURL;
    if (!application) {
        completed((__bridge void *)[NSError errorWithDomain:NSCocoaErrorDomain code:NSFileNoSuchFileError userInfo:nil].localizedDescription);
        return;
    }
    changingDefaultBrowser = YES;
    NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
    [workspace setDefaultApplicationAtURL:application toOpenURLsWithScheme:@"http"
                       completionHandler:^(NSError *httpError) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (httpError) {
                changingDefaultBrowser = NO;
                completed((__bridge void *)httpError.localizedDescription);
                return;
            }
            [workspace setDefaultApplicationAtURL:application toOpenURLsWithScheme:@"https"
                               completionHandler:^(NSError *httpsError) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    changingDefaultBrowser = NO;
                    completed((__bridge void *)httpsError.localizedDescription);
                });
            }];
        });
    }];
}
