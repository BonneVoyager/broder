#!/usr/bin/env python3
"""Compile the public UI API, then prove invalid programs fail for the intended reason."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
ZIG = os.environ.get("ZIG", "zig")
PRELUDE = '''const ui = @import("ui");
const Context = struct { count: usize = 0 };
fn clicked(context: *Context, _: ui.Button) void { context.count += 1; }
fn changed(_: *Context, _: ui.TextField) void {}
fn command(_: *Context, _: ui.TextField, _: ui.Command) bool { return true; }
fn badCommand(_: *Context, _: ui.TextField, _: ui.Command) void {}
export fn check(scope: *ui.Scope, parent_ptr: *ui.View, context: *Context) void {
    const parent = parent_ptr.*;
'''
CASES = {
    "valid": ('''
        const button = scope.button(parent, .{ .title = "Open", .enabled = true, .alignment = .left, .on_click = ui.onClick(context, clicked) });
        _ = scope.textField(parent, .{ .on_change = ui.onChange(ui.TextField, context, changed), .on_command = ui.onCommand(context, command) });
        _ = ui.label(button.view(), .{ .text = "Child" });
    ''', None),
    "unknown_property": ('''
        _ = context;
        _ = scope.button(parent, .{ .titel = "Typo" });
    ''', "unknown UI property 'titel'"),
    "wrong_property_type": ('''
        _ = context;
        _ = scope.button(parent, .{ .enabled = "yes" });
    ''', "expected type 'bool'"),
    "raw_callback": ('''
        _ = context;
        _ = scope.button(parent, .{ .on_click = clicked });
    ''', "UI event requires a typed handler"),
    "wrong_return": ('''
        _ = scope.textField(parent, .{ .on_command = ui.onCommand(context, badCommand) });
    ''', "return type 'void' cannot cast into return type 'bool'"),
    "wrong_sender": ('''
        _ = scope.button(parent, .{ .on_click = ui.onClick(context, changed) });
    ''', "parameter 1 'ui.TextField' cannot cast into 'ui.Button'"),
    "wrong_context": ('''
        _ = scope.button(parent, .{ .on_click = ui.onClick(context.*, clicked) });
    ''', "parameter 0 '*wrong_context.Context' cannot cast into 'wrong_context.Context'"),
    "wrong_event": ('''
        _ = scope.textField(parent, .{ .on_change = ui.onClick(context, clicked) });
    ''', "UI handler does not match this control/event"),
    "wrong_parent": ('''
        const button = scope.button(parent, .{ .on_click = ui.onClick(context, clicked) });
        _ = ui.label(button, .{ .text = "Must explicitly use button.view()" });
    ''', "expected type 'ui.View', found 'ui.Button'"),
    "unsupported_event": ('''
        _ = scope.button(parent, .{ .on_change = ui.onChange(ui.TextField, context, changed) });
    ''', "unknown UI property 'on_change'"),
    "unhandled_layout_error": ('''
        _ = scope; _ = context;
        const row = ui.layout.row(parent, .{});
        row.arrange(&.{});
    ''', "!void' is ignored"),
}


def main():
    with tempfile.TemporaryDirectory(prefix="broder-ui-compile-") as directory:
        for name, (body, diagnostic) in CASES.items():
            path = Path(directory) / f"{name}.zig"
            path.write_text(PRELUDE + body + "\n}\n")
            result = subprocess.run(
                [ZIG, "build-obj", "-fno-emit-bin", "--dep", "ui", f"-Mroot={path}",
                 f"-Mui={ROOT / 'src/ui.zig'}", "-lc"],
                cwd=ROOT, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                timeout=60,
            )
            if diagnostic is None:
                assert result.returncode == 0, f"valid UI program rejected:\n{result.stdout}"
            else:
                assert result.returncode != 0, f"invalid program accepted: {name}"
                assert diagnostic in result.stdout, f"{name}: unexpected diagnostic:\n{result.stdout}"
            print(f"PASS {name}")
    print(f"UI API: 1 valid program and {len(CASES) - 1} compile-time rejection checks passed")


if __name__ == "__main__":
    main()
