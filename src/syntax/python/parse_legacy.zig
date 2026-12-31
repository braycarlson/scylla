const std = @import("std");
const assert = std.debug.assert;
const GroupContext = parse_hint.GroupContext;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const expression = @import("expression.zig");
const is_opener = parse_hint.is_opener;
const parse_hint = @import("parse_hint.zig");

pub fn expression_hint(parser: *Parser, context: GroupContext, kind: Kind, bracketed: bool) bool {
    assert(kind.is_token());
    assert(context.group < parser.frame_count);

    const frame = parser.frames[context.group];
    const frames = parser.frames[0..parser.frame_count];

    if (parse_hint.can_legacy_expression(frames, context.group, false)) {
        if (parser.value_count > frame.element_values) {
            const checkpoint = parser.values[parser.value_count - 1];

            if (parse_hint.single_name_token(parser.events, parser.raw, checkpoint)) |position| {
                if (bracketed) return name_hint(parser, position, kind);
                return chain_hint(parser, position, kind);
            }
        }
    }

    if (bracketed) return false;
    if (!parse_hint.can_legacy_expression(frames, context.group, true)) return false;

    parser.reduce_for(expression.power_conditional_left + 1);

    if (parser.value_count <= frame.element_values) return false;

    const checkpoint = parser.values[parser.value_count - 1];
    const first = parser.checkpoint_token_first(checkpoint) orelse return false;

    if (!parse_hint.legacy_sign_expression_valid(
        parser.source,
        parser.tokens,
        parser.raw,
        first,
    )) return false;

    const span = parser.checkpoint_span(checkpoint) orelse return false;

    parser.rule_error_count += 1;
    parser.record_literal_span(kind, span);

    return true;
}

fn chain_hint(parser: *Parser, name_position: u32, kind: Kind) bool {
    assert(name_position < parser.count());
    assert(kind.is_token());

    const hit = parse_hint.legacy_chain_scan(
        parser.source,
        parser.tokens,
        parser.raw,
        name_position,
        kind,
    ) orelse return false;
    const legacy_call = hit.kind != .if_keyword and !is_opener(hit.kind);

    if (legacy_call) {
        if (parse_hint.legacy_chain_blocked(
            parser.source,
            parser.tokens,
            parser.raw,
            .{ .tail_end = parser.line_end(), .tail_start = parser.significant(parser.position) },
            parser.version,
        )) return false;
    }

    parser.emit_to_offset(hit.emit_end);
    parser.rule_error_count += 1;
    parser.record_literal_span(hit.kind, hit.span);

    return true;
}

fn name_hint(parser: *Parser, name_position: u32, kind: Kind) bool {
    assert(name_position < parser.count());
    assert(kind.is_token());

    if (!parse_hint.is_legacy_name(
        parser.source,
        parser.tokens,
        parser.raw,
        name_position,
    )) return false;

    const start = parser.significant(parser.position);
    const end = parse_hint.scan_star_expressions_end(parser.tokens, parser.raw, start);

    parser.rule_error_count += 1;

    parser.record_between(kind, .{ .start = parser.tokens[name_position].offset, .stop = end });

    return true;
}
