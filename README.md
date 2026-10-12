# Broder

A native macOS browser written in Swift, AppKit, SwiftUI, and WebKit. Requires macOS 15 or later and Swift 6. No third-party packages or Xcode project are needed.

## Build and run

The build follows `~/kbdcmd`: Swift Package Manager builds an executable, then `bundle.sh` packages it into a signed macOS application at `~/Applications/Broder.app`. The bundle includes a macOS icon generated from `Sources/App/Resources/AppIcon.png`, cached at `.build/AppIcon.icns` and regenerated only when the source image is newer or the cache is missing or empty.

The installer assembles, signs, and verifies a complete bundle in a temporary folder beside the destination, then atomically exchanges it with the installed app. Rebuilding leaves a running instance's executable intact; the next launch uses the new build. A failed build or signature check leaves the installed app untouched. Set `BRODER_BUNDLE_DIRECTORY=/path/to/Broder.app` to install to a different location.

```sh
make build                       # release build → ~/Applications/Broder.app
make run                         # debug build and open
make install                     # release build and install to ~/Applications
make setup                       # install to ~/Applications and open
TARGET=debug make build           # debug app bundle without opening it
make test                        # run the Swift Testing suite
swift build --product broder-app  # executable only
```

`BRODER_PROFILE_DIRECTORY=/path/to/profile ~/Applications/Broder.app/Contents/MacOS/Broder` runs with an isolated profile for development and UI checks.

Install Apple's Command Line Tools with `xcode-select --install` if needed. `make test` also works with Command Line Tools alone, using a test executable like kbdcmd instead of an XCTest bundle.

Signing reuses `kbdcmd-dev` when that certificate is available and otherwise uses an ad-hoc signature. A stable certificate keeps macOS permission grants anchored across rebuilds. You can supply another existing code-signing identity:

```sh
SIGN_IDENTITY="Your Development Identity" make build
```

## Browsing

- A 40-point title bar with native macOS transparency, boxed tabs, 13-point text, 16-point favicons, and centered native window controls. The selected website tab shows its full URL in place of its title; other tabs keep their titles. A new-tab button follows the last tab. Drag tabs directly within the strip to reorder them; drag empty title-bar space to move the window. The command palette and browser tools are available through keyboard shortcuts and the macOS menus.
- A floating command palette replaces the address bar. Cmd-T opens it over the current page in new-tab mode; a tab is created only after submitting an address or search. Click the selected tab or press Cmd-L to edit its address. It searches open tabs across windows, history, and commands; words match across hyphens and accents.
- Session-only favicons, replaced by a close button on hover and boxed shortcut numbers while holding Cmd. Hover previews show a thumbnail, the full title, and the full URL without changing the page's layout or keyboard focus.
- Independent WebKit tabs, back/forward navigation, reload/stop, and floating Find on Page.
- Native navigation swipes, responder-chain `goBack:` / `goForward:` actions, and standard Back/Forward mouse side buttons target the selected page. Side buttons navigate once on release, including the raw button clicks sent by Mac Mouse Fix for non-Apple apps. Middle-click keeps its separate link/tab behavior.
- Keep recently viewed pages attached for one minute after leaving them, with at most 10 attached WebKit views per window including the selected page. Switching these tabs changes visibility while preserving their viewport; older or less recently viewed pages detach and remain open.
- Addresses without a scheme are resolved automatically; other text searches DuckDuckGo.
- Command-click opens links in background tabs; Shift-Command-click opens and selects a tab. Option-Command-click opens a new window.
- Right-click links to open a new tab or window. Right-click a tab and click **Move to window** to move its live page into a new window without reloading, or hover over it to choose another browser window. The submenu lists windows by their selected tab title and tab count, in front-to-back desktop order, with minimized windows at the end; **New Window** is also available there. Middle-click a tab to close it.
- Normal links ask before opening a registered app, including Safari web apps and custom protocols. Remembered choices live in SQLite and can be reset in Settings. New-tab links stay in Broder.
- Default zoom and website overrides are available in Settings. Command-scroll and keyboard zoom changes are remembered per website.
- The user agent matches desktop Safari, using the installed Safari version.
- Windows, tab order, selection, and native tabs restore across launches. Closing the active tab returns to the most recently used tab. Closed tabs can be reopened across restarts.
- History, Downloads, and Settings open as native tabs in the same tab bar. They never open a sidebar or another settings window.

| Shortcut | Action |
| --- | --- |
| ⌘T / ⌘N | New-tab palette / new window with palette |
| ⌘W / ⇧⌘W | Close tab / window |
| ⌥⌘W | Close other tabs |
| ⇧⌘T | Reopen closed tab |
| ⌘L / ⌘K | Edit the current address / open the command palette |
| ⌘Return | Open the palette address in a background tab |
| ⇧⌘Return | Open the palette address and select the new tab |
| ⌥⌘Return | Open the palette address in a new window |
| ↑ / ↓ / Tab / Escape | Select / complete / dismiss the palette |
| ⌘F | Floating Find on Page |
| ⌘G / ⇧⌘G | Next / previous match |
| ⌘R / ⌥⌘R | Reload / reload without cache |
| ⌘. | Stop loading |
| ⌘+ / ⌘= / ⌘− / ⌘0 | Zoom in / zoom in / zoom out / 100% |
| ⌘ + scroll | Zoom the current website |
| ⌘[ / ⌘] | Back / forward |
| ⌃Tab / ⇧⌃Tab, ⇧⌘] / ⇧⌘[ | Next / previous tab |
| ⌘1–8 / ⌘9 | Select tab / last tab |
| ⌘Y | History |
| ⌥⌘L | Downloads |
| ⌘, | Settings |
| ⌥⌘I | Open Web Inspector in Broder |

The palette's design is informed by [Tinycast's native launcher](https://github.com/abue-ammar/tinycast/tree/888b5e59fc39f62c7c42ad6ab42f689e6b233eeb/Tinycast) (panel styling, grouped rows, keycaps, and selection/hover hierarchy) and [Droidective's palette](https://github.com/Droidective/Droidective/blob/17d14e2bdf112884334c4af34c2690a35db2becc/App/Sources/Root/PaletteWindowView.swift) (search focus and contextual footer actions). Broder implements the palette directly in SwiftUI and AppKit, with no third-party packages. Matching tabs, history, and commands appear before the web-search fallback; entering a URL keeps navigation first. Results update together with the query, and completing an address preserves the field editor and places the caret at the end. The panel fits smaller browser windows and follows macOS appearance and Reduce Transparency.

## Permissions and downloads

Alerts, confirmations, text prompts, HTTP Basic/Digest sign-in, website permissions, app-link choices, and browser confirmations use one in-window overlay with the command palette's surface and styling. Return accepts the primary action and Escape cancels (or acknowledges an alert), including when the page previously held keyboard focus. Text fields use Tab for focus navigation and passwords stay masked. Long messages scroll and controls fit smaller windows. Website dialogs remain with their originating tab; navigation or closing the tab resolves pending callbacks. Authentication credentials are session-only and are not saved to Broder's database.

Website context menus retain native Inspect Element. Page menus always show Back and Forward, disabled when unavailable; link menus show link-opening actions and Inspect Element without Back or Forward. Editable website menus keep native Cut, Copy, Paste, and Select All. Translate, Writing Tools, spelling/grammar, Share, Continuity camera commands, external web search, and Services are removed, including items macOS inserts after WebKit builds its menu. Browser text fields use a small native editing menu too; password fields omit Cut and Copy. Website menu filtering uses [WebKit's macOS context-menu delegate SPI](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKUIDelegatePrivate.h), with filtering and link customization in `EditingContextMenu.swift` and `LinkMenuBridge.swift`; an OS version that does not invoke that callback retains its native website menu. File pickers and macOS-owned security dialogs remain system controls.

Settings manages Ask/Allow/Block defaults and saved website overrides for location, microphone, and camera. Origins include their scheme and port. Changing a media permission stops existing capture; subsequent requests use the updated policy. macOS also enforces its own system permissions, accessible through Settings → Open Privacy & Security.

Camera and microphone use WebKit's public permission delegate. Location uses a public WebKit script bridge to Core Location, because the macOS 15 SDK lacks a public geolocation permission delegate. It supports `getCurrentPosition`, `watchPosition`, and `clearWatch`; watches sample on demand every ten seconds. Browser policies reject insecure requesting origins. Permission handling uses public WebKit APIs.

Downloads use `WKDownload`, including attachment responses, links with a download attribute, and blob downloads. The native Downloads tab lists progress, cancellation, retry/resume when available, Open, Show in Finder, and removal from the list. Clearing the list leaves downloaded files on disk. Downloads survive closing their originating tab; they are marked interrupted after an app restart. Settings lets you choose the download folder, which defaults to `~/Downloads`.

## Passwords and passkeys

Broder preserves WebKit’s native `navigator.credentials` API and does not store passwords or passkeys in its profile. Native text-field context menus remain available, including fields nested in links, so Broder does not suppress system editing or AutoFill controls. Password filling depends on what macOS exposes to the web view; this is not a claim of Safari's full password suggestion, generation, or save behavior.

A development build on macOS 27.0.1 was verified to expose the system **AutoFill → Passwords…** item when right-clicking a website password field. This uses the operating system's credential-selection flow. No real password was selected or saved during the check.

Passkeys use a QR-initiated **FIDO hybrid / caBLE v2** connection to a nearby iPhone or Android phone. Choose passkey sign-in or registration on a website, scan Broder's QR with the phone's camera, and confirm on the phone. Both devices need Bluetooth and internet access. Run the bundled app so macOS can show its Bluetooth permission prompt; a bare command-line executable has no Bluetooth usage description.

This path needs no Apple developer account, provisioning profile, associated domain, or managed browser credential entitlement. It does not access passkeys saved on the Mac. Each operation creates fresh QR secrets; there is no saved phone pairing. A request is cancelled on Escape, navigation, tab closure, WebKit abort, or a two-minute deadline. Conditional AutoFill requests remain passive; use the site's explicit passkey button to start the QR flow.

`FIDO` is an independent Swift library target and package product. It owns QR encoding, authenticated Bluetooth discovery, tunnel addressing, TLS WebSockets, the Noise KNpsk0 handshake, AES-GCM framing, CTAP registration/assertion/account enumeration, PRF outputs, and compressed large-blob extension handling. It imports no Browser, WebKit, AppKit, SwiftUI, or AuthenticationServices code. Hosts supply validated WebAuthn request data, present the QR/progress, and choose an account if the authenticator returns several. Protocol internals stay internal to the module.

```swift
import FIDO

@MainActor
func authenticate(_ request: WebAuthnRequest) async throws -> WebAuthnResponse {
  let authenticator = HybridAuthenticator()
  return try await authenticator.authenticate(request,
    presentQRCode: { code in /* present locally; return when visible */ },
    onStatus: { status in /* update your UI */ },
    selectAccount: { accounts in /* present an account picker */ 0 })
}
```

The host must authorize the RP ID and origin before submitting a request; relying-party servers must still verify challenges, signatures, and attestation. Task cancellation closes discovery and networking. A consuming macOS app needs `NSBluetoothAlwaysUsageDescription` in its Info.plist (and Bluetooth sandbox access if it enables App Sandbox).

The browser integration is isolated in `BrowserPasskeyCoordinator`, `BrowserPasskeyDialog`, `WebKitPasskeyAdapter`, and the Objective-C `WebKitWebAuthn` target. WebKit performs origin/RP/security-context checks and creates the final native `PublicKeyCredential`; there is no `navigator.credentials` JavaScript replacement. The adapter intercepts AuthenticationServices only for registered WebKit views and uses private native credential constructors. Runtime ABI checks disable the adapter when the expected classes, signatures, or WebKit delegate layout are unavailable. This integration was developed on macOS 27.0.1 and carries OS-version compatibility risk; the core transport does not use those private APIs.

The protocol reference is [Chromium's caBLE v2 implementation](https://chromium.googlesource.com/chromium/src/+/23fe46e5561336adbfeb0948f99bcd9d8af22e41/device/fido/cable/), pinned in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md). The scope is QR-initiated hybrid WebAuthn. Saved-phone linking, digital credentials, USB/NFC authenticators, Mac credential-store access, and conditional credential suggestions are not implemented by this transport. Platform-only registration requests cannot be fulfilled by a phone and produce an explanation.

Run `swift run fido-tests` for core protocol vectors and simulated-authenticator lifecycle tests, or `make test` for both core and browser integration suites. `Tests/FIDOTests/Fixtures/generate-hybrid-vectors.py` regenerates independent crypto vectors; running tests needs no Python packages. Native browser tests use synthetic credential data and never save a passkey. A real iPhone scan and biometric confirmation are still required to establish end-to-end device interoperability.

## Ad blocking

Open Settings and click **Install EasyList**. Broder downloads the [WebKit-compatible EasyList JSON](https://easylist-downloads.adblockplus.org/easylist_content_blocker.json) from Adblock Plus and compiles it with `WKContentRuleListStore`. This includes network blocking, cosmetic hiding, and exceptions.

**Update EasyList** is manual. There are no scheduled updates, startup downloads, background jobs, or automatic retries. Startup loads the last compiled list from disk, or recompiles the source saved in SQLite if that cache is missing. Updates replace the active list after successful compilation; failures preserve the previous list. The Settings tab shows the rule count and last update time. Reload pages after enabling, disabling, or updating the list.

## Data and inspection

Cookies, caches, local storage, and other website data use `WKWebsiteDataStore.default()` at WebKit's normal macOS location. Broder's own state lives in **one on-disk database**, `~/Library/Application Support/Broder/Broder.sqlite`. Tabs and window selection, closed tabs, window frames, history, settings, permissions, download records/resume data, filter source, site zoom, and app-link choices are relational rows. Changes commit through SQLite transactions; there is no in-memory database, backup loop, or JSON session serialization. SQLite may create its normal `-wal` and `-shm` sidecars while the app runs.

The stores expose read-only query projections to SwiftUI and retain only live resources such as WebKit views and downloads in memory. Palette searches query tabs, visits, and commands in SQLite using one word matcher. Existing `History.sqlite` and JSON files are imported once in an atomic transaction and left as recovery copies; subsequent launches read only `Broder.sqlite`.

`PageAssets` keeps decoded PNG/ICO/SVG favicons and hover snapshots only for the current session. Icon requests use an ephemeral URL session with no HTTP cache or cookies; at most four requests run at once, each capped at 256 KB. Icons are downsampled or rasterized to 32×32 pixels. Foundation caches and an ordered set enforce 128 entries / 2 MB for icons (including missing icons), and 12 entries / 4 MB for thumbnails. Failed icon loads expire after one minute so a later navigation can retry. Snapshots are at most 320×640 pixels, with at most two captures running. A never-displayed background tab gets a desktop viewport for its snapshot without attaching it to a window or changing selection. Open tabs retain their tiny displayed icon; cached thumbnails are evictable. No image cache is saved to the profile.

App-link choices are bound to an origin or protocol and the registered application's bundle identifier. Startup, activation, and link handling recheck associations; deleted applications and removed/replaced registrations clear their choices. Moving an app preserves its choice if the same bundle is still registered. Failed app launches clear the choice and fall back to browsing HTTP(S) links. Custom schemes are cancelled safely if unavailable. `LinkHandlerStore` isolates capability-checked [Launch Services association lookup](https://github.com/WebKit/WebKit/blob/main/Source/WebCore/PAL/pal/spi/cocoa/LaunchServicesSPI.h) and WebKit's private [allow-without-app-handoff policy](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/WKNavigationDelegatePrivate.h). These APIs carry an OS compatibility risk. If lookup is unavailable, web links stay in Broder instead of launching an app automatically.

Visited link coloring uses WebKit's native `:visited` handling, backed by recorded visits and redirect aliases. macOS has no public API to populate that store, so `VisitedLinks.swift` isolates a capability-checked bridge to [WebKit's private visited-link store](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/_WKVisitedLinkStore.h). It avoids exposing history through page JavaScript and preserves website-specific visited colors. The bridge is an OS compatibility risk; unsupported systems skip it safely.

Press **⌥⌘I**, choose **Develop → Show Web Inspector**, or search for **Web Inspector** in the command palette to inspect the current website. WebKit opens its real inspector frontend in a Broder-owned window, with DOM inspection, Console, Network, and debugger tools. The inspector stays bound to its live page and closes when the tab closes. Its floating window preserves the tab's viewport and works with the attachment cache. Cmd-W closes the inspector window when it is focused.

Local presentation uses WebKit's private [`_WKInspector` API](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/API/Cocoa/_WKInspector.h), developer-extras preference, and inspector attachment-view hook, isolated in `WebInspector.swift` with runtime checks. These APIs carry an OS compatibility risk; unavailable entry points produce a clear message. Website tabs also retain the public `WKWebView.isInspectable` flag for [remote inspection](https://webkit.org/web-inspector/enabling-web-inspector/).

## Tab-switching investigation

A temporary AppKit/SwiftUI probe used YouTube → Hacker News → YouTube before the attachment cache. Five returns after 1, 5, and 10 seconds away took **37–45 ms to two animation frames**; the synchronous selection calls took 1.3–2.9 ms. The JavaScript marker and `performance.timeOrigin` remained unchanged, with one navigation entry: the page was retained, not reloaded. These measurements do not cover long suspensions, memory pressure, or complete application interactivity.

The probe confirmed that inactive WebKit views leave their window, and the SwiftUI representation is recreated on return (11 creations and 10 removals in the run). [WebKit updates visibility and window activity when views are reattached](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/mac/WebViewImpl.mm); its [page implementation can also wait for paint when returning to a window](https://github.com/WebKit/WebKit/blob/main/Source/WebKit/UIProcess/WebPageProxy.cpp). This is a likely source of a brief delay, although the longer delay was not reproduced.

Broder now uses one stable native WebKit container per window. The selected page stays attached, and inactive pages remain attached for **60 seconds after leaving them**, up to **10 total attached pages per window**. SQLite's `tab_focus.last_active_at` and focus sequence choose the most recently viewed pages; tab-bar order and opening background links do not warm unvisited pages. An expiry task wakes at the next deadline, so inactive views detach even without another tab switch. Recent inactive views are hidden, retain their viewport, and pass input to the selected view. Native pages such as Settings leave this container in place with all WebKit views hidden. Closed and moved tabs update their memberships immediately.

Eviction detaches a live WebKit view without stopping or reloading its document. This bounds the number of attached rendering views, rather than the number of open tabs or WebKit processes. Integration tests verify stable attachment, hidden-view input routing, unchanged viewport/JavaScript state, reattachment without reload, and automatic timed eviction. The earlier YouTube timings describe the previous implementation and are not a measured speedup for this change.

Other possible improvements, **not implemented**:

1. Show a recent tab snapshot while WebKit restores live content. This improves the perceived return time, but briefly shows stale content and does not reduce engine work.
2. Coalesce metadata writes and UI notifications while keeping SQLite authoritative. This may help with many tabs or frequent title changes; the measured selection cost was small, so this is a lower-priority option.
