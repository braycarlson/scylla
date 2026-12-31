const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const escape = @import("escape.zig");
const recovery = @import("recovery.zig");
const Tree = TreeType(Kind);

const Part = enum {
    bytes,
    template,
    text,
};

const RunBoundary = struct {
    index_next: u32,
    run_end: u32,
};

const RunState = struct {
    active: bool,
    bad_escape: ?Span,
    bad_escape_kind: Kind,
    bad_non_ascii: ?Span,
    end: u32,
    has_bytes: bool,
    has_template: bool,
    has_text: bool,
    kind_first: Part,
    mixed_start: ?u32,
    run_start_last: u32,
    start: u32,

    const empty: RunState = .{
        .active = false,
        .bad_escape = null,
        .bad_escape_kind = .string_plain,
        .bad_non_ascii = null,
        .end = 0,
        .has_bytes = false,
        .has_template = false,
        .has_text = false,
        .kind_first = .text,
        .mixed_start = null,
        .run_start_last = 0,
        .start = 0,
    };

    fn add(run: *RunState, part: Part, span: Span) void {
        assert(span.length <= std.math.maxInt(u32) - span.offset);

        if (!run.active) {
            run.active = true;
            run.kind_first = part;
            run.run_start_last = span.offset;
            run.start = span.offset;
        } else if (run.mixed_start == null) {
            const same_side = (part == .template) == (run.kind_first == .template);

            if (same_side) {
                run.run_start_last = span.offset;
            } else {
                run.mixed_start = run.run_start_last;
            }
        } else {}

        run.end = span.end();

        switch (part) {
            .bytes => run.has_bytes = true,
            .template => run.has_template = true,
            .text => run.has_text = true,
        }

        assert(run.active);
        assert(run.end >= run.start);
    }
};

const LiteralLevel = struct {
    bad_middle: bool,
    fields: u32,
    raw: bool,
    run: RunState,

    const empty: LiteralLevel = .{
        .bad_middle = false,
        .fields = 0,
        .raw = false,
        .run = .empty,
    };
};

const Checker = struct {
    outcome: *Structure,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
    version: PythonVersion,

    fn count(checker: *const Checker) u32 {
        assert(checker.raw.len <= std.math.maxInt(u32));
        assert(checker.tokens.len == checker.raw.len);

        return @intCast(checker.raw.len);
    }

    fn record_literal_span(checker: *Checker, kind: Kind, span: Span) void {
        assert(kind.is_token());
        assert(span.end() <= checker.source.len);

        const detail: u8 = if (checker.version == .py38) recovery.detail_ast_38 else 0;
        const pushed: Diagnostic = .{
            .detail = detail,
            .expected = null,
            .found = kind.to_u16(),
            .kind = .unexpected_token,
            .span = span,
        };

        for (checker.tree.diagnostics.slice()) |*existing| {
            if (checker.version == .py314) {
                if (existing.detail == recovery.detail_juxta_314) {
                    if (existing.span.offset >= pushed.span.end()) return;
                }
            }

            if (existing.span.offset != pushed.span.offset) continue;

            const existing_ast = existing.detail == recovery.detail_ast_38;
            const pushed_ast = pushed.detail == recovery.detail_ast_38;

            if (existing_ast) {
                if (!pushed_ast) {
                    existing.* = pushed;

                    return;
                }
            } else if (pushed_ast) {
                return;
            } else {}

            if (pushed.span.length > existing.span.length) existing.* = pushed;

            return;
        }

        checker.tree.push_diagnostic(pushed) catch |err| switch (err) {
            error.Truncated => {
                if (checker.outcome.* == .complete) {
                    checker.outcome.* = .{ .truncated = .diagnostics };
                }
            },
        };
    }

    fn step(
        checker: *Checker,
        levels: *[literal_depth_max]LiteralLevel,
        depth: *u32,
        kind: Kind,
        token: Token,
        index: u32,
    ) void {
        assert(index < checker.count());
        assert(token.end() <= checker.source.len);

        const slot: u32 = @min(depth.*, literal_depth_max - 1);
        const text = token.text(checker.source);

        switch (kind) {
            .comment => {},
            .f_string_start => checker.step_f_string_start(levels, depth, token, text),
            .f_string_end => checker.step_f_string_end(levels, depth, token, index),
            .f_string_middle => {
                checker.flush_run(&levels[slot].run, index);

                if (depth.* == 0) return;

                if (levels[slot].raw) {
                    const check_raw = checker.version == .py312 and levels[slot].fields > 0;
                    if (!check_raw) return;
                }

                if (escape.invalid_for(text, true, checker.version) != null) {
                    levels[slot].bad_middle = true;
                }
            },
            .string_bytes, .string_plain => {
                const part: Part = if (kind == .string_bytes) .bytes else .text;

                levels[slot].run.add(part, token.span());
                checker.check_string_fault(&levels[slot].run, kind, token);
            },
            else => {
                checker.flush_run(&levels[slot].run, index);

                if (depth.* > 0) {
                    if (kind == .brace_open) levels[slot].fields += 1;
                    if (kind == .brace_close) levels[slot].fields -|= 1;
                }
            },
        }
    }

    fn step_f_string_start(
        checker: *const Checker,
        levels: *[literal_depth_max]LiteralLevel,
        depth: *u32,
        token: Token,
        text: []const u8,
    ) void {
        assert(token.end() <= checker.source.len);
        assert(text.len == token.length);

        const slot: u32 = @min(depth.*, literal_depth_max - 1);
        const template = std.mem.findAny(u8, text, "Tt") != null;
        const part: Part = if (template) .template else .text;
        const raw = std.mem.findAny(u8, text, "Rr") != null;

        levels[slot].run.add(part, token.span());
        depth.* += 1;

        const inner: u32 = @min(depth.*, literal_depth_max - 1);

        levels[inner] = .{ .bad_middle = false, .fields = 0, .raw = raw, .run = .empty };
    }

    fn step_f_string_end(
        checker: *Checker,
        levels: *[literal_depth_max]LiteralLevel,
        depth: *u32,
        token: Token,
        index: u32,
    ) void {
        assert(index < checker.count());
        assert(token.end() <= checker.source.len);

        const slot: u32 = @min(depth.*, literal_depth_max - 1);
        const ended_bad = levels[slot].bad_middle;

        checker.flush_run(&levels[slot].run, index);
        depth.* -|= 1;

        const outer: u32 = @min(depth.*, literal_depth_max - 1);

        levels[outer].run.end = token.end();

        if (ended_bad) {
            if (levels[outer].run.bad_escape == null) {
                levels[outer].run.bad_escape = token.span();
                levels[outer].run.bad_escape_kind = .f_string_end;
            }
        }
    }

    fn check_string_fault(
        checker: *const Checker,
        state: *RunState,
        kind: Kind,
        token: Token,
    ) void {
        assert(kind == .string_bytes or kind == .string_plain);
        assert(token.end() <= checker.source.len);

        const fault = escape.literal_fault_for(
            token.text(checker.source),
            checker.version,
        ) orelse return;

        switch (fault) {
            .non_ascii_bytes => {
                if (state.bad_non_ascii == null) state.bad_non_ascii = token.span();
            },
            .escape => {
                if (state.bad_escape == null) {
                    state.bad_escape = token.span();
                    state.bad_escape_kind = kind;
                }
            },
        }
    }

    fn flush_run(checker: *Checker, state: *RunState, index_next: u32) void {
        assert(index_next <= checker.count());
        assert(checker.tokens.len == checker.raw.len);

        if (!state.active) return;

        const held = state.*;
        state.* = .empty;

        if (held.bad_non_ascii) |span| {
            const target: Span = switch (checker.version) {
                .py38 => .{ .offset = span.offset, .length = 0 },
                .py39, .py310 => .{ .offset = span.end(), .length = 0 },
                else => span,
            };

            checker.record_literal_span(.string_bytes, target);

            return;
        }

        if (held.bad_escape) |span| {
            const target: Span = if (checker.version == .py38)
                .{ .offset = held.start, .length = 0 }
            else if (checker.version.at_least(.py312))
                span
            else
                checker.after_run_span(.{ .index_next = index_next, .run_end = held.end });

            checker.record_literal_span(held.bad_escape_kind, target);

            return;
        }

        const mixed_template = checker.version.at_least(.py314) and held.has_template and
            (held.has_text or held.has_bytes);

        if (mixed_template) {
            const mix_start = held.mixed_start orelse held.start;

            checker.record_literal_span(
                .f_string_start,
                .between(.{ .start = mix_start, .stop = held.end }),
            );

            return;
        }

        if (held.has_bytes) {
            if (held.has_text) {
                const target: Span = if (checker.version == .py38)
                    .{ .offset = held.start, .length = 0 }
                else
                    checker.after_run_span(.{ .index_next = index_next, .run_end = held.end });

                checker.record_literal_span(.string_plain, target);
            }
        }
    }

    fn after_run_span(checker: *const Checker, boundary: RunBoundary) Span {
        assert(boundary.index_next <= checker.count());
        assert(boundary.run_end <= checker.source.len);

        if (boundary.index_next >= checker.count()) {
            return .{ .offset = boundary.run_end, .length = 0 };
        }

        const token = checker.tokens[boundary.index_next];

        if (checker.raw[boundary.index_next] == .newline) {
            if (boundary.index_next > 0) {
                if (checker.raw[boundary.index_next - 1] == .comment) {
                    const comment = checker.tokens[boundary.index_next - 1];

                    if (comment.end() == token.offset) {
                        const stop = if (checker.version.at_least(.py312))
                            token.end()
                        else
                            comment.end();

                        return .between(.{ .start = comment.offset, .stop = stop });
                    }
                }
            }
        }

        return token.span();
    }
};

pub const JuxtaLiteralFault = union(enum) {
    deferred,
    span_314: Span,
};

const JuxtaScan = struct {
    fstr_depth: u32 = 0,
    has_bytes: bool = false,
    has_template: bool = false,
    has_text: bool = false,

    fn reset_run(scan: *JuxtaScan) void {
        assert(scan.fstr_depth == 0);

        scan.has_bytes = false;
        scan.has_template = false;
        scan.has_text = false;
    }

    fn is_mixed(scan: *const JuxtaScan, version: PythonVersion) bool {
        assert(@backingInt(version) >= @backingInt(PythonVersion.py38));

        if (scan.has_bytes) {
            if (scan.has_text) return true;
        }

        if (version.at_least(.py314)) {
            if (scan.has_template) return scan.has_text or scan.has_bytes;
        }

        return false;
    }
};

const literal_depth_max: u32 = 160;

pub fn check(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    version: PythonVersion,
    tree: *Tree,
    outcome: *Structure,
) void {
    assert(tokens.len == raw.len);
    assert(source.len <= std.math.maxInt(u32));

    var checker: Checker = .{
        .outcome = outcome,
        .raw = raw,
        .source = source,
        .tokens = tokens,
        .tree = tree,
        .version = version,
    };
    var levels: [literal_depth_max]LiteralLevel = @splat(.empty);
    var depth: u32 = 0;

    for (raw, tokens, 0..) |kind, token, index| {
        checker.step(&levels, &depth, kind, token, @intCast(index));
    }

    const top: u32 = @min(depth, literal_depth_max - 1);

    checker.flush_run(&levels[top].run, checker.count());
}

pub fn juxta_literal_fault(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { end: u32, start: u32 },
    version: PythonVersion,
) ?JuxtaLiteralFault {
    assert(tokens.len == raw.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= raw.len);

    if (bounds.start >= bounds.end) return null;

    if (juxta_single_escape_314(
        source,
        tokens,
        raw,
        .{ .end = bounds.end, .start = bounds.start },
        version,
    )) |span| {
        return .{ .span_314 = span };
    }

    var scan: JuxtaScan = .{};

    for (bounds.start..bounds.end) |index| {
        const kind = raw[index];
        const token = tokens[index];

        switch (kind) {
            .comment => continue,
            .f_string_start => {
                if (scan.fstr_depth == 0) {
                    const text = token.text(source);
                    const template = std.mem.findAny(u8, text, "Tt") != null;

                    if (template) scan.has_template = true else scan.has_text = true;
                    if (scan.is_mixed(version)) return .deferred;
                }

                scan.fstr_depth += 1;
            },
            .f_string_end => scan.fstr_depth -|= 1,
            .string_bytes, .string_plain => {
                if (escape.literal_fault_for(token.text(source), version) != null) {
                    return .deferred;
                }

                if (scan.fstr_depth == 0) {
                    if (kind == .string_bytes) scan.has_bytes = true else scan.has_text = true;
                    if (scan.is_mixed(version)) return .deferred;
                }
            },
            .number_integer => {
                if (scan.fstr_depth == 0) scan.reset_run();
                if (exceeds_decimal_digits(token.text(source))) return .deferred;
            },
            else => {
                if (scan.fstr_depth == 0) scan.reset_run();
            },
        }
    }

    return null;
}

pub fn has_unclosed_fstring_in(raw: []const Kind, bounds: struct { end: u32, start: u32 }) bool {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= raw.len);

    var fstr_depth: u32 = 0;
    var field_depth: [literal_depth_max]u32 = @splat(0);

    for (bounds.start..bounds.end) |index| {
        switch (raw[index]) {
            .f_string_start => {
                if (fstr_depth < literal_depth_max) field_depth[fstr_depth] = 0;

                fstr_depth += 1;
            },
            .f_string_end => {
                if (fstr_depth == 0) continue;

                fstr_depth -= 1;

                if (fstr_depth < literal_depth_max) {
                    if (field_depth[fstr_depth] > 0) return true;
                }
            },
            .brace_open => {
                if (fstr_depth > 0) {
                    if (fstr_depth <= literal_depth_max) field_depth[fstr_depth - 1] += 1;
                }
            },
            .brace_close => {
                if (fstr_depth > 0) {
                    if (fstr_depth <= literal_depth_max) field_depth[fstr_depth - 1] -|= 1;
                }
            },
            else => {},
        }
    }

    return fstr_depth > 0;
}

fn juxta_single_escape_314(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { end: u32, start: u32 },
    version: PythonVersion,
) ?Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(bounds.start < bounds.end);
    assert(bounds.end <= raw.len);

    if (version != .py314) return null;

    const kind = raw[bounds.start];
    const is_string = kind == .string_plain or kind == .string_bytes;
    if (!is_string) return null;

    var next = bounds.start + 1;

    while (next < bounds.end) : (next += 1) {
        if (raw[next] != .comment) break;
    }

    if (next < bounds.end) {
        const kind_next = raw[next];
        const continues = kind_next == .string_plain or kind_next == .string_bytes or
            kind_next == .f_string_start;
        if (continues) return null;
    }

    const fault = escape.literal_fault_for(
        tokens[bounds.start].text(source),
        version,
    ) orelse return null;

    if (fault != .escape) return null;

    if (next < tokens.len) return .{ .offset = tokens[next].offset, .length = 0 };
    return .{ .offset = tokens[bounds.start].end(), .length = 0 };
}

pub fn exceeds_decimal_digits(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len <= 4300) return false;

    if (text.len >= 2) {
        if (text[0] == '0') {
            switch (text[1]) {
                'b', 'B', 'o', 'O', 'x', 'X' => return false,
                else => {},
            }
        }
    }

    var digits: u32 = 0;

    for (text) |byte| {
        if (byte == '_') continue;
        if (!std.ascii.isDigit(byte)) return false;

        digits += 1;
    }

    return digits > 4300;
}
