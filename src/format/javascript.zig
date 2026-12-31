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
            .policy = policy,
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
};

pub const Pair = struct {
    inner: Kind,
    parent: Kind,
};

pub const policy: brace.Policy = .{
    .angle_calls = false,
    .angle_spreads = false,
    .angle_objects = true,
    .angle_types = false,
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
    .body_settles = true,
    .body_parts = true,
    .body_words = &.{ "=>", "do", "else", "finally", "try" },
    .brace_continues = true,
    .brace_leads = false,
    .brace_levels = true,
    .brace_parts = false,
    .brace_spaces = true,
    .callee_marks = &.{ "?", "?." },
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
    .declaration_words = &.{"class"},
    .decorators = true,
    .empty_follows = &.{"finally"},
    .empty_semis = true,
    .empty_words = &.{ "else", "finally", "for", "if", "switch", "try" },
    .fill_reserve = 0,
    .follow_words = &.{ "catch", "else", "finally", "while" },
    .group_words = &.{"as"},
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
    .key_numbers = true,
    .key_quotes = true,
    .key_words = &.{"new"},
    .keyword_gaps = true,
    .lead_words = &.{"/*"},
    .list_groups = true,
    .list_leads = &.{ ",", "export", "import" },
    .list_spreads = true,
    .list_words = &.{ "export", "import" },
    .member_words = &.{"?."},
    .number_forms = true,
    .object_words = &.{ "case", "default", "delete", "in", "instanceof", "throw", "typeof" },
    .operand_words = &.{ "import", "super", "this" },
    .operator_words = &.{ "&&", "??", "||" },
    .parameter_words = &.{},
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
    .spread_owns = true,
    .spread_values = true,
    .tight_from_source = &.{
        "!",
        "*",
        "+",
        "++",
        "-",
        "--",
        "<",
        "<<",
        ">",
        "?",
        "~",
    },
    .string_quotes = true,
    .template_spans = true,
    .template_units = true,
    .ternary_colon = true,
    .ternary_levels = true,
    .ternary_parts = true,
    .test_joins = true,
    .type_leads = &.{},
    .type_words = &.{},
    .unary_words = &.{ "!", "++", "-", "--", "+", "~", "..." },
    .union_parts = true,
    .value_cap = 0,
    .value_words = &.{},
    .verbatim_words = &.{},
    .units = false,
    .width_lists = true,
    .wrap_words = &.{ "&", "<", "<<", ">", ">>", ">>>", "^", "|" },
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

    return false;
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
        .member_expression, .subscript_expression => true,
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

    return false;
}

fn chains(kind: Kind) brace.Chained {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .call_expression => .call,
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

    return false;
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

    return false;
}

fn indexes(child: Kind, kind: Kind, parent: Kind) brace.Indexed {
    assert(child.is_node());
    assert(kind.is_node());
    assert(parent.is_node());

    return .none;
}

fn initializers(kind: Kind) brace.Initializer {
    assert(kind.is_node());
    assert(kind != .error_node);

    return switch (kind) {
        .for_in_statement => .head_second,
        .for_statement => .head,
        .break_statement,
        .class_declaration,
        .continue_statement,
        .debugger_statement,
        .do_statement,
        .empty_statement,
        .export_statement,
        .expression_statement,
        .function_declaration,
        .generator_function_declaration,
        .if_statement,
        .import_statement,
        .labeled_statement,
        .return_statement,
        .statement_block,
        .switch_statement,
        .throw_statement,
        .try_statement,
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

fn callee_dropped(pair: Pair, heads: brace.Heads, first: bool) ?bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    if (pair.parent == .new_expression) {
        const linked = first and links(pair.inner);
        if (linked) return !heads.called;

        if (first) {
            if (pair.inner == .new_expression) return true;
            return constructed_dropped(pair.inner);
        }
    }

    if (pair.parent == .update_expression) return updated_dropped(pair.inner);
    if (pair.parent != .call_expression) return null;
    if (pair.inner == .class) return false;
    return literal(pair.inner) or valued(pair.inner);
}

pub fn constructed_dropped(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .identifier_node, .object, .template_string => true,
        else => literal(inner),
    };
}

fn drops(inner: Kind, parent: Kind, head: ?Kind, heads: brace.Heads, first: bool) bool {
    assert(inner.is_node());
    assert(parent.is_node());
    if (head) |held| assert(held.is_node());

    if (parent == .decorator) return heads.decorated;
    if (opens(inner)) return !headed(parent);

    const bodied = inner == .object and heads.bodied;
    if (bodied) return false;

    const stated = heads.statement and opened(inner);
    if (stated) return false;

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
        const operand = switch (pair.inner) {
            .arrow_function, .binary_expression, .ternary_expression => true,
            else => false,
        };

        if (operand) return false;
        return !opens(pair.inner);
    }

    if (pair.parent == .class_heritage) return heritage_dropped(pair.inner);

    if (pair.parent == .subscript_expression) {
        if (!first) return pair.inner != .sequence_expression;
    }

    switch (pair.parent) {
        .await_expression,
        .member_expression,
        .spread_element,
        .subscript_expression,
        .unary_expression,
        => return operand_dropped(pair),
        else => {},
    }

    return callee_dropped(pair, heads, first) orelse drops_dropped(pair.parent);
}

fn heritage_dropped(inner: Kind) bool {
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
    return literal(inner) or valued(inner);
}

pub fn drops_dropped(parent: Kind) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .arguments,
        .array,
        .arrow_function,
        .assignment_expression,
        .assignment_pattern,
        .augmented_assignment_expression,
        .computed_property_name,
        .export_statement,
        .field_definition,
        .for_in_statement,
        .for_statement,
        .jsx_expression,
        .object_assignment_pattern,
        .optional_parameter,
        .pair,
        .parenthesized_expression,
        .public_field_definition,
        .required_parameter,
        .return_statement,
        .sequence_expression,
        .switch_case,
        .template_substitution,
        .ternary_expression,
        .throw_statement,
        .variable_declarator,
        .yield_expression,
        => true,
        else => false,
    };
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

fn operand_dropped(pair: Pair) bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    const linked = switch (pair.parent) {
        .member_expression, .subscript_expression => true,
        else => false,
    };

    const numbered = pair.inner == .number_node and linked;

    if (valued(pair.inner)) return true;
    if (prefixed_dropped(pair)) return true;
    if (!literal(pair.inner)) return false;
    return !numbered;
}

pub fn prefixed_dropped(pair: Pair) bool {
    assert(pair.inner.is_node());
    assert(pair.parent.is_node());

    return switch (pair.inner) {
        .arrow_function => pair.parent == .spread_element,
        .await_expression => pair.parent == .await_expression,
        .unary_expression, .update_expression => {
            return pair.parent == .await_expression or pair.parent == .spread_element;
        },
        else => false,
    };
}

pub fn updated_dropped(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .identifier_node,
        .member_expression,
        .non_null_expression,
        .subscript_expression,
        => true,
        else => false,
    };
}

fn literal(inner: Kind) bool {
    assert(inner.is_node());
    assert(inner != .error_node);

    return switch (inner) {
        .array,
        .false,
        .meta_property,
        .null,
        .number_node,
        .regex_node,
        .string_node,
        .super,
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

    return false;
}

fn wraps(inner: Kind, parent: Kind, ancestor: ?Kind, first: bool) bool {
    assert(inner.is_node());
    assert(parent.is_node());
    if (ancestor) |held| assert(held.is_node());

    switch (inner) {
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
        .await_expression, .yield_expression => return wraps_awaited(parent, first),
        .assignment_expression, .augmented_assignment_expression => {
            return assigns(parent, ancestor);
        },
        .binary_expression => return parent == .spread_element,
        .sequence_expression => return sequences(parent, ancestor),
        .ternary_expression => return parent == .spread_element,
        .number_node => {
            if (!first) return false;

            return switch (parent) {
                .member_expression, .subscript_expression => true,
                else => false,
            };
        },
        else => return false,
    }
}

fn wraps_awaited(parent: Kind, first: bool) bool {
    assert(parent.is_node());
    assert(parent != .error_node);

    return switch (parent) {
        .binary_expression, .spread_element, .unary_expression => true,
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
        .expression_statement, .for_statement, .return_statement, .sequence_expression => true,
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

    if (parent == .sequence_expression) {
        const held = ancestor orelse return true;
        return held != .for_statement;
    }

    return true;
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

    return kind == .ternary_expression;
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

    return false;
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
        .assignment_expression,
        .augmented_assignment_expression,
        .binary_expression,
        .call_expression,
        .member_expression,
        .new_expression,
        .optional_chain,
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
        .pair_pattern => .pair,
        .rest_pattern => .rest,
        else => .none,
    };
}

fn prefixes(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return false;
}

fn queries(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .ternary_expression;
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

    switch (inner) {
        .unary_expression, .update_expression => {},
        else => return null,
    }

    if (parent == .unary_expression) return signs_doubled(&.{ .above = above, .held = held });
    if (parent != .binary_expression) return null;

    const relation = walk.eql(above, "in") or walk.eql(above, "instanceof");
    const tested = inner == .unary_expression and relation;
    return tested or (first and walk.eql(above, "**"));
}

fn parens(kind: Kind) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return kind == .parenthesized_expression;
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

    return switch (kind) {
        .class, .function_expression, .generator_function => parent == .export_statement,
        .class_declaration, .function_declaration, .generator_function_declaration => true,
        else => false,
    };
}

fn owes(kind: Kind, parent: Kind) bool {
    assert(kind.is_node());
    assert(parent.is_node());

    if (kind == .field_definition) return parent == .class_body;

    return switch (kind) {
        .break_statement,
        .continue_statement,
        .debugger_statement,
        .do_statement,
        .export_statement,
        .expression_statement,
        .import_statement,
        .lexical_declaration,
        .return_statement,
        .throw_statement,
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
