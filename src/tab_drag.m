// ARC, completion/drawing blocks and native drag-session tracking. Tab UI logic lives in Zig.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>

extern void *origami_tab_drag_cell(void *strip, void *tab);
extern void *origami_tab_drag_detach(void *strip, void *tab, double x, double y);
extern void origami_tab_drag_source_end(void *strip);
static NSPasteboardType const tabType = @"org.libred.origami.tab";
extern void origami_tab_strip_register(void *strip);
extern void *origami_tab_strip_at_point(NSPoint point);
extern void *origami_tab_overlay_create(NSRect frame, void *image, NSRect imageFrame);
extern void origami_tab_overlay_hide(void *panel);
extern void *origami_tab_drag_read_files(void *pasteboard);
extern void origami_tab_strip_pointer(void *strip, NSPoint point, bool inside);

@interface OrigamiTabStrip : NSView
@property(strong) CALayer *insertion;
@property BOOL vertical;
// Where the pointer is over the strip; trails show their fold controls by it.
@property(strong) NSTrackingArea *pointerTracking;
- (void)clearDrag;
- (NSDragOperation)operation:(id<NSDraggingInfo>)sender;
@end

@interface OrigamiTabButton : NSButton <NSDraggingSource>
@property(weak) OrigamiTabStrip *strip;
@property(copy) NSString *tabIdentifier;
@property(weak) NSView *draggedCell;
// The tab's glass. Only a selected tab shows it, so it is often out of the view
// tree; this keeps it alive and gives the drag image its tint.
@property(strong) NSView *glass;
@property(strong) NSImage *dragImage;
@property(strong) NSImage *dragTabImage;
@property(strong) NSImage *contentsPreview;
@property(weak) NSView *previewContent;
@property(copy) NSString *previewTitle;
@property NSUInteger previewGeneration;
@property BOOL previewReady;
@property(strong) NSTrackingArea *previewTracking;
@property(strong) NSPanel *hoverOverlay;
@property(strong) NSPanel *dragOverlay;
@property NSRect dragFrame;
@property NSPoint dragGrabOffset;
@property NSPoint dragPointer;
@property BOOL dragShowingContents;
@property BOOL dragContentsAllowed;
@property BOOL dragCancelledByEscape;
@property(strong) id escapeMonitor;
- (void)setContentsDragPreview:(BOOL)contents;
- (void)hideHoverPreview;
@end

// A glass view's cached display includes an opaque, flattened backdrop. Capture
// only the foreground controls, then give the drag image its own translucent
// capsule, also for a tab that is not selected and so shows no glass. Keep text
// and favicon at full opacity as the ghost crosses windows.
void *origami_tab_drag_image(void *value) {
    OrigamiTabButton *button = (__bridge OrigamiTabButton *)value;
    NSView *cell = button.superview;
    NSView *glass = button.glass;
    NSView *foreground = glass ? button : cell;
    [cell layoutSubtreeIfNeeded];
    [cell displayIfNeeded];
    NSBitmapImageRep *rep = [foreground bitmapImageRepForCachingDisplayInRect:foreground.bounds];
    __block NSColor *base;
    [cell.effectiveAppearance performAsCurrentDrawingAppearance:^{
        [foreground cacheDisplayInRect:foreground.bounds toBitmapImageRep:rep];
        base = [NSColor.windowBackgroundColor colorUsingColorSpace:NSColorSpace.deviceRGBColorSpace];
        NSColor *tint = [glass valueForKey:@"tintColor"];
        if (tint) base = [base blendedColorWithFraction:tint.alphaComponent ofColor:tint];
    }];
    NSImage *contents = [[NSImage alloc] initWithSize:foreground.bounds.size];
    [contents addRepresentation:rep];
    if (!glass) return (__bridge_retained void *)contents;
    CGFloat radius = MIN(cell.layer.cornerRadius, MIN(NSWidth(cell.bounds), NSHeight(cell.bounds)) / 2);
    NSColor *top = [[base blendedColorWithFraction:0.13 ofColor:NSColor.whiteColor] colorWithAlphaComponent:0.78];
    NSColor *bottom = [base colorWithAlphaComponent:0.64];
    NSGradient *fill = [[NSGradient alloc] initWithStartingColor:top endingColor:bottom];
    NSImage *image = [NSImage imageWithSize:cell.bounds.size flipped:YES drawingHandler:^BOOL(NSRect rect) {
        NSBezierPath *capsule = [NSBezierPath bezierPathWithRoundedRect:rect xRadius:radius yRadius:radius];
        [capsule addClip];
        [fill drawInRect:rect angle:90];
        [[NSColor.whiteColor colorWithAlphaComponent:0.28] setStroke];
        NSBezierPath *edge = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(rect, 0.5, 0.5)
            xRadius:MAX(0, radius - 0.5) yRadius:MAX(0, radius - 0.5)];
        edge.lineWidth = 1;
        [edge stroke];
        [contents drawInRect:rect fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
            fraction:1 respectFlipped:YES hints:nil];
        return YES;
    }];
    return (__bridge_retained void *)image;
}

static NSImage *tabContentsPreview(NSImage *contents) {
    return [NSImage imageWithSize:NSMakeSize(320, 220) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:8 yRadius:8] addClip];
        [NSColor.windowBackgroundColor setFill];
        NSRectFill(rect);
        if (contents) {
            [contents drawInRect:rect fromRect:NSZeroRect
                operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
        }
        return YES;
    }];
}

static OrigamiTabStrip *tabStripAtPoint(NSPoint point) {
    return (__bridge OrigamiTabStrip *)origami_tab_strip_at_point(point);
}
static NSPanel *tabDragOverlay(NSRect frame, NSImage *image, NSRect imageFrame) {
    return (__bridge_transfer NSPanel *)origami_tab_overlay_create(frame, (__bridge void *)image, imageFrame);
}
static void closeTabDragOverlay(NSPanel *overlay) {
    origami_tab_overlay_hide((__bridge void *)overlay);
}

@implementation OrigamiTabButton
- (BOOL)isFlipped { return YES; }
- (void)prepareContentsPreview {
    if (!self.contentsPreview) self.contentsPreview = tabContentsPreview(nil);
    NSView *content = self.previewContent;
    if (!content || NSIsEmptyRect(content.bounds)) return;
    NSUInteger generation = ++self.previewGeneration;
    __weak OrigamiTabButton *weak = self;
    void (^finish)(NSImage *) = ^(NSImage *snapshot) {
        OrigamiTabButton *source = weak;
        if (!source || source.previewGeneration != generation || source.previewContent != content || !snapshot) return;
        source.contentsPreview = tabContentsPreview(snapshot);
        source.previewReady = YES;
        ((NSImageView *)source.hoverOverlay.contentView.subviews.firstObject).image = source.contentsPreview;
        if (source.dragImage && source.dragShowingContents) {
            source.dragImage = source.contentsPreview;
            ((NSImageView *)source.dragOverlay.contentView.subviews.firstObject).image = source.dragImage;
        }
    };
    if ([content isKindOfClass:WKWebView.class]) {
        WKSnapshotConfiguration *configuration = [WKSnapshotConfiguration new];
        configuration.rect = content.bounds;
        configuration.snapshotWidth = @320;
        configuration.afterScreenUpdates = NO;
        [(WKWebView *)content takeSnapshotWithConfiguration:configuration completionHandler:^(NSImage *snapshot, NSError *error) {
            finish(snapshot);
        }];
    } else {
        NSBitmapImageRep *rep = [content bitmapImageRepForCachingDisplayInRect:content.bounds];
        [content cacheDisplayInRect:content.bounds toBitmapImageRep:rep];
        NSImage *snapshot = [[NSImage alloc] initWithSize:content.bounds.size];
        [snapshot addRepresentation:rep];
        finish(snapshot);
    }
}
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)point {
    if (session) point = session.draggingLocation;
    // Snapshot first, then hide the whole cell for the session, including while
    // outside the strip. Destination exit is not the end of a source drag.
    self.draggedCell.hidden = YES;
    self.dragCancelledByEscape = NO;
    __weak OrigamiTabButton *weak = self;
    self.escapeMonitor = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown handler:^NSEvent *(NSEvent *event) {
        if (event.keyCode == 53) weak.dragCancelledByEscape = YES;
        return event;
    }];
    self.dragPointer = point;
    // The native image can change appearance over rejected destinations. Keep
    // AppKit's drag session and draw one fixed-size ghost for its whole lifetime.
    [session enumerateDraggingItemsWithOptions:0 forView:nil classes:@[NSPasteboardItem.class] searchOptions:@{}
        usingBlock:^(NSDraggingItem *item, NSInteger index, BOOL *stop) {
            item.imageComponentsProvider = nil;
        }];
    if (self.window.visible && self.dragImage) {
        self.dragFrame = NSMakeRect(point.x - self.dragGrabOffset.x, point.y - self.dragGrabOffset.y,
            self.dragImage.size.width, self.dragImage.size.height);
        self.dragOverlay = tabDragOverlay(self.dragFrame, self.dragImage, NSMakeRect(0, 0,
            self.dragFrame.size.width, self.dragFrame.size.height));
        // This window is independent: hiding an emptied source window must not
        // hide the ghost or stop the drag session.
        [self.dragOverlay orderFront:nil];
    }
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point operation:(NSDragOperation)operation {
    if (session) point = session.draggingLocation;
    if (self.escapeMonitor) [NSEvent removeMonitor:self.escapeMonitor];
    self.escapeMonitor = nil;
    // Return with the tab image at its fixed size; never scale a contents card
    // down into a tab during the settle animation.
    [self setContentsDragPreview:NO];
    // AppKit can consume Escape inside its own drag loop before the local
    // monitor receives it. Check the event and key state at the handoff too.
    NSEvent *event = NSApp.currentEvent;
    BOOL cancelled = self.dragCancelledByEscape || (event.type == NSEventTypeKeyDown && event.keyCode == 53)
        || (self.dragOverlay && CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, 53));
    if (session && operation == NSDragOperationNone && !cancelled && !tabStripAtPoint(point)) {
        OrigamiTabStrip *destination = (__bridge OrigamiTabStrip *)origami_tab_drag_detach(
            (__bridge void *)self.strip, (__bridge void *)self.tabIdentifier, point.x, point.y);
        if (destination) {
            self.strip = destination;
            self.draggedCell = (__bridge NSView *)origami_tab_drag_cell((__bridge void *)destination, (__bridge void *)self.tabIdentifier);
            self.draggedCell.hidden = YES;
        }
    }
    origami_tab_drag_source_end((__bridge void *)self.strip);
    NSView *cell = self.draggedCell;
    NSImage *image = self.dragImage;
    NSPanel *liveOverlay = self.dragOverlay;
    NSRect start = self.dragFrame;
    self.draggedCell = nil;
    self.dragImage = nil;
    self.dragTabImage = nil;
    self.dragOverlay = nil;
    // Restore the final layout while the source is still hidden.
    [self.strip clearDrag];
    NSWindow *window = cell.window;
    NSRect destination = [window convertRectToScreen:[cell convertRect:cell.bounds toView:nil]];
    if (!window.visible || !image || NSIsEmptyRect(start) || NSEqualRects(start, destination)
        || NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        cell.hidden = NO;
        closeTabDragOverlay(liveOverlay);
        return;
    }
    // Keep the overlay window stationary. Only its image moves, so WindowServer
    // frame updates cannot introduce a final jump or a frozen return frame.
    NSRect area = NSInsetRect(NSUnionRect(start, destination), -2, -2);
    NSPanel *overlay = tabDragOverlay(area, image, NSOffsetRect(start, -area.origin.x, -area.origin.y));
    NSImageView *ghost = overlay.contentView.subviews.firstObject;
    [window addChildWindow:overlay ordered:NSWindowAbove];
    [overlay orderFront:nil];
    closeTabDragOverlay(liveOverlay);
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *context) {
        context.duration = 0.20;
        context.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1.0];
        [[ghost animator] setFrame:NSOffsetRect(destination, -area.origin.x, -area.origin.y)];
    } completionHandler:^{
        // One handoff at the final position; never expose a stale source frame.
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        cell.hidden = NO;
        [window.contentView displayIfNeeded];
        closeTabDragOverlay(overlay);
        [CATransaction commit];
    }];
}
@end

static NSArray<NSURL *> *readFiles(NSPasteboard *pasteboard) {
    return (__bridge NSArray *)origami_tab_drag_read_files((__bridge void *)pasteboard);
}

static NSImage *fileTabImage(NSURL *url) {
    NSImage *icon = [NSWorkspace.sharedWorkspace iconForFile:url.path];
    return [NSImage imageWithSize:NSMakeSize(234, 30) flipped:YES drawingHandler:^BOOL(NSRect rect) {
        [[NSColor.windowBackgroundColor blendedColorWithFraction:0.20 ofColor:NSColor.labelColor] setFill];
        [[NSBezierPath bezierPathWithRoundedRect:rect xRadius:6 yRadius:6] fill];
        [icon drawInRect:NSMakeRect(10, 7, 16, 16) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver
            fraction:1 respectFlipped:YES hints:nil];
        NSMutableParagraphStyle *paragraph = [NSMutableParagraphStyle new];
        paragraph.lineBreakMode = NSLineBreakByTruncatingMiddle;
        [url.lastPathComponent drawInRect:NSMakeRect(34, 7, 190, 18) withAttributes:@{
            NSFontAttributeName: [NSFont systemFontOfSize:13], NSForegroundColorAttributeName: NSColor.labelColor,
            NSParagraphStyleAttributeName: paragraph}];
        return YES;
    }];
}

@implementation OrigamiTabStrip
- (BOOL)isFlipped { return YES; }
- (instancetype)initWithFrame:(NSRect)frame {
    if ((self = [super initWithFrame:frame])) {
        [self registerForDraggedTypes:@[tabType, NSPasteboardTypeFileURL]];
        self.wantsLayer = YES;
        self.insertion = [CALayer layer];
        self.insertion.cornerRadius = 1.5;
        self.insertion.zPosition = 1000;
        self.insertion.hidden = YES;
        [self.layer addSublayer:self.insertion];
        origami_tab_strip_register((__bridge void *)self);
    }
    return self;
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.pointerTracking) [self removeTrackingArea:self.pointerTracking];
    self.pointerTracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.pointerTracking];
    // Scrolling and resizing move the tabs under a still pointer. A hidden
    // test window has no pointer, so the real desktop's cannot reach it.
    if (self.window.visible) {
        NSPoint point = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
        origami_tab_strip_pointer((__bridge void *)self, point, NSPointInRect(point, self.visibleRect));
    }
}
- (void)pointer:(NSEvent *)event inside:(bool)inside {
    origami_tab_strip_pointer((__bridge void *)self, [self convertPoint:event.locationInWindow fromView:nil], inside);
}
- (void)mouseEntered:(NSEvent *)event { [self pointer:event inside:true]; }
- (void)mouseMoved:(NSEvent *)event { [self pointer:event inside:true]; }
- (void)mouseExited:(NSEvent *)event { [self pointer:event inside:false]; }
- (void)updateDraggingItemsForDrag:(id<NSDraggingInfo>)sender {
    if ([self operation:sender] != NSDragOperationCopy) return;
    NSArray *files = readFiles(sender.draggingPasteboard);
    sender.draggingFormation = NSDraggingFormationNone;
    NSPoint point = [self convertPoint:sender.draggingLocation fromView:nil];
    [sender enumerateDraggingItemsWithOptions:NSDraggingItemEnumerationClearNonenumeratedImages forView:self
        classes:@[NSURL.class] searchOptions:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}
        usingBlock:^(NSDraggingItem *item, NSInteger index, BOOL *stop) {
            NSUInteger i = [files indexOfObject:item.item];
            if (i == NSNotFound) { item.imageComponentsProvider = nil; return; }
            [item setDraggingFrame:NSMakeRect(point.x - 50 + MIN(i, 3) * 6, point.y - 15 + MIN(i, 3) * 6, 234, 30)
                contents:fileTabImage(item.item)];
        }];
}
@end

// The edge between the vertical tab sidebar and the page. Dragging it resizes
// the sidebar; a double click restores the default width.
void origami_sidebar_resize(void *window, double x, bool finished);

@interface OrigamiSidebarResizer : NSView
@end

@implementation OrigamiSidebarResizer
- (BOOL)isFlipped { return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (BOOL)acceptsFirstMouse:(NSEvent *)event { return YES; }
- (void)resetCursorRects { [self addCursorRect:self.bounds cursor:NSCursor.resizeLeftRightCursor]; }
- (void)mouseDown:(NSEvent *)event {
    NSWindow *window = self.window;
    if (event.clickCount == 2) {
        origami_sidebar_resize((__bridge void *)window, NAN, true);
        return;
    }
    // Keep the grabbed point under the pointer: the sidebar's edge is three points in.
    CGFloat grab = [self convertPoint:event.locationInWindow fromView:nil].x - 3;
    CGFloat edge = NSMinX(self.frame) + 3;
    while (self.window == window) {
        NSEvent *next = [window nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp];
        if (!next) return;
        edge = [self.superview convertPoint:next.locationInWindow fromView:nil].x - grab;
        BOOL finished = next.type == NSEventTypeLeftMouseUp;
        origami_sidebar_resize((__bridge void *)window, edge, finished);
        if (finished) return;
    }
}
@end

void *origami_sidebar_resizer(void *root) {
    OrigamiSidebarResizer *resizer = [[OrigamiSidebarResizer alloc] initWithFrame:NSZeroRect];
    resizer.hidden = YES;
    resizer.accessibilityLabel = @"Resize Tab Sidebar";
    [(__bridge NSView *)root addSubview:resizer];
    return (__bridge void *)resizer;
}
