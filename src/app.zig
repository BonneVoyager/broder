const std = @import("std");
const builtin = @import("builtin");
const o = @import("objc.zig");
const native_ui = @import("ui_native.zig");
const ui = @import("ui.zig");
const palette = @import("palette.zig");
const palette_chrome = @import("palette_chrome.zig");
const tab_cell = @import("tab_cell.zig");
const page_contents = @import("page_contents.zig");
const tab_strip = @import("tab_strip.zig");
const tab_motion = @import("tab_animation.zig");
const tab_drag = @import("tab_drag.zig");
const favicons = @import("favicons.zig");
const browser_session = @import("browser_session.zig");
const web_host = @import("web_host.zig");
const gpu_process = @import("gpu_process.zig");
const window_features = @import("window_features.zig");
const internal_pages = @import("internal_pages.zig");
const internal_bridge = @import("internal_bridge.zig");
const agent = @import("agent.zig");
const settings_service = @import("settings_service.zig");
const chrome_look = @import("appearance.zig");
const app_links = @import("app_links.zig");
const settings_commands = @import("settings_commands.zig");
const history_service = @import("history_service.zig");
const extensions_bridge = @import("extensions_bridge.zig");
const j = @import("internal_json.zig");
pub var icon_cache = favicons.Cache{ .changed = iconsChanged };
const a = @import("address.zig");
const omnibox = @import("omnibox/input.zig");
const model = @import("store.zig");
const activity = @import("activity.zig");
const sql = @import("database.zig");
const policies = @import("policies.zig");
const adblock = @import("adblock.zig");
const downloads = @import("downloads.zig");
const observations = @import("observations.zig");
const web_inspector = @import("web_inspector.zig");
const file_types = @import("file_types.zig");
const passkeys = @import("passkeys.zig");
pub var blocker: ?adblock.Blocker = null;
pub var download_manager: ?downloads.Manager = null;
pub var extension_manager: Id = null;
const ExtensionReply = *const fn (Id, Id, Id, Id) callconv(.c) void;
pub extern "c" fn broder_extensions_create(Id, Id, *const fn () callconv(.c) void, *const fn (c_int, Id, Id, Id) callconv(.c) Id) Id;
extern "c" fn broder_extensions_destroy(Id) void;
pub extern "c" fn broder_extensions_controller(Id) Id;
extern "c" fn broder_extensions_sync(Id, Id) void;
extern "c" fn broder_extensions_toolbar(Id, Id) Id;
extern "c" fn broder_extensions_toolbar_width(Id, Id) f64;
extern "c" fn broder_extensions_sidebar(Id, Id) Id;
extern "c" fn broder_extensions_sidebar_width(Id, Id) f64;
extern "c" fn broder_extensions_tab_menu(Id, Id) Id;
extern "c" fn broder_extensions_allows_subframe(Id, Id, Id) bool;
extern "c" fn objc_setAssociatedObject(Id, *const anyopaque, Id, usize) void;
var proposed_menu_owner_key: u8 = 0;
extern "c" fn broder_extensions_request(Id, Id, Id, Id, ExtensionReply) void;
extern "c" fn broder_tab_drag_bind(Id, Id, Id, Id, Id) void;
extern "c" fn broder_tab_drag_indicator(Id, f64, bool) void;
extern "c" fn broder_permission(Id, isize) void;
extern "c" fn broder_web_zoom_event(Id, Id) void;
pub extern "c" fn broder_web_zoom_cancel(Id) void;
extern "c" fn broder_web_dismiss_transient_ui(Id) void;
extern "c" fn broder_web_zoom_discard(Id) void;
extern "c" fn broder_web_zoom_reset(Id) void;
pub extern "c" fn broder_web_zoom_is_pinching(Id) bool;
extern "c" fn broder_is_default_browser() bool;
extern "c" fn broder_default_browser_pending() bool;
extern "c" fn broder_set_default_browser(*const fn (Id) callconv(.c) void) void;
const Id = o.Id;
const send = o.send;
const str = o.string;
const alloc = std.heap.c_allocator;
pub extern "c" fn getenv([*:0]const u8) ?[*:0]const u8;
extern "c" fn broder_policy(Id, isize) void;
extern "c" fn broder_find(Id, Id, bool, ?*anyopaque, *const fn (?*anyopaque, bool) callconv(.c) void) void;
pub extern "c" fn broder_evaluate(Id, Id, ?*anyopaque, *const fn (?*anyopaque, Id, Id) callconv(.c) void) void;
extern "c" fn broder_block_copy(Id) Id;
extern "c" fn broder_block_release(Id) void;
extern "c" fn broder_alert_done(Id) void;
extern "c" fn broder_confirm_done(Id, bool) void;
extern "c" fn broder_prompt_done(Id, Id) void;
extern "c" fn broder_context_menu_done(Id, Id) void;
extern "c" fn broder_open_panel_done(Id, Id) void;
extern "c" fn broder_open_panel_create(Id, Id, ?*anyopaque, *const fn (?*anyopaque, Id) callconv(.c) void) Id;
extern "c" fn broder_open_panel_begin(Id, Id) void;
extern "c" fn broder_open_panel_cancel(Id) void;
extern "c" fn broder_document_open(Id, *const fn (Id, Id) callconv(.c) void) void;
extern "c" fn broder_document_save(Id, Id) void;
extern "c" fn broder_document_print(Id, Id) void;
extern "c" fn NSStringFromRect(o.Rect) Id;
pub extern "c" fn NSRectFromString(Id) o.Rect;
extern "c" var NSRunLoopCommonModes: Id;
extern "c" var NSEventTrackingRunLoopMode: Id;

pub var application: Id = null;
pub var delegate: Id = null;
pub var database: ?sql.Database = null;
pub var windows: std.ArrayList(*Window) = .empty;
pub var activity_tracker: ?activity.Tracker = null;
var activity_session: Id = null;
var activity_observer: Id = null;
var activity_suspended: u8 = 0;
var activity_needs_input = false;
extern "c" fn broder_activity_start(*const fn (c_uint) callconv(.c) void) Id;
extern "c" fn broder_activity_stop(Id) void;
pub var terminating = false;
pub var ready = false;
pub var pending_urls: std.ArrayList(Id) = .empty;
var default_browser_error: Id = null;
pub const command: usize = 1 << 20;
pub const shift: usize = 1 << 17;
pub const option: usize = 1 << 19;
pub const control: usize = 1 << 18;
// Application-wide window appearance; padding and radius follow its frame knobs.
var look: chrome_look.Look = .{};
pub var content_inset: f64 = 5;
pub const content_top: f64 = 41;
var content_radius: f64 = 10;
extern "c" fn broder_appearance_tint(Id, f64, f64, f64, f64, f64, f64, f64, f64) void;
extern "c" fn broder_appearance_grain(Id, f64) void;
extern "c" fn broder_appearance_fill(Id) void;
extern "c" fn broder_appearance_frame(Id, Id, f64, c_long, f64, bool, f64, f64, f64, f64, f64, f64, f64) void;
fn channels(color: chrome_look.Color) [3]f64 {
    return .{ @as(f64, @floatFromInt(color.r)) / 255, @as(f64, @floatFromInt(color.g)) / 255, @as(f64, @floatFromInt(color.b)) / 255 };
}
pub fn loadLook() void {
    look = if (database) |db| chrome_look.load(db) else .{};
    content_inset = look.frame_padding;
    content_radius = look.frame_radius;
}
fn appearanceChanged() void {
    loadLook();
    for (windows.items) |w| if (!w.closed) {
        w.applyLook();
        w.layout();
    };
}
fn contentFrame(size: o.Size) o.Rect {
    return o.rect(content_inset, content_top, @max(0, size.width - content_inset * 2), @max(0, size.height - content_top - content_inset));
}
pub const Action = enum(isize) { new_tab, new_window, new_private_window, address, palette, close_tab, close_window, close_others, reopen, reopen_tab, reopen_window, back, forward, reload, reload_origin, stop, history, downloads, settings, extensions, find, find_selection, find_next, find_previous, zoom_in, zoom_out, zoom_reset, next_tab, previous_tab, inspector, profile, open_file, save_page, print_page, fullscreen, minimize, quit, toggle_tab_orientation };
fn privateColor(lightness: f64) Id {
    return send(o.cls("NSColor"), "colorWithSRGBRed:green:blue:alpha:", Id, .{ lightness * 1.15, lightness * 0.72, lightness * 1.65, @as(f64, 1) });
}
// One retained request per document bounds unsolicited popup state. Returning
// nil to WebKit keeps window.open() synchronous and correctly returns null.
const BlockedPopup = struct {
    configuration: Id,
    request: Id,
    features: Id,
    notice_until: f64,
    fn deinit(self: BlockedPopup) void {
        o.release(self.configuration);
        o.release(self.request);
        o.release(self.features);
    }
};
const PendingAppLink = struct {
    url: Id,
    scheme: Id,
    origin: Id,
    fn deinit(self: PendingAppLink) void {
        o.release(self.url);
        o.release(self.scheme);
        o.release(self.origin);
    }
};
pub const Tab = struct {
    id: Id,
    kind: model.Kind,
    web: Id = null,
    observation: Id = null,
    url: Id = null,
    title: Id = null,
    draft: Id = null,
    last_url: Id = null,
    visit: ?i64 = null,
    navigation: Id = null,
    navigation_source: ?i64 = null,
    navigation_pending: bool = false,
    navigation_recorded: bool = false,
    cell: ?tab_cell.Cell = null,
    favicon: Id = null,
    icon_candidates: Id = null,
    icon_candidate: usize = 0,
    icon_generation: u64 = 0,
    blocked_popup: ?BlockedPopup = null,
    /// Set when the user cancels an app prompt. The document can ask again only
    /// from a user gesture, so a script cannot reopen the prompt in a loop.
    app_link_dismissed: bool = false,
    /// An app link requested while the tab was in the background. Like Chrome's
    /// tab-modal prompt, it is shown when the user selects the tab, unless the
    /// tab navigates first.
    pending_app_link: ?PendingAppLink = null,
    fn clearBlockedPopup(self: *Tab) void {
        if (self.blocked_popup) |popup| popup.deinit();
        self.blocked_popup = null;
    }
    fn clearPendingAppLink(self: *Tab) void {
        if (self.pending_app_link) |link| link.deinit();
        self.pending_app_link = null;
    }
    fn deinit(self: *Tab) void {
        agent.left(o.text(self.url), "");
        self.clearBlockedPopup();
        self.clearPendingAppLink();
        broder_web_zoom_discard(self.web);
        self.stopObserving();
        if (self.cell) |*cell| cell.remove();
        o.release(self.favicon);
        o.release(self.icon_candidates);
        if (self.web != null) {
            if (pageForKind(self.kind) != null) internal_bridge.dispose(self.web) else passkeys.unregister(self.web);
            web_inspector.close(self.web);
            send(self.web, "stopLoading", void, .{});
            send(self.web, "setNavigationDelegate:", void, .{@as(Id, null)});
            send(self.web, "setUIDelegate:", void, .{@as(Id, null)});
            native_ui.remove(self.web);
            // stopLoading only cancels navigation. Close the page even when a
            // native event, inspector, or pending snapshot still retains its view.
            send(self.web, "_close", void, .{});
            o.release(self.web);
            // WebKit's GPU process can keep a closed page's surfaces.
            gpu_process.scheduleCheck(collectWebViews);
        }
        o.release(self.id);
        o.release(self.url);
        o.release(self.title);
        o.release(self.draft);
        o.release(self.last_url);
        o.release(self.navigation);
        alloc.destroy(self);
    }
    pub fn stopObserving(self: *Tab) void {
        observations.broder_observation_stop(self.observation);
        self.observation = null;
    }
    pub fn observe(self: *Tab) void {
        self.stopObserving();
        self.observation = observations.broder_observe_web(self.web, null, webChanged);
    }
};
const Result = struct {
    title: Id,
    subtitle: Id,
    symbol: Id,
    action: Id,
    address: Id,
    tab: Id,
    window: Id,
    source_visit: ?i64 = null,
    pub fn deinit(self: Result) void {
        inline for (.{ "title", "subtitle", "symbol", "action", "address", "tab", "window" }) |field| o.release(@field(self, field));
    }
};
const AppLink = struct {
    url: Id,
    scheme: Id,
    apps: Id,
    icon: Id,
    title: ui.Label,
    accept: ui.Button,
    picker: ?ui.Picker = null,
    always: ?ui.Checkbox = null,
    make_default: ?ui.Checkbox = null,
    fn app(self: AppLink) Id {
        const index: usize = if (self.picker) |picker| @intCast(picker.selection() orelse 0) else 0;
        return send(self.apps, "objectAtIndex:", Id, .{index});
    }
    fn deinit(self: AppLink) void {
        o.release(self.url);
        o.release(self.scheme);
        o.release(self.apps);
    }
};
pub const Dialog = struct { tab: *Tab, block: Id, kind: enum { alert, confirm, prompt, permission, app_link, notice }, origin: Id = null, permission_kinds: []const policies.Kind = &.{}, app_link: ?AppLink = null };
const FilePanel = struct { tab: *Tab, session: Id };
const WindowAction = struct { window: *Window, action: Action };
fn commandClicked(context: WindowAction, _: ui.Button) void {
    perform(context.window, context.action) catch |err| report(err);
}
pub fn v(object: Id) ui.View {
    return ui.native.view(object);
}

pub const Window = struct {
    const DownloadProgress = struct { id: Id, progress: ui.Progress, label: ui.Label };
    pub const Mode = enum { regular, private };
    mode: Mode = .regular,
    popup: bool = false,
    popup_header: ?page_contents.Contents = null,
    session: ?*browser_session.Session = null,
    private_badge: Id = null,
    extension_toolbar: Id = null,
    ui_scope: ui.Scope,
    native: Id,
    root: Id,
    backdrop: Id,
    window_glass: Id = null,
    /// Gradient tint and film grain above the window glass, below the chrome.
    tint_view: Id = null,
    grain_view: Id = null,
    /// Casts the content frame's shadow; content itself clips to its corners.
    frame_shadow: Id = null,
    strip: Id,
    strip_scroll: Id,
    strip_doc: Id,
    strip_tabs: Id,
    vertical_tabs: bool = false,
    tab_drag_active: bool = false,
    tab_drag_external: bool = false,
    tab_drag_window_hidden: bool = false,
    tab_drop_slot: usize = 0,
    rendered_tab_count: usize = 0,
    new_tab_button: ?ui.Button = null,
    new_tab_icon: ?ui.Image = null,
    new_tab_title: ?ui.Label = null,
    new_tab_vertical: ?bool = null,
    new_tab_hover: Id = null,
    download_progress: std.ArrayList(DownloadProgress) = .empty,
    content: Id,
    native_page: Id = null,
    native_scroll: ?ui.Scroll = null,
    store: model.Store,
    tabs: std.ArrayList(*Tab) = .empty,
    overlay: Id = null,
    surface: Id = null,
    input: Id = null,
    results_view: Id = null,
    results_scroll: Id = null,
    results: std.ArrayList(Result) = .empty,
    selection: usize = 0,
    palette_rows: ?palette.Rows = null,
    palette_actions: ?palette_chrome.Footer = null,
    footer: Id = null,
    palette_escape: Id = null,
    palette_embedded: bool = false,
    find_panel: Id = null,
    find_input: Id = null,
    find_message: Id = null,
    dialog: ?Dialog = null,
    file_panel: ?FilePanel = null,
    dialog_input: Id = null,
    rendered_tab: Id = null,
    closed: bool = false,
    attachment_timer: Id = null,
    attachment_expiry: ?f64 = null,

    pub fn childWindow(self: *Window, url: Id, create_initial: bool) !*Window {
        return self.childWindowFrom(url, create_initial, if (self.selected()) |tab| tab.visit else null);
    }
    fn childWindowFrom(self: *Window, url: Id, create_initial: bool, source: ?i64) !*Window {
        const child = try makeWindowMode(null, null, false, self.mode, self);
        errdefer closeWindow(child);
        if (create_initial or url != null) {
            const id = try child.store.add(.web, url, true);
            try model.setVisitSource(child.store.db, id, source);
            try child.sync();
        }
        return child;
    }
    fn supportsAction(self: *Window, action: Action) bool {
        if (!self.popup) return true;
        return switch (action) {
            .address, .palette, .new_tab, .reopen, .reopen_tab, .open_file, .history, .downloads, .settings, .extensions, .toggle_tab_orientation, .next_tab, .previous_tab, .close_others => false,
            else => true,
        };
    }
    fn releaseStorage(self: *Window) void {
        const session = self.session orelse return;
        self.session = null;
        session.release();
    }
    pub fn downloadManager(self: *Window) ?*downloads.Manager {
        if (self.closed) return null;
        if (self.session) |session| return &session.download_manager;
        return if (download_manager) |*manager| manager else null;
    }
    pub fn iconCache(self: *Window) *favicons.Cache {
        std.debug.assert(!self.closed);
        return if (self.session) |session| &session.icons else &icon_cache;
    }
    fn navigationIcon(self: *Window, tab: *Tab, url: Id) void {
        const cached = self.iconCache().forPage(url);
        const previous_origin = a.origin(a.url(o.text(tab.url)));
        const same_origin = previous_origin != null and eq(previous_origin, a.origin(url));
        if (cached == null and same_origin and tab.favicon != null) return;
        const image = o.retain(cached);
        o.release(tab.favicon);
        tab.favicon = image;
    }
    pub fn configureWeb(self: *Window, config: Id) void {
        std.debug.assert(!self.closed);
        web_host.configure(config, if (self.session) |session| session.website_data else null, if (blocker) |*b| b else null, highRefreshRate());
        // Explicitly clear inherited controllers in private popup configurations.
        send(config, "setWebExtensionController:", void, .{if (self.mode == .regular and extension_manager != null) broder_extensions_controller(extension_manager) else @as(Id, null)});
    }
    fn createWebView(self: *Window, tab: *Tab, config: Id) void {
        std.debug.assert(tab.web == null and tab.kind == .web);
        self.configureWeb(config);
        tab.web = web_host.create(native_ui.bounds(self.content), config, delegate, self.mode == .private, userAgent());
        tab.observe();
    }
    pub fn ensureWebView(self: *Window, tab: *Tab) void {
        if (tab.web != null) return;
        const config = o.new("WKWebViewConfiguration");
        defer o.release(config);
        self.createWebView(tab, config);
    }
    pub fn selected(self: *Window) ?*Tab {
        const id = self.store.selected() catch return null;
        for (self.tabs.items) |tab| if (eq(tab.id, id)) {
            return tab;
        };
        return null;
    }
    pub fn showingStartPage(self: *Window) bool {
        if (self.popup) return false;
        const tab = self.selected() orelse return false;
        return tab.kind == .web and tab.web == null and o.text(tab.url).len == 0;
    }
    pub fn web(self: *Window) Id {
        return if (self.selected()) |tab| tab.web else null;
    }
    pub fn addLinkTab(self: *Window, source: Id, url: Id, select_tab: bool) !Id {
        var source_visit: ?i64 = null;
        for (self.tabs.items) |tab| if (eq(tab.id, source)) {
            source_visit = tab.visit;
            break;
        };
        return self.addLinkTabFrom(source, url, select_tab, source_visit);
    }
    fn addLinkTabFrom(self: *Window, source: Id, url: Id, select_tab: bool, source_visit: ?i64) !Id {
        if (self.popup) return error.PopupWindowFull;
        const id = try self.store.addFrom(source, url, select_tab);
        try model.setVisitSource(self.store.db, id, source_visit);
        return id;
    }
    fn syncTabs(self: *Window) !void {
        const rows = try self.store.rows();
        defer rows.deinit();
        var updated: std.ArrayList(*Tab) = .empty;
        errdefer {
            // Existing tabs still belong to self.tabs until the list commits.
            // New tabs already own WebViews and observers, even before attach.
            for (updated.items) |tab| {
                if (std.mem.indexOfScalar(*Tab, self.tabs.items, tab) == null) tab.deinit();
            }
            updated.deinit(alloc);
        }
        while (try rows.next()) {
            var existing: ?*Tab = null;
            for (self.tabs.items) |tab| {
                if (std.mem.eql(u8, o.text(tab.id), rows.text(0))) {
                    existing = tab;
                    break;
                }
            }
            if (existing) |tab| try updated.append(alloc, tab) else {
                const kind = std.meta.stringToEnum(model.Kind, rows.text(1)) orelse return error.InvalidTabKind;
                const tab = try alloc.create(Tab);
                tab.* = .{ .id = o.retain(str(rows.text(0))), .kind = kind, .url = o.retain(str(rows.text(2))), .title = o.retain(str(rows.text(3))) };
                errdefer tab.deinit();
                if (pageForKind(tab.kind)) |page| {
                    o.release(tab.url);
                    tab.url = o.retain(str(internal_pages.url(page)));
                    tab.web = internal_bridge.create(native_ui.bounds(self.content), "BroderWebView", page, internalDispatch);
                    if (tab.web == null) return error.InternalPageUnavailable;
                    tab.observe();
                } else if (tab.kind == .web and o.text(tab.url).len > 0) try load(self, tab, a.url(o.text(tab.url)));
                try updated.append(alloc, tab);
            }
        }
        for (self.tabs.items) |tab| {
            var found = false;
            for (updated.items) |item| {
                if (item == tab) {
                    found = true;
                    break;
                }
            }
            if (!found) {
                if (self.file_panel) |panel| if (panel.tab == tab) self.cancelFilePanel();
                if (self.dialog) |d| {
                    if (d.tab == tab) self.finishDialog(false);
                }
                endTabActivity(self, tab, .close);
                tab.deinit();
            }
        }
        self.tabs.deinit(alloc);
        self.tabs = updated;
    }
    pub fn sync(self: *Window) !void {
        if (self.popup and try self.store.count() > 1) return error.PopupWindowFull;
        // Once committed, self.tabs must survive any later attachment/UI error.
        try self.syncTabs();
        if (self.popup) {
            self.store.palette = false;
            // Restored blank popups still get a web document, never an editable
            // start page. Related WebKit windows already supply their own view.
            if (self.selected()) |tab| if (tab.kind == .web and tab.web == null) try load(self, tab, a.url("about:blank"));
        }
        reconcileActivity(.tab_switch, false);
        const tab = self.selected();
        if (self.file_panel) |panel| if (tab != panel.tab) self.cancelFilePanel();
        self.renderTabs();
        self.updateWindowTitle();
        try self.attach();
        const id = if (tab) |t| t.id else null;
        if (!eq(id, self.rendered_tab)) {
            self.dismissFind();
            if (self.dialog) |d| {
                if (tab == null or d.tab != tab.?) self.finishDialog(false);
            }
            self.dismissPalette();
            if (self.native_page != null) {
                native_ui.remove(self.native_page);
                self.native_page = null;
                self.native_scroll = null;
                self.clearDownloadProgress();
            }
            o.release(self.rendered_tab);
            self.rendered_tab = o.retain(id);
            if (tab) |t| {
                if (t.kind == .downloads) try self.renderNative(t.kind) else if (self.showingStartPage()) self.renderEmpty();
            }
        }
        syncExtensions();
        self.layout();
        self.revealSelectedTab();
        if (self.showingStartPage()) {
            if (self.input == null) try self.presentPalette(false);
            self.store.palette = true;
        }
        if (tab) |t| if (t.pending_app_link) |link| if (self.dialog == null and !self.store.palette) {
            t.pending_app_link = null;
            defer link.deinit();
            // The apps can change while the tab waits in the background.
            const apps = app_links.handlers(link.url);
            if (send(apps, "count", usize, .{}) > 0) self.showAppLink(t, link.url, o.text(link.scheme), link.origin, apps);
        };
        if (!self.store.palette and self.dialog == null and !webFullscreen(self.web())) _ = send(self.native, "makeFirstResponder:", bool, .{self.web()});
    }
    pub fn attach(self: *Window) !void {
        if (self.closed) return;
        const current = self.selected();
        const attached = try self.store.attached(model.now());
        defer attached.deinit();
        var ids: [10]Id = @splat(null);
        var n: usize = 0;
        var expiry: ?f64 = null;
        while (try attached.next()) {
            ids[n] = str(attached.text(0));
            n += 1;
            if (!attached.isNull(1)) expiry = @min(expiry orelse std.math.inf(f64), attached.real(1));
        }
        self.scheduleAttachmentExpiry(expiry);
        for (self.tabs.items) |tab| {
            if (tab.web == null) continue;
            if (current != tab) {
                passkeys.cancel(tab.web);
                broder_web_zoom_cancel(tab.web);
                if (!send(tab.web, "isHidden", bool, .{})) broder_web_dismiss_transient_ui(tab.web);
            }
            // WebKit temporarily replaces this view with a placeholder and owns
            // its parent/frame throughout entry, presentation and exit.
            if (webFullscreen(tab.web)) continue;
            var keep = false;
            for (ids[0..n]) |id| {
                if (eq(id, tab.id)) {
                    keep = true;
                    break;
                }
            }
            if (keep) {
                if (send(tab.web, "superview", Id, .{}) != self.content) native_ui.add(self.content, tab.web);
                send(tab.web, "setHidden:", void, .{current != tab});
                native_ui.frame(tab.web, native_ui.bounds(self.content));
            } else native_ui.remove(tab.web);
        }
    }
    fn cancelAttachmentExpiry(self: *Window) void {
        send(self.attachment_timer, "invalidate", void, .{});
        o.release(self.attachment_timer);
        self.attachment_timer = null;
        self.attachment_expiry = null;
    }
    fn scheduleAttachmentExpiry(self: *Window, expiry: ?f64) void {
        if (self.attachment_expiry == expiry) return;
        self.cancelAttachmentExpiry();
        const at = expiry orelse return;
        self.attachment_expiry = at;
        const date = send(o.cls("NSDate"), "dateWithTimeIntervalSince1970:", Id, .{at});
        self.attachment_timer = o.retain(send(o.cls("NSTimer"), "timerWithTimeInterval:target:selector:userInfo:repeats:", Id, .{ @max(0, at - model.now()), delegate, o.sel("attachmentExpired:"), self.native, false }));
        send(self.attachment_timer, "setFireDate:", void, .{date});
        send(send(o.cls("NSRunLoop"), "mainRunLoop", Id, .{}), "addTimer:forMode:", void, .{ self.attachment_timer, NSRunLoopCommonModes });
    }
    fn renderTabs(self: *Window) void {
        if (self.popup) {
            if (self.selected()) |tab| self.updateTab(tab, 0, tab);
            return;
        }
        const current = self.selected();
        const animate = self.rendered_tab_count != 0 and self.rendered_tab_count != self.tabs.items.len;
        for (self.tabs.items, 0..) |tab, i| {
            if (tab.cell == null) {
                tab.cell = tab_cell.Cell.init(&self.ui_scope, v(self.strip_tabs), self, tabCallback, tabCloseCallback, tab.kind.symbol());
                tab.cell.?.contents.configurePopupAction(&self.ui_scope, tab.cell.?.root, self, openBlockedPopupClicked);
                tab.cell.?.opening = self.rendered_tab_count != 0;
                const menu = o.new("NSMenu");
                send(menu, "setDelegate:", void, .{delegate});
                _ = menuItem(menu, "Close Tab", "closeTabItem:", "", 0, @intCast(i));
                _ = menuItem(menu, "Close Other Tabs", "closeOthersItem:", "", 0, @intCast(i));
                _ = menuItem(menu, "Move to New Window", "moveTabItem:", "", 0, @intCast(i));
                _ = menuItem(menu, "Copy Address", "copyTabItem:", "", 0, @intCast(i));
                for (0..send(menu, "numberOfItems", usize, .{})) |item_index| {
                    send(send(menu, "itemAtIndex:", Id, .{item_index}), "setRepresentedObject:", void, .{tab.id});
                }
                self.addTabBarMenuItems(menu);
                send(ui.native.id(tab.cell.?.button), "setMenu:", void, .{menu});
                o.release(menu);
            }
            self.updateTab(tab, i, current);
        }
        if (self.new_tab_button == null) {
            const button = ui.native.button(&self.ui_scope, v(self.strip_tabs), "BroderUIHoverButton", .{ .accessibility_label = "New Tab", .on_click = ui.onClick(WindowAction{ .window = self, .action = Action.new_tab }, commandClicked) });
            const icon = ui.image(button.view(), .{ .symbol = "plus", .point_size = 16, .frame = o.rect(6, 7, 16, 16) });
            send(ui.native.id(icon), "setImageScaling:", void, .{@as(usize, 3)}); // Fit the favicon-sized slot, including upscaling.
            send(ui.native.id(button), "setWantsLayer:", void, .{true});
            self.new_tab_button = button;
            self.new_tab_icon = icon;
            self.new_tab_title = ui.label(button.view(), .{ .text = "New Tab", .font_size = 13, .color = .secondary });
        }
        self.layoutTabsAnimated(animate);
        self.rendered_tab_count = self.tabs.items.len;
    }
    fn updateTab(self: *Window, tab: *Tab, index: usize, current: ?*Tab) void {
        // The selected tab shows its address, except an agent chat: its loopback address says nothing, its question does.
        const title = if (self.popup) (if (o.text(tab.url).len > 0) o.text(tab.url) else "about:blank") else if (tab == current and tab.kind == .web and o.text(tab.url).len > 0 and !agent.owns(a.url(o.text(tab.url)))) o.text(tab.url) else o.text(tab.title);
        const contents = if (self.popup) (if (self.popup_header) |*header| header else return) else (if (tab.cell) |*cell| &cell.contents else return);
        contents.setPopupBlocked(tab.blocked_popup != null, if (tab.blocked_popup) |popup| model.now() < popup.notice_until else false);
        contents.setLoading(tab.web != null and send(tab.web, "isLoading", bool, .{}));
        contents.setPlayingAudio(send(tab.web, "respondsToSelector:", bool, .{o.sel("_isPlayingAudio")}) and send(tab.web, "_isPlayingAudio", bool, .{}));
        if (self.popup) {
            send(ui.native.id(contents.root), "setAccessibilityRole:", void, .{str(if (tab.blocked_popup != null) "AXGroup" else "AXStaticText")});
            contents.update(title, tab.favicon, tab.kind.symbol());
            return;
        }
        if (tab.cell) |*cell| {
            cell.update(index, title, tab == current, tab.favicon, tab.kind.symbol());
            const preview_content = if (tab.web != null) tab.web else if (tab == current) self.content else null;
            broder_tab_drag_bind(ui.native.id(cell.button), self.strip_doc, tab.id, preview_content, tab.title);
            if (self.mode == .private) {
                cell.setStyle(.classic);
                if (cell.glass != null) {
                    send(cell.glass, "setTintColor:", void, .{privateColor(0.10)});
                } else native_ui.background(ui.native.id(cell.root), if (tab == current) self.contentBackground() else privateColor(0.18), 6);
            }
        }
    }
    fn updateWindowTitle(self: *Window) void {
        const title = if (self.selected()) |tab| tabMenuTitle(tab) else str("Broder");
        const suffix = if (self.mode == .private) " — Broder — Private Browsing" else " — Broder";
        send(self.native, "setTitle:", void, .{send(title, "stringByAppendingString:", Id, .{str(suffix)})});
    }
    pub fn updateTabMetadata(self: *Window, tab: *Tab) void {
        if (tab == self.selected()) self.updateWindowTitle();
        for (self.tabs.items, 0..) |item, i| if (item == tab) {
            self.updateTab(tab, i, self.selected());
            return;
        };
    }
    pub fn layoutTabs(self: *Window) void {
        self.layoutTabsAnimated(false);
    }
    pub fn tabLayout(self: *Window) tab_strip.Layout {
        const count = self.tabs.items.len + @intFromBool(self.tab_drag_external);
        const width = send(self.strip_scroll, "contentSize", o.Size, .{}).width;
        return if (self.vertical_tabs) tab_strip.Layout.initVertical(width, count) else tab_strip.Layout.init(width, count);
    }
    fn layoutTabsAnimated(self: *Window, animate: bool) void {
        if (self.popup) return;
        const geometry = self.tabLayout();
        const viewport = send(self.strip_scroll, "contentSize", o.Size, .{});
        const frame = o.rect(0, 0, viewport.width, geometry.documentHeight(viewport.height));
        if (!std.meta.eql(v(self.strip_doc).frame(), frame)) native_ui.frame(self.strip_doc, frame);
        if (!std.meta.eql(v(self.strip_tabs).frame(), frame)) native_ui.frame(self.strip_tabs, frame);
        for (self.tabs.items) |tab| if (tab.cell) |*cell| cell.layout(geometry, animate);
        if (self.new_tab_button) |button| {
            if (self.new_tab_vertical != self.vertical_tabs) {
                self.new_tab_vertical = self.vertical_tabs;
                self.new_tab_icon.?.view().setFrame(o.rect(if (self.vertical_tabs) 12 else 6, 7, 16, 16));
                send(ui.native.id(self.new_tab_icon.?), "setContentTintColor:", void, .{if (self.vertical_tabs) native_ui.color("secondaryLabelColor") else native_ui.color("labelColor")});
                self.new_tab_title.?.view().setHidden(!self.vertical_tabs);
                if (self.vertical_tabs) {
                    native_ui.background(ui.native.id(button), native_ui.color("clearColor"), 15);
                    send(send(ui.native.id(button), "layer", Id, .{}), "setMasksToBounds:", void, .{true});
                    self.new_tab_hover = tab_cell.inactiveBackdrop(button.view());
                    if (self.mode == .private) send(self.new_tab_hover, "setTintColor:", void, .{privateColor(0.10)});
                    send(self.new_tab_hover, "setHidden:", void, .{true});
                    send(ui.native.id(button), "addSubview:positioned:relativeTo:", void, .{ self.new_tab_hover, @as(isize, -1), ui.native.id(self.new_tab_icon.?) });
                } else {
                    send(ui.native.id(button), "setHoverBackground:", void, .{@as(Id, null)});
                    native_ui.remove(self.new_tab_hover);
                    self.new_tab_hover = null;
                }
                send(ui.native.id(button), "setHoverBackground:", void, .{self.new_tab_hover});
            }
            self.new_tab_title.?.view().setFrame(o.rect(36, 6, @max(0, geometry.width - 46), 18));
            const target = o.rect(if (geometry.vertical) tab_strip.inset else geometry.buttonX(), if (geometry.vertical) geometry.buttonX() else 5, if (geometry.vertical) geometry.width else tab_strip.button_width, 30);
            if (!std.meta.eql(button.view().frame(), target)) tab_motion.frame(ui.native.id(button), target, animate);
            native_ui.frame(self.new_tab_hover, native_ui.bounds(ui.native.id(button)));
        }
    }
    fn configureTabScroller(self: *Window) void {
        send(self.strip_scroll, "setHasVerticalScroller:", void, .{self.vertical_tabs});
        if (self.vertical_tabs) {
            const scroller = send(self.strip_scroll, "verticalScroller", Id, .{});
            send(scroller, "setControlSize:", void, .{@as(usize, 1)}); // NSControlSizeSmall
            send(scroller, "setAlphaValue:", void, .{@as(f64, 0.35)});
            send(self.strip_scroll, "tile", void, .{});
        }
    }
    fn revealSelectedTab(self: *Window) void {
        if (!self.vertical_tabs or self.tab_drag_active) return;
        const tab = self.selected() orelse return;
        if (tab.cell) |cell| _ = send(self.strip_doc, "scrollRectToVisible:", bool, .{cell.root.frame()});
    }
    fn addTabBarMenuItems(self: *Window, menu: Id) void {
        const extensions_item = menuItem(menu, "Extensions", "tabBarExtensions:", "", 0, 0);
        send(extensions_item, "setIdentifier:", void, .{str("BroderExtensionMenu")});
        send(extensions_item, "setRepresentedObject:", void, .{self.store.window});
        const toggle = menuItem(menu, "Vertical Tabs", "toggleVerticalTabs:", "", 0, 0);
        send(toggle, "setRepresentedObject:", void, .{self.store.window});
        send(toggle, "setState:", void, .{@as(isize, if (self.vertical_tabs) 1 else 0)});
    }
    pub fn verticalHeaderMenu(self: *Window, point: o.Point) Id {
        if (self.popup or !self.vertical_tabs or self.overlay != null or self.file_panel != null or !tab_drag.contains(point, o.rect(0, 0, content_inset + tab_strip.sidebar_width, content_top))) return null;
        const tab = self.selected() orelse return null;
        return if (tab.cell) |cell| send(ui.native.id(cell.button), "menu", Id, .{}) else null;
    }
    pub fn setVerticalTabs(self: *Window, vertical: bool) !void {
        try self.store.db.setSetting("tabs.vertical", if (vertical) "1" else "0");
        // Private windows share only their session's in-memory preference.
        for (windows.items) |other| {
            if (other.closed or other.store.db.handle != self.store.db.handle) continue;
            broder_tab_drag_exit(other.strip_doc);
            other.vertical_tabs = vertical;
            send(other.strip_doc, "setVertical:", void, .{vertical});
            other.configureTabScroller();
            const clip = send(other.strip_scroll, "contentView", Id, .{});
            send(clip, "scrollToPoint:", void, .{o.Point{}});
            send(other.strip_scroll, "reflectScrolledClipView:", void, .{clip});
            other.layout();
            other.revealSelectedTab();
            if (other.input != null and other.dialog == null) try other.search();
        }
    }
    fn contentBackground(self: *Window) Id {
        if (self.mode == .private) return privateColor(0.30);
        const style = if (self.selected()) |tab| if (tab.cell) |cell| cell.style else null else null;
        return tab_cell.selectedBackground(v(self.root), style);
    }
    fn renderEmpty(self: *Window) void {
        // The native palette is the page. Empty tabs allocate no WebKit view.
        const page = native_ui.view("BroderView", native_ui.bounds(self.content));
        native_ui.add(self.content, page);
        o.release(page);
        self.native_page = page;
    }
    fn paletteFrame(self: *Window) o.Rect {
        const size = native_ui.bounds(self.root).size;
        const top = @min(84, size.height * 0.1);
        const page = if (self.palette_embedded and self.vertical_tabs and !self.popup) v(self.content).frame() else native_ui.bounds(self.root);
        const width = @min(750, page.size.width - 48);
        const height = @min(475, size.height - top - 24);
        const frame = o.rect(page.origin.x + (page.size.width - width) / 2, top, width, height);
        // Both presentations occupy exactly the same window coordinates.
        return if (self.palette_embedded)
            send(self.native_page, "convertRect:fromView:", o.Rect, .{ frame, self.root })
        else
            frame;
    }
    pub fn layout(self: *Window) void {
        const size = native_ui.bounds(self.root).size;
        const vertical = self.vertical_tabs and !self.popup;
        native_ui.frame(self.backdrop, native_ui.bounds(self.root));
        native_ui.frame(self.window_glass, native_ui.bounds(self.root));
        native_ui.frame(self.tint_view, native_ui.bounds(self.root));
        native_ui.frame(self.grain_view, native_ui.bounds(self.root));
        if (self.tint_view != null) broder_appearance_fill(self.tint_view);
        var strip_right = size.width - 12;
        if (self.private_badge != null) {
            const window_control = send(self.native, "standardWindowButton:", Id, .{@as(usize, 2)});
            const control_frame = send(self.root, "convertRect:fromView:", o.Rect, .{ send(window_control, "frame", o.Rect, .{}), send(window_control, "superview", Id, .{}) });
            const margin = @max(0, 82 + tab_cell.inset - control_frame.origin.x - control_frame.size.width);
            const label_size = send(self.private_badge, "fittingSize", o.Size, .{});
            const label_x = if (vertical) 82 else size.width - margin - label_size.width;
            native_ui.frame(self.private_badge, o.rect(label_x, (40 - label_size.height) / 2, label_size.width, label_size.height));
            strip_right = label_x - margin;
        }
        if (!self.popup and self.extension_toolbar != null and extension_manager != null) {
            const available = if (vertical) content_inset + tab_strip.sidebar_width - 82 else strip_right - 200;
            const width = @min(@max(0, available), broder_extensions_toolbar_width(extension_manager, self.native));
            native_ui.frame(self.extension_toolbar, o.rect(if (vertical) 82 else strip_right - width, 0, width, 40));
            if (!vertical) strip_right -= width;
        }
        if (self.popup_header) |*header| {
            const frame = o.rect(82, 5, @max(0, strip_right - 82), 30);
            header.root.setFrame(frame);
            header.layout(frame.size.width);
        }
        native_ui.frame(self.strip, if (vertical)
            o.rect(content_inset, content_top, tab_strip.sidebar_width, @max(0, size.height - content_top - content_inset))
        else
            o.rect(82, 0, @max(0, strip_right - 82), 40));
        native_ui.frame(self.strip_scroll, native_ui.bounds(self.strip));
        self.layoutTabs();
        var page_frame = contentFrame(size);
        if (vertical) {
            page_frame.origin.x += tab_strip.sidebar_width + content_inset;
            page_frame.size.width = @max(0, page_frame.size.width - tab_strip.sidebar_width - content_inset);
            page_frame.origin.y = content_inset;
            page_frame.size.height = @max(0, size.height - content_inset * 2);
        }
        if (!self.popup and self.mode == .regular and extension_manager != null) {
            if (broder_extensions_sidebar(extension_manager, self.native)) |sidebar| {
                const width = @min(broder_extensions_sidebar_width(extension_manager, self.native), @max(0, page_frame.size.width - 240));
                if (send(sidebar, "superview", Id, .{}) != self.root) native_ui.add(self.root, sidebar);
                native_ui.frame(sidebar, o.rect(page_frame.origin.x + page_frame.size.width - width, page_frame.origin.y, width, page_frame.size.height));
                page_frame.size.width = @max(0, page_frame.size.width - width - content_inset);
            }
        }
        native_ui.frame(self.content, page_frame);
        const start_page = self.showingStartPage();
        const background = if (start_page) native_ui.color("clearColor") else self.contentBackground();
        native_ui.background(self.content, background, if (start_page) 0 else content_radius);
        native_ui.border(self.content, if (look.frame_border == .gradient) 0.08 else 0.12);
        send(send(self.content, "layer", Id, .{}), "setBorderWidth:", void, .{@as(f64, if (start_page or look.frame_border == .none) 0 else 0.5)});
        self.layoutFrame(page_frame, !start_page);
        for (self.tabs.items) |tab| if (tab.web != null and !webFullscreen(tab.web)) {
            native_ui.frame(tab.web, native_ui.bounds(self.content));
        };
        if (self.native_page != null) {
            native_ui.frame(self.native_page, native_ui.bounds(self.content));
            native_ui.background(self.native_page, background, 0);
        }
        if (self.overlay != null) native_ui.frame(self.overlay, o.rect(0, 0, size.width, size.height));
        if (self.surface != null and self.dialog == null) {
            const frame = self.paletteFrame();
            const w = frame.size.width;
            const h = frame.size.height;
            const changed = native_ui.bounds(self.surface).size.width != w or native_ui.bounds(self.surface).size.height != h;
            native_ui.frame(self.surface, frame);
            native_ui.frame(self.input, o.rect(56, 20, w - 130, 32));
            native_ui.frame(self.results_scroll, o.rect(8, 68, w - 16, h - 132));
            native_ui.frame(self.footer, o.rect(16, h - 64, w - 32, 64));
            native_ui.frame(self.palette_escape, o.rect(w - 50, 23, 30, 22));
            if (changed and self.results_view != null) self.renderResults();
        }
        if (self.find_panel != null) native_ui.frame(self.find_panel, o.rect(size.width - 404, page_frame.origin.y + 12, 380, 44));
        for (0..3) |i| {
            const button = send(self.native, "standardWindowButton:", Id, .{i});
            var f = send(button, "frame", o.Rect, .{});
            const parent = send(button, "superview", Id, .{});
            f.origin.y = native_ui.bounds(parent).size.height - 20 - f.size.height / 2;
            native_ui.frame(button, f);
        }
    }
    fn layoutFrame(self: *Window, page_frame: o.Rect, visible: bool) void {
        if (self.frame_shadow == null) return;
        native_ui.frame(self.frame_shadow, page_frame);
        const first = if (look.tint) |c| channels(c) else [3]f64{ 1, 1, 1 };
        const second = if (look.tint_secondary) |c| channels(c) else first;
        const tinted = look.tint != null and self.mode == .regular;
        broder_appearance_frame(self.content, self.frame_shadow, content_radius, @backingInt(look.frame_border), look.frame_shadow, visible, first[0], first[1], first[2], second[0], second[1], second[2], if (tinted) 1 else 0);
    }
    /// Applies the application-wide appearance knobs; callers relayout. Private
    /// windows keep their own purple tint so they remain recognizable.
    fn applyLook(self: *Window) void {
        const workspace = send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{});
        const reduced = send(workspace, "accessibilityDisplayShouldReduceTransparency", bool, .{});
        send(self.backdrop, "setAlphaValue:", void, .{if (reduced) @as(f64, 1) else look.frost});
        if (self.window_glass != null) {
            send(self.window_glass, "setHidden:", void, .{look.glass == .none});
            send(self.window_glass, "setStyle:", void, .{@as(isize, if (look.glass == .clear) 1 else 0)});
        }
        if (self.tint_view != null) {
            const show = self.mode == .regular and look.tint != null and look.tint_strength > 0;
            send(self.tint_view, "setHidden:", void, .{!show});
            if (show) {
                const first = channels(look.tint.?);
                const second = if (look.tint_secondary) |c| channels(c) else first;
                broder_appearance_tint(self.tint_view, first[0], first[1], first[2], second[0], second[1], second[2], look.tint_strength, look.gradient_angle);
            }
        }
        if (self.grain_view != null) {
            send(self.grain_view, "setHidden:", void, .{look.grain <= 0 or reduced});
            if (look.grain > 0) broder_appearance_grain(self.grain_view, look.grain);
        }
    }
    fn configurePresentation(self: *Window) void {
        send(self.strip, "setHidden:", void, .{self.popup});
        send(self.extension_toolbar, "setHidden:", void, .{self.popup});
        send(self.native, "setTabbingMode:", void, .{@as(isize, 2)}); // Disallowed: Broder owns tabs.
        const minimum = if (self.popup) o.Size{ .width = 250, .height = 206 } else o.Size{ .width = 680, .height = 480 };
        send(self.native, "setMinSize:", void, .{minimum});
        if (self.popup and self.popup_header == null) {
            const header = native_ui.view("BroderView", o.rect(82, 5, 234, 30));
            native_ui.add(self.root, header);
            o.release(header);
            send(header, "setWantsLayer:", void, .{true});
            send(send(header, "layer", Id, .{}), "setMasksToBounds:", void, .{true});
            send(header, "setAccessibilityRole:", void, .{str("AXStaticText")});
            send(header, "setAccessibilityElement:", void, .{true});
            self.popup_header = page_contents.Contents.init(v(header), "globe");
            self.popup_header.?.configurePopupAction(&self.ui_scope, v(header), self, openBlockedPopupClicked);
        }
        if (!self.popup) {
            var frame = send(self.native, "frame", o.Rect, .{});
            frame.size.width = @max(frame.size.width, minimum.width);
            frame.size.height = @max(frame.size.height, minimum.height);
            send(self.native, "setFrame:display:", void, .{ frame, true });
        }
    }
    fn ensurePanelSpace(self: *Window) void {
        if (!self.popup or webFullscreen(self.web())) return;
        // Browser controls and three-button permission prompts must remain
        // reachable even in a site-requested miniature popup.
        var frame = send(self.native, "frame", o.Rect, .{});
        if (frame.size.width >= 460 and frame.size.height >= 400) return;
        const height = @max(frame.size.height, 400);
        frame.origin.y -= height - frame.size.height;
        frame.size = .{ .width = @max(frame.size.width, 460), .height = height };
        const screen = send(self.native, "screen", Id, .{}) orelse send(o.cls("NSScreen"), "mainScreen", Id, .{});
        frame = window_features.constrain(frame, send(self.native, "frame", o.Rect, .{}), send(screen, "visibleFrame", o.Rect, .{}), send(self.native, "minSize", o.Size, .{})) orelse return;
        send(self.native, "setFrame:display:", void, .{ frame, true });
        self.layout();
    }
    pub fn dismissPalette(self: *Window) void {
        if (self.dialog != null) return;
        if (self.palette_rows) |*rows| rows.deinit();
        self.palette_rows = null;
        self.palette_actions = null;
        // Embedded surfaces have no modal overlay to own their lifetime.
        native_ui.remove(self.surface);
        if (self.overlay != null) native_ui.remove(self.overlay);
        self.overlay = null;
        self.surface = null;
        self.input = null;
        self.results_view = null;
        self.results_scroll = null;
        self.footer = null;
        self.palette_escape = null;
        self.palette_embedded = false;
        self.store.palette = false;
        for (self.results.items) |r| r.deinit();
        self.results.clearRetainingCapacity();
        if (!webFullscreen(self.web())) _ = send(self.native, "makeFirstResponder:", bool, .{self.web()});
    }
    fn blocksWebResponder(self: *Window, responder: Id) bool {
        if (responder == null or !send(responder, "isKindOfClass:", bool, .{o.cls("NSView")})) return false;
        for (self.tabs.items) |tab| {
            if (tab.web == null or !send(responder, "isDescendantOf:", bool, .{tab.web})) continue;
            return self.input != null or self.dialog != null or send(tab.web, "isHiddenOrHasHiddenAncestor", bool, .{});
        }
        return false;
    }
    fn cancelPalette(self: *Window) void {
        if (!self.palette_embedded) {
            self.dismissPalette();
            return;
        }
        // Escape clears a draft without removing the new tab's native contents.
        ui.native.textField(self.input).setText("");
        self.search() catch |err| report(err);
        _ = send(self.native, "makeFirstResponder:", bool, .{self.input});
    }
    pub fn presentPalette(self: *Window, edit: bool) !void {
        if (self.popup or self.dialog != null) return;
        self.ensurePanelSpace();
        broder_web_zoom_cancel(self.web());
        broder_web_dismiss_transient_ui(self.web());
        self.cancelFilePanel();
        if (self.palette_embedded and self.input != null and self.showingStartPage()) {
            _ = send(self.native, "makeFirstResponder:", bool, .{self.input});
            if (edit) ui.native.textField(self.input).selectAll();
            return;
        }
        self.dismissPalette();
        self.store.present();
        self.palette_embedded = self.showingStartPage();
        const parent = if (self.palette_embedded) self.native_page else blk: {
            const overlay = native_ui.view("BroderOverlay", native_ui.bounds(self.root));
            native_ui.background(overlay, native_ui.alpha(native_ui.color("blackColor"), 0.2), 0);
            native_ui.add(self.root, overlay);
            o.release(overlay);
            self.overlay = overlay;
            break :blk overlay;
        };
        const frame = self.paletteFrame();
        const w = frame.size.width;
        const h = frame.size.height;
        const surface = native_ui.view("BroderView", frame);
        native_ui.add(parent, surface);
        o.release(surface);
        self.surface = surface;
        const contents = self.paletteContents(surface);
        const search_icon = ui.image(v(contents), .{ .symbol = "magnifyingglass", .frame = o.rect(20, 22, 24, 24), .point_size = 20 });
        palette_chrome.secondaryImage(search_icon);
        self.input = ui.native.id(self.ui_scope.textField(v(contents), .{ .placeholder = if (self.mode == .private) "Search private tabs, history and commands…" else if (self.palette_embedded) "Search or enter an address…" else "Search tabs, history and commands…", .frame = o.rect(56, 20, w - 130, 32), .on_change = ui.onChange(ui.TextField, self, textChanged), .on_command = ui.onCommand(self, textCommand), .bordered = false, .draws_background = false, .font_size = 20, .accessibility_label = "Command Palette Input" }));
        if (self.palette_embedded) {
            if (self.selected()) |tab| ui.native.textField(self.input).setText(o.text(tab.draft));
        } else if (edit) {
            if (self.selected()) |tab| ui.native.textField(self.input).setText(o.text(tab.url));
        }
        if (!self.palette_embedded) {
            self.palette_escape = ui.native.id(self.ui_scope.button(v(contents), .{ .frame = o.rect(w - 50, 23, 30, 22), .accessibility_label = "Dismiss Command Palette", .tooltip = "Dismiss Command Palette", .on_click = ui.onClick(self, dismissCallback) }));
            _ = palette_chrome.Keycap.init(v(self.palette_escape), .{ .text = "esc" });
        }
        const doc = native_ui.view("BroderView", o.rect(0, 0, w - 16, 0));
        self.results_view = doc;
        self.results_scroll = ui.native.id(ui.scroll(v(contents), v(doc), .{ .frame = o.rect(8, 68, w - 16, h - 132) }));
        send(self.results_scroll, "setScrollerStyle:", void, .{@as(isize, 1)}); // Native overlay thumb, without a permanent track.
        send(self.results_scroll, "setAutohidesScrollers:", void, .{true});
        send(send(self.results_scroll, "verticalScroller", Id, .{}), "setControlSize:", void, .{@as(usize, 1)});
        o.release(doc);
        self.footer = native_ui.view("BroderView", o.rect(16, h - 64, w - 32, 64));
        native_ui.add(contents, self.footer);
        o.release(self.footer);
        self.palette_rows = palette.Rows.init(&self.ui_scope, v(doc), self, resultCallback);
        self.palette_actions = palette_chrome.Footer.init(&self.ui_scope, v(self.footer), self, backgroundCallback, submitCallback);
        try self.search();
        _ = send(self.native, "makeFirstResponder:", bool, .{self.input});
        ui.native.textField(self.input).selectAll();
    }
    fn paletteContents(self: *Window, surface: Id) Id {
        const b = native_ui.bounds(surface);
        if (o.objc_getClass("NSGlassEffectView") != null) {
            const glass = native_ui.view("NSGlassEffectView", b);
            send(glass, "setStyle:", void, .{@as(isize, 0)}); // Regular glass keeps page details subdued behind the palette.
            send(glass, "setCornerRadius:", void, .{@as(f64, 26)});
            if (self.mode == .private) send(glass, "setTintColor:", void, .{privateColor(0.10)});
            send(glass, "setAutoresizingMask:", void, .{@as(usize, 18)});
            const contents = native_ui.view("BroderView", b);
            send(contents, "setAutoresizingMask:", void, .{@as(usize, 18)});
            send(glass, "setContentView:", void, .{contents});
            native_ui.add(surface, glass);
            o.release(contents);
            o.release(glass);
            return contents;
        }
        // Older systems use a native blur without the opaque backing/tint stack.
        native_ui.background(surface, native_ui.color("clearColor"), 26);
        const material = native_ui.material(surface, b, 6, !self.palette_embedded);
        send(material, "setAutoresizingMask:", void, .{@as(usize, 18)});
        native_ui.border(surface, 0.12);
        send(send(surface, "layer", Id, .{}), "setMasksToBounds:", void, .{true});
        return surface;
    }
    fn styleSurface(self: *Window, surface: Id) void {
        const b = native_ui.bounds(surface);
        const material = native_ui.material(surface, b, 13, true);
        send(material, "setAutoresizingMask:", void, .{@as(usize, 18)});
        native_ui.background(surface, native_ui.alpha(native_ui.color("windowBackgroundColor"), 0.85), 26);
        const appearance = send(surface, "effectiveAppearance", Id, .{});
        const names = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &[_]Id{ str("NSAppearanceNameDarkAqua"), str("NSAppearanceNameAqua") }, @as(usize, 2) });
        const dark = eqText(send(appearance, "bestMatchFromAppearancesWithNames:", Id, .{names}), "NSAppearanceNameDarkAqua");
        const workspace = send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{});
        const reduced = send(workspace, "accessibilityDisplayShouldReduceTransparency", bool, .{});
        const tint = native_ui.view("BroderView", b);
        native_ui.background(tint, if (self.mode == .private) privateColor(0.18) else if (reduced) native_ui.color("windowBackgroundColor") else if (dark) native_ui.alpha(native_ui.color("blackColor"), 0.50) else native_ui.alpha(native_ui.color("whiteColor"), 0.70), 26);
        send(tint, "setAutoresizingMask:", void, .{@as(usize, 18)});
        native_ui.add(surface, tint);
        o.release(tint);
        native_ui.border(surface, 0.12);
        const layer = send(surface, "layer", Id, .{});
        send(layer, "setMasksToBounds:", void, .{true});
    }
    pub fn search(self: *Window) !void {
        try self.filterResults();
        // Return would ask the agent: it gets ready while the rest of the question is typed.
        if (self.results.items.len > 0 and eqText(self.results.items[0].action, "ask")) if (self.searchAgent()) |harness| agent.warm(harness);
        self.renderResults();
        (ui.Scroll{ .node = v(self.results_scroll) }).scrollTo(.{});
    }
    pub fn filterResults(self: *Window) !void {
        for (self.results.items) |r| r.deinit();
        self.results.clearRetainingCapacity();
        self.selection = 0;
        const text = ui.native.textField(self.input).text();
        if (self.palette_embedded) {
            if (self.selected()) |tab| {
                const draft = o.retain(str(text));
                o.release(tab.draft);
                tab.draft = draft;
            }
        }
        const destination = omnibox.interpret(text);
        if (destination) |d| if (d.kind == .navigation or d.force_search) try self.suggestion(d.text, d.url, d.kind == .search);
        const rows = try self.store.searchWithTabMode(if (destination) |d| d.text else text, self.vertical_tabs);
        defer rows.deinit();
        // Typed queries return matching commands first; searching outranks
        // switching to an open tab or reopening history.
        var search_at: ?usize = null;
        while (try rows.next()) {
            if (search_at == null and !std.mem.startsWith(u8, rows.text(0), "command-")) search_at = self.results.items.len;
            if (commandAction(rows.text(4))) |action| if (!self.supportsAction(action)) continue;
            try self.results.append(alloc, .{ .title = o.retain(str(rows.text(1))), .subtitle = o.retain(str(rows.text(2))), .symbol = o.retain(str(rows.text(3))), .action = o.retain(str(rows.text(4))), .address = if (rows.isNull(5)) null else o.retain(str(rows.text(5))), .tab = if (rows.isNull(6)) null else o.retain(str(rows.text(6))), .window = if (rows.isNull(7)) null else o.retain(str(rows.text(7))), .source_visit = if (std.mem.startsWith(u8, rows.text(0), "history-")) std.fmt.parseInt(i64, rows.text(0)[8..], 10) catch null else null });
        }
        if (destination) |d| if (d.kind != .navigation and !d.force_search) {
            const at = search_at orelse self.results.items.len;
            try self.suggestionAt(at, d.text, d.url, true);
            // Text like "Io.Writer.Allocating" searches; its address stays one row below.
            if (d.kind == .ambiguous) try self.suggestionAt(at + 1, d.text, d.alternate, false);
        };
    }
    pub fn suggestion(self: *Window, text: []const u8, url: Id, search_: bool) !void {
        try self.suggestionAt(self.results.items.len, text, url, search_);
    }
    fn suggestionAt(self: *Window, index: usize, text: []const u8, url: Id, search_: bool) !void {
        var buf: [8192]u8 = undefined;
        if (search_) if (self.searchAgent()) |harness| {
            // The chat starts when the row is activated; until then the row carries the question.
            const title = try std.fmt.bufPrint(&buf, "Ask “{s}”", .{text});
            try self.results.insert(alloc, index, .{ .title = o.retain(str(title)), .subtitle = o.retain(str(harness.title())), .symbol = o.retain(str("sparkles")), .action = o.retain(str("ask")), .address = o.retain(str(text)), .tab = null, .window = null });
            return;
        };
        const title = try std.fmt.bufPrint(&buf, "{s}{s}{s}", .{ if (search_) "Search for “" else "Go to ", text, if (search_) "”" else "" });
        try self.results.insert(alloc, index, .{ .title = o.retain(str(title)), .subtitle = o.retain(str(if (search_) "DuckDuckGo" else a.absolute(url))), .symbol = o.retain(str(if (search_) "magnifyingglass" else "arrow.right")), .action = o.retain(str("navigate")), .address = o.retain(str(a.absolute(url))), .tab = null, .window = null });
    }
    /// The agent that answers this window's searches, or null for the search
    /// engine. Private windows always search: an agent answers under the
    /// user's own account, which a private window must not reveal.
    fn searchAgent(self: *Window) ?agent.Harness {
        if (self.mode != .regular) return null;
        const harness = settings_service.searchAgent(database orelse return null) orelse return null;
        return if (agent.ready(harness)) harness else null;
    }
    /// Opens a chat for the question. If the agent went away since the row was
    /// offered, the question is searched instead.
    fn askAgent(self: *Window, question: []const u8) Id {
        if (self.searchAgent()) |harness| if (agent.ask(harness, question)) |chat| return chat;
        var buf: [8192]u8 = undefined;
        return omnibox.resolve(std.fmt.bufPrint(&buf, "? {s}", .{question}) catch question);
    }
    pub fn renderResults(self: *Window) void {
        const rows = if (self.palette_rows) |*rows| rows else return;
        std.debug.assert(self.results.items.len <= palette.capacity);
        var entries: [palette.capacity]palette.Entry = undefined;
        for (self.results.items, 0..) |r, i| {
            entries[i] = .{
                .title = o.text(r.title),
                .subtitle = o.text(r.subtitle),
                .symbol = o.text(r.symbol),
                .section = if (eqText(r.action, "tab")) .tabs else if (eqText(r.action, "ask")) .agent else if (eqText(r.action, "navigate")) (if (eqText(r.symbol, "magnifyingglass")) .web else .navigation) else if (r.address == null) .commands else .history,
                .tall = r.address != null or r.tab != null,
            };
        }
        send(self.results_scroll, "tile", void, .{});
        const viewport = native_ui.bounds(send(self.results_scroll, "contentView", Id, .{})).size;
        // Reserve a gutter even while the overlay thumb is hidden or expanded.
        rows.update(entries[0..self.results.items.len], self.selection, @max(0, viewport.width - 18), viewport.height);
        self.updatePaletteActions();
    }
    fn updatePaletteActions(self: *Window) void {
        const actions = if (self.palette_actions) |*controls| controls else return;
        var state = palette_chrome.Footer.State{};
        if (self.selection < self.results.items.len) {
            const result = self.results.items[self.selection];
            state = .{
                .enabled = true,
                .has_address = result.address != null,
                .action = if (eqText(result.action, "tab")) .switch_tab else if (eqText(result.action, "ask")) .ask_agent else if (result.address == null) .run_command else if (eqText(result.symbol, "magnifyingglass")) .search_web else .open,
            };
        }
        actions.update(state, native_ui.bounds(self.footer).size.width);
    }
    pub fn activateResult(self: *Window, modifiers: usize) !void {
        if (self.popup) return;
        if (self.selection >= self.results.items.len) return;
        const r = self.results.items[self.selection];
        if (eqText(r.action, "tab") and modifiers & command == 0) {
            for (windows.items) |other| if (!other.closed and other.store.db.handle == self.store.db.handle and eq(other.store.window, r.window)) {
                try other.store.select(r.tab);
                if (!self.palette_embedded) self.dismissPalette();
                try other.sync();
                presentWindow(other.native);
                return;
            };
        }
        if (r.address) |address| {
            const url = if (eqText(r.action, "ask")) self.askAgent(o.text(address)) orelse return else a.url(o.text(address));
            if (internal_pages.classify(a.absolute(url))) |page| {
                try perform(self, switch (page) {
                    .settings => .settings,
                    .history => .history,
                    .extensions => .extensions,
                });
                return;
            }
            if (modifiers & command != 0) {
                if (modifiers & option != 0) {
                    _ = try self.childWindowFrom(url, true, r.source_visit orelse if (self.selected()) |tab| tab.visit else null);
                } else {
                    _ = try self.addLinkTabFrom(try self.store.selected(), url, modifiers & shift != 0, r.source_visit orelse if (self.selected()) |tab| tab.visit else null);
                }
            } else {
                const origin = r.source_visit orelse if (self.selected()) |tab| tab.visit else null;
                const id = try self.store.navigate(url);
                try model.setVisitSource(self.store.db, id, origin);
                for (self.tabs.items) |tab| {
                    if (eq(tab.id, id)) try load(self, tab, url);
                }
            }
            self.dismissPalette();
            try self.sync();
        } else {
            const action = o.retain(r.action);
            defer o.release(action);
            if (!self.palette_embedded) self.dismissPalette();
            if (commandAction(o.text(action))) |command_action| try perform(self, command_action);
        }
    }
    fn dismissFind(self: *Window) void {
        if (self.find_panel != null) native_ui.remove(self.find_panel);
        self.find_panel = null;
        self.find_input = null;
        self.find_message = null;
    }
    fn showFind(self: *Window) void {
        self.ensurePanelSpace();
        if (self.web() == null) return;
        self.dismissPalette();
        if (self.find_panel == null) {
            const panel = native_ui.view("BroderView", o.rect(native_ui.bounds(self.root).size.width - 404, v(self.content).frame().origin.y + 12, 380, 44));
            native_ui.background(panel, native_ui.color("windowBackgroundColor"), 10);
            native_ui.border(panel, 0.12);
            _ = ui.image(v(panel), .{ .symbol = "magnifyingglass", .frame = o.rect(12, 14, 16, 16) });
            self.find_input = ui.native.id(self.ui_scope.textField(v(panel), .{ .placeholder = "Find on this page", .frame = o.rect(38, 10, 220, 24), .on_change = ui.onChange(ui.TextField, self, textChanged), .on_command = ui.onCommand(self, textCommand), .bordered = false, .draws_background = false }));
            self.find_message = ui.native.id(ui.label(v(panel), .{ .text = "", .frame = o.rect(150, 14, 100, 18), .font_size = 11, .color = .secondary }));
            _ = self.ui_scope.button(v(panel), .{ .title = "↑", .frame = o.rect(264, 10, 24, 24), .on_click = ui.onClick(WindowAction{ .window = self, .action = Action.find_previous }, commandClicked) });
            _ = self.ui_scope.button(v(panel), .{ .title = "↓", .frame = o.rect(292, 10, 24, 24), .on_click = ui.onClick(WindowAction{ .window = self, .action = Action.find_next }, commandClicked) });
            _ = self.ui_scope.button(v(panel), .{ .title = "×", .frame = o.rect(330, 10, 30, 24), .tag = 0, .on_click = ui.onClick(self, dismissFindCallback) });
            native_ui.add(self.root, panel);
            o.release(panel);
            self.find_panel = panel;
        }
        _ = send(self.native, "makeFirstResponder:", bool, .{self.find_input});
    }
    fn find(self: *Window, backwards: bool) void {
        if (self.find_input == null) {
            self.showFind();
            return;
        }
        const query = str(ui.native.textField(self.find_input).text());
        if (o.text(query).len == 0) return;
        broder_find(self.web(), query, backwards, self, findDone);
    }
    fn renderNative(self: *Window, kind: model.Kind) !void {
        self.clearDownloadProgress();
        self.native_scroll = null;
        const page = native_ui.view("BroderView", native_ui.bounds(self.content));
        native_ui.background(page, self.contentBackground(), 0);
        native_ui.add(self.content, page);
        o.release(page);
        self.native_page = page;
        const width = @min(960, native_ui.bounds(page).size.width);
        const left = (native_ui.bounds(page).size.width - width) / 2;
        _ = ui.image(v(page), .{ .symbol = kind.symbol(), .frame = o.rect(left + 24, 25, 24, 24) });
        _ = ui.label(v(page), .{ .text = kind.title(), .frame = o.rect(left + 60, 22, width - 84, 32), .font_size = 22, .color = .primary });
        if (kind == .downloads) {
            const directory = if (self.downloadManager()) |m| o.text(send(m.directory(), "path", Id, .{})) else "~/Downloads";
            _ = ui.label(v(page), .{ .text = directory, .frame = o.rect(left + 24, 74, width - 320, 24), .font_size = 13, .color = .secondary });
            _ = self.ui_scope.button(v(page), .{ .title = "Show Folder", .frame = o.rect(left + width - 280, 70, 110, 28), .tag = 0, .on_click = ui.onClick(self, downloadFolder) });
            _ = self.ui_scope.button(v(page), .{ .title = "Clear Finished", .frame = o.rect(left + width - 154, 70, 130, 28), .tag = 0, .on_click = ui.onClick(self, clearDownloads) });
            const doc = native_ui.view("BroderView", o.rect(0, 0, width, 0));
            self.native_scroll = ui.scroll(v(page), v(doc), .{ .frame = o.rect(left, 112, width, @max(0, native_ui.bounds(page).size.height - 112)) });
            o.release(doc);
            const rows = try self.store.db.query("SELECT id,name,status,destination,error,source,received_bytes,total_bytes,fraction,resume_data FROM downloads ORDER BY started_at DESC", &.{});
            defer rows.deinit();
            var y: f64 = 0;
            while (try rows.next()) {
                const downloading = std.mem.eql(u8, rows.text(2), "downloading");
                const completed = std.mem.eql(u8, rows.text(2), "completed");
                _ = ui.image(v(doc), .{ .symbol = if (completed) "doc" else "arrow.down.doc", .frame = o.rect(24, y + 24, 32, 32) });
                _ = ui.label(v(doc), .{ .text = rows.text(1), .frame = o.rect(72, y + 18, width - 340, 24), .font_size = 14, .color = .primary });
                const status = if (rows.isNull(4)) rows.text(2) else rows.text(4);
                if (downloading) {
                    const progress = ui.progress(v(doc), .{ .frame = o.rect(72, y + 48, width - 300, 12), .indeterminate = rows.integer(7) <= 0, .fraction = rows.real(8) });
                    const label = ui.label(v(doc), .{ .text = o.text(downloadBytes(rows.integer(6), rows.integer(7))), .frame = o.rect(72, y + @as(f64, 60), width - 300, 18), .font_size = 12, .color = .secondary });
                    try self.download_progress.append(alloc, .{ .id = o.retain(str(rows.text(0))), .progress = progress, .label = label });
                } else _ = ui.label(v(doc), .{ .text = if (completed) "Completed" else if (std.mem.eql(u8, status, "cancelled")) "Cancelled" else if (std.mem.eql(u8, status, "interrupted")) "Interrupted" else status, .frame = o.rect(72, y + 44, width - 300, 20), .font_size = 12, .color = .secondary });
                _ = ui.label(v(doc), .{ .text = o.text(send(a.url(rows.text(5)), "host", Id, .{})), .frame = o.rect(72, y + 80, width - 300, 18), .font_size = 12, .color = .secondary });
                if (downloading) {
                    _ = self.ui_scope.button(v(doc), .{ .title = "Cancel", .frame = o.rect(width - 110, y + 36, 86, 28), .tag = 0, .on_click = ui.onClick(self, cancelDownload), .identifier = rows.text(0) });
                } else {
                    if (completed and !rows.isNull(3)) {
                        _ = self.ui_scope.button(v(doc), .{ .title = "Open", .frame = o.rect(width - 260, y + 36, 80, 28), .tag = 0, .on_click = ui.onClick(self, openDownload), .identifier = rows.text(0) });
                        _ = self.ui_scope.button(v(doc), .{ .title = "Show in Finder", .frame = o.rect(width - 176, y + 36, 116, 28), .tag = 0, .on_click = ui.onClick(self, revealDownload), .identifier = rows.text(0) });
                    } else if (!rows.isNull(5) or !rows.isNull(9)) {
                        _ = self.ui_scope.button(v(doc), .{ .title = "Retry", .frame = o.rect(width - 150, y + 36, 80, 28), .tag = 0, .on_click = ui.onClick(self, retryDownload), .identifier = rows.text(0) });
                    }
                    _ = self.ui_scope.button(v(doc), .{ .title = "×", .frame = o.rect(width - 52, y + 36, 28, 28), .tag = 0, .on_click = ui.onClick(self, removeDownload), .identifier = rows.text(0) });
                }
                y += 112;
            }
            if (y == 0) {
                _ = ui.image(v(doc), .{ .symbol = "arrow.down.circle", .frame = o.rect(width / 2 - 24, 130, 48, 48) });
                _ = ui.label(v(doc), .{ .text = "No Downloads", .frame = o.rect(width / 2 - 200, 195, 400, 30), .font_size = 22, .color = .primary, .alignment = .center });
                _ = ui.label(v(doc), .{ .text = if (self.mode == .private) "Files remain on disk after private browsing ends." else "Files you download will appear here.", .frame = o.rect(width / 2 - 220, 235, 440, 24), .font_size = 13, .color = .secondary, .alignment = .center });
                y = 330;
            }
            native_ui.frame(doc, o.rect(0, 0, width, y));
        }
    }
    fn clearDownloadProgress(self: *Window) void {
        for (self.download_progress.items) |row| o.release(row.id);
        self.download_progress.clearRetainingCapacity();
    }
    fn updateDownloadProgress(self: *Window) !void {
        const rows = try self.store.db.query("SELECT id,received_bytes,total_bytes,fraction FROM downloads WHERE status='downloading'", &.{});
        defer rows.deinit();
        while (try rows.next()) for (self.download_progress.items) |row| {
            if (!eqText(row.id, rows.text(0))) continue;
            send(ui.native.id(row.progress), "setIndeterminate:", void, .{rows.integer(2) <= 0});
            row.progress.setFraction(rows.real(3));
            row.label.setText(o.text(downloadBytes(rows.integer(1), rows.integer(2))));
        };
    }
    fn presentDialog(self: *Window, dialog: Dialog, height: f64) struct { panel: Id, width: f64 } {
        self.cancelFilePanel();
        if (self.dialog != null) self.finishDialog(false);
        self.dismissPalette();
        self.ensurePanelSpace();
        self.dialog = dialog;
        const size = native_ui.bounds(self.root).size;
        const overlay = native_ui.view("BroderOverlay", native_ui.bounds(self.root));
        native_ui.background(overlay, native_ui.alpha(native_ui.color("blackColor"), 0.2), 0);
        native_ui.add(self.root, overlay);
        o.release(overlay);
        self.overlay = overlay;
        const w = @min(520, size.width - 48);
        const panel = native_ui.view("BroderView", o.rect((size.width - w) / 2, @min(84, size.height * 0.1), w, height));
        self.styleSurface(panel);
        native_ui.add(overlay, panel);
        o.release(panel);
        self.surface = panel;
        return .{ .panel = panel, .width = w };
    }
    fn showDialog(self: *Window, tab: *Tab, message: Id, default_text: Id, block: Id, origin: Id, kind: @FieldType(Dialog, "kind")) void {
        const h: f64 = if (kind == .prompt) 300 else 250;
        const surface = self.presentDialog(.{ .tab = tab, .block = broder_block_copy(block), .kind = kind, .origin = o.retain(origin) }, h);
        const panel = surface.panel;
        const w = surface.width;
        _ = ui.label(v(panel), .{ .text = if (kind == .permission) "Website Permission" else "Website Message", .frame = o.rect(24, 24, w - 48, 26), .font_size = 20, .color = .primary });
        _ = ui.label(v(panel), .{ .text = o.text(message), .frame = o.rect(24, 66, w - 48, 100), .font_size = 14, .color = .primary });
        _ = ui.label(v(panel), .{ .text = o.text(if (kind == .permission) origin else tab.url), .frame = o.rect(24, h - 84, w - 48, 18), .font_size = 11, .color = .secondary });
        if (kind == .prompt) {
            self.dialog_input = ui.native.id(self.ui_scope.textField(v(panel), .{ .placeholder = "Response", .frame = o.rect(24, 160, w - 48, 28), .on_change = ui.onChange(ui.TextField, self, textChanged), .on_command = ui.onCommand(self, textCommand) }));
            ui.native.textField(self.dialog_input).setText(o.text(default_text));
        }
        if (kind == .permission) _ = self.ui_scope.button(v(panel), .{ .title = "Block", .frame = o.rect(24, h - 54, 88, 32), .tag = 0, .on_click = ui.onClick(self, permissionBlock) });
        if (kind != .alert) _ = self.ui_scope.button(v(panel), .{ .title = if (kind == .permission) "Not Now" else "Cancel", .frame = o.rect(w - 210, h - 54, 88, 32), .tag = 0, .on_click = ui.onClick(self, dialogCancel) });
        const accept = ui.native.id(self.ui_scope.button(v(panel), .{ .title = if (kind == .permission) "Allow" else "OK", .frame = o.rect(w - 112, h - 54, 88, 32), .tag = 0, .on_click = ui.onClick(self, dialogAccept), .key = "\r" }));
        _ = send(self.native, "makeFirstResponder:", bool, .{if (kind == .prompt) self.dialog_input else accept});
    }
    fn showNotice(self: *Window, tab: *Tab, title: []const u8, message: []const u8) void {
        const surface = self.presentDialog(.{ .tab = tab, .block = null, .kind = .notice }, 170);
        const w = surface.width;
        _ = ui.label(v(surface.panel), .{ .text = title, .frame = o.rect(24, 24, w - 48, 26), .font_size = 20, .color = .primary });
        _ = ui.label(v(surface.panel), .{ .text = message, .frame = o.rect(24, 62, w - 48, 44), .font_size = 13, .color = .secondary });
        const accept = ui.native.id(self.ui_scope.button(v(surface.panel), .{ .title = "OK", .frame = o.rect(w - 112, 170 - 54, 88, 32), .tag = 0, .on_click = ui.onClick(self, dialogAccept), .key = "\r" }));
        _ = send(self.native, "makeFirstResponder:", bool, .{accept});
    }
    /// Chrome-style confirmation before a page opens another app. The user can
    /// pick among the apps that open the link, make that app the default, and
    /// let the requesting site open these links without asking again.
    fn showAppLink(self: *Window, tab: *Tab, url: Id, scheme: []const u8, origin: Id, apps: Id) void {
        const choices = send(apps, "count", usize, .{});
        const host = if (origin != null) send(a.url(o.text(origin)), "host", Id, .{}) else null;
        var h: f64 = 162;
        if (choices > 1) h += 72;
        if (origin != null) h += 30;
        const surface = self.presentDialog(.{ .tab = tab, .block = null, .kind = .app_link, .origin = o.retain(origin) }, h);
        const panel = surface.panel;
        const w = surface.width;
        const image = send(o.cls("NSImageView"), "imageViewWithImage:", Id, .{app_links.icon(send(apps, "objectAtIndex:", Id, .{@as(usize, 0)}))});
        native_ui.frame(image, o.rect(24, 24, 48, 48));
        native_ui.add(panel, image);
        var buffer: [512]u8 = undefined;
        const title = ui.label(v(panel), .{ .text = "", .frame = o.rect(84, 24, w - 108, 26), .font_size = 20, .color = .primary });
        const requester = if (origin != null) o.text(origin) else "This page";
        _ = ui.label(v(panel), .{ .text = std.fmt.bufPrint(&buffer, "{s} wants to open this link in an app.", .{requester}) catch requester, .frame = o.rect(84, 54, w - 108, 20), .font_size = 13, .color = .secondary });
        const link = ui.label(v(panel), .{ .text = a.absolute(url), .frame = o.rect(84, 78, w - 108, 16), .font_size = 11, .monospaced = true, .color = .secondary });
        send(ui.native.id(link), "setLineBreakMode:", void, .{@as(usize, 4)});
        send(ui.native.id(link), "setToolTip:", void, .{str(a.absolute(url))});
        var y: f64 = 108;
        var picker: ?ui.Picker = null;
        var make_default: ?ui.Checkbox = null;
        if (choices > 1) {
            _ = ui.label(v(panel), .{ .text = "Open with", .frame = o.rect(24, y + 5, 80, 18), .font_size = 13, .color = .primary });
            picker = self.ui_scope.picker(v(panel), .{ .frame = o.rect(108, y, w - 132, 28), .accessibility_label = "Open with", .on_change = ui.onChange(ui.Picker, self, appLinkPicked) });
            for (0..choices) |i| {
                const choice = app_links.name(send(apps, "objectAtIndex:", Id, .{i}));
                picker.?.add(if (i == 0) std.fmt.bufPrint(&buffer, "{s} (default)", .{o.text(choice)}) catch o.text(choice) else o.text(choice), @intCast(i));
            }
            _ = picker.?.select(0);
            y += 42;
        }
        var always: ?ui.Checkbox = null;
        if (origin != null) {
            always = self.ui_scope.checkbox(v(panel), .{ .title = std.fmt.bufPrint(&buffer, "Always allow {s} to open {s}: links in this app", .{ o.text(host), scheme }) catch "Always allow this site to open these links", .frame = o.rect(22, y, w - 46, 22) });
            y += 30;
        }
        // Last, so while hidden it only adds space above the buttons.
        if (choices > 1) make_default = self.ui_scope.checkbox(v(panel), .{ .title = "", .frame = o.rect(22, y, w - 46, 22) });
        _ = self.ui_scope.button(v(panel), .{ .title = "Cancel", .frame = o.rect(w - 300, h - 54, 88, 32), .tag = 0, .on_click = ui.onClick(self, dialogCancel) });
        const accept = self.ui_scope.button(v(panel), .{ .title = "", .frame = o.rect(w - 204, h - 54, 180, 32), .tag = 0, .on_click = ui.onClick(self, dialogAccept), .key = "\r" });
        self.dialog.?.app_link = .{ .url = o.retain(url), .scheme = o.retain(str(scheme)), .apps = o.retain(apps), .icon = image, .title = title, .accept = accept, .picker = picker, .always = always, .make_default = make_default };
        self.updateAppLink();
        _ = send(self.native, "makeFirstResponder:", bool, .{ui.native.id(accept)});
    }
    pub fn updateAppLink(self: *Window) void {
        const link = (self.dialog orelse return).app_link orelse return;
        const choice = o.text(app_links.name(link.app()));
        send(link.icon, "setImage:", void, .{app_links.icon(link.app())});
        var buffer: [512]u8 = undefined;
        link.title.setText(std.fmt.bufPrint(&buffer, "Open \u{201C}{s}\u{201D}?", .{choice}) catch choice);
        link.accept.setTitle(std.fmt.bufPrint(&buffer, "Open {s}", .{choice}) catch "Open");
        if (link.make_default) |box| {
            const chosen_default = (link.picker.?.selection() orelse 0) == 0;
            box.view().setHidden(chosen_default);
            if (chosen_default) box.setChecked(false);
            send(ui.native.id(box), "setTitle:", void, .{str(std.fmt.bufPrint(&buffer, "Always use {s} for {s}: links", .{ choice, o.text(link.scheme) }) catch "Always use this app")});
        }
    }
    pub fn finishDialog(self: *Window, accepted: bool) void {
        const d = self.dialog orelse return;
        const text = if (accepted and self.dialog_input != null) str(ui.native.textField(self.dialog_input).text()) else null;
        if (d.kind == .permission and accepted) savePermission(self, d, .allow);
        if (d.app_link) |link| {
            // Read the prompt's controls before its UI is released.
            d.tab.app_link_dismissed = !accepted;
            if (accepted) acceptAppLink(self, d.tab, link, d.origin);
        }
        // Release the old UI before completing WebKit's block, which may
        // immediately ask for another permission or navigate this tab.
        self.dialog = null;
        self.dialog_input = null;
        self.dismissPalette();
        switch (d.kind) {
            .alert => broder_alert_done(d.block),
            .confirm => broder_confirm_done(d.block, accepted),
            .prompt => broder_prompt_done(d.block, text),
            .permission => {
                broder_permission(d.block, if (accepted) 1 else 2);
            },
            .app_link, .notice => {},
        }
        if (d.app_link) |link| link.deinit();
        o.release(d.origin);
        broder_block_release(d.block);
    }
    fn cancelFilePanel(self: *Window) void {
        if (self.file_panel) |panel| broder_open_panel_cancel(panel.session);
    }
};
pub fn stopExtensions() void {
    const manager = extension_manager;
    extension_manager = null;
    if (manager != null) broder_extensions_destroy(manager);
}
fn extensionReply(token: Id, result: Id, code: Id, message: Id) callconv(.c) void {
    defer o.release(token);
    if (!internal_bridge.valid(token)) return;
    if (code != null) internal_bridge.reject(token, o.text(code), o.text(message)) else internal_bridge.reply(token, result);
}
pub fn extensionsChanged() callconv(.c) void {
    notifyInternal(.extensions, null);
    for (windows.items) |w| if (!w.closed) w.layout();
}
fn extensionVisible(tab: *Tab) bool {
    if (tab.kind != .web) return false;
    const text = o.text(tab.url);
    if (text.len == 0 or std.mem.eql(u8, text, "about:blank") or std.mem.startsWith(u8, text, "about:blank#")) return true;
    const scheme = o.text(send(a.url(text), "scheme", Id, .{}));
    return std.ascii.eqlIgnoreCase(scheme, "http") or std.ascii.eqlIgnoreCase(scheme, "https");
}
fn syncExtensions() void {
    if (extension_manager == null) return;
    const window_snapshot = j.array();
    const key = send(application, "keyWindow", Id, .{});
    for (windows.items) |w| {
        if (w.closed or w.mode == .private) continue;
        const item = j.object();
        j.set(item, "id", w.store.window);
        j.set(item, "native", w.native);
        j.set(item, "popup", j.boolean(w.popup));
        j.set(item, "focused", j.boolean(w.native == key));
        j.set(item, "selected", if (w.selected()) |tab| if (extensionVisible(tab)) tab.id else null else null);
        const tabs = j.array();
        for (w.tabs.items) |tab| {
            if (!extensionVisible(tab)) continue;
            const entry = j.object();
            j.set(entry, "id", tab.id);
            j.set(entry, "web", tab.web);
            j.set(entry, "url", tab.url);
            j.set(entry, "title", tab.title);
            j.add(tabs, entry);
        }
        j.set(item, "tabs", tabs);
        j.add(window_snapshot, item);
    }
    broder_extensions_sync(extension_manager, window_snapshot);
}
pub fn extensionNavigate(op: c_int, native: Id, tab_id: Id, url: Id) callconv(.c) Id {
    return performExtensionNavigation(op, native, tab_id, url) catch |err| {
        report(err);
        return null;
    };
}
pub fn performExtensionNavigation(op: c_int, native: Id, tab_id: Id, url: Id) !Id {
    const owner = forNative(native);
    if (owner) |w| if (w.closed or w.mode != .regular) return error.NotAvailable;
    if (op == 5) {
        const w = owner orelse return error.NotAvailable;
        if (w.popup) return error.PopupWindowFull;
        try perform(w, .extensions);
        return w.web();
    }
    if (op == 0 or op == 1 or op == 4 or op == 6) {
        // Never confer internal-page, filesystem or external-application access.
        const scheme = o.text(send(url, "scheme", Id, .{}));
        const absolute = a.absolute(url);
        const blank = std.mem.eql(u8, absolute, "about:blank") or std.mem.startsWith(u8, absolute, "about:blank#");
        if (!std.ascii.eqlIgnoreCase(scheme, "https") and !std.ascii.eqlIgnoreCase(scheme, "http") and !blank) return error.InvalidParameters;
    }
    if (op == 4) {
        const w = try makeWindow(null, url);
        syncExtensions();
        return w.native;
    }
    const w = owner orelse return error.NotAvailable;
    if (op == 1 or op == 6) {
        if (w.popup) return error.PopupWindowFull;
        const id = try w.store.add(.web, url, op == 1);
        try w.sync();
        for (w.tabs.items) |tab| if (eq(tab.id, id)) return tab.web;
        return error.NotAvailable;
    }
    const tab = for (w.tabs.items) |candidate| {
        if (eq(candidate.id, tab_id) and extensionVisible(candidate)) break candidate;
    } else return error.NotAvailable;
    switch (op) {
        0 => try load(w, tab, url),
        2 => {
            try w.store.select(tab.id);
            try w.sync();
        },
        3 => {
            if (w.tabs.items.len == 1) send(w.native, "performClose:", void, .{@as(Id, null)}) else {
                try w.store.close(tab.id);
                try w.sync();
            }
            syncExtensions();
            return native;
        },
        else => return error.InvalidParameters,
    }
    syncExtensions();
    return tab.web orelse tab.id;
}
fn pageForKind(kind: model.Kind) ?internal_pages.Page {
    return switch (kind) {
        .settings => .settings,
        .history => .history,
        .extensions => .extensions,
        else => null,
    };
}
/// Only committed changes are published, and profile changes never cross sessions.
fn notifyInternal(page: internal_pages.Page, db: ?sql.Database) void {
    for (windows.items) |w| {
        if (w.closed) continue;
        if (db) |scope| if (w.store.db.handle != scope.handle) continue;
        for (w.tabs.items) |tab| if (pageForKind(tab.kind) == page and tab.web != null) internal_bridge.notify(tab.web, page);
    }
}
pub fn settingsSnapshot(w: *Window) !Id {
    var agents: [agent.Harness.all.len]settings_service.AgentStatus = undefined;
    for (agent.Harness.all, &agents) |harness, *entry| entry.* = .{ .harness = harness, .available = agent.installed(harness) };
    return settings_service.snapshot(w.store.db, .{
        .private = w.mode == .private,
        .is_default = broder_is_default_browser(),
        .default_pending = broder_default_browser_pending(),
        .default_error = default_browser_error,
        .passkeys_available = passkeys.available(),
        .adblock_installed = if (blocker) |*b| try b.db.setting("adblock.identifier") != null else false,
        .adblock_enabled = if (blocker) |*b| b.enabled() else false,
        .high_refresh_rate = highRefreshRate(),
        .search_agent = if (database) |db| settings_service.searchAgent(db) else null,
        .agents = &agents,
        .look = look,
        .adblock_updating = if (blocker) |b| b.updating else false,
        .adblock_status = if (blocker) |b| if (b.updating) b.status() else o.text(b.failure) else "",
        .adblock_summary = if (blocker) |b| try b.summary() else null,
        .download_directory = if (w.downloadManager()) |m| send(m.directory(), "path", Id, .{}) else send(str("~/Downloads"), "stringByExpandingTildeInPath", Id, .{}),
    });
}
/// Application-wide, stored in the regular profile like ad blocking. Only web
/// views created after a change pick it up.
pub fn highRefreshRate() bool {
    const db = database orelse return false;
    return std.mem.eql(u8, o.text(db.setting("display.highRefreshRate") catch null), "1");
}
fn applySettingsChanges(db: sql.Database, changes: settings_service.Changes) void {
    for (windows.items) |w| {
        if (w.closed or w.store.db.handle != db.handle) continue;
        for (w.tabs.items) |tab| {
            if (tab.kind != .web or tab.web == null) continue;
            if (changes.zoom) send(tab.web, "setPageZoom:", void, .{model.zoom(db, a.url(o.text(tab.url))) catch 1});
            if (changes.camera) send(tab.web, "setCameraCaptureState:completionHandler:", void, .{ @as(usize, 0), @as(Id, null) });
            if (changes.microphone) send(tab.web, "setMicrophoneCaptureState:completionHandler:", void, .{ @as(usize, 0), @as(Id, null) });
        }
    }
    if (changes.adblock) blockerChanged();
    if (changes.appearance) appearanceChanged();
    if (changes.search) startAgent();
    if (changes.display or changes.appearance or changes.search) notifyInternal(.settings, null);
    if (changes.zoom or changes.camera or changes.microphone or changes.permissions or changes.location or changes.downloads or changes.links) notifyInternal(.settings, db);
}
/// The agent server costs a web process and a listening port, so it runs only
/// once an agent is chosen to answer searches, and then until Broder quits.
/// The agent's own process comes and goes with use.
fn startAgent() void {
    const db = database orelse return;
    if (settings_service.searchAgent(db) != null) agent.start(db, profileDirectory());
}
pub fn patchSettings(w: *Window, params: Id) !void {
    var patch = try settings_service.parsePatch(alloc, params);
    defer patch.deinit();
    const changes = try settings_service.apply(w.store.db, database orelse return error.NotAvailable, patch);
    // No WebKit effects or invalidations until all database writes commit.
    applySettingsChanges(w.store.db, changes);
}
fn internalDispatch(web: Id, method: Id, params: Id, token: Id) callconv(.c) void {
    dispatchInternal(web, o.text(method), params, token) catch |err| {
        internal_bridge.reject(token, @errorName(err), switch (err) {
            error.InvalidParameters, error.InvalidParams, error.InvalidCursor, error.InvalidVisitID => "The request is invalid.",
            error.NotAvailable => "This action is unavailable in this browsing session.",
            error.MixedScopes => "Patch application-wide and private-session settings separately.",
            error.UnknownCommand => "This command is not supported.",
            error.MissingVisit => "This history entry no longer exists.",
            else => "The action could not be completed.",
        });
        report(err);
    };
}
fn dispatchInternal(web: Id, method: []const u8, params: Id, token: Id) !void {
    if (!internal_bridge.valid(token)) return;
    const found = forWeb(web) orelse return error.NotAvailable;
    const w = found.window;
    const page = pageForKind(found.tab.kind) orelse return error.NotAvailable;
    if (page == .extensions) {
        const request = try extensions_bridge.parse(method, params);
        if (w.mode == .private) {
            if (request != .get) return error.NotAvailable;
            const result = j.object();
            j.set(result, "private", j.boolean(true));
            j.set(result, "items", j.array());
            j.set(result, "busy", j.boolean(false));
            j.set(result, "pending", j.nullValue());
            j.set(result, "installError", str(""));
            j.set(result, "logPath", j.nullValue());
            internal_bridge.reply(token, result);
            return;
        }
        if (request == .openStore) {
            _ = try w.store.add(.web, a.url("https://chromewebstore.google.com/"), true);
            try w.sync();
            internal_bridge.reply(token, j.object());
            return;
        }
        if (extension_manager == null) return error.NotAvailable;
        _ = o.retain(token);
        broder_extensions_request(extension_manager, str(method), params, token, extensionReply);
        return;
    }
    if (page == .history) {
        if (std.mem.eql(u8, method, "history.query")) {
            internal_bridge.reply(token, try history_service.query(w.store.db, params, w.mode == .private));
            return;
        }
        if (std.mem.eql(u8, method, "history.open")) {
            try j.keys(params, &.{"id"});
            const visit = try history_service.resolve(w.store.db, j.get(params, "id")) orelse return error.MissingVisit;
            _ = try w.addLinkTabFrom(found.tab.id, visit.url, true, visit.id);
            try w.sync();
            internal_bridge.reply(token, j.object());
            return;
        }
        if (std.mem.eql(u8, method, "history.delete")) {
            try history_service.delete(w.store.db, params);
            internal_bridge.reply(token, j.object());
            notifyInternal(.history, w.store.db);
            return;
        }
        return error.UnknownMethod;
    }
    if (std.mem.eql(u8, method, "settings.get")) {
        try j.keys(params, &.{});
        internal_bridge.reply(token, try settingsSnapshot(w));
        return;
    }
    if (std.mem.eql(u8, method, "settings.patch")) {
        try patchSettings(w, params);
    } else if (std.mem.eql(u8, method, "commands.execute")) {
        switch (try settings_commands.parse(params)) {
            .@"adblock.update" => {
                if (blocker) |*b| b.update() else return error.NotAvailable;
            },
            .@"downloads.chooseDirectory" => {
                const manager = w.downloadManager() orelse return error.NotAvailable;
                internal_bridge.chooseDirectory(web, token, manager.directory(), downloadDirectoryChosen);
                return;
            },
            .@"browser.setDefault" => {
                o.release(default_browser_error);
                default_browser_error = null;
                broder_set_default_browser(defaultBrowserChanged);
                notifyInternal(.settings, null);
            },
            .@"system.openPrivacy" => {
                if (!send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "openURL:", bool, .{a.url("x-apple.systempreferences:com.apple.preference.security")})) return error.NotAvailable;
            },
            .@"profile.reveal" => {
                if (w.mode == .private) return error.NotAvailable;
                try openProfile();
            },
        }
    } else return error.UnknownMethod;
    internal_bridge.reply(token, j.object());
}
fn downloadDirectoryChosen(web: Id, token: Id, url: Id) callconv(.c) void {
    if (!internal_bridge.valid(token)) return;
    const found = forWeb(web) orelse {
        internal_bridge.reject(token, "cancelled", "The page was closed.");
        return;
    };
    if (url != null) {
        const patch = j.object();
        j.set(patch, "downloads.directory", send(url, "path", Id, .{}));
        patchSettings(found.window, patch) catch {
            internal_bridge.reject(token, "storage", "The folder could not be saved.");
            return;
        };
    }
    const result = j.object();
    j.set(result, "cancelled", j.boolean(url == null));
    internal_bridge.reply(token, result);
}

pub fn eq(x: Id, y: Id) bool {
    return x == y or (x != null and y != null and send(x, "isEqual:", bool, .{y}));
}
pub fn eqText(x: Id, y: []const u8) bool {
    return std.mem.eql(u8, o.text(x), y);
}
pub fn value(x: Id) sql.Value {
    return if (x == null) .null else .{ .text = o.text(x) };
}
fn report(err: anyerror) void {
    std.debug.print("Broder: {s}\n", .{@errorName(err)});
    if (database) |db| std.debug.print("SQLite: {s}\n", .{db.message()});
}
pub fn active() ?*Window {
    const key = send(application, "keyWindow", Id, .{});
    for (windows.items) |w| if (!w.closed and w.native == key) {
        return w;
    };
    for (windows.items) |w| if (!w.closed) {
        for (w.tabs.items) |tab| if (webFullscreen(tab.web) and send(tab.web, "window", Id, .{}) == key) return w;
    };
    for (windows.items) |w| if (!w.closed) {
        return w;
    };
    return null;
}
fn webFullscreen(web: Id) bool {
    return send(web, "fullscreenState", usize, .{}) != 0;
}
pub fn forWeb(web: Id) ?struct { window: *Window, tab: *Tab } {
    if (web == null) return null;
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| if (tab.web == web) {
            return .{ .window = w, .tab = tab };
        };
    }
    return null;
}
pub fn collectWebViews(views: *std.ArrayList(Id)) void {
    for (windows.items) |w| if (!w.closed) {
        for (w.tabs.items) |tab| if (tab.web != null) views.append(alloc, tab.web) catch return;
    };
}
fn forNative(native: Id) ?*Window {
    for (windows.items) |w| if (!w.closed and w.native == native) {
        return w;
    };
    return null;
}
fn userAgent() Id {
    const bundle = send(o.cls("NSBundle"), "bundleWithPath:", Id, .{str("/Applications/Safari.app")});
    const version = send(bundle, "objectForInfoDictionaryKey:", Id, .{str("CFBundleShortVersionString")});
    var buf: [512]u8 = undefined;
    return str(std.fmt.bufPrint(&buf, "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/{s} Safari/605.1.15", .{if (version == null) "26.0" else o.text(version)}) catch unreachable);
}
pub fn load(w: *Window, tab: *Tab, url: Id) !void {
    try model.ensureVisitSource(w.store.db, tab.id, tab.visit);
    w.ensureWebView(tab);
    if (w.file_panel) |panel| if (panel.tab == tab) w.cancelFilePanel();
    if (w.dialog) |d| if (d.tab == tab) {
        w.finishDialog(false);
    };
    w.navigationIcon(tab, url);
    o.release(tab.url);
    tab.url = o.retain(str(a.absolute(url)));
    w.updateTabMetadata(tab);
    try w.store.db.execute("UPDATE tabs SET url=? WHERE id=?", &.{ value(tab.url), value(tab.id) });
    send(tab.web, "setPageZoom:", void, .{try model.zoom(w.store.db, url)});
    if (send(url, "isFileURL", bool, .{})) {
        _ = send(tab.web, "loadFileURL:allowingReadAccessToURL:", Id, .{ url, send(url, "URLByDeletingLastPathComponent", Id, .{}) });
    } else {
        const request = send(o.cls("NSURLRequest"), "requestWithURL:", Id, .{url});
        _ = send(tab.web, "loadRequest:", Id, .{request});
    }
    if (w.native_page != null and tab == w.selected()) {
        if (w.palette_embedded) w.dismissPalette();
        native_ui.remove(w.native_page);
        w.native_page = null;
        w.native_scroll = null;
        w.clearDownloadProgress();
    }
    if (tab == w.selected()) {
        try w.attach();
        w.layout();
    }
}
pub fn makeWindow(existing: Id, url: Id) !*Window {
    return makeWindowWithInitial(existing, url, true);
}
pub fn hiddenTests() bool {
    return builtin.is_test and getenv("BRODER_VISIBLE_TESTS") == null;
}
fn presentWindow(native: Id) void {
    const runloop = send(o.cls("NSRunLoop"), "currentRunLoop", Id, .{});
    if (eq(send(runloop, "currentMode", Id, .{}), NSEventTrackingRunLoopMode)) {
        // NSMenu can reactivate its source while finishing a mouse selection.
        // Present after tracking ends, in the default mode, so that restoration
        // cannot put the requested window behind its source.
        send(delegate, "performSelector:withObject:afterDelay:", void, .{ o.sel("presentWindowAfterTracking:"), native, @as(f64, 0) });
        return;
    }
    // Hidden tests intercept the native presentation boundary.
    send(native, "makeKeyAndOrderFront:", void, .{@as(Id, null)});
}
fn presentWindowAfterTracking(_: Id, _: o.Sel, native: Id) callconv(.c) void {
    // The queued request retains the native window, which may since have closed.
    if (forNative(native) != null) presentWindow(native);
}
pub fn makeWindowWithInitial(existing: Id, url: Id, create_initial: bool) !*Window {
    return makeWindowMode(existing, url, create_initial, .regular, null);
}
pub fn makeWindowMode(existing: Id, url: Id, create_initial: bool, mode: Window.Mode, parent: ?*Window) !*Window {
    return makeWindowModeAt(existing, url, create_initial, mode, parent, null);
}
fn makeWindowModeAt(existing: Id, url: Id, create_initial: bool, mode: Window.Mode, parent: ?*Window, initial_frame: ?o.Rect) !*Window {
    return makeWindowConfigured(existing, url, create_initial, mode, parent, .{ .frame = initial_frame });
}
const WindowOptions = struct { frame: ?o.Rect = null, popup: bool = false, features: Id = null, present: bool = true };
fn popupFrame(native: Id, parent: Id, features: Id, requested: ?o.Rect) !o.Rect {
    const geometry = window_features.Geometry.read(features);
    const screens = send(o.cls("NSScreen"), "screens", Id, .{});
    const primary = send(send(screens, "firstObject", Id, .{}), "frame", o.Rect, .{});
    const primary_top = primary.origin.y + primary.size.height;
    var screen = send(parent, "screen", Id, .{}) orelse send(o.cls("NSScreen"), "mainScreen", Id, .{});
    const parent_frame = send(parent orelse native, "frame", o.Rect, .{});
    // Honor placement on another connected display, including negative x.
    const point = if (requested) |frame| o.Point{ .x = frame.origin.x, .y = frame.origin.y + frame.size.height } else o.Point{ .x = geometry.x orelse parent_frame.origin.x, .y = if (geometry.y) |y| primary_top - y else parent_frame.origin.y + parent_frame.size.height };
    for (0..send(screens, "count", usize, .{})) |index| {
        const candidate = send(screens, "objectAtIndex:", Id, .{index});
        const frame = send(candidate, "frame", o.Rect, .{});
        if (point.x >= frame.origin.x and point.x < frame.origin.x + frame.size.width and point.y >= frame.origin.y and point.y <= frame.origin.y + frame.size.height) {
            screen = candidate;
            break;
        }
    }
    const outer = send(native, "frameRectForContentRect:", o.Rect, .{o.rect(0, 0, 600, 600)});
    const chrome = o.Size{
        .width = outer.size.width - 600 + content_inset * 2,
        .height = outer.size.height - 600 + content_top + content_inset,
    };
    const visible = send(screen, "visibleFrame", o.Rect, .{});
    const fallback = geometry.frame(parent_frame, visible, primary_top, chrome) orelse return error.InvalidPopupScreen;
    const minimum = window_features.minimumSize(visible, chrome);
    const result = if (requested) |frame| window_features.constrain(frame, fallback, visible, minimum) orelse return error.InvalidPopupScreen else fallback;
    // AppKit must not expand a clamped frame beyond a small display's work area.
    send(native, "setMinSize:", void, .{minimum});
    return result;
}
pub fn makeWindowConfigured(existing: Id, url: Id, create_initial: bool, mode: Window.Mode, parent: ?*Window, options: WindowOptions) !*Window {
    if (parent) |p| if (p.closed or p.mode != mode) return error.InvalidParentWindow;
    var registered = false;
    const is_private = mode == .private;
    const session: ?*browser_session.Session = if (is_private)
        (if (parent) |p| p.session.?.retain() else try browser_session.Session.create(delegate, downloadsChanged, downloadsProgressChanged, iconsChanged))
    else
        null;
    errdefer if (!registered) {
        if (session) |shared| shared.release();
    };
    const db = if (session) |shared| shared.db else database orelse return error.NoDatabase;
    const w = try alloc.create(Window);
    errdefer if (!registered) alloc.destroy(w);
    const native = send(send(o.cls("BroderWindow"), "alloc", Id, .{}), "initWithContentRect:styleMask:backing:defer:", Id, .{ o.rect(0, 0, 1180, 800), @as(usize, 1 | 2 | 4 | 8 | 32768), @as(usize, 2), false });
    errdefer if (!registered) {
        send(native, "setDelegate:", void, .{@as(Id, null)});
        send(native, "close", void, .{});
        o.release(native);
    };
    send(native, "setReleasedWhenClosed:", void, .{false});
    send(native, "setTitle:", void, .{str(if (is_private) "Broder — Private Browsing" else "Broder")});
    if (is_private) {
        send(native, "setAppearance:", void, .{send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str("NSAppearanceNameDarkAqua")})});
        send(native, "setRestorable:", void, .{false});
        send(native, "setExcludedFromWindowsMenu:", void, .{true});
    }
    send(native, "setTitleVisibility:", void, .{@as(usize, 1)});
    send(native, "setTitlebarAppearsTransparent:", void, .{true});
    send(native, "setTitlebarSeparatorStyle:", void, .{@as(isize, 1)}); // None: tabs float on the window material.
    send(native, "setOpaque:", void, .{false});
    send(native, "setBackgroundColor:", void, .{native_ui.color("clearColor")});
    send(native, "setMinSize:", void, .{o.Size{ .width = 680, .height = 480 }});
    send(native, "setDelegate:", void, .{delegate});
    const root = native_ui.view("BroderRoot", o.rect(0, 0, 1180, 800));
    send(native, "setContentView:", void, .{root});
    o.release(root);
    // One behind-window material surrounds both the floating tabs and the page.
    // AppKit handles active/inactive appearance and Reduce Transparency.
    const backdrop = native_ui.material(root, native_ui.bounds(root), 3, false);
    if (is_private) native_ui.background(backdrop, native_ui.alpha(privateColor(0.20), 0.72), 0);
    // Keep desktop blur beneath the glass so the full window remains frosted.
    const window_glass = native_ui.glassBackdrop(root, native_ui.bounds(root), 16);
    if (is_private) send(window_glass, "setTintColor:", void, .{privateColor(0.08)});
    const tint_view = native_ui.view("BroderDecoration", native_ui.bounds(root));
    native_ui.add(root, tint_view);
    o.release(tint_view);
    const grain_view = native_ui.view("BroderDecoration", native_ui.bounds(root));
    native_ui.add(root, grain_view);
    o.release(grain_view);
    const strip = native_ui.view("BroderView", o.rect(82, 0, 1086, 40));
    send(strip, "setClipsToBounds:", void, .{true});
    send(strip, "setWantsLayer:", void, .{true});
    send(send(strip, "layer", Id, .{}), "setMasksToBounds:", void, .{true});
    native_ui.add(root, strip);
    o.release(strip);
    const doc = native_ui.view("BroderTabStrip", native_ui.bounds(strip));
    const strip_scroll = native_ui.scroll(strip, native_ui.bounds(strip), doc, false);
    send(strip_scroll, "setBorderType:", void, .{@as(usize, 0)});
    send(strip_scroll, "setScrollerStyle:", void, .{@as(usize, 1)}); // Overlay: tab widths stay stable.
    send(strip_scroll, "setAutohidesScrollers:", void, .{true});
    send(strip_scroll, "setHorizontalScrollElasticity:", void, .{@as(isize, 1)}); // None
    send(strip_scroll, "setVerticalScrollElasticity:", void, .{@as(isize, 1)});
    o.release(doc);
    send(send(doc, "layer", Id, .{}), "setMasksToBounds:", void, .{true});
    const tabs = native_ui.view("BroderView", native_ui.bounds(doc));
    native_ui.add(doc, tabs);
    o.release(tabs);
    const frame_shadow = native_ui.view("BroderDecoration", contentFrame(native_ui.bounds(root).size));
    native_ui.add(root, frame_shadow);
    o.release(frame_shadow);
    const content = native_ui.view("BroderView", contentFrame(native_ui.bounds(root).size));
    send(content, "setWantsLayer:", void, .{true});
    const content_layer = send(content, "layer", Id, .{});
    send(content_layer, "setCornerRadius:", void, .{content_radius});
    send(content_layer, "setCornerCurve:", void, .{str("continuous")});
    // Clip live WebKit and built-in pages to the same inset surface.
    send(content_layer, "setMasksToBounds:", void, .{true});
    native_ui.add(root, content);
    o.release(content);
    w.* = .{ .mode = mode, .session = session, .ui_scope = ui.Scope.init(), .native = native, .root = root, .backdrop = backdrop, .window_glass = window_glass, .tint_view = tint_view, .grain_view = grain_view, .frame_shadow = frame_shadow, .strip = strip, .strip_scroll = strip_scroll, .strip_doc = doc, .strip_tabs = tabs, .content = content, .store = try model.Store.init(db, existing) };
    errdefer if (!registered) {
        w.ui_scope.deinit();
        if (existing == null) db.execute("DELETE FROM windows WHERE id=?", &.{value(w.store.window)}) catch {};
        w.store.deinit();
    };
    if (existing == null and options.popup) try db.execute("UPDATE windows SET popup=1 WHERE id=?", &.{value(w.store.window)});
    w.popup = try db.scalar("SELECT popup FROM windows WHERE id=?", &.{value(w.store.window)}) != 0;
    const preference = try db.setting("tabs.vertical");
    w.vertical_tabs = if (preference != null) eqText(preference, "1") else if (parent) |p| p.vertical_tabs else if (is_private) eqText(try database.?.setting("tabs.vertical"), "1") else false;
    send(doc, "setVertical:", void, .{w.vertical_tabs});
    w.configureTabScroller();
    const strip_menu = o.new("NSMenu");
    send(strip_menu, "setDelegate:", void, .{delegate});
    w.addTabBarMenuItems(strip_menu);
    // Both empty space and the New Tab button inherit the bar's menu.
    for ([_]Id{ strip, doc, tabs, strip_scroll }) |view| send(view, "setMenu:", void, .{strip_menu});
    o.release(strip_menu);
    if (is_private) {
        w.private_badge = ui.native.id(ui.label(v(root), .{ .text = "Private", .font_size = 12, .alignment = .center }));
    } else if (extension_manager != null) {
        w.extension_toolbar = broder_extensions_toolbar(extension_manager, native);
        native_ui.add(root, w.extension_toolbar);
        o.release(w.extension_toolbar); // root view owns its lifetime
    }
    try windows.ensureUnusedCapacity(alloc, 1);
    if (try w.store.count() == 0 and create_initial) {
        _ = try w.store.add(.web, url, true);
    } else if (url != null) {
        _ = try w.store.add(.web, url, true);
    }
    w.configurePresentation();
    w.applyLook();
    const saved = try db.string("SELECT frame FROM windows WHERE id=?", &.{value(w.store.window)});
    if (w.popup) {
        // Validate before AppKit sees any coordinates, including session restore
        // after a monitor was unplugged or its resolution/work area changed.
        const requested = options.frame orelse if (saved != null) NSRectFromString(saved) else null;
        const frame = try popupFrame(native, if (parent) |p| p.native else null, options.features, requested);
        send(native, "setFrame:display:", void, .{ frame, true });
    } else if (options.frame) |frame| {
        send(native, "setFrame:display:", void, .{ frame, true });
    } else if (saved != null) {
        send(native, "setFrame:display:", void, .{ NSRectFromString(saved), true });
    } else send(native, "center", void, .{});
    if (w.popup) try db.execute("UPDATE windows SET frame=? WHERE id=?", &.{ value(NSStringFromRect(send(native, "frame", o.Rect, .{}))), value(w.store.window) });
    windows.appendAssumeCapacity(w);
    registered = true;
    // Registered windows retain stable identity until application shutdown.
    errdefer closeWindow(w);
    try w.sync();
    if (options.present) presentWindow(native);
    return w;
}
fn commandAction(name: []const u8) ?Action {
    inline for (.{ .{ "newTab", Action.new_tab }, .{ "newWindow", Action.new_window }, .{ "newPrivateWindow", Action.new_private_window }, .{ "history", Action.history }, .{ "downloads", Action.downloads }, .{ "settings", Action.settings }, .{ "extensions", Action.extensions }, .{ "toggleTabOrientation", Action.toggle_tab_orientation }, .{ "reload", Action.reload }, .{ "back", Action.back }, .{ "forward", Action.forward }, .{ "reopen", Action.reopen }, .{ "reopenTab", Action.reopen_tab }, .{ "reopenWindow", Action.reopen_window }, .{ "find", Action.find }, .{ "openFile", Action.open_file }, .{ "savePage", Action.save_page }, .{ "print", Action.print_page }, .{ "fullscreen", Action.fullscreen }, .{ "minimize", Action.minimize }, .{ "inspector", Action.inspector }, .{ "quit", Action.quit } }) |entry| {
        if (std.mem.eql(u8, name, entry[0])) return entry[1];
    }
    return null;
}
pub fn perform(w: *Window, action: Action) !void {
    if (!w.supportsAction(action)) return;
    switch (action) {
        .new_tab => {
            _ = try w.store.add(.web, null, true);
            try w.sync();
        },
        .new_window => {
            _ = try w.childWindow(null, true);
        },
        .new_private_window => {
            _ = try makeWindowMode(null, null, true, .private, null);
        },
        .address => try w.presentPalette(true),
        .palette => try w.presentPalette(false),
        .toggle_tab_orientation => try w.setVerticalTabs(!w.vertical_tabs),
        .close_tab => {
            if (w.tabs.items.len == 1) send(w.native, "performClose:", void, .{@as(Id, null)}) else if (w.selected()) |tab| {
                try w.store.close(tab.id);
                try w.sync();
            }
        },
        .close_window => send(w.native, "performClose:", void, .{@as(Id, null)}),
        .close_others => {
            const keep = o.retain(try w.store.selected());
            defer o.release(keep);
            for (w.tabs.items) |tab| if (!eq(tab.id, keep)) {
                try w.store.close(tab.id);
            };
            try w.sync();
        },
        .reopen => {
            switch ((try model.Store.latestClosed(w.store.db)) orelse return) {
                .tab => try perform(w, .reopen_tab),
                .window => try restoreClosedWindow(w),
            }
        },
        .reopen_tab => {
            _ = try w.store.reopen();
            try w.sync();
        },
        .reopen_window => try restoreClosedWindow(w),
        .back => {
            _ = send(w.web(), "goBack", Id, .{});
        },
        .forward => {
            _ = send(w.web(), "goForward", Id, .{});
        },
        .reload, .reload_origin => {
            if (w.selected()) |tab| {
                if (pageForKind(tab.kind)) |page| internal_bridge.load(tab.web, page) else {
                    _ = if (action == .reload) send(tab.web, "reload", Id, .{}) else send(tab.web, "reloadFromOrigin", Id, .{});
                }
            }
        },
        .stop => send(w.web(), "stopLoading", void, .{}),
        .history, .downloads, .settings, .extensions => {
            _ = try w.store.native(switch (action) {
                .history => .history,
                .downloads => .downloads,
                .extensions => .extensions,
                else => .settings,
            });
            w.dismissPalette();
            try w.sync();
        },
        .find => w.showFind(),
        .find_selection => {
            const selector = o.sel("writeSelectionToPasteboard:types:");
            const responder = send(w.native, "firstResponder", Id, .{});
            const source = if (send(responder, "respondsToSelector:", bool, .{selector})) responder else w.web();
            if (!send(source, "respondsToSelector:", bool, .{selector})) return;
            const pasteboard = send(o.cls("NSPasteboard"), "pasteboardWithUniqueName", Id, .{});
            defer send(pasteboard, "releaseGlobally", void, .{});
            // WebKit's native selection exporter expects the legacy string type;
            // the modern UTI takes its binary-data path and returns no text.
            const types = send(o.cls("NSArray"), "arrayWithObject:", Id, .{str("NSStringPboardType")});
            _ = send(pasteboard, "clearContents", isize, .{});
            if (!send(source, "writeSelectionToPasteboard:types:", bool, .{ pasteboard, types })) return;
            const query = send(pasteboard, "stringForType:", Id, .{str("NSStringPboardType")});
            if (o.text(query).len == 0) return;
            w.showFind();
            if (w.find_input != null) {
                ui.native.textField(w.find_input).setText(o.text(query));
                w.find(false);
            }
        },
        .find_next => w.find(false),
        .find_previous => w.find(true),
        .zoom_in, .zoom_out, .zoom_reset => {
            if (w.selected()) |tab| {
                if (pageForKind(tab.kind) != null) {
                    send(tab.web, "setPageZoom:", void, .{model.clampZoom(if (action == .zoom_reset) 1 else send(tab.web, "pageZoom", f64, .{}) + @as(f64, if (action == .zoom_in) 0.1 else -0.1))});
                    return;
                }
                if (action == .zoom_reset) {
                    broder_web_zoom_reset(tab.web);
                }
                const level = send(tab.web, "pageZoom", f64, .{});
                const next = model.clampZoom(if (action == .zoom_reset) 1 else level + @as(f64, if (action == .zoom_in) 0.1 else -0.1));
                const url = a.url(o.text(tab.url));
                if (a.origin(url) == null) {
                    // Local files and other originless documents have no site
                    // preference. Apply zoom to this WebView directly.
                    send(tab.web, "setPageZoom:", void, .{next});
                    return;
                }
                try model.setZoom(w.store.db, url, next);
                notifyInternal(.settings, w.store.db);
                for (windows.items) |other| {
                    if (other.closed or other.store.db.handle != w.store.db.handle) continue;
                    for (other.tabs.items) |t| if (t.kind == .web and t.web != null) {
                        const site_url = a.url(o.text(t.url));
                        if (a.origin(site_url) != null) send(t.web, "setPageZoom:", void, .{try model.zoom(w.store.db, site_url)});
                    };
                }
            }
        },
        .next_tab, .previous_tab => {
            const tab = w.selected();
            for (w.tabs.items, 0..) |t, i| if (t == tab) {
                const next = if (action == .next_tab) (i + 1) % w.tabs.items.len else (i + w.tabs.items.len - 1) % w.tabs.items.len;
                w.dismissPalette();
                try w.store.select(w.tabs.items[next].id);
                try w.sync();
                break;
            };
        },
        .inspector => {
            if (w.selected()) |tab| if (tab.kind == .web) {
                _ = web_inspector.show(tab.web, delegate);
            };
        },
        .profile => try openProfile(),
        .open_file => broder_document_open(w.native, documentFilesChosen),
        .save_page, .print_page => {
            const tab = w.selected() orelse return;
            if (tab.kind != .web or w.showingStartPage()) return;
            if (action == .save_page) broder_document_save(tab.web, w.native) else broder_document_print(tab.web, w.native);
        },
        .fullscreen => send(w.native, "toggleFullScreen:", void, .{@as(Id, null)}),
        .minimize => send(w.native, "performMiniaturize:", void, .{@as(Id, null)}),
        .quit => send(application, "terminate:", void, .{@as(Id, null)}),
    }
}
fn restoreClosedWindow(context: ?*Window) !void {
    const db = if (context) |w| w.store.db else database orelse return error.NoDatabase;
    const id = (try model.Store.restoreWindow(db)) orelse return;
    defer o.release(id);
    const mode: Window.Mode = if (context) |w| w.mode else .regular;
    _ = try makeWindowMode(id, null, false, mode, if (mode == .private) context else null);
}
pub fn menuItem(menu: Id, title: []const u8, action: ?[*:0]const u8, key: []const u8, modifiers: usize, tag: isize) Id {
    const item = send(send(o.cls("NSMenuItem"), "alloc", Id, .{}), "initWithTitle:action:keyEquivalent:", Id, .{ str(title), if (action) |name| o.sel(name) else @as(?o.Sel, null), str(key) });
    send(item, "setTarget:", void, .{delegate});
    send(item, "setTag:", void, .{tag});
    send(item, "setKeyEquivalentModifierMask:", void, .{modifiers});
    send(menu, "addItem:", void, .{item});
    o.release(item);
    return item;
}

fn tabMenuTitle(tab: *Tab) Id {
    if (o.text(tab.title).len > 0) return tab.title;
    if (o.text(tab.url).len > 0) return tab.url;
    return str(if (tab.kind == .web) "New Tab" else tab.kind.title());
}

pub fn documentFilesChosen(native: Id, urls: Id) callconv(.c) void {
    const w = forNative(native) orelse return;
    if (w.popup or send(urls, "count", usize, .{}) == 0) return;
    for (0..send(urls, "count", usize, .{})) |i| {
        _ = w.store.add(.web, send(urls, "objectAtIndex:", Id, .{i}), i == 0) catch |err| {
            report(err);
            continue;
        };
    }
    w.dismissPalette();
    w.sync() catch |err| report(err);
}

pub fn selectMenuTab(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const id = send(sender, "representedObject", Id, .{});
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| if (eq(tab.id, id)) {
            w.store.select(tab.id) catch |err| {
                report(err);
                return;
            };
            w.dismissPalette();
            w.sync() catch |err| report(err);
            presentWindow(w.native);
            return;
        };
    }
}

pub fn selectMenuWindow(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const w = forNative(send(sender, "representedObject", Id, .{})) orelse return;
    send(w.native, "deminiaturize:", void, .{@as(Id, null)});
    presentWindow(w.native);
}

pub fn menuNeedsUpdate(self: Id, selector: o.Sel, menu: Id) callconv(.c) void {
    const title = send(menu, "title", Id, .{});
    if (eqText(title, "Tabs")) {
        while (send(menu, "numberOfItems", usize, .{}) > 2) send(menu, "removeItemAtIndex:", void, .{@as(usize, 2)});
        const w = active() orelse return;
        if (w.popup) return;
        send(menu, "addItem:", void, .{send(o.cls("NSMenuItem"), "separatorItem", Id, .{})});
        for (w.tabs.items, 0..) |tab, i| {
            var key: [1]u8 = .{if (i < 8) @intCast('1' + i) else '9'};
            const numbered = i < 8 or i == w.tabs.items.len - 1;
            const item = menuItem(menu, o.text(tabMenuTitle(tab)), "selectMenuTab:", if (numbered) &key else "", if (numbered) command else 0, 0);
            send(item, "setRepresentedObject:", void, .{tab.id});
            send(item, "setState:", void, .{@as(isize, if (tab == w.selected()) 1 else 0)});
        }
        return;
    }
    if (eqText(title, "Window")) {
        while (send(menu, "numberOfItems", usize, .{}) > 3) send(menu, "removeItemAtIndex:", void, .{@as(usize, 3)});
        send(menu, "addItem:", void, .{send(o.cls("NSMenuItem"), "separatorItem", Id, .{})});
        for (windows.items) |w| {
            if (w.closed) continue;
            w.updateWindowTitle();
            const item = menuItem(menu, o.text(send(w.native, "title", Id, .{})), "selectMenuWindow:", "", 0, 0);
            send(item, "setRepresentedObject:", void, .{w.native});
            send(item, "setState:", void, .{@as(isize, if (w == active()) 1 else 0)});
        }
        return;
    }
    extensionTabMenu(self, selector, menu);
}

fn extensionTabMenu(_: Id, _: o.Sel, menu: Id) callconv(.c) void {
    const toggle = send(menu, "itemWithTitle:", Id, .{str("Vertical Tabs")});
    const w = tabBarMenuWindow(toggle) orelse return;
    send(toggle, "setState:", void, .{@as(isize, if (w.vertical_tabs) 1 else 0)});
    const item = send(menu, "itemWithTitle:", Id, .{str("Extensions")});
    send(item, "setSubmenu:", void, .{@as(Id, null)});
    send(item, "setAction:", void, .{o.sel("tabBarExtensions:")});
    if (extension_manager == null or w.mode != .regular) return;
    for (w.tabs.items) |tab| {
        const cell = tab.cell orelse continue;
        if (send(ui.native.id(cell.button), "menu", Id, .{}) != menu or !extensionVisible(tab)) continue;
        const extensions = broder_extensions_tab_menu(extension_manager, tab.id) orelse return;
        defer o.release(extensions);
        if (send(extensions, "numberOfItems", usize, .{}) == 0) return;
        send(item, "setAction:", void, .{@as(?o.Sel, null)});
        send(item, "setSubmenu:", void, .{extensions});
        return;
    }
}

fn tabBarMenuWindow(item: Id) ?*Window {
    const id = send(item, "representedObject", Id, .{});
    for (windows.items) |w| if (!w.closed and eq(w.store.window, id)) return w;
    return null;
}

fn tabBarExtensions(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const w = tabBarMenuWindow(sender) orelse return;
    perform(w, .extensions) catch |err| report(err);
}

pub fn toggleVerticalTabs(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const w = tabBarMenuWindow(sender) orelse return;
    perform(w, .toggle_tab_orientation) catch |err| report(err);
    send(sender, "setState:", void, .{@as(isize, if (w.vertical_tabs) 1 else 0)});
}

fn contextHit(element: Id) Id {
    if (!send(element, "respondsToSelector:", bool, .{o.sel("hitTestResult")})) return null;
    return send(element, "hitTestResult", Id, .{});
}

fn contextLink(hit: Id) Id {
    if (send(hit, "respondsToSelector:", bool, .{o.sel("isContentEditable")}) and send(hit, "isContentEditable", bool, .{})) return null;
    if (!send(hit, "respondsToSelector:", bool, .{o.sel("absoluteLinkURL")})) return null;
    return send(hit, "absoluteLinkURL", Id, .{});
}

fn addMediaURLItem(menu: Id, hit: Id) void {
    var url: Id = null;
    var title: []const u8 = "";
    if (send(hit, "respondsToSelector:", bool, .{o.sel("absoluteMediaURL")})) {
        url = send(hit, "absoluteMediaURL", Id, .{});
        if (url != null and send(hit, "respondsToSelector:", bool, .{o.sel("elementType")})) {
            title = switch (send(hit, "elementType", isize, .{})) {
                1 => "Copy Audio URL",
                2 => "Copy Video URL",
                else => "",
            };
        }
    }
    if (title.len == 0 and send(hit, "respondsToSelector:", bool, .{o.sel("absoluteImageURL")})) {
        url = send(hit, "absoluteImageURL", Id, .{});
        if (url != null) title = "Copy Image URL";
    }
    if (url == null or title.len == 0) return;
    const item = menuItem(menu, title, "copyMediaURL:", "", 0, 0);
    // Retain this hit's URL; later menus and tab changes cannot retarget Copy.
    send(item, "setRepresentedObject:", void, .{url});
    send(item, "setEnabled:", void, .{true});
}

fn isNavigationItem(item: Id) bool {
    const tag = send(item, "tag", isize, .{});
    const identifier = send(item, "identifier", Id, .{});
    const action = send(item, "action", ?o.Sel, .{});
    return tag == 9 or tag == 10 or eqText(identifier, "WKMenuItemIdentifierGoBack") or eqText(identifier, "WKMenuItemIdentifierGoForward") or action == o.sel("goBack:") or action == o.sel("goForward:");
}

fn contextMenu(_: Id, _: o.Sel, web: Id, proposed: Id, element: Id, _: Id, completion: Id) callconv(.c) void {
    const hit = contextHit(element);
    if (contextLink(hit)) |url| {
        const menu = o.new("NSMenu");
        defer o.release(menu);
        send(menu, "setAutoenablesItems:", void, .{false});
        send(menu, "setAllowsContextMenuPlugIns:", void, .{false});
        if (send(menu, "respondsToSelector:", bool, .{o.sel("setAutomaticallyInsertsWritingToolsItems:")})) send(menu, "setAutomaticallyInsertsWritingToolsItems:", void, .{false});
        // Keep both the hit URL and the originating web view with each menu.
        // Active windows, selected tabs, and later hit tests cannot retarget it.
        const objects = [_]Id{ web, url };
        const context = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &objects, objects.len });
        const tab = menuItem(menu, "Open Link in New Tab", "openLinkTab:", "", 0, 0);
        send(tab, "setRepresentedObject:", void, .{context});
        send(tab, "setEnabled:", void, .{if (forWeb(web)) |found| !found.window.popup else false});
        const window = menuItem(menu, "Open Link in New Window", "openLinkWindow:", "", 0, 0);
        send(window, "setRepresentedObject:", void, .{context});
        addMediaURLItem(menu, hit);
        // WebKit owns extension actions and their hit-test context. Preserve
        // its proposed items (including extension submenus) on links as well.
        if (send(proposed, "numberOfItems", usize, .{}) > 0) {
            // Some native menu targets are weak; keep their original menu alive
            // while copied items are displayed in Broder's link menu.
            objc_setAssociatedObject(menu, &proposed_menu_owner_key, proposed, 1);
            send(menu, "addItem:", void, .{send(o.cls("NSMenuItem"), "separatorItem", Id, .{})});
            const items = send(send(proposed, "itemArray", Id, .{}), "copy", Id, .{});
            defer o.release(items);
            for (0..send(items, "count", usize, .{})) |i| {
                const item = send(items, "objectAtIndex:", Id, .{i});
                if (isNavigationItem(item) or eqText(send(item, "identifier", Id, .{}), "WKMenuItemIdentifierOpenLinkInNewWindow")) continue;
                const item_copy = send(item, "copy", Id, .{});
                send(menu, "addItem:", void, .{item_copy});
                o.release(item_copy);
            }
        }
        broder_context_menu_done(completion, menu);
        return;
    }
    const menu = if (proposed) |value_| o.retain(value_) else o.new("NSMenu");
    defer o.release(menu);
    // Preserve WebKit's native items/targets, especially Inspect Element's hit
    // node and native editing operations. Replace only its optional navigation.
    var index = send(menu, "numberOfItems", usize, .{});
    while (index > 0) {
        index -= 1;
        if (isNavigationItem(send(menu, "itemAtIndex:", Id, .{index}))) send(menu, "removeItemAtIndex:", void, .{index});
    }
    while (send(menu, "numberOfItems", usize, .{}) > 0 and send(send(menu, "itemAtIndex:", Id, .{@as(usize, 0)}), "isSeparatorItem", bool, .{})) send(menu, "removeItemAtIndex:", void, .{@as(usize, 0)});
    if (send(menu, "numberOfItems", usize, .{}) > 0) send(menu, "insertItem:atIndex:", void, .{ send(o.cls("NSMenuItem"), "separatorItem", Id, .{}), @as(usize, 0) });
    const back = send(send(o.cls("NSMenuItem"), "alloc", Id, .{}), "initWithTitle:action:keyEquivalent:", Id, .{ str("Back"), o.sel("contextBack:"), str("") });
    defer o.release(back);
    send(back, "setTarget:", void, .{delegate});
    send(back, "setRepresentedObject:", void, .{web});
    send(back, "setIdentifier:", void, .{str("WKMenuItemIdentifierGoBack")});
    send(back, "setEnabled:", void, .{send(web, "canGoBack", bool, .{})});
    send(menu, "insertItem:atIndex:", void, .{ back, @as(usize, 0) });
    const forward = send(send(o.cls("NSMenuItem"), "alloc", Id, .{}), "initWithTitle:action:keyEquivalent:", Id, .{ str("Forward"), o.sel("contextForward:"), str("") });
    defer o.release(forward);
    send(forward, "setTarget:", void, .{delegate});
    send(forward, "setRepresentedObject:", void, .{web});
    send(forward, "setIdentifier:", void, .{str("WKMenuItemIdentifierGoForward")});
    send(forward, "setEnabled:", void, .{send(web, "canGoForward", bool, .{})});
    send(menu, "insertItem:atIndex:", void, .{ forward, @as(usize, 1) });
    addMediaURLItem(menu, hit);
    broder_context_menu_done(completion, menu);
}

fn copyMediaURL(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const url = send(sender, "representedObject", Id, .{}) orelse return;
    const pasteboard = send(o.cls("NSPasteboard"), "generalPasteboard", Id, .{});
    _ = send(pasteboard, "clearContents", isize, .{});
    _ = send(pasteboard, "setString:forType:", bool, .{ send(url, "absoluteString", Id, .{}), str("public.utf8-plain-text") });
}

fn inspectorOpenURL(_: Id, _: o.Sel, inspector: Id, url: Id) callconv(.c) void {
    if (url == null or !send(inspector, "respondsToSelector:", bool, .{o.sel("webView")})) return;
    const web = send(inspector, "webView", Id, .{}) orelse return;
    const found = forWeb(web) orelse return;
    _ = found.window.childWindowFrom(url, true, found.tab.visit) catch |e| report(e);
}

pub fn openLinkTab(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const context = send(sender, "representedObject", Id, .{});
    const found = forWeb(send(context, "objectAtIndex:", Id, .{@as(usize, 0)})) orelse return;
    if (found.window.popup) return;
    const url = send(context, "objectAtIndex:", Id, .{@as(usize, 1)});
    _ = found.window.addLinkTab(found.tab.id, url, false) catch |e| {
        report(e);
        return;
    };
    found.window.sync() catch |e| report(e);
}

fn openLinkWindow(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const context = send(sender, "representedObject", Id, .{});
    const found = forWeb(send(context, "objectAtIndex:", Id, .{@as(usize, 0)})) orelse return;
    _ = found.window.childWindowFrom(send(context, "objectAtIndex:", Id, .{@as(usize, 1)}), true, found.tab.visit) catch |e| report(e);
}

pub fn validateMenuItem(_: Id, _: o.Sel, item: Id) callconv(.c) bool {
    const action = send(item, "action", ?o.Sel, .{});
    if (action == o.sel("toggleVerticalTabs:") or action == o.sel("tabBarExtensions:")) {
        const w = tabBarMenuWindow(item) orelse return false;
        if (action == o.sel("toggleVerticalTabs:")) send(item, "setState:", void, .{@as(isize, if (w.vertical_tabs) 1 else 0)});
        return true;
    }
    if (action == o.sel("contextBack:") or action == o.sel("contextForward:")) {
        const web = send(item, "representedObject", Id, .{});
        if (forWeb(web) == null) return false;
        return if (action == o.sel("contextBack:")) send(web, "canGoBack", bool, .{}) else send(web, "canGoForward", bool, .{});
    }
    if (action == o.sel("selectMenuWindow:")) return forNative(send(item, "representedObject", Id, .{})) != null;
    if (action == o.sel("selectMenuTab:")) {
        const id = send(item, "representedObject", Id, .{});
        for (windows.items) |w| {
            if (w.closed) continue;
            for (w.tabs.items) |tab| if (eq(tab.id, id)) return true;
        }
        return false;
    }
    if (action == o.sel("action:")) {
        const tag: Action = @fromBackingInt(@intCast(send(item, "tag", isize, .{})));
        const w = active();
        if (w) |owner| if (!owner.supportsAction(tag)) return false;
        switch (tag) {
            .save_page, .print_page => {
                const owner = w orelse return false;
                const tab = owner.selected() orelse return false;
                return tab.kind == .web and tab.web != null and !owner.showingStartPage() and send(owner.native, "attachedSheet", Id, .{}) == null;
            },
            .minimize, .fullscreen => {
                const owner = w orelse return false;
                if (tag == .fullscreen) {
                    const full = send(owner.native, "styleMask", usize, .{}) & (1 << 14) != 0;
                    send(item, "setTitle:", void, .{str(if (full) "Exit Full Screen" else "Enter Full Screen")});
                }
                return true;
            },
            .inspector => {
                const owner = w orelse return false;
                const tab = owner.selected() orelse return false;
                return tab.kind == .web and web_inspector.available(tab.web);
            },
            else => {},
        }
    }
    return true;
}

fn contextBack(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const web = send(sender, "representedObject", Id, .{});
    if (forWeb(web) != null) _ = send(web, "goBack", Id, .{});
}

fn contextForward(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const web = send(sender, "representedObject", Id, .{});
    if (forWeb(web) != null) _ = send(web, "goForward", Id, .{});
}

pub fn installMenu() void {
    const main = o.new("NSMenu");
    defer o.release(main);
    const groups = .{
        .{ "Broder", .{ .{ "Settings…", ",", command, Action.settings }, .{ "Extensions…", "", @as(usize, 0), Action.extensions }, .{ "Quit Broder", "q", command, Action.quit } } },
        .{ "File", .{ .{ "New Tab", "t", command, Action.new_tab }, .{ "New Window", "n", command, Action.new_window }, .{ "New Private Window", "n", command | shift, Action.new_private_window }, .{ "Close Tab", "w", command, Action.close_tab }, .{ "Close Window", "w", command | shift, Action.close_window }, .{ "Close Other Tabs", "w", command | option, Action.close_others }, .{ "Reopen Last Closed", "t", command | shift, Action.reopen }, .{ "Reopen Closed Tab", "", @as(usize, 0), Action.reopen_tab }, .{ "Reopen Closed Window", "", @as(usize, 0), Action.reopen_window }, .{ "Open File…", "o", command, Action.open_file }, .{ "Save Page As…", "s", command, Action.save_page }, .{ "Print…", "p", command, Action.print_page } } },
        .{ "View", .{ .{ "Command Palette", "k", command, Action.palette }, .{ "Open Location…", "l", command, Action.address }, .{ "Reload", "r", command, Action.reload }, .{ "Reload from Origin", "r", command | option, Action.reload_origin }, .{ "Stop Loading", ".", command, Action.stop }, .{ "Actual Size", "0", command, Action.zoom_reset }, .{ "Zoom In", "+", command, Action.zoom_in }, .{ "Zoom Out", "-", command, Action.zoom_out } } },
        .{ "History", .{ .{ "Back", "[", command, Action.back }, .{ "Forward", "]", command, Action.forward }, .{ "History", "y", command, Action.history }, .{ "Downloads", "l", command | option, Action.downloads } } },
        .{ "Develop", .{ .{ "Show Web Inspector", "i", command | option, Action.inspector }, .{ "Show Profile Folder", "", @as(usize, 0), Action.profile } } },
        .{ "Tabs", .{ .{ "Next Tab", "]", command | shift, Action.next_tab }, .{ "Previous Tab", "[", command | shift, Action.previous_tab } } },
    };
    inline for (groups) |group| {
        const menu = o.new("NSMenu");
        send(menu, "setTitle:", void, .{str(group[0])});
        if (comptime std.mem.eql(u8, group[0], "Tabs")) send(menu, "setDelegate:", void, .{delegate});
        // Do not register noop: for headings: AppKit uses that selector for
        // unbound keys, and WebKit would treat it as a handled page shortcut.
        const item = menuItem(main, group[0], null, "", 0, 0);
        send(item, "setSubmenu:", void, .{menu});
        inline for (group[1]) |entry| {
            _ = menuItem(menu, entry[0], "action:", entry[1], entry[2], @backingInt(entry[3]));
        }
        o.release(menu);
    }
    const app_menu = send(send(main, "itemWithTitle:", Id, .{str("Broder")}), "submenu", Id, .{});
    inline for (.{ .{ "Hide Broder", "hide:", "h", command }, .{ "Hide Others", "hideOtherApplications:", "h", command | option }, .{ "Show All", "unhideAllApplications:", "", @as(usize, 0) } }) |entry| {
        const item = menuItem(app_menu, entry[0], entry[1], entry[2], entry[3], 0);
        send(item, "setTarget:", void, .{application});
    }
    const quit_item = o.retain(send(app_menu, "itemWithTitle:", Id, .{str("Quit Broder")}));
    send(app_menu, "removeItem:", void, .{quit_item});
    send(app_menu, "addItem:", void, .{send(o.cls("NSMenuItem"), "separatorItem", Id, .{})});
    send(app_menu, "addItem:", void, .{quit_item});
    o.release(quit_item);
    const window_menu = o.new("NSMenu");
    defer o.release(window_menu);
    send(window_menu, "setTitle:", void, .{str("Window")});
    send(window_menu, "setDelegate:", void, .{delegate});
    send(menuItem(main, "Window", null, "", 0, 0), "setSubmenu:", void, .{window_menu});
    _ = menuItem(window_menu, "Minimize", "action:", "m", command, @backingInt(Action.minimize));
    _ = menuItem(window_menu, "Enter Full Screen", "action:", "f", command | control, @backingInt(Action.fullscreen));
    const front = menuItem(window_menu, "Bring All to Front", "arrangeInFront:", "", 0, 0);
    send(front, "setTarget:", void, .{application});
    const edit = o.new("NSMenu");
    defer o.release(edit);
    const editItem = menuItem(main, "Edit", null, "", 0, 0);
    send(editItem, "setSubmenu:", void, .{edit});
    _ = o.retain(editItem);
    send(main, "removeItem:", void, .{editItem});
    send(main, "insertItem:atIndex:", void, .{ editItem, @as(usize, 2) });
    o.release(editItem);
    inline for (.{ .{ "Undo", "undo:", "z" }, .{ "Cut", "cut:", "x" }, .{ "Copy", "copy:", "c" }, .{ "Paste", "paste:", "v" }, .{ "Select All", "selectAll:", "a" } }) |item| {
        const mi = menuItem(edit, item[0], item[1], item[2], command, 0);
        send(mi, "setTarget:", void, .{@as(Id, null)});
    }
    inline for (.{ .{ "Redo", "redo:", "z", command | shift }, .{ "Paste and Match Style", "pasteAsPlainText:", "v", command | option | shift } }) |entry| {
        const item = menuItem(edit, entry[0], entry[1], entry[2], entry[3], 0);
        send(item, "setTarget:", void, .{@as(Id, null)});
    }
    _ = menuItem(edit, "Use Selection for Find", "action:", "e", command, @backingInt(Action.find_selection));
    _ = menuItem(edit, "Find…", "action:", "f", command, @backingInt(Action.find));
    _ = menuItem(edit, "Find Next", "action:", "g", command, @backingInt(Action.find_next));
    _ = menuItem(edit, "Find Previous", "action:", "g", command | shift, @backingInt(Action.find_previous));
    send(application, "setMainMenu:", void, .{main});
}

fn windowEvent(self: Id, _: o.Sel, event: Id) callconv(.c) void {
    const kind = send(event, "type", usize, .{});
    if (kind == 3 or (kind == 1 and send(event, "modifierFlags", usize, .{}) & control != 0)) {
        if (forNative(self)) |w| {
            const point = send(w.root, "convertPoint:fromView:", o.Point, .{ send(event, "locationInWindow", o.Point, .{}), @as(Id, null) });
            if (w.verticalHeaderMenu(point)) |menu| {
                _ = o.retain(menu);
                defer o.release(menu);
                send(o.cls("NSMenu"), "popUpContextMenu:withEvent:forView:", void, .{ menu, event, w.root });
                return;
            }
        }
    }
    // Normalize Command-wheel and physical/remapped pinches into one WebKit
    // magnification stream, including page cancellation and native fallback.
    if (kind == 30 or (kind == 22 and send(event, "modifierFlags", usize, .{}) & command != 0)) {
        if (forNative(self)) |w| if (webZoomEvent(w, event)) return;
    }
    if (kind == 25 or kind == 26 or kind == 27) {
        const button = send(event, "buttonNumber", isize, .{});
        if (button == 3 or button == 4) {
            if (kind == 26) {
                if (forNative(self)) |w| perform(w, if (button == 3) .back else .forward) catch |e| report(e);
            }
            return;
        }
    }
    o.superVoid(self, "NSWindow", "sendEvent:", event);
}
// WebKit asks the window for first responder whenever a page focuses an
// element, including autofocus in a hidden background tab and pages that
// finish loading beneath the command palette. Those requests must not take
// keyboard focus from Broder's palette or dialogs. The page keeps its DOM focus
// and WebKit restores it once Broder focuses the visible web view again.
fn windowMakeFirstResponder(self: Id, _: o.Sel, responder: Id) callconv(.c) bool {
    if (forNative(self)) |w| if (w.blocksWebResponder(responder)) return false;
    return o.superBool(self, "NSWindow", "makeFirstResponder:", responder);
}
fn windowBack(self: Id, _: o.Sel, _: Id) callconv(.c) void {
    if (forNative(self)) |w| perform(w, .back) catch |e| report(e);
}
fn windowForward(self: Id, _: o.Sel, _: Id) callconv(.c) void {
    if (forNative(self)) |w| perform(w, .forward) catch |e| report(e);
}
fn windowKeyDown(self: Id, _: o.Sel, event: Id) callconv(.c) void {
    // WebKit resends keydowns that the page did not cancel. A gallery may
    // handle the matching keyup instead; AppKit's final fallback would beep.
    // WebKit has already had its turn, including native text interpretation.
    if (forNative(self)) |w| if (w.selected()) |tab| if (tab.web) |web| {
        const responder = send(self, "firstResponder", Id, .{});
        if (send(responder, "isKindOfClass:", bool, .{o.cls("NSView")}) and
            send(responder, "isDescendantOf:", bool, .{web}))
        {
            if (zoomKeyAction(event)) |action| perform(w, action) catch |e| report(e);
            return;
        }
    };
    o.superVoid(self, "NSWindow", "keyDown:", event);
}
fn swipe(self: Id, _: o.Sel, event: Id) callconv(.c) void {
    const delta = send(event, "deltaX", f64, .{});
    if (delta == 0) {
        o.superVoid(self, "NSWindow", "swipeWithEvent:", event);
        return;
    }
    if (forNative(self)) |w| perform(w, if (delta > 0) .back else .forward) catch |e| report(e);
}
fn zoomKeyAction(event: Id) ?Action {
    const modifiers = send(event, "modifierFlags", usize, .{}) & (command | control | option | shift);
    if (modifiers != command and modifiers != command | shift) return null;
    const chars = send(event, "charactersIgnoringModifiers", Id, .{});
    if (eqText(chars, "+") or eqText(chars, "=")) return .zoom_in;
    if (eqText(chars, "-")) return .zoom_out;
    if (eqText(chars, "0")) return .zoom_reset;
    return null;
}
fn keyEquivalent(self: Id, _: o.Sel, event: Id) callconv(.c) bool {
    const w = forNative(self) orelse return o.superBool(self, "NSWindow", "performKeyEquivalent:", event);
    const key = send(event, "keyCode", u16, .{});
    const flags = send(event, "modifierFlags", usize, .{});
    const modifiers = flags & (command | control | option | shift);
    const chars = send(event, "charactersIgnoringModifiers", Id, .{});
    // Consume popup location/palette shortcuts before global menu dispatch can
    // target another window. Website navigation remains WebKit's responsibility.
    if (w.popup and modifiers == command and (std.ascii.eqlIgnoreCase(o.text(chars), "l") or std.ascii.eqlIgnoreCase(o.text(chars), "k"))) return true;
    const document_action: ?Action = if (modifiers == command and eqText(chars, "o")) .open_file else if (modifiers == command and eqText(chars, "s")) .save_page else if (modifiers == command and eqText(chars, "p")) .print_page else if (modifiers == command and eqText(chars, "m")) .minimize else if (modifiers == command | control and eqText(chars, "f")) .fullscreen else null;
    if (document_action) |action| {
        perform(w, action) catch |err| report(err);
        return true;
    }
    // Resolve privacy-sensitive creation before WebKit/native menu matching.
    if (modifiers == command | shift and (eqText(chars, "n") or eqText(chars, "N"))) {
        perform(w, .new_private_window) catch |e| report(e);
        return true;
    }
    if (modifiers == command | shift and (eqText(chars, "t") or eqText(chars, "T"))) {
        perform(w, .reopen) catch |e| report(e);
        return true;
    }
    if (modifiers == command and eqText(chars, "t")) {
        perform(w, .new_tab) catch |e| report(e);
        return true;
    }
    if (modifiers == command and o.text(chars).len == 1 and o.text(chars)[0] >= '1' and o.text(chars)[0] <= '9') {
        if (w.popup) return true;
        const n = o.text(chars)[0] - '0';
        if (w.tabs.items.len > 0) {
            const i = if (n == 9) w.tabs.items.len - 1 else n - 1;
            if (i < w.tabs.items.len) {
                w.store.select(w.tabs.items[i].id) catch |err| report(err);
                w.sync() catch |err| report(err);
            }
        }
        return true;
    }
    // Route these to the event's window, before WebKit or the global menu can
    // consume them. Shifted brackets arrive as braces on some keyboard layouts.
    const tab_action: ?Action = if (key == 48 and (modifiers == control or modifiers == control | shift))
        (if (modifiers & shift != 0) .previous_tab else .next_tab)
    else if (modifiers == command | shift and (eqText(chars, "]") or eqText(chars, "}")))
        .next_tab
    else if (modifiers == command | shift and (eqText(chars, "[") or eqText(chars, "{")))
        .previous_tab
    else
        null;
    if (tab_action) |action| {
        perform(w, action) catch |e| report(e);
        return true;
    }
    if (key == 53) {
        if (w.dialog != null) {
            w.finishDialog(false);
            return true;
        }
        if (w.store.palette) {
            w.cancelPalette();
            return true;
        }
        if (w.find_panel != null) {
            w.dismissFind();
            return true;
        }
    }
    if ((key == 36 or key == 76) and flags & command != 0 and w.store.palette) {
        const editor = send(w.input, "currentEditor", Id, .{});
        if (!send(editor, "hasMarkedText", bool, .{})) {
            w.activateResult(flags) catch |e| report(e);
            return true;
        }
    }
    // WebKit owns asynchronous cancellation and recognizes its own resends.
    // Offer the page one turn, then apply browser zoom in this window.
    if (zoomKeyAction(event)) |action| {
        if (w.selected()) |tab| if (tab.web) |web| {
            if (send(self, "firstResponder", Id, .{}) == web and send(web, "performKeyEquivalent:", bool, .{event})) return true;
        };
        perform(w, action) catch |e| report(e);
        return true;
    }
    // Keep the native menu as fallback for unhandled page shortcuts.
    if (flags & (command | control) != 0 and send(send(application, "mainMenu", Id, .{}), "performKeyEquivalent:", bool, .{event})) return true;
    return o.superBool(self, "NSWindow", "performKeyEquivalent:", event);
}
fn webZoomEvent(w: *Window, event: Id) bool {
    if (w.overlay != null or w.file_panel != null) return false;
    const tab = w.selected() orelse return false;
    // Finish a pinch on its original view even if the cursor leaves its bounds.
    if (send(event, "type", usize, .{}) == 30) {
        for (w.tabs.items) |candidate| if (broder_web_zoom_is_pinching(candidate.web)) {
            broder_web_zoom_event(candidate.web, event);
            return true;
        };
    }
    const web = tab.web orelse return false;
    const location = send(event, "locationInWindow", o.Point, .{});
    const point = send(web, "convertPoint:fromView:", o.Point, .{ location, @as(Id, null) });
    const bounds = native_ui.bounds(web);
    if (point.x < bounds.origin.x or point.y < bounds.origin.y or point.x >= bounds.origin.x + bounds.size.width or point.y >= bounds.origin.y + bounds.size.height) return false;
    const root = send(w.native, "contentView", Id, .{});
    const root_point = send(root, "convertPoint:fromView:", o.Point, .{ location, @as(Id, null) });
    const hit = send(root, "hitTest:", Id, .{root_point});
    if (!send(hit, "isDescendantOf:", bool, .{web})) return false;

    broder_web_zoom_event(web, event);
    return true;
}
fn webDragActions(_: Id, _: o.Sel, web: Id, _: Id) callconv(.c) usize {
    const found = forWeb(web) orelse return 0;
    const w = found.window;
    if (w.selected() != found.tab or w.overlay != null or w.file_panel != null) return 0;
    // WKDragDestinationActionDHTML | WKDragDestinationActionEdit. WebKit owns
    // trusted DOM events, file inputs and sandbox access to dropped files.
    // Keep Load disabled so an unhandled file drop cannot replace the website.
    return 1 | 2;
}
fn rootResize(self: Id, _: o.Sel, _: o.Size) callconv(.c) void {
    for (windows.items) |w| if (!w.closed and w.root == self) {
        w.layout();
        w.revealSelectedTab();
    };
}
fn windowForStrip(strip: Id) ?*Window {
    for (windows.items) |w| if (!w.closed and !w.popup and w.strip_doc == strip) return w;
    return null;
}
pub fn tabForDrag(id: Id) ?struct { window: *Window, index: usize } {
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items, 0..) |tab, i| if (eq(tab.id, id)) return .{ .window = w, .index = i };
    }
    return null;
}
pub export fn broder_tab_drag_accept(strip: Id, source_strip: Id, id: Id) bool {
    const target = windowForStrip(strip) orelse return false;
    const source = windowForStrip(source_strip) orelse return false;
    const found = tabForDrag(id) orelse return false;
    return found.window == source and source.store.db.handle == target.store.db.handle and source.mode == target.mode;
}
export fn broder_tab_drag_cell(strip: Id, id: Id) Id {
    const w = windowForStrip(strip) orelse return null;
    for (w.tabs.items) |tab| if (eq(tab.id, id)) return if (tab.cell) |cell| ui.native.id(cell.root) else null;
    return null;
}
export fn broder_tab_drag_source_moved(strip: Id, id: Id, x: f64, y: f64) void {
    const w = windowForStrip(strip) orelse return;
    if (w.tab_drag_window_hidden or w.tabs.items.len != 1 or !eq(w.tabs.items[0].id, id)) return;
    const frame = v(w.native).frame();
    const outside = x < frame.origin.x or x >= frame.origin.x + frame.size.width or y < frame.origin.y or y >= frame.origin.y + frame.size.height;
    if (!outside) return;
    // Latch for this drag. The old window bounds are no longer a destination;
    // only cancellation may restore the source window.
    w.tab_drag_window_hidden = true;
    if (!hiddenTests()) send(w.native, "orderOut:", void, .{@as(Id, null)});
}
export fn broder_tab_drag_source_end(strip: Id) void {
    const w = windowForStrip(strip) orelse return;
    if (!w.tab_drag_window_hidden) return;
    w.tab_drag_window_hidden = false;
    presentWindow(w.native);
}
export fn broder_tab_drag_detach(strip: Id, id: Id, x: f64, y: f64) Id {
    const w = windowForStrip(strip) orelse return null;
    const found = tabForDrag(id) orelse return null;
    if (found.window != w) return null;
    var frame = v(w.native).frame();
    frame.origin.x = x - (w.tabs.items[found.index].cell.?.root.frame().size.width / 2) - (if (w.vertical_tabs) content_inset + tab_strip.inset else @as(f64, 82));
    frame.origin.y = y - frame.size.height + (if (w.vertical_tabs) content_top + 20 else @as(f64, 20));
    const other = makeWindowModeAt(null, null, false, w.mode, w, frame) catch |err| {
        report(err);
        return null;
    };
    moveTabTo(w, found.index, other, 0, false) catch |err| {
        report(err);
        send(other.native, "performClose:", void, .{@as(Id, null)});
        return null;
    };
    return other.strip_doc;
}
export fn broder_tab_drag_begin(strip: Id, id: Id) void {
    const w = windowForStrip(strip) orelse return;
    w.tab_drag_external = false;
    _ = id;
}
pub export fn broder_tab_drag_hover(strip: Id, source: Id, pointer_x: f64) void {
    const w = windowForStrip(strip) orelse return;
    w.tab_drag_active = true;
    const geometry = w.tabLayout();
    const x = pointer_x;
    var source_index: ?usize = null;
    for (w.tabs.items, 0..) |tab, i| {
        if (eq(tab.id, source)) {
            source_index = i;
            break;
        }
    }
    w.tab_drop_slot = if (source_index) |index|
        geometry.reorderSlot(x, index, w.tabs.items[index].cell.?.drag_index orelse index)
    else
        geometry.insertionSlot(x);
    w.tab_drag_external = source != null and source_index == null;
    for (w.tabs.items, 0..) |tab, i| if (tab.cell) |*cell| {
        cell.drag_index = if (source_index) |index| tab_strip.reorderedIndex(i, index, w.tab_drop_slot) else if (w.tab_drag_external) i + @intFromBool(i >= w.tab_drop_slot) else null;
    };
    w.layoutTabsAnimated(true);
    const layout = w.tabLayout();
    const marker = if (w.tab_drop_slot >= layout.count) layout.buttonX() - 2.5 else layout.x(w.tab_drop_slot) - layout.gap / 2;
    const extent = if (w.vertical_tabs) native_ui.bounds(strip).size.height else native_ui.bounds(strip).size.width;
    broder_tab_drag_indicator(strip, std.math.clamp(marker, 1.5, @max(1.5, extent - 1.5)), source == null);
}
pub export fn broder_tab_drag_exit(strip: Id) void {
    const w = windowForStrip(strip) orelse return;
    if (!w.tab_drag_active) return;
    w.tab_drag_active = false;
    w.tab_drag_external = false;
    for (w.tabs.items) |tab| if (tab.cell) |*cell| {
        cell.drag_index = null;
    };
    w.layoutTabsAnimated(true);
}
fn commitTabDrop(w: *Window, id: Id, files: Id) !void {
    if (w.popup) return error.PopupWindowFull;
    if (id != null) {
        const source = tabForDrag(id) orelse return error.TabNotFound;
        if (source.window != w) {
            if (source.window.store.db.handle != w.store.db.handle or source.window.mode != w.mode) return error.IncompatibleWindow;
            const slot = w.tab_drop_slot;
            broder_tab_drag_exit(w.strip_doc);
            try moveTabTo(source.window, source.index, w, slot, false);
            return;
        }
        try w.store.dropTab(id, w.tab_drop_slot);
    } else {
        if (send(files, "count", usize, .{}) == 0) return error.NoFiles;
        try w.store.dropFiles(files, w.tab_drop_slot);
        w.dismissPalette();
    }
    w.tab_drag_active = false;
    w.tab_drag_external = false;
    for (w.tabs.items) |tab| if (tab.cell) |*cell| {
        cell.drag_index = null;
    };
    try w.sync();
}
pub export fn broder_tab_drag_drop(strip: Id, id: Id, files: Id) bool {
    const w = windowForStrip(strip) orelse return false;
    commitTabDrop(w, id, files) catch |err| {
        report(err);
        return false;
    };
    return true;
}
fn overlayDown(_: Id, _: o.Sel, _: Id) callconv(.c) void {
    if (active()) |w| w.dismissPalette();
}
pub fn actionCallback(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const tag = send(sender, "tag", isize, .{});
    const w = active() orelse {
        if (tag == @backingInt(Action.reopen) or tag == @backingInt(Action.reopen_tab) or tag == @backingInt(Action.reopen_window)) {
            const db = database orelse return;
            const kind = if (tag == @backingInt(Action.reopen)) model.Store.latestClosed(db) catch |e| {
                report(e);
                return;
            } else if (tag == @backingInt(Action.reopen_tab)) model.Store.ClosedKind.tab else model.Store.ClosedKind.window;
            if (kind == .window) {
                restoreClosedWindow(null) catch |e| report(e);
            } else if (kind == .tab) {
                if (db.scalar("SELECT count(*) FROM closed_tabs", &.{}) catch 0 == 0) return;
                const fresh = makeWindowMode(null, null, false, .regular, null) catch |e| {
                    report(e);
                    return;
                };
                perform(fresh, .reopen_tab) catch |e| report(e);
            }
            return;
        }
        if (tag == @backingInt(Action.quit)) {
            send(application, "terminate:", void, .{@as(Id, null)});
            return;
        }
        const fresh = makeWindowMode(null, null, true, if (tag == @backingInt(Action.new_private_window)) .private else .regular, null) catch |e| {
            report(e);
            return;
        };
        if (tag != @backingInt(Action.new_window) and tag != @backingInt(Action.new_private_window) and tag != @backingInt(Action.new_tab)) perform(fresh, @fromBackingInt(@intCast(tag))) catch |e| report(e);
        return;
    };
    perform(w, @fromBackingInt(@intCast(tag))) catch |e| report(e);
}
fn tabCallback(w: *Window, sender: ui.Button) void {
    const i = @as(usize, @intCast(sender.tag()));
    if (i >= w.tabs.items.len) return;
    const tab = w.tabs.items[i];
    if (tab == w.selected()) w.presentPalette(true) catch |e| report(e) else {
        w.store.select(tab.id) catch |e| report(e);
        w.sync() catch |e| report(e);
    }
}
pub fn openBlockedPopupClicked(w: *Window, sender: ui.Button) void {
    if (w.closed) return;
    for (w.tabs.items) |tab| {
        const contents = if (w.popup) (if (w.popup_header) |*header| header else continue) else (if (tab.cell) |*cell| &cell.contents else continue);
        if (contents.popup_button) |button| if (ui.native.id(button) == ui.native.id(sender)) {
            openBlockedPopup(w, tab) catch |e| report(e);
            return;
        };
    }
}
pub fn openBlockedPopup(w: *Window, tab: *Tab) !void {
    const popup = tab.blocked_popup orelse return;
    tab.blocked_popup = null;
    defer popup.deinit();
    w.updateTabMetadata(tab);
    const url = send(popup.request, "URL", Id, .{});
    // Never turn a script's blocked external-app launch into an implicit open.
    // Ordinary website requests retain their HTTP method, body and referrer.
    if (!websiteURL(url)) return;
    const web = try createRequestedWeb(w, tab, popup.configuration, url, popup.features);
    _ = send(web, "loadRequest:", Id, .{popup.request});
}
fn tabCloseCallback(w: *Window, sender: ui.Button) void {
    const i: usize = @intCast(sender.tag());
    if (i >= w.tabs.items.len) return;
    if (currentModifiers() & option != 0) {
        w.store.select(w.tabs.items[i].id) catch |e| report(e);
        perform(w, .close_others) catch |e| report(e);
    } else {
        w.store.close(w.tabs.items[i].id) catch |e| report(e);
        w.sync() catch |e| report(e);
    }
}
pub fn closeItem(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const target = tabForDrag(send(sender, "representedObject", Id, .{})) orelse return;
    const w = target.window;
    const i = target.index;
    w.store.close(w.tabs.items[i].id) catch |e| report(e);
    w.sync() catch |e| report(e);
}
fn closeOthersItem(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const target = tabForDrag(send(sender, "representedObject", Id, .{})) orelse return;
    const w = target.window;
    const i = target.index;
    w.store.select(w.tabs.items[i].id) catch |e| report(e);
    perform(w, .close_others) catch |e| report(e);
}
fn copyItem(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const target = tabForDrag(send(sender, "representedObject", Id, .{})) orelse return;
    const w = target.window;
    const i = target.index;
    const pasteboard = send(o.cls("NSPasteboard"), "generalPasteboard", Id, .{});
    _ = send(pasteboard, "clearContents", isize, .{});
    _ = send(pasteboard, "setString:forType:", bool, .{ w.tabs.items[i].url, str("public.utf8-plain-text") });
}
fn moveItem(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const target = tabForDrag(send(sender, "representedObject", Id, .{})) orelse return;
    moveTab(target.window, target.index) catch |e| report(e);
}
pub fn moveTab(w: *Window, i: usize) !void {
    const other = try w.childWindow(null, false);
    try moveTabTo(w, i, other, other.tabs.items.len, true);
}
pub fn moveTabTo(w: *Window, i: usize, other: *Window, slot: usize, replace_empty: bool) !void {
    try other.tabs.ensureUnusedCapacity(alloc, 1);
    const tab = w.tabs.items[i];
    try w.store.moveTo(tab.id, &other.store, slot, replace_empty);
    if (w.file_panel) |panel| if (panel.tab == tab) w.cancelFilePanel();
    if (tab.cell) |*cell| cell.remove();
    tab.cell = null;
    _ = w.tabs.orderedRemove(i);
    other.tabs.appendAssumeCapacity(tab);
    if (w.tabs.items.len == 0 and !replace_empty) {
        send(w.native, "performClose:", void, .{@as(Id, null)});
    } else try w.sync();
    try other.sync();
}
fn currentModifiers() usize {
    // Read the event being handled, not the user's current physical keyboard.
    // Besides avoiding a release-before-dispatch race, this isolates local test input.
    return send(send(application, "currentEvent", Id, .{}), "modifierFlags", usize, .{});
}
fn resultCallback(w: *Window, sender: ui.Button) void {
    w.selection = @as(usize, @intCast(sender.tag()));
    w.activateResult(currentModifiers()) catch |e| report(e);
}
fn submitCallback(w: *Window, _: ui.Button) void {
    w.activateResult(currentModifiers()) catch |e| report(e);
}
fn backgroundCallback(w: *Window, _: ui.Button) void {
    w.activateResult(command) catch |e| report(e);
}
fn dismissCallback(w: *Window, _: ui.Button) void {
    w.cancelPalette();
}
fn dismissFindCallback(w: *Window, _: ui.Button) void {
    w.dismissFind();
}
fn dialogAccept(w: *Window, _: ui.Button) void {
    w.finishDialog(true);
}
fn dialogCancel(w: *Window, _: ui.Button) void {
    w.finishDialog(false);
}
fn findDone(context: ?*anyopaque, found: bool) callconv(.c) void {
    const w: *Window = @ptrCast(@alignCast(context orelse return));
    if (w.closed) return;
    if (w.find_message != null) ui.native.label(w.find_message).setText(if (found) "" else "No matches");
}
fn textChanged(w: *Window, field: ui.TextField) void {
    const id = ui.native.id(field);
    if (id == w.input) w.search() catch |e| report(e) else if (id == w.find_input) w.find(false);
}
pub fn textCommand(w: *Window, field: ui.TextField, key: ui.Command) bool {
    const id = ui.native.id(field);
    if (key == .cancel) {
        if (w.dialog != null) w.finishDialog(false) else if (id == w.input) w.cancelPalette() else w.dismissFind();
        return true;
    }
    if (id != w.input) {
        if (key == .submit) {
            if (w.dialog != null) w.finishDialog(true) else w.find(currentModifiers() & shift != 0);
            return true;
        }
        return false;
    }
    switch (key) {
        .submit => {
            w.activateResult(currentModifiers()) catch |e| report(e);
            return true;
        },
        .down, .up => {
            if (w.results.items.len > 0) {
                const count = w.results.items.len;
                w.selection = if (key == .down) (w.selection + 1) % count else (w.selection + count - 1) % count;
                if (w.palette_rows) |*rows| rows.select(w.selection);
                w.updatePaletteActions();
            }
            return true;
        },
        .complete => {
            if (w.selection < w.results.items.len) {
                if (w.results.items[w.selection].address) |address| {
                    field.complete(o.text(address));
                    w.search() catch |e| report(e);
                }
            }
            return true;
        },
        .cancel => unreachable,
    }
}

pub fn didStart(_: Id, _: o.Sel, web: Id, navigation: Id) callconv(.c) void {
    passkeys.cancel(web);
    if (forWeb(web)) |found| {
        found.tab.clearBlockedPopup();
        found.window.updateTabMetadata(found.tab);
        broder_web_zoom_discard(web);
        if (found.window.file_panel) |panel| if (panel.tab == found.tab) found.window.cancelFilePanel();
        if (found.window.dialog) |d| if (d.tab == found.tab) {
            found.window.finishDialog(false);
        };
        found.tab.app_link_dismissed = false;
        found.tab.clearPendingAppLink();
        if (found.tab.cell) |*cell| cell.setLoading(send(web, "isLoading", bool, .{}));
        found.tab.navigation_source = model.takeVisitSource(found.window.store.db, found.tab.id, found.tab.visit) catch |e| blk: {
            report(e);
            break :blk found.tab.visit;
        };
        o.release(found.tab.navigation);
        found.tab.navigation = o.retain(navigation);
        found.tab.navigation_pending = true;
        found.tab.navigation_recorded = false;
        found.tab.icon_generation += 1;
        o.release(found.tab.icon_candidates);
        found.tab.icon_candidates = null;
    }
}
fn responsePolicy(_: Id, _: o.Sel, web: Id, response: Id, handler: Id) callconv(.c) void {
    const can_show = send(response, "canShowMIMEType", bool, .{});
    const url = send(send(response, "response", Id, .{}), "URL", Id, .{});
    if (!can_show and send(url, "isFileURL", bool, .{})) {
        // A dropped local document must not turn into a second downloaded copy.
        broder_policy(handler, 0);
        if (send(response, "isForMainFrame", bool, .{})) {
            _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(
                "<!doctype html><meta name=viewport content='width=device-width'><title>Cannot preview this file</title>" ++
                    "<style>:root{color-scheme:light dark}body{font:16px system-ui;max-width:38em;margin:12vh auto;padding:24px}" ++
                    "h1{font-size:24px}p{line-height:1.6}</style><h1>Cannot preview this file</h1>" ++
                    "<p>This file format cannot be displayed in the browser. Open the original file in a compatible application.</p>",
            ), url });
        }
        return;
    }
    const resource = send(response, "response", Id, .{});
    const disposition = if (send(resource, "respondsToSelector:", bool, .{o.sel("valueForHTTPHeaderField:")})) o.text(send(resource, "valueForHTTPHeaderField:", Id, .{str("Content-Disposition")})) else "";
    var parts = std.mem.splitScalar(u8, disposition, ';');
    const attachment = std.ascii.eqlIgnoreCase(std.mem.trim(u8, parts.first(), " \t"), "attachment");
    broder_policy(handler, if (can_show and !attachment) 1 else 2);
}
fn managerForDownload(download: Id) ?*downloads.Manager {
    for (windows.items) |w| {
        if (!w.closed) if (w.session) |session| if (session.download_manager.contains(download)) return &session.download_manager;
    }
    if (download_manager) |*manager| if (manager.contains(download)) return manager;
    return null;
}
pub fn becameDownload(_: Id, _: o.Sel, web: Id, _: Id, download: Id) callconv(.c) void {
    // Route using the originating web view, never the focused window.
    const found = forWeb(web) orelse {
        downloads.discard(download);
        return;
    };
    const manager = found.window.downloadManager() orelse {
        downloads.discard(download);
        return;
    };
    manager.accept(download) catch |e| {
        downloads.discard(download);
        report(e);
        return;
    };
    perform(found.window, .downloads) catch |e| report(e);
    presentWindow(found.window.native);
}
fn contextMenuDownload(_: Id, _: o.Sel, web: Id, download: Id) callconv(.c) void {
    becameDownload(null, o.sel("_webView:contextMenuDidCreateDownload:"), web, null, download);
}
fn saveWebData(_: Id, _: o.Sel, web: Id, data: Id, filename: Id, _: Id, source: Id) callconv(.c) void {
    const found = forWeb(web) orelse return;
    const manager = found.window.downloadManager() orelse return;
    manager.saveData(source, filename, data) catch |e| {
        report(e);
        return;
    };
    perform(found.window, .downloads) catch |e| report(e);
    presentWindow(found.window.native);
}
extern "c" fn broder_destination(Id, Id) void;
fn downloadDestination(_: Id, _: o.Sel, download: Id, _: Id, name: Id, handler: Id) callconv(.c) void {
    if (managerForDownload(download)) |manager| manager.destination(download, name, handler) else broder_destination(handler, null);
}
pub fn downloadFinished(_: Id, _: o.Sel, download: Id) callconv(.c) void {
    if (managerForDownload(download)) |manager| manager.finish(download) catch |e| report(e);
}
fn downloadFailed(_: Id, _: o.Sel, download: Id, error_: Id, resume_data: Id) callconv(.c) void {
    if (managerForDownload(download)) |manager| manager.fail(download, error_, resume_data) catch |e| report(e);
}
fn refreshNative(kind: model.Kind) void {
    for (windows.items) |w| {
        if (w.closed) continue;
        if (w.selected()) |tab| if (tab.kind == kind) {
            const position = if (w.native_scroll) |scroll| scroll.position() else o.Point{};
            if (w.native_page != null) native_ui.remove(w.native_page);
            w.renderNative(kind) catch |e| report(e);
            if (w.native_scroll) |scroll| scroll.scrollTo(position);
        };
    }
}
var download_host: Id = null;
fn cancelDownload(w: *Window, sender: ui.Button) void {
    if (w.downloadManager()) |m| m.cancel(sender.identifier());
}
pub fn retryDownload(w: *Window, sender: ui.Button) void {
    const manager = w.downloadManager() orelse return;
    const host = if (w.session) |owner| blk: {
        if (owner.download_host == null) {
            const config = o.new("WKWebViewConfiguration");
            defer o.release(config);
            w.configureWeb(config);
            owner.download_host = send(send(o.cls("WKWebView"), "alloc", Id, .{}), "initWithFrame:configuration:", Id, .{ o.rect(0, 0, 1, 1), config });
        }
        break :blk owner.download_host;
    } else blk: {
        if (download_host == null) {
            const config = o.new("WKWebViewConfiguration");
            defer o.release(config);
            w.configureWeb(config);
            download_host = send(send(o.cls("WKWebView"), "alloc", Id, .{}), "initWithFrame:configuration:", Id, .{ o.rect(0, 0, 1, 1), config });
        }
        break :blk download_host;
    };
    manager.retry(sender.identifier(), host) catch |e| report(e);
}
fn removeDownload(w: *Window, sender: ui.Button) void {
    w.store.db.execute("DELETE FROM downloads WHERE id=? AND status!='downloading'", &.{value(str(sender.identifier()))}) catch |e| report(e);
    downloadsChanged();
}
fn clearDownloads(w: *Window, _: ui.Button) void {
    w.store.db.exec("DELETE FROM downloads WHERE status!='downloading'") catch |e| report(e);
    downloadsChanged();
}
fn downloadFolder(w: *Window, _: ui.Button) void {
    if (w.downloadManager()) |m| {
        _ = send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "openURL:", bool, .{m.directory()});
    }
}
fn openDownload(w: *Window, sender: ui.Button) void {
    const db = w.store.db;
    const target = db.string("SELECT destination FROM downloads WHERE id=? AND status='completed'", &.{value(str(sender.identifier()))}) catch return;
    if (target != null) {
        _ = send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "openURL:", bool, .{a.url(o.text(target))});
    }
}
fn revealDownload(w: *Window, sender: ui.Button) void {
    const db = w.store.db;
    const target = db.string("SELECT destination FROM downloads WHERE id=?", &.{value(str(sender.identifier()))}) catch return;
    if (target != null) send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "activateFileViewerSelectingURLs:", void, .{send(o.cls("NSArray"), "arrayWithObject:", Id, .{a.url(o.text(target))})});
}
pub fn downloadBytes(received: i64, total: i64) Id {
    const received_text = send(o.cls("NSByteCountFormatter"), "stringFromByteCount:countStyle:", Id, .{ @as(i64, @max(0, received)), @as(isize, 0) });
    if (total <= 0) return received_text;
    const total_text = send(o.cls("NSByteCountFormatter"), "stringFromByteCount:countStyle:", Id, .{ total, @as(isize, 0) });
    var buffer: [256]u8 = undefined;
    return str(std.fmt.bufPrint(&buffer, "{s} of {s}", .{ o.text(received_text), o.text(total_text) }) catch "Downloading…");
}
pub fn downloadsProgressChanged() void {
    for (windows.items) |w| {
        if (w.closed or w.native_page == null) continue;
        if (w.selected()) |tab| if (tab.kind == .downloads) w.updateDownloadProgress() catch |e| report(e);
    }
}
pub fn downloadsChanged() void {
    refreshNative(.downloads);
}
pub fn blockerChanged() void {
    if (blocker) |*b| for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| if (tab.kind == .web and tab.web != null) {
            b.apply(send(send(tab.web, "configuration", Id, .{}), "userContentController", Id, .{}));
        };
    };
    notifyInternal(.settings, null);
}
// macOS 27 provides the public geolocation permission delegate. The location
// provider bridge remains separate and is still required for WebKit delivery.
fn locationRequest(_: Id, _: o.Sel, web: Id, origin: Id, frame: Id, handler: Id) callconv(.c) void {
    const requester = if (frame != null) send(frame, "securityOrigin", Id, .{}) else origin;
    requestPermission(web, requester, &.{.location}, "Allow this website to use your location? You can change this in Settings.", handler);
}
fn mediaRequest(_: Id, _: o.Sel, web: Id, origin: Id, _: Id, kind: usize, handler: Id) callconv(.c) void {
    const kinds: []const policies.Kind = switch (kind) {
        0 => &.{.camera},
        1 => &.{.microphone},
        2 => &.{ .camera, .microphone },
        else => {
            broder_permission(handler, 2);
            return;
        },
    };
    requestPermission(web, origin, kinds, if (kind == 0) "Allow this website to use your camera? You can change this in Settings." else if (kind == 1) "Allow this website to use your microphone? You can change this in Settings." else "Allow this website to use your camera and microphone? You can change this in Settings.", handler);
}
fn permissionValue(decision: policies.Decision) isize {
    return switch (decision) {
        .ask => 0,
        .allow => 1,
        .block => 2,
    };
}
fn queryPermission(_: Id, _: o.Sel, web: Id, name: Id, origin: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_permission(handler, 2);
        return;
    };
    // Leave notifications and permission types Broder does not manage to WebKit.
    const kind = policies.permissionKind(o.text(name)) orelse {
        broder_permission(handler, 0);
        return;
    };
    const decision = policies.queryDecision(found.window.store.db, &.{kind}, policies.originURL(origin)) catch .block;
    broder_permission(handler, permissionValue(decision));
}
fn requestPermission(web: Id, origin: Id, kinds: []const policies.Kind, message: []const u8, handler: Id) void {
    const found = forWeb(web) orelse {
        broder_permission(handler, 2);
        return;
    };
    const url = policies.originURL(origin);
    const decision = policies.requestDecision(found.window.store.db, kinds, url) catch {
        broder_permission(handler, 2);
        return;
    };
    notifyInternal(.settings, found.window.store.db);
    if (decision != .ask) {
        broder_permission(handler, permissionValue(decision));
        return;
    }
    if (found.window.selected() != found.tab) {
        broder_permission(handler, 2);
        return;
    }
    found.window.showDialog(found.tab, str(message), null, handler, a.origin(url), .permission);
    found.window.dialog.?.permission_kinds = kinds;
}
fn savePermission(w: *Window, d: Dialog, decision: policies.Decision) void {
    var changed = false;
    for (d.permission_kinds) |kind| {
        const old = policies.get(w.store.db, kind, o.text(d.origin)) catch .block;
        if (old == .ask) {
            policies.set(w.store.db, kind, o.text(d.origin), decision) catch |e| {
                report(e);
                continue;
            };
            changed = true;
        }
    }
    if (changed) notifyInternal(.settings, w.store.db);
}
fn permissionBlock(w: *Window, _: ui.Button) void {
    if (w.dialog) |d| {
        savePermission(w, d, .block);
        w.finishDialog(false);
    }
}
fn defaultBrowserChanged(error_message: Id) callconv(.c) void {
    o.release(default_browser_error);
    default_browser_error = o.retain(error_message);
    notifyInternal(.settings, null);
}
fn openProfile() !void {
    const path = profileDirectory();
    if (!send(send(o.cls("NSWorkspace"), "sharedWorkspace", Id, .{}), "openURL:", bool, .{send(o.cls("NSURL"), "fileURLWithPath:", Id, .{path})})) return error.NotAvailable;
}
fn commitVisit(w: *Window, tab: *Tab) !void {
    const url = send(tab.web, "URL", Id, .{});
    const title = send(tab.web, "title", Id, .{});
    // An agent chat commits under a provisional address, which stops working when Broder quits.
    const visit = if (agent.owns(url)) null else try model.recordVisit(w.store.db, url, o.text(title), model.now(), &.{}, tab.id, tab.navigation_source);
    tab.visit = visit;
    if (visit != null) notifyInternal(.history, w.store.db);
    tab.navigation_pending = false;
    tab.navigation_recorded = true;
    reconcileActivity(.navigation, false);
    try updateMetadata(w, tab);
}
fn didCommit(_: Id, _: o.Sel, web: Id, navigation: Id) callconv(.c) void {
    const found = forWeb(web) orelse return;
    if (found.tab.navigation_recorded or navigation != found.tab.navigation) return;
    commitVisit(found.window, found.tab) catch |e| report(e);
}
pub fn didFailNavigation(_: Id, _: o.Sel, web: Id, navigation: Id, failure: Id) callconv(.c) void {
    const found = forWeb(web) orelse return;
    if (navigation != found.tab.navigation) return;
    if (found.tab.kind == .web and web_host.showFailure(web, failure)) return;
    found.tab.navigation_pending = false;
    found.tab.navigation_source = null;
    updateMetadata(found.window, found.tab) catch |e| report(e);
}
// WebKit's native same-document callback distinguishes push/pop from replace.
// No injected page scripts or URL-based guessing is needed.
fn sameDocument(_: Id, _: o.Sel, web: Id, _: Id, kind: isize) callconv(.c) void {
    const found = forWeb(web) orelse return;
    const tab = found.tab;
    const db = found.window.store.db;
    // replaceState keeps this visit; the normal metadata transaction updates URL/title.
    if (kind == 2) return; // _WKSameDocumentNavigationTypeSessionStateReplace
    tab.navigation_source = model.takeVisitSource(db, tab.id, tab.visit) catch |e| {
        report(e);
        return;
    };
    commitVisit(found.window, tab) catch |e| report(e);
}
pub fn didFinish(_: Id, _: o.Sel, web: Id, navigation: Id) callconv(.c) void {
    const found = forWeb(web) orelse return;
    const tab = found.tab;
    const w = found.window;
    if (navigation != tab.navigation) return;
    if (!tab.navigation_recorded) commitVisit(w, tab) catch |e| report(e);
    updateMetadata(w, tab) catch |e| report(e);
    requestFavicon(tab);
    w.updateTabMetadata(tab);
}
const IconLookup = struct { tab_id: Id, generation: u64 };
pub fn requestFavicon(tab: *Tab) void {
    tab.icon_generation += 1;
    o.release(tab.icon_candidates);
    tab.icon_candidates = null;
    const context = alloc.create(IconLookup) catch return;
    context.* = .{ .tab_id = o.retain(tab.id), .generation = tab.icon_generation };
    broder_evaluate(tab.web, str("Array.from(document.querySelectorAll('link[rel~=\"icon\"],link[rel=\"apple-touch-icon\"]')).slice(0,4).map(link=>link.href)"), context, iconAddresses);
}
fn iconAddresses(raw: ?*anyopaque, result: Id, _: Id) callconv(.c) void {
    const context: *IconLookup = @ptrCast(@alignCast(raw.?));
    defer {
        o.release(context.tab_id);
        alloc.destroy(context);
    }
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| {
            if (!eq(tab.id, context.tab_id) or tab.icon_generation != context.generation) continue;
            const candidates = o.new("NSMutableArray");
            if (send(result, "isKindOfClass:", bool, .{o.cls("NSArray")})) {
                for (0..@min(4, send(result, "count", usize, .{}))) |i| {
                    const item = send(result, "objectAtIndex:", Id, .{i});
                    if (send(item, "isKindOfClass:", bool, .{o.cls("NSString")})) send(candidates, "addObject:", void, .{item});
                }
            }
            if (a.origin(a.url(o.text(tab.url)))) |origin| {
                const fallback = send(origin, "stringByAppendingString:", Id, .{str("/favicon.ico")});
                if (!send(candidates, "containsObject:", bool, .{fallback})) send(candidates, "addObject:", void, .{fallback});
            }
            o.release(tab.icon_candidates);
            tab.icon_candidates = candidates;
            tab.icon_candidate = 0;
            advanceIcon(w, tab);
            return;
        }
    }
}
fn advanceIcon(w: *Window, tab: *Tab) void {
    const count = send(tab.icon_candidates, "count", usize, .{});
    while (tab.icon_candidate < count) {
        const candidate = send(tab.icon_candidates, "objectAtIndex:", Id, .{tab.icon_candidate});
        switch (w.iconCache().get(a.url(o.text(candidate)), model.now())) {
            .pending => return,
            .ready => |image| {
                tab.icon_candidate += 1;
                if (image != null) {
                    o.release(tab.favicon);
                    tab.favicon = o.retain(image);
                    w.iconCache().rememberPage(a.url(o.text(tab.url)), a.url(o.text(candidate)));
                    tab.icon_candidate = count;
                    w.updateTabMetadata(tab);
                    return;
                }
            },
        }
    }
}
fn iconsChanged() void {
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| advanceIcon(w, tab);
    }
}
pub fn updateMetadata(w: *Window, tab: *Tab) !void {
    const url = send(tab.web, "URL", Id, .{});
    const title = send(tab.web, "title", Id, .{});
    if (url == null) return;
    const text = str(a.absolute(url));
    const url_changed = !eq(tab.url, text);
    const was_empty = o.text(tab.url).len == 0;
    const title_changed = o.text(title).len > 0 and !eq(tab.title, title);
    if (!url_changed and !title_changed) return;
    const next_title = if (title_changed) title else tab.title;
    // URL KVO can arrive before didStart marks a new load pending. Only the
    // committed document may update an existing visit during that interval.
    const update_visit = !tab.navigation_pending and eq(url, send(tab.web, "_committedURL", Id, .{}));
    // Commit tab and history together before updating the cached state. A failed
    // write must remain eligible for the next callback, even if values repeat.
    const db = w.store.db;
    try db.exec("BEGIN IMMEDIATE");
    errdefer db.exec("ROLLBACK") catch {};
    try db.execute("UPDATE tabs SET url=?,title=? WHERE id=?", &.{ value(text), value(next_title), value(tab.id) });
    if (update_visit) if (tab.visit) |id| {
        try db.execute("UPDATE visits SET title=? WHERE id=? AND title IS NOT ?", &.{ value(next_title), .{ .integer = id }, value(next_title) });
        if (url_changed) try db.execute("UPDATE visits SET url=? WHERE id=? AND url IS NOT ?", &.{ value(text), .{ .integer = id }, value(text) });
    };
    try db.exec("COMMIT");
    if (update_visit and tab.visit != null) notifyInternal(.history, db);
    if (url_changed) {
        tab.icon_generation += 1;
        o.release(tab.icon_candidates);
        tab.icon_candidates = null;
        w.navigationIcon(tab, url);
    }
    // A chat page that gives way to another page, even another chat, is over;
    // one that renames itself to its thread is not, which the realm can tell.
    if (url_changed) agent.left(o.text(tab.url), o.text(text));
    o.release(tab.url);
    tab.url = o.retain(text);
    if (title_changed) {
        o.release(tab.title);
        tab.title = o.retain(title);
    }
    w.updateTabMetadata(tab);
    // WebKit-created pages can begin navigating without going through load().
    if (was_empty and url_changed) {
        if (tab == w.selected()) {
            if (w.palette_embedded) w.dismissPalette();
            native_ui.remove(w.native_page);
            w.native_page = null;
            w.layout();
        }
        try w.attach();
    }
}
fn webChanged(_: ?*anyopaque, web: Id, changes: c_uint) callconv(.c) void {
    std.debug.assert(send(o.cls("NSThread"), "isMainThread", bool, .{}));
    // Resolve ownership at delivery time: a live WebView can move to a child
    // window, and a replaced/closed WebView must never update its old tab.
    const found = forWeb(web) orelse return;
    if (found.tab.kind == .web and changes & 1 != 0) {
        updateMetadata(found.window, found.tab) catch |e| report(e);
    }
    // Audio-only notifications update the cell without writing visit metadata.
    // Loading also changes on cancellation and failed provisional navigation.
    if (changes & (1 | 4) != 0) found.window.updateTabMetadata(found.tab);
    if (changes & 2 != 0 and !webFullscreen(web)) found.window.attach() catch |e| report(e);
    if (found.tab.kind == .web) {
        syncExtensions();
        found.window.layout();
    }
}
fn websiteURL(url: Id) bool {
    const scheme = o.text(send(url, "scheme", Id, .{}));
    inline for (.{ "https", "http", "file", "about", "data", "blob" }) |allowed| {
        if (std.ascii.eqlIgnoreCase(scheme, allowed)) return true;
    }
    return false;
}
fn userInitiated(action: Id) bool {
    return send(action, "respondsToSelector:", bool, .{o.sel("_isUserInitiated")}) and send(action, "_isUserInitiated", bool, .{});
}
fn openExternalNavigation(w: *Window, tab: *Tab, action: Id, url: Id) void {
    const scheme_name = send(send(url, "scheme", Id, .{}), "lowercaseString", Id, .{});
    const scheme = o.text(scheme_name);
    if (tab.kind != .web or scheme.len == 0 or std.mem.eql(u8, scheme, "broder") or std.mem.eql(u8, scheme, "webkit-extension")) return;
    const frame = send(action, "targetFrame", Id, .{});
    const gesture = userInitiated(action);
    // Download buttons often launch handlers such as magnet: through a hidden
    // iframe. Only a user gesture lets a frame open an app, never an embedded ad.
    if ((frame != null and !send(frame, "isMainFrame", bool, .{}) and !gesture) or send(action, "shouldPerformDownload", bool, .{})) return;
    if (tab.app_link_dismissed and !gesture) return;
    // A page cannot swap the link behind a prompt the user is about to answer.
    if (w.dialog) |d| if (d.tab == tab) return;
    const apps = app_links.handlers(url);
    const source = send(action, "sourceFrame", Id, .{});
    const origin = if (source != null) a.origin(policies.originURL(send(source, "securityOrigin", Id, .{}))) else null;
    const remembered = app_links.remembered(w.store.db, if (origin != null) o.text(origin) else null, scheme, apps) catch |e| blk: {
        report(e);
        break :blk app_links.Remembered{};
    };
    if (remembered.forgotten) notifyInternal(.settings, w.store.db);
    if (send(apps, "count", usize, .{}) == 0) {
        var buffer: [256]u8 = undefined;
        // Pages probe for installed apps; only explain a link the user chose.
        if (gesture and w.selected() == tab) w.showNotice(tab, "Can\u{2019}t Open Link", std.fmt.bufPrint(&buffer, "No app on this Mac can open {s}: links.", .{scheme}) catch "No app on this Mac can open this link.");
        return;
    }
    if (remembered.app != null or app_links.trusted(scheme)) {
        openApp(tab, url, remembered.app orelse send(apps, "objectAtIndex:", Id, .{@as(usize, 0)}));
        return;
    }
    if (w.selected() != tab) {
        tab.clearPendingAppLink();
        tab.pending_app_link = .{ .url = o.retain(url), .scheme = o.retain(scheme_name), .origin = o.retain(origin) };
        return;
    }
    w.showAppLink(tab, url, scheme, origin, apps);
}
fn appLinkPicked(w: *Window, _: ui.Picker) void {
    w.updateAppLink();
}
fn acceptAppLink(w: *Window, tab: *Tab, link: AppLink, origin: Id) void {
    const app = link.app();
    const chosen_default = if (link.picker) |picker| (picker.selection() orelse 0) == 0 else true;
    if (link.always) |box| if (box.checked() and origin != null) {
        // Following the default lets a later change of default app apply here too.
        const bundle = if (chosen_default) null else app_links.identifier(app);
        if (chosen_default or bundle != null) {
            app_links.remember(w.store.db, o.text(origin), o.text(link.scheme), if (bundle != null) o.text(bundle) else null) catch |e| report(e);
            notifyInternal(.settings, w.store.db);
        }
    };
    if (link.make_default) |box| if (box.checked()) app_links.setDefault(app, link.scheme);
    openApp(tab, link.url, app);
}
fn openApp(tab: *Tab, url: Id, app: Id) void {
    // The tab can close before the app launches; resolve it again on failure.
    const context = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &[_]Id{ tab.id, app_links.name(app) }, @as(usize, 2) });
    app_links.open(url, app, o.retain(context), appOpened);
}
fn appOpened(context: ?*anyopaque, failure: Id) callconv(.c) void {
    const details: Id = @ptrCast(context);
    defer o.release(details);
    if (failure == null) return;
    const tab_id = send(details, "objectAtIndex:", Id, .{@as(usize, 0)});
    for (windows.items) |w| if (!w.closed) for (w.tabs.items) |tab| if (eq(tab.id, tab_id)) {
        if (w.selected() != tab or w.dialog != null) return;
        var title: [256]u8 = undefined;
        w.showNotice(tab, std.fmt.bufPrint(&title, "Couldn\u{2019}t Open {s}", .{o.text(send(details, "objectAtIndex:", Id, .{@as(usize, 1)}))}) catch "Couldn\u{2019}t Open App", o.text(failure));
        return;
    };
}
fn decidePolicy(_: Id, _: o.Sel, web: Id, action: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_policy(handler, 0);
        return;
    };
    const url = send(send(action, "request", Id, .{}), "URL", Id, .{});
    const scheme = o.text(send(url, "scheme", Id, .{}));
    if (std.ascii.eqlIgnoreCase(scheme, "broder")) {
        broder_policy(handler, 0);
        return;
    }
    if (std.ascii.eqlIgnoreCase(scheme, "webkit-extension")) {
        const frame = send(action, "targetFrame", Id, .{});
        const allowed = found.window.mode == .regular and extension_manager != null and frame != null and
            !send(frame, "isMainFrame", bool, .{}) and broder_extensions_allows_subframe(extension_manager, web, url);
        broder_policy(handler, if (allowed) 3 else 0);
        return;
    }
    if (!websiteURL(url)) {
        // Resolve app callbacks for links, script navigation and HTTP redirects
        // alike. Cancel WebKit's load before handing off the original URL.
        _ = o.retain(url);
        defer o.release(url);
        broder_policy(handler, 0);
        openExternalNavigation(found.window, found.tab, action, url);
        return;
    }
    const flags = send(action, "modifierFlags", usize, .{});
    const type_ = send(action, "navigationType", isize, .{});
    if (type_ == 0 and flags & command != 0) {
        if (flags & option != 0) {
            _ = found.window.childWindowFrom(url, true, found.tab.visit) catch |e| {
                report(e);
            };
        } else if (!found.window.popup) {
            _ = found.window.addLinkTab(found.tab.id, url, flags & shift != 0) catch |e| {
                report(e);
            };
            found.window.sync() catch |e| report(e);
        }
        broder_policy(handler, 0);
        return;
    }
    broder_policy(handler, if (send(action, "shouldPerformDownload", bool, .{})) 2 else 3);
}
pub fn createWeb(_: Id, _: o.Sel, web: Id, configuration: Id, action: Id, features: Id) callconv(.c) Id {
    const requested = send(send(action, "request", Id, .{}), "URL", Id, .{});
    const found = forWeb(web) orelse return null;
    if (action != null and !userInitiated(action)) {
        // WebKit's automatic-window preference is enabled only to observe these
        // requests. Block here before external handoff or any UI allocation.
        const previous_notice = if (found.tab.blocked_popup) |popup| popup.notice_until else null;
        found.tab.clearBlockedPopup();
        if (requested != null and websiteURL(requested)) {
            found.tab.blocked_popup = .{ .configuration = o.retain(configuration), .request = o.retain(send(action, "request", Id, .{})), .features = o.retain(features), .notice_until = previous_notice orelse model.now() + 4 };
            // Repeated requests replace the pending request without queuing a
            // timer for every blocked window or extending the notice forever.
            if (previous_notice == null) send(delegate, "performSelector:withObject:afterDelay:", void, .{ o.sel("popupNoticeExpired:"), web, @as(f64, 4) });
        }
        found.window.updateTabMetadata(found.tab);
        return null;
    }
    if (requested != null and a.absolute(requested).len != 0 and !websiteURL(requested)) {
        // New-window requests can reach the UI delegate before navigation
        // policy. Hand off app URLs here without allocating an empty tab.
        openExternalNavigation(found.window, found.tab, action, requested);
        return null;
    }
    return createRequestedWeb(found.window, found.tab, configuration, requested, features) catch |e| {
        report(e);
        return null;
    };
}
fn popupNoticeExpired(_: Id, _: o.Sel, web: Id) callconv(.c) void {
    if (forWeb(web)) |found| found.window.updateTabMetadata(found.tab);
}
fn createRequestedWeb(source: *Window, opener: *Tab, configuration: Id, requested: Id, features: Id) !Id {
    const popup = window_features.wantsPopup(features);
    // Ordinary links from a popup get a normal browser window. Never turn an
    // OAuth dialog into an invisible multi-tab container.
    const separate = popup or source.popup;
    const destination = if (separate) try makeWindowConfigured(null, null, false, source.mode, source, .{ .popup = popup, .features = features, .present = false }) else source;
    errdefer if (separate) {
        closeWindow(destination);
        send(destination.native, "close", void, .{});
    };
    const id = if (separate) try destination.store.add(.web, null, true) else try destination.addLinkTab(opener.id, null, false);
    errdefer {
        destination.store.db.execute("DELETE FROM tabs WHERE id=?", &.{value(id)}) catch {};
        if (!separate) destination.sync() catch {};
    }
    try model.setVisitSource(destination.store.db, id, opener.visit);
    // Construct the related WebView before sync can show the empty-tab palette.
    // WebKit's supplied configuration preserves window.opener, named targets,
    // sessionStorage and POST bodies; WebKit performs navigation after return.
    try destination.syncTabs();
    for (destination.tabs.items) |tab| if (eq(tab.id, id)) {
        destination.createWebView(tab, configuration);
        // WebKit starts this request after the delegate returns. Use its known
        // destination now so target=_blank tabs never begin with a cached globe.
        if (requested != null) destination.navigationIcon(tab, requested);
        try destination.sync();
        if (separate) presentWindow(destination.native);
        return tab.web;
    };
    return error.MissingCreatedTab;
}
fn webClosed(_: Id, _: o.Sel, web: Id) callconv(.c) void {
    const found = forWeb(web) orelse return;
    const w = found.window;
    if (w.tabs.items.len == 1) {
        send(w.native, "performClose:", void, .{@as(Id, null)});
        return;
    }
    w.store.close(found.tab.id) catch |e| {
        report(e);
        return;
    };
    w.sync() catch |e| report(e);
}
fn alert(_: Id, _: o.Sel, web: Id, message: Id, _: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_alert_done(handler);
        return;
    };
    found.window.showDialog(found.tab, message, null, handler, null, .alert);
}
fn confirm(_: Id, _: o.Sel, web: Id, message: Id, _: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_confirm_done(handler, false);
        return;
    };
    found.window.showDialog(found.tab, message, null, handler, null, .confirm);
}
fn prompt(_: Id, _: o.Sel, web: Id, message: Id, default_text: Id, _: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_prompt_done(handler, null);
        return;
    };
    found.window.showDialog(found.tab, message, default_text, handler, null, .prompt);
}
fn openPanel(_: Id, _: o.Sel, web: Id, parameters: Id, _: Id, handler: Id) callconv(.c) void {
    const found = forWeb(web) orelse {
        broder_open_panel_done(handler, null);
        return;
    };
    const w = found.window;
    if (w.selected() != found.tab or w.overlay != null) {
        broder_open_panel_done(handler, null);
        return;
    }
    w.cancelFilePanel();
    const panel = send(o.cls("NSOpenPanel"), "openPanel", Id, .{});
    const directories = send(parameters, "allowsDirectories", bool, .{});
    send(panel, "setCanChooseFiles:", void, .{!directories});
    send(panel, "setCanChooseDirectories:", void, .{directories});
    send(panel, "setAllowsMultipleSelection:", void, .{send(parameters, "allowsMultipleSelection", bool, .{})});
    send(panel, "setCanCreateDirectories:", void, .{false});
    send(panel, "setTreatsFilePackagesAsDirectories:", void, .{directories});
    file_types.configure(panel, parameters, directories);
    const session = broder_open_panel_create(panel, handler, w, filePanelFinished);
    w.file_panel = .{ .tab = found.tab, .session = session };
    broder_open_panel_begin(session, w.native);
}
fn filePanelFinished(context: ?*anyopaque, session: Id) callconv(.c) void {
    const w: *Window = @ptrCast(@alignCast(context.?));
    if (w.file_panel) |panel| if (panel.session == session) {
        w.file_panel = null;
        o.release(session);
    };
}
fn attachmentExpired(_: Id, _: o.Sel, timer: Id) callconv(.c) void {
    const w = forNative(send(timer, "userInfo", Id, .{})) orelse return;
    if (w.attachment_timer != timer) return;
    w.cancelAttachmentExpiry();
    w.attach() catch |e| report(e);
}
pub fn activityClock() activity.Clock {
    return .{ .wall = model.now(), .monotonic = send(send(o.cls("NSProcessInfo"), "processInfo", Id, .{}), "systemUptime", f64, .{}) };
}
fn activityTarget(w: *Window) ?activity.Target {
    if (w.closed) return null;
    const tab = w.selected() orelse return null;
    return .{ .db = w.store.db, .visit = tab.visit orelse return null, .window = @intFromPtr(w) };
}
fn foregroundActivity() ?activity.Target {
    if (terminating or activity_suspended != 0 or !send(application, "isActive", bool, .{})) return null;
    // active() deliberately falls back to another window for commands; attention
    // must never use that fallback when an inspector/panel/another app has focus.
    const native = send(application, "keyWindow", Id, .{});
    const w = forNative(native) orelse fullscreen: {
        for (windows.items) |candidate| {
            if (candidate.closed) continue;
            if (candidate.selected()) |tab| if (webFullscreen(tab.web) and send(tab.web, "window", Id, .{}) == native) break :fullscreen candidate;
        }
        return null;
    };
    if (!send(native, "isVisible", bool, .{}) or send(native, "isMiniaturized", bool, .{})) return null;
    if (send(native, "occlusionState", usize, .{}) & 2 == 0) return null;
    return activityTarget(w);
}
fn reconcileActivity(reason: activity.Reason, input: bool) void {
    if (activity_tracker) |*tracker| tracker.update(foregroundActivity(), reason, activityClock(), input and activity_suspended == 0) catch |e| report(e);
}
fn endTabActivity(w: *Window, tab: *Tab, reason: activity.Reason) void {
    if (activity_tracker) |*tracker| if (tracker.active) |target| {
        if (target.db.handle == w.store.db.handle and target.visit == tab.visit) {
            tracker.expire(activityClock()) catch |e| report(e);
            tracker.transition(null, reason, activityClock()) catch |e| report(e);
            // A closing private profile is about to release its connection.
            tracker.active = null;
        }
    };
}
const NativeActivity = enum(c_uint) { state, input, activated, deactivated, sleep, wake, screens_sleep, screens_wake, session_out, session_in };
pub fn activityChanged(code: c_uint) callconv(.c) void {
    const event: NativeActivity = @fromBackingInt(@intCast(code));
    switch (event) {
        .sleep, .screens_sleep, .session_out => {
            activity_needs_input = true;
            activity_suspended |= @as(u8, 1) << @as(u3, if (event == .sleep) 0 else if (event == .screens_sleep) 1 else 2);
            if (activity_tracker) |*tracker| tracker.pause(if (event == .session_out) .session_inactive else .sleep, activityClock()) catch |e| report(e);
        },
        .wake, .screens_wake, .session_in => {
            activity_suspended &= ~(@as(u8, 1) << @as(u3, if (event == .wake) 0 else if (event == .screens_wake) 1 else 2));
            reconcileActivity(.window_switch, false);
        },
        .deactivated => {
            if (activity_tracker) |*tracker| tracker.update(null, .app_background, activityClock(), false) catch |e| report(e);
        },
        .activated => reconcileActivity(.window_switch, !activity_needs_input),
        .input => {
            if (activity_suspended == 0) activity_needs_input = false;
            reconcileActivity(.window_switch, true);
        },
        .state => reconcileActivity(if (send(application, "isActive", bool, .{})) .window_switch else .app_background, false),
    }
}
pub fn startActivity() void {
    if (activity_tracker != null) return;
    activity_session = o.retain(model.uuid());
    activity_tracker = .{ .session = o.text(activity_session), .last_input = activityClock() };
    activity_observer = broder_activity_start(activityChanged);
}
pub fn stopActivity() void {
    broder_activity_stop(activity_observer);
    activity_observer = null;
    activity_tracker = null;
    activity_suspended = 0;
    activity_needs_input = false;
    o.release(activity_session);
    activity_session = null;
}
fn extensionFocusChanged(_: Id, _: o.Sel, _: Id) callconv(.c) void {
    syncExtensions();
}
fn activated(_: Id, _: o.Sel, notification: Id) callconv(.c) void {
    syncExtensions();
    const w = forNative(send(notification, "object", Id, .{})) orelse return;
    w.attach() catch |e| report(e);
}
fn resized(_: Id, _: o.Sel, notification: Id) callconv(.c) void {
    const w = forNative(send(notification, "object", Id, .{})) orelse return;
    w.layout();
    w.revealSelectedTab();
    w.store.db.execute("UPDATE windows SET frame=? WHERE id=?", &.{ value(NSStringFromRect(send(w.native, "frame", o.Rect, .{}))), value(w.store.window) }) catch |e| report(e);
}
fn closing(_: Id, _: o.Sel, notification: Id) callconv(.c) void {
    const w = forNative(send(notification, "object", Id, .{})) orelse return;
    closeWindow(w);
}
pub fn closeWindow(w: *Window) void {
    if (w.closed) return;
    w.cancelFilePanel();
    w.cancelAttachmentExpiry();
    if (w.dialog != null) w.finishDialog(false);
    w.dismissPalette();
    w.dismissFind();
    send(w.native, "endEditingFor:", void, .{@as(Id, null)});
    if (w.mode == .private) {
        const editor = send(w.native, "fieldEditor:forObject:", Id, .{ false, @as(Id, null) });
        send(editor, "setString:", void, .{str("")});
    }
    w.ui_scope.cancel();
    if (w.palette_rows) |*rows| rows.deinit();
    w.palette_rows = null;
    for (w.tabs.items) |tab| endTabActivity(w, tab, if (terminating) .quit else .close);
    w.closed = true;
    syncExtensions();
    for (w.tabs.items) |tab| tab.deinit();
    w.tabs.clearRetainingCapacity();
    if (w.popup_header) |*header| header.root.remove();
    w.popup_header = null;
    if (!terminating) {
        const saved = w.store.snapshotWindow() catch |e| blk: {
            report(e);
            break :blk false;
        };
        if (!saved) w.store.db.execute("DELETE FROM windows WHERE id=?", &.{value(w.store.window)}) catch |e| report(e);
    } else if (w.mode == .private) w.store.db.execute("DELETE FROM windows WHERE id=?", &.{value(w.store.window)}) catch |e| report(e);
    native_ui.clear(w.content);
    w.native_page = null;
    w.clearDownloadProgress();
    w.download_progress.deinit(alloc);
    w.releaseStorage();
}
fn shouldTerminate(_: Id, _: o.Sel, _: Id) callconv(.c) usize {
    if (activity_tracker) |*tracker| tracker.pause(.quit, activityClock()) catch |e| report(e);
    stopActivity();
    terminating = true;
    stopExtensions();
    agent.stop();
    return 1;
}
fn reopened(_: Id, _: o.Sel, _: Id, _: bool) callconv(.c) bool {
    if (active() == null) {
        _ = makeWindow(null, null) catch |e| {
            report(e);
        };
    }
    if (active()) |w| presentWindow(w.native);
    return true;
}
fn openURLs(_: Id, _: o.Sel, _: Id, urls: Id) callconv(.c) void {
    for (0..send(urls, "count", usize, .{})) |i| {
        const url = a.loopback(send(urls, "objectAtIndex:", Id, .{i}));
        pending_urls.append(alloc, url) catch |e| {
            report(e);
            continue;
        };
        _ = o.retain(url);
    }
    if (ready) deliverURLs() catch |e| report(e);
}
pub fn deliverURLs() !void {
    if (pending_urls.items.len == 0) return;
    const source = active() orelse try makeWindow(null, null);
    // OS-delivered URLs are external opens, not tab commands from the popup.
    const w = if (source.popup) try source.childWindow(null, false) else source;
    while (pending_urls.items.len > 0) {
        _ = try w.store.add(.web, pending_urls.items[0], true);
        o.release(pending_urls.orderedRemove(0));
    }
    w.dismissPalette();
    try w.sync();
    presentWindow(w.native);
}
fn profileDirectory() Id {
    return if (getenv("BRODER_PROFILE_DIRECTORY")) |path| str(std.mem.span(path)) else send(str("~/Library/Application Support/Broder"), "stringByExpandingTildeInPath", Id, .{});
}
fn started(_: Id, _: o.Sel, _: Id) callconv(.c) void {
    start() catch |e| report(e);
}
fn start() !void {
    const directory = profileDirectory();
    const manager = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    var error_: Id = null;
    const permissions = send(o.cls("NSNumber"), "numberWithUnsignedLongLong:", Id, .{@as(u64, 0o700)});
    const attributes = send(o.cls("NSDictionary"), "dictionaryWithObject:forKey:", Id, .{ permissions, str("NSFilePosixPermissions") });
    if (!send(manager, "createDirectoryAtPath:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, attributes, &error_ })) return error.ProfileDirectory;
    const path = send(directory, "stringByAppendingPathComponent:", Id, .{str("Broder.sqlite")});
    const z = std.mem.span(send(path, "UTF8String", [*:0]const u8, .{}));
    database = try sql.Database.open(z);
    loadLook();
    startAgent();
    const profile_url = send(o.cls("NSURL"), "fileURLWithPath:isDirectory:", Id, .{ directory, true });
    extension_manager = broder_extensions_create(profile_url, send(o.cls("WKWebsiteDataStore"), "defaultDataStore", Id, .{}), extensionsChanged, extensionNavigate);
    if (extension_manager == null) return error.ExtensionRuntimeUnavailable;
    startActivity();
    installMenu();
    const db = database.?;
    blocker = .{ .db = db, .changed = blockerChanged };
    try blocker.?.restore();
    download_manager = .{ .db = db, .delegate = delegate, .changed = downloadsChanged, .progress_changed = downloadsProgressChanged };
    try download_manager.?.restore();
    const rows = try db.query("SELECT id FROM windows ORDER BY position", &.{});
    defer rows.deinit();
    while (try rows.next()) {
        _ = try makeWindow(str(rows.text(0)), null);
    }
    if (windows.items.len == 0) {
        _ = try makeWindow(null, null);
    }
    const active_id = try db.setting("active_window");
    for (windows.items) |w| if (eq(w.store.window, active_id)) {
        presentWindow(w.native);
    };
    const arguments = send(send(o.cls("NSProcessInfo"), "processInfo", Id, .{}), "arguments", Id, .{});
    for (1..send(arguments, "count", usize, .{})) |i| {
        const text = o.text(send(arguments, "objectAtIndex:", Id, .{i}));
        if (std.mem.startsWith(u8, text, "-")) continue;
        if (omnibox.resolve(text)) |url| {
            try pending_urls.append(alloc, url);
            _ = o.retain(url);
        }
    }
    ready = true;
    try deliverURLs();
    if (!hiddenTests()) send(application, "activateIgnoringOtherApps:", void, .{true});
}
pub fn register() void {
    ui.register();
    @import("tab_drag.zig").register();
    @import("tab_hover.zig").register();
    const view = o.cls("BroderView");
    const root = o.objc_allocateClassPair(view, "BroderRoot", 0);
    o.method(root, "resizeSubviewsWithOldSize:", &rootResize, "v@:{CGSize=dd}");
    o.objc_registerClassPair(root);
    const overlay = o.objc_allocateClassPair(view, "BroderOverlay", 0);
    o.method(overlay, "mouseDown:", &overlayDown, "v@:@");
    o.objc_registerClassPair(overlay);
    const window = o.objc_allocateClassPair(o.cls("NSWindow"), "BroderWindow", 0);
    o.method(window, "sendEvent:", &windowEvent, "v@:@");
    o.method(window, "performKeyEquivalent:", &keyEquivalent, "B@:@");
    o.method(window, "keyDown:", &windowKeyDown, "v@:@");
    o.method(window, "makeFirstResponder:", &windowMakeFirstResponder, "B@:@");
    o.method(window, "goBack:", &windowBack, "v@:@");
    o.method(window, "goForward:", &windowForward, "v@:@");
    o.method(window, "swipeWithEvent:", &swipe, "v@:@");
    o.objc_registerClassPair(window);
    const web = o.objc_allocateClassPair(o.cls("WKWebView"), "BroderWebView", 0);
    o.objc_registerClassPair(web);
    const d = o.objc_allocateClassPair(o.cls("NSObject"), "BroderDelegate", 0);
    o.method(d, "windowDidBecomeKey:", &activated, "v@:@");
    o.method(d, "windowDidResignKey:", &extensionFocusChanged, "v@:@");
    o.method(d, "menuNeedsUpdate:", &menuNeedsUpdate, "v@:@");
    o.method(d, "toggleVerticalTabs:", &toggleVerticalTabs, "v@:@");
    o.method(d, "tabBarExtensions:", &tabBarExtensions, "v@:@");
    o.method(d, "webView:didCommitNavigation:", &didCommit, "v@:@@");
    o.method(d, "webView:didFailProvisionalNavigation:withError:", &didFailNavigation, "v@:@@@");
    o.method(d, "webView:didFailNavigation:withError:", &didFailNavigation, "v@:@@@");
    o.method(d, "_webView:navigation:didSameDocumentNavigation:", &sameDocument, "v@:@@q");
    o.method(d, "application:openURLs:", &openURLs, "v@:@@");
    o.method(d, "_webView:getContextMenuFromProposedMenu:forElement:userInfo:completionHandler:", &contextMenu, "v@:@@@@@?");
    o.method(d, "_webView:contextMenuDidCreateDownload:", &contextMenuDownload, "v@:@@");
    o.method(d, "_webView:saveDataToFile:suggestedFilename:mimeType:originatingURL:", &saveWebData, "v@:@@@@@");
    o.method(d, "_webView:dragDestinationActionMaskForDraggingInfo:", &webDragActions, "Q@:@@");
    o.method(d, "webViewDidClose:", &webClosed, "v@:@");
    o.method(d, "webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:", &locationRequest, "v@:@@@@?");
    o.method(d, "_webView:queryPermission:forOrigin:completionHandler:", &queryPermission, "v@:@@@@?");
    o.method(d, "selectMenuTab:", &selectMenuTab, "v@:@");
    o.method(d, "selectMenuWindow:", &selectMenuWindow, "v@:@");
    o.method(d, "openLinkTab:", &openLinkTab, "v@:@");
    o.method(d, "openLinkWindow:", &openLinkWindow, "v@:@");
    o.method(d, "presentWindowAfterTracking:", &presentWindowAfterTracking, "v@:@");
    o.method(d, "copyMediaURL:", &copyMediaURL, "v@:@");
    o.method(d, "inspector:openURLExternally:", &inspectorOpenURL, "v@:@@");
    o.method(d, "contextBack:", &contextBack, "v@:@");
    o.method(d, "contextForward:", &contextForward, "v@:@");
    o.method(d, "validateMenuItem:", &validateMenuItem, "B@:@");
    inline for (.{
        .{ "popupNoticeExpired:", &popupNoticeExpired, "v@:@" },
        .{ "applicationDidFinishLaunching:", &started, "v@:@" },
        .{ "applicationShouldTerminate:", &shouldTerminate, "Q@:@" },
        .{ "applicationShouldHandleReopen:hasVisibleWindows:", &reopened, "B@:@B" },
        .{ "action:", &actionCallback, "v@:@" },
        .{ "closeTabItem:", &closeItem, "v@:@" },
        .{ "closeOthersItem:", &closeOthersItem, "v@:@" },
        .{ "copyTabItem:", &copyItem, "v@:@" },
        .{ "moveTabItem:", &moveItem, "v@:@" },
        .{ "windowDidResize:", &resized, "v@:@" },
        .{ "windowDidMove:", &resized, "v@:@" },
        .{ "windowWillClose:", &closing, "v@:@" },
        .{ "attachmentExpired:", &attachmentExpired, "v@:@" },
        .{ "webView:requestMediaCapturePermissionForOrigin:initiatedByFrame:type:decisionHandler:", &mediaRequest, "v@:@@@Q@?" },
        .{ "webView:decidePolicyForNavigationResponse:decisionHandler:", &responsePolicy, "v@:@@@?" },
        .{ "webView:navigationAction:didBecomeDownload:", &becameDownload, "v@:@@@" },
        .{ "webView:navigationResponse:didBecomeDownload:", &becameDownload, "v@:@@@" },
        .{ "download:decideDestinationUsingResponse:suggestedFilename:completionHandler:", &downloadDestination, "v@:@@@@?" },
        .{ "downloadDidFinish:", &downloadFinished, "v@:@" },
        .{ "download:didFailWithError:resumeData:", &downloadFailed, "v@:@@@" },
        .{ "webView:didStartProvisionalNavigation:", &didStart, "v@:@@" },
        .{ "webView:didFinishNavigation:", &didFinish, "v@:@@" },
        .{ "webView:decidePolicyForNavigationAction:decisionHandler:", &decidePolicy, "v@:@@@?" },
        .{ "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:", &createWeb, "@@:@@@@" },
        .{ "webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:", &alert, "v@:@@@@?" },
        .{ "webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:", &confirm, "v@:@@@@?" },
        .{ "webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:", &prompt, "v@:@@@@@?" },
        .{ "webView:runOpenPanelWithParameters:initiatedByFrame:completionHandler:", &openPanel, "v@:@@@@@?" },
    }) |entry| o.method(d, entry[0], entry[1], entry[2]);
    o.objc_registerClassPair(d);
}
pub fn run() void {
    register();
    application = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
    delegate = o.new("BroderDelegate");
    defer o.release(delegate);
    send(application, "setDelegate:", void, .{delegate});
    _ = send(application, "setActivationPolicy:", bool, .{@as(isize, 0)});
    send(application, "run", void, .{});
}
