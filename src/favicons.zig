//! Main-thread, session-only LRU cache. Coalesces loads; failed icons expire after 60s.
const std = @import("std");
const o = @import("objc.zig");
const a = @import("address.zig");
const allocator = std.heap.c_allocator;
extern "c" fn broder_icon_fetch(o.Id, ?*anyopaque, *const fn (?*anyopaque, o.Id) callconv(.c) void) o.Id;
pub const max_entries = 128; // 128 × 32 × 32 × 4 = 512 KiB of cached pixels.
pub const max_concurrent = 4;
pub const Result = union(enum) { pending, ready: o.Id };
const Entry = struct {
    owner: ?*Cache,
    request: o.Id = null,
    key: o.Id,
    image: o.Id = null,
    state: enum { queued, loading, ready } = .queued,
    touched: u64 = 0,
    expiry: f64 = std.math.inf(f64),
    fn destroy(self: *Entry) void {
        o.release(self.request);
        o.release(self.key);
        o.release(self.image);
        allocator.destroy(self);
    }
};
pub const Cache = struct {
    entries: std.ArrayList(*Entry) = .empty,
    active: usize = 0,
    clock: u64 = 0,
    changed: ?*const fn () void = null,
    fetch: *const fn (o.Id, ?*anyopaque, *const fn (?*anyopaque, o.Id) callconv(.c) void) callconv(.c) o.Id = broder_icon_fetch,
    pub fn deinit(self: *Cache) void {
        for (self.entries.items) |entry| {
            // In-flight callbacks own their entry until they return; never retain a Tab/Window.
            if (entry.state == .loading) {
                entry.owner = null;
                o.send(entry.request, "invalidateAndCancel", void, .{});
            } else entry.destroy();
        }
        self.entries.deinit(allocator);
        self.entries = .empty;
        self.active = 0;
    }
    pub fn get(self: *Cache, url: o.Id, now: f64) Result {
        const scheme = o.text(o.send(url, "scheme", o.Id, .{}));
        if (!std.mem.eql(u8, scheme, "http") and !std.mem.eql(u8, scheme, "https")) return .{ .ready = null };
        self.clock += 1;
        const key = a.absolute(url);
        for (self.entries.items, 0..) |entry, i| if (std.mem.eql(u8, o.text(entry.key), key)) {
            if (entry.expiry <= now) {
                self.remove(i);
                break;
            }
            entry.touched = self.clock;
            return if (entry.state == .ready) .{ .ready = entry.image } else .pending;
        };
        if (self.entries.items.len == max_entries) {
            var oldest: ?usize = null;
            for (self.entries.items, 0..) |entry, i| if (entry.state == .ready and (oldest == null or entry.touched < self.entries.items[oldest.?].touched)) {
                oldest = i;
            };
            if (oldest) |i| self.remove(i) else return .{ .ready = null };
        }
        const entry = allocator.create(Entry) catch return .{ .ready = null };
        entry.* = .{ .owner = self, .key = o.retain(o.string(key)), .touched = self.clock };
        self.entries.append(allocator, entry) catch {
            entry.destroy();
            return .{ .ready = null };
        };
        self.pump();
        return .pending;
    }
    fn remove(self: *Cache, i: usize) void {
        self.entries.orderedRemove(i).destroy();
    }
    fn pump(self: *Cache) void {
        for (self.entries.items) |entry| {
            if (self.active == max_concurrent) break;
            if (entry.state != .queued) continue;
            entry.state = .loading;
            self.active += 1;
            entry.request = self.fetch(a.url(o.text(entry.key)), entry, completed);
        }
    }
};
fn completed(context: ?*anyopaque, image: o.Id) callconv(.c) void {
    const entry: *Entry = @ptrCast(@alignCast(context.?));
    const self = entry.owner orelse {
        entry.destroy();
        return;
    };
    o.release(entry.request);
    entry.request = null;
    entry.image = o.retain(image);
    entry.state = .ready;
    entry.expiry = if (image == null) @import("store.zig").now() + 60 else std.math.inf(f64);
    self.active -= 1;
    self.pump();
    if (self.changed) |changed| changed();
}

const Fake = struct {
    var contexts: [512]?*anyopaque = undefined;
    var count: usize = 0;
    fn fetch(_: o.Id, context: ?*anyopaque, _: *const fn (?*anyopaque, o.Id) callconv(.c) void) callconv(.c) o.Id {
        contexts[count] = context;
        count += 1;
        return null;
    }
};
test "favicon cache coalesces in-flight requests bounds concurrency and memory and expires failures" {
    const pool = o.pool();
    defer o.release(pool);
    Fake.count = 0;
    var cache = Cache{ .fetch = Fake.fetch };
    defer cache.deinit();
    const image = o.send(o.cls("NSImage"), "imageWithSystemSymbolName:accessibilityDescription:", o.Id, .{ o.string("globe"), @as(o.Id, null) });
    const now = @import("store.zig").now();
    const url = a.url("https://icons.test/shared.png");
    try std.testing.expect(cache.get(url, now) == .pending);
    try std.testing.expect(cache.get(url, now) == .pending);
    try std.testing.expectEqual(@as(usize, 1), Fake.count);
    completed(Fake.contexts[0], image);
    try std.testing.expectEqual(image, cache.get(url, now).ready);
    for (0..6) |i| {
        var text: [128]u8 = undefined;
        _ = cache.get(a.url(try std.fmt.bufPrint(&text, "https://icons.test/{d}.png", .{i})), now);
    }
    try std.testing.expectEqual(@as(usize, 4), cache.active);
    try std.testing.expectEqual(@as(usize, 5), Fake.count);
    completed(Fake.contexts[1], null);
    try std.testing.expectEqual(@as(usize, 6), Fake.count);
    try std.testing.expectEqual(@as(usize, 4), cache.active);
    for (2..7) |i| completed(Fake.contexts[i], image);
    try std.testing.expectEqual(@as(usize, 0), cache.active);
    try std.testing.expect(cache.get(a.url("https://icons.test/0.png"), now).ready == null);
    const before = Fake.count;
    try std.testing.expect(cache.get(a.url("https://icons.test/0.png"), now + 61) == .pending);
    try std.testing.expectEqual(before + 1, Fake.count);
    completed(Fake.contexts[before], image);
    // Touch shared before filling the LRU, then prove cache remains strictly bounded.
    for (0..max_entries + 5) |i| {
        var text: [128]u8 = undefined;
        const key = a.url(try std.fmt.bufPrint(&text, "https://fill.test/{d}.png", .{i}));
        _ = cache.get(key, now);
        completed(Fake.contexts[Fake.count - 1], image);
        _ = cache.get(url, now);
    }
    try std.testing.expectEqual(@as(usize, max_entries), cache.entries.items.len);
    const requests = Fake.count;
    try std.testing.expectEqual(image, cache.get(url, now).ready);
    try std.testing.expectEqual(requests, Fake.count);
    _ = cache.get(a.url("file:///tmp/icon.png"), now);
    try std.testing.expectEqual(requests, Fake.count);
    _ = cache.get(a.url("https://pending.test/icon.png"), now);
    const pending = Fake.contexts[Fake.count - 1];
    cache.deinit();
    completed(pending, image); // Owner may disappear before networking returns.
}

extern "c" fn broder_icon_decode(o.Id) o.Id;
test "favicon decoding rejects invalid data and retains only a small raster" {
    const pool = o.pool();
    defer o.release(pool);
    const bytes = @embedFile("fixtures/favicon.png");
    const data = o.send(o.cls("NSData"), "dataWithBytes:length:", o.Id, .{ bytes.ptr, bytes.len });
    const image = broder_icon_decode(data);
    defer o.release(image);
    try std.testing.expect(image != null);
    const representations = o.send(image, "representations", o.Id, .{});
    const rep = o.send(representations, "objectAtIndex:", o.Id, .{@as(usize, 0)});
    try std.testing.expect(o.send(rep, "pixelsWide", isize, .{}) <= 32);
    try std.testing.expect(o.send(rep, "pixelsHigh", isize, .{}) <= 32);
    const invalid = o.send(o.string("not an image"), "dataUsingEncoding:", o.Id, .{@as(usize, 4)});
    try std.testing.expect(broder_icon_decode(invalid) == null);
}
