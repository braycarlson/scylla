const std = @import("std");
const assert = std.debug.assert;

pub const Trait = enum {
    any,
    as_mut,
    as_reference,
    borrow,
    borrow_mut,
    buffered_read,
    clone,
    debug,
    deref,
    deref_mut,
    display,
    double_ended_iterator,
    @"error",
    exact_size_iterator,
    future,
    hash,
    hasher,
    into,
    iterator,
    ord,
    partial_eq,
    partial_ord,
    read,
    seek,
    to_owned,
    to_string,
    try_into,
    write,

    pub const Set = std.EnumSet(Trait);

    pub fn bound(held: Trait) Trait {
        const result: Trait = switch (held) {
            .to_owned => .clone,
            .to_string => .display,
            else => held,
        };

        assert(result != .to_owned);
        assert(result != .to_string);

        return result;
    }

    pub fn declares(held: Trait, method: []const u8) bool {
        assert(method.len > 0);

        for (held.methods()) |name| {
            assert(name.len > 0);

            if (std.mem.eql(u8, name, method)) return true;
        }

        return false;
    }

    pub fn is_prelude(held: Trait) bool {
        return switch (held) {
            .as_mut,
            .as_reference,
            .clone,
            .double_ended_iterator,
            .exact_size_iterator,
            .into,
            .iterator,
            .ord,
            .partial_eq,
            .partial_ord,
            .to_owned,
            .to_string,
            .try_into,
            => true,
            .any,
            .borrow,
            .borrow_mut,
            .buffered_read,
            .debug,
            .deref,
            .deref_mut,
            .display,
            .@"error",
            .future,
            .hash,
            .hasher,
            .read,
            .seek,
            .write,
            => false,
        };
    }

    pub fn methods(held: Trait) []const []const u8 {
        const names: []const []const u8 = switch (held) {
            .any => &.{"type_id"},
            .as_mut => &.{"as_mut"},
            .as_reference => &.{"as_ref"},
            .borrow => &.{"borrow"},
            .borrow_mut => &.{"borrow_mut"},
            .buffered_read => &methods_buffered_read,
            .clone => &.{ "clone", "clone_from" },
            .debug, .display => &.{"fmt"},
            .deref => &.{"deref"},
            .deref_mut => &.{"deref_mut"},
            .double_ended_iterator => &methods_double_ended_iterator,
            .@"error" => &.{ "cause", "description", "source" },
            .exact_size_iterator => &.{"len"},
            .future => &.{"into_future"},
            .hash => &.{"hash"},
            .hasher => &methods_hasher,
            .into => &.{"into"},
            .iterator => &methods_iterator,
            .ord => &.{ "clamp", "cmp", "max", "min" },
            .partial_eq => &.{ "eq", "ne" },
            .partial_ord => &.{ "ge", "gt", "le", "lt", "partial_cmp" },
            .read => &methods_read,
            .seek => &.{ "rewind", "seek", "seek_relative", "stream_position" },
            .to_owned => &.{ "clone_into", "to_owned" },
            .to_string => &.{"to_string"},
            .try_into => &.{"try_into"},
            .write => &methods_write,
        };

        assert(names.len > 0);
        assert(names[0].len > 0);

        return names;
    }

    pub fn module(held: Trait) []const u8 {
        const name: []const u8 = switch (held) {
            .any => "any",
            .borrow, .borrow_mut, .to_owned => "borrow",
            .buffered_read, .read, .seek, .write => "io",
            .as_mut, .as_reference, .into, .try_into => "convert",
            .clone => "clone",
            .debug, .display => "fmt",
            .deref, .deref_mut => "ops",
            .double_ended_iterator, .exact_size_iterator, .iterator => "iter",
            .@"error" => "error",
            .future => "future",
            .hash, .hasher => "hash",
            .ord, .partial_eq, .partial_ord => "cmp",
            .to_string => "string",
        };

        assert(name.len > 0);
        assert(std.ascii.isLower(name[0]));

        return name;
    }

    pub fn spelled(held: Trait) []const u8 {
        const name: []const u8 = switch (held) {
            .any => "Any",
            .as_mut => "AsMut",
            .as_reference => "AsRef",
            .borrow => "Borrow",
            .borrow_mut => "BorrowMut",
            .buffered_read => "BufRead",
            .clone => "Clone",
            .debug => "Debug",
            .deref => "Deref",
            .deref_mut => "DerefMut",
            .display => "Display",
            .double_ended_iterator => "DoubleEndedIterator",
            .@"error" => "Error",
            .exact_size_iterator => "ExactSizeIterator",
            .future => "Future",
            .hash => "Hash",
            .hasher => "Hasher",
            .into => "Into",
            .iterator => "Iterator",
            .ord => "Ord",
            .partial_eq => "PartialEq",
            .partial_ord => "PartialOrd",
            .read => "Read",
            .seek => "Seek",
            .to_owned => "ToOwned",
            .to_string => "ToString",
            .try_into => "TryInto",
            .write => "Write",
        };

        assert(name.len > 0);
        assert(std.ascii.isUpper(name[0]));

        return name;
    }
};

pub const Yield = enum {
    inner,
    itself,
    other,
};

pub const Claim = union(enum) {
    inherent: Yield,
    trait: Trait,

    pub fn yields(claim: Claim) Yield {
        return switch (claim) {
            .inherent => |held| held,
            .trait => |held| switch (held) {
                .as_mut, .as_reference, .deref, .deref_mut => .inner,
                .clone, .to_owned => .itself,
                else => .other,
            },
        };
    }
};

const Method = struct {
    name: []const u8,
    yields: Yield,
};

pub const Wrapper = struct {
    always: Trait.Set,
    inherent: []const Method = &.{},
    name: []const u8,
    when: Trait.Set,

    pub fn claim_after(wrapper: *const Wrapper, method: []const u8, trait: Trait) ?Claim {
        assert(method.len > 0);
        assert(wrapper.name.len > 0);

        return wrapper.claim_from(method, @as(u32, @backingInt(trait)) + 1);
    }

    fn claim_from(wrapper: *const Wrapper, method: []const u8, first: u32) ?Claim {
        assert(method.len > 0);
        assert(first <= std.enums.values(Trait).len);

        const reached = wrapper.always.unionWith(wrapper.when);

        for (std.enums.values(Trait)) |held| {
            if (@backingInt(held) < first) continue;
            if (!reached.contains(held)) continue;
            if (held.declares(method)) return .{ .trait = held };
        }

        return null;
    }

    pub fn claim_of(wrapper: *const Wrapper, method: []const u8) ?Claim {
        assert(method.len > 0);
        assert(wrapper.name.len > 0);

        for (wrapper.inherent) |held| {
            if (std.mem.eql(u8, held.name, method)) return .{ .inherent = held.yields };
        }

        return wrapper.claim_from(method, 0);
    }
};

pub const Pointer = enum {
    box,
    reference,
    reference_mut,
    shared,

    pub fn pinned(pointer: Pointer) *const Wrapper {
        const wrapper = switch (pointer) {
            .box => &pin_box,
            .reference => &pin_reference,
            .reference_mut => &pin_reference_mut,
            .shared => &pin_shared,
        };

        assert(std.mem.eql(u8, wrapper.name, "Pin"));
        assert(wrapper.inherent.len > 0);

        return wrapper;
    }
};

const always_all: Trait.Set = .initMany(&.{
    .any,
    .borrow,
    .borrow_mut,
    .deref,
    .into,
    .try_into,
});

const compares: Trait.Set = .initMany(&.{ .hash, .ord, .partial_eq, .partial_ord });
const copies: Trait.Set = .initMany(&.{ .clone, .to_owned });
const prints: Trait.Set = .initMany(&.{ .debug, .display, .to_string });

const forwards: Trait.Set = .initMany(&.{
    .buffered_read,
    .double_ended_iterator,
    .@"error",
    .exact_size_iterator,
    .future,
    .hasher,
    .iterator,
    .read,
    .seek,
    .write,
});

const pin_methods_mut = [_]Method{
    .{ .name = "as_mut", .yields = .inner },
    .{ .name = "as_ref", .yields = .inner },
    .{ .name = "set", .yields = .other },
};

const pin_box: Wrapper = .{
    .always = always_all.unionWith(.initOne(.deref_mut)),
    .inherent = &pin_methods_mut,
    .name = "Pin",
    .when = compares.unionWith(copies).unionWith(prints),
};

const pin_reference: Wrapper = .{
    .always = always_all.unionWith(copies),
    .inherent = &.{
        .{ .name = "as_ref", .yields = .inner },
        .{ .name = "get_ref", .yields = .inner },
        .{ .name = "map_unchecked", .yields = .other },
    },
    .name = "Pin",
    .when = compares.unionWith(prints),
};

const pin_reference_mut: Wrapper = .{
    .always = always_all.unionWith(.initOne(.deref_mut)),
    .inherent = &(pin_methods_mut ++ [_]Method{
        .{ .name = "get_mut", .yields = .inner },
        .{ .name = "get_unchecked_mut", .yields = .inner },
        .{ .name = "into_ref", .yields = .inner },
        .{ .name = "map_unchecked_mut", .yields = .other },
    }),
    .name = "Pin",
    .when = compares.unionWith(prints),
};

const pin_shared: Wrapper = .{
    .always = always_all.unionWith(copies),
    .inherent = &.{.{ .name = "as_ref", .yields = .inner }},
    .name = "Pin",
    .when = compares.unionWith(prints),
};

const wrappers = [_]Wrapper{
    .{
        .always = always_all.unionWith(copies).unionWith(.initOne(.as_reference)),
        .name = "Arc",
        .when = compares.unionWith(prints).unionWith(.initOne(.@"error")),
    },
    .{
        .always = always_all.unionWith(.initMany(&.{ .as_mut, .as_reference, .deref_mut })),
        .name = "Box",
        .when = compares.unionWith(copies).unionWith(prints).unionWith(forwards),
    },
    .{
        .always = always_all.unionWith(copies).unionWith(.initOne(.as_reference)),
        .inherent = &.{
            .{ .name = "into_owned", .yields = .inner },
            .{ .name = "to_mut", .yields = .inner },
        },
        .name = "Cow",
        .when = compares.unionWith(prints),
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "LazyCell",
        .when = .initOne(.debug),
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "LazyLock",
        .when = .initOne(.debug),
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "ManuallyDrop",
        .when = compares.unionWith(copies).unionWith(.initOne(.debug)),
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "MutexGuard",
        .when = prints,
    },
    .{
        .always = always_all.unionWith(copies).unionWith(.initOne(.as_reference)),
        .name = "Rc",
        .when = compares.unionWith(prints),
    },
    .{
        .always = always_all,
        .name = "Ref",
        .when = prints,
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "RefMut",
        .when = prints,
    },
    .{
        .always = always_all,
        .name = "RwLockReadGuard",
        .when = prints,
    },
    .{
        .always = always_all.unionWith(.initOne(.deref_mut)),
        .name = "RwLockWriteGuard",
        .when = prints,
    },
};

const methods_buffered_read = [_][]const u8{
    "consume",
    "fill_buf",
    "lines",
    "read_line",
    "read_until",
    "skip_until",
    "split",
};

const methods_double_ended_iterator = [_][]const u8{
    "next_back",
    "nth_back",
    "rfind",
    "rfold",
    "try_rfold",
};

const methods_hasher = [_][]const u8{
    "finish",
    "write",
    "write_i128",
    "write_i16",
    "write_i32",
    "write_i64",
    "write_i8",
    "write_isize",
    "write_u128",
    "write_u16",
    "write_u32",
    "write_u64",
    "write_u8",
    "write_usize",
};

const methods_iterator = [_][]const u8{
    "all",
    "any",
    "by_ref",
    "chain",
    "cloned",
    "cmp",
    "collect",
    "copied",
    "count",
    "cycle",
    "enumerate",
    "eq",
    "filter",
    "filter_map",
    "find",
    "find_map",
    "flat_map",
    "flatten",
    "fold",
    "for_each",
    "fuse",
    "ge",
    "gt",
    "inspect",
    "into_iter",
    "is_sorted",
    "is_sorted_by",
    "is_sorted_by_key",
    "last",
    "le",
    "lt",
    "map",
    "map_while",
    "max",
    "max_by",
    "max_by_key",
    "min",
    "min_by",
    "min_by_key",
    "ne",
    "next",
    "nth",
    "partial_cmp",
    "partition",
    "peekable",
    "position",
    "product",
    "reduce",
    "rev",
    "rposition",
    "scan",
    "size_hint",
    "skip",
    "skip_while",
    "step_by",
    "sum",
    "take",
    "take_while",
    "try_fold",
    "try_for_each",
    "unzip",
    "zip",
};

const methods_read = [_][]const u8{
    "by_ref",
    "bytes",
    "chain",
    "read",
    "read_exact",
    "read_to_end",
    "read_to_string",
    "read_vectored",
    "take",
};

const methods_write = [_][]const u8{
    "by_ref",
    "flush",
    "write",
    "write_all",
    "write_fmt",
    "write_vectored",
};

pub fn trait_of(name: []const u8) ?Trait {
    assert(name.len <= std.math.maxInt(u32));

    for (std.enums.values(Trait)) |held| {
        if (std.mem.eql(u8, held.spelled(), name)) return held;
    }

    return null;
}

pub fn wrapper_of(name: []const u8) ?*const Wrapper {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    for (&wrappers) |*held| {
        if (std.mem.eql(u8, held.name, name)) return held;
    }

    return null;
}

test "each wrapper claims the methods rustc finds on it before it derefs" {
    const box = wrapper_of("Box").?;
    const reference_counted = wrapper_of("Rc").?;

    try std.testing.expectEqual(Claim{ .trait = .clone }, reference_counted.claim_of("clone").?);
    try std.testing.expect(reference_counted.always.contains(.clone));
    try std.testing.expect(!box.always.contains(.clone));
    try std.testing.expect(box.when.contains(.clone));
    try std.testing.expectEqual(null, reference_counted.claim_of("as_mut"));
    try std.testing.expectEqual(Claim{ .trait = .as_mut }, box.claim_of("as_mut").?);
    try std.testing.expectEqual(null, reference_counted.claim_of("next"));
    try std.testing.expectEqual(Claim{ .trait = .iterator }, box.claim_of("next").?);

    const guard = wrapper_of("MutexGuard").?;

    try std.testing.expectEqual(null, guard.claim_of("clone"));
    try std.testing.expectEqual(null, guard.claim_of("eq"));
    try std.testing.expectEqual(null, reference_counted.claim_of("walk"));
    try std.testing.expectEqual(null, wrapper_of("Weak"));
    try std.testing.expectEqual(null, wrapper_of("Vec"));
}

test "a pinned pointer claims the methods of its pointer kind" {
    const boxed = Pointer.box.pinned();
    const shared = Pointer.shared.pinned();
    const reference = Pointer.reference.pinned();
    const reference_mut = Pointer.reference_mut.pinned();

    try std.testing.expectEqual(Claim{ .inherent = .inner }, boxed.claim_of("as_mut").?);
    try std.testing.expectEqual(null, shared.claim_of("as_mut"));
    try std.testing.expectEqual(null, reference_mut.claim_of("clone"));
    try std.testing.expect(reference.always.contains(.clone));
    try std.testing.expectEqual(null, reference_mut.claim_of("poll"));
    try std.testing.expectEqual(Claim{ .inherent = .inner }, reference_mut.claim_of("get_mut").?);
}

test "a second trait with the same method name is offered after the first" {
    const box = wrapper_of("Box").?;
    const first = box.claim_of("fmt").?;
    const second = box.claim_after("fmt", first.trait).?;

    try std.testing.expectEqual(Trait.debug, first.trait);
    try std.testing.expectEqual(Trait.display, second.trait);
    try std.testing.expectEqual(null, box.claim_after("fmt", second.trait));
}
