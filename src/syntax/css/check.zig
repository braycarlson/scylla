const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const Range = Stream.Range;
const Stream = @import("stream.zig");
const Structure = @import("../tree.zig").Structure;
const Tree = TreeType(Kind);
const TreeType = @import("../tree.zig").TreeType;
const expression = @import("expression.zig");
const prelude = @import("prelude.zig");
const query_error = @import("query.zig").query_error;
const scan = @import("../../text.zig").scan;
const selector_error = @import("selector.zig").selector_error;
const url_body_valid = @import("lex.zig").url_body_valid;

const Context = enum {
    group,
    keyframes,
    list,
    other,
    sheet,
    style,
    unknown,

    fn declares(context: Context) bool {
        return context != .group and context != .sheet;
    }

    fn relates(context: Context) bool {
        return context == .other or context == .style;
    }
};

const Placed = struct {
    blocked: bool,
    rule: Rule,
};

const Rule = enum {
    charset,
    container,
    group,
    import,
    keyframes,
    layer,
    media,
    namespace,
    other,
    supports,
    unknown,
};

const Checker = struct {
    contexts: [depth_max]Context,
    depth: u32,
    fault_last: ?u32,
    imports_closed: bool,
    outcome: Structure,
    position: u32,
    rules_started: bool,
    stream: *const Stream,
    tokens_checked: u32,
    tree: *Tree,

    fn run(checker: *Checker) void {
        assert(checker.depth == 0);
        assert(checker.position == 0);

        const stream = checker.stream;

        for (0..stream.count() + 1) |_| {
            checker.skip();

            const position = checker.position;
            const kind = stream.kind_at(position) orelse break;

            switch (kind) {
                .brace_close => {
                    if (checker.depth == 0) {
                        checker.fault(position);
                    } else {
                        checker.depth -= 1;
                    }

                    checker.position += 1;
                },
                .semicolon => {
                    if (checker.context() == .sheet) checker.fault(position);

                    checker.position += 1;
                },
                else => checker.item(),
            }

            assert(checker.position > position);
        }

        if (checker.outcome == .too_deep) return;
        if (checker.depth > 0) checker.fault_expected(stream.count(), .brace_close);
    }

    fn skip(checker: *Checker) void {
        assert(checker.position <= checker.stream.count());

        const stream = checker.stream;

        for (0..stream.count() + 1) |_| {
            checker.position = stream.next(checker.position);

            if (stream.line_comment_end(checker.position)) |end| {
                checker.position = end;

                continue;
            }

            if (checker.context() != .sheet) return;

            const width = checker.marker_width();
            if (width == 0) return;

            checker.position += width;
        }
    }

    fn marker_width(checker: *const Checker) u32 {
        assert(checker.context() == .sheet);

        const stream = checker.stream;
        const position = checker.position;

        if (stream.kind_at(position) == .less) {
            if (stream.kind_at(position + 1) != .bang) return 0;
            if (!stream.adjacent(position + 1)) return 0;
            if (!stream.adjacent(position + 2)) return 0;
            return if (std.mem.eql(u8, stream.text_at(position + 2), "--")) 3 else 0;
        }

        if (!std.mem.eql(u8, stream.text_at(position), "--")) return 0;
        if (stream.kind_at(position + 1) != .greater) return 0;
        return if (stream.adjacent(position + 1)) 2 else 0;
    }

    fn context(checker: *const Checker) Context {
        assert(checker.depth < depth_max);

        return checker.contexts[checker.depth];
    }

    fn item(checker: *Checker) void {
        assert(checker.position < checker.stream.count());

        const stream = checker.stream;
        const position = checker.position;

        if (stream.at_named(position)) return checker.at_rule();
        if (checker.context() == .unknown) return checker.unknown_item();
        if (checker.context() == .keyframes) return checker.keyframe();
        if (checker.context() == .sheet) return checker.style_rule();
        if (checker.context() == .list) return checker.list_item();

        if (!stream.opens_a_declaration(position)) return checker.style_rule();
        if (!checker.context().declares()) checker.fault(position);

        checker.declaration();
    }

    fn list_item(checker: *Checker) void {
        assert(checker.context() == .list);
        assert(checker.position < checker.stream.count());

        const stream = checker.stream;
        const colon = stream.kind_at(stream.next(checker.position + 1));
        const named = stream.raw[checker.position] == .identifier and colon == .colon;
        const declares = named or stream.opens_a_declaration(checker.position);

        if (declares) return checker.declaration();

        checker.style_rule();
    }

    fn declaration(checker: *Checker) void {
        assert(checker.stream.raw[checker.position] == .identifier);
        assert(checker.position < checker.stream.count());

        const stream = checker.stream;
        const custom = stream.is_custom(checker.position);
        const start = stream.next(checker.position + 1) + 1;

        const extent = stream.extent(start, .{
            .brace_close = true,
            .brace_open = !custom,
            .semicolon = true,
        });

        checker.position = extent.end;

        if (checker.ended(extent)) return;

        const range: Range = .{ .end = extent.end, .start = start };

        if (prelude.value_error(stream, range)) |position| checker.fault(position);

        switch (stream.kind_at(extent.end) orelse return) {
            .brace_open => {
                checker.fault(extent.end);
                checker.enter(.other);
            },
            .semicolon => checker.position += 1,
            else => {},
        }
    }

    fn style_rule(checker: *Checker) void {
        assert(checker.position < checker.stream.count());

        const stream = checker.stream;
        const nested = checker.depth > 0 or checker.context() == .list;

        const extent = stream.extent(checker.position, .{
            .brace_close = nested,
            .brace_open = true,
            .semicolon = nested,
        });

        const range: Range = .{ .end = extent.end, .start = checker.position };

        checker.position = extent.end;

        if (checker.ended(extent)) return;

        const fault_position = selector_error(stream, .{
            .range = range,
            .relative = checker.context().relates(),
        });

        if (checker.context() == .sheet) checker.start_rules();

        if (fault_position) |position| {
            checker.fault(position);
        } else {
            if (stream.kind_at(extent.end) != .brace_open) {
                const closed = stream.kind_at(extent.end) == .semicolon;

                checker.fault_expected(extent.end, if (closed) null else .brace_open);
            }
        }

        checker.finish(.style);
    }

    fn keyframe(checker: *Checker) void {
        assert(checker.context() == .keyframes);
        assert(checker.position < checker.stream.count());

        const extent = checker.stream.extent(checker.position, .{
            .brace_close = true,
            .brace_open = true,
            .semicolon = true,
        });

        const range: Range = .{ .end = extent.end, .start = checker.position };

        checker.position = extent.end;

        if (checker.ended(extent)) return;
        if (checker.stream.unmatched(range)) |position| checker.fault(position);

        checker.finish(.other);
    }

    fn unknown_item(checker: *Checker) void {
        assert(checker.context() == .unknown);
        assert(checker.position < checker.stream.count());

        const stream = checker.stream;
        const start = checker.position;

        const extent = stream.extent(start, .{
            .brace_close = true,
            .brace_open = true,
            .semicolon = true,
        });

        checker.position = extent.end;

        if (checker.ended(extent)) return;

        const range: Range = .{ .end = extent.end, .start = start };

        if (stream.unmatched(range)) |position| {
            checker.fault(position);
        } else {
            const held = stream.raw[start..extent.end];
            const declares = std.mem.findAny(Kind, held, &.{ .colon, .colon_colon }) != null;
            const blocked = stream.kind_at(extent.end) == .brace_open;
            const valid = blocked or declares;

            if (!valid) checker.fault(extent.end);
        }

        checker.finish(.unknown);
    }

    fn at_rule(checker: *Checker) void {
        assert(checker.stream.at_named(checker.position));

        const stream = checker.stream;
        const mark = checker.position;
        const rule = if (checker.context() == .unknown) .unknown else rule_of(stream, mark + 1);
        const start = mark + 2;

        const extent = stream.extent(start, .{
            .brace_close = checker.depth > 0,
            .brace_open = true,
            .semicolon = true,
        });

        checker.position = extent.end;

        if (checker.ended(extent)) return;

        const blocked = stream.kind_at(extent.end) == .brace_open;

        checker.place(mark, .{ .blocked = blocked, .rule = rule });

        const range: Range = .{ .end = extent.end, .start = start };

        const fault_position = switch (rule) {
            .charset => prelude.charset_error(stream, range),
            .container => query_error(stream, range, .container),
            .group, .other, .unknown => stream.unmatched(range),
            .import => prelude.import_error(stream, range),
            .keyframes => prelude.keyframes_error(stream, range),
            .layer => prelude.layer_error(stream, range, blocked),
            .media => query_error(stream, range, .media),
            .namespace => prelude.namespace_error(stream, range),
            .supports => prelude.supports_error(stream, range),
        };

        if (fault_position) |position| checker.fault(position);

        const wanted: ?Kind = switch (rule) {
            .charset, .import, .namespace => if (blocked) .semicolon else null,
            .container, .group, .keyframes, .media, .supports => if (blocked) null else .brace_open,
            .layer, .other, .unknown => null,
        };

        if (wanted) |kind| checker.fault_expected(extent.end, kind);

        checker.finish(switch (rule) {
            .container, .group, .layer, .media, .supports => switch (checker.context()) {
                .list, .other, .style => .style,
                .group, .keyframes, .sheet, .unknown => .group,
            },
            .keyframes => .keyframes,
            .charset, .import, .namespace, .other => .other,
            .unknown => .unknown,
        });
    }

    fn place(checker: *Checker, mark: u32, held: Placed) void {
        assert(checker.stream.raw[mark] == .at);
        assert(mark < checker.position);

        const top = checker.context() == .sheet;

        switch (held.rule) {
            .charset => {},
            .import => {
                const misplaced = !top or checker.imports_closed;

                if (misplaced) checker.fault(mark);
            },
            .namespace => {
                if (!top) return;
                if (checker.rules_started) checker.fault(mark);

                checker.imports_closed = true;
            },
            else => {
                const started = top and held.blocked;

                if (started) checker.start_rules();
            },
        }
    }

    fn start_rules(checker: *Checker) void {
        assert(checker.context() == .sheet);
        assert(checker.depth == 0);

        checker.imports_closed = true;
        checker.rules_started = true;
    }

    fn finish(checker: *Checker, entered: Context) void {
        assert(checker.position <= checker.stream.count());
        assert(entered != .sheet);

        switch (checker.stream.kind_at(checker.position) orelse return) {
            .brace_open => checker.enter(entered),
            .semicolon => checker.position += 1,
            else => {},
        }
    }

    fn enter(checker: *Checker, entered: Context) void {
        assert(checker.stream.raw[checker.position] == .brace_open);
        assert(entered != .sheet);

        checker.position += 1;

        if (checker.depth + 1 == depth_max) {
            checker.outcome = .too_deep;
            checker.position = checker.stream.count();

            return;
        }

        checker.depth += 1;
        checker.contexts[checker.depth] = entered;
    }

    fn ended(checker: *Checker, extent: Stream.Extent) bool {
        assert(extent.end <= checker.stream.count());

        if (extent.deep) {
            checker.outcome = .too_deep;

            return true;
        }

        const closer = extent.closer orelse return false;

        assert(extent.end == checker.stream.count());

        checker.fault_expected(extent.end, closer);

        return true;
    }

    fn fault(checker: *Checker, position: u32) void {
        assert(position <= checker.stream.count());

        const expected_none: ?Kind = null;

        checker.fault_expected(position, expected_none);
    }

    fn fault_expected(checker: *Checker, position: u32, expected: ?Kind) void {
        assert(position <= checker.stream.count());
        if (expected) |kind| assert(kind.is_token());

        if (checker.fault_last == position) return;

        checker.fault_last = position;

        const stream = checker.stream;
        const ended_offset: u32 = @intCast(stream.source.len);
        const held = position < stream.count();

        if (held) {
            checker.tokens_check(position + 1);

            if (!token_valid(stream, position)) return;
        } else {
            checker.tokens_check(position);
        }

        checker.push(.{
            .expected = if (expected) |kind| kind.to_u16() else null,
            .found = if (held) stream.raw[position].to_u16() else null,
            .kind = .unexpected_token,
            .span = if (held)
                stream.tokens[position].span()
            else
                .{ .length = 0, .offset = ended_offset },
        });
    }

    fn push(checker: *Checker, diagnostic: Diagnostic) void {
        assert(diagnostic.span.end() <= checker.stream.source.len);
        assert(diagnostic.kind == .unexpected_token);

        checker.tree.push_diagnostic(diagnostic) catch |err| switch (err) {
            error.Truncated => checker.outcome = .{ .truncated = .diagnostics },
        };
    }

    fn tokens_check(checker: *Checker, end: u32) void {
        assert(end <= checker.stream.count());
        assert(checker.tokens_checked <= checker.stream.count());

        const stream = checker.stream;
        if (end <= checker.tokens_checked) return;

        for (checker.tokens_checked..end) |index| {
            const position: u32 = @intCast(index);
            if (token_valid(stream, position)) continue;

            checker.push(.{
                .expected = null,
                .found = stream.raw[position].to_u16(),
                .kind = .unexpected_token,
                .span = stream.tokens[position].span(),
            });
        }

        checker.tokens_checked = end;
    }
};

const rules = [_]struct { name: []const u8, rule: Rule }{
    .{ .name = "-moz-document", .rule = .group },
    .{ .name = "charset", .rule = .charset },
    .{ .name = "color-profile", .rule = .other },
    .{ .name = "container", .rule = .container },
    .{ .name = "counter-style", .rule = .other },
    .{ .name = "custom-media", .rule = .other },
    .{ .name = "custom-selector", .rule = .other },
    .{ .name = "font-face", .rule = .other },
    .{ .name = "font-feature-values", .rule = .other },
    .{ .name = "font-palette-values", .rule = .other },
    .{ .name = "import", .rule = .import },
    .{ .name = "layer", .rule = .layer },
    .{ .name = "media", .rule = .media },
    .{ .name = "namespace", .rule = .namespace },
    .{ .name = "nest", .rule = .other },
    .{ .name = "page", .rule = .other },
    .{ .name = "position-try", .rule = .other },
    .{ .name = "property", .rule = .other },
    .{ .name = "scope", .rule = .other },
    .{ .name = "starting-style", .rule = .group },
    .{ .name = "supports", .rule = .supports },
    .{ .name = "view-transition", .rule = .other },
    .{ .name = "viewport", .rule = .other },
};

const depth_max: u32 = expression.nest_depth_max;

pub fn check(stream: *const Stream, tree: *Tree, declarations: bool) Structure {
    assert(stream.raw.len == stream.tokens.len);
    assert(stream.source.len <= std.math.maxInt(u32));

    var checker: Checker = .{
        .contexts = undefined,
        .depth = 0,
        .fault_last = null,
        .imports_closed = false,
        .outcome = .complete,
        .position = 0,
        .rules_started = false,
        .stream = stream,
        .tokens_checked = 0,
        .tree = tree,
    };

    checker.contexts[0] = if (declarations) .list else .sheet;
    checker.run();
    checker.tokens_check(stream.count());

    return checker.outcome;
}

fn rule_of(stream: *const Stream, name: u32) Rule {
    assert(stream.raw[name] == .identifier);
    assert(name > 0);

    for (rules) |held| {
        if (stream.names(name, held.name)) return held.rule;
    }

    return if (expression.names_keyframes(stream.text_at(name))) .keyframes else .unknown;
}

fn token_valid(stream: *const Stream, position: u32) bool {
    assert(position < stream.count());

    const token = stream.tokens[position];

    assert(token.length > 0);

    const text = token.text(stream.source);

    return switch (stream.raw[position]) {
        .comment => comment_terminated(text),
        .text => string_terminated(text),
        .url => url_body_valid(stream.source, .{ .end = token.end(), .start = token.offset }),
        else => true,
    };
}

fn comment_terminated(text: []const u8) bool {
    assert(text.len >= 2);

    if (scan.front_matter_end(text, 0) != null) return true;

    assert(std.mem.startsWith(u8, text, "/*"));

    if (text.len < 4) return false;
    return std.mem.endsWith(u8, text, "*/");
}

fn string_terminated(text: []const u8) bool {
    assert(text.len > 0);
    assert(text[0] == '"' or text[0] == '\'');

    if (text.len < 2) return false;
    if (text[text.len - 1] != text[0]) return false;

    var cursor: usize = text.len - 1;
    var escapes: usize = 0;

    while (cursor > 1) : (cursor -= 1) {
        if (text[cursor - 1] != '\\') break;

        escapes += 1;
    }

    assert(escapes < text.len);

    return escapes % 2 == 0;
}
