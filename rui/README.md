# rui (Reactive UI)

A persistent reactive UI graph in Zig, rendered by a native backend. Zig holds the state and describes the view once; signals keep the native views current afterwards. Nothing is re-rendered.

- **`rui/src/`** is platform-agnostic: the reactive runtime, the view DSL, the binary command protocol, and the C ABI. It knows nothing about Apple, Kotlin, the web, or Origami.
- **`rui/swift/`** is the SwiftUI renderer. It binds to the Zig symbols with `@_extern(c, ...)` and is compiled by `build.zig` with `swiftc`: no Xcode project, no SwiftPM package, no header.
- Origami's own UI lives in `src/`: its views (`palette.zig`, `downloads_page.zig`, `rui_dialogs.zig`), its colours (`rui_theme.zig`) and the AppKit host (`rui_host.zig`).

## Writing a view

```zig
const rui = @import("rui");

const State = struct { title: []const u8 = "", done: bool = false };

fn build(window: *Window) rui_host.Host {
    const runtime = rui.Runtime.create(allocator);
    const scope = runtime.rootScope();
    const state = rui.Record(State).init(scope, .{});

    runtime.setRoot(rui.Column(scope, .{ .spacing = 8, .padding = 16 }, .{
        rui.Text(scope, .{ .text = state.field(.title), .size = 14, .weight = .medium }),
        rui.Toggle(scope, .{ .text = "Done", .checked = state.field(.done) }),
        rui.Button(scope, .{ .text = "Close", .on_click = scope.action(window, close) }, .{}),
    }));
    return .init(runtime);
}
```

The rules that cover everything:

- **State** is a `scope.signal(T, initial)`, a `scope.computed(T, context, function)`, or a `rui.Record(State)`, which is one signal per field of a plain struct. `record.set(.{...})` writes the whole state; only the fields that changed reach the screen. A signal holds `bool`, `i64`, `f64`, `[]const u8`, `rui.Bytes`, `rui.Color`, or an `enum(i64)` such as `rui.Alignment`.
- **A widget** is `rui.Name(scope, props, children)`; widgets that cannot have children take no third argument. A prop value is a constant or a signal of the prop's type. A prop has the same name and type on every widget (`text`, `icon`, `size`, `weight`, `color`, `style`, ...); `protocol.Prop.Type` lists the types. A wrong prop is a compile error that names the props the widget accepts.
- **Widgets** are `Column`, `Row`, `Stack`, `Scroll`, `Text`, `Icon`, `Label`, `Badge`, `Image`, `Progress`, `Divider`, `Spacer`, `Button`, `Link`, `TextField`, `Toggle`, `Slider`, `Stepper`, `Picker` with `PickerOption`, `ContextMenu` with `MenuItem`, `If` and `ForEach`. A widget is added when a view needs it, because every renderer has to implement each one.
- **Colours** (`color`, `background`, `border_color`) are a `rui.Color`: a system colour (`.primary`, `.secondary`, `.accent`, `.destructive`, `.success`, `.warning`, `.window`, `.control`, `.white`, `.black`, `.clear`), `rui.Color.hex(0x1F66DB)`, or one of those through `.opacity(0.12)`, `.mix(.primary, 0.2)` and `rui.Color.adaptive(light, dark)`. `rui` defines no other colours: an app names its own in its own code, as `src/rui_theme.zig` does.
- **Children** are a tuple or a slice of nodes. A `null` child is skipped, so `if (flag) rui.Button(...) else null` works for anything decided while building. For a condition that changes later use `.visible = signal` or `rui.If`.
- **Events** are props named `on_click`, `on_submit`, `on_hover`, and take `scope.action(context, callback)`.
- **Inputs** (`TextField.text`, `Toggle.checked`, `Slider.value`, `Picker.selection`, any node's `hovered`) are written by the renderer, so they must be a `Signal`.
- **Rows** are a `rui.List(Row)` shown with `rui.ForEach(scope, list, context, render)`. `list.reconcile(items, .id)` makes the list equal to a slice of plain structs and keeps the rows whose key field is unchanged. `render` receives the row as a `Record`.
- **Scrolling** is `runtime.reveal(node)`: the nearest `Scroll` around the node moves until the node is on screen, every time it is asked.
- **Edge fades**: a `Scroll` with `edge_fade = 16` fades its content out over 16 points at each edge the content continues past, and not at all at an edge the content rests against. `style = .plain` draws a slim thumb that takes no clicks in place of the system scroller, so it fits in an 8-point margin.
- **Lifetime** belongs to the scope. `scope.create(T)` allocates state that dies with it, and destroying the runtime destroys everything. `Runtime.destroy` may be called from one of the runtime's own actions.
- **No errors, no sync calls.** Running out of memory panics, so the DSL has no `try`. The renderer is told after every transaction, so there is nothing to flush; wrap several writes in `runtime.beginBatch()` / `endBatch()` to send them as one update.

## Testing a view

`Host.click("Label")` clicks the enabled control on screen with that text or accessibility label and reports whether there was one, so a test drives the view the way a person does and reads the result from the signals.

```sh
zig build test-rui --summary all                    # runtime unit tests + headless SwiftUI renderer tests
zig build test -Doptimize=debug -Dtest-filter=rui   # rui views mounted live inside Origami
```

## Adding to the protocol

1. Add the node kind, prop, or event to `rui/src/protocol.zig`. A prop also gets a type in `Prop.Type`.
2. List it in the widget's line in `rui/src/root.zig`.
3. Mirror the enum case in `rui/swift/ReactiveBridge.swift` and render it in `RendererView.swift`.

`zig build test-rui` compares every enum in the Swift file against `protocol.zig` and fails with both lines when they differ. The wire format itself is defined once, by `protocol.Command`.

## Renderer contract

A backend (`rui/swift`, later `rui/kotlin`, `rui/web`) does four things with the symbols in `rui/src/c_abi.zig`:

- Checks `rui_protocol_version()`.
- Registers `rui_set_commit_callback` and, when called, reads the pending commands with `rui_take_updates` and applies them to its own observable copy of the graph.
- Forwards interactions with `rui_dispatch` and input edits with `rui_set_signal_*`.
- Stops calling once the host has detached it; the host owns the runtime.
