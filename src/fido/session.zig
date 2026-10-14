//! A synchronous protocol state machine. Foundation owns asynchronous network I/O.
const std = @import("std");
const cbor = @import("cbor.zig");
const crypto = @import("crypto.zig");
const request = @import("request.zig");
const V = cbor.Value;
pub const Action = union(enum) { read, send: []const u8, complete: []const request.Response };
pub const Session = struct {
    allocator: std.mem.Allocator,
    request: request.Request,
    qr: crypto.QR,
    handshake: ?crypto.Handshake = null,
    cipher: ?crypto.Cipher = null,
    phase: enum { discovery, opening, handshake, info, response, complete, failed } = .discovery,
    revision: u1 = 1,
    info: V = .null,
    responses: std.ArrayList(request.Response) = .empty,
    expected: usize = 1,
    updates: usize = 0,
    received_bytes: usize = 0,
    pub fn discover(s: *Session, advert: []const u8) !?[]const u8 {
        if (s.phase != .discovery) return null;
        const plain = crypto.decryptAdvert(advert, s.qr.advertKey()) orelse return null;
        s.handshake = try crypto.Handshake.init(s.qr.identity, crypto.derive(32, &s.qr.secret, &plain, 3), try crypto.privateKey());
        s.phase = .opening;
        return try crypto.tunnelURL(s.allocator, plain, s.qr.tunnelID());
    }
    pub fn opened(s: *Session) ![]const u8 {
        if (s.phase != .opening) return error.InvalidState;
        s.phase = .handshake;
        return s.handshake.?.initial(s.allocator);
    }
    pub fn receive(s: *Session, frame: []const u8) !Action {
        errdefer s.phase = .failed;
        if (frame.len > 1_048_576 or s.received_bytes + frame.len > 8 * 1_048_576) return error.SessionTooLarge;
        s.received_bytes += frame.len;
        const a = s.allocator;
        if (s.phase == .handshake) {
            s.cipher = try s.handshake.?.finish(a, frame);
            s.handshake = null;
            s.phase = .info;
            return .read;
        }
        if (s.phase != .info and s.phase != .response) return error.InvalidState;
        const plain = try s.cipher.?.decrypt(a, frame);
        if (s.phase == .info) {
            const decoded = try cbor.prefix(a, plain);
            if (decoded.value != .map) return error.InvalidAuthenticatorInfo;
            if (decoded.consumed != plain.len) {
                const tail = plain[decoded.consumed..];
                const old_padding = @as(usize, tail[tail.len - 1]) + 1 == tail.len;
                const new_padding = tail.len >= 2 and @as(usize, std.mem.readInt(u16, tail[tail.len - 2 ..][0..2], .little)) + 2 == tail.len;
                if (!old_padding and !new_padding) return error.InvalidLegacyPadding;
                s.revision = 0;
            }
            const capabilities = decoded.value.at(3);
            if (capabilities != .null and !capabilities.contains(.{ .text = "ctap" })) return error.PhoneUnsupported;
            if (decoded.value.at(1) != .bytes) return error.InvalidAuthenticatorInfo;
            s.info = try cbor.decode(a, decoded.value.at(1).bytes);
            const versions = s.info.at(1);
            if (versions != .array or s.info.at(3) != .bytes or s.info.at(3).bytes.len != 16) return error.InvalidAuthenticatorInfo;
            var supported = false;
            for (versions.array) |version| if (version == .text and std.mem.startsWith(u8, version.text, "FIDO_2_")) {
                supported = true;
            };
            if (!supported) return error.PhoneUnsupported;
            s.phase = .response;
            return .{ .send = try s.command(try s.request.command(a, s.info)) };
        }
        var response = plain;
        if (s.revision == 1) {
            if (plain.len == 0) return error.InvalidFrame;
            response = plain[1..];
            if (plain[0] == 2) {
                s.updates += 1;
                if (s.updates > 31 or (try cbor.decode(a, response)) != .map) return error.InvalidUpdate;
                return .read;
            }
            if (plain[0] != 1) return error.InvalidFrame;
        }
        if (response.len == 0) return error.InvalidFrame;
        if (response[0] != 0) return switch (response[0]) {
            0x19 => error.CredentialExcluded,
            0x27, 0x2d => error.OperationDenied,
            0x2e => error.NoCredentials,
            0x2f => error.PhoneTimedOut,
            else => error.AuthenticatorRejected,
        };
        const message = try cbor.decode(a, response[1..]);
        const result = try s.request.response(a, message);
        if (!s.request.registration and s.responses.items.len == 0) {
            const count = message.at(5);
            if (count != .null and count != .uint) return error.InvalidCredentialCount;
            const n = count.number(1);
            if (n == 0 or n > 20 or (n > 1 and message.at(6).isTrue())) return error.InvalidCredentialCount;
            s.expected = @intCast(n);
        }
        for (s.responses.items) |previous| if (std.mem.eql(u8, previous.credential, result.credential)) return error.DuplicateCredential;
        try s.responses.append(a, result);
        if (s.responses.items.len < s.expected) return .{ .send = try s.command(&.{8}) };
        s.phase = .complete;
        return .{ .complete = s.responses.items };
    }
    fn command(s: *Session, command_bytes: []const u8) ![]const u8 {
        if (command_bytes.len > @min(s.info.at(5).number(1024), 1_048_000)) return error.RequestTooLarge;
        const plain = if (s.revision == 1) try std.mem.concat(s.allocator, u8, &.{ &.{1}, command_bytes }) else command_bytes;
        return s.cipher.?.encrypt(s.allocator, plain);
    }
    pub fn shutdown(s: *Session) !?[]const u8 {
        if (s.phase != .complete) return error.InvalidState;
        return if (s.revision == 1) try s.cipher.?.encrypt(s.allocator, &.{0}) else null;
    }
};
