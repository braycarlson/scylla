const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const binding_module = @import("binding.zig");
const Category = @import("category.zig").Category;
const CheckError = @import("python.zig").check.CheckError;
const CheckWarning = @import("python.zig").check.CheckWarning;
const CompileError = @import("zig.zig").astgen.CompileError;
const CompileErrorNote = @import("zig.zig").astgen.Note;
const Dialect = @import("javascript.zig").dialect.Dialect;
const Goal = @import("javascript.zig").Goal;
const javascript_dialect = @import("javascript.zig").dialect;
const EventsType = @import("tree.zig").EventsType;
const Facts = @import("fact.zig").Facts;
const fact_module = @import("fact.zig");
const frame_depth_max = @import("tree.zig").frame_depth_max;
const IndexType = @import("tree.zig").IndexType;
const Language = @import("language.zig").Language;
const MemberChains = @import("calls.zig").MemberChains;
const NamespacePaths = @import("calls.zig").NamespacePaths;
const stdlib = @import("python.zig").stdlib;
const Span = @import("../stdx.zig").bounded.Span;
const StaticAllocator = @import("../stdx.zig").StaticAllocator;
const Structure = @import("tree.zig").Structure;
const SourceType = @import("language.zig").SourceType;
const diagnostic_module = @import("diagnostic.zig");
const Token = @import("token.zig");
const Tokens = @import("tokens.zig");
const TreeType = @import("tree.zig").TreeType;
const View = @import("view.zig").View;
const check_order = @import("python.zig").check_order;
const warning_reach = @import("python.zig").warning_reach;
const check_with_warnings = @import("python.zig").check.check_with_warnings;
const TypeNames = @import("calls.zig").TypeNames;
const child_count_max = @import("view.zig").child_count_max;
const css = @import("grammars.zig").css;
const go = @import("grammars.zig").go;
const javascript = @import("grammars.zig").javascript;
const javascript_lex = @import("javascript.zig").lex;
const javascript_property_key = @import("javascript.zig").property_key;
const javascript_relex = @import("javascript.zig").relex;
const lex_into = @import("raw.zig").lex_into;
const markup_facts = @import("markup.zig").facts;
const markup_module = @import("markup.zig");
const odin = @import("grammars.zig").odin;
const odin_parse_error = @import("odin.zig").parse_error;
const python = @import("grammars.zig").python;
const raw_of = @import("raw.zig").raw_of;
const reference_count_max = @import("semantic.zig").reference_count_max;
const rust = @import("grammars.zig").rust;
const scan = @import("../text.zig").scan;
const zig = @import("grammars.zig").zig;
const zig_parse_error = @import("zig.zig").parse_error;

pub const Front = struct {
    builds: u32,
    flavor: SourceType.Flavor,
    language: Language,
    member_chains: ?MemberChains,
    namespace_paths: ?NamespacePaths,
    outcome: ?Structure,
    source: []const u8,
    tables: Tables,
    type_names: ?TypeNames,

    pub const CapacityError = error{
        BindingsExhausted,
        ChecksExhausted,
        DepthExceeded,
        DiagnosticsExhausted,
        EventsExhausted,
        FactsExhausted,
        NodesExhausted,
        ReferencesExhausted,
        ScopesExhausted,
        TagsExhausted,
        TokensExhausted,
    };

    pub const Error = CapacityError;
    pub const Bindings = binding_module.Bindings;
    pub const Diagnostic = diagnostic_module.Diagnostic;
    pub const Fact = fact_module.Fact;
    pub const Outcome = Structure;

    pub const Capacity = struct {
        diagnostic_count_max: u32,
        event_count_max: u32,
        node_count_max: u32,
        semantic: ?Semantic,
        tag_count_max: u32,
        token_count_max: u32,

        pub const Semantic = struct {
            binding_count_max: u32,
            fact_count_max: u32,
            reference_count_max: u32,
            scope_count_max: u32,
        };
    };

    pub const Options = struct {
        globals: []const []const u8 = &.{},
        javascript_fallback_goal: Goal = .script,
        javascript_goal: ?Goal = null,
        python_package_init: bool = false,
        python_version: PythonVersion = .py310,
        rust_edition: rust.Edition = .default,
        vocabulary: markup_module.Vocabulary = .empty,

        pub const PythonVersion = stdlib.PythonVersion;

        pub fn with_javascript_path(options: *const Options, io: std.Io, path: []const u8) Options {
            assert(path.len > 0);
            assert(path.len <= std.math.maxInt(u32));

            const package_goal = javascript_dialect.package_goal_for_path(io, path);
            var next = options.*;

            next.javascript_fallback_goal = package_goal.fallback;
            next.javascript_goal = package_goal.goal;

            return next;
        }
    };

    pub const Scratch = struct {
        css: ?*ParseType(css),
        go: ?*ParseType(go),
        javascript: ?*ParseType(javascript),
        odin: ?*ParseType(odin),
        python: ?*ParseType(python),
        python_annotation: ?*PythonAnnotation,
        python_names: ?*PythonNames,
        rust: ?*ParseType(rust),
        zig: ?*ParseType(zig),
        zig_astgen: ?*ZigAstgen,

        const field_names = @typeInfo(Scratch).@"struct".field_names;
        const field_types = @typeInfo(Scratch).@"struct".field_types;

        fn HeldType(comptime Field: type) type {
            comptime assert(@typeInfo(Field) == .optional);
            comptime assert(@typeInfo(@typeInfo(Field).optional.child) == .pointer);

            return @typeInfo(@typeInfo(Field).optional.child).pointer.child;
        }

        pub fn init(
            scratch: *Scratch,
            gpa: std.mem.Allocator,
            capacity: *const Capacity,
            languages: std.EnumSet(Language),
        ) std.mem.Allocator.Error!void {
            assert(capacity.event_count_max > 0);
            assert(languages.count() > 0);

            inline for (field_names) |name| @field(scratch, name) = null;
            errdefer scratch.deinit(gpa);

            inline for (field_names, field_types) |name, Field| {
                if (wants(capacity, languages, name)) {
                    const held = try StaticAllocator.create(HeldType(Field), gpa);
                    errdefer StaticAllocator.destroy(HeldType(Field), gpa, held);

                    try held.init(gpa, capacity);

                    @field(scratch, name) = held;
                }
            }

            inline for (field_names) |name| {
                assert(wants(capacity, languages, name) == (@field(scratch, name) != null));
            }
        }

        pub fn deinit(scratch: *Scratch, gpa: std.mem.Allocator) void {
            inline for (field_names) |name| {
                if (@field(scratch, name)) |held| {
                    held.deinit(gpa);
                    StaticAllocator.destroy(@TypeOf(held.*), gpa, held);
                }
            }

            scratch.* = undefined;
        }

        fn wants(
            capacity: *const Capacity,
            languages: std.EnumSet(Language),
            comptime name: []const u8,
        ) bool {
            assert(name.len <= std.math.maxInt(u32));
            if (languages.count() == 0) return false;

            const language = comptime language_of(name);

            comptime assert(@hasField(Scratch, name));

            if (comptime is_semantic(name)) {
                if (capacity.semantic == null) return false;
            }

            if (language == .javascript) {
                return languages.contains(.javascript) or languages.contains(.typescript);
            }

            return languages.contains(language);
        }

        fn is_semantic(comptime name: []const u8) bool {
            comptime assert(@hasField(Scratch, name));

            if (comptime std.mem.eql(u8, name, "python_annotation")) return true;
            if (comptime std.mem.eql(u8, name, "python_names")) return true;
            if (comptime std.mem.eql(u8, name, "zig_astgen")) return true;
            return false;
        }

        fn language_of(comptime name: []const u8) Language {
            comptime assert(@hasField(Scratch, name));
            comptime assert(name.len > 0);

            if (comptime std.mem.eql(u8, name, "zig_astgen")) return .zig;
            if (comptime is_semantic(name)) return .python;
            return @field(Language, name);
        }
    };

    fn capacity_checked(outcome: Structure) Error!void {
        if (outcome == .too_deep) return error.DepthExceeded;

        return switch (outcome) {
            .complete => {},
            .too_deep => error.DepthExceeded,
            .truncated => |resource| switch (resource) {
                .bindings => error.BindingsExhausted,
                .checks => error.ChecksExhausted,
                .diagnostics => error.DiagnosticsExhausted,
                .events => error.EventsExhausted,
                .facts => error.FactsExhausted,
                .lines => unreachable,
                .nodes => error.NodesExhausted,
                .references => error.ReferencesExhausted,
                .scopes => error.ScopesExhausted,
                .tags => error.TagsExhausted,
                .tokens => error.TokensExhausted,
            },
        };
    }

    fn complete(front: *const Front) bool {
        const outcome = front.outcome orelse return false;

        if (outcome == .complete) assert(front.builds > 0);

        return outcome == .complete;
    }

    fn keeps_errors(front: *const Front) bool {
        const outcome = front.outcome orelse return false;

        return switch (outcome) {
            .complete => true,
            .too_deep => false,
            .truncated => |resource| switch (resource) {
                .checks, .diagnostics => true,
                else => false,
            },
        };
    }

    fn markup_tables(front: *const Front) ?*const MarkupTables {
        switch (front.tables) {
            .markup => |*tables| {
                assert(front.language == .markup);
                assert(tables.document.tokens().len <= tables.document.lexed.capacity());

                return tables;
            },
            else => {
                assert(front.language != .markup);

                return null;
            },
        }
    }

    fn resolved(front: *const Front) bool {
        assert(front.tables_match());

        return switch (front.tables) {
            .markup => |*tables| tables.facts != null,
            inline else => |*tables| tables.semantic != null,
        };
    }

    fn tables_match(front: *const Front) bool {
        return front.tables == front.language;
    }

    fn view_before(front: *const Front, bounds: struct { node: u32, offset: u32 }) bool {
        assert(bounds.node < std.math.maxInt(u32));

        const held = front.view(bounds.node) orelse return false;

        assert(held.index() == bounds.node);

        assert(bounds.node < front.node_count());

        return held.span().offset < bounds.offset;
    }

    fn view_partition(front: *const Front, positions: []const u32, offset: u32) u32 {
        assert(positions.len <= std.math.maxInt(u32));
        assert(offset < std.math.maxInt(u32));

        var size: u32 = @intCast(positions.len);
        var base: u32 = 0;

        if (size == 0) return 0;

        for (0..64) |_| {
            if (size <= 1) break;

            const half = @divFloor(size, 2);
            const middle = base + half;

            if (front.view_before(.{ .node = positions[middle], .offset = offset })) base = middle;

            size -= half;
        }

        assert(size == 1);
        assert(base < positions.len);

        return base + @intFromBool(
            front.view_before(.{ .node = positions[base], .offset = offset }),
        );
    }

    pub fn init(
        front: *Front,
        gpa: std.mem.Allocator,
        capacity: *const Capacity,
        language: Language,
    ) std.mem.Allocator.Error!void {
        assert(capacity.node_count_max > 0);
        assert(capacity.node_count_max <= child_count_max);
        assert(capacity.token_count_max > 0);

        if (capacity.semantic) |semantic| {
            assert(semantic.reference_count_max <= reference_count_max);
        }

        front.builds = 0;
        front.flavor = .plain;
        front.language = language;
        front.outcome = null;
        front.source = &.{};

        front.member_chains = if (MemberChains.count_max_of(capacity, language)) |count_max|
            try .init(gpa, count_max)
        else
            null;

        errdefer if (front.member_chains) |*chains| chains.deinit(gpa);

        front.namespace_paths = if (NamespacePaths.count_max_of(capacity, language)) |count_max|
            try .init(gpa, count_max)
        else
            null;

        errdefer if (front.namespace_paths) |*paths| paths.deinit(gpa);

        front.type_names = if (TypeNames.count_max_of(capacity, language)) |count_max|
            try .init(gpa, count_max)
        else
            null;

        errdefer if (front.type_names) |*names| names.deinit(gpa);

        switch (language) {
            inline else => |tag| {
                front.tables = @unionInit(Tables, @tagName(tag), undefined);

                try @field(front.tables, @tagName(tag)).init(gpa, capacity);
            },
        }

        assert(front.node_count() == 0);
        assert(front.tables == language);
    }

    pub fn deinit(front: *Front, gpa: std.mem.Allocator) void {
        if (front.outcome != null) assert(front.builds > 0);
        assert(front.tables_match());

        switch (front.tables) {
            inline else => |*held| held.deinit(gpa),
        }

        if (front.type_names) |*names| names.deinit(gpa);
        if (front.namespace_paths) |*paths| paths.deinit(gpa);
        if (front.member_chains) |*chains| chains.deinit(gpa);

        front.* = undefined;
    }

    pub fn parse(
        front: *Front,
        scratch: *Scratch,
        source_type: SourceType,
        source: []const u8,
        options: *const Options,
    ) Error!void {
        assert(source_type.language == front.language);
        assert(source_type.valid());
        assert(source.len <= std.math.maxInt(u32));

        front.builds +%= 1;

        front.tables.clear();
        if (front.member_chains) |*chains| chains.clear();
        if (front.namespace_paths) |*paths| paths.clear();
        if (front.type_names) |*names| names.clear();
        front.flavor = source_type.flavor;
        front.source = source;

        const outcome: Structure = switch (front.tables) {
            .css => |*held| build_css(source, held, scratch),
            .markup => |*held| build_markup(source, held, options),
            .go => |*held| build_go(source, held, scratch, options.globals),
            .javascript => |*held| build_javascript(source, held, scratch, &.{
                .dialect = .javascript,
                .fallback_goal = options.javascript_fallback_goal,
                .flavor = front.flavor,
                .globals = options.globals,
                .goal = options.javascript_goal,
            }),
            .typescript => |*held| build_javascript(source, held, scratch, &.{
                .dialect = if (front.flavor == .tsx) .tsx else .typescript,
                .fallback_goal = options.javascript_fallback_goal,
                .flavor = front.flavor,
                .globals = options.globals,
                .goal = options.javascript_goal,
            }),
            .odin => |*held| build_odin(source, held, scratch, options.globals),
            .python => |*held| build_python(source, held, scratch, options, front.flavor),
            .rust => |*held| build_rust(source, held, scratch, options),
            .zig => |*held| build_zig(source, held, scratch, options.globals, front.flavor),
        };

        front.outcome = outcome;

        switch (outcome) {
            .complete => {
                front.tables.index_build();
                if (front.namespace_paths) |*paths| paths.build(front);
                if (front.type_names) |*names| names.build(front);
                if (front.member_chains) |*chains| chains.build(front);
            },
            .too_deep => if (!front.tables.keeps_partial()) front.tables.clear(),
            .truncated => |resource| if (!front.tables.keeps_partial()) {
                switch (resource) {
                    .checks, .diagnostics => front.tables.clear_for_errors(),
                    else => front.tables.clear(),
                }
            },
        }

        if (outcome != .complete) assert(front.bindings().count() == 0);

        if (front.markup_tables()) |held| {
            if (held.lex == .truncated) assert(outcome == .truncated);
        }

        return capacity_checked(outcome);
    }

    pub fn bindings(front: *const Front) Bindings {
        if (!front.complete()) return .empty;
        if (!front.resolved()) return .empty;

        const held: Bindings = switch (front.tables) {
            .css, .markup => .empty,
            .go => |*tables| .{ .go = &tables.semantic.? },
            .javascript => |*tables| .{ .javascript = &tables.semantic.? },
            .typescript => |*tables| .{ .javascript = &tables.semantic.? },
            .odin => |*tables| .{ .odin = &tables.semantic.? },
            .python => |*tables| .{ .python = &tables.semantic.? },
            .rust => |*tables| .{ .rust = &tables.semantic.? },
            .zig => |*tables| .{ .zig = &tables.semantic.? },
        };

        const unbound = switch (front.tables) {
            .css, .markup => true,
            else => false,
        };

        assert((held == .empty) == unbound);
        assert(front.complete());

        return held;
    }

    pub fn clear(front: *Front) void {
        front.builds +%= 1;
        front.outcome = null;
        front.source = &.{};

        front.tables.clear();
        if (front.member_chains) |*chains| chains.clear();
        if (front.namespace_paths) |*paths| paths.clear();
        if (front.type_names) |*names| names.clear();

        assert(front.node_count() == 0);
        assert(front.facts().len == 0);
    }

    pub fn node_count(front: *const Front) u32 {
        assert(front.tables_match());

        const counted = front.tables.count();

        if (front.tables != .markup) {
            if (!front.complete()) assert(counted == 0);
        }

        return counted;
    }

    pub fn declaration_of(front: *const Front, name: []const u8) ?u32 {
        const source = front.source;

        assert(name.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        if (front.tables == .markup) return null;
        if (!front.resolved()) return null;

        if (front.tables == .css) {
            return declared_of_css(&front.tables.css.semantic.?, &.{
                .name = name,
                .source = source,
            });
        }

        const held = front.bindings();
        if (held == .empty) return null;

        const index = held.binding_newest(0, &.{
            .name = name,
            .source = source,
        }) orelse return null;

        if (held == .python) {
            if (held.python.at(index).kind == .deletion) return null;
        }

        const node = held.at(index).node;

        assert(node < front.node_count());

        return node;
    }

    pub fn diagnostic_write(
        front: *const Front,
        diagnostic: Diagnostic,
        out: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(diagnostic.span.end() <= front.source.len);
        assert(front.tables != .markup);

        if (front.tables == .zig) {
            if (diagnostic.detail != 0) {
                return zig_parse_error.write(diagnostic, front.source, out);
            }
        }

        if (front.tables == .odin) {
            if (diagnostic.detail != 0) {
                return odin_parse_error.write(&diagnostic, front.source, out);
            }
        }

        const is_script = front.tables == .javascript or front.tables == .typescript;

        if (is_script) {
            if (diagnostic.detail != 0) {
                if (javascript_lex.MalformedReason.of_u8(diagnostic.detail)) |reason| {
                    return out.writeAll(reason.message());
                }
            }
        }

        if (front.tables == .python) {
            if (diagnostic.detail == python.confirm.detail) {
                return front.tables.python.fault.?.write(front.source, out);
            }

            if (diagnostic.detail != 0) {
                if (python.lex.MalformedReason.of_u8(diagnostic.detail)) |reason| {
                    return python.lex.diagnostic_write(reason, diagnostic, front.source, out);
                }
            }
        }

        var buffer: [byte_name_size]u8 = undefined;

        return diagnostic.message_write(out, &.{
            .expected = if (diagnostic.expected) |code| front.token_display(code) else null,
            .found = front.found_name(diagnostic, &buffer),
        });
    }

    fn token_display(front: *const Front, code: u16) ?[]const u8 {
        assert(front.tables_match());
        assert(code < std.math.maxInt(u16));

        switch (front.tables) {
            .javascript, .typescript => {
                return javascript_token_name(javascript.Kind.of_u16(code).?);
            },
            else => return front.kind_name(code),
        }
    }

    fn found_name(
        front: *const Front,
        diagnostic: Diagnostic,
        buffer: *[byte_name_size]u8,
    ) ?[]const u8 {
        assert(diagnostic.span.end() <= front.source.len);
        assert(front.tables != .markup);

        const code = diagnostic.found orelse return null;
        if (diagnostic.kind != .invalid_byte) return front.token_display(code);

        assert(diagnostic.span.offset < front.source.len);

        const byte = front.source[diagnostic.span.offset];
        return std.mem.print(buffer, "'{f}'", .{std.zig.fmtChar(byte)}) catch unreachable;
    }

    pub fn diagnostics(front: *const Front) []const Diagnostic {
        assert(front.tables_match());

        if (front.tables == .markup) return &.{};

        const held = front.tables.diagnostics();

        if (!front.complete()) assert(front.node_count() == 0);

        return held;
    }

    pub fn facts(front: *const Front) []const Fact {
        if (!front.resolved()) return &.{};
        if (front.markup_tables()) |tables| return tables.facts.?.slice();

        const held = switch (front.tables) {
            .css => |*tables| tables.semantic.?.fact_slice(),
            .markup => unreachable,
            .go => |*tables| tables.semantic.?.fact_slice(),
            .javascript => |*tables| tables.semantic.?.fact_slice(),
            .typescript => |*tables| tables.semantic.?.fact_slice(),
            .odin => |*tables| tables.semantic.?.fact_slice(),
            .python => |*tables| tables.semantic.?.fact_slice(),
            .rust => |*tables| tables.semantic.?.fact_slice(),
            .zig => |*tables| tables.semantic.?.fact_slice(),
        };

        if (!front.complete()) assert(held.len == 0);
        if (held.len > 0) assert(front.bindings().scope_count() > 0 or front.tables == .css);

        return held;
    }

    pub fn specifier_of(front: *const Front, fact: Fact, buffer: []u8) ?[]const u8 {
        assert(buffer.len > 0);
        assert(fact.local.end() <= front.source.len);

        const specifier = fact.specifier_span() orelse return null;
        if (specifier.length == 0) return null;

        assert(specifier.end() <= front.source.len);

        if (front.tables != .rust) return specifier.text(front.source);

        const tree = &front.tables.rust.syntax.tree;
        const write = rust.semantic.specifier_write;

        return write(tree, front.tokens(), front.source, specifier, buffer);
    }

    pub fn node_from(front: *const Front, offset: u32) u32 {
        assert(front.tables != .markup);
        assert(offset <= front.source.len);

        var first: u32 = 0;
        var limit = front.node_count();

        for (0..@bitSizeOf(u32) + 1) |_| {
            if (first == limit) break;

            const middle = first + @divFloor(limit - first, 2);

            if (front.view(middle).?.span().offset < offset) {
                first = middle + 1;
            } else {
                limit = middle;
            }
        }

        assert(first == limit);
        assert(first <= front.node_count());

        return first;
    }

    pub fn nodes_in(front: *const Front, category: Category, span: Span) []const u32 {
        assert(category != .other);
        assert(span.end() <= front.source.len);

        const positions = front.nodes_of(category);
        const first = front.view_partition(positions, span.offset);
        const after = front.view_partition(positions, span.end());

        assert(first <= after);
        assert(after <= positions.len);

        return positions[first..after];
    }

    pub fn enclosing(front: *const Front, category: Category, offset: u32) ?View {
        assert(category != .other);
        assert(offset < std.math.maxInt(u32) - 1);

        const positions = front.nodes_of(category);
        const until = front.view_partition(positions, offset + 1);

        assert(until <= positions.len);

        if (until == 0) return null;

        var current = front.view(positions[until - 1]);

        for (0..front.node_count()) |_| {
            const held = current orelse return null;
            const encloses = held.category() == category and held.span().contains(offset);
            if (encloses) return held;

            current = held.parent();
        }

        return null;
    }

    pub fn function_at(front: *const Front, offset: u32) ?View {
        if (front.tables == .markup) return null;
        if (offset >= front.source.len) return null;

        var found: ?View = null;

        for ([_]Category{ .function, .lambda }) |category| {
            const held = front.enclosing(category, offset) orelse continue;

            if (found) |inner| {
                if (inner.span().offset > held.span().offset) continue;
            }

            found = held;
        }

        if (found) |held| assert(held.span().contains(offset));
        if (front.tables == .css) assert(found == null);

        return found;
    }

    pub fn has_diagnostics(front: *const Front) bool {
        if (front.tables == .markup) assert(front.diagnostics().len == 0);
        if (front.diagnostics().len > 0) return true;

        const held = front.markup() orelse return false;
        return held.diagnostics().len > 0;
    }

    pub fn nodes_of(front: *const Front, category: Category) []const u32 {
        assert(category != .other);

        const held = switch (front.tables) {
            .markup => return &.{},
            inline else => |*tables| tables.syntax.index.of(category),
        };

        if (!front.complete()) assert(held.len == 0);
        assert(held.len <= front.node_count());

        return held;
    }

    fn kind_name(front: *const Front, code: u16) ?[]const u8 {
        assert(front.tables_match());
        assert(code < std.math.maxInt(u16));

        const name: []const u8 = switch (front.tables) {
            .css => css.Kind.of_u16(code).?.name(),
            .go => go.Kind.of_u16(code).?.name(),
            .javascript, .typescript => javascript.Kind.of_u16(code).?.name(),
            .markup => return null,
            .odin => odin.Kind.of_u16(code).?.name(),
            .python => python.Kind.of_u16(code).?.name(),
            .rust => rust.Kind.of_u16(code).?.name(),
            .zig => zig.Kind.of_u16(code).?.name(),
        };

        assert(name.len > 0);

        return name;
    }

    pub fn markup(front: *const Front) ?*const markup_module.Document {
        const tables = front.markup_tables() orelse return null;

        if (front.outcome == null) assert(tables.document.node_count() == 0);

        return &tables.document;
    }

    pub fn root(front: *const Front) ?View {
        if (front.node_count() == 0) return null;

        const held = front.view(0) orelse return null;

        assert(held.index() == 0);
        assert(held.parent() == null);

        return held;
    }

    pub fn tokens(front: *const Front) []const Token {
        assert(front.tables_match());

        if (front.tables == .markup) return &.{};

        const held = front.tables.tokens();

        if (!front.complete()) assert(front.node_count() == 0);

        return held;
    }

    pub fn root_as(front: *const Front, comptime T: type) T {
        const held = front.view_as(T, 0);

        assert(held.node == 0);

        return held;
    }

    pub fn view_as(front: *const Front, comptime T: type, node: u32) T {
        const Kind = comptime ViewKindType(T);

        assert(front.complete());
        assert(node < front.node_count());

        switch (front.tables) {
            .markup => unreachable,
            inline else => |*tables| {
                if (comptime @TypeOf(tables.syntax.raw.const_slice()) != []const Kind) unreachable;

                const held = &tables.syntax;
                return .init(&held.tree, held.tokens.slice(), held.raw.const_slice(), node);
            },
        }
    }

    pub fn view(front: *const Front, node: u32) ?View {
        assert(node < std.math.maxInt(u32));

        if (front.markup_tables()) |tables| {
            assert(node < tables.document.node_count());

            return null;
        }

        assert(front.complete());

        return front.tables.view(node);
    }

    pub fn view_at(front: *const Front, category: Category, offset: u32) ?View {
        assert(offset < std.math.maxInt(u32));
        assert(category != .other);

        const positions = front.nodes_of(category);
        const first = front.view_partition(positions, offset);

        assert(first <= positions.len);

        if (first == positions.len) return null;

        const held = front.view(positions[first]) orelse return null;
        if (held.span().offset != offset) return null;

        assert(held.category() == category);

        return held;
    }
};

fn ViewKindType(comptime T: type) type {
    inline for (.{ css, go, javascript, odin, python, rust, zig }) |grammar| {
        if (T == grammar.ast.View) return grammar.Kind;
    }

    @compileError("Front.view_as takes a grammar view such as scylla.python.View, not " ++
        @typeName(T));
}

pub fn SyntaxType(comptime Kind: type) type {
    return struct {
        kinds: []const Kind,
        tokens: []const Token,
        tree: *const TreeType(Kind),
    };
}

const Tables = union(Language) {
    css: TablesType(css),
    go: TablesType(go),
    javascript: TablesType(javascript),
    markup: MarkupTables,
    odin: TablesType(odin),
    python: PythonTables,
    rust: TablesType(rust),
    typescript: TablesType(javascript),
    zig: ZigTables,

    fn clear(tables: *Tables) void {
        switch (tables.*) {
            inline else => |*held| held.clear(),
        }

        assert(tables.count() == 0);
    }

    fn clear_for_errors(tables: *Tables) void {
        switch (tables.*) {
            .markup => {},
            inline else => |*held| held.clear_for_errors(),
        }

        if (tables.* != .markup) assert(tables.count() == 0);
    }

    fn count(tables: *const Tables) u32 {
        switch (tables.*) {
            .markup => |*held| return held.document.node_count(),
            inline else => |*held| {
                const node_count = held.syntax.tree.count();

                assert(node_count <= held.syntax.tree.nodes.capacity());
                assert(held.syntax.index.count() <= node_count);

                return node_count;
            },
        }
    }

    fn diagnostics(tables: *const Tables) []const Front.Diagnostic {
        switch (tables.*) {
            .markup => return &.{},
            inline else => |*held| {
                const found = held.syntax.tree.diagnostic_slice();

                assert(found.len <= held.syntax.tree.diagnostics.capacity());
                assert(held.syntax.tokens.count() == held.syntax.raw.count());

                return found;
            },
        }
    }

    fn index_build(tables: *Tables) void {
        switch (tables.*) {
            .markup => {},
            inline else => |*held| held.syntax.index_build(),
        }

        if (tables.* != .markup) assert(!tables.keeps_partial());
    }

    fn keeps_partial(tables: *const Tables) bool {
        const result = switch (tables.*) {
            .css => false,
            .go => false,
            .javascript => false,
            .markup => true,
            .odin => false,
            .python => false,
            .rust => false,
            .typescript => false,
            .zig => false,
        };

        if (tables.* == .zig) assert(!result);
        if (tables.* == .markup) assert(result);

        return result;
    }

    fn tokens(tables: *const Tables) []const Token {
        switch (tables.*) {
            .markup => return &.{},
            inline else => |*held| {
                const found = held.syntax.tokens.slice();

                assert(found.len == held.syntax.raw.count());
                assert(found.len <= held.syntax.raw.capacity());

                return found;
            },
        }
    }

    fn view(tables: *const Tables, node: u32) ?View {
        assert(node < std.math.maxInt(u32));

        switch (tables.*) {
            .markup => return null,
            inline else => |*held, tag| {
                const name = comptime view_name_of(@tagName(tag));
                if (comptime !@hasField(View, name)) return null;

                const syntax = &held.syntax;

                assert(node < syntax.tree.count());
                assert(syntax.tokens.count() == syntax.raw.count());

                const held_view = @FieldType(View, name).init(
                    &syntax.tree,
                    syntax.tokens.slice(),
                    syntax.raw.const_slice(),
                    node,
                );

                return @unionInit(View, name, held_view);
            },
        }
    }

    fn view_name_of(comptime name: []const u8) []const u8 {
        comptime assert(name.len > 0);
        comptime assert(@hasField(Tables, name));

        if (comptime std.mem.eql(u8, name, "typescript")) return "javascript";
        return name;
    }
};

const Lex = enum {
    complete,
    truncated,
};

const MarkupTables = struct {
    document: markup_module.Document,
    facts: ?Facts,
    lex: Lex,
    semantic: ?markup_module.Semantic,

    fn init(
        tables: *MarkupTables,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.tag_count_max > 0);
        assert(capacity.token_count_max > 0);

        tables.document = try .init(gpa, .{
            .diagnostic_count_max = capacity.diagnostic_count_max,
            .node_count_max = capacity.node_count_max,
            .tag_count_max = capacity.tag_count_max,
            .token_count_max = capacity.token_count_max,
        });

        errdefer tables.document.deinit(gpa);

        tables.facts = if (capacity.semantic) |semantic|
            try .init(gpa, semantic.fact_count_max)
        else
            null;

        errdefer if (tables.facts) |*facts| facts.deinit(gpa);

        tables.semantic = null;

        if (capacity.semantic) |held| {
            var built: markup_module.Semantic = undefined;

            try built.init(gpa, .{
                .definition_count_max = held.binding_count_max,
                .use_count_max = held.reference_count_max,
            });

            tables.semantic = built;
        }

        tables.lex = .complete;

        assert(tables.document.node_count() == 0);
        assert(tables.document.tokens().len == 0);
    }

    fn deinit(tables: *MarkupTables, gpa: std.mem.Allocator) void {
        if (tables.lex == .truncated) assert(tables.document.tokens().len > 0);
        if (tables.facts) |*facts| assert(facts.count() <= tables.document.node_count());

        if (tables.semantic) |*semantic| semantic.deinit(gpa);
        if (tables.facts) |*facts| facts.deinit(gpa);
        tables.document.deinit(gpa);
        tables.* = undefined;
    }

    fn clear(tables: *MarkupTables) void {
        tables.document.clear();
        if (tables.facts) |*facts| facts.clear();
        if (tables.semantic) |*semantic| semantic.clear();
        tables.lex = .complete;

        assert(tables.document.node_count() == 0);
        assert(tables.document.tokens().len == 0);
    }
};

const DeclaredLookup = struct {
    name: []const u8,
    source: []const u8,
};

fn ParseType(comptime Module: type) type {
    comptime assert(@hasDecl(Module, "Kind"));
    comptime assert(@hasDecl(Module, "Parser"));

    return struct {
        events: EventsType(Module.Kind),
        parser: Module.Parser,

        const Parse = @This();

        fn init(
            held: *Parse,
            gpa: std.mem.Allocator,
            capacity: *const Front.Capacity,
        ) std.mem.Allocator.Error!void {
            assert(capacity.event_count_max > 0);

            try held.events.init(gpa, capacity.event_count_max);

            assert(held.events.count() == 0);
        }

        fn deinit(held: *Parse, gpa: std.mem.Allocator) void {
            assert(held.events.count() <= held.events.items.capacity());

            held.events.deinit(gpa);
        }
    };
}

const PythonAnnotation = struct {
    scratch: python.AnnotationScratch,

    fn init(
        held: *PythonAnnotation,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.event_count_max > 0);

        try held.scratch.init(gpa, &.{
            .node_count_max = annotation_node_count_max,
            .token_count_max = annotation_token_count_max,
            .tree_node_count_max = capacity.node_count_max,
        });

        assert(held.scratch.tree.count() == 0);
    }

    fn deinit(held: *PythonAnnotation, gpa: std.mem.Allocator) void {
        assert(held.scratch.tree.nodes.capacity() == annotation_node_count_max);

        held.scratch.deinit(gpa);
    }
};

const PythonNames = struct {
    spans: ArrayType(Span),

    fn init(
        held: *PythonNames,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        const semantic = capacity.semantic.?;

        assert(semantic.binding_count_max > 0);

        held.spans = try .init(gpa, semantic.binding_count_max *| name_slots_per_binding);

        assert(held.spans.empty());
    }

    fn deinit(held: *PythonNames, gpa: std.mem.Allocator) void {
        assert(held.spans.count() <= held.spans.capacity());

        held.spans.deinit(gpa);
    }
};

const PythonTables = struct {
    checks: ArrayType(CheckError),
    fault: ?python.confirm.Fault,
    flow: ?python.Flow,
    semantic: ?python.Semantic,
    syntax: SyntaxTablesType(python.Kind),
    warnings: ArrayType(CheckWarning),

    fn init(
        tables: *PythonTables,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        tables.checks = try .init(gpa, python.check.error_count_max_default);
        errdefer tables.checks.deinit(gpa);

        tables.semantic = if (capacity.semantic) |*semantic|
            try semantic_reserved(python.Semantic, gpa, semantic)
        else
            null;

        errdefer if (tables.semantic) |*semantic| semantic.deinit(gpa);

        tables.flow = null;

        if (capacity.semantic) |*semantic| {
            tables.flow = @as(python.Flow, undefined);

            try tables.flow.?.init(gpa, .{
                .binding_count_max = semantic.binding_count_max,
                .reference_count_max = semantic.reference_count_max,
            });
        }

        errdefer if (tables.flow) |*flow| flow.deinit(gpa);

        try tables.syntax.init(gpa, capacity);
        errdefer tables.syntax.deinit(gpa);

        tables.warnings = try .init(gpa, python.check.warning_count_max_default);

        tables.fault = null;

        assert(tables.checks.empty());
        assert(tables.warnings.empty());
    }

    fn deinit(tables: *PythonTables, gpa: std.mem.Allocator) void {
        assert(tables.checks.count() <= tables.checks.capacity());
        assert(tables.warnings.count() <= tables.warnings.capacity());

        tables.warnings.deinit(gpa);
        tables.syntax.deinit(gpa);
        if (tables.flow) |*flow| flow.deinit(gpa);
        if (tables.semantic) |*semantic| semantic.deinit(gpa);
        tables.checks.deinit(gpa);
        tables.* = undefined;
    }

    fn clear(tables: *PythonTables) void {
        tables.checks.clear();
        if (tables.flow) |*flow| flow.clear();
        if (tables.semantic) |*semantic| semantic.clear();
        tables.syntax.clear();
        tables.warnings.clear();

        assert(tables.checks.empty());
        assert(tables.warnings.empty());
        assert(tables.syntax.tree.count() == 0);
    }

    fn clear_for_errors(tables: *PythonTables) void {
        if (tables.flow) |*flow| flow.clear();
        if (tables.semantic) |*semantic| semantic.clear();
        tables.syntax.clear_for_errors();
        tables.warnings.clear();

        assert(tables.warnings.empty());
        assert(tables.syntax.tree.count() == 0);
    }
};

fn SyntaxTablesType(comptime Kind: type) type {
    return struct {
        index: IndexType(Kind),
        raw: ArrayType(Kind),
        tokens: Tokens,
        tree: TreeType(Kind),

        const Syntax = @This();

        fn init(syntax: *Syntax, gpa: std.mem.Allocator, capacity: *const Front.Capacity) !void {
            syntax.index = try .init(gpa, capacity.node_count_max);
            errdefer syntax.index.deinit(gpa);

            syntax.raw = try .init(gpa, capacity.token_count_max);
            errdefer syntax.raw.deinit(gpa);

            syntax.tokens = try .init(gpa, capacity.token_count_max);
            errdefer syntax.tokens.deinit(gpa);

            syntax.tree = try .init(gpa, .{
                .diagnostic_count_max = capacity.diagnostic_count_max,
                .node_count_max = capacity.node_count_max,
            });

            assert(syntax.raw.capacity() == syntax.tokens.items.capacity());
            assert(syntax.tree.count() == 0);
        }

        fn deinit(syntax: *Syntax, gpa: std.mem.Allocator) void {
            assert(syntax.raw.capacity() == syntax.tokens.items.capacity());
            assert(syntax.index.count() <= syntax.tree.count());

            syntax.tree.deinit(gpa);
            syntax.tokens.deinit(gpa);
            syntax.raw.deinit(gpa);
            syntax.index.deinit(gpa);
            syntax.* = undefined;
        }

        fn clear(syntax: *Syntax) void {
            syntax.index.clear();
            syntax.raw.clear();
            syntax.tokens.clear();
            syntax.tree.clear();

            assert(syntax.raw.count() == 0);
            assert(syntax.tree.count() == 0);
        }

        fn clear_for_errors(syntax: *Syntax) void {
            syntax.index.clear();
            syntax.raw.clear();
            syntax.tokens.clear();
            syntax.tree.nodes.clear();

            assert(syntax.raw.count() == 0);
            assert(syntax.tree.count() == 0);
        }

        fn index_build(syntax: *Syntax) void {
            syntax.index.build(&syntax.tree);

            assert(syntax.index.count() == syntax.tree.count());
            assert(syntax.tokens.count() == syntax.raw.count());
        }

        fn lex_source(
            syntax: *Syntax,
            source: []const u8,
            source_type: SourceType,
        ) error{Truncated}!void {
            assert(source.len <= std.math.maxInt(u32));
            assert(syntax.tree.count() == 0);
            assert(source_type.valid());

            try lex_into(Kind, source_type, source, &syntax.tokens, &syntax.raw);

            assert(syntax.tokens.count() == syntax.raw.count());
        }
    };
}

fn TablesType(comptime Module: type) type {
    comptime assert(@hasDecl(Module, "Kind"));
    comptime assert(@hasDecl(Module, "Semantic"));

    return struct {
        semantic: ?Module.Semantic,
        syntax: SyntaxTablesType(Module.Kind),

        const LanguageTables = @This();

        fn init(
            tables: *LanguageTables,
            gpa: std.mem.Allocator,
            capacity: *const Front.Capacity,
        ) std.mem.Allocator.Error!void {
            tables.semantic = if (capacity.semantic) |*semantic|
                try semantic_reserved(Module.Semantic, gpa, semantic)
            else
                null;

            errdefer if (tables.semantic) |*semantic| semantic.deinit(gpa);

            try tables.syntax.init(gpa, capacity);

            assert(tables.syntax.tree.count() == 0);
        }

        fn deinit(tables: *LanguageTables, gpa: std.mem.Allocator) void {
            assert(tables.syntax.tree.count() <= tables.syntax.tree.nodes.capacity());

            tables.syntax.deinit(gpa);
            if (tables.semantic) |*semantic| semantic.deinit(gpa);
            tables.* = undefined;
        }

        fn clear(tables: *LanguageTables) void {
            if (tables.semantic) |*semantic| semantic.clear();
            tables.syntax.clear();

            assert(tables.syntax.tree.count() == 0);
        }

        fn clear_for_errors(tables: *LanguageTables) void {
            if (tables.semantic) |*semantic| semantic.clear();
            tables.syntax.clear_for_errors();

            assert(tables.syntax.tree.count() == 0);
        }
    };
}

const ZigAstgen = struct {
    scratch: zig.astgen.Scratch,

    fn init(
        held: *ZigAstgen,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        const semantic = capacity.semantic.?;

        assert(semantic.binding_count_max > 0);

        try held.scratch.init(gpa, &zig.astgen.capacity_of(semantic.binding_count_max));

        assert(held.scratch.bindings.empty());
    }

    fn deinit(held: *ZigAstgen, gpa: std.mem.Allocator) void {
        assert(held.scratch.frames.empty());

        held.scratch.deinit(gpa);
    }
};

const ZigTables = struct {
    check_notes: ArrayType(CompileErrorNote),
    checks: ArrayType(CompileError),
    semantic: ?zig.Semantic,
    syntax: SyntaxTablesType(zig.Kind),

    fn init(
        tables: *ZigTables,
        gpa: std.mem.Allocator,
        capacity: *const Front.Capacity,
    ) std.mem.Allocator.Error!void {
        tables.check_notes = try .init(gpa, zig.astgen.note_count_max_default);
        errdefer tables.check_notes.deinit(gpa);

        tables.checks = try .init(gpa, zig.astgen.error_count_max_default);
        errdefer tables.checks.deinit(gpa);

        tables.semantic = if (capacity.semantic) |*semantic|
            try semantic_reserved(zig.Semantic, gpa, semantic)
        else
            null;

        errdefer if (tables.semantic) |*semantic| semantic.deinit(gpa);

        try tables.syntax.init(gpa, capacity);

        assert(tables.check_notes.empty());
        assert(tables.checks.empty());
    }

    fn deinit(tables: *ZigTables, gpa: std.mem.Allocator) void {
        assert(tables.check_notes.count() <= tables.check_notes.capacity());
        assert(tables.checks.count() <= tables.checks.capacity());

        tables.syntax.deinit(gpa);
        if (tables.semantic) |*semantic| semantic.deinit(gpa);
        tables.checks.deinit(gpa);
        tables.check_notes.deinit(gpa);
        tables.* = undefined;
    }

    fn clear(tables: *ZigTables) void {
        tables.check_notes.clear();
        tables.checks.clear();
        if (tables.semantic) |*semantic| semantic.clear();
        tables.syntax.clear();

        assert(tables.check_notes.empty());
        assert(tables.checks.empty());
        assert(tables.syntax.tree.count() == 0);
    }

    fn clear_for_errors(tables: *ZigTables) void {
        if (tables.semantic) |*semantic| semantic.clear();
        tables.syntax.clear_for_errors();

        assert(tables.syntax.tree.count() == 0);
    }
};

const JavaScriptOptions = struct {
    dialect: Dialect,
    fallback_goal: Goal,
    flavor: SourceType.Flavor,
    globals: []const []const u8,
    goal: ?Goal,
};

pub const TextPair = struct {
    first: []const u8,
    second: []const u8,
};

pub const TokenRange = struct {
    end: u32,
    start: u32,
};

pub const ViewPair = struct {
    first: View,
    second: View,
};

const ZigNameBytes = struct {
    escapes: bool,
    index: u32 = 0,
    pending: [4]u8 = undefined,
    pending_count: u8 = 0,
    pending_index: u8 = 0,
    text: []const u8,

    fn init(name: []const u8) ZigNameBytes {
        assert(name.len <= std.math.maxInt(u32));

        const escapes = is_zig_quoted(name);
        const text = if (escapes) name[2 .. name.len - 1] else name;

        assert(text.len <= name.len);

        return .{ .escapes = escapes, .text = text };
    }

    fn next(bytes: *ZigNameBytes) ?u8 {
        assert(bytes.pending_index <= bytes.pending_count);
        assert(bytes.index <= bytes.text.len);

        if (bytes.pending_index < bytes.pending_count) {
            const pending = bytes.pending[bytes.pending_index];

            bytes.pending_index += 1;
            return pending;
        }

        if (bytes.index == bytes.text.len) return null;

        const byte = bytes.text[bytes.index];
        const escaped = bytes.escapes and byte == '\\';
        if (escaped) return bytes.escape_next();

        bytes.index += 1;
        return byte;
    }

    fn escape_next(bytes: *ZigNameBytes) u8 {
        assert(bytes.escapes);
        assert(bytes.text[bytes.index] == '\\');

        const unicode = bytes.index + 1 < bytes.text.len and bytes.text[bytes.index + 1] == 'u';
        var offset: usize = bytes.index;

        const codepoint = switch (std.zig.string_literal.parseEscapeSequence(bytes.text, &offset)) {
            .success => |held| held,
            .failure => {
                bytes.index += 1;
                return '\\';
            },
        };

        assert(offset > bytes.index);
        assert(offset <= bytes.text.len);

        if (!unicode) {
            bytes.index = @intCast(offset);
            assert(codepoint <= std.math.maxInt(u8));
            return @intCast(codepoint);
        }

        const count = std.unicode.utf8Encode(codepoint, &bytes.pending) catch {
            bytes.index += 1;
            return '\\';
        };

        assert(count >= 1);

        bytes.index = @intCast(offset);
        bytes.pending_count = @intCast(count);
        bytes.pending_index = 1;
        return bytes.pending[0];
    }
};

const PythonScan = struct {
    depth: u32 = 0,
    escaped: bool = false,
    quote: u8 = 0,

    fn step(scanner: *PythonScan, byte: u8) bool {
        assert(scanner.depth <= std.math.maxInt(u32) - 1);

        if (scanner.quote != 0) {
            if (scanner.escaped) {
                scanner.escaped = false;
            } else if (byte == '\\') {
                scanner.escaped = true;
            } else if (byte == scanner.quote) {
                scanner.quote = 0;
            } else {}

            return false;
        }

        switch (byte) {
            '"', '\'' => {
                scanner.quote = byte;
                return false;
            },
            '(', '[' => {
                scanner.depth += 1;
                return false;
            },
            ')', ']' => {
                scanner.depth -|= 1;
                return false;
            },
            else => return scanner.depth == 0,
        }
    }
};

const PythonFrontier = struct {
    queue: [python_target_work_max]u32 = undefined,
    queue_count: u32 = 0,
    references: [python_target_work_max]u32 = undefined,
    references_count: u32 = 0,
    targets: []u32,
    targets_count: u32 = 0,

    fn reference_push(frontier: *PythonFrontier, reference: u32) void {
        assert(reference < std.math.maxInt(u32));
        assert(frontier.queue_count <= python_target_work_max);
        assert(frontier.references_count <= python_target_work_max);

        for (frontier.references[0..frontier.references_count]) |held| {
            if (held == reference) return;
        }

        if (frontier.references_count >= python_target_work_max) return;
        if (frontier.queue_count >= python_target_work_max) return;

        frontier.references[frontier.references_count] = reference;
        frontier.references_count += 1;
        frontier.queue[frontier.queue_count] = reference;
        frontier.queue_count += 1;
    }

    fn target_push(frontier: *PythonFrontier, target: u32) void {
        assert(target < std.math.maxInt(u32));
        assert(frontier.targets_count <= frontier.targets.len);

        for (frontier.targets[0..frontier.targets_count]) |held| {
            if (held == target) return;
        }

        if (frontier.targets_count >= frontier.targets.len) return;

        frontier.targets[frontier.targets_count] = target;
        frontier.targets_count += 1;

        assert(frontier.targets_count <= frontier.targets.len);
    }
};

const JavascriptTokenLabel = struct {
    kind: javascript.Kind,
    text: []const u8,
};

const Held = struct {
    front: Front,
    scratch: Front.Scratch,

    fn init(
        held: *Held,
        capacity: *const Front.Capacity,
        language: Language,
    ) std.mem.Allocator.Error!void {
        const gpa = std.testing.allocator;

        try held.scratch.init(gpa, capacity, .initOne(language));
        errdefer held.scratch.deinit(gpa);

        try held.front.init(gpa, capacity, language);

        assert(held.front.language == language);
        assert(held.front.outcome == null);
    }

    fn deinit(held: *Held) void {
        assert(held.front.tables_match());

        held.front.deinit(std.testing.allocator);
        held.scratch.deinit(std.testing.allocator);
        held.* = undefined;
    }

    fn parse(held: *Held, source: []const u8, options: *const Front.Options) Front.Error!void {
        assert(source.len <= std.math.maxInt(u32));
        defer assert(held.front.outcome != null);

        return held.front.parse(&held.scratch, .of(held.front.language), source, options);
    }
};

const name_slots_per_binding: u32 = 4;
const python_target_work_max: u32 = 32;

const javascript_token_labels = [_]JavascriptTokenLabel{
    .{ .kind = .ampersand, .text = "'&'" },
    .{ .kind = .ampersand_ampersand, .text = "'&&'" },
    .{ .kind = .ampersand_ampersand_equal, .text = "'&&='" },
    .{ .kind = .ampersand_equal, .text = "'&='" },
    .{ .kind = .arrow, .text = "'=>'" },
    .{ .kind = .at, .text = "'@'" },
    .{ .kind = .bang, .text = "'!'" },
    .{ .kind = .bang_equal, .text = "'!='" },
    .{ .kind = .bang_equal_equal, .text = "'!=='" },
    .{ .kind = .bar, .text = "'|'" },
    .{ .kind = .bar_bar, .text = "'||'" },
    .{ .kind = .bar_bar_equal, .text = "'||='" },
    .{ .kind = .bar_equal, .text = "'|='" },
    .{ .kind = .brace_close, .text = "'}'" },
    .{ .kind = .brace_open, .text = "'{'" },
    .{ .kind = .bracket_close, .text = "']'" },
    .{ .kind = .bracket_open, .text = "'['" },
    .{ .kind = .caret, .text = "'^'" },
    .{ .kind = .caret_equal, .text = "'^='" },
    .{ .kind = .colon, .text = "':'" },
    .{ .kind = .comma, .text = "','" },
    .{ .kind = .comment, .text = "a comment" },
    .{ .kind = .dot, .text = "'.'" },
    .{ .kind = .dot_dot_dot, .text = "'...'" },
    .{ .kind = .equal, .text = "'='" },
    .{ .kind = .equal_equal, .text = "'=='" },
    .{ .kind = .equal_equal_equal, .text = "'==='" },
    .{ .kind = .error_token, .text = "an invalid token" },
    .{ .kind = .greater, .text = "'>'" },
    .{ .kind = .greater_equal, .text = "'>='" },
    .{ .kind = .greater_greater, .text = "'>>'" },
    .{ .kind = .greater_greater_equal, .text = "'>>='" },
    .{ .kind = .greater_greater_greater, .text = "'>>>'" },
    .{ .kind = .greater_greater_greater_equal, .text = "'>>>='" },
    .{ .kind = .identifier, .text = "an identifier" },
    .{ .kind = .jsx_chars, .text = "JSX text" },
    .{ .kind = .jsx_entity, .text = "a JSX entity" },
    .{ .kind = .jsx_tag_end, .text = "'>'" },
    .{ .kind = .jsx_tag_end_self, .text = "'/>'" },
    .{ .kind = .jsx_tag_start, .text = "'<'" },
    .{ .kind = .jsx_tag_start_close, .text = "'</'" },
    .{ .kind = .less, .text = "'<'" },
    .{ .kind = .less_equal, .text = "'<='" },
    .{ .kind = .less_less, .text = "'<<'" },
    .{ .kind = .less_less_equal, .text = "'<<='" },
    .{ .kind = .minus, .text = "'-'" },
    .{ .kind = .minus_equal, .text = "'-='" },
    .{ .kind = .minus_minus, .text = "'--'" },
    .{ .kind = .number, .text = "a number" },
    .{ .kind = .paren_close, .text = "')'" },
    .{ .kind = .paren_open, .text = "'('" },
    .{ .kind = .percent, .text = "'%'" },
    .{ .kind = .percent_equal, .text = "'%='" },
    .{ .kind = .plus, .text = "'+'" },
    .{ .kind = .plus_equal, .text = "'+='" },
    .{ .kind = .plus_plus, .text = "'++'" },
    .{ .kind = .private_identifier, .text = "a private identifier" },
    .{ .kind = .question, .text = "'?'" },
    .{ .kind = .question_dot, .text = "'?.'" },
    .{ .kind = .question_question, .text = "'??'" },
    .{ .kind = .question_question_equal, .text = "'??='" },
    .{ .kind = .regex, .text = "a regular expression" },
    .{ .kind = .semicolon, .text = "';'" },
    .{ .kind = .slash, .text = "'/'" },
    .{ .kind = .slash_equal, .text = "'/='" },
    .{ .kind = .star, .text = "'*'" },
    .{ .kind = .star_equal, .text = "'*='" },
    .{ .kind = .star_star, .text = "'**'" },
    .{ .kind = .star_star_equal, .text = "'**='" },
    .{ .kind = .string, .text = "a string" },
    .{ .kind = .substitution_start, .text = "'${'" },
    .{ .kind = .template_chars, .text = "template text" },
    .{ .kind = .template_end, .text = "'`'" },
    .{ .kind = .template_start, .text = "a template literal" },
    .{ .kind = .tilde, .text = "'~'" },
};

const javascript_token_count: u32 = blk: {
    @setEvalBranchQuota(16_384);

    var count: u32 = 0;

    for (std.enums.values(javascript.Kind)) |kind| {
        if (kind.is_token()) count += 1;
    }

    break :blk count;
};

const javascript_token_names = javascript_token_names_of();
const annotation_node_count_max: u32 = 1 << 8;
const annotation_token_count_max: u32 = 1 << 8;
const byte_name_size: u32 = "'\\x00'".len;

const capacity_test: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 12,
    .node_count_max = 1 << 10,
    .semantic = .{
        .binding_count_max = 1 << 8,
        .fact_count_max = 1 << 6,
        .reference_count_max = 1 << 8,
        .scope_count_max = 1 << 6,
    },
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 10,
};

const capacity_syntax_test: Front.Capacity = syntax: {
    var held = capacity_test;

    held.semantic = null;

    break :syntax held;
};

const options_test: Front.Options = .{
    .globals = &.{ "u8", "usize" },
    .python_version = .py310,
    .vocabulary = .empty,
};

pub fn capacity_shrunk(capacity: *const Front.Capacity, shift: u5) Front.Capacity {
    const semantic: ?Front.Capacity.Semantic = if (capacity.semantic) |held| .{
        .binding_count_max = count_shrunk(held.binding_count_max, shift),
        .fact_count_max = count_shrunk(held.fact_count_max, shift),
        .reference_count_max = count_shrunk(held.reference_count_max, shift),
        .scope_count_max = count_shrunk(held.scope_count_max, shift),
    } else null;

    const result: Front.Capacity = .{
        .diagnostic_count_max = count_shrunk(capacity.diagnostic_count_max, shift),
        .event_count_max = count_shrunk(capacity.event_count_max, shift),
        .node_count_max = count_shrunk(capacity.node_count_max, shift),
        .semantic = semantic,
        .tag_count_max = count_shrunk(capacity.tag_count_max, shift),
        .token_count_max = count_shrunk(capacity.token_count_max, shift),
    };

    assert(result.node_count_max <= @max(capacity.node_count_max, 1));
    assert((result.semantic == null) == (capacity.semantic == null));

    return result;
}

pub fn count_shrunk(count_max: u32, shift: u5) u32 {
    assert(count_max < std.math.maxInt(u32));

    const held = @max(count_max >> shift, 1);

    assert(held >= 1);
    assert(held <= @max(count_max, 1));

    return held;
}

pub fn css_semantic_of(front: *const Front) ?*const css.Semantic {
    assert(front.tables_match());

    return switch (front.tables) {
        .css => |*tables| if (tables.semantic) |*semantic| semantic else null,
        else => null,
    };
}

pub fn markup_semantic_of(front: *const Front) ?*const markup_module.Semantic {
    assert(front.tables_match());

    return switch (front.tables) {
        .markup => |*tables| if (tables.semantic) |*semantic| semantic else null,
        else => null,
    };
}

pub fn python_checks_of(front: *const Front) []const CheckError {
    const held: []const CheckError = switch (front.tables) {
        .python => |*tables| tables.checks.const_slice(),
        else => &.{},
    };

    if (!front.keeps_errors()) assert(held.len == 0);
    if (front.tables != .python) assert(held.len == 0);

    return held;
}

pub fn python_warnings_of(front: *const Front) []const CheckWarning {
    const held: []const CheckWarning = switch (front.tables) {
        .python => |*tables| tables.warnings.const_slice(),
        else => &.{},
    };

    if (!front.complete()) assert(held.len == 0);
    if (front.tables != .python) assert(held.len == 0);

    return held;
}

pub fn syntax_of(front: *const Front, comptime Kind: type) ?SyntaxType(Kind) {
    assert(front.tables_match());

    switch (front.tables) {
        .markup => return null,
        inline else => |*tables| {
            if (comptime @TypeOf(tables.syntax.raw.const_slice()) != []const Kind) return null;

            assert(tables.syntax.raw.count() == tables.syntax.tokens.count());

            return .{
                .kinds = tables.syntax.raw.const_slice(),
                .tokens = tables.syntax.tokens.slice(),
                .tree = &tables.syntax.tree,
            };
        },
    }
}

pub fn zig_checks_of(front: *const Front) []const CompileError {
    const held: []const CompileError = switch (front.tables) {
        .zig => |*tables| tables.checks.const_slice(),
        else => &.{},
    };

    if (!front.keeps_errors()) assert(held.len == 0);
    if (front.tables != .zig) assert(held.len == 0);

    return held;
}

pub fn zig_check_write(
    front: *const Front,
    held: CompileError,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(front.tables == .zig);
    assert(held.span.end() <= front.source.len);

    return held.message_write(front.source, out);
}

pub fn zig_check_notes_of(front: *const Front, held: CompileError) []const CompileErrorNote {
    assert(held.span.end() <= front.source.len);

    const notes: []const CompileErrorNote = switch (front.tables) {
        .zig => |*tables| held.notes_of(tables.check_notes.const_slice()),
        else => &.{},
    };

    if (!front.keeps_errors()) assert(notes.len == 0);
    if (front.tables != .zig) assert(notes.len == 0);

    return notes;
}

pub fn zig_check_note_write(
    front: *const Front,
    note: CompileErrorNote,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(front.tables == .zig);
    assert(note.span.end() <= front.source.len);

    return note.message_write(front.source, out);
}

fn build_markup(
    source: []const u8,
    tables: *MarkupTables,
    options: *const Front.Options,
) Structure {
    const document = &tables.document;
    var vocabulary = options.vocabulary;

    vocabulary.python_version = options.python_version;

    assert(source.len <= std.math.maxInt(u32));
    assert(document.tokens().len == 0);

    const outcome: Structure = if (document.parse(source, &vocabulary)) |_|
        .complete
    else |err| switch (err) {
        error.BlockDepthExceeded, error.DepthExceeded => .too_deep,
        error.DiagnosticsExhausted => .{ .truncated = .diagnostics },
        error.NodesExhausted => .{ .truncated = .nodes },
        error.TagsExhausted => .{ .truncated = .tags },
        error.TokensExhausted => .{ .truncated = .tokens },
    };

    tables.lex = switch (outcome) {
        .complete, .too_deep => .complete,
        .truncated => |resource| if (resource == .tokens) .truncated else .complete,
    };

    if (outcome != .complete) return outcome;

    const facts = if (tables.facts) |*held| held else return .complete;

    const gathered = markup_facts.build(source, document.tokens(), document.tree(), facts, &.{
        .extends = vocabulary.extends_tags,
        .names = vocabulary.template_imports,
        .only_word = vocabulary.only_word,
    });

    assert(facts.count() <= document.node_count());

    if (gathered != .complete) return gathered;

    if (tables.semantic) |*held| {
        return held.build(&.{
            .map = document.blocks(),
            .source = source,
            .tokens = document.tokens(),
            .tree = document.tree(),
        });
    }

    return .complete;
}

fn declared_of_css(semantic: *const css.Semantic, lookup: *const DeclaredLookup) ?u32 {
    assert(lookup.source.len <= std.math.maxInt(u32));
    assert(lookup.name.len > 0);

    var found: ?u32 = null;

    for (semantic.definition_slice()) |definition| {
        if (definition.name.length == 0) continue;
        if (!std.mem.eql(u8, definition.name.text(lookup.source), lookup.name)) continue;

        found = definition.node;
    }

    if (found) |node| assert(node < std.math.maxInt(u32));

    return found;
}

fn semantic_reserved(
    comptime Semantic: type,
    gpa: std.mem.Allocator,
    capacity: *const Front.Capacity.Semantic,
) error{OutOfMemory}!Semantic {
    var semantic: Semantic = undefined;

    try semantic.init(gpa, &.{
        .binding_count_max = capacity.binding_count_max,
        .fact_count_max = capacity.fact_count_max,
        .reference_count_max = capacity.reference_count_max,
        .scope_count_max = capacity.scope_count_max,
    });

    assert(semantic.count() == 0);

    return semantic;
}

fn build_rust(
    source: []const u8,
    tables: *TablesType(rust),
    scratch: *Front.Scratch,
    options: *const Front.Options,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);
    assert(options.globals.len <= std.math.maxInt(u32));

    const parse = scratch.rust.?;
    const syntax = &tables.syntax;

    rust.lex.lex_for(source, &syntax.tokens, options.rust_edition) catch {
        return .{ .truncated = .tokens };
    };

    raw_of(rust.Kind, syntax.tokens.slice(), &syntax.raw) catch {
        return .{ .truncated = .tokens };
    };

    assert(syntax.tokens.count() == syntax.raw.count());

    const built = parse.parser.build_for(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
        options.rust_edition,
    );

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    return semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
        options.globals,
    );
}

fn build_css(
    source: []const u8,
    tables: *TablesType(css),
    scratch: *Front.Scratch,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);

    const parse = scratch.css.?;
    const syntax = &tables.syntax;

    syntax.lex_source(source, .of(.css)) catch return .{ .truncated = .tokens };

    const built = parse.parser.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
    );

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    return semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
    );
}

fn build_go(
    source: []const u8,
    tables: *TablesType(go),
    scratch: *Front.Scratch,
    globals: []const []const u8,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);
    assert(globals.len <= std.math.maxInt(u32));

    const parse = scratch.go.?;
    const syntax = &tables.syntax;

    syntax.lex_source(source, .of(.go)) catch return .{ .truncated = .tokens };

    const built = parse.parser.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
    );

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    return semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
        globals,
    );
}

fn build_javascript(
    source: []const u8,
    tables: *TablesType(javascript),
    scratch: *Front.Scratch,
    options: *const JavaScriptOptions,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);

    const parse = scratch.javascript.?;
    const syntax = &tables.syntax;
    const dialect = options.dialect;
    const flavor = options.flavor;

    const goal: ?Goal = options.goal orelse switch (flavor) {
        .module, .stub_module => .module,
        .commonjs, .stub_commonjs => .commonjs,
        else => null,
    };

    const ambient = dialect.typed() and
        (flavor == .stub or flavor == .stub_module or flavor == .stub_commonjs);

    const module_extension = dialect.typed() and
        (flavor == .module or
            flavor == .commonjs or
            flavor == .stub_module or
            flavor == .stub_commonjs);

    const built = javascript_relex.build_options(
        &parse.parser,
        source,
        .{ .raw = &syntax.raw, .tokens = &syntax.tokens },
        &parse.events,
        &syntax.tree,
        .{
            .ambient = ambient,
            .dialect = dialect,
            .fallback_goal = options.fallback_goal,
            .goal = goal,
            .module_extension = module_extension,
        },
    ) catch return .{ .truncated = .tokens };

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    return semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
        &.{
            .globals = options.globals,
            .module = if (parse.parser.goal == .module) .module else .script,
            .typed = dialect.typed(),
        },
    );
}

fn build_odin(
    source: []const u8,
    tables: *TablesType(odin),
    scratch: *Front.Scratch,
    globals: []const []const u8,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);
    assert(globals.len <= std.math.maxInt(u32));

    const parse = scratch.odin.?;
    const syntax = &tables.syntax;

    syntax.lex_source(source, .of(.odin)) catch return .{ .truncated = .tokens };

    const built = parse.parser.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
    );

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    return semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
        globals,
    );
}

pub fn python_assigned_function_of(front: *const Front, target_node: u32) ?View {
    assert(front.language == .python);
    assert(front.source.len <= std.math.maxInt(u32));
    assert(target_node < std.math.maxInt(u32));

    const flow = python_flow_of(front) orelse return null;
    const assignments = flow.assignments_of(target_node);
    if (assignments.len == 0) return null;
    if (!assignments[0].is_direct) return null;

    const value = front.view(assignments[0].value) orelse return null;
    if (value.as_function() == null) return null;

    return value;
}

pub fn python_call_targets(
    front: *const Front,
    semantic: *const python.Semantic,
    reference_index: u32,
    out: []u32,
) u32 {
    assert(front.language == .python);
    assert(reference_index < semantic.reference_count());
    assert(out.len > 0);

    const flow = python_flow_of(front) orelse return 0;
    var frontier: PythonFrontier = .{ .targets = out };

    frontier.reference_push(reference_index);
    python_frontier_run(front, semantic, flow, &frontier);

    assert(frontier.targets_count <= out.len);

    return frontier.targets_count;
}

pub fn python_exit_targets(
    front: *const Front,
    semantic: *const python.Semantic,
    binding: u32,
    out: []u32,
) u32 {
    assert(front.language == .python);
    assert(binding < semantic.count());
    assert(out.len > 0);

    const flow = python_flow_of(front) orelse return 0;
    var buffer: [python_target_work_max]u32 = undefined;
    var frontier: PythonFrontier = .{ .targets = out };

    python_sites_expand(front, semantic, &frontier, flow.sites_at_exit(binding, &buffer));
    python_frontier_run(front, semantic, flow, &frontier);

    assert(frontier.targets_count <= out.len);

    return frontier.targets_count;
}

fn python_frontier_run(
    front: *const Front,
    semantic: *const python.Semantic,
    flow: *const python.Flow,
    frontier: *PythonFrontier,
) void {
    assert(front.language == .python);
    assert(flow.reads.count() <= semantic.reference_count());

    var buffer: [python_target_work_max]u32 = undefined;

    for (0..python_target_work_max) |cursor| {
        if (cursor >= frontier.queue_count) break;

        const sites = flow.sites_reaching(semantic, frontier.queue[cursor], &buffer);

        python_sites_expand(front, semantic, frontier, sites);
    }

    assert(frontier.targets_count <= frontier.targets.len);
}

fn python_sites_expand(
    front: *const Front,
    semantic: *const python.Semantic,
    frontier: *PythonFrontier,
    sites: []const u32,
) void {
    assert(front.language == .python);
    assert(sites.len <= python_target_work_max);

    const flow = python_flow_of(front).?;
    const tree = &front.tables.python.syntax.tree;

    for (sites) |site| {
        if (flow.definition_of(tree, site)) |definition| {
            frontier.target_push(definition);

            continue;
        }

        for (flow.assignments_of(flow.sites.get(site).node)) |assignment| {
            if (tree.kind_at(assignment.value) == .lambda) {
                frontier.target_push(assignment.value);

                continue;
            }

            const span = front.view(assignment.value).?.span();
            const next = semantic.reference_bound_named(span) orelse continue;

            if (semantic.reference_at(next).context == .load) frontier.reference_push(next);
        }
    }

    assert(frontier.queue_count <= python_target_work_max);
}

pub fn python_flow_of(front: *const Front) ?*const python.Flow {
    assert(front.language == .python);

    const tables = &front.tables.python;
    const flow = if (tables.flow) |*held| held else return null;

    assert(flow.sites.count() <= flow.sites.capacity());

    return flow;
}

pub fn python_encloses_body(held: View, child: ?View) bool {
    assert(held.index() < held.node_count());
    if (child) |inner| assert(inner.index() < inner.node_count());

    if (held != .python) return true;

    const inner = child orelse return false;
    const function = held.as_function() orelse return true;
    const body = function.body() orelse return false;

    return body.index() == inner.index();
}

pub fn python_span_trim(span: Span, source: []const u8) Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const trimmed = scan.trim_ascii(span.text(source));
    if (trimmed.len == 0) return .empty;

    const offset: u32 = @intCast(@intFromPtr(trimmed.ptr) - @intFromPtr(source.ptr));
    return .{ .length = @intCast(trimmed.len), .offset = offset };
}

pub fn python_strip_quotes(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    const has_prefix = text.len >= 3 and scan.find(&.{
        .haystack = "rRuU",
        .needle = text[0..1],
    }) != null and
        (text[1] == '"' or text[1] == '\'');

    const prefix: u32 = if (has_prefix) 1 else 0;
    const body = text[prefix..];
    const quoted = body.len >= 2 and (body[0] == '"' or body[0] == '\'');
    if (!quoted) return null;

    const quote = body[0];
    const triple = body.len >= 6 and body[1] == quote and body[2] == quote;
    const width: u32 = if (triple) 3 else 1;
    if (!std.mem.endsWith(u8, body, body[0..width])) return null;

    var escaped = false;

    for (body[width .. body.len - width], width..) |byte, index| {
        const flips = escaped or byte == '\\';

        if (flips) {
            escaped = !escaped;
            continue;
        }

        if (byte != quote) continue;
        if (!triple) return null;

        const closes = body[index + 1] == quote and body[index + 2] == quote;
        if (closes) return null;
    }

    return .between(.{ .start = span.offset + prefix + width, .stop = span.end() - width });
}

pub fn python_strip_parens(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    const wrapped = text.len >= 2 and text[0] == '(' and text[text.len - 1] == ')';
    if (!wrapped) return null;

    var scanner: PythonScan = .{};

    for (text, 0..) |byte, index| {
        _ = scanner.step(byte);

        const closed_early = scanner.quote == 0 and scanner.depth == 0 and index + 1 < text.len;
        if (closed_early) return null;
    }

    return if (scanner.depth == 0) .between(.{
        .start = span.offset + 1,
        .stop = span.end() - 1,
    }) else null;
}

pub fn python_split_top(span: Span, separator: u8, source: []const u8, out: *[4]Span) ?u32 {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(separator == ',' or separator == '|');

    const text = span.text(source);
    var scanner: PythonScan = .{};
    var part_start: u32 = span.offset;
    var count: u32 = 0;

    for (text, 0..) |byte, index| {
        const at_separator = scanner.step(byte) and byte == separator;
        const at_end = index + 1 == text.len;
        const flush = at_separator or at_end;
        if (!flush) continue;

        const cut: u32 = span.offset +
            @as(u32, @intCast(if (at_separator) index else text.len));
        const part = python_span_trim(.between(.{ .start = part_start, .stop = cut }), source);
        if (at_separator) part_start = cut + 1;
        if (part.length == 0) continue;
        if (count >= out.len) return null;

        out[count] = part;
        count += 1;
    }

    assert(count <= out.len);
    return count;
}

pub fn python_find_subscript_open(span: Span, source: []const u8) ?u32 {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    const ends_bracket = text.len >= 3 and text[text.len - 1] == ']';
    if (!ends_bracket) return null;

    var scanner: PythonScan = .{};
    var open_position: ?u32 = null;

    for (text, 0..) |byte, index| {
        const before = scanner.depth;
        const in_quote = scanner.quote != 0;
        _ = scanner.step(byte);
        if (in_quote) continue;

        const opens = byte == '[' and before == 0;
        const closed_early = byte == ']' and scanner.depth == 0 and index + 1 < text.len;

        if (opens) {
            if (open_position != null) return null;

            open_position = @intCast(index);
        } else if (closed_early) {
            return null;
        } else {}
    }

    return if (scanner.depth == 0) open_position else null;
}

pub fn python_last_segment_of(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const trimmed = python_span_trim(span, source);
    const text = trimmed.text(source);
    if (text.len == 0) return null;

    var start: u32 = 0;
    var last: Span = .empty;

    for (text, 0..) |byte, index| {
        const at_end = byte == '.' or index + 1 == text.len;
        if (!at_end) continue;

        const segment_end: u32 = @intCast(if (byte == '.') index else text.len);
        const segment_span = Span.between(.{
            .start = trimmed.offset + start,
            .stop = trimmed.offset + segment_end,
        });
        const segment = python_span_trim(segment_span, source);
        const segment_text = segment.text(source);
        if (segment_text.len == 0) return null;

        const lead_ok = std.ascii.isAlphabetic(segment_text[0]) or segment_text[0] == '_';
        if (!lead_ok) return null;

        for (segment_text[1..]) |ch| {
            const char_ok = std.ascii.isAlphanumeric(ch) or ch == '_';
            if (!char_ok) return null;
        }

        last = segment;
        start = @as(u32, @intCast(index)) + 1;
    }

    return if (last.length > 0) last else null;
}

pub fn python_union_sole(parts: []const Span, source: []const u8) ?Span {
    assert(parts.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    var sole: ?Span = null;

    for (parts) |part| {
        const trimmed = python_span_trim(part, source);
        const raw = python_strip_quotes(trimmed, source) orelse trimmed;
        if (std.mem.eql(u8, python_span_trim(raw, source).text(source), "None")) continue;
        if (sole != null) return null;

        sole = part;
    }

    return sole;
}

pub fn group_close_of(tokens: []const Token, range: TokenRange) ?u32 {
    assert(range.start < tokens.len);
    assert(tokens[range.start].opens_a_group());

    var depth: u32 = 0;

    for (tokens[range.start..], range.start..) |token, index| {
        if (token.offset >= range.end) return null;

        if (token.opens_a_group()) {
            depth += 1;
        } else if (token.closes_a_group()) {
            depth -= 1;

            if (depth == 0) {
                assert(index > range.start);

                return @intCast(index);
            }
        } else {}
    }

    return null;
}

pub fn is_single_dot(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);
    if (token.is_punctuation(.dot)) assert(token.length > 0);

    return token.is_punctuation(.dot) and token.length == 1;
}

pub fn is_zig_quoted(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (name.len < 3) return false;
    if (!std.mem.startsWith(u8, name, "@\"")) return false;
    return name[name.len - 1] == '"';
}

pub fn name_hash(language: Language, name: []const u8) u32 {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    switch (language) {
        .css, .go, .markup, .odin, .python => return std.hash.Fnv1a_32.hash(name),
        .javascript, .typescript => return javascript_property_key.key_hash(name),
        .rust => return std.hash.Fnv1a_32.hash(std.mem.cutPrefix(u8, name, "r#") orelse name),
        .zig => {},
    }

    if (!is_zig_quoted(name)) return std.hash.Fnv1a_32.hash(name);

    var bytes: ZigNameBytes = .init(name);
    var hash: std.hash.Fnv1a_32 = .init();

    for (0..name.len + 1) |_| {
        const byte = bytes.next() orelse break;

        hash.update(&.{byte});
    }

    return hash.final();
}

pub fn name_order(language: Language, pair: *const TextPair) std.math.Order {
    assert(pair.first.len <= std.math.maxInt(u32));
    assert(pair.second.len <= std.math.maxInt(u32));

    const left = pair.first;
    const right = pair.second;

    switch (language) {
        .javascript, .typescript => {
            return javascript_property_key.keys_order(&.{ .left = left, .right = right });
        },
        .rust => {
            const left_plain = std.mem.cutPrefix(u8, left, "r#") orelse left;
            const right_plain = std.mem.cutPrefix(u8, right, "r#") orelse right;

            return std.mem.order(u8, left_plain, right_plain);
        },
        .zig => {},
        else => return std.mem.order(u8, left, right),
    }

    const quoted = is_zig_quoted(left) or is_zig_quoted(right);
    if (!quoted) return std.mem.order(u8, left, right);

    var left_bytes = ZigNameBytes.init(left);
    var right_bytes = ZigNameBytes.init(right);
    const limit = @max(left.len, right.len) + 1;

    for (0..limit) |_| {
        const left_byte = left_bytes.next();
        const right_byte = right_bytes.next();
        const both_done = left_byte == null and right_byte == null;

        if (both_done) return .eq;
        if (left_byte == null) return .lt;
        if (right_byte == null) return .gt;
        if (left_byte.? != right_byte.?) return std.math.order(left_byte.?, right_byte.?);
    }

    return .eq;
}

pub fn names_equal(language: Language, pair: *const TextPair) bool {
    assert(pair.first.len <= std.math.maxInt(u32));
    assert(pair.second.len <= std.math.maxInt(u32));

    return name_order(language, pair) == .eq;
}

pub fn python_scope_of(node: View) ?View {
    assert(node == .python);
    assert(node.index() < node.node_count());

    return node.ancestor_among(comptime .initMany(&.{ .file, .function, .lambda, .@"struct" }));
}

fn build_python(
    source: []const u8,
    tables: *PythonTables,
    scratch: *Front.Scratch,
    options: *const Front.Options,
    flavor: SourceType.Flavor,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);

    const parse = scratch.python.?;
    const syntax = &tables.syntax;
    const parsed = parse_python(source, syntax, parse, options.python_version);

    tables.fault = parse.parser.confirmation.fault;

    if (parsed != .complete) return parsed;

    const semantic = if (tables.semantic) |*held| held else return .complete;
    const names = scratch.python_names.?;
    const annotation = scratch.python_annotation.?;

    const model = semantic.build(
        &.{
            .builtins = options.globals,
            .package_init = options.python_package_init,
            .raw = syntax.raw.const_slice(),
            .source = source,
            .stub = flavor == .stub,
            .tokens = syntax.tokens.slice(),
            .tree = &syntax.tree,
            .version = options.python_version,
        },
        &annotation.scratch,
    );

    if (model != .complete) return model;

    tables.flow.?.build(&.{
        .semantic = semantic,
        .source = source,
        .view = .init(&syntax.tree, syntax.tokens.slice(), syntax.raw.const_slice(), 0),
    });

    return check_python(
        source,
        tables,
        semantic,
        &names.spans,
        &parse.parser.confirmation,
        options.python_version,
    );
}

fn parse_python(
    source: []const u8,
    syntax: *SyntaxTablesType(python.Kind),
    parse: *ParseType(python),
    version: stdlib.PythonVersion,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(syntax.tree.count() == 0);

    syntax.tokens.clear();

    python.lex.lex_for(source, &syntax.tokens, version) catch return .{ .truncated = .tokens };
    raw_of(python.Kind, syntax.tokens.slice(), &syntax.raw) catch return .{ .truncated = .tokens };

    const built = parse.parser.build_for(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
        version,
    );

    const annotated = switch (built) {
        .complete => true,
        .too_deep => false,
        .truncated => |resource| resource == .diagnostics,
    };

    if (annotated) {
        python.lex.annotate_diagnostics(
            source,
            syntax.tokens.slice(),
            syntax.raw.const_slice(),
            syntax.tree.diagnostics.slice(),
            version,
        );

        parse.parser.confirmation.label(syntax.tree.diagnostics.slice());
    }

    return built;
}

fn check_python(
    source: []const u8,
    tables: *PythonTables,
    semantic: *const python.Semantic,
    names: *ArrayType(Span),
    confirmation: *python.confirm.Confirmation,
    version: stdlib.PythonVersion,
) Structure {
    assert(source.len <= std.math.maxInt(u32));

    const syntax = &tables.syntax;

    assert(syntax.tokens.count() == syntax.raw.count());
    assert(tables.checks.empty());
    assert(tables.warnings.empty());

    const outcome = check_with_warnings(
        &.{
            .raw = syntax.raw.const_slice(),
            .semantic = semantic,
            .source = source,
            .tokens = syntax.tokens.slice(),
            .tree = &syntax.tree,
            .version = version,
        },
        &tables.checks,
        &tables.warnings,
        names,
    );

    if (outcome.warnings == .warnings_full) assert(tables.warnings.full());

    switch (outcome.completion) {
        .complete, .errors_full => {
            reconcile_python(source, tables, confirmation, version);

            tables.fault = confirmation.fault;
        },
        .frames_full, .scratch_full => {},
    }

    return switch (outcome.completion) {
        .complete => .complete,
        .errors_full => .{ .truncated = .checks },
        .frames_full => .too_deep,
        .scratch_full => .{ .truncated = .bindings },
    };
}

fn reconcile_python(
    source: []const u8,
    tables: *PythonTables,
    confirmation: *python.confirm.Confirmation,
    version: stdlib.PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));

    const syntax = &tables.syntax;

    assert(syntax.tokens.count() == syntax.raw.count());

    const program: python.confirm.Program = .{
        .raw = syntax.raw.const_slice(),
        .source = source,
        .tokens = syntax.tokens.slice(),
        .version = version,
    };

    const is_unchecked = syntax.tree.diagnostics.count() > 0 or tables.checks.empty();
    const phase: check_order.Phase = if (is_unchecked)
        .parse
    else
        check_order.phase_of(tables.checks.get(0), source, version);

    confirmation.reconcile(&program, &syntax.tree.diagnostics, &tables.checks);

    warning_reach.settle(
        &.{
            .checks = tables.checks.const_slice(),
            .confirmation = confirmation,
            .diagnostics = syntax.tree.diagnostics.const_slice(),
            .phase = phase,
            .program = &program,
        },
        &tables.warnings,
    );
}

fn build_zig(
    source: []const u8,
    tables: *ZigTables,
    scratch: *Front.Scratch,
    globals: []const []const u8,
    flavor: SourceType.Flavor,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tables.syntax.tree.count() == 0);
    assert(globals.len <= std.math.maxInt(u32));
    assert(flavor == .plain or flavor == .zon);

    const parse = scratch.zig.?;
    const syntax = &tables.syntax;
    const source_type: SourceType = .{ .flavor = flavor, .language = .zig };

    syntax.lex_source(source, source_type) catch return .{ .truncated = .tokens };

    const zon = flavor == .zon;
    const build = if (zon) &zig.Parser.build_zon else &zig.Parser.build;

    const built = build(
        &parse.parser,
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &parse.events,
        &syntax.tree,
    );

    if (built != .complete) return built;

    const semantic = if (tables.semantic) |*held| held else return .complete;

    const model = semantic.build(
        source,
        syntax.tokens.slice(),
        syntax.raw.const_slice(),
        &syntax.tree,
        globals,
    );

    if (model != .complete) return model;
    if (syntax.tree.diagnostic_slice().len > 0) return .complete;

    return check_zig(source, tables, &scratch.zig_astgen.?.scratch, zon);
}

fn check_zig(
    source: []const u8,
    tables: *ZigTables,
    astgen: *zig.astgen.Scratch,
    zon: bool,
) Structure {
    assert(source.len <= std.math.maxInt(u32));

    const syntax = &tables.syntax;

    assert(syntax.tokens.count() == syntax.raw.count());
    assert(tables.check_notes.empty());
    assert(tables.checks.empty());

    const generate = if (zon) &zig.astgen.generate_zon else &zig.astgen.generate;

    const completion = generate(
        &.{
            .raw = syntax.raw.const_slice(),
            .source = source,
            .tokens = syntax.tokens.slice(),
            .tree = &syntax.tree,
        },
        astgen,
        &tables.checks,
        &tables.check_notes,
    );

    if (completion == .errors_full) assert(tables.checks.full());

    if (completion == .complete) {
        if (astgen.notes_truncated) assert(tables.check_notes.full());
    }

    return switch (completion) {
        .bindings_full => .{ .truncated = .bindings },
        .complete => if (astgen.notes_truncated) .{ .truncated = .checks } else .complete,
        .entries_full => .{ .truncated = .scopes },
        .errors_full => .{ .truncated = .checks },
        .frames_full => .too_deep,
    };
}

fn javascript_token_names_of() [javascript_token_count][]const u8 {
    @setEvalBranchQuota(100_000);

    var table: [javascript_token_count][]const u8 = undefined;

    inline for (0..javascript_token_count) |index| {
        const kind = comptime javascript.Kind.of_u16(@intCast(index)).?;

        comptime assert(kind.is_token());

        table[index] = comptime javascript_token_label(kind);

        assert(table[index].len > 0);
    }

    return table;
}

fn javascript_token_label(comptime kind: javascript.Kind) []const u8 {
    comptime assert(kind.is_token());

    const raw_name = @tagName(kind);

    if (std.mem.endsWith(u8, raw_name, "_keyword")) {
        return "'" ++ raw_name[0 .. raw_name.len - "_keyword".len] ++ "'";
    }

    for (javascript_token_labels) |entry| {
        if (entry.kind == kind) return entry.text;
    }

    @compileError("missing token label for javascript token " ++ raw_name);
}

fn javascript_token_name(kind: javascript.Kind) []const u8 {
    assert(kind.is_token());
    assert(kind.to_u16() < javascript_token_names.len);

    const text = javascript_token_names[kind.to_u16()];

    assert(text.len > 0);

    return text;
}

fn parsed_test(front: *Front, scratch: *Front.Scratch, source: []const u8) Front.Error!void {
    assert(source.len <= std.math.maxInt(u32));

    return front.parse(scratch, .of(front.language), source, &options_test);
}

test Front {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.python), source_python_test, &.{});

    const root = front.root_as(python.ast.View);

    try std.testing.expectEqual(python.Kind.module, root.kind());
    try std.testing.expectEqual(3, front.bindings().count());
    try std.testing.expectEqual(0, front.diagnostics().len);
    try std.testing.expectEqual(1, front.nodes_of(.function).len);

    var tight = capacity_test;
    tight.token_count_max = 8;

    var small: Front = undefined;

    try small.init(gpa, &tight, .python);
    defer small.deinit(gpa);

    const refused = small.parse(&scratch, .of(.python), source_python_test, &.{});

    try std.testing.expectError(error.TokensExhausted, refused);
    try std.testing.expectEqual(0, small.node_count());
}

test "a zig front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.zig));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .zig);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(3, bindings.count());
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_named, front.facts()[0].kind);
    try std.testing.expectEqual(1, front.nodes_of(.function).len);

    var top = bindings.members_of(0);
    const top_first = top.next();
    const top_second = top.next();
    const top_third = top.next();

    try std.testing.expectEqual(0, top_first.?);
    try std.testing.expectEqual(1, top_second.?);
    try std.testing.expectEqual(null, top_third);

    var uses = bindings.references_of(2);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a css front records its import and binds no name" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.css));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .css);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_css_test);

    const bindings = front.bindings();
    const facts = front.facts();

    try std.testing.expect(bindings == .empty);
    try std.testing.expectEqual(0, bindings.scope_count());
    try std.testing.expectEqual(1, facts.len);
    try std.testing.expectEqual(.import_side_effect, facts[0].kind);
    try std.testing.expectEqualStrings("reset.css", facts[0].specifier.text(source_css_test));
    try std.testing.expect(front.node_count() > 0);
}

test "a go front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.go));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .go);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_go_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(3, bindings.count());
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_named, front.facts()[0].kind);
    try std.testing.expectEqual(0, front.facts()[0].binding.unwrap());
    try std.testing.expectEqual(1, front.nodes_of(.function).len);

    var uses = bindings.references_of(2);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_go_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a javascript front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.javascript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .javascript);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_javascript_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(2, bindings.count());
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_default, front.facts()[0].kind);
    try std.testing.expectEqual(0, front.facts()[0].binding.unwrap());

    var uses = bindings.references_of(0);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_javascript_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a tsx front reads its component through the typescript tables" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .typescript);
    defer front.deinit(gpa);

    const tsx: SourceType = .{ .flavor = .tsx, .language = .typescript };

    try front.parse(&scratch, tsx, source_tsx_test, &options_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(SourceType.Flavor.tsx, front.flavor);
    try std.testing.expectEqual(2, bindings.count());
    try std.testing.expectEqual(.import, bindings.at(0).class);

    var uses = bindings.references_of(0);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("Comp", use.name.text(source_tsx_test));
    try std.testing.expectEqual(null, use_after);
}

test "a typescript front exports an interface through the type space" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .typescript);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_typescript_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(1, bindings.count());
    try std.testing.expectEqual(.type, bindings.at(0).class);
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.export_named, front.facts()[0].kind);
    try std.testing.expectEqual(0, front.facts()[0].binding.unwrap());
}

test "an odin front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.odin));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .odin);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_odin_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(3, bindings.count());
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_named, front.facts()[0].kind);
    try std.testing.expectEqual(0, front.facts()[0].binding.unwrap());

    var uses = bindings.references_of(2);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_odin_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a python front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_python_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(3, bindings.count());
    try std.testing.expectEqual(.import, bindings.at(0).class);
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_named, front.facts()[0].kind);
    try std.testing.expectEqual(0, front.facts()[0].binding.unwrap());
    try std.testing.expectEqual(0, python_checks_of(&front).len);

    var uses = bindings.references_of(2);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_python_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a python method is a function under a type scope" {
    const gpa = std.testing.allocator;
    const source = "class Held:\n    def run(self):\n        return self\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source);

    const bindings = front.bindings();
    var found = false;

    for (0..bindings.count()) |index| {
        const binding = bindings.at(@intCast(index));
        if (binding.class != .function) continue;

        try std.testing.expectEqual(.type, bindings.scope_at(binding.scope).class);

        found = true;
    }

    try std.testing.expect(found);
}

test "a python front that cannot finish keeps nothing" {
    const gpa = std.testing.allocator;
    const capacity = capacity_shrunk(&capacity_test, 7);
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .python);
    defer front.deinit(gpa);

    const parsed = parsed_test(&front, &scratch, source_python_test);

    try std.testing.expectError(error.TokensExhausted, parsed);
    try std.testing.expectEqual(0, front.node_count());
    try std.testing.expectEqual(0, front.bindings().scope_count());
    try std.testing.expectEqual(0, front.facts().len);
    try std.testing.expectEqual(0, python_checks_of(&front).len);
}

test "a python front reports a return outside a function" {
    const gpa = std.testing.allocator;
    const source = "value = 1\nreturn value\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source);

    const checks = python_checks_of(&front);

    try std.testing.expectEqual(1, checks.len);
    try std.testing.expectEqual(.return_outside_function, checks[0].kind);
    try std.testing.expectEqualStrings("return value", checks[0].span.text(source));
}

test "a python front reports compile warnings separately from check errors" {
    const source = "assert (1, 2)\nx = '\\d'\n";
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    try held.parse(source, &options_test);

    const warnings = python_warnings_of(&held.front);

    try std.testing.expectEqual(0, python_checks_of(&held.front).len);
    try std.testing.expectEqual(2, warnings.len);
    try std.testing.expectEqual(.invalid_escape, warnings[0].kind);
    try std.testing.expectEqual(.deprecation, warnings[0].category);
    try std.testing.expectEqual(.assert_tuple, warnings[1].kind);
    try std.testing.expectEqual(.syntax, warnings[1].category);

    try held.parse(source_python_test, &options_test);

    try std.testing.expectEqual(0, python_warnings_of(&held.front).len);

    var syntax_only: Held = undefined;

    try syntax_only.init(&capacity_syntax_test, .python);
    defer syntax_only.deinit();

    try syntax_only.parse(source, &options_test);

    try std.testing.expectEqual(0, python_warnings_of(&syntax_only.front).len);

    var zig_held: Held = undefined;

    try zig_held.init(&capacity_test, .zig);
    defer zig_held.deinit();

    try zig_held.parse(source_test, &options_test);

    try std.testing.expectEqual(0, python_warnings_of(&zig_held.front).len);
}

test "python_call_targets handles cyclic aliases, bad unpacks, and global defs" {
    const source =
        \\def f(n):
        \\    return g(n) + bad(n) + cyc(n)
        \\
        \\def install():
        \\    global g
        \\    def g(n):
        \\        return f(n - 1)
        \\
        \\def g(n):
        \\    return n
        \\
        \\bad, extra = (f,)
        \\cyc = cyc_other
        \\cyc_other = cyc
        \\
    ;

    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    try held.parse(source, &options_test);

    const semantic = switch (held.front.bindings()) {
        .python => |value| value,
        else => unreachable,
    };

    var targets: [8]u32 = undefined;
    var g_count: u32 = 0;
    var bad_count: u32 = 0;
    var cyc_count: u32 = 0;

    for (0..semantic.reference_count()) |position| {
        const index: u32 = @intCast(position);
        const reference = semantic.reference_at(index);
        if (reference.context != .load) continue;
        if (reference.scope != 1) continue;

        const name = reference.name.text(source);
        const count = python_call_targets(&held.front, semantic, index, &targets);

        if (std.mem.eql(u8, name, "g")) g_count = count;
        if (std.mem.eql(u8, name, "bad")) bad_count = count;
        if (std.mem.eql(u8, name, "cyc")) cyc_count = count;
    }

    try std.testing.expectEqual(2, g_count);
    try std.testing.expectEqual(0, bad_count);
    try std.testing.expectEqual(0, cyc_count);
}

test "a zig front with a syntax error still binds and names what it found" {
    const gpa = std.testing.allocator;
    const source = "const a = 1;\nfn f() void { return ) }\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.zig));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .zig);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source);

    try std.testing.expect(front.has_diagnostics());
    try std.testing.expect(front.bindings().count() > 0);

    const held = front.diagnostics()[0];
    var buffer: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try front.diagnostic_write(held, &out);
    try std.testing.expectEqualStrings("paren_close", front.kind_name(held.found.?).?);
    try std.testing.expectEqualStrings("semicolon", front.kind_name(held.expected.?).?);
    try std.testing.expectEqualStrings("expected ';' after statement", out.buffered());
}

test "a zig front names the byte a literal cannot hold" {
    const Case = struct {
        length: u32,
        message: []const u8,
        offset: u32,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .length = 4,
            .message = "string literal contains invalid byte: '\\t'",
            .offset = 12,
            .source = "const s = \"a\tb\";\n",
        },
        .{
            .length = 0,
            .message = "string literal contains invalid byte: '\\n'",
            .offset = 12,
            .source = "const s = \"a\nb\";\n",
        },
        .{
            .length = 3,
            .message = "character literal contains invalid byte: '\\x00'",
            .offset = 24,
            .source = "const c = 1;\nconst d = '\x00';\n",
        },
        .{
            .length = 2,
            .message = "comment contains invalid byte: '\\r'",
            .offset = 4,
            .source = "// a\rb\n",
        },
        .{
            .length = 0,
            .message = "string literal contains invalid byte: '\\x00'",
            .offset = 12,
            .source = "const s = \"a",
        },
    };

    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    for (cases) |case| {
        try held.parse(case.source, &options_test);

        const diagnostics = held.front.diagnostics();

        try std.testing.expectEqual(1, diagnostics.len);
        try std.testing.expectEqual(.invalid_byte, diagnostics[0].kind);
        try std.testing.expectEqual(case.offset, diagnostics[0].span.offset);
        try std.testing.expectEqual(case.length, diagnostics[0].span.length);

        var buffer: [128]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try held.front.diagnostic_write(diagnostics[0], &out);
        try std.testing.expectEqualStrings(case.message, out.buffered());
    }
}

test "a zig front that cannot finish keeps nothing" {
    const gpa = std.testing.allocator;
    const capacity = capacity_shrunk(&capacity_test, 7);
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.zig));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .zig);
    defer front.deinit(gpa);

    const parsed = parsed_test(&front, &scratch, source_test);

    try std.testing.expectError(error.TokensExhausted, parsed);
    try std.testing.expectEqual(0, front.node_count());
    try std.testing.expect(front.bindings() == .empty);
    try std.testing.expectEqual(0, front.bindings().count());
    try std.testing.expectEqual(0, front.bindings().scope_count());
    try std.testing.expectEqual(0, front.facts().len);
}

test "a zig front reports an unused local constant where ast-check does" {
    const source = "fn f() void {\n    const a = 1;\n}\n";
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.parse(source, &options_test);

    const checks = zig_checks_of(&held.front);

    try std.testing.expectEqual(1, checks.len);
    try std.testing.expectEqualStrings("unused local constant", checks[0].kind.message());
    try std.testing.expectEqualStrings("a", checks[0].span.text(source));
    try std.testing.expectEqual(24, checks[0].span.offset);
}

test "a zig front reports a for capture error beside the other compile errors" {
    const source = "const y = missing;\n" ++
        "test {\n" ++
        "    const a = [_]u8{1};\n" ++
        "    for (a, 0..) |v| {\n" ++
        "        _ = v;\n" ++
        "    }\n" ++
        "}\n" ++
        "test {\n" ++
        "    for (y) |v, i| {\n" ++
        "        _ = v;\n" ++
        "        _ = i;\n" ++
        "    }\n" ++
        "}\n";

    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.parse(source, &options_test);

    const checks = zig_checks_of(&held.front);

    try std.testing.expect(!held.front.has_diagnostics());
    try std.testing.expectEqual(3, checks.len);
    try std.testing.expectEqual(.identifier_undeclared, checks[0].kind);
    try std.testing.expectEqual(10, checks[0].span.offset);
    try std.testing.expectEqual(.for_input_uncaptured, checks[1].kind);
    try std.testing.expectEqual(62, checks[1].span.offset);
    try std.testing.expectEqual(63, checks[1].main);
    try std.testing.expectEqualStrings("0..", checks[1].span.text(source));
    try std.testing.expectEqual(.for_capture_extra, checks[2].kind);
    try std.testing.expectEqual(119, checks[2].span.offset);

    var buffer: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try zig_check_write(&held.front, checks[0], &out);
    try std.testing.expectEqualStrings("use of undeclared identifier 'missing'", out.buffered());
}

test "a zig front with a parse error reports no compile errors" {
    const source = "const a = b;\nfn f() void { return ) }\n";
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.parse(source, &options_test);

    try std.testing.expect(held.front.has_diagnostics());
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);
}

test "a zig front parses a zon source as one expression" {
    const source = ".{ .x = 1, .y = .{ .z = nan } }\n";
    const source_type: SourceType = .{ .flavor = .zon, .language = .zig };
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.front.parse(&held.scratch, source_type, source, &options_test);

    const tree = &held.front.tables.zig.syntax.tree;
    const expression = tree.child_first_of(0).?;

    try std.testing.expectEqual(.struct_init_dot, tree.kind_at(expression));
    try std.testing.expectEqual(null, tree.sibling_next_of(expression));
    try std.testing.expect(!held.front.has_diagnostics());
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);

    try held.front.parse(&held.scratch, source_type, ".{};\n", &options_test);

    const diagnostics = held.front.diagnostics();

    try std.testing.expectEqual(1, diagnostics.len);
    try std.testing.expectEqual(.unexpected_token, diagnostics[0].kind);
    try std.testing.expectEqual(3, diagnostics[0].span.offset);

    try held.front.parse(&held.scratch, source_type, ".{ .a = \"b\tc\" }\n", &options_test);

    const broken = held.front.diagnostics();

    try std.testing.expectEqual(1, broken.len);
    try std.testing.expectEqual(.expected_expression, broken[0].kind);
    try std.testing.expectEqual(8, broken[0].span.offset);
}

test "a zig front runs zongen checks on a zon source" {
    const source_type: SourceType = .{ .flavor = .zon, .language = .zig };
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.front.parse(&held.scratch, source_type, "0012\n", &options_test);

    const checks = zig_checks_of(&held.front);

    try std.testing.expectEqual(1, checks.len);
    try std.testing.expectEqual(.number_leading_zero, checks[0].kind);
    try std.testing.expectEqual(0, checks[0].span.offset);

    try held.front.parse(&held.scratch, source_type, "0012;\n", &options_test);

    try std.testing.expect(held.front.has_diagnostics());
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);

    try held.front.parse(&held.scratch, source_type, ".{ .a = 1 }\n", &options_test);

    try std.testing.expect(!held.front.has_diagnostics());
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);

    var syntax_only: Held = undefined;

    try syntax_only.init(&capacity_syntax_test, .zig);
    defer syntax_only.deinit();

    try syntax_only.front.parse(&syntax_only.scratch, source_type, "0012\n", &options_test);

    try std.testing.expect(!syntax_only.front.has_diagnostics());
    try std.testing.expectEqual(0, zig_checks_of(&syntax_only.front).len);
}

test "a zig front clears its compile errors when it parses again" {
    const source = "fn f() void {\n    const a = 1;\n}\n";
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.parse(source, &options_test);
    try std.testing.expectEqual(1, zig_checks_of(&held.front).len);

    try held.parse(source_test, &options_test);
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);
}

test "a front reads a source as a fresh front does whatever it read before" {
    try expect_reusable(.go, &.{
        "package p\nfunc f[T any](a T, b ...int) (c int) { switch x := a.(type) { case int: } }\n",
        "package p\ntype S struct { a, b int `json:\"a\"`; *B }\nvar x = S{a: 1, b: \n",
        "package p\nfunc f() { for i := range 3 { go func() { <-c }() }; if a { } else b }\n",
        "((((((((((a\n",
    });
    try expect_reusable(.javascript, &.{
        "const f = async ({a, b = 1}, ...c) => { for await (const d of c) yield d; };\n",
        "class A extends B { static #x = 1; get y() { return super.y } static { `${a}` \n",
        "a ? (b, c) : d => ({ e })\nlabel: for (;;) { break label }\n",
        "x = /re[/]/g.test(`a${`b`}`) / 2; ((((((((((a\n",
    });
    try expect_reusable(.odin, &.{
        "package p\nwhen A { f :: proc(a: int, b := 2) -> (x: int, ok: bool) { return 1, x } }\n",
        "package p\nf :: proc(a: $T, b: ..any) where size_of(T) > 1 { switch x in y { case c: } \n",
        "a: [dynamic]int = {1, 2\n",
        "package p\nS :: struct #packed { using a: B, c: [4]f32 `t` }\nx := S{c = {1 = 2}}.c[0]\n",
        "package p\nf :: proc() { if x := 1; x { for i in 0..<4 do g(i) } else when y { } ((((a \n",
    });
    try expect_reusable(.python, &.{
        "async def f(a, *, b=1, **c):\n    return [x async for x in a if x]\n",
        "match a:\n    case {'b': c, **d} if c: pass\n",
        "f'{a!r:>{b}}' 'c\n",
        "class A(B, metaclass=C):\n    x: int = (1,\n",
    });
    try expect_reusable(.rust, &.{
        "fn f<T: A + B>(x: u8) -> u8 { match x { a | b if x.0.1 > 2 => 1, 0..=4 => 2, _ => 3 } }\n",
        "/// pending\nstruct S { a: !, b: dyn A + \n",
        "fn f() { let a = b < c >> d; \"abc\n",
        "impl<const N: usize> A for B { async unsafe extern \"C\" fn f( } )\n",
        "fn f() { ((((((((((a \n/// pending",
    });
    try expect_reusable(.typescript, &.{
        "function f<T extends A>(this: B, a?: T): a is C { return <D>a as E; }\n",
        "type A<T> = T extends (infer U extends B)[] ? U : { readonly [K in keyof T]?: T[K] }\n",
        "abstract class A<T> { constructor(private a: B) {} abstract b(): void; declare c: \n",
        "enum A { B = 1, C }\nnamespace D.E { export import F = G.H }\n",
    });
    try expect_reusable(.zig, &.{
        "const a = struct { fn f(b: u8) !void { while (b) |c| : (d += 1) { _ = c; } } };\n",
        "fn f() void { if (a) b else c }\n",
        "const a = (((((((((( b;\n",
        "fn f() void { switch (a) { 1...2 => |b| b, else => {} } asm volatile (\"\" : : : .{}); \n",
        "const a: *align(4) const [2:0]u8 = .{ .b = .{1}, \"c\\q\" };\n",
    });
}

fn expect_reusable(language: Language, sources: []const []const u8) !void {
    assert(sources.len > 1);
    assert(language != .markup);

    var reused: Held = undefined;

    try reused.init(&capacity_test, language);
    defer reused.deinit();

    for (sources) |source| {
        var fresh: Held = undefined;

        try fresh.init(&capacity_test, language);
        defer fresh.deinit();

        try fresh.parse(source, &options_test);

        for (sources) |earlier| {
            try reused.parse(earlier, &options_test);
            try reused.parse(source, &options_test);
            try expect_fronts_agree(.{ .fresh = &fresh.front, .reused = &reused.front });
        }
    }
}

fn expect_fronts_agree(options: struct { fresh: *const Front, reused: *const Front }) !void {
    assert(options.fresh.language == options.reused.language);
    assert(options.fresh.source.len == options.reused.source.len);

    try std.testing.expectEqual(options.fresh.outcome, options.reused.outcome);

    try std.testing.expectEqualSlices(
        Front.Diagnostic,
        options.fresh.diagnostics(),
        options.reused.diagnostics(),
    );

    try std.testing.expectEqual(options.fresh.node_count(), options.reused.node_count());

    for (0..options.fresh.node_count()) |index| {
        const node: u32 = @intCast(index);
        const wanted = options.fresh.view(node).?;
        const found = options.reused.view(node).?;

        try std.testing.expectEqual(wanted.span(), found.span());

        switch (wanted) {
            inline else => |held, tag| {
                const other = @field(found, @tagName(tag));

                try std.testing.expectEqual(held.kind(), other.kind());
            },
        }

        const parent_wanted: ?u32 = if (wanted.parent()) |held| held.index() else null;
        const parent_found: ?u32 = if (found.parent()) |held| held.index() else null;

        try std.testing.expectEqual(parent_wanted, parent_found);
    }
}

test "a zig front exposes parser notes and astgen notes and clears them on reparse" {
    var held: Held = undefined;

    try held.init(&capacity_test, .zig);
    defer held.deinit();

    try held.parse("struct Foo {};\n", &options_test);

    const diagnostics = held.front.diagnostics();

    try std.testing.expectEqual(2, diagnostics.len);
    try std.testing.expect(!diagnostics[0].is_note);
    try std.testing.expect(diagnostics[1].is_note);

    var buffer: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try held.front.diagnostic_write(diagnostics[0], &out);
    try std.testing.expectEqualStrings("'struct Foo' is invalid", out.buffered());

    out = .fixed(&buffer);

    try held.front.diagnostic_write(diagnostics[1], &out);
    try std.testing.expectEqualStrings(
        "to declare a container do 'const Foo = struct'",
        out.buffered(),
    );

    try held.parse("fn f() void { var a: u8 = 1; _ = a; }\n", &options_test);

    const checks = zig_checks_of(&held.front);

    try std.testing.expectEqual(1, checks.len);

    const notes = zig_check_notes_of(&held.front, checks[0]);

    try std.testing.expectEqual(1, notes.len);

    out = .fixed(&buffer);

    try zig_check_note_write(&held.front, notes[0], &out);
    try std.testing.expectEqualStrings("consider using 'const'", out.buffered());

    try held.parse(source_test, &options_test);
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);
}

test "a zig front without semantic capacity runs no compile checks" {
    const source = "fn f() void {\n    const a = 1;\n}\n";
    var held: Held = undefined;

    try held.init(&capacity_syntax_test, .zig);
    defer held.deinit();

    try held.parse(source, &options_test);

    try std.testing.expect(held.front.node_count() > 0);
    try std.testing.expectEqual(0, zig_checks_of(&held.front).len);
}

test "a zig front with more compile errors than its table holds reports checks truncated" {
    var capacity = capacity_test;
    capacity.event_count_max = 1 << 16;
    capacity.node_count_max = 1 << 14;
    capacity.token_count_max = 1 << 14;
    capacity.semantic.?.scope_count_max = 1 << 11;

    var held: Held = undefined;

    try held.init(&capacity, .zig);
    defer held.deinit();

    const test_count = zig.astgen.error_count_max_default + 1;
    const repeated: [test_count][20]u8 = @splat("test {\n    break;\n}\n".*);
    const source: []const u8 = std.mem.asBytes(&repeated);

    try std.testing.expectError(error.ChecksExhausted, held.parse(source, &options_test));
    try std.testing.expectEqual(Structure{ .truncated = .checks }, held.front.outcome.?);
    try std.testing.expectEqual(0, held.front.node_count());

    const kept = zig_checks_of(&held.front);

    try std.testing.expectEqual(zig.astgen.error_count_max_default, kept.len);
    try std.testing.expectEqual(.break_outside_loop, kept[0].kind);
    try std.testing.expectEqual(11, kept[0].span.offset);
    try std.testing.expectEqual(20_471, kept[kept.len - 1].span.offset);

    var syntax_only: Held = undefined;

    try syntax_only.init(&capacity_syntax_test_expanded(&capacity), .zig);
    defer syntax_only.deinit();

    try syntax_only.parse(source, &options_test);

    var errors: ArrayType(CompileError) = try .init(
        std.testing.allocator,
        zig.astgen.error_count_max_default,
    );

    defer errors.deinit(std.testing.allocator);

    var notes: ArrayType(CompileErrorNote) = try .init(
        std.testing.allocator,
        zig.astgen.note_count_max_default,
    );

    defer notes.deinit(std.testing.allocator);

    const syntax = syntax_of(&syntax_only.front, zig.Kind).?;

    const completion = zig.astgen.generate(
        &.{
            .raw = syntax.kinds,
            .source = source,
            .tokens = syntax.tokens,
            .tree = syntax.tree,
        },
        &held.scratch.zig_astgen.?.scratch,
        &errors,
        &notes,
    );

    try std.testing.expectEqual(.errors_full, completion);
    try std.testing.expectEqual(zig.astgen.error_count_max_default, errors.count());
    try std.testing.expectEqual(.break_outside_loop, errors.get(0).kind);
    try std.testing.expectEqual(11, errors.get(0).span.offset);
    try std.testing.expectEqual(20_471, errors.get(errors.count() - 1).span.offset);
}

test "a zig front with more compile notes than its table holds reports checks truncated" {
    const gpa = std.testing.allocator;
    const field_count = zig.astgen.note_count_max_default + 200;
    const repeated: [field_count][7]u8 = @splat("f: u8,\n".*);
    const prefix = "const S = struct {\n";
    const suffix = "};\n";
    const buffer = try gpa.alloc(u8, prefix.len + repeated.len * 7 + suffix.len);
    defer gpa.free(buffer);

    @memcpy(buffer[0..prefix.len], prefix);
    @memcpy(buffer[prefix.len .. prefix.len + repeated.len * 7], std.mem.asBytes(&repeated));
    @memcpy(buffer[prefix.len + repeated.len * 7 ..], suffix);

    var capacity = capacity_test;
    capacity.event_count_max = 1 << 18;
    capacity.node_count_max = 1 << 16;
    capacity.token_count_max = 1 << 16;
    capacity.semantic.?.binding_count_max = 1 << 14;
    capacity.semantic.?.reference_count_max = 1 << 14;
    capacity.semantic.?.scope_count_max = 1 << 12;

    var held: Held = undefined;

    try held.init(&capacity, .zig);
    defer held.deinit();

    try std.testing.expectError(error.ChecksExhausted, held.parse(buffer, &options_test));
    try std.testing.expectEqual(Structure{ .truncated = .checks }, held.front.outcome.?);

    const kept_checks = zig_checks_of(&held.front);

    try std.testing.expectEqual(1, kept_checks.len);
    try std.testing.expectEqual(
        zig.astgen.note_count_max_default,
        zig_check_notes_of(&held.front, kept_checks[0]).len,
    );

    var syntax_only: Held = undefined;

    try syntax_only.init(&capacity_syntax_test_expanded(&capacity), .zig);
    defer syntax_only.deinit();

    try syntax_only.parse(buffer, &options_test);

    var errors: ArrayType(CompileError) = try .init(gpa, zig.astgen.error_count_max_default);
    defer errors.deinit(gpa);

    var notes: ArrayType(CompileErrorNote) = try .init(gpa, zig.astgen.note_count_max_default);
    defer notes.deinit(gpa);

    const syntax = syntax_of(&syntax_only.front, zig.Kind).?;

    const completion = zig.astgen.generate(
        &.{
            .raw = syntax.kinds,
            .source = buffer,
            .tokens = syntax.tokens,
            .tree = syntax.tree,
        },
        &held.scratch.zig_astgen.?.scratch,
        &errors,
        &notes,
    );

    try std.testing.expectEqual(.complete, completion);
    try std.testing.expect(held.scratch.zig_astgen.?.scratch.notes_truncated);
    try std.testing.expectEqual(1, errors.count());
    try std.testing.expectEqual(zig.astgen.note_count_max_default, notes.count());
    try std.testing.expectEqual(zig.astgen.note_count_max_default, errors.get(0).note_count);
}

fn capacity_syntax_test_expanded(base: *const Front.Capacity) Front.Capacity {
    assert(base.node_count_max > 0);
    assert(base.token_count_max > 0);

    var copy = base.*;
    copy.semantic = null;

    return copy;
}

test "a syntax front parses and binds nothing" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_syntax_test, .initOne(.zig));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_syntax_test, .zig);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_test);

    try std.testing.expect(front.node_count() > 0);
    try std.testing.expectEqual(0, front.bindings().count());
    try std.testing.expectEqual(0, front.facts().len);

    front.clear();

    try std.testing.expectEqual(null, front.outcome);
}

test "a front without semantic capacity resolves nothing" {
    var python_held: Held = undefined;

    try python_held.init(&capacity_syntax_test, .python);
    defer python_held.deinit();

    var zig_held: Held = undefined;

    try zig_held.init(&capacity_syntax_test, .zig);
    defer zig_held.deinit();

    try python_held.parse(source_python_test, &options_test);
    try zig_held.parse(source_test, &options_test);
    try std.testing.expect(python_held.front.node_count() > 0);
    try std.testing.expect(zig_held.front.node_count() > 0);
    try std.testing.expectEqual(0, python_held.front.bindings().count());
    try std.testing.expectEqual(0, python_held.front.facts().len);
    try std.testing.expectEqual(0, python_checks_of(&python_held.front).len);
}

test "a node holding more children than the old cap iterates them all" {
    const statement_count = (1 << 16) + 1;
    const repeated: [statement_count][2]u8 = @splat("a\n".*);
    var capacity = capacity_syntax_test;
    capacity.event_count_max = 1 << 20;
    capacity.node_count_max = 1 << 18;
    capacity.token_count_max = 1 << 18;

    var held: Held = undefined;

    try held.init(&capacity, .python);
    defer held.deinit();

    const source: []const u8 = std.mem.asBytes(&repeated);

    try held.parse(source, &options_test);

    const children = held.front.root().?.children();

    try std.testing.expectEqual(statement_count, children.count());
}

test "a shrunk limit never reaches zero" {
    try std.testing.expectEqual(1, count_shrunk(1, 7));
    try std.testing.expectEqual(8, count_shrunk(1 << 10, 7));
    try std.testing.expectEqual(1, capacity_shrunk(&capacity_test, 31).node_count_max);
}

const options_markup_test: Front.Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = vocabulary_test,
};

const vocabulary_test: markup_module.Vocabulary = .{
    .dialect = .html,
    .end_prefix = "end",
    .extends_tags = &.{"extends"},
    .only_word = "only",
    .raw_text_tags = &.{
        .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    },
    .specifications = &.{.{ .intermediates = &.{.{ .name = "else" }}, .name = "if" }},
    .template_imports = &.{ "extends", "include" },
};

fn markup_built_test(
    held: *Held,
    source: []const u8,
    vocabulary: markup_module.Vocabulary,
) (error{OutOfMemory} || Front.Error)!void {
    assert(source.len <= std.math.maxInt(u32));

    var options = options_markup_test;

    options.vocabulary = vocabulary;
    options.vocabulary.template_imports = vocabulary_test.template_imports;

    try held.init(&capacity_test, .markup);
    errdefer held.deinit();

    assert(held.front.markup() != null);

    try held.parse(source, &options);
}

test "a markup front pairs its blocks and kinds its facts" {
    const source = "{% extends 'b.html' %}{% if a %}{% include 'c.html' only %}{% endif %}";
    var held_test: Held = undefined;

    try markup_built_test(&held_test, source, vocabulary_test);
    defer held_test.deinit();

    const front = &held_test.front;
    const blocks = front.markup().?.blocks();
    var closed_count: u32 = 0;

    for (blocks.block_slice()) |*block| {
        if (block.is_closed()) closed_count += 1;
    }

    try std.testing.expectEqual(Structure.complete, front.outcome.?);
    try std.testing.expectEqual(1, closed_count);
    try std.testing.expectEqual(0, blocks.unmatched_closer_slice().len);
    try std.testing.expectEqual(Front.Fact.Kind.extends, front.facts()[0].kind);

    try std.testing.expectEqual(
        Front.Fact.Kind{ .include = .{ .only = true } },
        front.facts()[1].kind,
    );

    const held = front.markup().?;

    try std.testing.expectEqual(markup_module.Kind.document, held.root().kind());
    try std.testing.expectEqual(front.node_count(), held.node_count());
}

test "a django if with forty elif branches keeps the facts of its template" {
    var buffer: [1 << 10]u8 = undefined;
    const head = "{% extends \"base.html\" %}{% block a %}{% if x == 0 %}0";
    var length: usize = head.len;

    @memcpy(buffer[0..head.len], head);

    for (1..41) |branch| {
        const written = try std.mem.print(
            buffer[length..],
            "{{% elif x == {d} %}}{d}",
            .{ branch, branch },
        );

        length += written.len;
    }

    const tail = try std.mem.print(buffer[length..], "{{% endif %}}{{% endblock %}}", .{});
    const source = buffer[0 .. length + tail.len];
    var held_test: Held = undefined;

    try markup_built_test(&held_test, source, markup_module.django.vocabulary);
    defer held_test.deinit();

    const front = &held_test.front;
    const blocks = front.markup().?.blocks();
    var branch_count_max: u32 = 0;

    for (blocks.block_slice()) |*block| {
        try std.testing.expect(block.is_closed());

        const intermediate_count: u32 = @intCast(blocks.intermediates_of(block).len);
        branch_count_max = @max(branch_count_max, intermediate_count);
    }

    try std.testing.expectEqual(Structure.complete, front.outcome.?);
    try std.testing.expect(!front.has_diagnostics());
    try std.testing.expectEqual(40, branch_count_max);
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(Front.Fact.Kind.extends, front.facts()[0].kind);
    try std.testing.expectEqualStrings("base.html", front.facts()[0].specifier.text(source));
}

test "a truncated lex keeps the tree" {
    const repeated: [64][8]u8 = @splat("<p>a</p>".*);
    const source: []const u8 = std.mem.asBytes(&repeated);
    var held: Held = undefined;

    try held.init(&capacity_shrunk(&capacity_test, 7), .markup);
    defer held.deinit();

    const parsed = held.parse(source, &options_markup_test);

    try std.testing.expectError(error.TokensExhausted, parsed);

    const front = &held.front;

    try std.testing.expect(front.node_count() > 0);
    try std.testing.expect(front.markup().?.tokens().len > 0);
}

test "a block map past its tag table truncates the front" {
    const source = "{% if a %}{% if b %}{% endif %}{% endif %}";
    var capacity = capacity_test;
    capacity.tag_count_max = 2;

    var held: Held = undefined;

    try held.init(&capacity, .markup);
    defer held.deinit();

    const parsed = held.parse(source, &options_markup_test);

    try std.testing.expectError(error.TagsExhausted, parsed);
}

test "an empty vocabulary pairs nothing and includes everything" {
    const source = "{% extends 'b.html' %}{% if a %}{% endif %}";
    var held: Held = undefined;

    try markup_built_test(&held, source, .empty);
    defer held.deinit();

    const front = &held.front;
    const blocks = front.markup().?.blocks();

    try std.testing.expectEqual(
        Front.Fact.Kind{ .include = .{ .only = false } },
        front.facts()[0].kind,
    );

    for (blocks.block_slice()) |*block| try std.testing.expect(!block.is_closed());

    try std.testing.expectEqual(0, blocks.block_slice().len);
}

test "a non markup front has no markup tables" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const front = &held.front;

    try std.testing.expect(front.markup() == null);
    try std.testing.expect(syntax_of(front, python.Kind) != null);
    try std.testing.expect(syntax_of(front, zig.Kind) == null);
}

const source_javascript_test =
    \\import one from "one";
    \\const two = one;
    \\
;

const source_tsx_test =
    \\import Comp from "m";
    \\const held = <Comp />;
    \\
;

const source_typescript_test =
    \\interface Held {}
    \\export { Held };
    \\
;

const source_css_test = "@import \"reset.css\";\n\n.card {\n    color: var(--brand);\n}\n";

const source_go_test =
    \\package p
    \\
    \\import "strings"
    \\
    \\func run(one string) int {
    \\    return strings.Count(one, "")
    \\}
    \\
;

test "a rust front binds its names and records its import" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.rust));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .rust);
    defer front.deinit(gpa);

    try parsed_test(&front, &scratch, source_rust_test);

    const bindings = front.bindings();

    try std.testing.expectEqual(3, bindings.count());
    try std.testing.expectEqual(1, front.facts().len);
    try std.testing.expectEqual(.import_named, front.facts()[0].kind);
    try std.testing.expectEqual(1, front.nodes_of(.function).len);

    var uses = bindings.references_of(2);
    const use = uses.next().?;
    const use_after = uses.next();

    try std.testing.expectEqualStrings("one", use.name.text(source_rust_test));
    try std.testing.expect(!use.is_store);
    try std.testing.expectEqual(null, use_after);
}

test "a rust front that cannot finish keeps nothing" {
    const gpa = std.testing.allocator;
    const capacity = capacity_shrunk(&capacity_test, 7);
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.rust));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .rust);
    defer front.deinit(gpa);

    const parsed = parsed_test(&front, &scratch, source_rust_test);

    try std.testing.expectError(error.TokensExhausted, parsed);
    try std.testing.expectEqual(0, front.node_count());
    try std.testing.expectEqual(0, front.bindings().scope_count());
    try std.testing.expectEqual(0, front.facts().len);
}

test "a python stub front resolves bare annotations and forward class references" {
    const gpa = std.testing.allocator;
    const source = "x: int\ny = x\nclass First(Second): ...\nclass Second: ...\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try front.parse(&scratch, SourceType.of_path("sample.pyi").?, source, &.{});

    const bindings = front.bindings();
    var bound_count: u32 = 0;

    for (0..bindings.reference_count()) |index| {
        const row = bindings.reference_at(@intCast(index));
        const name = row.name.text(source);

        if (!std.mem.eql(u8, name, "x")) {
            if (!std.mem.eql(u8, name, "Second")) continue;
        }

        try std.testing.expect(row.resolution == .bound);

        bound_count += 1;
    }

    try std.testing.expectEqual(2, bound_count);
}

test "python package init option enables __path__" {
    const gpa = std.testing.allocator;
    const source = "x = __path__\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.python), source, &.{});
    try std.testing.expectEqual(.unresolved, front.bindings().reference_at(0).resolution);

    try front.parse(&scratch, .of(.python), source, &.{ .python_package_init = true });
    try std.testing.expectEqual(.builtin, front.bindings().reference_at(0).resolution);
}

test "python front orders parse-phase checks ahead of later syntax and compile errors" {
    const gpa = std.testing.allocator;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.python));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .python);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.python), "x = 1 = 2 3\n", &.{ .python_version = .py314 });
    try std.testing.expectEqual(4, front.diagnostics()[0].span.offset);

    try front.parse(&scratch, .of(.python), "del f() 1\n", &.{ .python_version = .py314 });
    try std.testing.expectEqual(4, front.diagnostics()[0].span.offset);

    try front.parse(
        &scratch,
        .of(.python),
        "return 1\nx = 1 = 2\n",
        &.{ .python_version = .py314 },
    );
    try std.testing.expectEqual(13, front.diagnostics()[0].span.offset);
    try std.testing.expectEqual(1, python_checks_of(&front).len);
    try std.testing.expectEqual(.target_assign_invalid, python_checks_of(&front)[0].kind);

    try front.parse(
        &scratch,
        .of(.python),
        "nonlocal x\ndel *a\n",
        &.{ .python_version = .py38 },
    );
    try std.testing.expectEqual(0, front.diagnostics().len);
    try std.testing.expectEqual(.nonlocal_at_module, python_checks_of(&front)[0].kind);

    try front.parse(
        &scratch,
        .of(.python),
        "nonlocal x\ndel *a\n",
        &.{ .python_version = .py39 },
    );
    try std.testing.expectEqual(15, front.diagnostics()[0].span.offset);

    try front.parse(
        &scratch,
        .of(.python),
        "lazy import a from b\n",
        &.{ .python_version = .py314 },
    );
    try std.testing.expectEqual(5, front.diagnostics()[0].span.offset);

    try front.parse(
        &scratch,
        .of(.python),
        "type X[T0 = 1, **T1 = *a] = int\n",
        &.{ .python_version = .py311 },
    );
    try std.testing.expectEqual(5, front.diagnostics()[0].span.offset);

    try front.parse(
        &scratch,
        .of(.python),
        "def f[T = int](): pass\n",
        &.{ .python_version = .py311 },
    );
    try std.testing.expectEqual(Span{ .offset = 5, .length = 1 }, front.diagnostics()[0].span);
}

test "javascript goal comes from extension and content for both parser and resolver" {
    const gpa = std.testing.allocator;
    const capacity = capacity_test;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initMany(&.{ .javascript, .typescript }));
    defer scratch.deinit(gpa);

    var js_front: Front = undefined;
    try js_front.init(gpa, &capacity, .javascript);
    defer js_front.deinit(gpa);

    const mjs_source = "{ function f() {} }\nf();\n";

    try js_front.parse(&scratch, SourceType.of_path("mod.mjs").?, mjs_source, &.{});
    try std.testing.expectEqual(0, js_front.diagnostics().len);
    try std.testing.expectEqual(1, js_front.bindings().reference_count());
    try std.testing.expect(js_front.bindings().reference_at(0).resolution != .bound);

    try js_front.parse(&scratch, SourceType.of_path("plain.js").?, mjs_source, &.{});
    try std.testing.expectEqual(0, js_front.diagnostics().len);
    try std.testing.expectEqual(1, js_front.bindings().reference_count());
    try std.testing.expect(js_front.bindings().reference_at(0).resolution == .bound);

    const meta_source = "const url = import.meta.url;\n{ function f() {} }\nf(url);\n";

    try js_front.parse(&scratch, SourceType.of_path("meta.js").?, meta_source, &.{});
    try std.testing.expectEqual(0, js_front.diagnostics().len);
    try std.testing.expect(js_front.bindings().reference_at(0).resolution != .bound);

    var ts_front: Front = undefined;
    try ts_front.init(gpa, &capacity, .typescript);
    defer ts_front.deinit(gpa);

    try ts_front.parse(&scratch, SourceType.of_path("dec.ts").?, "@await()\nclass C {}\n", &.{});
    try std.testing.expectEqual(0, ts_front.diagnostics().len);
}

fn python_diagnostic_expect(
    held: *Held,
    version: Front.Options.PythonVersion,
    options: *const struct { expected: []const u8, source: []const u8 },
) !void {
    assert(options.source.len > 0);
    assert(options.expected.len > 0);

    try held.parse(options.source, &.{ .python_version = version });

    const diagnostics = held.front.diagnostics();

    try std.testing.expect(diagnostics.len > 0);

    var buffer: [256]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try held.front.diagnostic_write(diagnostics[0], &out);
    try std.testing.expectEqualStrings(options.expected, out.buffered());
}

const python_messages = [_]struct {
    message: []const u8,
    source: []const u8,
    version: Front.Options.PythonVersion,
}{
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x! r}'\n",
        .version = .py38,
    },
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x! r}'\n",
        .version = .py311,
    },
    .{
        .message = "f-string: conversion type must come right after the exclamanation mark",
        .source = "f'{x! r}'\n",
        .version = .py312,
    },
    .{
        .message = "f-string: conversion type must come right after the exclamation mark",
        .source = "f'{x! r}'\n",
        .version = .py315,
    },
    .{
        .message = "f-string: expecting '}'",
        .source = "f'{x!rr}'\n",
        .version = .py38,
    },
    .{
        .message = "f-string: expecting '}'",
        .source = "f'{x!rr}'\n",
        .version = .py311,
    },
    .{
        .message = "f-string: invalid conversion character 'rr': expected 's', 'r', or 'a'",
        .source = "f'{x!rr}'\n",
        .version = .py312,
    },
    .{
        .message = "f-string: invalid conversion character 'rr': expected 's', 'r', or 'a'",
        .source = "f'{x!rr}'\n",
        .version = .py315,
    },
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x!z}'\n",
        .version = .py38,
    },
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x!z}'\n",
        .version = .py311,
    },
    .{
        .message = "f-string: invalid conversion character 'z': expected 's', 'r', or 'a'",
        .source = "f'{x!z}'\n",
        .version = .py312,
    },
    .{
        .message = "f-string: invalid conversion character 'z': expected 's', 'r', or 'a'",
        .source = "f'{x!z}'\n",
        .version = .py315,
    },
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x!}'\n",
        .version = .py38,
    },
    .{
        .message = "f-string: invalid conversion character: expected 's', 'r', or 'a'",
        .source = "f'{x!}'\n",
        .version = .py311,
    },
    .{
        .message = "f-string: missing conversion character",
        .source = "f'{x!}'\n",
        .version = .py312,
    },
    .{
        .message = "f-string: missing conversion character",
        .source = "f'{x!}'\n",
        .version = .py315,
    },
    .{
        .message = "EOL while scanning string literal",
        .source = "x = 'a\n",
        .version = .py38,
    },
    .{
        .message = "EOL while scanning string literal",
        .source = "x = 'a\n",
        .version = .py39,
    },
    .{
        .message = "unterminated string literal (detected at line 1)",
        .source = "x = 'a\n",
        .version = .py310,
    },
    .{
        .message = "invalid syntax",
        .source = "x = \x01\n",
        .version = .py38,
    },
    .{
        .message = "invalid syntax",
        .source = "x = \x01\n",
        .version = .py310,
    },
    .{
        .message = "invalid non-printable character U+0001",
        .source = "x = \x01\n",
        .version = .py311,
    },
    .{
        .message = "invalid non-printable character U+0001",
        .source = "x = \x01\n",
        .version = .py315,
    },
    .{
        .message = "invalid character in identifier",
        .source = "x = \u{00a0}\n",
        .version = .py38,
    },
    .{
        .message = "invalid non-printable character U+00A0",
        .source = "x = \u{00a0}\n",
        .version = .py39,
    },
    .{
        .message = "invalid non-printable character U+00A0",
        .source = "x = \u{00a0}\n",
        .version = .py315,
    },
    .{
        .message = "invalid character in identifier",
        .source = "x = \u{3000}\n",
        .version = .py38,
    },
    .{
        .message = "invalid non-printable character U+3000",
        .source = "x = \u{3000}\n",
        .version = .py39,
    },
    .{
        .message = "invalid non-printable character U+3000",
        .source = "x = \u{3000}\n",
        .version = .py315,
    },
    .{
        .message = "invalid character in identifier",
        .source = "x = a°b\n",
        .version = .py38,
    },
    .{
        .message = "invalid character '°' (U+00B0)",
        .source = "x = a°b\n",
        .version = .py39,
    },
    .{
        .message = "invalid character '°' (U+00B0)",
        .source = "x = a°b\n",
        .version = .py315,
    },
    .{
        .message = "invalid character in identifier",
        .source = "1273.15°K\n",
        .version = .py38,
    },
    .{
        .message = "invalid character '°' (U+00B0)",
        .source = "1273.15°K\n",
        .version = .py39,
    },
    .{
        .message = "bytes can only contain ASCII literal characters.",
        .source = "x = b'é'\n",
        .version = .py38,
    },
    .{
        .message = "bytes can only contain ASCII literal characters.",
        .source = "x = b'é'\n",
        .version = .py39,
    },
    .{
        .message = "closing parenthesis ']' does not match opening parenthesis '('",
        .source = "x = (1]\n",
        .version = .py38,
    },
    .{
        .message = "closing parenthesis ']' does not match opening parenthesis '('",
        .source = "x = (1]\n",
        .version = .py315,
    },
    .{
        .message = "leading zeros in decimal integer literals are not permitted; " ++
            "use an 0o prefix for octal integers",
        .source = "x = 0777\n",
        .version = .py38,
    },
    .{
        .message = "leading zeros in decimal integer literals are not permitted; " ++
            "use an 0o prefix for octal integers",
        .source = "x = 0777\n",
        .version = .py315,
    },
};

test "python lexer errors read as cpython words them at each version" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    for (python_messages) |case| {
        try python_diagnostic_expect(&held, case.version, &.{
            .expected = case.message,
            .source = case.source,
        });
    }
}

test "python diagnostic_write names tokenizer, numeric, and literal error reasons" {
    var capacity = capacity_test;
    capacity.token_count_max = 1 << 11;

    var held: Held = undefined;

    try held.init(&capacity, .python);
    defer held.deinit();

    const opens_paren: [201]u8 = @splat('(');
    const closes_paren: [201]u8 = @splat(')');
    const nested_parens = "x = " ++ opens_paren ++ "1" ++ closes_paren ++ "\n";
    const opens_bracket: [201]u8 = @splat('[');
    const closes_bracket: [201]u8 = @splat(']');
    const nested_brackets = "x = " ++ opens_bracket ++ "1" ++ closes_bracket ++ "\n";

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "too many nested parentheses",
        .source = nested_parens,
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "too many nested parentheses",
        .source = nested_brackets,
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unterminated string literal (detected at line 1)",
        .source = "x = 'a\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unterminated triple-quoted string literal (detected at line 2)",
        .source = "x = '''a\nb\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid decimal literal",
        .source = "x = 1__0\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid decimal literal",
        .source = "x = 1e+\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "leading zeros in decimal integer literals are not permitted; " ++
            "use an 0o prefix for octal integers",
        .source = "x = 01\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid digit '2' in binary literal",
        .source = "x = 0b12\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid binary literal",
        .source = "x = 0b\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid digit '8' in octal literal",
        .source = "x = 0o8\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid octal literal",
        .source = "x = 0o\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid hexadecimal literal",
        .source = "x = 0xg\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid imaginary literal",
        .source = "x = 1ja\n",
    });
}

test "python diagnostic_write names continuation, character, indent, bytes, and bracket reasons" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unexpected character after line continuation character",
        .source = "x = 1 \\ 2\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unexpected EOF while parsing",
        .source = "x = 1 \\\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid non-printable character U+0001",
        .source = "x = \x01\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid non-printable character U+200B",
        .source = "x = \u{200b}\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid character '$'",
        .source = "x = $\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid character '§' (U+00A7)",
        .source = "x = \u{00a7}\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unindent does not match any outer indentation level",
        .source = "if True:\n    x = 1\n  y = 2\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "inconsistent use of tabs and spaces in indentation",
        .source = "if True:\n\tx = 1\n        y = 2\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "inconsistent use of tabs and spaces in indentation",
        .source = "if True:\n    x = 1\n\ty = 2\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "bytes can only contain ASCII literal characters",
        .source = "x = b'é'\n",
    });

    try python_diagnostic_expect(&held, .py310, &.{
        .expected = "bytes can only contain ASCII literal characters",
        .source = "x = b'é'\n",
    });

    try python_diagnostic_expect(&held, .py310, &.{
        .expected = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 0: " ++
            "invalid start byte",
        .source = "x = \xff\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "Non-UTF-8 code starting with '\\xff'",
        .source = "x = \xff\n",
    });
}

test "python diagnostic_write names bracket, escape, mix, and f-string error reasons" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "'(' was never closed",
        .source = "x = (1\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "'[' was never closed",
        .source = "x = [1\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "'{' was never closed",
        .source = "x = f'{a\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "unmatched ')'",
        .source = "x = 1)\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "(unicode error) 'unicodeescape' codec can't decode bytes in position 0-2: " ++
            "truncated \\xXX escape",
        .source = "x = '\\x1'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "(value error) invalid \\x escape at position 0",
        .source = "x = b'\\x1'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "cannot mix bytes and nonbytes literals",
        .source = "x = b'a' 'b'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "cannot mix t-string literals with string or bytes literals",
        .source = "x = t'a' 'b'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "'b' and 'f' prefixes are incompatible",
        .source = "x = fb'a'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "f-string: single '}' is not allowed",
        .source = "x = f'a}b'\n",
    });

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "f-string: expressions nested too deeply",
        .source = "x = f'{a:{b:{c:{d}}}}'\n",
    });
}

test "python diagnostic_write names the missing comma and the assignment hint" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const comma = "invalid syntax. Perhaps you forgot a comma?";
    const sources = [_][]const u8{
        "class A(B C): pass\n",
        "def f(x=1 y): pass\n",
        "f(a b)\n",
        "with (a as b c): pass\n",
        "with (a b): pass\n",
        "x = [a b]\n",
    };

    for (sources) |source| {
        try python_diagnostic_expect(&held, .py314, &.{ .expected = comma, .source = source });
    }

    try python_diagnostic_expect(&held, .py314, &.{
        .expected = "invalid syntax. Maybe you meant '==' or ':=' instead of '='?",
        .source = "with (a = 1): pass\n",
    });
}

test "python stray backslash and continued line indentation match cpython positions" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const versions_39_plus = [_]Front.Options.PythonVersion{
        .py39,
        .py310,
        .py311,
        .py312,
        .py313,
        .py314,
        .py315,
    };

    for (versions_39_plus) |version| {
        try held.parse(" \\(x)\n", &.{ .python_version = version });
        try std.testing.expectEqual(2, held.front.diagnostics()[0].span.offset);

        try held.parse(" \\ x\n", &.{ .python_version = version });
        try std.testing.expectEqual(2, held.front.diagnostics()[0].span.offset);

        try held.parse("\t\\(x)\n", &.{ .python_version = version });
        try std.testing.expectEqual(2, held.front.diagnostics()[0].span.offset);

        try held.parse("if x:\n    pass\n  \\(y)\n", &.{ .python_version = version });
        try std.testing.expectEqual(18, held.front.diagnostics()[0].span.offset);
    }

    try held.parse(" \\(x)\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(0, held.front.diagnostics()[0].span.offset);

    const versions_310_plus = [_]Front.Options.PythonVersion{
        .py310,
        .py311,
        .py312,
        .py313,
        .py314,
        .py315,
    };

    for (versions_310_plus) |version| {
        try held.parse("if x:\n    pass\n  \\\ny = 1\n", &.{ .python_version = version });
        try std.testing.expectEqual(24, held.front.diagnostics()[0].span.offset);

        try held.parse("if x:\n    pass\n  \\\n    y = 1\n", &.{ .python_version = version });
        try std.testing.expectEqual(28, held.front.diagnostics()[0].span.offset);

        try held.parse("  \\\nx = 1\n", &.{ .python_version = version });
        try std.testing.expectEqual(4, held.front.diagnostics()[0].span.offset);
    }

    try held.parse("x = 1\n    \\\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(9, held.front.diagnostics()[0].span.offset);

    try held.parse(" \\\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(0, held.front.diagnostics()[0].span.offset);

    try held.parse("if x:\n    pass\n  \\\n    y = 1\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(18, held.front.diagnostics()[0].span.offset);
}

test "python 3.12 f-string conversion prefixes land on cpython offsets" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const versions_312_plus = [_]Front.Options.PythonVersion{
        .py312,
        .py313,
        .py314,
        .py315,
    };

    for (versions_312_plus) |version| {
        try held.parse("f'{3!r'\n", &.{ .python_version = version });
        try std.testing.expectEqual(5, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{x!r'\n", &.{ .python_version = version });
        try std.testing.expectEqual(5, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{3=!r'\n", &.{ .python_version = version });
        try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{3 !r'\n", &.{ .python_version = version });
        try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);

        try held.parse("f\"{3!r\"\n", &.{ .python_version = version });
        try std.testing.expectEqual(5, held.front.diagnostics()[0].span.offset);

        try held.parse("f'''{3!r'''\n", &.{ .python_version = version });
        try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);
    }
}

test "python pre-3.12 f-string quote inside field ends the literal" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const versions_39_311 = [_]Front.Options.PythonVersion{
        .py39,
        .py310,
        .py311,
    };

    for (versions_39_311) |version| {
        try held.parse("f'{a' 'b'\n", &.{ .python_version = version });
        try std.testing.expectEqual(9, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{a' f'b'\n", &.{ .python_version = version });
        try std.testing.expectEqual(10, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{a}' f'{b'\n", &.{ .python_version = version });
        try std.testing.expectEqual(12, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{'a'}'\n", &.{ .python_version = version });
        try std.testing.expectEqual(4, held.front.diagnostics()[0].span.offset);

        try held.parse("f\"{x:{\"a\"}}\"\n", &.{ .python_version = version });
        try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);

        try held.parse("f'{3' + 'x'\n", &.{ .python_version = version });
        try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);
    }

    try held.parse("f'{a' 'b'\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(0, held.front.diagnostics()[0].span.offset);

    try held.parse("f'{'a'}'\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(4, held.front.diagnostics()[0].span.offset);

    try held.parse("a = f\"{\nb\"\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);

    try held.parse("a = f\"{\nb\"\n", &.{ .python_version = .py39 });
    try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);

    try held.parse("f'{'a'}'\n", &.{ .python_version = .py312 });
    try std.testing.expectEqual(0, held.front.diagnostics().len);
}

test "python deeper line tab mismatch reports tab error at cpython offset" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    const versions_39_plus = [_]Front.Options.PythonVersion{
        .py39,
        .py310,
        .py311,
        .py312,
        .py313,
        .py314,
        .py315,
    };

    for (versions_39_plus) |version| {
        try held.parse("if x:\n  \tpass\n\t  pass\n", &.{ .python_version = version });
        try std.testing.expectEqual(14, held.front.diagnostics()[0].span.offset);

        try python_diagnostic_expect(&held, version, &.{
            .expected = "inconsistent use of tabs and spaces in indentation",
            .source = "if x:\n  \tpass\n\t  pass\n",
        });

        try held.parse("if x:\n        pass\n\t\tpass\n", &.{ .python_version = version });
        try std.testing.expectEqual(19, held.front.diagnostics()[0].span.offset);
    }

    try held.parse("if x:\n  \tpass\n\t  pass\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(21, held.front.diagnostics()[0].span.offset);

    try held.parse("if x:\n        pass\n\t\tpass\n", &.{ .python_version = .py38 });
    try std.testing.expectEqual(25, held.front.diagnostics()[0].span.offset);
}

test "python check and diagnostic overflows keep collected errors" {
    var capacity = capacity_test;
    capacity.diagnostic_count_max = 16;
    capacity.event_count_max = 1 << 16;
    capacity.node_count_max = 1 << 14;
    capacity.token_count_max = 1 << 14;
    capacity.semantic.?.binding_count_max = 1 << 13;
    capacity.semantic.?.scope_count_max = 1 << 12;

    var held: Held = undefined;

    try held.init(&capacity, .python);
    defer held.deinit();

    const check_count = python.check.error_count_max_default + 1;
    const breaks: [check_count][6]u8 = @splat("break\n".*);

    try std.testing.expectError(
        error.ChecksExhausted,
        held.parse(std.mem.asBytes(&breaks), &.{ .python_version = .py312 }),
    );
    try std.testing.expectEqual(Structure{ .truncated = .checks }, held.front.outcome.?);
    try std.testing.expectEqual(
        python.check.error_count_max_default,
        python_checks_of(&held.front).len,
    );
    try std.testing.expectEqual(.break_outside_loop, python_checks_of(&held.front)[0].kind);
    try std.testing.expectEqual(0, python_checks_of(&held.front)[0].span.offset);

    const generics: [check_count][17]u8 = @splat("def f[T](): pass\n".*);

    try std.testing.expectError(
        error.ChecksExhausted,
        held.parse(std.mem.asBytes(&generics), &.{ .python_version = .py311 }),
    );
    try std.testing.expectEqual(
        python.check.error_count_max_default,
        python_checks_of(&held.front).len,
    );
    try std.testing.expectEqual(1, held.front.diagnostics().len);
    try std.testing.expectEqual(5, held.front.diagnostics()[0].span.offset);

    const bad_lines: [24][7]u8 = @splat("x = 'a\n".*);

    try std.testing.expectError(
        error.DiagnosticsExhausted,
        held.parse(std.mem.asBytes(&bad_lines), &.{ .python_version = .py312 }),
    );
    try std.testing.expectEqual(Structure{ .truncated = .diagnostics }, held.front.outcome.?);
    try std.testing.expect(held.front.diagnostics().len >= 1);
    try std.testing.expectEqual(4, held.front.diagnostics()[0].span.offset);

    var buffer: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try held.front.diagnostic_write(held.front.diagnostics()[0], &out);
    try std.testing.expectEqualStrings(
        "unterminated string literal (detected at line 1)",
        out.buffered(),
    );

    const syntax_lines: [24][6]u8 = @splat("x = +\n".*);

    try std.testing.expectError(
        error.DiagnosticsExhausted,
        held.parse(std.mem.asBytes(&syntax_lines), &.{ .python_version = .py312 }),
    );
    try std.testing.expectEqual(Structure{ .truncated = .diagnostics }, held.front.outcome.?);
    try std.testing.expectEqual(16, held.front.diagnostics().len);
}

test "python 3.15 diamond operator offsets and message match cpython" {
    var held: Held = undefined;

    try held.init(&capacity_test, .python);
    defer held.deinit();

    try held.parse("x = 1 <>> 2\n", &.{ .python_version = .py315 });
    try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);

    try held.parse("x = 1 <>>= 2\n", &.{ .python_version = .py315 });
    try std.testing.expectEqual(7, held.front.diagnostics()[0].span.offset);

    try held.parse("if a <>= b: pass\n", &.{ .python_version = .py315 });
    try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);

    try held.parse("x = 1 <> 2\n", &.{ .python_version = .py315 });
    try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);

    try python_diagnostic_expect(&held, .py315, &.{
        .expected = "invalid syntax.  Maybe you meant '!=' instead of '<>'?",
        .source = "x = 1 <> 2\n",
    });

    try held.parse("x = 1 <>> 2\n", &.{ .python_version = .py314 });
    try std.testing.expectEqual(6, held.front.diagnostics()[0].span.offset);

    try held.parse("if a <>= b: pass\n", &.{ .python_version = .py314 });
    try std.testing.expectEqual(5, held.front.diagnostics()[0].span.offset);

    try held.parse(
        "from __future__ import barry_as_FLUFL\nx = 1 <>> 2\n",
        &.{ .python_version = .py315 },
    );
    try std.testing.expectEqual(46, held.front.diagnostics()[0].span.offset);

    try held.parse(
        "from __future__ import barry_as_FLUFL\nx = 1 <> 2\n",
        &.{ .python_version = .py315 },
    );
    try std.testing.expectEqual(0, held.front.diagnostics().len);

    try held.parse(
        "from __future__ import (annotations, barry_as_FLUFL)\nx = 1 <>> 2\n",
        &.{ .python_version = .py315 },
    );
    try std.testing.expectEqual(61, held.front.diagnostics()[0].span.offset);
}

test "javascript goal follows package json type and fallback" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.createDirPath(io, "cjs");
    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"commonjs\"}",
        .sub_path = "cjs/package.json",
    });
    try temporary.dir.createDirPath(io, "mod");

    try temporary.dir.writeFile(io, .{
        .data = "{\"type\":\"module\"}",
        .sub_path = "mod/package.json",
    });

    try temporary.dir.createDirPath(io, "none");

    try temporary.dir.writeFile(io, .{
        .data = "{\"name\":\"none\"}",
        .sub_path = "none/package.json",
    });

    var root_buffer: [4096]u8 = undefined;
    var path_buffer: [4096]u8 = undefined;
    var held: Held = undefined;
    const root_length = try temporary.dir.realPath(io, &root_buffer);
    const root = root_buffer[0..root_length];

    try held.init(&capacity_test, .javascript);
    defer held.deinit();

    const cjs_path = try std.mem.print(&path_buffer, "{s}/cjs/a.js", .{root});
    const cjs_options = (Front.Options{}).with_javascript_path(io, cjs_path);

    try held.parse("return 1;\n", &cjs_options);
    try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);

    try held.parse("export const x = 1;\n", &cjs_options);
    try std.testing.expect(held.front.diagnostics().len > 0);

    const module_path = try std.mem.print(&path_buffer, "{s}/mod/a.js", .{root});
    const module_options = (Front.Options{}).with_javascript_path(io, module_path);

    try held.parse("return 1;\n", &module_options);
    try std.testing.expect(held.front.diagnostics().len > 0);

    const none_path = try std.mem.print(&path_buffer, "{s}/none/a.js", .{root});
    const none_options = (Front.Options{}).with_javascript_path(io, none_path);

    try held.parse("return 1;\n", &none_options);
    try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);

    try held.parse("export const x = 1;\n", &none_options);
    try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);

    try held.front.parse(
        &held.scratch,
        .{ .flavor = .commonjs, .language = .javascript },
        "<!-- c\nalert(1);\n",
        &.{},
    );
    try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);
}

test "a parse settles whether a contextual word is a name or a keyword" {
    const Word = struct {
        kind: Token.Kind,
        language: Language,
        source: []const u8,
        text: []const u8,
    };

    const keyword: Token.Kind = .{ .keyword = .other };

    const cases = [_]Word{
        .{
            .kind = .identifier,
            .language = .typescript,
            .source = "function g(keyof: number[]) { check(keyof[0] > 0); return keyof; }\n",
            .text = "keyof",
        },
        .{
            .kind = .identifier,
            .language = .javascript,
            .source = "function g(yield) { return yield[0] + yield(1) + yield * 2; }\n",
            .text = "yield",
        },
        .{
            .kind = .identifier,
            .language = .javascript,
            .source = "function g(await) { return await[0] + await(1) + await * 2; }\n",
            .text = "await",
        },
        .{
            .kind = .identifier,
            .language = .typescript,
            .source = "let declare = [1];\ndeclare[0] = 2;\n",
            .text = "declare",
        },
        .{
            .kind = .identifier,
            .language = .typescript,
            .source = "let abstract = [1];\nabstract[0] = 2;\n",
            .text = "abstract",
        },
        .{
            .kind = keyword,
            .language = .javascript,
            .source = "function* g(a) { yield[0]; yield(1); yield * a; }\n",
            .text = "yield",
        },
        .{
            .kind = keyword,
            .language = .javascript,
            .source = "async function g() { await[0]; await(1); }\n",
            .text = "await",
        },
        .{
            .kind = keyword,
            .language = .typescript,
            .source = "type A = keyof [0];\ntype B = keyof(C);\n",
            .text = "keyof",
        },
    };

    for (cases) |case| {
        var held: Held = undefined;

        try held.init(&capacity_test, case.language);
        defer held.deinit();

        try held.parse(case.source, &.{});
        try std.testing.expectEqual(0, held.front.diagnostics().len);

        var count: u32 = 0;

        for (held.front.tokens()) |token| {
            if (!std.mem.eql(u8, token.text(case.source), case.text)) continue;

            count += 1;

            try std.testing.expectEqual(case.kind, token.kind);
        }

        try std.testing.expect(count > 0);
    }
}

test "rust edition option selects 2015 or 2024 keywords and syntax through front" {
    var held: Held = undefined;

    try held.init(&capacity_test, .rust);
    defer held.deinit();

    const edition_2015_only = [_][]const u8{
        "fn f() { let async = 1; let await = 2; let dyn = 3; let gen = 4; }\n",
        "extern crate async;\n",
        "struct dyn;\n",
        "trait T { fn f(u8); }\n",
    };

    for (edition_2015_only) |source| {
        try held.parse(source, &.{ .rust_edition = .r2015 });
        try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);

        try held.parse(source, &.{ .rust_edition = .r2024 });
        try std.testing.expect(held.front.diagnostics().len > 0);
    }

    const edition_2024_only = [_][]const u8{
        "fn f() { let _ = async move {}; }\n",
        "gen fn f() {}\n",
    };

    for (edition_2024_only) |source| {
        try held.parse(source, &.{ .rust_edition = .r2024 });
        try std.testing.expectEqual(@as(usize, 0), held.front.diagnostics().len);

        try held.parse(source, &.{ .rust_edition = .r2015 });
        try std.testing.expect(held.front.diagnostics().len > 0);
    }

    var buffer: [128]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try held.parse("fn f() {\n    let x = 1;\n", &.{ .rust_edition = .r2024 });
    try std.testing.expectEqual(
        Front.Diagnostic.Kind.unclosed_delimiter,
        held.front.diagnostics()[0].kind,
    );
    try held.front.diagnostic_write(held.front.diagnostics()[0], &out);
    try std.testing.expectEqualStrings("Unclosed delimiter", out.buffered());
}

const source_python_test =
    \\import os
    \\
    \\
    \\def run(one):
    \\    return os.path.join(one)
    \\
;

const source_odin_test = "package p\n\nimport \"core:fmt\"\n\n" ++
    "run :: proc(one: int) -> int {\n\treturn one\n}\n";

const source_test =
    \\const std = @import("std");
    \\
    \\fn run(one: u8) usize {
    \\    return std.mem.len(one);
    \\}
    \\
;

const source_rust_test =
    \\use std::mem;
    \\
    \\fn run(one: u8) -> usize {
    \\    mem::size_of_val(&one)
    \\}
    \\
;

fn innermost_scanned(front: *const Front, category: Category, offset: u32) ?u32 {
    assert(front.outcome.? == .complete);
    assert(offset < front.source.len);

    var innermost: ?u32 = null;

    for (0..front.node_count()) |index| {
        const node = front.view(@intCast(index)).?;
        if (node.category() != category) continue;
        if (node.span().contains(offset)) innermost = node.index();
    }

    return innermost;
}

const Program = struct { language: Language, source: []const u8 };
const nested_categories = [_]Category{ .block, .call, .function, .lambda, .@"struct" };

const nested_programs = [_]Program{
    .{
        .language = .go,
        .source =
        \\package held
        \\
        \\type Ant struct{ next *Ant }
        \\
        \\func (a *Ant) walk(n int) int {
        \\    run := func(m int) int { return a.walk(func() int { return m }()) }
        \\    return run(run(n))
        \\}
        \\
        ,
    },
    .{
        .language = .odin,
        .source =
        \\package held
        \\
        \\Ant :: struct { next: ^Ant }
        \\
        \\walk :: proc(a: ^Ant) -> int {
        \\    run :: proc(n: int) -> int { return n }
        \\    { return run(run(1)) }
        \\}
        \\
        ,
    },
    .{
        .language = .python,
        .source =
        \\class Ant:
        \\    class Bee:
        \\        def walk(self, n):
        \\            def run(m):
        \\                return (lambda k: self.walk(str(k)))(m)
        \\            return run(run(n))
        \\
        \\    def last(self): return len(self)
        \\
        ,
    },
    .{
        .language = .rust,
        .source =
        \\struct Ant;
        \\impl Ant {
        \\    fn walk(&self, n: u32) -> u32 {
        \\        fn run(m: u32) -> u32 { m }
        \\        let held = |k: u32| self.walk(run(k));
        \\        { held(held(n)) }
        \\    }
        \\}
        \\
        ,
    },
    .{
        .language = .typescript,
        .source =
        \\namespace A {
        \\    export class Ant {
        \\        walk(n: number): number {
        \\            const Bee = class { run = () => this.run(); };
        \\            return [1].map((m) => { return this.walk(m); })[n];
        \\        }
        \\    }
        \\}
        \\
        ,
    },
    .{
        .language = .zig,
        .source =
        \\const Ant = struct {
        \\    const Bee = struct {
        \\        fn run(n: u32) u32 {
        \\            return run(run(n));
        \\        }
        \\    };
        \\
        \\    fn walk(n: u32) u32 {
        \\        return blk: { break :blk Bee.run(n); };
        \\    }
        \\};
        \\
        ,
    },
};

test "the node around an offset is the innermost of its category" {
    for (nested_programs) |program| {
        var held: Held = undefined;

        try held.init(&capacity_test, program.language);
        defer held.deinit();

        try held.parse(program.source, &.{});
        try std.testing.expectEqual(0, held.front.diagnostics().len);

        var found_count: u32 = 0;

        for (nested_categories) |category| {
            for (0..program.source.len) |position| {
                const offset: u32 = @intCast(position);
                const innermost = innermost_scanned(&held.front, category, offset);
                const found = held.front.enclosing(category, offset);

                try std.testing.expectEqual(innermost, if (found) |node| node.index() else null);

                found_count += @intFromBool(found != null);
            }
        }

        try std.testing.expect(found_count > program.source.len);
    }
}

test "the nodes in a span are the ones that start in it" {
    for (nested_programs) |program| {
        var held: Held = undefined;

        try held.init(&capacity_test, program.language);
        defer held.deinit();

        try held.parse(program.source, &.{});

        var found_count: usize = 0;

        for (nested_categories) |category| {
            for (0..program.source.len + 1) |position| {
                const offset: u32 = @intCast(position);
                const rest: u32 = @intCast(program.source.len - position);

                for ([_]u32{ 0, 1, rest / 2, rest }) |length| {
                    const span: Span = .{ .length = @min(length, rest), .offset = offset };

                    found_count += try expect_nodes_in(&held.front, category, span);
                }
            }
        }

        try std.testing.expect(found_count > program.source.len);
    }
}

test "the first node from an offset on is the one a scan of all nodes finds" {
    for (nested_programs) |program| {
        var held: Held = undefined;

        try held.init(&capacity_test, program.language);
        defer held.deinit();

        try held.parse(program.source, &.{});

        const count = held.front.node_count();
        var expected: u32 = 0;

        for (0..program.source.len + 1) |position| {
            const offset: u32 = @intCast(position);

            for (expected..count) |node| {
                if (held.front.view(@intCast(node)).?.span().offset >= offset) break;

                expected += 1;
            }

            try std.testing.expectEqual(expected, held.front.node_from(offset));
        }

        for (expected..count) |node| {
            const offset = held.front.view(@intCast(node)).?.span().offset;

            try std.testing.expect(offset >= program.source.len);
        }
    }
}

fn expect_nodes_in(front: *const Front, category: Category, span: Span) !usize {
    assert(category != .other);
    assert(span.end() <= front.source.len);

    const found = front.nodes_in(category, span);
    var count: usize = 0;

    for (front.nodes_of(category)) |position| {
        const offset = front.view(position).?.span().offset;
        if (offset < span.offset) continue;
        if (offset >= span.end()) continue;

        try std.testing.expect(count < found.len);
        try std.testing.expectEqual(position, found[count]);

        count += 1;
    }

    try std.testing.expectEqual(count, found.len);

    return count;
}

test "names that are equal in a language share a hash" {
    const Spelling = struct {
        equal: bool,
        first: []const u8,
        language: Language,
        second: []const u8,
    };

    const spellings = [_]Spelling{
        .{ .equal = true, .first = "size", .language = .go, .second = "size" },
        .{ .equal = false, .first = "Size", .language = .go, .second = "size" },
        .{ .equal = true, .first = "'size'", .language = .javascript, .second = "size" },
        .{ .equal = true, .first = "\"s\\u0069ze\"", .language = .javascript, .second = "size" },
        .{ .equal = true, .first = "`size`", .language = .typescript, .second = "size" },
        .{ .equal = true, .first = "0x10", .language = .typescript, .second = "16" },
        .{ .equal = true, .first = "1_6", .language = .typescript, .second = "'16'" },
        .{ .equal = false, .first = "#size", .language = .typescript, .second = "size" },
        .{ .equal = true, .first = "size", .language = .python, .second = "size" },
        .{ .equal = true, .first = "r#size", .language = .rust, .second = "size" },
        .{ .equal = true, .first = "r#in", .language = .rust, .second = "r#in" },
        .{ .equal = false, .first = "r#in", .language = .rust, .second = "r#inn" },
        .{ .equal = true, .first = "@\"size\"", .language = .zig, .second = "size" },
        .{ .equal = true, .first = "@\"s\\x69ze\"", .language = .zig, .second = "size" },
        .{ .equal = true, .first = "@\"\\u{69}n\"", .language = .zig, .second = "@\"in\"" },
        .{ .equal = false, .first = "@\"size \"", .language = .zig, .second = "size" },
    };

    for (spellings) |spelling| {
        const pair: TextPair = .{ .first = spelling.first, .second = spelling.second };
        const first = name_hash(spelling.language, spelling.first);
        const second = name_hash(spelling.language, spelling.second);

        errdefer std.debug.print("{s} {s}\n", .{ spelling.first, spelling.second });

        try std.testing.expectEqual(spelling.equal, names_equal(spelling.language, &pair));
        try std.testing.expectEqual(spelling.equal, first == second);
    }
}
