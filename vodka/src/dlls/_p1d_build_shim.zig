const mod = @import("forwarders/light_msstyles.zig");
pub const panic = mod.panic;
comptime { @import("std").testing.refAllDecls(mod); }
