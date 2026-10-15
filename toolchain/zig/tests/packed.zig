extern "c" fn exit(c_int) noreturn;
extern "c" fn puts([*:0]const u8) c_int;

const Bits = packed struct(u64) {
    tag: u3,
    enabled: bool,
    count: u12,
    signed: i6,
    tail: u42,
};

fn make(tag: u3, count: u12, signed: i6) Bits {
    return .{ .tag = tag, .enabled = true, .count = count, .signed = signed, .tail = 0x123456789 };
}

fn verify(value: Bits) void {
    if (value.tag != 5 or !value.enabled or value.count != 0xabc or value.signed != -17 or value.tail != 0x123456789) exit(21);
}

fn modify(value: *Bits) void {
    value.count = 0x123;
    value.enabled = false;
    value.signed = -3;
}

pub export fn main() c_int {
    var value = make(5, 0xabc, -17);
    verify(value);
    modify(&value);
    if (value.tag != 5 or value.enabled or value.count != 0x123 or value.signed != -3 or value.tail != 0x123456789) exit(22);
    _ = puts("Packed field initialization, reads, and writes passed");
    return 0;
}
