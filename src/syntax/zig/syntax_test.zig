const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Random = @import("../../testing/random.zig");
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const lex = @import("lex.zig").lex;
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
const parse_error = @import("parse_error.zig");
const raw_of = @import("../raw.zig").raw_of;
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Diagnostic = Tree.Diagnostic;
const Events = EventsType(Kind);
const Node = Tree.Node;
const Row = oracle.Row;
const Tree = TreeType(Kind);

const Capacity = struct {
    event_count_max: u32,
    node_count_max: u32,
    token_count_max: u32,
};

const Machine = struct {
    capacity: Capacity,
    events: Events,
    expected: std.ArrayList(Row),
    held: std.ArrayList(Row),
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*Machine {
        return create_with(gpa, capacity_default);
    }

    fn create_with(gpa: std.mem.Allocator, capacity: Capacity) !*Machine {
        assert(capacity.token_count_max > 0);
        assert(capacity.event_count_max >= capacity.token_count_max);

        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        machine.capacity = capacity;

        try machine.events.init(gpa, capacity.event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.raw = try .init(gpa, capacity.token_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, capacity.token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = capacity.node_count_max,
        });
        machine.expected = .empty;
        machine.held = .empty;

        assert(machine.raw.capacity() == machine.tokens.items.capacity());
        assert(machine.tree.count() == 0);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == machine.capacity.token_count_max);
        assert(machine.tokens.items.capacity() == machine.capacity.token_count_max);

        machine.held.deinit(gpa);
        machine.expected.deinit(gpa);
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn complete(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.tokens.items.full() or machine.tokens.count() > 0);

        return true;
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    fn invalid(machine: *const Machine) ?u32 {
        const raw = machine.raw.const_slice();
        const tokens = machine.tokens.slice();

        assert(raw.len == tokens.len);

        const position = std.mem.findScalar(Kind, raw, .error_token) orelse return null;

        assert(raw[position] == .error_token);

        return tokens[position].offset;
    }

    fn rejected(machine: *const Machine) ?u32 {
        const errors = machine.tree.diagnostic_slice();

        assert(errors.len <= diagnostic_count_max);

        if (errors.len == 0) return null;

        assert(errors[0].span.length <= std.math.maxInt(u32) - errors[0].span.offset);

        return errors[0].span.offset;
    }

    fn parse(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        try require(machine.run(source), "the source overran its tokens", .{});

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= machine.capacity.event_count_max);

        return machine.parser.build(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
        );
    }

    fn parse_zon(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        try require(machine.run(source), "the source overran its tokens", .{});

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= machine.capacity.event_count_max);

        return machine.parser.build_zon(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
        );
    }

    fn walk(machine: *Machine, gpa: std.mem.Allocator, length: u32) !void {
        const tokens = machine.tokens.slice();

        assert(tokens.len == machine.raw.count());
        if (tokens.len > 0) assert(tokens[tokens.len - 1].end() <= length);

        machine.held.clearRetainingCapacity();

        if (machine.tree.count() == 0) return;

        for (machine.tree.slice()) |node| {
            if (std.mem.findScalar(Kind, &skipped, node.kind) != null) continue;

            const span = node.span(Token, tokens);
            const name = oracle_names.name_of(Kind, node.kind);

            if (node.kind == .root) {
                try machine.held.append(gpa, .{ .name = name, .offset = 0, .end = length });

                continue;
            }

            try machine.held.append(gpa, .{
                .name = name,
                .offset = span.offset,
                .end = span.end(),
            });
        }

        Row.sort_slice(machine.held.items);
    }

    fn census(machine: *const Machine) Census {
        var kinds: [statements.len]Kind = undefined;
        var found: Census = @splat(0);

        for (statements, &kinds) |name, *kind| {
            const held = oracle_names.kind_of(Kind, name);

            assert(held != null);

            kind.* = held.?;
        }

        for (machine.tree.slice()) |node| {
            const index = std.mem.findScalar(Kind, &kinds, node.kind) orelse continue;

            found[index] += 1;
        }

        assert(std.mem.findScalar(Kind, &kinds, .root) == null);

        return found;
    }

    fn walk_matches(
        machine: *Machine,
        gpa: std.mem.Allocator,
        source: []const u8,
        rows: []const Row,
    ) !bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(rows.len <= std.math.maxInt(u32));

        const length: u32 = @intCast(source.len);

        try machine.walk(gpa, length);
        try wanted(gpa, length, rows, &machine.expected);

        assert(machine.held.items.len <= machine.tree.count());
        assert(machine.expected.items.len <= rows.len);

        return rows_equal(&.{ .expected = machine.expected.items, .held = machine.held.items });
    }
};

const Census = [statements.len]u32;

const Check = enum {
    census,
    classify,
    invariants,
    walk,
};

const CorpusShared = struct {
    carried: *const oracle.Residue,
    golden: ?[]const u8,
};

const CorpusTally = struct {
    abstained: u32,
    compared: u32,
    differing: u32,
};

const ControlCase = struct {
    after: []const u8,
    before: []const u8,
    bytes: []const u8,
};

const Differing = struct {
    count: u32,
    shown_end: usize,
    text: std.ArrayList(u8),

    fn noted(differing: *Differing) void {
        differing.count += 1;

        if (differing.count <= report_shown_max) differing.shown_end = differing.text.items.len;

        assert(differing.count > 0);
        assert(differing.shown_end <= differing.text.items.len);
    }
};

const Fixture = corpus.File;

const InvalidCase = struct {
    kind: Diagnostic.Kind,
    offset: u32,
    source: []const u8,
};

const Nesting = struct {
    close: []const u8,
    kind: Kind,
    leaf: []const u8,
    open: []const u8,
};

const Outcome = enum {
    abstained,
    compared,
};

const RecoveryCase = struct {
    offsets: []const u32,
    source: []const u8,
};

const TreeCase = struct {
    source: []const u8,
    rows: []const Row,
};

const Walked = enum {
    abstained,
    differs,
    matches,
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~;'\"\\@?constfnvarpubtryswitchunion" ++
    "\x00\xff\xc3\xa9";

const capacity_default: Capacity = .{
    .event_count_max = event_count_max,
    .node_count_max = node_count_max,
    .token_count_max = token_count_max,
};

const capacity_large: Capacity = .{
    .event_count_max = event_count_max * 16,
    .node_count_max = node_count_max * 16,
    .token_count_max = token_count_max * 16,
};

const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x000C_0000;
const every_category = [_][]const u8{ "not-zig", "shape" };
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/zig";
const golden_root = "tests/fixtures/golden-zig";
const link_count: u32 = 300;
const node_count_max: u32 = 0x0004_0000;
const none: u32 = std.math.maxInt(u32);
const not_zig = [_][]const u8{"not-zig"};
const report_lines_max: u32 = 24;
const report_shown_max: u32 = 3;
const residue_name = "residue-zig.json";
const skipped = [_]Kind{.error_node};
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const suite = "syntax_zig";
const token_count_max: u32 = 0x0004_0000;

const statements = [_][]const u8{
    "block",
    "builtin_call",
    "call",
    "container_decl",
    "container_field",
    "defer",
    "errdefer",
    "field_access",
    "fn_decl",
    "fn_proto",
    "for",
    "identifier",
    "if",
    "return",
    "switch",
    "switch_case",
    "test_decl",
    "try",
    "var_decl",
    "while",
};

const families = std.StaticStringMap([]const u8).initComptime(.{
    .{ "aligned_var_decl", "var_decl" },
    .{ "array_init_comma", "array_init" },
    .{ "array_init_dot_comma", "array_init_dot" },
    .{ "array_init_dot_two", "array_init_dot" },
    .{ "array_init_dot_two_comma", "array_init_dot" },
    .{ "array_init_one", "array_init" },
    .{ "array_init_one_comma", "array_init" },
    .{ "array_type_sentinel", "array_type" },
    .{ "asm_simple", "asm" },
    .{ "block_semicolon", "block" },
    .{ "block_two", "block" },
    .{ "block_two_semicolon", "block" },
    .{ "builtin_call_comma", "builtin_call" },
    .{ "builtin_call_two", "builtin_call" },
    .{ "builtin_call_two_comma", "builtin_call" },
    .{ "call_comma", "call" },
    .{ "call_one", "call" },
    .{ "call_one_comma", "call" },
    .{ "container_decl_arg", "container_decl" },
    .{ "container_decl_arg_trailing", "container_decl" },
    .{ "container_decl_trailing", "container_decl" },
    .{ "container_decl_two", "container_decl" },
    .{ "container_decl_two_trailing", "container_decl" },
    .{ "container_field_align", "container_field" },
    .{ "container_field_init", "container_field" },
    .{ "fn_proto_multi", "fn_proto" },
    .{ "fn_proto_one", "fn_proto" },
    .{ "fn_proto_simple", "fn_proto" },
    .{ "for_simple", "for" },
    .{ "global_var_decl", "var_decl" },
    .{ "if_simple", "if" },
    .{ "local_var_decl", "var_decl" },
    .{ "ptr_type_aligned", "ptr_type" },
    .{ "ptr_type_bit_range", "ptr_type" },
    .{ "ptr_type_sentinel", "ptr_type" },
    .{ "simple_var_decl", "var_decl" },
    .{ "slice_open", "slice" },
    .{ "slice_sentinel", "slice" },
    .{ "struct_init_comma", "struct_init" },
    .{ "struct_init_dot_comma", "struct_init_dot" },
    .{ "struct_init_dot_two", "struct_init_dot" },
    .{ "struct_init_dot_two_comma", "struct_init_dot" },
    .{ "struct_init_one", "struct_init" },
    .{ "struct_init_one_comma", "struct_init" },
    .{ "switch_case_inline", "switch_case" },
    .{ "switch_case_inline_one", "switch_case" },
    .{ "switch_case_one", "switch_case" },
    .{ "switch_comma", "switch" },
    .{ "tagged_union_enum_tag", "tagged_union" },
    .{ "tagged_union_enum_tag_trailing", "tagged_union" },
    .{ "tagged_union_trailing", "tagged_union" },
    .{ "tagged_union_two", "tagged_union" },
    .{ "tagged_union_two_trailing", "tagged_union" },
    .{ "while_cont", "while" },
    .{ "while_simple", "while" },
});

const block_cases = [_]TreeCase{
    .{
        .source = "const a = true;\nconst x = if (a) {} else {} & 0;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 49 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 47 },
            .{ .name = "identifier", .offset = 30, .end = 31 },
            .{ .name = "block_two", .offset = 33, .end = 35 },
            .{ .name = "block_two", .offset = 41, .end = 43 },
            .{ .name = "number_literal", .offset = 46, .end = 47 },
            .{ .name = "bit_and", .offset = 41, .end = 47 },
            .{ .name = "if", .offset = 26, .end = 47 },
        },
    },
    .{
        .source = "const a = true;\nconst x = while (a) {} else {} & 0;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 52 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 50 },
            .{ .name = "identifier", .offset = 33, .end = 34 },
            .{ .name = "block_two", .offset = 36, .end = 38 },
            .{ .name = "block_two", .offset = 44, .end = 46 },
            .{ .name = "number_literal", .offset = 49, .end = 50 },
            .{ .name = "bit_and", .offset = 44, .end = 50 },
            .{ .name = "while", .offset = 26, .end = 50 },
        },
    },
    .{
        .source = "const a = [_]u8{1};\nconst c = true;\nconst x = for (a) |_| {} else {} or c;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 75 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "identifier", .offset = 11, .end = 12 },
            .{ .name = "identifier", .offset = 13, .end = 15 },
            .{ .name = "array_type", .offset = 10, .end = 15 },
            .{ .name = "number_literal", .offset = 16, .end = 17 },
            .{ .name = "array_init_one", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 34 },
            .{ .name = "identifier", .offset = 30, .end = 34 },
            .{ .name = "simple_var_decl", .offset = 36, .end = 73 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "block_two", .offset = 58, .end = 60 },
            .{ .name = "block_two", .offset = 66, .end = 68 },
            .{ .name = "identifier", .offset = 72, .end = 73 },
            .{ .name = "bool_or", .offset = 66, .end = 73 },
            .{ .name = "for", .offset = 46, .end = 73 },
        },
    },
    .{
        .source = "const a = 1;\nconst x = switch (a) { else => {} & 0 };\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 54 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 11 },
            .{ .name = "number_literal", .offset = 10, .end = 11 },
            .{ .name = "simple_var_decl", .offset = 13, .end = 52 },
            .{ .name = "identifier", .offset = 31, .end = 32 },
            .{ .name = "block_two", .offset = 44, .end = 46 },
            .{ .name = "number_literal", .offset = 49, .end = 50 },
            .{ .name = "bit_and", .offset = 44, .end = 50 },
            .{ .name = "switch_case_one", .offset = 36, .end = 50 },
            .{ .name = "switch", .offset = 23, .end = 52 },
        },
    },
    .{
        .source = "const a = true;\nconst x = if (a) {} & 0 else {};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 49 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 47 },
            .{ .name = "identifier", .offset = 30, .end = 31 },
            .{ .name = "block_two", .offset = 33, .end = 35 },
            .{ .name = "number_literal", .offset = 38, .end = 39 },
            .{ .name = "bit_and", .offset = 33, .end = 39 },
            .{ .name = "block_two", .offset = 45, .end = 47 },
            .{ .name = "if", .offset = 26, .end = 47 },
        },
    },
    .{
        .source = "const a = true;\ntest { if (a) {} else {} & 0; }\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 48 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "identifier", .offset = 27, .end = 28 },
            .{ .name = "block_two", .offset = 30, .end = 32 },
            .{ .name = "block_two", .offset = 38, .end = 40 },
            .{ .name = "if", .offset = 23, .end = 40 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "address_of", .offset = 41, .end = 44 },
            .{ .name = "block_two_semicolon", .offset = 21, .end = 47 },
            .{ .name = "test_decl", .offset = 16, .end = 47 },
        },
    },
    .{
        .source = "const a = 1;\ntest { switch (a) { else => {} & 0, } }\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 53 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 11 },
            .{ .name = "number_literal", .offset = 10, .end = 11 },
            .{ .name = "identifier", .offset = 28, .end = 29 },
            .{ .name = "block_two", .offset = 41, .end = 43 },
            .{ .name = "number_literal", .offset = 46, .end = 47 },
            .{ .name = "bit_and", .offset = 41, .end = 47 },
            .{ .name = "switch_case_one", .offset = 33, .end = 47 },
            .{ .name = "switch_comma", .offset = 20, .end = 50 },
            .{ .name = "block_two", .offset = 18, .end = 52 },
            .{ .name = "test_decl", .offset = 13, .end = 52 },
        },
    },
};

const control_bytes = "\x00\x01\x02\x03\x04\x05\x06\x07\x08\x09\x0b\x0c\x0d\x0e\x0f" ++
    "\x10\x11\x12\x13\x14\x15\x16\x17\x18\x19\x1a\x1b\x1c\x1d\x1e\x1f\x7f";

const control_cases = [_]ControlCase{
    .{ .after = "b\";\nconst t = 1;\n", .before = "const s = \"a", .bytes = control_bytes ++ "\n" },
    .{ .after = "b';\nconst t = 1;\n", .before = "const s = 'a", .bytes = control_bytes ++ "\n" },
    .{ .after = "b\n;\nconst t = 1;\n", .before = "const s =\n    \\\\a", .bytes = control_bytes },
    .{ .after = "b\nconst t = 1;\n", .before = "const s = 1; // a", .bytes = control_bytes },
    .{ .after = "b\nconst t = 1;\n", .before = "/// a", .bytes = control_bytes[1..] },
    .{ .after = "b\nconst t = 1;\n", .before = "//! a", .bytes = control_bytes[1..] },
    .{ .after = "b\nconst t = 1;\n", .before = "//// a", .bytes = control_bytes },
};

const destructure_cases = [_]TreeCase{
    .{
        .source = "test {\n    (a), b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 33 },
            .{ .name = "identifier", .offset = 12, .end = 13 },
            .{ .name = "grouped_expression", .offset = 11, .end = 14 },
            .{ .name = "identifier", .offset = 16, .end = 17 },
            .{ .name = "number_literal", .offset = 23, .end = 24 },
            .{ .name = "number_literal", .offset = 26, .end = 27 },
            .{ .name = "array_init_dot_two", .offset = 20, .end = 29 },
            .{ .name = "assign_destructure", .offset = 11, .end = 29 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 32 },
            .{ .name = "test_decl", .offset = 0, .end = 32 },
        },
    },
    .{
        .source = "test {\n    (&a).*, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 36 },
            .{ .name = "identifier", .offset = 13, .end = 14 },
            .{ .name = "address_of", .offset = 12, .end = 14 },
            .{ .name = "grouped_expression", .offset = 11, .end = 15 },
            .{ .name = "deref", .offset = 11, .end = 17 },
            .{ .name = "identifier", .offset = 19, .end = 20 },
            .{ .name = "number_literal", .offset = 26, .end = 27 },
            .{ .name = "number_literal", .offset = 29, .end = 30 },
            .{ .name = "array_init_dot_two", .offset = 23, .end = 32 },
            .{ .name = "assign_destructure", .offset = 11, .end = 32 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 35 },
            .{ .name = "test_decl", .offset = 0, .end = 35 },
        },
    },
    .{
        .source = "test {\n    @field(s, \"a\"), s.b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 46 },
            .{ .name = "identifier", .offset = 18, .end = 19 },
            .{ .name = "string_literal", .offset = 21, .end = 24 },
            .{ .name = "builtin_call_two", .offset = 11, .end = 25 },
            .{ .name = "identifier", .offset = 27, .end = 28 },
            .{ .name = "field_access", .offset = 27, .end = 30 },
            .{ .name = "number_literal", .offset = 36, .end = 37 },
            .{ .name = "number_literal", .offset = 39, .end = 40 },
            .{ .name = "array_init_dot_two", .offset = 33, .end = 42 },
            .{ .name = "assign_destructure", .offset = 11, .end = 42 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 45 },
            .{ .name = "test_decl", .offset = 0, .end = 45 },
        },
    },
    .{
        .source = "test {\n    defer @as(*u8, &a).*, a = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 50 },
            .{ .name = "identifier", .offset = 22, .end = 24 },
            .{ .name = "ptr_type_aligned", .offset = 21, .end = 24 },
            .{ .name = "identifier", .offset = 27, .end = 28 },
            .{ .name = "address_of", .offset = 26, .end = 28 },
            .{ .name = "builtin_call_two", .offset = 17, .end = 29 },
            .{ .name = "deref", .offset = 17, .end = 31 },
            .{ .name = "identifier", .offset = 33, .end = 34 },
            .{ .name = "number_literal", .offset = 40, .end = 41 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "array_init_dot_two", .offset = 37, .end = 46 },
            .{ .name = "assign_destructure", .offset = 17, .end = 46 },
            .{ .name = "defer", .offset = 11, .end = 46 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 49 },
            .{ .name = "test_decl", .offset = 0, .end = 49 },
        },
    },
    .{
        .source = "test {\n    if (true) f() else a, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 50 },
            .{ .name = "identifier", .offset = 15, .end = 19 },
            .{ .name = "identifier", .offset = 21, .end = 22 },
            .{ .name = "call_one", .offset = 21, .end = 24 },
            .{ .name = "identifier", .offset = 30, .end = 31 },
            .{ .name = "identifier", .offset = 33, .end = 34 },
            .{ .name = "number_literal", .offset = 40, .end = 41 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "array_init_dot_two", .offset = 37, .end = 46 },
            .{ .name = "assign_destructure", .offset = 30, .end = 46 },
            .{ .name = "if", .offset = 11, .end = 46 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 49 },
            .{ .name = "test_decl", .offset = 0, .end = 49 },
        },
    },
    .{
        .source = "test {\n    while (true) f() else a, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 53 },
            .{ .name = "identifier", .offset = 18, .end = 22 },
            .{ .name = "identifier", .offset = 24, .end = 25 },
            .{ .name = "call_one", .offset = 24, .end = 27 },
            .{ .name = "identifier", .offset = 33, .end = 34 },
            .{ .name = "identifier", .offset = 36, .end = 37 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "number_literal", .offset = 46, .end = 47 },
            .{ .name = "array_init_dot_two", .offset = 40, .end = 49 },
            .{ .name = "assign_destructure", .offset = 33, .end = 49 },
            .{ .name = "while", .offset = 11, .end = 49 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 52 },
            .{ .name = "test_decl", .offset = 0, .end = 52 },
        },
    },
    .{
        .source = "test {\n    try left, const right = pair;\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 43 },
            .{ .name = "identifier", .offset = 15, .end = 19 },
            .{ .name = "try", .offset = 11, .end = 19 },
            .{ .name = "simple_var_decl", .offset = 21, .end = 32 },
            .{ .name = "identifier", .offset = 35, .end = 39 },
            .{ .name = "assign_destructure", .offset = 11, .end = 39 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 42 },
            .{ .name = "test_decl", .offset = 0, .end = 42 },
        },
    },
    .{
        .source = "test {\n    if (c) if (c) a else b, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 52 },
            .{ .name = "identifier", .offset = 15, .end = 16 },
            .{ .name = "identifier", .offset = 22, .end = 23 },
            .{ .name = "identifier", .offset = 25, .end = 26 },
            .{ .name = "identifier", .offset = 32, .end = 33 },
            .{ .name = "if", .offset = 18, .end = 33 },
            .{ .name = "identifier", .offset = 35, .end = 36 },
            .{ .name = "number_literal", .offset = 42, .end = 43 },
            .{ .name = "number_literal", .offset = 45, .end = 46 },
            .{ .name = "array_init_dot_two", .offset = 39, .end = 48 },
            .{ .name = "assign_destructure", .offset = 18, .end = 48 },
            .{ .name = "if_simple", .offset = 11, .end = 48 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 51 },
            .{ .name = "test_decl", .offset = 0, .end = 51 },
        },
    },
    .{
        .source = "test {\n    if (c) a += 1 else b, a = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 50 },
            .{ .name = "identifier", .offset = 15, .end = 16 },
            .{ .name = "identifier", .offset = 18, .end = 19 },
            .{ .name = "number_literal", .offset = 23, .end = 24 },
            .{ .name = "assign_add", .offset = 18, .end = 24 },
            .{ .name = "identifier", .offset = 30, .end = 31 },
            .{ .name = "identifier", .offset = 33, .end = 34 },
            .{ .name = "number_literal", .offset = 40, .end = 41 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "array_init_dot_two", .offset = 37, .end = 46 },
            .{ .name = "assign_destructure", .offset = 30, .end = 46 },
            .{ .name = "if", .offset = 11, .end = 46 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 49 },
            .{ .name = "test_decl", .offset = 0, .end = 49 },
        },
    },
    .{
        .source = "test {\n    if (c) a else nosuspend a, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 55 },
            .{ .name = "identifier", .offset = 15, .end = 16 },
            .{ .name = "identifier", .offset = 18, .end = 19 },
            .{ .name = "identifier", .offset = 35, .end = 36 },
            .{ .name = "identifier", .offset = 38, .end = 39 },
            .{ .name = "number_literal", .offset = 45, .end = 46 },
            .{ .name = "number_literal", .offset = 48, .end = 49 },
            .{ .name = "array_init_dot_two", .offset = 42, .end = 51 },
            .{ .name = "assign_destructure", .offset = 35, .end = 51 },
            .{ .name = "nosuspend", .offset = 25, .end = 51 },
            .{ .name = "if", .offset = 11, .end = 51 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 54 },
            .{ .name = "test_decl", .offset = 0, .end = 54 },
        },
    },
    .{
        .source = "test {\n    if (c) a else comptime a += 1;\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 44 },
            .{ .name = "identifier", .offset = 15, .end = 16 },
            .{ .name = "identifier", .offset = 18, .end = 19 },
            .{ .name = "identifier", .offset = 34, .end = 35 },
            .{ .name = "number_literal", .offset = 39, .end = 40 },
            .{ .name = "assign_add", .offset = 34, .end = 40 },
            .{ .name = "comptime", .offset = 25, .end = 40 },
            .{ .name = "if", .offset = 11, .end = 40 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 43 },
            .{ .name = "test_decl", .offset = 0, .end = 43 },
        },
    },
    .{
        .source = "test {\n    if (c) comptime a, b = .{ 1, 2 };\n}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 47 },
            .{ .name = "identifier", .offset = 15, .end = 16 },
            .{ .name = "identifier", .offset = 27, .end = 28 },
            .{ .name = "comptime", .offset = 18, .end = 28 },
            .{ .name = "identifier", .offset = 30, .end = 31 },
            .{ .name = "number_literal", .offset = 37, .end = 38 },
            .{ .name = "number_literal", .offset = 40, .end = 41 },
            .{ .name = "array_init_dot_two", .offset = 34, .end = 43 },
            .{ .name = "assign_destructure", .offset = 18, .end = 43 },
            .{ .name = "if_simple", .offset = 11, .end = 43 },
            .{ .name = "block_two_semicolon", .offset = 5, .end = 46 },
            .{ .name = "test_decl", .offset = 0, .end = 46 },
        },
    },
};

const invalid_cases = [_]InvalidCase{
    .{ .kind = .invalid_byte, .offset = 12, .source = "const s = \"a" },
    .{ .kind = .invalid_byte, .offset = 12, .source = "const s = 'a" },
    .{ .kind = .invalid_byte, .offset = 11, .source = "const s = \"" },
    .{ .kind = .invalid_byte, .offset = 16, .source = "const s =\n    \"a\tb\";\n" },
    .{ .kind = .invalid_byte, .offset = 13, .source = "const s = \"a\\\nb\";\n" },
    .{ .kind = .invalid_byte, .offset = 13, .source = "const s = \"a\\\tb\";\n" },
    .{ .kind = .invalid_byte, .offset = 12, .source = "const s = '\\\x00';\n" },
    .{ .kind = .invalid_byte, .offset = 12, .source = "const s = \"a\r\nb\";\n" },
    .{ .kind = .invalid_byte, .offset = 12, .source = "const s = \"a\tb\x01c\";\n" },
    .{ .kind = .invalid_byte, .offset = 14, .source = "const s = a \"b\tc\";\n" },
    .{ .kind = .invalid_byte, .offset = 16, .source = "test {\n    a: \"b\tc\";\n}\n" },
    .{ .kind = .invalid_byte, .offset = 18, .source = "test {\n    f(1, \"b\tc\");\n}\n" },
    .{ .kind = .invalid_byte, .offset = 7, .source = "test \"a\tb\" {}\n" },
    .{ .kind = .invalid_byte, .offset = 17, .source = "const s =\n    \\\\a\r\r\n;\n" },
    .{ .kind = .invalid_byte, .offset = 4, .source = "// a\r\r\nconst s = 1;\n" },
    .{ .kind = .invalid_byte, .offset = 4, .source = "// a\r" },
    .{ .kind = .invalid_byte, .offset = 19, .source = "const s = f(1, // a\tb\n    2);\n" },
    .{ .kind = .invalid_byte, .offset = 2, .source = "//\t" },
    .{ .kind = .expected_type, .offset = 5, .source = "/// a\x00b\nconst t = 1;\n" },
    .{ .kind = .expected_expression, .offset = 10, .source = "const s = @\"a\tb\";\n" },
    .{ .kind = .expected_expression, .offset = 10, .source = "const s = @\"a" },
    .{ .kind = .expected_expression, .offset = 10, .source = "const s = \\\tb;\n" },
    .{ .kind = .expected_expression, .offset = 10, .source = "const s = \x01;\n" },
    .{ .kind = .unexpected_token, .offset = 6, .source = "const @\"a\tb\" = 1;\n" },
};

const recovery_cases = [_]RecoveryCase{
    .{ .source = "test {\n    f(a b);\n}\n", .offsets = &.{15} },
    .{ .source = "const x = .{ a b };\n", .offsets = &.{15} },
    .{ .source = "test {\n    x = x ^ (x union 29);\n}\n", .offsets = &.{22} },
    .{ .source = "test {\n    try expect((f32, 1) == -1);\n}\n", .offsets = &.{26} },
    .{ .source = "fn f(a: u8 b: u1) void {}\n", .offsets = &.{11} },
    .{ .source = "test {\n    if (s != const) g();\n}\n", .offsets = &.{ 20, 20 } },
    .{ .source = "test {\n    f(a b);\n    g(c d);\n}\n", .offsets = &.{ 15, 27 } },
    .{ .source = "test {\n    a[i j];\n}\n", .offsets = &.{15} },
    .{ .source = "const a = struct { x: u8 y: u8 };\n", .offsets = &.{25} },
    .{ .source = "test {\n    while (a b) {}\n}\n", .offsets = &.{20} },
    .{ .source = "test {\n    x = 1 y;\n    z = 2;\n}\n", .offsets = &.{17} },
    .{ .source = "const a = 1 const b = 2;\n", .offsets = &.{12} },
    .{ .source = "test {\n    f();\n    @\"a\\\x00b\"\n    g();\n}\n", .offsets = &.{20} },
    .{ .source = "test {\n    f();\n    /// a\x00b\n    g();\n}\n", .offsets = &.{20} },
    .{ .source = "test {\n    defer {}\n    ({})\n    var a: u8 = 1;\n}\n", .offsets = &.{28} },
    .{
        .source = "const A = struct {\n    @\"a\x00b\"\n    const b = 1;\n};\n",
        .offsets = &.{18},
    },
};

const split_cases = [_]TreeCase{
    .{
        .source = "const a = 1;\nconst b = u8;\nconst x = a**b;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 43 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 11 },
            .{ .name = "number_literal", .offset = 10, .end = 11 },
            .{ .name = "simple_var_decl", .offset = 13, .end = 25 },
            .{ .name = "identifier", .offset = 23, .end = 25 },
            .{ .name = "simple_var_decl", .offset = 27, .end = 41 },
            .{ .name = "identifier", .offset = 37, .end = 38 },
            .{ .name = "identifier", .offset = 40, .end = 41 },
            .{ .name = "ptr_type_aligned", .offset = 39, .end = 41 },
            .{ .name = "mul", .offset = 37, .end = 41 },
        },
    },
    .{
        .source = "const x = **u8;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 16 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 12, .end = 14 },
            .{ .name = "ptr_type_aligned", .offset = 11, .end = 14 },
            .{ .name = "ptr_type_aligned", .offset = 10, .end = 14 },
        },
    },
    .{
        .source = "const a = 1;\nconst b = 2;\nconst x = a.**b;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 43 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 11 },
            .{ .name = "number_literal", .offset = 10, .end = 11 },
            .{ .name = "simple_var_decl", .offset = 13, .end = 24 },
            .{ .name = "number_literal", .offset = 23, .end = 24 },
            .{ .name = "simple_var_decl", .offset = 26, .end = 41 },
            .{ .name = "identifier", .offset = 36, .end = 37 },
            .{ .name = "deref", .offset = 36, .end = 39 },
            .{ .name = "identifier", .offset = 40, .end = 41 },
            .{ .name = "mul", .offset = 36, .end = 41 },
        },
    },
    .{
        .source = "const a: ?u8 = 1;\nconst x = a. ?;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 34 },
            .{ .name = "identifier", .offset = 10, .end = 12 },
            .{ .name = "optional_type", .offset = 9, .end = 12 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 16 },
            .{ .name = "number_literal", .offset = 15, .end = 16 },
            .{ .name = "simple_var_decl", .offset = 18, .end = 32 },
            .{ .name = "identifier", .offset = 28, .end = 29 },
            .{ .name = "unwrap_optional", .offset = 28, .end = 32 },
        },
    },
    .{
        .source = "const x = anyframe - 1;\nconst y = anyframe-1;\nconst T = anyframe->u8;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 70 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 22 },
            .{ .name = "anyframe_literal", .offset = 10, .end = 18 },
            .{ .name = "number_literal", .offset = 21, .end = 22 },
            .{ .name = "sub", .offset = 10, .end = 22 },
            .{ .name = "simple_var_decl", .offset = 24, .end = 44 },
            .{ .name = "anyframe_literal", .offset = 34, .end = 42 },
            .{ .name = "number_literal", .offset = 43, .end = 44 },
            .{ .name = "sub", .offset = 34, .end = 44 },
            .{ .name = "simple_var_decl", .offset = 46, .end = 68 },
            .{ .name = "identifier", .offset = 66, .end = 68 },
            .{ .name = "anyframe_type", .offset = 56, .end = 68 },
        },
    },
    .{
        .source = "const a = 1;\nconst x = switch (a) { anyframe => 2, else => 3 };\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 64 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 11 },
            .{ .name = "number_literal", .offset = 10, .end = 11 },
            .{ .name = "simple_var_decl", .offset = 13, .end = 62 },
            .{ .name = "identifier", .offset = 31, .end = 32 },
            .{ .name = "anyframe_literal", .offset = 36, .end = 44 },
            .{ .name = "number_literal", .offset = 48, .end = 49 },
            .{ .name = "switch_case_one", .offset = 36, .end = 49 },
            .{ .name = "number_literal", .offset = 59, .end = 60 },
            .{ .name = "switch_case_one", .offset = 51, .end = 60 },
            .{ .name = "switch", .offset = 23, .end = 62 },
        },
    },
    .{
        .source = "fn f() void {\n    errdefer g();\n}\nfn g() void {}\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 49 },
            .{ .name = "fn_proto_simple", .offset = 0, .end = 11 },
            .{ .name = "identifier", .offset = 7, .end = 11 },
            .{ .name = "fn_decl", .offset = 0, .end = 33 },
            .{ .name = "identifier", .offset = 27, .end = 28 },
            .{ .name = "call_one", .offset = 27, .end = 30 },
            .{ .name = "errdefer", .offset = 18, .end = 30 },
            .{ .name = "block_two_semicolon", .offset = 12, .end = 33 },
            .{ .name = "fn_proto_simple", .offset = 34, .end = 45 },
            .{ .name = "identifier", .offset = 41, .end = 45 },
            .{ .name = "fn_decl", .offset = 34, .end = 48 },
            .{ .name = "block_two", .offset = 46, .end = 48 },
        },
    },
};

const type_body_cases = [_]TreeCase{
    .{
        .source = "const c = true;\nconst same = *if (c) u8 else u16 == *u8;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 57 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 55 },
            .{ .name = "identifier", .offset = 34, .end = 35 },
            .{ .name = "identifier", .offset = 37, .end = 39 },
            .{ .name = "identifier", .offset = 45, .end = 48 },
            .{ .name = "if", .offset = 30, .end = 48 },
            .{ .name = "ptr_type_aligned", .offset = 29, .end = 48 },
            .{ .name = "identifier", .offset = 53, .end = 55 },
            .{ .name = "ptr_type_aligned", .offset = 52, .end = 55 },
            .{ .name = "equal_equal", .offset = 29, .end = 55 },
        },
    },
    .{
        .source = "const a = true;\nconst b = u8;\nconst x = ?if (a) b else b + b;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 62 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 28 },
            .{ .name = "identifier", .offset = 26, .end = 28 },
            .{ .name = "simple_var_decl", .offset = 30, .end = 60 },
            .{ .name = "identifier", .offset = 45, .end = 46 },
            .{ .name = "identifier", .offset = 48, .end = 49 },
            .{ .name = "identifier", .offset = 55, .end = 56 },
            .{ .name = "if", .offset = 41, .end = 56 },
            .{ .name = "optional_type", .offset = 40, .end = 56 },
            .{ .name = "identifier", .offset = 59, .end = 60 },
            .{ .name = "add", .offset = 40, .end = 60 },
        },
    },
    .{
        .source = "const a = true;\nconst b = 1;\nconst c = 2;\nconst x = []while (a) b + c;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 71 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 27 },
            .{ .name = "number_literal", .offset = 26, .end = 27 },
            .{ .name = "simple_var_decl", .offset = 29, .end = 40 },
            .{ .name = "number_literal", .offset = 39, .end = 40 },
            .{ .name = "simple_var_decl", .offset = 42, .end = 69 },
            .{ .name = "identifier", .offset = 61, .end = 62 },
            .{ .name = "identifier", .offset = 64, .end = 65 },
            .{ .name = "while_simple", .offset = 54, .end = 65 },
            .{ .name = "ptr_type_aligned", .offset = 52, .end = 65 },
            .{ .name = "identifier", .offset = 68, .end = 69 },
            .{ .name = "add", .offset = 52, .end = 69 },
        },
    },
    .{
        .source = "const a = [_]u8{1};\nconst c = 2;\nconst x = *blk: for (a) |v| v + c;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 68 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "identifier", .offset = 11, .end = 12 },
            .{ .name = "identifier", .offset = 13, .end = 15 },
            .{ .name = "array_type", .offset = 10, .end = 15 },
            .{ .name = "number_literal", .offset = 16, .end = 17 },
            .{ .name = "array_init_one", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 31 },
            .{ .name = "number_literal", .offset = 30, .end = 31 },
            .{ .name = "simple_var_decl", .offset = 33, .end = 66 },
            .{ .name = "identifier", .offset = 54, .end = 55 },
            .{ .name = "identifier", .offset = 61, .end = 62 },
            .{ .name = "for_simple", .offset = 44, .end = 62 },
            .{ .name = "ptr_type_aligned", .offset = 43, .end = 62 },
            .{ .name = "identifier", .offset = 65, .end = 66 },
            .{ .name = "add", .offset = 43, .end = 66 },
        },
    },
    .{
        .source = "const a = true;\nconst b = u8;\nconst x = ?while (a) b else b == b;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 66 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 28 },
            .{ .name = "identifier", .offset = 26, .end = 28 },
            .{ .name = "simple_var_decl", .offset = 30, .end = 64 },
            .{ .name = "identifier", .offset = 48, .end = 49 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "identifier", .offset = 58, .end = 59 },
            .{ .name = "while", .offset = 41, .end = 59 },
            .{ .name = "optional_type", .offset = 40, .end = 59 },
            .{ .name = "identifier", .offset = 63, .end = 64 },
            .{ .name = "equal_equal", .offset = 40, .end = 64 },
        },
    },
    .{
        .source = "const a = true;\nconst b = u8;\nconst c = u8;\nconst x = ?if (a) b else c{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 74 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 14 },
            .{ .name = "identifier", .offset = 10, .end = 14 },
            .{ .name = "simple_var_decl", .offset = 16, .end = 28 },
            .{ .name = "identifier", .offset = 26, .end = 28 },
            .{ .name = "simple_var_decl", .offset = 30, .end = 42 },
            .{ .name = "identifier", .offset = 40, .end = 42 },
            .{ .name = "simple_var_decl", .offset = 44, .end = 72 },
            .{ .name = "identifier", .offset = 59, .end = 60 },
            .{ .name = "identifier", .offset = 62, .end = 63 },
            .{ .name = "identifier", .offset = 69, .end = 70 },
            .{ .name = "if", .offset = 55, .end = 70 },
            .{ .name = "optional_type", .offset = 54, .end = 70 },
            .{ .name = "struct_init_one", .offset = 54, .end = 72 },
        },
    },
};

const union_init_cases = [_]TreeCase{
    .{
        .source = "const E = error{A};\nconst S = struct {};\nconst x = E!S{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 58 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 56 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "identifier", .offset = 53, .end = 54 },
            .{ .name = "error_union", .offset = 51, .end = 54 },
            .{ .name = "struct_init_one", .offset = 51, .end = 56 },
        },
    },
    .{
        .source = "const a = error{A};\nconst b = [1]u8;\nconst x = a!b{1};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 55 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 35 },
            .{ .name = "number_literal", .offset = 31, .end = 32 },
            .{ .name = "identifier", .offset = 33, .end = 35 },
            .{ .name = "array_type", .offset = 30, .end = 35 },
            .{ .name = "simple_var_decl", .offset = 37, .end = 53 },
            .{ .name = "identifier", .offset = 47, .end = 48 },
            .{ .name = "identifier", .offset = 49, .end = 50 },
            .{ .name = "error_union", .offset = 47, .end = 50 },
            .{ .name = "number_literal", .offset = 51, .end = 52 },
            .{ .name = "array_init_one", .offset = 47, .end = 53 },
        },
    },
    .{
        .source = "const a = error{A};\nconst b = struct {};\nconst x = a!?b{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 59 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 57 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "identifier", .offset = 54, .end = 55 },
            .{ .name = "optional_type", .offset = 53, .end = 55 },
            .{ .name = "error_union", .offset = 51, .end = 55 },
            .{ .name = "struct_init_one", .offset = 51, .end = 57 },
        },
    },
    .{
        .source = "const E = error{A};\nconst S = struct {};\nconst y = 1;\nconst x = y + E!S{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 75 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 52 },
            .{ .name = "number_literal", .offset = 51, .end = 52 },
            .{ .name = "simple_var_decl", .offset = 54, .end = 73 },
            .{ .name = "identifier", .offset = 64, .end = 65 },
            .{ .name = "identifier", .offset = 68, .end = 69 },
            .{ .name = "identifier", .offset = 70, .end = 71 },
            .{ .name = "error_union", .offset = 68, .end = 71 },
            .{ .name = "struct_init_one", .offset = 68, .end = 73 },
            .{ .name = "add", .offset = 64, .end = 73 },
        },
    },
    .{
        .source = "const E = error{A};\nconst S = struct {};\nconst x = ?E!S{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 59 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 57 },
            .{ .name = "identifier", .offset = 52, .end = 53 },
            .{ .name = "identifier", .offset = 54, .end = 55 },
            .{ .name = "error_union", .offset = 52, .end = 55 },
            .{ .name = "optional_type", .offset = 51, .end = 55 },
            .{ .name = "struct_init_one", .offset = 51, .end = 57 },
        },
    },
    .{
        .source = "const E = error{A};\nconst S = struct {};\nconst x = E!if (E) S else S{};\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 72 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 70 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "identifier", .offset = 57, .end = 58 },
            .{ .name = "identifier", .offset = 60, .end = 61 },
            .{ .name = "identifier", .offset = 67, .end = 68 },
            .{ .name = "if", .offset = 53, .end = 68 },
            .{ .name = "error_union", .offset = 51, .end = 68 },
            .{ .name = "struct_init_one", .offset = 51, .end = 70 },
        },
    },
    .{
        .source = "const E = error{A};\nconst S = struct {};\nconst x = E!if (E) S else S == S;\n",
        .rows = &.{
            .{ .name = "root", .offset = 0, .end = 75 },
            .{ .name = "simple_var_decl", .offset = 0, .end = 18 },
            .{ .name = "error_set_decl", .offset = 10, .end = 18 },
            .{ .name = "simple_var_decl", .offset = 20, .end = 39 },
            .{ .name = "container_decl_two", .offset = 30, .end = 39 },
            .{ .name = "simple_var_decl", .offset = 41, .end = 73 },
            .{ .name = "identifier", .offset = 51, .end = 52 },
            .{ .name = "identifier", .offset = 57, .end = 58 },
            .{ .name = "identifier", .offset = 60, .end = 61 },
            .{ .name = "identifier", .offset = 67, .end = 68 },
            .{ .name = "if", .offset = 53, .end = 68 },
            .{ .name = "error_union", .offset = 51, .end = 68 },
            .{ .name = "identifier", .offset = 72, .end = 73 },
            .{ .name = "equal_equal", .offset = 51, .end = 73 },
        },
    },
};

fn corpus_fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const found = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);

    assert(root.len > 0);
    assert(found.slice().len <= file_count_max);

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".zig");
}

fn fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const found = try corpus.collect(gpa, fixture_root, source_bytes_max, corpus_selected);

    assert(found.slice().len <= file_count_max);
    if (found.slice().len > 1) assert(Fixture.less_than({}, found.slice()[0], found.slice()[1]));

    return found;
}

fn soup(random: *Random, buffer: *[soup_bytes_max]u8) []const u8 {
    const length = random.below(soup_bytes_max) + 1;

    assert(length > 0);
    assert(length <= buffer.len);

    for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

    return buffer[0..length];
}

const GoldenPath = struct {
    name: []const u8,
    root: []const u8,
};

const RejectionPair = struct {
    expected: ?u32,
    held: ?u32,
};

const RowComparison = struct {
    expected: []const Row,
    held: []const Row,
};

const SourceNamed = struct {
    name: []const u8,
    source: []const u8,
};

const WalkOutput = union(enum) {
    record: *Differing,
    silent,
};

fn gaps_are_blank(named: *const SourceNamed, tokens: []const Token) !void {
    assert(named.source.len <= std.math.maxInt(u32));
    assert(tokens.len < std.math.maxInt(u32));

    const length: u32 = @intCast(named.source.len);
    var gaps = trivia.gaps(Token, length, tokens);
    var end_previous: u32 = 0;
    var gap_count: u32 = 0;

    assert(named.name.len > 0);

    while (gaps.next()) |gap| : (gap_count += 1) {
        assert(gap_count <= tokens.len);

        try require(
            trivia.gap_is_blank(named.source, gap.span),
            "{s} carries a non-blank gap at {d} of {d} bytes",
            .{ named.name, gap.span.offset, gap.span.length },
        );

        try require(
            gap.span.offset >= end_previous,
            "{s} runs its gaps backwards",
            .{named.name},
        );

        try require(gap.token == gap_count, "{s} numbers its gaps out of order", .{named.name});

        end_previous = gap.span.end();
    }

    try require(
        gap_count == tokens.len + 1,
        "{s} owes one gap per token plus a trailing one",
        .{named.name},
    );

    try require(end_previous == length, "{s} leaves bytes past its last gap", .{named.name});
}

fn invariants_hold(machine: *const Machine, name: []const u8) !void {
    const nodes = machine.tree.slice();
    const node_count = machine.tree.count();
    const token_count = machine.tokens.count();

    assert(nodes.len == node_count);
    assert(name.len > 0);

    for (nodes, 0..) |node, position| {
        const index: u32 = @intCast(position);
        const parent_held = node.parent == none or node.parent < index;
        const child_held = node.child_first == none or node.child_first > index;
        const sibling_held = node.sibling_next == none or node.sibling_next < node_count;

        try require(node.token_start <= node.token_end, "{s}: node {d}", .{ name, index });

        try require(
            node.token_end <= token_count,
            "{s}: node {d} runs past the tokens",
            .{ name, index },
        );

        try require(parent_held, "{s}: node {d} names a parent out of preorder", .{ name, index });
        try require(child_held, "{s}: node {d} names a child out of preorder", .{ name, index });

        try require(
            sibling_held,
            "{s}: node {d} names a sibling out of bounds",
            .{ name, index },
        );

        try children_hold(nodes, index, name);
    }
}

fn children_hold(nodes: []const Node, index: u32, name: []const u8) !void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);
    assert(name.len > 0);

    const node = nodes[index];
    const node_count: u32 = @intCast(nodes.len);
    var child = node.child_first;
    var end_previous = node.token_start;

    assert(index < node_count);
    assert(node.token_start <= node.token_end);

    for (0..node_count) |_| {
        if (child == none) break;

        try require(child < node_count, "{s}: node {d} names no node", .{ name, child });

        const held = nodes[child];

        try require(held.parent == index, "{s}: node {d} disowns its parent", .{ name, child });

        try require(
            held.token_start >= end_previous,
            "{s}: node {d} overlaps its sibling",
            .{ name, child },
        );

        try require(
            held.token_end <= node.token_end,
            "{s}: node {d} runs past its parent",
            .{ name, child },
        );

        end_previous = held.token_end;
        child = held.sibling_next;
    }

    try require(child == none, "{s}: node {d} loops over its children", .{ name, index });
}

fn CorpusWorkerType(comptime check: Check) type {
    return struct {
        gpa: std.mem.Allocator,
        machine: *Machine,
        shared: *const CorpusShared,

        const CorpusWorker = @This();
        pub const Item = Fixture;
        pub const Shared = CorpusShared;
        pub const Tally = CorpusTally;
        pub const weight = Fixture.weight;

        pub fn init(worker: *CorpusWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
            assert(shared.carried.fixtures.items.len <= file_count_max);
            assert(shared.golden != null or check == .classify or check == .invariants);

            worker.* = .{ .gpa = gpa, .machine = try Machine.create(gpa), .shared = shared };

            assert(worker.machine.tree.count() == 0);
        }

        pub fn deinit(worker: *CorpusWorker, gpa: std.mem.Allocator) void {
            assert(worker.gpa.vtable == gpa.vtable);
            assert(worker.shared.carried.fixtures.items.len <= file_count_max);

            worker.machine.destroy(gpa);
            worker.* = undefined;
        }

        pub fn visit(worker: *CorpusWorker, fixture: *const Fixture, counted: *Tally) !void {
            const machine = worker.machine;

            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            if (worker.shared.carried.contains(fixture.name)) return;

            if (machine.complete(fixture.source)) {
                try worker.visit_loaded(machine, fixture, counted);

                return;
            }

            const large = try Machine.create_with(worker.gpa, capacity_large);
            defer large.destroy(worker.gpa);

            if (!large.complete(fixture.source)) {
                counted.abstained += 1;

                return;
            }

            try worker.visit_loaded(large, fixture, counted);
        }

        fn visit_loaded(
            worker: *CorpusWorker,
            machine: *Machine,
            fixture: *const Fixture,
            counted: *Tally,
        ) !void {
            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            switch (check) {
                .census => {
                    const root = worker.shared.golden.?;

                    switch (try census_against_corpus(worker.gpa, machine, root, fixture)) {
                        .abstained => counted.abstained += 1,
                        .compared => counted.compared += 1,
                    }
                },
                .classify => try worker.visit_classify(machine, fixture, counted),
                .invariants => {
                    if (try machine.parse(fixture.source) != .complete) {
                        counted.abstained += 1;

                        return;
                    }

                    try invariants_hold(machine, fixture.name);
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "invariants",
                    });
                    counted.compared += 1;
                },
                .walk => {
                    const root = worker.shared.golden.?;

                    switch (try walk_against_corpus(
                        worker.gpa,
                        machine,
                        root,
                        fixture,
                        .silent,
                    )) {
                        .abstained => counted.abstained += 1,
                        .differs => {
                            counted.compared += 1;
                            counted.differing += 1;
                        },
                        .matches => {
                            try tally.agree(&.{
                                .name = fixture.name,
                                .suite = suite,
                                .test_name = "walk",
                            });
                            counted.compared += 1;
                        },
                    }
                },
            }
        }

        fn visit_classify(
            worker: *CorpusWorker,
            machine: *Machine,
            fixture: *const Fixture,
            counted: *Tally,
        ) !void {
            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            try require(machine.run(fixture.source), "{s} overran", .{fixture.name});
            try gaps_are_blank(
                &.{ .name = fixture.name, .source = fixture.source },
                machine.tokens.slice(),
            );

            var expected: ?u32 = null;

            if (worker.shared.golden) |root| {
                var golden: oracle.Golden = undefined;

                if (!try oracle.golden(
                    worker.gpa,
                    &.{
                        .name = fixture.name,
                        .root = root,
                    },
                    &golden,
                )) {
                    counted.abstained += 1;

                    return;
                }

                defer golden.deinit(worker.gpa);

                expected = golden.invalid;
            }

            try require(
                std.meta.eql(machine.invalid(), expected),
                "{s} classifies its first ErrorToken at a different place " ++
                    "than the Zig tokenizer finds its first invalid token",
                .{fixture.name},
            );

            try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "classify" });
            counted.compared += 1;
        }
    };
}

fn corpus_checked(
    comptime check: Check,
    gpa: std.mem.Allocator,
    shared: *const CorpusShared,
    found: []const Fixture,
) !CorpusTally {
    if (shared.golden) |held| assert(held.len <= std.math.maxInt(u32));

    var counted: CorpusTally = .{ .abstained = 0, .compared = 0, .differing = 0 };

    assert(found.len > 0);
    assert(found.len <= file_count_max);

    try stripe.run(CorpusWorkerType(check), gpa, shared, found, &counted);

    assert(counted.differing <= counted.compared);
    assert(counted.abstained + counted.compared <= found.len);

    return counted;
}

fn walk_reported(
    gpa: std.mem.Allocator,
    carried: *const oracle.Residue,
    root: []const u8,
    found: []const Fixture,
    counted: *const CorpusTally,
) !void {
    assert(root.len > 0);
    assert(counted.differing <= counted.compared);
    assert(found.len <= std.math.maxInt(u32));

    if (counted.differing == 0) return;

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var differing: Differing = .{ .count = 0, .shown_end = 0, .text = .empty };
    defer differing.text.deinit(gpa);

    for (found) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        if (machine.complete(fixture.source)) {
            _ = try walk_against_corpus(
                gpa,
                machine,
                root,
                fixture,
                .{ .record = &differing },
            );

            continue;
        }

        const large = try Machine.create_with(gpa, capacity_large);
        defer large.destroy(gpa);

        if (!large.complete(fixture.source)) continue;

        _ = try walk_against_corpus(gpa, large, root, fixture, .{ .record = &differing });
    }

    assert(differing.count == counted.differing);

    try differing_fail(&differing, counted.compared);
}

fn diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !bool {
    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return true;
    defer golden.deinit(gpa);

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (golden.broken) return true;
    if (!machine.run(fixture.source)) return true;
    if (!std.meta.eql(machine.invalid(), golden.invalid)) return true;

    _ = try machine.parse(fixture.source);

    if (!std.meta.eql(machine.rejected(), golden.rejected)) return true;
    if (golden.rejected != null) return false;

    const matches = try machine.walk_matches(gpa, fixture.source, golden.ast.items);
    return !matches;
}

fn census_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !Outcome {
    assert(root.len <= std.math.maxInt(u32));

    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    if (golden.broken) return .abstained;
    if (try machine.parse(fixture.source) != .complete) return .abstained;

    try require(
        std.meta.eql(machine.rejected(), golden.rejected),
        "{s} is rejected at a different place than std.zig.Ast rejects it",
        .{fixture.name},
    );

    if (golden.rejected == null) try census_matches(machine, golden.ast.items, fixture.name);

    try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "census" });

    return .compared;
}

fn walk_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    output: WalkOutput,
) !Walked {
    switch (output) {
        .record => |held| assert(held.text.items.len <= held.text.capacity),
        .silent => {},
    }

    assert(root.len <= std.math.maxInt(u32));

    var golden: oracle.Golden = undefined;
    if (!try oracle.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    if (golden.broken) return .abstained;
    if (try machine.parse(fixture.source) != .complete) return .abstained;

    if (!std.meta.eql(machine.rejected(), golden.rejected)) {
        switch (output) {
            .record => |held| {
                try rejection(gpa, &held.text, fixture.name, .{
                    .expected = golden.rejected,
                    .held = machine.rejected(),
                });
                held.noted();
            },
            .silent => {},
        }

        return .differs;
    }

    if (golden.rejected != null) return .matches;
    if (try machine.walk_matches(gpa, fixture.source, golden.ast.items)) return .matches;

    switch (output) {
        .record => |held| {
            try report(gpa, &held.text, fixture.name, &.{
                .expected = machine.expected.items,
                .held = machine.held.items,
            });
            held.noted();
        },
        .silent => {},
    }

    return .differs;
}

fn census_matches(machine: *const Machine, rows: []const Row, name: []const u8) !void {
    assert(rows.len <= std.math.maxInt(u32));

    const held = machine.census();
    const expected = census_of(rows);

    assert(name.len > 0);
    assert(held.len == expected.len);

    try require(
        std.meta.eql(held, expected),
        "{s} counts its statements differently: {any} against {any}",
        .{ name, held, expected },
    );
}

fn differing_fail(differing: *const Differing, compared: u32) !void {
    assert(differing.count <= compared);
    assert(differing.shown_end <= differing.text.items.len);

    if (differing.count == 0) return;

    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get("SCYLLA_REPORT", &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{
            .sub_path = path,
            .data = differing.text.items,
        });
    }

    std.debug.print("{d} of {d} corpus files differ\n{s}", .{
        differing.count,
        compared,
        differing.text.items[0..differing.shown_end],
    });

    return error.TestUnexpectedResult;
}

fn golden_held(
    gpa: std.mem.Allocator,
    location: *const GoldenPath,
    golden: *oracle.Golden,
) !void {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    const found = try oracle.golden(
        gpa,
        &.{
            .name = location.name,
            .root = location.root,
        },
        golden,
    );

    try require(found, "{s} has no golden", .{location.name});
}

fn wanted(
    gpa: std.mem.Allocator,
    length: u32,
    rows: []const Row,
    found: *std.ArrayList(Row),
) !void {
    assert(length < none);
    assert(rows.len <= std.math.maxInt(u32));

    found.clearRetainingCapacity();

    for (rows) |row| {
        const name = family_of(row.name);

        if (std.mem.eql(u8, name, "root")) {
            try found.append(gpa, .{ .name = name, .offset = 0, .end = length });

            continue;
        }

        if (row.offset >= row.end) continue;

        try found.append(gpa, .{ .name = name, .offset = row.offset, .end = row.end });
    }

    Row.sort_slice(found.items);

    assert(found.items.len <= rows.len);
    if (found.items.len > 0) assert(found.items[0].offset <= found.items[0].end);
}

fn family_of(name: []const u8) []const u8 {
    assert(name.len > 0);

    const held = families.get(name) orelse name;

    assert(held.len <= name.len);
    assert(std.mem.find(u8, name, held) != null);

    return held;
}

fn census_of(rows: []const Row) Census {
    assert(rows.len <= std.math.maxInt(u32));

    var found: Census = @splat(0);
    var counted: u32 = 0;

    for (rows) |row| {
        const index = statement_index(family_of(row.name)) orelse continue;

        found[index] += 1;
        counted += 1;
    }

    assert(counted <= rows.len);
    assert(std.mem.findScalar(u32, &found, counted + 1) == null);

    return found;
}

fn statement_index(name: []const u8) ?usize {
    assert(statements.len > 0);
    assert(statements[0].len > 0);
    assert(name.len > 0);

    for (statements, 0..) |statement, index| {
        if (std.mem.eql(u8, statement, name)) return index;
    }

    return null;
}

fn rows_equal(comparison: *const RowComparison) bool {
    if (comparison.held.len != comparison.expected.len) return false;

    for (comparison.held, comparison.expected) |left, right| {
        if (Row.order(.{ .left = &left, .right = &right }) != .eq) return false;
    }

    return true;
}

fn rejection(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    pair: RejectionPair,
) !void {
    const lines_before = lines.items.len;

    assert(name.len > 0);
    assert(!std.meta.eql(pair.held, pair.expected));

    try lines.print(gpa, "{s}: scylla rejects at {?d} and std.zig.Ast at {?d}\n", .{
        name,
        pair.held,
        pair.expected,
    });

    assert(lines.items.len > lines_before);
}

fn report(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    comparison: *const RowComparison,
) !void {
    const held = comparison.held;
    const expected = comparison.expected;
    var shown: u32 = 0;
    var mine: usize = 0;
    var theirs: usize = 0;

    assert(name.len > 0);
    assert(!rows_equal(comparison));

    try lines.print(gpa, "{s}: the walks differ\n", .{name});

    for (0..held.len + expected.len) |_| {
        const drained = mine >= held.len and theirs >= expected.len;

        if (shown >= report_lines_max) break;
        if (drained) break;

        const extra = theirs >= expected.len or
            (mine < held.len and Row.order(.{
                .left = &held[mine],
                .right = &expected[theirs],
            }) == .lt);

        if (extra) {
            try report_row(gpa, lines, "extra  ", held[mine]);
            mine += 1;
            shown += 1;

            continue;
        }

        const missing = mine >= held.len or Row.order(.{
            .left = &expected[theirs],
            .right = &held[mine],
        }) == .lt;

        if (missing) {
            try report_row(gpa, lines, "missing", expected[theirs]);
            theirs += 1;
            shown += 1;

            continue;
        }

        mine += 1;
        theirs += 1;
    }
}

fn report_row(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    label: []const u8,
    row: Row,
) !void {
    assert(row.offset <= row.end);

    const lines_before = lines.items.len;

    assert(label.len == "missing".len);

    try lines.print(gpa, "  {s} {s} {d} {d}\n", .{ label, row.name, row.offset, row.end });

    assert(lines.items.len > lines_before);
}

fn names_contain(names: []const []const u8, name: []const u8) bool {
    assert(name.len > 0);
    assert(names.len <= file_count_max);

    for (names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn nested_source(
    gpa: std.mem.Allocator,
    source: *std.ArrayList(u8),
    nesting: *const Nesting,
    count: u32,
) !void {
    assert(nesting.open.len > 0);
    assert(nesting.leaf.len > 0);
    assert(count <= frame_depth_max * 2);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "const x = ");

    for (0..count) |_| try source.appendSlice(gpa, nesting.open);

    try source.appendSlice(gpa, nesting.leaf);

    for (0..count) |_| try source.appendSlice(gpa, nesting.close);

    try source.appendSlice(gpa, ";\n");
}

fn kind_count_of(machine: *const Machine, kind: Kind) u32 {
    var count: u32 = 0;

    for (machine.tree.slice()) |node| {
        count += @intFromBool(node.kind == kind);
    }

    assert(count <= machine.tree.count());

    return count;
}

fn trees_match(gpa: std.mem.Allocator, machine: *Machine, cases: []const TreeCase) !void {
    assert(cases.len > 0);

    for (cases) |case| {
        const parsed = try machine.parse(case.source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());

        const matched = try machine.walk_matches(gpa, case.source, case.rows);

        try require(matched, "the tree of {s} matches std.zig.Ast", .{case.source});
    }
}

const InvalidByteExpected = struct {
    err: std.zig.Ast.Error,
    span: Span,
};

fn invalid_byte_expected(ast: *const std.zig.Ast, err: std.zig.Ast.Error) ?InvalidByteExpected {
    assert(ast.errors.len > 0);
    assert(ast.source.len <= std.math.maxInt(u32));
    assert(err.token < ast.tokens.len);

    const token = err.token + @intFromBool(err.token_is_prev);
    const tags = ast.tokens.items(.tag);

    if (tags[token] != .invalid) return null;

    const start = ast.tokenStart(token);
    const slice = ast.tokenSlice(token);
    const first = ast.source[start];
    const literal = first == '"' or first == '\'' or first == '/' or
        std.mem.startsWith(u8, ast.source[start..], "\\\\");

    if (!literal) return null;

    var index: u32 = start;
    const end: u32 = start + @as(u32, @intCast(slice.len));

    while (index < end) : (index += 1) {
        switch (ast.source[index]) {
            0x00...0x09, 0x0b...0x1f, 0x7f => break,
            else => {},
        }
    }

    assert(index >= start);
    assert(index <= end);

    return .{
        .err = .{
            .extra = .{ .offset = index - start },
            .tag = .invalid_byte,
            .token = token,
        },
        .span = .between(.{ .start = index, .stop = end }),
    };
}

fn zig_message_matches(
    ast: *const std.zig.Ast,
    err: std.zig.Ast.Error,
    diagnostic: Diagnostic,
    index: u64,
) !void {
    assert(err.token < ast.tokens.len);
    assert(diagnostic.detail != 0);
    assert(diagnostic.span.end() <= ast.source.len);

    var expected_buffer: [256]u8 = undefined;
    var expected_out: std.Io.Writer = .fixed(&expected_buffer);
    var actual_buffer: [256]u8 = undefined;
    var actual_out: std.Io.Writer = .fixed(&actual_buffer);

    try ast.renderError(err, &expected_out);
    try parse_error.write(diagnostic, ast.source, &actual_out);

    const expected = expected_out.buffered();
    const actual = actual_out.buffered();

    try require(
        std.mem.eql(u8, expected, actual),
        "message mismatch at index {d}: got `{s}`, expected `{s}` for:\n{s}",
        .{ index, actual, expected, ast.source },
    );
}

fn zig_error_matches(
    ast: *const std.zig.Ast,
    mode: std.zig.Ast.Mode,
    err: std.zig.Ast.Error,
    diagnostic: Diagnostic,
    index: u64,
) !void {
    assert(ast.errors.len > 0);
    assert(err.token < ast.tokens.len);
    assert(diagnostic.span.end() <= ast.source.len);

    if (index == 0) {
        if (mode == .zig) {
            if (invalid_byte_expected(ast, err)) |expected| {
                try require(
                    !diagnostic.is_note and
                        diagnostic.kind == .invalid_byte and
                        diagnostic.span.offset == expected.span.offset and
                        diagnostic.span.length == expected.span.length,
                    "invalid byte mismatch: got {d}+{d}, expected {d}+{d} for:\n{s}",
                    .{
                        diagnostic.span.offset,
                        diagnostic.span.length,
                        expected.span.offset,
                        expected.span.length,
                        ast.source,
                    },
                );
                try zig_message_matches(ast, expected.err, diagnostic, index);

                return;
            }
        }
    }

    const expected_offset = ast.tokenStart(err.token) + ast.errorOffset(err);
    const expected_length: u32 = if (err.token_is_prev)
        0
    else
        @intCast(ast.tokenSlice(err.token).len);

    try require(
        diagnostic.kind != .invalid_byte and
            diagnostic.is_note == err.is_note and
            diagnostic.span.offset == expected_offset and
            diagnostic.span.length == expected_length,
        "mismatch at index {d}: got {d}+{d} ({s}, note={}), expected {d}+{d} (note={}) for:\n{s}",
        .{
            index,
            diagnostic.span.offset,
            diagnostic.span.length,
            @tagName(diagnostic.kind),
            diagnostic.is_note,
            expected_offset,
            expected_length,
            err.is_note,
            ast.source,
        },
    );
    try zig_message_matches(ast, err, diagnostic, index);
}

fn zig_parse_matches(
    gpa: std.mem.Allocator,
    machine: *Machine,
    mode: std.zig.Ast.Mode,
    source: [:0]const u8,
) !void {
    assert(source.len <= std.math.maxInt(u32));

    var ast = try std.zig.Ast.parse(gpa, source, .{ .mode = mode, .recover = true });
    defer ast.deinit(gpa);

    const parsed = switch (mode) {
        .zig => try machine.parse(source),
        .zon => try machine.parse_zon(source),
    };

    try std.testing.expectEqual(Structure.complete, parsed);

    const diagnostics = machine.tree.diagnostic_slice();

    for (ast.errors, 0..) |err, index| {
        try require(
            index < diagnostics.len,
            "missing diagnostic {d} for:\n{s}",
            .{ index, source },
        );
        try zig_error_matches(&ast, mode, err, diagnostics[index], index);
    }

    try require(
        ast.errors.len == diagnostics.len,
        "extra diagnostics: got {d}, expected {d} for:\n{s}",
        .{ diagnostics.len, ast.errors.len, source },
    );
}

fn mutations_match(
    gpa: std.mem.Allocator,
    machine: *Machine,
    mode: std.zig.Ast.Mode,
    template: []const u8,
) !void {
    assert(template.len > 0);
    assert(template.len <= std.math.maxInt(u32));

    var base: Tokens = try .init(gpa, token_count_max);
    defer base.deinit(gpa);

    try lex(template, &base);

    const tokens = base.slice();
    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);

    for (tokens) |token| {
        buffer.clearRetainingCapacity();
        try buffer.appendSlice(gpa, template[0..token.offset]);
        try buffer.appendSlice(gpa, template[token.end()..]);

        const mutated = try buffer.toOwnedSliceSentinel(gpa, 0);
        defer gpa.free(mutated);

        try zig_parse_matches(gpa, machine, mode, mutated);
    }

    const insertions = [_][]const u8{
        ";",
        ",",
        "}",
        ")",
        "{",
        "(",
        "=",
        ":",
        "+",
        "const ",
        "/// d\n",
        "\x01",
        "\"a\x01\"",
    };

    for (tokens, 0..) |token, index| {
        if (index % 3 != 0) continue;

        for (insertions) |insert| {
            buffer.clearRetainingCapacity();
            try buffer.appendSlice(gpa, template[0..token.offset]);
            try buffer.appendSlice(gpa, insert);
            try buffer.appendSlice(gpa, template[token.offset..]);

            const mutated = try buffer.toOwnedSliceSentinel(gpa, 0);
            defer gpa.free(mutated);

            try zig_parse_matches(gpa, machine, mode, mutated);
        }
    }
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

test "classify is total over the fixtures" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

        const errors = std.mem.countScalar(Kind, machine.raw.const_slice(), .error_token);

        try require(errors == 0, "{s} classifies to an ErrorToken", .{fixture.name});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
    }
}

test "the gaps over the fixtures hold only blank bytes" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        _ = machine.run(fixture.source);

        try gaps_are_blank(
            &.{ .name = fixture.name, .source = fixture.source },
            machine.tokens.slice(),
        );
    }
}

test "classify is total on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x2545_F491_4F6C_DD1D);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        try require(machine.run(source), "round {d} overran", .{round});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
        try gaps_are_blank(&.{ .name = "byte soup", .source = source }, machine.tokens.slice());
    }
}

test "the parser holds its invariants on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x9E37_79B9_7F4A_7C15);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        _ = try machine.parse(source);

        try invariants_hold(machine, "byte soup");

        const first = try gpa.dupe(Node, machine.tree.slice());
        defer gpa.free(first);

        _ = try machine.parse(source);
        errdefer std.debug.print("round {d} parses differently the second time\n", .{round});

        try std.testing.expectEqualSlices(Node, first, machine.tree.slice());
    }
}

test "classify runs the corpus without an unclaimed byte" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_zig);
    defer carried.deinit(gpa);

    const goldens = corpus.named(.golden);
    const counted = try corpus_checked(
        .classify,
        gpa,
        &.{ .carried = &carried, .golden = goldens },
        found.slice(),
    );

    try require(
        counted.compared >= floor.corpus_classify_zig,
        "the corpus lost its Zig files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_zig },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_zig);
    defer carried.deinit(gpa);

    _ = try corpus_checked(
        .invariants,
        gpa,
        &.{ .carried = &carried, .golden = null },
        found.slice(),
    );
}

test "the statement census matches the goldens" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        var golden: oracle.Golden = undefined;

        try golden_held(gpa, &.{ .name = fixture.name, .root = golden_root }, &golden);
        defer golden.deinit(gpa);

        try require(!golden.broken, "{s} does not parse", .{fixture.name});

        const outcome = try machine.parse(fixture.source);

        try require(outcome == .complete, "{s}", .{fixture.name});
        try census_matches(machine, golden.ast.items, fixture.name);

        compared += 1;
    }

    try require(compared == found.slice().len, "a fixture went uncompared", .{});
}

test "the normalized walk matches the goldens" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var lines: std.ArrayList(u8) = .empty;
    defer lines.deinit(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        var golden: oracle.Golden = undefined;

        try golden_held(gpa, &.{ .name = fixture.name, .root = golden_root }, &golden);
        defer golden.deinit(gpa);

        _ = try machine.parse(fixture.source);

        if (!try machine.walk_matches(gpa, fixture.source, golden.ast.items)) {
            try report(gpa, &lines, fixture.name, &.{
                .expected = machine.expected.items,
                .held = machine.held.items,
            });
            std.debug.print("{s}", .{lines.items});

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try require(
        compared >= floor.fixture_walk_zig,
        "the Zig fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_zig },
    );
}

test "the statement census matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &not_zig);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(
        .census,
        gpa,
        &.{ .carried = &carried, .golden = held },
        found.slice(),
    );

    try require(
        counted.compared >= floor.corpus_census_zig,
        "the corpus lost its Zig files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_zig },
    );
}

test "the normalized walk matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(
        .walk,
        gpa,
        &.{ .carried = &carried, .golden = held },
        found.slice(),
    );
    const named: u32 = counted.compared + @as(u32, @intCast(carried.fixtures.items.len));

    try require(
        named >= floor.corpus_walk_zig,
        "the corpus lost its Zig files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_zig },
    );

    try walk_reported(gpa, &carried, held, found.slice(), &counted);
}

test "every residue row names a file that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var named: std.ArrayList([]const u8) = .empty;
    defer named.deinit(gpa);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    for (found.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;

        try named.append(gpa, fixture.name);

        try require(
            try diverges(gpa, machine, golden_root, fixture),
            "{s} matches its golden and needs no residue row",
            .{fixture.name},
        );
    }

    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found_corpus = try corpus_fixtures(gpa);
    defer found_corpus.deinit(gpa);

    for (found_corpus.slice()) |*fixture| {
        if (!carried.contains(fixture.name)) continue;

        const active = if (machine.complete(fixture.source))
            machine
        else blk: {
            const large = try Machine.create_with(gpa, capacity_large);

            if (!large.complete(fixture.source)) {
                large.destroy(gpa);

                continue;
            }

            break :blk large;
        };

        defer if (active != machine) active.destroy(gpa);

        try named.append(gpa, fixture.name);

        try require(
            try diverges(gpa, active, held, fixture),
            "{s} matches its corpus golden and needs no residue row",
            .{fixture.name},
        );
    }

    for (carried.fixtures.items) |name| {
        try require(
            names_contain(named.items, name),
            "the residue names `{s}` and neither the fixtures nor the corpus carry it",
            .{name},
        );
    }
}

test "an else if chain costs no nesting however long it runs" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "fn f(x: u32) u32 {\n    if (x == 0) {\n        return 0;\n    }");

    for (1..link_count) |link| {
        try source.print(gpa, " else if (x == {d}) {{\n        return {d};\n    }}", .{
            link,
            link,
        });
    }

    try source.appendSlice(gpa, " else {\n        return 1;\n    }\n}\n");

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source.items);

    try std.testing.expectEqual(Structure.complete, parsed);

    var links: std.ArrayList(Span) = .empty;
    defer links.deinit(gpa);

    for (machine.tree.slice()) |node| {
        if (node.kind != .@"if") continue;

        try links.append(gpa, node.span(Token, machine.tokens.slice()));
    }

    try std.testing.expectEqual(@as(usize, link_count), links.items.len);

    for (links.items[0 .. links.items.len - 1], links.items[1..]) |outer, inner| {
        const nested = outer.offset < inner.offset and outer.end() == inner.end();

        try require(nested, "each link's `if` nests inside the one before it", .{});
    }
}

test "a syntax error names the kind it expected and the kind it found" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("test \"t\" x;\n");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.brace_open, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.identifier, held.found_kind(Kind).?);

    const ended_source = "test \"t\"";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.offset);
    try std.testing.expectEqual(0, ended.span.length);

    try std.testing.expectEqual(Kind.brace_open, ended.expected_kind(Kind).?);
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

test "an asm output names its variable where an input reads an expression" {
    const gpa = std.testing.allocator;

    const source = "fn f(leaf: u32) u32 {\n" ++
        "    var held: u32 = undefined;\n" ++
        "    asm volatile (\"cpuid\"\n" ++
        "        : [_] \"={eax}\" (held),\n" ++
        "        : [_] \"{eax}\" (leaf),\n" ++
        "    );\n" ++
        "    return held + asm (\"\"\n" ++
        "        : [ret] \"=r\" (-> u32),\n" ++
        "    );\n" ++
        "}\n";

    const operand = std.mem.find(u8, source, "(held)").? + 1;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);

    var inputs: u32 = 0;
    var named: u32 = 0;
    var outputs: u32 = 0;

    for (machine.tree.slice()) |node| {
        const span = node.span(Token, machine.tokens.slice());

        switch (node.kind) {
            .asm_input => inputs += 1,
            .asm_output => outputs += 1,
            .identifier_node => named += @intFromBool(span.offset == operand),
            else => {},
        }
    }

    try std.testing.expectEqual(1, inputs);
    try std.testing.expectEqual(0, named);
    try std.testing.expectEqual(2, outputs);
}

test "the parser accepts what std.zig.Ast accepts" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "const A = *align(@sizeOf(T):0:@sizeOf(T)) const To;\n",
        "comptime {\n    comptime w, var y = .{ 3, 4 };\n}\n",
        "fn f() void {\n    fn add(x: i32, y: i32) i32{ x + y };\n}\n",
        "const T = [while (true) : (x, y = z) {}]u8;\n",
        "const a = blk: {\n    break :blk T;\n}{ .a = false };\n",
        "fn f() u8 {\n    return + 1;\n}\n",
        "fn f() void {\n    if (c) a, b = .{ 1, 2 };\n}\n",
        "fn f() void {\n    comptime for (&table, 1..) |*ptr, i| {\n        ptr.* = i;\n" ++
            "    };\n}\n",
    };

    for (sources) |source| {
        _ = try machine.parse(source);

        try std.testing.expectEqual(null, machine.rejected());
    }
}

test "a statement that ends on a block takes no suffix from the next one" {
    const gpa = std.testing.allocator;

    const source = "fn f() void {\n    if (c) {}\n    .log.err();\n    switch (x) {}\n" ++
        "    (y).* = 1;\n}\n";

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try std.testing.expectEqual(null, machine.rejected());

    var ends: [2]u32 = .{ 0, 0 };

    for (machine.tree.slice()) |node| {
        const span = node.span(Token, machine.tokens.slice());

        switch (node.kind) {
            .@"if" => ends[0] = span.end(),
            .@"switch" => ends[1] = span.end(),
            else => {},
        }
    }

    try std.testing.expectEqual(27, ends[0]);
    try std.testing.expectEqual(61, ends[1]);
}

test "a type expression takes a binary operator only as an error union" {
    const gpa = std.testing.allocator;

    const source = "const F = fn () E.W*iteError!void;\n" ++
        "const S = packed struct(B{}) {};\n" ++
        "const U = enum(u8 + 1) {};\n";

    const function = std.mem.find(u8, source, "fn").?;
    const star = std.mem.find(u8, source, "*").?;
    const semicolon = std.mem.find(u8, source, ";").?;
    const init = std.mem.find(u8, source, "B{}").?;
    const sum = std.mem.find(u8, source, "u8 + 1").?;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try std.testing.expectEqual(null, machine.rejected());

    var found: [4]bool = .{ false, false, false, false };

    for (machine.tree.slice()) |node| {
        const span = node.span(Token, machine.tokens.slice());

        switch (node.kind) {
            .fn_proto => found[0] = span.offset == function and span.end() == star,
            .mul => found[1] = span.offset == function and span.end() == semicolon,
            .struct_init => found[2] = span.offset == init and span.end() == init + 3,
            .add => found[3] = span.offset == sum and span.end() == sum + 6,
            else => {},
        }
    }

    try std.testing.expectEqual([4]bool{ true, true, true, true }, found);
}

test "the tree splits and joins tokens where std.zig.Ast does" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try trees_match(gpa, machine, &split_cases);
}

test "a block body in expression position takes the operator after it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try trees_match(gpa, machine, &block_cases);
}

test "a branch after a prefix type operator takes a type body" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try trees_match(gpa, machine, &type_body_cases);
}

test "an init list after an error union applies to the whole union" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try trees_match(gpa, machine, &union_init_cases);
}

test "a statement destructures wherever zig finds a comma after its first expression" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try trees_match(gpa, machine, &destructure_cases);
}

test "recovery reports where zig reports and never on a closer that matches its opener" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (recovery_cases) |case| {
        const parsed = try machine.parse(case.source);

        try std.testing.expectEqual(Structure.complete, parsed);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(case.offsets.len, diagnostics.len);

        for (case.offsets, diagnostics) |offset, diagnostic| {
            try std.testing.expectEqual(offset, diagnostic.span.offset);
        }
    }
}

test "a failure blamed on the end of a line names the token that follows it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source = "test {\n    defer {}\n    ({})\n    var a: u8 = 1;\n}\n";
    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);

    const diagnostics = machine.tree.diagnostic_slice();

    try std.testing.expectEqual(1, diagnostics.len);
    try std.testing.expectEqual(28, diagnostics[0].span.offset);
    try std.testing.expectEqual(0, diagnostics[0].span.length);
    try std.testing.expectEqual(.semicolon, diagnostics[0].expected_kind(Kind).?);
    try std.testing.expectEqual(.var_keyword, diagnostics[0].found_kind(Kind).?);
}

test "a nesting as deep as the published limit parses and one deeper fails on depth alone" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const nestings = [_]Nesting{
        .{ .close = ")", .kind = .grouped_expression, .leaf = "a", .open = "(" },
        .{ .close = "", .kind = .negation, .leaf = "a", .open = "-" },
        .{ .close = "", .kind = .address_of, .leaf = "a", .open = "&" },
        .{ .close = "", .kind = .optional_type, .leaf = "u8", .open = "?" },
        .{ .close = "", .kind = .ptr_type, .leaf = "u8", .open = "*" },
    };

    const path_outside_nesting: u32 = 3;
    const nesting_max = frame_depth_max - path_outside_nesting;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (&nestings) |*nesting| {
        try nested_source(gpa, &source, nesting, nesting_max);

        const within = try machine.parse(source.items);

        try std.testing.expectEqual(Structure.complete, within);
        try std.testing.expectEqual(null, machine.rejected());
        try std.testing.expectEqual(nesting_max, kind_count_of(machine, nesting.kind));

        try nested_source(gpa, &source, nesting, nesting_max + 1);

        const deeper = try machine.parse(source.items);

        try std.testing.expectEqual(Structure.too_deep, deeper);
        try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);
    }
}

test "the checker reports running out of room as too deep, never as valid" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const input_counts = [_]u32{ 256, 257 };
    const rejected = [_]?u32{ 2242, 2251 };
    const structures = [_]Structure{ .complete, .complete };

    for (input_counts, rejected, structures) |input_count, offset, structure| {
        source.clearRetainingCapacity();

        try source.appendSlice(gpa, "const a = [_]u8{1};\ntest {\n    for (a");

        for (1..input_count) |_| try source.appendSlice(gpa, ", a");

        try source.appendSlice(gpa, ") |v0");

        for (1..input_count) |index| try source.print(gpa, ", v{d}", .{index});

        try source.appendSlice(gpa, "| {}\n}\nconst = 1;\n");

        const parsed = try machine.parse(source.items);

        try std.testing.expectEqual(structure, parsed);
        try std.testing.expectEqual(offset, machine.rejected());
    }

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, "const a = true;\nconst x = ");

    for (0..510) |_| try source.appendSlice(gpa, "if (a) 1 else ");

    try source.appendSlice(gpa, "1;\nconst = 1;\n");

    const parsed = try machine.parse(source.items);

    try std.testing.expectEqual(Structure.complete, parsed);
    try std.testing.expectEqual(7175, machine.rejected());
}

test "a control byte in a literal or a comment is the one diagnostic at that byte" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (control_cases) |case| {
        for (case.bytes) |byte| {
            source.clearRetainingCapacity();

            try source.appendSlice(gpa, case.before);
            try source.append(gpa, byte);
            try source.appendSlice(gpa, case.after);

            const parsed = try machine.parse(source.items);

            try std.testing.expectEqual(Structure.complete, parsed);

            const diagnostics = machine.tree.diagnostic_slice();
            const expected_length: u32 = if (byte == '\n')
                0
            else
                @intCast(std.mem.findScalar(u8, case.after, '\n').? + 1);

            try std.testing.expectEqual(1, diagnostics.len);
            try std.testing.expectEqual(.invalid_byte, diagnostics[0].kind);
            try std.testing.expectEqual(case.before.len, diagnostics[0].span.offset);
            try std.testing.expectEqual(expected_length, diagnostics[0].span.length);
            try std.testing.expectEqual(.error_token, diagnostics[0].found_kind(Kind).?);
        }
    }
}

test "an invalid token is the one diagnostic where zig reports it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (invalid_cases) |case| {
        const parsed = try machine.parse(case.source);

        try std.testing.expectEqual(Structure.complete, parsed);

        const diagnostics = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(1, diagnostics.len);
        try std.testing.expectEqual(case.kind, diagnostics[0].kind);
        try std.testing.expectEqual(case.offset, diagnostics[0].span.offset);

        const ended = case.offset == case.source.len;

        try std.testing.expectEqual(ended, diagnostics[0].found == null);
    }
}

test "a literal and a comment take the control bytes zig takes in them" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "const s =\n    \\\\a\r\n;\n",
        "// a\r\nconst s = 1;\n",
        "/// a\r\nconst s = 1;\n",
        "const s = \"a\xff\x80\u{85}\";\n",
    };

    for (sources) |source| {
        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());
    }
}

test "a broken literal after another syntax error keeps its parse error" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source: [:0]const u8 = "const = 1;\nconst s = \"a\nb) }\";\nconst = 1;\n";

    try zig_parse_matches(gpa, machine, .zig, source);

    const diagnostics = machine.tree.diagnostic_slice();

    try std.testing.expectEqual(3, diagnostics.len);
    try std.testing.expectEqual(.unexpected_token, diagnostics[0].kind);
    try std.testing.expectEqual(6, diagnostics[0].span.offset);
    try std.testing.expectEqual(.expected_expression, diagnostics[1].kind);
    try std.testing.expectEqual(21, diagnostics[1].span.offset);
    try std.testing.expectEqual(.unexpected_token, diagnostics[2].kind);
    try std.testing.expectEqual(27, diagnostics[2].span.offset);
}

test "a comptime tuple field with a function type parses as a container field" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "const S = struct { comptime fn (u8) void = f };\n",
        "const S = struct { comptime fn (u8) void };\n",
        "const S = opaque { comptime fn (u8) void = f };\n",
    };

    for (sources) |source| {
        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());
        try std.testing.expectEqual(1, kind_count_of(machine, .container_field));
        try std.testing.expectEqual(1, kind_count_of(machine, .fn_proto));
        try std.testing.expectEqual(0, kind_count_of(machine, .fn_decl));
    }
}

test "an initializer list after a switch expression parses in zig and zon" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const initialized = try machine.parse("const S = switch (a) { else => T }{ .a = 1 };\n");

    try std.testing.expectEqual(Structure.complete, initialized);
    try std.testing.expectEqual(null, machine.rejected());
    try std.testing.expectEqual(1, kind_count_of(machine, .struct_init));

    const body = "fn f(a: u8) void { switch (a) { else => {} } { _ = a; } }\n";
    const statement = try machine.parse(body);

    try std.testing.expectEqual(Structure.complete, statement);
    try std.testing.expectEqual(null, machine.rejected());
    try std.testing.expectEqual(0, kind_count_of(machine, .struct_init));

    const zon = "switch (a) { else => T }{ .a = 1 }\n";
    const ran = machine.run(zon);

    try std.testing.expect(ran);

    const structure = machine.parser.build_zon(
        zon,
        machine.tokens.slice(),
        machine.raw.const_slice(),
        &machine.events,
        &machine.tree,
    );

    try std.testing.expectEqual(Structure.complete, structure);
    try std.testing.expectEqual(null, machine.rejected());
    try std.testing.expectEqual(1, kind_count_of(machine, .struct_init));
}

test "a doc comment before variadic ellipsis in a parameter list is rejected" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const invalid =
        \\extern fn f(
        \\    a: u8,
        \\    /// x
        \\    ...
        \\) void;
        \\
    ;

    const invalid_parsed = try machine.parse(invalid);

    try std.testing.expectEqual(Structure.complete, invalid_parsed);
    try std.testing.expect(machine.rejected() != null);

    const valid =
        \\extern fn f(
        \\    /// x
        \\    a: u8,
        \\    ...
        \\) void;
        \\
    ;

    const valid_parsed = try machine.parse(valid);

    try std.testing.expectEqual(Structure.complete, valid_parsed);
    try std.testing.expectEqual(null, machine.rejected());
}

test "comptime in a type prefix binds tighter than binary comparisons" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "const x = *comptime a == b;\n",
        "const x = []comptime a == b;\n",
        "const x = ?comptime a == b;\n",
    };

    for (sources) |source| {
        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());

        var comparison: ?u32 = null;

        for (0..machine.tree.count()) |index| {
            const held = machine.tree.at(@intCast(index));

            if (held.kind == .equal_equal_node) {
                comparison = @intCast(index);

                break;
            }
        }

        try std.testing.expect(comparison != null);

        const parent = machine.tree.at(comparison.?).parent;

        try std.testing.expectEqual(Kind.var_decl, machine.tree.at(parent).kind);
    }

    const array = try machine.parse("const a = [_]comptime u8{ 1, 2 };\n");

    try std.testing.expectEqual(Structure.complete, array);
    try std.testing.expectEqual(null, machine.rejected());
    try std.testing.expectEqual(1, kind_count_of(machine, .array_init));
}

test "a braced else comptime, nosuspend, or suspend ends its statement" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "fn f() void {\n    if (a) {} else comptime {}\n    _ = .{};\n}\n",
        "fn f() void {\n    if (a) {} else comptime {}\n    _ = !b;\n}\n",
        "fn f() void {\n    if (a) {} else comptime {}\n    (b).run();\n}\n",
        "fn f() void {\n    if (a) {} else nosuspend {}\n    (b).run();\n}\n",
        "fn f() void {\n    if (a) {} else suspend {}\n    (b).run();\n}\n",
        "fn f() void {\n    while (a) {} else comptime {}\n    (b).run();\n}\n",
        "fn f() void {\n    for (a) |_| {} else comptime {}\n    (b).run();\n}\n",
    };

    for (sources) |source| {
        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());
        const total = kind_count_of(machine, .@"if") +
            kind_count_of(machine, .@"while") +
            kind_count_of(machine, .@"for") +
            kind_count_of(machine, .assign) +
            kind_count_of(machine, .call);

        try std.testing.expectEqual(2, total);
    }
}

test "a destructured var declaration accepts align, addrspace, and linksection" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "test { var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { var a align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { var a, var b: u8 align(4) = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { const a: u8 align(4), const b align(8) = .{ 1, 2 }; _ = a; _ = b; }\n",
        "test { comptime var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { comptime { var a: u8 align(4), var b = .{ 1, 2 }; _ = &a; _ = &b; } }\n",
        "test { var a: u8 addrspace(.generic), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { var a addrspace(.generic), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { var a: u8 linksection(\"x\"), var b = .{ 1, 2 }; _ = &a; _ = &b; }\n",
        "test { var a, var b linksection(\"x\") = .{ 1, 2 }; _ = &a; _ = &b; }\n",
    };

    for (sources) |source| {
        var ast = try std.zig.Ast.parse(gpa, source, .{ .mode = .zig });
        defer ast.deinit(gpa);

        try std.testing.expectEqual(0, ast.errors.len);

        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try std.testing.expectEqual(null, machine.rejected());
        try std.testing.expectEqual(1, kind_count_of(machine, .assign_destructure));
        try std.testing.expectEqual(2, kind_count_of(machine, .var_decl));
    }
}

test "a trailing comma in for captures parses without triggering destructuring" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "fn f(a: []u8) u8 { return for (a) |x,| x; }\n",
        "fn f(a: []u8) void { defer for (a) |x,| { _ = x; }; }\n",
        "fn f(a: []u8) !void { try for (a) |x,| { _ = x; }; }\n",
        "fn f(a: []u8, b: []u8) u8 { return for (a, b) |x, y,| x + y else 0; }\n",
        "fn f(a: []u8) u8 { return blk: { break :blk for (a) |x,| x else 2; }; }\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
        try std.testing.expectEqual(null, machine.rejected());
        try std.testing.expectEqual(0, kind_count_of(machine, .assign_destructure));
        try std.testing.expectEqual(1, kind_count_of(machine, .@"for"));
    }
}

test "a comment before for captures parses without triggering destructuring" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "test {\n    while (a) : (for (b, c) // d\n    |e, f| g) {}\n}\n",
        "test {\n    while (a) : (for (b, c)\n    // d\n    |e, f| g else h) {}\n}\n",
        "test {\n    if (a) for (b, c) // d\n    |e, f| g(e, f) else h(a);\n}\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
        try std.testing.expectEqual(null, machine.rejected());
        try std.testing.expectEqual(0, kind_count_of(machine, .assign_destructure));
        try std.testing.expectEqual(1, kind_count_of(machine, .@"for"));
    }
}

test "a label before a line break reports the following token with a zero span" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const first: [:0]const u8 = "fn f() void {\n    a:\n}\n";

    try zig_parse_matches(gpa, machine, .zig, first);

    const diagnostics_first = machine.tree.diagnostic_slice();

    try std.testing.expectEqual(1, diagnostics_first.len);
    try std.testing.expectEqual(20, diagnostics_first[0].span.offset);
    try std.testing.expectEqual(0, diagnostics_first[0].span.length);
    try std.testing.expectEqual(Kind.brace_close, diagnostics_first[0].found_kind(Kind).?);

    const second: [:0]const u8 = "fn f() void {\n    a:\n    x;\n}\n";

    try zig_parse_matches(gpa, machine, .zig, second);

    const diagnostics_second = machine.tree.diagnostic_slice();

    try std.testing.expectEqual(1, diagnostics_second.len);
    try std.testing.expectEqual(20, diagnostics_second[0].span.offset);
    try std.testing.expectEqual(0, diagnostics_second[0].span.length);
    try std.testing.expectEqual(Kind.identifier, diagnostics_second[0].found_kind(Kind).?);
}

test "a stray byte spans to the end of its line like the zig tokenizer" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "const a = 1; \x01 const b = ;",
        "const a = \x01 b };",
        "const S = struct {\n    a: \x01u32,\n    ;\n};\n",
        "const \xc3\xa9 = 1;",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
        try std.testing.expectEqual(1, machine.tree.diagnostic_slice().len);
    }
}

test "zig recovery matches std.zig.Ast across multiple errors and checker rules" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "const a = 1\nconst b = 2\nconst c = 3;\n",
        "fn f() void {\n    g()\n    h()\n    i();\n}\n",
        "fn f() void {\n    g()\n    h(;\n}\n",
        "const zz = ;\nconst a = 1\nconst b = 2;\n",
        "const zz = ;\nconst S = struct {\n    a: u8\n    b: u8,\n};\n",
        "const zz = ;\nfn f() void {\n    const a = 1\n    g();\n}\n",
        "const zz = ;\nconst x = 1 + ;\nconst y = a orelse ;\nconst z = ?;\nconst w = [5];\n",
        "const zz = ;\nfn f() {}\ninline const q = 1;\nfn g() void {\n    x = 1\n}\n",
        "const zz = ;\nconst a = -;\nconst b = a.?.;\nconst c = @foo;\nconst d = comptime;\n",
        "const zz = ;\nconst e = a!;\nconst f = a[1..2 :];\n" ++
            "pub comptime {}\nthreadlocal fn f() void {}\n",
        "const zz = ;\nfn h() void {\n    for () |x| x;\n    for (a) x();\n" ++
            "    _ = extern 1;\n    _ = packed;\n    ;\n}\nfn eof() void",
        "const zz = ;\nconst x = 1 +2;\nconst y = 1 < 2 < 3;\n/// doc\ntest {}\n",
        "const zz = ;\nconst S = struct {\n    a: u8,\n    const d = 1;\n    b: u8,\n};\n",
        "const zz = ;\nconst z = a && b;\nconst T = *align(1) align(2) u8;\n" ++
            "fn f(..., a: u8) void;\n",
        "const zz = ;\nconst a = 1; /// same\n//! late\n/// d\ncomptime {}\n" ++
            "const B = []align(4:0:4) u8;\nconst C = [4]const u8;\n",
        "const zz = ;\nfn f() void {\n    a: u8 = 3;\n    a: x;\n" ++
            "    inline x;\n    a: inline switch (x) {}\n}\n",
        "const a = .{ 1 2 3 };\n",
        "fn f() void {\n    g(1 2 3);\n}\n",
        "const a = switch (x) {\n    1 => 2\n    3 => 4\n    else => 5,\n};\n",
        "const a = 1 +2 +3;\n",
        "const a = 1 +;\n",
        "const zz = ;\nconst a = .{ 1 2 3 };\n",
        "fn f() void {\n    g(;\n}\nfn h() void {\n    const a = 1;\n",
        "const zz = ;\nconst S = struct {\n    a: u8,\n",
        "const zz = ;\nconst a = .{ 1, 2,",
        "const zz = ;\nconst a = g(1, 2,",
        "const zz = ;\nconst a = (1 + 2",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
    }
}

test "an invalid byte rewrites only the first error and does not hide later errors" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "const a = \"x\x01\";\nconst b = ;\n",
        "// a\x01\nconst b = ;\nconst c = ;\n",
        "const a = '\x01';\nfn f() void {\n    g(;\n}\n",
        "const zz = ;\nconst a = \"x\x01\";\nconst b = ;\n",
        "const zz = ;\nconst a = \"x\x01\";\nconst b = 1;\n",
        "const zz = ;\nconst a = \"x;\nconst b = 1;\n",
        "const zz = ;\nconst x1 = 0xa';\nconst b = 1;\n",
        "const zz = ;\n// a\x01\nconst b = 1;\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
        try std.testing.expect(machine.tree.diagnostic_slice().len >= 2);
    }
}

test "zig recovery skips members, blocks, error sets and trailing braces like std.zig.Ast" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "pub Step = {\n};\n",
        "pub struct {};\n",
        "const ; = {\n};\n",
        "fn f() void {\n    a = .{ .b = 1 },\n    c = .{ .d = 2 },\n    e = 3;\n}\n",
        "fn f() void {\n    switch b;\n}\n\nfn g() u8 {\n    return 1;\n}\n",
        "test 1 {}\npub const a = 1;\n",
        "fn f() extern noreturn {\n    a();\n}\n",
        "fn f() void {\n    if ! (w) {}\n    b;\n}\n",
        "fn if f() !u32 {}\n",
        "fn f() void {\n    switch x (a) { 1 => {}, else => {} }\n}\nfn g() void {\n    k();\n}\n",
        "fn f() void {\n    while (a) : x (i += 1) { h(); }\n    g();\n}\n",
        "test \"x\" = { h(); }\nfn g() void {\n    k();\n}\n",
        "fn f() void {\n    _ = extern { a: u8 };\n    g();\n}\n",
        "fn init(b: u8, : u8) void {\n    g(;\n}\n\nfn h() void {\n    k(;\n}\n",
        "const S = struct {\n    fn init(b: u8, : u8) void {\n        g(;\n    }\n};\n",
        "fn f() void {\n    _ = error{ A B };\n    g();\n}\n",
        "fn f(x: u8) void {\n    switch (x) {\n        1 => ,\n        else => {},\n" ++
            "    }\n}\n\nfn g() void {\n    h(1 2);\n}\n",
        "fn f() void {\n    const x = .{ .a = ) };\n    g();\n}\n",
        "fn f(x: u8) i32 {\n    switch (x) {\n        1 => 1,\n        2 => 2,\n" ++
            "    |\n}\n\nexport fn entry() usize {\n    return 0;\n}\n",
        "const a = 1;\n}\nconst b = ;\n",
        "const S = struct {\n    a: u8,\n};\n}\nconst b = ;\n",
        "struct Foo { a: u8, };\nconst b = ;\n",
        "struct Foo ;\nconst b = ;\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
    }
}

test "zon recovery matches std.zig.Ast for recoverable and fatal errors" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        ".{\n    .{ 1, 2 }\n    .{ 3, 4 }\n    .{ 5, 6 },\n}\n",
        ".{\n    .a = .{ 1 2 },\n    .b = .{ 3 4 },\n}\n",
        ".{\n    .a = 1 +,\n    .b = 2 +,\n}\n",
        ".{\n    .a = 1 +2,\n    .b = 1 +2,\n}\n",
        ".{\n    .a = fn{\n        .b = 1,\n    },\n    .c = .{ .d = 2 },\n}\n",
        ".{\n    .a = *{\n        \"x\",\n    },\n    .b = 1 +,\n}\n",
        ".{\n    .a = {\n        .b = 1,\n    },\n    .c = .{\n        .d = 2,\n    },\n}\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zon, source);
    }
}

test "single token deletions and insertions match std.zig.Ast recovery" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const zig_templates = [_][]const u8{
        "const a: u8 = 1;\nvar b = 2 + 3;\npub fn f(x: u8, y: u16) !void { _ = x; _ = y; }\n",
        "const S = struct {\n    a: u8,\n    const c = 1;\n    b: []align(4) const u8,\n};\n",
        "fn f(a: []u8, x: u8) void {\n    blk: for (a, 0..) |v, i| {\n" ++
            "        if (v == x) break :blk;\n    } else {}\n}\n",
        "fn f(x: u8) u8 {\n    return switch (x) {\n        1, 2...3 => 10,\n" ++
            "        else => |v| v,\n    };\n}\n",
        "fn f() void {\n    _ = error{ A, B };\n    var x, var y = .{ 1, 2 };\n" ++
            "    while (x < y) : (x += 1) {}\n}\n",
        "/// doc\npub extern fn g(a: u8, ...) callconv(.c) void;\n" ++
            "test \"t\" {\n    comptime { _ = @sizeOf(u8); }\n}\n",
        "fn f(x: u8) void {\n    asm volatile (\"nop\" : [o] \"=r\" (x) : " ++
            "[i] \"r\" (x) : .{});\n}\n",
    };

    for (zig_templates) |template| {
        try mutations_match(gpa, machine, .zig, template);
    }

    const zon_templates = [_][]const u8{
        ".{\n    .name = .demo,\n    .items = .{ 1, 2, 3 },\n    .nested = .{ .a = true },\n}\n",
        ".{\n    .a = 1 + 2,\n    .b = .{ \"x\", \"y\" },\n}\n",
    };

    for (zon_templates) |template| {
        try mutations_match(gpa, machine, .zon, template);
    }
}

test "parse_error.symbol matches std.zig.Token.Tag.symbol for every token" {
    const gpa = std.testing.allocator;
    const samples = [_][:0]const u8{
        "const a = 1; var b = 'x'; const c = \"s\";\n",
        "const m =\n    \\\\line\n;\n",
        "/// doc\n//! cdoc\nconst x = @sizeOf(u8);\n",
        "const o = a + b - c * d / e % f & g | h ^ ~i;\n",
        "const p = a +% b -% c *% d +| e -| f *| g ++ h || i;\n",
        "const q = a == b != c < d <= e > f >= g << h <<| i >> j;\n",
        "fn k() void { a += 1; a -= 1; a *= 1; a /= 1; a %= 1; a &= 1; a |= 1; a ^= 1; }\n",
        "fn l() void { a +%= 1; a -%= 1; a *%= 1; a +|= 1; a -|= 1; a *|= 1; }\n",
        "fn r() void { a <<= 1; a <<|= 1; a >>= 1; _ = x.*; _ = x[0..1]; }\n",
        "extern fn v(x: anytype, ...) callconv(.c) align(4) addrspace(.generic) " ++
            "linksection(\"s\") !?allowzero *volatile const noalias anyframe->void;\n",
        "pub export inline noinline threadlocal var g: packed struct {} = undefined;\n",
        "const T = struct { a: enum {}, b: union {}, c: opaque {}, d: error{} };\n",
        "test \"t\" { comptime { defer {} errdefer {} nosuspend {} suspend {} resume x; } }\n",
        "fn w() void { if (a and b or c) {} else while (d) {} for (e) |_| {} " ++
            "switch (f) { 1...2 => break, else => continue }; return unreachable; " ++
            "_ = try x catch y orelse z; asm volatile (\"\"); }\n",
    };

    var tokens: Tokens = try .init(gpa, token_count_max);
    defer tokens.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, token_count_max);
    defer raw.deinit(gpa);

    for (samples) |source| {
        tokens.clear();
        raw.clear();

        try lex(source, &tokens);
        try raw_of(Kind, tokens.slice(), &raw);

        var tokenizer: std.zig.Tokenizer = .init(source);

        for (tokens.slice(), raw.const_slice()) |token, kind| {
            const expected = tokenizer.next();

            try std.testing.expectEqual(token.offset, expected.loc.start);
            try std.testing.expectEqualStrings(expected.tag.symbol(), parse_error.symbol(kind));
        }
    }

    try std.testing.expectEqualStrings(
        std.zig.Token.Tag.invalid.symbol(),
        parse_error.symbol(.error_token),
    );
}

test "parser messages, notes, and invalid byte spans match std.zig.Ast" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][:0]const u8{
        "const x = 1 < 2 < 3;\n",
        "test 1 {}\n",
        "const x = g(1 2);\n",
        "const x = 1;\n}\n",
        "const x = a && b;\n",
        "const x = a +b;\n",
        "const A = [4]const u8;\n",
        "struct Foo {};\n",
        "enum Bar {};\n",
        "union Baz {};\n",
        "fn f() void { struct Local {}; }\n",
        "a: u8,\nconst b = 1;\nc: u8,\n",
        "x: u8 = 1;\n",
        "comptime x: u8 = 1;\n",
        "const S = struct { a: u8; };\n",
        "// a\x01bc\n",
        "const s = \"a\tb\";\n",
        "const s = \"a\nb\";\n",
        "const s = \"a\r\nb\";\n",
        "const s = 'a\n",
        "const s = \"a",
        "const s = \"a\\\tb\";\n",
        "const s = '\\\x00';\n",
        "const \x01 = 1;\n",
        "const s = \x01;\n",
    };

    for (sources) |source| {
        try zig_parse_matches(gpa, machine, .zig, source);
    }

    try zig_parse_matches(gpa, machine, .zon, ".{};\n");
}

test "a file past token capacity is handled at large capacity or counted abstained" {
    const gpa = std.testing.allocator;
    const tight: Capacity = .{ .event_count_max = 16, .node_count_max = 8, .token_count_max = 4 };
    const small = try Machine.create_with(gpa, tight);
    defer small.destroy(gpa);

    const source = "const a = 1;\nconst b = 2;\n";

    try std.testing.expect(!small.complete(source));

    const large = try Machine.create_with(gpa, capacity_default);
    defer large.destroy(gpa);

    try std.testing.expect(large.complete(source));
    try std.testing.expectEqual(Structure.complete, try large.parse(source));
}
