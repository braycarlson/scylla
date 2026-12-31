const std = @import("std");
const assert = std.debug.assert;

pub const ClosePair = struct {
    open: []const u8,
    opening: []const u8,
    quirks_mode: bool = false,
};

pub const CloseScope = enum {
    button,
    default,
    definition_list,
    formatting,
    immediate,
    list_item,
    list_item_end,
    special,
    table,
    template,
    unbounded,
};

pub const Implicit = enum {
    colgroup,
    table_row,
    tbody,

    pub fn name(implicit: Implicit) []const u8 {
        const held = switch (implicit) {
            .colgroup => "colgroup",
            .table_row => "tr",
            .tbody => "tbody",
        };

        assert(held.len > 0);
        assert(std.ascii.isLower(held[0]));

        return held;
    }
};

pub const Namespace = enum {
    html,
    math,
    math_html_integration,
    math_text_integration,
    svg,
    svg_integration,

    pub fn child_for(
        parent: Namespace,
        tag: []const u8,
        has_html_encoding: bool,
    ) Namespace {
        assert(tag.len <= std.math.maxInt(u32));
        assert(svg_integration_points.len > 0);

        if (parent.is_foreign_child_start(tag)) {
            if (parent == .svg) {
                if (is_svg_integration_point(tag)) return .svg_integration;
                return .svg;
            }

            if (is_mathml_text_integration_point(tag)) return .math_text_integration;

            if (equals(tag, "annotation-xml")) {
                if (has_html_encoding) return .math_html_integration;
            }

            return .math;
        }

        if (equals(tag, "svg")) return .svg;
        if (equals(tag, "math")) return .math;
        return .html;
    }

    pub fn is_foreign(namespace: Namespace) bool {
        assert(@typeInfo(Namespace).@"enum".field_names.len == 6);

        return namespace != .html;
    }

    pub fn is_foreign_child_start(namespace: Namespace, tag: []const u8) bool {
        assert(tag.len <= std.math.maxInt(u32));
        assert(@typeInfo(Namespace).@"enum".field_names.len == 6);

        return switch (namespace) {
            .html, .math_html_integration, .svg_integration => false,
            .math, .svg => true,
            .math_text_integration => equals(tag, "mglyph") or
                equals(tag, "malignmark"),
        };
    }

    pub fn is_foreign_content(namespace: Namespace) bool {
        assert(@typeInfo(Namespace).@"enum".field_names.len == 6);

        return namespace == .math or namespace == .svg;
    }

    pub fn is_integration(namespace: Namespace) bool {
        assert(@typeInfo(Namespace).@"enum".field_names.len == 6);

        return switch (namespace) {
            .math_html_integration, .math_text_integration, .svg_integration => true,
            .html, .math, .svg => false,
        };
    }
};

pub const TableContext = enum {
    colgroup,
    none,
    row,
    row_group,
    table,
};

const DoctypeIdentifiers = struct {
    public_id: ?[]const u8 = null,
    system_id: ?[]const u8 = null,
};

const Implied = struct {
    closers: []const []const u8,
    name: []const u8,
    scope: CloseScope = .immediate,
};

const ParentClosers = struct {
    closers: []const []const u8,
    name: []const u8,
};

const QuotedSlice = struct {
    next: u32,
    value: []const u8,
};

const headings = [_][]const u8{ "h1", "h2", "h3", "h4", "h5", "h6" };
const ibm_quirks_system_id = "http://www.ibm.com/data/dtd/v11/ibmxhtml1-transitional.dtd";

const default_scope_barriers = [_][]const u8{
    "applet",
    "caption",
    "html",
    "marquee",
    "math",
    "object",
    "select",
    "svg",
    "table",
    "td",
    "template",
    "th",
};

const formatting_scope_barriers = [_][]const u8{
    "applet",
    "caption",
    "html",
    "marquee",
    "math",
    "object",
    "svg",
    "td",
    "template",
    "th",
};

const table_scope_barriers = [_][]const u8{
    "html",
    "table",
    "template",
};

const head_elements = [_][]const u8{
    "base",
    "basefont",
    "bgsound",
    "link",
    "meta",
    "noframes",
    "noscript",
    "script",
    "style",
    "template",
    "title",
};

const implied_end_elements = [_][]const u8{
    "dd",
    "dt",
    "li",
    "optgroup",
    "option",
    "p",
    "rb",
    "rp",
    "rt",
    "rtc",
};

const non_special_implied_end_elements = [_][]const u8{
    "optgroup",
    "option",
    "rb",
    "rp",
    "rt",
    "rtc",
};

const special_elements = [_][]const u8{
    "address",
    "applet",
    "area",
    "article",
    "aside",
    "base",
    "basefont",
    "bgsound",
    "blockquote",
    "body",
    "br",
    "button",
    "caption",
    "center",
    "col",
    "colgroup",
    "dd",
    "details",
    "dialog",
    "dir",
    "div",
    "dl",
    "dt",
    "embed",
    "fieldset",
    "figcaption",
    "figure",
    "footer",
    "form",
    "frame",
    "frameset",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "head",
    "header",
    "hgroup",
    "hr",
    "html",
    "iframe",
    "img",
    "input",
    "keygen",
    "li",
    "link",
    "listing",
    "main",
    "marquee",
    "menu",
    "meta",
    "nav",
    "noembed",
    "noframes",
    "noscript",
    "object",
    "ol",
    "p",
    "param",
    "plaintext",
    "pre",
    "script",
    "search",
    "section",
    "select",
    "source",
    "style",
    "summary",
    "table",
    "tbody",
    "td",
    "template",
    "textarea",
    "tfoot",
    "th",
    "thead",
    "title",
    "tr",
    "track",
    "ul",
    "wbr",
    "xmp",
};

const implied_end_closers = [_][]const u8{
    "address",
    "applet",
    "article",
    "aside",
    "blockquote",
    "body",
    "button",
    "caption",
    "center",
    "colgroup",
    "dd",
    "details",
    "dialog",
    "dir",
    "div",
    "dl",
    "dt",
    "fieldset",
    "figcaption",
    "figure",
    "footer",
    "form",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "header",
    "hgroup",
    "html",
    "li",
    "listing",
    "main",
    "marquee",
    "menu",
    "nav",
    "object",
    "ol",
    "p",
    "pre",
    "search",
    "section",
    "select",
    "summary",
    "table",
    "tbody",
    "td",
    "template",
    "tfoot",
    "th",
    "thead",
    "tr",
    "ul",
};

const table_end_tags = [_][]const u8{
    "caption",
    "colgroup",
    "table",
    "tbody",
    "td",
    "tfoot",
    "th",
    "thead",
    "tr",
};

const table_section_closers = [_][]const u8{ "body", "html", "table", "template" };

const table_row_closers = [_][]const u8{
    "body",
    "html",
    "table",
    "tbody",
    "template",
    "tfoot",
    "thead",
};

const table_cell_closers = [_][]const u8{
    "body",
    "html",
    "table",
    "tbody",
    "template",
    "tfoot",
    "thead",
    "tr",
};

const optional_parent_closers = [_]ParentClosers{
    .{ .closers = &.{"html"}, .name = "body" },
    .{ .closers = &table_section_closers, .name = "caption" },
    .{ .closers = &table_section_closers, .name = "colgroup" },
    .{ .closers = &implied_end_closers, .name = "dd" },
    .{ .closers = &implied_end_closers, .name = "dt" },
    .{ .closers = &.{ "body", "html" }, .name = "head" },
    .{ .closers = &.{}, .name = "html" },
    .{ .closers = &implied_end_closers, .name = "li" },
    .{ .closers = &implied_end_closers, .name = "p" },
    .{ .closers = &table_section_closers, .name = "tbody" },
    .{ .closers = &table_cell_closers, .name = "td" },
    .{ .closers = &table_section_closers, .name = "tfoot" },
    .{ .closers = &table_cell_closers, .name = "th" },
    .{ .closers = &table_section_closers, .name = "thead" },
    .{ .closers = &table_row_closers, .name = "tr" },
};

const implied_close = [_]Implied{
    .{ .closers = &.{"a"}, .name = "a", .scope = .formatting },
    .{ .closers = &.{"button"}, .name = "button", .scope = .default },
    .{
        .name = "caption",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr" },
        .scope = .table,
    },
    .{
        .name = "colgroup",
        .closers = &.{ "caption", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr" },
    },
    .{ .closers = &.{ "dd", "dt" }, .name = "dd", .scope = .definition_list },
    .{ .closers = &.{ "dd", "dt" }, .name = "dt", .scope = .definition_list },
    .{ .closers = &headings, .name = "h1" },
    .{ .closers = &headings, .name = "h2" },
    .{ .closers = &headings, .name = "h3" },
    .{ .closers = &headings, .name = "h4" },
    .{ .closers = &headings, .name = "h5" },
    .{ .closers = &headings, .name = "h6" },
    .{ .closers = &.{"li"}, .name = "li", .scope = .list_item },
    .{ .closers = &.{"nobr"}, .name = "nobr", .scope = .default },
    .{ .closers = &.{ "optgroup", "option" }, .name = "option" },
    .{ .name = "p", .scope = .button, .closers = &.{
        "address",
        "article",
        "aside",
        "blockquote",
        "center",
        "dd",
        "details",
        "dialog",
        "dir",
        "div",
        "dl",
        "dt",
        "fieldset",
        "figcaption",
        "figure",
        "footer",
        "form",
        "h1",
        "h2",
        "h3",
        "h4",
        "h5",
        "h6",
        "header",
        "hgroup",
        "hr",
        "li",
        "listing",
        "main",
        "menu",
        "nav",
        "ol",
        "p",
        "plaintext",
        "pre",
        "search",
        "section",
        "summary",
        "table",
        "ul",
        "xmp",
    } },
    .{
        .name = "tbody",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "tfoot", "thead" },
        .scope = .table,
    },
    .{
        .name = "td",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr" },
        .scope = .table,
    },
    .{
        .name = "tfoot",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "tfoot", "thead" },
        .scope = .table,
    },
    .{
        .name = "th",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "td", "tfoot", "th", "thead", "tr" },
        .scope = .table,
    },
    .{
        .name = "thead",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "tfoot", "thead" },
        .scope = .table,
    },
    .{
        .name = "tr",
        .closers = &.{ "caption", "col", "colgroup", "tbody", "tfoot", "thead", "tr" },
        .scope = .table,
    },
};

const optional_end_elements = [_][]const u8{
    "body",
    "caption",
    "colgroup",
    "dd",
    "dt",
    "head",
    "html",
    "li",
    "optgroup",
    "option",
    "p",
    "rb",
    "rp",
    "rt",
    "rtc",
    "tbody",
    "td",
    "tfoot",
    "th",
    "thead",
    "tr",
};

const foreign_breakout_elements = [_][]const u8{
    "b",
    "big",
    "blockquote",
    "body",
    "br",
    "center",
    "code",
    "dd",
    "div",
    "dl",
    "dt",
    "em",
    "embed",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "head",
    "hr",
    "i",
    "img",
    "li",
    "listing",
    "menu",
    "meta",
    "nobr",
    "ol",
    "p",
    "pre",
    "ruby",
    "s",
    "small",
    "span",
    "strike",
    "strong",
    "sub",
    "sup",
    "table",
    "tt",
    "u",
    "ul",
    "var",
};

const foreign_roots = [_][]const u8{
    "math",
    "svg",
};

const formatting_elements = [_][]const u8{
    "a",
    "b",
    "big",
    "code",
    "em",
    "font",
    "i",
    "nobr",
    "s",
    "small",
    "strike",
    "strong",
    "tt",
    "u",
};

const formatting_markers = [_][]const u8{
    "applet",
    "caption",
    "marquee",
    "object",
    "td",
    "template",
    "th",
};

const integration_points = [_][]const u8{
    "desc",
    "foreignobject",
    "mi",
    "mn",
    "mo",
    "ms",
    "mtext",
    "title",
};

const mathml_text_integration_points = [_][]const u8{
    "mi",
    "mn",
    "mo",
    "ms",
    "mtext",
};

const no_reconstruct_elements = [_][]const u8{
    "address",
    "article",
    "aside",
    "base",
    "basefont",
    "bgsound",
    "blockquote",
    "body",
    "caption",
    "center",
    "col",
    "colgroup",
    "dd",
    "details",
    "dialog",
    "dir",
    "div",
    "dl",
    "dt",
    "fieldset",
    "figcaption",
    "figure",
    "footer",
    "form",
    "frame",
    "frameset",
    "h1",
    "h2",
    "h3",
    "h4",
    "h5",
    "h6",
    "head",
    "header",
    "hgroup",
    "hr",
    "html",
    "li",
    "link",
    "listing",
    "main",
    "menu",
    "meta",
    "nav",
    "noframes",
    "ol",
    "p",
    "param",
    "plaintext",
    "pre",
    "rb",
    "rp",
    "rt",
    "rtc",
    "script",
    "search",
    "section",
    "source",
    "style",
    "summary",
    "table",
    "tbody",
    "td",
    "template",
    "tfoot",
    "th",
    "thead",
    "title",
    "tr",
    "track",
    "ul",
};

const raw_text_html_elements = [_][]const u8{
    "iframe",
    "noembed",
    "noframes",
    "plaintext",
    "script",
    "style",
    "xmp",
};

const rcdata_html_elements = [_][]const u8{
    "textarea",
    "title",
};

const svg_integration_points = [_][]const u8{
    "desc",
    "foreignobject",
    "title",
};

const table_boundaries = [_][]const u8{
    "caption",
    "math",
    "script",
    "select",
    "style",
    "svg",
    "td",
    "template",
    "th",
};

const table_section_tags = [_][]const u8{
    "caption",
    "col",
    "colgroup",
    "tbody",
    "td",
    "tfoot",
    "th",
    "thead",
    "tr",
};

const void_elements = [_][]const u8{
    "area",
    "base",
    "basefont",
    "bgsound",
    "br",
    "col",
    "embed",
    "frame",
    "hr",
    "img",
    "input",
    "keygen",
    "link",
    "meta",
    "param",
    "source",
    "track",
    "wbr",
};

pub fn close_scope(tags: *const ClosePair) ?CloseScope {
    assert(tags.opening.len <= std.math.maxInt(u32));
    assert(tags.open.len <= std.math.maxInt(u32));

    if (equals(tags.open, "head")) {
        const stays = equals(tags.opening, "head") or
            equals(tags.opening, "html") or
            is_head_element(tags.opening);

        if (!stays) return .immediate;
        return null;
    }

    if (tags.quirks_mode) {
        if (equals(tags.open, "p")) {
            if (equals(tags.opening, "table")) return null;
        }
    }

    for (implied_close) |entry| {
        if (equals(tags.open, entry.name)) {
            if (name_listed(entry.closers, tags.opening)) return entry.scope;
            return null;
        }
    }

    return null;
}

pub fn closes_implied(tags: *const ClosePair) bool {
    assert(tags.opening.len <= std.math.maxInt(u32));
    assert(tags.open.len <= std.math.maxInt(u32));

    return close_scope(tags) != null;
}

pub fn end_tag_scope(name: []const u8) CloseScope {
    assert(name.len <= std.math.maxInt(u32));
    assert(implied_end_closers.len > 0);

    if (equals(name, "body")) return .unbounded;
    if (equals(name, "html")) return .unbounded;
    if (equals(name, "template")) return .unbounded;
    if (name_listed(&table_end_tags, name)) return .table;
    if (equals(name, "li")) return .list_item_end;
    if (equals(name, "p")) return .button;
    if (name_listed(&implied_end_closers, name)) return .default;
    return .special;
}

pub fn is_scope_barrier(scope: CloseScope, element: []const u8) bool {
    assert(element.len <= std.math.maxInt(u32));
    assert(special_elements.len > 0);

    return switch (scope) {
        .immediate => true,
        .unbounded => false,
        .template => equals(element, "template"),
        .table => name_listed(&table_scope_barriers, element),
        .formatting => name_listed(&formatting_scope_barriers, element),
        .default => name_listed(&default_scope_barriers, element),
        .button => equals(element, "button") or name_listed(&default_scope_barriers, element),
        .list_item_end => equals(element, "ol") or
            equals(element, "ul") or
            name_listed(&default_scope_barriers, element),
        .list_item, .definition_list => {
            const transparent = equals(element, "address") or
                equals(element, "div") or
                equals(element, "p");

            if (transparent) return false;
            return is_special(element) or is_foreign_root(element);
        },
        .special => is_special(element) or is_foreign_root(element),
    };
}

pub fn end_optional(name: []const u8) bool {
    assert(optional_end_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&optional_end_elements, name);
}

pub fn end_optional_in(open: []const u8, closer: ?[]const u8) bool {
    assert(open.len <= std.math.maxInt(u32));
    if (closer) |held| assert(held.len <= std.math.maxInt(u32));

    const parent = closer orelse return end_optional(open);
    if (is_formatting(parent)) return false;
    if (name_listed(&non_special_implied_end_elements, open)) return true;

    for (optional_parent_closers) |entry| {
        if (equals(open, entry.name)) return name_listed(entry.closers, parent);
    }

    return false;
}

pub fn is_all_html_space(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(void_elements.len > 0);

    for (text) |byte| {
        if (!is_ascii_html_whitespace(byte)) return false;
    }

    return true;
}

pub fn is_ascii_html_whitespace(byte: u8) bool {
    assert(void_elements.len > 0);

    return switch (byte) {
        '\t', '\n', 0x0c, '\r', ' ' => true,
        else => false,
    };
}

pub fn is_doctype_token(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(void_elements.len > 0);

    return text.len >= 9 and std.ascii.eqlIgnoreCase(text[0..9], "<!DOCTYPE");
}

pub fn is_quirks_doctype(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(is_doctype_token(text));

    if (text.len < 10) return true;
    if (text[text.len - 1] != '>') return true;

    const body = text[9 .. text.len - 1];
    const parsed = parse_doctype_identifiers(body) orelse return true;

    if (parsed.public_id) |public_id| {
        if (is_quirks_public_id(public_id, parsed.system_id == null)) return true;
    }

    if (parsed.system_id) |system_id| {
        if (equals(system_id, ibm_quirks_system_id)) return true;
    }

    return false;
}

fn parse_doctype_identifiers(body: []const u8) ?DoctypeIdentifiers {
    assert(body.len <= std.math.maxInt(u32));

    var position = skip_html_whitespace(body, 0);
    const name_start = position;

    for (position..body.len) |_| {
        if (is_ascii_html_whitespace(body[position])) break;

        position += 1;
    }

    assert(position <= body.len);

    if (position == name_start) return null;
    if (!equals(body[name_start..position], "html")) return null;

    position = skip_html_whitespace(body, position);
    if (position == body.len) return .{};

    if (starts_with_ignore_case(&.{ .prefix = "PUBLIC", .text = body[position..] })) {
        return parse_doctype_public(body, position + 6);
    }

    if (starts_with_ignore_case(&.{ .prefix = "SYSTEM", .text = body[position..] })) {
        const quoted = parse_doctype_quoted(body, position + 6) orelse return null;

        return .{ .system_id = quoted.value };
    }

    return null;
}

fn parse_doctype_public(body: []const u8, start: usize) ?DoctypeIdentifiers {
    assert(start <= body.len);
    assert(body.len <= std.math.maxInt(u32));

    const public = parse_doctype_quoted(body, start) orelse return null;
    const after_public = skip_html_whitespace(body, public.next);

    if (after_public == body.len) return .{ .public_id = public.value };

    const byte_next = body[after_public];

    if (!is_quote(byte_next)) return null;

    const system = parse_doctype_quoted(body, after_public) orelse return null;

    return .{ .public_id = public.value, .system_id = system.value };
}

fn parse_doctype_quoted(body: []const u8, start: usize) ?QuotedSlice {
    assert(start <= body.len);
    assert(body.len <= std.math.maxInt(u32));

    const position = skip_html_whitespace(body, start);
    if (position >= body.len) return null;

    const quote = body[position];

    if (!is_quote(quote)) return null;

    const value_start = position + 1;
    const close = std.mem.findScalarPos(u8, body, value_start, quote) orelse return null;

    assert(close >= value_start);

    return .{ .next = @intCast(close + 1), .value = body[value_start..close] };
}

fn is_quote(byte: u8) bool {
    return switch (byte) {
        '"', '\'' => true,
        else => false,
    };
}

fn skip_html_whitespace(body: []const u8, start: usize) usize {
    assert(start <= body.len);
    assert(body.len <= std.math.maxInt(u32));

    var position = start;

    for (start..body.len) |_| {
        if (!is_ascii_html_whitespace(body[position])) break;

        position += 1;
    }

    assert(position >= start);
    assert(position <= body.len);

    return position;
}

fn is_quirks_public_id(public_id: []const u8, missing_system_id: bool) bool {
    assert(public_id.len <= std.math.maxInt(u32));
    assert(void_elements.len > 0);

    const exact = [_][]const u8{
        "-//w3o//dtd w3 html strict 3.0//en//",
        "-/w3c/dtd html 4.0 transitional/en",
        "html",
    };

    if (name_listed(&exact, public_id)) return true;

    if (missing_system_id) {
        if (starts_with_ignore_case(&.{
            .prefix = "-//w3c//dtd html 4.01 frameset//",
            .text = public_id,
        })) return true;

        if (starts_with_ignore_case(&.{
            .prefix = "-//w3c//dtd html 4.01 transitional//",
            .text = public_id,
        })) {
            return true;
        }
    }

    if (is_quirks_ietf_public_id(public_id)) return true;
    if (is_quirks_w3c_public_id(public_id)) return true;
    return is_quirks_vendor_public_id(public_id);
}

fn is_quirks_ietf_public_id(public_id: []const u8) bool {
    assert(public_id.len <= std.math.maxInt(u32));

    const root = "-//ietf//dtd html";
    if (!starts_with_ignore_case(&.{ .prefix = root, .text = public_id })) return false;

    const rest = public_id[root.len..];
    const suffixes = [_][]const u8{
        " 2.0 level 1//",
        " 2.0 level 2//",
        " 2.0 strict level 1//",
        " 2.0 strict level 2//",
        " 2.0 strict//",
        " 2.0//",
        " 2.1e//",
        " 3.0//",
        " 3.2 final//",
        " 3.2//",
        " 3//",
        " level 0//",
        " level 1//",
        " level 2//",
        " level 3//",
        " strict level 0//",
        " strict level 1//",
        " strict level 2//",
        " strict level 3//",
        " strict//",
        "//",
    };

    assert(suffixes.len == 21);

    return starts_with_any_ignore_case(rest, &suffixes);
}

fn is_quirks_w3c_public_id(public_id: []const u8) bool {
    assert(public_id.len <= std.math.maxInt(u32));

    const root = "-//w3c//dtd ";
    if (!starts_with_ignore_case(&.{ .prefix = root, .text = public_id })) return false;

    const rest = public_id[root.len..];
    const suffixes = [_][]const u8{
        "html 3 1995-03-24//",
        "html 3.2 draft//",
        "html 3.2 final//",
        "html 3.2//",
        "html 3.2s draft//",
        "html 4.0 frameset//",
        "html 4.0 transitional//",
        "html experimental 19960712//",
        "html experimental 970421//",
        "w3 html//",
    };

    assert(suffixes.len == 10);

    return starts_with_any_ignore_case(rest, &suffixes);
}

fn is_quirks_vendor_public_id(public_id: []const u8) bool {
    assert(public_id.len <= std.math.maxInt(u32));

    const ie_root = "-//microsoft//dtd internet explorer ";

    if (starts_with_ignore_case(&.{ .prefix = ie_root, .text = public_id })) {
        const rest = public_id[ie_root.len..];
        const ie_suffixes = [_][]const u8{ "html strict//", "html//", "tables//" };

        if (starts_with_ignore_case(&.{ .prefix = "2.0 ", .text = rest })) {
            return starts_with_any_ignore_case(rest[4..], &ie_suffixes);
        }

        if (starts_with_ignore_case(&.{ .prefix = "3.0 ", .text = rest })) {
            return starts_with_any_ignore_case(rest[4..], &ie_suffixes);
        }

        return false;
    }

    const prefixes = [_][]const u8{
        "+//silmaril//dtd html pro v0r11 19970101//",
        "-//advasoft ltd//dtd html 3.0 aswedit + extensions//",
        "-//as//dtd html 3.0 aswedit + extensions//",
        "-//metrius//dtd metrius presentational//",
        "-//netscape comm. corp.//dtd html//",
        "-//netscape comm. corp.//dtd strict html//",
        "-//o'reilly and associates//dtd html 2.0//",
        "-//o'reilly and associates//dtd html extended 1.0//",
        "-//o'reilly and associates//dtd html extended relaxed 1.0//",
        "-//softquad software//dtd hotmetal pro 6.0::19990601::extensions to html 4.0//",
        "-//softquad//dtd hotmetal pro 4.0::19971010::extensions to html 4.0//",
        "-//spyglass//dtd html 2.0 extended//",
        "-//sq//dtd html 2.0 hotmetal + extensions//",
        "-//sun microsystems corp.//dtd hotjava html//",
        "-//sun microsystems corp.//dtd hotjava strict html//",
        "-//w3o//dtd w3 html 3.0//",
        "-//webtechs//dtd mozilla html 2.0//",
        "-//webtechs//dtd mozilla html//",
    };

    assert(prefixes.len == 18);

    return starts_with_any_ignore_case(public_id, &prefixes);
}

fn starts_with_any_ignore_case(text: []const u8, prefixes: []const []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(prefixes.len > 0);

    for (prefixes) |prefix| {
        if (starts_with_ignore_case(&.{ .prefix = prefix, .text = text })) return true;
    }

    return false;
}

fn starts_with_ignore_case(options: *const struct { prefix: []const u8, text: []const u8 }) bool {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.prefix.len > 0);

    if (options.text.len < options.prefix.len) return false;
    return std.ascii.eqlIgnoreCase(options.text[0..options.prefix.len], options.prefix);
}

pub fn is_font_breakout_attribute(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));
    assert(foreign_breakout_elements.len > 0);

    return equals(name, "color") or
        equals(name, "face") or
        equals(name, "size");
}

pub fn is_foreign_breakout(name: []const u8, has_font_breakout_attribute: bool) bool {
    assert(foreign_breakout_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    if (equals(name, "font")) return has_font_breakout_attribute;
    return name_listed(&foreign_breakout_elements, name);
}

pub fn is_foreign_root(name: []const u8) bool {
    assert(foreign_roots.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&foreign_roots, name);
}

pub fn is_formatting(name: []const u8) bool {
    assert(formatting_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&formatting_elements, name);
}

pub fn is_formatting_marker(name: []const u8) bool {
    assert(formatting_markers.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&formatting_markers, name);
}

pub fn is_head_element(name: []const u8) bool {
    assert(head_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&head_elements, name);
}

pub fn is_html_encoding_value(value: []const u8) bool {
    assert(value.len <= std.math.maxInt(u32));
    assert(foreign_roots.len > 0);

    return equals(value, "text/html") or
        equals(value, "application/xhtml+xml");
}

pub fn is_implied_closable(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));
    assert(implied_close.len > 0);

    if (equals(name, "head")) return true;

    for (implied_close) |entry| {
        if (equals(name, entry.name)) return true;
    }

    return false;
}

pub fn is_implied_end(name: []const u8, excluded: ?[]const u8) bool {
    assert(implied_end_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));
    if (excluded) |held| assert(held.len <= std.math.maxInt(u32));

    if (excluded) |held| {
        if (equals(name, held)) return false;
    }

    return name_listed(&implied_end_elements, name);
}

pub fn is_integration_point(name: []const u8) bool {
    assert(integration_points.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&integration_points, name);
}

pub fn is_mathml_text_integration_point(name: []const u8) bool {
    assert(mathml_text_integration_points.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&mathml_text_integration_points, name);
}

pub fn is_raw_text_html(name: []const u8) bool {
    assert(raw_text_html_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&raw_text_html_elements, name);
}

pub fn is_rcdata_html(name: []const u8) bool {
    assert(rcdata_html_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&rcdata_html_elements, name);
}

pub fn is_row_group(name: []const u8) bool {
    assert(table_section_tags.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return equals(name, "tbody") or
        equals(name, "tfoot") or
        equals(name, "thead");
}

pub fn is_special(name: []const u8) bool {
    assert(special_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&special_elements, name);
}

pub fn is_svg_integration_point(name: []const u8) bool {
    assert(svg_integration_points.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&svg_integration_points, name);
}

pub fn is_table_boundary(name: []const u8) bool {
    assert(table_boundaries.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&table_boundaries, name);
}

pub fn is_table_cell(name: []const u8) bool {
    assert(table_section_tags.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return equals(name, "td") or equals(name, "th");
}

pub fn is_table_passthrough(name: []const u8) bool {
    assert(head_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return equals(name, "script") or
        equals(name, "style") or
        equals(name, "template");
}

pub fn is_table_section_tag(name: []const u8) bool {
    assert(table_section_tags.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&table_section_tags, name);
}

pub fn is_valid_doctype(text: []const u8) bool {
    assert(text.len > 0);
    assert(text[0] == '<');

    if (text.len < 15) return false;
    if (text[text.len - 1] != '>') return false;
    if (!std.ascii.eqlIgnoreCase(text[0..9], "<!DOCTYPE")) return false;

    const body = text[9 .. text.len - 1];
    var position = skip_doctype_space(body, 0);

    if (position == 0) return false;
    if (position + 4 > body.len) return false;
    if (!std.ascii.eqlIgnoreCase(body[position .. position + 4], "html")) return false;

    position += 4;

    const after_name = skip_doctype_space(body, position);
    if (after_name == body.len) return true;
    if (after_name == position) return false;

    position = after_name;

    if (position + 6 > body.len) return false;
    if (!std.ascii.eqlIgnoreCase(body[position .. position + 6], "SYSTEM")) return false;

    position += 6;

    const after_system = skip_doctype_space(body, position);
    if (after_system == position) return false;

    position = after_system;

    if (position >= body.len) return false;

    const quote = body[position];

    if (quote != '"') {
        if (quote != '\'') return false;
    }

    position += 1;

    const legacy = "about:legacy-compat";
    if (position + legacy.len >= body.len) return false;
    if (!std.mem.eql(u8, body[position .. position + legacy.len], legacy)) return false;

    position += legacy.len;

    if (body[position] != quote) return false;

    position = skip_doctype_space(body, position + 1);

    return position == body.len;
}

fn skip_doctype_space(body: []const u8, start: usize) usize {
    assert(start <= body.len);
    assert(body.len <= std.math.maxInt(u32));

    var position = start;

    for (start..body.len) |_| {
        if (!is_ascii_html_whitespace(body[position])) break;

        position += 1;
    }

    assert(position >= start);
    assert(position <= body.len);

    return position;
}

pub fn is_void(name: []const u8) bool {
    assert(void_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return name_listed(&void_elements, name);
}

pub fn equals(name: []const u8, other: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));
    assert(other.len <= std.math.maxInt(u32));

    return std.ascii.eqlIgnoreCase(name, other);
}

pub fn reconstructs_formatting(name: []const u8) bool {
    assert(no_reconstruct_elements.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return !name_listed(&no_reconstruct_elements, name);
}

fn name_listed(names: []const []const u8, name: []const u8) bool {
    assert(names.len <= std.math.maxInt(u32));
    assert(name.len <= std.math.maxInt(u32));

    for (names) |listed| {
        if (equals(listed, name)) return true;
    }

    return false;
}

test closes_implied {
    try std.testing.expect(closes_implied(&.{ .open = "li", .opening = "LI" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "div" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "details" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "dialog" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "figure" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "figcaption" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "hgroup" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "menu" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "search" }));
    try std.testing.expect(closes_implied(&.{ .open = "p", .opening = "summary" }));
    try std.testing.expect(closes_implied(&.{ .open = "tbody", .opening = "tfoot" }));
    try std.testing.expect(closes_implied(&.{ .open = "head", .opening = "body" }));
    try std.testing.expect(closes_implied(&.{ .open = "td", .opening = "tr" }));
    try std.testing.expect(closes_implied(&.{ .open = "nobr", .opening = "nobr" }));
    try std.testing.expect(!closes_implied(&.{ .open = "form", .opening = "form" }));
    try std.testing.expect(!closes_implied(&.{ .open = "li", .opening = "ul" }));
    try std.testing.expect(!closes_implied(&.{ .open = "p", .opening = "span" }));
    try std.testing.expect(!closes_implied(&.{ .open = "div", .opening = "div" }));
    try std.testing.expect(end_optional("li"));
    try std.testing.expect(end_optional("p"));
    try std.testing.expect(end_optional("rb"));
    try std.testing.expect(end_optional("rtc"));
    try std.testing.expect(end_optional("td"));
    try std.testing.expect(end_optional("body"));
    try std.testing.expect(!end_optional("div"));
    try std.testing.expect(!end_optional("span"));
    try std.testing.expect(!end_optional("a"));
    try std.testing.expect(end_optional_in("option", "span"));
    try std.testing.expect(!end_optional_in("li", "ruby"));
    try std.testing.expect(!end_optional_in("p", "datalist"));
    try std.testing.expect(is_scope_barrier(.default, "select"));
    try std.testing.expect(!is_scope_barrier(.formatting, "select"));
}

test is_void {
    try std.testing.expect(is_void("br"));
    try std.testing.expect(is_void("IMG"));
    try std.testing.expect(is_void("keygen"));
    try std.testing.expect(is_void("basefont"));
    try std.testing.expect(is_void("bgsound"));
    try std.testing.expect(!is_void("b"));
    try std.testing.expect(is_foreign_root("svg"));
    try std.testing.expect(!is_foreign_root("foreignobject"));
    try std.testing.expect(is_integration_point("foreignObject"));
    try std.testing.expect(!is_integration_point("math"));
}
