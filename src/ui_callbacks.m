// Ownership/event ABI only. Control construction, properties, layout and state live in Zig.
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

@class BroderUIAction;
@interface BroderUIScope : NSObject
@property BOOL active;
@property(strong) NSHashTable<BroderUIAction *> *actions;
- (void)cancel;
@end

@interface BroderUIAction : NSObject
@property(strong) BroderUIScope *scope;
@property void *context;
@property BOOL (*invoke)(void *, void *, NSUInteger);
@property void (*destroy)(void *);
@property NSUInteger dispatchDepth;
- (void)invalidate;
- (BOOL)dispatch:(id)sender event:(NSUInteger)event;
- (void)perform:(id)sender;
@end
@implementation BroderUIAction
- (BOOL)dispatch:(id)sender event:(NSUInteger)event {
    // A callback may rebuild its own view tree. Keep the sender, target and payload
    // alive until it returns even if that removes the last hierarchy reference.
    __attribute__((objc_precise_lifetime)) BroderUIAction *keep = self;
    __attribute__((objc_precise_lifetime)) id source = sender;
    if (!keep.scope.active) return NO;
    keep.dispatchDepth += 1;
    BOOL result = keep.invoke(keep.context, (__bridge void *)source, event);
    keep.dispatchDepth -= 1;
    if (!keep.scope.active) [keep invalidate];
    return result;
}
- (void)perform:(id)sender { [self dispatch:sender event:0]; }
- (void)invalidate {
    if (_dispatchDepth || !_destroy) return;
    void (*destroy)(void *) = _destroy;
    void *context = _context;
    _destroy = NULL;
    _context = NULL;
    destroy(context);
}
- (void)dealloc { if (_destroy) _destroy(_context); }
@end

@implementation BroderUIScope
- (void)cancel {
    NSCAssert(NSThread.isMainThread, @"UI scopes must be cancelled on the main thread");
    self.active = NO;
    // Native field editors can retain a control after its window closes. Release
    // callback storage now, except for a handler currently on the call stack.
    for (BroderUIAction *action in self.actions.allObjects) [action invalidate];
}
@end

@interface BroderUIFieldDelegate : NSObject <NSTextFieldDelegate>
@property(strong) BroderUIAction *change;
@property(strong) BroderUIAction *command;
@end
@implementation BroderUIFieldDelegate
- (void)controlTextDidChange:(NSNotification *)notification {
    [self.change dispatch:notification.object event:0];
}
- (BOOL)control:(NSControl *)control textView:(NSTextView *)editor doCommandBySelector:(SEL)selector {
    if (editor.hasMarkedText) return NO; // Let the input method finish composition.
    NSUInteger event;
    if (selector == @selector(cancelOperation:)) event = 1;
    else if (selector == @selector(insertNewline:)) event = 2;
    else if (selector == @selector(moveUp:)) event = 3;
    else if (selector == @selector(moveDown:)) event = 4;
    else if (selector == @selector(insertTab:)) event = 5;
    else if (selector == @selector(deleteBackward:)) event = 6;
    else return NO;
    return [self.command dispatch:control event:event];
}
@end

static char actionKey, fieldDelegateKey;
void *broder_ui_scope_create(void) {
    NSCAssert(NSThread.isMainThread, @"UI scopes must be created on the main thread");
    BroderUIScope *scope = [BroderUIScope new];
    scope.active = YES;
    scope.actions = [NSHashTable weakObjectsHashTable];
    return (__bridge_retained void *)scope;
}
void broder_ui_scope_cancel(void *value) { [(__bridge BroderUIScope *)value cancel]; }
void broder_ui_scope_release(void *value) {
    BroderUIScope *scope = (__bridge_transfer BroderUIScope *)value;
    [scope cancel];
}
void broder_ui_bind(void *view, unsigned slot, void *scope, void *context,
                    BOOL (*invoke)(void *, void *, NSUInteger), void (*destroy)(void *)) {
    NSCAssert(NSThread.isMainThread, @"UI handlers must be bound on the main thread");
    BroderUIAction *action = [BroderUIAction new];
    action.scope = (__bridge BroderUIScope *)scope;
    action.context = context;
    action.invoke = invoke;
    action.destroy = destroy;
    [action.scope.actions addObject:action];
    if (!action.scope.active) [action invalidate];
    NSControl *control = (__bridge NSControl *)view;
    if (slot == 0) {
        objc_setAssociatedObject(control, &actionKey, action, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        control.target = action;
        control.action = @selector(perform:);
    } else {
        BroderUIFieldDelegate *delegate = objc_getAssociatedObject(control, &fieldDelegateKey);
        if (!delegate) {
            delegate = [BroderUIFieldDelegate new];
            objc_setAssociatedObject(control, &fieldDelegateKey, delegate, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            ((NSTextField *)control).delegate = delegate;
        }
        if (slot == 1) delegate.change = action;
        else delegate.command = action;
    }
}

// Tracking-area ownership/event routing; Zig supplies both persistent controls.
@interface BroderUIHoverHost : NSView
@property(weak) NSView *normal;
@property(weak) NSView *hover;
// Lies beneath everything else, and is in the view tree, only while hovered.
// A hidden glass view is still drawn into cached displays, so it is removed.
@property(strong, nonatomic) NSView *backdrop;
@property(nonatomic) BOOL hovering;
@property(strong) NSTrackingArea *area;
// Told when the pointer enters or leaves, with the host and the new state.
@property(nonatomic) void (*observer)(void *, void *, BOOL);
@property(nonatomic) void *observerContext;
@end
@implementation BroderUIHoverHost
- (BOOL)isFlipped { return YES; }
- (void)setHovering:(BOOL)value {
    BOOL changed = _hovering != value;
    _hovering = value;
    if (self.normal.hidden != value) self.normal.hidden = value;
    if (self.hover.hidden == value) self.hover.hidden = !value;
    [self placeBackdrop];
    if (changed && self.observer) self.observer(self.observerContext, (__bridge void *)self, value);
}
- (void)setBackdrop:(NSView *)backdrop {
    _backdrop = backdrop;
    [self placeBackdrop];
}
- (void)placeBackdrop {
    NSView *backdrop = self.backdrop;
    if (self.hovering && backdrop && backdrop.superview != self) {
        backdrop.frame = self.bounds;
        [self addSubview:backdrop positioned:NSWindowBelow relativeTo:nil];
    } else if (!self.hovering && backdrop.superview == self) [backdrop removeFromSuperview];
}
- (NSView *)hitTest:(NSPoint)point {
    NSPoint local = [self convertPoint:point fromView:self.superview];
    if (!NSPointInRect(local, self.visibleRect)) return [super hitTest:point];
    if (self.hovering && self.hover && NSPointInRect(local, self.hover.frame)) return self.hover;
    // A click can arrive without a preceding mouseMoved (accessibility/warped
    // cursor). It lands on what was shown; hovering can move the host's controls.
    NSView *hit = [super hitTest:point];
    [self setHovering:YES];
    return hit;
}
- (void)mouseEntered:(NSEvent *)event { [self setHovering:YES]; }
- (void)mouseExited:(NSEvent *)event { [self setHovering:NO]; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.area) [self removeTrackingArea:self.area];
    self.area = [[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect | NSTrackingEnabledDuringMouseDrag
        owner:self userInfo:nil];
    [self addTrackingArea:self.area];
    // Hidden windows cannot be hovered. Do not let the real desktop pointer
    // influence an unordered test window's icons or screenshot.
    BOOL hovering = NO;
    if (self.window.visible) {
        NSPoint point = [self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil];
        hovering = NSPointInRect(point, self.visibleRect);
    }
    [self setHovering:hovering];
}
@end
void broder_ui_hover_swap(void *parent, void *normal, void *hover) {
    BroderUIHoverHost *host = (__bridge BroderUIHoverHost *)parent;
    host.normal = (__bridge NSView *)normal;
    host.hover = (__bridge NSView *)hover;
    [host setHovering:NO];
}
// The view hidden while hovered, or none; the old one is shown again.
void broder_ui_hover_normal(void *parent, void *normal) {
    BroderUIHoverHost *host = (__bridge BroderUIHoverHost *)parent;
    NSView *view = (__bridge NSView *)normal;
    if (host.normal == view) return;
    host.normal.hidden = NO;
    host.normal = view;
    view.hidden = host.hovering;
}
void broder_ui_hover_observe(void *parent, void (*observer)(void *, void *, BOOL), void *context) {
    BroderUIHoverHost *host = (__bridge BroderUIHoverHost *)parent;
    host.observer = observer;
    host.observerContext = context;
}

// A button can reveal a decorative tab backdrop without drawing an AppKit bezel.
@interface BroderUIHoverButton : NSButton
@property(weak) NSView *hoverBackground;
@property(strong) NSTrackingArea *hoverArea;
@end
@implementation BroderUIHoverButton
- (BOOL)isFlipped { return YES; }
- (void)mouseEntered:(NSEvent *)event { self.hoverBackground.hidden=NO; }
- (void)mouseExited:(NSEvent *)event { self.hoverBackground.hidden=YES; }
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    if (self.hoverArea) [self removeTrackingArea:self.hoverArea];
    self.hoverArea=[[NSTrackingArea alloc] initWithRect:NSZeroRect
        options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways | NSTrackingInVisibleRect
        owner:self userInfo:nil];
    [self addTrackingArea:self.hoverArea];
    BOOL hovering=self.window.visible && NSPointInRect([self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil],self.visibleRect);
    self.hoverBackground.hidden=!hovering;
}
@end
