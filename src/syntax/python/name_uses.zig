const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingKind = @import("semantic.zig").BindingKind;
const NameQuery = @import("outer.zig").NameQuery;
const Semantic = @import("semantic.zig").Semantic;
const SemanticInput = @import("semantic.zig").SemanticInput;
const View = @import("ast.zig").View;
const bisect_step_max = @import("semantic.zig").bisect_step_max;
const identifier = @import("identifier.zig");
const is_annotation_target = @import("semantic_support.zig").is_annotation_target;
const is_augmented_target = @import("semantic_support.zig").is_augmented_target;
const is_debug_folded = @import("semantic_support.zig").is_debug_folded;
const is_visited_before = @import("semantic_support.zig").is_visited_before;
const none = @import("../semantic.zig").none;
const spelling_of = @import("semantic.zig").spelling_of;
const statement_owner = @import("semantic_support.zig").statement_owner;
const walrus_comprehension = @import("check_support.zig").walrus_comprehension;
const Binding = Semantic.Binding;
const Reference = Semantic.Reference;

pub const NameUses = struct {
    entries: ArrayType(NameUse),
    owners: ArrayType(u32),

    pub fn init(
        uses: *NameUses,
        gpa: std.mem.Allocator,
        limits: *const Semantic.Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);
        assert(limits.scope_count_max > 0);

        uses.entries = try .init(gpa, limits.binding_count_max);
        errdefer uses.entries.deinit(gpa);

        uses.owners = try .init(gpa, limits.scope_count_max);

        assert(uses.entries.empty());
        assert(uses.owners.empty());
    }

    pub fn deinit(uses: *NameUses, gpa: std.mem.Allocator) void {
        assert(uses.entries.capacity() > 0);
        assert(uses.owners.capacity() > 0);

        uses.owners.deinit(gpa);
        uses.entries.deinit(gpa);
        uses.* = undefined;
    }

    pub fn clear(uses: *NameUses) void {
        uses.entries.clear();
        uses.owners.clear();

        assert(uses.entries.empty());
        assert(uses.owners.empty());
    }
};

pub const NameUse = struct {
    annotation_first: u32,
    flags: Flags,
    global_first: u32,
    mention_first: u32,
    nonlocal_first: u32,
    read_first: u32,
    write_first: u32,

    pub const empty: NameUse = .{
        .annotation_first = none,
        .flags = .{},
        .global_first = none,
        .mention_first = none,
        .nonlocal_first = none,
        .read_first = none,
        .write_first = none,
    };

    pub const Flags = packed struct(u8) {
        is_annotated: bool = false,
        is_deleted: bool = false,
        is_global_elsewhere: bool = false,
        is_local: bool = false,
        is_parameter: bool = false,
        padding: u3 = 0,
    };
};

const Pass = struct {
    input: *const SemanticInput,
    semantic: *const Semantic,
    uses: *NameUses,

    fn run(pass: *const Pass) void {
        assert(pass.uses.entries.empty());
        assert(pass.uses.owners.empty());

        pass.owners_note();

        for (0..pass.semantic.count()) |_| pass.uses.entries.push(.empty);

        for (pass.semantic.binding_slice()) |*held| pass.binding_note(held);
        for (pass.semantic.reference_slice()) |*reference| pass.reference_note(reference);
    }

    fn owners_note(pass: *const Pass) void {
        assert(pass.semantic.scope_count() > 0);
        assert(pass.uses.owners.empty());

        var node_next: u32 = 0;

        for (pass.semantic.scope_slice(), 0..) |*scope, index| {
            switch (scope.kind) {
                .class, .function, .module => {
                    assert(scope.node >= node_next);

                    node_next = scope.node + 1;
                    pass.uses.owners.push(@intCast(index));
                },
                .comprehension, .lambda, .type, .type_alias => {},
            }
        }
    }

    fn binding_note(pass: *const Pass, held: *const Binding) void {
        assert(held.scope < pass.semantic.scope_count());
        assert(held.name.end() <= pass.input.source.len);

        const name = spelling_of(pass.semantic, pass.input.source, held);

        if (pass.use_declared(held.scope, name)) |use| {
            switch (held.kind) {
                .global => pass.note_first(&use.global_first, held.node),
                .nonlocal => pass.note_first(&use.nonlocal_first, held.node),
                else => use.flags.is_local = true,
            }

            if (held.kind == .parameter) use.flags.is_parameter = true;
        }

        if (held.kind == .global) pass.global_note(held, name);

        pass.site_note(held, name);
    }

    fn global_note(pass: *const Pass, held: *const Binding, name: []const u8) void {
        assert(held.kind == .global);
        assert(name.len > 0);

        if (held.scope == 0) return;

        const use = pass.use_declared(0, name) orelse return;

        use.flags.is_global_elsewhere = true;
        pass.note_first(&use.mention_first, held.node);
    }

    fn site_note(pass: *const Pass, held: *const Binding, name: []const u8) void {
        assert(held.node < pass.input.tree.count());
        assert(name.len > 0);

        const tree = pass.input.tree;

        const owner = if (held.extension.flags.redirected)
            owner_of(pass.semantic, statement_owner(tree, held.node)) orelse return
        else
            held.scope;

        const use = pass.use_declared(owner, name) orelse return;

        pass.note_first(&use.mention_first, held.node);

        if (!is_write(held.kind)) return;
        if (is_annotation_target(tree, held.node)) use.flags.is_annotated = true;

        if (owner == 0) {
            if (is_walrus_lifted(pass.view_of(held.node))) {
                use.flags.is_global_elsewhere = true;

                return;
            }
        }

        pass.note_first(&use.write_first, held.node);
    }

    fn reference_note(pass: *const Pass, reference: *const Reference) void {
        assert(reference.scope < pass.semantic.scope_count());
        assert(reference.name.end() <= pass.input.source.len);

        const name = spelling_of(pass.semantic, pass.input.source, reference);

        if (pass.use_declared(reference.scope, name)) |use| {
            if (reference.context == .delete) use.flags.is_deleted = true;
            if (!pass.is_folded(reference, name)) pass.read_note(use, reference);
        }

        if (!pass.reads_class_cell(reference, name)) return;

        const use = pass.use_declared(reference.scope, "__class__") orelse return;

        pass.read_note(use, reference);
    }

    fn read_note(pass: *const Pass, use: *NameUse, reference: *const Reference) void {
        assert(reference.node < pass.input.tree.count());
        assert(reference.scope < pass.semantic.scope_count());

        if (reference.extension.flags.annotation) {
            if (pass.input.tree.kind_at(reference.node) == .constant) return;

            pass.note_first(&use.annotation_first, reference.node);

            if (!pass.is_annotation_scoped()) {
                pass.note_first(&use.mention_first, reference.node);
            }

            return;
        }

        pass.note_first(&use.mention_first, reference.node);
        pass.note_first(&use.read_first, reference.node);
    }

    fn is_annotation_scoped(pass: *const Pass) bool {
        assert(pass.uses.entries.count() == pass.semantic.count());

        if (pass.input.version.at_least(.py314)) return true;
        if (!pass.input.version.at_least(.py310)) return false;
        return pass.semantic.extension.has_future_annotations;
    }

    fn is_folded(pass: *const Pass, reference: *const Reference, name: []const u8) bool {
        assert(name.len > 0);
        assert(reference.node < pass.input.tree.count());

        if (!identifier.equal(name, "__debug__")) return false;

        const is_postponed = pass.semantic.extension.has_future_annotations and
            reference.extension.flags.annotation;

        return is_debug_folded(pass.input.tree, pass.input.version, .{
            .is_load = reference.context == .load,
            .is_postponed = is_postponed,
            .node = reference.node,
        });
    }

    fn reads_class_cell(pass: *const Pass, reference: *const Reference, name: []const u8) bool {
        assert(name.len > 0);
        assert(reference.scope < pass.semantic.scope_count());

        if (reference.context != .load) return false;
        if (pass.semantic.scope_at(reference.scope).kind != .function) return false;
        if (!identifier.equal(name, "super")) return false;
        return !is_augmented_target(pass.input.tree, reference.node);
    }

    fn use_declared(pass: *const Pass, scope: u32, name: []const u8) ?*NameUse {
        assert(scope < pass.semantic.scope_count());
        assert(name.len > 0);

        const newest = pass.semantic.binding_newest(scope, &.{
            .name = name,
            .source = pass.input.source,
        }) orelse return null;

        if (pass.semantic.at(newest).extension.declared == null) return null;
        return &pass.uses.entries.slice()[newest];
    }

    fn note_first(pass: *const Pass, first: *u32, node: u32) void {
        assert(node < pass.input.tree.count());
        if (first.* != none) assert(first.* < pass.input.tree.count());

        if (first.* != none) {
            const is_earlier = is_visited_before(pass.input.tree, pass.input.version, .{
                .first = node,
                .second = first.*,
            });

            if (!is_earlier) return;
        }

        first.* = node;
    }

    fn view_of(pass: *const Pass, node: u32) View {
        assert(node < pass.input.tree.count());
        assert(pass.input.tokens.len == pass.input.raw.len);

        return .init(pass.input.tree, pass.input.tokens, pass.input.raw, node);
    }
};

pub fn uses_build(semantic: *Semantic, input: *const SemanticInput) void {
    assert(input.tokens.len == input.raw.len);
    assert(semantic.scope_count() > 0);

    const pass: Pass = .{
        .input = input,
        .semantic = semantic,
        .uses = &semantic.extension.uses,
    };

    pass.run();

    assert(semantic.extension.uses.entries.count() == semantic.count());
}

pub fn use_of(semantic: *const Semantic, scope: u32, query: *const NameQuery) ?*const NameUse {
    assert(scope < semantic.scope_count());
    assert(query.name.len > 0);

    const entries = semantic.extension.uses.entries.const_slice();
    if (entries.len == 0) return null;

    assert(entries.len == semantic.count());

    const newest = semantic.binding_newest(scope, &.{
        .name = query.name,
        .source = query.source,
    }) orelse return null;

    if (semantic.at(newest).extension.declared == null) return null;
    return &entries[newest];
}

pub fn owner_of(semantic: *const Semantic, node: u32) ?u32 {
    assert(node < none);

    const owners = semantic.extension.uses.owners.const_slice();
    var low: u32 = 0;
    var high: u32 = @intCast(owners.len);

    for (0..bisect_step_max) |_| {
        if (low >= high) break;

        const middle = low + @divFloor(high - low, 2);

        if (semantic.scope_at(owners[middle]).node < node) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low == high);

    if (low == owners.len) return null;
    if (semantic.scope_at(owners[low]).node != node) return null;

    return owners[low];
}

pub fn is_walrus_lifted(name: View) bool {
    assert(name.node < name.tree.count());

    const parent = name.parent() orelse return false;

    assert(parent.index() < name.index());

    if (parent.kind() != .named_expr) return false;
    return walrus_comprehension(parent) != null;
}

pub fn is_write(kind: BindingKind) bool {
    const result = switch (kind) {
        .deletion, .global, .nonlocal, .parameter => false,
        else => !kind.imports(),
    };

    if (kind == .annotation) assert(result);
    if (kind == .assignment) assert(result);

    return result;
}
