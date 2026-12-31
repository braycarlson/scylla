const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const FrontView = @import("../view.zig").View;
const Kind = @import("../rust.zig").Kind;
const RustView = @import("../rust.zig").View;
const Span = @import("../../stdx.zig").bounded.Span;
const calls_module = @import("../calls.zig");
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const prelude = @import("../rust.zig").prelude;
const rust = @import("rust.zig");
const rust_fragment = @import("rust_fragment.zig");
const rust_library = @import("rust_library.zig");
const rust_semantic = @import("../rust.zig").semantic;
const scan = @import("../../text.zig").scan;

const Climb = struct {
    name: Span,
    root: Span,
};

pub const Found = struct {
    item: Named,
    segment: ?u32 = null,
    tail: ?u32 = null,

    const unknown: Found = .{ .item = .unknown };

    fn at(item: *const Named, options: struct { count: u32, segment: u32 }) Found {
        assert(options.segment < options.count);
        assert(options.count <= segments_max);

        const next = options.segment + 1;

        return .{
            .item = item.*,
            .segment = options.segment,
            .tail = if (next < options.count)
                next
            else
                null,
        };
    }
};

const Import = struct {
    index: u32 = 0,
    name: ?Span = null,

    fn place_in(import: *const Import, names: *const Names, segments: *const Segments) ?u32 {
        assert(import.index < segments.count);
        assert(names.count > 0);

        if (import.name == null) return names.upper_first();

        const after = segments.count - 1 - import.index;
        if (after >= names.count) return null;

        const place = names.count - 1 - after;

        assert(place < names.count);

        return place;
    }
};

pub const Library = struct {
    module: []const u8,
    name: []const u8,

    pub fn identity(library: *const Library) u32 {
        assert(library.name.len > 0);
        assert(rust_library.namesakes.len > 0);

        return if (is_namesake(library.name)) library.place() else hash_of(library.name, true);
    }

    pub fn of(spelled: []const u8) Library {
        assert(spelled.len > 0);
        assert(spelled.len <= text_bytes_max);

        const split = std.mem.findLast(u8, spelled, "::") orelse {
            return .{ .module = "", .name = spelled };
        };

        return .{ .module = spelled[0..split], .name = spelled[split + 2 ..] };
    }

    pub fn trait_identity(library: *const Library) u32 {
        assert(library.name.len > 0);
        assert(rust_library.traits.len > 0);

        for (&rust_library.traits) |*held| {
            if (!std.mem.eql(u8, held.name, library.name)) continue;

            const is_same = library.module.len == 0 or
                std.mem.eql(u8, held.module, library.module);
            if (!is_same) return library.place();
        }

        return hash_of(library.name, true);
    }

    pub fn trait(library: *const Library) ?*const rust_library.Trait {
        assert(library.name.len > 0);
        assert(rust_library.traits.len > 0);

        for (&rust_library.traits) |*held| {
            if (!std.mem.eql(u8, held.name, library.name)) continue;
            if (library.module.len == 0) return if (held.is_prelude) held else null;
            return if (std.mem.eql(u8, held.module, library.module)) held else null;
        }

        return null;
    }

    fn place(library: *const Library) u32 {
        assert(library.name.len > 0);
        assert(library.module.len <= text_bytes_max);

        var hasher: std.hash.Wyhash = .init(1);

        hasher.update(library.module);
        hasher.update("::");
        hasher.update(library.name);

        return @truncate(hasher.final());
    }
};

pub const Named = union(enum) {
    declared: u32,
    foreign: u32,
    itself,
    library: Library,
    primitive: Primitive,
    unknown,
};

const Names = struct {
    count: u32 = 0,
    list: [names_max][]const u8 = undefined,

    fn forward_at(names: *const Names, index: u32) []const u8 {
        assert(index < names.count);
        assert(names.count <= names_max);

        return names.list[names.count - 1 - index];
    }

    fn is_library(names: *const Names) bool {
        assert(names.count > 0);
        assert(names.count <= names_max);

        return scan.word_in(&.{ "alloc", "core", "std" }, names.forward_at(0));
    }

    fn push(names: *Names, text: []const u8) bool {
        assert(text.len > 0);
        assert(names.count <= names_max);

        if (names.count == names_max) return false;

        names.list[names.count] = bare_of(text);
        names.count += 1;

        return true;
    }

    fn upper_first(names: *const Names) ?u32 {
        assert(names.count > 0);
        assert(names.count <= names_max);

        for (0..names.count) |forward| {
            const index: u32 = @intCast(forward);
            if (std.ascii.isUpper(names.forward_at(index)[0])) return index;
        }

        return null;
    }
};

pub const Primitive = enum(u8) {
    bool,
    char,
    f128,
    f16,
    f32,
    f64,
    i128,
    i16,
    i32,
    i64,
    i8,
    isize,
    str,
    u128,
    u16,
    u32,
    u64,
    u8,
    usize,

    pub fn family(primitive: Primitive) []const u8 {
        assert(@backingInt(primitive) <= @backingInt(Primitive.usize));

        return switch (primitive) {
            .bool => "bool",
            .char => "char",
            .f128, .f16, .f32, .f64 => "float",
            .str => "str",
            else => "integer",
        };
    }

    pub fn is_float(primitive: Primitive) bool {
        assert(@backingInt(primitive) <= @backingInt(Primitive.usize));

        return switch (primitive) {
            .f128, .f16, .f32, .f64 => true,
            else => false,
        };
    }

    pub fn is_integer(primitive: Primitive) bool {
        assert(@backingInt(primitive) <= @backingInt(Primitive.usize));

        return switch (primitive) {
            .bool, .char, .f128, .f16, .f32, .f64, .str => false,
            else => true,
        };
    }

    pub fn of(text: []const u8) ?Primitive {
        assert(text.len > 0);
        assert(primitive_bytes_max < text_bytes_max);

        if (text.len > primitive_bytes_max) return null;
        return std.meta.stringToEnum(Primitive, text);
    }
};

pub const Segments = struct {
    count: u32 = 0,
    list: [segments_max]RustView = undefined,

    pub fn of(path: RustView) ?Segments {
        assert(path.kind() == .path);
        assert(path.index() < path.tree.count());

        if (path.token_start() == path.token_end()) return null;

        var segments: Segments = .{};
        var held = path.children_of(.path_segment);

        for (&segments.list) |*slot| {
            slot.* = held.next() orelse return if (segments.count > 0) segments else null;
            segments.count += 1;
        }

        return if (held.next() == null) segments else null;
    }

    pub fn name_at(segments: *const Segments, index: u32) ?Span {
        assert(index < segments.count);
        assert(segments.count <= segments_max);

        return (name_of(segments.list[index], .ident) orelse return null).span();
    }
};

pub const Wanted = enum {
    type,
    value,
};

const imports_max: u32 = 16;
const names_max: u32 = 32;
const primitive_bytes_max: u32 = 5;
const segments_max: u32 = calls_module.rust_path_segments_max;
const text_bytes_max: u32 = 1024;

pub fn bare_of(text: []const u8) []const u8 {
    assert(text.len > 0);

    const bare = std.mem.cutPrefix(u8, text, "r#") orelse text;

    assert(bare.len <= text.len);

    return bare;
}

pub fn binding_of(front: *const Front, path: RustView) ?u32 {
    assert(path.kind() == .path);
    assert(path.index() >= front.node_count());

    const segments = Segments.of(path) orelse return null;
    const is_plain = segments.count == 1 and path.raw[path.token_start()] != .colon_colon;
    if (!is_plain) return null;

    const name = segments.name_at(0) orelse return null;
    const local = rust_fragment.local_of(front, path, name.text(front.source));
    if (local != .absent) return null;

    return rust.declared_from(front, &.{
        .is_qualified = false,
        .name = name,
        .node = rust_fragment.origin_of(front, path).index(),
        .wanted = .value,
    });
}

pub fn found_of(front: *const Front, path: RustView, wanted: Wanted) Found {
    assert(front.language == .rust);
    assert(path.kind() == .path);

    const segments = Segments.of(path) orelse return .unknown;
    const first = segments.name_at(0) orelse return .unknown;
    const text = first.text(front.source);

    if (scan.word_in(&.{"Self"}, text)) {
        return .at(&.itself, .{ .count = segments.count, .segment = 0 });
    }

    if (path.raw[path.token_start()] == .colon_colon) {
        return outer_of(front, &segments, .{ .index = 0 });
    }

    if (scan.word_in(&.{ "crate", "self", "super" }, text)) {
        if (segments.count == 1) return .at(&.itself, .{ .count = segments.count, .segment = 0 });
        return within_of(front, path, &segments, wanted);
    }

    if (path.index() >= front.node_count()) {
        const is_whole = segments.count == 1 and wanted == .value;

        switch (rust_fragment.local_of(front, path, text)) {
            .absent => {},
            .hidden => return .unknown,
            .pattern => |node| if (is_whole) return .at(&.{ .declared = node }, .{
                .count = 1,
                .segment = 0,
            }),
        }
    }

    const bound = declared_name_of(front, path, .{
        .is_qualified = segments.count > 1,
        .name = first,
        .wanted = if (wanted == .value) .value else .type,
    }) orelse return outer_of(front, &segments, .{ .index = 0 });
    const declared = named_at(front, bound) orelse return .unknown;

    switch (declared.kind()) {
        .item_mod => return within_of(front, path, &segments, wanted),
        .item_extern_crate, .use_name, .use_path, .use_rename => {
            if (twin_of(front, first)) |twin| {
                return .at(&.{ .declared = twin.index() }, .{
                    .count = segments.count,
                    .segment = 0,
                });
            }

            return outer_of(front, &segments, .{ .name = bound });
        },
        else => return .at(&.{ .declared = declared.index() }, .{
            .count = segments.count,
            .segment = 0,
        }),
    }
}

pub fn hash_of(text: []const u8, is_library: bool) u32 {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    const seed: u64 = if (is_library) 1 else 0;
    const hash: u32 = @truncate(std.hash.Wyhash.hash(seed, bare_of(text)));

    return @max(hash, 1);
}

pub fn is_namesake(name: []const u8) bool {
    assert(name.len > 0);
    assert(rust_library.namesakes.len > 0);

    return std.sort.binarySearch(
        []const u8,
        &rust_library.namesakes,
        name,
        text_order,
    ) != null;
}

pub fn library_macro_of(front: *const Front, path: RustView) ?[]const u8 {
    assert(front.language == .rust);
    assert(path.kind() == .path);

    const segments = Segments.of(path) orelse return null;
    const last = segments.name_at(segments.count - 1) orelse return null;
    const text = bare_of(last.text(front.source));

    if (segments.count > 1) {
        return switch (found_of(front, path, .value).item) {
            .library => |library| if (std.mem.eql(u8, library.name, text)) text else null,
            else => null,
        };
    }

    const bound = declared_name_of(front, path, .{
        .is_qualified = false,
        .name = last,
        .wanted = .macro,
    }) orelse return if (prelude.macro_origin(text) == null) null else text;

    var names: Names = .{};
    if (!climbed(front, &names, bound)) return null;

    return if (names.is_library()) names.list[0] else null;
}

pub fn name_of(view: RustView, kind: Kind) ?RustView {
    assert(kind == .ident or kind == .index or kind == .lifetime);
    assert(view.index() < view.tree.count());

    const name = view.child_first_of(kind) orelse return null;
    const is_empty = name.token_start() == name.token_end();

    return if (is_empty) null else name;
}

fn climbed(front: *const Front, names: *Names, start: Span) bool {
    assert(front.language == .rust);
    assert(start.end() <= front.source.len);

    var name = start;

    for (0..imports_max) |_| {
        const held = named_at(front, name) orelse return false;

        switch (held.kind()) {
            .use_name, .use_path, .use_rename => {},
            else => return names.push(name.text(front.source)),
        }

        const imported = name_of(held, .ident) orelse return false;
        var root = imported.span();
        var is_itself = std.mem.eql(u8, root.text(front.source), "self");
        var current = held;

        for (0..frame_depth_max) |_| {
            current = current.parent() orelse return false;

            switch (current.kind()) {
                .item_use => break,
                .use_path => {
                    const is_full = !is_itself and !names.push(root.text(front.source));
                    if (is_full) return false;

                    is_itself = false;
                    root = (name_of(current, .ident) orelse return false).span();
                },
                else => {},
            }
        }

        const text = root.text(front.source);

        if (scan.word_in(&.{ "crate", "self", "super" }, text)) {
            const step: Climb = .{ .name = name, .root = root };

            name = module_import_of(front, names, current, &step) orelse return names.push(text);
            continue;
        }

        const bound = calls_module.declaring_view_of(front, root) orelse {
            return !is_itself and names.push(text);
        };

        if (bound.name.offset == name.offset) return names.push(root.text(front.source));

        name = bound.name;
    }

    return false;
}

fn declared_name_of(
    front: *const Front,
    path: RustView,
    written: struct {
        is_qualified: bool,
        name: Span,
        wanted: @FieldType(rust_semantic.Written, "wanted"),
    },
) ?Span {
    assert(front.language == .rust);
    assert(path.index() < path.tree.count());
    assert(written.name.length > 0);

    if (path.index() < front.node_count()) {
        return (calls_module.declaring_view_of(front, written.name) orelse return null).name;
    }

    const binding = rust.declared_from(front, &.{
        .is_qualified = written.is_qualified,
        .name = written.name,
        .node = rust_fragment.origin_of(front, path).index(),
        .wanted = written.wanted,
    }) orelse return null;

    return front.bindings().at(binding).name;
}

fn declared_at(front: *const Front, binding: u32) ?RustView {
    assert(front.language == .rust);
    assert(binding < front.bindings().count());

    const node = front.bindings().at(binding).node;

    return item_around((front.view(node) orelse return null).rust);
}

fn is_in_prelude(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    if (prelude.type_origin(name) != null) return true;
    return prelude.value_origin(name) != null;
}

fn item_around(view: RustView) ?RustView {
    assert(view.index() < view.tree.count());
    assert(frame_depth_max > 0);

    var current = view;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .ident, .signature => current = current.parent() orelse return null,
            else => return current,
        }
    }

    return null;
}

fn module_first_of(front: *const Front, path: FrontView, segment: RustView) ?u32 {
    assert(path.index() < segment.index());
    assert(front.language == .rust);
    assert(segment.kind() == .path_segment);

    const module = rust.module_of(front, path, segment) orelse return null;
    const above = rust.module_above(front, module) orelse return module;
    const name = name_of((front.view(module) orelse return module).rust, .ident) orelse
        return module;

    return rust.module_named(front, &.{
        .from = above,
        .module = above,
        .name = name.text(front.source),
    }) orelse module;
}

fn module_import_of(front: *const Front, names: *Names, use: RustView, step: *const Climb) ?Span {
    assert(use.kind() == .item_use);
    assert(step.root.end() <= front.source.len);

    const from = calls_module.rust_enclosing_module(front.view(use.index()) orelse return null);
    const text_first = step.root.text(front.source);
    var module = from;

    if (std.mem.eql(u8, text_first, "crate")) {
        const is_held = names.count > 0 and rust.crate_holds(front, names.forward_at(0));
        if (!is_held) return null;

        module = 0;
    }

    if (std.mem.eql(u8, text_first, "super")) {
        module = rust.module_above(front, module) orelse return null;
    }

    for (0..names.count) |forward| {
        const text = names.forward_at(@intCast(forward));

        if (std.mem.eql(u8, text, "super")) {
            module = rust.module_above(front, module) orelse return null;
            continue;
        }

        const index = rust.item_in(front, .{
            .from = from,
            .module = module,
            .name = text,
            .wanted = .type,
        }) orelse return null;

        const declared = declared_at(front, index) orelse return null;

        switch (declared.kind()) {
            .item_extern_crate, .use_name, .use_path, .use_rename => {
                const imported = front.bindings().at(index).name;
                if (imported.offset == step.name.offset) return null;

                names.count -= @as(u32, @intCast(forward)) + 1;

                return imported;
            },
            .item_mod => module = declared.index(),
            else => return null,
        }
    }

    return null;
}

fn named_at(front: *const Front, name: Span) ?RustView {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    return item_around((front.view_at(.name, name.offset) orelse return null).rust);
}

fn outer_of(front: *const Front, segments: *const Segments, import: Import) Found {
    assert(front.language == .rust);
    assert(import.index < segments.count);

    var names: Names = .{};

    for (1..segments.count - import.index) |back| {
        const name = segments.name_at(@intCast(segments.count - back)) orelse return .unknown;
        if (!names.push(name.text(front.source))) return .unknown;
    }

    if (import.name) |held| {
        if (!climbed(front, &names, held)) return .unknown;
    } else {
        const name = segments.name_at(import.index) orelse return .unknown;
        if (!names.push(name.text(front.source))) return .unknown;
    }

    if (own_item_of(front, &names, segments, &import)) |held| return held;
    return outside_of(&names, segments.count);
}

fn outside_of(names: *const Names, segment_count: u32) Found {
    assert(names.count > 0);
    assert(segment_count > 0);

    const root = names.forward_at(0);
    const is_library = names.is_library();

    if (Primitive.of(root)) |primitive| {
        return placed_of(&.{ .primitive = primitive }, names, .{
            .index = 0,
            .segment_count = segment_count,
        });
    }

    const index = names.upper_first() orelse names.count - 1;
    const name = names.forward_at(index);
    const is_alias = !is_library and scan.word_in(&.{ "Option", "Result" }, name);
    const has_module = index > 0 and !is_alias;

    const library: Library = .{
        .module = if (has_module) names.forward_at(index - 1) else "",
        .name = name,
    };

    const is_known = is_library or is_alias or (index == 0 and is_in_prelude(name));
    const item: Named = if (is_known) .{ .library = library } else .{ .foreign = library.place() };

    return placed_of(&item, names, .{ .index = index, .segment_count = segment_count });
}

fn own_item_of(
    front: *const Front,
    names: *const Names,
    segments: *const Segments,
    import: *const Import,
) ?Found {
    assert(front.language == .rust);
    assert(names.count > 0);

    const is_long = names.count > 2 and std.mem.eql(u8, names.forward_at(0), "crate");
    if (!is_long) return null;

    const view: FrontView = .{ .rust = segments.list[0] };
    const is_outer = calls_module.rust_enclosing_module(view) == 0;
    const is_imported = is_outer and import.name != null;
    if (is_imported) return null;

    const place = import.place_in(names, segments) orelse return null;

    const index = rust.item_in(front, .{
        .from = 0,
        .module = 0,
        .name = names.forward_at(place),
        .wanted = .type,
    }) orelse return null;
    const declared = declared_at(front, index) orelse return null;

    switch (declared.kind()) {
        .item_enum, .item_struct, .item_trait, .item_type, .item_union => {},
        else => return null,
    }

    if (is_outer) return .unknown;

    return placed_of(&.{ .declared = declared.index() }, names, .{
        .index = place,
        .segment_count = segments.count,
    });
}

fn placed_of(
    item: *const Named,
    names: *const Names,
    options: struct { index: u32, segment_count: u32 },
) Found {
    assert(options.index < names.count);
    assert(options.segment_count > 0);

    const shift = @as(i64, names.count) - options.segment_count;
    const segment = @as(i64, options.index) - shift;
    const tail = segment + 1;
    const has_tail = tail >= 0 and tail < options.segment_count;

    return .{
        .item = item.*,
        .segment = if (segment >= 0) @intCast(segment) else null,
        .tail = if (has_tail) @intCast(tail) else null,
    };
}

fn text_order(wanted: []const u8, held: []const u8) std.math.Order {
    assert(wanted.len > 0);
    assert(held.len > 0);

    return std.mem.order(u8, wanted, held);
}

fn twin_of(front: *const Front, name: Span) ?RustView {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const held = declared_at(front, rust.doubled_of(front, name) orelse return null) orelse
        return null;

    return if (held.kind() == .item_mod) null else held;
}

fn within_of(
    front: *const Front,
    path: RustView,
    segments: *const Segments,
    wanted: Wanted,
) Found {
    assert(front.language == .rust);
    assert(segments.count > 0);

    if (segments.count == 1) return .unknown;

    const view: FrontView = .{ .rust = path };
    const from = calls_module.rust_enclosing_module(view);

    for (1..segments.count) |held| {
        const index: u32 = @intCast(held);
        const name = segments.name_at(index) orelse return .unknown;
        const text = name.text(front.source);
        if (std.mem.eql(u8, text, "super")) continue;

        const module = module_first_of(front, view, segments.list[index]) orelse
            return outer_of(front, segments, .{ .index = 0 });
        const is_last = index + 1 == segments.count;
        const is_value = is_last and wanted == .value;

        if (!is_last) {
            const step: rust.ModuleStep = .{ .from = from, .module = module, .name = text };
            if (rust.module_named(front, &step) != null) continue;
        }

        const binding = rust.item_in(front, .{
            .from = from,
            .module = module,
            .name = text,
            .wanted = if (is_value) .value else .type,
        }) orelse return .unknown;
        const declared = declared_at(front, binding) orelse return .unknown;

        return switch (declared.kind()) {
            .item_mod => .unknown,
            .item_extern_crate, .use_name, .use_path, .use_rename => {
                const imported = front.bindings().at(binding).name;
                return outer_of(front, segments, .{ .index = index, .name = imported });
            },
            else => .at(&.{ .declared = declared.index() }, .{
                .count = segments.count,
                .segment = index,
            }),
        };
    }

    return .unknown;
}
