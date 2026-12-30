#import <AppKit/AppKit.h>

// Only event presence is forwarded. No key contents or global input monitoring.
// Codes are shared with NativeActivity in app.zig.
@interface OrigamiActivity : NSObject
@property(nonatomic) void (*callback)(unsigned);
@property(nonatomic, strong) id input;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) NSMutableArray *observers;
@property(nonatomic, strong) NSMutableArray *workspaceObservers;
- (void)invalidate;
@end
@implementation OrigamiActivity
- (void)invalidate {
    _callback = NULL;
    if (_input) [NSEvent removeMonitor:_input];
    _input = nil;
    [_timer invalidate];
    _timer = nil;
    for (id token in _observers) [NSNotificationCenter.defaultCenter removeObserver:token];
    for (id token in _workspaceObservers) [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:token];
    [_observers removeAllObjects];
    [_workspaceObservers removeAllObjects];
}
@end

void *origami_activity_start(void (*callback)(unsigned)) {
    OrigamiActivity *token = [OrigamiActivity new];
    token.callback = callback;
    token.observers = [NSMutableArray new];
    token.workspaceObservers = [NSMutableArray new];
    __weak OrigamiActivity *weakToken = token;
    NSEventMask mask = NSEventMaskKeyDown | NSEventMaskFlagsChanged |
        NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown |
        NSEventMaskLeftMouseDragged | NSEventMaskRightMouseDragged | NSEventMaskOtherMouseDragged |
        NSEventMaskScrollWheel | NSEventMaskMagnify | NSEventMaskSwipe | NSEventMaskRotate;
    token.input = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent *(NSEvent *event) {
        OrigamiActivity *owner = weakToken;
        if (owner.callback && NSApp.active) owner.callback(1);
        return event;
    }];
    // A lightweight fallback also catches visibility changes. The Zig tracker
    // uses the deadline, never this timer's possibly delayed delivery time.
    token.timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        OrigamiActivity *owner = weakToken;
        if (owner.callback) owner.callback(0);
    }];
    [NSRunLoop.mainRunLoop addTimer:token.timer forMode:NSRunLoopCommonModes];
    NSArray *names = @[NSApplicationDidBecomeActiveNotification, NSApplicationDidResignActiveNotification,
        NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
        NSWindowDidMiniaturizeNotification, NSWindowDidDeminiaturizeNotification,
        NSWindowDidChangeOcclusionStateNotification];
    for (NSString *name in names) {
        id observer = [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *notification) {
            OrigamiActivity *owner = weakToken;
            if (!owner.callback) return;
            unsigned code = [name isEqual:NSApplicationDidBecomeActiveNotification] ? 2 :
                [name isEqual:NSApplicationDidResignActiveNotification] ? 3 : 0;
            owner.callback(code);
        }];
        [token.observers addObject:observer];
    }
    NSArray *workspaceNames = @[NSWorkspaceWillSleepNotification, NSWorkspaceDidWakeNotification,
        NSWorkspaceScreensDidSleepNotification, NSWorkspaceScreensDidWakeNotification,
        NSWorkspaceSessionDidResignActiveNotification, NSWorkspaceSessionDidBecomeActiveNotification];
    [workspaceNames enumerateObjectsUsingBlock:^(NSString *name, NSUInteger index, BOOL *stop) {
        id observer = [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *notification) {
            OrigamiActivity *owner = weakToken;
            if (owner.callback) owner.callback((unsigned)index + 4);
        }];
        [token.workspaceObservers addObject:observer];
    }];
    return (__bridge_retained void *)token;
}
void origami_activity_stop(void *value) {
    if (!value) return;
    OrigamiActivity *token = (__bridge_transfer OrigamiActivity *)value;
    [token invalidate];
}
