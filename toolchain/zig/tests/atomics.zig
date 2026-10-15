extern "c" fn exit(c_int) noreturn;
extern "c" fn puts([*:0]const u8) c_int;
extern "c" fn run_atomic_workers(*const fn (?*anyopaque) callconv(.c) ?*anyopaque) c_int;
var counter: u64 = 0;

fn worker(_: ?*anyopaque) callconv(.c) ?*anyopaque {
    for (0..10000) |_| _ = @atomicRmw(u64, &counter, .Add, 1, .seq_cst);
    return null;
}

fn check(comptime T: type) void {
    var value: T = 3;
    @atomicStore(T, &value, 5, .release);
    if (@atomicLoad(T, &value, .acquire) != 5) exit(60);
    if (@atomicRmw(T, &value, .Add, 2, .monotonic) != 5 or value != 7) exit(61);
    if (@cmpxchgStrong(T, &value, 7, 9, .seq_cst, .seq_cst) != null or value != 9) exit(62);
    if (@cmpxchgWeak(T, &value, 7, 11, .acq_rel, .acquire).? != 9 or value != 9) exit(63);
    if (@atomicRmw(T, &value, .Xchg, 6, .acq_rel) != 9 or value != 6) exit(64);
    if (@atomicRmw(T, &value, .Sub, 2, .seq_cst) != 6 or value != 4) exit(65);
    if (@atomicRmw(T, &value, .Or, 3, .seq_cst) != 4 or value != 7) exit(66);
    if (@atomicRmw(T, &value, .And, 5, .seq_cst) != 7 or value != 5) exit(67);
    if (@atomicRmw(T, &value, .Xor, 3, .seq_cst) != 5 or value != 6) exit(68);
    if (@atomicRmw(T, &value, .Max, 8, .seq_cst) != 6 or value != 8) exit(69);
    if (@atomicRmw(T, &value, .Min, 2, .seq_cst) != 8 or value != 2) exit(70);
}

pub export fn main() c_int {
    inline for (.{ u8, u16, u32, u64 }) |T| check(T);
    if (run_atomic_workers(&worker) != 0) exit(71);
    if (@atomicLoad(u64, &counter, .seq_cst) != 40000) exit(72);
    _ = puts("Atomic loads, stores, RMW, compare-exchange and four-thread contention passed");
    return 0;
}
