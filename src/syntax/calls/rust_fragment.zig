const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Calls = @import("../calls.zig").Calls;
const EventsType = @import("../tree.zig").EventsType;
const Front = @import("../front.zig").Front;
const Kind = @import("../rust.zig").Kind;
const Parser = @import("../rust.zig").parse.Parser;
const RustView = @import("../rust.zig").View;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const rust_name = @import("rust_name.zig");
const rust_walk = @import("rust_walk.zig");
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const Form = enum {
    first,
    formatted,
    listed,
    single,

    fn of(name: []const u8) ?Form {
        assert(name.len > 0);
        assert(name.len <= std.math.maxInt(u32));

        return forms.get(name);
    }
};

const Added = struct {
    depth: u32,
    macro: u32,
    offset: u32,
    origin: u32,
};

const Arm = struct {
    comma: u32,
    stop: u32,
    whole: Written,
};

pub const Fragments = struct {
    events: Events,
    kinds: ArrayType(Kind),
    parsed: Tree,
    parser: *Parser,
    regions: ArrayType(Region),
    tokens: ArrayType(Token),
    tree: Tree,

    pub fn init(
        gpa: std.mem.Allocator,
        capacity: Calls.Capacity,
    ) std.mem.Allocator.Error!Fragments {
        assert(capacity.function_count_max > 0);
        assert(capacity.node_count_max > 0);

        const parsed_max = @min(parsed_nodes_max, capacity.node_count_max);
        var events: Events = undefined;

        try events.init(gpa, parsed_max * events_per_node);
        errdefer events.deinit(gpa);

        var kinds: ArrayType(Kind) = try .init(gpa, parsed_max);
        errdefer kinds.deinit(gpa);

        var parsed: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1,
            .node_count_max = parsed_max,
        });

        errdefer parsed.deinit(gpa);

        const parser = try StaticAllocator.create(Parser, gpa);
        errdefer StaticAllocator.destroy(Parser, gpa, parser);

        var regions: ArrayType(Region) = try .init(gpa, capacity.function_count_max);
        errdefer regions.deinit(gpa);

        var tokens: ArrayType(Token) = try .init(gpa, parsed_max);
        errdefer tokens.deinit(gpa);

        var tree: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1,
            .node_count_max = capacity.node_count_max,
        });

        tree.is_spliced = true;

        assert(tree.count() == 0);

        return .{
            .events = events,
            .kinds = kinds,
            .parsed = parsed,
            .parser = parser,
            .regions = regions,
            .tokens = tokens,
            .tree = tree,
        };
    }

    pub fn deinit(fragments: *Fragments, gpa: std.mem.Allocator) void {
        assert(fragments.regions.capacity() > 0);
        assert(fragments.tree.nodes.capacity() > 0);

        fragments.tree.deinit(gpa);
        fragments.tokens.deinit(gpa);
        fragments.regions.deinit(gpa);
        StaticAllocator.destroy(Parser, gpa, fragments.parser);
        fragments.parsed.deinit(gpa);
        fragments.kinds.deinit(gpa);
        fragments.events.deinit(gpa);
        fragments.* = undefined;
    }

    pub fn clear(fragments: *Fragments) void {
        fragments.regions.clear();
        fragments.tree.clear();

        assert(fragments.regions.empty());
        assert(fragments.tree.count() == 0);
    }

    pub fn collect(fragments: *Fragments, front: *const Front) void {
        assert(front.language == .rust);
        assert(fragments.regions.empty());

        for (front.nodes_of(.call)) |node| fragments.expand(front, .{ .depth = 0, .node = node });

        var index: u32 = 0;

        for (0..fragments.regions.capacity()) |_| {
            if (index == fragments.regions.count()) return;

            const region = fragments.regions.get(index);

            index += 1;

            if (region.depth == depth_max) continue;

            for (region.start..region.end) |node| {
                fragments.expand(front, .{ .depth = region.depth + 1, .node = @intCast(node) });
            }
        }
    }

    pub fn origin_at(fragments: *const Fragments, front: *const Front, node: u32) u32 {
        assert(front.language == .rust);
        assert(node < fragments.view(front).?.tree.count());

        if (node < front.node_count()) return node;

        const origin = fragments.region_of(front, node).origin;

        assert(origin < front.node_count());

        return origin;
    }

    pub fn region_of(fragments: *const Fragments, front: *const Front, node: u32) Region {
        assert(front.language == .rust);
        assert(node < fragments.view(front).?.tree.count());

        if (node < front.node_count()) return .{ .end = front.node_count(), .start = 0 };

        const held = fragments.regions.const_slice();
        const index = std.sort.partitionPoint(Region, held, node, Region.ends_before);
        const region = held[index];

        assert(region.start <= node);
        assert(node < region.end);

        return region;
    }

    pub fn view(fragments: *const Fragments, front: *const Front) ?RustView {
        assert(front.language == .rust);

        const file = (front.view(0) orelse return null).rust;
        if (fragments.regions.empty()) return file;

        assert(fragments.tree.count() >= file.tree.count());

        return .init(&fragments.tree, file.tokens, file.raw, 0);
    }

    fn append(fragments: *Fragments, added: *const Added) void {
        const macro = added.macro;
        const nodes = &fragments.tree.nodes;
        const offset = added.offset;
        const parsed = fragments.parsed.nodes.const_slice();
        const start = nodes.count();

        assert(added.depth <= depth_max);
        assert(added.origin <= macro);
        assert(macro < start);
        assert(offset > 0);
        assert(parsed.len > 1);

        for (parsed[1..]) |node| {
            fragments.tree.append(&.{
                .child_first = linked(.{ .node = node.child_first, .start = start }),
                .kind = node.kind,
                .parent = if (node.parent == 0) macro else node.parent - 1 + start,
                .sibling_next = linked(.{ .node = node.sibling_next, .start = start }),
                .token_end = node.token_end + offset,
                .token_start = node.token_start + offset,
            });
        }

        if (fragments.tree.child_last_of(macro)) |last| {
            nodes.slice()[last].sibling_next = start;
        } else {
            nodes.slice()[macro].child_first = start;
        }

        fragments.regions.push(.{
            .depth = added.depth,
            .end = nodes.count(),
            .origin = added.origin,
            .start = start,
        });
    }

    fn arrange(fragments: *Fragments, form: Form) void {
        const nodes = fragments.parsed.nodes.slice();

        assert(nodes.len > 1);

        if (form == .single) {
            const first = fragments.parsed.child_first_of(1);
            const is_sole = first != null and fragments.parsed.sibling_next_of(first.?) == null;
            if (is_sole) nodes[1].kind = .expr_paren;
        }

        if (form != .formatted) return;

        var child = fragments.parsed.child_first_of(1);

        for (0..nodes.len) |_| {
            const held = child orelse return;

            child = fragments.parsed.sibling_next_of(held);

            if (nodes[held].kind != .expr_assign) continue;

            const name = fragments.parsed.child_first_of(held) orelse continue;
            const value = fragments.parsed.sibling_next_of(name) orelse continue;
            if (nodes[name].kind != .expr_path) continue;

            nodes[held].child_first = value;
            nodes[held].kind = .expr_paren;
        }
    }

    fn enclosed(fragments: *Fragments, whole: *const Written, form: Form) ?Written {
        assert(whole.raw.len > 2);
        assert(whole.raw.len == whole.tokens.len);

        const is_listed = form == .listed;
        const opener: Kind = if (is_listed) .bracket_open else .paren_open;
        if (whole.raw[0] == opener) return whole.*;

        const kinds = &fragments.kinds;
        const count = whole.raw.len;
        if (count > kinds.capacity()) return null;

        kinds.clear();
        kinds.push(opener);
        kinds.push_slice(whole.raw[1 .. count - 1]);
        kinds.push(if (is_listed) .bracket_close else .paren_close);

        return .{ .raw = kinds.const_slice(), .tokens = whole.tokens };
    }

    fn expand(
        fragments: *Fragments,
        front: *const Front,
        options: struct { depth: u32, node: u32 },
    ) void {
        const file = fragments.view(front) orelse return;

        assert(options.node < file.tree.count());
        assert(options.depth <= depth_max);

        switch (file.tree.kind_at(options.node)) {
            .expr_macro, .stmt_macro => {},
            else => return,
        }

        const invoked = file.at(options.node);
        const form = form_of(front, invoked) orelse return;
        const range = range_of(invoked, form) orelse return;

        const whole: Written = .{
            .raw = invoked.raw[range.start..range.stop],
            .tokens = invoked.tokens[range.start..range.stop],
        };

        const skipped = fragments.read(front, &whole, form) orelse return;
        if (!fragments.fits(file)) return;

        if (fragments.regions.empty()) {
            fragments.tree.append_all(file.tree);
        }

        fragments.append(&.{
            .depth = options.depth,
            .macro = options.node,
            .offset = range.start + skipped,
            .origin = fragments.origin_at(front, options.node),
        });
    }

    fn fits(fragments: *const Fragments, file: RustView) bool {
        const added = fragments.parsed.count() - 1;

        assert(added > 0);
        assert(file.tree.count() > 0);

        if (fragments.regions.full()) return false;
        return file.tree.count() + added <= fragments.tree.nodes.capacity();
    }

    fn is_matched(fragments: *Fragments, front: *const Front, arm: *const Arm) bool {
        assert(arm.comma > 1);
        assert(arm.comma < arm.stop);
        assert(arm.stop < arm.whole.raw.len);

        const kinds = &fragments.kinds;
        if (arm.stop + arm_kinds.len > kinds.capacity()) return false;

        kinds.clear();
        kinds.push(.match_keyword);
        kinds.push_slice(arm.whole.raw[1..arm.comma]);
        kinds.push(.brace_open);
        kinds.push_slice(arm.whole.raw[arm.comma + 1 .. arm.stop]);
        kinds.push_slice(&arm_kinds);

        const tokens = &fragments.tokens;
        const closer = arm.whole.tokens[arm.whole.tokens.len - 1];

        tokens.clear();
        tokens.push_slice(arm.whole.tokens[0..arm.stop]);

        for (arm_kinds) |_| tokens.push(closer);

        const written: Written = .{ .raw = kinds.const_slice(), .tokens = tokens.const_slice() };

        return fragments.is_parsed(front, &written) and fragments.trim();
    }

    fn is_parsed(fragments: *Fragments, front: *const Front, written: *const Written) bool {
        assert(written.raw.len > 0);
        assert(written.raw.len == written.tokens.len);

        const outcome = fragments.parser.build_expression(
            front.source,
            written.tokens,
            written.raw,
            &fragments.events,
            &fragments.parsed,
            .default,
        );
        if (outcome != .complete) return false;
        if (fragments.parsed.diagnostic_slice().len > 0) return false;

        const expression = fragments.parsed.child_first_of(0) orelse return false;
        return fragments.parsed.sibling_next_of(expression) == null;
    }

    fn read(
        fragments: *Fragments,
        front: *const Front,
        whole: *const Written,
        form: Form,
    ) ?u32 {
        assert(whole.raw.len > 2);
        assert(whole.raw.len == whole.tokens.len);

        if (form == .first) return fragments.read_first(front, whole);

        const written = fragments.enclosed(whole, form) orelse return null;
        if (!fragments.is_parsed(front, &written)) return null;

        fragments.arrange(form);

        return 0;
    }

    fn read_first(fragments: *Fragments, front: *const Front, whole: *const Written) ?u32 {
        assert(whole.raw.len > 2);
        assert(whole.raw.len == whole.tokens.len);

        const count: u32 = @intCast(whole.raw.len);
        const stop = trailing_of(whole.raw);
        var from: u32 = 1;

        for (0..commas_max) |_| {
            const comma = comma_after(whole.raw, .{ .start = from, .stop = count - 1 }) orelse
                return null;

            if (comma == 1) return null;

            const is_armed = comma < stop and
                fragments.is_matched(front, &.{ .comma = comma, .stop = stop, .whole = whole.* });
            if (is_armed) return 0;

            const first: Written = .{
                .raw = whole.raw[1..comma],
                .tokens = whole.tokens[1..comma],
            };

            if (fragments.is_parsed(front, &first)) return 1;

            from = comma + 1;
        }

        return null;
    }

    fn trim(fragments: *Fragments) bool {
        const parsed = &fragments.parsed;
        const nodes = parsed.nodes.slice();
        const body: u32 = @intCast(nodes.len - 1);
        const arm = nodes[body].parent;

        assert(body > 0);
        assert(arm < body);

        if (nodes[1].kind != .expr_match) return false;
        if (nodes[arm].kind != .arm) return false;
        if (nodes[body].kind != .expr_tuple) return false;

        var child = parsed.child_first_of(arm) orelse return false;

        for (0..nodes.len) |_| {
            const next = parsed.sibling_next_of(child) orelse return false;
            if (next == body) break;

            child = next;
        }

        nodes[child].sibling_next = nodes[body].sibling_next;
        nodes[arm].token_end = nodes[child].token_end;
        nodes[1].token_end = nodes[child].token_end;
        parsed.nodes.truncate(body);

        return true;
    }
};

pub const Local = union(enum) {
    absent,
    hidden,
    pattern: u32,
};

const Range = struct {
    start: u32,
    stop: u32,
};

pub const Region = struct {
    depth: u32 = 0,
    end: u32,
    origin: u32 = 0,
    start: u32,

    fn ends_before(node: u32, region: Region) bool {
        assert(region.start < region.end);

        return region.end <= node;
    }
};

const Search = struct {
    front: *const Front,
    name: []const u8,
    position: u32,
    steps: u32 = steps_max,

    fn declared_in(
        search: *Search,
        options: *const struct { block: RustView, child: RustView },
    ) Local {
        assert(options.block.kind() == .block);
        assert(options.block.index() < options.child.index());

        var children = options.block.children();
        var found: Local = .absent;

        for (0..child_count_max) |_| {
            const held = children.next() orelse return found;
            const is_hidden = search.is_spent() or is_item(held.kind());
            if (is_hidden) return .hidden;
            if (held.index() >= options.child.index()) continue;
            if (held.kind() != .local) continue;

            const pattern = rust_walk.pattern_child_of(held) orelse continue;

            switch (search.named_in(pattern)) {
                .absent => {},
                .hidden => return .hidden,
                .pattern => |node| found = .{ .pattern = node },
            }
        }

        return found;
    }

    fn given_to(
        search: *Search,
        options: *const struct { body: RustView, closure: RustView },
    ) Local {
        assert(options.closure.kind() == .expr_closure);
        assert(options.closure.index() < options.body.index());

        var children = options.closure.children();

        for (0..child_count_max) |_| {
            const held = children.next() orelse return .absent;
            if (held.index() >= options.body.index()) return .absent;
            if (!rust_walk.is_pattern(held.kind())) continue;

            const found = search.named_in(held);
            if (found != .absent) return found;
        }

        return .absent;
    }

    fn guarded_by(search: *Search, condition: RustView) Local {
        assert(condition.index() >= search.front.node_count());
        assert(search.name.len > 0);

        var held = condition;

        for (0..conjuncts_max) |_| {
            const first = conjunct_of(held);
            const last = if (first == null) held else rust_walk.operand_last_of(held).?;
            const is_open = last.kind() == .expr_let and last.token_end() <= search.position;

            if (is_open) {
                const pattern = rust_walk.pattern_child_of(last) orelse return .hidden;
                const found = search.named_in(pattern);
                if (found != .absent) return found;
            }

            held = first orelse return .absent;
        }

        return .hidden;
    }

    fn is_spent(search: *Search) bool {
        assert(search.steps <= steps_max);
        assert(search.name.len > 0);

        if (search.steps == 0) return true;

        search.steps -= 1;

        return false;
    }

    fn matched_by(
        search: *Search,
        options: *const struct { arm: RustView, child: RustView },
    ) Local {
        assert(options.arm.kind() == .arm);
        assert(options.arm.index() < options.child.index());

        const pattern = rust_walk.pattern_child_of(options.arm) orelse return .hidden;
        if (pattern.index() >= options.child.index()) return .absent;

        if (is_guarded(options.arm.raw[pattern.token_end()..])) {
            const guard = options.arm.tree.sibling_next_of(pattern.index()) orelse return .hidden;
            const found = search.guarded_by(options.arm.at(guard));
            if (found != .absent) return found;
        }

        return search.named_in(pattern);
    }

    fn named_in(search: *Search, pattern: RustView) Local {
        assert(pattern.index() < pattern.tree.count());
        assert(pattern.index() >= search.front.node_count());

        const start = pattern.token_start();
        const end = pattern.token_end();

        for (pattern.index()..pattern.tree.count(), 0..) |index, count| {
            const held = pattern.at(@intCast(index));
            const is_inside = start <= held.token_start() and held.token_start() < end;
            if (!is_inside) return .absent;
            if (count == pattern_nodes_max) return .hidden;
            if (search.is_spent()) return .hidden;
            if (held.kind() != .pat_ident) continue;

            const name = rust_name.name_of(held, .ident) orelse continue;
            const text = rust_name.bare_of(name.text(search.front.source));
            const is_same = std.mem.eql(u8, text, search.name);
            const is_bound = is_same and !std.ascii.isUpper(text[0]);
            if (is_bound) return .{ .pattern = held.index() };
        }

        return .absent;
    }

    fn within(search: *Search, options: *const struct { above: RustView, child: RustView }) Local {
        assert(options.above.index() < options.child.index());
        assert(options.above.index() >= search.front.node_count());

        switch (options.above.kind()) {
            .arm => return search.matched_by(&.{ .arm = options.above, .child = options.child }),
            .block => return search.declared_in(&.{
                .block = options.above,
                .child = options.child,
            }),
            .expr_closure => return search.given_to(&.{
                .body = options.child,
                .closure = options.above,
            }),
            .expr_for_loop => {
                const pattern = rust_walk.pattern_child_of(options.above) orelse return .hidden;
                const is_body = options.child.kind() == .block;
                return if (is_body) search.named_in(pattern) else .absent;
            },
            .expr_if, .expr_while => {
                const block = options.above.child_first_of(.block) orelse return .hidden;
                const condition = rust_walk.operand_of(options.above) orelse return .hidden;
                const is_reached = options.child.index() <= block.index();
                return if (is_reached) search.guarded_by(condition) else .absent;
            },
            else => return .absent,
        }
    }
};

const Written = struct {
    raw: []const Kind,
    tokens: []const Token,
};

comptime {
    assert(Kind.macro.is_boundary());

    for (scoping_kinds) |kind| assert(kind.is_boundary());
}

const arm_kinds = [_]Kind{ .fat_arrow, .paren_open, .paren_close, .brace_close };
const commas_max: u32 = 8;
const conjuncts_max: u32 = 256;
const depth_max: u32 = 8;
const events_per_node: u32 = 4;
const parsed_nodes_max: u32 = 1 << 16;
const pattern_nodes_max: u32 = 256;

const scoping_kinds = [_]Kind{
    .arm,
    .block,
    .expr_closure,
    .expr_for_loop,
    .expr_if,
    .expr_while,
};

const steps_max: u32 = 4096;

const forms = std.StaticStringMap(Form).initComptime(.{
    .{ "addr_of", .single },
    .{ "addr_of_mut", .single },
    .{ "assert", .formatted },
    .{ "assert_eq", .formatted },
    .{ "assert_ne", .formatted },
    .{ "dbg", .single },
    .{ "debug_assert", .formatted },
    .{ "debug_assert_eq", .formatted },
    .{ "debug_assert_ne", .formatted },
    .{ "eprint", .formatted },
    .{ "eprintln", .formatted },
    .{ "format", .formatted },
    .{ "format_args", .formatted },
    .{ "matches", .first },
    .{ "panic", .formatted },
    .{ "pin", .single },
    .{ "print", .formatted },
    .{ "println", .formatted },
    .{ "ready", .single },
    .{ "todo", .formatted },
    .{ "try", .single },
    .{ "unimplemented", .formatted },
    .{ "unreachable", .formatted },
    .{ "vec", .listed },
    .{ "write", .formatted },
    .{ "writeln", .formatted },
});

pub fn local_of(front: *const Front, path: RustView, name: []const u8) Local {
    const node_count = front.node_count();

    assert(name.len > 0);
    assert(path.index() >= node_count);

    var search: Search = .{
        .front = front,
        .name = rust_name.bare_of(name),
        .position = path.token_start(),
    };

    var child = path.tree.rise_of(path.index()).top;

    for (0..frame_depth_max) |_| {
        const above = path.tree.parent_of(child) orelse return .absent;
        if (above < node_count) return .absent;

        if (is_scope(path.tree.kind_at(above))) {
            const found = search.within(&.{ .above = path.at(above), .child = path.at(child) });
            if (found != .absent) return found;
        }

        child = path.tree.rise_of(above).top;
    }

    return .hidden;
}

pub fn origin_of(front: *const Front, view: RustView) RustView {
    const node_count = front.node_count();

    assert(front.language == .rust);
    assert(view.index() < view.tree.count());

    var node = view.index();

    for (0..frame_depth_max) |_| {
        if (node < node_count) return view.at(node);

        node = view.tree.parent_of(view.tree.rise_of(node).top).?;
    }

    unreachable;
}

fn comma_after(kinds: []const Kind, range: Range) ?u32 {
    assert(range.start <= range.stop);
    assert(range.stop <= kinds.len);

    var depth: u32 = 0;

    for (kinds[range.start..range.stop], range.start..) |kind, position| {
        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            .comma => if (depth == 0) return @intCast(position),
            else => {},
        }
    }

    return null;
}

fn conjunct_of(held: RustView) ?RustView {
    assert(held.index() > 0);
    assert(held.index() < held.tree.count());

    if (held.kind() != .expr_binary) return null;

    const first = rust_walk.operand_of(held) orelse return null;
    const last = rust_walk.operand_last_of(held) orelse return null;
    if (first.index() == last.index()) return null;

    const operator = rust_walk.operator_between(&.{ .left = first, .right = last });
    const is_conjunction = operator.first == .ampersand and operator.is_doubled;
    return if (is_conjunction) first else null;
}

fn form_of(front: *const Front, invoked: RustView) ?Form {
    assert(front.language == .rust);
    assert(invoked.kind() == .expr_macro or invoked.kind() == .stmt_macro);

    const macro = invoked.child_first_of(.macro) orelse return null;
    const path = macro.child_first_of(.path) orelse return null;

    return Form.of(rust_name.library_macro_of(front, path) orelse return null);
}

fn is_closer(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close, .bracket_close, .paren_close => true,
        else => false,
    };
}

fn is_guarded(following: []const Kind) bool {
    assert(following.len > 0);
    assert(following.len <= std.math.maxInt(u32));

    for (following) |kind| {
        if (kind != .comment) return kind == .if_keyword;
    }

    return false;
}

fn is_item(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .item_const,
        .item_enum,
        .item_extern_crate,
        .item_fn,
        .item_foreign_mod,
        .item_impl,
        .item_macro,
        .item_mod,
        .item_static,
        .item_struct,
        .item_trait,
        .item_trait_alias,
        .item_type,
        .item_union,
        .item_use,
        => true,
        else => false,
    };
}

fn is_scope(kind: Kind) bool {
    assert(kind.is_node());

    return std.mem.findScalar(Kind, &scoping_kinds, kind) != null;
}

fn linked(bounds: struct { node: u32, start: u32 }) u32 {
    assert(bounds.node > 0);
    assert(bounds.start > 0);

    return if (bounds.node == std.math.maxInt(u32)) bounds.node else bounds.node - 1 + bounds.start;
}

fn range_of(invoked: RustView, form: Form) ?Range {
    const macro = invoked.child_first_of(.macro) orelse return null;
    const path = macro.child_first_of(.path) orelse return null;
    const kinds = invoked.raw;
    const stop = macro.token_end();

    assert(path.token_end() <= stop);
    assert(stop <= kinds.len);

    const start = for (path.token_end()..stop) |position| {
        switch (kinds[position]) {
            .brace_open, .bracket_open, .paren_open => break position,
            else => {},
        }
    } else return null;

    const is_closed = start + 1 < stop and is_closer(kinds[stop - 1]);
    if (!is_closed) return null;

    const inner = kinds[start + 1 .. stop - 1];
    if (inner.len == 0) return null;

    const is_worth = form == .listed or form == .single or
        std.mem.findScalar(Kind, inner, .paren_open) != null;

    return if (is_worth) .{ .start = @intCast(start), .stop = stop } else null;
}

fn trailing_of(raw: []const Kind) u32 {
    assert(raw.len > 1);
    assert(is_closer(raw[raw.len - 1]));

    const closer: u32 = @intCast(raw.len - 1);

    for (1..closer) |back| {
        const position = closer - @as(u32, @intCast(back));

        assert(position < closer);

        switch (raw[position]) {
            .comma => return position,
            .comment => {},
            else => return closer,
        }
    }

    return closer;
}
