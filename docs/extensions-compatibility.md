# WebExtensions: implementation and observed compatibility

Broder installs Manifest V3 Chrome Web Store packages through WebKit's public
`WKWebExtension` APIs. This is partial compatibility, not a Chromium runtime or
a promise that every store extension works.

## Production installation and boundaries

Open a Chrome Web Store listing in a regular browser tab and choose the native
**Add to Broder** toolbar action. Broder downloads the CRX3 package, verifies its
signature, extension identity and Chrome Web Store publisher proof, then extracts
it into isolated staging with archive/path/resource checks. Preparation reads
metadata without activating extension code. **`broder://extensions/`** shows the
requested permissions, supported website access and compatibility warnings;
**Install** activates the reviewed package and **Cancel** discards it. Store
webpages have no privileged internal-page bridge or installation API.

Installed actions appear on the right side of the toolbar, with overflow and a
management action. All controls share one native interactive glass capsule,
30 points high to match the tabs, with centered icons up to 20 points. The capsule
aligns with the tabs' top and bottom edges. Narrow layouts move actions into the
menu and shrink the capsule instead of clipping controls.
The Extensions page provides enable/disable, removal and
options. Reviewed `contextMenus`/`menus` grants enable extension entries in native
website context menus. Optional grants remain denied. The regular-profile runtime
persists its registry and extension data.
Internal pages, extension content and websites use separate WebKit configurations.
Only regular HTTP(S) pages are grantable; private sessions, internal pages and
local files are excluded from extension access. An internal page in a regular
window is still reported to extensions as a tab, with no page, address or
title; [the reason](#chromium-apis-webkit-lacks-and-fireflies) is below. Broad requested origins such as
`<all_urls>` are restricted to HTTP(S). Optional permission requests are denied.
Closing one management page does not cancel another page's shared pending review;
explicit cancellation and expiry belong to the native manager.

Automatic updates, native messaging and `storage.sync` are not implemented.
Unsupported required capabilities can prevent installation; warnings do not
constitute a compatibility guarantee. The host implements selected tabs/windows
operations, not the complete Chromium API. Bookmarks, history/download APIs, tab
duplication and grouping remain unsupported.

### Chromium APIs WebKit lacks, and Fireflies

Fireflies **7.0.1** (`meimoidfecamngeoanhnpdjjdcefoldn`) logged two kinds of
error the moment it was installed. They had separate causes.

**"Invalid call to runtime.sendMessage(). Tab not found."** On the tested
engine, WebKit takes no tabs at all from a window whose active tab is missing
from its tab list; it logs `Array returned by tabsForWebExtensionContext: does
not contain the active tab`. Broder left internal pages out of that list, and
an installation always happens with `broder://extensions/` selected. A context
loaded then learned of none of the window's tabs, so content scripts in every
one of them failed `runtime.sendMessage` and `runtime.connect` until Broder
restarted. The same happened at startup when a window's selected tab was an
internal page. Broder now reports such a tab without a page, address or title:
extensions can count it and see it selected, and can neither read, load,
activate nor close it. Private windows are still not reported.

**"undefined is not an object (evaluating
'chrome.runtime.OnInstalledReason.CHROME_UPDATE')".** The tested engine has no
`runtime.OnInstalledReason`, `identity`, `offscreen`, `idle` or
`system.display`, and offers `notifications` only in its own test mode.
[`src/extension_compat.js`](../src/extension_compat.js) defines what is missing
and leaves alone anything WebKit already provides. It reaches an extension two
ways:

- **Pages** (popup, options, offscreen document, an extension's own windows)
  get it as a user script on the configuration WebKit uses for extension pages
  only. Website, internal and private views never use that configuration.
- **The service worker** has no such hook. When an extension loads, Broder
  turns the worker file into a two-line loader that imports the script and then
  the extension's own script, which moves beside it as
  `<name>.broder-original.js` so that its relative paths still resolve. The
  script is stored in the package's `_broder` folder, a name Chrome reserves, so
  no store package contains one. The manifest is not changed. WebKit picks up
  the rewritten worker of an already-installed extension on the next launch.

The script asks Broder itself over `runtime.sendNativeMessage`, under the host
name `org.libred.broder.extensions`. WebKit hides that function without the
`nativeMessaging` permission, so Broder grants it to every loaded extension;
an extension that requests it in its manifest still cannot be installed, and
every other host name is answered "Specified native messaging host not found."
Each request is checked against the permissions the user reviewed, not against
what the script defined.

| API | What Broder does | Not done |
| --- | --- | --- |
| `runtime.OnInstalledReason` and related constants, `runtime.onUpdateAvailable`, `runtime.onRestartRequired` | Chromium's values; the two events accept listeners | The events never fire: Broder does not update extensions |
| `identity.launchWebAuthFlow`, `identity.getRedirectURL` | Opens the page in a pop-up window over the current one, the kind a website's own sign-in pop-up gets: no tab strip, the page's address in its header. When the page heads for `https://<id>.chromiumapp.org/…`, the load is cancelled, the address goes to the extension and the window closes. Closing the window first reports "The user did not approve access." The worker is kept awake meanwhile, because WebKit stops an idle worker after 30 seconds | `interactive: false` is refused; `getAuthToken` and the `oauth2` manifest key are not implemented |
| `offscreen.createDocument`, `closeDocument`, `hasDocument`; `runtime.getContexts` | One hidden extension page per extension, answered once it has loaded | `getContexts` reports only the offscreen document, never popups or tabs. The page is not in a window, so it reports `visibilityState` "hidden" |
| `idle.queryState` | The system's idle time and screen lock | `onStateChanged` never fires |
| `system.display.getInfo` | The connected displays, measured from the top left of the primary one | `onDisplayChanged` never fires |
| `notifications.create`, `update`, `clear`, `getAll`, `getPermissionLevel` | Accepted, tracked, and written to the extension's diagnostic log | Nothing is shown on screen, and no click or close event is reported |
| `tabs.create` with the extension's own page | Opens the page in a window of its own, as an options page does; the call resolves with `null` because the page is not a tab | Such a page cannot be a regular tab |

| `tabCapture.getMediaStreamId`, `capture`, `getCapturedTabs`, `onStatusChanged`; `getUserMedia` with `chromeMediaSource: "tab"` in an extension page | A stream with the tab's picture and sound; see [Recording a tab](#recording-a-tab-tabcapture) | Private tabs and internal pages cannot be recorded. `consumerTabId` is refused, because an extension's own pages are not tabs. `onStatusChanged` fires only in the page that holds the stream |

`desktopCapture` is not available; the review says so.

Store extensions build `chrome-extension://<id>/` addresses themselves, and
bundlers such as Parcel find an extension's own files by searching a stack trace
for that scheme. Fireflies' bundle does: under WebKit's scheme the search finds
nothing and its offscreen page and injected scripts resolve to
`/../../<file>`, a path WebKit's resource lookup rejects as leaving the
package. This is read from both sources; the failed injection itself was not
observed. An extension installed now is therefore served from
`chrome-extension://<id>/`. One installed earlier keeps
`webkit-extension://<id>/`, because its pages' stored data belongs to that
address; removing and adding it again moves it.

Evidence, macOS **27.0.1 (26A434)**, WebKit **22625.1.29.11.28**, 2026-11-26:

```sh
python3 test/extensions/run-runtime.py              # original fixture: 158 checks then, 218 with tabCapture
python3 test/extensions/run-runtime.py --tap        # opt-in, records real sound for two minutes
python3 test/extensions/run-runtime.py --fireflies  # opt-in, downloads the store package
```

The live run installed Fireflies 7.0.1 (CRX SHA-256
`eb3378d00b9b180dc71aa13bb3f2f26258c6b83ddded7b41d80fde1780f0dde5`) into a
disposable profile with hidden views, behind a selected internal tab. Its
welcome page and offscreen document opened, a content script's message reached
the worker, the popup's **Continue with Google** opened a sign-in window at
`user-service-rest.fireflies.ai` whose `redirect_uri` was the extension's
`chromiumapp.org` address, closing that window ended the sign-in, and the
extension recorded no errors. **Signing in, the Meet panels and capturing a
meeting were not tested**: they need an account and a call. Capture depends on
scripts Fireflies injects into the Meet page and on its offscreen document
running hidden; neither has been observed working in WebKit.

The Dark Reader **4.9.135** and Are.na **2.14.4** live smokes passed again with
the script and the new address scheme.

### Recording a tab (`tabCapture`)

An extension may record a tab only after the user invoked it there, by clicking
its toolbar button, and only until that tab leaves the site: Chromium's
`activeTab` rule. `getMediaStreamId` answers with a stream ID that works once,
for ten seconds, for the same extension. Refusals use Chromium's words.

Broder injects nothing into the recorded page. The stream is put together in
the extension page that asked for it, from two things Broder sends there:

- **Picture.** Broder takes a snapshot of the tab, sends it as a JPEG, and takes
  the next one only after the page has drawn the last. A busy machine therefore
  gets fewer pictures and never a queue of them. The picture is never larger
  than the tab on screen, the sizes and frame rate the extension asked for are
  kept as upper limits, and the track keeps the size it started with.
- **Sound.** macOS cannot hand over the sound of one web page. It can hand over
  everything one process plays, and all of Broder's pages play through a single
  WebKit process. Broder listens to that process (a Core Audio process tap) and
  **mutes every page except the recorded tab** for as long as the recording
  runs, so that what it hears is that tab alone. The tab itself goes on sounding
  for the user.

What follows from the sound being one mix:

- The sound of one tab is recorded at a time. A second recording with sound is
  refused; a second recording of pictures alone is allowed, and its tab is
  silent like the others.
- Muted tabs go on playing, into nothing. Tabs in private windows are muted too.
  An extension's own pages are muted as well, so a recorder that plays the tab
  back to the user, as Fireflies does, is not recorded a second time.
- A muted tab that plays shows a crossed-out speaker in its tab, and the
  recorded tab a red recording mark. Clicking either, or opening the tab's
  menu, offers **Unmute This Tab and Record It Too**, **Mute This Tab Again**
  and **Stop _Name_ Recording**. An unmuted tab is in the recording, which the
  menu item says. A private tab can stop a recording and cannot join it. The
  exceptions are forgotten when the recording ends.
- Recording pictures alone mutes nothing.
- While anything is recorded, Broder does not replace WebKit's GPU process to
  free memory. If that process is replaced anyway, Broder listens to the new one.

macOS asks the user once whether Broder may record audio, when the first
recording with sound starts. Where the answer is no, a recording with sound
does not start, or stops, and Broder says what to allow under **System
Settings › Privacy & Security**; a recording of pictures alone still works.
After a yes Broder starts listening anew, in case what it listened to before
the answer stays silent. The review of an extension that requests `tabCapture` says
that other tabs are muted while it records. Extensions reviewed before Broder
had this API get it without a new review, as with `identity` and `offscreen`.

Evidence, macOS **27.0 (26A428)**, WebKit **22625.1.29.11.27**, 2026-12-06.
Checked by the runtime suite, with a tone that a test page plays: both sides of
the stereo sound arrive at their level, no sample is lost or doubled where
pieces meet, a page that is held up catches up instead of drifting, a
`MediaRecorder` in the muted extension page saves a file with the tab's sound
and picture, and every rule above. `--tap` runs the same against the real
Core Audio tap for two minutes, including a killed GPU process. Broder's own
tests cover the tab marks, the menu and the muting of regular and private tabs.

**Not tested:** macOS's question and a real refusal in the installed app (the
tests answer in its place), a click on a tab's mark (its menu is tested through
the tab's menu), changing the output device during a recording, recordings
longer than a minute, and Fireflies recording a meeting, which needs an account
and a call.

### Cookies and mymind

Broder now grants WebKit's native `cookies` permission when it is both requested
by the manifest and present in the reviewed installation permissions. The
runtime had omitted it from its supported-permissions list, which made
`browser.cookies` undefined for mymind despite its reviewed request. Restarting
Broder applies the fix to existing installations without reinstalling or clearing
their data. Cookie access still requires a reviewed website grant; private
data access remains disabled. The controller uses the regular profile's
[website data store](https://developer.apple.com/documentation/webkit/wkwebextensioncontroller/configuration-swift.class/defaultwebsitedatastore).

The original fixture verifies worker promise/callback reads of native Secure and
HttpOnly cookies, extension-page reads, set/get/getAll/remove, host filtering,
denial of writes/removal on unapproved hosts, and private-store isolation.
An extension with an unreviewed cookie request receives no API in either its
popup or worker. These tests use only synthetic values and disposable stores.

System WebKit dispatches `cookies.onChanged` without `changeInfo`; its
[implementation marks this as unfinished](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/WebProcess/Extensions/API/Cocoa/WebExtensionAPICookiesCocoa.mm).
Keep the strict reproduction separate from the working read/write checks:

```sh
python3 test/extensions/run-runtime.py --cookie-events
```

On macOS **27.0.1 (26A434)**, WebKit **22625.1.29.11.28**, it completed **23
checks with one failure**: writes/removal emitted four callbacks without change
details. It returns nonzero and does not treat this limitation as a pass.
Mymind's authentication path uses `cookies.get`, not this event.

Visible check, **2026-10-21**, dirty working tree based on `1719154`: a separately
named/signed app and fresh profile loaded the installed mymind **3.3.0** package
without copying user cookies or extension storage. Clicking its native action on
Example Domain displayed **“Please make sure to sign in.”** Its diagnostics
contained the expected signed-out `401`, with no missing `browser.cookies.get`
error. The manager no longer listed `cookies` as unavailable; its action was
disabled on the internal page and absent from a private browsing window.
Authentication and a real account save were **not tested**. The isolated app was
closed and its app/profile/WebKit data removed after the check. See TESTING.md
**EXT-12** for repetition. The normal native build installed successfully and its
signature verified. The aggregate `zig build test -Doptimize=debug --summary all`
passed **114/114 native tests**, **119 runtime checks**, and all frontend,
package, installer and UI API checks. The separate cookie-event conformance
failure above is not included in those passing counts.
Package evidence: manifest SHA-256
`857d10f01af1682212f9bd5e5ff592305428129b3f2760538b4a5e0a9cc569a9`, worker SHA-256
`4f30a8100e33b7928053f9273ce1f4f427899952611ca2aaf1d32fffa2fd371a`.

### False local-storage quota errors

The tested engine can reject `storage.local.set()` with “Exceeded storage quota”
when replacing a small Unicode value with a shorter value, even with only a few
kilobytes stored. The persistent regression reproduces this with 4,096 U+0100
characters followed by one ASCII character. WebKit's
[size calculation](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/Extensions/WebExtensionStorageSQLiteStore.cpp)
subtracts an in-memory byte count from a SQLite character count, which can underflow.
This is not evidence that an extension's storage is actually full.

The user-facing unlimited-storage workaround has been removed. The internal-page
method is no longer accepted by either the Zig boundary or native runtime.
Legacy registry flags are validated and dropped on load; an unrequested
`unlimitedStorage` grant is explicitly denied. This migration preserves the
extension identity, install counter and saved values. An extension that requests
`unlimitedStorage` in its own manifest still follows normal permission review.

**The system WebKit quota bug remains unresolved.** Removing the toggle does not
repair its calculation. Broder continues to link the system framework; there is
no WebKit patch, fork or bundled engine. The chosen approach is to retain WebKit's
storage implementation and document the limitation, without introducing a
replacement Broder storage backend or compatibility adapter. Affected extensions
can still report false quota errors; this release does not resolve that behavior.

Run the strict engine regression separately:

```sh
python3 test/extensions/run-runtime.py --storage-quota
```

It checks UTF-8 size consistency, BMP/emoji/nested JSON replacement, exact quota
acceptance, atomic rejection above the limit, multibyte writes and preservation
of unrelated data. It uses an original fixture and disposable persistent stores,
never the user's extension data. It returns nonzero on a broken engine rather
than treating a known failure as a pass. The normal runtime suite separately
checks removal of the bypass, legacy-grant migration and bounded oversized-write
rejection. Do not repair the engine error by clearing extension storage.

The removal/migration checks passed **101 runtime checks**, **27 frontend tests**
and **21 service tests**. The strict quota run completed **22 checks with five
failures**: UTF-8 accounting, shrinking BMP/emoji/nested values, and multibyte
quota enforcement. Its ASCII exact-limit rejection, preservation and migration
checks passed. These failures remain visible and are not included in the passing
default suite's count. The prototype that intercepted a worker's storage method
was exploratory only; no replacement storage backend has been shipped.
The final default aggregate passed all **114 native tests** and auxiliary lanes.
The normal native build was installed, its signature verified, and all eight
installed internal-page assets matched source. Relaunching applies the removal.

### Re-enabling requires restart

On the tested WebKit engine, reloading an unloaded extension into an existing
controller emits `runtime.onInstalled` with reason `install` again. Are.na handles
that event by clearing saved authentication. Broder therefore persists re-enabling
as a pending request and loads it on the next browser launch, avoiding this reload
path. The checkbox remains checked with **Enabled after restart**; Options are
disabled until active. Turning it off cancels the pending request. Disable remains
immediate, and a new installation still activates after explicit consent.

WebKit recognizes fresh-controller restoration only within a five-second window.
Broder checks elapsed startup time immediately before loading an existing context:
at four seconds or later, it refuses restoration. The extension remains inactive
with its requested enabled state, a restart-required notice and a retry error.
Saved data stays intact because the context is not loaded. A slow startup can
therefore leave extensions unavailable until another restart. Preparing packages
before creating the controller could improve startup availability; the current
safety boundary is the refusal to load outside the conservative time window.

### Sidebar boundary

The tested macOS 27.0.1 WebKit engine has `sidePanel`/`sidebarAction` compiled out.
Broder reports this in compatibility warnings, denies the sidebar grant and does
not advertise a working programmatic sidebar. A guarded native pane adapter uses
WebKit SPI when a compatible engine exposes the required APIs; that branch has
not been tested on a sidebar-capable engine. Are.na's injected overlay, described
below, is a different mechanism and provides no evidence for sidebar API support.

### Persistent diagnostics

`broder://extensions/` displays the manager and per-extension log paths with
**Show in Finder** actions. Logs live inside the active profile at
`Extensions/Logs/runtime.jsonl` and `Extensions/Logs/<extension-id>.jsonl`. Each
rotates at 2 MiB, retaining one `.1` predecessor; the directory is mode `0700` and
files are `0600`. Lifecycle events and `WKWebExtensionContext` error notifications
are recorded. These are not complete JavaScript console or network traces.
Common credentials, email addresses and URL query/fragment payloads are scrubbed;
arbitrary extension error text should still be reviewed before sharing logs.
Extension contexts are inspectable through Web Inspector for deeper debugging.

Finder requests contain only an optional extension ID, never a supplied path.
Private pages disclose no log paths and cannot reveal logs. The frontend renders
paths/errors literally, keeps unavailable paths disabled and reports Finder
failures through its accessible page alert.

## Reproduce

On macOS 27 with its SDK and Xcode command-line tools:

```sh
zig build test-extensions
python3 test/extensions/package_tests.py
python3 test/extensions/run-runtime.py
python3 test/extensions/run-runtime.py --store  # opt-in live Dark Reader smoke
python3 test/extensions/run-runtime.py --arena  # opt-in live Are.na shell smoke
python3 test/extensions/run-runtime.py --fireflies  # opt-in live Fireflies start and sign-in window
python3 test/extensions/run.py                # original exploratory fixture
python3 test/extensions/run.py --strict       # includes unresolved CSS probe
```

The aggregate `zig build test` includes package checks and the original-fixture
production runtime checks. `test-extensions` adds the exploratory runner. Neither
command enables the network-dependent `--store`, `--arena` or `--fireflies` checks. All runners use temporary
files/profiles and hidden views, without installing into the user's profile.
Package checks generate original signed fixtures; the live-store modes download
and execute third-party extensions.

## Production runtime evidence

The production runtime fixture uses the original checked-in MV3 fixture at
[`test/extensions/fixture`](../test/extensions/fixture), version **1.0.0**, with a
test options page. It exercises prepare-before-activation, token-gated install,
content/worker messaging, storage, stable native tab adapters, toolbar popup and
options, private/internal/file boundaries, disabling/re-enabling, persisted
registry reload and teardown. Additional checks cover real context-menu
create/update/click/remove behavior, reviewed grants, persistent diagnostic
redaction/rotation/permissions and sidebar unavailability. The latest focused
production-runtime run passed 119 checks after the cookie-permission fix; the
frontend suite passed 27 checks. The earlier mymind run passed 104 runtime checks,
including tests for the now-retired quota override.
The mymind-change aggregate `zig build test -Doptimize=debug --summary all`
passed 114 of 114 native tests and all runtime, frontend, package, installer and
UI API lanes. The earlier quota-change aggregate passed 113 of 114 native tests:
the palette-caret assertion in `testLongPaletteAddress` failed, including on a
focused rerun. It passed in the latest aggregate without a caret-code change;
that intermittent failure remains unexplained.
The normal native build was installed and its signature verified.
These counts are separate from the aggregate native/Zig suite. The focused run
includes persistent lifecycle preservation/removal and popup focus reconciliation,
stale-close isolation, event-monitor cleanup and DOM-to-worker storage updates.
The startup-gate regression injects an expired restoration window and verifies
zero loaded contexts, restart-required/error state, then preservation of the
install counter and sentinel on a fresh retry. An initial user-approved install
after six seconds still succeeds; the guard applies only to startup restoration.
Those hidden checks do not establish physical mouse behavior.
For the shared-capsule change, a separate native preview exercised the production
toolbar with original fixture icons/actions in light and dark appearances. The
capsule matched the 30-point sample tabs, with all three controls inside one glass
surface. Its first physical click from an inactive window dispatched the mymind fixture once;
the Are.na fixture then dispatched once, and the management menu opened and
dismissed. This verifies toolbar input, not third-party extension or popup content.
See EXT-11 for the repeatable acceptance criteria; the popup mouse limitation
above remains a separate result.
The earlier individual-glass-toolbar aggregate passed all 114 native tests and
auxiliary lanes. The shared-capsule follow-up passed 110 focused runtime checks,
including shared containment, separate click targets, disabled-action isolation,
store controls, and narrow/empty/wide layouts.
Package checks separately cover valid RSA/ECDSA
proofs, production publisher requirements, tampering and identity mismatches,
unsafe archive paths, duplicate entries, bounds and permission filtering.
These checks establish behavior for synthetic fixtures, not arbitrary extensions.

The mymind listing regression permits Unicode display-name segments while keeping
the exact store origin, path shape and 32-character extension ID validation.
All 12 package tests passed, including raw/encoded Unicode and rejected encoded
separators; native runtime checks cover search → mymind listing → search toolbar
visibility and width. The new Unicode test failed before the parser fix.
A live preparation of mymind **3.3.0**, ID
`nmgcefdhjpjefhgcpocffdlibknajbmj`, verified the production publisher signature
and reached permission-review metadata. Its CRX SHA-256 was
`84c044ea4d14a460ff9acaa6b4f5117ab295ac1fa5fdefabf2f5b644e6d2e94f`.
No mymind code was executed; this does not establish runtime compatibility.
EXT-10's desktop repetition is **BLOCKED**: computer use found the isolated test
process but returned `cgWindowNotFound` both by app path and bundle ID. The user's
working browser was not restarted. Keep that result separate from the passing
parser, toolbar and live-package checks.

Two independently installed fixture extensions write the same dedicated
`storage.local` isolation key and read back distinct values through their workers.
The earlier test reused a key that its own content-script probe intentionally
reset to `stored-by-worker`; the failure contained that fixture value, not the
other extension's data. Using a dedicated isolation key removes the unrelated
reset while preserving the cross-extension assertion and failure diagnostics.

### Dark Reader 4.9.133

An opt-in live-store smoke on macOS 27 verified this exact CRX3 package:

```text
SHA256 ee38f20d1d50789f4b482c9a1a5dadab599b8682fd2a7dfb7de21fae8561b918
```

Signed preparation, explicit consent installation, Dark Reader style injection on
a synthetic loopback page and the native action popup UI passed. The extension
context reported no errors, and the popup had no privileged internal bridge.
The run used a temporary nonpersistent fixture profile and hidden windows, then
removed the profile. `fontSettings` was denied; optional context-menu access was
not granted. Required reviewed context-menu grants are now supported. This is a
narrow content/popup smoke, not a full audit of Dark Reader features, website
compatibility, visible focus or accessibility.
The live store can serve a newer version on later runs; record that version and
hash separately instead of treating this result as covering it.

### Are.na 2.14.3

The verified Chrome Web Store package used for these checks has:

```text
SHA256 dc3dc55e86e80454946bb7a468f7f0db18006df2ce4edf3f4636bd61db7f36f6
```

The `--arena` hidden smoke passed signed preparation/installation, context-menu
registration, toolbar action dispatch and creation of the embedded overlay iframe
shell. It does not sign in or prove authenticated saving. This extension version
has no action popup or sidebar; its action injects an overlay into the website.

A separate visible browser check used an authenticated session to save
**Example Domain** into an existing test channel. The extension returned **Done**
and block ID **51634340**. A second visible check selected **Add to Are.na** from
the **Learn more** link's context menu and confirmed that the overlay captured the
IANA link target with Example Domain as its source. It did not save a second
block. The extension card's **Show in Finder** action also selected the correct
per-extension JSONL log file.

These are scoped save, context-menu capture and Finder checks, not broad Are.na
compatibility or accessibility coverage.

### Visible popup input check

A separate original-fixture popup was displayed and keyboard focus was reached
using Alt-Tab. Space activated its counter twice: **0 → 1 → 2**, with the popup
staying open. Escape closed it; reopening showed **2**. The extension was then
disabled and re-enabled, and the **Enabled after restart** notice was verified.
After restarting the isolated test app, the popup still showed **2**. The test app
was closed afterward. These checks establish keyboard activation, reopening and
saved counter preservation through the deferred re-enable flow, not accessibility
or physical mouse handling.

The computer-use mouse automation sent its event to the owning browser window;
Broder logged that as an outside click. That automation result cannot establish
whether a physical mouse click inside the popup works.

## Original exploratory fixture: macOS 27.0.1 / SDK 27.0

The earlier standalone host in
[`src/extensions_native.m`](../src/extensions_native.m) remains test-only and is
distinct from the production runtime. Its runner serves original loopback
content, uses nonpersistent controllers/data stores and a temporary native-rule
store, and reports bounded asynchronous checks. The normal command gates
`corePassed`; `--strict` also includes exploratory probes. **The recorded core run
passed; strict mode failed on `contentCSS`.** That original fixture result remains
unresolved even though the separate Dark Reader smoke injected styles.

| Behavior | Observed result | Scope |
| --- | --- | --- |
| Unpacked MV3 loading | Passed | Public resource directory API; manifest version 1.0.0 |
| Background service worker startup | Passed | Explicit readiness completion before website navigation |
| Content JavaScript injection | Passed | Original script mutates a loopback page |
| Manifest content CSS | **Unresolved failure** | Neither custom property nor visible border style appeared in computed styles |
| `runtime.sendMessage` | Passed | Content script → worker → reply, and popup → worker |
| `storage.local` | Passed | Worker write/read, then popup reads the value |
| `activeTab` | Passed | Previously ungranted localhost URL gains tab-specific access after gesture and loses it after clearing gesture |
| Popup action | Passed | `performActionForTab` reaches host popup callback; popup code executes |
| Tabs/windows enumeration | Passed | Native adapters are enumerated; private/internal views are omitted |
| Stable tab identity | Passed | Original tab ID survives another tab's movement, activation and closure |
| Tab lifecycle | Passed | Worker observes created, activated, moved, updated and removed |
| Window lifecycle | Passed | Worker observes an additional fixture window's creation/removal |
| Disable/reload | Passed | Unload prevents injection in a fresh document; reloaded context starts a worker and messages again |
| Static `declarativeNetRequest` | Passed | One original `xmlhttprequest` block rule; unblocked control request succeeds |
| Native rule coexistence | Passed | DNR and a small EasyList-style native block rule both apply |
| Owned native rule removal | Passed | Removing that native rule restores its request while DNR remains active |
| `removeAllContentRuleLists` | DNR survived this fixture | Observation only; not proof for full EasyList or all extension rule types |
| Private/internal isolation | Passed within fixture | No controller, no content injection under broad grants, no adapters exposed |
| Internal navigation/bridge boundary | Passed within fixture | Adapter denies extension navigation to `broder://settings/`; popup has no `broder` handler |

`contentCSS` is an observed failure, not a conclusion that WebKit never supports
extension CSS. The fixture's content JavaScript and DNR load successfully and
the context reports no manifest errors. Waiting for style application and
attaching a hidden native window did not resolve it. Investigate the native
host/WebKit integration before promising appearance extensions; keep the strict
probe until the behavior is understood.

Tab-property notifications are asynchronous. The fixture allows event dispatch
before closing the changed tab; closing immediately can suppress its pending
update. Broader event-ordering scenarios still need dedicated coverage.

## Remaining compatibility checks

- Chromium `chrome` aliases, callback styles and extension-supplied polyfills need
  broader fixtures; the original fixture uses the `browser` namespace.
- Idle worker suspension, crash recovery and persistent storage migration need
  dedicated tests. Unload/reload and registry restoration cover narrower cases.
- Physical popup mouse input, VoiceOver and complete permission-review coverage
  need checks beyond the scoped keyboard, persistence and Are.na workflows above.
- Full downloaded EasyList coexistence, dynamic/session DNR, rule limits,
  redirects and performance need broader coverage than the original static rule.
- Isolation tests cover configuration separation, adapter filtering, navigation
  denial and missing privileged bridges. They are not a comprehensive hostile
  extension or cross-process security audit.

## Candidate matrix

The table separates measured workflows from untested candidates. Record the
original package version/hash before testing, and use synthetic data where possible.

| Candidate | Purpose | Current evidence |
| --- | --- | --- |
| [Dark Reader](https://github.com/darkreader/darkreader) | Appearance/content changes | 4.9.133 signed install, synthetic-page styles and popup smoke passed as scoped above |
| Are.na | Website capture | 2.14.3 hidden overlay-shell smoke and one visible authenticated Example Domain save passed as scoped above |
| Fireflies | Meeting notes; needs sign-in, an offscreen document and injected Meet scripts | 7.0.1 hidden installation, welcome page, offscreen document, messaging and sign-in window passed as scoped above; signing in and recording a meeting untested; `tabCapture` itself is tested with the fixture |
| [uBlock Origin Lite](https://github.com/uBlockOrigin/uBOL-home) | MV3 request filtering | Untested; small static DNR fixture is insufficient |
| [Bitwarden](https://github.com/bitwarden/clients) | Popup/autofill/password workflow | Untested; synthetic credentials required; native messaging is unavailable |

The public API surface used by the implementation includes `WKWebExtension`,
`WKWebExtensionContext`, `WKWebExtensionController`, its configuration, native
tab/window adapters and controller delegates. Upstream declarations are in the
[WebKit Cocoa API source](https://github.com/WebKit/WebKit/tree/main/Source/WebKit/UIProcess/API/Cocoa).
