const std = @import("std");
const assert = std.debug.assert;
const builtin = @import("builtin");
const log = @import("../../stdx.zig").log;
const expect = std.testing.expect;
const expectEqualStrings = std.testing.expectEqualStrings;
pub const Platform = enum { posix, windows };
pub const CapacityError = error{Overflow};

pub const Join = struct {
    base: []const u8,
    relative: []const u8,
};

pub const Pair = struct {
    left: []const u8,
    right: []const u8,
};

pub const Push = struct {
    base: []const u8,
    name: []const u8,
};

pub const Under = struct {
    directory: []const u8,
    path: []const u8,
};

const Folded = struct {
    length: u32,
    point: u32,
};

const Segment = struct {
    offset: u32,
    text: []const u8,
};

const Verbatim = struct {
    prefix: []const u8,
    skipped: u32,
};

pub fn PathType(comptime platform: Platform) type {
    return struct {
        pub const Segments = struct {
            held: []const u8,
            offset: u32,
            remaining: u32,

            pub fn next(iterator: *Segments) ?[]const u8 {
                const segment = iterator.next_positioned() orelse return null;

                assert(segment.text.len > 0);

                return segment.text;
            }

            fn next_positioned(iterator: *Segments) ?Segment {
                assert(iterator.held.len <= std.math.maxInt(u32));
                assert(iterator.remaining <= segment_count_max(iterator.held));

                if (iterator.remaining == 0) return null;

                for (0..iterator.held.len + 2) |_| {
                    if (iterator.offset > iterator.held.len) return null;

                    const start = iterator.offset;
                    const end = separator_after(iterator.held, start);

                    iterator.offset = end + 1;

                    if (end > start) {
                        iterator.remaining -= 1;

                        return .{ .offset = start, .text = iterator.held[start..end] };
                    }
                }

                unreachable;
            }
        };

        const Shape = struct {
            rooted: u32,
            body: u32,
            current: bool,
            verbatim: bool,
        };

        const Prefix = struct {
            end: u32,
            disk: bool,
            verbatim: bool,
        };

        pub const Component = struct {
            kind: Kind,
            text: []const u8,

            pub const Kind = enum {
                current,
                normal,
                parent,
                prefix,
                root,

                pub fn rank(kind: Kind) u8 {
                    return switch (kind) {
                        .prefix => 0,
                        .root => 1,
                        .current => 2,
                        .parent => 3,
                        .normal => 4,
                    };
                }
            };
        };

        pub const Components = struct {
            held: []const u8,
            offset: u32,
            prefix: Prefix,
            stage: Stage,

            const Stage = enum { body, prefix, start };

            pub fn of(held: []const u8) Components {
                assert(held.len <= std.math.maxInt(u32));

                return .{ .held = held, .offset = 0, .prefix = prefix_of(held), .stage = .prefix };
            }

            pub fn next(components: *Components) ?Component {
                if (components.stage == .prefix) {
                    const end = components.prefix.end;

                    components.stage = .start;
                    components.offset = end;

                    if (end > 0) return .{ .kind = .prefix, .text = components.held[0..end] };
                }

                if (components.stage == .start) {
                    components.stage = .body;

                    if (components.start_next()) |component| return component;
                }

                return components.body_next();
            }

            fn start_next(components: *Components) ?Component {
                const held = components.held;
                const prefix = components.prefix;
                const offset = components.offset;
                const physical = offset < held.len and separator_in(held[offset], prefix.verbatim);

                if (physical) {
                    components.offset += 1;

                    return .{ .kind = .root, .text = separator_text };
                }

                if (prefix.end > 0) {
                    if (prefix.disk) return null;
                    if (prefix.verbatim) return null;
                    return .{ .kind = .root, .text = separator_text };
                }

                const dotted = held.len > 0 and held[0] == '.';
                const alone = held.len == 1 or (held.len > 1 and is_separator(held[1]));

                if (!dotted) return null;
                if (!alone) return null;

                components.offset = 1;

                return .{ .kind = .current, .text = "." };
            }

            fn body_next(components: *Components) ?Component {
                const held = components.held;
                const verbatim_only = components.prefix.verbatim;

                for (0..held.len + 1) |_| {
                    if (components.offset >= held.len) return null;

                    const start = components.offset;
                    const end = separator_from(held, start, verbatim_only);
                    const part = held[start..end];

                    components.offset = if (end < held.len) end + 1 else end;

                    if (part.len == 0) continue;
                    if (std.mem.eql(u8, part, "..")) return .{ .kind = .parent, .text = part };

                    if (std.mem.eql(u8, part, ".")) {
                        if (verbatim_only) return .{ .kind = .current, .text = part };

                        continue;
                    }

                    return .{ .kind = .normal, .text = part };
                }

                unreachable;
            }
        };

        const Assembled = struct {
            target: []u8,
            length: u32,

            fn held(assembled: *const Assembled) []const u8 {
                return assembled.target[0..assembled.length];
            }

            fn appended(assembled: *Assembled, bytes: []const u8) error{Overflow}!void {
                assert(bytes.len <= std.math.maxInt(u32));

                assembled.length = try written(assembled.target, assembled.length, bytes);
            }

            fn separator_needed(assembled: *const Assembled) bool {
                const bytes = assembled.held();
                if (bytes.len == 0) return false;
                if (is_separator(bytes[bytes.len - 1])) return false;

                const prefix = prefix_of(bytes);
                return !prefix.disk or prefix.end < bytes.len;
            }

            fn path_pushed(assembled: *Assembled, text: []const u8) error{Overflow}!void {
                assert(text.len <= std.math.maxInt(u32));

                const prefix = prefix_of(text);
                const after_prefix = prefix.end < text.len;
                const physical = after_prefix and separator_in(text[prefix.end], prefix.verbatim);
                const rooted = physical or (prefix.end > 0 and !prefix.disk);
                const replaced = if (platform == .posix) rooted else prefix.end > 0;
                const kept_verbatim = prefix_of(assembled.held()).verbatim and text.len > 0;

                if (replaced) {
                    assembled.length = 0;
                } else if (kept_verbatim) {
                    return assembled.verbatim_pushed(text);
                } else {
                    if (rooted) {
                        assembled.length = prefix_of(assembled.held()).end;
                    } else if (assembled.separator_needed()) {
                        try assembled.appended(separator_text);
                    } else {}
                }

                try assembled.appended(text);
            }

            fn verbatim_pushed(assembled: *Assembled, text: []const u8) error{Overflow}!void {
                assert(text.len > 0);

                var rebuilt_bytes: [path_bytes_max * 2]u8 = undefined;
                var rebuilt: Rebuilt = .{ .target = &rebuilt_bytes };
                var held_components: Components = .of(assembled.held());

                for (0..assembled.length + 2) |_| {
                    const component = held_components.next() orelse break;

                    try rebuilt.component_pushed(&component);
                } else unreachable;

                var text_components: Components = .of(text);

                for (0..text.len + 2) |_| {
                    const component = text_components.next() orelse break;

                    switch (component.kind) {
                        .current => {},
                        .normal, .prefix => try rebuilt.component_pushed(&component),
                        .parent => rebuilt.normal_popped(),
                        .root => {
                            rebuilt.prefix_kept();
                            try rebuilt.component_pushed(&component);
                        },
                    }
                } else unreachable;

                assembled.length = 0;

                try assembled.appended(rebuilt.held());
            }
        };

        const Rebuilt = struct {
            target: []u8,
            floor: u32 = 0,
            length: u32 = 0,
            prefix_end: u32 = 0,
            separated: bool = false,

            fn held(rebuilt: *const Rebuilt) []const u8 {
                return rebuilt.target[0..rebuilt.length];
            }

            fn component_pushed(
                rebuilt: *Rebuilt,
                component: *const Component,
            ) error{Overflow}!void {
                assert(component.text.len <= std.math.maxInt(u32));

                const joined = rebuilt.separated and component.kind != .root;

                if (joined) {
                    rebuilt.length = try written(rebuilt.target, rebuilt.length, separator_text);
                }

                rebuilt.length = try written(rebuilt.target, rebuilt.length, component.text);

                rebuilt.separated = switch (component.kind) {
                    .current, .normal, .parent => true,
                    .prefix => !prefix_of(component.text).disk,
                    .root => false,
                };

                if (component.kind == .prefix) rebuilt.prefix_end = rebuilt.length;
                if (component.kind == .current) return;
                if (component.kind == .normal) return;
                if (component.kind == .parent) return;

                rebuilt.floor = rebuilt.length;
            }

            fn prefix_kept(rebuilt: *Rebuilt) void {
                rebuilt.length = rebuilt.prefix_end;
                rebuilt.floor = rebuilt.prefix_end;
                rebuilt.separated = rebuilt.prefix_end > 0;
            }

            fn normal_popped(rebuilt: *Rebuilt) void {
                if (rebuilt.length == rebuilt.floor) return;

                assert(rebuilt.length > rebuilt.floor);

                const tail = rebuilt.target[rebuilt.floor..rebuilt.length];
                const separator_at = std.mem.findScalarLast(u8, tail, separator_native);
                const after = if (separator_at) |at| at + 1 else 0;
                const start: u32 = rebuilt.floor + @as(u32, @intCast(after));
                const last = rebuilt.target[start..rebuilt.length];
                if (std.mem.eql(u8, last, ".")) return;
                if (std.mem.eql(u8, last, "..")) return;

                const kept = if (start > rebuilt.floor) start - 1 else start;
                const prefix_last = rebuilt.floor == rebuilt.prefix_end;

                rebuilt.length = kept;
                rebuilt.separated = kept > rebuilt.floor or prefix_last;

                assert(rebuilt.length >= rebuilt.floor);
            }
        };

        const separator_native: u8 = if (platform == .windows) '\\' else '/';
        const separator_text: []const u8 = if (platform == .windows) "\\" else "/";
        const separators = if (platform == .windows) "/\\" else "/";

        pub fn order(pair: *const Pair) std.math.Order {
            assert(pair.left.len <= std.math.maxInt(u32));
            assert(pair.right.len <= std.math.maxInt(u32));

            var lefts: Components = .of(pair.left);
            var rights: Components = .of(pair.right);

            for (0..pair.left.len + pair.right.len + 2) |_| {
                const left_next = lefts.next();
                const right_next = rights.next();
                const held_left = left_next orelse return if (right_next == null) .eq else .lt;
                const held_right = right_next orelse return .gt;
                const rank = std.math.order(held_left.kind.rank(), held_right.kind.rank());

                if (rank != .eq) return rank;

                const text = std.mem.order(u8, held_left.text, held_right.text);

                if (text != .eq) return text;
            }

            unreachable;
        }

        pub fn is_separator(byte: u8) bool {
            if (byte == separator) return true;
            if (platform == .windows) return byte == '\\';
            return false;
        }

        pub fn is_absolute(held: []const u8) bool {
            assert(held.len <= std.math.maxInt(u32));

            if (held.len == 0) return false;
            if (platform == .posix) return is_separator(held[0]);

            const prefix = prefix_of(held);

            assert(prefix.end <= held.len);

            if (prefix.end == 0) return false;
            if (!prefix.disk) return true;
            return held.len > prefix.end and is_separator(held[prefix.end]);
        }

        pub fn is_rooted(held: []const u8) bool {
            assert(held.len <= std.math.maxInt(u32));

            const rooted = root_end(held) > 0;

            if (is_absolute(held)) assert(rooted);

            return rooted;
        }

        pub fn directory_of(held: []const u8) []const u8 {
            assert(held.len <= std.math.maxInt(u32));

            const root = root_end(held);

            assert(root <= held.len);

            for (0..held.len - root) |step| {
                const index = held.len - 1 - step;
                if (is_separator(held[index])) return held[0..index];
            }

            if (root > 0) return held[0..root];
            return ".";
        }

        pub fn trimmed(held: []const u8) []const u8 {
            assert(held.len <= std.math.maxInt(u32));

            const root = root_end(held);
            const end = trimmed_length(held, root);

            assert(end >= root);

            return held[0..end];
        }

        pub fn join(target: []u8, parts: *const Join) CapacityError!u32 {
            assert(target.len <= std.math.maxInt(u32));
            assert(parts.base.len <= std.math.maxInt(u32));

            if (is_absolute(parts.relative)) return written(target, 0, parts.relative);

            if (platform == .windows) {
                if (prefix_of(parts.relative).end > 0) return written(target, 0, parts.relative);
            }

            const rooted_relative = platform == .windows and
                parts.relative.len > 0 and
                is_separator(parts.relative[0]);

            var length: u32 = 0;
            var tail = parts.relative;

            if (rooted_relative) {
                const base_prefix = prefix_of(parts.base);
                const root_separator = if (base_prefix.verbatim) "\\" else parts.relative[0..1];

                length = try written(target, 0, parts.base[0..base_prefix.end]);
                length = try written(target, length, root_separator);
                tail = parts.relative[1..];
            } else {
                length = try written(target, 0, trimmed(parts.base));
            }

            var pieces = std.mem.splitAny(u8, tail, separators);

            for (0..tail.len + 1) |_| {
                const part = pieces.next() orelse break;
                if (part.len == 0) continue;
                if (std.mem.eql(u8, part, ".")) continue;

                if (std.mem.eql(u8, part, "..")) {
                    length = try parent_climbed(target, length);

                    continue;
                }

                length = try part_appended(target, length, part);
            }

            assert(length <= target.len);

            return length;
        }

        fn parent_climbed(target: []u8, length: u32) error{Overflow}!u32 {
            assert(length <= target.len);

            const root = root_end(target[0..length]);
            var end = length;

            for (0..length + 1) |_| {
                end = trimmed_length(target[0..end], root);

                if (end == root) {
                    if (root > 0) return end;
                    return part_appended(target, end, "..");
                }

                const start = component_start_last(target[0..end], root);
                const last = target[start..end];

                assert(start < end);
                assert(last.len > 0);

                if (std.mem.eql(u8, last, ".")) {
                    end = trimmed_length(target[0..start], root);

                    continue;
                }

                if (std.mem.eql(u8, last, "..")) return part_appended(target, end, "..");
                return trimmed_length(target[0..start], root);
            }

            unreachable;
        }

        pub fn popped(held: []const u8) ?[]const u8 {
            assert(held.len <= std.math.maxInt(u32));

            const shape = shape_of(held);
            const end = body_trimmed(held, shape, @intCast(held.len));

            assert(end >= shape.body);

            if (end == shape.body) {
                if (!shape.current) return null;
                return held[0..shape.rooted];
            }

            const start = component_start(held, shape, end);
            const parent = body_trimmed(held, shape, start);

            assert(parent <= start);
            assert(parent >= shape.body);

            return held[0..parent];
        }

        pub fn pushed(target: []u8, parts: *const Push) CapacityError!u32 {
            assert(target.len <= std.math.maxInt(u32));
            assert(parts.base.len <= std.math.maxInt(u32));

            const base = parts.base;
            const name = parts.name;

            assert(name.len > 0);
            assert(!is_absolute(name));

            var length = try written(target, 0, base);
            const open = base.len > 0 and !is_separator(base[base.len - 1]);

            if (open) {
                const drive_only = platform == .windows and base.len == 2 and base[1] == ':';

                if (!drive_only) length = try written(target, length, &.{separator_native});
            }

            length = try written(target, length, name);

            assert(length == base.len + name.len or length == base.len + name.len + 1);

            return length;
        }

        pub fn components_joined(target: []u8, parts: *const Join) CapacityError!u32 {
            assert(target.len <= std.math.maxInt(u32));
            assert(parts.base.len <= std.math.maxInt(u32));

            var joined_bytes: [path_bytes_max * 2]u8 = undefined;
            var joined: Assembled = .{ .target = &joined_bytes, .length = 0 };

            try joined.appended(parts.base);
            try joined.path_pushed(parts.relative);

            var collected: Assembled = .{ .target = target, .length = 0 };
            var components: Components = .of(joined.held());

            for (0..joined.length + 2) |_| {
                const component = components.next() orelse break;

                try collected.path_pushed(component.text);
            } else unreachable;

            assert(collected.length <= target.len);

            return collected.length;
        }

        fn parent_of(held: []const u8) []const u8 {
            assert(held.len <= std.math.maxInt(u32));

            const end = parent_end(held);

            assert(end <= held.len);

            return held[0..end];
        }

        pub fn segments(held: []const u8) Segments {
            assert(held.len <= std.math.maxInt(u32));

            const start = root_end(held);

            assert(start <= held.len);

            return .{
                .held = held,
                .offset = start,
                .remaining = segment_count_max(held[start..]),
            };
        }

        fn segments_positioned(held: []const u8) Segments {
            assert(held.len <= std.math.maxInt(u32));

            return segments(held);
        }

        pub fn file_name(held: []const u8) []const u8 {
            assert(held.len <= std.math.maxInt(u32));

            var iterator = segments(held);
            var name: []const u8 = "";

            for (0..held.len + 1) |_| {
                name = iterator.next() orelse break;
            }

            assert(name.len <= held.len);

            return name;
        }

        pub fn contains(under: *const Under) bool {
            assert(under.directory.len <= std.math.maxInt(u32));
            assert(under.path.len <= std.math.maxInt(u32));

            return directory_end(under) != null;
        }

        fn directory_end(under: *const Under) ?usize {
            assert(under.directory.len <= std.math.maxInt(u32));

            const prefix = trimmed(under.directory);
            const held = under.path;

            assert(prefix.len <= under.directory.len);

            if (prefix.len == 0) return 0;

            if (platform == .windows) {
                const volume = prefix[0..prefix_of(prefix).end];

                const volume_end = matched_end(&.{
                    .held = held,
                    .prefix = volume,
                }) orelse return null;

                if (volume_end != prefix_of(held).end) return null;
            }

            const end = matched_end(&.{ .held = held, .prefix = prefix }) orelse return null;

            assert(end <= held.len);

            if (is_separator(prefix[prefix.len - 1])) return end;
            if (end == held.len) return end;
            return if (is_separator(held[end])) end else null;
        }

        pub fn relative_into(out: []u8, under: *const Under) CapacityError!u32 {
            assert(out.len <= std.math.maxInt(u32));
            assert(under.directory.len <= std.math.maxInt(u32));

            return written(out, 0, relative_of(under));
        }

        pub fn relative_of(under: *const Under) []const u8 {
            assert(under.directory.len <= std.math.maxInt(u32));

            const held = under.path;
            const end = directory_end(under) orelse 0;
            const rest = if (end == 0) held else std.mem.trimStart(u8, held[end..], separators);

            assert(rest.len <= held.len);
            assert(std.mem.endsWith(u8, held, rest));

            return rest;
        }

        pub fn normalised_into(out: []u8, held: []const u8) CapacityError!u32 {
            assert(out.len <= std.math.maxInt(u32));
            assert(held.len <= std.math.maxInt(u32));

            const floor = root_end(held);
            const absolute = floor > 0;
            var length = try written(out, 0, held[0..floor]);
            var parts = std.mem.splitAny(u8, held[floor..], separators);

            for (0..held.len + 1) |_| {
                const part = parts.next() orelse break;
                if (part.len == 0) continue;
                if (std.mem.eql(u8, part, ".")) continue;

                if (std.mem.eql(u8, part, "..")) {
                    if (normalised_folds(out[0..length], floor)) {
                        length = parent_end(out[0..length]);

                        continue;
                    }

                    if (absolute) continue;
                }

                length = try part_appended(out, length, part);
            }

            assert(length >= floor);
            assert(length <= out.len);

            return length;
        }

        pub fn undotted(held: []const u8) []const u8 {
            assert(held.len <= std.math.maxInt(u32));

            var rest = held;

            for (0..held.len) |_| {
                if (rest.len < 2) break;
                if (rest[0] != '.') break;
                if (!is_separator(rest[1])) break;

                rest = std.mem.trimStart(u8, rest[1..], separators);
            }

            assert(std.mem.endsWith(u8, held, rest));

            return rest;
        }

        fn longest_prefix(roots: []const []const u8, held: []const u8) ?u32 {
            assert(roots.len <= std.math.maxInt(u32));
            assert(held.len <= std.math.maxInt(u32));

            var found: ?u32 = null;
            var length: usize = 0;

            for (roots, 0..) |root, index| {
                const longer = found == null or root.len > length;

                if (longer) {
                    if (contains(&.{ .directory = root, .path = held })) {
                        found = @intCast(index);
                        length = root.len;
                    }
                }
            }

            const deepest = found orelse return null;

            assert(deepest < roots.len);
            assert(roots[deepest].len == length);

            return deepest;
        }

        pub fn path_of(bytes: []const u8) ?[]const u8 {
            if (bytes.len > path_bytes_max) return null;

            if (platform == .windows) {
                if (!std.unicode.utf8ValidateSlice(bytes)) return null;
            }

            assert(bytes.len <= path_bytes_max);

            return bytes;
        }

        fn name_bytes(name: []const u8) ?[]const u8 {
            assert(name.len <= std.math.maxInt(u32));

            if (platform == .windows) {
                if (!std.unicode.utf8ValidateSlice(name)) return null;
            }

            return name;
        }

        fn name_bytes_or_empty(name: []const u8) []const u8 {
            assert(name.len <= std.math.maxInt(u32));

            const bytes = name_bytes(name) orelse {
                log.line("{s}", .{"a path this platform cannot spell as text is read as empty"});

                return "";
            };

            assert(bytes.len == name.len);

            return bytes;
        }

        fn named(bytes: []const u8) []const u8 {
            assert(bytes.len <= std.math.maxInt(u32));

            const held = path_of(bytes) orelse {
                log.line("{s}", .{"a path that is not valid text is opened as empty"});

                return "";
            };

            assert(held.len <= path_bytes_max);

            return held;
        }

        fn verbatim_of(bytes: []const u8) ?Verbatim {
            if (std.mem.startsWith(u8, bytes, verbatim)) return null;
            if (std.mem.startsWith(u8, bytes, verbatim_device)) return null;

            if (is_share(bytes)) {
                if (!is_plain(bytes, 2)) return null;
                return .{ .prefix = verbatim_share, .skipped = 2 };
            }

            if (is_qualified(bytes)) {
                if (!is_plain(bytes, 0)) return null;
                return .{ .prefix = verbatim, .skipped = 0 };
            }

            return null;
        }

        fn is_plain(bytes: []const u8, from: u32) bool {
            assert(from <= bytes.len);

            var start: usize = from;

            for (from..bytes.len + 1) |index| {
                if (index < bytes.len) {
                    if (!is_separator(bytes[index])) continue;
                }

                const component = bytes[start..index];
                if (component.len == 0) return false;
                if (std.mem.eql(u8, component, ".")) return false;
                if (std.mem.eql(u8, component, "..")) return false;

                start = index + 1;
            }

            assert(start > from);

            return true;
        }

        fn is_qualified(bytes: []const u8) bool {
            if (bytes.len < 3) return false;
            if (!std.ascii.isAlphabetic(bytes[0])) return false;
            if (bytes[1] != ':') return false;
            return is_separator(bytes[2]);
        }

        fn is_share(bytes: []const u8) bool {
            if (bytes.len < 3) return false;
            if (!is_separator(bytes[0])) return false;
            if (!is_separator(bytes[1])) return false;
            return !is_separator(bytes[2]);
        }

        fn normalised_folds(held: []const u8, floor: u32) bool {
            assert(floor <= held.len);

            if (held.len <= floor) return false;
            return !std.mem.eql(u8, file_name(held), "..");
        }

        fn parent_end(held: []const u8) u32 {
            assert(held.len <= std.math.maxInt(u32));

            const root = root_end(held);

            assert(root <= held.len);

            for (0..held.len - root) |step| {
                const index = held.len - 1 - step;

                if (is_separator(held[index])) {
                    assert(index < std.math.maxInt(u32));

                    return @intCast(index);
                }
            }

            return root;
        }

        fn part_appended(target: []u8, length: u32, part: []const u8) error{Overflow}!u32 {
            assert(part.len > 0);
            assert(length <= target.len);

            var end = length;

            if (end > 0) {
                if (!is_separator(target[end - 1])) {
                    if (end >= target.len) return error.Overflow;

                    target[end] = separator;
                    end += 1;
                }
            }

            return written(target, end, part);
        }

        fn shape_of(held: []const u8) Shape {
            assert(held.len <= std.math.maxInt(u32));

            const prefix = prefix_of(held);
            var rooted = prefix.end;

            assert(rooted <= held.len);

            const separated = rooted < held.len and separator_in(held[rooted], prefix.verbatim);

            if (separated) rooted += 1;

            const after = held[prefix.end..];
            const implicit = prefix.end > 0 and !prefix.disk;
            const dotted = after.len > 0 and after[0] == '.';
            const followed = after.len > 1 and separator_in(after[1], prefix.verbatim);
            const alone = after.len == 1 or followed;
            const current = rooted == prefix.end and !implicit and dotted and alone;
            const body = rooted + @intFromBool(current);

            assert(body <= held.len);

            return .{
                .rooted = rooted,
                .body = body,
                .current = current,
                .verbatim = prefix.verbatim,
            };
        }

        fn prefix_of(held: []const u8) Prefix {
            assert(held.len <= std.math.maxInt(u32));

            const none: Prefix = .{ .end = 0, .disk = false, .verbatim = false };
            if (platform == .posix) return none;

            if (std.ascii.startsWithIgnoreCase(held, verbatim_share)) {
                const server = separator_from(held, verbatim_share.len, true);
                const share = separator_from(held, @min(server + 1, held.len), true);

                return .{ .end = share, .disk = false, .verbatim = true };
            }

            if (std.mem.startsWith(u8, held, verbatim)) {
                const drive = held.len >= 6 and std.ascii.isAlphabetic(held[4]) and held[5] == ':';
                const exact = drive and (held.len == 6 or held[6] == '\\');
                if (exact) return .{ .end = 6, .disk = false, .verbatim = true };
                return .{ .end = separator_from(held, 4, true), .disk = false, .verbatim = true };
            }

            if (std.mem.startsWith(u8, held, verbatim_device)) {
                return .{ .end = separator_from(held, 4, false), .disk = false, .verbatim = false };
            }

            const doubled = held.len > 2 and is_separator(held[0]) and is_separator(held[1]);

            if (doubled) {
                const server = separator_from(held, 2, false);
                const share = separator_from(held, @min(server + 1, held.len), false);
                const unnamed = server == 2 or share <= server + 1;
                if (unnamed) return none;
                return .{ .end = share, .disk = false, .verbatim = false };
            }

            const disk = held.len >= 2 and std.ascii.isAlphabetic(held[0]) and held[1] == ':';
            if (disk) return .{ .end = 2, .disk = true, .verbatim = false };
            return none;
        }

        fn separator_from(held: []const u8, start: usize, verbatim_only: bool) u32 {
            assert(start <= held.len);

            for (start..held.len) |index| {
                if (separator_in(held[index], verbatim_only)) {
                    assert(index < held.len);

                    return @intCast(index);
                }
            }

            assert(held.len <= std.math.maxInt(u32));

            return @intCast(held.len);
        }

        fn separator_in(byte: u8, verbatim_only: bool) bool {
            if (byte < '/') return false;

            if (verbatim_only) return byte == '\\';
            return is_separator(byte);
        }

        fn body_trimmed(held: []const u8, shape: Shape, end_initial: u32) u32 {
            assert(end_initial >= shape.body);
            assert(end_initial <= held.len);

            var end = end_initial;

            for (0..held.len + 1) |_| {
                assert(end >= shape.body);

                if (end == shape.body) return end;

                if (separator_in(held[end - 1], shape.verbatim)) {
                    end -= 1;

                    continue;
                }

                const start = component_start(held, shape, end);

                assert(end > start);

                if (shape.verbatim) return end;
                if (!std.mem.eql(u8, held[start..end], ".")) return end;

                end = start;
            }

            unreachable;
        }

        fn component_start(held: []const u8, shape: Shape, end: u32) u32 {
            assert(end >= shape.body);
            assert(end <= held.len);

            var index = end;

            for (0..end - shape.body) |_| {
                if (separator_in(held[index - 1], shape.verbatim)) return index;

                index -= 1;
            }

            assert(index == shape.body);

            return index;
        }

        fn root_end(held: []const u8) u32 {
            assert(held.len <= std.math.maxInt(u32));

            if (held.len == 0) return 0;

            const prefix = prefix_of(held);
            var end = prefix.end;

            assert(end <= held.len);

            if (end < held.len) {
                if (separator_in(held[end], prefix.verbatim)) end += 1;
            }

            assert(end <= held.len);

            return end;
        }

        fn trimmed_length(held: []const u8, root: u32) u32 {
            assert(held.len <= std.math.maxInt(u32));
            assert(root <= held.len);

            var end: u32 = @intCast(held.len);

            for (0..held.len - root) |_| {
                if (!is_separator(held[end - 1])) break;

                end -= 1;
            }

            assert(end >= root);

            return end;
        }

        fn component_start_last(held: []const u8, root: u32) u32 {
            assert(held.len <= std.math.maxInt(u32));
            assert(root < held.len);
            assert(!is_separator(held[held.len - 1]));

            var start: u32 = @intCast(held.len);

            for (0..held.len - root) |_| {
                if (is_separator(held[start - 1])) break;

                start -= 1;
            }

            assert(start >= root);
            assert(start < held.len);

            return start;
        }

        fn matched_end(options: *const struct { held: []const u8, prefix: []const u8 }) ?usize {
            assert(options.held.len <= std.math.maxInt(u32));
            assert(options.prefix.len <= std.math.maxInt(u32));

            if (platform == .posix) {
                return if (std.mem.startsWith(u8, options.held, options.prefix))
                    options.prefix.len
                else
                    null;
            }

            var held_end: usize = 0;
            var prefix_end: usize = 0;

            for (0..options.prefix.len) |_| {
                if (prefix_end == options.prefix.len) break;
                if (held_end == options.held.len) return null;

                const expected = folded_at(options.prefix, prefix_end);
                const found = folded_at(options.held, held_end);

                if (found.point != expected.point) return null;

                held_end += found.length;
                prefix_end += expected.length;
            }

            assert(prefix_end == options.prefix.len);
            assert(held_end <= options.held.len);

            return held_end;
        }

        fn folded_at(held: []const u8, offset: usize) Folded {
            assert(platform == .windows);
            assert(offset < held.len);

            const lead = held[offset];
            const alone: Folded = .{ .length = 1, .point = point_invalid_base + lead };

            if (is_separator(lead)) return .{ .length = 1, .point = separator };

            const length = std.unicode.utf8ByteSequenceLength(lead) catch |err| switch (err) {
                error.Utf8InvalidStartByte => return alone,
            };

            if (length > held.len - offset) return alone;

            const point = std.unicode.wtf8Decode(held[offset..][0..length]) catch |err| {
                return switch (err) {
                    error.Utf8CodepointTooLarge,
                    error.Utf8ExpectedContinuation,
                    error.Utf8OverlongEncoding,
                    => alone,
                };
            };

            if (point > std.math.maxInt(u16)) return .{ .length = length, .point = point };

            return .{ .length = length, .point = std.os.windows.toUpperWtf16(@intCast(point)) };
        }

        fn separator_after(held: []const u8, start: u32) u32 {
            assert(start <= held.len);

            const offset = std.mem.findAnyPos(u8, held, start, separators) orelse held.len;

            assert(offset >= start);

            return @intCast(offset);
        }

        fn written(target: []u8, offset: u32, bytes: []const u8) error{Overflow}!u32 {
            assert(offset <= target.len);

            if (bytes.len > target.len - offset) return error.Overflow;

            const end: u32 = offset + @as(u32, @intCast(bytes.len));

            @memcpy(target[offset..end], bytes);
            assert(end <= target.len);

            return end;
        }
    };
}

const Held = struct {
    bytes: [path_bytes_max]u8,
    length: u32,

    fn slice(held: *const Held) []const u8 {
        return held.bytes[0..held.length];
    }
};

const JoinedCase = struct {
    base: []const u8,
    expected: []const u8,
    relative: []const u8,
};

const NormalisedCase = struct {
    expected: []const u8,
    held_path: []const u8,
};

const PushedCase = struct {
    base: []const u8,
    expected: []const u8,
};

const RelativeCase = struct {
    expected: []const u8,
    held_path: []const u8,
    root: []const u8,
};

const VerbatimCase = struct {
    bytes: []const u8,
    prefix: []const u8,
    skipped: u32,
};

pub const platform_native: Platform = if (builtin.target.os.tag == .windows) .windows else .posix;
pub const path_bytes_max: u32 = 1 << 10;
pub const separator: u8 = '/';
const native = PathType(platform_native);
const point_invalid_base: u32 = 1 << 21;
const verbatim = "\\\\?\\";
const verbatim_device = "\\\\.\\";
const verbatim_share = "\\\\?\\UNC\\";

fn segment_count_max(held: []const u8) u32 {
    assert(held.len <= std.math.maxInt(u32));

    const count: u32 = @intCast(@divFloor(held.len + 1, 2));

    assert(count <= held.len);

    return count;
}

fn copied_into(out: []u8, bytes: []const u8) u32 {
    assert(out.len <= std.math.maxInt(u32));
    assert(bytes.len <= std.math.maxInt(u32));

    const width = @min(out.len, bytes.len);

    @memcpy(out[0..width], bytes[0..width]);
    assert(width <= out.len);
    assert(width <= bytes.len);

    return @intCast(width);
}

fn held_joined(comptime platform: Platform, parts: *const Join) !Held {
    assert(parts.base.len <= std.math.maxInt(u32));
    assert(parts.relative.len <= std.math.maxInt(u32));

    var held: Held = .{ .bytes = undefined, .length = 0 };

    held.length = try PathType(platform).join(&held.bytes, parts);

    return held;
}

fn expect_joined(comptime platform: Platform, case: *const JoinedCase) !void {
    assert(case.base.len <= std.math.maxInt(u32));
    assert(case.relative.len <= std.math.maxInt(u32));

    const held = try held_joined(platform, &.{ .base = case.base, .relative = case.relative });

    try expectEqualStrings(case.expected, held.slice());
}

fn expect_normalised(comptime platform: Platform, case: *const NormalisedCase) !void {
    assert(case.held_path.len <= std.math.maxInt(u32));

    var held: Held = .{ .bytes = undefined, .length = 0 };

    held.length = try PathType(platform).normalised_into(&held.bytes, case.held_path);

    try expectEqualStrings(case.expected, held.slice());
}

fn expect_relative(comptime platform: Platform, case: *const RelativeCase) !void {
    assert(case.root.len <= std.math.maxInt(u32));
    assert(case.held_path.len <= std.math.maxInt(u32));

    var held: Held = .{ .bytes = undefined, .length = 0 };
    const under: Under = .{ .directory = case.root, .path = case.held_path };

    held.length = try PathType(platform).relative_into(&held.bytes, &under);

    try expectEqualStrings(case.expected, held.slice());
}

fn expect_verbatim(case: *const VerbatimCase) !void {
    assert(case.bytes.len <= std.math.maxInt(u32));

    const found = PathType(.windows).verbatim_of(case.bytes) orelse {
        return error.TestUnexpectedResult;
    };

    try std.testing.expectEqualStrings(case.prefix, found.prefix);
    try std.testing.expectEqual(case.skipped, found.skipped);
}

test "a text path reads back" {
    const bytes = "/tmp/scylla.rs";
    const held = native.path_of(bytes) orelse return error.TestUnexpectedResult;

    try expectEqualStrings(bytes, native.name_bytes(held) orelse return error.TestUnexpectedResult);
    try expectEqualStrings(bytes, native.name_bytes_or_empty(held));
}

test "a missing path is empty" {
    try std.testing.expectEqual(0, native.named("").len);
}

test "a non text path is refused" {
    try expect(PathType(.windows).path_of(&.{ 0xff, 0xfe }) == null);
}

test "a directory drops the last part" {
    try expectEqualStrings("/a/b", native.directory_of("/a/b/c.toml"));
    try expectEqualStrings("/", native.directory_of("/a"));
    try expectEqualStrings(".", native.directory_of("c.toml"));
}

test "a trailing separator is trimmed but the root stays" {
    try expectEqualStrings("/a/b", native.trimmed("/a/b/"));
    try expectEqualStrings("/", native.trimmed("/"));
    try expectEqualStrings("", native.trimmed(""));
}

test "a relative path resolves against its base" {
    try expect_joined(.posix, &.{
        .base = "/a/b",
        .expected = "/a/c/scylla.toml",
        .relative = "../c/scylla.toml",
    });
    try expect_joined(.posix, &.{ .base = "/a/b/", .expected = "/a/b/c", .relative = "c" });
    try expect_joined(.posix, &.{ .base = "/", .expected = "/c", .relative = "c" });
    try expect_joined(.posix, &.{ .base = "", .expected = "c", .relative = "c" });
    try expect_joined(.posix, &.{ .base = "/a", .expected = "/a/c/d", .relative = "./c//d" });
    try expect_joined(.posix, &.{ .base = "/a", .expected = "/c", .relative = "../../c" });
}

test "a parent the base cannot give up is kept" {
    try expect_joined(.posix, &.{
        .base = ".",
        .expected = "../base.toml",
        .relative = "../base.toml",
    });
    try expect_joined(.posix, &.{ .base = "..", .expected = "../../x", .relative = "../x" });
    try expect_joined(.posix, &.{ .base = "", .expected = "../x", .relative = "../x" });
    try expect_joined(.posix, &.{ .base = "a", .expected = "../x", .relative = "../../x" });
    try expect_joined(.posix, &.{ .base = "./sub", .expected = "./x", .relative = "../x" });
    try expect_joined(.posix, &.{ .base = "/", .expected = "/c", .relative = "../c" });
    try expect_joined(.windows, &.{
        .base = ".",
        .expected = "../base.toml",
        .relative = "..\\base.toml",
    });
}

test "an absolute path replaces the base" {
    try expect_joined(.posix, &.{
        .base = "/a/b",
        .expected = "/etc/scylla.toml",
        .relative = "/etc/scylla.toml",
    });
}

test "a join past the buffer is refused" {
    var target: [8]u8 = undefined;
    const climbing: Join = .{ .base = "/a/b", .relative = "../c/scylla.toml" };
    const absolute: Join = .{ .base = "/a/b", .relative = "/etc/scylla.toml" };

    try std.testing.expectError(error.Overflow, native.join(&target, &climbing));
    try std.testing.expectError(error.Overflow, native.join(&target, &absolute));
}

test "a copy stops at the target" {
    var out: [4]u8 = undefined;

    try std.testing.expectEqual(4, copied_into(&out, "abcdef"));
    try expectEqualStrings("abcd", &out);
    try std.testing.expectEqual(2, copied_into(&out, "xy"));
    try expectEqualStrings("xy", out[0..2]);
}

test "a windows path has a directory" {
    const windows = PathType(.windows);
    const posix = PathType(.posix);

    try expectEqualStrings("C:\\work", windows.directory_of("C:\\work\\a.rs"));
    try expectEqualStrings("C:\\", windows.directory_of("C:\\work"));
    try expectEqualStrings(".", posix.directory_of("C:\\work\\a.rs"));
    try expectEqualStrings(".", posix.directory_of("C:\\work"));
}

test "a windows path loses its trailing separator" {
    try expectEqualStrings("C:\\work", PathType(.windows).trimmed("C:\\work\\"));
    try expectEqualStrings("C:\\work\\", PathType(.posix).trimmed("C:\\work\\"));
}

test "a name joins a windows directory with a forward slash" {
    const held = try held_joined(.windows, &.{ .base = "C:\\work", .relative = "scylla.toml" });
    const held_posix = try held_joined(.posix, &.{ .base = "C:\\work", .relative = "scylla.toml" });

    try expectEqualStrings("C:\\work/scylla.toml", held.slice());
    try expectEqualStrings("C:\\work/scylla.toml", held_posix.slice());
    try expectEqualStrings("C:\\work", PathType(.windows).directory_of(held.slice()));
}

test "a drive root is the floor of its path" {
    try expect_normalised(.windows, &.{ .expected = "C:", .held_path = "C:" });
    try expect_normalised(.windows, &.{ .expected = "C:\\", .held_path = "C:\\" });
    try expect_normalised(.windows, &.{ .expected = "C:/", .held_path = "C:/" });
    try expect_normalised(.windows, &.{ .expected = "C:\\", .held_path = "C:\\a\\..\\.." });
    try expect_normalised(.windows, &.{ .expected = "C:/b", .held_path = "C:/a/../../b" });
    try expect_normalised(.windows, &.{ .expected = "C:", .held_path = "C:.." });
    try expect_joined(.windows, &.{ .base = "C:\\", .expected = "C:\\c", .relative = "c" });
    try expect_joined(.windows, &.{ .base = "C:/", .expected = "C:/c", .relative = "c" });
    try expect_joined(.windows, &.{ .base = "C:", .expected = "C:/c", .relative = "c" });
    try expect_joined(.windows, &.{
        .base = "C:\\a",
        .expected = "C:\\c",
        .relative = "..\\..\\c",
    });
    try expect_normalised(.posix, &.{ .expected = "C:\\a\\..\\..", .held_path = "C:\\a\\..\\.." });
    try expect_normalised(.posix, &.{ .expected = "", .held_path = "C:/a/../.." });
    try expect_joined(.posix, &.{ .base = "C:/", .expected = "C:/c", .relative = "c" });
}

test "a drive root is its own directory" {
    const windows = PathType(.windows);

    try expectEqualStrings("C:\\", windows.directory_of("C:\\file"));
    try expectEqualStrings("C:/", windows.directory_of("C:/file"));
    try expectEqualStrings("C:\\", windows.directory_of("C:\\"));
    try expectEqualStrings("C:", windows.directory_of("C:"));
    try expectEqualStrings("C:\\", windows.trimmed("C:\\"));
    try expectEqualStrings("C:/", windows.trimmed("C:/"));
    try expect(windows.contains(&.{ .directory = "C:\\", .path = "C:\\a" }));
    try expect_relative(.windows, &.{ .expected = "a", .held_path = "C:\\a", .root = "C:\\" });

    const posix = PathType(.posix);

    try expectEqualStrings("C:", posix.directory_of("C:/file"));
    try expectEqualStrings("C:", posix.trimmed("C:/"));
    try expect(posix.contains(&.{ .directory = "C:/", .path = "C:/a" }));
}

test "a drive letter is an absolute path" {
    const windows = PathType(.windows);
    const posix = PathType(.posix);

    try expect(windows.is_absolute("C:\\shared\\scylla.toml"));
    try expect(windows.is_absolute("C:/shared/scylla.toml"));
    try expect(!posix.is_absolute("C:\\shared\\scylla.toml"));
    try expect(!posix.is_absolute("C:/shared/scylla.toml"));
    try expect(posix.is_absolute("/shared/scylla.toml"));
    try expect(!windows.is_absolute("/shared/scylla.toml"));
    try expect(!native.is_absolute("shared/scylla.toml"));
    try expect(!windows.is_absolute("CC:/shared"));
    try expect(!posix.is_absolute("CC:/shared"));
}

const JoinCase = struct {
    base: []const u8,
    relative: []const u8,
    posix: []const u8,
    windows: []const u8,
};

const join_cases = [_]JoinCase{
    .{
        .base = "/a/b",
        .relative = "./../c//d.toml",
        .posix = "/a/b/../c/d.toml",
        .windows = "\\a\\b\\..\\c\\d.toml",
    },
    .{
        .base = "C:/x/y",
        .relative = "../z.toml",
        .posix = "C:/x/y/../z.toml",
        .windows = "C:\\x\\y\\..\\z.toml",
    },
    .{
        .base = "C:\\x\\y",
        .relative = "../z.toml",
        .posix = "C:\\x\\y/../z.toml",
        .windows = "C:\\x\\y\\..\\z.toml",
    },
    .{
        .base = "\\\\server\\share\\x",
        .relative = "../z.toml",
        .posix = "\\\\server\\share\\x/../z.toml",
        .windows = "\\\\server\\share\\x\\..\\z.toml",
    },
    .{
        .base = "//server/share/x",
        .relative = "../z.toml",
        .posix = "/server/share/x/../z.toml",
        .windows = "//server/share\\x\\..\\z.toml",
    },
    .{
        .base = "C:x",
        .relative = "y.toml",
        .posix = "C:x/y.toml",
        .windows = "C:x\\y.toml",
    },
    .{
        .base = "C:",
        .relative = "y.toml",
        .posix = "C:/y.toml",
        .windows = "C:y.toml",
    },
    .{
        .base = "C:\\x",
        .relative = "/abs/z.toml",
        .posix = "/abs/z.toml",
        .windows = "C:\\abs\\z.toml",
    },
    .{
        .base = "C:\\x",
        .relative = "D:\\other\\z.toml",
        .posix = "C:\\x/D:\\other\\z.toml",
        .windows = "D:\\other\\z.toml",
    },
    .{
        .base = "C:\\x",
        .relative = "D:rel\\z.toml",
        .posix = "C:\\x/D:rel\\z.toml",
        .windows = "D:rel\\z.toml",
    },
    .{
        .base = "\\\\?\\C:\\x\\y",
        .relative = "../z.toml",
        .posix = "\\\\?\\C:\\x\\y/../z.toml",
        .windows = "\\\\?\\C:\\x\\z.toml",
    },
    .{
        .base = "\\\\?\\C:\\x\\y",
        .relative = "./a/./b.toml",
        .posix = "\\\\?\\C:\\x\\y/a/b.toml",
        .windows = "\\\\?\\C:\\x\\y\\a\\b.toml",
    },
    .{
        .base = "\\\\?\\UNC\\server\\share\\x",
        .relative = "../z.toml",
        .posix = "\\\\?\\UNC\\server\\share\\x/../z.toml",
        .windows = "\\\\?\\UNC\\server\\share\\z.toml",
    },
    .{
        .base = "x/y",
        .relative = "./../z.toml",
        .posix = "x/y/../z.toml",
        .windows = "x\\y\\..\\z.toml",
    },
    .{
        .base = ".",
        .relative = "z.toml",
        .posix = "./z.toml",
        .windows = ".\\z.toml",
    },
    .{
        .base = "./x",
        .relative = "z.toml",
        .posix = "./x/z.toml",
        .windows = ".\\x\\z.toml",
    },
    .{
        .base = "x",
        .relative = "/z.toml",
        .posix = "/z.toml",
        .windows = "\\z.toml",
    },
    .{
        .base = "\\\\server\\share",
        .relative = "z.toml",
        .posix = "\\\\server\\share/z.toml",
        .windows = "\\\\server\\share\\z.toml",
    },
    .{
        .base = "C:\\",
        .relative = "z.toml",
        .posix = "C:\\/z.toml",
        .windows = "C:\\z.toml",
    },
    .{
        .base = "/",
        .relative = "z.toml",
        .posix = "/z.toml",
        .windows = "\\z.toml",
    },
    .{
        .base = "a//b/./c",
        .relative = "",
        .posix = "a/b/c",
        .windows = "a\\b\\c",
    },
    .{
        .base = "C:\\x\\.",
        .relative = "y",
        .posix = "C:\\x\\./y",
        .windows = "C:\\x\\y",
    },
    .{
        .base = "\\\\.\\COM1",
        .relative = "x",
        .posix = "\\\\.\\COM1/x",
        .windows = "\\\\.\\COM1\\x",
    },
    .{
        .base = "//server",
        .relative = "x",
        .posix = "/server/x",
        .windows = "//server\\x\\",
    },
    .{
        .base = "\\\\server\\share\\x",
        .relative = "\\abs\\z.toml",
        .posix = "\\\\server\\share\\x/\\abs\\z.toml",
        .windows = "\\\\server\\share\\abs\\z.toml",
    },
    .{
        .base = "/a/b",
        .relative = "../../../../z.toml",
        .posix = "/a/b/../../../../z.toml",
        .windows = "\\a\\b\\..\\..\\..\\..\\z.toml",
    },
    .{
        .base = "C:\\a",
        .relative = "..\\..\\z.toml",
        .posix = "C:\\a/..\\..\\z.toml",
        .windows = "C:\\a\\..\\..\\z.toml",
    },
    .{
        .base = "./",
        .relative = "./z.toml",
        .posix = "./z.toml",
        .windows = ".\\z.toml",
    },
    .{
        .base = "..",
        .relative = "z.toml",
        .posix = "../z.toml",
        .windows = "..\\z.toml",
    },
    .{
        .base = "C:.\\x",
        .relative = "y",
        .posix = "C:.\\x/y",
        .windows = "C:x\\y",
    },
};

test "a components join keeps what rust's join and components collect keep" {
    for (join_cases) |case| {
        var target: [path_bytes_max]u8 = undefined;
        const parts: Join = .{ .base = case.base, .relative = case.relative };
        const posix = try PathType(.posix).components_joined(&target, &parts);

        try expectEqualStrings(case.posix, target[0..posix]);

        const windows = try PathType(.windows).components_joined(&target, &parts);

        try expectEqualStrings(case.windows, target[0..windows]);
    }
}

test "a qualified path becomes verbatim" {
    try expect_verbatim(&.{ .bytes = "C:\\deep\\file.rs", .prefix = verbatim, .skipped = 0 });
    try expect_verbatim(&.{ .bytes = "C:/deep/file.rs", .prefix = verbatim, .skipped = 0 });
    try expect_verbatim(&.{
        .bytes = "\\\\host\\share\\file.rs",
        .prefix = verbatim_share,
        .skipped = 2,
    });
}

test "a path the prefix cannot spell is left alone" {
    const windows = PathType(.windows);

    try expect(windows.verbatim_of("deep\\file.rs") == null);
    try expect(windows.verbatim_of("C:\\deep\\.\\file.rs") == null);
    try expect(windows.verbatim_of("C:\\deep\\..\\file.rs") == null);
    try expect(windows.verbatim_of("C:\\deep\\\\file.rs") == null);
    try expect(windows.verbatim_of("\\\\?\\C:\\deep\\file.rs") == null);
    try expect(windows.verbatim_of("\\\\.\\pipe\\name") == null);
}

test "segments skip empty parts and the file name is the last" {
    var iterator = native.segments("/a//b/c/");
    const one = iterator.next().?;
    const two = iterator.next().?;
    const three = iterator.next().?;
    const past = iterator.next();

    try expectEqualStrings("a", one);
    try expectEqualStrings("b", two);
    try expectEqualStrings("c", three);
    try expect(past == null);

    var empty = native.segments("");
    var root = native.segments("/");
    const empty_first = empty.next();
    const root_first = root.next();

    try expect(empty_first == null);
    try expect(root_first == null);
    try expectEqualStrings("c.rs", native.file_name("/a/b/c.rs"));
    try expectEqualStrings("b", native.file_name("a/b/"));
    try expectEqualStrings("c.rs", native.file_name("c.rs"));
    try expectEqualStrings("", native.file_name("/"));
    try expectEqualStrings("", native.file_name(""));
}

test "a segment iterator never counts past the most segments its path can hold" {
    const held = "a/b/c/d/e";
    var iterator = native.segments(held);

    try std.testing.expectEqual(5, iterator.remaining);

    for (0..5) |_| {
        _ = iterator.next() orelse return error.TestUnexpectedResult;
    }

    try std.testing.expectEqual(0, iterator.remaining);

    const iterator_next = iterator.next();

    try expect(iterator_next == null);

    var spaced = native.segments("//a//");
    const only = spaced.next() orelse return error.TestUnexpectedResult;

    try expectEqualStrings("a", only);

    const spaced_next = spaced.next();

    try expect(spaced_next == null);
    try expect(spaced.remaining <= segment_count_max("//a//"));
}

test "a parent is empty for a bare name and positioned segments keep their offsets" {
    try expectEqualStrings("a/b", native.parent_of("a/b/c.rs"));
    try expectEqualStrings("/", native.parent_of("/a"));
    try expectEqualStrings("/", native.parent_of("/"));
    try expectEqualStrings("", native.parent_of("c.rs"));
    try expectEqualStrings("", native.parent_of(".hidden"));
    try expectEqualStrings("", native.parent_of(""));
    try expectEqualStrings(".", native.directory_of("c.rs"));

    var absolute = native.segments_positioned("/a/b");
    const one = absolute.next_positioned().?;
    const two = absolute.next_positioned().?;
    const absolute_past = absolute.next_positioned();

    try std.testing.expectEqual(1, one.offset);
    try expectEqualStrings("a", one.text);
    try std.testing.expectEqual(3, two.offset);
    try expectEqualStrings("b", two.text);
    try expect(absolute_past == null);

    var relative = native.segments_positioned("a//bc/");
    const three = relative.next_positioned().?;
    const four = relative.next_positioned().?;
    const relative_past = relative.next_positioned();

    try std.testing.expectEqual(0, three.offset);
    try expectEqualStrings("a", three.text);
    try std.testing.expectEqual(3, four.offset);
    try expectEqualStrings("bc", four.text);
    try expect(relative_past == null);

    var empty = native.segments_positioned("");
    var root = native.segments_positioned("/");
    const empty_first = empty.next_positioned();
    const root_first = root.next_positioned();

    try expect(empty_first == null);
    try expect(root_first == null);
}

test "a directory contains itself and what sits under it" {
    try expect(native.contains(&.{ .directory = "/a/b", .path = "/a/b" }));
    try expect(native.contains(&.{ .directory = "/a/b/", .path = "/a/b" }));
    try expect(native.contains(&.{ .directory = "/a/b", .path = "/a/b/c" }));
    try expect(native.contains(&.{ .directory = "/", .path = "/a" }));
    try expect(native.contains(&.{ .directory = "/", .path = "/" }));
    try expect(native.contains(&.{ .directory = "", .path = "anything" }));
    try expect(!native.contains(&.{ .directory = "/a/b", .path = "/a/bc" }));
    try expect(!native.contains(&.{ .directory = "/a/b", .path = "/a" }));
    try expect(!native.contains(&.{ .directory = "/a/b", .path = "" }));
    try expect(!native.contains(&.{ .directory = "/", .path = "a" }));
}

test "a path under the root loses the root and any other path is kept" {
    try expect_relative(.posix, &.{
        .expected = "c/d.rs",
        .held_path = "/a/b/c/d.rs",
        .root = "/a/b",
    });
    try expect_relative(.posix, &.{ .expected = "c", .held_path = "/a/b//c", .root = "/a/b/" });
    try expect_relative(.posix, &.{ .expected = "", .held_path = "/a/b", .root = "/a/b" });
    try expect_relative(.posix, &.{
        .expected = "/a/bc/d",
        .held_path = "/a/bc/d",
        .root = "/a/b",
    });
    try expect_relative(.posix, &.{ .expected = "/a/b", .held_path = "/a/b", .root = "" });
    try expect_relative(.posix, &.{ .expected = "a", .held_path = "/a", .root = "/" });
    try expect_relative(.posix, &.{ .expected = "", .held_path = "", .root = "/a" });

    var out: [4]u8 = undefined;
    const outgrown: Under = .{ .directory = "/a", .path = "/a/bcdefgh" };

    try std.testing.expectError(error.Overflow, native.relative_into(&out, &outgrown));
}

test "a normalised path folds dots and stays at its root" {
    try expect_normalised(.posix, &.{ .expected = "b/c", .held_path = "./a/../b/./c/" });
    try expect_normalised(.posix, &.{ .expected = "/c", .held_path = "/a/b/../../c" });
    try expect_normalised(.posix, &.{ .expected = "/", .held_path = "/a/../.." });
    try expect_normalised(.posix, &.{ .expected = "/", .held_path = "/.." });
    try expect_normalised(.posix, &.{ .expected = "/", .held_path = "/" });
    try expect_normalised(.posix, &.{ .expected = "../a", .held_path = "../a" });
    try expect_normalised(.posix, &.{ .expected = "../b", .held_path = "a/../../b" });
    try expect_normalised(.posix, &.{ .expected = "../..", .held_path = "../.." });
    try expect_normalised(.posix, &.{ .expected = "a/b", .held_path = "a//b" });
    try expect_normalised(.posix, &.{ .expected = "", .held_path = "." });
    try expect_normalised(.posix, &.{ .expected = "", .held_path = "" });
    try expect_normalised(.posix, &.{ .expected = "", .held_path = "a/.." });

    var three: [3]u8 = undefined;
    var none: [0]u8 = undefined;

    try std.testing.expectError(error.Overflow, native.normalised_into(&three, "/abc"));
    try std.testing.expectError(error.Overflow, native.normalised_into(&none, "/"));
}

test "an undotted path loses the current directory in front of it" {
    const posix = PathType(.posix);

    try expectEqualStrings("a/b", posix.undotted("./a/b"));
    try expectEqualStrings("a/b", posix.undotted(".//./a/b"));
    try expectEqualStrings("a/b", posix.undotted("a/b"));
    try expectEqualStrings("../a", posix.undotted("./../a"));
    try expectEqualStrings(".a/b", posix.undotted(".a/b"));
    try expectEqualStrings("/a", posix.undotted("/a"));
    try expectEqualStrings("", posix.undotted("./"));
    try expectEqualStrings(".", posix.undotted("."));
    try expectEqualStrings("", posix.undotted(""));
    try expectEqualStrings(".\\a", posix.undotted("./.\\a"));

    const windows = PathType(.windows);

    try expectEqualStrings("a\\b", windows.undotted(".\\./a\\b"));
}

test "the longest prefix is the deepest root holding the path" {
    const roots = [_][]const u8{ "/a", "/a/b/c", "/a/b", "/x" };

    try std.testing.expectEqual(1, native.longest_prefix(&roots, "/a/b/c/d.rs"));
    try std.testing.expectEqual(2, native.longest_prefix(&roots, "/a/b/x.rs"));
    try std.testing.expectEqual(0, native.longest_prefix(&roots, "/a/x.rs"));
    try std.testing.expectEqual(null, native.longest_prefix(&roots, "/y"));
    try std.testing.expectEqual(null, native.longest_prefix(&.{}, "/y"));
    try std.testing.expectEqual(1, native.longest_prefix(&.{ "", "/y" }, "/y/z"));
}

test "a parent and a push follow the rust path rules" {
    const posix = PathType(.posix);
    const windows = PathType(.windows);

    const posix_parents = [_][2][]const u8{
        .{ ".", "" },
        .{ "./", "" },
        .{ "./a", "." },
        .{ "a", "" },
        .{ "a/", "" },
        .{ "a/.", "" },
        .{ "a/./", "" },
        .{ "a//b", "a" },
        .{ "/a", "/" },
        .{ "/a/b/", "/a" },
        .{ "..", "" },
        .{ "../x", ".." },
        .{ "../proj/templates", "../proj" },
        .{ "a/b/./", "a" },
        .{ "./.", "" },
        .{ "x/../y", "x/.." },
    };

    const windows_parents = [_][2][]const u8{
        .{ "\\\\?\\C:\\x\\y", "\\\\?\\C:\\x" },
        .{ "\\\\?\\C:\\x", "\\\\?\\C:\\" },
        .{ "\\\\?\\UNC\\host\\share\\x", "\\\\?\\UNC\\host\\share\\" },
        .{ "C:\\x", "C:\\" },
        .{ "C:x", "C:" },
        .{ "a\\b", "a" },
        .{ ".\\templates", "." },
        .{ "\\\\host\\share\\x", "\\\\host\\share\\" },
    };

    for (posix_parents) |pair| {
        try std.testing.expectEqualStrings(pair[1], posix.popped(pair[0]).?);
    }

    for (windows_parents) |pair| {
        try std.testing.expectEqualStrings(pair[1], windows.popped(pair[0]).?);
    }

    try expect(posix.popped("") == null);
    try expect(posix.popped("/") == null);
    try expect(posix.popped("//") == null);
    try expect(windows.popped("\\\\?\\C:\\") == null);
    try expect(windows.popped("C:\\") == null);
    try expect(windows.popped("\\\\?\\UNC\\host\\share\\") == null);

    var buffer: [64]u8 = undefined;

    try expect_pushed(posix, &.{ .base = "", .expected = "n" }, &buffer);
    try expect_pushed(posix, &.{ .base = "a", .expected = "a/n" }, &buffer);
    try expect_pushed(posix, &.{ .base = "a/", .expected = "a/n" }, &buffer);
    try expect_pushed(posix, &.{ .base = "/", .expected = "/n" }, &buffer);
    try expect_pushed(posix, &.{ .base = "./a", .expected = "./a/n" }, &buffer);
    try expect_pushed(windows, &.{ .base = "C:", .expected = "C:n" }, &buffer);
    try expect_pushed(windows, &.{ .base = "a", .expected = "a\\n" }, &buffer);
    try expect_pushed(windows, &.{ .base = "a/", .expected = "a/n" }, &buffer);

    const verbatim_parts: Push = .{ .base = "\\\\?\\C:\\x", .name = "scylla.toml" };
    const verbatim_pushed = try windows.pushed(&buffer, &verbatim_parts);

    try std.testing.expectEqualStrings("\\\\?\\C:\\x\\scylla.toml", buffer[0..verbatim_pushed]);
}

fn expect_pushed(comptime Paths: type, case: *const PushedCase, buffer: []u8) !void {
    assert(case.base.len <= std.math.maxInt(u32));
    assert(buffer.len <= std.math.maxInt(u32));

    const length = try Paths.pushed(buffer, &.{ .base = case.base, .name = "n" });

    try std.testing.expectEqualStrings(case.expected, buffer[0..length]);
}

test "a join climbs past doubled slashes and dot segments in the base" {
    try expect_joined(.posix, &.{ .base = "a//b", .expected = "", .relative = "../.." });
    try expect_joined(.posix, &.{
        .base = "pj/src//sub",
        .expected = "pj/set.zig",
        .relative = "../../set.zig",
    });
    try expect_joined(.posix, &.{ .base = "/.//a", .expected = "/", .relative = "../.." });
    try expect_joined(.posix, &.{ .base = "///a", .expected = "/", .relative = "../.." });
    try expect_joined(.posix, &.{ .base = "a///b", .expected = "a/c", .relative = "../c" });
    try expect_joined(.posix, &.{ .base = "a/./b", .expected = "c", .relative = "../../c" });
    try expect_joined(.posix, &.{ .base = "a/./.", .expected = "", .relative = ".." });
    try expect_joined(.posix, &.{ .base = "/a/.", .expected = "/", .relative = ".." });
    try expect_joined(.posix, &.{ .base = "/.", .expected = "/", .relative = ".." });
    try expect_joined(.posix, &.{ .base = "./sub", .expected = "../x", .relative = "../../x" });
    try expect_joined(.windows, &.{
        .base = "C:\\\\a\\\\b",
        .expected = "C:\\",
        .relative = "..\\..\\..",
    });
    try expect_joined(.windows, &.{
        .base = "\\\\srv\\share\\\\a",
        .expected = "\\\\srv\\share\\",
        .relative = "..\\..\\..",
    });
}

test "a unc or verbatim prefix is the floor of its windows path" {
    try expect_normalised(.windows, &.{
        .expected = "\\\\server\\share",
        .held_path = "\\\\server\\share",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\server\\share\\",
        .held_path = "\\\\server\\share\\",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\server\\share\\",
        .held_path = "\\\\server\\share\\x\\..\\..",
    });
    try expect_normalised(.windows, &.{
        .expected = "//server/share/",
        .held_path = "//server/share/x/../..",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\?\\C:\\",
        .held_path = "\\\\?\\C:\\a\\..",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\?\\C:",
        .held_path = "\\\\?\\C:",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\?\\UNC\\server\\share\\",
        .held_path = "\\\\?\\UNC\\server\\share\\a\\..\\..",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\?\\unc\\server\\share\\",
        .held_path = "\\\\?\\unc\\server\\share\\a\\..",
    });
    try expect_normalised(.windows, &.{
        .expected = "\\\\.\\pipe\\",
        .held_path = "\\\\.\\pipe\\name\\..",
    });
    try expect_joined(.windows, &.{
        .base = "\\\\srv\\share\\a",
        .expected = "\\\\srv\\share\\",
        .relative = "..\\..\\..",
    });
    try expect_joined(.windows, &.{
        .base = "\\\\srv\\share",
        .expected = "\\\\srv\\share",
        .relative = "..\\..",
    });
    try expect_joined(.windows, &.{
        .base = "\\\\?\\C:\\a",
        .expected = "\\\\?\\C:\\",
        .relative = "..\\..",
    });

    const windows = PathType(.windows);

    try expectEqualStrings("\\\\server\\share", windows.directory_of("\\\\server\\share"));
    try expectEqualStrings("\\\\server\\share\\", windows.directory_of("\\\\server\\share\\"));
    try expectEqualStrings("\\\\server\\share\\", windows.directory_of("\\\\server\\share\\a"));
    try expectEqualStrings("\\\\server\\share\\a", windows.directory_of("\\\\server\\share\\a\\b"));
    try expectEqualStrings("\\\\?\\C:\\", windows.directory_of("\\\\?\\C:\\a"));
    try expectEqualStrings("\\\\?\\C:", windows.directory_of("\\\\?\\C:"));
    try expectEqualStrings("\\\\server\\share\\", windows.trimmed("\\\\server\\share\\"));
    try expectEqualStrings("\\\\server\\share\\", windows.trimmed("\\\\server\\share\\\\"));
    try expectEqualStrings("\\\\server\\share\\a", windows.trimmed("\\\\server\\share\\a\\"));
}

test "windows containment ignores separator shape and ascii case" {
    const windows = PathType(.windows);

    try expect(windows.contains(&.{ .directory = "C:\\a", .path = "C:/a/b" }));
    try expect(windows.contains(&.{ .directory = "C:\\Users", .path = "c:\\users\\x" }));
    try expect(windows.contains(&.{ .directory = "C:\\Project", .path = "C:\\project\\a.py" }));
    try expect(windows.contains(&.{ .directory = "C:\\a\\", .path = "c:/a" }));
    try expect(windows.contains(&.{ .directory = "C:\\", .path = "c:/a" }));
    try expect(windows.contains(&.{
        .directory = "\\\\server\\share",
        .path = "//SERVER/SHARE/a/b",
    }));
    try expect(windows.contains(&.{
        .directory = "\\\\server\\share\\",
        .path = "\\\\server\\share\\a",
    }));
    try expect(windows.contains(&.{ .directory = "\\\\?\\C:\\a", .path = "\\\\?\\c:\\A\\b" }));

    try expect(!windows.contains(&.{ .directory = "C:\\a", .path = "C:/ab" }));
    try expect(!windows.contains(&.{ .directory = "C:\\a", .path = "d:\\a\\b" }));
    try expect(!windows.contains(&.{
        .directory = "\\\\server\\share",
        .path = "\\\\server\\share2\\a",
    }));
    try expect(!windows.contains(&.{ .directory = "\\", .path = "\\\\server\\share" }));
    try expect(!windows.contains(&.{ .directory = "/", .path = "//server/share" }));

    const posix = PathType(.posix);

    try expect(!posix.contains(&.{ .directory = "/a/b", .path = "/A/b/c" }));
    try expect(!posix.contains(&.{ .directory = "/a/b", .path = "/a\\b/c" }));

    try expect_relative(.windows, &.{
        .expected = "b/c.py",
        .held_path = "C:/a/b/c.py",
        .root = "C:\\a",
    });
    try expect_relative(.windows, &.{
        .expected = "x",
        .held_path = "c:\\users\\x",
        .root = "C:\\Users",
    });
    try expect_relative(.windows, &.{
        .expected = "a.py",
        .held_path = "C:\\project\\a.py",
        .root = "C:\\Project",
    });
    try expect_relative(.windows, &.{
        .expected = "a/b",
        .held_path = "c:/a/b",
        .root = "C:\\",
    });
    try expect_relative(.windows, &.{
        .expected = "a/b",
        .held_path = "//SERVER/SHARE/a/b",
        .root = "\\\\server\\share",
    });
    try expect_relative(.windows, &.{
        .expected = "\\\\server\\share2\\a",
        .held_path = "\\\\server\\share2\\a",
        .root = "\\\\server\\share",
    });
}

test "windows containment folds letters through the upcase table" {
    const Case = struct {
        directory: []const u8,
        expected: ?[]const u8,
        path: []const u8,
    };

    const cases = [_]Case{
        .{ .directory = "C:\\Émile", .expected = "x", .path = "c:\\émile\\x" },
        .{ .directory = "C:\\émile\\", .expected = "", .path = "c:/ÉMILE" },
        .{ .directory = "C:\\Émile", .expected = null, .path = "c:\\émilex\\y" },
        .{ .directory = "C:\\É", .expected = null, .path = "C:\\E\\x" },
        .{ .directory = "C:\\ДОМ", .expected = "a.py", .path = "c:\\дом\\a.py" },
        .{ .directory = "C:\\日本", .expected = "x", .path = "c:\\日本\\x" },
        .{ .directory = "C:\\ÿ", .expected = "x", .path = "c:\\Ÿ\\x" },
        .{ .directory = "C:\\straße", .expected = null, .path = "C:\\STRASSE\\x" },
        .{ .directory = "C:\\Ⱥb", .expected = "x\\y", .path = "c:\\ⱥB\\x\\y" },
        .{ .directory = "C:\\ⱥb", .expected = "x\\y", .path = "c:\\ȺB\\x\\y" },
        .{
            .directory = "C:\\Émile\\É",
            .expected = "Fichier.py",
            .path = "c:/ÉMILE/é/Fichier.py",
        },
        .{
            .directory = "\\\\Сервер\\Общий",
            .expected = "a",
            .path = "//сервер/общий/a",
        },
        .{
            .directory = "\\\\Ⱥ\\É",
            .expected = "a",
            .path = "\\\\ⱥ\\é\\a",
        },
        .{
            .directory = "\\\\Сервер\\Общий",
            .expected = null,
            .path = "\\\\сервер\\общее\\a",
        },
        .{ .directory = "C:\\\xc9", .expected = "x", .path = "c:\\\xc9\\x" },
        .{ .directory = "C:\\\xc9", .expected = null, .path = "c:\\\xe9\\x" },
        .{ .directory = "C:\\É", .expected = null, .path = "c:\\\xc3" },
    };

    const windows = PathType(.windows);
    const posix = PathType(.posix);

    for (cases) |case| {
        const under: Under = .{ .directory = case.directory, .path = case.path };

        try std.testing.expectEqual(case.expected != null, windows.contains(&under));

        try expect_relative(.windows, &.{
            .expected = case.expected orelse case.path,
            .held_path = case.path,
            .root = case.directory,
        });
    }

    try expect(!posix.contains(&.{ .directory = "/Émile", .path = "/émile/x" }));
    try expect(posix.contains(&.{ .directory = "/Émile", .path = "/Émile/x" }));
}

test "windows segments and file name skip the drive or share prefix" {
    const windows = PathType(.windows);

    try expectEqualStrings("", windows.file_name("C:\\"));
    try expectEqualStrings("", windows.file_name("C:/"));
    try expectEqualStrings("", windows.file_name("C:"));
    try expectEqualStrings("", windows.file_name("\\\\server\\share"));
    try expectEqualStrings("", windows.file_name("\\\\server\\share\\"));
    try expectEqualStrings("", windows.file_name("\\\\?\\C:\\"));
    try expectEqualStrings("", windows.file_name("\\\\?\\UNC\\server\\share\\"));
    try expectEqualStrings("main.zig", windows.file_name("C:\\dir\\main.zig"));
    try expectEqualStrings("main.zig", windows.file_name("C:main.zig"));
    try expectEqualStrings("main.zig", windows.file_name("\\\\server\\share\\main.zig"));
    try expectEqualStrings("main.zig", windows.file_name("\\\\?\\C:\\dir\\main.zig"));

    var drive_root = windows.segments("C:\\");
    var share_root = windows.segments("\\\\server\\share\\");
    var drive_path = windows.segments("C:\\src\\main.zig");
    var share_path = windows.segments("\\\\server\\share\\src\\main.zig");
    const drive_empty = drive_root.next();
    const share_empty = share_root.next();
    const drive_first = drive_path.next().?;
    const drive_second = drive_path.next().?;
    const drive_past = drive_path.next();

    try expect(drive_empty == null);
    try expect(share_empty == null);
    try expectEqualStrings("src", drive_first);
    try expectEqualStrings("main.zig", drive_second);
    try expect(drive_past == null);

    const share_first = share_path.next().?;

    try expectEqualStrings("src", share_first);

    const share_second = share_path.next().?;

    try expectEqualStrings("main.zig", share_second);

    const share_past = share_path.next();

    try expect(share_past == null);
}

test "a rooted path starts at a separator, a drive, or a share" {
    const posix = PathType(.posix);

    try expect(posix.is_rooted("/"));
    try expect(posix.is_rooted("/x"));
    try expect(!posix.is_rooted(""));
    try expect(!posix.is_rooted("x/y"));
    try expect(!posix.is_rooted("\\x"));
    try expect(!posix.is_rooted("C:/x"));

    const windows = PathType(.windows);

    try expect(windows.is_rooted("/"));
    try expect(windows.is_rooted("/x"));
    try expect(windows.is_rooted("\\x"));
    try expect(windows.is_rooted("C:"));
    try expect(windows.is_rooted("C:x"));
    try expect(windows.is_rooted("C:\\x"));
    try expect(windows.is_rooted("//server/share"));
    try expect(!windows.is_rooted(""));
    try expect(!windows.is_rooted("x\\y"));
    try expect(!windows.is_rooted("../x"));
}

test "windows relative drive and rooted paths keep the base drive in join" {
    const windows = PathType(.windows);

    try expect(!windows.is_absolute("C:foo"));
    try expect(!windows.is_absolute("C:"));
    try expect(!windows.is_absolute("\\x"));
    try expect(!windows.is_absolute("/x"));
    try expect(!windows.is_absolute("\\"));
    try expect(!windows.is_absolute("/"));
    try expect(windows.is_absolute("C:\\"));
    try expect(windows.is_absolute("C:/"));
    try expect(windows.is_absolute("\\\\server\\share"));
    try expect(windows.is_absolute("\\\\server\\share\\a"));
    try expect(windows.is_absolute("//server/share/a"));
    try expect(windows.is_absolute("\\\\?\\C:\\a"));
    try expect(windows.is_absolute("\\\\?\\C:"));
    try expect(windows.is_absolute("\\\\?\\UNC\\server\\share"));
    try expect(windows.is_absolute("\\\\.\\COM1"));

    try expect_joined(.windows, &.{ .base = "C:\\a", .expected = "C:\\x", .relative = "\\x" });
    try expect_joined(.windows, &.{
        .base = "C:\\a",
        .expected = "C:/x/y.zig",
        .relative = "/x/y.zig",
    });
    try expect_joined(.windows, &.{
        .base = "C:\\a\\b",
        .expected = "C:\\y",
        .relative = "\\x\\..\\y",
    });
    try expect_joined(.windows, &.{ .base = "C:\\a", .expected = "C:\\", .relative = "\\" });
    try expect_joined(.windows, &.{ .base = "C:a", .expected = "C:\\x", .relative = "\\x" });
    try expect_joined(.windows, &.{
        .base = "\\\\server\\share\\a",
        .expected = "\\\\server\\share\\x",
        .relative = "\\x",
    });
    try expect_joined(.windows, &.{
        .base = "\\\\?\\C:\\a",
        .expected = "\\\\?\\C:\\x",
        .relative = "/x",
    });
    try expect_joined(.windows, &.{ .base = "C:\\a", .expected = "D:\\x", .relative = "D:\\x" });
    try expect_joined(.windows, &.{ .base = "C:\\a", .expected = "D:rel", .relative = "D:rel" });
    try expect_joined(.windows, &.{ .base = "C:\\a", .expected = "C:rel", .relative = "C:rel" });
    try expect_joined(.windows, &.{ .base = "a\\b", .expected = "\\x", .relative = "\\x" });
}
