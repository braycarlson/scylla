const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Brackets = @import("../syntax.zig").brackets.Brackets;
const Kind = @import("../syntax.zig").javascript.Kind;
const Span = @import("../stdx.zig").bounded.Span;
const Token = @import("../syntax.zig").Token;
const sort = @import("../stdx.zig").sort;
const stream = @import("../syntax.zig").stream;

pub const BraceKind = enum {
    block,
    none,
    object,
};

pub const DeclarationKind = enum {
    catch_parameter,
    class,
    @"const",
    @"enum",
    function,
    let,
    parameter,
    variable,
};

pub const ScopeKind = enum {
    block,
    function,
    program,
};

pub const Scope = struct {
    kind: ScopeKind,
    parent: ?u32,
    token_end: u32,
    token_start: u32,
};

pub const Declaration = struct {
    kind: DeclarationKind,
    name: Span,
    scope_token_end: u32,
    scope_token_start: u32,
    value_token_end: u32,
    value_token_start: u32,
};

pub const Member = struct {
    has_await: bool,
    is_async: bool,
    is_method: bool,
    is_shorthand: bool,
    is_spread: bool,
    name: Span,
    object: u32,
    token_end: u32,
    token_start: u32,
    value_token_end: u32,
    value_token_start: u32,
};

pub const ObjectLiteral = struct {
    brace_close: u32,
    brace_open: u32,
    member_count: u32,
    member_first: u32,
};

pub const Call = struct {
    callee_segment_count: u32,
    callee_segment_first: u32,
    paren_close: u32,
    paren_open: u32,
    scope: ?u32,
};

pub const Assigned = struct {
    name: Span,
};

pub const Statement = struct {
    scope: ?u32,
    token_end: u32,
    token_start: u32,
};

pub const Fate = struct {
    chained: bool,
    floating: bool,
};

pub const Rows = struct {
    count: u32,
    first: u32,
};

pub const Limits = struct {
    row_count_max: u32,
    segment_count_max: u32,
    token_count_max: u32,
};

pub const Outline = struct {
    assigned: ArrayType(Assigned),
    braces: ArrayType(BraceKind),
    by_start: ArrayType(u32),
    calls: ArrayType(Call),
    declarations: ArrayType(Declaration),
    members: ArrayType(Member),
    objects: ArrayType(ObjectLiteral),
    scopes: ArrayType(Scope),
    segments: ArrayType(Span),
    statements: ArrayType(Statement),

    pub fn init(
        outline: *Outline,
        gpa: std.mem.Allocator,
        limits: Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.row_count_max > 0);
        assert(limits.segment_count_max > 0);
        assert(limits.token_count_max > 0);

        outline.assigned = try .init(gpa, limits.row_count_max);
        errdefer outline.assigned.deinit(gpa);

        outline.braces = try .init(gpa, limits.token_count_max);
        errdefer outline.braces.deinit(gpa);

        outline.by_start = try .init(gpa, limits.row_count_max);
        errdefer outline.by_start.deinit(gpa);

        outline.calls = try .init(gpa, limits.row_count_max);
        errdefer outline.calls.deinit(gpa);

        outline.declarations = try .init(gpa, limits.row_count_max);
        errdefer outline.declarations.deinit(gpa);

        outline.members = try .init(gpa, limits.row_count_max);
        errdefer outline.members.deinit(gpa);

        outline.objects = try .init(gpa, limits.row_count_max);
        errdefer outline.objects.deinit(gpa);

        outline.scopes = try .init(gpa, limits.row_count_max);
        errdefer outline.scopes.deinit(gpa);

        outline.segments = try .init(gpa, limits.segment_count_max);
        errdefer outline.segments.deinit(gpa);

        outline.statements = try .init(gpa, limits.row_count_max);

        assert(outline.scopes.empty());
        assert(outline.braces.capacity() == limits.token_count_max);
    }

    pub fn deinit(outline: *Outline, gpa: std.mem.Allocator) void {
        assert(outline.scopes.count() <= outline.scopes.capacity());
        assert(outline.braces.count() <= outline.braces.capacity());

        outline.statements.deinit(gpa);
        outline.segments.deinit(gpa);
        outline.scopes.deinit(gpa);
        outline.objects.deinit(gpa);
        outline.members.deinit(gpa);
        outline.declarations.deinit(gpa);
        outline.calls.deinit(gpa);
        outline.by_start.deinit(gpa);
        outline.braces.deinit(gpa);
        outline.assigned.deinit(gpa);
        outline.* = undefined;
    }

    pub fn brace_kind(outline: *const Outline, token: u32) BraceKind {
        assert(token < outline.braces.count());

        const kind = outline.braces.get(token);

        if (kind != .none) assert(outline.scopes.count() > 0);

        return kind;
    }

    pub fn clear(outline: *Outline) void {
        outline.assigned.clear();
        outline.braces.clear();
        outline.by_start.clear();
        outline.calls.clear();
        outline.declarations.clear();
        outline.members.clear();
        outline.objects.clear();
        outline.scopes.clear();
        outline.segments.clear();
        outline.statements.clear();

        assert(outline.scopes.empty());
        assert(outline.braces.empty());
    }

    pub fn members_of(outline: *const Outline, object: ObjectLiteral) []const Member {
        assert(object.member_first <= outline.members.count());
        assert(object.member_count <= outline.members.count() - object.member_first);

        return outline.members.const_slice()[object.member_first..][0..object.member_count];
    }

    pub fn segments_of(outline: *const Outline, rows: Rows) []const Span {
        assert(rows.first <= outline.segments.count());
        assert(rows.count <= outline.segments.count() - rows.first);

        return outline.segments.const_slice()[rows.first..][0..rows.count];
    }
};

const Builder = struct {
    outline: *Outline,
    pairs: *const Brackets,
    source: []const u8,
    tokens: []const Token,
    using_last: ?u32 = null,

    fn build_braces(builder: *Builder) void {
        assert(builder.outline.braces.empty());

        for (0..builder.count()) |position| {
            builder.outline.braces.push(builder.brace_kind_of(@intCast(position)));
        }

        assert(builder.outline.braces.count() == builder.count());
    }

    fn brace_kind_of(builder: *const Builder, index: u32) BraceKind {
        assert(index < builder.count());

        if (!builder.opens_brace(index)) return .none;

        const object = builder.brace_is_object(index);

        assert(builder.tokens[index].length == 1);

        return if (object) .object else .block;
    }

    fn brace_is_object(builder: *const Builder, index: u32) bool {
        assert(builder.opens_brace(index));

        const previous = builder.significant_previous(index) orelse {
            return builder.brace_holds_members(index);
        };

        if (builder.is_function_body(index)) return false;

        const token = builder.tokens[previous];
        if (token.is_keyword(.@"return")) return true;

        assert(previous < index);

        return switch (token.kind) {
            .identifier, .keyword, .number, .string => false,
            .punctuation => |punctuation| switch (punctuation) {
                .assign, .assign_declare, .bracket_open, .colon, .comma, .paren_open => true,
                .other => !std.mem.eql(u8, builder.text(previous), "}"),
                else => false,
            },
            .block_end, .block_start, .comment, .newline => false,
        };
    }

    fn brace_holds_members(builder: *const Builder, brace: u32) bool {
        assert(brace < builder.count());

        var first = builder.significant_next(brace + 1) orelse return false;
        if (std.mem.eql(u8, builder.text(first), "}")) return true;
        if (std.mem.eql(u8, builder.text(first), "...")) return true;

        if (std.mem.eql(u8, builder.text(first), "async")) {
            if (builder.significant_next(first + 1)) |after| first = after;
        }

        switch (builder.tokens[first].kind) {
            .identifier, .string => {},
            else => return false,
        }

        const next = builder.significant_next(first + 1) orelse return false;
        const after = builder.tokens[next];

        assert(next > first);

        if (after.is_punctuation(.colon)) return true;
        if (after.is_punctuation(.comma)) return true;
        if (after.is_punctuation(.paren_open)) return true;
        return std.mem.eql(u8, builder.text(next), "}");
    }

    fn is_function_body(builder: *const Builder, brace: u32) bool {
        assert(brace < builder.count());
        assert(builder.opens_brace(brace));

        const previous = builder.significant_previous(brace) orelse return false;
        if (std.mem.eql(u8, builder.text(previous), "=>")) return true;
        if (builder.class_header(brace) != null) return false;
        return builder.function_parameters_close(brace) != null;
    }

    fn header_keyword(builder: *const Builder, open: u32) ?u32 {
        assert(open < builder.count());

        const before = builder.significant_previous(open) orelse return null;

        if (contains(&header_words, builder.text(before))) {
            return if (builder.tokens[before].kind == .identifier) null else before;
        }

        if (std.mem.eql(u8, builder.text(before), "await")) {
            const prior = builder.significant_previous(before) orelse return null;
            if (std.mem.eql(u8, builder.text(prior), "for")) return prior;
        }

        return null;
    }

    fn function_parameters_close(builder: *const Builder, brace: u32) ?u32 {
        assert(brace < builder.count());

        const previous = builder.significant_previous(brace) orelse return null;

        if (builder.tokens[previous].is_punctuation(.paren_close)) {
            const open = builder.pairs.partner_of(previous) orelse return null;
            const lead = builder.significant_previous(open) orelse return null;
            if (builder.header_keyword(open) != null) return null;

            if (contains(&return_type_leads, builder.text(lead))) {
                if (builder.return_type_parameters_close(brace, true)) |close| return close;
            }

            assert(open < previous);

            return previous;
        }

        if (std.mem.eql(u8, builder.text(previous), "=>")) return null;

        return builder.return_type_parameters_close(brace, true);
    }

    fn arrow_parameters_close(builder: *const Builder, arrow: u32) ?u32 {
        assert(arrow < builder.count());

        const previous = builder.significant_previous(arrow) orelse return null;

        if (builder.tokens[previous].is_punctuation(.paren_close)) return previous;

        return builder.return_type_parameters_close(arrow, false);
    }

    fn return_type_parameters_close(builder: *const Builder, end: u32, for_brace: bool) ?u32 {
        assert(end < builder.count());

        const previous = builder.significant_previous(end) orelse return null;
        if (builder.tokens[previous].is_punctuation(.colon)) return null;

        const depth = builder.pairs.depth_of(end);
        var cursor = previous;
        var angle_depth: u32 = 0;

        for (0..end) |_| {
            const here = builder.pairs.depth_of(cursor);
            if (here < depth) return null;

            if (builder.is_significant(cursor)) {
                const token = builder.tokens[cursor];

                if (builder.return_colon(
                    .{ .angle_depth = angle_depth, .cursor = cursor },
                    for_brace,
                )) |close| return close;

                if (Brackets.classify(builder.source, token)) |classified| {
                    if (classified.opens) return null;

                    cursor = builder.pairs.partner_of(cursor) orelse return null;
                } else {
                    const stepped = builder.return_type_step(token, &angle_depth);
                    if (!stepped) return null;
                }
            }

            if (cursor == 0) return null;

            cursor -= 1;
        }

        return null;
    }

    fn return_colon(
        builder: *const Builder,
        bounds: struct { angle_depth: u32, cursor: u32 },
        for_brace: bool,
    ) ?u32 {
        assert(bounds.cursor < builder.count());
        assert(bounds.angle_depth <= builder.count());

        if (bounds.angle_depth > 0) return null;
        if (!builder.tokens[bounds.cursor].is_punctuation(.colon)) return null;
        return builder.colon_return_parameters(bounds.cursor, for_brace);
    }

    fn colon_return_parameters(builder: *const Builder, colon: u32, for_brace: bool) ?u32 {
        assert(colon < builder.count());
        assert(builder.tokens[colon].is_punctuation(.colon));

        const before = builder.significant_previous(colon) orelse return null;
        if (!builder.tokens[before].is_punctuation(.paren_close)) return null;

        const open = builder.pairs.partner_of(before) orelse return null;
        if (builder.header_keyword(open) != null) return null;
        if (!for_brace) return before;

        const lead = builder.significant_previous(open) orelse return null;
        const head = builder.skip_generics_back(lead) orelse return null;

        if (builder.significant_previous(head)) |prior| {
            if (std.mem.eql(u8, builder.text(prior), "?")) return null;
        }

        assert(open < before);

        return before;
    }

    fn return_type_step(builder: *const Builder, token: Token, angle_depth: *u32) bool {
        assert(token.end() <= builder.source.len);
        assert(angle_depth.* <= builder.count());

        const closers = angle_close_count(token, builder.source);

        if (closers > 0) {
            angle_depth.* += closers;

            return true;
        }

        if (is_angle_open(token, builder.source)) {
            angle_depth.* -|= 1;

            return true;
        }

        if (angle_depth.* > 0) return true;

        return !is_return_type_stop(token, builder.source);
    }

    fn skip_generics_back(builder: *const Builder, index: u32) ?u32 {
        assert(index < builder.count());

        const initial = angle_close_count(builder.tokens[index], builder.source);
        if (initial == 0) return index;

        const depth = builder.pairs.depth_of(index);
        var angle_depth = initial;
        var cursor = index;

        for (0..index) |_| {
            if (cursor == 0) return null;

            cursor -= 1;

            if (builder.pairs.depth_of(cursor) < depth) return null;
            if (!builder.is_significant(cursor)) continue;

            const token = builder.tokens[cursor];

            if (Brackets.classify(builder.source, token)) |classified| {
                if (classified.opens) return null;

                cursor = builder.pairs.partner_of(cursor) orelse return null;

                continue;
            }

            const closers = angle_close_count(token, builder.source);

            if (closers > 0) {
                angle_depth += closers;

                continue;
            }

            if (is_angle_open(token, builder.source)) {
                angle_depth -= 1;

                if (angle_depth == 0) return builder.significant_previous(cursor);
            }
        }

        return null;
    }

    fn build_scopes(builder: *Builder) void {
        assert(builder.outline.scopes.empty());

        builder.outline.scopes.push(.{
            .kind = .program,
            .parent = null,
            .token_end = builder.count(),
            .token_start = 0,
        });

        var stack: Stack = .{ .depth = 1, .indexes = @splat(0) };

        for (0..builder.count()) |position| {
            builder.scope_open(@intCast(position), &stack);
        }

        assert(stack.depth >= 1);

        builder.build_arrow_scopes();
    }

    fn open_at(builder: *const Builder, stack: *Stack, start: u32) u32 {
        assert(stack.depth <= scope_stack_max);

        for (0..scope_stack_max) |_| {
            if (stack.depth <= 1) break;

            const held = builder.outline.scopes.get(stack.indexes[stack.depth - 1]);
            const covers = held.token_end > start and held.token_start <= start;
            if (covers) break;

            stack.depth -= 1;
        }

        assert(stack.depth >= 1);

        return stack.indexes[stack.depth - 1];
    }

    fn scope_open(builder: *Builder, index: u32, stack: *Stack) void {
        assert(index < builder.count());

        if (!builder.opens_brace(index)) return;

        const end = if (builder.pairs.partner_of(index)) |close| close + 1 else builder.count();
        const function_body = builder.is_function_body(index);

        assert(end > index);

        if (!function_body) {
            if (builder.outline.braces.get(index) != .block) return;
        }

        const start = builder.scope_start(index, function_body);
        const parent = builder.open_at(stack, start);
        const held = builder.outline.scopes.count();
        const scopes = &builder.outline.scopes;

        assert(start <= index);

        if (scopes.full()) return;

        scopes.push(.{
            .kind = if (function_body) .function else .block,
            .parent = parent,
            .token_end = end,
            .token_start = start,
        });

        stack.push(held);

        if (!function_body) return;
        if (scopes.full()) return;

        const body = scopes.count();

        scopes.push(.{ .kind = .block, .parent = held, .token_end = end, .token_start = index });
        stack.push(body);
    }

    fn scope_start(builder: *const Builder, brace: u32, function_body: bool) u32 {
        assert(brace < builder.count());
        assert(builder.opens_brace(brace));

        if (function_body) return builder.function_start(brace);
        return builder.block_start(brace);
    }

    fn build_arrow_scopes(builder: *Builder) void {
        assert(builder.outline.scopes.count() >= 1);

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            if (!std.mem.eql(u8, builder.text(index), "=>")) continue;

            if (builder.significant_next(index + 1)) |body| {
                if (builder.opens_brace(body)) continue;
            }

            const start = builder.arrow_start(index);
            const end = builder.expression_end(index + 1);
            const parent = builder.scope_covering(start);

            assert(start <= index);
            assert(end > index);

            if (builder.outline.scopes.full()) continue;

            builder.outline.scopes.push(.{
                .kind = .function,
                .parent = parent,
                .token_end = end,
                .token_start = start,
            });
        }
    }

    fn arrow_start(builder: *const Builder, arrow: u32) u32 {
        assert(arrow < builder.count());

        if (builder.arrow_parameters_close(arrow)) |close| {
            if (builder.pairs.partner_of(close)) |open| return open;
        }

        const previous = builder.significant_previous(arrow) orelse return arrow;

        assert(previous < arrow);

        return previous;
    }

    fn block_start(builder: *const Builder, brace: u32) u32 {
        assert(brace < builder.count());
        assert(builder.opens_brace(brace));

        if (builder.class_header(brace)) |keyword| {
            if (builder.class_is_expression(keyword)) return keyword;
            return brace;
        }

        const previous = builder.significant_previous(brace) orelse return brace;
        if (!builder.tokens[previous].is_punctuation(.paren_close)) return brace;

        const open = builder.pairs.partner_of(previous) orelse return brace;

        assert(open < previous);

        return builder.header_keyword(open) orelse brace;
    }

    fn class_header(builder: *const Builder, brace: u32) ?u32 {
        assert(brace < builder.count());
        assert(builder.opens_brace(brace));

        const depth = builder.pairs.depth_of(brace);
        var cursor = brace;
        var angle_depth: u32 = 0;

        for (0..brace) |_| {
            if (cursor == 0) return null;

            cursor -= 1;

            if (builder.pairs.depth_of(cursor) < depth) return null;
            if (!builder.is_significant(cursor)) continue;

            const token = builder.tokens[cursor];

            if (Brackets.classify(builder.source, token)) |classified| {
                if (classified.opens) return null;

                if (angle_depth == 0) {
                    if (classified.bracket == .brace) return null;
                }

                cursor = builder.pairs.partner_of(cursor) orelse return null;

                continue;
            }

            if (angle_depth == 0) {
                if (token.is_keyword(.@"struct")) {
                    if (std.mem.eql(u8, builder.text(cursor), "class")) {
                        assert(cursor < brace);

                        return cursor;
                    }

                    return null;
                }
            }

            if (!builder.class_header_step(token, &angle_depth)) return null;
        }

        return null;
    }

    fn class_header_step(builder: *const Builder, token: Token, angle_depth: *u32) bool {
        assert(token.end() <= builder.source.len);
        assert(angle_depth.* <= builder.count());

        if (is_class_header_hard_stop(token)) return false;

        const closers = angle_close_count(token, builder.source);

        if (closers > 0) {
            angle_depth.* += closers;

            return true;
        }

        if (is_angle_open(token, builder.source)) {
            angle_depth.* -|= 1;

            return true;
        }

        if (angle_depth.* > 0) return true;

        return !is_class_header_stop(token, builder.source);
    }

    fn class_is_expression(builder: *const Builder, keyword: u32) bool {
        assert(keyword < builder.count());
        assert(builder.tokens[keyword].is_keyword(.@"struct"));

        const previous = builder.significant_previous(keyword) orelse return false;
        const token = builder.tokens[previous];

        return switch (token.kind) {
            .punctuation => |punctuation| switch (punctuation) {
                .ampersand,
                .ampersand_double,
                .arrow,
                .assign,
                .assign_declare,
                .bang,
                .bar_double,
                .bracket_open,
                .comma,
                .equal,
                .greater_equal,
                .less,
                .less_equal,
                .not_equal,
                .paren_open,
                .slash,
                .star,
                => true,
                .greater => !builder.breaks_line(previous),
                .colon => !builder.colon_opens_switch_clause(previous),
                .other => contains(&expression_operators, builder.text(previous)),
                else => false,
            },
            .keyword => |keyword_kind| switch (keyword_kind) {
                .@"return" => !builder.breaks_line(previous),
                .other => builder.keyword_opens_expression(previous),
                else => false,
            },
            else => false,
        };
    }

    fn keyword_opens_expression(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());
        assert(builder.tokens[index].is_keyword(.other));

        const text_held = builder.text(index);

        if (std.mem.eql(u8, text_held, "yield")) return !builder.breaks_line(index);
        return contains(&expression_keywords, text_held);
    }

    fn colon_opens_switch_clause(builder: *const Builder, colon: u32) bool {
        assert(colon < builder.count());
        assert(builder.tokens[colon].is_punctuation(.colon));

        if (!builder.in_switch_block(colon)) return false;
        return builder.colon_closes_case(colon);
    }

    fn in_switch_block(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        const depth = builder.pairs.depth_of(index);
        if (depth == 0) return false;

        var cursor = index;

        for (0..index) |_| {
            if (cursor == 0) return false;

            cursor -= 1;

            if (builder.pairs.depth_of(cursor) < depth) {
                if (!builder.opens_brace(cursor)) return false;
                if (builder.outline.braces.get(cursor) != .block) return false;
                return builder.switch_header_brace(cursor);
            }

            if (!builder.is_significant(cursor)) continue;

            if (Brackets.classify(builder.source, builder.tokens[cursor])) |classified| {
                if (!classified.opens) {
                    cursor = builder.pairs.partner_of(cursor) orelse return false;
                }
            }
        }

        return false;
    }

    fn switch_header_brace(builder: *const Builder, brace: u32) bool {
        assert(brace < builder.count());
        assert(builder.opens_brace(brace));

        const previous = builder.significant_previous(brace) orelse return false;
        if (!builder.tokens[previous].is_punctuation(.paren_close)) return false;

        const open = builder.pairs.partner_of(previous) orelse return false;
        const head = builder.significant_previous(open) orelse return false;

        assert(head < open);

        return std.mem.eql(u8, builder.text(head), "switch");
    }

    fn colon_closes_case(builder: *const Builder, colon: u32) bool {
        assert(colon < builder.count());
        assert(builder.tokens[colon].is_punctuation(.colon));

        const before = builder.significant_previous(colon) orelse return false;
        if (std.mem.eql(u8, builder.text(before), "default")) return true;

        const depth = builder.pairs.depth_of(colon);
        var cursor = colon;

        for (0..colon) |_| {
            if (cursor == 0) return false;

            cursor -= 1;

            if (builder.pairs.depth_of(cursor) < depth) return false;
            if (!builder.is_significant(cursor)) continue;

            const token = builder.tokens[cursor];

            if (Brackets.classify(builder.source, token)) |classified| {
                if (classified.opens) return false;
                if (classified.bracket == .brace) return false;

                cursor = builder.pairs.partner_of(cursor) orelse return false;

                continue;
            }

            if (std.mem.eql(u8, builder.text(cursor), "case")) return true;
            if (is_case_clause_stop(token, builder.source)) return false;
        }

        return false;
    }

    fn function_start(builder: *const Builder, brace: u32) u32 {
        assert(brace < builder.count());

        const previous = builder.significant_previous(brace) orelse return brace;
        if (std.mem.eql(u8, builder.text(previous), "=>")) return builder.arrow_start(previous);

        const close = builder.function_parameters_close(brace) orelse return brace;
        const open = builder.pairs.partner_of(close) orelse return brace;
        const start = builder.header_start(open);

        assert(start <= open);

        return start;
    }

    fn header_start(builder: *const Builder, open: u32) u32 {
        assert(open < builder.count());

        var start = open;

        for (0..open) |_| {
            const previous = builder.significant_previous(start) orelse break;
            const candidate = builder.skip_generics_back(previous) orelse break;
            if (!builder.extends_header(candidate)) break;

            start = candidate;
        }

        assert(start <= open);

        return start;
    }

    fn extends_header(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());
        assert(builder.is_significant(index));

        const token = builder.tokens[index];

        switch (token.kind) {
            .identifier, .number, .string => return true,
            else => {},
        }

        if (token.is_keyword(.function)) return true;

        const text_held = builder.text(index);
        return contains(&.{ "async", "get", "set", "*" }, text_held);
    }

    fn expression_end(builder: *const Builder, from: u32) u32 {
        assert(from <= builder.count());

        const depth = if (from < builder.count()) builder.pairs.depth_of(from) else 0;
        var index = from;

        while (index < builder.count()) : (index += 1) {
            const here = builder.pairs.depth_of(index);
            if (here < depth) return index;
            if (here > depth) continue;

            const token = builder.tokens[index];
            if (token.is_punctuation(.comma)) return index;
            if (token.is_punctuation(.semicolon)) return index;

            if (builder.ends_line(index)) {
                assert(index + 1 <= builder.count());

                return index + 1;
            }
        }

        assert(index == builder.count());

        return builder.count();
    }

    fn ends_line(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());
        assert(builder.tokens[index].end() <= builder.source.len);

        if (!builder.breaks_line(index)) return false;

        const last = if (builder.is_significant(index))
            index
        else
            builder.significant_previous(index) orelse return false;

        if (builder.leaves_open(last)) return false;
        return !builder.continues_expression(index + 1);
    }

    fn leaves_open(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());
        assert(builder.is_significant(index));

        const token = builder.tokens[index];

        if (Brackets.classify(builder.source, token)) |classified| return classified.opens;

        return switch (token.kind) {
            .keyword => |keyword| switch (keyword) {
                .constant, .mutable => true,
                else => false,
            },
            .punctuation => |punctuation| switch (punctuation) {
                .ampersand,
                .ampersand_double,
                .arrow,
                .assign,
                .assign_declare,
                .bar_double,
                .colon,
                .comma,
                .dot,
                .equal,
                .greater,
                .greater_equal,
                .less,
                .less_equal,
                .not_equal,
                .slash,
                .star,
                => true,
                .other => contains(&open_operators, builder.text(index)),
                else => false,
            },
            else => false,
        };
    }

    fn continues_expression(builder: *const Builder, from: u32) bool {
        assert(from <= builder.count());

        const next = builder.significant_next(from) orelse return false;
        const token = builder.tokens[next];

        assert(next >= from);

        switch (token.kind) {
            .punctuation => |punctuation| switch (punctuation) {
                .dot,
                .comma,
                .colon,
                .paren_close,
                .bracket_close,
                .assign,
                .equal,
                .not_equal,
                .ampersand_double,
                .bar_double,
                .arrow,
                .star,
                .slash,
                => return true,
                else => {},
            },
            else => {},
        }

        return contains(&continuation_words, builder.text(next));
    }

    fn scope_covering(builder: *const Builder, token: u32) ?u32 {
        assert(token < builder.count());

        const scope = builder.narrowest(token, false);

        if (scope) |index| assert(index < builder.outline.scopes.count());

        return scope;
    }

    fn scope_of(builder: *const Builder, token: u32, functions_only: bool) ?u32 {
        assert(token < builder.count());

        const scope = builder.narrowest(token, functions_only);

        if (scope) |index| {
            if (functions_only) assert(builder.outline.scopes.get(index).kind != .block);
        }

        return scope;
    }

    fn narrowest(builder: *const Builder, token: u32, functions_only: bool) ?u32 {
        assert(token < std.math.maxInt(u32));

        const scopes = builder.outline.scopes.const_slice();

        assert(scopes.len > 0);

        if (builder.outline.by_start.count() == scopes.len) {
            return builder.indexed(token, functions_only);
        }

        var found: ?u32 = null;
        var width: u32 = std.math.maxInt(u32);
        var position = scopes.len;

        while (position > 0) {
            position -= 1;

            const scope = scopes[position];
            if (scope.token_start > token) continue;
            if (scope.token_end <= token) continue;

            if (functions_only) {
                if (scope.kind == .block) continue;
            }

            const span = scope.token_end - scope.token_start;

            if (span < width) {
                found = @intCast(position);
                width = span;
            }
        }

        const index = found orelse return null;

        assert(scopes[index].token_start <= token);
        assert(scopes[index].token_end > token);

        return index;
    }

    fn indexed(builder: *const Builder, token: u32, functions_only: bool) ?u32 {
        const scopes = builder.outline.scopes.const_slice();
        const by_start = builder.outline.by_start.const_slice();

        assert(by_start.len == scopes.len);
        assert(token < builder.count());

        const above = std.sort.partitionPoint(
            u32,
            by_start,
            Starts{ .scopes = scopes, .token = token },
            Starts.at_or_before,
        );

        if (above == 0) return null;

        var scope: ?u32 = by_start[above - 1];

        for (0..scopes.len + 1) |_| {
            const index = scope orelse return null;
            const held = scopes[index];
            const covers = held.token_start <= token and held.token_end > token;

            if (covers) {
                if (!functions_only) return index;
                if (held.kind != .block) return index;
            }

            scope = held.parent;
        }

        return null;
    }

    fn index_scopes(builder: *Builder) void {
        const scopes = builder.outline.scopes.const_slice();
        const by_start = &builder.outline.by_start;

        by_start.clear();

        for (0..scopes.len) |index| {
            by_start.push(@intCast(index));
        }

        sort.unstable(u32, by_start.slice(), @TypeOf(scopes), scopes, scope_precedes);

        const head = scopes[by_start.get(0)];

        assert(by_start.count() == scopes.len);
        assert(head.token_start == scopes[0].token_start);
        assert(head.token_end == scopes[0].token_end);
    }

    fn push_declaration(builder: *Builder, kind: DeclarationKind, name: u32, value: Value) void {
        assert(name < builder.count());
        assert(value.token_start <= value.token_end);

        const block_scoped = kind != .variable and kind != .function;
        const scope = builder.scope_of(name, !block_scoped);

        const held: Scope = if (scope) |index| builder.outline.scopes.get(index) else .{
            .kind = .program,
            .parent = null,
            .token_end = builder.count(),
            .token_start = 0,
        };

        assert(held.token_start <= name);
        assert(name < held.token_end);

        if (builder.outline.declarations.full()) return;

        builder.outline.declarations.push(.{
            .kind = kind,
            .name = builder.tokens[name].span(),
            .scope_token_end = held.token_end,
            .scope_token_start = held.token_start,
            .value_token_end = value.token_end,
            .value_token_start = value.token_start,
        });
    }

    fn build_declarations(builder: *Builder) void {
        assert(builder.outline.by_start.count() == builder.outline.scopes.count());

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            const token = builder.tokens[index];

            switch (token.kind) {
                .keyword => |keyword| switch (keyword) {
                    .constant => {
                        if (builder.const_is_declaration(index)) {
                            builder.read_declarators(index, .@"const");
                        }
                    },
                    .mutable => {
                        const is_variable = std.mem.eql(u8, builder.text(index), "var");

                        builder.read_declarators(
                            index,
                            if (is_variable) .variable else .let,
                        );
                    },
                    .function => builder.read_function(index),
                    .@"struct" => builder.read_class(index),
                    .except => builder.read_catch(index),
                    else => {},
                },
                .identifier => if (builder.using_is_declaration(index)) {
                    builder.using_last = index;
                    builder.read_declarators(index, .@"const");
                },
                else => {},
            }
        }

        builder.read_arrow_parameters();
        builder.read_parameters();
    }

    fn const_is_declaration(builder: *const Builder, keyword: u32) bool {
        assert(keyword < builder.count());
        assert(builder.tokens[keyword].is_keyword(.constant));

        const previous = builder.significant_previous(keyword) orelse return true;
        const token = builder.tokens[previous];
        if (token.is_punctuation(.less)) return false;
        if (token.is_punctuation(.comma)) return false;

        if (std.mem.eql(u8, builder.text(previous), "as")) {
            if (!builder.breaks_line(previous)) return false;
            if (builder.breaks_line(keyword)) return false;
        }

        return true;
    }

    fn using_is_declaration(builder: *const Builder, word: u32) bool {
        assert(word < builder.count());
        assert(builder.tokens[word].kind == .identifier);

        if (!std.mem.eql(u8, builder.text(word), "using")) return false;

        const name = builder.significant_next(word + 1) orelse return false;
        if (builder.tokens[name].kind != .identifier) return false;
        if (builder.line_break_between(.{ .first = word, .second = name })) return false;
        if (builder.inside_tag(word)) return false;

        const next = builder.significant_next(name + 1) orelse return false;

        switch (builder.tokens[next].kind) {
            .punctuation => |held| switch (held) {
                .assign, .colon, .comma, .semicolon => return true,
                else => return false,
            },
            else => {},
        }

        if (std.mem.eql(u8, builder.text(name), "of")) {
            if (!builder.is_awaited(word)) return false;
        }

        return builder.opens_loop_header(word) and builder.is_loop_separator(next);
    }

    fn is_awaited(builder: *const Builder, word: u32) bool {
        assert(word < builder.count());
        assert(builder.is_significant(word));

        if (!std.mem.eql(u8, builder.text(word), "using")) return false;

        const before = builder.significant_previous(word) orelse return false;

        return std.mem.eql(u8, builder.text(before), "await");
    }

    fn inside_tag(builder: *const Builder, word: u32) bool {
        assert(word < builder.count());
        assert(builder.is_significant(word));

        const depth = builder.pairs.depth_of(word);
        var index = word;

        while (index > 0) {
            index -= 1;

            const here = builder.pairs.depth_of(index);
            if (here > depth) continue;
            if (here < depth) return false;
            if (index == builder.using_last) return false;

            const kind = Kind.of_u16(builder.tokens[index].code) orelse continue;

            switch (kind) {
                .jsx_tag_start => return true,
                .jsx_tag_end, .jsx_tag_end_self, .semicolon => return false,
                else => {},
            }
        }

        return false;
    }

    fn read_class(builder: *Builder, keyword: u32) void {
        assert(keyword < builder.count());
        assert(builder.tokens[keyword].is_keyword(.@"struct"));

        const word = builder.text(keyword);
        if (std.mem.eql(u8, word, "interface")) return;

        const name = builder.significant_next(keyword + 1) orelse return;
        if (builder.tokens[name].kind != .identifier) return;

        if (std.mem.eql(u8, word, "class")) {
            if (builder.class_is_expression(keyword)) {
                const scope_index = builder.scope_of(name, false) orelse return;
                if (builder.outline.scopes.get(scope_index).token_start != keyword) return;
            }
        }

        const kind: DeclarationKind = if (std.mem.eql(u8, word, "enum")) .@"enum" else .class;

        builder.push_declaration(kind, name, .{ .token_end = name, .token_start = name });
    }

    fn read_parameters(builder: *Builder) void {
        assert(builder.outline.braces.count() == builder.count());

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            if (!builder.opens_brace(index)) continue;
            if (!builder.is_function_body(index)) continue;

            const close = builder.function_parameters_close(index) orelse continue;
            const open = builder.pairs.partner_of(close) orelse continue;

            assert(open < close);

            builder.read_pattern(.{ .end = close, .start = open + 1 }, .parameter);
        }
    }

    fn read_arrow_parameters(builder: *Builder) void {
        assert(builder.outline.braces.count() == builder.count());

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            if (!std.mem.eql(u8, builder.text(index), "=>")) continue;

            if (builder.arrow_parameters_close(index)) |close| {
                const open = builder.pairs.partner_of(close) orelse continue;

                assert(open < close);

                builder.read_pattern(.{ .end = close, .start = open + 1 }, .parameter);

                continue;
            }

            const previous = builder.significant_previous(index) orelse continue;

            if (builder.tokens[previous].kind == .identifier) {
                builder.push_declaration(.parameter, previous, .{
                    .token_end = previous,
                    .token_start = previous,
                });
            }
        }
    }

    fn read_catch(builder: *Builder, index: u32) void {
        assert(index < builder.count());

        const open = builder.significant_next(index + 1) orelse return;
        if (!builder.tokens[open].is_punctuation(.paren_open)) return;

        const close = builder.pairs.partner_of(open) orelse return;

        assert(close > open);

        builder.read_pattern(.{ .end = close, .start = open + 1 }, .catch_parameter);
    }

    fn read_declarators(builder: *Builder, keyword: u32, kind: DeclarationKind) void {
        assert(keyword < builder.count());

        const first = builder.significant_next(keyword + 1) orelse return;
        const valid_head = builder.tokens[first].kind == .identifier or
            builder.opens_pattern(first);

        if (!valid_head) return;

        const depth = builder.pairs.depth_of(keyword);
        const in_header = builder.opens_loop_header(keyword);
        var scan: DeclaratorScan = .{ .depth = depth, .in_header = in_header };
        var start = first;
        var index = start;

        while (index < builder.count()) : (index += 1) {
            const here = builder.pairs.depth_of(index);
            if (here < depth) break;
            if (here > depth) continue;

            const token = builder.tokens[index];
            if (token.is_punctuation(.semicolon)) break;
            if (!builder.is_significant(index)) continue;

            if (index != start) {
                if (builder.separates_loop(index, &scan)) break;
            }

            index = builder.declarator_step(index, &scan);

            const splits = scan.type_scan.angle_depth == 0 and
                builder.tokens[index].is_punctuation(.comma);

            if (splits) {
                builder.read_declarator(.{ .end = index, .start = start }, kind);

                start = index + 1;
                scan = .{ .depth = depth, .in_header = in_header };

                continue;
            }

            if (builder.declarators_end_at(index, &scan)) {
                index += 1;

                break;
            }
        }

        assert(index <= builder.count());

        if (start <= index) builder.read_declarator(.{ .end = index, .start = start }, kind);
    }

    fn opens_loop_header(builder: *const Builder, keyword: u32) bool {
        assert(keyword < builder.count());
        assert(builder.is_significant(keyword));

        const before = builder.significant_previous(keyword) orelse return false;

        const open = if (builder.is_awaited(keyword))
            builder.significant_previous(before) orelse return false
        else
            before;

        if (!builder.tokens[open].is_punctuation(.paren_open)) return false;

        const head = builder.header_keyword(open) orelse return false;
        return std.mem.eql(u8, builder.text(head), "for");
    }

    fn separates_loop(builder: *const Builder, index: u32, scan: *const DeclaratorScan) bool {
        assert(index < builder.count());
        assert(scan.depth <= builder.count());

        if (!scan.in_header) return false;
        if (scan.saw_assign) return false;
        if (scan.type_scan.angle_depth > 0) return false;
        return builder.is_loop_separator(index);
    }

    fn declarator_step(builder: *const Builder, index: u32, scan: *DeclaratorScan) u32 {
        assert(index < builder.count());
        assert(builder.pairs.depth_of(index) == scan.depth);

        scan.closed_angle = false;

        if (!scan.saw_assign) {
            const token = builder.tokens[index];
            const assigns = scan.type_scan.angle_depth == 0 and token.is_punctuation(.assign);

            scan.type_scan.advance(token, builder.source);
            scan.saw_assign = assigns;

            return index;
        }

        if (builder.angle_group_end(index)) |close| {
            assert(close > index);

            scan.closed_angle = true;

            return close;
        }

        return index;
    }

    fn angle_group_end(builder: *const Builder, index: u32) ?u32 {
        assert(index < builder.count());
        assert(builder.is_significant(index));

        if (builder.pairs.language != .typescript) return null;
        if (builder.tokens[index].exact_kind(Kind) != .less) return null;
        if (builder.pairs.type_arguments_end(index)) |close| return close;

        if (builder.significant_previous(index)) |previous| {
            const generic = std.mem.eql(u8, builder.text(previous), "async") or
                builder.leaves_value_open(previous);

            if (!generic) return null;
        }

        return builder.type_parameters_end(index);
    }

    fn type_parameters_end(builder: *const Builder, open: u32) ?u32 {
        assert(open < builder.count());
        assert(builder.tokens[open].is_punctuation(.less));

        const depth = builder.pairs.depth_of(open);
        var angle_depth: u32 = 0;
        var index = open;

        while (index < builder.count()) : (index += 1) {
            const here = builder.pairs.depth_of(index);
            if (here < depth) return null;
            if (here > depth) continue;

            const token = builder.tokens[index];
            if (token.is_punctuation(.semicolon)) return null;
            if (is_angle_open(token, builder.source)) angle_depth += 1;

            const closers = angle_close_count(token, builder.source);
            if (closers == 0) continue;
            if (closers >= angle_depth) return if (index > open) index else null;

            angle_depth -= closers;
        }

        return null;
    }

    fn declarators_end_at(builder: *const Builder, index: u32, scan: *const DeclaratorScan) bool {
        assert(index < builder.count());
        assert(builder.is_significant(index));

        const next = builder.significant_next(index + 1) orelse return false;
        if (scan.in_header) return false;
        if (scan.type_scan.angle_depth > 0) return false;
        if (!builder.line_break_between(.{ .first = index, .second = next })) return false;

        if (Brackets.classify(builder.source, builder.tokens[index])) |classified| {
            if (classified.opens) return false;
        }

        if (scan.saw_assign) {
            if (!scan.closed_angle) {
                if (builder.leaves_value_open(index)) return false;
            }

            return !builder.continues_value(next);
        }

        if (builder.tokens[index].is_punctuation(.assign)) return false;

        if (scan.type_scan.in_type) {
            const text_held = builder.text(index);
            if (contains(&type_open_words, text_held)) return false;
            return !contains(&type_continuation_words, builder.text(next));
        }

        return !contains(&binding_continuation_words, builder.text(next));
    }

    fn line_break_between(builder: *const Builder, pair: struct { first: u32, second: u32 }) bool {
        assert(pair.first < pair.second);
        assert(pair.second < builder.count());

        const gap_start = builder.tokens[pair.first].end();
        const gap_end = builder.tokens[pair.second].offset;
        const gap = builder.source[gap_start..gap_end];
        return std.mem.findScalar(u8, gap, '\n') != null;
    }

    fn leaves_value_open(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());
        assert(builder.is_significant(index));

        const text_held = builder.text(index);

        if (builder.significant_previous(index)) |previous| {
            const member = builder.tokens[previous].is_punctuation(.dot) or
                std.mem.eql(u8, builder.text(previous), "?.");

            if (member) return false;

            if (contains(&prefix_operators, text_held)) {
                return !builder.tokens[previous].ends_a_value() or
                    builder.line_break_between(.{ .first = previous, .second = index });
            }
        }

        if (contains(&operand_words, text_held)) return true;
        return builder.leaves_open(index);
    }

    fn continues_value(builder: *const Builder, next: u32) bool {
        assert(next < builder.count());
        assert(builder.is_significant(next));

        const token = builder.tokens[next];

        if (token.is_punctuation(.paren_open)) return true;
        if (token.is_punctuation(.bracket_open)) return true;
        if (token.kind == .string) return std.mem.startsWith(u8, builder.text(next), "`");

        if (builder.opens_brace(next)) {
            return builder.class_header(next) != null or builder.is_function_body(next);
        }

        const text_held = builder.text(next);
        if (contains(&statement_words, text_held)) return false;
        if (contains(&header_continuation_words, text_held)) return true;
        return builder.continues_expression(next);
    }

    fn is_loop_separator(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (!builder.tokens[index].is_keyword(.other)) return false;

        const text_held = builder.text(index);

        if (std.mem.eql(u8, text_held, "in")) return true;
        return std.mem.eql(u8, text_held, "of");
    }

    fn splits_at(builder: *const Builder, options: struct { depth: u32, index: u32 }) bool {
        assert(options.index < builder.count());
        assert(options.depth <= options.index);

        if (!builder.tokens[options.index].is_punctuation(.comma)) return false;
        return builder.pairs.depth_of(options.index) == options.depth;
    }

    fn read_declarator(builder: *Builder, range: TokenRange, kind: DeclarationKind) void {
        assert(range.start <= range.end);
        assert(range.end <= builder.count());

        const first = builder.significant_next(range.start) orelse return;
        if (first >= range.end) return;

        const assign = builder.declarator_assign(.{ .end = range.end, .first = first });

        if (builder.tokens[first].kind == .identifier) {
            const value_start = if (assign < range.end) assign + 1 else range.end;
            const value: Value = .{ .token_end = range.end, .token_start = value_start };

            builder.push_declaration(kind, first, value);

            return;
        }

        const pattern_end = if (builder.opens_pattern(first))
            @min((builder.pairs.partner_of(first) orelse return) + 1, range.end)
        else
            @min(assign, range.end);

        builder.read_pattern(.{ .end = pattern_end, .start = first }, kind);
    }

    fn declarator_assign(builder: *const Builder, bounds: struct { end: u32, first: u32 }) u32 {
        assert(bounds.first < bounds.end);
        assert(bounds.end <= builder.count());

        const depth = builder.pairs.depth_of(bounds.first);
        var assign = bounds.first;
        var type_scan: TypeScan = .{};

        while (assign < bounds.end) : (assign += 1) {
            if (builder.pairs.depth_of(assign) != depth) continue;

            const token = builder.tokens[assign];

            if (type_scan.angle_depth == 0) {
                if (token.is_punctuation(.assign)) break;
            }

            type_scan.advance(token, builder.source);
        }

        assert(assign >= bounds.first);
        assert(assign <= bounds.end);

        return assign;
    }

    fn opens_pattern(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        const classified = Brackets.classify(builder.source, builder.tokens[index]) orelse {
            return false;
        };

        if (!classified.opens) return false;
        if (classified.bracket == .brace) return builder.tokens[index].length == 1;
        return classified.bracket == .square;
    }

    fn read_pattern(builder: *Builder, range: TokenRange, kind: DeclarationKind) void {
        assert(range.start <= range.end);
        assert(range.end <= builder.count());

        var stack: PatternStack = .{};

        stack.push(.{ .end = range.end, .index = range.start, .kind = .list });

        for (0..pattern_nodes_max) |_| {
            if (stack.depth == 0) break;

            const frame = stack.top();
            const current = builder.significant_next(frame.index) orelse {
                stack.pop();

                continue;
            };

            if (current >= frame.end) {
                stack.pop();

                continue;
            }

            if (builder.tokens[current].is_punctuation(.comma)) {
                frame.index = current + 1;

                continue;
            }

            switch (frame.kind) {
                .list, .array => builder.pattern_list_item(&stack, current, kind),
                .object => builder.pattern_object_item(&stack, current, kind),
            }
        }
    }

    fn pattern_list_item(
        builder: *Builder,
        stack: *PatternStack,
        start: u32,
        kind: DeclarationKind,
    ) void {
        assert(stack.depth > 0);
        assert(start < builder.count());

        const frame = stack.top();
        const allow_type = frame.kind == .list;

        const target = builder.skip_item_prefixes(
            .{ .end = frame.end, .start = start },
            allow_type,
        ) orelse {
            frame.index = frame.end;

            return;
        };

        const base_depth = builder.pairs.depth_of(target);

        if (builder.pattern_push_nested(
            stack,
            .{ .base_depth = base_depth, .open = target },
            allow_type,
        )) return;

        if (builder.tokens[target].kind == .identifier) {
            builder.push_declaration(kind, target, .{ .token_end = target, .token_start = target });
        }

        frame.index = builder.pattern_item_end(
            .{ .base_depth = base_depth, .end = frame.end, .from = target + 1 },
            allow_type,
        );
    }

    fn pattern_object_item(
        builder: *Builder,
        stack: *PatternStack,
        start: u32,
        kind: DeclarationKind,
    ) void {
        assert(stack.depth > 0);
        assert(start < builder.count());

        const frame = stack.top();
        const base_depth = builder.pairs.depth_of(start);

        if (std.mem.eql(u8, builder.text(start), "...")) {
            const rest = builder.significant_next(start + 1);

            if (rest) |held| {
                if (held < frame.end) {
                    if (builder.tokens[held].kind == .identifier) {
                        builder.push_declaration(kind, held, .{
                            .token_end = held,
                            .token_start = held,
                        });
                    }
                }
            }

            frame.index = builder.pattern_item_end(
                .{ .base_depth = base_depth, .end = frame.end, .from = start + 1 },
                false,
            );

            return;
        }

        const key_end = builder.object_key_end(.{ .end = frame.end, .start = start });

        if (builder.significant_next(key_end)) |after| {
            if (after < frame.end) {
                if (builder.tokens[after].is_punctuation(.colon)) {
                    builder.pattern_object_value(
                        stack,
                        .{ .base_depth = base_depth, .from = after + 1 },
                        kind,
                    );

                    return;
                }
            }
        }

        if (builder.tokens[start].kind == .identifier) {
            builder.push_declaration(kind, start, .{ .token_end = start, .token_start = start });
        }

        frame.index = builder.pattern_item_end(
            .{ .base_depth = base_depth, .end = frame.end, .from = key_end },
            false,
        );
    }

    fn pattern_object_value(
        builder: *Builder,
        stack: *PatternStack,
        bounds: struct { base_depth: u32, from: u32 },
        kind: DeclarationKind,
    ) void {
        assert(stack.depth > 0);
        assert(bounds.from <= builder.count());
        assert(bounds.base_depth <= builder.count());

        const frame = stack.top();
        const value = builder.significant_next(bounds.from) orelse {
            frame.index = frame.end;

            return;
        };

        if (value >= frame.end) {
            frame.index = frame.end;

            return;
        }

        if (builder.pattern_push_nested(
            stack,
            .{ .base_depth = bounds.base_depth, .open = value },
            false,
        )) return;

        if (builder.tokens[value].kind == .identifier) {
            builder.push_declaration(kind, value, .{ .token_end = value, .token_start = value });
        }

        frame.index = builder.pattern_item_end(
            .{ .base_depth = bounds.base_depth, .end = frame.end, .from = value + 1 },
            false,
        );
    }

    fn object_key_end(builder: *const Builder, bounds: struct { end: u32, start: u32 }) u32 {
        assert(bounds.start < bounds.end);
        assert(bounds.end <= builder.count());

        if (builder.tokens[bounds.start].is_punctuation(.bracket_open)) {
            if (builder.pairs.partner_of(bounds.start)) |close| {
                const next = @min(close + 1, bounds.end);

                assert(next > bounds.start);

                return next;
            }
        }

        return bounds.start + 1;
    }

    fn pattern_push_nested(
        builder: *const Builder,
        stack: *PatternStack,
        bounds: struct { base_depth: u32, open: u32 },
        allow_type: bool,
    ) bool {
        assert(stack.depth > 0);
        assert(bounds.open < builder.count());
        assert(bounds.base_depth <= builder.count());

        const classified = Brackets.classify(builder.source, builder.tokens[bounds.open]) orelse {
            return false;
        };

        if (!classified.opens) return false;

        const child_kind: PatternKind = switch (classified.bracket) {
            .brace => if (builder.tokens[bounds.open].length == 1) .object else return false,
            .square => .array,
            .paren => return false,
        };

        const frame = stack.top();
        const close = builder.pairs.partner_of(bounds.open) orelse {
            frame.index = frame.end;

            return true;
        };

        const child_end = @min(close, frame.end);
        const after_close = @min(close + 1, frame.end);

        frame.index = builder.pattern_item_end(
            .{ .base_depth = bounds.base_depth, .end = frame.end, .from = after_close },
            allow_type,
        );

        stack.push(.{ .end = child_end, .index = bounds.open + 1, .kind = child_kind });

        return true;
    }

    fn skip_item_prefixes(
        builder: *const Builder,
        bounds: struct { end: u32, start: u32 },
        allow_modifiers: bool,
    ) ?u32 {
        assert(bounds.start < bounds.end);
        assert(bounds.end <= builder.count());

        var cursor = bounds.start;

        for (0..item_prefixes_max) |_| {
            const held = builder.significant_next(cursor) orelse return null;
            if (held >= bounds.end) return null;

            if (std.mem.eql(u8, builder.text(held), "...")) {
                cursor = held + 1;

                continue;
            }

            if (allow_modifiers) {
                if (std.mem.eql(u8, builder.text(held), "@")) {
                    cursor = builder.decorator_end(.{ .at = held, .end = bounds.end });

                    continue;
                }

                if (builder.is_parameter_modifier(.{ .end = bounds.end, .index = held })) {
                    cursor = held + 1;

                    continue;
                }
            }

            return held;
        }

        return builder.significant_next(cursor);
    }

    fn decorator_end(builder: *const Builder, bounds: struct { at: u32, end: u32 }) u32 {
        assert(bounds.at < bounds.end);
        assert(bounds.end <= builder.count());

        var cursor = bounds.at + 1;
        var named = false;

        for (bounds.at..bounds.end) |_| {
            const held = builder.significant_next(cursor) orelse return bounds.end;
            if (held >= bounds.end) return bounds.end;

            if (builder.tokens[held].is_punctuation(.paren_open)) {
                cursor = (builder.pairs.partner_of(held) orelse return bounds.end) + 1;
                named = true;

                continue;
            }

            if (std.mem.eql(u8, builder.text(held), ".")) {
                cursor = held + 1;
                named = false;

                continue;
            }

            if (named) {
                const close = builder.angle_group_end(held) orelse {
                    assert(cursor > bounds.at);

                    return cursor;
                };

                cursor = close + 1;
            } else {
                cursor = held + 1;
                named = true;
            }
        }

        return bounds.end;
    }

    fn is_parameter_modifier(
        builder: *const Builder,
        bounds: struct { end: u32, index: u32 },
    ) bool {
        assert(bounds.index < bounds.end);
        assert(bounds.end <= builder.count());

        if (!builder.is_name(bounds.index)) return false;
        if (!contains(&parameter_modifiers, builder.text(bounds.index))) return false;

        const next = builder.significant_next(bounds.index + 1) orelse return false;
        if (next >= bounds.end) return false;

        if (builder.is_name(next)) return true;
        return builder.opens_pattern(next);
    }

    fn pattern_item_end(builder: *const Builder, scan: ItemScan, allow_type: bool) u32 {
        assert(scan.from <= scan.end);
        assert(scan.end <= builder.count());

        var index = scan.from;
        var assigned = false;
        var type_scan: TypeScan = .{};

        while (index < scan.end) : (index += 1) {
            const here = builder.pairs.depth_of(index);
            if (here < scan.base_depth) return index;
            if (here > scan.base_depth) continue;
            if (!builder.is_significant(index)) continue;

            const token = builder.tokens[index];

            if (assigned) {
                if (builder.angle_group_end(index)) |close| {
                    index = close;

                    continue;
                }
            } else if (allow_type) {
                type_scan.advance(token, builder.source);
            } else {
                assert(type_scan.angle_depth == 0);
            }

            if (type_scan.angle_depth == 0) {
                if (token.is_punctuation(.assign)) assigned = true;

                if (token.is_punctuation(.comma)) {
                    const next = index + 1;

                    assert(next <= scan.end);

                    return next;
                }
            }
        }

        return scan.end;
    }

    fn read_function(builder: *Builder, keyword: u32) void {
        assert(keyword < builder.count());
        assert(builder.tokens[keyword].is_keyword(.function));

        const first = builder.significant_next(keyword + 1) orelse return;

        const name = if (std.mem.eql(u8, builder.text(first), "*"))
            builder.significant_next(first + 1) orelse return
        else
            first;

        if (builder.tokens[name].is_punctuation(.paren_open)) return;
        if (builder.tokens[name].kind != .identifier) return;

        builder.push_declaration(.function, name, .{ .token_end = name, .token_start = name });
    }

    fn build_objects(builder: *Builder) void {
        assert(builder.outline.braces.count() == builder.count());

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            if (builder.outline.braces.get(index) != .object) continue;

            const close = builder.pairs.partner_of(index) orelse continue;
            const object = builder.outline.objects.count();
            const member_first = builder.outline.members.count();
            const member_count = builder.read_members(object, .{ .close = close, .open = index });

            assert(close > index);
            assert(member_first + member_count == builder.outline.members.count());

            if (builder.outline.objects.full()) continue;

            builder.outline.objects.push(.{
                .brace_close = close,
                .brace_open = index,
                .member_count = member_count,
                .member_first = member_first,
            });
        }
    }

    fn read_members(builder: *Builder, object: u32, braces: Braces) u32 {
        assert(braces.open < braces.close);
        assert(braces.close < builder.count());
        assert(object < std.math.maxInt(u32));

        const members = &builder.outline.members;
        const member_first = members.count();
        const depth = builder.pairs.depth_of(braces.open) + 1;
        var member_count: u32 = 0;
        var start = braces.open + 1;
        var index = braces.open + 1;

        while (index <= braces.close) : (index += 1) {
            const splits = index == braces.close or
                builder.splits_at(.{ .depth = depth, .index = index });
            if (!splits) continue;

            if (builder.significant_next(start)) |first| {
                if (first < index) {
                    if (!members.full()) {
                        const range: TokenRange = .{ .end = index, .start = start };
                        const member = builder.read_member(object, range);

                        members.push(member);
                        member_count += 1;
                    }
                }
            }

            start = index + 1;
        }

        assert(member_first + member_count == members.count());

        return member_count;
    }

    fn read_member(builder: *const Builder, object: u32, range: TokenRange) Member {
        assert(range.start < range.end);
        assert(range.end <= builder.count());
        assert(object < std.math.maxInt(u32));

        var first = builder.significant_next(range.start);
        var is_async = false;
        const is_spread = builder.text_is(first, "...");

        if (builder.text_is(first, "async")) {
            if (builder.significant_next(first.? + 1)) |after| {
                if (after < range.end) {
                    is_async = true;
                    first = after;
                }
            }
        }

        const colon = builder.member_colon(first, range.end);
        const is_method = colon == null and builder.paren_follows(first, range.end);
        const value = builder.member_value(.{ .colon = colon, .first = first }, range.end);
        const head = builder.significant_next(range.start);
        const tail = builder.significant_last(range);

        assert(value.token_start <= value.token_end);

        return .{
            .has_await = builder.has_await(.{
                .end = value.token_end,
                .start = value.token_start,
            }),
            .is_async = is_async,
            .is_method = is_method,
            .is_shorthand = colon == null and !is_method and !is_spread,
            .is_spread = is_spread,
            .name = if (is_spread) .empty else builder.member_name(first, range.end),
            .object = object,
            .token_end = if (tail) |held| held + 1 else range.end,
            .token_start = head orelse range.start,
            .value_token_end = value.token_end,
            .value_token_start = value.token_start,
        };
    }

    fn member_name(builder: *const Builder, first: ?u32, end: u32) Span {
        assert(end <= builder.count());

        if (first) |held| assert(held < builder.count());

        const index = first orelse return .empty;
        if (index >= end) return .empty;
        if (builder.is_name(index)) return builder.tokens[index].span();
        if (builder.tokens[index].kind == .string) return builder.tokens[index].span();
        return .empty;
    }

    fn member_value(builder: *const Builder, header: MemberHeader, end: u32) Value {
        assert(end <= builder.count());
        if (header.first) |held| assert(held < builder.count());
        if (header.colon) |held| assert(held < end);

        if (header.colon) |held| {
            return .{ .token_end = end, .token_start = held + 1 };
        }

        const start = if (header.first) |held| @min(held, end) else end;
        return .{ .token_end = end, .token_start = start };
    }

    fn paren_follows(builder: *const Builder, first: ?u32, end: u32) bool {
        assert(end <= builder.count());

        if (first) |held| assert(held < builder.count());

        const index = first orelse return false;
        const after = builder.significant_next(index + 1) orelse return false;
        if (after >= end) return false;
        return builder.tokens[after].is_punctuation(.paren_open);
    }

    fn member_colon(builder: *const Builder, first: ?u32, end: u32) ?u32 {
        assert(end <= builder.count());
        if (first) |held| assert(held < builder.count());

        const index = first orelse return null;
        const next = builder.significant_next(index + 1) orelse return null;
        if (next >= end) return null;
        if (!builder.tokens[next].is_punctuation(.colon)) return null;

        assert(next > index);

        return next;
    }

    fn has_await(builder: *const Builder, range: TokenRange) bool {
        assert(range.start <= range.end);
        assert(range.end <= builder.count());

        var index = range.start;

        while (index < range.end) : (index += 1) {
            if (!std.mem.eql(u8, builder.text(index), "await")) continue;
            if (builder.function_depth(index, range) < 2) return true;
        }

        return false;
    }

    fn function_depth(builder: *const Builder, token: u32, range: TokenRange) u32 {
        assert(range.start <= token);
        assert(token < range.end);

        var depth: u32 = 0;

        for (builder.outline.scopes.const_slice()) |scope| {
            if (scope.kind != .function) continue;
            if (scope.token_start > token) continue;
            if (token >= scope.token_end) continue;
            if (scope.token_start < range.start) continue;
            if (scope.token_end > range.end) continue;

            depth += 1;
        }

        assert(depth <= builder.outline.scopes.count());

        return depth;
    }

    fn build_calls(builder: *Builder) void {
        assert(builder.outline.by_start.count() == builder.outline.scopes.count());

        var index: u32 = 0;

        while (index < builder.count()) {
            const callee = builder.callee_at(index) orelse {
                index += 1;

                continue;
            };

            const open = callee.chain + 1;

            const close = builder.call_close(open) orelse {
                index = callee.chain + 1;

                continue;
            };

            builder.push_call(callee, .{ .close = close, .open = open });

            assert(open > index);

            index = open + 1;
        }
    }

    fn callee_at(builder: *const Builder, index: u32) ?Callee {
        assert(index < builder.count());

        if (!builder.is_name(index)) return null;
        if (builder.is_dotted_tail(index)) return null;

        const is_new = std.mem.eql(u8, builder.text(index), "new");
        var head = index;
        if (is_new) head = builder.significant_next(index + 1) orelse return null;
        if (!builder.is_name(head)) return null;

        const chain = builder.chain_end(head);

        assert(chain >= head);

        return .{ .chain = chain, .head = head, .is_new = is_new, .keyword = index };
    }

    fn call_close(builder: *const Builder, open: u32) ?u32 {
        assert(open > 0);

        if (open >= builder.count()) return null;
        if (!builder.tokens[open].is_punctuation(.paren_open)) return null;

        const close = builder.pairs.partner_of(open) orelse return null;

        assert(close > open);

        return close;
    }

    fn push_call(builder: *Builder, callee: Callee, parens: Parens) void {
        assert(callee.chain < parens.open);
        assert(parens.open < parens.close);

        const segments = &builder.outline.segments;
        const segment_first = segments.count();
        var segment_count: u32 = 0;

        if (callee.is_new) {
            if (!segments.full()) {
                segments.push(builder.tokens[callee.keyword].span());
                segment_count += 1;
            }
        }

        var segment = callee.head;

        while (segment <= callee.chain) : (segment += 2) {
            if (!builder.is_name(segment)) continue;
            if (segments.full()) continue;

            segments.push(builder.tokens[segment].span());
            segment_count += 1;
        }

        const scope = builder.scope_of(parens.open, false);

        assert(segment_first + segment_count == segments.count());

        if (builder.outline.calls.full()) return;

        builder.outline.calls.push(.{
            .callee_segment_count = segment_count,
            .callee_segment_first = segment_first,
            .paren_close = parens.close,
            .paren_open = parens.open,
            .scope = scope,
        });
    }

    fn build_statements(builder: *Builder) void {
        assert(builder.outline.statements.empty());

        var levels: Levels = .{ .count = 0, .depths = @splat(0), .starts = @splat(0) };

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);
            const token = builder.tokens[index];

            if (token.kind == .block_start) {
                if (token.length == 1) builder.statement_open(&levels, index);

                continue;
            }

            if (token.kind == .block_end) {
                const closes_hole = if (builder.pairs.partner_of(index)) |open|
                    builder.tokens[open].length != 1
                else
                    false;

                if (!closes_hole) builder.statement_close(&levels, index);

                continue;
            }

            if (builder.pairs.depth_of(index) != levels.depths[levels.count]) continue;

            const terminates = token.is_punctuation(.semicolon);

            if (!terminates) {
                if (!builder.ends_line(index)) continue;
            }

            const end = if (terminates) index else index + 1;

            builder.push_statement(.{ .end = end, .start = levels.starts[levels.count] });
            levels.starts[levels.count] = index + 1;
        }

        while (levels.count > 0) : (levels.count -= 1) {
            builder.push_statement(.{
                .end = builder.count(),
                .start = levels.starts[levels.count],
            });
        }

        assert(levels.count == 0);

        builder.push_statement(.{ .end = builder.count(), .start = levels.starts[0] });
    }

    fn statement_open(builder: *Builder, levels: *Levels, index: u32) void {
        assert(index < builder.count());
        assert(levels.count < scope_stack_max);

        const depth = builder.pairs.depth_of(index);
        const level = levels.count;

        if (depth == levels.depths[level]) {
            if (builder.outline.braces.get(index) == .block) {
                builder.push_statement(.{ .end = index, .start = levels.starts[level] });
                levels.starts[level] = index + 1;
            }
        }

        if (level + 1 >= scope_stack_max) return;

        levels.count = level + 1;

        levels.depths[level + 1] = depth + 1;
        levels.starts[level + 1] = index + 1;
    }

    fn statement_close(builder: *Builder, levels: *Levels, index: u32) void {
        assert(index < builder.count());
        assert(levels.count < scope_stack_max);

        const depth = builder.pairs.depth_of(index);

        if (levels.count > 0) {
            if (levels.depths[levels.count] == depth + 1) {
                builder.push_statement(.{ .end = index, .start = levels.starts[levels.count] });
                levels.count -= 1;
            }
        }

        const level = levels.count;
        if (depth != levels.depths[level]) return;

        const reopens = if (builder.pairs.partner_of(index)) |open|
            levels.starts[level] == open + 1
        else
            false;

        if (!reopens) builder.push_statement(.{ .end = index, .start = levels.starts[level] });

        levels.starts[level] = index + 1;
    }

    fn push_statement(builder: *Builder, range: TokenRange) void {
        assert(range.start <= builder.count());
        assert(range.end <= builder.count());

        const first = builder.significant_next(range.start) orelse return;
        if (first >= range.end) return;

        const scope = builder.scope_of(first, false);

        if (scope) |index| assert(index < builder.outline.scopes.count());

        if (builder.outline.statements.full()) return;

        builder.outline.statements.push(.{
            .scope = scope,
            .token_end = range.end,
            .token_start = first,
        });
    }

    fn build_assigned(builder: *Builder) void {
        assert(builder.outline.assigned.empty());

        for (0..builder.count()) |position| {
            const index: u32 = @intCast(position);

            const writes = builder.tokens[index].is_punctuation(.assign) or
                builder.is_compound_assign(index) or builder.is_update(index);

            if (!writes) continue;

            const target = builder.significant_previous(index) orelse continue;
            if (builder.tokens[target].kind != .identifier) continue;

            if (builder.significant_previous(target)) |before| {
                if (builder.tokens[before].is_punctuation(.dot)) continue;
            }

            if (builder.outline.assigned.full()) continue;

            builder.outline.assigned.push(.{ .name = builder.tokens[target].span() });
        }

        assert(builder.outline.assigned.count() <= builder.count());
    }

    fn is_compound_assign(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (!builder.tokens[index].is_punctuation(.other)) return false;

        const text_held = builder.text(index);
        if (text_held.len < 2) return false;
        if (!std.mem.endsWith(u8, text_held, "=")) return false;
        return !contains(&.{ "==", "=>", "===" }, text_held);
    }

    fn is_update(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (!builder.tokens[index].is_punctuation(.other)) return false;
        return contains(&.{ "++", "--" }, builder.text(index));
    }

    fn breaks_line(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (index + 1 >= builder.count()) return true;

        const start = builder.tokens[index].end();
        const end = builder.tokens[index + 1].offset;

        assert(start <= end);

        return std.mem.findScalar(u8, builder.source[start..end], '\n') != null;
    }

    fn chain_end(builder: *const Builder, first: u32) u32 {
        assert(first < builder.count());

        var last = first;

        while (last + 2 < builder.count()) : (last += 2) {
            if (!builder.tokens[last + 1].is_punctuation(.dot)) break;
            if (!builder.is_name(last + 2)) break;
        }

        assert(last >= first);
        assert(last < builder.count());

        return last;
    }

    fn is_dotted_tail(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (index < 2) return false;
        if (!builder.tokens[index - 1].is_punctuation(.dot)) return false;
        return builder.is_name(index - 2);
    }

    fn is_name(builder: *const Builder, index: u32) bool {
        assert(builder.tokens.len <= std.math.maxInt(u32));

        if (index >= builder.count()) return false;

        return switch (builder.tokens[index].kind) {
            .identifier, .keyword => true,
            .block_end, .block_start, .comment, .newline, .number, .punctuation, .string => false,
        };
    }

    fn is_significant(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        return Token.is_significant(builder.tokens[index].kind);
    }

    fn opens_brace(builder: *const Builder, index: u32) bool {
        assert(index < builder.count());

        if (builder.tokens[index].length != 1) return false;

        const classified = Brackets.classify(builder.source, builder.tokens[index]) orelse {
            return false;
        };

        if (!classified.opens) return false;
        return classified.bracket == .brace;
    }

    fn significant_last(builder: *const Builder, range: TokenRange) ?u32 {
        assert(range.start <= range.end);

        var index = @min(range.end, builder.count());

        while (index > range.start) {
            index -= 1;

            if (builder.is_significant(index)) return index;
        }

        assert(index <= range.start);

        return null;
    }

    fn significant_next(builder: *const Builder, from: u32) ?u32 {
        assert(from < std.math.maxInt(u32));

        return stream.significant_next(builder.tokens, .{ .from = from, .until = builder.count() });
    }

    fn significant_previous(builder: *const Builder, before: u32) ?u32 {
        assert(before < std.math.maxInt(u32));

        return stream.significant_previous(builder.tokens, before);
    }

    fn text(builder: *const Builder, index: u32) []const u8 {
        assert(builder.tokens.len <= std.math.maxInt(u32));
        assert(index < builder.tokens.len);

        if (index >= builder.count()) return "";
        return builder.tokens[index].text(builder.source);
    }

    fn text_is(builder: *const Builder, index: ?u32, word: []const u8) bool {
        assert(word.len > 0);

        if (index == null) return false;

        const held = index.?;
        return std.mem.eql(u8, builder.text(held), word);
    }

    fn count(builder: *const Builder) u32 {
        assert(builder.tokens.len <= std.math.maxInt(u32));

        return @intCast(builder.tokens.len);
    }
};

const Braces = struct {
    close: u32,
    open: u32,
};

const MemberHeader = struct {
    colon: ?u32,
    first: ?u32,
};

const Parens = struct {
    close: u32,
    open: u32,
};

const TokenRange = struct {
    end: u32,
    start: u32,
};

const Callee = struct {
    chain: u32,
    head: u32,
    is_new: bool,
    keyword: u32,
};

const DeclaratorScan = struct {
    closed_angle: bool = false,
    depth: u32,
    in_header: bool,
    saw_assign: bool = false,
    type_scan: TypeScan = .{},
};

const Levels = struct {
    count: u32,
    depths: [scope_stack_max]u32,
    starts: [scope_stack_max]u32,
};

const Stack = struct {
    depth: u32,
    indexes: [scope_stack_max]u32,

    fn push(stack: *Stack, index: u32) void {
        assert(stack.depth >= 1);
        assert(stack.depth <= scope_stack_max);
        assert(index < std.math.maxInt(u32));

        if (stack.depth == scope_stack_max) return;

        stack.indexes[stack.depth] = index;
        stack.depth += 1;
    }
};

const Starts = struct {
    scopes: []const Scope,
    token: u32,

    fn at_or_before(starts: Starts, index: u32) bool {
        assert(index < starts.scopes.len);

        return starts.scopes[index].token_start <= starts.token;
    }
};

const ItemScan = struct {
    base_depth: u32,
    end: u32,
    from: u32,
};

const PatternKind = enum {
    array,
    list,
    object,
};

const PatternFrame = struct {
    end: u32,
    index: u32,
    kind: PatternKind,
};

const PatternStack = struct {
    depth: u32 = 0,
    frames: [pattern_depth_max]PatternFrame = undefined,

    fn push(stack: *PatternStack, frame: PatternFrame) void {
        assert(stack.depth <= pattern_depth_max);
        assert(frame.index <= frame.end or frame.index == frame.end + 1);

        if (stack.depth >= pattern_depth_max) return;

        stack.frames[stack.depth] = frame;
        stack.depth += 1;
    }

    fn pop(stack: *PatternStack) void {
        assert(stack.depth > 0);
        assert(stack.depth <= pattern_depth_max);

        stack.depth -= 1;
    }

    fn top(stack: *PatternStack) *PatternFrame {
        assert(stack.depth > 0);
        assert(stack.depth <= pattern_depth_max);

        return &stack.frames[stack.depth - 1];
    }
};

const TypeScan = struct {
    angle_depth: u32 = 0,
    in_type: bool = false,

    fn advance(scan: *TypeScan, token: Token, source: []const u8) void {
        assert(token.end() <= source.len);
        assert(scan.angle_depth <= source.len);

        if (!scan.in_type) {
            if (token.is_punctuation(.colon)) scan.in_type = true;

            return;
        }

        if (is_angle_open(token, source)) {
            scan.angle_depth += 1;

            return;
        }

        const closers = angle_close_count(token, source);

        if (closers > 0) {
            scan.angle_depth -|= closers;

            return;
        }

        if (scan.angle_depth == 0) {
            if (token.is_punctuation(.assign)) scan.in_type = false;
        }
    }
};

const Value = struct {
    token_end: u32,
    token_start: u32,
};

pub const pattern_nodes_max: u32 = 1_024;
const chain_links = [_][]const u8{ "catch", "finally", "then" };
const binding_continuation_words = [_][]const u8{ "!", ",", ":", ";", "=" };

const continuation_words = [_][]const u8{
    "!=",
    "!==",
    "%",
    "%=",
    "&",
    "&&=",
    "&=",
    "**",
    "**=",
    "*=",
    "+",
    "+=",
    "-",
    "-=",
    "/=",
    "<",
    "<<",
    "<<=",
    "<=",
    "===",
    "=>",
    ">",
    ">=",
    ">>",
    ">>=",
    ">>>",
    ">>>=",
    "?",
    "?.",
    "??",
    "??=",
    "^",
    "^=",
    "catch",
    "else",
    "finally",
    "in",
    "instanceof",
    "|",
    "|=",
    "||=",
};

const expression_keywords = [_][]const u8{
    "await",
    "delete",
    "extends",
    "in",
    "instanceof",
    "new",
    "throw",
    "typeof",
    "void",
};

const expression_operators = [_][]const u8{
    "+",
    "-",
    "?",
    "=>",
    "%",
    "**",
    "??",
    "|",
    "^",
    "~",
    "<<",
    ">>",
    ">>>",
    "===",
    "!==",
    "...",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
    "**=",
    "&&=",
    "||=",
    "??=",
    "&=",
    "|=",
    "^=",
    "<<=",
    ">>=",
    ">>>=",
};

const header_words = [_][]const u8{ "catch", "for", "if", "switch", "while", "with" };

const open_operators = [_][]const u8{
    "+",
    "-",
    "?",
    "=>",
    "%",
    "**",
    "??",
    "|",
    "^",
    "<<",
    ">>",
    ">>>",
    "===",
    "!==",
    "?.",
    "...",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
    "**=",
    "&&=",
    "||=",
    "??=",
    "&=",
    "|=",
    "^=",
    "<<=",
    ">>=",
    ">>>=",
};

const operand_words = [_][]const u8{
    "as",
    "await",
    "class",
    "delete",
    "extends",
    "function",
    "implements",
    "in",
    "instanceof",
    "new",
    "satisfies",
    "typeof",
    "void",
};

const header_continuation_words = [_][]const u8{ "extends", "implements" };
const parameter_modifiers = [_][]const u8{
    "override",
    "private",
    "protected",
    "public",
    "readonly",
};
const item_prefixes_max: u32 = 64;
const pattern_depth_max: u32 = 64;
const prefix_operators = [_][]const u8{ "!", "++", "--", "~" };
const return_type_leads = [_][]const u8{ "&", ":", "=>", "|" };
const scope_stack_max: u32 = 1 << 8;
const statement_words = [_][]const u8{ "catch", "else", "finally" };

const type_continuation_words = [_][]const u8{
    "&",
    ",",
    ".",
    ":",
    ";",
    "=",
    "=>",
    ">",
    ">>",
    ">>>",
    "?",
    "|",
};

const type_open_words = [_][]const u8{
    "&",
    ".",
    ":",
    "=>",
    "?",
    "asserts",
    "extends",
    "infer",
    "is",
    "keyof",
    "new",
    "readonly",
    "typeof",
    "unique",
    "|",
};

comptime {
    assert(pattern_depth_max > 0);
    assert(pattern_nodes_max > 0);
    assert(scope_stack_max > 1);
}

pub fn build(
    source: []const u8,
    tokens: []const Token,
    pairs: *const Brackets,
    outline: *Outline,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(pairs.count() == tokens.len);

    outline.clear();

    var builder: Builder = .{
        .outline = outline,
        .pairs = pairs,
        .source = source,
        .tokens = tokens,
    };

    builder.build_braces();
    builder.build_scopes();
    builder.index_scopes();
    builder.build_declarations();
    builder.build_objects();
    builder.build_calls();
    builder.build_statements();
    builder.build_assigned();

    assert(outline.braces.count() == tokens.len);
    assert(outline.by_start.count() == outline.scopes.count());
}

pub fn chain_fate(
    call: *const Call,
    source: []const u8,
    tokens: []const Token,
    statements: []const Statement,
) Fate {
    assert(call.paren_close <= tokens.len);
    assert(call.paren_open <= call.paren_close);
    assert(source.len <= std.math.maxInt(u32));
    assert(statements.len <= std.math.maxInt(u32));

    const statement = innermost_statement(call, statements) orelse {
        return .{ .chained = false, .floating = false };
    };

    var index = call.paren_close + 1;
    var chained = false;

    while (index < statement.token_end) {
        const token = tokens[index];

        switch (token.kind) {
            .comment, .newline => {
                index += 1;

                continue;
            },
            else => {},
        }

        if (!token.is_punctuation(.dot)) break;

        const name = index + 1;
        if (name >= statement.token_end) break;

        if (contains(&chain_links, tokens[name].text(source))) chained = true;

        index = name + 1;
    }

    const leads = !leading_tokens(statement, call, tokens, source);
    return .{ .chained = chained, .floating = leads and !chained };
}

fn innermost_statement(call: *const Call, statements: []const Statement) ?Statement {
    assert(call.paren_open <= call.paren_close);
    assert(statements.len <= std.math.maxInt(u32));

    var found: ?Statement = null;

    for (statements) |statement| {
        if (statement.token_start > call.paren_open) continue;
        if (call.paren_open >= statement.token_end) continue;

        if (found) |held| {
            const width = statement.token_end - statement.token_start;
            if (width >= held.token_end - held.token_start) continue;
        }

        found = statement;
    }

    if (found) |held| assert(held.token_start <= call.paren_open);

    return found;
}

fn leading_tokens(
    statement: Statement,
    call: *const Call,
    tokens: []const Token,
    source: []const u8,
) bool {
    assert(statement.token_start <= call.paren_open);
    assert(call.paren_open < tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    var index = statement.token_start;

    while (index < call.paren_open) : (index += 1) {
        const token = tokens[index];

        switch (token.kind) {
            .comment, .newline, .identifier => continue,
            .punctuation => |punctuation| if (punctuation == .dot) continue,
            else => {},
        }

        if (contains(&.{ "new", "super", "this" }, token.text(source))) continue;
        return true;
    }

    return false;
}

fn contains(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| assert(word.len > 0);

    for (words) |word| {
        if (std.mem.eql(u8, word, text)) return true;
    }

    return false;
}

fn is_angle_open(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);

    return token.is_punctuation(.less);
}

fn angle_close_count(token: Token, source: []const u8) u32 {
    assert(token.end() <= source.len);

    if (token.is_punctuation(.greater)) return 1;
    if (!token.is_punctuation(.other)) return 0;

    const text_held = token.text(source);

    if (std.mem.eql(u8, text_held, ">>")) return 2;
    if (std.mem.eql(u8, text_held, ">>>")) return 3;
    return 0;
}

fn is_case_clause_stop(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);

    switch (token.kind) {
        .punctuation => |punctuation| return switch (punctuation) {
            .assign, .assign_declare, .colon, .semicolon => true,
            .other => std.mem.eql(u8, token.text(source), "?"),
            else => false,
        },
        .keyword => |keyword| return switch (keyword) {
            .branch,
            .branch_else,
            .@"break",
            .constant,
            .@"continue",
            .except,
            .loop,
            .loop_unbounded,
            .mutable,
            .@"return",
            .@"try",
            => true,
            else => contains(
                &.{ "default", "do", "finally", "switch", "throw" },
                token.text(source),
            ),
        },
        else => return false,
    }
}

fn is_class_header_hard_stop(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    return switch (token.kind) {
        .punctuation => |punctuation| punctuation == .semicolon,
        .keyword => |keyword| switch (keyword) {
            .branch,
            .branch_else,
            .@"break",
            .@"continue",
            .except,
            .function,
            .import,
            .loop,
            .loop_unbounded,
            .match,
            .mutable,
            .@"return",
            .@"struct",
            .@"try",
            => true,
            else => false,
        },
        else => false,
    };
}

fn is_class_header_stop(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);

    switch (token.kind) {
        .punctuation => |punctuation| return switch (punctuation) {
            .arrow, .assign, .assign_declare, .colon, .semicolon => true,
            .other => std.mem.eql(u8, token.text(source), "=>"),
            else => false,
        },
        .keyword => |keyword| return switch (keyword) {
            .constant, .declare => true,
            else => contains(
                &.{ "await", "default", "finally", "throw", "yield" },
                token.text(source),
            ),
        },
        else => return false,
    }
}

fn is_return_type_stop(token: Token, source: []const u8) bool {
    assert(token.end() <= source.len);

    switch (token.kind) {
        .punctuation => |punctuation| return switch (punctuation) {
            .assign, .assign_declare, .comma, .semicolon => true,
            else => false,
        },
        .keyword => |keyword| return switch (keyword) {
            .branch,
            .branch_else,
            .@"break",
            .constant,
            .@"continue",
            .declare,
            .except,
            .function,
            .import,
            .loop,
            .loop_unbounded,
            .match,
            .mutable,
            .@"return",
            .@"struct",
            .@"try",
            => true,
            else => contains(
                &.{ "case", "default", "do", "export", "finally", "throw" },
                token.text(source),
            ),
        },
        else => return false,
    }
}

fn scope_precedes(scopes: []const Scope, left: u32, right: u32) bool {
    assert(left < scopes.len);
    assert(right < scopes.len);

    const first = scopes[left];
    const second = scopes[right];
    if (first.token_start != second.token_start) return first.token_start < second.token_start;
    return first.token_end > second.token_end;
}
