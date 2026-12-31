const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const FactKind = @import("../fact.zig").FactKind;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Pick = @import("../semantic.zig").Pick;
const Position = @import("../semantic.zig").Position;
const Random = @import("../../testing/random.zig");
const ScopeClass = @import("../semantic.zig").ScopeClass;
const SemanticType = @import("../semantic.zig").SemanticType;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const camel_of = @import("../category.zig").camel_of;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const lex = @import("lex.zig").lex;
const none = @import("../semantic.zig").none;
const prelude = @import("prelude.zig");
const raw_of = @import("../raw.zig").raw_of;
const scan = @import("../../text.zig").scan;
const stream = @import("../stream.zig");
const walk = @import("../tree.zig").walk;
const Tree = TreeType(Kind);
const Context = @import("../semantic.zig").Context;
const DeclaredNames = @import("declared.zig").Names;
const Declares = @import("declared.zig").Declares;
const Limits = @import("../semantic.zig").Limits;
const Lookup = @import("../semantic.zig").Lookup;
const Place = @import("declared.zig").Place;
const Origin = @import("prelude.zig").Origin;
const Prelude = @import("prelude.zig").Prelude;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
pub const Semantic = SemanticType(Rules);
const scope_depth_max = @import("../semantic.zig").scope_depth_max;

pub const OmittedPosition = enum {
    associated_item,
    attribute_path,
    macro_tokens,
    member_access,
    path_tail,
    pattern_field,
    shorthand_field,
    struct_literal_field,
};

const Rules = struct {
    pub const Absence = struct {
        dynamic: bool,
        open: bool,
        options: *const Options,
    };

    pub const BindingExtension = struct {
        exported: bool,
    };

    const Container = struct {
        node: u32,
        scope: u32,
    };

    pub const Extension = struct {
        containers: ArrayType(Container),
        exports_macros: bool,
        globs: ArrayType(Glob),
        imports: ArrayType(Import),
        imports_macros: bool,
        is_submodule: bool,
        mentions: ArrayType(Mention),
        names_files: bool,
        nests_modules: bool,

        pub fn init(
            extension: *Extension,
            gpa: std.mem.Allocator,
            limits: *const Limits,
        ) std.mem.Allocator.Error!void {
            assert(limits.fact_count_max > 0);
            assert(limits.scope_count_max > 0);

            extension.containers = try .init(gpa, limits.scope_count_max);
            errdefer extension.containers.deinit(gpa);

            extension.globs = try .init(gpa, limits.fact_count_max);
            errdefer extension.globs.deinit(gpa);

            extension.imports = try .init(gpa, limits.fact_count_max);
            errdefer extension.imports.deinit(gpa);

            extension.exports_macros = false;
            extension.imports_macros = false;
            extension.is_submodule = false;
            extension.mentions = try .init(gpa, limits.binding_count_max);
            extension.names_files = false;
            extension.nests_modules = false;
        }

        pub fn deinit(extension: *Extension, gpa: std.mem.Allocator) void {
            assert(extension.containers.capacity() > 0);
            assert(extension.globs.capacity() > 0);

            extension.mentions.deinit(gpa);
            extension.imports.deinit(gpa);
            extension.globs.deinit(gpa);
            extension.containers.deinit(gpa);
            extension.* = undefined;
        }

        pub fn clear(extension: *Extension) void {
            extension.containers.clear();
            extension.globs.clear();
            extension.imports.clear();
            extension.exports_macros = false;
            extension.imports_macros = false;
            extension.is_submodule = false;
            extension.mentions.clear();
            extension.names_files = false;
            extension.nests_modules = false;

            assert(extension.containers.empty());
            assert(extension.globs.empty());
            assert(extension.imports.empty());
        }

        pub fn container_of(extension: *const Extension, node: u32) ?u32 {
            assert(node < none);

            const held = extension.containers.const_slice();
            const first = std.sort.partitionPoint(Container, held, node, container_before);
            if (first == held.len) return null;
            if (held[first].node != node) return null;
            return held[first].scope;
        }

        fn globs_of(extension: *const Extension, scope: u32) []const Glob {
            assert(scope < none);

            const held = extension.globs.const_slice();
            const first = std.sort.partitionPoint(Glob, held, scope, glob_before);
            const count = std.sort.partitionPoint(Glob, held[first..], scope, glob_at_or_before);

            assert(first + count <= held.len);

            return held[first..][0..count];
        }

        fn globs_order(extension: *Extension) void {
            const held = extension.globs.slice();

            std.sort.pdq(Glob, held, {}, glob_precedes);

            if (held.len > 1) assert(held[0].scope <= held[held.len - 1].scope);
        }

        fn import_of(extension: *const Extension, binding: u32) ?*const Import {
            assert(binding < none);

            const held = extension.imports.const_slice();
            const first = std.sort.partitionPoint(Import, held, binding, import_before);
            if (first == held.len) return null;
            if (held[first].binding != binding) return null;
            return &held[first];
        }

        fn is_called(
            extension: *const Extension,
            options: struct { macro_hash: u32, scope: u32 },
        ) bool {
            assert(extension.mentions.count() <= extension.mentions.capacity());
            assert(options.scope < none);

            const named: Mention.Named = .called_in(.{
                .macro_hash = options.macro_hash,
                .scope = options.scope,
            });

            for (extension.mentions_of(named)) |*called| {
                if (called.macro_hash == options.macro_hash) return true;
            }

            return false;
        }

        fn macros_linked(extension: *const Extension, link: Link, first: u32) Linked {
            assert(extension.mentions.count() <= extension.mentions.capacity());
            assert(first ^ caller_hash != first);

            var linked: Linked = .{ .count = 1, .hashes = undefined, .is_cut = false };

            linked.hashes[0] = first;

            for (0..linked_max) |position| {
                if (position == linked.count) return linked;

                const named: Mention.Named = switch (link) {
                    .caller => .caller_of(linked.hashes[position]),
                    .forwarded => .forwarded_by(linked.hashes[position]),
                };

                for (extension.mentions_of(named)) |*mention| {
                    const seen = linked.hashes[0..linked.count];
                    if (std.mem.findScalar(u32, seen, mention.macro_hash) != null) continue;

                    if (linked.count == linked_max) {
                        linked.is_cut = true;

                        return linked;
                    }

                    linked.hashes[linked.count] = mention.macro_hash;
                    linked.count += 1;
                }
            }

            return linked;
        }

        fn mentions_of(extension: *const Extension, wanted: Mention.Named) []const Mention {
            assert(extension.mentions.count() <= extension.mentions.capacity());
            assert(wanted.scope <= none);

            const held = extension.mentions.const_slice();
            const range = std.sort.equalRange(Mention, held, wanted, Mention.Named.order_to);

            return held[range[0]..range[1]];
        }

        fn mentions_order(extension: *Extension) void {
            const held = extension.mentions.slice();

            std.sort.pdq(Mention, held, {}, Mention.precedes);

            if (held.len > 1) assert(held[0].scope <= held[held.len - 1].scope);
            if (!extension.mentions.full()) extension.mentions.dedup(SameMention);
        }

        fn container_before(node: u32, held: Container) bool {
            return held.node < node;
        }

        fn glob_at_or_before(scope: u32, held: Glob) bool {
            return held.scope <= scope;
        }

        fn glob_before(scope: u32, held: Glob) bool {
            return held.scope < scope;
        }

        fn glob_precedes(_: void, left: Glob, right: Glob) bool {
            if (left.scope == right.scope) return left.node < right.node;
            return left.scope < right.scope;
        }

        fn import_before(binding: u32, held: Import) bool {
            return held.binding < binding;
        }
    };

    const Exposure = struct { inside: bool, wanted: Namespace };

    const Glob = struct {
        exported: bool,
        node: u32,
        scope: u32,
        target: ?u32,
    };

    const Import = struct {
        binding: u32,
        type: ?u32,
        value: ?u32,
    };

    const Link = enum { caller, forwarded };

    const Linked = struct {
        count: u32,
        hashes: [linked_max]u32,
        is_cut: bool,
    };

    const Mention = struct {
        declares: Declares,
        macro_hash: u32,
        name_hash: u32,
        place: Place,
        scope: u32,

        const Named = struct {
            name_hash: u32,
            scope: u32,

            fn caller_of(macro_hash: u32) Named {
                assert(caller_hash != input_hash);
                assert(macro_hash ^ caller_hash != macro_hash);

                return .{ .name_hash = macro_hash ^ caller_hash, .scope = none };
            }

            fn called_in(options: struct { macro_hash: u32, scope: u32 }) Named {
                assert(options.macro_hash ^ called_hash != options.macro_hash);
                assert(options.scope < none);

                return .{ .name_hash = options.macro_hash ^ called_hash, .scope = options.scope };
            }

            fn forwarded_by(macro_hash: u32) Named {
                assert(forward_hash != input_hash);
                assert(macro_hash ^ forward_hash != macro_hash);

                return .{ .name_hash = macro_hash ^ forward_hash, .scope = none };
            }

            fn input_of(macro_hash: u32) Named {
                assert(called_hash != input_hash);
                assert(macro_hash ^ input_hash != macro_hash);

                return .{ .name_hash = macro_hash ^ input_hash, .scope = none };
            }

            fn order_to(named: Named, mention: Mention) std.math.Order {
                const scopes = std.math.order(named.scope, mention.scope);
                if (scopes != .eq) return scopes;
                return std.math.order(named.name_hash, mention.name_hash);
            }
        };

        fn of_link(named: Named, macro_hash: u32) Mention {
            assert(named.scope <= none);
            assert(named.name_hash != macro_hash);

            return .{
                .declares = .nothing,
                .macro_hash = macro_hash,
                .name_hash = named.name_hash,
                .place = .any,
                .scope = named.scope,
            };
        }

        fn opens(mention: *const Mention, wanted: Namespace) bool {
            assert(wanted != .label);
            assert(wanted != .lifetime);

            return switch (mention.declares) {
                .nothing => false,
                .type => wanted != .macro,
                .value => wanted == .value,
            };
        }

        fn precedes(_: void, left: Mention, right: Mention) bool {
            assert(left.place.after.is_token());
            assert(right.place.after.is_token());

            const named: Named = .{ .name_hash = left.name_hash, .scope = left.scope };
            const order = named.order_to(right);
            if (order != .eq) return order == .lt;
            return std.mem.order(u32, &left.spelled(), &right.spelled()) == .lt;
        }

        fn spelled(mention: *const Mention) [6]u32 {
            assert(mention.place.after.is_token());
            assert(mention.place.before.is_token());

            return .{
                mention.macro_hash,
                mention.place.label,
                @backingInt(mention.declares),
                @backingInt(mention.place.after),
                @backingInt(mention.place.before),
                mention.place.depth,
            };
        }
    };

    const SameMention = struct {
        pub fn same(pair: *const ArrayType(Mention).Pair) bool {
            assert(pair.first.scope <= none);
            assert(pair.second.scope <= none);

            return std.meta.eql(pair.first, pair.second);
        }
    };

    pub const Reach = struct {
        enclosed: bool = false,
        index: ?u32,
        open: bool,
    };

    const Sought = struct {
        from: u32,
        query: Lookup,
        wanted: Namespace,
    };

    pub const ScopeExtension = struct {
        expands: enum { any, mentioned, none } = .none,
        prelude: Prelude,
    };

    pub const BindingKind = enum {
        associated_const,
        associated_function,
        associated_type,
        @"const",
        const_parameter,
        @"enum",
        field,
        function,
        import,
        label,
        lifetime,
        local,
        macro,
        module,
        parameter,
        static,
        @"struct",
        trait,
        trait_alias,
        type_alias,
        type_parameter,
        @"union",
        variant,

        pub fn hoists(kind: BindingKind) bool {
            const result = kind != .local and kind != .macro;

            if (kind == .local) assert(!result);
            if (kind == .import) assert(result);

            return result;
        }

        pub fn namespace(kind: BindingKind) Namespace {
            const result: Namespace = switch (kind) {
                .label => .label,
                .lifetime => .lifetime,
                .macro => .macro,
                .associated_type,
                .@"enum",
                .module,
                .trait,
                .trait_alias,
                .type_alias,
                .type_parameter,
                => .type,
                .associated_const,
                .associated_function,
                .@"const",
                .const_parameter,
                .field,
                .function,
                .import,
                .local,
                .parameter,
                .static,
                .@"struct",
                .@"union",
                .variant,
                => .value,
            };

            if (kind == .module) assert(result == .type);
            if (kind == .@"struct") assert(result == .value);

            return result;
        }

        pub fn opens(kind: BindingKind, wanted: Namespace) bool {
            const result = switch (kind) {
                .import => wanted != .label and wanted != .lifetime,
                .@"struct", .@"union" => wanted == .type or wanted == .value,
                .associated_const, .associated_function, .associated_type => false,
                .@"const",
                .const_parameter,
                .@"enum",
                .field,
                .function,
                .label,
                .lifetime,
                .local,
                .macro,
                .module,
                .parameter,
                .static,
                .trait,
                .trait_alias,
                .type_alias,
                .type_parameter,
                .variant,
                => kind.namespace() == wanted,
            };

            if (kind == .associated_function) assert(!result);
            if (wanted == kind.namespace()) assert(result or kind.associated());

            return result;
        }

        fn travels(kind: BindingKind) bool {
            const result = switch (kind) {
                .@"const",
                .@"enum",
                .function,
                .import,
                .macro,
                .module,
                .static,
                .@"struct",
                .trait,
                .trait_alias,
                .type_alias,
                .@"union",
                .variant,
                => true,
                .associated_const,
                .associated_function,
                .associated_type,
                .const_parameter,
                .field,
                .label,
                .lifetime,
                .local,
                .parameter,
                .type_parameter,
                => false,
            };

            if (kind.associated()) assert(!result);
            if (kind == .local) assert(!result);

            return result;
        }

        fn associated(kind: BindingKind) bool {
            const result = switch (kind) {
                .associated_const, .associated_function, .associated_type => true,
                else => false,
            };

            if (result) assert(kind.hoists());
            if (kind == .local) assert(!result);

            return result;
        }
    };

    pub const Namespace = enum {
        label,
        lifetime,
        macro,
        type,
        value,
    };

    pub const Options = struct {
        globals: []const []const u8,
    };

    pub const ReferenceExtension = struct {
        declaration: ?u32 = null,
        generic: bool,
        imported: bool,
        qualified: bool,
    };

    pub const ScopeKind = enum {
        block,
        function,
        item,
        module,

        pub fn is_ordered(kind: ScopeKind) bool {
            const result = kind == .block or kind == .function;

            if (kind == .module) assert(!result);
            if (kind == .block) assert(result);

            return result;
        }
    };

    pub const pick: Pick = .newest;
    pub const scopes_in_walk_order: bool = true;
    pub const yielded: Namespace = .value;

    pub fn absent(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
        absence: *const Absence,
    ) Resolution {
        assert(reference.resolution == .unresolved);
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        const name = bare(reference.name.text(source));
        if (is_builtin(name, absence.options)) return .builtin;

        const held: ?Origin = switch (reference.namespace) {
            .label => null,
            .lifetime => prelude.lifetime_origin(name),
            .macro => prelude.macro_origin(name),
            .type => prelude.type_origin(name),
            .value => prelude.value_origin(name),
        };

        if (held) |origin| {
            if (semantic.scope_at(reference.scope).extension.prelude.holds(origin)) {
                const fixed = origin == .language or reference.namespace == .macro;
                const shadowed = absence.open and !fixed;
                return if (shadowed) .maybe else .builtin;
            }
        }

        switch (reference.namespace) {
            .label, .lifetime => return .unresolved,
            .macro => {
                if (semantic.extension.imports_macros) return .maybe;
            },
            .type, .value => {},
        }

        const rooted = reference.extension.imported or scan.word_in(&path_roots, name);
        const reachable = reference.extension.qualified and absence.open and !rooted;
        if (reachable) return .maybe;

        return fallback(reference, absence.dynamic);
    }

    pub fn after_resolve(
        semantic: *const Semantic,
        source: []const u8,
        options: *const Options,
    ) void {
        assert(semantic.scope_count() >= 1);
        assert(source.len <= std.math.maxInt(u32));
        assert(options.globals.len <= std.math.maxInt(u32));
    }

    pub fn bare(name: []const u8) []const u8 {
        assert(name.len <= std.math.maxInt(u32));

        const text = std.mem.cutPrefix(u8, name, "r#") orelse name;

        assert(text.len <= name.len);

        return text;
    }

    pub fn binds_in(kind: BindingKind, wanted: Namespace) bool {
        return kind.opens(wanted);
    }

    pub fn build(
        semantic: *Semantic,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        tree: *const Tree,
        universe: []const []const u8,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);
        assert(universe.len <= std.math.maxInt(u32));

        semantic.clear();
        semantic.scope_root(.module, 0, .{ .prelude = .std });

        var builder: Builder = .{
            .depth = 0,
            .outcome = .complete,
            .pending = @splat(none),
            .raw = raw,
            .semantic = semantic,
            .source = source,
            .stack = @splat(0),
            .tokens = tokens,
            .tree = tree,
        };

        builder.collect();
        semantic.extension.mentions_order();
        semantic.extension.is_submodule = builder.is_submodule();
        builder.globs_resolve();
        builder.imports_resolve();
        semantic.resolve(source, &.{ .globals = universe });

        assert(semantic.scope_count() >= 1);
        assert(semantic.scope_at(0).parent == none);

        return builder.outcome;
    }

    pub fn chains_with(pair: ChainPairType(BindingKind)) bool {
        assert(@backingInt(pair.previous) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(pair.kind) < @typeInfo(BindingKind).@"enum".field_names.len);

        return pair.previous.namespace() == pair.kind.namespace();
    }

    pub fn class_of(kind: BindingKind) BindingClass {
        const class: BindingClass = switch (kind) {
            .associated_const, .@"const", .static => .constant,
            .associated_function => .method,
            .associated_type,
            .const_parameter,
            .@"enum",
            .@"struct",
            .trait,
            .trait_alias,
            .type_alias,
            .type_parameter,
            .@"union",
            => .type,
            .field => .field,
            .function => .function,
            .import => .import,
            .label, .lifetime, .macro, .module => .other,
            .local => .local,
            .parameter => .parameter,
            .variant => .variant,
        };

        if (kind == .associated_function) assert(class == .method);
        if (kind == .module) assert(class == .other);

        return class;
    }

    pub fn crosses(scope: ScopeKind) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return scope == .module;
    }

    pub fn declaration_of(semantic: *const Semantic, binding: u32, wanted: Namespace) ?u32 {
        assert(binding < semantic.count());

        const held = semantic.extension.import_of(binding) orelse return null;

        assert(semantic.at(binding).kind == .import);

        return switch (wanted) {
            .label, .lifetime, .macro => null,
            .type => held.type,
            .value => held.value,
        };
    }

    pub fn fallback(reference: *const Reference, dynamic_seen: bool) Resolution {
        assert(reference.resolution == .unresolved);
        assert(reference.scope != none);

        if (reference.extension.qualified) return .external;
        if (dynamic_seen) return .maybe;
        return .unresolved;
    }

    pub fn glob_reach(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
        wanted: Namespace,
        scope: u32,
    ) Reach {
        assert(scope < semantic.scope_count());
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        return reach_of(semantic, scope, &.{
            .from = reference.scope,
            .query = .{ .name = reference.name.text(source), .source = source },
            .wanted = wanted,
        });
    }

    fn reach_of(semantic: *const Semantic, scope: u32, sought: *const Sought) Reach {
        assert(scope < semantic.scope_count());
        assert(sought.from < semantic.scope_count());

        switch (sought.wanted) {
            .label, .lifetime => return .{ .index = null, .open = false },
            .macro, .type, .value => {},
        }

        var queue: [glob_reach_max]u32 = undefined;
        var count: u32 = 1;
        var open = false;

        queue[0] = scope;

        for (0..glob_reach_max) |position| {
            if (position == count) return .{ .index = null, .open = open };

            const current = queue[position];
            const inside = encloses(semantic, .{ .inner = sought.from, .outer = current });

            if (position == 0) {
                const globs = semantic.extension.globs_of(current);
                const is_hidden = globs.len > 0 and declares(semantic, current, sought);
                if (is_hidden) return .{ .index = null, .open = true };
            } else {
                const found = exposed_in(semantic, current, &sought.query, .{
                    .inside = inside,
                    .wanted = sought.wanted,
                });

                if (found) |index| return .{ .enclosed = inside, .index = index, .open = open };

                if (expands_to(semantic, current, &sought.query)) {
                    open = true;
                    continue;
                }
            }

            for (semantic.extension.globs_of(current)) |glob| {
                const reached = inside or glob.exported;
                if (!reached) continue;

                const target = glob.target orelse {
                    open = true;
                    continue;
                };

                if (std.mem.findScalar(u32, queue[0..count], target) != null) continue;

                if (count == queue.len) {
                    open = true;
                    break;
                }

                queue[count] = target;
                count += 1;
            }
        }

        assert(count == queue.len);

        return .{ .index = null, .open = true };
    }

    fn declares(semantic: *const Semantic, scope: u32, sought: *const Sought) bool {
        assert(scope < semantic.scope_count());
        assert(sought.query.name.len > 0);

        const extension = &semantic.extension;
        const held = semantic.scope_at(scope);

        if (held.extension.expands != .mentioned) return false;
        if (extension.mentions.full()) return true;

        const name_hash = Semantic.hash_of(sought.query.name);

        for (extension.mentions_of(.{ .name_hash = name_hash, .scope = scope })) |*mention| {
            if (mention.opens(sought.wanted)) return true;
            if (declares_input(extension, mention, sought.wanted)) return true;
        }

        for (extension.mentions_of(.{ .name_hash = name_hash, .scope = none })) |*mention| {
            if (!mention.opens(sought.wanted)) continue;

            const reached = extension.macros_linked(.caller, mention.macro_hash);
            if (reached.is_cut) return true;

            for (reached.hashes[0..reached.count]) |macro_hash| {
                if (extension.is_called(.{ .macro_hash = macro_hash, .scope = scope })) return true;
            }
        }

        return false;
    }

    fn declares_input(
        extension: *const Extension,
        mention: *const Mention,
        wanted: Namespace,
    ) bool {
        assert(mention.scope < none);
        assert(extension.mentions.count() <= extension.mentions.capacity());

        const reached = extension.macros_linked(.forwarded, mention.macro_hash);
        if (reached.is_cut) return true;

        for (reached.hashes[0..reached.count], 0..) |macro_hash, position| {
            for (extension.mentions_of(.input_of(macro_hash))) |*declared| {
                if (declared.macro_hash != macro_hash) continue;
                if (!declared.opens(wanted)) continue;
                if (position > 0) return true;
                if (declared.place.admits(mention.place)) return true;
            }
        }

        return false;
    }

    fn encloses(semantic: *const Semantic, options: struct { inner: u32, outer: u32 }) bool {
        assert(options.outer < semantic.scope_count());
        assert(options.inner < semantic.scope_count());

        var current = options.inner;

        for (0..semantic.scope_count()) |_| {
            if (current == options.outer) return true;
            if (current == none) return false;
            if (current < options.outer) return false;

            current = semantic.scope_at(current).parent;
        }

        return false;
    }

    fn expands_to(semantic: *const Semantic, scope: u32, query: *const Lookup) bool {
        assert(scope < semantic.scope_count());
        assert(query.name.len > 0);

        const extension = &semantic.extension;

        switch (semantic.scope_at(scope).extension.expands) {
            .any => return true,
            .mentioned => {},
            .none => return false,
        }

        const is_unknown = extension.globs.empty() or extension.mentions.full();
        if (is_unknown) return true;

        const name_hash = Semantic.hash_of(query.name);

        for ([_]u32{ scope, none }) |held| {
            const mentions = extension.mentions_of(.{ .name_hash = name_hash, .scope = held });
            if (mentions.len > 0) return true;
        }

        return false;
    }

    fn exposed_in(
        semantic: *const Semantic,
        scope: u32,
        query: *const Lookup,
        exposure: Exposure,
    ) ?u32 {
        assert(scope < semantic.scope_count());
        assert(query.name.len > 0);

        var current = semantic.binding_newest(scope, query);

        for (0..semantic.count() + 1) |_| {
            const index = current orelse return null;
            const held = semantic.at(index);
            const shown = exposure.inside or held.kind == .variant or held.extension.exported;
            const variant = held.kind == .variant and exposure.wanted == .type;
            const opens = variant or held.kind.opens(exposure.wanted);
            const exposed = shown and opens and held.kind.travels() and held.from == 0;
            if (exposed) return index;

            current = semantic.binding_older(index, query);
        }

        return null;
    }

    fn named_in(semantic: *const Semantic, scope: u32, sought: *const Sought) ?u32 {
        assert(scope < semantic.scope_count());
        assert(sought.query.name.len > 0);

        return reach_in(semantic, scope, sought).index;
    }

    fn reach_in(semantic: *const Semantic, scope: u32, sought: *const Sought) Reach {
        assert(scope < semantic.scope_count());
        assert(sought.query.name.len > 0);

        if (exposed_in(semantic, scope, &sought.query, .{
            .inside = true,
            .wanted = sought.wanted,
        })) |index| return .{ .index = index, .open = false };

        if (expands_to(semantic, scope, &sought.query)) return .{ .index = null, .open = true };
        return reach_of(semantic, scope, sought);
    }

    pub fn hides(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
        wanted: Namespace,
        scope: u32,
    ) bool {
        assert(scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        const held = semantic.scope_at(scope);

        if (held.kind == .module) return false;
        if (held.extension.expands != .mentioned) return false;

        return switch (wanted) {
            .label, .lifetime => false,
            .macro, .type, .value => declares(semantic, scope, &.{
                .from = reference.scope,
                .query = .{ .name = reference.name.text(source), .source = source },
                .wanted = wanted,
            }),
        };
    }

    pub fn is_builtin(name: []const u8, options: *const Options) bool {
        assert(name.len > 0);
        assert(options.globals.len <= std.math.maxInt(u32));

        for (options.globals) |builtin| {
            if (std.mem.eql(u8, builtin, name)) return true;
        }

        return false;
    }

    pub fn lands(kind: BindingKind, scope: ScopeKind) bool {
        assert(@backingInt(kind) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return true;
    }

    pub fn namespace_of(kind: BindingKind) Namespace {
        return kind.namespace();
    }

    pub fn order_max(reference: *const Reference, position: Position) ?u32 {
        assert(reference.scope != none);
        assert(!position.redirected);

        return reference.name.offset;
    }

    pub fn order_min(held: *const Semantic.Binding) u32 {
        assert(held.scope != none);
        assert(held.name.end() >= held.name.offset);

        return held.from;
    }

    pub fn visible(
        binding: *const Semantic.Binding,
        reference: *const Reference,
        scope: ScopeKind,
        position: Position,
    ) bool {
        assert(reference.scope != none);
        assert(!position.redirected);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        if (binding.from > reference.name.offset) return false;
        if (!position.crossed_function) return true;
        return binding.kind == .macro and binding.from > 0;
    }

    pub fn retry_namespace(reference: *const Reference) ?Namespace {
        assert(reference.scope != none);

        if (!reference.extension.generic) return null;
        if (reference.extension.qualified) {
            if (!reference.extension.imported) return null;
        }

        if (reference.namespace == .macro) return null;
        if (reference.namespace == .value) return null;
        return .value;
    }

    pub fn scope_class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .block => .block,
            .function => .function,
            .item => .other,
            .module => .module,
        };

        if (kind == .module) assert(class == .module);
        if (kind == .item) assert(class == .other);

        return class;
    }

    pub fn skips(scope: ScopeKind, position: Position) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);
        assert(!position.redirected);

        return false;
    }

    pub fn start_scope(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
    ) u32 {
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        return reference.scope;
    }

    pub fn yields(binding: *const Semantic.Binding, scope: ScopeKind) bool {
        assert(binding.scope != none);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return scope == .block and binding.from <= binding.name.offset;
    }
};

const Builder = struct {
    depth: u32,
    outcome: Structure,
    pending: [scope_depth_max]u32,
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    stack: [scope_depth_max]u32,
    tokens: []const Token,
    tree: *const Tree,

    const AncestorKinds = struct {
        one: Kind,
        two: Kind,
    };

    const ChildQuery = struct {
        index: u32,
        node: u32,
    };

    const NodeParent = struct {
        node: u32,
        parent: u32,
    };

    const ReceiverSelf = struct {
        node: u32,
        span: Span,
        typed: bool,
    };

    const ScopePlacement = struct {
        node: u32,
        parent: u32,
    };

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.stack[0] = 0;
        builder.depth = 1;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.enter(node),
                .leave => |node| builder.leave(node),
            }
        }

        assert(steps.node == null);
        assert(builder.depth >= 1);
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        const scope = builder.stack[builder.depth - 1];

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn kind_of(builder: *const Builder, node: ?u32) Kind {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return .error_node;

        assert(held < builder.tree.count());

        const kind = builder.tree.kind_at(held);

        assert(kind.is_node());

        return kind;
    }

    fn children(builder: *const Builder, node: u32) Children {
        assert(node < builder.tree.count());

        const child_first = builder.tree.child_first_of(node);

        if (child_first) |held| assert(held > node);

        return .{ .node = child_first, .tree = builder.tree };
    }

    fn child_at(builder: *const Builder, query: ChildQuery) ?u32 {
        assert(query.node < builder.tree.count());
        assert(query.index < step_max);

        var iterator = builder.children(query.node);

        for (0..query.index) |_| {
            _ = iterator.next() orelse return null;
        }

        return iterator.next();
    }

    fn child_of(builder: *const Builder, node: ?u32, kind: Kind) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return null;
        var iterator = builder.children(held);

        assert(kind.is_node());

        for (0..builder.tree.count()) |_| {
            const child = iterator.next() orelse break;
            if (builder.kind_of(child) == kind) return child;
        }

        return null;
    }

    fn child_count(builder: *const Builder, node: u32) u32 {
        assert(node < none);

        var iterator = builder.children(node);
        var found: u32 = 0;

        for (0..builder.tree.count()) |_| {
            _ = iterator.next() orelse break;
            found += 1;
        }

        assert(iterator.node == null);
        assert(found < builder.tree.count());

        return found;
    }

    fn child_count_of(builder: *const Builder, node: u32, wanted: Kind) u32 {
        assert(node < none);
        assert(wanted.is_node());

        var iterator = builder.children(node);
        var found: u32 = 0;

        for (0..builder.tree.count()) |_| {
            const child = iterator.next() orelse break;

            if (builder.kind_of(child) == wanted) found += 1;
        }

        assert(iterator.node == null);
        assert(found < builder.tree.count());

        return found;
    }

    fn parent_of(builder: *const Builder, node: ?u32) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return null;

        assert(held < builder.tree.count());

        const parent = builder.tree.parent_of(held);

        if (parent) |above| assert(above < held);

        return parent;
    }

    fn ancestor_of(builder: *const Builder, node: ?u32, kinds: AncestorKinds) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        var held = node;

        assert(kinds.one.is_boundary());
        assert(kinds.two.is_boundary());

        for (0..step_max) |_| {
            const above = held orelse return null;
            const kind = builder.kind_of(above);
            if (kind == kinds.one) return above;
            if (kind == kinds.two) return above;

            held = builder.parent_of(builder.tree.rise_of(above).top);
        }

        return null;
    }

    fn span_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const span = builder.tree.at(node).span(Token, builder.tokens);

        assert(span.end() <= builder.source.len);

        return span;
    }

    fn end_of(builder: *const Builder, node: u32) u32 {
        assert(node < none);

        const span = builder.span_of(node);
        const end = span.end();

        assert(end >= span.offset);
        assert(end <= builder.source.len);

        return end;
    }

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);

        const text = name.text(builder.source);

        assert(text.len == name.length);

        return text;
    }

    fn holds(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(node < none);
        assert(kind.is_token());

        const held = builder.tree.at(node);

        assert(held.token_start <= held.token_end);
        assert(held.token_end <= builder.raw.len);

        for (builder.raw[held.token_start..held.token_end]) |raw| {
            if (raw == kind) return true;
        }

        return false;
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        builder.before(node, kind);

        if (scope_kind_of(kind)) |held| {
            if (builder.written_of(node, kind)) |written| {
                builder.push(written);
                builder.contain(.{ .node = node, .scope = written });
            } else {
                builder.open(node, held);
            }
        }

        builder.after(node, kind);

        assert(builder.depth > 0);
    }

    fn written_of(builder: *Builder, node: u32, kind: Kind) ?u32 {
        assert(builder.depth > 0);
        assert(node < builder.tree.count());

        if (kind != .block) return null;

        const parent = builder.parent_of(node) orelse return null;
        if (!guards(builder.kind_of(parent))) return null;

        const body = builder.child_of(parent, .block) orelse return null;
        if (body != node) return null;

        const held = builder.pending[builder.depth - 1];

        builder.pending[builder.depth - 1] = none;

        if (held == none) return null;
        assert(held < std.math.maxInt(u32));

        return held;
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(builder.depth > 0);
        assert(node < none);

        if (scope_kind_of(builder.kind_of(node)) == null) return;

        if (builder.depth > 1) builder.depth -= 1;

        assert(builder.depth >= 1);
    }

    fn open(builder: *Builder, node: u32, kind: Rules.ScopeKind) void {
        assert(node < none);

        assert(scope_kind_of(builder.kind_of(node)) == kind);

        const parent = builder.scope_around(node);
        const index = builder.scope_under(.{ .parent = parent, .node = node }, kind) orelse return;

        builder.push(index);
        builder.contain(.{ .node = node, .scope = index });

        assert(index > parent);
        assert(builder.semantic.scope_at(index).node == node);
    }

    fn contain(builder: *Builder, options: struct { node: u32, scope: u32 }) void {
        assert(options.node < builder.tree.count());
        assert(options.scope < builder.semantic.scope_count());

        if (builder.kind_of(options.node) == .item_mod) {
            const held = builder.tree.at(options.node);
            if (held.token_end == held.token_start) return;

            if (builder.raw[held.token_end - 1] == .semicolon) {
                builder.semantic.extension.names_files = true;

                return;
            }

            builder.semantic.extension.nests_modules = true;
        }

        const containers = &builder.semantic.extension.containers;

        assert(!containers.full());
        if (!containers.empty()) assert(containers.get(containers.count() - 1).node < options.node);

        containers.push(.{ .node = options.node, .scope = options.scope });
    }

    fn scope_around(builder: *const Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        const current = builder.scope_current();
        const above = builder.parent_of(node) orelse return current;
        const branch = if (builder.kind_of(above) == .expr_block) above else node;
        const parent = builder.parent_of(branch) orelse return current;
        if (builder.kind_of(parent) != .expr_if) return current;

        const consequent = builder.child_of(parent, .block) orelse return current;
        if (branch <= consequent) return current;

        const held = builder.semantic.scope_at(current);
        if (held.node != parent) return current;

        assert(held.parent < current);

        return held.parent;
    }

    fn scope_under(builder: *Builder, placement: ScopePlacement, kind: Rules.ScopeKind) ?u32 {
        assert(placement.node < none);

        if (kind == .module) assert(builder.kind_of(placement.node) == .item_mod);

        const semantic = builder.semantic;
        const index = semantic.scope_count();

        assert(placement.parent < index);

        const opened = semantic.scope_open(
            .{
                .node = placement.node,
                .parent = placement.parent,
            },
            kind,
            .{ .prelude = semantic.scope_at(placement.parent).extension.prelude },
        ) catch |err| {
            switch (err) {
                error.Truncated => {
                    if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

                    return null;
                },
            }
        };

        assert(opened == index);
        assert(semantic.scope_count() == index + 1);

        return opened;
    }

    fn push(builder: *Builder, index: u32) void {
        assert(index < builder.semantic.scope_count());

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.stack[builder.depth] = index;
        builder.pending[builder.depth] = none;
        builder.depth += 1;

        assert(builder.scope_current() == index);
    }

    fn before(builder: *Builder, node: u32, kind: Kind) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);
        assert(kind.is_node());

        switch (kind) {
            .attribute => builder.attribute(node),
            .item_extern_crate => builder.extern_crate(node),
            .item_macro => builder.macro_rules(node),
            .label => builder.tick(node, .label),
            .lifetime_param => builder.tick(node, .lifetime),
            .pat_ident => builder.pattern(node),
            .receiver => builder.receiver(node),
            .stmt_macro => builder.macro_statement(node),
            .use_glob => builder.glob(node),
            .use_name, .use_rename => builder.import(node, kind),
            else => if (item_kind_of(kind)) |held| builder.item(node, held),
        }
    }

    fn attribute(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .attribute);

        const parent = builder.parent_of(node) orelse return;
        const path = builder.child_of(node, .path) orelse return;
        if (builder.child_count_of(path, .path_segment) != 1) return;

        const name = builder.text_of(builder.span_of(path));
        const semantic = builder.semantic;

        switch (builder.kind_of(parent)) {
            .file, .item_mod => {
                const held = &semantic.scopes.slice()[builder.scope_current()].extension;

                if (std.mem.eql(u8, name, "no_implicit_prelude")) held.prelude = .none;

                if (parent == 0) {
                    if (std.mem.eql(u8, name, "no_core")) held.prelude = .none;

                    if (std.mem.eql(u8, name, "no_std")) {
                        if (held.prelude == .std) held.prelude = .core;
                    }
                }
            },
            .item_extern_crate => {},
            .item_macro => {
                const exports = scan.word_in(&.{ "cfg_attr", "macro_export" }, name);
                if (exports) semantic.extension.exports_macros = true;

                return;
            },
            else => return,
        }

        if (std.mem.eql(u8, name, "macro_use")) semantic.extension.imports_macros = true;
    }

    fn after(builder: *Builder, node: u32, kind: Kind) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);
        assert(kind.is_node());

        switch (kind) {
            .expr_for_loop, .expr_if, .expr_while => builder.guarded(node),
            .ident => builder.ident_reference(node),
            .lifetime => builder.lifetime_reference(node),
            else => {},
        }
    }

    fn guarded(builder: *Builder, node: u32) void {
        assert(guards(builder.kind_of(node)));

        const body = builder.child_of(node, .block) orelse return;
        const parent = builder.scope_current();
        const index = builder.scope_under(
            .{ .parent = parent, .node = body },
            .block,
        ) orelse return;

        builder.pending[builder.depth - 1] = index;

        assert(index > parent);
    }

    fn item(builder: *Builder, node: u32, kind: Rules.BindingKind) void {
        assert(kind != .import);
        assert(kind != .local);
        assert(node < none);

        const held = builder.named_by(node) orelse return;

        _ = builder.record(kind, builder.span_of(held), held);
    }

    fn named_by(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const signature = builder.child_of(node, .signature);
        const held = builder.child_of(signature orelse node, .ident);

        if (held) |name| assert(name > node);

        return held;
    }

    fn macro_rules(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .item_macro);

        const scope = builder.scope_current();
        const macro = builder.child_of(node, .macro);

        const held = builder.child_of(macro, .ident) orelse {
            const extension = &builder.semantic.scopes.slice()[scope].extension;

            if (builder.includes(macro)) extension.expands = .any;
            if (extension.expands == .none) extension.expands = .mentioned;

            builder.mention(.{ .node = node, .scope = scope });

            return;
        };
        const from = if (builder.holds(node, .macro_keyword)) 0 else builder.end_of(node);

        builder.mention(.{ .node = node, .scope = none });

        _ = builder.record_within(scope, &.{
            .from = from,
            .kind = .macro,
            .name = builder.span_of(held),
            .node = held,
        });
    }

    fn macro_statement(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .stmt_macro);

        const extension = &builder.semantic.extension;
        if (extension.mentions.empty()) return;

        const macro = builder.macro_named(node) orelse return;
        if (!builder.is_macro_visible(macro)) return;

        const scope = builder.scope_current();

        builder.mention(.{ .node = node, .scope = scope });

        const held = &builder.semantic.scopes.slice()[scope].extension;

        if (held.expands == .none) held.expands = .mentioned;
    }

    fn is_macro_visible(builder: *const Builder, name: []const u8) bool {
        assert(name.len > 0);
        assert(builder.depth > 0);

        const semantic = builder.semantic;
        const query: Lookup = .{ .name = name, .source = builder.source };
        var scope = builder.scope_current();

        for (0..semantic.scope_count()) |_| {
            var current = semantic.binding_newest(scope, &query);

            for (0..semantic.count() + 1) |_| {
                const index = current orelse break;
                if (semantic.at(index).kind == .macro) return true;

                current = semantic.binding_older(index, &query);
            }

            scope = semantic.scope_at(scope).parent;
            if (scope == none) return false;
        }

        return false;
    }

    fn includes(builder: *const Builder, macro: ?u32) bool {
        if (macro) |held| assert(builder.kind_of(held) == .macro);

        const path = builder.child_of(macro, .path) orelse return false;
        const count = builder.child_count(path);
        if (count == 0) return false;

        const last = builder.child_at(.{ .node = path, .index = count - 1 }) orelse return false;
        return std.mem.eql(u8, builder.text_of(builder.span_of(last)), "include");
    }

    fn mention(builder: *Builder, options: struct { node: u32, scope: u32 }) void {
        assert(options.node > 0);
        assert(options.scope == none or options.scope < builder.semantic.scope_count());

        const held = builder.tree.at(options.node);
        const macro = builder.macro_named(options.node) orelse return;
        const macro_hash = Semantic.hash_of(macro);
        const mentions = &builder.semantic.extension.mentions;
        const raw = builder.raw[held.token_start..held.token_end];
        const tokens = builder.tokens[held.token_start..held.token_end];
        var names: DeclaredNames = if (options.scope == none)
            .of_definition(tokens, raw, &.{ .name = macro, .source = builder.source })
        else
            .of_call(builder.source, tokens, raw);

        if (mentions.full()) return;

        if (options.scope == none) {
            builder.forwards_push(&.{ .name = macro, .raw = raw, .tokens = tokens });
        } else {
            const called: Rules.Mention.Named = .called_in(.{
                .macro_hash = macro_hash,
                .scope = options.scope,
            });

            mentions.push(.of_link(called, macro_hash));
        }

        for (0..mentions.capacity()) |_| {
            const name = names.next() orelse return;
            if (mentions.full()) return;

            const text = tokens[name.position].text(builder.source);
            const input: Rules.Mention.Named = .input_of(macro_hash);

            mentions.push(.{
                .declares = name.declares,
                .macro_hash = macro_hash,
                .name_hash = if (name.is_input) input.name_hash else Semantic.hash_of(text),
                .place = name.place,
                .scope = options.scope,
            });
        }
    }

    fn forwards_push(
        builder: *Builder,
        definition: *const struct { name: []const u8, raw: []const Kind, tokens: []const Token },
    ) void {
        assert(definition.name.len > 0);
        assert(definition.raw.len == definition.tokens.len);

        const macro_hash = Semantic.hash_of(definition.name);
        const mentions = &builder.semantic.extension.mentions;

        for (definition.raw[1..], definition.tokens[0 .. definition.tokens.len - 1]) |kind, token| {
            if (kind != .bang) continue;
            if (token.kind != .identifier) continue;

            const text = token.text(builder.source);
            if (std.mem.eql(u8, text, "macro_rules")) continue;

            const called_macro = Semantic.hash_of(text);
            if (called_macro == macro_hash) continue;
            if (mentions.full()) return;

            mentions.push(.of_link(.forwarded_by(macro_hash), called_macro));
            if (mentions.full()) return;

            mentions.push(.of_link(.caller_of(called_macro), macro_hash));
        }
    }

    fn macro_named(builder: *const Builder, node: u32) ?[]const u8 {
        assert(node > 0);
        assert(node < builder.tree.count());

        const macro = builder.child_of(node, .macro) orelse return null;
        if (builder.child_of(macro, .ident)) |held| return builder.text_of(builder.span_of(held));

        const path = builder.child_of(macro, .path) orelse return null;
        const count = builder.child_count(path);
        if (count == 0) return null;

        const last = builder.child_at(.{ .node = path, .index = count - 1 }) orelse return null;
        return builder.text_of(builder.span_of(last));
    }

    fn extern_crate(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .item_extern_crate);

        const held = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.kind_of(held) != .ident) return;

        const renamed = builder.child_at(.{ .node = node, .index = 1 }) orelse held;
        const local = if (builder.kind_of(renamed) == .ident) renamed else held;
        const name = builder.span_of(local);
        const binding = builder.record(.import, name, held);
        const specifier = builder.span_of(held);

        builder.fact_push(&.{
            .binding = .of(binding),
            .kind = .import_named,
            .local = name,
            .remote = specifier,
            .specifier = specifier,
        });
    }

    fn import(builder: *Builder, node: u32, kind: Kind) void {
        assert(kind == .use_name or kind == .use_rename);
        assert(node < none);

        const first = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.kind_of(first) != .ident) return;

        if (std.mem.eql(u8, builder.text_of(builder.span_of(first)), "self")) {
            return builder.import_self(kind, .{ .first = first, .node = node });
        }

        const held = switch (kind) {
            .use_rename => builder.child_at(.{ .node = node, .index = 1 }) orelse return,
            else => first,
        };

        if (builder.kind_of(held) != .ident) return;

        const name = builder.span_of(held);
        const binding = builder.record(.import, name, held);

        builder.fact_push(&.{
            .binding = .of(binding),
            .kind = builder.import_kind(node),
            .local = name,
            .remote = builder.span_of(first),
            .specifier = builder.prefix_of(node),
        });
    }

    fn import_self(builder: *Builder, kind: Kind, options: struct { first: u32, node: u32 }) void {
        assert(options.node < builder.tree.count());
        assert(kind == .use_name or kind == .use_rename);
        assert(options.first < builder.tree.count());

        const parent_path = builder.enclosing_use_path(options.node);
        const remote_node = if (parent_path) |path_node|
            builder.child_of(path_node, .ident) orelse return
        else if (kind == .use_rename)
            options.first
        else
            return;

        const local_node = switch (kind) {
            .use_rename => builder.child_at(.{ .node = options.node, .index = 1 }) orelse return,
            else => remote_node,
        };

        if (builder.kind_of(local_node) != .ident) return;

        const local = builder.span_of(local_node);
        const binding = builder.record(.import, local, local_node);
        const specifier = if (parent_path) |path_node|
            builder.prefix_of(path_node)
        else
            Span.empty;

        builder.fact_push(&.{
            .binding = .of(binding),
            .kind = builder.import_kind(options.node),
            .local = local,
            .remote = builder.span_of(remote_node),
            .specifier = specifier,
        });
    }

    fn enclosing_use_path(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        var held = builder.parent_of(node);

        for (0..step_max) |_| {
            const above = held orelse return null;

            switch (builder.kind_of(above)) {
                .use_path => return above,
                .use_group => held = builder.parent_of(above),
                else => return null,
            }
        }

        return null;
    }

    fn glob(builder: *Builder, node: u32) void {
        const scope = builder.scope_current();

        assert(builder.kind_of(node) == .use_glob);

        builder.semantic.scope_mark_dynamic(scope);

        const globs = &builder.semantic.extension.globs;

        if (!globs.full()) {
            globs.push(.{
                .exported = builder.is_exported(node),
                .node = node,
                .scope = scope,
                .target = null,
            });
        }

        builder.fact_push(&.{
            .binding = .none,
            .kind = .import_namespace,
            .local = Span.empty,
            .remote = Span.empty,
            .specifier = builder.prefix_of(node),
        });

        assert(builder.semantic.scope_at(scope).dynamic);
    }

    fn globs_resolve(builder: *Builder) void {
        const extension = &builder.semantic.extension;

        assert(builder.semantic.scope_count() > 0);
        assert(extension.globs.count() <= extension.globs.capacity());

        for (extension.globs.slice()) |*held| held.target = builder.glob_target(held);

        extension.globs_order();
    }

    fn import_target(builder: *const Builder, binding: u32, wanted: Rules.Namespace) ?u32 {
        const semantic = builder.semantic;

        assert(binding < semantic.count());
        assert(semantic.at(binding).kind == .import);

        var route: Route = .{};
        var place = builder.route_follow(&route, binding) orelse return null;

        for (0..route_step_max) |_| {
            const node = route.pop() orelse return null;

            if (route.count > 0) {
                place = builder.route_step(&route, place, node) orelse return null;
                continue;
            }

            const index = builder.route_item(place, &.{
                .from = semantic.at(binding).scope,
                .query = .{
                    .name = builder.text_of(builder.span_of(node)),
                    .source = builder.source,
                },
                .wanted = wanted,
            }) orelse return null;

            assert(index < semantic.count());

            if (semantic.at(index).kind != .import) return index;

            place = builder.route_follow(&route, index) orelse return null;
        }

        return null;
    }

    fn imports_resolve(builder: *Builder) void {
        const semantic = builder.semantic;
        const imports = &semantic.extension.imports;

        assert(imports.empty());
        assert(semantic.scope_count() > 0);

        for (0..semantic.count()) |position| {
            const index: u32 = @intCast(position);
            if (semantic.at(index).kind != .import) continue;
            if (imports.full()) break;

            const held: Rules.Import = .{
                .binding = index,
                .type = builder.import_target(index, .type),
                .value = builder.import_target(index, .value),
            };
            const target = held.type orelse held.value;
            if (target == null) continue;

            imports.push(held);
        }

        assert(imports.count() <= semantic.count());
    }

    fn route_item(
        builder: *const Builder,
        place: Route.Place,
        sought: *const Rules.Sought,
    ) ?u32 {
        const semantic = builder.semantic;

        const first = switch (place) {
            .inside, .lexical, .rising => |scope| scope,
        };

        assert(first < semantic.scope_count());
        assert(sought.query.name.len > 0);

        const last = if (place == .lexical) builder.module_of(first) else first;
        var current = first;

        for (0..semantic.scope_count()) |_| {
            if (Rules.named_in(semantic, current, sought)) |index| return index;
            if (current == last) return null;

            current = semantic.scope_at(current).parent;
        }

        return null;
    }

    fn glob_target(builder: *const Builder, held: *const Rules.Glob) ?u32 {
        const semantic = builder.semantic;

        assert(held.scope < semantic.scope_count());
        assert(builder.kind_of(held.node) == .use_glob);

        var route: Route = .{};
        const holder = builder.parent_of(held.node) orelse return null;
        if (!builder.route_push(&route, holder)) return null;

        var place: Route.Place = .{ .lexical = held.scope };

        for (0..route_step_max) |_| {
            const node = route.pop() orelse return switch (place) {
                .lexical => null,
                .inside, .rising => |scope| scope,
            };

            place = builder.route_step(&route, place, node) orelse return null;
        }

        return null;
    }

    fn route_push(builder: *const Builder, route: *Route, node: u32) bool {
        assert(node < builder.tree.count());
        assert(route.count <= route_max);

        var current = node;

        for (0..step_max) |_| {
            switch (builder.kind_of(current)) {
                .use_group => {},
                .use_path => {
                    const named = builder.child_of(current, .ident) orelse return false;
                    if (!route.push(named)) return false;
                },
                else => return false,
            }

            const above = builder.parent_of(current) orelse return false;

            if (builder.kind_of(above) == .item_use) {
                const first = builder.tree.at(current).token_start;

                assert(first > 0);

                return builder.raw[first - 1] != .colon_colon;
            }

            current = above;
        }

        return false;
    }

    fn route_step(
        builder: *const Builder,
        route: *Route,
        place: Route.Place,
        node: u32,
    ) ?Route.Place {
        assert(builder.kind_of(node) == .ident);
        assert(node < builder.tree.count());

        const name = builder.text_of(builder.span_of(node));
        const semantic = builder.semantic;

        assert(name.len > 0);

        const rises = std.mem.eql(u8, name, "super");

        const lexical = switch (place) {
            .inside => |scope| {
                const index = builder.route_binding(scope, name) orelse return null;
                return builder.route_follow(route, index);
            },
            .lexical => |scope| scope,
            .rising => |scope| {
                if (rises) return builder.module_above(scope);

                const index = builder.route_binding(scope, name) orelse return null;
                return builder.route_follow(route, index);
            },
        };

        if (rises) return builder.module_above(lexical);

        if (std.mem.eql(u8, name, "crate")) {
            if (semantic.extension.is_submodule) {
                const next = route.next() orelse return null;
                const text = builder.text_of(builder.span_of(next));

                if (!crate_holds(semantic, &.{ .name = text, .source = builder.source })) {
                    return null;
                }
            }

            return .{ .inside = 0 };
        }

        const module = builder.module_of(lexical);
        if (std.mem.eql(u8, name, "self")) return .{ .rising = module };

        var current = lexical;

        for (0..semantic.scope_count()) |_| {
            if (builder.route_binding(current, name)) |index| {
                return builder.route_follow(route, index);
            }

            if (current == module) return null;

            current = semantic.scope_at(current).parent;
        }

        return null;
    }

    fn route_binding(builder: *const Builder, scope: u32, name: []const u8) ?u32 {
        const semantic = builder.semantic;

        assert(scope < semantic.scope_count());
        assert(name.len > 0);

        const query: Lookup = .{ .name = name, .source = builder.source };
        var current = semantic.binding_newest(scope, &query);

        for (0..semantic.count() + 1) |_| {
            const index = current orelse return null;

            switch (semantic.at(index).kind) {
                .@"enum", .import, .module => return index,
                else => current = semantic.binding_older(index, &query),
            }
        }

        return null;
    }

    fn route_follow(builder: *const Builder, route: *Route, index: u32) ?Route.Place {
        const semantic = builder.semantic;

        assert(index < semantic.count());

        const held = semantic.at(index);
        const parent = builder.parent_of(held.node) orelse return null;

        assert(parent < held.node);

        if (held.kind != .import) {
            return .{ .inside = semantic.extension.container_of(parent) orelse return null };
        }

        switch (builder.kind_of(parent)) {
            .item_extern_crate => {
                const crate = builder.child_of(parent, .ident) orelse return null;
                const itself = std.mem.eql(u8, builder.text_of(builder.span_of(crate)), "self");
                return if (itself) .{ .inside = 0 } else null;
            },
            .use_name, .use_rename => {
                const first = builder.child_of(parent, .ident) orelse return null;
                const itself = std.mem.eql(u8, builder.text_of(builder.span_of(first)), "self");

                if (!itself) {
                    if (!route.push(first)) return null;
                }

                const above = builder.parent_of(parent) orelse return null;

                if (builder.kind_of(above) != .item_use) {
                    if (!builder.route_push(route, above)) return null;

                    return .{ .lexical = held.scope };
                }

                if (itself) return null;

                const token_previous = builder.tree.at(parent).token_start - 1;
                if (builder.raw[token_previous] == .colon_colon) return null;
            },
            .use_path => if (!builder.route_push(route, parent)) return null,
            else => return null,
        }

        return .{ .lexical = held.scope };
    }

    fn module_above(builder: *const Builder, scope: u32) ?Route.Place {
        const semantic = builder.semantic;

        assert(scope < semantic.scope_count());

        const parent = semantic.scope_at(builder.module_of(scope)).parent;
        if (parent == none) return null;
        return .{ .rising = builder.module_of(parent) };
    }

    fn is_submodule(builder: *const Builder) bool {
        assert(builder.semantic.scope_count() > 0);

        if (builder.tree.count() == 0) return false;

        const has_prelude = builder.is_prelude_open();
        var items = builder.children(0);
        var found = false;

        for (0..builder.tree.count()) |_| {
            const held = items.next() orelse break;
            if (builder.kind_of(held) != .item_use) continue;
            if (builder.child_of(held, .attribute) != null) continue;

            const path = builder.child_of(held, .use_path) orelse continue;
            const root = builder.child_of(path, .ident) orelse continue;
            const name = builder.text_of(builder.span_of(root));
            if (std.mem.eql(u8, name, "super")) return true;
            if (!std.mem.eql(u8, name, "crate")) continue;

            found = found or builder.leaves_the_root(path, has_prelude);
        }

        return found and !builder.is_root_open();
    }

    fn is_from_crate(builder: *const Builder, index: u32) bool {
        assert(index < builder.semantic.count());

        if (builder.semantic.at(index).kind != .import) return false;

        var route: Route = .{};
        if (builder.route_follow(&route, index) == null) return false;

        const first = route.next() orelse return false;
        return std.mem.eql(u8, builder.text_of(builder.span_of(first)), "crate");
    }

    fn is_prelude_open(builder: *const Builder) bool {
        assert(builder.tree.count() > 0);
        assert(builder.semantic.scope_count() > 0);

        for (builder.semantic.extension.globs.const_slice()) |*held| {
            if (held.scope != 0) continue;

            var route: Route = .{};
            const holder = builder.parent_of(held.node) orelse continue;
            if (!builder.route_push(&route, holder)) continue;
            if (builder.is_prelude_route(&route)) return true;
        }

        return false;
    }

    fn is_prelude_route(builder: *const Builder, route: *const Route) bool {
        assert(builder.tree.count() > 0);

        var held = route.*;
        const first = held.pop() orelse return false;
        const next = held.pop() orelse return false;

        const is_library = scan.word_in(
            &.{ "alloc", "core", "std" },
            builder.text_of(builder.span_of(first)),
        );

        return is_library and
            std.mem.eql(u8, builder.text_of(builder.span_of(next)), "prelude");
    }

    fn is_root_bound(builder: *const Builder, node: u32) bool {
        assert(builder.kind_of(node) == .ident);
        assert(builder.semantic.scope_count() > 0);

        const semantic = builder.semantic;

        const query: Lookup = .{
            .name = builder.text_of(builder.span_of(node)),
            .source = builder.source,
        };

        if (std.mem.eql(u8, query.name, "self")) return true;

        var current = semantic.binding_newest(0, &query);

        for (0..semantic.count() + 1) |_| {
            const index = current orelse break;
            if (!builder.is_from_crate(index)) return true;

            current = semantic.binding_older(index, &query);
        }

        return semantic.scope_at(0).extension.expands != .none;
    }

    fn is_root_open(builder: *const Builder) bool {
        assert(builder.tree.count() > 0);
        assert(builder.semantic.scope_count() > 0);

        for (builder.semantic.extension.globs.const_slice()) |*held| {
            if (held.scope != 0) continue;

            var route: Route = .{};
            const holder = builder.parent_of(held.node) orelse continue;
            if (!builder.route_push(&route, holder)) continue;
            if (builder.is_prelude_route(&route)) continue;

            const first = route.pop() orelse continue;
            const name = builder.text_of(builder.span_of(first));
            if (!scan.word_in(&.{ "crate", "self" }, name)) return true;

            const next = route.pop() orelse continue;
            if (builder.is_root_bound(next)) return true;
        }

        return false;
    }

    fn leaves_the_root(builder: *const Builder, path: u32, has_prelude: bool) bool {
        assert(builder.kind_of(path) == .use_path);
        assert(path < builder.tree.count());

        const holder = builder.child_of(path, .use_group) orelse path;
        var held = builder.children(holder);

        for (0..builder.tree.count()) |_| {
            const node = held.next() orelse return false;

            switch (builder.kind_of(node)) {
                .use_glob => return true,
                .use_name, .use_path, .use_rename => {},
                else => continue,
            }

            const name = builder.child_of(node, .ident) orelse continue;
            const text = builder.text_of(builder.span_of(name));
            const is_supplied = has_prelude and is_in_prelude(text);
            if (is_supplied) continue;
            const renamed = builder.kind_of(node) == .use_rename;
            const is_macro = renamed and builder.semantic.extension.exports_macros;
            if (is_macro) continue;
            if (!builder.is_root_bound(name)) return true;
            if (builder.kind_of(node) != .use_name) continue;
            if (!std.mem.eql(u8, text, "self")) return true;
        }

        return false;
    }

    fn module_of(builder: *const Builder, scope: u32) u32 {
        const semantic = builder.semantic;

        assert(scope < semantic.scope_count());

        var current = scope;

        for (0..semantic.scope_count()) |_| {
            const held = semantic.scope_at(current);
            if (held.kind == .module) break;

            assert(held.parent < current);

            current = held.parent;
        }

        assert(semantic.scope_at(current).kind == .module);

        return current;
    }

    fn is_exported(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const start = builder.tree.at(node).token_start;
        var current = builder.parent_of(node) orelse return false;

        for (0..step_max) |_| {
            switch (builder.kind_of(current)) {
                .macro, .signature, .use_group, .use_name, .use_path, .use_rename => {},
                else => break,
            }

            current = builder.parent_of(current) orelse return false;
        }

        const first = builder.tree.at(current).token_start;

        assert(first <= start);

        for (builder.raw[first..start]) |kind| {
            switch (kind) {
                .pub_keyword => return true,
                .use_keyword => return false,
                else => {},
            }
        }

        return false;
    }

    fn import_kind(builder: *const Builder, node: u32) FactKind {
        assert(node < none);

        const held = builder.ancestor_of(
            builder.parent_of(node),
            .{ .one = .item_use, .two = .item_use },
        );
        const item_use = held orelse return .import_named;

        assert(item_use < node);
        assert(builder.kind_of(item_use) == .item_use);

        if (builder.holds(item_use, .pub_keyword)) return .reexport;
        return .import_named;
    }

    fn prefix_of(builder: *const Builder, node: u32) Span {
        assert(node < none);

        var held = builder.parent_of(node);
        var first: ?u32 = null;
        var last: ?u32 = null;

        for (0..step_max) |_| {
            const above = held orelse break;

            switch (builder.kind_of(above)) {
                .use_path => {
                    const named = builder.child_of(above, .ident) orelse break;

                    if (last == null) last = named;

                    first = named;
                },
                .use_group => if (last != null) break,
                else => break,
            }

            held = builder.parent_of(above);
        }

        const outer = first orelse return Span.empty;
        const inner = last orelse return Span.empty;

        assert(outer <= inner);

        return Span.between(.{
            .start = builder.span_of(outer).offset,
            .stop = builder.end_of(inner),
        });
    }

    fn tick(builder: *Builder, node: u32, kind: Rules.BindingKind) void {
        assert(kind == .label or kind == .lifetime);
        assert(node < builder.tree.count());

        const held = builder.child_of(node, .lifetime) orelse return;

        _ = builder.record(kind, builder.span_of(held), held);
    }

    fn receiver(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .receiver);

        const found = builder.receiver_self(node) orelse return;

        assert(found.node >= node);

        _ = builder.record(.parameter, found.span, found.node);
    }

    fn receiver_self(builder: *const Builder, node: u32) ?ReceiverSelf {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .receiver);

        var start = builder.tree.at(node).token_start;
        const end = builder.tree.at(node).token_end;
        var iterator = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = iterator.next() orelse break;
            if (builder.kind_of(child) != .attribute) break;

            start = builder.tree.at(child).token_end;
        }

        assert(start <= end);
        assert(end <= builder.raw.len);

        var position = start;

        while (position < end) : (position += 1) {
            const kind = builder.raw[position];
            const trivia = kind == .comment or kind == .doc_comment;
            if (trivia) continue;
            if (kind == .colon) return null;
            if (kind != .self_lower) continue;

            var position_next = position + 1;

            while (position_next < end) : (position_next += 1) {
                const next = builder.raw[position_next];
                const trivia_next = next == .comment or next == .doc_comment;
                if (!trivia_next) break;
            }

            const typed = position_next < end and builder.raw[position_next] == .colon;
            const binding_node = if (typed) node else (builder.self_of(node) orelse node);

            return .{
                .node = binding_node,
                .span = builder.tokens[position].span(),
                .typed = typed,
            };
        }

        return null;
    }

    fn self_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        var stack: [descent_max]u32 = undefined;
        var depth: u32 = 1;

        stack[0] = node;

        for (0..step_max) |_| {
            if (depth == 0) return null;

            depth -= 1;

            const held = stack[depth];

            if (builder.kind_of(held) == .ident) {
                if (std.mem.eql(u8, builder.text_of(builder.span_of(held)), "self")) return held;
            }

            var iterator = builder.children(held);

            for (0..builder.tree.count()) |_| {
                const child = iterator.next() orelse break;

                if (depth >= descent_max) return null;

                stack[depth] = child;
                depth += 1;
            }

            assert(depth <= descent_max);
        }

        return null;
    }

    fn pattern(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.child_of(node, .ident) orelse return;
        const name = builder.span_of(held);

        if (builder.constant(name)) {
            if (builder.child_count(node) == 1) {
                builder.reference_push(&.{
                    .context = .load,
                    .generic = false,
                    .name = name,
                    .namespace = .value,
                    .node = held,
                    .qualified = false,
                });

                return;
            }
        }

        const binder = builder.binder_of(node);
        const kind = builder.kind_of(binder);

        if (parameterizes(kind)) {
            _ = builder.record(.parameter, name, held);

            return;
        }

        const pending = if (kind == .expr_for_loop) builder.pending[builder.depth - 1] else none;
        const scope = if (pending == none) builder.scope_current() else pending;
        const from = if (pending == none) builder.opening_of(binder, kind) else name.offset;

        _ = builder.record_within(scope, &.{
            .from = from,
            .kind = .local,
            .name = name,
            .node = held,
        });
    }

    fn constant(builder: *const Builder, name: Span) bool {
        assert(name.length <= std.math.maxInt(u32) - name.offset);

        const text = builder.text_of(name);
        const result = text.len > 0 and std.ascii.isUpper(text[0]);

        if (result) assert(name.length > 0);
        if (text.len == 0) assert(!result);

        return result;
    }

    fn binder_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        var held = builder.parent_of(node);

        for (0..step_max) |_| {
            const above = held orelse return null;
            if (binds(builder.kind_of(above))) return above;

            held = builder.parent_of(above);
        }

        return null;
    }

    fn opening_of(builder: *const Builder, binder: ?u32, kind: Kind) u32 {
        if (binder) |held| assert(held < std.math.maxInt(u32));

        const held = binder orelse return 0;

        assert(kind == builder.kind_of(held));

        if (kind == .arm) {
            const first = builder.child_at(.{ .node = held, .index = 0 }) orelse {
                return builder.end_of(held);
            };
            return builder.end_of(first);
        }

        if (kind == .expr_for_loop) {
            if (builder.child_of(held, .block)) |body| return builder.span_of(body).offset;
        }

        return builder.end_of(held);
    }

    fn lifetime_reference(builder: *Builder, node: u32) void {
        assert(node < none);

        const parent_node = builder.parent_of(node) orelse return;
        const parent = builder.kind_of(parent_node);

        assert(builder.kind_of(node) == .lifetime);

        if (parent == .label) return;
        if (parent == .lifetime) return;

        if (parent == .lifetime_param) {
            if (builder.child_of(parent_node, .lifetime) == node) return;
        }

        const namespace: Rules.Namespace = switch (parent) {
            .expr_break, .expr_continue => .label,
            else => .lifetime,
        };

        builder.reference_push(&.{
            .context = .load,
            .generic = false,
            .name = builder.span_of(node),
            .namespace = namespace,
            .node = node,
            .qualified = false,
        });
    }

    fn ident_reference(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .ident);

        const parent = builder.parent_of(node) orelse return;
        const kind = builder.kind_of(parent);
        const use_node = kind == .use_path or kind == .use_rename;

        if (use_node) return builder.rooted(.{ .node = node, .parent = parent });

        if (kind == .precise_capture) {
            builder.reference_push(&.{
                .context = .load,
                .generic = true,
                .name = builder.span_of(node),
                .namespace = .type,
                .node = node,
                .qualified = false,
            });

            return;
        }

        if (kind != .path_segment) return;
        if ((builder.child_at(.{ .node = parent, .index = 0 }) orelse none) != node) return;

        const path = builder.parent_of(parent) orelse return;
        if ((builder.child_of(path, .path_segment) orelse none) != parent) return;
        if (is_associated_path(builder.tree, path)) return;
        if (builder.ancestor_of(path, .{ .one = .attribute, .two = .vis_restricted }) != null) {
            return;
        }

        if (builder.ancestor_of(path, .{ .one = .receiver, .two = .receiver })) |receive| {
            const self_information = builder.receiver_self(receive) orelse return;
            if (!self_information.typed) return;
        }

        const owner = builder.parent_of(path);
        const held = builder.kind_of(owner);

        if (held == .macro) {
            if (builder.kind_of(builder.parent_of(owner)) == .item_macro) {
                if (builder.child_of(owner, .ident) != null) return;
            }
        }

        const qualified = builder.child_count_of(path, .path_segment) > 1;
        const namespace: Rules.Namespace = if (qualified) .type else path_namespace_of(held);

        builder.reference_push(&.{
            .context = if (builder.stores(owner)) .store else .load,
            .generic = builder.generic_of(path),
            .name = builder.span_of(node),
            .namespace = namespace,
            .node = node,
            .qualified = qualified,
        });
    }

    fn generic_of(builder: *const Builder, path: u32) bool {
        assert(path < builder.tree.count());

        var held = builder.parent_of(path);

        for (0..step_max) |_| {
            const above = held orelse return false;
            const kind = builder.kind_of(above);

            if (kind == .type_path) {
                const outer = builder.kind_of(builder.parent_of(above));
                if (outer == .path_segment) return true;
                if (outer == .type_path) return true;
            }

            switch (kind.category()) {
                .name, .type => held = builder.parent_of(above),
                .call => return true,
                else => return false,
            }
        }

        return false;
    }

    fn rooted(builder: *Builder, pair: NodeParent) void {
        assert(pair.parent < builder.tree.count());
        assert(pair.node < builder.tree.count());

        const parent_kind = builder.kind_of(pair.parent);

        assert(parent_kind == .use_path or parent_kind == .use_rename);

        const named = builder.child_at(.{ .node = pair.parent, .index = 0 }) orelse return;
        if (named != pair.node) return;

        var above = builder.parent_of(pair.parent);

        for (0..step_max) |_| {
            const held = above orelse return;
            const held_kind = builder.kind_of(held);

            if (held_kind == .item_use) break;
            if (held_kind != .use_group) return;

            above = builder.parent_of(held);
        } else return;

        builder.reference_push(&.{
            .context = .load,
            .generic = parent_kind == .use_rename,
            .imported = true,
            .name = builder.span_of(pair.node),
            .namespace = .type,
            .node = pair.node,
            .qualified = true,
        });
    }

    fn stores(builder: *const Builder, node: ?u32) bool {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return false;
        if (builder.kind_of(held) != .expr_path) return false;

        const parent = builder.parent_of(held) orelse return false;
        const parent_kind = builder.kind_of(parent);
        const assigns = parent_kind == .expr_assign or
            (parent_kind == .expr_binary and builder.is_compound_assign(parent));

        if (!assigns) return false;

        const first = builder.child_at(.{ .node = parent, .index = 0 }) orelse return false;

        assert(first > parent);

        return first == held;
    }

    fn is_compound_assign(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .expr_binary);

        const first = builder.child_at(.{ .node = node, .index = 0 }) orelse return false;
        const start = builder.tree.at(first).token_end;
        const end = builder.tree.at(node).token_end;

        assert(start <= end);
        assert(end <= builder.raw.len);

        for (start..end) |index| {
            const kind = builder.raw[index];

            switch (kind) {
                .comment, .doc_comment => continue,
                .ampersand_equal,
                .caret_equal,
                .greater_greater_equal,
                .less_less_equal,
                .minus_equal,
                .or_equal,
                .percent_equal,
                .plus_equal,
                .slash_equal,
                .star_equal,
                => return true,
                else => return false,
            }
        }

        return false;
    }

    fn reference_push(builder: *Builder, referred: *const Referred) void {
        assert(referred.name.end() <= builder.source.len);
        assert(referred.node < builder.tree.count());

        if (std.mem.eql(u8, builder.text_of(referred.name), "_")) return;

        const reference_count_before = builder.semantic.reference_count();

        builder.semantic.refer(builder.source, &.{
            .context = referred.context,
            .dead_zone = false,
            .extension = .{
                .generic = referred.generic,
                .imported = referred.imported,
                .qualified = referred.qualified,
            },
            .name = referred.name,
            .name_hash = 0,
            .namespace = referred.namespace,
            .node = referred.node,
            .resolution = .unresolved,
            .scope = builder.scope_current(),
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .references };

                return;
            },
        };

        assert(builder.semantic.reference_count() == reference_count_before + 1);
    }

    fn fact_push(builder: *Builder, fact: *const Fact) void {
        assert(fact.local.end() <= builder.source.len);
        assert(fact.specifier.end() <= builder.source.len);

        builder.semantic.fact_push(fact.*) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .facts };
            },
        };
    }

    fn record(builder: *Builder, kind: Rules.BindingKind, name: Span, node: u32) ?u32 {
        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        return builder.record_within(builder.scope_current(), &.{
            .from = name.offset,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn record_within(builder: *Builder, scope: u32, declared: *const Declared) ?u32 {
        const semantic = builder.semantic;
        const text = builder.text_of(declared.name);

        assert(scope < semantic.scope_count());
        assert(declared.node < builder.tree.count());

        if (std.mem.eql(u8, text, "_")) return null;

        const index = semantic.declare(builder.source, scope, &.{
            .dead_zone_end = none,
            .extension = .{
                .exported = declared.kind.travels() and builder.is_exported(declared.node),
            },
            .from = if (declared.kind.hoists()) 0 else declared.from,
            .kind = declared.kind,
            .name = declared.name,
            .node = declared.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .bindings };

                return null;
            },
        };

        assert(semantic.count() == index + 1);
        assert(semantic.at(index).scope == scope);

        return index;
    }
};

const Children = struct {
    node: ?u32,
    tree: *const Tree,

    fn next(held: *Children) ?u32 {
        const node = held.node orelse return null;

        held.node = held.tree.sibling_next_of(node);

        if (held.node) |sibling| assert(sibling > node);

        return node;
    }
};

const Declared = struct {
    from: u32,
    kind: Rules.BindingKind,
    name: Span,
    node: u32,
};

const Referred = struct {
    context: Context,
    generic: bool,
    imported: bool = false,
    name: Span,
    namespace: Rules.Namespace,
    node: u32,
    qualified: bool,
};

pub const Path = struct {
    from: u32,
    module: u32,
    name: []const u8,
    wanted: enum { type, value },
};

pub const Placed = struct {
    name: Span,
    node: u32,
};

pub const Written = struct {
    is_qualified: bool,
    name: Span,
    node: u32,
    wanted: enum { macro, type, value },
};

pub const Presence = enum {
    absent,
    open,
    present,
};

const Route = struct {
    count: u32 = 0,
    segments: [route_max]u32 = undefined,

    const Place = union(enum) {
        inside: u32,
        lexical: u32,
        rising: u32,
    };

    fn next(route: *const Route) ?u32 {
        assert(route.count <= route_max);

        if (route.count == 0) return null;
        return route.segments[route.count - 1];
    }

    fn pop(route: *Route) ?u32 {
        assert(route.count <= route_max);

        if (route.count == 0) return null;

        route.count -= 1;

        return route.segments[route.count];
    }

    fn push(route: *Route, node: u32) bool {
        assert(node < none);
        assert(route.count <= route_max);

        if (route.count == route_max) return false;

        route.segments[route.count] = node;
        route.count += 1;

        return true;
    }
};

const Expected = struct {
    bindings: []const []const u8,
    facts: []const []const u8,
    references: []const []const u8,
    scopes: []const []const u8,
};

const Fixture = struct {
    events: Events,
    parser: *Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, limits: *const Semantic.Limits) !void {
        const gpa = std.testing.allocator;

        try fixture.events.init(gpa, fixture_event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, fixture_token_count_max);
        errdefer fixture.raw.deinit(gpa);

        try fixture.semantic.init(gpa, limits);
        errdefer fixture.semantic.deinit(gpa);

        fixture.tokens = try .init(
            gpa,
            fixture_token_count_max,
        );

        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_error_count_max,
            .node_count_max = fixture_token_count_max,
        });
        fixture.source = "";

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.semantic.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = std.testing.allocator;

        assert(fixture.raw.capacity() == fixture_token_count_max);
        assert(fixture.tokens.items.capacity() == fixture_token_count_max);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.events.deinit(gpa);
        fixture.* = undefined;
    }

    fn build(fixture: *Fixture, source: []const u8) !Structure {
        assert(source.len < fixture_token_count_max);

        return fixture.build_with(source, &universe_test);
    }

    fn build_with(
        fixture: *Fixture,
        source: []const u8,
        globals: []const []const u8,
    ) !Structure {
        assert(source.len < fixture_token_count_max);
        assert(globals.len <= std.math.maxInt(u32));

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        assert(fixture.tokens.count() == fixture.raw.count());

        const parsed = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, parsed);

        return fixture.semantic.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.tree,
            globals,
        );
    }

    fn expect(fixture: *const Fixture, expected: *const Expected) !void {
        assert(expected.scopes.len > 0);
        assert(fixture.semantic.scope_slice().len > 0);

        try fixture.scopes_expect(expected.scopes);
        try fixture.bindings_expect(expected.bindings);
        try fixture.references_expect(expected.references);
        try fixture.facts_expect(expected.facts);
    }

    fn scopes_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const scopes = fixture.semantic.scope_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(scopes.len <= limits_fixture.scope_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, scopes.len);

        for (scopes, expected) |scope, row| {
            const kind = title_of(Rules.ScopeKind, scope.kind);
            const dynamic = if (scope.dynamic) " glob" else "";

            const actual = if (scope.parent == none)
                try std.mem.print(&buffer, "{s} none{s}", .{ kind, dynamic })
            else
                try std.mem.print(&buffer, "{s} under {d}{s}", .{ kind, scope.parent, dynamic });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn bindings_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const bindings = fixture.semantic.binding_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(bindings.len <= limits_fixture.binding_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, bindings.len);

        for (bindings, expected) |binding, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} scope {d} from {d}", .{
                title_of(Rules.BindingKind, binding.kind),
                binding.name.text(fixture.source),
                binding.scope,
                binding.from,
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn references_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const references = fixture.semantic.reference_slice();
        var buffer: [row_bytes_max]u8 = undefined;
        var bound: [row_bytes_max]u8 = undefined;

        assert(references.len <= limits_fixture.reference_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, references.len);

        for (references, expected) |reference, row| {
            const resolution = switch (reference.resolution) {
                .bound => |index| try std.mem.print(&bound, "Bound({d})", .{index}),
                .builtin => "Builtin",
                .external => "External",
                .maybe => "Maybe",
                .unresolved => "Unresolved",
            };

            const actual = try std.mem.print(&buffer, "{s} {s} {s} scope {d}{s}", .{
                reference.name.text(fixture.source),
                title_of(Rules.Namespace, reference.namespace),
                resolution,
                reference.scope,
                if (reference.context == .store) " store" else "",
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn facts_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const facts = fixture.semantic.fact_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(facts.len <= limits_fixture.fact_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, facts.len);

        for (facts, expected) |fact, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} {s} {s}", .{
                fact.kind.name(),
                fixture.field_of(fact.local),
                fixture.field_of(fact.remote),
                fixture.field_of(fact.specifier),
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn field_of(fixture: *const Fixture, span: Span) []const u8 {
        assert(span.end() <= fixture.source.len);

        if (span.offset == 0) {
            if (span.length == 0) return ".";
        }

        const text = span.text(fixture.source);

        assert(text.len > 0);

        return text;
    }
};

const Events = EventsType(Kind);
const descent_max: u32 = 1 << 6;
const step_max: u32 = 1 << 15;
const fixture_error_count_max: u32 = 1 << 8;
const fixture_event_count_max: u32 = 1 << 16;
const fixture_token_count_max: u32 = 1 << 14;
const row_bytes_max = 128;

const limits_fixture: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 10,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 10,
};

const limits_starved: Semantic.Limits = .{
    .binding_count_max = 4,
    .fact_count_max = 4,
    .reference_count_max = 4,
    .scope_count_max = 4,
};

const called_hash: u32 = Semantic.hash_of("!");
const caller_hash: u32 = Semantic.hash_of("!$");
const glob_reach_max: u32 = 64;
const forward_hash: u32 = Semantic.hash_of("$!");
const input_hash: u32 = Semantic.hash_of("$");
const linked_max: u32 = 16;
const path_roots = [_][]const u8{ "$crate", "alloc", "core", "crate", "self", "std", "super" };
const route_max: u32 = 64;
const route_step_max: u32 = 256;

const universe_test = [_][]const u8{
    "None",
    "Option",
    "Self",
    "Some",
    "bool",
    "false",
    "len",
    "size_of",
    "speak",
    "str",
    "swap",
    "true",
    "u8",
    "usize",
};

comptime {
    assert(scope_depth_max < step_max);
    assert(descent_max < step_max);
}

pub fn crate_holds(
    semantic: *const Semantic,
    options: *const struct { name: []const u8, source: []const u8 },
) bool {
    assert(options.name.len > 0);
    assert(options.source.len <= std.math.maxInt(u32));

    if (!semantic.extension.is_submodule) return true;

    const query: Lookup = .{ .name = options.name, .source = options.source };
    var current = semantic.binding_newest(0, &query);

    for (0..semantic.count() + 1) |_| {
        const index = current orelse return false;
        if (semantic.at(index).extension.exported) return true;

        current = semantic.binding_older(index, &query);
    }

    return false;
}

pub fn declared_from(
    semantic: *const Semantic,
    tree: *const Tree,
    source: []const u8,
    written: *const Written,
) ?u32 {
    assert(written.name.length > 0);
    assert(written.name.end() <= source.len);
    assert(written.node < tree.count());

    return semantic.declared_by(source, &.{
        .context = .load,
        .dead_zone = false,
        .extension = .{
            .generic = false,
            .imported = false,
            .qualified = written.is_qualified,
        },
        .name = written.name,
        .name_hash = 0,
        .namespace = if (written.is_qualified) .type else switch (written.wanted) {
            .macro => .macro,
            .type => .type,
            .value => .value,
        },
        .node = written.node,
        .resolution = .unresolved,
        .scope = scope_holding(semantic, tree, written.node),
    });
}

pub fn doubled_of(semantic: *const Semantic, source: []const u8, name: Span) ?u32 {
    assert(name.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const reference = semantic.reference_bound_named(name) orelse return null;
    const query: Lookup = .{ .name = name.text(source), .source = source };
    var current = semantic.reference_at(reference).resolution.bound;

    for (0..semantic.count()) |_| {
        current = semantic.binding_older(current, &query) orelse return null;

        const kind = semantic.at(current).kind;
        if (!kind.opens(.type)) continue;
        if (kind != .import) return current;
        if (Rules.declaration_of(semantic, current, .type)) |declared| return declared;
    }

    return null;
}

pub fn item_in(semantic: *const Semantic, source: []const u8, path: *const Path) ?u32 {
    assert(path.name.len > 0);
    assert(path.module < none);
    assert(source.len <= std.math.maxInt(u32));

    const scope = module_scope_of(semantic, path.module) orelse return null;
    const from = module_scope_of(semantic, path.from) orelse return null;

    const wanted: Rules.Namespace = switch (path.wanted) {
        .type => .type,
        .value => .value,
    };

    const index = Rules.named_in(semantic, scope, &.{
        .from = from,
        .query = .{ .name = path.name, .source = source },
        .wanted = wanted,
    }) orelse return null;
    return Rules.declaration_of(semantic, index, wanted) orelse index;
}

pub fn presence_of(
    semantic: *const Semantic,
    tree: *const Tree,
    source: []const u8,
    placed: *const Placed,
) Presence {
    assert(placed.name.length > 0);
    assert(placed.name.end() <= source.len);
    assert(placed.node < tree.count());

    const query: Lookup = .{ .name = placed.name.text(source), .source = source };
    var presence: Presence = .absent;
    var scope = scope_holding(semantic, tree, placed.node);

    for (0..semantic.scope_count()) |_| {
        const sought: Rules.Sought = .{ .from = scope, .query = query, .wanted = .type };
        const reach = Rules.reach_in(semantic, scope, &sought);

        if (reach.open) presence = .open;

        if (reach.index) |index| {
            const declared = Rules.declaration_of(semantic, index, .type) orelse index;
            const held = semantic.at(declared);
            if (held.kind == .import) return .open;
            if (held.name.offset == placed.name.offset) return .present;
        }

        const above = semantic.scope_at(scope);
        if (above.kind == .module) return presence;

        scope = above.parent;
    }

    return presence;
}

pub fn specifier_write(
    tree: *const Tree,
    tokens: []const Token,
    source: []const u8,
    specifier: Span,
    buffer: []u8,
) ?[]const u8 {
    assert(buffer.len > 0);
    assert(specifier.length > 0);
    assert(specifier.end() <= source.len);
    assert(tokens.len > 0);

    const nodes = tree.nodes.const_slice();
    const stop = stream.index_starting_from(Token, tokens, specifier.end());
    const count = std.sort.partitionPoint(Tree.Node, nodes, stop, node_starts_before);

    assert(count > 0);

    var current: u32 = @intCast(count - 1);
    var cursor = buffer.len;
    var named: ?u32 = current;

    assert(tree.kind_at(current) == .ident);
    assert(tree.at(current).token_end == stop);

    current = tree.parent_of(current) orelse return null;

    for (0..step_max) |_| {
        if (named) |ident| {
            const parts = [_][]const u8{
                tree.at(ident).span(Token, tokens).text(source),
                if (cursor == buffer.len) "" else "::",
            };

            const length = parts[0].len + parts[1].len;
            if (length > cursor) return null;

            cursor -= length;

            @memcpy(buffer[cursor..][0..parts[0].len], parts[0]);
            @memcpy(buffer[cursor + parts[0].len ..][0..parts[1].len], parts[1]);
        }

        current = tree.parent_of(current) orelse break;
        named = switch (tree.kind_at(current)) {
            .use_group => null,
            .use_path => child_first_of_kind(tree, current, .ident) orelse break,
            else => break,
        };
    }

    assert(cursor < buffer.len);

    return buffer[cursor..];
}

fn module_scope_of(semantic: *const Semantic, module: u32) ?u32 {
    assert(module < none);
    assert(semantic.scope_count() > 0);

    if (module == 0) return 0;
    return semantic.extension.container_of(module);
}

fn node_starts_before(position: u32, node: Tree.Node) bool {
    assert(node.token_start <= node.token_end);

    return node.token_start < position;
}

fn scope_holding(semantic: *const Semantic, tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());
    assert(semantic.scope_count() > 0);

    var current = node;

    for (0..frame_depth_max) |_| {
        if (semantic.extension.container_of(current)) |scope| return scope;

        current = tree.parent_of(current) orelse return 0;
    }

    return 0;
}

pub fn omitted_position(
    tree: *const Tree,
    tokens: []const Token,
    offset: u32,
) ?OmittedPosition {
    assert(tree.count() <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(offset < none);

    var node = deepest_node_at(tree, tokens, offset) orelse return null;

    if (tree.kind_at(node) == .ident) {
        if (tree.parent_of(node)) |above| {
            if (tree.kind_at(above) == .ident) node = above;
        }
    }

    if (tree.kind_at(node) == .macro) return .macro_tokens;
    if (node_has_ancestor(tree, node, .attribute)) return .attribute_path;
    if (tree.kind_at(node) != .ident) return null;
    return ident_omitted_position(tree, node);
}

pub fn type_hider_of(semantic: *const Semantic, source: []const u8, name: Span) ?u32 {
    assert(name.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (semantic.extension.mentions.empty()) return null;

    const index = semantic.reference_undeclared_named(name) orelse return null;
    const reference = semantic.reference_at(index);

    const sought: Rules.Sought = .{
        .from = reference.scope,
        .query = .{ .name = name.text(source), .source = source },
        .wanted = .type,
    };

    var scope = reference.scope;

    for (0..semantic.scope_count()) |_| {
        const exposure: Rules.Exposure = .{ .inside = true, .wanted = .type };
        if (Rules.exposed_in(semantic, scope, &sought.query, exposure) != null) return null;
        if (Rules.declares(semantic, scope, &sought)) return semantic.scope_at(scope).node;
        if (semantic.scope_at(scope).kind == .module) return null;

        scope = semantic.scope_at(scope).parent;
    }

    return null;
}

fn deepest_node_at(tree: *const Tree, tokens: []const Token, offset: u32) ?u32 {
    assert(tree.count() <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(offset < none);

    if (tree.count() == 0) return null;

    const root_span = tree.at(0).span(Token, tokens);
    if (!root_span.contains(offset)) return null;

    var current: u32 = 0;

    for (0..tree.count()) |_| {
        var child = tree.child_first_of(current);
        var next: ?u32 = null;

        for (0..tree.count()) |_| {
            const held = child orelse break;
            const span = tree.at(held).span(Token, tokens);

            if (span.contains(offset)) {
                next = held;

                break;
            }

            child = tree.sibling_next_of(held);
        }

        current = next orelse return current;
    }

    return current;
}

fn node_has_ancestor(tree: *const Tree, node: u32, wanted: Kind) bool {
    assert(node < tree.count());
    assert(wanted.is_node());

    var current: ?u32 = node;

    for (0..step_max) |_| {
        const held = current orelse return false;
        if (tree.kind_at(held) == wanted) return true;

        current = tree.parent_of(held);
    }

    return false;
}

fn child_first_of_kind(tree: *const Tree, node: u32, wanted: Kind) ?u32 {
    assert(node < tree.count());
    assert(wanted.is_node());

    var child = tree.child_first_of(node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        if (tree.kind_at(held) == wanted) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn use_node_is_root(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    var above = tree.parent_of(node);

    for (0..step_max) |_| {
        const held = above orelse return false;
        const held_kind = tree.kind_at(held);

        if (held_kind == .item_use) return true;
        if (held_kind != .use_group) return false;

        above = tree.parent_of(held);
    }

    return false;
}

fn ident_omitted_position(tree: *const Tree, node: u32) ?OmittedPosition {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .ident);

    const parent = tree.parent_of(node) orelse return null;

    switch (tree.kind_at(parent)) {
        .assoc_const, .assoc_type, .constraint => {
            return if (tree.child_first_of(parent) == node) .associated_item else null;
        },
        .field_value => return .struct_literal_field,
        .field_pat => return .pattern_field,
        .pat_ident => {
            const above = tree.parent_of(parent) orelse return null;
            if (tree.kind_at(above) != .field_pat) return null;
            if (child_first_of_kind(tree, above, .ident) != null) return null;
            if (child_first_of_kind(tree, above, .index) != null) return null;
            return .pattern_field;
        },
        .expr_field, .expr_method_call => {
            return if (tree.child_first_of(parent) == node) null else .member_access;
        },
        .path_segment => return path_segment_omitted_position(tree, .{
            .node = node,
            .segment = parent,
        }),
        .use_name, .use_path, .use_rename => {
            if (tree.child_first_of(parent) != node) return null;
            return if (use_node_is_root(tree, parent)) null else .path_tail;
        },
        else => return null,
    }
}

fn is_in_prelude(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    const origins = [_]?prelude.Origin{
        prelude.macro_origin(name),
        prelude.type_origin(name),
        prelude.value_origin(name),
    };

    for (origins) |origin| {
        const held = origin orelse continue;
        if (held != .language) return true;
    }

    return false;
}

fn is_associated_path(tree: *const Tree, path: u32) bool {
    assert(path < tree.count());
    assert(tree.kind_at(path) == .path);

    const holder = tree.parent_of(path) orelse return false;
    if (tree.child_first_of(holder) == path) return false;

    switch (tree.kind_at(holder)) {
        .expr_path, .type_path => {},
        else => return false,
    }

    const segment = child_first_of_kind(tree, path, .path_segment) orelse return false;
    return tree.at(segment).token_start > tree.at(path).token_start;
}

fn path_segment_omitted_position(
    tree: *const Tree,
    options: struct { node: u32, segment: u32 },
) ?OmittedPosition {
    assert(tree.kind_at(options.segment) == .path_segment);
    assert(tree.kind_at(options.node) == .ident);

    if (tree.child_first_of(options.segment) != options.node) return null;

    const path = tree.parent_of(options.segment) orelse return null;
    if (tree.kind_at(path) != .path) return null;

    const first = child_first_of_kind(tree, path, .path_segment) orelse return null;
    if (first != options.segment) return .path_tail;
    if (is_associated_path(tree, path)) return .associated_item;

    const expression = tree.parent_of(path) orelse return null;
    if (tree.kind_at(expression) != .expr_path) return null;

    const holder = tree.parent_of(expression) orelse return null;
    if (tree.kind_at(holder) != .field_value) return null;
    if (child_first_of_kind(tree, holder, .ident) != null) return null;
    if (child_first_of_kind(tree, holder, .index) != null) return null;
    return .shorthand_field;
}

fn scope_kind_of(kind: Kind) ?Rules.ScopeKind {
    assert(kind.is_node());

    const result: ?Rules.ScopeKind = switch (kind) {
        .item_mod => .module,
        .expr_closure, .foreign_item_fn, .impl_item_fn, .item_fn, .trait_item_fn => .function,
        .item_enum,
        .item_impl,
        .item_struct,
        .item_trait,
        .item_trait_alias,
        .item_type,
        .item_union,
        => .item,
        .arm, .block, .expr_for_loop, .expr_if, .expr_loop, .expr_while => .block,
        else => null,
    };

    if (result) |held| assert(held != .module or kind == .item_mod);
    if (guards(kind)) assert(result.? == .block);

    return result;
}

fn item_kind_of(kind: Kind) ?Rules.BindingKind {
    assert(kind.is_node());

    const result: ?Rules.BindingKind = switch (kind) {
        .const_param => .const_parameter,
        .field => .field,
        .foreign_item_fn, .item_fn => .function,
        .foreign_item_static, .item_static => .static,
        .foreign_item_type, .item_type => .type_alias,
        .impl_item_const, .trait_item_const => .associated_const,
        .impl_item_fn, .trait_item_fn => .associated_function,
        .impl_item_type, .trait_item_type => .associated_type,
        .item_const => .@"const",
        .item_enum => .@"enum",
        .item_mod => .module,
        .item_struct => .@"struct",
        .item_trait => .trait,
        .item_trait_alias => .trait_alias,
        .item_union => .@"union",
        .type_param => .type_parameter,
        .variant => .variant,
        else => null,
    };

    if (result) |held| assert(held.hoists());
    if (kind == .item_macro) assert(result == null);

    return result;
}

fn guards(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .expr_for_loop, .expr_if, .expr_while => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (kind == .expr_loop) assert(!result);

    return result;
}

fn binds(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .arm, .expr_for_loop, .expr_let, .local => true,
        else => parameterizes(kind),
    };

    if (parameterizes(kind)) assert(result);
    if (kind == .block) assert(!result);

    return result;
}

fn parameterizes(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .expr_closure,
        .foreign_item_fn,
        .impl_item_fn,
        .item_fn,
        .signature,
        .trait_item_fn,
        => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (kind == .expr_let) assert(!result);

    return result;
}

fn path_namespace_of(kind: Kind) Rules.Namespace {
    assert(kind.is_node());

    const result: Rules.Namespace = switch (kind) {
        .macro => .macro,
        .constraint,
        .expr_struct,
        .item_impl,
        .pat_struct,
        .trait_bound,
        .type_path,
        => .type,
        else => .value,
    };

    if (kind == .macro) assert(result == .macro);
    if (kind == .expr_path) assert(result == .value);

    return result;
}

fn title_of(comptime Enum: type, value: Enum) []const u8 {
    comptime assert(@typeInfo(@TypeOf(value)) == .@"enum");

    const title: []const u8 = switch (value) {
        inline else => |tag| comptime camel_of(@tagName(tag)),
    };

    assert(title.len > 0);
    assert(std.ascii.isUpper(title[0]));

    return title;
}

fn fixture_expect(source: []const u8, expected: *const Expected) !void {
    assert(source.len > 0);
    assert(expected.scopes.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect(expected);
}

test "a generic names its parameters for itself and no sibling" {
    try fixture_expect(generics_source, &.{
        .bindings = &generics_bindings,
        .facts = &generics_facts,
        .references = &generics_references,
        .scopes = &generics_scopes,
    });
}

test "an item is read from anywhere in the block that holds it" {
    try fixture_expect(items_source, &.{
        .bindings = &items_bindings,
        .facts = &items_facts,
        .references = &items_references,
        .scopes = &items_scopes,
    });
}

test "a label is read inside the loop that writes it" {
    try fixture_expect(labels_source, &.{
        .bindings = &labels_bindings,
        .facts = &labels_facts,
        .references = &labels_references,
        .scopes = &labels_scopes,
    });
}

test "a local opens at the end of the statement that writes it" {
    try fixture_expect(locals_source, &.{
        .bindings = &locals_bindings,
        .facts = &locals_facts,
        .references = &locals_references,
        .scopes = &locals_scopes,
    });
}

test "a macro is read below its definition and nowhere above it" {
    try fixture_expect(macros_source, &.{
        .bindings = &macros_bindings,
        .facts = &macros_facts,
        .references = &macros_references,
        .scopes = &macros_scopes,
    });
}

test "a first segment this file does not declare names another crate" {
    try fixture_expect(paths_source, &.{
        .bindings = &paths_bindings,
        .facts = &paths_facts,
        .references = &paths_references,
        .scopes = &paths_scopes,
    });
}

test "a use tree binds its last segment and records the path it came from" {
    try fixture_expect(uses_source, &.{
        .bindings = &uses_bindings,
        .facts = &uses_facts,
        .references = &uses_references,
        .scopes = &uses_scopes,
    });
}

test "a bare call reads past an associated item of the same name" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(bare_call_source));

    var found: ?Reference = null;

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.namespace != .value) continue;

        if (std.mem.eql(u8, reference.name.text(bare_call_source), "helper")) {
            found = reference;

            break;
        }
    }

    const index = found.?.resolution.bound;

    try std.testing.expectEqual(Rules.BindingKind.function, fixture.semantic.at(index).kind);
}

test "every reference resolves into a scope on its own chain" {
    const sources = [_][]const u8{
        generics_source,
        items_source,
        labels_source,
        locals_source,
        macros_source,
        paths_source,
        uses_source,
    };

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    for (sources) |source| {
        try std.testing.expectEqual(.complete, try fixture.build(source));

        const scopes = fixture.semantic.scope_slice();

        for (fixture.semantic.reference_slice()) |reference| {
            const index = switch (reference.resolution) {
                .bound => |held| held,
                .builtin, .external, .maybe, .unresolved => continue,
            };

            const binding = fixture.semantic.at(index);
            var scope = reference.scope;
            var walked = false;

            for (0..scope_depth_max + 1) |_| {
                if (scope == none) break;

                if (scope == binding.scope) {
                    walked = true;

                    break;
                }

                scope = scopes[scope].parent;
            }

            try std.testing.expect(walked);
        }
    }
}

test "a table that fills reports rather than grows" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_starved);
    defer fixture.deinit();

    try std.testing.expect(try fixture.build(items_source) != .complete);
    try std.testing.expect(fixture.semantic.count() <= limits_starved.binding_count_max);
}

test "a rust binding kind maps onto the shared class" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(bare_call_source));

    const row = fixture.semantic.row(0);

    try std.testing.expectEqual(BindingClass.method, Rules.class_of(.associated_function));
    try std.testing.expectEqual(BindingClass.function, row.class);
    try std.testing.expectEqual(fixture.semantic.at(0).node, row.node);
    try std.testing.expectEqual(ScopeClass.module, fixture.semantic.scope_row(0).class);
    try std.testing.expectEqual(ScopeClass.other, Rules.scope_class_of(.item));
    try std.testing.expectEqual(null, fixture.semantic.scope_row(0).parent);
    try std.testing.expectEqual(0, fixture.semantic.scope_row(1).parent.?);
}

test "compound assignment targets resolve as stores and operands as loads" {
    const source =
        \\fn f(y: u32) -> u32 {
        \\    let mut x: u32 = 0;
        \\    x = 2;
        \\    x += y;
        \\    x -= 1;
        \\    x *= 2;
        \\    x /= 1;
        \\    x %= 3;
        \\    x &= 7;
        \\    x |= 1;
        \\    x ^= 2;
        \\    x <<= 1;
        \\    x >>= 1;
        \\    x
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var stores: u32 = 0;
    var loads_x: u32 = 0;
    var loads_y: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.namespace != .value) continue;

        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "x")) {
            if (reference.context == .store) stores += 1 else loads_x += 1;
        } else if (std.mem.eql(u8, name, "y")) {
            try std.testing.expectEqual(Context.load, reference.context);

            loads_y += 1;
        } else {}
    }

    try std.testing.expectEqual(11, stores);
    try std.testing.expectEqual(1, loads_x);
    try std.testing.expectEqual(1, loads_y);
}

test "primitive types and std prelude names resolve as builtins with empty globals" {
    const source =
        \\fn f() -> u32 {
        \\    let v: Vec<String> = Vec::new();
        \\    let o: Option<bool> = None;
        \\    let r: Result<i64, char> = Ok(1);
        \\    let s: Option<f64> = Some(1.0);
        \\    let e: Result<usize, isize> = Err(0);
        \\    let b: Box<str> = Box::from("a");
        \\    drop(b);
        \\    if o.is_some() || v.is_empty() || r.is_ok() || s.is_some() || e.is_err() {
        \\        return 1;
        \\    }
        \\    missing_value
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    const builtins = [_][]const u8{
        "Box",
        "Err",
        "None",
        "Ok",
        "Option",
        "Result",
        "Some",
        "String",
        "Vec",
        "bool",
        "char",
        "drop",
        "f64",
        "i64",
        "isize",
        "str",
        "u32",
        "usize",
    };

    for (builtins) |wanted| {
        var matched = false;

        for (fixture.semantic.reference_slice()) |reference| {
            if (!std.mem.eql(u8, reference.name.text(source), wanted)) continue;
            if (reference.extension.qualified) continue;

            try std.testing.expectEqual(Resolution.builtin, reference.resolution);

            matched = true;
        }

        try std.testing.expect(matched);
    }

    var saw_unresolved = false;

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "missing_value")) continue;

        try std.testing.expectEqual(Resolution.unresolved, reference.resolution);

        saw_unresolved = true;
    }

    try std.testing.expect(saw_unresolved);
}

test "local declarations shadow prelude builtins" {
    const source =
        \\struct String;
        \\fn f() -> String {
        \\    String
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var bound_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "String")) continue;

        try std.testing.expectEqual(Resolution{ .bound = 0 }, reference.resolution);

        bound_count += 1;
    }

    try std.testing.expectEqual(2, bound_count);
}

test "item position macro invocations record references and qualified heads" {
    const source =
        \\macro_rules! make {
        \\    () => {};
        \\}
        \\
        \\make! {}
        \\make!();
        \\
        \\mod gates {
        \\    macro_rules! on {
        \\        ($($item:item)*) => { $($item)* };
        \\    }
        \\    pub(crate) use on;
        \\}
        \\
        \\gates::on! { pub fn run() {} }
        \\
        \\pub fn call() {
        \\    make!();
        \\    gates::on!();
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var make_references: u32 = 0;
    var gates_references: u32 = 0;
    var macro_rules_references: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "make")) {
            try std.testing.expectEqual(Resolution{ .bound = 0 }, reference.resolution);

            make_references += 1;
        } else if (std.mem.eql(u8, name, "gates")) {
            try std.testing.expectEqual(Resolution{ .bound = 1 }, reference.resolution);

            gates_references += 1;
        } else if (std.mem.eql(u8, name, "macro_rules")) {
            macro_rules_references += 1;
        } else {}
    }

    try std.testing.expectEqual(3, make_references);
    try std.testing.expectEqual(2, gates_references);
    try std.testing.expectEqual(0, macro_rules_references);
}

test "use renames and grouped use paths reference their root head" {
    const source =
        \\pub mod inner {
        \\    pub mod nested {
        \\        pub struct Item;
        \\    }
        \\}
        \\
        \\pub struct Guid;
        \\pub fn helper() {}
        \\
        \\pub use Guid as ClsId;
        \\pub use inner as renamed;
        \\pub use helper as aliased;
        \\pub use {inner::nested as n2};
        \\pub use inner::nested::Item;
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var guid_references: u32 = 0;
    var inner_references: u32 = 0;
    var helper_references: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "Guid")) {
            try std.testing.expect(reference.resolution == .bound);

            guid_references += 1;
        } else if (std.mem.eql(u8, name, "inner")) {
            try std.testing.expect(reference.resolution == .bound);

            inner_references += 1;
        } else if (std.mem.eql(u8, name, "helper")) {
            try std.testing.expect(reference.resolution == .bound);

            helper_references += 1;
        } else {}
    }

    try std.testing.expectEqual(1, guid_references);
    try std.testing.expectEqual(3, inner_references);
    try std.testing.expectEqual(1, helper_references);
}

test "typed self binds self and references its receiver type" {
    const source =
        \\pub struct Counter {
        \\    n: u32,
        \\}
        \\
        \\impl Counter {
        \\    pub fn boxed(self: Box<Self>) -> u32 {
        \\        self.n
        \\    }
        \\
        \\    pub fn pinned(mut self: Box<Counter>) -> u32 {
        \\        self.n
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var self_bound: u32 = 0;
    var box_references: u32 = 0;
    var self_type_references: u32 = 0;
    var counter_references: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "self")) {
            try std.testing.expect(reference.resolution == .bound);

            self_bound += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "Box")) {
            try std.testing.expectEqual(Resolution.builtin, reference.resolution);

            box_references += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "Self")) {
            try std.testing.expectEqual(Resolution.builtin, reference.resolution);

            self_type_references += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "Counter")) {
            try std.testing.expectEqual(Resolution{ .bound = 0 }, reference.resolution);

            counter_references += 1;
        }
    }

    try std.testing.expectEqual(2, self_bound);
    try std.testing.expectEqual(2, box_references);
    try std.testing.expectEqual(1, self_type_references);
    try std.testing.expectEqual(2, counter_references);
}

test "precise capture use bounds reference type and const parameters" {
    const source =
        \\pub fn tuple<'a, A, B, const N: usize>(
        \\    a: A,
        \\    b: B,
        \\    name: &'a str,
        \\) -> impl Sized + use<'a, A, B, N> {
        \\    (a, b, name, N)
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var lt_references: u32 = 0;
    var a_references: u32 = 0;
    var b_references: u32 = 0;
    var const_references: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "'a")) {
            try std.testing.expect(reference.resolution == .bound);

            lt_references += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "A")) {
            try std.testing.expect(reference.resolution == .bound);

            a_references += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "B")) {
            try std.testing.expect(reference.resolution == .bound);

            b_references += 1;

            continue;
        }

        if (std.mem.eql(u8, name, "N")) {
            try std.testing.expect(reference.resolution == .bound);

            const_references += 1;
        }
    }

    try std.testing.expectEqual(2, lt_references);
    try std.testing.expectEqual(2, a_references);
    try std.testing.expectEqual(2, b_references);
    try std.testing.expectEqual(2, const_references);
}

test "use self in a group binds the parent module and records its fact" {
    const source =
        \\pub mod a {
        \\    pub mod b {
        \\        pub struct C;
        \\    }
        \\}
        \\
        \\use a::b::{self, C};
        \\use std::io::{self as io2, Read};
        \\
        \\pub fn make() -> b::C {
        \\    let _ = io2::Error;
        \\    C
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var b_bound = false;
    var io2_bound = false;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "b")) {
            try std.testing.expect(reference.resolution == .bound);

            b_bound = true;
        } else if (std.mem.eql(u8, name, "io2")) {
            try std.testing.expect(reference.resolution == .bound);

            io2_bound = true;
        } else {}
    }

    try std.testing.expect(b_bound);
    try std.testing.expect(io2_bound);

    for (fixture.semantic.binding_slice()) |binding| {
        try std.testing.expect(!std.mem.eql(u8, binding.name.text(source), "self"));
    }

    try fixture.facts_expect(&.{
        "ImportNamed b b a",
        "ImportNamed C C a::b",
        "ImportNamed io2 io std",
        "ImportNamed Read Read std::io",
    });
}

test "module boundaries stop outer item lookup while keeping prelude macros and super glob" {
    const source =
        \\pub struct Option;
        \\pub fn outer_fn() {}
        \\macro_rules! outer_mac { () => {}; }
        \\
        \\pub mod m {
        \\    pub fn f() -> Option<i32> {
        \\        outer_fn();
        \\        outer_mac!();
        \\        Some(1)
        \\    }
        \\}
        \\
        \\pub mod tests {
        \\    use super::*;
        \\
        \\    pub fn t() {
        \\        outer_fn();
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var saw_option_builtin = false;
    var saw_outer_fn_unresolved = false;
    var saw_outer_fn_bound = false;
    var saw_outer_mac_bound = false;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "Option")) {
            try std.testing.expectEqual(Resolution.builtin, reference.resolution);

            saw_option_builtin = true;
        } else if (std.mem.eql(u8, name, "outer_fn")) {
            if (reference.resolution == .unresolved) saw_outer_fn_unresolved = true;
            if (reference.resolution == .bound) saw_outer_fn_bound = true;
        } else if (std.mem.eql(u8, name, "outer_mac")) {
            try std.testing.expect(reference.resolution == .bound);

            saw_outer_mac_bound = true;
        } else {}
    }

    try std.testing.expect(saw_option_builtin);
    try std.testing.expect(saw_outer_fn_unresolved);
    try std.testing.expect(saw_outer_fn_bound);
    try std.testing.expect(saw_outer_mac_bound);
}

fn declarations_expect(options: *const struct { expected: []const u8, source: []const u8 }) !void {
    var buffer: [1 << 11]u8 = undefined;
    var fixture: Fixture = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(options.source, &.{}));

    for (0..fixture.semantic.reference_count()) |position| {
        const row = fixture.semantic.reference_row(@intCast(position));

        if (position > 0) try writer.writeByte(' ');

        try writer.writeAll(row.name.text(options.source));

        if (row.declared()) |index| {
            const name = fixture.semantic.at(index).name;
            const line = std.mem.countScalar(u8, options.source[0..name.offset], '\n') + 1;

            try writer.print(":{s}{d}", .{ name.text(options.source), line });
        }
    }

    try std.testing.expectEqualStrings(options.expected, writer.buffered());
}

fn rebound_source(random: *Random, buffer: []u8) ![]const u8 {
    assert(buffer.len > 0);
    assert(random.state > 0);

    const lines = [_][]const u8{
        "a!(); b!(); a; b; c;\n",
        "if let Some(a) = b && a { a; b; } else { a; }\n",
        "let (a, c) = (b, a);\n",
        "let a = a + b;\n",
        "let b = c;\n",
        "let c = |a| a + b + c;\n",
        "macro_rules! a { () => {} }\n",
        "macro_rules! b { () => {} }\n",
        "while let Some(b) = a { let a = b; a; }\n",
    };
    var depth: u32 = 0;
    var writer: std.Io.Writer = .fixed(buffer);

    try writer.writeAll("fn f(a: u8, b: u8, c: u8) {\n");

    for (0..200) |_| {
        const roll = random.below(10);
        const closes = roll == 0 and depth > 0;
        const opens = roll == 1 and depth < 6;

        if (closes) {
            try writer.writeAll("}\n");
            depth -= 1;
        } else if (opens) {
            try writer.writeAll("{\n");
            depth += 1;
        } else {
            try writer.writeAll(lines[random.below(lines.len)]);
        }
    }

    for (0..depth + 1) |_| try writer.writeAll("}\n");

    assert(writer.buffered().len > 0);

    return writer.buffered();
}

fn resolutions_expect(options: *const struct { expected: []const u8, source: []const u8 }) !void {
    var buffer: [1 << 11]u8 = undefined;
    var fixture: Fixture = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(options.source, &.{}));

    for (fixture.semantic.reference_slice(), 0..) |reference, index| {
        if (index > 0) try writer.writeByte(' ');

        const name = reference.name.text(options.source);

        try writer.print("{s}:{s}", .{ name, @tagName(reference.resolution) });

        switch (reference.resolution) {
            .bound => |binding| {
                const before = options.source[0..fixture.semantic.at(binding).name.offset];

                try writer.print("{d}", .{std.mem.countScalar(u8, before, '\n') + 1});
            },
            else => {},
        }
    }

    try std.testing.expectEqualStrings(options.expected, writer.buffered());
}

fn searched_of(semantic: *const Semantic, source: []const u8, reference: *const Reference) ?u32 {
    assert(reference.name.end() <= source.len);
    assert(reference.scope < semantic.scope_count());

    const name = reference.name.text(source);
    var scope = reference.scope;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        for (0..semantic.count()) |back| {
            const index: u32 = @intCast(semantic.count() - 1 - back);
            const held = semantic.at(index);
            if (held.scope != scope) continue;
            if (held.namespace != reference.namespace) continue;
            if (held.from > reference.name.offset) continue;
            if (!std.mem.eql(u8, held.name.text(source), name)) continue;

            assert(index < semantic.count());

            return index;
        }

        scope = semantic.scope_at(scope).parent;
    }

    return null;
}

fn settled_of(semantic: *const Semantic, source: []const u8, reference: *const Reference) ?u32 {
    assert(reference.name.end() <= source.len);
    assert(reference.scope < semantic.scope_count());

    const name = reference.name.text(source);
    var scope = reference.scope;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        var item: ?u32 = null;
        var local: ?u32 = null;

        for (0..semantic.count()) |position| {
            const index: u32 = @intCast(position);
            const held = semantic.at(index);
            if (held.scope != scope) continue;
            if (held.namespace != reference.namespace) continue;
            if (held.from > reference.name.offset) continue;
            if (!std.mem.eql(u8, held.name.text(source), name)) continue;

            if (held.kind == .function) {
                item = index;
            } else {
                local = index;
            }
        }

        if (local orelse item) |index| return index;

        scope = semantic.scope_at(scope).parent;
    }

    return null;
}

test "a name from an import leads to the item that declares it" {
    try declarations_expect(&.{
        .expected = "super Held:Held1 other:free1",
        .source = "mod a { pub struct Held; pub fn free() {} }\n" ++
            "mod b {\nuse super::a::{free as other, Held};\nfn f() -> Held { other() }\n}\n",
    });
    try declarations_expect(&.{
        .expected = "self a:a1 held:a1 Own:Held1 Last:Held1 Vec",
        .source = "mod a { mod c { pub struct Held; } pub use self::c::Held as Own; }\n" ++
            "use a::{self as held, Own};\nuse held::Own as Last;\n" ++
            "fn f(x: Own) -> Last { Vec::new() }\n",
    });
    try declarations_expect(&.{
        .expected = "a:a1 Held:Held2 Held:Held3",
        .source = "mod a {\npub struct Held;\npub fn Held() {}\n}\nuse a::Held;\n" ++
            "fn f(x: Held) { Held() }\n",
    });
}

test "the pattern of an if binds no name in its else branch" {
    try declarations_expect(&.{
        .expected = "u8 u8 Some y:y2 x:x3 x:x1",
        .source = "fn f(x: u8,\ny: u8) {\nif let Some(x) = y { x } else { x }\n}\n",
    });

    try declarations_expect(&.{
        .expected = "u8 u8 Some y:y2 x:x3 Some x:x1 x:x1 y:y4 x:x1 y:y2 x:x1 y:y2",
        .source = "fn f(x: u8,\ny: u8) {\nif let Some(x) = y { x }\n" ++
            "else if let Some(y) = x { x; y }\nelse if x { y } else { x; y }\n}\n",
    });

    try declarations_expect(&.{
        .expected = "u8 x:x1 x:x1 x:x1 x:x2 x:x1",
        .source = "fn f(x: u8) {\nif { x } { x } else { if let x = x {\nx } else { x } }\n}\n",
    });
}

test "a let hides an item of its block from its own end on" {
    try declarations_expect(&.{
        .expected = "f:f3 p:p1 f:f4 f:f4",
        .source = "fn p() {}\nfn a() {\nf(); fn f() {}\nlet f = p; f(); { f() } }\n",
    });

    try declarations_expect(&.{
        .expected = "f:f4 f:f3 f:f3",
        .source = "fn p() {}\nfn a() {\nlet f = f; f();\nfn f() {} f() }\n",
    });

    try declarations_expect(&.{
        .expected = "p:p1 f:f4 p:p1 f:f5",
        .source = "fn p() {}\nfn a() {\nfor f in p() {\nfn f() {} f();\nlet f = p; f() } }\n",
    });
}

test "a name bound again and again goes to the newest binding that opens before it" {
    var buffer: [fixture_token_count_max - 1]u8 = undefined;
    var fixture: Fixture = undefined;
    var random: Random = .init(0x1951);

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    for (0..32) |_| {
        const source = try rebound_source(&random, &buffer);

        try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

        for (fixture.semantic.reference_slice()) |*reference| {
            const found: ?u32 = switch (reference.resolution) {
                .bound => |index| index,
                else => null,
            };

            try std.testing.expectEqual(searched_of(&fixture.semantic, source, reference), found);
        }
    }
}

test "a name bound beside items goes to the newest local and then to the newest item" {
    var buffer: [fixture_token_count_max - 1]u8 = undefined;
    var fixture: Fixture = undefined;
    var random: Random = .init(0x2013);
    var written: [fixture_token_count_max - 1]u8 = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    for (0..32) |_| {
        const plain = try rebound_source(&random, &buffer);
        const count = std.mem.replacementSize(u8, plain, "macro_rules! ", "fn ");
        const swapped = std.mem.replace(u8, plain, "macro_rules! ", "fn ", &written);
        const named = written[0..count];
        const opened = std.mem.replace(u8, named, " { () => {} }", "() {        }", &buffer);

        assert(opened == swapped);

        const source = buffer[0..count];

        try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

        for (fixture.semantic.reference_slice()) |*reference| {
            const found: ?u32 = switch (reference.resolution) {
                .bound => |index| index,
                else => null,
            };

            try std.testing.expectEqual(settled_of(&fixture.semantic, source, reference), found);
        }
    }
}

test "a pattern binds from its own end to the end of its body" {
    try declarations_expect(&.{
        .expected = "u8 u8 Some x:x1 Some x:x3 y:y4 x:x3 y:y4 x:x1 y:y2",
        .source = "fn f(x: u8,\ny: u8) {\nif let Some(x) = x &&\nlet Some(y) = x && y { x; y }\n" ++
            "else { x; y }\n}\n",
    });
    try declarations_expect(&.{
        .expected = "u8 Some x:x1 x:x2 x:x2 Some x:x1 x:x1 x:x3",
        .source = "fn f(x: u8) {\nwhile let Some(x) = x && x { x; }\n" ++
            "let Some(x) = x else { x; return };\n" ++
            "x\n}\n",
    });
    try declarations_expect(&.{
        .expected = "u8 u8 x:x1 Some x:x4 x:x4 Some Some y:y5 x:x5 x:x5 x:x1",
        .source = "fn f(x: u8,\ny: u8) {\nmatch x {\nSome(x) if x => x,\n" ++
            "Some(y) if let Some(x) = y && x => x,\n_ => x }\n}\n",
    });
}

test "a crate path in a submodule leads to no private item of the file" {
    const held =
        "struct Held;\npub struct Shown;\nmod m {\nuse crate::{Held, Shown};\n" ++
        "use super::Held as Own;\nfn f(x: Held, y: Shown, z: Own) {}\n}\n";

    const inside = "crate super Held:Held5 Shown:Shown3 Own:Held2";
    const root = "crate super Held:Held2 Shown:Shown3 Own:Held2";

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::{Other, m};\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::other::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::other::{self, Other};\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::*;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "super " ++ inside,
        .source = "use super::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "super " ++ inside,
        .source = "use super::*;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "std crate " ++ inside,
        .source = "use std::prelude::v1::*; use crate::Other;\n" ++ held,
    });

    try declarations_expect(&.{ .expected = root, .source = "\n" ++ held });

    try declarations_expect(&.{
        .expected = "crate " ++ root,
        .source = "use crate::m::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ root,
        .source = "use crate::Held as Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "m:m4 crate " ++ root,
        .source = "use m::*; use crate::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "std crate " ++ root,
        .source = "use std::collections::*; use crate::hash_map::Entry;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "std crate " ++ root,
        .source = "use std::prelude::v1::*; use crate::Option;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "a super " ++ inside,
        .source = "use a::*; use super::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ root,
        .source = "#[cfg(a)] use crate::Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate " ++ inside,
        .source = "use crate::mac as Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate crate super Held:Held5 Shown:Shown6 Own:Held5",
        .source = "mod n {\n#[macro_export] macro_rules! mac { () => {} }\n}\n" ++
            "use crate::mac as Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "crate crate super Held:Held8 Shown:Shown6 Own:Held5",
        .source = "mod n {\nmacro_rules! mac { () => {} }\n}\nuse crate::mac as Other;\n" ++ held,
    });

    try declarations_expect(&.{
        .expected = "make crate " ++ root,
        .source = "make!(other); use crate::other::Other;\n" ++ held,
    });
}

test "an import that leaves the file or loops leads to itself" {
    try declarations_expect(&.{
        .expected = "log:log1 a:a4 std super Held:Held2 Vec:Vec3 u8 log:log1",
        .source = "use log::log;\nuse a::Held;\nuse std::vec::Vec;\n" ++
            "mod a { pub use super::Held; }\nfn f(x: Held) -> Vec<u8> { log() }\n",
    });
    try declarations_expect(&.{
        .expected = "own:own1 Other:Held2 own:own1",
        .source = "extern crate self as own;\nstruct Held;\nuse own::Held as Other;\n" ++
            "fn f(x: Other) { own::f() }\n",
    });
}

test "a glob import shadows the std prelude" {
    try resolutions_expect(&.{
        .expected = "Mine:bound1 Mine:bound1 None:maybe",
        .source = "pub enum Mine { None, Some, Other }\nuse Mine::*;\nfn g() -> Mine { None }\n",
    });

    try resolutions_expect(&.{
        .expected = "std:external u8:builtin Result:maybe drop:maybe x:bound2 println:builtin " ++
            "Own:maybe",
        .source = "use std::fmt::*;\nfn f(x: u8) -> Result { drop(x); println!(); Own::new() }\n",
    });

    try resolutions_expect(&.{
        .expected = "super:external Vec:builtin E:bound1 None:builtin vec:builtin",
        .source = "enum E { A }\nmod m {\nuse super::*;\nfn f() -> Vec<E> { None; vec![] }\n}\n",
    });

    try resolutions_expect(&.{
        .expected = "u8:builtin m:bound1 Box:builtin Result:maybe",
        .source = "mod m {\npub type Result = u8;\nstruct Box;\n}\nuse m::*;\n" ++
            "fn f(b: Box) -> Result { 1 }\n",
    });
}

test "a module without the prelude keeps the names of the language" {
    try resolutions_expect(&.{
        .expected = "u8:builtin Option:unresolved drop:unresolved x:bound2 None:unresolved " ++
            "assert:builtin vec:unresolved",
        .source = "#![no_implicit_prelude]\n" ++
            "fn f(x: u8) -> Option { drop(x); None; assert!(); vec![] }\n",
    });

    try resolutions_expect(&.{
        .expected = "drop:unresolved drop:builtin",
        .source = "mod m {\n#![no_implicit_prelude]\nmod n { fn f() { drop(1) } }\n}\n" ++
            "fn g() { drop(1) }\n",
    });

    try resolutions_expect(&.{
        .expected = "Option:builtin Vec:unresolved assert_eq:builtin println:unresolved",
        .source = "#![no_std]\nfn f() -> Option<Vec> { assert_eq!(1, 1); println!(); }\n",
    });

    try resolutions_expect(&.{
        .expected = "info:maybe println:builtin",
        .source = "#[macro_use]\nextern crate log;\nfn f() { info!(); println!(); }\n",
    });
}

test "a glob import reaches the items of a module in the same file" {
    const items = "pub struct Thing;\npub fn helper() {}\n";

    try resolutions_expect(&.{
        .expected = "super:external Thing:bound1 helper:bound2",
        .source = items ++ "mod m {\nfn t() {\nuse super::*;\nThing::make(); helper(); }\n}\n",
    });

    try resolutions_expect(&.{
        .expected = "crate:external Thing:bound1 helper:bound2 gone:maybe",
        .source = items ++ "mod m { use crate::*;\nfn t() { Thing; helper(); gone(); } }\n",
    });

    try resolutions_expect(&.{
        .expected = "super:external Thing:bound1 helper:bound2",
        .source = items ++
            "mod a { mod b { use super::super::*;\nfn t() { Thing; helper(); } } }\n",
    });

    try resolutions_expect(&.{
        .expected = "super:external std:external helper:bound2",
        .source = items ++
            "mod a { use {super::{self as up, *}, std::fmt};\nfn t() { helper(); } }\n",
    });

    try resolutions_expect(&.{
        .expected = "super:external super:external crate:external Kind:maybe helper:bound2",
        .source = items ++ "mod a { pub use super::Thing as Kind; pub use super::*; }\n" ++
            "mod b { use crate::a::*;\nfn t() { Kind; helper(); } }\n",
    });

    try resolutions_expect(&.{
        .expected = "a:bound3 Thing:maybe helper:bound2",
        .source = items ++ "mod a { pub struct Thing; }\nfn t() {\nuse a::*;\nThing; helper(); }\n",
    });

    try resolutions_expect(&.{
        .expected = "Thing:unresolved helper:unresolved t:unresolved",
        .source = items ++ "mod a { fn t() { Thing; helper(); }\nmod b { fn u() { t(); } } }\n",
    });
}

test "a name from a glob beside the scope chain keeps the item that declares it" {
    const source = "mod a { pub struct Kind; }\nuse a::*;\nfn f(kind: Kind) { Vec; }\n";
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    const offset: u32 = @intCast(std.mem.findPos(u8, source, 0, "Kind)").?);
    const name: Span = .{ .length = 4, .offset = offset };
    const index = fixture.semantic.reference_declared_named(name).?;
    const row = fixture.semantic.reference_row(index);
    const declared = fixture.semantic.at(row.declared().?);

    try std.testing.expectEqual(Resolution.maybe, row.resolution);
    try std.testing.expectEqual(null, fixture.semantic.reference_bound_named(name));
    try std.testing.expectEqual(std.mem.findPos(u8, source, 0, "Kind;"), declared.name.offset);

    const offset_vector: u32 = @intCast(std.mem.findPos(u8, source, 0, "Vec").?);
    const plain: Span = .{ .length = 3, .offset = offset_vector };

    try std.testing.expectEqual(null, fixture.semantic.reference_declared_named(plain));
}

test "a glob path that loops or leaves the file ends" {
    try resolutions_expect(&.{
        .expected = "a:bound2 a:bound2 b:maybe",
        .source = "use a::*;\nuse a::a;\nfn f() { b(); }\n",
    });

    try resolutions_expect(&.{
        .expected = "m:bound1 super:external None:maybe",
        .source = "mod m;\nuse m::*;\nuse super::*;\nfn f() { None; }\n",
    });

    try resolutions_expect(&.{
        .expected = "super:external super:external a:bound1 c:maybe",
        .source = "mod a { pub use super::b::*; }\nmod b { pub use super::a::*; }\n" ++
            "use a::*;\nfn f() { c(); }\n",
    });
}

test "std macros and the lifetimes of the language are builtin" {
    try resolutions_expect(&.{
        .expected = "'static:builtin str:builtin '_:builtin u8:builtin 'b:unresolved u8:builtin " ++
            "write:builtin own:unresolved",
        .source = "mod m {\n" ++
            "fn f<'a>(x: &'static str, y: &'_ u8, z: &'b u8) { write!(x); own!(); }\n}\n",
    });

    try resolutions_expect(&.{
        .expected = "vec:bound1 println:unresolved assert_eq:unresolved",
        .source = "macro_rules! vec { () => {} }\nfn f() { vec!(); println; assert_eq(1); }\n",
    });
}

test "a raw identifier names what the plain one names" {
    try resolutions_expect(&.{
        .expected = "Foo:bound1 r#Foo:bound1 r#Option:builtin r#try:builtin",
        .source = "struct r#Foo;\nfn a(x: Foo, y: r#Foo) -> r#Option { r#try!(x) }\n",
    });
}

test "an associated item after a qualified self is left out of references" {
    try resolutions_expect(&.{
        .expected = "u32:builtin u8:builtin Clone:builtin std:external",
        .source = "fn f() { <u32>::MAX; <u8 as Clone>::clone; ::std::f(); }\n",
    });
}

test "an import under nested groups writes its whole module path" {
    const cases = [_]struct { paths: []const []const u8, source: []const u8 }{
        .{
            .paths = &.{ "a::b", "a::d", "a::d" },
            .source = "pub use a::{b::C, d::{E, F as G}};\n",
        },
        .{
            .paths = &.{ "std::collections::hash_map", "std::collections" },
            .source = "use std::collections::{hash_map::HashMap, BTreeMap};\n",
        },
        .{
            .paths = &.{ "a", "a::b::c", "a::b::c", "e", "f" },
            .source = "use {a::{b::{self, c::{d, *}}}, e::x, f::{/* , { */ y}};\n",
        },
        .{ .paths = &.{ "a::b", "log" }, .source = "use ::a::b::c;\nextern crate log as l;\n" },
        .{ .paths = &.{ "a::b", "a", "d" }, .source = "use {::a::{b::c, e}, ::d::f};\n" },
        .{ .paths = &.{"r#use::b"}, .source = "pub(crate) use r#use::b::c;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        var buffer: [64]u8 = undefined;
        var fixture: Fixture = undefined;
        var short: [3]u8 = undefined;

        try fixture.init(&limits_fixture);
        defer fixture.deinit();

        _ = try fixture.build(case.source);

        const facts = fixture.semantic.fact_slice();
        const tokens = fixture.tokens.slice();
        const tree = &fixture.tree;

        try std.testing.expectEqual(case.paths.len, facts.len);

        for (facts, case.paths) |fact, path| {
            const specifier = fact.specifier_span().?;
            const written = specifier_write(tree, tokens, case.source, specifier, &buffer).?;

            try std.testing.expectEqualStrings(path, written);
            try std.testing.expect(std.mem.endsWith(u8, path, specifier.text(case.source)));

            if (path.len > short.len) {
                try std.testing.expectEqual(
                    null,
                    specifier_write(tree, tokens, case.source, specifier, &short),
                );
            }
        }
    }
}

test "borrowed self receiver lifetime is referenced once" {
    const source =
        \\pub struct S;
        \\
        \\impl S {
        \\    pub fn get<'a>(&'a self) -> &'a S {
        \\        self
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var lifetime_references: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "'a")) continue;

        try std.testing.expect(reference.resolution == .bound);

        lifetime_references += 1;
    }

    try std.testing.expectEqual(2, lifetime_references);
}

fn test_has_reference_at(fixture: *const Fixture, offset: u32) bool {
    assert(offset < none);

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.name.offset == offset) return true;
    }

    return false;
}

test "omitted rust name positions are classified and left out of references" {
    const source =
        \\macro_rules! sink {
        \\    ($e:expr) => { $e };
        \\}
        \\
        \\mod inner {
        \\    pub struct Entry;
        \\}
        \\
        \\trait Iter {
        \\    type Item;
        \\}
        \\
        \\struct Holder {
        \\    explicit_field: u32,
        \\    shorthand_val: u32,
        \\}
        \\
        \\#[my_attr(attr_arg)]
        \\fn work<T: Iter<Item = u32>>(h: Holder, shorthand_val: u32) -> u32 {
        \\    let _ = inner::Entry;
        \\    let built = Holder { explicit_field: 1, shorthand_val };
        \\    let Holder { explicit_field: local_copy, shorthand_val } = built;
        \\    let _ = h.explicit_field;
        \\    let _ = h.method_name();
        \\    let _ = sink!(local_copy);
        \\    local_copy + shorthand_val
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    const OmittedCase = struct {
        adjust: u32 = 0,
        expected: OmittedPosition,
        marker: []const u8,
        reference_recorded: bool,
    };

    const cases = [_]OmittedCase{
        .{ .expected = .associated_item, .marker = "Item = u32", .reference_recorded = false },
        .{ .expected = .attribute_path, .marker = "my_attr(", .reference_recorded = false },
        .{ .expected = .attribute_path, .marker = "attr_arg)", .reference_recorded = false },
        .{
            .adjust = 2,
            .expected = .path_tail,
            .marker = "::Entry;",
            .reference_recorded = false,
        },
        .{
            .expected = .struct_literal_field,
            .marker = "explicit_field: 1",
            .reference_recorded = false,
        },
        .{
            .expected = .shorthand_field,
            .marker = "shorthand_val };",
            .reference_recorded = true,
        },
        .{
            .expected = .pattern_field,
            .marker = "explicit_field: local_copy",
            .reference_recorded = false,
        },
        .{
            .expected = .pattern_field,
            .marker = "shorthand_val } = built",
            .reference_recorded = false,
        },
        .{ .expected = .member_access, .marker = "explicit_field;", .reference_recorded = false },
        .{ .expected = .member_access, .marker = "method_name()", .reference_recorded = false },
        .{ .expected = .macro_tokens, .marker = "local_copy);", .reference_recorded = false },
    };

    for (cases) |case| {
        const offset: u32 = @intCast(std.mem.find(u8, source, case.marker).? + case.adjust);

        try std.testing.expectEqual(
            @as(?OmittedPosition, case.expected),
            omitted_position(&fixture.tree, fixture.tokens.slice(), offset),
        );
        try std.testing.expectEqual(
            case.reference_recorded,
            test_has_reference_at(&fixture, offset),
        );
    }

    const shorthand_offset: u32 = @intCast(std.mem.find(u8, source, "shorthand_val };").?);

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.name.offset != shorthand_offset) continue;

        const bound = fixture.semantic.at(reference.resolution.bound);

        try std.testing.expectEqual(Rules.BindingKind.parameter, bound.kind);
    }

    const kept_markers = [_][]const u8{
        "Iter<Item",
        "inner::Entry",
        "Holder { explicit_field: 1",
        "local_copy +",
        "sink!(local_copy)",
    };

    for (kept_markers) |marker| {
        const offset: u32 = @intCast(std.mem.find(u8, source, marker).?);

        try std.testing.expectEqual(
            @as(?OmittedPosition, null),
            omitted_position(&fixture.tree, fixture.tokens.slice(), offset),
        );
        try std.testing.expect(test_has_reference_at(&fixture, offset));
    }
}

test "lifetime parameter outlives bounds record bound references" {
    const source =
        \\pub struct Pair<'a: 'b, 'b> {
        \\    first: &'a u8,
        \\    second: &'b u8,
        \\}
        \\
        \\impl<'a> Pair<'a, 'a> {
        \\    pub fn shrink<'b: 'a>(&'b self) -> &'a u8 {
        \\        self.first
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    const forward_bound: u32 = @intCast(std.mem.find(u8, source, "'b, 'b").?);
    const outer_bound: u32 = @intCast(std.mem.find(u8, source, "'a>(&'b").?);
    const parameter_b: u32 = @intCast(std.mem.find(u8, source, "'b> {").?);
    const implementation_a: u32 = @intCast(std.mem.find(u8, source, "'a> Pair").?);
    var saw_forward = false;
    var saw_outer = false;

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.name.offset == forward_bound) {
            const bound = fixture.semantic.at(reference.resolution.bound);

            try std.testing.expectEqual(parameter_b, bound.name.offset);

            saw_forward = true;
        } else if (reference.name.offset == outer_bound) {
            const bound = fixture.semantic.at(reference.resolution.bound);

            try std.testing.expectEqual(implementation_a, bound.name.offset);

            saw_outer = true;
        } else {}
    }

    try std.testing.expect(saw_forward);
    try std.testing.expect(saw_outer);
}

const generics_bindings = [_][]const u8{
    "Struct Holder scope 0 from 0",
    "TypeParameter T scope 1 from 0",
    "Field field scope 1 from 0",
    "Struct Other scope 0 from 0",
    "TypeParameter T scope 2 from 0",
    "Field field scope 2 from 0",
    "TypeParameter T scope 3 from 0",
    "AssociatedFunction new scope 3 from 0",
    "Parameter field scope 4 from 0",
    "Trait Speak scope 0 from 0",
    "Lifetime 'a scope 6 from 0",
    "TypeParameter T scope 6 from 0",
    "AssociatedFunction speak scope 6 from 0",
    "Parameter self scope 7 from 0",
    "Parameter held scope 7 from 0",
    "Function work scope 0 from 0",
    "Lifetime 'a scope 8 from 0",
    "TypeParameter T scope 8 from 0",
    "ConstParameter N scope 8 from 0",
    "Parameter one scope 8 from 0",
    "Parameter two scope 8 from 0",
    "Local held scope 9 from 317",
    "TypeAlias Pair scope 0 from 0",
    "Lifetime 'a scope 10 from 0",
    "TypeParameter T scope 10 from 0",
};

const generics_facts = [_][]const u8{};

const generics_references = [_][]const u8{
    "T Type Bound(1) scope 1",
    "T Type Bound(4) scope 2",
    "Holder Type Bound(0) scope 3",
    "T Type Bound(6) scope 3",
    "T Type Bound(6) scope 4",
    "Self Type Builtin scope 4",
    "Holder Type Bound(0) scope 5",
    "field Value Bound(8) scope 5",
    "'a Lifetime Bound(10) scope 7",
    "T Type Bound(11) scope 7",
    "T Type Bound(11) scope 7",
    "Speak Type Bound(9) scope 8",
    "'a Lifetime Bound(16) scope 8",
    "usize Type Builtin scope 8",
    "usize Type Builtin scope 8",
    "T Type Bound(17) scope 8",
    "'a Lifetime Bound(16) scope 8",
    "str Type Builtin scope 8",
    "usize Type Builtin scope 8",
    "N Value Bound(18) scope 9",
    "one Value Bound(19) scope 9",
    "held Value Bound(21) scope 9",
    "two Value Bound(20) scope 9",
    "'a Lifetime Bound(23) scope 10",
    "T Type Bound(24) scope 10",
    "T Type Bound(24) scope 10",
};

const generics_scopes = [_][]const u8{
    "Module none",
    "Item under 0",
    "Item under 0",
    "Item under 0",
    "Function under 3",
    "Block under 4",
    "Item under 0",
    "Function under 6",
    "Function under 0",
    "Block under 8",
    "Item under 0",
};

const items_bindings = [_][]const u8{
    "Const TOP scope 0 from 0",
    "Static NAME scope 0 from 0",
    "Struct Holder scope 0 from 0",
    "Field field scope 1 from 0",
    "Struct Wrapper scope 0 from 0",
    "Enum Shade scope 0 from 0",
    "Variant Light scope 3 from 0",
    "Variant Dark scope 3 from 0",
    "Union Bits scope 0 from 0",
    "Field one scope 4 from 0",
    "Trait Speak scope 0 from 0",
    "AssociatedConst LOUD scope 5 from 0",
    "AssociatedType Out scope 5 from 0",
    "AssociatedFunction speak scope 5 from 0",
    "Parameter self scope 6 from 0",
    "AssociatedConst LOUD scope 7 from 0",
    "AssociatedType Out scope 7 from 0",
    "AssociatedFunction speak scope 7 from 0",
    "Parameter self scope 8 from 0",
    "TypeAlias Alias scope 0 from 0",
    "Module inner scope 0 from 0",
    "Const SIZE scope 11 from 0",
    "Function size scope 11 from 0",
    "Const SIZE scope 0 from 0",
    "Function build scope 0 from 0",
};

const items_facts = [_][]const u8{};

const items_references = [_][]const u8{
    "usize Type Builtin scope 0",
    "SIZE Value Bound(23) scope 0",
    "str Type Builtin scope 0",
    "usize Type Builtin scope 1",
    "usize Type Builtin scope 2",
    "u8 Type Builtin scope 3",
    "u8 Type Builtin scope 4",
    "bool Type Builtin scope 5",
    "Self Type Builtin scope 6",
    "Speak Type Bound(10) scope 7",
    "Holder Type Bound(2) scope 7",
    "bool Type Builtin scope 7",
    "usize Type Builtin scope 7",
    "Self Type Builtin scope 8",
    "self Value Bound(18) scope 9",
    "Holder Type Bound(2) scope 10",
    "usize Type Builtin scope 11",
    "usize Type Builtin scope 12",
    "SIZE Value Bound(21) scope 13",
    "usize Type Builtin scope 0",
    "Wrapper Type Bound(4) scope 14",
    "Wrapper Value Bound(4) scope 15",
    "TOP Value Bound(0) scope 15",
};

const items_scopes = [_][]const u8{
    "Module none",
    "Item under 0",
    "Item under 0",
    "Item under 0",
    "Item under 0",
    "Item under 0",
    "Function under 5",
    "Item under 0",
    "Function under 7",
    "Block under 8",
    "Item under 0",
    "Module under 0",
    "Function under 11",
    "Block under 12",
    "Function under 0",
    "Block under 14",
};

const labels_bindings = [_][]const u8{
    "Function run scope 0 from 0",
    "Parameter limit scope 1 from 0",
    "Local held scope 2 from 53",
    "Label 'outer scope 3 from 0",
    "Label 'inner scope 5 from 0",
    "Local item scope 8 from 127",
};

const labels_facts = [_][]const u8{};

const labels_references = [_][]const u8{
    "usize Type Builtin scope 1",
    "usize Type Builtin scope 1",
    "held Value Bound(2) scope 5",
    "limit Value Bound(1) scope 5",
    "limit Value Bound(1) scope 7",
    "item Value Bound(5) scope 9",
    "'outer Label Bound(3) scope 10",
    "item Value Bound(5) scope 11",
    "'inner Label Bound(4) scope 12",
    "held Value Bound(2) scope 6 store",
    "held Value Bound(2) scope 2",
};

const labels_scopes = [_][]const u8{
    "Module none",
    "Function under 0",
    "Block under 1",
    "Block under 2",
    "Block under 3",
    "Block under 4",
    "Block under 5",
    "Block under 6",
    "Block under 7",
    "Block under 8",
    "Block under 9",
    "Block under 8",
    "Block under 11",
};

const locals_bindings = [_][]const u8{
    "Function run scope 0 from 0",
    "Parameter one scope 1 from 0",
    "Parameter two scope 1 from 0",
    "Local held scope 2 from 61",
    "Local held scope 2 from 88",
    "Local left scope 2 from 125",
    "Local right scope 2 from 125",
    "Local left scope 3 from 158",
    "Function shadow scope 0 from 0",
    "Local held scope 5 from 230",
    "Local held scope 5 from 251",
    "Function guarded scope 0 from 0",
    "Parameter value scope 6 from 0",
    "Local found scope 7 from 368",
    "Local inner scope 9 from 400",
    "Local one scope 11 from 475",
    "Function walked scope 0 from 0",
    "Parameter items scope 13 from 0",
    "Local total scope 14 from 572",
    "Local item scope 16 from 582",
    "Function closed scope 0 from 0",
    "Parameter one scope 17 from 0",
    "Local held scope 18 from 717",
    "Parameter two scope 19 from 0",
};

const locals_facts = [_][]const u8{};

const locals_references = [_][]const u8{
    "usize Type Builtin scope 1",
    "usize Type Builtin scope 1",
    "usize Type Builtin scope 1",
    "one Value Bound(1) scope 2",
    "held Value Bound(3) scope 2",
    "two Value Bound(2) scope 2",
    "held Value Bound(4) scope 2",
    "one Value Bound(1) scope 2",
    "right Value Bound(6) scope 3",
    "left Value Bound(7) scope 3",
    "usize Type Builtin scope 4",
    "held Value Bound(9) scope 5",
    "held Value Bound(10) scope 5",
    "Option Type Builtin scope 6",
    "usize Type Builtin scope 6",
    "usize Type Builtin scope 6",
    "Some Value Builtin scope 7",
    "value Value Bound(12) scope 7",
    "Some Value Builtin scope 9",
    "value Value Bound(12) scope 9",
    "inner Value Bound(14) scope 10",
    "found Value Bound(13) scope 10",
    "value Value Bound(12) scope 7",
    "Some Value Builtin scope 11",
    "one Value Bound(15) scope 11",
    "None Value Builtin scope 12",
    "usize Type Builtin scope 13",
    "usize Type Builtin scope 13",
    "items Value Bound(17) scope 15",
    "total Value Bound(18) scope 16 store",
    "item Value Bound(19) scope 16",
    "total Value Bound(18) scope 14",
    "usize Type Builtin scope 17",
    "usize Type Builtin scope 17",
    "usize Type Builtin scope 19",
    "one Value Bound(21) scope 19",
    "two Value Bound(23) scope 19",
    "held Value Bound(22) scope 18",
};

const locals_scopes = [_][]const u8{
    "Module none",
    "Function under 0",
    "Block under 1",
    "Block under 2",
    "Function under 0",
    "Block under 4",
    "Function under 0",
    "Block under 6",
    "Block under 7",
    "Block under 7",
    "Block under 9",
    "Block under 7",
    "Block under 7",
    "Function under 0",
    "Block under 13",
    "Block under 14",
    "Block under 15",
    "Function under 0",
    "Block under 17",
    "Function under 18",
};

const macros_bindings = [_][]const u8{
    "Macro shout scope 0 from 51",
    "Function run scope 0 from 0",
    "Function early scope 0 from 0",
    "Macro whisper scope 0 from 182",
};

const macros_facts = [_][]const u8{};

const macros_references = [_][]const u8{
    "usize Type Builtin scope 1",
    "shout Macro Bound(0) scope 2",
    "usize Type Builtin scope 3",
    "whisper Macro Unresolved scope 4",
};

const macros_scopes = [_][]const u8{
    "Module none",
    "Function under 0",
    "Block under 1",
    "Function under 0",
    "Block under 3",
};

const paths_bindings = [_][]const u8{
    "Struct Holder scope 0 from 0",
    "Field field scope 1 from 0",
    "Function run scope 0 from 0",
    "Local held scope 3 from 92",
    "Function reach scope 0 from 0",
    "Function stored scope 0 from 0",
    "Parameter held scope 6 from 0",
};

const paths_facts = [_][]const u8{};

const paths_references = [_][]const u8{
    "usize Type Builtin scope 1",
    "usize Type Builtin scope 2",
    "Holder Type Bound(0) scope 3",
    "held Value Bound(3) scope 3",
    "usize Type Builtin scope 4",
    "crate Type External scope 5",
    "super Type External scope 5",
    "std Type External scope 5",
    "usize Type Builtin scope 5",
    "missing Value Unresolved scope 5",
    "usize Type Builtin scope 6",
    "usize Type Builtin scope 6",
    "held Value Bound(6) scope 7 store",
    "held Value Bound(6) scope 7",
};

const paths_scopes = [_][]const u8{
    "Module none",
    "Item under 0",
    "Function under 0",
    "Block under 2",
    "Function under 0",
    "Block under 4",
    "Function under 0",
    "Block under 6",
};

const uses_bindings = [_][]const u8{
    "Import HashMap scope 0 from 0",
    "Import Load scope 0 from 0",
    "Import Write scope 0 from 0",
    "Import swap scope 0 from 0",
    "Import Held scope 0 from 0",
    "Import Kept scope 0 from 0",
    "Import serde scope 0 from 0",
    "Module inner scope 0 from 0",
    "Struct Held scope 1 from 0",
    "Struct Kept scope 1 from 0",
    "Function run scope 0 from 0",
    "Parameter map scope 4 from 0",
    "Parameter sink scope 4 from 0",
    "Parameter held scope 4 from 0",
    "Function maybe scope 0 from 0",
};

const uses_facts = [_][]const u8{
    "ImportNamed HashMap HashMap std::collections",
    "ImportNamed Load Read std::io",
    "ImportNamed Write Write std::io",
    "ImportNamespace . . std::fmt",
    "Reexport swap swap std::mem",
    "ImportNamed Held Held crate::inner",
    "ImportNamed Kept Kept self::inner",
    "ImportNamed serde serde serde",
};

const uses_references = [_][]const u8{
    "std Type External scope 0",
    "std Type External scope 0",
    "std Type External scope 0",
    "std Type External scope 0",
    "crate Type External scope 0",
    "self Type External scope 0",
    "HashMap Type Bound(0) scope 4",
    "Write Type Bound(2) scope 4",
    "Held Type Bound(4) scope 4",
    "Load Type Bound(1) scope 4",
    "swap Value Bound(3) scope 5",
    "map Value Bound(11) scope 5",
    "sink Value Bound(12) scope 5",
    "Kept Value Bound(5) scope 5",
    "usize Type Builtin scope 6",
    "unknown Value Maybe scope 7",
};

const uses_scopes = [_][]const u8{
    "Module none glob",
    "Module under 0",
    "Item under 1",
    "Item under 1",
    "Function under 0",
    "Block under 4",
    "Function under 0",
    "Block under 6",
};

const generics_source =
    \\struct Holder<T> {
    \\    field: T,
    \\}
    \\
    \\struct Other<T> {
    \\    field: T,
    \\}
    \\
    \\impl<T> Holder<T> {
    \\    fn new(field: T) -> Self {
    \\        Holder { field }
    \\    }
    \\}
    \\
    \\trait Speak<'a, T> {
    \\    fn speak(&'a self, held: T) -> T;
    \\}
    \\
    \\fn work<'a, T: Speak<'a, usize>, const N: usize>(one: T, two: &'a str) -> usize {
    \\    let held = N;
    \\
    \\    one.speak(held);
    \\
    \\    two.len()
    \\}
    \\
    \\type Pair<'a, T> = (&'a T, T);
    \\
;

const items_source =
    \\const TOP: usize = SIZE;
    \\
    \\static NAME: &str = "scylla";
    \\
    \\struct Holder {
    \\    field: usize,
    \\}
    \\
    \\struct Wrapper(usize);
    \\
    \\enum Shade {
    \\    Light,
    \\    Dark(u8),
    \\}
    \\
    \\union Bits {
    \\    one: u8,
    \\}
    \\
    \\trait Speak {
    \\    const LOUD: bool;
    \\
    \\    type Out;
    \\
    \\    fn speak(&self) -> Self::Out;
    \\}
    \\
    \\impl Speak for Holder {
    \\    const LOUD: bool = true;
    \\
    \\    type Out = usize;
    \\
    \\    fn speak(&self) -> Self::Out {
    \\        self.field
    \\    }
    \\}
    \\
    \\type Alias = Holder;
    \\
    \\mod inner {
    \\    pub const SIZE: usize = 4;
    \\
    \\    pub fn size() -> usize {
    \\        SIZE
    \\    }
    \\}
    \\
    \\const SIZE: usize = 8;
    \\
    \\fn build() -> Wrapper {
    \\    Wrapper(TOP)
    \\}
    \\
;

const labels_source =
    \\fn run(limit: usize) -> usize {
    \\    let mut held = 0;
    \\
    \\    'outer: loop {
    \\        'inner: while held < limit {
    \\            for item in 0..limit {
    \\                if item > 2 {
    \\                    break 'outer;
    \\                }
    \\
    \\                if item > 1 {
    \\                    continue 'inner;
    \\                }
    \\            }
    \\
    \\            held += 1;
    \\        }
    \\
    \\        break;
    \\    }
    \\
    \\    held
    \\}
    \\
;

const locals_source =
    \\fn run(one: usize, two: usize) -> usize {
    \\    let held = one;
    \\    let held = held + two;
    \\    let (left, right) = (held, one);
    \\
    \\    {
    \\        let left = right;
    \\
    \\        return left;
    \\    }
    \\}
    \\
    \\fn shadow() -> usize {
    \\    let held = 1;
    \\    let held = held;
    \\
    \\    held
    \\}
    \\
    \\fn guarded(value: Option<usize>) -> usize {
    \\    let Some(found) = value else {
    \\        return 0;
    \\    };
    \\
    \\    if let Some(inner) = value {
    \\        return inner + found;
    \\    }
    \\
    \\    match value {
    \\        Some(one) => one,
    \\        None => 0,
    \\    }
    \\}
    \\
    \\fn walked(items: &[usize]) -> usize {
    \\    let mut total = 0;
    \\
    \\    for item in items {
    \\        total += item;
    \\    }
    \\
    \\    total
    \\}
    \\
    \\fn closed(one: usize) -> usize {
    \\    let held = move |two: usize| one + two;
    \\
    \\    held(1)
    \\}
    \\
;

const macros_source =
    \\macro_rules! shout {
    \\    () => {
    \\        1
    \\    };
    \\}
    \\
    \\fn run() -> usize {
    \\    shout!()
    \\}
    \\
    \\fn early() -> usize {
    \\    whisper!()
    \\}
    \\
    \\macro_rules! whisper {
    \\    () => {
    \\        0
    \\    };
    \\}
    \\
;

const paths_source =
    \\struct Holder {
    \\    field: usize,
    \\}
    \\
    \\fn run() -> usize {
    \\    let held = Holder { field: 1 };
    \\
    \\    held.field
    \\}
    \\
    \\fn reach() -> usize {
    \\    crate::run();
    \\    super::run();
    \\    std::mem::size_of::<usize>();
    \\
    \\    missing()
    \\}
    \\
    \\fn stored(mut held: usize) -> usize {
    \\    held = 2;
    \\
    \\    held
    \\}
    \\
;

const uses_source =
    \\use std::collections::HashMap;
    \\use std::io::{Read as Load, Write};
    \\use std::fmt::*;
    \\pub use std::mem::swap;
    \\use crate::inner::Held;
    \\use self::inner::Kept;
    \\
    \\extern crate serde;
    \\
    \\mod inner {
    \\    pub struct Held;
    \\
    \\    pub struct Kept;
    \\}
    \\
    \\fn run(map: HashMap, sink: Write, held: Held) -> Load {
    \\    swap(map, sink);
    \\
    \\    Kept
    \\}
    \\
    \\fn maybe() -> usize {
    \\    unknown()
    \\}
    \\
;

const bare_call_source =
    \\fn helper(a: u32) -> u32 { a }
    \\
    \\struct S;
    \\
    \\impl S {
    \\    fn helper(&self, a: u32) -> u32 {
    \\        helper(a)
    \\    }
    \\}
    \\
;
