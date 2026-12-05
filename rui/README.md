# rui (Reactive UI)

Persistent reactive UI graph in Zig with zero C header files—Zig exports C-ABI symbols directly from `rui/src/c_abi.zig`, and native backends bind to them directly:

- **`rui/src/`** — Platform-agnostic Zig reactive runtime (`Signal`, `Computed`, `Binding`, `Scope`, `Action`, keyed `List`/`ForEach`), declarative UI DSL (28 view primitives + shared layout/style modifiers), binary command stream encoder/decoder, and `export fn` C-ABI symbols. Zero Apple, Kotlin, Web, or C header dependencies.
- **`rui/swift/`** — SwiftUI renderer binding directly to Zig's exported symbols via `@_extern(c, ...)` with `@Observable` signal boxes, all 28 SwiftUI views, and `AppHost.swift` (`RuiHostingView: NSHostingView<ReactiveRootView>`) for direct embedding inside AppKit apps. Compiled directly via `xcrun swiftc` from `build.zig` with no Xcode project, SwiftPM `Package.swift`, or bridging `.h` headers.
- **`src/rui_host.zig`**, **`src/downloads_page.zig`**, **`src/rui_dialogs.zig`** — Broder's in-app `rui` host and features: the native **Downloads** page (keyed reactive list with incremental progress updates and zero view rebuilds) and native **Notice / Website Message / Confirm / Permission** dialogs.

## View Primitives (28)

- **Layout & Structure**: `Column`, `Row`, `Stack`, `Scroll`, `LazyColumn`, `LazyRow`, `Grid`, `Card`, `Section`, `Divider`, `Spacer`
- **Display**: `Text`, `Icon`, `Label`, `Badge`, `Progress`
- **Controls & Input**: `Button`, `Link`, `TextField`, `SecureField`, `TextEditor`, `Toggle`, `Slider`, `Stepper`, `Picker`, `PickerOption`
- **Control Flow**: `If`, `ForEach`
- **Shared Modifiers**: `padding`, `visible`, `opacity`, `background`, `corner_radius`, `border_opacity`, `width`, `height`, `min_width`, `max_width`, `min_height`, `max_height`, `tooltip`, `accessibility_label`

## Build & Test

```sh
zig build test-rui --summary all                        # Zig unit tests + headless SwiftUI backend tests
zig build test -Doptimize=debug -Dtest-filter="rui host" # Live SwiftUI-in-AppKit tests inside Broder
zig build bundle                                        # Build signed Broder.app with embedded rui + SwiftUI
```

## Portability Boundary

Every native backend (`rui/swift`, future `rui/kotlin`, `rui/web`) implements the same contract exported by `rui/src/c_abi.zig` and `rui/src/protocol.zig`:

- Verify `rui_protocol_version()` and read initial/incremental binary commands via `rui_pending_updates_size` / `rui_read_updates`.
- Store each Zig signal ID as a native observable (`@Observable` in SwiftUI, `MutableState<T>` in Compose, signal/DOM binding on Web).
- Forward user interactions via `rui_dispatch` and two-way control edits via `rui_set_signal_*`, then drain the resulting atomic update batch.
