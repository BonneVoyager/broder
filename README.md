# Broder

A macOS browser written in Zig, using AppKit for native UI, WebKit for web
content, and SQLite for profile storage and history filtering. Small
Objective-C bridges handle blocks and native event ownership. The build does
not use Swift, SwiftUI, a shell bundling script, or image conversion tools.

Requires macOS 15 or newer, Apple's Command Line Tools, and **Zig 0.17.0**.
Python 3 is used only by development tests. This toolchain names optimization
modes `debug`, `safe`, `fast`, and `small`.

## Build and install

Run from the repository root:

```sh
zig build install                      # build/sign/install production Broder.app
zig build                              # same as install (default step)
zig build install -Dstrip=true          # production build without debug information
zig build bundle                       # build cached signed app; do not install
zig build exe                          # just zig-out/bin/broder
zig build check                        # semantic checks without code generation
zig build run                          # install and open Broder.app
zig build test --summary all            # hidden native tests + API/installer tests
```

All steps default to production optimization (`fast`). Debug information is
retained unless `-Dstrip=true` is supplied. Use `-Doptimize=debug` for development
or runtime safety checks while testing:

```sh
zig build run -Doptimize=debug
zig build test -Doptimize=debug --summary all
zig build check -Doptimize=debug --watch -fincremental
```

The watch command checks semantics without launching windows. Use Zig directly;
there is no Makefile wrapper.

The normal install location is **`~/Applications/Broder.app`**, with bundle ID
**`org.libred.broder`**, the original icon, and HTTP/HTTPS URL registration.
Installing does not launch or restart the application. Rebuilding atomically
replaces the bundle and leaves any running executable's mapped bytes intact.

```sh
zig build -Dbundle-dir=/tmp/Broder.app -Dsign-identity=-
```

`BRODER_BUNDLE_DIRECTORY` and `SIGN_IDENTITY` are also supported. Explicit
build options take precedence. Signing defaults to the existing `kbdcmd-dev`
identity when available, otherwise ad hoc. Local credential-store provisioning
is not supported by this implementation.

## Declarative app artifact

`build.zig` defines the app, SDK/framework configuration, tests, and installation.
It declares the bundle file tree and exports the signed output as the named lazy
path **`Broder.app`**:

```text
executable + Info.plist + AppIcon.icns + Unicode license
                   ↓ WriteFiles
             unsigned bundle tree
                   + entitlements + signing identity
                   ↓ cached signing step
             Broder.app artifact
                   ↓ atomic publication
         ~/Applications/Broder.app
```

Zig caches assembly and signing using their declared inputs. An unchanged
`zig build bundle` reuses the signed directory in `.zig-cache`. Installation is
separate because the destination can change outside the build cache; it copies
and verifies the signed artifact before an atomic exchange. The tiny Zig tool
in `build/package.zig` performs signing and publication without shell scripts.
It is a separate executable so Zig can cache its signed directory output; the
build graph stays entirely in `build.zig`.

`resources/AppIcon.icns` is the checked-in final icon. Asset generation happens
outside the build; neither `sips` nor `iconutil` runs during compilation or
packaging. Other build steps/packages can consume the `Broder.app` named path.

## Profile and implementation

Broder uses the existing **`~/Library/Application Support/Broder/Broder.sqlite`**
and WebKit's default persistent website data store. `BRODER_PROFILE_DIRECTORY`
selects an alternate profile. The former `Broder Zig` development profile is
left alone. Schema version 3 is migrated to version 5 without changing the
persisted rows; older Swift builds cannot reopen version 5.

The palette reuses native rows and controls during filtering. SQLite filters
history through a pure Zig Unicode matcher with SIMD fast paths; no FTS index
or normalized history copy is stored. Tabs update changed properties and reuse
a bounded memory favicon cache. Hovering replaces a favicon with the close
button. The selected tab stays fully visible as the strip scrolls, sticking to
the left or right edge according to its place in the list while other tabs pass
behind it. A shared horizontal mask fades overflowing edges and leaves a small
gap beside the sticky tab, which stays fully opaque. The typed UI API checks
properties and handlers at compile time.

Page context menus start with Back and Forward, disabled when unavailable.
Link menus contain Open Link in New Tab and Open Link in New Window. Use
**Develop → Show Web Inspector** (`⌥⌘I`) or a non-link menu's **Inspect Element**
to inspect a page in WebKit's separate inspector window.

The Zig implementation is now the default, but full parity with the former
Swift app is **not established**. Phone passkeys and several other features
remain unported. See [MIGRATION.md](MIGRATION.md) for the remaining work.

## Testing without desktop interruptions

Tests use real hidden AppKit windows, process-local hit-tested clicks and
keyboard events, and native bitmap screenshots. They do not move the pointer
or activate the application. `zig build test` never installs the normal app.

```sh
zig build test -Dsnapshot=/tmp/broder.png --summary all
zig build test -Doptimize=safe --summary all
zig build test -Doptimize=fast -Dstrip=true --summary all
zig build test -Dpalette-benchmark=true -Doptimize=fast -Dstrip=true
```

See [TESTING.md](TESTING.md) for coverage, limitations, and the explicit visible
mode. Benchmark output identifies hidden versus visible presentation; view
update timings are not input-to-screen latency.
