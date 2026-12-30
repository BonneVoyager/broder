#import <AppKit/AppKit.h>

// Fixed 1x bitmaps keep baselines independent of the attached display's scale.
// Capture the production native view tree without opening a window.
static NSBitmapImageRep *capture(NSView *view, NSRect rect) {
    [view layoutSubtreeIfNeeded];
    [view displayIfNeeded];
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
        pixelsWide:(NSInteger)rect.size.width pixelsHigh:(NSInteger)rect.size.height
        bitsPerSample:8 samplesPerPixel:4 hasAlpha:YES isPlanar:NO
        colorSpaceName:NSDeviceRGBColorSpace bytesPerRow:0 bitsPerPixel:0];
    rep.size = rect.size;
    [view.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [view cacheDisplayInRect:rect toBitmapImageRep:rep];
    }];
    return rep;
}

static bool compare(NSView *view, NSRect rect, const char *filename) {
    NSBitmapImageRep *actual = capture(view, rect);
    NSData *png = [actual representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
    NSString *name = [NSString stringWithUTF8String:filename];
    NSString *baseline = [@"test/snapshots/tabs" stringByAppendingPathComponent:name];
    NSFileManager *files = NSFileManager.defaultManager;
    if (getenv("ORIGAMI_UPDATE_TAB_SNAPSHOTS")) {
        if (![files createDirectoryAtPath:baseline.stringByDeletingLastPathComponent
            withIntermediateDirectories:YES attributes:nil error:nil]) return false;
        return [png writeToFile:baseline atomically:YES];
    }
    // Compare decoded PNGs in the same color space. AppKit's in-memory device
    // bitmap and a decoded PNG can otherwise report different NSColor values.
    actual = (NSBitmapImageRep *)[NSBitmapImageRep imageRepWithData:png];
    NSBitmapImageRep *expected = (NSBitmapImageRep *)[NSBitmapImageRep imageRepWithContentsOfFile:baseline];
    BOOL matches = expected && expected.pixelsWide == actual.pixelsWide && expected.pixelsHigh == actual.pixelsHigh;
    NSUInteger changed = 0;
    if (matches) {
        // Permit small rasterization noise, but fail visible shape/color changes.
        for (NSInteger y = 0; y < actual.pixelsHigh; y++) {
            @autoreleasepool {
                for (NSInteger x = 0; x < actual.pixelsWide; x++) {
                    NSColor *a = [[actual colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
                    NSColor *b = [[expected colorAtX:x y:y] colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
                    if (fabs(a.redComponent - b.redComponent) > 0.06 || fabs(a.greenComponent - b.greenComponent) > 0.06
                        || fabs(a.blueComponent - b.blueComponent) > 0.06 || fabs(a.alphaComponent - b.alphaComponent) > 0.06) changed++;
                }
            }
        }
        matches = changed <= (NSUInteger)(actual.pixelsWide * actual.pixelsHigh * 0.005);
    }
    if (!matches) {
        const char *directory = getenv("ORIGAMI_TAB_SNAPSHOTS");
        NSString *output = directory ? [NSString stringWithUTF8String:directory] : @".build/tab-snapshot-failures";
        [files createDirectoryAtPath:output withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *path = [output stringByAppendingPathComponent:[@"actual-" stringByAppendingString:name]];
        [png writeToFile:path atomically:YES];
        fprintf(stderr, "Tab screenshot mismatch: %s (%lu changed pixels). Actual: %s\n",
            baseline.UTF8String, (unsigned long)changed, path.UTF8String);
    }
    return matches;
}

// The top of a view: a horizontal tab strip.
bool origami_test_tab_snapshot(void *value, const char *filename) {
    NSView *view = (__bridge NSView *)value;
    return compare(view, NSMakeRect(0, 0, view.bounds.size.width, MIN(40, view.bounds.size.height)), filename);
}

// A region of a view, such as the vertical tabs sidebar.
bool origami_test_tab_snapshot_rect(void *value, NSRect rect, const char *filename) {
    return compare((__bridge NSView *)value, rect, filename);
}
