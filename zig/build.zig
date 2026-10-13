const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const strip = b.option(bool, "strip", "Omit debug information (faster optimized builds; reduced crash diagnostics)") orelse false;
    const llvm = b.option(bool, "llvm", "Use LLVM code generation (false is experimental on macOS ARM64)");
    const sdk = std.mem.trim(u8, b.run(&.{ "xcrun", "--sdk", "macosx", "--show-sdk-path" }), "\r\n ");
    const app = b.addExecutable(.{ .name = "broder", .root_module = module(b, target, optimize, sdk, "src/main.zig") });
    app.root_module.strip = strip;
    app.use_llvm = llvm;
    b.installArtifact(app);
    const run = b.addRunArtifact(app);
    b.step("run", "Run the native Zig browser").dependOn(&run.step);
    const tests = b.addTest(.{ .root_module = module(b, target, optimize, sdk, "src/tests.zig") });
    tests.root_module.strip = strip;
    tests.use_llvm = llvm;
    const run_tests = b.addRunArtifact(tests);
    if (b.option(bool, "visible-tests", "Show test windows on the desktop (default: hidden)") orelse false) {
        run_tests.setEnvironmentVariable("BRODER_VISIBLE_TESTS", "1");
        run_tests.has_side_effects = true;
    } else run_tests.removeEnvironmentVariable("BRODER_VISIBLE_TESTS");
    if (b.option([]const u8, "snapshot", "Save a native test-window PNG")) |path| {
        run_tests.setEnvironmentVariable("BRODER_ZIG_SNAPSHOT", path);
        run_tests.has_side_effects = true;
    }
    if (b.option(bool, "palette-benchmark", "Measure live palette filtering and drawing") orelse false) {
        run_tests.setEnvironmentVariable("BRODER_PALETTE_BENCHMARK", "1");
        run_tests.has_side_effects = true;
    }
    const test_step = b.step("test", "Run hidden Zig/native tests and UI API compile checks");
    test_step.dependOn(&run_tests.step);
    const api_checks = b.addSystemCommand(&.{ "python3", "tests/test_ui_compile.py" });
    api_checks.setCwd(b.path("."));
    api_checks.setEnvironmentVariable("ZIG", b.graph.zig_exe);
    test_step.dependOn(&api_checks.step);
    // Without requesting an emitted binary, this checks semantics without LLVM code generation.
    const check = b.addExecutable(.{ .name = "broder-check", .root_module = app.root_module });
    check.use_llvm = llvm;
    b.step("check", "Check the application without generating a binary").dependOn(&check.step);
}

fn module(b: *std.Build, target: std.Build.ResolvedTarget, optimize: std.builtin.OptimizeMode, sdk: []const u8, source: []const u8) *std.Build.Module {
    const m = b.createModule(.{ .root_source_file = b.path(source), .target = target, .optimize = optimize, .link_libc = true });
    m.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/usr/include", .{sdk}) });
    m.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib", .{sdk}) });
    m.addFrameworkPath(.{ .cwd_relative = b.fmt("{s}/System/Library/Frameworks", .{sdk}) });
    for ([_][]const u8{ "AppKit", "Foundation", "WebKit", "QuartzCore", "CoreGraphics", "ImageIO" }) |name| m.linkFramework(name, .{});
    m.linkSystemLibrary("objc", .{});
    m.linkSystemLibrary("sqlite3", .{});
    m.addCSourceFile(.{ .file = b.path("src/blocks.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/ui_callbacks.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/favicon_bridge.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    if (std.mem.eql(u8, source, "src/tests.zig")) m.addCSourceFile(.{ .file = b.path("tests/native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    return m;
}
