const std = @import("std");
const assert = std.debug.assert;
const Blocks = @import("blocks.zig").Blocks;
const Kind = @import("kind.zig").Kind;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Dialect = @import("vocabulary.zig").Vocabulary.Dialect;
const RawTextTag = @import("vocabulary.zig").Vocabulary.RawTextTag;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("token.zig").Token;
const Tokens = @import("tokens.zig").Tokens;
const diagnose = @import("renderings.zig").diagnose;
const elements_module = @import("elements.zig");
const generic = @import("../tree.zig");
const lexer = @import("lex.zig");
const tree_dump = @import("../testing/dump.zig").dump;
const tree_dump_named = @import("../testing/dump.zig").dump_named;
const Structure = generic.Structure;
pub const Tree = generic.TreeType(Kind);
const Node = Tree.Node;
pub const Walk = generic.WalkType(Tree);
const block_depth_max = @import("blocks.zig").block_depth_max;

const AdoptionIndices = struct {
    formatting_index: u32,
    furthest_index: u32,
    open_index: u32,
};

const BranchFrame = struct {
    block: u32,
    floor: u32,
    height: u32,
    popped_first: u32,
};

const BuildOptions = struct {
    dialect: Dialect,
    map: ?*const Blocks = null,
};

const FormatElement = struct {
    name_token: u32,
    open_id: u32,
};

const FormatEntry = union(enum) {
    element: FormatElement,
    marker,
};

const FormatMatch = struct {
    formatting_index: u32,
    open_index: u32,
};

const Frame = struct {
    child_last: ?u32,
    name_token: ?u32,
    node: ?u32,
};

const OpenScope = struct {
    in_frameset: bool,
    in_template: bool,
};

const Opened = struct {
    frame: ?u32,
    id: u32,
    name: OpenedName,
    namespace: elements_module.Namespace,
};

const OpenedName = union(enum) {
    implicit: elements_module.Implicit,
    reopened: u32,
    token: u32,
};

const SelectOpen = enum {
    dropped,
    other,
    placed,
};

const PreparedOpen = struct {
    ignored: bool,
    namespace: elements_module.Namespace,
};

const Shape = struct {
    node: Kind,
    close: Kind,
    error_kind: Diagnostic.Kind,
};

const TableAnchor = struct {
    index: u32,
    kind: elements_module.TableContext,
};

pub const TagFlags = struct {
    font_breakout: bool = false,
    html_encoding: bool = false,
};

const Builder = struct {
    body_seen: bool,
    branch_depth: u32,
    branch_skipped: u32,
    branch_stack: [block_depth_max]BranchFrame,
    close_seen: bool,
    depth: u32,
    dialect: Dialect,
    doctype_seen: bool,
    element_id_next: u32,
    event_next: u32,
    formatting: [formatting_depth_max]FormatEntry,
    formatting_count: u32,
    head_closed: bool,
    html_closed: bool,
    map: ?*const Blocks,
    non_table_seen: bool,
    opened: [element_depth_max]Opened,
    opened_count: u32,
    outcome: Structure,
    popped: [popped_count_max]Opened,
    popped_count: u32,
    position: u32,
    quirks_mode: bool,
    root_seen: bool,
    source: []const u8,
    stack: [frame_depth_max]Frame,
    tokens: []const Token,
    tree: *Tree,

    const OpenEnd = enum {
        angle_close,
        slash_angle_close,
        split,
        unclosed,
    };

    fn run(builder: *Builder) Structure {
        builder.start(.document);

        while (builder.position < builder.tokens.len) {
            const before = builder.position;

            builder.step();

            if (builder.outcome == .too_deep) break;

            if (builder.position <= before) builder.bump();
        }

        builder.finish();

        assert(builder.depth == 0);
        assert(builder.position <= builder.tokens.len);

        return builder.outcome;
    }

    fn step(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.position < builder.tokens.len);

        const kind = builder.current() orelse return;

        switch (kind) {
            .angle_open => builder.parse_open_tag(),
            .angle_open_slash => builder.parse_close_tag(),
            .comment_open, .tag_open, .variable_open => builder.parse_template_construct(kind),
            .doctype_text => builder.parse_declaration(),
            .html_comment_open => builder.parse_html_comment(),
            .text => builder.parse_text(),
            .angle_close,
            .attribute_name,
            .attribute_text,
            .attribute_value,
            .attribute,
            .close_tag,
            .colon,
            .comma,
            .comment_close,
            .comment_text,
            .doctype,
            .document,
            .dot,
            .element,
            .element_name,
            .equals,
            .error_node,
            .error_token,
            .filter,
            .filter_chain,
            .html_comment,
            .html_comment_close,
            .identifier,
            .number,
            .open_tag,
            .pipe,
            .quote,
            .script_text,
            .slash,
            .slash_angle_close,
            .string,
            .style_text,
            .tag_close,
            .tag_name,
            .template_comment,
            .template_tag,
            .template_variable,
            .variable_close,
            .verbatim_text,
            .whitespace,
            => builder.bump(),
        }
    }

    fn parse_text(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .text);

        const text = builder.tokens[builder.position].text(builder.source);

        builder.bump();

        if (builder.in_raw_or_rcdata_html()) return;

        const non_space = !elements_module.is_all_html_space(text);

        if (non_space) builder.note_text_in_root();

        const table_context = builder.table_anchor_current();

        if (table_context.kind == .colgroup) {
            if (non_space) {
                builder.close_opened_at(table_context.index);
            }

            return;
        }

        if (table_context.kind != .none) return;

        if (!builder.namespace_current().is_foreign_content()) {
            builder.reconstruct_formatting();
        }
    }

    fn in_raw_or_rcdata_html(builder: *const Builder) bool {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth <= frame_depth_max);

        if (builder.opened_count == 0) return false;

        const top = &builder.opened[builder.opened_count - 1];
        if (top.namespace != .html) return false;

        const name = builder.opened_name(top);

        return elements_module.is_raw_text_html(name) or elements_module.is_rcdata_html(name);
    }

    fn note_text_in_root(builder: *Builder) void {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth > 0);

        if (builder.has_open_named("template")) return;

        if (builder.opened_count > 0) {
            const top_index = builder.opened_count - 1;
            const top = &builder.opened[top_index];

            if (top.namespace == .html) {
                if (elements_module.equals(builder.opened_name(top), "head")) {
                    builder.close_opened_at(top_index);
                }
            }
        }

        if (builder.opened_count == 0) builder.non_table_seen = true;

        builder.root_seen = true;
        builder.body_seen = true;
        builder.head_closed = true;
    }

    fn parse_open_tag(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .angle_open);

        const name = builder.element_name_at(builder.position +| 1);
        const prepared = builder.prepare_open_tag(name);
        if (builder.outcome == .too_deep) return;

        const nests = !prepared.ignored;
        const pushed_id = if (nests) builder.opened_push(name, prepared.namespace) else null;
        if (builder.outcome == .too_deep) return;

        builder.start_named(.{ .kind = .element, .name_token = name });
        builder.start(.open_tag);
        builder.bump();

        if (builder.current() == .element_name) builder.bump();

        const closed = builder.parse_attributes();

        builder.finish_node();

        if (!builder.open_tag_ends(name, closed, nests, prepared.namespace)) {
            if (pushed_id) |id| {
                builder.formatting_note_opened(
                    .{ .name_token = name.?, .open_id = id },
                    prepared.namespace,
                );
            }

            return;
        }

        if (nests) builder.opened_discard(name);

        builder.finish_node();
    }

    fn prepare_open_tag(builder: *Builder, name: ?u32) PreparedOpen {
        assert(builder.opened_count <= element_depth_max);
        if (name) |held| assert(held < builder.tokens.len);

        const token = name orelse return .{ .ignored = false, .namespace = .html };
        const tag = builder.name_of(token);
        const flags = scan_tag_flags(builder.tokens, builder.source, token);
        var parent_ns = builder.namespace_current();

        if (parent_ns.is_foreign_child_start(tag)) {
            const breaks_out = parent_ns.is_foreign_content() and
                elements_module.is_foreign_breakout(tag, flags.font_breakout);

            if (breaks_out) {
                builder.pop_foreign_to_html();
                parent_ns = builder.namespace_current();
            } else {
                const child_ns = parent_ns.child_for(tag, flags.html_encoding);

                return .{ .ignored = false, .namespace = child_ns };
            }
        }

        if (builder.prepare_dropped_or_rewritten(tag)) {
            return .{ .ignored = true, .namespace = .html };
        }

        if (builder.prepare_table_context(tag)) {
            return .{ .ignored = true, .namespace = .html };
        }

        if (builder.prepare_body_open(token, tag)) {
            return .{ .ignored = true, .namespace = .html };
        }

        const child_ns = parent_ns.child_for(tag, flags.html_encoding);

        return .{ .ignored = false, .namespace = child_ns };
    }

    fn prepare_dropped_or_rewritten(builder: *Builder, tag: []const u8) bool {
        assert(builder.opened_count <= element_depth_max);
        assert(tag.len > 0);

        const in_template = builder.has_open_named("template");
        const in_frameset = builder.has_open_named("frameset") and !in_template;

        if (elements_module.equals(tag, "image")) {
            builder.reconstruct_formatting();
            builder.note_root_opened(tag);

            return true;
        }

        if (elements_module.equals(tag, "html")) {
            const valid = !builder.root_seen and
                !in_template and
                builder.opened_count == 0 and
                !builder.html_closed;

            if (!valid) return true;

            if (!builder.doctype_seen) builder.quirks_mode = true;

            builder.root_seen = true;

            return false;
        }

        if (elements_module.equals(tag, "head")) {
            const valid = !builder.body_seen and
                !builder.head_closed and
                !builder.has_open_named("head") and
                !in_template and
                !in_frameset and
                !builder.html_closed;

            if (!valid) return true;

            builder.root_seen = true;

            return false;
        }

        return builder.is_body_or_frameset_dropped(tag, .{
            .in_frameset = in_frameset,
            .in_template = in_template,
        });
    }

    fn is_body_or_frameset_dropped(
        builder: *const Builder,
        tag: []const u8,
        scope: OpenScope,
    ) bool {
        assert(builder.opened_count <= element_depth_max);
        assert(tag.len > 0);

        if (elements_module.equals(tag, "body")) {
            return builder.body_seen or
                scope.in_template or
                scope.in_frameset or
                builder.html_closed;
        }

        if (elements_module.equals(tag, "frameset")) {
            return (builder.body_seen and !scope.in_frameset) or
                scope.in_template or
                builder.html_closed;
        }

        if (elements_module.equals(tag, "frame")) return !scope.in_frameset;
        if (elements_module.is_table_section_tag(tag)) return !builder.table_part_allowed();
        return false;
    }

    fn table_part_allowed(builder: *const Builder) bool {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth <= frame_depth_max);

        if (builder.opened_count == 0) {
            return !builder.doctype_seen and !builder.non_table_seen;
        }

        var index = builder.opened_count;

        for (0..builder.opened_count) |_| {
            index -= 1;

            const entry = &builder.opened[index];
            if (entry.namespace.is_foreign()) return false;

            const held = builder.opened_name(entry);

            if (elements_module.equals(held, "template")) {
                return index + 1 == builder.opened_count;
            }

            if (elements_module.equals(held, "table")) return true;
            if (elements_module.is_table_section_tag(held)) return true;
        }

        return false;
    }

    fn prepare_table_context(builder: *Builder, tag: []const u8) bool {
        assert(builder.opened_count <= element_depth_max);
        assert(tag.len > 0);

        var context = builder.table_anchor_current();
        if (context.kind == .none) return false;

        if (context.kind == .colgroup) {
            if (elements_module.equals(tag, "col")) return false;
            if (elements_module.equals(tag, "template")) return false;

            builder.close_opened_at(context.index);
            context = builder.table_anchor_current();
            if (context.kind == .none) return false;
        }

        if (elements_module.is_table_passthrough(tag)) return false;
        if (elements_module.equals(tag, "form")) return true;

        if (elements_module.equals(tag, "table")) {
            builder.close_enclosing_table();
        } else if (elements_module.is_table_section_tag(tag)) {
            builder.clear_table_fostered(context, tag);
        } else {}

        return false;
    }

    fn clear_table_fostered(builder: *Builder, context: TableAnchor, tag: []const u8) void {
        assert(context.index < builder.opened_count);
        assert(tag.len > 0);

        const target: u32 = if (elements_module.is_table_cell(tag))
            context.index
        else if (elements_module.equals(tag, "tr"))
            context.index
        else
            builder.opened_in_scope("table", .table) orelse context.index;

        if (target + 1 < builder.opened_count) {
            builder.frames_close(target + 1);
            builder.opened_pop(target + 1);
        }
    }

    fn close_enclosing_table(builder: *Builder) void {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth > 0);

        const target = builder.opened_in_scope("table", .table) orelse return;

        builder.close_opened_at(target);
    }

    fn prepare_body_open(builder: *Builder, token: u32, tag: []const u8) bool {
        assert(token < builder.tokens.len);
        assert(tag.len > 0);

        if (elements_module.equals(tag, "form")) {
            const nested = builder.has_open_named("form") and !builder.has_open_named("template");

            if (nested) return true;
        }

        const selected = builder.prepare_select_open(token, tag);

        if (selected == .dropped) return true;

        if (selected != .placed) {
            builder.prepare_ruby_open(tag);
            builder.prepare_duplicate_formatting(tag);
            builder.close_implied_by(token);
            builder.prepare_table_open(tag);
        }

        if (elements_module.reconstructs_formatting(tag)) builder.reconstruct_formatting();

        builder.note_root_opened(tag);

        return false;
    }

    fn prepare_duplicate_formatting(builder: *Builder, tag: []const u8) void {
        assert(builder.formatting_count <= formatting_depth_max);
        assert(tag.len > 0);

        const repeated = if (elements_module.equals(tag, "a"))
            builder.formatting_find("a") != null
        else if (elements_module.equals(tag, "nobr"))
            builder.opened_in_scope("nobr", .default) != null
        else
            false;

        if (repeated) builder.adopt_formatting(tag);
    }

    fn prepare_select_open(builder: *Builder, token: u32, tag: []const u8) SelectOpen {
        assert(token < builder.tokens.len);
        assert(tag.len > 0);

        const is_select = elements_module.equals(tag, "select");
        const closes = is_select or elements_module.equals(tag, "input");

        if (closes) {
            const target = builder.opened_in_scope("select", .default) orelse return .other;

            builder.close_opened_at(target);

            return if (is_select) .dropped else .other;
        }

        const is_hr = elements_module.equals(tag, "hr");
        const is_option = elements_module.equals(tag, "option");
        const is_optgroup = elements_module.equals(tag, "optgroup");
        const select_child = is_hr or is_option or is_optgroup;

        if (!select_child) return .other;
        if (builder.opened_in_scope("select", .default) == null) return .other;
        if (is_hr) builder.close_implied_by(token);

        builder.pop_implied_end_tags(if (is_option) "optgroup" else null);

        return .placed;
    }

    fn prepare_ruby_open(builder: *Builder, tag: []const u8) void {
        assert(builder.opened_count <= element_depth_max);
        assert(tag.len > 0);

        const is_rb_rtc = elements_module.equals(tag, "rb") or
            elements_module.equals(tag, "rtc");
        const is_rp_rt = elements_module.equals(tag, "rp") or
            elements_module.equals(tag, "rt");
        const ruby_child = is_rb_rtc or is_rp_rt;

        if (!ruby_child) return;
        if (builder.opened_in_scope("ruby", .default) == null) return;

        builder.pop_implied_end_tags(if (is_rp_rt) "rtc" else null);
    }

    fn prepare_table_open(builder: *Builder, tag: []const u8) void {
        assert(builder.opened_count <= element_depth_max);
        assert(tag.len > 0);

        if (builder.opened_count == 0) return;

        const top = builder.opened_name(&builder.opened[builder.opened_count - 1]);
        const in_table = elements_module.equals(top, "table");

        if (elements_module.equals(tag, "col")) {
            if (in_table) builder.opened_push_implicit(.colgroup);

            return;
        }

        const row = elements_module.equals(tag, "tr");
        const cell = elements_module.equals(tag, "td") or
            elements_module.equals(tag, "th");

        const unrelated = !cell and !row;
        if (unrelated) return;

        if (in_table) builder.opened_push_implicit(.tbody);
        if (row) return;

        const in_part = in_table or
            elements_module.equals(top, "tbody") or
            elements_module.equals(top, "thead") or
            elements_module.equals(top, "tfoot");

        if (in_part) builder.opened_push_implicit(.table_row);
    }

    fn note_root_opened(builder: *Builder, tag: []const u8) void {
        assert(tag.len > 0);
        assert(builder.opened_count <= element_depth_max);

        if (builder.has_open_named("template")) return;

        if (builder.opened_count == 0) {
            if (!elements_module.is_table_section_tag(tag)) builder.non_table_seen = true;
        }

        builder.root_seen = true;

        if (elements_module.equals(tag, "html")) return;
        if (elements_module.equals(tag, "head")) return;

        if (elements_module.equals(tag, "frameset")) {
            builder.head_closed = true;

            return;
        }

        const enters_body = elements_module.equals(tag, "body") or
            !elements_module.is_head_element(tag);

        if (enters_body) {
            builder.body_seen = true;
            builder.head_closed = true;
        }
    }

    fn open_tag_ends(
        builder: *const Builder,
        name: ?u32,
        closed: OpenEnd,
        nests: bool,
        namespace: elements_module.Namespace,
    ) bool {
        assert(builder.depth > 0);
        if (name) |held| assert(held < builder.tokens.len);

        if (!nests) return true;
        if (closed == .unclosed) return true;

        const held = name orelse return closed == .slash_angle_close;
        const html_void = !namespace.is_foreign() and
            elements_module.is_void(builder.name_of(held));

        if (html_void) return true;
        if (closed == .angle_close) return false;
        if (closed == .split) return false;
        return namespace.is_foreign();
    }

    fn namespace_current(builder: *const Builder) elements_module.Namespace {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth <= frame_depth_max);

        if (builder.opened_count == 0) return .html;
        return builder.opened[builder.opened_count - 1].namespace;
    }

    fn pop_foreign_to_html(builder: *Builder) void {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.namespace_current().is_foreign_content());

        for (0..element_depth_max) |_| {
            if (builder.opened_count == 0) return;

            const last = builder.opened_count - 1;
            const held = builder.opened[last];
            if (!held.namespace.is_foreign_content()) return;

            const open = builder.is_open(&held);

            builder.opened_pop(last);

            if (open) builder.finish_frame_at(held.frame.?);
        }
    }

    fn table_anchor_current(builder: *const Builder) TableAnchor {
        assert(builder.opened_count <= element_depth_max);
        assert(builder.depth <= frame_depth_max);

        var index = builder.opened_count;

        for (0..builder.opened_count) |_| {
            index -= 1;

            const held = &builder.opened[index];
            if (held.namespace != .html) return .{ .index = 0, .kind = .none };

            const name = builder.opened_name(held);

            if (elements_module.is_table_boundary(name)) return .{ .index = 0, .kind = .none };

            if (elements_module.equals(name, "colgroup")) {
                if (index + 1 == builder.opened_count) {
                    return .{ .index = index, .kind = .colgroup };
                }

                return .{ .index = 0, .kind = .none };
            }

            if (elements_module.equals(name, "tr")) {
                return .{ .index = index, .kind = .row };
            }

            if (elements_module.is_row_group(name)) {
                return .{ .index = index, .kind = .row_group };
            }

            if (elements_module.equals(name, "table")) {
                return .{ .index = index, .kind = .table };
            }
        }

        return .{ .index = 0, .kind = .none };
    }

    fn parse_close_tag(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .angle_open_slash);

        builder.close_seen = true;

        const name = builder.element_name_at(builder.position +| 1);
        const wanted = if (name) |held| builder.name_of(held) else null;

        if (wanted) |held| {
            if (builder.namespace_current().is_foreign()) {
                if (builder.close_foreign_tag(held)) return;
            }

            if (elements_module.is_formatting(held)) {
                if (builder.close_formatting_tag(held)) return;
            }
        }

        const index = builder.opened_matching(name) orelse {
            if (builder.close_omitted_root(wanted)) {
                builder.parse_wrapped_close_tag(.close_tag);

                return;
            }

            builder.parse_wrapped_close_tag(.error_node);

            return;
        };

        const matched = builder.opened[index];

        builder.frames_close(index + 1);
        builder.opened_pop(index);
        builder.note_root_closed(wanted);

        if (!builder.is_open(&matched)) {
            const clean = matched.name == .implicit or matched.name == .reopened;
            const wrapper: Kind = if (clean) .close_tag else .error_node;

            builder.parse_wrapped_close_tag(wrapper);

            return;
        }

        builder.parse_wrapped_close_tag(.close_tag);
        builder.finish_frame_at(matched.frame.?);
    }

    fn finish_frame_at(builder: *Builder, frame_index: u32) void {
        assert(frame_index < builder.depth);
        assert(builder.depth <= frame_depth_max);

        for (frame_index..builder.depth) |_| builder.finish_node();

        assert(builder.depth == frame_index);
    }

    fn close_foreign_tag(builder: *Builder, wanted: []const u8) bool {
        assert(wanted.len > 0);
        assert(builder.namespace_current().is_foreign());

        var index = builder.opened_count;

        for (0..builder.opened_count) |_| {
            index -= 1;

            const held = builder.opened[index];
            if (!held.namespace.is_foreign()) return false;
            if (!elements_module.equals(builder.opened_name(&held), wanted)) continue;

            builder.frames_close(index + 1);
            builder.opened_pop(index);

            if (!builder.is_open(&held)) {
                builder.parse_wrapped_close_tag(.error_node);

                return true;
            }

            builder.parse_wrapped_close_tag(.close_tag);
            builder.finish_frame_at(held.frame.?);

            return true;
        }

        return false;
    }

    fn close_formatting_tag(builder: *Builder, wanted: []const u8) bool {
        assert(wanted.len > 0);
        assert(elements_module.is_formatting(wanted));

        if (builder.opened_count > 0) {
            const top = &builder.opened[builder.opened_count - 1];
            const direct = top.namespace == .html and
                elements_module.equals(builder.opened_name(top), wanted) and
                builder.formatting_index_by_id(top.id) == null;

            if (direct) return false;
        }

        const formatting_index = builder.formatting_find(wanted) orelse return false;
        const open_id = builder.formatting[formatting_index].element.open_id;

        const open_index = builder.opened_index_by_id(open_id) orelse {
            builder.formatting_remove(formatting_index);
            builder.parse_wrapped_close_tag(.error_node);

            return true;
        };

        if (builder.scope_blocked(open_index + 1, .default)) {
            builder.parse_wrapped_close_tag(.error_node);

            return true;
        }

        const match: FormatMatch = .{
            .formatting_index = formatting_index,
            .open_index = open_index,
        };

        builder.close_formatting_matched(match, wanted);

        return true;
    }

    fn close_formatting_matched(
        builder: *Builder,
        match: FormatMatch,
        wanted: []const u8,
    ) void {
        assert(match.formatting_index < builder.formatting_count);
        assert(match.open_index < builder.opened_count);
        assert(wanted.len > 0);

        const matched = builder.opened[match.open_index];
        const furthest = builder.furthest_block_above(match.open_index);

        if (furthest) |furthest_index| {
            const indices: AdoptionIndices = .{
                .formatting_index = match.formatting_index,
                .furthest_index = furthest_index,
                .open_index = match.open_index,
            };

            builder.adopt_with_furthest(indices, &matched);
            builder.parse_wrapped_close_tag(.close_tag);

            return;
        }

        builder.frames_close(match.open_index + 1);
        builder.opened_pop(match.open_index);
        builder.formatting_remove(match.formatting_index);

        if (!builder.is_open(&matched)) {
            const clean = matched.name == .implicit or matched.name == .reopened;
            const wrapper: Kind = if (clean) .close_tag else .error_node;

            builder.parse_wrapped_close_tag(wrapper);

            return;
        }

        builder.parse_wrapped_close_tag(.close_tag);
        builder.finish_frame_at(matched.frame.?);
    }

    fn adopt_formatting(builder: *Builder, wanted: []const u8) void {
        assert(wanted.len > 0);
        assert(elements_module.is_formatting(wanted));

        const formatting_index = builder.formatting_find(wanted) orelse return;
        const open_id = builder.formatting[formatting_index].element.open_id;

        const open_index = builder.opened_index_by_id(open_id) orelse {
            return builder.formatting_remove(formatting_index);
        };

        if (builder.scope_blocked(open_index + 1, .default)) return;

        const matched = builder.opened[open_index];

        if (builder.furthest_block_above(open_index)) |furthest_index| {
            const indices: AdoptionIndices = .{
                .formatting_index = formatting_index,
                .furthest_index = furthest_index,
                .open_index = open_index,
            };

            return builder.adopt_with_furthest(indices, &matched);
        }

        builder.frames_close(open_index + 1);
        builder.opened_pop(open_index);
        builder.formatting_remove(formatting_index);

        if (builder.is_open(&matched)) builder.finish_frame_at(matched.frame.?);
    }

    fn adopt_with_furthest(
        builder: *Builder,
        indices: AdoptionIndices,
        matched: *const Opened,
    ) void {
        assert(indices.formatting_index < builder.formatting_count);
        assert(indices.open_index < indices.furthest_index);
        assert(indices.furthest_index < builder.opened_count);
        assert(matched.id > 0);

        if (builder.is_open(matched)) builder.stack[matched.frame.?].name_token = null;

        builder.formatting_remove(indices.formatting_index);

        if (builder.branch_depth > 0) return;

        var write = indices.open_index;

        for (indices.open_index + 1..indices.furthest_index) |index| {
            const held = builder.opened[index];

            if (builder.formatting_index_by_id(held.id) != null) {
                builder.opened[write] = held;
                write += 1;
            } else if (builder.is_open(&held)) {
                builder.stack[held.frame.?].name_token = null;
            } else {}
        }

        const tail = builder.opened_count - indices.furthest_index;

        std.mem.copyForwards(
            Opened,
            builder.opened[write..][0..tail],
            builder.opened[indices.furthest_index..][0..tail],
        );

        builder.opened_count = write + tail;
    }

    fn furthest_block_above(builder: *const Builder, open_index: u32) ?u32 {
        assert(open_index < builder.opened_count);
        assert(builder.opened_count <= element_depth_max);

        for (open_index + 1..builder.opened_count) |index| {
            const held = &builder.opened[index];
            const block = held.namespace.is_foreign() or
                elements_module.is_special(builder.opened_name(held));

            if (block) {
                const found: u32 = @intCast(index);

                assert(found > open_index);

                return found;
            }
        }

        return null;
    }

    fn formatting_note_opened(
        builder: *Builder,
        element: FormatElement,
        namespace: elements_module.Namespace,
    ) void {
        assert(element.name_token < builder.tokens.len);
        assert(element.open_id > 0);

        if (namespace != .html) return;

        const name = builder.name_of(element.name_token);

        if (elements_module.is_formatting(name)) {
            builder.formatting_push_element(element);

            return;
        }

        if (elements_module.is_formatting_marker(name)) {
            if (builder.formatting_count < formatting_depth_max) {
                builder.formatting[builder.formatting_count] = .marker;
                builder.formatting_count += 1;
            }
        }
    }

    fn formatting_push_element(builder: *Builder, element: FormatElement) void {
        assert(element.name_token < builder.tokens.len);
        assert(element.open_id > 0);
        assert(builder.formatting_count <= formatting_depth_max);

        const name = builder.name_of(element.name_token);
        var count: u32 = 0;
        var earliest: u32 = 0;
        var index = builder.formatting_count;

        for (0..builder.formatting_count) |_| {
            index -= 1;

            const entry = builder.formatting[index];

            switch (entry) {
                .marker => break,
                .element => |held| {
                    if (!elements_module.equals(builder.name_of(held.name_token), name)) {
                        continue;
                    }

                    count += 1;
                    earliest = index;
                },
            }
        }

        if (count >= 3) builder.formatting_remove(earliest);

        if (builder.formatting_count < formatting_depth_max) {
            builder.formatting[builder.formatting_count] = .{ .element = element };
            builder.formatting_count += 1;
        }
    }

    fn formatting_find(builder: *const Builder, target: []const u8) ?u32 {
        assert(target.len > 0);
        assert(builder.formatting_count <= formatting_depth_max);

        var index = builder.formatting_count;

        for (0..builder.formatting_count) |_| {
            index -= 1;

            switch (builder.formatting[index]) {
                .marker => return null,
                .element => |held| {
                    if (elements_module.equals(builder.name_of(held.name_token), target)) {
                        assert(index < builder.formatting_count);

                        return index;
                    }
                },
            }
        }

        return null;
    }

    fn formatting_index_by_id(builder: *const Builder, open_id: u32) ?u32 {
        assert(open_id > 0);
        assert(builder.formatting_count <= formatting_depth_max);

        var index = builder.formatting_count;

        for (0..builder.formatting_count) |_| {
            index -= 1;

            switch (builder.formatting[index]) {
                .marker => continue,
                .element => |held| if (held.open_id == open_id) {
                    assert(index < builder.formatting_count);

                    return index;
                },
            }
        }

        return null;
    }

    fn formatting_remove(builder: *Builder, index: u32) void {
        assert(index < builder.formatting_count);
        assert(builder.formatting_count <= formatting_depth_max);

        const tail = builder.formatting_count - index - 1;

        std.mem.copyForwards(
            FormatEntry,
            builder.formatting[index..][0..tail],
            builder.formatting[index + 1 ..][0..tail],
        );

        builder.formatting_count -= 1;
    }

    fn formatting_clear_to_marker(builder: *Builder) void {
        assert(builder.formatting_count <= formatting_depth_max);

        var index = builder.formatting_count;

        for (0..builder.formatting_count) |_| {
            index -= 1;

            if (builder.formatting[index] == .marker) {
                builder.formatting_count = index;

                return;
            }
        }

        builder.formatting_count = 0;
    }

    fn reconstruct_formatting(builder: *Builder) void {
        assert(builder.formatting_count <= formatting_depth_max);
        assert(builder.opened_count <= element_depth_max);

        if (builder.formatting_count == 0) return;

        var first = builder.formatting_count;

        for (0..builder.formatting_count) |_| {
            const candidate = first - 1;

            switch (builder.formatting[candidate]) {
                .marker => break,
                .element => |held| {
                    if (builder.opened_index_by_id(held.open_id) != null) break;

                    first = candidate;
                },
            }
        }

        for (first..builder.formatting_count) |index| {
            if (builder.opened_count >= element_depth_max) {
                builder.outcome = .too_deep;

                return;
            }

            const entry = &builder.formatting[index].element;
            const id = builder.next_element_id();

            builder.opened[builder.opened_count] = .{
                .frame = null,
                .id = id,
                .name = .{ .reopened = entry.name_token },
                .namespace = .html,
            };
            builder.opened_count += 1;
            entry.open_id = id;
        }
    }

    fn opened_index_by_id(builder: *const Builder, open_id: u32) ?u32 {
        assert(open_id > 0);
        assert(builder.opened_count <= element_depth_max);

        var index = builder.opened_count;

        for (0..builder.opened_count) |_| {
            index -= 1;

            if (builder.opened[index].id == open_id) {
                assert(index < builder.opened_count);

                return index;
            }
        }

        return null;
    }

    fn next_element_id(builder: *Builder) u32 {
        assert(builder.element_id_next < std.math.maxInt(u32));

        builder.element_id_next += 1;

        assert(builder.element_id_next > 0);

        return builder.element_id_next;
    }

    fn close_omitted_root(builder: *Builder, wanted: ?[]const u8) bool {
        assert(builder.depth > 0);
        assert(builder.opened_count <= element_depth_max);
        if (wanted) |held| assert(held.len <= builder.source.len);

        const name = wanted orelse return false;
        if (builder.has_open_named("template")) return false;

        if (elements_module.equals(name, "head")) {
            const blocked = builder.head_closed or builder.body_seen;
            if (blocked) return false;

            builder.head_closed = true;
            builder.non_table_seen = true;
            builder.close_above_html();

            return true;
        }

        if (elements_module.equals(name, "body")) {
            if (builder.html_closed) return false;

            builder.body_seen = true;
            builder.head_closed = true;
            builder.non_table_seen = true;
            builder.close_above_html();

            return true;
        }

        if (elements_module.equals(name, "html")) {
            if (builder.html_closed) return false;

            builder.body_seen = true;
            builder.head_closed = true;
            builder.html_closed = true;
            builder.non_table_seen = true;
            builder.frames_close(0);

            if (builder.opened_count > 0) builder.opened_pop(0);

            return true;
        }

        return false;
    }

    fn close_above_html(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.opened_count <= element_depth_max);

        const first: u32 = if (builder.opened_in_scope("html", .unbounded)) |index|
            index + 1
        else
            0;

        builder.frames_close(first);

        if (first < builder.opened_count) builder.opened_pop(first);
    }

    fn note_root_closed(builder: *Builder, wanted: ?[]const u8) void {
        assert(builder.opened_count <= element_depth_max);
        if (wanted) |held| assert(held.len <= builder.source.len);

        const name = wanted orelse return;
        if (builder.has_open_named("template")) return;

        if (elements_module.equals(name, "head")) {
            builder.head_closed = true;
        } else if (elements_module.equals(name, "body")) {
            builder.body_seen = true;
            builder.head_closed = true;
        } else if (elements_module.equals(name, "html")) {
            builder.body_seen = true;
            builder.head_closed = true;
            builder.html_closed = true;
        } else {}
    }

    fn opened_matching(builder: *const Builder, name: ?u32) ?u32 {
        if (name) |held| assert(held < builder.tokens.len);
        assert(builder.opened_count <= element_depth_max);

        const name_token = name orelse return null;
        const wanted = builder.name_of(name_token);

        return builder.opened_in_scope(wanted, elements_module.end_tag_scope(wanted));
    }

    fn opened_in_scope(
        builder: *const Builder,
        target: []const u8,
        scope: elements_module.CloseScope,
    ) ?u32 {
        assert(target.len > 0);
        assert(builder.opened_count <= element_depth_max);

        var index = builder.opened_count;

        for (0..@min(builder.opened_count, unwind_depth_max)) |_| {
            index -= 1;

            assert(index < builder.opened_count);

            const entry = &builder.opened[index];
            const held = builder.opened_name(entry);

            if (entry.namespace == .html) {
                if (elements_module.equals(held, target)) return index;
            }

            if (entry.namespace.is_foreign()) {
                if (scope == .unbounded) continue;
                if (scope == .table) continue;
                if (scope == .template) continue;

                const foreign_barrier = entry.namespace.is_integration() or
                    elements_module.is_foreign_root(held);

                if (foreign_barrier) return null;
            }

            if (elements_module.is_scope_barrier(scope, held)) return null;
        }

        return null;
    }

    fn has_open_named(builder: *const Builder, target: []const u8) bool {
        assert(target.len > 0);
        assert(builder.opened_count <= element_depth_max);

        var index = builder.opened_count;

        for (0..builder.opened_count) |_| {
            index -= 1;

            const entry = &builder.opened[index];
            if (entry.namespace != .html) continue;

            if (elements_module.equals(builder.opened_name(entry), target)) {
                return true;
            }
        }

        return false;
    }

    fn opened_name(builder: *const Builder, held: *const Opened) []const u8 {
        assert(builder.tokens.len <= std.math.maxInt(u32));
        if (held.frame) |frame| assert(frame < frame_depth_max);

        return switch (held.name) {
            .implicit => |implicit| implicit.name(),
            .reopened => |token| builder.name_of(token),
            .token => |token| builder.name_of(token),
        };
    }

    fn opened_push(
        builder: *Builder,
        name: ?u32,
        namespace: elements_module.Namespace,
    ) ?u32 {
        assert(builder.depth <= frame_depth_max);
        assert(builder.opened_count <= element_depth_max);
        if (name) |held| assert(held < builder.tokens.len);

        const name_token = name orelse return null;
        const html_void = !namespace.is_foreign() and
            elements_module.is_void(builder.name_of(name_token));

        if (html_void) return null;

        if (builder.opened_count >= element_depth_max) {
            builder.outcome = .too_deep;

            return null;
        }

        const id = builder.next_element_id();

        builder.opened[builder.opened_count] = .{
            .frame = builder.depth,
            .id = id,
            .name = .{ .token = name_token },
            .namespace = namespace,
        };

        builder.opened_count += 1;

        return id;
    }

    fn opened_push_implicit(builder: *Builder, implicit: elements_module.Implicit) void {
        assert(builder.opened_count <= element_depth_max);
        assert(implicit.name().len > 0);

        if (builder.opened_count >= element_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.opened[builder.opened_count] = .{
            .frame = null,
            .id = builder.next_element_id(),
            .name = .{ .implicit = implicit },
            .namespace = .html,
        };

        builder.opened_count += 1;
    }

    fn opened_discard(builder: *Builder, name: ?u32) void {
        if (name) |held| assert(held < builder.tokens.len);
        assert(builder.opened_count <= element_depth_max);

        if (builder.opened_count == 0) return;

        const last = builder.opened_count - 1;

        const matches = switch (builder.opened[last].name) {
            .implicit, .reopened => false,
            .token => |held| held == name,
        };

        if (matches) builder.opened_pop(last);
    }

    fn opened_pop(builder: *Builder, index: u32) void {
        assert(index < builder.opened_count);
        assert(builder.popped_count <= popped_count_max);

        var clear_cursor = builder.opened_count;

        for (index..builder.opened_count) |_| {
            clear_cursor -= 1;

            const held = &builder.opened[clear_cursor];
            const marker = held.namespace == .html and
                elements_module.is_formatting_marker(builder.opened_name(held));

            if (marker) builder.formatting_clear_to_marker();
        }

        if (builder.branch_depth > 0) {
            const branch = &builder.branch_stack[builder.branch_depth - 1];

            assert(branch.floor <= builder.opened_count);

            for (index..@max(index, branch.floor)) |_| {
                branch.floor -= 1;
                builder.popped[builder.popped_count] = builder.opened[branch.floor];
                builder.popped_count += 1;
            }
        }

        builder.opened_count = index;
    }

    fn is_open(builder: *const Builder, held: *const Opened) bool {
        if (held.frame) |frame| assert(frame < frame_depth_max);
        if (held.name == .token) assert(held.name.token < builder.tokens.len);

        const frame = held.frame orelse return false;

        const name_token = switch (held.name) {
            .implicit, .reopened => return false,
            .token => |token| token,
        };

        if (frame >= builder.depth) return false;
        return builder.stack[frame].name_token == name_token;
    }

    fn frames_close(builder: *Builder, first: u32) void {
        assert(builder.depth > 0);
        assert(first <= builder.opened_count);

        for (builder.opened[first..builder.opened_count]) |*held| {
            if (!builder.is_open(held)) continue;

            for (held.frame.?..builder.depth) |_| builder.finish_node();

            return;
        }
    }

    fn branch_events(builder: *Builder, offset: u32) void {
        assert(offset <= builder.source.len);

        const map = builder.map orelse return;
        const events = map.branch_slice();

        assert(builder.event_next <= events.len);

        for (events[builder.event_next..]) |event| {
            if (event.offset > offset) break;

            builder.event_next += 1;

            switch (event.kind) {
                .close => builder.branch_close(event.block),
                .divide => builder.branch_divide(event.block),
                .open => builder.branch_open(event.block),
            }
        }

        assert(builder.event_next <= events.len);
    }

    fn branch_open(builder: *Builder, block: u32) void {
        assert(builder.branch_depth <= block_depth_max);
        assert(block < builder.map.?.block_slice().len);

        const full = builder.popped_count + builder.opened_count > popped_count_max;
        const deep = builder.branch_depth == block_depth_max;
        const skipped = builder.branch_skipped > 0 or full or deep;

        if (skipped) {
            builder.branch_skipped += 1;

            return;
        }

        builder.branch_stack[builder.branch_depth] = .{
            .block = block,
            .floor = builder.opened_count,
            .height = builder.opened_count,
            .popped_first = builder.popped_count,
        };

        builder.branch_depth += 1;
    }

    fn branch_divide(builder: *Builder, block: u32) void {
        assert(builder.branch_depth > 0);

        if (builder.branch_skipped > 0) return;

        const branch = &builder.branch_stack[builder.branch_depth - 1];

        assert(branch.block == block);
        assert(branch.floor <= builder.opened_count);

        if (builder.is_torn(branch.floor)) return;

        builder.frames_close(branch.floor);
        builder.opened_count = branch.floor;

        for (branch.floor..branch.height) |_| {
            builder.popped_count -= 1;
            builder.opened[builder.opened_count] = builder.popped[builder.popped_count];
            builder.opened_count += 1;
        }

        branch.floor = branch.height;

        assert(builder.opened_count == branch.height);
        assert(builder.popped_count == branch.popped_first);
    }

    fn branch_close(builder: *Builder, block: u32) void {
        assert(builder.branch_depth > 0);

        if (builder.branch_skipped > 0) {
            builder.branch_skipped -= 1;

            return;
        }

        const branch = builder.branch_stack[builder.branch_depth - 1];

        assert(branch.block == block);

        builder.branch_depth -= 1;

        var kept: u32 = 0;

        if (builder.branch_depth > 0) {
            const outer = &builder.branch_stack[builder.branch_depth - 1];

            kept = outer.floor -| branch.floor;
            outer.floor -= kept;
        }

        assert(branch.popped_first + kept <= builder.popped_count);

        const moved = builder.popped[builder.popped_count - kept ..][0..kept];

        std.mem.copyForwards(Opened, builder.popped[branch.popped_first..][0..kept], moved);

        builder.popped_count = branch.popped_first + kept;
    }

    fn is_torn(builder: *const Builder, first: u32) bool {
        assert(builder.depth <= frame_depth_max);
        assert(first <= builder.opened_count);

        for (builder.opened[first..builder.opened_count]) |*held| {
            if (!builder.is_open(held)) continue;

            for (builder.stack[held.frame.?..builder.depth]) |frame| {
                if (frame.name_token == null) return true;
            }

            return false;
        }

        return false;
    }

    fn parse_attributes(builder: *Builder) OpenEnd {
        assert(builder.depth > 0);
        assert(builder.position <= builder.tokens.len);

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            switch (kind) {
                .angle_close => {
                    builder.bump();

                    return .angle_close;
                },
                .slash_angle_close => {
                    builder.bump();

                    return .slash_angle_close;
                },
                .attribute_name => builder.parse_attribute(),
                .error_token => builder.bump(),
                .tag_open => {
                    if (builder.splits_tag(.angle_open)) return .split;

                    builder.parse_template_construct(kind);
                },
                .comment_open, .variable_open => builder.parse_template_construct(kind),
                else => builder.bump(),
            }
        }

        assert(builder.position == builder.tokens.len);

        return .unclosed;
    }

    fn is_divider_at(builder: *const Builder, offset: u32, block: ?u32) bool {
        assert(offset <= builder.source.len);
        assert(builder.branch_depth <= block_depth_max);

        const target = block orelse return false;
        const map = builder.map orelse return false;
        const events = map.branch_slice();

        for (events[builder.event_next..]) |event| {
            if (event.offset > offset) return false;
            if (event.block != target) continue;
            if (event.kind == .divide) return true;
        }

        return false;
    }

    fn is_close_at(builder: *const Builder, offset: u32, block: ?u32) bool {
        assert(offset <= builder.source.len);
        assert(builder.branch_depth <= block_depth_max);

        const target = block orelse return false;
        const map = builder.map orelse return false;
        const events = map.branch_slice();

        for (events[builder.event_next..]) |event| {
            if (event.offset > offset) return false;
            if (event.block != target) continue;
            if (event.kind == .close) return true;
        }

        return false;
    }

    fn is_open_at(builder: *const Builder, offset: u32) bool {
        assert(offset <= builder.source.len);

        const map = builder.map orelse return false;
        const events = map.branch_slice();

        for (events[builder.event_next..]) |event| {
            if (event.offset > offset) return false;
            if (event.offset != offset) continue;
            if (event.kind == .open) return true;
        }

        return false;
    }

    fn skip_tag_and_space(builder: *const Builder, first: u32) u32 {
        assert(first < builder.tokens.len);
        assert(builder.tokens[first].kind == .tag_open);

        var scan = first + 1;

        while (scan < builder.tokens.len) : (scan += 1) {
            if (builder.tokens[scan].kind == .tag_close) {
                scan += 1;

                break;
            }
        }

        while (scan < builder.tokens.len) : (scan += 1) {
            const token = builder.tokens[scan];

            if (token.kind == .whitespace) continue;

            if (token.kind == .text) {
                if (is_all_space(token.text(builder.source))) continue;
            }

            break;
        }

        assert(scan > first);
        assert(scan <= builder.tokens.len);

        return scan;
    }

    fn splits_tag(builder: *const Builder, opener: Kind) bool {
        assert(builder.current() == .tag_open);
        assert(builder.position < builder.tokens.len);

        if (builder.dialect != .django) return false;

        const block = if (builder.branch_depth > 0)
            builder.branch_stack[builder.branch_depth - 1].block
        else
            null;
        const offset = builder.offset_current();

        if (builder.is_divider_at(offset, block)) {
            const scan = builder.skip_tag_and_space(builder.position);

            return scan < builder.tokens.len and builder.tokens[scan].kind == opener;
        }

        if (builder.is_close_at(offset, block)) {
            const after_close = builder.skip_tag_and_space(builder.position);
            if (after_close >= builder.tokens.len) return false;
            if (builder.tokens[after_close].kind != .tag_open) return false;
            if (!builder.is_open_at(builder.tokens[after_close].offset)) return false;

            const after_open = builder.skip_tag_and_space(after_close);

            return after_open < builder.tokens.len and builder.tokens[after_open].kind == opener;
        }

        return false;
    }

    fn parse_attribute(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .attribute_name);

        builder.start(.attribute);
        builder.bump();

        if (builder.peek_significant() != .equals) {
            builder.finish_node();

            return;
        }

        builder.bump_trivia();
        builder.bump();
        builder.bump_trivia();

        if (builder.current()) |kind| {
            switch (kind) {
                .quote => builder.parse_quoted_value(),
                .attribute_text => builder.parse_unquoted_value(),
                .comment_open, .tag_open, .variable_open => {
                    if (builder.dialect == .django) builder.parse_unquoted_value();
                },
                else => {},
            }
        }

        builder.finish_node();
    }

    fn parse_unquoted_value(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() != null);

        if (builder.dialect == .html) return builder.parse_wrapped(.attribute_value);

        builder.start(.attribute_value);

        var allow_quote = false;

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (is_construct_open(kind)) {
                allow_quote = kind == .tag_open or kind == .comment_open;

                builder.parse_template_construct(kind);

                continue;
            }

            if (kind == .quote) {
                if (!allow_quote) break;

                builder.parse_quoted_value();
                allow_quote = false;

                continue;
            }

            if (is_value_text(kind)) {
                builder.bump();
                allow_quote = false;

                continue;
            }

            break;
        }

        builder.finish_node();
    }

    fn parse_quoted_value(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .quote);

        builder.start(.attribute_value);
        builder.bump();

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (is_construct_open(kind)) {
                builder.parse_template_construct(kind);

                continue;
            }

            const ends = kind != .quote and !is_value_text(kind);
            if (ends) break;

            builder.bump();

            if (kind == .quote) break;
        }

        builder.finish_node();
    }

    fn parse_template_construct(builder: *Builder, open: Kind) void {
        assert(builder.current() == open);
        assert(is_construct_open(open));

        const shape = construct_shape(open);
        const offset = builder.offset_current();

        builder.branch_events(offset);
        builder.start(shape.node);
        builder.bump();

        var terminated = false;

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (kind == shape.close) {
                builder.bump();
                terminated = true;

                break;
            }

            if (kind == .pipe) {
                builder.parse_filter_chain();

                continue;
            }

            builder.bump();
        }

        if (!terminated) builder.record(shape.error_kind, offset);

        builder.finish_node();
    }

    fn parse_declaration(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .doctype_text);

        const start_token = builder.position;
        const start_offset = builder.offset_current();
        const in_raw = builder.in_raw_or_rcdata_html();

        builder.start(.doctype);

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (is_construct_open(kind)) {
                builder.parse_template_construct(kind);
            } else if (kind == .doctype_text) {
                const held = builder.tokens[builder.position].text(builder.source);

                builder.bump();

                if (std.mem.endsWith(u8, held, ">")) break;
            } else {
                break;
            }
        }

        const end_offset = builder.tokens[builder.position - 1].end();

        builder.finish_node();

        if (!in_raw) {
            const text = builder.source[start_offset..end_offset];

            if (elements_module.is_doctype_token(text)) {
                const stray = builder.doctype_seen or
                    builder.root_seen or
                    builder.body_seen or
                    builder.head_closed or
                    builder.html_closed or
                    builder.close_seen or
                    builder.opened_count > 0;

                if (stray) {
                    if (!builder.doctype_seen) builder.quirks_mode = true;
                } else {
                    builder.quirks_mode = elements_module.is_quirks_doctype(text);
                }

                builder.doctype_seen = true;
            }
        }

        assert(builder.position > start_token);
    }

    fn parse_html_comment(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.current() == .html_comment_open);

        builder.start(.html_comment);
        builder.bump();

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (is_construct_open(kind)) {
                builder.parse_template_construct(kind);
            } else if (kind == .html_comment_close) {
                builder.bump();

                break;
            } else {
                builder.bump();
            }
        }

        builder.finish_node();
    }

    fn parse_wrapped(builder: *Builder, node: Kind) void {
        assert(node.is_node());
        assert(builder.current() != null);

        builder.start(node);
        builder.bump();
        builder.finish_node();
    }

    fn parse_wrapped_close_tag(builder: *Builder, wrapper: Kind) void {
        assert(builder.current() == .angle_open_slash);
        assert(wrapper == .close_tag or wrapper == .error_node);

        builder.start(wrapper);
        builder.bump();

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;

            if (is_construct_open(kind)) {
                if (kind == .tag_open) {
                    if (builder.splits_tag(.angle_open_slash)) break;
                }

                builder.parse_template_construct(kind);

                continue;
            }

            builder.bump();

            if (kind == .angle_close) break;
            if (kind == .slash_angle_close) break;
        }

        builder.finish_node();
    }

    fn parse_filter_chain(builder: *Builder) void {
        assert(builder.current() == .pipe);
        assert(builder.depth > 0);

        builder.start(.filter_chain);

        for (builder.position..builder.tokens.len) |_| {
            builder.parse_filter();

            if (builder.peek_significant() != .pipe) break;

            builder.bump_trivia();
        }

        builder.finish_node();
    }

    fn parse_filter(builder: *Builder) void {
        assert(builder.current() == .pipe);
        assert(builder.depth > 0);

        builder.start(.filter);
        builder.bump();

        if (builder.peek_significant()) |kind| {
            const named = kind == .identifier or kind == .number;

            if (named) {
                builder.bump_trivia();
                builder.bump();

                if (builder.current() == .colon) {
                    builder.bump();
                    builder.parse_filter_argument();
                }
            }
        }

        builder.finish_node();
    }

    fn parse_filter_argument(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.position <= builder.tokens.len);

        const kind = builder.current() orelse return;

        if (kind == .string) return builder.bump();
        if (builder.translated_at(builder.position)) return builder.bump_count(3);

        for (builder.position..builder.tokens.len) |_| {
            const held = builder.current() orelse break;
            const variable = held == .identifier or held == .number or held == .dot;

            if (!variable) break;

            builder.bump();
        }
    }

    fn translated_at(builder: *const Builder, position: u32) bool {
        assert(position <= builder.tokens.len);
        assert(builder.tokens.len <= std.math.maxInt(u32));

        if (position + 3 > builder.tokens.len) return false;

        const open = builder.tokens[position];
        const string = builder.tokens[position + 1];
        const close = builder.tokens[position + 2];

        if (open.kind != .identifier) return false;
        if (string.kind != .string) return false;
        if (close.kind != .identifier) return false;
        if (!std.mem.eql(u8, open.text(builder.source), "_(")) return false;
        return std.mem.startsWith(u8, close.text(builder.source), ")");
    }

    fn bump_count(builder: *Builder, count: u32) void {
        assert(count > 0);
        assert(builder.position + count <= builder.tokens.len);

        for (0..count) |_| builder.bump();
    }

    fn implied_match(builder: *const Builder, opening: []const u8) ?u32 {
        assert(opening.len > 0);
        assert(builder.opened_count <= element_depth_max);

        var index = builder.opened_count;

        for (0..@min(builder.opened_count, unwind_depth_max)) |_| {
            index -= 1;

            const entry = &builder.opened[index];

            if (entry.namespace == .html) {
                const held_name = builder.opened_name(entry);

                if (elements_module.close_scope(&.{
                    .open = held_name,
                    .opening = opening,
                    .quirks_mode = builder.quirks_mode,
                })) |scope| {
                    if (!builder.scope_blocked(index + 1, scope)) {
                        assert(index < builder.opened_count);

                        return index;
                    }
                }

                if (elements_module.is_scope_barrier(.template, held_name)) return null;
            }
        }

        return null;
    }

    fn scope_blocked(builder: *const Builder, above: u32, scope: elements_module.CloseScope) bool {
        assert(above <= builder.opened_count);
        assert(builder.opened_count <= element_depth_max);

        for (builder.opened[above..builder.opened_count]) |*held| {
            const name = builder.opened_name(held);

            if (held.namespace.is_foreign()) {
                const ignores_foreign = scope == .unbounded or
                    scope == .template or
                    scope == .table;

                if (!ignores_foreign) {
                    const foreign_barrier = held.namespace.is_integration() or
                        elements_module.is_foreign_root(name);

                    if (foreign_barrier) return true;
                }
            }

            if (elements_module.is_scope_barrier(scope, name)) return true;
        }

        return false;
    }

    fn close_implied_by(builder: *Builder, opening: ?u32) void {
        assert(builder.opened_count <= element_depth_max);
        if (opening) |held| assert(held < builder.tokens.len);

        const opening_token = opening orelse return;
        const name = builder.name_of(opening_token);

        for (0..element_depth_max) |_| {
            const target = builder.implied_match(name) orelse return;

            builder.close_opened_at(target);
        }
    }

    fn close_opened_at(builder: *Builder, target: u32) void {
        assert(target < builder.opened_count);
        assert(builder.depth > 0);

        const held = builder.opened[target];

        builder.frames_close(target + 1);

        const open = builder.is_open(&held);

        builder.opened_pop(target);

        if (open) builder.finish_frame_at(held.frame.?);
    }

    fn pop_implied_end_tags(builder: *Builder, excluded: ?[]const u8) void {
        assert(builder.opened_count <= element_depth_max);
        if (excluded) |held| assert(held.len > 0);

        for (0..element_depth_max) |_| {
            if (builder.opened_count == 0) return;

            const index = builder.opened_count - 1;
            const held = builder.opened[index];
            const held_name = builder.opened_name(&held);

            if (!elements_module.is_implied_end(held_name, excluded)) return;

            const open = builder.is_open(&held);

            builder.opened_pop(index);

            if (open) builder.finish_frame_at(held.frame.?);
        }
    }

    fn finish(builder: *Builder) void {
        assert(builder.depth <= frame_depth_max);

        while (builder.depth > 0) builder.finish_node();

        assert(builder.depth == 0);
    }

    fn finish_node(builder: *Builder) void {
        assert(builder.depth <= frame_depth_max);
        assert(builder.position <= builder.tokens.len);

        if (builder.depth == 0) return;

        builder.depth -= 1;

        const frame = builder.stack[builder.depth];
        const node = frame.node orelse return;

        builder.tree.set_token_end(.{ .node = node, .token_end = builder.position });
    }

    fn start(builder: *Builder, kind: Kind) void {
        assert(builder.depth <= frame_depth_max);

        builder.start_named(.{ .kind = kind, .name_token = null });
    }

    fn start_named(
        builder: *Builder,
        started: struct { kind: Kind, name_token: ?u32 },
    ) void {
        assert(builder.depth <= frame_depth_max);
        assert(started.kind.is_node());
        if (started.name_token) |held| assert(held < builder.tokens.len);

        const kind = started.kind;
        const name_token = started.name_token;

        if (builder.depth >= frame_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        const parent = if (builder.depth == 0) null else builder.stack[builder.depth - 1].node;
        const index = builder.tree.count();
        const pushed = builder.tree.push(kind, parent, builder.position);

        pushed catch |err| switch (err) {
            error.Truncated => {
                builder.outcome = .{ .truncated = .nodes };

                builder.frame_push(&.{
                    .child_last = null,
                    .name_token = name_token,
                    .node = null,
                });

                return;
            },
        };

        if (builder.depth > 0) builder.link(index);

        builder.frame_push(&.{
            .child_last = null,
            .name_token = name_token,
            .node = index,
        });
    }

    fn frame_push(builder: *Builder, frame: *const Frame) void {
        assert(builder.depth < frame_depth_max);

        builder.stack[builder.depth] = frame.*;
        builder.depth += 1;

        assert(builder.depth <= frame_depth_max);
    }

    fn link(builder: *Builder, index: u32) void {
        assert(builder.depth > 0);
        assert(index < builder.tree.count());

        const parent = &builder.stack[builder.depth - 1];

        if (parent.child_last) |last| {
            builder.tree.set_sibling_next(.{ .node = last, .sibling = index });
        } else if (parent.node) |node| {
            builder.tree.set_child_first(.{ .child = index, .node = node });
        } else {}

        parent.child_last = index;
    }

    fn record(builder: *Builder, kind: Diagnostic.Kind, offset: u32) void {
        assert(offset <= builder.source.len);
        assert(builder.depth > 0);

        const recorded = builder.tree.push_diagnostic(.{
            .kind = kind,
            .name = .empty,
            .span = .{ .length = 0, .offset = offset },
        });

        recorded catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    fn bump(builder: *Builder) void {
        if (builder.position >= builder.tokens.len) return;

        builder.position += 1;

        assert(builder.position <= builder.tokens.len);
    }

    fn bump_trivia(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.position <= builder.tokens.len);

        for (builder.position..builder.tokens.len) |_| {
            const kind = builder.current() orelse break;
            if (!kind.is_trivia()) break;

            builder.bump();
        }
    }

    fn current(builder: *const Builder) ?Kind {
        assert(builder.tokens.len <= std.math.maxInt(u32));
        assert(builder.position <= builder.tokens.len);

        if (builder.position >= builder.tokens.len) return null;
        return builder.tokens[builder.position].kind;
    }

    fn offset_current(builder: *const Builder) u32 {
        assert(builder.source.len <= std.math.maxInt(u32));
        assert(builder.position <= builder.tokens.len);

        if (builder.position >= builder.tokens.len) return 0;
        return builder.tokens[builder.position].offset;
    }

    fn peek_significant(builder: *const Builder) ?Kind {
        assert(builder.depth > 0);
        assert(builder.position <= builder.tokens.len);

        if (builder.position >= builder.tokens.len) return null;

        for (builder.tokens[builder.position..]) |held| {
            if (!held.kind.is_trivia()) return held.kind;
        }

        return null;
    }

    fn element_name_at(builder: *const Builder, position: u32) ?u32 {
        assert(builder.tokens.len <= std.math.maxInt(u32));
        assert(position > 0);

        if (position >= builder.tokens.len) return null;
        if (builder.tokens[position].kind != .element_name) return null;
        return position;
    }

    fn name_of(builder: *const Builder, index: u32) []const u8 {
        assert(builder.tokens.len <= std.math.maxInt(u32));
        assert(index <= builder.tokens.len);

        if (index >= builder.tokens.len) return "";

        const found = builder.tokens[index];

        assert(found.end() <= builder.source.len);

        return builder.source[found.offset..found.end()];
    }
};

const Built = struct {
    tokens: Tokens,
    tree: Tree,

    fn init(built: *Built, gpa: std.mem.Allocator, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        built.tokens = try .init(gpa, 1 << 10);
        errdefer built.tokens.deinit(gpa);

        built.tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 10,
        });

        errdefer built.tree.deinit(gpa);

        lexer.lex(source, &built.tokens) catch |err| switch (err) {
            error.Truncated => return error.TestUnexpectedResult,
        };

        _ = build(source, built.tokens.slice(), &built.tree);

        try diagnose(gpa, source, built.tokens.slice(), &built.tree);
    }

    fn deinit(built: *Built, gpa: std.mem.Allocator) void {
        built.tree.deinit(gpa);
        built.tokens.deinit(gpa);
    }
};

const frame_depth_max: u32 = 1_024;
pub const element_depth_max: u32 = 256;
pub const formatting_depth_max: u32 = 64;
pub const unwind_depth_max: u32 = 64;
const popped_count_max: u32 = 1 << 10;

comptime {
    assert(frame_depth_max <= generic.frame_depth_max);
    assert(frame_depth_max > element_depth_max + block_depth_max);
}

pub fn scan_tag_flags(tokens: []const Token, source: []const u8, name_token: u32) TagFlags {
    assert(name_token < tokens.len);
    assert(tokens[name_token].kind == .element_name);
    assert(source.len <= std.math.maxInt(u32));

    const tag = tokens[name_token].text(source);
    const is_font = elements_module.equals(tag, "font");
    const is_annotation = elements_module.equals(tag, "annotation-xml");
    const relevant = is_font or is_annotation;

    if (!relevant) return .{};

    var flags: TagFlags = .{};
    var attribute_encoding = false;

    for (tokens[name_token + 1 ..]) |held| {
        switch (held.kind) {
            .angle_close, .angle_open, .angle_open_slash, .slash_angle_close => break,
            .attribute_name => {
                const attribute = held.text(source);

                if (is_font) {
                    if (elements_module.is_font_breakout_attribute(attribute)) {
                        flags.font_breakout = true;
                    }
                }

                attribute_encoding = is_annotation and elements_module.equals(
                    attribute,
                    "encoding",
                );
            },
            .attribute_text => {
                if (attribute_encoding) {
                    if (elements_module.is_html_encoding_value(held.text(source))) {
                        flags.html_encoding = true;
                    }

                    attribute_encoding = false;
                }
            },
            else => {},
        }
    }

    return flags;
}

pub fn build(source: []const u8, tokens: []const Token, tree: *Tree) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    return build_dialect(source, tokens, tree, .html);
}

pub fn build_dialect(
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
    dialect: Dialect,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    return build_with(source, tokens, tree, .{ .dialect = dialect });
}

pub fn build_paired(
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
    dialect: Dialect,
    map: ?*const Blocks,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(map == null or map.?.tag_slice().len <= tokens.len);

    return build_with(source, tokens, tree, .{ .dialect = dialect, .map = map });
}

fn build_with(
    source: []const u8,
    tokens: []const Token,
    tree: *Tree,
    options: BuildOptions,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(options.map == null or options.map.?.tag_slice().len <= tokens.len);

    tree.clear();

    var builder: Builder = .{
        .body_seen = false,
        .branch_depth = 0,
        .branch_skipped = 0,
        .branch_stack = undefined,
        .close_seen = false,
        .depth = 0,
        .dialect = options.dialect,
        .doctype_seen = false,
        .element_id_next = 0,
        .event_next = 0,
        .formatting = undefined,
        .formatting_count = 0,
        .head_closed = false,
        .html_closed = false,
        .map = options.map,
        .non_table_seen = false,
        .opened = undefined,
        .opened_count = 0,
        .outcome = .complete,
        .popped = undefined,
        .popped_count = 0,
        .position = 0,
        .quirks_mode = false,
        .root_seen = false,
        .source = source,
        .stack = undefined,
        .tokens = tokens,
        .tree = tree,
    };

    const outcome = builder.run();

    assert(tree.count() > 0);
    assert(builder.depth == 0);

    return outcome;
}

pub fn dump(
    out: *std.Io.Writer,
    tree: *const Tree,
    tokens: []const Token,
    source: []const u8,
) error{WriteFailed}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    try tree_dump(Kind, Token, out, tree, tokens, source, token_name);

    const errors = tree.diagnostic_slice();
    if (errors.len == 0) return;

    try out.writeAll("\nerrors:\n");

    for (errors) |held| {
        try out.print("  {s}@{d}\n", .{ held.kind.title(), held.span.offset });
    }
}

pub fn dump_named(
    out: *std.Io.Writer,
    tree: *const Tree,
    tokens: []const Token,
    source: []const u8,
    comptime name_of: fn (Kind) []const u8,
) error{WriteFailed}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const Names = struct {
        pub fn node(kind: Kind) []const u8 {
            assert(kind.is_node());

            return name_of(kind);
        }

        pub fn token(held: Token) []const u8 {
            assert(held.kind.is_token());

            return name_of(held.kind);
        }
    };

    try tree_dump_named(Kind, Token, out, tree, tokens, source, Names);
}

pub fn walk(tree: *const Tree) Walk {
    assert(tree.diagnostic_slice().len <= tree.diagnostics.capacity());
    assert(tree.count() <= tree.nodes.capacity());

    return generic.walk(Tree, tree);
}

pub fn walk_from(tree: *const Tree, node: u32) Walk {
    assert(tree.count() <= tree.nodes.capacity());
    assert(node < tree.count());

    return generic.walk_from(Tree, tree, node);
}

fn token_name(held: Token) []const u8 {
    assert(held.length > 0);
    assert(held.kind.is_token());

    return held.kind.name();
}

fn construct_shape(open: Kind) Shape {
    assert(is_construct_open(open));

    return switch (open) {
        .comment_open => .{
            .node = .template_comment,
            .close = .comment_close,
            .error_kind = .unterminated_template_comment,
        },
        .tag_open => .{
            .node = .template_tag,
            .close = .tag_close,
            .error_kind = .unterminated_template_tag,
        },
        else => .{
            .node = .template_variable,
            .close = .variable_close,
            .error_kind = .unterminated_template_variable,
        },
    };
}

fn is_all_space(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    for (text) |byte| {
        if (!std.ascii.isWhitespace(byte)) return false;
    }

    return true;
}

fn is_construct_open(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .comment_open, .tag_open, .variable_open => true,
        else => false,
    };
}

fn is_value_text(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .attribute_text, .comment_text, .verbatim_text => true,
        else => false,
    };
}

test "a solidus closes only an element the HTML parser lets it close" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { []const u8, []const u8, []const u8 }{
        .{ "<div/><p></p>", "p", "div" },
        .{ "<br/><p></p>", "p", "" },
        .{ "<svg><path/><g></g></svg>", "g", "svg" },
        .{ "<svg/><p></p>", "p", "" },
        .{ "<svg><foreignObject><div/><p></p></foreignObject></svg>", "p", "div" },
        .{ "<math><mi/><mo></mo></math>", "mo", "math" },
        .{ "<math><mi><span/><b></b></mi></math>", "b", "span" },
        .{ "<svg><title/><g></g></svg>", "g", "svg" },
        .{ "<custom-element/><p></p>", "p", "custom-element" },
        .{ "<svg><desc><i/><b></b></desc></svg>", "b", "i" },
    };

    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 1 << 4, .node_count_max = 1 << 8 });
    defer tree.deinit(gpa);

    for (cases) |case| {
        for ([_]Dialect{ .html, .django }) |dialect| {
            try lexer.lex_dialect(case[0], &tokens, &.{}, dialect);

            const outcome = build_dialect(case[0], tokens.slice(), &tree, dialect);
            const parent = parent_named(&tree, tokens.slice(), &.{
                .name = case[1],
                .source = case[0],
            });

            try std.testing.expectEqual(Structure.complete, outcome);
            try std.testing.expectEqualStrings(case[2], parent);
        }
    }
}

const ParentQuery = struct {
    name: []const u8,
    source: []const u8,
};

fn parent_named(
    tree: *const Tree,
    tokens: []const Token,
    query: *const ParentQuery,
) []const u8 {
    assert(query.name.len > 0);
    assert(tokens.len <= std.math.maxInt(u32));
    assert(query.source.len <= std.math.maxInt(u32));

    for (tree.slice(), 0..) |node, index| {
        if (node.kind != .element) continue;
        if (!std.mem.eql(u8, element_named(node, tokens, query.source), query.name)) continue;

        const parent = tree.parent_of(@intCast(index)) orelse unreachable;
        const above = tree.at(parent);
        if (above.kind != .element) return "";
        return element_named(above, tokens, query.source);
    }

    unreachable;
}

fn element_named(node: Node, tokens: []const Token, source: []const u8) []const u8 {
    assert(node.kind == .element);
    assert(tokens.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    const name = tokens[node.token_start + 1];

    assert(name.kind == .element_name);

    return source[name.offset..name.end()];
}

test "an unclosed element names its tag" {
    const gpa = std.testing.allocator;
    const source = "<div><span>a</div>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const held = built.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Diagnostic.Kind.unclosed_element, held.kind);
    try std.testing.expectEqualStrings("span", held.name.text(source));
    try std.testing.expectEqual(5, held.span.offset);
}

test "an unexpected close tag names its tag" {
    const gpa = std.testing.allocator;
    const source = "<div></p></div>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const held = built.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Diagnostic.Kind.unexpected_close_tag, held.kind);
    try std.testing.expectEqualStrings("p", held.name.text(source));
    try std.testing.expectEqual(5, held.span.offset);
}

test "an unterminated construct names nothing" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{{ a ");
    defer built.deinit(gpa);

    const errors = built.tree.diagnostic_slice();

    try std.testing.expectEqual(1, errors.len);
    try std.testing.expectEqual(Diagnostic.Kind.unterminated_template_variable, errors[0].kind);
    try std.testing.expectEqual(Span.empty, errors[0].name);
}

test "a dump lists the tree then its errors" {
    const gpa = std.testing.allocator;
    const source = "<b>a";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    var buffer: [1 << 10]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try dump(&out, &built.tree, built.tokens.slice(), source);

    try std.testing.expectEqualStrings(
        "document@0..4\n  element@0..4\n    open_tag@0..3\n      angle_open@0..1 \"<\"\n" ++
            "      element_name@1..2 \"b\"\n      angle_close@2..3 \">\"\n    text@3..4 \"a\"\n" ++
            "\nerrors:\n  UnclosedElement@0\n",
        out.buffered(),
    );
}

test "a starved dump reports the overflow" {
    const gpa = std.testing.allocator;
    const source = "<p>a</p>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    var buffer: [8]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);
    const result = dump(&out, &built.tree, built.tokens.slice(), source);

    try std.testing.expectError(error.WriteFailed, result);
}

test "a Django declaration holds the constructs inside it" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { dumped: []const u8, source: []const u8 }{
        .{
            .dumped = "document@0..13\n  doctype@0..12\n    doctype_text@0..3 \"<!x\"\n" ++
                "    template_tag@3..10\n      tag_open@3..5 \"{%\"\n" ++
                "      whitespace@5..6 \" \"\n      tag_name@6..7 \"a\"\n" ++
                "      whitespace@7..8 \" \"\n      tag_close@8..10 \"%}\"\n" ++
                "    doctype_text@10..12 \"y>\"\n  text@12..13 \"z\"\n",
            .source = "<!x{% a %}y>z",
        },
        .{
            .dumped = "document@0..10\n  doctype@0..10\n    doctype_text@0..3 \"<!x\"\n" ++
                "    template_variable@3..10\n      variable_open@3..5 \"{{\"\n" ++
                "      whitespace@5..6 \" \"\n      identifier@6..7 \"y\"\n" ++
                "      whitespace@7..8 \" \"\n      variable_close@8..10 \"}}\"\n",
            .source = "<!x{{ y }}",
        },
    };

    for (cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 6);
        defer tokens.deinit(gpa);

        var tree: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 6,
        });

        defer tree.deinit(gpa);

        try lexer.lex_dialect(case.source, &tokens, &.{}, .django);

        const outcome = build_dialect(case.source, tokens.slice(), &tree, .django);
        var buffer: [1 << 10]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try dump(&out, &tree, tokens.slice(), case.source);

        try std.testing.expectEqual(Structure.complete, outcome);
        try std.testing.expectEqualStrings(case.dumped, out.buffered());
    }
}

test "a Django raw body inside a quoted value stays in the value" {
    const gpa = std.testing.allocator;

    const raw_text_tags = [_]RawTextTag{
        .{ .body = .text, .end = "endcomment", .name = "comment", .stage = .parser },
        .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    };

    const sources = [_][]const u8{
        "<a b=\"x{% comment %}q{% endcomment %}y\">z</a>",
        "<a b=\"x{% comment %}\"q>{% endcomment %}y\">z</a>",
        "<a b='x{% verbatim %}{{ q }}{% endverbatim %}y'>z</a>",
    };

    for (sources) |source| {
        var tokens: Tokens = try .init(gpa, 1 << 6);
        defer tokens.deinit(gpa);

        var tree: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 6,
        });

        defer tree.deinit(gpa);

        try lexer.lex_dialect(source, &tokens, &raw_text_tags, .django);

        const outcome = build_dialect(source, tokens.slice(), &tree, .django);
        var value: ?u32 = null;

        for (tree.slice(), 0..) |node, index| {
            if (node.kind == .attribute_value) value = @intCast(index);
        }

        const span = tree.at(value.?).span(Token, tokens.slice());
        const quote = source[span.offset];

        try std.testing.expectEqual(Structure.complete, outcome);
        try std.testing.expectEqual(0, tree.diagnostic_slice().len);
        try std.testing.expectEqual(quote, source[span.end() - 1]);
        try std.testing.expectEqual(std.mem.findScalarLast(u8, source, quote).?, span.end() - 1);
    }
}

test "a template construct inside a close tag is a node Django parses" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { []const u8, []const Kind }{
        .{ "{% if a %}<p>x</p {% endif %}>", &.{.template_tag} },
        .{ "<p>x</p{% if a %} {% endif %}>", &.{ .template_tag, .template_tag } },
        .{ "{% if a %}<b>x</b {% endif %}", &.{.template_tag} },
        .{ "<p>x</p {{ a }}>", &.{.template_variable} },
        .{ "<p>x</p {# c #}>", &.{.template_comment} },
    };

    for (cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 6);
        defer tokens.deinit(gpa);

        var tree: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 6,
        });

        defer tree.deinit(gpa);

        try lexer.lex_dialect(case[0], &tokens, &.{}, .django);

        const outcome = build_dialect(case[0], tokens.slice(), &tree, .django);
        var found: u32 = 0;

        try std.testing.expectEqual(Structure.complete, outcome);

        for (tree.slice(), 0..) |node, index| {
            if (node.kind != .close_tag) continue;

            var child = tree.child_first_of(@intCast(index));

            for (0..tree.count()) |_| {
                const held = child orelse break;

                try std.testing.expect(found < case[1].len);
                try std.testing.expectEqual(case[1][found], tree.kind_at(held));

                found += 1;
                child = tree.sibling_next_of(held);
            }
        }

        try std.testing.expectEqual(case[1].len, found);
    }
}

test "a Django comment body stays in the value Django renders without it" {
    const gpa = std.testing.allocator;

    const raw_text_tags = [_]RawTextTag{
        .{ .body = .comment, .end = "endcomment", .name = "comment", .stage = .parser },
    };

    const cases = [_][2][]const u8{
        .{
            "<a b=\"x{% comment %}q{% endcomment %}y\">z</a>",
            "\"x{% comment %}q{% endcomment %}y\"",
        },
        .{
            "<a b=\"x{% comment %}\"q>{% endcomment %}y\">z</a>",
            "\"x{% comment %}\"q>{% endcomment %}y\"",
        },
        .{
            "<a b='{% comment %}'{% endcomment %}y'>z</a>",
            "'{% comment %}'{% endcomment %}y'",
        },
        .{
            "<a b=x{% comment %}q r{% endcomment %}y c>z</a>",
            "x{% comment %}q r{% endcomment %}y",
        },
    };

    for (cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 6);
        defer tokens.deinit(gpa);

        var tree: Tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 6,
        });

        defer tree.deinit(gpa);

        try lexer.lex_dialect(case[0], &tokens, &raw_text_tags, .django);

        const outcome = build_dialect(case[0], tokens.slice(), &tree, .django);
        var values: u32 = 0;

        try std.testing.expectEqual(Structure.complete, outcome);
        try std.testing.expectEqual(0, tree.diagnostic_slice().len);

        for (tree.slice()) |node| {
            if (node.kind != .attribute_value) continue;

            const span = node.span(Token, tokens.slice());

            try std.testing.expectEqualStrings(case[1], span.text(case[0]));

            values += 1;
        }

        try std.testing.expectEqual(1, values);
    }
}

test "a Django unquoted value runs across the constructs inside it" {
    const cases = [_]Unquoted{
        .{
            .names = &.{ "href", "class" },
            .source = "<a href={{ url }} class=\"x\">y</a>",
            .values = &.{ "{{ url }}", "\"x\"" },
        },
        .{
            .names = &.{"href"},
            .source = "<a href={% url 'a' %}?resend=True>y</a>",
            .values = &.{"{% url 'a' %}?resend=True"},
        },
        .{
            .names = &.{"@click"},
            .source = "<a @click=go({{ id }})>y</a>",
            .values = &.{"go({{ id }})"},
        },
        .{
            .names = &.{ "x", "e" },
            .source = "<a x=a{% comment %}b c{% endcomment %}d e>y</a>",
            .values = &.{"a{% comment %}b c{% endcomment %}d"},
        },
        .{
            .names = &.{ "x", "z" },
            .source = "<a x= {{ y }} z>y</a>",
            .values = &.{"{{ y }}"},
        },
        .{
            .names = &.{ "x", "c" },
            .source = "<a x=a=b c>y</a>",
            .values = &.{"a=b"},
        },
        .{
            .names = &.{ "x", "c" },
            .source = "<a x={{ y }}=z c>y</a>",
            .values = &.{"{{ y }}=z"},
        },
        .{
            .names = &.{"x"},
            .source = "<a x={{ y }}/></a>",
            .values = &.{"{{ y }}/"},
        },
    };

    for (cases) |case| try unquoted_expect(&case);
}

test "a Django solidus splits attributes and joins unquoted values the way HTML does" {
    const cases = [_]Unquoted{
        .{
            .names = &.{"x-show"},
            .source = "<p/x-show=\"go((\"></p>",
            .values = &.{"\"go((\""},
        },
        .{
            .names = &.{ "a", "x-show" },
            .source = "<p a/x-show=\"go((\"></p>",
            .values = &.{"\"go((\""},
        },
        .{
            .names = &.{ "a", "x-show" },
            .source = "<p a=\"1\"/x-show=\"go((\"></p>",
            .values = &.{ "\"1\"", "\"go((\"" },
        },
        .{
            .names = &.{ "x-show", "=\"go((\"" },
            .source = "<p x-show/=\"go((\"></p>",
            .values = &.{},
        },
        .{
            .names = &.{"href"},
            .source = "<a href=/path/>y</a>",
            .values = &.{"/path/"},
        },
        .{
            .names = &.{"a"},
            .source = "<p a=/>z</p>",
            .values = &.{"/"},
        },
        .{
            .names = &.{"a"},
            .source = "<p a= />z</p>",
            .values = &.{"/"},
        },
        .{
            .names = &.{ "a", "b" },
            .source = "<p a/ b></p>",
            .values = &.{},
        },
        .{
            .names = &.{"src"},
            .source = "<img src=/a.png/>",
            .values = &.{"/a.png/"},
        },
    };

    for (cases) |case| try unquoted_expect(&case);
}

const Unquoted = struct {
    names: []const []const u8,
    source: []const u8,
    values: []const []const u8,
};

fn unquoted_expect(case: *const Unquoted) !void {
    const gpa = std.testing.allocator;

    const raw_text_tags = [_]RawTextTag{
        .{ .body = .text, .end = "endcomment", .name = "comment", .stage = .parser },
    };

    var tokens: Tokens = try .init(gpa, 1 << 7);
    defer tokens.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 1 << 4, .node_count_max = 1 << 7 });
    defer tree.deinit(gpa);

    try lexer.lex_dialect(case.source, &tokens, &raw_text_tags, .django);

    const outcome = build_dialect(case.source, tokens.slice(), &tree, .django);
    var name_count: u32 = 0;
    var value_count: u32 = 0;

    for (tokens.slice()) |held| {
        if (held.kind != .attribute_name) continue;

        try std.testing.expect(name_count < case.names.len);
        try std.testing.expectEqualStrings(case.names[name_count], held.text(case.source));

        name_count += 1;
    }

    for (tree.slice()) |node| {
        if (node.kind != .attribute_value) continue;

        const span = node.span(Token, tokens.slice());

        try std.testing.expect(value_count < case.values.len);
        try std.testing.expectEqualStrings(case.values[value_count], span.text(case.source));

        value_count += 1;
    }

    try std.testing.expectEqual(Structure.complete, outcome);
    try std.testing.expectEqual(0, tree.diagnostic_slice().len);
    try std.testing.expectEqual(case.names.len, name_count);
    try std.testing.expectEqual(case.values.len, value_count);
}

test "a Django close tag ends at a self-closing solidus" {
    const gpa = std.testing.allocator;
    const source = "<b></b/>x<i>";
    var tokens: Tokens = try .init(gpa, 1 << 6);
    defer tokens.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 1 << 4, .node_count_max = 1 << 6 });
    defer tree.deinit(gpa);

    try lexer.lex_dialect(source, &tokens, &.{}, .django);

    const outcome = build_dialect(source, tokens.slice(), &tree, .django);
    var close_tag: ?u32 = null;

    for (tree.slice(), 0..) |node, index| {
        if (node.kind == .close_tag) close_tag = @intCast(index);
    }

    const span = tree.at(close_tag.?).span(Token, tokens.slice());

    try std.testing.expectEqual(Structure.complete, outcome);
    try std.testing.expectEqualStrings("</b/>", span.text(source));
}

const Rendered = struct {
    constructs: []const [2]u32,
    elements: []const u8,
    source: []const u8,
};

fn rendered_expect(case: *const Rendered) !void {
    const gpa = std.testing.allocator;

    const raw_text_tags = [_]RawTextTag{
        .{ .body = .text, .end = "endcomment", .name = "comment", .stage = .parser },
        .{ .body = .markup, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    };

    var tokens: Tokens = try .init(gpa, 1 << 7);
    defer tokens.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 1 << 4, .node_count_max = 1 << 7 });
    defer tree.deinit(gpa);

    try lexer.lex_dialect(case.source, &tokens, &raw_text_tags, .django);

    _ = build_dialect(case.source, tokens.slice(), &tree, .django);

    var buffer: [1 << 8]u8 = undefined;
    var elements: std.Io.Writer = .fixed(&buffer);
    var construct_count: u32 = 0;

    for (tree.slice()) |node| {
        switch (node.kind) {
            .attribute => {
                const name = tokens.slice()[node.token_start];

                try std.testing.expectEqual(Kind.attribute_name, name.kind);
                try elements.print(" {s}", .{name.text(case.source)});
            },
            .element => {
                const name = element_named(node, tokens.slice(), case.source);

                if (elements.buffered().len > 0) try elements.writeByte(';');

                try elements.writeAll(name);
            },
            .template_comment, .template_tag, .template_variable => {
                const span = node.span(Token, tokens.slice());

                try std.testing.expect(construct_count < case.constructs.len);
                try std.testing.expectEqual(case.constructs[construct_count][0], span.offset);
                try std.testing.expectEqual(case.constructs[construct_count][1], span.end());

                construct_count += 1;
            },
            else => {},
        }
    }

    try std.testing.expectEqual(case.constructs.len, construct_count);
    try std.testing.expectEqualStrings(case.elements, elements.buffered());
}

test "a Django markup body lexes as the markup Django renders from it" {
    const cases = [_]Rendered{
        .{
            .constructs = &.{ .{ 0, 14 }, .{ 46, 63 }, .{ 63, 70 } },
            .elements = "a href",
            .source = "{% verbatim %}<a href=\"{{ x }}\">{% if y %}</a>{% endverbatim %}{{ z }}",
        },
        .{
            .constructs = &.{ .{ 8, 22 }, .{ 42, 59 } },
            .elements = "script",
            .source = "<script>{% verbatim %}var a = \"</script>\";{% endverbatim %}</script>",
        },
        .{
            .constructs = &.{ .{ 0, 14 }, .{ 24, 41 }, .{ 41, 48 } },
            .elements = "b",
            .source = "{% verbatim %}{# c #}<b>{% endverbatim %}{# d #}",
        },
        .{
            .constructs = &.{ .{ 0, 16 }, .{ 40, 59 } },
            .elements = "u;i",
            .source = "{% verbatim x %}<u>{% endverbatim %}</u>{% endverbatim x %}<i>",
        },
        .{
            .constructs = &.{ .{ 5, 19 }, .{ 30, 47 } },
            .elements = "div x-data",
            .source = "<div {% verbatim %}x-data=\"{}\"{% endverbatim %}>",
        },
        .{
            .constructs = &.{ .{ 10, 24 }, .{ 31, 48 } },
            .elements = "p title",
            .source = "<p title=\"{% verbatim %}{{ a }}{% endverbatim %}\">",
        },
        .{
            .constructs = &.{ .{ 5, 19 }, .{ 27, 44 } },
            .elements = "em",
            .source = "<!-- {% verbatim %} --><em>{% endverbatim %}",
        },
        .{
            .constructs = &.{ .{ 0, 14 }, .{ 24, 41 } },
            .elements = "textarea",
            .source = "{% verbatim %}<textarea>{% endverbatim %}</textarea>",
        },
        .{
            .constructs = &.{ .{ 0, 14 }, .{ 14, 31 } },
            .elements = "s",
            .source = "{% verbatim %}{% endverbatim %}<s>",
        },
    };

    for (&cases) |*case| try rendered_expect(case);
}
