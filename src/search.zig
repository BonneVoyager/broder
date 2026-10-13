//! Pure Zig matching. No Foundation, FTS index, or persisted normalized corpus.
const std = @import("std");
const index = @embedFile("unicode/fold_index.bin");
const text = @embedFile("unicode/fold_text.bin");
const record_size = 10;

pub const Matcher = struct {
    allocator: std.mem.Allocator,
    query: []u8,
    terms: std.ArrayList([]const u8) = .empty,
    title_buffer: std.ArrayList(u8) = .empty,
    url_buffer: std.ArrayList(u8) = .empty,

    pub fn init(allocator: std.mem.Allocator, input: []const u8) !Matcher {
        var buffer: std.ArrayList(u8) = .empty;
        defer buffer.deinit(allocator);
        try fold(allocator, &buffer, input);
        var self = Matcher{ .allocator = allocator, .query = try buffer.toOwnedSlice(allocator) };
        errdefer self.deinit();
        var tokens = std.mem.tokenizeScalar(u8, self.query, ' ');
        while (tokens.next()) |token| {
            var duplicate = false;
            for (self.terms.items) |existing| if (std.mem.eql(u8, existing, token)) {
                duplicate = true;
                break;
            };
            if (!duplicate) try self.terms.append(allocator, token);
        }
        // Reject on the most selective (longest) term first.
        std.mem.sort([]const u8, self.terms.items, {}, struct {
            fn less(_: void, a: []const u8, b: []const u8) bool {
                return a.len > b.len;
            }
        }.less);
        return self;
    }
    pub fn deinit(self: *Matcher) void {
        self.allocator.free(self.query);
        self.terms.deinit(self.allocator);
        self.title_buffer.deinit(self.allocator);
        self.url_buffer.deinit(self.allocator);
    }
    pub fn matches(self: *Matcher, title: []const u8, url: []const u8) !bool {
        if (self.terms.items.len == 0) return true;
        const t = try self.candidate(&self.title_buffer, title);
        const u = try self.candidate(&self.url_buffer, url);
        for (self.terms.items) |term| {
            if (!containsIgnoreCase(t, term) and !containsIgnoreCase(u, term)) return false;
        }
        return true;
    }
    fn candidate(self: *Matcher, buffer: *std.ArrayList(u8), input: []const u8) ![]const u8 {
        // Most URL/title bytes are ASCII: no copying, heap allocation or Unicode lookup.
        if (!isAscii(input)) {
            buffer.clearRetainingCapacity();
            try fold(self.allocator, buffer, input);
            return buffer.items;
        }
        return input;
    }
};

// Sixteen bytes fit one ARM64 NEON register. Slice bounds are checked before
// every vector load; neither SQLite's padding nor input alignment is assumed.
const lanes = 16;
const Bytes = @Vector(lanes, u8);
fn isAscii(input: []const u8) bool {
    var offset: usize = 0;
    while (input.len - offset >= lanes) : (offset += lanes) {
        const bytes: Bytes = input[offset..][0..lanes].*;
        if (@reduce(.Or, bytes >= @as(Bytes, @splat(128)))) return false;
    }
    for (input[offset..]) |byte| if (byte >= 128) return false;
    return true;
}

fn equalByte(bytes: Bytes, lower: u8, upper: u8) @Vector(lanes, bool) {
    return (bytes == @as(Bytes, @splat(lower))) | (bytes == @as(Bytes, @splat(upper)));
}

fn containsIgnoreCase(input: []const u8, needle: []const u8) bool {
    if (needle.len == 0) return true;
    if (needle.len > input.len) return false;
    const first = std.ascii.toLower(needle[0]);
    const last = std.ascii.toLower(needle[needle.len - 1]);
    const upper_first = std.ascii.toUpper(first);
    const upper_last = std.ascii.toUpper(last);
    const count = input.len - needle.len + 1;
    var offset: usize = 0;
    while (count - offset >= lanes) : (offset += lanes) {
        const starts: Bytes = input[offset..][0..lanes].*;
        const ends: Bytes = input[offset + needle.len - 1 ..][0..lanes].*;
        // Reject sixteen possible starting positions at once. Only the lanes
        // with matching endpoints need a full substring comparison.
        var candidates: u16 = @bitCast(equalByte(starts, first, upper_first) & equalByte(ends, last, upper_last));
        while (candidates != 0) : (candidates &= candidates - 1) {
            const start = offset + @ctz(candidates);
            if (needle.len <= 2 or std.ascii.eqlIgnoreCase(input[start..][0..needle.len], needle)) return true;
        }
    }
    while (offset < count) : (offset += 1) {
        if (std.ascii.toLower(input[offset]) == first and std.ascii.toLower(input[offset + needle.len - 1]) == last and
            (needle.len <= 2 or std.ascii.eqlIgnoreCase(input[offset..][0..needle.len], needle))) return true;
    }
    return false;
}
fn separator(c: u21) bool {
    return switch (c) {
        9...13, 32, 0x85, 0xa0, 0x1680, 0x2000...0x200a, 0x2028, 0x2029, 0x202f, 0x205f, 0x3000, '-', '_', 0x2010...0x2014 => true,
        else => false,
    };
}
fn mapping(cp: u21) ?[]const u8 {
    var low: usize = 0;
    var high: usize = index.len / record_size;
    while (low < high) {
        const mid = low + (high - low) / 2;
        const row = index[mid * record_size ..][0..record_size];
        const key = std.mem.readInt(u32, row[0..4], .little);
        if (key < cp) low = mid + 1 else if (key > cp) high = mid else {
            const start = std.mem.readInt(u32, row[4..8], .little);
            const length = std.mem.readInt(u16, row[8..10], .little);
            return text[start..][0..length];
        }
    }
    return null;
}
fn fold(allocator: std.mem.Allocator, output: *std.ArrayList(u8), input: []const u8) !void {
    try output.ensureUnusedCapacity(allocator, input.len);
    var iterator = (try std.unicode.Utf8View.init(input)).iterator();
    while (iterator.nextCodepointSlice()) |bytes| {
        const cp = std.unicode.utf8Decode(bytes) catch unreachable;
        if (separator(cp)) try output.append(allocator, ' ') else if (cp < 128) {
            try output.append(allocator, std.ascii.toLower(@intCast(cp)));
        } else if (mapping(cp)) |mapped| {
            // Width folding can produce ASCII separators.
            for (mapped) |c| try output.append(allocator, if (c == '-' or c == '_') ' ' else c);
        } else try output.appendSlice(allocator, bytes);
    }
}

test "Zig matcher folds case accents width and separators with literal AND substrings" {
    const Case = struct { query: []const u8, title: []const u8, url: []const u8 = "", expected: bool = true };
    for ([_]Case{
        .{ .query = "SAFE cafe typ", .title = "Café: Type—safe HTML" },
        .{ .query = "ＴＹＰＥ safe", .title = "Type—safe" },
        .{ .query = "cafe", .title = "Cafe\u{301}" },
        .{ .query = "café", .title = "CAFE" },
        .{ .query = "é", .title = "Café" },
        .{ .query = "strasse", .title = "Straße" },
        .{ .query = "σ", .title = "Σς" },
        .{ .query = "カタカナ", .title = "ｶﾀｶﾅ" },
        .{ .query = "日本", .title = "日本語" },
        .{ .query = "%", .title = "100%" },
        .{ .query = "Swift's", .title = "Swift's browser" },
        .{ .query = "foo bar", .title = "foo", .url = "https://bar.test" },
        .{ .query = "foo foo", .title = "foo" },
        .{ .query = " \u{2003}—_", .title = "anything" },
        .{ .query = "' OR 1=1 --", .title = "100% Swift's browser", .expected = false },
        .{ .query = "100%", .title = "1000", .expected = false },
        .{ .query = "foobar", .title = "foo", .url = "bar", .expected = false },
        .{ .query = "nope", .title = "日本語", .expected = false },
        .{ .query = "a\x00b", .title = "a\x00b" },
    }) |case| {
        var matcher = try Matcher.init(std.testing.allocator, case.query);
        defer matcher.deinit();
        try std.testing.expectEqual(case.expected, try matcher.matches(case.title, case.url));
    }
}
test "Unicode scratch is reused and malformed UTF-8 is rejected" {
    var matcher = try Matcher.init(std.testing.allocator, "cafe");
    defer matcher.deinit();
    try std.testing.expect(try matcher.matches("Café", ""));
    const pointer = matcher.title_buffer.items.ptr;
    for (0..100) |_| try std.testing.expect(try matcher.matches("Café", ""));
    try std.testing.expect(pointer == matcher.title_buffer.items.ptr);
    try std.testing.expectError(error.InvalidUtf8, matcher.matches("\xff", ""));
}

test "SIMD ASCII detection handles all bytes at unaligned vector boundaries" {
    var storage: [128]u8 = undefined;
    for (0..lanes) |offset| {
        for ([_]usize{ 0, 1, 2, 15, 16, 17, 31, 32, 33, 63, 64, 65 }) |length| {
            const input = storage[offset..][0..length];
            @memset(input, 'A');
            try std.testing.expect(isAscii(input));
            for (input, 0..) |*byte, position| {
                for (0..256) |value| {
                    byte.* = @intCast(value);
                    try std.testing.expectEqual(value < 128, isAscii(input));
                }
                input[position] = 'A';
            }
        }
    }
}

test "SIMD substring matches scalar results across boundaries and arbitrary bytes" {
    var storage: [416]u8 = undefined;
    var needle_storage: [80]u8 = undefined;
    // Deterministic differential coverage: arbitrary bytes include punctuation,
    // NUL and UTF-8 continuation bytes that must never be folded with OR 0x20.
    var state: u64 = 0x58f4a86d21;
    for (0..8000) |iteration| {
        for (&storage) |*byte| {
            state = state *% 6364136223846793005 +% 1;
            byte.* = @truncate(state >> 32);
        }
        for (&needle_storage) |*byte| {
            state = state *% 6364136223846793005 +% 1;
            byte.* = @truncate(state >> 32);
        }
        const input = storage[iteration % lanes ..][0 .. iteration % 385];
        const needle = needle_storage[0 .. (iteration / 3) % needle_storage.len];
        if (iteration % 2 == 0 and needle.len <= input.len) {
            // Include matches at the last legal offset and across vector edges.
            const start = if (iteration % 4 == 0) input.len - needle.len else iteration % (input.len - needle.len + 1);
            @memcpy(input[start..][0..needle.len], needle);
            for (input[start..][0..needle.len]) |*byte| byte.* = std.ascii.toUpper(byte.*);
        }
        try std.testing.expectEqual(std.ascii.findIgnoreCase(input, needle) != null, containsIgnoreCase(input, needle));
    }
    // Repeated endpoints force full comparisons instead of only the prefilter.
    for ([_][]const u8{ "a", "AA", "abA", "a?a", "[", "{", "@", "`", "\xc0", "\xe0" }) |needle| {
        for (0..80) |length| {
            const input = storage[1..][0..length];
            @memset(input, 'a');
            try std.testing.expectEqual(std.ascii.findIgnoreCase(input, needle) != null, containsIgnoreCase(input, needle));
        }
    }
}
