# Testing

Use the [build prerequisites](Building.md#requirements). From the repository root,
run the browser and library suites separately or request both in one command.

```sh
zig build test -Doptimize=debug --summary all
zig build test-rui
zig build test test-rui --summary all
```

The browser suite exercises RUI views inside Origami. To focus on those views,
run `zig build test -Doptimize=debug -Dtest-filter=rui`. The separate
`test-rui` step runs the [library tests](../lib/rui/README.md#testing) without
building Origami.

The default optimization is `safe`, which keeps runtime safety checks in
optimized code; `-Doptimize=debug` keeps them and compiles faster.

## What runs

`zig build test` runs five things:

| Part | Source | Focused step |
| --- | --- | --- |
| Native tests: the app's Zig tests plus real AppKit windows and WebKit views | `src/tests.zig`, `src/app_tests.zig`, `test/native.m`, `test/fido_native.m`, `test/permissions.m`, `test/tab_snapshots.m`, `test/internal/host.m` | `-Dtest-filter=…` |
| Fixture tests: the installer, the extension package checks and the `src/ui.zig` API compile checks | `test/fixture.zig`, `test/extensions/package_main.m` | `zig build test-fixture` |
| Internal-page JavaScript: settings, history, extensions and bookmarks pages | `test/internal/ui/test.js` | `zig build test-ui` |
| Agent JavaScript: the agent server and chat page | `test/agent/test.js` | `zig build test-agent` (with the native agent tests) |
| Extension runtime: the test extension in a real WebKit extension controller | `test/extensions/runtime.m`, `test/extensions/fixture/` | `zig build test-extensions` |

Further focused steps select native tests by name:

```sh
zig build test-services -Doptimize=debug --summary all   # history, bookmarks, settings, internal routes, extension requests
zig build test-internal -Doptimize=debug --summary all   # internal pages in real WebKit views
zig build test-agent -Doptimize=debug --summary all      # agent server, HTTP bridge and chat tab, plus the agent JavaScript
```

For a single area, filter native and fixture tests by name at runtime (without
recompiling, and skipping the JavaScript and extension-runtime suites):

```sh
zig build test -Doptimize=debug -Dtest-filter=OAuth --summary all
```

Useful filters: `OAuth`, `FIDO`, `download`, `popup`, `private`, `upgrade`,
`'internal history'`, `'settings mutations'`, `'internal host'`, `agent`,
`'app link'`, `'browser menus'`, `vertical`, `'zoom input'`, `'canvas wheel'`,
`'cursor anchored wheel'`, `'WebKit location'`, `'AppKit visit'`,
`'GPU process'`, `'loses in a process swap'`, `'lost response to a form'`,
`'page controls relinquish'`, `'page focus after loading'`, `'closing playing'`
and `'tab audio indicator'`.

`zig build check` analyses the app, every native test, the fixture and its
tests without generating code, which is the quickest way to find compile
errors.

## The test fixture

`test/fixture.zig` is the one helper program the tests use. It is a single
file that knows nothing about the browser's own code, and its tests are the
fixture tests above. It runs in one of these modes:

- `serve [--tls]` serves the local test pages the native tests load, over
  HTTP or, with `--tls`, over HTTPS with a temporary self-signed certificate.
  The same server answers the FIDO transport's WebSocket at `/fido/…`.
- `app-server` stands in for `codex app-server` when the native agent tests
  start an agent.
- `js <suite>…` serves the repository and opens `test/runner.html` in a hidden
  web view, which runs the named JavaScript suites with `test/harness.js` and
  reports to the fixture. The fixture prints the results in TAP format and
  exits with the result. The agent suite talks to the fixture's fake Codex
  over a WebSocket.
- `extension-runtime <program> [--tap]` copies the test extension into a
  temporary directory, serves its pages, runs the extension runtime program
  and removes the WebKit data the program leaves behind.

Started as `Origami` it is the stand-in app the installer tests package, and
started as `codesign` it wraps `/usr/bin/codesign` so the installer tests can
make signature checks fail.

## Hidden windows

The native tests create real AppKit windows but never put them on screen. The
test app cannot become the active app, a guard blocks any attempt to show a
browser window, and every check confirms that no window is visible, key or
main. Input helpers deliver clicks and key presses inside the test process
only: no global events, no moving the pointer and no Accessibility
permission. Web Inspector, open and save panels and printing are intercepted
in the same way. Camera and microphone checks use WebKit's mock devices and
location checks replace Core Location's hardware, so macOS never asks for
permission.

To show the windows, preferably in a separate login session or a VM:

```sh
zig build test -Dvisible-tests=true --summary all
```

## Screenshots

- `-Dsnapshot=/absolute/path.png` saves the native view tree of several test
  windows next to that path. The directory must exist.
- The tab tests compare native PNGs with the baselines in
  `test/snapshots/tabs`. A failing comparison saves the actual image in
  `.build/tab-snapshot-failures`.
- `-Dtab-snapshots=/absolute/directory` exports larger tab-strip images, and
  `-Dupdate-tab-snapshots=true` rewrites the baselines after a deliberate design
  change:

```sh
mkdir -p .build/tab-snapshots
zig build test -Doptimize=debug -Dtab-snapshots="$PWD/.build/tab-snapshots" --summary all
zig build test -Doptimize=debug -Dupdate-tab-snapshots=true --summary all
```

`ORIGAMI_TAB_STYLE=underline zig-out/bin/origami` (after `zig build exe`) tries a
selected-tab style other than the default `classic`: `soft`, `contrast`,
`filled`, `underline` or `outline`.

## Extension runtime

`zig build test-extensions` builds `test/extensions/runtime.m`, and the fixture
runs it against a temporary profile. A few tab capture checks measure how far
captured sound lags behind the tab and whether it has gaps. They hold on a busy
Mac too: the test tone keeps the pace of the page's audio clock, as a tab's
sound does, and a gap is looked at again only if the test saw the Mac hold a
piece of sound up.

```sh
zig build test-extensions -- --tap
```

also listens to the real sound of the test's own GPU process for two minutes,
which macOS asks permission for the first time.

Runtime diagnostics for a real profile are under
`<profile>/Extensions/Logs/runtime.jsonl` and `<extension-id>.jsonl`, also
reachable with **Show in Finder** on `origami://extensions/`. Compatibility
results for real extensions are in the
[extension compatibility report](ExtensionsCompatibility.md).

## Fixture media

`test/fixtures/playback.mp4` is a two-second test pattern with a quiet 440 Hz
tone. To recreate it:

```sh
ffmpeg -f lavfi -i 'testsrc2=size=160x90:rate=10' -f lavfi -i 'sine=frequency=440:sample_rate=44100' -t 2 -c:v libx264 -pix_fmt yuv420p -c:a aac -b:a 32k -movflags +faststart test/fixtures/playback.mp4
```

## Phone passkeys

FIDO tests use the preserved independently generated protocol vectors, malformed
and tampered messages, a local WebSocket fixture, and hidden native WebKit views.
They do not scan Bluetooth or authenticate a real account. A real phone scan is
still required to verify hardware interoperability.

## What needs a visible session

Hidden windows get no mouse events from the window server, so these need a
person or a visible test session:

- desktop focus and activation, and the first click on an inactive window;
- system menus, dialogs, printing and fullscreen;
- drag and drop between apps, including files from Finder;
- physical keyboard and input methods, and mouse utilities such as Mac Mouse
  Fix;
- compositing effects such as glass and background blur, and animations;
- VoiceOver and keyboard navigation on the internal pages;
- extension popups with a physical mouse, signing in to an extension's service,
  and Finder selection from the Extensions page;
- macOS permission prompts and real location, camera and microphone.

When checking extensions by hand, use a separately signed test app with its
own bundle identifier, `ORIGAMI_PROFILE_DIRECTORY` and WebKit data, and never
your working browser or its accounts.
