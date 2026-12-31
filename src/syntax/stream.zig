const std = @import("std");
const assert = std.debug.assert;
const Language = @import("language.zig").Language;
const Lexed = @import("testing/lexed.zig").Lexed;
const Span = @import("../stdx.zig").bounded.Span;
const Token = @import("token.zig");

pub const HintQuery = struct {
    hint: u32,
    offset: u32,
};

pub const InclusiveRange = struct {
    first: u32,
    last: u32,
};

pub const Range = struct {
    from: u32,
    until: u32,
};

pub const SpanRange = struct {
    start: u32,
    until: u32,
};

const Header = struct {
    first: u32,
    item_count: u32,
    second: ?u32,
};

const LabelCase = struct {
    label: ?[]const u8 = null,
    loop: []const u8 = "for",
    source: []const u8,
};

const HeaderScan = struct {
    first: ?u32 = null,
    item_count: u32 = 0,
    lambda_colon_count: u32 = 0,
    kind_after: ?Token.Kind = null,
    second: ?u32 = null,

    fn record(scan: *HeaderScan, cursor: u32, kind: Token.Kind) void {
        assert(cursor < std.math.maxInt(u32));
        if (scan.first) |previous| assert(cursor < previous);
        assert(kind != .comment);
        assert(kind != .newline);

        scan.second = scan.first;
        scan.first = cursor;
        scan.item_count += 1;
        scan.kind_after = kind;
    }
};

fn PredicatesType(comptime T: type) type {
    return struct {
        fn ends_before(offset: u32, item: T) bool {
            assert(item.end() >= item.offset);

            if (item.offset < offset) return true;
            if (item.offset > offset) return false;
            return item.end() == offset;
        }

        fn opens_before(offset: u32, item: T) bool {
            assert(item.end() >= item.offset);

            return item.offset < offset;
        }
    };
}

const HeaderStep = enum {
    accept,
    boundary,
    lambda_close,
    lambda_open,
    reject,
    skip,
};

const newline_window: u32 = 256;
const brace_scan_max: u32 = 4_096;

pub fn expression_start(tokens: []const Token, source: []const u8, index: u32) u32 {
    assert(index < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const line = line_start_of_token(tokens, source, index);
    var first = line;

    assert(line <= index);

    for (tokens[line..index], line..) |token, position| {
        if (token.is_punctuation(.assign)) first = @intCast(position + 1);
        if (token.is_punctuation(.assign_declare)) first = @intCast(position + 1);
    }

    assert(first >= line);
    assert(first <= index);
    if (first > line) assert(tokens[first - 1].kind == .punctuation);

    return first;
}

pub fn index_at(comptime T: type, items: []const T, offset: u32) ?u32 {
    comptime assert(@hasField(T, "offset"));
    assert(items.len <= std.math.maxInt(u32));
    assert(offset < std.math.maxInt(u32));

    const index = index_from(T, items, offset);

    assert(index <= items.len);

    if (index < items.len) {
        if (items[index].offset == offset) return index;
    }

    if (index < items.len) assert(items[index].offset > offset);

    return null;
}

pub fn index_from(comptime T: type, items: []const T, offset: u32) u32 {
    comptime assert(@hasField(T, "offset"));
    comptime assert(@hasDecl(T, "end"));
    assert(items.len <= std.math.maxInt(u32));

    const index = std.sort.partitionPoint(T, items, offset, PredicatesType(T).ends_before);

    assert(index <= items.len);
    if (index < items.len) assert(items[index].offset >= offset);
    if (index > 0) assert(items[index - 1].offset <= offset);

    return @intCast(index);
}

pub fn index_from_hint(comptime T: type, items: []const T, query: HintQuery) u32 {
    comptime assert(@hasField(T, "offset"));

    assert(query.hint <= items.len);
    if (query.hint > 0) assert(PredicatesType(T).ends_before(query.offset, items[query.hint - 1]));

    for (items[query.hint..], query.hint..) |item, index| {
        if (PredicatesType(T).ends_before(query.offset, item)) continue;

        assert(item.offset >= query.offset);

        return @intCast(index);
    }

    assert(items.len == 0 or PredicatesType(T).ends_before(query.offset, items[items.len - 1]));

    return @intCast(items.len);
}

pub fn index_touching(comptime T: type, items: []const T, offset: u32) ?u32 {
    comptime assert(@hasField(T, "offset"));
    assert(items.len <= std.math.maxInt(u32));

    const after = std.sort.partitionPoint(T, items, offset, PredicatesType(T).opens_before);

    assert(after <= items.len);
    if (after < items.len) assert(items[after].offset >= offset);
    if (after > 0) assert(items[after - 1].offset < offset);

    if (after > 0) {
        if (offset <= items[after - 1].end()) {
            assert(after - 1 < items.len);

            return @intCast(after - 1);
        }
    }

    if (after < items.len) {
        if (items[after].offset == offset) {
            assert(after < items.len);

            return @intCast(after);
        }
    }

    return null;
}

pub fn index_starting_from(comptime T: type, items: []const T, offset: u32) u32 {
    comptime assert(@hasField(T, "offset"));
    assert(items.len <= std.math.maxInt(u32));

    const index = std.sort.partitionPoint(T, items, offset, PredicatesType(T).opens_before);

    assert(index <= items.len);
    if (index < items.len) assert(items[index].offset >= offset);
    if (index > 0) assert(items[index - 1].offset < offset);

    return @intCast(index);
}

pub fn in_span(comptime T: type, items: []const T, within: Span) []const T {
    comptime assert(@hasField(T, "offset"));
    assert(items.len <= std.math.maxInt(u32));
    assert(within.length <= std.math.maxInt(u32) - within.offset);

    const first = index_from(T, items, within.offset);

    const reach = std.sort.partitionPoint(
        T,
        items,
        within.end(),
        PredicatesType(T).opens_before,
    );

    const last = @max(reach, first);

    assert(first <= last);
    assert(last <= items.len);
    assert(reach <= items.len);
    if (last > first) assert(items[first].offset >= within.offset);

    return items[first..last];
}

pub fn keyword_count(tokens: []const Token, keyword: Token.Keyword) u32 {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(keyword != .other);

    var count: u32 = 0;

    for (tokens) |token| {
        if (token.is_keyword(keyword)) count += 1;
    }

    assert(count <= tokens.len);

    return count;
}

pub fn label_start(tokens: []const Token, source: []const u8, index: u32) ?u32 {
    assert(index < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    if (index < 2) return null;

    const colon = index - 1;
    const label = index - 2;

    if (!tokens[colon].is_punctuation(.colon)) return null;
    if (tokens[label].kind != .identifier) return null;
    if (!preceded_on_line(tokens, source, label)) return null;
    if (names_a_field(tokens, source, index)) return null;
    if (colon_closes_a_case(tokens, source, label)) return null;
    assert(label < index);

    return label;
}

pub fn line_start_of_token(tokens: []const Token, source: []const u8, index: u32) u32 {
    assert(index < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    var first = index;

    while (first > 0) : (first -= 1) {
        if (!follows_on_the_line(tokens, source, first)) break;
    }

    assert(first <= index);
    if (first < index) assert(tokens[first].kind != .newline);

    return first;
}

pub fn shares_a_line(tokens: []const Token, source: []const u8) bool {
    assert(tokens.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    for (1..tokens.len) |index| {
        if (!follows_on_the_line(tokens, source, @intCast(index))) return false;
    }

    return true;
}

fn follows_on_the_line(tokens: []const Token, source: []const u8, index: u32) bool {
    assert(index > 0);
    assert(index < tokens.len);

    const previous = tokens[index - 1];

    switch (previous.kind) {
        .newline, .block_start, .block_end => return false,
        else => {},
    }

    const gap = previous.end();
    const current = tokens[index].offset;
    if (gap > current) return false;
    if (current > source.len) return false;
    return std.mem.findScalar(u8, source[gap..current], '\n') == null;
}

pub fn opens_a_statement(tokens: []const Token, index: u32) bool {
    assert(index <= tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    var offset = index;

    while (offset > 0) {
        offset -= 1;

        const token = tokens[offset];

        switch (token.kind) {
            .comment => continue,
            .block_end, .block_start, .newline => return true,
            .keyword => |keyword| switch (keyword) {
                .branch_else => return else_opens_a_statement(tokens, .{
                    .index = index,
                    .position = offset,
                }),
                .loop => return token.length == 2 and do_opens_a_statement(tokens, .{
                    .index = index,
                    .position = offset,
                }),
                else => return false,
            },
            .punctuation => |punctuation| switch (punctuation) {
                .semicolon => return true,
                .colon => return colon_opens_a_statement(tokens, .{
                    .colon = offset,
                    .index = index,
                }),
                .paren_close => return paren_opens_a_statement(tokens, .{
                    .close_paren = offset,
                    .index = index,
                }),
                .bracket_close => return asi_opens_a_statement(tokens, .{
                    .index = index,
                    .index_previous = offset,
                }),
                else => return false,
            },
            .identifier, .number, .string => return asi_opens_a_statement(tokens, .{
                .index = index,
                .index_previous = offset,
            }),
        }
    }

    assert(offset == 0);

    return true;
}

pub fn significant_next(tokens: []const Token, range: Range) ?u32 {
    assert(range.until <= tokens.len);
    assert(range.from < std.math.maxInt(u32));

    var index = range.from;

    while (index < range.until) : (index += 1) {
        if (Token.is_significant(tokens[index].kind)) return index;
    }

    return null;
}

pub fn significant_previous(tokens: []const Token, before: u32) ?u32 {
    assert(before <= tokens.len);

    var index = before;

    while (index > 0) {
        index -= 1;

        if (Token.is_significant(tokens[index].kind)) return index;
    }

    assert(index == 0);

    return null;
}

pub fn significant_previous_in_line(tokens: []const Token, before: u32) ?u32 {
    assert(before <= tokens.len);

    var index = before;

    while (index > 0) {
        index -= 1;

        switch (tokens[index].kind) {
            .block_end, .block_start, .newline => {},
            else => return index,
        }
    }

    assert(index == 0);

    return null;
}

pub fn span_of_range(tokens: []const Token, range: SpanRange) Span {
    assert(range.start < range.until);
    assert(range.until <= tokens.len);

    const opened = tokens[range.start].offset;
    const closed = tokens[range.until - 1].end();

    assert(closed >= opened);

    return Span.between(.{ .start = opened, .stop = closed });
}

pub fn statement_end(tokens: []const Token, start: u32) u32 {
    assert(start <= tokens.len);

    var offset = start;

    while (offset < tokens.len) : (offset += 1) {
        switch (tokens[offset].kind) {
            .newline, .block_start, .block_end => return offset,
            .punctuation => |punctuation| if (punctuation == .semicolon) return offset,
            else => {},
        }
    }

    assert(offset == tokens.len);

    return @intCast(tokens.len);
}

pub fn text_of_range(
    source: []const u8,
    tokens: []const Token,
    range: InclusiveRange,
) []const u8 {
    assert(range.first <= range.last);
    assert(range.last < tokens.len);

    const start = tokens[range.first].offset;
    const stop = tokens[range.last].end();

    assert(start <= stop);
    assert(stop <= source.len);

    return source[start..stop];
}

fn colon_header(tokens: []const Token, colon: u32) ?Header {
    assert(colon < tokens.len);
    assert(tokens[colon].length == 1);

    var cursor = colon;
    var depth: u32 = 0;
    var scan: HeaderScan = .{};

    while (cursor > 0) {
        cursor -= 1;

        const token = tokens[cursor];

        if (depth > 0) {
            if (is_brace_block(token)) return null;

            if (token.closes_a_group()) {
                depth += 1;

                continue;
            }

            if (!token.opens_a_group()) continue;

            depth -= 1;

            if (depth == 0) scan.record(cursor, token.kind);

            continue;
        }

        if (token.closes_a_group()) {
            if (token.is_punctuation(.paren_close)) {
                if (value_starts_after_paren(scan.kind_after)) return null;
            }

            depth = 1;

            continue;
        }

        if (token.opens_a_group()) return null;

        switch (colon_header_step(token, scan.lambda_colon_count)) {
            .accept => scan.record(cursor, token.kind),
            .boundary => break,
            .lambda_close => {
                scan.lambda_colon_count += 1;
                scan.record(cursor, token.kind);
            },
            .lambda_open => {
                scan.lambda_colon_count -= 1;
                scan.record(cursor, token.kind);
            },
            .reject => return null,
            .skip => {},
        }
    }

    if (depth != 0) return null;
    if (scan.lambda_colon_count != 0) return null;

    const head = scan.first orelse return null;

    assert(head < colon);
    assert(scan.item_count > 0);

    return .{ .first = head, .item_count = scan.item_count, .second = scan.second };
}

fn colon_header_step(token: Token, lambda_colon_count: u32) HeaderStep {
    assert(token.length <= std.math.maxInt(u32) - token.offset);
    assert(lambda_colon_count <= token.offset + token.length);

    const step: HeaderStep = switch (token.kind) {
        .comment => .skip,
        .newline => .boundary,
        .block_end, .block_start => if (token.length == 0) .boundary else .reject,
        .punctuation => |punctuation| switch (punctuation) {
            .assign => if (lambda_colon_count > 0) .accept else .reject,
            .colon => if (token.length == 1) .lambda_close else .accept,
            .semicolon => .reject,
            else => .accept,
        },
        .keyword => |keyword| switch (keyword) {
            .lambda => if (lambda_colon_count > 0) .lambda_open else .reject,
            .assert,
            .@"break",
            .constant,
            .@"continue",
            .declare,
            .global,
            .goto,
            .import,
            .loop_unbounded,
            .match,
            .mutable,
            .@"return",
            => .reject,
            .branch,
            .branch_else,
            .except,
            .function,
            .loop,
            .other,
            .@"struct",
            .@"try",
            => .accept,
        },
        .identifier, .number, .string => .accept,
    };

    if (step == .skip) assert(token.kind == .comment);

    return step;
}

fn colon_opens_a_statement(tokens: []const Token, options: struct { colon: u32, index: u32 }) bool {
    assert(options.colon < tokens.len);
    assert(tokens[options.colon].is_punctuation(.colon));

    if (tokens[options.colon].length != 1) return false;

    if (colon_header(tokens, options.colon)) |header| {
        assert(header.first < options.colon);
        assert(header.item_count > 0);

        if (header_starts_compound(tokens, header, options.colon)) return true;
    }

    if (options.index >= tokens.len) return false;
    if (has_newline_tokens(tokens, options.colon)) return false;
    if (!can_open_statement(tokens, options.index)) return false;

    return braced_colon_opens_a_statement(tokens, options.colon);
}

fn braced_colon_opens_a_statement(tokens: []const Token, colon: u32) bool {
    assert(colon < tokens.len);
    assert(tokens[colon].is_punctuation(.colon));

    if (case_colon_opens_a_statement(tokens, colon)) return true;
    if (default_colon_opens_a_statement(tokens, colon)) return true;
    return label_colon_opens_a_statement(tokens, colon);
}

fn has_newline_tokens(tokens: []const Token, around: u32) bool {
    assert(around <= tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    const start = if (around > newline_window) around - newline_window else 0;
    const limit: u32 = @intCast(tokens.len);
    const stop = @min(limit, around +| newline_window);

    for (tokens[start..stop]) |token| {
        if (token.kind == .newline) return true;
    }

    return false;
}

fn can_open_statement(tokens: []const Token, index: u32) bool {
    assert(index < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    return switch (tokens[index].kind) {
        .block_start, .identifier, .number, .string => true,
        .keyword => |keyword| switch (keyword) {
            .branch_else, .except, .lambda => false,
            else => true,
        },
        .punctuation => |punctuation| switch (punctuation) {
            .bang, .bracket_open, .paren_open => true,
            else => false,
        },
        else => false,
    };
}

fn is_expression_before(tokens: []const Token, position: u32) bool {
    assert(position < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    const previous = significant_previous(tokens, position) orelse return false;

    return switch (tokens[previous].kind) {
        .punctuation => |punctuation| switch (punctuation) {
            .arrow, .assign, .assign_declare, .bracket_open, .comma, .dot, .paren_open => true,
            .ampersand, .ampersand_double, .bang, .bar_double, .equal => true,
            .greater, .greater_equal, .less, .less_equal, .not_equal, .other => true,
            .slash, .star => true,
            else => false,
        },
        .keyword => |keyword| switch (keyword) {
            .@"return" => true,
            else => false,
        },
        else => false,
    };
}

fn match_group_open(tokens: []const Token, close: u32) ?u32 {
    assert(close < tokens.len);
    assert(tokens[close].closes_a_group());

    var cursor = close;
    var depth: u32 = 1;

    for (0..brace_scan_max) |_| {
        if (cursor == 0) return null;

        cursor -= 1;

        const token = tokens[cursor];

        if (token.closes_a_group()) {
            depth += 1;
        } else if (token.opens_a_group()) {
            depth -= 1;

            if (depth == 0) {
                assert(cursor < close);

                return cursor;
            }
        } else {}
    }

    return null;
}

fn enclosing_brace(tokens: []const Token, from: u32) ?u32 {
    assert(from < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    var cursor = from;
    var depth: u32 = 0;

    for (0..brace_scan_max) |_| {
        if (cursor == 0) return null;

        cursor -= 1;

        const token = tokens[cursor];

        if (token.kind == .block_end) {
            depth += 1;
        } else if (token.kind == .block_start) {
            if (depth == 0) {
                assert(cursor < from);

                return cursor;
            }

            depth -= 1;
        } else {}
    }

    return null;
}

fn inside_parens_or_brackets(tokens: []const Token, from: u32) bool {
    assert(from < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    var cursor = from;
    var group_depth: u32 = 0;
    var brace_depth: u32 = 0;

    for (0..brace_scan_max) |_| {
        if (cursor == 0) return false;

        cursor -= 1;

        const token = tokens[cursor];

        if (token.kind == .block_end) {
            brace_depth += 1;
        } else if (token.kind == .block_start) {
            if (brace_depth == 0) return false;

            brace_depth -= 1;
        } else if (brace_depth == 0) {
            if (token.closes_a_group()) {
                group_depth += 1;
            } else if (token.opens_a_group()) {
                if (group_depth == 0) return true;

                group_depth -= 1;
            } else {}
        } else {}
    }

    return false;
}

fn brace_is_switch(tokens: []const Token, brace: u32) bool {
    assert(brace < tokens.len);
    assert(tokens[brace].kind == .block_start);

    const previous = significant_previous(tokens, brace) orelse return false;
    if (!tokens[previous].is_punctuation(.paren_close)) return false;

    const open = match_group_open(tokens, previous) orelse return false;
    const head = significant_previous(tokens, open) orelse return false;
    return tokens[head].is_keyword(.match) and tokens[head].length == 6;
}

fn brace_opens_statement_block(tokens: []const Token, brace: u32) bool {
    assert(brace < tokens.len);
    assert(tokens[brace].kind == .block_start);

    const previous = significant_previous(tokens, brace) orelse return true;
    const token = tokens[previous];

    return switch (token.kind) {
        .block_end, .block_start => true,
        .keyword => |keyword| switch (keyword) {
            .branch_else, .except, .loop, .loop_unbounded, .@"try" => true,
            .other => token.length == 6 or token.length == 7 or
                return_type_before_brace(tokens, previous),
            else => false,
        },
        .punctuation => |punctuation| switch (punctuation) {
            .arrow, .paren_close, .semicolon => true,
            .colon => case_colon_opens_a_statement(tokens, previous) or
                default_colon_opens_a_statement(tokens, previous),
            .bracket_close, .greater => return_type_before_brace(tokens, previous),
            else => false,
        },
        .identifier => return_type_before_brace(tokens, previous),
        else => false,
    };
}

fn return_type_before_brace(tokens: []const Token, from: u32) bool {
    assert(from < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    var cursor = from;
    var depth: u32 = 0;
    var angles: u32 = 0;

    for (0..32) |_| {
        const token = tokens[cursor];
        const top_level = depth == 0 and angles == 0;

        if (top_level) {
            if (token.is_punctuation(.arrow)) return true;

            if (token.is_punctuation(.colon)) {
                const before = significant_previous(tokens, cursor) orelse return false;
                return tokens[before].is_punctuation(.paren_close);
            }

            switch (token.kind) {
                .block_end, .block_start => return false,
                .punctuation => |punctuation| switch (punctuation) {
                    .assign, .assign_declare, .semicolon => return false,
                    else => {},
                },
                .keyword => |keyword| switch (keyword) {
                    .@"struct" => return false,
                    else => {},
                },
                else => {},
            }
        }

        if (token.closes_a_group()) {
            depth += 1;
        } else if (token.opens_a_group()) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.greater)) {
                angles += 1;
            } else if (token.is_punctuation(.less)) {
                angles -|= 1;
            } else {}
        } else {}

        if (cursor == 0) return false;

        cursor -= 1;
    }

    return false;
}

fn case_colon_opens_a_statement(tokens: []const Token, colon: u32) bool {
    assert(colon < tokens.len);
    assert(tokens[colon].is_punctuation(.colon));

    var cursor = colon;
    var depth: u32 = 0;
    var ternaries: u32 = 0;
    var items: u32 = 0;

    for (0..newline_window) |_| {
        if (cursor == 0) return false;

        cursor -= 1;

        const token = tokens[cursor];

        if (depth > 0) {
            if (token.closes_a_group_or_block()) {
                depth += 1;
            } else if (token.opens_a_group_or_block()) {
                depth -= 1;
            } else {}

            continue;
        }

        if (token.closes_a_group()) {
            depth = 1;
            items += 1;

            continue;
        }

        if (token.opens_a_group()) return false;

        switch (token.kind) {
            .comment => continue,
            .block_end, .block_start, .newline => return false,
            .keyword => |keyword| {
                const is_case = keyword == .match and
                    token.length == 4 and
                    items > 0 and
                    ternaries == 0;

                if (is_case) {
                    const before = significant_previous(tokens, cursor);
                    return before == null or !tokens[before.?].is_punctuation(.dot);
                }

                items += 1;
            },
            .punctuation => |punctuation| switch (punctuation) {
                .assign, .assign_declare, .comma, .semicolon => return false,
                .colon => {
                    ternaries += 1;
                    items += 1;
                },
                .other => {
                    if (token.length == 1) ternaries -|= 1;

                    items += 1;
                },
                else => items += 1,
            },
            else => items += 1,
        }
    }

    return false;
}

fn default_colon_opens_a_statement(tokens: []const Token, colon: u32) bool {
    assert(colon < tokens.len);
    assert(tokens[colon].is_punctuation(.colon));

    const previous = significant_previous(tokens, colon) orelse return false;
    if (!tokens[previous].is_keyword(.other)) return false;
    if (tokens[previous].length != 7) return false;

    const before = significant_previous(tokens, previous) orelse return false;
    if (tokens[before].is_punctuation(.comma)) return false;
    if (tokens[before].is_punctuation(.dot)) return false;

    const brace = enclosing_brace(tokens, previous) orelse return false;
    return brace_is_switch(tokens, brace);
}

fn label_colon_opens_a_statement(tokens: []const Token, colon: u32) bool {
    assert(colon < tokens.len);
    assert(tokens[colon].is_punctuation(.colon));

    const previous = significant_previous(tokens, colon) orelse return false;
    if (tokens[previous].kind != .identifier) return false;
    if (inside_parens_or_brackets(tokens, previous)) return false;

    if (enclosing_brace(tokens, previous)) |brace| {
        if (!brace_opens_statement_block(tokens, brace)) return false;
    }

    const before = significant_previous(tokens, previous) orelse return true;
    const token = tokens[before];

    return switch (token.kind) {
        .block_end, .block_start => true,
        .keyword => |keyword| switch (keyword) {
            .branch_else => true,
            .loop => token.length == 2,
            else => false,
        },
        .punctuation => |punctuation| switch (punctuation) {
            .semicolon => true,
            .colon => case_colon_opens_a_statement(tokens, before) or
                default_colon_opens_a_statement(tokens, before),
            .paren_close => paren_header_opens(tokens, before),
            .bracket_close => true,
            else => false,
        },
        .identifier, .number, .string => true,
        else => false,
    };
}

fn paren_header_opens(tokens: []const Token, close_paren: u32) bool {
    assert(close_paren < tokens.len);
    assert(tokens[close_paren].is_punctuation(.paren_close));

    const open = match_group_open(tokens, close_paren) orelse return false;
    const head = significant_previous(tokens, open) orelse return false;
    const token = tokens[head];

    return switch (token.kind) {
        .keyword => |keyword| switch (keyword) {
            .branch, .loop => !is_expression_before(tokens, head),
            .other => blk: {
                if (token.length == 5) {
                    const before = significant_previous(tokens, head) orelse break :blk false;
                    if (tokens[before].is_keyword(.loop)) {
                        break :blk !is_expression_before(tokens, before);
                    }
                }

                if (token.length == 4) {
                    break :blk !is_expression_before(tokens, head);
                }

                break :blk false;
            },
            else => false,
        },
        else => false,
    };
}

fn paren_opens_a_statement(
    tokens: []const Token,
    options: struct { close_paren: u32, index: u32 },
) bool {
    assert(options.close_paren < tokens.len);
    assert(tokens[options.close_paren].is_punctuation(.paren_close));

    if (options.index >= tokens.len) return false;
    if (has_newline_tokens(tokens, options.close_paren)) return false;

    const open = match_group_open(tokens, options.close_paren) orelse return false;

    const head = significant_previous(tokens, open) orelse {
        return asi_opens_a_statement(tokens, .{
            .index = options.index,
            .index_previous = options.close_paren,
        });
    };

    const token = tokens[head];

    switch (token.kind) {
        .keyword => |keyword| switch (keyword) {
            .branch, .loop => {
                if (is_expression_before(tokens, head)) return false;
                return can_open_statement(tokens, options.index);
            },
            .function => return false,
            .other => if (paren_other_keyword_opens(tokens, .{
                .head = head,
                .index = options.index,
            })) |opened| {
                return opened;
            },
            else => {},
        },
        .identifier => {
            if (significant_previous(tokens, head)) |before| {
                if (tokens[before].is_keyword(.function)) return false;
                if (tokens[before].is_punctuation(.paren_close)) return false;
            }
        },
        else => {},
    }

    return asi_opens_a_statement(tokens, .{
        .index = options.index,
        .index_previous = options.close_paren,
    });
}

fn paren_other_keyword_opens(
    tokens: []const Token,
    bounds: struct { head: u32, index: u32 },
) ?bool {
    assert(bounds.head < tokens.len);
    assert(bounds.index < tokens.len);

    const token = tokens[bounds.head];

    if (token.length == 5) {
        const before = significant_previous(tokens, bounds.head) orelse return null;
        if (!tokens[before].is_keyword(.loop)) return null;
        if (is_expression_before(tokens, before)) return false;
        return can_open_statement(tokens, bounds.index);
    }

    if (token.length == 4) {
        if (!is_expression_before(tokens, bounds.head)) {
            return can_open_statement(tokens, bounds.index);
        }
    }

    return null;
}

fn else_opens_a_statement(
    tokens: []const Token,
    bounds: struct { index: u32, position: u32 },
) bool {
    assert(bounds.position < tokens.len);
    assert(tokens[bounds.position].is_keyword(.branch_else));

    if (bounds.index >= tokens.len) return false;
    if (has_newline_tokens(tokens, bounds.position)) return false;
    if (!can_open_statement(tokens, bounds.index)) return false;

    if (significant_previous(tokens, bounds.position)) |before| {
        if (tokens[before].is_punctuation(.dot)) return false;
    }

    return !else_in_expression(tokens, bounds.position);
}

fn else_in_expression(tokens: []const Token, position: u32) bool {
    assert(position < tokens.len);
    assert(tokens[position].is_keyword(.branch_else));

    var cursor = position;
    var depth: u32 = 0;

    for (0..newline_window) |_| {
        if (cursor == 0) return false;

        cursor -= 1;

        const token = tokens[cursor];

        if (depth > 0) {
            if (token.closes_a_group_or_block()) {
                depth += 1;
            } else if (token.opens_a_group_or_block()) {
                depth -= 1;
            } else {}

            continue;
        }

        if (token.closes_a_group_or_block()) {
            depth = 1;

            continue;
        }

        if (token.opens_a_group_or_block()) return false;
        if (token.is_punctuation(.semicolon)) return false;
        if (token.is_keyword(.branch)) return is_expression_before(tokens, cursor);
    }

    return false;
}

fn do_opens_a_statement(tokens: []const Token, bounds: struct { index: u32, position: u32 }) bool {
    assert(bounds.position < tokens.len);
    assert(tokens[bounds.position].is_keyword(.loop));

    if (bounds.index >= tokens.len) return false;
    if (has_newline_tokens(tokens, bounds.position)) return false;
    if (!can_open_statement(tokens, bounds.index)) return false;

    if (significant_previous(tokens, bounds.position)) |before| {
        if (tokens[before].is_punctuation(.dot)) return false;
    }

    return true;
}

fn asi_opens_a_statement(
    tokens: []const Token,
    options: struct { index: u32, index_previous: u32 },
) bool {
    assert(options.index_previous < tokens.len);
    assert(options.index <= tokens.len);

    if (options.index >= tokens.len) return false;
    if (has_newline_tokens(tokens, options.index_previous)) return false;
    if (inside_parens_or_brackets(tokens, options.index)) return false;

    if (enclosing_brace(tokens, options.index)) |brace| {
        if (!brace_opens_statement_block(tokens, brace)) return false;
    }

    const previous = tokens[options.index_previous];
    const current = tokens[options.index];

    if (previous.is_punctuation(.bracket_close)) {
        if (current.offset == previous.end()) return false;
    }

    return switch (current.kind) {
        .keyword => |keyword| asi_keyword_starts(tokens, options.index_previous, keyword),
        .identifier => asi_identifier_starts(tokens, .{
            .index = options.index,
            .previous = options.index_previous,
        }),
        else => false,
    };
}

fn asi_keyword_starts(tokens: []const Token, previous: u32, keyword: Token.Keyword) bool {
    assert(previous < tokens.len);
    assert(tokens.len <= std.math.maxInt(u32));

    switch (keyword) {
        .branch_else, .except, .lambda, .other => return false,
        .function => {
            if (tokens[previous].kind != .string) return true;

            const before = significant_previous(tokens, previous) orelse return true;
            if (!tokens[before].is_keyword(.other)) return true;
            return tokens[before].length != 6;
        },
        .constant => {
            if (tokens[previous].is_punctuation(.bracket_close)) return false;
            return true;
        },
        else => return true,
    }
}

fn asi_identifier_starts(
    tokens: []const Token,
    options: struct { index: u32, previous: u32 },
) bool {
    assert(options.previous < tokens.len);
    assert(options.index < tokens.len);

    const limit: u32 = @intCast(tokens.len);
    const index_next = significant_next(tokens, .{ .from = options.index + 1, .until = limit });
    const kind_next: ?Token.Kind = if (index_next) |position| tokens[position].kind else null;
    const current = tokens[options.index];

    if (current.length == 4) {
        if (kind_next) |held| {
            if (held == .string) return false;
        }
    }

    if (current.length == 2) {
        const continues = if (kind_next) |held| switch (held) {
            .punctuation => |punctuation| switch (punctuation) {
                .assign, .dot, .paren_open, .semicolon => true,
                else => false,
            },
            else => false,
        } else false;

        if (!continues) return false;
    }

    if (tokens[options.previous].kind != .identifier) return true;

    if (tokens[options.previous].length == 5) {
        if (kind_next) |held| {
            const declared = held.eql(.{ .punctuation = .assign }) or
                held.eql(.{ .punctuation = .colon });

            if (declared) return false;
        }
    }

    if (tokens[options.previous].length == 2) {
        const before = significant_previous(tokens, options.previous) orelse return true;
        if (!tokens[before].ends_a_value()) return true;

        const called = kind_next != null and kind_next.?.eql(.{ .punctuation = .paren_open });
        if (!called) return false;
    }

    return true;
}

fn header_case_pattern(tokens: []const Token, header: Header, colon: u32) bool {
    assert(header.first < colon);
    assert(tokens[header.first].kind == .identifier);

    if (tokens[header.first].length != 4) return false;
    if (header.item_count < 2) return false;

    const second = header.second orelse return false;

    assert(second > header.first);
    assert(second < colon);

    if (tokens[second].offset <= tokens[header.first].end()) return false;

    return switch (tokens[second].kind) {
        .identifier, .number, .string => true,
        .punctuation => |punctuation| switch (punctuation) {
            .bracket_open, .paren_open => true,
            .other => second + 1 < colon and
                tokens[second].end() == tokens[second + 1].offset and
                tokens[second + 1].kind == .number,
            else => false,
        },
        else => false,
    };
}

fn header_other_keyword(tokens: []const Token, header: Header) bool {
    assert(header.first < tokens.len);
    assert(tokens[header.first].is_keyword(.other));

    const length = tokens[header.first].length;

    if (header.item_count == 1) return length == 7;
    if (length == 4) return true;
    if (length != 5) return false;
    if (header.item_count < 3) return false;

    const second = header.second orelse return false;

    assert(second > header.first);

    return switch (tokens[second].kind) {
        .keyword => |keyword| switch (keyword) {
            .function, .loop => true,
            .other => tokens[second].length == 4,
            else => false,
        },
        else => false,
    };
}

fn header_starts_compound(tokens: []const Token, header: Header, colon: u32) bool {
    assert(colon < tokens.len);
    assert(header.first < colon);
    assert(header.item_count > 0);

    const token = tokens[header.first];
    const has_body = header.item_count > 1;

    return switch (token.kind) {
        .keyword => |keyword| switch (keyword) {
            .branch, .function, .loop, .@"struct" => has_body,
            .branch_else, .except => true,
            .@"try" => !has_body,
            .other => header_other_keyword(tokens, header),
            else => false,
        },
        .identifier => header_case_pattern(tokens, header, colon),
        else => false,
    };
}

fn is_brace_block(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    const braced = switch (token.kind) {
        .block_end, .block_start => token.length > 0,
        else => false,
    };

    if (braced) assert(token.length > 0);

    return braced;
}

fn preceded_on_line(tokens: []const Token, source: []const u8, index: u32) bool {
    assert(index < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    var cursor = index;

    while (cursor > 0) {
        cursor -= 1;

        const previous = tokens[cursor];
        if (previous.kind == .newline) return false;

        const gap = previous.end();
        const current = tokens[index].offset;
        if (gap > current) return false;
        if (current > source.len) return false;
        if (std.mem.findAny(u8, source[gap..current], "\n\r") != null) return false;
        if (previous.length > 0) return true;
    }

    return false;
}

fn colon_closes_a_case(tokens: []const Token, source: []const u8, label: u32) bool {
    assert(label < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const before = significant_previous(tokens, label) orelse return false;
    if (tokens[before].is_punctuation(.dot)) return true;
    if (tokens[before].kind == .block_end) return false;

    var colons: u32 = 0;
    var cursor = before + 1;
    var depth: u32 = 0;

    while (cursor > 0) {
        cursor -= 1;

        const token = tokens[cursor];

        if (token.closes_a_group_or_block()) {
            depth += 1;

            continue;
        }

        if (token.opens_a_group_or_block()) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;

        switch (token.kind) {
            .keyword => if (std.mem.eql(u8, token.text(source), "case")) return colons == 0,
            .newline => return false,
            .punctuation => |punctuation| switch (punctuation) {
                .colon => colons += 1,
                .other => if (opens_a_ternary(tokens, source, cursor)) {
                    colons -|= 1;
                },
                .semicolon => return false,
                else => {},
            },
            else => {},
        }
    }

    return false;
}

fn names_a_field(tokens: []const Token, source: []const u8, index: u32) bool {
    assert(index >= 2);
    assert(index < tokens.len);

    if (!std.mem.eql(u8, tokens[index].text(source), "loop")) return false;
    if (index == 2) return true;

    return !std.mem.eql(u8, tokens[index - 3].text(source), "'");
}

fn opens_a_ternary(tokens: []const Token, source: []const u8, index: u32) bool {
    assert(index < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!std.mem.eql(u8, tokens[index].text(source), "?")) return false;
    if (index == 0) return true;

    return !tokens[index - 1].is_punctuation(.dot);
}

fn value_starts_after_paren(kind: ?Token.Kind) bool {
    const held = kind orelse return false;

    const starts = switch (held) {
        .identifier, .number, .string => true,
        else => false,
    };

    if (starts) assert(held != .comment);
    if (starts) assert(held != .newline);

    return starts;
}

fn spaced(comptime pairs: []const [2]u32) [pairs.len]Token {
    assert(pairs.len <= std.math.maxInt(u32));

    var tokens: [pairs.len]Token = undefined;

    for (pairs, &tokens) |pair, *token| {
        assert(pair[1] <= std.math.maxInt(u32) - pair[0]);

        token.* = .{ .offset = pair[0], .length = pair[1], .kind = .identifier };
    }

    return tokens;
}

fn expect_labels(language: Language, cases: []const LabelCase) !void {
    assert(cases.len > 0);
    assert(language.lexes());

    for (cases) |case| {
        var lexed: Lexed = try .init(language, case.source);
        defer lexed.deinit();

        const loop = word_index(&lexed, case.loop);
        const label = if (case.label) |word| word_index(&lexed, word) else null;
        const found = label_start(lexed.tokens.slice(), case.source, loop);

        std.testing.expectEqual(label, found) catch |err| {
            std.debug.print("{s}\n", .{case.source});

            return err;
        };
    }
}

fn word_index(lexed: *const Lexed, word: []const u8) u32 {
    assert(word.len <= std.math.maxInt(u32));

    for (lexed.tokens.slice(), 0..) |token, index| {
        if (std.mem.eql(u8, token.text(lexed.source), word)) {
            assert(index < lexed.tokens.slice().len);

            return @intCast(index);
        }
    }

    unreachable;
}

test "an index at an offset names the token that opens there" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 0 }, .{ 3, 4 }, .{ 8, 1 } });

    try std.testing.expectEqual(0, index_at(Token, &tokens, 0));
    try std.testing.expectEqual(2, index_at(Token, &tokens, 3));
    try std.testing.expectEqual(3, index_at(Token, &tokens, 8));
    try std.testing.expectEqual(null, index_at(Token, &tokens, 1));
    try std.testing.expectEqual(null, index_at(Token, &tokens, 9));
    try std.testing.expectEqual(null, index_at(Token, &tokens, 2));
    try std.testing.expectEqual(null, index_at(Token, &.{}, 0));
}

test "an index from an offset is the first token not ending before it" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 0 }, .{ 3, 4 }, .{ 8, 1 } });

    try std.testing.expectEqual(0, index_from(Token, &tokens, 0));
    try std.testing.expectEqual(1, index_from(Token, &tokens, 1));
    try std.testing.expectEqual(2, index_from(Token, &tokens, 3));
    try std.testing.expectEqual(4, index_from(Token, &tokens, 9));
    try std.testing.expectEqual(0, index_from(Token, &.{}, 5));
}

test "a touching index prefers the token the offset ends or lands in" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 4 }, .{ 8, 1 } });

    try std.testing.expectEqual(0, index_touching(Token, &tokens, 0));
    try std.testing.expectEqual(0, index_touching(Token, &tokens, 1));
    try std.testing.expectEqual(0, index_touching(Token, &tokens, 2));
    try std.testing.expectEqual(1, index_touching(Token, &tokens, 3));
    try std.testing.expectEqual(1, index_touching(Token, &tokens, 7));
    try std.testing.expectEqual(2, index_touching(Token, &tokens, 8));
    try std.testing.expectEqual(null, index_touching(Token, &tokens, 10));
    try std.testing.expectEqual(null, index_touching(Token, &.{}, 0));
}

test "the tokens in a span are those opening inside it" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 4 }, .{ 8, 1 }, .{ 10, 2 } });

    try std.testing.expectEqual(
        2,
        in_span(
            Token,
            &tokens,
            Span.between(
                .{
                    .start = 3,
                    .stop = 9,
                },
            ),
        ).len,
    );
    try std.testing.expectEqual(
        1,
        in_span(
            Token,
            &tokens,
            Span.between(
                .{
                    .start = 3,
                    .stop = 8,
                },
            ),
        ).len,
    );
    try std.testing.expectEqual(
        4,
        in_span(
            Token,
            &tokens,
            Span.between(
                .{
                    .start = 0,
                    .stop = 12,
                },
            ),
        ).len,
    );
    try std.testing.expectEqual(
        0,
        in_span(
            Token,
            &tokens,
            Span.between(
                .{
                    .start = 1,
                    .stop = 3,
                },
            ),
        ).len,
    );
    try std.testing.expectEqual(
        0,
        in_span(
            Token,
            &tokens,
            Span.between(
                .{
                    .start = 12,
                    .stop = 12,
                },
            ),
        ).len,
    );
    try std.testing.expectEqual(
        0,
        in_span(
            Token,
            &.{},
            Span.between(
                .{
                    .start = 0,
                    .stop = 4,
                },
            ),
        ).len,
    );
}

test "an expression starts after the assignment on its line" {
    const source = "fn held() {\n    let value = first + second;\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const second = word_index(&lexed, "second");
    const start = expression_start(lexed.tokens.slice(), source, second);

    try std.testing.expectEqual(word_index(&lexed, "first"), start);
}

test "an expression with no assignment starts at its line" {
    const source = "fn held() {\n    call(first, second);\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const second = word_index(&lexed, "second");
    const start = expression_start(lexed.tokens.slice(), source, second);

    try std.testing.expectEqual(word_index(&lexed, "call"), start);
}

test "an index from a hint matches the index from the start" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 4 }, .{ 8, 1 } });

    for ([_]u32{ 0, 1, 3, 5, 8, 9 }) |offset| {
        const index = index_from(Token, &tokens, offset);

        try std.testing.expectEqual(
            index,
            index_from_hint(
                Token,
                &tokens,
                .{
                    .hint = 0,
                    .offset = offset,
                },
            ),
        );
        try std.testing.expectEqual(
            index,
            index_from_hint(
                Token,
                &tokens,
                .{
                    .hint = index,
                    .offset = offset,
                },
            ),
        );
    }
}

test "an index starting from an offset is the first token opening at or after it" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 4 }, .{ 8, 1 } });

    try std.testing.expectEqual(0, index_starting_from(Token, &tokens, 0));
    try std.testing.expectEqual(1, index_starting_from(Token, &tokens, 1));
    try std.testing.expectEqual(2, index_starting_from(Token, &tokens, 5));
    try std.testing.expectEqual(3, index_starting_from(Token, &tokens, 9));
}

test "a label starts two tokens before the block it names" {
    const source = "fn f() void {\n    const x = outer: {\n        break :outer 1;\n    };\n}\n";
    var lexed: Lexed = try .init(.zig, source);
    defer lexed.deinit();

    const label = word_index(&lexed, "outer");
    const brace = label + 2;

    try std.testing.expectEqual(label, label_start(lexed.tokens.slice(), source, brace));
    try std.testing.expectEqual(null, label_start(lexed.tokens.slice(), source, 1));
}

test "a case clause colon is not a statement label and a brace on the line precedes one" {
    const case_word = "switch (c) {\n    case FOO:\n        while (ok) {}\n}\n";
    var case_lexed: Lexed = try .init(.javascript, case_word);
    defer case_lexed.deinit();

    const case_while = word_index(&case_lexed, "while");

    try std.testing.expectEqual(
        null,
        label_start(case_lexed.tokens.slice(), case_word, case_while),
    );

    const case_member = "switch (c) {\n    case chars.$NBSP:\n        while (ok) {}\n}\n";
    var member_lexed: Lexed = try .init(.javascript, case_member);
    defer member_lexed.deinit();

    const member_while = word_index(&member_lexed, "while");

    try std.testing.expectEqual(
        null,
        label_start(member_lexed.tokens.slice(), case_member, member_while),
    );

    const case_default = "switch (c) {\n    default:\n        while (ok) {}\n}\n";
    var default_lexed: Lexed = try .init(.javascript, case_default);
    defer default_lexed.deinit();

    const default_while = word_index(&default_lexed, "while");

    try std.testing.expectEqual(
        null,
        label_start(default_lexed.tokens.slice(), case_default, default_while),
    );

    const braced = "function li(e){e:for(;;){}}\n";
    var braced_lexed: Lexed = try .init(.javascript, braced);
    defer braced_lexed.deinit();

    const braced_for = word_index(&braced_lexed, "for");

    try std.testing.expectEqual(
        braced_for - 2,
        label_start(braced_lexed.tokens.slice(), braced, braced_for),
    );

    const after_brace = "if (a) { outer: while (ok) {} }\n";
    var after_lexed: Lexed = try .init(.javascript, after_brace);
    defer after_lexed.deinit();

    const after_while = word_index(&after_lexed, "while");

    try std.testing.expectEqual(
        word_index(&after_lexed, "outer"),
        label_start(after_lexed.tokens.slice(), after_brace, after_while),
    );

    const after_case = "switch (c) { case 1: outer: while (ok) {} }\n";
    var after_case_lexed: Lexed = try .init(.javascript, after_case);
    defer after_case_lexed.deinit();

    const after_case_while = word_index(&after_case_lexed, "while");

    try std.testing.expectEqual(
        word_index(&after_case_lexed, "outer"),
        label_start(after_case_lexed.tokens.slice(), after_case, after_case_while),
    );

    const line_head = "if (a) {\n    outer: while (ok) {}\n}\n";
    var head_lexed: Lexed = try .init(.javascript, line_head);
    defer head_lexed.deinit();

    const head_while = word_index(&head_lexed, "while");

    try std.testing.expectEqual(
        null,
        label_start(head_lexed.tokens.slice(), line_head, head_while),
    );
}

test "a case value above a go or odin loop is no statement label" {
    try expect_labels(.go, &.{
        .{ .source = "switch x { case y: for {} }" },
        .{ .source = "switch x { case x, y: for {} }" },
        .{ .source = "switch { case a == T{1}, x == y: for {} }" },
        .{ .source = "switch { case f() == struct{ a int }{1}, x == y: for {} }" },
        .{ .source = "switch z.(type) { case struct{ a int }, T: for {} }" },
        .{ .source = "select { case <-ch: for {} }" },
        .{ .source = "select { case ch <- v: for {} }" },
        .{ .source = "select { case w, ok := <-ch: for {} }" },
        .{ .label = "held", .source = "select { case ch <- v: held: for {} }" },
        .{ .label = "held", .source = "switch x { default: held: for {} }" },
        .{ .label = "held", .source = "switch x { case T{1} == y: held: for {} }" },
        .{ .label = "held", .source = "switch x { case y: {} }; held: for {}" },
    });

    try expect_labels(.odin, &.{
        .{ .source = "switch x { case y: for {} }" },
        .{ .source = "switch x { case: for {} }" },
        .{ .source = "switch { case t == T{1}, x == y: for {} }" },
        .{ .source = "switch { case x > 1 ? x < y : z: for {} }" },
        .{ .source = "switch { case m.? == y: for {} }" },
        .{ .source = "switch { case x if x > 2 else y: for {} }" },
        .{ .label = "held", .source = "switch { case m.? == y: held: for {} }" },
        .{ .label = "held", .source = "switch x { case: held: for {} }" },
        .{ .label = "held", .source = "if x > y do held: for {}" },
    });
}

test "a braced operand of a case and a rust field are no statement label" {
    try expect_labels(.javascript, &.{
        .{ .source = "switch (x) { case {a: 1}, y: for (;;) {} }" },
        .{ .source = "switch (x) { case a ? {} : y: for (;;) {} }" },
        .{ .source = "switch (x) { case function () { b; }, y: for (;;) {} }" },
        .{ .source = "switch (x) { case `${a}`, y: for (;;) {} }" },
        .{ .label = "held", .source = "switch (x) { case {}, y: held: for (;;) {} }" },
        .{ .label = "held", .source = "switch (x) { case a ? {} : y: held: for (;;) {} }" },
        .{ .label = "held", .source = "switch (x) { case 1: if (a) {} held: for (;;) {} }" },
        .{ .label = "held", .source = "switch (x) { case y: } held: for (;;) {}" },
        .{ .label = "held", .source = "switch (x) { case y: if (a) {} else held: for (;;) {} }" },
    });

    try expect_labels(.rust, &.{
        .{ .loop = "loop", .source = "let s = S { a: loop { break 1 } };" },
        .{ .loop = "loop", .source = "let s = S { b, a: loop { break 1 } };" },
        .{ .label = "held", .loop = "loop", .source = "let s = 'held: loop { break 1 };" },
        .{ .label = "held", .loop = "loop", .source = "S { a: 'held: loop { break 1 } };" },
    });
}

test "a line starts at the first token after the preceding break" {
    const source = "fn f() {\n    let a = b;\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    const named = word_index(&lexed, "b");
    const start = line_start_of_token(tokens, source, named);

    try std.testing.expectEqual(word_index(&lexed, "let"), start);
    try std.testing.expectEqual(0, line_start_of_token(tokens, source, 2));
}

test "a statement opens after a break or a semicolon" {
    const source = "fn f() {\n    a; b\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();

    try std.testing.expect(opens_a_statement(tokens, 0));
    try std.testing.expect(opens_a_statement(tokens, word_index(&lexed, "b")));
    try std.testing.expect(!opens_a_statement(tokens, word_index(&lexed, "f")));
}

test "the next significant token skips comments and breaks" {
    const source = "x = 1  # note\ny\n";
    var lexed: Lexed = try .init(.python, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    const one = word_index(&lexed, "1");
    const until: u32 = @intCast(tokens.len);

    try std.testing.expectEqual(
        word_index(&lexed, "y"),
        significant_next(
            tokens,
            .{
                .from = one + 1,
                .until = until,
            },
        ),
    );
    try std.testing.expectEqual(
        null,
        significant_next(
            tokens,
            .{
                .from = one + 1,
                .until = one + 2,
            },
        ),
    );
}

test "the previous significant token skips comments and breaks" {
    const source = "x = 1  # note\ny\n";
    var lexed: Lexed = try .init(.python, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    const named = word_index(&lexed, "y");

    try std.testing.expectEqual(word_index(&lexed, "1"), significant_previous(tokens, named - 1));
    try std.testing.expectEqual(null, significant_previous(tokens, 0));
}

test "the previous significant token in a line skips only breaks" {
    const source = "x = 1\ny\n";
    var lexed: Lexed = try .init(.python, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    const named = word_index(&lexed, "y");
    const previous = significant_previous_in_line(tokens, named);

    try std.testing.expectEqual(word_index(&lexed, "1"), previous);
    try std.testing.expectEqual(null, significant_previous_in_line(tokens, 0));
}

test "a range spans from the first token to the end of the last" {
    const tokens = spaced(&.{ .{ 0, 2 }, .{ 3, 4 }, .{ 8, 1 } });

    try std.testing.expectEqual(
        Span.between(.{ .start = 0, .stop = 7 }),
        span_of_range(
            &tokens,
            .{
                .start = 0,
                .until = 2,
            },
        ),
    );
    try std.testing.expectEqual(
        Span.between(.{ .start = 8, .stop = 9 }),
        span_of_range(
            &tokens,
            .{
                .start = 2,
                .until = 3,
            },
        ),
    );
}

test "a statement ends at a semicolon or a break" {
    const source = "fn f() {\n    a; b\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    const end: u32 = @intCast(tokens.len);
    const first = word_index(&lexed, "a");

    try std.testing.expectEqual(first + 1, statement_end(tokens, first));
    try std.testing.expectEqual(end, statement_end(tokens, end));
}

test "the text of a range runs from the first token through the last" {
    const source = "let value = first + second;\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const first = word_index(&lexed, "first");
    const last = word_index(&lexed, "second");
    const text = text_of_range(source, lexed.tokens.slice(), .{ .first = first, .last = last });

    try std.testing.expectEqualStrings("first + second", text);
}

test "a python statement opens after a compound header colon" {
    const cases = [_][]const u8{
        "if ready: run()\n",
        "if ready:\n    pass\nelse: run()\n",
        "if ready:\n    pass\nelif other: run()\n",
        "for _ in rows: run()\n",
        "while ready: run()\n",
        "try: run()\n",
        "try:\n    pass\nexcept ValueError: run()\n",
        "try:\n    pass\nexcept: run()\n",
        "try:\n    pass\nfinally: run()\n",
        "with ctx() as f: run()\n",
        "def f(x: int) -> int: run()\n",
        "class C(Base): run()\n",
        "async def f(): run()\n",
        "async for x in rows: run()\n",
        "async with ctx(): run()\n",
        "match x:\n    case 1: run()\n",
        "match x:\n    case _: run()\n",
        "match x:\n    case [a, b]: run()\n",
        "if (\n    ready\n    and more\n): run()\n",
        "if foo(lambda x: x): run()\n",
        "ready = True; run()\n",
    };

    for (cases) |source| {
        var lexed: Lexed = try .init(.python, source);
        defer lexed.deinit();

        const run = word_index(&lexed, "run");

        try std.testing.expect(opens_a_statement(lexed.tokens.slice(), run));
    }
}

test "a colon of a slice dict lambda annotation or ternary does not open a statement" {
    const python_cases = [_][]const u8{
        "items[1:run()]\n",
        "items[:run()]\n",
        "{key: run()}\n",
        "{\n    key: run()\n}\n",
        "f = lambda x: run()\n",
        "if ready: lambda x: run()\n",
        "work(lambda x: run())\n",
        "x: run() = 1\n",
        "self.attr: run() = 1\n",
        "self[0]: run() = 1\n",
        "def f(x: run()):\n    pass\n",
        "if (m := run()):\n    pass\n",
    };

    for (python_cases) |source| {
        var lexed: Lexed = try .init(.python, source);
        defer lexed.deinit();

        const run = word_index(&lexed, "run");

        try std.testing.expect(!opens_a_statement(lexed.tokens.slice(), run));
    }

    const js_cases = [_][]const u8{
        "const o = { else: run() };\n",
        "const o = { a: 1, finally: run() };\n",
        "if (cond) a ? b : run();\n",
        "if (cond) x = a ? b : run();\n",
        "return cond ? a : run();\n",
        "flag ? a : run();\n",
    };

    for (js_cases) |source| {
        var lexed: Lexed = try .init(.javascript, source);
        defer lexed.deinit();

        const run = word_index(&lexed, "run");

        try std.testing.expect(!opens_a_statement(lexed.tokens.slice(), run));
    }

    var zig_field: Lexed = try .init(.zig, "const S = struct { field: run() };\n");
    defer zig_field.deinit();

    const zig_run = word_index(&zig_field, "run");

    try std.testing.expect(!opens_a_statement(zig_field.tokens.slice(), zig_run));

    var rust_field: Lexed = try .init(.rust, "fn f() { let _ = S { field: run() }; }\n");
    defer rust_field.deinit();

    const rust_run = word_index(&rust_field, "run");

    try std.testing.expect(!opens_a_statement(rust_field.tokens.slice(), rust_run));
}

test "a python header colon follows a bare walrus or a lambda" {
    const opening = [_][]const u8{
        "while chunk := read(): run()\n",
        "if ready:\n    pass\nelif held := read(): run()\n",
        "match x:\n    case 1 if held := read(): run()\n",
        "while lambda: 0: run()\n",
        "while lambda a=1, *b, **c: a: run()\n",
        "if lambda a=lambda: 1: 2: run()\n",
        "while lambda: lambda a: a: run()\n",
        "if held := lambda: 1: run()\n",
        "for x in lambda: 1, 2: run()\n",
        "with lambda: 1 as c: run()\n",
        "class D: x: int; run()\n",
        "def f(x: lambda: 1 = 2) -> lambda: 4: run()\n",
    };

    for (opening) |source| {
        var lexed: Lexed = try .init(.python, source);
        defer lexed.deinit();

        try std.testing.expect(opens_a_statement(
            lexed.tokens.slice(),
            word_index(&lexed, "run"),
        ));
    }

    const closed = [_][]const u8{
        "if ready: lambda: run()\n",
        "if held := read(): lambda x: run()\n",
        "while lambda: run(): pass\n",
        "while lambda: lambda: run(): pass\n",
        "if ready: x: run() = 1\n",
        "if ready: x = lambda: run()\n",
        "x = lambda a=lambda: 1: run()\n",
        "lambda: run()\n",
        "while lambda: rows[1:run()]: pass\n",
    };

    for (closed) |source| {
        var lexed: Lexed = try .init(.python, source);
        defer lexed.deinit();

        try std.testing.expect(!opens_a_statement(
            lexed.tokens.slice(),
            word_index(&lexed, "run"),
        ));
    }
}

test "a javascript or typescript statement opens after headers, colons, and line breaks" {
    const cases = [_][]const u8{
        "function f() {\n    const value = 1\n    load()\n}\n",
        "function f() {\n    const value = \"x\"\n    load()\n}\n",
        "function f() {\n    const value = a[0]\n    load()\n}\n",
        "function f() {\n    const value = get()\n    load()\n}\n",
        "function f() {\n    const value = other\n    load()\n}\n",
        "function f(ready: boolean) {\n    if (ready) load()\n}\n",
        "function f(ready: boolean) {\n    if (ready) a()\n    else load()\n}\n",
        "function f() {\n    for (;;) load()\n}\n",
        "async function f(xs: number[]) {\n    for await (const x of xs) load()\n}\n",
        "function f(ready: boolean) {\n    while (ready) load()\n}\n",
        "function f(ready: boolean) {\n    do load(); while (ready)\n}\n",
        "function f() {\n    label: load()\n}\n",
        "function f(x: number) {\n    switch (x) {\n        case 1: load()\n    }\n}\n",
        "function f(x: number) {\n    switch (x) {\n        default: load()\n    }\n}\n",
        "function f(): void {\n    label: load()\n}\n",
        "label: load()\n",
    };

    for (cases) |source| {
        var lexed: Lexed = try .init(.typescript, source);
        defer lexed.deinit();

        const load = word_index(&lexed, "load");

        try std.testing.expect(opens_a_statement(lexed.tokens.slice(), load));
    }

    var with_case: Lexed = try .init(.javascript, "function f(o) { with (o) load(); }\n");
    defer with_case.deinit();

    try std.testing.expect(
        opens_a_statement(with_case.tokens.slice(), word_index(&with_case, "load")),
    );

    const negative_ts = [_][]const u8{
        "const o = { default: load() };\n",
        "const o = { a: { b: load() } };\n",
        "interface I { field: load(); }\n",
        "class C { field: load(); }\n",
        "const x = y as load;\n",
        "import x from \"m\";\n",
        "function f() { return load(); }\n",
        "function f() { call(a, load()); }\n",
    };

    for (negative_ts) |source| {
        var lexed: Lexed = try .init(.typescript, source);
        defer lexed.deinit();

        const target = if (std.mem.find(u8, source, "from") == null) "load" else "from";
        const target_index = word_index(&lexed, target);

        try std.testing.expect(!opens_a_statement(lexed.tokens.slice(), target_index));
    }

    var zig_expression_if: Lexed = try .init(.zig, "const x = if (a) load() else other;\n");
    defer zig_expression_if.deinit();

    try std.testing.expect(
        !opens_a_statement(
            zig_expression_if.tokens.slice(),
            word_index(&zig_expression_if, "load"),
        ),
    );

    var zig_expression_else: Lexed = try .init(.zig, "const x = if (a) other else load();\n");
    defer zig_expression_else.deinit();

    try std.testing.expect(
        !opens_a_statement(
            zig_expression_else.tokens.slice(),
            word_index(&zig_expression_else, "load"),
        ),
    );

    var zig_slice: Lexed = try .init(.zig, "const s: []const u8 = \"a\";\n");
    defer zig_slice.deinit();

    const zig_u8 = word_index(&zig_slice, "u8");

    try std.testing.expect(!opens_a_statement(zig_slice.tokens.slice(), zig_u8 - 1));
    try std.testing.expect(!opens_a_statement(zig_slice.tokens.slice(), zig_u8));
}
