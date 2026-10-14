// AppKit owns drag sessions, pasteboards and images. Zig owns tab order and layout.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>

extern void broder_tab_drag_begin(void *strip, void *tab);
extern void broder_tab_drag_hover(void *strip, void *tab, double x, bool scroll);
extern void broder_tab_drag_exit(void *strip);
extern bool broder_tab_drag_drop(void *strip, void *tab, void *files);
extern bool broder_tab_drag_accept(void *strip, void *sourceStrip, void *tab);
extern void *broder_tab_drag_cell(void *strip, void *tab);
extern void *broder_tab_drag_detach(void *strip, void *tab, double x, double y);
extern void broder_tab_drag_source_moved(void *strip, void *tab, double x, double y);
extern void broder_tab_drag_source_end(void *strip);
static NSPasteboardType const tabType = @"org.libred.broder.tab";
static NSHashTable *tabStrips;

@interface BroderTabStrip : NSView
@property(strong) CALayer *insertion;
- (void)clearDrag;
@end

@interface BroderTabButton : NSButton <NSDraggingSource>
@property(weak) BroderTabStrip *strip;
@property(copy) NSString *tabIdentifier;
@property(weak) NSView *draggedCell;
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

static BroderTabStrip *tabStripAtPoint(NSPoint point) {
    for (BroderTabStrip *strip in tabStrips) {
        if (!strip.window.visible) continue;
        NSPoint local = [strip convertPoint:[strip.window convertPointFromScreen:point] fromView:nil];
        if (NSPointInRect(local, strip.visibleRect)) return strip;
    }
    return nil;
}

static NSPanel *tabDragOverlay(NSRect frame, NSImage *image, NSRect imageFrame) {
    NSPanel *overlay = [[NSPanel alloc] initWithContentRect:frame
        styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
        backing:NSBackingStoreBuffered defer:NO];
    overlay.opaque = NO;
    overlay.backgroundColor = NSColor.clearColor;
    overlay.hasShadow = NO;
    overlay.ignoresMouseEvents = YES;
    overlay.hidesOnDeactivate = NO;
    overlay.animationBehavior = NSWindowAnimationBehaviorNone;
    overlay.level = CGWindowLevelForKey(kCGDraggingWindowLevelKey);
    NSImageView *ghost = [[NSImageView alloc] initWithFrame:imageFrame];
    ghost.image = image;
    ghost.imageScaling = NSImageScaleNone;
    ghost.wantsLayer = YES;
    [overlay.contentView addSubview:ghost];
    return overlay;
}

static void closeTabDragOverlay(NSPanel *overlay) {
    [overlay.parentWindow removeChildWindow:overlay];
    [overlay orderOut:nil];
}

@implementation BroderTabButton
- (BOOL)isFlipped { return YES; }
- (void)prepareContentsPreview {
    if (!self.contentsPreview) self.contentsPreview = tabContentsPreview(nil);
    NSView *content = self.previewContent;
    if (!content || NSIsEmptyRect(content.bounds)) return;
    NSUInteger generation = ++self.previewGeneration;
    __weak BroderTabButton *weak = self;
    void (^finish)(NSImage *) = ^(NSImage *snapshot) {
        BroderTabButton *source = weak;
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
- (void)hideHoverPreview {
    [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(showHoverPreview) object:nil];
    closeTabDragOverlay(self.hoverOverlay);
    self.hoverOverlay = nil;
}
- (void)showHoverPreview {
    if (!self.window.visible || !NSApp.active || self.dragImage || !self.contentsPreview) return;
    NSRect tab = [self.window convertRectToScreen:[self convertRect:self.bounds toView:nil]];
    NSRect frame = NSMakeRect(NSMinX(tab), NSMinY(tab) - 226, 320, 220);
    NSRect screen = self.window.screen.visibleFrame;
    frame.origin.x = MIN(MAX(frame.origin.x, NSMinX(screen)), NSMaxX(screen) - frame.size.width);
    frame.origin.y = MAX(frame.origin.y, NSMinY(screen));
    self.hoverOverlay = tabDragOverlay(frame, self.contentsPreview, NSMakeRect(0, 0, 320, 220));
    self.hoverOverlay.level = NSFloatingWindowLevel;
    self.hoverOverlay.hasShadow = YES;
    [self.window addChildWindow:self.hoverOverlay ordered:NSWindowAbove];
    [self.hoverOverlay orderFront:nil];
}
- (void)mouseEntered:(NSEvent *)event {
    if (self.dragImage) return;
    [self prepareContentsPreview];
    [self performSelector:@selector(showHoverPreview) withObject:nil afterDelay:0.35];
}
- (void)mouseExited:(NSEvent *)event { [self hideHoverPreview]; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.previewTracking) [self removeTrackingArea:self.previewTracking];
    self.previewTracking = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveInKeyWindow | NSTrackingInVisibleRect owner:self userInfo:nil];
    [self addTrackingArea:self.previewTracking];
    if (!self.window.visible) [self hideHoverPreview];
}
- (void)viewWillMoveToWindow:(NSWindow *)window {
    if (window != self.window) [self hideHoverPreview];
    [super viewWillMoveToWindow:window];
}
- (void)mouseDown:(NSEvent *)event {
    [self hideHoverPreview];
    if (!self.strip || !self.enabled || (event.modifierFlags & NSEventModifierFlagControl)) {
        [super mouseDown:event];
        return;
    }
    // Defer the click until release: selecting a selected tab opens the address
    // palette, which must never happen merely because the user started a drag.
    __attribute__((objc_precise_lifetime)) BroderTabButton *keep = self;
    while (self.window) {
        NSEvent *next = [self.window nextEventMatchingMask:NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp];
        if (!next) return;
        NSPoint point = [self convertPoint:next.locationInWindow fromView:nil];
        if (next.type == NSEventTypeLeftMouseUp) {
            if (NSPointInRect(point, self.visibleRect)) [self performClick:nil];
            return;
        }
        if (hypot(next.locationInWindow.x - event.locationInWindow.x,
                  next.locationInWindow.y - event.locationInWindow.y) < 5) continue;
        NSView *cell = self.superview;
        // Restore the favicon for the tab-shaped drag image instead of its hover X.
        [cell mouseExited:next];
        NSBitmapImageRep *rep = [cell bitmapImageRepForCachingDisplayInRect:cell.bounds];
        [cell cacheDisplayInRect:cell.bounds toBitmapImageRep:rep];
        NSImage *image = [[NSImage alloc] initWithSize:cell.bounds.size];
        [image addRepresentation:rep];
        NSPasteboardItem *payload = [NSPasteboardItem new];
        [payload setString:self.tabIdentifier forType:tabType];
        NSDraggingItem *item = [[NSDraggingItem alloc] initWithPasteboardWriter:payload];
        [item setDraggingFrame:[self convertRect:cell.bounds fromView:cell] contents:image];
        NSRect start = [self.window convertRectToScreen:[cell convertRect:cell.bounds toView:nil]];
        NSPoint pointer = [self.window convertPointToScreen:next.locationInWindow];
        self.dragFrame = start;
        self.dragGrabOffset = NSMakePoint(pointer.x - start.origin.x, pointer.y - start.origin.y);
        broder_tab_drag_begin((__bridge void *)self.strip, (__bridge void *)self.tabIdentifier);
        self.draggedCell = cell;
        self.dragImage = image;
        self.dragTabImage = image;
        self.dragShowingContents = NO;
        self.dragContentsAllowed = [self.previewContent isKindOfClass:WKWebView.class];
        if (self.dragContentsAllowed) [self prepareContentsPreview];
        NSDraggingSession *session = [keep beginDraggingSessionWithItems:@[item] event:next source:keep];
        // Own the return animation: AppKit's cached starting frame can differ
        // from the restored cell after scrolling or a sticky-tab layout change.
        session.animatesToStartingPositionsOnCancelOrFail = NO;
        return;
    }
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}
- (BOOL)ignoreModifierKeysForDraggingSession:(NSDraggingSession *)session { return YES; }
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)point {
    if (session) point = session.draggingLocation;
    // Snapshot first, then hide the whole cell for the session, including while
    // outside the strip. Destination exit is not the end of a source drag.
    self.draggedCell.hidden = YES;
    self.dragCancelledByEscape = NO;
    __weak BroderTabButton *weak = self;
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
- (void)setContentsDragPreview:(BOOL)contents {
    contents = contents && self.dragContentsAllowed;
    if (!self.dragImage || self.dragShowingContents == contents) return;
    if (contents && !self.contentsPreview) [self prepareContentsPreview];
    self.dragShowingContents = contents;
    self.dragImage = contents ? self.contentsPreview : self.dragTabImage;
    NSSize size = self.dragImage.size;
    NSPoint grab = contents ? NSMakePoint(size.width / 2, size.height - 15) : self.dragGrabOffset;
    self.dragFrame = NSMakeRect(self.dragPointer.x - grab.x, self.dragPointer.y - grab.y, size.width, size.height);
    // A deliberate image change, with no system scaling or shrink animation.
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [self.dragOverlay setFrame:self.dragFrame display:NO];
    NSImageView *ghost = self.dragOverlay.contentView.subviews.firstObject;
    ghost.frame = NSMakeRect(0, 0, size.width, size.height);
    ghost.image = self.dragImage;
    [CATransaction commit];
}
- (void)draggingSession:(NSDraggingSession *)session movedToPoint:(NSPoint)point {
    if (!self.dragImage) return;
    if (session) point = session.draggingLocation;
    self.dragPointer = point;
    [self setContentsDragPreview:tabStripAtPoint(point) == nil];
    NSPoint grab = self.dragShowingContents ? NSMakePoint(self.dragImage.size.width / 2, self.dragImage.size.height - 15) : self.dragGrabOffset;
    self.dragFrame = NSMakeRect(point.x - grab.x, point.y - grab.y,
        self.dragImage.size.width, self.dragImage.size.height);
    // Move only the origin. Crossing a destination never resizes the preview.
    [self.dragOverlay setFrameOrigin:self.dragFrame.origin];
    broder_tab_drag_source_moved((__bridge void *)self.strip, (__bridge void *)self.tabIdentifier, point.x, point.y);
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
        BroderTabStrip *destination = (__bridge BroderTabStrip *)broder_tab_drag_detach(
            (__bridge void *)self.strip, (__bridge void *)self.tabIdentifier, point.x, point.y);
        if (destination) {
            self.strip = destination;
            self.draggedCell = (__bridge NSView *)broder_tab_drag_cell((__bridge void *)destination, (__bridge void *)self.tabIdentifier);
            self.draggedCell.hidden = YES;
        }
    }
    broder_tab_drag_source_end((__bridge void *)self.strip);
    NSView *cell = self.draggedCell;
    NSImage *image = self.dragImage;
    NSPanel *liveOverlay = self.dragOverlay;
    NSRect start = self.dragFrame;
    self.draggedCell = nil;
    self.dragImage = nil;
    self.dragTabImage = nil;
    self.dragOverlay = nil;
    // Restore order and sticky positioning while the source is still hidden.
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

// Read NSURL objects rather than text paths so spaces, Unicode, # and % retain
// filesystem meaning. Never treat arbitrary pasteboard text as a file or URL.
static NSArray<NSURL *> *readFiles(NSPasteboard *pasteboard) {
    NSArray *urls = [pasteboard readObjectsForClasses:@[NSURL.class]
        options:@{NSPasteboardURLReadingFileURLsOnlyKey: @YES}];
    NSMutableArray *files = [NSMutableArray array];
    for (NSURL *url in urls) {
        NSNumber *regular = nil;
        if (url.isFileURL && [url getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil]
            && regular.boolValue && [NSFileManager.defaultManager isReadableFileAtPath:url.path]) {
            [files addObject:url];
        }
    }
    return files;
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

@implementation BroderTabStrip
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
        if (!tabStrips) tabStrips = [NSHashTable weakObjectsHashTable];
        [tabStrips addObject:self];
    }
    return self;
}
- (NSString *)sourceTab:(id<NSDraggingInfo>)sender {
    id source = sender.draggingSource;
    if (![source isKindOfClass:BroderTabButton.class]) return nil;
    BroderTabButton *button = source;
    NSString *identifier = [sender.draggingPasteboard stringForType:tabType];
    return [button.tabIdentifier isEqualToString:identifier] && broder_tab_drag_accept((__bridge void *)self,
        (__bridge void *)button.strip, (__bridge void *)identifier) ? identifier : nil;
}
- (NSDragOperation)operation:(id<NSDraggingInfo>)sender {
    // A tab from another window must not fall through to file handling.
    if ([sender.draggingPasteboard.types containsObject:tabType]) {
        return [self sourceTab:sender] && (sender.draggingSourceOperationMask & NSDragOperationMove)
            ? NSDragOperationMove : NSDragOperationNone;
    }
    if (!(sender.draggingSourceOperationMask & NSDragOperationCopy)) return NSDragOperationNone;
    NSUInteger count = readFiles(sender.draggingPasteboard).count;
    if (count) sender.numberOfValidItemsForDrop = count;
    return count ? NSDragOperationCopy : NSDragOperationNone;
}
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)sender { return [self draggingUpdated:sender]; }
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)sender {
    NSDragOperation operation = [self operation:sender];
    if (!operation) { [self clearDrag]; return operation; }
    broder_tab_drag_hover((__bridge void *)self, (__bridge void *)[self sourceTab:sender],
        [self convertPoint:sender.draggingLocation fromView:nil].x, true);
    if (operation == NSDragOperationMove) [(BroderTabButton *)sender.draggingSource setContentsDragPreview:NO];
    return operation;
}
- (BOOL)wantsPeriodicDraggingUpdates { return YES; }
- (void)clearDrag {
    self.insertion.hidden = YES;
    broder_tab_drag_exit((__bridge void *)self);
}
- (void)draggingExited:(id<NSDraggingInfo>)sender {
    [self clearDrag];
    if ([sender.draggingSource isKindOfClass:BroderTabButton.class])
        [(BroderTabButton *)sender.draggingSource setContentsDragPreview:YES];
}
- (void)draggingEnded:(id<NSDraggingInfo>)sender { [self clearDrag]; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender {
    NSDragOperation operation = [self operation:sender];
    sender.animatesToDestination = NO;
    return operation != NSDragOperationNone;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSDragOperation operation = [self operation:sender];
    if (!operation) { [self clearDrag]; return NO; }
    broder_tab_drag_hover((__bridge void *)self, (__bridge void *)[self sourceTab:sender],
        [self convertPoint:sender.draggingLocation fromView:nil].x, false);
    BOOL result = broder_tab_drag_drop((__bridge void *)self, (__bridge void *)[self sourceTab:sender],
        operation == NSDragOperationCopy ? (__bridge void *)readFiles(sender.draggingPasteboard) : NULL);
    if (result && operation == NSDragOperationMove) {
        BroderTabButton *source = sender.draggingSource;
        source.strip = self;
        source.draggedCell = (__bridge NSView *)broder_tab_drag_cell((__bridge void *)self, (__bridge void *)source.tabIdentifier);
        source.draggedCell.hidden = YES;
    }
    [self clearDrag];
    return result;
}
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

void broder_tab_drag_bind(void *button, void *strip, void *identifier, void *content, void *title) {
    BroderTabButton *source = (__bridge BroderTabButton *)button;
    source.strip = (__bridge BroderTabStrip *)strip;
    source.tabIdentifier = (__bridge NSString *)identifier;
    NSView *view = (__bridge NSView *)content;
    NSString *label = (__bridge NSString *)title;
    if (source.previewContent != view || ![source.previewTitle isEqualToString:label]) {
        source.previewGeneration++;
        source.contentsPreview = nil;
        source.previewReady = NO;
        source.previewContent = view;
        source.previewTitle = label;
    }
}
void broder_tab_drag_indicator(void *strip, double x, bool visible) {
    BroderTabStrip *view = (__bridge BroderTabStrip *)strip;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    view.insertion.backgroundColor = NSColor.controlAccentColor.CGColor;
    view.insertion.frame = CGRectMake(x - 1.5, 4, 3, 32);
    view.insertion.hidden = !visible;
    [CATransaction commit];
}

void broder_tab_drag_move(void *value, double x, bool animate) {
    NSView *view = (__bridge NSView *)value;
    CALayer *layer = view.layer;
    // Retarget from the displayed position when the pointer changes direction
    // before the previous move finishes. Model frames stay accurate for layout.
    CALayer *presentation = [layer animationForKey:@"broder.tab-reorder"] ? layer.presentationLayer : nil;
    CGPoint start = presentation ? presentation.position : layer.position;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [view setFrameOrigin:NSMakePoint(x, 5)];
    [layer removeAnimationForKey:@"broder.tab-reorder"];
    if (animate && !view.hidden && !NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) {
        CABasicAnimation *move = [CABasicAnimation animationWithKeyPath:@"position"];
        move.fromValue = [NSValue valueWithPoint:start];
        move.toValue = [NSValue valueWithPoint:layer.position];
        move.duration = 0.20;
        move.timingFunction = [CAMediaTimingFunction functionWithControlPoints:0.2 :0.8 :0.2 :1.0];
        [layer addAnimation:move forKey:@"broder.tab-reorder"];
    }
    [CATransaction commit];
}
