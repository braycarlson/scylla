const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Input = @import("../zig.zig").Input;
const Kind = @import("../zig.zig").Kind;

pub const Codes = struct {
    input: *const Input,
    items: ArrayType(Code),
    ranks: ArrayType(u32),

    pub fn init(gpa: std.mem.Allocator, token_count_max: u32) std.mem.Allocator.Error!Codes {
        assert(token_count_max > 0);
        assert(token_count_max < std.math.maxInt(u32));

        var items = try ArrayType(Code).init(gpa, token_count_max + 1);
        errdefer items.deinit(gpa);

        const ranks = try ArrayType(u32).init(gpa, token_count_max + 1);

        assert(items.capacity() == ranks.capacity());

        return .{ .input = undefined, .items = items, .ranks = ranks };
    }

    pub fn deinit(codes: *Codes, gpa: std.mem.Allocator) void {
        assert(codes.items.capacity() == codes.ranks.capacity());
        assert(codes.items.count() <= codes.ranks.capacity());

        codes.ranks.deinit(gpa);
        codes.items.deinit(gpa);
        codes.* = undefined;
    }

    pub fn build(codes: *Codes, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len < std.math.maxInt(u32));

        codes.input = input;
        codes.items.clear();
        codes.ranks.clear();

        const source = input.source;

        var held: Code = .{
            .comment_count = 0,
            .doc_count = 0,
            .end = 0,
            .kind = .error_token,
            .line = 0,
            .start = 0,
            .text_line_count = 0,
        };

        for (input.tokens, input.raw) |token, kind| {
            try codes.ranks.pushed(codes.items.count());

            if (kind == .comment) {
                held.comment_count += 1;
                continue;
            }

            const bytes = token.text(source);

            const trimmed = if (kind == .doc_comment)
                std.mem.trimEnd(u8, bytes, &std.ascii.whitespace)
            else
                bytes;

            held.line += lines_in(source[held.start..token.offset]);
            held.start = token.offset;
            held.end = token.offset + @as(u32, @intCast(trimmed.len));
            held.kind = kind;

            try codes.items.pushed(held);

            held.doc_count += @intFromBool(is_item_doc(kind, bytes));
            held.text_line_count += @intFromBool(kind == .text_line);
        }

        try codes.ranks.pushed(codes.items.count());

        held.line += lines_in(source[held.start..]);
        held.end = @intCast(source.len);
        held.kind = .error_token;
        held.start = held.end;

        try codes.items.pushed(held);
    }

    pub fn at(codes: *const Codes, index: u32) *const Code {
        assert(index < codes.items.count());

        return &codes.items.const_slice()[index];
    }

    pub fn first(codes: *const Codes, node: u32) u32 {
        assert(node < codes.input.tree.count());

        return codes.ranks.get(codes.input.tree.at(node).token_start);
    }

    pub fn has_anything(codes: *const Codes, gap: Gap) bool {
        assert(gap.from < gap.to);

        if (gap.from + 1 != gap.to) return true;
        return codes.has_comment(gap);
    }

    pub fn has_comment(codes: *const Codes, gap: Gap) bool {
        assert(gap.from <= gap.to);

        return codes.at(gap.from).comment_count != codes.at(gap.to).comment_count;
    }

    pub fn has_doc(codes: *const Codes, gap: Gap) bool {
        assert(gap.from <= gap.to);

        return codes.at(gap.from).doc_count != codes.at(gap.to).doc_count;
    }

    pub fn has_text_line(codes: *const Codes, gap: Gap) bool {
        assert(gap.from <= gap.to);

        return codes.at(gap.from).text_line_count != codes.at(gap.to).text_line_count;
    }

    pub fn has_trailing_comment(codes: *const Codes, index: u32) bool {
        assert(index + 1 < codes.items.count());

        const end = codes.at(index).end;
        const start_next = codes.at(index + 1).start;

        assert(end <= start_next);

        if (!codes.has_comment(.{ .from = index, .to = index + 1 })) return false;

        for (codes.input.source[end..start_next]) |byte| {
            if (byte == '\n') return false;
            if (byte == '/') return true;
        }

        return false;
    }

    pub fn is_container_doc(codes: *const Codes, index: u32) bool {
        assert(index < codes.items.count());

        const code = codes.at(index);

        assert(code.start <= code.end);

        if (code.kind != .doc_comment) return false;
        return !is_item_doc(code.kind, codes.text(index));
    }

    pub fn is_item_doc_at(codes: *const Codes, index: u32) bool {
        assert(index < codes.items.count());

        const code = codes.at(index);

        assert(code.start <= code.end);

        return is_item_doc(code.kind, codes.text(index));
    }

    pub fn kind_at(codes: *const Codes, index: u32) Kind {
        assert(index < codes.items.count());

        return codes.items.const_slice()[index].kind;
    }

    pub fn last(codes: *const Codes, node: u32) u32 {
        assert(node < codes.input.tree.count());

        const rank = codes.ranks.get(codes.input.tree.at(node).token_end);

        assert(rank > 0);
        assert(rank > codes.first(node));

        return rank - 1;
    }

    pub fn on_one_line(codes: *const Codes, gap: Gap) bool {
        assert(gap.from <= gap.to);

        return codes.at(gap.from).line == codes.at(gap.to).line;
    }

    pub fn text(codes: *const Codes, index: u32) []const u8 {
        assert(index < codes.items.count());

        const code = codes.at(index);

        assert(code.start <= code.end);

        return codes.input.source[code.start..code.end];
    }
};

pub const Code = struct {
    comment_count: u32,
    doc_count: u32,
    end: u32,
    kind: Kind,
    line: u32,
    start: u32,
    text_line_count: u32,
};

pub const Gap = struct {
    from: u32,
    to: u32,
};

fn is_item_doc(kind: Kind, bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    if (kind != .doc_comment) return false;
    return std.mem.startsWith(u8, bytes, "///");
}

fn lines_in(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    return @intCast(std.mem.countScalar(u8, bytes, '\n'));
}
