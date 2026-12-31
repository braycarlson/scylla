const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Language = @import("language.zig").Language;
const Random = @import("../testing/random.zig");
const Token = @import("token.zig");
const Tokens = @import("tokens.zig");
const Lexed = @import("testing/lexed.zig").Lexed;
const stream = @import("stream.zig");

pub const ModifierScan = struct {
    index: u32,
    skip_count_max: u32,
};

pub const Brackets = struct {
    commas: ArrayType(u32),
    depths: ArrayType(u32),
    enclosing_end: Enclosing,
    language: Language,
    openers: ArrayType(u32),
    partners: ArrayType(u32),
    source: []const u8,
    tokens: []const Token,

    pub const CapacityError = error{DepthExceeded};

    pub const Bracket = enum {
        brace,
        paren,
        square,
    };

    pub const Classified = struct {
        bracket: Bracket,
        opens: bool,
    };

    pub const Enclosing = struct {
        open: u32,
        commas: u32,

        const outermost: Enclosing = .{ .commas = 0, .open = none };
    };

    pub const Range = struct {
        first: u32,
        last: u32,
    };

    const OpenScan = struct {
        base: u32,
        open: u32,
        until: u32,
    };

    const GroupContext = struct {
        before: u32,
        open: u32,
    };

    const Open = struct {
        bracket: Bracket,
        position: u32,
    };

    pub fn init(gpa: std.mem.Allocator, token_count_max: u32) std.mem.Allocator.Error!Brackets {
        assert(token_count_max > 0);

        var commas: ArrayType(u32) = try .init(gpa, token_count_max);
        errdefer commas.deinit(gpa);

        var depths: ArrayType(u32) = try .init(gpa, token_count_max);
        errdefer depths.deinit(gpa);

        var openers: ArrayType(u32) = try .init(gpa, token_count_max);
        errdefer openers.deinit(gpa);

        const partners: ArrayType(u32) = try .init(gpa, token_count_max);

        assert(depths.capacity() == partners.capacity());
        assert(depths.capacity() == token_count_max);

        return .{
            .commas = commas,
            .depths = depths,
            .enclosing_end = .outermost,
            .language = .javascript,
            .openers = openers,
            .partners = partners,
            .source = &.{},
            .tokens = &.{},
        };
    }

    pub fn deinit(brackets: *Brackets, gpa: std.mem.Allocator) void {
        assert(brackets.depths.capacity() == brackets.partners.capacity());
        assert(brackets.partners.capacity() > 0);

        brackets.partners.deinit(gpa);
        brackets.openers.deinit(gpa);
        brackets.depths.deinit(gpa);
        brackets.commas.deinit(gpa);
        brackets.* = undefined;
    }

    pub fn argument_around(brackets: *const Brackets, group: Range, index: u32) Range {
        assert(group.first <= index);
        assert(index < group.last);

        const tokens = brackets.tokens;
        const open = group.first;
        const close = group.last;
        var first = if (tokens[open].is_punctuation(.paren_open)) open + 1 else open;

        while (first < close) {
            const last = brackets.argument_end(first, group);

            assert(last >= first);
            assert(last <= close);

            if (index <= last) return .{ .first = first, .last = @min(last, close) };

            first = last + 1;
        }

        return group;
    }

    pub fn argument_end(brackets: *const Brackets, start: u32, group: Range) u32 {
        assert(group.first <= start);

        const tokens = brackets.tokens;
        const source = brackets.source;
        const until = group.last;

        assert(start <= until);
        assert(until <= tokens.len);
        assert(start < tokens.len);

        const base = brackets.depth_of(start);
        var lambda_depth: u32 = 0;
        var offset = start;

        while (offset < until) : (offset += 1) {
            if (brackets.depth_of(offset) > base) continue;

            const token = tokens[offset];

            if (is_python_lambda(token, source)) {
                lambda_depth += 1;

                continue;
            }

            if (lambda_depth > 0) {
                if (is_single_colon(token, source)) lambda_depth -= 1;

                continue;
            }

            const bounds: OpenScan = .{ .base = base, .open = offset, .until = until };

            if (is_single_less(token, source)) {
                if (brackets.type_arguments_close(bounds)) |close| {
                    assert(close > offset);
                    assert(close < until);

                    offset = close;

                    continue;
                }
            }

            if (offset > start) {
                if (is_for_keyword(token, source)) {
                    if (brackets.comprehension_in(bounds)) |in_index| {
                        assert(in_index > offset);
                        assert(in_index < until);

                        offset = in_index;

                        continue;
                    }
                }
            }

            if (token.is_punctuation(.comma)) return offset;
        }

        assert(offset == until);

        return until;
    }

    pub fn type_arguments_end(brackets: *const Brackets, open: u32) ?u32 {
        assert(open < brackets.count());
        assert(is_single_less(brackets.tokens[open], brackets.source));

        return brackets.type_arguments_close(.{
            .base = brackets.depth_of(open),
            .open = open,
            .until = brackets.count(),
        });
    }

    fn type_arguments_close(brackets: *const Brackets, bounds: OpenScan) ?u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(bounds.open < bounds.until);
        assert(bounds.until <= tokens.len);
        assert(is_single_less(tokens[bounds.open], source));

        const before = significant_previous(tokens, bounds.open) orelse return null;
        if (!brackets.opens_type_arguments(.{ .before = before, .open = bounds.open })) return null;

        var angle_depth: u32 = 1;
        var cursor = bounds.open + 1;

        while (cursor < bounds.until) : (cursor += 1) {
            if (brackets.depth_of(cursor) > bounds.base) continue;

            const token = tokens[cursor];

            if (is_single_less(token, source)) {
                angle_depth += 1;

                continue;
            }

            const closers = greater_run_count(token, source);

            if (closers > 0) {
                if (closers > angle_depth) return null;

                angle_depth -= closers;

                if (angle_depth == 0) {
                    if (starts_type_parameters(tokens[before], source)) return cursor;

                    if (!is_type_arguments_follower(source, tokens, .{
                        .close = cursor,
                        .until = bounds.until,
                    })) return null;

                    return cursor;
                }

                continue;
            }

            if (angle_breaks(token)) return null;
        }

        assert(cursor == bounds.until);

        return null;
    }

    fn comprehension_in(brackets: *const Brackets, bounds: OpenScan) ?u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(bounds.open < bounds.until);
        assert(bounds.until <= tokens.len);

        var cursor = bounds.open + 1;

        while (cursor < bounds.until) : (cursor += 1) {
            if (brackets.depth_of(cursor) > bounds.base) continue;

            const token = tokens[cursor];

            if (token.is_keyword(.other)) {
                if (std.mem.eql(u8, token.text(source), "in")) {
                    assert(cursor > bounds.open);

                    return cursor;
                }
            }

            if (!is_comprehension_target(token)) return null;
        }

        assert(cursor == bounds.until);

        return null;
    }

    pub fn arguments_of(brackets: *const Brackets, start: u32) ?Range {
        const tokens = brackets.tokens;

        assert(start <= tokens.len);

        var open = start;

        while (open < tokens.len) : (open += 1) {
            if (tokens[open].is_punctuation(.paren_open)) break;

            switch (tokens[open].kind) {
                .block_start, .block_end, .newline => return null,
                else => {},
            }
        }

        if (open == tokens.len) return null;

        const close = brackets.partner_of(open) orelse return null;

        assert(tokens[open].is_punctuation(.paren_open));
        assert(close > open);

        return .{ .first = open, .last = close };
    }

    pub fn build(
        brackets: *Brackets,
        language: Language,
        source: []const u8,
        tokens: []const Token,
    ) CapacityError!void {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len <= brackets.partners.capacity());

        brackets.reset(@intCast(tokens.len));
        brackets.language = language;
        brackets.source = source;
        brackets.tokens = tokens;

        var stack: [depth_max]Open = undefined;
        var depth: u32 = 0;
        var enclosing: Enclosing = .outermost;
        var exceeded = false;

        for (tokens, 0..) |token, position| {
            const index: u32 = @intCast(position);

            brackets.commas.push(enclosing.commas);
            brackets.openers.push(enclosing.open);

            const classified = classify(source, token) orelse {
                brackets.depths.buffer[index] = depth;
                enclosing.commas += @intFromBool(token.is_punctuation(.comma));

                continue;
            };

            enclosing = .{ .commas = 0, .open = if (classified.opens) index else none };

            if (classified.opens) {
                brackets.depths.buffer[index] = depth;

                if (depth < depth_max) {
                    stack[depth] = .{ .bracket = classified.bracket, .position = index };
                } else {
                    exceeded = true;
                }

                depth += 1;

                continue;
            }

            if (depth == 0) continue;

            depth -= 1;
            brackets.depths.buffer[index] = depth;

            if (depth >= depth_max) continue;
            if (stack[depth].bracket != classified.bracket) continue;

            const open = stack[depth].position;

            brackets.partners.buffer[open] = index;
            brackets.partners.buffer[index] = open;
            enclosing = brackets.enclosing_of(open);
        }

        brackets.enclosing_end = enclosing;

        assert(brackets.openers.count() == tokens.len);
        assert(brackets.depths.count() == tokens.len);

        if (exceeded) return error.DepthExceeded;
    }

    fn clear(brackets: *Brackets) void {
        brackets.commas.clear();
        brackets.depths.clear();
        brackets.enclosing_end = .outermost;
        brackets.openers.clear();
        brackets.partners.clear();
        brackets.source = &.{};
        brackets.tokens = &.{};

        assert(brackets.count() == 0);
    }

    pub fn count(brackets: *const Brackets) u32 {
        assert(brackets.depths.count() == brackets.partners.count());
        assert(brackets.partners.count() <= brackets.partners.capacity());

        return brackets.partners.count();
    }

    pub fn depth_of(brackets: *const Brackets, token: u32) u32 {
        assert(token < brackets.count());

        const depth = brackets.depths.get(token);

        assert(depth <= token);

        return depth;
    }

    pub fn enclosing_at(brackets: *const Brackets, offset: u32) ?Enclosing {
        assert(offset < none);

        const tokens = brackets.tokens;

        assert(brackets.count() == tokens.len);

        const cursor = stream.index_starting_from(Token, tokens, offset);
        const outside = cursor == tokens.len;
        const found = if (outside) brackets.enclosing_end else brackets.enclosing_of(cursor);
        if (found.open == none) return null;

        assert(found.open < cursor);

        return found;
    }

    fn enclosing_of(brackets: *const Brackets, token: u32) Enclosing {
        assert(token < brackets.tokens.len);

        const found: Enclosing = .{
            .commas = brackets.commas.get(token),
            .open = brackets.openers.get(token),
        };

        assert(found.commas <= token);
        if (found.open != none) assert(found.open < token);

        return found;
    }

    pub fn modifier_start(
        brackets: *const Brackets,
        source: []const u8,
        scan: ModifierScan,
    ) u32 {
        const tokens = brackets.tokens;

        assert(scan.index < tokens.len);
        assert(tokens[scan.index].end() <= source.len);
        assert(scan.skip_count_max > 0);

        var first = scan.index;
        var skipped: u32 = 0;

        while (first > 0) : (skipped += 1) {
            if (skipped == scan.skip_count_max) break;

            var before = first - 1;

            if (tokens[before].is_punctuation(.paren_close)) {
                const open = brackets.open_of(before) orelse break;

                assert(open < before);

                if (open == 0) break;

                before = open - 1;
            }

            if (!tokens[before].is_keyword(.other)) break;
            if (!stream.shares_a_line(tokens[before .. first + 1], source)) break;

            first = before;
        }

        assert(first <= scan.index);
        assert(skipped <= scan.skip_count_max);
        if (first < scan.index) assert(tokens[first].is_keyword(.other));

        return first;
    }

    pub fn open_of(brackets: *const Brackets, close: u32) ?u32 {
        assert(close < brackets.count());

        const partner = brackets.partner_of(close) orelse return null;
        if (partner > close) return null;

        assert(partner < close);

        return partner;
    }

    fn opens_type_arguments(
        brackets: *const Brackets,
        bounds: struct { before: u32, open: u32 },
    ) bool {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(bounds.before < bounds.open);
        assert(bounds.open < tokens.len);

        const token = tokens[bounds.before];

        return switch (brackets.language) {
            .rust => is_double_colon(token, source),
            .typescript => opens: {
                if (starts_type_parameters(token, source)) break :opens true;
                if (token.end() != tokens[bounds.open].offset) break :opens false;

                break :opens ends_type_target(token, source);
            },
            else => false,
        };
    }

    pub fn partner_of(brackets: *const Brackets, token: u32) ?u32 {
        assert(token < brackets.count());

        const partner = brackets.partners.get(token);
        if (partner == none) return null;

        assert(partner < brackets.count());
        assert(partner != token);
        assert(brackets.partners.get(partner) == token);

        return partner;
    }

    pub fn receiver_start(brackets: *const Brackets, start: u32) u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(start < tokens.len);
        assert(brackets.count() == tokens.len);

        var first = start;
        var saw_call = false;

        for (0..tokens.len) |_| {
            const dot = significant_previous(tokens, first) orelse break;
            if (!is_member_dot(tokens[dot], source)) break;

            const value = brackets.receiver_step(dot, &saw_call);

            assert(value < first);

            first = value;

            if (first == dot) break;
        }

        if (saw_call) {
            for (0..tokens.len) |_| {
                const before = significant_previous(tokens, first) orelse break;
                if (!is_new_keyword(source, tokens, before)) break;

                first = before;
            }
        }

        assert(first <= start);

        return first;
    }

    fn receiver_step(brackets: *const Brackets, dot: u32, saw_call: *bool) u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(dot < tokens.len);
        assert(is_member_dot(tokens[dot], source));

        var cursor = significant_previous(tokens, dot) orelse return dot;

        for (0..tokens.len) |_| {
            switch (peel_postfix(source, tokens, cursor)) {
                .before => |next| {
                    assert(next < cursor);

                    cursor = next;

                    continue;
                },
                .empty => return dot,
                .none => {},
            }

            if (brackets.group_open_at(cursor)) |open| {
                assert(open < cursor);

                const is_paren = tokens[open].is_punctuation(.paren_open);

                switch (brackets.group_prefix(open)) {
                    .done => |head| {
                        assert(head <= open);

                        if (is_paren) saw_call.* = true;

                        return head;
                    },
                    .step => |next| {
                        assert(next < open);

                        if (is_paren) saw_call.* = true;

                        cursor = next;

                        continue;
                    },
                    .stop => return open,
                }
            }

            if (tokens[cursor].kind == .string) return brackets.string_start(cursor);
            if (is_receiver_atom(source, tokens, cursor)) {
                return value_start(source, tokens, cursor);
            }

            return dot;
        }

        unreachable;
    }

    fn group_open_at(brackets: *const Brackets, cursor: u32) ?u32 {
        const tokens = brackets.tokens;

        assert(cursor < tokens.len);
        assert(brackets.count() == tokens.len);

        if (tokens[cursor].closes_a_group()) return brackets.open_of(cursor);

        if (tokens[cursor].kind == .block_end) {
            if (tokens[cursor].length == 0) return null;
            return brackets.open_of(cursor) orelse block_open(tokens, cursor);
        }

        return null;
    }

    fn group_prefix(brackets: *const Brackets, open: u32) Prefix {
        const tokens = brackets.tokens;

        assert(open < tokens.len);
        assert(brackets.count() == tokens.len);

        const before = significant_previous(tokens, open) orelse return .stop;
        const group: GroupContext = .{ .before = before, .open = open };
        const token = tokens[open];

        if (token.is_punctuation(.paren_open)) return brackets.paren_prefix(group);

        if (token.is_punctuation(.bracket_open)) {
            if (is_brace_open(brackets.source, token)) return .stop;
            return brackets.bracket_prefix(group);
        }

        if (token.kind == .block_start) return brackets.brace_prefix(group);

        return .stop;
    }

    fn paren_prefix(brackets: *const Brackets, group: GroupContext) Prefix {
        assert(group.before < group.open);

        const tokens = brackets.tokens;
        const source = brackets.source;
        const before = group.before;

        assert(tokens[group.open].is_punctuation(.paren_open));

        const token = tokens[before];

        if (token.kind == .identifier) return .{ .step = before };

        if (token.is_keyword(.other)) {
            if (is_callable_keyword(source, tokens, before)) return .{ .step = before };
            return .stop;
        }

        if (token.is_punctuation(.paren_close)) {
            if (brackets.is_header_paren(before)) return .stop;
            return .{ .step = before };
        }

        if (is_square_close(source, token)) return .{ .step = before };
        if (is_postfix_before_group(source, tokens, group)) return .{ .step = before };

        if (is_single_bang(token, source)) {
            if (macro_head(source, tokens, before)) |head| return .{ .done = head };
            if (is_postfix_bang(source, tokens, before)) return .{ .step = before };
            return .stop;
        }

        if (token.is_punctuation(.greater)) {
            if (generic_before_group(source, tokens, before)) |head| return .{ .step = head };
            return .stop;
        }

        return .stop;
    }

    fn bracket_prefix(brackets: *const Brackets, group: GroupContext) Prefix {
        assert(group.before < group.open);

        const tokens = brackets.tokens;
        const source = brackets.source;
        const before = group.before;

        assert(tokens[group.open].is_punctuation(.bracket_open));

        const token = tokens[before];

        if (token.kind == .identifier) return .{ .step = before };

        if (token.kind == .string) {
            if (is_interpolation_open(source, token)) return .stop;
            return .{ .step = before };
        }

        if (token.is_keyword(.other)) {
            if (is_value_keyword(source, tokens, before)) return .{ .step = before };
            return .stop;
        }

        if (token.is_punctuation(.paren_close)) {
            if (brackets.is_header_paren(before)) return .stop;
            return .{ .step = before };
        }

        if (token.is_punctuation(.bracket_close)) return .{ .step = before };

        if (token.kind == .block_end) {
            if (token.length == 0) return .stop;

            if (has_newline_between(source, &.{ .first = token, .second = tokens[group.open] })) {
                return .stop;
            }

            if (brackets.is_statement_brace(before)) return .stop;
            return .{ .step = before };
        }

        if (is_postfix_before_group(source, tokens, group)) return .{ .step = before };

        if (is_single_bang(token, source)) {
            if (macro_head(source, tokens, before)) |head| return .{ .done = head };
            if (is_postfix_bang(source, tokens, before)) return .{ .step = before };
            return .stop;
        }

        return .stop;
    }

    fn brace_prefix(brackets: *const Brackets, group: GroupContext) Prefix {
        assert(group.before < group.open);

        const tokens = brackets.tokens;
        const before = group.before;

        assert(tokens[group.open].kind == .block_start);

        if (tokens[group.open].length != 1) return .stop;

        const token = tokens[before];

        if (token.kind == .identifier) {
            if (brackets.array_type_start(before)) |head| return .{ .done = head };
            return .{ .step = before };
        }

        if (token.is_keyword(.@"struct")) return .{ .done = before };

        if (token.is_punctuation(.paren_close)) {
            const paren_open = brackets.open_of(before) orelse return .stop;
            const head = significant_previous(tokens, paren_open) orelse return .stop;

            if (tokens[head].kind == .identifier) return .{ .step = before };
            if (tokens[head].is_keyword(.@"struct")) return .{ .done = head };
            return .stop;
        }

        const source = brackets.source;

        if (is_single_bang(token, source)) {
            if (macro_head(source, tokens, before)) |head| return .{ .done = head };
            return .stop;
        }

        if (token.is_punctuation(.greater)) {
            if (generic_before_group(source, tokens, before)) |head| return .{ .step = head };
            return .stop;
        }

        return .stop;
    }

    fn array_type_start(brackets: *const Brackets, name: u32) ?u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(name < tokens.len);
        assert(tokens[name].kind == .identifier);

        var cursor = path_start(source, tokens, name);

        for (0..tokens.len) |_| {
            const dot = significant_previous(tokens, cursor) orelse break;
            if (!is_single_dot(tokens[dot], source)) break;

            const owner = significant_previous(tokens, dot) orelse break;
            if (tokens[owner].kind != .identifier) break;

            cursor = path_start(source, tokens, owner);
        }

        var head: ?u32 = null;

        for (0..tokens.len) |_| {
            const close = significant_previous(tokens, cursor) orelse break;
            if (!is_square_close(source, tokens[close])) break;
            if (has_newline_between(
                source,
                &.{ .first = tokens[close], .second = tokens[cursor] },
            )) break;

            const open = brackets.open_of(close) orelse break;

            if (significant_previous(tokens, open)) |before_open| {
                if (is_hash(tokens[before_open], source)) break;
            }

            assert(open < cursor);

            head = open;
            cursor = open;
        }

        return head;
    }

    fn is_header_paren(brackets: *const Brackets, close: u32) bool {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(close < tokens.len);
        assert(tokens[close].is_punctuation(.paren_close));

        const open = brackets.open_of(close) orelse return false;
        const before = significant_previous(tokens, open) orelse return false;

        if (is_single_colon(tokens[before], source)) {
            const colon_before = significant_previous(tokens, before) orelse return false;
            if (is_single_pipe(tokens[colon_before], source)) return true;
            if (!tokens[colon_before].is_punctuation(.paren_close)) return false;

            const loop_open = brackets.open_of(colon_before) orelse return false;
            const loop_head = significant_previous(tokens, loop_open) orelse return false;
            return tokens[loop_head].is_keyword(.loop);
        }

        return switch (tokens[before].kind) {
            .keyword => |keyword| switch (keyword) {
                .branch, .except, .loop, .match => true,
                else => false,
            },
            else => false,
        };
    }

    fn is_statement_brace(brackets: *const Brackets, close: u32) bool {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(close < tokens.len);
        assert(tokens[close].kind == .block_end);

        const open = brackets.open_of(close) orelse block_open(tokens, close) orelse return false;
        if (tokens[open].length != 1) return false;

        const before = significant_previous(tokens, open) orelse return false;

        if (tokens[before].is_punctuation(.paren_close)) return brackets.is_header_paren(before);
        if (is_single_pipe(tokens[before], source)) return true;

        return switch (tokens[before].kind) {
            .keyword => |keyword| switch (keyword) {
                .branch_else, .loop_unbounded, .@"try" => true,
                else => false,
            },
            else => false,
        };
    }

    fn string_start(brackets: *const Brackets, start: u32) u32 {
        const tokens = brackets.tokens;
        const source = brackets.source;

        assert(start < tokens.len);
        assert(tokens[start].kind == .string);

        var cursor = start;

        for (0..tokens.len) |_| {
            const before = significant_previous(tokens, cursor) orelse break;
            const token = tokens[before];

            if (token.kind == .string) {
                if (is_interpolation_open(source, token)) break;

                cursor = before;

                continue;
            }

            if (!is_adjacent_brace_close(
                source,
                &.{ .first = token, .second = tokens[cursor] },
            )) break;

            const open = brackets.open_of(before) orelse break;

            assert(open < before);

            const prefix = significant_previous(tokens, open) orelse break;
            if (tokens[prefix].end() != tokens[open].offset) break;

            const continues = (tokens[prefix].kind == .string and
                !is_interpolation_open(source, tokens[prefix])) or
                is_brace_close(source, tokens[prefix]);

            if (!continues) break;

            cursor = open;
        }

        assert(cursor <= start);

        return cursor;
    }

    fn reset(brackets: *Brackets, token_count: u32) void {
        assert(token_count <= brackets.partners.capacity());

        brackets.clear();

        for (0..token_count) |_| {
            brackets.depths.push(0);
            brackets.partners.push(none);
        }

        assert(brackets.count() == token_count);
    }

    pub fn block_open(tokens: []const Token, close: u32) ?u32 {
        assert(close < tokens.len);
        assert(tokens[close].kind == .block_end);

        var depth: u32 = 0;
        var cursor = close + 1;

        while (cursor > 0) {
            cursor -= 1;

            if (tokens[cursor].kind == .block_end) depth += 1;

            if (tokens[cursor].kind == .block_start) {
                depth -|= 1;

                if (depth == 0) return cursor;
            }
        }

        assert(cursor == 0);

        return null;
    }

    pub fn classify(source: []const u8, token: Token) ?Classified {
        assert(source.len <= std.math.maxInt(u32));
        assert(token.end() <= source.len);

        const result: ?Classified = switch (token.kind) {
            .punctuation => |punctuation| switch (punctuation) {
                .paren_open => .{ .bracket = .paren, .opens = true },
                .paren_close => .{ .bracket = .paren, .opens = false },
                .bracket_open => .{ .bracket = .square, .opens = true },
                .bracket_close => .{ .bracket = .square, .opens = false },
                .other => brace_of(source, token),
                else => null,
            },
            .block_end, .block_start => brace_of(source, token),
            .comment, .identifier, .keyword, .newline, .number, .string => null,
        };

        if (result != null) assert(token.length > 0);
        if (result == null) assert(!token.is_punctuation(.paren_open));

        return result;
    }
};

const Postfix = union(enum) {
    before: u32,
    empty,
    none,
};

const Prefix = union(enum) {
    done: u32,
    step: u32,
    stop,
};

const Built = struct {
    lexed: Lexed,
    pairs: Brackets,

    fn init(language: Language, source: []const u8) !Built {
        assert(source.len <= std.math.maxInt(u32));
        assert(language.lexes());

        var lexed: Lexed = try .init(language, source);
        errdefer lexed.deinit();

        var pairs: Brackets = try .init(std.testing.allocator, token_count_test_max);
        errdefer pairs.deinit(std.testing.allocator);

        try pairs.build(language, source, lexed.tokens.slice());

        assert(pairs.count() == lexed.tokens.slice().len);

        return .{ .lexed = lexed, .pairs = pairs };
    }

    fn deinit(built: *Built) void {
        assert(built.pairs.count() == built.tokens().len);

        built.pairs.deinit(std.testing.allocator);
        built.lexed.deinit();
    }

    fn tokens(built: *const Built) []const Token {
        return built.lexed.tokens.slice();
    }

    fn word_at(built: *const Built, word: []const u8, ordinal: u32) u32 {
        assert(ordinal > 0);
        assert(word.len <= std.math.maxInt(u32));

        var seen: u32 = 0;

        for (built.tokens(), 0..) |token, index| {
            if (!std.mem.eql(u8, token.text(built.lexed.source), word)) continue;

            seen += 1;

            if (seen == ordinal) {
                assert(index < built.tokens().len);

                return @intCast(index);
            }
        }

        unreachable;
    }

    fn punctuation_last(built: *const Built, punctuation: Token.Punctuation) u32 {
        assert(punctuation != .other);

        var found: ?u32 = null;

        for (built.tokens(), 0..) |token, index| {
            if (token.is_punctuation(punctuation)) found = @intCast(index);
        }

        return found.?;
    }

    fn text_of(built: *const Built, index: u32) []const u8 {
        assert(index < built.tokens().len);

        return built.tokens()[index].text(built.lexed.source);
    }
};

const TokenPair = struct {
    first: Token,
    second: Token,
};

pub const depth_max: u32 = 256;
const none = std.math.maxInt(u32);
const token_count_test_max = 4_096;

fn brace_of(source: []const u8, token: Token) ?Brackets.Classified {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    if (token.offset >= source.len) return null;
    if (token.end() > source.len) return null;

    if (token.length == 2) {
        if (token.kind != .block_start) return null;
        if (source[token.offset] != '$') return null;
        if (source[token.offset + 1] != '{') return null;
        return .{ .bracket = .brace, .opens = true };
    }

    if (token.length != 1) return null;

    return switch (source[token.offset]) {
        '{' => .{ .bracket = .brace, .opens = true },
        '}' => .{ .bracket = .brace, .opens = false },
        else => null,
    };
}

fn is_try(token: Token, source: []const u8) bool {
    if (token.length != 1) return false;
    if (token.offset >= source.len) return false;
    return source[token.offset] == '?';
}

fn bracket_of(source: []const u8, token: Token) ?Brackets.Bracket {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    const classified = Brackets.classify(source, token) orelse return null;
    return classified.bracket;
}

fn angle_open(tokens: []const Token, close: u32) ?u32 {
    assert(close < tokens.len);
    assert(tokens[close].is_punctuation(.greater));

    return angle_open_in(&.{ .close = close, .source = null, .tokens = tokens });
}

fn greater_closers_of(source: ?[]const u8, token: Token) u32 {
    assert(token.length <= std.math.maxInt(u32) - token.offset);
    assert(token.is_punctuation(.greater));
    if (source) |text| assert(token.end() <= text.len);

    if (source) |text| return greater_run_count(token, text);
    return if (token.length == 1) 1 else 0;
}

fn angle_open_in(
    held: *const struct { close: u32, source: ?[]const u8, tokens: []const Token },
) ?u32 {
    assert(held.close < held.tokens.len);
    assert(held.tokens[held.close].is_punctuation(.greater));

    const close = held.close;
    const source = held.source;
    const tokens = held.tokens;

    if (greater_closers_of(source, tokens[close]) == 0) return null;

    var angle_depth: u32 = 0;
    var group_depth: u32 = 0;
    var cursor = close + 1;

    while (cursor > 0) {
        cursor -= 1;

        const token = tokens[cursor];

        switch (token.kind) {
            .block_end, .block_start => if (token.length == 0) return null,
            else => {},
        }

        if (token.closes_a_group_or_block()) {
            group_depth += 1;

            continue;
        }

        if (token.opens_a_group_or_block()) {
            if (group_depth == 0) return null;

            group_depth -= 1;

            continue;
        }

        if (group_depth > 0) continue;

        if (token.is_punctuation(.greater)) {
            const closers = greater_closers_of(source, token);
            if (closers == 0) return null;

            angle_depth += closers;

            continue;
        }

        if (token.is_punctuation(.less)) {
            if (token.length != 1) return null;

            angle_depth -|= 1;

            if (angle_depth == 0) return cursor;

            continue;
        }

        if (angle_breaks(token)) return null;
    }

    assert(cursor == 0);

    return null;
}

fn angle_breaks(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    const breaks = switch (token.kind) {
        .newline => true,
        .punctuation => |punctuation| switch (punctuation) {
            .ampersand_double,
            .assign_declare,
            .bar_double,
            .equal,
            .greater_equal,
            .less_equal,
            .not_equal,
            .semicolon,
            => true,
            .bang => token.length != 1,
            else => false,
        },
        .keyword => |keyword| switch (keyword) {
            .assert,
            .branch,
            .branch_else,
            .@"break",
            .@"continue",
            .declare,
            .except,
            .global,
            .goto,
            .import,
            .lambda,
            .loop_unbounded,
            .match,
            .@"return",
            .@"struct",
            .@"try",
            => true,
            .constant, .function, .loop, .mutable, .other => false,
        },
        .block_end, .block_start, .comment, .identifier, .number, .string => false,
    };

    if (breaks) assert(token.kind != .identifier);

    return breaks;
}

fn generic_before_group(source: []const u8, tokens: []const Token, greater: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(greater < tokens.len);
    assert(tokens[greater].is_punctuation(.greater));

    const opened = angle_open_in(&.{
        .close = greater,
        .source = source,
        .tokens = tokens,
    }) orelse return null;

    assert(opened < greater);

    const prefix = significant_previous(tokens, opened) orelse return null;

    if (is_double_colon(tokens[prefix], source)) {
        const segment = significant_previous(tokens, prefix) orelse return null;
        if (!is_path_segment(source, tokens[segment])) return null;
        return segment;
    }

    if (is_question_dot(tokens[prefix], source)) {
        if (tokens[prefix].end() != tokens[opened].offset) return null;
        return prefix;
    }

    if (tokens[prefix].kind != .identifier) return null;
    if (tokens[prefix].end() != tokens[opened].offset) return null;
    return prefix;
}

fn greater_run_count(token: Token, source: []const u8) u32 {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.greater)) return 0;
    if (token.length == 0) return 0;
    if (token.length > 3) return 0;

    for (token.text(source)) |byte| {
        if (byte != '>') return 0;
    }

    return token.length;
}

fn has_newline_between(source: []const u8, pair: *const TokenPair) bool {
    assert(pair.first.end() <= source.len);
    assert(pair.second.end() <= source.len);

    if (pair.first.end() >= pair.second.offset) return false;
    return std.mem.findScalar(u8, source[pair.first.end()..pair.second.offset], '\n') != null;
}

fn is_adjacent_brace_close(source: []const u8, pair: *const TokenPair) bool {
    assert(pair.first.end() <= source.len);
    assert(pair.second.end() <= source.len);

    if (!is_brace_close(source, pair.first)) return false;
    return pair.first.end() == pair.second.offset;
}

fn is_brace_close(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.bracket_close)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '}';
}

fn is_brace_open(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.bracket_open)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '{';
}

fn is_callable_keyword(source: []const u8, tokens: []const Token, index: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);

    const word = tokens[index].text(source);
    if (std.mem.eql(u8, word, "self")) return true;
    if (std.mem.eql(u8, word, "super")) return true;
    if (!std.mem.eql(u8, word, "await")) return false;

    const before = significant_previous(tokens, index) orelse return false;
    return is_single_dot(tokens[before], source);
}

fn is_comprehension_target(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    const allowed = switch (token.kind) {
        .comment, .identifier => true,
        .punctuation => |punctuation| switch (punctuation) {
            .bracket_close, .bracket_open, .comma, .dot, .paren_close, .paren_open, .star => true,
            else => false,
        },
        .block_end, .block_start, .keyword, .newline, .number, .string => false,
    };

    if (allowed) assert(token.kind != .keyword);

    return allowed;
}

fn is_dot_star(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.dot)) return false;
    if (token.length != 2) return false;
    return std.mem.eql(u8, token.text(source), ".*");
}

fn is_double_colon(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.colon)) return false;
    if (token.length != 2) return false;
    return std.mem.eql(u8, token.text(source), "::");
}

fn is_for_keyword(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_keyword(.loop)) return false;
    return std.mem.eql(u8, token.text(source), "for");
}

fn is_hash(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.other)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '#';
}

fn is_interpolation_open(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (brace_of(source, token) != null) return true;
    return std.mem.eql(u8, token.text(source), "${");
}

fn is_path_segment(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (token.kind == .identifier) return true;
    if (!token.is_keyword(.other)) return false;

    const word = token.text(source);
    if (std.mem.eql(u8, word, "crate")) return true;
    if (std.mem.eql(u8, word, "self")) return true;
    return std.mem.eql(u8, word, "super");
}

fn is_postfix_before_group(
    source: []const u8,
    tokens: []const Token,
    group: Brackets.GroupContext,
) bool {
    assert(group.before < group.open);
    assert(group.open < tokens.len);

    if (is_dot_star(tokens[group.before], source)) return true;
    if (is_question_dot(tokens[group.before], source)) return true;
    if (!is_try(tokens[group.before], source)) return false;

    const previous = significant_previous(tokens, group.before) orelse return false;
    if (is_single_dot(tokens[previous], source)) return true;
    if (tokens[group.before].end() != tokens[group.open].offset) return false;
    if (tokens[previous].end() != tokens[group.before].offset) return false;
    return tokens[previous].kind == .identifier or tokens[previous].closes_a_group();
}

fn is_member_dot(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    return is_single_dot(token, source) or is_question_dot(token, source);
}

fn is_new_keyword(source: []const u8, tokens: []const Token, index: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);

    const token = tokens[index];
    if (!token.is_keyword(.other)) return false;
    if (!std.mem.eql(u8, token.text(source), "new")) return false;

    const before = significant_previous(tokens, index) orelse return true;
    if (is_member_dot(tokens[before], source)) return false;
    return !is_double_colon(tokens[before], source);
}

fn is_postfix_bang(source: []const u8, tokens: []const Token, bang: u32) bool {
    assert(bang < tokens.len);
    assert(is_single_bang(tokens[bang], source));

    const before = significant_previous(tokens, bang) orelse return false;

    if (has_newline_between(source, &.{ .first = tokens[before], .second = tokens[bang] })) {
        return false;
    }

    const token = tokens[before];
    if (token.closes_a_group()) return true;
    if (is_single_bang(token, source)) return true;
    if (token.kind == .string) return true;
    return is_receiver_atom(source, tokens, before);
}

fn is_python_lambda(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_keyword(.lambda)) return false;
    return std.mem.eql(u8, token.text(source), "lambda");
}

fn is_question_dot(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.other)) return false;
    if (token.length != 2) return false;
    return std.mem.eql(u8, token.text(source), "?.");
}

fn starts_type_parameters(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (token.is_punctuation(.paren_open)) return true;
    if (token.is_punctuation(.comma)) return true;

    const text = token.text(source);

    for ([_][]const u8{ "async", "class", "function" }) |word| {
        if (std.mem.eql(u8, text, word)) return true;
    }

    return false;
}

fn ends_type_target(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    return switch (token.kind) {
        .identifier => true,
        .punctuation => |punctuation| switch (punctuation) {
            .bang => token.length == 1,
            .bracket_close, .paren_close => true,
            else => is_question_dot(token, source),
        },
        else => false,
    };
}

fn is_single_less(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.less)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '<';
}

fn is_type_arguments_follower(
    source: []const u8,
    tokens: []const Token,
    bounds: struct { close: u32, until: u32 },
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(bounds.close < bounds.until);
    assert(bounds.until <= tokens.len);

    const next = significant_next(tokens, .{
        .after = bounds.close,
        .until = bounds.until,
    }) orelse return true;

    const token = tokens[next];

    if (has_newline_between(source, &.{ .first = tokens[bounds.close], .second = token })) {
        return true;
    }

    return switch (token.kind) {
        .block_end, .block_start => true,
        .string => token.length > 0 and source[token.offset] == '`',
        .punctuation => |punctuation| switch (punctuation) {
            .ampersand,
            .ampersand_double,
            .bang,
            .bar_double,
            .bracket_close,
            .bracket_open,
            .colon,
            .comma,
            .dot,
            .equal,
            .not_equal,
            .paren_close,
            .paren_open,
            .semicolon,
            => true,
            .other => is_type_follower_operator(token.text(source)),
            else => false,
        },
        .identifier => is_type_follower_word(token.text(source)),
        .keyword => |keyword| keyword == .other and is_type_follower_word(token.text(source)),
        .comment, .newline, .number => false,
    };
}

fn is_type_follower_operator(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const operators = [_][]const u8{ "::", "=>", "?", "?.", "??", "|" };

    for (operators) |operator| {
        assert(operator.len > 0);

        if (std.mem.eql(u8, text, operator)) return true;
    }

    return false;
}

fn is_type_follower_word(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const words = [_][]const u8{ "as", "extends", "in", "instanceof", "is", "satisfies" };

    for (words) |word| {
        assert(word.len > 0);

        if (std.mem.eql(u8, text, word)) return true;
    }

    return false;
}

fn significant_next(tokens: []const Token, bounds: struct { after: u32, until: u32 }) ?u32 {
    assert(bounds.after < bounds.until);
    assert(bounds.until <= tokens.len);

    var cursor = bounds.after + 1;

    while (cursor < bounds.until) : (cursor += 1) {
        const kind = tokens[cursor].kind;
        if (kind == .comment) continue;
        if (kind == .newline) continue;

        assert(cursor > bounds.after);
        assert(cursor < bounds.until);

        return cursor;
    }

    assert(cursor == bounds.until);

    return null;
}

fn is_receiver_atom(source: []const u8, tokens: []const Token, index: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);

    return switch (tokens[index].kind) {
        .identifier, .number => true,
        .keyword => |keyword| keyword == .other and is_value_keyword(source, tokens, index),
        else => false,
    };
}

fn is_single_bang(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.bang)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '!';
}

fn is_single_colon(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.colon)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == ':';
}

fn is_single_dot(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.dot)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '.';
}

fn is_single_pipe(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.other)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == '|';
}

fn is_square_close(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!token.is_punctuation(.bracket_close)) return false;
    if (token.length != 1) return false;
    return source[token.offset] == ']';
}

fn is_value_keyword(source: []const u8, tokens: []const Token, index: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);

    const word = tokens[index].text(source);
    if (std.mem.eql(u8, word, "self")) return true;
    if (std.mem.eql(u8, word, "this")) return true;
    if (std.mem.eql(u8, word, "super")) return true;
    if (std.mem.eql(u8, word, "context")) return true;
    if (!std.mem.eql(u8, word, "await")) return false;

    const before = significant_previous(tokens, index) orelse return false;
    return is_single_dot(tokens[before], source);
}

fn macro_head(source: []const u8, tokens: []const Token, bang: u32) ?u32 {
    assert(bang < tokens.len);
    assert(is_single_bang(tokens[bang], source));

    const name = significant_previous(tokens, bang) orelse return null;

    if (has_newline_between(source, &.{ .first = tokens[name], .second = tokens[bang] })) {
        return null;
    }

    const named = tokens[name].kind == .identifier or tokens[name].is_keyword(.assert);
    if (!named) return null;

    const head = path_start(source, tokens, name);

    assert(head <= name);

    return head;
}

fn names_a_metavariable(source: []const u8, pair: *const TokenPair) bool {
    assert(pair.first.end() <= source.len);
    assert(pair.second.end() <= source.len);

    if (!pair.first.is_punctuation(.other)) return false;
    if (pair.first.length != 1) return false;
    if (source[pair.first.offset] != '$') return false;
    if (pair.second.kind != .identifier) return false;
    return pair.first.end() == pair.second.offset;
}

fn path_start(source: []const u8, tokens: []const Token, start: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(start < tokens.len);

    var cursor = start;

    for (0..tokens.len) |_| {
        const separator = significant_previous(tokens, cursor) orelse break;
        if (!is_double_colon(tokens[separator], source)) break;

        cursor = separator;

        const before = significant_previous(tokens, separator) orelse break;

        if (is_path_segment(source, tokens[before])) {
            cursor = before;

            continue;
        }

        if (!tokens[before].is_punctuation(.greater)) break;

        const opened = angle_open_in(&.{
            .close = before,
            .source = source,
            .tokens = tokens,
        }) orelse break;

        assert(opened < before);

        cursor = opened;

        const prefix = significant_previous(tokens, opened) orelse break;

        const segment = if (is_double_colon(tokens[prefix], source))
            significant_previous(tokens, prefix) orelse break
        else
            prefix;

        if (!is_path_segment(source, tokens[segment])) break;

        cursor = segment;
    }

    assert(cursor <= start);
    if (cursor < start) assert(tokens[cursor].kind != .newline);

    return cursor;
}

fn peel_postfix(source: []const u8, tokens: []const Token, cursor: u32) Postfix {
    assert(source.len <= std.math.maxInt(u32));
    assert(cursor < tokens.len);

    const token = tokens[cursor];

    if (is_dot_star(token, source)) {
        const next = significant_previous(tokens, cursor) orelse return .empty;
        return .{ .before = next };
    }

    if (is_question_dot(token, source)) {
        const next = significant_previous(tokens, cursor) orelse return .empty;
        return .{ .before = next };
    }

    if (is_single_bang(token, source)) {
        if (!is_postfix_bang(source, tokens, cursor)) return .none;

        const next = significant_previous(tokens, cursor) orelse return .empty;
        return .{ .before = next };
    }

    if (is_try(token, source)) {
        const before = significant_previous(tokens, cursor) orelse return .empty;

        if (is_single_dot(tokens[before], source)) {
            const next = significant_previous(tokens, before) orelse return .empty;
            return .{ .before = next };
        }

        return .{ .before = before };
    }

    return .none;
}

fn significant_previous(tokens: []const Token, before: u32) ?u32 {
    assert(before <= tokens.len);

    var cursor = before;

    while (cursor > 0) {
        cursor -= 1;

        if (tokens[cursor].kind != .comment) {
            assert(cursor < before);

            return cursor;
        }
    }

    assert(cursor == 0);

    return null;
}

fn value_start(source: []const u8, tokens: []const Token, start: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(start < tokens.len);

    const cursor = path_start(source, tokens, start);

    assert(cursor <= start);

    if (cursor == 0) return cursor;

    assert(cursor - 1 < tokens.len);

    const before = tokens[cursor - 1];
    const joins = before.kind == .punctuation and
        names_a_metavariable(source, &.{ .first = before, .second = tokens[cursor] });

    const first = if (joins) cursor - 1 else cursor;

    assert(first <= start);

    return first;
}

test Brackets {
    const gpa = std.testing.allocator;
    const source = "call(first, [second, third]);\n";
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    try tokens.lex(.of(.python), source);

    var brackets: Brackets = try .init(gpa, 64);
    defer brackets.deinit(gpa);

    try brackets.build(.python, source, tokens.slice());

    try std.testing.expectEqual(9, brackets.partner_of(1).?);
    try std.testing.expectEqual(8, brackets.partner_of(4).?);
    try std.testing.expectEqual(2, brackets.depth_of(5));
    try std.testing.expectEqual(null, brackets.partner_of(0));
}

test "a partner is mutual and kind matched" {
    const source = "fn f(a: [u8; 4]) -> Vec<u8> { let x = g(h([1, 2])); }\n";
    var built: Built = try .init(.rust, source);
    defer built.deinit();

    var matched: u32 = 0;

    for (built.tokens(), 0..) |token, position| {
        const index: u32 = @intCast(position);
        const partner = built.pairs.partner_of(index) orelse continue;

        try std.testing.expectEqual(index, built.pairs.partner_of(partner).?);
        const mate = built.tokens()[partner];

        try std.testing.expectEqual(bracket_of(source, token), bracket_of(source, mate));

        matched += 1;
    }

    try std.testing.expectEqual(12, matched);
}

test "a partner names the matching byte" {
    var built: Built = try .init(.python, "g(h([1, 2]))\n");
    defer built.deinit();

    const opener = built.word_at("(", 1);
    const partner = built.pairs.partner_of(opener).?;

    try std.testing.expectEqualStrings(")", built.text_of(partner));
    try std.testing.expect(partner > opener);
}

test "an unmatched bracket has no partner" {
    var built: Built = try .init(.python, "f((a)\n");
    defer built.deinit();

    try std.testing.expectEqual(null, built.pairs.partner_of(built.word_at("(", 1)));
}

test "a closer without an opener has no partner" {
    var built: Built = try .init(.python, "a)b\n");
    defer built.deinit();

    for (0..built.pairs.count()) |index| {
        try std.testing.expectEqual(null, built.pairs.partner_of(@intCast(index)));
    }
}

test "a crossed pair matches neither" {
    const source = "f([a)]\n";
    var built: Built = try .init(.python, source);
    defer built.deinit();

    for (built.tokens(), 0..) |token, position| {
        if (Brackets.classify(source, token) == null) continue;

        try std.testing.expectEqual(null, built.pairs.partner_of(@intCast(position)));
    }
}

test "a depth counts the brackets enclosing a token" {
    var built: Built = try .init(.python, "f(a, g(b), [c])\n");
    defer built.deinit();

    var commas: u32 = 0;

    for (built.tokens(), 0..) |token, position| {
        if (!token.is_punctuation(.comma)) continue;

        try std.testing.expectEqual(1, built.pairs.depth_of(@intCast(position)));

        commas += 1;
    }

    try std.testing.expectEqual(2, commas);
}

test "a brace pairs through the other punctuation kind" {
    var built: Built = try .init(.rust, "fn f() { if a { b(); } }\n");
    defer built.deinit();

    const partner = built.pairs.partner_of(built.word_at("{", 1)).?;

    try std.testing.expectEqualStrings("}", built.text_of(partner));
}

test "nesting past the bound is reported and the pairs it keeps stay consistent" {
    const gpa = std.testing.allocator;
    const open_count = depth_max + 8;
    const opens: [open_count]u8 = @splat('(');
    const closes: [open_count]u8 = @splat(')');
    const source = opens ++ closes ++ "\n";
    var lexed: Lexed = try .init(.zig, source);
    defer lexed.deinit();

    var pairs: Brackets = try .init(gpa, token_count_test_max);
    defer pairs.deinit(gpa);

    const outcome = pairs.build(.zig, source, lexed.tokens.slice());

    try std.testing.expectError(error.DepthExceeded, outcome);
    try std.testing.expectEqual(lexed.tokens.slice().len, pairs.count());
    try std.testing.expectEqual(2 * open_count - 1, pairs.partner_of(0).?);
    try std.testing.expectEqual(2 * open_count - depth_max, pairs.partner_of(depth_max - 1).?);
    try std.testing.expectEqual(null, pairs.partner_of(depth_max));

    for (0..pairs.count()) |position| {
        const index: u32 = @intCast(position);
        const partner = pairs.partner_of(index) orelse continue;

        try std.testing.expectEqual(index, pairs.partner_of(partner).?);
    }
}

test "every pair is properly nested on byte soup" {
    const alphabet = "()[]{}abc,.;\n ";
    var random: Random = .init(0x9E37_79B9_7F4A_7C15);
    var buffer: [128]u8 = undefined;

    for (0..256) |_| {
        const length = random.below(128);

        for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

        const source = buffer[0..length];
        var built: Built = try .init(.python, source);
        defer built.deinit();

        for (built.tokens(), 0..) |token, position| {
            const index: u32 = @intCast(position);
            const partner = built.pairs.partner_of(index) orelse continue;
            const mate = Brackets.classify(source, built.tokens()[partner]).?;
            const held = Brackets.classify(source, token).?;

            try std.testing.expectEqual(index, built.pairs.partner_of(partner).?);
            try std.testing.expectEqual(held.bracket, mate.bracket);
            try std.testing.expectEqual(held.opens, !mate.opens);
        }
    }
}

test "a generic argument list opens at its own angle" {
    var built: Built = try .init(.rust, "fn held(value: Map<Key<u32>, Value>) {\n}\n");
    defer built.deinit();

    const open = angle_open(built.tokens(), built.punctuation_last(.greater)).?;

    try std.testing.expect(built.tokens()[open].is_punctuation(.less));
    try std.testing.expectEqual(built.word_at("<", 1), open);
}

test "an unopened angle has no open" {
    var built: Built = try .init(.rust, "fn held(value: u32) {\n    let _ = 1 > 0;\n}\n");
    defer built.deinit();

    const close = built.word_at(">", 1);

    try std.testing.expectEqual(null, angle_open(built.tokens(), close));
}

test "an argument walk finds the one the index sits in" {
    const source = "fn held() {\n    call(first, second(inner, deep), third);\n}\n";
    var built: Built = try .init(.rust, source);
    defer built.deinit();

    const open = built.word_at("(", 2);
    const close = built.punctuation_last(.paren_close);
    const deep = built.word_at("deep", 1);
    const range = built.pairs.argument_around(.{ .first = open, .last = close }, deep);

    try std.testing.expectEqualStrings("second", built.text_of(range.first));
    try std.testing.expectEqualStrings(",", built.text_of(range.last));
}

test "the first argument is the one after the parenthesis" {
    var built: Built = try .init(.rust, "fn held() {\n    call(first, second);\n}\n");
    defer built.deinit();

    const open = built.word_at("(", 2);
    const close = built.punctuation_last(.paren_close);
    const held = built.word_at("first", 1);
    const range = built.pairs.argument_around(.{ .first = open, .last = close }, held);

    try std.testing.expectEqualStrings("first", built.text_of(range.first));
}

test "an argument ends at the comma of its own depth" {
    var built: Built = try .init(.rust, "fn held() {\n    call(first(a, b), second);\n}\n");
    defer built.deinit();

    const start = built.word_at("first", 1);
    const close = built.punctuation_last(.paren_close);
    const end = built.pairs.argument_end(start, .{ .first = start, .last = close });

    try std.testing.expect(built.tokens()[end].is_punctuation(.comma));
    try std.testing.expectEqualStrings("second", built.text_of(end + 1));
}

test "an argument with no comma ends where the walk does" {
    var built: Built = try .init(.rust, "fn held() {\n    call(only);\n}\n");
    defer built.deinit();

    const start = built.word_at("only", 1);
    const end = built.pairs.argument_end(start, .{ .first = start, .last = start + 1 });

    try std.testing.expectEqual(start + 1, end);
}

test "the enclosing bracket is the innermost opener and the commas at its level" {
    const source = "fn held() {\n    call(first, g(a, b), [1, 2], third);\n}\n";
    var built: Built = try .init(.rust, source);
    defer built.deinit();

    const tokens = built.tokens();
    const open = built.word_at("(", 2);
    const third = tokens[built.word_at("third", 1)].offset;
    const inside_call = tokens[built.word_at("b", 1)].offset;
    const after_open = tokens[open].offset + 1;
    const at_third = built.pairs.enclosing_at(third).?;
    const at_open = built.pairs.enclosing_at(after_open).?;

    try std.testing.expectEqual(Brackets.Enclosing{ .open = open, .commas = 3 }, at_third);
    try std.testing.expectEqual(Brackets.Enclosing{ .open = open, .commas = 0 }, at_open);
    try std.testing.expectEqual(null, built.pairs.enclosing_at(0));

    const body = built.pairs.enclosing_at(tokens[open].offset).?;

    try std.testing.expectEqualStrings("{", built.text_of(body.open));
    try std.testing.expectEqual(0, body.commas);

    const nested = built.pairs.enclosing_at(inside_call).?;
    const inner: Brackets.Enclosing = .{ .open = built.word_at("(", 3), .commas = 1 };

    try std.testing.expectEqual(inner, nested);

    const inside_list = tokens[built.word_at("2", 1)].offset;
    const list = built.pairs.enclosing_at(inside_list).?;

    try std.testing.expectEqualStrings("[", built.text_of(list.open));
    try std.testing.expectEqual(1, list.commas);
}

test "TIGER-1883 the enclosing bracket is the one a walk back finds" {
    const alphabet = "()[]{}a,,,.;\n ";
    const length_max = 128;
    var random: Random = .init(1883);
    var buffer: [length_max]u8 = undefined;

    for ([_]Language{ .go, .javascript, .odin, .python, .rust, .typescript, .zig }) |language| {
        for (0..200) |_| {
            const length = random.below(length_max);

            for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

            var built: Built = try .init(language, buffer[0..length]);
            defer built.deinit();

            for (0..length + 2) |position| {
                const offset: u32 = @intCast(position);
                const walked = enclosing_walked(&built.pairs, offset);

                try std.testing.expectEqual(walked, built.pairs.enclosing_at(offset));
            }
        }
    }
}

fn enclosing_walked(brackets: *const Brackets, offset: u32) ?Brackets.Enclosing {
    const tokens = brackets.tokens;

    assert(offset < none);

    var cursor = stream.index_starting_from(Token, tokens, offset);
    var commas: u32 = 0;

    for (0..tokens.len) |_| {
        if (cursor == 0) return null;

        cursor -= 1;

        const token = tokens[cursor];

        const classified = Brackets.classify(brackets.source, token) orelse {
            if (token.is_punctuation(.comma)) commas += 1;

            continue;
        };

        if (classified.opens) return .{ .open = cursor, .commas = commas };

        cursor = brackets.partner_of(cursor) orelse return null;
    }

    return null;
}

test "TIGER-1896 a modifier starts where a scan from the start of the line finds it" {
    const pieces = [_][]const u8{
        "a ", "async ", "move ", "pub ", "extern ", "(",        ")",
        "\n", "{ ",     "} ",    ", ",   "|x| ",    "(crate) ",
    };
    const skip_count_max: u32 = 3;
    var random: Random = .init(1896);
    var moved_count: u32 = 0;

    for ([_]Language{ .go, .javascript, .python, .rust, .zig }) |language| {
        for (0..200) |_| {
            var source: std.ArrayList(u8) = .empty;
            defer source.deinit(std.testing.allocator);

            for (0..24) |_| {
                try source.appendSlice(std.testing.allocator, pieces[random.below(pieces.len)]);
            }

            var built: Built = try .init(language, source.items);
            defer built.deinit();

            for (0..built.tokens().len) |position| {
                const scan: ModifierScan = .{
                    .index = @intCast(position),
                    .skip_count_max = skip_count_max,
                };
                const start = built.pairs.modifier_start(source.items, scan);

                try std.testing.expectEqual(modifier_start_scanned(&built.pairs, scan), start);

                moved_count += @intFromBool(start < position);
            }
        }
    }

    try std.testing.expect(moved_count > 100);
}

fn modifier_start_scanned(brackets: *const Brackets, scan: ModifierScan) u32 {
    const tokens = brackets.tokens;

    assert(scan.index < tokens.len);

    const line = stream.line_start_of_token(tokens, brackets.source, scan.index);
    var first = scan.index;

    for (0..scan.skip_count_max) |_| {
        if (first == line) return first;

        var before = first - 1;

        if (tokens[before].is_punctuation(.paren_close)) {
            before = brackets.open_of(before) orelse return first;
            if (before == 0) return first;

            before -= 1;
        }

        if (before < line) return first;
        if (!tokens[before].is_keyword(.other)) return first;

        first = before;
    }

    return first;
}

test "a receiver starts after the brace that opens its replacement field" {
    var built: Built = try .init(.python, "\"a\" \"b\".count(f\"{items.pop()}\")\n");
    defer built.deinit();

    const brace = built.word_at("{", 1);
    const count = built.word_at("count", 1);
    const pop = built.word_at("pop", 1);

    built.lexed.tokens.items.slice()[brace].kind = .string;

    try std.testing.expectEqual(brace + 1, built.pairs.receiver_start(pop));
    try std.testing.expectEqual(built.word_at("\"a\"", 1), built.pairs.receiver_start(count));
}

test "a receiver starts at the metavariable sigil that names it" {
    const source = "macro_rules! check {\n    ($read:ident) => {\n" ++
        "        reader.$read().await\n    };\n}\n";

    var built: Built = try .init(.rust, source);
    defer built.deinit();

    const reader = built.word_at("reader", 1);
    const sigil = built.word_at("$", 2);

    try std.testing.expectEqual(reader, built.pairs.receiver_start(built.word_at("await", 1)));
    try std.testing.expectEqual(sigil, value_start(source, built.tokens(), sigil + 1));
}

test "a receiver starts at the name of the assertion macro that returns it" {
    var built: Built = try .init(.rust, "fn f() {\n    assert_ok!(tx.reserve()).next();\n}\n");
    defer built.deinit();

    const name = built.word_at("assert_ok", 1);

    try std.testing.expectEqual(name, built.pairs.receiver_start(built.word_at("next", 1)));
}

test "an unmatched closer before the offset leaves nothing enclosing" {
    const source = "fn held() {\n    ) x;\n}\n";
    var built: Built = try .init(.rust, source);
    defer built.deinit();

    const x = built.tokens()[built.word_at("x", 1)].offset;

    try std.testing.expectEqual(null, built.pairs.enclosing_at(x));

    var empty: Brackets = try .init(std.testing.allocator, 4);
    defer empty.deinit(std.testing.allocator);

    try std.testing.expectEqual(null, empty.enclosing_at(3));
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

test "a qualified path starts at its root" {
    const source = "fn held() {\n    let value = one::two::three(4);\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const leaf = word_index(&lexed, "three");

    try std.testing.expectEqual(
        word_index(&lexed, "one"),
        path_start(source, lexed.tokens.slice(), leaf),
    );
}

test "a generic path starts before its arguments" {
    const source = "fn held() {\n    let value = Vec::<u32>::new();\n}\n";
    var lexed: Lexed = try .init(.rust, source);
    defer lexed.deinit();

    const leaf = word_index(&lexed, "new");

    try std.testing.expectEqual(
        word_index(&lexed, "Vec"),
        path_start(source, lexed.tokens.slice(), leaf),
    );
}

test "a zig receiver walks through chained brackets unwraps and dereferences" {
    const cases = [_]struct { source: []const u8, target: []const u8, expected: []const u8 }{
        .{ .source = "fn f() void { _ = a[0][1].c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = a.values()[0].c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = a.b.?.c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = a.b.*.c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = a.b.?.*.c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = a.b.*.?.c(); }\n", .target = "c", .expected = "a" },
        .{
            .source = "fn f() void { _ = a.values().?[0].c(); }\n",
            .target = "c",
            .expected = "a",
        },
        .{
            .source = "fn f() void { _ = a.values().*[0].c(); }\n",
            .target = "c",
            .expected = "a",
        },
        .{ .source = "fn f() void { _ = .{ .x = 1 }.c(); }\n", .target = "c", .expected = "." },
        .{ .source = "fn f() void { _ = .{ 1, 2 }[0].c(); }\n", .target = "c", .expected = "." },
        .{ .source = "fn f() void { _ = Foo{ .x = 1 }.c(); }\n", .target = "c", .expected = "Foo" },
        .{ .source = "fn f() void { _ = [_]Foo{ x }[0].c(); }\n", .target = "c", .expected = "[" },
        .{
            .source = "fn f() void { _ = @import(\"std\").mem.c(); }\n",
            .target = "c",
            .expected = "@import",
        },
        .{ .source = "fn f() void { _ = a.@\"type\".c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() void { _ = v orelse .init(); }\n", .target = "init", .expected = "." },
    };

    for (cases) |case| {
        var built: Built = try .init(.zig, case.source);
        defer built.deinit();

        const target = built.word_at(case.target, 1);
        const start = built.pairs.receiver_start(target);

        try std.testing.expectEqualStrings(case.expected, built.text_of(start));
    }
}

test "a zig receiver stops at range dots labels comparisons and header parens" {
    const cases = [_]struct { source: []const u8, target: []const u8, expected: []const u8 }{
        .{ .source = "fn f() void { _ = x[0..a.c()]; }\n", .target = "c", .expected = "a" },
        .{
            .source = "const s = \"abcdefghijkl\"[0..build(8)];\n",
            .target = "build",
            .expected = "build",
        },
        .{
            .source = "fn f() void { _ = blk: { break :blk a.c(); }; }\n",
            .target = "c",
            .expected = "a",
        },
        .{
            .source = "fn f() bool { return n < 3 and m > a.c(); }\n",
            .target = "c",
            .expected = "a",
        },
        .{
            .source = "fn f() bool { return n < 3 and m > (a).c(); }\n",
            .target = "c",
            .expected = "(",
        },
        .{ .source = "fn f() void { if (cond) (a).c(); }\n", .target = "c", .expected = "(" },
        .{
            .source = "fn f() void { while (cond) : (i += 1) (a).c(); }\n",
            .target = "c",
            .expected = "(",
        },
        .{
            .source = "fn f() void { if (cond) { g(); }\n (a).c(); }\n",
            .target = "c",
            .expected = "(",
        },
    };

    for (cases) |case| {
        var built: Built = try .init(.zig, case.source);
        defer built.deinit();

        const target = built.word_at(case.target, 1);
        const start = built.pairs.receiver_start(target);

        try std.testing.expectEqualStrings(case.expected, built.text_of(start));
    }
}

test "a python receiver walks chains and f-strings without crossing walrus or unary operators" {
    const cases = [_]struct { source: []const u8, target: []const u8, expected: []const u8 }{
        .{ .source = "a()[0].c()\n", .target = "c", .expected = "a" },
        .{ .source = "a[0][1].c()\n", .target = "c", .expected = "a" },
        .{ .source = "a.b()[0](1)[2].c()\n", .target = "c", .expected = "a" },
        .{ .source = "(m := a.c())\n", .target = "c", .expected = "a" },
        .{ .source = "not (a == b).c()\n", .target = "c", .expected = "(" },
        .{ .source = "await (a).c()\n", .target = "c", .expected = "(" },
        .{ .source = "assert (a == b).c()\n", .target = "c", .expected = "(" },
        .{ .source = "n < 3 and m > a.c()\n", .target = "c", .expected = "a" },
        .{ .source = "n < 3 and m > (a).c()\n", .target = "c", .expected = "(" },
        .{ .source = "items[start::a.c()]\n", .target = "c", .expected = "a" },
        .{ .source = "items[::a.c()]\n", .target = "c", .expected = "a" },
        .{ .source = "f\"hello {x}\".upper()\n", .target = "upper", .expected = "f\"" },
        .{ .source = "f\"{a}{b}\".upper()\n", .target = "upper", .expected = "f\"" },
        .{ .source = "{\"a\": [1, 2]}[\"a\"][0].c()\n", .target = "c", .expected = "{" },
    };

    for (cases) |case| {
        var built: Built = try .init(.python, case.source);
        defer built.deinit();

        const target = built.word_at(case.target, 1);
        const start = built.pairs.receiver_start(target);

        try std.testing.expectEqualStrings(case.expected, built.text_of(start));
    }
}

test "a rust receiver walks turbofish tries and macros without crossing blocks or bangs" {
    const cases = [_]struct { source: []const u8, target: []const u8, expected: []const u8 }{
        .{
            .source = "fn f() { Vec::<u32>::new().push(1); }\n",
            .target = "push",
            .expected = "Vec",
        },
        .{
            .source = "fn f() { a.collect::<Vec<u32>>().len(); }\n",
            .target = "len",
            .expected = "a",
        },
        .{ .source = "fn f() { a.values()?[0].c(); }\n", .target = "c", .expected = "a" },
        .{ .source = "fn f() { std::vec![1, 2].len(); }\n", .target = "len", .expected = "std" },
        .{ .source = "fn f() { !(a == b).c(); }\n", .target = "c", .expected = "(" },
        .{
            .source = "fn f() { if ready { g(); }\n [1, 2].iter(); }\n",
            .target = "iter",
            .expected = "[",
        },
    };

    for (cases) |case| {
        var built: Built = try .init(.rust, case.source);
        defer built.deinit();

        const target = built.word_at(case.target, 1);
        const start = built.pairs.receiver_start(target);

        try std.testing.expectEqualStrings(case.expected, built.text_of(start));
    }
}

test "a python argument walk skips commas inside lambda parameters" {
    var single: Built = try .init(.python, "work(lambda v, x: v)\n");
    defer single.deinit();

    const single_open = single.word_at("(", 1);
    const single_close = single.punctuation_last(.paren_close);
    const single_group: Brackets.Range = .{ .first = single_open, .last = single_close };
    const single_end = single.pairs.argument_end(single_open + 1, single_group);

    try std.testing.expectEqual(single_close, single_end);

    const single_around = single.pairs.argument_around(single_group, single.word_at("x", 1));

    try std.testing.expectEqualStrings("lambda", single.text_of(single_around.first));
    try std.testing.expectEqual(single_close, single_around.last);

    const multi_source = "work(lambda a=f(1, 2), b=lambda c, d: c: a + b, second)\n";
    var multi: Built = try .init(.python, multi_source);
    defer multi.deinit();

    const multi_open = multi.word_at("(", 1);
    const multi_close = multi.punctuation_last(.paren_close);
    const multi_group: Brackets.Range = .{ .first = multi_open, .last = multi_close };
    const multi_end = multi.pairs.argument_end(multi_open + 1, multi_group);

    try std.testing.expect(multi.tokens()[multi_end].is_punctuation(.comma));
    try std.testing.expectEqualStrings("second", multi.text_of(multi_end + 1));

    var nested: Built = try .init(.python, "work(lambda a, b: lambda c, d: a + c, second)\n");
    defer nested.deinit();

    const nested_open = nested.word_at("(", 1);
    const nested_close = nested.punctuation_last(.paren_close);
    const nested_group: Brackets.Range = .{ .first = nested_open, .last = nested_close };
    const nested_end = nested.pairs.argument_end(nested_open + 1, nested_group);

    try std.testing.expect(nested.tokens()[nested_end].is_punctuation(.comma));
    try std.testing.expectEqualStrings("second", nested.text_of(nested_end + 1));

    var empty: Built = try .init(.python, "work(lambda: 1, second)\n");
    defer empty.deinit();

    const empty_open = empty.word_at("(", 1);
    const empty_close = empty.punctuation_last(.paren_close);
    const empty_group: Brackets.Range = .{ .first = empty_open, .last = empty_close };
    const empty_end = empty.pairs.argument_end(empty_open + 1, empty_group);

    try std.testing.expectEqualStrings("second", empty.text_of(empty_end + 1));
}

test "a python argument walk skips commas inside comprehension targets" {
    const cases = [_][]const u8{
        "work(k for k, _ in rows)\n",
        "deque(item for item, _ in pairs)\n",
        "work(a + b for x, y in rows for a, b in x)\n",
        "work(k for (a, b), c in rows)\n",
        "work(k async for k, _ in rows)\n",
        "work(k for k, _ in rows if k > 0)\n",
    };

    for (cases) |source| {
        var built: Built = try .init(.python, source);
        defer built.deinit();

        const open = built.word_at("(", 1);
        const close = built.punctuation_last(.paren_close);
        const group: Brackets.Range = .{ .first = open, .last = close };

        try std.testing.expectEqual(close, built.pairs.argument_end(open + 1, group));
    }

    var zig_call: Built = try .init(.zig, "fn f() void { call(for (items) |x| break x, in); }\n");
    defer zig_call.deinit();

    const zig_open = zig_call.word_at("(", 2);
    const zig_close = zig_call.punctuation_last(.paren_close);
    const zig_group: Brackets.Range = .{ .first = zig_open, .last = zig_close };
    const zig_end = zig_call.pairs.argument_end(zig_open + 1, zig_group);

    try std.testing.expect(zig_call.tokens()[zig_end].is_punctuation(.comma));
    try std.testing.expectEqualStrings("in", zig_call.text_of(zig_end + 1));
}

test "a javascript argument walk splits anonymous function callbacks at commas" {
    const cases = [_][]const u8{
        "promise.then(function (value) { use(value); }, function () {});\n",
        "promise.then(function (value) { use(value); }, () => {});\n",
        "promise.then((value) => use(value), function () {});\n",
    };

    for (cases) |source| {
        var built: Built = try .init(.javascript, source);
        defer built.deinit();

        const open = built.word_at("(", 1);
        const close = built.pairs.partner_of(open).?;
        const group: Brackets.Range = .{ .first = open, .last = close };
        const end = built.pairs.argument_end(open + 1, group);

        try std.testing.expect(built.tokens()[end].is_punctuation(.comma));
        try std.testing.expect(end < close);
    }
}

test "a typescript argument walk skips commas inside type arguments without merging comparisons" {
    const single = [_][]const u8{
        "assert(new Map<string, number>().size > 0 && a > 0);\n",
        "assert(pick<string, number>(a) && a > 0);\n",
        "assert(new Map<string, Array<number>>().size > 0);\n",
        "assert(fn?.<string, number>(a) && a > 0);\n",
        "assert(a<b, c>(d) && e);\n",
        "assert(make()<string, number>(a) && a > 0);\n",
        "assert(all[0]<string, number>(a) && a > 0);\n",
        "assert(pick!<string, number>(a) && a > 0);\n",
        "assert(<A, B>(a: A, b: B) => a);\n",
        "assert(async <A, B>(a: A, b: B) => a);\n",
        "assert(function <A, B>(a: A, b: B) {});\n",
        "assert(class <A, B> {});\n",
        "assert(<Map<string, number>>a);\n",
    };

    for (single) |source| {
        var built: Built = try .init(.typescript, source);
        defer built.deinit();

        const open = built.word_at("(", 1);
        const close = built.pairs.partner_of(open).?;
        const group: Brackets.Range = .{ .first = open, .last = close };

        try std.testing.expectEqual(close, built.pairs.argument_end(open + 1, group));
    }

    const split = [_]struct { language: Language, source: []const u8, second: []const u8 }{
        .{ .language = .typescript, .source = "f(x as Map<string, number>, y);\n", .second = "y" },
        .{ .language = .typescript, .source = "f(a < b, c > d);\n", .second = "c" },
        .{ .language = .typescript, .source = "f(a<b, c>d);\n", .second = "c" },
        .{ .language = .typescript, .source = "f(a < b, c > (d + 1));\n", .second = "c" },
        .{ .language = .typescript, .source = "f(a < b, c);\n", .second = "c" },
        .{ .language = .typescript, .source = "f(<A, B>(a: A) => a, c);\n", .second = "c" },
        .{ .language = .typescript, .source = "f((a) < b, c > (d));\n", .second = "c" },
        .{ .language = .typescript, .source = "f(1<b, c>(d));\n", .second = "c" },
        .{ .language = .python, .source = "f(a < b, c > (d + 1))\n", .second = "c" },
        .{ .language = .go, .source = "f(a<b, c>(d) && e)\n", .second = "c" },
        .{ .language = .javascript, .source = "f(a<b, c>(d) && e);\n", .second = "c" },
        .{ .language = .python, .source = "f(a<b, c>(d) and e)\n", .second = "c" },
        .{ .language = .rust, .source = "f(a<b, c>(d) && e);\n", .second = "c" },
        .{ .language = .rust, .source = "f(pick::<a, b>(d), e);\n", .second = "e" },
        .{ .language = .typescript, .source = "f(a<b, c>(d) && e, g);\n", .second = "g" },
    };

    for (split) |case| {
        var built: Built = try .init(case.language, case.source);
        defer built.deinit();

        const open = built.word_at("(", 1);
        const close = built.pairs.partner_of(open).?;
        const group: Brackets.Range = .{ .first = open, .last = close };
        const end = built.pairs.argument_end(open + 1, group);

        try std.testing.expect(built.tokens()[end].is_punctuation(.comma));
        try std.testing.expectEqualStrings(case.second, built.text_of(end + 1));
    }
}

test "a typescript receiver walks optional chains, non-null bangs, and new" {
    const cases = [_]struct { source: []const u8, target: []const u8, expected: []const u8 }{
        .{ .source = "items?.pop();\n", .target = "pop", .expected = "items" },
        .{ .source = "a?.b.pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "a?.[0].pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "a.b?.().pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "a.b?.<number>().pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "items!.pop();\n", .target = "pop", .expected = "items" },
        .{ .source = "a.items!!.pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "get()!.pop();\n", .target = "pop", .expected = "get" },
        .{ .source = "a[0]![1].pop();\n", .target = "pop", .expected = "a" },
        .{ .source = "get()!().pop();\n", .target = "pop", .expected = "get" },
        .{ .source = "new Counter().add(1);\n", .target = "add", .expected = "new" },
        .{ .source = "new a.b.Counter().add(1);\n", .target = "add", .expected = "new" },
        .{ .source = "new Map<string, number>().get(k);\n", .target = "get", .expected = "new" },
        .{
            .source = "new Map<string, Array<number>>().get(k);\n",
            .target = "get",
            .expected = "new",
        },
        .{ .source = "new Counter()!.add(1);\n", .target = "add", .expected = "new" },
        .{ .source = "new Counter()?.add(1);\n", .target = "add", .expected = "new" },
        .{ .source = "new (getClass())().add(1);\n", .target = "add", .expected = "new" },
        .{ .source = "new a.b();\n", .target = "b", .expected = "a" },
        .{ .source = "!(a == b).pop();\n", .target = "pop", .expected = "(" },
    };

    for (cases) |case| {
        var built: Built = try .init(.typescript, case.source);
        defer built.deinit();

        const target = built.word_at(case.target, 1);
        const start = built.pairs.receiver_start(target);

        try std.testing.expectEqualStrings(case.expected, built.text_of(start));
    }
}

test "a javascript template hole pairs its own closing brace without popping outer brackets" {
    const source =
        "f(() => {\n" ++
        "  x = `${b}`;\n" ++
        "  for (const c of [`${d}`]) {\n" ++
        "  }\n" ++
        "});\n";

    var built: Built = try .init(.javascript, source);
    defer built.deinit();

    const call_open = built.word_at("(", 1);
    const call_close = built.word_at(")", 3);
    const arrow_open = built.word_at("{", 1);
    const arrow_close = built.word_at("}", 4);
    const loop_open = built.word_at("(", 3);
    const loop_close = built.word_at(")", 2);
    const hole_first = built.word_at("${", 1);
    const hole_first_close = built.word_at("}", 1);
    const hole_second = built.word_at("${", 2);
    const hole_second_close = built.word_at("}", 2);

    try std.testing.expectEqual(call_close, built.pairs.partner_of(call_open).?);
    try std.testing.expectEqual(arrow_close, built.pairs.partner_of(arrow_open).?);
    try std.testing.expectEqual(loop_close, built.pairs.partner_of(loop_open).?);
    try std.testing.expectEqual(hole_first_close, built.pairs.partner_of(hole_first).?);
    try std.testing.expectEqual(hole_second_close, built.pairs.partner_of(hole_second).?);
    try std.testing.expectEqual(0, built.pairs.depth_of(call_open));
    try std.testing.expectEqual(1, built.pairs.depth_of(arrow_open));
    try std.testing.expectEqual(2, built.pairs.depth_of(hole_first));
    try std.testing.expectEqual(3, built.pairs.depth_of(built.word_at("b", 1)));
    try std.testing.expectEqual(2, built.pairs.depth_of(loop_open));
}

test "nested javascript template holes balance their braces" {
    const source = "const s = `a${`b${c}d`}e`;\n";
    var built: Built = try .init(.javascript, source);
    defer built.deinit();

    const outer_open = built.word_at("${", 1);
    const inner_open = built.word_at("${", 2);
    const inner_close = built.word_at("}", 1);
    const outer_close = built.word_at("}", 2);

    try std.testing.expectEqual(outer_close, built.pairs.partner_of(outer_open).?);
    try std.testing.expectEqual(inner_close, built.pairs.partner_of(inner_open).?);
    try std.testing.expectEqual(0, built.pairs.depth_of(outer_open));
    try std.testing.expectEqual(1, built.pairs.depth_of(inner_open));
    try std.testing.expectEqual(2, built.pairs.depth_of(built.word_at("c", 1)));
}
