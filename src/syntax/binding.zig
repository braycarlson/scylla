const std = @import("std");
const assert = std.debug.assert;
const Language = @import("language.zig").Language;
const Span = @import("../stdx.zig").bounded.Span;
const core = @import("semantic.zig");
const go = @import("go.zig").semantic;
const javascript = @import("javascript.zig").semantic;
const odin = @import("odin.zig").semantic;
const python = @import("python.zig").semantic;
const rust = @import("rust.zig").semantic;
const zig = @import("zig.zig").semantic;

pub const Bindings = union(enum) {
    empty,
    go: *const go.Semantic,
    javascript: *const javascript.Semantic,
    odin: *const odin.Semantic,
    python: *const python.Semantic,
    rust: *const rust.Semantic,
    zig: *const zig.Semantic,

    pub const Binding = core.Row;
    pub const Class = core.BindingClass;
    pub const Reference = core.ReferenceRow;
    pub const Resolution = core.Resolution;
    pub const Scope = core.ScopeRow;

    pub const BindingReferences = struct {
        binding: u32,
        bindings: Bindings,
        pending: ?u32,
        remaining: u32,

        pub fn next(iterator: *BindingReferences) ?Reference {
            assert(iterator.remaining <= iterator.bindings.reference_count());

            if (iterator.remaining == 0) return null;

            const index = iterator.pending orelse return null;
            const reference = iterator.bindings.reference_at(index);

            assert(reference.resolution.bound == iterator.binding);

            iterator.pending = iterator.bindings.reference_next_of(index);
            iterator.remaining -= 1;

            return reference;
        }
    };

    pub const ScopeBindings = struct {
        bindings: Bindings,
        index: u32,
        remaining: u32,
        scope: u32,

        pub fn next(iterator: *ScopeBindings) ?u32 {
            assert(iterator.remaining <= iterator.bindings.count());
            assert(iterator.index + iterator.remaining == iterator.bindings.count());

            for (0..iterator.remaining) |_| {
                const index = iterator.index;

                iterator.index += 1;
                iterator.remaining -= 1;

                if (iterator.bindings.at(index).scope == iterator.scope) return index;
            }

            assert(iterator.remaining == 0);

            return null;
        }
    };

    pub const ScopeWalk = struct {
        bindings: Bindings,
        climb: javascript.Semantic.Climb = .{},
        pending: ?u32,
        remaining: u32,

        pub fn next(walk: *ScopeWalk) ?u32 {
            assert(walk.bindings != .empty);
            assert(walk.remaining <= walk.bindings.scope_count());

            if (walk.remaining == 0) return null;

            const scope = walk.pending orelse return null;

            walk.remaining -= 1;

            walk.pending = switch (walk.bindings) {
                .javascript => |semantic| script: {
                    const after = semantic.scope_after(scope, &walk.climb);

                    break :script if (after == core.none) null else after;
                },
                .empty, .go, .odin, .python, .rust, .zig => walk.bindings.scope_at(scope).parent,
            };

            return scope;
        }
    };

    pub fn count(bindings: Bindings) u32 {
        const binding_count: u32 = switch (bindings) {
            .empty => 0,
            inline else => |semantic| semantic.count(),
        };

        if (bindings == .empty) assert(binding_count == 0);
        if (binding_count > 0) assert(bindings.scope_count() > 0);

        return binding_count;
    }

    pub fn at(bindings: Bindings, index: u32) Binding {
        assert(index < bindings.count());

        const binding: Binding = switch (bindings) {
            .empty => unreachable,
            inline else => |held| held.row(index),
        };

        assert(binding.scope < bindings.scope_count());

        return binding;
    }

    pub fn binding_newest(
        bindings: Bindings,
        scope: u32,
        lookup: *const core.Lookup,
    ) ?u32 {
        assert(lookup.source.len <= std.math.maxInt(u32));
        assert(lookup.name.len > 0);
        assert(scope < bindings.scope_count());

        const found: ?u32 = switch (bindings) {
            .empty => unreachable,
            inline else => |semantic| semantic.binding_newest(scope, lookup),
        };

        if (found) |index| assert(bindings.at(index).scope == scope);

        return found;
    }

    pub fn binding_older(bindings: Bindings, newer: u32, lookup: *const core.Lookup) ?u32 {
        assert(newer < bindings.count());
        assert(lookup.name.len > 0);

        const found: ?u32 = switch (bindings) {
            .empty => unreachable,
            inline else => |semantic| semantic.binding_older(newer, lookup),
        };

        if (found) |index| assert(index < newer);

        return found;
    }

    pub fn members_of(bindings: Bindings, scope: u32) ScopeBindings {
        assert(scope < bindings.scope_count());

        const iterator: ScopeBindings = .{
            .bindings = bindings,
            .index = 0,
            .remaining = bindings.count(),
            .scope = scope,
        };

        assert(iterator.remaining == bindings.count());

        return iterator;
    }

    pub fn reference_bound_named(bindings: Bindings, name: Span) ?u32 {
        assert(name.length <= std.math.maxInt(u32) - name.offset);
        if (bindings == .empty) return null;

        const found: ?u32 = switch (bindings) {
            .empty => null,
            inline else => |semantic| semantic.reference_bound_named(name),
        };

        if (found) |index| assert(index < bindings.reference_count());

        return found;
    }

    pub fn reference_declared_named(bindings: Bindings, name: Span) ?u32 {
        assert(name.length <= std.math.maxInt(u32) - name.offset);
        if (bindings == .empty) return null;

        const found: ?u32 = switch (bindings) {
            .empty => null,
            inline else => |semantic| semantic.reference_declared_named(name),
        };

        if (found) |index| assert(index < bindings.reference_count());

        return found;
    }

    fn reference_first_of(bindings: Bindings, binding: u32) ?u32 {
        assert(binding < bindings.count());

        const found: ?u32 = switch (bindings) {
            .empty => unreachable,
            inline else => |semantic| semantic.reference_first_of(binding),
        };

        if (found) |index| assert(index < bindings.reference_count());

        return found;
    }

    fn reference_next_of(bindings: Bindings, index: u32) ?u32 {
        assert(index < bindings.reference_count());

        const found: ?u32 = switch (bindings) {
            .empty => unreachable,
            inline else => |semantic| semantic.reference_next_of(index),
        };

        if (found) |next| assert(next > index);

        return found;
    }

    pub fn reference_count(bindings: Bindings) u32 {
        const held: u32 = switch (bindings) {
            .empty => 0,
            inline else => |semantic| @intCast(semantic.reference_slice().len),
        };

        if (bindings == .empty) assert(held == 0);
        if (held > 0) assert(bindings.scope_count() > 0);

        return held;
    }

    pub fn reference_at(bindings: Bindings, index: u32) Reference {
        assert(index < bindings.reference_count());

        const reference: Reference = switch (bindings) {
            .empty => unreachable,
            inline else => |held| held.reference_row(index),
        };

        assert(reference.scope < bindings.scope_count());

        return reference;
    }

    pub fn references_of(bindings: Bindings, binding: u32) BindingReferences {
        assert(binding < bindings.count());

        const iterator: BindingReferences = .{
            .binding = binding,
            .bindings = bindings,
            .pending = bindings.reference_first_of(binding),
            .remaining = bindings.reference_count(),
        };

        if (iterator.pending) |index| assert(index < bindings.reference_count());

        return iterator;
    }

    pub fn scope_count(bindings: Bindings) u32 {
        const held: u32 = switch (bindings) {
            .empty => 0,
            inline else => |semantic| @intCast(semantic.scope_slice().len),
        };

        if (bindings == .empty) assert(held == 0);
        if (held > 0) assert(bindings != .empty);

        return held;
    }

    pub fn scope_at(bindings: Bindings, index: u32) Scope {
        assert(index < bindings.scope_count());

        const scope: Scope = switch (bindings) {
            .empty => unreachable,
            inline else => |held| held.scope_row(index),
        };

        if (scope.parent) |parent| assert(parent < bindings.scope_count());
        if (scope.parent) |parent| assert(parent < index);

        return scope;
    }

    pub fn scopes_from(bindings: Bindings, scope: u32) ScopeWalk {
        assert(bindings != .empty);
        assert(scope < bindings.scope_count());

        return .{ .bindings = bindings, .pending = scope, .remaining = bindings.scope_count() };
    }
};

pub const NameContext = struct {
    language: Language,

    pub fn equal(context: NameContext, left: []const u8, right: []const u8) bool {
        assert(left.len > 0);
        assert(right.len > 0);

        const pair: core.NamePair = .{ .left = left, .right = right };

        return switch (context.language) {
            .css, .markup => std.mem.eql(u8, left, right),
            .go => go.Semantic.names_equal(&pair),
            .javascript, .typescript => javascript.Semantic.names_equal(&pair),
            .odin => odin.Semantic.names_equal(&pair),
            .python => python.Semantic.names_equal(&pair),
            .rust => rust.Semantic.names_equal(&pair),
            .zig => zig.Semantic.names_equal(&pair),
        };
    }

    pub fn hash(context: NameContext, name: []const u8) u32 {
        assert(name.len > 0);
        assert(name.len <= std.math.maxInt(u32));

        return switch (context.language) {
            .css, .markup => std.hash.Fnv1a_32.hash(name),
            .go => go.Semantic.hash_of(name),
            .javascript, .typescript => javascript.Semantic.hash_of(name),
            .odin => odin.Semantic.hash_of(name),
            .python => python.Semantic.hash_of(name),
            .rust => rust.Semantic.hash_of(name),
            .zig => zig.Semantic.hash_of(name),
        };
    }
};

pub const reference_count_max = core.reference_count_max;

test "an empty table holds no binding, reference or scope" {
    const bindings: Bindings = .empty;

    try std.testing.expectEqual(0, bindings.count());
    try std.testing.expectEqual(0, bindings.reference_count());
    try std.testing.expectEqual(0, bindings.scope_count());
}
