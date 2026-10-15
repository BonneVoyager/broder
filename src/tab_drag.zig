//! Native tab-drop routing, preview geometry and tab-strip presentation.
const std = @import("std");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
const Id = o.Id;
const send = o.send;
const tab_type = "org.libred.broder.tab";
const copy: usize = 1;
const move: usize = 16;
var registered = false;
var strips: Id = null; // Process-wide weak registry of native tab strips.
extern "c" var NSPasteboardURLReadingFileURLsOnlyKey: Id;
extern "c" var NSURLIsRegularFileKey: Id;
extern "c" fn CGWindowLevelForKey(i32) i32;
extern "c" fn NSPointInRect(o.Point, o.Rect) bool;
extern "c" fn broder_tab_drag_begin(Id, Id) void;
extern "c" fn broder_tab_drag_hover(Id, Id, f64, bool) void;
extern "c" fn broder_tab_drag_exit(Id) void;
extern "c" fn broder_tab_drag_drop(Id, Id, Id) bool;
extern "c" fn broder_tab_drag_accept(Id, Id, Id) bool;
extern "c" fn broder_tab_drag_cell(Id, Id) Id;
extern "c" fn broder_tab_drag_source_moved(Id, Id, f64, f64) void;

pub fn register() void {
    if (registered) return;
    registered = true;
    const strip = o.cls("BroderTabStrip");
    inline for (.{
        .{ "sourceTab:", &sourceTab, "@@:@" },
        .{ "operation:", &operation, "Q@:@" },
        .{ "draggingEntered:", &updated, "Q@:@" },
        .{ "draggingUpdated:", &updated, "Q@:@" },
        .{ "wantsPeriodicDraggingUpdates", &periodic, "B@:" },
        .{ "clearDrag", &clear, "v@:" },
        .{ "draggingExited:", &exited, "v@:@" },
        .{ "draggingEnded:", &ended, "v@:@" },
        .{ "prepareForDragOperation:", &prepare, "B@:@" },
        .{ "performDragOperation:", &drop, "B@:@" },
    }) |entry| o.method(strip, entry[0], entry[1], entry[2]);
    const button = o.cls("BroderTabButton");
    o.method(button, "mouseDown:", &mouseDown, "v@:@");
    o.method(button, "draggingSession:sourceOperationMaskForDraggingContext:", &sourceMask, "Q@:@q");
    o.method(button, "ignoreModifierKeysForDraggingSession:", &ignoreModifiers, "B@:@");
    o.method(button, "setContentsDragPreview:", &setContents, "v@:B");
    o.method(button, "draggingSession:movedToPoint:", &moved, "v@:@{CGPoint=dd}");
}

pub fn contains(point: o.Point, rect: o.Rect) bool {
    return NSPointInRect(point, rect);
}

export fn broder_tab_strip_register(strip: Id) void {
    if (strips == null) strips = o.retain(send(o.cls("NSHashTable"), "weakObjectsHashTable", Id, .{}));
    send(strips, "addObject:", void, .{strip});
}

export fn broder_tab_strip_at_point(point: o.Point) Id {
    const live = send(strips, "allObjects", Id, .{});
    for (0..send(live, "count", usize, .{})) |i| {
        const strip = send(live, "objectAtIndex:", Id, .{i});
        const window = send(strip, "window", Id, .{});
        if (!send(window, "isVisible", bool, .{})) continue;
        const local = send(strip, "convertPoint:fromView:", o.Point, .{ send(window, "convertPointFromScreen:", o.Point, .{point}), @as(Id, null) });
        if (contains(local, send(strip, "visibleRect", o.Rect, .{}))) return strip;
    }
    return null;
}

// Returns an owned panel; callers either release it or transfer it to ARC.
pub export fn broder_tab_overlay_create(frame: o.Rect, image: Id, image_frame: o.Rect) Id {
    const panel = send(send(o.cls("NSPanel"), "alloc", Id, .{}), "initWithContentRect:styleMask:backing:defer:", Id, .{ frame, @as(usize, 1 << 7), @as(usize, 2), false });
    send(panel, "setOpaque:", void, .{false});
    send(panel, "setBackgroundColor:", void, .{n.color("clearColor")});
    send(panel, "setHasShadow:", void, .{false});
    send(panel, "setIgnoresMouseEvents:", void, .{true});
    send(panel, "setHidesOnDeactivate:", void, .{false});
    send(panel, "setAnimationBehavior:", void, .{@as(isize, 2)}); // NSWindowAnimationBehaviorNone
    send(panel, "setLevel:", void, .{@as(isize, CGWindowLevelForKey(12))}); // kCGDraggingWindowLevelKey
    const ghost = n.view("NSImageView", image_frame);
    defer o.release(ghost);
    send(ghost, "setImage:", void, .{image});
    send(ghost, "setImageScaling:", void, .{@as(usize, 2)}); // NSImageScaleNone
    send(ghost, "setWantsLayer:", void, .{true});
    n.add(send(panel, "contentView", Id, .{}), ghost);
    return panel;
}

pub export fn broder_tab_overlay_hide(panel: Id) void {
    send(send(panel, "parentWindow", Id, .{}), "removeChildWindow:", void, .{panel});
    send(panel, "orderOut:", void, .{@as(Id, null)});
}

// Read file URLs, never text paths, preserving Unicode, spaces, # and %.
export fn broder_tab_drag_read_files(pasteboard: Id) Id {
    const classes = [_]Id{o.cls("NSURL")};
    const options = send(o.cls("NSDictionary"), "dictionaryWithObject:forKey:", Id, .{ send(o.cls("NSNumber"), "numberWithBool:", Id, .{true}), NSPasteboardURLReadingFileURLsOnlyKey });
    const urls = send(pasteboard, "readObjectsForClasses:options:", Id, .{ send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &classes, @as(usize, classes.len) }), options });
    const files = send(o.cls("NSMutableArray"), "array", Id, .{});
    const manager = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    for (0..send(urls, "count", usize, .{})) |i| {
        const url = send(urls, "objectAtIndex:", Id, .{i});
        var regular: Id = null;
        if (send(url, "isFileURL", bool, .{}) and send(url, "getResourceValue:forKey:error:", bool, .{ &regular, NSURLIsRegularFileKey, @as(Id, null) }) and
            send(regular, "boolValue", bool, .{}) and send(manager, "isReadableFileAtPath:", bool, .{send(url, "path", Id, .{})}))
            send(files, "addObject:", void, .{url});
    }
    return files;
}

fn sourceTab(strip: Id, _: o.Sel, sender: Id) callconv(.c) Id {
    const source = send(sender, "draggingSource", Id, .{});
    if (!send(source, "isKindOfClass:", bool, .{o.cls("BroderTabButton")})) return null;
    const identifier = send(send(sender, "draggingPasteboard", Id, .{}), "stringForType:", Id, .{o.string(tab_type)});
    if (send(send(source, "tabIdentifier", Id, .{}), "isEqualToString:", bool, .{identifier}) and broder_tab_drag_accept(strip, send(source, "strip", Id, .{}), identifier)) return identifier;
    return null;
}

fn operation(strip: Id, selector: o.Sel, sender: Id) callconv(.c) usize {
    const pasteboard = send(sender, "draggingPasteboard", Id, .{});
    const mask = send(sender, "draggingSourceOperationMask", usize, .{});
    // Foreign tabs must not fall through to file handling.
    if (send(send(pasteboard, "types", Id, .{}), "containsObject:", bool, .{o.string(tab_type)}))
        return if (sourceTab(strip, selector, sender) != null and mask & move != 0) move else 0;
    if (mask & copy == 0) return 0;
    const count = send(broder_tab_drag_read_files(pasteboard), "count", usize, .{});
    if (count > 0) send(sender, "setNumberOfValidItemsForDrop:", void, .{@as(isize, @intCast(count))});
    return if (count > 0) copy else 0;
}

fn hover(strip: Id, selector: o.Sel, sender: Id, scroll: bool) void {
    const point = send(strip, "convertPoint:fromView:", o.Point, .{ send(sender, "draggingLocation", o.Point, .{}), @as(Id, null) });
    broder_tab_drag_hover(strip, sourceTab(strip, selector, sender), point.x, scroll);
}

fn updated(strip: Id, selector: o.Sel, sender: Id) callconv(.c) usize {
    const op = operation(strip, selector, sender);
    if (op == 0) {
        clear(strip, selector);
        return 0;
    }
    hover(strip, selector, sender, true);
    if (op == move) send(send(sender, "draggingSource", Id, .{}), "setContentsDragPreview:", void, .{false});
    return op;
}

fn periodic(_: Id, _: o.Sel) callconv(.c) bool {
    return true;
}
fn clear(strip: Id, _: o.Sel) callconv(.c) void {
    send(send(strip, "insertion", Id, .{}), "setHidden:", void, .{true});
    broder_tab_drag_exit(strip);
}
fn exited(strip: Id, selector: o.Sel, sender: Id) callconv(.c) void {
    clear(strip, selector);
    const source = send(sender, "draggingSource", Id, .{});
    if (send(source, "isKindOfClass:", bool, .{o.cls("BroderTabButton")})) send(source, "setContentsDragPreview:", void, .{true});
}
fn ended(strip: Id, selector: o.Sel, _: Id) callconv(.c) void {
    clear(strip, selector);
}
fn prepare(strip: Id, selector: o.Sel, sender: Id) callconv(.c) bool {
    const op = operation(strip, selector, sender);
    send(sender, "setAnimatesToDestination:", void, .{false});
    return op != 0;
}
fn drop(strip: Id, selector: o.Sel, sender: Id) callconv(.c) bool {
    const op = operation(strip, selector, sender);
    if (op == 0) {
        clear(strip, selector);
        return false;
    }
    hover(strip, selector, sender, false);
    const files = if (op == copy) broder_tab_drag_read_files(send(sender, "draggingPasteboard", Id, .{})) else null;
    const result = broder_tab_drag_drop(strip, sourceTab(strip, selector, sender), files);
    if (result and op == move) {
        const source = send(sender, "draggingSource", Id, .{});
        const cell = broder_tab_drag_cell(strip, send(source, "tabIdentifier", Id, .{}));
        send(source, "setStrip:", void, .{strip});
        send(source, "setDraggedCell:", void, .{cell});
        send(cell, "setHidden:", void, .{true});
    }
    clear(strip, selector);
    return result;
}

fn mouseDown(button: Id, _: o.Sel, event: Id) callconv(.c) void {
    _ = o.retain(button); // Actions and nested tracking may remove the sender.
    defer o.release(button);
    send(button, "hideHoverPreview", void, .{});
    if (send(button, "strip", Id, .{}) == null or !send(button, "isEnabled", bool, .{}) or send(event, "modifierFlags", usize, .{}) & (1 << 18) != 0) {
        o.superVoid(button, "NSButton", "mouseDown:", event);
        return;
    }
    // Release selects the tab; starting a drag must not open its address palette.
    while (send(button, "window", Id, .{}) != null) {
        const window = send(button, "window", Id, .{});
        const next = send(window, "nextEventMatchingMask:", Id, .{@as(usize, (1 << 6) | (1 << 2))}); // Dragged / mouse up
        if (next == null) return;
        const location = send(next, "locationInWindow", o.Point, .{});
        const point = send(button, "convertPoint:fromView:", o.Point, .{ location, @as(Id, null) });
        if (send(next, "type", usize, .{}) == 2) { // NSEventTypeLeftMouseUp
            if (contains(point, send(button, "visibleRect", o.Rect, .{}))) send(button, "performClick:", void, .{@as(Id, null)});
            return;
        }
        const original = send(event, "locationInWindow", o.Point, .{});
        if (std.math.hypot(location.x - original.x, location.y - original.y) < 5) continue;
        const cell = o.retain(send(button, "superview", Id, .{}));
        defer o.release(cell);
        send(cell, "mouseExited:", void, .{next}); // Restore the favicon for the drag image.
        const rep = send(cell, "bitmapImageRepForCachingDisplayInRect:", Id, .{n.bounds(cell)});
        send(cell, "cacheDisplayInRect:toBitmapImageRep:", void, .{ n.bounds(cell), rep });
        const image = send(send(o.cls("NSImage"), "alloc", Id, .{}), "initWithSize:", Id, .{n.bounds(cell).size});
        defer o.release(image);
        send(image, "addRepresentation:", void, .{rep});
        const payload = o.new("NSPasteboardItem");
        defer o.release(payload);
        _ = send(payload, "setString:forType:", bool, .{ send(button, "tabIdentifier", Id, .{}), o.string(tab_type) });
        const item = send(send(o.cls("NSDraggingItem"), "alloc", Id, .{}), "initWithPasteboardWriter:", Id, .{payload});
        defer o.release(item);
        send(item, "setDraggingFrame:contents:", void, .{ send(button, "convertRect:fromView:", o.Rect, .{ n.bounds(cell), cell }), image });
        const start = send(window, "convertRectToScreen:", o.Rect, .{send(cell, "convertRect:toView:", o.Rect, .{ n.bounds(cell), @as(Id, null) })});
        const cursor = send(window, "convertPointToScreen:", o.Point, .{location});
        send(button, "setDragFrame:", void, .{start});
        send(button, "setDragGrabOffset:", void, .{o.Point{ .x = cursor.x - start.origin.x, .y = cursor.y - start.origin.y }});
        broder_tab_drag_begin(send(button, "strip", Id, .{}), send(button, "tabIdentifier", Id, .{}));
        send(button, "setDraggedCell:", void, .{cell});
        send(button, "setDragImage:", void, .{image});
        send(button, "setDragTabImage:", void, .{image});
        send(button, "setDragShowingContents:", void, .{false});
        const contents = send(send(button, "previewContent", Id, .{}), "isKindOfClass:", bool, .{o.cls("WKWebView")});
        send(button, "setDragContentsAllowed:", void, .{contents});
        if (contents) send(button, "prepareContentsPreview", void, .{});
        const items = send(o.cls("NSArray"), "arrayWithObject:", Id, .{item});
        const session = send(button, "beginDraggingSessionWithItems:event:source:", Id, .{ items, next, button });
        // Zig's current layout supplies the return frame, rather than AppKit's cache.
        send(session, "setAnimatesToStartingPositionsOnCancelOrFail:", void, .{false});
        return;
    }
}

fn sourceMask(_: Id, _: o.Sel, _: Id, context: isize) callconv(.c) usize {
    return if (context == 1) move else 0; // NSDraggingContextWithinApplication
}
fn ignoreModifiers(_: Id, _: o.Sel, _: Id) callconv(.c) bool {
    return true;
}

fn setContents(button: Id, _: o.Sel, requested: bool) callconv(.c) void {
    const contents = requested and send(button, "dragContentsAllowed", bool, .{});
    if (send(button, "dragImage", Id, .{}) == null or send(button, "dragShowingContents", bool, .{}) == contents) return;
    if (contents and send(button, "contentsPreview", Id, .{}) == null) send(button, "prepareContentsPreview", void, .{});
    send(button, "setDragShowingContents:", void, .{contents});
    const image = if (contents) send(button, "contentsPreview", Id, .{}) else send(button, "dragTabImage", Id, .{});
    send(button, "setDragImage:", void, .{image});
    const size = send(image, "size", o.Size, .{});
    const grab = if (contents) o.Point{ .x = size.width / 2, .y = size.height - 15 } else send(button, "dragGrabOffset", o.Point, .{});
    const point = send(button, "dragPointer", o.Point, .{});
    const frame = o.rect(point.x - grab.x, point.y - grab.y, size.width, size.height);
    send(button, "setDragFrame:", void, .{frame});
    send(o.cls("CATransaction"), "begin", void, .{});
    defer send(o.cls("CATransaction"), "commit", void, .{});
    send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
    const overlay = send(button, "dragOverlay", Id, .{});
    send(overlay, "setFrame:display:", void, .{ frame, false });
    const ghost = send(send(send(overlay, "contentView", Id, .{}), "subviews", Id, .{}), "firstObject", Id, .{});
    n.frame(ghost, o.rect(0, 0, size.width, size.height));
    send(ghost, "setImage:", void, .{image});
}

fn moved(button: Id, selector: o.Sel, session: Id, supplied: o.Point) callconv(.c) void {
    if (send(button, "dragImage", Id, .{}) == null) return;
    const point = if (session != null) send(session, "draggingLocation", o.Point, .{}) else supplied;
    send(button, "setDragPointer:", void, .{point});
    setContents(button, selector, broder_tab_strip_at_point(point) == null);
    const size = send(send(button, "dragImage", Id, .{}), "size", o.Size, .{});
    const grab = if (send(button, "dragShowingContents", bool, .{})) o.Point{ .x = size.width / 2, .y = size.height - 15 } else send(button, "dragGrabOffset", o.Point, .{});
    const frame = o.rect(point.x - grab.x, point.y - grab.y, size.width, size.height);
    send(button, "setDragFrame:", void, .{frame});
    send(send(button, "dragOverlay", Id, .{}), "setFrameOrigin:", void, .{frame.origin});
    broder_tab_drag_source_moved(send(button, "strip", Id, .{}), send(button, "tabIdentifier", Id, .{}), point.x, point.y);
}

export fn broder_tab_drag_bind(button: Id, strip: Id, identifier: Id, content: Id, title: Id) void {
    send(button, "setStrip:", void, .{strip});
    send(button, "setTabIdentifier:", void, .{identifier});
    if (send(button, "previewContent", Id, .{}) != content or !send(send(button, "previewTitle", Id, .{}), "isEqualToString:", bool, .{title})) {
        send(button, "setPreviewGeneration:", void, .{send(button, "previewGeneration", usize, .{}) + 1});
        send(button, "setContentsPreview:", void, .{@as(Id, null)});
        send(button, "setPreviewReady:", void, .{false});
        send(button, "setPreviewContent:", void, .{content});
        send(button, "setPreviewTitle:", void, .{title});
    }
}

export fn broder_tab_drag_indicator(strip: Id, x: f64, visible: bool) void {
    send(o.cls("CATransaction"), "begin", void, .{});
    defer send(o.cls("CATransaction"), "commit", void, .{});
    send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
    const layer = send(strip, "insertion", Id, .{});
    send(layer, "setBackgroundColor:", void, .{send(n.color("controlAccentColor"), "CGColor", Id, .{})});
    send(layer, "setFrame:", void, .{o.rect(x - 1.5, 4, 3, 32)});
    send(layer, "setHidden:", void, .{!visible});
}

export fn broder_tab_drag_move(view: Id, x: f64, animate: bool) void {
    const layer = send(view, "layer", Id, .{});
    const key = o.string("broder.tab-reorder");
    // Retarget from the displayed position while model frames stay accurate.
    const presentation = if (send(layer, "animationForKey:", Id, .{key}) != null) send(layer, "presentationLayer", Id, .{}) else null;
    const start = send(presentation orelse layer, "position", o.Point, .{});
    send(o.cls("CATransaction"), "begin", void, .{});
    defer send(o.cls("CATransaction"), "commit", void, .{});
    send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
    send(view, "setFrameOrigin:", void, .{o.Point{ .x = x, .y = 5 }});
    send(layer, "removeAnimationForKey:", void, .{key});
    if (!animate or send(view, "isHidden", bool, .{}) or send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "accessibilityDisplayShouldReduceMotion", bool, .{})) return;
    const animation = send(o.cls("CABasicAnimation"), "animationWithKeyPath:", Id, .{o.string("position")});
    send(animation, "setFromValue:", void, .{send(o.cls("NSValue"), "valueWithPoint:", Id, .{start})});
    send(animation, "setToValue:", void, .{send(o.cls("NSValue"), "valueWithPoint:", Id, .{send(layer, "position", o.Point, .{})})});
    send(animation, "setDuration:", void, .{@as(f64, 0.20)});
    send(animation, "setTimingFunction:", void, .{send(o.cls("CAMediaTimingFunction"), "functionWithControlPoints::::", Id, .{ @as(f32, 0.2), @as(f32, 0.8), @as(f32, 0.2), @as(f32, 1.0) })});
    send(layer, "addAnimation:forKey:", void, .{ animation, key });
}
