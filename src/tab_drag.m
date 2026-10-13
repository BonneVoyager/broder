// AppKit owns drag sessions, pasteboards and images. Zig owns tab order and layout.
#import <AppKit/AppKit.h>
#import <QuartzCore/QuartzCore.h>

extern void broder_tab_drag_begin(void *strip, void *tab);
extern void broder_tab_drag_hover(void *strip, void *tab, double x, bool scroll);
extern void broder_tab_drag_exit(void *strip);
extern bool broder_tab_drag_drop(void *strip, void *tab, void *files);
static NSPasteboardType const tabType = @"org.libred.broder.tab";

@interface BroderTabStrip : NSView
@property(strong) CALayer *insertion;
- (void)clearDrag;
@end

@interface BroderTabButton : NSButton <NSDraggingSource>
@property(weak) BroderTabStrip *strip;
@property(copy) NSString *tabIdentifier;
@property(weak) NSView *draggedCell;
@end

@implementation BroderTabButton
- (BOOL)isFlipped { return YES; }
- (void)mouseDown:(NSEvent *)event {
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
        broder_tab_drag_begin((__bridge void *)self.strip, (__bridge void *)self.tabIdentifier);
        self.draggedCell = cell;
        NSDraggingSession *session = [keep beginDraggingSessionWithItems:@[item] event:next source:keep];
        session.animatesToStartingPositionsOnCancelOrFail = YES;
        return;
    }
}
- (NSDragOperation)draggingSession:(NSDraggingSession *)session sourceOperationMaskForDraggingContext:(NSDraggingContext)context {
    return context == NSDraggingContextWithinApplication ? NSDragOperationMove : NSDragOperationNone;
}
- (BOOL)ignoreModifierKeysForDraggingSession:(NSDraggingSession *)session { return YES; }
- (void)draggingSession:(NSDraggingSession *)session willBeginAtPoint:(NSPoint)point {
    // Snapshot first, then hide the whole cell for the session, including while
    // outside the strip. Destination exit is not the end of a source drag.
    self.draggedCell.hidden = YES;
}
- (void)draggingSession:(NSDraggingSession *)session endedAtPoint:(NSPoint)point operation:(NSDragOperation)operation {
    self.draggedCell.hidden = NO;
    self.draggedCell = nil;
    [self.strip clearDrag];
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
    }
    return self;
}
- (NSString *)sourceTab:(id<NSDraggingInfo>)sender {
    id source = sender.draggingSource;
    if (![source isKindOfClass:BroderTabButton.class]) return nil;
    BroderTabButton *button = source;
    if (button.strip != self || button.window != self.window) return nil;
    NSString *identifier = [sender.draggingPasteboard stringForType:tabType];
    return [button.tabIdentifier isEqualToString:identifier] ? identifier : nil;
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
    return operation;
}
- (BOOL)wantsPeriodicDraggingUpdates { return YES; }
- (void)clearDrag {
    self.insertion.hidden = YES;
    broder_tab_drag_exit((__bridge void *)self);
}
- (void)draggingExited:(id<NSDraggingInfo>)sender { [self clearDrag]; }
- (void)draggingEnded:(id<NSDraggingInfo>)sender { [self clearDrag]; }
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)sender { return [self operation:sender] != NSDragOperationNone; }
- (BOOL)performDragOperation:(id<NSDraggingInfo>)sender {
    NSDragOperation operation = [self operation:sender];
    if (!operation) { [self clearDrag]; return NO; }
    broder_tab_drag_hover((__bridge void *)self, (__bridge void *)[self sourceTab:sender],
        [self convertPoint:sender.draggingLocation fromView:nil].x, false);
    BOOL result = broder_tab_drag_drop((__bridge void *)self, (__bridge void *)[self sourceTab:sender],
        operation == NSDragOperationCopy ? (__bridge void *)readFiles(sender.draggingPasteboard) : NULL);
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

void broder_tab_drag_bind(void *button, void *strip, void *identifier) {
    BroderTabButton *source = (__bridge BroderTabButton *)button;
    source.strip = (__bridge BroderTabStrip *)strip;
    source.tabIdentifier = (__bridge NSString *)identifier;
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
