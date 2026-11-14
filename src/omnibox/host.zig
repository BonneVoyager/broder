//! Decides whether a bare, schemeless host typed into the omnibox names a site.
//!
//! Mirrors the tail of Chromium's AutocompleteInput::Parse: a real TLD, a port,
//! a trailing slash or several URL components establish navigation. A dotted
//! name with an unknown TLD ("Io.Writer.Allocating", "nas.lan") is ambiguous:
//! search by default but keep the address one step away. Pure; no Foundation.
const std = @import("std");
const tld = @import("../tld.zig");

pub const Verdict = enum { search, navigation, ambiguous };

/// What the rest of the typed text says about intent.
pub const Evidence = struct {
    /// A valid port follows the host, as in "devbox:3000".
    port: bool = false,
    /// The path ends in "/", as in "intranet/" or "nas.lan/".
    trailing_slash: bool = false,
    /// How many of port, path, query and fragment are non-empty.
    components: u8 = 0,

    fn explicit(evidence: Evidence) bool {
        return evidence.port or evidence.trailing_slash or evidence.components > 1;
    }
};

/// Special-use names that are not in the root zone but are navigable with at
/// least one label in front (RFC 6761, RFC 6762 and ICANN's .internal).
const special_use = [_][]const u8{ "example", "test", "local", "internal" };

/// `host` is ASCII (Foundation has already converted IDNs to "xn--" labels).
pub fn classify(host: []const u8, evidence: Evidence) Verdict {
    // One final dot is valid on a qualified name, but "word." is punctuation.
    const rooted = std.mem.endsWith(u8, host, ".");
    const name = host[0 .. host.len - @intFromBool(rooted)];
    if (!wellFormed(name)) return .search;
    if (localhost(name)) return .navigation;
    const dot = std.mem.lastIndexOfScalar(u8, name, '.') orelse {
        // Single words are searches unless something else says "address".
        if (rooted or !evidence.explicit()) return .search;
        for (name) |c| if (std.ascii.isAlphabetic(c)) return .navigation;
        return .search;
    };
    const suffix = name[dot + 1 ..];
    // RFC 6761: .invalid is never navigable.
    if (std.ascii.eqlIgnoreCase(suffix, "invalid")) return .search;
    if (tld.known(suffix)) return .navigation;
    for (special_use) |special| if (std.ascii.eqlIgnoreCase(suffix, special)) return .navigation;
    // Decimals and version numbers ("3.14", "v1.2.3") never name a host.
    if (!plausibleSuffix(suffix)) return .search;
    // A TLD newer than the table, or a private one, still works when typed
    // with a port or path; otherwise prefer search ("java.awt.event").
    return if (evidence.explicit()) .navigation else .ambiguous;
}

/// Names that resolve to this machine and default to http.
pub fn local(host: []const u8) bool {
    const name = std.mem.trimEnd(u8, host, ".");
    return localhost(name) or std.mem.indexOfScalar(u8, name, '.') == null;
}

fn localhost(name: []const u8) bool {
    return std.ascii.eqlIgnoreCase(name, "localhost") or std.ascii.endsWithIgnoreCase(name, ".localhost");
}

fn wellFormed(name: []const u8) bool {
    if (name.len == 0 or name.len > 253) return false;
    var labels = std.mem.splitScalar(u8, name, '.');
    while (labels.next()) |label| {
        if (label.len == 0 or label.len > 63 or label[0] == '-' or label[label.len - 1] == '-') return false;
        for (label) |c| if (!std.ascii.isAlphanumeric(c) and c != '-') return false;
    }
    return true;
}

fn plausibleSuffix(suffix: []const u8) bool {
    if (std.ascii.startsWithIgnoreCase(suffix, "xn--")) return suffix.len > 4;
    if (suffix.len < 2) return false;
    for (suffix) |c| if (!std.ascii.isAlphabetic(c)) return false;
    return true;
}

test "known TLDs navigate and unknown dotted names are ambiguous" {
    const cases = [_]struct { []const u8, Evidence, Verdict }{
        .{ "example.com", .{}, .navigation },
        .{ "example.com.", .{}, .navigation },
        .{ "EXAMPLE.TECHNOLOGY", .{}, .navigation },
        .{ "xn--fsqu00a.xn--fiqs8s", .{}, .navigation },
        .{ "localhost", .{}, .navigation },
        .{ "app.localhost", .{}, .navigation },
        .{ "printer.local", .{}, .navigation },
        .{ "api.internal", .{}, .navigation },
        .{ "site.example", .{}, .navigation },
        .{ "Io.Writer.Allocating", .{}, .ambiguous },
        .{ "browser.tabs.closeButtons", .{}, .ambiguous },
        .{ "java.awt.event", .{ .components = 1 }, .ambiguous },
        .{ "nas.lan", .{}, .ambiguous },
        .{ "a.xn--unknowntld", .{}, .ambiguous },
        .{ "nas.lan", .{ .trailing_slash = true, .components = 1 }, .navigation },
        .{ "nas.lan", .{ .port = true, .components = 1 }, .navigation },
        .{ "nas.lan", .{ .components = 2 }, .navigation },
        .{ "devbox", .{ .port = true, .components = 1 }, .navigation },
        .{ "intranet", .{ .trailing_slash = true, .components = 1 }, .navigation },
        .{ "devbox", .{ .components = 2 }, .navigation },
        .{ "word", .{}, .search },
        .{ "word", .{ .components = 1 }, .search },
        .{ "12", .{ .port = true, .components = 1 }, .search },
        .{ "immiseration.", .{ .trailing_slash = true, .components = 1 }, .search },
        .{ "3.14", .{}, .search },
        .{ "v1.2.3", .{ .trailing_slash = true }, .search },
        .{ "example.c", .{}, .search },
        .{ "example.c0m", .{}, .search },
        .{ "site.invalid", .{ .port = true }, .search },
        .{ "-example.com", .{}, .search },
        .{ "example..com", .{}, .search },
        .{ "example_com.test", .{}, .search },
        .{ ".", .{}, .search },
    };
    for (cases) |c| {
        errdefer std.debug.print("host: {s}\n", .{c[0]});
        try std.testing.expectEqual(c[2], classify(c[0], c[1]));
    }
}

test "local hosts default to http" {
    for ([_][]const u8{ "localhost", "LOCALHOST.", "app.localhost", "devbox" }) |name| try std.testing.expect(local(name));
    for ([_][]const u8{ "example.com", "nas.lan", "127.example.com" }) |name| try std.testing.expect(!local(name));
}
