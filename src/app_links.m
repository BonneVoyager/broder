#import <AppKit/AppKit.h>

// Completion handlers run on an arbitrary queue; Origami's state is main-thread only.
void origami_app_links_open(void *urlValue, void *applicationValue, void *context, void (*done)(void *context, void *error)) {
    NSURL *url = (__bridge NSURL *)urlValue;
    NSURL *application = (__bridge NSURL *)applicationValue;
    NSWorkspaceOpenConfiguration *configuration = [NSWorkspaceOpenConfiguration configuration];
    [NSWorkspace.sharedWorkspace openURLs:@[url] withApplicationAtURL:application configuration:configuration
                        completionHandler:^(NSRunningApplication *running, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(context, (__bridge void *)error.localizedDescription); });
    }];
}

// macOS asks the user to confirm and reports a declined change only to us;
// the link has already opened in the chosen app either way.
void origami_app_links_set_default(void *applicationValue, void *schemeValue) {
    [NSWorkspace.sharedWorkspace setDefaultApplicationAtURL:(__bridge NSURL *)applicationValue
                                       toOpenURLsWithScheme:(__bridge NSString *)schemeValue
                                          completionHandler:^(NSError *error) {
        if (error) NSLog(@"Origami could not change the default app: %@", error.localizedDescription);
    }];
}
