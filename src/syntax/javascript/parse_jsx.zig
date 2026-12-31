const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Goal = @import("dialect.zig").Goal;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const relex = @import("relex.zig");
const state_module = @import("parse_state.zig");
const Jsx = state_module.Jsx;
const JsxAttribute = state_module.JsxAttribute;
const JsxAttributes = state_module.JsxAttributes;
const JsxChildren = state_module.JsxChildren;
const JsxElement = state_module.JsxElement;
const JsxExpression = state_module.JsxExpression;
const Resumed = state_module.Resumed;
const Task = state_module.Task;
const expression_of = state_module.expression_of;
const expression_spread = state_module.expression_spread;
const loop_step_max = state_module.loop_step_max;
const nest_depth_max = state_module.nest_depth_max;
const JsxComma = enum { reported, semantic, syntactic };

const TagPair = struct {
    close: u32,
    open: u32,
};

const TestCase = struct {
    accepted: bool,
    source: []const u8,
};

const TestTarget = struct {
    dialect: Dialect,
    goal: Goal,
};

const TestMachine = struct {
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    const Events = EventsType(Kind);
    const Tree = TreeType(Kind);
    const diagnostic_max: u32 = 1 << 8;
    const event_max: u32 = 1 << 12;
    const node_max: u32 = 1 << 11;
    const token_max: u32 = 1 << 10;

    fn create(gpa: std.mem.Allocator, event_limit: u32) !*TestMachine {
        assert(event_limit > 0);

        const machine = try gpa.create(TestMachine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, event_limit);
        errdefer machine.events.deinit(gpa);

        machine.raw = try .init(gpa, token_max);
        errdefer machine.raw.deinit(gpa);

        machine.tokens = try .init(gpa, token_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_max,
            .node_count_max = node_max,
        });

        assert(machine.raw.capacity() == token_max);
        assert(machine.tree.count() == 0);

        return machine;
    }

    fn destroy(machine: *TestMachine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == token_max);
        assert(machine.tokens.items.capacity() == token_max);

        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn accepted(machine: *TestMachine, source: []const u8, target: TestTarget) !bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(target.dialect.allows_jsx());

        const outcome = try relex.build(
            &machine.parser,
            source,
            .{ .raw = &machine.raw, .tokens = &machine.tokens },
            &machine.events,
            &machine.tree,
            .{ .dialect = target.dialect, .goal = target.goal },
        );

        try std.testing.expectEqual(.complete, outcome);

        machine.tree.verify(Token, machine.tokens.slice(), source);

        return machine.tree.diagnostic_slice().len == 0;
    }
};

const all_jsx_targets = [_]TestTarget{
    .{ .dialect = .javascript, .goal = .script },
    .{ .dialect = .javascript, .goal = .module },
    .{ .dialect = .tsx, .goal = .module },
};

pub fn jsx_resume(parser: *Parser, state: *Jsx) Resumed {
    assert(parser.nesting <= nest_depth_max);
    assert(parser.task_count >= 2);
    if (state.stage == .done) assert(parser.nesting > 0);

    switch (state.stage) {
        .start => {
            if (parser.nesting >= nest_depth_max) {
                parser.outcome = .too_deep;

                parser.emit();

                return .returned;
            }

            parser.nesting += 1;
            state.stage = .done;

            return parser.call(&.{ .jsx_element = .{} });
        },
        .done => {
            parser.nesting -= 1;

            const parent = parser.tasks[parser.task_count - 2];

            assert(parent == .expression or parent == .jsx_attribute or parent == .jsx_children);

            if (parser.outcome == .complete) {
                if (parent != .jsx_children) {
                    const tag_opens = parser.at(.less) or parser.at(.jsx_tag_start);
                    if (tag_opens) parser.record(.unexpected_token);
                }
            }

            return .returned;
        },
    }
}

pub fn jsx_element_resume(parser: *Parser, state: *JsxElement) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage == .start) assert(parser.at(.jsx_tag_start));
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();

            parser.bump();

            if (!parser.at(.identifier)) {
                if (parser.eat(.jsx_tag_end_self)) {
                    parser.record(.expected_identifier);
                    parser.wrap_at(state.checkpoint.?, .jsx_self_closing_element);

                    return .returned;
                }

                parser.expect(.jsx_tag_end, .unexpected_token);
                parser.wrap_at(state.checkpoint.?, .jsx_opening_element);
                state.stage = .children;

                return parser.call(&.{ .jsx_children = .{} });
            }

            jsx_element_name(parser);
            state.stage = .typed;

            return parser.invoke(&parser.type_arguments_task());
        },
        .typed => {
            state.stage = .attributed;

            return parser.call(&.{ .jsx_attributes = .{} });
        },
        .attributed => {
            if (parser.eat(.jsx_tag_end_self)) {
                parser.wrap_at(state.checkpoint.?, .jsx_self_closing_element);

                return .returned;
            }

            parser.expect(.jsx_tag_end, .unexpected_token);
            parser.wrap_at(state.checkpoint.?, .jsx_opening_element);
            state.stage = .children;

            return parser.call(&.{ .jsx_children = .{} });
        },
        .children => {
            jsx_closing_element(parser, opening_tag_token(parser, state.checkpoint.?));
            parser.wrap_at(state.checkpoint.?, .jsx_element);

            return .returned;
        },
    }
}

pub fn jsx_attributes_resume(parser: *Parser, state: *JsxAttributes) Resumed {
    assert(state.iteration <= parser.steps());
    assert(parser.position <= parser.count());

    if (state.iteration == parser.steps()) return .returned;

    state.iteration += 1;

    const kind = parser.current() orelse return .returned;

    return switch (kind) {
        .brace_open => parser.call(&.{ .jsx_expression = .{} }),
        .identifier => parser.call(&.{ .jsx_attribute = .{} }),
        else => .returned,
    };
}

pub fn jsx_attribute_resume(parser: *Parser, state: *JsxAttribute) Resumed {
    assert(parser.position <= parser.count());
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();

            jsx_attribute_name(parser);
            state.stage = .done;

            if (!parser.eat(.equal)) return .called;
            return parser.invoke(&jsx_attribute_value_task(parser));
        },
        .done => {
            parser.wrap_at(state.checkpoint.?, .jsx_attribute);

            return .returned;
        },
    }
}

pub fn jsx_attribute_value_task(parser: *Parser) ?Task {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    const kind = parser.current() orelse .error_token;

    switch (kind) {
        .brace_open => return .{ .jsx_expression = .{ .valued = true } },
        .jsx_tag_start => return .{ .jsx = .{} },
        .string => parser.wrap(.string_node),
        else => parser.record(.expected_expression),
    }

    return null;
}

pub fn jsx_expression_resume(parser: *Parser, state: *JsxExpression) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.task_count >= 2);
    if (state.stage != .start) assert(state.checkpoint != null);

    switch (state.stage) {
        .start => {
            state.checkpoint = parser.anchor();

            parser.bump();

            const spread = parser.at(.dot_dot_dot);

            state.body_start = parser.ahead_position(@intFromBool(spread));
            state.stage = .done;

            return jsx_expression_body(parser, state.valued);
        },
        .done => {
            if (jsx_sequence_ahead(parser)) return jsx_sequence_step(parser, state);

            parser.expect(.brace_close, .unexpected_token);
            parser.wrap_at(state.checkpoint.?, .jsx_expression);

            return .returned;
        },
    }
}

fn jsx_sequence_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.task_count >= 2);

    if (!parser.at(.comma)) return false;
    if (parser.typed()) return true;
    return parser.tasks[parser.task_count - 2] != .jsx_attributes;
}

fn jsx_sequence_step(parser: *Parser, state: *JsxExpression) Resumed {
    assert(state.stage == .done);
    assert(parser.at(.comma));

    const has_body = state.body_start != parser.significant(parser.position);
    const is_semantic = parser.typed() and has_body;
    const fault: JsxComma = if (is_semantic) .semantic else .syntactic;
    const comma: JsxComma = if (state.sequenced) .reported else fault;

    parser.bump();

    if (parser.at(.brace_close)) {
        parser.record(.expected_expression);

        return .called;
    }

    switch (comma) {
        .reported => {},
        .semantic => parser.record_semantic_at(.invalid_jsx_comma, state.body_start),
        .syntactic => parser.record_at(.invalid_jsx_comma, state.body_start),
    }

    state.sequenced = true;

    return parser.call(&expression_of(false));
}

fn jsx_expression_body(parser: *Parser, valued: bool) Resumed {
    assert(parser.position <= parser.count());
    assert(parser.task_count >= 2);

    const parent = parser.tasks[parser.task_count - 2];

    if (valued) assert(parent == .jsx_attribute);
    assert(parent == .jsx_attribute or parent == .jsx_attributes or parent == .jsx_children);

    if (parent == .jsx_attributes) {
        if (parser.at(.dot_dot_dot)) return parser.call(&expression_spread());

        parser.record_expected(.unexpected_token, .dot_dot_dot);

        if (parser.at(.brace_close)) return .called;
        return parser.call(&expression_of(false));
    }

    if (parser.at(.brace_close)) {
        if (valued) parser.record(.expected_expression);

        return .called;
    }

    if (parser.at(.dot_dot_dot)) {
        if (!valued) return parser.call(&expression_spread());
    }

    return parser.call(&expression_of(false));
}

pub fn jsx_children_resume(parser: *Parser, state: *JsxChildren) Resumed {
    assert(state.iteration <= loop_step_max);
    assert(parser.position <= parser.count());

    for (0..parser.steps()) |_| {
        if (state.iteration == loop_step_max) return .returned;

        state.iteration += 1;

        const kind = parser.current() orelse return .returned;

        switch (kind) {
            .brace_open => return parser.call(&.{ .jsx_expression = .{} }),
            .jsx_chars => parser.wrap(.jsx_text),
            .jsx_entity => parser.bump(),
            .jsx_tag_start => return parser.call(&.{ .jsx = .{} }),
            else => return .returned,
        }
    }

    return .called;
}

pub fn jsx_element_name(parser: *Parser) void {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    if (!parser.at(.identifier)) return;

    const checkpoint = parser.anchor();
    const this_member = parser.ahead(1) == .dot and parser.word("this");

    if (this_member) {
        parser.wrap(.this);
    } else {
        parser.wrap(.identifier_node);
    }

    if (parser.at(.colon)) {
        parser.bump();

        if (parser.at(.identifier)) {
            parser.wrap(.identifier_node);
        } else {
            parser.record(.expected_identifier);
        }

        parser.wrap_at(checkpoint, .jsx_namespace_name);

        return;
    }

    for (0..parser.steps()) |_| {
        if (!parser.at(.dot)) return;

        parser.bump();

        if (parser.at(.identifier)) {
            parser.wrap(.property_identifier);
        } else {
            parser.record(.expected_identifier);
        }

        parser.wrap_at(checkpoint, .member_expression);
    }
}

fn jsx_closing_element(parser: *Parser, open_start: ?u32) void {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());
    if (open_start) |opening| assert(opening < parser.count());

    if (!parser.at(.jsx_tag_start_close)) {
        parser.record(.unmatched_bracket);

        return;
    }

    const close_start = parser.significant(parser.position);
    const checkpoint = parser.anchor();

    parser.bump();

    const matched = if (open_start) |opening|
        tag_names_match(parser, .{ .close = close_start, .open = opening })
    else
        true;

    if (!matched) parser.record(.unexpected_token);

    jsx_element_name(parser);
    parser.expect(.jsx_tag_end, .unexpected_token);
    parser.wrap_at(checkpoint, .jsx_closing_element);
}

fn opening_tag_token(parser: *const Parser, checkpoint: Checkpoint) ?u32 {
    assert(checkpoint.index <= parser.events.count());
    assert(parser.raw.len == parser.tokens.len);

    const events = parser.events.slice();
    const index = checkpoint.index + 1;
    if (index >= events.len) return null;

    return switch (events[index]) {
        .token => |position| blk: {
            assert(position < parser.count());
            assert(parser.raw[position] == .jsx_tag_start);

            break :blk position;
        },
        else => null,
    };
}

fn tag_names_match(parser: *Parser, pair: TagPair) bool {
    assert(pair.open < parser.count());
    assert(pair.close < parser.count());
    assert(pair.open < pair.close);
    assert(parser.raw[pair.open] == .jsx_tag_start);
    assert(parser.raw[pair.close] == .jsx_tag_start_close);

    var open_position = parser.significant(pair.open + 1);
    var close_position = parser.significant(pair.close + 1);
    const open_named = parser.kind_at(open_position) == .identifier;
    const close_named = parser.kind_at(close_position) == .identifier;

    if (open_named != close_named) return false;
    if (!open_named) return true;

    if (!std.mem.eql(u8, parser.text_at(open_position), parser.text_at(close_position))) {
        return false;
    }

    open_position = parser.significant(open_position + 1);
    close_position = parser.significant(close_position + 1);

    const open_colon = parser.kind_at(open_position) == .colon;
    const close_colon = parser.kind_at(close_position) == .colon;
    if (open_colon != close_colon) return false;

    if (open_colon) {
        return tag_segment_matches(parser, .{
            .close = parser.significant(close_position + 1),
            .open = parser.significant(open_position + 1),
        });
    }

    return tag_members_match(parser, .{ .close = close_position, .open = open_position });
}

fn tag_segment_matches(parser: *Parser, pair: TagPair) bool {
    assert(pair.open <= parser.count());
    assert(pair.close <= parser.count());

    const open_id = parser.kind_at(pair.open) == .identifier;
    const close_id = parser.kind_at(pair.close) == .identifier;

    if (open_id != close_id) return false;
    if (!open_id) return true;

    return std.mem.eql(u8, parser.text_at(pair.open), parser.text_at(pair.close));
}

fn tag_members_match(parser: *Parser, pair: TagPair) bool {
    assert(pair.open <= parser.count());
    assert(pair.close <= parser.count());

    var open_position = pair.open;
    var close_position = pair.close;

    for (0..parser.steps()) |_| {
        const open_dot = parser.kind_at(open_position) == .dot;
        const close_dot = parser.kind_at(close_position) == .dot;

        if (open_dot != close_dot) return false;
        if (!open_dot) return true;

        open_position = parser.significant(open_position + 1);
        close_position = parser.significant(close_position + 1);

        const open_id = parser.kind_at(open_position) == .identifier;
        const close_id = parser.kind_at(close_position) == .identifier;

        if (open_id != close_id) return false;
        if (!open_id) return true;

        if (!std.mem.eql(u8, parser.text_at(open_position), parser.text_at(close_position))) {
            return false;
        }

        open_position = parser.significant(open_position + 1);
        close_position = parser.significant(close_position + 1);
    }

    return false;
}

pub fn jsx_attribute_name(parser: *Parser) void {
    assert(parser.at(.identifier));
    assert(parser.position < parser.count());

    if (parser.ahead(1) != .colon) {
        parser.wrap(.property_identifier);

        return;
    }

    const checkpoint = parser.anchor();

    parser.wrap(.identifier_node);
    parser.bump();

    if (parser.at(.identifier)) {
        parser.wrap(.identifier_node);
    } else {
        parser.record(.expected_identifier);
    }

    parser.wrap_at(checkpoint, .jsx_namespace_name);
}

fn expect_jsx_cases(cases: []const TestCase, targets: []const TestTarget) !void {
    assert(cases.len > 0);
    assert(targets.len > 0);

    const gpa = std.testing.allocator;
    const machine = try TestMachine.create(gpa, TestMachine.event_max);
    defer machine.destroy(gpa);

    for (targets) |target| {
        for (cases) |item| {
            const actual = try machine.accepted(item.source, target);

            if (actual != item.accepted) {
                std.debug.print(
                    "jsx case mismatch ({s}/{s}): {s} expected accepted={} got {}\n",
                    .{
                        @tagName(target.dialect),
                        @tagName(target.goal),
                        item.source,
                        item.accepted,
                        actual,
                    },
                );

                return error.TestUnexpectedResult;
            }
        }
    }
}

test "jsx closing tags match their opening tags and fragments" {
    const cases = [_]TestCase{
        .{ .source = "x = <a></a>;", .accepted = true },
        .{ .source = "x = <></>;", .accepted = true },
        .{ .source = "x = <a.b.c></a.b.c>;", .accepted = true },
        .{ .source = "x = <a:b></a:b>;", .accepted = true },
        .{ .source = "x = <a-b></a-b>;", .accepted = true },
        .{ .source = "x = <a /* c */ . b></a . /* d */ b>;", .accepted = true },
        .{ .source = "x = <a /* c */ : b></a : /* d */ b>;", .accepted = true },
        .{ .source = "x = <a><b></b><></></a>;", .accepted = true },
        .{ .source = "x = <a.b><c:d></c:d></a.b>;", .accepted = true },
        .{ .source = "x = <a x=\"1\" y={2}></a>;", .accepted = true },
        .{ .source = "x = <a />;", .accepted = true },
        .{ .source = "x = <a.b.c />;", .accepted = true },
        .{ .source = "x = <a:b />;", .accepted = true },
        .{ .source = "x = <this />;", .accepted = true },
        .{ .source = "x = <this.x />;", .accepted = true },
        .{ .source = "x = <this.state.Component />;", .accepted = true },
        .{ .source = "x = <this.x></this.x>;", .accepted = true },
        .{ .source = "x = <this._tagName> Hello world </this._tagName>;", .accepted = true },
        .{ .source = "x = <this.x></this.y>;", .accepted = false },
        .{ .source = "x = <this.x></other.x>;", .accepted = false },
        .{ .source = "x = <a></b>;", .accepted = false },
        .{ .source = "<Foo></Bar>\n", .accepted = false },
        .{ .source = "x = <Foo></foo>;", .accepted = false },
        .{ .source = "x = <a.b.c></a.b>;", .accepted = false },
        .{ .source = "x = <a.b></a.b.c>;", .accepted = false },
        .{ .source = "x = <a.b.c></a.b.d>;", .accepted = false },
        .{ .source = "x = <a:b></a:c>;", .accepted = false },
        .{ .source = "x = <a:b></c:b>;", .accepted = false },
        .{ .source = "x = <a:b></a>;", .accepted = false },
        .{ .source = "x = <a></a:b>;", .accepted = false },
        .{ .source = "x = <a:b></a.b>;", .accepted = false },
        .{ .source = "x = <a.b></a:b>;", .accepted = false },
        .{ .source = "x = <a.b></a.b:c>;", .accepted = false },
        .{ .source = "x = <a:b></a:b.c>;", .accepted = false },
        .{ .source = "x = <a:b></a:b:c>;", .accepted = false },
        .{ .source = "x = <a></a b>;", .accepted = false },
        .{ .source = "x = <></a>;", .accepted = false },
        .{ .source = "<></something>\n", .accepted = false },
        .{ .source = "x = <a></>;", .accepted = false },
        .{ .source = "<something></>\n", .accepted = false },
        .{ .source = "x = <a.b></>;", .accepted = false },
        .{ .source = "x = <a:b></>;", .accepted = false },
        .{ .source = "x = <a><b></a></b>;", .accepted = false },
        .{ .source = "x = <a><b></c></b></a>;", .accepted = false },
        .{ .source = "x = <div>< {...y}></></div>;", .accepted = false },
    };

    try expect_jsx_cases(&cases, &all_jsx_targets);

    const tsx_cases = [_]TestCase{
        .{ .source = "x = <Foo<T> a={1}></Foo>;", .accepted = true },
        .{ .source = "x = <A.B<T, U>></A.B>;", .accepted = true },
        .{ .source = "x = <Foo<T>></Bar>;", .accepted = false },
        .{ .source = "x = <A.B<T>></A.C>;", .accepted = false },
        .{ .source = "x = <Foo<T>></Foo<T>>;", .accepted = false },
        .{ .source = "x = <div>< /></div>;", .accepted = false },
    };

    try expect_jsx_cases(&tsx_cases, &.{.{ .dialect = .tsx, .goal = .module }});
}

test "jsx expression containers reject forbidden forms and accept valid ones" {
    const cases = [_]TestCase{
        .{ .source = "x = <a {...props} />;", .accepted = true },
        .{ .source = "x = <a {...x} b={1} {...y} />;", .accepted = true },
        .{ .source = "x = <a {...(a(), b)} />;", .accepted = true },
        .{ .source = "x = <a {/* c */ ...props /* d */} />;", .accepted = true },
        .{ .source = "x = <a b={x} />;", .accepted = true },
        .{ .source = "x = <a b={(c(), d)} />;", .accepted = true },
        .{ .source = "x = <a b={x = 1} />;", .accepted = true },
        .{ .source = "x = <a b={f(1, 2)} />;", .accepted = true },
        .{ .source = "x = <a b={{ k: 1, m: 2 }} />;", .accepted = true },
        .{ .source = "x = <a>{}</a>;", .accepted = true },
        .{ .source = "x = <a>{/* ok */}</a>;", .accepted = true },
        .{ .source = "x = <a>{x}</a>;", .accepted = true },
        .{ .source = "x = <a>{(a(), b)}</a>;", .accepted = true },
        .{ .source = "x = <a>{() => { a(), b; }}</a>;", .accepted = true },
        .{ .source = "x = <a>{...items}</a>;", .accepted = true },
        .{ .source = "x = <a>{...(a(), b)}</a>;", .accepted = true },
        .{ .source = "x = <a {x} />;", .accepted = false },
        .{ .source = "x = <a {} />;", .accepted = false },
        .{ .source = "x = <a {/* c */} />;", .accepted = false },
        .{ .source = "x = <a {...} />;", .accepted = false },
        .{ .source = "x = <a {...a, b} />;", .accepted = false },
        .{ .source = "<foo bar={} />\n", .accepted = false },
        .{ .source = "x = <a b={/* c */} />;", .accepted = false },
        .{ .source = "x = <a b={...y} />;", .accepted = false },
        .{ .source = "x = <a b={...} />;", .accepted = false },
        .{ .source = "x = <a b={;} />;", .accepted = false },
        .{
            .source = "<div key={console.log('foo'), JSON.stringify(props)} />",
            .accepted = false,
        },
        .{
            .source = "<div>{console.log('foo'), JSON.stringify(props)}</div>",
            .accepted = false,
        },
        .{ .source = "x = <a>{a, b}</a>;", .accepted = false },
        .{ .source = "x = <a>{...}</a>;", .accepted = false },
        .{ .source = "x = <a>{...a, b}</a>;", .accepted = false },
        .{ .source = "x = <a>{;}</a>;", .accepted = false },
    };

    try expect_jsx_cases(&cases, &all_jsx_targets);

    const js_comma_cases = [_]TestCase{
        .{ .source = "x = <a {...(a, b)} />;", .accepted = true },
        .{ .source = "x = <a b={(c, d)} />;", .accepted = true },
        .{ .source = "x = <a>{(a, b)}</a>;", .accepted = true },
        .{ .source = "x = <a>{() => { a, b; }}</a>;", .accepted = true },
        .{ .source = "x = <a>{...(a, b)}</a>;", .accepted = true },
    };

    try expect_jsx_cases(&js_comma_cases, &.{
        .{ .dialect = .javascript, .goal = .module },
        .{ .dialect = .javascript, .goal = .script },
    });

    const tsx_comma_cases = [_]TestCase{
        .{ .source = "x = <a {...(a, b)} />;", .accepted = false },
        .{ .source = "x = <a b={(c, d)} />;", .accepted = false },
        .{ .source = "x = <a>{(a, b)}</a>;", .accepted = false },
        .{ .source = "x = <a>{() => { a, b; }}</a>;", .accepted = false },
        .{ .source = "x = <a>{...(a, b)}</a>;", .accepted = false },
    };

    try expect_jsx_cases(&tsx_comma_cases, &.{.{ .dialect = .tsx, .goal = .module }});
}

test "jsx tag and attribute names require an identifier after colon or dot" {
    const cases = [_]TestCase{
        .{ .source = "x = <a:b />;", .accepted = true },
        .{ .source = "x = <a.b.c />;", .accepted = true },
        .{ .source = "x = <a b:c=\"1\" />;", .accepted = true },
        .{ .source = "x = <a b:c />;", .accepted = true },
        .{ .source = "x = <a: />;", .accepted = false },
        .{ .source = "x = <a. />;", .accepted = false },
        .{ .source = "x = <a.b. />;", .accepted = false },
        .{ .source = "x = <a..b />;", .accepted = false },
        .{ .source = "x = <a::b />;", .accepted = false },
        .{ .source = "x = <a b: />;", .accepted = false },
        .{ .source = "x = <a b:={1} />;", .accepted = false },
        .{ .source = "x = <a b::c=\"1\" />;", .accepted = false },
        .{ .source = "x = <a:></a:>;", .accepted = false },
        .{ .source = "x = <a.></a.>;", .accepted = false },
        .{ .source = "x = <a></a.>;", .accepted = false },
        .{ .source = "x = <a.b></a.b.>;", .accepted = false },
        .{ .source = "x = <a:b></a:>;", .accepted = false },
        .{ .source = "x = <a></a:>;", .accepted = false },
        .{ .source = "x = <a ...asdf />;", .accepted = false },
        .{ .source = "x = <a.../>;", .accepted = false },
        .{ .source = "x = <a.b... />;", .accepted = false },
    };

    try expect_jsx_cases(&cases, &all_jsx_targets);

    const tsx_cases = [_]TestCase{
        .{ .source = "x = <a.b<T> />;", .accepted = true },
        .{ .source = "x = <a.<T> />;", .accepted = false },
        .{ .source = "x = <a:<T> />;", .accepted = false },
    };

    try expect_jsx_cases(&tsx_cases, &.{.{ .dialect = .tsx, .goal = .module }});
}

test "jsx elements reject a directly following less-than outside children" {
    const cases = [_]TestCase{
        .{ .source = "x = (<a/>) < <b/>;", .accepted = true },
        .{ .source = "x = (<a/>) < b;", .accepted = true },
        .{ .source = "x = <a/> > b;", .accepted = true },
        .{ .source = "x = <a/> << b;", .accepted = true },
        .{ .source = "x = <a/> <= b;", .accepted = true },
        .{ .source = "x = a < <b/>;", .accepted = true },
        .{ .source = "x = <div><a/><b/></div>;", .accepted = true },
        .{ .source = "x = <><a/><b/></>;", .accepted = true },
        .{ .source = "<a/>; <b/>;", .accepted = true },
        .{ .source = "if (x) { <a/> }\n<b/>;", .accepted = true },
        .{ .source = "x = <a b=<c /> d=\"1\" />;", .accepted = true },
        .{ .source = "x = <a/> < b;", .accepted = false },
        .{ .source = "x = <a></a> < b;", .accepted = false },
        .{ .source = "x = <></> < b;", .accepted = false },
        .{ .source = "x = <a/> < (<b/>);", .accepted = false },
        .{ .source = "x = <a/> < <b/>;", .accepted = false },
        .{ .source = "x = <a/><b/>;", .accepted = false },
        .{ .source = "x = <a/>\n<b/>;", .accepted = false },
        .{ .source = "const x = <a/>\n<b/>;", .accepted = false },
        .{ .source = "function f() { return <a/>\n<b/> }", .accepted = false },
        .{ .source = "x = <a/> + <b/> < c;", .accepted = false },
        .{ .source = "x = <a/> /* c */ < b;", .accepted = false },
        .{ .source = "x = <div>{<a/> < b}</div>;", .accepted = false },
        .{ .source = "x = <div>{<a/><b/>}</div>;", .accepted = false },
        .{ .source = "x = <a b=<c /><d /> />;", .accepted = false },
    };

    try expect_jsx_cases(&cases, &all_jsx_targets);

    const jsx_cases = [_]TestCase{
        .{ .source = "x = <a/>.b < c;", .accepted = true },
        .{ .source = "x = <a/>(b);", .accepted = true },
        .{ .source = "x = <a/>[b];", .accepted = true },
    };

    try expect_jsx_cases(&jsx_cases, all_jsx_targets[0..2]);

    const tsx_cases = [_]TestCase{
        .{ .source = "x = <a/>.b < c;", .accepted = false },
        .{ .source = "x = <a/>(b);", .accepted = false },
        .{ .source = "x = <a/>[b];", .accepted = false },
        .{ .source = "x = <a/> as any < b;", .accepted = true },
        .{ .source = "const x = <a/>;\n<T,>(y: T) => y;", .accepted = true },
        .{ .source = "x = <a/> <T>();", .accepted = false },
    };

    try expect_jsx_cases(&tsx_cases, &.{.{ .dialect = .tsx, .goal = .module }});
}

test "jsx tag matching stays safe when the event buffer truncates" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{
        "x = <a></a>;",
        "x = <a></b>;",
        "x = <a.b></a.c>;",
        "x = <></>;",
    };

    for (1..12) |limit| {
        const machine = try TestMachine.create(gpa, @intCast(limit));
        defer machine.destroy(gpa);

        for (sources) |source| {
            const outcome = try relex.build(
                &machine.parser,
                source,
                .{ .raw = &machine.raw, .tokens = &machine.tokens },
                &machine.events,
                &machine.tree,
                .{ .dialect = .javascript, .goal = .module },
            );

            try std.testing.expect(outcome == .complete or outcome == .truncated);
        }
    }
}
