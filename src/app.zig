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
var icon_cache = favicons.Cache{ .changed = iconsChanged };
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
var blocker: ?adblock.Blocker = null;
var download_manager: ?downloads.Manager = null;
var extension_manager: Id = null;
const ExtensionReply = *const fn (Id, Id, Id, Id) callconv(.c) void;
extern "c" fn broder_extensions_create(Id, Id, *const fn () callconv(.c) void, *const fn (c_int, Id, Id, Id) callconv(.c) Id) Id;
extern "c" fn broder_extensions_destroy(Id) void;
extern "c" fn broder_extensions_controller(Id) Id;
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
extern "c" fn broder_web_zoom_cancel(Id) void;
extern "c" fn broder_web_dismiss_transient_ui(Id) void;
extern "c" fn broder_web_zoom_discard(Id) void;
extern "c" fn broder_web_zoom_reset(Id) void;
extern "c" fn broder_web_zoom_is_pinching(Id) bool;
extern "c" fn broder_is_default_browser() bool;
extern "c" fn broder_default_browser_pending() bool;
extern "c" fn broder_set_default_browser(*const fn (Id) callconv(.c) void) void;
const Id = o.Id;
const send = o.send;
const str = o.string;
const alloc = std.heap.c_allocator;
extern "c" fn getenv([*:0]const u8) ?[*:0]const u8;
extern "c" fn broder_policy(Id, isize) void;
extern "c" fn broder_find(Id, Id, bool, ?*anyopaque, *const fn (?*anyopaque, bool) callconv(.c) void) void;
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
extern "c" fn NSRectFromString(Id) o.Rect;
extern "c" var NSRunLoopCommonModes: Id;
extern "c" var NSEventTrackingRunLoopMode: Id;

pub var application: Id = null;
var delegate: Id = null;
var database: ?sql.Database = null;
var windows: std.ArrayList(*Window) = .empty;
var activity_tracker: ?activity.Tracker = null;
var activity_session: Id = null;
var activity_observer: Id = null;
var activity_suspended: u8 = 0;
var activity_needs_input = false;
extern "c" fn broder_activity_start(*const fn (c_uint) callconv(.c) void) Id;
extern "c" fn broder_activity_stop(Id) void;
var terminating = false;
var ready = false;
var pending_urls: std.ArrayList(Id) = .empty;
var default_browser_error: Id = null;
const command: usize = 1 << 20;
const shift: usize = 1 << 17;
const option: usize = 1 << 19;
const control: usize = 1 << 18;
// Application-wide window appearance; padding and radius follow its frame knobs.
var look: chrome_look.Look = .{};
var content_inset: f64 = 5;
const content_top: f64 = 41;
var content_radius: f64 = 10;
extern "c" fn broder_appearance_tint(Id, f64, f64, f64, f64, f64, f64, f64, f64) void;
extern "c" fn broder_appearance_grain(Id, f64) void;
extern "c" fn broder_appearance_fill(Id) void;
extern "c" fn broder_appearance_frame(Id, Id, f64, c_long, f64, bool, f64, f64, f64, f64, f64, f64, f64) void;
fn channels(color: chrome_look.Color) [3]f64 {
    return .{ @as(f64, @floatFromInt(color.r)) / 255, @as(f64, @floatFromInt(color.g)) / 255, @as(f64, @floatFromInt(color.b)) / 255 };
}
fn loadLook() void {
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
const Action = enum(isize) { new_tab, new_window, new_private_window, address, palette, close_tab, close_window, close_others, reopen, reopen_tab, reopen_window, back, forward, reload, reload_origin, stop, history, downloads, settings, extensions, find, find_selection, find_next, find_previous, zoom_in, zoom_out, zoom_reset, next_tab, previous_tab, inspector, profile, open_file, save_page, print_page, fullscreen, minimize, quit, toggle_tab_orientation };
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
const Tab = struct {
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
    fn stopObserving(self: *Tab) void {
        observations.broder_observation_stop(self.observation);
        self.observation = null;
    }
    fn observe(self: *Tab) void {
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
    fn deinit(self: Result) void {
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
const Dialog = struct { tab: *Tab, block: Id, kind: enum { alert, confirm, prompt, permission, app_link, notice }, origin: Id = null, permission_kinds: []const policies.Kind = &.{}, app_link: ?AppLink = null };
const FilePanel = struct { tab: *Tab, session: Id };
const WindowAction = struct { window: *Window, action: Action };
fn commandClicked(context: WindowAction, _: ui.Button) void {
    perform(context.window, context.action) catch |err| report(err);
}
fn v(object: Id) ui.View {
    return ui.native.view(object);
}

const Window = struct {
    const DownloadProgress = struct { id: Id, progress: ui.Progress, label: ui.Label };
    const Mode = enum { regular, private };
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

    fn childWindow(self: *Window, url: Id, create_initial: bool) !*Window {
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
    fn downloadManager(self: *Window) ?*downloads.Manager {
        if (self.closed) return null;
        if (self.session) |session| return &session.download_manager;
        return if (download_manager) |*manager| manager else null;
    }
    fn iconCache(self: *Window) *favicons.Cache {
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
    fn configureWeb(self: *Window, config: Id) void {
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
    fn ensureWebView(self: *Window, tab: *Tab) void {
        if (tab.web != null) return;
        const config = o.new("WKWebViewConfiguration");
        defer o.release(config);
        self.createWebView(tab, config);
    }
    fn selected(self: *Window) ?*Tab {
        const id = self.store.selected() catch return null;
        for (self.tabs.items) |tab| if (eq(tab.id, id)) {
            return tab;
        };
        return null;
    }
    fn showingStartPage(self: *Window) bool {
        if (self.popup) return false;
        const tab = self.selected() orelse return false;
        return tab.kind == .web and tab.web == null and o.text(tab.url).len == 0;
    }
    fn web(self: *Window) Id {
        return if (self.selected()) |tab| tab.web else null;
    }
    fn addLinkTab(self: *Window, source: Id, url: Id, select_tab: bool) !Id {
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
    fn sync(self: *Window) !void {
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
    fn attach(self: *Window) !void {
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
    fn updateTabMetadata(self: *Window, tab: *Tab) void {
        if (tab == self.selected()) self.updateWindowTitle();
        for (self.tabs.items, 0..) |item, i| if (item == tab) {
            self.updateTab(tab, i, self.selected());
            return;
        };
    }
    fn layoutTabs(self: *Window) void {
        self.layoutTabsAnimated(false);
    }
    fn tabLayout(self: *Window) tab_strip.Layout {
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
    fn verticalHeaderMenu(self: *Window, point: o.Point) Id {
        if (self.popup or !self.vertical_tabs or self.overlay != null or self.file_panel != null or !tab_drag.contains(point, o.rect(0, 0, content_inset + tab_strip.sidebar_width, content_top))) return null;
        const tab = self.selected() orelse return null;
        return if (tab.cell) |cell| send(ui.native.id(cell.button), "menu", Id, .{}) else null;
    }
    fn setVerticalTabs(self: *Window, vertical: bool) !void {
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
    fn layout(self: *Window) void {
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
    fn dismissPalette(self: *Window) void {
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
    fn presentPalette(self: *Window, edit: bool) !void {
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
    fn search(self: *Window) !void {
        try self.filterResults();
        // Return would ask the agent: it gets ready while the rest of the question is typed.
        if (self.results.items.len > 0 and eqText(self.results.items[0].action, "ask")) if (self.searchAgent()) |harness| agent.warm(harness);
        self.renderResults();
        (ui.Scroll{ .node = v(self.results_scroll) }).scrollTo(.{});
    }
    fn filterResults(self: *Window) !void {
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
    fn suggestion(self: *Window, text: []const u8, url: Id, search_: bool) !void {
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
    fn renderResults(self: *Window) void {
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
    fn activateResult(self: *Window, modifiers: usize) !void {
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
    fn updateAppLink(self: *Window) void {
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
    fn finishDialog(self: *Window, accepted: bool) void {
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
fn stopExtensions() void {
    const manager = extension_manager;
    extension_manager = null;
    if (manager != null) broder_extensions_destroy(manager);
}
fn extensionReply(token: Id, result: Id, code: Id, message: Id) callconv(.c) void {
    defer o.release(token);
    if (!internal_bridge.valid(token)) return;
    if (code != null) internal_bridge.reject(token, o.text(code), o.text(message)) else internal_bridge.reply(token, result);
}
fn extensionsChanged() callconv(.c) void {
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
fn extensionNavigate(op: c_int, native: Id, tab_id: Id, url: Id) callconv(.c) Id {
    return performExtensionNavigation(op, native, tab_id, url) catch |err| {
        report(err);
        return null;
    };
}
fn performExtensionNavigation(op: c_int, native: Id, tab_id: Id, url: Id) !Id {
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
fn settingsSnapshot(w: *Window) !Id {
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
fn highRefreshRate() bool {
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
fn patchSettings(w: *Window, params: Id) !void {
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

fn eq(x: Id, y: Id) bool {
    return x == y or (x != null and y != null and send(x, "isEqual:", bool, .{y}));
}
fn eqText(x: Id, y: []const u8) bool {
    return std.mem.eql(u8, o.text(x), y);
}
fn value(x: Id) sql.Value {
    return if (x == null) .null else .{ .text = o.text(x) };
}
fn report(err: anyerror) void {
    std.debug.print("Broder: {s}\n", .{@errorName(err)});
    if (database) |db| std.debug.print("SQLite: {s}\n", .{db.message()});
}
fn active() ?*Window {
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
fn forWeb(web: Id) ?struct { window: *Window, tab: *Tab } {
    if (web == null) return null;
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items) |tab| if (tab.web == web) {
            return .{ .window = w, .tab = tab };
        };
    }
    return null;
}
fn collectWebViews(views: *std.ArrayList(Id)) void {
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
fn load(w: *Window, tab: *Tab, url: Id) !void {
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
fn makeWindow(existing: Id, url: Id) !*Window {
    return makeWindowWithInitial(existing, url, true);
}
fn hiddenTests() bool {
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
fn makeWindowWithInitial(existing: Id, url: Id, create_initial: bool) !*Window {
    return makeWindowMode(existing, url, create_initial, .regular, null);
}
fn makeWindowMode(existing: Id, url: Id, create_initial: bool, mode: Window.Mode, parent: ?*Window) !*Window {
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
fn makeWindowConfigured(existing: Id, url: Id, create_initial: bool, mode: Window.Mode, parent: ?*Window, options: WindowOptions) !*Window {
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
fn perform(w: *Window, action: Action) !void {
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
fn menuItem(menu: Id, title: []const u8, action: ?[*:0]const u8, key: []const u8, modifiers: usize, tag: isize) Id {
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

fn documentFilesChosen(native: Id, urls: Id) callconv(.c) void {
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

fn selectMenuTab(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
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

fn selectMenuWindow(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
    const w = forNative(send(sender, "representedObject", Id, .{})) orelse return;
    send(w.native, "deminiaturize:", void, .{@as(Id, null)});
    presentWindow(w.native);
}

fn menuNeedsUpdate(self: Id, selector: o.Sel, menu: Id) callconv(.c) void {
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

fn toggleVerticalTabs(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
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

fn openLinkTab(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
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

fn validateMenuItem(_: Id, _: o.Sel, item: Id) callconv(.c) bool {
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

fn installMenu() void {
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
fn tabForDrag(id: Id) ?struct { window: *Window, index: usize } {
    for (windows.items) |w| {
        if (w.closed) continue;
        for (w.tabs.items, 0..) |tab, i| if (eq(tab.id, id)) return .{ .window = w, .index = i };
    }
    return null;
}
export fn broder_tab_drag_accept(strip: Id, source_strip: Id, id: Id) bool {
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
export fn broder_tab_drag_hover(strip: Id, source: Id, pointer_x: f64) void {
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
export fn broder_tab_drag_exit(strip: Id) void {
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
export fn broder_tab_drag_drop(strip: Id, id: Id, files: Id) bool {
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
fn actionCallback(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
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
fn openBlockedPopupClicked(w: *Window, sender: ui.Button) void {
    if (w.closed) return;
    for (w.tabs.items) |tab| {
        const contents = if (w.popup) (if (w.popup_header) |*header| header else continue) else (if (tab.cell) |*cell| &cell.contents else continue);
        if (contents.popup_button) |button| if (ui.native.id(button) == ui.native.id(sender)) {
            openBlockedPopup(w, tab) catch |e| report(e);
            return;
        };
    }
}
fn openBlockedPopup(w: *Window, tab: *Tab) !void {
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
fn closeItem(_: Id, _: o.Sel, sender: Id) callconv(.c) void {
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
fn moveTab(w: *Window, i: usize) !void {
    const other = try w.childWindow(null, false);
    try moveTabTo(w, i, other, other.tabs.items.len, true);
}
fn moveTabTo(w: *Window, i: usize, other: *Window, slot: usize, replace_empty: bool) !void {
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
fn textCommand(w: *Window, field: ui.TextField, key: ui.Command) bool {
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

fn didStart(_: Id, _: o.Sel, web: Id, navigation: Id) callconv(.c) void {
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
fn becameDownload(_: Id, _: o.Sel, web: Id, _: Id, download: Id) callconv(.c) void {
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
fn downloadFinished(_: Id, _: o.Sel, download: Id) callconv(.c) void {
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
fn retryDownload(w: *Window, sender: ui.Button) void {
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
fn downloadBytes(received: i64, total: i64) Id {
    const received_text = send(o.cls("NSByteCountFormatter"), "stringFromByteCount:countStyle:", Id, .{ @as(i64, @max(0, received)), @as(isize, 0) });
    if (total <= 0) return received_text;
    const total_text = send(o.cls("NSByteCountFormatter"), "stringFromByteCount:countStyle:", Id, .{ total, @as(isize, 0) });
    var buffer: [256]u8 = undefined;
    return str(std.fmt.bufPrint(&buffer, "{s} of {s}", .{ o.text(received_text), o.text(total_text) }) catch "Downloading…");
}
fn downloadsProgressChanged() void {
    for (windows.items) |w| {
        if (w.closed or w.native_page == null) continue;
        if (w.selected()) |tab| if (tab.kind == .downloads) w.updateDownloadProgress() catch |e| report(e);
    }
}
fn downloadsChanged() void {
    refreshNative(.downloads);
}
fn blockerChanged() void {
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
fn didFailNavigation(_: Id, _: o.Sel, web: Id, navigation: Id, failure: Id) callconv(.c) void {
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
fn didFinish(_: Id, _: o.Sel, web: Id, navigation: Id) callconv(.c) void {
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
fn requestFavicon(tab: *Tab) void {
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
fn updateMetadata(w: *Window, tab: *Tab) !void {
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
fn createWeb(_: Id, _: o.Sel, web: Id, configuration: Id, action: Id, features: Id) callconv(.c) Id {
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
fn activityClock() activity.Clock {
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
fn activityChanged(code: c_uint) callconv(.c) void {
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
fn startActivity() void {
    if (activity_tracker != null) return;
    activity_session = o.retain(model.uuid());
    activity_tracker = .{ .session = o.text(activity_session), .last_input = activityClock() };
    activity_observer = broder_activity_start(activityChanged);
}
fn stopActivity() void {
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
fn closeWindow(w: *Window) void {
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
fn deliverURLs() !void {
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

fn prepareTestApplication() !void {
    if (o.objc_getClass("BroderDelegate") == null) register();
    application = send(o.cls("NSApplication"), "sharedApplication", Id, .{});
    broder_test_prepare(o.cls("BroderWindow"), hiddenTests());
    delegate = o.new("BroderDelegate");
    installMenu();
    database = try sql.Database.open(":memory:");
    loadLook();
}
fn finishTestApplication() void {
    stopActivity();
    stopExtensions();
    send(o.cls("NSObject"), "cancelPreviousPerformRequestsWithTarget:", void, .{delegate});
    icon_cache.deinit();
    terminating = true;
    for (windows.items) |w| closeWindow(w);
    for (windows.items) |w| {
        w.ui_scope.cancel();
        if (w.palette_rows) |*rows| rows.deinit();
        w.palette_rows = null;
        send(w.native, "setDelegate:", void, .{@as(Id, null)});
        send(w.native, "close", void, .{});
        for (w.results.items) |r| r.deinit();
        w.results.deinit(alloc);
        w.tabs.deinit(alloc);
        w.store.deinit();
        o.release(w.rendered_tab);
        w.ui_scope.deinit();
        o.release(w.native);
        alloc.destroy(w);
    }
    windows.deinit(alloc);
    windows = .empty;
    terminating = false;
    database.?.deinit();
    database = null;
    send(application, "setMainMenu:", void, .{@as(Id, null)});
    o.release(delegate);
    delegate = null;
}

test "AppKit window palette and live WebKit tab identity" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    try std.testing.expect(broder_test_desktop_isolated());
    if (getenv("BRODER_PALETTE_BENCHMARK") != null) {
        try benchmarkPalette(w);
        try std.testing.expect(broder_test_desktop_isolated());
        return;
    }
    try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    try std.testing.expect(w.input != null);
    try std.testing.expectEqual(native_ui.bounds(w.root), native_ui.bounds(w.backdrop));
    try std.testing.expectEqual(@as(f64, 750), native_ui.bounds(w.surface).size.width);
    try std.testing.expect(w.palette_embedded and w.overlay == null);
    try std.testing.expect(w.selected().?.web == null and w.selected().?.observation == null);
    // The caret fixture supplies its own address without starting navigation.
    w.ensureWebView(w.selected().?);
    const original = w.selected().?.web;
    w.dismissPalette();
    try testLongPaletteAddress(w);
    try w.presentPalette(false);
    try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    ui.native.textField(w.input).setText("example.test");
    try w.search();
    try std.testing.expect(eqText(w.results.items[0].action, "navigate"));
    try std.testing.expectEqualStrings("Open", w.palette_actions.?.primary_label.text());
    // Row identities and the active field editor survive live filtering.
    const palette_input = w.input;
    const editor = send(w.input, "currentEditor", Id, .{});
    try std.testing.expect(editor != null);
    const row = w.palette_rows.?.rows[0].button;
    const footer = w.footer;
    const primary_button = w.palette_actions.?.primary;
    const capsule = w.palette_actions.?.capsule;
    ui.native.textField(w.input).setText("no-such-result");
    try w.search();
    try std.testing.expect(w.input == palette_input and w.footer == footer);
    try std.testing.expectEqual(row, w.palette_rows.?.rows[0].button);
    try std.testing.expect(send(w.input, "currentEditor", Id, .{}) == editor);
    try std.testing.expectEqualStrings("Search Web", w.palette_actions.?.primary_label.text());
    try std.testing.expectEqual(primary_button, w.palette_actions.?.primary);
    try std.testing.expectEqual(capsule, w.palette_actions.?.capsule);
    ui.native.textField(w.input).selectAll();
    try std.testing.expect(broder_test_key(w.native, "x", 0, 7));
    try std.testing.expectEqualStrings("x", ui.native.textField(w.input).text());
    // Text editing must notify the real delegate and filter without calling search here.
    // Searching follows matching commands and precedes tabs and history.
    var leading_commands: usize = 0;
    while (w.results.items[leading_commands].address == null and w.results.items[leading_commands].tab == null) leading_commands += 1;
    try std.testing.expectEqualStrings("Search for “x”", o.text(w.results.items[leading_commands].title));
    try std.testing.expect(send(w.input, "currentEditor", Id, .{}) == editor);
    // Real editing updates both the destination and its visible action.
    for ([_][3][]const u8{
        .{ "immiseration.", "Search for “immiseration.”", "Search Web" },
        .{ "duckduckgo.com", "Go to duckduckgo.com", "Open" },
        .{ "? settings", "Search for “settings”", "Search Web" },
    }) |c| {
        ui.native.textField(w.input).selectAll();
        try testTypeText(w, c[0]);
        try std.testing.expectEqualStrings(c[0], ui.native.textField(w.input).text());
        try std.testing.expectEqualStrings(c[1], o.text(w.results.items[0].title));
        try std.testing.expectEqualStrings(c[2], w.palette_actions.?.primary_label.text());
        try std.testing.expectEqual(@as(usize, 0), w.selection);
        try std.testing.expectEqualStrings(a.absolute(omnibox.resolve(c[0])), o.text(w.results.items[0].address));
    }
    // An unknown TLD searches by default and keeps the address as the next row.
    ui.native.textField(w.input).selectAll();
    try testTypeText(w, "Io.Writer.Allocating");
    try std.testing.expectEqualStrings("Search for “Io.Writer.Allocating”", o.text(w.results.items[0].title));
    try std.testing.expectEqualStrings("Search Web", w.palette_actions.?.primary_label.text());
    try std.testing.expectEqualStrings("Go to Io.Writer.Allocating", o.text(w.results.items[1].title));
    try std.testing.expectEqualStrings("https://Io.Writer.Allocating", o.text(w.results.items[1].address));
    const icon_bytes = @embedFile("fixtures/favicon.png");
    broder_test_icons_start(send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ icon_bytes.ptr, icon_bytes.len }));
    defer broder_test_icons_stop();
    icon_cache.fetch = broder_test_icon_fetch;
    defer {
        icon_cache.fetch = (favicons.Cache{}).fetch;
    }
    // Use local HTML so this test never depends on DNS or a network service.
    ui.native.textField(w.input).setText("about:blank");
    try w.search();
    // Clicking through the decorative Return keycap must hit its owning button.
    const primary_key = ui.native.id(w.palette_actions.?.primary_key.root);
    const key_bounds = native_ui.bounds(primary_key);
    try std.testing.expect(broder_test_click(primary_key, key_bounds.size.width / 2, key_bounds.size.height / 2, ui.native.id(w.palette_actions.?.primary), command));
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    try std.testing.expect(w.input == null and w.selected().?.web == original);
    try w.store.close(w.tabs.items[1].id);
    try w.sync();
    try perform(w, .new_tab);
    ui.native.textField(w.input).setText("about:blank");
    try w.search();
    try testClick(ui.native.id(w.palette_actions.?.primary));
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    const moved = w.selected().?;
    _ = send(moved.web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Zig integration fixture</title><link rel=icon href=/missing.png><h1 id='fixture'>Native WebKit</h1>"), a.url("https://broder.test/fixture") });
    const deadline = model.now() + 8;
    while (!eqText(send(moved.web, "title", Id, .{}), "Zig integration fixture") and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Zig integration fixture", o.text(send(moved.web, "title", Id, .{})));
    var evaluation = Evaluation{};
    broder_evaluate(moved.web, str("document.getElementById('fixture').textContent"), &evaluation, evaluated);
    while (!evaluation.done and model.now() < deadline) pump();
    defer o.release(evaluation.result);
    try std.testing.expect(evaluation.done and !evaluation.failed);
    try std.testing.expectEqualStrings("Native WebKit", o.text(evaluation.result));
    const icon_deadline = model.now() + 8;
    while (moved.favicon == null and model.now() < icon_deadline) pump();
    try std.testing.expect(moved.favicon != null);
    try std.testing.expectEqual(@as(c_int, 2), broder_test_icon_requests()); // missing declared icon + root fallback
    const tab_button = moved.cell.?.button;
    const other_button = w.tabs.items[0].cell.?.button;
    const image = moved.favicon;
    requestFavicon(moved);
    const cache_deadline = model.now() + 2;
    while (moved.icon_candidates == null and model.now() < cache_deadline) pump();
    try std.testing.expectEqual(@as(c_int, 2), broder_test_icon_requests());
    try std.testing.expect(moved.favicon == image);
    try std.testing.expectEqual(tab_button, moved.cell.?.button);
    try std.testing.expectEqual(other_button, w.tabs.items[0].cell.?.button);
    const tracker = ui.native.id(moved.cell.?.root);
    if (hiddenTests()) {
        send(tracker, "updateTrackingAreas", void, .{});
        try std.testing.expect(!send(ui.native.id(moved.cell.?.contents.glyph), "isHidden", bool, .{}));
    }
    send(tracker, "mouseEntered:", void, .{@as(Id, null)});
    try std.testing.expect(send(ui.native.id(moved.cell.?.contents.glyph), "isHidden", bool, .{}));
    try std.testing.expect(!send(ui.native.id(moved.cell.?.close), "isHidden", bool, .{}));
    send(tracker, "mouseExited:", void, .{@as(Id, null)});
    try std.testing.expect(!send(ui.native.id(moved.cell.?.contents.glyph), "isHidden", bool, .{}));
    const cell_frame = moved.cell.?.root.frame();
    const hit = send(tracker, "hitTest:", Id, .{o.Point{ .x = cell_frame.origin.x + 18, .y = cell_frame.origin.y + 15 }});
    try std.testing.expect(hit == ui.native.id(moved.cell.?.close));
    send(tracker, "mouseExited:", void, .{@as(Id, null)});
    // Exercise the real window/menu route with WebKit as first responder.
    _ = send(w.native, "makeFirstResponder:", bool, .{moved.web});
    try std.testing.expect(try testShortcut(w, "l", command, 37));
    try std.testing.expect(w.input != null and !w.palette_embedded);
    w.dismissPalette();
    _ = send(w.native, "makeFirstResponder:", bool, .{moved.web});
    try std.testing.expect(try testShortcut(w, "t", command, 17));
    try std.testing.expect(w.input != null and w.palette_embedded);
    try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
    try std.testing.expect(w.web() == null);
    try std.testing.expect(try testShortcut(w, "w", command, 13));
    try std.testing.expect(w.selected() == moved);

    // A persistent close control closes its current tab after indices shift.
    _ = try w.store.add(.web, null, true);
    try w.sync();
    const closing_cell = w.selected().?.cell.?;
    // A click over the favicon/close slot must not be misreported as a tab-body click.
    try std.testing.expect(!broder_test_click(ui.native.id(closing_cell.root), 18, 15, ui.native.id(closing_cell.button), 0));
    try std.testing.expect(broder_test_click(ui.native.id(closing_cell.root), 18, 15, ui.native.id(closing_cell.close), 0));
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    try std.testing.expectEqual(tab_button, moved.cell.?.button);
    // Close a disposable third tab, preserving the live WebKit identity fixture.
    _ = try w.store.add(.web, a.url("about:blank"), true);
    try w.sync();
    try std.testing.expect(try testShortcut(w, "w", command, 13));
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    try std.testing.expect(w.selected() == moved);
    try moveTab(w, 1);
    const other = windows.items[1];
    try std.testing.expect(other.selected() == moved);
    try std.testing.expectEqual(@as(usize, 1), other.tabs.items.len);
    try std.testing.expect(w.selected().?.web == original);
    try perform(w, .history);
    try std.testing.expect(w.native_page == null and w.web() != null);
    try perform(w, .settings);
    try std.testing.expect(w.selected().?.kind == .settings);
    try w.presentPalette(false);
    // Keyboard selection changes the action and URL-only hints in place.
    const action_button = w.palette_actions.?.primary;
    const action_capsule = w.palette_actions.?.capsule;
    try std.testing.expectEqualStrings("Switch to Tab", w.palette_actions.?.primary_label.text());
    try std.testing.expect(send(ui.native.id(w.palette_actions.?.complete), "isHidden", bool, .{}));
    for (w.results.items) |result| {
        const is_tab = eqText(result.action, "tab");
        try std.testing.expectEqualStrings(if (is_tab) "Switch to Tab" else if (result.address == null) "Run Command" else "Open", w.palette_actions.?.primary_label.text());
        try std.testing.expectEqual(result.address == null, send(ui.native.id(w.palette_actions.?.background), "isHidden", bool, .{}));
        try std.testing.expectEqual(result.address == null, send(ui.native.id(w.palette_actions.?.complete), "isHidden", bool, .{}));
        try std.testing.expect(broder_test_key(w.native, "\u{f701}", 0, 125));
        try std.testing.expectEqual(action_button, w.palette_actions.?.primary);
        try std.testing.expectEqual(action_capsule, w.palette_actions.?.capsule);
    }
    try std.testing.expectEqual(@as(usize, 0), w.selection);
    (ui.Scroll{ .node = v(w.results_scroll) }).scrollTo(.{});
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 680, .height = 480 }});
    w.layout();
    try std.testing.expectEqual(@as(f64, 632), native_ui.bounds(w.surface).size.width);
    try std.testing.expectEqual(@as(f64, 408), native_ui.bounds(w.surface).size.height);
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 1180, .height = 800 }});
    w.layout();
    send(w.native, "displayIfNeeded", void, .{});
    // Save the actual native view tree, not an HTML approximation.
    if (getenv("BRODER_SNAPSHOT")) |path| {
        try snapshot(w, std.mem.span(path));
        // Capture both URL and command actions, including their shortcut keycaps.
        for ([_]bool{ true, false }) |web_tab| {
            for (w.results.items, 0..) |result, index| {
                if (if (web_tab) eqText(result.action, "tab") and result.address != null else !eqText(result.action, "tab") and result.address == null) {
                    while (w.selection != index) _ = textCommand(w, ui.native.textField(w.input), .down);
                    var filename: [2048]u8 = undefined;
                    try snapshot(w, try std.fmt.bufPrint(&filename, "{s}.{s}.png", .{ std.mem.span(path), if (web_tab) "tab" else "command" }));
                    break;
                }
            }
        }
    }
    // Native events address their owner, independently of the global active window.
    // The test runner may have no key window; exercise that fallback as well.
    try other.presentPalette(false);
    const target = if (active() == other) w else other;
    const untouched = if (target == other) w else other;
    try std.testing.expect(active() != target);
    try testClick(target.palette_escape);
    try std.testing.expect(target.input == null);
    try std.testing.expect(untouched.input != null);

    // Updating settings must preserve control identity and the scroll viewport.
    w.dismissPalette();
    blocker = .{ .db = database.?, .changed = blockerChanged };
    defer {
        blocker.?.deinit();
        blocker = null;
    }
    const settings_web = w.web();
    const initial_settings = try testInternalRequest(settings_web, "settings.get", "{}");
    o.release(initial_settings);
    try testWaitScript(settings_web, "document.getElementById('settings')?.hidden === false");
    o.release(try testJavaScript(settings_web, "window.savedControl=document.getElementById('adblock-enabled');scrollTo(0,300);true"));
    const data = send(str("[{\"trigger\":{\"url-filter\":\"broder-fixture-ad\"},\"action\":{\"type\":\"block\"}}]"), "dataUsingEncoding:", Id, .{@as(usize, 4)});
    try blocker.?.install(data);
    const filter_deadline = model.now() + 8;
    while (blocker.?.updating and model.now() < filter_deadline) pump();
    try std.testing.expect(!blocker.?.updating and blocker.?.failure == null);
    const Cleanup = struct {
        extern "c" fn broder_remove_rules(Id) void;
    };
    defer Cleanup.broder_remove_rules(database.?.setting("adblock.identifier") catch null);
    try std.testing.expectEqualStrings("1", o.text(try database.?.setting("adblock.rule_count")));
    try testWaitScript(settings_web, "document.getElementById('adblock-summary').textContent.startsWith('1 rules · Updated ')");
    o.release(try testJavaScript(settings_web, "document.getElementById('adblock-enabled').click();true"));
    try testWaitScript(settings_web, "document.getElementById('adblock-enabled').disabled === false && document.getElementById('adblock-enabled').checked === false");
    try std.testing.expect(!blocker.?.enabled());
    try testWaitScript(settings_web, "window.savedControl === document.getElementById('adblock-enabled') && scrollY === 300");
    // WebKit fixes rendering cadence when it creates a view; new tabs below check it.
    try std.testing.expect(!highRefreshRate());
    o.release(try testJavaScript(settings_web, "document.getElementById('high-refresh-rate').click();true"));
    try testWaitScript(settings_web, "document.getElementById('high-refresh-rate').disabled === false && document.getElementById('high-refresh-rate').checked === true");
    try std.testing.expect(highRefreshRate());
    try std.testing.expect(w.web() == settings_web and w.native_page == null);
    // LaunchServices can deliver URL events both before and after startup.
    const count_before = w.tabs.items.len;
    const incoming = send(o.cls("NSArray"), "arrayWithObject:", Id, .{a.url("about:blank")});
    send(delegate, "application:openURLs:", void, .{ application, incoming });
    try std.testing.expectEqual(@as(usize, 1), pending_urls.items.len);
    try std.testing.expectEqual(count_before, w.tabs.items.len);
    ready = true;
    defer {
        ready = false;
        for (pending_urls.items) |url| o.release(url);
        pending_urls.deinit(alloc);
        pending_urls = .empty;
    }
    try deliverURLs();
    try std.testing.expectEqual(count_before + 1, w.tabs.items.len);
    try std.testing.expectEqualStrings("about:blank", o.text(w.selected().?.url));
    try std.testing.expect(!testPrefersNear60FPS(w.selected().?.web));
    try database.?.setSetting("display.highRefreshRate", null);
    send(delegate, "application:openURLs:", void, .{ application, incoming });
    try std.testing.expectEqual(count_before + 2, w.tabs.items.len);
    try std.testing.expect(testPrefersNear60FPS(w.selected().?.web));
    try testNativeNewTabs();
    try testNewWindowPalette(w);
    try testWebMenus(w);
    try testFittingTabs();
    try testTabOpening();
    try testTabLoading();
    try testTabInsertion();
    try testTabDragArtifacts();
    try testWebFileDrops();
    try testWebFilePanels();
    try testPopupClosure();
    try testPageFullscreenOwnership();
    try testMetadataObservations();
    try testTabSyncFailureCleanup();
    try testAttachmentEvents();
    try testDownloadInitiation();
    try testDownloadProgressEvents();
    try testPrivateWindows(w);
    try testTabSelectionPreviews();
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn CGColorGetAlpha(Id) f64;

fn testPrefersNear60FPS(web: Id) bool {
    std.debug.assert(web != null);
    const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
    return send(preferences, "_isEnabledForFeature:", bool, .{web_host.near60FPSFeature().?});
}

// Inspect the native caret without scrolling it from the test: only key events
// may move the viewport. A correct selectedRange alone misses this regression.
extern "c" fn broder_test_caret_rect(Id) o.Rect;
fn expectPaletteCaret(w: *Window, location: usize) !f64 {
    send(w.native, "displayIfNeeded", void, .{});
    const editor = send(w.input, "currentEditor", Id, .{});
    try std.testing.expect(editor != null);
    const range = send(editor, "selectedRange", o.Range, .{});
    try std.testing.expectEqual(o.Range{ .location = location, .length = 0 }, range);
    const visible = native_ui.bounds(w.input);
    // AppKit's borderless field editor extends a few points past the cell.
    const tolerance: f64 = 3;
    var caret = broder_test_caret_rect(w.input);
    const deadline = model.now() + 2;
    while ((caret.size.height <= 0 or caret.origin.x < visible.origin.x - tolerance or caret.origin.x > visible.origin.x + visible.size.width + tolerance) and model.now() < deadline) {
        pump();
        send(w.native, "displayIfNeeded", void, .{});
        caret = broder_test_caret_rect(w.input);
    }
    try std.testing.expect(caret.size.height > 0);
    try std.testing.expect(caret.origin.x >= visible.origin.x - tolerance);
    try std.testing.expect(caret.origin.x + caret.size.width <= visible.origin.x + visible.size.width + tolerance);
    try std.testing.expect(caret.origin.y >= visible.origin.y - 1);
    try std.testing.expect(caret.origin.y + caret.size.height <= visible.origin.y + visible.size.height + 1);
    return send(editor, "visibleRect", o.Rect, .{}).origin.x;
}

fn testLongPaletteAddress(w: *Window) !void {
    const tab = w.selected().?;
    const saved_url = tab.url;
    const saved_size = native_ui.bounds(w.root).size;
    // Seed the selected tab's address without DNS or asynchronous navigation.
    // Cmd+L still takes its production menu, prefill and field-editor path.
    const segment = "long-unbroken-address-segment-0123456789";
    const path = segment ++ segment ++ segment ++ segment ++ segment ++ segment ++ segment ++ segment;
    const address = "https://example.test/" ++ path ++ "?query=tail";
    tab.url = o.retain(str(address));
    defer {
        w.dismissPalette();
        o.release(tab.url);
        tab.url = saved_url;
        send(w.native, "setContentSize:", void, .{saved_size});
        w.layout();
    }
    for ([_]f64{ 1180, 680 }) |width| {
        send(w.native, "setContentSize:", void, .{o.Size{ .width = width, .height = 800 }});
        w.layout();
        try std.testing.expect(broder_test_key(w.native, "l", command, 37));
        try std.testing.expect(w.input != null and !w.palette_embedded);
        try std.testing.expectEqualStrings(address, ui.native.textField(w.input).text());
        const input = w.input;
        const editor = send(input, "currentEditor", Id, .{});
        try std.testing.expectEqual(o.Range{ .location = 0, .length = address.len }, send(editor, "selectedRange", o.Range, .{}));
        // Cmd+Right collapses the initial select-all to the URL's end.
        try std.testing.expect(broder_test_key(w.native, "\u{f703}", command, 124));
        const end_scroll = try expectPaletteCaret(w, address.len);
        try std.testing.expect(end_scroll > 0);
        try std.testing.expect(broder_test_key(w.native, "Z", 0, 6));
        _ = try expectPaletteCaret(w, address.len + 1);
        try std.testing.expectEqualStrings(address ++ "Z", ui.native.textField(w.input).text());
        try std.testing.expect(broder_test_key(w.native, "\u{7f}", 0, 51));
        _ = try expectPaletteCaret(w, address.len);
        try std.testing.expectEqualStrings(address, ui.native.textField(w.input).text());
        // Walk across several viewport widths in both directions. Checking each
        // step catches a stale viewport even when endpoint shortcuts work.
        var location: usize = address.len;
        while (location > 0) {
            try std.testing.expect(broder_test_key(w.native, "\u{f702}", 0, 123));
            location -= 1;
            _ = try expectPaletteCaret(w, location);
        }
        const start_scroll = try expectPaletteCaret(w, 0);
        try std.testing.expect(start_scroll < end_scroll);
        while (location < address.len) {
            try std.testing.expect(broder_test_key(w.native, "\u{f703}", 0, 124));
            location += 1;
            _ = try expectPaletteCaret(w, location);
        }
        try std.testing.expect(broder_test_key(w.native, "\u{f702}", command, 123));
        _ = try expectPaletteCaret(w, 0);
        try std.testing.expect(broder_test_key(w.native, "Q", 0, 12));
        _ = try expectPaletteCaret(w, 1);
        try std.testing.expectEqualStrings("Q" ++ address, ui.native.textField(w.input).text());
        try std.testing.expect(w.input == input and send(input, "currentEditor", Id, .{}) == editor);
        w.dismissPalette();
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testTypeText(w: *Window, text: []const u8) !void {
    for (text) |letter| {
        const character = [_:0]u8{letter};
        try std.testing.expect(broder_test_key(w.native, &character, 0, 0));
    }
}

fn testPaletteGutter(w: *Window) !void {
    send(w.results_scroll, "tile", void, .{});
    const scroller = send(w.results_scroll, "verticalScroller", Id, .{});
    const track = send(w.results_scroll, "convertRect:fromView:", o.Rect, .{ native_ui.bounds(scroller), scroller });
    try std.testing.expect(track.size.width > 0);
    const rows = &w.palette_rows.?;
    for (rows.rows[0..rows.count]) |row| {
        const button = ui.native.id(row.button);
        const frame = send(w.results_scroll, "convertRect:fromView:", o.Rect, .{ native_ui.bounds(button), button });
        try std.testing.expect(frame.origin.x + frame.size.width + 2 <= track.origin.x);
    }
}

fn testNativeNewTabs() !void {
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        try std.testing.expect(w.palette_embedded and w.overlay == null);
        try std.testing.expect(w.web() == null and w.selected().?.observation == null);
        try std.testing.expect(send(w.surface, "superview", Id, .{}) == w.native_page);
        const first = w.selected().?;
        try std.testing.expect(try testShortcut(w, "t", command, 17));
        try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
        try std.testing.expect(w.selected() != first and w.web() == null);
        try testClick(ui.native.id(w.new_tab_button.?));
        try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
        try std.testing.expectEqual(@as(usize, 3), try w.store.count());
        const empty = w.selected().?;
        const button = empty.cell.?.button;
        for (w.tabs.items) |tab| try std.testing.expect(tab.web == null and tab.observation == null);
        try testTypeText(w, "draft");
        try std.testing.expectEqualStrings("draft", o.text(empty.draft));
        try std.testing.expect(try testShortcut(w, "\t", control | shift, 48));
        try std.testing.expect(w.selected() != empty and w.palette_embedded);
        try std.testing.expect(try testShortcut(w, "\t", control, 48));
        try std.testing.expect(w.selected() == empty and w.palette_embedded);
        try std.testing.expectEqualStrings("draft", ui.native.textField(w.input).text());
        const input = w.input;
        try std.testing.expect(broder_test_key(w.native, "\x1b", 0, 53));
        try std.testing.expect(w.input == input and w.palette_embedded and w.web() == null);
        try std.testing.expectEqualStrings("", ui.native.textField(w.input).text());
        try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
        if (getenv("BRODER_SNAPSHOT")) |path| {
            var filename: [2048]u8 = undefined;
            try snapshot(w, try std.fmt.bufPrint(&filename, "{s}.{s}-new-tab.png", .{ std.mem.span(path), @tagName(mode) }));
        }
        // Embed at the same root coordinates as the modal palette at both sizes.
        var embedded_frames: [2]o.Rect = undefined;
        for ([_]o.Size{ .{ .width = 1180, .height = 800 }, .{ .width = 680, .height = 480 } }, 0..) |size, i| {
            send(w.native, "setContentSize:", void, .{size});
            w.layout();
            try testPaletteGutter(w);
            embedded_frames[i] = send(w.root, "convertRect:fromView:", o.Rect, .{ native_ui.bounds(w.surface), w.surface });
        }
        try testTypeText(w, "about:blank");
        try std.testing.expect(broder_test_key(w.native, "\r", 0, 36));
        try std.testing.expect(w.selected() == empty);
        try std.testing.expectEqual(button, empty.cell.?.button);
        try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
        try std.testing.expect(empty.web != null and empty.observation != null);
        try std.testing.expectEqualStrings("about:blank", o.text(empty.url));
        try std.testing.expect(w.input == null and w.native_page == null and !w.palette_embedded);
        const web = empty.web;
        try w.presentPalette(true);
        try std.testing.expect(w.overlay != null);
        ui.native.textField(w.input).setText("");
        try w.search(); // Keep enough results to exercise a visible scrollbar at both sizes.
        for ([_]o.Size{ .{ .width = 1180, .height = 800 }, .{ .width = 680, .height = 480 } }, 0..) |size, i| {
            send(w.native, "setContentSize:", void, .{size});
            w.layout();
            try testPaletteGutter(w);
            const frame = send(w.root, "convertRect:fromView:", o.Rect, .{ native_ui.bounds(w.surface), w.surface });
            try std.testing.expectEqual(embedded_frames[i], frame);
        }
        try std.testing.expect(broder_test_key(w.native, "\x1b", 0, 53));
        try std.testing.expect(w.input == null and empty.web == web);
        try perform(w, .new_tab);
        try testTypeText(w, "move this draft");
        const native_tab = w.selected().?;
        try moveTab(w, w.tabs.items.len - 1);
        const moved = windows.items[windows.items.len - 1];
        defer closeWindow(moved);
        try std.testing.expect(moved.selected() == native_tab and moved.web() == null);
        try std.testing.expect(moved.palette_embedded and moved.overlay == null);
        try std.testing.expectEqualStrings("move this draft", ui.native.textField(moved.input).text());
        // Switching to a result in another window must leave this native page intact.
        try perform(w, .new_tab);
        const source_input = w.input;
        const source_tab = w.selected();
        const target_index = for (w.results.items, 0..) |result, i| {
            if (eq(result.tab, native_tab.id)) break i;
        } else return error.MissingMovedTabResult;
        w.selection = target_index;
        try w.activateResult(0);
        try std.testing.expect(w.input == source_input and w.palette_embedded and w.selected() == source_tab);
        try std.testing.expect(moved.selected() == native_tab and moved.palette_embedded);
    }
}

fn testNewWindowPalette(parent: *Window) !void {
    const parent_count = parent.tabs.items.len;
    const parent_tab = parent.selected();
    for ([_]enum { startup, new_window }{ .startup, .new_window }) |creation| {
        for ([_]bool{ true, false }) |use_return| {
            const window_count = windows.items.len;
            if (creation == .startup) {
                // The fresh-start path uses this same window constructor.
                _ = try makeWindow(null, null);
            } else {
                // Cmd+N follows the actual window/menu action, without desktop input.
                try std.testing.expect(broder_test_key(parent.native, "n", command, 45));
            }
            try std.testing.expectEqual(window_count + 1, windows.items.len);
            const created = windows.items[windows.items.len - 1];
            defer if (!created.closed) send(created.native, "performClose:", void, .{@as(Id, null)});
            try std.testing.expect(created != parent and created.input != null);
            try std.testing.expectEqual(@as(usize, 1), created.tabs.items.len);
            const empty = created.selected().?;
            try std.testing.expect(empty.web == null and empty.observation == null);
            try std.testing.expect(created.palette_embedded and created.overlay == null);
            const cell = ui.native.id(empty.cell.?.root);
            try std.testing.expect(empty.kind == .web and o.text(empty.url).len == 0);
            const address = "about:blank";
            // Real field-editor typing must filter through the native delegate;
            // neither search() nor activateResult() is called directly by this test.
            for (address) |letter| {
                const character = [_:0]u8{letter};
                try std.testing.expect(broder_test_key(created.native, &character, 0, 0));
            }
            try std.testing.expectEqualStrings(address, ui.native.textField(created.input).text());
            try std.testing.expect(eqText(created.results.items[0].action, "navigate"));
            try std.testing.expectEqualStrings("Open", created.palette_actions.?.primary_label.text());
            if (use_return) {
                try std.testing.expect(broder_test_key(created.native, "\r", 0, 36));
            } else {
                try testClick(ui.native.id(created.palette_actions.?.primary));
            }
            try std.testing.expectEqual(@as(usize, 1), created.tabs.items.len);
            try std.testing.expectEqual(@as(usize, 1), try created.store.count());
            try std.testing.expect(created.input == null and !created.store.palette);
            try std.testing.expect(created.selected() == empty and empty.web != null);
            try std.testing.expectEqual(cell, ui.native.id(empty.cell.?.root));
            try std.testing.expectEqualStrings(address, o.text(empty.url));
            try std.testing.expect(eq(try created.store.selected(), empty.id));
            const web = empty.web;
            const deadline = model.now() + 8;
            while (!eqText(send(send(web, "URL", Id, .{}), "absoluteString", Id, .{}), address) and model.now() < deadline) pump();
            try std.testing.expectEqualStrings(address, a.absolute(send(web, "URL", Id, .{})));
            try std.testing.expectEqual(parent_count, parent.tabs.items.len);
            try std.testing.expect(parent.selected() == parent_tab);
            try std.testing.expect(broder_test_desktop_isolated());
        }
    }
}

fn expectFittingTabs(w: *Window) !void {
    const width = native_ui.bounds(w.strip).size.width;
    try std.testing.expect(!send(w.strip, "isKindOfClass:", bool, .{o.cls("NSScrollView")}));
    try std.testing.expectEqual(width, native_ui.bounds(w.strip_doc).size.width);
    const tab_width = w.tabs.items[0].cell.?.root.frame().size.width;
    try std.testing.expect(tab_width > 0 and tab_width <= 234);
    var previous_right: f64 = 0;
    for (w.tabs.items, 0..) |tab, i| {
        const cell = tab.cell.?;
        const frame = cell.root.frame();
        try std.testing.expectApproxEqAbs(tab_width, frame.size.width, 0.000001);
        try std.testing.expect(frame.origin.x >= previous_right);
        try std.testing.expect(frame.origin.x + frame.size.width <= width);
        try std.testing.expectEqual(w.strip_tabs, send(ui.native.id(cell.root), "superview", Id, .{}));
        try std.testing.expectEqual(@as(isize, @intCast(i)), cell.button.tag());
        try std.testing.expectEqual(tab_width < 56, send(ui.native.id(cell.contents.title), "isHidden", bool, .{}));
        try std.testing.expectApproxEqAbs(tab_width, cell.button.view().frame().size.width, 0.000001);
        try std.testing.expect(cell.contents.title.view().frame().size.width >= 0);
        try std.testing.expect(send(send(ui.native.id(cell.root), "layer", Id, .{}), "mask", Id, .{}) == null);
        previous_right = frame.origin.x + frame.size.width;
    }
    const button = w.new_tab_button.?.view().frame();
    try std.testing.expect(button.origin.x > previous_right and button.origin.x + button.size.width <= width);
}

fn tabSnapshot(w: *Window, appearance: []const u8, name: []const u8) !void {
    const directory = getenv("BRODER_TAB_SNAPSHOTS") orelse return;
    var filename: [4096]u8 = undefined;
    const path = try std.fmt.bufPrint(&filename, "{s}/{s}-{s}.png", .{ std.mem.span(directory), appearance, name });
    try snapshotRegion(w.root, o.rect(0, 0, native_ui.bounds(w.root).size.width, 112), path);
}

extern "c" fn broder_test_tab_snapshot(Id, [*:0]const u8) bool;

fn tabGolden(w: *Window, appearance: []const u8, name: []const u8) !void {
    try tabGoldenView(w.root, appearance, name);
}

fn tabGoldenView(view: Id, appearance: []const u8, name: []const u8) !void {
    var filename: [256]u8 = undefined;
    const path = try std.fmt.bufPrint(&filename, "{s}-{s}.png\x00", .{ appearance, name });
    try std.testing.expect(broder_test_tab_snapshot(view, @ptrCast(path.ptr)));
}

extern "c" fn broder_test_layer_point_alpha(Id, f64, f64) f64;
extern "c" fn broder_test_favicon_pixels(Id, Id, f64) bool;

fn expectFaviconCenter(contents: page_contents.Contents) !void {
    const position = send(contents.icon, "position", o.Point, .{});
    const center = o.Point{ .x = tab_cell.glyph_size / 2, .y = tab_cell.glyph_size / 2 };
    try std.testing.expectEqual(center, position);
    try std.testing.expectEqual(o.Point{ .x = 0.5, .y = 0.5 }, send(contents.icon, "anchorPoint", o.Point, .{}));
    try std.testing.expectEqual(tab_cell.icon_size, native_ui.bounds(contents.icon).size.width);
    const scale = send(send(contents.icon, "valueForKeyPath:", Id, .{str("transform.scale")}), "doubleValue", f64, .{});
    try std.testing.expectApproxEqAbs(@as(f64, if (contents.loading) tab_cell.loading_scale else 1), scale, 0.000001);
    const circle = send(contents.loading_ring, "frame", o.Rect, .{});
    try std.testing.expectEqual(center, o.Point{ .x = circle.origin.x + circle.size.width / 2, .y = circle.origin.y + circle.size.height / 2 });
    try std.testing.expectEqual(contents.icon_clip, send(contents.icon, "mask", Id, .{}));
    try std.testing.expectEqual(@as(f64, 1), broder_test_layer_point_alpha(contents.icon_clip, 8, 8));
    if (contents.loading) {
        // 12-point square corners are trimmed by the circle, not resized.
        try std.testing.expect(broder_test_layer_point_alpha(contents.icon_clip, 0, 0) < 0.1);
    } else try std.testing.expectEqual(@as(f64, 1), broder_test_layer_point_alpha(contents.icon_clip, 0, 0));
}

fn expectCenteredFaviconGrowth(cell: tab_cell.Cell) !void {
    const animation = send(cell.contents.icon, "animationForKey:", Id, .{str("broder.favicon-pop")});
    try std.testing.expect(animation != null);
    try std.testing.expectEqualStrings("transform.scale", o.text(send(animation, "keyPath", Id, .{})));
    const values = send(animation, "values", Id, .{});
    try std.testing.expectEqual(@as(usize, 3), send(values, "count", usize, .{}));
    try std.testing.expectEqual(tab_cell.loading_scale, send(send(values, "objectAtIndex:", Id, .{@as(usize, 0)}), "doubleValue", f64, .{}));
    try std.testing.expect(send(send(values, "objectAtIndex:", Id, .{@as(usize, 1)}), "doubleValue", f64, .{}) > 1);
    try std.testing.expectEqual(@as(f64, 1), send(send(values, "objectAtIndex:", Id, .{@as(usize, 2)}), "doubleValue", f64, .{}));
    try std.testing.expectEqual(o.Point{ .x = tab_cell.glyph_size / 2, .y = tab_cell.glyph_size / 2 }, send(cell.contents.icon, "position", o.Point, .{}));
}

fn expectFaviconPixelGrowth(cell: tab_cell.Cell) !void {
    const animation = send(cell.contents.icon, "animationForKey:", Id, .{str("broder.favicon-pop")});
    const values = send(animation, "values", Id, .{});
    var from: f64 = tab_cell.loading_scale;
    for (0..send(values, "count", usize, .{})) |i| {
        const to = send(send(values, "objectAtIndex:", Id, .{i}), "doubleValue", f64, .{});
        // Render keyframes and intermediate scales, including the overshoot.
        try std.testing.expect(broder_test_favicon_pixels(ui.native.id(cell.contents.glyph), cell.contents.icon, (from + to) / 2));
        try std.testing.expect(broder_test_favicon_pixels(ui.native.id(cell.contents.glyph), cell.contents.icon, to));
        from = to;
    }
}

fn testTabLoading() !void {
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const w = try makeWindowWithInitial(null, null, true);
    defer closeWindow(w);
    w.dismissPalette();
    const tab = w.selected().?;
    const cell = &tab.cell.?;
    const button = cell.button;
    var buffer: [160]u8 = undefined;
    const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/tab-loading", .{port}));
    const release = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/tab-loading-release", .{port}));
    // A held subresource keeps real WebKit loading until the test releases it.
    try load(w, tab, url);
    const deadline = model.now() + 8;
    while ((!cell.contents.loading or !eqText(send(tab.web, "title", Id, .{}), "Tab loading fixture")) and model.now() < deadline) pump();
    try std.testing.expect(cell.contents.loading and send(tab.web, "isLoading", bool, .{}));
    try std.testing.expectEqual(@as(f32, 1), send(cell.contents.loading_ring, "opacity", f32, .{}));
    try std.testing.expectEqualStrings("Loading", o.text(send(ui.native.id(button), "accessibilityValue", Id, .{})));
    try std.testing.expectEqual(tab_cell.icon_size, native_ui.bounds(cell.contents.icon).size.width);
    try expectFaviconCenter(cell.contents);
    if (tab_motion.enabled()) try std.testing.expect(send(cell.contents.loading_ring, "animationForKey:", Id, .{str("broder.loading-spin")}) != null);
    _ = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{release});
    try waitForPath(tab.web, "/tab-loading");
    const settled = model.now() + 3;
    while (cell.contents.loading and model.now() < settled) pump();
    try std.testing.expect(!cell.contents.loading);
    try std.testing.expectEqual(@as(f32, 0), send(cell.contents.loading_ring, "opacity", f32, .{}));
    if (tab_motion.enabled()) {
        try expectCenteredFaviconGrowth(cell.*);
    }
    // A second tab from the same origin must use the known icon before its
    // first frame, throughout loading, and after the URL changes at commit.
    const favicon_deadline = model.now() + 8;
    while (tab.favicon == null and model.now() < favicon_deadline) pump();
    try std.testing.expect(tab.favicon != null);
    const cached_image = tab.favicon;
    const cancel_url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/tab-loading-cancel", .{port}));
    _ = try w.store.add(.web, cancel_url, false);
    try w.sync();
    const duplicate = w.tabs.items[1];
    try std.testing.expectEqual(cached_image, duplicate.favicon);
    try std.testing.expectEqual(cached_image, duplicate.cell.?.contents.image);
    const cancelled = model.now() + 8;
    while ((!duplicate.cell.?.contents.loading or !eqText(send(duplicate.web, "title", Id, .{}), "Tab cancellation fixture")) and model.now() < cancelled) pump();
    try std.testing.expect(duplicate.cell.?.contents.loading);
    try std.testing.expectEqual(cached_image, duplicate.cell.?.contents.image);
    try expectFaviconCenter(duplicate.cell.?.contents);
    // Cancellation must clear the ring too; it has no didFinish callback.
    send(duplicate.web, "stopLoading", void, .{});
    const stopped = model.now() + 3;
    while ((duplicate.cell.?.contents.loading or send(duplicate.web, "isLoading", bool, .{})) and model.now() < stopped) pump();
    try std.testing.expect(!send(duplicate.web, "isLoading", bool, .{}));
    try std.testing.expect(!duplicate.cell.?.contents.loading);
    try std.testing.expectEqual(cached_image, duplicate.cell.?.contents.image);
    try expectFaviconCenter(duplicate.cell.?.contents);
    try std.testing.expectEqual(button, cell.button);
    // WebKit-created target=_blank tabs bypass load(); their navigation action
    // must seed the same cached image before WebKit starts the popup request.
    const popup_script = try std.fmt.bufPrint(&buffer, "window.open('http://127.0.0.1:{d}/tab-loading-cancel'); 'opened'", .{port});
    const opened = try testJavaScript(tab.web, popup_script);
    o.release(opened);
    const popup_deadline = model.now() + 8;
    while (w.tabs.items.len < 3 and model.now() < popup_deadline) pump();
    try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
    const popup = w.tabs.items[1];
    try std.testing.expect(popup != tab and popup != duplicate);
    try std.testing.expectEqual(cached_image, popup.favicon);
    try std.testing.expectEqual(cached_image, popup.cell.?.contents.image);
    try w.store.close(popup.id);
    try w.sync();
    // Deterministic native pictures use the same favicon before/after loading.
    const bytes = @embedFile("fixtures/favicon.png");
    const data = send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ bytes.ptr, bytes.len });
    const image = send(send(o.cls("NSImage"), "alloc", Id, .{}), "initWithData:", Id, .{data});
    defer o.release(image);
    const old_appearance = o.retain(send(application, "appearance", Id, .{}));
    const old_current = o.retain(send(o.cls("NSAppearance"), "currentAppearance", Id, .{}));
    defer {
        send(application, "setAppearance:", void, .{old_appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{old_current});
        o.release(old_current);
        o.release(old_appearance);
    }
    for ([_][]const u8{ "dark", "light" }) |appearance_name| {
        const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, appearance_name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
        send(application, "setAppearance:", void, .{appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
        cell.selected = null;
        cell.update(0, "Loading a page", true, image, "globe");
        for ([_]bool{ true, false }) |loading| {
            cell.setLoading(loading);
            try std.testing.expectEqual(image, send(cell.contents.picture, "contents", Id, .{}));
            try expectFaviconCenter(cell.contents);
            try std.testing.expect(broder_test_favicon_pixels(ui.native.id(cell.contents.glyph), cell.contents.icon, if (loading) tab_cell.loading_scale else 1));
            if (!loading and tab_motion.enabled()) {
                try expectCenteredFaviconGrowth(cell.*);
                try expectFaviconPixelGrowth(cell.*);
            }
            try tabGoldenView(ui.native.id(cell.root), appearance_name, if (loading) "favicon-loading" else "favicon-loaded");
            try tabSnapshot(w, appearance_name, if (loading) "favicon-loading" else "favicon-loaded");
        }
        cell.update(0, "Loading a page", false, image, "globe");
        cell.setLoading(true);
        try expectFaviconCenter(cell.contents);
        try std.testing.expect(broder_test_favicon_pixels(ui.native.id(cell.contents.glyph), cell.contents.icon, tab_cell.loading_scale));
        try tabGoldenView(ui.native.id(cell.root), appearance_name, "favicon-loading-inactive");
        cell.setStyle(.filled);
        cell.update(0, "Loading a page", true, image, "globe");
        try expectFaviconCenter(cell.contents);
        try std.testing.expect(broder_test_favicon_pixels(ui.native.id(cell.contents.glyph), cell.contents.icon, tab_cell.loading_scale));
        try tabGoldenView(ui.native.id(cell.root), appearance_name, "favicon-loading-filled");
        cell.setLoading(false);
        cell.setStyle(.classic);
    }
}

fn testTabSelectionPreviews() !void {
    const directory = getenv("BRODER_SELECTION_SNAPSHOTS") orelse return;
    const w = try makeWindowWithInitial(null, null, false);
    defer send(w.native, "performClose:", void, .{@as(Id, null)});
    for ([_][]const u8{ "ChatGPT", "OpenAI Help Center" }) |title| {
        const id = try w.store.add(.web, null, false);
        try w.store.db.execute("UPDATE tabs SET title=? WHERE id=?", &.{ .{ .text = title }, value(id) });
    }
    try w.sync();
    // Assign addresses after construction so the preview never fetches remote pages.
    for (w.tabs.items, [_][]const u8{ "https://chatgpt.com", "https://help.openai.com/en" }) |tab, url| {
        o.release(tab.url);
        tab.url = o.retain(str(url));
    }
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 700, .height = 480 }});
    const caption_box = native_ui.view("BroderView", o.rect(0, 41, 700, 71));
    native_ui.add(w.root, caption_box);
    o.release(caption_box);
    const caption = ui.label(v(caption_box), .{ .frame = o.rect(20, 10, 660, 22), .font_size = 14, .weight = .medium });
    const detail = ui.label(v(caption_box), .{ .frame = o.rect(20, 36, 660, 20), .font_size = 12, .color = .secondary });
    const old_appearance = o.retain(send(application, "appearance", Id, .{}));
    const old_current = o.retain(send(o.cls("NSAppearance"), "currentAppearance", Id, .{}));
    defer {
        send(application, "setAppearance:", void, .{old_appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{old_current});
        o.release(old_current);
        o.release(old_appearance);
    }
    const Variant = struct { style: tab_cell.SelectionStyle, caption: []const u8, description: []const u8 };
    const variants = [_]Variant{
        .{ .style = .classic, .caption = "Glass · brighter selection", .description = "A frosted selected tab with quieter glass on inactive tabs." },
        .{ .style = .soft, .caption = "Soft gray · Dia-inspired", .description = "A muted gray pill, dark text, and quieter inactive tabs." },
        .{ .style = .contrast, .caption = "1 · Bright surface", .description = "A bright selected tab with dark text; inactive tabs recede." },
        .{ .style = .filled, .caption = "2 · Blue fill", .description = "A solid blue selected tab with white text." },
        .{ .style = .underline, .caption = "3 · Blue underline", .description = "A blue bottom edge identifies the selected tab." },
        .{ .style = .outline, .caption = "4 · Blue outline", .description = "A two-point blue border frames the selected tab." },
    };
    for ([_][]const u8{ "dark", "light" }) |appearance_name| {
        const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, appearance_name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
        send(application, "setAppearance:", void, .{appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
        native_ui.background(caption_box, native_ui.color("windowBackgroundColor"), 0);
        for (variants) |variant| {
            for (w.tabs.items) |tab| tab.cell.?.setStyle(variant.style);
            caption.setText(variant.caption);
            detail.setText(variant.description);
            // Capture either tab selected and exercise native selection/address hit testing.
            for ([_]usize{ 1, 0 }) |selected_index| {
                try w.store.select(w.tabs.items[selected_index].id);
                try w.sync();
                try expectFittingTabs(w);
                const selected_cell = w.tabs.items[selected_index].cell.?;
                try std.testing.expectEqual(variant.style == .underline, !send(selected_cell.indicator, "isHidden", bool, .{}));
                var filename: [4096]u8 = undefined;
                const path = try std.fmt.bufPrint(&filename, "{s}/{s}-{s}-{s}.png", .{ std.mem.span(directory), appearance_name, @tagName(variant.style), if (selected_index == 1) "right" else "left" });
                try snapshotRegion(w.root, o.rect(0, 0, 700, 112), path);
            }
        }
    }
}

fn testFittingTabs() !void {
    const w = try makeWindowWithInitial(null, null, false);
    defer send(w.native, "performClose:", void, .{@as(Id, null)});
    const titles = [_][]const u8{ "Workspace", "Documentation — native browser behavior", "Project notes", "Issues", "Pull requests", "Research — Café, 日本語, Ελληνικά" };
    for (0..24) |i| {
        const id = try w.store.add(.web, null, false);
        try w.store.db.execute("UPDATE tabs SET title=? WHERE id=?", &.{ .{ .text = titles[i % titles.len] }, value(id) });
    }
    try w.sync();
    const original = w.tabs.items[5];
    const original_button = original.cell.?.button;
    const original_web = original.web;
    const old_appearance = o.retain(send(application, "appearance", Id, .{}));
    const old_current = o.retain(send(o.cls("NSAppearance"), "currentAppearance", Id, .{}));
    defer {
        send(application, "setAppearance:", void, .{old_appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{old_current});
        o.release(old_current);
        o.release(old_appearance);
    }
    for ([_][]const u8{ "dark", "light" }) |appearance_name| {
        const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, appearance_name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
        send(application, "setAppearance:", void, .{appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
        for (w.tabs.items) |tab| tab.cell.?.selected = null;
        for ([_]f64{ 1180, 680, 1600, 1180 }) |width| {
            send(w.native, "setContentSize:", void, .{o.Size{ .width = width, .height = 480 }});
            for ([_]usize{ 0, 5, 23 }) |index| {
                try w.store.select(w.tabs.items[index].id);
                try w.sync();
                try expectFittingTabs(w);
            }
        }
        try tabSnapshot(w, appearance_name, "24-tabs");
        try tabGolden(w, appearance_name, "24-tabs");
    }
    try std.testing.expectEqual(original_button, original.cell.?.button);
    try std.testing.expectEqual(original_web, original.web);
    // Every icon-only tab remains selectable, including the final tab.
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 680, .height = 480 }});
    for (0..w.tabs.items.len) |index| {
        const tab = w.tabs.items[index];
        const cell = tab.cell.?;
        try std.testing.expect(broder_test_click(ui.native.id(cell.root), cell.root.frame().size.width - 2, 15, ui.native.id(cell.button), 0));
        try std.testing.expect(w.selected() == tab);
        w.dismissPalette();
        send(ui.native.id(cell.root), "mouseExited:", void, .{@as(Id, null)});
    }
    // Removing tabs expands every surviving cell; controls keep their identities.
    while (w.tabs.items.len > 2) {
        try w.store.close(w.tabs.items[w.tabs.items.len - 1].id);
        try w.sync();
        if (w.tabs.items.len == 12 or w.tabs.items.len == 4 or w.tabs.items.len == 2) {
            for ([_][]const u8{ "dark", "light" }) |appearance_name| {
                const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, appearance_name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
                send(application, "setAppearance:", void, .{appearance});
                send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
                for (w.tabs.items) |tab| tab.cell.?.selected = null;
                try w.sync();
                for ([_]f64{ 680, 1180 }) |width| {
                    send(w.native, "setContentSize:", void, .{o.Size{ .width = width, .height = 480 }});
                    try expectFittingTabs(w);
                    var name: [80]u8 = undefined;
                    const label = try std.fmt.bufPrint(&name, "{d}-tabs-{d:.0}pt", .{ w.tabs.items.len, width });
                    try tabSnapshot(w, appearance_name, label);
                    try tabGolden(w, appearance_name, label);
                }
            }
        }
    }
    try std.testing.expectEqual(@as(f64, 234), w.tabs.items[0].cell.?.root.frame().size.width);
    // The close target and New Tab work after all fitting transitions.
    try testClick(ui.native.id(w.tabs.items[0].cell.?.close));
    try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    try testClick(ui.native.id(w.new_tab_button.?));
    try std.testing.expect(w.input != null and w.palette_embedded);
    w.dismissPalette();
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testTabOpening() !void {
    const w = try makeWindowWithInitial(null, null, false);
    defer closeWindow(w);
    const source = o.retain(try w.store.add(.history, null, true));
    defer o.release(source);
    _ = try w.store.add(.settings, null, false);
    try w.sync();
    const neighbor = w.tabs.items[1];
    const button = neighbor.cell.?.button;
    const old_x = neighbor.cell.?.root.frame().origin.x;
    // With spare room, inserting after the source moves its neighbor a full tab.
    _ = try w.addLinkTab(source, null, false);
    try w.sync();
    const added = w.tabs.items[1];
    try std.testing.expect(w.tabs.items[2] == neighbor);
    try std.testing.expectEqual(button, neighbor.cell.?.button);
    try std.testing.expectApproxEqAbs(old_x + 239, neighbor.cell.?.root.frame().origin.x, 0.00001);
    try expectFittingTabs(w);
    if (tab_motion.enabled()) {
        const layer = send(ui.native.id(added.cell.?.root), "layer", Id, .{});
        const expansion = send(layer, "animationForKey:", Id, .{str("broder.tab-size")});
        try std.testing.expect(expansion != null);
        try std.testing.expectEqual(tab_cell.opening_width, send(send(expansion, "fromValue", Id, .{}), "rectValue", o.Rect, .{}).size.width);
        try std.testing.expectEqual(@as(f64, 234), send(send(expansion, "toValue", Id, .{}), "rectValue", o.Rect, .{}).size.width);
        const icon_layer = send(ui.native.id(added.cell.?.contents.glyph), "layer", Id, .{});
        const icon_appear = send(icon_layer, "animationForKey:", Id, .{str("broder.tab-appear")});
        try std.testing.expect(icon_appear != null);
        const reveal = send(added.cell.?.contents.title_mask, "animationForKey:", Id, .{str("broder.tab-title-reveal")});
        try std.testing.expect(reveal != null);
        try std.testing.expectEqual(@as(f64, 0), send(send(reveal, "fromValue", Id, .{}), "doubleValue", f64, .{}));
        try std.testing.expect(send(reveal, "beginTime", f64, .{}) > 0);
        try std.testing.expectEqual(o.Point{}, send(added.cell.?.contents.title_mask, "anchorPoint", o.Point, .{}));
        const neighbor_layer = send(ui.native.id(neighbor.cell.?.root), "layer", Id, .{});
        try std.testing.expect(send(neighbor_layer, "animationForKey:", Id, .{str("broder.tab-position")}) != null);
    }
    // Metadata updates must preserve the in-flight insertion and title animations.
    w.updateTabMetadata(added);
    if (tab_motion.enabled()) try std.testing.expect(send(added.cell.?.contents.title_mask, "animationForKey:", Id, .{str("broder.tab-title-reveal")}) != null);
    try std.testing.expectEqual(@as(f64, 234), added.cell.?.root.frame().size.width);
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testTabInsertion() !void {
    const w = try makeWindowWithInitial(null, null, false);
    defer send(w.native, "performClose:", void, .{@as(Id, null)});
    for (0..12) |i| {
        const id = try w.store.add(.web, null, false);
        var title: [160]u8 = undefined;
        const text = try std.fmt.bufPrint(&title, "Tab {d} — a long article title about native browser behavior", .{i + 1});
        try w.store.db.execute("UPDATE tabs SET title=? WHERE id=?", &.{ .{ .text = text }, value(id) });
    }
    try w.sync();
    const source = w.tabs.items[5];
    const next = w.tabs.items[6];
    try load(w, source, a.url("about:blank"));
    const source_web = source.web;
    const source_button = source.cell.?.button;
    const old_appearance = o.retain(send(application, "appearance", Id, .{}));
    const old_current = o.retain(send(o.cls("NSAppearance"), "currentAppearance", Id, .{}));
    defer {
        send(application, "setAppearance:", void, .{old_appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{old_current});
        o.release(old_current);
        o.release(old_appearance);
    }
    const caption_box = native_ui.view("BroderView", o.rect(0, 41, 1180, 71));
    native_ui.add(w.root, caption_box);
    o.release(caption_box);
    const caption = ui.label(v(caption_box), .{ .frame = o.rect(20, 10, 1100, 22), .font_size = 14, .weight = .medium });
    const detail = ui.label(v(caption_box), .{ .frame = o.rect(20, 36, 1100, 20), .font_size = 12, .color = .secondary });
    for ([_][]const u8{ "dark", "light" }) |appearance_name| {
        const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, appearance_name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
        send(application, "setAppearance:", void, .{appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
        native_ui.background(caption_box, native_ui.color("windowBackgroundColor"), 0);
        for (w.tabs.items) |tab| tab.cell.?.selected = null;
        const Case = struct { name: []const u8, width: f64 };
        for ([_]Case{
            .{ .name = "narrow", .width = 680 },
            .{ .name = "normal", .width = 1180 },
            .{ .name = "wide", .width = 1800 },
        }) |case| {
            try w.store.select(source.id);
            try w.sync();
            send(w.native, "setContentSize:", void, .{o.Size{ .width = case.width, .height = 480 }});
            try expectFittingTabs(w);
            var name: [80]u8 = undefined;
            var description: [200]u8 = undefined;
            caption.setText(try std.fmt.bufPrint(&description, "Before opening links · selected tab {s}", .{case.name}));
            detail.setText("The sixth tab is the source; new links will be inserted immediately after its group.");
            try tabSnapshot(w, appearance_name, try std.fmt.bufPrint(&name, "insert-{s}-before", .{case.name}));
            const first_menu = broder_test_context_menu(source.web, null, a.url("about:blank#first"), false);
            defer o.release(first_menu);
            send(first_menu, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
            try std.testing.expectEqual(@as(usize, 13), w.tabs.items.len);
            const first = w.tabs.items[6];
            if (tab_motion.enabled()) {
                const root_layer = send(ui.native.id(first.cell.?.root), "layer", Id, .{});
                const expansion = send(root_layer, "animationForKey:", Id, .{str("broder.tab-size")});
                try std.testing.expect(expansion != null);
                const from = send(send(expansion, "fromValue", Id, .{}), "rectValue", o.Rect, .{});
                try std.testing.expectApproxEqAbs(@min(tab_cell.opening_width, first.cell.?.root.frame().size.width), from.size.width, 0.00001);
                try std.testing.expect(send(first.cell.?.contents.title_mask, "animationForKey:", Id, .{str("broder.tab-title-reveal")}) != null);
            }
            try std.testing.expectEqualStrings("about:blank#first", o.text(first.url));
            try std.testing.expect(w.tabs.items[7] == next);
            try expectFittingTabs(w);
            const second_menu = broder_test_context_menu(source.web, null, a.url("about:blank#second"), false);
            defer o.release(second_menu);
            send(second_menu, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
            try std.testing.expectEqual(@as(usize, 14), w.tabs.items.len);
            const second = w.tabs.items[7];
            try std.testing.expect(w.tabs.items[6] == first and w.tabs.items[8] == next);
            try std.testing.expectEqualStrings("about:blank#second", o.text(second.url));
            try std.testing.expect(w.selected() == source);
            try std.testing.expectEqual(source_web, source.web);
            try std.testing.expectEqual(source_button, source.cell.?.button);
            try expectFittingTabs(w);
            try expectFittingTabs(w);
            first.cell.?.contents.title.setText("First opened link — stays first");
            second.cell.?.contents.title.setText("Second opened link — follows first");
            caption.setText(try std.fmt.bufPrint(&description, "After two links · equal widths in a {s} window", .{case.name}));
            detail.setText("Order: source → first link → second link → original neighbor. Selection stays on the source.");
            try tabSnapshot(w, appearance_name, try std.fmt.bufPrint(&name, "insert-{s}-after", .{case.name}));
            try w.store.close(second.id);
            try w.store.close(first.id);
            try w.sync();
        }
    }
    // Command-click and popup delegates must use the originating WebKit tab,
    // even after a different tab becomes selected.
    try std.testing.expect(broder_test_link_policy(source.web, a.url("about:blank#command"), command));
    const first = w.tabs.items[6];
    try std.testing.expectEqualStrings("about:blank#command", o.text(first.url));
    try std.testing.expect(w.selected() == source);
    try w.store.select(w.tabs.items[0].id);
    try w.sync();
    try std.testing.expect(broder_test_link_policy(source.web, a.url("about:blank#foreground"), command | shift));
    try std.testing.expectEqualStrings("about:blank#foreground", o.text(w.tabs.items[7].url));
    try std.testing.expect(w.selected() == w.tabs.items[7]);
    const configuration = o.new("WKWebViewConfiguration");
    defer o.release(configuration);
    const popup = send(delegate, "webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:", Id, .{ source.web, configuration, @as(Id, null), @as(Id, null) });
    try std.testing.expect(popup != null and w.tabs.items[8].web == popup);
    try std.testing.expect(w.tabs.items[6] == first and w.tabs.items[9] == next);
    try std.testing.expectEqualStrings(o.text(source.id), o.text(try w.store.db.string("SELECT source_tab_id FROM tab_sources WHERE tab_id=?", &.{value(w.tabs.items[8].id)})));

    // Keystrokes belong to this window, not the global active-window fallback.
    const other = active().?;
    try std.testing.expect(other != w);
    const other_selected = other.selected();
    try w.store.select(w.tabs.items[w.tabs.items.len - 1].id);
    try w.sync();
    _ = send(w.native, "makeFirstResponder:", bool, .{w.web()});
    try std.testing.expect(try testShortcut(w, "\t", control, 48));
    try std.testing.expect(w.selected() == w.tabs.items[0]);
    try std.testing.expect(try testShortcut(w, "\x19", control | shift, 48));
    try std.testing.expect(w.selected() == w.tabs.items[w.tabs.items.len - 1]);
    try std.testing.expect(try testShortcut(w, "}", command | shift, 30));
    try std.testing.expect(w.selected() == w.tabs.items[0]);
    try std.testing.expect(try testShortcut(w, "{", command | shift, 33));
    try std.testing.expect(w.selected() == w.tabs.items[w.tabs.items.len - 1]);
    try w.presentPalette(false);
    try std.testing.expect(try testShortcut(w, "]", command | shift, 30));
    try std.testing.expect(w.selected() == w.tabs.items[0]);
    try std.testing.expect(w.store.palette and w.palette_embedded and w.overlay == null);
    try std.testing.expect(try testShortcut(w, "[", command | shift, 33));
    try std.testing.expect(w.selected() == w.tabs.items[w.tabs.items.len - 1]);
    try std.testing.expect(other.selected() == other_selected);
    while (w.tabs.items.len > 1) {
        try w.store.close(w.tabs.items[0].id);
        try w.sync();
    }
    try std.testing.expect(try testShortcut(w, "\t", control, 48));
    try std.testing.expect(try testShortcut(w, "{", command | shift, 33));
    try std.testing.expect(w.selected() == w.tabs.items[0]);
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_link_policy(Id, Id, usize) bool;
extern "c" fn broder_test_playback_probe(Id) Id;
extern "c" fn broder_test_playback_ticks(Id) usize;

fn testPlayingVideo(w: *Window, port: c_int) !Id {
    const tab = w.selected().?;
    w.ensureWebView(tab);
    const probe = broder_test_playback_probe(tab.web);
    errdefer o.release(probe);
    var buffer: [128]u8 = undefined;
    try load(w, tab, a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/playback", .{port})));
    try w.sync();
    try waitForPath(tab.web, "/playback");
    o.release(try testJavaScript(tab.web, "video.volume=0.01; video.play().catch(e => window.playbackError=String(e)); true"));
    const deadline = model.now() + 10;
    while (model.now() < deadline) {
        const result = try testJavaScript(tab.web, "!video.paused && video.currentTime > 0.1 && video.videoWidth > 0");
        const playing = send(result, "boolValue", bool, .{});
        o.release(result);
        if (playing and send(tab.web, "_isPlayingAudio", bool, .{}) and broder_test_playback_ticks(probe) > 1) return probe;
        pump();
    }
    return error.VideoDidNotStart;
}

test "direct video URLs play inline and support context downloads" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    download_manager = .{ .db = database.?, .delegate = delegate, .changed = downloadsChanged, .progress_changed = downloadsProgressChanged };
    defer {
        download_manager.?.deinit();
        download_manager = null;
    }
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        w.dismissPalette();
        try w.store.db.setSetting("downloads.directory", a.absolute(directory));
        var buffer: [160]u8 = undefined;
        const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/playback.mp4", .{port}));
        const tab = w.selected().?;
        try load(w, tab, url);
        try w.sync();
        try waitForPath(tab.web, "/playback.mp4");
        try testWaitScript(tab.web, "!!document.querySelector('video') && document.querySelector('video').videoWidth > 0");
        try testWaitScript(tab.web, "!document.querySelector('video').paused && document.querySelector('video').currentTime > 0.1");
        try std.testing.expect(w.selected() == tab);
        try testWaitScript(tab.web, "document.querySelector('video').controls");
        // Exercise the same real WKDownload and delegate callback used by
        // WebKit's preserved Download Video context-menu action.
        try std.testing.expect(broder_test_context_download(tab.web, url));
        const deadline = model.now() + 10;
        while (try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}) == 0 and model.now() < deadline) pump();
        try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}));
        const destination = a.url(o.text(try w.store.db.string("SELECT destination FROM downloads WHERE status='completed'", &.{})));
        const saved = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{destination});
        const original = send(o.cls("NSData"), "dataWithContentsOfFile:", Id, .{str("test/fixtures/playback.mp4")});
        try std.testing.expect(saved != null and send(saved, "isEqualToData:", bool, .{original}));
        try std.testing.expectEqualStrings("/playback.mp4", o.text(send(send(tab.web, "URL", Id, .{}), "path", Id, .{})));
        try w.store.db.execute("DELETE FROM settings WHERE key='downloads.directory'", &.{});
    }
}

test "closing playing tabs and windows stops media and renderer activity" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        for (0..3) |route| {
            const w = try makeWindowMode(null, null, true, mode, null);
            defer closeWindow(w);
            const probe = try testPlayingVideo(w, port);
            defer o.release(probe);
            const tab = w.selected().?;
            // A snapshot, inspector, native event, or another client may still
            // retain the view. Closing must dispose of the page independently.
            const web = o.retain(tab.web);
            defer o.release(web);
            defer send(web, "_close", void, .{}); // Stop the fixture even on regression failure.
            if (route == 0) {
                try std.testing.expect(try testShortcut(w, "w", command, 13));
            } else if (route == 1) {
                _ = try w.store.add(.web, a.url("about:blank#survivor"), true);
                try w.sync();
                try testClick(ui.native.id(tab.cell.?.close));
                try std.testing.expect(w.tabs.items.len == 1);
                const alive = try testJavaScript(w.web(), "'alive'");
                defer o.release(alive);
                try std.testing.expectEqualStrings("alive", o.text(alive));
            } else {
                send(w.native, "performClose:", void, .{@as(Id, null)});
                try std.testing.expect(w.closed);
            }
            // Allow already-delivered IPC to drain, then observe a full second.
            const drain = model.now() + 0.2;
            while (model.now() < drain) pump();
            const ticks = broder_test_playback_ticks(probe);
            const deadline = model.now() + 1;
            while (model.now() < deadline) pump();
            try std.testing.expectEqual(ticks, broder_test_playback_ticks(probe));
            try std.testing.expect(send(web, "_isClosed", bool, .{}));
            try std.testing.expect(!send(web, "_isPlayingAudio", bool, .{}));
            var evaluation = Evaluation{};
            broder_evaluate(web, str("'still running'"), &evaluation, evaluated);
            const evaluated_by = model.now() + 5;
            while (!evaluation.done and model.now() < evaluated_by) pump();
            defer o.release(evaluation.result);
            try std.testing.expect(evaluation.done and evaluation.failed);
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_gpu_connection_count(Id, ?*anyopaque, *const fn (?*anyopaque, isize) callconv(.c) void) void;
const ConnectionCount = struct {
    done: bool = false,
    value: isize = -1,
    fn counted(context: ?*anyopaque, connections: isize) callconv(.c) void {
        const self: *ConnectionCount = @ptrCast(@alignCast(context.?));
        self.* = .{ .done = true, .value = connections };
    }
};
fn testVideoTime(web: Id) !f64 {
    const result = try testJavaScript(web, "video.error ? -1 : video.currentTime");
    defer o.release(result);
    return send(result, "doubleValue", f64, .{});
}

test "recycling the GPU process keeps pages and playback running" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const w = try makeWindowMode(null, null, true, .regular, null);
    defer closeWindow(w);
    const probe = try testPlayingVideo(w, port);
    defer o.release(probe);
    const tab = w.selected().?;

    var views: std.ArrayList(Id) = .empty;
    defer views.deinit(alloc);
    collectWebViews(&views);
    try std.testing.expect(std.mem.indexOfScalar(Id, views.items, tab.web) != null);
    try std.testing.expect(gpu_process.busy(views.items));

    // Without a leak, every connection belongs to a web process WebKit counts.
    // Pages closed by earlier tests may take a moment to disconnect.
    var count = ConnectionCount{};
    const settled_by = model.now() + 10;
    while (model.now() < settled_by) {
        count = .{};
        broder_gpu_connection_count(tab.web, &count, ConnectionCount.counted);
        const counted_by = model.now() + 5;
        while (!count.done and model.now() < counted_by) pump();
        try std.testing.expect(count.done);
        if (count.value >= 1 and count.value <= gpu_process.webProcesses().?) break;
        pump();
    }
    try std.testing.expect(count.value >= 1);
    try std.testing.expect(count.value <= gpu_process.webProcesses().?);

    const page_process = send(tab.web, "_webProcessIdentifier", c_int, .{});
    const before = gpu_process.gpuProcess(tab.web) orelse return error.NoGPUProcess;
    try std.testing.expect(gpu_process.recycle(tab.web));
    const relaunched_by = model.now() + 10;
    while (model.now() < relaunched_by) {
        if (gpu_process.gpuProcess(tab.web)) |pid| if (pid != before) break;
        pump();
    }
    const after = gpu_process.gpuProcess(tab.web) orelse return error.NoGPUProcess;
    try std.testing.expect(after != before);
    // The page keeps its web process and its media element recovers.
    try std.testing.expectEqual(page_process, send(tab.web, "_webProcessIdentifier", c_int, .{}));
    // The fixture loops, so require playback to advance rather than grow.
    const settle = model.now() + 2;
    while (model.now() < settle) pump();
    const resumed = try testVideoTime(tab.web);
    const later_by = model.now() + 0.5;
    while (model.now() < later_by) pump();
    const later = try testVideoTime(tab.web);
    try std.testing.expect(resumed >= 0 and later >= 0 and later != resumed);
    const playing = try testJavaScript(tab.web, "!video.paused && !video.error");
    defer o.release(playing);
    try std.testing.expect(send(playing, "boolValue", bool, .{}));
    try std.testing.expect(broder_test_desktop_isolated());
}

test "closing a tab recycles a leaking GPU process once playback stops" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const saved = gpu_process.policy;
    defer gpu_process.policy = saved;
    defer gpu_process.enabled = false;
    // Without YouTube, treat every connection as stale. Only a busy tab defers.
    gpu_process.policy = .{ .soft = 0, .hard = std.math.maxInt(usize), .cooldown = 0, .recheck = 0.2 };
    gpu_process.enabled = true;
    const w = try makeWindowMode(null, null, true, .regular, null);
    defer closeWindow(w);
    const probe = try testPlayingVideo(w, port);
    defer o.release(probe);
    const survivor = w.selected().?;
    const closing_id = try w.store.add(.web, a.url("about:blank#closing"), true);
    try w.sync();
    const closing_tab = w.selected().?;
    try std.testing.expect(eq(closing_tab.id, closing_id));
    w.ensureWebView(closing_tab);
    const rendered = try testJavaScript(closing_tab.web, "document.body.style.background='red'; 1");
    o.release(rendered);
    const before = gpu_process.gpuProcess(survivor.web) orelse return error.NoGPUProcess;
    try w.store.close(closing_id);
    try w.sync();
    try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    // The check runs, but waits while the surviving tab plays audio.
    try std.testing.expect(send(survivor.web, "_isPlayingAudio", bool, .{}));
    const deferred_until = model.now() + gpu_process.check_delay + 1.5;
    while (model.now() < deferred_until) pump();
    try std.testing.expect(send(survivor.web, "_isPlayingAudio", bool, .{}));
    try std.testing.expectEqual(before, gpu_process.gpuProcess(survivor.web).?);
    // Once playback stops, a recheck recycles without another tab closing.
    o.release(try testJavaScript(survivor.web, "video.pause(); true"));
    const recycled_by = model.now() + 10;
    while (model.now() < recycled_by) {
        if (gpu_process.gpuProcess(survivor.web)) |pid| if (pid != before) break;
        pump();
    }
    const after = gpu_process.gpuProcess(survivor.web) orelse return error.NoGPUProcess;
    try std.testing.expect(after != before);
    const alive = try testJavaScript(survivor.web, "'alive'");
    defer o.release(alive);
    try std.testing.expectEqualStrings("alive", o.text(alive));
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_context_menu(Id, Id, Id, bool) Id;

fn testAudioIndicator(tab: *Tab, playing: bool) !void {
    const deadline = model.now() + 8;
    while ((tab.cell.?.contents.playing_audio != playing or send(tab.web, "_isPlayingAudio", bool, .{}) != playing) and model.now() < deadline) pump();
    try std.testing.expectEqual(playing, send(tab.web, "_isPlayingAudio", bool, .{}));
    try std.testing.expectEqual(playing, tab.cell.?.contents.playing_audio);
    try std.testing.expectEqual(!playing, send(ui.native.id(tab.cell.?.contents.audio), "isHidden", bool, .{}));
    try std.testing.expectEqualStrings(if (playing) "Playing audio" else "", o.text(send(ui.native.id(tab.cell.?.button), "accessibilityValue", Id, .{})));
}

test "tab audio indicator follows real playback in background and moved tabs" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        try std.testing.expect(!w.selected().?.cell.?.contents.playing_audio);
        const probe = try testPlayingVideo(w, port);
        defer o.release(probe);
        const tab = w.selected().?;
        try testAudioIndicator(tab, true);
        const cell = &tab.cell.?;
        for ([_]f64{ 234, 90, 56, 50, 24, 8 }) |width| {
            cell.layout(.{ .count = 1, .width = width, .gap = 0 }, false);
            const audio = cell.contents.audio.frame();
            const glyph = cell.contents.glyph.frame();
            const close = cell.close.view().frame();
            try std.testing.expect(audio.origin.x >= glyph.origin.x + glyph.size.width);
            try std.testing.expect(audio.origin.x >= close.origin.x + close.size.width);
            try std.testing.expect(audio.origin.x + audio.size.width <= width);
            // The speaker is decoration: clicking its slot still selects the tab,
            // and hovering the close slot must not hide it.
            const root = ui.native.id(cell.root);
            const frame = cell.root.frame();
            const hit = send(root, "hitTest:", Id, .{o.Point{ .x = frame.origin.x + audio.origin.x + audio.size.width / 2, .y = frame.origin.y + 15 }});
            try std.testing.expect(hit == ui.native.id(cell.button));
            try std.testing.expect(!send(ui.native.id(cell.contents.audio), "isHidden", bool, .{}));
            send(root, "mouseExited:", void, .{@as(Id, null)});
            if (width >= 90) {
                const title = cell.contents.title.view().frame();
                try std.testing.expect(title.origin.x + title.size.width < audio.origin.x);
            }
        }
        w.layoutTabs();
        if (getenv("BRODER_SNAPSHOT")) |path| {
            var buffer: [1024]u8 = undefined;
            try snapshotRegion(w.root, o.rect(0, 0, native_ui.bounds(w.root).size.width, 50), try std.fmt.bufPrint(&buffer, "{s}.{s}-audio.png", .{ std.mem.span(path), @tagName(mode) }));
        }
        _ = try w.store.add(.web, a.url("about:blank#silent"), true);
        try w.sync();
        try std.testing.expect(!w.selected().?.cell.?.contents.playing_audio);
        try testAudioIndicator(tab, true);
        // No explicit render/sync calls: each transition must arrive through KVO.
        for ([_]struct { script: []const u8, playing: bool }{
            .{ .script = "video.pause(); true", .playing = false },
            .{ .script = "video.play(); true", .playing = true },
            .{ .script = "video.muted=true; true", .playing = false },
            .{ .script = "video.muted=false; true", .playing = true },
            .{ .script = "video.volume=0; true", .playing = false },
            // WebKit can suspend silent video in an unordered/background view.
            .{ .script = "video.pause(); video.volume=0.01; video.play(); true", .playing = true },
            .{ .script = "video.loop=false; video.currentTime=video.duration-0.1; true", .playing = false },
            .{ .script = "video.loop=true; video.currentTime=0; video.play(); true", .playing = true },
        }) |transition| {
            errdefer {
                const state = testJavaScript(tab.web, "JSON.stringify({paused:video.paused,muted:video.muted,time:video.currentTime,ended:video.ended,error:window.playbackError})") catch null;
                defer o.release(state);
                std.debug.print("Audio transition failed ({s}): {s}; state={s}\n", .{ @tagName(mode), transition.script, o.text(state) });
            }
            o.release(try testJavaScript(tab.web, transition.script));
            try testAudioIndicator(tab, transition.playing);
        }
        try moveTab(w, 0);
        const moved = forWeb(tab.web).?.window;
        defer closeWindow(moved);
        try std.testing.expect(moved != w and moved.mode == mode);
        try testAudioIndicator(tab, true);
        o.release(try testJavaScript(tab.web, "video.pause(); true"));
        try testAudioIndicator(tab, false);
        // Web Audio has no <audio>/<video> play event; the native state must
        // still identify it, including when the context belongs to a subframe.
        o.release(try testJavaScript(tab.web,
            \\window.frame=document.createElement('iframe'); document.body.append(frame);
            \\window.audioContext=new frame.contentWindow.AudioContext();
            \\window.osc=audioContext.createOscillator(); window.gain=audioContext.createGain();
            \\gain.gain.value=0.001; osc.connect(gain).connect(audioContext.destination);
            \\osc.start(); audioContext.resume(); true
        ));
        try testAudioIndicator(tab, true);
        try load(moved, tab, a.url("about:blank#navigated"));
        try waitForPath(tab.web, "");
        try std.testing.expectEqualStrings("about:blank#navigated", a.absolute(send(tab.web, "URL", Id, .{})));
        try testAudioIndicator(tab, false);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_context_media_menu(Id, Id, Id, Id, Id, isize, bool) Id;
extern "c" fn broder_test_clipboard_install(bool) void;
extern "c" fn broder_test_inspector_guard_ready() bool;
extern "c" fn broder_test_inspector_presentation_attempted() bool;

fn testWaitScript(web: Id, expression: []const u8) !void {
    const deadline = model.now() + 10;
    while (model.now() < deadline) {
        const result = testJavaScript(web, expression) catch {
            pump();
            continue;
        };
        defer o.release(result);
        if (send(result, "boolValue", bool, .{})) return;
        pump();
    }
    std.debug.print("Internal page timed out: {s}\n", .{expression});
    return error.InternalPageTimeout;
}
fn testInternalRequest(web: Id, method: []const u8, params: []const u8) !Id {
    try testWaitScript(web, "typeof window.__broderDocument === 'string' && typeof window.__broderChanged === 'function'");
    // Test inputs here are source-controlled JSON or decimal visit IDs.
    var buffer: [4096]u8 = undefined;
    const script = try std.fmt.bufPrint(&buffer, "window.testReply=null;webkit.messageHandlers.broder.postMessage({{version:1,id:'native-test',document:window.__broderDocument,method:'{s}',params:{s}}}).then(r=>window.testReply=r,e=>window.testReply={{error:{{message:String(e)}}}});true", .{ method, params });
    o.release(try testJavaScript(web, script));
    try testWaitScript(web, "window.testReply !== null");
    const reply = try testJavaScript(web, "window.testReply");
    defer o.release(reply);
    if (j.get(reply, "error") != null) {
        std.debug.print("Internal request {s}: {s}\n", .{ method, o.text(send(j.get(reply, "error"), "description", Id, .{})) });
        return error.InternalRequestFailed;
    }
    return o.retain(j.get(reply, "result"));
}
fn testOpenHistory(w: *Window, visit: i64) !void {
    try perform(w, .history);
    var buffer: [64]u8 = undefined;
    o.release(try testInternalRequest(w.web(), "history.open", try std.fmt.bufPrint(&buffer, "{{\"id\":\"{d}\"}}", .{visit})));
}

test "page controls relinquish focus for tab switches and the command palette" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    const tab = w.selected().?;
    w.ensureWebView(tab);
    w.dismissPalette();
    const web = tab.web;
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Transient controls</title>" ++
        "<select id=select><option>Original</option><option>Other</option></select>" ++
        "<input id=input list=choices value=Original><datalist id=choices><option value=Original><option value=Other></datalist>" ++
        "<iframe sandbox=allow-scripts srcdoc=\"<input id=child list=choices value=Original><datalist id=choices><option value=Original></datalist><script>onmessage=()=>{child.focus();parent.postMessage('focused','*')};child.onblur=()=>parent.postMessage('blurred','*')</script>\"></iframe>" ++
        "<script>window.events=[];addEventListener('message',e=>events.push(e.data));</script>"), a.url("https://controls.broder.test/") });
    try testWaitScript(web, "document.title === 'Transient controls' && document.readyState === 'complete'");
    try w.sync();
    for ([_][]const u8{ "select", "input" }) |id| {
        var buffer: [512]u8 = undefined;
        const focus = try std.fmt.bufPrint(&buffer, "document.getElementById('{s}').focus(); document.activeElement.id === '{s}'", .{ id, id });
        const focused = try testJavaScript(web, focus);
        defer o.release(focused);
        try std.testing.expect(send(focused, "boolValue", bool, .{}));
        try w.presentPalette(false);
        try testWaitScript(web, "document.activeElement === document.body");
        try std.testing.expect(w.input != null and w.overlay != null);
        try std.testing.expect(send(w.native, "firstResponder", Id, .{}) != web);
        w.dismissPalette();

        o.release(try testJavaScript(web, focus));
        const other = try w.store.add(.web, null, true);
        try w.sync();
        try testWaitScript(web, "document.activeElement === document.body");
        try std.testing.expect(send(web, "isHidden", bool, .{}));
        try w.store.select(tab.id);
        try w.store.close(other);
        try w.sync();
        try std.testing.expect(w.web() == web);
        try testWaitScript(web, "select.value === 'Original' && input.value === 'Original'");
    }
    // An opaque-origin frame cannot be reached through the main document's JS.
    o.release(try testJavaScript(web, "document.querySelector('iframe').contentWindow.postMessage('focus','*'); true"));
    try testWaitScript(web, "events.includes('focused')");
    try w.presentPalette(false);
    try testWaitScript(web, "events.includes('blurred')");
    try std.testing.expect(broder_test_desktop_isolated());
}

test "page focus after loading keeps the command palette focused" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    const tab = w.selected().?;
    const pages = [_][]const u8{
        // Autofocus processed once the document finishes parsing.
        "<!doctype html><title>Loaded</title><input id=field autofocus>",
        // A script focusing a field after the load event.
        "<!doctype html><title>Loaded</title><input id=field><script>addEventListener('load',()=>setTimeout(()=>field.focus(),200))</script>",
        // window.focus() before focusing the field, as some sign-in pages do.
        "<!doctype html><title>Loaded</title><input id=field><script>addEventListener('load',()=>setTimeout(()=>{window.focus();field.focus()},200))</script>",
    };
    const focused = "document.readyState === 'complete' && document.activeElement && document.activeElement.id === 'field'";
    for (pages) |page| for ([_]bool{ true, false }) |new_tab| {
        w.ensureWebView(tab);
        const web = tab.web;
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(page), a.url("https://focus.broder.test/") });
        try w.sync();
        _ = send(w.native, "makeFirstResponder:", bool, .{web});
        // Use the real shortcuts while the page is still loading: Command-T
        // hides this tab behind a new one, Command-K covers the visible page.
        try std.testing.expect(try testShortcut(w, if (new_tab) "t" else "k", command, if (new_tab) 17 else 40));
        try std.testing.expect(w.input != null and w.palette_embedded == new_tab);
        const editor = send(w.input, "currentEditor", Id, .{});
        try std.testing.expect(editor != null and send(w.native, "firstResponder", Id, .{}) == editor);
        try testWaitScript(web, focused);
        const deadline = model.now() + 0.5;
        while (model.now() < deadline) pump();
        try std.testing.expect(send(w.native, "firstResponder", Id, .{}) == editor);
        try std.testing.expect(send(w.input, "currentEditor", Id, .{}) == editor);
        if (new_tab) {
            try w.store.close(try w.store.selected());
            try w.store.select(tab.id);
            try w.sync();
        } else w.dismissPalette();
        // Returning to the page gives its focused field the keyboard again.
        try std.testing.expect(w.input == null and w.web() == web);
        try std.testing.expect(send(w.native, "firstResponder", Id, .{}) == web);
        try testWaitScript(web, focused);
    };
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testJavaScript(web: Id, script: []const u8) !Id {
    var evaluation = Evaluation{};
    broder_evaluate(web, str(script), &evaluation, evaluated);
    const deadline = model.now() + 8;
    while (!evaluation.done and model.now() < deadline) pump();
    try std.testing.expect(evaluation.done and !evaluation.failed);
    return evaluation.result;
}

extern "c" fn broder_test_key_fallback_install(Id) void;
extern "c" fn broder_test_key_fallback_count() usize;
extern "c" fn broder_test_key_fallback_remove() void;
extern "c" fn broder_test_key_up(Id, [*:0]const u8, usize, u16) bool;

test "recently closed windows share the reopen shortcut and appear in menu and palette" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    const extra = try makeWindow(null, null);
    _ = try extra.store.add(.web, a.url("about:blank#second"), true);
    try extra.sync();
    const selected = o.retain(try extra.store.selected());
    defer o.release(selected);
    send(extra.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(extra.closed);
    const file = send(send(send(application, "mainMenu", Id, .{}), "itemWithTitle:", Id, .{str("File")}), "submenu", Id, .{});
    const shared = send(file, "itemWithTitle:", Id, .{str("Reopen Last Closed")});
    try std.testing.expect(shared != null);
    try std.testing.expectEqualStrings("t", o.text(send(shared, "keyEquivalent", Id, .{})));
    try std.testing.expectEqual(command | shift, send(shared, "keyEquivalentModifierMask", usize, .{}));
    try std.testing.expect(send(file, "itemWithTitle:", Id, .{str("Reopen Closed Tab")}) != null);
    try std.testing.expect(send(file, "itemWithTitle:", Id, .{str("Reopen Closed Window")}) != null);
    const recently_closed_tab = try w.store.add(.web, a.url("about:blank#recent"), true);
    try w.store.close(recently_closed_tab);
    try w.sync();
    try std.testing.expect(try testShortcut(w, "T", command | shift, 17));
    try std.testing.expectEqualStrings("about:blank#recent", o.text(try w.store.db.string("SELECT url FROM tabs WHERE id=?", &.{value(try w.store.selected())})));
    try std.testing.expect(try testShortcut(w, "T", command | shift, 17));
    const restored = windows.items[windows.items.len - 1];
    try std.testing.expect(restored != extra and !restored.closed);
    try std.testing.expectEqual(@as(usize, 2), restored.tabs.items.len);
    try std.testing.expect(eq(selected, try restored.store.selected()));
    send(restored.native, "performClose:", void, .{@as(Id, null)});
    try w.presentPalette(false);
    inline for (.{ .{ "Reopen Last Closed", "reopen" }, .{ "Reopen Closed Tab", "reopenTab" }, .{ "Reopen Closed Window", "reopenWindow" } }) |entry| {
        ui.native.textField(w.input).setText(entry[0]);
        try w.search();
        var present = false;
        for (w.results.items) |result| if (eqText(result.action, entry[1])) {
            present = true;
            break;
        };
        try std.testing.expect(present);
    }
    ui.native.textField(w.input).setText("Reopen Closed Window");
    try w.search();
    var found = false;
    for (w.results.items, 0..) |result, i| if (eqText(result.action, "reopenWindow")) {
        w.selection = i;
        found = true;
        break;
    };
    try std.testing.expect(found);
    try w.activateResult(0);
    const restored_regular = windows.items[windows.items.len - 1];
    try std.testing.expectEqual(@as(usize, 2), restored_regular.tabs.items.len);
    const private = try makeWindowMode(null, null, true, .private, null);
    const private_child = try private.childWindow(null, true);
    send(private_child.native, "performClose:", void, .{@as(Id, null)});
    try perform(private, .reopen_window);
    const restored_private = windows.items[windows.items.len - 1];
    try std.testing.expectEqual(Window.Mode.private, restored_private.mode);
    try std.testing.expect(restored_private.store.db.handle == private.store.db.handle);
    send(restored_private.native, "performClose:", void, .{@as(Id, null)});
    send(private.native, "performClose:", void, .{@as(Id, null)});
    send(restored_regular.native, "performClose:", void, .{@as(Id, null)});
    send(w.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(active() == null);
    actionCallback(delegate, o.sel("action:"), shared);
    try std.testing.expect(active() != null);
    try std.testing.expect(broder_test_desktop_isolated());
}

test "WebKit unhandled gallery keys are silent and editing still works" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, a.url("about:blank"));
    w.dismissPalette();
    const web = w.web();
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(@embedFile("fixtures/keyboard.html")), a.url("https://keyboard.broder.test/") });
    const deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), "Keyboard fixture") or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Keyboard fixture", o.text(send(web, "title", Id, .{})));
    try std.testing.expect(send(w.native, "makeFirstResponder:", bool, .{web}));
    broder_test_key_fallback_install(w.native);
    defer broder_test_key_fallback_remove();
    // Prove the probe observes the native path that would normally beep.
    const event = broder_test_key_event(w.native, "\u{f703}", 0, 124);
    defer o.release(event);
    _ = send(w.native, "makeFirstResponder:", bool, .{w.native});
    send(w.native, "keyDown:", void, .{event});
    try std.testing.expectEqual(@as(usize, 1), broder_test_key_fallback_count());
    try std.testing.expect(send(w.native, "makeFirstResponder:", bool, .{web}));
    o.release(try testJavaScript(web, "gallery.focus(); true"));
    try std.testing.expect(broder_test_key(w.native, "\u{f703}", 0, 124));
    o.release(try testJavaScript(web, "String(downs)"));
    try std.testing.expect(broder_test_key_up(w.native, "\u{f703}", 0, 124));
    const result = try testJavaScript(web, "JSON.stringify([downs, ups, slide, canceled])");
    defer o.release(result);
    try std.testing.expectEqualStrings("[1,1,1,false]", o.text(result));
    try std.testing.expectEqual(@as(usize, 1), broder_test_key_fallback_count());
    // Also exercise the final native fallback directly, independent of whether
    // NSApplication resends keyboard events to a hidden window on this OS.
    send(w.native, "keyDown:", void, .{event});
    try std.testing.expectEqual(@as(usize, 1), broder_test_key_fallback_count());

    try std.testing.expect(broder_test_key(w.native, "\u{f702}", 0, 123));
    o.release(try testJavaScript(web, "String(downs)"));
    try std.testing.expect(broder_test_key_up(w.native, "\u{f702}", 0, 123));
    const left = try testJavaScript(web, "JSON.stringify([downs, ups, slide, canceled])");
    defer o.release(left);
    try std.testing.expectEqualStrings("[2,2,0,false]", o.text(left));
    o.release(try testJavaScript(web, "cancelDown = true; true"));
    try std.testing.expect(broder_test_key(w.native, "\u{f703}", 0, 124));
    const canceled = try testJavaScript(web, "String(canceled)");
    defer o.release(canceled);
    try std.testing.expectEqualStrings("true", o.text(canceled));

    for ([_][]const u8{ "input", "editor" }) |element| {
        var script: [256]u8 = undefined;
        o.release(try testJavaScript(web, try std.fmt.bufPrint(&script, "cancelDown = false; document.getElementById('{s}').focus(); true", .{element})));
        try std.testing.expect(broder_test_key(w.native, "a", 0, 0));
        try expectKeyboardText(web, element, "a");
        try std.testing.expect(broder_test_key(w.native, "b", 0, 11));
        try expectKeyboardText(web, element, "ab");
        try std.testing.expect(broder_test_key(w.native, "\u{f702}", 0, 123));
        o.release(try testJavaScript(web, "true"));
        try std.testing.expect(broder_test_key(w.native, "X", shift, 7));
        try expectKeyboardText(web, element, "aXb");
        try std.testing.expect(broder_test_key(w.native, "\u{7f}", 0, 51));
        try expectKeyboardText(web, element, "ab");
    }
    try std.testing.expectEqual(@as(usize, 1), broder_test_key_fallback_count());
    // The native palette must retain normal text editing and arrow navigation.
    try std.testing.expect(broder_test_key(w.native, "l", command, 37));
    try std.testing.expect(w.store.palette);
    ui.native.textField(w.input).selectAll();
    try std.testing.expect(broder_test_key(w.native, "z", 0, 6));
    try std.testing.expectEqualStrings("z", ui.native.textField(w.input).text());
    try std.testing.expect(broder_test_desktop_isolated());
}

fn expectKeyboardText(web: Id, element: []const u8, expected: []const u8) !void {
    var script: [256]u8 = undefined;
    const result = try testJavaScript(web, try std.fmt.bufPrint(&script, "document.getElementById('{s}').{s}", .{ element, if (std.mem.eql(u8, element, "input")) "value" else "textContent" }));
    defer o.release(result);
    try std.testing.expectEqualStrings(expected, o.text(result));
}

extern "c" fn broder_test_send_scroll(Id, Id) void;
extern "c" fn broder_test_scroll_event(Id, f64, f64, f64, bool, usize) Id;
extern "c" fn broder_test_trackpad_event(Id, f64, f64, f64, usize, i64, i64) Id;
extern "c" fn broder_test_magnify(Id, f64, f64, f64, usize) void;
extern "c" fn broder_test_web_anchor_distance(Id, f64, f64) f64;
fn testScroll(w: *Window, reference: Id, point: o.Point, delta: f64, precise: bool, modifiers: usize) !void {
    const event = broder_test_scroll_event(reference, point.x, point.y, delta, precise, modifiers);
    defer o.release(event);
    try std.testing.expectEqual(@as(usize, 22), send(event, "type", usize, .{}));
    try std.testing.expectEqual(precise, send(event, "hasPreciseScrollingDeltas", bool, .{}));
    const location = send(reference, "convertPoint:fromView:", o.Point, .{ send(event, "locationInWindow", o.Point, .{}), @as(Id, null) });
    try std.testing.expectApproxEqAbs(point.x, location.x, 0.01);
    try std.testing.expectApproxEqAbs(point.y, location.y, 0.01);
    broder_test_send_scroll(w.native, event);
}
fn expectMagnification(web: Id, expected: f64) !void {
    const deadline = model.now() + 3;
    while (@abs(send(web, "magnification", f64, .{}) - expected) > 0.000001 and model.now() < deadline) pump();
    try std.testing.expectApproxEqAbs(expected, send(web, "magnification", f64, .{}), 0.000001);
}

fn expectZoomAnchor(web: Id) !void {
    const deadline = model.now() + 3;
    var distance: f64 = std.math.inf(f64);
    while (model.now() < deadline) {
        distance = broder_test_web_anchor_distance(web, 300, 250);
        if (distance < 2) return;
        pump();
    }
    try std.testing.expectApproxEqAbs(@as(f64, 0), distance, 2);
}

fn expectZoomEventCount(web: Id, expression: []const u8, expected: isize) !void {
    const deadline = model.now() + 3;
    var count: isize = 0;
    while (model.now() < deadline) {
        const result = try testJavaScript(web, expression);
        count = send(result, "integerValue", isize, .{});
        o.release(result);
        if (count >= expected) break;
        pump();
    }
    try std.testing.expectEqual(expected, count);
}

fn loadZoomInput(w: *Window, claimed: bool) !Id {
    w.dismissPalette();
    const web = w.web();
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(@embedFile("fixtures/zoom-input.html")), a.url("https://zoom.broder.test/input") });
    const deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), "Zoom input regression") or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Zoom input regression", o.text(send(web, "title", Id, .{})));
    try std.testing.expect(send(w.native, "makeFirstResponder:", bool, .{web}));
    o.release(try testJavaScript(web, if (claimed) "claimZoom=true;scrollTo(600,700);true" else "scrollTo(600,700);true"));
    try expectZoomAnchor(web);
    // Wait for WebKit to publish the page's wheel-event regions.
    const input_ready = model.now() + 0.5;
    while (model.now() < input_ready) pump();
    return web;
}

fn expectZoomNumber(web: Id, expression: []const u8, expected: f64) !void {
    const result = try testJavaScript(web, expression);
    defer o.release(result);
    try std.testing.expectApproxEqAbs(expected, send(result, "doubleValue", f64, .{}), 0.00001);
}

fn expectPageZoom(web: Id, expected: f64) !void {
    const deadline = model.now() + 3;
    while (@abs(send(web, "pageZoom", f64, .{}) - expected) > 0.000001 and model.now() < deadline) pump();
    try std.testing.expectApproxEqAbs(expected, send(web, "pageZoom", f64, .{}), 0.000001);
}

test "zoom input keyboard page cancellation and browser fallback" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        for ([_]bool{ false, true }) |claimed| {
            const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
            defer if (!w.closed) closeWindow(w);
            try w.store.db.exec("DELETE FROM site_zoom");
            const web = try loadZoomInput(w, claimed);
            // One native key-down/up pair per shortcut. Any retry must come
            // from WebKit itself via NSApp, never from the test.
            inline for (.{
                .{ "=", @as(u16, 24), command, @as(f64, 1.1) },
                .{ "+", @as(u16, 24), command | shift, @as(f64, 1.2) },
                .{ "-", @as(u16, 27), command, @as(f64, 1.1) },
                .{ "0", @as(u16, 29), command, @as(f64, 1) },
            }, 0..) |key, index| {
                try std.testing.expect(broder_test_key(w.native, key[0], key[2], key[1]));
                try std.testing.expect(broder_test_key_up(w.native, key[0], key[2], key[1]));
                try expectZoomEventCount(web, "keys.length", index + 1);
                try expectPageZoom(web, if (claimed) 1 else key[3]);
                try expectZoomNumber(web, "appZoom", if (claimed) key[3] else 1);
            }
            const settled = model.now() + 0.3;
            while (model.now() < settled) pump();
            try expectZoomEventCount(web, "keys.length", 4);
            try expectZoomNumber(web, "keys.filter(e=>e[2] && e[1]===claimZoom).length", 4);
            try std.testing.expectEqual(@as(i64, if (claimed) 0 else 1), try w.store.db.scalar("SELECT count(*) FROM site_zoom", &.{}));
            try std.testing.expect(broder_test_desktop_isolated());
        }
    }
}

test "zoom input local HTML shortcuts use document zoom without site settings" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    const url = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("Local zoom # 100%.html")});
    try std.testing.expect(send(str(@embedFile("fixtures/zoom-input.html")), "writeToURL:atomically:encoding:error:", bool, .{ url, true, @as(usize, 4), @as(Id, null) }));
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, url, true, mode, null);
        defer closeWindow(w);
        const source = w.selected().?;
        const web = source.web;
        try testWaitScript(web, "document.title === 'Zoom input regression' && document.readyState === 'complete'");
        try std.testing.expect(send(send(web, "URL", Id, .{}), "isFileURL", bool, .{}));
        try std.testing.expect(send(w.native, "makeFirstResponder:", bool, .{web}));
        for ([_]bool{ false, true }) |claimed| {
            o.release(try testJavaScript(web, if (claimed) "keys=[];claimZoom=true;true" else "keys=[];claimZoom=false;true"));
            inline for (.{
                .{ "=", @as(u16, 24), command, @as(f64, 1.1) },
                .{ "+", @as(u16, 24), command | shift, @as(f64, 1.2) },
                .{ "-", @as(u16, 27), command, @as(f64, 1.1) },
                .{ "0", @as(u16, 29), command, @as(f64, 1) },
            }, 0..) |key, index| {
                try std.testing.expect(broder_test_key(w.native, key[0], key[2], key[1]));
                try std.testing.expect(broder_test_key_up(w.native, key[0], key[2], key[1]));
                try expectZoomEventCount(web, "keys.length", index + 1);
                try expectPageZoom(web, if (claimed) 1 else key[3]);
                try expectZoomNumber(web, "appZoom", if (claimed) key[3] else 1);
            }
        }
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM site_zoom", &.{}));
        try std.testing.expectEqual(@as(f64, 1), try model.zoom(w.store.db, null));
        o.release(try testJavaScript(web, "claimZoom=false;true"));
        try testUnhandledZoomShortcut(w, "=", 24);
        const other_id = try w.store.add(.web, url, true);
        try w.sync();
        const other_web = w.web();
        try testWaitScript(other_web, "document.title === 'Zoom input regression' && document.readyState === 'complete'");
        try expectPageZoom(other_web, 1);
        try std.testing.expect(send(w.native, "makeFirstResponder:", bool, .{other_web}));
        try testUnhandledZoomShortcut(w, "-", 27);
        try expectPageZoom(web, 1.1);
        _ = try w.store.add(.web, a.url("about:blank"), true);
        try w.sync();
        _ = try loadZoomInput(w, false);
        try testUnhandledZoomShortcut(w, "=", 24);
        try expectPageZoom(web, 1.1);
        try expectPageZoom(other_web, 0.9);
        try w.store.select(other_id);
        try w.sync();
        try perform(w, .zoom_reset);
        try expectPageZoom(other_web, 1);
        try expectPageZoom(web, 1.1);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

fn sendZoomInput(w: *Window, web: Id, point: o.Point, source: usize, direction: f64) !void {
    switch (source) {
        0 => try testScroll(w, web, point, 2 * direction, false, command),
        1 => {
            // CoreGraphics scroll phases, including a zero-delta end.
            for ([_]i64{ 1, 2, 2, 2, 4 }) |phase| {
                const event = broder_test_trackpad_event(web, point.x, point.y, if (phase == 4) 0 else 10 * direction, command, phase, 0);
                broder_test_send_scroll(w.native, event);
                o.release(event);
            }
        },
        2 => {
            // Mac Mouse Fix delivers a native pinch, not a wheel. Send the
            // entire burst without pumping between begin/change/end.
            broder_test_magnify(web, point.x, point.y, 0, 1);
            broder_test_magnify(web, point.x, point.y, @exp(0.2 * direction) - 1, 4);
            broder_test_magnify(web, -20, -20, 0, 8);
        },
        else => unreachable,
    }
}

test "zoom input raw wheels and remapped pinches share page and browser handling" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        for ([_]bool{ false, true }) |claimed| {
            // Each input source starts with the same scrollable document and
            // handlers. There is no dependency on an installed mouse utility.
            for (0..3) |source| {
                const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
                defer if (!w.closed) closeWindow(w);
                const web = try loadZoomInput(w, claimed);
                const point = o.Point{ .x = 300, .y = 250 };
                try sendZoomInput(w, web, point, source, 1);
                const settled = model.now() + 0.7;
                while (model.now() < settled) pump();
                try expectMagnification(web, if (claimed) 1 else @exp(@as(f64, 0.2)));
                try expectPageZoom(web, 1);
                try expectZoomNumber(web, "appZoom", if (claimed) @exp(@as(f64, 0.2)) else 1);
                try expectZoomNumber(web, "wheels.length", 0);
                if (claimed) {
                    try expectZoomNumber(web, "scrollY", 700);
                    try expectZoomNumber(web, "gestures.filter(e=>e[0]==='gestureend' && e[2]).length", 1);
                    try expectZoomNumber(web, "gestures.filter(e=>!e[2] || (e[0]!=='gestureend' && !e[1])).length", 0);
                } else try expectZoomAnchor(web);
                try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM site_zoom", &.{}));
                try std.testing.expect(!broder_web_zoom_is_pinching(web));
                // Reverse the same input after commit; both directions must
                // work without carrying gesture state across bursts.
                try sendZoomInput(w, web, point, source, -1);
                const reverse_settled = model.now() + 0.7;
                while (model.now() < reverse_settled) pump();
                try expectMagnification(web, 1);
                try expectZoomNumber(web, "appZoom", 1);
                // A nested scroller must not consume Command-wheel either.
                o.release(try testJavaScript(web, "nested.scrollTop=400;true"));
                try sendZoomInput(w, web, .{ .x = 80, .y = 80 }, source, 1);
                const nested_settled = model.now() + 0.7;
                while (model.now() < nested_settled) pump();
                try expectMagnification(web, if (claimed) 1 else @exp(@as(f64, 0.2)));
                try expectZoomNumber(web, "nested.scrollTop", 400);
                // Ordinary wheel input must still scroll and never zoom.
                const before = try testJavaScript(web, "scrollY");
                const scroll_before = send(before, "doubleValue", f64, .{});
                o.release(before);
                try testScroll(w, web, point, -2, false, 0);
                try expectZoomEventCount(web, "wheels.length", 1);
                const scroll_settled = model.now() + 0.5;
                while (model.now() < scroll_settled) pump();
                const after = try testJavaScript(web, "scrollY");
                defer o.release(after);
                try std.testing.expect(send(after, "doubleValue", f64, .{}) > scroll_before);
                try expectMagnification(web, if (claimed) 1 else @exp(@as(f64, 0.2)));
                try std.testing.expect(broder_test_desktop_isolated());
            }
        }
    }
}

test "WebKit canvas wheel and remapped pinch zoom belong to the page" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const web = w.web();
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(@embedFile("fixtures/canvas-wheel.html")), a.url("https://zoom.broder.test/canvas") });
        const deadline = model.now() + 8;
        while ((!eqText(send(web, "title", Id, .{}), "Canvas wheel fixture") or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
        try std.testing.expectEqualStrings("Canvas wheel fixture", o.text(send(web, "title", Id, .{})));
        const wheel_ready = model.now() + 0.5;
        while (model.now() < wheel_ready) pump();
        try testScroll(w, web, .{ .x = 300, .y = 250 }, 2, false, command);
        try expectZoomEventCount(web, "gestureEvents.length", 3);
        try expectZoomNumber(web, "canvasZoom", @exp(@as(f64, 0.2)));
        try expectZoomEventCount(web, "wheelEvents.length", 0);
        try expectMagnification(web, 1);
        o.release(try testJavaScript(web, "gestureEvents=[];true"));
        // Mac Mouse Fix's Command-wheel mapping arrives as native magnify
        // events. Figma's Safari path cancels DOM gestures at document level.
        // A wheel-only fixture never exercises this route.
        o.release(try testJavaScript(web, "canvasZoom=1;true"));
        broder_test_magnify(web, 300, 250, 0, 1);
        try std.testing.expect(broder_web_zoom_is_pinching(web));
        try expectZoomEventCount(web, "gestureEvents.length", 1);
        broder_test_magnify(web, 300, 250, 0.2, 4);
        try expectZoomEventCount(web, "gestureEvents.length", 2);
        broder_test_magnify(web, -20, -20, 0, 8);
        try std.testing.expect(!broder_web_zoom_is_pinching(web));
        try expectZoomEventCount(web, "gestureEvents.length", 3);
        const gesture_settled = model.now() + 0.5;
        while (model.now() < gesture_settled) pump();
        const gestures = try testJavaScript(web, "JSON.stringify(gestureEvents)");
        defer o.release(gestures);
        try std.testing.expectEqualStrings("[[\"gesturestart\",1,\"canvas\",true,true],[\"gesturechange\",1.2,\"canvas\",true,true],[\"gestureend\",1.2,\"canvas\",false,true]]", o.text(gestures));
        const canvas_zoom = try testJavaScript(web, "canvasZoom");
        defer o.release(canvas_zoom);
        try std.testing.expectApproxEqAbs(@as(f64, 1.2), send(canvas_zoom, "doubleValue", f64, .{}), 0.000001);
        try expectMagnification(web, 1);
        try std.testing.expectEqual(@as(f64, 1), send(web, "pageZoom", f64, .{}));
        const viewport_scale = try testJavaScript(web, "visualViewport.scale");
        defer o.release(viewport_scale);
        try std.testing.expectEqual(@as(f64, 1), send(viewport_scale, "doubleValue", f64, .{}));
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM site_zoom", &.{}));
        // Cancelling an in-progress page gesture must release native routing.
        broder_test_magnify(web, 300, 250, 0, 1);
        try expectZoomEventCount(web, "gestureEvents.length", 4);
        broder_web_zoom_cancel(web);
        try expectZoomEventCount(web, "gestureEvents.length", 5);
        try std.testing.expect(!broder_web_zoom_is_pinching(web));
        // Switching from raw wheel to a remapped pinch closes the first
        // stream before starting the next, even during asynchronous setup.
        try testScroll(w, web, .{ .x = 300, .y = 250 }, 2, true, command);
        broder_test_magnify(web, 300, 250, 0, 1);
        broder_test_magnify(web, 300, 250, 0.2, 4);
        broder_test_magnify(web, 300, 250, 0, 8);
        try expectZoomEventCount(web, "gestureEvents.length", 11);
        const queued_gestures = try testJavaScript(web, "JSON.stringify(gestureEvents.slice(-3))");
        defer o.release(queued_gestures);
        try std.testing.expectEqualStrings("[[\"gesturestart\",1,\"canvas\",true,true],[\"gesturechange\",1.2,\"canvas\",true,true],[\"gestureend\",1.2,\"canvas\",false,true]]", o.text(queued_gestures));
        try std.testing.expect(broder_test_desktop_isolated());
    }
}

test "WebKit cursor anchored wheel zoom and routed pinch gestures" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const web = w.web();
        try std.testing.expect(send(web, "allowsMagnification", bool, .{}));
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(@embedFile("fixtures/zoom.html")), a.url("https://zoom.broder.test/page") });
        const deadline = model.now() + 8;
        while ((!eqText(send(web, "title", Id, .{}), "Zoom fixture") or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
        try std.testing.expectEqualStrings("Zoom fixture", o.text(send(web, "title", Id, .{})));
        o.release(try testJavaScript(web, "scrollTo(600,700); true"));
        try expectZoomAnchor(web);
        const point = o.Point{ .x = 300, .y = 250 };
        o.release(try testJavaScript(web, "window.gestures=0;window.pageGesture=e=>{gestures++;e.preventDefault()};addEventListener('gesturestart',pageGesture);addEventListener('gesturechange',pageGesture);true"));
        try testScroll(w, web, point, 2, false, command);
        try expectZoomEventCount(web, "gestures", 2);
        try expectMagnification(web, 1);
        const gesture_end = model.now() + 0.3;
        while (model.now() < gesture_end) pump();
        o.release(try testJavaScript(web, "removeEventListener('gesturestart',pageGesture);removeEventListener('gesturechange',pageGesture);true"));
        broder_test_magnify(web, point.x, point.y, 0, 1);
        for (0..20) |_| pump();
        broder_test_magnify(web, point.x, point.y, 0.2, 4);
        try expectMagnification(web, 1.2);
        // The end must reach the original page even after leaving its bounds.
        broder_test_magnify(web, -20, -20, 0, 8);
        try std.testing.expect(!broder_web_zoom_is_pinching(web));
        try expectMagnification(web, 1.2);
        try expectZoomAnchor(web);
        try testUnhandledZoomShortcut(w, "0", 29);
        try expectMagnification(web, 1);
        try w.store.db.exec("DELETE FROM site_zoom");
        o.release(try testJavaScript(web, "scrollTo(600,700); true"));
        // The document remains scrollable. Command-wheel must magnify
        // about the marker rather than being consumed as a default scroll.
        try testScroll(w, web, point, 2, false, command);
        try expectMagnification(web, @exp(@as(f64, 0.2)));
        try testUnhandledZoomShortcut(w, "0", 29);
        try expectMagnification(web, 1);
        try w.store.db.exec("DELETE FROM site_zoom");
        o.release(try testJavaScript(web, "scrollTo(600,700);true"));
        try expectZoomAnchor(web);

        // Pixel deltas must produce small continuous changes, including during a
        // burst that arrives before the web process has finished drawing.
        for (0..10) |_| try testScroll(w, web, point, 2, true, command);
        try expectMagnification(web, @exp(@as(f64, 0.1)));
        // A burst must be visible interactively, before waiting for the idle
        // commit. The native gesture owns the live scale in the meantime.
        try expectZoomAnchor(web);
        try std.testing.expectEqual(@as(f64, 1), send(web, "pageZoom", f64, .{}));
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM site_zoom", &.{}));

        try testScroll(w, web, point, 1000, false, command);
        try expectMagnification(web, 3);
        try testScroll(w, web, point, -1000, false, command);
        try expectMagnification(web, 1);
        try testScroll(w, web, point, 2, false, command);
        try expectMagnification(web, @exp(@as(f64, 0.2)));
        // Window routing must leave the toolbar and palette alone, and ordinary
        // scrolling must never change the page's magnification.
        try testScroll(w, w.strip, .{ .x = 10, .y = 20 }, 2, false, command);
        try testScroll(w, web, point, -2, true, 0);
        try expectMagnification(web, @exp(@as(f64, 0.2)));
        try w.presentPalette(false);
        try testScroll(w, web, point, 2, false, command);
        try expectMagnification(web, @exp(@as(f64, 0.2)));
        w.dismissPalette();
        o.release(try testJavaScript(web, "window.pageZoomKeys=0; window.pageZoomKey=e=>{if(e.metaKey && e.key==='='){pageZoomKeys++;e.preventDefault()}}; addEventListener('keydown',pageZoomKey); true"));
        try std.testing.expect(try testShortcut(w, "=", command, 24));
        const key_count = try testJavaScript(web, "pageZoomKeys");
        defer o.release(key_count);
        try std.testing.expectEqual(@as(isize, 1), send(key_count, "integerValue", isize, .{}));
        try std.testing.expectEqual(@as(f64, 1), send(web, "pageZoom", f64, .{}));
        o.release(try testJavaScript(web, "removeEventListener('keydown',pageZoomKey); true"));
        try testUnhandledZoomShortcut(w, "=", 24);
        try std.testing.expectApproxEqAbs(@as(f64, 1.1), send(web, "pageZoom", f64, .{}), 0.000001);
        try std.testing.expectApproxEqAbs(@as(f64, 1.1), try model.zoom(w.store.db, a.url("https://zoom.broder.test/other")), 0.000001);
        try testUnhandledZoomShortcut(w, "-", 27);
        try std.testing.expectEqual(@as(f64, 1), send(web, "pageZoom", f64, .{}));
        try testUnhandledZoomShortcut(w, "+", 24);
        try std.testing.expectApproxEqAbs(@as(f64, 1.1), send(web, "pageZoom", f64, .{}), 0.000001);
        try testUnhandledZoomShortcut(w, "0", 29);
        try expectMagnification(web, 1);
        try std.testing.expectEqual(@as(f64, 1), send(web, "pageZoom", f64, .{}));
        // Reset during setup, then immediately start another burst. Neither
        // the delayed geometry reply nor the previous commit may undo it.
        try testScroll(w, web, point, 2, false, command);
        try testUnhandledZoomShortcut(w, "0", 29);
        try testScroll(w, web, point, 2, false, command);
        try expectMagnification(web, @exp(@as(f64, 0.2)));
        try testUnhandledZoomShortcut(w, "0", 29);
        try expectMagnification(web, 1);
        const actual_scale = try testJavaScript(web, "visualViewport.scale");
        defer o.release(actual_scale);
        try std.testing.expectApproxEqAbs(@as(f64, 1), send(actual_scale, "doubleValue", f64, .{}), 0.000001);
        const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
        send(preferences, "setJavaScriptCanOpenWindowsAutomatically:", void, .{true});
        o.release(try testJavaScript(web, "window.open('about:blank'); true"));
        try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
        try std.testing.expect(send(w.tabs.items[1].web, "allowsMagnification", bool, .{}));
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "WebKit location and website permission checks" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    try std.testing.expect(broder_test_location_source(true));
    defer _ = broder_test_location_source(false);
    // Check the actual registered delegate: a settings-only policy test missed
    // the absent location callback and left WebKit handling it independently.
    try std.testing.expect(send(delegate, "respondsToSelector:", bool, .{o.sel("webView:requestGeolocationPermissionForOrigin:initiatedByFrame:decisionHandler:")}));
    try std.testing.expect(send(delegate, "respondsToSelector:", bool, .{o.sel("_webView:queryPermission:forOrigin:completionHandler:")}));
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const web = o.retain(w.web());
        defer o.release(web);
        send(web, "_setWindowOcclusionDetectionEnabled:", void, .{false});
        const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
        send(preferences, "_setMockCaptureDevicesEnabled:", void, .{true});
        send(preferences, "_setMockCaptureDevicesPromptEnabled:", void, .{true});
        send(preferences, "_setGetUserMediaRequiresFocus:", void, .{false});
        const origin = "https://permissions.broder.test";
        try testPermissionPage(web);
        const before = try w.store.db.scalar("SELECT count(*) FROM permission_sites", &.{});
        for ([_][]const u8{ "geolocation", "camera", "microphone" }) |name| {
            try testPermissionQuery(web, name, "prompt");
        }
        try std.testing.expect(w.dialog == null);
        try std.testing.expectEqual(before, try w.store.db.scalar("SELECT count(*) FROM permission_sites", &.{}));

        // All request types use the same prompt and save policy. These native
        // completions deliberately stop before WebKit can start a camera/mic.
        for ([_]isize{ 0, 1, 2, 3 }) |request_type| {
            try policies.remove(w.store.db, origin);
            try testPermissionPrompt(w, origin, request_type, "Not Now", 2);
            try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM permission_overrides", &.{}));
            try testPermissionPrompt(w, origin, request_type, "Block", 2);
            var blocked = PermissionReply{};
            broder_test_permission_call(web, a.url(origin), null, request_type, &blocked, permissionReplied);
            try blocked.expect(2);
            try std.testing.expect(w.dialog == null);
            try policies.remove(w.store.db, origin);
            try testPermissionPrompt(w, origin, request_type, "Allow", 1);
            var allowed = PermissionReply{};
            broder_test_permission_call(web, a.url(origin), null, request_type, &allowed, permissionReplied);
            try allowed.expect(1);
        }
        try policies.remove(w.store.db, origin);
        for ([_]policies.Kind{ .location, .camera, .microphone }) |kind| {
            const name = if (kind == .location) "geolocation" else @tagName(kind);
            try policies.set(w.store.db, kind, null, .block);
            try testNativePermissionQuery(web, origin, name, 2);
            try policies.set(w.store.db, kind, origin, .allow);
            try testNativePermissionQuery(web, origin, name, 1);
            try policies.set(w.store.db, kind, origin, .ask);
            try testNativePermissionQuery(web, origin, name, 0);
            try policies.set(w.store.db, kind, null, .ask);
        }
        try policies.remove(w.store.db, origin);

        broder_test_permission_visibility(w.native, true);
        defer broder_test_permission_visibility(w.native, false);
        // The real JS API reaches Broder's location dialog, then receives the
        // coordinates through Broder's production Core Location provider. Only
        // its CLLocationManager hardware boundary is replaced by the test.
        const initial_starts = broder_test_location_starts();
        o.release(try testJavaScript(web, "locate(); 'started'"));
        const deadline = model.now() + 8;
        while (w.dialog == null and model.now() < deadline) pump();
        try std.testing.expect(w.dialog != null);
        try std.testing.expectEqualStrings(origin, o.text(w.dialog.?.origin));
        send(try permissionButton(w.surface, "Allow"), "performClick:", void, .{@as(Id, null)});
        try testPermissionResult(web, "52.2297,21.0122,5");
        try std.testing.expect(broder_test_location_starts() > initial_starts);
        try std.testing.expectEqual(policies.Decision.allow, try policies.get(w.store.db, .location, origin));
        try testPermissionQuery(web, "geolocation", "granted");
        o.release(try testJavaScript(web, "locate(true); 'started'"));
        try testPermissionResult(web, "52.2297,21.0122,5");
        try std.testing.expect(w.dialog == null);
        try testLocationStopped();
        o.release(try testJavaScript(web, "locate(true, true, true); 'started'"));
        try testPermissionResult(web, "52.2297,21.0122,5");
        try std.testing.expect(broder_test_location_starts() > broder_test_location_stops());
        try testPermissionPage(web);
        try testLocationStopped();

        // Exercise system denial, a source failure, first-use authorization,
        // transient LocationUnknown, disabled services, and high accuracy.
        // A missing production provider previously returned TIMEOUT (3).
        for ([_]isize{ 1, 2, 3, 4, 5 }) |source_mode| {
            broder_test_location_mode(source_mode);
            const authorization_before = broder_test_location_authorization_requests();
            try testPermissionPage(web);
            o.release(try testJavaScript(web, "locate(false, true); 'started'"));
            try testPermissionResult(web, if (source_mode == 3 or source_mode == 4) "52.2297,21.0122,5" else "error:2");
            if (source_mode == 3) try std.testing.expectEqual(authorization_before + 1, broder_test_location_authorization_requests());
            if (source_mode == 3 or source_mode == 4) try std.testing.expect(broder_test_location_high_accuracy());
            try testLocationStopped();
        }
        broder_test_location_mode(0);

        // A new document must obey a changed setting, including watchPosition.
        try policies.set(w.store.db, .location, origin, .block);
        try testPermissionPage(web);
        o.release(try testJavaScript(web, "locate(); 'started'"));
        try testPermissionResult(web, "error:1");
        o.release(try testJavaScript(web, "locate(true); 'started'"));
        try testPermissionResult(web, "error:1");
        try std.testing.expect(w.dialog == null);
        try testPermissionQuery(web, "geolocation", "denied");
        // Real getUserMedia calls use WebKit's mock devices, never TCC or the
        // Mac's camera/microphone. Query state is unmasked after an API request.
        for ([_]policies.Kind{ .camera, .microphone }) |kind| {
            const name = @tagName(kind);
            var capture_script: [128]u8 = undefined;
            try policies.set(w.store.db, kind, origin, .block);
            o.release(try testJavaScript(web, try std.fmt.bufPrint(&capture_script, "capture('{s}'); 'started'", .{name})));
            try testPermissionResult(web, "NotAllowedError");
            try testPermissionQuery(web, name, "denied");
            try policies.set(w.store.db, kind, origin, .allow);
            try testPermissionPage(web);
            o.release(try testJavaScript(web, try std.fmt.bufPrint(&capture_script, "capture('{s}'); 'started'", .{name})));
            try testPermissionResult(web, "captured");
            try testPermissionQuery(web, name, "granted");
        }

        // Navigation, selection changes and closure each resolve retained
        // permission blocks exactly once, without persisting a dismissal.
        try policies.remove(w.store.db, origin);
        var cancelled = PermissionReply{};
        broder_test_permission_call(web, a.url(origin), null, 3, &cancelled, permissionReplied);
        try std.testing.expect(w.dialog != null);
        try load(w, w.selected().?, a.url("about:blank"));
        try cancelled.expect(2);
        try std.testing.expectEqual(policies.Decision.ask, try policies.get(w.store.db, .location, origin));
        var switched = PermissionReply{};
        broder_test_permission_call(web, a.url(origin), null, 3, &switched, permissionReplied);
        _ = try w.store.add(.web, a.url("about:blank"), true);
        try w.sync();
        try switched.expect(2);
        var background = PermissionReply{};
        broder_test_permission_call(web, a.url(origin), null, 3, &background, permissionReplied);
        try background.expect(2);
        try std.testing.expect(w.dialog == null);
        var insecure = PermissionReply{};
        broder_test_permission_call(w.web(), a.url("http://insecure.broder.test"), null, 3, &insecure, permissionReplied);
        try insecure.expect(2);
        var closed = PermissionReply{};
        broder_test_permission_call(w.web(), a.url(origin), null, 3, &closed, permissionReplied);
        broder_test_permission_visibility(w.native, false);
        closeWindow(w);
        try closed.expect(2);
        if (mode == .private) try std.testing.expectEqual(@as(i64, 0), try database.?.scalar("SELECT count(*) FROM permission_overrides", &.{}));
        // The regular window's decisions must not become private defaults.
        if (mode == .regular) try database.?.exec("DELETE FROM permission_sites; DELETE FROM settings WHERE key LIKE 'permission.%'");
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_permission_call(Id, Id, Id, isize, ?*anyopaque, *const fn (?*anyopaque, isize) callconv(.c) void) void;
extern "c" fn broder_test_location_source(bool) bool;
extern "c" fn broder_test_location_mode(isize) void;
extern "c" fn broder_test_location_starts() usize;
extern "c" fn broder_test_location_stops() usize;
extern "c" fn broder_test_location_authorization_requests() usize;
extern "c" fn broder_test_location_high_accuracy() bool;
extern "c" fn broder_test_permission_visibility(Id, bool) void;
fn testLocationStopped() !void {
    const deadline = model.now() + 8;
    while (broder_test_location_starts() != broder_test_location_stops() and model.now() < deadline) pump();
    try std.testing.expectEqual(broder_test_location_starts(), broder_test_location_stops());
}
const PermissionReply = struct {
    calls: usize = 0,
    decision: isize = -1,
    fn expect(self: PermissionReply, decision: isize) !void {
        try std.testing.expectEqual(@as(usize, 1), self.calls);
        try std.testing.expectEqual(decision, self.decision);
    }
};
fn permissionReplied(context: ?*anyopaque, decision: isize) callconv(.c) void {
    const reply: *PermissionReply = @ptrCast(@alignCast(context.?));
    reply.calls += 1;
    reply.decision = decision;
}
fn permissionButton(parent: Id, title: []const u8) !Id {
    const children = send(parent, "subviews", Id, .{});
    for (0..send(children, "count", usize, .{})) |i| {
        const child = send(children, "objectAtIndex:", Id, .{i});
        if (send(child, "isKindOfClass:", bool, .{o.cls("NSButton")}) and eqText(send(child, "title", Id, .{}), title)) return child;
    }
    return error.PermissionButtonMissing;
}
fn testPermissionPrompt(w: *Window, origin: []const u8, request_type: isize, button: []const u8, expected: isize) !void {
    var reply = PermissionReply{};
    defer if (w.dialog != null) w.finishDialog(false);
    broder_test_permission_call(w.web(), a.url(origin), null, request_type, &reply, permissionReplied);
    try std.testing.expectEqual(@as(usize, 0), reply.calls);
    try std.testing.expect(w.dialog != null);
    try std.testing.expectEqualStrings(origin, o.text(w.dialog.?.origin));
    send(try permissionButton(w.surface, button), "performClick:", void, .{@as(Id, null)});
    try reply.expect(expected);
    try std.testing.expect(w.dialog == null);
}
var permission_fixture_sequence: usize = 0;
fn testPermissionPage(web: Id) !void {
    permission_fixture_sequence += 1;
    var title_buffer: [80]u8 = undefined;
    const title = try std.fmt.bufPrint(&title_buffer, "Website permissions fixture {d}", .{permission_fixture_sequence});
    var html_buffer: [4096]u8 = undefined;
    const html = try std.fmt.bufPrint(&html_buffer, "{s}<script>document.title='{s}'</script>", .{ @embedFile("fixtures/permissions.html"), title });
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(html), a.url("https://permissions.broder.test/page") });
    const deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), title) or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings(title, o.text(send(web, "title", Id, .{})));
    try std.testing.expect(!send(web, "isLoading", bool, .{}));
}
fn testNativePermissionQuery(web: Id, origin: []const u8, name: []const u8, expected: isize) !void {
    var reply = PermissionReply{};
    broder_test_permission_call(web, a.url(origin), str(name), -1, &reply, permissionReplied);
    try reply.expect(expected);
}
fn testPermissionQuery(web: Id, name: []const u8, expected: []const u8) !void {
    var buffer: [256]u8 = undefined;
    o.release(try testJavaScript(web, try std.fmt.bufPrint(&buffer, "checkPermission('{s}'); 'started'", .{name})));
    try testPermissionResult(web, expected);
}
fn testPermissionResult(web: Id, expected: []const u8) !void {
    const deadline = model.now() + 8;
    var result: Id = null;
    defer o.release(result);
    while (model.now() < deadline) {
        o.release(result);
        result = try testJavaScript(web, "window.result");
        if (eqText(result, expected)) return;
        pump();
    }
    try std.testing.expectEqualStrings(expected, o.text(result));
}

fn testNavigationMenu(web: Id, back: bool, forward: bool) !Id {
    try std.testing.expectEqual(back, send(web, "canGoBack", bool, .{}));
    try std.testing.expectEqual(forward, send(web, "canGoForward", bool, .{}));
    const menu = broder_test_context_menu(web, null, null, false);
    errdefer o.release(menu);
    try std.testing.expect(menu != null);
    // Auto-validation must not re-enable unavailable navigation commands.
    send(menu, "update", void, .{});
    try std.testing.expectEqual(@as(usize, 2), send(menu, "numberOfItems", usize, .{}));
    const first = send(menu, "itemAtIndex:", Id, .{@as(usize, 0)});
    const second = send(menu, "itemAtIndex:", Id, .{@as(usize, 1)});
    try std.testing.expectEqualStrings("Back", o.text(send(first, "title", Id, .{})));
    try std.testing.expectEqualStrings("Forward", o.text(send(second, "title", Id, .{})));
    try std.testing.expectEqual(back, send(first, "isEnabled", bool, .{}));
    try std.testing.expectEqual(forward, send(second, "isEnabled", bool, .{}));
    return menu;
}

extern "c" fn broder_test_menu_action_while_tracking(Id, usize) bool;
extern "c" fn broder_test_presented_window() Id;
extern "c" fn broder_test_window_presentation_count() usize;
extern "c" fn broder_test_external_urls_install(bool) void;
extern "c" fn broder_test_external_url_count() usize;
extern "c" fn broder_test_external_url() Id;
extern "c" fn broder_test_external_app() Id;
extern "c" fn broder_test_external_default() Id;
extern "c" fn broder_test_external_lookup_count() usize;
extern "c" fn broder_test_external_installed(isize) void;
extern "c" fn broder_test_external_open_fails(bool) void;
extern "c" fn broder_test_navigation_policy(Id, Id, bool, bool) isize;

fn testDialog(w: *Window, tab: *Tab, kind: @FieldType(Dialog, "kind")) !Dialog {
    const deadline = model.now() + 8;
    while ((w.dialog == null or w.dialog.?.kind != kind) and model.now() < deadline) pump();
    const d = w.dialog orelse return error.MissingDialog;
    try std.testing.expect(d.kind == kind and d.tab == tab);
    return d;
}
/// Accepts the app prompt and checks the link reached the app.
fn testOpenAppLink(w: *Window, tab: *Tab, expected: []const u8) !void {
    _ = try testDialog(w, tab, .app_link);
    const before = broder_test_external_url_count();
    w.finishDialog(true);
    try std.testing.expectEqual(before + 1, broder_test_external_url_count());
    try std.testing.expectEqualStrings(expected, a.absolute(broder_test_external_url()));
}
fn testSettle() void {
    const settle = model.now() + 0.5;
    while (model.now() < settle) pump();
}

test "OAuth app callback routing preserves frame and popup boundaries" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    broder_test_external_urls_install(true);
    defer broder_test_external_urls_install(false);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        try waitForPath(tab.web, "");
        try testWaitScript(tab.web, "document.readyState === 'complete'");
        const callback = a.url("broder-oauth-test://callback?code=fixture%2Btoken%2F%3D&state=roundtrip#done");
        const before = broder_test_external_url_count();
        const lookups = broder_test_external_lookup_count();
        try std.testing.expectEqual(@as(isize, 0), broder_test_navigation_policy(tab.web, callback, false, false));
        try std.testing.expectEqual(@as(isize, 0), broder_test_navigation_policy(tab.web, callback, true, true));
        for ([_][]const u8{ "broder://settings/", "BRODER://history/", "webkit-extension://fixture/page.html", "WEBKIT-EXTENSION://fixture/page.html" }) |blocked| {
            try std.testing.expectEqual(@as(isize, 0), broder_test_navigation_policy(tab.web, a.url(blocked), true, false));
        }
        try std.testing.expectEqual(lookups, broder_test_external_lookup_count());
        // Pages probe for apps without a gesture; nothing explains a missing one.
        try std.testing.expectEqual(@as(isize, 0), broder_test_navigation_policy(tab.web, a.url("broder-unregistered-test://callback"), true, false));
        try std.testing.expectEqual(lookups + 1, broder_test_external_lookup_count());
        try std.testing.expect(w.dialog == null);
        try std.testing.expectEqual(before, broder_test_external_url_count());
        for ([_]usize{ command, command | shift, command | option }) |flags| {
            try std.testing.expect(broder_test_link_policy(tab.web, callback, flags));
            const d = try testDialog(w, tab, .app_link);
            // An opaque origin cannot be remembered.
            try std.testing.expect(d.app_link.?.always == null and d.app_link.?.picker != null);
            try testOpenAppLink(w, tab, "broder-oauth-test://callback?code=fixture%2Btoken%2F%3D&state=roundtrip#done");
            try std.testing.expectEqualStrings("TextEdit.app", o.text(broder_test_external_app()));
        }
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);

        const preferences = send(send(tab.web, "configuration", Id, .{}), "preferences", Id, .{});
        send(preferences, "setJavaScriptCanOpenWindowsAutomatically:", void, .{true});
        o.release(try testJavaScript(tab.web, "window.open('broder-oauth-test://callback?state=popup'); true"));
        try testOpenAppLink(w, tab, "broder-oauth-test://callback?state=popup");
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);

        const opened = try testJavaScript(tab.web, "window.popup=window.open('', 'oauth-popup'); String(!!popup)");
        defer o.release(opened);
        try std.testing.expectEqualStrings("true", o.text(opened));
        try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
        const popup = for (w.tabs.items) |candidate| {
            if (candidate != tab) break candidate;
        } else unreachable;
        o.release(try testJavaScript(tab.web, "popup.location.href='broder-oauth-test://callback?state=blank-popup'; true"));
        const deadline = model.now() + 8;
        while (popup.pending_app_link == null and model.now() < deadline) pump();
        // A background tab's prompt waits until the user selects the tab.
        try std.testing.expect(popup.pending_app_link != null and w.dialog == null);
        try std.testing.expect(w.selected() == tab);
        try w.store.select(popup.id);
        try w.sync();
        try std.testing.expect(popup.pending_app_link == null);
        try testOpenAppLink(w, popup, "broder-oauth-test://callback?state=blank-popup");
        try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);

        // Navigation discards a waiting prompt.
        try w.store.select(tab.id);
        try w.sync();
        o.release(try testJavaScript(tab.web, "popup.location.href='broder-oauth-test://callback?state=discarded'; true"));
        const discard_deadline = model.now() + 8;
        while (popup.pending_app_link == null and model.now() < discard_deadline) pump();
        try std.testing.expect(popup.pending_app_link != null);
        try load(w, popup, a.url("data:text/html,navigated"));
        const navigation_deadline = model.now() + 8;
        while (popup.pending_app_link != null and model.now() < navigation_deadline) pump();
        try std.testing.expect(popup.pending_app_link == null);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "frames hand off app URLs only from user gestures" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    broder_test_external_urls_install(true);
    defer broder_test_external_urls_install(false);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        try waitForPath(tab.web, "");
        try testWaitScript(tab.web, "document.readyState === 'complete'");
        // Script evaluation runs as a user gesture, like a download button's click handler.
        o.release(try testJavaScript(tab.web, "var f=document.createElement('iframe');f.style.display='none';f.src='broder-oauth-test://callback?state=frame';document.body.appendChild(f);true"));
        try testOpenAppLink(w, tab, "broder-oauth-test://callback?state=frame");

        const before = broder_test_external_url_count();
        o.release(try testJavaScript(tab.web, "var g=document.createElement('iframe');g.srcdoc='<a href=\"broder-oauth-test://callback?state=unprompted\">x</a>';g.onload=()=>{g.contentDocument.querySelector('a').click();window.unprompted=true};document.body.appendChild(g);true"));
        try testWaitScript(tab.web, "window.unprompted === true");
        testSettle();
        try std.testing.expect(w.dialog == null and tab.pending_app_link == null);
        try std.testing.expectEqual(before, broder_test_external_url_count());
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "app link prompts remember sites, choose apps and recover when apps change" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    broder_test_external_urls_install(true);
    defer broder_test_external_urls_install(false);
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var buffer: [128]u8 = undefined;
    const origin = try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}", .{port});
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        broder_test_external_installed(0);
        broder_test_external_open_fails(false);
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        var page: [128]u8 = undefined;
        try load(w, tab, a.url(try std.fmt.bufPrint(&page, "{s}/oauth/page", .{origin})));
        try testWaitScript(tab.web, "location.pathname === '/oauth/page' && document.readyState === 'complete'");
        const open_link = "location.href='broder-oauth-test://site'; true";

        o.release(try testJavaScript(tab.web, open_link));
        const first = (try testDialog(w, tab, .app_link)).app_link.?;
        try std.testing.expectEqualStrings("Open \u{201C}TextEdit\u{201D}?", first.title.text());
        try std.testing.expect(first.always != null and first.picker != null and !first.always.?.checked());
        try std.testing.expect(send(ui.native.id(first.make_default.?), "isHidden", bool, .{}));
        const before = broder_test_external_url_count();
        w.finishDialog(false);
        try std.testing.expect(tab.app_link_dismissed);
        // After a cancel, only a user gesture can ask again.
        try std.testing.expectEqual(@as(isize, 0), broder_test_navigation_policy(tab.web, a.url("broder-oauth-test://site"), true, false));
        try std.testing.expect(w.dialog == null);

        o.release(try testJavaScript(tab.web, open_link));
        const second = (try testDialog(w, tab, .app_link)).app_link.?;
        try std.testing.expect(second.picker.?.select(1));
        w.updateAppLink();
        try std.testing.expectEqualStrings("Open \u{201C}Preview\u{201D}?", second.title.text());
        try std.testing.expect(!send(ui.native.id(second.make_default.?), "isHidden", bool, .{}));
        second.always.?.setChecked(true);
        second.make_default.?.setChecked(true);
        w.finishDialog(true);
        try std.testing.expect(!tab.app_link_dismissed);
        try std.testing.expectEqual(before + 1, broder_test_external_url_count());
        try std.testing.expectEqualStrings("Preview.app", o.text(broder_test_external_app()));
        try std.testing.expectEqualStrings("broder-oauth-test Preview.app", o.text(broder_test_external_default()));
        try std.testing.expectEqualStrings("com.apple.Preview", o.text(try w.store.db.string("SELECT bundle_id FROM app_link_sites WHERE origin=? AND scheme='broder-oauth-test'", &.{.{ .text = origin }})));

        // The remembered site opens its chosen app without asking.
        o.release(try testJavaScript(tab.web, open_link));
        testSettle();
        try std.testing.expect(w.dialog == null);
        try std.testing.expectEqual(before + 2, broder_test_external_url_count());
        try std.testing.expectEqualStrings("Preview.app", o.text(broder_test_external_app()));

        const settings = try settingsSnapshot(w);
        const remembered = j.get(j.get(j.get(j.get(settings, "values"), "links.sites"), origin), "broder-oauth-test");
        try std.testing.expectEqualStrings("Preview", try j.string(j.get(remembered, "app")));

        // The chosen app was removed: forget it and ask again.
        broder_test_external_installed(1);
        o.release(try testJavaScript(tab.web, open_link));
        const third = (try testDialog(w, tab, .app_link)).app_link.?;
        try std.testing.expect(third.picker == null and third.make_default == null);
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM app_link_sites", &.{}));
        third.always.?.setChecked(true);
        w.finishDialog(true);
        try std.testing.expectEqualStrings("TextEdit.app", o.text(broder_test_external_app()));
        try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT count(*) FROM app_link_sites WHERE bundle_id IS NULL", &.{}));

        // Allowing the default app follows a later change of default.
        broder_test_external_installed(3);
        const count = broder_test_external_url_count();
        o.release(try testJavaScript(tab.web, open_link));
        testSettle();
        try std.testing.expect(w.dialog == null);
        try std.testing.expectEqual(count + 1, broder_test_external_url_count());
        try std.testing.expectEqualStrings("Preview.app", o.text(broder_test_external_app()));

        // No app can open the link anymore.
        broder_test_external_installed(2);
        o.release(try testJavaScript(tab.web, open_link));
        const missing = try testDialog(w, tab, .notice);
        try std.testing.expect(missing.app_link == null);
        w.finishDialog(true);
        try std.testing.expectEqual(count + 1, broder_test_external_url_count());
        try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT count(*) FROM app_link_sites", &.{}));

        // The app fails to launch.
        broder_test_external_installed(0);
        broder_test_external_open_fails(true);
        o.release(try testJavaScript(tab.web, open_link));
        _ = try testDialog(w, tab, .notice);
        w.finishDialog(true);
        broder_test_external_open_fails(false);

        // Mail links open in the default mail app without asking, like Chrome.
        o.release(try testJavaScript(tab.web, "location.href='mailto:someone@example.test'; true"));
        testSettle();
        try std.testing.expect(w.dialog == null);
        try std.testing.expectEqualStrings("mailto:someone@example.test", a.absolute(broder_test_external_url()));

        const removal = j.object();
        const sites = j.object();
        j.set(sites, origin, j.nullValue());
        j.set(removal, "links.sites", sites);
        try patchSettings(w, removal);
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM app_link_sites", &.{}));
        o.release(try testJavaScript(tab.web, open_link));
        _ = try testDialog(w, tab, .app_link);
        w.finishDialog(false);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "OAuth HTTP and JavaScript redirects hand off app callbacks" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    broder_test_external_urls_install(true);
    defer broder_test_external_urls_install(false);
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        for ([_][]const u8{ "http?status=302", "http?status=307", "javascript?method=assign", "javascript?method=replace", "javascript?method=href" }) |redirect| {
            var buffer: [512]u8 = undefined;
            const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/{s}&target=broder-oauth-test%3A%2F%2Fcallback%3Fcode%3Dfixture%252Btoken%252F%253D%26state%3Droundtrip%23done", .{ port, redirect }));
            try load(w, tab, url);
            errdefer std.debug.print("App callback failed ({s}): {s}\n", .{ @tagName(mode), redirect });
            try testOpenAppLink(w, tab, "broder-oauth-test://callback?code=fixture%2Btoken%2F%3D&state=roundtrip#done");
            try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "OAuth HTTP and JavaScript redirects reach local callbacks" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var callback_port: c_int = 0;
    const callback_server = broder_test_private_server_start(&callback_port);
    try std.testing.expect(callback_server != null);
    defer broder_test_private_server_stop(callback_server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        for ([_][]const u8{
            "http?status=301",          "http?status=302",           "http?status=303",        "http?status=307", "http?status=308",
            "javascript?method=assign", "javascript?method=replace", "javascript?method=href",
        }) |redirect| {
            errdefer std.debug.print("OAuth redirect failed ({s}): {s}; URL={s}\n", .{ @tagName(mode), redirect, a.absolute(send(tab.web, "URL", Id, .{})) });
            var buffer: [512]u8 = undefined;
            const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/{s}&target=http%3A%2F%2Flocalhost%3A{d}%2Foauth%2Fcallback%3Fcode%3Dfixture%252Btoken%252F%253D%26state%3Droundtrip%23done", .{ port, redirect, callback_port }));
            try load(w, tab, url);
            try waitForPath(tab.web, "/oauth/callback");
            try testWaitScript(tab.web, "document.title === 'OAuth callback'");
            const expected = try std.fmt.bufPrint(&buffer, "http://localhost:{d}/oauth/callback?code=fixture%2Btoken%2F%3D&state=roundtrip#done", .{callback_port});
            try std.testing.expectEqualStrings(expected, a.absolute(send(tab.web, "URL", Id, .{})));
            try std.testing.expectEqualStrings(expected, o.text(tab.url));
            try std.testing.expectEqualStrings("OAuth callback", o.text(send(tab.web, "title", Id, .{})));
            try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_https_server_start(*c_int) Id;
extern "c" fn broder_test_tls_delegate(Id, c_int) Id;

test "OAuth 303 redirects from a loaded provider page reach IPv4 callbacks" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var tls_port: c_int = 0;
    const tls_server = broder_test_https_server_start(&tls_port);
    try std.testing.expect(tls_server != null);
    defer broder_test_private_server_stop(tls_server);
    var callback_port: c_int = 0;
    const callbacks = broder_test_private_server_start(&callback_port);
    try std.testing.expect(callbacks != null);
    defer broder_test_private_server_stop(callbacks);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        const tls_delegate = broder_test_tls_delegate(tab.web, tls_port);
        defer {
            send(tab.web, "setNavigationDelegate:", void, .{delegate});
            o.release(tls_delegate);
        }
        for ([_][]const u8{ "http", "https" }) |scheme| {
            const source_port = if (std.mem.eql(u8, scheme, "https")) tls_port else port;
            for ([_][]const u8{ "GET", "POST" }) |method| {
                var buffer: [1024]u8 = undefined;
                try load(w, tab, a.url(try std.fmt.bufPrint(&buffer, "{s}://localhost:{d}/oauth/provider", .{ scheme, source_port })));
                try waitForPath(tab.web, "/oauth/provider");
                const redirect = a.url(try std.fmt.bufPrint(&buffer, "{s}://localhost:{d}/oauth/http?status=303&target=http%3A%2F%2F127.0.0.1%3A{d}%2Fcallback%3Fstate%3Dabc%26iss%3Dhttps%253A%252F%252Fadex.page%26code%3Dfixture%252Btoken%252F%253D", .{ scheme, source_port, callback_port }));
                const request = send(o.cls("NSMutableURLRequest"), "requestWithURL:", Id, .{redirect});
                send(request, "setHTTPMethod:", void, .{str(method)});
                if (std.mem.eql(u8, method, "POST")) send(request, "setHTTPBody:", void, .{send(str("login=fixture"), "dataUsingEncoding:", Id, .{@as(usize, 4)})});
                _ = send(tab.web, "loadRequest:", Id, .{request});
                try waitForPath(tab.web, "/callback");
                try testWaitScript(tab.web, "document.title === 'Loopback callback'");
                const expected = try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/callback?state=abc&iss=https%3A%2F%2Fadex.page&code=fixture%2Btoken%2F%3D", .{callback_port});
                try std.testing.expectEqualStrings(expected, a.absolute(send(tab.web, "URL", Id, .{})));
                try std.testing.expectEqualStrings(expected, o.text(tab.url));
                try w.presentPalette(true);
                try std.testing.expectEqualStrings(expected, ui.native.textField(w.input).text());
                w.dismissPalette();
            }
        }
    }
    var buffer: [128]u8 = undefined;
    const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/received", .{callback_port}))});
    const received = send(o.cls("NSJSONSerialization"), "JSONObjectWithData:options:error:", Id, .{ data, @as(usize, 0), @as(Id, null) });
    try std.testing.expectEqual(@as(usize, 8), send(received, "count", usize, .{}));
    for (0..send(received, "count", usize, .{})) |i| {
        try std.testing.expectEqualStrings("GET", o.text(send(send(received, "objectAtIndex:", Id, .{i}), "objectForKey:", Id, .{str("method")})));
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "OAuth 303 redirects keep the callback destination when its connection fails" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var unavailable_port: c_int = 0;
    const unavailable = broder_test_private_server_start(&unavailable_port);
    try std.testing.expect(unavailable != null);
    broder_test_private_server_stop(unavailable);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        const tab = w.selected().?;
        for ([_][]const u8{ "disconnect", "refused", "retry" }) |response| {
            var buffer: [1024]u8 = undefined;
            _ = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/retry?enabled=0", .{port}))});
            try load(w, tab, a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/provider", .{port})));
            try waitForPath(tab.web, "/oauth/provider");
            const provider_visit = tab.visit.?;
            const callback_port = if (std.mem.eql(u8, response, "refused")) unavailable_port else port;
            const redirect = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/http?status=303&target=http%3A%2F%2F127.0.0.1%3A{d}%2Fcallback%3Fstate%3Dabc%26iss%3Dhttps%253A%252F%252Fadex.page%26code%3Dfixture%26response%3D{s}", .{ port, callback_port, response }));
            _ = send(tab.web, "loadRequest:", Id, .{send(o.cls("NSURLRequest"), "requestWithURL:", Id, .{redirect})});
            try testWaitScript(tab.web, "document.title === 'Unable to open this page' && document.readyState === 'complete'");
            const expected = try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/callback?state=abc&iss=https%3A%2F%2Fadex.page&code=fixture&response={s}", .{ callback_port, response });
            try std.testing.expectEqualStrings(expected, a.absolute(send(tab.web, "URL", Id, .{})));
            try std.testing.expectEqualStrings(expected, o.text(tab.url));
            try w.presentPalette(true);
            try std.testing.expectEqualStrings(expected, ui.native.textField(w.input).text());
            w.dismissPalette();
            try std.testing.expect(!tab.navigation_pending);
            try std.testing.expectEqualStrings(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/provider", .{port}), o.text(try w.store.db.string("SELECT url FROM visits WHERE id=?", &.{.{ .integer = provider_visit }})));
            if (std.mem.eql(u8, response, "retry")) {
                _ = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/oauth/retry?enabled=1", .{port}))});
                try perform(w, .reload);
                try testWaitScript(tab.web, "document.title === 'Loopback callback'");
                try std.testing.expectEqualStrings("/callback", o.text(send(send(tab.web, "URL", Id, .{}), "path", Id, .{})));
                try std.testing.expectEqualStrings("state=abc&iss=https%3A%2F%2Fadex.page&code=fixture&response=retry", o.text(send(send(tab.web, "URL", Id, .{}), "query", Id, .{})));
            }
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "OAuth failure pages preserve error addresses without replacing canceled navigation" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, a.url("about:blank"));
    const tab = w.selected().?;
    try waitForPath(tab.web, "");
    try std.testing.expect(!web_host.showFailure(tab.web, null));
    const missing_url = send(o.cls("NSError"), "errorWithDomain:code:userInfo:", Id, .{ str("NSURLErrorDomain"), @as(isize, -1004), @as(Id, null) });
    try std.testing.expect(!web_host.showFailure(tab.web, missing_url));
    const info = j.object();
    j.set(info, "NSErrorFailingURLStringKey", str("http://127.0.0.1:4455/callback?state=abc&iss=https%3A%2F%2Fadex.page&code=fixture"));
    j.set(info, "NSLocalizedDescription", str("Connection failed <script>window.injected=true</script> & closed."));
    for ([_]struct { domain: []const u8, code: isize }{
        .{ .domain = "NSURLErrorDomain", .code = -999 },
        .{ .domain = "WebKitErrorDomain", .code = 102 },
        .{ .domain = "WebKitErrorDomain", .code = 204 },
    }) |ignored| {
        const failure = send(o.cls("NSError"), "errorWithDomain:code:userInfo:", Id, .{ str(ignored.domain), ignored.code, info });
        try std.testing.expect(!web_host.showFailure(tab.web, failure));
    }
    const failure = send(o.cls("NSError"), "errorWithDomain:code:userInfo:", Id, .{ str("NSURLErrorDomain"), @as(isize, -1004), info });
    try std.testing.expect(web_host.showFailure(tab.web, failure));
    try testWaitScript(tab.web, "document.title === 'Unable to open this page' && document.readyState === 'complete'");
    try std.testing.expectEqualStrings("http://127.0.0.1:4455/callback?state=abc&iss=https%3A%2F%2Fadex.page&code=fixture", o.text(tab.url));
    try testWaitScript(tab.web, "!window.injected && !document.querySelector('script') && document.querySelector('p').textContent === 'Connection failed <script>window.injected=true</script> & closed.'");
    try std.testing.expect(broder_test_desktop_isolated());
}

test "context menu new windows request foreground after tracking ends" {
    const p = o.pool();
    defer o.release(p);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const source = try makeWindowMode(null, a.url("about:blank#source"), true, mode, null);
        defer closeWindow(source);
        const source_tab = source.selected().?;
        for ([_][]const u8{ "/two", "/redirect", "/tab-loading" }) |path| {
            var buffer: [160]u8 = undefined;
            const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}{s}", .{ port, path }));
            const before_windows = windows.items.len;
            const before_presentations = broder_test_window_presentation_count();
            const menu = broder_test_context_menu(source_tab.web, null, url, false);
            try std.testing.expect(menu != null);
            // A real NSMenu action in AppKit's tracking mode. No website or
            // WindowServer input is needed to reproduce the ordering problem.
            const dispatched = broder_test_menu_action_while_tracking(menu, 1);
            o.release(menu);
            try std.testing.expect(dispatched);
            try std.testing.expectEqual(before_presentations, broder_test_window_presentation_count());
            const deadline = model.now() + 8;
            while ((windows.items.len == before_windows or broder_test_window_presentation_count() == before_presentations) and model.now() < deadline) pump();
            try std.testing.expectEqual(before_windows + 1, windows.items.len);
            const destination = windows.items[windows.items.len - 1];
            defer send(destination.native, "performClose:", void, .{@as(Id, null)});
            try std.testing.expectEqual(mode, destination.mode);
            try std.testing.expect(source.selected() == source_tab);
            if (mode == .private) try std.testing.expect(destination.session == source.session);
            try std.testing.expectEqual(before_presentations + 1, broder_test_window_presentation_count());
            try std.testing.expect(broder_test_presented_window() == destination.native);
            if (std.mem.eql(u8, path, "/tab-loading")) {
                while (!eqText(send(destination.web(), "title", Id, .{}), "Tab loading fixture") and model.now() < deadline) pump();
                try std.testing.expect(send(destination.web(), "isLoading", bool, .{}));
                o.release(try testJavaScript(destination.web(), "fetch('/tab-loading-release'); true"));
            }
            try waitForPath(destination.web(), if (std.mem.eql(u8, path, "/redirect")) "/target" else path);
            try std.testing.expect(broder_test_presented_window() == destination.native);
            try std.testing.expect(broder_test_desktop_isolated());
        }
        // Closing a requested window before tracking finishes must not let a
        // retained native window reopen or steal focus from a later request.
        const menu = broder_test_context_menu(source_tab.web, null, a.url("about:blank#queued"), false);
        defer o.release(menu);
        const before_presentations = broder_test_window_presentation_count();
        try std.testing.expect(broder_test_menu_action_while_tracking(menu, 1));
        const cancelled = windows.items[windows.items.len - 1];
        closeWindow(cancelled);
        try std.testing.expect(broder_test_menu_action_while_tracking(menu, 1));
        const surviving = windows.items[windows.items.len - 1];
        defer closeWindow(surviving);
        try std.testing.expect(surviving != cancelled);
        const deadline = model.now() + 2;
        while (broder_test_window_presentation_count() == before_presentations and model.now() < deadline) pump();
        try std.testing.expectEqual(before_presentations + 1, broder_test_window_presentation_count());
        try std.testing.expect(broder_test_presented_window() == surviving.native);
        try std.testing.expect(cancelled.closed);
        try std.testing.expect(broder_test_desktop_isolated());
    }
}

fn testWebMenus(w: *Window) !void {
    _ = try w.store.add(.web, null, true);
    try w.sync();
    const tab = w.selected().?;
    // Context-menu history starts with an unvisited WebView, without an
    // about:blank entry preceding the two real local navigation fixtures.
    w.ensureWebView(tab);
    w.dismissPalette();
    try w.attach();
    const web = tab.web;
    const empty = try testNavigationMenu(web, false, false);
    o.release(empty);

    const plus = ui.native.id(w.new_tab_button.?);
    const plus_image = send(send(plus, "subviews", Id, .{}), "firstObject", Id, .{});
    try std.testing.expectEqual(o.Size{ .width = 16, .height = 16 }, native_ui.bounds(plus_image).size);
    try std.testing.expectEqual(native_ui.bounds(tab.cell.?.contents.icon).size, native_ui.bounds(plus_image).size);
    try std.testing.expectEqualStrings("New Tab", o.text(send(plus, "accessibilityLabel", Id, .{})));
    _ = send(plus, "scrollRectToVisible:", bool, .{native_ui.bounds(plus)});
    try testClick(plus);
    try std.testing.expect(w.input != null and w.palette_embedded and w.web() == null);
    try perform(w, .close_tab);
    try std.testing.expect(w.selected() == tab);

    // Localized titles, tags, and identifiers must not leave duplicate native
    // navigation. Keep editing and Inspect Element objects/targets untouched.
    const proposed = o.new("NSMenu");
    defer o.release(proposed);
    _ = menuItem(proposed, "Weiter", null, "", 0, 10);
    const old_back = menuItem(proposed, "Zurück", null, "", 0, 0);
    send(old_back, "setIdentifier:", void, .{str("WKMenuItemIdentifierGoBack")});
    send(proposed, "addItem:", void, .{send(o.cls("NSMenuItem"), "separatorItem", Id, .{})});
    const copy = menuItem(proposed, "Copy", "copy:", "", 0, 8);
    send(copy, "setTarget:", void, .{web});
    const inspect = menuItem(proposed, "Inspect Element", "inspectElement:", "", 0, 0);
    send(inspect, "setIdentifier:", void, .{str("WKMenuItemIdentifierInspectElement")});
    send(inspect, "setTarget:", void, .{web});
    const clicked_node = str("native hit-test node");
    send(inspect, "setRepresentedObject:", void, .{clicked_node});
    const page = broder_test_context_menu(web, proposed, null, false);
    defer o.release(page);
    try std.testing.expectEqual(@as(usize, 5), send(page, "numberOfItems", usize, .{}));
    try std.testing.expect(send(page, "itemAtIndex:", Id, .{@as(usize, 3)}) == copy);
    try std.testing.expect(send(page, "itemAtIndex:", Id, .{@as(usize, 4)}) == inspect);
    try std.testing.expect(send(inspect, "target", Id, .{}) == web);
    try std.testing.expect(send(inspect, "action", o.Sel, .{}) == o.sel("inspectElement:"));
    try std.testing.expect(send(inspect, "representedObject", Id, .{}) == clicked_node);

    const duplicate_window = menuItem(proposed, "Neues Fenster", null, "", 0, 0);
    send(duplicate_window, "setIdentifier:", void, .{str("WKMenuItemIdentifierOpenLinkInNewWindow")});
    const link = broder_test_context_menu(web, proposed, a.url("about:blank#clicked-link"), false);
    defer o.release(link);
    try std.testing.expect(send(link, "numberOfItems", usize, .{}) >= 5);
    const link_inspect = send(link, "itemWithTitle:", Id, .{str("Inspect Element")});
    try std.testing.expect(link_inspect != null and send(link_inspect, "target", Id, .{}) == web);
    try std.testing.expect(send(link_inspect, "representedObject", Id, .{}) == clicked_node);
    try std.testing.expect(send(link, "itemWithTitle:", Id, .{str("Neues Fenster")}) == null);
    send(proposed, "removeItem:", void, .{duplicate_window});
    try std.testing.expectEqualStrings("Open Link in New Tab", o.text(send(send(link, "itemAtIndex:", Id, .{@as(usize, 0)}), "title", Id, .{})));
    try std.testing.expectEqualStrings("Open Link in New Window", o.text(send(send(link, "itemAtIndex:", Id, .{@as(usize, 1)}), "title", Id, .{})));
    try std.testing.expect(!send(link, "allowsContextMenuPlugIns", bool, .{}));
    const later_link = broder_test_context_menu(web, null, a.url("about:blank#other-link"), false);
    defer o.release(later_link);
    const before_tabs = w.tabs.items.len;
    send(link, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
    try std.testing.expectEqual(before_tabs + 1, w.tabs.items.len);
    try std.testing.expect(w.selected() == tab);
    try std.testing.expectEqualStrings("about:blank#clicked-link", o.text(w.tabs.items[w.tabs.items.len - 1].url));
    const before_windows = windows.items.len;
    send(link, "performActionForItemAtIndex:", void, .{@as(usize, 1)});
    try std.testing.expectEqual(before_windows + 1, windows.items.len);
    const new_window = windows.items[windows.items.len - 1];
    try std.testing.expectEqualStrings("about:blank#clicked-link", o.text(new_window.selected().?.url));
    const other_window_link = broder_test_context_menu(new_window.web(), null, a.url("about:blank#owning-window"), false);
    defer o.release(other_window_link);
    send(other_window_link, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
    try std.testing.expectEqual(@as(usize, 2), new_window.tabs.items.len);
    try std.testing.expectEqualStrings("about:blank#owning-window", o.text(new_window.tabs.items[1].url));
    try std.testing.expectEqual(before_tabs + 1, w.tabs.items.len);
    send(new_window.native, "performClose:", void, .{@as(Id, null)});
    const editable = broder_test_context_menu(web, proposed, a.url("https://broder.test/editable-link"), true);
    defer o.release(editable);
    try std.testing.expectEqual(@as(usize, 5), send(editable, "numberOfItems", usize, .{}));
    try std.testing.expect(send(editable, "itemAtIndex:", Id, .{@as(usize, 3)}) == copy);

    broder_test_clipboard_install(true);
    defer broder_test_clipboard_install(false);
    const pasteboard = send(o.cls("NSPasteboard"), "generalPasteboard", Id, .{});
    const media_cases = .{
        .{ "Copy Image URL", "https://broder.test/image%20one.png?size=2#image", @as(isize, 0) },
        .{ "Copy Video URL", "https://broder.test/movie.mp4?token=123#t=2", @as(isize, 2) },
        .{ "Copy Audio URL", "https://broder.test/sound.ogg?token=456#audio", @as(isize, 1) },
    };
    inline for (media_cases) |case| {
        const url = a.url(case[1]);
        const image = if (case[2] == 0) url else null;
        const media = if (case[2] != 0) url else null;
        for ([_]bool{ false, true }) |linked| {
            const menu = broder_test_context_media_menu(web, if (linked) null else proposed, if (linked) a.url("about:blank#media-link") else null, image, media, case[2], false);
            defer o.release(menu);
            send(menu, "update", void, .{});
            const item = send(menu, "itemWithTitle:", Id, .{str(case[0])});
            // Each production request supplies a fresh proposed menu. Reuse
            // this native-item fixture without keeping the previous Copy item.
            defer if (!linked and item != null) send(menu, "removeItem:", void, .{item});
            try std.testing.expect(item != null and send(item, "isEnabled", bool, .{}));
            try std.testing.expect(!send(item, "isHidden", bool, .{}));
            try std.testing.expectEqual(@as(usize, if (linked) 3 else 6), send(menu, "numberOfItems", usize, .{}));
            if (linked) {
                try std.testing.expectEqualStrings("Open Link in New Tab", o.text(send(send(menu, "itemAtIndex:", Id, .{@as(usize, 0)}), "title", Id, .{})));
            } else {
                try std.testing.expect(send(menu, "itemAtIndex:", Id, .{@as(usize, 3)}) == copy);
                try std.testing.expect(send(menu, "itemAtIndex:", Id, .{@as(usize, 4)}) == inspect);
            }
            // A later hit and another selected tab must not change this URL.
            const later = broder_test_context_media_menu(web, null, null, a.url("https://broder.test/later.png"), null, 0, false);
            o.release(later);
            try w.store.select(w.tabs.items[w.tabs.items.len - 1].id);
            try w.sync();
            const index = send(menu, "indexOfItem:", isize, .{item});
            send(menu, "performActionForItemAtIndex:", void, .{index});
            try std.testing.expectEqualStrings(case[1], o.text(send(pasteboard, "stringForType:", Id, .{str("public.utf8-plain-text")})));
        }
    }
    try w.store.select(tab.id);
    try w.sync();

    // Real document navigations exercise WebKit's back/forward list and its
    // native navigation actions without depending on any external website.
    const manager = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(manager, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(manager, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(manager, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    const one = send(directory, "URLByAppendingPathComponent:", Id, .{str("one.html")});
    const two = send(directory, "URLByAppendingPathComponent:", Id, .{str("two.html")});
    const three = send(directory, "URLByAppendingPathComponent:", Id, .{str("three.html")});
    for ([_]Id{ one, two, three }) |url| {
        const html = str("<!doctype html><title>Context menu fixture</title><h1 id=target>Inspect this element</h1>");
        try std.testing.expect(send(html, "writeToURL:atomically:encoding:error:", bool, .{ url, true, @as(usize, 4), @as(Id, null) }));
        _ = send(web, "loadFileURL:allowingReadAccessToURL:", Id, .{ url, directory });
        try waitForPath(web, o.text(send(url, "path", Id, .{})));
    }
    const last = try testNavigationMenu(web, true, false);
    defer o.release(last);
    send(last, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
    try waitForPath(web, o.text(send(two, "path", Id, .{})));
    const middle = try testNavigationMenu(web, true, true);
    defer o.release(middle);
    send(middle, "performActionForItemAtIndex:", void, .{@as(usize, 0)});
    try waitForPath(web, o.text(send(one, "path", Id, .{})));
    const first = try testNavigationMenu(web, false, true);
    defer o.release(first);
    send(first, "performActionForItemAtIndex:", void, .{@as(usize, 1)});
    try waitForPath(web, o.text(send(two, "path", Id, .{})));

    const develop = send(send(send(application, "mainMenu", Id, .{}), "itemWithTitle:", Id, .{str("Develop")}), "submenu", Id, .{});
    try std.testing.expect(develop != null);
    const inspector_item = send(develop, "itemAtIndex:", Id, .{@as(usize, 0)});
    try std.testing.expectEqualStrings("Show Web Inspector", o.text(send(inspector_item, "title", Id, .{})));
    try std.testing.expectEqualStrings("i", o.text(send(inspector_item, "keyEquivalent", Id, .{})));
    try std.testing.expectEqual(command | option, send(inspector_item, "keyEquivalentModifierMask", usize, .{}));
    try perform(w, .settings);
    send(develop, "update", void, .{});
    try std.testing.expect(!send(inspector_item, "isEnabled", bool, .{}));
    try w.store.select(tab.id);
    try w.sync();
    send(develop, "update", void, .{});
    try std.testing.expect(send(inspector_item, "isEnabled", bool, .{}));
    const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
    try std.testing.expect(send(preferences, "_developerExtrasEnabled", bool, .{}));
    const viewport = native_ui.bounds(web);
    const time_origin = try testJavaScript(web, "String(performance.timeOrigin)");
    defer o.release(time_origin);
    // Refuse to exercise show unless the native window suppression is active.
    try std.testing.expect(broder_test_inspector_guard_ready());
    const inspector = o.retain(web_inspector.get(web));
    defer o.release(inspector);
    try std.testing.expect(inspector != null);
    try std.testing.expect(try testShortcut(w, "i", command | option, 34));
    var frontend: Id = null;
    const inspected = model.now() + 12;
    while (model.now() < inspected) {
        frontend = send(inspector, "extensionHostWebView", Id, .{});
        if (frontend != null and send(frontend, "window", Id, .{}) != null and eqText(send(send(frontend, "URL", Id, .{}), "lastPathComponent", Id, .{}), "Main.html") and !send(frontend, "isLoading", bool, .{}) and send(inspector, "isConnected", bool, .{})) break;
        pump();
    }
    try std.testing.expect(frontend != null and send(inspector, "isConnected", bool, .{}));
    try std.testing.expectEqualStrings("Main.html", o.text(send(send(frontend, "URL", Id, .{}), "lastPathComponent", Id, .{})));
    try std.testing.expect(send(frontend, "window", Id, .{}) != null and send(frontend, "window", Id, .{}) != w.native);
    try std.testing.expect(broder_test_inspector_presentation_attempted());
    try std.testing.expectEqual(viewport, native_ui.bounds(web));
    try std.testing.expect(send(web, "window", Id, .{}) == w.native);
    const after_origin = try testJavaScript(web, "String(performance.timeOrigin)");
    defer o.release(after_origin);
    try std.testing.expect(eq(time_origin, after_origin));
    try std.testing.expect(send(inspector, "delegate", Id, .{}) == delegate);
    const before_inspector_windows = windows.items.len;
    const opened = try testJavaScript(frontend, "InspectorFrontendHost.openURLExternally('about:blank#inspector-resource'); true");
    o.release(opened);
    const open_deadline = model.now() + 8;
    while (windows.items.len == before_inspector_windows and model.now() < open_deadline) pump();
    try std.testing.expectEqual(before_inspector_windows + 1, windows.items.len);
    const inspector_window = windows.items[windows.items.len - 1];
    try std.testing.expectEqualStrings("about:blank#inspector-resource", o.text(inspector_window.selected().?.url));
    try std.testing.expectEqual(w.mode, inspector_window.mode);
    send(inspector_window.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(broder_test_desktop_isolated());
    try w.store.close(tab.id);
    try w.sync();
    const closed = model.now() + 8;
    while (send(inspector, "isConnected", bool, .{}) and model.now() < closed) pump();
    try std.testing.expect(!send(inspector, "isConnected", bool, .{}));
    try std.testing.expect(!send(inspector, "isVisible", bool, .{}));
    try std.testing.expect(send(inspector, "delegate", Id, .{}) == null);
}

fn waitForPath(web: Id, path: []const u8) !void {
    const deadline = model.now() + 8;
    while ((!eqText(send(send(web, "URL", Id, .{}), "path", Id, .{}), path) or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings(path, o.text(send(send(web, "URL", Id, .{}), "path", Id, .{})));
    try std.testing.expect(!send(web, "isLoading", bool, .{}));
}

fn snapshot(w: *Window, path: []const u8) !void {
    send(w.native, "displayIfNeeded", void, .{});
    try snapshotRegion(w.root, native_ui.bounds(w.root), path);
}

fn snapshotRegion(view: Id, rect: o.Rect, path: []const u8) !void {
    send(view, "displayIfNeeded", void, .{});
    const bitmap = send(view, "bitmapImageRepForCachingDisplayInRect:", Id, .{rect});
    send(view, "cacheDisplayInRect:toBitmapImageRep:", void, .{ rect, bitmap });
    const properties = o.new("NSDictionary");
    defer o.release(properties);
    const data = send(bitmap, "representationUsingType:properties:", Id, .{ @as(usize, 4), properties });
    try std.testing.expect(send(data, "writeToFile:atomically:", bool, .{ str(path), true }));
}

extern "c" fn broder_test_icon_fetch(Id, ?*anyopaque, *const fn (?*anyopaque, Id) callconv(.c) void) Id;
extern "c" fn broder_test_icons_start(Id) void;
extern "c" fn broder_test_icons_stop() void;
extern "c" fn broder_test_icon_requests() c_int;
extern "c" fn broder_test_prepare(Id, bool) void;
extern "c" fn broder_test_desktop_isolated() bool;
extern "c" fn broder_test_click(Id, f64, f64, Id, usize) bool;
extern "c" fn broder_test_key(Id, [*:0]const u8, usize, u16) bool;
fn testClick(control_: Id) !void {
    const bounds = native_ui.bounds(control_);
    try std.testing.expect(broder_test_click(control_, bounds.origin.x + bounds.size.width / 2, bounds.origin.y + bounds.size.height / 2, control_, 0));
}
extern "c" fn broder_test_wait_keys(Id) bool;
extern "c" fn broder_test_key_event(Id, [*:0]const u8, usize, u16) Id;
fn testShortcut(w: *Window, chars: [*:0]const u8, modifiers: usize, code: u16) !bool {
    const event = broder_test_key_event(w.native, chars, modifiers, code);
    defer o.release(event);
    return send(w.native, "performKeyEquivalent:", bool, .{event});
}
fn testUnhandledZoomShortcut(w: *Window, chars: [*:0]const u8, code: u16) !void {
    const level = send(w.web(), "pageZoom", f64, .{});
    const expected = if (std.mem.eql(u8, std.mem.span(chars), "0")) 1 else level + @as(f64, if (std.mem.eql(u8, std.mem.span(chars), "-")) -0.1 else 0.1);
    try std.testing.expect(broder_test_key(w.native, chars, command, code));
    try std.testing.expect(broder_test_key_up(w.native, chars, command, code));
    try std.testing.expect(broder_test_wait_keys(w.web()));
    try expectPageZoom(w.web(), expected);
    // Reset can leave pageZoom unchanged while magnification commits.
    if (std.mem.eql(u8, std.mem.span(chars), "0")) try expectMagnification(w.web(), 1);
}
extern "c" fn broder_evaluate(Id, Id, ?*anyopaque, *const fn (?*anyopaque, Id, Id) callconv(.c) void) void;
const Evaluation = struct { done: bool = false, failed: bool = false, result: Id = null };
fn evaluated(context: ?*anyopaque, result: Id, error_: Id) callconv(.c) void {
    const e: *Evaluation = @ptrCast(@alignCast(context.?));
    e.* = .{ .done = true, .failed = error_ != null, .result = o.retain(result) };
}
fn pump() void {
    const runloop = send(o.cls("NSRunLoop"), "currentRunLoop", Id, .{});
    const until = send(o.cls("NSDate"), "dateWithTimeIntervalSinceNow:", Id, .{@as(f64, 0.01)});
    _ = send(runloop, "runMode:beforeDate:", bool, .{ str("kCFRunLoopDefaultMode"), until });
}

extern "c" fn broder_test_clock() f64;
fn benchmarkPalette(w: *Window) !void {
    std.debug.print("PALETTE_MODE hidden={any} render=update_and_displayIfNeeded\n", .{hiddenTests()});
    const db = w.store.db;
    const queries = [_][]const u8{ "", "e", "ex", "exa", "example", "example 9", "zz-no-such-page-zz", "example 9", "example", "exa", "ex", "" };
    for ([_]usize{ 1000, 10000, 100000 }) |count| {
        try db.exec("DELETE FROM visits");
        var buffer: [1024]u8 = undefined;
        const insert = try std.fmt.bufPrint(&buffer, "WITH RECURSIVE n(i) AS (VALUES(1) UNION ALL SELECT i+1 FROM n WHERE i < {d}) INSERT INTO visits(url,title,visited_at) SELECT 'https://example.test/page/' || i,'Example page ' || i,i FROM n", .{count});
        try db.execute(insert, &.{});
        try db.exec("VACUUM");
        const bytes = try db.scalar("PRAGMA page_count", &.{}) * try db.scalar("PRAGMA page_size", &.{});
        std.debug.print("PALETTE_STORAGE visits={d} database_bytes={d}\n", .{ count, bytes });
        var query_ms: [24]f64 = undefined;
        var render_ms: [24]f64 = undefined;
        var total_ms: [24]f64 = undefined;
        // One complete warmup, then two measured typing/backspace sequences.
        for (0..3) |pass| for (queries, 0..) |query, i| {
            const pool = o.pool();
            ui.native.textField(w.input).setText(query);
            const began = broder_test_clock();
            try w.filterResults();
            const searched = broder_test_clock();
            w.renderResults();
            send(w.native, "displayIfNeeded", void, .{});
            const finished = broder_test_clock();
            if (pass == 2) std.debug.print("PALETTE_QUERY query={s} query_ms={d:.3} render_ms={d:.3}\n", .{ query, (searched - began) * 1000, (finished - searched) * 1000 });
            if (pass > 0) {
                const index = (pass - 1) * queries.len + i;
                query_ms[index] = (searched - began) * 1000;
                render_ms[index] = (finished - searched) * 1000;
                total_ms[index] = (finished - began) * 1000;
            }
            o.release(pool);
        };
        inline for (.{ .{ "query", &query_ms }, .{ "render", &render_ms }, .{ "total", &total_ms } }) |entry| {
            std.mem.sort(f64, entry[1], {}, struct {
                fn less(_: void, x: f64, y: f64) bool {
                    return x < y;
                }
            }.less);
            std.debug.print("PALETTE_BENCH visits={d} stage={s} median_ms={d:.3} p95_ms={d:.3} max_ms={d:.3} samples=24\n", .{ count, entry[0], (entry[1][11] + entry[1][12]) / 2, entry[1][22], entry[1][23] });
        }
    }
    try benchmarkScans(w);
}
fn benchmarkScans(w: *Window) !void {
    const queries = [_][]const u8{ "absentneedle", "example", "cafe", "é", "ＴＹＰＥ" };
    for ([_]bool{ false, true }) |unicode| {
        if (unicode) try w.store.db.exec("UPDATE visits SET title='Café Ｔｙｐｅ—safe page '||id");
        for (queries) |query| {
            var samples: [5]f64 = undefined;
            for (0..6) |pass| {
                const pool = o.pool();
                ui.native.textField(w.input).setText(query);
                const began = broder_test_clock();
                try w.filterResults();
                const finished = broder_test_clock();
                if (pass > 0) samples[pass - 1] = (finished - began) * 1000;
                o.release(pool);
            }
            std.mem.sort(f64, &samples, {}, struct {
                fn less(_: void, x: f64, y: f64) bool {
                    return x < y;
                }
            }.less);
            std.debug.print("PALETTE_SCAN visits=100000 unicode={any} query={s} median_ms={d:.3} max_ms={d:.3} samples=5\n", .{ unicode, query, samples[2], samples[4] });
        }
    }
}

extern "c" fn broder_test_cookie_set(Id, [*:0]const u8) bool;
extern "c" fn broder_test_cookie_has(Id, [*:0]const u8) c_int;
extern "c" fn broder_test_private_download() Id;
fn websiteData(web: Id) Id {
    return send(send(web, "configuration", Id, .{}), "websiteDataStore", Id, .{});
}
fn testPrivateWindows(regular: *Window) !void {
    _ = try regular.store.add(.web, a.url("about:blank"), true);
    try regular.sync();
    regular.dismissPalette();
    const disk = regular.store.db;
    const regular_windows = try disk.scalar("SELECT count(*) FROM windows", &.{});
    const regular_visits = try disk.scalar("SELECT count(*) FROM visits", &.{});
    const before_private = windows.items.len;
    try std.testing.expect(try testShortcut(regular, "N", command | shift, 45));
    try std.testing.expectEqual(before_private + 1, windows.items.len);
    const private = windows.items[windows.items.len - 1];
    try std.testing.expectEqual(Window.Mode.private, private.mode);
    try std.testing.expectEqualStrings("New Tab — Broder — Private Browsing", o.text(send(private.native, "title", Id, .{})));
    defer if (!private.closed) send(private.native, "performClose:", void, .{@as(Id, null)});
    const separate = try makeWindowMode(null, null, true, .private, null);
    defer if (!separate.closed) send(separate.native, "performClose:", void, .{@as(Id, null)});
    // A separately requested private window starts clean; related windows inherit.
    try std.testing.expect(private.store.db.handle != disk.handle);
    try std.testing.expect(private.store.db.handle != separate.store.db.handle);
    try std.testing.expect(!send(private.session.?.website_data, "isPersistent", bool, .{}));
    try std.testing.expect(private.session.?.website_data != separate.session.?.website_data);
    try std.testing.expect(send(websiteData(regular.web()), "isPersistent", bool, .{}));
    const files = try private.store.db.query("PRAGMA database_list", &.{});
    {
        defer files.deinit();
        while (try files.next()) try std.testing.expectEqualStrings("", files.text(2));
    }
    try std.testing.expectEqual(@as(i64, 2), try private.store.db.scalar("PRAGMA temp_store", &.{}));
    try std.testing.expect(broder_test_cookie_set(private.session.?.website_data, "private-secret"));
    try std.testing.expectEqual(@as(c_int, 1), broder_test_cookie_has(private.session.?.website_data, "private-secret"));
    try std.testing.expectEqual(@as(c_int, 0), broder_test_cookie_has(separate.session.?.website_data, "private-secret"));
    try std.testing.expectEqual(@as(c_int, 0), broder_test_cookie_has(websiteData(regular.web()), "private-secret"));

    private.session.?.icons.fetch = broder_test_icon_fetch;
    const source = private.selected().?;
    try std.testing.expect(source.web == null and private.palette_embedded);
    try load(private, source, a.url("about:blank"));
    _ = send(source.web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Private sentinel</title><link rel=icon href=https://broder.test/private-only.png><h1>Private fixture</h1>"), a.url("https://private.broder.test/sentinel") });
    const deadline = model.now() + 8;
    while ((!eqText(send(source.web, "title", Id, .{}), "Private sentinel") or send(source.web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Private sentinel", o.text(send(source.web, "title", Id, .{})));
    // Exercise the same completion/recording path as ordinary browsing.
    didFinish(delegate, o.sel("webView:didFinishNavigation:"), source.web, source.navigation);
    try std.testing.expect(try private.store.db.scalar("SELECT count(*) FROM visits WHERE title='Private sentinel'", &.{}) > 0);
    const stored = try testJavaScript(source.web, "localStorage.setItem('private-sentinel','secret'); localStorage.getItem('private-sentinel')");
    defer o.release(stored);
    try std.testing.expectEqualStrings("secret", o.text(stored));
    const icon_deadline = model.now() + 8;
    while (source.favicon == null and model.now() < icon_deadline) pump();
    try std.testing.expect(source.favicon != null);
    try std.testing.expect(private.session.?.icons.entries.items.len > 0);
    try std.testing.expectEqual(@as(usize, 0), separate.session.?.icons.entries.items.len);
    for (icon_cache.entries.items) |entry| try std.testing.expect(!eqText(entry.key, "https://broder.test/private-only.png"));
    separate.session.?.icons.fetch = broder_test_icon_fetch;
    try load(separate, separate.selected().?, a.url("about:blank"));
    _ = send(separate.web(), "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Separate private root</title><link rel=icon href=https://broder.test/private-only.png>"), a.url("https://private.broder.test/other") });
    const separate_deadline = model.now() + 8;
    while ((!eqText(send(separate.web(), "title", Id, .{}), "Separate private root") or send(separate.web(), "isLoading", bool, .{})) and model.now() < separate_deadline) pump();
    try std.testing.expectEqualStrings("Separate private root", o.text(send(separate.web(), "title", Id, .{})));
    const isolated_storage = try testJavaScript(separate.web(), "localStorage.getItem('private-sentinel') || ''");
    defer o.release(isolated_storage);
    try std.testing.expectEqualStrings("", o.text(isolated_storage));
    const separate_icon_deadline = model.now() + 8;
    while (separate.selected().?.favicon == null and model.now() < separate_icon_deadline) pump();
    try std.testing.expect(separate.selected().?.favicon != null);
    // Identical icon URLs in independent groups are fetched and decoded separately.
    try std.testing.expect(separate.selected().?.favicon != source.favicon);
    for (icon_cache.entries.items) |entry| try std.testing.expect(!eqText(entry.key, "https://broder.test/private-only.png"));

    const closed = try private.store.add(.web, null, true);
    try private.store.db.execute("UPDATE tabs SET url='https://private.broder.test/closed',title='Closed private sentinel' WHERE id=?", &.{value(closed)});
    try private.store.close(closed);
    const reopened_tab = try private.store.reopen();
    try std.testing.expect(reopened_tab != null);
    try std.testing.expectEqualStrings("https://private.broder.test/closed", o.text(try private.store.db.string("SELECT url FROM tabs WHERE id=?", &.{value(reopened_tab)})));
    // Remove the fixture before sync to avoid contacting any external server.
    try private.store.close(reopened_tab);
    try private.store.select(source.id);
    try private.sync();
    try policies.set(private.store.db, .camera, "https://private.broder.test", .allow);
    try model.setZoom(private.store.db, a.url("https://private.broder.test"), 1.5);
    try std.testing.expectEqual(policies.Decision.ask, try policies.get(disk, .camera, "https://private.broder.test"));
    try std.testing.expectEqual(@as(f64, 1), try model.zoom(separate.store.db, a.url("https://private.broder.test")));
    const results = try regular.store.search("Private sentinel");
    {
        defer results.deinit();
        try std.testing.expect(!try results.next());
    }

    // Context-menu child window retains private storage and survives its parent.
    const menu = broder_test_context_menu(source.web, null, a.url("about:blank#private-child"), false);
    defer o.release(menu);
    send(menu, "performActionForItemAtIndex:", void, .{@as(usize, 1)});
    const child = windows.items[windows.items.len - 1];
    defer if (!child.closed) send(child.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(child.store.db.handle == private.store.db.handle);
    try std.testing.expect(websiteData(child.web()) == websiteData(source.web));
    try std.testing.expectEqual(Window.Mode.private, child.mode);
    try std.testing.expect(child.session == private.session);
    try std.testing.expect(child.iconCache() == private.iconCache());
    const child_results = try separate.store.search("Private sentinel");
    {
        defer child_results.deinit();
        while (try child_results.next()) try std.testing.expect(!std.mem.eql(u8, child_results.text(4), "tab"));
    }
    const config = o.new("WKWebViewConfiguration");
    defer o.release(config);
    const popup = createWeb(delegate, o.sel("webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"), source.web, config, null, null);
    try std.testing.expect(popup != null);
    try std.testing.expect(websiteData(popup) == websiteData(source.web));

    // Move the actual live web view; don't reload it or lose its DOM/storage.
    const original_web = source.web;
    try moveTab(private, 0);
    const moved = windows.items[windows.items.len - 1];
    defer if (!moved.closed) send(moved.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(moved.web() == original_web);
    // Inspector resources follow the inspected view after a move and inherit
    // its private session, even when another regular window is active.
    const moved_inspector = web_inspector.get(original_web);
    try std.testing.expect(send(moved_inspector, "delegate", Id, .{}) == delegate);
    send(delegate, "windowDidBecomeKey:", void, .{send(o.cls("NSNotification"), "notificationWithName:object:", Id, .{ str("NSWindowDidBecomeKeyNotification"), regular.native })});
    const before_inspector_windows = windows.items.len;
    send(send(moved_inspector, "delegate", Id, .{}), "inspector:openURLExternally:", void, .{ moved_inspector, a.url("about:blank#private-inspector-resource") });
    try std.testing.expectEqual(before_inspector_windows + 1, windows.items.len);
    const resource_window = windows.items[windows.items.len - 1];
    try std.testing.expectEqualStrings("about:blank#private-inspector-resource", o.text(resource_window.selected().?.url));
    try std.testing.expectEqual(Window.Mode.private, resource_window.mode);
    try std.testing.expect(resource_window.store.db.handle == moved.store.db.handle);
    try std.testing.expect(websiteData(resource_window.web()) == websiteData(original_web));
    send(resource_window.native, "performClose:", void, .{@as(Id, null)});
    const still_stored = try testJavaScript(moved.web(), "localStorage.getItem('private-sentinel')");
    defer o.release(still_stored);
    try std.testing.expectEqualStrings("secret", o.text(still_stored));
    const download = broder_test_private_download();
    defer o.release(download);
    becameDownload(delegate, o.sel("webView:navigationAction:didBecomeDownload:"), moved.web(), null, download);
    try std.testing.expectEqual(@as(i64, 1), try moved.store.db.scalar("SELECT count(*) FROM downloads WHERE source LIKE '%secret-download'", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try disk.scalar("SELECT count(*) FROM downloads WHERE source LIKE '%secret-download'", &.{}));
    downloadFinished(delegate, o.sel("downloadDidFinish:"), download);
    try moved.store.select(source.id);
    try moved.sync();

    send(private.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expect(private.downloadManager() == null);
    try std.testing.expectEqual(@as(c_int, 1), broder_test_cookie_has(websiteData(child.web()), "private-secret"));
    try std.testing.expect(try child.store.db.scalar("SELECT count(*) FROM visits", &.{}) > 0);
    try std.testing.expectEqual(regular_windows, try disk.scalar("SELECT count(*) FROM windows", &.{}));
    try std.testing.expectEqual(regular_visits, try disk.scalar("SELECT count(*) FROM visits", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try disk.scalar("SELECT count(*) FROM tabs WHERE url LIKE '%private.broder.test%'", &.{}));
    send(child.native, "performClose:", void, .{@as(Id, null)});
    try testPrivateDownload(moved, disk);
    try std.testing.expect(private.session == null and child.session == null and moved.session == null);
    try std.testing.expectError(error.InvalidParentWindow, makeWindowMode(null, null, true, .private, private));
    const fresh = try makeWindowMode(null, null, true, .private, null);
    defer send(fresh.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expectEqual(@as(c_int, 0), broder_test_cookie_has(fresh.session.?.website_data, "private-secret"));
    try std.testing.expectEqual(@as(i64, 0), try fresh.store.db.scalar("SELECT count(*) FROM visits", &.{}));
    try std.testing.expect(try fresh.store.reopen() == null);
    if (getenv("BRODER_SNAPSHOT")) |path| {
        var screenshot_path: [4096]u8 = undefined;
        try snapshot(fresh, try std.fmt.bufPrint(&screenshot_path, "{s}.private.png", .{std.mem.span(path)}));
        try fresh.presentPalette(false);
        try snapshot(fresh, try std.fmt.bufPrint(&screenshot_path, "{s}.private-palette.png", .{std.mem.span(path)}));
        fresh.dismissPalette();
        // Capture each built-in surface with the same chrome in both modes.
        for ([_]Window.Mode{ .regular, .private }) |mode| {
            const preview = try makeWindowMode(null, null, false, mode, null);
            defer send(preview.native, "performClose:", void, .{@as(Id, null)});
            try snapshot(preview, try std.fmt.bufPrint(&screenshot_path, "{s}.{s}-empty.png", .{ std.mem.span(path), @tagName(mode) }));
            for ([_]model.Kind{ .web, .history, .settings, .downloads }) |kind| {
                _ = try preview.store.add(kind, null, true);
                try preview.sync();
                try snapshot(preview, try std.fmt.bufPrint(&screenshot_path, "{s}.{s}-{s}.png", .{ std.mem.span(path), @tagName(mode), @tagName(kind) }));
            }
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_private_server_start(*c_int) Id;
extern "c" fn broder_test_private_server_stop(Id) void;
extern "c" fn broder_test_context_download(Id, Id) bool;
fn testPrivateDownload(w: *Window, regular: sql.Database) !void {
    const source_web = w.web();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    try w.store.db.setSetting("downloads.directory", a.absolute(directory));
    var buffer: [128]u8 = undefined;
    const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/download", .{port}));
    try load(w, w.selected().?, url);
    const deadline = model.now() + 10;
    while (try w.store.db.scalar("SELECT count(*) FROM downloads WHERE source=? AND status='completed'", &.{value(str(a.absolute(url)))}) == 0 and model.now() < deadline) pump();
    const destination = try w.store.db.string("SELECT destination FROM downloads WHERE source=? AND status='completed'", &.{value(str(a.absolute(url)))});
    try std.testing.expect(destination != null);
    try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT received_bytes=21 AND total_bytes=21 AND fraction=1 FROM downloads WHERE source=? AND status='completed'", &.{value(str(a.absolute(url)))}));
    const saved = o.retain(a.url(o.text(destination)));
    defer o.release(saved);
    const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{saved});
    const content = send(send(o.cls("NSString"), "alloc", Id, .{}), "initWithData:encoding:", Id, .{ data, @as(usize, 4) });
    defer o.release(content);
    try std.testing.expectEqualStrings("Broder download test\n", o.text(content));
    try std.testing.expectEqual(@as(i64, 0), try regular.scalar("SELECT count(*) FROM downloads WHERE source=?", &.{value(str(a.absolute(url)))}));
    try w.store.db.execute("INSERT INTO downloads(id,source,name,status,started_at) VALUES ('retry-private',?,'report','failed',0)", &.{value(str(a.absolute(url)))});
    const button = w.ui_scope.button(v(w.content), .{ .identifier = "retry-private" });
    retryDownload(w, button);
    const retried_deadline = model.now() + 10;
    while (!eqText(try w.store.db.string("SELECT status FROM downloads WHERE id='retry-private'", &.{}), "completed") and model.now() < retried_deadline) pump();
    try std.testing.expectEqualStrings("completed", o.text(try w.store.db.string("SELECT status FROM downloads WHERE id='retry-private'", &.{})));
    try std.testing.expect(websiteData(w.session.?.download_host) == websiteData(source_web));
    try std.testing.expect(!send(websiteData(w.session.?.download_host), "isPersistent", bool, .{}));
    send(w.native, "performClose:", void, .{@as(Id, null)});
    // Closing private storage forgets the record but never deletes saved files.
    try std.testing.expect(send(files, "fileExistsAtPath:", bool, .{send(saved, "path", Id, .{})}));
}

fn testDownloadInitiation() !void {
    download_manager = .{ .db = database.?, .delegate = delegate, .changed = downloadsChanged, .progress_changed = downloadsProgressChanged };
    defer {
        download_manager.?.deinit();
        download_manager = null;
    }
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        w.dismissPalette();
        // The selected destination need not exist yet.
        const download_directory = send(directory, "URLByAppendingPathComponent:", Id, .{str(@tagName(mode))});
        try w.store.db.setSetting("downloads.directory", a.absolute(download_directory));
        var buffer: [128]u8 = undefined;
        const page_url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/download-page", .{port}));
        try load(w, w.selected().?, page_url);
        try waitForPath(w.web(), "/download-page");
        const source = w.selected().?;
        const web = source.web;
        // Context-menu downloads use a separate WebKit delegate callback.
        // Deliver real image transfers through that registered selector.
        const image_url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/download-image.png", .{port}));
        for (0..2) |attempt| {
            try w.store.select(source.id);
            try w.sync();
            const before = try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{});
            try std.testing.expect(broder_test_context_download(web, image_url));
            const deadline = model.now() + 8;
            while (try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}) == before and model.now() < deadline) pump();
            try std.testing.expectEqual(before + 1, try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}));
            try std.testing.expectEqual(model.Kind.downloads, w.selected().?.kind);
            try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT count(*) FROM tabs WHERE window_id=? AND kind='downloads'", &.{value(w.store.window)}));
            const destination = a.url(o.text(try w.store.db.string("SELECT destination FROM downloads WHERE source=? ORDER BY started_at DESC LIMIT 1", &.{value(str(a.absolute(image_url)))})));
            try std.testing.expectEqualStrings(if (attempt == 0) "download-image.png" else "download-image (1).png", o.text(send(destination, "lastPathComponent", Id, .{})));
            const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{destination});
            const expected = @embedFile("fixtures/favicon.png");
            try std.testing.expectEqual(expected.len, send(data, "length", usize, .{}));
            try std.testing.expectEqualSlices(u8, expected, send(data, "bytes", [*]const u8, .{})[0..expected.len]);
            try std.testing.expectEqualStrings("/download-page", o.text(send(send(web, "URL", Id, .{}), "path", Id, .{})));
        }
        const cases = .{
            .{ "document.getElementById('attachment').click(); true", "Broder attachment test\n", "attachment.txt" },
            .{ "save('/inline-download', 'javascript.txt'); true", "Broder attachment test\n", "javascript.txt" },
            .{ "saveBlob(); true", "Broder blob test\n", "blob.txt" },
            .{ "fetch('/inline-download').then(r => r.blob()).then(b => save(URL.createObjectURL(b), 'fetch.txt')); true", "Broder attachment test\n", "fetch.txt" },
            .{ "save('data:text/plain,Broder%20data%20test%0A', 'data.txt'); true", "Broder data test\n", "data.txt" },
        };
        inline for (cases) |case| {
            errdefer std.debug.print("Download fixture failed ({s}): {s}; status={s}; error={s}\n", .{ @tagName(mode), case[0], o.text(w.store.db.string("SELECT status FROM downloads ORDER BY started_at DESC LIMIT 1", &.{}) catch null), o.text(w.store.db.string("SELECT error FROM downloads ORDER BY started_at DESC LIMIT 1", &.{}) catch null) });
            const before = try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{});
            try w.store.select(source.id);
            try w.sync();
            const result = try testJavaScript(web, case[0]);
            o.release(result);
            const deadline = model.now() + 8;
            while (try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}) == before and model.now() < deadline) pump();
            try std.testing.expectEqual(before + 1, try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}));
            const destination = try w.store.db.string("SELECT destination FROM downloads WHERE status='completed' ORDER BY started_at DESC LIMIT 1", &.{});
            try std.testing.expectEqualStrings(case[2], o.text(send(a.url(o.text(destination)), "lastPathComponent", Id, .{})));
            const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(o.text(destination))});
            const content = send(send(o.cls("NSString"), "alloc", Id, .{}), "initWithData:encoding:", Id, .{ data, @as(usize, 4) });
            defer o.release(content);
            try std.testing.expectEqualStrings(case[1], o.text(content));
            try std.testing.expectEqualStrings("/download-page", o.text(send(send(web, "URL", Id, .{}), "path", Id, .{})));
            try std.testing.expectEqual(model.Kind.downloads, w.selected().?.kind);
            try std.testing.expectEqual(@as(i64, 1), try w.store.db.scalar("SELECT count(*) FROM tabs WHERE window_id=? AND kind='downloads'", &.{value(w.store.window)}));
        }
        const pdf_url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/inline.pdf", .{port}));
        try w.store.select(source.id);
        try w.sync();
        try load(w, source, pdf_url);
        try waitForPath(web, "/inline.pdf");
        const pdf_data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{pdf_url});
        try std.testing.expect(send(pdf_data, "length", usize, .{}) > 100);
        for (0..2) |attempt| {
            try w.store.select(source.id);
            try w.sync();
            const before_pdf = try w.store.db.scalar("SELECT count(*) FROM downloads WHERE source=? AND status='completed'", &.{.{ .text = a.absolute(pdf_url) }});
            send(delegate, "_webView:saveDataToFile:suggestedFilename:mimeType:originatingURL:", void, .{ web, pdf_data, str("inline.pdf"), str("application/pdf"), pdf_url });
            try std.testing.expectEqual(before_pdf + 1, try w.store.db.scalar("SELECT count(*) FROM downloads WHERE source=? AND status='completed'", &.{.{ .text = a.absolute(pdf_url) }}));
            const saved_pdf = a.url(o.text(try w.store.db.string("SELECT destination FROM downloads WHERE source=? ORDER BY started_at DESC LIMIT 1", &.{.{ .text = a.absolute(pdf_url) }})));
            try std.testing.expectEqualStrings(if (attempt == 0) "inline.pdf" else "inline (1).pdf", o.text(send(saved_pdf, "lastPathComponent", Id, .{})));
            const saved_data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{saved_pdf});
            try std.testing.expectEqual(send(pdf_data, "length", usize, .{}), send(saved_data, "length", usize, .{}));
            try std.testing.expectEqualSlices(u8, send(pdf_data, "bytes", [*]const u8, .{})[0..send(pdf_data, "length", usize, .{})], send(saved_data, "bytes", [*]const u8, .{})[0..send(saved_data, "length", usize, .{})]);
            try std.testing.expectEqual(model.Kind.downloads, w.selected().?.kind);
        }
    }
    try database.?.execute("DELETE FROM settings WHERE key='downloads.directory'", &.{});
}

fn findDownloadButton(view: Id, title: []const u8, id: []const u8) Id {
    if (send(view, "isKindOfClass:", bool, .{o.cls("NSButton")}) and eqText(send(view, "title", Id, .{}), title) and (id.len == 0 or eqText(send(view, "identifier", Id, .{}), id))) return view;
    const children = send(view, "subviews", Id, .{});
    for (0..send(children, "count", usize, .{})) |i| {
        if (findDownloadButton(send(children, "objectAtIndex:", Id, .{i}), title, id)) |button| return button;
    }
    return null;
}

fn testDownloadProgressEvents() !void {
    download_manager = .{ .db = database.?, .delegate = delegate, .changed = downloadsChanged, .progress_changed = downloadsProgressChanged };
    defer {
        download_manager.?.deinit();
        download_manager = null;
    }
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, null, true, mode, null);
        defer closeWindow(w);
        w.dismissPalette();
        try w.store.db.setSetting("downloads.directory", a.absolute(directory));
        var buffer: [128]u8 = undefined;
        const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/slow", .{port}));
        try load(w, w.selected().?, url);
        const deadline = model.now() + 8;
        const query = "SELECT id FROM downloads WHERE source=? AND status='downloading' AND received_bytes>0 AND total_bytes>received_bytes AND fraction>0 AND fraction<1";
        var id: Id = null;
        while (id == null and model.now() < deadline) {
            pump();
            id = try w.store.db.string(query, &.{value(str(a.absolute(url)))});
        }
        try std.testing.expect(id != null);
        try std.testing.expectEqual(model.Kind.downloads, w.selected().?.kind);
        try std.testing.expectEqual(@as(usize, 1), w.download_progress.items.len);
        const native_page = w.native_page;
        const row = w.download_progress.items[0];
        const initial_fraction = send(ui.native.id(row.progress), "doubleValue", f64, .{});
        const progress_deadline = model.now() + 8;
        while (send(ui.native.id(row.progress), "doubleValue", f64, .{}) <= initial_fraction and model.now() < progress_deadline) pump();
        try std.testing.expect(send(ui.native.id(row.progress), "doubleValue", f64, .{}) > initial_fraction);
        try std.testing.expect(w.native_page == native_page);
        try std.testing.expectEqualStrings(o.text(downloadBytes(try w.store.db.scalar("SELECT received_bytes FROM downloads WHERE id=?", &.{value(id)}), try w.store.db.scalar("SELECT total_bytes FROM downloads WHERE id=?", &.{value(id)}))), o.text(send(ui.native.id(row.label), "stringValue", Id, .{})));
        const manager = w.downloadManager().?;
        const cancel_button = findDownloadButton(w.native_page, "Cancel", o.text(id));
        try std.testing.expect(cancel_button != null);
        try testClick(cancel_button);
        const cancel_deadline = model.now() + 8;
        while (!eqText(try w.store.db.string("SELECT status FROM downloads WHERE id=?", &.{value(id)}), "cancelled") and model.now() < cancel_deadline) pump();
        try std.testing.expectEqualStrings("cancelled", o.text(try w.store.db.string("SELECT status FROM downloads WHERE id=?", &.{value(id)})));
        // Retry from the source so the fixture need not implement HTTP ranges.
        try w.store.db.execute("UPDATE downloads SET resume_data=NULL WHERE id=?", &.{value(id)});
        const retry_button = findDownloadButton(w.native_page, "Retry", o.text(id));
        try std.testing.expect(retry_button != null);
        try testClick(retry_button);
        const retry_deadline = model.now() + 8;
        const previous_bytes = try w.store.db.scalar("SELECT received_bytes FROM downloads WHERE id=?", &.{value(id)});
        while (try w.store.db.scalar("SELECT received_bytes FROM downloads WHERE id=?", &.{value(id)}) == previous_bytes and model.now() < retry_deadline) pump();
        try std.testing.expect(try w.store.db.scalar("SELECT received_bytes FROM downloads WHERE id=?", &.{value(id)}) != previous_bytes);
        manager.cancel(o.text(id));
        const final_deadline = model.now() + 8;
        while (!eqText(try w.store.db.string("SELECT status FROM downloads WHERE id=?", &.{value(id)}), "cancelled") and model.now() < final_deadline) pump();
        try std.testing.expectEqualStrings("cancelled", o.text(try w.store.db.string("SELECT status FROM downloads WHERE id=?", &.{value(id)})));
        const clear_button = findDownloadButton(w.native_page, "Clear Finished", "");
        try std.testing.expect(clear_button != null);
        try testClick(clear_button);
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM downloads", &.{}));
    }
    try database.?.execute("DELETE FROM settings WHERE key='downloads.directory'", &.{});
}

extern "c" fn broder_test_drag_create(Id, Id, Id, f64) Id;
extern "c" fn broder_test_drag_dispose(Id) void;
extern "c" fn broder_test_drag_location(Id, Id, f64, f64) void;
extern "c" fn broder_test_drag_file_urls_only(Id, Id) void;
extern "c" fn broder_test_drag_target(Id) Id;
extern "c" fn broder_test_drag_images(Id) bool;
extern "c" fn broder_test_tab_drag_start(Id) bool;
extern "c" fn broder_test_tab_ghost_pixels(Id) bool;
extern "c" fn broder_test_tab_drag_fixed_size(Id, bool) bool;
extern "c" fn broder_test_tab_drag_end(Id, bool) void;
extern "c" fn broder_test_tab_drag_release(Id, f64, f64, bool) void;
extern "c" fn broder_test_tab_preview_contents(Id) bool;
extern "c" fn broder_test_tab_drag_move(Id, Id, f64, f64) void;
const DragArtifactWindow = extern struct { native: Id, hidden: bool, closed: bool, tabs: Id };
extern "c" fn broder_test_drag_artifacts_begin() bool;
extern "c" fn broder_test_drag_artifacts_finish(bool) void;
extern "c" fn broder_test_drag_artifact([*:0]const u8, [*:0]const u8, [*:0]const u8, Id, [*]const DragArtifactWindow, usize) bool;

fn testTabDragArtifacts() !void {
    try std.testing.expect(broder_test_drag_artifacts_begin());
    var passed = false;
    defer broder_test_drag_artifacts_finish(passed);
    const old_appearance = o.retain(send(application, "appearance", Id, .{}));
    const old_current = o.retain(send(o.cls("NSAppearance"), "currentAppearance", Id, .{}));
    defer {
        send(application, "setAppearance:", void, .{old_appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{old_current});
        o.release(old_appearance);
        o.release(old_current);
    }
    try testTabGhostAppearance();
    const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str("NSAppearanceNameAqua")});
    send(application, "setAppearance:", void, .{appearance});
    send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
    try testTabDragging();
    try testMultiWindowTabDragging();
    passed = true;
}

fn testTabGhostAppearance() !void {
    const w = try makeWindowWithInitial(null, null, false);
    defer send(w.native, "performClose:", void, .{@as(Id, null)});
    _ = try w.store.add(.web, null, false);
    try w.sync();
    dragFixtureWindow(w, 100, 300);
    const cell = &w.tabs.items[0].cell.?;
    const button = ui.native.id(cell.button);
    const bytes = @embedFile("fixtures/favicon.png");
    const data = send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ bytes.ptr, bytes.len });
    const favicon = send(send(o.cls("NSImage"), "alloc", Id, .{}), "initWithData:", Id, .{data});
    defer o.release(favicon);
    for ([_][:0]const u8{ "dark", "light" }) |name| {
        const appearance = send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (std.mem.eql(u8, name, "dark")) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")});
        send(application, "setAppearance:", void, .{appearance});
        send(o.cls("NSAppearance"), "setCurrentAppearance:", void, .{appearance});
        send(w.native, "setAppearance:", void, .{appearance});
        cell.selected = null;
        cell.update(0, "Glass tab drag", true, favicon, "globe");
        try std.testing.expect(broder_test_tab_drag_start(button));
        defer broder_test_tab_drag_end(button, false);
        try dragSnapshot("glass-ghost", name, "Actual tab ghost: transparent corners, translucent capsule, opaque favicon and title.", button, &.{w});
        if (cell.glass != null) try std.testing.expect(broder_test_tab_ghost_pixels(button));
        // Render the production ghost panel itself, including its clear
        // background, without ever ordering it onto the desktop.
        const image = send(button, "dragTabImage", Id, .{});
        const size = send(image, "size", o.Size, .{});
        const rect = o.rect(0, 0, size.width, size.height);
        const overlay = @import("tab_drag.zig").broder_tab_overlay_create(rect, image, rect);
        defer o.release(overlay);
        send(overlay, "setAppearance:", void, .{appearance});
        try tabGoldenView(send(overlay, "contentView", Id, .{}), name, "tab-drag-ghost");
    }
}

fn dragSnapshot(scenario: [:0]const u8, stage: [:0]const u8, description: [:0]const u8, source: Id, fixtures: []const *Window) !void {
    if (getenv("BRODER_DRAG_SNAPSHOTS") == null) return;
    var entries: [8]DragArtifactWindow = undefined;
    std.debug.assert(fixtures.len <= entries.len);
    for (fixtures, 0..) |w, i| {
        var buffer: [8192]u8 = undefined;
        var used: usize = 0;
        for (w.tabs.items, 0..) |tab, index| {
            const cell = tab.cell orelse continue;
            const line = try std.fmt.bufPrint(buffer[used..], "[{d}] {s}{s}: x={d:.1}, preview_index={?}, hidden={any}\n", .{
                index,                      o.text(tab.title), if (tab == w.selected()) " (selected)" else "",
                cell.root.frame().origin.x, cell.drag_index,   send(ui.native.id(cell.root), "isHidden", bool, .{}),
            });
            used += line.len;
        }
        entries[i] = .{ .native = w.native, .hidden = w.tab_drag_window_hidden, .closed = w.closed, .tabs = str(buffer[0..used]) };
    }
    try std.testing.expect(broder_test_drag_artifact(scenario.ptr, stage.ptr, description.ptr, source, entries[0..fixtures.len].ptr, fixtures.len));
    try std.testing.expect(broder_test_desktop_isolated());
}

fn dragFixtureWindow(w: *Window, x: f64, y: f64) void {
    send(w.native, "setFrame:display:", void, .{ o.rect(x, y, 900, 540), true });
    send(w.native, "setAppearance:", void, .{send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(if (w.mode == .private) "NSAppearanceNameDarkAqua" else "NSAppearanceNameAqua")})});
}

fn testTabDragging() !void {
    const w = try makeWindowWithInitial(null, null, false);
    defer send(w.native, "performClose:", void, .{@as(Id, null)});
    for (0..8) |_| _ = try w.store.add(.web, null, false);
    for ([_][]const u8{ "Workspace", "Documentation", "Project", "Issues", "Pull requests", "Notes", "Downloads", "History" }, 0..) |title, index| {
        try w.store.db.execute("UPDATE tabs SET title=? WHERE window_id=? AND position=?", &.{ .{ .text = title }, value(w.store.window), .{ .integer = @intCast(index) } });
    }
    try w.sync();
    dragFixtureWindow(w, 100, 300);
    // Later click regressions need the reordered tab to remain in the viewport.
    send(w.native, "setFrame:display:", void, .{ o.rect(100, 300, 1180, 540), true });
    errdefer dragSnapshot("reordering", "failure", "State at the failing assertion, before fixture teardown.", ui.native.id(w.selected().?.cell.?.button), &.{w}) catch {};
    const first = w.tabs.items[0];
    const second = w.tabs.items[1];
    const third = w.tabs.items[2];
    const button = ui.native.id(first.cell.?.button);
    const web = first.web;
    const cell = ui.native.id(first.cell.?.root);
    const indicator = send(w.strip_doc, "insertion", Id, .{});
    try dragSnapshot("reordering", "before-drag", "Original order. The source is Workspace.", button, &.{w});
    try std.testing.expect(broder_test_tab_drag_start(button));
    try dragSnapshot("reordering", "drag-start", "The source cell is hidden and its tab image becomes the ghost.", button, &.{w});
    try std.testing.expect(broder_test_tab_drag_fixed_size(button, false));
    try std.testing.expect(w.palette_embedded and w.input != null and w.selected() == first);
    try std.testing.expect(send(cell, "isHidden", bool, .{}));
    // Hovering anywhere in the source's gap keeps its current position.
    for ([_]f64{ 0.25, 0.75 }) |fraction| {
        const unchanged = broder_test_drag_create(w.strip_doc, button, null, w.tabLayout().x(0) + w.tabLayout().width * fraction);
        defer broder_test_drag_dispose(unchanged);
        try std.testing.expectEqual(@as(usize, 16), send(w.strip_doc, "draggingUpdated:", usize, .{unchanged}));
        try std.testing.expect(send(indicator, "isHidden", bool, .{}));
    }
    // Entering the next tab's leading edge swaps immediately, while its gutter
    // and the source gap hold the preview steady through repeated updates.
    const boundary = broder_test_drag_create(w.strip_doc, button, null, w.tabLayout().x(1) - 0.1);
    defer broder_test_drag_dispose(boundary);
    broder_test_tab_drag_move(button, w.strip_doc, w.tabLayout().x(1) - 0.1, 20);
    _ = send(w.strip_doc, "draggingUpdated:", usize, .{boundary});
    try dragSnapshot("reordering", "before-right-boundary", "Just before the next tab's bounds: no reorder.", button, &.{w});
    try std.testing.expectEqual(@as(?usize, 0), first.cell.?.drag_index);
    broder_test_drag_location(boundary, w.strip_doc, w.tabLayout().x(1), 20);
    broder_test_tab_drag_move(button, w.strip_doc, w.tabLayout().x(1), 20);
    for (0..3) |_| {
        _ = send(w.strip_doc, "draggingUpdated:", usize, .{boundary});
        try std.testing.expectEqual(@as(?usize, 1), first.cell.?.drag_index);
        try std.testing.expectEqual(w.tabLayout().x(0), second.cell.?.root.frame().origin.x);
    }
    try dragSnapshot("reordering", "at-right-boundary", "At the leading edge: Documentation moves left, without a blue insertion marker.", button, &.{w});
    broder_test_drag_location(boundary, w.strip_doc, w.tabLayout().x(0) + w.tabLayout().width + 0.1, 20);
    broder_test_tab_drag_move(button, w.strip_doc, w.tabLayout().x(0) + w.tabLayout().width + 0.1, 20);
    _ = send(w.strip_doc, "draggingUpdated:", usize, .{boundary});
    try dragSnapshot("reordering", "gutter-holds-order", "Moving into the gutter retains the preview order.", button, &.{w});
    try std.testing.expectEqual(@as(?usize, 1), first.cell.?.drag_index);
    broder_test_drag_location(boundary, w.strip_doc, w.tabLayout().x(0) + w.tabLayout().width, 20);
    broder_test_tab_drag_move(button, w.strip_doc, w.tabLayout().x(0) + w.tabLayout().width, 20);
    _ = send(w.strip_doc, "draggingUpdated:", usize, .{boundary});
    try dragSnapshot("reordering", "at-left-boundary", "At the left tab's trailing edge: Workspace returns to its original slot.", button, &.{w});
    try std.testing.expectEqual(@as(?usize, 0), first.cell.?.drag_index);
    const moving = broder_test_drag_create(w.strip_doc, button, null, w.tabLayout().x(2));
    defer broder_test_drag_dispose(moving);
    broder_test_tab_drag_move(button, w.strip_doc, w.tabLayout().x(2), 20);
    try std.testing.expectEqual(@as(usize, 16), send(w.strip_doc, "draggingEntered:", usize, .{moving}));
    try dragSnapshot("reordering", "jump-two-slots", "Both neighbors move left; saved order remains unchanged until drop.", button, &.{w});
    try std.testing.expectEqual(@as(usize, 3), w.tab_drop_slot);
    try std.testing.expect(send(indicator, "isHidden", bool, .{}));
    try std.testing.expectEqual(w.tabLayout().x(0), second.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(1), third.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(2), first.cell.?.root.frame().origin.x);
    // Previewing does not mutate the saved order, action tags, selection or page.
    try std.testing.expect(w.tabs.items[0] == first and w.tabs.items[1] == second and w.tabs.items[2] == third);
    try std.testing.expectEqual(@as(isize, 1), send(ui.native.id(second.cell.?.button), "tag", isize, .{}));
    try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT position FROM tabs WHERE id=?", &.{.{ .text = o.text(first.id) }}));
    send(moving, "setAnimatesToDestination:", void, .{true});
    try std.testing.expect(send(w.strip_doc, "prepareForDragOperation:", bool, .{moving}));
    try std.testing.expect(!send(moving, "animatesToDestination", bool, .{}));
    try std.testing.expect(send(w.strip_doc, "performDragOperation:", bool, .{moving}));
    try dragSnapshot("reordering", "drop-before-handoff", "Order is committed while the real source cell remains hidden.", button, &.{w});
    try std.testing.expect(w.tabs.items[0] == second and w.tabs.items[1] == third and w.tabs.items[2] == first);
    try std.testing.expect(w.selected() == first and first.web == web and ui.native.id(first.cell.?.button) == button);
    try std.testing.expect(!w.tab_drag_active and send(indicator, "isHidden", bool, .{}));
    try std.testing.expect(send(cell, "isHidden", bool, .{}));
    broder_test_tab_drag_end(button, true);
    try dragSnapshot("reordering", "drag-end", "The real cell is visible at its new position and the ghost is gone.", button, &.{w});
    try std.testing.expect(!send(cell, "isHidden", bool, .{}));
    // Cancelling and incompatible-window drops cannot change either order.
    try std.testing.expect(broder_test_tab_drag_start(button));
    const cancelled = broder_test_drag_create(w.strip_doc, button, null, 30);
    defer broder_test_drag_dispose(cancelled);
    broder_test_tab_drag_move(button, w.strip_doc, 30, 20);
    _ = send(w.strip_doc, "draggingEntered:", usize, .{cancelled});
    try dragSnapshot("cancellation", "active-reorder", "A second drag previews Workspace at the left edge.", button, &.{w});
    try std.testing.expectEqual(w.tabLayout().x(0), first.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(1), second.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(2), third.cell.?.root.frame().origin.x);
    send(w.strip_doc, "draggingExited:", void, .{cancelled});
    broder_test_tab_drag_move(button, w.root, 400, 200);
    try dragSnapshot("cancellation", "outside-strip", "Leaving the strip restores neighbors while keeping the source cell hidden.", button, &.{w});
    try std.testing.expect(w.tabs.items[2] == first and !w.tab_drag_active);
    try std.testing.expectEqual(w.tabLayout().x(0), second.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(1), third.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(2), first.cell.?.root.frame().origin.x);
    try std.testing.expect(send(indicator, "isHidden", bool, .{}));
    try std.testing.expect(send(cell, "isHidden", bool, .{})); // Still dragging outside.
    // Re-entering and reversing to either side of the source restores its slot.
    for ([_]f64{ 0.25, 0.75 }) |fraction| {
        _ = send(w.strip_doc, "draggingEntered:", usize, .{cancelled});
        try std.testing.expectEqual(w.tabLayout().x(0), first.cell.?.root.frame().origin.x);
        const unchanged = broder_test_drag_create(w.strip_doc, button, null, w.tabLayout().x(2) + w.tabLayout().width * fraction);
        defer broder_test_drag_dispose(unchanged);
        _ = send(w.strip_doc, "draggingUpdated:", usize, .{unchanged});
        try std.testing.expect(send(indicator, "isHidden", bool, .{}));
        try std.testing.expectEqual(w.tabLayout().x(0), second.cell.?.root.frame().origin.x);
        try std.testing.expectEqual(w.tabLayout().x(1), third.cell.?.root.frame().origin.x);
        try std.testing.expectEqual(w.tabLayout().x(2), first.cell.?.root.frame().origin.x);
        try std.testing.expect(send(w.strip_doc, "performDragOperation:", bool, .{unchanged}));
        try std.testing.expect(w.tabs.items[2] == first and send(cell, "isHidden", bool, .{}));
    }
    broder_test_tab_drag_end(button, false);
    try dragSnapshot("cancellation", "cancelled", "Cancellation restores the committed order and reveals the source cell.", button, &.{w});
    try std.testing.expect(!send(cell, "isHidden", bool, .{}));
    // Escape can end the source while the destination still has a live preview.
    // Restore its final frame while hidden, before handing back the real cell.
    try std.testing.expect(broder_test_tab_drag_start(button));
    broder_test_tab_drag_move(button, w.strip_doc, 30, 20);
    _ = send(w.strip_doc, "draggingEntered:", usize, .{cancelled});
    try dragSnapshot("cancellation", "cancel-with-active-preview", "Cancellation can begin with a destination preview still active.", button, &.{w});
    try std.testing.expectEqual(w.tabLayout().x(0), first.cell.?.root.frame().origin.x);
    broder_test_tab_drag_end(button, false);
    try dragSnapshot("cancellation", "active-preview-restored", "The preview is cleared before the real cell is revealed.", button, &.{w});
    try std.testing.expect(!w.tab_drag_active and !send(cell, "isHidden", bool, .{}));
    try std.testing.expect(w.tabs.items[2] == first and first.cell.?.drag_index == null);
    try std.testing.expectEqual(w.tabLayout().x(2), first.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(0), second.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(w.tabLayout().x(1), third.cell.?.root.frame().origin.x);
    const other = try makeWindowMode(null, null, false, .private, null);
    defer send(other.native, "performClose:", void, .{@as(Id, null)});
    try std.testing.expectEqual(@as(usize, 0), send(other.strip_doc, "draggingEntered:", usize, .{moving}));
    try std.testing.expect(!send(other.strip_doc, "performDragOperation:", bool, .{moving}));
    try std.testing.expectEqual(@as(usize, 0), other.tabs.items.len);
    // Both edges reorder directly, with every cell inside the fixed strip.
    const edge = broder_test_drag_create(w.strip_doc, button, null, 2);
    defer broder_test_drag_dispose(edge);
    _ = send(w.strip_doc, "draggingUpdated:", usize, .{edge});
    try std.testing.expectEqual(@as(?usize, 0), first.cell.?.drag_index);
    send(w.strip_doc, "draggingExited:", void, .{edge});
    const right_edge = broder_test_drag_create(w.strip_doc, button, null, native_ui.bounds(w.strip).size.width - 2);
    defer broder_test_drag_dispose(right_edge);
    _ = send(w.strip_doc, "draggingUpdated:", usize, .{right_edge});
    try std.testing.expectEqual(@as(?usize, 7), first.cell.?.drag_index);
    try std.testing.expectEqual(native_ui.bounds(w.strip).size.width, native_ui.bounds(w.strip_doc).size.width);
    send(w.strip_doc, "draggingExited:", void, .{right_edge});
    // Files use Foundation URLs and real WebKit loads, including relative assets.
    const manager = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(manager, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(manager, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(manager, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    const html = send(directory, "URLByAppendingPathComponent:", Id, .{str("Café # 100%.html")});
    const text = send(directory, "URLByAppendingPathComponent:", Id, .{str("notes.txt")});
    const script = send(directory, "URLByAppendingPathComponent:", Id, .{str("asset.js")});
    try std.testing.expect(send(str("document.body.dataset.loaded = 'relative asset';"), "writeToURL:atomically:encoding:error:", bool, .{ script, true, @as(usize, 4), @as(Id, null) }));
    try std.testing.expect(send(str("<!doctype html><title>Dropped file</title><body><h1>Local document</h1><script src=asset.js></script>"), "writeToURL:atomically:encoding:error:", bool, .{ html, true, @as(usize, 4), @as(Id, null) }));
    try std.testing.expect(send(str("Dropped plain text"), "writeToURL:atomically:encoding:error:", bool, .{ text, true, @as(usize, 4), @as(Id, null) }));
    const urls = [_]Id{ html, text };
    const files = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &urls, @as(usize, urls.len) });
    const incoming = broder_test_drag_create(w.strip_doc, null, files, w.tabLayout().x(1) - 5);
    defer broder_test_drag_dispose(incoming);
    const count = w.tabs.items.len;
    try std.testing.expectEqual(@as(usize, 1), send(w.strip_doc, "draggingEntered:", usize, .{incoming}));
    try std.testing.expectEqual(@as(usize, 2), send(incoming, "numberOfValidItemsForDrop", usize, .{}));
    send(w.strip_doc, "updateDraggingItemsForDrag:", void, .{incoming});
    try std.testing.expect(broder_test_drag_images(incoming));
    try tabSnapshot(w, "light", "file-drop-insertion");
    try std.testing.expect(send(w.strip_doc, "performDragOperation:", bool, .{incoming}));
    try std.testing.expectEqual(count + 2, w.tabs.items.len);
    try std.testing.expect(w.tabs.items[0] == second and w.tabs.items[3] == third and w.tabs.items[4] == first);
    const file_tab = w.tabs.items[1];
    try std.testing.expect(w.selected() == file_tab);
    try std.testing.expectEqualStrings(a.absolute(html), o.text(file_tab.url));
    try std.testing.expectEqualStrings(a.absolute(text), o.text(w.tabs.items[2].url));
    try waitForPath(file_tab.web, o.text(send(html, "path", Id, .{})));
    const loaded = try testJavaScript(file_tab.web, "document.body.dataset.loaded");
    defer o.release(loaded);
    try std.testing.expectEqualStrings("relative asset", o.text(loaded));
    try waitForPath(w.tabs.items[2].web, o.text(send(text, "path", Id, .{})));
    const plain = try testJavaScript(w.tabs.items[2].web, "document.body.innerText.trim()");
    defer o.release(plain);
    try std.testing.expectEqualStrings("Dropped plain text", o.text(plain));
    // Unknown binary formats get an explanation at the file URL, never a download.
    const binary = send(directory, "URLByAppendingPathComponent:", Id, .{str("archive.zip")});
    const bytes = [_]u8{ 0x50, 0x4b, 3, 4, 0, 0, 0, 0, 0, 0, 0xff };
    const data = send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ &bytes, @as(usize, bytes.len) });
    try std.testing.expect(send(data, "writeToURL:atomically:", bool, .{ binary, true }));
    const unsupported_files = send(o.cls("NSArray"), "arrayWithObject:", Id, .{binary});
    const unsupported = broder_test_drag_create(other.strip_doc, null, unsupported_files, 30);
    defer broder_test_drag_dispose(unsupported);
    try std.testing.expect(send(other.strip_doc, "performDragOperation:", bool, .{unsupported}));
    const unsupported_web = other.selected().?.web;
    const deadline = model.now() + 8;
    while (!eqText(send(unsupported_web, "title", Id, .{}), "Cannot preview this file") and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Cannot preview this file", o.text(send(unsupported_web, "title", Id, .{})));
    try std.testing.expectEqualStrings(a.absolute(binary), a.absolute(send(unsupported_web, "URL", Id, .{})));
    // Missing files and directories do not manufacture empty tabs.
    const invalid_urls = [_]Id{ directory, send(directory, "URLByAppendingPathComponent:", Id, .{str("missing.html")}) };
    const invalid_files = send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &invalid_urls, @as(usize, 2) });
    const invalid = broder_test_drag_create(w.strip_doc, null, invalid_files, 20);
    defer broder_test_drag_dispose(invalid);
    try std.testing.expectEqual(@as(usize, 0), send(w.strip_doc, "draggingEntered:", usize, .{invalid}));
    try std.testing.expect(!send(w.strip_doc, "performDragOperation:", bool, .{invalid}));
    try std.testing.expectEqual(count + 2, w.tabs.items.len);
    // Existing click behavior and close-button indexing survive a drag/reorder.
    try testClick(button);
    try std.testing.expect(w.selected() == first);
    try testClick(button);
    try std.testing.expect(w.input != null);
    w.dismissPalette();
    try testClick(ui.native.id(first.cell.?.close));
    try std.testing.expectEqual(count + 1, w.tabs.items.len);
    try std.testing.expect(broder_test_desktop_isolated());
}

const TestFiles = struct {
    directory: Id,
    urls: Id,
    fn init() !TestFiles {
        const manager = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
        const directory = send(send(manager, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
        try std.testing.expect(send(manager, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
        const text = send(directory, "URLByAppendingPathComponent:", Id, .{str("Café # 100%.txt")});
        const binary = send(directory, "URLByAppendingPathComponent:", Id, .{str("bytes.bin")});
        try std.testing.expect(send(str("upload"), "writeToURL:atomically:encoding:error:", bool, .{ text, true, @as(usize, 4), @as(Id, null) }));
        const bytes = [_]u8{ 0, 255, 10, 128 };
        const data = send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ &bytes, @as(usize, bytes.len) });
        try std.testing.expect(send(data, "writeToURL:atomically:", bool, .{ binary, true }));
        const urls = [_]Id{ text, binary };
        return .{ .directory = o.retain(directory), .urls = o.retain(send(o.cls("NSArray"), "arrayWithObjects:count:", Id, .{ &urls, @as(usize, urls.len) })) };
    }
    fn deinit(self: TestFiles) void {
        _ = send(send(o.cls("NSFileManager"), "defaultManager", Id, .{}), "removeItemAtURL:error:", bool, .{ self.directory, @as(Id, null) });
        o.release(self.directory);
        o.release(self.urls);
    }
};
var file_fixture_sequence: usize = 0;
fn testFilePage(web: Id) !void {
    file_fixture_sequence += 1;
    var title_buffer: [80]u8 = undefined;
    const title = try std.fmt.bufPrint(&title_buffer, "File integration test {d}", .{file_fixture_sequence});
    var html_buffer: [4096]u8 = undefined;
    const html = try std.fmt.bufPrint(&html_buffer, "{s}<script>document.title='{s}'</script>", .{ @embedFile("fixtures/files.html"), title });
    // A reused title can describe the previous document before navigation
    // starts. Wait for a unique marker from this document's script instead.
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(html), a.url("https://broder.test/files") });
    const deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), title) or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings(title, o.text(send(web, "title", Id, .{})));
    try std.testing.expect(!send(web, "isLoading", bool, .{}));
    o.release(try testJavaScript(web, "document.title='File integration test'; 'ready'"));
    while (!eqText(send(web, "title", Id, .{}), "File integration test") and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("File integration test", o.text(send(web, "title", Id, .{})));
}
fn testFileResult(web: Id, multiple: bool) !void {
    const deadline = model.now() + 8;
    var result: Id = null;
    defer o.release(result);
    while (model.now() < deadline) {
        o.release(result);
        result = try testJavaScript(web, "window.result");
        if (o.text(result).len > 0) break;
        pump();
    }
    const first = "{\"trusted\":true,\"files\":[{\"name\":\"Café # 100%.txt\",\"size\":6,\"type\":\"text/plain\",\"bytes\":[117,112,108,111,97,100]}";
    try std.testing.expectEqualStrings(if (multiple) first ++ ",{\"name\":\"bytes.bin\",\"size\":4,\"type\":\"application/macbinary\",\"bytes\":[0,255,10,128]}]}" else first ++ "]}", o.text(result));
}
fn testDragFixturePage(w: *Window) !void {
    try load(w, w.selected().?, a.url("about:blank"));
    const web = w.selected().?.web;
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Tab drag preview</title><body style='margin:0;background:#176bc0;color:white;height:100vh;font:18px system-ui'><main style='padding:48px'><h1>Live contents</h1><p>This page stays alive while its tab moves between windows.</p><p>The drag preview shows these page pixels, without a title bar.</p></main><script>window.dragSentinel='preserved'</script>"), a.url("https://tab-drag.broder.test/preview") });
    const loaded_deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), "Tab drag preview") or send(web, "isLoading", bool, .{})) and model.now() < loaded_deadline) pump();
    try std.testing.expectEqualStrings("Tab drag preview", o.text(send(web, "title", Id, .{})));
    try w.store.db.execute("UPDATE tabs SET title='Tab drag preview' WHERE id=?", &.{value(w.selected().?.id)});
    try w.sync();
}

fn testMultiWindowTabDragging() !void {
    const source = try makeWindowWithInitial(null, null, true);
    defer if (!source.closed) send(source.native, "performClose:", void, .{@as(Id, null)});
    source.dismissPalette();
    _ = try source.store.add(.web, null, false);
    try source.sync();
    dragFixtureWindow(source, 100, 300);
    errdefer dragSnapshot("cross-window", "failure-source", "Source state at the failing assertion, before teardown.", null, &.{source}) catch {};
    const page = source.selected().?;
    try testDragFixturePage(source);
    const web = page.web;
    const origin = try testJavaScript(web, "String(performance.timeOrigin)");
    defer o.release(origin);
    const button = ui.native.id(page.cell.?.button);
    // Hover and out-of-strip dragging share the same real WebKit snapshot.
    send(button, "mouseEntered:", void, .{@as(Id, null)});
    const preview_deadline = model.now() + 8;
    while (!send(button, "previewReady", bool, .{}) and model.now() < preview_deadline) pump();
    try std.testing.expect(send(button, "previewReady", bool, .{}));
    try std.testing.expect(broder_test_tab_preview_contents(button));
    send(button, "mouseExited:", void, .{@as(Id, null)});
    const destination = try makeWindowWithInitial(null, null, false);
    defer if (!destination.closed) send(destination.native, "performClose:", void, .{@as(Id, null)});
    for (0..2) |_| _ = try destination.store.add(.web, null, false);
    try destination.sync();
    dragFixtureWindow(destination, 1100, 200);
    errdefer dragSnapshot("cross-window", "failure", "Both windows at the failing assertion, before teardown.", button, &.{ source, destination }) catch {};
    const before = destination.tabs.items[0];
    const after = destination.tabs.items[1];
    try dragSnapshot("cross-window", "before-drag", "Two compatible windows; the blue page will move into the right window.", button, &.{ source, destination });
    try std.testing.expect(broder_test_tab_drag_start(button));
    try dragSnapshot("cross-window", "drag-start", "The web tab starts with a normal tab-shaped ghost.", button, &.{ source, destination });
    try std.testing.expect(broder_test_tab_drag_fixed_size(button, true));
    broder_test_tab_drag_move(button, source.root, 450, 220);
    try dragSnapshot("cross-window", "outside-source-strip", "Over page content, the ghost changes to the same titleless WebKit preview used on hover.", button, &.{ source, destination });
    const drop = broder_test_drag_create(destination.strip_doc, button, null, destination.tabLayout().x(1));
    defer broder_test_drag_dispose(drop);
    broder_test_tab_drag_move(button, destination.strip_doc, destination.tabLayout().x(1), 20);
    try std.testing.expectEqual(@as(usize, 16), send(destination.strip_doc, "draggingEntered:", usize, .{drop}));
    try dragSnapshot("cross-window", "destination-enter", "Entering the other tab strip restores the tab image and opens an insertion gap.", button, &.{ source, destination });
    try std.testing.expect(destination.tab_drag_external);
    try std.testing.expectEqual(destination.tabLayout().x(2), after.cell.?.root.frame().origin.x);
    try std.testing.expectEqual(@as(usize, 2), destination.tabs.items.len);
    try std.testing.expect(!send(button, "dragShowingContents", bool, .{}));
    send(destination.strip_doc, "draggingExited:", void, .{drop});
    broder_test_tab_drag_move(button, destination.root, 450, 220);
    try dragSnapshot("cross-window", "destination-exit", "Leaving the destination removes its gap and restores the contents preview.", button, &.{ source, destination });
    try std.testing.expect(send(button, "dragShowingContents", bool, .{}));
    try std.testing.expectEqual(destination.tabLayout().x(1), after.cell.?.root.frame().origin.x);
    broder_test_tab_drag_move(button, destination.strip_doc, destination.tabLayout().x(1), 20);
    _ = send(destination.strip_doc, "draggingEntered:", usize, .{drop});
    try dragSnapshot("cross-window", "destination-reenter", "Re-entry recreates the same tab image and target gap.", button, &.{ source, destination });
    try std.testing.expect(send(destination.strip_doc, "performDragOperation:", bool, .{drop}));
    try dragSnapshot("cross-window", "drop-before-handoff", "The live page has moved; its destination cell stays hidden until the ghost handoff.", button, &.{ source, destination });
    try std.testing.expectEqual(@as(usize, 1), source.tabs.items.len);
    try std.testing.expect(destination.tabs.items[0] == before and destination.tabs.items[1] == page and destination.tabs.items[2] == after);
    try std.testing.expect(destination.selected() == page and page.web == web);
    try std.testing.expect(send(ui.native.id(page.cell.?.root), "isHidden", bool, .{}));
    broder_test_tab_drag_end(button, true);
    try dragSnapshot("cross-window", "drag-end", "The page and its real tab now belong to the destination window; the ghost is gone.", button, &.{ source, destination });
    try std.testing.expect(!send(ui.native.id(page.cell.?.root), "isHidden", bool, .{}));
    const state = try testJavaScript(web, "window.dragSentinel");
    defer o.release(state);
    try std.testing.expectEqualStrings("preserved", o.text(state));
    const moved_origin = try testJavaScript(web, "String(performance.timeOrigin)");
    defer o.release(moved_origin);
    try std.testing.expectEqualStrings(o.text(origin), o.text(moved_origin));
    // Internal webpages use content previews; native Downloads keeps its tab image.
    for ([_]model.Kind{ .settings, .history, .downloads }) |kind| {
        const native = try makeWindowWithInitial(null, null, false);
        defer if (!native.closed) send(native.native, "performClose:", void, .{@as(Id, null)});
        _ = try native.store.add(kind, null, true);
        try native.sync();
        dragFixtureWindow(native, 100, 300);
        if (native.web() != null) try testWaitScript(native.web(), "document.readyState === 'complete'");
        const native_button = ui.native.id(native.selected().?.cell.?.button);
        const scenario: [:0]const u8 = switch (kind) {
            .settings => "native-settings",
            .history => "native-history",
            .downloads => "native-downloads",
            else => unreachable,
        };
        errdefer dragSnapshot(scenario, "failure", "Native-page state at the failing assertion.", native_button, &.{native}) catch {};
        try dragSnapshot(scenario, "before-drag", "A built-in page uses native views.", native_button, &.{native});
        try std.testing.expect(broder_test_tab_drag_start(native_button));
        try dragSnapshot(scenario, "drag-start", "The native page starts with a normal tab ghost.", native_button, &.{native});
        try std.testing.expect(broder_test_tab_drag_fixed_size(native_button, kind != .downloads));
        // The size helper visits outside coordinates; end that session before
        // checking an inside-to-outside sequence with a fresh visibility latch.
        broder_test_tab_drag_end(native_button, false);
        try std.testing.expect(broder_test_tab_drag_start(native_button));
        broder_test_tab_drag_move(native_button, native.root, 450, 220);
        try dragSnapshot(scenario, "outside-strip", "The ghost stays tab-shaped over native page content.", native_button, &.{native});
        const native_frame = v(native.native).frame();
        broder_test_tab_drag_move(native_button, null, native_frame.origin.x - 80, native_frame.origin.y - 80);
        try dragSnapshot(scenario, "outside-window", "The single-tab source hides; its ghost remains a normal tab image.", native_button, &.{native});
        broder_test_tab_drag_end(native_button, false);
        try dragSnapshot(scenario, "cancelled", "Cancellation restores the native-page window and its tab.", native_button, &.{native});
        try std.testing.expect(!native.tab_drag_window_hidden);
    }
    // A one-tab source hides as the cursor exits; Escape restores it. Releasing
    // there creates a window, moves the live page and closes the empty source.
    const solo = try makeWindowWithInitial(null, null, true);
    defer if (!solo.closed) send(solo.native, "performClose:", void, .{@as(Id, null)});
    solo.dismissPalette();
    dragFixtureWindow(solo, 100, 300);
    try testDragFixturePage(solo);
    const single_tab = solo.selected().?;
    const single_web = single_tab.web;
    const single_button = ui.native.id(single_tab.cell.?.button);
    errdefer dragSnapshot("single-tab", "failure", "Single-tab source state at the failing assertion.", single_button, &.{solo}) catch {};
    const frame = v(solo.native).frame();
    const x = frame.origin.x - 80;
    const y = frame.origin.y - 80;
    try dragSnapshot("single-tab", "before-drag", "A one-tab window with a real web page.", single_button, &.{solo});
    try std.testing.expect(broder_test_tab_drag_start(single_button));
    try dragSnapshot("single-tab", "drag-start", "The source window is still present at drag start.", single_button, &.{solo});
    broder_test_tab_drag_move(single_button, solo.root, 450, 220);
    try dragSnapshot("single-tab", "outside-strip-inside-window", "Leaving the strip shows page contents while the source window stays present.", single_button, &.{solo});
    broder_test_tab_drag_move(single_button, null, x, y);
    try dragSnapshot("single-tab", "source-hidden", "Leaving the window latches its hidden state; only the contents ghost remains in the scene.", single_button, &.{solo});
    try std.testing.expect(solo.tab_drag_window_hidden and !solo.closed);
    // Passing through either the old content area or its former tab strip must
    // not make the source reappear while the ghost is still being dragged.
    broder_test_tab_drag_move(single_button, null, frame.origin.x + frame.size.width / 2, frame.origin.y + frame.size.height / 2);
    try dragSnapshot("single-tab", "back-through-old-content", "Returning to the former content area keeps the source window hidden.", single_button, &.{solo});
    try std.testing.expect(solo.tab_drag_window_hidden);
    broder_test_tab_drag_move(single_button, null, frame.origin.x + 200, frame.origin.y + frame.size.height - 20);
    try dragSnapshot("single-tab", "back-through-old-strip", "Returning to the former tab strip also keeps the source hidden.", single_button, &.{solo});
    try std.testing.expect(solo.tab_drag_window_hidden);
    broder_test_tab_drag_move(single_button, null, x, y);
    try std.testing.expect(solo.tab_drag_window_hidden);
    try std.testing.expect(solo.selected() == single_tab);
    const window_count = windows.items.len;
    broder_test_tab_drag_release(single_button, x, y, true);
    try dragSnapshot("single-tab", "escape-restored", "A simulated Escape cancellation restores the original window and removes the ghost.", single_button, &.{solo});
    try std.testing.expect(!solo.tab_drag_window_hidden and !solo.closed);
    try std.testing.expectEqual(window_count, windows.items.len);
    try std.testing.expect(broder_test_tab_drag_start(single_button));
    broder_test_tab_drag_move(single_button, null, frame.origin.x + 200, frame.origin.y + frame.size.height - 20);
    try std.testing.expect(!solo.tab_drag_window_hidden);
    broder_test_tab_drag_move(single_button, null, x, y);
    try dragSnapshot("single-tab", "release-outside-before-drop", "A fresh drag hides the source again before release outside every strip.", single_button, &.{solo});
    try std.testing.expect(solo.tab_drag_window_hidden);
    broder_test_tab_drag_release(single_button, x, y, false);
    try std.testing.expect(solo.closed and solo.tabs.items.len == 0);
    const detached = windows.items[windows.items.len - 1];
    defer if (!detached.closed) send(detached.native, "performClose:", void, .{@as(Id, null)});
    try dragSnapshot("single-tab", "new-window", "Release creates a new window at the drop location and closes the empty source.", null, &.{ solo, detached });
    try std.testing.expectEqual(window_count + 1, windows.items.len);
    try std.testing.expect(detached.selected() == single_tab and single_tab.web == single_web);
    try std.testing.expectEqual(@as(i64, 0), try detached.store.db.scalar("SELECT count(*) FROM windows WHERE id=?", &.{value(solo.store.window)}));
    try std.testing.expectEqual(@as(usize, 1), detached.tabs.items.len);
    // Moving the last private tab must keep its shared storage alive in the
    // destination, and must not expose it to regular or independent windows.
    const private = try makeWindowMode(null, a.url("about:blank"), true, .private, null);
    defer if (!private.closed) send(private.native, "performClose:", void, .{@as(Id, null)});
    const related = try private.childWindow(null, false);
    defer if (!related.closed) send(related.native, "performClose:", void, .{@as(Id, null)});
    private.dismissPalette();
    dragFixtureWindow(private, 100, 300);
    dragFixtureWindow(related, 1100, 200);
    const independent = try makeWindowMode(null, null, true, .private, null);
    defer if (!independent.closed) send(independent.native, "performClose:", void, .{@as(Id, null)});
    const private_tab = private.selected().?;
    const private_web = private_tab.web;
    const private_data = websiteData(private_web);
    try std.testing.expect(!broder_tab_drag_accept(private.strip_doc, destination.strip_doc, page.id));
    try std.testing.expect(!broder_tab_drag_accept(destination.strip_doc, private.strip_doc, private_tab.id));
    try std.testing.expect(!broder_tab_drag_accept(independent.strip_doc, private.strip_doc, private_tab.id));
    try std.testing.expect(broder_tab_drag_accept(related.strip_doc, private.strip_doc, private_tab.id));
    const private_button = ui.native.id(private_tab.cell.?.button);
    try dragSnapshot("private-transfer", "before-drag", "Related private windows can share a live tab; incompatible storage groups are rejected.", private_button, &.{ private, related });
    try std.testing.expect(broder_test_tab_drag_start(private_button));
    const private_drop = broder_test_drag_create(related.strip_doc, private_button, null, 30);
    defer broder_test_drag_dispose(private_drop);
    broder_test_tab_drag_move(private_button, related.strip_doc, 30, 20);
    try std.testing.expectEqual(@as(usize, 16), send(related.strip_doc, "draggingEntered:", usize, .{private_drop}));
    try dragSnapshot("private-transfer", "destination-enter", "The related private destination accepts the normal tab ghost.", private_button, &.{ private, related });
    try std.testing.expect(send(related.strip_doc, "performDragOperation:", bool, .{private_drop}));
    broder_test_tab_drag_end(private_button, true);
    try dragSnapshot("private-transfer", "drag-end", "The empty private source closes while its live tab and shared storage survive in the destination.", null, &.{ private, related });
    try std.testing.expect(private.closed and related.selected() == private_tab);
    try std.testing.expect(private_tab.web == private_web and websiteData(private_web) == private_data);
    try std.testing.expect(private.session == null);
    try std.testing.expectEqual(@as(usize, 1), related.session.?.users);
    try std.testing.expectEqual(@as(usize, 1), try related.store.count());
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testWebFileDrops() !void {
    const files = try TestFiles.init();
    defer files.deinit();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const web = w.web();
        try testFilePage(web);
        try std.testing.expectEqual(@as(usize, 3), send(delegate, "_webView:dragDestinationActionMaskForDraggingInfo:", usize, .{ web, @as(Id, null) }));
        const drag = broder_test_drag_create(web, null, files.urls, 30);
        defer broder_test_drag_dispose(drag);
        broder_test_drag_file_urls_only(drag, files.urls);
        // A cancelled native drag never exposes files to the website.
        _ = send(web, "draggingEntered:", usize, .{drag});
        _ = send(web, "draggingUpdated:", usize, .{drag});
        o.release(try testJavaScript(web, "'flush drag IPC'"));
        send(web, "draggingExited:", void, .{drag});
        const cancelled = try testJavaScript(web, "window.result");
        defer o.release(cancelled);
        try std.testing.expectEqualStrings("", o.text(cancelled));
        try std.testing.expectEqual(@as(usize, 1), send(web, "draggingEntered:", usize, .{drag}));
        const deadline = model.now() + 3;
        while (send(web, "draggingUpdated:", usize, .{drag}) == 0 and model.now() < deadline) pump();
        try std.testing.expect(send(web, "prepareForDragOperation:", bool, .{drag}));
        try std.testing.expect(send(web, "performDragOperation:", bool, .{drag}));
        try testFileResult(web, true);
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
        try std.testing.expectEqualStrings("File integration test", o.text(send(web, "title", Id, .{})));
        // A drop outside the website's upload target must not replace the page
        // with a local file. WebKit's default varies with the linked SDK.
        o.release(try testJavaScript(web, "window.result = ''; 'reset'"));
        broder_test_drag_location(drag, web, 30, 300);
        _ = send(web, "draggingEntered:", usize, .{drag});
        _ = send(web, "draggingUpdated:", usize, .{drag});
        o.release(try testJavaScript(web, "'flush drag IPC'"));
        try std.testing.expectEqual(@as(usize, 0), send(web, "draggingUpdated:", usize, .{drag}));
        send(web, "draggingExited:", void, .{drag});
        // Use the original NSURL pasteboard representation for native inputs.
        const single = send(o.cls("NSArray"), "arrayWithObject:", Id, .{send(files.urls, "firstObject", Id, .{})});
        const input_drag = broder_test_drag_create(web, null, single, 30);
        defer broder_test_drag_dispose(input_drag);
        broder_test_drag_location(input_drag, web, 30, 100);
        _ = send(web, "draggingEntered:", usize, .{input_drag});
        const input_deadline = model.now() + 3;
        while (send(web, "draggingUpdated:", usize, .{input_drag}) == 0 and model.now() < input_deadline) pump();
        try std.testing.expect(send(web, "prepareForDragOperation:", bool, .{input_drag}));
        try std.testing.expect(send(web, "performDragOperation:", bool, .{input_drag}));
        try testFileResult(web, false);
        _ = try w.store.add(.web, a.url("about:blank"), true);
        try w.sync();
        try std.testing.expectEqual(@as(usize, 0), send(delegate, "_webView:dragDestinationActionMaskForDraggingInfo:", usize, .{ web, @as(Id, null) }));
        try w.presentPalette(false);
        try std.testing.expectEqual(@as(usize, 0), send(delegate, "_webView:dragDestinationActionMaskForDraggingInfo:", usize, .{ w.web(), @as(Id, null) }));
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_open_panel_install(bool) void;
extern "c" fn broder_test_open_panel() Id;
extern "c" fn broder_test_open_panel_parent() Id;
extern "c" fn broder_test_open_panel_complete(Id, bool) void;
fn testOpenFilePanel(w: *Window, input: enum { single, multiple, directory }, multiple: bool, directories: bool) !void {
    // Hidden WebKit views do not receive WindowServer mouse dispatch. Ask the
    // real HTML input to activate; WebKit must invoke the production delegate.
    o.release(try testJavaScript(w.web(), switch (input) {
        .single => "single.click(); 'clicked'",
        .multiple => "multiple.click(); 'clicked'",
        .directory => "directory.click(); 'clicked'",
    }));
    const deadline = model.now() + 8;
    while (w.file_panel == null and model.now() < deadline) pump();
    try std.testing.expect(w.file_panel != null);
    const panel = broder_test_open_panel();
    try std.testing.expect(panel != null and broder_test_open_panel_parent() == w.native);
    try std.testing.expectEqual(multiple, send(panel, "allowsMultipleSelection", bool, .{}));
    try std.testing.expectEqual(directories, send(panel, "canChooseDirectories", bool, .{}));
    try std.testing.expectEqual(!directories, send(panel, "canChooseFiles", bool, .{}));
    try std.testing.expect(!send(panel, "canCreateDirectories", bool, .{}));
}
fn testWebFilePanels() !void {
    broder_test_open_panel_install(true);
    defer {
        if (broder_test_open_panel() != null) broder_test_open_panel_complete(null, false);
        broder_test_open_panel_install(false);
    }
    const files = try TestFiles.init();
    defer files.deinit();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const web = w.web();
        try testFilePage(web);
        o.release(try testJavaScript(web, "single.accept='.txt,image/*,application/pdf'; 'accept filter'"));
        try testOpenFilePanel(w, .single, false, false);
        const content_types = send(broder_test_open_panel(), "allowedContentTypes", Id, .{});
        try std.testing.expectEqual(@as(usize, 3), send(content_types, "count", usize, .{}));
        inline for (.{ "public.plain-text", "public.image", "com.adobe.pdf" }) |identifier| {
            const type_ = send(o.cls("UTType"), "typeWithIdentifier:", Id, .{str(identifier)});
            try std.testing.expect(send(content_types, "containsObject:", bool, .{type_}));
        }
        const single = send(o.cls("NSArray"), "arrayWithObject:", Id, .{send(files.urls, "firstObject", Id, .{})});
        broder_test_open_panel_complete(single, true);
        try std.testing.expect(w.file_panel == null);
        try testFileResult(web, false);
        o.release(try testJavaScript(web, "window.result=''; 'reset'"));
        try testOpenFilePanel(w, .multiple, true, false);
        try std.testing.expectEqual(@as(usize, 0), send(send(broder_test_open_panel(), "allowedContentTypes", Id, .{}), "count", usize, .{}));
        broder_test_open_panel_complete(files.urls, true);
        try testFileResult(web, true);
        o.release(try testJavaScript(web, "window.result=''; 'reset'"));
        try testOpenFilePanel(w, .single, false, false);
        broder_test_open_panel_complete(null, false);
        const cancelled = try testJavaScript(web, "window.result");
        defer o.release(cancelled);
        try std.testing.expectEqualStrings("", o.text(cancelled));
        inline for (.{
            .{ "single.accept='audio/*,video/*'; 'accept filter'", @as(usize, 2) },
            .{ "single.accept='.txt,text/plain,.txt'; 'accept filter'", @as(usize, 1) },
            .{ "single.accept='application/x-broder-unknown'; 'accept filter'", @as(usize, 0) },
            .{ "single.accept='.broder-test-ext'; 'accept filter'", @as(usize, 1) },
        }) |filter| {
            o.release(try testJavaScript(web, filter[0]));
            try testOpenFilePanel(w, .single, false, false);
            try std.testing.expectEqual(filter[1], send(send(broder_test_open_panel(), "allowedContentTypes", Id, .{}), "count", usize, .{}));
            broder_test_open_panel_complete(null, false);
        }
        o.release(try testJavaScript(web, "directory.accept='.txt'; 'directory filter'"));
        // Selecting a directory is handed to WebKit for recursive enumeration.
        try testOpenFilePanel(w, .directory, false, true);
        try std.testing.expectEqual(@as(usize, 0), send(send(broder_test_open_panel(), "allowedContentTypes", Id, .{}), "count", usize, .{}));
        const directory = send(o.cls("NSArray"), "arrayWithObject:", Id, .{files.directory});
        broder_test_open_panel_complete(directory, true);
        const directory_deadline = model.now() + 8;
        var enumerated = false;
        while (!enumerated and model.now() < directory_deadline) {
            const result = try testJavaScript(web, "String(directory.files.length === 2 && Array.from(directory.files).every(f => f.webkitRelativePath.includes('/')))");
            enumerated = eqText(result, "true");
            o.release(result);
            if (!enumerated) pump();
        }
        try std.testing.expect(enumerated);
        // Cancellation detaches the native callback from the browser before
        // tab changes, navigation, movement, disposal or a late OK response.
        for (0..5) |lifecycle| {
            if (w.web() == null) try load(w, w.selected().?, a.url("about:blank"));
            try testFilePage(w.web());
            try testOpenFilePanel(w, .single, false, false);
            switch (lifecycle) {
                0 => {
                    _ = try w.store.add(.web, a.url("about:blank"), true);
                    try w.sync();
                },
                1 => try load(w, w.selected().?, a.url("about:blank")),
                2 => {
                    const child_index = windows.items.len;
                    const selected = w.selected().?;
                    const index = std.mem.indexOfScalar(*Tab, w.tabs.items, selected).?;
                    try moveTab(w, index);
                    closeWindow(windows.items[child_index]);
                },
                3 => {
                    try w.store.close(w.selected().?.id);
                    try w.sync();
                },
                4 => closeWindow(w),
                else => unreachable,
            }
            try std.testing.expect(w.file_panel == null);
            broder_test_open_panel_complete(files.urls, true);
            pump();
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "WebKit popup windows honor features preserve opener sessions and restore presentation" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var buffer: [256]u8 = undefined;
    const url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/target", .{port}));
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const source = try makeWindowMode(null, url, true, mode, null);
        defer if (!source.closed) closeWindow(source);
        try waitForPath(source.web(), "/target");
        const opener = source.selected().?;
        const preferences = send(send(opener.web, "configuration", Id, .{}), "preferences", Id, .{});
        send(preferences, "setJavaScriptCanOpenWindowsAutomatically:", void, .{true});
        // Popup layout must stay compact even when the session uses a sidebar.
        try source.setVerticalTabs(true);
        const before = windows.items.len;
        o.release(try testJavaScript(opener.web, "sessionStorage.setItem('popup-test','inherited'); window.received=''; addEventListener('message', e => window.received=e.data);" ++
            "window.popup=window.open('about:blank','broder-popup','popup,width=420,height=300,left=120,top=80'); !!popup"));
        try std.testing.expectEqual(before + 1, windows.items.len);
        const popup = windows.items[before];
        defer if (!popup.closed) closeWindow(popup);
        try std.testing.expect(popup.popup and popup.mode == mode and popup.session == source.session);
        try std.testing.expectEqual(@as(usize, 1), source.tabs.items.len);
        try std.testing.expect(source.selected() == opener);
        try std.testing.expect(popup.popup_header != null and popup.new_tab_button == null);
        try std.testing.expect(send(popup.strip, "isHidden", bool, .{}));
        try std.testing.expect(popup.input == null and popup.native_page == null);
        const web = o.retain(popup.web());
        defer o.release(web);
        try testWaitScript(web, "document.readyState === 'complete'");
        try std.testing.expectEqual(o.Size{ .width = 420, .height = 300 }, native_ui.bounds(web).size);
        try testWaitScript(web, "innerWidth === 420 && innerHeight === 300");
        try std.testing.expectEqual(content_inset, v(popup.content).frame().origin.x);
        try std.testing.expect(send(send(web, "configuration", Id, .{}), "websiteDataStore", Id, .{}) == send(send(opener.web, "configuration", Id, .{}), "websiteDataStore", Id, .{}));
        try testWaitScript(web, "!!opener && sessionStorage.getItem('popup-test') === 'inherited'");
        o.release(try testJavaScript(web, "document.title='Popup title'; opener.postMessage('popup-ready', '*'); true"));
        try testWaitScript(opener.web, "received === 'popup-ready'");
        const title_deadline = model.now() + 8;
        while (!eqText(popup.selected().?.title, "Popup title") and model.now() < title_deadline) pump();
        try std.testing.expectEqualStrings("Popup title", o.text(popup.selected().?.title));
        // WebKit must reuse the existing named browsing context.
        const reused = try testJavaScript(opener.web, "window.open('', 'broder-popup', 'popup') === popup");
        defer o.release(reused);
        try std.testing.expect(send(reused, "boolValue", bool, .{}));
        try std.testing.expectEqual(before + 1, windows.items.len);
        // A normal new-window link opened from a popup needs a visible tab strip
        // of its own, while keeping the popup's context and selection intact.
        o.release(try testJavaScript(web, "window.link=window.open('about:blank'); true"));
        try std.testing.expectEqual(before + 2, windows.items.len);
        const linked = windows.items[before + 1];
        try std.testing.expect(!linked.popup and linked.session == source.session and linked.mode == mode);
        try std.testing.expectEqual(@as(usize, 1), popup.tabs.items.len);
        o.release(try testJavaScript(web, "link.close(); true"));
        const link_deadline = model.now() + 8;
        while (!linked.closed and model.now() < link_deadline) pump();
        try std.testing.expect(linked.closed and !popup.closed);
        o.release(try testJavaScript(web, "window.close(); true"));
        const close_deadline = model.now() + 8;
        while (!popup.closed and model.now() < close_deadline) pump();
        try std.testing.expect(popup.closed and !source.closed and forWeb(web) == null);
        try testWaitScript(opener.web, "popup.closed");
        // Restore the closed native popup with the same compact shell and size.
        const restored_id = (try model.Store.restoreWindow(source.store.db)).?;
        defer o.release(restored_id);
        const restored = try makeWindowMode(restored_id, null, false, mode, source);
        defer if (!restored.closed) closeWindow(restored);
        try std.testing.expect(restored.popup and send(restored.strip, "isHidden", bool, .{}));
        try std.testing.expect(restored.popup_header != null and restored.input == null and restored.native_page == null and !restored.store.palette);
        try std.testing.expectEqual(o.Size{ .width = 420, .height = 300 }, native_ui.bounds(restored.content).size);
        // Popup presentation survives browser commands as well as restoration.
        try perform(restored, .new_tab);
        try std.testing.expect(restored.popup and send(restored.strip, "isHidden", bool, .{}));
        try std.testing.expectEqual(@as(usize, 1), restored.tabs.items.len);
        try std.testing.expectEqual(@as(i64, 1), try restored.store.db.scalar("SELECT popup FROM windows WHERE id=?", &.{value(restored.store.window)}));
        const cases = .{
            .{ "", false },
            .{ "noopener", false },
            .{ "noreferrer", false },
            .{ "popup=no,width=420,height=300", false },
            .{ "width=420,height=300", true },
            .{ "popup=yes", true },
            .{ "toolbar=no", true },
            .{ "popup,noopener,width=420,height=300", true },
            .{ "popup,width=1,height=1", true },
            .{ "popup,width=2147483647,height=2147483647,left=-2147483648,top=2147483647", true },
            .{ "popup,width=-100,height=-100,left=-999999,top=-999999", true },
            .{ "popup,width=NaN,height=Infinity,left=Infinity,top=NaN", true },
            .{ "popup,width=999999999999999999999999999999,height=999999999999999999999999999999", true },
            .{ "popup,width=1,height=1,location=no,menubar=no,toolbar=no,resizable=no,fullscreen=yes", true },
        };
        inline for (cases) |case| {
            const count = windows.items.len;
            o.release(try testJavaScript(opener.web, "window.open('about:blank','_blank','" ++ case[0] ++ "'); true"));
            if (case[1]) {
                try std.testing.expectEqual(count + 1, windows.items.len);
                const child = windows.items[count];
                try std.testing.expect(child.popup);
                try std.testing.expectEqual(@as(usize, 1), source.tabs.items.len);
                const native_frame = send(child.native, "frame", o.Rect, .{});
                const visible = send(send(child.native, "screen", Id, .{}) orelse send(o.cls("NSScreen"), "mainScreen", Id, .{}), "visibleFrame", o.Rect, .{});
                try std.testing.expectEqual(native_frame, window_features.constrain(native_frame, visible, visible, send(child.native, "minSize", o.Size, .{})).?);
                const style = send(child.native, "styleMask", usize, .{});
                try std.testing.expect(style & (1 | 2 | 8) == 1 | 2 | 8); // Titled, closable, resizable.
                try std.testing.expect(style & (1 << 14) == 0); // A fullscreen feature cannot enter native fullscreen.
                try std.testing.expect(child.popup_header != null and !send(ui.native.id(child.popup_header.?.root), "isHidden", bool, .{}));
                if (comptime std.mem.eql(u8, case[0], "popup,width=-100,height=-100,left=-999999,top=-999999")) {
                    try testWaitScript(child.web(), "document.readyState === 'complete'");
                    o.release(try testJavaScript(child.web(), "resizeTo(2147483647,2147483647); moveTo(-2147483648,2147483647); true"));
                    pump();
                    const after = send(child.native, "frame", o.Rect, .{});
                    try std.testing.expectEqual(after, window_features.constrain(after, visible, visible, send(child.native, "minSize", o.Size, .{})).?);
                }
                if (comptime std.mem.eql(u8, case[0], "popup,width=1,height=1")) {
                    try testWaitScript(child.web(), "document.readyState === 'complete'");
                    o.release(try testJavaScript(child.web(), "setTimeout(() => prompt('Popup message', 'reply'), 0); true"));
                    const dialog_deadline = model.now() + 8;
                    while (child.dialog == null and model.now() < dialog_deadline) pump();
                    try std.testing.expect(child.dialog != null);
                    const surface = v(child.surface).frame();
                    const root_size = native_ui.bounds(child.root).size;
                    try std.testing.expect(surface.origin.x >= 0 and surface.origin.y + surface.size.height <= root_size.height);
                    child.finishDialog(false);
                }
                send(child.native, "performClose:", void, .{@as(Id, null)});
            } else {
                try std.testing.expectEqual(count, windows.items.len);
                try std.testing.expectEqual(@as(usize, 2), source.tabs.items.len);
                try source.store.close(source.tabs.items[1].id);
                try source.sync();
            }
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "popup tab actions are disabled without opening or retargeting another window" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    defer broder_test_activity_reset();
    broder_test_open_panel_install(true);
    defer broder_test_open_panel_install(false);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const source = try makeWindowMode(null, a.url("about:blank#source"), true, mode, null);
        defer if (!source.closed) closeWindow(source);
        const closed = try source.store.add(.web, a.url("about:blank#closed"), false);
        try source.store.close(closed);
        const popup = try makeWindowConfigured(null, a.url("about:blank#popup"), true, mode, source, .{ .popup = true });
        defer closeWindow(popup);
        const page = popup.selected().?;
        try testWaitScript(page.web, "document.readyState === 'complete'");
        const frame = send(popup.native, "frame", o.Rect, .{});
        const before = windows.items.len;
        const presentations = broder_test_window_presentation_count();
        const source_page = source.selected().?;
        // Even with a normal window focused, keyboard events belong to their
        // popup and must not fall through to global menu dispatch.
        broder_test_activity_state(source.native, true, true);
        try std.testing.expect(try testShortcut(popup, "t", command, 17));
        try std.testing.expect(try testShortcut(popup, "T", command | shift, 17));
        try std.testing.expect(try testShortcut(popup, "o", command, 31));
        try std.testing.expect(try testShortcut(popup, "l", command, 37));
        try std.testing.expect(try testShortcut(popup, "k", command, 40));
        try std.testing.expect(try testShortcut(popup, "L", command, 37));
        try std.testing.expect(try testShortcut(popup, "K", command, 40));
        try std.testing.expect(source.input == null);
        try std.testing.expect(broder_test_open_panel_parent() == null);
        broder_test_activity_state(popup.native, true, true);
        const menu = o.new("NSMenu");
        defer o.release(menu);
        for ([_]Action{ .address, .palette, .new_tab, .reopen, .reopen_tab, .open_file, .history, .downloads, .settings, .extensions, .toggle_tab_orientation, .next_tab, .previous_tab, .close_others }) |action| {
            const item = menuItem(menu, "Popup action", "action:", "", 0, @backingInt(action));
            try std.testing.expect(!validateMenuItem(delegate, o.sel("validateMenuItem:"), item));
            try perform(popup, action);
        }
        const link = a.url("about:blank#link");
        const link_menu = broder_test_context_menu(page.web, null, link, false);
        defer o.release(link_menu);
        const tab_item = send(link_menu, "itemAtIndex:", Id, .{@as(usize, 0)});
        try std.testing.expect(!send(tab_item, "isEnabled", bool, .{}));
        openLinkTab(delegate, o.sel("openLinkTab:"), tab_item);
        try std.testing.expect(broder_test_link_policy(page.web, link, command));
        try std.testing.expect(broder_test_link_policy(page.web, link, command | shift));
        try std.testing.expectError(error.PopupWindowFull, popup.addLinkTab(page.id, link, false));
        const urls = send(o.cls("NSArray"), "arrayWithObject:", Id, .{omnibox.resolve("/tmp/popup-file.html")});
        documentFilesChosen(popup.native, urls);
        try std.testing.expect(!broder_tab_drag_accept(popup.strip_doc, source.strip_doc, source_page.id));
        try std.testing.expect(!broder_tab_drag_drop(popup.strip_doc, source_page.id, null));
        try std.testing.expect(!broder_tab_drag_drop(popup.strip_doc, null, urls));
        if (mode == .regular) for ([_]c_int{ 1, 5, 6 }) |op| {
            try std.testing.expectError(error.PopupWindowFull, performExtensionNavigation(op, popup.native, null, link));
        };
        try std.testing.expectEqual(frame, send(popup.native, "frame", o.Rect, .{}));
        // Direct presentation and activation cannot bypass the popup policy.
        try popup.presentPalette(false);
        try popup.presentPalette(true);
        try popup.suggestion("different address", a.url("https://example.test/popup-link"), false);
        try popup.activateResult(0);
        try popup.activateResult(command);
        broder_test_activity_reset();
        try testClick(ui.native.id(popup.popup_header.?.root));
        try std.testing.expect(popup.input == null and popup.overlay == null and !popup.store.palette);
        try std.testing.expectEqualStrings("about:blank#popup", o.text(page.url));
        try std.testing.expectEqual(frame, send(popup.native, "frame", o.Rect, .{}));
        try std.testing.expectEqual(before, windows.items.len);
        try std.testing.expectEqual(presentations, broder_test_window_presentation_count());
        try std.testing.expectEqual(@as(usize, 1), popup.tabs.items.len);
        try std.testing.expectEqual(@as(usize, 1), try popup.store.count());
        try std.testing.expectEqual(@as(usize, 1), source.tabs.items.len);
        try std.testing.expect(popup.selected() == page and source.selected() == source_page);
        try std.testing.expect(popup.popup and popup.new_tab_button == null and page.cell == null);
        try std.testing.expect(send(popup.strip, "isHidden", bool, .{}));
        try std.testing.expectEqual(@as(i64, 1), try popup.store.db.scalar("SELECT popup FROM windows WHERE id=?", &.{value(popup.store.window)}));
        try std.testing.expectEqual(@as(i64, 1), try popup.store.db.scalar("SELECT count(*) FROM closed_tabs", &.{}));
        // No fallback browser window is created when the opener no longer exists.
        closeWindow(source);
        try std.testing.expect(try testShortcut(popup, "t", command, 17));
        try std.testing.expectEqual(before, windows.items.len);
        try std.testing.expect(popup.selected() == page and !popup.closed);
    }
    broder_test_activity_reset();
    try std.testing.expect(broder_test_desktop_isolated());
}

test "popup headers share only page contents without capsules or location editing" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const source = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(source);
        const popup = try makeWindowConfigured(null, null, true, mode, source, .{ .popup = true });
        defer if (!popup.closed) closeWindow(popup);
        const tab = popup.selected().?;
        const header = &popup.popup_header.?;
        const body = ui.native.id(header.root);
        try testWaitScript(tab.web, "document.readyState === 'complete'");
        try std.testing.expectEqualStrings("about:blank", header.title.text());
        try std.testing.expect(!popup.showingStartPage() and popup.native_page == null and popup.input == null and !popup.store.palette);
        try std.testing.expect(!send(body, "isKindOfClass:", bool, .{o.cls("NSControl")}));
        try std.testing.expect(!send(body, "acceptsFirstResponder", bool, .{}));
        try std.testing.expect(!send(body, "respondsToSelector:", bool, .{o.sel("performClick:")}));
        try std.testing.expect(!send(body, "isKindOfClass:", bool, .{o.cls("BroderTabButton")}));
        try std.testing.expectEqualStrings("AXStaticText", o.text(send(body, "accessibilityRole", Id, .{})));
        try std.testing.expect(!send(ui.native.id(header.title), "isEditable", bool, .{}));
        const layer = send(body, "layer", Id, .{});
        try std.testing.expectEqual(@as(f64, 0), send(layer, "cornerRadius", f64, .{}));
        try std.testing.expectEqual(@as(f64, 0), send(layer, "borderWidth", f64, .{}));
        try std.testing.expect(send(layer, "backgroundColor", Id, .{}) == null);
        const children = send(body, "subviews", Id, .{});
        for (0..send(children, "count", usize, .{})) |i| {
            const child = send(children, "objectAtIndex:", Id, .{i});
            if (child != ui.native.id(header.popup_button.?)) try std.testing.expect(!send(child, "isKindOfClass:", bool, .{o.cls("NSButton")}));
            if (o.objc_getClass("NSGlassEffectView")) |glass| try std.testing.expect(!send(child, "isKindOfClass:", bool, .{glass}));
        }
        try std.testing.expectEqual(source.selected().?.cell.?.contents.glyph.frame(), header.glyph.frame());
        // A real pending resource drives the same spinner and icon scaling as a tab.
        var buffer: [160]u8 = undefined;
        const loading_url = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/tab-loading", .{port}));
        try load(popup, tab, loading_url);
        const loading_deadline = model.now() + 8;
        while ((!header.loading or !eqText(send(tab.web, "title", Id, .{}), "Tab loading fixture")) and model.now() < loading_deadline) pump();
        try std.testing.expect(header.loading);
        try std.testing.expectEqual(@as(f32, 1), send(header.loading_ring, "opacity", f32, .{}));
        try expectFaviconCenter(header.*);
        const release = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/tab-loading-release", .{port}));
        _ = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{release});
        try waitForPath(tab.web, "/tab-loading");
        const icon_deadline = model.now() + 8;
        while ((header.loading or tab.favicon == null) and model.now() < icon_deadline) pump();
        try std.testing.expect(!header.loading and tab.favicon != null);
        try std.testing.expectEqual(tab.favicon, header.image);
        try std.testing.expectEqualStrings(o.text(tab.url), header.title.text());
        const initial_image = header.image;
        const probe = try testPlayingVideo(popup, port);
        defer o.release(probe);
        try std.testing.expectEqual(initial_image, header.image);
        for ([_]struct { script: []const u8, playing: bool }{
            .{ .script = "true", .playing = true },
            .{ .script = "video.pause(); true", .playing = false },
            .{ .script = "video.play(); true", .playing = true },
            .{ .script = "video.muted=true; true", .playing = false },
            .{ .script = "video.muted=false; true", .playing = true },
        }) |transition| {
            o.release(try testJavaScript(tab.web, transition.script));
            const deadline = model.now() + 8;
            while ((header.playing_audio != transition.playing or send(tab.web, "_isPlayingAudio", bool, .{}) != transition.playing) and model.now() < deadline) pump();
            try std.testing.expectEqual(transition.playing, header.playing_audio);
            try std.testing.expectEqual(!transition.playing, send(ui.native.id(header.audio), "isHidden", bool, .{}));
            try std.testing.expectEqualStrings(if (transition.playing) "Playing audio" else "", o.text(send(body, "accessibilityValue", Id, .{})));
        }
        try std.testing.expect(header.title.view().frame().origin.x + header.title.view().frame().size.width < header.audio.frame().origin.x);
        try std.testing.expect(header.audio.frame().origin.x + header.audio.frame().size.width <= header.root.frame().size.width);
        if (getenv("BRODER_SNAPSHOT")) |path| {
            var output: [1024]u8 = undefined;
            try snapshotRegion(popup.root, o.rect(0, 0, native_ui.bounds(popup.root).size.width, 50), try std.fmt.bufPrint(&output, "{s}.{s}-popup-header.png", .{ std.mem.span(path), @tagName(mode) }));
        }
        // Website navigation updates the read-only URL, retaining the header's
        // identity and leaving browser-driven editing unavailable.
        o.release(try testJavaScript(tab.web, "history.pushState({}, '', '#updated'); true"));
        const address_deadline = model.now() + 3;
        while (!std.mem.endsWith(u8, header.title.text(), "#updated") and model.now() < address_deadline) pump();
        try std.testing.expect(std.mem.endsWith(u8, header.title.text(), "#updated"));
        try std.testing.expectEqualStrings(o.text(tab.url), header.title.text());
        try std.testing.expectEqual(body, ui.native.id(header.root));
        try testClick(body);
        try perform(popup, .address);
        try perform(popup, .palette);
        try std.testing.expect(popup.input == null and popup.overlay == null and popup.tabs.items.len == 1);
        closeWindow(popup);
        try std.testing.expect(popup.popup_header == null);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "popup restore constrains stale frames before creating native windows" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const parent = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(parent);
        for ([_][]const u8{ "{{-999999, 999999}, {999999, 999999}}", "{{999999, -999999}, {1, 1}}", "malformed frame" }) |saved| {
            var store = try model.Store.init(parent.store.db, null);
            defer store.deinit();
            _ = try store.add(.web, a.url("about:blank"), true);
            try store.db.execute("UPDATE windows SET popup=1,frame=? WHERE id=?", &.{ value(str(saved)), value(store.window) });
            const restored = try makeWindowMode(store.window, null, false, mode, parent);
            defer closeWindow(restored);
            const frame = send(restored.native, "frame", o.Rect, .{});
            const visible = send(send(restored.native, "screen", Id, .{}) orelse send(o.cls("NSScreen"), "mainScreen", Id, .{}), "visibleFrame", o.Rect, .{});
            try std.testing.expect(window_features.validBounds(frame));
            try std.testing.expectEqual(frame, window_features.constrain(frame, visible, visible, send(restored.native, "minSize", o.Size, .{})).?);
            try std.testing.expectEqual(frame, NSRectFromString(try store.db.string("SELECT frame FROM windows WHERE id=?", &.{value(store.window)})));
        }
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "popup policy blocks unsolicited page scripts while user gestures can open windows" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const source = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(source);
        const web = source.web();
        const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
        try std.testing.expect(send(preferences, "javaScriptCanOpenWindowsAutomatically", bool, .{}));
        const before = windows.items.len;
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><script>window.blocked = window.open('about:blank', '_blank', 'popup,width=10000,height=10000') === null;</script>"), a.url("https://popup-policy.broder.test/") });
        try testWaitScript(web, "window.blocked === true");
        try std.testing.expectEqual(before, windows.items.len);
        try std.testing.expectEqual(@as(usize, 1), source.tabs.items.len);
        // evaluateJavaScript runs with WebKit's user-gesture indicator. Keep the
        // native popup policy active while exercising a permitted open.
        o.release(try testJavaScript(web, "window.child=window.open('about:blank', '_blank', 'popup,width=420,height=300'); true"));
        try std.testing.expectEqual(before + 1, windows.items.len);
        const child = windows.items[before];
        try std.testing.expect(child.popup);
        try std.testing.expect(send(send(send(child.web(), "configuration", Id, .{}), "preferences", Id, .{}), "javaScriptCanOpenWindowsAutomatically", bool, .{}));
        // Child pages must also route unsolicited requests through our blocker.
        _ = send(child.web(), "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><script>window.blocked = window.open('about:blank') === null;</script>"), a.url("https://popup-policy.broder.test/child") });
        try testWaitScript(child.web(), "window.blocked === true");
        try std.testing.expectEqual(before + 1, windows.items.len);
        send(child.native, "performClose:", void, .{@as(Id, null)});
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

test "blocked popup notice opens downloads once and follows its source tab" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    download_manager = .{ .db = database.?, .delegate = delegate, .changed = downloadsChanged, .progress_changed = downloadsProgressChanged };
    defer {
        download_manager.?.deinit();
        download_manager = null;
    }
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const directory = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ directory, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ directory, @as(Id, null) });
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(w);
        try w.store.db.setSetting("downloads.directory", a.absolute(directory));
        const source = w.selected().?;
        const web = source.web;
        var buffer: [128]u8 = undefined;
        const base = a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/popup-source", .{port}));
        const before = try w.store.db.scalar("SELECT count(*) FROM downloads", &.{});
        const html = str("<!doctype html><title>Source</title><script>window.blocked = window.open('/attachment', '_blank') === null;</script>");
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ html, base });
        try testWaitScript(web, "window.blocked === true");
        try std.testing.expect(source.blocked_popup != null);
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
        try std.testing.expectEqual(before, try w.store.db.scalar("SELECT count(*) FROM downloads", &.{}));
        try std.testing.expectEqualStrings("Pop-up Window Blocked", source.cell.?.contents.title.text());
        const button = source.cell.?.contents.popup_button.?;
        try std.testing.expect(!send(ui.native.id(button), "isHidden", bool, .{}));
        if (mode == .regular) if (getenv("BRODER_SNAPSHOT")) |path| {
            try snapshotRegion(ui.native.id(source.cell.?.root), native_ui.bounds(ui.native.id(source.cell.?.root)), std.mem.span(path));
            send(ui.native.id(button), "mouseEntered:", void, .{@as(Id, null)});
            var hover_path: [4096]u8 = undefined;
            try snapshotRegion(ui.native.id(source.cell.?.root), native_ui.bounds(ui.native.id(source.cell.?.root)), try std.fmt.bufPrint(&hover_path, "{s}.hover.png", .{std.mem.span(path)}));
            send(ui.native.id(button), "mouseExited:", void, .{@as(Id, null)});
        };
        // The icon stays reachable in a narrow tab, without opening the palette.
        for ([_]f64{ 234, 56, 40, 24, 8 }) |width| {
            source.cell.?.layoutFrame(o.rect(0, 5, width, 30), false);
            const frame = source.cell.?.root.frame();
            const slot = button.view().frame();
            try std.testing.expect(slot.size.width > 0 and slot.origin.x >= 0);
            const hit = send(ui.native.id(source.cell.?.root), "hitTest:", Id, .{o.Point{ .x = frame.origin.x + slot.origin.x + slot.size.width / 2, .y = frame.origin.y + 15 }});
            try std.testing.expectEqual(ui.native.id(button), hit);
        }
        w.layoutTabs();
        const notice_deadline = model.now() + 6;
        while (source.cell.?.contents.popup_notice and model.now() < notice_deadline) pump();
        try std.testing.expect(!source.cell.?.contents.popup_notice);
        try std.testing.expect(source.blocked_popup != null);
        try std.testing.expect(!send(ui.native.id(button), "isHidden", bool, .{}));
        // Selection and rebuilding the cell must not lose the pending request.
        _ = try w.store.add(.web, a.url("about:blank"), true);
        try w.sync();
        try std.testing.expect(source.blocked_popup != null);
        send(ui.native.id(button), "performClick:", void, .{@as(Id, null)});
        try std.testing.expect(source.blocked_popup == null);
        const deadline = model.now() + 8;
        while (try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}) <= before and model.now() < deadline) pump();
        try std.testing.expectEqual(before + 1, try w.store.db.scalar("SELECT count(*) FROM downloads WHERE status='completed'", &.{}));
        try std.testing.expectEqualStrings("/popup-source", o.text(send(send(web, "URL", Id, .{}), "path", Id, .{})));
        const destination = try w.store.db.string("SELECT destination FROM downloads WHERE status='completed' ORDER BY started_at DESC LIMIT 1", &.{});
        const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(o.text(destination))});
        const expected = "Broder attachment test\n";
        try std.testing.expectEqualSlices(u8, expected, send(data, "bytes", [*]const u8, .{})[0..send(data, "length", usize, .{})]);
        // A repeated action cannot create another request or child.
        const tabs_after = w.tabs.items.len;
        try openBlockedPopup(w, source);
        try std.testing.expectEqual(tabs_after, w.tabs.items.len);
        try std.testing.expect(send(ui.native.id(button), "isHidden", bool, .{}));
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Reloaded source</title><script>window.blocked = window.open('/attachment', '_blank') === null;</script>"), base });
        try testWaitScript(web, "document.title === 'Reloaded source' && window.blocked === true");
        try std.testing.expect(source.blocked_popup != null);
        for (w.tabs.items, 0..) |tab, index| if (tab == source) {
            try moveTab(w, index);
            break;
        };
        const moved = forWeb(web).?.window;
        try std.testing.expect(moved != w);
        try std.testing.expect(source.blocked_popup != null);
        const moved_button = source.cell.?.contents.popup_button.?;
        try std.testing.expect(!send(ui.native.id(moved_button), "isHidden", bool, .{}));
        // A stale action from the old window cannot open the moved request.
        openBlockedPopupClicked(w, button);
        try std.testing.expect(source.blocked_popup != null);
        // Navigate away: an old page's request must no longer be openable.
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Next page</title>"), base });
        try testWaitScript(web, "document.title === 'Next page'");
        try std.testing.expect(source.blocked_popup == null);
        try std.testing.expect(send(ui.native.id(moved_button), "isHidden", bool, .{}));
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

fn testPopupClosure() !void {
    const files = try TestFiles.init();
    defer files.deinit();
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const source = w.selected().?;
        try testFilePage(source.web);
        const preferences = send(send(source.web, "configuration", Id, .{}), "preferences", Id, .{});
        // Allow the test script to open a popup without WindowServer input.
        send(preferences, "setJavaScriptCanOpenWindowsAutomatically:", void, .{true});
        for (0..3) |scenario| {
            const opened = try testJavaScript(source.web, "window.popup=window.open('about:blank', 'broder-test-popup'); String(!!popup)");
            defer o.release(opened);
            try std.testing.expectEqualStrings("true", o.text(opened));
            const opened_deadline = model.now() + 8;
            while (w.tabs.items.len != 2 and model.now() < opened_deadline) pump();
            try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
            try std.testing.expect(w.selected() == source);
            const popup = w.tabs.items[1];
            const popup_web = o.retain(popup.web);
            defer o.release(popup_web);
            var child: ?*Window = null;
            defer if (child) |other| if (!other.closed) closeWindow(other);
            if (scenario == 1) {
                try w.store.select(popup.id);
                try w.sync();
            } else if (scenario == 2) {
                const next = windows.items.len;
                try moveTab(w, 1);
                child = windows.items[next];
                try std.testing.expect(child.?.web() == popup_web);
            }
            o.release(try testJavaScript(source.web, "popup.close(); 'closed'"));
            const closed_deadline = model.now() + 8;
            while ((forWeb(popup_web) != null or (child != null and !child.?.closed)) and model.now() < closed_deadline) pump();
            try std.testing.expect(forWeb(popup_web) == null);
            try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
            try std.testing.expect(w.selected() == source and !w.closed);
            if (child) |other| try std.testing.expect(other.closed);
            // Duplicate/late delegate delivery cannot close the opener.
            send(delegate, "webViewDidClose:", void, .{popup_web});
            try std.testing.expect(!w.closed and w.tabs.items.len == 1);
        }
        const alive = try testJavaScript(source.web, "document.title");
        defer o.release(alive);
        try std.testing.expectEqualStrings("File integration test", o.text(alive));
        const drag = broder_test_drag_create(source.web, null, files.urls, 30);
        defer broder_test_drag_dispose(drag);
        try std.testing.expect(broder_test_drag_target(drag) == source.web);
    }
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_web_fullscreen_state(Id, isize) void;
fn testMetadataObservations() !void {
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        w.dismissPalette();
        const tab = w.selected().?;
        const web = o.retain(tab.web);
        defer o.release(web);
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Initial event title</title>"), a.url("https://events.broder.test/page") });
        const deadline = model.now() + 8;
        while ((tab.visit == null or !eqText(tab.title, "Initial event title")) and model.now() < deadline) pump();
        try std.testing.expect(tab.visit != null);
        const visit = tab.visit.?;
        _ = try w.store.add(.web, null, true);
        try w.sync(); // Background titles, as well as the selected URL, reach the cell.
        o.release(try testJavaScript(web, "document.title='Title after loading'; history.replaceState({}, '', '/replaced'); 'done'"));
        const changed_deadline = model.now() + 8;
        while ((!eqText(tab.title, "Title after loading") or !eqText(tab.url, "https://events.broder.test/replaced")) and model.now() < changed_deadline) pump();
        try std.testing.expectEqualStrings("Title after loading", o.text(tab.title));
        try std.testing.expectEqualStrings("Title after loading", o.text(send(ui.native.id(tab.cell.?.contents.title), "stringValue", Id, .{})));
        try std.testing.expectEqualStrings("https://events.broder.test/replaced", o.text(try w.store.db.string("SELECT url FROM tabs WHERE id=?", &.{value(tab.id)})));
        try std.testing.expectEqualStrings("Title after loading", o.text(try w.store.db.string("SELECT title FROM visits WHERE id=?", &.{.{ .integer = visit }})));
        // Repeated KVO notifications must not write the same metadata again.
        try w.store.db.exec("CREATE TEMP TABLE metadata_writes(n); CREATE TEMP TRIGGER metadata_write AFTER UPDATE OF url,title ON tabs BEGIN INSERT INTO metadata_writes VALUES (1); END");
        send(web, "willChangeValueForKey:", void, .{str("title")});
        send(web, "didChangeValueForKey:", void, .{str("title")});
        pump();
        try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM metadata_writes", &.{}));
        try w.store.db.exec("DROP TRIGGER metadata_write; DROP TABLE metadata_writes");
        // A rejected history write must roll back the tab row and leave cached
        // metadata unchanged, so a later delivery of the same values can retry.
        tab.stopObserving();
        o.release(try testJavaScript(web, "document.title='Recovered metadata'; history.replaceState({}, '', '/recovered'); 'done'"));
        const native_deadline = model.now() + 8;
        while ((!eqText(send(web, "title", Id, .{}), "Recovered metadata") or !std.mem.eql(u8, a.absolute(send(web, "URL", Id, .{})), "https://events.broder.test/recovered")) and model.now() < native_deadline) pump();
        try std.testing.expectEqualStrings("Recovered metadata", o.text(send(web, "title", Id, .{})));
        try std.testing.expectEqualStrings("https://events.broder.test/recovered", a.absolute(send(web, "URL", Id, .{})));
        const generation = tab.icon_generation;
        {
            try w.store.db.exec("CREATE TEMP TRIGGER reject_history BEFORE UPDATE ON visits BEGIN SELECT RAISE(ABORT,'metadata failure fixture'); END");
            defer w.store.db.exec("DROP TRIGGER reject_history") catch {};
            try std.testing.expectError(error.SQLite, updateMetadata(w, tab));
            try std.testing.expectEqualStrings("Title after loading", o.text(tab.title));
            try std.testing.expectEqualStrings("https://events.broder.test/replaced", o.text(tab.url));
            try std.testing.expectEqual(generation, tab.icon_generation);
            try std.testing.expectEqualStrings("Title after loading", o.text(try w.store.db.string("SELECT title FROM tabs WHERE id=?", &.{value(tab.id)})));
            try std.testing.expectEqualStrings("Title after loading", o.text(try w.store.db.string("SELECT title FROM visits WHERE id=?", &.{.{ .integer = visit }})));
        }
        tab.observe();
        const recovered_deadline = model.now() + 8;
        while (!eqText(tab.title, "Recovered metadata") and model.now() < recovered_deadline) pump();
        try std.testing.expectEqualStrings("Recovered metadata", o.text(tab.title));
        try std.testing.expectEqualStrings("Recovered metadata", o.text(try w.store.db.string("SELECT title FROM visits WHERE id=?", &.{.{ .integer = visit }})));
        {
            try w.store.db.exec("CREATE TEMP TABLE history_writes(n); CREATE TEMP TRIGGER history_write AFTER UPDATE OF title ON visits BEGIN INSERT INTO history_writes VALUES (1); END");
            defer w.store.db.exec("DROP TRIGGER history_write; DROP TABLE history_writes") catch {};
            o.release(try testJavaScript(web, "history.replaceState({}, '', '/url-only'); 'done'"));
            const url_deadline = model.now() + 8;
            while (!eqText(tab.url, "https://events.broder.test/url-only") and model.now() < url_deadline) pump();
            try std.testing.expectEqualStrings("https://events.broder.test/url-only", o.text(tab.url));
            try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM history_writes", &.{}));
        }
        // Moving preserves the registration; callback ownership follows the view.
        try moveTab(w, 0);
        const moved = windows.items[windows.items.len - 1];
        defer if (!moved.closed) closeWindow(moved);
        try std.testing.expect(moved.web() == web and tab.observation != null);
        o.release(try testJavaScript(web, "document.title='Moved title'; history.pushState({}, '', '/pushed#hash'); 'done'"));
        const moved_deadline = model.now() + 8;
        while ((!eqText(tab.title, "Moved title") or !eqText(tab.url, "https://events.broder.test/pushed#hash")) and model.now() < moved_deadline) pump();
        try std.testing.expectEqualStrings("Moved title", o.text(try moved.store.db.string("SELECT title FROM tabs WHERE id=?", &.{value(tab.id)})));
        try std.testing.expectEqualStrings("https://events.broder.test/pushed#hash", o.text(send(ui.native.id(tab.cell.?.contents.title), "stringValue", Id, .{})));
        // Popup creation replaces the provisional WebView; the replacement must
        // receive its own metadata observer even before its first navigation.
        const config = o.new("WKWebViewConfiguration");
        defer o.release(config);
        const popup = createWeb(delegate, o.sel("webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:"), web, config, null, null);
        try std.testing.expect(popup != null);
        const popup_tab = forWeb(popup).?.tab;
        _ = send(popup, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Popup initial</title>"), a.url("about:blank") });
        const popup_deadline = model.now() + 8;
        while (!eqText(popup_tab.title, "Popup initial") and model.now() < popup_deadline) pump();
        o.release(try testJavaScript(popup, "document.title='Popup callback'; 'done'"));
        const popup_changed_deadline = model.now() + 8;
        while (!eqText(popup_tab.title, "Popup callback") and model.now() < popup_changed_deadline) pump();
        try std.testing.expectEqualStrings("Popup callback", o.text(try moved.store.db.string("SELECT title FROM tabs WHERE id=?", &.{value(popup_tab.id)})));
        // Queue a callback, then close both owners (including private storage)
        // before delivery. The retained WebView can still emit after disposal.
        send(web, "willChangeValueForKey:", void, .{str("title")});
        send(web, "didChangeValueForKey:", void, .{str("title")});
        closeWindow(w);
        closeWindow(moved);
        send(web, "willChangeValueForKey:", void, .{str("URL")});
        send(web, "didChangeValueForKey:", void, .{str("URL")});
        pump();
    }
}

fn testTabSyncFailureCleanup() !void {
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer closeWindow(w);
        const original = w.selected().?;
        const original_observer = original.observation;
        const added = try w.store.add(.web, a.url("about:blank"), false);
        // Fail after a new WebView and its observer have been created.
        {
            try w.store.db.exec("CREATE TEMP TRIGGER reject_tab_load BEFORE UPDATE OF url ON tabs BEGIN SELECT RAISE(ABORT,'tab load failure fixture'); END");
            defer w.store.db.exec("DROP TRIGGER reject_tab_load") catch {};
            try std.testing.expectError(error.SQLite, w.sync());
            try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
            try std.testing.expect(w.tabs.items[0] == original and original.observation == original_observer);
        }
        // Fail after one new tab has entered the provisional list, exercising
        // list cleanup as well as cleanup of the currently constructing tab.
        try w.store.db.execute("INSERT INTO tabs(id,window_id,position,kind,title) VALUES ('invalid-event-tab',?,99,'invalid','Invalid fixture')", &.{value(w.store.window)});
        try std.testing.expectError(error.InvalidTabKind, w.sync());
        try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
        try std.testing.expect(w.tabs.items[0] == original);
        try w.store.db.exec("DELETE FROM tabs WHERE id='invalid-event-tab'");
        // Now commit the list, then fail the attachment query. The committed
        // list must stay owned by the window, usable on retry and on closure.
        {
            try w.store.db.exec("ALTER TABLE tab_focus RENAME TO unavailable_focus");
            defer w.store.db.exec("ALTER TABLE unavailable_focus RENAME TO tab_focus") catch {};
            try std.testing.expectError(error.SQLite, w.sync());
            try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
            try std.testing.expect(w.tabs.items[0] == original);
            try std.testing.expect(eq(w.tabs.items[1].id, added));
        }
        try w.sync();
        try std.testing.expect(w.tabs.items[0] == original and original.observation == original_observer);
        try std.testing.expect(w.tabs.items[1].observation != null);
        // Drain callbacks queued by both failed constructions and the live view.
        pump();
        pump();
    }
}

fn testAttachmentEvents() !void {
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer if (!w.closed) closeWindow(w);
        const first = w.selected().?;
        _ = try w.store.add(.web, a.url("about:blank"), true);
        try w.sync();
        try std.testing.expect(send(first.web, "superview", Id, .{}) == w.content);
        try std.testing.expect(send(first.web, "isHidden", bool, .{}));
        try std.testing.expect(w.attachment_timer != null);
        // Bring the actual SQL deadline close without waiting a full minute.
        try w.store.db.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?", &.{ .{ .real = model.now() - 59.9 }, value(first.id) });
        try w.attach();
        const old_timer = o.retain(w.attachment_timer);
        defer o.release(old_timer);
        try w.store.select(first.id);
        try w.sync();
        try std.testing.expect(!send(old_timer, "isValid", bool, .{}));
        try std.testing.expect(!send(first.web, "isHidden", bool, .{}));
        // Only the background tab expires; selected tabs have no deadline.
        const background = w.tabs.items[1];
        try w.store.db.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?", &.{ .{ .real = model.now() - 59.9 }, value(background.id) });
        try w.attach();
        const deadline = model.now() + 2;
        while (send(background.web, "superview", Id, .{}) != null and model.now() < deadline) pump();
        try std.testing.expect(send(background.web, "superview", Id, .{}) == null);
        try std.testing.expect(send(first.web, "superview", Id, .{}) == w.content);
        try std.testing.expect(w.attachment_timer == null and w.attachment_expiry == null);
        try w.store.select(background.id);
        try w.sync();
        try std.testing.expect(send(background.web, "superview", Id, .{}) == w.content);
        const closing_timer = o.retain(w.attachment_timer);
        defer o.release(closing_timer);
        closeWindow(w);
        try std.testing.expect(!send(closing_timer, "isValid", bool, .{}));
        send(closing_timer, "fire", void, .{});
        pump();
    }
}

fn testPageFullscreenOwnership() !void {
    for ([_]Window.Mode{ .regular, .private }) |mode| {
        const w = try makeWindowMode(null, a.url("about:blank"), true, mode, null);
        defer send(w.native, "performClose:", void, .{@as(Id, null)});
        w.dismissPalette();
        const web = w.web();
        const preferences = send(send(web, "configuration", Id, .{}), "preferences", Id, .{});
        try std.testing.expect(send(preferences, "isElementFullscreenEnabled", bool, .{}));
        _ = send(web, "loadHTMLString:baseURL:", Id, .{ str(@embedFile("fixtures/fullscreen.html")), a.url("about:blank") });
        const deadline = model.now() + 8;
        while (!eqText(send(web, "title", Id, .{}), "Page fullscreen test") and model.now() < deadline) pump();
        const enabled = try testJavaScript(web, "String(document.fullscreenEnabled)");
        defer o.release(enabled);
        try std.testing.expectEqualStrings("true", o.text(enabled));
        const host = native_ui.view("BroderView", o.rect(0, 0, 1920, 1080));
        defer o.release(host);
        const fullscreen_frame = o.rect(0, 0, 1920, 1080);
        native_ui.add(host, web);
        native_ui.frame(web, fullscreen_frame);
        defer broder_test_web_fullscreen_state(web, 0);
        for ([_]isize{ 1, 2, 3 }) |state| {
            broder_test_web_fullscreen_state(web, state);
            try w.sync(); // Includes attach, layout and focus restoration.
            pump();
            try std.testing.expect(send(web, "superview", Id, .{}) == host);
            try std.testing.expectEqual(fullscreen_frame, send(web, "frame", o.Rect, .{}));
            try std.testing.expect(!send(web, "isHidden", bool, .{}));
        }
        broder_test_web_fullscreen_state(web, 0);
        // Fullscreen KVO alone must restore the normal hierarchy.
        const exit_deadline = model.now() + 2;
        while (send(web, "superview", Id, .{}) != w.content and model.now() < exit_deadline) pump();
        try std.testing.expect(send(web, "superview", Id, .{}) == w.content);
        try std.testing.expectEqual(native_ui.bounds(w.content), send(web, "frame", o.Rect, .{}));
        try std.testing.expect(w.web() == web);
        // Expiry/selection can happen while WebKit owns the view. Even an
        // expired background page remains untouched until the exit callback.
        broder_test_web_fullscreen_state(web, 1);
        native_ui.add(host, web);
        native_ui.frame(web, fullscreen_frame);
        _ = try w.store.add(.web, null, true);
        try w.sync();
        const fullscreen_tab = w.tabs.items[0];
        try w.store.db.execute("UPDATE tab_focus SET last_active_at=? WHERE tab_id=?", &.{ .{ .real = model.now() - 59.9 }, value(fullscreen_tab.id) });
        try w.attach();
        broder_test_web_fullscreen_state(web, 2);
        const expiry_deadline = model.now() + 2;
        while (w.attachment_timer != null and model.now() < expiry_deadline) pump();
        try std.testing.expect(w.attachment_timer == null);
        try std.testing.expect(send(web, "superview", Id, .{}) == host);
        try std.testing.expectEqual(fullscreen_frame, send(web, "frame", o.Rect, .{}));
        try std.testing.expect(!send(web, "isHidden", bool, .{}));
        broder_test_web_fullscreen_state(web, 3);
        try w.attach();
        try std.testing.expect(send(web, "superview", Id, .{}) == host);
        broder_test_web_fullscreen_state(web, 0);
        const detached_deadline = model.now() + 2;
        while (send(web, "superview", Id, .{}) != null and model.now() < detached_deadline) pump();
        try std.testing.expect(send(web, "superview", Id, .{}) == null);
    }
}

extern "c" fn broder_test_activity_state(Id, bool, bool) void;
extern "c" fn broder_test_activity_reset() void;
extern "c" fn broder_test_activity_input(Id) void;
fn waitForVisit(tab: *Tab, previous: ?i64) !i64 {
    const deadline = model.now() + 8;
    while ((tab.visit == null or tab.visit == previous or send(tab.web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expect(tab.visit != null and tab.visit != previous);
    return tab.visit.?;
}
fn postActivityNotification(name: []const u8) void {
    send(send(o.cls("NSNotificationCenter"), "defaultCenter", Id, .{}), "postNotificationName:object:", void, .{ str(name), if (std.mem.startsWith(u8, name, "NSWindow")) send(application, "keyWindow", Id, .{}) else application });
}

test "AppKit visit events native activation idle navigation origins and private teardown" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    const url = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("visits.html")});
    try std.testing.expect(send(str("<!doctype html><title>Visit fixture</title><p>Activity</p>"), "writeToURL:atomically:encoding:error:", bool, .{ url, true, @as(usize, 4), @as(Id, null) }));
    const w = try makeWindow(null, url);
    defer if (!w.closed) closeWindow(w);
    const first = w.selected().?;
    const original = try waitForVisit(first, null);
    const db = w.store.db;
    startActivity();
    defer stopActivity();
    broder_test_activity_state(w.native, true, true);
    defer broder_test_activity_reset();
    postActivityNotification("NSApplicationDidBecomeActiveNotification");
    try std.testing.expectEqual(original, activity_tracker.?.active.?.visit);
    broder_test_activity_state(w.native, false, true);
    postActivityNotification("NSApplicationDidResignActiveNotification");
    postActivityNotification("NSApplicationDidResignActiveNotification");
    try std.testing.expect(activity_tracker.?.active == null);
    broder_test_activity_state(w.native, true, true);
    postActivityNotification("NSApplicationDidBecomeActiveNotification");
    try std.testing.expectEqual(@as(i64, 3), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
    var expired = activityClock();
    expired.monotonic -= 301;
    expired.wall -= 301;
    activity_tracker.?.last_input = expired;
    activityChanged(0);
    try std.testing.expectEqualStrings("idle", o.text(try db.string("SELECT reason FROM visit_events ORDER BY id DESC LIMIT 1", &.{})));
    broder_test_activity_input(w.native);
    try std.testing.expect(activity_tracker.?.active != null);
    try std.testing.expectEqual(@as(i64, 5), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
    activityChanged(4); // sleep
    activityChanged(5); // wake
    postActivityNotification("NSApplicationDidBecomeActiveNotification");
    try std.testing.expect(activity_tracker.?.active == null);
    broder_test_activity_input(w.native);
    try std.testing.expect(activity_tracker.?.active != null);
    // A background child carries the original visit even if the opener navigates.
    const child_id = try w.addLinkTab(first.id, url, false);
    try w.sync();
    const child = w.tabs.items[1];
    o.release(try testJavaScript(first.web, "history.pushState({}, '', '#next'); true"));
    const pushed = try waitForVisit(first, original);
    const child_visit = try waitForVisit(child, null);
    try std.testing.expectEqual(original, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = pushed }}));
    try std.testing.expectEqual(original, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = child_visit }}));
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visit_events WHERE visit_id=?", &.{.{ .integer = child_visit }}));
    o.release(try testJavaScript(first.web, "history.replaceState({}, '', '#replacement'); true"));
    pump();
    try std.testing.expectEqual(pushed, first.visit.?);
    // The history row's ID, rather than the currently selected page, is the origin.
    try testOpenHistory(w, original);
    const reopened_tab = w.selected().?;
    const reopened_visit = try waitForVisit(reopened_tab, null);
    try std.testing.expectEqual(original, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = reopened_visit }}));
    try w.store.select(child_id);
    try w.sync();
    try std.testing.expectEqual(child_visit, activity_tracker.?.active.?.visit);
    // A failed provisional request leaves the displayed visit and its focus intact.
    didStart(null, o.sel("webView:didStartProvisionalNavigation:"), child.web, null);
    didFailNavigation(null, o.sel("webView:didFailProvisionalNavigation:withError:"), child.web, null, null);
    try std.testing.expectEqual(child_visit, child.visit.?);
    try std.testing.expectEqual(child_visit, activity_tracker.?.active.?.visit);
    try perform(w, .close_tab);
    try std.testing.expectEqualStrings("close", o.text(try db.string("SELECT reason FROM visit_events WHERE visit_id=? AND type='blur' ORDER BY id DESC LIMIT 1", &.{.{ .integer = child_visit }})));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM visits WHERE id=?", &.{.{ .integer = child_visit }}));
    // Palette history preserves the selected history ID when opening a window.
    const palette_url = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("palette.html")});
    try std.testing.expect(send(str("<!doctype html><title>Palette origin</title>"), "writeToURL:atomically:encoding:error:", bool, .{ palette_url, true, @as(usize, 4), @as(Id, null) }));
    const palette_origin = (try model.record(db, palette_url, "Palette origin", model.now(), &.{})).?;
    try w.presentPalette(false);
    ui.native.textField(w.input).setText("Palette origin");
    try w.search();
    var found_history = false;
    for (w.results.items, 0..) |result, index| if (result.source_visit == palette_origin) {
        w.selection = index;
        found_history = true;
        break;
    };
    try std.testing.expect(found_history);
    try w.activateResult(command | option);
    const opened_window = windows.items[windows.items.len - 1];
    const palette_visit = try waitForVisit(opened_window.selected().?, null);
    try std.testing.expectEqual(palette_origin, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = palette_visit }}));
    closeWindow(opened_window);
    const reloaded = w.selected().?;
    const before_reload = reloaded.visit;
    try perform(w, .reload);
    const after_reload = try waitForVisit(reloaded, before_reload);
    try std.testing.expectEqual(before_reload.?, try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = after_reload }}));
    const count = try db.scalar("SELECT count(*) FROM visits", &.{});
    didFinish(null, o.sel("webView:didFinishNavigation:"), reloaded.web, reloaded.navigation);
    try std.testing.expectEqual(count, try db.scalar("SELECT count(*) FROM visits", &.{}));
    const private = try makeWindowMode(null, url, true, .private, null);
    defer if (!private.closed) closeWindow(private);
    const private_visit = try waitForVisit(private.selected().?, null);
    broder_test_activity_state(private.native, true, true);
    postActivityNotification("NSWindowDidBecomeKeyNotification");
    try std.testing.expectEqual(private_visit, activity_tracker.?.active.?.visit);
    try std.testing.expect(activity_tracker.?.active.?.db.handle != db.handle);
    closeWindow(private);
    try std.testing.expect(activity_tracker.?.active == null);
    // Observation callbacks after private teardown cannot use its closed database.
    activityChanged(0);
    broder_test_activity_state(w.native, true, false);
    activityChanged(1);
    try std.testing.expect(activity_tracker.?.active == null);
    broder_test_activity_reset();
    stopActivity();
    try testMetadataObservations();
    try std.testing.expect(broder_test_desktop_isolated());
}

test "AppKit upgrade restores saved tabs and can open legacy history" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    const profile_url = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("upgrade.sqlite")});
    const path = std.mem.span(send(send(profile_url, "path", Id, .{}), "UTF8String", [*:0]const u8, .{}));
    try sql.testVersionSevenProfile(path);
    const upgraded = try sql.Database.open(path);
    database.?.deinit();
    database = upgraded;
    const db = database.?;
    const window = try makeWindow(str("saved"), null);
    try std.testing.expectEqual(@as(usize, 3), window.tabs.items.len);
    try std.testing.expect(eqText(window.tabs.items[0].id, "page"));
    try std.testing.expect(eqText(window.tabs.items[1].id, "empty"));
    try std.testing.expect(window.tabs.items[1].web == null);
    try std.testing.expectEqual(model.Kind.history, window.tabs.items[2].kind);
    try std.testing.expect(eqText(window.selected().?.id, "page"));
    try std.testing.expectEqual(@as(i64, 0), try db.scalar("SELECT count(*) FROM visit_events", &.{}));
    // Simulate a normal quit: persisted windows survive and restore a second time.
    terminating = true;
    closeWindow(window);
    terminating = false;
    const restored = try makeWindow(str("saved"), null);
    try std.testing.expectEqual(@as(usize, 3), restored.tabs.items.len);
    try std.testing.expect(eqText(restored.selected().?.id, "page"));
    // An old row with unknown provenance can still be opened and become an origin.
    const page = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("legacy.html")});
    try std.testing.expect(send(str("<!doctype html><title>Legacy history</title>"), "writeToURL:atomically:encoding:error:", bool, .{ page, true, @as(usize, 4), @as(Id, null) }));
    try db.execute("UPDATE visits SET url=? WHERE id=42", &.{value(str(a.absolute(page)))});
    try testOpenHistory(restored, 42);
    const visit = try waitForVisit(restored.selected().?, null);
    try std.testing.expectEqual(@as(i64, 42), try db.scalar("SELECT source_visit_id FROM visits WHERE id=?", &.{.{ .integer = visit }}));
    try std.testing.expectEqual(@as(i64, 1), try db.scalar("SELECT count(*) FROM visits WHERE id=42 AND tab_id IS NULL AND source_visit_id IS NULL", &.{}));
    try std.testing.expect(broder_test_desktop_isolated());
}

test "internal pages preserve session scope tab identity restore and website isolation" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const regular = try makeWindow(null, null);
    const private = try makeWindowMode(null, null, true, .private, null);
    const related = try private.childWindow(null, true);
    const separate = try makeWindowMode(null, null, true, .private, null);
    try perform(regular, .settings);
    const regular_settings = regular.selected().?;
    try perform(private, .settings);
    const private_settings = private.selected().?;
    try perform(related, .settings);
    try perform(separate, .settings);
    o.release(try testInternalRequest(regular_settings.web, "settings.patch", "{\"zoom.default\":1.25}"));
    o.release(try testInternalRequest(private_settings.web, "settings.patch", "{\"zoom.default\":1.5}"));
    try testWaitScript(related.web(), "document.getElementById('default-zoom')?.value === '1.5'");
    try testWaitScript(separate.web(), "document.getElementById('default-zoom')?.value === '1'");
    try testWaitScript(regular_settings.web, "document.getElementById('default-zoom')?.value === '1.25'");
    try testWaitScript(private_settings.web, "document.getElementById('profile-reveal')?.disabled === true");
    try std.testing.expectEqual(@as(f64, 1), send(private_settings.web, "pageZoom", f64, .{}));
    try std.testing.expect(!send(websiteData(regular_settings.web), "isPersistent", bool, .{}));
    try std.testing.expect(websiteData(private_settings.web) != private.session.?.website_data);
    try std.testing.expect(send(send(regular_settings.web, "configuration", Id, .{}), "webExtensionController", Id, .{}) == null);
    const website = try regular.store.add(.web, a.url("about:blank"), true);
    try regular.sync();
    try testWaitScript(regular.web(), "document.readyState === 'complete'");
    const ordinary_bridge = try testJavaScript(regular.web(), "Boolean(window.webkit?.messageHandlers?.broder)");
    defer o.release(ordinary_bridge);
    try std.testing.expect(!send(ordinary_bridge, "boolValue", bool, .{}));
    const ordinary_web = regular.web();
    // Real bridge validation rejects the whole patch before DB or live-view effects.
    o.release(try testJavaScript(regular_settings.web,
        \\webkit.messageHandlers.broder.postMessage({version:1,id:'invalid-patch',document:__broderDocument,method:'settings.patch',params:{'zoom.default':2,'permissions.camera':'invalid'}}).then(r=>window.invalidPatchRejected=!!r.error);true
    ));
    try testWaitScript(regular_settings.web, "window.invalidPatchRejected === true");
    try std.testing.expectEqual(@as(f64, 1.25), try model.zoom(regular.store.db, null));
    try std.testing.expectEqual(@as(f64, 1.25), send(ordinary_web, "pageZoom", f64, .{}));
    o.release(try testInternalRequest(regular_settings.web, "settings.patch", "{\"zoom.default\":1.375,\"permissions.camera\":\"block\"}"));
    try std.testing.expectEqual(@as(f64, 1.375), send(ordinary_web, "pageZoom", f64, .{}));
    try std.testing.expectEqual(@as(f64, 1), send(regular_settings.web, "pageZoom", f64, .{}));
    const patched = try testInternalRequest(regular_settings.web, "settings.get", "{}");
    defer o.release(patched);
    try std.testing.expectEqualStrings("block", try j.string(j.get(j.get(patched, "values"), "permissions.camera")));
    try std.testing.expectEqual(@as(f64, 1.375), try j.numeric(j.get(j.get(patched, "values"), "zoom.default")));
    try regular.store.select(regular_settings.id);
    try regular.sync();
    try std.testing.expect(regular.web() == regular_settings.web);
    // Typed addresses take the same browser command, keeping one Settings tab.
    try regular.presentPalette(true);
    ui.native.textField(regular.input).setText("broder://settings/");
    try regular.search();
    try regular.activateResult(0);
    try std.testing.expect(regular.selected() == regular_settings);
    // A moved page resolves its current session/window at message delivery.
    const target = try makeWindowWithInitial(null, null, false);
    const settings_web = regular_settings.web;
    var index: usize = 0;
    for (regular.tabs.items, 0..) |tab, i| if (tab == regular_settings) {
        index = i;
        break;
    };
    try moveTabTo(regular, index, target, 0, false);
    try std.testing.expect(target.web() == settings_web);
    o.release(try testInternalRequest(settings_web, "settings.patch", "{\"zoom.default\":1.1}"));
    try std.testing.expectEqual(@as(f64, 1.1), try model.zoom(target.store.db, null));
    // The parent's UI can close while the related private session stays alive.
    closeWindow(private);
    try std.testing.expect(private.session == null and related.session.?.users == 1);
    const related_snapshot = try testInternalRequest(related.web(), "settings.get", "{}");
    defer o.release(related_snapshot);
    try std.testing.expectEqual(@as(f64, 1.5), try j.numeric(j.get(j.get(related_snapshot, "values"), "zoom.default")));
    try std.testing.expectEqual(@as(i64, 0), try related.store.db.scalar("SELECT count(*) FROM visits", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try database.?.scalar("SELECT count(*) FROM visits WHERE url LIKE 'broder:%'", &.{}));
    // Old persisted kinds reopen as internal views without changing their IDs/schema.
    const saved_window = o.retain(target.store.window);
    defer o.release(saved_window);
    const saved_tab = o.retain(regular_settings.id);
    defer o.release(saved_tab);
    terminating = true;
    closeWindow(target);
    terminating = false;
    const restored = try makeWindow(saved_window, null);
    try std.testing.expect(eq(restored.selected().?.id, saved_tab));
    try std.testing.expectEqual(model.Kind.settings, restored.selected().?.kind);
    o.release(try testInternalRequest(restored.web(), "settings.get", "{}"));
    const previous_document = try testJavaScript(restored.web(), "window.__broderDocument");
    defer o.release(previous_document);
    try perform(restored, .reload);
    const reload_deadline = model.now() + 10;
    while (model.now() < reload_deadline) {
        const document = testJavaScript(restored.web(), "window.__broderDocument || ''") catch {
            pump();
            continue;
        };
        defer o.release(document);
        if (o.text(document).len > 0 and !eq(document, previous_document)) break;
        pump();
    }
    o.release(try testInternalRequest(restored.web(), "settings.get", "{}"));
    try std.testing.expectEqual(@as(i64, 9), try database.?.scalar("PRAGMA user_version", &.{}));
    _ = website;
    try std.testing.expect(broder_test_desktop_isolated());
}

test "internal pages extensions runtime stays outside private sessions and privileged pages" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    defer finishTestApplication();
    const data_store = send(o.cls("WKWebsiteDataStore"), "nonPersistentDataStore", Id, .{});
    extension_manager = broder_extensions_create(files.directory, data_store, extensionsChanged, extensionNavigate);
    try std.testing.expect(extension_manager != null);
    const regular = try makeWindow(null, a.url("about:blank"));
    const website = regular.web();
    const website_id = regular.selected().?.id;
    try testWaitScript(website, "document.readyState === 'complete'");
    try std.testing.expect(send(send(website, "configuration", Id, .{}), "webExtensionController", Id, .{}) == broder_extensions_controller(extension_manager));
    try std.testing.expect(regular.extension_toolbar != null);
    const private = try makeWindowMode(null, a.url("about:blank"), true, .private, null);
    try std.testing.expect(private.extension_toolbar == null);
    try std.testing.expect(send(send(private.web(), "configuration", Id, .{}), "webExtensionController", Id, .{}) == null);
    // Reused configurations must not carry a regular extension controller into private popups.
    const config = o.new("WKWebViewConfiguration");
    defer o.release(config);
    send(config, "setWebExtensionController:", void, .{broder_extensions_controller(extension_manager)});
    private.configureWeb(config);
    try std.testing.expect(send(config, "webExtensionController", Id, .{}) == null);
    try perform(regular, .extensions);
    const management = regular.web();
    try std.testing.expect(send(send(management, "configuration", Id, .{}), "webExtensionController", Id, .{}) == null);
    const extension_snapshot = try testInternalRequest(management, "extensions.get", "{}");
    defer o.release(extension_snapshot);
    try std.testing.expect(!try j.boolValue(j.get(extension_snapshot, "private")));
    try std.testing.expectEqual(@as(usize, 0), send(j.get(extension_snapshot, "items"), "count", usize, .{}));
    try perform(private, .extensions);
    const private_snapshot = try testInternalRequest(private.web(), "extensions.get", "{}");
    defer o.release(private_snapshot);
    try std.testing.expect(try j.boolValue(j.get(private_snapshot, "private")));
    try std.testing.expectEqual(@as(usize, 0), send(j.get(private_snapshot, "items"), "count", usize, .{}));
    try std.testing.expectError(error.InvalidParameters, performExtensionNavigation(0, regular.native, website_id, a.url("broder://settings/")));
    try std.testing.expectError(error.InvalidParameters, performExtensionNavigation(1, regular.native, null, a.url("file:///etc/hosts")));
    try std.testing.expectError(error.NotAvailable, performExtensionNavigation(1, private.native, null, a.url("https://example.test/")));
    try std.testing.expectError(error.NotAvailable, performExtensionNavigation(2, regular.native, regular.selected().?.id, null));
    // Native blank tabs have stable IDs before they allocate a WebView.
    const blank_id = o.retain(try regular.store.add(.web, null, false));
    defer o.release(blank_id);
    try regular.sync();
    try std.testing.expect(try performExtensionNavigation(2, regular.native, blank_id, null) != null);
    try std.testing.expect(regular.selected().?.web == null);
    try std.testing.expect(try performExtensionNavigation(0, regular.native, blank_id, a.url("about:blank")) != null);
    try std.testing.expect(regular.selected().?.web != null);
    const background = try performExtensionNavigation(6, regular.native, null, a.url("about:blank#background"));
    try std.testing.expect(background != null);
    try std.testing.expect(eq(regular.selected().?.id, blank_id));
    try std.testing.expect(send(send(background, "configuration", Id, .{}), "webExtensionController", Id, .{}) == broder_extensions_controller(extension_manager));
    const FramePolicy = struct {
        extern "c" fn broder_test_frame_policy(Id, Id, bool) isize;
    };
    const extension_resource = a.url("webkit-extension://abcdefghijklmnopabcdefghijklmnop/popup.html");
    try std.testing.expectEqual(@as(isize, 0), FramePolicy.broder_test_frame_policy(background, extension_resource, true));
    try std.testing.expectEqual(@as(isize, 0), FramePolicy.broder_test_frame_policy(background, extension_resource, false));
    try std.testing.expect(try performExtensionNavigation(3, regular.native, blank_id, null) != null);
    try std.testing.expect(broder_test_desktop_isolated());
}

test "internal pages native blocker updates preserve extension owned content rules" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const own_db = try sql.Database.openEphemeral();
    defer own_db.deinit();
    const foreign_db = try sql.Database.openEphemeral();
    defer foreign_db.deinit();
    var own = adblock.Blocker{ .db = own_db };
    defer own.deinit();
    var foreign = adblock.Blocker{ .db = foreign_db };
    defer foreign.deinit();
    const own_rules = str("[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"css-display-none\",\"selector\":\".own\"}}]");
    const foreign_rules = str("[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"css-display-none\",\"selector\":\".foreign\"}}]");
    try own.install(send(own_rules, "dataUsingEncoding:", Id, .{@as(usize, 4)}));
    try foreign.install(send(foreign_rules, "dataUsingEncoding:", Id, .{@as(usize, 4)}));
    const deadline = model.now() + 10;
    while ((own.updating or foreign.updating) and model.now() < deadline) pump();
    try std.testing.expect(own.list != null and foreign.list != null);
    const Cleanup = struct {
        extern "c" fn broder_remove_rules(Id) void;
    };
    defer Cleanup.broder_remove_rules(own_db.setting("adblock.identifier") catch null);
    defer Cleanup.broder_remove_rules(foreign_db.setting("adblock.identifier") catch null);
    const w = try makeWindow(null, a.url("about:blank"));
    const web = w.web();
    const controller = send(send(web, "configuration", Id, .{}), "userContentController", Id, .{});
    send(controller, "addContentRuleList:", void, .{foreign.list});
    own.apply(controller);
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<html><body><div class='own'>Own</div><div class='foreign'>Foreign</div></body></html>"), a.url("https://rules.fixture.test/first") });
    try testWaitScript(web, "!!document.querySelector('.own') && getComputedStyle(document.querySelector('.own')).display === 'none' && getComputedStyle(document.querySelector('.foreign')).display === 'none'");
    try own.setEnabled(false);
    own.apply(controller);
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<html><body><div class='own'>Own</div><div class='foreign'>Foreign</div><div id='second'></div></body></html>"), a.url("https://rules.fixture.test/second") });
    try testWaitScript(web, "!!document.getElementById('second') && getComputedStyle(document.querySelector('.own')).display !== 'none' && getComputedStyle(document.querySelector('.foreign')).display === 'none'");
}

test "internal pages history checkbox ranges delete only selected session visits" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const regular = try makeWindow(null, null);
    const private = try makeWindowMode(null, null, true, .private, null);
    const related = try private.childWindow(null, true);
    for ([_]sql.Database{ regular.store.db, private.store.db }) |db| {
        try db.exec("INSERT INTO visits(id,url,title,visited_at) VALUES(1,'https://example.test/one','One',1),(2,'https://example.test/two','Two',2),(3,'https://example.test/three','Three',3),(4,'https://example.test/four','Four',4)");
    }
    try perform(regular, .settings);
    try testWaitScript(regular.web(), "typeof window.__broderDocument === 'string'");
    o.release(try testJavaScript(regular.web(),
        \\webkit.messageHandlers.broder.postMessage({version:1,id:'forbidden-delete',document:__broderDocument,method:'history.delete',params:{ids:['1']}}).then(r=>window.deleteDenied=!!r.error); true
    ));
    try testWaitScript(regular.web(), "window.deleteDenied === true");
    try perform(private, .history);
    try perform(related, .history);
    const web = private.web();
    try testWaitScript(web, "document.querySelectorAll('.history-item input').length === 4");
    try testWaitScript(related.web(), "document.querySelectorAll('.history-item input').length === 4");
    try testWaitScript(web, "document.getElementById('delete-selected').disabled");
    o.release(try testJavaScript(web,
        \\window.boxes = [...document.querySelectorAll('.history-item input')];
        \\boxes[0].click(); boxes[2].dispatchEvent(new MouseEvent('click', {bubbles:true, shiftKey:true})); true
    ));
    try testWaitScript(web, "boxes.map(b=>b.checked).join() === 'true,true,true,false' && !document.getElementById('delete-selected').disabled");
    o.release(try testJavaScript(web,
        \\boxes[0].dispatchEvent(new MouseEvent('click', {bubbles:true, shiftKey:true})); true
    ));
    try testWaitScript(web, "boxes.every(b=>!b.checked) && document.getElementById('delete-selected').disabled");
    o.release(try testJavaScript(web,
        \\boxes[1].click(); boxes[2].dispatchEvent(new MouseEvent('click', {bubbles:true, shiftKey:true})); document.getElementById('delete-selected').click(); true
    ));
    try testWaitScript(web, "document.querySelectorAll('.history-item input').length === 2 && document.getElementById('status').textContent === '2 visits' && document.getElementById('delete-selected').disabled");
    try testWaitScript(related.web(), "document.querySelectorAll('.history-item input').length === 2");
    try std.testing.expectEqual(@as(i64, 2), try private.store.db.scalar("SELECT count(*) FROM visits WHERE id IN (1,4)", &.{}));
    try std.testing.expectEqual(@as(i64, 0), try private.store.db.scalar("SELECT count(*) FROM visits WHERE id IN (2,3)", &.{}));
    try std.testing.expectEqual(@as(i64, 4), try regular.store.db.scalar("SELECT count(*) FROM visits", &.{}));
    try testWaitScript(web, "[...document.querySelectorAll('.history-url, .history-info button')].every(e=>getComputedStyle(e).whiteSpace === 'nowrap')");
}

test "typing an open tab's title searches before offering to switch to it" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    const video = try w.store.add(.web, a.url("https://video.test/steve"), false);
    try w.store.db.execute("UPDATE tabs SET title='Steve Jobs interview' WHERE id=?", &.{value(video)});
    ui.native.textField(w.input).setText("steve jobs");
    try w.search();
    try std.testing.expectEqualStrings("Search for “steve jobs”", o.text(w.results.items[0].title));
    try std.testing.expectEqualStrings("Search Web", w.palette_actions.?.primary_label.text());
    try std.testing.expect(eqText(w.results.items[1].action, "tab") and eq(w.results.items[1].tab, video));
}
extern "c" fn setenv([*:0]const u8, [*:0]const u8, c_int) c_int;
extern "c" fn unsetenv([*:0]const u8) c_int;
test "agent search asks the chosen agent in a chat tab and streams its answer" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const profile = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ profile, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ profile, @as(Id, null) });
    // A stand-in for `codex app-server`, selected the way an install is overridden.
    const fake = send(send(files, "currentDirectoryPath", Id, .{}), "stringByAppendingPathComponent:", Id, .{str("test/fixtures/fake-codex-app-server.py")});
    try std.testing.expectEqual(@as(c_int, 0), setenv("BRODER_CODEX_PATH", send(fake, "UTF8String", [*:0]const u8, .{}), 1));
    defer _ = unsetenv("BRODER_CODEX_PATH");
    // Nothing below may reach a real Codex install and the developer's account.
    try std.testing.expectEqualStrings(o.text(fake), o.text(agent.locate(.codex)));
    try std.testing.expect(agent.installed(.codex) and !agent.ready(.codex));
    // The agent's process is kept for half an hour after its last use; here, for a moment.
    try std.testing.expectEqual(@as(c_int, 0), setenv("BRODER_AGENT_IDLE", "0.2", 1));
    defer _ = unsetenv("BRODER_AGENT_IDLE");
    agent.start(database.?, send(profile, "path", Id, .{}));
    defer agent.stop();
    try std.testing.expect(agent.ready(.codex));
    try std.testing.expectEqual(@as(usize, 0), agent.processes());

    const w = try makeWindow(null, null);
    const question = "why is the sky blue";
    // Searches use the search engine until an agent is chosen, and always in private windows.
    ui.native.textField(w.input).setText(question);
    try w.search();
    try std.testing.expectEqualStrings("Search for “why is the sky blue”", o.text(w.results.items[0].title));
    try database.?.setSetting("search.provider", "codex");
    const private = try makeWindowMode(null, null, true, .private, null);
    ui.native.textField(private.input).setText(question);
    try private.search();
    try std.testing.expectEqualStrings("Search for “why is the sky blue”", o.text(private.results.items[0].title));
    // A command that matches comes first, with the question below it: nothing is started for that.
    ui.native.textField(w.input).setText("settings");
    try w.search();
    try std.testing.expect(!eqText(w.results.items[0].action, "ask"));
    var offered = false;
    for (w.results.items) |row| offered = offered or eqText(row.action, "ask");
    try std.testing.expect(offered);
    for (0..40) |_| pump();
    try std.testing.expectEqual(@as(usize, 0), agent.processes());
    ui.native.textField(w.input).setText(question);
    try w.search();
    try std.testing.expectEqualStrings("Ask “why is the sky blue”", o.text(w.results.items[0].title));
    try std.testing.expectEqualStrings("Codex", o.text(w.results.items[0].subtitle));
    try std.testing.expectEqualStrings("Ask Agent", w.palette_actions.?.primary_label.text());
    try std.testing.expect(!send(ui.native.id(w.palette_actions.?.background), "isHidden", bool, .{}));
    // With the question first, the agent starts while it is still being typed.
    const warm_deadline = model.now() + 10;
    while (agent.processes() == 0 and model.now() < warm_deadline) pump();
    try std.testing.expectEqual(@as(usize, 1), agent.processes());
    // Addresses still navigate; only what would have been searched is asked.
    ui.native.textField(w.input).setText("example.com");
    try w.search();
    try std.testing.expectEqualStrings("Go to example.com", o.text(w.results.items[0].title));
    ui.native.textField(w.input).setText(question);
    try w.search();

    try w.activateResult(0);
    const tab = w.selected().?;
    try std.testing.expect(agent.owns(a.url(o.text(tab.url))));
    try std.testing.expect(std.mem.indexOf(u8, o.text(tab.url), "/codex/threads/") != null);
    const minted = o.retain(tab.url);
    defer o.release(minted);
    const settled = "!document.getElementById('send').classList.contains('stop') && document.getElementById('thread').getAttribute('aria-busy') === 'false'";
    var buffer: [1024]u8 = undefined;
    errdefer if (testJavaScript(tab.web, "`${location.href} ${document.readyState} ${document.title}\n${document.body?.innerText}`")) |page| {
        std.debug.print("agent chat page: {s}\n", .{o.text(page)});
        o.release(page);
    } else |_| {};
    // The answer streams into the page as Markdown, after the agent's search.
    try testWaitScript(tab.web, "document.querySelector('.user .bubble')?.textContent === 'why is the sky blue'");
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelector('.assistant')?.textContent === 'Echo: why is the sky blue'", .{settled}));
    try testWaitScript(tab.web, "document.querySelector('.assistant strong')?.textContent === 'Echo:' && document.querySelector('.activity .label').textContent === 'Searched the web' && document.title === 'why is the sky blue'");
    // The selected chat tab shows its question, not its loopback address.
    const titled = model.now() + 5;
    while (!std.mem.eql(u8, tab.cell.?.contents.title.text(), "why is the sky blue") and model.now() < titled) pump();
    try std.testing.expectEqualStrings("why is the sky blue", tab.cell.?.contents.title.text());
    // The picker shows ChatGPT's Instant; its slider picks the effort for later turns.
    try testWaitScript(tab.web, "!document.getElementById('model').hidden && document.getElementById('model').innerText.replace(/\\s+/g, ' ').trim() === 'GPT-6 Sol Low'");
    o.release(try testJavaScript(tab.web, "document.getElementById('model').click(); true"));
    try testWaitScript(tab.web, "document.getElementById('models').matches(':popover-open') && document.getElementById('model-select').options.length === 3 && document.getElementById('model-select').value === 'gpt-6-sol' && document.getElementById('effort').max === '3'");
    o.release(try testJavaScript(tab.web, "const range = document.getElementById('effort'); range.value = '1'; range.dispatchEvent(new Event('input')); range.dispatchEvent(new Event('change')); true"));
    // While the picker is open only its own labels show the choice: the button just says "Effort".
    try testWaitScript(tab.web, "document.getElementById('effort-value').value === 'Medium' && document.getElementById('model').innerText.replace(/\\s+/g, ' ').trim() === 'Effort'");
    try testWaitScript(tab.web, "(pick => pick.lastElementChild.id === 'effort-value' && pick.querySelectorAll('svg').length === 1 && pick.querySelector('select + svg') !== null && pick.getBoundingClientRect().right - pick.lastElementChild.getBoundingClientRect().right < 1)(document.querySelector('.models .pick'))");
    o.release(try testJavaScript(tab.web, "document.getElementById('models').hidePopover(); true"));
    try testWaitScript(tab.web, "document.getElementById('model').innerText.replace(/\\s+/g, ' ').trim() === 'GPT-6 Sol Medium'");
    // Chats are not browsing history.
    try std.testing.expectEqual(@as(i64, 0), try w.store.db.scalar("SELECT count(*) FROM visits", &.{}));
    try std.testing.expect(tab.visit == null);

    // A follow-up typed into the page continues the same conversation. Its answer's
    // image cannot load, so it becomes a link to the image.
    o.release(try testJavaScript(tab.web, "const input = document.getElementById('input'); input.value = 'a picture at sunset'; input.dispatchEvent(new Event('input')); document.getElementById('composer').requestSubmit(); true"));
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelectorAll('.user').length === 2 && [...document.querySelectorAll('.assistant')].at(-1).textContent === 'Echo: a picture at sunset Broken' && document.getElementById('input').value === ''", .{settled}));
    try testWaitScript(tab.web, "(() => { const answer = [...document.querySelectorAll('.assistant')].at(-1); const link = answer.querySelector('a'); return !answer.querySelector('img, .image') && link?.textContent === 'Broken' && link.href === 'https://127.0.0.1:9/missing.png' && link.target === '_blank'; })()");
    // Both answers came from one agent process. Left alone it stops, and the next message
    // starts another, which resumes the conversation.
    try std.testing.expectEqual(@as(usize, 1), agent.processes());
    const idle_deadline = model.now() + 20;
    while (agent.processes() > 0 and model.now() < idle_deadline) pump();
    try std.testing.expectEqual(@as(usize, 0), agent.processes());
    // A running answer can be stopped from the page.
    o.release(try testJavaScript(tab.web, "input.value = 'a slow one'; input.dispatchEvent(new Event('input')); document.getElementById('composer').requestSubmit(); true"));
    try testWaitScript(tab.web, "document.getElementById('send').classList.contains('stop') && [...document.querySelectorAll('.assistant')].at(-1).textContent.includes('tick')");
    o.release(try testJavaScript(tab.web, "document.getElementById('composer').requestSubmit(); true"));
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelectorAll('.user').length === 3", .{settled}));

    // Reloading shows the same conversation without asking again.
    o.release(try testJavaScript(tab.web, "window.beforeReload = true"));
    try perform(w, .reload);
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "window.beforeReload === undefined && {s} && document.querySelectorAll('.user').length === 3 && document.querySelectorAll('.assistant').length === 3 && document.querySelector('.assistant strong')?.textContent === 'Echo:'", .{settled}));
    // The page cannot mint chats or reach other routes, and other origins are refused.
    o.release(try testJavaScript(tab.web, "window.probe = null; Promise.all(['/api/chats', '/api/chats/00000000-0000-4000-8000-000000000000/messages', '/server/main.js', '/ui/chat.js'].map(path => fetch(path, path.startsWith('/api/') ? {method: 'POST', body: '{}'} : {}).then(response => response.status, error => String(error)))).then(all => window.probe = all.join()); true"));
    try testWaitScript(tab.web, "window.probe !== null");
    const probe = try testJavaScript(tab.web, "window.probe");
    defer o.release(probe);
    try std.testing.expectEqualStrings("404,404,404,200", o.text(probe));

    // The chat's address is by now its saved thread, which a restarted server reads back.
    try std.testing.expect(!eq(tab.url, minted) and agent.owns(a.url(o.text(tab.url))));
    const address = o.retain(tab.url);
    defer o.release(address);
    agent.stop();
    agent.start(database.?, send(profile, "path", Id, .{}));
    try std.testing.expect(agent.owns(a.url(o.text(address))));
    o.release(try testJavaScript(tab.web, "window.beforeReload = true"));
    try perform(w, .reload);
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "window.beforeReload === undefined && {s} && document.querySelectorAll('.user').length === 3 && document.querySelectorAll('.assistant').length === 3 && document.querySelector('.user .bubble').textContent === 'why is the sky blue' && document.getElementById('notice').hidden && !document.getElementById('input').disabled", .{settled}));
    try std.testing.expectEqualStrings(o.text(address), o.text(tab.url));
    // The conversation continues where it left off.
    o.release(try testJavaScript(tab.web, "input.value = 'after a restart'; input.dispatchEvent(new Event('input')); document.getElementById('composer').requestSubmit(); true"));
    try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelectorAll('.user').length === 4 && [...document.querySelectorAll('.assistant')].at(-1).textContent === 'Echo: after a restart'", .{settled}));

    // A second question opens its own chat, in a background tab with ⌘↵.
    try perform(w, .palette);
    ui.native.textField(w.input).setText("another question");
    try w.search();
    try w.activateResult(command);
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    const other = w.tabs.items[1];
    try std.testing.expect(other != tab and agent.owns(a.url(o.text(other.url))) and !eq(other.url, address));
    try testWaitScript(other.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelector('.assistant')?.textContent === 'Echo: another question'", .{settled}));
    // An address that names no saved conversation says so: the first one did not outlive the restart.
    send(other.web, "loadRequest:", void, .{send(o.cls("NSURLRequest"), "requestWithURL:", Id, .{a.url(o.text(minted))})});
    try testWaitScript(other.web, "document.getElementById('notice')?.textContent === 'This conversation has ended.' && document.getElementById('input').disabled && document.querySelectorAll('.user').length === 0");
    // Closing a tab ends its chat: the answer nobody is reading is stopped rather than
    // finished, and the conversation it leaves behind still reopens.
    try perform(w, .palette);
    ui.native.textField(w.input).setText("a slow one, left unread");
    try w.search();
    try w.activateResult(command);
    try std.testing.expectEqual(@as(usize, 3), w.tabs.items.len);
    const unread = w.tabs.items[2];
    const provisional = o.retain(unread.url);
    defer o.release(provisional);
    try testWaitScript(unread.web, "document.getElementById('send').classList.contains('stop') && [...document.querySelectorAll('.assistant')].at(-1)?.textContent.includes('tick')");
    const renamed = model.now() + 10;
    while (eq(unread.url, provisional) and model.now() < renamed) pump();
    try std.testing.expect(!eq(unread.url, provisional));
    const unread_address = o.retain(unread.url);
    defer o.release(unread_address);
    try w.store.close(unread.id);
    try w.sync();
    try std.testing.expectEqual(@as(usize, 2), w.tabs.items.len);
    const record = send(send(send(profile, "path", Id, .{}), "stringByAppendingPathComponent:", Id, .{str("Agent/workspace/fake-codex-threads")}), "stringByAppendingPathComponent:", Id, .{send(send(a.url(o.text(unread_address)), "lastPathComponent", Id, .{}), "stringByAppendingPathExtension:", Id, .{str("json")})});
    const stopped = model.now() + 15;
    var interrupted = false;
    while (!interrupted and model.now() < stopped) {
        pump();
        const saved = send(o.cls("NSString"), "stringWithContentsOfFile:encoding:error:", Id, .{ record, @as(usize, 4), @as(Id, null) });
        interrupted = saved != null and send(saved, "containsString:", bool, .{str("\"interrupted\"")});
    }
    try std.testing.expect(interrupted);
    send(other.web, "loadRequest:", void, .{send(o.cls("NSURLRequest"), "requestWithURL:", Id, .{a.url(o.text(unread_address))})});
    try testWaitScript(other.web, try std.fmt.bufPrint(&buffer, "{s} && document.getElementById('notice').hidden && document.querySelector('.user .bubble')?.textContent === 'a slow one, left unread' && /^(tick ?)+$/.test([...document.querySelectorAll('.assistant')].at(-1)?.textContent ?? '')", .{settled}));
    try std.testing.expect(broder_test_desktop_isolated());

    // -Dsnapshot=<path> saves the palette row and the chat page, light and dark.
    if (getenv("BRODER_SNAPSHOT")) |path| {
        send(w.native, "setContentSize:", void, .{o.Size{ .width = 1180, .height = 800 }});
        w.layout();
        try perform(w, .palette);
        ui.native.textField(w.input).setText("how do I read a file in zig (showcase)");
        try w.search();
        try snapshot(w, try std.fmt.bufPrint(&buffer, "{s}.agent-palette.png", .{std.mem.span(path)}));
        try w.activateResult(0);
        try testWaitScript(tab.web, try std.fmt.bufPrint(&buffer, "{s} && document.querySelector('.assistant table') !== null", .{settled}));
        // A hidden window draws no frames, so entry transitions would never finish.
        o.release(try testJavaScript(tab.web, "document.styleSheets[0].insertRule('* { transition: none !important; }', document.styleSheets[0].cssRules.length); true"));
        for ([_][2][]const u8{ .{ "NSAppearanceNameAqua", "light" }, .{ "NSAppearanceNameDarkAqua", "dark" } }) |look_| {
            send(w.native, "setAppearance:", void, .{send(o.cls("NSAppearance"), "appearanceNamed:", Id, .{str(look_[0])})});
            try testWaitScript(tab.web, if (std.mem.eql(u8, look_[1], "dark")) "matchMedia('(prefers-color-scheme: dark)').matches" else "!matchMedia('(prefers-color-scheme: dark)').matches");
            for ([_][2][]const u8{ .{ "0", "top" }, .{ "end", "bottom" } }) |position| {
                o.release(try testJavaScript(tab.web, try std.fmt.bufPrint(&buffer, "document.getElementById('scroller').scrollTop = {s}; true", .{if (std.mem.eql(u8, position[1], "top")) "0" else "document.getElementById('scroller').scrollHeight"})));
                for (0..20) |_| pump();
                try std.testing.expect(broder_test_web_png(tab.web, str(try std.fmt.bufPrint(&buffer, "{s}.agent-chat-{s}-{s}.png", .{ std.mem.span(path), look_[1], position[1] }))));
            }
        }
        // The model picker, open.
        o.release(try testJavaScript(tab.web, "document.getElementById('model').click(); true"));
        try testWaitScript(tab.web, "document.getElementById('models').matches(':popover-open')");
        for (0..20) |_| pump();
        try std.testing.expect(broder_test_web_png(tab.web, str(try std.fmt.bufPrint(&buffer, "{s}.agent-chat-picker.png", .{std.mem.span(path)}))));
        o.release(try testJavaScript(tab.web, "document.getElementById('models').hidePopover(); true"));
        // Mid-answer: the stop button, the streaming dot and work in progress.
        o.release(try testJavaScript(tab.web, "document.getElementById('input').value = 'a slow one'; document.getElementById('input').dispatchEvent(new Event('input')); document.getElementById('composer').requestSubmit(); true"));
        try testWaitScript(tab.web, "document.getElementById('send').classList.contains('stop') && [...document.querySelectorAll('.assistant')].at(-1).textContent.includes('tick tick')");
        try std.testing.expect(broder_test_web_png(tab.web, str(try std.fmt.bufPrint(&buffer, "{s}.agent-chat-streaming.png", .{std.mem.span(path)}))));
        o.release(try testJavaScript(tab.web, "document.getElementById('composer').requestSubmit(); true"));
        try testWaitScript(tab.web, settled);
    }
}
extern "c" fn broder_test_web_png(Id, Id) bool;
// Opt-in with -Dagent-live=true: the same path against the installed Codex CLI,
// using the developer's own login and quota. Never part of a normal run.
test "agent search live asks the installed agent a real question" {
    if (getenv("BRODER_AGENT_LIVE") == null) return;
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = send(o.cls("NSFileManager"), "defaultManager", Id, .{});
    const profile = send(send(files, "temporaryDirectory", Id, .{}), "URLByAppendingPathComponent:", Id, .{model.uuid()});
    try std.testing.expect(send(files, "createDirectoryAtURL:withIntermediateDirectories:attributes:error:", bool, .{ profile, true, @as(Id, null), @as(Id, null) }));
    defer _ = send(files, "removeItemAtURL:error:", bool, .{ profile, @as(Id, null) });
    agent.start(database.?, send(profile, "path", Id, .{}));
    defer agent.stop();
    try std.testing.expect(agent.ready(.codex));
    try database.?.setSetting("search.provider", "codex");
    const w = try makeWindow(null, null);
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 1180, .height = 800 }});
    w.layout();
    ui.native.textField(w.input).setText("What is the capital of France? Answer in one short sentence.");
    try w.search();
    try std.testing.expectEqualStrings("Codex", o.text(w.results.items[0].subtitle));
    try w.activateResult(0);
    const tab = w.selected().?;
    const deadline = model.now() + 120;
    var finished = false;
    while (!finished and model.now() < deadline) {
        const state = testJavaScript(tab.web, "document.getElementById('thread').getAttribute('aria-busy') === 'false' && document.querySelectorAll('.assistant, .error').length > 0") catch null;
        defer o.release(state);
        finished = state != null and send(state, "boolValue", bool, .{});
        pump();
    }
    const transcript = try testJavaScript(tab.web, "[...document.querySelectorAll('.row:not(.pending)')].filter(row => !row.hidden).map(row => `${row.classList[1]}: ${row.textContent.trim()}`).join('\\n')");
    defer o.release(transcript);
    std.debug.print("AGENT_LIVE transcript\n{s}\n", .{o.text(transcript)});
    try std.testing.expect(finished);
    try testWaitScript(tab.web, "document.querySelector('.error') === null && /Paris/.test([...document.querySelectorAll('.assistant')].at(-1).textContent)");
    if (getenv("BRODER_SNAPSHOT")) |path| {
        var buffer: [1024]u8 = undefined;
        o.release(try testJavaScript(tab.web, "document.styleSheets[0].insertRule('* { transition: none !important; }', document.styleSheets[0].cssRules.length); true"));
        for (0..20) |_| pump();
        try std.testing.expect(broder_test_web_png(tab.web, str(try std.fmt.bufPrint(&buffer, "{s}.agent-live.png", .{std.mem.span(path)}))));
    }
}
test "vertical tabs header shares the selected tab menu and palette switches both orientations" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    try std.testing.expect(w.verticalHeaderMenu(.{ .x = 100, .y = 20 }) == null);
    ui.native.textField(w.input).setText("Switch to Vertical Tabs");
    try w.search();
    var found = false;
    for (w.results.items, 0..) |result, i| if (eqText(result.action, "toggleTabOrientation")) {
        try std.testing.expectEqualStrings("Switch to Vertical Tabs", o.text(result.title));
        w.selection = i;
        found = true;
        break;
    };
    try std.testing.expect(found);
    try w.activateResult(0);
    try std.testing.expect(w.vertical_tabs);
    try std.testing.expectEqualStrings("1", o.text(try w.store.db.setting("tabs.vertical")));
    const tab_menu = send(ui.native.id(w.selected().?.cell.?.button), "menu", Id, .{});
    try std.testing.expectEqual(tab_menu, w.verticalHeaderMenu(.{ .x = 100, .y = 20 }));
    try std.testing.expect(w.verticalHeaderMenu(.{ .x = 300, .y = 20 }) == null);
    try std.testing.expect(w.verticalHeaderMenu(.{ .x = 100, .y = content_top + 15 }) == null);

    const other = try makeWindow(null, null);
    const target_id = o.retain(try other.store.add(.web, null, true));
    defer o.release(target_id);
    try other.sync();
    const header_menu = other.verticalHeaderMenu(.{ .x = 100, .y = 20 });
    const close = o.retain(send(header_menu, "itemWithTitle:", Id, .{str("Close Tab")}));
    defer o.release(close);
    _ = try other.store.add(.web, null, true);
    try other.store.dropTab(target_id, 0);
    try other.sync();
    try std.testing.expect(header_menu != other.verticalHeaderMenu(.{ .x = 100, .y = 20 }));
    closeItem(delegate, o.sel("closeTabItem:"), close);
    try std.testing.expectEqual(@as(usize, 2), other.tabs.items.len);
    try std.testing.expectEqual(@as(usize, 1), w.tabs.items.len);
    try std.testing.expect(tabForDrag(target_id) == null);

    ui.native.textField(w.input).setText("horizontal");
    try w.search();
    found = false;
    for (w.results.items, 0..) |result, i| if (eqText(result.action, "toggleTabOrientation")) {
        try std.testing.expectEqualStrings("Switch to Horizontal Tabs", o.text(result.title));
        w.selection = i;
        found = true;
        break;
    };
    try std.testing.expect(found);
    try w.activateResult(0);
    try std.testing.expect(!w.vertical_tabs and !other.vertical_tabs);
    try std.testing.expect(w.verticalHeaderMenu(.{ .x = 100, .y = 20 }) == null);
    try std.testing.expectEqualStrings("0", o.text(try w.store.db.setting("tabs.vertical")));
    ui.native.textField(w.input).setText("horizontal");
    try w.search();
    for (w.results.items) |result| try std.testing.expect(!eqText(result.action, "toggleTabOrientation"));
    ui.native.textField(w.input).setText("vertical");
    try w.search();
    found = false;
    for (w.results.items) |result| if (eqText(result.action, "toggleTabOrientation")) {
        try std.testing.expectEqualStrings("Switch to Vertical Tabs", o.text(result.title));
        found = true;
    };
    try std.testing.expect(found);
    try std.testing.expect(broder_test_desktop_isolated());
}

test "vertical tabs menu toggles layout scrolling drag axis and isolated preferences" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    defer finishTestApplication();
    extension_manager = broder_extensions_create(files.directory, send(o.cls("WKWebsiteDataStore"), "nonPersistentDataStore", Id, .{}), extensionsChanged, extensionNavigate);
    try std.testing.expect(extension_manager != null);
    const w = try makeWindow(null, null);
    const tab = w.selected().?;
    w.ensureWebView(tab);
    w.dismissPalette();
    const web = tab.web;
    const cell = ui.native.id(tab.cell.?.root);
    const original_content = v(w.content).frame();
    const original_toolbar = v(w.extension_toolbar).frame();
    const menu = send(ui.native.id(tab.cell.?.button), "menu", Id, .{});
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), menu);
    const toggle = send(menu, "itemWithTitle:", Id, .{str("Vertical Tabs")});
    const extensions_item = send(menu, "itemWithTitle:", Id, .{str("Extensions")});
    try std.testing.expect(toggle != null and extensions_item != null);
    try std.testing.expectEqual(send(menu, "indexOfItem:", isize, .{extensions_item}) + 1, send(menu, "indexOfItem:", isize, .{toggle}));
    try std.testing.expectEqual(@as(isize, 0), send(toggle, "state", isize, .{}));
    const background_menu = send(w.strip_doc, "menu", Id, .{});
    try std.testing.expectEqual(@as(usize, 2), send(background_menu, "numberOfItems", usize, .{}));

    const other = try makeWindow(null, null);
    const initial_private = try makeWindowMode(null, null, true, .private, null);
    // A menu acts on its owning window even when a different window is active.
    send(menu, "performActionForItemAtIndex:", void, .{send(menu, "indexOfItem:", isize, .{toggle})});
    try std.testing.expect(w.vertical_tabs and other.vertical_tabs);
    try std.testing.expect(!initial_private.vertical_tabs);
    const initial_private_child = try initial_private.childWindow(null, true);
    try std.testing.expect(!initial_private_child.vertical_tabs);
    try std.testing.expectEqualStrings("1", o.text(try database.?.setting("tabs.vertical")));
    try std.testing.expect(w.selected() == tab and tab.web == web);
    try std.testing.expectEqual(cell, ui.native.id(tab.cell.?.root));
    try std.testing.expectEqual(@as(f64, tab_strip.sidebar_width), v(w.strip).frame().size.width);
    try std.testing.expect(send(w.strip, "clipsToBounds", bool, .{}));
    try std.testing.expect(v(w.content).frame().origin.x >= v(w.strip).frame().origin.x + v(w.strip).frame().size.width);
    try std.testing.expectEqual(content_inset, v(w.content).frame().origin.y);
    try std.testing.expectEqual(original_content.size.height + content_top - content_inset, v(w.content).frame().size.height);
    const toolbar_frame = v(w.extension_toolbar).frame();
    const last_control = send(w.native, "standardWindowButton:", Id, .{@as(usize, 2)});
    const control_frame = send(w.root, "convertRect:fromView:", o.Rect, .{ send(last_control, "frame", o.Rect, .{}), send(last_control, "superview", Id, .{}) });
    try std.testing.expect(toolbar_frame.origin.x >= control_frame.origin.x + control_frame.size.width);
    try std.testing.expect(toolbar_frame.origin.x + toolbar_frame.size.width <= v(w.strip).frame().origin.x + v(w.strip).frame().size.width);
    try std.testing.expectEqual(@as(f64, 0), toolbar_frame.origin.y);
    try std.testing.expectEqual(native_ui.bounds(w.content), v(web).frame());
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), background_menu);
    const background_toggle = send(background_menu, "itemWithTitle:", Id, .{str("Vertical Tabs")});
    try std.testing.expectEqual(@as(isize, 1), send(background_toggle, "state", isize, .{}));
    const later = try makeWindow(null, null);
    try std.testing.expect(later.vertical_tabs);

    for (0..30) |_| _ = try w.store.add(.web, null, true);
    try w.sync();
    try std.testing.expect(native_ui.bounds(w.strip_doc).size.height > native_ui.bounds(w.strip).size.height);
    try std.testing.expect(send(w.strip_scroll, "hasVerticalScroller", bool, .{}));
    const visible = send(w.strip_doc, "visibleRect", o.Rect, .{});
    try std.testing.expect(visible.origin.y > 0);
    const selected_frame = w.selected().?.cell.?.root.frame();
    try std.testing.expect(selected_frame.origin.y >= visible.origin.y);
    try std.testing.expect(selected_frame.origin.y + selected_frame.size.height <= visible.origin.y + visible.size.height);
    for (w.tabs.items, 0..) |item, i| {
        const frame = item.cell.?.root.frame();
        try std.testing.expectEqual(@as(f64, tab_strip.inset), frame.origin.x);
        try std.testing.expectEqual(@as(f64, 5) + @as(f64, @floatFromInt(i)) * 35, frame.origin.y);
        try std.testing.expectEqual(@as(f64, 30), frame.size.height);
        try std.testing.expect(!send(ui.native.id(item.cell.?.contents.title), "isHidden", bool, .{}));
    }
    // New Tab stays reachable at the end of the scrollable document.
    _ = send(w.strip_doc, "scrollRectToVisible:", bool, .{w.new_tab_button.?.view().frame()});
    const plus_icon = w.new_tab_icon.?.view().frame();
    const favicon_slot = tab.cell.?.contents.glyph.frame();
    try std.testing.expectEqual(favicon_slot.origin.x + favicon_slot.size.width / 2, plus_icon.origin.x + plus_icon.size.width / 2);
    try std.testing.expectEqual(tab.cell.?.contents.title.view().frame().origin.x, w.new_tab_title.?.view().frame().origin.x);
    try std.testing.expectEqual(native_ui.bounds(ui.native.id(tab.cell.?.root)).size, v(w.new_tab_hover).frame().size);
    if (getenv("BRODER_SNAPSHOT")) |path| {
        var filename: [4096]u8 = undefined;
        try snapshot(w, try std.fmt.bufPrint(&filename, "{s}.new-tab.png", .{std.mem.span(path)}));
        send(ui.native.id(w.new_tab_button.?), "mouseEntered:", void, .{@as(Id, null)});
        try snapshot(w, try std.fmt.bufPrint(&filename, "{s}.new-tab-hover.png", .{std.mem.span(path)}));
        send(ui.native.id(w.new_tab_button.?), "mouseExited:", void, .{@as(Id, null)});
    }
    try testClick(ui.native.id(w.new_tab_button.?));
    try std.testing.expectEqual(@as(usize, 32), w.tabs.items.len);
    try std.testing.expect(w.palette_embedded and w.input != null);
    const palette_frame = send(w.root, "convertRect:fromView:", o.Rect, .{ native_ui.bounds(w.surface), w.surface });
    try std.testing.expect(palette_frame.origin.x >= v(w.content).frame().origin.x);
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 680, .height = 480 }});
    w.layout();
    try std.testing.expect(v(w.content).frame().size.width >= 400);
    try std.testing.expect(native_ui.bounds(w.surface).size.width <= native_ui.bounds(w.content).size.width - 48);
    const resized_visible = send(w.strip_doc, "visibleRect", o.Rect, .{});
    const resized_selected = w.selected().?.cell.?.root.frame();
    try std.testing.expect(resized_selected.origin.y >= resized_visible.origin.y);
    try std.testing.expect(resized_selected.origin.y + resized_selected.size.height <= resized_visible.origin.y + resized_visible.size.height);
    if (getenv("BRODER_SNAPSHOT")) |path| try snapshot(w, std.mem.span(path));
    send(w.native, "setContentSize:", void, .{o.Size{ .width = 1180, .height = 800 }});
    w.layout();

    try w.store.select(tab.id);
    try w.sync();
    // Native drag coordinates must use y, including after scrolling the list.
    const drag = broder_test_drag_create(w.strip_doc, ui.native.id(tab.cell.?.button), null, 10);
    defer broder_test_drag_dispose(drag);
    broder_test_drag_location(drag, w.strip_doc, 10, w.tabLayout().x(2) + 1);
    try std.testing.expectEqual(@as(usize, 16), send(w.strip_doc, "draggingUpdated:", usize, .{drag}));
    try std.testing.expectEqual(@as(usize, 3), w.tab_drop_slot);
    try std.testing.expect(broder_tab_drag_drop(w.strip_doc, tab.id, null));
    try std.testing.expect(w.tabs.items[2] == tab and tab.web == web);
    broder_tab_drag_hover(w.strip_doc, null, w.tabLayout().x(1));
    const indicator = send(send(w.strip_doc, "insertion", Id, .{}), "frame", o.Rect, .{});
    try std.testing.expectEqual(@as(f64, 3), indicator.size.height);
    try std.testing.expect(indicator.size.width > indicator.size.height);
    broder_tab_drag_exit(w.strip_doc);
    // Moving a live page between vertical strips preserves its WebView.
    try std.testing.expect(broder_tab_drag_accept(other.strip_doc, w.strip_doc, tab.id));
    broder_tab_drag_hover(other.strip_doc, tab.id, other.tabLayout().x(0));
    try std.testing.expect(broder_tab_drag_drop(other.strip_doc, tab.id, null));
    try std.testing.expect(other.selected() == tab and tab.web == web);
    broder_tab_drag_hover(w.strip_doc, tab.id, w.tabLayout().x(2));
    try std.testing.expect(broder_tab_drag_drop(w.strip_doc, tab.id, null));
    try std.testing.expect(w.selected() == tab and tab.web == web);

    const private = try makeWindowMode(null, null, true, .private, null);
    try std.testing.expect(private.vertical_tabs);
    const private_menu = send(private.strip_doc, "menu", Id, .{});
    const private_toggle = o.retain(send(private_menu, "itemWithTitle:", Id, .{str("Vertical Tabs")}));
    defer o.release(private_toggle);
    toggleVerticalTabs(delegate, o.sel("toggleVerticalTabs:"), private_toggle);
    try std.testing.expect(!private.vertical_tabs and w.vertical_tabs);
    try std.testing.expectEqualStrings("1", o.text(try database.?.setting("tabs.vertical")));
    const private_child = try private.childWindow(null, true);
    try std.testing.expect(!private_child.vertical_tabs);
    toggleVerticalTabs(delegate, o.sel("toggleVerticalTabs:"), background_toggle);
    try std.testing.expect(!w.vertical_tabs and !other.vertical_tabs and !later.vertical_tabs);
    try std.testing.expectEqual(original_content, v(w.content).frame());
    try std.testing.expectEqual(original_toolbar, v(w.extension_toolbar).frame());
    try std.testing.expectEqual(@as(f64, 0), send(w.strip_doc, "visibleRect", o.Rect, .{}).origin.y);
    try std.testing.expect(!send(w.strip_scroll, "hasVerticalScroller", bool, .{}));
    try expectFittingTabs(w);
    closeWindow(private_child);
    closeWindow(private);
    closeWindow(initial_private_child);
    closeWindow(initial_private);
    try std.testing.expect(!validateMenuItem(delegate, o.sel("validateMenuItem:"), private_toggle));
    try std.testing.expect(broder_test_desktop_isolated());
}

test "browser menus track live tab identities titles and windows" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, null);
    for (0..11) |i| {
        var buffer: [80]u8 = undefined;
        const title = try std.fmt.bufPrint(&buffer, "Page {d} — Café", .{i});
        const id = try w.store.add(.web, null, true);
        try w.store.db.execute("UPDATE tabs SET title=? WHERE id=?", &.{ .{ .text = title }, value(id) });
    }
    try w.sync();
    const main = send(application, "mainMenu", Id, .{});
    const tabs = send(send(main, "itemWithTitle:", Id, .{str("Tabs")}), "submenu", Id, .{});
    const window_menu = send(send(main, "itemWithTitle:", Id, .{str("Window")}), "submenu", Id, .{});
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), tabs);
    try std.testing.expectEqual(w.tabs.items.len + 3, send(tabs, "numberOfItems", usize, .{}));
    const selected = w.selected().?;
    const last = send(tabs, "itemAtIndex:", Id, .{w.tabs.items.len + 2});
    try std.testing.expectEqualStrings("Page 10 — Café", o.text(send(last, "title", Id, .{})));
    try std.testing.expectEqualStrings("9", o.text(send(last, "keyEquivalent", Id, .{})));
    try std.testing.expectEqual(@as(isize, 1), send(last, "state", isize, .{}));
    const first = o.retain(send(tabs, "itemAtIndex:", Id, .{@as(usize, 3)}));
    defer o.release(first);
    // A menu item addresses a tab by identity even after its index changes.
    const first_id = o.retain(send(first, "representedObject", Id, .{}));
    defer o.release(first_id);
    try w.store.db.execute("UPDATE tabs SET position=position+1 WHERE window_id=?", &.{value(w.store.window)});
    try w.store.db.execute("UPDATE tabs SET position=0 WHERE id=?", &.{value(selected.id)});
    try w.sync();
    selectMenuTab(delegate, o.sel("selectMenuTab:"), first);
    try std.testing.expect(eq(first_id, try w.store.selected()));
    try std.testing.expect(try testShortcut(w, "9", command, 25));
    try std.testing.expect(w.selected() == w.tabs.items[w.tabs.items.len - 1]);
    const other = try makeWindowMode(null, null, true, .private, null);
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), window_menu);
    try std.testing.expectEqual(@as(usize, 6), send(window_menu, "numberOfItems", usize, .{}));
    const private_item = o.retain(send(window_menu, "itemAtIndex:", Id, .{@as(usize, 5)}));
    defer o.release(private_item);
    try std.testing.expect(std.mem.indexOf(u8, o.text(send(private_item, "title", Id, .{})), "Private Browsing") != null);
    closeWindow(other);
    try std.testing.expect(!validateMenuItem(delegate, o.sel("validateMenuItem:"), private_item));
    selectMenuWindow(delegate, o.sel("selectMenuWindow:"), private_item);
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), window_menu);
    try std.testing.expectEqual(@as(usize, 5), send(window_menu, "numberOfItems", usize, .{}));
    try w.store.close(first_id);
    try w.sync();
    try std.testing.expect(!validateMenuItem(delegate, o.sel("validateMenuItem:"), first));
    const count = w.tabs.items.len;
    selectMenuTab(delegate, o.sel("selectMenuTab:"), first);
    try std.testing.expectEqual(count, w.tabs.items.len);
    menuNeedsUpdate(delegate, o.sel("menuNeedsUpdate:"), tabs);
    try std.testing.expectEqual(w.tabs.items.len + 3, send(tabs, "numberOfItems", usize, .{}));
    try std.testing.expect(broder_test_desktop_isolated());
}

test "browser menus open files through the native shortcut without retargeting windows" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    broder_test_open_panel_install(true);
    defer broder_test_open_panel_install(false);
    const w = try makeWindow(null, null);
    const other = try makeWindow(null, null);
    const count = w.tabs.items.len;
    const other_count = other.tabs.items.len;
    try std.testing.expect(try testShortcut(w, "o", command, 31));
    try std.testing.expect(broder_test_open_panel_parent() == w.native);
    try std.testing.expect(send(broder_test_open_panel(), "allowsMultipleSelection", bool, .{}));
    broder_test_open_panel_complete(files.urls, true);
    try std.testing.expectEqual(count + 2, w.tabs.items.len);
    try std.testing.expectEqual(other_count, other.tabs.items.len);
    try std.testing.expect(eq(a.url(o.text(w.selected().?.url)), send(files.urls, "objectAtIndex:", Id, .{@as(usize, 0)})));
    try std.testing.expect(try testShortcut(w, "o", command, 31));
    broder_test_open_panel_complete(files.urls, false);
    try std.testing.expectEqual(count + 2, w.tabs.items.len);
    try std.testing.expect(try testShortcut(w, "o", command, 31));
    closeWindow(w);
    broder_test_open_panel_complete(files.urls, true);
    try std.testing.expectEqual(other_count, other.tabs.items.len);
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_documents_install(Id, bool) void;
extern "c" fn broder_test_document_save_panel() Id;
extern "c" fn broder_test_document_save_complete(Id, bool) void;
extern "c" fn broder_test_document_print_window() Id;
extern "c" fn broder_test_document_print_panel() bool;

test "browser menus save a captured archive or PDF and construct a native print operation" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const files = try TestFiles.init();
    defer files.deinit();
    const w = try makeWindow(null, a.url("about:blank"));
    broder_test_activity_state(w.native, true, true);
    defer broder_test_activity_reset();
    const web = w.web();
    _ = send(web, "loadHTMLString:baseURL:", Id, .{ str("<!doctype html><title>Archive fixture</title><p>Captured original document</p>"), a.url("about:blank") });
    const deadline = model.now() + 8;
    while ((!eqText(send(web, "title", Id, .{}), "Archive fixture") or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
    try std.testing.expectEqualStrings("Archive fixture", o.text(send(web, "title", Id, .{})));
    broder_test_documents_install(web, true);
    defer broder_test_documents_install(web, false);
    try std.testing.expect(try testShortcut(w, "s", command, 1));
    while (broder_test_document_save_panel() == null and model.now() < deadline) pump();
    try std.testing.expect(broder_test_document_save_panel() != null);
    try std.testing.expectEqualStrings("Archive fixture.webarchive", o.text(send(broder_test_document_save_panel(), "nameFieldStringValue", Id, .{})));
    const destination = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("saved.webarchive")});
    // The pending Save panel belongs to its captured page, even if that page
    // changes before the user chooses a filename.
    o.release(try testJavaScript(web, "document.body.textContent='Changed after capture'; true"));
    broder_test_document_save_complete(destination, true);
    const data = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{destination});
    try std.testing.expect(data != null);
    const archive = send(o.cls("NSPropertyListSerialization"), "propertyListWithData:options:format:error:", Id, .{ data, @as(usize, 0), @as(Id, null), @as(Id, null) });
    const resource = send(archive, "objectForKey:", Id, .{str("WebMainResource")});
    const html_data = send(resource, "objectForKey:", Id, .{str("WebResourceData")});
    const html = send(send(o.cls("NSString"), "alloc", Id, .{}), "initWithData:encoding:", Id, .{ html_data, @as(usize, 4) });
    defer o.release(html);
    try std.testing.expect(std.mem.indexOf(u8, o.text(html), "Captured original document") != null);
    try std.testing.expect(std.mem.indexOf(u8, o.text(html), "Changed after capture") == null);
    try std.testing.expect(try testShortcut(w, "p", command, 35));
    const print_deadline = model.now() + 8;
    while (broder_test_document_print_window() == null and model.now() < print_deadline) pump();
    try std.testing.expect(broder_test_document_print_window() == w.native);
    try std.testing.expect(broder_test_document_print_panel());
    // Cancelling a second save does not overwrite the earlier archive.
    try std.testing.expect(try testShortcut(w, "s", command, 1));
    const cancel_deadline = model.now() + 8;
    while (broder_test_document_save_panel() == null and model.now() < cancel_deadline) pump();
    try std.testing.expect(broder_test_document_save_panel() != null);
    broder_test_document_save_complete(destination, false);
    try std.testing.expect(send(data, "isEqualToData:", bool, .{send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{destination})}));
    // A displayed PDF saves its original bytes as a PDF, not as a web archive
    // of WebKit's plugin wrapper page.
    const text_view = send(send(o.cls("NSTextView"), "alloc", Id, .{}), "initWithFrame:", Id, .{o.rect(0, 0, 200, 200)});
    defer o.release(text_view);
    send(text_view, "setString:", void, .{str("PDF fixture")});
    const pdf_data = send(text_view, "dataWithPDFInsideRect:", Id, .{o.rect(0, 0, 200, 200)});
    const pdf_url = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("Quarterly report.PDF")});
    try std.testing.expect(send(pdf_data, "writeToURL:atomically:", bool, .{ pdf_url, true }));
    _ = send(web, "loadFileURL:allowingReadAccessToURL:", Id, .{ pdf_url, files.directory });
    const pdf_deadline = model.now() + 8;
    while ((!send(web, "_isDisplayingPDF", bool, .{}) or send(web, "isLoading", bool, .{})) and model.now() < pdf_deadline) pump();
    try std.testing.expect(send(web, "_isDisplayingPDF", bool, .{}));
    try std.testing.expect(try testShortcut(w, "s", command, 1));
    while (broder_test_document_save_panel() == null and model.now() < pdf_deadline) pump();
    try std.testing.expect(broder_test_document_save_panel() != null);
    try std.testing.expectEqualStrings("Quarterly report.pdf", o.text(send(broder_test_document_save_panel(), "nameFieldStringValue", Id, .{})));
    const pdf_destination = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("saved.pdf")});
    broder_test_document_save_complete(pdf_destination, true);
    try std.testing.expect(send(pdf_data, "isEqualToData:", bool, .{send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{pdf_destination})}));
    try testUnfinishedPDFSave(w, files);
    broder_test_activity_reset();
    try std.testing.expect(broder_test_desktop_isolated());
}

extern "c" fn broder_test_document_alert() Id;

// WebKit's copy of a PDF is incomplete while it loads and empty after the load
// is stopped, so saving is refused until a complete PDF is there.
fn testUnfinishedPDFSave(w: *Window, files: TestFiles) !void {
    var port: c_int = 0;
    const server = broder_test_private_server_start(&port);
    try std.testing.expect(server != null);
    defer broder_test_private_server_stop(server);
    var buffer: [128]u8 = undefined;
    const held = o.retain(a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/held.pdf", .{port})));
    defer o.release(held);
    const page = o.retain(a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/one", .{port})));
    defer o.release(page);
    const finish = o.retain(a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/held.pdf-finish", .{port})));
    defer o.release(finish);
    const expected = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{a.url(try std.fmt.bufPrint(&buffer, "http://127.0.0.1:{d}/inline.pdf", .{port}))});
    try std.testing.expect(send(expected, "length", usize, .{}) > 100);
    const web = w.web();
    inline for (.{ "finish", "stop" }) |outcome| {
        // Leave the previous PDF first: it stays on screen while the next load
        // is pending, and the PDF saved below must be the one still loading.
        try load(w, w.selected().?, page);
        const deadline = model.now() + 8;
        while ((send(web, "_isDisplayingPDF", bool, .{}) or send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
        try std.testing.expect(!send(web, "_isDisplayingPDF", bool, .{}) and !send(web, "isLoading", bool, .{}));
        try load(w, w.selected().?, held);
        while (!(send(web, "_isDisplayingPDF", bool, .{}) and send(web, "isLoading", bool, .{})) and model.now() < deadline) pump();
        try std.testing.expect(send(web, "_isDisplayingPDF", bool, .{}) and send(web, "isLoading", bool, .{}));
        try std.testing.expect(try testShortcut(w, "s", command, 1));
        const loading = broder_test_document_alert();
        defer o.release(loading);
        try std.testing.expect(loading != null);
        try std.testing.expectEqualStrings("The PDF can't be saved while the page is loading.", o.text(loading));
        try std.testing.expect(broder_test_document_save_panel() == null);
        if (comptime std.mem.eql(u8, outcome, "stop")) send(web, "stopLoading", void, .{});
        _ = send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{finish});
        while (send(web, "isLoading", bool, .{}) and model.now() < deadline) pump();
        // A stopped PDF stays on screen, but there is nothing complete to save.
        try std.testing.expect(send(web, "_isDisplayingPDF", bool, .{}) and !send(web, "isLoading", bool, .{}));
        try std.testing.expect(try testShortcut(w, "s", command, 1));
        if (comptime std.mem.eql(u8, outcome, "finish")) {
            while (broder_test_document_save_panel() == null and model.now() < deadline) pump();
            try std.testing.expect(broder_test_document_save_panel() != null);
            try std.testing.expectEqualStrings("held.pdf", o.text(send(broder_test_document_save_panel(), "nameFieldStringValue", Id, .{})));
            const destination = send(files.directory, "URLByAppendingPathComponent:", Id, .{str("held.pdf")});
            broder_test_document_save_complete(destination, true);
            try std.testing.expect(send(expected, "isEqualToData:", bool, .{send(o.cls("NSData"), "dataWithContentsOfURL:", Id, .{destination})}));
            const message = broder_test_document_alert();
            defer o.release(message);
            try std.testing.expect(message == null);
        } else {
            var message: Id = null;
            defer o.release(message);
            while (message == null and model.now() < deadline) : (pump()) message = broder_test_document_alert();
            try std.testing.expect(message != null);
            try std.testing.expectEqualStrings("The PDF wasn't saved because it didn't finish loading.", o.text(message));
            try std.testing.expect(broder_test_document_save_panel() == null);
        }
    }
}

test "browser menus route redo and selected text into page find" {
    const pool = o.pool();
    defer o.release(pool);
    try prepareTestApplication();
    defer finishTestApplication();
    const w = try makeWindow(null, a.url("about:blank"));
    broder_test_activity_state(w.native, true, true);
    defer broder_test_activity_reset();
    const web = w.web();
    try testFilePage(web);
    w.dismissPalette();
    _ = send(w.native, "makeFirstResponder:", bool, .{web});
    o.release(try testJavaScript(web, "document.body.innerHTML='<div id=edit contenteditable=true>Original</div>'; let edit=document.querySelector('#edit'); edit.focus(); let range=document.createRange(); range.selectNodeContents(edit); let selection=getSelection(); selection.removeAllRanges(); selection.addRange(range); document.execCommand('insertText',false,'Replacement'); true"));
    try std.testing.expect(try testShortcut(w, "z", command, 6));
    const undo_deadline = model.now() + 8;
    while (model.now() < undo_deadline) {
        const text = try testJavaScript(web, "document.querySelector('#edit').textContent");
        defer o.release(text);
        if (eqText(text, "Original")) break;
        pump();
    }
    const undone = try testJavaScript(web, "document.querySelector('#edit').textContent");
    defer o.release(undone);
    try std.testing.expectEqualStrings("Original", o.text(undone));
    try std.testing.expect(try testShortcut(w, "Z", command | shift, 6));
    const redo_deadline = model.now() + 8;
    while (model.now() < redo_deadline) {
        const text = try testJavaScript(web, "document.querySelector('#edit').textContent");
        defer o.release(text);
        if (eqText(text, "Replacement")) break;
        pump();
    }
    const redone = try testJavaScript(web, "document.querySelector('#edit').textContent");
    defer o.release(redone);
    try std.testing.expectEqualStrings("Replacement", o.text(redone));
    o.release(try testJavaScript(web, "(()=>{let range=document.createRange(); range.selectNodeContents(document.querySelector('#edit')); let selection=getSelection(); selection.removeAllRanges(); selection.addRange(range); return true})()"));
    // Native selection export reads WebKit's asynchronously delivered editor
    // state. Wait for the same range state used to validate Copy in AppKit.
    const selection_deadline = model.now() + 8;
    while (send(web, "_selectionAttributes", usize, .{}) & 2 == 0 and model.now() < selection_deadline) pump();
    try std.testing.expect(send(web, "_selectionAttributes", usize, .{}) & 2 != 0);
    try std.testing.expect(try testShortcut(w, "e", command, 14));
    const find_deadline = model.now() + 8;
    while (w.find_input == null and model.now() < find_deadline) pump();
    try std.testing.expect(w.find_input != null);
    try std.testing.expectEqualStrings("Replacement", ui.native.textField(w.find_input).text());
    broder_test_activity_reset();
    try std.testing.expect(broder_test_desktop_isolated());
}
