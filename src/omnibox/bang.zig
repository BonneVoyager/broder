//! Service shortcuts are recognized only as the user types a token at either end of the query.
const std = @import("std");

const engines = @import("engine.zig");

pub const Service = enum {
    brave,
    kagi,
    ecosia,
    g,
    ai,
    w,
    yt,
    gh,
    r,
    a,
    so,

    pub fn target(self: Service) engines.Target {
        return switch (self) {
            .brave => engines.Engine.brave.target(),
            .kagi => engines.Engine.kagi.target(),
            .ecosia => engines.Engine.ecosia.target(),
            .g => engines.Engine.google.target(),
            .ai => engines.Engine.duckai.target(),
            .w => .{ .name = "Wikipedia", .endpoint = "https://en.wikipedia.org/w/index.php", .parameter = "search" },
            .yt => .{ .name = "YouTube", .endpoint = "https://www.youtube.com/results", .parameter = "search_query" },
            .gh => .{ .name = "GitHub", .endpoint = "https://github.com/search" },
            .r => .{ .name = "Reddit", .endpoint = "https://www.reddit.com/search/" },
            .a => .{ .name = "Amazon", .endpoint = "https://www.amazon.com/s", .parameter = "k" },
            .so => .{ .name = "Stack Overflow", .endpoint = "https://stackoverflow.com/search" },
        };
    }

    pub fn prompt(self: Service) []const u8 {
        inline for (comptime std.meta.tags(Service)) |service| {
            if (self == service) return comptime "Search " ++ service.target().name;
        }
        unreachable;
    }
};

const whitespace = " \t\r\n";

pub const Input = struct {
    // The token is borrowed from the static catalog only after manual keystrokes.
    token: []const u8 = "",
    start: usize = 0,
    selected: ?Service = null,

    pub const Match = struct { service: Service, query: []const u8 };

    pub fn match(self: Input, text: []const u8) ?Match {
        if (self.selected) |service| return .{ .service = service, .query = std.mem.trim(u8, text, whitespace) };
        if (self.token.len < 2 or self.start > text.len) return null;
        if (!std.mem.eql(u8, std.mem.trimEnd(u8, text[self.start..], whitespace), self.token)) return null;
        return .{
            .service = std.meta.stringToEnum(Service, self.token[1..]) orelse return null,
            .query = std.mem.trim(u8, text[0..self.start], whitespace),
        };
    }

    /// Only an opening shortcut consumes its following space. A trailing
    /// shortcut stays editable, so typing another word makes it literal.
    pub fn edit(self: *Input, text: []const u8, key: []const u8, units_after_caret: usize) bool {
        if (self.selected != null) return false;
        const previous = self.*;
        self.* = .{};
        if (units_after_caret != 0) {
            // Editing the query before its typed suffix leaves that suffix intact.
            // The token and trailing whitespace are ASCII (one UTF-16 unit per byte).
            const trimmed = std.mem.trimEnd(u8, text, whitespace);
            if (previous.token.len != 0 and std.mem.endsWith(u8, trimmed, previous.token)) {
                const start = trimmed.len - previous.token.len;
                if (units_after_caret >= text.len - start) {
                    self.* = .{ .token = previous.token, .start = start };
                }
            }
            return false;
        }
        if (key.len != 1) return false;
        if (key[0] == '!' and std.mem.endsWith(u8, text, "!")) {
            self.* = .{ .token = "!", .start = text.len - 1 };
            return false;
        }
        if (previous.token.len == 0 or previous.start >= text.len) return false;
        const tail = text[previous.start..];
        if (key[0] == ' ' and std.mem.endsWith(u8, tail, " ")) {
            if (previous.match(text)) |m| {
                if (previous.start == 0) {
                    self.selected = m.service;
                    return true;
                }
                self.* = previous;
            }
            return false;
        }
        if (key[0] == '\x7f') {
            const shortened = std.mem.trimEnd(u8, tail, whitespace);
            if (std.mem.startsWith(u8, previous.token, shortened)) {
                self.* = .{ .token = previous.token[0..shortened.len], .start = previous.start };
            }
            return false;
        }
        if (tail.len != previous.token.len + 1 or tail[tail.len - 1] != key[0] or !std.mem.startsWith(u8, tail, previous.token)) return false;
        inline for (comptime std.meta.tags(Service)) |service| {
            const token = comptime "!" ++ @tagName(service);
            if (std.mem.startsWith(u8, token, tail)) {
                self.* = .{ .token = token[0..tail.len], .start = previous.start };
                return false;
            }
        }
        return false;
    }
};
