const std = @import("std");
const assert = std.debug.assert;
const CloseScope = elements.CloseScope;
const Decisions = decisions_module.Decisions;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Failures = @import("failures.zig").Failures;
const Guard = decisions_module.Guard;
const Implicit = elements.Implicit;
const Namespace = elements.Namespace;
const Span = @import("../../stdx.zig").bounded.Span;
const decisions_module = @import("decisions.zig");
const elements = @import("elements.zig");

pub const Tag = struct {
    encoding: Guard = .never,
    end: u32,
    font: Guard = .never,
    name: Name,
    offset: u32,
    self_closing: bool = false,
};

pub const Name = struct {
    hash: u64,
    span: Span,
    text: []const u8,

    pub fn of(text: []const u8, span: Span) Name {
        assert(text.len > 0);

        return .{ .hash = named(text), .span = span, .text = text };
    }
};

pub const Construction = struct {
    body_closed: Guard,
    body_seen: Guard,
    close_seen: Guard,
    crossed: [scope_count]Guard,
    decisions: *Decisions,
    doctype_seen: Guard,
    element_count: u32,
    elements: [element_count_max]Element,
    failures: *Failures,
    formatting: [formatting_count_max]Formatting,
    formatting_count: u32,
    head_closed: Guard,
    html_closed: Guard,
    id_next: u32,
    non_table_seen: Guard,
    quirks: Guard,
    root_seen: Guard,
    source: []const u8,

    const Element = struct {
        barriers: Barriers,
        flags: Flags,
        guard: Guard,
        id: u32,
        kind: Kind,
        name: Name,
        namespace: Namespace,
        offset: u32,

        const Barriers = std.EnumSet(CloseScope);

        const Flags = packed struct(u8) {
            boundary: bool = false,
            closable: bool = false,
            foreign: bool = false,
            marker: bool = false,
            optional: bool = false,
            part: bool = false,
            special: bool = false,
            unused: u1 = 0,
        };

        const Kind = enum {
            implicit,
            reopened,
            token,
        };

        fn is(element: *const Element, hash: u64) bool {
            if (element.flags.foreign) return false;
            return element.name.hash == hash;
        }
    };

    const Formatting = struct {
        end: u32,
        guard: Guard,
        id: u32,
        name: Name,
        offset: u32,
        opened: Guard,
        reopening: Guard,

        fn is_marker(formatting: *const Formatting) bool {
            return formatting.id == 0;
        }
    };

    const Step = struct {
        guard: Guard,
        index: u32,
    };

    const Walk = struct {
        construction: *Construction,
        position: u32,
        residual: Guard,

        fn next(held: *Walk) ?Step {
            const construction = held.construction;

            assert(held.position <= element_count_max);

            held.position = @min(held.position, construction.element_count);

            for (0..held.position) |_| {
                if (held.position == 0) break;
                if (!held.residual.possible()) break;

                held.position -= 1;

                const element = &construction.elements[held.position];
                const guard = construction.decisions.both(.{ element.guard, held.residual });

                if (guard.possible()) return .{ .guard = guard, .index = held.position };
            }

            return null;
        }

        fn stop(held: *Walk, guard: Guard) void {
            const decisions = held.construction.decisions;

            assert(held.position <= element_count_max);

            held.residual = decisions.except(.{ .drop = guard, .of = held.residual });
        }
    };

    const Removal = struct {
        closer: ?[]const u8,
        index: u32,
        itself: enum { closed, matched } = .closed,
    };

    const Rooted = struct {
        colgroup: Guard = .never,
        none: Guard = .never,
        part: Guard = .never,
        row: Guard = .never,
        table: Guard = .never,

        fn slot_of(rooted: *Rooted, element: *const Element) ?*Guard {
            assert(element.guard.is_node());

            if (element.flags.boundary) return &rooted.none;
            if (element.is(names.colgroup)) return &rooted.colgroup;
            if (element.is(names.tr)) return &rooted.row;
            if (element.is(names.table)) return &rooted.table;
            if (element.flags.part) return &rooted.part;
            return null;
        }
    };

    const Place = struct {
        name: Span,
        span: Span,
    };

    const Topped = struct {
        closer: []const u8,
        name: []const u8,
    };

    const Closing = struct {
        closer: ?[]const u8,
        itself: @FieldType(Removal, "itself") = .closed,
        name: []const u8,
        scope: CloseScope = .default,
    };

    pub fn reset(construction: *Construction, failures: *Failures, source: []const u8) void {
        assert(failures.failure_count > 0);

        construction.decisions = failures.decisions;
        construction.element_count = 0;
        construction.failures = failures;
        construction.formatting_count = 0;
        construction.id_next = 1;
        construction.source = source;

        inline for (state_names) |name| @field(construction, name) = .never;

        assert(construction.id_next > 0);
    }

    pub fn guards_mark(construction: *Construction) void {
        assert(construction.element_count <= element_count_max);
        assert(construction.formatting_count <= formatting_count_max);

        const decisions = construction.decisions;

        inline for (state_names) |name| decisions.mark(@field(construction, name));

        for (construction.elements[0..construction.element_count]) |*element| {
            decisions.mark(element.guard);
        }

        for (construction.formatting[0..construction.formatting_count]) |*formatting| {
            decisions.mark(formatting.guard);
            decisions.mark(formatting.opened);
        }
    }

    pub fn guards_forward(construction: *Construction) void {
        assert(construction.element_count <= element_count_max);
        assert(construction.formatting_count <= formatting_count_max);

        const decisions = construction.decisions;

        inline for (state_names) |name| {
            @field(construction, name) = decisions.forward(@field(construction, name));
        }

        for (construction.elements[0..construction.element_count]) |*element| {
            element.guard = decisions.forward(element.guard);
        }

        for (construction.formatting[0..construction.formatting_count]) |*formatting| {
            formatting.guard = decisions.forward(formatting.guard);
            formatting.opened = decisions.forward(formatting.opened);
        }
    }

    pub fn doctype(
        construction: *Construction,
        span: Span,
        options: *const struct { guard: Guard, quirks: Guard },
    ) Guard {
        assert(span.length > 0);
        assert(options.quirks.is_node());
        assert(options.guard.is_node());

        const decisions = construction.decisions;
        var stray = construction.stack_filled(options.guard);

        inline for (.{
            "body_seen",
            "close_seen",
            "doctype_seen",
            "head_closed",
            "html_closed",
            "root_seen",
        }) |name| {
            const seen = decisions.both(.{ @field(construction, name), options.guard });

            stray = decisions.either(.{ stray, seen });
        }

        construction.report(
            .unexpected_doctype,
            &.{ .name = .empty, .span = .{ .length = 0, .offset = span.offset } },
            stray,
        );

        const first = decisions.except(.{ .drop = construction.doctype_seen, .of = options.guard });

        const kept = decisions.except(.{
            .drop = stray,
            .of = decisions.both(.{ first, options.quirks }),
        });

        construction.quirks = decisions.either(.{
            construction.quirks,
            decisions.either(.{ kept, decisions.both(.{ first, stray }) }),
        });
        construction.doctype_seen = decisions.either(.{ construction.doctype_seen, options.guard });

        return decisions.except(.{ .drop = stray, .of = options.guard });
    }

    pub fn text(construction: *Construction, offset: u32, spaced: bool, guard: Guard) void {
        assert(construction.element_count <= element_count_max);
        assert(offset < std.math.maxInt(u32));
        assert(guard.is_node());

        const decisions = construction.decisions;

        if (!guard.possible()) return;

        if (!spaced) {
            construction.body_reopen(
                .unexpected_text,
                &.{ .name = .empty, .span = .{ .length = 0, .offset = offset } },
                guard,
            );
            construction.text_in_root(guard);
        }

        const rooted = construction.table_rooted(guard);

        if (!spaced) {
            construction.top_close(&.{ .closer = "colgroup", .name = "colgroup" }, rooted.colgroup);
            construction.report(
                .unexpected_table_text,
                &.{ .name = .empty, .span = .{ .length = 0, .offset = offset } },
                decisions.either(.{ rooted.colgroup, construction.top_part(guard) }),
            );
        }

        const outside = construction.foreign_outside(rooted.none);

        construction.formatting_reopen(outside);
    }

    pub fn start_tag(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        assert(tag.end > 0);
        assert(guard.is_node());

        const decisions = construction.decisions;
        const span: Span = .{ .length = 0, .offset = tag.offset };
        const split = [2]Guard{ tag.encoding, tag.font };

        construction.body_reopen(
            .unexpected_open_tag,
            &.{ .name = tag.name.span, .span = span },
            guard,
        );

        var raw: Guard = .never;

        for (0..4) |choice| {
            var held = guard;
            var chosen = tag.*;

            for (split, 0..) |flag, bit| {
                const set = choice >> @intCast(bit) & 1 == 1;

                held = if (set)
                    decisions.both(.{ held, flag })
                else
                    decisions.except(.{ .drop = flag, .of = held });
            }

            if (!held.possible()) continue;

            chosen.encoding = if (choice & 1 == 1) .always else .never;
            chosen.font = if (choice & 2 == 2) .always else .never;
            raw = decisions.either(.{ raw, construction.start_chosen(&chosen, held) });
        }

        return raw;
    }

    pub fn end_tag(construction: *Construction, tag: *const Tag, guard: Guard) void {
        assert(tag.end > 0);
        assert(guard.is_node());

        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const span: Span = .{ .length = 0, .offset = tag.offset };
        const place: Place = .{ .name = tag.name.span, .span = span };

        construction.close_seen = decisions.either(.{ construction.close_seen, guard });

        if (hash == names.html) {
            const again = decisions.both(.{ construction.html_closed, guard });

            construction.body_reopen(.unexpected_close_tag, &place, again);

            const fresh = decisions.except(.{ .drop = again, .of = guard });
            const ending = decisions.both(.{ fresh, construction.body_closed });

            construction.html_closed = decisions.either(.{ construction.html_closed, ending });

            const rest = decisions.except(.{ .drop = ending, .of = guard });

            return construction.end_open(tag, &place, rest);
        }

        construction.body_reopen(.unexpected_close_tag, &place, guard);
        construction.end_open(tag, &place, guard);
    }

    pub fn finish(construction: *Construction, guard: Guard) void {
        assert(construction.element_count <= element_count_max);

        const decisions = construction.decisions;
        const open = decisions.except(.{ .drop = construction.body_closed, .of = guard });
        const count = construction.element_count;

        for (0..count) |distance| {
            const element = &construction.elements[count - 1 - distance];

            if (element.kind != .token) continue;

            const silent = element.flags.optional and !element.flags.foreign;
            if (silent) continue;

            construction.report(
                .unclosed_element,
                &.{ .name = element.name.span, .span = .{ .length = 0, .offset = element.offset } },
                decisions.both(.{ element.guard, open }),
            );
        }
    }

    pub fn foreign(construction: *Construction, guard: Guard) Guard {
        assert(construction.element_count <= element_count_max);

        const outside = construction.foreign_outside(guard);

        return construction.decisions.except(.{ .drop = outside, .of = guard });
    }

    fn report(
        construction: *Construction,
        kind: Diagnostic.Kind,
        place: *const Place,
        guard: Guard,
    ) void {
        assert(place.span.length == 0);
        assert(guard.is_node());

        construction.failures.record(
            .construction,
            &.{ .kind = kind, .name = place.name, .span = place.span },
            guard,
        );
    }

    fn walk(construction: *Construction, guard: Guard) Walk {
        assert(construction.element_count <= element_count_max);

        return .{
            .construction = construction,
            .position = construction.element_count,
            .residual = guard,
        };
    }

    fn raise(construction: *Construction, comptime name: []const u8, guard: Guard) void {
        assert(@hasField(Construction, name));
        assert(guard.is_node());

        @field(construction, name) = construction.decisions.either(.{
            @field(construction, name),
            guard,
        });
    }

    fn body_reopen(
        construction: *Construction,
        kind: Diagnostic.Kind,
        place: *const Place,
        guard: Guard,
    ) void {
        assert(construction.element_count <= element_count_max);
        assert(guard.is_node());

        const decisions = construction.decisions;
        const closed = decisions.both(.{ construction.body_closed, guard });

        if (!closed.possible()) return;

        construction.failures.record(
            .construction,
            &.{
                .is_recovered = kind != .unexpected_close_tag,
                .kind = kind,
                .name = place.name,
                .span = place.span,
            },
            closed,
        );
        construction.body_closed = decisions.except(.{
            .drop = closed,
            .of = construction.body_closed,
        });
    }

    fn stack_filled(construction: *Construction, guard: Guard) Guard {
        var tops = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;

            tops.stop(step.guard);
        }

        return construction.decisions.except(.{ .drop = tops.residual, .of = guard });
    }

    fn open_named(construction: *Construction, hash: u64, guard: Guard) Guard {
        assert(construction.element_count <= element_count_max);
        assert(guard.is_node());

        const decisions = construction.decisions;
        var held: Guard = .never;

        for (construction.elements[0..construction.element_count]) |*element| {
            if (!element.is(hash)) continue;

            held = decisions.either(.{ held, decisions.both(.{ element.guard, guard }) });
        }

        return held;
    }

    fn foreign_outside(construction: *Construction, guard: Guard) Guard {
        var tops = construction.walk(guard);
        var held: Guard = .never;

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const element = &construction.elements[step.index];

            tops.stop(step.guard);

            if (element.namespace.is_foreign_content()) continue;

            held = construction.decisions.either(.{ held, step.guard });
        }

        return construction.decisions.either(.{ held, tops.residual });
    }

    fn top_part(construction: *Construction, guard: Guard) Guard {
        var tops = construction.walk(guard);
        var held: Guard = .never;

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const element = &construction.elements[step.index];

            tops.stop(step.guard);

            if (!element.flags.part) continue;
            if (element.is(names.colgroup)) continue;

            held = construction.decisions.either(.{ held, step.guard });
        }

        return held;
    }

    fn text_in_root(construction: *Construction, guard: Guard) void {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const templated = construction.open_named(names.template, guard);
        const outside = decisions.except(.{ .drop = templated, .of = guard });

        if (!outside.possible()) return;

        construction.top_close(&.{ .closer = "body", .name = "head" }, outside);

        const filled = construction.stack_filled(outside);

        construction.raise("non_table_seen", decisions.except(.{ .drop = filled, .of = outside }));
        construction.raise("root_seen", outside);
        construction.raise("body_seen", outside);
        construction.raise("head_closed", outside);
    }

    fn top_close(construction: *Construction, topped: *const Topped, guard: Guard) void {
        var tops = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;

            tops.stop(step.guard);

            if (!construction.elements[step.index].is(named(topped.name))) continue;

            construction.remove(
                &.{ .closer = topped.closer, .index = step.index },
                step.guard,
            );
        }
    }

    fn table_rooted(construction: *Construction, guard: Guard) Rooted {
        assert(guard.is_node());

        const decisions = construction.decisions;
        var rooted: Rooted = .{};
        var search = construction.walk(guard);
        var topped = guard;

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const top = decisions.both(.{ topped, step.guard });

            topped = decisions.except(.{ .drop = step.guard, .of = topped });

            const slot = rooted.slot_of(element) orelse continue;
            const reached = if (slot == &rooted.colgroup) top else step.guard;
            const nested = decisions.except(.{ .drop = reached, .of = step.guard });

            slot.* = decisions.either(.{ slot.*, reached });
            rooted.none = decisions.either(.{ rooted.none, nested });
            search.stop(step.guard);
        }

        rooted.none = decisions.either(.{ rooted.none, search.residual });

        return rooted;
    }

    fn remove(construction: *Construction, removal: *const Removal, guard: Guard) void {
        assert(removal.index < construction.element_count);
        assert(guard.is_node());

        if (!guard.possible()) return;

        const decisions = construction.decisions;
        const count = construction.element_count;

        for (0..count - removal.index) |distance| {
            const index = count - 1 - @as(u32, @intCast(distance));
            const element = &construction.elements[index];
            const popped = decisions.both(.{ element.guard, guard });

            if (!popped.possible()) continue;

            const itself = index == removal.index;
            const excused = if (itself)
                removal.itself == .matched or elements.end_optional(element.name.text)
            else
                elements.end_optional_in(element.name.text, removal.closer);

            const unclosed = element.kind == .token and !excused;

            if (unclosed) {
                construction.report(
                    .unclosed_element,
                    &.{
                        .name = element.name.span,
                        .span = .{ .length = 0, .offset = element.offset },
                    },
                    popped,
                );
            }

            construction.pop(index, popped);
        }

        construction.trim();
    }

    fn pop(construction: *Construction, index: u32, guard: Guard) void {
        assert(index < construction.element_count);
        assert(guard.is_node());

        const decisions = construction.decisions;
        const element = &construction.elements[index];

        element.guard = decisions.except(.{ .drop = guard, .of = element.guard });

        if (element.id > 0) {
            for (construction.formatting[0..construction.formatting_count]) |*formatting| {
                if (formatting.id != element.id) continue;

                formatting.opened = decisions.except(.{ .drop = guard, .of = formatting.opened });
            }
        }

        if (element.flags.marker) construction.formatting_clear(guard);
    }

    fn trim(construction: *Construction) void {
        assert(construction.element_count <= element_count_max);

        for (0..construction.element_count) |_| {
            if (construction.elements[construction.element_count - 1].guard.possible()) break;

            construction.element_count -= 1;
        }

        for (0..construction.formatting_count) |_| {
            const last = construction.formatting_count - 1;

            if (construction.formatting[last].guard.possible()) break;

            construction.formatting_count -= 1;
        }
    }

    pub fn compact(construction: *Construction) void {
        assert(construction.element_count <= element_count_max);

        var kept: u32 = 0;

        for (0..construction.element_count) |index| {
            if (!construction.elements[index].guard.possible()) continue;

            construction.elements[kept] = construction.elements[index];
            kept += 1;
        }

        construction.element_count = kept;

        var listed: u32 = 0;

        for (0..construction.formatting_count) |index| {
            if (!construction.formatting[index].guard.possible()) continue;

            construction.formatting[listed] = construction.formatting[index];
            listed += 1;
        }

        construction.formatting_count = listed;
    }

    fn push(construction: *Construction, element: *const Element) void {
        assert(construction.element_count <= element_count_max);

        if (!element.guard.possible()) return;
        if (construction.element_count == element_count_max) construction.compact();

        if (construction.element_count == element_count_max) {
            construction.decisions.exhausted = true;

            return;
        }

        construction.elements[construction.element_count] = element.*;
        construction.element_count += 1;
    }

    fn push_implicit(construction: *Construction, implicit: Implicit, guard: Guard) void {
        const name = implicit.name();
        const element = element_of(&.of(name, .empty), .html);

        assert(element.flags.part);

        var held = element;

        held.guard = guard;
        held.kind = .implicit;
        construction.push(&held);
    }

    fn start_chosen(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        const decisions = construction.decisions;
        var by_namespace: [namespace_count]Guard = @splat(.never);
        var tops = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const slot = &by_namespace[@backingInt(construction.elements[step.index].namespace)];

            slot.* = decisions.either(.{ slot.*, step.guard });
            tops.stop(step.guard);
        }

        const html = &by_namespace[@backingInt(Namespace.html)];

        html.* = decisions.either(.{ html.*, tops.residual });

        var raw: Guard = .never;

        for (std.enums.values(Namespace)) |parent| {
            const held = by_namespace[@backingInt(parent)];

            if (!held.possible()) continue;

            if (parent.is_foreign_child_start(tag.name.text)) {
                const breaks = parent.is_foreign_content() and
                    elements.is_foreign_breakout(tag.name.text, tag.font.possible());

                if (!breaks) {
                    const child = parent.child_for(tag.name.text, tag.encoding.possible());

                    construction.push_tag(tag, child, held);

                    continue;
                }

                construction.report(.unexpected_open_tag, &place_of(tag), held);
                construction.foreign_leave(held);
            }

            const namespace = Namespace.html.child_for(tag.name.text, false);
            const inserted = construction.start_html(tag, namespace, held);

            raw = decisions.either(.{ raw, inserted });
        }

        return raw;
    }

    fn foreign_leave(construction: *Construction, guard: Guard) void {
        assert(construction.element_count <= element_count_max);

        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;

            if (construction.elements[step.index].namespace.is_foreign_content()) {
                construction.pop(step.index, step.guard);
            } else {
                search.stop(step.guard);
            }
        }

        construction.trim();
    }

    fn push_tag(
        construction: *Construction,
        tag: *const Tag,
        namespace: Namespace,
        guard: Guard,
    ) void {
        assert(tag.end > 0);
        assert(guard.is_node());

        if (!guard.possible()) return;

        const html = !namespace.is_foreign();
        const childless = html and elements.is_void(tag.name.text);
        if (childless) return;

        const ended = tag.self_closing and !html;
        if (ended) return;

        var element = element_of(&tag.name, namespace);

        element.guard = guard;
        element.offset = tag.offset;

        const formats = html and elements.is_formatting(tag.name.text);

        if (formats) {
            element.id = construction.id_next;
            construction.id_next += 1;
            construction.formatting_limit(tag, guard);
            construction.formatting_push(&.{
                .end = tag.end,
                .guard = guard,
                .id = element.id,
                .name = tag.name,
                .offset = tag.offset,
                .opened = guard,
                .reopening = .never,
            });
        }

        if (element.flags.marker) {
            construction.formatting_push(&.{
                .end = tag.end,
                .guard = guard,
                .id = 0,
                .name = tag.name,
                .offset = tag.offset,
                .opened = guard,
                .reopening = .never,
            });
        }

        construction.push(&element);
    }

    fn start_html(
        construction: *Construction,
        tag: *const Tag,
        namespace: Namespace,
        guard: Guard,
    ) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const place = place_of(tag);

        if (tag.name.hash == names.image) {
            construction.report(.unexpected_open_tag, &place, guard);
            construction.formatting_reopen(guard);
            construction.root_opened(tag, guard);

            return .never;
        }

        const refused = construction.start_refused(tag, guard);

        construction.report(.unexpected_open_tag, &place, refused);

        var held = decisions.except(.{ .drop = refused, .of = guard });

        held = construction.start_in_table(tag, held);
        held = construction.start_in_form(tag, held);
        held = construction.start_in_select(tag, held);

        if (!held.possible()) return .never;

        construction.start_in_ruby(tag, held);
        construction.start_repeated(tag, held);
        construction.implied_close(tag, held);
        construction.start_table_part(tag, held);

        const name = tag.name.text;
        if (elements.reconstructs_formatting(name)) construction.formatting_reopen(held);

        construction.root_opened(tag, held);

        const html = !namespace.is_foreign();
        const misused = tag.self_closing and html and !elements.is_void(name);

        if (misused) {
            construction.report(.self_closing_non_void, &place, held);
        }

        construction.push_tag(tag, namespace, held);

        return if (html) held else .never;
    }

    fn start_refused(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const hash = tag.name.hash;

        if (elements.is_table_section_tag(tag.name.text)) {
            const allowed = construction.table_part_allowed(guard);

            return decisions.except(.{ .drop = allowed, .of = guard });
        }

        const rooted = hash == names.html or
            hash == names.head or
            hash == names.body or
            hash == names.frameset or
            hash == names.frame;

        if (!rooted) return .never;

        const templated = construction.open_named(names.template, guard);
        const framed = decisions.except(.{
            .drop = templated,
            .of = construction.open_named(names.frameset, guard),
        });
        const unframed = decisions.except(.{ .drop = framed, .of = guard });

        if (hash == names.frame) return unframed;

        const closed = decisions.either(.{ templated, construction.html_closed });
        const seen = switch (hash) {
            names.html => decisions.either(.{
                construction.root_seen,
                construction.stack_filled(guard),
            }),
            names.head => decisions.either(.{
                decisions.either(.{ construction.body_seen, construction.head_closed }),
                decisions.either(.{ construction.open_named(names.head, guard), framed }),
            }),
            names.body => decisions.either(.{ construction.body_seen, framed }),
            else => decisions.both(.{ construction.body_seen, unframed }),
        };
        const refused = decisions.both(.{ guard, decisions.either(.{ closed, seen }) });

        if (hash == names.html) {
            const valid = decisions.except(.{ .drop = refused, .of = guard });

            construction.raise(
                "quirks",
                decisions.except(.{ .drop = construction.doctype_seen, .of = valid }),
            );
        }

        return refused;
    }

    fn table_part_allowed(construction: *Construction, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        var allowed: Guard = .never;
        var search = construction.walk(guard);
        var topped = guard;

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const top = decisions.both(.{ topped, step.guard });

            topped = decisions.except(.{ .drop = step.guard, .of = topped });

            const holds_part = element.is(names.table) or
                elements.is_table_section_tag(element.name.text);

            if (element.flags.foreign) {
                search.stop(step.guard);
            } else if (element.is(names.template)) {
                allowed = decisions.either(.{ allowed, top });
                search.stop(step.guard);
            } else if (holds_part) {
                allowed = decisions.either(.{ allowed, step.guard });
                search.stop(step.guard);
            } else {}
        }

        const emptied = decisions.both(.{ search.residual, topped });
        const begun = decisions.either(.{
            construction.doctype_seen,
            construction.non_table_seen,
        });

        return decisions.either(.{
            allowed,
            decisions.except(.{ .drop = begun, .of = emptied }),
        });
    }

    fn start_in_table(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const hash = tag.name.hash;
        var rooted = construction.table_rooted(guard);
        var held = decisions.except(.{ .drop = rooted.none, .of = guard });

        if (!held.possible()) return guard;

        const kept = hash == names.col or hash == names.template;

        if (kept) {
            held = decisions.except(.{ .drop = rooted.colgroup, .of = held });
        } else {
            construction.top_close(&.{ .closer = "colgroup", .name = "colgroup" }, rooted.colgroup);
            rooted = construction.table_rooted(held);
            held = decisions.except(.{ .drop = rooted.none, .of = held });
        }

        if (elements.is_table_passthrough(tag.name.text)) return guard;

        if (hash == names.form) {
            construction.report(.unexpected_open_tag, &place_of(tag), held);

            return decisions.except(.{ .drop = held, .of = guard });
        }

        if (hash == names.table) {
            construction.report(.unexpected_open_tag, &place_of(tag), held);
            _ = construction.close_scoped(
                &.{ .closer = "table", .itself = .matched, .name = "table", .scope = .table },
                held,
            );

            return guard;
        }

        if (elements.is_table_section_tag(tag.name.text)) {
            const celled = elements.is_table_cell(tag.name.text) or hash == names.tr;

            construction.table_clear(celled, held);

            return guard;
        }

        construction.report(.unexpected_open_tag, &place_of(tag), held);

        return guard;
    }

    fn table_clear(construction: *Construction, celled: bool, guard: Guard) void {
        assert(construction.element_count <= element_count_max);

        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const anchored = element.is(names.table) or (celled and element.flags.part);

            if (!anchored) continue;

            search.stop(step.guard);

            if (step.index + 1 >= construction.element_count) continue;

            construction.remove_above(
                &.{ .closer = element.name.text, .index = step.index },
                step.guard,
            );
        }
    }

    fn remove_above(construction: *Construction, removal: *const Removal, guard: Guard) void {
        assert(removal.index < construction.element_count);
        assert(guard.is_node());

        const count = construction.element_count;

        for (0..count - removal.index - 1) |distance| {
            const index = count - 1 - @as(u32, @intCast(distance));

            if (index >= construction.element_count) continue;

            const popped = construction.decisions.both(.{
                construction.elements[index].guard,
                guard,
            });

            if (!popped.possible()) continue;

            construction.close_reported(index, removal.closer, popped);
            construction.pop(index, popped);
        }

        construction.trim();
    }

    fn close_reported(
        construction: *Construction,
        index: u32,
        closer: ?[]const u8,
        guard: Guard,
    ) void {
        assert(index < construction.element_count);
        assert(guard.is_node());
        if (closer) |held| assert(held.len > 0);

        const element = &construction.elements[index];

        if (element.kind != .token) return;
        if (elements.end_optional_in(element.name.text, closer)) return;

        construction.report(
            .unclosed_element,
            &.{ .name = element.name.span, .span = .{ .length = 0, .offset = element.offset } },
            guard,
        );
    }

    fn close_scoped(construction: *Construction, closing: *const Closing, guard: Guard) Guard {
        const decisions = construction.decisions;
        const hash = named(closing.name);
        var blocked: Guard = .never;
        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];

            if (element.is(hash)) {
                search.stop(step.guard);
                construction.remove(
                    &.{ .closer = closing.closer, .index = step.index, .itself = closing.itself },
                    step.guard,
                );
            } else if (element.barriers.contains(closing.scope)) {
                blocked = decisions.either(.{ blocked, step.guard });
                search.stop(step.guard);
            } else {}
        }

        return decisions.either(.{ blocked, search.residual });
    }

    fn in_scope(construction: *Construction, name: []const u8, guard: Guard) Guard {
        assert(name.len > 0);

        const hash = named(name);
        var held: Guard = .never;
        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];

            if (element.is(hash)) {
                held = construction.decisions.either(.{ held, step.guard });
                search.stop(step.guard);
            } else if (element.barriers.contains(.default)) {
                search.stop(step.guard);
            } else {}
        }

        return held;
    }

    fn start_in_form(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;

        if (tag.name.hash != names.form) return guard;

        const nested = decisions.except(.{
            .drop = construction.open_named(names.template, guard),
            .of = construction.open_named(names.form, guard),
        });

        construction.report(.unexpected_open_tag, &place_of(tag), nested);

        return decisions.except(.{ .drop = nested, .of = guard });
    }

    fn start_in_select(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const again = hash == names.select;
        const closes = again or hash == names.input;

        if (closes) {
            const inside = construction.in_scope("select", guard);

            _ = construction.close_scoped(&.{ .closer = "select", .name = "select" }, inside);

            return if (again) decisions.except(.{ .drop = inside, .of = guard }) else guard;
        }

        const option = hash == names.option;
        const placed = option or hash == names.hr or hash == names.optgroup;

        if (!placed) return guard;

        const inside = construction.in_scope("select", guard);

        if (!inside.possible()) return guard;
        if (hash == names.hr) construction.implied_close(tag, inside);

        construction.implied_end(if (option) "optgroup" else null, inside);

        var misplaced = construction.in_scope("option", inside);

        if (!option) {
            misplaced = decisions.either(.{
                misplaced,
                construction.in_scope("optgroup", inside),
            });
        }

        construction.report(.unexpected_open_tag, &place_of(tag), misplaced);
        construction.push_placed(tag, inside);

        return decisions.except(.{ .drop = inside, .of = guard });
    }

    fn push_placed(construction: *Construction, tag: *const Tag, guard: Guard) void {
        assert(tag.end > 0);
        assert(guard.is_node());

        if (elements.reconstructs_formatting(tag.name.text)) construction.formatting_reopen(guard);

        construction.root_opened(tag, guard);

        const misused = tag.self_closing and !elements.is_void(tag.name.text);

        if (misused) {
            construction.report(.self_closing_non_void, &place_of(tag), guard);
        }

        construction.push_tag(tag, .html, guard);
    }

    fn implied_end(construction: *Construction, excluded: ?[]const u8, guard: Guard) void {
        assert(guard.is_node());
        if (excluded) |held| assert(held.len > 0);

        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const implied = !element.flags.foreign and
                elements.is_implied_end(element.name.text, excluded);

            if (implied) {
                construction.pop(step.index, step.guard);
            } else {
                search.stop(step.guard);
            }
        }

        construction.trim();
    }

    fn start_in_ruby(construction: *Construction, tag: *const Tag, guard: Guard) void {
        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const annotated = hash == names.rp or hash == names.rt;
        const unrelated = !annotated and hash != names.rb and hash != names.rtc;
        if (unrelated) return;

        construction.implied_end(
            if (annotated) "rtc" else null,
            construction.in_scope("ruby", guard),
        );

        var tops = construction.walk(guard);
        var valid: Guard = .never;

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const element = &construction.elements[step.index];

            tops.stop(step.guard);

            const expected = element.is(names.ruby) or
                (annotated and element.is(names.rtc));

            if (expected) valid = decisions.either(.{ valid, step.guard });
        }

        construction.report(
            .unexpected_open_tag,
            &place_of(tag),
            decisions.except(.{ .drop = valid, .of = guard }),
        );
    }

    fn start_repeated(construction: *Construction, tag: *const Tag, guard: Guard) void {
        assert(guard.is_node());

        const hash = tag.name.hash;

        const repeated = if (hash == names.a)
            construction.formatting_listed(hash, guard)
        else if (hash == names.nobr)
            construction.in_scope("nobr", guard)
        else
            return;

        construction.report(.unexpected_open_tag, &place_of(tag), repeated);
        _ = construction.formatting_end(tag, .{ .guard = repeated, .place = null });
    }

    fn implied_close(construction: *Construction, tag: *const Tag, guard: Guard) void {
        const decisions = construction.decisions;
        const crossed = &construction.crossed;
        var search = construction.walk(guard);

        crossed.* = @splat(.never);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = construction.elements[step.index];
            var kept = step.guard;

            if (element.flags.closable) {
                kept = construction.implied_close_at(tag, &element, &step);
            }

            if (element.is(names.template)) search.stop(step.guard);

            var barriers = element.barriers;
            var scopes = barriers.iterator();

            for (0..scope_count) |_| {
                const scope = scopes.next() orelse break;
                const slot = &crossed[@backingInt(scope)];

                slot.* = decisions.either(.{ slot.*, kept });
            }
        }
    }

    fn implied_close_at(
        construction: *Construction,
        tag: *const Tag,
        element: *const Element,
        step: *const Step,
    ) Guard {
        const decisions = construction.decisions;
        var closed: Guard = .never;

        for ([2]bool{ false, true }) |quirks| {
            const scope = elements.close_scope(&.{
                .open = element.name.text,
                .opening = tag.name.text,
                .quirks_mode = quirks,
            }) orelse continue;

            const reached = if (quirks)
                decisions.both(.{ step.guard, construction.quirks })
            else
                decisions.except(.{ .drop = construction.quirks, .of = step.guard });

            const free = decisions.except(.{
                .drop = construction.crossed[@backingInt(scope)],
                .of = reached,
            });

            closed = decisions.either(.{ closed, free });
        }

        if (!closed.possible()) return step.guard;

        construction.remove(
            &.{ .closer = element.name.text, .index = step.index },
            closed,
        );

        for (&construction.crossed) |*slot| {
            slot.* = decisions.except(.{ .drop = closed, .of = slot.* });
        }

        return decisions.except(.{ .drop = closed, .of = step.guard });
    }

    fn start_table_part(construction: *Construction, tag: *const Tag, guard: Guard) void {
        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const cell = elements.is_table_cell(tag.name.text) and hash != names.caption;
        const row = hash == names.tr;
        const column = hash == names.col;
        const unrelated = !cell and !row and !column;
        if (unrelated) return;

        var tops = construction.walk(guard);
        var in_part: Guard = .never;
        var in_table: Guard = .never;

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const element = &construction.elements[step.index];

            const groups_rows = !element.flags.foreign and
                elements.is_row_group(element.name.text);

            tops.stop(step.guard);

            if (element.is(names.table)) {
                in_table = decisions.either(.{ in_table, step.guard });
            } else if (groups_rows) {
                in_part = decisions.either(.{ in_part, step.guard });
            } else {}
        }

        if (column) return construction.push_implicit(.colgroup, in_table);

        construction.push_implicit(.tbody, in_table);

        if (row) return;

        const missing = decisions.either(.{ in_part, in_table });

        construction.report(.unexpected_open_tag, &place_of(tag), missing);
        construction.push_implicit(.table_row, missing);
    }

    fn root_opened(construction: *Construction, tag: *const Tag, guard: Guard) void {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const templated = construction.open_named(names.template, guard);
        const outside = decisions.except(.{ .drop = templated, .of = guard });

        if (!outside.possible()) return;

        if (!elements.is_table_section_tag(tag.name.text)) {
            const filled = construction.stack_filled(outside);

            construction.raise(
                "non_table_seen",
                decisions.except(.{ .drop = filled, .of = outside }),
            );
        }

        construction.raise("root_seen", outside);

        const rooted = hash == names.html or hash == names.head;
        if (rooted) return;

        const enters = hash == names.body or !elements.is_head_element(tag.name.text);
        const ends_head = hash == names.frameset or enters;
        if (ends_head) construction.raise("head_closed", outside);

        const begins_body = hash != names.frameset and enters;
        if (begins_body) construction.raise("body_seen", outside);
    }

    fn end_open(
        construction: *Construction,
        tag: *const Tag,
        place: *const Place,
        guard: Guard,
    ) void {
        const hash = tag.name.hash;
        var held = construction.end_foreign(tag, guard);

        if (!held.possible()) return;

        if (elements.is_formatting(tag.name.text)) {
            held = construction.formatting_end(tag, .{ .guard = held, .place = place });
        }

        const rooted = hash == names.head or hash == names.body or hash == names.html;

        if (rooted) {
            held = construction.end_root(tag, held);
        } else {
            held = construction.close_scoped(
                &.{
                    .closer = tag.name.text,
                    .itself = .matched,
                    .name = tag.name.text,
                    .scope = elements.end_tag_scope(tag.name.text),
                },
                held,
            );
        }

        construction.report(.unexpected_close_tag, place, held);
    }

    fn end_foreign(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        const decisions = construction.decisions;
        var html: Guard = .never;
        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];

            if (!element.flags.foreign) {
                html = decisions.either(.{ html, step.guard });
                search.stop(step.guard);
            } else if (element.name.hash == tag.name.hash) {
                search.stop(step.guard);
                construction.remove(
                    &.{ .closer = tag.name.text, .index = step.index, .itself = .matched },
                    step.guard,
                );
            } else {}
        }

        return decisions.either(.{ html, search.residual });
    }

    fn end_root(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const hash = tag.name.hash;
        const templated = construction.open_named(names.template, guard);
        const outside = decisions.except(.{ .drop = templated, .of = guard });

        if (hash == names.head) {
            const open = construction.open_named(hash, guard);
            const ended = decisions.either(.{ construction.head_closed, construction.body_seen });
            const omitted = decisions.except(.{
                .drop = decisions.either(.{ ended, open }),
                .of = outside,
            });
            const rest = construction.close_scoped(
                &.{ .closer = "head", .itself = .matched, .name = "head", .scope = .special },
                guard,
            );
            const handled = decisions.both(.{ rest, omitted });

            construction.raise("head_closed", outside);
            construction.raise("non_table_seen", handled);

            return decisions.except(.{ .drop = handled, .of = rest });
        }

        const again = decisions.both(.{ construction.html_closed, outside });
        const fresh = decisions.except(.{ .drop = again, .of = outside });

        construction.close_report_above(tag, fresh);
        construction.raise("body_closed", fresh);
        construction.raise("body_seen", fresh);
        construction.raise("head_closed", fresh);
        construction.raise("non_table_seen", fresh);

        if (hash == names.html) construction.raise("html_closed", fresh);

        return decisions.except(.{ .drop = fresh, .of = guard });
    }

    fn close_report_above(construction: *Construction, tag: *const Tag, guard: Guard) void {
        var search = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const matched = element.is(tag.name.hash) or element.is(names.html);

            if (matched) {
                search.stop(step.guard);
            } else {
                construction.close_reported(step.index, tag.name.text, step.guard);
            }
        }
    }

    fn formatting_push(construction: *Construction, formatting: *const Formatting) void {
        assert(construction.formatting_count <= formatting_count_max);

        if (construction.formatting_count == formatting_count_max) construction.compact();

        if (construction.formatting_count == formatting_count_max) {
            construction.decisions.exhausted = true;

            return;
        }

        construction.formatting[construction.formatting_count] = formatting.*;
        construction.formatting_count += 1;
    }

    fn formatting_clear(construction: *Construction, guard: Guard) void {
        assert(guard.is_node());

        const decisions = construction.decisions;
        var residual = guard;

        for (0..construction.formatting_count) |distance| {
            if (!residual.possible()) break;

            const index = construction.formatting_count - 1 - distance;
            const formatting = &construction.formatting[index];
            const held = decisions.both(.{ formatting.guard, residual });

            formatting.guard = decisions.except(.{ .drop = held, .of = formatting.guard });

            if (formatting.is_marker()) {
                residual = decisions.except(.{ .drop = held, .of = residual });
            }
        }
    }

    fn formatting_limit(construction: *Construction, tag: *const Tag, guard: Guard) void {
        assert(tag.end > 0);
        assert(guard.is_node());

        const decisions = construction.decisions;
        var seen = [3]Guard{ guard, .never, .never };

        for (0..construction.formatting_count) |distance| {
            const index = construction.formatting_count - 1 - distance;
            const formatting = &construction.formatting[index];

            if (formatting.is_marker()) {
                for (&seen) |*slot| {
                    slot.* = decisions.except(.{ .drop = formatting.guard, .of = slot.* });
                }

                continue;
            }

            if (formatting.name.hash != tag.name.hash) continue;
            if (!construction.same_tag(formatting, tag)) continue;

            const third = decisions.both(.{ formatting.guard, seen[2] });
            const second = decisions.both(.{ formatting.guard, seen[1] });
            const first = decisions.both(.{ formatting.guard, seen[0] });

            formatting.guard = decisions.except(.{ .drop = third, .of = formatting.guard });
            seen[2] = decisions.either(.{
                decisions.except(.{ .drop = third, .of = seen[2] }),
                second,
            });
            seen[1] = decisions.either(.{
                decisions.except(.{ .drop = second, .of = seen[1] }),
                first,
            });
            seen[0] = decisions.except(.{ .drop = first, .of = seen[0] });
        }
    }

    fn same_tag(
        construction: *const Construction,
        formatting: *const Formatting,
        tag: *const Tag,
    ) bool {
        const source = construction.source;

        assert(tag.end <= source.len);
        assert(formatting.end <= source.len);

        if (formatting.offset == tag.offset) return formatting.end == tag.end;

        const wrapped = formatting.offset > formatting.end or tag.offset > tag.end;
        if (wrapped) return false;

        const earlier = source[formatting.offset..formatting.end];

        return std.mem.eql(u8, earlier, source[tag.offset..tag.end]);
    }

    fn formatting_listed(construction: *Construction, hash: u64, guard: Guard) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        var held: Guard = .never;
        var residual = guard;

        for (0..construction.formatting_count) |distance| {
            const index = construction.formatting_count - 1 - distance;
            const formatting = &construction.formatting[index];
            const reached = decisions.both(.{ formatting.guard, residual });

            if (!reached.possible()) continue;

            if (formatting.is_marker()) {
                residual = decisions.except(.{ .drop = reached, .of = residual });
            } else if (formatting.name.hash == hash) {
                held = decisions.either(.{ held, reached });
                residual = decisions.except(.{ .drop = reached, .of = residual });
            } else {}
        }

        return held;
    }

    fn formatting_reopen(construction: *Construction, guard: Guard) void {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const count = construction.formatting_count;
        var missing = false;
        var residual = guard;

        for (0..count) |distance| {
            const formatting = &construction.formatting[count - 1 - distance];
            const reached = decisions.both(.{ formatting.guard, residual });
            const present = if (formatting.is_marker())
                reached
            else
                decisions.both(.{ reached, formatting.opened });

            residual = decisions.except(.{ .drop = present, .of = residual });
            formatting.reopening = decisions.except(.{ .drop = present, .of = reached });

            if (formatting.reopening.possible()) missing = true;
        }

        if (!missing) return;

        for (0..count) |index| {
            const formatting = &construction.formatting[index];

            if (!formatting.reopening.possible()) continue;

            var element = element_of(&formatting.name, .html);

            element.guard = formatting.reopening;
            element.id = formatting.id;
            element.kind = .reopened;
            element.offset = formatting.offset;
            formatting.opened = decisions.either(.{ formatting.opened, formatting.reopening });
            construction.push(&element);
        }
    }

    fn formatting_end(
        construction: *Construction,
        tag: *const Tag,
        options: struct { guard: Guard, place: ?*const Place },
    ) Guard {
        const decisions = construction.decisions;
        const guard = options.guard;
        const place = options.place;
        const direct = if (place == null) .never else construction.top_unlisted(tag, guard);
        var residual = decisions.except(.{ .drop = direct, .of = guard });
        var unlisted = direct;
        var position = construction.formatting_count;

        for (0..construction.formatting_count) |_| {
            position = @min(position, construction.formatting_count);

            if (position == 0) break;
            if (!residual.possible()) break;

            position -= 1;

            const formatting = construction.formatting[position];
            const reached = decisions.both(.{ formatting.guard, residual });

            if (!reached.possible()) continue;

            if (formatting.is_marker()) {
                unlisted = decisions.either(.{ unlisted, reached });
            } else if (formatting.name.hash == tag.name.hash) {
                construction.formatting_match(position, tag, place, reached);
            } else continue;

            residual = decisions.except(.{ .drop = reached, .of = residual });
        }

        construction.trim();

        return decisions.either(.{ unlisted, residual });
    }

    fn top_unlisted(construction: *Construction, tag: *const Tag, guard: Guard) Guard {
        const decisions = construction.decisions;
        var held: Guard = .never;
        var tops = construction.walk(guard);

        for (0..element_count_max) |_| {
            const step = tops.next() orelse break;
            const element = &construction.elements[step.index];

            tops.stop(step.guard);

            if (!element.is(tag.name.hash)) continue;

            var listed: Guard = .never;

            for (construction.formatting[0..construction.formatting_count]) |*formatting| {
                if (formatting.id != element.id) continue;

                listed = decisions.either(.{ listed, formatting.guard });
            }

            held = decisions.either(.{
                held,
                decisions.except(.{ .drop = listed, .of = step.guard }),
            });
        }

        return held;
    }

    fn formatting_match(
        construction: *Construction,
        position: u32,
        tag: *const Tag,
        place: ?*const Place,
        guard: Guard,
    ) void {
        assert(position < construction.formatting_count);
        assert(guard.is_node());

        const decisions = construction.decisions;
        const formatting = &construction.formatting[position];
        const id = formatting.id;
        const open = decisions.both(.{ guard, formatting.opened });
        const absent = decisions.except(.{ .drop = open, .of = guard });
        var blocked: Guard = .never;
        var special: Guard = .never;
        var search = construction.walk(open);

        for (0..element_count_max) |_| {
            const step = search.next() orelse break;
            const element = &construction.elements[step.index];
            const blocking = element.flags.special or element.flags.foreign;

            if (element.id == id) {
                const adopted = decisions.both(.{ step.guard, special });
                const plain = decisions.except(.{ .drop = special, .of = step.guard });

                search.stop(step.guard);
                construction.adopt(step.index, adopted);
                construction.remove(
                    &.{ .closer = tag.name.text, .index = step.index, .itself = .matched },
                    plain,
                );
            } else if (element.barriers.contains(.default)) {
                blocked = decisions.either(.{ blocked, step.guard });
                search.stop(step.guard);
            } else if (blocking) {
                special = decisions.either(.{ special, step.guard });
            } else {}
        }

        const stray = decisions.either(.{ absent, blocked });

        if (place) |held| construction.report(.unexpected_close_tag, held, stray);

        const removed = decisions.except(.{ .drop = blocked, .of = guard });

        formatting.guard = decisions.except(.{ .drop = removed, .of = formatting.guard });
    }

    fn adopt(construction: *Construction, index: u32, guard: Guard) void {
        assert(index < construction.element_count);
        assert(guard.is_node());

        if (!guard.possible()) return;

        const decisions = construction.decisions;
        const matched = &construction.elements[index];

        if (matched.kind == .token) {
            construction.report(
                .unclosed_element,
                &.{ .name = matched.name.span, .span = .{ .length = 0, .offset = matched.offset } },
                guard,
            );
        }

        var steps = @as([adoption_reach]Guard, @splat(.never));
        const count = construction.element_count;

        for (0..count - index - 1) |distance| {
            const element = &construction.elements[count - 1 - distance];
            const held = decisions.both(.{ element.guard, guard });

            if (!held.possible()) continue;

            const blocking = element.flags.special or element.flags.foreign;

            if (blocking) {
                for (&steps) |*slot| slot.* = decisions.except(.{ .drop = held, .of = slot.* });

                steps[0] = decisions.either(.{ steps[0], held });

                continue;
            }

            const kept = construction.adopt_step(&steps, element, held);

            construction.pop(
                @intCast(count - 1 - distance),
                decisions.except(.{ .drop = kept, .of = held }),
            );
        }

        construction.pop(index, guard);
    }

    fn adopt_step(
        construction: *Construction,
        steps: *[adoption_reach]Guard,
        element: *const Element,
        guard: Guard,
    ) Guard {
        assert(guard.is_node());

        const decisions = construction.decisions;
        const exceeded = decisions.both(.{ steps[adoption_reach - 1], guard });
        var listed: Guard = .never;
        var reached: Guard = .never;

        for (0..adoption_reach - 1) |distance| {
            const from = adoption_reach - 2 - distance;
            const moved = decisions.both(.{ steps[from], guard });

            steps[from] = decisions.except(.{ .drop = moved, .of = steps[from] });
            steps[from + 1] = decisions.either(.{ steps[from + 1], moved });
            reached = decisions.either(.{ reached, moved });
        }

        if (element.id == 0) return .never;

        for (construction.formatting[0..construction.formatting_count]) |*formatting| {
            if (formatting.id != element.id) continue;

            listed = decisions.either(.{ listed, formatting.guard });
            formatting.guard = decisions.except(.{ .drop = exceeded, .of = formatting.guard });
        }

        return decisions.both(.{ listed, reached });
    }
};

const names = struct {
    const a = named("a");
    const body = named("body");
    const caption = named("caption");
    const col = named("col");
    const colgroup = named("colgroup");
    const form = named("form");
    const frame = named("frame");
    const frameset = named("frameset");
    const head = named("head");
    const hr = named("hr");
    const html = named("html");
    const image = named("image");
    const input = named("input");
    const nobr = named("nobr");
    const optgroup = named("optgroup");
    const option = named("option");
    const rb = named("rb");
    const rp = named("rp");
    const rt = named("rt");
    const rtc = named("rtc");
    const ruby = named("ruby");
    const select = named("select");
    const table = named("table");
    const template = named("template");
    const tr = named("tr");
};

const adoption_reach = 4;
const element_count_max: u32 = 1 << 11;
const formatting_count_max: u32 = 1 << 9;
const namespace_count = @typeInfo(Namespace).@"enum".field_names.len;
const scope_count = @typeInfo(CloseScope).@"enum".field_names.len;

const state_names = .{
    "body_closed",
    "body_seen",
    "close_seen",
    "doctype_seen",
    "head_closed",
    "html_closed",
    "non_table_seen",
    "quirks",
    "root_seen",
};

fn element_of(name: *const Name, namespace: Namespace) Construction.Element {
    assert(name.text.len > 0);

    const foreign = namespace.is_foreign();
    var barriers: Construction.Element.Barriers = .empty;

    for (std.enums.values(CloseScope)) |scope| {
        const blind = scope == .unbounded or scope == .template or scope == .table;
        const rooted = namespace.is_integration() or elements.is_foreign_root(name.text);
        const foreign_barrier = foreign and rooted and !blind;
        const named_barrier = elements.is_scope_barrier(scope, name.text);
        const excluded = foreign and blind;
        const held = if (excluded) false else foreign_barrier or named_barrier;

        barriers.setPresent(scope, held);
    }

    return .{
        .barriers = barriers,
        .flags = .{
            .boundary = foreign or elements.is_table_boundary(name.text),
            .closable = !foreign and elements.is_implied_closable(name.text),
            .foreign = foreign,
            .marker = !foreign and elements.is_formatting_marker(name.text),
            .optional = elements.end_optional(name.text),
            .part = !foreign and is_table_part(name.text),
            .special = elements.is_special(name.text),
        },
        .guard = .never,
        .id = 0,
        .kind = .token,
        .name = name.*,
        .namespace = namespace,
        .offset = 0,
    };
}

fn is_table_part(name: []const u8) bool {
    if (elements.is_row_group(name)) return true;
    if (elements.equals(name, "table")) return true;
    if (elements.equals(name, "colgroup")) return true;
    return elements.equals(name, "tr");
}

fn place_of(tag: *const Tag) Construction.Place {
    assert(tag.end > 0);

    return .{ .name = tag.name.span, .span = .{ .length = 0, .offset = tag.offset } };
}

pub fn named(name: []const u8) u64 {
    assert(name.len > 0);

    var held: u64 = 0xCBF2_9CE4_8422_2325;

    for (name) |byte| {
        held = (held ^ std.ascii.toLower(byte)) *% 0x0000_0100_0000_01B3;
    }

    return held;
}
