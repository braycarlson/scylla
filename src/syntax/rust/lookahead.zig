const std = @import("std");
const assert = std.debug.assert;
const Frame = @import("expression.zig").Frame;
const Kind = @import("kind.zig").Kind;
const Token = @import("../token.zig");
const Variant = @import("expression.zig").Variant;
const delimiter = @import("delimiter.zig");
const expression = @import("expression.zig");
const kind_count = @import("kind.zig").kind_count;

pub const Cursor = struct {
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,

    pub fn attribute_end(cursor: *const Cursor, from: u32) u32 {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = cursor.significant_scan(from);

        for (0..cursor.raw.len + 1) |_| {
            if (cursor.kind_at(position) != .pound) break;

            const close = cursor.attribute_close(position) orelse break;

            assert(close > position);

            position = cursor.significant_scan(close);
        }

        return position;
    }

    fn attribute_close(cursor: *const Cursor, from: u32) ?u32 {
        assert(cursor.kind_at(from) == .pound);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = cursor.significant_scan(from + 1);

        if (cursor.kind_at(position) == .bang) {
            position = cursor.significant_scan(position + 1);
        }

        if (cursor.kind_at(position) != .bracket_open) return null;
        return delimiter.balanced_end(cursor.raw, position);
    }

    pub fn attribute_last(cursor: *const Cursor, bounds: struct { end: u32, from: u32 }) ?u32 {
        assert(bounds.from <= bounds.end);
        assert(bounds.end <= cursor.raw.len);

        var last: ?u32 = null;
        var position = bounds.from;

        for (bounds.from..bounds.end) |_| {
            if (position >= bounds.end) break;

            const kind = cursor.raw[position];

            if (kind == .pound) {
                last = position;
                position = cursor.attribute_close(position) orelse break;
            } else if (kind == .doc_comment) {
                const text = cursor.tokens[position].text(cursor.source);

                if (outer_documented(text)) last = position;

                position += 1;
            } else if (is_layout(kind)) {
                position += 1;
            } else {
                break;
            }
        }

        return last;
    }

    pub fn balanced_generic(cursor: *const Cursor, from: u32) Rest {
        assert(from < std.math.maxInt(u32));
        assert(cursor.kind_at(from) == .less);

        var position = from;
        var depth: u32 = 0;

        for (0..scan_step_max) |_| {
            const kind = cursor.kind_at(position) orelse break;

            if (delimiter.is_opener(kind)) {
                position = delimiter.balanced_end(cursor.raw, position);

                continue;
            }

            if (kind == .less) depth += 1;

            var rest: ?Kind = kind;

            for (0..closer_width_max) |_| {
                const pair = split_of(rest.?);
                const closes = rest == .greater or (pair != null and pair.?.kind == .greater);
                if (!closes) break;

                depth -|= 1;
                rest = if (pair) |held| held.next else null;

                if (depth == 0) {
                    if (rest) |held| return .{ .kind = held, .position = position };
                    return cursor.rest_at(cursor.significant_scan(position + 1));
                }

                if (rest == null) break;
            }

            position += 1;
        }

        assert(position >= from);

        return cursor.rest_at(@min(position, cursor.count()));
    }

    pub fn binding_after(cursor: *const Cursor, from: u32) ?Kind {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = cursor.significant_scan(from + 1);

        if (cursor.kind_at(position) == .colon_colon) {
            position = cursor.significant_scan(position + 1);
        }

        const kind = cursor.kind_at(position) orelse return null;

        if (kind == .less) return cursor.balanced_generic(position).kind;
        if (kind != .paren_open) return kind;
        return cursor.kind_at(
            cursor.significant_scan(delimiter.balanced_end(cursor.raw, position)),
        );
    }

    pub fn choose_generics_over_qpath(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (cursor.kind_at(from) != .less) return false;

        const first = cursor.significant_scan(from + 1);
        const kind = cursor.kind_at(first) orelse return false;
        if (cursor.attribute_last(.{ .end = first, .from = from + 1 }) != null) return false;

        switch (kind) {
            .const_keyword, .greater, .pound => return true,
            else => {},
        }

        const width: u32 = if (kind == .apostrophe) 2 else 1;
        const named = kind == .apostrophe or is_name(kind) or is_reserved(kind);
        if (!named) return false;

        const second = cursor.kind_at(cursor.significant_scan(first + width)) orelse return false;

        return switch (second) {
            .colon, .comma, .equal, .greater, .question => true,
            else => false,
        };
    }

    pub fn closes_over_an_item(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const kind = cursor.kind_at(from) orelse return false;
        const position_next = cursor.significant_scan(from + 1);
        const next = cursor.kind_at(position_next) orelse return false;
        const captured = next == .move_keyword or next == .use_keyword;

        return switch (kind) {
            .const_keyword => is_bar(next) or captured or next == .static_keyword,
            .static_keyword => is_bar(next) or captured,
            .use_keyword => {
                if (is_bar(next)) return true;

                const other = next != .async_keyword and next != .move_keyword;
                if (other) return false;

                const third = cursor.kind_at(cursor.significant_scan(position_next + 1));

                return is_bar(third orelse return false);
            },
            else => false,
        };
    }

    pub fn count(cursor: *const Cursor) u32 {
        assert(cursor.raw.len == cursor.tokens.len);
        assert(cursor.raw.len < std.math.maxInt(u32));

        return @intCast(cursor.raw.len);
    }

    fn excludes_a_signature(cursor: *const Cursor, pair: struct { first: u32, second: u32 }) bool {
        assert(pair.first < pair.second);
        assert(pair.second < cursor.raw.len);

        const position_third = cursor.significant_scan(pair.second + 1);
        const third = cursor.kind_at(position_third) orelse return false;
        const constant = third == .impl_keyword or third == .trait_keyword;
        if (constant) return true;
        if (cursor.word_at(position_third, "auto")) return true;

        const fourth = cursor.kind_at(cursor.significant_scan(position_third + 1));
        const next = cursor.raw[pair.second];
        const foreign = cursor.raw[pair.first] == .unsafe_keyword and next == .extern_keyword;

        if (foreign) {
            if (third == .brace_open) return true;
            return third == .string_literal and fourth == .brace_open;
        }

        const generated = cursor.raw[pair.first] == .async_keyword and next == .gen_keyword;

        if (generated) {
            if (third == .brace_open) return true;

            const captured = third == .move_keyword or third == .use_keyword;

            return captured and fourth == .brace_open;
        }

        return false;
    }

    pub fn groups_a_bound(cursor: *const Cursor, from: u32) bool {
        assert(cursor.kind_at(from) == .paren_open);
        assert(cursor.raw.len == cursor.tokens.len);

        const end = delimiter.balanced_end(cursor.raw, from);
        const follower = cursor.kind_at(cursor.significant_scan(end)) orelse return false;
        if (!is_plus(follower)) return false;

        const first = cursor.significant_scan(from + 1);
        const kind = cursor.kind_at(first) orelse return false;

        const bounded = switch (kind) {
            .async_keyword,
            .const_keyword,
            .for_keyword,
            .question,
            .tilde,
            .use_keyword,
            => true,
            else => expression.opens_a_path(kind),
        };

        if (!bounded) return false;
        if (cursor.opens_a_signature(first, false)) return false;
        if (cursor.macro_bang(first) != null) return false;

        const after = if (kind == .for_keyword) cursor.binder_end(first) else first;
        if (cursor.opens_a_signature(after, false)) return false;
        return cursor.holds_one_bound(.{ .closer = end - 1, .from = after });
    }

    fn binder_end(cursor: *const Cursor, from: u32) u32 {
        assert(cursor.kind_at(from) == .for_keyword);

        const opener = cursor.significant_scan(from + 1);
        if (cursor.kind_at(opener) != .less) return opener;

        const rest = cursor.balanced_generic(opener);

        assert(rest.position > opener);

        return rest.position;
    }

    fn holds_one_bound(cursor: *const Cursor, bounds: struct { closer: u32, from: u32 }) bool {
        assert(bounds.closer < cursor.raw.len);
        assert(bounds.from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = bounds.from;
        var depth: u32 = 0;

        for (0..scan_step_max) |_| {
            if (position >= bounds.closer) return true;

            const kind = cursor.raw[position];

            if (depth == 0) {
                const plural = kind == .comma or is_plus(kind);
                if (plural) return false;
            }

            if (kind == .less) depth += 1;
            if (kind == .greater) depth -|= 1;

            if (delimiter.is_opener(kind)) {
                position = delimiter.balanced_end(cursor.raw, position);
            } else {
                position += 1;
            }
        }

        return false;
    }

    pub fn implementation_separator(cursor: *const Cursor, from: u32) ?u32 {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var depth: u32 = 0;
        var ended = false;
        var position = from;

        for (0..scan_step_max) |_| {
            position = cursor.significant_scan(position);

            const kind = cursor.kind_at(position) orelse return null;
            if (delimiter.is_closer(kind)) return null;

            if (depth == 0) {
                const separates = kind == .for_keyword and ended;
                if (separates) return position;

                switch (kind) {
                    .brace_open, .semicolon, .where_keyword => return null,
                    else => {},
                }
            }

            if (kind == .less) depth += 1;
            if (kind == .greater) depth -|= 1;

            if (delimiter.is_opener(kind)) {
                ended = true;
                position = delimiter.balanced_end(cursor.raw, position);
            } else {
                ended = ends_a_type(kind) and !cursor.word_at(position, "dyn");
                position += 1;
            }
        }

        return null;
    }

    pub fn kind_at(cursor: *const Cursor, position: u32) ?Kind {
        assert(cursor.raw.len == cursor.tokens.len);
        assert(cursor.raw.len <= std.math.maxInt(u32));

        if (position >= cursor.raw.len) return null;
        return cursor.raw[position];
    }

    pub fn macro_bang(cursor: *const Cursor, from: u32) ?u32 {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        if (cursor.kind_at(position) == .colon_colon) {
            position = cursor.significant_scan(position + 1);
        }

        for (0..cursor.raw.len + 1) |_| {
            const kind = cursor.kind_at(position) orelse return null;
            if (!is_segment(kind)) return null;

            position = cursor.significant_scan(position + 1);

            if (cursor.kind_at(position) == .colon_colon) {
                const after = cursor.significant_scan(position + 1);

                if (cursor.kind_at(after) == .less) {
                    position = cursor.balanced_generic(after).position;
                }
            }

            const next = cursor.kind_at(position) orelse return null;
            if (next == .bang) return position;
            if (next != .colon_colon) return null;

            position = cursor.significant_scan(position + 1);

            assert(position > from);
        }

        return null;
    }

    pub fn names_a_parameter(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const kind = cursor.kind_at(from) orelse return false;
        var position = from;
        const qualified = kind == .ampersand or kind == .mut_keyword;

        if (qualified) {
            position = cursor.significant_scan(from + 1);
        }

        const doubled = kind == .ampersand and cursor.kind_at(position) == .ampersand;

        if (doubled) {
            const adjacent = cursor.tokens[from].end() == cursor.tokens[position].offset;
            if (!adjacent) return false;

            position = cursor.significant_scan(position + 1);
        }

        const name = cursor.kind_at(position) orelse return false;
        const named = is_name(name) or is_reserved(name);

        return named and cursor.kind_at(cursor.significant_scan(position + 1)) == .colon;
    }

    pub fn miscased(cursor: *const Cursor, position: u32) bool {
        assert(position < cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const text = cursor.tokens[position].text(cursor.source);

        for (item_words) |word| {
            if (std.ascii.eqlIgnoreCase(text, word)) return true;
        }

        for (import_words) |word| {
            if (std.mem.eql(u8, text, word)) return true;
        }

        return false;
    }

    fn closes_generic(cursor: *const Cursor, from: u32) bool {
        assert(from < std.math.maxInt(u32));
        assert(cursor.kind_at(from) == .less);

        var position = from;
        var previous: Kind = .less;
        var ended = false;
        var depth: u32 = 0;

        for (0..scan_step_max) |_| {
            const kind = cursor.kind_at(position) orelse return false;

            if (is_layout(kind)) {
                position += 1;

                continue;
            }

            const stopped = kind == .semicolon or delimiter.is_closer(kind);
            if (stopped) return false;

            const repeated = ended and is_name(kind);
            if (repeated) return false;

            if (kind == .brace_open) {
                const invoked = previous == .bang and !ended;
                const enclosed = invoked or precedes_a_constant(previous);
                if (!enclosed) return false;
            }

            const leading = cursor.word_at(position, "async") or cursor.word_at(position, "dyn");

            ended = switch (kind) {
                .bang => !ended,
                .brace_open, .paren_open => true,
                else => is_segment(kind) and previous != .apostrophe and !leading,
            };

            previous = kind;

            if (delimiter.is_opener(kind)) {
                position = delimiter.balanced_end(cursor.raw, position);

                continue;
            }

            if (kind == .less) depth += 1;
            if (kind == .greater) depth -= 1;
            if (kind == .greater_equal) depth -= 1;
            if (kind == .greater_greater_equal) depth -|= 2;
            if (depth == 0) return true;

            position += 1;
        }

        return false;
    }

    pub fn misread_generic(cursor: *const Cursor, from: u32) ?u32 {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        if (cursor.kind_at(position) == .colon_colon) {
            position = cursor.significant_scan(position + 1);
        }

        for (0..scan_step_max) |_| {
            const kind = cursor.kind_at(position) orelse return null;
            if (!is_segment(kind)) return null;

            position = cursor.significant_scan(position + 1);

            const next = cursor.kind_at(position) orelse return null;

            if (next == .less) {
                return if (cursor.closes_generic(position)) null else position;
            }

            if (next != .colon_colon) return null;

            position = cursor.significant_scan(position + 1);
        }

        return null;
    }

    pub fn names_a_macro(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (!cursor.word_at(from, "macro_rules")) return false;

        var position = cursor.significant_scan(from + 1);

        if (cursor.kind_at(position) == .bang) {
            position = cursor.significant_scan(position + 1);
        }

        const name = cursor.kind_at(position) orelse return false;

        return is_name(name) or is_reserved(name);
    }

    pub fn opens_a_closure_at(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const kind = cursor.kind_at(from) orelse return false;
        const position_next = cursor.significant_scan(from + 1);
        const next = cursor.kind_at(position_next) orelse .error_token;
        const captured = next == .move_keyword or next == .use_keyword;

        return switch (kind) {
            .@"or", .or_or, .static_keyword, .use_keyword => true,
            .async_keyword => !cursor.opens_an_async_block(from),
            .const_keyword => is_bar(next) or captured or next == .static_keyword,
            .for_keyword => next == .less and cursor.choose_generics_over_qpath(position_next),
            .move_keyword => next != .paren_open or
                cursor.attribute_last(.{ .end = position_next, .from = from + 1 }) != null,
            else => false,
        };
    }

    pub fn opens_a_dyn_bound_after(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const next = cursor.kind_at(cursor.significant_scan(from + 1)) orelse return false;
        if (is_segment(next)) return true;

        return switch (next) {
            .apostrophe, .for_keyword, .paren_open, .question => true,
            else => false,
        };
    }

    pub fn opens_a_foreign_module(cursor: *const Cursor, from: u32) bool {
        assert(from < std.math.maxInt(u32));
        assert(cursor.raw.len == cursor.tokens.len);

        var position = cursor.significant_scan(from);

        assert(position >= from);

        if (cursor.kind_at(position) == .unsafe_keyword) {
            position = cursor.significant_scan(position + 1);

            assert(position > from);
        }

        if (cursor.kind_at(position) != .extern_keyword) return false;

        position = cursor.significant_scan(position + 1);

        if (cursor.kind_at(position) == .string_literal) {
            position = cursor.significant_scan(position + 1);
        }

        return cursor.kind_at(position) == .brace_open;
    }

    pub fn opens_a_generator(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (cursor.kind_at(from) != .gen_keyword) return false;

        const pos1 = cursor.significant_scan(from + 1);
        const next = cursor.kind_at(pos1) orelse return false;
        const pos2 = cursor.significant_scan(pos1 + 1);

        return switch (next) {
            .brace_open => true,
            .move_keyword, .use_keyword => cursor.kind_at(pos2) == .brace_open,
            else => false,
        };
    }

    pub fn opens_a_restriction(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const pos1 = cursor.significant_scan(from + 1);
        if (cursor.kind_at(pos1) != .paren_open) return false;

        const pos2 = cursor.significant_scan(pos1 + 1);
        const inner = cursor.kind_at(pos2);
        if (inner == .in_keyword) return true;

        const scoped = inner == .crate_keyword or inner == .self_lower or inner == .super_keyword;
        if (!scoped) return false;

        const close = cursor.significant_scan(pos2 + 1);
        return cursor.kind_at(close) == .paren_close;
    }

    pub fn opens_a_reuse_item(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (!cursor.word_at(from, "reuse")) return false;

        const position = cursor.significant_scan(from + 1);
        const next = cursor.kind_at(position) orelse return false;
        const pathed = next == .less or is_segment(next);
        if (pathed) return true;
        return cursor.opens_an_implementation(position);
    }

    pub fn opens_a_signature(cursor: *const Cursor, from: u32, public: bool) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const kind = cursor.kind_at(from) orelse return false;
        if (kind == .fn_keyword) return true;

        const second = cursor.significant_scan(from + 1);
        const next = cursor.kind_at(second) orelse return false;
        const signed = cursor.qualifies_a_signature_at(from) or (public and kind == .pub_keyword);

        if (signed) {
            if (next == .fn_keyword) return true;

            const paired = qualifies_a_signature(next) or (public and next == .pub_keyword);

            if (paired) {
                if (!cursor.excludes_a_signature(.{ .first = from, .second = second })) return true;
            }
        }

        if (kind != .extern_keyword) return false;
        if (next != .string_literal) return false;

        const position_third = cursor.significant_scan(second + 1);
        const third = cursor.kind_at(position_third) orelse return false;
        if (third == .fn_keyword) return true;

        const unsigned = !cursor.qualifies_a_signature_at(position_third) and third != .pub_keyword;
        if (unsigned) return false;

        const position_fourth = cursor.significant_scan(position_third + 1);
        const fourth = cursor.kind_at(position_fourth) orelse return false;
        const functional = fourth == .fn_keyword or fourth == .pub_keyword;
        if (functional) return true;
        return cursor.qualifies_a_signature_at(position_fourth);
    }

    pub fn opens_a_static(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const kind = cursor.kind_at(from) orelse return false;
        if (kind == .static_keyword) return !cursor.closes_over_an_item(from);

        const qualified = kind == .unsafe_keyword or cursor.word_at(from, "safe");
        if (!qualified) return false;
        return cursor.kind_at(cursor.significant_scan(from + 1)) == .static_keyword;
    }

    pub fn opens_a_statement_item(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const position = cursor.attribute_end(from);
        const kind = cursor.kind_at(position) orelse return false;
        const next = cursor.kind_at(cursor.significant_scan(position + 1)) orelse .error_token;

        if (expression.opens_a_path(kind)) {
            const unified = kind == .union_keyword and is_name(next);
            if (unified) return true;
            if (cursor.word_at(position, "async")) return next == .fn_keyword;
            if (cursor.opens_a_reuse_item(position)) return true;
            if (cursor.opens_a_trait(position)) return true;
            return cursor.names_a_macro(position);
        }

        if (cursor.closes_over_an_item(position)) return false;
        if (cursor.opens_a_signature(position, true)) return true;

        return switch (kind) {
            .const_keyword => next != .brace_open,
            .enum_keyword,
            .extern_keyword,
            .final_keyword,
            .impl_keyword,
            .macro_keyword,
            .mod_keyword,
            .pub_keyword,
            .static_keyword,
            .struct_keyword,
            .trait_keyword,
            .type_keyword,
            .use_keyword,
            => true,
            .unsafe_keyword => {
                if (next == .mod_keyword) return true;
                if (cursor.opens_a_foreign_module(position)) return true;
                if (cursor.opens_a_static(position)) return true;
                if (cursor.opens_a_trait(position)) return true;
                return cursor.opens_an_implementation(position);
            },
            else => false,
        };
    }

    pub fn opens_a_statement_macro(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        const start = cursor.attribute_end(from);
        var position = start;
        const held = cursor.kind_at(position) orelse .error_token;
        if (!expression.opens_a_path(held)) return false;

        position = cursor.macro_bang(position) orelse return false;

        assert(position < cursor.raw.len);

        const macro_rules = cursor.word_at(start, "macro_rules") and
            cursor.significant_scan(start + 1) == position;

        position = cursor.significant_scan(position + 1);

        if (macro_rules) {
            if (is_name(cursor.kind_at(position) orelse .error_token)) {
                position = cursor.significant_scan(position + 1);
            }
        }

        const kind = cursor.kind_at(position) orelse .error_token;
        if (!delimiter.is_opener(kind)) return false;

        const after = cursor.significant_scan(delimiter.balanced_end(cursor.raw, position));
        const follower = cursor.kind_at(after) orelse .error_token;
        if (kind == .brace_open) return follower != .dot and follower != .question;
        return follower == .semicolon;
    }

    pub fn opens_a_trait(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        if (cursor.kind_at(position) == .impl_keyword) {
            const open = cursor.significant_scan(position + 1);
            if (cursor.kind_at(open) != .paren_open) return false;
            if (cursor.kind_at(cursor.significant_scan(open + 1)) == .in_keyword) return true;

            position = cursor.significant_scan(delimiter.balanced_end(cursor.raw, open));
        }

        if (cursor.kind_at(position) == .const_keyword) {
            position = cursor.significant_scan(position + 1);
        }

        if (cursor.kind_at(position) == .unsafe_keyword) {
            position = cursor.significant_scan(position + 1);
        }

        if (cursor.word_at(@min(position, cursor.count()), "auto")) {
            position = cursor.significant_scan(position + 1);
        }

        return cursor.kind_at(position) == .trait_keyword;
    }

    pub fn opens_an_async_block(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (cursor.kind_at(from) != .async_keyword) return false;

        var position = cursor.significant_scan(from + 1);

        if (cursor.kind_at(position) == .gen_keyword) {
            position = cursor.significant_scan(position + 1);
        }

        const captured = cursor.kind_at(position) == .move_keyword or
            cursor.kind_at(position) == .use_keyword;

        if (captured) position = cursor.significant_scan(position + 1);
        return cursor.kind_at(position) == .brace_open;
    }

    pub fn opens_an_implementation(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        for (0..implementation_qualifier_max) |_| {
            const kind = cursor.kind_at(position) orelse return false;
            const unqualified = kind != .const_keyword and kind != .unsafe_keyword;
            if (unqualified) break;

            position = cursor.significant_scan(position + 1);

            assert(position > from);
        }

        return cursor.kind_at(position) == .impl_keyword;
    }

    fn qualifies_a_signature_at(cursor: *const Cursor, position: u32) bool {
        assert(position < cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        if (qualifies_a_signature(cursor.raw[position])) return true;
        if (cursor.word_at(position, "async")) return true;
        if (cursor.word_at(position, "gen")) return true;
        return cursor.word_at(position, "safe");
    }

    pub fn encloses_struct_fields(cursor: *const Cursor, from: u32) bool {
        assert(cursor.kind_at(from) == .brace_open);
        assert(cursor.raw.len == cursor.tokens.len);

        const end = delimiter.balanced_end(cursor.raw, from);
        if (cursor.raw[end - 1] != .brace_close) return false;

        const named = cursor.significant_scan(from + 1);
        const parted = cursor.significant_scan(named + 1);
        const name = cursor.kind_at(named) orelse return false;
        const follower = cursor.kind_at(parted) orelse return false;
        const nameless = !is_name(name) and !is_reserved(name);
        if (nameless) return false;

        const unfollowed = follower != .colon and follower != .comma;
        if (unfollowed) return false;

        var position = parted;

        for (0..scan_step_max) |_| {
            position = cursor.significant_scan(position);

            if (position >= end - 1) return true;

            const kind = cursor.raw[position];
            const ended = kind == .fat_arrow or kind == .semicolon;
            if (ended) return false;

            position = if (delimiter.is_opener(kind))
                delimiter.balanced_end(cursor.raw, position)
            else
                position + 1;
        }

        return false;
    }

    pub fn precedes_an_arm(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        for (0..scan_step_max) |_| {
            position = cursor.significant_scan(position);

            const kind = cursor.kind_at(position) orelse return false;
            if (kind == .fat_arrow) return position > from;
            if (!continues_a_pattern(kind)) return false;

            position = if (delimiter.is_opener(kind))
                delimiter.balanced_end(cursor.raw, position)
            else
                position + 1;
        }

        return false;
    }

    pub fn receiver_ahead(cursor: *const Cursor, from: u32) bool {
        assert(from <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;
        const referenced = cursor.kind_at(position) == .ampersand;
        const pointed = cursor.kind_at(position) == .star;
        const prefixed = referenced or pointed;
        if (prefixed) position = cursor.significant_scan(position + 1);

        if (referenced) {
            if (cursor.kind_at(position) == .apostrophe) {
                position = cursor.significant_scan(position + 2);
            }

            const pinned = cursor.word_at(@min(position, cursor.count()), "pin");

            if (pinned) {
                const after = cursor.significant_scan(@min(position, cursor.count()) + 1);
                const constant = cursor.kind_at(after) == .const_keyword;
                const unpointed = !constant and cursor.kind_at(after) != .mut_keyword;
                if (unpointed) return false;

                position = if (constant) cursor.significant_scan(after + 1) else after;
            }
        }

        const qualified = cursor.kind_at(position) == .mut_keyword or
            (pointed and cursor.kind_at(position) == .const_keyword);

        if (qualified) position = cursor.significant_scan(position + 1);
        if (cursor.kind_at(position) != .self_lower) return false;
        return cursor.kind_at(cursor.significant_scan(position + 1)) != .colon_colon;
    }

    fn rest_at(cursor: *const Cursor, position: u32) Rest {
        assert(position <= cursor.raw.len);
        assert(cursor.raw.len == cursor.tokens.len);

        return .{ .kind = cursor.kind_at(position), .position = position };
    }

    pub fn significant_scan(cursor: *const Cursor, from: u32) u32 {
        assert(from < std.math.maxInt(u32));
        assert(cursor.raw.len == cursor.tokens.len);

        var position = from;

        while (position < cursor.raw.len) : (position += 1) {
            if (!is_layout(cursor.raw[position])) break;
        }

        assert(position >= from);

        return position;
    }

    pub fn word_at(cursor: *const Cursor, position: u32, text: []const u8) bool {
        assert(position <= cursor.raw.len);
        assert(text.len > 0);

        if (cursor.kind_at(position) != .identifier) return false;
        return std.mem.eql(u8, cursor.tokens[position].text(cursor.source), text);
    }
};

pub const KindPair = struct {
    kind: Kind,
    next: Kind,
};

const Rest = struct {
    kind: ?Kind,
    position: u32,
};

pub const scan_step_max: u32 = 1 << 16;
pub const signature_qualifier_max: u32 = 8;
const closer_width_max: u32 = 2;
const implementation_qualifier_max: u32 = 2;
const import_words = [_][]const u8{ "import", "include", "require", "using" };

const item_words = [_][]const u8{
    "async",
    "const",
    "enum",
    "extern",
    "fn",
    "macro",
    "mod",
    "static",
    "struct",
    "trait",
    "type",
    "unsafe",
    "use",
};

const reserved: std.EnumSet(Kind) = reserved_set();

comptime {
    assert(implementation_qualifier_max < signature_qualifier_max);
    assert(import_words.len < item_words.len);
}

pub fn block_kind_of(kind: Kind) ?Kind {
    assert(kind.is_token());

    const result: ?Kind = switch (kind) {
        .async_keyword => .expr_async,
        .brace_open => .expr_block,
        .const_keyword => .expr_const,
        .loop_keyword => .expr_loop,
        .try_keyword => .expr_try_block,
        .unsafe_keyword => .expr_unsafe,
        else => null,
    };

    if (result) |held| assert(held.is_node());

    return result;
}

fn continues_a_pattern(kind: Kind) bool {
    assert(kind.is_token());
    assert(!is_layout(kind));

    if (opens_a_pattern(kind)) return true;

    return switch (kind) {
        .at, .brace_open, .greater, .@"or" => true,
        else => false,
    };
}

fn ends_a_type(kind: Kind) bool {
    assert(kind.is_token());
    assert(!is_layout(kind));

    if (is_segment(kind)) return true;

    return switch (kind) {
        .bang, .greater, .static_keyword, .underscore => true,
        else => false,
    };
}

pub fn exponent_of(bytes: []const u8) bool {
    assert(bytes.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (1..bytes.len) |offset| {
        if (std.ascii.toLower(bytes[offset]) != 'e') continue;

        var after = offset + 1;

        if (after < bytes.len) {
            const signed = bytes[after] == '+' or bytes[after] == '-';

            if (signed) after += 1;
        }

        if (after < bytes.len) {
            if (std.ascii.isDigit(bytes[after])) return true;
        }
    }

    return false;
}

pub fn kind_first_of(kind: Kind) Kind {
    assert(kind.is_token());

    const first = if (split_of(kind)) |pair| pair.kind else kind;

    assert(first.is_token());

    return first;
}

pub fn group_close_kind(frame: *const Frame, seen: u32) Kind {
    assert(frame.kind.is_node());
    assert(frame.is_bracketed());

    if (frame.variant == .paren) {
        const single = seen == 1 and frame.elements == 0;
        if (single) return .expr_paren;
        return .expr_tuple;
    }

    if (frame.variant == .array) {
        if (frame.stage == 1) return .expr_repeat;
    }

    return frame.kind;
}

pub fn group_kind(variant: Variant) Kind {
    assert(variant != .group);

    const kind: Kind = switch (variant) {
        .array => .expr_array,
        .call => .expr_call,
        .paren => .expr_paren,
        .@"struct" => .expr_struct,
        .subscript => .expr_index,
        .binary, .group, .top, .unary => .error_node,
    };

    assert(kind.is_node());

    return kind;
}

pub fn inner_documented(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const result = std.mem.startsWith(u8, text, "//!") or std.mem.startsWith(u8, text, "/*!");

    if (result) assert(text.len >= 3);

    return result;
}

pub fn is_bar(kind: Kind) bool {
    assert(kind.is_token());

    const bar = kind == .@"or" or kind == .or_or;

    if (bar) assert(!is_name(kind));

    return bar;
}

pub fn is_block_like(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .async_keyword,
        .brace_open,
        .const_keyword,
        .for_keyword,
        .if_keyword,
        .loop_keyword,
        .match_keyword,
        .try_keyword,
        .unsafe_keyword,
        .while_keyword,
        => true,
        else => false,
    };

    if (kind == .brace_open) assert(result);

    return result;
}

pub fn is_layout(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .comment or kind == .doc_comment;

    if (kind == .identifier) assert(!result);

    return result;
}

pub fn is_name(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .identifier, .union_keyword => true,
        else => false,
    };

    if (kind == .identifier) assert(result);

    return result;
}

pub fn is_plus(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .plus or kind == .plus_equal;

    if (result) assert(!is_name(kind));

    return result;
}

pub fn is_reserved(kind: Kind) bool {
    assert(kind.is_token());

    const result = reserved.contains(kind);

    if (is_name(kind)) assert(!result);

    return result;
}

pub fn is_segment(kind: Kind) bool {
    assert(kind.is_token());

    if (is_name(kind)) return true;

    const result = switch (kind) {
        .crate_keyword, .self_lower, .self_upper, .super_keyword => true,
        else => false,
    };

    if (kind == .self_lower) assert(result);

    return result;
}

pub fn operands_owed(frame: *const Frame) u32 {
    assert(frame.kind.is_node());

    const owed: u32 = switch (frame.variant) {
        .unary => 1,
        .binary => if (frame.kind == .field_value) 1 else 2,
        .array, .call, .group, .paren, .@"struct", .subscript, .top => 0,
    };

    assert(owed <= 2);

    return owed;
}

pub fn opens_a_bound(kind: Kind) bool {
    assert(kind.is_token());

    if (kind == .where_keyword) return false;
    if (kind == .tilde) return true;
    if (is_reserved(kind)) return true;
    return opens_a_type(kind);
}

pub fn opens_a_labelled(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_open, .for_keyword, .loop_keyword, .while_keyword => true,
        else => false,
    };
}

pub fn opens_a_pattern(kind: Kind) bool {
    assert(kind.is_token());

    if (is_segment(kind)) return true;
    if (expression.is_literal(kind)) return true;

    return switch (kind) {
        .ampersand,
        .bang,
        .box_keyword,
        .bracket_open,
        .colon_colon,
        .const_keyword,
        .dot_dot,
        .dot_dot_dot,
        .dot_dot_equal,
        .less,
        .minus,
        .mut_keyword,
        .paren_open,
        .ref_keyword,
        .underscore,
        => true,
        else => false,
    };
}

pub fn opens_a_type(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand,
        .apostrophe,
        .bang,
        .bracket_open,
        .colon_colon,
        .dyn_keyword,
        .extern_keyword,
        .fn_keyword,
        .for_keyword,
        .impl_keyword,
        .less,
        .paren_open,
        .question,
        .star,
        .typeof_keyword,
        .underscore,
        .unsafe_keyword,
        => true,
        else => is_segment(kind),
    };

    if (is_name(kind)) assert(result);

    return result;
}

pub fn opens_an_item(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .const_keyword,
        .enum_keyword,
        .extern_keyword,
        .fn_keyword,
        .impl_keyword,
        .macro_keyword,
        .mod_keyword,
        .pub_keyword,
        .static_keyword,
        .struct_keyword,
        .trait_keyword,
        .type_keyword,
        .union_keyword,
        .unsafe_keyword,
        .use_keyword,
        => true,
        else => false,
    };
}

pub fn outer_documented(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, text, "////")) return false;
    if (std.mem.startsWith(u8, text, "///")) return true;
    if (std.mem.startsWith(u8, text, "/***")) return false;
    if (std.mem.eql(u8, text, "/**/")) return false;

    const result = std.mem.startsWith(u8, text, "/**");

    if (result) assert(text.len >= 3);

    return result;
}

fn precedes_a_constant(kind: Kind) bool {
    assert(kind.is_token());
    assert(!is_layout(kind));

    return switch (kind) {
        .async_keyword,
        .comma,
        .const_keyword,
        .equal,
        .less,
        .loop_keyword,
        .try_keyword,
        .unsafe_keyword,
        => true,
        else => false,
    };
}

fn qualifies_a_signature(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .async_keyword,
        .const_keyword,
        .extern_keyword,
        .gen_keyword,
        .unsafe_keyword,
        => true,
        else => false,
    };

    if (result) assert(is_reserved(kind));

    return result;
}

fn reserved_set() std.EnumSet(Kind) {
    var held: std.EnumSet(Kind) = .empty;

    @setEvalBranchQuota(kind_count * 64);

    for (std.enums.values(Kind)) |kind| {
        if (std.mem.endsWith(u8, @tagName(kind), "_keyword")) held.insert(kind);
    }

    held.remove(.union_keyword);
    held.insert(.self_lower);
    held.insert(.self_upper);
    held.insert(.underscore);

    assert(held.contains(.where_keyword));
    assert(!held.contains(.identifier));

    return held;
}

pub fn split_of(kind: Kind) ?KindPair {
    assert(kind.is_token());

    const pair: KindPair = switch (kind) {
        .greater_equal => .{ .kind = .greater, .next = .equal },
        .greater_greater_equal => .{ .kind = .greater, .next = .greater_equal },
        .less_equal => .{ .kind = .less, .next = .equal },
        .less_less_equal => .{ .kind = .less, .next = .less_equal },
        .or_equal => .{ .kind = .@"or", .next = .equal },
        .or_or => .{ .kind = .@"or", .next = .@"or" },
        .plus_equal => .{ .kind = .plus, .next = .equal },
        else => return null,
    };

    assert(pair.kind != kind);
    assert(pair.next != kind);

    return pair;
}

pub fn trivia_invalid(text: []const u8, unattached: bool) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (inner_documented(text)) return true;
    if (!unattached) return false;

    const result = outer_documented(text);

    if (result) assert(text.len >= 3);

    return result;
}

pub fn unattached_after_doc(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .brace_close,
        .bracket_close,
        .comma,
        .greater,
        .paren_close,
        .semicolon,
        => true,
        else => false,
    };

    if (kind == .semicolon) assert(result);

    return result;
}
