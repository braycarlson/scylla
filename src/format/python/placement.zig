const std = @import("std");
const assert = std.debug.assert;
const Edit = @import("rewrite.zig").Edit;
const Emitter = @import("../python.zig").Emitter;
const Extent = @import("fitting.zig").Extent;
const Kind = @import("../python.zig").Kind;
const Pair = @import("fitting.zig").Pair;
const Range = @import("../python.zig").Range;
const Rank = @import("rewrite.zig").Rank;
const Rewrite = @import("rewrite.zig").Rewrite;
const Tree = @import("../../syntax.zig").tree.TreeType(Kind);
const concat = @import("concat.zig");
const comments = @import("comment.zig");
const ends_operand = @import("../python.zig").ends_operand;
const fitting = @import("fitting.zig");
const head = @import("head.zig");
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_unary = @import("../python.zig").is_unary;
const ownership = @import("ownership.zig");
const pairs_targeted = @import("item.zig").pairs_targeted;
const patterns = @import("patterns.zig");
const power = @import("power.zig");
const slice = @import("slice.zig");
const stub = @import("stub.zig");
const suffix = @import("suffix.zig");

const Chain = struct {
    first: u32,
    fluent: bool,
    last: u32,
};

const Field = union(enum) {
    debugged,
    plain,
    specified: u32,
};

const Gap = struct {
    end: u32,
    next: ?u32,
    node: u32,
    previous: ?u32,
    start: u32,
};

const Gaps = struct {
    ended: bool,
    child_next: ?u32,
    node: u32,
    previous: ?u32,
    start: u32,
    tree: *const Tree,

    fn next(gaps: *Gaps) ?Gap {
        if (gaps.ended) return null;

        assert(gaps.node < gaps.tree.count());

        const child = gaps.child_next;
        const end = if (child) |held|
            gaps.tree.at(held).token_start
        else
            gaps.tree.at(gaps.node).token_end;

        assert(end >= gaps.start);

        const gap: Gap = .{
            .end = end,
            .next = child,
            .node = gaps.node,
            .previous = gaps.previous,
            .start = gaps.start,
        };

        if (child) |held| {
            gaps.child_next = gaps.tree.sibling_next_of(held);
            gaps.previous = held;
            gaps.start = gaps.tree.at(held).token_end;
        } else {
            gaps.ended = true;
        }

        return gap;
    }
};

const Line = struct {
    awaited: bool,
    cased: bool,
    commented: bool,
    end: u32,
    first: u32,
    floated: ?u32,
    itemed: bool,
    node: ?u32,
    paired: bool,
    skipped: bool,
    targeted: bool,
    unfolded: bool,
    unsettled: bool,

    fn of(first: u32) Line {
        assert(first < std.math.maxInt(u32));

        return .{
            .awaited = false,
            .cased = false,
            .commented = false,
            .end = first,
            .first = first,
            .floated = null,
            .itemed = false,
            .node = null,
            .paired = false,
            .skipped = false,
            .targeted = false,
            .unfolded = false,
            .unsettled = false,
        };
    }
};

const Memo = struct {
    broken: u32,
    comment: u32,
    node: u32,
    trail: Trail,
};

const Run = struct {
    first: u32,
    last: u32,
    lined: bool,
    next: ?u32,
    previous: u32,
};

const Trail = struct {
    anchor: u32,
    header: ?u32,
    pair: ?Pair,
    sibling: ?u32,
};

const Enclose = struct {
    first: u32,
    value: u32,
};

const Land = struct {
    comment: u32,
    floats: bool,
    floor: u32,
};

const FloatTarget = struct {
    at: u32,
    comment: u32,
    operator: u32,
};

pub const Landing = struct {
    at: u32,
    floats: bool,
};

const NodeBound = struct {
    end: u32,
    node: u32,
};

pub const Split = struct {
    nested: u32,
    position: u32,
};

pub const TrailTarget = struct {
    comment: u32,
    node: u32,
    pair: ?Pair = null,
};

const TrailFrom = struct {
    comment: u32,
    floats: bool = false,
    floor: u32,
    node: u32,
    pair: ?Pair = null,
};

const TrailStart = struct {
    node: u32,
    pair: ?Pair = null,
};

pub const Placement = struct {
    chain: ?Chain,
    comment: u32,
    debugged: u32,
    emitter: *const Emitter,
    indent: u32,
    line: Line,
    memo: ?Memo,
    node: u32,
    number: u32,
    rewrite: *Rewrite,
    tree: *const Tree,
    unsettled: bool,
    wrapped: ?u32,

    pub fn init(emitter: *const Emitter, tree: *const Tree, rewrite: *Rewrite) Placement {
        assert(emitter.tokens.len == emitter.raw.len);
        assert(rewrite.edits.empty());

        return .{
            .chain = null,
            .comment = 0,
            .debugged = 0,
            .emitter = emitter,
            .indent = 0,
            .line = .of(0),
            .memo = null,
            .node = 0,
            .number = 0,
            .rewrite = rewrite,
            .tree = tree,
            .unsettled = false,
            .wrapped = null,
        };
    }

    pub fn place(placement: *Placement) error{Overflow}!void {
        const emitter = placement.emitter;
        const count: u32 = @intCast(emitter.tokens.len);
        var position: u32 = 0;

        for (0..count) |_| {
            if (position == count) break;

            const next = try placement.segment(position);

            assert(next > position);

            placement.indents(.{ .end = next, .start = position });

            position = next;
        }

        assert(position == count);
    }

    fn indents(placement: *Placement, range: Range) void {
        assert(range.start < range.end);
        assert(range.end <= placement.emitter.raw.len);

        for (placement.emitter.raw[range.start..range.end]) |kind| {
            if (kind == .indent) placement.indent += 1;
            if (kind == .dedent) placement.indent -= 1;
        }
    }

    fn segment(placement: *Placement, position: u32) error{Overflow}!u32 {
        const emitter = placement.emitter;

        assert(position < emitter.tokens.len);

        const kind = emitter.raw[position];
        const next = position + 1;

        assert(next <= emitter.tokens.len);

        if (is_layout(kind)) return next;

        if (kind == .comment) {
            const column = emitter.line_indent(emitter.tokens[position].offset);
            const resumes = emitter.pragma_at(position) == .format_off and
                comments.statement_pragma(emitter, .{ .column = column, .position = position });
            if (!resumes) return next;

            const resumed = emitter.format_off_end(position) + 1;

            assert(resumed >= next);

            return resumed;
        }

        placement.line = placement.line_at(position);

        const line = &placement.line;

        assert(line.end > position);

        const placed = line.awaited or line.cased or line.commented or line.itemed or line.paired;
        const stated = placed and !line.skipped;
        const targeted = line.targeted and !line.skipped;
        const range: Range = .{ .end = line.end, .start = position };

        placement.unsettled = placement.unsettled or (line.unsettled and stated) or targeted;

        if (stated) try placement.statement(range);
        if (!line.skipped) try placement.numbers(range);

        return line.end;
    }

    fn line_at(placement: *const Placement, position: u32) Line {
        const emitter = placement.emitter;

        assert(position < emitter.tokens.len);
        assert(!is_layout(emitter.raw[position]));

        const heading = emitter.raw[position] == .async_keyword;
        const headed = emitter.raw[position + @intFromBool(heading)] == .with_keyword;
        var depth: u32 = 0;
        var lambdaed = false;
        var line: Line = .of(position);
        var operand: ?Kind = null;
        var previous: ?Kind = null;

        line.cased = patterns.heads(emitter, position);
        line.itemed = headed and !emitter.python_version.at_least(.py39);

        line.targeted = headed and pairs_targeted(emitter, .{
            .first = position,
            .indent = placement.indent,
        });

        for (emitter.raw[position..]) |kind| {
            if (is_layout(kind)) break;
            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -= 1;

            if (kind == .paren_open) {
                line.awaited = line.awaited or previous == .await_keyword;
                line.paired = line.paired or previous == .paren_open or
                    (lambdaed and previous == .colon);
            }

            if (kind == .lambda_keyword) {
                line.paired = line.paired or previous == .from_keyword or
                    previous == .paren_open or previous == .yield_keyword;
                lambdaed = true;
            }

            const interrupted = previous == .comment and trails_operand(operand, kind);

            line.unsettled = line.unsettled or interrupted;
            previous = kind;

            if (kind != .comment) operand = kind;

            if (kind == .comment) {
                const pragma = emitter.pragma_at(line.end);
                const skipped = depth == 0 and (pragma == .format_skip or pragma == .format_off);

                line.commented = line.commented or depth > 0;
                line.skipped = line.skipped or skipped;
            }

            line.end += 1;
        }

        assert(line.end > position);

        return line;
    }

    fn statement(placement: *Placement, range: Range) error{Overflow}!void {
        assert(range.start < range.end);
        assert(range.end <= placement.emitter.tokens.len);

        const count = placement.tree.count();

        for (placement.node..count) |index| {
            const node: u32 = @intCast(index);
            const held = placement.tree.at(node);
            if (held.token_start >= range.end) break;

            placement.node = node + 1;

            if (held.token_start < range.start) continue;

            placement.line.node = placement.line.node orelse node;

            placement.comment_seek(.{ .end = range.end, .start = held.token_start });

            if (placement.comment >= @min(held.token_end, range.end)) {
                if (placement.line.awaited) try ownership.own_operand(placement, node);
                if (placement.line.cased) try patterns.own_bare(placement, node);
                if (placement.line.itemed) try ownership.own_item(placement, node);
                if (placement.line.paired) try ownership.own_bare(placement, node);

                continue;
            }

            try ownership.own(placement, node);
            try placement.node_place(.{ .end = range.end, .node = node });
        }
    }

    fn numbers(placement: *Placement, range: Range) error{Overflow}!void {
        assert(range.start < range.end);
        assert(range.end <= placement.emitter.tokens.len);

        if (!placement.numbered_within(range)) return;

        const tree = placement.tree;

        for (placement.number..tree.count()) |index| {
            const node: u32 = @intCast(index);
            const held = tree.at(node);
            if (held.token_start >= range.end) break;

            placement.number = node + 1;

            if (held.token_start < range.start) continue;
            if (held.token_start < placement.debugged) continue;

            if (placement.debugs(node)) {
                placement.debugged = held.token_end;

                continue;
            }

            const value = placement.number_of(node) orelse continue;

            try placement.wraps(.{ .end = placement.number_end(value), .start = value });
        }
    }

    fn numbered_within(placement: *const Placement, range: Range) bool {
        const emitter = placement.emitter;

        assert(range.start < range.end);
        assert(range.end <= emitter.raw.len);

        for (emitter.raw[range.start..range.end], range.start..) |kind, index| {
            if (!is_decimal(kind)) continue;

            const next = power.significant_after(emitter, @intCast(index)) orelse continue;
            if (emitter.raw[next] == .dot) return true;
        }

        return false;
    }

    pub fn debugs(placement: *const Placement, node: u32) bool {
        const tree = placement.tree;

        assert(node < tree.count());

        if (tree.kind_at(node) != .formatted_value) return false;

        const expression = tree.child_first_of(node) orelse return false;
        if (tree.kind_at(expression) != .constant) return false;
        return tree.child_first_of(expression) != null;
    }

    pub fn number_of(placement: *const Placement, node: u32) ?u32 {
        const tree = placement.tree;
        const emitter = placement.emitter;

        assert(node < tree.count());

        if (tree.kind_at(node) != .attribute) return null;

        const value = tree.child_first_of(node) orelse return null;
        if (tree.kind_at(value) != .constant) return null;

        const held = tree.at(value);
        if (held.token_end != held.token_start + 1) return null;
        if (!is_decimal(emitter.raw[held.token_start])) return null;

        const next = power.significant_after(emitter, held.token_start) orelse return null;
        if (emitter.raw[next] != .dot) return null;

        assert(held.token_start < next);

        return held.token_start;
    }

    pub fn number_end(placement: *const Placement, value: u32) u32 {
        const emitter = placement.emitter;

        assert(value + 1 < emitter.tokens.len);
        assert(is_decimal(emitter.raw[value]));

        const next = value + 1;
        const trailed = emitter.raw[next] == .comment and !emitter.heads_line(next);
        const end = if (trailed) next + 1 else next;

        assert(end < emitter.tokens.len);

        return end;
    }

    fn comment_seek(placement: *Placement, range: Range) void {
        assert(range.start <= range.end);
        assert(range.end <= placement.emitter.raw.len);

        placement.comment = @max(placement.comment, range.start);

        for (placement.comment..range.end) |_| {
            if (placement.emitter.raw[placement.comment] == .comment) break;

            placement.comment += 1;
        }

        assert(placement.comment >= range.start);
    }

    fn gaps_of(placement: *const Placement, node: u32) Gaps {
        assert(node < placement.tree.count());

        const held = placement.tree.at(node);

        assert(held.token_start <= held.token_end);

        return .{
            .ended = false,
            .child_next = placement.tree.child_first_of(node),
            .node = node,
            .previous = null,
            .start = held.token_start,
            .tree = placement.tree,
        };
    }

    fn node_place(placement: *Placement, target: NodeBound) error{Overflow}!void {
        assert(target.node < placement.tree.count());
        assert(target.end <= placement.emitter.raw.len);

        const kind = placement.tree.kind_at(target.node);
        if (!is_placed(kind)) return;

        const emitter = placement.emitter;
        var depth: u32 = @intFromBool(!is_statement(kind));
        var gaps = placement.gaps_of(target.node);

        for (0..placement.tree.count()) |_| {
            const gap = gaps.next() orelse break;
            if (gap.start >= target.end) break;

            for (gap.start..gap.end) |index| {
                const position: u32 = @intCast(index);
                const held = emitter.raw[position];

                if (is_open(held)) depth += 1;
                if (is_close(held)) depth -= 1;
                if (held != .comment) continue;
                if (depth == 0) continue;

                const headed = position > gap.start and emitter.raw[position - 1] == .comment;
                if (headed) continue;

                const run = placement.run_of(&gap, position);
                const rest = placement.run_rest(&gap, &run) orelse continue;

                try placement.run_place(kind, &gap, &rest);
            }
        }

        assert(gaps.start >= placement.tree.at(target.node).token_start);
    }

    fn run_of(placement: *const Placement, gap: *const Gap, first: u32) Run {
        assert(first >= gap.start);
        assert(placement.emitter.raw[first] == .comment);

        const emitter = placement.emitter;

        var run: Run = .{
            .first = first,
            .last = first,
            .lined = false,
            .next = null,
            .previous = first - 1,
        };

        for (first..gap.end) |index| {
            const position: u32 = @intCast(index);

            if (emitter.raw[position] != .comment) {
                run.next = position;

                break;
            }

            run.last = position;
            run.lined = run.lined or emitter.heads_line(position);
        }

        assert(run.last >= run.first);

        return run;
    }

    fn run_rest(placement: *const Placement, gap: *const Gap, run: *const Run) ?Run {
        assert(run.first <= run.last);
        assert(run.previous < run.first);

        const previous = gap.previous orelse return run.*;

        if (!patterns.closes(placement, .{ .node = previous, .position = run.previous })) {
            return run.*;
        }

        if (gap.next == null) return null;

        for (run.first..run.last + 1) |index| {
            const position: u32 = @intCast(index);
            if (!placement.emitter.heads_line(position)) continue;

            return .{
                .first = position,
                .last = run.last,
                .lined = true,
                .next = run.next,
                .previous = run.previous,
            };
        }

        return null;
    }

    fn run_place(
        placement: *Placement,
        kind: Kind,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(run.first >= gap.start);
        assert(run.last < gap.end);

        return switch (kind) {
            .arg => placement.place_parameter(gap, run),
            .arguments => placement.place_default(gap, run),
            .async_with, .with => placement.place_context(gap, run),
            .attribute => placement.place_trailer(gap, run),
            .call => placement.place_call(gap, run),
            .class_def => placement.place_argument(gap, run),
            .compare => placement.place_operator(gap, run),
            .comprehension => placement.place_clause(gap, run),
            .dict, .dict_comp => placement.place_entry(run),
            .import_from => if (!run.lined) placement.place_element(run),
            .keyword => placement.leads(run, placement.tree.at(gap.node).token_start),
            .lambda => placement.place_header(gap, run),
            .match_class => placement.place_pattern(run),
            .match_mapping => placement.place_mapping(gap, run),
            .match_or => placement.place_alternative(gap, run),
            .subscript => placement.place_subscript(gap, run),
            .tuple => placement.place_tuple(gap, run),
            .unary_op => placement.place_operand(gap, run),
            .with_item => placement.place_item(gap, run),
            .await, .yield, .yield_from => placement.place_prefixed(gap, run),
            else => placement.place_element(run),
        };
    }

    fn place_element(placement: *Placement, run: *const Run) error{Overflow}!void {
        assert(run.first <= run.last);

        const next = run.next orelse return;
        if (placement.emitter.raw[next] != .comma) return;

        return placement.follows(run, next);
    }

    fn place_entry(placement: *Placement, run: *const Run) error{Overflow}!void {
        assert(run.first <= run.last);

        const next = run.next orelse return;
        if (placement.emitter.raw[next] != .colon) return placement.place_element(run);

        return placement.follows(run, next);
    }

    fn place_parameter(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .arg);

        const emitter = placement.emitter;
        const name = placement.tree.at(gap.node).token_start;
        const previous = emitter.raw[name - 1];
        const starred = previous == .star or previous == .star_star;

        if (run.next != null) return placement.leads(run, name - @intFromBool(starred));
        if (emitter.heads_line(run.first)) return;

        return placement.moves(.{
            .at = run.first + 1,
            .comment = run.first,
            .order = run.first,
            .own_line = true,
            .rank = .lead,
        });
    }

    fn place_default(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(run.first >= gap.start);

        const emitter = placement.emitter;
        const next = run.next orelse return;
        if (emitter.raw[next] == .equal) return placement.follows(run, next);

        var remaining = run.*;
        if (!try placement.place_separator_touch(gap, &remaining, next)) return;

        const slashed = emitter.raw[remaining.previous] == .slash and is_close(emitter.raw[next]);
        if (!slashed) return placement.place_element(&remaining);

        for (remaining.first..remaining.last + 1) |index| {
            const comment: u32 = @intCast(index);
            if (!emitter.heads_line(comment)) continue;

            try placement.moves(.{
                .at = remaining.previous,
                .comment = comment,
                .order = comment,
                .own_line = true,
                .rank = .lead,
            });
        }
    }

    fn place_separator_touch(
        placement: *Placement,
        gap: *const Gap,
        run: *Run,
        next: u32,
    ) error{Overflow}!bool {
        const emitter = placement.emitter;

        assert(run.first <= run.last);
        assert(next < emitter.tokens.len);

        const kind_previous = emitter.raw[run.previous];
        const bare_star = kind_previous == .star and emitter.raw[next] == .comma;
        const separator = kind_previous == .slash or bare_star;
        if (!separator) return true;

        const touching = emitter.tokens[run.first].offset == emitter.tokens[run.previous].end();
        if (!touching) return true;

        if (placement.separator_comma_before(gap, run.previous)) |comma_at| {
            const slot = placement.trailing_comment_slot(.{
                .comma_at = comma_at,
                .limit = run.previous,
            });

            try placement.moves(.{
                .at = slot,
                .comment = run.first,
                .order = run.first,
                .own_line = false,
                .rank = .trail,
            });
        } else {
            try placement.moves(.{
                .at = next + 1,
                .comment = run.first,
                .order = run.first,
                .own_line = true,
                .rank = .lead,
            });
        }

        if (run.first == run.last) return false;

        run.first += 1;
        run.lined = emitter.heads_line(run.first);

        return true;
    }

    fn separator_comma_before(placement: *const Placement, gap: *const Gap, separator: u32) ?u32 {
        assert(separator >= gap.start);
        assert(separator < placement.emitter.raw.len);

        if (gap.previous == null) return null;

        var scan = separator;

        while (scan > gap.start) {
            scan -= 1;

            if (placement.emitter.raw[scan] == .comma) return scan;
        }

        return null;
    }

    fn trailing_comment_slot(
        placement: *const Placement,
        bounds: struct { comma_at: u32, limit: u32 },
    ) u32 {
        const emitter = placement.emitter;

        assert(bounds.comma_at < bounds.limit);
        assert(bounds.limit < emitter.raw.len);

        var slot = bounds.comma_at + 1;

        while (slot < bounds.limit) : (slot += 1) {
            if (emitter.raw[slot] != .comment) break;
            if (emitter.heads_line(slot)) break;
        }

        assert(slot <= bounds.limit);

        return slot;
    }

    fn place_header(placement: *Placement, gap: *const Gap, run: *const Run) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .lambda);

        const body = gap.next orelse return;
        const emitter = placement.emitter;

        if (placement.tree.sibling_next_of(body) != null) {
            const next = run.next orelse return;
            const valued = emitter.raw[next] == .equal or emitter.raw[next] == .comma;
            if (!valued) return;

            return placement.follows(run, next);
        }

        if (gap.previous == null) {
            if (emitter.raw[gap.start] != .lambda_keyword) return;
        }

        return placement.place_body(run, body);
    }

    fn place_body(placement: *Placement, run: *const Run, body: u32) error{Overflow}!void {
        assert(body < placement.tree.count());

        const held = placement.tree.at(body);
        const emitter = placement.emitter;

        assert(run.last < held.token_start);

        const paired = held.kind == .parenthesized;
        const led = paired and run.lined and emitter.raw[held.token_start + 1] == .comment;

        if (led) {
            const next = run.next orelse return;

            return placement.follows(run, next);
        }

        const colon = run.previous;
        const first = emitter.raw[colon] != .colon or !placement.commented_before(colon);
        const wrapping = first and !paired;

        if (wrapping) try placement.wraps(.{ .end = held.token_end, .start = held.token_start });

        var lined = !first and placement.lined_before(colon);

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            lined = lined or emitter.heads_line(comment);

            try placement.moves(.{
                .at = held.token_start + @intFromBool(paired),
                .comment = comment,
                .order = comment,
                .own_line = lined,
                .rank = if (paired) .trail else .head,
            });
        }
    }

    fn commented_before(placement: *const Placement, position: u32) bool {
        assert(position > 0);
        assert(position < placement.emitter.raw.len);

        return placement.emitter.raw[position - 1] == .comment;
    }

    fn lined_before(placement: *const Placement, position: u32) bool {
        assert(position > 0);
        assert(position < placement.emitter.raw.len);

        var held = position;

        for (0..position) |_| {
            held -= 1;

            if (placement.emitter.raw[held] != .comment) return false;
            if (placement.emitter.heads_line(held)) return true;
        }

        return false;
    }

    fn place_pattern(placement: *Placement, run: *const Run) error{Overflow}!void {
        const emitter = placement.emitter;

        assert(run.previous < emitter.raw.len);
        assert(run.first <= run.last);

        if (run.next) |next| {
            if (emitter.raw[next] == .equal) return placement.leads(run, run.previous);
            return placement.place_element(run);
        }

        if (emitter.raw[run.previous] != .equal) return;

        return placement.leads(run, placement.significant_before(run.previous));
    }

    fn place_alternative(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        const emitter = placement.emitter;

        assert(placement.tree.kind_at(gap.node) == .match_or);
        assert(run.previous < emitter.raw.len);

        if (!run.lined) return;
        if (emitter.raw[run.previous] != .bar) return;

        const left = gap.previous orelse return;

        const closed = patterns.closes(placement, .{
            .node = left,
            .position = placement.significant_before(run.previous),
        });

        for (run.first..run.last + 1) |index| {
            const position: u32 = @intCast(index);
            const own_line = emitter.heads_line(position);
            const enclosed = closed and !own_line;
            if (enclosed) continue;

            try placement.moves(.{
                .at = run.previous,
                .comment = position,
                .order = position,
                .own_line = own_line,
                .rank = if (own_line) .lead else .trail,
            });
        }
    }

    fn place_mapping(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .match_mapping);
        assert(run.first <= run.last);

        const emitter = placement.emitter;
        const previous = emitter.raw[run.previous];
        if (previous == .star_star) return placement.leads(run, run.previous);

        const keyed = if (run.next) |next| emitter.raw[next] == .colon else previous == .colon;
        if (!keyed) return placement.place_element(run);

        const value = gap.next orelse return;
        const end = try placement.trail_end(.{ .comment = run.last, .node = value });

        return placement.reverses(run, end);
    }

    fn place_tuple(placement: *Placement, gap: *const Gap, run: *const Run) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .tuple);
        assert(run.first <= run.last);

        if (!placement.targets(gap.node)) return placement.place_element(run);

        const last = placement.tree.at(gap.node).token_end - 1;
        const anchor = placement.breaks_at(last, &placement.trail_of(.{ .node = gap.node }));

        if (gap.next != null) return placement.reverses(run, anchor);
        return placement.follows(run, anchor);
    }

    fn place_trailer(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(run.first >= gap.start);
        assert(run.first <= run.last);

        const value = gap.previous orelse return;
        if (!placement.trails_value(gap, run)) return placement.place_element(run);
        if (placement.number_of(gap.node) != null) return;

        const landed = placement.lands(gap, run);

        const floor = if (landed)
            run.last
        else blk: {
            const last = placement.tree.at(value).token_end - 1;
            const target: concat.CommentAt = .{ .comment = run.first, .position = last };
            if (!concat.callee_lands(placement.emitter, target)) return;

            break :blk power.trailed_end(placement.emitter, last).?;
        };

        if (run.lined) return;

        const trail_target: TrailFrom = .{ .comment = run.last, .floor = floor, .node = value };

        const field = placement.field_of(gap.node) orelse {
            return placement.follows(run, try placement.trail_end_from(trail_target));
        };

        return switch (field) {
            .debugged => {},
            .plain => placement.follows(run, try placement.trail_end_from(trail_target)),
            .specified => |end| placement.follows(run, end),
        };
    }

    fn bracketed(placement: *const Placement, position: u32) bool {
        const raw = placement.emitter.raw;
        const first = placement.line.first;
        var depth: u32 = 0;

        assert(first <= position);
        assert(position < raw.len);

        for (raw[first..position]) |kind| {
            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;
        }

        return depth > 0;
    }

    fn field_of(placement: *const Placement, node: u32) ?Field {
        const tree = placement.tree;

        assert(node < tree.count());

        var debugged = false;
        var held = node;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(held) orelse return null;
            if (tree.kind_at(parent) == .constant) debugged = true;

            if (tree.kind_at(parent) != .formatted_value) {
                held = parent;

                continue;
            }

            if (debugged) return .debugged;

            const expression = tree.child_first_of(parent).?;
            const specification = tree.sibling_next_of(expression) orelse return .plain;
            const string = tree.parent_of(parent).?;
            const end = tree.at(string).token_end - 1;

            assert(tree.kind_at(specification) == .joined_str);

            const next = power.significant_after(placement.emitter, end) orelse {
                return .{ .specified = end };
            };

            if (!placement.bracketed(tree.at(string).token_start)) return .plain;
            if (placement.emitter.raw[next] != .comma) return .{ .specified = end };
            return .{ .specified = next };
        }

        unreachable;
    }

    fn place_call(placement: *Placement, gap: *const Gap, run: *const Run) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .call);
        assert(run.first <= run.last);

        if (placement.trails_value(gap, run)) return placement.place_trailer(gap, run);
        return placement.place_argument(gap, run);
    }

    fn lands(placement: *const Placement, gap: *const Gap, run: *const Run) bool {
        assert(run.first >= gap.start);
        assert(gap.node < placement.tree.count());

        const value = gap.previous orelse return false;
        const last = placement.tree.at(value).token_end - 1;

        return suffix.lands(placement.emitter, .{ .comment = run.first, .target = last });
    }

    fn place_argument(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(run.first >= gap.start);
        assert(run.first <= run.last);

        if (gap.previous) |previous| {
            const tree = placement.tree;
            const called = tree.kind_at(gap.node) == .call;
            const callee = if (called) tree.child_first_of(gap.node) else null;
            const argument = previous != callee;
            const adopted = argument and ownership.adopts(placement, previous);
            if (adopted) return placement.enters(run, previous);
        }

        if (gap.next) |next| {
            if (ownership.adopts(placement, next)) return placement.enters(run, next);
        }

        return placement.place_element(run);
    }

    fn place_context(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(run.first >= gap.start);

        const item = gap.previous orelse gap.next orelse return;

        if (placement.tree.kind_at(item) == .with_item) {
            const context = placement.tree.child_first_of(item).?;

            try ownership.discards(placement, context);
        }

        return placement.place_element(run);
    }

    fn enters(placement: *Placement, run: *const Run, pair: u32) error{Overflow}!void {
        assert(pair < placement.tree.count());

        const emitter = placement.emitter;
        const held = placement.tree.at(pair);

        assert(held.kind == .parenthesized);

        const leading = run.last < held.token_start;
        const close_at = held.token_end - 1;
        const inner = held.token_start + 1;
        const at = if (leading) inner else close_at;
        const closed = emitter.raw[close_at - 1] == .comment and emitter.heads_line(close_at - 1);
        var own_line = !leading and closed;

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            own_line = own_line or emitter.heads_line(comment);

            const skipped = leading and !own_line;
            if (skipped) continue;

            try placement.moves(.{
                .at = at,
                .comment = comment,
                .order = comment,
                .own_line = own_line,
                .rank = .trail,
            });
        }

        if (!leading) return;
        if (!own_line) return;
        if (emitter.raw[inner] != .comment) return;
        if (emitter.heads_line(inner)) return;

        return placement.moves(.{
            .at = inner + 1,
            .comment = inner,
            .order = inner,
            .own_line = true,
            .rank = .trail,
        });
    }

    fn place_subscript(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .subscript);

        const trailing = placement.trails_value(gap, run);
        const index = gap.next orelse return placement.place_trailer(gap, run);
        const sliced = trailing and placement.tree.kind_at(index) == .slice;
        const moved = sliced and !placement.lands(gap, run);

        if (moved) return placement.slices(run, placement.tree.at(index).token_start);

        const led = run.lined and trailing;
        if (!led) return placement.place_trailer(gap, run);

        const next = run.next orelse return;

        return placement.follows(run, next);
    }

    fn slices(placement: *Placement, run: *const Run, at: u32) error{Overflow}!void {
        assert(at > run.last);
        assert(run.first <= run.last);

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = at,
                .comment = comment,
                .order = comment,
                .own_line = true,
                .rank = .lead,
            });
        }
    }

    fn trails_value(placement: *const Placement, gap: *const Gap, run: *const Run) bool {
        assert(run.first >= gap.start);
        assert(gap.node < placement.tree.count());

        const value = gap.previous orelse return false;
        if (placement.tree.child_first_of(gap.node) != value) return false;
        return run.previous < gap.start;
    }

    fn place_clause(placement: *Placement, gap: *const Gap, run: *const Run) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .comprehension);

        const clause = gap.next orelse return;
        const raw = placement.emitter.raw;

        if (run.lined) {
            const next = run.next orelse return;
            if (raw[next] != .for_keyword) return;
            return placement.follows(run, next);
        }

        if (run.next) |next| {
            if (raw[next] == .if_keyword) return;
        }

        const end = try placement.trail_end(.{ .comment = run.last, .node = clause });

        return placement.follows(run, end);
    }

    fn place_operator(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        const raw = placement.emitter.raw;

        assert(placement.tree.kind_at(gap.node) == .compare);

        const left = gap.previous orelse return;
        const first = if (raw[gap.start] == .comment)
            power.significant_after(placement.emitter, gap.start).?
        else
            gap.start;

        const last = placement.significant_before(gap.end);
        if (first == last) return;
        if (run.previous < first) return;

        const above = comment_above(raw, first);

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);
            const lined = if (above) |at| placement.emitter.heads_line(at) else false;
            const own_line = placement.emitter.heads_line(comment);

            if (own_line) {
                if (run.previous == last) return;
            }

            try placement.moves(.{
                .at = if (own_line)
                    last + 1
                else if (above) |at|
                    at + 1
                else
                    try placement.trail_end(.{ .comment = comment, .node = left }) + 1,
                .comment = comment,
                .order = comment,
                .own_line = own_line or lined,
                .rank = .trail,
            });
        }
    }

    fn place_item(placement: *Placement, gap: *const Gap, run: *const Run) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .with_item);
        assert(run.first <= run.last);

        if (gap.previous == null) return;

        const target = gap.next orelse return;

        if (run.next != null) {
            if (placement.item_ended(gap, run)) |colon| {
                try placement.unfold(colon);

                return placement.follows(run, colon);
            }

            const close_at = placement.item_closed(gap, run) orelse {
                const end = try placement.trail_end(.{
                    .comment = run.last,
                    .node = gap.previous.?,
                });

                return placement.follows(run, end);
            };

            for (run.first..run.last + 1) |index| {
                const comment: u32 = @intCast(index);

                try placement.moves(.{
                    .at = close_at,
                    .comment = comment,
                    .order = comment,
                    .own_line = comment > run.first,
                    .rank = .trail,
                });
            }

            return;
        }

        const held = placement.tree.at(target);

        try placement.wraps(.{ .end = held.token_end, .start = held.token_start });

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = held.token_start,
                .comment = comment,
                .order = comment,
                .own_line = comment > run.first,
                .rank = .head,
            });
        }
    }

    fn item_ended(placement: *const Placement, gap: *const Gap, run: *const Run) ?u32 {
        const tree = placement.tree;
        const context = gap.previous orelse return null;

        assert(tree.kind_at(gap.node) == .with_item);
        assert(run.next != null);

        if (tree.kind_at(context) != .parenthesized) return null;

        const header = tree.parent_of(gap.node).?;
        if (!placement.with_paired(header)) return null;
        if (!placement.heads(header)) return null;

        if (!run.lined) {
            if (ownership.multiline(placement, context)) return null;
        }

        return placement.header_last(header);
    }

    fn item_closed(placement: *const Placement, gap: *const Gap, run: *const Run) ?u32 {
        const tree = placement.tree;
        const context = gap.previous orelse return null;

        assert(tree.kind_at(gap.node) == .with_item);
        assert(run.next != null);

        if (run.lined) return null;
        if (tree.kind_at(context) != .parenthesized) return null;

        const close_at = tree.at(context).token_end - 1;

        assert(placement.emitter.raw[close_at] == .paren_close);

        return close_at;
    }

    fn place_operand(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        assert(placement.tree.kind_at(gap.node) == .unary_op);

        const operand = gap.next orelse return;

        if (run.lined) {
            if (!ownership.powered(placement, operand)) return;
            return placement.encloses(.{ .first = run.first, .value = operand });
        }

        const enclosed = placement.operand_enclosed(operand) orelse {
            return placement.frees_operand(run, operand);
        };

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = placement.tree.at(enclosed).token_start,
                .comment = comment,
                .order = comment,
                .own_line = false,
                .rank = .head,
            });
        }
    }

    fn frees_operand(
        placement: *Placement,
        run: *const Run,
        operand: u32,
    ) error{Overflow}!void {
        assert(run.first == run.last);
        assert(operand < placement.tree.count());

        const emitter = placement.emitter;
        const comment = run.last;
        const operator = placement.operator_last(run.previous);
        const floated = placement.line.floated orelse operator;
        const floats = floated == operator;

        if (floats) {
            const holder = placement.tree.parent_of(operand).?;

            if (ownership.annotation_site(placement, holder)) |site| {
                const at = switch (site) {
                    .close => |close_at| close_at,
                    .colon => |colon| try placement.annotation_end(colon),
                };

                return placement.floats_to(.{ .at = at, .comment = comment, .operator = operator });
            }
        }

        const end = try placement.trail_end_from(.{
            .comment = comment,
            .floats = floats,
            .floor = comment,
            .node = operand,
        });

        if (!floats) return placement.follows_ordered(run, end);

        const opened = is_open(emitter.raw[end]);
        const crossed: Range = .{ .end = end, .start = comment };
        const landing = if (opened) slice.bound_close(emitter, crossed) else end + 1;
        const at = landing orelse return placement.follows_ordered(run, end);

        return placement.floats_to(.{ .at = at, .comment = comment, .operator = operator });
    }

    fn floats_to(placement: *Placement, target: FloatTarget) error{Overflow}!void {
        assert(target.operator < target.at);
        assert(target.comment < target.at);

        placement.line.floated = target.operator;

        try placement.mark(.bind, target.operator);

        return placement.moves(.{
            .at = target.at,
            .comment = target.comment,
            .order = target.comment,
            .own_line = false,
            .rank = .float,
        });
    }

    fn annotation_end(placement: *Placement, colon: u32) error{Overflow}!u32 {
        const emitter = placement.emitter;

        assert(colon < emitter.raw.len);
        assert(emitter.raw[colon] == .colon);

        if (emitter.raw[colon + 1] != .comment) {
            const lined = stub.body_at(emitter, colon);
            const body = lined orelse stub.inline_body(emitter, colon);

            if (body) |held| {
                const end = held.end_token + 1;

                assert(end > colon);

                return end;
            }
        }

        try placement.unfold(colon);

        return colon + 1;
    }

    pub fn colon_before(placement: *const Placement, block: u32) u32 {
        const raw = placement.emitter.raw;

        assert(block < placement.tree.count());

        var last = placement.tree.at(block).token_start - 1;

        for (0..last) |_| {
            const skipped = raw[last] == .comment or is_layout(raw[last]);
            if (!skipped) break;

            last -= 1;
        }

        assert(raw[last] == .colon);

        return last;
    }

    fn operator_last(placement: *const Placement, operator: u32) u32 {
        const raw = placement.emitter.raw;

        assert(operator < raw.len);
        assert(is_unary(raw[operator]));

        var last = operator;

        for (raw[operator + 1 ..], operator + 1..) |kind, index| {
            if (kind == .comment) continue;
            if (!is_unary(kind)) break;

            last = @intCast(index);
        }

        assert(last >= operator);

        return last;
    }

    fn operand_enclosed(placement: *const Placement, operand: u32) ?u32 {
        assert(operand < placement.tree.count());

        const tree = placement.tree;
        var held = operand;

        for (0..tree.count()) |_| {
            if (tree.kind_at(held) != .unary_op) return null;

            held = tree.child_first_of(held).?;

            if (!placement.lined_before(tree.at(held).token_start)) continue;
            return if (ownership.powered(placement, held)) held else null;
        }

        return null;
    }

    fn place_prefixed(
        placement: *Placement,
        gap: *const Gap,
        run: *const Run,
    ) error{Overflow}!void {
        const kind = placement.tree.kind_at(gap.node);

        assert(kind == .await or kind == .yield or kind == .yield_from);

        const value = gap.next orelse return;
        if (placement.tree.kind_at(value) == .parenthesized) return;
        if (placement.commented_within(.{ .end = run.first, .start = gap.start })) return;

        return placement.encloses(.{ .first = run.first, .value = value });
    }

    fn encloses(placement: *Placement, target: Enclose) error{Overflow}!void {
        assert(target.value < placement.tree.count());

        const tree = placement.tree;
        const held = tree.at(target.value);

        assert(target.first < held.token_start);
        assert(held.kind != .parenthesized);

        var own_line = false;

        try placement.wraps(.{ .end = held.token_end, .start = held.token_start });

        for (target.first..held.token_start) |index| {
            const comment: u32 = @intCast(index);
            if (placement.emitter.raw[comment] != .comment) continue;

            own_line = own_line or placement.emitter.heads_line(comment);

            try placement.moves(.{
                .at = held.token_start,
                .comment = comment,
                .order = comment,
                .own_line = own_line,
                .rank = .head,
            });

            own_line = true;
        }

        if (held.kind != .tuple) return;
        if (placement.emitter.raw[held.token_end - 1] != .comma) return;
        if (tree.sibling_next_of(tree.child_first_of(target.value).?) != null) return;

        try placement.mark(.nest, held.token_start);

        return placement.mark(.close, held.token_end);
    }

    fn follows(placement: *Placement, run: *const Run, anchor: u32) error{Overflow}!void {
        assert(anchor < placement.emitter.tokens.len);
        assert(run.first <= run.last);

        if (anchor < run.first) return;

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = anchor + 1,
                .comment = comment,
                .order = comment,
                .own_line = placement.emitter.heads_line(comment),
                .rank = .trail,
            });
        }
    }

    fn follows_ordered(placement: *Placement, run: *const Run, end: u32) error{Overflow}!void {
        assert(run.first <= run.last);
        assert(run.last <= end);

        const crossed: Range = .{ .end = end + 1, .start = run.last };
        const trailer = suffix.trailer_first(placement.emitter, crossed);

        placement.unsettled = true;

        return placement.follows(run, if (trailer) |comment| comment - 1 else end);
    }

    fn reverses(placement: *Placement, run: *const Run, anchor: u32) error{Overflow}!void {
        assert(anchor < placement.emitter.tokens.len);
        assert(anchor > run.last);

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = anchor + 1,
                .comment = comment,
                .order = run.first + (run.last - comment),
                .own_line = false,
                .rank = .trail,
            });
        }
    }

    fn leads(placement: *Placement, run: *const Run, at: u32) error{Overflow}!void {
        assert(at < run.first);
        assert(run.first <= run.last);

        for (run.first..run.last + 1) |index| {
            const comment: u32 = @intCast(index);

            try placement.moves(.{
                .at = at,
                .comment = comment,
                .order = comment,
                .own_line = true,
                .rank = .lead,
            });
        }
    }

    pub fn moves(placement: *Placement, edit: Edit) error{Overflow}!void {
        assert(edit.at < placement.emitter.tokens.len);
        assert(placement.emitter.raw[edit.comment] == .comment);

        try placement.rewrite.push(edit);

        placement.unsettled = placement.unsettled or edit.rank == .float;

        return placement.drops(edit.comment);
    }

    pub fn binds(placement: *Placement, position: u32) error{Overflow}!void {
        assert(position < placement.emitter.tokens.len);
        assert(is_open(placement.emitter.raw[position]));

        return placement.mark(.bind, position);
    }

    pub fn drops(placement: *Placement, position: u32) error{Overflow}!void {
        assert(position < placement.emitter.tokens.len);
        assert(!is_layout(placement.emitter.raw[position]));

        return placement.mark(.drop, position);
    }

    pub fn joins(placement: *Placement, position: u32) error{Overflow}!void {
        assert(position < placement.emitter.tokens.len);
        assert(placement.emitter.raw[position] != .comment);

        return placement.mark(.join, position);
    }

    pub fn wraps(placement: *Placement, range: Range) error{Overflow}!void {
        assert(range.start < range.end);
        assert(range.end < placement.emitter.tokens.len);

        try placement.mark(.open, range.start);

        return placement.mark(.close, range.end);
    }

    pub fn wraps_whole(placement: *Placement, node: u32) error{Overflow}!void {
        assert(node < placement.tree.count());

        const held = placement.tree.at(node);

        assert(held.token_start < held.token_end);

        if (placement.wrapped == node) return;

        placement.wrapped = node;

        return placement.wraps(.{ .end = held.token_end, .start = held.token_start });
    }

    pub fn splits(placement: *Placement, split: Split) error{Overflow}!void {
        assert(split.position >= placement.line.first);
        assert(split.position < placement.line.end);
        assert(split.nested <= 1);

        return placement.rewrite.push(.{
            .at = split.position,
            .comment = placement.line.first,
            .order = split.nested,
            .own_line = false,
            .rank = .split,
        });
    }

    fn mark(placement: *Placement, rank: Rank, at: u32) error{Overflow}!void {
        assert(rank != .head);
        assert(rank != .lead);
        assert(rank != .trail);
        assert(at < placement.emitter.tokens.len);

        return placement.rewrite.push(.{
            .at = at,
            .comment = 0,
            .order = 0,
            .own_line = false,
            .rank = rank,
        });
    }

    pub fn trail_end(placement: *Placement, target: TrailTarget) error{Overflow}!u32 {
        assert(target.node < placement.tree.count());
        assert(placement.emitter.raw[target.comment] == .comment);

        return placement.trail_end_from(.{
            .comment = target.comment,
            .floor = target.comment,
            .node = target.node,
            .pair = target.pair,
        });
    }

    pub fn trail_landing(placement: *Placement, target: TrailTarget) error{Overflow}!Landing {
        assert(target.node < placement.tree.count());
        assert(placement.emitter.raw[target.comment] == .comment);

        const trail = placement.trail_of(.{ .node = target.node, .pair = target.pair });
        const next = placement.floats_before(target, &trail);

        const end = try placement.trail_end_from(.{
            .comment = target.comment,
            .floats = next != null,
            .floor = target.comment,
            .node = target.node,
            .pair = target.pair,
        });

        const anchor = next orelse return .{ .at = end, .floats = false };
        if (end != trail.anchor) return .{ .at = end, .floats = false };

        placement.line.floated = anchor;

        try placement.mark(.bind, anchor);

        return .{ .at = end, .floats = true };
    }

    fn floats_before(placement: *const Placement, target: TrailTarget, trail: *const Trail) ?u32 {
        assert(target.node < placement.tree.count());
        assert(placement.emitter.raw[target.comment] == .comment);

        const pair = target.pair orelse return null;
        const header = trail.header orelse return null;
        const kind = placement.tree.kind_at(header);
        if (kind == .async_with) return null;
        if (kind == .with) return null;

        const next = power.significant_after(placement.emitter, pair.close_at) orelse return null;
        if (next >= trail.anchor) return null;
        if (is_open(placement.emitter.raw[next])) return null;
        if (placement.emitter.raw[next] == .dot) return null;

        const floated = placement.line.floated orelse return next;
        return if (floated == next) next else null;
    }

    fn trail_end_from(placement: *Placement, target: TrailFrom) error{Overflow}!u32 {
        assert(target.node < placement.tree.count());
        assert(placement.emitter.raw[target.comment] == .comment);
        assert(target.floor >= target.comment);

        const trail = placement.trail_of(.{ .node = target.node, .pair = target.pair });
        const land: Land = .{
            .comment = target.comment,
            .floats = target.floats,
            .floor = target.floor,
        };

        const broken = placement.lands_at(land, &trail);

        placement.memo = .{
            .broken = broken,
            .comment = target.comment,
            .node = target.node,
            .trail = trail,
        };

        assert(broken <= trail.anchor);

        const anchored = trail.header != null and broken == trail.anchor;

        if (anchored) try placement.unfold(broken);

        return broken;
    }

    fn lands_at(placement: *const Placement, land: Land, trail: *const Trail) u32 {
        assert(land.comment < placement.emitter.raw.len);
        assert(placement.emitter.raw[land.comment] == .comment);
        assert(land.floor >= land.comment);

        const broken = placement.breaks_at(land.comment, trail);

        assert(broken <= trail.anchor);

        if (broken != trail.anchor) return broken;
        if (land.floats) return broken;

        const header = trail.header orelse return broken;
        const extent = placement.extent_of(header, trail.pair);
        const fit = fitting.fitted(placement.emitter, &extent);
        if (fit.fits) return broken;

        const opened = fit.broken orelse return broken;
        return if (opened > land.floor) opened else broken;
    }

    pub fn extent_of(placement: *const Placement, header: u32, pair: ?Pair) Extent {
        assert(header < placement.tree.count());
        if (pair) |held| assert(held.open_at < held.close_at);

        const tree = placement.tree;
        const emitter = placement.emitter;
        var end = placement.header_last(header) + 1;

        assert(tree.at(header).token_start < end);

        for (end..emitter.raw.len) |index| {
            if (emitter.raw[index] != .comment) break;
            if (emitter.heads_line(@intCast(index))) break;

            end += 1;
        }

        return .{
            .column = placement.indent * emitter.indent_width,
            .end = end,
            .pair = pair,
            .start = tree.at(header).token_start,
        };
    }

    pub fn pair_of(placement: *const Placement, node: u32) Pair {
        assert(node < placement.tree.count());

        const tree = placement.tree;
        const outer = tree.at(node);
        const held = tree.at(ownership.innermost(placement, node));

        assert(outer.token_start < held.token_start);

        return .{
            .close_at = outer.token_end - 1,
            .inner_end = held.token_end,
            .inner_start = held.token_start,
            .open_at = outer.token_start,
        };
    }

    pub fn unfold(placement: *Placement, anchor: u32) error{Overflow}!void {
        const raw = placement.emitter.raw;
        const line = &placement.line;

        assert(anchor >= line.first);
        assert(anchor < line.end);

        if (line.unfolded) return;

        const next = power.significant_after(placement.emitter, anchor) orelse return;
        if (is_layout(raw[next])) return;

        line.unfolded = true;

        const body = placement.body_inline();
        const nested: u32 = @intFromBool(body != null);

        if (body) |start| try placement.splits(.{ .nested = nested, .position = start });

        var depth: u32 = 0;

        for (line.first..line.end) |index| {
            const position: u32 = @intCast(index);
            const kind = raw[position];

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -= 1;
            if (kind != .semicolon) continue;
            if (depth > 0) continue;

            try placement.drops(position);

            const after = power.significant_after(placement.emitter, position) orelse break;
            if (after >= line.end) break;

            try placement.splits(.{ .nested = nested, .position = after });
        }
    }

    fn body_inline(placement: *const Placement) ?u32 {
        const tree = placement.tree;
        const line = &placement.line;

        assert(line.end > line.first);

        for (line.node.?..tree.count()) |index| {
            const held = tree.at(@intCast(index));
            if (held.token_start >= line.end) break;
            if (held.kind == .block) return held.token_start;
        }

        return null;
    }

    fn trail_of(placement: *Placement, start: TrailStart) Trail {
        assert(start.node < placement.tree.count());
        if (start.pair) |pair| assert(pair.open_at < pair.close_at);

        const tree = placement.tree;
        const emitter = placement.emitter;
        var held = start.node;
        var paired: ?u32 = null;

        for (0..tree.count()) |_| {
            if (placement.memo) |memo| {
                if (memo.node == held) return memo.trail;
            }

            if (placement.wrapped == held) break;

            const parent = tree.parent_of(held) orelse break;

            if (placement.heads(parent)) {
                return .{
                    .anchor = placement.header_last(parent),
                    .header = parent,
                    .pair = if (paired) |node| placement.pair_of(node) else start.pair,
                    .sibling = tree.sibling_next_of(held),
                };
            }

            if (placement.rides(.{ .child = held, .parent = parent })) {
                held = parent;

                if (tree.kind_at(held) == .parenthesized) paired = held;

                continue;
            }

            const last = tree.at(held).token_end - 1;
            const next = power.significant_after(emitter, last) orelse break;

            if (placement.pairs_value(.{ .next = next, .parent = parent })) {
                held = tree.sibling_next_of(held).?;

                continue;
            }

            const headed = tree.kind_at(parent) == .lambda and emitter.raw[next] == .colon;

            if (headed) {
                held = parent;

                continue;
            }

            const bodied = tree.kind_at(parent) == .lambda and tree.sibling_next_of(held) == null;

            const separated = emitter.raw[next] == .comma and !bodied and
                tree.kind_at(parent) != .comprehension;

            const anchor = if (separated) next else last;
            return .{ .anchor = anchor, .header = null, .pair = null, .sibling = null };
        }

        const anchor = tree.at(held).token_end - 1;
        return .{ .anchor = anchor, .header = null, .pair = null, .sibling = null };
    }

    fn pairs_value(placement: *const Placement, options: struct { next: u32, parent: u32 }) bool {
        assert(options.parent < placement.tree.count());
        assert(options.next < placement.emitter.tokens.len);

        const kind = placement.tree.kind_at(options.parent);

        return switch (placement.emitter.raw[options.next]) {
            .colon => switch (kind) {
                .dict, .dict_comp, .match_mapping => true,
                else => false,
            },
            .equal => kind == .arguments,
            .in_keyword => kind == .comprehension,
            else => false,
        };
    }

    fn rides(placement: *Placement, options: struct { child: u32, parent: u32 }) bool {
        assert(options.parent < options.child);
        assert(options.child < placement.tree.count());

        const tree = placement.tree;
        const first = tree.child_first_of(options.parent) == options.child;
        const last = tree.sibling_next_of(options.child) == null;

        return switch (tree.kind_at(options.parent)) {
            .arg,
            .await,
            .keyword,
            .starred,
            .type_var,
            .unary_op,
            .with_item,
            .yield,
            .yield_from,
            => true,
            .attribute => !placement.fluent(options.parent),
            .bin_op, .bool_op, .compare, .if_exp, .named_expr => last,
            .call, .subscript => first,
            .lambda => last and !ownership.expands(placement, options.child),
            .parenthesized => ownership.gone(placement, options.parent),
            .tuple => placement.targets(options.parent),
            else => false,
        };
    }

    fn targets(placement: *const Placement, node: u32) bool {
        assert(placement.tree.kind_at(node) == .tuple);

        const parent = placement.tree.parent_of(node) orelse return false;
        if (placement.tree.kind_at(parent) != .comprehension) return false;
        if (placement.tree.child_first_of(parent) != node) return false;
        return !placement.parenthesized(node);
    }

    pub fn parenthesized(placement: *const Placement, node: u32) bool {
        assert(placement.tree.kind_at(node) == .tuple);

        const child = placement.tree.child_first_of(node) orelse return true;
        const held = placement.tree.at(node);

        assert(placement.tree.at(child).token_start >= held.token_start);

        return placement.tree.at(child).token_start > held.token_start and
            placement.emitter.raw[held.token_start] == .paren_open;
    }

    fn fluent(placement: *Placement, attribute: u32) bool {
        const tree = placement.tree;

        assert(tree.kind_at(attribute) == .attribute);

        if (!is_called(tree.kind_at(tree.child_first_of(attribute).?))) return false;

        if (placement.chain) |chain| {
            const within = attribute >= chain.first and attribute <= chain.last;
            if (within) return chain.fluent;
        }

        var top = attribute;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(top) orelse break;
            if (!is_trailer(tree.kind_at(parent))) break;
            if (tree.child_first_of(parent) != top) break;

            top = parent;
        }

        const chain = placement.chain_of(top);

        placement.chain = chain;

        assert(attribute >= chain.first);

        return chain.fluent;
    }

    pub fn chain_of(placement: *const Placement, top: u32) Chain {
        const tree = placement.tree;

        assert(is_trailer(tree.kind_at(top)));

        var count: u32 = 0;
        var held = top;

        for (0..tree.count()) |_| {
            const kind = tree.kind_at(held);
            if (!is_trailer(kind)) break;

            const value = tree.child_first_of(held).?;

            if (kind == .attribute) count += @intFromBool(is_called(tree.kind_at(value)));

            held = value;
        }

        assert(held > top);

        return .{ .first = top, .fluent = count > 1, .last = held };
    }

    pub fn with_parenthesized(placement: *const Placement, node: u32) bool {
        assert(node < placement.tree.count());
        assert(placement.tree.count() <= placement.tree.nodes.capacity());

        if (!placement.with_paired(node)) return false;
        return !ownership.redundant(placement, node);
    }

    pub fn with_paired(placement: *const Placement, node: u32) bool {
        const tree = placement.tree;

        assert(tree.kind_at(node) == .with or tree.kind_at(node) == .async_with);

        const first = tree.at(tree.child_first_of(node).?).token_start;

        assert(first < placement.emitter.raw.len);

        return placement.emitter.raw[placement.significant_before(first)] == .paren_open;
    }

    pub fn led_by_comment(placement: *const Placement, node: u32) bool {
        assert(node < placement.tree.count());

        const tree = placement.tree;
        const parent = tree.parent_of(node) orelse return false;
        const start = tree.at(node).token_start;

        assert(parent < node);

        return switch (tree.kind_at(parent)) {
            .lambda => tree.sibling_next_of(node) == null and
                (placement.commented_before(start) or placement.commented_before(start - 1)),
            .yield, .yield_from => placement.commented_within(.{
                .end = start,
                .start = tree.at(parent).token_start,
            }),
            else => false,
        };
    }

    fn commented_within(placement: *const Placement, range: Range) bool {
        assert(range.start <= range.end);
        assert(range.end <= placement.emitter.raw.len);

        for (placement.emitter.raw[range.start..range.end]) |kind| {
            if (kind == .comment) return true;
        }

        return false;
    }

    fn heads(placement: *const Placement, node: u32) bool {
        const tree = placement.tree;

        assert(node < tree.count());

        return switch (tree.kind_at(node)) {
            .ann_assign,
            .assert,
            .assign,
            .async_for,
            .aug_assign,
            .delete,
            .except_handler,
            .expr,
            .@"for",
            .@"if",
            .match,
            .match_case,
            .raise,
            .@"return",
            .type_alias,
            .@"while",
            => true,
            .async_with, .with => !placement.with_parenthesized(node),
            else => false,
        };
    }

    pub fn header_last(placement: *const Placement, node: u32) u32 {
        const tree = placement.tree;

        assert(placement.heads(node));

        var child = tree.child_first_of(node);

        for (0..tree.count()) |_| {
            const held = child orelse break;

            switch (tree.kind_at(held)) {
                .block, .match_case => return placement.colon_before(held),
                else => {},
            }

            child = tree.sibling_next_of(held);
        }

        const end_at = tree.at(node).token_end - 1;

        assert(end_at >= tree.at(node).token_start);

        return end_at;
    }

    fn breaks_at(placement: *const Placement, start: u32, trail: *const Trail) u32 {
        const emitter = placement.emitter;
        const anchor = trail.anchor;

        assert(start < emitter.tokens.len);
        assert(anchor < emitter.tokens.len);

        if (start > anchor) return anchor;

        const commented = emitter.raw[start] == .comment;
        var depth: u32 = 0;
        var last = if (commented) placement.significant_before(start) else start;
        var opened = last;
        var sibling = trail.sibling;

        for (start..anchor + 1) |index| {
            const position: u32 = @intCast(index);
            const kind = emitter.raw[position];

            if (depth == 0) {
                if (placement.broken_at(position, trail)) |broken| return broken;
            }

            if (position == start) continue;

            if (kind == .comment) {
                if (depth > 0) return opened;
                if (emitter.heads_line(position)) return last;
                if (emitter.raw[position - 1] != .dot) continue;

                assert(position > start);

                return position;
            }

            if (is_open(kind)) {
                if (depth == 0) {
                    if (placement.unpaired(&sibling, position)) continue;

                    opened = position;
                }

                depth += 1;
            }

            if (is_close(kind)) {
                if (depth == 0) continue;

                depth -= 1;

                const comma = emitter.raw[position - 1] == .comma;
                const opening = if (comma) emitter.opened_at(position) else null;
                const expands = if (opening) |at| head.magic_expands(emitter, at) else false;
                if (expands) return opened;
            }

            if (depth == 0) last = position;
        }

        return anchor;
    }

    fn broken_at(placement: *const Placement, position: u32, trail: *const Trail) ?u32 {
        const memo = placement.memo orelse return null;

        assert(position <= trail.anchor);
        assert(memo.broken <= memo.trail.anchor);

        if (memo.trail.anchor != trail.anchor) return null;
        if (position < memo.comment) return null;
        return if (position <= memo.broken) memo.broken else null;
    }

    fn unpaired(placement: *const Placement, sibling: *?u32, position: u32) bool {
        const tree = placement.tree;

        assert(position < placement.emitter.raw.len);

        for (0..tree.count()) |_| {
            const held = sibling.* orelse return false;
            const start = tree.at(held).token_start;
            if (start > position) return false;

            if (start == position) {
                if (tree.kind_at(held) != .parenthesized) return false;
                return ownership.gone(placement, held);
            }

            sibling.* = tree.sibling_next_of(held);
        }

        return false;
    }

    pub fn significant_before(placement: *const Placement, position: u32) u32 {
        assert(position > 0);
        assert(position <= placement.emitter.raw.len);

        var held = position - 1;

        for (0..position) |_| {
            if (placement.emitter.raw[held] != .comment) break;

            held -= 1;
        }

        assert(held < position);

        return held;
    }
};

fn comment_above(raw: []const Kind, first: u32) ?u32 {
    assert(first > 0);
    assert(first < raw.len);

    var scan = first;

    while (scan > 0) {
        scan -= 1;

        if (raw[scan] == .comment) return scan;
        if (!is_layout(raw[scan])) return null;
    }

    return null;
}

fn is_called(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .call, .parenthesized, .subscript => true,
        else => false,
    };

    if (kind == .attribute) assert(!result);

    return result;
}

fn is_decimal(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .number_integer or kind == .number_float;

    if (result) assert(!kind.is_node());

    return result;
}

fn is_placed(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .arg,
        .arguments,
        .async_with,
        .attribute,
        .await,
        .call,
        .class_def,
        .compare,
        .comprehension,
        .dict,
        .dict_comp,
        .import_from,
        .keyword,
        .lambda,
        .list,
        .match_class,
        .match_mapping,
        .match_or,
        .match_sequence,
        .set,
        .subscript,
        .tuple,
        .type_params,
        .unary_op,
        .with,
        .with_item,
        .yield,
        .yield_from,
        => true,
        else => false,
    };

    if (is_statement(kind)) assert(result);

    return result;
}

fn is_statement(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .async_with, .class_def, .import_from, .with => true,
        else => false,
    };

    if (result) assert(!kind.is_token());

    return result;
}

fn is_trailer(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .attribute, .call, .subscript => true,
        else => false,
    };

    if (kind == .parenthesized) assert(!result);

    return result;
}

fn trails_operand(operand: ?Kind, kind: Kind) bool {
    assert(kind.is_token());

    switch (kind) {
        .bracket_open, .paren_open => {},
        else => return false,
    }

    const held = operand orelse return false;

    assert(held != .comment);

    return ends_operand(held);
}
