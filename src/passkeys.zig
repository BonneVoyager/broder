//! Native WebKit/transport boundary. Protocol state and credentials never enter JS shims.
const std = @import("std");
const o = @import("objc.zig");
const cbor = @import("fido/cbor.zig");
const crypto = @import("fido/crypto.zig");
const Request = @import("fido/request.zig").Request;
const Response = @import("fido/request.zig").Response;
const Session = @import("fido/session.zig").Session;
const Id = o.Id;
const send = o.send;
const webauthn = @import("webauthn.zig");
extern "c" fn origami_passkeys_handler(Id) Id;
extern "c" fn origami_block_release(Id) void;
extern "c" fn objc_getAssociatedObject(Id, *const anyopaque) Id;
extern "c" fn objc_setAssociatedObject(Id, *const anyopaque, Id, usize) void;
var session_methods = false;
fn installSessionMethods() void {
    if (session_methods) return;
    session_methods = true;
    const class = o.cls("BRHybridSession");
    o.method(class, "finish:error:", &finishSession, "v@:@@");
    o.method(class, "dismiss", &dismissSession, "v@:");
}
pub fn available() bool {
    installSessionMethods();
    return webauthn.available();
}
pub fn register(view: Id) bool {
    installSessionMethods();
    const handler = origami_passkeys_handler(view);
    defer origami_block_release(handler);
    return webauthn.register(view, handler);
}
pub fn cancel(view: Id) void {
    const session = o.retain(objc_getAssociatedObject(view, o.cls("BRHybridSession").?));
    defer o.release(session);
    send(session, "finish:error:", void, .{ @as(Id, null), @as(Id, null) });
    webauthn.cancel(view);
}
pub fn unregister(view: Id) void {
    cancel(view);
    webauthn.unregister(view);
}
export fn origami_passkeys_begin(view: Id, operation: Id) void {
    if (view == null) {
        webauthn.finish(operation, null, webauthn.authError(true));
        return;
    }
    // Finish only the previous session, not this newly delivered operation.
    const previous = o.retain(objc_getAssociatedObject(view, o.cls("BRHybridSession").?));
    defer o.release(previous);
    send(previous, "finish:error:", void, .{ @as(Id, null), @as(Id, null) });
    const session = o.new("BRHybridSession");
    defer o.release(session);
    send(session, "setView:", void, .{view});
    send(session, "setOperation:", void, .{operation});
    objc_setAssociatedObject(view, o.cls("BRHybridSession").?, session, 1);
    send(session, "start", void, .{});
}
// Native callback selectors resolve straight to Zig; no cancellation bridge.
fn dismissSession(self: Id, _: o.Sel) callconv(.c) void {
    const alert = o.retain(send(self, "alert", Id, .{}));
    defer o.release(alert);
    send(self, "setAlert:", void, .{@as(Id, null)});
    send(self, "setQrView:", void, .{@as(Id, null)});
    const window = send(alert, "window", Id, .{});
    const parent = send(window, "sheetParent", Id, .{});
    if (parent != null) send(parent, "endSheet:returnCode:", void, .{ window, @as(isize, -1000) });
    send(window, "orderOut:", void, .{@as(Id, null)});
}
fn finishSession(self: Id, _: o.Sel, response_object: Id, message: Id) callconv(.c) void {
    if (send(self, "finished", bool, .{})) return;
    _ = o.retain(self);
    defer o.release(self);
    send(self, "setFinished:", void, .{true});
    send(send(self, "timer", Id, .{}), "invalidate", void, .{});
    send(self, "setTimer:", void, .{@as(Id, null)});
    send(self, "setVerifiedResponses:", void, .{@as(Id, null)});
    const bluetooth = send(self, "bluetooth", Id, .{});
    send(bluetooth, "stopScan", void, .{});
    send(bluetooth, "setDelegate:", void, .{@as(Id, null)});
    send(self, "setBluetooth:", void, .{@as(Id, null)});
    send(send(self, "tunnel", Id, .{}), "close", void, .{});
    send(self, "setTunnel:", void, .{@as(Id, null)});
    dismissSession(self, o.sel("dismiss"));
    if (send(self, "context", ?*Context, .{})) |ctx| {
        send(self, "setContext:", void, .{@as(?*Context, null)});
        origami_fido_destroy(ctx);
    }
    const operation = o.retain(send(self, "operation", Id, .{}));
    defer o.release(operation);
    send(self, "setOperation:", void, .{@as(Id, null)});
    const view = o.retain(send(self, "view", Id, .{}));
    defer o.release(view);
    webauthn.finish(operation, response_object, if (response_object != null) null else webauthn.authErrorMessage(message == null, message));
    if (objc_getAssociatedObject(view, o.cls("BRHybridSession").?) == self)
        objc_setAssociatedObject(view, o.cls("BRHybridSession").?, null, 1);
    const window = send(view, "window", Id, .{});
    if (message != null and send(window, "isVisible", bool, .{}) and !send(view, "isHiddenOrHasHiddenAncestor", bool, .{})) {
        const alert = o.new("NSAlert");
        defer o.release(alert);
        send(alert, "setMessageText:", void, .{o.string("Passkey Authentication Failed")});
        send(alert, "setInformativeText:", void, .{message});
        _ = send(alert, "addButtonWithTitle:", Id, .{o.string("OK")});
        send(alert, "beginSheetModalForWindow:completionHandler:", void, .{ window, @as(Id, null) });
    }
}
const Context = struct { arena: std.heap.ArenaAllocator, session: Session };
const wiping_allocator: std.mem.Allocator = .{ .ptr = undefined, .vtable = &.{
    .alloc = wipeAlloc,
    .resize = std.mem.Allocator.noResize,
    .remap = std.mem.Allocator.noRemap,
    .free = wipeFree,
} };
fn wipeAlloc(_: *anyopaque, len: usize, alignment: std.mem.Alignment, ret: usize) ?[*]u8 {
    return std.heap.c_allocator.rawAlloc(len, alignment, ret);
}
fn wipeFree(_: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret: usize) void {
    std.crypto.secureZero(u8, memory);
    std.heap.c_allocator.rawFree(memory, alignment, ret);
}

fn field(dict: Id, key: []const u8) Id {
    return send(dict, "objectForKey:", Id, .{o.string(key)});
}
fn nsdata(bytes: []const u8) Id {
    return send(o.cls("NSData"), "dataWithBytes:length:", Id, .{ bytes.ptr, bytes.len });
}
fn slice(data: Id) []const u8 {
    const len = send(data, "length", usize, .{});
    if (len == 0) return "";
    const ptr = send(data, "bytes", [*]const u8, .{});
    return ptr[0..len];
}
fn set(dict: Id, key: []const u8, value: Id) void {
    if (value != null) send(dict, "setObject:forKey:", void, .{ value, o.string(key) });
}
fn object(value: cbor.Value) Id {
    return switch (value) {
        .bytes => |v| nsdata(v),
        .text => |v| o.string(v),
        .boolean => |v| send(o.cls("NSNumber"), "numberWithBool:", Id, .{v}),
        .uint => |v| send(o.cls("NSNumber"), "numberWithUnsignedLongLong:", Id, .{v}),
        .map => |entries| blk: {
            const dict = send(o.cls("NSMutableDictionary"), "dictionary", Id, .{});
            for (entries) |entry| set(dict, entry.key.text, object(entry.value));
            break :blk dict;
        },
        else => null,
    };
}
fn response(r: Request, result: Response) Id {
    const dict = send(o.cls("NSMutableDictionary"), "dictionary", Id, .{});
    set(dict, "rpID", o.string(r.rp));
    set(dict, "clientDataJSON", nsdata(r.client_json));
    set(dict, "credentialID", nsdata(result.credential));
    set(dict, "authenticatorData", nsdata(result.auth_data));
    if (result.signature) |v| set(dict, "signature", nsdata(v));
    if (result.attestation) |v| set(dict, "attestationObject", nsdata(v));
    if (result.user) |v| set(dict, "userHandle", nsdata(v));
    if (result.name) |v| set(dict, "accountName", o.string(v));
    set(dict, "extensionResults", object(result.extensions));
    return dict;
}
fn failure(out: *Id, err: anyerror) void {
    // Fixed diagnostics only. No secrets, credential contents, QR text or raw network errors.
    out.* = o.string(switch (err) {
        error.PhoneNeedsScreenLock => "Set up a screen lock or biometrics on your phone, then try again.",
        error.NoCredentials => "Your phone has no matching passkey for this account.",
        error.CredentialExcluded => "A matching passkey already exists on your phone.",
        error.OperationDenied => "The request was declined on your phone.",
        error.PhoneTimedOut => "Your phone timed out. Try again with a new QR code.",
        error.RequestTooLarge => "This passkey request is too large for your phone.",
        error.LargeBlobUnsupported => "Your phone does not support the passkey storage requested by this website.",
        error.AlgorithmUnsupported, error.DiscoverableCredentialUnsupported, error.PhoneUnsupported => "Your phone does not support the kind of passkey this website requested.",
        else => "The phone passkey exchange failed validation. Try again with a new QR code.",
    });
}
fn create(dict: Id) !*Context {
    const ctx = try std.heap.c_allocator.create(Context);
    errdefer std.heap.c_allocator.destroy(ctx);
    ctx.arena = std.heap.ArenaAllocator.init(wiping_allocator);
    errdefer ctx.arena.deinit();
    const a = ctx.arena.allocator();
    var r = Request{
        .registration = send(field(dict, "registration"), "boolValue", bool, .{}),
        .rp = try a.dupe(u8, o.text(field(dict, "rpID"))),
        .origin = try a.dupe(u8, o.text(field(dict, "origin"))),
        .client_json = try a.dupe(u8, slice(field(dict, "clientDataJSON"))),
    };
    inline for (.{ .{ "uv", "userVerification" }, .{ "rk", "residentKey" }, .{ "attestation", "attestation" }, .{ "name", "userName" }, .{ "display_name", "displayName" } }) |pair| {
        if (field(dict, pair[1])) |v| @field(r, pair[0]) = try a.dupe(u8, o.text(v));
    }
    r.user = try a.dupe(u8, slice(field(dict, "userID")));
    const ids = field(dict, "credentialIDs");
    const count = send(ids, "count", usize, .{});
    if (count > 1024) return error.InvalidRequest;
    const credentials = try a.alloc([]const u8, count);
    for (credentials, 0..) |*id, i| id.* = try a.dupe(u8, slice(send(ids, "objectAtIndex:", Id, .{i})));
    r.credentials = credentials;
    if (field(dict, "algorithms")) |algorithms| {
        const n = send(algorithms, "count", usize, .{});
        if (n > 256) return error.InvalidRequest;
        const values = try a.alloc(i64, n);
        for (values, 0..) |*value, i| value.* = send(send(algorithms, "objectAtIndex:", Id, .{i}), "longLongValue", i64, .{});
        r.algorithms = values;
    }
    if (field(dict, "extensions")) |ext| try r.setExtensions(a, try a.dupe(u8, slice(ext)));
    try r.validate();
    ctx.session = .{ .allocator = a, .request = r, .qr = try crypto.QR.init() };
    return ctx;
}
export fn origami_fido_create(dict: Id, err: *Id) ?*Context {
    return create(dict) catch |e| {
        failure(err, e);
        return null;
    };
}
export fn origami_fido_destroy(ctx: *Context) void {
    ctx.arena.deinit();
    std.crypto.secureZero(u8, std.mem.asBytes(&ctx.session));
    std.heap.c_allocator.destroy(ctx);
}
export fn origami_fido_qr(ctx: *Context, timestamp: u64, err: *Id) Id {
    const uri = ctx.session.qr.uri(ctx.arena.allocator(), ctx.session.request.registration, timestamp) catch |e| {
        failure(err, e);
        return null;
    };
    return o.string(uri);
}
export fn origami_fido_advert(ctx: *Context, advert: Id, err: *Id) Id {
    const url = ctx.session.discover(slice(advert)) catch |e| {
        failure(err, e);
        return null;
    };
    return if (url) |v| o.string(v) else null;
}
export fn origami_fido_open(ctx: *Context, err: *Id) Id {
    return nsdata(ctx.session.opened() catch |e| {
        failure(err, e);
        return null;
    });
}
export fn origami_fido_receive(ctx: *Context, frame: Id, err: *Id) Id {
    const action = ctx.session.receive(slice(frame)) catch |e| {
        failure(err, e);
        return null;
    };
    const dict = send(o.cls("NSMutableDictionary"), "dictionary", Id, .{});
    switch (action) {
        .read => {},
        .send => |v| set(dict, "send", nsdata(v)),
        .complete => |responses| {
            const array = send(o.cls("NSMutableArray"), "array", Id, .{});
            for (responses) |v| send(array, "addObject:", void, .{response(ctx.session.request, v)});
            set(dict, "responses", array);
            const shutdown = ctx.session.shutdown() catch |e| {
                failure(err, e);
                return null;
            };
            if (shutdown) |v| set(dict, "shutdown", nsdata(v));
        },
    }
    return dict;
}
test {
    _ = @import("fido/tests.zig");
}

extern "c" fn origami_test_fido_transport() bool;
extern "c" fn origami_test_fido_native_credentials() bool;
test "FIDO Foundation WebSocket handles fragmented binary messages and rejects unsafe responses" {
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expect(origami_test_fido_transport());
}
test "FIDO native credential conversion preserves data, extensions and idempotent completion" {
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expect(origami_test_fido_native_credentials());
}
extern "c" fn origami_test_fido_webkit_routing() bool;
test "FIDO WebKit routes passive requests to the exact view and cancels native AbortSignal" {
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expect(origami_test_fido_webkit_routing());
}
extern "c" fn origami_test_fido_webkit_response() bool;
test "FIDO WebKit returns native assertion prototypes and preserves registration focus checks" {
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expect(origami_test_fido_webkit_response());
}
extern "c" fn origami_test_fido_passive_session() bool;
test "FIDO passive native sessions avoid UI, radio and network and cancel exactly once" {
    _ = available();
    const pool = o.pool();
    defer o.release(pool);
    try std.testing.expect(origami_test_fido_passive_session());
}
