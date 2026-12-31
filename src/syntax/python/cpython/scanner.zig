const std = @import("std");
const assert = std.debug.assert;
const literal = @import("literal.zig");
const raise = @import("raise.zig");
const Body = literal.Body;

pub const Scanner = struct {
    body: Body,
    cursor: u32,
    level: u8,
    phase: Phase,
    source: []const u8,

    pub fn next(scanner: *Scanner) Event {
        assert(scanner.body.is_format);
        assert(scanner.cursor <= scanner.body.end);

        const steps_max = (scanner.body.end - scanner.cursor + 1) * phases_max;

        for (0..steps_max) |_| {
            const event = switch (scanner.phase) {
                .boundary => scanner.boundary(),
                .closing => scanner.closing(),
                .literal => scanner.text_part(),
                .tail => scanner.tail(),
            };

            if (event) |found| return found;
        }

        unreachable;
    }

    pub fn of(source: []const u8, body: Body) Scanner {
        assert(body.is_format);
        assert(body.end <= source.len);

        return .{
            .body = body,
            .cursor = body.start,
            .level = 0,
            .phase = .literal,
            .source = source,
        };
    }

    fn boundary(scanner: *Scanner) ?Event {
        const end = scanner.body.end;
        const is_end = scanner.cursor >= end or scanner.source[scanner.cursor] == '}';

        if (!is_end) return scanner.field();

        if (scanner.level == 0) {
            if (scanner.cursor + 1 < end) return fail("f-string: unexpected end of string");

            return .finished;
        }

        if (scanner.cursor >= end) return fail_end();

        scanner.level -= 1;
        scanner.phase = .closing;

        return null;
    }

    fn closing(scanner: *Scanner) ?Event {
        const is_open = scanner.cursor >= scanner.body.end or
            scanner.source[scanner.cursor] != '}';

        if (is_open) return fail_end();

        scanner.cursor += 1;
        scanner.phase = .literal;

        return null;
    }

    fn field(scanner: *Scanner) Event {
        const end = scanner.body.end;
        const start = scanner.cursor;
        var scan: Scan = .{};

        assert(scanner.source[start] == '{');

        if (scanner.level >= levels_max) return fail("f-string: expressions nested too deeply");

        scanner.cursor += 1;

        for (scanner.cursor..end + 1) |_| {
            if (scanner.cursor >= end) break;

            switch (scanner.field_byte(&scan)) {
                .advance => scanner.cursor += 1,
                .ends => break,
                .failed => |message| return .{ .failed = message },
            }
        }

        if (scan.quote != 0) return fail("f-string: unterminated string");

        if (scan.depth != 0) {
            return .{ .failed = .{
                .characters = .{ scan.openings[scan.depth - 1], 0 },
                .format = "f-string: unmatched '%c'",
            } };
        }

        if (scanner.cursor >= end) return fail_end();

        scanner.phase = .tail;

        return .{ .field = .{ .end = scanner.cursor, .start = start } };
    }

    fn field_byte(scanner: *Scanner, scan: *Scan) Step {
        const byte = scanner.source[scanner.cursor];

        if (byte == '\\') {
            return .{ .failed = .{
                .format = "f-string expression part cannot include a backslash",
            } };
        }

        if (scan.quote != 0) {
            const closes_literal = byte == scan.quote and
                scanner.quote_size() >= scan.quote_size;

            if (closes_literal) {
                scanner.cursor += scan.quote_size - 1;
                scan.quote = 0;
            }

            return .advance;
        }

        switch (byte) {
            '!', ':', '<', '=', '>' => if (scan.depth == 0) return scanner.operator(),
            '"', '\'' => {
                scan.quote = byte;
                scan.quote_size = scanner.quote_size();
                scanner.cursor += scan.quote_size - 1;
            },
            '#' => {
                return .{ .failed = .{
                    .format = "f-string expression part cannot include '#'",
                } };
            },
            '(', '[', '{' => return scan.open(byte),
            ')', ']', '}' => return scan.close(byte),
            else => {},
        }

        return .advance;
    }

    fn operator(scanner: *Scanner) Step {
        const byte = scanner.source[scanner.cursor];
        const has_next = scanner.cursor + 1 < scanner.body.end;
        const is_comparison = byte != ':' and
            has_next and scanner.source[scanner.cursor + 1] == '=';

        if (is_comparison) {
            scanner.cursor += 1;

            return .advance;
        }

        const is_relational = byte == '<' or byte == '>';
        return if (is_relational) .advance else .ends;
    }

    fn quote_size(scanner: *const Scanner) u8 {
        const quote = scanner.source[scanner.cursor];

        assert(quote == '"' or quote == '\'');

        if (scanner.cursor + 2 >= scanner.body.end) return 1;

        const rest = scanner.source[scanner.cursor + 1 ..][0..2];
        const is_triple = rest[0] == quote and rest[1] == quote;
        return if (is_triple) 3 else 1;
    }

    fn tail(scanner: *Scanner) ?Event {
        const end = scanner.body.end;
        const source = scanner.source;

        assert(scanner.cursor < end);

        if (source[scanner.cursor] == '=') {
            scanner.cursor += 1;

            for (scanner.cursor..end) |_| {
                if (!std.ascii.isWhitespace(source[scanner.cursor])) break;

                scanner.cursor += 1;
            }

            if (scanner.cursor >= end) return fail_end();
        }

        if (source[scanner.cursor] == '!') {
            scanner.cursor += 1;

            if (scanner.cursor >= end) return fail_end();

            const conversion = source[scanner.cursor];
            const is_known = conversion == 'a' or conversion == 'r' or conversion == 's';

            scanner.cursor += 1;

            if (!is_known) return fail(conversion_format);
        }

        if (scanner.cursor >= end) return fail_end();

        if (source[scanner.cursor] != ':') {
            scanner.phase = .closing;

            return null;
        }

        scanner.cursor += 1;

        if (scanner.cursor >= end) return fail_end();

        scanner.level += 1;
        scanner.phase = .literal;

        return null;
    }

    fn text_part(scanner: *Scanner) ?Event {
        const limit = scanner.body.end;
        const source = scanner.source;
        const start = scanner.cursor;
        var is_doubled = false;
        var offset = start;

        for (start..limit + 1) |_| {
            if (offset >= limit) break;

            var byte = source[offset];

            offset += 1;

            const is_escape = byte == '\\' and !scanner.body.is_raw and offset < limit;

            if (is_escape) {
                byte = source[offset];
                offset += 1;

                if (byte == 'N') offset = name_end(source, .{ .end = limit, .start = offset });
            }

            const is_text = byte != '{' and byte != '}';
            if (is_text) continue;

            if (scanner.level == 0) {
                is_doubled = offset < limit and source[offset] == byte;

                if (is_doubled) break;
                if (byte == '}') return fail("f-string: single '}' is not allowed");
            }

            offset -= 1;

            break;
        }

        scanner.cursor = offset + @intFromBool(is_doubled);
        scanner.phase = if (is_doubled) .literal else .boundary;

        if (offset == start) return null;

        return .{ .text = .{ .end = offset, .start = start } };
    }
};

pub const Event = union(enum) {
    failed: raise.Message,
    field: Bounds,
    finished,
    text: Bounds,
};

pub const Bounds = struct {
    end: u32,
    start: u32,
};

const Phase = enum {
    boundary,
    closing,
    literal,
    tail,
};

const Scan = struct {
    depth: u32 = 0,
    openings: [depth_max]u8 = undefined,
    quote: u8 = 0,
    quote_size: u8 = 0,

    fn close(scan: *Scan, byte: u8) Step {
        assert(byte == ')' or byte == ']' or byte == '}');

        if (scan.depth == 0) {
            if (byte == '}') return .ends;

            return .{ .failed = .{
                .characters = .{ byte, 0 },
                .format = "f-string: unmatched '%c'",
            } };
        }

        scan.depth -= 1;

        const opening = scan.openings[scan.depth];
        const is_match = switch (opening) {
            '(' => byte == ')',
            '[' => byte == ']',
            '{' => byte == '}',
            else => unreachable,
        };

        if (is_match) return .advance;

        return .{ .failed = .{
            .characters = .{ byte, opening },
            .format = "f-string: closing parenthesis '%c' " ++
                "does not match opening parenthesis '%c'",
        } };
    }

    fn open(scan: *Scan, byte: u8) Step {
        assert(byte == '(' or byte == '[' or byte == '{');

        if (scan.depth >= depth_max) {
            return .{ .failed = .{ .format = "f-string: too many nested parenthesis" } };
        }

        scan.openings[scan.depth] = byte;
        scan.depth += 1;

        return .advance;
    }
};

const Step = union(enum) {
    advance,
    ends,
    failed: raise.Message,
};

const conversion_format = "f-string: invalid conversion character: expected 's', 'r', or 'a'";
const depth_max: u32 = 200;
const levels_max: u8 = 2;
const phases_max: u32 = 4;

fn fail(format: []const u8) Event {
    assert(format.len > 0);

    return .{ .failed = .{ .format = format } };
}

fn fail_end() Event {
    return fail("f-string: expecting '}'");
}

fn name_end(source: []const u8, bounds: Bounds) u32 {
    assert(bounds.end <= source.len);
    assert(bounds.start <= bounds.end);

    if (bounds.start == bounds.end) return bounds.start;
    if (source[bounds.start] != '{') return bounds.start + 1;

    const closing = std.mem.findScalarPos(u8, source[0..bounds.end], bounds.start + 1, '}');
    const end: u32 = if (closing) |position| @intCast(position + 1) else bounds.end;

    assert(end > bounds.start);

    return end;
}
