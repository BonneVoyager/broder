#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

// Test-only rendering. Nothing is ordered onscreen and no desktop pixels or
// global input are used. The ghost is the production image at its model frame.
typedef struct {
    void *native;
    bool hidden;
    bool closed;
    void *tabs;
} BroderDragArtifactWindow;

static NSString *artifactRoot, *artifactRun;
static NSMutableDictionary *artifactManifest;
static NSDictionary *previousManifest;
static NSMutableDictionary<NSString *, NSValue *> *sceneRects;

static NSDictionary *rectJSON(NSRect rect) {
    return @{ @"x": @(rect.origin.x), @"y": @(rect.origin.y),
        @"width": @(rect.size.width), @"height": @(rect.size.height) };
}
static BOOL writeManifest(void) {
    NSData *json = [NSJSONSerialization dataWithJSONObject:artifactManifest options:NSJSONWritingPrettyPrinted error:nil];
    if (!json || ![json writeToFile:[artifactRun stringByAppendingPathComponent:@"manifest.json"] atomically:YES]) return NO;
    NSString *script = [NSString stringWithFormat:@"window.dragArtifacts = %@;\n",
        [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding]];
    return [script writeToFile:[artifactRun stringByAppendingPathComponent:@"manifest.js"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

bool broder_test_drag_artifacts_begin(void) {
    const char *directory = getenv("BRODER_DRAG_SNAPSHOTS");
    if (!directory) return true;
    artifactRoot = [[[NSString stringWithUTF8String:directory] stringByStandardizingPath] copy];
    NSFileManager *files = NSFileManager.defaultManager;
    if (![files createDirectoryAtPath:artifactRoot withIntermediateDirectories:YES attributes:nil error:nil]) return false;
    NSData *previous = [NSData dataWithContentsOfFile:[artifactRoot stringByAppendingPathComponent:@"latest/manifest.json"]];
    previousManifest = previous ? [NSJSONSerialization JSONObjectWithData:previous options:0 error:nil] : nil;
    NSDateFormatter *formatter = [NSDateFormatter new];
    formatter.dateFormat = @"yyyyMMdd-HHmmss-SSS";
    formatter.timeZone = [NSTimeZone timeZoneForSecondsFromGMT:0];
    NSString *runName = [NSString stringWithFormat:@"%@-%d", [formatter stringFromDate:NSDate.date], getpid()];
    artifactRun = [artifactRoot stringByAppendingPathComponent:runName];
    if (![files createDirectoryAtPath:artifactRun withIntermediateDirectories:NO attributes:nil error:nil]) return false;
    const char *templatePath = getenv("BRODER_DRAG_REPORT_TEMPLATE");
    NSString *page = templatePath ? [NSString stringWithContentsOfFile:[NSString stringWithUTF8String:templatePath]
        encoding:NSUTF8StringEncoding error:nil] : nil;
    if (!page || ![page writeToFile:[artifactRun stringByAppendingPathComponent:@"index.html"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil]) return false;
    artifactManifest = [@{ @"run": runName, @"status": @"in progress",
        @"capture": @"Offscreen AppKit view rendering + production drag image; process-local drag session. No WindowServer compositing or animation frames.",
        @"stages": [NSMutableArray array] } mutableCopy];
    if (previousManifest) {
        artifactManifest[@"previous"] = previousManifest[@"run"];
        artifactManifest[@"previousStatus"] = previousManifest[@"status"];
    }
    sceneRects = [NSMutableDictionary dictionary];
    if (!writeManifest()) return false;
    NSString *latest = [artifactRoot stringByAppendingPathComponent:@"latest"];
    // Replace only our symlink. Never remove a user-supplied directory.
    if ([files destinationOfSymbolicLinkAtPath:latest error:nil]) [files removeItemAtPath:latest error:nil];
    if (![files createSymbolicLinkAtPath:latest withDestinationPath:runName error:nil]) return false;
    NSString *landing = @"<!doctype html><meta charset=utf-8><meta http-equiv=refresh content='0;url=latest/index.html'><title>Tab drag artifacts</title><a href='latest/index.html'>Latest tab drag report</a>";
    return [landing writeToFile:[artifactRoot stringByAppendingPathComponent:@"index.html"]
        atomically:YES encoding:NSUTF8StringEncoding error:nil];
}

static BOOL saveImage(NSImage *image, NSString *name) {
    CGImageRef cg = [image CGImageForProposedRect:NULL context:nil hints:nil];
    if (!cg) return NO;
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithCGImage:cg];
    NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    return png && [png writeToFile:[artifactRun stringByAppendingPathComponent:name] atomically:YES];
}

static NSImage *viewImage(NSView *view) {
    [view layoutSubtreeIfNeeded];
    [view displayIfNeeded];
    NSBitmapImageRep *rep = [view bitmapImageRepForCachingDisplayInRect:view.bounds];
    if (!rep) return nil;
    [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [view cacheDisplayInRect:view.bounds toBitmapImageRep:rep];
    }];
    NSImage *image = [[NSImage alloc] initWithSize:view.bounds.size];
    [image addRepresentation:rep];
    return image;
}

static void findWebViews(NSView *view, NSMutableArray<WKWebView *> *webs) {
    if (view.hidden) return;
    if ([view isKindOfClass:WKWebView.class]) { [webs addObject:(WKWebView *)view]; return; }
    for (NSView *child in view.subviews) findWebViews(child, webs);
}
static NSImage *windowImage(NSWindow *window, NSMutableArray *notes) {
    NSView *root = window.contentView;
    NSImage *native = viewImage(root);
    if (!native) return nil;
    // WKWebView draws remotely, so cacheDisplay alone can omit page pixels.
    // Snapshot each actual visible WebView, rather than substituting a fixture.
    NSMutableArray<WKWebView *> *webs = [NSMutableArray array];
    findWebViews(root, webs);
    NSMutableArray *patches = [NSMutableArray array];
    for (WKWebView *web in webs) {
        if (NSIsEmptyRect(web.bounds) || !web.URL) continue;
        WKSnapshotConfiguration *configuration = [WKSnapshotConfiguration new];
        configuration.rect = web.bounds;
        configuration.snapshotWidth = @(web.bounds.size.width);
        configuration.afterScreenUpdates = NO;
        __block BOOL done = NO;
        __block NSImage *snapshot;
        [web takeSnapshotWithConfiguration:configuration completionHandler:^(NSImage *image, NSError *error) {
            snapshot = image;
            done = YES;
        }];
        NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3];
        while (!done && deadline.timeIntervalSinceNow > 0)
            [NSRunLoop.currentRunLoop runMode:NSDefaultRunLoopMode beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.01]];
        if (snapshot) [patches addObject:@{ @"image": snapshot, @"frame": [NSValue valueWithRect:[root convertRect:web.bounds fromView:web]] }];
        else [notes addObject:@"WebKit snapshot unavailable; native view bitmap retained."];
    }
    __block NSColor *background;
    [root.effectiveAppearance performAsCurrentDrawingAppearance:^{
        background = [NSColor.windowBackgroundColor colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
    }];
    return [NSImage imageWithSize:root.bounds.size flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [background setFill]; NSRectFill(rect);
        [native drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        for (NSDictionary *patch in patches) [(NSImage *)patch[@"image"] drawInRect:[patch[@"frame"] rectValue] fromRect:NSZeroRect
            operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        return YES;
    }];
}

bool broder_test_drag_artifact(const char *scenarioValue, const char *stageValue, const char *descriptionValue,
    void *sourceValue, const BroderDragArtifactWindow *windows, size_t count) {
    if (!artifactRun) return true;
    @autoreleasepool {
        NSString *scenario = [NSString stringWithUTF8String:scenarioValue];
        NSString *stage = [NSString stringWithUTF8String:stageValue];
        NSString *prefix = [NSString stringWithFormat:@"%03lu-%@-%@", (unsigned long)[artifactManifest[@"stages"] count] + 1, scenario, stage];
        id source = (__bridge id)sourceValue;
        NSImage *ghost = [source valueForKey:@"dragImage"];
        NSRect ghostFrame = [[source valueForKey:@"dragFrame"] rectValue];
        NSPoint pointer = [[source valueForKey:@"dragPointer"] pointValue];
        NSMutableDictionary *checkpoint = [@{ @"scenario": scenario, @"stage": stage,
            @"description": [NSString stringWithUTF8String:descriptionValue], @"windows": [NSMutableArray array],
            @"notes": [NSMutableArray array], @"scene": [prefix stringByAppendingString:@".png"] } mutableCopy];
        NSMutableArray *images = [NSMutableArray array];
        NSRect camera = NSZeroRect;
        for (size_t i = 0; i < count; i++) {
            NSWindow *window = (__bridge NSWindow *)windows[i].native;
            NSView *root = window.contentView;
            NSRect frame = [window convertRectToScreen:[root convertRect:root.bounds toView:nil]];
            camera = i ? NSUnionRect(camera, frame) : frame;
            NSMutableDictionary *entry = [@{ @"frame": rectJSON(frame), @"hiddenDuringDrag": @(windows[i].hidden),
                @"closed": @(windows[i].closed), @"tabs": (__bridge NSString *)windows[i].tabs ?: @"" } mutableCopy];
            if (!windows[i].hidden && !windows[i].closed) {
                NSImage *image = windowImage(window, checkpoint[@"notes"]);
                if (!image) return false;
                NSString *stripName = [NSString stringWithFormat:@"%@-window-%zu-strip.png", prefix, i + 1];
                NSImage *strip = [NSImage imageWithSize:NSMakeSize(image.size.width, 40) flipped:YES drawingHandler:^BOOL(NSRect rect) {
                    [image drawInRect:NSMakeRect(0, 0, image.size.width, image.size.height) fromRect:NSZeroRect
                        operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
                    return YES;
                }];
                if (!saveImage(strip, stripName)) return false;
                entry[@"strip"] = stripName;
                [images addObject:@{ @"image": image, @"frame": [NSValue valueWithRect:frame] }];
            }
            [checkpoint[@"windows"] addObject:entry];
        }
        // Fix the camera for a whole scenario, including room for detachment.
        // Hidden/closed source frames still contribute, so stages align.
        if (sceneRects[scenario]) camera = [sceneRects[scenario] rectValue];
        else {
            camera = NSInsetRect(camera, -260, -100);
            if ([scenario isEqualToString:@"single-tab"]) {
                camera.origin.y -= 660; camera.size.height += 660;
            }
            camera = NSIntegralRect(camera);
            sceneRects[scenario] = [NSValue valueWithRect:camera];
        }
        checkpoint[@"camera"] = rectJSON(camera);
        if (ghost) {
            NSString *ghostName = [prefix stringByAppendingString:@"-ghost.png"];
            if (!saveImage(ghost, ghostName)) return false;
            checkpoint[@"ghost"] = @{ @"image": ghostName, @"frame": rectJSON(ghostFrame),
                @"width": @(ghost.size.width), @"height": @(ghost.size.height),
                @"contents": [source valueForKey:@"dragShowingContents"],
                @"contentsAllowed": [source valueForKey:@"dragContentsAllowed"],
                @"pointer": @{ @"x": @(pointer.x), @"y": @(pointer.y) },
                @"overlayShown": @([[source valueForKey:@"dragOverlay"] isVisible]) };
        }
        NSImage *scene = [NSImage imageWithSize:camera.size flipped:YES drawingHandler:^BOOL(NSRect rect) {
            [[NSColor colorWithCalibratedWhite:0.91 alpha:1] setFill]; NSRectFill(rect);
            for (NSDictionary *item in images) {
                NSRect frame = [item[@"frame"] rectValue];
                NSRect target = NSMakeRect(NSMinX(frame) - NSMinX(camera), NSMaxY(camera) - NSMaxY(frame), frame.size.width, frame.size.height);
                [(NSImage *)item[@"image"] drawInRect:target fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
                    fraction:1 respectFlipped:YES hints:nil];
            }
            if (ghost) {
                NSRect target = NSMakeRect(NSMinX(ghostFrame) - NSMinX(camera), NSMaxY(camera) - NSMaxY(ghostFrame), ghost.size.width, ghost.size.height);
                [ghost drawInRect:target fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
                // Explicit annotation, not a simulated system cursor.
                NSPoint location = NSMakePoint(pointer.x - NSMinX(camera), NSMaxY(camera) - pointer.y);
                [[NSColor colorWithCalibratedRed:0.9 green:0.25 blue:0.1 alpha:1] setStroke];
                NSBezierPath *cross = [NSBezierPath bezierPath];
                [cross moveToPoint:NSMakePoint(location.x - 6, location.y)]; [cross lineToPoint:NSMakePoint(location.x + 6, location.y)];
                [cross moveToPoint:NSMakePoint(location.x, location.y - 6)]; [cross lineToPoint:NSMakePoint(location.x, location.y + 6)];
                cross.lineWidth = 2; [cross stroke];
            }
            return YES;
        }];
        if (!saveImage(scene, checkpoint[@"scene"])) return false;
        for (NSDictionary *old in previousManifest[@"stages"]) {
            if ([old[@"scenario"] isEqual:scenario] && [old[@"stage"] isEqual:stage]) {
                checkpoint[@"previousScene"] = [NSString stringWithFormat:@"../%@/%@", previousManifest[@"run"], old[@"scene"]];
                break;
            }
        }
        [artifactManifest[@"stages"] addObject:checkpoint];
        // Write each stage immediately so failures/crashes retain useful evidence.
        return writeManifest();
    }
}

void broder_test_drag_artifacts_finish(bool passed) {
    if (!artifactRun) return;
    artifactManifest[@"status"] = passed ? @"passed" : @"failed";
    if (!writeManifest()) fprintf(stderr, "Unable to write tab drag artifact result\n");
    fprintf(stderr, "TAB_DRAG_ARTIFACTS %s/index.html\n", artifactRun.UTF8String);
    artifactRun = nil; artifactManifest = nil; previousManifest = nil; sceneRects = nil;
}
