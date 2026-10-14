//! caBLE v2 / Noise KNpsk0, ported from Broder's Swift implementation.
//! See THIRD_PARTY_NOTICES.md. All keys are ephemeral; never log them or QR data.
const std = @import("std");
const cbor = @import("cbor.zig");
const V = cbor.Value;
const e = cbor.entry;
const A = std.mem.Allocator;
const Hkdf = std.crypto.kdf.hkdf.HkdfSha256;
const Gcm = std.crypto.aead.aes_gcm.Aes256Gcm;
pub const P256 = std.crypto.ecc.P256;
extern "c" fn SecRandomCopyBytes(?*anyopaque, usize, [*]u8) c_int;
pub fn random(comptime n: usize) ![n]u8 {
    var out: [n]u8 = undefined;
    if (SecRandomCopyBytes(null, n, &out) != 0) return error.RandomFailed;
    return out;
}
pub fn hash(bytes: []const u8) [32]u8 {
    var out: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &out, .{});
    return out;
}
pub fn hkdf(comptime n: usize, input: []const u8, salt: []const u8, info: []const u8) [n]u8 {
    var out: [n]u8 = undefined;
    Hkdf.expand(&out, info, Hkdf.extract(salt, input));
    return out;
}
pub fn derive(comptime n: usize, secret: []const u8, salt: []const u8, purpose: u8) [n]u8 {
    return hkdf(n, secret, salt, &.{ purpose, 0, 0, 0 });
}
pub fn seal(a: A, plain: []const u8, key: [32]u8, nonce: [12]u8, aad: []const u8) ![]const u8 {
    const out = try a.alloc(u8, plain.len + 16);
    Gcm.encrypt(out[0..plain.len], out[plain.len..][0..16], plain, aad, nonce, key);
    return out;
}
pub fn open(a: A, ciphertext: []const u8, key: [32]u8, nonce: [12]u8, aad: []const u8) ![]const u8 {
    if (ciphertext.len < 16) return error.TruncatedCiphertext;
    const len = ciphertext.len - 16;
    const out = try a.alloc(u8, len);
    try Gcm.decrypt(out, ciphertext[0..len], ciphertext[len..][0..16].*, aad, nonce, key);
    return out;
}
pub fn decryptAdvert(advert: []const u8, key: [64]u8) ?[16]u8 {
    if (advert.len != 20) return null;
    var mac: [32]u8 = undefined;
    std.crypto.auth.hmac.sha2.HmacSha256.create(&mac, advert[0..16], key[32..]);
    if (!std.crypto.timing_safe.eql([4]u8, mac[0..4].*, advert[16..20].*)) return null;
    const aes = std.crypto.core.aes.Aes256.initDec(key[0..32].*);
    var plain: [16]u8 = undefined;
    aes.decrypt(&plain, advert[0..16]);
    const id = std.mem.readInt(u16, plain[14..16], .little);
    if (plain[0] != 0 or (id > 1 and id < 256)) return null;
    return plain;
}
pub fn domain(a: A, id: u16) ![]const u8 {
    if (id == 0) return "cable.ua5v.com";
    if (id == 1) return "cable.auth.com";
    if (id < 256) return error.UnknownTunnelDomain;
    var input = "caBLEv2 tunnel server domain\x00\x00\x00".*;
    input[input.len - 3] = @truncate(id);
    input[input.len - 2] = @truncate(id >> 8);
    const h = hash(&input);
    var value = std.mem.readInt(u64, h[0..8], .little);
    const tld = ([_][]const u8{ "com", "org", "net", "info" })[value & 3];
    value >>= 2;
    var name: [13]u8 = undefined;
    var len: usize = 0;
    while (value != 0) : (value >>= 5) {
        name[len] = "abcdefghijklmnopqrstuvwxyz234567"[value & 31];
        len += 1;
    }
    return std.fmt.allocPrint(a, "cable.{s}.{s}", .{ name[0..len], tld });
}
pub fn tunnelURL(a: A, advert: [16]u8, tunnel_id: [16]u8) ![]const u8 {
    return std.fmt.allocPrint(a, "wss://{s}/cable/connect/{s}/{s}", .{
        try domain(a, std.mem.readInt(u16, advert[14..16], .little)),
        std.fmt.bytesToHex(advert[11..14], .upper),
        std.fmt.bytesToHex(tunnel_id, .upper),
    });
}
pub fn digits(a: A, data: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var offset: usize = 0;
    const widths = [_]usize{ 0, 3, 5, 8, 10, 13, 15, 17 };
    while (offset < data.len) {
        const chunk = data[offset..@min(offset + 7, data.len)];
        var n: u64 = 0;
        for (chunk, 0..) |b, i| n |= @as(u64, b) << @as(u6, @intCast(i * 8));
        var buf: [20]u8 = undefined;
        const decimal = try std.fmt.bufPrint(&buf, "{d}", .{n});
        try out.appendNTimes(a, '0', widths[chunk.len] - decimal.len);
        try out.appendSlice(a, decimal);
        offset += chunk.len;
    }
    return out.toOwnedSlice(a);
}
pub const QR = struct {
    identity: [32]u8,
    secret: [16]u8,
    pub fn init() !QR {
        return .{ .identity = try privateKey(), .secret = try random(16) };
    }
    pub fn uri(self: QR, a: A, registration: bool, timestamp: u64) ![]const u8 {
        const public = (try P256.basePoint.mul(self.identity, .big)).toCompressedSec1();
        const encoded = try (V{ .map = &.{
            e(V.int(0), .{ .bytes = &public }), e(V.int(1), .{ .bytes = &self.secret }),
            e(V.int(2), V.int(2)),              e(V.int(3), .{ .uint = timestamp }),
            e(V.int(4), .{ .boolean = false }), e(V.int(5), .{ .text = if (registration) "mc" else "ga" }),
        } }).encode(a);
        return std.mem.concat(a, u8, &.{ "FIDO:/", try digits(a, encoded) });
    }
    pub fn advertKey(self: QR) [64]u8 {
        return derive(64, &self.secret, "", 1);
    }
    pub fn tunnelID(self: QR) [16]u8 {
        return derive(16, &self.secret, "", 2);
    }
};
pub fn privateKey() ![32]u8 {
    while (true) {
        const key = try random(32);
        P256.scalar.rejectNonCanonical(key, .big) catch continue;
        _ = P256.basePoint.mul(key, .big) catch continue;
        return key;
    }
}
const noise_name = "Noise_KNpsk0_P256_AESGCM_SHA256\x00".*;
const Noise = struct {
    ck: [32]u8 = noise_name,
    h: [32]u8 = noise_name,
    key: [32]u8 = @splat(0),
    counter: u32 = 0,
    fn mixHash(n: *Noise, data: []const u8) void {
        var h = std.crypto.hash.sha2.Sha256.init(.{});
        h.update(&n.h);
        h.update(data);
        h.final(&n.h);
    }
    fn mixKey(n: *Noise, data: []const u8) void {
        const keys = hkdf(64, data, &n.ck, "");
        n.ck = keys[0..32].*;
        n.key = keys[32..64].*;
        n.counter = 0;
    }
    fn mixKeyAndHash(n: *Noise, data: []const u8) void {
        const keys = hkdf(96, data, &n.ck, "");
        n.ck = keys[0..32].*;
        n.mixHash(keys[32..64]);
        n.key = keys[64..96].*;
        n.counter = 0;
    }
    fn crypt(n: *Noise, a: A, data: []const u8, encrypt: bool) ![]const u8 {
        if (n.counter == std.math.maxInt(u32)) return error.CounterExhausted;
        var nonce: [12]u8 = @splat(0);
        std.mem.writeInt(u32, nonce[0..4], n.counter, .big);
        const out = if (encrypt) try seal(a, data, n.key, nonce, &n.h) else try open(a, data, n.key, nonce, &n.h);
        n.counter += 1;
        n.mixHash(if (encrypt) out else data);
        return out;
    }
};
pub const Handshake = struct {
    noise: Noise = .{},
    identity: [32]u8,
    ephemeral: [32]u8,
    started: bool = false,
    finished: bool = false,
    pub fn init(identity: [32]u8, psk: [32]u8, ephemeral: [32]u8) !Handshake {
        var h = Handshake{ .identity = identity, .ephemeral = ephemeral };
        h.noise.mixHash(&.{1});
        h.noise.mixHash(&(try P256.basePoint.mul(identity, .big)).toUncompressedSec1());
        h.noise.mixKeyAndHash(&psk);
        return h;
    }
    pub fn initial(h: *Handshake, a: A) ![]const u8 {
        if (h.started) return error.HandshakeAlreadyStarted;
        h.started = true;
        const point = (try P256.basePoint.mul(h.ephemeral, .big)).toUncompressedSec1();
        h.noise.mixHash(&point);
        h.noise.mixKey(&point);
        return std.mem.concat(a, u8, &.{ &point, try h.noise.crypt(a, "", true) });
    }
    pub fn finish(h: *Handshake, a: A, response: []const u8) !Cipher {
        if (!h.started or h.finished or response.len != 81 or response[0] != 4) return error.InvalidHandshake;
        h.finished = true;
        const peer = try P256.fromSec1(response[0..65]);
        try peer.rejectIdentity();
        h.noise.mixHash(response[0..65]);
        h.noise.mixKey(response[0..65]);
        const ee = (try peer.mul(h.ephemeral, .big)).toUncompressedSec1();
        h.noise.mixKey(ee[1..33]);
        const se = (try peer.mul(h.identity, .big)).toUncompressedSec1();
        h.noise.mixKey(se[1..33]);
        _ = try h.noise.crypt(a, response[65..], false);
        const keys = hkdf(64, "", &h.noise.ck, "");
        return .{ .write_key = keys[0..32].*, .read_key = keys[32..64].* };
    }
};
pub const Cipher = struct {
    read_key: [32]u8,
    write_key: [32]u8,
    read_counter: u32 = 0,
    write_counter: u32 = 0,
    pub fn encrypt(c: *Cipher, a: A, plain: []const u8) ![]const u8 {
        if (c.write_counter >= 1 << 24 or plain.len > 1_048_000) return error.CounterOrSizeLimit;
        const pad = 31 - plain.len % 32;
        const padded = try a.alloc(u8, plain.len + pad + 1);
        @memcpy(padded[0..plain.len], plain);
        @memset(padded[plain.len..], 0);
        padded[padded.len - 1] = @intCast(pad);
        var nonce: [12]u8 = @splat(0);
        std.mem.writeInt(u32, nonce[8..12], c.write_counter, .big);
        const out = try seal(a, padded, c.write_key, nonce, "");
        c.write_counter += 1;
        return out;
    }
    pub fn decrypt(c: *Cipher, a: A, ciphertext: []const u8) ![]const u8 {
        if (c.read_counter >= 1 << 24 or ciphertext.len < 48 or ciphertext.len > 1_048_576 or (ciphertext.len - 16) % 32 != 0) return error.InvalidFrame;
        var nonce: [12]u8 = @splat(0);
        std.mem.writeInt(u32, nonce[8..12], c.read_counter, .big);
        const out = try open(a, ciphertext, c.read_key, nonce, "");
        const pad: usize = out[out.len - 1];
        if (pad + 1 > out.len) return error.InvalidPadding;
        c.read_counter += 1;
        return out[0 .. out.len - pad - 1];
    }
};
