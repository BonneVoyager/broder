//! Checked WebKit request interception and lifecycle, implemented directly in Zig.
//! Objective-C glue is limited to ARC objects, blocks and exception boundaries.
const std = @import("std");
const o = @import("objc.zig");
const Id = o.Id;
const send = o.send;
const Method = *opaque {};
const Ivar = *opaque {};
const IMP = *const anyopaque;
extern "c" fn class_getInstanceMethod(Id, o.Sel) ?Method;
extern "c" fn method_getTypeEncoding(Method) [*:0]const u8;
extern "c" fn method_setImplementation(Method, IMP) IMP;
extern "c" fn class_getInstanceVariable(Id, [*:0]const u8) ?Ivar;
extern "c" fn class_getInstanceSize(Id) usize;
extern "c" fn ivar_getTypeEncoding(Ivar) [*:0]const u8;
extern "c" fn ivar_getOffset(Ivar) isize;
extern "c" fn objc_getAssociatedObject(Id, *const anyopaque) Id;
extern "c" fn objc_setAssociatedObject(Id, *const anyopaque, Id, usize) void;
extern "c" fn origami_block_copy(Id) Id;
extern "c" fn origami_block_release(Id) void;
extern "c" fn origami_alert_done(Id) void;
extern "c" fn origami_webauthn_invoke(Id, Id) void;
extern "c" fn origami_webauthn_authorization(Id) Id;

extern "c" var ASAuthorizationErrorDomain: Id;
var invocation_key: u8 = 0;
var handlers: Id = null;
var pending: Id = null;
var attempted = false;
var installed = false;
var view_offset: usize = 0;
var original_perform: IMP = undefined;
var original_options: IMP = undefined;
var original_autofill: IMP = undefined;
var original_silent: IMP = undefined;
var original_cancel: IMP = undefined;
fn mainThread() bool {
    return send(o.cls("NSThread"), "isMainThread", bool, .{});
}
fn signature(class_name: [*:0]const u8, selector: [*:0]const u8, arguments: []const u8, result: u8) bool {
    const class = o.objc_getClass(class_name) orelse return false;
    const method = class_getInstanceMethod(class, o.sel(selector)) orelse return false;
    const sig = send(o.cls("NSMethodSignature"), "signatureWithObjCTypes:", Id, .{method_getTypeEncoding(method)});
    if (send(sig, "methodReturnType", [*:0]const u8, .{})[0] != result or send(sig, "numberOfArguments", usize, .{}) != arguments.len + 2) return false;
    for (arguments, 0..) |arg, i| if (send(sig, "getArgumentTypeAtIndex:", [*:0]const u8, .{i + 2})[0] != arg) return false;
    return true;
}
pub fn available() bool {
    std.debug.assert(mainThread());
    if (attempted) return installed;
    attempted = true;
    const delegate_class = o.objc_getClass("_WKASDelegate") orelse return false;
    const ivar = class_getInstanceVariable(delegate_class, "m_view") orelse return false;
    if (!std.mem.eql(u8, std.mem.span(ivar_getTypeEncoding(ivar)), "{RetainPtr<WKWebView>=\"m_ptr\"@\"WKWebView\"}")) return false;
    const offset = ivar_getOffset(ivar);
    if (offset < 0 or @as(usize, @intCast(offset)) + @sizeOf(Id) > class_getInstanceSize(delegate_class)) return false;
    view_offset = @intCast(offset);
    inline for (.{
        .{ "ASCPlatformPublicKeyCredentialAssertion", "initWithRelyingPartyIdentifier:authenticatorData:signature:userHandle:rawClientDataJSON:credentialID:extensions:attachment:isExternal:", "@@@@@@@@B" },
        .{ "ASCPlatformPublicKeyCredentialRegistration", "initWithRelyingPartyIdentifier:attestationObject:rawClientDataJSON:credentialID:transports:extensions:attachment:isExternal:", "@@@@@@@B" },
        .{ "ASAuthorization", "initWithProvider:credential:", "@@" },
        .{ "BRWebAuthnAssertion", "initWithCoreCredential:", "@" },
        .{ "BRWebAuthnRegistration", "initWithCoreCredential:", "@" },
        .{ "ASAuthorizationPublicKeyCredentialPRFAssertionOutput", "initWithFirst:second:", "@@" },
        .{ "ASAuthorizationPublicKeyCredentialPRFRegistrationOutput", "initWithIsSupported:first:second:", "B@@" },
        .{ "ASAuthorizationPublicKeyCredentialLargeBlobAssertionOutput", "_initWithData:didWrite:", "@B" },
        .{ "ASAuthorizationPublicKeyCredentialLargeBlobRegistrationOutput", "_initWithIsSupported:", "B" },
    }) |s| if (!signature(s[0], s[1], s[2], '@')) return false;
    inline for (.{ .{ "performRequests", "" }, .{ "performRequestsWithOptions:", "Q" }, .{ "performAutoFillAssistedRequests", "" }, .{ "performSilentRequests", "" }, .{ "cancel", "" } }) |s| {
        if (!signature("ASAuthorizationController", s[0], s[1], 'v')) return false;
    }
    handlers = o.retain(send(o.cls("NSMapTable"), "weakToStrongObjectsMapTable", Id, .{}));
    pending = o.retain(send(o.cls("NSHashTable"), "weakObjectsHashTable", Id, .{}));
    const class = o.cls("ASAuthorizationController");
    original_perform = method_setImplementation(class_getInstanceMethod(class, o.sel("performRequests")).?, @ptrCast(&perform));
    original_options = method_setImplementation(class_getInstanceMethod(class, o.sel("performRequestsWithOptions:")).?, @ptrCast(&options));
    original_autofill = method_setImplementation(class_getInstanceMethod(class, o.sel("performAutoFillAssistedRequests")).?, @ptrCast(&autofill));
    original_silent = method_setImplementation(class_getInstanceMethod(class, o.sel("performSilentRequests")).?, @ptrCast(&silent));
    original_cancel = method_setImplementation(class_getInstanceMethod(class, o.sel("cancel")).?, @ptrCast(&cancelController));
    installed = true;
    return true;
}
pub fn register(view: Id, handler: Id) bool {
    if (!available()) return false;
    const copy = origami_block_copy(handler);
    defer origami_block_release(copy);
    send(handlers, "setObject:forKey:", void, .{ copy, view });
    return true;
}
pub fn unregister(view: Id) void {
    std.debug.assert(mainThread());
    send(handlers, "removeObjectForKey:", void, .{view});
    cancel(view);
}
pub fn cancel(view: Id) void {
    std.debug.assert(mainThread());
    // Snapshot retains queued operations while callbacks remove them from pending.
    const operations = o.retain(send(pending, "allObjects", Id, .{}));
    defer o.release(operations);
    for (0..send(operations, "count", usize, .{})) |i| {
        const operation = send(operations, "objectAtIndex:", Id, .{i});
        if (send(operation, "view", Id, .{}) == view) cancelController(send(operation, "controller", Id, .{}), o.sel("cancel"));
    }
}
fn handle(controller: Id, conditional: bool) bool {
    if (!mainThread()) return false;
    const delegate = send(controller, "delegate", Id, .{});
    if (!send(delegate, "isKindOfClass:", bool, .{o.cls("_WKASDelegate")})) return false;
    // Signature-checked pointer-sized WebKit RetainPtr; never match by window.
    const bytes: [*]const u8 = @ptrCast(delegate.?);
    const view = std.mem.bytesToValue(Id, bytes[view_offset..][0..@sizeOf(Id)]);
    const handler = send(handlers, "objectForKey:", Id, .{view}) orelse return false;
    if (objc_getAssociatedObject(controller, &invocation_key) != null) return true;
    const operation = o.new("BRWebAuthnOperation");
    defer o.release(operation);
    send(operation, "setController:", void, .{controller});
    send(operation, "setView:", void, .{view});
    send(operation, "setConditional:", void, .{conditional});
    send(operation, "setHandler:", void, .{@as(Id, handler)});
    objc_setAssociatedObject(controller, &invocation_key, operation, 1);
    send(pending, "addObject:", void, .{operation});
    // WebKit installs its completion state after performRequests returns.
    send(operation, "performSelector:withObject:afterDelay:", void, .{ o.sel("deliver"), @as(Id, null), @as(f64, 0) });
    return true;
}
fn original(imp: IMP, controller: Id, selector: o.Sel) void {
    const f: *const fn (Id, o.Sel) callconv(.c) void = @ptrCast(@alignCast(imp));
    f(controller, selector);
}
fn perform(controller: Id, selector: o.Sel) callconv(.c) void {
    if (!handle(controller, false)) original(original_perform, controller, selector);
}
fn options(controller: Id, selector: o.Sel, flags: usize) callconv(.c) void {
    if (handle(controller, flags != 0)) return;
    const f: *const fn (Id, o.Sel, usize) callconv(.c) void = @ptrCast(@alignCast(original_options));
    f(controller, selector, flags);
}
fn autofill(controller: Id, selector: o.Sel) callconv(.c) void {
    if (!handle(controller, true)) original(original_autofill, controller, selector);
}
fn silent(controller: Id, selector: o.Sel) callconv(.c) void {
    if (!handle(controller, true)) original(original_silent, controller, selector);
}
pub fn authError(cancelled: bool) Id {
    return authErrorMessage(cancelled, null);
}
pub fn authErrorMessage(cancelled: bool, message: Id) Id {
    const info = if (message) |text| send(o.cls("NSDictionary"), "dictionaryWithObject:forKey:", Id, .{ @as(Id, text), o.string("NSLocalizedDescription") }) else null;
    return send(o.cls("NSError"), "errorWithDomain:code:userInfo:", Id, .{ ASAuthorizationErrorDomain, @as(isize, if (cancelled) 1001 else 1004), info });
}

fn cancelController(controller: Id, selector: o.Sel) callconv(.c) void {
    const operation = o.retain(objc_getAssociatedObject(controller, &invocation_key));
    defer o.release(operation);
    if (operation == null) {
        original(original_cancel, controller, selector);
        return;
    }
    const callback = origami_block_copy(send(operation, "cancellationHandler", Id, .{}));
    defer origami_block_release(callback);
    if (callback != null) origami_alert_done(callback);
    finish(operation, null, authError(true));
}
pub fn finish(operation: Id, response: Id, err: Id) void {
    std.debug.assert(mainThread());
    if (send(operation, "completed", bool, .{})) return;
    _ = o.retain(operation);
    defer o.release(operation);
    send(operation, "setCompleted:", void, .{true});
    const controller = o.retain(send(operation, "controller", Id, .{}));
    defer o.release(controller);
    const delegate = o.retain(send(controller, "delegate", Id, .{}));
    defer o.release(delegate);
    send(operation, "setCancellationHandler:", void, .{@as(Id, null)});
    send(operation, "setHandler:", void, .{@as(Id, null)});
    objc_setAssociatedObject(controller, &invocation_key, null, 1);
    send(pending, "removeObject:", void, .{operation});
    send(operation, "setController:", void, .{@as(Id, null)});
    const authorization = if (response != null and err == null) origami_webauthn_authorization(response) else null;
    if (authorization != null) send(delegate, "authorizationController:didCompleteWithAuthorization:", void, .{ controller, authorization }) else send(delegate, "authorizationController:didCompleteWithError:", void, .{ controller, err orelse authError(false) });
}
export fn origami_webauthn_deliver(operation: Id) void {
    if (send(operation, "completed", bool, .{})) return;
    const handler = origami_block_copy(send(operation, "handler", Id, .{}));
    defer origami_block_release(handler);
    send(operation, "setHandler:", void, .{@as(Id, null)});
    if (handler != null) origami_webauthn_invoke(handler, operation);
}
// C callers need entry points, but the app calls the Zig functions directly.
export fn origami_webauthn_finish(operation: Id, response: Id, err: Id) void {
    finish(operation, response, err);
}
export fn BRWebAuthnIsAvailable() bool {
    return available();
}
export fn BRWebAuthnRegister(view: Id, handler: Id) bool {
    return register(view, handler);
}
export fn BRWebAuthnUnregister(view: Id) void {
    unregister(view);
}
