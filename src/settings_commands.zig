//! Native actions are commands, not persisted setting values. The settings
//! bridge accepts only these named commands and never arbitrary URLs or paths.
const std = @import("std");
const j = @import("internal_json.zig");
const o = @import("objc.zig");
pub const Command = enum {
    @"downloads.chooseDirectory",
    @"browser.setDefault",
    @"system.openPrivacy",
    @"profile.reveal",
    @"adblock.update",
};
pub fn parse(params: o.Id) !Command {
    try j.keys(params, &.{"command"});
    return std.meta.stringToEnum(Command, try j.string(j.get(params, "command"))) orelse error.UnknownCommand;
}
test "settings mutations command boundary rejects unknown names types and extra fields" {
    const pool = o.pool();
    defer o.release(pool);
    const params = j.object();
    j.set(params, "command", o.string("system.openPrivacy"));
    try std.testing.expectEqual(Command.@"system.openPrivacy", try parse(params));
    j.set(params, "command", o.string("system.openPrivacy\x00suffix"));
    try std.testing.expectError(error.InvalidParameters, parse(params));
    j.set(params, "command", j.boolean(true));
    try std.testing.expectError(error.InvalidParameters, parse(params));
    j.set(params, "command", o.string("arbitrary.execute"));
    try std.testing.expectError(error.UnknownCommand, parse(params));
    j.set(params, "command", o.string("system.openPrivacy"));
    j.set(params, "url", o.string("file:///tmp"));
    try std.testing.expectError(error.InvalidParameters, parse(params));
}
