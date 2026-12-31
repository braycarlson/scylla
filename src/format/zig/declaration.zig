const std = @import("std");
const assert = std.debug.assert;
const Gap = @import("codes.zig").Gap;
const Kind = @import("../zig.zig").Kind;
const Quote = @import("identifier.zig").Quote;
const Renderer = @import("render.zig").Renderer;
const Space = @import("render.zig").Space;
const Step = @import("render.zig").Step;
const child_count_max = @import("render.zig").child_count_max;

pub const Container = enum(u8) {
    @"enum",
    other,
    tuple,
};

const Field = struct {
    alignment: ?u32,
    comptime_token: ?u32,
    name: ?u32,
    type_of: ?u32,
    value: ?u32,
};

const Header = struct {
    argument: ?u32,
    brace: u32,
    keyword: u32,
    member: ?u32,
};

const Proto = struct {
    alignment: ?u32,
    bang: ?u32,
    calling: ?u32,
    fn_token: u32,
    paren_close: u32,
    paren_open: u32,
    result: u32,
    section: ?u32,
    space: ?u32,
};

const Variable = struct {
    alignment: ?u32,
    mutability: u32,
    section: ?u32,
    space: ?u32,
    type_of: ?u32,
    value: ?u32,
};

pub fn container_of(
    renderer: *const Renderer,
    options: struct { container: u32, member: u32 },
) Container {
    assert(options.container < options.member);
    assert(options.member < renderer.codes.input.tree.count());

    if (options.container != 0) {
        const keyword = container_keyword(renderer, options.container);
        if (keyword == .enum_keyword) return .@"enum";
        if (keyword != .struct_keyword) return .other;
    }

    var held: ?u32 = options.member;

    for (0..child_count_max) |_| {
        const node = held orelse return .tuple;

        if (renderer.kind(node) == .container_field) {
            if (!is_tuple_like(renderer, node)) return .other;
        }

        held = renderer.sibling(node);
    }

    return .tuple;
}

fn container_keyword(renderer: *const Renderer, container: u32) Kind {
    assert(container > 0);

    const codes = &renderer.codes;
    const start = codes.first(container);

    assert(start < codes.items.count());

    return switch (codes.kind_at(start)) {
        .extern_keyword, .packed_keyword => codes.kind_at(start + 1),
        else => codes.kind_at(start),
    };
}

fn is_tuple_like(renderer: *const Renderer, field: u32) bool {
    assert(renderer.kind(field) == .container_field);

    const codes = &renderer.codes;
    var main = codes.first(field);

    assert(main < codes.items.count());

    if (codes.kind_at(main) == .comptime_keyword) main += 1;
    if (codes.kind_at(main) != .identifier) return true;
    return codes.kind_at(main + 1) != .colon;
}

pub fn container_docs_render(renderer: *Renderer, start: u32) error{Overflow}!void {
    const codes = &renderer.codes;

    assert(codes.is_container_doc(start));

    var index = start;

    for (start..codes.items.count()) |_| {
        if (!codes.is_container_doc(index)) break;

        try renderer.token(index, .newline);

        index += 1;
    }

    assert(index > start);

    if (!codes.is_item_doc_at(index)) try renderer.newline_extra(index);
}

pub fn container_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(node > 0);
    assert(renderer.kind(node) == .container_decl or renderer.kind(node) == .tagged_union);

    const codes = &renderer.codes;
    const header = header_of(renderer, node);

    if (codes.first(node) < header.keyword) try renderer.token(codes.first(node), .space);

    const argument = header.argument orelse {
        const last = header.brace - 1;

        for (header.keyword..last) |index| try renderer.token(@intCast(index), .none);

        try renderer.token(last, .space);
        return renderer.then(&.{.{ .kind = .container_body, .node = node, .space = space }});
    };

    for (header.keyword..codes.first(argument)) |index| {
        try renderer.token(@intCast(index), .none);
    }

    const close = codes.last(argument) + 1;
    const nested = close + 1 < header.brace;

    if (nested) {
        return renderer.then(&.{
            .{ .kind = .expression, .node = argument },
            .{ .at = close, .kind = .token },
            .{ .at = close + 1, .kind = .token, .space = .space },
            .{ .kind = .container_body, .node = node, .space = space },
        });
    }

    return renderer.then(&.{
        .{ .kind = .expression, .node = argument },
        .{ .at = close, .kind = .token, .space = .space },
        .{ .kind = .container_body, .node = node, .space = space },
    });
}

fn header_of(renderer: *const Renderer, node: u32) Header {
    assert(node > 0);

    const codes = &renderer.codes;
    var keyword = codes.first(node);

    assert(codes.last(node) > keyword);

    switch (codes.kind_at(keyword)) {
        .extern_keyword, .packed_keyword => keyword += 1,
        else => {},
    }

    const child = renderer.child_first(node);
    const opens = codes.kind_at(keyword + 1) == .paren_open;

    if (!opens) {
        return .{ .argument = null, .brace = keyword + 1, .keyword = keyword, .member = child };
    }

    const tagged = renderer.kind(node) == .tagged_union;
    const bare = tagged and codes.kind_at(keyword + 3) == .paren_close;

    if (bare) {
        return .{ .argument = null, .brace = keyword + 4, .keyword = keyword, .member = child };
    }

    const argument = child.?;
    const close = codes.last(argument) + 1;

    return .{
        .argument = argument,
        .brace = if (tagged) close + 2 else close + 1,
        .keyword = keyword,
        .member = renderer.sibling(argument),
    };
}

pub fn container_body_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const stream = &renderer.stream;
    const header = header_of(renderer, step.node);
    const open = header.brace;
    const close = codes.last(step.node);

    assert(codes.kind_at(open) == .brace_open);
    assert(codes.kind_at(close) == .brace_close);

    const member = header.member orelse {
        const documented = codes.is_container_doc(open + 1);

        try stream.indent(.normal);
        try renderer.token(open, if (documented) .newline else .none);

        if (documented) try container_docs_render(renderer, open + 1);

        stream.dedent();
        return renderer.token(close, step.space);
    };

    const container = container_of(renderer, .{ .container = step.node, .member = member });
    const trailing = codes.kind_at(close - 1) == .comma;
    const joined = !trailing and is_one_line(renderer, .{ .from = open, .to = close }, member);

    if (joined) {
        try renderer.token(open, .space);

        return renderer.then(&.{
            .{ .at = @backingInt(container), .kind = .members, .node = member, .space = .space },
            .{ .at = close, .kind = .token, .space = step.space },
        });
    }

    try stream.indent(.normal);
    try renderer.token(open, .newline);

    if (codes.is_container_doc(open + 1)) try container_docs_render(renderer, open + 1);

    try renderer.then(&.{
        .{ .at = @backingInt(container), .kind = .members, .node = member, .space = .comma },
        .{ .at = close, .kind = .close, .space = step.space },
    });
}

fn is_one_line(renderer: *const Renderer, gap: Gap, member: u32) bool {
    const codes = &renderer.codes;

    assert(gap.from < gap.to);
    assert(member > 0);

    if (codes.has_comment(gap)) return false;
    if (codes.has_text_line(gap)) return false;
    if (codes.has_doc(gap)) return false;
    if (codes.is_container_doc(gap.from + 1)) return false;

    var held: ?u32 = member;

    for (0..child_count_max) |_| {
        const node = held orelse return true;
        if (renderer.kind(node) != .container_field) return false;

        held = renderer.sibling(node);
    }

    return true;
}

pub fn members_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(step.node > 0);
    assert(step.space == .comma or step.space == .newline or step.space == .space);

    const tree = renderer.codes.input.tree;
    const node = step.node;
    const parent = tree.parent_of(node).?;
    const outer = if (parent == 0) renderer.child_first(0) else header_of(renderer, parent).member;
    const leads = node == outer.?;

    if (!leads) {
        const spread = step.space != .space;
        if (spread) try renderer.newline_extra(renderer.codes.first(node));
    }

    if (renderer.sibling(node)) |next| {
        try renderer.then(&.{
            .{ .at = step.at, .kind = .members, .node = next, .space = step.space },
        });
    }

    if (step.space != .comma) {
        return renderer.then(&.{
            .{ .at = step.at, .kind = .member, .node = node, .space = step.space },
        });
    }

    if (renderer.kind(node) != .container_field) {
        return renderer.then(&.{
            .{ .at = step.at, .kind = .member, .node = node, .space = .newline },
        });
    }

    try renderer.stream.space_push(.comma);
    try renderer.then(&.{
        .{ .at = step.at, .kind = .member, .node = node, .space = .comma },
        .{ .kind = .space_pop },
    });
}

pub fn member_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const node = step.node;

    assert(node > 0);
    assert(step.space == .comma or step.space == .newline or step.space == .space);

    try docs_render(renderer, codes.first(node));

    switch (renderer.kind(node)) {
        .fn_decl => {
            const proto = renderer.child_first(node).?;
            const body = renderer.sibling(proto).?;

            try prefix_render(renderer, proto);

            try renderer.then(&.{
                .{ .kind = .expression, .node = proto, .space = .space },
                .{ .kind = .expression, .node = body, .space = step.space },
            });
        },
        .fn_proto => {
            try prefix_render(renderer, node);

            try renderer.then(&.{
                .{ .kind = .expression, .node = node },
                .{ .at = codes.last(node) + 1, .kind = .token, .space = step.space },
            });
        },
        .var_decl => {
            try renderer.stream.space_push(.semicolon);
            try renderer.then(&.{.{ .kind = .space_pop }});
            try variable_render(renderer, node, .semicolon);
        },
        .test_decl => {
            const start = codes.first(node);

            try renderer.token(start, .space);

            switch (codes.kind_at(start + 1)) {
                .text => try renderer.token(start + 1, .space),
                .identifier => try renderer.name(start + 1, .space, .preserve_when_shadowing),
                else => assert(codes.kind_at(start + 1) == .brace_open),
            }

            const body = renderer.child_first(node).?;

            try renderer.then(&.{.{ .kind = .expression, .node = body, .space = step.space }});
        },
        .container_field => try field_render(renderer, step),
        .@"comptime" => {
            try renderer.then(&.{.{ .kind = .expression, .node = node, .space = step.space }});
        },
        else => unreachable,
    }
}

fn docs_render(renderer: *Renderer, end: u32) error{Overflow}!void {
    const codes = &renderer.codes;

    assert(end < codes.items.count());

    var start = end;

    for (0..end) |_| {
        if (!codes.is_item_doc_at(start - 1)) break;

        start -= 1;
    }

    assert(start <= end);

    if (start == end) return;

    if (start > 0) {
        if (codes.kind_at(start - 1) != .brace_open) try renderer.newline_extra(start);
    }

    for (start..end) |index| try renderer.token(@intCast(index), .newline);
}

fn prefix_render(renderer: *Renderer, proto: u32) error{Overflow}!void {
    assert(renderer.kind(proto) == .fn_proto);

    const codes = &renderer.codes;
    const start = codes.first(proto);
    const fn_token = fn_token_of(renderer, proto);

    assert(start <= fn_token);

    for (start..fn_token) |index| try renderer.token(@intCast(index), .space);

    if (promotes_inline(renderer, proto) == .inserted) try renderer.stream.write("inline ");
}

fn fn_token_of(renderer: *const Renderer, proto: u32) u32 {
    assert(renderer.kind(proto) == .fn_proto);

    const codes = &renderer.codes;
    const start = codes.first(proto);
    const last = codes.last(proto);

    assert(start < last);

    for (start..last) |index| {
        if (codes.kind_at(@intCast(index)) == .fn_keyword) return @intCast(index);
    }

    unreachable;
}

fn promotes_inline(renderer: *const Renderer, proto: u32) enum { inserted, kept, removed } {
    assert(renderer.kind(proto) == .fn_proto);

    const codes = &renderer.codes;
    const held = proto_of(renderer, proto);
    const calling = held.calling orelse return .kept;
    const named = codes.kind_at(held.fn_token + 1) == .identifier;

    assert(calling > proto);

    if (!named) return .kept;

    switch (renderer.kind(calling)) {
        .enum_literal, .identifier_node => {},
        else => return .kept,
    }

    if (!std.mem.eql(u8, codes.text(codes.last(calling)), "@\"inline\"")) return .kept;

    const parent = renderer.codes.input.tree.parent_of(proto).?;
    const declared = renderer.kind(parent) == .fn_decl;
    const literal = renderer.kind(calling) == .enum_literal;
    const inserts = declared and literal;
    if (!inserts) return .removed;

    var exclusive = false;

    for (codes.first(proto)..held.fn_token) |index| {
        switch (codes.kind_at(@intCast(index))) {
            .inline_keyword => return .removed,
            .export_keyword, .extern_keyword, .noinline_keyword => exclusive = true,
            else => {},
        }
    }

    return if (exclusive) .kept else .inserted;
}

fn proto_of(renderer: *const Renderer, node: u32) Proto {
    assert(renderer.kind(node) == .fn_proto);

    const codes = &renderer.codes;
    const fn_token = fn_token_of(renderer, node);
    const named = codes.kind_at(fn_token + 1) == .identifier;
    const result = renderer.child_last(node).?;
    const before = codes.first(result) - 1;
    const banged = codes.kind_at(before) == .bang;

    var held: Proto = .{
        .alignment = null,
        .bang = if (banged) before else null,
        .calling = null,
        .fn_token = fn_token,
        .paren_close = if (banged) before - 1 else before,
        .paren_open = fn_token + 1 + @intFromBool(named),
        .result = result,
        .section = null,
        .space = null,
    };

    var child = renderer.child_first(node);

    for (0..child_count_max) |_| {
        const current = child orelse break;
        if (current == result) break;

        child = renderer.sibling(current);

        const slot = switch (modifier_of(renderer, current)) {
            .align_keyword => &held.alignment,
            .addrspace_keyword => &held.space,
            .linksection_keyword => &held.section,
            .callconv_keyword => &held.calling,
            else => continue,
        };

        slot.* = current;
        held.paren_close = @min(held.paren_close, codes.first(current) - 3);
    }

    assert(codes.kind_at(held.paren_open) == .paren_open);
    assert(codes.kind_at(held.paren_close) == .paren_close);

    return held;
}

fn modifier_of(renderer: *const Renderer, child: u32) Kind {
    assert(child > 0);

    const codes = &renderer.codes;
    const start = codes.first(child);

    assert(start < codes.items.count());

    if (start < 2) return .error_token;
    if (codes.kind_at(start - 1) != .paren_open) return .error_token;
    return codes.kind_at(start - 2);
}

pub fn proto_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .fn_proto);

    const held = proto_of(renderer, node);
    const joined = is_proto_one_line(renderer, node, &held);
    const named = held.paren_open > held.fn_token + 1;

    assert(held.paren_open < held.paren_close);

    try renderer.token(held.fn_token, .space);

    if (named) try renderer.name(held.fn_token + 1, .none, .preserve_when_shadowing);
    if (!joined) try renderer.stream.indent(.normal);

    try renderer.token(held.paren_open, if (joined) .none else .newline);

    try renderer.then(&.{
        .{
            .at = held.paren_open + 1,
            .kind = .parameter,
            .node = renderer.child_first(node).?,
            .space = if (joined) .none else .comma,
        },
        .{
            .at = @intFromBool(joined),
            .kind = .proto_tail,
            .node = node,
            .space = space,
        },
    });
}

fn is_proto_one_line(renderer: *const Renderer, node: u32, held: *const Proto) bool {
    const codes = &renderer.codes;
    const gap: Gap = .{ .from = held.paren_open, .to = held.paren_close };

    assert(renderer.kind(node) == .fn_proto);
    assert(gap.from < gap.to);

    if (codes.kind_at(gap.to - 1) == .comma) return false;
    if (codes.has_comment(gap)) return false;
    if (!codes.has_doc(gap)) return true;

    var after = gap.from + 1;
    var child = renderer.child_first(node);

    for (0..child_count_max) |_| {
        const parameter = child orelse break;
        const start = codes.first(parameter);
        if (start > gap.to) break;
        if (codes.has_doc(.{ .from = after, .to = start })) return false;

        after = codes.last(parameter) + 1;
        child = renderer.sibling(parameter);
    }

    return !codes.has_doc(.{ .from = after, .to = gap.to });
}

pub fn parameter_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const joined = step.space == .none;
    const after: Space = if (joined) .none else .comma;
    var index = step.at;

    assert(step.node > 0);
    assert(joined or step.space == .comma);

    for (step.at..codes.items.count()) |_| {
        switch (codes.kind_at(index)) {
            .doc_comment => {
                assert(!joined);

                try renderer.token(index, .newline);
            },
            .dot_dot_dot => return renderer.token(index, after),
            .noalias_keyword, .comptime_keyword => try renderer.token(index, .maybe_space),
            .anytype_keyword => {
                try renderer.token(index, after);

                const consumed = !joined and codes.kind_at(index + 1) == .comma;
                if (consumed) index += 1;
            },
            .paren_close => return,
            .comma => try renderer.token(index, .maybe_space),
            else => {
                const named = codes.kind_at(index) == .identifier and
                    codes.kind_at(index + 1) == .colon;

                if (!named) return parameter_type_render(renderer, step);

                try renderer.name(index, .none, .preserve_when_shadowing);
                try renderer.token(index + 1, .maybe_space);

                const typed = codes.kind_at(index + 2) != .anytype_keyword;
                if (typed) return parameter_type_render(renderer, step);

                index += 1;
            },
        }

        index += 1;
    }

    unreachable;
}

fn parameter_type_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const node = step.node;
    const next = renderer.sibling(node).?;
    const after = codes.last(node) + 1;

    assert(node > 0);
    assert(step.space == .none or step.space == .comma);

    if (step.space == .none) {
        return renderer.then(&.{
            .{ .kind = .expression, .node = node },
            .{ .at = after, .kind = .parameter, .node = next },
        });
    }

    try renderer.stream.space_push(.comma);

    try renderer.then(&.{
        .{ .kind = .expression, .node = node, .space = .comma },
        .{ .kind = .space_pop },
        .{
            .at = after + @intFromBool(codes.kind_at(after) == .comma),
            .kind = .parameter,
            .node = next,
            .space = .comma,
        },
    });
}

pub fn proto_tail_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    assert(renderer.kind(step.node) == .fn_proto);
    assert(step.at <= 1);

    const codes = &renderer.codes;
    const held = proto_of(renderer, step.node);
    const calling = switch (promotes_inline(renderer, step.node)) {
        .inserted, .removed => null,
        .kept => held.calling,
    };

    if (step.at == 0) renderer.stream.dedent();

    try renderer.token(held.paren_close, .maybe_space);

    if (held.bang) |bang| {
        try renderer.then(&.{
            .{ .at = bang, .kind = .token },
            .{ .kind = .expression, .node = held.result, .space = step.space },
        });
    } else {
        try renderer.then(&.{
            .{ .kind = .expression, .node = held.result, .space = step.space },
        });
    }

    const modifiers = [_]?u32{ calling, held.section, held.space, held.alignment };

    for (modifiers) |modifier| {
        const node = modifier orelse continue;
        const start = codes.first(node);

        assert(codes.kind_at(start - 1) == .paren_open);

        try renderer.then(&.{
            .{ .at = start - 2, .kind = .token },
            .{ .at = start - 1, .kind = .token },
            .{ .kind = .expression, .node = node },
            .{ .at = codes.last(node) + 1, .kind = .token, .space = .maybe_space },
        });
    }
}

pub fn variable_render(renderer: *Renderer, node: u32, space: Space) error{Overflow}!void {
    assert(renderer.kind(node) == .var_decl);

    const codes = &renderer.codes;
    const held = variable_of(renderer, node);
    const destructured = space != .semicolon;

    assert(codes.first(node) <= held.mutability);

    for (codes.first(node)..held.mutability + 1) |index| {
        const position: u32 = @intCast(index);
        const skipped = destructured and codes.kind_at(position) == .comptime_keyword;

        if (!skipped) try renderer.token(position, .space);
    }

    const slots = [_]?u32{ held.type_of, held.alignment, held.space, held.section, held.value };
    var last: ?u32 = null;

    for (slots) |slot| {
        if (slot) |child| last = child;
    }

    const name = held.mutability + 1;
    const node_final = last orelse return renderer.name(name, space, .preserve_when_shadowing);

    try renderer.name(
        name,
        if (held.type_of == null) .space else .none,
        .preserve_when_shadowing,
    );

    if (held.value) |value| {
        try renderer.then(&.{.{ .kind = .field_value, .node = value, .space = space }});
    }

    try modifiers_push(renderer, &.{ held.section, held.space, held.alignment }, node_final, space);

    const type_of = held.type_of orelse return;

    try renderer.then(&.{
        .{ .at = name + 1, .kind = .token, .space = .maybe_space },
        .{
            .kind = .expression,
            .node = type_of,
            .space = if (type_of == node_final) space else .space,
        },
    });
}

fn modifiers_push(
    renderer: *Renderer,
    modifiers: []const ?u32,
    last: u32,
    space: Space,
) error{Overflow}!void {
    const codes = &renderer.codes;

    assert(modifiers.len > 0);
    assert(last > 0);

    for (modifiers) |modifier| {
        const node = modifier orelse continue;
        const start = codes.first(node);

        assert(codes.kind_at(start - 1) == .paren_open);

        try renderer.then(&.{
            .{ .at = start - 2, .kind = .token },
            .{ .at = start - 1, .kind = .token },
            .{ .kind = .expression, .node = node },
            .{
                .at = codes.last(node) + 1,
                .kind = .token,
                .space = if (node == last) space else .space,
            },
        });
    }
}

fn variable_of(renderer: *const Renderer, node: u32) Variable {
    assert(renderer.kind(node) == .var_decl);

    const codes = &renderer.codes;
    var mutability = codes.first(node);

    for (mutability..codes.last(node)) |_| {
        const kind = codes.kind_at(mutability);
        const found = kind == .const_keyword or kind == .var_keyword;
        if (found) break;

        mutability += 1;
    }

    assert(codes.kind_at(mutability + 1) == .identifier);

    var held: Variable = .{
        .alignment = null,
        .mutability = mutability,
        .section = null,
        .space = null,
        .type_of = null,
        .value = null,
    };

    var child = renderer.child_first(node);

    for (0..child_count_max) |_| {
        const current = child orelse break;
        const before = codes.kind_at(codes.first(current) - 1);

        child = renderer.sibling(current);

        if (before == .colon) {
            held.type_of = current;
        } else if (before == .equal) {
            held.value = current;
        } else switch (modifier_of(renderer, current)) {
            .align_keyword => held.alignment = current,
            .addrspace_keyword => held.space = current,
            .linksection_keyword => held.section = current,
            else => unreachable,
        }
    }

    return held;
}

pub fn field_value_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const equal = codes.first(step.node) - 1;

    assert(codes.kind_at(equal) == .equal);
    assert(step.node > 0);

    try renderer.stream.indent(.after_equals);
    try renderer.token(equal, renderer.value_space(equal));
    try renderer.then(&.{
        .{ .kind = .expression, .node = step.node, .space = step.space },
        .{ .kind = .dedent },
    });
}

fn field_of(renderer: *const Renderer, node: u32, container: Container) Field {
    assert(renderer.kind(node) == .container_field);

    const codes = &renderer.codes;
    const start = codes.first(node);
    const is_comptime = codes.kind_at(start) == .comptime_keyword;
    const main = start + @intFromBool(is_comptime);

    var held: Field = .{
        .alignment = null,
        .comptime_token = if (is_comptime) start else null,
        .name = if (is_tuple_like(renderer, node)) null else main,
        .type_of = null,
        .value = null,
    };

    var child = renderer.child_first(node);

    for (0..child_count_max) |_| {
        const current = child orelse break;
        const first = codes.first(current);

        child = renderer.sibling(current);

        if (first == main) {
            const names = container != .tuple and renderer.kind(current) == .identifier_node;
            if (names) held.name = main else held.type_of = current;
        } else if (codes.kind_at(first - 1) == .colon) {
            held.type_of = current;
        } else if (codes.kind_at(first - 1) == .equal) {
            held.value = current;
        } else {
            assert(modifier_of(renderer, current) == .align_keyword);

            held.alignment = current;
        }
    }

    assert(held.name != null or held.type_of != null);

    return held;
}

fn field_render(renderer: *Renderer, step: *const Step) error{Overflow}!void {
    const codes = &renderer.codes;
    const space = step.space;
    const container: Container = @fromBackingInt(@intCast(step.at));
    const held = field_of(renderer, step.node, container);

    assert(space != .semicolon);
    assert(codes.last(step.node) + 1 < codes.items.count());

    const quote: Quote = switch (container) {
        .@"enum" => .eagerly_unquote_except_underscore,
        .other, .tuple => .eagerly_unquote,
    };

    if (held.comptime_token) |index| try renderer.token(index, .maybe_space);

    const last = held.value orelse held.alignment orelse held.type_of orelse {
        return comma_push(renderer, .{
            .at = held.name.?,
            .kind = .name,
            .quote = quote,
            .space = space,
        });
    };

    if (held.name) |name| {
        try renderer.name(name, if (held.type_of == null) .space else .none, quote);
    }

    if (held.value) |value| try field_value_push(renderer, value, space);

    if (held.alignment) |alignment| {
        const start = codes.first(alignment);
        const close = codes.last(alignment) + 1;

        if (alignment == last) {
            try comma_push(renderer, .{ .at = close, .kind = .token, .space = space });
        } else {
            try renderer.then(&.{.{ .at = close, .kind = .token, .space = .space }});
        }

        try renderer.then(&.{
            .{ .at = start - 2, .kind = .token },
            .{ .at = start - 1, .kind = .token },
            .{ .kind = .expression, .node = alignment },
        });
    }

    const type_of = held.type_of orelse return;

    if (type_of == last) {
        try comma_push(renderer, .{ .kind = .expression, .node = type_of, .space = space });
    } else {
        try renderer.then(&.{.{ .kind = .expression, .node = type_of, .space = .space }});
    }

    const name = held.name orelse return;

    try renderer.then(&.{.{ .at = name + 1, .kind = .token, .space = .maybe_space }});
}

fn field_value_push(renderer: *Renderer, value: u32, space: Space) error{Overflow}!void {
    assert(value > 0);

    const codes = &renderer.codes;
    const equal = codes.first(value) - 1;
    const after = codes.last(value) + 1;

    assert(codes.kind_at(equal) == .equal);
    assert(after < codes.items.count());

    if (renderer.value_space(equal) == .space) {
        try comma_push(renderer, .{ .kind = .expression, .node = value, .space = space });

        return renderer.then(&.{.{ .at = equal, .kind = .token, .space = .space }});
    }

    if (codes.kind_at(after) != .comma) {
        return renderer.then(&.{.{ .kind = .field_value, .node = value, .space = space }});
    }

    return renderer.then(&.{
        .{ .kind = .field_value, .node = value },
        .{ .at = after, .kind = .token, .space = .newline },
    });
}

fn comma_push(renderer: *Renderer, step: Step) error{Overflow}!void {
    assert(step.kind == .expression or step.kind == .name or step.kind == .token);

    const codes = &renderer.codes;
    const last = if (step.kind == .expression) codes.last(step.node) else step.at;

    assert(last + 1 < codes.items.count());

    const parts = codes.kind_at(last + 1) == .comma and step.space != .comma;
    if (!parts) return renderer.then(&.{step});

    var held = step;

    held.space = .none;

    return renderer.then(&.{
        held,
        .{ .at = last + 1, .kind = .token, .space = step.space },
    });
}
