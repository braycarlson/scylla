const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Diagnostic = @import("../syntax.zig").diagnostic.Diagnostic;
const Edition = @import("../syntax.zig").grammars.rust.Edition;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Language = @import("../syntax.zig").language.Language;
const Tokens = @import("../syntax.zig").Tokens;
const TreeType = @import("../syntax.zig").tree.TreeType;
const corpus = @import("../testing/corpus.zig");
const detect_goal = @import("../syntax.zig").javascript.relex.detect_goal;
const floor = @import("../testing/floor.zig");
const grammars = @import("../syntax.zig").grammars;
const lex_into = @import("../syntax.zig").raw.lex_into;
const raw_of = @import("../syntax.zig").raw.raw_of;
const scan = @import("../text.zig").scan;
const stripe = @import("../testing/stripe.zig");

const Family = enum {
    plain,
    python,
    script,
    typed,
};

const Grammar = struct {
    comment: []const u8,
    directory: []const u8,
    extension: []const u8,
    family: Family,
    language: Language,
    module: type,
    name: []const u8,
    wrapped: ?Wrapped,
};

const Link = struct {
    binding: u32,
    reference: u32,
};

const MatchAt = struct {
    name: []const u8,
    offset: usize,
    source: []const u8,
};

const NamePair = struct {
    left: []const []const u8,
    right: []const []const u8,
};

const OffsetPair = struct {
    found: []const u32,
    held: []const u32,
};

const Renaming = struct {
    name: []const u8,
    replacement: []const u8,
};

const SummaryPair = struct {
    left: *const Summary,
    right: *const Summary,
};

const Summary = struct {
    bindings: std.ArrayList([]const u8),
    chain: std.ArrayList(Link),
    offsets: std.ArrayList(u32),
    parents: std.ArrayList(u32),
    references: std.ArrayList([]const u8),
    scopes: std.ArrayList([]const u8),

    const blank: Summary = .{
        .bindings = .empty,
        .chain = .empty,
        .offsets = .empty,
        .parents = .empty,
        .references = .empty,
        .scopes = .empty,
    };
};

const Wrapped = struct {
    plain: []const u8,
    wrapped: []const u8,
};

const annotation_count_max: u32 = 1 << 8;
const diagnostic_count_max: u32 = 1 << 12;
const event_count_max: u32 = 1 << 20;
const file_count_max: u32 = 1 << 20;
const fixture_count_min: u32 = 20;
const node_count_max: u32 = 1 << 18;
const none: u32 = std.math.maxInt(u32);
const source_bytes_max: u32 = 1 << 28;
const table_count_max: u32 = 1 << 16;
const token_count_max: u32 = 1 << 18;
const wrapped_count: u32 = 6;
const word_count_max: u32 = 1 << 12;

const every_grammar = [_]Grammar{
    .{
        .comment = "# scylla\n",
        .directory = "tests/fixtures/python-semantic",
        .extension = "py",
        .family = .python,
        .language = .python,
        .module = grammars.python,
        .name = "python",
        .wrapped = null,
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/javascript-semantic",
        .extension = "js",
        .family = .script,
        .language = .javascript,
        .module = grammars.javascript,
        .name = "javascript",
        .wrapped = .{
            .plain = "const one = 1;\n\nfunction run() {\n    return one;\n}\n",
            .wrapped = "const one = 1;\n\nfunction run() {\n    {\n        return one;\n    }\n}\n",
        },
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/typescript-semantic",
        .extension = "ts",
        .family = .typed,
        .language = .typescript,
        .module = grammars.javascript,
        .name = "typescript",
        .wrapped = .{
            .plain = "const one: number = 1;\n\nfunction run(): number {\n    return one;\n}\n",
            .wrapped = "const one: number = 1;\n\nfunction run(): number {\n    {\n" ++
                "        return one;\n    }\n}\n",
        },
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/go-semantic",
        .extension = "go",
        .family = .plain,
        .language = .go,
        .module = grammars.go,
        .name = "go",
        .wrapped = .{
            .plain = "package sample\n\nconst one = 1\n\nfunc run() int {\n\treturn one\n}\n",
            .wrapped = "package sample\n\nconst one = 1\n\nfunc run() int {\n\t{\n\t\treturn one" ++
                "\n\t}\n}\n",
        },
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/rust-semantic",
        .extension = "rs",
        .family = .plain,
        .language = .rust,
        .module = grammars.rust,
        .name = "rust",
        .wrapped = .{
            .plain = "const ONE: usize = 1;\n\nfn run() -> usize {\n    ONE\n}\n",
            .wrapped = "const ONE: usize = 1;\n\nfn run() -> usize {\n    {\n" ++
                "        ONE\n    }\n}\n",
        },
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/zig-semantic",
        .extension = "zig",
        .family = .plain,
        .language = .zig,
        .module = grammars.zig,
        .name = "zig",
        .wrapped = .{
            .plain = "const one: usize = 1;\n\nfn run() usize {\n    return one;\n}\n",
            .wrapped = "const one: usize = 1;\n\nfn run() usize {\n    {\n" ++
                "        return one;\n    }\n}\n",
        },
    },
    .{
        .comment = "// scylla\n",
        .directory = "tests/fixtures/odin-semantic",
        .extension = "odin",
        .family = .plain,
        .language = .odin,
        .module = grammars.odin,
        .name = "odin",
        .wrapped = .{
            .plain = "package sample\n\nONE :: 1\n\nrun :: proc() -> int {\n\treturn ONE\n}\n",
            .wrapped = "package sample\n\nONE :: 1\n\nrun :: proc() -> int {\n\t{\n" ++
                "\t\treturn ONE\n\t}\n}\n",
        },
    },
};

const universe = [_][]const u8{
    "None",
    "Self",
    "Some",
    "bool",
    "console",
    "error",
    "eval",
    "int",
    "len",
    "print",
    "require",
    "string",
    "usize",
    "void",
};

fn CorpusWorkerType(comptime grammar: Grammar) type {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    return struct {
        arena: std.heap.ArenaAllocator,
        machine: *MachineType(grammar),
        root: []const u8,

        const CorpusWorker = @This();
        pub const Item = corpus.File;
        pub const Shared = struct { root: []const u8 };
        pub const Tally = struct { built: u32, renamed: u32 };
        pub const weight = corpus.File.weight;

        pub fn deinit(worker: *CorpusWorker, gpa: std.mem.Allocator) void {
            assert(grammar.name.len > 0);
            assert(grammar.extension.len > 0);

            worker.machine.destroy(gpa);
            worker.arena.deinit();
            worker.* = undefined;
        }

        pub fn init(worker: *CorpusWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
            assert(shared.root.len > 0);
            assert(grammar.comment.len > 0);

            worker.arena = .init(gpa);
            errdefer worker.arena.deinit();

            worker.machine = try MachineType(grammar).create(gpa);
            worker.root = shared.root;
        }

        pub fn visit(worker: *CorpusWorker, file: *const corpus.File, tally: *Tally) !void {
            assert(file.name.len > 0);
            assert(tally.renamed <= tally.built);

            _ = worker.arena.reset(.retain_capacity);

            const arena = worker.arena.allocator();
            const machine = worker.machine;
            const name = file.name;
            const source = file.source;

            if (grammar.language == .rust) {
                machine.edition = Edition.resolve_file(std.testing.io, worker.root, &.{
                    .name_path = name,
                    .source = source,
                });
            }

            if (!machine.built_named(&.{ .name = name, .source = source }, false)) return;

            const held = try machine.summary(arena, source);

            tally.built += 1;

            try chain_checked(grammar, name, &held);
            try shifts(grammar, machine, arena, file, &held);

            var renaming: Renaming = undefined;
            if (!try renaming_of(grammar.language, arena, source, &held, &renaming)) return;

            const swapped_source = try renamed(arena, source, &renaming);

            try require(swapped_source.len == source.len, "{s}: {s}", .{ grammar.name, name });

            if (!machine.built_named(&.{ .name = name, .source = swapped_source }, false)) return;

            const found = try machine.summary(arena, swapped_source);
            const expected = try substituted(arena, &held, &renaming);
            const format = "{s}: {s} reads {s} as {s} differently";

            try require(summary_equal(.{ .left = &found, .right = &expected }), format, .{
                grammar.name,
                name,
                renaming.name,
                renaming.replacement,
            });

            tally.renamed += 1;
        }

        fn selected(basename: []const u8) bool {
            assert(basename.len > 0);

            const dotted = std.Io.Dir.path.extension(basename);

            if (dotted.len == 0) return false;
            return std.mem.eql(u8, dotted[1..], grammar.extension);
        }
    };
}

fn MachineType(comptime grammar: Grammar) type {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    const module = grammar.module;
    const Kind = module.Kind;
    const python = grammar.family == .python;

    return struct {
        edition: Edition,
        events: EventsType(Kind),
        parser: module.Parser,
        raw: ArrayType(Kind),
        scratch: if (python) module.AnnotationScratch else void,
        semantic: module.Semantic,
        tokens: Tokens,
        tree: TreeType(Kind),

        const Machine = @This();

        fn built(machine: *Machine, source: []const u8) bool {
            assert(source.len <= std.math.maxInt(u32));

            return machine.built_named(&.{ .name = "", .source = source }, false);
        }

        fn built_named(
            machine: *Machine,
            options: *const struct { name: []const u8, source: []const u8 },
            allow_diagnostics: bool,
        ) bool {
            assert(options.source.len <= std.math.maxInt(u32));
            assert(options.name.len <= std.math.maxInt(u32));

            machine.lexed(options.source) catch |err| switch (err) {
                error.Truncated => return false,
            };

            assert(machine.raw.count() == machine.tokens.count());

            machine.parsed(&.{ .name = options.name, .source = options.source });

            if (!allow_diagnostics) {
                const found = machine.tree.diagnostic_slice();

                if (Diagnostic.syntax_error_first(found) != null) return false;
            }

            return machine.resolved(options.source);
        }

        fn create(gpa: std.mem.Allocator) !*Machine {
            const machine = try gpa.create(Machine);
            errdefer gpa.destroy(machine);

            machine.edition = .default;

            try machine.events.init(gpa, event_count_max);
            errdefer machine.events.deinit(gpa);

            machine.raw = try .init(gpa, token_count_max);
            errdefer machine.raw.deinit(gpa);

            machine.tokens = try .init(gpa, token_count_max);
            errdefer machine.tokens.deinit(gpa);

            machine.tree = try .init(gpa, .{
                .diagnostic_count_max = diagnostic_count_max,
                .node_count_max = node_count_max,
            });

            errdefer machine.tree.deinit(gpa);

            try machine.create_semantic(gpa);

            assert(machine.raw.capacity() == machine.tokens.items.capacity());
            assert(machine.tree.count() == 0);

            return machine;
        }

        fn create_semantic(machine: *Machine, gpa: std.mem.Allocator) !void {
            assert(machine.raw.capacity() == token_count_max);
            assert(machine.tokens.items.capacity() == token_count_max);

            try machine.semantic.init(gpa, &.{
                .binding_count_max = table_count_max,
                .fact_count_max = table_count_max,
                .reference_count_max = table_count_max,
                .scope_count_max = table_count_max,
            });

            if (!python) return;
            errdefer machine.semantic.deinit(gpa);

            try machine.scratch.init(gpa, &.{
                .node_count_max = annotation_count_max,
                .token_count_max = annotation_count_max,
                .tree_node_count_max = node_count_max,
            });
        }

        fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
            assert(machine.raw.capacity() == token_count_max);
            assert(machine.tokens.items.capacity() == token_count_max);

            if (python) machine.scratch.deinit(gpa);

            machine.semantic.deinit(gpa);
            machine.tree.deinit(gpa);
            machine.tokens.deinit(gpa);
            machine.raw.deinit(gpa);
            machine.events.deinit(gpa);
            gpa.destroy(machine);
        }

        fn lexed(machine: *Machine, source: []const u8) error{Truncated}!void {
            assert(source.len <= std.math.maxInt(u32));

            if (grammar.language == .rust) {
                machine.tokens.clear();

                try module.lex.lex_for(source, &machine.tokens, machine.edition);
                try raw_of(Kind, machine.tokens.slice(), &machine.raw);
            } else {
                try lex_into(
                    Kind,
                    .of(grammar.language),
                    source,
                    &machine.tokens,
                    &machine.raw,
                );
            }

            assert(machine.raw.count() == machine.tokens.count());
        }

        fn parsed(
            machine: *Machine,
            options: *const struct { name: []const u8, source: []const u8 },
        ) void {
            const tokens = machine.tokens.slice();
            const raw = machine.raw.const_slice();

            assert(tokens.len == raw.len);
            assert(options.source.len <= std.math.maxInt(u32));

            switch (grammar.family) {
                .typed => _ = machine.parser.build(
                    options.source,
                    tokens,
                    raw,
                    &machine.events,
                    &machine.tree,
                    .{
                        .ambient = std.mem.endsWith(u8, options.name, ".d.ts"),
                        .dialect = .typescript,
                        .goal = detect_goal(options.source, tokens, raw),
                    },
                ),
                .script => _ = machine.parser.build(
                    options.source,
                    tokens,
                    raw,
                    &machine.events,
                    &machine.tree,
                    .{ .dialect = .javascript, .goal = detect_goal(options.source, tokens, raw) },
                ),
                .plain, .python => _ = if (grammar.language == .rust)
                    machine.parser.build_for(
                        options.source,
                        tokens,
                        raw,
                        &machine.events,
                        &machine.tree,
                        machine.edition,
                    )
                else
                    machine.parser.build(
                        options.source,
                        tokens,
                        raw,
                        &machine.events,
                        &machine.tree,
                    ),
            }
        }

        fn resolved(machine: *Machine, source: []const u8) bool {
            assert(source.len <= std.math.maxInt(u32));

            const tokens = machine.tokens.slice();
            const raw = machine.raw.const_slice();

            assert(tokens.len == raw.len);
            assert(machine.tree.count() > 0);

            const structure = switch (grammar.family) {
                .plain => machine.semantic.build(source, tokens, raw, &machine.tree, &universe),
                .python => machine.semantic.build(
                    &.{
                        .builtins = &universe,
                        .raw = raw,
                        .source = source,
                        .tokens = tokens,
                        .tree = &machine.tree,
                        .version = .py310,
                    },
                    &machine.scratch,
                ),
                .script, .typed => machine.semantic.build(
                    source,
                    tokens,
                    raw,
                    &machine.tree,
                    &.{ .globals = &universe, .module = null, .typed = grammar.family == .typed },
                ),
            };

            return structure == .complete;
        }

        fn summary(machine: *Machine, arena: std.mem.Allocator, source: []const u8) !Summary {
            assert(source.len <= std.math.maxInt(u32));
            assert(machine.tokens.items.capacity() == token_count_max);

            return try summary_of(arena, &machine.semantic, source);
        }
    };
}

fn summary_of(arena: std.mem.Allocator, semantic: anytype, source: []const u8) !Summary {
    assert(source.len <= std.math.maxInt(u32));
    comptime assert(@typeInfo(@TypeOf(semantic)) == .pointer);

    const bindings = semantic.binding_slice();
    const references = semantic.reference_slice();
    var summary: Summary = .blank;

    assert(bindings.len <= table_count_max);
    assert(references.len <= table_count_max);

    for (semantic.scope_slice()) |held| {
        const parent: i64 = held.parent;

        try summary.parents.append(arena, held.parent);

        const formatted = try arena.print("{s} {d}", .{
            try camel_of(arena, @tagName(held.kind)),
            parent,
        });

        try summary.scopes.append(arena, formatted);
    }

    for (bindings) |held| {
        const text = held.name.text(source);

        try summary.offsets.append(arena, held.name.offset);

        const formatted = try arena.print("{s} {s} {d}", .{
            try camel_of(arena, @tagName(held.kind)),
            text,
            held.scope,
        });

        try summary.bindings.append(arena, formatted);
    }

    for (references) |held| {
        const text = held.name.text(source);

        const target = switch (held.resolution) {
            .bound => |bound| target: {
                const binding = bindings[bound];

                try summary.chain.append(arena, .{
                    .binding = binding.scope,
                    .reference = held.scope,
                });

                break :target try arena.print("{s} {d}", .{
                    binding.name.text(source),
                    binding.scope,
                });
            },
            else => try camel_of(arena, @tagName(held.resolution)),
        };

        try summary.references.append(arena, try arena.print("{s} {s}", .{ text, target }));
    }

    assert(summary.offsets.items.len == bindings.len);

    return summary;
}

fn bounded(source: []const u8, offset: usize) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset <= source.len);

    if (offset >= source.len) return false;

    const byte = source[offset];
    return std.ascii.isAlphanumeric(byte) or byte == '_';
}

fn camel_of(arena: std.mem.Allocator, tag: []const u8) ![]const u8 {
    assert(tag.len > 0);

    var found: std.ArrayList(u8) = try .initCapacity(arena, tag.len);
    var raised = true;

    assert(tag[0] != '_');

    for (tag) |byte| {
        if (byte == '_') {
            raised = true;

            continue;
        }

        found.appendAssumeCapacity(if (raised) std.ascii.toUpper(byte) else byte);
        raised = false;
    }

    assert(found.items.len <= tag.len);

    return found.items;
}

fn chain_checked(comptime grammar: Grammar, name: []const u8, held: *const Summary) !void {
    assert(name.len > 0);
    assert(held.parents.items.len == held.scopes.items.len);
    assert(grammar.comment.len <= std.math.maxInt(u32));

    for (held.chain.items) |link| {
        const walked = walks_to(held, link);

        try require(walked, "{s}: {s} resolves a reference outside its own scope chain", .{
            grammar.name,
            name,
        });
    }
}

fn fixtures(gpa: std.mem.Allocator, comptime grammar: Grammar) !corpus.Files {
    assert(grammar.directory.len > 0);

    const Selector = CorpusWorkerType(grammar);
    const io = std.testing.io;
    var files: corpus.Files = .{ .list = .empty };
    errdefer files.deinit(gpa);

    assert(grammar.extension.len > 0);

    var directory = std.Io.Dir.cwd().openDir(io, grammar.directory, .{ .iterate = true }) catch {
        return files;
    };

    defer directory.close(io);

    var iterator = directory.iterate();
    var walked: u32 = 0;

    while (try iterator.next(io)) |entry| : (walked += 1) {
        assert(walked < file_count_max);

        if (entry.kind == .directory) continue;
        if (!Selector.selected(entry.name)) continue;

        const limit: std.Io.Limit = .limited(source_bytes_max);
        const read = directory.readFileAlloc(io, entry.name, gpa, limit);

        const source = read catch |err| switch (err) {
            error.StreamTooLong => continue,
            else => return err,
        };

        errdefer gpa.free(source);

        const name = try gpa.dupe(u8, entry.name);
        errdefer gpa.free(name);

        try files.list.append(gpa, .{ .name = name, .source = source });
    }

    std.mem.sort(corpus.File, files.list.items, {}, corpus.File.less_than);

    return files;
}

fn mangled_within(options: *const struct { name: []const u8, source: []const u8 }) bool {
    assert(options.name.len > 0);
    assert(options.source.len <= std.math.maxInt(u32));

    var offset: u32 = 1;

    for (0..options.source.len) |_| {
        const found = std.mem.findPos(u8, options.source, offset, options.name) orelse return false;
        const end = found + options.name.len;

        offset = @intCast(found + 1);

        if (options.source[found - 1] != '_') continue;
        if (!std.mem.startsWith(u8, options.source[end..], "__")) continue;
        if (!bounded(options.source, end + 2)) continue;
        if (found == 1) return true;
        if (!bounded(options.source, found - 2)) return true;
    }

    return false;
}

fn names_equal(pair: *const NamePair) bool {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    if (pair.left.len != pair.right.len) return false;

    for (pair.left, pair.right) |one, two| {
        if (!std.mem.eql(u8, one, two)) return false;
    }

    return true;
}

fn offsets_shifted(pair: *const OffsetPair, delta: u32) bool {
    assert(delta > 0);
    assert(pair.held.len <= std.math.maxInt(u32));

    if (pair.found.len != pair.held.len) return false;

    for (pair.found, pair.held) |one, two| {
        if (one != two + delta) return false;
    }

    return true;
}

fn renamed(arena: std.mem.Allocator, source: []const u8, renaming: *const Renaming) ![]const u8 {
    assert(source.len <= std.math.maxInt(u32));
    assert(renaming.name.len <= std.math.maxInt(u32));

    const name = renaming.name;
    var found: std.ArrayList(u8) = try .initCapacity(arena, source.len);
    var offset: usize = 0;

    assert(name.len > 0);
    assert(renaming.replacement.len == name.len);

    for (0..source.len) |_| {
        if (offset >= source.len) break;

        if (renamed_at(&.{ .name = name, .offset = offset, .source = source })) {
            try found.appendSlice(arena, renaming.replacement);
            offset += name.len;

            continue;
        }

        try found.append(arena, source[offset]);
        offset += 1;
    }

    assert(offset >= source.len);

    return found.items;
}

fn renamed_at(match: *const MatchAt) bool {
    assert(match.offset < match.source.len);
    assert(match.name.len > 0);

    if (match.offset + match.name.len > match.source.len) return false;
    if (!std.mem.eql(u8, match.source[match.offset..][0..match.name.len], match.name)) return false;

    if (match.offset > 0) {
        if (bounded(match.source, match.offset - 1)) return false;
    }

    return !bounded(match.source, match.offset + match.name.len);
}

fn renaming_of(
    language: Language,
    arena: std.mem.Allocator,
    source: []const u8,
    held: *const Summary,
    renaming: *Renaming,
) !bool {
    assert(language.lexes());
    assert(source.len <= std.math.maxInt(u32));
    assert(held.offsets.items.len == held.bindings.items.len);

    for (held.bindings.items) |row| {
        var words = std.mem.splitScalar(u8, row, ' ');
        const kind = words.next() orelse continue;
        const name = words.next() orelse continue;

        if (std.mem.find(u8, kind, "Import") != null) continue;
        if (std.mem.find(u8, kind, "Use") != null) continue;
        if (!renaming_eligible(language, held, name)) continue;

        if (mangled_within(&.{ .name = name, .source = source })) continue;

        const replacement = try replacement_of(arena, name);
        if (std.mem.find(u8, source, replacement) != null) continue;

        renaming.* = .{ .name = name, .replacement = replacement };

        return true;
    }

    return false;
}

fn renaming_eligible(language: Language, held: *const Summary, name: []const u8) bool {
    assert(language.lexes());
    assert(held.references.items.len <= table_count_max);
    assert(name.len <= source_bytes_max);

    if (name.len < 3) return false;

    for (name) |byte| {
        if (!std.ascii.isAlphanumeric(byte)) return false;
    }

    if (!std.ascii.isAlphabetic(name[0])) return false;

    if (language == .rust) {
        if (std.mem.eql(u8, name, "self")) return false;
    }

    for (universe) |word| {
        if (std.mem.eql(u8, word, name)) return false;
    }

    for (held.references.items) |shown| {
        var words = std.mem.splitScalar(u8, shown, ' ');
        const first = words.next() orelse continue;
        if (!std.mem.eql(u8, first, name)) continue;
        if (std.mem.endsWith(u8, shown, " Builtin")) return false;
    }

    return true;
}

fn replacement_of(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    var shouted = true;

    assert(name.len >= 3);
    assert(std.ascii.isAlphabetic(name[0]));

    for (name) |byte| {
        if (std.ascii.isLower(byte)) shouted = false;
    }

    const capitalised = std.ascii.isUpper(name[0]);
    const head: []const u8 = if (shouted) "ZQ" else if (capitalised) "Zq" else "zq";
    const fill: u8 = if (shouted) 'X' else 'x';
    const replacement = try arena.alloc(u8, name.len);

    @memcpy(replacement[0..head.len], head);
    @memset(replacement[head.len..], fill);

    assert(replacement.len == name.len);

    return replacement;
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn shifts(
    comptime grammar: Grammar,
    machine: *MachineType(grammar),
    arena: std.mem.Allocator,
    file: *const corpus.File,
    held: *const Summary,
) !void {
    assert(file.source.len <= std.math.maxInt(u32));
    assert(grammar.comment.len <= std.math.maxInt(u32));
    assert(file.name.len > 0);

    const written = try std.mem.concat(arena, u8, &.{ grammar.comment, file.source });
    const shebanged = std.mem.startsWith(u8, file.source[scan.mark_width(file.source)..], "#!");

    assert(written.len == grammar.comment.len + file.source.len);

    if (!machine.built_named(&.{ .name = file.name, .source = written }, false)) return;

    const found = try machine.summary(arena, written);

    if (shebanged) return;

    const delta: u32 = @intCast(grammar.comment.len);
    const format = "{s}: {s}";
    const arguments = .{ grammar.name, file.name };

    const bindings_same = names_equal(&.{
        .left = found.bindings.items,
        .right = held.bindings.items,
    });

    const references_same = names_equal(&.{
        .left = found.references.items,
        .right = held.references.items,
    });

    const scopes_same = names_equal(&.{
        .left = found.scopes.items,
        .right = held.scopes.items,
    });

    const shifted = offsets_shifted(
        &.{ .found = found.offsets.items, .held = held.offsets.items },
        delta,
    );

    try require(bindings_same, format, arguments);
    try require(references_same, format, arguments);
    try require(scopes_same, format, arguments);
    try require(std.mem.eql(u32, found.parents.items, held.parents.items), format, arguments);
    try require(shifted, "{s}: {s} does not shift its spans", arguments);
}

fn substituted(arena: std.mem.Allocator, held: *const Summary, renaming: *const Renaming) !Summary {
    assert(renaming.name.len > 0);
    assert(renaming.replacement.len == renaming.name.len);

    var summary: Summary = .{
        .bindings = .empty,
        .chain = held.chain,
        .offsets = held.offsets,
        .parents = held.parents,
        .references = .empty,
        .scopes = held.scopes,
    };

    for (held.bindings.items) |row| {
        try summary.bindings.append(arena, try swapped(arena, row, renaming, 1));
    }

    for (held.references.items) |row| {
        try summary.references.append(arena, try swapped(arena, row, renaming, 0));
    }

    return summary;
}

fn summary_equal(pair: SummaryPair) bool {
    const left = pair.left;
    const right = pair.right;

    assert(left.offsets.items.len == left.bindings.items.len);
    assert(right.offsets.items.len == right.bindings.items.len);

    const bindings_same = names_equal(&.{
        .left = left.bindings.items,
        .right = right.bindings.items,
    });

    if (!bindings_same) return false;
    if (left.chain.items.len != right.chain.items.len) return false;

    for (left.chain.items, right.chain.items) |one, two| {
        if (one.binding != two.binding) return false;
        if (one.reference != two.reference) return false;
    }

    if (!std.mem.eql(u32, left.offsets.items, right.offsets.items)) return false;
    if (!std.mem.eql(u32, left.parents.items, right.parents.items)) return false;

    const references_same = names_equal(&.{
        .left = left.references.items,
        .right = right.references.items,
    });

    if (!references_same) return false;
    return names_equal(&.{ .left = left.scopes.items, .right = right.scopes.items });
}

fn swapped(
    arena: std.mem.Allocator,
    row: []const u8,
    renaming: *const Renaming,
    from: u32,
) ![]const u8 {
    assert(row.len <= std.math.maxInt(u32));
    assert(renaming.name.len > 0);
    assert(from <= 1);

    var found: std.ArrayList(u8) = try .initCapacity(arena, row.len);
    var words = std.mem.splitScalar(u8, row, ' ');
    var index: u32 = 0;

    while (words.next()) |word| : (index += 1) {
        assert(index < word_count_max);

        if (index > 0) try found.append(arena, ' ');

        const chosen = index >= from;

        try found.appendSlice(arena, if (chosen) try renamed(arena, word, renaming) else word);
    }

    assert(found.items.len == row.len);

    return found.items;
}

fn walks_to(held: *const Summary, link: Link) bool {
    assert(link.reference < none);

    const parents = held.parents.items;
    var scope = link.reference;

    assert(parents.len <= table_count_max);
    assert(link.reference < parents.len);

    for (0..parents.len + 1) |_| {
        if (scope == none) return false;
        if (scope == link.binding) return true;

        scope = parents[scope];
    }

    return false;
}

fn corpus_relations(comptime grammar: Grammar, root: []const u8) !void {
    assert(grammar.name.len > 0);
    assert(root.len > 0);

    const gpa = std.testing.allocator;
    const CorpusWorker = CorpusWorkerType(grammar);
    var files = try corpus.collect(gpa, root, source_bytes_max, CorpusWorker.selected);
    defer files.deinit(gpa);

    var tally: CorpusWorker.Tally = .{ .built = 0, .renamed = 0 };

    try stripe.run(CorpusWorker, gpa, &.{ .root = root }, files.slice(), &tally);

    const relations = floor.corpus_relations_of(grammar.name);

    try require(tally.built >= relations.built, "{s}: {d} files built, floor {d}", .{
        grammar.name,
        tally.built,
        relations.built,
    });

    try require(tally.renamed >= relations.renamed, "{s}: {d} files renamed, floor {d}", .{
        grammar.name,
        tally.renamed,
        relations.renamed,
    });
}

fn fixture_allows_diagnostics(grammar: *const Grammar, name: []const u8) bool {
    assert(name.len > 0);
    assert(grammar.name.len > 0);

    if (grammar.family == .script) {
        return std.mem.eql(u8, name, "facts.js") or std.mem.eql(u8, name, "lexical.js");
    }

    if (grammar.family == .typed) {
        return std.mem.eql(u8, name, "declared.ts") or std.mem.eql(u8, name, "signatures.ts");
    }

    return false;
}

fn fixture_chains(comptime grammar: Grammar, arena: *std.heap.ArenaAllocator) !u32 {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try MachineType(grammar).create(gpa);
    defer machine.destroy(gpa);

    var files = try fixtures(gpa, grammar);
    defer files.deinit(gpa);

    var compared: u32 = 0;

    for (files.slice()) |file| {
        _ = arena.reset(.retain_capacity);

        const allow = fixture_allows_diagnostics(&grammar, file.name);

        try require(
            machine.built_named(&.{ .name = file.name, .source = file.source }, allow),
            "{s}: {s} does not build",
            .{ grammar.name, file.name },
        );

        const held = try machine.summary(arena.allocator(), file.source);

        try chain_checked(grammar, file.name, &held);

        compared += 1;
    }

    assert(compared == files.slice().len);

    return compared;
}

fn fixture_renames(comptime grammar: Grammar, arena: *std.heap.ArenaAllocator) !u32 {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try MachineType(grammar).create(gpa);
    defer machine.destroy(gpa);

    var files = try fixtures(gpa, grammar);
    defer files.deinit(gpa);

    var compared: u32 = 0;

    for (files.slice()) |file| {
        _ = arena.reset(.retain_capacity);

        const allocator = arena.allocator();
        const name = file.name;
        const allow = fixture_allows_diagnostics(&grammar, name);
        var renaming: Renaming = undefined;

        try require(
            machine.built_named(&.{ .name = name, .source = file.source }, allow),
            "{s}: {s} does not build",
            .{ grammar.name, name },
        );

        const held = try machine.summary(allocator, file.source);
        if (!try renaming_of(grammar.language, allocator, file.source, &held, &renaming)) continue;

        const written = try renamed(allocator, file.source, &renaming);

        try require(written.len == file.source.len, "{s}: {s}", .{ grammar.name, name });

        try require(
            machine.built_named(&.{ .name = name, .source = written }, allow),
            "{s}: {s} does not build once renamed",
            .{ grammar.name, name },
        );

        const found = try machine.summary(allocator, written);
        const expected = try substituted(allocator, &held, &renaming);
        const format = "{s}: {s} reads {s} as {s} differently";

        try require(summary_equal(.{ .left = &found, .right = &expected }), format, .{
            grammar.name,
            name,
            renaming.name,
            renaming.replacement,
        });

        compared += 1;
    }

    assert(compared <= files.slice().len);

    return compared;
}

fn fixture_shifts(comptime grammar: Grammar, arena: *std.heap.ArenaAllocator) !u32 {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const machine = try MachineType(grammar).create(gpa);
    defer machine.destroy(gpa);

    var files = try fixtures(gpa, grammar);
    defer files.deinit(gpa);

    var compared: u32 = 0;

    for (files.slice()) |file| {
        _ = arena.reset(.retain_capacity);

        const allocator = arena.allocator();
        const name = file.name;
        const allow = fixture_allows_diagnostics(&grammar, name);
        const built_raw = machine.built_named(&.{ .name = name, .source = file.source }, allow);

        try require(built_raw, "{s}: {s} does not build", .{ grammar.name, name });

        const held = try machine.summary(allocator, file.source);
        const written = try std.mem.concat(allocator, u8, &.{ grammar.comment, file.source });
        const built_shifted = machine.built_named(&.{ .name = name, .source = written }, allow);

        try require(built_shifted, "{s}: {s} does not build under a comment", .{
            grammar.name,
            name,
        });

        const found = try machine.summary(allocator, written);
        const delta: u32 = @intCast(grammar.comment.len);
        const format = "{s}: {s}";
        const arguments = .{ grammar.name, name };

        const bindings_same = names_equal(&.{
            .left = found.bindings.items,
            .right = held.bindings.items,
        });

        const references_same = names_equal(&.{
            .left = found.references.items,
            .right = held.references.items,
        });

        const scopes_same = names_equal(&.{
            .left = found.scopes.items,
            .right = held.scopes.items,
        });

        const shifted = offsets_shifted(
            &.{ .found = found.offsets.items, .held = held.offsets.items },
            delta,
        );

        try require(bindings_same, format, arguments);
        try require(references_same, format, arguments);
        try require(scopes_same, format, arguments);
        try require(shifted, "{s}: {s} does not shift its spans", arguments);

        compared += 1;
    }

    assert(compared == files.slice().len);

    return compared;
}

fn wrapped_holds(comptime grammar: Grammar, arena: std.mem.Allocator) !bool {
    assert(grammar.comment.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    const held = grammar.wrapped orelse return false;
    const machine = try MachineType(grammar).create(gpa);
    defer machine.destroy(gpa);

    try require(machine.built(held.plain), "{s}: the plain source does not build", .{
        grammar.name,
    });

    const plain = try machine.summary(arena, held.plain);

    try require(machine.built(held.wrapped), "{s}: the wrapped source does not build", .{
        grammar.name,
    });

    const found = try machine.summary(arena, held.wrapped);

    try require(
        found.scopes.items.len == plain.scopes.items.len + 1,
        "{s}: wrapping a body adds more than one scope",
        .{grammar.name},
    );

    const references_same = names_equal(&.{
        .left = found.references.items,
        .right = plain.references.items,
    });

    try require(
        references_same,
        "{s}: wrapping a body moves a resolution",
        .{grammar.name},
    );

    return true;
}

test "every reference names a binding on its own scope chain" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    var compared: u32 = 0;

    inline for (every_grammar) |grammar| compared += try fixture_chains(grammar, &arena);

    try require(compared > fixture_count_min, "the fixtures went missing", .{});
}

test "a class name counts as mangled only where a private name follows it" {
    const cases = [_]struct { []const u8, bool }{
        .{ "x._Holder__secret\n", true },
        .{ "_Holder__secret = 1\n", true },
        .{ "_Holder__", false },
        .{ "__Holder__\n", false },
        .{ "a_Holder__secret\n", false },
        .{ "Holder__secret\n", false },
        .{ "_Holder_secret\n", false },
        .{ "__Holder__ or _Holder__2\n", true },
        .{ "Holder", false },
    };

    for (cases) |case| {
        try std.testing.expectEqual(
            case[1],
            mangled_within(&.{ .name = "Holder", .source = case[0] }),
        );
    }
}

test "renaming one identifier throughout a file changes no resolution" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    var compared: u32 = 0;

    inline for (every_grammar) |grammar| compared += try fixture_renames(grammar, &arena);

    try require(compared > fixture_count_min, "the fixtures went missing", .{});
}

test "prepending a comment shifts every span and changes nothing else" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    var compared: u32 = 0;

    inline for (every_grammar) |grammar| compared += try fixture_shifts(grammar, &arena);

    try require(compared > fixture_count_min, "the fixtures went missing", .{});
}

test "wrapping a body in one block adds one scope and moves no resolution" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();

    var compared: u32 = 0;

    inline for (every_grammar) |grammar| {
        if (try wrapped_holds(grammar, arena.allocator())) compared += 1;
    }

    try require(compared == wrapped_count, "a language lost its wrapped pair", .{});
}

test "the three relations hold over the corpus" {
    const root = corpus.named(.root) orelse return error.SkipZigTest;

    inline for (every_grammar) |grammar| try corpus_relations(grammar, root);
}
