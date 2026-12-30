const o = @import("objc.zig");
pub const Callback = *const fn (?*anyopaque, o.Id, c_uint) callconv(.c) void;
pub extern "c" fn origami_observe_web(o.Id, ?*anyopaque, Callback) o.Id;
pub extern "c" fn origami_observe_progress(o.Id, ?*anyopaque, Callback) o.Id;
pub extern "c" fn origami_observation_stop(o.Id) void;
