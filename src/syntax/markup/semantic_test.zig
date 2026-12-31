const std = @import("std");
const assert = std.debug.assert;
const Document = @import("document.zig").Document;
const Semantic = @import("semantic.zig").Semantic;
const Tokens = @import("tokens.zig").Tokens;
const Tree = @import("tree.zig").Tree;
const Use = @import("semantic.zig").Use;
const View = @import("view.zig").View;
const block_depth_max = @import("blocks.zig").block_depth_max;
const corpus = @import("../../testing/corpus.zig");
const django = @import("django.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const lexer = @import("lex.zig");
const markup_testing = @import("../testing/markup.zig");
const semantic_module = @import("semantic.zig");
const stripe = @import("../../testing/stripe.zig");
const tree_module = @import("tree.zig");

const Reference = struct {
    count: u32,
    name: []const u8,
};

const Referenced = struct {
    source: []const u8,
    uses: []const Reference,
};

const Row = struct {
    kind: []const u8,
    name: []const u8,
    offset: u32,

    fn less_than(context: void, left: Row, right: Row) bool {
        assert(@TypeOf(context) == void);
        assert(left.kind.len > 0);
        assert(right.kind.len > 0);

        switch (std.mem.order(u8, left.kind, right.kind)) {
            .lt => return true,
            .gt => return false,
            .eq => {},
        }

        switch (std.mem.order(u8, left.name, right.name)) {
            .lt => return true,
            .gt => return false,
            .eq => {},
        }

        return left.offset < right.offset;
    }

    fn equal(left: *const Row, right: *const Row) bool {
        assert(left.kind.len > 0);
        assert(right.kind.len > 0);

        if (left.offset != right.offset) return false;
        if (!std.mem.eql(u8, left.kind, right.kind)) return false;
        return std.mem.eql(u8, left.name, right.name);
    }
};

const Allocators = struct {
    arena: std.mem.Allocator,
    gpa: std.mem.Allocator,
};

const GoldenPath = struct {
    root: []const u8,
    name: []const u8,
};

const NamedSource = struct {
    source: []const u8,
    name: []const u8,
};

const ReportHeader = struct {
    name: []const u8,
    label: []const u8,
};

const RowComparison = struct {
    held: []const Row,
    wanted: []const Row,
};

const RowInput = struct {
    kind: []const u8,
    source: []const u8,
};

const RowsLookup = struct {
    text: []const u8,
    key: []const u8,
};

const Golden = struct {
    attributes: []const Row,
    broken: bool,
    definitions: []const Row,
    elements: []const Row,
    uses: []const Row,
};

const Names = struct {
    attributes: []const Row,
    elements: []const Row,
};

const Rows = struct {
    definitions: []const Row,
    uses: []const Row,
};

const Quoted = struct {
    text: []const u8,
    after: u32,
};

const Verdict = union(enum) {
    abstained,
    agreed,
    differing: []const u8,
};

const Machine = struct {
    semantic: Semantic,
    tokens: Tokens,
    tree: Tree,

    fn init(machine: *Machine, gpa: std.mem.Allocator) !void {
        try machine.semantic.init(gpa, .{
            .definition_count_max = definition_count_max,
            .use_count_max = use_count_max,
        });

        errdefer machine.semantic.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        assert(machine.tree.count() == 0);
    }

    fn deinit(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.tokens.capacity() == token_count_max);

        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.semantic.deinit(gpa);
        machine.* = undefined;
    }

    fn build(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        lexer.lex_with(source, &machine.tokens, &raw_text_tags) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.end_previous == source.len),
        };

        const tokens = machine.tokens.slice();
        if (tree_module.build(source, tokens, &machine.tree) != .complete) return false;
        return machine.semantic.build(&.{
            .map = null,
            .source = source,
            .tokens = tokens,
            .tree = &machine.tree,
        }) == .complete;
    }

    fn named(machine: *const Machine, arena: std.mem.Allocator, source: []const u8) !Names {
        assert(source.len <= std.math.maxInt(u32));

        var attributes: std.ArrayList(Row) = .empty;
        var elements: std.ArrayList(Row) = .empty;
        var steps = tree_module.walk(&machine.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const node = switch (step) {
                .enter => |held| held,
                .leave => continue,
            };

            const view: View = .init(&machine.tree, machine.tokens.slice(), @fromBackingInt(node));

            if (view.as_element()) |held| {
                const open = held.open_tag() orelse continue;

                if (open.token_first(.element_name)) |index| {
                    const input: RowInput = .{ .kind = "element", .source = source };

                    try elements.append(arena, try machine.row(arena, &input, index));
                }

                continue;
            }

            const held = view.as_attribute() orelse continue;
            const index = held.name_token() orelse continue;
            const tokens = machine.tokens.slice();
            const tree = &machine.tree;
            if (semantic_module.attribute_repeated(node, &.{
                .map = null,
                .source = source,
                .tokens = tokens,
                .tree = tree,
            })) continue;

            const input: RowInput = .{ .kind = "attribute", .source = source };

            try attributes.append(arena, try machine.row(arena, &input, index));
        }

        std.mem.sort(Row, attributes.items, {}, Row.less_than);
        std.mem.sort(Row, elements.items, {}, Row.less_than);

        return .{ .attributes = attributes.items, .elements = elements.items };
    }

    fn row(
        machine: *const Machine,
        arena: std.mem.Allocator,
        input: *const RowInput,
        index: u32,
    ) !Row {
        assert(input.kind.len > 0);
        assert(index < machine.tokens.count());
        assert(input.source.len <= std.math.maxInt(u32));

        const token = machine.tokens.slice()[index];
        const name = try lossy(arena, token.text(input.source));

        return .{ .kind = input.kind, .name = name, .offset = token.offset };
    }

    fn rows(machine: *const Machine, arena: std.mem.Allocator, source: []const u8) !Rows {
        assert(source.len <= std.math.maxInt(u32));

        const held_definitions = machine.semantic.definition_slice();
        const held_uses = machine.semantic.use_slice();
        const definitions = try arena.alloc(Row, held_definitions.len);
        const uses = try arena.alloc(Row, held_uses.len);

        for (held_definitions, definitions) |held, *item| {
            item.* = .{
                .kind = "id",
                .name = try lossy(arena, held.name.text(source)),
                .offset = held.name.offset,
            };
        }

        for (held_uses, uses) |held, *item| {
            item.* = .{
                .kind = "id",
                .name = try lossy(arena, held.name.text(source)),
                .offset = held.name.offset,
            };
        }

        std.mem.sort(Row, definitions, {}, Row.less_than);
        std.mem.sort(Row, uses, {}, Row.less_than);

        return .{ .definitions = definitions, .uses = uses };
    }
};

const CompareWorker = struct {
    arena: std.heap.ArenaAllocator,
    machine: Machine,
    shared: *const Shared,

    pub const Item = corpus.File;

    pub const Shared = struct {
        carried: []const []const u8,
        golden_root: []const u8,
        residue: bool,
    };

    pub const Tally = struct {
        abstained: u32,
        agreeing: u32,
        compared: u32,
        differing: u32,
        rows: u64,
    };

    pub const weight = corpus.File.weight;

    pub fn init(worker: *CompareWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.golden_root.len > 0);

        try worker.machine.init(gpa);

        worker.arena = .init(gpa);
        worker.shared = shared;
    }

    pub fn deinit(worker: *CompareWorker, gpa: std.mem.Allocator) void {
        assert(worker.shared.golden_root.len > 0);

        worker.arena.deinit();
        worker.machine.deinit(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *CompareWorker, file: *const corpus.File, tally: *Tally) !void {
        assert(file.name.len > 0);
        assert(file.source.len <= std.math.maxInt(u32));

        const carried = names_contain(worker.shared.carried, file.name);
        if (carried != worker.shared.residue) return;
        defer _ = worker.arena.reset(.retain_capacity);

        switch (try worker.verdict_of(file, &tally.rows)) {
            .abstained => tally.abstained += 1,
            .agreed => {
                tally.compared += 1;

                if (worker.shared.residue) {
                    std.debug.print(
                        "{s} names what parse5 names and needs no residue row\n",
                        .{file.name},
                    );

                    tally.agreeing += 1;
                }
            },
            .differing => {
                tally.compared += 1;
                tally.differing += 1;
            },
        }
    }

    fn verdict_of(worker: *CompareWorker, file: *const corpus.File, rows: *u64) !Verdict {
        const arena = worker.arena.allocator();

        const recorded = golden(
            arena,
            &.{ .root = worker.shared.golden_root, .name = file.name },
        ) catch |err| {
            switch (err) {
                error.GoldenMissing => return .abstained,
                else => return err,
            }
        };

        assert(file.name.len > 0);

        if (recorded.broken) return .abstained;
        if (!worker.machine.build(file.source)) return .abstained;

        const names = try worker.machine.named(arena, file.source);
        const held = try worker.machine.rows(arena, file.source);

        rows.* += names.attributes.len + names.elements.len;
        rows.* += held.definitions.len + held.uses.len;

        const lines = try differing_of(arena, file.name, &names, &held, &recorded);
        if (lines.len == 0) return .agreed;
        return .{ .differing = lines };
    }
};

const InvariantsWorker = struct {
    machine: Machine,

    pub const Item = corpus.File;
    pub const Shared = struct {};
    pub const Tally = struct { compared: u32 };
    pub const weight = corpus.File.weight;

    pub fn init(worker: *InvariantsWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(@TypeOf(shared.*) == Shared);

        try worker.machine.init(gpa);

        assert(worker.machine.semantic.count() == 0);
    }

    pub fn deinit(worker: *InvariantsWorker, gpa: std.mem.Allocator) void {
        assert(worker.machine.tokens.capacity() == token_count_max);

        worker.machine.deinit(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *InvariantsWorker, file: *const corpus.File, tally: *Tally) !void {
        assert(file.name.len > 0);
        assert(file.source.len <= std.math.maxInt(u32));

        if (!worker.machine.build(file.source)) return;

        try invariants_hold(&worker.machine, &.{ .source = file.source, .name = file.name });

        tally.compared += 1;
    }
};

const cases_branches = [_]Referenced{
    .{
        .source = "<div {% if a %}id=\"x\"{% else %}id=\"y\"{% endif %}></div><a href=\"#y\">y</a>",
        .uses = &.{
            .{ .count = 1, .name = "y" },
        },
    },
    .{
        .source = "{% if a %}<div id=\"x\">{% else %}<div id=\"x\" class=\"b\">" ++
            "{% endif %}</div><a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "<div id=\"x\"></div>{% if a %}<p id=\"x\"></p>{% else %}" ++
            "<p id=\"z\"></p>{% endif %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% if a %}<div id=\"x\"></div>{% else %}<a href=\"#x\">x</a>{% endif %}",
        .uses = &.{
            .{ .count = 0, .name = "x" },
        },
    },
    .{
        .source = "{% if a %}<i id=\"x\"></i>{% else %}<i id=\"x\"></i>" ++
            "<b id=\"x\"></b>{% endif %}<label for=\"x\">l</label>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% if a %}<i id=\"x\"></i>{% if b %}<b id=\"x\"></b>" ++
            "{% else %}<u id=\"x\"></u>{% endif %}{% else %}<s id=\"x\">" ++
            "</s>{% endif %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% if a %}<i id=\"p\"></i>{% else %}<i id=\"q\"></i>" ++
            "{% endif %}<div aria-labelledby=\"p q\"></div>",
        .uses = &.{
            .{ .count = 1, .name = "p" },
            .{ .count = 1, .name = "q" },
        },
    },
    .{
        .source = "{% if a %}<i id=\"x\"></i><a href=\"#x\">1</a>{% else %}" ++
            "<i id=\"x\"></i>{% endif %}",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "{% ifchanged a %}<i id=\"x\"></i>{% else %}<b id=\"x\"></b>" ++
            "{% endifchanged %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "<a href=\"#x\">x</a>{% if a %}<i id=\"x\"></i>{% elif b %}" ++
            "<b id=\"x\"></b>{% else %}<u id=\"y\"></u>{% endif %}",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "<i {% if a %}id=\"x\"{% elif b %}id=\"y\"{% else %}id=\"z\"" ++
            "{% endif %}></i><a href=\"#z\">z</a>",
        .uses = &.{
            .{ .count = 1, .name = "z" },
        },
    },
    .{
        .source = "<i id=\"x\" id=\"y\"></i><a href=\"#y\">y</a>",
        .uses = &.{
            .{ .count = 0, .name = "y" },
        },
    },
    .{
        .source = "<i id=\"x\" {% if a %}id=\"y\"{% endif %}></i><a href=\"#y\">y</a>",
        .uses = &.{
            .{ .count = 0, .name = "y" },
        },
    },
};

const cases_loops = [_]Referenced{
    .{
        .source = "{% for x in a %}<i id=\"x\"></i>{% endfor %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "<a href=\"#x\">x</a>{% for x in a %}<i id=\"x\"></i>{% endfor %}",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}<i id=\"x\"></i><a href=\"#x\">x</a>{% endfor %}",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}<i id=\"x\"></i>{% empty %}<a href=\"#x\">x</a>{% endfor %}",
        .uses = &.{
            .{ .count = 0, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}<i id=\"x\"></i>{% empty %}<b id=\"x\"></b>{% endfor %}" ++
            "<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}<i></i>{% empty %}<b id=\"x\"></b>{% endfor %}" ++
            "<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}{% for y in b %}<i id=\"x\"></i>{% endfor %}{% endfor %}" ++
            "<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 4, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}<i id=\"x\"></i>{% for y in b %}{% empty %}<a href=\"#x\">x" ++
            "</a>{% endfor %}{% endfor %}",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "{% if c %}{% for x in a %}<i id=\"x\"></i>{% endfor %}{% else %}<b id=\"x\">" ++
            "</b>{% endif %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "<b id=\"x\"></b>{% for x in a %}<i id=\"x\"></i>{% endfor %}<a href=\"#x\">x" ++
            "</a>",
        .uses = &.{
            .{ .count = 3, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}{% if x.f %}<i id=\"x\"></i>{% else %}<a href=\"#x\">x</a>" ++
            "{% endif %}{% endfor %}",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "{% for x in a %}{% if x.f %}<i id=\"x\"></i>{% else %}<b id=\"x\"></b>" ++
            "{% endif %}{% endfor %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 2, .name = "x" },
        },
    },
    .{
        .source = "<i {% for x in a %}id=\"x\" {% endfor %}></i><a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
    .{
        .source = "<i {% for x in a %}id=\"x\" {% endfor %}id=\"y\"></i><a href=\"#y\">y</a>",
        .uses = &.{
            .{ .count = 1, .name = "y" },
        },
    },
    .{
        .source = "<i id=\"x\" {% for x in a %}id=\"y\" {% endfor %}></i><a href=\"#y\">y</a>",
        .uses = &.{
            .{ .count = 0, .name = "y" },
        },
    },
    .{
        .source = "{% for x in a %}{% if forloop.first %}<i id=\"x\"></i>{% endif %}" ++
            "{% endfor %}<a href=\"#x\">x</a>",
        .uses = &.{
            .{ .count = 1, .name = "x" },
        },
    },
};

const capacity_document: Document.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .node_count_max = 1 << 12,
    .tag_count_max = 1 << 10,
    .token_count_max = 1 << 13,
};

const definition_count_max: u32 = 1 << 14;
const diagnostic_count_max: u32 = 1 << 10;
const golden_bytes_max: u32 = 1 << 28;
const node_count_max: u32 = 1 << 17;
const path_bytes_max: u32 = 4096;
const raw_text_tags = markup_testing.raw_text_tags;
const report_row_max: u32 = 4;
const report_shown_max: u32 = 3;
const residue_name = "residue-markup-semantic.json";
const source_bytes_max: u32 = 1 << 28;
const token_count_max: u32 = 1 << 18;
const use_count_max: u32 = 1 << 14;

fn lossy(arena: std.mem.Allocator, bytes: []const u8) ![]const u8 {
    assert(bytes.len <= std.math.maxInt(u32));

    if (std.unicode.utf8ValidateSlice(bytes)) return bytes;

    const replaced = try arena.print("{f}", .{std.unicode.fmtUtf8(bytes)});

    assert(replaced.len > 0);

    return replaced;
}

fn quoted(
    arena: std.mem.Allocator,
    text: []const u8,
    from: u32,
) error{ OutOfMemory, Unquoted }!Quoted {
    assert(text.len <= std.math.maxInt(u32));
    assert(from < std.math.maxInt(u32));

    const open = std.mem.findScalarPos(u8, text, from, '"') orelse return error.Unquoted;
    var found: std.ArrayList(u8) = .empty;
    var offset: u32 = @intCast(open + 1);

    for (0..text.len) |_| {
        if (offset >= text.len) return error.Unquoted;

        const byte = text[offset];

        offset += 1;

        if (byte == '"') return .{ .text = found.items, .after = offset };

        if (byte != '\\') {
            try found.append(arena, byte);

            continue;
        }

        if (offset >= text.len) return error.Unquoted;

        const held = text[offset];

        offset += 1;

        switch (held) {
            'n' => try found.append(arena, '\n'),
            'r' => try found.append(arena, '\r'),
            't' => try found.append(arena, '\t'),
            'u' => {
                const value = escape_value(text, offset) orelse return error.Unquoted;
                var buffer: [4]u8 = undefined;

                const encoded = std.unicode.utf8Encode(value, &buffer) catch
                    return error.Unquoted;

                offset += 4;

                try found.appendSlice(arena, buffer[0..encoded]);
            },
            else => try found.append(arena, held),
        }
    }

    return error.Unquoted;
}

fn escape_value(text: []const u8, offset: usize) ?u21 {
    assert(offset <= text.len);

    if (text.len - offset < 4) return null;

    var value: u21 = 0;

    for (text[offset .. offset + 4]) |digit| {
        const held = std.fmt.charToDigit(digit, 16) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = value * 16 + held;
    }

    assert(value <= 0xFFFF);

    return value;
}

fn rows_of(arena: std.mem.Allocator, lookup: *const RowsLookup) ![]const Row {
    const text = lookup.text;
    const key = lookup.key;

    assert(text.len <= std.math.maxInt(u32));
    assert(key.len <= std.math.maxInt(u32));

    const start = std.mem.find(u8, text, key) orelse return &.{};
    var found: std.ArrayList(Row) = .empty;
    var offset: u32 = @intCast(start + key.len);

    for (0..text.len) |_| {
        if (offset >= text.len) break;
        if (text[offset] != '[') break;

        const kind = quoted(arena, text, offset) catch |err| switch (err) {
            error.Unquoted => break,
            error.OutOfMemory => return err,
        };

        const name = quoted(arena, text, kind.after) catch |err| switch (err) {
            error.Unquoted => break,
            error.OutOfMemory => return err,
        };

        var cursor: usize = name.after;

        while (cursor < text.len) : (cursor += 1) {
            if (std.ascii.isDigit(text[cursor])) break;
        }

        var number: u32 = 0;

        while (cursor < text.len) : (cursor += 1) {
            if (!std.ascii.isDigit(text[cursor])) break;

            number = number * 10 + (text[cursor] - '0');
        }

        try found.append(arena, .{ .kind = kind.text, .name = name.text, .offset = number });

        cursor = std.mem.findScalarPos(u8, text, cursor, ']') orelse text.len;
        cursor += 1;

        if (cursor < text.len) {
            if (text[cursor] == ',') cursor += 1;
        }

        offset = @intCast(cursor);
    }

    std.mem.sort(Row, found.items, {}, Row.less_than);

    return found.items;
}

fn golden(arena: std.mem.Allocator, location: *const GoldenPath) !Golden {
    assert(location.root.len > 0);
    assert(location.name.len > 0);

    var path_buffer: [path_bytes_max]u8 = undefined;
    const path = try std.mem.print(&path_buffer, "{s}/{s}.json", .{ location.root, location.name });
    const limit: std.Io.Limit = .limited(golden_bytes_max);

    const text = std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, arena, limit) catch
        return error.GoldenMissing;

    return .{
        .attributes = try rows_of(arena, &.{ .text = text, .key = "\"attributes\":[" }),
        .broken = std.mem.find(u8, text, "\"broken\":true") != null,
        .definitions = try rows_of(arena, &.{ .text = text, .key = "\"definitions\":[" }),
        .elements = try rows_of(arena, &.{ .text = text, .key = "\"elements\":[" }),
        .uses = try rows_of(arena, &.{ .text = text, .key = "\"uses\":[" }),
    };
}

fn invariants_hold(machine: *const Machine, named: *const NamedSource) !void {
    assert(named.name.len > 0);
    assert(named.source.len <= std.math.maxInt(u32));

    try definitions_hold(machine, named);
    try uses_hold(machine, named);
    try uses_of_hold(machine, named.name);
}

fn counts_expect(cases: []const Referenced) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity_document);
    defer document.deinit(gpa);

    var semantic: Semantic = undefined;

    try semantic.init(gpa, .{
        .definition_count_max = 1 << 6,
        .use_count_max = 1 << 6,
    });

    defer semantic.deinit(gpa);

    for (cases) |case| {
        try document.parse(case.source, &django.vocabulary);

        const tokens = document.tokens();
        const outcome = semantic.build(&.{
            .map = document.blocks(),
            .source = case.source,
            .tokens = tokens,
            .tree = document.tree(),
        });

        try std.testing.expect(outcome == .complete);
        try std.testing.expectEqual(case.uses.len, semantic.use_slice().len);

        for (case.uses) |wanted| {
            const use = use_named(
                &semantic,
                &.{ .source = case.source, .name = wanted.name },
            ) orelse {
                return error.TestUnexpectedResult;
            };

            const counted = use.definition_count == wanted.count;
            const resolved = (use.definition != null) == (wanted.count > 0);

            try check(
                counted and resolved,
                "{s}: {s} counts {d} definitions where Django renders {d}",
                .{ case.source, wanted.name, use.definition_count, wanted.count },
            );
        }
    }
}

fn definitions_hold(machine: *const Machine, named_source: *const NamedSource) !void {
    assert(named_source.source.len <= std.math.maxInt(u32));
    assert(named_source.name.len > 0);

    const source_length: u32 = @intCast(named_source.source.len);

    for (machine.semantic.definition_slice(), 0..) |definition, index| {
        const chained = if (definition.name_previous) |previous| previous < index else true;

        try check(
            definition.name.end() <= source_length,
            "{s}: definition {d} names bytes past the source",
            .{ named_source.name, index },
        );

        const named = definition.name.length > 0;

        try check(named, "{s}: definition {d} names nothing", .{ named_source.name, index });
        try check(chained, "{s}: definition {d} chains forward", .{ named_source.name, index });
    }
}

fn uses_hold(machine: *const Machine, named_source: *const NamedSource) !void {
    assert(named_source.source.len <= std.math.maxInt(u32));
    assert(named_source.name.len > 0);

    const source_length: u32 = @intCast(named_source.source.len);
    const definition_count = machine.semantic.definition_slice().len;

    for (machine.semantic.use_slice(), 0..) |held, index| {
        try check(
            held.name.end() <= source_length,
            "{s}: use {d} names bytes past the source",
            .{ named_source.name, index },
        );

        try check(
            held.name.length > 0,
            "{s}: use {d} names nothing",
            .{ named_source.name, index },
        );

        const resolved = held.definition orelse {
            const absent = held.definition_count == 0;

            try check(
                absent,
                "{s}: use {d} counts an absent id",
                .{ named_source.name, index },
            );

            continue;
        };

        const inside = resolved < definition_count;

        try check(inside, "{s}: use {d} resolves past the table", .{ named_source.name, index });

        const definition = machine.semantic.get(resolved) orelse return error.TestUnexpectedResult;
        const spelled = std.mem.eql(
            u8,
            definition.name.text(named_source.source),
            held.name.text(named_source.source),
        );

        try check(
            definition.kind.reads(held.kind),
            "{s}: use {d} resolves to a definition that does not read it",
            .{ named_source.name, index },
        );

        try check(
            spelled,
            "{s}: use {d} resolves to a name spelled differently",
            .{ named_source.name, index },
        );
    }
}

fn uses_of_hold(machine: *const Machine, name: []const u8) !void {
    const uses = machine.semantic.use_slice();

    assert(name.len > 0);

    for (0..machine.semantic.definition_slice().len) |position| {
        const index: u32 = @intCast(position);
        var found = machine.semantic.uses_of(index);

        for (0..uses.len + 1) |_| {
            const held = found.next() orelse break;
            const resolved = uses[held].definition == index;

            try check(
                resolved,
                "{s}: uses_of({d}) yields a use of something else",
                .{ name, index },
            );
        }
    }
}

fn check(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn use_named(semantic: *const Semantic, named: *const NamedSource) ?Use {
    assert(named.name.len > 0);
    assert(named.source.len <= std.math.maxInt(u32));

    for (semantic.use_slice()) |held| {
        if (std.mem.eql(u8, held.name.text(named.source), named.name)) return held;
    }

    return null;
}

fn rendered_count(semantic: *Semantic, document: *Document, source: []const u8) !u32 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    try document.parse(source, &django.vocabulary);

    const tokens = document.tokens();
    const outcome = semantic.build(&.{
        .map = document.blocks(),
        .source = source,
        .tokens = tokens,
        .tree = document.tree(),
    });

    try std.testing.expect(outcome == .complete);
    try std.testing.expectEqual(1, semantic.use_slice().len);

    return semantic.use_slice()[0].definition_count;
}

fn names_contain(names: []const []const u8, wanted: []const u8) bool {
    assert(wanted.len > 0);
    assert(names.len <= std.math.maxInt(u32));

    for (names) |name| {
        if (std.mem.eql(u8, name, wanted)) return true;
    }

    return false;
}

fn rows_contain(rows: []const Row, wanted: *const Row) bool {
    assert(wanted.kind.len > 0);
    assert(rows.len <= std.math.maxInt(u32));

    for (rows) |*held| {
        if (Row.equal(held, wanted)) return true;
    }

    return false;
}

fn rows_equal(comparison: *const RowComparison) bool {
    if (comparison.held.len != comparison.wanted.len) return false;

    for (comparison.held, comparison.wanted) |*held, *wanted| {
        if (!Row.equal(held, wanted)) return false;
    }

    return true;
}

fn differing_of(
    arena: std.mem.Allocator,
    name: []const u8,
    names: *const Names,
    rows: *const Rows,
    wanted: *const Golden,
) ![]const u8 {
    var lines: std.ArrayList(u8) = .empty;

    assert(name.len > 0);

    const elements: RowComparison = .{ .held = names.elements, .wanted = wanted.elements };
    if (!rows_equal(&elements)) {
        try report(arena, &lines, &.{ .name = name, .label = "elements" }, &elements);
    }

    const attributes: RowComparison = .{ .held = names.attributes, .wanted = wanted.attributes };
    if (!rows_equal(&attributes)) {
        try report(arena, &lines, &.{ .name = name, .label = "attributes" }, &attributes);
    }

    const definitions: RowComparison = .{ .held = rows.definitions, .wanted = wanted.definitions };
    if (!rows_equal(&definitions)) {
        try report(arena, &lines, &.{ .name = name, .label = "definitions" }, &definitions);
    }

    const uses: RowComparison = .{ .held = rows.uses, .wanted = wanted.uses };
    if (!rows_equal(&uses)) {
        try report(arena, &lines, &.{ .name = name, .label = "uses" }, &uses);
    }

    return lines.items;
}

fn report(
    arena: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    header: *const ReportHeader,
    comparison: *const RowComparison,
) !void {
    assert(header.name.len > 0);
    assert(header.label.len > 0);
    assert(comparison.held.len <= std.math.maxInt(u32));
    assert(comparison.wanted.len <= std.math.maxInt(u32));

    const reversed: RowComparison = .{ .held = comparison.wanted, .wanted = comparison.held };

    try lines.print(arena, "=== {s} {s}\n", .{ header.name, header.label });
    try report_missing(arena, lines, "scylla", comparison);
    try report_missing(arena, lines, "parse5", &reversed);
}

fn report_missing(
    arena: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    side: []const u8,
    comparison: *const RowComparison,
) !void {
    assert(side.len > 0);
    assert(comparison.held.len <= std.math.maxInt(u32));
    assert(comparison.wanted.len <= std.math.maxInt(u32));

    var shown: u32 = 0;

    for (comparison.held) |*row| {
        if (shown == report_row_max) break;
        if (rows_contain(comparison.wanted, row)) continue;

        try lines.print(arena, "  {s} {s} {s} {d}\n", .{ side, row.kind, row.name, row.offset });
        shown += 1;
    }

    assert(shown <= report_row_max);
}

fn corpus_files(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const files = try corpus.collect(gpa, root, source_bytes_max, markup_testing.template_selected);

    assert(files.slice().len <= std.math.maxInt(u32));

    return files;
}

fn differing_entries(
    allocators: *const Allocators,
    shared: *const CompareWorker.Shared,
    files: []const corpus.File,
) !std.ArrayList([]const u8) {
    assert(files.len <= std.math.maxInt(u32));

    var entries: std.ArrayList([]const u8) = .empty;
    var rows: u64 = 0;
    var worker: CompareWorker = undefined;

    assert(!shared.residue);

    try worker.init(allocators.gpa, shared);
    defer worker.deinit(allocators.gpa);

    for (files) |*file| {
        if (names_contain(shared.carried, file.name)) continue;

        switch (try worker.verdict_of(file, &rows)) {
            .abstained, .agreed => {},
            .differing => |entry| {
                try entries.append(allocators.arena, try allocators.arena.dupe(u8, entry));
            },
        }
    }

    assert(entries.items.len <= files.len);

    return entries;
}

fn differing_report(arena: std.mem.Allocator, differing: []const []const u8) !void {
    assert(differing.len <= std.math.maxInt(u32));

    if (differing.len == 0) return;

    const joined = try std.mem.concat(arena, u8, differing);
    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get("SCYLLA_REPORT", &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{ .sub_path = path, .data = joined });
    }

    const shown_end = @min(differing.len, report_shown_max);
    const shown = try std.mem.concat(arena, u8, differing[0..shown_end]);

    assert(shown.len <= joined.len);

    std.debug.print("{d} files name something else\n{s}", .{ differing.len, shown });

    return error.TestUnexpectedResult;
}

test "an id reaches every attribute that names it" {
    const gpa = std.testing.allocator;
    const source = "<div id=\"main\"><a href=\"#main\">go</a><label for=\"main\">l</label></div>";
    var machine: Machine = undefined;

    try machine.init(gpa);
    defer machine.deinit(gpa);

    try std.testing.expect(machine.build(source));
    try std.testing.expectEqual(1, machine.semantic.definition_slice().len);
    try std.testing.expectEqual(2, machine.semantic.use_slice().len);

    for (machine.semantic.use_slice()) |held| {
        try std.testing.expectEqual(0, held.definition);
        try std.testing.expectEqual(1, held.definition_count);
    }

    try invariants_hold(&machine, &.{ .source = source, .name = "an id and its references" });
}

test "a templated value names nothing" {
    const gpa = std.testing.allocator;
    const source = "<div id=\"{{ slug }}\"><a href=\"#{{ slug }}\">go</a></div>";
    var machine: Machine = undefined;

    try machine.init(gpa);
    defer machine.deinit(gpa);

    try std.testing.expect(machine.build(source));
    try std.testing.expectEqual(0, machine.semantic.definition_slice().len);
    try std.testing.expectEqual(0, machine.semantic.use_slice().len);
}

test "a listed relation names each id it holds" {
    const gpa = std.testing.allocator;
    const source = "<i id=\"a\"></i><i id=\"b\"></i><p aria-labelledby=\"a b missing\">x</p>";
    var machine: Machine = undefined;

    try machine.init(gpa);
    defer machine.deinit(gpa);

    try std.testing.expect(machine.build(source));
    try std.testing.expectEqual(3, machine.semantic.use_slice().len);

    var unresolved: u32 = 0;

    for (machine.semantic.use_slice()) |held| {
        if (held.definition == null) unresolved += 1;
    }

    try std.testing.expectEqual(1, unresolved);
    try invariants_hold(&machine, &.{ .source = source, .name = "a listed relation" });
}

test "output for, itemref, popovertarget, commandfor, and map name resolve per HTML Standard" {
    const gpa = std.testing.allocator;
    const source =
        "<input id=\"a\"><input id=\"b\"><output for=\"a b\"></output>" ++
        "<div id=\"menu\"></div><button popovertarget=\"menu\"></button>" ++
        "<dialog id=\"dlg\"></dialog><button commandfor=\"dlg\"></button>" ++
        "<div itemscope itemref=\"a b\"></div>" ++
        "<map name=\"m\"></map><img usemap=\"#m\"><a href=\"#m\"></a>" ++
        "<map id=\"both\" name=\"both\"></map><img usemap=\"#both\">";
    var machine: Machine = undefined;

    try machine.init(gpa);
    defer machine.deinit(gpa);

    try std.testing.expect(machine.build(source));
    try std.testing.expectEqual(7, machine.semantic.definition_slice().len);
    try std.testing.expectEqual(9, machine.semantic.use_slice().len);

    const uses = machine.semantic.use_slice();

    for (uses, 0..) |held, index| {
        if (index == 7) {
            try std.testing.expectEqual(null, held.definition);
            try std.testing.expectEqual(0, held.definition_count);
        } else {
            try std.testing.expect(held.definition != null);
            try std.testing.expectEqual(1, held.definition_count);
        }
    }

    try invariants_hold(&machine, &.{ .source = source, .name = "HTML standard id references" });

    const branched = [_]Referenced{
        .{
            .source = "{% if a %}<map name=\"m\"></map>{% else %}<map name=\"m\"></map>" ++
                "{% endif %}<img usemap=\"#m\">",
            .uses = &.{.{ .count = 1, .name = "m" }},
        },
        .{
            .source = "{% for x in items %}<map id=\"m\" name=\"m\"></map>{% endfor %}" ++
                "<img usemap=\"#m\">",
            .uses = &.{.{ .count = 2, .name = "m" }},
        },
    };

    try counts_expect(&branched);
}

test "an id in one branch neither repeats nor doubles an id in a sibling branch" {
    try counts_expect(&cases_branches);
}

test "an id in a for body is defined once for each item its loop renders" {
    try counts_expect(&cases_loops);
}

test "an id holding a construct names nothing however often its loop renders it" {
    const sources = [_][]const u8{
        "{% for x in a %}<i id=\"{% cycle 'x' 'y' %}\"></i>{% endfor %}<a href=\"#x\">x</a>",
        "{% for x in a %}<i id=\"x{{ forloop.counter }}\"></i>{% endfor %}<a href=\"#x\">x</a>",
        "{% for x in a %}<i id=\"{{ x }}\"></i>{% endfor %}<a href=\"#x\">x</a>",
    };

    for (sources) |source| {
        const uses = [_]Reference{.{ .count = 0, .name = "x" }};

        try counts_expect(&.{.{ .source = source, .uses = &uses }});
    }
}

test "branches nested past the block depth leave the ids around them counted" {
    const gpa = std.testing.allocator;
    const outer = "{% if a %}<i id=\"x\"></i>{% else %}<b id=\"x\"></b>{% endif %}";
    const reference = "<a href=\"#x\">x</a>";
    var document: Document = try .init(gpa, capacity_document);
    defer document.deinit(gpa);

    var semantic: Semantic = undefined;

    try semantic.init(gpa, .{
        .definition_count_max = 1 << 6,
        .use_count_max = 1 << 6,
    });

    defer semantic.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const count = block_depth_max + 2;

    try source.appendSlice(gpa, outer);

    for (0..count) |_| try source.appendSlice(gpa, "{% x %}");
    for (0..count) |_| try source.appendSlice(gpa, "{% else %}{% endx %}");

    try source.appendSlice(gpa, reference);

    const shallow = try rendered_count(&semantic, &document, outer ++ reference);
    const deep = try rendered_count(&semantic, &document, source.items);

    try std.testing.expectEqual(count + 1, document.blocks().block_slice().len);
    try std.testing.expect(shallow > 0);
    try std.testing.expectEqual(shallow, deep);
}

test "the corpus names what parse5 names" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.markup) orelse return error.SkipZigTest;
    var files = try corpus_files(gpa);
    defer files.deinit(gpa);

    try std.testing.expect(files.slice().len > 0);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const carried = try markup_testing.residue_read(arena, residue_name);

    const shared: CompareWorker.Shared = .{
        .carried = carried.items,
        .golden_root = held,
        .residue = false,
    };

    var tally: CompareWorker.Tally = .{
        .abstained = 0,
        .agreeing = 0,
        .compared = 0,
        .differing = 0,
        .rows = 0,
    };

    try stripe.run(CompareWorker, gpa, &shared, files.slice(), &tally);

    const named_count = tally.compared + carried.items.len;

    if (named_count < floor.corpus_parse5_markup.files) {
        std.debug.print(
            "the corpus lost its markup files: {d} named, {d} abstained, floor {d}\n",
            .{ named_count, tally.abstained, floor.corpus_parse5_markup.files },
        );
    }

    try std.testing.expect(named_count >= floor.corpus_parse5_markup.files);

    if (tally.rows < floor.corpus_parse5_markup.rows) {
        std.debug.print(
            "{d} names compared, floor {d}\n",
            .{ tally.rows, floor.corpus_parse5_markup.rows },
        );
    }

    try std.testing.expect(tally.rows >= floor.corpus_parse5_markup.rows);

    if (tally.differing == 0) return;

    const allocators: Allocators = .{ .arena = arena, .gpa = gpa };
    const differing = try differing_entries(&allocators, &shared, files.slice());

    try std.testing.expectEqual(tally.differing, differing.items.len);
    try differing_report(arena, differing.items);
}

test "every corpus file holds the table invariants" {
    const gpa = std.testing.allocator;
    var files = try corpus_files(gpa);
    defer files.deinit(gpa);

    try std.testing.expect(files.slice().len > 0);

    var tally: InvariantsWorker.Tally = .{ .compared = 0 };

    try stripe.run(InvariantsWorker, gpa, &.{}, files.slice(), &tally);

    if (tally.compared < floor.corpus_markup_tree) {
        std.debug.print(
            "{d} markup files held the invariants, floor {d}\n",
            .{ tally.compared, floor.corpus_markup_tree },
        );
    }

    try std.testing.expect(tally.compared >= floor.corpus_markup_tree);
}

test "every residue row names a file that diverges" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.markup) orelse return error.SkipZigTest;
    var files = try corpus_files(gpa);
    defer files.deinit(gpa);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const carried = try markup_testing.residue_read(arena, residue_name);

    const shared: CompareWorker.Shared = .{
        .carried = carried.items,
        .golden_root = held,
        .residue = true,
    };

    var tally: CompareWorker.Tally = .{
        .abstained = 0,
        .agreeing = 0,
        .compared = 0,
        .differing = 0,
        .rows = 0,
    };

    try stripe.run(CompareWorker, gpa, &shared, files.slice(), &tally);
    try std.testing.expectEqual(0, tally.agreeing);

    for (carried.items) |name| {
        var found = false;

        for (files.slice()) |file| {
            if (std.mem.eql(u8, file.name, name)) found = true;
        }

        if (!found) {
            std.debug.print("the residue names `{s}` and the corpus does not carry it\n", .{name});
        }

        try std.testing.expect(found);
    }
}
