//! Broder's colours for views built on `rui`. `rui` knows the system colours
//! and how to combine them; every colour named after a part of the browser is here.
const Color = @import("rui").Color;

pub const keycap = Color.primary.opacity(0.06);
pub const selection = Color.primary.opacity(0.12);
/// The palette's action capsule: the window background leaning toward the text colour.
pub const glass = Color.adaptive(Color.window.mix(.primary, 0.18), Color.window.mix(.primary, 0.22));

/// The tab strip's colours. They were hard-coded in the renderer and wait here
/// for the tab strip to move to `rui`.
pub const tabs = struct {
    pub const hover = Color.primary.opacity(0.08);
    pub const soft = Color.adaptive(Color.hex(0xE0E0E0).mix(.window, 0.06), Color.hex(0xC2C2C2).mix(.window, 0.06));
    pub const contrast = Color.hex(0xF5F5F5);
    pub const on_contrast = Color.hex(0x141414);
    pub const filled = Color.hex(0x1F66DB);
    pub const private_accent = Color.hex(0x9E6BEB);
    pub const private_selected = Color.hex(0x57338A).opacity(0.62);
    pub const private_inactive = Color.hex(0x57338A).opacity(0.24);
};
