const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = b.standardOptimizeOption(.{});
    const strip = b.option(bool, "strip", "Omit debug information") orelse false;
    const sdk = b.option([]const u8, "sdk", "macOS SDK path") orelse
        std.mem.trim(u8, b.run(&.{ "xcrun", "--sdk", "macosx", "--show-sdk-path" }), "\r\n ");

    const m = b.addModule("rui", .{
        .root_source_file = b.path("src/root.zig"),
        .target = target,
        .optimize = optimize,
        .strip = strip,
    });
    const swiftc = swiftCompiler(b, sdk, target.result);
    swiftc.addArgs(&.{ "-module-name", "RuiSwift", "-emit-library", "-static" });
    if (optimize != .debug) swiftc.addArg("-O");
    swiftc.addFileArg(b.path("swift/AppHost.swift"));
    swiftc.addArg("-o");
    const renderer = swiftc.addOutputFileArg("librui_swift.a");
    m.addObjectFile(renderer);
    m.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib/swift", .{sdk}) });
    m.addFrameworkPath(.{ .cwd_relative = b.fmt("{s}/System/Library/Frameworks", .{sdk}) });
    m.linkFramework("AppKit", .{});
    m.linkFramework("SwiftUI", .{});
    for ([_][]const u8{
        "swiftCore",
        "swiftCoreAudio",
        "swiftCoreFoundation",
        "swiftCoreImage",
        "swiftDispatch",
        "swiftIOKit",
        "swiftMetal",
        "swiftOSLog",
        "swiftObjectiveC",
        "swiftObservation",
        "swiftQuartzCore",
        "swiftSpatial",
        "swiftUniformTypeIdentifiers",
        "swiftXPC",
        "swift_Builtin_float",
        "swift_Concurrency",
        "swiftos",
        "swiftsimd",
    }) |lib| m.linkSystemLibrary(lib, .{});

    // Consumers compile the Zig module with their app. Standalone builds
    // also emit the runtime's C ABI for native hosts.
    const core = b.addLibrary(.{
        .name = "rui",
        .linkage = .static,
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/root.zig"),
            .target = target,
            .optimize = optimize,
            .strip = strip,
        }),
    });
    b.installArtifact(core);
    b.getInstallStep().dependOn(&b.addInstallLibFile(renderer, "librui_swift.a").step);
    addTests(b, target, optimize, sdk, strip);
}

fn addTests(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    sdk: []const u8,
    strip: bool,
) void {
    const core_tests = b.addTest(.{
        .name = "rui-tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/tests.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    core_tests.root_module.strip = strip;
    const run_core_tests = b.addRunArtifact(core_tests);

    const test_fixture_lib = b.addLibrary(.{
        .linkage = .static,
        .name = "rui_test_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("src/test_fixture.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    test_fixture_lib.root_module.strip = strip;

    const swiftc = swiftCompiler(b, sdk, target.result);
    swiftc.addArgs(&.{ "-framework", "SwiftUI", "-framework", "AppKit" });
    swiftc.addFileArg(b.path("swift/TestsMain.swift"));
    swiftc.addFileArg(test_fixture_lib.getEmittedBin());
    swiftc.addArg("-o");
    const swift_tests_bin = swiftc.addOutputFileArg("rui-swift-tests");
    const run_swift_tests = std.Build.Step.Run.create(b, "run rui-swift-tests");
    run_swift_tests.addFileArg(swift_tests_bin);

    const test_step = b.step("test", "Run RUI unit tests and headless SwiftUI integration tests");
    test_step.dependOn(&run_core_tests.step);
    test_step.dependOn(&run_swift_tests.step);
    b.step("test-rui", "Alias for test").dependOn(test_step);
}

fn swiftCompiler(b: *std.Build, sdk: []const u8, target: std.Target) *std.Build.Step.Run {
    const arch = switch (target.cpu.arch) {
        .aarch64 => "arm64",
        .x86_64 => "x86_64",
        else => @panic("RUI requires a macOS target"),
    };
    const triple = b.fmt("{s}-apple-macosx{f}", .{ arch, target.os.version_range.semver.min });
    const swiftc = b.addSystemCommand(&.{
        "xcrun",                        "swiftc", "-parse-as-library", "-swift-version", "6",
        "-enable-experimental-feature", "Extern", "-sdk",              sdk,              "-target",
        triple,
    });
    swiftc.addFileArg(b.path("swift/ReactiveBridge.swift"));
    swiftc.addFileArg(b.path("swift/RendererView.swift"));
    return swiftc;
}
