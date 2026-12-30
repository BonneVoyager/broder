//! Interruptible native layer animations. Model frames are always the final layout.
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" fn CACurrentMediaTime() f64;

pub fn enabled() bool {
    return !o.send(o.send(o.cls("NSWorkspace"), "sharedWorkspace", o.Id, .{}), "accessibilityDisplayShouldReduceMotion", bool, .{});
}

pub fn number(value: f64) o.Id {
    return o.send(o.cls("NSNumber"), "numberWithDouble:", o.Id, .{value});
}

pub fn basic(layer: o.Id, path: []const u8, key: []const u8, from: o.Id, to: o.Id, duration: f64, delay: f64) o.Id {
    const animation = o.send(o.cls("CABasicAnimation"), "animationWithKeyPath:", o.Id, .{o.string(path)});
    o.send(animation, "setFromValue:", void, .{from});
    o.send(animation, "setToValue:", void, .{to});
    o.send(animation, "setDuration:", void, .{duration});
    o.send(animation, "setTimingFunction:", void, .{o.send(o.cls("CAMediaTimingFunction"), "functionWithControlPoints::::", o.Id, .{ @as(f32, 0.2), @as(f32, 0.8), @as(f32, 0.2), @as(f32, 1) })});
    if (delay > 0) {
        o.send(animation, "setBeginTime:", void, .{CACurrentMediaTime() + delay});
        o.send(animation, "setFillMode:", void, .{o.string("backwards")});
    }
    o.send(layer, "addAnimation:forKey:", void, .{ animation, o.string(key) });
    return animation;
}

pub fn scalar(layer: o.Id, path: []const u8, key: []const u8, from: f64, to: f64, duration: f64, delay: f64) void {
    _ = basic(layer, path, key, number(from), number(to), duration, delay);
}

pub fn frame(view: o.Id, target: o.Rect, animate: bool) void {
    const layer = o.send(view, "layer", o.Id, .{});
    const running = o.send(layer, "animationForKey:", o.Id, .{o.string("origami.tab-position")}) != null or o.send(layer, "animationForKey:", o.Id, .{o.string("origami.tab-size")}) != null;
    // A newly inserted view already has its icon-width model frame. Only use
    // presentation geometry when retargeting an animation that is in flight.
    const source = if (running) o.send(layer, "presentationLayer", o.Id, .{}) orelse layer else layer;
    const position = o.send(source, "position", o.Point, .{});
    const bounds = o.send(source, "bounds", o.Rect, .{});
    o.send(o.cls("CATransaction"), "begin", void, .{});
    defer o.send(o.cls("CATransaction"), "commit", void, .{});
    o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
    n.frame(view, target);
    o.send(layer, "removeAnimationForKey:", void, .{o.string("origami.tab-position")});
    o.send(layer, "removeAnimationForKey:", void, .{o.string("origami.tab-size")});
    if (!animate or !enabled() or o.send(view, "isHidden", bool, .{})) return;
    _ = basic(layer, "position", "origami.tab-position", o.send(o.cls("NSValue"), "valueWithPoint:", o.Id, .{position}), o.send(o.cls("NSValue"), "valueWithPoint:", o.Id, .{o.send(layer, "position", o.Point, .{})}), 0.28, 0);
    _ = basic(layer, "bounds", "origami.tab-size", o.send(o.cls("NSValue"), "valueWithRect:", o.Id, .{bounds}), o.send(o.cls("NSValue"), "valueWithRect:", o.Id, .{o.send(layer, "bounds", o.Rect, .{})}), 0.28, 0);
}

/// This layer is owned by the tab, so AppKit cannot retarget its anchor/frames.
/// Scale about its fixed center anchor, briefly overshoot, then settle.
pub fn pop(layer: o.Id, from: f64, delay: f64) void {
    const animation = o.send(o.cls("CAKeyframeAnimation"), "animationWithKeyPath:", o.Id, .{o.string("transform.scale")});
    const values = [_]o.Id{ number(from), number(1.09), number(1) };
    const times = [_]o.Id{ number(0), number(0.46), number(1) };
    const curves = [_]o.Id{
        o.send(o.cls("CAMediaTimingFunction"), "functionWithControlPoints::::", o.Id, .{ @as(f32, 0.12), @as(f32, 0.85), @as(f32, 0.2), @as(f32, 1) }),
        o.send(o.cls("CAMediaTimingFunction"), "functionWithName:", o.Id, .{o.string("easeInEaseOut")}),
    };
    o.send(animation, "setValues:", void, .{o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &values, @as(usize, values.len) })});
    o.send(animation, "setKeyTimes:", void, .{o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &times, @as(usize, times.len) })});
    o.send(animation, "setTimingFunctions:", void, .{o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &curves, @as(usize, curves.len) })});
    o.send(animation, "setDuration:", void, .{@as(f64, 0.18)});
    if (delay > 0) {
        o.send(animation, "setBeginTime:", void, .{CACurrentMediaTime() + delay});
        o.send(animation, "setFillMode:", void, .{o.string("backwards")});
    }
    o.send(layer, "addAnimation:forKey:", void, .{ animation, o.string("origami.favicon-pop") });
}
