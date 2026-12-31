const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Call = @import("../view.zig").View.Call;
const Calls = calls_module.Calls;
const Claim = rust_wrapper.Claim;
const Fit = rust_expansion.Fit;
const Front = @import("../front.zig").Front;
const Handed = @import("rust_closure.zig").Handed;
const Lookup = @import("../semantic.zig").Lookup;
const Pointer = rust_wrapper.Pointer;
const RustView = @import("../rust.zig").View;
const Shape = calls_module.Shape;
const Span = @import("../../stdx.zig").bounded.Span;
const Spelled = rust_expansion.Spelled;
const Storage = @import("rust_infer.zig").Storage;
const TextPair = @import("../front.zig").TextPair;
const Token = @import("../token.zig");
const TokenRange = @import("../front.zig").TokenRange;
const Trait = rust_wrapper.Trait;
const View = @import("../view.zig").View;
const Wanted = rust_expansion.Wanted;
const Wrapper = rust_wrapper.Wrapper;
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const name_order = @import("../front.zig").name_order;
const names_equal = @import("../front.zig").names_equal;
const prelude = @import("../rust.zig").prelude;
const rust_expansion = @import("rust_expansion.zig");
const rust_fragment = @import("rust_fragment.zig");
const rust_semantic = @import("../rust.zig").semantic;
const rust_wrapper = @import("rust_wrapper.zig");
const scan = @import("../../text.zig").scan;
const stream = @import("../stream.zig");

pub const DeclaredQuery = struct {
    method: []const u8,
    name: Span,
    trait: ?Span = null,
};

pub const Dispatch = union(enum) {
    inner,
    row: u32,
    wrapper: ?Shape,
};

const Agreement = enum {
    agrees,
    clashes,
    unknown,
    untyped,
};

const AttributeKind = enum {
    derive,
    macro,
    plain,
    unknown,
};

const Passed = enum {
    itself,
    others,
    parameters,
};

const Candidates = struct {
    declared: []const u32,
    rejected: bool,
    undeclared: []const u32,

    fn next(candidates: *Candidates) ?u32 {
        const loose = candidates.undeclared.len > 0;
        const held = if (loose) &candidates.undeclared else &candidates.declared;
        if (held.len == 0) return null;

        const row = held.*[0];

        held.* = held.*[1..];

        assert(row < std.math.maxInt(u32));

        return row;
    }
};

pub const Index = struct {
    field_owners: ArrayType(Owner),
    handed: ArrayType(Handed),
    inferred: Storage,
    markers: ArrayType(Marker),
    members: ArrayType(u32),
    owners: ArrayType(Owner),
    traits: Trait.Set,
    wrapped: ArrayType(Wrapped),

    pub fn init(
        gpa: std.mem.Allocator,
        capacity: Calls.Capacity,
    ) std.mem.Allocator.Error!Index {
        assert(capacity.function_count_max > 0);

        const function_count_max = capacity.function_count_max;
        var field_owners: ArrayType(Owner) = try .init(gpa, function_count_max);
        errdefer field_owners.deinit(gpa);

        var handed: ArrayType(Handed) = try .init(gpa, function_count_max);
        errdefer handed.deinit(gpa);

        var inferred: Storage = try .init(gpa, capacity);
        errdefer inferred.deinit(gpa);

        var markers: ArrayType(Marker) = try .init(gpa, function_count_max);
        errdefer markers.deinit(gpa);

        var members: ArrayType(u32) = try .init(gpa, function_count_max);
        errdefer members.deinit(gpa);

        var owners: ArrayType(Owner) = try .init(gpa, function_count_max);
        errdefer owners.deinit(gpa);

        const wrapped: ArrayType(Wrapped) = try .init(gpa, function_count_max);

        assert(wrapped.capacity() == function_count_max);

        return .{
            .field_owners = field_owners,
            .handed = handed,
            .inferred = inferred,
            .markers = markers,
            .members = members,
            .owners = owners,
            .traits = .empty,
            .wrapped = wrapped,
        };
    }

    pub fn deinit(index: *Index, gpa: std.mem.Allocator) void {
        assert(index.members.capacity() == index.owners.capacity());
        assert(index.members.count() <= index.owners.count());

        index.wrapped.deinit(gpa);
        index.owners.deinit(gpa);
        index.members.deinit(gpa);
        index.markers.deinit(gpa);
        index.inferred.deinit(gpa);
        index.handed.deinit(gpa);
        index.field_owners.deinit(gpa);
        index.* = undefined;
    }

    pub fn clear(index: *Index) void {
        index.field_owners.clear();
        index.handed.clear();
        index.inferred.clear();
        index.markers.clear();
        index.members.clear();
        index.owners.clear();
        index.traits = .empty;
        index.wrapped.clear();

        assert(index.members.empty());
        assert(index.owners.empty());
    }
};

pub const Identity = union(enum) {
    anywhere,
    declared: Owner,
    placed: ?u64,

    pub fn of(front: *const Front, spelled: Span) Identity {
        assert(front.language == .rust);
        assert(spelled.end() <= front.source.len);

        if (is_parameter(front, spelled)) return .{ .placed = null };
        if (definition_of(front, spelled)) |named| return .{ .declared = .of(front, named) };

        if (declared_type_of(front, spelled)) |named| {
            return .{ .placed = place_of(front, named.parent()) };
        }

        if (is_foreign(front, spelled)) return .{ .placed = null };

        const segment = front.view_at(.name, spelled.offset) orelse return .anywhere;
        if (segment.rust.kind() != .path_segment) return .anywhere;

        const path = segment.parent() orelse return .anywhere;
        const root = path.rust.child_first_of(.path_segment) orelse return .anywhere;
        if (std.mem.eql(u8, root.span().text(front.source), "Self")) return .anywhere;

        const module = module_of(front, path, segment.rust) orelse return .{ .placed = null };
        return .{ .placed = place_of(front, front.view(module)) };
    }

    pub fn admits(identity: *const Identity, owner: Owner) bool {
        if (!owner.is_declared()) return true;

        assert(owner.node > 0);

        return switch (identity.*) {
            .anywhere => true,
            .declared => |held| owner.node == held.node,
            .placed => |place| owner.place == place orelse return false,
        };
    }

    pub fn widened(identity: *const Identity) ?Identity {
        return switch (identity.*) {
            .anywhere, .placed => null,
            .declared => |held| .{ .placed = held.place },
        };
    }
};

const Layer = struct {
    inner: Span,
    name: Span,
    wrapper: *const Wrapper,
};

pub const Marker = struct {
    name: Span,
    trait: Trait,
};

pub const Member = struct {
    container: []const u8,
    name: []const u8,

    fn order_to(options: *const struct { member: Member, other: Member }) std.math.Order {
        assert(options.member.name.len > 0);
        assert(options.other.name.len > 0);

        const names = name_order(.rust, &.{
            .first = options.member.name,
            .second = options.other.name,
        });

        if (names != .eq) return names;

        return name_order(.rust, &.{
            .first = options.member.container,
            .second = options.other.container,
        });
    }
};

const Members = struct {
    functions: []const Calls.Function,
    owners: []const Owner,
    source: []const u8,
    wanted: ?Member = null,

    fn at(members: *const Members, position: u32) Member {
        assert(position < members.functions.len);
        assert(members.source.len <= std.math.maxInt(u32));

        const function = &members.functions[position];

        return .{
            .container = function.container.?.text(members.source),
            .name = function.name.text(members.source),
        };
    }

    fn compared(members: Members, position: u32) std.math.Order {
        assert(position < members.functions.len);

        return Member.order_to(&.{ .member = members.wanted.?, .other = members.at(position) });
    }

    fn less(members: Members, left: u32, right: u32) bool {
        assert(left < members.functions.len);
        assert(right < members.functions.len);

        const names = Member.order_to(&.{ .member = members.at(left), .other = members.at(right) });
        if (names != .eq) return names == .lt;

        const owners = Owner.order_to(&.{
            .other = members.owners[right],
            .owner = members.owners[left],
        });
        return if (owners == .eq) left < right else owners == .lt;
    }
};

pub const NodePair = struct {
    first: u32,
    second: u32,
};

pub const Origin = struct {
    entered: ?Span,
    hash: u64 = 0,
    mixed: u32 = 0,
    root: Span,

    pub fn of(front: *const Front, name: Span) ?Origin {
        assert(front.language == .rust);
        assert(name.end() <= front.source.len);

        const path = path_around(front, name) orelse return null;
        var names: [calls_module.rust_path_segments_max]Span = undefined;
        var count: u32 = 0;
        var segments = path.rust.children_of(.path_segment);

        for (&names) |*named| {
            const held = segments.next() orelse break;

            named.* = (held.child_first_of(.ident) orelse return null).span();
            count += 1;

            if (named.offset == name.offset) break;
        }

        if (count == 0) return null;

        var origin: Origin = .{ .entered = if (count > 1) names[1] else null, .root = names[0] };

        for (1..count) |back| origin.mix(front, names[count - back]);

        for (0..aliases_max) |_| {
            if (!origin.climb(front)) break;
        }

        origin.mix(front, origin.root);

        return origin;
    }

    fn climb(origin: *Origin, front: *const Front) bool {
        assert(front.language == .rust);
        assert(origin.root.end() <= front.source.len);

        const bound = calls_module.declaring_view_of(front, origin.root) orelse return false;
        const named = front.view_at(.name, bound.name.offset) orelse return false;
        var current = named.parent() orelse return false;

        const imported = switch (current.rust.kind()) {
            .use_name, .use_path => named.rust,
            .use_rename => current.rust.child_first_of(.ident) orelse return false,
            else => return false,
        };
        const itself = std.mem.eql(u8, imported.span().text(front.source), "self");
        var entered = origin.entered;
        var root: ?Span = if (itself) null else imported.span();

        for (0..frame_depth_max) |_| {
            current = current.parent() orelse return false;

            switch (current.rust.kind()) {
                .item_use => break,
                .use_path => {
                    if (root) |held| {
                        origin.mix(front, held);
                        entered = held;
                    }

                    root = (current.rust.child_first_of(.ident) orelse return false).span();
                },
                else => {},
            }
        }

        origin.root = root orelse return false;
        origin.entered = entered;

        return true;
    }

    fn mix(origin: *Origin, front: *const Front, name: Span) void {
        assert(front.language == .rust);
        assert(name.length > 0);

        const text = name.text(front.source);
        const bare = std.mem.cutPrefix(u8, text, "r#") orelse text;

        origin.hash = std.hash.Wyhash.hash(origin.hash, bare);
        origin.mixed += 1;
    }
};

pub const Owner = struct {
    node: u32,
    place: u64,

    pub const none: Owner = .{ .node = 0, .place = 0 };

    fn of(front: *const Front, definition: View) Owner {
        assert(front.language == .rust);
        assert(definition.index() > 0);

        return .{
            .node = definition.index(),
            .place = place_of(front, definition.parent()),
        };
    }

    fn of_container(front: *const Front, container: ?Span) Owner {
        assert(front.language == .rust);
        if (container) |held| assert(held.end() <= front.source.len);

        const named = declared_type_of(front, container orelse return .none) orelse return .none;
        return .of(front, named);
    }

    fn is_declared(owner: Owner) bool {
        assert(owner.node < std.math.maxInt(u32));

        return owner.node > 0;
    }

    fn order_to(options: *const struct { other: Owner, owner: Owner }) std.math.Order {
        assert(options.owner.is_declared() or options.owner.place == 0);
        assert(options.other.is_declared() or options.other.place == 0);

        if (options.owner.is_declared() != options.other.is_declared()) {
            return if (options.other.is_declared()) .lt else .gt;
        }

        const places = std.math.order(options.owner.place, options.other.place);

        return if (places == .eq)
            std.math.order(options.owner.node, options.other.node)
        else
            places;
    }
};

const Owners = struct {
    held: []const Owner,
    node: ?u32 = null,
    place: u64 = 0,

    fn compared(owners: Owners, position: u32) std.math.Order {
        assert(position < owners.held.len);

        const held = owners.held[position];
        const places = std.math.order(owners.place, held.place);
        if (places != .eq) return places;
        return std.math.order(owners.node orelse return .eq, held.node);
    }

    fn is_undeclared(owners: Owners, position: u32) bool {
        assert(position < owners.held.len);

        return !owners.held[position].is_declared();
    }

    fn within(owners: *const Owners, rows: []const u32) []const u32 {
        assert(rows.len <= owners.held.len);

        const start, const stop = std.sort.equalRange(u32, rows, owners.*, compared);

        assert(start <= stop);

        return rows[start..stop];
    }
};

const Peeled = struct {
    borrowed: u8,
    rest: Span,
};

pub const MethodCall = struct {
    name: []const u8,
    offset: u32,
};

pub const ModuleStep = struct {
    from: u32,
    module: u32,
    name: []const u8,
};

pub const Nearest = struct {
    best: ?Reached = null,
    count: u32 = 0,
    module: ?u32,
    rejected: bool = false,
    tied: bool = false,
    wanted: ?Wanted = null,

    pub fn add(nearest: *Nearest, front: *const Front, reached: Reached) void {
        assert(front.language == .rust);
        assert(nearest.count < candidates_max);
        assert(reached.module < front.node_count());

        nearest.count += 1;
        nearest.tied = nearest.tied or nearest.count == candidates_max;

        var next = reached;
        const fit = reached.fit orelse nearest.fit_of(front, reached);

        next.fit = fit;

        if (fit == .differs) {
            nearest.rejected = true;
            return;
        }

        const best = nearest.best orelse {
            nearest.best = next;
            return;
        };

        if (next.distance > best.distance) return;

        const closer = next.distance < best.distance;

        const fits = if (closer)
            .eq
        else
            Reached.order_to(front, &.{ .other = best, .reached = next });

        const exceeds = fits == .gt or (next.inherent and !best.inherent);
        const trails = fits == .lt or (best.inherent and !next.inherent);
        const decided = !closer and !exceeds and trails;
        if (decided) return;

        const modules: NodePair = .{ .first = best.module, .second = next.module };
        const twins = modules.first != modules.second and is_same_module(front, modules);
        const beside = twins and !exceeds and nearest.module == next.module;
        const replaces = closer or beside or (exceeds and !trails);

        if (replaces) {
            nearest.best = next;
            nearest.tied = nearest.count == candidates_max;
        } else {
            nearest.tied = nearest.tied or trails or !twins;
        }
    }

    fn fit_of(nearest: *const Nearest, front: *const Front, reached: Reached) Fit {
        assert(front.language == .rust);
        assert(reached.node < front.node_count());

        const wanted = nearest.wanted orelse return .open;
        const function = front.view(reached.node) orelse return .open;
        const block = function.parent() orelse return .open;
        if (block.rust.kind() != .item_impl) return .open;

        const applied = type_span_of(block) orelse return .open;
        const span = referent_of(front, implemented_span_of(front, block) orelse return .open);
        const plain = applied.contains(span.offset) and is_word(front, span) and
            aliased_by(front, wanted.spelled.span) == null;

        if (plain) {
            const given = wanted.spelled.span.text(front.source);
            return if (std.mem.endsWith(u8, given, ">")) .open else .same;
        }

        return rust_expansion.fit_of(front, .{
            .header = .{ .applied = applied, .span = span },
            .wanted = wanted,
        });
    }

    pub fn full(nearest: *const Nearest) bool {
        assert(nearest.count <= candidates_max);

        return nearest.count == candidates_max;
    }

    pub fn row(nearest: *const Nearest) ?u32 {
        assert(nearest.best != null or !nearest.tied);
        if (nearest.tied) return null;

        const best = nearest.best orelse return null;
        return best.row;
    }
};

pub const Reached = struct {
    distance: u16 = 0,
    fit: ?Fit = null,
    inherent: bool,
    module: u32,
    node: u32,
    row: u32,

    pub fn of(front: *const Front, function: *const Calls.Function, row: u32) ?Reached {
        assert(front.language == .rust);
        assert(function.node < front.node_count());
        assert(row < std.math.maxInt(u32));

        const held = front.view(function.node) orelse return null;
        const block = held.parent() orelse return null;
        const implements = calls_module.rust_implementation_trait_name(front, block) != null;

        return .{
            .inherent = !implements and block.rust.kind() != .item_trait,
            .module = calls_module.rust_enclosing_module(held),
            .node = function.node,
            .row = row,
        };
    }

    fn order_to(
        front: *const Front,
        options: *const struct { other: Reached, reached: Reached },
    ) std.math.Order {
        assert(options.reached.node < front.node_count());
        assert(options.other.node < front.node_count());

        const fits = options.reached.fit.?.order(options.other.fit.?);
        if (fits != .eq) return fits;
        if (options.reached.fit.? == options.other.fit.?) return .eq;

        const functions: NodePair = .{
            .first = options.reached.node,
            .second = options.other.node,
        };

        if (!implements_alike(front, functions)) return .eq;

        return std.math.order(@backingInt(options.reached.fit.?), @backingInt(options.other.fit.?));
    }
};

const Receiver = enum {
    shared,
    unique,
    value,
};

const References = struct {
    count: u8,
    shared: bool,
};

pub const Wrapped = struct {
    header: Spelled,
    row: u32,
    wrapper: *const Wrapper,
};

const WrappedBound = struct {
    functions: []const Calls.Function,
    name: []const u8,
    source: []const u8,

    fn before(bound: WrappedBound, held: Wrapped) bool {
        assert(bound.name.len > 0);
        assert(held.row < bound.functions.len);

        const named = bound.functions[held.row].name.text(bound.source);
        return name_order(.rust, &.{ .first = named, .second = bound.name }) == .lt;
    }
};

const aliases_max: u32 = 4;
const arguments_max: u32 = 8;
const candidates_max: u32 = 64;

const derived_traits = [_][]const u8{
    "Clone",
    "Copy",
    "Debug",
    "Default",
    "Eq",
    "Hash",
    "Ord",
    "PartialEq",
    "PartialOrd",
};

const distance_borrowed: u16 = std.math.maxInt(u8) + 1;
const layers_max: u32 = 8;
const path_depth_max: u32 = 4;
const library_roots = [_][]const u8{ "alloc", "core", "std" };
const local_roots = [_][]const u8{ "crate", "self", "super" };
const loop_exits = [_][]const u8{ "break", "continue" };
const marker_traits: Trait.Set = .initMany(&.{ .@"error", .exact_size_iterator });

const plain_attributes = [_][]const u8{
    "allow",
    "automatically_derived",
    "cfg",
    "cfg_attr",
    "clippy",
    "debugger_visualizer",
    "deny",
    "deprecated",
    "derive",
    "diagnostic",
    "doc",
    "expect",
    "forbid",
    "fundamental",
    "lang",
    "must_use",
    "non_exhaustive",
    "repr",
    "rustfmt",
    "stable",
    "unstable",
    "warn",
};

const reference_copies = [_][]const u8{ "clone", "to_owned" };
const specifier_bytes_max: u32 = 1 << 10;

pub fn alias_of(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const bound = calls_module.declaring_view_of(front, name);
    const held = if (bound) |found| found.declaring else item_around(front, name);
    const declaring = held orelse return null;
    if (declaring.rust.kind() != .item_type) return null;
    return declaring;
}

pub fn argued_of(front: *const Front, shape: Shape, range: TokenRange) Shape {
    const tokens = front.tokens();

    assert(range.start < tokens.len);
    assert(range.end <= front.source.len);
    assert(shape.spelled.end() <= front.source.len);

    if (range.start == 0) return shape;

    const name = tokens[range.start - 1];
    const pair: TextPair = .{
        .first = name.text(front.source),
        .second = shape.spelled.text(front.source),
    };
    if (!names_equal(.rust, &pair)) return shape;

    var held = shape;

    held.outer = .between(.{ .start = name.offset, .stop = range.end });

    return held;
}

pub fn based_of(front: *const Front, spelled: Spelled) Spelled {
    assert(front.language == .rust);
    assert(spelled.span.end() <= front.source.len);

    var current = spelled;

    for (0..layers_max) |_| {
        const layer = layer_of(front, referent_of(front, current.span)) orelse break;

        current = rust_expansion.settled_of(front, .{
            .applied = current.applied,
            .span = layer.inner,
        });
    }

    current.span = referent_of(front, current.span);

    return current;
}

pub fn container_unaliased_of(front: *const Front, name: Span) Span {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    if (declared_type_of(front, name)) |held| {
        const declared = declared_name_of(front, held) orelse return name;
        const pair: TextPair = .{
            .first = name.text(front.source),
            .second = declared.text(front.source),
        };
        return if (names_equal(.rust, &pair)) name else declared;
    }

    if (alias_of(front, name) == null) return name;
    return calls_module.name_first_in(front, unaliased_span_of(front, name)) orelse name;
}

pub fn crate_holds(front: *const Front, name: []const u8) bool {
    assert(front.language == .rust);
    assert(name.len > 0);

    return switch (front.bindings()) {
        .rust => |held| rust_semantic.crate_holds(held, &.{ .name = name, .source = front.source }),
        else => false,
    };
}

pub fn declared_row_of(
    calls: *const Calls,
    front: *const Front,
    query: *const DeclaredQuery,
) ?u32 {
    assert(front.language == .rust);
    assert(query.method.len > 0);
    assert(query.name.end() <= front.source.len);

    const generic = is_parameter(front, query.name);
    const container = if (generic) query.name else declared: {
        const target = declared_type_of(front, query.name) orelse return null;
        break :declared declared_name_of(front, target) orelse return null;
    };

    const spelled = if (generic) null else query.name;
    const wanted: Member = .{ .container = container.text(front.source), .name = query.method };
    const candidates = candidates_of(calls, front, &wanted, spelled) orelse return null;
    var nearest: Nearest = .{ .module = null, .wanted = .at(front, query.name) };

    for (if (generic) candidates.undeclared else candidates.declared) |position| {
        if (nearest.full()) break;

        const function = &calls.functions()[position];
        const applies = if (generic)
            is_blanket(front, function.node, query)
        else
            is_implemented_on_name(front, function.node);

        if (!applies) continue;

        if (query.trait) |trait| {
            if (!row_implements_named(front, function.node, trait)) continue;
        }

        nearest.add(front, Reached.of(front, function, position) orelse continue);
    }

    return nearest.row();
}

pub fn declared_type_of(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    var current = name;

    for (0..aliases_max) |_| {
        const definition = alias_of(front, current) orelse {
            if (definition_of(front, current)) |held| return held;

            const held = item_around(front, current) orelse return null;
            return if (held.category() == .@"struct") held else null;
        };

        const span = type_span_of(definition) orelse return null;
        if (references_of(front, span) > 0) return null;
        if (layer_of(front, span) != null) return null;

        current = head_of(front, span) orelse return null;
    }

    return null;
}

pub fn dereferenced(calls: *const Calls, front: *const Front, shape: Shape) ?Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    if (referent_shape_of(front, shape)) |held| return held;

    var held = shape;

    if (held.guard != null) {
        held.guard = null;
        return held;
    }

    if (held.outer) |outer| {
        if (layer_of(front, outer)) |layer| return entered_of(front, held, layer.inner);
    }

    if (definition_of(front, shape.spelled) == null) return null;
    if (implements_by_row(calls, front, shape, .deref)) return null;
    return held;
}

pub fn derives(front: *const Front, definition: View, trait: []const u8) bool {
    assert(definition.category() == .@"struct");
    assert(front.language == .rust);
    assert(trait.len > 0);

    var attributes = definition.rust.children_of(.attribute);

    for (0..child_count_max) |_| {
        const attribute = attributes.next() orelse return false;
        const tokens = front.tokens()[attribute.token_start()..attribute.token_end()];

        if (is_derived_in(front, tokens, trait)) return true;
    }

    return false;
}

pub fn dispatch_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    call: *const MethodCall,
) Dispatch {
    assert(front.language == .rust);
    assert(call.name.len > 0);
    assert(call.offset < front.source.len);
    assert(shape.spelled.end() <= front.source.len);

    var held = renamed_of(front, shape);

    for (0..aliases_max) |_| {
        const layered = layered_dispatch_of(calls, front, held, call);

        const found = switch (layered) {
            .inner => calls.method_in(front, &held, call.name),
            .row => |row| row,
            .wrapper => return layered,
        };

        if (found) |row| {
            const node = calls.functions()[row].node;
            if (is_concealed(front, held.spelled, node)) return .{ .wrapper = null };
            return .{ .row = row };
        }

        held = renamed_of(front, unaliased_of(front, held) orelse return .inner);
    }

    return .inner;
}

pub fn doubled_of(front: *const Front, name: Span) ?u32 {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    return switch (front.bindings()) {
        .rust => |held| rust_semantic.doubled_of(held, front.source, name),
        else => null,
    };
}

pub fn ends_a_path(front: *const Front, position: u32) bool {
    const tokens = front.tokens();

    assert(position < tokens.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .rust) return false;
    if (position == 0) return false;
    return std.mem.eql(u8, tokens[position - 1].text(front.source), "::");
}

pub fn entered_of(front: *const Front, shape: Shape, inner: Span) Shape {
    assert(front.language == .rust);
    assert(inner.end() <= front.source.len);
    assert(shape.spelled.end() <= front.source.len);

    const settled = rust_expansion.settled_of(front, .{ .applied = shape.applied, .span = inner });
    var held = shape;

    held.applied = settled.applied;
    held.outer = settled.span;

    return held;
}

pub fn enters_module(front: *const Front, spans: struct { first: Span, last: Span }) bool {
    assert(front.language == .rust);
    assert(spans.first.offset <= spans.last.offset);
    assert(spans.last.end() <= front.source.len);

    if (spans.first.offset == spans.last.offset) return false;
    return module_around(front, spans.last) != null;
}

pub fn fields_own(calls: *Calls, front: *const Front) void {
    assert(calls.rust.field_owners.empty());
    assert(front.language == .rust);

    for (calls.fields.const_slice()) |*field| {
        calls.rust.field_owners.push(.of_container(front, field.container));
    }

    assert(calls.rust.field_owners.count() == calls.fields.count());
}

pub fn generics_close_of(front: *const Front, bounds: struct { end: u32, position: u32 }) ?u32 {
    const tokens = front.tokens();

    assert(bounds.position <= tokens.len);
    assert(bounds.end <= front.source.len);

    if (front.language != .rust) return null;

    const open = bounds.position + 1;
    if (open >= tokens.len) return null;
    if (!tokens[open].is_punctuation(.less)) return null;
    if (!std.mem.eql(u8, tokens[bounds.position].text(front.source), "::")) return null;

    var depth: calls_module.RustDepth = .{};

    for (tokens[open..], open..) |token, index| {
        if (token.offset >= bounds.end) return null;

        depth.step(token);
        if (depth.is_zero()) return @intCast(index);
    }

    return null;
}

pub fn head_of(front: *const Front, span: Span) ?Span {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const base = base_of(front, span);
    if (opens_group(front, base)) return tokens_in(front, base)[0].span();

    const first = calls_module.name_first_in(front, base) orelse return null;
    return calls_module.path_last_of(front, .{ .first = first, .second = base });
}

pub fn header_of(definition: View) Span {
    assert(definition == .rust);
    assert(definition.category() == .@"struct");

    const span = definition.span();

    if (definition.rust.kind() == .item_impl) {
        const implemented = type_of(definition) orelse return .between(.{
            .start = span.offset,
            .stop = span.offset,
        });
        return implemented.span();
    }

    var attributes = definition.rust.children_of(.attribute);
    var start = span.offset;

    for (0..child_count_max) |_| {
        const attribute = attributes.next() orelse break;

        start = attribute.span().end();
    }

    assert(start <= span.end());

    return .between(.{ .start = start, .stop = span.end() });
}

pub fn header_span_around(front: *const Front, name: Span) ?Span {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const block = calls_module.struct_enclosing(front, name.offset) orelse return null;
    if (block.rust.kind() != .item_impl) return null;
    return type_span_of(block);
}

pub fn implemented_trait_of(definition: View) ?RustView {
    assert(definition == .rust);
    assert(definition.rust.kind() == .item_impl);

    var children = definition.rust.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        if (child.kind() == .path) return child;
        if (child.kind().is_type()) return null;
    }

    return null;
}

pub fn implemented_wanted_of(front: *const Front, implemented: Span) Wanted {
    assert(front.language == .rust);
    assert(implemented.end() <= front.source.len);

    return .{
        .caller = implemented.offset,
        .spelled = .{ .span = referent_of(front, implemented) },
    };
}

pub fn is_beside(front: *const Front, spans: [2]Span) bool {
    assert(front.language == .rust);
    assert(spans[0].end() <= front.source.len);
    assert(spans[1].end() <= front.source.len);

    const nests = switch (front.bindings()) {
        .rust => |held| held.extension.nests_modules,
        else => false,
    };
    if (!nests) return true;

    var modules: [2]u32 = undefined;

    for (spans, &modules) |span, *module| {
        const name = calls_module.name_first_in(front, span) orelse return true;
        const held = front.view_at(.name, name.offset) orelse return true;

        module.* = calls_module.rust_enclosing_module(held);
    }

    return modules[0] == modules[1];
}

pub fn is_borrowed(front: *const Front, shape: Shape) bool {
    assert(front.language == .rust);

    if (shape.borrowed > 0) return true;
    if (shape.guard != null) return false;

    const outer = shape.outer orelse return false;
    return reference_peeled(front, outer) != null;
}

pub fn is_concealed(front: *const Front, name: Span, node: u32) bool {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);
    assert(node < front.node_count());

    const hider = switch (front.bindings()) {
        .rust => |held| rust_semantic.type_hider_of(held, front.source, name) orelse return false,
        else => return false,
    };

    const outer = (front.view(hider) orelse return false).span();
    const inner = (front.view(node) orelse return false).span();

    return inner.offset < outer.offset or inner.end() > outer.end();
}

pub fn is_declared(front: *const Front, name: Span) bool {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    if (definition_of(front, name) != null) return true;
    return module_around(front, name) != null;
}

pub fn is_delegated(calls: *const Calls, front: *const Front, call: Call, row: u32) bool {
    assert(call.view.category() == .call);
    assert(front.language == .rust);
    assert(row < calls.functions().len);

    const function = &calls.functions()[row];
    const target = front.view(function.node) orelse return false;
    const owner = calls.owner_of(call.view) orelse return false;
    if (owner.index() != function.node) return false;

    const container = function.container orelse return false;
    if (declared_type_of(front, container) != null) return false;
    if (names_trait(call)) return false;

    const passed = passed_of(front, call, target) orelse return true;
    const is_spelled = spells_receiver(front, call, target);

    return switch (passed) {
        .itself => is_spelled or is_unconditional(front, &.{ .call = call.view, .owner = owner }),
        .others => is_spelled or is_chosen_by_type(owner),
        .parameters => false,
    };
}

pub fn is_extended(front: *const Front, definition: View) bool {
    assert(definition.category() == .@"struct");
    assert(front.language == .rust);

    var attributes = definition.rust.children_of(.attribute);

    for (0..child_count_max) |_| {
        const attribute = attributes.next() orelse return false;
        const tokens = front.tokens()[attribute.token_start()..attribute.token_end()];
        if (is_macro_applied(front, tokens)) return true;
    }

    return false;
}

pub fn is_foreign(front: *const Front, name: Span) bool {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const origin = Origin.of(front, name) orelse return false;
    const root = origin.root.text(front.source);
    if (std.mem.eql(u8, root, "Self")) return false;
    if (doubled_of(front, name) != null) return false;

    if (std.mem.eql(u8, root, "crate")) {
        const entered = (origin.entered orelse return false).text(front.source);
        if (crate_holds(front, entered)) return false;
        if (origin.mixed == 2) return true;
        return module_named(front, &.{ .from = 0, .module = 0, .name = entered }) != null;
    }

    if (scan.word_in(&local_roots, root)) return false;

    const bound = calls_module.declaring_view_of(front, origin.root) orelse
        return origin.root.offset != name.offset;
    if (bound.declaring.rust.kind() != .item_mod) return origin.root.offset != name.offset;
    return module_opened(bound.declaring) == null;
}

pub fn is_implemented_alike(front: *const Front, function: u32, implemented: Span) bool {
    assert(front.language == .rust);
    assert(function < front.node_count());
    assert(implemented.end() <= front.source.len);

    const held = front.view(function) orelse return false;
    const span = implemented_span_over(front, held) orelse return false;
    return rust_expansion.fit_of(front, .{
        .header = .{ .span = span },
        .wanted = .{ .caller = implemented.offset, .spelled = .{ .span = implemented } },
    }) != .differs;
}

pub fn is_implemented_on_name(front: *const Front, function: u32) bool {
    assert(front.language == .rust);
    assert(function < front.node_count());

    const held = front.view(function) orelse return false;
    const block = held.parent() orelse return true;
    if (block.rust.kind() != .item_impl) return true;

    const implemented = implemented_type_of(front, block) orelse return true;
    return implemented.kind() == .type_path;
}

pub fn is_namesake(front: *const Front, spelled: Span, container: ?Span) bool {
    assert(front.language == .rust);
    assert(spelled.end() <= front.source.len);
    if (container) |held| assert(held.end() <= front.source.len);

    const owner: Owner = .of_container(front, container);
    if (!owner.is_declared()) return false;

    return switch (Identity.of(front, spelled)) {
        .anywhere => false,
        .declared => |held| owner.place != held.place,
        .placed => |place| owner.place != place orelse return true,
    };
}

pub fn is_parameter(front: *const Front, name: Span) bool {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const bound = calls_module.declaring_view_of(front, name) orelse return false;
    return bound.declaring.rust.kind() == .type_param;
}

pub fn is_same_item(front: *const Front, items: NodePair) bool {
    assert(front.language == .rust);
    assert(items.first < front.node_count());
    assert(items.second < front.node_count());

    if (items.first == items.second) return true;

    const left = front.view(items.first) orelse return false;
    const right = front.view(items.second) orelse return false;
    const name = declared_name_of(front, left) orelse return false;
    const other = declared_name_of(front, right) orelse return false;

    const pair: TextPair = .{
        .first = name.text(front.source),
        .second = other.text(front.source),
    };
    if (!names_equal(.rust, &pair)) return false;

    const around = left.parent() orelse return false;
    const beside = right.parent() orelse return false;
    return is_same_module(front, .{ .first = around.index(), .second = beside.index() });
}

pub fn is_same_module(front: *const Front, modules: NodePair) bool {
    assert(front.language == .rust);
    assert(modules.first < front.node_count());
    assert(modules.second < front.node_count());

    var left = front.view(modules.first) orelse return false;
    var right = front.view(modules.second) orelse return false;

    for (0..frame_depth_max) |_| {
        if (left.index() == right.index()) return true;

        const pair: TextPair = .{
            .first = module_name_of(front, left) orelse return false,
            .second = module_name_of(front, right) orelse return false,
        };
        if (!names_equal(.rust, &pair)) return false;

        left = left.parent() orelse return false;
        right = right.parent() orelse return false;
    }

    return false;
}

pub fn is_shared(front: *const Front, shape: Shape) bool {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    if (shape.borrowed > 0) return shape.shared;
    return is_shared_reference(front, shape.outer orelse return false);
}

pub fn is_shared_reference(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const peeled = reference_peeled(front, span) orelse return false;
    const between: Span = .between(.{ .start = span.offset, .stop = peeled.rest.offset });
    return !names_token(front, tokens_in(front, between), "mut");
}

pub fn is_transformed(front: *const Front, definition: View) bool {
    assert(definition.category() == .@"struct");
    assert(front.language == .rust);

    var attributes = definition.rust.children_of(.attribute);
    var has_unknown = false;
    var is_derived = false;

    for (0..child_count_max) |_| {
        const attribute = attributes.next() orelse break;
        const tokens = front.tokens()[attribute.token_start()..attribute.token_end()];

        switch (attribute_kind_of(front, tokens)) {
            .derive => is_derived = is_derived or is_macro_applied(front, tokens),
            .macro => return true,
            .plain => {},
            .unknown => has_unknown = true,
        }
    }

    return has_unknown and !is_derived;
}

pub fn is_wrapper(front: *const Front, spans: struct { first: Span, last: Span }) bool {
    assert(front.language == .rust);
    assert(spans.last.end() <= front.source.len);

    if (rust_wrapper.wrapper_of(spans.last.text(front.source)) == null) {
        if (!is_pin(front, spans.last)) return false;
    }

    if (spans.first.offset != spans.last.offset) return true;

    const bound = calls_module.declaring_view_of(front, spans.last) orelse return true;
    return bound.declaring.category() != .@"struct";
}

pub fn item_in(front: *const Front, path: rust_semantic.Path) ?u32 {
    assert(front.language == .rust);
    assert(path.name.len > 0);
    assert(path.module < front.node_count());

    return switch (front.bindings()) {
        .rust => |held| rust_semantic.item_in(held, front.source, &path),
        else => null,
    };
}

pub fn itself_applied(front: *const Front, shape: Shape) Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    const outer = shape.outer orelse return shape;
    const pointed = referent_of(front, outer);
    if (!std.mem.eql(u8, pointed.text(front.source), "Self")) return shape;

    const definition = calls_module.struct_enclosing(front, pointed.offset) orelse return shape;
    if (definition.rust.kind() != .item_impl) return shape;

    const span = implemented_span_of(front, definition) orelse return shape;
    var held = calls_module.rust_type_shape(front, span) orelse return shape;

    held.applied = type_span_of(definition);
    held.borrowed = shape.borrowed +| references_of(front, outer);
    held.coroutine = shape.coroutine;
    held.guard = shape.guard;
    held.shared = if (shape.borrowed > 0) shape.shared else is_shared_reference(front, outer);

    return held;
}

pub fn itself_held(
    front: *const Front,
    function: u32,
    shapes: struct { held: Shape, result: Shape },
) Shape {
    assert(front.language == .rust);
    assert(function < front.node_count());
    assert(shapes.result.spelled.end() <= front.source.len);

    if (!yields_itself(front, function)) return shapes.result;

    const base = base_of(front, shapes.held.outer orelse shapes.held.spelled);
    if (!is_particular(front, base)) return shapes.result;

    var held = calls_module.rust_type_shape(front, base) orelse return shapes.result;

    held.applied = shapes.held.applied;
    held.borrowed = shapes.result.borrowed;
    held.coroutine = shapes.result.coroutine;
    held.shared = shapes.result.shared;

    return held;
}

pub fn leads_a_path(front: *const Front, range: TokenRange) bool {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(range.start < tokens.len);
    assert(range.end <= front.source.len);

    const named = range.start + 2;
    if (named >= tokens.len) return false;
    if (tokens[named].offset >= range.end) return false;
    if (!std.mem.eql(u8, tokens[range.start + 1].text(front.source), "::")) return false;

    return enters_module(front, .{
        .first = tokens[range.start].span(),
        .last = tokens[named].span(),
    });
}

pub fn markers_collect(calls: *Calls, front: *const Front) void {
    const source = front.source;

    assert(calls.rust.markers.empty());
    assert(front.language == .rust);

    for (front.nodes_of(.@"struct")) |position| {
        const block = front.view(position) orelse continue;
        if (block.rust.kind() != .item_impl) continue;

        const name = calls_module.rust_implementation_trait_name(front, block) orelse continue;
        const trait = rust_wrapper.trait_of(name.text(source)) orelse continue;
        if (!marker_traits.contains(trait)) continue;
        if (is_declared(front, name)) continue;

        const span = implemented_span_of(front, block) orelse continue;
        const held = calls_module.name_first_in(front, span) orelse continue;
        if (calls.rust.markers.full()) return;

        calls.rust.markers.push(.{ .name = held, .trait = trait });
    }
}

pub fn members_collect(calls: *Calls, front: *const Front) void {
    const rows = calls.functions();

    assert(calls.rust.members.empty());
    assert(calls.rust.owners.empty());
    assert(front.language == .rust);

    for (rows, 0..) |*function, position| {
        calls.rust.owners.push(.of_container(front, function.container));

        if (is_member(front, function)) calls.rust.members.push(@intCast(position));
    }

    const members: Members = .{
        .functions = rows,
        .owners = calls.rust.owners.const_slice(),
        .source = front.source,
    };

    std.sort.pdq(u32, calls.rust.members.slice(), members, Members.less);

    assert(calls.rust.members.count() <= rows.len);
}

pub fn members_of(calls: *const Calls, front: *const Front, wanted: *const Member) []const u32 {
    assert(front.language == .rust);
    assert(wanted.name.len > 0);

    const held = calls.rust.members.const_slice();
    const members: Members = .{
        .functions = calls.functions(),
        .owners = calls.rust.owners.const_slice(),
        .source = front.source,
        .wanted = wanted.*,
    };
    const start, const stop = std.sort.equalRange(u32, held, members, Members.compared);

    assert(start <= stop);

    return held[start..stop];
}

pub fn module_above(front: *const Front, module: u32) ?u32 {
    assert(front.language == .rust);
    assert(module < front.node_count());

    if (module == 0) return null;
    return calls_module.rust_enclosing_module(front.view(module) orelse return null);
}

pub fn module_bound(front: *const Front, name: Span) ?u32 {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const bound = calls_module.declaring_view_of(front, name) orelse return null;
    return module_opened(bound.declaring);
}

pub fn module_declared_by(front: *const Front, binding: u32) ?u32 {
    assert(front.language == .rust);
    assert(binding < front.bindings().count());

    const declared = front.view(front.bindings().at(binding).node) orelse return null;
    return module_opened(declared.declaring_of());
}

pub fn module_named(front: *const Front, step: *const ModuleStep) ?u32 {
    assert(front.language == .rust);
    assert(step.module < front.node_count());
    assert(step.name.len > 0);

    const bindings = front.bindings();
    const lookup: Lookup = .{ .name = step.name, .source = front.source };
    const scope = scope_of(front, step.module) orelse return null;
    var current = bindings.binding_newest(scope, &lookup);
    var found: ?u32 = null;

    for (0..bindings.count()) |_| {
        const index = current orelse break;

        if (front.view(bindings.at(index).node)) |declared| {
            found = module_opened(declared.declaring_of()) orelse found;
        }

        current = bindings.binding_older(index, &lookup);
    }

    if (found) |held| {
        assert(held > step.module);

        return held;
    }

    const index = item_in(front, .{
        .from = step.from,
        .module = step.module,
        .name = step.name,
        .wanted = .type,
    }) orelse return null;
    return module_declared_by(front, index);
}

pub fn module_of(front: *const Front, path: View, wanted: RustView) ?u32 {
    assert(path == .rust);
    assert(path.rust.kind() == .path);
    assert(wanted.kind() == .path_segment);

    const from = calls_module.rust_enclosing_module(path);
    var segments = path.rust.children_of(.path_segment);
    const first = segments.next() orelse return null;
    var module = module_entered(front, path, first) orelse return null;
    var held = segments.next() orelse return null;

    for (0..child_count_max) |_| {
        if (held.node == wanted.node) return module;

        const after = segments.next() orelse return null;
        const text = held.span().text(front.source);

        module = if (std.mem.eql(u8, text, "super"))
            module_above(front, module) orelse return null
        else
            module_named(front, &.{ .from = from, .module = module, .name = text }) orelse
                return null;

        held = after;
    }

    return null;
}

pub fn names_itself(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var found = false;

    for (tokens_in(front, span)) |token| {
        const text = token.text(front.source);

        if (std.mem.eql(u8, text, "self")) {
            if (found) return false;

            found = true;

            continue;
        }

        if (!scan.word_in(&.{ "&", "(", ")", "*", "mut" }, text)) return false;
    }

    return found;
}

pub fn path_around(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const held = front.view_at(.name, name.offset) orelse return null;

    return switch (held.rust.kind()) {
        .expr_path => front.view((held.rust.child_first_of(.path) orelse return null).index()),
        .path => held,
        .path_segment => held.parent(),
        else => null,
    };
}

pub fn path_shape_of(front: *const Front, position: u32) ?Shape {
    const source = front.source;
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(ends_a_path(front, position));

    var first = position;

    for (0..calls_module.rust_path_segments_max) |_| {
        if (first == 0) break;
        if (!ends_a_path(front, first)) break;
        if (first < 2) return null;

        const text = tokens[first - 2].text(source);
        const names = tokens[first - 2].kind == .identifier or scan.word_in(&local_roots, text);
        if (!names) return null;

        first -= 2;
    }

    assert(first < position);

    return calls_module.rust_type_shape(
        front,
        .between(.{ .start = tokens[first].offset, .stop = tokens[position].end() }),
    );
}

pub fn pointee_of(front: *const Front, span: Span) ?Span {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    if (reference_peeled(front, span)) |peeled| return peeled.rest;

    const layer = layer_of(front, span) orelse return null;
    return layer.inner;
}

pub fn prefix_applied(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    tokens: []const Token,
) ?Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);
    assert(tokens.len <= front.tokens().len);

    var held = shape;
    var separated = false;
    var unique = false;

    for (0..tokens.len) |step| {
        const text = tokens[tokens.len - 1 - step].text(front.source);
        const segmented = separated;

        separated = std.mem.eql(u8, text, "::");
        if (separated) continue;
        if (segmented) continue;

        if (std.mem.eql(u8, text, "mut")) {
            unique = true;
            continue;
        }

        if (std.mem.eql(u8, text, "*")) {
            held = dereferenced(calls, front, held) orelse return null;
            continue;
        }

        if (text.len == 0) break;
        if (std.mem.trimStart(u8, text, "&").len > 0) break;

        held.borrowed +|= @intCast(text.len);
        held.shared = !unique;
        unique = false;
    }

    return held;
}

pub fn declared_from(front: *const Front, written: *const rust_semantic.Written) ?u32 {
    assert(front.language == .rust);
    assert(written.node < front.node_count());

    const view = front.view(written.node) orelse return null;

    return switch (front.bindings()) {
        .rust => |held| rust_semantic.declared_from(held, view.rust.tree, front.source, written),
        else => null,
    };
}

pub fn presence_of(
    front: *const Front,
    placed: *const rust_semantic.Placed,
) rust_semantic.Presence {
    assert(front.language == .rust);
    assert(placed.node < front.node_count());

    const view = front.view(placed.node) orelse return .open;

    return switch (front.bindings()) {
        .rust => |held| rust_semantic.presence_of(held, view.rust.tree, front.source, placed),
        else => .open,
    };
}

pub fn reaches(calls: *const Calls, front: *const Front, call: Call, row: u32) bool {
    assert(call.view.category() == .call);
    assert(front.language == .rust);
    assert(row < calls.functions().len);

    const function = &calls.functions()[row];
    if (names_namesake(front, call, function.container)) return false;

    const target = front.view(function.node) orelse return true;
    if (is_rivaled(front, call, target)) return false;

    if (passed_of(front, call, target) == null) return false;
    return !is_delegated(calls, front, call, row);
}

pub fn references_of(front: *const Front, span: Span) u8 {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var current = span;
    var count: u8 = 0;

    for (0..layers_max) |_| {
        const peeled = reference_peeled(front, current) orelse return count;

        count += 1 + peeled.borrowed;
        current = peeled.rest;
    }

    assert(count >= layers_max);

    return count;
}

pub fn referent_shape_of(front: *const Front, shape: Shape) ?Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    var held = shape;

    held.shared = false;

    if (held.borrowed > 0) {
        held.borrowed -= 1;
        return held;
    }

    if (held.guard != null) return null;

    const peeled = reference_peeled(front, held.outer orelse return null) orelse return null;

    held.borrowed = peeled.borrowed;
    held.outer = peeled.rest;

    return held;
}

pub fn resolved_of(front: *const Front, shape: Shape) Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    if (shape.sliced) return shape;

    var held = renamed_of(front, shape);

    for (0..aliases_max) |_| {
        if (held.tuple != null) break;

        held = renamed_of(front, unaliased_of(front, held) orelse break);
    }

    return held;
}

pub fn row_implements_named(front: *const Front, node: u32, trait: Span) bool {
    assert(node < front.node_count());
    assert(front.language == .rust);
    assert(trait.end() <= front.source.len);

    const function = front.view(node) orelse return false;
    const block = function.parent() orelse return false;
    if (block.category() != .@"struct") return false;

    const implements = block.rust.kind() == .item_impl;
    const name = if (implements)
        calls_module.rust_implementation_trait_name(front, block) orelse return false
    else
        declared_name_of(front, block) orelse return false;

    const pair: TextPair = .{
        .first = name.text(front.source),
        .second = trait.text(front.source),
    };
    if (!names_equal(.rust, &pair)) return false;
    return !implements or fits_trait(front, block, trait);
}

pub fn self_head_of(front: *const Front, name: Span) ?Span {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const definition = calls_module.struct_enclosing(front, name.offset) orelse return null;
    if (definition.rust.kind() != .item_impl) return null;

    const span = implemented_span_of(front, definition) orelse return null;
    return head_of(front, span);
}

pub fn self_shape_of(front: *const Front, name: Span) ?Shape {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const definition = calls_module.struct_enclosing(front, name.offset) orelse return null;
    if (definition.rust.kind() != .item_impl) return null;

    const span = implemented_span_of(front, definition) orelse return null;
    var shape = calls_module.rust_type_shape(front, span) orelse return null;

    shape.applied = type_span_of(definition);

    switch (receiver_of(front, name) orelse .value) {
        .shared => {
            shape.borrowed = 1;
            shape.shared = true;
        },
        .unique => shape.borrowed = 1,
        .value => {},
    }

    return shape;
}

pub fn sliced_of(front: *const Front, shape: Shape) Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    var held = shape;

    held.borrowed = 0;
    held.guard = null;
    held.shared = false;
    held.sliced = true;

    const base = base_of(front, shape.outer orelse return held);

    held.outer = base;
    held.sliced = !is_slice(front, base);

    return held;
}

pub fn spans_files(front: *const Front) bool {
    assert(front.language == .rust);
    assert(front.source.len <= std.math.maxInt(u32));

    return switch (front.bindings()) {
        .rust => |held| held.extension.names_files or held.extension.is_submodule,
        else => false,
    };
}

pub fn spelled_at(front: *const Front, name: Span) Spelled {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    var current = front.view_at(.name, name.offset) orelse return .{ .span = name };

    for (0..path_depth_max) |_| {
        if (current.span().offset != name.offset) break;
        if (current.rust.kind() == .path_segment) return .{ .span = current.span() };

        current = current.child_first() orelse break;
    }

    return .{ .span = name };
}

pub fn tokens_in(front: *const Front, span: Span) []const Token {
    const tokens = front.tokens();

    assert(span.end() <= front.source.len);

    const first = stream.index_starting_from(Token, tokens, span.offset);
    const stop = stream.index_starting_from(Token, tokens, span.end());

    assert(first <= stop);

    return tokens[first..stop];
}

pub fn traits_imported(front: *const Front) Trait.Set {
    assert(front.language == .rust);
    assert(front.source.len <= std.math.maxInt(u32));

    var buffer: [specifier_bytes_max]u8 = undefined;
    var found: Trait.Set = .empty;

    for (front.facts()) |fact| {
        const remote = if (fact.remote_span()) |span| span.text(front.source) else "";
        const named = rust_wrapper.trait_of(remote);

        if (named == null) {
            if (fact.kind != .import_namespace) continue;
        }

        const specifier = front.specifier_of(fact, &buffer) orelse continue;
        const root = root_of(specifier);

        if (named) |held| {
            if (!scan.word_in(&local_roots, root)) found.insert(held);

            continue;
        }

        if (!scan.word_in(&library_roots, root)) continue;

        const last = segment_last_of(specifier);
        const module = if (std.mem.eql(u8, last, "prelude")) "io" else last;

        for (std.enums.values(Trait)) |held| {
            if (std.mem.eql(u8, held.module(), module)) found.insert(held);
        }
    }

    return found;
}

pub fn type_span_of(definition: View) ?Span {
    assert(definition == .rust);
    assert(definition.index() < definition.node_count());

    const held = type_of(definition) orelse return null;
    return held.span();
}

pub fn unnamed_type_of(front: *const Front, node: View) ?Span {
    assert(front.language == .rust);
    assert(node.index() < front.node_count());

    const block = calls_module.struct_enclosing(front, node.span().offset) orelse return null;
    if (block.rust.kind() != .item_impl) return null;

    const held = implemented_type_of(front, block) orelse return null;
    if (held.kind() != .type_path) return held.span();

    const name = calls_module.name_first_in(front, held.span()) orelse return null;
    return if (is_parameter_of(front, block, name)) held.span() else null;
}

pub fn wrapped_collect(calls: *Calls, front: *const Front) void {
    assert(calls.names.count() == calls.rows.count());
    assert(calls.rust.wrapped.empty());
    assert(front.language == .rust);

    for (calls.names.const_slice()) |position| {
        const held = wrapped_of(calls, front, position) orelse continue;

        calls.rust.wrapped.push(held);
    }

    assert(calls.rust.wrapped.count() <= calls.rows.count());
}

pub fn wrapped_in(
    front: *const Front,
    spans: struct { first: Span, last: Span },
    options: struct { end: u32, open_index: u32 },
) ?Span {
    assert(front.language == .rust);
    assert(options.end <= front.source.len);
    assert(spans.first.offset <= spans.last.offset);

    if (!is_wrapper(front, .{ .first = spans.first, .last = spans.last })) return null;

    return calls_module.rust_angle_argument_at(front, .{
        .end = options.end,
        .open_index = options.open_index,
        .wanted = 0,
    });
}

fn agreement_of(front: *const Front, argument: View, parameter: View.Parameter) Agreement {
    assert(argument == .rust);
    assert(argument.index() < front.node_count());
    assert(parameter.node == .rust);

    const wanted = parameter.type_of orelse return .unknown;
    const wanted_name = nominal_of(front, referenced_type_of(wanted.rust)) orelse return .unknown;
    const wanted_count = references_of(front, wanted.span());
    const mistyped = wanted_count == 0 and is_reference(front, argument);
    if (mistyped) return .clashes;

    const kind = argument.rust.kind();
    const borrows = kind == .expr_reference;
    const inner = if (kind == .expr_path) argument.rust else argument.rust.children().last();
    const passed = inner orelse return .unknown;
    if (passed.kind() != .expr_path) return .unknown;

    const bound = calls_module.declaring_view_of(front, passed.span()) orelse return .unknown;
    const held = bound.declaring.type_of() orelse {
        if (is_matched(bound.declaring)) return .untyped;

        const declaration = bound.declaring.as_declaration() orelse return .unknown;
        const value = declaration.value() orelse return .unknown;
        const clashes = wanted_count == 0 and kind == .expr_path and is_reference(front, value);
        return if (clashes) .clashes else .unknown;
    };

    const held_count = references_of(front, held.span()) + @intFromBool(borrows);

    const passed_count = switch (kind) {
        .expr_path, .expr_reference => held_count,
        .expr_unary => if (dereferences(front, argument)) held_count -% 1 else held_count,
        else => return .unknown,
    };

    if (passed_count > held_count) return .unknown;

    const passed_name = nominal_of(front, referenced_type_of(held.rust));
    const differs = (passed_count == 0) != (wanted_count == 0);

    if (differs) {
        const known = passed_count > 0 or passed_name != null;
        return if (known) .clashes else .unknown;
    }

    const alike = std.mem.eql(u8, passed_name orelse return .unknown, wanted_name);
    if (alike) return if (passed_count == wanted_count) .agrees else .unknown;
    return if (passed_count == 0) .clashes else .unknown;
}

fn aliased_by(front: *const Front, span: Span) ?View {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const head = head_of(front, span) orelse return null;
    if (head.offset != span.offset) return null;
    return alias_of(front, head);
}

fn argument_after(front: *const Front, name: Span, position: u32) ?Span {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);
    assert(position < arguments_max);

    const stop: u32 = @intCast(front.source.len);

    const open = calls_module.rust_angle_open_after(front, .{
        .end = stop,
        .offset = name.end(),
    }) orelse return null;

    return calls_module.rust_angle_argument_at(front, .{
        .end = stop,
        .open_index = open,
        .wanted = position,
    });
}

fn attribute_kind_of(front: *const Front, tokens: []const Token) AttributeKind {
    assert(front.language == .rust);
    assert(tokens.len > 0);

    for (tokens, 1..) |token, next| {
        const text = token.text(front.source);
        const is_named = std.ascii.isAlphabetic(text[0]) or text[0] == '_';
        if (!is_named) continue;
        if (std.mem.eql(u8, text, "derive")) return .derive;
        if (is_plain_attribute(text)) return .plain;

        const is_path = next < tokens.len and
            std.mem.eql(u8, tokens[next].text(front.source), "::");

        return if (is_path) .macro else .unknown;
    }

    return .plain;
}

fn base_dispatch_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    references: References,
    call: *const MethodCall,
) Dispatch {
    const source = front.source;

    assert(call.name.len > 0);
    assert(call.offset < front.source.len);
    assert(references.count <= layers_max * 2 + shape.borrowed);
    assert(shape.spelled.end() <= source.len);

    const rows = calls.functions();
    const held = shape.spelled.text(source);
    const wanted: Member = .{ .container = held, .name = call.name };
    var candidates = candidates_of(calls, front, &wanted, shape.spelled) orelse return .inner;
    const definition = definition_of(front, shape.spelled);
    const generic = is_parameter(front, shape.spelled);
    const raw = is_pointer(front, shape.outer.?);
    const pointed = references_of(front, shape.outer.?);
    var nearest: Nearest = .{
        .module = if (definition) |named| calls_module.rust_enclosing_module(named) else null,
        .wanted = .{
            .caller = call.offset,
            .spelled = .{ .applied = shape.applied, .span = base_of(front, shape.outer.?) },
        },
    };
    var rejected = candidates.rejected;

    for (0..rows.len) |_| {
        if (nearest.full()) break;

        const position = candidates.next() orelse break;
        const function = &rows[position];
        const depth = implemented_depth_of(front, function, shape) orelse {
            rejected = true;
            continue;
        };

        const bound = generic and depth > 0 and depth >= references.count;
        const outside = if (raw) depth != pointed else bound;
        const partial = definition == null and names_operand(front, function.node);
        const undecided = outside or partial;

        if (undecided) {
            rejected = true;
            continue;
        }

        var reached = Reached.of(front, function, position) orelse continue;

        reached.distance = distance_of(front, function.node, references, depth);

        nearest.add(front, reached);
    }

    rejected = rejected or nearest.rejected;

    const best = nearest.best orelse return if (rejected) .{ .wrapper = null } else .inner;
    if (nearest.tied) return .inner;

    const grouped = rejected and opens_group(front, shape.outer.?);
    const rests = grouped and !best.fit.?.applies();
    return if (rests) .{ .wrapper = null } else .{ .row = best.row };
}

fn base_implements(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    trait: Trait,
) bool {
    const source = front.source;

    assert(trait == trait.bound());
    assert(shape.spelled.end() <= source.len);

    const definition = definition_of(front, shape.spelled) orelse return trait == .clone;
    if (definition.rust.kind() == .item_trait) return header_names(front, definition, trait);
    if (derives(front, definition, trait.spelled())) return true;

    return switch (trait) {
        .@"error" => implements_by_row(calls, front, shape, .display) and
            implements_by_marker(calls, front, shape, trait),
        .exact_size_iterator => implements_by_row(calls, front, shape, .iterator) and
            implements_by_marker(calls, front, shape, trait),
        else => implements_by_row(calls, front, shape, trait),
    };
}

fn base_of(front: *const Front, span: Span) Span {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var current = span;

    for (0..layers_max) |_| {
        const layer = layer_of(front, referent_of(front, current)) orelse break;

        current = layer.inner;
    }

    return referent_of(front, current);
}

fn candidates_of(
    calls: *const Calls,
    front: *const Front,
    wanted: *const Member,
    spelled: ?Span,
) ?Candidates {
    assert(front.language == .rust);
    assert(wanted.name.len > 0);
    if (spelled) |held| assert(held.end() <= front.source.len);

    const held = members_of(calls, front, wanted);
    if (held.len == 0) return null;

    const identity: Identity = if (spelled) |name| .of(front, name) else .anywhere;
    var owners: Owners = .{ .held = calls.rust.owners.const_slice() };
    const split = std.sort.partitionPoint(u32, held, owners, Owners.is_undeclared);
    const rest = held[split..];
    var declared = rest;

    switch (identity) {
        .anywhere => {},
        .declared => |owner| {
            owners.node = owner.node;
            owners.place = owner.place;
            declared = owners.within(rest);

            if (declared.len == 0) {
                owners.node = null;
                declared = owners.within(rest);
            }
        },
        .placed => |place| {
            owners.place = place orelse 0;
            declared = if (place == null) &.{} else owners.within(rest);
        },
    }

    assert(declared.len <= rest.len);

    return .{
        .declared = declared,
        .rejected = declared.len < rest.len,
        .undeclared = held[0..split],
    };
}

fn claim_holds(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    layer: *const Layer,
    trait: Trait,
    row: ?u32,
) bool {
    assert(layer.inner.end() <= front.source.len);
    assert(shape.spelled.end() <= front.source.len);
    if (row) |held| assert(held < calls.functions().len);

    const in_scope = trait.is_prelude() or calls.rust.traits.contains(trait) or
        (row != null and row_implements(front, calls.functions()[row.?].node, trait));

    if (!in_scope) return false;
    if (layer.wrapper.always.contains(trait)) return true;

    const bound = trait.bound();
    var current = entered_of(front, shape, layer.inner);

    for (0..layers_max) |_| {
        if (bound == .clone) {
            if (is_shared_reference(front, current.outer.?)) return true;
        }

        const next = layer_of(front, current.outer.?) orelse
            return base_implements(calls, front, shape, bound);

        if (next.wrapper.always.contains(bound)) return true;
        if (!next.wrapper.when.contains(bound)) return false;

        current = entered_of(front, current, next.inner);
    }

    return false;
}

fn claim_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    layer: *const Layer,
    method: []const u8,
    row: ?u32,
) ?Claim {
    assert(method.len > 0);
    assert(layer.name.end() <= front.source.len);
    assert(shape.spelled.end() <= front.source.len);
    if (row) |position| assert(position < calls.functions().len);

    var held = layer.wrapper.claim_of(method);

    for (0..std.enums.values(Trait).len + 1) |_| {
        const claim = held orelse return null;

        switch (claim) {
            .inherent => return claim,
            .trait => |trait| {
                if (claim_holds(calls, front, shape, layer, trait, row)) return claim;

                held = layer.wrapper.claim_after(method, trait);
            },
        }
    }

    return null;
}

fn declared_name_of(front: *const Front, definition: View) ?Span {
    assert(front.language == .rust);
    assert(definition.index() < front.node_count());

    const container = definition.as_container() orelse return null;
    const token = container.name_token() orelse return null;
    return front.tokens()[token].span();
}

fn definition_of(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    if (calls_module.declaring_view_of(front, name)) |bound| {
        if (bound.declaring.category() != .@"struct") return null;
        return bound.declaring;
    }

    const enclosing = calls_module.struct_enclosing(front, name.offset) orelse return null;
    const declared = declared_name_of(front, enclosing) orelse return null;
    if (declared.offset != name.offset) return null;
    return enclosing;
}

fn dereferences(front: *const Front, argument: View) bool {
    assert(front.language == .rust);
    assert(argument.rust.kind() == .expr_unary);

    return argument.span().text(front.source)[0] == '*';
}

fn distance_of(front: *const Front, node: u32, references: References, depth: u8) u16 {
    assert(depth <= layers_max * 2);
    assert(node < front.node_count());
    assert(references.count < distance_borrowed);

    const borrows = switch (receiver_kind_at(front, node)) {
        .shared => true,
        .unique => !references.shared,
        .value => false,
    };
    const nearest = if (borrows) references.count -| 1 else references.count;
    const reached = depth <= nearest and references.count >= @intFromBool(borrows);
    const distance: u16 = if (reached) nearest - depth else distance_borrowed + depth;

    assert((distance < distance_borrowed) == reached);

    return distance;
}

fn fits_trait(front: *const Front, block: View, trait: Span) bool {
    assert(block.rust.kind() == .item_impl);
    assert(trait.end() <= front.source.len);

    const name = calls_module.rust_implementation_trait_name(front, block) orelse return false;
    const implemented = implemented_span_of(front, block) orelse return true;
    const defaulted: ?Span = if (is_declared(front, name)) null else implemented;

    for (0..arguments_max) |index| {
        const position: u32 = @intCast(index);
        const given = argument_after(front, name, position);
        const wanted = argument_after(front, trait, position);
        const default = if (position == 0) defaulted else null;
        const left = given orelse default orelse return true;
        const right = wanted orelse default orelse return true;
        const bare = given == null and wanted == null;
        if (bare) return true;

        const fit = rust_expansion.fit_of(front, .{
            .header = .{ .span = left },
            .wanted = .{ .caller = trait.offset, .spelled = .{ .span = right } },
        });
        if (fit == .differs) return false;
    }

    return true;
}

fn header_names(front: *const Front, definition: View, trait: Trait) bool {
    assert(definition.rust.kind() == .item_trait);
    assert(front.language == .rust);

    const tokens = front.tokens()[definition.token_start()..definition.token_end()];

    for (tokens, 0..) |token, index| {
        if (token.kind != .block_start) continue;

        return names_token(front, tokens[0..index], trait.spelled());
    }

    return false;
}

fn implemented_depth_of(
    front: *const Front,
    function: *const Calls.Function,
    shape: Shape,
) ?u8 {
    assert(function.node < front.node_count());
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    const held = front.view(function.node) orelse return null;
    const block = held.parent() orelse return 0;
    if (block.category() != .@"struct") return 0;
    if (block.rust.kind() != .item_impl) return 0;

    const span = implemented_span_of(front, block) orelse return 0;
    if (layer_of(front, span) != null) return null;

    const wanted = head_of(front, shape.outer orelse return null) orelse return null;
    const spelled = head_of(front, span) orelse return null;
    const given = head_of(front, unaliased_span_of(front, spelled)) orelse return null;
    const itself = std.mem.eql(u8, wanted.text(front.source), "Self");
    const head = if (itself) self_head_of(front, wanted) orelse shape.spelled else wanted;
    const spread = is_pointer(front, span) and is_parameter_of(front, block, given);
    const pair: TextPair = .{
        .first = container_unaliased_of(front, head).text(front.source),
        .second = container_unaliased_of(front, given).text(front.source),
    };
    const same = spread or names_equal(.rust, &pair);

    return if (same) references_of(front, span) else null;
}

fn implemented_span_of(front: *const Front, definition: View) ?Span {
    assert(definition == .rust);
    assert(definition.rust.kind() == .item_impl);

    const held = implemented_type_of(front, definition) orelse return null;
    const span = held.span();

    assert(span.end() <= front.source.len);

    return span;
}

fn implemented_span_over(front: *const Front, function: View) ?Span {
    assert(function == .rust);
    assert(function.index() < function.node_count());

    const block = function.parent() orelse return null;
    if (block.rust.kind() != .item_impl) return null;
    return implemented_span_of(front, block);
}

fn implemented_type_of(front: *const Front, definition: View) ?RustView {
    assert(definition == .rust);
    assert(definition.rust.kind() == .item_impl);

    return unaliased_type_of(front, type_of(definition) orelse return null);
}

fn implements_alike(front: *const Front, functions: NodePair) bool {
    assert(functions.first < front.node_count());
    assert(functions.second < front.node_count());

    const function = front.view(functions.first) orelse return false;
    const other = front.view(functions.second) orelse return false;
    const block = function.parent() orelse return false;
    const block_other = other.parent() orelse return false;
    const trait_other = implemented_trait_of(block_other);
    const first = implemented_trait_of(block) orelse return trait_other == null;
    const second = trait_other orelse return false;
    return std.mem.eql(u8, first.span().text(front.source), second.span().text(front.source));
}

fn implements_by_marker(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    trait: Trait,
) bool {
    const source = front.source;

    assert(marker_traits.contains(trait));
    assert(shape.spelled.end() <= source.len);

    const held = shape.spelled.text(source);

    for (calls.rust.markers.const_slice()) |*marker| {
        if (marker.trait != trait) continue;
        if (std.mem.eql(u8, marker.name.text(source), held)) return true;
    }

    return calls.rust.markers.full();
}

fn implements_by_row(calls: *const Calls, front: *const Front, shape: Shape, trait: Trait) bool {
    assert(shape.spelled.end() <= front.source.len);
    assert(front.language == .rust);

    const method = required_method_of(trait) orelse return false;
    const rows = calls.functions();
    const wanted: Member = .{ .container = shape.spelled.text(front.source), .name = method };
    var candidates = candidates_of(calls, front, &wanted, shape.spelled) orelse return false;

    for (0..rows.len) |_| {
        const position = candidates.next() orelse return false;
        if (row_implements(front, rows[position].node, trait)) return true;
    }

    return false;
}

fn is_blanket(front: *const Front, function: u32, query: *const DeclaredQuery) bool {
    assert(front.language == .rust);
    assert(function < front.node_count());
    assert(query.name.end() <= front.source.len);

    const held = front.view(function) orelse return false;
    const block = held.parent() orelse return false;
    if (block.rust.kind() != .item_impl) return false;

    const span = implemented_span_of(front, block) orelse return false;
    if (!is_word(front, span)) return false;
    if (!is_parameter_of(front, block, span)) return false;
    return query.trait != null or block.span().contains(query.name.offset);
}

fn is_chosen_by_type(function: View) bool {
    assert(function == .rust);
    assert(function.category() == .function);

    const block = function.parent() orelse return false;
    if (block.rust.kind() != .item_impl) return false;

    const path = implemented_trait_of(block) orelse return false;
    const segment = path.children_of(.path_segment).last() orelse return false;
    var children = segment.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return false;

        switch (child.kind()) {
            .assoc_type, .ident, .lifetime => {},
            else => return true,
        }
    }

    return false;
}

fn is_derived_in(front: *const Front, tokens: []const Token, trait: []const u8) bool {
    assert(front.language == .rust);
    assert(tokens.len <= front.tokens().len);
    assert(trait.len > 0);

    var is_derived = false;

    for (tokens) |token| {
        const text = token.text(front.source);

        if (scan.word_in(&.{ "derive", "derive_const" }, text)) {
            is_derived = true;
        } else if (std.mem.eql(u8, text, ")")) {
            is_derived = false;
        } else {
            const is_named = is_derived and std.mem.eql(u8, text, trait);
            if (is_named) return true;
        }
    }

    return false;
}

fn is_macro_applied(front: *const Front, tokens: []const Token) bool {
    assert(front.language == .rust);
    assert(tokens.len > 0);

    var has_name = false;
    var is_derived = false;

    for (tokens, 1..) |token, next| {
        const text = token.text(front.source);
        const is_named = std.ascii.isAlphabetic(text[0]) or text[0] == '_';

        if (!is_named) {
            if (std.mem.eql(u8, text, ")")) is_derived = false;
            continue;
        }

        if (!has_name) {
            if (!is_plain_attribute(text)) return true;

            has_name = true;
        }

        if (std.mem.eql(u8, text, "derive")) {
            is_derived = true;
            continue;
        }

        const is_prefix = next < tokens.len and
            std.mem.eql(u8, tokens[next].text(front.source), "::");
        const is_checked = is_derived and !is_prefix;
        if (!is_checked) continue;
        if (!scan.word_in(&derived_traits, text)) return true;
    }

    return false;
}

fn is_matched(declaring: View) bool {
    assert(declaring == .rust);
    assert(declaring.index() < declaring.node_count());

    return switch (declaring.rust.kind()) {
        .field_pat, .pat_ident, .pat_struct, .pat_tuple, .pat_tuple_struct => true,
        else => false,
    };
}

pub fn is_member(front: *const Front, function: *const Calls.Function) bool {
    assert(front.language == .rust);
    assert(function.node < front.node_count());

    if (function.container == null) return false;

    const held = front.view(function.node) orelse return false;
    if (held.category() == .lambda) return false;

    const block = held.parent() orelse return false;

    return switch (block.rust.kind()) {
        .item_impl, .item_trait => true,
        else => front.has_diagnostics(),
    };
}

fn is_member_declared(front: *const Front, function: View) bool {
    assert(front.language == .rust);
    assert(function.index() < front.node_count());

    const block = function.parent() orelse return true;
    if (block.rust.kind() != .item_impl) return true;

    const trait = calls_module.rust_implementation_trait_name(front, block) orelse return true;
    if (declared_type_of(front, trait) != null) return true;

    const span = implemented_span_of(front, block) orelse return true;
    const name = head_of(front, span) orelse return true;
    return declared_type_of(front, name) != null;
}

fn is_parameter_of(front: *const Front, block: View, name: Span) bool {
    assert(block.rust.kind() == .item_impl);
    assert(name.end() <= front.source.len);

    const bound = calls_module.declaring_view_of(front, name) orelse return false;
    if (bound.declaring.rust.kind() != .type_param) return false;
    return block.span().contains(bound.name.offset);
}

fn is_particular(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const tokens = tokens_in(front, span);
    if (names_token(front, tokens, "_")) return false;
    if (names_token(front, tokens, "<")) return true;
    if (opens_group(front, span)) return true;
    return alias_of(front, head_of(front, span) orelse return false) != null;
}

fn is_pin(front: *const Front, name: Span) bool {
    assert(name.end() <= front.source.len);
    assert(name.length > 0);

    return std.mem.eql(u8, name.text(front.source), "Pin");
}

fn is_plain_attribute(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return scan.word_in(&plain_attributes, name) or std.mem.startsWith(u8, name, "rustc_");
}

fn is_pointer(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const tokens = tokens_in(front, span);
    if (tokens.len == 0) return false;
    return std.mem.eql(u8, tokens[0].text(front.source), "*");
}

fn is_reference(front: *const Front, value: View) bool {
    assert(value == .rust);
    assert(value.index() < front.node_count());

    switch (value.rust.kind()) {
        .expr_lit => {},
        .expr_reference => return true,
        else => return false,
    }

    const text = value.span().text(front.source);
    return text[text.len - 1] == '"' or text[text.len - 1] == '#';
}

fn is_rivaled(front: *const Front, call: Call, target: View) bool {
    assert(target == .rust);
    assert(call.view == .rust);
    assert(target.index() < front.node_count());

    if (target.category() != .function) return false;
    if (!is_chosen_by_type(target)) return false;
    if (names_trait(call)) return false;

    const block = target.parent() orelse return false;
    const trait = calls_module.rust_implementation_trait_name(front, block) orelse return false;
    const span = implemented_span_of(front, block) orelse return false;
    const name = head_of(front, span) orelse return false;
    const definition = declared_type_of(front, name) orelse return false;
    if (!derives(front, definition, trait.text(front.source))) return false;

    const function = target.as_function() orelse return false;
    const received = function.receiver() != null and call.receiver() == null;
    var arguments = call.arguments();
    var parameters = function.parameters();

    if (function.receiver() != null) _ = parameters.next();
    if (received) _ = arguments.next();

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse return true;
        const parameter = parameters.next() orelse return true;
        if (agreement_of(front, argument, parameter) == .agrees) return false;
    }

    return true;
}

fn is_skippable(front: *const Front, options: *const struct { above: View, held: View }) bool {
    assert(front.language == .rust);
    assert(options.above.index() < options.held.index());

    const tokens = front.tokens();

    const before = stream.significant_previous(
        tokens,
        options.held.token_start(),
    ) orelse return false;

    if (before < options.above.token_start()) return false;

    const last = tokens[before];
    const text = last.text(front.source);

    return switch (options.above.rust.kind()) {
        .arm => true,
        .expr_binary => last.is_punctuation(.ampersand_double) or
            last.is_punctuation(.bar_double),
        .expr_for_loop, .expr_if, .expr_while => !scan.word_in(&.{ "if", "in", "while" }, text),
        .local => std.mem.eql(u8, text, "else"),
        else => false,
    };
}

fn is_slice(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    if (std.mem.eql(u8, span.text(front.source), "str")) return true;
    return slice_element_of(front, span) != null;
}

fn is_unconditional(front: *const Front, options: *const struct { call: View, owner: View }) bool {
    assert(front.language == .rust);
    assert(options.owner.index() < options.call.index());

    var held = options.call;
    var stop = options.call.span().offset;

    for (0..frame_depth_max) |_| {
        const above = held.parent() orelse return false;
        if (above.index() == options.owner.index()) break;
        if (is_skippable(front, &.{ .above = above, .held = held })) return false;

        if (above.rust.kind() == .expr_loop) {
            const start = above.span().offset;
            const before: Span = .between(.{ .start = start, .stop = options.call.span().offset });
            if (leaves_a_loop(front, before)) return false;
        }

        if (above.rust.kind() == .expr_return) stop = above.span().offset;

        held = above;
    }

    var before: ?Token = null;

    for (tokens_in(front, .between(.{ .start = held.span().offset, .stop = stop }))) |token| {
        if (!Token.is_significant(token.kind)) continue;
        if (leaves_at(front.source, before, token)) return false;

        before = token;
    }

    return true;
}

fn is_word(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const head = head_of(front, span) orelse return false;
    return std.meta.eql(head, span);
}

fn item_around(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const module = module_around(front, name) orelse return null;
    const segment = front.view_at(.name, name.offset) orelse return null;

    const index = item_in(front, .{
        .from = calls_module.rust_enclosing_module(segment),
        .module = module,
        .name = name.text(front.source),
        .wanted = .type,
    }) orelse return null;

    const declared = front.view(front.bindings().at(index).node) orelse return null;
    return declared.declaring_of();
}

fn layer_of(front: *const Front, span: Span) ?Layer {
    const source = front.source;

    assert(front.language == .rust);
    assert(span.end() <= source.len);

    const bare = calls_module.rust_type_strip_prefix(front, span) orelse return null;
    const tokens = tokens_in(front, bare);
    if (tokens.len == 0) return null;
    if (tokens[0].is_punctuation(.bracket_open)) return null;
    if (tokens[0].is_punctuation(.paren_open)) return null;

    const first = calls_module.name_first_in(front, bare) orelse return null;
    const last = calls_module.path_last_of(front, .{ .first = first, .second = bare });
    if (!is_wrapper(front, .{ .first = first, .last = last })) return null;

    const open = calls_module.rust_angle_open_after(front, .{
        .end = bare.end(),
        .offset = last.end(),
    }) orelse
        return null;

    const inner = calls_module.rust_angle_argument_at(front, .{
        .end = bare.end(),
        .open_index = open,
        .wanted = 0,
    }) orelse return null;

    if (is_pin(front, last)) return pinned_layer_of(front, .{ .name = last, .pointer = inner });

    return .{
        .inner = inner,
        .name = last,
        .wrapper = rust_wrapper.wrapper_of(last.text(source)).?,
    };
}

fn layered_dispatch_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    call: *const MethodCall,
) Dispatch {
    assert(front.language == .rust);
    assert(call.name.len > 0);
    assert(call.offset < front.source.len);
    assert(shape.spelled.end() <= front.source.len);

    if (shape.sliced) return sliced_dispatch_of(calls, front, shape, call);

    const outer = shape.outer orelse {
        if (!shape.indexed) return .inner;
        if (calls.method_in(front, &shape, call.name) == null) return .inner;
        return .{ .wrapper = null };
    };

    const copies = scan.word_in(&reference_copies, call.name);
    var current = shape;
    var guard = shape.guard;
    var references: References = .{ .count = shape.borrowed, .shared = shape.shared };

    if (guard == null) {
        references.count +|= references_of(front, outer);

        if (shape.borrowed == 0) references.shared = is_shared_reference(front, outer);
    }

    for (0..layers_max) |_| {
        const layer: Layer = if (guard) |wrapper|
            .{ .inner = outer, .name = outer, .wrapper = wrapper }
        else
            layer_of(front, current.outer.?) orelse {
                const copied = copies and references.count > 1;
                if (copied) return .{ .wrapper = shape };
                return base_dispatch_of(calls, front, current, references, call);
            };

        if (wrapper_row_of(calls, front, current, &layer, call)) |row| return .{ .row = row };

        const held = calls.method_in(front, &shape, call.name);

        if (held) |row| {
            if (receives_wrapped(front, calls.functions()[row].node, layer.wrapper)) return .inner;
        }

        if (claim_of(calls, front, current, &layer, call.name, held)) |claim| {
            return .{ .wrapper = yielded_of(front, current, &layer, claim) };
        }

        const copied = copies and references.count > 0;
        if (copied) return .{ .wrapper = shape };

        current = entered_of(front, current, layer.inner);
        guard = null;
        references = .{
            .count = references_of(front, current.outer.?),
            .shared = is_shared_reference(front, current.outer.?),
        };
    }

    return .inner;
}

fn leaves_a_loop(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    for (tokens_in(front, span)) |token| {
        if (scan.word_in(&loop_exits, token.text(front.source))) return true;
    }

    return false;
}

fn leaves_at(source: []const u8, before: ?Token, token: Token) bool {
    assert(token.length > 0);
    assert(token.end() <= source.len);

    if (before) |held| assert(held.end() <= token.offset);

    const text = token.text(source);
    if (scan.word_in(&.{ "?", "return" }, text)) return true;

    const held = before orelse return false;
    if (held.is_keyword(.@"break")) return text[0] == '\'';
    if (held.kind != .identifier) return false;
    if (!token.is_punctuation(.bang)) return false;

    return prelude.macro_origin(held.text(source)) == null;
}

fn module_around(front: *const Front, name: Span) ?u32 {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const segment = front.view_at(.name, name.offset) orelse return null;
    if (segment.rust.kind() != .path_segment) return null;

    const path = segment.parent() orelse return null;
    if (path.rust.kind() != .path) return null;
    return module_of(front, path, segment.rust);
}

fn module_entered(front: *const Front, path: View, first: RustView) ?u32 {
    assert(path == .rust);
    assert(first.kind() == .path_segment);
    assert(path.index() < first.index());

    if (path.token_start() != first.token_start()) return null;

    const enclosing = calls_module.rust_enclosing_module(path);
    const name = (first.child_first_of(.ident) orelse return null).span();
    const text = name.text(front.source);

    if (std.mem.eql(u8, text, "crate")) {
        const next = path.rust.child_at(1) orelse return null;
        const held = next.child_first_of(.ident) orelse return null;
        return if (crate_holds(front, held.span().text(front.source))) 0 else null;
    }

    if (std.mem.eql(u8, text, "self")) return enclosing;
    if (std.mem.eql(u8, text, "super")) return module_above(front, enclosing);
    if (path.index() < front.node_count()) return module_bound(front, name);

    const binding = declared_from(front, &.{
        .is_qualified = true,
        .name = name,
        .node = rust_fragment.origin_of(front, path.rust).index(),
        .wanted = .type,
    }) orelse return null;

    return module_declared_by(front, binding);
}

fn module_name_of(front: *const Front, module: View) ?[]const u8 {
    assert(module == .rust);
    assert(module.index() < front.node_count());

    if (module.rust.kind() != .item_mod) return null;

    const name = module.rust.child_first_of(.ident) orelse return null;
    return name.span().text(front.source);
}

fn module_opened(declaring: View) ?u32 {
    assert(declaring == .rust);
    assert(declaring.index() < declaring.node_count());

    if (declaring.rust.kind() != .item_mod) return null;
    if (!declaring.rust.holds(.brace_open)) return null;
    return declaring.index();
}

fn names_namesake(front: *const Front, call: Call, container: ?Span) bool {
    assert(front.language == .rust);
    assert(call.view.index() < front.node_count());
    if (container) |held| assert(held.end() <= front.source.len);

    return is_namesake(front, type_named_by(call) orelse return false, container);
}

fn names_operand(front: *const Front, node: u32) bool {
    assert(node < front.node_count());
    assert(front.language == .rust);

    const function = front.view(node) orelse return false;
    const block = function.parent() orelse return false;
    if (block.category() != .@"struct") return false;

    const name = calls_module.rust_implementation_trait_name(front, block) orelse return false;
    if (!scan.word_in(&.{ "PartialEq", "PartialOrd" }, name.text(front.source))) return false;

    const stop = function.span().offset;

    return calls_module.rust_angle_open_after(front, .{
        .end = stop,
        .offset = name.end(),
    }) != null;
}

fn names_parameter(front: *const Front, argument: View, parameter: View.Parameter) bool {
    assert(argument == .rust);
    assert(argument.span().end() <= front.source.len);
    assert(parameter.node == .rust);

    const name = parameter.name orelse return false;
    const text = front.tokens()[name].text(front.source);
    return std.mem.eql(u8, argument.span().text(front.source), text);
}

fn names_token(front: *const Front, tokens: []const Token, name: []const u8) bool {
    assert(name.len > 0);
    assert(tokens.len <= front.tokens().len);

    for (tokens) |token| {
        if (std.mem.eql(u8, token.text(front.source), name)) return true;
    }

    return false;
}

fn names_trait(call: Call) bool {
    assert(call.view == .rust);
    assert(call.view.category() == .call);

    const callee = qualified_callee_of(call) orelse return false;
    return calls_module.rust_qualified_trait_name(callee) != null;
}

fn nominal_of(front: *const Front, held: RustView) ?[]const u8 {
    assert(front.language == .rust);
    assert(held.index() < front.node_count());

    if (held.kind() != .type_path) return null;

    const path = held.child_first() orelse return null;
    if (path.kind() != .path) return null;

    const segments = path.children_of(.path_segment);
    var rest = segments;
    const first = rest.next() orelse return null;
    const last = segments.last() orelse return null;
    const root = (first.child_first_of(.ident) orelse return null).span();
    const name = (last.child_first_of(.ident) orelse return null).span();
    if (std.mem.eql(u8, root.text(front.source), "Self")) return null;

    if (calls_module.declaring_view_of(front, root)) |bound| {
        switch (bound.declaring.rust.kind()) {
            .item_enum, .item_mod, .item_struct, .item_union, .use_name => {},
            else => return null,
        }
    }

    return name.text(front.source);
}

fn opens_group(front: *const Front, span: Span) bool {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const tokens = tokens_in(front, referent_of(front, span));
    if (tokens.len == 0) return false;
    return tokens[0].is_punctuation(.bracket_open) or tokens[0].is_punctuation(.paren_open);
}

fn passed_of(front: *const Front, call: Call, target: View) ?Passed {
    assert(call.view == .rust);
    assert(target.index() < front.node_count());

    const function = target.as_function() orelse return .parameters;
    const signature = target.rust.child_first_of(.signature) orelse return .parameters;
    const received = function.receiver() != null;
    const typed = is_chosen_by_type(target);
    var arguments = call.arguments();
    var parameters = function.parameters();
    var passed: Passed = .itself;

    if (received) {
        _ = parameters.next();

        const held = call.receiver() orelse arguments.next() orelse return null;
        if (!names_itself(front, held.span())) passed = .parameters;
    } else {
        if (call.receiver() != null) return null;
    }

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse {
            if (parameters.next() == null) return passed;
            return if (varies(signature)) passed else null;
        };

        const parameter = parameters.next() orelse
            return if (varies(signature)) passed else null;

        if (typed) {
            switch (agreement_of(front, argument, parameter)) {
                .agrees, .unknown => {},
                .clashes => return null,
                .untyped => if (!is_member_declared(front, target)) return null,
            }
        }

        if (!names_parameter(front, argument, parameter)) passed = .others;
    }

    return passed;
}

fn path_callee_of(call: Call) ?View {
    assert(call.view == .rust);
    assert(call.view.category() == .call);

    if (call.view.rust.kind() != .expr_call) return null;

    const callee = call.callee() orelse return null;
    return if (callee.rust.kind() == .expr_path) callee else null;
}

fn pinned_layer_of(front: *const Front, options: struct { name: Span, pointer: Span }) ?Layer {
    assert(is_pin(front, options.name));
    assert(options.pointer.offset >= options.name.end());

    if (reference_peeled(front, options.pointer)) |peeled| {
        const kind: Pointer = if (is_shared_reference(front, options.pointer))
            .reference
        else
            .reference_mut;

        return .{ .inner = peeled.rest, .name = options.name, .wrapper = kind.pinned() };
    }

    const held = pointer_layer_of(front, options.pointer) orelse
        return .{ .inner = options.pointer, .name = options.name, .wrapper = Pointer.box.pinned() };
    const shared = held.wrapper.always.contains(.clone);
    const kind: Pointer = if (shared) .shared else .box;

    return .{ .inner = held.inner, .name = options.name, .wrapper = kind.pinned() };
}

fn place_of(front: *const Front, holder: ?View) u64 {
    assert(front.language == .rust);
    if (holder) |held| assert(held.index() < front.node_count());

    var current = holder;
    var hasher: std.hash.Wyhash = .init(0);

    for (0..frame_depth_max) |_| {
        const held = current orelse break;
        const index = held.index();
        if (index == 0) break;

        const name = module_name_of(front, held) orelse {
            hasher.update(std.mem.asBytes(&index));
            break;
        };

        hasher.update(std.mem.cutPrefix(u8, name, "r#") orelse name);
        hasher.update("::");

        current = held.parent();
    }

    return hasher.final();
}

fn pointer_layer_of(front: *const Front, span: Span) ?Layer {
    const source = front.source;

    assert(front.language == .rust);
    assert(span.end() <= source.len);

    const first = calls_module.name_first_in(front, span) orelse return null;
    const last = calls_module.path_last_of(front, .{ .first = first, .second = span });
    const wrapper = rust_wrapper.wrapper_of(last.text(source)) orelse return null;

    const open = calls_module.rust_angle_open_after(front, .{
        .end = span.end(),
        .offset = last.end(),
    }) orelse
        return null;

    const inner = calls_module.rust_angle_argument_at(front, .{
        .end = span.end(),
        .open_index = open,
        .wanted = 0,
    }) orelse return null;

    return .{ .inner = inner, .name = last, .wrapper = wrapper };
}

fn qualified_callee_of(call: Call) ?View {
    assert(call.view == .rust);
    assert(call.view.category() == .call);

    const callee = path_callee_of(call) orelse return null;
    const first = callee.rust.child_first() orelse return null;
    return if (first.kind() == .path) null else callee;
}

fn receiver_kind_at(front: *const Front, node: u32) Receiver {
    assert(node < front.node_count());
    assert(front.language == .rust);

    const view = front.view(node) orelse return .value;
    const function = view.as_function() orelse return .value;
    const receiver = function.receiver() orelse return .value;
    return receiver_kind_of(front, receiver.span());
}

fn receiver_kind_of(front: *const Front, span: Span) Receiver {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var held = span;

    for (tokens_in(front, span)) |token| {
        if (!token.is_punctuation(.colon)) continue;

        held = .between(.{ .start = token.end(), .stop = span.end() });

        break;
    }

    if (reference_peeled(front, held) == null) return .value;
    return if (is_shared_reference(front, held)) .shared else .unique;
}

fn receiver_of(front: *const Front, name: Span) ?Receiver {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const bound = calls_module.declaring_view_of(front, name) orelse return null;
    var current = bound.declaring;

    for (0..frame_depth_max) |_| {
        if (current.rust.kind() == .receiver) return receiver_kind_of(front, current.span());

        current = current.parent() orelse return null;
    }

    return null;
}

fn receives_wrapped(front: *const Front, node: u32, wrapper: *const Wrapper) bool {
    assert(node < front.node_count());
    assert(wrapper.name.len > 0);

    const function = (front.view(node) orelse return false).as_function() orelse return false;
    const receiver = function.receiver() orelse return false;
    const tokens = tokens_in(front, receiver.span());

    for (tokens, 0..) |token, index| {
        if (token.is_punctuation(.colon)) {
            const span: Span = .between(.{
                .start = token.end(),
                .stop = receiver.span().end(),
            });
            const layer = layer_of(front, span) orelse return false;

            assert(index < tokens.len);

            return std.mem.eql(u8, layer.wrapper.name, wrapper.name);
        }
    }

    return false;
}

fn reference_peeled(front: *const Front, span: Span) ?Peeled {
    const source = front.source;

    assert(front.language == .rust);
    assert(span.end() <= source.len);

    const tokens = tokens_in(front, span);
    if (tokens.len < 2) return null;

    const first = tokens[0].text(source);
    if (!scan.word_in(&.{ "&", "&&", "*" }, first)) return null;

    var start: u32 = 1;

    if (std.mem.eql(u8, tokens[start].text(source), "'")) start += 2;
    if (start >= tokens.len) return null;
    if (scan.word_in(&.{ "const", "mut" }, tokens[start].text(source))) start += 1;
    if (start >= tokens.len) return null;

    const twice = std.mem.eql(u8, first, "&&");

    return .{
        .borrowed = if (twice) 1 else 0,
        .rest = .between(.{ .start = tokens[start].offset, .stop = span.end() }),
    };
}

fn referenced_type_of(held: RustView) RustView {
    assert(held.kind().is_type());

    var current = held;

    for (0..layers_max) |_| {
        if (current.kind() != .type_reference) return current;

        const inner = current.children().last() orelse return current;
        if (!inner.kind().is_type()) return current;

        assert(inner.index() > current.index());

        current = inner;
    }

    return current;
}

fn referent_of(front: *const Front, span: Span) Span {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var current = span;

    for (0..layers_max) |_| {
        const peeled = reference_peeled(front, current) orelse break;

        current = peeled.rest;
    }

    assert(current.end() == span.end());

    return current;
}

fn renamed_of(front: *const Front, shape: Shape) Shape {
    assert(front.language == .rust);
    assert(shape.spelled.end() <= front.source.len);

    if (alias_of(front, shape.spelled) != null) return shape;

    var held = shape;

    held.spelled = container_unaliased_of(front, shape.spelled);

    return held;
}

fn required_method_of(trait: Trait) ?[]const u8 {
    assert(trait == trait.bound());

    return switch (trait) {
        .as_mut,
        .as_reference,
        .borrow,
        .borrow_mut,
        .clone,
        .deref,
        .deref_mut,
        .hash,
        .into,
        .read,
        .seek,
        .try_into,
        .write,
        => trait.methods()[0],
        .buffered_read => "fill_buf",
        .debug, .display => "fmt",
        .double_ended_iterator => "next_back",
        .future => "poll",
        .hasher => "finish",
        .iterator => "next",
        .ord => "cmp",
        .partial_eq => "eq",
        .partial_ord => "partial_cmp",
        .any, .@"error", .exact_size_iterator, .to_owned, .to_string => null,
    };
}

fn root_of(path: []const u8) []const u8 {
    assert(path.len <= std.math.maxInt(u32));

    const stop = std.mem.findScalar(u8, path, ':') orelse path.len;
    return scan.trim_ascii(path[0..stop]);
}

fn row_implements(front: *const Front, node: u32, trait: Trait) bool {
    assert(node < front.node_count());
    assert(front.language == .rust);

    const function = front.view(node) orelse return false;
    const block = function.parent() orelse return false;
    if (block.category() != .@"struct") return false;

    const name = calls_module.rust_implementation_trait_name(front, block) orelse return false;
    if (!std.mem.eql(u8, name.text(front.source), trait.spelled())) return false;
    return !is_declared(front, name);
}

fn scope_of(front: *const Front, module: u32) ?u32 {
    assert(front.language == .rust);
    assert(module < front.node_count());

    return switch (front.bindings()) {
        .rust => |semantic| if (module == 0) 0 else semantic.extension.container_of(module),
        else => null,
    };
}

fn segment_last_of(path: []const u8) []const u8 {
    assert(path.len <= std.math.maxInt(u32));

    const start = if (std.mem.findScalarLast(u8, path, ':')) |index| index + 1 else 0;
    return scan.trim_ascii(path[start..]);
}

fn slice_element_of(front: *const Front, span: Span) ?Span {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const first = stream.index_starting_from(Token, tokens, span.offset);
    if (first >= tokens.len) return null;
    if (!tokens[first].is_punctuation(.bracket_open)) return null;

    const element = calls_module.rust_bracket_element(front, .{
        .end = span.end(),
        .open_index = first,
    }) orelse return null;

    if (front.source[element.end()] != ']') return null;
    return element;
}

fn slice_fit_of(
    front: *const Front,
    element: ?Span,
    options: struct { caller: u32, function: u32 },
) Fit {
    assert(front.language == .rust);
    assert(options.function < front.node_count());
    assert(options.caller < front.source.len);
    if (element) |held| assert(held.end() <= front.source.len);

    const held = front.view(options.function) orelse return .differs;
    const span = implemented_span_over(front, held) orelse return .differs;
    const text = span.text(front.source);
    if (std.mem.eql(u8, text, "str")) return if (element == null) .same else .differs;

    const inner = slice_element_of(front, span) orelse return .differs;
    return rust_expansion.fit_of(front, .{
        .header = .{ .span = inner },
        .wanted = .{
            .caller = options.caller,
            .spelled = .{ .span = element orelse return .differs },
        },
    });
}

fn sliced_dispatch_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    call: *const MethodCall,
) Dispatch {
    assert(shape.sliced);
    assert(call.name.len > 0);
    assert(call.offset < front.source.len);
    assert(shape.spelled.end() <= front.source.len);

    const spelled = shape.spelled.text(front.source);
    const owns = std.mem.eql(u8, spelled, "String") and definition_of(front, shape.spelled) == null;
    const element = if (owns) null else shape.element;
    const named = if (element) |held| head_of(front, held) orelse held else shape.spelled;
    const container = if (owns) "str" else named.text(front.source);
    const rows = calls.functions();
    const wanted: Member = .{ .container = container, .name = call.name };
    const identified = if (owns) null else named;
    var nearest: Nearest = .{ .module = null };
    var candidates = candidates_of(calls, front, &wanted, identified) orelse
        return .{ .wrapper = null };

    for (0..rows.len) |_| {
        if (nearest.full()) break;

        const position = candidates.next() orelse break;
        const function = &rows[position];
        var reached = Reached.of(front, function, position) orelse continue;

        reached.fit = slice_fit_of(front, element, .{
            .caller = call.offset,
            .function = function.node,
        });

        nearest.add(front, reached);
    }

    const row = nearest.row() orelse return .{ .wrapper = null };
    return .{ .row = row };
}

fn spells_receiver(front: *const Front, call: Call, target: View) bool {
    assert(call.view == .rust);
    assert(front.language == .rust);
    assert(target.index() < front.node_count());

    const block = target.parent() orelse return false;
    if (block.rust.kind() != .item_impl) return false;

    const named = type_named_by(call) orelse return false;
    const held = type_of(block) orelse return false;
    if (held.kind() != .type_path) return false;

    const path = held.child_first_of(.path) orelse return false;
    const segment = path.children_of(.path_segment).last() orelse return false;
    const ident = segment.child_first_of(.ident) orelse return false;

    const pair: TextPair = .{
        .first = named.text(front.source),
        .second = ident.text(front.source),
    };
    if (!names_equal(.rust, &pair)) return false;

    var arguments = call.arguments();
    const receiver = arguments.next() orelse return false;

    return names_itself(front, receiver.span());
}

fn type_named_by(call: Call) ?Span {
    assert(call.view == .rust);
    assert(call.view.category() == .call);

    if (qualified_callee_of(call)) |callee| return calls_module.rust_qself_type_name(callee);

    const callee = path_callee_of(call) orelse return null;
    const path = callee.rust.child_first_of(.path) orelse return null;
    var segments = path.children_of(.path_segment);
    var held: ?RustView = null;
    var last: ?RustView = null;

    for (0..child_count_max) |_| {
        const next = segments.next() orelse break;

        held = last;
        last = next;
    }

    const named = held orelse return null;
    const ident = named.child_first_of(.ident) orelse return null;
    return ident.span();
}

fn type_of(definition: View) ?RustView {
    assert(definition == .rust);
    assert(definition.index() < definition.node_count());

    var children = definition.rust.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        if (child.kind().is_type()) return child;
    }

    return null;
}

fn unaliased_of(front: *const Front, shape: Shape) ?Shape {
    assert(front.language == .rust);
    assert(!shape.sliced);
    assert(shape.spelled.end() <= front.source.len);

    const definition = alias_of(front, shape.spelled) orelse return null;
    const span = type_span_of(definition) orelse return null;
    var held = calls_module.rust_type_shape(front, span) orelse return null;
    if (is_parameter(front, held.spelled)) return null;

    const outer = shape.outer orelse shape.spelled;
    const base = based_of(front, .{ .applied = shape.applied, .span = outer });

    held.applied = base.applied orelse base.span;

    if (layer_of(front, referent_of(front, outer)) != null) return held;

    held.borrowed = shape.borrowed +| references_of(front, outer);
    held.guard = shape.guard;
    held.shared = if (shape.borrowed > 0) shape.shared else is_shared_reference(front, outer);

    return held;
}

fn unaliased_span_of(front: *const Front, span: Span) Span {
    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    const definition = aliased_by(front, span) orelse return span;
    const held = type_of(definition) orelse return span;
    return unaliased_type_of(front, held).span();
}

fn unaliased_type_of(front: *const Front, held: RustView) RustView {
    assert(front.language == .rust);
    assert(held.kind().is_type());

    var current = held;

    for (0..aliases_max) |_| {
        const definition = aliased_by(front, current.span()) orelse return current;

        current = type_of(definition) orelse return current;
    }

    return current;
}

fn varies(signature: RustView) bool {
    assert(signature.kind() == .signature);

    if (signature.child_first_of(.variadic) != null) return true;

    var children = signature.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return false;
        if (child.child_first_of(.attribute) != null) return true;
    }

    return false;
}

fn wrapped_of(calls: *const Calls, front: *const Front, position: u32) ?Wrapped {
    const rows = calls.functions();

    assert(front.language == .rust);
    assert(position < rows.len);

    const node = rows[position].node;
    const function = front.view(node) orelse return null;
    const block = function.parent() orelse return null;
    if (block.category() != .@"struct") return null;
    if (block.rust.kind() != .item_impl) return null;

    const span = implemented_span_of(front, block) orelse return null;
    if (reference_peeled(front, span) != null) return null;

    const layer = layer_of(front, span) orelse return null;
    if (names_operand(front, node)) return null;

    if (calls_module.name_first_in(front, layer.inner) == null) return null;

    return .{
        .header = .{ .applied = type_span_of(block), .span = layer.inner },
        .row = position,
        .wrapper = layer.wrapper,
    };
}

fn wrapper_row_of(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    layer: *const Layer,
    call: *const MethodCall,
) ?u32 {
    const source = front.source;
    const rows = calls.functions();
    const wrapped = calls.rust.wrapped.const_slice();

    assert(call.name.len > 0);
    assert(call.offset < front.source.len);
    assert(layer.inner.end() <= source.len);
    assert(shape.spelled.end() <= source.len);
    assert(wrapped.len <= rows.len);

    if (wrapped.len == 0) return null;

    const bound: WrappedBound = .{ .functions = rows, .name = call.name, .source = source };
    const wanted: Wanted = .{
        .caller = call.offset,
        .spelled = .{ .applied = shape.applied, .span = layer.inner },
    };
    var nearest: Nearest = .{ .module = null };

    for (wrapped[std.sort.partitionPoint(Wrapped, wrapped, bound, WrappedBound.before)..]) |held| {
        const function = &rows[held.row];
        const pair: TextPair = .{ .first = function.name.text(source), .second = call.name };
        if (!names_equal(.rust, &pair)) break;
        if (nearest.full()) break;
        if (held.wrapper != layer.wrapper) continue;

        var reached = Reached.of(front, function, held.row) orelse continue;

        reached.fit = rust_expansion.fit_of(front, .{ .header = held.header, .wanted = wanted });

        nearest.add(front, reached);
    }

    return nearest.row();
}

fn yielded_of(front: *const Front, shape: Shape, layer: *const Layer, claim: Claim) ?Shape {
    assert(front.language == .rust);
    assert(layer.inner.end() <= front.source.len);
    assert(shape.spelled.length > 0);

    var held = shape;

    held.borrowed = 0;

    switch (claim.yields()) {
        .inner => {
            held.borrowed = 1;
            held.guard = null;

            return entered_of(front, held, layer.inner);
        },
        .itself => return held,
        .other => return null,
    }
}

fn yields_itself(front: *const Front, function: u32) bool {
    assert(front.language == .rust);
    assert(function < front.node_count());

    const definition = front.view(function) orelse return false;
    const declared = definition.as_function() orelse return false;
    const returned = referent_of(front, (declared.returns() orelse return false).span());
    const span = implemented_span_over(front, definition) orelse return false;
    const named = std.mem.eql(u8, returned.text(front.source), "Self");
    const itself = named or rust_expansion.fit_of(front, .{
        .header = .{ .span = span },
        .wanted = .{ .caller = span.offset, .spelled = .{ .span = returned } },
    }) == .same;
    if (!itself) return false;
    if (references_of(front, span) > 0) return false;
    return layer_of(front, span) == null;
}
