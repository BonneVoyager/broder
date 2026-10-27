//! One persistent cell per tab. Only changed properties reach AppKit.
const std = @import("std");
const ui = @import("ui.zig");
const o = @import("objc.zig");
const n = @import("ui_native.zig");
extern "c" fn broder_ui_hover_swap(o.Id, o.Id, o.Id) void;
const motion = @import("tab_animation.zig");
const strip = @import("tab_strip.zig");
extern "c" fn CGPathCreateWithEllipseInRect(o.Rect, ?*const anyopaque) o.Id;
extern "c" fn CGPathRelease(o.Id) void;
extern "c" fn CGPathRetain(o.Id) o.Id;
extern "c" fn getenv([*:0]const u8) ?[*:0]const u8;

pub const SelectionStyle = enum { soft, classic, contrast, filled, underline, outline };

fn configuredStyle() SelectionStyle {
    const value = getenv("BRODER_TAB_STYLE") orelse return .classic;
    return std.meta.stringToEnum(SelectionStyle, std.mem.span(value)) orelse .classic;
}

fn gray(white: f64) o.Id {
    return o.send(o.cls("NSColor"), "colorWithCalibratedWhite:alpha:", o.Id, .{ white, @as(f64, 1) });
}

fn softSurface(root: ui.View) o.Id {
    const appearance = o.send(ui.native.id(root), "effectiveAppearance", o.Id, .{});
    const names = [_]o.Id{ o.string("NSAppearanceNameDarkAqua"), o.string("NSAppearanceNameAqua") };
    const matches = o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &names, @as(usize, names.len) });
    const dark = std.mem.eql(u8, o.text(o.send(appearance, "bestMatchFromAppearancesWithNames:", o.Id, .{matches})), "NSAppearanceNameDarkAqua");
    // A small chrome tint softens the neutral gray.
    return o.send(gray(if (dark) 0.76 else 0.88), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, 0.06), n.color("windowBackgroundColor") });
}

fn blue() o.Id {
    return o.send(o.cls("NSColor"), "colorWithCalibratedRed:green:blue:alpha:", o.Id, .{ @as(f64, 0.12), @as(f64, 0.40), @as(f64, 0.86), @as(f64, 1) });
}

fn accent() o.Id {
    return n.color("systemBlueColor");
}
pub const inset = strip.inset;
pub const glyph_size: f64 = 24;
pub const icon_size: f64 = 16;
pub const loading_icon_size: f64 = 12;
pub const spinner_diameter: f64 = 18;
pub const spinner_stroke: f64 = 1.5;
pub const spinner_gap: f64 = 1;
pub const loading_scale = loading_icon_size / icon_size;
// Express the spinner's inner clearance in the unscaled 16-point image space.
pub const loading_clip_diameter = (spinner_diameter - spinner_stroke - spinner_gap * 2) / loading_scale;
pub const opening_width: f64 = 40;
const leading: f64 = 8;
const title_x: f64 = 36;

fn iconClipPath(loading: bool) o.Id {
    const diameter = if (loading) loading_clip_diameter else glyph_size;
    const inset_ = (icon_size - diameter) / 2;
    return CGPathCreateWithEllipseInRect(o.rect(inset_, inset_, diameter, diameter), null);
}

pub fn selectedBackground(root: ui.View, style: ?SelectionStyle) o.Id {
    const selection = style orelse configuredStyle();
    return switch (selection) {
        .soft => softSurface(root),
        .classic, .underline, .outline => n.alpha(o.send(n.color("windowBackgroundColor"), "blendedColorWithFraction:ofColor:", o.Id, .{ @as(f64, if (selection == .classic) 0.20 else 0.18), n.color("labelColor") }), 1),
        .contrast => gray(0.96),
        .filled => blue(),
    };
}

pub fn inactiveBackdrop(parent: ui.View) o.Id {
    const glass = n.glassBackdrop(ui.native.id(parent), n.bounds(ui.native.id(parent)), 15);
    o.send(glass, "setAlphaValue:", void, .{@as(f64, 0.25)});
    return glass;
}

pub const Cell = struct {
    root: ui.View,
    glass: o.Id,
    button: ui.Button,
    close: ui.Button,
    icon: o.Id, // Owned by glyph's layer, with a fixed center and anchor.
    picture: o.Id,
    icon_clip: o.Id,
    glyph: ui.View,
    audio: ui.View,
    audio_icon: ui.Image,
    playing_audio: bool = false,
    loading_ring: o.Id,
    title_mask: o.Id,
    loading: bool = false,
    laid_out: bool = false,
    opening: bool = false,
    title: ui.Label,
    indicator: o.Id, // Borrowed from the root's layer; never participates in hit testing.
    style: SelectionStyle,
    selected: ?bool = null,
    image: o.Id = null, // Borrowed from picture.contents, which owns the NSImage.
    index: ?usize = null,
    drag_index: ?usize = null,
    pub fn init(scope: *ui.Scope, parent: ui.View, context: anytype, comptime select: anytype, comptime close: anytype, symbol: []const u8) Cell {
        const style = configuredStyle();
        const root = ui.native.view(n.view("BroderUIHoverHost", o.rect(0, 5, 234, 30)));
        n.add(ui.native.id(parent), ui.native.id(root));
        o.release(ui.native.id(root));
        const glass = if (style == .classic) inactiveBackdrop(root) else null;
        const button = ui.native.button(scope, root, "BroderTabButton", .{ .frame = o.rect(0, 0, 234, 30), .on_click = ui.onClick(context, select), .alignment = .left });
        const audio = ui.native.view(n.view("BroderDecoration", o.rect(210, 7, 16, 16)));
        n.add(ui.native.id(button), ui.native.id(audio));
        o.release(ui.native.id(audio));
        const audio_icon = ui.image(audio, .{ .symbol = "speaker.wave.2.fill", .point_size = 13, .frame = o.rect(0, 0, 16, 16) });
        audio.setHidden(true);
        const glyph = ui.native.view(n.view("BroderDecoration", o.rect(leading, 3, glyph_size, glyph_size)));
        n.add(ui.native.id(button), ui.native.id(glyph));
        o.release(ui.native.id(glyph));
        o.send(ui.native.id(glyph), "setWantsLayer:", void, .{true});
        const icon = o.new("CALayer");
        o.send(icon, "setBounds:", void, .{o.rect(0, 0, icon_size, icon_size)});
        o.send(icon, "setAnchorPoint:", void, .{o.Point{ .x = 0.5, .y = 0.5 }});
        o.send(icon, "setPosition:", void, .{o.Point{ .x = glyph_size / 2, .y = glyph_size / 2 }});
        o.send(o.send(ui.native.id(glyph), "layer", o.Id, .{}), "addSublayer:", void, .{icon});
        o.release(icon);
        const picture = o.new("CALayer");
        o.send(picture, "setFrame:", void, .{o.rect(0, 0, icon_size, icon_size)});
        o.send(picture, "setContentsGravity:", void, .{o.string("resizeAspect")});
        o.send(icon, "addSublayer:", void, .{picture});
        o.release(picture);
        const icon_clip = o.new("CAShapeLayer");
        o.send(icon_clip, "setFrame:", void, .{o.rect(0, 0, icon_size, icon_size)});
        const full_icon = iconClipPath(false);
        defer CGPathRelease(full_icon);
        o.send(icon_clip, "setPath:", void, .{full_icon});
        o.send(icon_clip, "setFillColor:", void, .{o.send(n.color("blackColor"), "CGColor", o.Id, .{})});
        o.send(icon, "setMask:", void, .{icon_clip});
        o.release(icon_clip);
        const ring = o.new("CAShapeLayer");
        const spinner_box = spinner_diameter + 2;
        const spinner_inset = (glyph_size - spinner_box) / 2;
        o.send(ring, "setFrame:", void, .{o.rect(spinner_inset, spinner_inset, spinner_box, spinner_box)});
        const path = CGPathCreateWithEllipseInRect(o.rect(1, 1, spinner_diameter, spinner_diameter), null);
        defer CGPathRelease(path);
        o.send(ring, "setPath:", void, .{path});
        o.send(ring, "setFillColor:", void, .{@as(o.Id, null)});
        o.send(ring, "setLineWidth:", void, .{spinner_stroke});
        o.send(ring, "setLineCap:", void, .{o.string("round")});
        o.send(ring, "setStrokeEnd:", void, .{@as(f64, 0.72)});
        o.send(ring, "setOpacity:", void, .{@as(f32, 0)});
        o.send(o.send(ui.native.id(glyph), "layer", o.Id, .{}), "addSublayer:", void, .{ring});
        o.release(ring);
        const close_button = scope.button(root, .{ .frame = o.rect(10, 0, 20, 30), .on_click = ui.onClick(context, close), .accessibility_label = "Close Tab" });
        _ = ui.image(close_button.view(), .{ .symbol = "xmark", .point_size = 11, .frame = o.rect(3, 7, 14, 16) });
        const title = ui.label(button.view(), .{ .frame = o.rect(title_x, 6, 188, 18), .font_size = 13 });
        o.send(ui.native.id(title), "setWantsLayer:", void, .{true});
        const title_mask = o.new("CAGradientLayer");
        o.send(title_mask, "setAnchorPoint:", void, .{o.Point{}});
        o.send(title_mask, "setStartPoint:", void, .{o.Point{ .x = 0, .y = 0.5 }});
        o.send(title_mask, "setEndPoint:", void, .{o.Point{ .x = 1, .y = 0.5 }});
        const solid = o.send(n.color("blackColor"), "CGColor", o.Id, .{});
        const clear = o.send(n.color("clearColor"), "CGColor", o.Id, .{});
        const colors = [_]o.Id{ solid, solid, clear };
        const stops = [_]o.Id{ motion.number(0), motion.number(0.85), motion.number(1) };
        o.send(title_mask, "setColors:", void, .{o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &colors, @as(usize, colors.len) })});
        o.send(title_mask, "setLocations:", void, .{o.send(o.cls("NSArray"), "arrayWithObjects:count:", o.Id, .{ &stops, @as(usize, stops.len) })});
        // Retain via the label's layer, with the feather beyond the final text.
        o.send(o.send(ui.native.id(title), "layer", o.Id, .{}), "setMask:", void, .{title_mask});
        o.release(title_mask);
        o.send(ui.native.id(root), "setWantsLayer:", void, .{true});
        o.send(o.send(ui.native.id(root), "layer", o.Id, .{}), "setMasksToBounds:", void, .{true});
        const indicator = o.new("CALayer");
        o.send(indicator, "setFrame:", void, .{o.rect(8, 27, 218, 3)});
        o.send(indicator, "setCornerRadius:", void, .{@as(f64, 1.5)});
        o.send(indicator, "setHidden:", void, .{true});
        o.send(o.send(ui.native.id(root), "layer", o.Id, .{}), "addSublayer:", void, .{indicator});
        o.release(indicator);
        broder_ui_hover_swap(ui.native.id(root), ui.native.id(glyph), ui.native.id(close_button));
        var cell = Cell{ .root = root, .glass = glass, .button = button, .close = close_button, .icon = icon, .picture = picture, .icon_clip = icon_clip, .glyph = glyph, .audio = audio, .audio_icon = audio_icon, .loading_ring = ring, .title_mask = title_mask, .title = title, .indicator = indicator, .style = style };
        cell.setPicture(null, symbol);
        return cell;
    }
    fn setPicture(self: *Cell, image: o.Id, symbol: []const u8) void {
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        o.send(self.picture, "setContents:", void, .{image});
        o.send(self.picture, "setBackgroundColor:", void, .{@as(o.Id, null)});
        if (image != null) {
            o.send(self.picture, "setMask:", void, .{@as(o.Id, null)});
        } else {
            const template = o.send(o.cls("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", o.Id, .{ o.string(symbol), @as(o.Id, null) });
            const mask = o.new("CALayer");
            o.send(mask, "setFrame:", void, .{o.rect(0, 0, icon_size, icon_size)});
            o.send(mask, "setContentsGravity:", void, .{o.string("resizeAspect")});
            o.send(mask, "setContentsScale:", void, .{o.send(self.picture, "contentsScale", f64, .{})});
            o.send(mask, "setContents:", void, .{template});
            o.send(self.picture, "setMask:", void, .{mask});
            o.release(mask);
            o.send(self.picture, "setBackgroundColor:", void, .{o.send(n.color("labelColor"), "CGColor", o.Id, .{})});
        }
        self.image = image;
    }

    pub fn setStyle(self: *Cell, style: SelectionStyle) void {
        if (style != .classic) {
            n.remove(self.glass);
            self.glass = null;
        } else if (self.glass == null) {
            self.glass = n.glassBackdrop(ui.native.id(self.root), n.bounds(ui.native.id(self.root)), 15);
            if (self.glass != null) o.send(ui.native.id(self.root), "addSubview:positioned:relativeTo:", void, .{ self.glass, @as(isize, -1), ui.native.id(self.button) });
        }
        self.style = style;
        if (self.selected) |selected| self.applySelection(selected);
    }

    fn applySelection(self: *Cell, selected: bool) void {
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        const glass = self.glass != null and self.style == .classic;
        o.send(self.glass, "setAlphaValue:", void, .{@as(f64, if (selected) 1 else 0.25)});
        const background = if (selected and !glass) selectedBackground(self.root, self.style) else n.color("clearColor");
        n.background(ui.native.id(self.root), background, if (self.style == .classic) 15 else if (self.style == .soft) 9 else 6);
        n.border(ui.native.id(self.root), if (selected and !glass) 0.14 else 0);
        const layer = o.send(ui.native.id(self.root), "layer", o.Id, .{});
        if (!selected) o.send(layer, "setBorderWidth:", void, .{@as(f64, 0)});
        if (selected and self.style == .soft) {
            o.send(layer, "setBorderColor:", void, .{o.send(n.alpha(n.color("whiteColor"), 0.55), "CGColor", o.Id, .{})});
        }
        if (selected and self.style == .outline) {
            o.send(layer, "setBorderColor:", void, .{o.send(accent(), "CGColor", o.Id, .{})});
            o.send(layer, "setBorderWidth:", void, .{@as(f64, 2)});
        }
        o.send(self.loading_ring, "setStrokeColor:", void, .{o.send(accent(), "CGColor", o.Id, .{})});
        o.send(self.indicator, "setBackgroundColor:", void, .{o.send(accent(), "CGColor", o.Id, .{})});
        o.send(self.indicator, "setHidden:", void, .{!(selected and self.style == .underline)});
        const foreground = if (self.style == .classic) n.color("labelColor") else if (!selected) n.color("secondaryLabelColor") else switch (self.style) {
            .soft => gray(0.12),
            .contrast => n.color("blackColor"),
            .filled => n.color("whiteColor"),
            else => n.color("labelColor"),
        };
        o.send(ui.native.id(self.title), "setTextColor:", void, .{foreground});
        o.send(ui.native.id(self.audio_icon), "setContentTintColor:", void, .{foreground});
        if (self.image == null) o.send(self.picture, "setBackgroundColor:", void, .{o.send(foreground, "CGColor", o.Id, .{})});
        // The hover close glyph follows the selected foreground too.
        const close_icon = o.send(o.send(ui.native.id(self.close), "subviews", o.Id, .{}), "firstObject", o.Id, .{});
        o.send(close_icon, "setContentTintColor:", void, .{foreground});
        o.send(ui.native.id(self.title), "setFont:", void, .{o.send(o.cls("NSFont"), "systemFontOfSize:weight:", o.Id, .{ @as(f64, 13), @as(f64, if (selected and self.style != .classic and self.style != .soft) 0.23 else 0) })});
    }
    pub fn remove(self: *Cell) void {
        self.root.remove();
    }
    pub fn layout(self: *Cell, geometry: strip.Layout, animate: bool) void {
        const position = geometry.x(self.drag_index orelse self.index orelse return);
        const target = o.rect(if (geometry.vertical) strip.inset else position, if (geometry.vertical) position else 5, geometry.width, 30);
        const fresh = !self.laid_out;
        self.laid_out = true;
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        const backing_scale = @max(1, o.send(o.send(ui.native.id(self.glyph), "window", o.Id, .{}), "backingScaleFactor", f64, .{}));
        o.send(self.picture, "setContentsScale:", void, .{backing_scale});
        o.send(self.icon_clip, "setContentsScale:", void, .{backing_scale});
        o.send(self.loading_ring, "setContentsScale:", void, .{backing_scale});
        const template = o.send(self.picture, "mask", o.Id, .{});
        if (template != null) o.send(template, "setContentsScale:", void, .{backing_scale});
        self.button.view().setFrame(o.rect(0, 0, geometry.width, 30));
        self.layoutContents(geometry.width);
        o.send(self.indicator, "setFrame:", void, .{o.rect(8, 27, @max(0, geometry.width - 16), 3)});
        const mask_frame = o.rect(0, 0, self.title.view().frame().size.width + 40, 18);
        if (fresh and self.opening and motion.enabled()) {
            self.root.setFrame(o.rect(target.origin.x, target.origin.y, @min(opening_width, geometry.width), 30));
            motion.scalar(o.send(ui.native.id(self.glyph), "layer", o.Id, .{}), "opacity", "broder.tab-appear", 0, 1, 0.12, 0);
            motion.scalar(self.title_mask, "bounds.size.width", "broder.tab-title-reveal", 0, mask_frame.size.width, 0.30, 0.12);
            motion.scalar(o.send(ui.native.id(self.title), "layer", o.Id, .{}), "opacity", "broder.tab-title-fade", 0, 1, 0.20, 0.12);
        }
        if (fresh or !std.meta.eql(self.root.frame(), target)) motion.frame(ui.native.id(self.root), target, animate or (fresh and self.opening));
        self.opening = false;
    }

    fn layoutContents(self: *Cell, width: f64) void {
        const compact = width < 56;
        const paired = compact and self.playing_audio;
        const slot = @min(glyph_size, @max(0, if (paired) (width - 6) / 2 else width - 4));
        const glyph_x = if (paired) @min(2, width / 4) else if (compact) (width - slot) / 2 else leading;
        self.glyph.setFrame(o.rect(glyph_x, (30 - slot) / 2, slot, slot));
        o.send(ui.native.id(self.glyph), "setBounds:", void, .{o.rect(0, 0, glyph_size, glyph_size)});
        const close_width = if (paired) @min(20, slot) else @min(20, width * 0.6);
        self.close.view().setFrame(o.rect(@max(0, glyph_x + (slot - close_width) / 2), 0, close_width, 30));
        const audio_size = @min(16, @max(0, if (compact) (width - 6) / 2 else 16));
        self.audio.setFrame(o.rect(@max(0, width - (if (compact) @min(2, width / 4) else @as(f64, 8)) - audio_size), (30 - audio_size) / 2, audio_size, audio_size));
        self.audio_icon.view().setFrame(o.rect(0, 0, audio_size, audio_size));
        self.audio.setHidden(!self.playing_audio);
        self.title.view().setFrame(o.rect(title_x, 6, @max(0, width - title_x - (if (self.playing_audio) @as(f64, 32) else 10)), 18));
        self.title.view().setHidden(compact);
        o.send(self.title_mask, "setFrame:", void, .{o.rect(0, 0, self.title.view().frame().size.width + 40, 18)});
    }

    fn updateAccessibilityValue(self: *Cell) void {
        const value = if (self.loading and self.playing_audio) "Loading, Playing audio" else if (self.loading) "Loading" else if (self.playing_audio) "Playing audio" else "";
        o.send(ui.native.id(self.button), "setAccessibilityValue:", void, .{o.string(value)});
    }

    pub fn setPlayingAudio(self: *Cell, playing: bool) void {
        if (self.playing_audio == playing) return;
        self.playing_audio = playing;
        self.updateAccessibilityValue();
        self.layoutContents(self.button.view().frame().size.width);
    }

    pub fn setLoading(self: *Cell, loading: bool) void {
        if (self.loading == loading) return;
        self.loading = loading;
        o.send(o.cls("CATransaction"), "begin", void, .{});
        defer o.send(o.cls("CATransaction"), "commit", void, .{});
        o.send(o.cls("CATransaction"), "setDisableActions:", void, .{true});
        self.updateAccessibilityValue();
        const previous_clip = CGPathRetain(o.send(self.icon_clip, "path", o.Id, .{}));
        defer CGPathRelease(previous_clip);
        const path = iconClipPath(loading);
        defer CGPathRelease(path);
        o.send(self.icon_clip, "removeAllAnimations", void, .{});
        o.send(self.icon_clip, "setPath:", void, .{path});
        o.send(self.icon, "setValue:forKeyPath:", void, .{ motion.number(if (loading) loading_scale else 1), o.string("transform.scale") });
        o.send(self.icon, "removeAnimationForKey:", void, .{o.string("broder.favicon-pop")});
        o.send(self.loading_ring, "setOpacity:", void, .{@as(f32, if (loading) 1 else 0)});
        o.send(self.loading_ring, "removeAllAnimations", void, .{});
        if (!motion.enabled()) return;
        if (loading) {
            const spin = o.send(o.cls("CABasicAnimation"), "animationWithKeyPath:", o.Id, .{o.string("transform.rotation.z")});
            o.send(spin, "setFromValue:", void, .{motion.number(0)});
            o.send(spin, "setToValue:", void, .{motion.number(std.math.pi * 2)});
            o.send(spin, "setDuration:", void, .{@as(f64, 0.9)});
            o.send(spin, "setRepeatCount:", void, .{std.math.inf(f32)});
            o.send(self.loading_ring, "addAnimation:forKey:", void, .{ spin, o.string("broder.loading-spin") });
        } else {
            // Keep the clearance mask and loading size until the stroke is gone.
            const fade = 0.06;
            motion.scalar(self.loading_ring, "opacity", "broder.loading-fade", 1, 0, fade, 0);
            _ = motion.basic(self.icon_clip, "path", "broder.favicon-unclip", previous_clip, path, 0.14, fade);
            motion.pop(self.icon, loading_scale, fade);
        }
    }
    pub fn update(self: *Cell, index: usize, title: []const u8, selected: bool, image: o.Id, symbol: []const u8) void {
        if (self.index != index) {
            self.index = index;
            o.send(ui.native.id(self.button), "setTag:", void, .{@as(isize, @intCast(index))});
            o.send(ui.native.id(self.close), "setTag:", void, .{@as(isize, @intCast(index))});
            const menu = o.send(ui.native.id(self.button), "menu", o.Id, .{});
            const items = o.send(menu, "itemArray", o.Id, .{});
            for (0..o.send(items, "count", usize, .{})) |i| o.send(o.send(items, "objectAtIndex:", o.Id, .{i}), "setTag:", void, .{@as(isize, @intCast(index))});
        }
        if (!std.mem.eql(u8, self.title.text(), title)) {
            self.title.setText(title);
            self.button.setAccessibilityLabel(title);
            o.send(ui.native.id(self.button), "setToolTip:", void, .{o.string(title)});
            const label = o.send(o.string("Close "), "stringByAppendingString:", o.Id, .{o.string(title)});
            o.send(ui.native.id(self.close), "setAccessibilityLabel:", void, .{label});
        }
        if (self.selected != selected) {
            self.selected = selected;
            self.applySelection(selected);
        }
        if (self.image != image) {
            self.setPicture(image, symbol);
            if (self.selected) |is_selected| self.applySelection(is_selected);
            if (image != null and !self.loading and self.laid_out and motion.enabled() and o.send(self.icon, "animationForKey:", o.Id, .{o.string("broder.favicon-pop")}) == null) {
                motion.pop(self.icon, loading_scale, 0);
            }
        }
    }
};
