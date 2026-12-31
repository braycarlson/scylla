const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("../../syntax.zig").python.Kind;
const PythonVersion = @import("../../syntax.zig").python.stdlib.PythonVersion;
const Semantic = @import("../../syntax.zig").python.Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Style = @import("../../syntax.zig").python.style.Style;
const Token = @import("../../syntax.zig").Token;
const TreeType = @import("../../syntax.zig").tree.TreeType;
const pragma = @import("../../syntax.zig").python.pragma;
const sorting = @import("../../stdx.zig").sort;
const stdlib = @import("stdlib.zig");
const unicode = @import("../../text.zig").unicode;
const Order = std.math.Order;
const Tree = TreeType(Kind);
pub const Error = error{ Overflow, Refused };

pub const Options = struct {
    line_width: u32 = 88,
    modules_first_party: []const []const u8 = &.{},
    python_version: PythonVersion = .py310,
    stub: bool = false,
    style: Style,
};

pub const Parsed = struct {
    index: *const Index,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

pub const Insertion = struct {
    leading: u32,
    offset: u32,
};

pub const Symbol = union(enum) {
    bound: u32,
    insert: Insertion,
};

pub const Section = enum(u8) {
    future,
    standard_library,
    third_party,
    first_party,
    local_folder,
};

pub const Block = struct {
    span: Span,
    statement_first: u32,
    statement_last: u32,
};

pub const Target = struct {
    member: []const u8,
    module: []const u8,
};

const MemberType = enum(u8) {
    star,
    constant,
    class,
    variable,
};

const Action = enum {
    off,
    on,
    skip,
    skip_file,
    split,
};

const ActionSpelling = struct {
    action: Action,
    text: []const u8,
};

const Actions = struct {
    cursor: u32 = 0,
    index: *const Index,
    off: bool = false,
    source: []const u8,
    split: bool = false,
    tokens: []const Token,

    fn advance(actions: *Actions, offset: u32) void {
        assert(actions.cursor <= actions.tokens.len);
        assert(offset <= actions.source.len);

        for (actions.tokens[actions.cursor..]) |token| {
            if (token.offset >= offset) break;

            actions.cursor += 1;

            const action = action_of(actions.source, token) orelse continue;

            switch (action) {
                .off => actions.off = true,
                .on => actions.off = false,
                .skip, .skip_file => {},
                .split => actions.split = true,
            }
        }
    }

    fn excludes(actions: *const Actions, offset: u32) bool {
        assert(actions.cursor <= actions.tokens.len);
        assert(offset <= actions.source.len);

        if (actions.off) return true;

        const line = actions.index.line_of(offset);

        for (actions.tokens[actions.cursor..]) |token| {
            if (actions.index.line_of(token.offset) != line) break;

            const action = action_of(actions.source, token) orelse continue;

            return action == .skip;
        }

        return false;
    }

    fn split_take(actions: *Actions) bool {
        assert(actions.cursor <= actions.tokens.len);

        const split = actions.split;

        actions.split = false;

        return split;
    }
};

const CommentKind = enum(u8) {
    close,
    member_atop,
    member_dangling,
    member_inline,
    open,
    statement_atop,
};

const Comment = struct {
    kind: CommentKind,
    owner: u16,
    span: Span,
};

const LineExtent = struct {
    column: u32 = 0,
    width: u32 = 0,

    fn comments_add(
        extent: *LineExtent,
        context: *const RenderContext,
        owners: *const OwnerSet,
        kind: CommentKind,
    ) void {
        assert(context.comments.len <= comment_count_max);
        assert(kind != .statement_atop);

        for (context.comments) |comment| {
            if (comment.kind != kind) continue;
            if (!owners.isSet(comment.owner)) continue;

            const counted = comment_counted(comment.span.text(context.source));
            if (counted.len == 0) continue;

            extent.spaces_add(2);
            extent.text_add(counted);
        }
    }

    fn spaces_add(extent: *LineExtent, count: u32) void {
        assert(extent.column <= std.math.maxInt(u32) - count);
        assert(extent.width <= std.math.maxInt(u32) - count);

        extent.column += count;
        extent.width += count;
    }

    fn text_add(extent: *LineExtent, text: []const u8) void {
        assert(text.len <= std.math.maxInt(u32));

        var offset: u32 = 0;

        for (0..text.len) |_| {
            if (offset >= text.len) break;

            const malformed: unicode.Scalar = .{ .value = replacement, .width = 1 };
            const scalar = unicode.decode(text, offset) orelse malformed;

            offset += scalar.width;

            if (scalar.value == '\t') {
                extent.spaces_add(tab_columns - extent.column % tab_columns);

                continue;
            }

            extent.column += 1;
            extent.width += unicode.columns_of(scalar.value);
        }

        assert(offset == text.len);
    }
};

const OwnerSet = std.StaticBitSet(import_count_max);

const CommentPool = struct {
    count: u32 = 0,
    items: [comment_count_max]Comment = @splat(comment_empty),

    fn push(pool: *CommentPool, comment: Comment) Error!void {
        assert(pool.count <= comment_count_max);
        assert(comment.span.length > 0);

        if (pool.count == comment_count_max) return error.Refused;

        pool.items[pool.count] = comment;
        pool.count += 1;
    }

    fn remap(pool: *CommentPool, options: struct { from_owner: u16, to_owner: u16 }) void {
        assert(pool.count <= comment_count_max);
        assert(options.from_owner != options.to_owner);

        for (pool.items[0..pool.count]) |*comment| {
            if (comment.owner == options.from_owner) comment.owner = options.to_owner;
        }
    }

    fn slice(pool: *const CommentPool) []const Comment {
        assert(pool.count <= comment_count_max);

        return pool.items[0..pool.count];
    }
};

const CollectState = struct {
    comments: *CommentPool,
    options: *const Options,
    row_count: u32,
    rows: *[import_count_max]Row,
    token_cursor: u32,
};

const Header = struct {
    level: u32,
    module: Span,
};

const ImportPath = struct {
    member: Span,
    module: Span,
};

const Parens = struct {
    close: u32,
    open: u32,
};

const RenderContext = struct {
    comments: []const Comment,
    line_width: u32,
    source: []const u8,
    style: Style,
};

const Row = struct {
    as_name: Span,
    from: bool,
    id: u16,
    level: u32,
    module: Span,
    name: Span,
    section: Section,
    trailing_comma: bool,
};

const RowPair = struct {
    left: *const Row,
    right: *const Row,
};

const StatementAliases = struct {
    nodes: []const u32,
    rows: []const Row,
};

const StatementRange = struct {
    first: u32,
    last: u32,
};

const TextPair = struct {
    left: []const u8,
    right: []const u8,
};

const TokenRange = struct {
    end: u32,
    start: u32,
};

const action_spellings = [_]ActionSpelling{
    .{ .action = .off, .text = "# isort: off" },
    .{ .action = .off, .text = "# ruff: isort: off" },
    .{ .action = .on, .text = "# isort: on" },
    .{ .action = .on, .text = "# ruff: isort: on" },
    .{ .action = .skip_file, .text = "# isort: skip_file" },
    .{ .action = .skip_file, .text = "# isort:skip_file" },
    .{ .action = .skip_file, .text = "# ruff: isort: skip_file" },
    .{ .action = .skip_file, .text = "# ruff: isort:skip_file" },
    .{ .action = .split, .text = "# isort: split" },
    .{ .action = .split, .text = "# ruff: isort: split" },
};

const skip_spellings = [_][]const u8{ "isort: skip", "isort:skip" };
const replacement = std.unicode.replacement_character;
const tab_columns: u32 = 4;
const whitespace = " \t\r\n\x0b\x0c";
const comment_count_max: u32 = 1 << 9;
pub const import_count_max: u32 = 1 << 8;
const comment_empty: Comment = .{ .kind = .statement_atop, .owner = 0, .span = .empty };

const row_empty: Row = .{
    .as_name = .empty,
    .from = false,
    .id = 0,
    .level = 0,
    .module = .empty,
    .name = .empty,
    .section = .third_party,
    .trailing_comma = false,
};

comptime {
    assert(import_count_max <= std.math.maxInt(u16));
}

pub fn insertion_point(tokens: []const Token, tree: *const Tree, index: *const Index) Insertion {
    assert(tokens.len <= std.math.maxInt(u32));

    if (tree.count() == 0) return .{ .leading = 0, .offset = 0 };

    var import_last: ?u32 = null;
    var child = tree.child_first_of(0);

    for (0..tree.count()) |_| {
        const node = child orelse break;
        const imports = is_import(tree.kind_at(node));

        if (!imports) {
            if (import_last != null) break;
            if (!is_docstring(tokens, tree, node)) break;
        }

        if (imports) import_last = node;

        child = tree.sibling_next_of(node);
    }

    if (import_last) |node| {
        assert(is_import(tree.kind_at(node)));

        return .{ .leading = 0, .offset = after_line_of(tree, tokens, index, node) };
    }

    const head = tree.child_first_of(0) orelse return .{ .leading = 0, .offset = 0 };

    if (is_docstring(tokens, tree, head)) {
        return .{ .leading = 1, .offset = after_line_of(tree, tokens, index, head) };
    }

    return .{ .leading = 0, .offset = 0 };
}

pub fn symbol_of(
    parsed: *const Parsed,
    semantic: *const Semantic,
    target: *const Target,
    out: *ArrayType(Span),
) error{Overflow}!Symbol {
    assert(target.module.len > 0);
    assert(target.member.len > 0);

    out.clear();

    const bindings = semantic.binding_slice();
    var iterator = semantic.bindings_of(0);

    for (0..bindings.len + 1) |_| {
        const binding = iterator.next() orelse break;
        const held = bindings[binding];
        if (!held.kind.imports()) continue;

        const path = import_path_of(parsed, held.node, target) orelse continue;

        if (out.unused_capacity() < 2) return error.Overflow;

        out.push(path.module);
        out.push(path.member);

        return .{ .bound = binding };
    }

    assert(out.empty());

    return .{ .insert = insertion_point(parsed.tokens, parsed.tree, parsed.index) };
}

pub fn blocks(parsed: *const Parsed, out: *ArrayType(Block)) error{Overflow}!void {
    out.clear();

    const index = parsed.index;
    const tokens = parsed.tokens;
    const tree = parsed.tree;

    assert(out.empty());
    assert(tokens.len <= std.math.maxInt(u32));

    if (tree.count() == 0) return;
    if (skips_file(parsed)) return;

    var actions: Actions = .{ .index = index, .source = parsed.source, .tokens = tokens };
    var statement_first: ?u32 = null;
    var statement_last: u32 = 0;
    var child = tree.child_first_of(0);

    for (0..tree.count()) |_| {
        const node = child orelse break;

        child = tree.sibling_next_of(node);

        const offset = tree.at(node).span(Token, tokens).offset;

        actions.advance(offset);

        const split = actions.split_take();
        const excluded = actions.excludes(offset);
        const sortable = if (excluded) false else is_import(tree.kind_at(node));
        const ends = if (sortable) split else true;

        if (ends) {
            if (statement_first) |head| {
                const range: StatementRange = .{ .first = head, .last = statement_last };

                try push_block(tokens, tree, index, range, out);
            }

            statement_first = null;
        }

        if (sortable) {
            if (statement_first == null) statement_first = node;

            statement_last = node;
        }
    }

    assert(child == null);

    const head = statement_first orelse return;
    const range: StatementRange = .{ .first = head, .last = statement_last };

    try push_block(tokens, tree, index, range, out);
}

pub fn sort(
    parsed: *const Parsed,
    block: *const Block,
    options: *const Options,
    out: *Buffer,
) Error!void {
    assert(options.line_width > 0);
    assert(block.span.end() <= parsed.source.len);
    assert(options.modules_first_party.len <= std.math.maxInt(u32));
    assert(options.style.line_ending.bytes().len > 0);

    out.clear();
    errdefer out.clear();

    if (shares_a_line(parsed, block)) return error.Refused;

    var rows: [import_count_max]Row = @splat(row_empty);
    var comments: CommentPool = .{};
    const row_count = try collect_rows(parsed, block, options, &rows, &comments);

    sorting.unstable(Row, rows[0..row_count], []const u8, parsed.source, row_less);

    const kept = deduplicated(parsed.source, rows[0..row_count], &comments);

    assert(kept <= row_count);

    const context: RenderContext = .{
        .comments = comments.slice(),
        .line_width = options.line_width,
        .source = parsed.source,
        .style = options.style,
    };

    try render_rows(&context, rows[0..kept], out);

    const blanks = trailing_blanks_after(parsed, block, options.stub);

    for (0..blanks) |_| {
        try out.push(options.style.line_ending.bytes());
    }
}

fn comment_counted(comment: []const u8) []const u8 {
    assert(comment.len > 0);
    assert(comment.len <= std.math.maxInt(u32));

    const offset = pragma.trailing_offset(comment) orelse return comment;

    return std.mem.trimEnd(u8, comment[0..offset], whitespace);
}

fn action_of(source: []const u8, token: Token) ?Action {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (token.kind != .comment) return null;

    const text = std.mem.trimEnd(u8, token.text(source), whitespace);

    for (action_spellings) |spelling| {
        if (std.mem.eql(u8, text, spelling.text)) return spelling.action;
    }

    for (skip_spellings) |spelling| {
        if (std.mem.find(u8, text, spelling) != null) return .skip;
    }

    return null;
}

fn skips_file(parsed: *const Parsed) bool {
    assert(parsed.source.len <= std.math.maxInt(u32));
    assert(parsed.tokens.len <= std.math.maxInt(u32));

    for (parsed.tokens) |token| {
        const action = action_of(parsed.source, token) orelse continue;
        if (action == .skip_file) return true;
    }

    return false;
}

fn is_import(kind: Kind) bool {
    if (!kind.is_node()) return false;

    const result = kind == .import or kind == .import_from;

    if (kind == .alias) assert(!result);

    return result;
}

fn is_docstring(tokens: []const Token, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));

    if (tree.kind_at(node) != .expr) return false;

    const child = tree.child_first_of(node) orelse return false;

    assert(child > node);

    if (tree.kind_at(child) != .constant) return false;

    const held = tree.at(child);
    if (held.token_end <= held.token_start) return false;
    return tokens[held.token_start].exact_kind(Kind) == .string_plain;
}

fn after_line_of(tree: *const Tree, tokens: []const Token, index: *const Index, node: u32) u32 {
    assert(node < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));

    const held = tree.at(node);
    const span = held.span(Token, tokens);
    const line = index.line_of(span.end() -| 1);

    if (line + 1 < index.count()) {
        const start = index.line_start(line + 1);

        assert(start >= span.end());

        return start;
    }

    var end = span.end();

    for (tokens[held.token_end..]) |token| {
        if (token.kind == .newline) break;
        if (index.line_of(token.offset) != line) break;

        end = @max(end, token.end());
    }

    assert(end >= span.end());

    return end;
}

fn shares_a_line(parsed: *const Parsed, block: *const Block) bool {
    const head = parsed.tree.at(block.statement_first).span(Token, parsed.tokens);
    const tail = parsed.tree.at(block.statement_last).span(Token, parsed.tokens);
    const line_start = parsed.index.line_start(parsed.index.line_of(head.offset));

    const line_end = after_line_of(
        parsed.tree,
        parsed.tokens,
        parsed.index,
        block.statement_last,
    );

    assert(line_start <= head.offset);
    assert(tail.end() <= line_end);

    if (!is_blank(parsed.source[line_start..head.offset])) return true;
    return !is_blank_or_comment(parsed.source[tail.end()..line_end]);
}

fn is_blank(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        const blank = switch (byte) {
            '\t', '\n', '\r', ' ' => true,
            else => false,
        };

        if (!blank) return false;
    }

    return true;
}

fn is_blank_or_comment(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        switch (byte) {
            '\t', '\n', '\r', ' ' => {},
            '#' => return true,
            else => return false,
        }
    }

    return true;
}

fn import_path_of(parsed: *const Parsed, alias: u32, target: *const Target) ?ImportPath {
    assert(alias < parsed.tree.count());
    assert(target.module.len <= std.math.maxInt(u32));
    assert(target.member.len <= std.math.maxInt(u32));

    const parent = parsed.tree.parent_of(alias) orelse return null;
    const path = path_of_alias(parsed, alias);

    assert(parent < alias);
    assert(path.end() <= parsed.source.len);

    if (parsed.tree.kind_at(parent) == .import_from) {
        const header = header_of(parsed, parent);
        if (header.level != 0) return null;
        if (!std.mem.eql(u8, header.module.text(parsed.source), target.module)) return null;
        if (!std.mem.eql(u8, path.text(parsed.source), target.member)) return null;
        return .{ .member = path, .module = header.module };
    }

    const text = path.text(parsed.source);
    if (text.len != target.module.len + target.member.len + 1) return null;
    if (!std.mem.startsWith(u8, text, target.module)) return null;
    if (text[target.module.len] != '.') return null;
    if (!std.mem.eql(u8, text[target.module.len + 1 ..], target.member)) return null;

    const module_length: u32 = @intCast(target.module.len);

    return .{
        .member = .{
            .offset = path.offset + module_length + 1,
            .length = @intCast(target.member.len),
        },
        .module = .{ .offset = path.offset, .length = module_length },
    };
}

fn trim_significant(tokens: []const Token, range: TokenRange) TokenRange {
    assert(range.start <= range.end);
    assert(range.end <= tokens.len);

    var start = range.start;
    var end = range.end;

    while (start < end) {
        if (Token.is_significant(tokens[start].kind)) break;

        start += 1;
    }

    while (end > start) {
        if (Token.is_significant(tokens[end - 1].kind)) break;

        end -= 1;
    }

    assert(start <= end);

    return .{ .end = end, .start = start };
}

fn path_of_alias(parsed: *const Parsed, alias: u32) Span {
    assert(alias < std.math.maxInt(u32));

    const held = parsed.tree.at(alias);
    var end = held.token_end;

    assert(held.token_start <= held.token_end);

    for (held.token_start..held.token_end) |position| {
        const token = parsed.tokens[position];
        if (!Token.is_significant(token.kind)) continue;

        if (std.mem.eql(u8, token.text(parsed.source), "as")) {
            end = @intCast(position);

            break;
        }
    }

    const trimmed = trim_significant(parsed.tokens, .{ .end = end, .start = held.token_start });

    assert(trimmed.end <= held.token_end);

    return span_over(parsed.tokens, trimmed);
}

fn header_of(parsed: *const Parsed, statement: u32) Header {
    assert(statement < std.math.maxInt(u32));

    const held = parsed.tree.at(statement);
    var level: u32 = 0;
    var start = held.token_start + 1;
    var end = start;
    var started = false;

    assert(held.token_start < held.token_end);

    for (held.token_start..held.token_end) |position| {
        const token = parsed.tokens[position];
        if (!Token.is_significant(token.kind)) continue;

        const text = token.text(parsed.source);

        if (!started) {
            if (std.mem.eql(u8, text, "from")) {
                started = true;
                start = @intCast(position + 1);
                end = start;
            }

            continue;
        }

        const dots = std.mem.eql(u8, text, ".") or std.mem.eql(u8, text, "...");

        if (std.mem.eql(u8, text, "import")) break;

        if (dots) {
            if (end == start) {
                level += @intCast(text.len);
                start = @intCast(position + 1);
                end = start;

                continue;
            }
        }

        end = @intCast(position + 1);
    }

    assert(start <= end);

    return .{ .level = level, .module = span_over(parsed.tokens, .{ .end = end, .start = start }) };
}

fn has_trailing_comma(parsed: *const Parsed, statement: u32) bool {
    assert(statement < std.math.maxInt(u32));

    const held = parsed.tree.at(statement);
    var found_close = false;

    assert(held.token_start <= held.token_end);
    assert(held.token_end <= parsed.tokens.len);

    for (0..held.token_end - held.token_start) |step| {
        const position = held.token_end - 1 - @as(u32, @intCast(step));
        const token = parsed.tokens[position];
        if (!Token.is_significant(token.kind)) continue;

        if (!found_close) {
            if (!token.is_punctuation(.paren_close)) return false;

            found_close = true;

            continue;
        }

        return token.is_punctuation(.comma);
    }

    return false;
}

fn span_over(tokens: []const Token, range: TokenRange) Span {
    assert(range.start < tokens.len);
    assert(range.end < std.math.maxInt(u32));

    if (range.end <= range.start) return .empty;

    assert(range.end <= tokens.len);

    const offset = tokens[range.start].offset;
    const stop = tokens[range.end - 1].end();

    assert(stop >= offset);

    return .{ .offset = offset, .length = stop - offset };
}

fn push_block(
    tokens: []const Token,
    tree: *const Tree,
    index: *const Index,
    range: StatementRange,
    out: *ArrayType(Block),
) error{Overflow}!void {
    assert(range.first <= range.last);
    assert(tokens.len <= std.math.maxInt(u32));

    const head = tree.at(range.first).span(Token, tokens);
    const start = index.line_start(index.line_of(head.offset));
    const after = after_line_of(tree, tokens, index, range.last);

    const end = block_end_of(tree, tokens, index, .{
        .after = after,
        .statement_last = range.last,
    });

    assert(start <= end);
    assert(end >= after);

    if (out.full()) return error.Overflow;

    out.push(.{
        .span = .{ .offset = start, .length = end - start },
        .statement_first = range.first,
        .statement_last = range.last,
    });
}

fn block_end_of(
    tree: *const Tree,
    tokens: []const Token,
    index: *const Index,
    options: struct { after: u32, statement_last: u32 },
) u32 {
    assert(options.statement_last < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));

    const next = tree.sibling_next_of(options.statement_last) orelse return options.after;
    const node_last = tree.at(options.statement_last);
    const node_next = tree.at(next);

    assert(node_last.token_end <= node_next.token_start);
    assert(node_next.token_start < tokens.len);

    for (tokens[node_last.token_end .. node_next.token_start + 1]) |token| {
        if (token.offset < options.after) continue;
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;

        const line_start = index.line_start(index.line_of(token.offset));

        assert(line_start >= options.after);

        return line_start;
    }

    return options.after;
}

fn trailing_blanks_after(parsed: *const Parsed, block: *const Block, stub: bool) u32 {
    assert(block.statement_last < parsed.tree.count());
    assert(block.span.end() <= parsed.source.len);

    const next = parsed.tree.sibling_next_of(block.statement_last) orelse return 0;

    if (!is_definition_statement(parsed.tree.kind_at(next))) return 1;
    if (stub) return 1;

    const node_last = parsed.tree.at(block.statement_last);
    const node_next = parsed.tree.at(next);
    var line_previous: ?u32 = null;

    assert(node_last.token_end <= node_next.token_start);
    assert(node_next.token_start < parsed.tokens.len);

    for (parsed.tokens[node_last.token_end .. node_next.token_start + 1]) |token| {
        if (token.offset < block.span.end()) continue;
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;

        if (line_previous) |held| {
            const line = parsed.index.line_of(token.offset);
            if (line > held + 1) return 1;
        }

        line_previous = parsed.index.line_of(token.end() - 1);
    }

    return 2;
}

fn is_definition_statement(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .async_function_def, .class_def, .decorator, .function_def => true,
        else => false,
    };
}

fn collect_rows(
    parsed: *const Parsed,
    block: *const Block,
    options: *const Options,
    rows: *[import_count_max]Row,
    comments: *CommentPool,
) Error!u32 {
    assert(options.modules_first_party.len <= std.math.maxInt(u32));
    assert(block.statement_first <= block.statement_last);

    var state: CollectState = .{
        .comments = comments,
        .options = options,
        .row_count = 0,
        .rows = rows,
        .token_cursor = parsed.tree.at(block.statement_first).token_start,
    };

    var alias_nodes: [import_count_max]u32 = @splat(0);
    var statement = block.statement_first;

    for (0..parsed.tree.count() + 1) |_| {
        assert(statement <= block.statement_last);
        assert(is_import(parsed.tree.kind_at(statement)));

        const header: Header = if (parsed.tree.kind_at(statement) == .import_from)
            header_of(parsed, statement)
        else
            .{ .level = 0, .module = .empty };

        const count_before = state.row_count;
        const added_count = try statement_rows(parsed, statement, header, &state, &alias_nodes);

        const aliases: StatementAliases = .{
            .nodes = alias_nodes[0..added_count],
            .rows = state.rows[count_before..state.row_count],
        };

        try collect_statement_comments(parsed, statement, &aliases, &state);

        if (statement == block.statement_last) return state.row_count;

        statement = parsed.tree.sibling_next_of(statement) orelse return state.row_count;
    }

    unreachable;
}

fn statement_rows(
    parsed: *const Parsed,
    statement: u32,
    header: Header,
    state: *CollectState,
    alias_nodes: *[import_count_max]u32,
) Error!u32 {
    assert(statement < std.math.maxInt(u32));
    assert(state.options.modules_first_party.len <= std.math.maxInt(u32));
    assert(state.row_count <= import_count_max);

    const from = parsed.tree.kind_at(statement) == .import_from;
    const trailing_comma = from and has_trailing_comma(parsed, statement);
    const count_initial = state.row_count;
    var added_count: u32 = 0;
    var child = parsed.tree.child_first_of(statement);

    if (!from) assert(header.level == 0);

    for (0..parsed.tree.count()) |_| {
        const node = child orelse break;

        child = parsed.tree.sibling_next_of(node);

        if (parsed.tree.kind_at(node) != .alias) continue;
        if (state.row_count == import_count_max) return error.Refused;

        const path = path_of_alias(parsed, node);
        const module = if (from) header.module else path;
        const module_text = module.text(parsed.source);

        const section = section_of(
            module_text,
            header.level,
            state.options.modules_first_party,
            state.options.python_version,
        );

        state.rows[state.row_count] = .{
            .as_name = as_name_of(parsed, node),
            .from = from,
            .id = @intCast(state.row_count),
            .level = header.level,
            .module = module,
            .name = if (from) path else .empty,
            .section = section,
            .trailing_comma = false,
        };

        alias_nodes[added_count] = node;
        added_count += 1;
        state.row_count += 1;
    }

    if (trailing_comma) {
        apply_statement_trailing_comma(parsed.source, state.rows[count_initial..state.row_count]);
    }

    assert(state.row_count == count_initial + added_count);

    return added_count;
}

fn collect_statement_comments(
    parsed: *const Parsed,
    statement: u32,
    aliases: *const StatementAliases,
    state: *CollectState,
) Error!void {
    assert(statement < parsed.tree.count());
    assert(aliases.nodes.len == aliases.rows.len);

    const held = parsed.tree.at(statement);
    const end_line = statement_end_line(parsed, held);
    const scan_start = @max(state.token_cursor, held.token_start);

    const line_end = end_of_line_tokens(parsed, .{
        .line = end_line,
        .start = @max(scan_start, held.token_end),
    });

    if (aliases.rows.len == 0) {
        state.token_cursor = line_end;

        return;
    }

    const id_first = aliases.rows[0].id;

    if (state.token_cursor < held.token_start) {
        for (parsed.tokens[state.token_cursor..held.token_start]) |token| {
            if (token.kind != .comment) continue;

            try state.comments.push(.{
                .kind = .statement_atop,
                .owner = id_first,
                .span = token.span(),
            });
        }
    }

    state.token_cursor = line_end;

    if (scan_start >= line_end) return;

    const range: TokenRange = .{ .end = line_end, .start = scan_start };
    const from = parsed.tree.kind_at(statement) == .import_from;
    const star = from and is_star(parsed.source, &aliases.rows[0]);

    if (!from) return attach_plain_comments(parsed, range, id_first, state.comments);
    if (star) return attach_plain_comments(parsed, range, id_first, state.comments);

    if (parens_of(parsed, held)) |parens| {
        return attach_paren_comments(parsed, parens, range, aliases, state.comments);
    }

    try attach_bare_from_comments(parsed, held, range, aliases, state.comments);
}

fn statement_end_line(parsed: *const Parsed, held: Tree.Node) u32 {
    assert(held.token_start < held.token_end);
    assert(held.token_end <= parsed.tokens.len);

    for (0..held.token_end - held.token_start) |step| {
        const position = held.token_end - 1 - @as(u32, @intCast(step));
        const token = parsed.tokens[position];
        if (!Token.is_significant(token.kind)) continue;
        return parsed.index.line_of(token.end() -| 1);
    }

    return parsed.index.line_of(parsed.tokens[held.token_end - 1].end() -| 1);
}

fn end_of_line_tokens(parsed: *const Parsed, bounds: struct { line: u32, start: u32 }) u32 {
    assert(bounds.start <= parsed.tokens.len);
    assert(bounds.line < parsed.index.count());

    var position = bounds.start;

    while (position < parsed.tokens.len) : (position += 1) {
        const token = parsed.tokens[position];
        if (token.kind == .newline) break;
        if (parsed.index.line_of(token.offset) != bounds.line) break;
    }

    assert(position >= bounds.start);

    return position;
}

fn parens_of(parsed: *const Parsed, held: Tree.Node) ?Parens {
    assert(held.token_start < held.token_end);
    assert(held.token_end <= parsed.tokens.len);

    var open: ?u32 = null;
    var close: ?u32 = null;

    for (held.token_start..held.token_end) |position| {
        const token = parsed.tokens[position];

        if (token.is_punctuation(.paren_open)) {
            if (open == null) open = @intCast(position);
        } else if (token.is_punctuation(.paren_close)) {
            close = @intCast(position);
        } else {}
    }

    const open_position = open orelse return null;
    const close_position = close orelse return null;

    assert(open_position < close_position);

    return .{ .close = close_position, .open = open_position };
}

fn attach_plain_comments(
    parsed: *const Parsed,
    range: TokenRange,
    owner: u16,
    comments: *CommentPool,
) Error!void {
    assert(range.start <= range.end);
    assert(range.end <= parsed.tokens.len);
    assert(owner < import_count_max);

    for (parsed.tokens[range.start..range.end]) |token| {
        if (token.kind != .comment) continue;

        try comments.push(.{ .kind = .member_inline, .owner = owner, .span = token.span() });
    }
}

fn attach_bare_from_comments(
    parsed: *const Parsed,
    held: Tree.Node,
    range: TokenRange,
    aliases: *const StatementAliases,
    comments: *CommentPool,
) Error!void {
    assert(held.token_start < held.token_end);
    assert(range.start <= range.end);
    assert(aliases.rows.len > 0);

    const start_line = parsed.index.line_of(parsed.tokens[held.token_start].offset);
    const id_first = aliases.rows[0].id;

    for (parsed.tokens[range.start..range.end]) |token| {
        if (token.kind != .comment) continue;

        if (aliases.rows.len == 1) {
            try comments.push(.{
                .kind = .member_inline,
                .owner = id_first,
                .span = token.span(),
            });

            continue;
        }

        const line = parsed.index.line_of(token.offset);

        if (line == start_line) {
            try comments.push(.{ .kind = .open, .owner = id_first, .span = token.span() });

            continue;
        }

        if (alias_on_line(parsed, aliases, line)) |owner| {
            try comments.push(.{ .kind = .member_inline, .owner = owner, .span = token.span() });

            continue;
        }

        try comments.push(.{ .kind = .open, .owner = id_first, .span = token.span() });
    }
}

fn attach_paren_comments(
    parsed: *const Parsed,
    parens: Parens,
    range: TokenRange,
    aliases: *const StatementAliases,
    comments: *CommentPool,
) Error!void {
    assert(parens.open < parens.close);
    assert(range.start <= range.end);
    assert(range.end <= parsed.tokens.len);
    assert(aliases.rows.len > 0);

    const open_line = parsed.index.line_of(parsed.tokens[parens.open].offset);
    const close_line = parsed.index.line_of(parsed.tokens[parens.close].offset);
    const id_first = aliases.rows[0].id;

    for (range.start..range.end) |position| {
        const token = parsed.tokens[position];
        if (token.kind != .comment) continue;

        const index: u32 = @intCast(position);
        const line = parsed.index.line_of(token.offset);

        if (index > parens.close) {
            try attach_after_close(
                parsed,
                aliases,
                token.span(),
                open_line == close_line,
                close_line,
                comments,
            );

            continue;
        }

        if (line == open_line) {
            try comments.push(.{ .kind = .open, .owner = id_first, .span = token.span() });

            continue;
        }

        if (alias_on_line(parsed, aliases, line)) |owner| {
            try comments.push(.{ .kind = .member_inline, .owner = owner, .span = token.span() });

            continue;
        }

        if (alias_after_token(parsed, aliases, index)) |owner| {
            try comments.push(.{ .kind = .member_atop, .owner = owner, .span = token.span() });

            continue;
        }

        const id_last = aliases.rows[aliases.rows.len - 1].id;

        try comments.push(.{ .kind = .member_dangling, .owner = id_last, .span = token.span() });
    }
}

fn attach_after_close(
    parsed: *const Parsed,
    aliases: *const StatementAliases,
    span: Span,
    single_line: bool,
    close_line: u32,
    comments: *CommentPool,
) Error!void {
    assert(aliases.rows.len > 0);
    assert(span.length > 0);
    assert(close_line < parsed.index.count());

    const id_first = aliases.rows[0].id;

    if (single_line) {
        const kind: CommentKind = if (aliases.rows.len == 1) .member_inline else .open;

        return comments.push(.{ .kind = kind, .owner = id_first, .span = span });
    }

    if (alias_on_line(parsed, aliases, close_line)) |owner| {
        return comments.push(.{ .kind = .member_inline, .owner = owner, .span = span });
    }

    try comments.push(.{ .kind = .close, .owner = id_first, .span = span });
}

fn alias_on_line(parsed: *const Parsed, aliases: *const StatementAliases, line: u32) ?u16 {
    assert(aliases.nodes.len == aliases.rows.len);
    assert(line < parsed.index.count());

    for (aliases.nodes, aliases.rows) |node_id, row| {
        const span = parsed.tree.at(node_id).span(Token, parsed.tokens);
        const line_first = parsed.index.line_of(span.offset);
        const line_last = parsed.index.line_of(span.end() -| 1);

        if (line < line_first) continue;
        if (line <= line_last) return row.id;
    }

    return null;
}

fn alias_after_token(parsed: *const Parsed, aliases: *const StatementAliases, position: u32) ?u16 {
    assert(aliases.nodes.len == aliases.rows.len);
    assert(position < parsed.tokens.len);

    for (aliases.nodes, aliases.rows) |node_id, row| {
        if (parsed.tree.at(node_id).token_start > position) return row.id;
    }

    return null;
}

fn apply_statement_trailing_comma(source: []const u8, added: []Row) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(added.len <= import_count_max);

    var aliased_count: u32 = 0;
    var plain_distinct: u32 = 0;

    for (added, 0..) |row, index| {
        if (row.as_name.length > 0) {
            aliased_count += 1;

            continue;
        }

        if (!plain_seen_before(added[0..index], &.{
            .name = row.name.text(source),
            .source = source,
        })) {
            plain_distinct += 1;
        }
    }

    const plain_keeps = aliased_count == 0 or plain_distinct > 1;
    const alias_keeps = added.len == 1;

    for (added) |*row| {
        row.trailing_comma = if (row.as_name.length > 0) alias_keeps else plain_keeps;
    }
}

fn plain_seen_before(
    prior: []const Row,
    options: *const struct { name: []const u8, source: []const u8 },
) bool {
    assert(options.source.len <= std.math.maxInt(u32));
    assert(prior.len <= import_count_max);

    for (prior) |row| {
        if (row.as_name.length > 0) continue;
        if (std.mem.eql(u8, row.name.text(options.source), options.name)) return true;
    }

    return false;
}

fn as_name_of(parsed: *const Parsed, alias: u32) Span {
    assert(alias < std.math.maxInt(u32));

    const held = parsed.tree.at(alias);

    assert(held.kind == .alias);
    assert(held.token_start <= held.token_end);

    for (held.token_start..held.token_end) |position| {
        const token = parsed.tokens[position];
        if (!Token.is_significant(token.kind)) continue;
        if (!std.mem.eql(u8, token.text(parsed.source), "as")) continue;

        const trimmed = trim_significant(parsed.tokens, .{
            .end = held.token_end,
            .start = @as(u32, @intCast(position)) + 1,
        });

        return span_over(parsed.tokens, trimmed);
    }

    return .empty;
}

fn section_of(
    module: []const u8,
    level: u32,
    modules_first_party: []const []const u8,
    python_version: PythonVersion,
) Section {
    assert(module.len <= std.math.maxInt(u32));
    assert(modules_first_party.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, module, "__future__")) return .future;
    if (level > 0) return .local_folder;

    const head_length = std.mem.findScalar(u8, module, '.') orelse module.len;
    const head = module[0..head_length];

    assert(head.len <= module.len);

    for (modules_first_party) |party| {
        if (std.mem.eql(u8, party, head)) return .first_party;
    }

    if (stdlib.is_module(module, python_version)) return .standard_library;
    return .third_party;
}

fn row_less(source: []const u8, left: Row, right: Row) bool {
    assert(left.module.end() <= source.len);
    assert(right.module.end() <= source.len);

    return order_of(source, .{ .left = &left, .right = &right }) == .lt;
}

fn order_of(source: []const u8, pair: RowPair) Order {
    assert(pair.left.name.end() <= source.len);
    assert(pair.right.name.end() <= source.len);

    const left = pair.left;
    const right = pair.right;

    const modules: TextPair = .{
        .left = left.module.text(source),
        .right = right.module.text(source),
    };

    const names: TextPair = .{
        .left = left.name.text(source),
        .right = right.name.text(source),
    };

    const aliases: TextPair = .{
        .left = left.as_name.text(source),
        .right = right.as_name.text(source),
    };

    const left_type = @backingInt(member_type_of(names.left));
    const right_type = @backingInt(member_type_of(names.right));

    const from_order = if (left.section == .future)
        std.math.order(@intFromBool(right.from), @intFromBool(left.from))
    else
        std.math.order(@intFromBool(left.from), @intFromBool(right.from));

    const keys = [_]Order{
        std.math.order(@backingInt(left.section), @backingInt(right.section)),
        from_order,
        std.math.order(right.level, left.level),
        compare_natural(&modules, true),
        compare_natural(&modules, false),
        std.math.order(left_type, right_type),
        compare_natural(&names, true),
        compare_natural(&names, false),
        compare_natural(&aliases, false),
    };

    for (keys) |key| {
        if (key != .eq) return key;
    }

    return .eq;
}

fn member_type_of(name: []const u8) MemberType {
    assert(name.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, name, "*")) return .star;

    var has_upper = false;
    var has_lower = false;

    for (name) |byte| {
        if (std.ascii.isUpper(byte)) has_upper = true;
        if (std.ascii.isLower(byte)) has_lower = true;
    }

    if (name.len == 0) assert(!has_upper);
    if (name.len == 0) assert(!has_lower);

    if (name.len > 1) {
        if (has_upper) {
            if (!has_lower) return .constant;
        }
    }

    if (name.len > 0) {
        if (std.ascii.isUpper(name[0])) return .class;
    }

    return .variable;
}

fn compare_natural(pair: *const TextPair, ignore_case: bool) Order {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    const left = pair.left;
    const right = pair.right;
    var left_at: usize = 0;
    var right_at: usize = 0;

    for (0..@max(left.len, right.len) + 1) |_| {
        assert(left_at <= left.len);
        assert(right_at <= right.len);

        const exhausted = left_at >= left.len or right_at >= right.len;
        if (exhausted) return std.math.order(left.len -| left_at, right.len -| right_at);

        const one = left[left_at];
        const two = right[right_at];
        const digits = std.ascii.isDigit(one) and std.ascii.isDigit(two);

        if (digits) {
            const left_run = digit_run(left, left_at);
            const right_run = digit_run(right, right_at);

            const run_pair: TextPair = .{
                .left = left[left_at..left_run],
                .right = right[right_at..right_run],
            };

            const held = compare_digit_runs(&run_pair);
            if (held != .eq) return held;

            left_at = left_run;
            right_at = right_run;

            continue;
        }

        const held = if (ignore_case)
            std.math.order(std.ascii.toLower(one), std.ascii.toLower(two))
        else
            std.math.order(one, two);

        if (held != .eq) return held;

        left_at += 1;
        right_at += 1;
    }

    unreachable;
}

fn digit_run(bytes: []const u8, start: usize) usize {
    assert(start < bytes.len);

    var end = start;

    while (end < bytes.len) : (end += 1) {
        assert(end >= start);

        if (!std.ascii.isDigit(bytes[end])) break;
    }

    assert(end > start);

    return end;
}

fn compare_digit_runs(pair: *const TextPair) Order {
    assert(pair.left.len > 0);
    assert(pair.right.len > 0);

    const zero_led = pair.left[0] == '0' or pair.right[0] == '0';
    if (zero_led) return std.mem.order(u8, pair.left, pair.right);

    const by_length = std.math.order(pair.left.len, pair.right.len);
    if (by_length != .eq) return by_length;
    return std.mem.order(u8, pair.left, pair.right);
}

fn deduplicated(source: []const u8, rows: []Row, comments: *CommentPool) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(rows.len <= std.math.maxInt(u32));

    var kept: u32 = 0;

    for (0..rows.len) |index| {
        if (kept > 0) {
            if (same_row(source, .{ .left = &rows[kept - 1], .right = &rows[index] })) {
                rows[kept - 1].trailing_comma = rows[kept - 1].trailing_comma or
                    rows[index].trailing_comma;

                comments.remap(.{ .from_owner = rows[index].id, .to_owner = rows[kept - 1].id });

                continue;
            }
        }

        rows[kept] = rows[index];
        kept += 1;
    }

    assert(kept <= rows.len);
    if (rows.len > 0) assert(kept > 0);

    return kept;
}

fn same_row(source: []const u8, pair: RowPair) bool {
    assert(pair.left.module.end() <= source.len);
    assert(pair.right.module.end() <= source.len);

    const left = pair.left;
    const right = pair.right;

    if (left.from != right.from) return false;
    if (left.level != right.level) return false;
    if (!std.mem.eql(u8, left.module.text(source), right.module.text(source))) return false;
    if (!std.mem.eql(u8, left.name.text(source), right.name.text(source))) return false;
    return std.mem.eql(u8, left.as_name.text(source), right.as_name.text(source));
}

fn is_star(source: []const u8, row: *const Row) bool {
    assert(row.name.end() <= source.len);

    if (!row.from) return false;
    return std.mem.eql(u8, row.name.text(source), "*");
}

fn owner_set_of(rows: []const Row) OwnerSet {
    assert(rows.len > 0);
    assert(rows.len <= import_count_max);

    var owners: OwnerSet = .empty;

    for (rows) |row| {
        owners.set(row.id);
    }

    return owners;
}

fn has_member_comment(comments: []const Comment, owners: *const OwnerSet) bool {
    assert(comments.len <= comment_count_max);

    for (comments) |comment| {
        if (!owners.isSet(comment.owner)) continue;

        const member = switch (comment.kind) {
            .member_atop, .member_dangling, .member_inline => true,
            .close, .open, .statement_atop => false,
        };

        if (member) return true;
    }

    return false;
}

fn render_rows(
    context: *const RenderContext,
    rows: []const Row,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(context.source.len <= std.math.maxInt(u32));
    assert(rows.len <= std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);
    assert(context.line_width > 0);

    const ending = context.style.line_ending.bytes();
    var section: ?Section = null;
    var at_section_start = true;
    var index: usize = 0;

    for (0..rows.len) |_| {
        if (index == rows.len) break;

        const row = rows[index];

        if (section) |held| {
            if (held != row.section) {
                try out.push(ending);
                at_section_start = true;
            }
        }

        section = row.section;

        if (!row.from) {
            try render_plain(context, &row, &at_section_start, out);
            index += 1;

            continue;
        }

        const end = group_end(context.source, rows, index);

        try render_group(context, rows[index..end], &at_section_start, out);
        index = end;
    }

    assert(index == rows.len);
}

fn group_end(source: []const u8, rows: []const Row, start: usize) usize {
    assert(start < rows.len);
    assert(source.len <= std.math.maxInt(u32));

    const head = rows[start];
    var end = start + 1;

    while (end < rows.len) : (end += 1) {
        const row = rows[end];
        if (!row.from) break;
        if (row.level != head.level) break;
        if (!std.mem.eql(u8, row.module.text(source), head.module.text(source))) break;
    }

    assert(end > start);

    return end;
}

fn render_plain(
    context: *const RenderContext,
    row: *const Row,
    at_section_start: *bool,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(!row.from);
    assert(context.style.line_ending.bytes().len > 0);
    assert(context.source.len <= std.math.maxInt(u32));

    var owners: OwnerSet = .empty;

    owners.set(row.id);

    try write_statement_atop(context, &owners, at_section_start, out);
    try out.push("import ");
    try out.push(row.module.text(context.source));

    if (row.as_name.length > 0) {
        try out.push(" as ");
        try out.push(row.as_name.text(context.source));
    }

    try write_inline_comments(context, &owners, .member_inline, out);
    try out.push(context.style.line_ending.bytes());
}

fn render_star(
    context: *const RenderContext,
    row: *const Row,
    at_section_start: *bool,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(is_star(context.source, row));
    assert(context.style.line_ending.bytes().len > 0);

    var owners: OwnerSet = .empty;

    owners.set(row.id);

    try write_statement_atop(context, &owners, at_section_start, out);
    try write_head(context.source, row, out);
    try out.push("*");
    try write_inline_comments(context, &owners, .member_inline, out);
    try out.push(context.style.line_ending.bytes());
}

fn render_group(
    context: *const RenderContext,
    rows: []const Row,
    at_section_start: *bool,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(rows.len > 0);
    assert(rows.len <= import_count_max);
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.line_width < std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);

    var plain: [import_count_max]Row = @splat(row_empty);
    var plain_count: usize = 0;

    for (rows) |*row| {
        if (row.as_name.length > 0) continue;
        if (is_star(context.source, row)) continue;

        plain[plain_count] = row.*;
        plain_count += 1;
    }

    assert(plain_count <= rows.len);

    var plain_emitted = false;

    for (rows) |*row| {
        if (is_star(context.source, row)) {
            try render_star(context, row, at_section_start, out);

            continue;
        }

        if (row.as_name.length > 0) {
            try render_names(context, row[0..1], at_section_start, out);

            continue;
        }

        if (plain_emitted) continue;

        try render_names(context, plain[0..plain_count], at_section_start, out);
        plain_emitted = true;
    }
}

fn render_names(
    context: *const RenderContext,
    rows: []const Row,
    at_section_start: *bool,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(rows.len > 0);
    assert(context.line_width > 0);
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);

    const owners = owner_set_of(rows);

    try write_statement_atop(context, &owners, at_section_start, out);

    var exploded = false;

    for (rows) |row| {
        if (row.trailing_comma) exploded = true;
    }

    if (!exploded) {
        const member_commented = rows.len > 1 and has_member_comment(context.comments, &owners);

        if (!member_commented) {
            if (flat_width(context, rows, &owners) <= context.line_width) {
                return render_flat(context, rows, &owners, out);
            }
        }
    }

    try render_wrapped(context, rows, &owners, out);
}

fn flat_width(context: *const RenderContext, rows: []const Row, owners: *const OwnerSet) u32 {
    assert(rows.len > 0);
    assert(context.source.len <= std.math.maxInt(u32));

    const head = rows[0];
    var extent: LineExtent = .{};

    extent.spaces_add(@as(u32, "from ".len) + head.level);
    extent.text_add(head.module.text(context.source));
    extent.spaces_add(" import ".len);

    for (rows, 0..) |*row, index| {
        if (index > 0) extent.spaces_add(", ".len);

        extent.text_add(row.name.text(context.source));

        if (row.as_name.length == 0) continue;

        extent.spaces_add(" as ".len);
        extent.text_add(row.as_name.text(context.source));
    }

    extent.comments_add(context, owners, .open);

    if (rows.len == 1) {
        extent.comments_add(context, owners, .member_atop);
        extent.comments_add(context, owners, .member_inline);
        extent.comments_add(context, owners, .member_dangling);
    }

    extent.comments_add(context, owners, .close);

    assert(extent.width >= "from  import ".len);

    return extent.width;
}

fn write_statement_atop(
    context: *const RenderContext,
    owners: *const OwnerSet,
    at_section_start: *bool,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);

    const ending = context.style.line_ending.bytes();
    var emitted = false;

    for (context.comments) |comment| {
        if (comment.kind != .statement_atop) continue;
        if (!owners.isSet(comment.owner)) continue;

        if (!emitted) {
            if (!at_section_start.*) try out.push(ending);
        }

        try out.push(comment.span.text(context.source));
        try out.push(ending);
        emitted = true;
    }

    at_section_start.* = false;
}

fn write_inline_comments(
    context: *const RenderContext,
    owners: *const OwnerSet,
    kind: CommentKind,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(context.comments.len <= comment_count_max);
    assert(kind != .statement_atop);

    for (context.comments) |comment| {
        if (comment.kind != kind) continue;
        if (!owners.isSet(comment.owner)) continue;

        try out.push("  ");
        try out.push(comment.span.text(context.source));
    }
}

fn write_member_lines(
    context: *const RenderContext,
    owner: u16,
    kind: CommentKind,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(context.comments.len <= comment_count_max);
    assert(kind == .member_atop or kind == .member_dangling);

    const ending = context.style.line_ending.bytes();

    for (context.comments) |comment| {
        if (comment.kind != kind) continue;
        if (comment.owner != owner) continue;

        try write_indent(context.source, context.style, out);
        try out.push(comment.span.text(context.source));
        try out.push(ending);
    }
}

fn write_head(source: []const u8, row: *const Row, out: *Buffer) Buffer.CapacityError!void {
    assert(row.from);
    assert(row.module.end() <= source.len);

    try out.push("from ");

    for (0..row.level) |_| {
        try out.push_byte('.');
    }

    try out.push(row.module.text(source));
    try out.push(" import ");
}

fn write_name(source: []const u8, row: *const Row, out: *Buffer) Buffer.CapacityError!void {
    assert(row.from);
    assert(row.name.end() <= source.len);

    try out.push(row.name.text(source));

    if (row.as_name.length == 0) return;

    try out.push(" as ");
    try out.push(row.as_name.text(source));
}

fn render_flat(
    context: *const RenderContext,
    rows: []const Row,
    owners: *const OwnerSet,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(rows.len > 0);
    assert(rows[0].from);
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);

    try write_head(context.source, &rows[0], out);

    for (rows, 0..) |*row, index| {
        if (index > 0) try out.push(", ");

        try write_name(context.source, row, out);
    }

    try write_inline_comments(context, owners, .open, out);

    if (rows.len == 1) {
        try write_inline_comments(context, owners, .member_atop, out);
        try write_inline_comments(context, owners, .member_inline, out);
        try write_inline_comments(context, owners, .member_dangling, out);
    }

    try write_inline_comments(context, owners, .close, out);
    try out.push(context.style.line_ending.bytes());
}

fn render_wrapped(
    context: *const RenderContext,
    rows: []const Row,
    owners: *const OwnerSet,
    out: *Buffer,
) Buffer.CapacityError!void {
    assert(rows.len > 0);
    assert(rows[0].from);
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.style.line_ending.bytes().len > 0);

    const ending = context.style.line_ending.bytes();

    try write_head(context.source, &rows[0], out);
    try out.push("(");
    try write_inline_comments(context, owners, .open, out);
    try out.push(ending);

    for (rows) |*row| {
        var single: OwnerSet = .empty;

        single.set(row.id);

        try write_member_lines(context, row.id, .member_atop, out);
        try write_indent(context.source, context.style, out);
        try write_name(context.source, row, out);
        try out.push(",");
        try write_inline_comments(context, &single, .member_inline, out);
        try out.push(ending);
        try write_member_lines(context, row.id, .member_dangling, out);
    }

    try out.push(")");
    try write_inline_comments(context, owners, .close, out);
    try out.push(ending);
}

fn write_indent(source: []const u8, style: Style, out: *Buffer) Buffer.CapacityError!void {
    assert(style.indent.end() <= source.len);

    if (style.indent.length > 0) return out.push(style.indent.text(source));
    if (style.indent_tabs) return out.push_byte('\t');

    for (0..style.indent_width) |_| {
        try out.push_byte(' ');
    }
}
