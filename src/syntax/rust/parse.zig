const std = @import("std");
const Checkpoint = @import("../tree.zig").Checkpoint;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
pub const Edition = @import("edition.zig").Edition;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const delimiter = @import("delimiter.zig");
const expression = @import("expression.zig");
const literal = @import("literal.zig");
const lookahead = @import("lookahead.zig");
const parse_patterns = @import("parse_patterns.zig");
const state_module = @import("parse_state.zig");
const Advance = state_module.Advance;
const Arm = state_module.Arm;
const Attributes = state_module.Attributes;
const BareArgument = state_module.BareArgument;
const BareFunction = state_module.BareFunction;
const Block = state_module.Block;
const BlockExpression = state_module.BlockExpression;
const BlockStatement = state_module.BlockStatement;
const BoundLifetimes = state_module.BoundLifetimes;
const BoundModifiers = state_module.BoundModifiers;
const Builtin = state_module.Builtin;
const Cast = state_module.Cast;
const ChainSite = state_module.ChainSite;
const Closure = state_module.Closure;
const ConstBlockItem = state_module.ConstBlockItem;
const ConstantArgument = state_module.ConstantArgument;
const Cursor = lookahead.Cursor;
const Delegation = state_module.Delegation;
const EnumItem = state_module.EnumItem;
const EnumVariant = state_module.EnumVariant;
const Events = EventsType(Kind);
const Expression = state_module.Expression;
const ExternCrate = state_module.ExternCrate;
const Field = state_module.Field;
const Fields = state_module.Fields;
const File = state_module.File;
const Finished = state_module.Finished;
const ForeignMod = state_module.ForeignMod;
const Frame = expression.Frame;
const Function = state_module.Function;
const GenericArgument = state_module.GenericArgument;
const GenericArguments = state_module.GenericArguments;
const GenericParameter = state_module.GenericParameter;
const Generics = state_module.Generics;
const IfExpression = state_module.IfExpression;
const ImplItem = state_module.ImplItem;
const Item = state_module.Item;
const Items = state_module.Items;
const Jump = state_module.Jump;
const LetOperand = state_module.LetOperand;
const Local = state_module.Local;
const MacroItem = state_module.MacroItem;
const MatchExpression = state_module.MatchExpression;
const MemberList = state_module.MemberList;
const MethodCall = state_module.MethodCall;
const ModItem = state_module.ModItem;
const Operator = state_module.Operator;
const Parameter = state_module.Parameter;
const Parameters = state_module.Parameters;
const ParenthesizedArguments = state_module.ParenthesizedArguments;
const Path = state_module.Path;
const PathOperand = state_module.PathOperand;
const PathSegments = state_module.PathSegments;
const PathStyle = state_module.PathStyle;
const Predicate = state_module.Predicate;
const Progress = state_module.Progress;
const QualifiedPath = state_module.QualifiedPath;
const Receiver = state_module.Receiver;
const RecordKinds = state_module.RecordKinds;
const Resumed = state_module.Resumed;
const Signature = state_module.Signature;
const Statement = state_module.Statement;
const StaticItem = state_module.StaticItem;
const Step = state_module.Step;
const StructField = state_module.StructField;
const StructItem = state_module.StructItem;
const Task = state_module.Task;
const TraitItem = state_module.TraitItem;
const Tree = TreeType(Kind);
const TypeAlias = state_module.TypeAlias;
const TypeBounds = state_module.TypeBounds;
const TypeBracketed = state_module.TypeBracketed;
const TypeOf = state_module.TypeOf;
const TypePath = state_module.TypePath;
const TypeTuple = state_module.TypeTuple;
const UseGroup = state_module.UseGroup;
const UseItem = state_module.UseItem;
const UseTree = state_module.UseTree;
const Value = state_module.Value;
const Variant = expression.Variant;
const Visibility = state_module.Visibility;
const WhereClause = state_module.WhereClause;
const assert = std.debug.assert;
const block_kind_of = lookahead.block_kind_of;
const exponent_of = lookahead.exponent_of;
const fields_of = state_module.fields_of;
const frame_allow_let = state_module.frame_allow_let;
const frame_chained = state_module.frame_chained;
const frame_constant = state_module.frame_constant;
const frame_statement = state_module.frame_statement;
const frame_structures = state_module.frame_structures;
const group_close_kind = lookahead.group_close_kind;
const group_kind = lookahead.group_kind;
const index_none = state_module.index_none;
const inner_documented = lookahead.inner_documented;
const is_block_like = lookahead.is_block_like;
const is_layout = lookahead.is_layout;
const is_name = lookahead.is_name;
const is_plus = lookahead.is_plus;
const is_reserved = lookahead.is_reserved;
const is_segment = lookahead.is_segment;
const item_iteration_max = state_module.item_iteration_max;
const kind_first_of = lookahead.kind_first_of;
const lookahead_max = state_module.lookahead_max;
const machine_step_max = state_module.machine_step_max;
const macro_item_of = state_module.macro_item_of;
const nest_depth_max = state_module.nest_depth_max;
const opens_a_bound = lookahead.opens_a_bound;
const opens_a_labelled = lookahead.opens_a_labelled;
const opens_a_type = lookahead.opens_a_type;
const opens_an_item = lookahead.opens_an_item;
const operands_owed = lookahead.operands_owed;
const outer_documented = lookahead.outer_documented;
const parameter_prefix_max = state_module.parameter_prefix_max;
const resume_count_max = state_module.resume_count_max;
const signature_qualifier_max = lookahead.signature_qualifier_max;
const split_of = lookahead.split_of;
const static_item_of = state_module.static_item_of;
const struct_item_of = state_module.struct_item_of;
const task_count_max = state_module.task_count_max;
const trivia_invalid = lookahead.trivia_invalid;
const unattached_after_doc = lookahead.unattached_after_doc;

pub const Parser = struct {
    attributed: u32,
    bounds_plural: bool,
    doc_pending: u32,
    edition: Edition,
    events: *Events,
    fault_position: u32,
    finished: Finished,
    frame_count: u32,
    frames: [expression.depth_max]Frame,
    nesting: u32,
    outcome: Structure,
    pattern_alternated: bool,
    pattern_guarded_end: u32,
    pattern_guarded_start: u32,
    pattern_never_position: u32,
    pattern_range_start: u32,
    position: u32,
    raw: []const Kind,
    returned: Step,
    significant_next: u32,
    source: []const u8,
    split_bytes: u32,
    split_kind: ?Kind,
    task_count: u32,
    tasks: [task_count_max]Task,
    tokens: []const Token,
    tree: *Tree,
    unclosed_literal: bool,
    value_count: u32,
    values: [expression.value_count_max]Value,

    const field_member = parse_patterns.field_member;
    const field_pattern_resume = parse_patterns.field_pattern_resume;
    const pattern_binding_resume = parse_patterns.pattern_binding_resume;
    const pattern_const_resume = parse_patterns.pattern_const_resume;
    const pattern_path_resume = parse_patterns.pattern_path_resume;
    const pattern_range_resume = parse_patterns.pattern_range_resume;
    const pattern_resume = parse_patterns.pattern_resume;
    const pattern_single_resume = parse_patterns.pattern_single_resume;
    const pattern_slice_resume = parse_patterns.pattern_slice_resume;
    const pattern_struct_resume = parse_patterns.pattern_struct_resume;
    const pattern_tuple_resume = parse_patterns.pattern_tuple_resume;

    pub fn build(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        return parser.build_for(source, tokens, raw, events, tree, .default);
    }

    pub fn build_expression(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        edition: Edition,
    ) Structure {
        assert(source.len >= tokens.len);
        assert(tokens.len > 0);
        assert(tokens.len == raw.len);

        const file: File = .{ .edition = edition, .is_expression = true };

        return parser.build_file(source, tokens, raw, events, tree, &file);
    }

    pub fn build_for(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        edition: Edition,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        return parser.build_file(source, tokens, raw, events, tree, &.{ .edition = edition });
    }

    fn build_file(
        parser: *Parser,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        events: *Events,
        tree: *Tree,
        file: *const File,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);

        events.clear();
        tree.clear();

        parser.attributed = index_none;
        parser.bounds_plural = false;
        parser.doc_pending = index_none;
        parser.edition = file.edition;
        parser.events = events;
        parser.fault_position = index_none;
        parser.finished = .{};
        parser.frame_count = 0;
        parser.nesting = 0;
        parser.outcome = .complete;
        parser.pattern_alternated = false;
        parser.pattern_guarded_end = index_none;
        parser.pattern_guarded_start = index_none;
        parser.pattern_never_position = index_none;
        parser.pattern_range_start = index_none;
        parser.position = 0;
        parser.raw = raw;
        parser.returned = .done;
        parser.significant_next = 0;
        parser.source = source;
        parser.split_bytes = 0;
        parser.split_kind = null;
        parser.task_count = 0;
        parser.tokens = tokens;
        parser.tree = tree;
        parser.unclosed_literal = false;
        parser.value_count = 0;

        parser.significant_next = parser.significant_scan(0);

        parser.validate_tokens();
        parser.check_delimiters();
        parser.run(file);

        assert(parser.task_count == 0);
        assert(parser.nesting == 0);

        const recorded = parser.outcome;
        const buffered = events.outcome;
        const replayed = events.replay(tree);

        if (recorded != .complete) return recorded;
        if (buffered != .complete) return buffered;
        return replayed;
    }

    fn run(parser: *Parser, file: *const File) void {
        assert(parser.task_count == 0);
        assert(parser.position == 0);

        _ = parser.call(&.{ .file = file.* });

        var resumes: u64 = 0;

        while (parser.task_count > 0) {
            resumes += 1;

            assert(resumes <= resume_count_max);

            const depth = parser.task_count;

            switch (parser.task_resume(&parser.tasks[depth - 1])) {
                .called => assert(parser.task_count >= depth),
                .returned => {
                    assert(parser.task_count == depth);

                    parser.task_count -= 1;
                },
            }
        }
    }

    pub fn call(parser: *Parser, task: *const Task) Resumed {
        assert(parser.task_count <= task_count_max);
        assert(parser.nesting <= nest_depth_max);

        if (parser.task_count == task_count_max) {
            parser.outcome = .too_deep;
            parser.returned = .done;

            parser.emit();

            return .called;
        }

        parser.tasks[parser.task_count] = task.*;
        parser.task_count += 1;

        return .called;
    }

    fn task_resume(parser: *Parser, task: *Task) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (task.*) {
            inline else => |*state, tag| {
                const resume_function = @field(Parser, @tagName(tag) ++ "_resume");
                return resume_function(parser, state);
            },
        }
    }

    fn file_resume(parser: *Parser, state: *File) Resumed {
        assert(parser.task_count > 0);
        assert(parser.nesting == 0);
        assert(parser.task_count == 1);

        switch (state.stage) {
            .start => {
                parser.events.start(.file);

                if (state.is_expression) {
                    state.stage = .items;

                    return parser.call(&.{ .expression = .{ .structures = true } });
                }

                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{ .inner = true } });
            },
            .attributes => {
                state.stage = .items;

                return parser.call(&.{ .items = .{ .closer = .error_token } });
            },
            .items => {
                if (parser.current() != null) parser.record(.unexpected_token);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn validate_tokens(parser: *Parser) void {
        assert(parser.raw.len == parser.tokens.len);

        for (0..parser.count()) |position| {
            parser.validate_token(@intCast(position));
        }
    }

    fn check_delimiters(parser: *Parser) void {
        assert(parser.raw.len == parser.tokens.len);

        var faults: delimiter.Faults = .{};

        delimiter.scan(parser.raw, parser.unclosed_literal, &faults);

        for (faults.slice()) |fault| {
            const diag_kind: Diagnostic.Kind = switch (fault.kind) {
                .unclosed => .unclosed_delimiter,
                .unmatched => .unmatched_bracket,
            };

            parser.record_positioned(fault.position, diag_kind, fault.expected);
        }
    }

    fn validate_token(parser: *Parser, position: u32) void {
        assert(position < parser.raw.len);
        assert(parser.raw.len == parser.tokens.len);

        const kind = parser.raw[position];

        if (kind == .error_token) {
            const diag_kind = error_token_kind(parser.source, parser.tokens[position]);

            parser.record_at_once(position, diag_kind);

            return;
        }

        const fault = literal.check_token(kind, parser.tokens[position].text(parser.source));

        switch (fault) {
            .none => {},
            .invalid_byte => parser.record_at_once(position, .invalid_byte),
            .invalid_literal => parser.record_at_once(position, .invalid_literal),
            .unterminated_literal => {
                parser.unclosed_literal = true;
                parser.record_at_once(position, .unterminated_literal);
            },
            .unterminated_comment => {
                parser.unclosed_literal = true;
                parser.record_at_once(position, .unterminated_comment);
            },
        }
    }

    fn error_token_kind(source: []const u8, token: Token) Diagnostic.Kind {
        assert(token.end() <= source.len);
        assert(token.length > 0);

        const text = token.text(source);

        if (token.kind == .string) return .invalid_literal;

        if (token.kind == .identifier) {
            if (std.mem.eql(u8, text, "b'")) return .unterminated_literal;
            if (std.mem.eql(u8, text, "b''")) return .invalid_literal;
            if (std.mem.startsWith(u8, text, "r#")) return .invalid_identifier;
            return .unknown_prefix;
        }

        if (std.mem.eql(u8, text, "'")) return .unterminated_literal;
        return .invalid_character;
    }

    fn record_at_once(parser: *Parser, position: u32, kind: Diagnostic.Kind) void {
        assert(position < parser.tokens.len);
        assert(!kind.is_indentation());

        const recorded = parser.tree.diagnostic_slice();

        if (recorded.len > 0) {
            if (recorded[recorded.len - 1].span.offset == parser.tokens[position].offset) return;
        }

        parser.record_at(position, kind);
    }

    fn items_resume(parser: *Parser, state: *Items) Resumed {
        assert(parser.task_count > 0);
        assert(state.iteration <= parser.steps());
        assert(state.before <= parser.position);
        assert(state.closer.is_token());

        stage: switch (state.stage) {
            .next => {
                if (state.iteration == item_iteration_max) return .returned;

                state.iteration += 1;

                const trivia = parser.position;

                parser.skip_trivia();

                const kind = parser.current() orelse return .returned;
                if (kind == state.closer) return .returned;

                state.before = parser.position;
                state.stage = .item;

                return parser.call(&.{ .item = .{ .before = trivia } });
            },
            .item => {
                parser.progress_force(state.before);

                continue :stage .next;
            },
        }
    }

    fn item_resume(parser: *Parser, state: *Item) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());
        assert(state.family.is_node());

        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.emit();

                    return .returned;
                }

                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.stage = .visibility;
                state.start = parser.significant(parser.position);

                return parser.call(&.{ .visibility = .{} });
            },
            .visibility => {
                state.stage = .body;
                state.visible = parser.position > state.start;
                state.defaulted = parser.defaultness();

                if (parser.item_task(state)) |task| return parser.call(&task);

                parser.item_missing(state);
            },
            .body => {},
        }

        assert(parser.nesting > 0);

        parser.ascend();

        return .returned;
    }

    fn item_fault(parser: *Parser, state: *const Item) ?u32 {
        assert(state.stage == .body);
        assert(state.start <= parser.count());

        const kind = parser.current() orelse return null;
        const next = parser.peek_ahead(1);
        const worded = is_name(kind) or is_reserved(kind);
        const pathed = !worded or next == .bang or next == .colon_colon;
        if (pathed) return null;

        const position = parser.significant(parser.position);
        const defined = next == .brace_open or next == .less or next == .paren_open;
        if (parser.opens_a_builtin()) return position;

        if (state.visible) {
            if (!defined) return null;

            const held = parser.previous() orelse return null;
            return if (parser.raw[held] == .pub_keyword) held else position;
        }

        if (!expression.opens_a_path(kind)) return null;
        if (defined) return position;

        const dangling = state.family == .trait_item_fn and next == .colon;
        if (dangling) return position;
        if (parser.cursor().miscased(position)) return position;
        return parser.significant_scan(position + 1);
    }

    fn item_missing(parser: *Parser, state: *const Item) void {
        assert(state.stage == .body);
        assert(state.before <= parser.position);

        if (parser.item_fault(state)) |position| {
            parser.record_at(position, .unexpected_token);
            parser.bump();

            return;
        }

        if (state.visible) {
            parser.record_unattached(state.before);
            parser.record_at(state.start, .unexpected_token);
        }

        if (state.defaulted != index_none) parser.record_at(state.defaulted, .unexpected_token);
        if (state.statement) return;

        const faults = parser.fault_count();

        if (!parser.at(.less)) parser.record_unattached(state.before);

        parser.record_unless(
            .{ .faults = faults, .position = parser.significant(parser.position) },
            .unexpected_token,
        );

        const kind = parser.current() orelse return;

        if (!delimiter.is_closer(kind)) parser.bump();
    }

    fn item_task(parser: *Parser, state: *const Item) ?Task {
        assert(state.stage == .body);
        assert(parser.nesting > 0);

        if (parser.current() == null) return null;
        if (parser.item_task_defaulted(state)) |task| return task;

        const task = parser.item_task_plain(state) orelse
            parser.item_task_macro(state) orelse return null;

        if (state.defaulted != index_none) parser.record_at(state.defaulted, .unexpected_token);

        return task;
    }

    fn item_task_defaulted(parser: *Parser, state: *const Item) ?Task {
        assert(state.checkpoint != null);
        assert(parser.current() != null);

        const checkpoint = state.checkpoint.?;
        const defaulted = state.defaulted != index_none;
        const foreign = state.family == .foreign_item_fn;
        const held = parser.cursor();
        const position = parser.significant(parser.position);

        if (held.opens_a_signature(position, !defaulted)) {
            return .{ .function = .{ .checkpoint = checkpoint, .kind = state.family } };
        }

        if (held.opens_a_trait(position)) return null;
        if (held.closes_over_an_item(position)) return null;

        if (held.opens_an_implementation(position)) {
            if (state.family != .item_fn) parser.record_at(state.start, .unexpected_token);

            const is_default = defaulted and parser.raw[state.defaulted] != .final_keyword;

            return .{
                .implementation_item = .{ .checkpoint = checkpoint, .is_default = is_default },
            };
        }

        if (held.opens_a_reuse_item(position)) {
            if (foreign) parser.record_at(state.start, .unexpected_token);
            if (parser.ahead(1) != .impl_keyword) {
                return .{ .delegation = .{ .checkpoint = checkpoint, .kind = state.family } };
            }

            return .{ .implementation_item = .{ .checkpoint = checkpoint, .is_reused = true } };
        }

        if (parser.at(.type_keyword)) {
            return .{
                .type_alias = .{
                    .checkpoint = checkpoint,
                    .kind = member_kind_of(state.family, .{
                        .item_type,
                        .trait_item_type,
                        .impl_item_type,
                        .foreign_item_type,
                    }),
                },
            };
        }

        const other = !parser.at(.const_keyword) or parser.ahead(1) == .brace_open;
        if (other) return null;
        if (foreign) parser.record_at(parser.ahead_position(1), .unexpected_token);

        return static_item_of(
            checkpoint,
            member_kind_of(state.family, .{
                .item_const,
                .trait_item_const,
                .impl_item_const,
                .impl_item_const,
            }),
        );
    }

    fn item_task_macro(parser: *Parser, state: *const Item) ?Task {
        assert(state.checkpoint != null);
        assert(parser.current() != null);

        const checkpoint = state.checkpoint.?;

        if (parser.cursor().names_a_macro(parser.significant(parser.position))) {
            const member = state.family != .item_fn;
            const misplaced = state.visible or member;
            if (misplaced) parser.record_at(state.start, .unexpected_token);
            return macro_item_of(checkpoint, .item_macro);
        }

        if (state.statement) return null;
        if (parser.item_fault(state) != null) return null;
        if (!expression.opens_a_path(parser.peek())) return null;
        if (state.visible) parser.record_at(state.start, .unexpected_token);

        return macro_item_of(
            checkpoint,
            member_kind_of(state.family, .{
                .item_macro,
                .trait_item_macro,
                .impl_item_macro,
                .foreign_item_macro,
            }),
        );
    }

    fn item_task_plain(parser: *Parser, state: *const Item) ?Task {
        assert(state.checkpoint != null);
        assert(parser.current() != null);

        if (parser.cursor().opens_a_static(parser.significant(parser.position))) {
            const foreign = state.family == .foreign_item_fn;
            const checkpoint = state.checkpoint.?;
            if (state.family == .item_fn) return static_item_of(checkpoint, .item_static);
            if (!foreign) parser.record_at(state.start, .unexpected_token);
            return static_item_of(checkpoint, .foreign_item_static);
        }

        const task = parser.item_task_word(state) orelse return null;

        if (state.family != .item_fn) parser.record_at(state.start, .unexpected_token);

        return task;
    }

    fn item_task_word(parser: *Parser, state: *const Item) ?Task {
        assert(state.checkpoint != null);
        assert(parser.current() != null);

        const checkpoint = state.checkpoint.?;
        const held = parser.cursor();
        const next = parser.peek_ahead(1);
        const position = parser.significant(parser.position);

        if (held.opens_a_trait(position)) {
            return .{ .trait_item = .{ .checkpoint = checkpoint, .start = state.start } };
        }

        if (held.closes_over_an_item(position)) return null;

        return switch (parser.peek()) {
            .const_keyword => .{ .const_block_item = .{ .checkpoint = checkpoint } },
            .enum_keyword => .{ .enum_item = .{ .checkpoint = checkpoint } },
            .extern_keyword => {
                if (next == .crate_keyword) {
                    return .{ .extern_crate = .{ .checkpoint = checkpoint } };
                }

                return .{ .foreign_module = .{ .checkpoint = checkpoint } };
            },
            .macro_keyword => macro_item_of(checkpoint, .item_macro),
            .mod_keyword => .{ .module_item = .{ .checkpoint = checkpoint } },
            .struct_keyword => struct_item_of(checkpoint, .item_struct),
            .union_keyword => if (is_name(next)) struct_item_of(checkpoint, .item_union) else null,
            .unsafe_keyword => {
                if (next == .mod_keyword) return .{ .module_item = .{ .checkpoint = checkpoint } };
                if (!held.opens_a_foreign_module(position)) return null;
                return .{ .foreign_module = .{ .checkpoint = checkpoint } };
            },
            .use_keyword => .{ .use_item = .{ .checkpoint = checkpoint } },
            else => null,
        };
    }

    fn const_block_item_resume(parser: *Parser, state: *ConstBlockItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .item_const);
                parser.bump();
                state.stage = .body;

                return parser.call(&.{ .block = .{ .inner = false } });
            },
            .body => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn delegation_resume(parser: *Parser, state: *Delegation) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, state.kind);
                parser.bump();
                state.stage = .path;

                if (parser.at(.less)) {
                    return parser.call(&.{ .qualified_path = .{ .style = .expression } });
                }

                return parser.call(&.{ .path = .{ .style = .expression } });
            },
            .path => {
                if (parser.eat(.colon_colon)) {
                    if (!parser.eat(.star)) parser.delegation_group();
                } else if (parser.eat(.as_keyword)) {
                    parser.identifier();
                } else {}

                if (parser.at(.brace_open)) {
                    state.stage = .body;

                    return parser.call(&.{ .block = .{} });
                }

                parser.expect_semicolon();
            },
            .body => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn delegation_group(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (!parser.expect(.brace_open, .unexpected_token)) return;

        var iteration: u32 = 0;

        for (0..parser.steps()) |_| {
            if (parser.list_closed(&iteration, .brace_close)) break;

            const before = parser.position;

            if (is_segment(parser.peek())) {
                parser.wrap(.ident);
            } else {
                parser.record(.expected_identifier);
            }

            if (parser.eat(.as_keyword)) parser.identifier();
            if (!parser.list_continued(before)) break;
        }

        assert(iteration <= parser.steps());

        _ = parser.expect(.brace_close, .unexpected_token);
    }

    fn defaultness(parser: *Parser) u32 {
        assert(parser.position <= parser.count());

        const held = parser.significant(parser.position);

        assert(held < index_none);

        if (parser.eat(.final_keyword)) return held;
        if (!parser.word("default")) return index_none;

        const next = parser.peek_ahead(1);
        const worded = is_name(next) or is_reserved(next);
        const undefaulted = !worded or next == .as_keyword;
        if (undefaulted) return index_none;

        parser.bump();

        return held;
    }

    fn extern_crate_resume(parser: *Parser, state: *ExternCrate) Resumed {
        assert(parser.at(.extern_keyword));
        assert(state.checkpoint.index <= parser.events.count());

        parser.events.start_at(state.checkpoint, .item_extern_crate);
        parser.bump();
        parser.bump();

        const crate_named = is_name(parser.peek()) or parser.at(.self_lower);
        const start = parser.significant(parser.position);

        if (crate_named) {
            parser.wrap(.ident);
        } else {
            parser.record(.expected_identifier);
        }

        const dashed = crate_named and parser.at(.minus);
        if (dashed) parser.record_at(start, .expected_identifier);

        for (0..parser.steps()) |_| {
            if (!parser.eat(.minus)) break;

            parser.identifier();
        }

        if (parser.eat(.as_keyword)) parser.identifier_or_underscore();

        parser.expect_semicolon();
        parser.events.finish();

        return .returned;
    }

    fn attributes_resume(parser: *Parser, state: *Attributes) Resumed {
        assert(parser.task_count > 0);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .next => {
                if (!parser.attribute_open(state)) {
                    if (state.step) |step| parser.returned = step;

                    return .returned;
                }

                if (!parser.at(.bracket_open)) {
                    parser.record_expected(.unexpected_token, .bracket_open);
                    parser.events.finish();

                    continue :stage .next;
                }

                if (parser.attribute_start(state)) |task| return parser.call(&task);

                continue :stage .drain;
            },
            .path => {
                if (parser.at(.equal)) {
                    parser.events.start_at(state.checkpoint.?, .meta_name_value);
                    parser.bump();
                    state.stage = .value;

                    return parser.meta_valued();
                }

                if (delimiter.is_opener(parser.peek())) {
                    parser.events.start_at(state.checkpoint.?, .meta_list);
                    parser.skip_group();
                    parser.events.finish();
                }

                parser.attribute_expect_close();

                continue :stage .drain;
            },
            .value => {
                parser.attribute_expect_close();
                parser.events.finish();

                continue :stage .drain;
            },
            .unsafe_path => {
                if (parser.attribute_unsafe_valued(state)) return parser.meta_valued();

                continue :stage .unsafe_value;
            },
            .unsafe_value => {
                parser.attribute_unsafe_close(state);

                continue :stage .drain;
            },
            .drain => {
                parser.drain(state.end);
                parser.events.finish();
                state.stage = .next;

                continue :stage .next;
            },
        }
    }

    fn attribute_start(parser: *Parser, state: *Attributes) ?Task {
        assert(parser.at(.bracket_open));
        assert(state.stage == .next);

        state.end = delimiter.balanced_end(parser.raw, parser.significant(parser.position));

        parser.bump();

        const held = parser.peek();

        if (!parser.attribute_meta(held)) return null;

        state.checkpoint = parser.anchor();
        state.stage = .path;

        if (held == .unsafe_keyword) return parser.attribute_unsafe(state);
        return .{ .path = .{ .style = .module } };
    }

    fn attribute_unsafe(parser: *Parser, state: *Attributes) ?Task {
        assert(parser.at(.unsafe_keyword));
        assert(state.stage == .path);

        parser.self_path();

        if (!parser.at(.paren_open)) {
            parser.record_expected(.unexpected_token, .paren_open);

            return null;
        }

        parser.events.start_at(state.checkpoint.?, .meta_list);
        state.faults = parser.fault_count();
        state.mark = parser.events.mark();
        state.start = parser.position;
        parser.bump();

        if (expression.opens_a_path(parser.peek())) {
            state.stage = .unsafe_path;

            return .{ .path = .{ .style = .module } };
        }

        parser.record(.expected_identifier);
        parser.attribute_unsafe_close(state);

        return null;
    }

    fn attribute_unsafe_close(parser: *Parser, state: *const Attributes) void {
        assert(state.start < parser.position);
        assert(state.end > state.start);

        if (!parser.at(.paren_close)) {
            const position = parser.significant(parser.position);

            parser.record_unless(
                .{ .faults = state.faults, .position = position },
                .unexpected_token,
            );
        } else if (parser.fault_count() == state.faults) {
            parser.bump();
        } else {}

        parser.events.rewind(&state.mark.?);
        parser.doc_pending = index_none;
        parser.position = state.start;
        parser.significant_next = parser.significant_scan(state.start);
        parser.split_bytes = 0;
        parser.split_kind = null;

        parser.drain(delimiter.balanced_end(parser.raw, parser.significant_next));
        parser.events.finish();

        if (parser.fault_count() == state.faults) parser.attribute_expect_close();
    }

    fn attribute_unsafe_valued(parser: *Parser, state: *Attributes) bool {
        assert(state.stage == .unsafe_path);
        assert(state.start < parser.position);

        if (parser.eat(.equal)) {
            state.stage = .unsafe_value;

            return true;
        }

        if (delimiter.is_opener(parser.peek())) parser.skip_group();

        return false;
    }

    fn attribute_expect_close(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (parser.current() == null) return;
        if (parser.at(.bracket_close)) return;

        parser.record_expected(.unexpected_token, .bracket_close);
    }

    fn attribute_meta(parser: *Parser, held: Kind) bool {
        assert(held.is_token());

        if (held == .unsafe_keyword) return true;
        if (expression.opens_a_path(held)) return true;

        parser.record(.expected_identifier);

        return false;
    }

    fn meta_valued(parser: *Parser) Resumed {
        assert(parser.position <= parser.count());

        return parser.call(&.{ .expression = .{ .required = true, .structures = true } });
    }

    fn attribute_open(parser: *Parser, state: *Attributes) bool {
        assert(parser.position <= parser.count());
        assert(state.iteration <= parser.steps());

        if (state.iteration == parser.steps()) return false;

        state.iteration += 1;

        if (state.inner) {
            if (!parser.skip_inner_trivia()) return false;
            if (!parser.at(.pound)) return false;
            if (parser.ahead(1) != .bang) return false;
        } else {
            if (state.step == null) {
                parser.skip_trivia();
            } else {
                parser.skip_operand_trivia();
            }

            const preceded = state.iteration > 1 or parser.doc_pending != index_none;

            if (preceded) parser.attributed = parser.position;

            parser.doc_pending = index_none;

            if (!parser.at(.pound)) return false;
            if (parser.ahead(1) == .bang) parser.record(.unexpected_token);
        }

        parser.open(.attribute);
        parser.bump();
        _ = parser.eat(.bang);

        return true;
    }

    fn visibility_resume(parser: *Parser, state: *Visibility) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                if (!parser.at(.pub_keyword)) return .returned;

                const restricted = parser.restricts_visibility();
                const misplaced = !state.typed and parser.ahead(1) == .paren_open;
                const unparted = !restricted and !misplaced;

                if (unparted) {
                    parser.bump();

                    return .returned;
                }

                state.end = delimiter.balanced_end(parser.raw, parser.ahead_position(1));

                parser.open(.vis_restricted);
                parser.bump();
                parser.bump();
                _ = parser.eat(.in_keyword);
                state.faults = parser.fault_count();
                state.stage = .path;
                state.start = if (restricted) index_none else parser.significant(parser.position);

                return parser.call(&.{ .path = .{ .style = .module } });
            },
            .path => {},
        }

        assert(state.end > 0);

        if (!parser.eat(.paren_close)) {
            parser.record_unless(
                .{ .faults = state.faults, .position = parser.significant(parser.position) },
                .unexpected_token,
            );

            parser.drain(state.end);
        } else if (state.start == index_none) {} else {
            parser.record_unless(
                .{ .faults = state.faults, .position = state.start },
                .unexpected_token,
            );
        }

        parser.events.finish();

        return .returned;
    }

    fn use_item_resume(parser: *Parser, state: *UseItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .item_use);
                parser.bump();
                _ = parser.eat(.colon_colon);
                state.stage = .tree;

                return parser.call(&.{ .use_tree = .{} });
            },
            .tree => {
                parser.expect_semicolon();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn use_tree_resume(parser: *Parser, state: *UseTree) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.emit();

                    return .returned;
                }

                if (parser.use_tree_open(state)) |task| return parser.call(&task);
            },
            .path => parser.events.finish(),
            .group => {},
        }

        assert(parser.nesting > 0);

        parser.ascend();

        return .returned;
    }

    fn use_tree_open(parser: *Parser, state: *UseTree) ?Task {
        assert(state.stage == .start);
        assert(parser.nesting > 0);

        const kind = parser.current() orelse return null;

        if (kind == .star) {
            parser.wrap(.use_glob);

            return null;
        }

        if (kind == .brace_open) {
            state.stage = .group;

            return .{ .use_group = .{} };
        }

        const checkpoint = parser.anchor();
        const named = is_segment(kind);

        if (!named) {
            parser.record(.expected_identifier);

            return null;
        }

        const next = parser.ahead(1);

        if (next == .colon_colon) {
            parser.events.start_at(checkpoint, .use_path);
            parser.wrap(.ident);
            parser.bump();
            state.stage = .path;

            return .{ .use_tree = .{} };
        }

        if (next == .as_keyword) {
            parser.events.start_at(checkpoint, .use_rename);
            parser.wrap(.ident);
            parser.bump();

            const renamed = is_name(parser.peek()) or parser.at(.underscore);

            if (renamed) {
                parser.wrap(.ident);
            } else {
                parser.record(.expected_identifier);
            }

            parser.events.finish();

            return null;
        }

        parser.events.start_at(checkpoint, .use_name);
        parser.wrap(.ident);
        parser.events.finish();

        return null;
    }

    fn use_group_resume(parser: *Parser, state: *UseGroup) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                parser.open(.use_group);
                state.start = parser.position;
                parser.bump();

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .brace_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .tree;
                _ = parser.eat(.colon_colon);

                return parser.call(&.{ .use_tree = .{} });
            },
            .tree => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                parser.close_list(state.start, .brace_close);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn struct_item_resume(parser: *Parser, state: *StructItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.kind == .item_struct or state.kind == .item_union);

        stage: switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, state.kind);
                parser.bump();
                parser.identifier();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                const tupled = state.kind == .item_struct and parser.at(.paren_open);

                if (tupled) {
                    continue :stage .unnamed;
                }

                state.stage = .where;

                return parser.call(&.{
                    .where_clause = .{ .is_struct = state.kind == .item_struct },
                });
            },
            .unnamed => {
                state.stage = .unnamed_where;

                return parser.call(&fields_of(.fields_unnamed));
            },
            .unnamed_where => {
                state.stage = .terminated;

                return parser.call(&.{ .where_clause = .{} });
            },
            .terminated => parser.expect_semicolon(),
            .where => {
                if (parser.at(.brace_open)) {
                    state.stage = .named;

                    return parser.call(&fields_of(.fields_named));
                }

                if (state.kind == .item_union) {
                    parser.record_expected(.unexpected_token, .brace_open);
                } else if (parser.at(.paren_open)) {
                    continue :stage .unnamed;
                } else {
                    _ = parser.expect(.semicolon, .unexpected_token);
                }
            },
            .named => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn enum_item_resume(parser: *Parser, state: *EnumItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (parser.ahead(1) == .struct_keyword) parser.record(.unexpected_token);

                parser.events.start_at(state.checkpoint, .item_enum);
                parser.bump();
                _ = parser.eat(.struct_keyword);
                parser.identifier();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                state.stage = .where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .where => {
                if (parser.expect(.brace_open, .unexpected_token)) continue :stage .next;

                _ = parser.eat(.semicolon);

                continue :stage .finished;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .brace_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .variant;

                return parser.call(&.{ .enum_variant = .{} });
            },
            .variant => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect(.brace_close, .unexpected_token);

                continue :stage .finished;
            },
            .finished => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn enum_variant_resume(parser: *Parser, state: *EnumVariant) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        stage: switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.stage = .visibility;

                return parser.call(&.{ .visibility = .{} });
            },
            .visibility => {
                parser.events.start_at(state.checkpoint.?, .variant);
                parser.identifier_or_underscore();
                state.stage = .fields;

                switch (parser.peek()) {
                    .paren_open => return parser.call(&fields_of(.fields_unnamed)),
                    .brace_open => return parser.call(&fields_of(.fields_named)),
                    else => continue :stage .fields,
                }
            },
            .fields => {
                if (parser.eat(.equal)) {
                    state.stage = .value;

                    return parser.call(&.{
                        .expression = .{ .required = true, .structures = true },
                    });
                }

                continue :stage .value;
            },
            .value => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn fields_resume(parser: *Parser, state: *Fields) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);

        const named = state.kind == .fields_named;
        const closer: Kind = if (named) .brace_close else .paren_close;

        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                parser.open(state.kind);
                state.end = delimiter.balanced_end(
                    parser.raw,
                    parser.significant(parser.position),
                );
                parser.bump();

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, closer)) continue :stage .closed;

                state.before = parser.position;
                state.faults = parser.fault_count();
                state.stage = .field;

                return parser.call(&.{ .field = .{ .named = named } });
            },
            .field => {
                if (parser.list_continued(state.before)) continue :stage .next;

                const separated = named and parser.field_separator_missing(state);
                if (separated) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect(closer, .unexpected_token);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn field_separator_missing(parser: *Parser, state: *const Fields) bool {
        assert(state.kind == .fields_named);
        assert(state.end > 0);

        const kind = parser.current() orelse return false;
        if (kind == .brace_close) return false;
        if (parser.fault_count() > state.faults) return false;

        if (kind == .semicolon) {
            parser.record_expected(.unexpected_token, .comma);
            parser.bump();

            return true;
        }

        parser.record_behind_expected(.unexpected_token, .comma);

        const attributed = kind == .pound and parser.ahead(1) == .bracket_open;
        const continued = attributed or is_name(kind) or is_reserved(kind);

        if (!continued) parser.drain(state.end - 1);

        return continued and parser.position > state.before;
    }

    fn field_resume(parser: *Parser, state: *Field) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.stage = .visibility;

                return parser.call(&.{ .visibility = .{ .typed = !state.named } });
            },
            .visibility => {
                parser.events.start_at(state.checkpoint.?, .field);

                if (parser.eat(.mut_keyword)) parser.restriction();
                if (state.named) parser.field_name();

                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .typed => {
                state.stage = .valued;

                if (parser.eat(.equal)) {
                    return parser.call(&.{
                        .expression = .{ .required = true, .structures = true },
                    });
                }
            },
            .valued => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn field_name(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        _ = parser.eat(.unsafe_keyword);

        parser.identifier();

        _ = parser.expect(.colon, .expected_colon);
    }

    fn restriction(parser: *Parser) void {
        assert(parser.position > 0);
        assert(parser.position <= parser.count());

        if (!parser.at(.paren_open)) {
            parser.record_expected(.unexpected_token, .paren_open);

            return;
        }

        const held = parser.previous().?;

        if (!parser.cursor().opens_a_restriction(held)) {
            parser.record_at(parser.ahead_position(1), .unexpected_token);
        }

        parser.skip_group();
    }

    fn trait_item_resume(parser: *Parser, state: *TraitItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        stage: switch (state.stage) {
            .start => {
                parser.trait_qualifiers(state);
                _ = parser.expect(.trait_keyword, .unexpected_token);
                parser.identifier();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                const colon = parser.significant(parser.position);

                state.stage = .bounds;

                if (!parser.eat(.colon)) continue :stage .bounds;

                state.colon = colon;

                return parser.call(&.{ .type_bounds = .{} });
            },
            .bounds => {
                if (parser.eat(.equal)) {
                    if (state.colon != index_none) parser.record_at(state.colon, .unexpected_token);

                    state.stage = .alias_bounds;

                    return parser.call(&.{ .type_bounds = .{} });
                }

                state.stage = .where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .alias_bounds => {
                state.stage = .alias_where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .alias_where => {
                if (state.is_qualified) parser.record_at(state.start, .unexpected_token);

                parser.expect_semicolon();
                parser.enclose(state.checkpoint, .item_trait_alias);

                return .returned;
            },
            .where => {
                state.stage = .members;

                return parser.call(&.{ .member_list = .{ .family = .trait_item_fn } });
            },
            .members => {
                parser.enclose(state.checkpoint, .item_trait);

                return .returned;
            },
        }
    }

    fn trait_qualifiers(parser: *Parser, state: *TraitItem) void {
        assert(state.stage == .start);
        assert(parser.position <= parser.count());

        const restricted = parser.eat(.impl_keyword);

        if (restricted) parser.restriction();

        _ = parser.eat(.const_keyword);

        const is_unsafe = parser.eat(.unsafe_keyword);
        const automatic = parser.eat_word("auto");

        state.is_qualified = restricted or is_unsafe or automatic;
    }

    fn implementation_item_resume(parser: *Parser, state: *ImplItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        stage: switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .item_impl);
                state.start = parser.significant(parser.position);

                if (state.is_reused) parser.bump();

                _ = parser.eat(.const_keyword);
                state.is_unsafe = parser.eat(.unsafe_keyword);
                _ = parser.expect(.impl_keyword, .unexpected_token);
                state.stage = .generics;

                if (parser.chooses_generics()) return parser.call(&.{ .generics = .{} });

                continue :stage .generics;
            },
            .generics => {
                if (parser.implementation_trait(state)) |task| return parser.call(&task);

                continue :stage .self_type;
            },
            .trait_of => {
                parser.implementation_trait_closed(state);

                if (parser.eat(.dot_dot)) continue :stage .typed;

                continue :stage .self_type;
            },
            .self_type => {
                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .typed => {
                if (state.separator == index_none) {
                    if (parser.implementation_separated(state)) continue :stage .self_type;
                }

                state.stage = .where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .where => {
                state.stage = .members;

                if (!state.is_reused) {
                    return parser.call(&.{ .member_list = .{ .family = .impl_item_fn } });
                }

                if (parser.at(.brace_open)) return parser.call(&.{ .block = .{} });

                parser.expect_semicolon();

                continue :stage .members;
            },
            .members => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn implementation_trait(parser: *Parser, state: *ImplItem) ?Task {
        assert(state.stage == .generics);
        assert(parser.position <= parser.count());

        const asynchronous = parser.at(.async_keyword) or
            (parser.word("async") and is_name(parser.peek_ahead(1)));

        if (asynchronous) {
            parser.record(.unexpected_token);
            parser.bump();
        }

        const negated = parser.at(.bang) and opens_a_type(parser.peek_ahead(1));

        if (negated) {
            state.is_negative = true;

            parser.bump();
        }

        const traitless = parser.at(.for_keyword) and parser.ahead(1) != .less;

        if (traitless) {
            parser.record_behind(.expected_type);
            state.separator = parser.significant(parser.position);

            parser.bump();

            return null;
        }

        const reused = state.start;

        state.faults = parser.fault_count();
        state.start = parser.significant(parser.position);
        state.separator = parser.cursor().implementation_separator(state.start) orelse index_none;

        if (state.separator == index_none) {
            if (state.is_reused) parser.record_at(reused, .unexpected_token);
            return null;
        }

        const constant = parser.at(.const_keyword) and
            expression.opens_a_path(parser.peek_ahead(1));

        if (constant) {
            parser.bump();

            state.start = parser.significant(parser.position);
        }

        state.stage = .trait_of;

        if (expression.opens_a_path(parser.peek())) return .{ .path = .{ .style = .type_of } };
        return .{ .type_of = .{} };
    }

    fn implementation_trait_closed(parser: *Parser, state: *const ImplItem) void {
        assert(state.stage == .trait_of);
        assert(state.separator < parser.count());

        const named = expression.opens_a_path(parser.raw[state.start]);
        const position = parser.significant(parser.position);
        const reached = position == state.separator;
        const misread = !named or !reached;

        if (misread) {
            const fault = if (reached) state.start else position;

            parser.record_unless(.{ .faults = state.faults, .position = fault }, .unexpected_token);
        }

        parser.drain(state.separator);

        _ = parser.eat(.for_keyword);
    }

    fn implementation_separated(parser: *Parser, state: *ImplItem) bool {
        assert(state.stage == .typed);
        assert(state.separator == index_none);

        const kind = parser.peek();

        if (opens_a_type(kind)) {
            parser.record_behind_expected(.unexpected_token, .for_keyword);
            state.separator = parser.significant(parser.position);

            return true;
        }

        const modified = state.is_default or state.is_negative or state.is_unsafe;

        if (modified) parser.record_at(state.start, .unexpected_token);

        return false;
    }

    fn module_item_resume(parser: *Parser, state: *ModItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .item_mod);
                _ = parser.eat(.unsafe_keyword);
                parser.bump();
                parser.identifier();

                const inlined = !parser.eat(.semicolon) and parser.expect_module_body();

                if (!inlined) {
                    parser.events.finish();

                    return .returned;
                }

                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{ .inner = true } });
            },
            .attributes => {
                state.stage = .items;

                return parser.call(&.{ .items = .{ .closer = .brace_close } });
            },
            .items => {
                _ = parser.eat(.brace_close);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn type_alias_resume(parser: *Parser, state: *TypeAlias) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.kind.is_node());

        stage: switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, state.kind);
                parser.bump();
                parser.identifier();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                state.stage = .bounds;

                if (parser.eat(.colon)) return parser.call(&.{ .type_bounds = .{} });

                continue :stage .bounds;
            },
            .bounds => {
                state.stage = .where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .where => {
                state.stage = .typed;

                if (parser.eat(.equal)) return parser.call(&.{ .type_of = .{} });

                continue :stage .typed;
            },
            .typed => {
                state.stage = .closed;

                return parser.call(&.{ .where_clause = .{} });
            },
            .closed => {
                parser.expect_semicolon();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn static_item_resume(parser: *Parser, state: *StaticItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.kind.is_node());

        const is_static = state.is_static();

        stage: switch (state.stage) {
            .start => return parser.static_item_start(state),
            .generics => {
                const colon = parser.eat(.colon);
                const untyped = parser.at(.equal) or parser.at(.semicolon) or
                    (!is_static and parser.at(.where_keyword));

                state.stage = .typed;

                const typed = colon and !untyped;
                if (typed) return parser.call(&.{ .type_of = .{} });

                const expected: ?Kind = if (colon) null else .colon;
                const missing: Diagnostic.Kind = if (colon) .expected_type else .expected_colon;

                if (parser.fault_count() == state.faults) parser.record_behind_expected(
                    missing,
                    expected,
                );

                continue :stage .typed;
            },
            .typed => {
                state.stage = .bounded;

                const unconstrained = is_static or !parser.at(.where_keyword);
                if (unconstrained) continue :stage .bounded;

                state.clause = parser.significant(parser.position);

                return parser.call(&.{ .where_clause = .{} });
            },
            .bounded => {
                state.stage = .valued;

                if (!parser.eat(.equal)) continue :stage .valued;

                if (state.clause != index_none) parser.record_at(state.clause, .unexpected_token);

                return parser.call(&.{
                    .expression = .{ .required = true, .structures = true },
                });
            },
            .valued => {
                state.stage = .closed;

                if (is_static) continue :stage .closed;

                return parser.call(&.{ .where_clause = .{} });
            },
            .closed => {
                parser.expect_semicolon();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn static_item_start(parser: *Parser, state: *StaticItem) Resumed {
        assert(state.stage == .start);
        assert(state.kind.is_node());

        const held = parser.significant(parser.position);
        const is_static = state.is_static();

        parser.events.start_at(state.checkpoint, state.kind);
        state.faults = parser.fault_count();
        state.stage = .generics;

        if (is_static) {
            _ = parser.eat(.unsafe_keyword) or parser.eat_word("safe");
            parser.bump();
            _ = parser.eat(.mut_keyword);
            parser.identifier();

            if (parser.at(.less)) parser.record(.unexpected_token);
            return parser.call(&.{ .generics = .{} });
        }

        parser.bump();

        if (parser.at(.mut_keyword)) {
            parser.record(.unexpected_token);
            parser.bump();
        } else if (parser.at(.let_keyword)) {
            parser.record_at(held, .unexpected_token);
            parser.bump();
        } else if (parser.ahead(1) == .paren_open) {
            parser.record(.unexpected_token);
        } else {}

        parser.identifier_or_underscore();

        return parser.call(&.{ .generics = .{} });
    }

    fn macro_item_resume(parser: *Parser, state: *MacroItem) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.kind.is_node());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, state.kind);
                state.held = parser.anchor();

                if (state.kind == .item_macro) {
                    if (parser.at(.macro_keyword)) {
                        parser.macro_definition(state.held.?);

                        return .returned;
                    }
                }

                const position = parser.significant(parser.position);
                const style: PathStyle = if (state.kind == .stmt_macro) .expression else .module;

                state.macro_rules = parser.cursor().names_a_macro(position);
                state.stage = .path;

                if (state.macro_rules) {
                    if (parser.ahead(1) != .bang) parser.record(.unexpected_token);
                }

                return parser.call(&.{ .path = .{ .style = style } });
            },
            .path => {
                parser.macro_invocation(state);
                parser.enclose(state.held.?, .macro);
                parser.macro_terminated(state);
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn macro_invocation(parser: *Parser, state: *MacroItem) void {
        assert(state.stage == .path);
        assert(state.kind.is_node());

        const banged = parser.eat(.bang);

        if (state.macro_rules) {
            parser.identifier();

            if (parser.at(.bang)) {
                parser.record(.unexpected_token);
                parser.bump();
            }
        } else if (banged) {} else {
            parser.record_expected(.unexpected_token, .bang);

            return;
        }

        const kind = parser.peek();

        if (delimiter.is_opener(kind)) {
            state.is_braced = kind == .brace_open;
            state.opener = parser.significant(parser.position);
        }

        parser.skip_group();
    }

    fn macro_terminated(parser: *Parser, state: *const MacroItem) void {
        assert(state.stage == .path);
        assert(state.kind.is_node());

        if (state.opener == index_none) return;

        if (state.is_braced) {
            const expressed = state.kind == .stmt_macro;
            if (expressed) _ = parser.eat(.semicolon);
            return;
        }

        if (parser.eat(.semicolon)) return;

        parser.record_late(state.opener, .unexpected_token);
    }

    fn macro_definition(parser: *Parser, held: Checkpoint) void {
        assert(parser.at(.macro_keyword));
        assert(held.index <= parser.events.count());

        parser.bump();
        parser.identifier();

        if (parser.at(.paren_open)) parser.skip_group();

        if (parser.at(.brace_open)) {
            parser.skip_group();
        } else {
            parser.record_expected(.unexpected_token, .brace_open);
        }

        parser.enclose(held, .macro);
        parser.events.finish();
    }

    fn foreign_module_resume(parser: *Parser, state: *ForeignMod) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .item_foreign_mod);
                _ = parser.eat(.unsafe_keyword);

                parser.abi();
                state.stage = .members;

                return parser.call(&.{ .member_list = .{ .family = .foreign_item_fn } });
            },
            .members => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn member_list_resume(parser: *Parser, state: *MemberList) Resumed {
        assert(parser.task_count > 0);
        assert(state.iteration <= parser.steps());
        assert(state.before <= parser.position);
        assert(state.family.is_node());

        stage: switch (state.stage) {
            .start => {
                if (!parser.expect(.brace_open, .unexpected_token)) {
                    _ = parser.eat(.semicolon);

                    return .returned;
                }

                state.stage = .next;

                return parser.call(&.{ .attributes = .{ .inner = true } });
            },
            .next => {
                const trivia = parser.position;

                if (parser.list_closed(&state.iteration, .brace_close)) {
                    _ = parser.eat(.brace_close);

                    return .returned;
                }

                state.before = parser.position;
                state.stage = .member;

                return parser.call(&.{ .item = .{ .before = trivia, .family = state.family } });
            },
            .member => {
                parser.progress_force(state.before);

                continue :stage .next;
            },
        }
    }

    fn function_resume(parser: *Parser, state: *Function) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.kind.is_node());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, state.kind);
                state.stage = .signature;

                return parser.call(&.{
                    .signature = .{
                        .in_trait = state.kind == .trait_item_fn,
                        .start = parser.significant(parser.position),
                    },
                });
            },
            .signature => {
                if (parser.at(.brace_open)) {
                    state.stage = .body;

                    return parser.call(&.{ .block = .{} });
                }

                const bodiless = state.kind == .foreign_item_fn or state.kind == .trait_item_fn;

                if (bodiless) {
                    parser.expect_semicolon();
                } else if (parser.eat(.semicolon)) {} else {
                    parser.record_expected(.unexpected_token, .brace_open);
                }
            },
            .body => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn signature_resume(parser: *Parser, state: *Signature) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        stage: switch (state.stage) {
            .start => {
                parser.open(.signature);
                parser.signature_qualifiers();
                parser.identifier();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                state.stage = .parameters;

                if (parser.at(.for_keyword)) {
                    parser.record_at(state.start, .unexpected_token);

                    continue :stage .where;
                }

                return parser.call(&.{ .parameters = .{ .in_trait = state.in_trait } });
            },
            .parameters => {
                if (parser.eat(.r_arrow)) {
                    state.stage = .result;

                    return parser.call(&.{ .type_of = .{} });
                }

                continue :stage .result;
            },
            .result => {
                state.stage = .where;

                return parser.call(&.{ .where_clause = .{} });
            },
            .where => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn signature_qualifiers(parser: *Parser) void {
        assert(parser.position <= parser.count());

        var rank: u32 = 0;

        for (0..signature_qualifier_max) |_| {
            const held = parser.signature_rank();
            if (held == 0) break;

            const dated = held == 2 and parser.word("async");
            const misplaced = held <= rank or dated;

            if (misplaced) parser.record(.unexpected_token);

            rank = held;

            if (parser.at(.extern_keyword)) {
                parser.abi();
            } else {
                parser.bump();
            }
        }

        if (parser.eat(.fn_keyword)) return;

        parser.record_expected(.unexpected_token, .fn_keyword);

        if (parser.ahead(1) != .fn_keyword) return;

        parser.bump();
        parser.bump();
    }

    fn signature_rank(parser: *Parser) u32 {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        return switch (parser.peek()) {
            .const_keyword => 1,
            .async_keyword => 2,
            .gen_keyword => 3,
            .unsafe_keyword => 4,
            .extern_keyword => 5,
            else => {
                if (parser.word("async")) return 2;
                if (parser.word("safe")) return 4;
                return 0;
            },
        };
    }

    fn parameters_open(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (parser.eat(.paren_open)) return true;

        if (parser.at(.for_keyword)) {
            parser.record_expected(.unexpected_token, .paren_open);
        } else {
            parser.record_behind_expected(.unexpected_token, .paren_open);
        }

        return false;
    }

    fn parameters_resume(parser: *Parser, state: *Parameters) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.parameters_open()) return .returned;

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .paren_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .parameter;

                return parser.call(&.{
                    .parameter = .{ .first = state.iteration == 1, .in_trait = state.in_trait },
                });
            },
            .parameter => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect(.paren_close, .unexpected_token);

                return .returned;
            },
        }
    }

    fn parameter_resume(parser: *Parser, state: *Parameter) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                if (parser.at(.dot_dot_dot)) {
                    parser.variadic_parameter(state.checkpoint.?);

                    return .returned;
                }

                return parser.call(&parser.parameter_open(state));
            },
            .pattern => {
                if (parser.pattern_alternated) parser.record_at(state.start, .unexpected_token);

                _ = parser.expect(.colon, .expected_colon);

                if (parser.at(.dot_dot_dot)) {
                    parser.variadic_parameter(state.checkpoint.?);

                    return .returned;
                }

                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .unnamed => {
                state.stage = .typed;

                if (parser.at(.colon)) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.start },
                        .unexpected_token,
                    );

                    parser.bump();

                    return parser.call(&.{ .type_of = .{} });
                }

                parser.enclose(state.checkpoint.?, .pat_type);

                return .returned;
            },
            .typed => {
                parser.enclose(state.checkpoint.?, .pat_type);

                return .returned;
            },
            .done => return .returned,
        }
    }

    fn parameter_open(parser: *Parser, state: *Parameter) Task {
        assert(state.stage == .attributes);
        assert(state.checkpoint != null);

        state.faults = parser.fault_count();
        state.start = parser.significant(parser.position);

        if (parser.receiver_ahead()) {
            if (!state.first) parser.record(.unexpected_token);

            state.stage = .done;

            return .{ .receiver = .{ .checkpoint = state.checkpoint.? } };
        }

        const optional = state.in_trait and parser.edition == .r2015;
        const anonymous = optional and !parser.names_a_parameter();

        if (anonymous) {
            state.stage = .unnamed;

            return .{ .type_of = .{} };
        }

        state.stage = .pattern;

        return .{ .pattern = .{} };
    }

    fn variadic_parameter(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.at(.dot_dot_dot));
        assert(checkpoint.index <= parser.events.count());

        parser.bump();

        if (parser.at(.comma)) {
            if (parser.peek_ahead(1) == .paren_close) parser.bump();
        }

        parser.enclose(checkpoint, .variadic);
    }

    fn receiver_resume(parser: *Parser, state: *Receiver) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .receiver);

                const held = parser.anchor();
                const referenced = parser.at(.ampersand);

                if (referenced) {
                    parser.bump();
                    parser.lifetime_of(true);
                    parser.eat_pin_qualifier();
                } else if (parser.eat(.star)) {
                    _ = parser.eat(.const_keyword) or parser.eat(.mut_keyword);
                    parser.record(.unexpected_token);
                } else {
                    _ = parser.eat(.mut_keyword);
                }

                if (parser.ahead(1) == .colon) {
                    if (referenced) parser.record_at(parser.ahead_position(2), .unexpected_token);

                    parser.bump();
                    parser.bump();
                    state.stage = .typed;

                    return parser.call(&.{ .type_of = .{} });
                }

                const inner = parser.anchor();

                parser.self_path();
                parser.enclose(inner, .type_path);

                if (referenced) parser.enclose(held, .type_reference);
            },
            .typed => {},
        }

        parser.events.finish();

        return .returned;
    }

    pub fn eat_pin_qualifier(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        if (parser.word("pin")) {
            const next = parser.ahead(1);
            const qualified = next == .const_keyword or next == .mut_keyword;

            if (qualified) {
                parser.bump();
                parser.bump();

                return;
            }
        }

        _ = parser.eat(.mut_keyword);
    }

    fn generics_resume(parser: *Parser, state: *Generics) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (parser.at(.colon_colon)) {
                    parser.record(.unexpected_token);
                    parser.bump();
                }

                if (!parser.at_first(.less)) return .returned;

                parser.open(.generics);
                _ = parser.eat_first(.less);

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .greater)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .parameter;

                return parser.call(&.{ .generic_parameter = .{} });
            },
            .parameter => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect_first(.greater, .unexpected_token);

                parser.events.finish();

                return .returned;
            },
        }
    }

    fn generic_parameter_resume(parser: *Parser, state: *GenericParameter) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.start = parser.significant(parser.position);
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => return parser.generic_parameter_open(state),
            .constant => {
                state.stage = .closed;

                if (parser.eat(.equal)) return parser.call(&parser.constant_default_task());
            },
            .bounds => {
                state.stage = .closed;

                if (parser.eat(.equal)) return parser.call(&.{ .type_of = .{} });
            },
            .closed => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn generic_parameter_open(parser: *Parser, state: *GenericParameter) Resumed {
        assert(state.stage == .attributes);
        assert(state.checkpoint != null);

        const attributed = parser.position > state.start;

        if (parser.at(.self_upper)) {
            parser.record(.expected_identifier);
            parser.bump();
            _ = parser.eat(.comma);
        }

        const kind = parser.peek();

        if (kind == .apostrophe) {
            parser.events.start_at(state.checkpoint.?, .lifetime_param);
            parser.lifetime();

            if (parser.eat(.colon)) parser.lifetime_bounds();

            const defaulted = parser.at(.equal) and parser.ahead(1) == .apostrophe;

            if (defaulted) {
                parser.record(.unexpected_token);
                parser.bump();
                parser.lifetime();
            }

            parser.events.finish();

            return .returned;
        }

        if (kind == .const_keyword) return parser.generic_parameter_constant(state);

        if (!is_name(kind)) {
            const dangling = attributed and !opens_a_type(kind);

            if (dangling) {
                parser.record_at(state.start, .unexpected_token);
            } else if (parser.at_first(.greater)) {} else {
                parser.record_expected(.unexpected_token, .greater);
            }

            return .returned;
        }

        parser.events.start_at(state.checkpoint.?, .type_param);
        parser.identifier();
        state.stage = .bounds;

        if (parser.eat(.colon)) return parser.call(&.{ .type_bounds = .{} });
        return .called;
    }

    fn generic_parameter_constant(parser: *Parser, state: *GenericParameter) Resumed {
        assert(parser.at(.const_keyword));
        assert(state.checkpoint != null);

        parser.events.start_at(state.checkpoint.?, .const_param);
        parser.bump();
        parser.identifier();
        state.stage = .constant;

        if (parser.expect(.colon, .expected_colon)) return parser.call(&.{ .type_of = .{} });

        parser.events.finish();

        return .returned;
    }

    fn lifetime_bounds(parser: *Parser) void {
        assert(parser.position <= parser.count());

        for (0..parser.steps()) |_| {
            if (!parser.at(.apostrophe)) break;

            parser.lifetime();

            if (!parser.eat_first(.plus)) break;
        }
    }

    fn constant_default_task(parser: *Parser) Task {
        assert(parser.significant_next >= parser.position);
        assert(parser.position <= parser.count());

        parser.skip_trivia();
        parser.doc_pending = index_none;

        const next = kind_first_of(parser.peek_ahead(1));
        const named = is_segment(parser.peek()) and (next == .comma or next == .greater);

        if (named) return .{ .type_of = .{} };
        return .{ .constant_argument = .{} };
    }

    fn constant_argument_resume(parser: *Parser, state: *ConstantArgument) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.stage = .done;

                if (parser.at(.brace_open)) {
                    return parser.call(&.{
                        .block_expression = .{ .checkpoint = parser.anchor() },
                    });
                }

                if (parser.constant_literal()) {
                    parser.literal_expression();

                    return .returned;
                }

                state.start = parser.attribute_end();
                state.faults = parser.fault_count();
                state.stage = .valued;

                return parser.call(&.{
                    .expression = .{ .constant = true, .required = true, .structures = true },
                });
            },
            .valued => {
                const kind = parser.finished.kind orelse .error_node;

                const valid = switch (kind) {
                    .expr_block, .expr_const, .expr_lit, .expr_unsafe => true,
                    .expr_path => parser.position == state.start + 1,
                    else => parser.negates_a_literal(state.start),
                };

                if (!valid) parser.record_unless(
                    .{ .faults = state.faults, .position = state.start },
                    .unexpected_token,
                );

                return .returned;
            },
            .done => return .returned,
        }
    }

    fn constant_literal(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        const from = parser.significant(parser.position);
        const operand = if (parser.at(.minus)) parser.significant_scan(from + 1) else from;
        const kind = parser.kind_at(operand) orelse return false;
        if (!expression.is_literal(kind)) return false;

        const follower = parser.kind_at(parser.significant_scan(operand + 1)) orelse return false;

        return follower == .comma or kind_first_of(follower) == .greater;
    }

    fn negates_a_literal(parser: *Parser, from: u32) bool {
        assert(from <= parser.count());
        assert(parser.position <= parser.count());

        if (parser.kind_at(from) != .minus) return false;

        const operand = parser.significant_scan(from + 1);
        if (operand + 1 != parser.position) return false;
        return expression.is_literal(parser.raw[operand]);
    }

    fn where_clause_resume(parser: *Parser, state: *WhereClause) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.at(.where_keyword)) return .returned;

                parser.where_clause_open(state);

                if (!parser.chooses_generics()) continue :stage .next;

                parser.skip_trivia();
                state.before = parser.position;
                state.faults = parser.fault_count();
                state.stage = .reserved;

                return parser.call(&.{ .generics = .{} });
            },
            .reserved => {
                parser.record_unless(
                    .{ .faults = state.faults, .position = state.before },
                    .unexpected_token,
                );

                continue :stage .next;
            },
            .next => {
                if (state.iteration == parser.steps()) continue :stage .closed;

                const misplaced = state.is_struct and parser.opens_a_misplaced_body();

                if (misplaced) {
                    parser.record_at(state.start, .unexpected_token);

                    continue :stage .closed;
                }

                const trivia = parser.position;

                parser.skip_trivia();
                state.before = parser.position;
                state.iteration += 1;
                state.stage = .predicate;

                return parser.call(&.{ .predicate = .{ .start = trivia } });
            },
            .predicate => {
                if (parser.position == state.before) continue :stage .closed;

                const separated = parser.eat(.comma);

                if (parser.eat(.where_keyword)) {
                    parser.record(.unexpected_token);

                    continue :stage .next;
                }

                if (separated) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn where_clause_open(parser: *Parser, state: *WhereClause) void {
        assert(parser.at(.where_keyword));
        assert(state.stage == .start);

        state.start = parser.significant(parser.position);

        parser.open(.where_clause);
        parser.bump();

        if (!parser.at(.colon)) return;

        parser.record(.unexpected_token);
        parser.bump();
    }

    fn predicate_resume(parser: *Parser, state: *Predicate) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => return parser.predicate_open(state),
            .lifetimes => {
                state.start = parser.significant(parser.position);
                state.faults = parser.fault_count();
                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .typed => {
                if (parser.eat(.colon)) {
                    state.stage = .closed;

                    return parser.call(&.{ .type_bounds = .{} });
                }

                const equated = parser.eat(.equal) or parser.eat(.equal_equal);

                if (equated) {
                    state.stage = .equated;

                    return parser.call(&.{ .type_of = .{} });
                }

                parser.record(.expected_colon);
            },
            .equated => parser.record_unless(
                .{ .faults = state.faults, .position = state.start },
                .unexpected_token,
            ),
            .closed => {},
        }

        parser.events.finish();

        return .returned;
    }

    fn predicate_open(parser: *Parser, state: *Predicate) Resumed {
        assert(state.stage == .attributes);
        assert(state.checkpoint != null);

        const kind = parser.peek();
        const outlives = kind == .apostrophe and !is_plus(parser.ahead(2) orelse .error_token);

        if (outlives) {
            parser.events.start_at(state.checkpoint.?, .predicate_lifetime);
            parser.lifetime();

            if (parser.expect(.colon, .expected_colon)) parser.lifetime_bounds();

            parser.events.finish();

            return .returned;
        }

        if (!opens_a_type(kind)) {
            parser.record_unattached(state.start);

            return .returned;
        }

        parser.events.start_at(state.checkpoint.?, .predicate_type);
        state.stage = .lifetimes;

        return parser.call(&.{ .bound_lifetimes = .{} });
    }

    fn opens_a_misplaced_body(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.at(.paren_open)) return false;

        const opener = parser.significant(parser.position);
        const end = delimiter.balanced_end(parser.raw, opener);

        assert(end > opener);

        const follower = parser.kind_at(parser.significant_scan(end)) orelse return true;

        return follower == .semicolon or opens_an_item(follower);
    }

    fn chooses_generics(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().choose_generics_over_qpath(parser.significant(parser.position));
    }

    fn bound_lifetimes_resume(parser: *Parser, state: *BoundLifetimes) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.at(.for_keyword)) return .returned;

                parser.open(.bound_lifetimes);
                parser.bump();

                if (parser.expect_first(.less, .unexpected_token)) continue :stage .next;

                continue :stage .finished;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .greater)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .parameter;

                return parser.call(&.{ .generic_parameter = .{} });
            },
            .parameter => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect_first(.greater, .unexpected_token);

                continue :stage .finished;
            },
            .finished => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn type_bounds_resume(parser: *Parser, state: *TypeBounds) Resumed {
        assert(parser.task_count > 0);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .next => {
                if (!parser.bound_open(state)) return parser.bounds_close(state);

                if (state.stage == .separator) continue :stage .separator;
                return parser.call(&.{ .bound_lifetimes = .{} });
            },
            .binder => {
                if (parser.bound_binder(state)) |task| return parser.call(&task);

                continue :stage .separator;
            },
            .rebound => return parser.call(&parser.bound_path(state)),
            .path => {
                if (state.held != index_none) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.held },
                        .expected_identifier,
                    );
                }

                if (state.grouped) {
                    const continued = state.dynamic and parser.eat_first(.plus);

                    if (continued) {
                        state.stage = .remainder;

                        return parser.call(&.{ .type_bounds = .{} });
                    }

                    _ = parser.bound_group_close(state);
                }

                parser.events.finish();

                continue :stage .separator;
            },
            .remainder => {
                if (parser.bound_group_close(state)) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.start },
                        .unexpected_token,
                    );
                }

                parser.events.finish();

                continue :stage .separator;
            },
            .separator => {
                state.dynamic = false;
                state.stage = .next;
                state.typed = false;

                const continued = !state.plusless and parser.eat_first(.plus);

                if (!continued) return parser.bounds_close(state);

                state.plural = true;

                continue :stage .next;
            },
        }
    }

    fn bounds_close(parser: *Parser, state: *const TypeBounds) Resumed {
        assert(state.iteration <= parser.steps());

        parser.bounds_plural = state.plural;

        return .returned;
    }

    fn bound_binder(parser: *Parser, state: *TypeBounds) ?Task {
        assert(state.stage == .binder);
        assert(state.checkpoint != null);

        const modifiers = parser.bound_modifiers();

        if (modifiers.polarity != index_none) {
            const bound = state.held != index_none;

            const qualified = modifiers.constant != index_none or
                modifiers.asynchronous != index_none;

            const misplaced = qualified or bound;
            if (misplaced) parser.record_at(modifiers.polarity, .unexpected_token);
        }

        if (parser.at(.apostrophe)) {
            const position = modifiers.lifetime_fault() orelse state.held;

            assert(position != index_none);

            parser.record_at(position, .unexpected_token);
            parser.bound_leaf(state);
            state.stage = .separator;

            return null;
        }

        if (parser.at(.for_keyword)) {
            if (parser.ahead(1) == .less) {
                parser.record_at(parser.ahead_position(1), .unexpected_token);
            }

            state.stage = .rebound;

            return .{ .bound_lifetimes = .{} };
        }

        return parser.bound_path(state);
    }

    fn bound_group_close(parser: *Parser, state: *const TypeBounds) bool {
        assert(state.grouped);
        assert(state.start < parser.count());

        if (parser.expect(.paren_close, .unexpected_token)) return true;

        parser.drain(delimiter.balanced_end(parser.raw, state.start));

        return false;
    }

    fn bound_leaf(parser: *Parser, state: *const TypeBounds) void {
        assert(parser.at(.apostrophe) or parser.at(.use_keyword));
        assert(state.start < parser.count());

        const captured = parser.at(.use_keyword);

        if (captured) {
            parser.precise_capture();
        } else {
            parser.lifetime();
        }

        if (!state.grouped) return;
        if (!parser.bound_group_close(state)) return;

        const complete = captured and state.typed;
        if (complete) return;

        parser.record_unless(
            .{ .faults = state.faults, .position = state.start },
            .unexpected_token,
        );
    }

    fn bound_modifiers(parser: *Parser) BoundModifiers {
        assert(parser.position <= parser.count());

        var modifiers: BoundModifiers = .{};
        const constant = parser.significant(parser.position);

        if (parser.bound_constness()) modifiers.constant = constant;

        const asynchronous = parser.significant(parser.position);

        if (parser.bound_asyncness()) modifiers.asynchronous = asynchronous;

        const polarity = parser.significant(parser.position);
        const polar = parser.eat(.question) or parser.eat(.bang);

        if (polar) modifiers.polarity = polarity;

        return modifiers;
    }

    fn bound_asyncness(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (parser.eat(.async_keyword)) return true;
        if (parser.edition != .r2015) return false;
        if (!parser.word("async")) return false;
        if (!is_name(parser.peek_ahead(1))) return false;

        parser.record(.unexpected_token);
        parser.bump();

        return true;
    }

    fn bound_constness(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (parser.eat(.const_keyword)) return true;

        if (parser.eat(.tilde)) {
            _ = parser.expect(.const_keyword, .unexpected_token);

            return true;
        }

        if (!parser.opens_a_maybe_const()) return false;

        parser.bump();
        parser.bump();
        parser.bump();

        return true;
    }

    fn bound_open(parser: *Parser, state: *TypeBounds) bool {
        assert(state.stage == .next);
        assert(state.iteration <= parser.steps());

        if (state.iteration == parser.steps()) return false;

        state.iteration += 1;

        if (!opens_a_bound(parser.peek())) return false;

        if (parser.opens_a_dyn_type()) {
            parser.record(.unexpected_token);
            parser.bump();
            state.dynamic = true;
        }

        state.checkpoint = parser.anchor();
        state.faults = parser.fault_count();
        state.start = parser.significant(parser.position);
        state.grouped = parser.eat(.paren_open);

        const unbounded = parser.at(.apostrophe) or parser.at(.use_keyword);

        if (unbounded) {
            parser.bound_leaf(state);
            state.stage = .separator;

            return true;
        }

        state.held = if (parser.at(.for_keyword)) parser.ahead_position(1) else index_none;
        state.stage = .binder;

        return true;
    }

    fn bound_path(parser: *Parser, state: *TypeBounds) Task {
        assert(state.checkpoint != null);
        assert(state.stage == .binder or state.stage == .rebound);

        const kind = parser.peek();

        parser.events.start_at(state.checkpoint.?, .trait_bound);
        state.stage = .path;

        const typed = opens_a_type(kind) and !expression.opens_a_path(kind) and kind != .less;

        if (!typed) {
            state.held = index_none;

            return .{ .path = .{ .style = .type_of } };
        }

        state.held = parser.significant(parser.position);

        return .{ .type_of = .{ .plusless = true } };
    }

    fn type_of_resume(parser: *Parser, state: *TypeOf) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        stage: switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.emit();

                    return .returned;
                }

                state.stage = .opened;

                if (!parser.at(.pound)) continue :stage .opened;

                parser.record(.unexpected_token);

                return parser.call(&.{ .attributes = .{} });
            },
            .opened => {
                state.start = parser.significant(parser.position);
                state.faults = parser.fault_count();

                if (parser.type_of_open(state)) |task| return parser.call(&task);

                continue :stage .closed;
            },
            .node => {
                parser.events.finish();

                continue :stage .closed;
            },
            .unsafe_binder => {
                state.stage = .node;

                return parser.call(&.{ .type_of = .{} });
            },
            .typeof => {
                _ = parser.expect(.paren_close, .unexpected_token);

                parser.type_refuse(state);

                continue :stage .node;
            },
            .binder, .bound_path, .bounded, .pathed => {
                if (parser.type_of_bounded(state)) |task| return parser.call(&task);

                continue :stage .closed;
            },
            .closed => {
                const bounded = !state.plusless and parser.at_first(.plus);

                if (bounded) {
                    parser.bump();
                    state.stage = .summed;

                    return parser.call(&.{ .type_bounds = .{} });
                }
            },
            .summed => parser.type_refuse(state),
        }

        assert(parser.nesting > 0);

        parser.ascend();

        return .returned;
    }

    fn type_refuse(parser: *Parser, state: *const TypeOf) void {
        assert(state.start <= parser.count());
        assert(state.faults <= parser.fault_count());

        parser.record_unless(
            .{ .faults = state.faults, .position = state.start },
            .unexpected_token,
        );
    }

    fn type_of_bounded(parser: *Parser, state: *TypeOf) ?Task {
        assert(state.start <= parser.count());
        assert(parser.nesting > 0);

        switch (state.stage) {
            .binder => return parser.type_of_bound(state),
            .bound_path => {
                if (state.held != index_none) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.held },
                        .unexpected_token,
                    );
                }

                parser.events.finish();

                if (parser.type_of_object(state)) |task| return task;

                parser.enclose(state.checkpoint.?, .type_trait_object);
            },
            .bounded => {
                parser.events.finish();

                const ambiguous = state.plusless and parser.bounds_plural;

                if (ambiguous) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.start },
                        .unexpected_token,
                    );
                }
            },
            .pathed => {
                if (state.plusless) return null;
                if (!parser.at_first(.plus)) return null;

                const retagged = parser.events.retag(
                    state.checkpoint.?,
                    .{ .from = .type_path, .to = .trait_bound },
                );

                if (!retagged) return null;
                return parser.type_of_object(state);
            },
            else => unreachable,
        }

        return null;
    }

    fn type_of_open(parser: *Parser, state: *TypeOf) ?Task {
        assert(state.stage == .opened);
        assert(parser.nesting > 0);

        const kind = parser.current() orelse {
            parser.record(.expected_type);

            return null;
        };

        state.stage = .closed;

        switch (kind) {
            .ampersand => return parser.type_of_reference(state),
            .bang => {
                parser.wrap(.type_never);

                return null;
            },
            .bracket_open => return .{ .type_bracketed = .{} },
            .paren_open => return parser.type_of_group(state),
            .star => return parser.type_of_pointer(state),
            .typeof_keyword => return parser.type_of_typeof(state),
            .underscore => {
                parser.wrap(.type_infer);

                return null;
            },
            else => {},
        }

        if (parser.opens_a_builtin()) return .{ .builtin = .{ .kind = .type_macro } };

        if (parser.opens_a_bare_function()) {
            return .{ .bare_function = .{ .checkpoint = parser.anchor() } };
        }

        if (kind == .for_keyword) {
            state.checkpoint = parser.anchor();
            state.stage = .binder;

            return .{ .bound_lifetimes = .{} };
        }

        return parser.type_of_word(state, kind);
    }

    fn type_of_bound(parser: *Parser, state: *TypeOf) Task {
        assert(state.stage == .binder);
        assert(state.checkpoint != null);

        if (parser.opens_a_bare_function()) {
            state.stage = .closed;

            return .{ .bare_function = .{ .checkpoint = state.checkpoint.? } };
        }

        parser.events.start_at(state.checkpoint.?, .trait_bound);
        state.held = index_none;
        state.stage = .bound_path;

        const bounded = parser.at(.impl_keyword) or parser.opens_a_dyn_type();

        if (bounded) {
            state.held = parser.significant(parser.position);

            parser.bump();
        }

        return .{ .path = .{ .style = .type_of } };
    }

    fn type_of_group(parser: *Parser, state: *TypeOf) Task {
        assert(state.stage == .closed);
        assert(parser.at(.paren_open));

        if (state.plusless) return .{ .type_tuple = .{} };
        if (!parser.groups_a_bound()) return .{ .type_tuple = .{} };

        parser.open(.type_trait_object);
        state.stage = .node;

        return .{ .type_bounds = .{ .typed = true } };
    }

    fn type_of_pointer(parser: *Parser, state: *TypeOf) Task {
        assert(state.stage == .closed);
        assert(parser.at(.star));

        parser.open(.type_ptr);
        parser.bump();
        state.stage = .node;

        const qualified = parser.eat(.const_keyword) or parser.eat(.mut_keyword);

        if (!qualified) parser.record_at(state.start, .unexpected_token);

        return .{ .type_of = .{ .plusless = true } };
    }

    fn type_of_reference(parser: *Parser, state: *TypeOf) Task {
        assert(state.stage == .closed);
        assert(parser.at(.ampersand));

        parser.open(.type_reference);
        parser.bump();
        state.stage = .node;

        const named = parser.at(.apostrophe);

        parser.lifetime();

        const pinned = parser.word("pin") and parser.ahead(1) == .mut_keyword;
        const mutable = pinned or parser.at(.mut_keyword);

        parser.eat_pin_qualifier();

        const misplaced = parser.at(.apostrophe) and
            !is_plus(parser.ahead(2) orelse .error_token);

        const swapped = mutable and !named and misplaced;

        if (swapped) {
            parser.record_at(state.start, .unexpected_token);
            parser.lifetime();
        }

        const dynamic = parser.at(.dyn_keyword) and parser.ahead(1) == .mut_keyword;
        const bounded = dynamic and !mutable;

        if (bounded) {
            parser.record_at(state.start, .unexpected_token);
            parser.bump();
            parser.bump();
        }

        return .{ .type_of = .{ .plusless = true } };
    }

    fn type_of_typeof(parser: *Parser, state: *TypeOf) ?Task {
        assert(state.stage == .closed);
        assert(parser.at(.typeof_keyword));

        parser.open(.type_group);
        parser.bump();

        if (!parser.expect(.paren_open, .unexpected_token)) {
            parser.events.finish();

            return null;
        }

        state.stage = .typeof;

        return .{ .expression = .{ .required = true, .structures = true } };
    }

    fn type_of_word(parser: *Parser, state: *TypeOf, kind: Kind) ?Task {
        assert(state.stage == .closed);
        assert(kind.is_token());

        if (kind == .impl_keyword) return parser.type_of_implementation(state);

        if (parser.opens_a_dyn_type()) {
            parser.open(.type_trait_object);
            parser.bump();
            state.stage = .bounded;

            return .{ .type_bounds = .{ .dynamic = true } };
        }

        if (parser.at_first(.less)) return .{ .type_path = .{} };

        const qualified = kind == .const_keyword or kind == .mut_keyword;

        if (qualified) {
            if (parser.ahead(1) == .star) {
                parser.record(.unexpected_token);
                parser.open(.type_ptr);
                parser.bump();
                parser.bump();
                state.stage = .node;

                return .{ .type_of = .{} };
            }
        }

        if (expression.opens_a_path(kind)) {
            state.checkpoint = parser.anchor();
            state.stage = .pathed;

            return .{ .type_path = .{ .checkpoint = state.checkpoint } };
        }

        return parser.type_of_bare(state, kind);
    }

    fn type_of_bare(parser: *Parser, state: *TypeOf, kind: Kind) ?Task {
        assert(state.stage == .closed);
        assert(kind.is_token());

        switch (kind) {
            .apostrophe, .async_keyword, .const_keyword, .question, .tilde, .use_keyword => {
                parser.open(.type_trait_object);
                state.stage = .node;

                const unattached = kind == .apostrophe and
                    !is_plus(parser.ahead(2) orelse .error_token);

                if (unattached) parser.record(.expected_type);

                return .{ .type_bounds = .{ .plusless = state.plusless } };
            },
            .dot_dot_dot => {
                parser.record(.expected_type);
                parser.bump();

                return null;
            },
            .unsafe_keyword => {
                if (parser.ahead(1) == .less) {
                    parser.open(.type_group);
                    parser.bump();
                    state.stage = .unsafe_binder;

                    return .{ .generics = .{} };
                }
            },
            else => {
                if (parser.opens_a_maybe_const()) {
                    parser.open(.type_trait_object);
                    state.stage = .node;

                    return .{ .type_bounds = .{ .plusless = state.plusless } };
                }
            },
        }

        parser.record(.expected_type);

        return null;
    }

    fn type_of_implementation(parser: *Parser, state: *TypeOf) Task {
        assert(state.stage == .closed);
        assert(parser.at(.impl_keyword));

        parser.open(.type_impl_trait);
        parser.bump();
        state.stage = .bounded;

        if (parser.at(.apostrophe)) {
            if (is_name(parser.ahead(2) orelse .error_token)) parser.record(.unexpected_token);
        }

        return .{ .type_bounds = .{} };
    }

    fn opens_a_dyn_type(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (parser.at(.dyn_keyword)) return true;
        if (parser.edition != .r2015) return false;
        if (!parser.word("dyn")) return false;
        return parser.cursor().opens_a_dyn_bound_after(parser.significant(parser.position));
    }

    fn type_of_object(parser: *Parser, state: *TypeOf) ?Task {
        assert(state.checkpoint != null);
        assert(state.stage == .bound_path or state.stage == .pathed);

        if (state.plusless) return null;
        if (!parser.at_first(.plus)) return null;

        parser.events.start_at(state.checkpoint.?, .type_trait_object);
        _ = parser.eat_first(.plus);
        state.stage = .node;

        return .{ .type_bounds = .{} };
    }

    fn groups_a_bound(parser: *Parser) bool {
        assert(parser.at(.paren_open));

        if (parser.edition == .r2015) {
            const inner = parser.ahead_position(1);

            if (parser.word_at(inner, "dyn")) {
                if (parser.cursor().opens_a_dyn_bound_after(inner)) return false;
            }
        }

        return parser.cursor().groups_a_bound(parser.significant(parser.position));
    }

    fn bare_function_resume(parser: *Parser, state: *BareFunction) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .type_bare_fn);
                parser.bare_qualifiers();

                if (!parser.at(.less)) continue :stage .parameters;

                parser.skip_trivia();
                state.before = parser.position;
                state.faults = parser.fault_count();
                state.stage = .generics;

                return parser.call(&.{ .generics = .{} });
            },
            .generics => {
                parser.record_unless(
                    .{ .faults = state.faults, .position = state.before },
                    .unexpected_token,
                );

                continue :stage .parameters;
            },
            .parameters => {
                if (!parser.parameters_open()) continue :stage .result;

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .paren_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .argument;

                return parser.call(&.{
                    .bare_argument = .{ .first = state.iteration == 1 },
                });
            },
            .argument => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect(.paren_close, .unexpected_token);

                continue :stage .result;
            },
            .result => {
                state.stage = .finished;

                if (parser.eat(.r_arrow)) {
                    return parser.call(&.{ .type_of = .{ .plusless = true } });
                }

                continue :stage .finished;
            },
            .finished => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn bare_qualifiers(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (parser.at(.const_keyword)) {
            parser.record(.unexpected_token);
            parser.bump();
        }

        const asynchronous = parser.at(.async_keyword) or parser.word("async");

        if (asynchronous) {
            parser.record(.unexpected_token);
            parser.bump();
        }

        _ = parser.eat(.gen_keyword);
        _ = parser.eat(.unsafe_keyword) or parser.eat_word("safe");

        parser.abi();

        if (parser.expect(.fn_keyword, .unexpected_token)) return;

        if (parser.ahead(1) == .fn_keyword) {
            parser.bump();
            parser.bump();
        }
    }

    fn bare_argument_resume(parser: *Parser, state: *BareArgument) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                const misplaced = state.generic and parser.at(.pound);
                if (misplaced) parser.record(.unexpected_token);
                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.start = @min(parser.significant(parser.position), parser.count());
                state.faults = parser.fault_count();

                const kind = parser.bare_argument_kind();
                const variadic = kind == .bare_variadic;
                const misplaced = state.generic and variadic;
                const fault = parser.receiver_fault(state.first);

                if (fault) |held| parser.record_at(held, .unexpected_token);
                if (misplaced) parser.record(.unexpected_token);

                const named = parser.names_a_parameter();
                state.wrapped = named or !state.generic;

                if (state.wrapped) parser.events.start_at(state.checkpoint.?, kind);

                parser.bare_argument_name();

                if (!variadic) {
                    state.stage = if (named) .named else .typed;

                    return parser.call(&.{ .type_of = .{} });
                }

                parser.bump();
            },
            .named => {},
            .typed => {
                if (parser.at(.colon)) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.start },
                        .unexpected_token,
                    );

                    parser.bump();

                    return parser.call(&.{ .type_of = .{} });
                }
            },
        }

        if (state.wrapped) parser.events.finish();

        return .returned;
    }

    fn bare_argument_kind(parser: *Parser) Kind {
        assert(parser.position <= parser.count());

        if (parser.at(.dot_dot_dot)) return .bare_variadic;
        if (!parser.names_a_parameter()) return .bare_fn_arg;

        const from = parser.significant(parser.position);
        var position = from;

        for (0..parameter_prefix_max) |_| {
            if (parser.kind_at(position) == .colon) break;

            position = parser.significant_scan(position + 1);
        }

        assert(position > from);

        const typed = parser.kind_at(parser.significant_scan(position + 1));

        return if (typed == .dot_dot_dot) .bare_variadic else .bare_fn_arg;
    }

    fn bare_argument_name(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (!parser.names_a_parameter()) {
            const received = parser.at(.mut_keyword) and parser.ahead(1) == .self_lower;

            if (received) parser.bump();

            return;
        }

        const start = parser.significant(parser.position);
        const referenced = parser.eat(.ampersand);

        if (referenced) _ = parser.eat(.ampersand);

        const mutable = parser.eat(.mut_keyword);
        const name = parser.peek();
        const bound = is_name(name) or name == .self_lower;
        const placed = is_segment(name) or name == .underscore;
        const unbound = mutable and !referenced and !bound;

        if (unbound) parser.record_at(start, .unexpected_token);
        if (!placed) parser.record(.expected_identifier);
        if (name != .colon) parser.wrap(.ident);

        assert(parser.at(.colon));

        parser.bump();
    }

    fn names_a_parameter(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().names_a_parameter(parser.significant(parser.position));
    }

    fn type_bracketed_resume(parser: *Parser, state: *TypeBracketed) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();

                parser.bump();
                state.stage = .element;

                return parser.call(&.{ .type_of = .{} });
            },
            .element => {
                if (parser.eat(.semicolon)) {
                    state.stage = .length;

                    return parser.call(&.{
                        .expression = .{ .required = true, .structures = true },
                    });
                }

                parser.bracket_expect_close();
                parser.enclose(state.checkpoint.?, .type_slice);
            },
            .length => {
                parser.bracket_expect_close();
                parser.enclose(state.checkpoint.?, .type_array);
            },
        }

        return .returned;
    }

    fn bracket_expect_close(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (parser.eat(.bracket_close)) return;
        if (parser.current() == null) return;

        parser.record_expected(.unexpected_token, .bracket_close);
    }

    fn type_tuple_resume(parser: *Parser, state: *TypeTuple) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();

                parser.bump();

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .paren_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .element;

                return parser.call(&.{ .type_of = .{} });
            },
            .element => {
                state.elements += 1;

                if (!parser.eat(.comma)) continue :stage .closed;

                state.commas += 1;

                if (parser.position == state.before) parser.emit();

                continue :stage .next;
            },
            .closed => {
                _ = parser.eat(.paren_close);

                const single = state.elements == 1 and state.commas == 0;
                const kind: Kind = if (single) .type_paren else .type_tuple;

                parser.enclose(state.checkpoint.?, kind);

                return .returned;
            },
        }
    }

    fn type_path_resume(parser: *Parser, state: *TypePath) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                if (state.checkpoint == null) state.checkpoint = parser.anchor();

                if (parser.at_first(.less)) {
                    state.stage = .qualified;

                    return parser.call(&.{ .qualified_path = .{ .style = .type_of } });
                }

                state.stage = .path;

                return parser.call(&.{ .path = .{ .style = .type_of } });
            },
            .qualified => parser.enclose(state.checkpoint.?, .type_path),
            .path => {
                if (parser.eat(.bang)) {
                    parser.skip_group();
                    parser.enclose(state.checkpoint.?, .macro);
                    parser.enclose(state.checkpoint.?, .type_macro);
                } else {
                    parser.enclose(state.checkpoint.?, .type_path);
                }
            },
        }

        return .returned;
    }

    fn qualified_path_resume(parser: *Parser, state: *QualifiedPath) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                parser.skip_trivia();
                _ = parser.eat_first(.less);
                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .typed => {
                state.stage = .segments;

                if (parser.eat(.as_keyword)) {
                    parser.open(.path);
                    _ = parser.eat(.colon_colon);

                    return parser.call(&.{
                        .path_segments = .{ .closing = true, .style = state.style },
                    });
                }

                const closed = parser.expect(.greater, .unexpected_token);

                parser.open(.path);

                const separated = closed and parser.qualified_separated();

                if (separated) {
                    return parser.call(&.{ .path_segments = .{ .style = state.style } });
                }

                parser.events.finish();
            },
            .segments => parser.events.finish(),
        }

        return .returned;
    }

    fn qualified_separated(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        if (parser.couples_an_import()) return false;
        return parser.expect(.colon_colon, .unexpected_token);
    }

    fn couples_an_import(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.at(.colon_colon)) return false;

        const next = parser.ahead(1);

        return next == .brace_open or next == .star;
    }

    fn path_resume(parser: *Parser, state: *Path) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                parser.open(.path);
                _ = parser.eat(.colon_colon);
                state.stage = .segments;

                return parser.call(&.{ .path_segments = .{ .style = state.style } });
            },
            .segments => {
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn path_segments_resume(parser: *Parser, state: *PathSegments) Resumed {
        assert(parser.task_count > 0);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .next => {
                if (state.iteration == parser.steps()) return .returned;

                state.iteration += 1;

                if (!is_segment(parser.peek())) {
                    parser.record(.expected_identifier);

                    return .returned;
                }

                parser.open(.path_segment);
                parser.wrap(.ident);
                state.angled = false;
                state.stage = .segment;

                const style: PathStyle = if (state.closing) .type_of else state.style;

                if (parser.segment_arguments(style)) |task| {
                    state.angled = task == .generic_arguments;

                    return parser.call(&task);
                }

                continue :stage .segment;
            },
            .segment => {
                parser.events.finish();

                const ambiguous = state.angled and !state.closing and state.style != .type_of;

                if (ambiguous) parser.skip_angles(.colon_colon);

                const coupled = parser.at(.colon_colon) and !parser.couples_an_import();

                if (coupled) {
                    parser.bump();

                    if (parser.at(.colon)) {
                        parser.record(.unexpected_token);
                        parser.bump();
                    }

                    continue :stage .next;
                }

                if (!state.closing) return .returned;

                state.closing = false;

                if (!parser.expect(.greater, .unexpected_token)) return .returned;
                if (!parser.qualified_separated()) return .returned;

                continue :stage .next;
            },
        }
    }

    fn segment_arguments(parser: *Parser, style: PathStyle) ?Task {
        assert(parser.position <= parser.count());

        if (style == .module) return null;

        const direct = style == .type_of and
            (parser.at(.less) or parser.at(.paren_open));

        if (!direct) {
            if (!parser.at(.colon_colon)) return null;

            const next = parser.ahead(1);
            const argued = next == .less or next == .paren_open;
            if (!argued) return null;

            parser.bump();
        }

        if (parser.at(.less)) return .{ .generic_arguments = .{} };

        assert(parser.at(.paren_open));

        return .{ .parenthesized_arguments = .{} };
    }

    fn skip_angles(parser: *Parser, end: Kind) void {
        assert(end == .colon_colon or end == .paren_open);
        assert(parser.position <= parser.count());

        if (!parser.at(.greater)) return;

        var position = parser.significant(parser.position);

        for (0..parser.steps()) |_| {
            if (parser.kind_at(position) != .greater) break;

            position = parser.significant_scan(position + 1);
        }

        if (parser.kind_at(position) != end) return;

        parser.record(.unexpected_token);
        parser.drain(position);
    }

    fn parenthesized_arguments_resume(
        parser: *Parser,
        state: *ParenthesizedArguments,
    ) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.eat(.paren_open)) return .returned;
                if (!parser.eat(.dot_dot)) continue :stage .next;

                _ = parser.expect(.paren_close, .unexpected_token);

                return .returned;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .paren_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .argument;

                return parser.call(&.{
                    .bare_argument = .{ .first = state.iteration == 1, .generic = true },
                });
            },
            .argument => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect(.paren_close, .unexpected_token);
                state.stage = .done;

                if (parser.eat(.r_arrow)) {
                    return parser.call(&.{ .type_of = .{ .plusless = true } });
                }

                return .returned;
            },
            .done => return .returned,
        }
    }

    fn generic_arguments_resume(parser: *Parser, state: *GenericArguments) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.eat_first(.less)) return .returned;

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .greater)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .argument;

                return parser.call(&.{ .generic_argument = .{} });
            },
            .argument => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect_first(.greater, .unexpected_token);

                return .returned;
            },
        }
    }

    fn generic_argument_resume(parser: *Parser, state: *GenericArgument) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.stage = .attributes;

                parser.refuse_a_doc();

                if (parser.at(.pound)) {
                    parser.record(.unexpected_token);

                    return parser.call(&.{ .attributes = .{} });
                }

                return parser.generic_argument_open(state);
            },
            .attributes => return parser.generic_argument_open(state),
            .arguments => return parser.generic_argument_bind(state),
            .bound => {
                const associated = parser.at(.colon) or parser.at(.equal);

                if (associated) {
                    parser.record_unless(
                        .{ .faults = state.faults, .position = state.start },
                        .unexpected_token,
                    );
                }
            },
            .constraint => parser.enclose(state.checkpoint.?, .constraint),
            .assoc_const => parser.enclose(state.checkpoint.?, .assoc_const),
            .assoc_type => parser.enclose(state.checkpoint.?, .assoc_type),
            .done => {},
        }

        return .returned;
    }

    fn generic_argument_bind(parser: *Parser, state: *GenericArgument) Resumed {
        assert(state.stage == .arguments);
        assert(state.checkpoint != null);

        parser.bump();

        if (!state.associated) {
            state.stage = .constraint;

            return parser.call(&.{ .type_bounds = .{} });
        }

        parser.refuse_a_doc();

        if (parser.at(.pound)) {
            parser.record(.unexpected_token);

            return parser.call(&.{ .attributes = .{} });
        }

        state.stage = .assoc_const;

        if (parser.constant_ahead()) return parser.call(&.{ .constant_argument = .{} });

        state.stage = .assoc_type;

        if (parser.at(.apostrophe)) {
            if (!is_plus(parser.ahead(2) orelse .error_token)) {
                parser.record(.expected_type);
                parser.lifetime();

                return .called;
            }
        }

        if (opens_a_type(parser.peek())) return parser.call(&.{ .type_of = .{} });

        if (parser.opens_an_expression()) {
            parser.record(.expected_type);
        } else {
            parser.record_behind(.expected_type);
        }

        return .called;
    }

    fn refuse_a_doc(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        parser.skip_trivia();

        if (parser.doc_pending != index_none) {
            parser.record_at(parser.doc_pending, .unexpected_token);
            parser.doc_pending = index_none;
        }
    }

    fn generic_argument_open(parser: *Parser, state: *GenericArgument) Resumed {
        assert(state.stage == .attributes);
        assert(parser.position <= parser.count());

        const kind = parser.peek();

        state.stage = .done;

        if (kind == .apostrophe) {
            if (!is_plus(parser.ahead(2) orelse .error_token)) {
                parser.lifetime();

                return .returned;
            }
        }

        if (is_segment(kind)) {
            const behind = parser.binding_after();
            const bound = behind == .equal or behind == .colon;

            if (bound) {
                state.checkpoint = parser.anchor();
                state.associated = behind == .equal;
                state.stage = .arguments;

                parser.wrap(.ident);

                const parted = parser.eat(.colon_colon);
                const spaced = parted and parser.at(.colon);
                if (spaced) parser.record(.unexpected_token);
                if (parser.at(.less)) return parser.call(&.{ .generic_arguments = .{} });
                if (parser.at(.paren_open)) {
                    return parser.call(&.{ .parenthesized_arguments = .{} });
                }
                return .called;
            }
        }

        if (parser.constant_ahead()) return parser.call(&.{ .constant_argument = .{} });

        if (!opens_a_type(kind)) {
            parser.record_expected(.unexpected_token, .greater);

            return .returned;
        }

        if (kind == .for_keyword) {
            state.start = parser.significant(parser.position);
            state.faults = parser.fault_count();
            state.stage = .bound;
        }

        return parser.call(&.{ .type_of = .{} });
    }

    fn binding_after(parser: *Parser) ?Kind {
        assert(parser.position <= parser.count());

        return parser.cursor().binding_after(parser.significant(parser.position));
    }

    fn block_resume(parser: *Parser, state: *Block) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                if (!parser.descend()) {
                    parser.emit();

                    return .returned;
                }

                parser.open(.block);
                _ = parser.expect(.brace_open, .unexpected_token);
                state.stage = .next;

                if (state.inner) return parser.call(&.{ .attributes = .{ .inner = true } });

                continue :stage .next;
            },
            .next => {
                if (parser.list_closed(&state.iteration, .brace_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .statement;

                return parser.call(&.{ .statement = .{} });
            },
            .statement => {
                parser.progress_force(state.before);

                continue :stage .next;
            },
            .closed => {
                _ = parser.eat(.brace_close);

                parser.events.finish();

                assert(parser.nesting > 0);

                parser.ascend();

                return .returned;
            },
        }
    }

    fn statement_resume(parser: *Parser, state: *Statement) Resumed {
        assert(parser.task_count > 0);
        assert(state.start <= parser.position);

        switch (state.stage) {
            .start => return parser.statement_open(state),
            .invocation => {
                state.stage = .done;

                return parser.call(&macro_item_of(state.checkpoint.?, .stmt_macro));
            },
            .attributes => {
                const scoped = parser.at(.super_keyword) and parser.peek_ahead(1) == .let_keyword;

                if (scoped) parser.bump();

                if (parser.at(.let_keyword)) {
                    state.stage = .done;

                    return parser.call(&.{ .local = .{ .checkpoint = state.checkpoint.? } });
                }

                const attributed = parser.position > state.start;
                const ended = parser.at(.brace_close) or parser.at(.semicolon);
                const dangling = attributed and ended;

                if (dangling) {
                    parser.record_unattached(state.start);
                    _ = parser.eat(.semicolon);

                    return .returned;
                }

                state.stage = .valued;

                if (parser.opens_a_block_like()) return parser.call(&.{ .block_statement = .{} });

                return parser.call(&.{
                    .expression = .{
                        .required = true,
                        .statement_expression = true,
                        .structures = true,
                    },
                });
            },
            .valued => {
                if (parser.finished.is_block) {
                    _ = parser.eat(.semicolon);
                } else {
                    const ended = parser.at(.brace_close) or parser.current() == null;

                    if (!ended) parser.expect_semicolon();
                }
            },
            .done => {},
        }

        return .returned;
    }

    fn statement_open(parser: *Parser, state: *Statement) Resumed {
        assert(state.stage == .start);
        assert(parser.position <= parser.count());

        if (parser.eat(.semicolon)) return .returned;
        if (parser.current() == null) return .returned;

        if (parser.opens_a_statement_item()) {
            state.stage = .done;

            return parser.call(&.{ .item = .{ .before = parser.position, .statement = true } });
        }

        state.stage = .attributes;

        if (parser.opens_a_statement_macro()) state.stage = .invocation;

        state.checkpoint = parser.anchor();
        state.start = parser.position;

        return parser.call(&.{ .attributes = .{} });
    }

    fn block_statement_resume(parser: *Parser, state: *BlockStatement) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        switch (state.stage) {
            .start => {
                state.held = parser.anchor();
                state.stage = .block;

                return parser.call(&.{ .block_expression = .{ .checkpoint = state.held.? } });
            },
            .block => {
                const continued = parser.at(.dot) or parser.at(.question);

                parser.finished = .{ .is_block = true, .kind = .expr_block };
                state.stage = .done;

                if (continued) {
                    return parser.call(&.{
                        .expression = .{
                            .continued = state.held,
                            .statement_expression = true,
                            .structures = true,
                        },
                    });
                }
            },
            .done => {},
        }

        return .returned;
    }

    fn local_resume(parser: *Parser, state: *Local) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        stage: switch (state.stage) {
            .start => {
                parser.events.start_at(state.checkpoint, .local);
                parser.bump();
                state.held = parser.anchor();
                state.start = parser.position;
                state.stage = .pattern;

                return parser.call(&.{ .pattern = .{ .sole = true } });
            },
            .pattern => {
                if (parser.pattern_alternated) parser.record_at(state.start, .unexpected_token);

                state.stage = .typed;

                if (parser.eat(.colon)) return parser.call(&.{ .type_of = .{} });

                continue :stage .initializer;
            },
            .typed => {
                parser.enclose(state.held.?, .pat_type);

                continue :stage .initializer;
            },
            .initializer => {
                if (!parser.eat(.equal)) continue :stage .closed;

                state.start = parser.significant(parser.position);
                state.stage = .valued;

                return parser.call(&.{
                    .expression = .{ .required = true, .structures = true },
                });
            },
            .valued => {
                if (!parser.at(.else_keyword)) continue :stage .closed;

                parser.local_diverging(state);
                parser.bump();
                state.held = parser.anchor();
                state.stage = .diverged;

                return parser.call(&.{ .block = .{ .inner = false } });
            },
            .diverged => {
                parser.enclose(state.held.?, .expr_block);

                continue :stage .closed;
            },
            .closed => {
                parser.expect_semicolon();
                parser.events.finish();

                return .returned;
            },
        }
    }

    fn local_diverging(parser: *Parser, state: *const Local) void {
        assert(state.stage == .valued);
        assert(parser.at(.else_keyword));

        const held = parser.previous().?;

        if (parser.raw[held] == .brace_close) {
            parser.record_at(held, .unexpected_token);
        } else if (parser.finished.is_lazy_bool) {
            parser.record_at(state.start, .unexpected_token);
        } else {}
    }

    fn block_expression_resume(parser: *Parser, state: *BlockExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                state.stage = .closed;

                if (parser.block_expression_open(state)) |task| return parser.call(&task);
            },
            .condition => {
                state.stage = .wrapped;

                return parser.call(&.{ .block = .{} });
            },
            .pattern => {
                parser.iterable_open();
                state.stage = .condition;

                return parser.call(&.{
                    .expression = .{ .required = true, .structures = false },
                });
            },
            .wrapped => {
                parser.enclose(state.checkpoint, state.kind);

                const caught = state.kind == .expr_try_block and parser.word("catch");

                if (caught) {
                    parser.record(.unexpected_token);
                    parser.bump();
                }
            },
            .closed => {},
        }

        if (state.operand) {
            parser.push_value_full(.{
                .checkpoint = state.checkpoint,
                .is_block = state.kind != .expr_async,
            });
            parser.returned = .operator;
        }

        return .returned;
    }

    fn iterable_open(parser: *Parser) void {
        assert(parser.position > 0);
        assert(parser.position <= parser.count());

        if (parser.eat(.in_keyword)) return;

        const misled = parser.word("of") or parser.at(.equal);

        if (misled) {
            parser.record_expected(.unexpected_token, .in_keyword);
            parser.bump();
        } else {
            parser.record_behind_expected(.unexpected_token, .in_keyword);
        }
    }

    fn block_expression_open(parser: *Parser, state: *BlockExpression) ?Task {
        assert(state.stage == .closed);
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return null;

        switch (kind) {
            .if_keyword => return .{ .if_expression = .{ .checkpoint = state.checkpoint } },
            .match_keyword => return .{ .match_expression = .{ .checkpoint = state.checkpoint } },
            .while_keyword => {
                parser.bump();
                state.kind = .expr_while;
                state.stage = .condition;

                return .{
                    .expression = .{ .allow_let = true, .required = true, .structures = false },
                };
            },
            .for_keyword => {
                parser.bump();
                _ = parser.eat(.await_keyword);
                state.kind = .expr_for_loop;
                state.stage = .pattern;

                return .{ .pattern = .{ .guarded = true, .sole = true } };
            },
            else => {},
        }

        state.stage = .wrapped;

        if (parser.opens_a_generator()) {
            parser.bump();
            _ = parser.eat(.move_keyword) or parser.eat(.use_keyword);
            state.kind = .expr_async;

            return .{ .block = .{} };
        }

        if (parser.try_block_open(state, kind)) |task| return task;

        state.kind = block_kind_of(kind) orelse {
            state.stage = .closed;

            return null;
        };

        if (kind != .brace_open) parser.bump();

        if (kind == .async_keyword) {
            _ = parser.eat(.gen_keyword);
            _ = parser.eat(.move_keyword) or parser.eat(.use_keyword);
        }

        return .{ .block = .{} };
    }

    fn try_block_open(parser: *Parser, state: *BlockExpression, kind: Kind) ?Task {
        assert(state.stage == .wrapped);
        assert(parser.position <= parser.count());

        if (kind != .try_keyword) return null;
        if (!parser.word_at(parser.ahead_position(1), "bikeshed")) return null;

        parser.bump();
        parser.bump();
        state.kind = .expr_try_block;
        state.stage = .condition;

        return .{ .type_of = .{} };
    }

    fn if_expression_resume(parser: *Parser, state: *IfExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());

        switch (state.stage) {
            .start => {
                state.start = parser.significant(parser.position);
                parser.bump();
                state.stage = .condition;

                return parser.call(&.{
                    .expression = .{ .allow_let = true, .required = true, .structures = false },
                });
            },
            .condition => {
                state.stage = .block;

                if (parser.at(.brace_open)) return parser.call(&.{ .block = .{ .inner = false } });

                parser.record_unblocked(state);

                if (parser.eat(.else_keyword)) return parser.if_alternative(state);
            },
            .block => {
                if (parser.eat(.else_keyword)) return parser.if_alternative(state);
            },
            .chained => parser.ascend(),
            .alternative => parser.enclose(state.held.?, .expr_block),
        }

        parser.enclose(state.checkpoint, .expr_if);

        return .returned;
    }

    fn record_unblocked(parser: *Parser, state: *const IfExpression) void {
        assert(state.start < parser.position);
        assert(!parser.at(.brace_open));

        const kind = parser.finished.kind orelse .error_node;
        const braced = parser.raw[parser.previous().?] == .brace_close;
        const chained = kind == .expr_binary and braced;
        const continued = chained or parser.at(.else_keyword);

        if (kind == .expr_block) {
            parser.record_after(state.start, .expected_expression);
        } else if (continued) {
            parser.record_late(state.start, .unexpected_token);
        } else {
            parser.record_expected(.unexpected_token, .brace_open);
        }
    }

    fn if_alternative(parser: *Parser, state: *IfExpression) Resumed {
        assert(state.stage == .block);
        assert(parser.position <= parser.count());

        if (parser.at(.if_keyword)) {
            if (!parser.descend()) {
                parser.enclose(state.checkpoint, .expr_if);

                return .returned;
            }

            state.held = parser.anchor();
            state.stage = .chained;

            return parser.call(&.{ .if_expression = .{ .checkpoint = state.held.? } });
        }

        state.held = parser.anchor();
        state.stage = .alternative;

        return parser.call(&.{ .block = .{ .inner = false } });
    }

    fn match_expression_resume(parser: *Parser, state: *MatchExpression) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                parser.bump();
                state.stage = .scrutinee;

                return parser.call(&.{
                    .expression = .{ .required = true, .structures = false },
                });
            },
            .scrutinee => {
                if (!parser.expect(.brace_open, .unexpected_token)) continue :stage .finished;

                state.stage = .next;

                return parser.call(&.{ .attributes = .{ .inner = true } });
            },
            .next => {
                parser.arms_undocumented();

                if (parser.list_closed(&state.iteration, .brace_close)) continue :stage .closed;

                state.before = parser.position;
                state.stage = .arm;

                return parser.call(&.{ .arm = .{} });
            },
            .arm => {
                if (parser.position == state.before) parser.emit();

                continue :stage .next;
            },
            .closed => {
                _ = parser.eat(.brace_close);

                continue :stage .finished;
            },
            .finished => {
                parser.enclose(state.checkpoint, .expr_match);

                if (state.operand) {
                    parser.push_value_full(.{ .checkpoint = state.checkpoint, .is_block = true });
                    parser.returned = .operator;
                }

                return .returned;
            },
        }
    }

    fn arms_undocumented(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        if (!parser.at(.brace_close)) return;

        const closer = parser.significant(parser.position);

        if (parser.cursor().attribute_last(.{ .end = closer, .from = parser.position }) == null) {
            return;
        }

        parser.record_at(closer, .unexpected_token);
        parser.drain(closer);
        parser.doc_pending = index_none;
    }

    fn arm_resume(parser: *Parser, state: *Arm) Resumed {
        assert(parser.task_count > 0);
        assert(parser.position <= parser.count());

        stage: switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.start = parser.significant(parser.position);
                state.stage = .pattern;

                return parser.call(&.{ .pattern = .{ .sole = true } });
            },
            .pattern => {
                state.has_never = parser.pattern_never_position != index_none and
                    parser.pattern_never_position >= state.start and
                    parser.pattern_never_position < parser.position;
                state.stage = .guard;

                const guarded = parser.pattern_guarded_start == state.start and
                    parser.pattern_guarded_end == parser.position;

                if (guarded) parser.record_at(state.start, .unexpected_token);
                if (!parser.eat(.if_keyword)) continue :stage .guard;

                return parser.call(&.{
                    .expression = .{
                        .allow_let = true,
                        .chained = true,
                        .required = true,
                        .structures = true,
                    },
                });
            },
            .guard => {
                if (parser.arm_body(state)) |task| return parser.call(&task);
            },
            .body => parser.arm_close(state),
        }

        parser.enclose(state.checkpoint.?, .arm);

        return .returned;
    }

    fn arm_body(parser: *Parser, state: *Arm) ?Task {
        assert(state.stage == .guard);
        assert(state.checkpoint != null);

        const bare = parser.at(.brace_close) or parser.at(.comma);

        if (bare) {
            if (!state.has_never) parser.record_late(state.start, .unexpected_token);

            _ = parser.eat(.comma);

            return null;
        }

        const arrowed = parser.at(.fat_arrow);
        const bodyless = state.has_never and !arrowed;

        if (bodyless) {
            parser.arm_separate();

            return null;
        }

        _ = parser.expect(.fat_arrow, .unexpected_token);

        state.stage = .body;
        state.start = parser.significant(parser.position);

        parser.skip_operand_trivia();

        if (parser.opens_a_block_like()) return .{ .block_statement = .{} };

        return .{
            .expression = .{
                .required = arrowed,
                .statement_expression = true,
                .structures = true,
            },
        };
    }

    fn arm_close(parser: *Parser, state: *const Arm) void {
        assert(state.stage == .body);
        assert(state.start <= parser.count());

        if (parser.eat(.comma)) return;

        const separated = parser.finished.is_block or parser.at(.brace_close);
        if (separated) return;

        if (!parser.at(.semicolon)) {
            parser.arm_separate();

            return;
        }

        const held = parser.significant(parser.position);
        const listed = parser.kind_at(parser.significant_scan(held + 2)) == .comma;

        parser.record_at(if (listed) held else state.start, .unexpected_token);
        parser.bump();
    }

    fn arm_separate(parser: *Parser) void {
        assert(!parser.at(.comma));
        assert(parser.position > 0);

        const position = parser.significant(parser.position);

        if (parser.cursor().precedes_an_arm(position)) {
            parser.record_behind_expected(.unexpected_token, .comma);
        } else {
            parser.record_expected(.unexpected_token, .comma);
        }
    }

    fn expression_resume(parser: *Parser, state: *Expression) Resumed {
        assert(parser.task_count > 0);

        stage: switch (state.stage) {
            .start => {
                if (!parser.expression_open(state)) return .returned;

                continue :stage .machine;
            },
            .machine => {
                if (state.iteration == machine_step_max) continue :stage .finished;

                state.iteration += 1;
                state.before = parser.progress();

                const advance = if (state.operand)
                    parser.operand_step(state.frames_base)
                else
                    parser.operator_step(state.frames_base);

                switch (advance) {
                    .call => |task| {
                        state.stage = .resumed;

                        return parser.call(&task);
                    },
                    .step => |step| parser.returned = step,
                }

                continue :stage .resumed;
            },
            .resumed => {
                if (parser.returned != .done) {
                    state.operand = parser.returned == .operand;

                    continue :stage .progressed;
                }

                if (!state.operand) continue :stage .finished;

                switch (parser.operator_step(state.frames_base)) {
                    .call => |task| {
                        state.stage = .fallback;

                        return parser.call(&task);
                    },
                    .step => |step| parser.returned = step,
                }

                continue :stage .fallback;
            },
            .fallback => {
                if (parser.returned == .done) continue :stage .finished;

                state.operand = parser.returned == .operand;

                continue :stage .progressed;
            },
            .progressed => {
                if (parser.progressed(state.before)) continue :stage .machine;

                continue :stage .finished;
            },
            .finished => {
                parser.expression_close(state);

                return .returned;
            },
        }
    }

    fn expression_open(parser: *Parser, state: *Expression) bool {
        assert(state.stage == .start);
        assert(parser.frame_count <= expression.depth_max);

        const continued = state.continued != null;

        parser.finished = .{};

        if (!parser.descend()) {
            if (!continued) parser.emit();

            return false;
        }

        state.frames_base = parser.frame_count;
        state.values_base = parser.value_count;

        if (!continued) parser.skip_operand_trivia();

        const checkpoint = if (continued) state.continued else parser.anchor();
        const chained = state.chained or parser.edition.at_least(.r2024);
        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.element_values = parser.value_count;
        frame.flags = (if (state.allow_let) frame_allow_let else 0) |
            (if (chained) frame_chained else 0) |
            (if (state.constant) frame_constant else 0) |
            (if (state.statement_expression) frame_statement else 0) |
            (if (state.structures) frame_structures else 0);
        frame.values = parser.value_count;
        frame.variant = .top;

        if (!parser.push_frame(frame)) {
            parser.ascend();

            return false;
        }

        if (continued) {
            parser.push_value(checkpoint.?);
            state.operand = false;
        }

        return true;
    }

    fn expression_close(parser: *Parser, state: *const Expression) void {
        assert(parser.frame_count > state.frames_base);
        assert(parser.nesting > 0);

        const empty = parser.frame_count == state.frames_base + 1 and
            parser.value_count == state.values_base;

        if (parser.outcome == .complete) parser.expression_unclosed(state);

        parser.reduce_above(state.frames_base + 1);

        const valued = parser.value_count > state.values_base;

        if (valued) {
            const last = parser.values[state.values_base];

            parser.finished = .{
                .is_block = last.is_block,
                .is_lazy_bool = last.is_lazy_bool,
                .kind = parser.events.outermost(last.checkpoint),
            };
        } else {
            parser.finished = .{};
        }

        const missing = state.required and empty;

        if (missing) {
            if (parser.outcome == .complete) parser.record(.expected_expression);
        }

        parser.frame_count = state.frames_base;
        parser.value_count = state.values_base;

        parser.ascend();
    }

    fn expression_unclosed(parser: *Parser, state: *const Expression) void {
        assert(parser.outcome == .complete);
        assert(parser.frame_count > state.frames_base);

        var held: ?u32 = null;
        var index = parser.frame_count;

        while (index > state.frames_base + 1) {
            index -= 1;

            const frame = &parser.frames[index];
            if (!frame.is_bracketed()) continue;

            if (held == null) parser.record_expected(.unexpected_token, frame.closer);

            held = index;
        }

        const outer = held orelse return;
        const closer = parser.frames[outer].closer;
        const end = delimiter.balanced_end(parser.raw, parser.frames[outer].opener);

        parser.reduce_above(outer + 1);

        const enclosed = end > parser.position and parser.raw[end - 1] == closer;
        if (enclosed) parser.drain(end);
    }

    fn operand_step(parser: *Parser, base: u32) Advance {
        assert(base < parser.frame_count);

        const group = parser.innermost_group(base);

        assert(group < parser.frame_count);

        const frame = &parser.frames[group];

        const fresh = frame.variant == .@"struct" and frame.stage == 0 and
            parser.frame_count == group + 1 and parser.value_count == frame.element_values;

        if (fresh) parser.skip_trivia() else parser.skip_operand_trivia();

        const kind = parser.current() orelse return .{ .step = .done };
        if (fresh) return .{ .call = .{ .struct_field = .{ .group = group } } };

        return parser.operand_of(kind, base);
    }

    fn operand_of(parser: *Parser, kind: Kind, base: u32) Advance {
        assert(base < parser.frame_count);
        assert(kind.is_token());
        assert(parser.position == parser.significant_next);

        if (parser.opens_a_closure()) return .{ .call = .{ .closure = .{} } };

        if (parser.opens_a_builtin()) {
            return .{ .call = .{ .builtin = .{ .kind = .expr_macro } } };
        }

        const step: Step = switch (kind) {
            .pound => return .{ .call = .{ .attributes = .{ .step = .operand } } },
            .ampersand => parser.reference(),
            .apostrophe => return parser.labelled(),
            .bang, .minus, .move_keyword, .star => parser.unary(),
            .become_keyword => parser.jump(.{ .kind = .expr_yield, .required = true }),
            .bracket_open => parser.open_group(.array, parser.anchor()),
            .break_keyword => parser.jump_break(),
            .continue_keyword => parser.jump_continue(),
            .dot_dot, .dot_dot_equal => parser.range_prefix(),
            .let_keyword => return parser.let_open(base),
            .paren_open => parser.open_group(.paren, parser.anchor()),
            .return_keyword => parser.jump(.{ .kind = .expr_return }),
            .underscore => parser.infer(),
            .yield_keyword => parser.jump(.{ .kind = .expr_yield }),
            else => return parser.operand_other(kind),
        };

        return .{ .step = step };
    }

    fn let_open(parser: *Parser, base: u32) Advance {
        assert(base < parser.frame_count);
        assert(parser.at(.let_keyword));

        const position = parser.significant(parser.position);
        const fault = parser.let_fault(.{ .base = base, .position = position });

        if (fault) |held| parser.record_at(held, .expected_expression);

        return .{ .call = .{ .let_operand = .{ .faulted = fault != null } } };
    }

    fn let_fault(parser: *const Parser, bounds: struct { base: u32, position: u32 }) ?u32 {
        assert(bounds.base < parser.frame_count);
        assert(bounds.position < parser.count());

        const flags = parser.frames[bounds.base].flags;
        if ((flags & frame_allow_let) == 0) return bounds.position;

        var disjoined: ?u32 = null;

        for (parser.frames[bounds.base + 1 .. parser.frame_count]) |*frame| {
            if (frame.kind != .expr_binary) return bounds.position;

            if (frame.power == expression.power_or_right) {
                disjoined = frame.position;
            } else if (frame.power == expression.power_and_right) {} else return bounds.position;
        }

        if (disjoined) |held| return held;
        if (parser.frame_count == bounds.base + 1) return null;
        return if ((flags & frame_chained) == 0) bounds.position else null;
    }

    fn operand_other(parser: *Parser, kind: Kind) Advance {
        assert(parser.frame_count > 0);
        assert(kind.is_token());

        const yeeted = kind == .do_keyword and parser.word_at(parser.ahead_position(1), "yeet");

        if (yeeted) {
            return .{ .step = parser.jump(.{ .kind = .expr_yield, .words = 2 }) };
        }

        if (parser.misses_a_block(kind)) {
            const checkpoint = parser.anchor();

            parser.record(.expected_expression);
            parser.bump();
            parser.push_value(checkpoint);

            return .{ .step = .operator };
        }

        const blocked = is_block_like(kind) or parser.opens_a_generator();

        if (blocked) {
            return .{ .call = .{
                .block_expression = .{ .checkpoint = parser.anchor(), .operand = true },
            } };
        }

        if (expression.is_literal(kind)) {
            parser.push_value(parser.literal_node());

            return .{ .step = .operator };
        }

        const path = expression.opens_a_path(kind) or kind == .less;
        if (path) return .{ .call = .{ .path_operand = .{} } };

        if (parser.attributed == parser.position) parser.record(.expected_expression);

        return .{ .step = .done };
    }

    fn infer(parser: *Parser) Step {
        assert(parser.at(.underscore));

        const checkpoint = parser.anchor();

        parser.wrap(.expr_infer);
        parser.push_value(checkpoint);

        assert(parser.frame_count > 0);

        return .operator;
    }

    fn builtin_resume(parser: *Parser, state: *Builtin) Resumed {
        assert(parser.task_count > 0);
        assert(state.kind == .expr_macro or state.kind == .type_macro);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.start = parser.position;
                state.faults = parser.fault_count();
                state.stage = .closed;

                if (parser.builtin_open(state)) |task| return parser.call(&task);
            },
            .container => {
                if (parser.expect(.comma, .unexpected_token)) parser.builtin_fields();
            },
            .operand => {
                state.stage = .closed;

                const typed = parser.eat(.comma);

                if (typed) return parser.call(&.{ .type_of = .{} });
                if (state.typed) parser.record_expected(.unexpected_token, .comma);
            },
            .closed => {},
        }

        const held = parser.significant(parser.position);

        if (!parser.eat(.paren_close)) {
            parser.record_unless(.{ .faults = state.faults, .position = held }, .unexpected_token);
            parser.drain(state.end);
        }

        parser.enclose(state.checkpoint.?, state.kind);

        if (state.kind == .expr_macro) {
            parser.push_value(state.checkpoint.?);
            parser.returned = .operator;
        }

        return .returned;
    }

    fn builtin_open(parser: *Parser, state: *Builtin) ?Task {
        assert(state.stage == .closed);
        assert(parser.opens_a_builtin());

        parser.bump();
        parser.bump();

        const name = parser.significant(parser.position);
        const kind = parser.peek();
        const nameless = !is_name(kind) and !is_reserved(kind);

        if (nameless) {
            parser.record(.expected_identifier);

            return null;
        }

        parser.wrap(.ident);

        if (!parser.at(.paren_open)) {
            parser.record_expected(.unexpected_token, .paren_open);

            return null;
        }

        state.end = delimiter.balanced_end(parser.raw, parser.significant(parser.position));

        parser.bump();

        const expressed = state.kind == .expr_macro;
        const fielded = if (expressed) "offset_of" else "field_of";

        if (parser.word_at(name, fielded)) {
            state.stage = .container;

            return .{ .type_of = .{} };
        }

        state.typed = parser.word_at(name, "type_ascribe");

        const valued = state.typed or parser.word_at(name, "wrap_binder") or
            parser.word_at(name, "unwrap_binder");

        const operated = expressed and valued;

        if (operated) {
            state.stage = .operand;

            return .{ .expression = .{ .required = true, .structures = true } };
        }

        const assembled = expressed and parser.word_at(name, "asm");

        if (assembled) {
            const closed = parser.raw[state.end - 1] == .paren_close;

            parser.drain(if (closed) state.end - 1 else state.end);

            return null;
        }

        parser.record_at(state.start, .unexpected_token);

        return null;
    }

    fn builtin_fields(parser: *Parser) void {
        assert(parser.position <= parser.count());

        parser.skip_trivia();

        const start = parser.position;

        for (0..parser.steps()) |_| {
            const kind = parser.peek();

            if (kind == .number) {
                parser.wrap(.index);
            } else if (is_segment(kind)) {
                parser.wrap(.ident);
            } else {
                parser.record(.expected_identifier);

                return;
            }

            const dotted = parser.eat(.dot) or parser.dotted_before();

            if (!dotted) break;
        }

        if (expression.infix_of(parser.peek()) != null) {
            parser.record_at(start, .unexpected_token);
        }

        _ = parser.eat(.comma);
    }

    fn dotted_before(parser: *Parser) bool {
        assert(parser.position > 0);
        assert(parser.position <= parser.count());

        const held = parser.previous() orelse return false;
        if (parser.raw[held] != .number) return false;
        return std.mem.endsWith(u8, parser.tokens[held].text(parser.source), ".");
    }

    fn misses_a_block(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.at(kind));

        const follower = parser.peek_ahead(1);
        if (follower == .brace_open) return false;
        if (kind == .const_keyword) return true;
        if (kind != .try_keyword) return false;
        return !parser.word_at(parser.ahead_position(1), "bikeshed");
    }

    fn labelled(parser: *Parser) Advance {
        assert(parser.at(.apostrophe));
        assert(parser.frame_count > 0);

        const position = parser.significant(parser.position);
        const checkpoint = parser.anchor();

        parser.open(.label);
        parser.label();

        const has_colon = parser.eat(.colon);

        parser.events.finish();

        if (!opens_a_labelled(parser.peek())) {
            parser.record(.unexpected_token);
            parser.push_value(checkpoint);

            return .{ .step = .operator };
        }

        if (!has_colon) parser.record_at(position, .expected_colon);

        return .{ .call = .{
            .block_expression = .{ .checkpoint = checkpoint, .operand = true },
        } };
    }

    fn struct_field_resume(parser: *Parser, state: *StructField) Resumed {
        assert(parser.task_count > 0);
        assert(state.group < parser.frame_count);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {},
        }

        const attributed = parser.attributed == parser.position;

        if (parser.at(.dot_dot)) {
            if (attributed) parser.record(.expected_identifier);

            parser.frames[state.group].position = parser.significant(parser.position);
            parser.frames[state.group].stage = 2;

            parser.bump();
            parser.returned = .operand;

            return .returned;
        }

        if (parser.at(.brace_close)) {
            if (attributed) parser.record(.expected_identifier);

            parser.returned = .done;

            return .returned;
        }

        const follower = parser.peek_ahead(1);
        const shortened = follower != .colon and follower != .equal;
        if (shortened) return parser.struct_shorthand(state);

        parser.field_member();

        if (parser.at(.equal)) parser.record_expected(.expected_colon, .colon);

        parser.bump();

        var frame: Frame = .empty;

        frame.checkpoint = state.checkpoint;
        frame.flags = frame_structures;
        frame.kind = .field_value;
        frame.power = expression.power_barrier;
        frame.values = parser.value_count;
        frame.variant = .binary;
        parser.returned = if (parser.push_frame(frame)) .operand else .done;

        return .returned;
    }

    fn struct_shorthand(parser: *Parser, state: *StructField) Resumed {
        assert(state.stage == .attributes);
        assert(state.group < parser.frame_count);

        const named = is_name(parser.peek());

        const closed = switch (parser.peek_ahead(1)) {
            .brace_close, .comma, .paren_close => true,
            else => parser.ahead(1) == null,
        };

        const mispathed = !named or !closed;

        if (mispathed) {
            const fault: Diagnostic.Kind = if (named) .unexpected_token else .expected_identifier;
            const position = parser.significant(parser.position);

            parser.record_at(if (named) parser.ahead_position(1) else position, fault);
            parser.drain_element();
            parser.push_value(state.checkpoint.?);
            parser.returned = .operator;

            return .returned;
        }

        const held = parser.anchor();

        parser.open(.path);
        parser.open(.path_segment);
        parser.open(.ident);
        parser.wrap(.ident);
        parser.events.finish();
        parser.events.finish();
        parser.events.finish();
        parser.enclose(held, .expr_path);
        parser.enclose(state.checkpoint.?, .field_value);
        parser.push_value(state.checkpoint.?);
        parser.returned = .operator;

        return .returned;
    }

    fn drain_element(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        for (0..parser.steps()) |_| {
            const kind = parser.current() orelse return;
            const closed = kind == .comma or delimiter.is_closer(kind);
            if (closed) return;

            if (delimiter.is_opener(kind)) {
                parser.skip_group();
            } else {
                parser.bump();
            }
        }
    }

    fn let_operand_resume(parser: *Parser, state: *LetOperand) Resumed {
        assert(parser.task_count > 0);
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                state.start = parser.significant(parser.position);
                state.checkpoint = parser.anchor();

                parser.bump();
                state.stage = .pattern;

                return parser.call(&.{ .pattern = .{ .sole = true } });
            },
            .pattern => {},
        }

        const doubled = parser.at(.equal_equal);
        const undefaulted = doubled or !parser.eat(.equal);

        if (undefaulted) {
            parser.record_expected(.expected_equal, .equal);
            state.faulted = true;
        }

        if (doubled) parser.bump();

        var frame: Frame = .empty;

        frame.checkpoint = state.checkpoint;
        frame.flags = parser.restrictions() & frame_structures;
        frame.kind = .expr_let;
        frame.position = if (state.faulted) index_none else state.start;
        frame.power = expression.power_and_right;
        frame.values = parser.value_count;
        frame.variant = .unary;
        parser.returned = if (parser.push_frame(frame)) .operand else .done;

        return .returned;
    }

    fn closure_resume(parser: *Parser, state: *Closure) Resumed {
        assert(parser.task_count > 0);
        assert(state.before <= parser.position);
        assert(state.iteration <= parser.steps());

        stage: switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.stage = .qualifiers;

                if (parser.at(.for_keyword)) return parser.call(&.{ .bound_lifetimes = .{} });

                continue :stage .qualifiers;
            },
            .qualifiers => continue :stage if (parser.closure_barred()) .body else .next,
            .next => {
                if (parser.list_closed(&state.iteration, .@"or")) continue :stage .closed;

                state.before = parser.position;
                state.held = parser.anchor();
                state.stage = .attributes;

                return parser.call(&.{ .attributes = .{} });
            },
            .attributes => {
                state.stage = .parameter;

                return parser.call(&.{ .pattern_single = .{} });
            },
            .parameter => {
                if (!parser.eat(.colon)) continue :stage .separator;

                state.stage = .typed;

                return parser.call(&.{ .type_of = .{} });
            },
            .typed => {
                parser.enclose(state.held.?, .pat_type);

                continue :stage .separator;
            },
            .separator => {
                if (parser.list_continued(state.before)) continue :stage .next;

                continue :stage .closed;
            },
            .closed => {
                _ = parser.expect_first(.@"or", .unexpected_token);

                continue :stage .body;
            },
            .body => {
                if (!parser.eat(.r_arrow)) return parser.closure_body(state);

                state.stage = .result;

                return parser.call(&.{ .type_of = .{} });
            },
            .result => return parser.closure_result(state),
            .block => {
                parser.enclose(state.checkpoint.?, .expr_closure);
                parser.push_value(state.checkpoint.?);
                parser.returned = .operator;

                return .returned;
            },
        }
    }

    fn closure_result(parser: *Parser, state: *Closure) Resumed {
        assert(state.checkpoint != null);
        assert(state.stage == .result);

        if (!parser.at(.brace_open)) {
            parser.record_expected(.unexpected_token, .brace_open);

            return parser.closure_body(state);
        }

        state.stage = .block;

        return parser.call(&.{ .block_expression = .{ .checkpoint = parser.anchor() } });
    }

    fn closure_barred(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        _ = parser.eat(.const_keyword);
        _ = parser.eat(.static_keyword);
        _ = parser.eat(.async_keyword);
        _ = parser.eat(.gen_keyword);

        const held = parser.significant(parser.position);
        const captured = parser.eat(.move_keyword) or parser.eat(.use_keyword);
        const misordered = captured and parser.at(.async_keyword);

        if (misordered) {
            parser.record_at(held, .unexpected_token);
            parser.bump();
        }

        if (parser.eat(.or_or)) return true;
        return !parser.expect(.@"or", .unexpected_token);
    }

    fn closure_body(parser: *Parser, state: *const Closure) Resumed {
        assert(state.checkpoint != null);
        assert(parser.frame_count > 0);

        const inherited = frame_constant | frame_structures;
        var frame: Frame = .empty;

        frame.checkpoint = state.checkpoint;
        frame.flags = parser.restrictions() & inherited;
        frame.kind = .expr_closure;
        frame.power = expression.power_assign_right;
        frame.values = parser.value_count;
        frame.variant = .unary;
        parser.returned = if (parser.push_frame(frame)) .operand else .done;

        return .returned;
    }

    fn path_operand_resume(parser: *Parser, state: *PathOperand) Resumed {
        assert(parser.task_count > 0);
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                state.checkpoint = parser.anchor();
                state.start = parser.position;
                state.stage = .path;

                if (parser.at(.less)) {
                    return parser.call(&.{ .qualified_path = .{ .style = .expression } });
                }

                return parser.call(&.{ .path = .{ .style = .expression } });
            },
            .path => {},
        }

        const checkpoint = state.checkpoint.?;
        const structured = (parser.restrictions() & frame_structures) != 0;
        const structural = parser.at(.brace_open) and (structured or parser.opens_struct_fields());

        if (structural) {
            if (!structured) parser.record_at(state.start, .unexpected_token);

            parser.returned = parser.open_group(.@"struct", checkpoint);

            return .returned;
        }

        if (parser.at(.bang)) {
            if (parser.raw[state.start] == .less) parser.record_at(state.start, .unexpected_token);

            parser.bump();
            parser.skip_group();
            parser.enclose(checkpoint, .macro);
            parser.enclose(checkpoint, .expr_macro);
        } else {
            parser.enclose(checkpoint, .expr_path);
        }

        parser.push_value(checkpoint);
        parser.returned = .operator;

        return .returned;
    }

    fn opens_struct_fields(parser: *Parser) bool {
        assert(parser.at(.brace_open));
        assert(parser.position <= parser.count());

        const position = parser.significant(parser.position);

        return parser.cursor().encloses_struct_fields(position);
    }

    fn cast_resume(parser: *Parser, state: *Cast) Resumed {
        assert(parser.task_count > 0);
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                const position = parser.significant(parser.position);

                state.stage = .typed;
                state.faults = parser.fault_count();

                if (parser.cursor().misread_generic(position)) |held| {
                    parser.record_at(held, .unexpected_token);
                    state.checkpoint = parser.anchor();

                    return parser.call(&.{ .path = .{ .style = .expression } });
                }

                return parser.call(&.{ .type_of = .{ .plusless = true } });
            },
            .typed => {
                assert(parser.value_count > 0);

                if (state.checkpoint) |held| parser.enclose(held, .type_path);

                const sound = parser.fault_count() == state.faults;
                parser.values[parser.value_count - 1].is_cast = sound;

                parser.events.finish();
                parser.returned = .operator;

                return .returned;
            },
        }
    }

    fn method_call_resume(parser: *Parser, state: *MethodCall) Resumed {
        assert(parser.task_count > 0);
        assert(state.checkpoint.index <= parser.events.count());
        assert(parser.frame_count > 0);

        switch (state.stage) {
            .start => {
                state.start = parser.significant(parser.position);
                state.stage = .arguments;

                if (parser.at(.paren_open)) {
                    return parser.call(&.{ .parenthesized_arguments = .{} });
                }

                return parser.call(&.{ .generic_arguments = .{} });
            },
            .arguments => {},
        }

        parser.skip_angles(.paren_open);

        if (parser.at(.paren_open)) {
            parser.method_open(state.checkpoint);
            parser.returned = .operand;

            return .returned;
        }

        parser.record_late(state.start, .unexpected_token);
        parser.enclose(state.checkpoint, .expr_field);
        parser.push_value(state.checkpoint);
        parser.returned = .operator;

        return .returned;
    }

    fn operator_step(parser: *Parser, base: u32) Advance {
        assert(base < parser.frame_count);

        parser.skip_trivia();

        const kind = parser.current() orelse return .{ .step = .done };
        const group = parser.innermost_group(base);

        assert(group < parser.frame_count);

        const frame = parser.frames[group];

        if (frame.is_bracketed()) {
            if (kind == frame.closer) {
                parser.close_group(group);

                return .{ .step = .operator };
            }
        }

        if ((parser.restrictions() & frame_constant) != 0) {
            if (kind_first_of(kind) == .greater) return .{ .step = .done };
        }

        if (kind == .comma) return .{ .step = parser.comma(group) };
        if (kind == .semicolon) {
            if (frame.variant == .array) return .{ .step = parser.array_semicolon(group) };
        }

        const step: Step = switch (kind) {
            .as_keyword => return parser.cast(base),
            .bracket_open => parser.trailer(.subscript, base),
            .dot => return parser.member_trailer(base),
            .dot_dot, .dot_dot_equal => parser.range_infix(base),
            .paren_open => parser.trailer(.call, base),
            .question => parser.postfix(.expr_try, base),
            else => parser.operator_of(kind, base),
        };

        return .{ .step = step };
    }

    fn array_semicolon(parser: *Parser, group: u32) Step {
        assert(group < parser.frame_count);
        assert(parser.frames[group].variant == .array);

        parser.reduce_above(group + 1);

        const frame = &parser.frames[group];

        if (parser.value_count == frame.element_values) {
            parser.record(.expected_expression);
        }

        const mixed = frame.stage != 0 or frame.elements != 0;

        if (mixed) parser.record(.unexpected_token);

        frame.stage = 1;
        frame.element_values = parser.value_count;

        parser.bump();

        return .operand;
    }

    fn has_left_operand(parser: *const Parser, base: u32) bool {
        assert(base < parser.frame_count);

        const top = &parser.frames[parser.frame_count - 1];

        if (top.is_group()) return parser.value_count > top.element_values;

        const single = top.variant == .unary or top.kind == .field_value;
        if (single) return parser.value_count > top.values;

        return parser.value_count > top.values + 1;
    }

    fn operator_of(parser: *Parser, kind: Kind, base: u32) Step {
        assert(kind.is_token());
        assert(base < parser.frame_count);

        if (parser.joined_pair(&.{ .first = .less, .second = .minus })) {
            parser.record(.unexpected_token);
            parser.bump();
            parser.bump();

            return .operand;
        }

        if (parser.stepped()) {
            parser.record(.unexpected_token);
            parser.bump();
            parser.bump();

            return .operator;
        }

        const compare: Operator = .{
            .kind = .expr_binary,
            .left = expression.power_compare_left,
            .right = expression.power_compare_right,
        };

        if (parser.miscompared()) {
            parser.record(.unexpected_token);

            return parser.binary(
                &.{
                    .kind = compare.kind,
                    .left = compare.left,
                    .right = compare.right,
                    .width = 2,
                },
                base,
            );
        }

        if (parser.operator_joined()) |operator| return parser.binary(&operator, base);

        return switch (kind) {
            .greater, .greater_equal, .less, .less_equal => parser.binary(&compare, base),
            .greater_greater_equal, .less_less_equal => parser.binary(
                &.{
                    .kind = .expr_binary,
                    .left = expression.power_assign_left,
                    .right = expression.power_assign_right,
                },
                base,
            ),
            else => {
                const infix = expression.infix_of(kind) orelse return .done;

                return parser.binary(
                    &.{ .kind = infix.node, .left = infix.left, .right = infix.right },
                    base,
                );
            },
        };
    }

    fn operator_joined(parser: *Parser) ?Operator {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        if (parser.joined(.ampersand)) return .{
            .kind = .expr_binary,
            .left = expression.power_and_left,
            .right = expression.power_and_right,
            .width = 2,
        };

        const shifted = parser.joined(.less) or parser.joined(.greater);

        if (shifted) return .{
            .kind = .expr_binary,
            .left = expression.power_shift_left,
            .right = expression.power_shift_right,
            .width = 2,
        };

        return null;
    }

    fn miscompared(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        if (parser.joined_pair(&.{ .first = .equal_equal, .second = .equal })) return true;
        if (parser.joined_pair(&.{ .first = .bang_equal, .second = .equal })) return true;
        if (parser.joined_pair(&.{ .first = .less, .second = .greater })) return true;
        return parser.joined_pair(&.{ .first = .less_equal, .second = .greater });
    }

    fn stepped(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        if (parser.joined(.plus)) return true;
        if (!parser.joined(.minus)) return false;

        const follower = parser.ahead(2) orelse return true;

        return follower == .semicolon or delimiter.is_closer(follower);
    }

    fn unary(parser: *Parser) Step {
        assert(parser.frame_count > 0);
        assert(parser.current() != null);

        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.flags = parser.restrictions();
        frame.kind = .expr_unary;
        frame.power = expression.power_unary;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .done;

        parser.bump();

        return .operand;
    }

    fn binary(parser: *Parser, operator: *const Operator, base: u32) Step {
        assert(operator.kind.is_node());
        assert(operator.width >= 1);
        assert(operator.left != operator.right);
        assert(base < parser.frame_count);

        if (!parser.has_left_operand(base)) {
            parser.record(.expected_expression);

            for (0..operator.width) |_| parser.bump();

            return .operand;
        }

        if (!parser.reduce_for(operator.left)) return .done;

        assert(parser.value_count > 0);

        const position = parser.significant(parser.position);
        const values = parser.value_count - 1;
        const lhs = &parser.values[values];

        if (operator.left == expression.power_compare_left) {
            if (lhs.comparison != index_none) parser.record_at(lhs.comparison, .invalid_operator);
        }

        parser.let_chain(lhs, operator.left, .{ .base = base, .position = position });

        const assigned = operator.left == expression.power_assign_left;
        const inherited = if (assigned) frame_structures else frame_constant | frame_structures;
        var frame: Frame = .empty;

        frame.checkpoint = lhs.checkpoint;
        frame.flags = parser.restrictions() & inherited;
        frame.kind = operator.kind;
        frame.position = position;
        frame.power = operator.right;
        frame.values = values;
        frame.variant = .binary;

        if (!parser.push_frame(frame)) return .done;

        for (0..operator.width) |_| parser.bump();

        return .operand;
    }

    fn let_chain(parser: *Parser, value: *Value, left: u8, site: ChainSite) void {
        assert(left > expression.power_barrier);
        assert(site.base < parser.frame_count);

        const held = value.let_start;
        if (held == index_none) return;

        const chained = (parser.frames[site.base].flags & frame_chained) != 0;
        const allowed = left == expression.power_and_left and chained;
        if (allowed) return;

        const disjoined = left == expression.power_or_left;

        value.let_start = index_none;

        parser.record_at(if (disjoined) site.position else held, .invalid_operator);
    }

    fn open_group(parser: *Parser, variant: Variant, checkpoint: Checkpoint) Step {
        assert(variant != .top);
        assert(parser.current() != null);

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.closer = delimiter.closer_of(parser.peek()).?;
        frame.element_values = parser.value_count;
        frame.flags = frame_structures;
        frame.kind = group_kind(variant);
        frame.opener = parser.significant(parser.position);
        frame.values = parser.value_count;
        frame.variant = variant;

        parser.bump();

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn close_group(parser: *Parser, group: u32) void {
        assert(group < parser.frame_count);

        parser.reduce_above(group + 1);

        const frame = &parser.frames[group];

        assert(parser.value_count >= frame.values);

        const repeated = frame.variant == .array and frame.stage != 0;
        const owed = frame.variant == .subscript or repeated;
        const missing = owed and parser.value_count == frame.element_values;

        if (missing) {
            parser.record(.expected_expression);
        }

        const kind = group_close_kind(frame, parser.value_count - frame.values);

        parser.events.start_at(frame.checkpoint.?, kind);
        parser.bump();
        parser.events.finish();
        parser.frame_count = group;
        parser.value_count = frame.values;

        parser.push_value(frame.checkpoint.?);
    }

    fn comma(parser: *Parser, group: u32) Step {
        assert(parser.frames[group].is_group());
        assert(group < parser.frame_count);

        const frame = &parser.frames[group];
        if (frame.variant == .top) return .done;

        parser.reduce_above(group + 1);

        const missing = parser.value_count == frame.element_values;
        const based = frame.variant == .@"struct" and frame.stage == 2;
        const repeated = frame.variant == .array and frame.stage != 0;
        const single = frame.variant == .subscript or repeated;

        if (missing) {
            parser.record(.expected_expression);
        } else if (based) {
            parser.record_at(frame.position, .unexpected_token);
        } else if (single) {
            parser.record(.unexpected_token);
        } else {}

        parser.bump();

        frame.elements += 1;
        parser.value_count = frame.values;
        frame.element_values = parser.value_count;

        return .operand;
    }

    fn postfix(parser: *Parser, kind: Kind, base: u32) Step {
        assert(parser.at(.question));
        assert(kind.is_node());
        assert(base < parser.frame_count);

        const checkpoint = parser.trailed(base) orelse return .done;

        parser.events.start_at(checkpoint, kind);
        parser.bump();
        parser.events.finish();
        parser.push_value(checkpoint);

        return .operator;
    }

    fn cast(parser: *Parser, base: u32) Advance {
        assert(parser.frame_count > 0);
        assert(parser.at(.as_keyword));
        assert(base < parser.frame_count);

        if (!parser.has_left_operand(base)) return .{ .step = .done };
        if (!parser.reduce_for(expression.power_cast)) return .{ .step = .done };

        assert(parser.value_count > 0);

        const checkpoint = parser.values[parser.value_count - 1].checkpoint;

        parser.values[parser.value_count - 1] = .{ .checkpoint = checkpoint, .is_cast = true };

        parser.events.start_at(checkpoint, .expr_cast);
        parser.bump();

        return .{ .call = .{ .cast = .{} } };
    }

    fn range_infix(parser: *Parser, base: u32) Step {
        assert(parser.value_count <= expression.value_count_max);
        assert(base < parser.frame_count);

        if (!parser.has_left_operand(base)) return .done;
        if (!parser.reduce_for(expression.power_range_left)) return .done;

        assert(parser.value_count > 0);

        const position = parser.significant(parser.position);
        const lhs = &parser.values[parser.value_count - 1];

        parser.let_chain(lhs, expression.power_range_left, .{
            .base = base,
            .position = position,
        });

        const checkpoint = lhs.checkpoint;

        parser.value_count -= 1;

        return parser.range_open(.binary, checkpoint, position);
    }

    fn range_open(
        parser: *Parser,
        variant: Variant,
        checkpoint: Checkpoint,
        position: u32,
    ) Step {
        assert(parser.at(.dot_dot) or parser.at(.dot_dot_equal));
        assert(position == parser.significant(parser.position));
        assert(checkpoint.index <= parser.events.count());

        const held: Value = .{ .checkpoint = checkpoint, .is_range = true };
        const inclusive = parser.at(.dot_dot_equal);
        const values = parser.value_count;

        if (variant == .binary) parser.push_value_full(held);

        parser.bump();

        const structured = (parser.restrictions() & frame_structures) != 0;
        const blocked = parser.at(.brace_open) and !structured;
        const ended = blocked or !parser.opens_an_expression();

        if (ended) {
            if (inclusive) parser.record_at(position, .expected_expression);

            parser.enclose(checkpoint, .expr_range);
            parser.value_count = values;
            parser.push_value_full(held);

            return .operator;
        }

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.flags = parser.restrictions();
        frame.kind = .expr_range;
        frame.power = expression.power_range_right;
        frame.values = values;
        frame.variant = variant;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn trailer(parser: *Parser, variant: Variant, base: u32) Step {
        assert(parser.frame_count > 0);
        assert(variant == .call or variant == .subscript);
        assert(base < parser.frame_count);

        const completed = parser.has_left_operand(base) and parser.completes_a_statement();
        if (completed) return .done;

        const checkpoint = parser.trailed(base) orelse return .done;

        return parser.open_group(variant, checkpoint);
    }

    fn trailed(parser: *Parser, base: u32) ?Checkpoint {
        assert(base < parser.frame_count);
        assert(parser.frame_count <= expression.depth_max);

        if (!parser.has_left_operand(base)) return null;

        while (parser.values[parser.value_count - 1].is_range) {
            const power = parser.frames[parser.frame_count - 1].power;
            if (power == expression.power_barrier) return null;

            parser.reduce_top();
        }

        const value = parser.values[parser.value_count - 1];
        if (value.is_reduced) return null;
        if (value.is_cast) parser.record_at(parser.start_of(value.checkpoint), .unexpected_token);

        parser.value_count -= 1;

        return value.checkpoint;
    }

    fn completes_a_statement(parser: *const Parser) bool {
        assert(parser.frame_count > 0);
        assert(parser.value_count > 0);

        if (!parser.values[parser.value_count - 1].is_block) return false;
        return (parser.restrictions() & frame_statement) != 0;
    }

    fn restrictions(parser: *const Parser) u8 {
        assert(parser.frame_count > 0);
        assert(parser.frame_count <= expression.depth_max);

        const inherited = frame_constant | frame_statement | frame_structures;
        const held = parser.frames[parser.frame_count - 1].flags & inherited;

        assert((held & frame_allow_let) == 0);

        return held;
    }

    fn member_trailer(parser: *Parser, base: u32) Advance {
        assert(parser.frame_count > 0);
        assert(parser.at(.dot));
        assert(base < parser.frame_count);

        const checkpoint = parser.trailed(base) orelse return .{ .step = .done };

        if (parser.ahead(1) == .await_keyword) {
            parser.events.start_at(checkpoint, .expr_await);
            parser.bump();
            parser.bump();

            const empty = parser.at(.paren_open) and parser.ahead(1) == .paren_close;

            if (empty) parser.record(.invalid_await);

            parser.events.finish();
            parser.push_value(checkpoint);

            return .{ .step = .operator };
        }

        if (parser.ahead(1) == .match_keyword) {
            parser.bump();
            parser.bump();

            return .{ .call = .{
                .match_expression = .{
                    .checkpoint = checkpoint,
                    .operand = true,
                    .stage = .scrutinee,
                },
            } };
        }

        const member = parser.peek_ahead(1);
        const named = is_segment(member) or member == .yield_keyword;
        const argued = parser.ahead(2) == .colon_colon and parser.opens_member_arguments();
        const uncalled = !named or (!argued and parser.ahead(2) != .paren_open);

        if (uncalled) {
            return .{ .step = parser.member_field(checkpoint) };
        }

        parser.bump();
        parser.wrap(.ident);

        if (argued) {
            parser.bump();

            return .{ .call = .{ .method_call = .{ .checkpoint = checkpoint } } };
        }

        parser.method_open(checkpoint);

        return .{ .step = .operand };
    }

    fn opens_member_arguments(parser: *Parser) bool {
        assert(parser.at(.dot));
        assert(parser.ahead(2) == .colon_colon);

        const position = parser.significant_scan(parser.ahead_position(2) + 1);
        const kind = parser.kind_at(position) orelse return false;

        return kind == .less or kind == .paren_open;
    }

    fn member_field(parser: *Parser, checkpoint: Checkpoint) Step {
        assert(parser.at(.dot));
        assert(checkpoint.index <= parser.events.count());

        parser.events.start_at(checkpoint, .expr_field);
        parser.bump();

        const member = parser.peek();

        if (member == .number) {
            const text = parser.tokens[parser.significant(parser.position)].text(parser.source);

            if (literal.has_number_suffix(text)) parser.record(.invalid_literal);

            parser.wrap(.index);
        } else if (parser.is_field_member(member)) {
            parser.wrap(.ident);
        } else {
            parser.record(.expected_identifier);
        }

        parser.events.finish();
        parser.push_value(checkpoint);

        return .operator;
    }

    fn method_open(parser: *Parser, checkpoint: Checkpoint) void {
        assert(checkpoint.index <= parser.events.count());

        _ = parser.open_group(.call, checkpoint);

        assert(parser.frame_count > 0);

        parser.frames[parser.frame_count - 1].kind = .expr_method_call;
    }

    fn is_field_member(parser: *Parser, member: Kind) bool {
        assert(member.is_token());
        assert(parser.position <= parser.count());

        if (is_segment(member)) return true;
        if (member == .yield_keyword) return true;
        if (member == .use_keyword) return parser.ahead(1) != .paren_open;
        return false;
    }

    fn reference(parser: *Parser) Step {
        assert(parser.frame_count > 0);
        assert(parser.at(.ampersand));

        const position = parser.significant(parser.position);
        var frame: Frame = .empty;

        frame.checkpoint = parser.anchor();
        frame.flags = parser.restrictions();
        frame.kind = .expr_reference;
        frame.power = expression.power_unary;
        frame.values = parser.value_count;
        frame.variant = .unary;

        parser.bump();

        const lifetimed = parser.at(.apostrophe) and parser.ahead(2) != .colon;

        if (lifetimed) {
            parser.record_at(position, .unexpected_token);
            parser.lifetime();
        }

        const next = parser.ahead(1);
        const qualified = next == .const_keyword or next == .mut_keyword;
        const raw_qualified = qualified and parser.word("raw");

        if (raw_qualified) {
            frame.kind = .expr_raw_addr;

            parser.bump();
            parser.bump();
        } else {
            parser.eat_pin_qualifier();
        }

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn range_prefix(parser: *Parser) Step {
        assert(parser.value_count <= expression.value_count_max);
        assert(parser.frame_count > 0);

        const position = parser.significant(parser.position);

        if (parser.attributed == position) parser.record(.unexpected_token);

        return parser.range_open(.unary, parser.anchor(), position);
    }

    fn jump(parser: *Parser, led: Jump) Step {
        assert(parser.frame_count > 0);
        assert(led.kind.is_node());
        assert(led.words > 0);

        const checkpoint = parser.anchor();

        for (0..led.words) |_| parser.bump();

        return parser.jump_operand(&led, checkpoint);
    }

    fn jump_break(parser: *Parser) Step {
        assert(parser.at(.break_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();
        const structured = (parser.restrictions() & frame_structures) != 0;

        parser.bump();

        const is_label = parser.at(.apostrophe) and parser.ahead(2) == .colon;

        if (is_label) {
            const position = parser.significant_scan(parser.ahead_position(2) + 1);
            const kind = parser.kind_at(position) orelse .error_token;

            if (opens_a_labelled(kind)) parser.record(.unexpected_token);
        } else {
            parser.label();
        }

        const blocked = parser.at(.brace_open) and !structured;

        if (blocked) {
            parser.enclose(checkpoint, .expr_break);
            parser.push_value(checkpoint);

            return .operator;
        }

        return parser.jump_operand(&.{ .kind = .expr_break }, checkpoint);
    }

    fn jump_continue(parser: *Parser) Step {
        assert(parser.at(.continue_keyword));
        assert(parser.frame_count > 0);

        const checkpoint = parser.anchor();

        parser.bump();

        const kind = parser.peek();
        const named = is_name(kind) or is_reserved(kind);

        if (named) {
            parser.record(.invalid_label);
            parser.bump();
        } else {
            parser.label();
        }

        parser.enclose(checkpoint, .expr_continue);
        parser.push_value(checkpoint);

        return .operator;
    }

    fn jump_operand(parser: *Parser, led: *const Jump, checkpoint: Checkpoint) Step {
        assert(led.kind.is_node());
        assert(checkpoint.index <= parser.events.count());

        const bare = !led.required and !parser.opens_an_expression();

        if (bare) {
            parser.enclose(checkpoint, led.kind);
            parser.push_value(checkpoint);

            return .operator;
        }

        var frame: Frame = .empty;

        frame.checkpoint = checkpoint;
        frame.flags = frame_structures;
        frame.kind = led.kind;
        frame.power = expression.power_assign_right;
        frame.values = parser.value_count;
        frame.variant = .unary;

        if (!parser.push_frame(frame)) return .done;
        return .operand;
    }

    fn literal_node(parser: *Parser) Checkpoint {
        assert(parser.position <= parser.count());
        assert(parser.current() != null);

        const checkpoint = parser.anchor();
        const held = parser.literal_at(parser.peek(), parser.position);

        parser.wrap(held);
        parser.enclose(checkpoint, .expr_lit);

        return checkpoint;
    }

    pub fn literal_expression(parser: *Parser) void {
        assert(parser.position <= parser.count());

        const checkpoint = parser.anchor();
        const negated = parser.eat(.minus);
        const kind = parser.peek();

        if (!expression.is_literal(kind)) {
            parser.record(.unexpected_token);

            return;
        }

        if (!negated) {
            _ = parser.literal_node();

            return;
        }

        const held = parser.literal_at(kind, parser.significant(parser.position));

        parser.bump();
        parser.enclose(checkpoint, held);
        parser.enclose(checkpoint, .expr_lit);
    }

    pub fn literal_at(parser: *Parser, kind: Kind, position: u32) Kind {
        assert(kind.is_token());
        assert(position < std.math.maxInt(u32));

        const held = expression.literal_kind(kind) orelse .lit_int;

        assert(held.is_node());

        if (held != .lit_int) return held;
        if (position >= parser.tokens.len) return held;

        const bytes = parser.tokens[position].text(parser.source);

        if (bytes.len >= 2) {
            const radix = std.ascii.toLower(bytes[1]);
            const prefixed = bytes[0] == '0' and (radix == 'x' or radix == 'o' or radix == 'b');
            if (prefixed) return .lit_int;
        }

        if (std.mem.findScalar(u8, bytes, '.') != null) return .lit_float;
        if (exponent_of(bytes)) return .lit_float;
        return .lit_int;
    }

    fn documented_ahead(parser: *const Parser) bool {
        assert(parser.position <= parser.significant_next);
        assert(parser.significant_next <= parser.count());

        return for (parser.position..parser.significant_next) |position| {
            if (parser.raw[position] != .doc_comment) continue;

            const text = parser.tokens[position].text(parser.source);
            if (outer_documented(text)) break true;
            if (inner_documented(text)) break true;
        } else false;
    }

    fn opens_a_generator(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().opens_a_generator(parser.significant(parser.position));
    }

    fn opens_a_block_like(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        const kind = parser.peek();
        const other = kind == .async_keyword or !is_block_like(kind);
        if (other) return false;
        return !parser.opens_a_closure();
    }

    fn opens_a_closure(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.opens_a_closure_at(parser.significant(parser.position));
    }

    fn opens_a_closure_at(parser: *Parser, from: u32) bool {
        assert(from <= parser.count());

        return parser.cursor().opens_a_closure_at(from);
    }

    fn opens_an_expression(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse return false;
        if (parser.documented_ahead()) return false;

        assert(kind.is_token());

        if (expression.is_literal(kind)) return true;
        if (expression.opens_a_path(kind)) return true;
        if (is_block_like(kind)) return true;

        return switch (kind) {
            .ampersand,
            .apostrophe,
            .bang,
            .box_keyword,
            .bracket_open,
            .break_keyword,
            .continue_keyword,
            .do_keyword,
            .dot_dot,
            .dot_dot_dot,
            .dot_dot_equal,
            .gen_keyword,
            .less,
            .let_keyword,
            .minus,
            .move_keyword,
            .@"or",
            .or_or,
            .paren_open,
            .pound,
            .return_keyword,
            .star,
            .static_keyword,
            .yield_keyword,
            => true,
            else => false,
        };
    }

    fn innermost_group(parser: *Parser, base: u32) u32 {
        assert(parser.frame_count <= expression.depth_max);
        assert(base <= parser.frame_count);

        var index = parser.frame_count;

        while (index > base) {
            index -= 1;

            if (parser.frames[index].is_group()) return index;
        }

        return base;
    }

    fn reduce_top(parser: *Parser) void {
        assert(parser.frame_count > 0);

        parser.frame_count -= 1;

        const frame = parser.frames[parser.frame_count];

        assert(frame.kind.is_node());

        if (parser.value_count < frame.values + operands_owed(&frame)) {
            parser.record(.expected_expression);
        }

        const infix = frame.kind == .expr_binary;
        const compared = infix and frame.power == expression.power_compare_right;
        const conjoined = infix and frame.power == expression.power_and_right;
        const disjoined = infix and frame.power == expression.power_or_right;

        const primary = switch (frame.kind) {
            .expr_break, .expr_closure, .expr_return, .expr_yield => true,
            else => false,
        };

        var reduced: Value = .{
            .checkpoint = frame.checkpoint.?,
            .comparison = if (compared) frame.position else index_none,
            .is_lazy_bool = conjoined or disjoined,
            .is_range = frame.kind == .expr_range,
            .is_reduced = !primary,
            .let_start = if (frame.kind == .expr_let) frame.position else index_none,
        };

        if (conjoined) {
            for (parser.values[frame.values..parser.value_count]) |*value| {
                reduced.let_start = @min(reduced.let_start, value.let_start);
            }
        }

        parser.events.start_at(frame.checkpoint.?, frame.kind);
        parser.events.finish();
        parser.value_count = frame.values;

        parser.push_value_full(reduced);
    }

    fn reduce_above(parser: *Parser, base: u32) void {
        assert(base <= expression.depth_max + 1);

        while (parser.frame_count > base) {
            parser.reduce_top();
        }

        assert(parser.frame_count <= base);
    }

    fn reduce_for(parser: *Parser, power_left: u8) bool {
        assert(parser.value_count > 0);
        assert(power_left > expression.power_barrier);

        while (parser.frame_count > 0) {
            const power = parser.frames[parser.frame_count - 1].power;
            const ranged = parser.values[parser.value_count - 1].is_range;
            const ended = ranged or parser.completes_a_statement();
            if (power == expression.power_barrier) return !ended;

            const unreduced = power < power_left and !ended;
            if (unreduced) return true;

            parser.reduce_top();
        }

        return true;
    }

    fn push_frame(parser: *Parser, frame: Frame) bool {
        assert(frame.kind.is_node());
        assert(parser.frame_count <= expression.depth_max);

        if (parser.frame_count >= expression.depth_max) {
            parser.outcome = .too_deep;

            return false;
        }

        parser.frames[parser.frame_count] = frame;
        parser.frame_count += 1;

        return true;
    }

    fn push_value(parser: *Parser, checkpoint: Checkpoint) void {
        assert(parser.value_count <= expression.value_count_max);

        parser.push_value_full(.{ .checkpoint = checkpoint });
    }

    fn push_value_full(parser: *Parser, value: Value) void {
        assert(parser.value_count <= expression.value_count_max);

        if (parser.value_count >= expression.value_count_max) {
            parser.outcome = .too_deep;

            return;
        }

        parser.values[parser.value_count] = value;
        parser.value_count += 1;
    }

    fn progress(parser: *const Parser) Progress {
        assert(parser.frame_count <= expression.depth_max);
        assert(parser.value_count <= expression.value_count_max);

        return .{
            .frame_count = parser.frame_count,
            .position = parser.position,
            .value_count = parser.value_count,
        };
    }

    fn progressed(parser: *const Parser, before: Progress) bool {
        assert(parser.frame_count <= expression.depth_max);
        assert(parser.position >= before.position);

        if (parser.position != before.position) return true;
        if (parser.frame_count != before.frame_count) return true;
        return parser.value_count != before.value_count;
    }

    fn progress_force(parser: *Parser, before: u32) void {
        assert(parser.position <= parser.count());
        assert(parser.position >= before);

        if (parser.position != before) return;

        parser.record(.unexpected_token);
        parser.emit();
    }

    pub fn close_list(parser: *Parser, opener: u32, closer: Kind) void {
        assert(opener < parser.position);
        assert(delimiter.is_closer(closer));

        if (parser.eat(closer)) return;

        parser.record_expected(.unexpected_token, closer);

        const end = delimiter.balanced_end(parser.raw, opener);
        const enclosed = end > parser.position and parser.raw[end - 1] == closer;
        if (enclosed) parser.drain(end);
    }

    pub fn list_closed(parser: *Parser, iteration: *u32, closer: Kind) bool {
        assert(iteration.* <= parser.steps());
        assert(closer.is_token());

        if (iteration.* == parser.steps()) return true;

        iteration.* += 1;

        parser.skip_trivia();

        if (parser.at_first(closer)) return true;
        return parser.current() == null;
    }

    pub fn list_continued(parser: *Parser, before: u32) bool {
        assert(parser.position <= parser.count());
        assert(parser.position >= before);

        const empty = parser.position == before;

        if (!parser.eat(.comma)) return false;

        if (empty) parser.record(.unexpected_token);

        if (parser.position == before) parser.emit();

        return true;
    }

    pub fn descend(parser: *Parser) bool {
        if (parser.nesting >= nest_depth_max) {
            parser.outcome = .too_deep;

            return false;
        }

        parser.nesting += 1;

        assert(parser.nesting <= nest_depth_max);

        return true;
    }

    pub fn ascend(parser: *Parser) void {
        assert(parser.nesting <= nest_depth_max);
        assert(parser.nesting > 0);

        parser.nesting -= 1;
    }

    fn cursor(parser: *const Parser) Cursor {
        assert(parser.raw.len == parser.tokens.len);
        assert(parser.position <= parser.count());

        return .{ .raw = parser.raw, .source = parser.source, .tokens = parser.tokens };
    }

    fn receiver_ahead(parser: *Parser) bool {
        assert(parser.significant_next >= parser.position);

        return parser.cursor().receiver_ahead(parser.significant(parser.position));
    }

    fn receiver_fault(parser: *Parser, first: bool) ?u32 {
        assert(parser.position <= parser.count());

        if (!parser.receiver_ahead()) return null;

        const start = parser.significant(parser.position);
        if (!first) return start;

        const pointed = parser.at(.star);
        const qualified = pointed or parser.at(.ampersand);
        if (!qualified) return null;

        var position = start;

        for (0..parser.steps()) |_| {
            if (parser.kind_at(position) == .self_lower) break;

            position = parser.significant_scan(position + 1);
        }

        if (pointed) return position;

        const colon = parser.significant_scan(position + 1);
        if (parser.kind_at(colon) != .colon) return null;
        return parser.significant_scan(colon + 1);
    }

    fn constant_ahead(parser: *Parser) bool {
        const kind = parser.peek();

        assert(kind.is_token());
        assert(parser.position <= parser.count());

        if (expression.is_literal(kind)) return true;
        if (kind == .brace_open) return true;
        if (kind == .minus) return true;
        if (kind != .const_keyword) return false;
        return parser.ahead(1) == .brace_open;
    }

    fn attribute_end(parser: *Parser) u32 {
        assert(parser.position <= parser.count());

        return parser.cursor().attribute_end(parser.significant(parser.position));
    }

    fn opens_a_statement_item(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().opens_a_statement_item(parser.significant(parser.position));
    }

    fn restricts_visibility(parser: *Parser) bool {
        assert(parser.at(.pub_keyword));

        return parser.opens_a_restriction();
    }

    fn opens_a_restriction(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().opens_a_restriction(parser.significant(parser.position));
    }

    fn opens_a_statement_macro(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().opens_a_statement_macro(parser.significant(parser.position));
    }

    fn opens_a_bare_function(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.cursor().opens_a_signature(parser.significant(parser.position), false);
    }

    pub fn opens_a_builtin(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        return parser.word("builtin") and parser.ahead(1) == .pound;
    }

    fn opens_a_maybe_const(parser: *Parser) bool {
        assert(parser.position <= parser.count());

        if (!parser.at(.bracket_open)) return false;
        if (parser.ahead(1) != .const_keyword) return false;
        return parser.ahead(2) == .bracket_close;
    }

    pub fn identifier(parser: *Parser) void {
        assert(parser.position <= parser.count());

        const kind = parser.current() orelse {
            parser.record(.expected_identifier);

            return;
        };

        assert(kind.is_token());

        if (!is_name(kind)) {
            parser.record(.expected_identifier);

            return;
        }

        parser.wrap(.ident);
    }

    fn identifier_or_underscore(parser: *Parser) void {
        assert(parser.significant_next >= parser.position);
        assert(parser.position <= parser.count());

        if (parser.at(.underscore)) {
            parser.wrap(.ident);

            return;
        }

        parser.identifier();
    }

    pub fn lifetime(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        parser.lifetime_of(false);
    }

    fn label(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (!parser.at(.apostrophe)) return;

        assert(parser.significant_next < parser.count());

        parser.open(.lifetime);
        parser.bump();

        const name = parser.peek();

        if (!is_name(name)) parser.record(.invalid_label);
        if (parser.current() != null) parser.wrap(.ident);

        parser.events.finish();
    }

    fn lifetime_of(parser: *Parser, doubled: bool) void {
        assert(parser.position <= parser.count());

        if (!parser.at(.apostrophe)) return;

        assert(parser.significant_next < parser.count());

        if (doubled) parser.open(.lifetime);

        parser.open(.lifetime);
        parser.bump();

        const name = parser.peek();
        const valid = is_name(name) or name == .static_keyword or name == .underscore;

        if (!valid) parser.record(.invalid_label);

        if (doubled) parser.open(.ident);
        if (parser.current() != null) parser.wrap(.ident);
        if (doubled) parser.events.finish();

        parser.events.finish();

        if (doubled) parser.events.finish();
    }

    fn self_path(parser: *Parser) void {
        assert(parser.current() != null);
        assert(parser.position <= parser.count());

        parser.open(.path);
        parser.open(.path_segment);
        parser.wrap(.ident);
        parser.events.finish();
        parser.events.finish();
    }

    fn abi(parser: *Parser) void {
        assert(parser.position <= parser.count());

        if (!parser.at(.extern_keyword)) return;

        assert(parser.significant_next < parser.count());

        parser.open(.abi);
        parser.bump();

        if (parser.at(.string_literal)) {
            const text = parser.tokens[parser.significant(parser.position)].text(parser.source);

            if (literal.has_string_suffix(text)) parser.record(.invalid_literal);

            parser.wrap(.lit_str);
        }

        parser.events.finish();
    }

    fn precise_capture(parser: *Parser) void {
        assert(parser.at(.use_keyword));

        parser.open(.precise_capture);
        parser.bump();

        if (parser.expect_first(.less, .unexpected_token)) parser.precise_arguments();

        parser.events.finish();
    }

    fn precise_arguments(parser: *Parser) void {
        assert(parser.position <= parser.count());

        var iteration: u32 = 0;

        for (0..parser.steps()) |_| {
            if (parser.list_closed(&iteration, .greater)) break;

            const before = parser.position;

            if (parser.at(.apostrophe)) {
                parser.lifetime();
            } else if (parser.at(.self_upper)) {
                parser.wrap(.ident);
            } else {
                parser.identifier();
            }

            if (!parser.list_continued(before)) break;
        }

        assert(iteration <= parser.steps());

        _ = parser.expect_first(.greater, .unexpected_token);
    }

    pub fn skip_group(parser: *Parser) void {
        const kind = parser.current() orelse {
            parser.record(.unexpected_token);

            return;
        };

        if (!delimiter.is_opener(kind)) {
            parser.record(.unexpected_token);

            return;
        }

        const end = delimiter.balanced_end(parser.raw, parser.significant(parser.position));

        assert(end > parser.position);

        parser.skip_trivia();
        parser.drain(end);
    }

    fn drain(parser: *Parser, end: u32) void {
        assert(parser.position <= parser.count());
        assert(end < std.math.maxInt(u32));

        while (parser.position < end) {
            if (parser.position >= parser.count()) break;

            parser.emit();
        }
    }

    pub fn record(parser: *Parser, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());

        const expected_token: ?Kind = null;

        parser.record_expected(kind, expected_token);
    }

    fn recorded_at_a_doc(parser: *Parser, kind: Diagnostic.Kind) bool {
        assert(!kind.is_indentation());
        assert(parser.position <= parser.significant_next);

        if (parser.doc_pending == index_none) {
            for (parser.position..parser.significant_next) |position| {
                if (parser.raw[position] != .doc_comment) continue;

                const text = parser.tokens[position].text(parser.source);
                if (!outer_documented(text)) continue;

                parser.record_at(@intCast(position), kind);

                return true;
            }

            return false;
        }

        parser.record_at(parser.doc_pending, kind);
        parser.doc_pending = index_none;

        return true;
    }

    fn record_after(parser: *Parser, position: u32, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());
        assert(position < parser.count());

        parser.record_span(
            .{ .offset = parser.tokens[position].end(), .length = 0 },
            kind,
            .{ .expected = null, .found = parser.kind_at(position) },
        );
    }

    fn record_behind(parser: *Parser, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());

        const expected_none: ?Kind = null;

        parser.record_behind_expected(kind, expected_none);
    }

    fn record_behind_expected(parser: *Parser, kind: Diagnostic.Kind, expected: ?Kind) void {
        assert(!kind.is_indentation());
        assert(parser.position <= parser.count());

        const position = parser.significant(parser.position);
        if (parser.fault_position == position) return;

        parser.fault_position = position;

        if (parser.recorded_at_a_doc(kind)) return;

        const offset = if (parser.split_kind != null)
            parser.tokens[parser.position].offset + parser.split_bytes
        else if (parser.previous()) |held|
            parser.tokens[held].end()
        else
            0;

        parser.record_span(
            .{ .offset = offset, .length = 0 },
            kind,
            .{ .expected = expected, .found = parser.current() },
        );
    }

    fn record_unless(
        parser: *Parser,
        bounds: struct { faults: u32, position: u32 },
        kind: Diagnostic.Kind,
    ) void {
        assert(bounds.faults <= parser.fault_count());
        assert(bounds.position <= parser.count());

        if (parser.fault_count() > bounds.faults) return;

        parser.record_at(bounds.position, kind);
    }

    fn record_unattached(parser: *Parser, from: u32) void {
        assert(from <= parser.position);
        assert(parser.position <= parser.count());

        const last = parser.cursor().attribute_last(.{
            .end = parser.position,
            .from = from,
        }) orelse return;

        parser.record_late(last, .unexpected_token);
    }

    fn record_late(parser: *Parser, position: u32, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());
        assert(position < parser.count());

        const start = parser.tokens[position].offset;
        const reached = parser.significant(parser.position);

        const end = if (reached < parser.count())
            parser.tokens[reached].offset
        else
            @as(u32, @intCast(parser.source.len));

        for (parser.tree.diagnostic_slice()) |held| {
            const covered = held.span.offset >= start and held.span.offset <= end;
            if (covered) return;
        }

        parser.record_at(position, kind);
    }

    pub fn record_at(parser: *Parser, position: u32, kind: Diagnostic.Kind) void {
        assert(!kind.is_indentation());
        assert(position <= parser.count());

        const expected_token: ?Kind = null;

        parser.record_positioned(position, kind, expected_token);
    }

    pub fn record_expected(parser: *Parser, kind: Diagnostic.Kind, expected: ?Kind) void {
        assert(parser.tokens.len == parser.raw.len);
        if (expected) |held| assert(held.is_token());

        const position = @min(parser.significant(parser.position), parser.count());
        if (parser.fault_position == position) return;

        parser.fault_position = position;

        if (parser.recorded_at_a_doc(kind)) return;

        parser.record_positioned(position, kind, expected);
    }

    fn record_positioned(
        parser: *Parser,
        position: u32,
        kind: Diagnostic.Kind,
        expected: ?Kind,
    ) void {
        assert(parser.tokens.len == parser.raw.len);
        assert(position <= parser.count());

        if (position == parser.count()) {
            const span: Span = if (parser.position_previous_of(position)) |held|
                parser.tokens[held].span()
            else
                .{ .offset = @intCast(parser.source.len), .length = 0 };

            parser.record_span(span, kind, .{ .expected = expected });

            return;
        }

        const whole = parser.tokens[position].span();
        const divided = parser.split_kind != null and position == parser.position;
        const bytes = if (divided) parser.split_bytes else 0;
        const found = if (divided) parser.split_kind.? else parser.raw[position];

        assert(bytes < whole.length or whole.length == 0);

        parser.record_span(
            .{ .offset = whole.offset + bytes, .length = whole.length - bytes },
            kind,
            .{ .expected = expected, .found = found },
        );
    }

    fn record_span(
        parser: *Parser,
        span: Span,
        kind: Diagnostic.Kind,
        kinds: RecordKinds,
    ) void {
        assert(!kind.is_indentation());
        assert(span.length <= std.math.maxInt(u32) - span.offset);
        if (kinds.expected) |held| assert(held.is_token());
        if (kinds.found) |held| assert(held.is_token());

        const pushed: Diagnostic = .{
            .expected = if (kinds.expected) |held| held.to_u16() else null,
            .found = if (kinds.found) |held| held.to_u16() else null,
            .kind = kind,
            .span = span,
        };

        parser.tree.push_diagnostic(pushed) catch |err| switch (err) {
            error.Truncated => {
                if (parser.outcome == .complete) parser.outcome = .{ .truncated = .diagnostics };
            },
        };
    }

    pub fn enclose(parser: *Parser, checkpoint: Checkpoint, kind: Kind) void {
        assert(kind.is_node());
        assert(checkpoint.index <= parser.events.count());

        parser.events.start_at(checkpoint, kind);
        parser.events.finish();
    }

    pub fn wrap(parser: *Parser, kind: Kind) void {
        assert(parser.position <= parser.count());
        assert(kind.is_node());

        parser.open(kind);
        parser.emit();
        parser.events.finish();
    }

    fn expect(parser: *Parser, kind: Kind, failure: Diagnostic.Kind) bool {
        assert(!failure.is_indentation());
        assert(parser.position <= parser.count());
        assert(kind.is_token());

        if (parser.eat(kind)) return true;

        parser.record_expected(failure, kind);

        return false;
    }

    fn expect_first(parser: *Parser, kind: Kind, failure: Diagnostic.Kind) bool {
        assert(!failure.is_indentation());
        assert(kind.is_token());

        if (parser.eat_first(kind)) return true;

        parser.record_expected(failure, kind);

        return false;
    }

    fn expect_semicolon(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        if (parser.eat(.semicolon)) return;

        if (parser.semicolon_omitted()) {
            parser.record_behind_expected(.unexpected_token, .semicolon);
        } else {
            parser.record_expected(.unexpected_token, .semicolon);
        }
    }

    fn expect_module_body(parser: *Parser) bool {
        assert(!parser.at(.semicolon));
        assert(parser.position <= parser.count());

        if (parser.eat(.brace_open)) return true;

        parser.expect_semicolon();

        return false;
    }

    fn semicolon_omitted(parser: *Parser) bool {
        assert(!parser.at(.semicolon));
        assert(parser.significant_next >= parser.position);

        const kind = parser.current() orelse return false;
        const held = parser.previous() orelse return false;
        const position = parser.significant(parser.position);
        const between = parser.source[parser.tokens[held].end()..parser.tokens[position].offset];
        if (std.mem.findScalar(u8, between, '\n') == null) return false;

        const clear = kind == .brace_close or kind == .pound;
        if (clear) return true;
        if (opens_an_item(kind)) return true;
        return parser.opens_an_expression();
    }

    fn fault_count(parser: *const Parser) u32 {
        const held = parser.tree.diagnostic_slice();

        assert(held.len <= std.math.maxInt(u32));

        return @intCast(held.len);
    }

    pub fn eat(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());

        if (!parser.at(kind)) return false;

        assert(parser.significant_next < parser.count());

        parser.bump();

        return true;
    }

    fn eat_first(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());

        if (parser.eat(kind)) return true;

        const held = parser.current() orelse return false;
        const pair = split_of(held) orelse return false;
        if (pair.kind != kind) return false;

        parser.skip_trivia();

        assert(parser.position == parser.significant_next);

        parser.split_bytes += 1;
        parser.split_kind = pair.next;

        return true;
    }

    fn eat_word(parser: *Parser, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.position <= parser.count());

        if (!parser.word(text)) return false;

        parser.bump();

        return true;
    }

    pub fn bump(parser: *Parser) void {
        parser.skip_trivia();
        parser.emit();
    }

    pub fn open(parser: *Parser, kind: Kind) void {
        assert(parser.position <= parser.count());
        assert(kind.is_node());

        parser.skip_trivia();
        parser.events.start(kind);
    }

    pub fn anchor(parser: *Parser) Checkpoint {
        assert(parser.position <= parser.count());

        parser.skip_trivia();

        const checkpoint = parser.events.checkpoint();

        assert(checkpoint.index <= parser.events.count());

        return checkpoint;
    }

    fn skip_trivia(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        const next = parser.kind_at(parser.significant_next);
        const unattached = next == null or unattached_after_doc(next.?);

        for (parser.position..parser.raw.len) |_| {
            const kind = parser.raw[parser.position];
            if (!is_layout(kind)) break;

            if (kind == .doc_comment) {
                const text = parser.tokens[parser.position].text(parser.source);
                const pends = outer_documented(text) and parser.doc_pending == index_none;

                if (trivia_invalid(text, unattached)) {
                    parser.record_at(parser.position, .unexpected_token);
                } else if (pends) {
                    parser.doc_pending = parser.position;
                } else {}
            }

            parser.emit();
        }

        assert(parser.position == parser.significant_next);
    }

    fn skip_operand_trivia(parser: *Parser) void {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        for (parser.position..parser.raw.len) |_| {
            const kind = parser.raw[parser.position];
            if (!is_layout(kind)) break;

            if (kind == .doc_comment) {
                const text = parser.tokens[parser.position].text(parser.source);

                if (outer_documented(text)) {
                    parser.attributed = parser.significant_next;
                } else if (inner_documented(text)) {
                    parser.record_at(parser.position, .unexpected_token);
                } else {}
            }

            parser.emit();
        }

        if (parser.doc_pending != index_none) {
            parser.attributed = parser.position;
            parser.doc_pending = index_none;
        }

        assert(parser.position == parser.significant_next);
    }

    fn skip_inner_trivia(parser: *Parser) bool {
        assert(parser.position <= parser.count());
        assert(parser.significant_next >= parser.position);

        for (parser.position..parser.raw.len) |_| {
            const kind = parser.raw[parser.position];
            if (!is_layout(kind)) break;

            if (kind == .doc_comment) {
                const text = parser.tokens[parser.position].text(parser.source);
                if (outer_documented(text)) return false;
            }

            parser.emit();
        }

        assert(parser.position == parser.significant_next);

        return true;
    }

    pub fn emit(parser: *Parser) void {
        assert(parser.position <= parser.count());

        const kind = parser.kind_at(parser.position) orelse return;

        if (is_layout(kind)) {
            assert(parser.split_kind == null);

            parser.events.layout(parser.position);
        } else {
            if (parser.doc_pending != index_none) {
                parser.record_at(parser.doc_pending, .unexpected_token);
                parser.doc_pending = index_none;
            }

            parser.events.token(parser.position);
        }

        parser.position += 1;
        parser.split_bytes = 0;
        parser.split_kind = null;

        if (parser.position > parser.significant_next) {
            parser.significant_next = parser.significant_scan(parser.position);
        }

        assert(parser.significant_next >= parser.position);
    }

    fn word(parser: *Parser, text: []const u8) bool {
        assert(text.len > 0);
        assert(parser.position <= parser.count());

        return parser.word_at(parser.significant(parser.position), text);
    }

    pub fn word_at(parser: *Parser, position: u32, text: []const u8) bool {
        assert(position <= parser.count());
        assert(text.len > 0);

        if (parser.kind_at(position) != .identifier) return false;
        return std.mem.eql(u8, parser.tokens[position].text(parser.source), text);
    }

    fn joined(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.position <= parser.count());

        return parser.joined_pair(&.{ .first = kind, .second = kind });
    }

    fn joined_pair(parser: *Parser, pair: *const struct { first: Kind, second: Kind }) bool {
        const position = parser.significant(parser.position);

        assert(position <= parser.count());
        assert(pair.first.is_token());
        assert(pair.second.is_token());

        if (parser.kind_at(position) != pair.first) return false;
        if (parser.kind_at(position + 1) != pair.second) return false;
        return parser.tokens[position].end() == parser.tokens[position + 1].offset;
    }

    pub fn at(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());
        assert(parser.significant_next >= parser.position);

        return parser.current() == kind;
    }

    pub fn peek(parser: *Parser) Kind {
        assert(parser.significant_next >= parser.position);

        return parser.current() orelse .error_token;
    }

    pub fn peek_ahead(parser: *Parser, distance: u32) Kind {
        assert(distance > 0);
        assert(distance <= lookahead_max);

        return parser.ahead(distance) orelse .error_token;
    }

    fn previous(parser: *const Parser) ?u32 {
        assert(parser.position <= parser.count());
        assert(parser.raw.len == parser.tokens.len);

        return parser.position_previous_of(parser.position);
    }

    fn position_previous_of(parser: *const Parser, from: u32) ?u32 {
        assert(from <= parser.count());

        var position = from;

        while (position > 0) {
            position -= 1;

            assert(position < parser.count());

            if (!is_layout(parser.raw[position])) return position;
        }

        return null;
    }

    pub fn ahead(parser: *Parser, distance: u32) ?Kind {
        assert(distance > 0);
        assert(distance <= lookahead_max);

        return parser.kind_at(parser.ahead_position(distance));
    }

    pub fn ahead_position(parser: *Parser, distance: u32) u32 {
        assert(distance > 0);

        var position = parser.significant(parser.position);

        assert(distance <= lookahead_max);

        for (0..distance) |_| {
            position = parser.significant(position + 1);
        }

        return position;
    }

    fn at_first(parser: *Parser, kind: Kind) bool {
        assert(kind.is_token());

        const held = parser.current() orelse return false;
        if (held == kind) return true;

        const pair = split_of(held) orelse return false;

        assert(pair.kind.is_token());

        return pair.kind == kind;
    }

    pub fn current(parser: *Parser) ?Kind {
        assert(parser.significant_next >= parser.position);
        assert(parser.significant_next <= parser.count());

        if (parser.split_kind) |rest| return rest;
        return parser.kind_at(parser.significant(parser.position));
    }

    pub fn significant(parser: *Parser, from: u32) u32 {
        assert(from >= parser.position);
        assert(parser.significant_next >= parser.position);

        if (from == parser.position) return parser.significant_next;
        return parser.significant_scan(from);
    }

    pub fn significant_scan(parser: *Parser, from: u32) u32 {
        assert(from < std.math.maxInt(u32));

        var position = from;

        while (position < parser.raw.len) : (position += 1) {
            if (!is_layout(parser.raw[position])) break;
        }

        assert(position >= from);

        return position;
    }

    fn start_of(parser: *const Parser, checkpoint: Checkpoint) u32 {
        const items = parser.events.items.const_slice();

        assert(checkpoint.index < items.len);

        for (items[checkpoint.index..]) |event| {
            switch (event) {
                .token => |position| return position,
                else => {},
            }
        }

        assert(parser.position <= parser.count());

        return parser.position;
    }

    pub fn kind_at(parser: *Parser, position: u32) ?Kind {
        assert(parser.raw.len == parser.tokens.len);

        if (position >= parser.raw.len) return null;
        return parser.raw[position];
    }

    pub fn count(parser: *const Parser) u32 {
        assert(parser.raw.len <= std.math.maxInt(u32));

        return @intCast(parser.raw.len);
    }

    pub fn steps(parser: *const Parser) u32 {
        const returned = parser.count() + 1;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }
};

fn member_kind_of(family: Kind, kinds: [4]Kind) Kind {
    assert(family.is_node());

    for (kinds) |kind| assert(kind.is_node());

    return switch (family) {
        .item_fn => kinds[0],
        .trait_item_fn => kinds[1],
        .impl_item_fn => kinds[2],
        else => kinds[3],
    };
}
