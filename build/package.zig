//! Host-side bundling tool, compiled and invoked by build.zig. No shell or image conversion.
const std = @import("std");
const Dir = std.Io.Dir;
extern "c" fn renameatx_np(c_int, [*:0]const u8, c_int, [*:0]const u8, c_uint) c_int;
extern "c" fn __error() *c_int;

fn run(init: std.process.Init, argv: []const []const u8) !void {
    const result = try std.process.run(init.arena.allocator(), init.io, .{ .argv = argv });
    if (result.term != .exited or result.term.exited != 0) {
        std.debug.print("{s} failed:\n{s}{s}\n", .{ argv[0], result.stdout, result.stderr });
        return error.CommandFailed;
    }
}

fn copyBundle(init: std.process.Init, source_path: []const u8, destination: []const u8) !void {
    const io = init.io;
    var source = try Dir.cwd().openDir(io, source_path, .{ .iterate = true });
    defer source.close(io);
    try Dir.cwd().createDirPath(io, destination);
    var output = try Dir.cwd().openDir(io, destination, .{});
    defer output.close(io);
    var walker = try source.walk(init.arena.allocator());
    defer walker.deinit();
    while (try walker.next(io)) |entry| switch (entry.kind) {
        .directory => try output.createDirPath(io, entry.path),
        .file => try source.copyFile(entry.path, output, entry.path, io, .{
            .make_path = true,
            .permissions = .fromMode(if (std.mem.eql(u8, entry.path, "Contents/MacOS/Origami")) 0o755 else 0o644),
        }),
        else => return error.UnexpectedBundleEntry,
    };
}

fn sign(init: std.process.Init, args: []const [:0]const u8) !void {
    if (args.len != 7) return error.InvalidArguments;
    if (init.environ_map.get("PROVISIONING_PROFILE")) |profile| if (profile.len > 0) {
        std.debug.print("Provisioned local passkeys are not supported by this implementation.\n", .{});
        return error.UnsupportedProvisioningProfile;
    };
    const output = args[5];
    try copyBundle(init, args[2], output);
    try run(init, &.{ args[6], "--force", "--sign", args[4], "--identifier", "org.libred.origami", "--entitlements", args[3], "--options", "runtime", "--timestamp=none", output });
    try run(init, &.{ args[6], "--verify", "--strict", output });
}

fn publish(init: std.process.Init, args: []const [:0]const u8) !void {
    if (args.len != 5) return error.InvalidArguments;
    const arena = init.arena.allocator();
    const io = init.io;
    const destination = try std.fs.path.resolve(arena, &.{ try std.process.currentPathAlloc(io, arena), args[3] });
    if (!std.mem.endsWith(u8, destination, ".app")) return error.InvalidBundlePath;
    const parent = std.fs.path.dirname(destination).?;
    try Dir.cwd().createDirPath(io, parent);
    var nonce: [8]u8 = undefined;
    io.random(&nonce);
    const temporary = try std.fmt.allocPrint(arena, "{s}/.origami-bundle-{s}", .{ parent, std.fmt.bytesToHex(nonce, .lower) });
    try Dir.cwd().createDir(io, temporary, .fromMode(0o700));
    defer Dir.cwd().deleteTree(io, temporary) catch {};
    const staged = try std.fs.path.join(arena, &.{ temporary, "Origami.app" });
    try copyBundle(init, args[2], staged);
    try run(init, &.{ args[4], "--verify", "--strict", staged });

    // Never overwrite a running executable's signed pages. Exchange complete
    // bundles on the same filesystem, after signing and verification succeed.
    const staged_z = try arena.dupeSentinel(u8, staged, 0);
    const destination_z = try arena.dupeSentinel(u8, destination, 0);
    if (renameatx_np(-2, staged_z, -2, destination_z, 0x2) != 0) {
        const first_error = __error().*;
        // Initial installation: RENAME_EXCL refuses to replace a concurrent install.
        if (first_error != 2 or renameatx_np(-2, staged_z, -2, destination_z, 0x4) != 0) {
            std.debug.print("Could not publish {s}: errno {d}\n", .{ destination, __error().* });
            return error.PublishFailed;
        }
    }
    std.debug.print("Installed {s}\n", .{destination});
}

pub fn main(init: std.process.Init) !void {
    const args = try init.minimal.args.toSlice(init.arena.allocator());
    if (args.len < 2) return error.InvalidArguments;
    if (std.mem.eql(u8, args[1], "sign")) return sign(init, args);
    if (std.mem.eql(u8, args[1], "publish")) return publish(init, args);
    return error.InvalidArguments;
}
