const std = @import("std");

pub fn build(b: *std.Build) void {
    const target = b.standardTargetOptions(.{});
    const optimize = optimizeOption(b);
    const strip = b.option(bool, "strip", "Omit debug information (faster optimized builds; reduced crash diagnostics)") orelse false;
    const llvm = b.option(bool, "llvm", "Use LLVM code generation (false is experimental on macOS ARM64)");
    const sdk = std.mem.trim(u8, b.run(&.{ "xcrun", "--sdk", "macosx", "--show-sdk-path" }), "\r\n ");

    const rui_module = b.addModule("rui", .{
        .root_source_file = b.path("rui/src/root.zig"),
    });
    const rui_swift_lib = addSwiftStaticLibrary(b, sdk, optimize);

    const app = b.addExecutable(.{ .name = "broder", .root_module = nativeModule(b, target, optimize, sdk, rui_module, rui_swift_lib, "src/main.zig") });
    app.root_module.strip = strip;
    app.use_llvm = llvm;
    const bundle = addBundle(b, app);
    b.getInstallStep().dependOn(&bundle.install.step);
    b.step("bundle", "Build the cached signed Broder.app artifact without installing").dependOn(&bundle.sign.step);
    const executable = b.addInstallArtifact(app, .{});
    b.step("exe", "Build just the executable in zig-out/bin").dependOn(&executable.step);

    const run = b.addSystemCommand(&.{ "open", bundle.destination });
    run.setCwd(b.path("."));
    run.step.dependOn(&bundle.install.step);
    b.step("run", "Install and open Broder.app").dependOn(&run.step);
    const filter = b.option([]const u8, "test-filter", "Run native tests matching this name");
    const tests = b.addTest(.{ .root_module = nativeModule(b, target, optimize, sdk, rui_module, rui_swift_lib, "src/tests.zig"), .filters = if (filter) |f| &.{f} else &.{} });
    tests.root_module.addAnonymousImport("fido_vectors", .{ .root_source_file = b.path("test/fido_vectors.zig") });
    tests.root_module.strip = strip;
    tests.use_llvm = llvm;
    tests.root_module.addCSourceFile(.{ .file = b.path("test/native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    tests.root_module.addCSourceFile(.{ .file = b.path("test/permissions.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    tests.root_module.addCSourceFile(.{ .file = b.path("test/drag_artifacts.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    tests.root_module.addCSourceFile(.{ .file = b.path("test/fido_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    tests.root_module.addCSourceFile(.{ .file = b.path("test/tab_snapshots.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    tests.root_module.addCSourceFile(.{ .file = b.path("test/internal/host.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    const run_tests = b.addRunArtifact(tests);
    run_tests.setCwd(b.path("."));
    if (b.option(bool, "update-tab-snapshots", "Update the checked-in native tab screenshot baselines") orelse false) {
        run_tests.setEnvironmentVariable("BRODER_UPDATE_TAB_SNAPSHOTS", "1");
        run_tests.has_side_effects = true;
    } else {
        run_tests.removeEnvironmentVariable("BRODER_UPDATE_TAB_SNAPSHOTS");
        // Baseline-only edits must invalidate Zig's cached native test result.
        for ([_][]const u8{ "dark", "light" }) |appearance| {
            for ([_][]const u8{ "24-tabs", "2-tabs-680pt", "2-tabs-1180pt", "4-tabs-680pt", "4-tabs-1180pt", "12-tabs-680pt", "12-tabs-1180pt", "favicon-loading", "favicon-loaded", "favicon-loading-inactive", "favicon-loading-filled", "tab-drag-ghost" }) |name| {
                run_tests.addFileInput(b.path(b.fmt("test/snapshots/tabs/{s}-{s}.png", .{ appearance, name })));
            }
        }
    }
    run_tests.addFileInput(b.path("test/fixtures/browser-server.py"));
    run_tests.addFileInput(b.path("test/fixtures/fake-codex-app-server.py"));
    run_tests.addFileInput(b.path("test/fixtures/playback.mp4"));
    if (b.option(bool, "visible-tests", "Show test windows on the desktop (default: hidden)") orelse false) {
        run_tests.setEnvironmentVariable("BRODER_VISIBLE_TESTS", "1");
        run_tests.has_side_effects = true;
    } else run_tests.removeEnvironmentVariable("BRODER_VISIBLE_TESTS");
    const snapshot = b.option([]const u8, "snapshot", "Save a native test-window PNG");
    if (snapshot) |path| {
        run_tests.setEnvironmentVariable("BRODER_SNAPSHOT", path);
        run_tests.has_side_effects = true;
    }
    if (b.option([]const u8, "tab-snapshots", "Directory for native fitting, insertion, and loading tab PNGs in light and dark appearances")) |path| {
        run_tests.setEnvironmentVariable("BRODER_TAB_SNAPSHOTS", path);
        run_tests.has_side_effects = true;
    }
    if (b.option([]const u8, "selection-snapshots", "Directory for native selected-tab design previews")) |path| {
        run_tests.setEnvironmentVariable("BRODER_SELECTION_SNAPSHOTS", path);
        run_tests.has_side_effects = true;
    }
    if (b.option([]const u8, "drag-snapshots", "Directory for drag-stage screenshots and comparison reports")) |path| {
        run_tests.setEnvironmentVariable("BRODER_DRAG_SNAPSHOTS", path);
        run_tests.setEnvironmentVariable("BRODER_DRAG_REPORT_TEMPLATE", "test/drag_artifacts.html");
        run_tests.setCwd(b.path("."));
        run_tests.has_side_effects = true;
    } else run_tests.removeEnvironmentVariable("BRODER_DRAG_SNAPSHOTS");
    if (b.option(bool, "palette-benchmark", "Measure live palette filtering and drawing") orelse false) {
        run_tests.setEnvironmentVariable("BRODER_PALETTE_BENCHMARK", "1");
        run_tests.has_side_effects = true;
    }
    // Off by default: it talks to the installed Codex CLI with the user's own login and quota.
    const agent_live = b.option(bool, "agent-live", "Also ask the installed agent a real question (uses your Codex login)") orelse false;
    if (agent_live) {
        run_tests.setEnvironmentVariable("BRODER_AGENT_LIVE", "1");
        run_tests.has_side_effects = true;
    } else run_tests.removeEnvironmentVariable("BRODER_AGENT_LIVE");
    const test_step = b.step("test", "Run hidden native, UI API, and signed installer tests");
    test_step.dependOn(&run_tests.step);
    const api_checks = b.addSystemCommand(&.{ "python3", "test/test_ui_compile.py" });
    api_checks.setCwd(b.path("."));
    api_checks.setEnvironmentVariable("ZIG", b.graph.zig_exe);
    test_step.dependOn(&api_checks.step);
    const installer_checks = b.addSystemCommand(&.{ "python3", "test/test_bundle.py" });
    installer_checks.addFileArg(bundle.packager.getEmittedBin());
    installer_checks.setCwd(b.path("."));
    test_step.dependOn(&installer_checks.step);
    const ui_checks = b.addSystemCommand(&.{ "node", "--experimental-vm-modules", "--test", "test/internal/ui/test.mjs" });
    ui_checks.setCwd(b.path("."));
    test_step.dependOn(&ui_checks.step);
    b.step("test-ui", "Run internal-page UI and bridge-client tests").dependOn(&ui_checks.step);
    // The agent's modules have no package.json; Node detecting their module syntax is expected.
    const agent_checks = b.addSystemCommand(&.{ "node", "--disable-warning=MODULE_TYPELESS_PACKAGE_JSON", "--test", "test/agent/test.mjs" });
    agent_checks.setCwd(b.path("."));
    test_step.dependOn(&agent_checks.step);
    const extension_checks = b.addSystemCommand(&.{ "python3", "test/extensions/run.py" });
    extension_checks.setCwd(b.path("."));
    const extension_step = b.step("test-extensions", "Run WebExtension package, runtime, and compatibility checks");
    extension_step.dependOn(&extension_checks.step);
    for ([_][]const u8{ "test/extensions/package_tests.py", "test/extensions/run-runtime.py" }) |runner| {
        const checks = b.addSystemCommand(&.{ "python3", runner });
        checks.setCwd(b.path("."));
        extension_step.dependOn(&checks.step);
        test_step.dependOn(&checks.step);
    }
    const lanes = .{
        .{ "test-services", "Run internal page service and route tests", &.{ "internal history", "bookmark", "settings mutations", "internal routes", "extension requests" } },
        .{ "test-internal", "Run actual WebKit internal page integration tests", &.{ "internal host", "internal pages" } },
        .{ "test-agent", "Run agent server, HTTP bridge and chat tab tests", &.{"agent"} },
    };
    inline for (lanes) |lane| {
        const selected = b.addTest(.{ .root_module = nativeModule(b, target, optimize, sdk, rui_module, rui_swift_lib, "src/tests.zig"), .filters = lane[2] });
        selected.use_llvm = llvm;
        selected.root_module.strip = strip;
        selected.root_module.addAnonymousImport("fido_vectors", .{ .root_source_file = b.path("test/fido_vectors.zig") });
        for ([_][]const u8{ "test/native.m", "test/permissions.m", "test/drag_artifacts.m", "test/fido_native.m", "test/tab_snapshots.m", "test/internal/host.m" }) |source|
            selected.root_module.addCSourceFile(.{ .file = b.path(source), .flags = &.{ "-fobjc-arc", "-fblocks" } });
        const run_selected = b.addRunArtifact(selected);
        run_selected.setCwd(b.path("."));
        run_selected.removeEnvironmentVariable("BRODER_VISIBLE_TESTS");
        run_selected.removeEnvironmentVariable("BRODER_UPDATE_TAB_SNAPSHOTS");
        if (snapshot) |path| {
            run_selected.setEnvironmentVariable("BRODER_SNAPSHOT", path);
            run_selected.has_side_effects = true;
        } else run_selected.removeEnvironmentVariable("BRODER_SNAPSHOT");
        if (agent_live) {
            run_selected.setEnvironmentVariable("BRODER_AGENT_LIVE", "1");
            run_selected.has_side_effects = true;
        } else run_selected.removeEnvironmentVariable("BRODER_AGENT_LIVE");
        const lane_step = b.step(lane[0], lane[1]);
        lane_step.dependOn(&run_selected.step);
        if (comptime std.mem.eql(u8, lane[0], "test-agent")) lane_step.dependOn(&agent_checks.step);
    }
    addUpdateTlds(b);
    addReactiveUi(b, target, optimize, sdk, llvm, strip);
    // Without requesting an emitted binary, this checks semantics without LLVM code generation.
    const check = b.addExecutable(.{ .name = "broder-check", .root_module = app.root_module });
    check.use_llvm = llvm;
    const check_step = b.step("check", "Check the application and its tests without generating a binary");
    check_step.dependOn(&check.step);
    // A filtered test run never analyses the tests it skips; this analyses all of them.
    const check_tests = b.addTest(.{ .name = "broder-check-tests", .root_module = tests.root_module });
    check_tests.use_llvm = llvm;
    check_step.dependOn(&check_tests.step);
}

fn optimizeOption(b: *std.Build) std.builtin.Optimize {
    return b.option(std.builtin.Optimize, "optimize", "Optimization mode (default: safe; use debug for development)") orelse switch (b.graph.release_mode) {
        .off, .any => .safe,
        .fast => .fast,
        .safe => .safe,
        .small => .small,
    };
}

fn nativeModule(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    sdk: []const u8,
    rui_module: *std.Build.Module,
    rui_swift_lib: std.Build.LazyPath,
    source: []const u8,
) *std.Build.Module {
    const m = b.createModule(.{ .root_source_file = b.path(source), .target = target, .optimize = optimize, .link_libc = true });
    m.addImport("rui", rui_module);
    m.addObjectFile(rui_swift_lib);
    m.addSystemIncludePath(.{ .cwd_relative = b.fmt("{s}/usr/include", .{sdk}) });
    m.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib", .{sdk}) });
    m.addLibraryPath(.{ .cwd_relative = b.fmt("{s}/usr/lib/swift", .{sdk}) });
    m.addFrameworkPath(.{ .cwd_relative = b.fmt("{s}/System/Library/Frameworks", .{sdk}) });
    m.linkFramework("AppKit", .{});
    m.linkFramework("SwiftUI", .{});
    m.linkFramework("Foundation", .{});
    m.linkFramework("WebKit", .{});
    m.linkFramework("QuartzCore", .{});
    m.linkFramework("CoreGraphics", .{});
    m.linkFramework("ImageIO", .{});
    m.linkFramework("CoreAudio", .{});
    m.linkFramework("UniformTypeIdentifiers", .{ .needed = true });
    m.linkFramework("AuthenticationServices", .{});
    m.linkFramework("CoreBluetooth", .{});
    m.linkFramework("CoreLocation", .{});
    m.linkFramework("CoreImage", .{});
    m.linkFramework("Security", .{});
    m.linkSystemLibrary("z", .{});
    m.linkSystemLibrary("objc", .{});
    m.linkSystemLibrary("sqlite3", .{});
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
    m.addAnonymousImport("internal_assets", .{ .root_source_file = b.path("resources/internal/assets.zig") });
    m.addAnonymousImport("agent_assets", .{ .root_source_file = b.path("resources/agent/assets.zig") });
    m.addCSourceFile(.{ .file = b.path("src/agent_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/extensions_runtime.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/extension_diagnostics.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/extension_package.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/extension_patterns.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/internal_pages_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/browser_documents.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/blocks.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/geolocation.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/activity_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/observations.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/web_zoom.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/web_transient_ui.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/tab_drag.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/ui_callbacks.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/appearance_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/favicon_bridge.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/webauthn_bridge.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/passkeys_native.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/default_browser.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/app_links.m"), .flags = &.{ "-fobjc-arc", "-fblocks" } });
    m.addCSourceFile(.{ .file = b.path("src/fido_zlib.c"), .flags = &.{} });
    return m;
}

/// Manual, networked step: refreshes the checked-in TLD table the omnibox uses
/// to tell "example.com" from "std.Io.Writer". Never part of a normal build.
fn addUpdateTlds(b: *std.Build) void {
    const fetch = b.addSystemCommand(&.{ "/usr/bin/curl", "--fail", "--silent", "--show-error", "--location", "https://data.iana.org/TLD/tlds-alpha-by-domain.txt" });
    fetch.has_side_effects = true;
    const generator = b.addExecutable(.{
        .name = "broder-tlds",
        .root_module = b.createModule(.{ .root_source_file = b.path("build/tlds.zig"), .target = b.graph.host, .optimize = .fast }),
    });
    const generate = b.addRunArtifact(generator);
    generate.addFileArg(fetch.captureStdOut(.{ .basename = "tlds-alpha-by-domain.txt" }));
    const table = generate.addOutputFileArg("tlds.zig");
    const update = b.addUpdateSourceFiles();
    update.addCopyFileToSource(table, "src/tlds.zig");
    b.step("update-tlds", "Download IANA's TLD list and regenerate src/tlds.zig").dependOn(&update.step);
}

const Bundle = struct {
    artifact: std.Build.LazyPath,
    sign: *std.Build.Step.Run,
    install: *std.Build.Step.Run,
    packager: *std.Build.Step.Compile,
    destination: []const u8,
};

fn addBundle(b: *std.Build, app: *std.Build.Step.Compile) Bundle {
    const env = &b.graph.environ_map;
    const default_path = b.pathJoin(&.{ env.get("HOME") orelse @panic("HOME is required for the default app location"), "Applications", "Broder.app" });
    const destination = b.option([]const u8, "bundle-dir", "Installed app path (default: ~/Applications/Broder.app)") orelse env.get("BRODER_BUNDLE_DIRECTORY") orelse default_path;
    const identity = b.option([]const u8, "sign-identity", "Signing identity; '-' for ad hoc (default: kbdcmd-dev if available)") orelse env.get("SIGN_IDENTITY") orelse defaultIdentity(b);
    const packager = b.addExecutable(.{
        .name = "broder-package",
        .root_module = b.createModule(.{ .root_source_file = b.path("build/package.zig"), .target = b.graph.host, .optimize = .fast, .link_libc = true }),
    });
    const files = b.addWriteFiles();
    _ = files.addCopyFile(app.getEmittedBin(), "Contents/MacOS/Broder");
    _ = files.addCopyFile(b.path("resources/Info.plist"), "Contents/Info.plist");
    _ = files.addCopyFile(b.path("resources/AppIcon.icns"), "Contents/Resources/AppIcon.icns");
    _ = files.addCopyFile(b.path("src/unicode/LICENSE.txt"), "Contents/Resources/Unicode-LICENSE.txt");
    for ([_][]const u8{ "settings/index.html", "settings/page.js", "history/index.html", "history/page.js", "extensions/index.html", "extensions/page.js", "bookmarks/index.html", "bookmarks/page.js", "shared/client.js", "shared/style.css" }) |asset| {
        _ = files.addCopyFile(b.path(b.fmt("resources/internal/{s}", .{asset})), b.fmt("Contents/Resources/internal/{s}", .{asset}));
    }
    for ([_][]const u8{ "server/index.html", "server/main.js", "server/server.js", "server/http.js", "server/router.js", "server/chats.js", "server/processes.js", "server/jsonrpc.js", "server/harness/index.js", "server/harness/codex.js", "ui/index.html", "ui/chat.css", "ui/chat.js", "ui/api.js", "ui/markdown.js", "ui/icon.svg" }) |asset| {
        _ = files.addCopyFile(b.path(b.fmt("resources/agent/{s}", .{asset})), b.fmt("Contents/Resources/agent/{s}", .{asset}));
    }
    _ = files.add("Contents/PkgInfo", "APPL????");

    const sign = b.addRunArtifact(packager);
    sign.setEnvironmentVariable("PROVISIONING_PROFILE", env.get("PROVISIONING_PROFILE") orelse "");
    sign.addArg("sign");
    sign.addDirectoryArg(files.getDirectory());
    sign.addFileArg(b.path("resources/Broder.entitlements"));
    sign.addArg(identity);
    const artifact = sign.addOutputDirectoryArg("Broder.app");
    sign.addFileArg(.{ .cwd_relative = "/usr/bin/codesign" });
    b.addNamedLazyPath("Broder.app", artifact);

    const install = b.addRunArtifact(packager);
    install.setCwd(b.path("."));
    install.addArg("publish");
    install.addDirectoryArg(artifact);
    install.addArg(destination);
    install.addFileArg(.{ .cwd_relative = "/usr/bin/codesign" });
    // The destination is outside the build cache and can be changed independently.
    install.has_side_effects = true;
    return .{ .artifact = artifact, .sign = sign, .install = install, .packager = packager, .destination = destination };
}

fn defaultIdentity(b: *std.Build) []const u8 {
    // Resolve to the certificate hash so replacing the development certificate
    // invalidates the signed artifact, even when its display name stays the same.
    const output = b.run(&.{ "/usr/bin/security", "find-identity", "-v", "-p", "codesigning" });
    var lines = std.mem.splitScalar(u8, output, '\n');
    while (lines.next()) |line| {
        if (std.mem.indexOf(u8, line, "\"kbdcmd-dev\"") == null) continue;
        var fields = std.mem.tokenizeAny(u8, line, " \t");
        _ = fields.next();
        return fields.next() orelse "-";
    }
    return "-";
}

fn addReactiveUi(
    b: *std.Build,
    target: std.Build.ResolvedTarget,
    optimize: std.builtin.Optimize,
    sdk: []const u8,
    llvm: ?bool,
    strip: bool,
) void {
    const core_tests = b.addTest(.{
        .name = "rui-tests",
        .root_module = b.createModule(.{
            .root_source_file = b.path("rui/src/tests.zig"),
            .target = target,
            .optimize = optimize,
        }),
    });
    core_tests.use_llvm = llvm;
    core_tests.root_module.strip = strip;
    const run_core_tests = b.addRunArtifact(core_tests);

    const test_fixture_lib = b.addLibrary(.{
        .linkage = .static,
        .name = "rui_test_fixture",
        .root_module = b.createModule(.{
            .root_source_file = b.path("rui/src/test_fixture.zig"),
            .target = target,
            .optimize = optimize,
            .link_libc = true,
        }),
    });
    test_fixture_lib.use_llvm = llvm;
    test_fixture_lib.root_module.strip = strip;

    const swift_tests_bin = addSwiftBinary(
        b,
        sdk,
        test_fixture_lib,
        "rui-swift-tests",
        "rui/swift/TestsMain.swift",
    );
    const run_swift_tests = std.Build.Step.Run.create(b, "run rui-swift-tests");
    run_swift_tests.addFileArg(swift_tests_bin);

    const test_step = b.step("test-rui", "Run Zig rui unit tests and headless SwiftUI backend integration tests");
    test_step.dependOn(&run_core_tests.step);
    test_step.dependOn(&run_swift_tests.step);
}

fn addSwiftStaticLibrary(
    b: *std.Build,
    sdk: []const u8,
    optimize: std.builtin.Optimize,
) std.Build.LazyPath {
    const swiftc = b.addSystemCommand(&.{
        "xcrun",
        "swiftc",
        "-parse-as-library",
        "-module-name",
        "RuiSwift",
        "-swift-version",
        "6",
        "-enable-experimental-feature",
        "Extern",
        "-sdk",
        sdk,
        "-emit-library",
        "-static",
    });
    if (optimize != .debug) swiftc.addArg("-O");
    swiftc.addFileArg(b.path("rui/swift/ReactiveBridge.swift"));
    swiftc.addFileArg(b.path("rui/swift/RendererView.swift"));
    swiftc.addFileArg(b.path("rui/swift/AppHost.swift"));
    swiftc.addArg("-o");
    return swiftc.addOutputFileArg("librui_swift.a");
}

fn addSwiftBinary(
    b: *std.Build,
    sdk: []const u8,
    static_lib: *std.Build.Step.Compile,
    output_name: []const u8,
    entry_source: []const u8,
) std.Build.LazyPath {
    const swiftc = b.addSystemCommand(&.{
        "xcrun",
        "swiftc",
        "-parse-as-library",
        "-swift-version",
        "6",
        "-enable-experimental-feature",
        "Extern",
        "-sdk",
        sdk,
        "-framework",
        "SwiftUI",
        "-framework",
        "AppKit",
    });
    swiftc.addFileArg(b.path("rui/swift/ReactiveBridge.swift"));
    swiftc.addFileArg(b.path("rui/swift/RendererView.swift"));
    swiftc.addFileArg(b.path(entry_source));
    swiftc.addFileArg(static_lib.getEmittedBin());
    swiftc.addArg("-o");
    return swiftc.addOutputFileArg(output_name);
}

