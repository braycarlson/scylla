const std = @import("std");
const assert = std.debug.assert;
const Category = @import("astgen_error.zig").Category;
const ContainerKind = @import("astgen_error.zig").ContainerKind;
const Kind = @import("kind.zig").Kind;
const Layout = @import("astgen_error.zig").Layout;
const StaticRef = @import("astgen_literal.zig").StaticRef;
const TreeType = @import("../tree.zig").TreeType;
const astgen_types = @import("astgen_types.zig");
const EntryDetail = astgen_types.EntryDetail;
const EntryFlags = astgen_types.EntryFlags;
const EntryTag = astgen_types.EntryTag;
const FrameFlags = astgen_types.FrameFlags;
const Item = astgen_types.Item;
const Location = astgen_types.Location;
const Mode = astgen_types.Mode;
const PlanFlags = astgen_types.PlanFlags;
const Procedure = astgen_types.Procedure;
const Purpose = astgen_types.Purpose;
const Tree = TreeType(Kind);

pub const Entry = struct {
    data: u32,
    detail: EntryDetail,
    parent: u32,
    depth: u16,
    flags: EntryFlags,
    namespaces: u16,
    tag: EntryTag,

    pub fn result_of(entry: *const Entry) Result {
        assert(entry.tag == .generate);

        return .{
            .location = entry.detail.generate.location,
            .owner = entry.detail.generate.owner,
            .purpose = entry.detail.generate.purpose,
        };
    }
};

pub const Frame = struct {
    auxiliary: u32,
    cursor: u32,
    extra: u32,
    gens_base: u32,
    index: u32,
    inner: Plan,
    limit: u32,
    mark_bindings: u32,
    mark_entries: u32,
    mark_gens: u32,
    node: u32,
    plan: Plan,
    flags: FrameFlags,
    procedure: Procedure,
    stage: u8,
    variant: u8,
};

pub const Plan = struct {
    enclosing: u32,
    generate: u32,
    head: u32,
    reachable: u32,
    result: Result,
    depth: u16,
    flags: PlanFlags,
    mode: Mode,
};

pub const Result = struct {
    location: Location,
    owner: u32,
    purpose: Purpose,

    pub fn of(location: Location) Result {
        assert(location != .destructure);

        const result: Result = .{ .location = location, .owner = none, .purpose = .none };

        assert(result.purpose == .none);

        return result;
    }

    pub fn branch(result: Result) Result {
        assert(result.location != .destructure or result.owner != none);

        return switch (result.location) {
            .coerced => .{
                .location = .typed,
                .owner = none,
                .purpose = result.purpose,
            },
            .discard => of(.discard),
            .inferred_pointer => .{
                .location = .none,
                .owner = none,
                .purpose = result.purpose,
            },
            .destructure,
            .none,
            .pointer,
            .reference,
            .reference_constant,
            .reference_typed,
            .typed,
            => result,
        };
    }

    pub fn has_type(result: Result) bool {
        assert(result.location != .destructure or result.owner != none);

        return switch (result.location) {
            .coerced, .pointer, .reference_typed, .typed => true,
            .destructure,
            .discard,
            .inferred_pointer,
            .none,
            .reference,
            .reference_constant,
            => false,
        };
    }

    pub fn object(result: Result) Result {
        assert(result.location != .destructure or result.owner != none);

        const location: Location = switch (result.location) {
            .reference, .reference_typed => .reference,
            .coerced,
            .destructure,
            .discard,
            .inferred_pointer,
            .none,
            .pointer,
            .reference_constant,
            .typed,
            => .reference_constant,
        };

        assert(location == .reference or location == .reference_constant);

        return of(location);
    }

    pub fn operand(result: Result) Result {
        assert(result.location != .destructure or result.owner != none);

        if (result.referenced()) return result.object();
        if (result.location == .destructure) return of(.none);

        return .{ .location = .none, .owner = result.owner, .purpose = .none };
    }

    pub fn passes(result: Result) bool {
        assert(result.location != .destructure or result.owner != none);

        return result.location == .none or result.location == .coerced;
    }

    pub fn referenced(result: Result) bool {
        assert(result.location != .destructure or result.owner != none);

        return switch (result.location) {
            .reference, .reference_constant, .reference_typed => true,
            .coerced,
            .destructure,
            .discard,
            .inferred_pointer,
            .none,
            .pointer,
            .typed,
            => false,
        };
    }

    pub fn type_only(result: Result) Result {
        assert(result.location != .destructure or result.owner != none);

        const location: Location = if (result.has_type()) .coerced else .none;
        const held: Result = .{
            .location = location,
            .owner = none,
            .purpose = result.purpose,
        };

        assert(held.location != .destructure);

        return held;
    }
};

pub const Items = struct {
    child: u32,
    raw: []const Kind,
    token: u32,
    token_end: u32,
    tree: *const Tree,

    pub fn count_max(items: *const Items) u32 {
        assert(items.token <= items.token_end);

        const count = (items.token_end - items.token) +| items.tree.count() +| 1;

        assert(count > items.token_end - items.token);

        return count;
    }

    pub fn next(items: *Items) ?Item {
        const boundary = if (items.child == none)
            items.token_end
        else
            items.tree.at(items.child).token_start;

        assert(boundary <= items.raw.len);

        while (items.token < boundary) {
            const token = items.token;

            items.token += 1;

            if (!is_trivia(items.raw[token])) return .{ .token = token };
        }

        if (items.child == none) return null;

        const child = items.child;
        const held = items.tree.at(child);

        items.token = @max(items.token, held.token_end);
        items.child = held.sibling_next;

        return .{ .node = child };
    }
};

pub const ContainerShape = struct {
    argument: u32,
    enum_token: u32,
    kind: ContainerKind,
    layout: ?Layout,
    layout_token: u32,

    pub fn explicit(shape: ContainerShape) bool {
        assert(shape.kind == .@"union");
        assert(shape.layout != .@"extern" or shape.argument == none);

        return shape.layout == null and shape.argument != none;
    }

    pub fn tagged(shape: ContainerShape) bool {
        assert(shape.kind == .@"union");

        return shape.explicit() or shape.enum_token != none;
    }
};

pub const Declaration = struct {
    address_space: u32,
    alignment: u32,
    annotation: u32,
    comptime_token: u32,
    constant: bool,
    extern_token: u32,
    initializer: u32,
    library: u32,
    mutability: u32,
    name: u32,
    section: u32,
    threadlocal_token: u32,

    pub fn category(declaration: *const Declaration) Category {
        assert(declaration.mutability != none);
        assert(declaration.name != none);

        if (declaration.constant) return .local_constant;

        return .local_variable;
    }
};

pub const Parameter = struct {
    anytype_token: u32,
    child: u32,
    closed: bool,
    name: u32,
    noalias_token: u32,
    token: u32,
    type_node: u32,
    variadic_token: u32,

    pub fn is_empty(parameter: *const Parameter) bool {
        const typed = parameter.type_node != none or parameter.anytype_token != none;

        return parameter.name == none and !typed and parameter.variadic_token == none;
    }
};

pub const instruction_static_base: u32 = none - instruction_static_count;
pub const instruction_stride: u32 = 8;
const instruction_static_count: u32 = 256;
const none: u32 = std.math.maxInt(u32);

pub fn instruction_static(static_reference: StaticRef) u32 {
    assert(static_reference != .none);

    const instruction = instruction_static_base + @backingInt(static_reference);

    assert(instruction < none);

    return instruction;
}

pub fn static_reference_of(instruction: u32) StaticRef {
    assert(instruction >= instruction_static_base);
    assert(instruction < none);

    return @fromBackingInt(@intCast(instruction - instruction_static_base));
}

pub fn instruction_reference(instruction: u32) u32 {
    assert(instruction == none or instruction < instruction_static_base);

    if (instruction == none) return none;

    const depth = instruction % instruction_stride;

    assert(depth < instruction_stride);

    if (depth == instruction_stride - 1) return none;

    return instruction + 1;
}

pub fn is_trivia(kind: Kind) bool {
    return kind == .comment or kind == .doc_comment;
}
