const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Fact = @import("fact.zig").Fact;
const Facts = @import("fact.zig").Facts;
const SemanticSkipType = @import("semantic_skip.zig").SemanticSkipType;
const Span = @import("../stdx.zig").bounded.Span;
const name_hash = std.hash.Fnv1a_32.hash;

pub const BindingClass = enum {
    constant,
    field,
    function,
    import,
    local,
    method,
    other,
    parameter,
    type,
    variant,
};

pub const Context = enum {
    delete,
    load,
    store,
};

pub const Limits = struct {
    binding_count_max: u32,
    fact_count_max: u32,
    reference_count_max: u32,
    scope_count_max: u32,
};

pub const Lookup = struct {
    name: []const u8,
    source: []const u8,
};

pub const NamePair = struct {
    left: []const u8,
    right: []const u8,
};

pub const Order = enum {
    from,
    from_or_self,
    unordered,
};

pub const Pick = enum {
    newest,
    oldest,
};

pub const ScopeSite = struct {
    node: u32,
    parent: u32,
};

pub const Position = struct {
    crossed_function: bool,
    from_type: bool = false,
    redirected: bool,
    start: bool,

    pub const preferred: Position = .{
        .crossed_function = false,
        .from_type = true,
        .redirected = false,
        .start = false,
    };
};

pub const Resolution = union(enum) {
    bound: u32,
    builtin,
    external,
    maybe,
    unresolved,
};

pub const ReferenceRow = struct {
    declaration: ?u32 = null,
    is_store: bool,
    name: Span,
    node: u32,
    resolution: Resolution,
    scope: u32,

    pub fn declared(reference: *const ReferenceRow) ?u32 {
        const bound: ?u32 = switch (reference.resolution) {
            .bound => |index| index,
            else => null,
        };

        if (reference.declaration != null) assert(bound != null or reference.resolution == .maybe);

        return reference.declaration orelse bound;
    }
};

pub const Row = struct {
    class: BindingClass,
    name: Span,
    node: u32,
    scope: u32,
};

pub const ScopeClass = enum {
    block,
    function,
    module,
    other,
    type,
};

pub const ScopeRow = struct {
    class: ScopeClass,
    node: u32,
    parent: ?u32,
};

pub fn ChainPairType(comptime Kind: type) type {
    return struct {
        kind: Kind,
        previous: Kind,
    };
}

fn DeclarationType(comptime Rules: type) type {
    return struct {
        dead_zone_end: u32,
        extension: Rules.BindingExtension,
        from: u32,
        kind: Rules.BindingKind,
        name: Span,
        node: u32,
    };
}

pub fn SemanticType(comptime Rules: type) type {
    comptime rules_check(Rules);

    return struct {
        bindings: ArrayType(Binding),
        extension: Rules.Extension,
        facts: Facts,
        heads: ArrayType(u32),
        reference_first: ArrayType(u32),
        reference_next: ArrayType(u32),
        references: ArrayType(Reference),
        references_sorted: bool,
        scope_bounds: if (is_uniform) ArrayType(u32) else void,
        scopes: ArrayType(Scope),
        skip: if (is_skippable) Skip else void,

        const Semantic = @This();
        pub const Declaration = DeclarationType(Rules);
        pub const Limits = SemanticLimits;

        pub const Binding = struct {
            dead_zone_end: u32,
            extension: Rules.BindingExtension,
            from: u32,
            kind: Rules.BindingKind,
            name: Span,
            name_hash: u32,
            name_previous: u32,
            namespace: Rules.Namespace,
            node: u32,
            reference_count: u32,
            scope: u32,
            scope_previous: u32,
        };

        pub const Climb = if (@hasDecl(Rules, "Climb")) Rules.Climb else struct {};

        const BindingReferences = struct {
            binding: u32,
            pending: ?u32,
            semantic: *const Semantic,
            steps: u32,

            pub fn next(iterator: *BindingReferences) ?Reference {
                if (iterator.pending == null) {
                    const binding = iterator.semantic.at(iterator.binding);

                    assert(iterator.steps == binding.reference_count);

                    return null;
                }

                const index = iterator.pending.?;
                const reference = iterator.semantic.reference_at(index);

                assert(reference.resolution.bound == iterator.binding);

                iterator.pending = iterator.semantic.reference_next_of(index);
                iterator.steps += 1;

                assert(iterator.steps <= iterator.semantic.reference_count());

                return reference;
            }
        };

        pub const Reference = struct {
            context: Context,
            dead_zone: bool,
            extension: Rules.ReferenceExtension,
            name: Span,
            name_hash: u32,
            namespace: Rules.Namespace,
            node: u32,
            resolution: Resolution,
            scope: u32,
        };

        const BucketKey = struct {
            hash: u32,
            scope: u32,
        };

        const ChainQuery = struct {
            hash: u32,
            kind: Rules.BindingKind,
            name: []const u8,
            scope: u32,
            source: []const u8,
        };

        pub const Scope = struct {
            dynamic: bool,
            extension: Rules.ScopeExtension,
            kind: Rules.ScopeKind,
            node: u32,
            parent: u32,
        };

        const ScopeBindings = struct {
            index: u32,
            scope: u32,
            semantic: *const Semantic,
            steps: u32,

            pub fn next(iterator: *ScopeBindings) ?u32 {
                const total = iterator.semantic.count();

                while (iterator.index < total) {
                    const index = iterator.index;

                    iterator.index += 1;

                    if (iterator.semantic.at(index).scope != iterator.scope) continue;

                    iterator.steps += 1;

                    assert(iterator.steps <= total);

                    return index;
                }

                assert(iterator.index == total);

                return null;
            }
        };

        const Found = struct {
            dynamic_seen: bool,
            glob_binding: ?u32 = null,
            index: ?u32,
            open_seen: bool = false,

            const hidden: Found = .{ .dynamic_seen = true, .index = null, .open_seen = true };
        };

        const Search = struct {
            index: u32,
            position: Position,
            reference: *const Reference,
            slot: u32,
        };

        const Skip = SemanticSkipType(if (is_yielding) namespace_count + 1 else namespace_count);
        const is_skippable = @hasDecl(Rules, "order_max");
        const is_uniform = climb_is_uniform(Rules);
        const is_yielding = @hasDecl(Rules, "yields");
        const namespace_count: u32 = @typeInfo(Rules.Namespace).@"enum".field_names.len;
        pub const build = Rules.build;

        pub fn init(
            semantic: *Semantic,
            gpa: std.mem.Allocator,
            limits: *const SemanticLimits,
        ) std.mem.Allocator.Error!void {
            assert(limits.binding_count_max > 0);
            assert(limits.fact_count_max > 0);
            assert(limits.reference_count_max > 0);
            assert(limits.scope_count_max > 0);

            semantic.bindings = try .init(gpa, limits.binding_count_max);
            errdefer semantic.bindings.deinit(gpa);

            semantic.facts = try .init(gpa, limits.fact_count_max);
            errdefer semantic.facts.deinit(gpa);

            semantic.heads = try .init(gpa, bucket_count_of(limits.binding_count_max));
            errdefer semantic.heads.deinit(gpa);

            semantic.reference_first = try .init(gpa, limits.binding_count_max);
            errdefer semantic.reference_first.deinit(gpa);

            semantic.reference_next = try .init(gpa, limits.reference_count_max);
            errdefer semantic.reference_next.deinit(gpa);

            semantic.references = try .init(gpa, limits.reference_count_max);
            errdefer semantic.references.deinit(gpa);

            semantic.references_sorted = true;

            semantic.scopes = try .init(gpa, limits.scope_count_max);
            errdefer semantic.scopes.deinit(gpa);

            if (is_uniform) semantic.scope_bounds = try .init(gpa, limits.scope_count_max);
            errdefer if (is_uniform) semantic.scope_bounds.deinit(gpa);

            if (is_skippable) semantic.skip = try .init(gpa, limits.binding_count_max);
            errdefer if (is_skippable) semantic.skip.deinit(gpa);

            if (Rules.Extension != void) try semantic.extension.init(gpa, limits);

            semantic.heads.fill(none);

            assert(semantic.heads.full());
            assert(semantic.count() == 0);
        }

        pub fn deinit(semantic: *Semantic, gpa: std.mem.Allocator) void {
            assert(semantic.heads.full());
            assert(std.math.isPowerOfTwo(semantic.heads.count()));

            if (Rules.Extension != void) semantic.extension.deinit(gpa);

            if (is_skippable) semantic.skip.deinit(gpa);
            if (is_uniform) semantic.scope_bounds.deinit(gpa);

            semantic.scopes.deinit(gpa);
            semantic.references.deinit(gpa);
            semantic.reference_next.deinit(gpa);
            semantic.reference_first.deinit(gpa);
            semantic.heads.deinit(gpa);
            semantic.facts.deinit(gpa);
            semantic.bindings.deinit(gpa);
            semantic.* = undefined;
        }

        pub fn clear(semantic: *Semantic) void {
            assert(semantic.heads.full());

            _ = semantic.bindings_take();

            semantic.facts.clear();
            semantic.reference_first.clear();
            semantic.reference_next.clear();
            semantic.references.clear();
            semantic.references_sorted = true;

            semantic.scopes.clear();

            if (is_skippable) semantic.skip.clear();
            if (is_uniform) semantic.scope_bounds.clear();
            if (Rules.Extension != void) semantic.extension.clear();

            assert(semantic.count() == 0);
            assert(semantic.scope_count() == 0);
        }

        pub fn bindings_take(semantic: *Semantic) []const Binding {
            assert(semantic.heads.full());

            const heads = semantic.heads.slice();
            const bindings = semantic.bindings.const_slice();

            for (bindings) |held| {
                heads[
                    semantic.bucket_of(.{
                        .hash = held.name_hash,
                        .scope = held.scope,
                    })
                ] = none;
            }

            semantic.bindings.clear();

            assert(semantic.count() == 0);

            return bindings;
        }

        pub fn scope_root(
            semantic: *Semantic,
            kind: Rules.ScopeKind,
            node: u32,
            extension: Rules.ScopeExtension,
        ) void {
            assert(semantic.scope_count() == 0);
            assert(semantic.count() == 0);
            assert(node == 0);

            semantic.scopes.push(.{
                .dynamic = false,
                .extension = extension,
                .kind = kind,
                .node = node,
                .parent = none,
            });

            assert(semantic.scope_count() == 1);
        }

        pub fn scope_open(
            semantic: *Semantic,
            site: ScopeSite,
            kind: Rules.ScopeKind,
            extension: Rules.ScopeExtension,
        ) error{Truncated}!u32 {
            assert(site.parent < semantic.scope_count());
            assert(site.node != none);

            if (semantic.scopes.full()) return error.Truncated;

            const index = semantic.scope_count();

            semantic.scopes.push(.{
                .dynamic = false,
                .extension = extension,
                .kind = kind,
                .node = site.node,
                .parent = site.parent,
            });

            assert(semantic.scope_count() == index + 1);
            assert(semantic.scope_at(index).parent == site.parent);

            return index;
        }

        pub fn scope_mark_dynamic(semantic: *Semantic, scope: u32) void {
            assert(scope < semantic.scope_count());

            semantic.scopes.slice()[scope].dynamic = true;

            assert(semantic.scope_at(scope).dynamic);
        }

        pub fn scope_after(semantic: *const Semantic, scope: u32, climb: *Climb) u32 {
            assert(scope < semantic.scope_count());

            const after = if (comptime @hasDecl(Rules, "Climb"))
                Rules.scope_after(semantic, scope, climb)
            else
                semantic.scope_at(scope).parent;

            assert(after == none or after < semantic.scope_count());

            return after;
        }

        pub fn scope_landing(semantic: *const Semantic, scope: u32, kind: Rules.BindingKind) u32 {
            assert(scope < semantic.scope_count());

            var current = scope;

            for (0..semantic.scope_count() + 1) |_| {
                const held = semantic.scope_at(current);
                if (Rules.lands(kind, held.kind)) break;
                if (held.parent == none) break;

                current = held.parent;
            }

            assert(current < semantic.scope_count());
            assert(current <= scope or !Rules.scopes_in_walk_order);

            return current;
        }

        pub fn declare(
            semantic: *Semantic,
            source: []const u8,
            scope: u32,
            declaration: *const Declaration,
        ) error{Truncated}!u32 {
            assert(scope < semantic.scope_count());
            assert(declaration.name.end() <= source.len);

            if (semantic.bindings.full()) return error.Truncated;

            const name = semantic.spelling(source, declaration);
            const hash = hash_of(name);
            const index = semantic.count();
            const bucket = semantic.bucket_of(.{ .hash = hash, .scope = scope });

            const previous = semantic.chained(&.{
                .hash = hash,
                .kind = declaration.kind,
                .name = name,
                .scope = scope,
                .source = source,
            });

            semantic.bindings.push(.{
                .dead_zone_end = declaration.dead_zone_end,
                .extension = declaration.extension,
                .from = declaration.from,
                .kind = declaration.kind,
                .name = declaration.name,
                .name_hash = hash,
                .name_previous = previous orelse none,
                .namespace = Rules.namespace_of(declaration.kind),
                .node = declaration.node,
                .reference_count = 0,
                .scope = scope,
                .scope_previous = semantic.heads.get(bucket),
            });

            semantic.heads.slice()[bucket] = index;

            assert(semantic.count() == index + 1);
            assert(semantic.heads.get(bucket) == index);

            return index;
        }

        pub fn refer(
            semantic: *Semantic,
            source: []const u8,
            reference: *const Reference,
        ) error{Truncated}!void {
            assert(reference.scope < semantic.scope_count());
            assert(reference.name.end() <= source.len);
            assert(reference.resolution == .unresolved);

            if (semantic.references.full()) return error.Truncated;

            const reference_count_before = semantic.reference_count();
            var held = reference.*;

            held.dead_zone = false;
            held.name_hash = hash_of(semantic.spelling(source, reference));

            semantic.references.push(held);

            assert(semantic.reference_count() == reference_count_before + 1);
        }

        pub fn fact_push(semantic: *Semantic, fact: Fact) error{Truncated}!void {
            assert(fact.local.length <= std.math.maxInt(u32) - fact.local.offset);

            const fact_count_before = semantic.facts.count();

            try semantic.facts.push(fact);

            assert(semantic.facts.count() == fact_count_before + 1);
        }

        pub fn binding_newest(semantic: *const Semantic, scope: u32, query: *const Lookup) ?u32 {
            assert(scope < semantic.scope_count());
            assert(query.name.len > 0);
            assert(query.source.len <= std.math.maxInt(u32));

            const bucket = semantic.bucket_of(.{ .hash = hash_of(query.name), .scope = scope });

            return semantic.binding_chained(query, .{
                .namespace = null,
                .scope = scope,
                .start = semantic.heads.get(bucket),
            });
        }

        pub fn binding_newest_in(
            semantic: *const Semantic,
            scope: u32,
            namespace: Rules.Namespace,
            query: *const Lookup,
        ) ?u32 {
            assert(scope < semantic.scope_count());
            assert(query.name.len > 0);
            assert(query.source.len <= std.math.maxInt(u32));

            const bucket = semantic.bucket_of(.{ .hash = hash_of(query.name), .scope = scope });

            return semantic.binding_chained(query, .{
                .namespace = namespace,
                .scope = scope,
                .start = semantic.heads.get(bucket),
            });
        }

        pub fn binding_older(semantic: *const Semantic, newer: u32, query: *const Lookup) ?u32 {
            assert(newer < semantic.count());
            assert(query.name.len > 0);

            const held = semantic.at(newer);

            return semantic.binding_chained(query, .{
                .namespace = null,
                .scope = held.scope,
                .start = held.scope_previous,
            });
        }

        fn binding_chained(
            semantic: *const Semantic,
            query: *const Lookup,
            chain: struct { namespace: ?Rules.Namespace, scope: u32, start: u32 },
        ) ?u32 {
            assert(chain.scope < semantic.scope_count());
            assert(chain.start == none or chain.start < semantic.count());
            assert(query.name.len > 0);

            const hash = hash_of(query.name);
            var index = chain.start;

            for (0..semantic.count() + 1) |_| {
                if (index == none) break;

                const held = semantic.at(index);

                assert(held.scope_previous == none or held.scope_previous < index);

                const same = held.scope == chain.scope and held.name_hash == hash;

                if (same) {
                    const wanted = chain.namespace orelse held.namespace;

                    if (held.namespace == wanted) {
                        if (names_equal(&.{
                            .left = semantic.spelling(query.source, &held),
                            .right = bare(query.name),
                        })) return index;
                    }
                }

                index = held.scope_previous;
            }

            return null;
        }

        pub fn declared_by(
            semantic: *const Semantic,
            source: []const u8,
            reference: *const Reference,
        ) ?u32 {
            assert(reference.scope < semantic.scope_count());
            assert(reference.name.end() <= source.len);

            var held = reference.*;

            held.name_hash = hash_of(semantic.spelling(source, reference));

            const start = Rules.start_scope(semantic, source, &held);
            const found = semantic.found_of(source, &held, start);
            const index = found.index orelse found.glob_binding orelse return null;

            if (comptime @hasDecl(Rules, "declaration_of")) {
                return Rules.declaration_of(semantic, index, reference.namespace) orelse index;
            }

            return index;
        }

        pub fn resolve(
            semantic: *Semantic,
            source: []const u8,
            options: *const Rules.Options,
        ) void {
            assert(source.len <= std.math.maxInt(u32));

            const references = semantic.references.slice();

            assert(references.len <= semantic.references.capacity());

            if (is_skippable) semantic.skip_build();
            if (is_uniform) semantic.scope_bounds_build();

            for (references) |*reference| {
                assert(reference.scope < semantic.scope_count());

                const start = Rules.start_scope(semantic, source, reference);
                const found = semantic.found_of(source, reference, start);

                if (found.index) |index| {
                    semantic.bind(reference, index);

                    if (comptime @hasDecl(Rules, "declaration_of")) {
                        const wanted = reference.namespace;

                        reference.extension.declaration =
                            Rules.declaration_of(semantic, index, wanted);
                    }

                    continue;
                }

                if (comptime @hasDecl(Rules, "declaration_of")) {
                    if (found.glob_binding) |index| {
                        const wanted = reference.namespace;
                        const declaration = Rules.declaration_of(semantic, index, wanted);

                        reference.extension.declaration = declaration orelse index;
                        reference.resolution = .maybe;

                        continue;
                    }
                }

                const name = semantic.spelling(source, reference);

                reference.resolution = if (comptime @hasDecl(Rules, "absent"))
                    Rules.absent(semantic, source, reference, &.{
                        .dynamic = found.dynamic_seen,
                        .open = found.open_seen,
                        .options = options,
                    })
                else if (Rules.is_builtin(name, options))
                    .builtin
                else
                    Rules.fallback(reference, found.dynamic_seen);

                assert(reference.resolution != .bound);
            }

            Rules.after_resolve(semantic, source, options);
            semantic.references_chain();

            assert(references.len == semantic.reference_count());
        }

        pub fn at(semantic: *const Semantic, index: u32) Binding {
            assert(index < semantic.count());

            const binding = semantic.bindings.get(index);

            assert(binding.scope < semantic.scope_count());
            assert(binding.name_previous == none or binding.name_previous < index);

            return binding;
        }

        pub fn binding_slice(semantic: *const Semantic) []const Binding {
            const bindings = semantic.bindings.const_slice();

            assert(bindings.len == semantic.count());
            if (bindings.len > 0) assert(semantic.scope_count() > 0);

            return bindings;
        }

        pub fn bindings_of(semantic: *const Semantic, scope: u32) ScopeBindings {
            assert(scope < semantic.scope_count());

            return .{ .index = 0, .scope = scope, .semantic = semantic, .steps = 0 };
        }

        pub fn count(semantic: *const Semantic) u32 {
            const result = semantic.bindings.count();

            assert(result <= semantic.bindings.capacity());

            return result;
        }

        pub fn fact_slice(semantic: *const Semantic) []const Fact {
            return semantic.facts.slice();
        }

        pub fn reference_at(semantic: *const Semantic, index: u32) Reference {
            assert(index < semantic.reference_count());

            const reference = semantic.references.get(index);

            assert(reference.scope < semantic.scope_count());

            return reference;
        }

        pub fn reference_count(semantic: *const Semantic) u32 {
            const result = semantic.references.count();

            assert(result <= semantic.references.capacity());

            return result;
        }

        pub fn reference_row(semantic: *const Semantic, index: u32) ReferenceRow {
            assert(index < none);

            const reference = semantic.reference_at(index);

            return .{
                .declaration = declaration_of(&reference),
                .is_store = reference.context != .load,
                .name = reference.name,
                .node = reference.node,
                .resolution = reference.resolution,
                .scope = reference.scope,
            };
        }

        pub fn reference_slice(semantic: *const Semantic) []const Reference {
            const references = semantic.references.const_slice();

            assert(references.len == semantic.reference_count());

            return references;
        }

        fn declaration_of(reference: *const Reference) ?u32 {
            assert(reference.scope < none);

            if (!@hasDecl(Rules, "declaration_of")) return null;

            const found = reference.extension.declaration orelse return null;

            assert(reference.resolution == .bound or reference.resolution == .maybe);

            return found;
        }

        pub fn reference_bound_named(semantic: *const Semantic, name: Span) ?u32 {
            assert(name.length <= std.math.maxInt(u32) - name.offset);

            return semantic.reference_named(name, .bound);
        }

        pub fn reference_declared_named(semantic: *const Semantic, name: Span) ?u32 {
            assert(name.length <= std.math.maxInt(u32) - name.offset);

            return semantic.reference_named(name, .declared);
        }

        pub fn reference_undeclared_named(semantic: *const Semantic, name: Span) ?u32 {
            assert(name.length <= std.math.maxInt(u32) - name.offset);

            return semantic.reference_named(name, .undeclared);
        }

        fn reference_named(
            semantic: *const Semantic,
            name: Span,
            wanted: enum { bound, declared, undeclared },
        ) ?u32 {
            assert(name.length <= std.math.maxInt(u32) - name.offset);

            const references = semantic.references.const_slice();
            const sorted = semantic.references_sorted;
            const offset = name.offset;

            const start = if (sorted)
                std.sort.partitionPoint(Reference, references, offset, reference_before)
            else
                0;

            const stop = if (sorted)
                std.sort.partitionPoint(Reference, references, offset, reference_at_or_before)
            else
                references.len;

            assert(start <= stop);
            assert(stop <= references.len);

            for (references[start..stop], start..) |*held, index| {
                if (held.name.offset != name.offset) continue;
                if (held.name.length != name.length) continue;

                const is_declared = held.resolution == .bound or declaration_of(held) != null;

                const is_wanted = switch (wanted) {
                    .bound => held.resolution == .bound,
                    .declared => is_declared,
                    .undeclared => !is_declared,
                };

                if (!is_wanted) continue;

                assert(index < std.math.maxInt(u32));

                return @intCast(index);
            }

            return null;
        }

        pub fn reference_first_of(semantic: *const Semantic, binding: u32) ?u32 {
            assert(binding < semantic.count());
            assert(semantic.reference_first.count() == semantic.count());

            const first = semantic.reference_first.get(binding);

            if (first != none) assert(first < semantic.reference_count());

            return if (first == none) null else first;
        }

        pub fn reference_next_of(semantic: *const Semantic, index: u32) ?u32 {
            assert(index < semantic.reference_count());
            assert(semantic.reference_next.count() == semantic.reference_count());

            const next = semantic.reference_next.get(index);

            if (next != none) assert(next > index);

            return if (next == none) null else next;
        }

        pub fn references_of(semantic: *const Semantic, binding: u32) BindingReferences {
            assert(binding < semantic.count());

            return .{
                .binding = binding,
                .pending = semantic.reference_first_of(binding),
                .semantic = semantic,
                .steps = 0,
            };
        }

        pub fn row(semantic: *const Semantic, index: u32) Row {
            assert(index < none);

            const binding = semantic.at(index);

            return .{
                .class = Rules.class_of(binding.kind),
                .name = binding.name,
                .node = binding.node,
                .scope = binding.scope,
            };
        }

        pub fn scope_at(semantic: *const Semantic, index: u32) Scope {
            assert(index < semantic.scope_count());

            const scope = semantic.scopes.get(index);

            if (Rules.scopes_in_walk_order) assert(scope.parent == none or scope.parent < index);

            return scope;
        }

        pub fn scope_count(semantic: *const Semantic) u32 {
            const result = semantic.scopes.count();

            assert(result <= semantic.scopes.capacity());

            return result;
        }

        pub fn scope_row(semantic: *const Semantic, index: u32) ScopeRow {
            assert(index < none);

            const scope = semantic.scope_at(index);

            return .{
                .class = Rules.scope_class_of(scope.kind),
                .node = scope.node,
                .parent = if (scope.parent == none) null else scope.parent,
            };
        }

        pub fn scope_slice(semantic: *const Semantic) []const Scope {
            const scopes = semantic.scopes.const_slice();

            assert(scopes.len == semantic.scope_count());

            return scopes;
        }

        fn reference_at_or_before(offset: u32, reference: Reference) bool {
            assert(reference.name.length <= std.math.maxInt(u32) - reference.name.offset);

            return reference.name.offset <= offset;
        }

        fn reference_before(offset: u32, reference: Reference) bool {
            assert(reference.name.length <= std.math.maxInt(u32) - reference.name.offset);

            return reference.name.offset < offset;
        }

        fn scope_bounds_build(semantic: *Semantic) void {
            assert(is_uniform);
            assert(semantic.scope_count() <= semantic.scope_bounds.capacity());

            semantic.scope_bounds.clear();

            for (semantic.scope_slice(), 0..) |*scope, index| {
                semantic.scope_bounds.push(if (scope.dynamic) @intCast(index) else none);
            }

            const bounds = semantic.scope_bounds.slice();

            for (semantic.binding_slice()) |*held| bounds[held.scope] = held.scope;

            for (semantic.scope_slice(), bounds) |*scope, *bound| {
                if (bound.* != none) continue;
                if (scope.parent == none) continue;

                bound.* = bounds[scope.parent];
            }

            assert(bounds.len == semantic.scope_count());
        }

        fn scope_bound_above(semantic: *const Semantic, scope: u32) u32 {
            assert(scope < semantic.scope_count());
            assert(semantic.scope_bounds.count() == semantic.scope_count());

            const parent = semantic.scope_at(scope).parent;
            if (parent == none) return none;

            const bound = semantic.scope_bounds.get(parent);

            assert(bound == none or bound <= parent);

            return bound;
        }

        fn scope_outward(semantic: *const Semantic, scope: u32, climb: *Climb) u32 {
            assert(scope < semantic.scope_count());

            if (comptime is_uniform) return semantic.scope_bound_above(scope);
            return semantic.scope_after(scope, climb);
        }

        fn skip_build(semantic: *Semantic) void {
            assert(is_skippable);

            semantic.skip.clear();

            for (semantic.binding_slice()) |*held| {
                var orders: Skip.Orders = @splat(none);
                const plain = orders[0..namespace_count];

                for (std.enums.values(Rules.Namespace), plain) |wanted, *order| {
                    if (Rules.binds_in(held.kind, wanted)) order.* = Rules.order_min(held);
                }

                if (comptime is_yielding) {
                    const scope = semantic.scope_at(held.scope).kind;
                    const is_kept = is_final(held, scope, Rules.yielded);

                    if (is_kept) orders[namespace_count] = orders[@backingInt(Rules.yielded)];
                }

                semantic.skip.push(&.{ .orders = orders, .previous = held.scope_previous });
            }

            assert(semantic.skip.count() == semantic.count());
        }

        fn references_chain(semantic: *Semantic) void {
            const references = semantic.references.const_slice();

            semantic.reference_first.clear();
            semantic.reference_next.clear();

            for (0..semantic.count()) |_| semantic.reference_first.push(none);
            for (0..references.len) |_| semantic.reference_next.push(none);

            const first = semantic.reference_first.slice();
            const next = semantic.reference_next.slice();
            var sorted = true;

            for (0..references.len) |offset| {
                const index = references.len - 1 - offset;

                if (index > 0) {
                    if (references[index - 1].name.offset > references[index].name.offset) {
                        sorted = false;
                    }
                }

                switch (references[index].resolution) {
                    .bound => |binding| {
                        next[index] = first[binding];
                        first[binding] = @intCast(index);
                    },
                    else => {},
                }
            }

            semantic.references_sorted = sorted;

            assert(first.len == semantic.count());
            assert(next.len == references.len);
        }

        fn bind(semantic: *Semantic, reference: *Reference, index: u32) void {
            assert(index < semantic.count());

            const binding = &semantic.bindings.slice()[index];

            assert(binding.name_hash == reference.name_hash);
            assert(binding.reference_count < semantic.references.capacity());

            binding.reference_count += 1;
            reference.resolution = .{ .bound = index };

            reference.dead_zone = binding.dead_zone_end != none and
                reference.name.offset < binding.dead_zone_end;

            assert(reference.resolution.bound == index);
        }

        pub fn bucket_of(semantic: *const Semantic, key: BucketKey) u32 {
            assert(key.scope < semantic.scope_count());

            const bucket_count = semantic.heads.count();
            const bucket = (key.hash ^ (key.scope *% 2_654_435_761)) & (bucket_count - 1);

            assert(std.math.isPowerOfTwo(bucket_count));
            assert(bucket < bucket_count);

            return bucket;
        }

        fn chained(semantic: *const Semantic, query: *const ChainQuery) ?u32 {
            assert(query.scope < semantic.scope_count());
            assert(query.source.len <= std.math.maxInt(u32));
            assert(query.name.len <= std.math.maxInt(u32));
            assert(query.hash < none);

            var index = semantic.heads.get(semantic.bucket_of(.{
                .hash = query.hash,
                .scope = query.scope,
            }));

            for (0..semantic.count() + 1) |_| {
                if (index == none) break;

                const held = semantic.at(index);

                assert(held.scope_previous == none or held.scope_previous < index);

                const same = held.scope == query.scope and held.name_hash == query.hash;

                if (same) {
                    if (Rules.chains_with(.{ .kind = query.kind, .previous = held.kind })) {
                        if (names_equal(&.{
                            .left = semantic.spelling(query.source, &held),
                            .right = query.name,
                        })) {
                            return index;
                        }
                    }
                }

                index = held.scope_previous;
            }

            return null;
        }

        fn found_of(
            semantic: *const Semantic,
            source: []const u8,
            reference: *const Reference,
            start: u32,
        ) Found {
            assert(start < semantic.scope_count());
            assert(source.len <= std.math.maxInt(u32));

            const found = semantic.lookup(source, reference, reference.namespace, start);
            if (found.index != null) return found;
            if (found.glob_binding != null) return found;

            const retry = Rules.retry_namespace(reference) orelse return found;
            const again = semantic.lookup(source, reference, retry, start);

            if (again.index == null) assert(again.dynamic_seen == found.dynamic_seen);

            return again;
        }

        fn bare(name: []const u8) []const u8 {
            assert(name.len <= std.math.maxInt(u32));

            return if (comptime @hasDecl(Rules, "bare")) Rules.bare(name) else name;
        }

        pub fn hash_of(name: []const u8) u32 {
            assert(name.len <= std.math.maxInt(u32));

            if (comptime @hasDecl(Rules, "name_hash")) return Rules.name_hash(name);
            return name_hash(bare(name));
        }

        fn lookup(
            semantic: *const Semantic,
            source: []const u8,
            reference: *const Reference,
            wanted: Rules.Namespace,
            start: u32,
        ) Found {
            assert(start < semantic.scope_count());
            assert(source.len <= std.math.maxInt(u32));

            assert(wanted == reference.namespace or
                (Rules.retry_namespace(reference) orelse reference.namespace) == wanted);

            if (comptime @hasDecl(Rules, "priority_scope")) {
                if (Rules.priority_scope(semantic, reference, start)) |preferred| {
                    const held: Position = .preferred;
                    const match = semantic.match_in(source, reference, wanted, preferred, held);
                    if (match) |index| return .{ .dynamic_seen = false, .index = index };
                }
            }

            var scope = start;
            var climb: Climb = .{};
            var dynamic_seen = false;
            var open_seen = false;

            var position: Position = .{
                .crossed_function = start != reference.scope,
                .redirected = start != reference.scope,
                .start = true,
            };

            for (0..semantic.scope_count() + 1) |_| {
                if (scope == none) break;

                const held = semantic.scope_at(scope);

                if (!Rules.skips(held.kind, position)) {
                    const match = semantic.match_in(source, reference, wanted, scope, position);
                    if (match) |index| return .{ .dynamic_seen = dynamic_seen, .index = index };
                }

                if (semantic.is_hidden(source, reference, wanted, scope)) return .hidden;

                if (comptime @hasDecl(Rules, "glob_reach")) {
                    const reaches = held.dynamic and !position.crossed_function;

                    if (reaches) {
                        const reach = Rules.glob_reach(semantic, source, reference, wanted, scope);
                        if (reach.index) |index| return found_through(&reach, index);

                        dynamic_seen = true;
                        open_seen = open_seen or reach.open;
                    }
                } else {
                    dynamic_seen = dynamic_seen or held.dynamic;
                }

                position.from_type = (position.start or position.from_type) and
                    types_in(held.kind);

                position.start = false;
                position.crossed_function = position.crossed_function or Rules.crosses(held.kind);

                scope = semantic.scope_outward(scope, &climb);
            }

            return .{ .dynamic_seen = dynamic_seen, .index = null, .open_seen = open_seen };
        }

        fn found_through(reach: *const Rules.Reach, index: u32) Found {
            assert(index < none);
            assert(reach.index == index);

            return .{
                .dynamic_seen = true,
                .glob_binding = if (reach.enclosed) null else index,
                .index = if (reach.enclosed) index else null,
            };
        }

        fn is_final(
            binding: *const Binding,
            scope: Rules.ScopeKind,
            wanted: Rules.Namespace,
        ) bool {
            assert(binding.scope != none);
            assert(@backingInt(scope) < @typeInfo(Rules.ScopeKind).@"enum".field_names.len);

            if (Rules.pick == .oldest) return false;
            if (comptime !is_yielding) return true;
            if (wanted != Rules.yielded) return true;
            return !Rules.yields(binding, scope);
        }

        fn is_hidden(
            semantic: *const Semantic,
            source: []const u8,
            reference: *const Reference,
            wanted: Rules.Namespace,
            scope: u32,
        ) bool {
            if (!@hasDecl(Rules, "hides")) return false;

            assert(reference.name.end() <= source.len);
            assert(scope < semantic.scope_count());

            return Rules.hides(semantic, source, reference, wanted, scope);
        }

        fn is_visible(
            semantic: *const Semantic,
            index: u32,
            reference: *const Reference,
            scope: Rules.ScopeKind,
            order: Order,
            position: Position,
        ) bool {
            assert(index < semantic.count());
            assert(reference.scope < semantic.scope_count());

            const held = semantic.at(index);
            const offset = reference.name.offset;

            return if (comptime @hasDecl(Rules, "visible_in"))
                Rules.visible_in(semantic, index, &held, reference, scope, position)
            else if (comptime @hasDecl(Rules, "visible"))
                Rules.visible(&held, reference, scope, position)
            else switch (order) {
                .from => held.from <= offset,
                .from_or_self => held.from <= offset or held.name.offset == offset,
                .unordered => true,
            };
        }

        fn kept_of(picked: ?u32, index: u32) u32 {
            assert(index != none);
            if (picked) |held| assert(held > index);

            if (Rules.pick == .oldest) return index;
            return picked orelse index;
        }

        pub fn match_in(
            semantic: *const Semantic,
            source: []const u8,
            reference: *const Reference,
            wanted: Rules.Namespace,
            scope: u32,
            position: Position,
        ) ?u32 {
            assert(scope < semantic.scope_count());
            assert(source.len <= std.math.maxInt(u32));

            assert(wanted == reference.namespace or
                (Rules.retry_namespace(reference) orelse reference.namespace) == wanted);

            if (position.redirected) assert(position.crossed_function);

            const kind = semantic.scope_at(scope).kind;

            const order: Order = if (comptime @hasDecl(Rules, "order"))
                Rules.order(reference, kind, position)
            else
                .unordered;

            const name = semantic.spelling(source, reference);
            var index = semantic.heads.get(semantic.bucket_of(.{
                .hash = reference.name_hash,
                .scope = scope,
            }));
            var picked: ?u32 = null;

            for (0..semantic.count() + 1) |_| {
                index = semantic.reachable_from(&.{
                    .index = index,
                    .position = position,
                    .reference = reference,
                    .slot = slot_of(wanted, picked),
                });

                if (index == none) break;

                const held = semantic.at(index);

                assert(held.scope_previous == none or held.scope_previous < index);

                const visible = semantic.is_visible(index, reference, kind, order, position);
                const same = held.scope == scope and held.name_hash == reference.name_hash;
                const candidate = same and visible and Rules.binds_in(held.kind, wanted);

                if (candidate) {
                    if (names_equal(&.{
                        .left = semantic.spelling(source, &held),
                        .right = name,
                    })) {
                        if (is_final(&held, kind, wanted)) return index;

                        picked = kept_of(picked, index);
                    }
                }

                index = held.scope_previous;
            }

            if (picked) |held| assert(semantic.at(held).scope == scope);

            return picked;
        }

        fn reachable_from(semantic: *const Semantic, search: *const Search) u32 {
            const index = search.index;

            assert(index == none or index < semantic.count());
            assert(search.reference.scope < semantic.scope_count());

            if (!is_skippable) return index;
            if (semantic.skip.count() == 0) return index;

            const bound = Rules.order_max(search.reference, search.position);
            const order_max = bound orelse return index;
            const query: Skip.Query = .{ .order_max = order_max, .slot = search.slot };
            var current = index;

            for (0..semantic.count() + 1) |_| {
                if (current == none) break;

                current = semantic.skip.past(current, &query) orelse break;
            }

            assert(current == none or current <= index);

            return current;
        }

        pub fn names_equal(pair: *const NamePair) bool {
            assert(pair.left.len <= std.math.maxInt(u32));
            assert(pair.right.len <= std.math.maxInt(u32));

            if (comptime @hasDecl(Rules, "names_equal")) return Rules.names_equal(pair);
            return std.mem.eql(u8, pair.left, pair.right);
        }

        fn slot_of(wanted: Rules.Namespace, picked: ?u32) u32 {
            if (picked) |index| assert(index != none);

            const slot: u32 = @backingInt(wanted);

            assert(slot < namespace_count);

            if (comptime !is_yielding) return slot;
            return if (picked == null) slot else namespace_count;
        }

        fn spelling(semantic: *const Semantic, source: []const u8, item: anytype) []const u8 {
            assert(item.name.end() <= source.len);

            if (comptime @hasDecl(Rules, "spelling")) return Rules.spelling(semantic, source, item);
            return bare(item.name.text(source));
        }

        fn types_in(kind: Rules.ScopeKind) bool {
            if (!@hasDecl(Rules, "types")) return false;

            return Rules.types(kind);
        }
    };
}

const SemanticLimits = Limits;

const TestBindingKind = enum {
    class,
    constant,
    function,
    local,
    parameter,
    type_alias,
};

const TestExtension = struct {
    resolved: u32,

    pub fn init(
        extension: *TestExtension,
        gpa: std.mem.Allocator,
        limits: *const Limits,
    ) std.mem.Allocator.Error!void {
        _ = gpa;

        assert(limits.binding_count_max > 0);

        extension.resolved = 0;
    }

    pub fn deinit(extension: *TestExtension, gpa: std.mem.Allocator) void {
        _ = gpa;
        extension.* = undefined;
    }

    pub fn clear(extension: *TestExtension) void {
        extension.resolved = 0;
    }
};

const TestNamespace = enum {
    type,
    value,
};

const TestOptions = struct {
    globals: []const []const u8,
};

const TestReferenceExtension = struct {
    generic: bool = false,
    global: bool = false,

    const none: TestReferenceExtension = .{ .generic = false, .global = false };
};

fn TestRulesType(comptime pick_wanted: Pick, comptime order_wanted: Order) type {
    return struct {
        pub const BindingExtension = void;
        pub const BindingKind = TestBindingKind;
        pub const Extension = TestExtension;
        pub const Namespace = TestNamespace;
        pub const Options = TestOptions;
        pub const ReferenceExtension = TestReferenceExtension;
        pub const ScopeExtension = void;
        pub const ScopeKind = enum { block, class, function, module };
        pub const pick: Pick = pick_wanted;
        pub const scopes_in_walk_order: bool = true;

        pub fn after_resolve(semantic: anytype, source: []const u8, options: *const Options) void {
            _ = source;
            _ = options;
            comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

            semantic.extension.resolved += 1;
        }

        pub fn binds_in(kind: BindingKind, wanted: Namespace) bool {
            return namespace_of(kind) == wanted;
        }

        pub fn build(semantic: *SemanticType(@This()), source: []const u8) u32 {
            assert(source.len <= std.math.maxInt(u32));

            semantic.clear();
            semantic.scope_root(.module, 0, {});

            return semantic.scope_count();
        }

        pub fn chains_with(pair: ChainPairType(BindingKind)) bool {
            assert(@backingInt(pair.previous) < @typeInfo(BindingKind).@"enum".field_names.len);
            assert(@backingInt(pair.kind) < @typeInfo(BindingKind).@"enum".field_names.len);

            return namespace_of(pair.previous) == namespace_of(pair.kind);
        }

        pub fn class_of(kind: BindingKind) BindingClass {
            return switch (kind) {
                .class, .type_alias => .type,
                .constant => .constant,
                .function => .function,
                .local => .local,
                .parameter => .parameter,
            };
        }

        pub fn crosses(scope: ScopeKind) bool {
            return scope == .function;
        }

        pub fn fallback(
            reference: *const SemanticType(@This()).Reference,
            dynamic_seen: bool,
        ) Resolution {
            _ = reference;

            return if (dynamic_seen) .maybe else .unresolved;
        }

        pub fn is_builtin(name: []const u8, options: *const Options) bool {
            assert(name.len <= std.math.maxInt(u32));

            for (options.globals) |global| {
                if (std.mem.eql(u8, global, name)) return true;
            }

            return false;
        }

        pub fn lands(kind: BindingKind, scope: ScopeKind) bool {
            if (kind != .function) return true;
            return scope == .function or scope == .module;
        }

        pub fn namespace_of(kind: BindingKind) Namespace {
            return switch (kind) {
                .class, .type_alias => .type,
                .constant, .function, .local, .parameter => .value,
            };
        }

        pub fn order(
            reference: *const SemanticType(@This()).Reference,
            scope: ScopeKind,
            position: Position,
        ) Order {
            _ = reference;
            _ = position;

            return switch (scope) {
                .block, .function => order_wanted,
                .class, .module => .unordered,
            };
        }

        pub fn retry_namespace(reference: *const SemanticType(@This()).Reference) ?Namespace {
            if (!reference.extension.generic) return null;
            if (reference.namespace != .type) return null;
            return .value;
        }

        pub fn scope_class_of(kind: ScopeKind) ScopeClass {
            return switch (kind) {
                .block => .block,
                .class => .type,
                .function => .function,
                .module => .module,
            };
        }

        pub fn skips(scope: ScopeKind, position: Position) bool {
            return scope == .class and !position.start;
        }

        pub fn start_scope(
            semantic: anytype,
            source: []const u8,
            reference: *const SemanticType(@This()).Reference,
        ) u32 {
            _ = semantic;
            _ = source;

            return if (reference.extension.global) 0 else reference.scope;
        }
    };
}

const TestRules = TestRulesType(.newest, .from_or_self);
const TestSemantic = SemanticType(TestRules);

const BoundExpect = struct {
    binding: u32,
    reference: u32,
};

const DeclareSpecification = struct {
    dead_zone_end: u32 = none,
    from: u32,
    kind: TestBindingKind,
    offset: u32,
    scope: u32,
};

const ReferenceSpecification = struct {
    extension: TestReferenceExtension = .none,
    offset: u32,
    scope: u32,
};

pub const none: u32 = std.math.maxInt(u32);
pub const reference_count_max: u32 = 1 << 20;
pub const scope_depth_max: u32 = 1 << 12;
const bucket_count_min: u32 = 16;

const rules_types = [_][]const u8{
    "BindingExtension",
    "BindingKind",
    "Extension",
    "Namespace",
    "Options",
    "ReferenceExtension",
    "ScopeExtension",
    "ScopeKind",
};

const rules_functions = [_][]const u8{
    "after_resolve",
    "binds_in",
    "build",
    "chains_with",
    "class_of",
    "crosses",
    "fallback",
    "is_builtin",
    "lands",
    "namespace_of",
    "retry_namespace",
    "scope_class_of",
    "skips",
    "start_scope",
};

const sample = "aaaaaaaaaa bbbbbbbbbb cccccccccc";
const no_globals: TestOptions = .{ .globals = &.{} };

const test_limits: Limits = .{
    .binding_count_max = 8,
    .fact_count_max = 2,
    .reference_count_max = 8,
    .scope_count_max = 4,
};

comptime {
    assert(std.math.isPowerOfTwo(bucket_count_min));
    assert(scope_depth_max < reference_count_max);
}

fn bucket_count_of(binding_count_max: u32) u32 {
    assert(binding_count_max > 0);
    assert(binding_count_max <= 1 << 31);

    const power = std.math.ceilPowerOfTwoAssert(u32, binding_count_max);
    const bucket_count = @max(power, bucket_count_min);

    assert(std.math.isPowerOfTwo(bucket_count));
    assert(bucket_count >= binding_count_max);

    return bucket_count;
}

fn climb_is_uniform(comptime Rules: type) bool {
    comptime {
        if (@hasDecl(Rules, "Climb")) return false;
        if (@hasDecl(Rules, "glob_reach")) return false;
        if (@hasDecl(Rules, "types")) return false;
        if (!Rules.scopes_in_walk_order) return false;

        for (std.enums.values(Rules.ScopeKind)) |kind| {
            if (Rules.crosses(kind)) return false;

            for ([_]bool{ false, true }) |start| {
                if (Rules.skips(kind, .{
                    .crossed_function = false,
                    .redirected = false,
                    .start = start,
                })) return false;
            }
        }

        return true;
    }
}

fn rules_check(comptime Rules: type) void {
    comptime {
        for (rules_types) |name| assert(@hasDecl(Rules, name));
        for (rules_functions) |name| assert(@hasDecl(Rules, name));

        const has_visible = @hasDecl(Rules, "visible") or @hasDecl(Rules, "visible_in");

        assert(@hasDecl(Rules, "order") != has_visible);
        assert(!(@hasDecl(Rules, "visible") and @hasDecl(Rules, "visible_in")));
        assert(@hasDecl(Rules, "name_hash") == @hasDecl(Rules, "names_equal"));

        assert(@hasDecl(Rules, "pick"));
        assert(@hasDecl(Rules, "scopes_in_walk_order"));
        assert(@TypeOf(Rules.pick) == Pick);
        assert(@TypeOf(Rules.scopes_in_walk_order) == bool);
        assert(@typeInfo(Rules.BindingKind) == .@"enum");
        assert(@typeInfo(Rules.Namespace) == .@"enum");
        assert(@typeInfo(Rules.ScopeKind) == .@"enum");
    }
}

fn test_declare(semantic: anytype, specification: *const DeclareSpecification) !u32 {
    assert(specification.scope < none);
    assert(specification.offset < none);
    assert(specification.from < none);
    assert(specification.dead_zone_end == none or
        specification.dead_zone_end >= specification.offset);
    comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

    return semantic.declare(sample, specification.scope, &.{
        .dead_zone_end = specification.dead_zone_end,
        .extension = {},
        .from = specification.from,
        .kind = specification.kind,
        .name = .{ .offset = specification.offset, .length = 1 },
        .node = specification.offset,
    });
}

fn test_refer(semantic: anytype, specification: ReferenceSpecification) !void {
    assert(specification.scope < none);
    assert(specification.offset < none);
    if (specification.extension.global) assert(!specification.extension.generic);
    comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

    try semantic.refer(sample, &.{
        .context = .load,
        .dead_zone = false,
        .extension = specification.extension,
        .name = .{ .offset = specification.offset, .length = 1 },
        .name_hash = 0,
        .namespace = if (specification.extension.generic) .type else .value,
        .node = specification.offset,
        .resolution = .unresolved,
        .scope = specification.scope,
    });
}

fn expect_bound(semantic: anytype, expected: BoundExpect) !void {
    assert(expected.reference <= reference_count_max);
    comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

    const held = semantic.reference_at(expected.reference);

    try std.testing.expectEqual(Resolution{ .bound = expected.binding }, held.resolution);
}

fn test_semantic(semantic: anytype) !void {
    comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

    try semantic.init(std.testing.allocator, &test_limits);

    semantic.scope_root(.module, 0, {});
}

test "a binding declared in a scope resolves a reference in that scope" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const binding = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });

    try test_refer(&semantic, .{ .offset = 3, .scope = 0 });
    try test_refer(&semantic, .{ .offset = 12, .scope = 0 });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(
        Resolution{ .bound = binding },
        semantic.reference_at(0).resolution,
    );
    try std.testing.expectEqual(Resolution.unresolved, semantic.reference_at(1).resolution);
    try std.testing.expectEqual(1, semantic.at(binding).reference_count);
    try std.testing.expectEqual(1, semantic.extension.resolved);
    try std.testing.expectEqual(BindingClass.local, semantic.row(binding).class);
    try std.testing.expectEqual(ScopeClass.module, semantic.scope_row(0).class);
    try std.testing.expectEqual(null, semantic.scope_row(0).parent);
}

test "shadowing picks the newest binding and oldest when the rules say so" {
    var newest: TestSemantic = undefined;

    try test_semantic(&newest);
    defer newest.deinit(std.testing.allocator);

    var oldest: SemanticType(TestRulesType(.oldest, .from_or_self)) = undefined;

    try test_semantic(&oldest);
    defer oldest.deinit(std.testing.allocator);

    const first = try test_declare(&newest, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });
    const second = try test_declare(&newest, &.{
        .from = 1,
        .kind = .local,
        .offset = 1,
        .scope = 0,
    });
    _ = try test_declare(&oldest, &.{ .from = 0, .kind = .local, .offset = 0, .scope = 0 });
    _ = try test_declare(&oldest, &.{ .from = 1, .kind = .local, .offset = 1, .scope = 0 });

    try test_refer(&newest, .{ .offset = 5, .scope = 0 });
    try test_refer(&oldest, .{ .offset = 5, .scope = 0 });
    newest.resolve(sample, &no_globals);
    oldest.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = second }, newest.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution{ .bound = first }, oldest.reference_at(0).resolution);
    try std.testing.expectEqual(first, newest.at(second).name_previous);
}

test "an ordered scope hides a later binding except at the binding's own name" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const block = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .block, {});
    const later = try test_declare(&semantic, &.{
        .from = 6,
        .kind = .local,
        .offset = 6,
        .scope = block,
    });

    try test_refer(&semantic, .{ .offset = 2, .scope = block });
    try test_refer(&semantic, .{ .offset = 6, .scope = block });
    try test_refer(&semantic, .{ .offset = 8, .scope = block });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution.unresolved, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution{ .bound = later }, semantic.reference_at(1).resolution);
    try std.testing.expectEqual(Resolution{ .bound = later }, semantic.reference_at(2).resolution);
}

test "a from order hides a later binding even at the binding's own name" {
    var semantic: SemanticType(TestRulesType(.newest, .from)) = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const block = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .block, {});
    const later = try test_declare(&semantic, &.{
        .from = 7,
        .kind = .local,
        .offset = 6,
        .scope = block,
    });

    try test_refer(&semantic, .{ .offset = 6, .scope = block });
    try test_refer(&semantic, .{ .offset = 8, .scope = block });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution.unresolved, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution{ .bound = later }, semantic.reference_at(1).resolution);
}

test "the walker runs as the semantic's own build" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    _ = try test_declare(&semantic, &.{ .from = 0, .kind = .local, .offset = 0, .scope = 0 });

    try std.testing.expectEqual(1, semantic.build(sample));
    try std.testing.expectEqual(0, semantic.count());
}

test "an unordered scope sees a later binding" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const later = try test_declare(&semantic, &.{
        .from = 6,
        .kind = .local,
        .offset = 6,
        .scope = 0,
    });

    try test_refer(&semantic, .{ .offset = 2, .scope = 0 });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = later }, semantic.reference_at(0).resolution);
}

test "a hoisted declaration lands in the enclosing function scope" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const function = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .function, {});
    const block = try semantic.scope_open(.{ .node = 2, .parent = function }, .block, {});
    const landing = semantic.scope_landing(block, .function);
    const hoisted = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .function,
        .offset = 6,
        .scope = landing,
    });

    try test_refer(&semantic, .{ .offset = 2, .scope = block });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(function, landing);
    try std.testing.expectEqual(block, semantic.scope_landing(block, .local));
    try expect_bound(&semantic, .{ .binding = hoisted, .reference = 0 });
}

test "a dead zone marks a reference before its end and leaves it bound" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const constant = try test_declare(&semantic, &.{
        .dead_zone_end = 6,
        .from = 4,
        .kind = .constant,
        .offset = 4,
        .scope = 0,
    });

    try test_refer(&semantic, .{ .offset = 1, .scope = 0 });
    try test_refer(&semantic, .{ .offset = 8, .scope = 0 });
    semantic.resolve(sample, &no_globals);

    try expect_bound(&semantic, .{ .binding = constant, .reference = 0 });
    try std.testing.expect(semantic.reference_at(0).dead_zone);
    try expect_bound(&semantic, .{ .binding = constant, .reference = 1 });
    try std.testing.expect(!semantic.reference_at(1).dead_zone);
}

test "a dynamic scope on the path yields maybe and a clean path yields unresolved" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const plain = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .block, {});
    const dynamic = try semantic.scope_open(.{ .node = 2, .parent = 0 }, .block, {});

    semantic.scope_mark_dynamic(dynamic);

    try test_refer(&semantic, .{ .offset = 0, .scope = plain });
    try test_refer(&semantic, .{ .offset = 0, .scope = dynamic });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution.unresolved, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.maybe, semantic.reference_at(1).resolution);
}

test "a builtin wins over the fallback" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    semantic.scope_mark_dynamic(0);

    try test_refer(&semantic, .{ .offset = 0, .scope = 0 });
    try test_refer(&semantic, .{ .offset = 11, .scope = 0 });
    semantic.resolve(sample, &.{ .globals = &.{"a"} });

    try std.testing.expectEqual(Resolution.builtin, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.maybe, semantic.reference_at(1).resolution);
}

test "a generic reference retries in the value namespace" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const value = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });

    try test_refer(&semantic, .{ .extension = .{ .generic = true }, .offset = 3, .scope = 0 });
    try test_refer(&semantic, .{ .extension = .{ .generic = false }, .offset = 4, .scope = 0 });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = value }, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution{ .bound = value }, semantic.reference_at(1).resolution);
}

test "a retry that binds below a dynamic scope binds" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    semantic.scope_mark_dynamic(0);

    const function = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .function, {});
    const value = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = function,
    });

    try test_refer(&semantic, .{
        .extension = .{ .generic = true },
        .offset = 3,
        .scope = function,
    });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = value }, semantic.reference_at(0).resolution);
}

test "a class scope is skipped unless it is the start scope" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const class = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .class, {});
    const method = try semantic.scope_open(.{ .node = 2, .parent = class }, .function, {});
    const member = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = class,
    });

    try test_refer(&semantic, .{ .offset = 3, .scope = class });
    try test_refer(&semantic, .{ .offset = 3, .scope = method });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = member }, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.unresolved, semantic.reference_at(1).resolution);
}

test "a redirected reference starts at the root scope" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const function = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .function, {});
    const outer = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });
    const inner = try test_declare(&semantic, &.{
        .from = 1,
        .kind = .local,
        .offset = 1,
        .scope = function,
    });

    try test_refer(&semantic, .{
        .extension = .{ .global = true },
        .offset = 3,
        .scope = function,
    });
    try test_refer(&semantic, .{ .offset = 3, .scope = function });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = outer }, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution{ .bound = inner }, semantic.reference_at(1).resolution);
}

test "a name chain stays within a namespace when the rules do not chain across" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const typed = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .type_alias,
        .offset = 0,
        .scope = 0,
    });
    const valued = try test_declare(&semantic, &.{
        .from = 1,
        .kind = .local,
        .offset = 1,
        .scope = 0,
    });
    const retyped = try test_declare(&semantic, &.{
        .from = 2,
        .kind = .class,
        .offset = 2,
        .scope = 0,
    });

    try std.testing.expectEqual(
        none,
        semantic.at(typed).name_previous,
    );
    try std.testing.expectEqual(
        none,
        semantic.at(valued).name_previous,
    );
    try std.testing.expectEqual(
        typed,
        semantic.at(retyped).name_previous,
    );
    try std.testing.expectEqual(
        valued,
        semantic.binding_newest_in(0, .value, &.{
            .name = "a",
            .source = sample,
        }).?,
    );
    try std.testing.expectEqual(
        retyped,
        semantic.binding_newest(0, &.{
            .name = "a",
            .source = sample,
        }).?,
    );
    try std.testing.expectEqual(
        null,
        semantic.binding_newest(0, &.{
            .name = "b",
            .source = sample,
        }),
    );
}

test "the iterators yield the bindings of a scope and the references of a binding" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    const block = try semantic.scope_open(.{ .node = 1, .parent = 0 }, .block, {});
    const first = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });
    const second = try test_declare(&semantic, &.{
        .from = 11,
        .kind = .local,
        .offset = 11,
        .scope = block,
    });
    const third = try test_declare(&semantic, &.{
        .from = 22,
        .kind = .local,
        .offset = 22,
        .scope = block,
    });

    try test_refer(&semantic, .{ .offset = 3, .scope = block });
    try test_refer(&semantic, .{ .offset = 13, .scope = block });
    try test_refer(&semantic, .{ .offset = 5, .scope = block });

    try semantic.fact_push(.{
        .binding = .of(first),
        .kind = .import_named,
        .local = .{ .offset = 0, .length = 1 },
        .remote = .{ .offset = 0, .length = 1 },
        .specifier = .{ .offset = 0, .length = 1 },
    });

    semantic.resolve(sample, &no_globals);

    var bindings = semantic.bindings_of(block);
    const bindings_first = bindings.next();
    const bindings_second = bindings.next();
    const bindings_third = bindings.next();

    try std.testing.expectEqual(second, bindings_first.?);
    try std.testing.expectEqual(third, bindings_second.?);
    try std.testing.expectEqual(null, bindings_third);

    var references = semantic.references_of(first);
    const references_first = references.next();
    const references_second = references.next();
    const references_third = references.next();

    try std.testing.expectEqual(3, references_first.?.name.offset);
    try std.testing.expectEqual(5, references_second.?.name.offset);
    try std.testing.expectEqual(null, references_third);
    try std.testing.expectEqual(2, semantic.at(first).reference_count);
    try std.testing.expectEqual(1, semantic.fact_slice().len);
    try std.testing.expect(!semantic.reference_row(0).is_store);
}

test "a full table truncates and keeps the rows pushed before it" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    for (0..test_limits.binding_count_max) |offset| {
        _ = try test_declare(&semantic, &.{
            .from = 0,
            .kind = .local,
            .offset = @intCast(offset),
            .scope = 0,
        });
    }

    try std.testing.expectError(
        error.Truncated,
        test_declare(&semantic, &.{
            .from = 0,
            .kind = .local,
            .offset = 9,
            .scope = 0,
        }),
    );
    try std.testing.expectEqual(test_limits.binding_count_max, semantic.count());

    for (0..test_limits.scope_count_max - 1) |_| _ = try semantic.scope_open(
        .{
            .node = 1,
            .parent = 0,
        },
        .block,
        {},
    );

    try std.testing.expectError(
        error.Truncated,
        semantic.scope_open(
            .{
                .node = 1,
                .parent = 0,
            },
            .block,
            {},
        ),
    );
    try std.testing.expectEqual(test_limits.scope_count_max, semantic.scope_count());

    for (0..test_limits.reference_count_max) |_| {
        try test_refer(&semantic, .{ .offset = 0, .scope = 0 });
    }

    try std.testing.expectError(
        error.Truncated,
        test_refer(&semantic, .{ .offset = 0, .scope = 0 }),
    );
    try std.testing.expectEqual(test_limits.reference_count_max, semantic.reference_count());
}

test "a cleared semantic is reused from empty" {
    var semantic: TestSemantic = undefined;

    try test_semantic(&semantic);
    defer semantic.deinit(std.testing.allocator);

    _ = try test_declare(&semantic, &.{ .from = 0, .kind = .local, .offset = 0, .scope = 0 });

    try test_refer(&semantic, .{ .offset = 3, .scope = 0 });
    semantic.resolve(sample, &no_globals);
    semantic.clear();

    try std.testing.expectEqual(0, semantic.count());
    try std.testing.expectEqual(0, semantic.scope_count());
    try std.testing.expectEqual(0, semantic.reference_count());
    try std.testing.expectEqual(0, semantic.extension.resolved);

    for (semantic.heads.const_slice()) |head| try std.testing.expectEqual(none, head);

    semantic.scope_root(.module, 0, {});

    const again = try test_declare(&semantic, &.{
        .from = 0,
        .kind = .local,
        .offset = 0,
        .scope = 0,
    });

    try test_refer(&semantic, .{ .offset = 3, .scope = 0 });
    semantic.resolve(sample, &no_globals);

    try std.testing.expectEqual(Resolution{ .bound = again }, semantic.reference_at(0).resolution);
    try std.testing.expectEqual(none, semantic.at(again).scope_previous);
}
