# Testing without desktop interruptions

`zig build test-agent -Doptimize=debug` covers agent search. Node runs the
production agent server and chat-page modules (`test/agent/test.mjs`) against
`test/fixtures/fake-codex-app-server.py`, a stand-in for `codex app-server`,
through the same serialized messages the native bridge uses. The native tests
cover the loopback HTTP front door (assets, streaming, connection reuse, and
refused hosts, origins and methods) and one end-to-end run in hidden windows:
the palette offers **Ask Agent** once Codex is chosen, a private window keeps
searching, the chat tab streams a Markdown answer, takes a follow-up, stops a
running answer, survives a reload without asking again and cannot reach other
routes. The agent's process starts when the user selects the Codex result below the selected search engine. One agent process serves the chats, stops when left idle and is
replaced by one that resumes the conversation; after the server restarts on the
same port the tab reads its conversation back and continues it, and an address
without a saved conversation reports that it has ended. Closing a tab mid-answer
stops the answer, and its address still reopens the conversation. Add `-Dsnapshot=/tmp/agent.png` to save the palette row and the chat page
in light and dark. Hidden windows draw no frames, so check entry animations,
the streaming indicator and scroll following in a visible window.

`-Dagent-live=true` adds a run against the installed Codex CLI, and
`node test/agent/live.mjs "question"` does the same without the app: it asks,
restarts the server, reopens the conversation from Codex's storage and asks a
follow-up, printing how long each answer took to start. Both use your own Codex
login and quota, and leave a thread in your Codex history, so neither is part
of a normal test run. `BRODER_AGENT_DEBUG=1` logs the same timings from the
app.

`zig build test -Doptimize=debug -Dtest-filter='page controls relinquish'`
checks that select and datalist controls relinquish DOM focus when switching
tabs or opening the command palette, without changing their values or replacing
the web view. It also checks a datalist inside an opaque-origin iframe. These
hidden checks exercise the blur path WebKit uses to dismiss form popups; visible
native popup dismissal still needs a desktop check: open each dropdown, switch
tabs or invoke Command-K/Command-L, and verify the dropdown closes and can be
opened again after returning to the page.

`zig build test -Doptimize=debug -Dtest-filter='page focus after loading'`
starts loading a page, opens a new tab with Command-T or the palette with
Command-K, and lets the page focus a field after it loads. It covers autofocus,
script focus and `window.focus()`. The palette must keep the keyboard, and the
page's field must get the keyboard back when you return to the page.

Blocked popups display a four-second “Pop-up Window Blocked” notice in the
source tab, followed by a persistent Open Blocked Pop-up button. Broder receives
automatic window requests and rejects requests without WebKit's user-gesture
indicator before creating any UI. One pending request is retained per document;
opening it once uses its original request and related WebView configuration.
Navigation and tab closure discard it. Hidden native tests cover real on-load
blocking, the native button starting an attachment download, tab switching,
repeat-open prevention, notice expiration, narrow-tab hit testing, moving the
source tab between windows, and navigation cleanup in regular/private windows.

`zig build test -Doptimize=debug -Dtest-filter='app link'` covers links that
open another app, such as magnet links in a torrent app, and `-Dtest-filter=OAuth`
covers app callbacks. As in Chrome, Broder asks before a page opens an app. The
prompt names the default app, offers the other apps that open the link, can make
the chosen app the default, and can let the requesting origin skip the prompt
for that scheme. A site that follows the default app follows later changes of
default; a site with a picked app asks again once that app is removed or no
longer opens the link. `mailto:`, `news:` and `snews:` open without asking, as in
Chrome. Frames ask only from a user gesture. After a cancel, the document asks
again only from a user gesture. A background tab's request waits until the tab
is selected and is dropped if the tab navigates first. Pages cannot replace the
link behind an open prompt. A link no app opens explains itself only when the
user chose it, and a failed launch is reported. The tests replace NSWorkspace
lookups, launches and default changes with TextEdit/Preview fixtures, so no app
launches and the Mac's registrations are untouched.

`zig build test -Doptimize=debug -Dtest-filter='loses in a process swap'` covers
a WebKit fault that saved a page as a download instead of opening it, first seen
when typing youtube.com right after launch. It takes three things together: the
address reaches the site through a redirect that a page's own fetch left in
WebKit's cache (YouTube's pages fetch youtube.com on every visit), the site's
service worker is registered but not running, and the page sets
Cross-Origin-Opener-Policy. WebKit then streams the page to the old process,
which shows it without its response headers, swaps to a new process and asks
Broder about a response it no longer has. Broder used to answer "download".
Only a response can ask for that now: without one Broder loads the page again,
once, in place. The test builds that state against the loopback server and
checks that the page opens under its own response headers, nothing is
downloaded, and the two loads are one visit and one back-forward entry. A second
page sends its content a second after its headers, so the response is lost
before WebKit has shown anything and the tab still shows the page it is leaving.
The fault needs a tab that has not swapped processes for the redirect: a new
tab, or one leaving a page of the same site. WebKit only loses responses to GET
requests, so `-Dtest-filter='lost response to a form'` hands the delegate a
stand-in for a lost POST response and checks that it is cancelled without
loading again.

`zig build test -Doptimize=debug -Dtest-filter='GPU process'` covers recycling
WebKit's GPU process. On macOS 27 the GPU process can keep a closed page's
connection, and all of its IOSurfaces, after the web process exits. Closing
YouTube watch pages leaves about 200 surfaces each. At the per-client limit of
16384, video fails to decode and layers stop allocating in every tab. Broder
compares the GPU process's connection count with the web processes WebKit
reports across all process pools a few seconds after a tab closes. Connections
beyond that count are stale, and Broder terminates the GPU process when they
accumulate. It waits while a tab plays audio or captures the camera or
microphone, checking again every 30 seconds, unless the count nears the hard
limit. The tests check the policy, that connections never exceed web processes
without a leak, that a recycle mid-playback keeps the page's web process and
the video playing, and that closing a tab recycles only after playback stops.
Reproducing the leak itself needs YouTube, so the tests use lowered limits.
WebKit terminates every web process when the GPU process dies repeatedly within
a short time, so keep the suite to two recycles.

Popup window regressions: `zig build test -Doptimize=debug -Dtest-filter=popup`
exercises real WebKit `window.open()` classification, requested viewport size,
compact layout under vertical tabs, named-window reuse, opener messaging,
session storage inheritance, regular/private data-store identity, script close,
reopening, and permanent single-page presentation. Popup commands, keyboard
shortcuts, menus, links, file opens, drag targets and extension tab requests
cannot add a second page or forward a tab action to another window. Store tests
verify rejected insertions leave selection, source tabs and closed tabs intact.
Popup header tests exercise the shared contents component with live favicon loading,
pending-resource spinners, playback/pause/mute transitions and website URL
changes. Header clicks, location/palette shortcuts, menu actions and direct
palette calls cannot open an editor, including in restored blank popups.
The popup container has no capsule background, border, rounded corners, glass
or tab controls; normal tabs retain their own presentation around the contents.
Geometry tests cover zero/negative
coordinates, secondary displays, tiny and oversized windows, and default sizes.
Adversarial coverage includes NaN, infinities, maximum finite floats, negative
dimensions, overflowing feature strings, and work areas smaller than the UI
minimum. Native tests verify the final frames and controls, stale/malformed
saved-frame recovery, rejection of page-load popups in regular/private sessions,
and permitted opens under WebKit's user-gesture indicator. Browser minimums are
sized for Broder's chrome; the bounds policy follows WebCore's
`LocalDOMWindow::adjustWindowRect`, not an asserted pixel-for-pixel Safari UI match.
The profile migration test upgrades version 8 and verifies existing windows and
closed-window records remain intact. These tests use hidden native windows;
they do not claim a visible desktop interaction check.

Tests require macOS 27 with its SDK and Zig 0.17.0. Run from the repository root:

```sh
zig build test --summary all
zig build test -Doptimize=debug --summary all
zig build test -Dsnapshot=/tmp/broder-palette.png --summary all
mkdir -p .build/tab-snapshots
zig build test -Dtab-snapshots="$PWD/.build/tab-snapshots" --summary all
zig build test -Doptimize=fast -Dstrip=true --summary all
```

The default is `safe`, which keeps runtime safety checks in optimized code;
`-Doptimize=debug` keeps them with a faster development compilation cycle.

The default native integration fixture creates real AppKit windows but never
orders them onto the desktop. It sets the test application's activation policy
to `prohibited`, so it cannot take foreground focus. The production application
still presents its windows normally.

A test-only guard blocks unexpected attempts to order browser windows onscreen
and makes the isolation check fail. The checks also verify that the application
is inactive and that none of its windows is visible, key, or main. There is no
automatic fallback to visible windows. No test helper posts global `CGEvent`s,
moves the physical pointer, or requires Accessibility permission.

Production foreground requests run through `makeKeyAndOrderFront:` in tests.
A native override records the requested window and suppresses desktop
presentation, so tests can verify foreground routing without skipping that path.

## Internal pages and service checks

The aggregate `zig build test` runs native tests, frontend UI tests, UI API compile
checks, installer regressions, extension package checks and the production
extension runtime fixture. Focused lanes use the same native registry with
selected test-name filters, or run the frontend suite directly:

```sh
zig build test-services -Doptimize=debug --summary all
zig build test-internal -Doptimize=debug --summary all
zig build test-ui --summary all
zig build test-extensions -Doptimize=debug --summary all
```

`test-services` selects history, settings mutation, internal-route and extension
request tests. `test-internal` selects host and application internal-page tests.
`test-ui` runs only the Node frontend suite. `test-extensions` runs
`test/extensions/package_tests.py`, `test/extensions/run-runtime.py` and the
original exploratory `test/extensions/run.py`. Only that exploratory runner is
excluded from the aggregate command; its unresolved CSS probe is documented in
the compatibility report.

For a narrower native check, use `-Dtest-filter`. The aggregate command still
runs frontend, API, installer and extension package/runtime checks alongside
the matching native tests:

```sh
zig build test -Doptimize=debug -Dtest-filter='internal history' --summary all
zig build test -Doptimize=debug -Dtest-filter='settings mutations' --summary all
zig build test -Doptimize=debug -Dtest-filter='internal host' --summary all
node --experimental-vm-modules --test test/internal/ui/test.mjs
```

History service tests cover cursor pagination, tied timestamps, Unicode queries,
concurrent inserts/deletes, private isolation, malformed inputs and exact visit
IDs. Settings service tests cover typed dotted-key patches, sparse merges and resets,
malformed inputs, validation before writes, transaction rollback, and private/global
scope isolation. The real application test also verifies that rejected patches
leave live website zoom unchanged and successful patches update website views.
The native host fixture loads real WKWebViews to check custom-scheme assets,
JavaScript modules, CSP, page-specific method authorization, stale-document
requests and cancellation. Mocked frontend tests verify UI behavior: error and
pending states, cancellation, request bounds, literal hostile text, focus-preserving
settings updates, history pagination and stale search replies. Node.js 22 or newer
is sufficient; no npm install is needed.

The browser uses embedded assets with no development server. Signed bundles also
contain the eight HTML/CSS/JavaScript assets in `Contents/Resources/internal`, sealed
before publication. Installer tests exercise asset-only updates and reject a
changed asset in an already signed artifact. These checks test the packaging tool;
they do not by themselves prove build-cache invalidation or real desktop usability.

For a visible app smoke test, check keyboard navigation and VoiceOver on all
internal pages; changing settings across related windows; private labels and
profile-folder restrictions; long history searches and Load More; native-folder-
picker cancellation; tab moves, close/reopen and restart restoration. For
extensions, check the Chrome Web Store → native Add to Broder → permissions review
flow, toolbar popup placement/focus, website context-menu actions, options,
management and log-file Finder actions, and absence of
extension actions on private/internal/local-file pages. Hidden tests do not
verify VoiceOver, visible popup placement or system-dialog interaction.

Extension package tests exercise signed CRX3 parsing, publisher/identity checks,
archive validation and permission filtering using generated fixtures. The
production runtime fixture installs original local test assets in a temporary
profile and checks consent tokens, content/background messaging, toolbar actions,
options, reviewed context-menu permissions and create/update/click/remove behavior,
isolation, disable/enable and registry reload. Diagnostic checks cover redaction,
rotation, file permissions, unsafe file rejection, error notifications and restart
persistence. Frontend checks cover literal log paths, ID-only Finder requests,
unavailable paths, private hiding and pending re-enable/cancellation states. The
re-enable checkbox reflects the persisted request while Options remains disabled
until restart activates the context. Persistent lifecycle tests preserve an
install counter and sentinel through normal fresh-controller startup. If startup
reaches four seconds, the runtime refuses existing-context restoration, preserves
the pending enabled state and reports a restart/retry error. This prevents loading
outside the engine's five-second restoration window.
It does not download a third-party package
during the aggregate test.

Opt-in live-store smokes download the current Dark Reader or Are.na package into
a temporary isolated profile, verify it and install after the test's explicit
consent step. Dark Reader checks styles and popup execution; Are.na checks its
context menu, toolbar action and embedded overlay iframe shell without signing in:

```sh
python3 test/extensions/run-runtime.py --store
python3 test/extensions/run-runtime.py --arena
```

These network-dependent smokes are excluded from the aggregate and `test-extensions`
commands. Exact tested versions, results and limits are recorded in
[docs/extensions-compatibility.md](docs/extensions-compatibility.md). The separate
visible Are.na check saved one Example Domain block in an authenticated session.
A visible link-context-menu check captured the IANA target and source without
saving again, and the card's Finder action selected the correct extension log.
The hidden runner does not establish authenticated saving, visible focus or
accessibility. A separate visible fixture-popup check reached keyboard focus with
Alt-Tab and activated its counter twice with Space: 0 → 1 → 2, with the popup
still open. Escape closed it and reopening preserved 2. Disable/re-enable showed
the restart notice; restarting the isolated test app preserved 2 again. The app
was then closed. Mouse automation delivered its event to the owner browser window
and triggered outside-click handling, so physical popup mouse interaction remains
unverified. On macOS
27.0.1 the runtime tests assert that compiled-out sidebar APIs remain unavailable
with a compatibility warning. The guarded future-engine sidebar branch has not
been exercised on that system.

For runtime diagnostics, use **Show in Finder** on `broder://extensions/` or inspect
`<profile>/Extensions/Logs/runtime.jsonl` and `<extension-id>.jsonl`. Each rotates
at 2 MiB with one `.1` predecessor; the directory uses mode `0700`, files `0600`.
Logs capture lifecycle and WebKit context errors, not all console/network traffic.
Common secrets and URL query/fragment payloads are scrubbed; do not treat this as
a guarantee that arbitrary extension error text contains no sensitive data.
Use inspectable extension contexts in Web Inspector for deeper investigation.

## Extension computer-use regression checklist

Every bug found through computer use must get a regression at the lowest layer
that reproduces the failure, plus a visible check for any behavior that layer
cannot establish. Assert the observable result and the isolation boundary, not
just that a callback ran. Keep the reproduction, automated test location and
remaining desktop check together here. A DOM `.click()` is not evidence of native
mouse routing; a hidden extension shell is not evidence of authentication or saving.

### Setup and result recording

1. Build the current revision and run `zig build test -Doptimize=debug --summary all`.
   Record the revision, dirty-tree status, macOS/WebKit/SDK versions, build mode
   and test output. Use the normal native target.
2. Run a separately named and signed test app with its own bundle identifier,
   `BRODER_PROFILE_DIRECTORY`, persistent WebKit data and controller identity.
   A different profile directory alone does not isolate WebKit's default data
   store. Keep the same test identities through restart checks. Do not restart
   the user's working browser or copy its cookies, storage or account data.
3. Use an ordinary HTTP(S) page with a known title and link destination. Record
   both values before testing. Use an original popup counter fixture with a
   visible counter backed by `storage.local`; Are.na has no `default_popup` and
   cannot substitute for this fixture. Record each extension's ID, version and
   package hash. A new store version needs a new result.
4. Authenticate only with credentials authorized for the test service. Keep them
   out of commands, fixtures, screenshots, transcripts and logs. Use a designated
   existing test channel and record any block created for later cleanup.
5. For each case below, record **PASS**, **FAIL**, **BLOCKED** or **NOT RUN**, the
   observed result, and sanitized evidence. Poll for the stated result with a
   bounded timeout; do not use fixed sleeps or repeat a mutation blindly. After
   unexpected behavior, capture the current UI and relevant log before retrying.
   A corrected retry does not erase the original failure.

### Cases and acceptance criteria

| ID | Reproduction | Required result | Automated coverage and remaining desktop check |
| --- | --- | --- | --- |
| EXT-01: startup and action | Install Are.na from its Chrome Web Store listing through Add to Broder and the permissions review. Open the known website and invoke its toolbar icon. Repeat after switching from Extensions to the website, and with the browser initially inactive. | Background initialization completes without the `contextMenus.removeAll` error. The action targets the selected regular tab and renders the Are.na panel, rather than an empty frame or `Tab URL not found`. | `test/extensions/runtime.m` covers context-menu APIs, popup-free actions, owner-tab focus and authorized extension subframes; `run-runtime.py --arena` covers the live signed package and overlay shell. Visible placement and usable panel controls still require this check. |
| EXT-02: authenticated save | Sign in through Are.na's panel, select the designated channel and submit the known page once. Wait for completion before any retry. | Done is shown, exactly one block is created, and its link/title/source match the submitted page. Record the block URL without recording credentials. | The hidden Are.na smoke deliberately does not sign in or save. This is a live-service desktop check; a shell load cannot mark it passed. |
| EXT-03: link context menu | Close the current panel. Right-click the known link, select Add to Are.na and activate it. Inspect the resulting capture, including Edit, then cancel without saving. | The command appears once alongside Broder's native link commands. Its callback runs once; the capture uses the clicked link destination and the containing page as source. Opening/rebuilding the menu again does not lose native targets or duplicate entries. | `runtime.m` covers menu create/update/click/remove and callback identity; the native web-menu test covers preserved native items/targets. Actual WebKit hit-test payloads and copied-menu dispatch are checked here. |
| EXT-04: popup input and dismissal | Open the counter fixture on a regular tab. Click Increment twice with a physical mouse. Separately focus the control with Option-Tab and activate it twice with Space. Close with Escape, reopen, click outside, reopen, and switch to another app. Repeat from an initially inactive browser. | Each activation increments exactly once and leaves the popup open. Closing/reopening preserves the last value. Escape, an outside click and app deactivation dismiss it. Focus returning from the owner to the popup does not prematurely close it. Record mouse and keyboard results separately. | `runtime.m` and `fixture/runtime-popup-regressions.js` cover the DOM/storage/worker round trip, focus handoff, delayed focus loss, stale close notifications and observer cleanup. Native mouse delivery, placement and keyboard focus remain desktop checks. If automation sends the event to the owner window, record mouse as BLOCKED, not PASS or proof of a product defect. |
| EXT-05: disable, pending enable and restart | Record the popup counter. Disable the extension, then re-enable it. Cancel that pending enable once by turning it off, then enable again and restart only the test app. | Disable removes its action and closes extension views. Re-enable shows Enabled after restart, no action or running context, and disabled Options. Cancellation persists as disabled. After restart the action works and the counter is unchanged; no fresh-install welcome/reset occurs. | Persistent lifecycle checks in `runtime.m` assert the original install count and sentinel survive, including a deliberately expired startup window that must leave zero loaded contexts and request another restart. UI tests assert pending/cancellation behavior. Verify visible state and the actual restart here. |
| EXT-06: diagnostic files and Finder | On `broder://extensions`, compare manager and per-extension paths. Reveal each in Finder. Trigger a controlled missing-worker error in a disposable fixture, refresh the page and inspect its log. Restart and inspect again. | Finder selects the exact displayed file in the test profile. The error survives restart with extension identity and timestamp. Common credential forms are redacted. A missing/unwritable log shows an unavailable state or actionable error, not a false success. | Runtime diagnostics tests cover real WebKit errors, persistence, rotation, permissions and unsafe files. UI tests cover literal paths, ID-only reveal requests, unavailable paths and errors. Finder selection itself requires this desktop check. Logs are lifecycle/context-error diagnostics, not a complete console trace. |
| EXT-07: private and internal boundaries | With a regular extension panel/popup open, switch to Settings or History, then open a private window and its Extensions page. Return to a regular website. | The native popup/sidebar closes on internal/private selection. Internal pages cannot invoke extension actions; private windows have no extension icons, running extension content or diagnostic paths/reveal controls. Returning to regular browsing restores usable actions without exposing private tabs. | `runtime.m` checks private/internal/file adapters, grant revocation, iframe denial and separate extension storage; internal-host/UI tests check bridge authorization and private log hiding. Verify visible window transitions here. Are.na's injected website overlay is distinct from a native popup. |
| EXT-08: sidebar capability | Install a disposable fixture requesting a sidebar and invoke its sidebar action on the tested engine. | On an engine without the API, show a compatibility warning, deny the capability and leave no empty pane. On a capable engine, separately verify open/close, content interaction, reserved layout space, tab/window changes and private/internal teardown. | `runtime.m` branches on actual capability. Passing the unavailable branch does not validate the supported branch. An Are.na overlay does not prove `sidePanel` support. |
| EXT-09: false storage quota | Run `python3 test/extensions/run-runtime.py --storage-quota` using the original disposable fixture. It writes small Unicode values and replaces them with shorter values, compares selected/all-key UTF-8 sizes, tests exact and excessive quota boundaries, then restarts with a legacy quota flag. | Small replacements must succeed without an unlimited grant; totals must agree; excessive writes must fail without partial changes. The old manager toggle is absent, its request is rejected, and restart removes its legacy flag/grant while preserving the install counter and sentinel. | `fixture/storage-quota-regressions.js` is a strict engine conformance regression and currently fails against system WebKit. Default `runtime.m` covers removal and migration without masking that engine failure. UI tests check that even an old snapshot cannot restore the bypass control. Report these separately; removing the workaround does not fix the original bug. |
| EXT-10: Unicode store listing | In the isolated app, search the Chrome Web Store for mymind and open extension `nmgcefdhjpjefhgcpocffdlibknajbmj`. Its listing slug contains a percent-encoded em dash (`mymind-%E2%80%94-an-extension-for`). Repeat with a direct listing URL, then return to search. | Search has no Add to Broder button. Once the listing finishes loading, the native button appears and opens the mymind permissions review. Cancel leaves the extension uninstalled. Returning to search hides the button and restores toolbar width. Google's own disabled Add to Chrome button is separate. | `package_tests.py::PackageTests.test_unicode_listing_names_preserve_strict_origin_and_path_boundaries` accepts raw/encoded Unicode on current and legacy store hosts while rejecting encoded separators, malformed escapes and control characters. `runtime.m` verifies search → actual mymind listing → search toolbar visibility, enablement and width. The live package smoke verifies publisher proof and metadata without executing extension code. Actual search navigation, button click and cancellation remain desktop checks. |
| EXT-11: shared glass toolbar capsule | In an isolated native window, show two extension actions and the management control in light and dark appearances. Compare the capsule's top and bottom edges with a 30-point tab. From an inactive window, physically click one extension, then the other; open and dismiss the management menu. Resize narrow and wide, and open a store listing. | All controls share exactly one glass capsule, 30 points high at y=5 in the 40-point strip, with 20-point icons centered inside borderless buttons. There are no individual glass circles. Each click dispatches exactly once to the chosen extension. Narrowing hides overflow actions and shrinks the capsule around the menu; widening restores them. With insufficient room even for the menu, hide the capsule. A disabled extension must not disable the menu. Add to Broder and the menu share the same capsule without overlapping. | `runtime.m` verifies the shared parent, exact tab-height geometry, independent native hit targets in an attached view hierarchy, disabled-action isolation, store controls and narrow/empty/wide resizing. The follow-up passed all 110 runtime checks. A separate native preview using the production toolbar passed visual checks for a single capsule aligned with sample tabs in both appearances, a physical mymind fixture click from an inactive window (counter 1), an Are.na fixture click (counter 2), and menu open/dismiss. Those original fixture actions do not run third-party extensions or establish popup content behavior; EXT-04 covers popups separately. |

| EXT-12: mymind cookies and isolation | In a separately signed app with fresh WebKit/profile data, load mymind 3.3.0 (or record the replacement version/hash) with its reviewed `cookies` and `https://access.mymind.com/*` permissions. Stay signed out. Open Example Domain and physically click Save to my mind. Inspect `broder://extensions`, then open a private window and the same website. | The action shows mymind’s sign-in notice; there is no undefined `browser.cookies.get` exception. A signed-out `401` is expected. The manager no longer lists cookies as unavailable. Internal pages disable the action; private windows have no extension action. Never copy user cookies to the test profile. | **PASS** on 2026-10-21: native click reached the sign-in notice, logs had no missing API exception, manager/internal-page/private-window checks passed. Authentication and account saving are **NOT RUN**. `runtime.m::TestCookies` and `fixture/cookie-regressions.js` cover worker and extension-page cookie reads, Secure/HttpOnly values, CRUD, host filtering, unreviewed permission denial, and private-store isolation with synthetic cookies. Default runtime: 119 checks passed. `run-runtime.py --cookie-events` is a separate strict engine check: 23 checks, one failure because WebKit omits changeInfo; it must remain nonzero on that engine. |

| EXT-13: shared extension match patterns | Run `python3 test/extensions/package_tests.py` and `python3 test/extensions/run-runtime.py`. The original fixtures exercise main/worker parsing and restore enabled extensions with malformed, non-web or undeclared grants, including a valid grant followed by an invalid one. | Preparation and restoration use identical canonical grants and native URL matching. IDN, case, IPv6, wildcard schemes and encoded paths remain consistent. Optional/excluded patterns add no grants. Invalid input produces an error, no partial review token and no loaded extension context; restoration preserves the package and records `permissions.invalid`. | **PASS**: 16 package/pattern tests and 131 runtime checks. Aggregate `zig build test -Doptimize=debug --summary all`: nine steps passed, including 114/114 native tests. Normal native build installed and signature verified. The same matrix covers manifest host/optional/content/exclusion lists and reviewed grants. Read-only checks of installed Are.na 2.14.3 and mymind 3.3.0 manifests/reviewed grants also passed. This refactor adds no UI interaction; previous authenticated-save observations remain separate. |

| EXT-14: Chromium APIs and Fireflies | Run `python3 test/extensions/run-runtime.py`, then the opt-in `python3 test/extensions/run-runtime.py --fireflies`. In a separately signed app with a fresh profile, open a website tab, add Fireflies from its store listing, and install it from the Extensions page. Click its toolbar action on the website tab, choose **Continue with Google**, sign in, then join a Google Meet call. | Installation records no error in `broder://extensions/`: no "Tab not found" and no missing `OnInstalledReason`. The welcome page opens in its own window. The sign-in opens in a pop-up window showing the page's address, with no new tab in the browser window; it closes by itself once the account is chosen, and the popup then shows the signed-in state. Closing the sign-in window instead leaves the extension signed out without an error. In the call, the Fireflies panels appear and a recording starts. | **PASS** for the automated part on 2026-11-26: 158 runtime checks cover the empty tab reported for an internal page, the worker loader, every added API with its Chromium error text, and both address schemes; the live run passed for 7.0.1 as recorded in the [compatibility report](docs/extensions-compatibility.md#chromium-apis-webkit-lacks-and-fireflies). The visible part, from signing in onward, is **NOT RUN**: it needs an account and a call. |

### Completion and cleanup

Save a result row for each case with its build/extension versions and input method.
Link any new failure to its regression test before marking it fixed. Run the
affected automated lane after the fix, then repeat the original visible
reproduction; run the aggregate suite before delivery. Keep blocked cases and
untested engine branches explicit in the handoff instead of reporting that all
extension behavior works.

Close the isolated test app and only the Finder windows created by the test.
Remove its test-owned app/profile/WebKit stores, clear temporary credential
variables, and leave the user's credential file and working browser untouched.
Report created remote test blocks; do not silently delete account content.
Retain only sanitized test evidence. The latest scoped outcomes, including the
popup mouse-routing limitation, are recorded in
[the compatibility report](docs/extensions-compatibility.md#visible-popup-input-check).

## Clicks and keyboard input

`test/native.m` provides process-local input helpers:

- `broder_test_click(reference, x, y, expected, modifiers)` converts view-local
  coordinates, performs the real content-view hit test, and rejects a target
  outside the expected control's subtree. Standard buttons enter native
  `NSCell` mouse tracking directly: newer AppKit uses gesture dispatch that
  unordered windows do not receive. Custom mouse handlers, including tab
  dragging, still receive mouse-down through the actual hit responder. Mouse-up
  is queued inside this application's event queue; copied events are matched by
  contents with a microsecond timestamp tolerance. This exercises mouse
  tracking rather than invoking an action or using `performClick:`. Each test
  must also assert the resulting state.
- `broder_test_key(window, characters, modifiers, keyCode)` dequeues a local key
  event, tries the window's key-equivalent handling, and otherwise sends it to
  the first responder. Native field editing and its change/command delegates
  run, including live palette filtering and arrow-key selection.
- `broder_test_desktop_isolated()` checks the presentation guard and window/app
  state. Input helpers also run this check after dispatch.

The integration test covers clicks on the palette's Return keycap and action
label, Command-click opening in the background, the tab close slot, Escape,
and native menu routing. It verifies typing through the real field editor,
arrow selection, Cmd+L/T/W and preserved view identities. Internal-page behavior
is covered by the service, host and frontend checks above. WebKit still loads
local HTML, evaluates JavaScript, and fetches
favicon fixtures through the production URL session.

The direct-video regression opens `/playback.mp4` as the top-level document in
regular and private windows. It checks native video controls, decoded frames and
automatic playback, then downloads the same MP4 through the context-menu download
delegate and compares the saved bytes with the fixture. WebKit's media-document
handoff (`WebKitErrorDomain` 204, “Plug-in handled load”) must leave the player
intact; the failure-page regression also explicitly checks that this status is
ignored alongside canceled loads and navigation-policy interruptions.

The media-close regression streams a local H.264/AAC video through the loopback
server, verifies advancing video frames and WebKit's audible state, then closes
the selected tab, a background tab through its close button, or its window in
regular and private sessions. A retained WebView models outstanding native work:
closing must still dispose of the page, clear audio, stop script heartbeats, and
reject further JavaScript execution. A surviving tab must remain usable.
`test/fixtures/playback.mp4` is a generated two-second test pattern and quiet
440 Hz tone (played at 1% volume); no external media service is required.
Recreate it with:

```sh
ffmpeg -f lavfi -i 'testsrc2=size=160x90:rate=10' -f lavfi -i 'sine=frequency=440:sample_rate=44100' -t 2 -c:v libx264 -pix_fmt yuv420p -c:a aac -b:a 32k -movflags +faststart test/fixtures/playback.mp4
zig build test -Doptimize=debug -Dtest-filter='closing playing' --summary all
```

The audio-indicator test uses the same video and WebKit's real audio-state
notifications. It checks pause/resume, mute/unmute, zero volume, playback ending,
background tabs, moving between windows, and iframe Web Audio followed by
navigation, in regular and private sessions. Native layout checks keep the
speaker to the right of the favicon and close control even on crowded strips;
its slot still selects the tab. Accessibility values describe audio and loading.
Run with `-Dtest-filter='tab audio indicator'`; `-Dsnapshot=/tmp/broder` also
saves `.regular-audio.png` and `.private-audio.png` tab-strip images.

New-tab checks exercise both `⌘T` and the plus button in regular and private
windows. Each creates a selected, persisted tab immediately, with an embedded
native palette and no WebView or WebKit observer. Tests cover draft restoration
after switching and moving tabs, Escape clearing the draft, and navigation
creating a WebView without changing the tab or its controls. The embedded and
overlay palettes must have identical window coordinates at normal and narrow
sizes, with every result row clear of the scrollbar's gutter. `-Dsnapshot` also exports `.regular-new-tab.png` and
`.private-new-tab.png` views.

The long-address regression opens a URL several times wider than the input with
Cmd+L at normal and narrow window sizes. It checks the native insertion point's layout
against the input bounds after every left/right arrow, endpoint shortcut, and
edit at either end. It also verifies horizontal scrolling and the exact edited
text. The test never scrolls the editor itself. Bounded polling waits for native
scroll animation and layout instead of using fixed sleeps.

Context-menu checks call the registered WebKit delegate with native menus and
hit-test fixtures. They verify the two link actions, retained URL/owning tab,
native editing and Inspect Element item identity, and Back/Forward ordering and
enabled states. Image, video, and audio fixtures check visible, enabled URL-copy
items on standalone and linked media, exact copied URLs after another hit/tab
selection, and preserved native items. Copy dispatch uses a private pasteboard
without changing the user's clipboard. Temporary local pages exercise actual
back/forward navigation. The larger new-tab icon is also clicked through its real
native button.

The new-window focus regression dispatches the real link menu action inside
AppKit's event-tracking run-loop mode. It requires foreground presentation to
wait until tracking finishes, then target the destination window without
waiting for navigation to complete. Loopback fixtures cover ordinary links,
redirects, and held subresources in regular and private windows. A window closed while its
presentation is queued must stay closed and leave a later request in front.
These checks verify native presentation requests and ordering; actual desktop
focus and mouse-driven menu dismissal still need a visible-session check.

The `OAuth` native tests use loopback servers and real WebKit views in regular
and private windows. HTTP 301/302/303/307/308 redirects and JavaScript
`location.href`, `assign`, and `replace` reach a callback on a different host
and port, preserving encoded query values and fragments. App callback tests
exercise HTTP and JavaScript redirects, modifier-clicks, direct popups and
initially blank popups. A temporary NSWorkspace override records handoffs and
supplies one fixture app handler without launching an app or changing URL
registrations. Policy checks reject app launches for subframe navigations,
downloads, internal URLs and extension URLs; unregistered schemes never launch an app.
These fixtures do not sign into a live OAuth provider.

The 303 fixtures also start on an already loaded HTTP or HTTPS provider page,
redirect GET and POST requests to `http://127.0.0.1:<port>/callback`, and verify
the callback receives a GET with the original encoded `state`, `iss`, and `code`
values. The TLS fixture uses a temporary certificate trusted only by its test
delegate; it never changes system trust. Connection refusal and dropped responses
must replace the provider document with an error page at the callback URL,
preserve the provider's history entry, and let Reload retry the callback.
Cancellation and download-policy interruptions do not produce error pages.
String-only error URLs and HTML in error descriptions are covered as well.

The Develop-menu shortcut loads and connects WebKit's real inspector frontend.
A test-only guard on its native window suppresses presentation; the test refuses
to open the inspector unless that guard is installed. It checks a separate
inspector window, unchanged page viewport and JavaScript time origin, closure
on tab disposal, and continued desktop isolation. The real inspector frontend
opens a resource through its native host callback into a Broder window; additional
checks verify that a moved private tab's inspector keeps its browsing session.

The `browser menus` native tests exercise live tab/window titles, selection
checkmarks, tab reordering, more than nine tabs, private windows, closed targets,
and numbered shortcuts. Open File uses the real `NSOpenPanel` configuration and
completion ABI with presentation intercepted, checking multiple files,
cancellation, originating-window routing and a late reply after window closure.
Save tests use real WebKit archive creation and inspect the resulting on-disk
Web Archive: changing the page while the dialog is pending cannot change the
captured document, and cancelling cannot overwrite the file. Print tests create
the real WebKit print operation and intercept only its modal presentation.
Redo and Use Selection for Find run against a real editable WebKit document.
Physical printing, PDF output from the system panel, Hide/Minimize and fullscreen
transitions remain visible desktop checks.

Modifier-dependent actions read `NSApp.currentEvent.modifierFlags`, not the
physical keyboard's global state. A modifier held while using another app does
not change the test's synthetic click.

The keyboard fixture reproduces a slideshow that navigates on `keyup` while
leaving `keydown` uncanceled. Native events verify left/right navigation, page
`preventDefault()`, first-character typing and cursor editing in both input and
contenteditable fields, and Cmd+L into the native palette. A temporary test probe
counts superclass `NSWindow.keyDown:` fallbacks without sounding alerts. The
test also calls the final window fallback directly, since WebKit's asynchronous
event resend to a hidden window depends on AppKit's window routing. This checks
the beep-producing fallback path, without recording system audio.

The zoom regression runs as part of `zig build test`. For a focused native run,
use the existing test filter:

```sh
zig build test -Dtest-filter='zoom input' --summary all
```

`zoom-input.html` is a scrollable document with passive wheel observers and
optional application zoom handlers. The same matrix runs in regular and private
windows with handlers canceling input or leaving it unhandled. It covers a
single native key-down/up pair for **⌘=**, **⇧⌘+**, **⌘−**, and **⌘0**; detented
Command-wheel with Mac Mouse Fix disabled; phased precise wheels; and native
magnify begin/change/end bursts, which simulate Mac Mouse Fix's enabled mapping.
The utility itself need not be running. Tests cover both zoom directions and
nested scrolling containers, and require ordinary wheels to actually scroll.
Trusted DOM events, application zoom, browser zoom, saved preferences and rendered
pointer anchoring are checked independently. The original implementation fails
both the keyboard and raw-wheel cases in this matrix.

The same keyboard shortcuts also run against an actual local HTML file, including
page cancellation, in regular and private windows. Local document zoom must not
write website preferences or affect another local tab. Zooming a website must
preserve the local tabs' independent zoom levels, and Actual Size resets only
the targeted local document.

The input harness preserves the target NSWindow on key events so WebKit's real
asynchronous resend through NSApp reaches the hidden window. It never manually
replays a shortcut or invokes a zoom fallback. For wheel events, BroderWindow's
production `sendEvent:` runs first. Only the NSWindow superclass dispatch for
unordered windows is replaced with delivery to the actual native hit responder,
matching the click harness's WindowServer boundary. This also lets ordinary
scrolling act as a positive control. No global input is posted.

The additional `canvas wheel` regression retains Figma's fixed canvas, passive
observers, wheel cancellation and Safari gesture handlers. Normalized raw wheels
and remapped pinches must reach its trusted DOM gesture handlers, change canvas
zoom, and leave browser magnification, viewport scale and saved website zoom
unchanged. It also covers cancellation and switching input types during gesture
setup. The `cursor anchored wheel` regression uses real WebKit snapshots to
locate a colored marker within two points of the pointer, tests zoom limits,
toolbar/palette exclusion, popup configuration, consecutive gestures, and reset
during pending setup/commit. These tests dispatch all wheel input through the
window rather than calling the zoom implementation directly.

JavaScript exists only in test pages and assertions for this feature. Production
routing normalizes magnification input and lets WebKit decide DOM cancellation
versus browser zoom. Physical hardware and a real mouse utility still benefit
from a manual smoke test; hidden input does not test the utility's event tap.

## Website permissions and location

```sh
zig build test -Doptimize=debug -Dtest-filter='WebKit location' --summary all
```

The location regression checks the registered WebKit callback, opens Broder's
real permission dialog from `navigator.geolocation`, accepts its native Allow
button, and checks exact coordinates from both `getCurrentPosition()` and
`watchPosition()`. The test uses Broder's production provider registration and
Core Location delegate bridge. Only the `CLLocationManager` hardware boundary
is replaced; the test never installs a substitute WebKit provider or requests
the Mac's location. Removing production provider registration must reproduce
the original `TIMEOUT` instead of coordinates. A saved website denial must
return `PERMISSION_DENIED` from both APIs.

System-source tests cover first-use authorization, denied authorization,
disabled services, source failure, transient `LocationUnknown`, high accuracy,
and stopping updates after completion and navigation. Unavailable system
sources must report `POSITION_UNAVAILABLE` rather than time out. Physical
location acquisition and macOS privacy prompts still require testing the
signed app on a real Mac.

Camera and microphone checks use WebKit mock capture devices for real
`getUserMedia()` calls. No system privacy prompts or real devices are used.
Native delegate completions cover Ask, Allow, Block, Not Now, combined media
requests, cancellation on navigation/tab selection/window closure, insecure
origins, and background tabs. The same checks run in regular and private
windows. Permission queries must reflect saved defaults and site overrides
without writing sites to the profile. WebKit's privacy masking can return
`prompt` before the corresponding feature has actually been requested.

These tests dispatch native permission-button actions directly. For the live
JavaScript calls, a test-only window visibility override lets WebKit process
foreground-only APIs while its host window remains unordered and protected by
the presentation guard. The override is removed before checking desktop
isolation. This verifies browser integration, not real location accuracy or
hardware/system authorization.

## Screenshots and benchmarks

`-Dselection-snapshots=/absolute/directory` writes the selected-tab design
previews (`classic`, `soft`, `contrast`, `filled`, `underline`, and `outline`). Each uses the native
tab cells with either the left or right tab selected, in dark and light
appearances. These fixtures also check selected surfaces and native click
handling. The directory must already exist:

```sh
mkdir -p .build/tab-selection-previews
zig build test -Dselection-snapshots="$PWD/.build/tab-selection-previews" --summary all
```

To try a version in a separately launched executable, build with `zig build exe`
and run `BRODER_TAB_STYLE=underline zig-out/bin/broder`. Accepted values are
`soft`, `classic`, `contrast`, `filled`, `underline`, and `outline`. The default is
`classic`: the original native text colors, with the selected tab in a glass
capsule on the supported macOS versions and the other tabs bare favicon and title,
edge to edge.
The other styles remain opt-in previews.

`-Dsnapshot=/absolute/path.png` writes the real native view tree to a bitmap,
plus `.tab.png` and `.command.png` variants. It does not capture the desktop or
require a visible window. The parent directory must already exist.

The tab regressions compare native 1× PNGs against checked-in baselines in
`test/snapshots/tabs`. The cases cover 2, 4, 12, and 24 tabs, 680- and
1180-point windows, and loading/loaded favicons in light and dark appearances.
Loading is also captured on inactive and blue selected tabs.
The actual drag ghost has light/dark screenshot baselines too. Its pixel checks
require transparent capsule corners, a translucent body, and an opaque favicon.
The loading images crop to the tab itself so a missing ring or incorrectly sized
favicon is a meaningful fraction of the comparison. Small per-channel drawing
noise is tolerated; more than 0.5% changed pixels fails the test and saves the
actual bitmap in `.build/tab-snapshot-failures` (or the tab-snapshots directory).

`-Dtab-snapshots=/absolute/directory` also exports larger native tab-strip PNGs,
including insertion and file-drop fixtures. The directory must already exist.
To review and deliberately update baselines after a design change:

```sh
mkdir -p .build/tab-snapshots
zig build test -Doptimize=debug -Dtab-snapshots="$PWD/.build/tab-snapshots" --summary all
zig build test -Doptimize=debug -Dupdate-tab-snapshots=true --summary all
```

`-Ddrag-snapshots=/absolute/directory` saves the production ghost PNG separately
at each drag stage, alongside offscreen window scenes and an HTML report in
`latest/index.html`. The `glass-ghost` scenes capture both light and dark ghosts.

Geometry checks also assert equal widths, every tab and New Tab fitting inside
the strip, title hiding in crowded tabs, selection and close hit targets, stable
control/WebView identities, resizing, and source-relative link insertion.
Pure layout cases include up to 1,000 tabs. Reorder and cross-window drag tests
use the current fitted widths and verify both edge targets without scrolling.
New-tab checks verify icon-width expansion and the delayed title reveal.

The `vertical tabs` tests also verify the header's selected-tab context menu,
menu ownership after reordering and across windows, and palette searches and
execution of the applicable **Switch to Vertical/Horizontal Tabs** command.
Run with `-Dtest-filter='vertical'` for these focused checks.

A loopback fixture holds a real WebKit subresource until the test releases it.
Loading observation must show a 12-point favicon inside the spinner, clear the
spinner on completion and cancellation, and grow the favicon to 16 points. A
second tab from the same origin must show the cached image before its first
frame and retain it through loading and cancellation. The favicon uses its own
layer with a fixed center anchor. Rendered pixel checks sample
the pop's keyframes and intermediate scales, including its slight overshoot,
to verify the icon's center and full size. A transparent circular mask clips
only the loading square's corners; checks verify clearance from the spinner
without reducing the square's width or height.
Origin-cache tests also cover session isolation, normalized origins, eviction,
and the bounded origin map without retaining evicted image pixels. The
loading and loaded screenshots then use a fixed favicon and title for stable
pixel comparisons. These tests verify animation configuration, rendered samples,
and endpoint pictures; they do not capture WindowServer animation frames. All
windows remain hidden by default.

`-Dpalette-benchmark=true` also keeps windows hidden by default. Its output
identifies the presentation mode with `PALETTE_MODE`. Rendering measurements
cover view updates and `displayIfNeeded`; they are not input-to-screen latency.
Do not compare hidden-window rendering timings directly with older visible-window
measurements. Query-only timings have the same work in both modes.

## What still needs a visible session

Unordered windows do not receive normal WindowServer mouse dispatch. The helper
deliberately starts at the real hit-test responder. These tests do not prove
desktop focus/activation, the first-click behavior of an inactive window,
system menus/dialogs, drag-and-drop between apps, physical keyboard/IME behavior,
or trusted mouse input in web pages. Native bitmaps verify layout and drawing;
they do not reproduce desktop compositing, backdrop blur, or all active-window
appearance effects. AppKit/WebKit still require a macOS graphical session.

For deliberate foreground smoke tests, preferably in a dedicated macOS login
session or VM, explicitly opt in:

```sh
zig build test -Dvisible-tests=true --summary all
```

This option shows windows and can interrupt desktop work. It does not turn local
input helpers into full WindowServer end-to-end input. The old Swift test targets
have been removed with the implementation. The current suite does not establish
full parity with the former Swift application. See [README.md](README.md) for
feature limits and [MODERNIZATION.md](MODERNIZATION.md) for planned work.
The test runner reports the current native test count; frontend tests, API compile
checks, five signed installer regressions and extension package/runtime checks
run alongside it.

Relevant Apple APIs: [activation policy](https://developer.apple.com/documentation/appkit/nsapplication/activationpolicy-swift.enum/prohibited),
[local event queue](https://developer.apple.com/documentation/appkit/nsapplication/postevent(_:atstart:)),
[native mouse tracking](https://developer.apple.com/documentation/appkit/nscell/trackmouse(with:in:of:untilmouseup:)),
and [view bitmap rendering](https://developer.apple.com/documentation/appkit/nsview/cachedisplay(in:to:)).

## Profile and installer regression checks

The original schema is retained in `src/fixtures/profile_v3.sql`. A migration
test seeds all 14 tables and compares every row before and after opening the
profile with the new implementation, including download resume blobs, saved
windows/tabs, history, filters, permissions, and settings.

Installer tests build tiny signed C fixtures in temporary directories. They
exercise the actual Zig packaging tool and check bundle identity, URL schemes,
icon bytes, all eight internal assets, macOS 27 bundle metadata, cached-file hashes,
asset-only signature updates, tampered-asset rejection, and replacement of a
running executable without overwriting its mapped pages. They never install to
the normal application path.


## Private-window isolation

Private-window checks run in the hidden native test suite. They exercise the
`⇧⌘N` shortcut, separate private roots, inherited child windows and pop-ups,
parent-before-child closure, and moving a live WebView without losing its DOM
or local storage. Real WebKit cookie stores prove isolation from regular
browsing and other private roots. History and closed-tab reopening remain active
in the temporary database; a separate disk-profile test reopens the disk file
and verifies that private records did not reach its tables.
Window restoration checks preserve tab order, selected tab, frame, and tab
source links. Native checks cover the shared `⇧⌘T` shortcut, File menu entries,
palette commands, and restoring after the last regular window closes.

Downloads use the loopback `browser-server.py` fixture and a temporary directory.
The attachment fixture serves renderable text with `Content-Disposition:
attachment`. Real page JavaScript exercises attachment links, `<a download>`,
generated blob/data URLs, and `fetch()` followed by a blob download. Checks verify
exact saved bytes, unchanged source pages, and opening/focusing one Downloads
tab in regular and private windows. Slow downloads update existing native
progress controls and byte labels without replacing the page. Process-local
clicks exercise Cancel, Retry, and Clear Finished in the manager.
Context-menu regression checks deliver real image transfers through WebKit's
separate registered download callback, checking saved image bytes, filename
collisions, and opening/refocusing Downloads in regular and private windows.
The tests check actual saved contents, completion routing, retry through a
nonpersistent WebView, and preservation of saved files after private closure.
Additional lifecycle tests deliver cancellation/retry callbacks after their
manager and database have been destroyed. Private-page fixtures verify that favicons load, identical icon URLs in separate
private roots decode independently, child windows reuse their owner’s cache, and
private icons never enter the regular cache. Favicon-cache tests cover late
callbacks after teardown; production icon requests are ephemeral, credential-
and cookie-free, and cancellable.

`-Dsnapshot=/absolute/path.png` also writes `.private.png` and
`.private-palette.png` for the private start page and command palette.

## Website file drops

The hidden native suite delivers real NSURL and file-URL-only pasteboards through
WKWebView's drag destination methods. The page must receive trusted drag/drop
events and read exact text and binary bytes, including filenames containing
Unicode, spaces, `#`, and `%`. It also checks native file-input drops, cancellation,
regular/private windows, rejection behind the palette or in background tabs,
and unhandled drops that must leave the website in place. The existing tab-strip
drop tests run alongside these checks. WindowServer dispatch from Finder still
requires a deliberate visible session; no synthetic JavaScript drop is used.

HTML file inputs also exercise the real WebKit upload-panel delegate and a real
NSOpenPanel. A test-only presentation hook captures the configured sheet and
supplies its selection/cancellation without displaying a system dialog. Checks
cover single/multiple uploads, exact page-readable bytes and trusted change
events, recursive folder uploads, the requesting window, cancellation without a
change event, and late sheet completion after tab switching, navigation, moving,
tab closure and window closure in both regular and private browsing. The hook
does not replace WebKit's file selection or sandbox-access handling.
Picker filter checks cover mixed extensions/MIME types, image/audio/video
wildcards, deduplication, unknown-type fallback, custom extensions, and clearing
filters for unrestricted or folder inputs.

Popup lifecycle checks use real JavaScript `window.open()`/`window.close()` and
WebKit delegate delivery. They cover background and selected popups, moving a
live popup to a child window, closing its last tab/window, duplicate callbacks,
and preservation of the opener in regular and private browsing. A native drag
hit test also verifies that the surviving page remains the file-drop destination.

## Visit provenance and focus/blur events

`activity.zig` uses injected wall/monotonic timestamps to exercise app/tab/window
switches, duplicate callbacks, delayed idle timers, sleep/wake, rollback on write
failure, history deletion, and independent private databases. Migration checks
preserve version-seven visit IDs and aliases, verify foreign keys, and prevent
reuse of deleted visit IDs.

The `AppKit visit events` test loads real local WebKit pages. Process-local
foreground/visibility fixtures exercise the production native notifications and
local input monitor without ordering a window or activating the app. It checks
background openings, history and palette origins, same-document navigation,
reload, provisional failure, tab closure, and private database teardown. It also
runs the live metadata-observation regression checks. Run it with:

```sh
zig build test -Doptimize=debug -Dtest-filter='AppKit visit' --summary all
```

The fixtures simulate foreground state; they do not establish WindowServer
notification delivery on every macOS release. Same-document navigation uses
WebKit's existing private delegate mechanism, exercised by the native tests.

Upgrade-specific checks use the preserved version-seven schema in
`src/fixtures/profile_v7.sql`. They compare every persisted table across repeated
opens, verify a late migration failure rolls back both DDL and data before a
successful retry, reject invalid foreign keys before commit, and leave unsupported
future profiles untouched. A hidden AppKit test restores saved tabs across two
launches and opens a legacy history entry with its original ID as provenance.

```sh
zig build test -Doptimize=debug -Dtest-filter=upgrade --summary all
```
