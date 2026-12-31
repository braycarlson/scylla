const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const unicode = @import("../../text.zig").unicode;

const Range = struct {
    first: u21,
    last: u21,
    since: PythonVersion,

    fn ends_before(scalar: u21, range: Range) bool {
        assert(range.first <= range.last);
        assert(scalar <= scalar_max);

        return range.last < scalar;
    }
};

const scalar_max: u21 = 0x10ffff;

const start_added = [_]Range{
    .{ .first = 0x0870, .last = 0x0887, .since = .py311 },
    .{ .first = 0x0889, .last = 0x088e, .since = .py311 },
    .{ .first = 0x08b5, .last = 0x08b5, .since = .py311 },
    .{ .first = 0x08be, .last = 0x08c7, .since = .py39 },
    .{ .first = 0x08c8, .last = 0x08c9, .since = .py311 },
    .{ .first = 0x0c5d, .last = 0x0c5d, .since = .py311 },
    .{ .first = 0x0cdd, .last = 0x0cdd, .since = .py311 },
    .{ .first = 0x0d04, .last = 0x0d04, .since = .py39 },
    .{ .first = 0x170d, .last = 0x170d, .since = .py311 },
    .{ .first = 0x171f, .last = 0x171f, .since = .py311 },
    .{ .first = 0x1b4c, .last = 0x1b4c, .since = .py311 },
    .{ .first = 0x1c89, .last = 0x1c8a, .since = .py314 },
    .{ .first = 0x2c2f, .last = 0x2c2f, .since = .py311 },
    .{ .first = 0x2c5f, .last = 0x2c5f, .since = .py311 },
    .{ .first = 0x31bb, .last = 0x31bf, .since = .py39 },
    .{ .first = 0x4db6, .last = 0x4dbf, .since = .py39 },
    .{ .first = 0x9ff0, .last = 0x9ffc, .since = .py39 },
    .{ .first = 0x9ffd, .last = 0x9fff, .since = .py311 },
    .{ .first = 0xa7c0, .last = 0xa7c1, .since = .py311 },
    .{ .first = 0xa7c7, .last = 0xa7ca, .since = .py39 },
    .{ .first = 0xa7cb, .last = 0xa7cd, .since = .py314 },
    .{ .first = 0xa7d0, .last = 0xa7d1, .since = .py311 },
    .{ .first = 0xa7d3, .last = 0xa7d3, .since = .py311 },
    .{ .first = 0xa7d5, .last = 0xa7d9, .since = .py311 },
    .{ .first = 0xa7da, .last = 0xa7dc, .since = .py314 },
    .{ .first = 0xa7f2, .last = 0xa7f4, .since = .py311 },
    .{ .first = 0xa7f5, .last = 0xa7f6, .since = .py39 },
    .{ .first = 0xab68, .last = 0xab69, .since = .py39 },
    .{ .first = 0x10570, .last = 0x1057a, .since = .py311 },
    .{ .first = 0x1057c, .last = 0x1058a, .since = .py311 },
    .{ .first = 0x1058c, .last = 0x10592, .since = .py311 },
    .{ .first = 0x10594, .last = 0x10595, .since = .py311 },
    .{ .first = 0x10597, .last = 0x105a1, .since = .py311 },
    .{ .first = 0x105a3, .last = 0x105b1, .since = .py311 },
    .{ .first = 0x105b3, .last = 0x105b9, .since = .py311 },
    .{ .first = 0x105bb, .last = 0x105bc, .since = .py311 },
    .{ .first = 0x105c0, .last = 0x105f3, .since = .py314 },
    .{ .first = 0x10780, .last = 0x10785, .since = .py311 },
    .{ .first = 0x10787, .last = 0x107b0, .since = .py311 },
    .{ .first = 0x107b2, .last = 0x107ba, .since = .py311 },
    .{ .first = 0x10d4a, .last = 0x10d65, .since = .py314 },
    .{ .first = 0x10d6f, .last = 0x10d85, .since = .py314 },
    .{ .first = 0x10e80, .last = 0x10ea9, .since = .py39 },
    .{ .first = 0x10eb0, .last = 0x10eb1, .since = .py39 },
    .{ .first = 0x10ec2, .last = 0x10ec4, .since = .py314 },
    .{ .first = 0x10f70, .last = 0x10f81, .since = .py311 },
    .{ .first = 0x10fb0, .last = 0x10fc4, .since = .py39 },
    .{ .first = 0x11071, .last = 0x11072, .since = .py311 },
    .{ .first = 0x11075, .last = 0x11075, .since = .py311 },
    .{ .first = 0x11147, .last = 0x11147, .since = .py39 },
    .{ .first = 0x1123f, .last = 0x11240, .since = .py312 },
    .{ .first = 0x11380, .last = 0x11389, .since = .py314 },
    .{ .first = 0x1138b, .last = 0x1138b, .since = .py314 },
    .{ .first = 0x1138e, .last = 0x1138e, .since = .py314 },
    .{ .first = 0x11390, .last = 0x113b5, .since = .py314 },
    .{ .first = 0x113b7, .last = 0x113b7, .since = .py314 },
    .{ .first = 0x113d1, .last = 0x113d1, .since = .py314 },
    .{ .first = 0x113d3, .last = 0x113d3, .since = .py314 },
    .{ .first = 0x11460, .last = 0x11461, .since = .py39 },
    .{ .first = 0x11740, .last = 0x11746, .since = .py311 },
    .{ .first = 0x11900, .last = 0x11906, .since = .py39 },
    .{ .first = 0x11909, .last = 0x11909, .since = .py39 },
    .{ .first = 0x1190c, .last = 0x11913, .since = .py39 },
    .{ .first = 0x11915, .last = 0x11916, .since = .py39 },
    .{ .first = 0x11918, .last = 0x1192f, .since = .py39 },
    .{ .first = 0x1193f, .last = 0x1193f, .since = .py39 },
    .{ .first = 0x11941, .last = 0x11941, .since = .py39 },
    .{ .first = 0x11ab0, .last = 0x11abf, .since = .py311 },
    .{ .first = 0x11bc0, .last = 0x11be0, .since = .py314 },
    .{ .first = 0x11f02, .last = 0x11f02, .since = .py312 },
    .{ .first = 0x11f04, .last = 0x11f10, .since = .py312 },
    .{ .first = 0x11f12, .last = 0x11f33, .since = .py312 },
    .{ .first = 0x11fb0, .last = 0x11fb0, .since = .py39 },
    .{ .first = 0x12f90, .last = 0x12ff0, .since = .py311 },
    .{ .first = 0x1342f, .last = 0x1342f, .since = .py312 },
    .{ .first = 0x13441, .last = 0x13446, .since = .py312 },
    .{ .first = 0x13460, .last = 0x143fa, .since = .py314 },
    .{ .first = 0x16100, .last = 0x1611d, .since = .py314 },
    .{ .first = 0x16a70, .last = 0x16abe, .since = .py311 },
    .{ .first = 0x16d40, .last = 0x16d6c, .since = .py314 },
    .{ .first = 0x18af3, .last = 0x18cd5, .since = .py39 },
    .{ .first = 0x18cff, .last = 0x18cff, .since = .py314 },
    .{ .first = 0x18d00, .last = 0x18d08, .since = .py39 },
    .{ .first = 0x1aff0, .last = 0x1aff3, .since = .py311 },
    .{ .first = 0x1aff5, .last = 0x1affb, .since = .py311 },
    .{ .first = 0x1affd, .last = 0x1affe, .since = .py311 },
    .{ .first = 0x1b11f, .last = 0x1b122, .since = .py311 },
    .{ .first = 0x1b132, .last = 0x1b132, .since = .py312 },
    .{ .first = 0x1b155, .last = 0x1b155, .since = .py312 },
    .{ .first = 0x1df00, .last = 0x1df1e, .since = .py311 },
    .{ .first = 0x1df25, .last = 0x1df2a, .since = .py312 },
    .{ .first = 0x1e030, .last = 0x1e06d, .since = .py312 },
    .{ .first = 0x1e290, .last = 0x1e2ad, .since = .py311 },
    .{ .first = 0x1e4d0, .last = 0x1e4eb, .since = .py312 },
    .{ .first = 0x1e5d0, .last = 0x1e5ed, .since = .py314 },
    .{ .first = 0x1e5f0, .last = 0x1e5f0, .since = .py314 },
    .{ .first = 0x1e7e0, .last = 0x1e7e6, .since = .py311 },
    .{ .first = 0x1e7e8, .last = 0x1e7eb, .since = .py311 },
    .{ .first = 0x1e7ed, .last = 0x1e7ee, .since = .py311 },
    .{ .first = 0x1e7f0, .last = 0x1e7fe, .since = .py311 },
    .{ .first = 0x2a6d7, .last = 0x2a6dd, .since = .py39 },
    .{ .first = 0x2a6de, .last = 0x2a6df, .since = .py311 },
    .{ .first = 0x2b735, .last = 0x2b738, .since = .py311 },
    .{ .first = 0x2b739, .last = 0x2b739, .since = .py312 },
    .{ .first = 0x2ebf0, .last = 0x2ee5d, .since = .py313 },
    .{ .first = 0x30000, .last = 0x3134a, .since = .py39 },
    .{ .first = 0x31350, .last = 0x323af, .since = .py312 },
};

const continue_added = [_]Range{
    .{ .first = 0x0870, .last = 0x0887, .since = .py311 },
    .{ .first = 0x0889, .last = 0x088e, .since = .py311 },
    .{ .first = 0x0897, .last = 0x0897, .since = .py314 },
    .{ .first = 0x0898, .last = 0x089f, .since = .py311 },
    .{ .first = 0x08b5, .last = 0x08b5, .since = .py311 },
    .{ .first = 0x08be, .last = 0x08c7, .since = .py39 },
    .{ .first = 0x08c8, .last = 0x08d2, .since = .py311 },
    .{ .first = 0x0b55, .last = 0x0b55, .since = .py39 },
    .{ .first = 0x0c3c, .last = 0x0c3c, .since = .py311 },
    .{ .first = 0x0c5d, .last = 0x0c5d, .since = .py311 },
    .{ .first = 0x0cdd, .last = 0x0cdd, .since = .py311 },
    .{ .first = 0x0cf3, .last = 0x0cf3, .since = .py312 },
    .{ .first = 0x0d04, .last = 0x0d04, .since = .py39 },
    .{ .first = 0x0d81, .last = 0x0d81, .since = .py39 },
    .{ .first = 0x0ece, .last = 0x0ece, .since = .py312 },
    .{ .first = 0x170d, .last = 0x170d, .since = .py311 },
    .{ .first = 0x1715, .last = 0x1715, .since = .py311 },
    .{ .first = 0x171f, .last = 0x171f, .since = .py311 },
    .{ .first = 0x180f, .last = 0x180f, .since = .py311 },
    .{ .first = 0x1abf, .last = 0x1ac0, .since = .py39 },
    .{ .first = 0x1ac1, .last = 0x1ace, .since = .py311 },
    .{ .first = 0x1b4c, .last = 0x1b4c, .since = .py311 },
    .{ .first = 0x1c89, .last = 0x1c8a, .since = .py314 },
    .{ .first = 0x1dfa, .last = 0x1dfa, .since = .py311 },
    .{ .first = 0x200c, .last = 0x200d, .since = .py313 },
    .{ .first = 0x2c2f, .last = 0x2c2f, .since = .py311 },
    .{ .first = 0x2c5f, .last = 0x2c5f, .since = .py311 },
    .{ .first = 0x30fb, .last = 0x30fb, .since = .py313 },
    .{ .first = 0x31bb, .last = 0x31bf, .since = .py39 },
    .{ .first = 0x4db6, .last = 0x4dbf, .since = .py39 },
    .{ .first = 0x9ff0, .last = 0x9ffc, .since = .py39 },
    .{ .first = 0x9ffd, .last = 0x9fff, .since = .py311 },
    .{ .first = 0xa7c0, .last = 0xa7c1, .since = .py311 },
    .{ .first = 0xa7c7, .last = 0xa7ca, .since = .py39 },
    .{ .first = 0xa7cb, .last = 0xa7cd, .since = .py314 },
    .{ .first = 0xa7d0, .last = 0xa7d1, .since = .py311 },
    .{ .first = 0xa7d3, .last = 0xa7d3, .since = .py311 },
    .{ .first = 0xa7d5, .last = 0xa7d9, .since = .py311 },
    .{ .first = 0xa7da, .last = 0xa7dc, .since = .py314 },
    .{ .first = 0xa7f2, .last = 0xa7f4, .since = .py311 },
    .{ .first = 0xa7f5, .last = 0xa7f6, .since = .py39 },
    .{ .first = 0xa82c, .last = 0xa82c, .since = .py39 },
    .{ .first = 0xab68, .last = 0xab69, .since = .py39 },
    .{ .first = 0xff65, .last = 0xff65, .since = .py313 },
    .{ .first = 0x10570, .last = 0x1057a, .since = .py311 },
    .{ .first = 0x1057c, .last = 0x1058a, .since = .py311 },
    .{ .first = 0x1058c, .last = 0x10592, .since = .py311 },
    .{ .first = 0x10594, .last = 0x10595, .since = .py311 },
    .{ .first = 0x10597, .last = 0x105a1, .since = .py311 },
    .{ .first = 0x105a3, .last = 0x105b1, .since = .py311 },
    .{ .first = 0x105b3, .last = 0x105b9, .since = .py311 },
    .{ .first = 0x105bb, .last = 0x105bc, .since = .py311 },
    .{ .first = 0x105c0, .last = 0x105f3, .since = .py314 },
    .{ .first = 0x10780, .last = 0x10785, .since = .py311 },
    .{ .first = 0x10787, .last = 0x107b0, .since = .py311 },
    .{ .first = 0x107b2, .last = 0x107ba, .since = .py311 },
    .{ .first = 0x10d40, .last = 0x10d65, .since = .py314 },
    .{ .first = 0x10d69, .last = 0x10d6d, .since = .py314 },
    .{ .first = 0x10d6f, .last = 0x10d85, .since = .py314 },
    .{ .first = 0x10e80, .last = 0x10ea9, .since = .py39 },
    .{ .first = 0x10eab, .last = 0x10eac, .since = .py39 },
    .{ .first = 0x10eb0, .last = 0x10eb1, .since = .py39 },
    .{ .first = 0x10ec2, .last = 0x10ec4, .since = .py314 },
    .{ .first = 0x10efc, .last = 0x10efc, .since = .py314 },
    .{ .first = 0x10efd, .last = 0x10eff, .since = .py312 },
    .{ .first = 0x10f70, .last = 0x10f85, .since = .py311 },
    .{ .first = 0x10fb0, .last = 0x10fc4, .since = .py39 },
    .{ .first = 0x11070, .last = 0x11075, .since = .py311 },
    .{ .first = 0x110c2, .last = 0x110c2, .since = .py311 },
    .{ .first = 0x11147, .last = 0x11147, .since = .py39 },
    .{ .first = 0x111ce, .last = 0x111cf, .since = .py39 },
    .{ .first = 0x1123f, .last = 0x11241, .since = .py312 },
    .{ .first = 0x11380, .last = 0x11389, .since = .py314 },
    .{ .first = 0x1138b, .last = 0x1138b, .since = .py314 },
    .{ .first = 0x1138e, .last = 0x1138e, .since = .py314 },
    .{ .first = 0x11390, .last = 0x113b5, .since = .py314 },
    .{ .first = 0x113b7, .last = 0x113c0, .since = .py314 },
    .{ .first = 0x113c2, .last = 0x113c2, .since = .py314 },
    .{ .first = 0x113c5, .last = 0x113c5, .since = .py314 },
    .{ .first = 0x113c7, .last = 0x113ca, .since = .py314 },
    .{ .first = 0x113cc, .last = 0x113d3, .since = .py314 },
    .{ .first = 0x113e1, .last = 0x113e2, .since = .py314 },
    .{ .first = 0x11460, .last = 0x11461, .since = .py39 },
    .{ .first = 0x116d0, .last = 0x116e3, .since = .py314 },
    .{ .first = 0x11740, .last = 0x11746, .since = .py311 },
    .{ .first = 0x11900, .last = 0x11906, .since = .py39 },
    .{ .first = 0x11909, .last = 0x11909, .since = .py39 },
    .{ .first = 0x1190c, .last = 0x11913, .since = .py39 },
    .{ .first = 0x11915, .last = 0x11916, .since = .py39 },
    .{ .first = 0x11918, .last = 0x11935, .since = .py39 },
    .{ .first = 0x11937, .last = 0x11938, .since = .py39 },
    .{ .first = 0x1193b, .last = 0x11943, .since = .py39 },
    .{ .first = 0x11950, .last = 0x11959, .since = .py39 },
    .{ .first = 0x11ab0, .last = 0x11abf, .since = .py311 },
    .{ .first = 0x11bc0, .last = 0x11be0, .since = .py314 },
    .{ .first = 0x11bf0, .last = 0x11bf9, .since = .py314 },
    .{ .first = 0x11f00, .last = 0x11f10, .since = .py312 },
    .{ .first = 0x11f12, .last = 0x11f3a, .since = .py312 },
    .{ .first = 0x11f3e, .last = 0x11f42, .since = .py312 },
    .{ .first = 0x11f50, .last = 0x11f59, .since = .py312 },
    .{ .first = 0x11f5a, .last = 0x11f5a, .since = .py314 },
    .{ .first = 0x11fb0, .last = 0x11fb0, .since = .py39 },
    .{ .first = 0x12f90, .last = 0x12ff0, .since = .py311 },
    .{ .first = 0x1342f, .last = 0x1342f, .since = .py312 },
    .{ .first = 0x13440, .last = 0x13455, .since = .py312 },
    .{ .first = 0x13460, .last = 0x143fa, .since = .py314 },
    .{ .first = 0x16100, .last = 0x16139, .since = .py314 },
    .{ .first = 0x16a70, .last = 0x16abe, .since = .py311 },
    .{ .first = 0x16ac0, .last = 0x16ac9, .since = .py311 },
    .{ .first = 0x16d40, .last = 0x16d6c, .since = .py314 },
    .{ .first = 0x16d70, .last = 0x16d79, .since = .py314 },
    .{ .first = 0x16fe4, .last = 0x16fe4, .since = .py39 },
    .{ .first = 0x16ff0, .last = 0x16ff1, .since = .py39 },
    .{ .first = 0x18af3, .last = 0x18cd5, .since = .py39 },
    .{ .first = 0x18cff, .last = 0x18cff, .since = .py314 },
    .{ .first = 0x18d00, .last = 0x18d08, .since = .py39 },
    .{ .first = 0x1aff0, .last = 0x1aff3, .since = .py311 },
    .{ .first = 0x1aff5, .last = 0x1affb, .since = .py311 },
    .{ .first = 0x1affd, .last = 0x1affe, .since = .py311 },
    .{ .first = 0x1b11f, .last = 0x1b122, .since = .py311 },
    .{ .first = 0x1b132, .last = 0x1b132, .since = .py312 },
    .{ .first = 0x1b155, .last = 0x1b155, .since = .py312 },
    .{ .first = 0x1ccf0, .last = 0x1ccf9, .since = .py314 },
    .{ .first = 0x1cf00, .last = 0x1cf2d, .since = .py311 },
    .{ .first = 0x1cf30, .last = 0x1cf46, .since = .py311 },
    .{ .first = 0x1df00, .last = 0x1df1e, .since = .py311 },
    .{ .first = 0x1df25, .last = 0x1df2a, .since = .py312 },
    .{ .first = 0x1e030, .last = 0x1e06d, .since = .py312 },
    .{ .first = 0x1e08f, .last = 0x1e08f, .since = .py312 },
    .{ .first = 0x1e290, .last = 0x1e2ae, .since = .py311 },
    .{ .first = 0x1e4d0, .last = 0x1e4f9, .since = .py312 },
    .{ .first = 0x1e5d0, .last = 0x1e5fa, .since = .py314 },
    .{ .first = 0x1e7e0, .last = 0x1e7e6, .since = .py311 },
    .{ .first = 0x1e7e8, .last = 0x1e7eb, .since = .py311 },
    .{ .first = 0x1e7ed, .last = 0x1e7ee, .since = .py311 },
    .{ .first = 0x1e7f0, .last = 0x1e7fe, .since = .py311 },
    .{ .first = 0x1fbf0, .last = 0x1fbf9, .since = .py39 },
    .{ .first = 0x2a6d7, .last = 0x2a6dd, .since = .py39 },
    .{ .first = 0x2a6de, .last = 0x2a6df, .since = .py311 },
    .{ .first = 0x2b735, .last = 0x2b738, .since = .py311 },
    .{ .first = 0x2b739, .last = 0x2b739, .since = .py312 },
    .{ .first = 0x2ebf0, .last = 0x2ee5d, .since = .py313 },
    .{ .first = 0x30000, .last = 0x3134a, .since = .py39 },
    .{ .first = 0x31350, .last = 0x323af, .since = .py312 },
};

comptime {
    @setEvalBranchQuota(4_000);

    assert_ordered(&start_added);
    assert_ordered(&continue_added);
}

pub fn is_start(scalar: u21, version: PythonVersion) bool {
    assert(scalar >= 0x80);
    assert(scalar <= scalar_max);

    if (version == .py315) return unicode.is_xid_start(scalar);
    if (version == .py314) return unicode.is_xid_start_16(scalar);
    if (!unicode.is_xid_start_16(scalar)) return false;

    const since = since_of(&start_added, scalar) orelse return true;
    return version.at_least(since);
}

pub fn is_continue(scalar: u21, version: PythonVersion) bool {
    assert(scalar >= 0x80);
    assert(scalar <= scalar_max);

    if (version == .py315) return unicode.is_xid_continue(scalar);
    if (version == .py314) return unicode.is_xid_continue_16(scalar);
    if (!unicode.is_xid_continue_16(scalar)) return false;

    const since = since_of(&continue_added, scalar) orelse return true;
    return version.at_least(since);
}

fn since_of(ranges: []const Range, scalar: u21) ?PythonVersion {
    assert(ranges.len > 0);
    assert(scalar >= 0x80);
    assert(scalar <= scalar_max);

    const index = std.sort.partitionPoint(Range, ranges, scalar, Range.ends_before);
    if (index >= ranges.len) return null;

    const range = ranges[index];
    if (scalar < range.first) return null;

    assert(scalar >= range.first);
    assert(scalar <= range.last);

    return range.since;
}

fn assert_ordered(ranges: []const Range) void {
    assert(ranges.len > 0);

    for (ranges, 0..) |range, index| {
        assert(range.first >= 0x80);
        assert(range.first <= range.last);
        assert(range.last <= scalar_max);
        assert(range.since != .py38);
        assert(range.since != .py315);

        if (index > 0) assert(ranges[index - 1].last < range.first);
    }
}
