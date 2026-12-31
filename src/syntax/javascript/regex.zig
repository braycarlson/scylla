const std = @import("std");
const assert = std.debug.assert;
const Scratch = @import("scratch.zig");
const TrieType = @import("trie.zig").TrieType;
const class = @import("regex/class.zig");
const escape = @import("regex/escape.zig");
const properties = @import("regex/properties.zig");
pub const ErrorKind = escape.ErrorKind;
pub const ValidationError = escape.ValidationError;
const Mode = escape.Mode;
const offset_none = Scratch.offset_none;

const GroupKind = enum {
    capturing,
    non_capturing,
    lookahead,
    lookbehind,
};

const TermKind = enum {
    none,
    assertion,
    quantifiable_atom,
    quantified,
};

const GroupFrame = struct {
    branch: u32,
    disjunction: u32,
    kind: GroupKind align(4),
    open_offset: u32,
    previous: u32,
};

const Branch = struct {
    depth: u32,
    disjunction: u32,
    parent: u32,
};

const Name = struct {
    length: u32,
    offset: u32,
};

const NamedGroup = struct {
    branch: u32,
    name: Name,
};

const NamedReference = struct {
    name: Name,
    offset: u32,
    previous: u32,
};

const FlagsOutcome = union(enum) {
    ok: Mode,
    err: ValidationError,
};

const PatternOk = struct {
    named_group_count: u32,
    saw_backslash_k: bool,
};

const PatternOutcome = union(enum) {
    err: ValidationError,
    exhausted,
    ok: PatternOk,
};

const NamedEnd = struct {
    end: u32,
    name: Name,
};

const NameOutcome = union(enum) {
    err: ValidationError,
    exhausted,
    ok: NamedEnd,
};

const BracedQuantifier = union(enum) {
    not_a_quantifier,
    out_of_order,
    valid: u32,
};

const Validator = struct {
    pattern: []const u8,
    mode: Mode,
    named_mode: bool,
    typed: bool,
    exhausted: bool,
    position: u32,
    group_depth: u32,
    named_group_count: u32,
    capture_count: u32,
    backref_max: u32,
    backref_offset_max: u32,
    disjunction_next: u32,
    root_branch: u32,
    saw_backslash_k: bool,
    term_last: TermKind,
    frame: u32,
    named_groups: TrieType(NamedGroup),
    named_references: TrieType(u32),
    reference_last: u32,
    scratch: *Scratch,

    fn init(
        scratch: *Scratch,
        pattern: []const u8,
        mode: Mode,
        options: struct { named_mode: bool, typed: bool },
    ) Validator {
        assert(pattern.len <= std.math.maxInt(u32));
        assert(scratch.used <= scratch.bytes.len);

        return .{
            .backref_max = 0,
            .backref_offset_max = 0,
            .capture_count = 0,
            .disjunction_next = 1,
            .exhausted = false,
            .frame = offset_none,
            .group_depth = 0,
            .mode = mode,
            .named_group_count = 0,
            .named_groups = .empty,
            .named_mode = options.named_mode,
            .named_references = .empty,
            .pattern = pattern,
            .position = 0,
            .reference_last = offset_none,
            .root_branch = offset_none,
            .saw_backslash_k = false,
            .scratch = scratch,
            .term_last = .none,
            .typed = options.typed,
        };
    }

    fn run(validator: *Validator) PatternOutcome {
        assert(validator.position == 0);
        assert(validator.group_depth == 0);

        const length: u32 = @intCast(validator.pattern.len);
        const iterations_max: u32 = @intCast(validator.pattern.len + 1);
        var iterations: u32 = 0;

        while (validator.position < length) : (iterations += 1) {
            if (iterations >= iterations_max) break;

            const before = validator.position;

            if (validator.step()) |err| return .{ .err = err };
            if (validator.exhausted) return .exhausted;

            assert(validator.position > before);
        }

        assert(validator.position == length);

        return validator.finish();
    }

    fn step(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);

        const position = validator.position;
        const byte = validator.pattern[position];

        switch (byte) {
            '(' => return validator.parse_open_group(),
            ')' => return validator.parse_close_group(),
            '|' => {
                validator.position += 1;
                validator.term_last = .none;

                if (validator.frame == offset_none) {
                    validator.root_branch = offset_none;
                } else {
                    validator.scratch.at(GroupFrame, validator.frame).branch = offset_none;
                }

                return null;
            },
            '^', '$' => {
                validator.position += 1;
                validator.term_last = .assertion;

                return null;
            },
            '*', '+', '?' => return validator.parse_simple_quantifier(),
            '{' => return validator.parse_brace(),
            '}', ']' => {
                if (validator.mode != .annex_b) {
                    return .{ .kind = .invalid_pattern, .offset = position };
                }

                validator.position += 1;
                validator.term_last = .quantifiable_atom;

                return null;
            },
            '[' => return validator.parse_class(),
            '\\' => return validator.parse_atom_escape(),
            else => {
                const decoded = escape.decode_scalar_or_byte(validator.pattern, position);

                validator.position += decoded.width;
                validator.term_last = .quantifiable_atom;

                return null;
            },
        }
    }

    fn finish(validator: *const Validator) PatternOutcome {
        assert(validator.position == validator.pattern.len);
        assert((validator.group_depth == 0) == (validator.frame == offset_none));

        if (validator.frame != offset_none) {
            const open = validator.scratch.at(GroupFrame, validator.frame).open_offset;

            return .{ .err = .{ .kind = .invalid_pattern, .offset = open } };
        }

        const check_backref = validator.mode != .annex_b or validator.typed;
        const backref_overflow = check_backref and validator.backref_max > validator.capture_count;

        if (backref_overflow) {
            return .{
                .err = .{
                    .kind = .invalid_pattern,
                    .offset = validator.backref_offset_max,
                },
            };
        }

        if (validator.reference_unresolved()) |offset| {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = offset } };
        }

        return .{
            .ok = .{
                .named_group_count = validator.named_group_count,
                .saw_backslash_k = validator.saw_backslash_k,
            },
        };
    }

    fn push_group(validator: *Validator, kind: GroupKind, open_offset: u32) ?ValidationError {
        assert(open_offset < validator.pattern.len);

        const disjunction = validator.disjunction_next;

        const created = validator.scratch.create(GroupFrame, .{
            .branch = offset_none,
            .disjunction = disjunction,
            .kind = kind,
            .open_offset = open_offset,
            .previous = validator.frame,
        });

        validator.frame = created orelse {
            validator.exhausted = true;

            return null;
        };

        validator.disjunction_next += 1;
        validator.group_depth += 1;
        validator.term_last = .none;

        return null;
    }

    fn parse_open_group(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);
        assert(validator.pattern[validator.position] == '(');

        const open = validator.position;
        const pattern = validator.pattern;
        const plain_capture = open + 1 >= pattern.len or pattern[open + 1] != '?';

        if (plain_capture) {
            validator.capture_count += 1;
            validator.position += 1;

            return validator.push_group(.capturing, open);
        }

        if (open + 2 >= pattern.len) {
            return .{ .kind = .invalid_pattern, .offset = open };
        }

        switch (pattern[open + 2]) {
            ':' => {
                validator.position += 3;

                return validator.push_group(.non_capturing, open);
            },
            '=', '!' => {
                validator.position += 3;

                return validator.push_group(.lookahead, open);
            },
            '<' => {
                if (open + 3 >= pattern.len) {
                    return .{ .kind = .invalid_pattern, .offset = open };
                }

                const lookbehind = pattern[open + 3] == '=' or pattern[open + 3] == '!';

                if (lookbehind) {
                    validator.position += 4;

                    return validator.push_group(.lookbehind, open);
                }

                return validator.parse_named_group_open(open);
            },
            'i', 'm', 's', '-' => return validator.parse_modifier_group_open(open),
            else => return .{ .kind = .invalid_pattern, .offset = open },
        }
    }

    fn parse_named_group_open(validator: *Validator, open_offset: u32) ?ValidationError {
        assert(open_offset + 2 < validator.pattern.len);
        assert(validator.pattern[open_offset + 2] == '<');

        const parsed = validator.parse_name(open_offset + 2);

        const ok = switch (parsed) {
            .ok => |value| value,
            .exhausted => return null,
            .err => |err| return err,
        };

        const branch = validator.ensure_current_branch() orelse return null;
        if (validator.named_group_of(ok.name)) |latest| {
            if (validator.branches_conflict(.{ .first = latest.branch, .second = branch })) {
                return .{ .kind = .invalid_pattern, .offset = open_offset };
            }

            latest.branch = branch;
        } else {
            const hash = std.hash.Fnv1a_32.hash(validator.text_of(ok.name));
            const group: NamedGroup = .{ .branch = branch, .name = ok.name };
            const inserted = validator.named_groups.insert(validator.scratch, hash, group);

            if (inserted == null) {
                validator.exhausted = true;

                return null;
            }
        }

        validator.named_group_count += 1;
        validator.capture_count += 1;
        validator.position = ok.end;

        return validator.push_group(.capturing, open_offset);
    }

    fn parse_modifier_group_open(validator: *Validator, open_offset: u32) ?ValidationError {
        assert(open_offset + 2 < validator.pattern.len);
        assert(validator.pattern[open_offset] == '(');

        const pattern = validator.pattern;
        var cursor = open_offset + 2;
        var add_mask: u8 = 0;

        while (cursor < pattern.len) : (cursor += 1) {
            const bit = modifier_bit(pattern[cursor]) orelse break;

            if ((add_mask & bit) != 0) {
                return .{ .kind = .invalid_pattern, .offset = cursor };
            }

            add_mask |= bit;
        }

        var remove_mask: u8 = 0;
        const has_remove = cursor < pattern.len and pattern[cursor] == '-';

        if (has_remove) {
            cursor += 1;

            while (cursor < pattern.len) : (cursor += 1) {
                const bit = modifier_bit(pattern[cursor]) orelse break;

                if (((add_mask | remove_mask) & bit) != 0) {
                    return .{ .kind = .invalid_pattern, .offset = cursor };
                }

                remove_mask |= bit;
            }
        }

        const empty_modifiers = add_mask == 0 and remove_mask == 0;

        if (empty_modifiers) {
            return .{ .kind = .invalid_pattern, .offset = open_offset };
        }

        const missing_colon = cursor >= pattern.len or pattern[cursor] != ':';

        if (missing_colon) {
            return .{ .kind = .invalid_pattern, .offset = open_offset };
        }

        validator.position = cursor + 1;

        return validator.push_group(.non_capturing, open_offset);
    }

    fn parse_close_group(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);
        assert(validator.pattern[validator.position] == ')');

        if (validator.group_depth == 0) {
            return .{ .kind = .invalid_pattern, .offset = validator.position };
        }

        const closed = validator.scratch.at(GroupFrame, validator.frame).*;

        validator.frame = closed.previous;
        validator.group_depth -= 1;

        validator.position += 1;
        validator.term_last = switch (closed.kind) {
            .capturing, .non_capturing => .quantifiable_atom,
            .lookahead => if (validator.mode == .annex_b) .quantifiable_atom else .assertion,
            .lookbehind => .assertion,
        };

        return null;
    }

    fn parse_simple_quantifier(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);

        if (validator.term_last != .quantifiable_atom) {
            return .{ .kind = .invalid_pattern, .offset = validator.position };
        }

        validator.position += 1;

        const lazy = validator.position < validator.pattern.len and
            validator.pattern[validator.position] == '?';
        if (lazy) validator.position += 1;

        validator.term_last = .quantified;

        assert(validator.term_last == .quantified);

        return null;
    }

    fn parse_brace(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);
        assert(validator.pattern[validator.position] == '{');

        const position = validator.position;

        switch (try_parse_braced_quantifier(validator.pattern, position)) {
            .not_a_quantifier => {
                if (validator.mode != .annex_b) {
                    return .{ .kind = .invalid_pattern, .offset = position };
                }

                validator.position += 1;
                validator.term_last = .quantifiable_atom;

                return null;
            },
            .out_of_order => return .{ .kind = .invalid_pattern, .offset = position },
            .valid => |end| {
                if (validator.term_last != .quantifiable_atom) {
                    return .{ .kind = .invalid_pattern, .offset = position };
                }

                validator.position = end;

                const lazy = validator.position < validator.pattern.len and
                    validator.pattern[validator.position] == '?';
                if (lazy) validator.position += 1;

                validator.term_last = .quantified;

                return null;
            },
        }
    }

    fn parse_class(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);
        assert(validator.pattern[validator.position] == '[');

        const outcome = class.validate_class(
            validator.scratch,
            validator.pattern,
            validator.position,
            validator.mode,
            .{ .named_mode = validator.named_mode, .typed = validator.typed },
        );

        switch (outcome) {
            .ok => |ok| {
                validator.position = ok.end;

                if (ok.saw_backslash_k) validator.saw_backslash_k = true;

                validator.term_last = .quantifiable_atom;

                return null;
            },
            .exhausted => {
                validator.exhausted = true;

                return null;
            },
            .err => |err| return err,
        }
    }

    fn parse_atom_escape(validator: *Validator) ?ValidationError {
        assert(validator.position < validator.pattern.len);
        assert(validator.pattern[validator.position] == '\\');

        const slash_position = validator.position;
        const pattern = validator.pattern;

        if (slash_position + 1 >= pattern.len) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        const next = pattern[slash_position + 1];

        switch (next) {
            'A', 'z', 'Z' => {
                const is_boundary = validator.mode != .annex_b and !validator.typed;

                if (is_boundary) {
                    validator.position += 2;
                    validator.term_last = .assertion;

                    return null;
                }

                return validator.parse_atom_identity_escape(slash_position);
            },
            'b', 'B' => {
                validator.position += 2;
                validator.term_last = .assertion;

                return null;
            },
            'd', 'D', 's', 'S', 'w', 'W', 'f', 'n', 'r', 't', 'v' => {
                validator.position += 2;
                validator.term_last = .quantifiable_atom;

                return null;
            },
            'p', 'P' => return validator.parse_atom_property_escape(slash_position, next == 'P'),
            'c' => return validator.parse_atom_control_escape(slash_position),
            'x' => return validator.parse_atom_hex_escape(slash_position),
            'u' => return validator.parse_atom_unicode_escape(slash_position),
            '0'...'9' => return validator.parse_atom_digit_escape(slash_position),
            'k' => return validator.parse_atom_k_escape(slash_position),
            else => return validator.parse_atom_identity_escape(slash_position),
        }
    }

    fn parse_atom_property_escape(
        validator: *Validator,
        slash_position: u32,
        negated: bool,
    ) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position] == '\\');

        if (validator.mode == .annex_b) {
            if (validator.typed) {
                if (slash_position + 2 < validator.pattern.len) {
                    if (validator.pattern[slash_position + 2] == '{') {
                        return .{ .kind = .invalid_property_escape, .offset = slash_position };
                    }
                }
            }

            validator.position += 2;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        const outcome = escape.parse_property_escape(
            validator.pattern,
            slash_position,
            validator.mode,
            negated,
        );

        switch (outcome) {
            .ok => |ok| {
                validator.position = ok.end;
                validator.term_last = .quantifiable_atom;

                return null;
            },
            .err => |err| return err,
        }
    }

    fn parse_atom_control_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position + 1] == 'c');

        if (slash_position + 2 < validator.pattern.len) {
            if (std.ascii.isAlphabetic(validator.pattern[slash_position + 2])) {
                validator.position += 3;
                validator.term_last = .quantifiable_atom;

                return null;
            }
        }

        if (validator.mode != .annex_b) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        validator.position += 1;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn parse_atom_hex_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position + 1] == 'x');

        if (escape.parse_hex2(validator.pattern, slash_position + 2) != null) {
            validator.position += 4;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        if (validator.mode != .annex_b) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        if (validator.typed) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        validator.position += 2;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn parse_atom_unicode_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position + 1] == 'u');

        if (validator.mode != .annex_b) {
            const span = escape.parse_unicode_escape_unicode_mode(
                validator.pattern,
                slash_position + 2,
            ) orelse return .{ .kind = .invalid_pattern, .offset = slash_position };

            validator.position = span.end;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        if (escape.parse_hex4(validator.pattern, slash_position + 2) != null) {
            validator.position += 6;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        if (validator.typed) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        validator.position += 2;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn parse_atom_digit_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(std.ascii.isDigit(validator.pattern[slash_position + 1]));

        const pattern = validator.pattern;
        const digit = pattern[slash_position + 1];

        if (digit == '0') {
            const strict = validator.mode != .annex_b or validator.typed;

            if (strict) {
                const octal_follow = slash_position + 2 < pattern.len and
                    std.ascii.isDigit(pattern[slash_position + 2]);

                if (octal_follow) {
                    return .{ .kind = .invalid_pattern, .offset = slash_position };
                }
            }

            validator.position += 2;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        var cursor = slash_position + 1;
        var value: u32 = 0;

        while (cursor < pattern.len) : (cursor += 1) {
            if (!std.ascii.isDigit(pattern[cursor])) break;

            value = value *| 10 +| (pattern[cursor] - '0');
        }

        const track_backref = validator.mode != .annex_b or validator.typed;
        const backref_exceeds = track_backref and value > validator.backref_max;

        if (backref_exceeds) {
            validator.backref_max = value;
            validator.backref_offset_max = slash_position;
        }

        validator.position = cursor;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn parse_atom_k_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position + 1] == 'k');

        const parse_named = validator.named_mode or
            (validator.typed and
                slash_position + 2 < validator.pattern.len and
                validator.pattern[slash_position + 2] == '<');

        if (!parse_named) {
            validator.saw_backslash_k = true;
            validator.position += 2;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        const missing_open = slash_position + 2 >= validator.pattern.len or
            validator.pattern[slash_position + 2] != '<';

        if (missing_open) {
            return .{ .kind = .invalid_pattern, .offset = slash_position };
        }

        const parsed = validator.parse_name(slash_position + 2);

        const ok = switch (parsed) {
            .ok => |value| value,
            .exhausted => return null,
            .err => |err| return err,
        };

        if (!validator.reference_held(ok.name)) {
            validator.add_reference(.{
                .name = ok.name,
                .offset = slash_position,
                .previous = validator.reference_last,
            });
        }

        validator.position = ok.end;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn parse_atom_identity_escape(validator: *Validator, slash_position: u32) ?ValidationError {
        assert(slash_position + 1 < validator.pattern.len);
        assert(validator.pattern[slash_position] == '\\');

        if (validator.mode != .annex_b) {
            const next = validator.pattern[slash_position + 1];
            const allowed = escape.is_syntax_character(next) or next == '/';

            if (!allowed) {
                return .{ .kind = .invalid_pattern, .offset = slash_position };
            }

            validator.position += 2;
            validator.term_last = .quantifiable_atom;

            return null;
        }

        const decoded = escape.decode_scalar_or_byte(validator.pattern, slash_position + 1);

        validator.position = slash_position + 1 + decoded.width;
        validator.term_last = .quantifiable_atom;

        return null;
    }

    fn ensure_current_branch(validator: *Validator) ?u32 {
        assert(validator.scratch.used <= validator.scratch.bytes.len);
        assert((validator.group_depth == 0) == (validator.frame == offset_none));

        const scratch = validator.scratch;
        var current: u32 = offset_none;
        var child: u32 = offset_none;
        var frame = validator.frame;
        var depth = validator.group_depth;

        for (0..validator.group_depth + 1) |_| {
            const slot = if (frame == offset_none)
                &validator.root_branch
            else
                &scratch.at(GroupFrame, frame).branch;

            const held = slot.* != offset_none;

            if (!held) {
                const disjunction = if (frame == offset_none)
                    0
                else
                    scratch.at(GroupFrame, frame).disjunction;

                slot.* = scratch.create(Branch, .{
                    .depth = depth,
                    .disjunction = disjunction,
                    .parent = offset_none,
                }) orelse {
                    validator.exhausted = true;

                    return null;
                };
            }

            if (current == offset_none) current = slot.*;
            if (child != offset_none) scratch.at(Branch, child).parent = slot.*;
            if (held) return current;
            if (frame == offset_none) return current;

            child = slot.*;
            depth -= 1;
            frame = scratch.at(GroupFrame, frame).previous;
        }

        unreachable;
    }

    fn branches_conflict(
        validator: *const Validator,
        pair: struct { first: u32, second: u32 },
    ) bool {
        const scratch = validator.scratch;

        assert(pair.first < scratch.used);
        assert(pair.second < scratch.used);

        var branch_left = pair.first;
        var branch_right = pair.second;

        for (0..validator.pattern.len + 1) |_| {
            if (branch_left == branch_right) return true;

            const left = scratch.at(Branch, branch_left);
            const right = scratch.at(Branch, branch_right);

            if (left.depth > right.depth) {
                branch_left = left.parent;
            } else if (right.depth > left.depth) {
                branch_right = right.parent;
            } else {
                if (left.disjunction == right.disjunction) return false;

                branch_left = left.parent;
                branch_right = right.parent;
            }
        }

        unreachable;
    }

    fn parse_name(validator: *Validator, open_position: u32) NameOutcome {
        assert(open_position < validator.pattern.len);
        assert(validator.pattern[open_position] == '<');

        const parsed = escape.parse_group_name(
            validator.pattern,
            open_position,
            validator.scratch.unused(),
        );

        switch (parsed) {
            .ok => |ok| {
                const offset = validator.scratch.keep(ok.length);
                const name: Name = .{ .length = ok.length, .offset = offset };

                return .{ .ok = .{ .end = ok.end, .name = name } };
            },
            .capacity_exceeded => {
                validator.exhausted = true;

                return .exhausted;
            },
            .err => |err| return .{ .err = err },
        }
    }

    fn text_of(validator: *const Validator, name: Name) []const u8 {
        assert(name.length > 0);
        assert(name.offset + name.length <= validator.scratch.used);

        return validator.scratch.bytes[name.offset..][0..name.length];
    }

    fn add_reference(validator: *Validator, reference: NamedReference) void {
        assert(reference.offset < validator.pattern.len);
        assert(reference.previous == validator.reference_last);

        const hash = std.hash.Fnv1a_32.hash(validator.text_of(reference.name));

        const offset = validator.scratch.create(NamedReference, reference) orelse {
            validator.exhausted = true;

            return;
        };

        if (validator.named_references.insert(validator.scratch, hash, offset) == null) {
            validator.exhausted = true;

            return;
        }

        validator.reference_last = offset;
    }

    fn reference_held(validator: *const Validator, name: Name) bool {
        assert(name.length > 0);

        const text = validator.text_of(name);
        const hash = std.hash.Fnv1a_32.hash(text);
        var matches = validator.named_references.find(validator.scratch, hash);

        assert(text.len > 0);

        for (0..validator.pattern.len + 1) |_| {
            const offset = matches.advance(validator.scratch) orelse return false;
            const reference = validator.scratch.at(NamedReference, offset.*);
            if (std.mem.eql(u8, validator.text_of(reference.name), text)) return true;
        }

        unreachable;
    }

    fn reference_unresolved(validator: *const Validator) ?u32 {
        assert(validator.position == validator.pattern.len);

        var unresolved: ?u32 = null;
        var offset = validator.reference_last;

        for (0..validator.pattern.len + 1) |_| {
            if (offset == offset_none) return unresolved;

            const reference = validator.scratch.at(NamedReference, offset);

            if (validator.named_group_of(reference.name) == null) unresolved = reference.offset;

            assert(reference.previous == offset_none or reference.previous < offset);

            offset = reference.previous;
        }

        unreachable;
    }

    fn named_group_of(validator: *const Validator, name: Name) ?*NamedGroup {
        assert(name.length > 0);

        const text = validator.text_of(name);
        const hash = std.hash.Fnv1a_32.hash(text);
        var matches = validator.named_groups.find(validator.scratch, hash);

        assert(text.len > 0);

        for (0..validator.named_group_count + 1) |_| {
            const group = matches.advance(validator.scratch) orelse return null;
            if (std.mem.eql(u8, validator.text_of(group.name), text)) return group;
        }

        unreachable;
    }
};

pub const Outcome = union(enum) {
    exhausted,
    fault: ValidationError,
    valid,
};

const flag_d: u8 = 1 << 0;
const flag_g: u8 = 1 << 1;
const flag_i: u8 = 1 << 2;
const flag_m: u8 = 1 << 3;
const flag_s: u8 = 1 << 4;
const flag_u: u8 = 1 << 5;
const flag_v: u8 = 1 << 6;
const flag_y: u8 = 1 << 7;
const modifier_i: u8 = 1 << 0;
const modifier_m: u8 = 1 << 1;
const modifier_s: u8 = 1 << 2;

pub fn validate(
    scratch: *Scratch,
    literal: []const u8,
    typed: bool,
) Outcome {
    assert(literal.len <= std.math.maxInt(u32));

    const malformed: Outcome = .{ .fault = .{ .kind = .invalid_pattern, .offset = 0 } };
    if (literal.len < 2) return malformed;
    if (literal[0] != '/') return malformed;

    const closing_slash = std.mem.findScalarLast(u8, literal, '/') orelse return malformed;
    if (closing_slash == 0) return malformed;

    assert(closing_slash < literal.len);

    const pattern = literal[1..closing_slash];
    const flags = literal[closing_slash + 1 ..];

    const mode = switch (validate_flags(flags, @intCast(closing_slash + 1))) {
        .ok => |resolved| resolved,
        .err => |err| return .{ .fault = err },
    };

    const named = mode != .annex_b;

    const ok = switch (validate_pattern(scratch, pattern, mode, .{
        .named_mode = named,
        .typed = typed,
    })) {
        .ok => |value| value,
        .exhausted => return .exhausted,
        .err => |err| return .{ .fault = .{ .kind = err.kind, .offset = err.offset + 1 } },
    };

    const renamed = !named and ok.named_group_count > 0 and ok.saw_backslash_k;
    if (!renamed) return .valid;

    return switch (validate_pattern(scratch, pattern, mode, .{
        .named_mode = true,
        .typed = typed,
    })) {
        .ok => .valid,
        .exhausted => .exhausted,
        .err => |err| .{ .fault = .{ .kind = err.kind, .offset = err.offset + 1 } },
    };
}

fn validate_flags(flags: []const u8, base_offset: u32) FlagsOutcome {
    assert(flags.len <= std.math.maxInt(u32));
    assert(base_offset > 0);
    assert(base_offset <= std.math.maxInt(u32) - flags.len);

    var seen: u8 = 0;

    for (flags, 0..) |byte, index| {
        const bit = flag_bit(byte) orelse {
            return .{
                .err = .{
                    .kind = .invalid_flags,
                    .offset = base_offset + @as(u32, @intCast(index)),
                },
            };
        };

        if ((seen & bit) != 0) {
            return .{
                .err = .{
                    .kind = .invalid_flags,
                    .offset = base_offset + @as(u32, @intCast(index)),
                },
            };
        }

        seen |= bit;

        const both_unicode = (seen & flag_u) != 0 and (seen & flag_v) != 0;

        if (both_unicode) {
            return .{
                .err = .{
                    .kind = .invalid_flags,
                    .offset = base_offset + @as(u32, @intCast(index)),
                },
            };
        }
    }

    assert(!((seen & flag_u) != 0 and (seen & flag_v) != 0));

    if ((seen & flag_v) != 0) return .{ .ok = .unicode_sets };
    if ((seen & flag_u) != 0) return .{ .ok = .unicode };
    return .{ .ok = .annex_b };
}

fn flag_bit(byte: u8) ?u8 {
    return switch (byte) {
        'd' => flag_d,
        'g' => flag_g,
        'i' => flag_i,
        'm' => flag_m,
        's' => flag_s,
        'u' => flag_u,
        'v' => flag_v,
        'y' => flag_y,
        else => null,
    };
}

fn modifier_bit(byte: u8) ?u8 {
    return switch (byte) {
        'i' => modifier_i,
        'm' => modifier_m,
        's' => modifier_s,
        else => null,
    };
}

fn validate_pattern(
    scratch: *Scratch,
    pattern: []const u8,
    mode: Mode,
    options: struct { named_mode: bool, typed: bool },
) PatternOutcome {
    assert(pattern.len <= std.math.maxInt(u32));
    if (mode != .annex_b) assert(options.named_mode);

    const released = scratch.used;
    defer scratch.release(released);

    var validator: Validator = .init(scratch, pattern, mode, .{
        .named_mode = options.named_mode,
        .typed = options.typed,
    });

    return validator.run();
}

fn try_parse_braced_quantifier(pattern: []const u8, open_position: u32) BracedQuantifier {
    assert(open_position < pattern.len);
    assert(pattern[open_position] == '{');

    var cursor = open_position + 1;
    const start_min = cursor;

    while (cursor < pattern.len) : (cursor += 1) {
        if (!std.ascii.isDigit(pattern[cursor])) break;
    }

    if (cursor == start_min) return .not_a_quantifier;
    if (cursor >= pattern.len) return .not_a_quantifier;

    const digits_min = pattern[start_min..cursor];

    if (pattern[cursor] == '}') return .{ .valid = cursor + 1 };
    if (pattern[cursor] != ',') return .not_a_quantifier;

    cursor += 1;

    if (cursor >= pattern.len) return .not_a_quantifier;
    if (pattern[cursor] == '}') return .{ .valid = cursor + 1 };

    const start_max = cursor;

    while (cursor < pattern.len) : (cursor += 1) {
        if (!std.ascii.isDigit(pattern[cursor])) break;
    }

    if (cursor == start_max) return .not_a_quantifier;
    if (cursor >= pattern.len) return .not_a_quantifier;
    if (pattern[cursor] != '}') return .not_a_quantifier;

    const digits_max = pattern[start_max..cursor];

    if (decimal_compare(&.{ .left = digits_min, .right = digits_max }) == .gt) return .out_of_order;
    return .{ .valid = cursor + 1 };
}

fn decimal_compare(pair: *const struct { left: []const u8, right: []const u8 }) std.math.Order {
    assert(pair.left.len > 0);
    assert(pair.right.len > 0);

    const left_trimmed = std.mem.trimStart(u8, pair.left, "0");
    const right_trimmed = std.mem.trimStart(u8, pair.right, "0");

    if (left_trimmed.len != right_trimmed.len) {
        return std.math.order(left_trimmed.len, right_trimmed.len);
    }

    return std.mem.order(u8, left_trimmed, right_trimmed);
}

fn expect_valid(literals: []const []const u8) !void {
    assert(literals.len > 0);

    for (literals) |literal| {
        assert(literal.len > 0);

        try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(literal));
    }
}

fn expect_error(literals: []const []const u8, expected: ErrorKind) !void {
    assert(literals.len > 0);

    for (literals) |literal| {
        assert(literal.len <= std.math.maxInt(u32));

        const actual = validate_literal(literal) orelse return error.ExpectedValidationError;

        try std.testing.expectEqual(expected, actual.kind);
        try std.testing.expect(actual.offset <= literal.len);
    }
}

fn validate_literal(literal: []const u8) ?ValidationError {
    assert(literal.len < literal_scratch_size);

    return validate_literal_for(literal, false);
}

fn validate_literal_for(literal: []const u8, typed: bool) ?ValidationError {
    assert(literal.len < literal_scratch_size);

    var bytes: [literal_scratch_size]u8 align(Scratch.alignment) = undefined;
    var scratch: Scratch = .init(&bytes);
    const outcome = validate(&scratch, literal, typed);

    assert(scratch.used == 0);

    return switch (outcome) {
        .exhausted => unreachable,
        .fault => |fault| fault,
        .valid => null,
    };
}

test validate_literal {
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal("/abc/dgimsuy"));
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal("/[a&&b]/dgimsvy"));
    try std.testing.expectEqual(
        ValidationError{ .kind = .invalid_flags, .offset = 4 },
        validate_literal("/a/gg").?,
    );
    try std.testing.expectEqual(
        ValidationError{ .kind = .invalid_flags, .offset = 4 },
        validate_literal("/a/uv").?,
    );
    try std.testing.expectEqual(
        ErrorKind.invalid_pattern,
        validate_literal("/a{2,1}/").?.kind,
    );
    try std.testing.expectEqual(
        ErrorKind.invalid_property_escape,
        validate_literal("/\\p{Nope}/u").?.kind,
    );
    try std.testing.expectEqual(
        properties.PropertyKind.code_point,
        properties.lookup_lone("ASCII"),
    );
}

const literal_scratch_size: u32 = 1 << 20;

test "flags accept distinct dgimsuvy without u and v together" {
    try expect_valid(&.{
        "/a/",
        "/a/d",
        "/a/g",
        "/a/i",
        "/a/m",
        "/a/s",
        "/a/u",
        "/a/v",
        "/a/y",
        "/a/dgimsuy",
        "/a/dgimsvy",
        "/a/yusmigd",
    });

    try expect_error(
        &.{
            "/a/x",
            "/./G",
            "/a/gg",
            "/./gig",
            "/a/uu",
            "/a/vv",
            "/a/uv",
            "/a/vu",
            "/a/guiv",
            "/a/1",
        },
        .invalid_flags,
    );
}

test "modifiers validate ims add and remove rules" {
    try expect_valid(&.{
        "/(?i:a)/",
        "/(?m:a)/",
        "/(?s:a)/",
        "/(?ims:a)/",
        "/(?-i:a)/",
        "/(?-ims:a)/",
        "/(?i-ms:a)/",
        "/(?i-:a)/",
        "/(?ims-:a)/",
        "/(?i:a)+/",
        "/(?i:a)+/u",
        "/(?i:a)+/v",
    });

    try expect_error(
        &.{
            "/(?i-i:a)/",
            "/(?m-m:a)/",
            "/(?s-s:a)/",
            "/(?ims-m:a)/",
            "/(?m-ims:a)/",
            "/(?-:a)/",
            "/(?ii:a)/",
            "/(?-ii:a)/",
            "/(?imsi:a)/",
            "/(?--i:a)/",
            "/(?i-m-s:a)/",
            "/(?ms-i)/",
            "/(?-s)/",
            "/(?i-)/",
            "/(?-d:a)/",
            "/(?-g:a)/",
            "/(?-u:a)/",
            "/(?-v:a)/",
            "/(?-y:a)/",
            "/(?I:a)/",
            "/(?M:a)/",
            "/(?S:a)/",
            "/(?-1:a)/",
            "/(?\\u0069:a)/u",
            "/(?\\u{0073}-s:a)/",
            "/(?s\x00:a)/",
        },
        .invalid_pattern,
    );
}

test "named capturing groups enforce es2025 branch uniqueness and k rules" {
    try expect_valid(&.{
        "/(?<a>x)/",
        "/(?<a>x)\\k<a>/",
        "/\\k<a>(?<a>x)/",
        "/(?<\\u0061>x)\\k<a>/",
        "/(?<\\u{61}>x)\\k<\\u{61}>/",
        "/(?<\\uD801\\uDC00>x)\\k<\\u{10400}>/",
        "/(?<$a_\\u200c\\u200d>x)\\k<$a_\\u200c\\u200d>/",
        "/(?<a>x)|(?<a>y)/",
        "/(?:(?<a>x)|(?<b>y))|(?<a>z)/",
        "/(?:(?<a>x)|(?<a>y))|(?:(?<a>z)|(?<a>w))/",
        "/(?!(?<a>x))|(?<a>y)/",
        "/(?<=(?<a>x)|(?<a>y))/",
        "/\\k/",
        "/\\k<a>/",
        "/\\k<a/",
        "/[\\k]/",
        "/[(?<a>x)]\\k/",
    });

    try expect_error(
        &.{
            "/(?<a>x)(?<a>y)/",
            "/(?<a>x)(?<a>y)/u",
            "/(?<a>x)(?<b>y)(?<a>z)/",
            "/(?<\\u0061>x)(?<a>y)/",
            "/((?<a>x)|(?<a>y))(?<a>z)/",
            "/(?<a>(?<a>x))/",
            "/(?<a>x|(?<a>y))/",
            "/(?=(?<a>x))(?<a>y)/",
            "/(?!(?<a>x))(?<a>y)/",
            "/(?<a>x)(?:a|(?<a>x))/",
            "/(?<=(?<a>x))(?:(?<\\u0061>z))/",
            "/(?<>a)/",
            "/(?<1a>a)/",
            "/(?<:a>a)/",
            "/(?<a:>a)/",
            "/(?<aa)/",
            "/(?<\\u200c>a)/",
            "/(?<\\uD801>a)/",
            "/(?<a\\uDCA4>a)/",
            "/(?<\\u{D801}\\u{DC00}>a)/",
            "/(?<a\\u{110000}>a)/u",
            "/(?<a>x)\\k<b>/",
            "/\\k<a>(?<b>x)/",
            "/\\k<a>/u",
            "/\\k/u",
            "/\\k<>/u",
            "/\\k<a/u",
            "/\\k(?<a>x)/",
            "/\\k<a(?<a>x)/",
            "/\\k<(?<a>x)>/",
            "/(?<a>x)[\\k]/",
            "/[\\k](?<a>x)/",
            "/[\\k]/u",
        },
        .invalid_pattern,
    );
}

test "quantifiers and assertions respect annex b and unicode rules" {
    try expect_valid(&.{
        "/a*/",
        "/a+?/",
        "/a??/",
        "/a{2}/",
        "/a{2,}/",
        "/a{2,3}?/",
        "/a{001,002}/",
        "/a{0,0}/",
        "/(?=a)?/",
        "/(?!a){2,3}/",
        "/{+/",
        "/}+/",
        "/]+/",
        "/{,2}/",
        "/a{1,2/",
        "/a{,2}?/",
    });

    try expect_error(
        &.{
            "/*/",
            "/+/",
            "/?/",
            "/{2}/",
            "/{2,}/",
            "/{2,3}/",
            "/{1,2}?/",
            "/a**/",
            "/a{1,2}??/",
            "/a*{2}/",
            "/a{2,1}/",
            "/a{2,1}/u",
            "/a{002,1}/",
            "/a{100000000000000000000000,99999999999999999999999}/",
            "/^+/",
            "/$*/",
            "/\\b+/",
            "/\\B?/",
            "/(?<=a)?/",
            "/(?<!a){2,3}/",
            "/(?=a)?/u",
            "/(?!a){2,3}/u",
            "/(?<=a)?/u",
            "/(?<!a){2,3}/u",
            "/{/u",
            "/}/u",
            "/]/u",
            "/{}/u",
            "/{,2}/u",
            "/a{1,2/u",
            "/a{1,2/v",
            "/(a/",
            "/a)/",
        },
        .invalid_pattern,
    );
}

test "escapes and classic character classes distinguish annex b from unicode" {
    try expect_valid(&.{
        "/\\0/u",
        "/\\0a/u",
        "/\\00/",
        "/\\08/",
        "/\\1(a)/u",
        "/\\2(a)/",
        "/\\8/",
        "/\\c/",
        "/\\c0/",
        "/\\c+/",
        "/\\x/",
        "/\\u/",
        "/\\u{61}/",
        "/\\uD800/u",
        "/\\uD800\\uDC00/u",
        "/\\uD83D+\\uDE00/u",
        "/\\//u",
        "/[\\-]/u",
        "/[\\d-a]/",
        "/[a-\\d]/",
        "/[\\s-\\d]/",
        "/[a-z-0]/",
        "/[a-z-0]/u",
        "/[---]/u",
        "/[--]/u",
        "/[\\c_-a]/",
        "/[\\c0-\\c1]/",
        "/[A-\\c]/",
        "/[\\b-\\t]/",
        "/[\\B]/",
        "/[\\00]/",
        "/[\\uD800\\uDC00-\\uFFFF]/",
        "/[a-\u{1f600}]/",
        "/[\u{1f600}-\u{1f601}]/u",
        "/[]/",
        "/[^]/",
        "/[[]/",
        "/[[]/u",
    });

    try expect_error(
        &.{
            "/\\/",
            "/\\-/u",
            "/\\-/v",
            "/\\M/u",
            "/\\1/u",
            "/\\2(a)/u",
            "/\\8/u",
            "/\\00/u",
            "/\\08/u",
            "/\\c0/u",
            "/\\x4/u",
            "/\\u123/u",
            "/\\u{110000}/u",
            "/\\u{1,}/u",
            "/\\u{1F_639}/u",
            "/\\u{}/u",
            "/\\u{2,1}/",
            "/\\q{a}/v",
            "/(?:a)\\1/u",
            "/(?i:a)\\1/u",
            "/[z-a]/",
            "/[z-a]/u",
            "/[\\d-a]/u",
            "/[a-\\d]/u",
            "/[\\s-\\d]/u",
            "/[--\\d]/u",
            "/[--\\p{Hex}]/u",
            "/[\\p{Hex}--]/u",
            "/[\\c0]/u",
            "/[\\c_]/u",
            "/[\\c-a]/",
            "/[a-\\c]/",
            "/[\\c_-\\x10]/",
            "/[a-\\c0]/",
            "/[\\c1-\\c0]/",
            "/[\\101-\\100]/",
            "/[\\400-\\010]/",
            "/[\\t-\\b]/",
            "/[\\B]/u",
            "/[\\1]/u",
            "/[\\00]/u",
            "/[\\uD800\\uDC00-\\uFFFF]/u",
            "/[\u{1f600}-a]/",
            "/[\u{1f600}-\u{1f601}]/",
            "/[a/",
            "/[a-/",
        },
        .invalid_pattern,
    );
}

test "unicode sets mode validates nested classes, set operations, and strings" {
    try expect_valid(&.{
        "/[]/v",
        "/[^]/v",
        "/[[]]/v",
        "/[^^]/v",
        "/[a-z]/v",
        "/[a-z0-9]/v",
        "/[a-z\\d]/v",
        "/[a&&b]/v",
        "/[a&&b&&c]/v",
        "/[a--b]/v",
        "/[a--b--c]/v",
        "/[[a-z]&&[b]]/v",
        "/[a--[b--c]]/v",
        "/[a&&\\p{ASCII}]/v",
        "/[\\---a]/v",
        "/[a\\--b]/v",
        "/[\\--\\-]/v",
        "/[!-\\-]/v",
        "/[a&\\&]/v",
        "/[a&&\\&]/v",
        "/[a--\\-]/v",
        "/[\\&\\-\\!\\#\\%\\,\\:\\;\\<\\=\\>\\@\\`\\~]/v",
        "/[\\q{a}]/v",
        "/[\\q{a|b}]/v",
        "/[\\q{}]/v",
        "/[\\q{|}]/v",
        "/[\\q{a\\-b}]/v",
        "/[\\q{^}]/v",
        "/[\\q{\\|}]/v",
        "/[^\\q{a}]/v",
        "/[^\\q{a|b}]/v",
        "/[^\\q{\\uD83D\\uDE00}]/v",
        "/\\p{RGI_Emoji}/v",
        "/[\\p{RGI_Emoji}]/v",
        "/[^[\\p{RGI_Emoji}&&\\p{ASCII}]]/v",
        "/[^[\\p{ASCII}--\\p{RGI_Emoji}]]/v",
    });

    try expect_error(
        &.{
            "/[(]/v",
            "/[)]/v",
            "/[[]/v",
            "/[{]/v",
            "/[}]/v",
            "/[/]/v",
            "/[-]/v",
            "/[|]/v",
            "/[&&]/v",
            "/[!!]/v",
            "/[##]/v",
            "/[$$]/v",
            "/[%%]/v",
            "/[**]/v",
            "/[++]/v",
            "/[,,]/v",
            "/[..]/v",
            "/[::]/v",
            "/[;;]/v",
            "/[<<]/v",
            "/[==]/v",
            "/[>>]/v",
            "/[??]/v",
            "/[@@]/v",
            "/[``]/v",
            "/[~~]/v",
            "/[^^^]/v",
            "/[_^^]/v",
            "/[\\_]/v",
            "/[a-z&&b]/v",
            "/[a-z--b]/v",
            "/[a&&b--c]/v",
            "/[a--b&&c]/v",
            "/[ab&&c]/v",
            "/[a&&bc]/v",
            "/[a&&&b]/v",
            "/[a---b]/v",
            "/[a-b-c]/v",
            "/[a-]/v",
            "/[-a]/v",
            "/[a&&]/v",
            "/[a--]/v",
            "/[&&a]/v",
            "/[--a]/v",
            "/[z-\\-]/v",
            "/[a--b-c]/v",
            "/[a&&b-c]/v",
            "/[\\q]/v",
            "/[\\q{a]/v",
            "/[\\q{\\d}]/v",
            "/[\\q{a-b}]/v",
            "/[\\q{&&}]/v",
            "/[\\q{^^}]/v",
            "/[\\q{a}-b]/v",
            "/[a-\\q{b}]/v",
            "/[[a]-b]/v",
            "/[a-[b]]/v",
            "/[^\\q{}]/v",
            "/[^\\q{a|}]/v",
            "/[^\\q{ab}]/v",
        },
        .invalid_pattern,
    );
}

test "property escapes validate unicode 17 tables and string property restrictions" {
    try expect_valid(&.{
        "/\\p{ASCII}/u",
        "/\\P{ASCII}/u",
        "/\\p{Any}/u",
        "/\\p{Assigned}/u",
        "/\\p{White_Space}/u",
        "/\\p{WSpace}/u",
        "/\\p{space}/u",
        "/\\p{Lu}/u",
        "/\\p{Uppercase_Letter}/u",
        "/\\p{cntrl}/u",
        "/\\p{digit}/u",
        "/\\p{punct}/u",
        "/\\p{General_Category=Letter}/u",
        "/\\p{gc=Combining_Mark}/u",
        "/\\p{Script=Latin}/u",
        "/\\p{sc=Beria_Erfe}/u",
        "/\\p{sc=Berf}/u",
        "/\\p{sc=Sidetic}/u",
        "/\\p{sc=Tai_Yo}/u",
        "/\\p{sc=Tolong_Siki}/u",
        "/\\p{Script_Extensions=Unknown}/u",
        "/\\p{scx=Zzzz}/u",
        "/\\p{Basic_Emoji}/v",
        "/\\p{Emoji_Keycap_Sequence}/v",
        "/\\p{RGI_Emoji_Modifier_Sequence}/v",
        "/\\p{RGI_Emoji_Flag_Sequence}/v",
        "/\\p{RGI_Emoji_Tag_Sequence}/v",
        "/\\p{RGI_Emoji_ZWJ_Sequence}/v",
        "/\\p{RGI_Emoji}/v",
        "/\\p{Nope}/",
    });

    try expect_error(
        &.{
            "/\\p{Nope}/u",
            "/\\P{Nope}/u",
            "/\\p{}/u",
            "/\\p{/u",
            "/\\p}/u",
            "/\\p/u",
            "/\\PL/u",
            "/\\p{=Letter}/u",
            "/\\p{=}/u",
            "/\\p{General_Category=}/u",
            "/\\p{General_Category}/u",
            "/\\p{Script}/u",
            "/\\p{Script_Extensions}/u",
            "/\\p{General_Category:Letter}/u",
            "/\\p{^General_Category=Letter}/u",
            "/\\p{ Lowercase }/u",
            "/\\p{lowercase}/u",
            "/\\p{ASCII=Yes}/u",
            "/\\p{Block=Adlam}/u",
            "/\\p{Line_Break=Alphabetic}/u",
            "/\\p{Composition_Exclusion}/u",
            "/\\p{sc=Hrkt}/u",
            "/\\p{sc=Katakana_Or_Hiragana}/u",
            "/\\p{Basic_Emoji}/u",
            "/\\P{Basic_Emoji}/v",
            "/[^\\p{Basic_Emoji}]/v",
            "/\\p{RGI_Emoji}/u",
            "/\\P{RGI_Emoji}/v",
            "/[^\\p{RGI_Emoji}]/v",
            "/[^[\\p{RGI_Emoji}&&\\q{ab}]]/v",
            "/[^[\\p{RGI_Emoji}--\\p{RGI_Emoji}]]/v",
        },
        .invalid_property_escape,
    );
}

test "bounds and malformed literals fail safely without panicking" {
    try expect_error(&.{ "", "/", "abc", "abc/" }, .invalid_pattern);

    var deep_groups: [1200]u8 = undefined;

    deep_groups[0] = '/';

    for (0..520) |index| {
        deep_groups[1 + index] = '(';
        deep_groups[1 + 520 + index] = ')';
    }

    deep_groups[1 + 1040] = '/';

    try std.testing.expectEqual(
        @as(?ValidationError, null),
        validate_literal(deep_groups[0 .. 1 + 1041]),
    );

    var deep_classes: [600]u8 = undefined;

    deep_classes[0] = '/';

    for (0..260) |index| {
        deep_classes[1 + index] = '[';
        deep_classes[1 + 260 + index] = ']';
    }

    deep_classes[1 + 520] = '/';
    deep_classes[1 + 521] = 'v';

    try std.testing.expectEqual(
        @as(?ValidationError, null),
        validate_literal(deep_classes[0 .. 1 + 522]),
    );
}

test validate_literal_for {
    try std.testing.expectEqual(
        @as(?ValidationError, null),
        validate_literal_for("/(a)\\1/", true),
    );
    try std.testing.expectEqual(
        ErrorKind.invalid_pattern,
        validate_literal_for("/\\1/", true).?.kind,
    );
    try std.testing.expectEqual(
        @as(?ValidationError, null),
        validate_literal_for("/\\1/", false),
    );
}

test "buffer boundary escapes are assertions under u and v flags" {
    try expect_valid(&.{
        "/\\A/u",
        "/\\z/u",
        "/\\Z/u",
        "/\\A/v",
        "/\\z/v",
        "/\\Z/v",
        "/\\Aa\\z/u",
        "/\\Aa\\Z/v",
        "/\\A+/",
        "/\\z?/",
        "/\\Z*/",
        "/[\\A\\z\\Z]/",
    });

    try expect_error(
        &.{
            "/\\A+/u",
            "/\\z?/u",
            "/\\Z*/u",
            "/\\A{1}/u",
            "/\\A+/v",
            "/\\z?/v",
            "/\\Z*/v",
            "/[\\A]/u",
            "/[\\z]/u",
            "/[\\Z]/u",
            "/[\\A]/v",
            "/[\\z]/v",
            "/[\\Z]/v",
        },
        .invalid_pattern,
    );
}

test "typescript regex validation rejects annex b escapes while preserving js and v-class" {
    const ts_ok = [_][]const u8{
        "/(a)\\1/",
        "/\\1(a)/",
        "/\\0/",
        "/\\0a/",
        "/[\\0]/",
        "/[\\0-\\x1f]/",
        "/\\-/",
        "/\\:/",
        "/\\p{L}/u",
        "/\\u{61}/u",
        "/(?<a>x)\\k<a>/",
        "/\\k<a>(?<a>x)/",
        "/[?&]/v",
    };

    for (ts_ok) |literal| {
        try std.testing.expectEqual(
            @as(?ValidationError, null),
            validate_literal_for(literal, true),
        );
    }

    const ts_bad_pattern = [_][]const u8{
        "/\\1/",
        "/\\8/",
        "/(a)\\2/",
        "/\\00/",
        "/\\08/",
        "/[\\00]/",
        "/[\\1]/",
        "/\\u{61}/",
        "/\\u{10000}[\\u{10000}]/",
        "/[\\u{10000}]/",
        "/\\k<a>/",
    };

    for (ts_bad_pattern) |literal| {
        const err = validate_literal_for(literal, true) orelse return error.ExpectedValidationError;

        try std.testing.expectEqual(ErrorKind.invalid_pattern, err.kind);
        try std.testing.expectEqual(
            @as(?ValidationError, null),
            validate_literal_for(literal, false),
        );
    }

    const ts_bad_property = [_][]const u8{
        "/\\p{L}/",
        "/\\P{L}/",
        "/[\\p{L}]/",
        "/\\p{0}/",
        "/\\p{2,3}/",
        "/\\P{1}/",
        "/\\p{/",
        "/[\\p{]/",
    };

    for (ts_bad_property) |literal| {
        const err = validate_literal_for(literal, true) orelse return error.ExpectedValidationError;

        try std.testing.expectEqual(ErrorKind.invalid_property_escape, err.kind);
        try std.testing.expectEqual(
            @as(?ValidationError, null),
            validate_literal_for(literal, false),
        );
    }
}

test "typescript regex rejects incomplete escapes, class 8/9, and control underscore range" {
    const ts_bad = [_][]const u8{
        "/\\x/",
        "/\\xg/",
        "/\\x4/",
        "/\\u/",
        "/\\u12/",
        "/[\\x]/",
        "/[\\u12]/",
        "/\\u{/",
        "/\\u{12/",
        "/[\\u{]/",
        "/[\\8]/",
        "/[\\9]/",
        "/[\\c_-\\[]/",
        "/[\\c9-5]/",
    };

    for (ts_bad) |literal| {
        const err = validate_literal_for(literal, true) orelse return error.ExpectedValidationError;

        try std.testing.expectEqual(ErrorKind.invalid_pattern, err.kind);
        try std.testing.expectEqual(
            @as(?ValidationError, null),
            validate_literal_for(literal, false),
        );
    }

    try std.testing.expectEqual(
        @as(?ValidationError, null),
        validate_literal_for("/[\\c_-a]/", true),
    );
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal_for("/\\p/", true));
}

test "regex past validator fixed capacity does not report invalid syntax" {
    const gpa = std.testing.allocator;
    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);

    try buffer.append(gpa, '/');

    for (0..600) |_| try buffer.append(gpa, '(');

    try buffer.append(gpa, 'a');

    for (0..600) |_| try buffer.append(gpa, ')');

    try buffer.append(gpa, '/');
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(buffer.items));

    buffer.clearRetainingCapacity();

    try buffer.append(gpa, '/');

    for (0..600) |index| {
        try buffer.print(gpa, "(?<g{d}>a)", .{index});
    }

    try buffer.append(gpa, '/');
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(buffer.items));

    buffer.clearRetainingCapacity();

    try buffer.append(gpa, '/');

    for (0..1100) |index| {
        if (index > 0) try buffer.append(gpa, '|');

        try buffer.appendSlice(gpa, "(?<g>a)");
    }

    try buffer.append(gpa, '/');
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(buffer.items));

    buffer.clearRetainingCapacity();

    try buffer.append(gpa, '/');

    for (0..300) |index| try buffer.print(gpa, "\\k<g{d}>", .{index});
    for (0..300) |index| try buffer.print(gpa, "(?<g{d}>a)", .{index});

    try buffer.append(gpa, '/');
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(buffer.items));

    buffer.clearRetainingCapacity();

    try buffer.appendSlice(gpa, "/(?<");

    for (0..9000) |_| try buffer.append(gpa, 'a');

    try buffer.appendSlice(gpa, ">x)/");
    try std.testing.expectEqual(@as(?ValidationError, null), validate_literal(buffer.items));
}

test "a pattern that outgrows its scratch is refused and releases it" {
    const patterns = [_][]const u8{
        "/((((((((a))))))))/",
        "/(?<first>a)(?<second>b)/",
        "/\\k<first>(?<first>b)/",
        "/[[[[[[[[a]]]]]]]]/v",
    };

    for (patterns) |pattern| {
        var bytes: [literal_scratch_size]u8 align(Scratch.alignment) = undefined;
        var size: u32 = Scratch.alignment;

        for (0..literal_scratch_size) |_| {
            var scratch: Scratch = .init(bytes[0..size]);
            const outcome = validate(&scratch, pattern, false);

            try std.testing.expectEqual(0, scratch.used);

            if (outcome != .exhausted) {
                try std.testing.expectEqual(Outcome.valid, outcome);

                break;
            }

            size += Scratch.alignment;
        } else return error.TestUnexpectedResult;

        try std.testing.expect(size > Scratch.alignment);
    }
}

test "a group name repeats only where no single match takes both" {
    const Repeated = struct {
        fault: ?u32,
        literal: []const u8,
    };

    const cases = [_]Repeated{
        .{ .fault = null, .literal = "/(?<a>x)|(?<a>y)/" },
        .{ .fault = null, .literal = "/(?:(?<a>x)|y)(?:z)|(?<a>y)/" },
        .{ .fault = null, .literal = "/(?:(?<a>x)|(?<a>y)|(?:b|(?<a>z)))/" },
        .{ .fault = 8, .literal = "/(?<a>x)(?<a>y)/" },
        .{ .fault = 22, .literal = "/(?<a>x)|(?:(?<a>y)|b)(?<a>z)/" },
        .{ .fault = 6, .literal = "/(?<a>(?<a>y))/" },
        .{ .fault = 18, .literal = "/(?:(?<a>x)|y)(?:z(?<a>y)|b)/" },
    };

    for (cases) |case| {
        const checked = validate_literal(case.literal);
        const offset = if (checked) |held| held.offset else null;

        try std.testing.expectEqual(case.fault, offset);
    }
}
