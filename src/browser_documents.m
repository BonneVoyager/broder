#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

// Blocks retain their native inputs, never a Zig Window/Tab pointer. Resolve
// browser ownership again when an asynchronous file picker finishes.
void broder_document_open(void *native, void (*done)(void *, void *)) {
    NSWindow *window = (__bridge NSWindow *)native;
    if (window.attachedSheet) return;
    NSOpenPanel *panel = [NSOpenPanel openPanel];
    panel.canChooseFiles = YES;
    panel.allowedContentTypes = @[];
    panel.canChooseDirectories = NO;
    panel.allowsMultipleSelection = YES;
    [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
        if (response == NSModalResponseOK) done((__bridge void *)window, (__bridge void *)panel.URLs);
    }];
}

static void documentError(NSWindow *window, NSError *error) {
    if (error && window.visible && !window.attachedSheet)
        [[NSAlert alertWithError:error] beginSheetModalForWindow:window completionHandler:nil];
}

void broder_document_save(void *view, void *native) {
    WKWebView *web = (__bridge WKWebView *)view;
    NSWindow *window = (__bridge NSWindow *)native;
    if (!web || window.attachedSheet) return;
    NSSavePanel *panel = [NSSavePanel savePanel];
    panel.allowedContentTypes = @[[UTType typeWithFilenameExtension:@"webarchive"]];
    NSString *title = web.title.length ? web.title : @"Untitled";
    title = [[title componentsSeparatedByCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/:\n\r"]] componentsJoinedByString:@"-"];
    panel.nameFieldStringValue = [title stringByAppendingPathExtension:@"webarchive"];
    // Capture the page before presenting the panel: switching/navigating the
    // original tab must not save a different document under this filename.
    [web createWebArchiveDataWithCompletionHandler:^(NSData *data, NSError *error) {
        if (error || !data) { documentError(window, error); return; }
        if (!window.visible || window.attachedSheet) return;
        [panel beginSheetModalForWindow:window completionHandler:^(NSModalResponse response) {
            if (response != NSModalResponseOK) return;
            NSError *writeError = nil;
            [data writeToURL:panel.URL options:NSDataWritingAtomic error:&writeError];
            documentError(window, writeError);
        }];
    }];
}

void broder_document_print(void *view, void *native) {
    WKWebView *web = (__bridge WKWebView *)view;
    NSWindow *window = (__bridge NSWindow *)native;
    if (!web || window.attachedSheet) return;
    NSPrintOperation *operation = [web printOperationWithPrintInfo:[NSPrintInfo.sharedPrintInfo copy]];
    operation.showsPrintPanel = YES;
    operation.showsProgressPanel = YES;
    [operation runOperationModalForWindow:window delegate:nil didRunSelector:NULL contextInfo:NULL];
}
