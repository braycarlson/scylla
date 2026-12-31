const std = @import("std");
const assert = std.debug.assert;
const Blocks = @import("blocks.zig").Blocks;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("token.zig").Token;
const Tree = @import("tree.zig").Tree;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const arguments_module = @import("arguments.zig");
const bits_module = @import("bits.zig");
const entities_module = @import("entities.zig");
const TagSpecification = Vocabulary.TagSpecification;

const DiagnosticLocation = struct {
    name: Span = .empty,
    span: Span,
};

const Checker = struct {
    construct_first: ?u32,
    cycle_names: [cycle_name_count_max][]const u8,
    cycle_name_count: u32,
    cycle_names_full: bool,
    cycle_seen: bool,
    extends_seen: bool,
    grammar: arguments_module.Grammar,
    map: *const Blocks,
    outcome: Structure,
    partial_names: [partial_name_count_max][]const u8,
    partial_name_count: u32,
    partial_names_full: bool,
    source: []const u8,
    text_cursor: u32,
    text_offset_last: u32,
    tokens: []const Token,
    tree: *Tree,
    vocabulary: *const Vocabulary,

    fn argument_first(
        checker: *const Checker,
        tag: Blocks.Tag,
        mode: bits_module.Bits.Mode,
    ) ?[]const u8 {
        assert(tag.span.length > 0);

        var arguments = tag.arguments(checker.tokens, checker.source, mode);
        const first = arguments.next() orelse return null;

        assert(first.length > 0);

        return first.text(checker.source);
    }

    fn blocks(checker: *Checker) void {
        checker.grammar.loaded = .empty;
        checker.text_reset();

        var tag_cursor: u32 = 0;

        for (checker.map.block_slice()) |*block| {
            const specification = checker.specification_of(block.open) orelse continue;

            checker.intermediates(block, specification, &tag_cursor);

            const close = block.close orelse continue;

            checker.keywords(block, specification, close);
        }
    }

    fn loads_advance_to(checker: *Checker, tag_cursor: *u32, offset: u32) void {
        const all = checker.map.tag_slice();

        assert(tag_cursor.* <= all.len);
        assert(offset <= checker.source.len);

        for (tag_cursor.*..all.len) |_| {
            const tag = all[tag_cursor.*];
            if (tag.span.offset >= offset) break;

            tag_cursor.* += 1;

            if (tag.commented(checker.tokens)) continue;
            if (checker.text_block_at(tag.span.offset) != null) continue;
            if (!std.mem.eql(u8, tag.name(checker.tokens, checker.source), "load")) continue;

            const contents = tag.contents(checker.tokens, checker.source);

            arguments_module.load_apply(&checker.grammar.loaded, contents);
        }
    }

    fn comment(checker: *Checker, index: u32) void {
        assert(index < checker.tokens.len);
        assert(checker.tokens[index].kind == .comment_open);

        const token = checker.tokens[index];
        const block = checker.text_block_at(token.offset) orelse return;

        for (checker.map.intermediates_of(block)) |held| {
            if (held.token_start == index) return;
        }

        checker.record(.tag_not_allowed, .{ .span = token.span() });
    }

    fn construct(checker: *Checker, range: bits_module.Range) void {
        assert(range.start < range.end);
        assert(range.end <= checker.tokens.len);

        const open = checker.tokens[range.start];
        const span: Span = .between(.{
            .start = open.offset,
            .stop = checker.tokens[range.end - 1].end(),
        });
        const contents = bits_module.contents_of(checker.tokens, checker.source, range);

        if (open.kind == .tag_open) {
            if (contents.length == 0) {
                checker.record(.empty_template_tag, .{ .span = span });

                return;
            }

            if (checker.text_block_at(open.offset) != null) return;

            if (template_tag_name(checker.tokens, checker.source, range)) |name| {
                if (std.mem.eql(u8, name, "load")) {
                    const loaded = contents.text(checker.source);

                    arguments_module.load_apply(&checker.grammar.loaded, loaded);
                }
            }

            return;
        }

        if (checker.text_block_at(open.offset) != null) return;
        if (contents.length == 0) {
            return checker.record(.empty_template_variable, .{ .span = span });
        }

        const text = contents.text(checker.source);

        if (!arguments_module.expression_valid_with(text, &checker.grammar)) {
            checker.record(.invalid_template_variable, .{ .name = contents, .span = span });
        }
    }

    fn constructs(checker: *Checker) void {
        const tokens = checker.tokens;
        var index: u32 = 0;

        checker.text_reset();

        for (0..tokens.len + 1) |_| {
            if (index >= tokens.len) break;

            const token = tokens[index];

            if (token.kind == .comment_open) checker.comment(index);

            const opens = token.kind == .tag_open or token.kind == .variable_open;

            if (!opens) {
                index += 1;

                continue;
            }

            const close: Kind = if (token.kind == .tag_open) .tag_close else .variable_close;
            const end = construct_end(tokens, index, close);

            checker.construct(.{ .start = index, .end = end });
            index = end;
        }

        assert(index >= tokens.len);
    }

    fn cycle(checker: *Checker, tag: Blocks.Tag, specification: *const TagSpecification) void {
        assert(tag.span.length > 0);

        const shape = specification.arguments;
        const cycled = shape == .cycle or shape == .cycle_reset;

        if (!cycled) return;

        var split: arguments_module.Split = undefined;
        const contents = tag.contents(checker.tokens, checker.source);

        if (split.fill(contents, .smart) != .ok) return;

        const held = split.slice()[1..];

        if (held.len == 1) {
            if (!checker.cycle_known(held[0])) checker.record_tag(.invalid_tag_arguments, tag);

            return;
        }

        if (shape == .cycle_reset) {
            if (held.len > 0) return;
            if (checker.cycle_seen) return;

            return checker.record_tag(.invalid_tag_arguments, tag);
        }

        if (held.len == 0) return;

        checker.cycle_seen = true;

        const name = arguments_module.cycle_name(held) orelse return;

        checker.cycle_add(name);
    }

    fn cycle_add(checker: *Checker, name: []const u8) void {
        assert(name.len > 0);
        assert(checker.cycle_name_count <= cycle_name_count_max);

        if (checker.cycle_known(name)) return;

        if (checker.cycle_name_count == cycle_name_count_max) {
            checker.cycle_names_full = true;

            return;
        }

        checker.cycle_names[checker.cycle_name_count] = name;
        checker.cycle_name_count += 1;
    }

    fn cycle_known(checker: *const Checker, name: []const u8) bool {
        assert(name.len > 0);

        if (checker.cycle_names_full) return true;
        return listed(checker.cycle_names[0..checker.cycle_name_count], name);
    }

    fn extends(checker: *Checker, tag: Blocks.Tag) void {
        assert(tag.span.length > 0);

        const name = tag.name(checker.tokens, checker.source);
        if (!listed(checker.vocabulary.extends_tags, name)) return;

        if (checker.extends_seen) {
            checker.record_tag(.repeated_extends, tag);
        } else if (checker.construct_first == tag.token_start) {
            assert(!checker.extends_seen);
        } else {
            checker.record_tag(.misplaced_extends, tag);
        }

        checker.extends_seen = true;
    }

    fn intermediates(
        checker: *Checker,
        block: *const Blocks.Block,
        specification: *const TagSpecification,
        tag_cursor: *u32,
    ) void {
        for (checker.map.intermediates_of(block)) |held| {
            const name = held.name(checker.tokens, checker.source);
            const index = specification.intermediate_of(name) orelse continue;
            const shape = specification.intermediates[index].arguments;
            const shapeless = shape == .any or shape == .none;

            if (shapeless) continue;

            checker.loads_advance_to(tag_cursor, held.span.offset);

            const contents = held.contents(checker.tokens, checker.source);

            if (!arguments_module.tag_valid_with(shape, contents, &checker.grammar)) {
                checker.record_tag(.invalid_tag_arguments, held);
            }
        }
    }

    fn keywords(
        checker: *Checker,
        block: *const Blocks.Block,
        specification: *const TagSpecification,
        close: Blocks.Tag,
    ) void {
        assert(close.span.offset >= block.open.span.end());

        const contents = block.open.contents(checker.tokens, checker.source);

        for (specification.intermediates) |intermediate| {
            const keyword = intermediate.keyword orelse continue;
            const shape = specification.arguments;
            if (!arguments_module.keyword_present(
                shape,
                &.{
                    .contents = contents,
                    .grammar = checker.grammar,
                    .keyword = keyword,
                },
            )) {
                continue;
            }

            const found = for (checker.map.intermediates_of(block)) |held| {
                const name = held.name(checker.tokens, checker.source);

                if (std.mem.eql(u8, name, intermediate.name)) break true;
            } else false;

            if (!found) checker.record_tag(.missing_intermediate, close);
        }
    }

    fn record(checker: *Checker, kind: Diagnostic.Kind, location: DiagnosticLocation) void {
        assert(location.span.end() <= checker.source.len);
        assert(location.name.end() <= checker.source.len);

        const held: Diagnostic = .{
            .kind = kind,
            .name = location.name,
            .span = location.span,
        };

        checker.tree.push_diagnostic(held) catch |err| switch (err) {
            error.Truncated => {
                if (checker.outcome == .complete) checker.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    fn record_tag(checker: *Checker, kind: Diagnostic.Kind, tag: Blocks.Tag) void {
        assert(tag.name_token < checker.tokens.len);

        checker.record(kind, .{
            .name = checker.tokens[tag.name_token].span(),
            .span = tag.span,
        });
    }

    fn specification_of(checker: *const Checker, tag: Blocks.Tag) ?*const TagSpecification {
        assert(tag.name_token < checker.tokens.len);

        const name = tag.name(checker.tokens, checker.source);

        return checker.vocabulary.specification_of(name);
    }

    fn partials_collect(checker: *Checker) void {
        assert(checker.partial_name_count == 0);
        assert(!checker.partial_names_full);

        checker.text_reset();

        for (checker.map.tag_slice()) |tag| {
            if (tag.commented(checker.tokens)) continue;
            if (checker.text_block_at(tag.span.offset) != null) continue;
            if (!std.mem.eql(u8, tag.name(checker.tokens, checker.source), "partialdef")) continue;

            const name = checker.argument_first(tag, .smart) orelse continue;

            checker.partial_add(name);
        }
    }

    fn partial_add(checker: *Checker, name: []const u8) void {
        assert(name.len > 0);
        assert(checker.partial_name_count <= partial_name_count_max);

        if (checker.partial_known(name)) return;

        if (checker.partial_name_count == partial_name_count_max) {
            checker.partial_names_full = true;

            return;
        }

        checker.partial_names[checker.partial_name_count] = name;
        checker.partial_name_count += 1;
    }

    fn partial_known(checker: *const Checker, name: []const u8) bool {
        assert(name.len > 0);
        assert(checker.partial_name_count <= partial_name_count_max);

        if (checker.partial_names_full) return true;
        return listed(checker.partial_names[0..checker.partial_name_count], name);
    }

    fn partial_check(checker: *Checker, tag: Blocks.Tag, name: []const u8) void {
        assert(tag.span.length > 0);
        assert(name.len > 0);

        if (!std.mem.eql(u8, name, "partial")) return;

        const target = checker.argument_first(tag, .smart) orelse return;

        if (!checker.partial_known(target)) checker.record_tag(.invalid_tag_arguments, tag);
    }

    fn tags(checker: *Checker) void {
        const all = checker.map.tag_slice();

        checker.partials_collect();
        checker.grammar.loaded = .empty;
        checker.text_reset();

        for (all, 0..) |tag, index| {
            if (tag.commented(checker.tokens)) continue;

            if (checker.text_block_at(tag.span.offset)) |block| {
                checker.text_member(block, tag);

                continue;
            }

            const name = tag.name(checker.tokens, checker.source);
            const contents = tag.contents(checker.tokens, checker.source);

            if (checker.specification_of(tag)) |specification| {
                const valid = arguments_module.tag_valid_with(
                    specification.arguments,
                    contents,
                    &checker.grammar,
                );

                if (valid) {
                    checker.partial_check(tag, name);
                } else {
                    checker.record_tag(.invalid_tag_arguments, tag);
                }

                if (specification.arguments == .load) {
                    arguments_module.load_apply(&checker.grammar.loaded, contents);
                }

                checker.extends(tag);
                checker.cycle(tag, specification);

                if (specification.unique) checker.unique(tag, specification, @intCast(index));

                continue;
            }

            if (arguments_module.contrib_tag_arguments(name, checker.grammar.loaded)) |arguments| {
                if (!arguments_module.tag_valid_with(arguments, contents, &checker.grammar)) {
                    checker.record_tag(.invalid_tag_arguments, tag);
                }
            }
        }
    }

    fn text_block_at(checker: *Checker, offset: u32) ?*const Blocks.Block {
        assert(offset < checker.source.len);
        assert(offset >= checker.text_offset_last);

        const all = checker.map.block_slice();

        checker.text_offset_last = offset;

        for (0..all.len + 1) |_| {
            if (checker.text_cursor >= all.len) break;

            const block = &all[checker.text_cursor];

            if (checker.text_body_of(block)) |body| {
                if (body.end() > offset) {
                    if (body.offset <= offset) return block;
                    return null;
                }
            }

            checker.text_cursor += 1;
        }

        return null;
    }

    fn text_body_of(checker: *const Checker, block: *const Blocks.Block) ?Span {
        const close = block.close orelse return null;
        const specification = checker.specification_of(block.open) orelse return null;
        if (specification.body != .text) return null;

        assert(block.open.span.end() <= close.span.offset);

        return .between(.{ .start = block.open.span.end(), .stop = close.span.offset });
    }

    fn text_member(checker: *Checker, block: *const Blocks.Block, tag: Blocks.Tag) void {
        assert(block.open.span.end() <= tag.span.offset);

        const specification = checker.specification_of(block.open) orelse unreachable;
        const name = tag.name(checker.tokens, checker.source);

        assert(specification.body == .text);

        if (specification.intermediate_of(name) == null) checker.record_tag(.tag_not_allowed, tag);
    }

    fn text_reset(checker: *Checker) void {
        checker.text_cursor = 0;
        checker.text_offset_last = 0;
    }

    fn unmatched(checker: *Checker) void {
        assert(checker.map.unmatched_opener_slice().len <= checker.map.tag_slice().len);
        assert(checker.map.unmatched_closer_slice().len <= checker.map.tag_slice().len);
        assert(checker.map.unmatched_intermediate_slice().len <= checker.map.tag_slice().len);

        if (checker.map.is_partial) return;

        for (checker.map.unmatched_opener_slice()) |tag| {
            checker.record_tag(.unmatched_opener, tag);
        }

        for (checker.map.unmatched_closer_slice()) |tag| {
            checker.record_tag(.unmatched_closer, tag);
        }

        for (checker.map.unmatched_intermediate_slice()) |tag| {
            checker.record_tag(.unmatched_intermediate, tag);
        }
    }

    fn unique(
        checker: *Checker,
        tag: Blocks.Tag,
        specification: *const TagSpecification,
        index: u32,
    ) void {
        const all = checker.map.tag_slice();

        assert(index < all.len);
        assert(specification.unique);
        assert(tag.span.length > 0);

        const mode = arguments_module.mode_of(specification.arguments);
        const named = checker.argument_first(tag, mode) orelse return;
        const name = tag.name(checker.tokens, checker.source);

        for (all[0..index]) |earlier| {
            if (!std.mem.eql(u8, earlier.name(checker.tokens, checker.source), name)) continue;

            const held = checker.argument_first(earlier, mode) orelse continue;

            if (std.mem.eql(u8, held, named)) return checker.record_tag(.repeated_block_name, tag);
        }
    }

    fn in_rendered_region(checker: *const Checker, offset: u32) bool {
        assert(offset <= checker.source.len);
        assert(checker.map.block_slice().len <= checker.tokens.len);

        if (!checker.map.is_extending) return true;

        for (checker.map.block_slice()) |*block| {
            if (!block.isolated) continue;

            const close = block.close orelse continue;

            if (offset < block.open.span.end()) continue;
            if (offset < close.span.offset) return true;
        }

        return false;
    }

    fn html_codepoints(checker: *Checker) void {
        assert(checker.tokens.len <= std.math.maxInt(u32));
        assert(checker.source.len <= std.math.maxInt(u32));

        const tokens = checker.tokens;
        var index: u32 = 0;

        for (0..tokens.len + 1) |_| {
            if (index >= tokens.len) break;

            const token = tokens[index];

            if (token.kind == .tag_open) {
                index = construct_end(tokens, index, .tag_close);

                continue;
            }

            if (token.kind == .variable_open) {
                index = construct_end(tokens, index, .variable_close);

                continue;
            }

            if (token.kind == .comment_open) {
                index = construct_end_any(tokens, index, .comment_close);

                continue;
            }

            if (token.kind == .comment_text) {
                index += 1;

                continue;
            }

            if (checker.in_rendered_region(token.offset)) {
                checker.scan_codepoints(token.span());
            }

            index += 1;
        }
    }

    fn scan_codepoints(checker: *Checker, span: Span) void {
        assert(span.end() <= checker.source.len);
        assert(checker.source.len <= std.math.maxInt(u32));

        const bytes = span.text(checker.source);
        var position: usize = 0;

        for (0..bytes.len + 1) |_| {
            if (position >= bytes.len) break;

            const byte = bytes[position];

            if (byte < 0x80) {
                if (is_forbidden_ascii(byte)) {
                    const offset = span.offset + @as(u32, @intCast(position));

                    checker.record(.invalid_input_character, .{
                        .span = .{
                            .length = 1,
                            .offset = offset,
                        },
                    });
                }

                position += 1;

                continue;
            }

            const sequence_length = std.unicode.utf8ByteSequenceLength(byte) catch {
                position += 1;

                continue;
            };

            if (position + sequence_length > bytes.len) {
                position += 1;

                continue;
            }

            const code_point = std.unicode.utf8Decode(
                bytes[position..][0..sequence_length],
            ) catch {
                position += 1;

                continue;
            };

            if (is_forbidden_unicode(code_point)) {
                const offset = span.offset + @as(u32, @intCast(position));

                checker.record(.invalid_input_character, .{
                    .span = .{
                        .length = sequence_length,
                        .offset = offset,
                    },
                });
            }

            position += sequence_length;
        }
    }
};

const cycle_name_count_max: u32 = 1 << 6;
const partial_name_count_max: u32 = 1 << 7;

fn construct_end_any(tokens: []const Token, start: u32, close: Kind) u32 {
    assert(start < tokens.len);
    assert(close.is_token());

    for (start + 1..tokens.len) |position| {
        if (tokens[position].kind == close) {
            assert(position > start);

            return @intCast(position + 1);
        }
    }

    const end: u32 = @intCast(tokens.len);

    assert(end > start);

    return end;
}

fn is_forbidden_ascii(byte: u8) bool {
    assert(byte < 0x80);

    if (byte == 0x7F) return true;
    if (byte >= 0x20) return false;

    const allowed = byte == 0x09 or byte == 0x0A or byte == 0x0C or byte == 0x0D;

    return !allowed;
}

fn is_forbidden_unicode(code_point: u21) bool {
    assert(code_point >= 0x80);
    assert(code_point <= 0x10FFFF);

    if (code_point <= 0x9F) return true;

    const nonchar_block = code_point >= 0xFDD0 and code_point <= 0xFDEF;

    if (nonchar_block) return true;
    return (code_point & 0xFFFE) == 0xFFFE;
}

fn template_tag_name(
    tokens: []const Token,
    source: []const u8,
    range: bits_module.Range,
) ?[]const u8 {
    assert(range.start < range.end);
    assert(range.end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    for (tokens[range.start..range.end]) |token| {
        if (token.kind == .tag_name) return token.text(source);
    }

    return null;
}

fn construct_end(tokens: []const Token, start: u32, close: Kind) u32 {
    assert(start < tokens.len);
    assert(close == .tag_close or close == .variable_close);

    for (start + 1..tokens.len) |position| {
        if (tokens[position].kind == close) {
            assert(position > start);

            return @intCast(position + 1);
        }
    }

    const end: u32 = @intCast(tokens.len);

    assert(end > start);

    return end;
}

fn construct_first(tokens: []const Token) ?u32 {
    assert(tokens.len <= std.math.maxInt(u32));

    for (tokens, 0..) |token, index| {
        const opens = token.kind == .tag_open or token.kind == .variable_open;

        if (opens) {
            assert(index < tokens.len);

            return @intCast(index);
        }
    }

    return null;
}

fn listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(word.len > 0);

    for (words) |held| {
        if (std.mem.eql(u8, held, word)) return true;
    }

    return false;
}

pub fn run(
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
    map: *const Blocks,
    vocabulary: *const Vocabulary,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    var checker: Checker = .{
        .construct_first = construct_first(tokens),
        .cycle_names = undefined,
        .cycle_name_count = 0,
        .cycle_names_full = false,
        .cycle_seen = false,
        .extends_seen = false,
        .grammar = .{ .python_version = vocabulary.python_version },
        .map = map,
        .outcome = .complete,
        .partial_names = undefined,
        .partial_name_count = 0,
        .partial_names_full = false,
        .source = source,
        .text_cursor = 0,
        .text_offset_last = 0,
        .tokens = tokens,
        .tree = tree,
        .vocabulary = vocabulary,
    };

    if (vocabulary.dialect == .django) {
        checker.constructs();
        checker.tags();
        checker.blocks();
        checker.unmatched();
    }

    checker.html_codepoints();

    assert(checker.cycle_name_count <= cycle_name_count_max);

    return checker.outcome;
}

test "HTML5 named entity lookup matches exact and legacy prefixes" {
    try std.testing.expect(entities_module.is_named_semicolon("amp"));
    try std.testing.expect(entities_module.is_named_semicolon("copy"));
    try std.testing.expect(entities_module.is_named_semicolon("mdash"));
    try std.testing.expect(entities_module.is_named_semicolon("NotEqual"));
    try std.testing.expect(entities_module.is_named_semicolon("CounterClockwiseContourIntegral"));
    try std.testing.expect(!entities_module.is_named_semicolon("Copy"));
    try std.testing.expect(!entities_module.is_named_semicolon("foobar"));
    try std.testing.expect(!entities_module.is_named_semicolon("notarealentity"));
    try std.testing.expect(!entities_module.is_named_semicolon(""));
    try std.testing.expectEqual(@as(u32, 4), entities_module.legacy_prefix_length("copy 2024"));
    try std.testing.expectEqual(
        @as(u32, 3),
        entities_module.legacy_prefix_length("notarealentity;"),
    );
    try std.testing.expectEqual(@as(u32, 5), entities_module.legacy_prefix_length("AElig;"));
    try std.testing.expectEqual(@as(u32, 6), entities_module.legacy_prefix_length("Aacute "));
    try std.testing.expectEqual(@as(u32, 0), entities_module.legacy_prefix_length("foobar;"));
    try std.testing.expectEqual(@as(u32, 0), entities_module.legacy_prefix_length("Copy;"));
}
