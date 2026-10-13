# Zig cutover

Zig is the implementation at the repository root. The Swift sources, SwiftPM
manifest, and Swift test targets were removed; repository history retains them.
The existing app icon, bundle metadata, entitlements, and non-Swift test
fixtures were preserved. This change promotes the implementation; it does not
establish complete feature or test parity with the former app.

## Existing profiles

Broder installs to `~/Applications/Broder.app`, keeps `org.libred.broder`, and
opens `~/Library/Application Support/Broder/Broder.sqlite`. It uses WebKit's
default persistent website data store under that same application identity.
The separate development profile named `Broder Zig` is not merged or deleted.
`BRODER_PROFILE_DIRECTORY` still selects an alternate profile.

The database migrates schema versions 1–4 to version 5. The version-3 migration
preserves all persisted table data; it changes search indexes and registers the
Zig matcher. The former Swift executable refuses version-5 profiles, so rollback
requires a version-3 backup. Legacy JSON-only profiles still need the former
importer; that importer has not been ported.

## Remaining parity work

- Phone passkeys: FIDO/caBLE cryptography, BLE discovery, Noise/CTAP/WebSocket
  transport, and the WebAuthn adapter. Provisioned local passkeys are unsupported.
- Legacy import, visited-link coloring/redirect aliases in live WebKit, and
  thumbnail caching.
- Tab-strip number badges, previews, dragging, middle-click, scroll-to-selection,
  window background dragging, and the existing-window destination submenu.
- Complete dialog queuing/lifecycle, HTTP authentication, browser confirmations,
  geolocation, app-link choices, and context-menu filtering.
- History deletion/clear/pagination, richer download progress, and equivalent
  retry/attachment/blob integration coverage.
- Full visual, accessibility, appearance-change, and Reduce Transparency parity.
  Hidden native snapshots cannot verify desktop compositing or global focus.
- Better startup error presentation and event-driven metadata/progress updates.

The current suite has 35 Zig/native tests, 11 UI API compile checks, and three
installer regressions. It does not replace the former 92-test coverage one for
one. Non-Swift browser/FIDO fixtures remain available for future tests.

## Build investigations to retain

- **ZIG-001:** Zig 0.17.0 incremental Mach-O linking crashes with
  `TODO(MachO2): load archive`. Forcing the legacy linker can instead produce
  stale executables after edits. A separate bitcode/code-generation/link
  prototype passed repeated-edit probes, but saved only 8% on debug rebuilds,
  slowed production rebuilds by 56%, and regressed unchanged build invocations.
  Keep normal executable builds and incremental semantic checks only. Revisit
  upstream Mach-O support; switching the linker flag alone is unsafe.
- **ZIG-002:** the experimental non-LLVM ARM64 backend did not finish bounded
  app build probes. LLVM remains the supported default.

Historical local measurements remain under ignored `benchmarks/results/`.
They compare different feature sets and are not evidence of full-app parity.
