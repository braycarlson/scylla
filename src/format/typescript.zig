const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Diagnostic = @import("../syntax.zig").diagnostic.Diagnostic;
const FormatterError = @import("formatters.zig").FormatterError;
pub const Kind = @import("../syntax.zig").javascript.Kind;
const Options = @import("print.zig").Options;
const Span = @import("../stdx.zig").bounded.Span;
const Structure = @import("../syntax.zig").tree.Structure;
const Terminators = @import("mask.zig").Terminators;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const blank_packed = @import("blank_packed.zig");
const brace = @import("brace.zig");
const javascript = @import("javascript.zig");
const nested = @import("text.zig").nested;
const placement = @import("placement.zig");
const scan = @import("../text.zig").scan;
const signs_doubled = @import("text.zig").signs_doubled;
const tag = @import("tag.zig");
const walk = @import("walk.zig");

pub const Formatter = struct {
    inner: brace.Formatter,
    moved: Buffer,
    passed: Buffer,
    stream: Terminators,

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var inner = try brace.Formatter.init(gpa, .{
            .arena_bytes_max = capacity.scratch_bytes_max,
            .element_count_max = capacity.element_count_max,
        });

        errdefer inner.deinit(gpa);

        var moved = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer moved.deinit(gpa);

        var passed = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer passed.deinit(gpa);

        const stream = try Terminators.init(gpa, .{
            .element_count_max = capacity.element_count_max,
            .scratch_bytes_max = capacity.scratch_bytes_max,
        });

        return .{ .inner = inner, .moved = moved, .passed = passed, .stream = stream };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.stream.tokens.capacity() > 0);
        assert(formatter.stream.source.capacity() > 0);

        formatter.stream.deinit(gpa);
        formatter.passed.deinit(gpa);
        formatter.moved.deinit(gpa);
        formatter.inner.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn format(formatter: *Formatter, input: *const Input, out: *Buffer) FormatterError!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        if (broken(input)) return error.SourceInvalid;

        brace.terminated(
            Kind,
            input.tree,
            input.source,
            input.tokens,
            &rules,
            &formatter.stream,
        ) catch return error.OutputExhausted;

        const stream = &formatter.stream;

        const held: brace.Input = .{
            .added = &.{},
            .gives = &.{},
            .lists = &.{},
            .macros = &.{},
            .marks = stream.labels_slice(),
            .opaques = &.{},
            .options = input.options,
            .origin = &.{},
            .origins = &.{},
            .policy = if (input.tsx) tsx_policy else policy,
            .roles = stream.roles_slice(),
            .source = stream.source_slice(),
            .suppressed = stream.suppressed_slice(),
            .tokens = stream.tokens_slice(),
        };

        formatter.inner.format_settled(&held, stream, out) catch return error.OutputExhausted;

        if (std.mem.startsWith(u8, input.source, scan.byte_order_mark)) {
            out.splice(.empty, scan.byte_order_mark) catch return error.OutputExhausted;
        }

        assert(out.count() <= out.capacity());
    }

    pub fn placed(formatter: *Formatter, input: *const Input) FormatterError!placement.Placed {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        if (broken(input)) return error.SourceInvalid;

        const held = placement_input(input);

        const moved = placement.placed(&held, &formatter.stream, &formatter.moved) catch
            return error.OutputExhausted;

        if (!moved) return .{ .digest = 0, .moved = false, .text = input.source };

        return .{
            .digest = placement.digest(&held),
            .moved = true,
            .text = formatter.moved.const_slice(),
        };
    }

    pub fn take_output(formatter: *Formatter, out: *Buffer) FormatterError![]const u8 {
        assert(formatter.inner.unsettled);
        assert(out.count() <= out.capacity());

        formatter.passed.clear();

        formatter.passed.push(out.const_slice()) catch return error.OutputExhausted;

        out.clear();

        return formatter.passed.const_slice();
    }

    pub fn range(
        formatter: *Formatter,
        input: *const Input,
        lines: walk.LineRange,
        out: *Buffer,
    ) FormatterError!Span {
        assert(lines.first <= lines.last);
        assert(input.tokens.len == input.raw.len);

        try formatter.format(input, out);

        return brace.span_of(out.const_slice(), lines) orelse error.SourceInvalid;
    }
};

pub const Input = struct {
    options: Options,
    outcome: Structure,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    tsx: bool,
};

const Pair = struct {
    inner: Kind,
    parent: Kind,
};

pub const policy: brace.Policy = .{
    .angle_calls = true,
    .angle_spreads = true,
    .angle_objects = true,
    .angle_types = true,
    .arrow_bodies = true,
    .arrow_commas = false,
    .arrow_parens = true,
    .assign_groups = true,
    .assign_lines = true,
    .assign_values = true,
    .chain_simples = true,
    .chain_groups = true,
    .binary_lines = true,
    .binary_parts = true,
    .binder_words = &.{ "const", "let", "var" },
    .body_owns = true,
    .body_settles = false,
    .body_parts = true,
    .body_words = &.{ "=>", "do", "else", "finally", "try" },
    .brace_continues = true,
    .brace_leads = false,
    .brace_levels = true,
    .brace_parts = false,
    .brace_spaces = true,
    .callee_marks = &.{ "!", "?", "?." },
    .callee_words = &.{ "function", "import", "super", "this" },
    .clause_heads = &.{"if"},
    .clause_lines = true,
    .clause_words = &.{ "case", "default" },
    .colon_continues = true,
    .comma_continues = true,
    .comma_adds = true,
    .comma_drops = true,
    .comma_joins = true,
    .comment_opens = true,
    .comment_spaces = true,
    .comment_suffix = true,
    .compose_parts = true,
    .construct_words = &.{"new"},
    .continue_words = &.{ "|", "&" },
    .declare_lines = true,
    .declaration_words = &.{ "class", "enum", "global", "interface", "module", "namespace" },
    .decorators = true,
    .empty_follows = &.{"finally"},
    .empty_semis = true,
    .empty_words = &.{ "else", "finally", "for", "if", "switch", "try" },
    .fill_reserve = 0,
    .follow_words = &.{ "catch", "else", "finally", "while" },
    .group_words = &.{ "as", "asserts", "unique" },
    .head_stops = &.{ "catch", "do", "else", "finally", "try" },
    .header_lines = true,
    .header_parens = true,
    .header_words = &.{ "catch", "for", "if", "switch", "while", "with" },
    .heritage_parts = true,
    .hole_spaces = true,
    .hug_lasts = true,
    .hug_soles = true,
    .inline_comments = true,
    .inline_layout = true,
    .key_numbers = false,
    .key_quotes = true,
    .key_words = &.{"new"},
    .keyword_gaps = true,
    .lead_words = &.{"/*"},
    .list_groups = true,
    .list_leads = &.{ ",", "export", "import", "type" },
    .list_spreads = true,
    .list_words = &.{ "export", "import" },
    .member_words = &.{"?."},
    .number_forms = true,
    .object_words = &.{ "case", "default", "delete", "in", "instanceof", "throw", "typeof" },
    .operand_words = &.{ "import", "super", "this" },
    .operator_words = &.{ "&&", "??", "||" },
    .parameter_words = &.{ "override", "private", "protected", "public", "readonly" },
    .prefix_words = &.{ "...", "@" },
    .printed_gaps = true,
    .regex_flags = true,
    .sequence_lines = true,
    .sequence_stops = &.{
        "abstract",
        "class",
        "declare",
        "enum",
        "export",
        "function",
        "import",
        "interface",
        "module",
        "namespace",
        "type",
    },
    .return_parens = true,
    .rest_binds = true,
    .slice_colons = false,
    .source_gaps = false,
    .source_values = &.{},
    .spaced_words = &.{},
    .spread_blanks = true,
    .spread_owns = false,
    .spread_values = true,
    .tight_from_source = &.{ "!", "*", "+", "++", "-", "--", "<", "<<", ">", "?", "~" },
    .string_quotes = true,
    .template_spans = true,
    .template_units = true,
    .ternary_colon = true,
    .ternary_levels = true,
    .ternary_parts = true,
    .test_joins = true,
    .type_leads = &.{ "abstract", "declare", "export" },
    .type_words = &.{ "interface", "type" },
    .unary_words = &.{ "!", "++", "-", "--", "+", "~", "..." },
    .union_parts = true,
    .value_cap = 0,
    .value_words = &.{"enum"},
    .verbatim_words = &.{},
    .units = false,
    .width_lists = true,
    .wrap_words = &.{ "<<", ">>", ">>>", "^" },
};

const tsx_policy: brace.Policy = tsx: {
    var held = policy;

    held.arrow_commas = true;

    break :tsx held;
};

const rules: brace.RulesType(Kind) = .{
    .angles = angles,
    .arrows = arrows,
    .assignments = assignments,
    .bodiless = bodiless,
    .bodies = bodies,
    .braced = braced,
    .branches = branches,
    .calls = calls,
    .cases = cases,
    .casts = casts,
    .chains = chains,
    .defaults = defaults,
    .denies = denies,
    .drops = drops,
    .holes = holes,
    .imports = imports,
    .indexes = indexes,
    .initializers = initializers,
    .invokes = invokes,
    .jsx = jsx,
    .jsx_wraps = jsx_wraps,
    .jumps = jumps,
    .labels = labels,
    .leads = opened,
    .links = links,
    .lists = lists,
    .members = members,
    .mixes = mixes,
    .names = names,
    .nests = nests,
    .opens = opens,
    .operators = operators,
    .owes = owes,
    .packs = packs,
    .parameters = parameters,
    .parens = parens,
    .passes = passes,
    .patterns = patterns,
    .prefixes = prefixes,
    .queries = queries,
    .signs = signs,
    .soles = soles,
    .statements = statements,
    .tests = tests,
    .unaries = unaries,
    .updates = updates,
    .wraps = wraps,
};

fn placement_input(input: *const Input) placement.Input {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    return .{
        .line_width = input.options.line_width,
        .source = input.source,
        .tokens = input.tokens,
        .tree = input.tree,
    };
}

pub fn holds(input: *const Input, placed: *const placement.Placed) bool {
    assert(input.tokens.len == input.raw.len);
    assert(placed.text.len == input.source.len);

    if (broken(input)) return false;

    const held = placement_input(input);
    return placement.digest(&held) == placed.digest;
}

fn broken(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    if (input.outcome != .complete) return true;
    if (Diagnostic.syntax_error_first(input.tree.diagnostic_slice()) != null) return true;

    for (input.raw) |kind| {
        if (kind == .error_token) return true;
    }

    for (input.tree.slice()) |node| {
        if (node.kind == .error_node) return true;
    }

    if (broken_unclosed(input)) return true;
    return !brace.balanced(input.source, input.tokens);
}

fn broken_unclosed(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    for (input.raw, 0..) |kind, index| {
        if (content(kind)) continue;

        const token = input.tokens[index..][0..1];
        if (!brace.closed(input.source, token, .{ .nests = false, .raw = false })) return true;
    }

    return false;
}

fn content(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .jsx_chars, .jsx_entity, .template_chars => true,
        else => false,
    };

    if (result) assert(!kind.is_trivia());

    return result;
}

fn assignments(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .assignment_expression, .augmented_assignment_expression => true,
        else => false,
    };
}

fn angles(holder: Kind, above: Kind) bool {
    assert(holder.is_node());
    assert(above.is_node());

    return switch (holder) {
        .extends_clause, .type_assertion, .type_query => true,
        .generic_type => above == .extends_type_clause or above == .implements_clause,
        .instantiation_expression => above == .type_query,
        else => false,
    };
}

fn arrows(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .arrow_function;
}

fn bodies(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .arrow_function;
}

fn calls(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .new_expression;
}

fn invokes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .call_expression;
}

fn jumps(inner: Kind, parent: Kind) bool {
    assert(inner.is_node());
    assert(parent.is_node());

    if (parent == .yield_expression) {
        return inner != .jsx_element and inner != .jsx_self_closing_element;
    }

    if (parent != .return_statement) {
        if (parent != .throw_statement) return false;
    }

    return switch (inner) {
        .binary_expression, .jsx_element, .jsx_self_closing_element, .sequence_expression => false,
        else => true,
    };
}

fn links(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .member_expression, .non_null_expression, .subscript_expression => true,
        else => false,
    };
}

fn parameters(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .formal_parameters;
}

fn cases(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .switch_case;
}

fn casts(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return casting(kind);
}

fn chains(kind: Kind) brace.Chained {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .call_expression => .call,
        .instantiation_expression, .non_null_expression => .postfix,
        .member_expression => .member,
        .optional_chain => .optional,
        .subscript_expression => .subscript,
        .template_string => .template,
        else => .none,
    };
}

fn defaults(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .type_assertion;
}

fn holes(kind: Kind) brace.Holed {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .template_substitution => .hole,
        .arguments, .array, .object, .template_string, .yield_expression => .listed,
        else => .plain,
    };
}

fn imports(query: Kind, head: Kind) bool {
    assert(query.is_node());
    assert(head.is_node());

    if (query != .type_query) return false;
    return head == .import_node or head == .import_type;
}

fn indexes(child: Kind, kind: Kind, parent: Kind) brace.Indexed {
    assert(child.is_node());
    assert(kind.is_node());
    assert(parent.is_node());

    if (kind != .index_signature) return .none;
    if (child == .mapped_type_clause) return .none;
    return if (parent == .class_body) .classed else .member;
}

fn initializers(kind: Kind) brace.Initializer {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .for_in_statement => .head_second,
        .for_statement => .head,
        .abstract_class_declaration,
        .ambient_declaration,
        .break_statement,
        .class_declaration,
        .continue_statement,
        .debugger_statement,
        .do_statement,
        .empty_statement,
        .enum_declaration,
        .export_statement,
        .expression_statement,
        .function_declaration,
        .function_signature,
        .generator_function_declaration,
        .if_statement,
        .import_alias,
        .import_statement,
        .interface_declaration,
        .internal_module,
        .labeled_statement,
        .module,
        .return_statement,
        .statement_block,
        .switch_statement,
        .throw_statement,
        .try_statement,
        .type_alias_declaration,
        .while_statement,
        .with_statement,
        => .statement,
        else => .none,
    };
}

fn braced(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return parent == .arrow_function;
}

fn drops(inner: Kind, parent: Kind, head: ?Kind, heads: brace.Heads, first: bool) bool {
    assert(inner.is_node());
    assert(parent.is_node());
    if (head) |held| assert(held.is_node());

    if (parent == .decorator) return heads.decorated;
    if (opens(inner)) return !headed(parent);

    if (typed_inner(inner)) {
        const pair: Pair = .{ .inner = inner, .parent = parent };
        return typed_dropped(pair, first, heads);
    }

    const object_bodied = inner == .object and heads.bodied;
    if (object_bodied) return false;

    const statement_opened = heads.statement and opened(inner);
    if (statement_opened) return false;

    switch (inner) {
        .arrow_function => {
            if (parent == .ternary_expression) {
                if (first) return false;
            }
        },
        .assignment_expression, .augmented_assignment_expression => {
            return assign_dropped(parent, head, first);
        },
        .sequence_expression => return sequence_dropped(parent),
        .ternary_expression => {
            if (parent == .arrow_function) return true;
            if (parent == .ternary_expression) return !first;
        },
        else => {},
    }

    return drops_parent(.{ .inner = inner, .parent = parent }, head, heads, first);
}

fn drops_parent(pair: Pair, head: ?Kind, heads: brace.Heads, first: bool) bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());
    if (head) |held| assert(held.is_node());

    if (pair.parent == .expression_statement) {
        if (pair.inner == .string_node) return false;
        if (pair.inner == .arrow_function) return true;
        return heads.plain or called(head);
    }

    if (pair.parent == .binary_expression) {
        const shaped = switch (pair.inner) {
            .arrow_function, .binary_expression, .ternary_expression => true,
            else => false,
        };

        return !shaped and !opens(pair.inner);
    }

    if (pair.parent == .non_null_expression) {
        if (pair.inner == .non_null_expression) return true;
        return littered_node(pair.inner) or literal(pair.inner) or valued(pair.inner);
    }

    if (pair.parent == .extends_clause) return heritage_dropped(pair.inner, heads);

    if (pair.parent == .subscript_expression) {
        if (!first) return pair.inner != .sequence_expression;
    }

    if (callee_dropped(pair, heads, first)) |result| return result;

    switch (pair.parent) {
        .await_expression,
        .member_expression,
        .spread_element,
        .subscript_expression,
        .unary_expression,
        => return operand_dropped(pair),
        else => {},
    }

    if (pair.parent == .type_assertion) return assertion_dropped(pair);
    if (cast_chain_dropped(pair, head, heads, first)) |result| return result;
    if (standalone_dropped(pair, first)) |result| return result;
    return javascript.drops_dropped(pair.parent);
}

fn heritage_dropped(inner: Kind, heads: brace.Heads) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    const kept = switch (inner) {
        .class,
        .function_expression,
        .generator_function,
        .new_expression,
        .object,
        => true,
        else => false,
    };

    if (kept) return false;
    if (heads.braced) return false;
    if (inner == .instantiation_expression) return !heads.followed;
    return literal(inner) or littered_node(inner) or valued(inner);
}

fn assign_dropped(parent: Kind, head: ?Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);
    if (head) |held| assert(held.is_node());

    const chained = switch (parent) {
        .assignment_expression, .augmented_assignment_expression => !first,
        .computed_property_name => true,
        else => false,
    };

    if (chained) return true;
    if (parent != .expression_statement) return false;

    const held = head orelse return true;

    assert(held.is_node());

    return switch (held) {
        .object_pattern, .object_assignment_pattern => false,
        else => true,
    };
}

fn callee_dropped(pair: Pair, heads: brace.Heads, first: bool) ?bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    if (pair.parent == .new_expression) {
        const linked = first and links(pair.inner);
        if (linked) return !heads.called;

        if (first) {
            if (pair.inner == .new_expression) return true;
            return littered_node(pair.inner) or javascript.constructed_dropped(pair.inner);
        }
    }

    if (pair.parent == .update_expression) return javascript.updated_dropped(pair.inner);
    if (pair.parent != .call_expression) return null;
    if (pair.inner == .class) return false;
    return littered_node(pair.inner) or literal(pair.inner) or valued(pair.inner);
}

fn standalone_dropped(pair: Pair, first: bool) ?bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    if (pair.parent == .yield_expression) return true;

    if (first) {
        if (casting(pair.parent)) return signed(pair.inner) or operand_dropped(pair);
    }

    if (pair.parent == .enum_assignment) return pair.inner != .sequence_expression;
    return null;
}

fn assertion_dropped(pair: Pair) bool {
    assert(pair.inner.is_node());
    assert(pair.parent == .type_assertion);

    if (pair.inner == .type_assertion) return false;
    if (pair.inner == .await_expression) return true;
    return signed(pair.inner) or operand_dropped(pair);
}

fn signed(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return inner == .unary_expression or inner == .update_expression;
}

fn operand_dropped(pair: Pair) bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    const linked = pair.parent == .member_expression or pair.parent == .subscript_expression;
    const numbered = pair.inner == .number_node and linked;
    const literate = literal(pair.inner) or littered_node(pair.inner);
    const littered = literate and !numbered;

    if (valued(pair.inner)) return true;
    if (littered) return true;
    if (javascript.prefixed_dropped(.{ .inner = pair.inner, .parent = pair.parent })) return true;
    return pair.inner == .non_null_expression;
}

fn typed_dropped(pair: Pair, first: bool, heads: brace.Heads) bool {
    assert(typed_inner(pair.inner));
    assert(pair.parent.is_node());

    const listed = pair.parent == .union_type or pair.parent == .intersection_type;
    const operated = typed_operated(pair.parent, first);

    return switch (pair.inner) {
        .conditional_type => {
            const branched = pair.parent != .conditional_type or heads.branch;
            return branched and !listed and !operated and pair.parent != .infer_type;
        },
        .constructor_type, .function_type => {
            const tested = pair.parent == .conditional_type and first;
            return !tested and !listed and !operated;
        },
        .index_type_query, .readonly_type => !operated,
        .infer_type => {
            const extended = pair.parent == .conditional_type and !first;
            return extended or typed_loose(pair.parent);
        },
        .intersection_type, .union_type => !listed and !operated,
        .predefined_type => heads.single or !operated,
        .type_query => {
            const indexed = pair.parent == .lookup_type and first;
            return pair.parent != .array_type and !indexed;
        },
        else => true,
    };
}

fn typed_operated(parent: Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .array_type, .index_type_query, .optional_type, .readonly_type, .rest_type => true,
        .lookup_type => first,
        else => false,
    };
}

fn littered_node(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .number_node, .regex_node, .string_node => true,
        else => false,
    };
}

fn literal(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .false,
        .null,
        .number,
        .regex,
        .string,
        .this,
        .true,
        .undefined,
        => true,
        else => false,
    };
}

fn valued(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .array,
        .call_expression,
        .class,
        .function_expression,
        .generator_function,
        .identifier_node,
        .member_expression,
        .new_expression,
        .object,
        .parenthesized_expression,
        .subscript_expression,
        .template_string,
        => true,
        else => false,
    };
}

fn cast_chain_dropped(pair: Pair, head: ?Kind, heads: brace.Heads, first: bool) ?bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    if (!first) return null;
    if (!casting(pair.parent)) return null;
    if (!casting(pair.inner)) return null;
    if (head) |held| assert(held.is_node());

    const object_headed = if (head) |held| held == .object else false;
    if (!object_headed) return true;
    return !(heads.statement or heads.bodied);
}

fn casting(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .as_expression, .satisfies_expression => true,
        else => false,
    };
}

fn called(head: ?Kind) bool {
    if (head) |held| assert(held.is_node());

    const held = head orelse return false;

    assert(held.is_node());
    assert(held != .error_node);

    return switch (held) {
        .arrow_function, .class, .function_expression, .generator_function => true,
        else => false,
    };
}

fn soles(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .union_type or kind == .intersection_type;
}

fn cast_wraps(parent: Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    switch (parent) {
        .call_expression,
        .member_expression,
        .new_expression,
        .non_null_expression,
        .subscript_expression,
        => return first,
        else => {},
    }

    if (first) {
        switch (parent) {
            .assignment_expression,
            .assignment_pattern,
            .augmented_assignment_expression,
            .object_assignment_pattern,
            => return true,
            else => {},
        }
    }

    return switch (parent) {
        .await_expression,
        .binary_expression,
        .spread_element,
        .ternary_expression,
        .unary_expression,
        => true,
        else => false,
    };
}

fn assertion_wraps(parent: Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    const wrapped = switch (parent) {
        .as_expression,
        .await_expression,
        .satisfies_expression,
        .spread_element,
        .unary_expression,
        => true,
        else => false,
    };

    if (wrapped) return true;
    if (!first) return false;

    return switch (parent) {
        .call_expression,
        .member_expression,
        .new_expression,
        .non_null_expression,
        .subscript_expression,
        => true,
        else => false,
    };
}

fn rest_wraps(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .conditional_type,
        .constructor_type,
        .function_type,
        .index_type_query,
        .intersection_type,
        .readonly_type,
        .union_type,
        => true,
        else => false,
    };
}

fn wraps(inner: Kind, parent: Kind, ancestor: ?Kind, first: bool) bool {
    assert(inner.is_node());
    assert(parent.is_node());
    if (ancestor) |held| assert(held.is_node());

    const arrowed = if (ancestor) |held| held == .arrow_function else false;

    if (parent == .rest_type) return rest_wraps(inner);

    switch (inner) {
        .constructor_type, .function_type => {
            if (parent == .type_annotation) return arrowed;
        },
        .arrow_function, .function_expression, .generator_function => {
            if (!first) return false;

            return switch (parent) {
                .call_expression, .new_expression => true,
                .member_expression, .subscript_expression, .ternary_expression => {
                    return inner == .arrow_function;
                },
                else => false,
            };
        },
        .object => {
            if (casting(parent)) {
                if (arrowed) return first;
            }
        },
        .type_assertion => {
            if (parent == .type_assertion) return true;
            return assertion_wraps(parent, first);
        },
        .intersection_type => return parent == .union_type,
        .as_expression, .satisfies_expression => return cast_wraps(parent, first),
        else => {},
    }

    return wraps_value(.{ .inner = inner, .parent = parent }, ancestor, first);
}

fn wraps_value(pair: Pair, ancestor: ?Kind, first: bool) bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());
    if (ancestor) |held| assert(held.is_node());

    switch (pair.inner) {
        .binary_expression => {
            return pair.parent == .spread_element or (first and casting(pair.parent));
        },
        .await_expression, .yield_expression => return wraps_awaited(pair.parent, first),
        .assignment_expression, .augmented_assignment_expression => {
            return assigns(pair.parent, ancestor);
        },
        .sequence_expression => return sequences(pair.parent, ancestor),
        .type_query => {
            if (pair.parent == .lookup_type) return first;
        },
        .ternary_expression => return pair.parent == .spread_element,
        else => {},
    }

    return false;
}

fn wraps_awaited(parent: Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .binary_expression,
        .unary_expression,
        .spread_element,
        .as_expression,
        .satisfies_expression,
        => true,
        .ternary_expression => first,
        else => false,
    };
}

fn opened(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .class, .function_expression, .generator_function, .object => true,
        else => false,
    };
}

fn sequence_dropped(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    if (sequenced(parent)) return true;
    return parent == .parenthesized_expression;
}

fn sequenced(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .expression_statement,
        .for_statement,
        .return_statement,
        .sequence_expression,
        => true,
        else => false,
    };
}

fn sequences(parent: Kind, ancestor: ?Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);
    if (ancestor) |held| assert(held.is_node());

    if (parent == .parenthesized_expression) return headed(ancestor);

    return switch (parent) {
        .arrow_function,
        .expression_statement,
        .for_statement,
        .return_statement,
        .sequence_expression,
        => false,
        else => true,
    };
}

fn assigns(parent: Kind, ancestor: ?Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);
    if (ancestor) |held| assert(held.is_node());

    if (parent == .parenthesized_expression) return headed(ancestor);

    switch (parent) {
        .assignment_expression,
        .augmented_assignment_expression,
        .computed_property_name,
        .expression_statement,
        .for_statement,
        => return false,
        else => {},
    }

    if (parent != .sequence_expression) return true;

    const held = ancestor orelse return true;
    return held != .for_statement;
}

fn headed(ancestor: ?Kind) bool {
    if (ancestor) |held| assert(held.is_node());

    const held = ancestor orelse return false;

    assert(held.is_node());
    assert(held != .error_node);

    return switch (held) {
        .do_statement,
        .if_statement,
        .switch_statement,
        .while_statement,
        .with_statement,
        => true,
        else => false,
    };
}

fn tests(inner: Kind, above: Kind) ?bool {
    assert(inner.is_node());
    assert(above.is_node());

    switch (inner) {
        .assignment_expression, .augmented_assignment_expression => {},
        else => return null,
    }

    return switch (above) {
        .for_statement => true,
        .sequence_expression => false,
        else => null,
    };
}

fn branches(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .conditional_type, .ternary_expression => true,
        else => false,
    };
}

fn statements(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .expression_statement;
}

fn labels(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .labeled_statement;
}

fn members(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .class_body,
        .class_static_block,
        .for_in_statement,
        .for_statement,
        .if_statement,
        .interface_body,
        .labeled_statement,
        .object_type,
        .program,
        .statement_block,
        .switch_body,
        .switch_case,
        .switch_default,
        .while_statement,
        => true,
        else => false,
    };
}

fn lists(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .object_type;
}

fn unaries(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .unary_expression;
}

fn updates(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .update_expression;
}

fn mixes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .binary_expression;
}

fn passes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .as_expression,
        .assignment_expression,
        .augmented_assignment_expression,
        .binary_expression,
        .call_expression,
        .member_expression,
        .new_expression,
        .non_null_expression,
        .optional_chain,
        .satisfies_expression,
        .sequence_expression,
        .subscript_expression,
        .template_string,
        .ternary_expression,
        .update_expression,
        => true,
        else => false,
    };
}

fn patterns(kind: Kind) brace.Patterned {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .array, .object, .pair, .spread_element => .container,
        .array_pattern => .array,
        .assignment_expression, .for_in_statement => .assigned,
        .assignment_pattern => .defaulted,
        .catch_clause => .caught,
        .formal_parameters => .parameters,
        .object_pattern => .object,
        .optional_parameter, .required_parameter => .parameter,
        .pair_pattern => .pair,
        .rest_pattern => .rest,
        else => .none,
    };
}

fn prefixes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .readonly_type;
}

fn queries(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .conditional_type, .ternary_expression => true,
        else => false,
    };
}

fn nests(above: []const u8, held: []const u8, right: bool) bool {
    assert(above.len > 0);
    assert(held.len > 0);

    return nested(&.{ .above = above, .held = held }, right);
}

fn signs(inner: Kind, parent: Kind, held: []const u8, above: []const u8, first: bool) ?bool {
    assert(inner.is_node());
    assert(parent.is_node());
    assert(held.len <= std.math.maxInt(u32));
    assert(above.len <= std.math.maxInt(u32));

    const powered = first and walk.eql(above, "**");

    if (parent == .binary_expression) {
        if (inner == .instantiation_expression) return first and angle_follows(above);
        if (inner == .type_assertion) return powered or walk.eql(above, "<<");
    }

    switch (inner) {
        .unary_expression, .update_expression => {},
        else => return null,
    }

    if (parent == .unary_expression) return signs_doubled(&.{ .above = above, .held = held });
    if (parent != .binary_expression) return null;

    const relation = walk.eql(above, "in") or walk.eql(above, "instanceof");
    const tested = inner == .unary_expression and relation;
    return tested or powered;
}

fn angle_follows(operator: []const u8) bool {
    const followers = [_][]const u8{ "+", "-", "<", ">", ">=", ">>", ">>>" };

    assert(operator.len > 0);
    assert(operator.len <= std.math.maxInt(u32));

    for (followers) |follower| {
        if (walk.eql(operator, follower)) return true;
    }

    return false;
}

fn parens(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .parenthesized_expression, .parenthesized_type => true,
        else => false,
    };
}

fn typed_inner(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .array_type,
        .conditional_type,
        .constructor_type,
        .function_type,
        .generic_type,
        .import_type,
        .index_type_query,
        .infer_type,
        .intersection_type,
        .literal_type,
        .lookup_type,
        .nested_type_identifier,
        .object_type,
        .optional_type,
        .predefined_type,
        .readonly_type,
        .rest_type,
        .template_literal_type,
        .this_type,
        .tuple_type,
        .type_identifier,
        .type_query,
        .union_type,
        => true,
        else => false,
    };
}

fn typed_loose(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .adding_type_annotation,
        .as_expression,
        .constraint,
        .default_type,
        .function_type,
        .omitting_type_annotation,
        .opting_type_annotation,
        .satisfies_expression,
        .type_alias_declaration,
        .type_annotation,
        .type_arguments,
        .type_predicate,
        .type_predicate_annotation,
        => true,
        else => false,
    };
}

fn names(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .identifier_node,
        .private_property_identifier,
        .property_identifier,
        .shorthand_property_identifier,
        .shorthand_property_identifier_pattern,
        .statement_identifier,
        .type_identifier,
        => true,
        else => false,
    };
}

fn jsx(kind: Kind) tag.Jsx {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .jsx_attribute => .attribute,
        .jsx_closing_element => .closing,
        .jsx_element => .element,
        .jsx_expression => .expression,
        .jsx_opening_element => .opening,
        .jsx_self_closing_element => .self_closing,
        .jsx_text => .text,
        else => .none,
    };
}

fn jsx_wraps(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .arguments, .array, .expression_statement => false,
        else => true,
    };
}

fn opens(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .jsx_element, .jsx_self_closing_element => true,
        else => false,
    };
}

fn operators(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .arrow_function,
        .assignment_expression,
        .augmented_assignment_expression,
        .binary_expression,
        .variable_declarator,
        => true,
        else => false,
    };
}

fn bodiless(kind: Kind) bool {
    assert(kind.is_node());

    return kind == .module;
}

fn denies(kind: Kind, parent: Kind) bool {
    assert(kind.is_node());
    assert(parent.is_node());

    if (kind == .statement_block) return parent == .ambient_declaration;

    switch (kind) {
        .class, .function_expression, .generator_function => {
            return parent == .export_statement;
        },
        else => {},
    }

    return switch (kind) {
        .abstract_class_declaration,
        .class_declaration,
        .enum_declaration,
        .function_declaration,
        .generator_function_declaration,
        .interface_declaration,
        .internal_module,
        .module,
        => true,
        else => false,
    };
}

fn owes(kind: Kind, parent: Kind) bool {
    assert(kind.is_node());
    assert(parent.is_node());

    switch (kind) {
        .abstract_method_signature,
        .call_signature,
        .construct_signature,
        .index_signature,
        .method_signature,
        .property_signature,
        .public_field_definition,
        => {
            return switch (parent) {
                .class_body, .interface_body, .object_type => true,
                else => false,
            };
        },
        else => {},
    }

    return switch (kind) {
        .break_statement,
        .continue_statement,
        .debugger_statement,
        .do_statement,
        .export_statement,
        .expression_statement,
        .function_signature,
        .import_statement,
        .lexical_declaration,
        .return_statement,
        .throw_statement,
        .type_alias_declaration,
        .variable_declaration,
        => true,
        else => false,
    };
}

fn packs(kind: Kind) blank_packed.Packed {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .decorator => .decorator,
        .else_clause => .alternative,
        .for_statement => .header,
        .intersection_type, .union_type => .operator,
        else => .none,
    };
}
