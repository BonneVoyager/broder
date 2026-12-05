//! Platform-agnostic declarative reactive UI module.
//! Builds a persistent typed UI graph backed by signals and a binary command stream
//! that native renderers (SwiftUI, Jetpack Compose, Web) consume over the C ABI.
const std = @import("std");
pub const protocol = @import("protocol.zig");
pub const c_abi = @import("c_abi.zig");
const rt = @import("runtime.zig");
const list_mod = @import("list.zig");

pub const Runtime = rt.Runtime;
pub const Scope = rt.Scope;
pub const Signal = rt.Signal;
pub const Computed = rt.Computed;
pub const Binding = rt.Binding;
pub const Action = rt.Action;
pub const Node = rt.Node;
pub const Bytes = rt.Bytes;
pub const List = list_mod.List;

pub const NodeId = protocol.NodeId;
pub const SignalId = protocol.SignalId;
pub const ActionId = protocol.ActionId;
pub const NodeKind = protocol.NodeKind;
pub const Alignment = protocol.Alignment;
pub const Color = protocol.Color;
pub const FontWeight = protocol.FontWeight;
pub const Axis = protocol.Axis;
pub const ControlStyle = protocol.ControlStyle;
pub const Surface = protocol.Surface;

pub const infinity: f64 = -1;

pub fn Column(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.column);
    try applyContainerProps(scope.runtime, node.id, props, true);
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Row(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.row);
    try applyContainerProps(scope.runtime, node.id, props, true);
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Stack(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.stack);
    try applyContainerProps(scope.runtime, node.id, props, false);
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Scroll(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.scroll);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "axis")) {
            try applyEnumProp(scope.runtime, node.id, .axis, Axis, value);
        } else if (comptime std.mem.eql(u8, name, "scroll_to")) {
            try applyIntProp(scope.runtime, node.id, .scroll_to, value);
        } else if (comptime std.mem.eql(u8, name, "shows_indicators")) {
            try applyBoolProp(scope.runtime, node.id, .shows_indicators, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Scroll", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn LazyColumn(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.lazy_column);
    try applyContainerProps(scope.runtime, node.id, props, true);
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn LazyRow(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.lazy_row);
    try applyContainerProps(scope.runtime, node.id, props, true);
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Grid(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.grid);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "columns")) {
            try applyIntProp(scope.runtime, node.id, .columns, value);
        } else if (comptime std.mem.eql(u8, name, "spacing")) {
            try applyFloatProp(scope.runtime, node.id, .spacing, value);
        } else if (comptime std.mem.eql(u8, name, "alignment")) {
            try applyEnumProp(scope.runtime, node.id, .alignment, Alignment, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Grid", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Card(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.card);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "title")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "spacing")) {
            try applyFloatProp(scope.runtime, node.id, .spacing, value);
        } else if (comptime std.mem.eql(u8, name, "alignment")) {
            try applyEnumProp(scope.runtime, node.id, .alignment, Alignment, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Card", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Section(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.section);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "title")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "expanded")) {
            try applyBoolProp(scope.runtime, node.id, .expanded, value);
        } else if (comptime std.mem.eql(u8, name, "spacing")) {
            try applyFloatProp(scope.runtime, node.id, .spacing, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Section", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Divider(scope: *Scope) std.mem.Allocator.Error!Node {
    return scope.createNode(.divider);
}

pub fn Spacer(scope: *Scope) std.mem.Allocator.Error!Node {
    return scope.createNode(.spacer);
}

pub fn Text(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.text);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "font_size")) {
            try applyFloatProp(scope.runtime, node.id, .font_size, value);
        } else if (comptime std.mem.eql(u8, name, "weight")) {
            try applyEnumProp(scope.runtime, node.id, .font_weight, FontWeight, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else if (comptime std.mem.eql(u8, name, "monospaced")) {
            try applyBoolProp(scope.runtime, node.id, .monospaced, value);
        } else if (comptime std.mem.eql(u8, name, "selectable")) {
            try applyBoolProp(scope.runtime, node.id, .selectable, value);
        } else if (comptime std.mem.eql(u8, name, "line_limit")) {
            try applyIntProp(scope.runtime, node.id, .line_limit, value);
        } else if (comptime std.mem.eql(u8, name, "alignment")) {
            try applyEnumProp(scope.runtime, node.id, .alignment, Alignment, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Text", name, value);
        }
    }
    return node;
}

pub fn Icon(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.icon);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "name")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else if (comptime std.mem.eql(u8, name, "size")) {
            try applyFloatProp(scope.runtime, node.id, .font_size, value);
        } else if (comptime std.mem.eql(u8, name, "weight")) {
            try applyEnumProp(scope.runtime, node.id, .font_weight, FontWeight, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Icon", name, value);
        }
    }
    return node;
}

pub fn Label(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.label);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "icon")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else if (comptime std.mem.eql(u8, name, "font_size")) {
            try applyFloatProp(scope.runtime, node.id, .font_size, value);
        } else if (comptime std.mem.eql(u8, name, "weight")) {
            try applyEnumProp(scope.runtime, node.id, .font_weight, FontWeight, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Label", name, value);
        }
    }
    return node;
}

pub fn Badge(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.badge);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Badge", name, value);
        }
    }
    return node;
}

pub fn Image(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.image);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "bytes")) {
            try applyBytesProp(scope.runtime, node.id, .image_data, value);
        } else if (comptime std.mem.eql(u8, name, "fallback_icon") or std.mem.eql(u8, name, "icon")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else if (comptime std.mem.eql(u8, name, "size")) {
            try applyFloatProp(scope.runtime, node.id, .font_size, value);
        } else if (comptime std.mem.eql(u8, name, "weight")) {
            try applyEnumProp(scope.runtime, node.id, .font_weight, FontWeight, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Image", name, value);
        }
    }
    return node;
}

pub fn Progress(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.progress);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "fraction")) {
            try applyFloatProp(scope.runtime, node.id, .fraction, value);
        } else if (comptime std.mem.eql(u8, name, "indeterminate")) {
            try applyBoolProp(scope.runtime, node.id, .indeterminate, value);
        } else if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "style")) {
            try applyEnumProp(scope.runtime, node.id, .control_style, ControlStyle, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Progress", name, value);
        }
    }
    return node;
}

pub fn Button(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.button);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "icon")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else if (comptime std.mem.eql(u8, name, "style")) {
            try applyEnumProp(scope.runtime, node.id, .control_style, ControlStyle, value);
        } else if (comptime std.mem.eql(u8, name, "on_click")) {
            try applyAction(scope.runtime, node.id, .click, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Button", name, value);
        }
    }
    return node;
}

pub fn ButtonContent(scope: *Scope, props: anytype, children: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.button);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else if (comptime std.mem.eql(u8, name, "style")) {
            try applyEnumProp(scope.runtime, node.id, .control_style, ControlStyle, value);
        } else if (comptime std.mem.eql(u8, name, "spacing")) {
            try applyFloatProp(scope.runtime, node.id, .spacing, value);
        } else if (comptime std.mem.eql(u8, name, "on_click")) {
            try applyAction(scope.runtime, node.id, .click, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "ButtonContent", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, children);
    return node;
}

pub fn Link(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.link);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "url")) {
            try applyStringProp(scope.runtime, node.id, .url, value);
        } else if (comptime std.mem.eql(u8, name, "on_click")) {
            try applyAction(scope.runtime, node.id, .click, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Link", name, value);
        }
    }
    return node;
}

pub fn TextField(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.text_field);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "placeholder")) {
            try applyStringProp(scope.runtime, node.id, .placeholder, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "on_submit")) {
            try applyAction(scope.runtime, node.id, .submit, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "TextField", name, value);
        }
    }
    return node;
}

pub fn SecureField(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.secure_field);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "placeholder")) {
            try applyStringProp(scope.runtime, node.id, .placeholder, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "on_submit")) {
            try applyAction(scope.runtime, node.id, .submit, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "SecureField", name, value);
        }
    }
    return node;
}

pub fn TextEditor(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.text_editor);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "monospaced")) {
            try applyBoolProp(scope.runtime, node.id, .monospaced, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "TextEditor", name, value);
        }
    }
    return node;
}

pub fn Toggle(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.toggle);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "checked")) {
            try applyBoolProp(scope.runtime, node.id, .checked, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "style")) {
            try applyEnumProp(scope.runtime, node.id, .control_style, ControlStyle, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Toggle", name, value);
        }
    }
    return node;
}

pub fn Slider(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.slider);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "value")) {
            try applyFloatProp(scope.runtime, node.id, .value_f64, value);
        } else if (comptime std.mem.eql(u8, name, "min")) {
            try applyFloatProp(scope.runtime, node.id, .min_f64, value);
        } else if (comptime std.mem.eql(u8, name, "max")) {
            try applyFloatProp(scope.runtime, node.id, .max_f64, value);
        } else if (comptime std.mem.eql(u8, name, "step")) {
            try applyFloatProp(scope.runtime, node.id, .step_f64, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Slider", name, value);
        }
    }
    return node;
}

pub fn Stepper(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.stepper);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "value")) {
            try applyIntProp(scope.runtime, node.id, .value_i64, value);
        } else if (comptime std.mem.eql(u8, name, "min")) {
            try applyIntProp(scope.runtime, node.id, .min_i64, value);
        } else if (comptime std.mem.eql(u8, name, "max")) {
            try applyIntProp(scope.runtime, node.id, .max_i64, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Stepper", name, value);
        }
    }
    return node;
}

pub fn Picker(scope: *Scope, props: anytype, options: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.picker);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "selection")) {
            try applyIntProp(scope.runtime, node.id, .value_i64, value);
        } else if (comptime std.mem.eql(u8, name, "style")) {
            try applyEnumProp(scope.runtime, node.id, .control_style, ControlStyle, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "Picker", name, value);
        }
    }
    try appendChildren(scope.runtime, node.id, options);
    return node;
}

pub fn PickerOption(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.picker_option);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "tag")) {
            try applyIntProp(scope.runtime, node.id, .tag, value);
        } else if (comptime std.mem.eql(u8, name, "icon")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else {
            @compileError("unknown PickerOption property '" ++ name ++ "'");
        }
    }
    return node;
}

pub fn ContextMenu(scope: *Scope, props: anytype, content: Node, items: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.context_menu);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        try applyCommonProp(scope.runtime, node.id, "ContextMenu", name, value);
    }
    try scope.runtime.setIfBranches(node.id, content.id, .none);
    try appendChildren(scope.runtime, node.id, items);
    return node;
}

pub fn MenuItem(scope: *Scope, props: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.menu_item);
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime std.mem.eql(u8, name, "text")) {
            try applyStringProp(scope.runtime, node.id, .text, value);
        } else if (comptime std.mem.eql(u8, name, "icon")) {
            try applyStringProp(scope.runtime, node.id, .icon, value);
        } else if (comptime std.mem.eql(u8, name, "enabled")) {
            try applyBoolProp(scope.runtime, node.id, .enabled, value);
        } else if (comptime std.mem.eql(u8, name, "checked")) {
            try applyBoolProp(scope.runtime, node.id, .checked, value);
        } else if (comptime std.mem.eql(u8, name, "color")) {
            try applyEnumProp(scope.runtime, node.id, .color, Color, value);
        } else if (comptime std.mem.eql(u8, name, "on_click")) {
            try applyAction(scope.runtime, node.id, .click, value);
        } else {
            try applyCommonProp(scope.runtime, node.id, "MenuItem", name, value);
        }
    }
    return node;
}

pub fn If(scope: *Scope, condition: anytype, branches: anytype) std.mem.Allocator.Error!Node {
    const node = try scope.createNode(.if_node);
    try applyBoolProp(scope.runtime, node.id, .condition, condition);

    var then_id: NodeId = .none;
    var else_id: NodeId = .none;
    inline for (comptime std.meta.fieldNames(@TypeOf(branches))) |name| {
        const branch = @field(branches, name);
        if (comptime std.mem.eql(u8, name, "then")) {
            then_id = extractNodeId(branch);
        } else if (comptime std.mem.eql(u8, name, "otherwise")) {
            else_id = extractNodeId(branch);
        } else {
            @compileError("unknown If branch '" ++ name ++ "' (expected 'then' or 'otherwise')");
        }
    }
    try scope.runtime.setIfBranches(node.id, then_id, else_id);
    return node;
}

pub fn ForEach(scope: *Scope, list: anytype, context: anytype, comptime render_fn: anytype) std.mem.Allocator.Error!Node {
    return list.attachForEach(scope, context, render_fn);
}

fn applyCommonProp(
    runtime: *Runtime,
    node: NodeId,
    comptime widget_name: []const u8,
    comptime name: []const u8,
    value: anytype,
) std.mem.Allocator.Error!void {
    if (comptime std.mem.eql(u8, name, "padding")) {
        try applyFloatProp(runtime, node, .padding, value);
    } else if (comptime std.mem.eql(u8, name, "padding_h")) {
        try applyFloatProp(runtime, node, .padding_h, value);
    } else if (comptime std.mem.eql(u8, name, "padding_v")) {
        try applyFloatProp(runtime, node, .padding_v, value);
    } else if (comptime std.mem.eql(u8, name, "visible")) {
        try applyBoolProp(runtime, node, .visible, value);
    } else if (comptime std.mem.eql(u8, name, "opacity")) {
        try applyFloatProp(runtime, node, .opacity, value);
    } else if (comptime std.mem.eql(u8, name, "scale")) {
        try applyFloatProp(runtime, node, .scale, value);
    } else if (comptime std.mem.eql(u8, name, "clip_circle")) {
        try applyBoolProp(runtime, node, .clip_circle, value);
    } else if (comptime std.mem.eql(u8, name, "background")) {
        try applyEnumProp(runtime, node, .background, Surface, value);
    } else if (comptime std.mem.eql(u8, name, "corner_radius")) {
        try applyFloatProp(runtime, node, .corner_radius, value);
    } else if (comptime std.mem.eql(u8, name, "border_opacity")) {
        try applyFloatProp(runtime, node, .border_opacity, value);
    } else if (comptime std.mem.eql(u8, name, "border_width")) {
        try applyFloatProp(runtime, node, .border_width, value);
    } else if (comptime std.mem.eql(u8, name, "border_color")) {
        try applyEnumProp(runtime, node, .border_color, Color, value);
    } else if (comptime std.mem.eql(u8, name, "underline")) {
        try applyBoolProp(runtime, node, .underline, value);
    } else if (comptime std.mem.eql(u8, name, "animated")) {
        try applyBoolProp(runtime, node, .animated, value);
    } else if (comptime std.mem.eql(u8, name, "content_shape_rect")) {
        try applyBoolProp(runtime, node, .content_shape_rect, value);
    } else if (comptime std.mem.eql(u8, name, "hovered")) {
        try applyBoolProp(runtime, node, .hovered, value);
    } else if (comptime std.mem.eql(u8, name, "on_hover")) {
        try applyAction(runtime, node, .hover, value);
    } else if (comptime std.mem.eql(u8, name, "anchor_id")) {
        try applyIntProp(runtime, node, .anchor_id, value);
    } else if (comptime std.mem.eql(u8, name, "width")) {
        try applyFloatProp(runtime, node, .width, value);
    } else if (comptime std.mem.eql(u8, name, "height")) {
        try applyFloatProp(runtime, node, .height, value);
    } else if (comptime std.mem.eql(u8, name, "min_width")) {
        try applyFloatProp(runtime, node, .min_width, value);
    } else if (comptime std.mem.eql(u8, name, "max_width")) {
        try applyFloatProp(runtime, node, .max_width, value);
    } else if (comptime std.mem.eql(u8, name, "min_height")) {
        try applyFloatProp(runtime, node, .min_height, value);
    } else if (comptime std.mem.eql(u8, name, "max_height")) {
        try applyFloatProp(runtime, node, .max_height, value);
    } else if (comptime std.mem.eql(u8, name, "tooltip")) {
        try applyStringProp(runtime, node, .tooltip, value);
    } else if (comptime std.mem.eql(u8, name, "accessibility_label")) {
        try applyStringProp(runtime, node, .accessibility_label, value);
    } else {
        @compileError("unknown " ++ widget_name ++ " property '" ++ name ++ "'");
    }
}

fn applyContainerProps(runtime: *Runtime, node: NodeId, props: anytype, comptime allow_spacing: bool) std.mem.Allocator.Error!void {
    inline for (comptime std.meta.fieldNames(@TypeOf(props))) |name| {
        const value = @field(props, name);
        if (comptime allow_spacing and std.mem.eql(u8, name, "spacing")) {
            try applyFloatProp(runtime, node, .spacing, value);
        } else if (comptime std.mem.eql(u8, name, "alignment")) {
            try applyEnumProp(runtime, node, .alignment, Alignment, value);
        } else {
            try applyCommonProp(runtime, node, "container", name, value);
        }
    }
}

fn appendChildren(runtime: *Runtime, parent: NodeId, children: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(children);
    const info = @typeInfo(T);
    if (info != .@"struct" or !info.@"struct".is_tuple) {
        @compileError("children must be a tuple of ui.Node values");
    }
    inline for (children, 0..) |child, idx| {
        if (@TypeOf(child) != Node) {
            @compileError("expected ui.Node child, got " ++ @typeName(@TypeOf(child)));
        }
        try runtime.insertChild(parent, child.id, @intCast(idx));
    }
}

fn extractNodeId(branch: anytype) NodeId {
    const T = @TypeOf(branch);
    if (T == Node) return branch.id;
    if (T == ?Node) return if (branch) |n| n.id else .none;
    if (T == @TypeOf(null)) return .none;
    @compileError("If branch must be ui.Node or ?ui.Node, got " ++ @typeName(T));
}

fn applyStringProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding([]const u8)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal([]const u8)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed([]const u8)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else {
        const text: []const u8 = value;
        try runtime.setProp(node, prop, .{ .string = text });
    }
}

fn applyBytesProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding(Bytes)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal(Bytes)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed(Bytes)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else if (T == Bytes) {
        try runtime.setProp(node, prop, .{ .bytes = value.data });
    } else {
        const raw: []const u8 = value;
        try runtime.setProp(node, prop, .{ .bytes = raw });
    }
}

fn applyBoolProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding(bool)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal(bool)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed(bool)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else if (T == bool) {
        try runtime.setProp(node, prop, .{ .bool = value });
    } else {
        @compileError("expected bool or Binding(bool), got " ++ @typeName(T));
    }
}

fn applyIntProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding(i64)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal(i64)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed(i64)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else if (T == i64 or T == comptime_int) {
        try runtime.setProp(node, prop, .{ .i64 = @as(i64, value) });
    } else {
        @compileError("expected i64 or Binding(i64), got " ++ @typeName(T));
    }
}

fn applyFloatProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding(f64)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal(f64)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed(f64)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else if (T == f64 or T == comptime_float or T == comptime_int) {
        try runtime.setProp(node, prop, .{ .f64 = @as(f64, value) });
    } else {
        @compileError("expected f64 or Binding(f64), got " ++ @typeName(T));
    }
}

fn applyEnumProp(runtime: *Runtime, node: NodeId, prop: protocol.Prop, comptime E: type, value: anytype) std.mem.Allocator.Error!void {
    const T = @TypeOf(value);
    if (T == Binding(i64)) {
        try runtime.bindProp(node, prop, value.signal);
    } else if (T == Signal(i64)) {
        try runtime.bindProp(node, prop, value.id);
    } else if (T == Computed(i64)) {
        try runtime.bindProp(node, prop, value.signal_id);
    } else {
        const coerced: E = value;
        try runtime.setProp(node, prop, .{ .i64 = @intFromEnum(coerced) });
    }
}

fn applyAction(runtime: *Runtime, node: NodeId, event: protocol.Event, value: anytype) std.mem.Allocator.Error!void {
    if (@TypeOf(value) != Action) {
        @compileError("expected ui.Action created via scope.action(...), got " ++ @typeName(@TypeOf(value)));
    }
    try runtime.setAction(node, event, value.id);
}
