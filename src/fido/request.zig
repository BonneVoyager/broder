const std = @import("std");
const cbor = @import("cbor.zig");
const crypto = @import("crypto.zig");
const blob = @import("compression.zig");
const A = std.mem.Allocator;
const V = cbor.Value;
const e = cbor.entry;
fn text(s: []const u8) V {
    return .{ .text = s };
}
fn bytes(s: []const u8) V {
    return .{ .bytes = s };
}
fn map(a: A, entries: []const cbor.Entry) !V {
    return .{ .map = try a.dupe(cbor.Entry, entries) };
}
fn data(v: V) ![]const u8 {
    return if (v == .bytes) v.bytes else error.InvalidResponse;
}
pub const Response = struct {
    credential: []const u8,
    auth_data: []const u8,
    signature: ?[]const u8 = null,
    attestation: ?[]const u8 = null,
    user: ?[]const u8 = null,
    name: ?[]const u8 = null,
    extensions: V = .{ .map = &.{} },
};
pub const Request = struct {
    registration: bool,
    rp: []const u8,
    origin: []const u8,
    client_json: []const u8,
    uv: []const u8 = "preferred",
    rk: []const u8 = "preferred",
    attestation: []const u8 = "none",
    credentials: []const []const u8 = &.{},
    user: []const u8 = "",
    name: []const u8 = "",
    display_name: []const u8 = "",
    algorithms: []const i64 = &.{-7},
    extensions: V = .{ .map = &.{} },
    pub fn validate(r: Request) !void {
        if (r.rp.len == 0 or r.rp.len > 253 or r.origin.len == 0 or r.origin.len > 2048 or r.client_json.len == 0 or r.client_json.len > 65536 or r.credentials.len > 1024) return error.InvalidRequest;
        for ([_][]const u8{ r.uv, r.rk }) |preference| if (!std.mem.eql(u8, preference, "required") and !std.mem.eql(u8, preference, "preferred") and !std.mem.eql(u8, preference, "discouraged")) return error.InvalidRequest;
        for (r.credentials) |id| if (id.len == 0 or id.len > 1023) return error.InvalidRequest;
        if (r.registration) {
            if (r.user.len == 0 or r.user.len > 64 or r.name.len == 0 or r.algorithms.len == 0 or r.algorithms.len > 256) return error.InvalidRequest;
            if (!std.mem.eql(u8, r.attestation, "none") and !std.mem.eql(u8, r.attestation, "direct") and !std.mem.eql(u8, r.attestation, "indirect")) return error.UnsupportedAttestation;
        }
    }
    pub fn setExtensions(r: *Request, a: A, encoded: []const u8) !void {
        r.extensions = try cbor.decode(a, encoded);
        if (r.extensions != .map) return error.InvalidRequest;
        const large = r.extensions.field("largeBlob");
        if (large.field("write") == .bytes and large.field("originalSize") == .null) {
            const write = large.field("write").bytes;
            const entries = try a.dupe(cbor.Entry, r.extensions.map);
            for (entries) |*item| if (item.key.isText("largeBlob")) {
                item.value = try map(a, &.{ e(text("write"), bytes(try blob.compress(a, write))), e(text("originalSize"), .{ .uint = write.len }) });
            };
            r.extensions = .{ .map = entries };
        }
    }
    pub fn command(r: Request, a: A, info: V) ![]const u8 {
        try r.validate();
        const supports_uv = info.at(4).field("uv").isTrue();
        if (std.mem.eql(u8, r.uv, "required") and !supports_uv) return error.PhoneNeedsScreenLock;
        const uv = supports_uv and !std.mem.eql(u8, r.uv, "discouraged");
        var enabled: std.ArrayList(cbor.Entry) = .empty;
        for (r.extensions.map) |item| if (info.at(2).contains(item.key)) {
            try enabled.append(a, item);
        };
        if (r.extensions.field("largeBlob").field("support").isText("required") and !info.at(2).contains(text("largeBlob"))) return error.LargeBlobUnsupported;
        const descriptors = try a.alloc(V, r.credentials.len);
        for (r.credentials, descriptors) |id, *descriptor| descriptor.* = try map(a, &.{ e(text("type"), text("public-key")), e(text("id"), bytes(id)) });
        var entries: std.ArrayList(cbor.Entry) = .empty;
        const hash = crypto.hash(r.client_json);
        if (r.registration) {
            const rk = info.at(4).field("rk").isTrue() and !std.mem.eql(u8, r.rk, "discouraged");
            if (std.mem.eql(u8, r.rk, "required") and !rk) return error.DiscoverableCredentialUnsupported;
            if (info.at(10) == .array) {
                var supported = false;
                for (r.algorithms) |algorithm| for (info.at(10).array) |candidate| {
                    if (cbor.equal(V.int(algorithm), candidate.field("alg"))) supported = true;
                };
                if (!supported) return error.AlgorithmUnsupported;
            }
            const algorithms = try a.alloc(V, r.algorithms.len);
            for (r.algorithms, algorithms) |alg, *value| value.* = try map(a, &.{ e(text("type"), text("public-key")), e(text("alg"), V.int(alg)) });
            try entries.appendSlice(a, &.{
                e(V.int(1), bytes(&hash)),
                e(V.int(2), try map(a, &.{ e(text("id"), text(r.rp)), e(text("name"), text(r.rp)) })),
                e(V.int(3), try map(a, &.{ e(text("id"), bytes(r.user)), e(text("name"), text(r.name)), e(text("displayName"), text(r.display_name)) })),
                e(V.int(4), .{ .array = algorithms }),
                e(V.int(7), try map(a, &.{ e(text("rk"), .{ .boolean = rk }), e(text("uv"), .{ .boolean = uv }) })),
            });
        } else {
            if (r.extensions.field("largeBlob").field("write") != .null and r.credentials.len != 1) return error.BlobWriteNeedsOneCredential;
            try entries.appendSlice(a, &.{ e(V.int(1), text(r.rp)), e(V.int(2), bytes(&hash)), e(V.int(5), try map(a, &.{ e(text("up"), .{ .boolean = true }), e(text("uv"), .{ .boolean = uv }) })) });
        }
        if (descriptors.len > 0) try entries.append(a, e(V.int(if (r.registration) 5 else 3), .{ .array = descriptors }));
        if (enabled.items.len > 0) try entries.append(a, e(V.int(if (r.registration) 6 else 4), .{ .map = enabled.items }));
        return std.mem.concat(a, u8, &.{ &.{if (r.registration) @as(u8, 1) else 2}, try (V{ .map = entries.items }).encode(a) });
    }
    pub fn response(r: Request, a: A, message: V) !Response {
        if (message != .map) return error.InvalidResponse;
        const auth = try data(message.at(2));
        if (auth.len < 37 or !std.crypto.timing_safe.eql([32]u8, auth[0..32].*, crypto.hash(r.rp))) return error.WrongRelyingParty;
        const flags = auth[32];
        if (flags & 1 == 0 or (std.mem.eql(u8, r.uv, "required") and flags & 4 == 0) or (flags & 0x10 != 0 and flags & 8 == 0)) return error.InvalidAuthenticatorFlags;
        var result = Response{ .credential = "", .auth_data = auth };
        var offset: usize = 37;
        if (r.registration) {
            if (flags & 0x40 == 0 or auth.len < 55 or message.at(1) != .text or message.at(3) != .map) return error.InvalidResponse;
            const len: usize = std.mem.readInt(u16, auth[53..55], .big);
            if (len == 0 or len > 1023 or auth.len < 55 + len) return error.InvalidResponse;
            result.credential = auth[55..][0..len];
            offset = 55 + len;
            const key = try cbor.prefix(a, auth[offset..]);
            if (key.value != .map) return error.InvalidResponse;
            var accepted = false;
            for (r.algorithms) |alg| if (cbor.equal(V.int(alg), key.value.at(3))) {
                accepted = true;
            };
            if (!accepted) return error.AlgorithmUnsupported;
            offset += key.consumed;
            const attested = try a.dupe(u8, auth);
            const none = std.mem.eql(u8, r.attestation, "none");
            if (none) @memset(attested[37..53], 0);
            result.attestation = try (V{ .map = &.{ e(text("fmt"), if (none) text("none") else message.at(1)), e(text("authData"), bytes(attested)), e(text("attStmt"), if (none) .{ .map = &.{} } else message.at(3)) } }).encode(a);
        } else {
            const sig = try data(message.at(3));
            if (flags & 0x40 != 0 or sig.len == 0 or sig.len > 8192) return error.InvalidResponse;
            result.signature = sig;
            const descriptor = message.at(1);
            if (descriptor != .null) {
                if (!descriptor.field("type").isText("public-key")) return error.InvalidResponse;
                result.credential = try data(descriptor.field("id"));
            } else if (r.credentials.len == 1) {
                result.credential = r.credentials[0];
            } else return error.InvalidResponse;
            if (result.credential.len == 0 or result.credential.len > 1023) return error.InvalidResponse;
            if (r.credentials.len > 0) {
                var accepted = false;
                for (r.credentials) |id| if (std.mem.eql(u8, id, result.credential)) {
                    accepted = true;
                };
                if (!accepted) return error.WrongCredential;
            }
            if (message.at(4) != .null) {
                const user = message.at(4);
                result.user = try data(user.field("id"));
                if (result.user.?.len > 64) return error.InvalidResponse;
                const name = if (user.field("displayName") == .text) user.field("displayName") else user.field("name");
                if (name == .text) result.name = name.text;
            }
            if (r.credentials.len == 0 and (result.user == null or result.user.?.len == 0)) return error.MissingUserHandle;
        }
        if (flags & 0x80 != 0) {
            const extensions = try cbor.prefix(a, auth[offset..]);
            if (extensions.value != .map) return error.InvalidResponse;
            offset += extensions.consumed;
        }
        if (offset != auth.len) return error.InvalidResponse;
        var outputs: std.ArrayList(cbor.Entry) = .empty;
        const unsigned = message.at(if (r.registration) 6 else 8);
        if (unsigned != .null) {
            if (unsigned != .map) return error.InvalidResponse;
            const prf = unsigned.field("prf");
            if (r.extensions.field("prf") != .null and prf != .null) {
                if (prf != .map) return error.InvalidResponse;
                if (prf.field("enabled") == .boolean) try outputs.append(a, e(text("prfEnabled"), prf.field("enabled")));
                const results = prf.field("results");
                if (results != .null) {
                    const first = try data(results.field("first"));
                    if (first.len != 32) return error.InvalidResponse;
                    try outputs.append(a, e(text("prfFirst"), bytes(first)));
                    if (results.field("second") != .null) {
                        const second = try data(results.field("second"));
                        if (second.len != 32) return error.InvalidResponse;
                        try outputs.append(a, e(text("prfSecond"), bytes(second)));
                    }
                }
            }
            const large = unsigned.field("largeBlob");
            const input = r.extensions.field("largeBlob");
            if (input != .null and large != .null) {
                if (large != .map) return error.InvalidResponse;
                if (r.registration) {
                    if (large.field("supported") != .boolean) return error.InvalidResponse;
                    try outputs.append(a, e(text("largeBlobSupported"), large.field("supported")));
                } else if (input.field("read").isTrue()) {
                    if (large.field("written") != .null or large.field("originalSize") != .uint) return error.InvalidResponse;
                    const uncompressed = try blob.decompress(a, try data(large.field("blob")), large.field("originalSize").uint);
                    try outputs.appendSlice(a, &.{ e(text("largeBlobRead"), .{ .boolean = true }), e(text("largeBlobData"), bytes(uncompressed)) });
                } else if (input.field("write") != .null) {
                    if (large.field("blob") != .null or large.field("originalSize") != .null or large.field("written") != .boolean) return error.InvalidResponse;
                    try outputs.append(a, e(text("largeBlobWritten"), large.field("written")));
                } else return error.InvalidResponse;
            }
        }
        result.extensions = .{ .map = outputs.items };
        if (r.registration and r.extensions.field("largeBlob").field("support").isText("required") and !result.extensions.field("largeBlobSupported").isTrue()) return error.LargeBlobUnsupported;
        return result;
    }
};
