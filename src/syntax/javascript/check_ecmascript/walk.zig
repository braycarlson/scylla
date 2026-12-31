const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Hoisted = @import("hoisted.zig").Hoisted;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const bindings = @import("bindings.zig");
const classes = @import("classes.zig");
const expressions = @import("expressions.zig");
const modules = @import("modules.zig");
const names = @import("names.zig");
const nodes = @import("nodes.zig");
const offset_none = @import("../scratch.zig").offset_none;
const tokens = @import("tokens.zig");
const tree_module = @import("../../tree.zig");
const type_scan = @import("../check_typescript.zig").scan;
const Tree = TreeType(Kind);

const Frame = struct {
    allows_await_expression: bool,
    allows_new_target: bool,
    allows_return: bool,
    allows_super_call: bool,
    allows_super_property: bool,
    allows_yield_expression: bool,
    ambient: bool,
    forbids_arguments: bool,
    forbids_await_ident: bool,
    forbids_yield_ident: bool,
    in_async_context: bool,
    in_module_top_level: bool,
    label_outer: u32,
    loop_depth: u16,
    node: u32,
    previous: u32,
    strict: bool,
    switch_depth: u16,
    type_depth: u16,
};

const IdentNameContext = struct {
    forbids_await: bool,
    forbids_yield: bool,
};

const ClassFrame = struct {
    node: u32,
    outermost: u32,
    previous: u32,
};

const PrivateOpen = struct {
    count: u32,
};

const LabelEntry = struct {
    is_iteration: bool,
    named: u32,
    node: u32,
    previous: u32,
    shadowed: u32,
};

const LabelNamed = struct {
    label: u32,
};

const Labels = names.TableType(LabelNamed);
const PrivatesOpen = names.TableType(PrivateOpen);

const Walker = struct {
    class: u32,
    context: *const Context,
    frame: u32,
    frame_first: Frame,
    hoisted: Hoisted = .{},
    label: u32,
    labels: Labels = .empty,
    privates: PrivatesOpen = .empty,
    outcome: *Structure,
    patterns: expressions.AssignedPatterns = .{},
    tree: *Tree,

    fn init(context: *const Context, tree: *Tree, outcome: *Structure) Walker {
        assert(context.tokens.len == context.raw.len);
        assert(tree.count() <= std.math.maxInt(u32));

        const is_module = context.goal == .module;
        const is_cjs_wrapper = context.goal == .commonjs and !context.dialect.typed();
        const is_module_top = if (context.dialect.typed())
            is_module or type_scan.is_module_file(context, tree)
        else
            is_module;

        const is_strict = is_module or (context.dialect.typed() and !context.ambient);

        const frame_first: Frame = .{
            .allows_await_expression = is_module or context.dialect.typed(),
            .allows_new_target = is_cjs_wrapper,
            .allows_return = is_cjs_wrapper,
            .allows_super_call = false,
            .allows_super_property = false,
            .allows_yield_expression = false,
            .ambient = context.ambient,
            .forbids_arguments = false,
            .forbids_await_ident = is_module or (is_module_top and !context.ambient),
            .forbids_yield_ident = false,
            .in_async_context = false,
            .in_module_top_level = is_module_top and !context.ambient,
            .label_outer = offset_none,
            .loop_depth = 0,
            .node = std.math.maxInt(u32),
            .previous = offset_none,
            .strict = is_strict,
            .switch_depth = 0,
            .type_depth = 0,
        };

        return .{
            .class = offset_none,
            .context = context,
            .frame = offset_none,
            .frame_first = frame_first,
            .label = offset_none,
            .outcome = outcome,
            .tree = tree,
        };
    }

    fn frame_at(walker: *const Walker, offset: u32) *const Frame {
        assert(offset == offset_none or offset < walker.context.scratch.used);
        assert(walker.frame_first.previous == offset_none);

        if (offset == offset_none) return &walker.frame_first;
        return walker.context.scratch.at(Frame, offset);
    }

    fn top(walker: *const Walker) *const Frame {
        return walker.frame_at(walker.frame);
    }

    fn push_frame(walker: *Walker, frame: *const Frame) void {
        assert(frame.node < walker.tree.count());
        assert(walker.frame == offset_none or walker.frame < walker.context.scratch.used);

        var next = frame.*;

        next.previous = walker.frame;

        if (walker.context.scratch.create(Frame, next)) |offset| {
            walker.frame = offset;
        } else {
            nodes.record_exhausted(walker.outcome);
        }
    }

    fn enter(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        walker.maybe_enter_parent_boundary(node);

        const kind = walker.tree.kind_at(node);

        switch (kind) {
            .program => walker.enter_program(node),
            .abstract_class_declaration, .class, .class_declaration => walker.enter_class(node),
            .class_body => walker.enter_class_body(node),
            .class_static_block => walker.enter_static_block(node),
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            => walker.enter_function(node),
            .arrow_function => walker.enter_arrow(node),
            .method_definition => walker.enter_method(node),
            .abstract_method_signature, .method_signature => {
                classes.check_accessor_parameters(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
                walker.enter_type_container(node);
            },
            .ambient_declaration => walker.enter_ambient(node),
            .internal_module, .module => walker.enter_namespace(node),
            .decorator => walker.enter_decorator(node),
            .statement_block => walker.enter_statement_block(node),
            .switch_body => {
                bindings.check_block_redeclarations(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.top().strict,
                    &walker.hoisted,
                );
            },
            .catch_clause => {
                bindings.check_catch_redeclarations(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.top().strict,
                    &walker.hoisted,
                );
            },
            else => walker.enter_other(node, kind),
        }
    }

    fn enter_other(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        if (walker.unfinished(node, kind)) return;

        switch (kind) {
            .do_statement, .for_in_statement, .for_statement, .while_statement => {
                walker.enter_loop(node, kind);
            },
            .switch_statement => walker.enter_switch(node),
            .enum_body => walker.enter_enum_body(node),
            .labeled_statement => walker.enter_labeled(node),
            .break_statement => walker.check_break(node),
            .continue_statement => walker.check_continue(node),
            .return_statement => {
                if (!walker.top().allows_return) {
                    nodes.record_early(
                        walker.context,
                        walker.tree,
                        walker.outcome,
                        .invalid_return,
                        walker.tree.at(node).token_start,
                    );
                }
            },
            .with_statement => {
                if (walker.top().strict) {
                    nodes.record_early(
                        walker.context,
                        walker.tree,
                        walker.outcome,
                        .invalid_strict_syntax,
                        walker.tree.at(node).token_start,
                    );
                }
            },
            .lexical_declaration => walker.enter_lexical(node),
            .variable_declaration => {
                bindings.check_missing_initializers(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.top().ambient,
                );
            },
            .interface_declaration, .type_alias_declaration => {
                bindings.check_declaration_position(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.top().strict,
                );

                if (kind == .type_alias_declaration) walker.enter_type_container(node);
            },
            else => walker.enter_expression_or_leaf(node, kind),
        }
    }

    fn unfinished(walker: *const Walker, node: u32, kind: Kind) bool {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        const context = walker.context;
        const parent = walker.tree.parent_of(node) orelse return false;
        const called = walker.tree.kind_at(parent) == .call_expression;

        const suspended = switch (kind) {
            .import_node => context.interrupted(walker.tree, parent),
            .super => context.interrupted(walker.tree, if (called) parent else node),
            else => context.interrupted(walker.tree, node),
        };

        if (!suspended) return false;

        return switch (kind) {
            .array_pattern,
            .break_statement,
            .call_expression,
            .continue_statement,
            .export_statement,
            .formal_parameters,
            .import_attribute,
            .import_node,
            .import_specifier,
            .import_statement,
            .meta_property,
            .new_expression,
            .object,
            .object_pattern,
            .super,
            .unary_expression,
            .update_expression,
            => true,
            else => false,
        };
    }

    fn enter_expression_or_leaf(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        const frame = walker.top();

        switch (kind) {
            .assignment_expression, .augmented_assignment_expression => {
                expressions.check_assignment(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    frame.strict,
                );
            },
            .update_expression => {
                expressions.check_update(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    frame.strict,
                );
            },
            .array_pattern, .object_pattern => {
                expressions.check_pattern_rest(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.patterns.holds(walker.context, walker.tree, node),
                );
            },
            .formal_parameters => {
                expressions.check_formal_parameters_rest(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
            },
            .object => {
                if (walker.patterns.holds(walker.context, walker.tree, node)) return;

                expressions.check_object_literal(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
            },
            else => walker.enter_call_or_op(node, kind),
        }
    }

    fn enter_call_or_op(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        const frame = walker.top();

        switch (kind) {
            .call_expression => {
                expressions.check_call_expression(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
            },
            .new_expression => {
                expressions.check_new_expression(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
            },
            .binary_expression => {
                expressions.check_binary_expression(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                );
            },
            .unary_expression => {
                expressions.check_delete(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    frame.strict,
                );
            },
            .throw_statement => expressions.check_throw_statement(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
            ),
            .super => {
                expressions.check_super(walker.context, walker.tree, walker.outcome, node, .{
                    .allows_super_call = frame.allows_super_call,
                    .allows_super_property = frame.allows_super_property,
                });
            },
            .await_expression => {
                walker.check_suspension_expression(
                    node,
                    frame.allows_await_expression,
                    .invalid_await,
                );
            },
            .yield_expression => {
                walker.check_suspension_expression(
                    node,
                    frame.allows_yield_expression,
                    .invalid_yield,
                );
            },
            else => walker.enter_module_or_leaf(node, kind),
        }
    }

    fn check_suspension_expression(
        walker: *Walker,
        node: u32,
        allowed: bool,
        kind: Diagnostic.Kind,
    ) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        if (!allowed) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                kind,
                walker.tree.at(node).token_start,
            );
        }
    }

    fn enter_module_or_leaf(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        switch (kind) {
            .import_node => {
                expressions.check_import_node(walker.context, walker.tree, walker.outcome, node);
            },
            .meta_property => {
                expressions.check_meta_property(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    node,
                    walker.top().allows_new_target,
                );
            },
            .import_statement => {
                modules.check_module_position(walker.context, walker.tree, walker.outcome, node);
            },
            .export_statement => {
                modules.check_module_position(walker.context, walker.tree, walker.outcome, node);
                modules.check_export_statement(walker.context, walker.tree, walker.outcome, node);
            },
            .import_attribute => {
                modules.check_import_attribute(walker.context, walker.tree, walker.outcome, node);
            },
            .import_specifier => {
                modules.check_import_specifier(walker.context, walker.tree, walker.outcome, node);
            },
            .private_property_identifier => walker.check_private_ident(node),
            .identifier_node,
            .shorthand_property_identifier,
            .shorthand_property_identifier_pattern,
            .statement_identifier,
            .undefined,
            => walker.check_ident_node(node, kind),
            .number_node => walker.check_number_node(node),
            .string_node => walker.check_string_node(node),
            .call_signature,
            .construct_signature,
            .constructor_type,
            .function_signature,
            .function_type,
            .interface_body,
            .nested_type_identifier,
            .object_type,
            .type_annotation,
            .type_arguments,
            .type_query,
            => walker.enter_type_container(node),
            else => {},
        }
    }

    fn leave(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const scratch = walker.context.scratch;

        if (walker.label != offset_none) {
            const label = scratch.at(LabelEntry, walker.label);

            if (label.node == node) {
                const previous = label.previous;

                scratch.at(Labels.Entry, label.named).value.label = label.shadowed;
                scratch.release(walker.label);
                walker.label = previous;
            }
        }

        if (walker.class != offset_none) {
            const class = scratch.at(ClassFrame, walker.class);

            if (class.node == node) {
                const previous = class.previous;

                walker.close_private_names();
                scratch.release(walker.class);
                walker.class = previous;
            }
        }

        for (0..node_frame_max) |_| {
            if (walker.top().node != node) break;

            const previous = walker.top().previous;

            scratch.release(walker.frame);
            walker.frame = previous;
        }

        assert(walker.top().node != node);
    }

    fn maybe_enter_parent_boundary(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const parent = walker.tree.parent_of(node) orelse return;
        const parent_kind = walker.tree.kind_at(parent);

        const is_field = parent_kind == .field_definition or
            parent_kind == .public_field_definition;

        if (is_field) {
            const equals = nodes.node_first_direct_token(
                walker.context,
                walker.tree,
                parent,
                .equal,
            ) orelse return;

            if (walker.tree.at(node).token_start > equals) {
                const allows_super_property = if (walker.context.dialect.typed())
                    class_member_in_derived_class(walker.context, walker.tree, parent)
                else
                    true;
                var next = walker.top().*;

                next.allows_await_expression = false;
                next.allows_new_target = !walker.context.dialect.typed();
                next.allows_return = false;
                next.allows_super_call = false;
                next.allows_super_property = allows_super_property;
                next.allows_yield_expression = false;
                next.forbids_arguments = true;
                next.forbids_await_ident = walker.nested_forbids_await(next.ambient);
                next.forbids_yield_ident = false;
                next.in_async_context = false;
                next.in_module_top_level = false;
                next.label_outer = walker.label;
                next.loop_depth = 0;
                next.node = node;
                next.strict = true;
                next.switch_depth = 0;

                walker.push_frame(&next);
            }

            return;
        }

        if (parent_kind == .method_definition) {
            const kind = walker.tree.kind_at(node);
            const inner_part = kind == .formal_parameters or kind == .statement_block;

            if (inner_part) {
                walker.push_method_inner_frame(.{ .child_node = node, .method_node = parent });
            }
        }
    }

    fn push_method_inner_frame(
        walker: *Walker,
        options: struct { child_node: u32, method_node: u32 },
    ) void {
        assert(options.method_node < walker.tree.count());
        assert(options.child_node < walker.tree.count());

        const outer = walker.top().*;

        const information = nodes.class_member_information(
            walker.context,
            walker.tree,
            options.method_node,
        );

        const derived = nodes.method_is_derived_constructor(
            walker.context,
            walker.tree,
            options.method_node,
            information,
        );
        const parent = walker.tree.parent_of(options.method_node);
        const in_class_body = parent != null and walker.tree.kind_at(parent.?) == .class_body;
        const check_derived_super = walker.context.dialect.typed() and in_class_body;

        const allows_super_property = if (check_derived_super)
            class_member_in_derived_class(walker.context, walker.tree, options.method_node)
        else
            true;
        const is_body = walker.tree.kind_at(options.child_node) == .statement_block;
        var next = outer;

        next.allows_await_expression = information.is_async and is_body;
        next.allows_new_target = !walker.context.dialect.typed() or
            method_is_constructor(walker.context, walker.tree, options.method_node);
        next.allows_return = true;
        next.allows_super_call = derived;
        next.allows_super_property = allows_super_property;
        next.allows_yield_expression = information.is_generator and is_body;
        next.forbids_arguments = false;

        next.forbids_await_ident = information.is_async or walker.nested_forbids_await(
            next.ambient,
        );

        next.forbids_yield_ident = information.is_generator;
        next.in_async_context = information.is_async;
        next.in_module_top_level = false;
        next.label_outer = walker.label;
        next.loop_depth = 0;
        next.node = options.child_node;

        const body = nodes.function_body_block(walker.tree, options.method_node);

        const directive = if (body) |block|
            nodes.body_use_strict_directive(walker.context, walker.tree, block)
        else
            null;

        next.strict = outer.strict or (directive != null);
        next.switch_depth = 0;

        walker.push_frame(&next);
    }

    fn enter_program(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .program);

        const directed = nodes.body_use_strict_directive(walker.context, walker.tree, node) != null;

        if (directed) {
            var next = walker.top().*;

            next.node = node;
            next.strict = true;

            walker.push_frame(&next);
        }

        bindings.check_program_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            walker.top().strict,
        );
    }

    fn enter_class(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const kind = walker.tree.kind_at(node);
        const is_declaration = kind == .class_declaration or kind == .abstract_class_declaration;

        if (is_declaration) {
            bindings.check_declaration_position(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                walker.top().strict,
            );
        }

        var next = walker.top().*;

        next.node = node;
        next.strict = true;

        walker.push_frame(&next);

        if (nodes.class_name_node(walker.tree, node)) |name| {
            if (walker.tree.kind_at(name) == .type_identifier) {
                walker.check_strict_binding_name(name);
            }
        }
    }

    fn enter_class_body(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .class_body);

        var next = walker.top().*;

        next.in_module_top_level = false;
        next.node = node;

        walker.push_frame(&next);

        const created = walker.context.scratch.create(ClassFrame, .{
            .node = node,
            .outermost = if (walker.class == offset_none)
                node
            else
                walker.context.scratch.at(ClassFrame, walker.class).outermost,
            .previous = walker.class,
        });

        walker.class = created orelse {
            nodes.record_exhausted(walker.outcome);

            return;
        };

        classes.check_class_body(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            walker.top().ambient,
        );

        walker.open_private_names();
    }

    fn open_private_names(walker: *Walker) void {
        const context = walker.context;

        assert(walker.class != offset_none);
        assert(walker.class < context.scratch.used);

        for (walker.private_names()) |*declared| {
            const name = declared.value.name;
            var matches = walker.privates.find(context, walker.tree, name);

            const open = matches.next() orelse
                walker.privates.insert_kept(context, walker.tree, name, .{ .count = 0 }) orelse
                return nodes.record_exhausted(walker.outcome);

            open.value.count += 1;
        }
    }

    fn close_private_names(walker: *Walker) void {
        const context = walker.context;

        assert(walker.class != offset_none);
        assert(walker.class < context.scratch.used);

        for (walker.private_names()) |*declared| {
            var matches = walker.privates.find(context, walker.tree, declared.value.name);
            const open = matches.next() orelse return;

            open.value.count -= 1;
        }
    }

    fn private_names(walker: *const Walker) []const classes.PrivateNames.Held {
        const start = walker.class + @sizeOf(ClassFrame);

        assert(walker.class != offset_none);
        assert(start <= walker.context.scratch.used);

        return classes.PrivateNames.inserted_from(walker.context, start);
    }

    fn enter_static_block(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .class_static_block);

        const allows_super_property = if (walker.context.dialect.typed())
            class_member_in_derived_class(walker.context, walker.tree, node)
        else
            true;
        var next = walker.top().*;

        next.allows_await_expression = false;
        next.allows_new_target = !walker.context.dialect.typed();
        next.allows_return = false;
        next.allows_super_call = false;
        next.allows_super_property = allows_super_property;
        next.allows_yield_expression = false;
        next.forbids_arguments = true;
        next.forbids_await_ident = true;
        next.forbids_yield_ident = false;
        next.in_async_context = true;
        next.in_module_top_level = false;
        next.label_outer = walker.label;
        next.loop_depth = 0;
        next.node = node;
        next.strict = true;
        next.switch_depth = 0;

        walker.push_frame(&next);

        bindings.check_static_block_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
        );
    }

    fn check_function_strict(walker: *Walker, node: u32) bool {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const body = nodes.function_body_block(walker.tree, node) orelse return walker.top().strict;
        const directive = nodes.body_use_strict_directive(walker.context, walker.tree, body) orelse
            return walker.top().strict;

        if (nodes.function_is_simple_parameters(walker.context, walker.tree, node)) return true;

        nodes.record_early(
            walker.context,
            walker.tree,
            walker.outcome,
            .invalid_strict_syntax,
            walker.tree.at(directive).token_start,
        );

        return true;
    }

    fn enter_function(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const kind = walker.tree.kind_at(node);
        const outer = walker.top().*;

        const is_declaration = kind == .function_declaration or
            kind == .generator_function_declaration;

        if (is_declaration) {
            bindings.check_declaration_position(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                outer.strict,
            );
        }

        const is_async = nodes.function_is_async(walker.context, walker.tree, node);
        var next = outer;

        next.allows_await_expression = is_async;
        next.allows_new_target = true;
        next.allows_return = true;
        next.allows_super_call = false;
        next.allows_super_property = false;

        const is_generator = nodes.function_is_generator(walker.context, walker.tree, node);

        next.allows_yield_expression = is_generator;
        next.forbids_arguments = false;
        next.forbids_await_ident = is_async or walker.nested_forbids_await(next.ambient);
        next.forbids_yield_ident = is_generator;
        next.in_async_context = is_async;
        next.in_module_top_level = false;
        next.label_outer = walker.label;
        next.loop_depth = 0;
        next.node = node;

        const fn_strict = walker.check_function_strict(node);

        next.strict = fn_strict;
        next.switch_depth = 0;

        walker.push_frame(&next);

        bindings.check_duplicate_parameters(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            fn_strict,
        );
        bindings.check_function_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            fn_strict,
        );
    }

    fn enter_arrow(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .arrow_function);

        const is_async = nodes.function_is_async(walker.context, walker.tree, node);
        var next = walker.top().*;

        next.allows_await_expression = is_async;
        next.allows_return = true;

        if (walker.context.dialect.typed()) next.allows_super_call = false;

        next.allows_yield_expression = false;
        next.forbids_await_ident = is_async or walker.nested_forbids_await(next.ambient);
        next.forbids_yield_ident = false;
        next.in_async_context = is_async;
        next.in_module_top_level = false;
        next.label_outer = walker.label;
        next.loop_depth = 0;
        next.node = node;

        const fn_strict = walker.check_function_strict(node);

        next.strict = fn_strict;
        next.switch_depth = 0;

        walker.push_frame(&next);

        bindings.check_duplicate_parameters(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            fn_strict,
        );
        bindings.check_function_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            fn_strict,
        );
    }

    fn enter_method(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .method_definition);

        classes.check_accessor_parameters(walker.context, walker.tree, walker.outcome, node);

        const method_strict = walker.check_function_strict(node);

        bindings.check_duplicate_parameters(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            method_strict,
        );
        bindings.check_function_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            method_strict,
        );
    }

    fn enter_ambient(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .ambient_declaration);

        var next = walker.top().*;

        next.allows_await_expression = false;
        next.allows_yield_expression = false;
        next.ambient = true;
        next.forbids_await_ident = false;
        next.in_async_context = false;
        next.in_module_top_level = false;
        next.node = node;

        walker.push_frame(&next);
    }

    fn nested_forbids_await(walker: *const Walker, ambient: bool) bool {
        assert(walker.context.tokens.len == walker.context.raw.len);
        assert(walker.frame_first.previous == offset_none);

        if (walker.context.dialect.typed()) return false;
        return walker.context.goal == .module and !ambient;
    }

    fn enter_namespace(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        var next = walker.top().*;

        next.allows_await_expression = false;
        next.allows_new_target = false;
        next.allows_yield_expression = false;
        next.forbids_await_ident = false;
        next.in_module_top_level = false;
        next.node = node;

        walker.push_frame(&next);
    }

    fn enter_type_container(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        var next = walker.top().*;

        switch (walker.tree.kind_at(node)) {
            .interface_body, .object_type => next.in_module_top_level = false,
            else => {},
        }

        next.node = node;
        next.type_depth +|= 1;

        walker.push_frame(&next);
    }

    fn enter_decorator(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .decorator);

        expressions.check_decorator(walker.context, walker.tree, walker.outcome, node);

        if (walker.tree.parent_of(node)) |parent| {
            const parent_kind = walker.tree.kind_at(parent);
            const on_class = parent_kind == .class or parent_kind == .class_declaration or
                parent_kind == .abstract_class_declaration;

            if (on_class) {
                var next = walker.top().*;

                next.node = node;
                next.strict = walker.frame_at(next.previous).strict;

                walker.push_frame(&next);
            }
        }
    }

    fn enter_statement_block(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .statement_block);

        if (walker.tree.parent_of(node)) |parent| {
            switch (walker.tree.kind_at(parent)) {
                .ambient_declaration,
                .arrow_function,
                .catch_clause,
                .class_static_block,
                .function_declaration,
                .function_expression,
                .generator_function,
                .generator_function_declaration,
                .internal_module,
                .method_definition,
                .module,
                => return,
                else => {},
            }
        }

        bindings.check_block_redeclarations(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            walker.top().strict,
            &walker.hoisted,
        );
    }

    fn enter_loop(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const strict = walker.top().strict;
        const is_for = kind == .for_statement or kind == .for_in_statement;

        if (is_for) {
            bindings.check_for_head_redeclarations(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                strict,
                &walker.hoisted,
            );
        }

        if (kind == .for_in_statement) {
            walker.check_for_await(node);
            bindings.check_let_lexical_name(walker.context, walker.tree, walker.outcome, node);
            bindings.check_for_in_initializer(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                strict,
            );
            expressions.check_for_in_target(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                strict,
            );
        }

        var next = walker.top().*;

        next.loop_depth +|= 1;
        next.node = node;

        walker.push_frame(&next);
    }

    fn check_for_await(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .for_in_statement);

        if (walker.top().allows_await_expression) return;

        const position = nodes.node_first_direct_token(
            walker.context,
            walker.tree,
            node,
            .await_keyword,
        ) orelse return;

        nodes.record_early(walker.context, walker.tree, walker.outcome, .invalid_await, position);
    }

    fn enter_switch(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .switch_statement);

        var next = walker.top().*;

        next.node = node;
        next.switch_depth +|= 1;

        walker.push_frame(&next);
    }

    fn enter_enum_body(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .enum_body);

        var next = walker.top().*;

        next.allows_await_expression = false;
        next.allows_new_target = false;
        next.allows_yield_expression = false;
        next.node = node;

        walker.push_frame(&next);
    }

    fn enter_labeled(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .labeled_statement);

        bindings.check_labeled_ts_body(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            walker.top().strict,
        );

        const ident = walker.tree.child_first_of(node) orelse return;

        if (walker.find_label(ident) != null) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .duplicate_label,
                walker.tree.at(ident).token_start,
            );
        }

        walker.push_label(.{ .ident = ident, .node = node });
    }

    fn push_label(walker: *Walker, options: struct { ident: u32, node: u32 }) void {
        const context = walker.context;
        const ident = options.ident;
        const node = options.node;
        const scratch = context.scratch;

        assert(walker.tree.kind_at(node) == .labeled_statement);
        assert(node < ident);

        var matches = walker.labels.find(context, walker.tree, ident);

        const named = matches.next() orelse
            walker.labels.insert_kept(context, walker.tree, ident, .{ .label = offset_none }) orelse
            return nodes.record_exhausted(walker.outcome);

        walker.label = scratch.create(LabelEntry, .{
            .is_iteration = walker.label_iterates(node),
            .named = scratch.offset_of(named),
            .node = node,
            .previous = walker.label,
            .shadowed = named.value.label,
        }) orelse return nodes.record_exhausted(walker.outcome);

        named.value.label = walker.label;
    }

    fn label_iterates(walker: *const Walker, node: u32) bool {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .labeled_statement);

        if (walker.label != offset_none) {
            const outer = walker.context.scratch.at(LabelEntry, walker.label);
            if (outer.node == walker.tree.parent_of(node)) return outer.is_iteration;
        }

        return label_targets_iteration(walker.tree, node);
    }

    fn check_break(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .break_statement);

        const frame = walker.top();

        if (nodes.child_first_of_kind(walker.tree, node, .statement_identifier)) |ident| {
            if (walker.find_label(ident) == null) {
                nodes.record_early(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    .undefined_label,
                    walker.tree.at(ident).token_start,
                );
            }

            return;
        }

        const outside = frame.loop_depth == 0 and frame.switch_depth == 0;

        if (outside) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_break_or_continue,
                walker.tree.at(node).token_start,
            );
        }
    }

    fn check_continue(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .continue_statement);

        const frame = walker.top();

        if (nodes.child_first_of_kind(walker.tree, node, .statement_identifier)) |ident| {
            if (walker.find_label(ident)) |target| {
                if (!target.is_iteration) {
                    nodes.record_early(
                        walker.context,
                        walker.tree,
                        walker.outcome,
                        .invalid_label,
                        walker.tree.at(ident).token_start,
                    );
                }
            } else {
                nodes.record_early(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    .undefined_label,
                    walker.tree.at(ident).token_start,
                );
            }

            return;
        }

        if (frame.loop_depth == 0) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_break_or_continue,
                walker.tree.at(node).token_start,
            );
        }
    }

    fn find_label(walker: *const Walker, ident: u32) ?LabelEntry {
        assert(ident < walker.tree.count());
        assert(walker.tree.kind_at(ident) == .statement_identifier);

        var matches = walker.labels.find(walker.context, walker.tree, ident);
        const named = matches.next() orelse return null;
        const label = named.value.label;
        const outer = walker.top().label_outer;

        if (label == offset_none) return null;

        const is_outside = outer != offset_none and label <= outer;
        if (is_outside) return null;

        return walker.context.scratch.at(LabelEntry, label).*;
    }

    fn enter_lexical(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .lexical_declaration);

        const frame = walker.top();

        bindings.check_let_lexical_name(walker.context, walker.tree, walker.outcome, node);
        bindings.check_declaration_position(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            frame.strict,
        );

        if (!frame.ambient) {
            bindings.check_using_declaration(
                walker.context,
                walker.tree,
                walker.outcome,
                node,
                frame.allows_await_expression,
            );
        }

        bindings.check_missing_initializers(
            walker.context,
            walker.tree,
            walker.outcome,
            node,
            frame.ambient,
        );
    }

    fn check_private_ident(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .private_property_identifier);

        if (walker.tree.parent_of(node)) |parent| {
            if (is_class_member_key(walker.tree, .{ .node = node, .parent = parent })) return;

            if (walker.is_accessor_signature_key(parent)) {
                const text = walker.context.node_text(walker.tree, node);
                if (!tokens.ident_eql_ascii(&.{ .target = "#constructor", .text = text })) return;
            }

            const valid = switch (walker.tree.kind_at(parent)) {
                .member_expression => blk: {
                    const first = walker.tree.child_first_of(parent);
                    const last = nodes.child_last_of(walker.tree, parent);

                    break :blk last == node and
                        first != null and
                        walker.tree.kind_at(first.?) != .super;
                },
                .binary_expression => blk: {
                    const op = nodes.binary_operator_token(walker.context, walker.tree, parent);

                    break :blk walker.tree.child_first_of(parent) == node and
                        op != null and walker.context.raw[op.?] == .in_keyword;
                },
                else => false,
            };

            if (valid) {
                walker.check_private_declared(node);

                return;
            }
        }

        nodes.record_early(
            walker.context,
            walker.tree,
            walker.outcome,
            .invalid_private_name,
            walker.tree.at(node).token_start,
        );
    }

    fn is_accessor_signature_key(walker: *const Walker, parent: u32) bool {
        assert(parent < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        if (walker.tree.kind_at(parent) != .method_signature) return false;

        const information = nodes.class_member_information(walker.context, walker.tree, parent);
        return information.is_getter or information.is_setter;
    }

    fn check_private_declared(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .private_property_identifier);

        const context = walker.context;
        var matches = walker.privates.find(context, walker.tree, node);

        if (matches.next()) |open| {
            if (open.value.count > 0) return;
        }

        if (walker.class != offset_none) {
            const outermost = context.scratch.at(ClassFrame, walker.class).outermost;
            if (context.interrupted(walker.tree, outermost)) return;
        }

        nodes.record_early(
            walker.context,
            walker.tree,
            walker.outcome,
            .invalid_private_name,
            walker.tree.at(node).token_start,
        );
    }

    fn check_ident_node(walker: *Walker, node: u32, kind: Kind) void {
        assert(node < walker.tree.count());
        assert(kind == walker.tree.kind_at(node));

        if (is_exempt_ident_position(walker.context, walker.tree, node)) return;

        const frame = walker.top();
        const name_context = walker.ident_name_context(node, kind);
        const text = walker.context.node_text(walker.tree, node);

        if (tokens.is_always_reserved(text)) {
            if (names_a_type(walker.tree, node)) return;

            if (walker.check_type_qualifier(node)) return;
        }

        if (ident_word_forbidden(walker.context, frame, name_context, text)) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_identifier,
                walker.tree.at(node).token_start,
            );

            return;
        }

        if (kind == .statement_identifier) return;

        const check_arguments = frame.forbids_arguments and frame.type_depth == 0;

        if (check_arguments) {
            if (tokens.ident_eql_ascii(&.{ .target = "arguments", .text = text })) {
                nodes.record_early(
                    walker.context,
                    walker.tree,
                    walker.outcome,
                    .invalid_identifier,
                    walker.tree.at(node).token_start,
                );

                return;
            }
        }

        if (frame.strict) {
            const is_checked = frame.type_depth == 0 or walker.context.dialect.typed();

            if (is_checked) {
                if (tokens.is_eval_or_arguments(text)) {
                    if (is_binding_position(walker.context, walker.tree, node, frame.ambient)) {
                        nodes.record_early(
                            walker.context,
                            walker.tree,
                            walker.outcome,
                            .invalid_identifier,
                            walker.tree.at(node).token_start,
                        );
                    }
                }
            }
        }
    }

    fn check_type_qualifier(walker: *Walker, node: u32) bool {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        if (!qualifies_a_type(walker.context, walker.tree, node)) return false;

        nodes.record_semantic(
            walker.context,
            walker.tree,
            walker.outcome,
            .invalid_identifier,
            walker.tree.at(node).token_start,
        );

        return true;
    }

    fn ident_name_context(walker: *const Walker, node: u32, kind: Kind) IdentNameContext {
        assert(node < walker.tree.count());
        assert(walker.context.tokens.len == walker.context.raw.len);

        const frame = walker.top();

        if (walker.context.dialect.typed()) {
            if (is_enum_or_namespace_name(walker.tree, node)) {
                return .{
                    .forbids_await = frame.in_async_context,
                    .forbids_yield = frame.forbids_yield_ident,
                };
            }
        }

        const own: IdentNameContext = .{
            .forbids_await = frame.forbids_await_ident,
            .forbids_yield = frame.forbids_yield_ident,
        };

        if (kind != .identifier_node) return own;

        const parent = walker.tree.parent_of(node) orelse return own;
        if (parent != frame.node) return own;
        if (walker.tree.child_first_of(parent) != node) return own;

        const outer = walker.frame_at(frame.previous);

        return switch (walker.tree.kind_at(parent)) {
            .function_declaration, .generator_function_declaration => .{
                .forbids_await = outer.forbids_await_ident,
                .forbids_yield = outer.forbids_yield_ident,
            },
            .function_expression, .generator_function => if (walker.context.dialect.typed()) .{
                .forbids_await = frame.forbids_await_ident or outer.in_async_context,
                .forbids_yield = frame.forbids_yield_ident or outer.forbids_yield_ident,
            } else own,
            else => own,
        };
    }

    fn ident_word_forbidden(
        context: *const Context,
        frame: *const Frame,
        name_context: IdentNameContext,
        text: []const u8,
    ) bool {
        assert(text.len <= std.math.maxInt(u32));
        assert(context.tokens.len == context.raw.len);

        if (tokens.is_always_reserved(text)) return true;

        if (frame.strict) {
            if (!frame.ambient) {
                if (tokens.is_strict_reserved(text)) return true;
            }
        }

        if (frame.type_depth > 0) {
            if (context.dialect.typed()) return type_ident_word_forbidden(frame, text);
        }

        if (name_context.forbids_await) {
            if (tokens.ident_eql_ascii(&.{ .target = "await", .text = text })) return true;
        }

        if (name_context.forbids_yield) {
            if (tokens.ident_eql_ascii(&.{ .target = "yield", .text = text })) return true;
        }

        return false;
    }

    fn type_ident_word_forbidden(frame: *const Frame, text: []const u8) bool {
        assert(frame.type_depth > 0);
        assert(text.len <= std.math.maxInt(u32));

        if (!frame.in_module_top_level) return false;
        if (frame.ambient) return false;
        return tokens.ident_eql_ascii(&.{ .target = "await", .text = text });
    }

    fn check_strict_binding_name(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.top().strict);

        const text = walker.context.node_text(walker.tree, node);
        const ambient = walker.top().ambient;

        const bad = tokens.is_always_reserved(text) or
            (!ambient and tokens.is_strict_reserved(text)) or
            (walker.top().forbids_await_ident and tokens.ident_eql_ascii(&.{
                .target = "await",
                .text = text,
            })) or
            (!ambient and tokens.is_eval_or_arguments(text));

        if (bad) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_identifier,
                walker.tree.at(node).token_start,
            );
        }
    }

    fn check_number_node(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .number_node);

        const check_octal = walker.top().strict or walker.context.dialect.typed();
        if (!check_octal) return;

        const text = walker.context.node_text(walker.tree, node);

        if (tokens.is_legacy_octal_number(text)) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_literal,
                walker.tree.at(node).token_start,
            );
        }
    }

    fn check_string_node(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.tree.kind_at(node) == .string_node);

        const check_escape = walker.top().strict or walker.context.dialect.typed();
        if (!check_escape) return;

        if (walker.tree.parent_of(node)) |parent| {
            if (walker.tree.kind_at(parent) == .jsx_attribute) return;
        }

        const text = walker.context.node_text(walker.tree, node);

        if (tokens.string_has_legacy_escape(text)) {
            nodes.record_early(
                walker.context,
                walker.tree,
                walker.outcome,
                .invalid_literal,
                walker.tree.at(node).token_start,
            );
        }
    }
};

const node_frame_max: u32 = 2;

pub fn run(context: *const Context, tree: *Tree, outcome: *Structure) void {
    assert(context.tokens.len == context.raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    if (tree.count() == 0) return;

    const released = context.scratch.used;
    var walker: Walker = .init(context, tree, outcome);
    var steps = tree_module.walk(Tree, tree);

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        switch (step) {
            .enter => |node| walker.enter(node),
            .leave => |node| walker.leave(node),
        }
    }

    assert(walker.frame == offset_none);
    assert(walker.class == offset_none);
    assert(walker.label == offset_none);
    assert(context.scratch.used == released);
}

fn class_member_in_derived_class(
    context: *const Context,
    tree: *const Tree,
    member_node: u32,
) bool {
    assert(member_node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const body = tree.parent_of(member_node) orelse return false;
    if (tree.kind_at(body) != .class_body) return false;

    const class_node = tree.parent_of(body) orelse return false;

    return nodes.class_has_extends(context, tree, class_node);
}

fn method_is_constructor(context: *const Context, tree: *const Tree, method_node: u32) bool {
    assert(method_node < tree.count());
    assert(tree.kind_at(method_node) == .method_definition);

    const body = tree.parent_of(method_node) orelse return false;
    if (tree.kind_at(body) != .class_body) return false;
    if (nodes.class_member_information(context, tree, method_node).is_static) return false;
    return nodes.member_is_constructor(context, tree, method_node);
}

fn label_targets_iteration(tree: *const Tree, labeled_node: u32) bool {
    assert(labeled_node < tree.count());
    assert(tree.kind_at(labeled_node) == .labeled_statement);

    var current = labeled_node;

    for (0..tree.count()) |_| {
        const statement = nodes.child_second_of(tree, current) orelse return false;

        switch (tree.kind_at(statement)) {
            .labeled_statement => current = statement,
            .do_statement, .for_in_statement, .for_statement, .while_statement => return true,
            else => return false,
        }
    }

    return false;
}

fn is_class_member_key(tree: *const Tree, options: struct { node: u32, parent: u32 }) bool {
    assert(options.parent < tree.count());
    assert(options.node < tree.count());

    switch (tree.kind_at(options.parent)) {
        .abstract_method_signature,
        .field_definition,
        .method_definition,
        .method_signature,
        .public_field_definition,
        => {},
        else => return false,
    }

    const grand = tree.parent_of(options.parent) orelse return false;
    if (tree.kind_at(grand) != .class_body) return false;

    var child = tree.child_first_of(options.parent);

    for (0..tree.count()) |_| {
        const held = child orelse return false;

        switch (tree.kind_at(held)) {
            .accessibility_modifier, .decorator, .override_modifier => {},
            else => return held == options.node,
        }

        child = tree.sibling_next_of(held);
    }

    return false;
}

fn names_a_declaration(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .type_identifier);

    const parent = tree.parent_of(node) orelse return false;

    return switch (tree.kind_at(parent)) {
        .abstract_class_declaration, .class, .class_declaration, .infer_type => true,
        .interface_declaration, .type_parameter => tree.child_first_of(parent) == node,
        .type_alias_declaration => tree.child_first_of(parent) == node,
        else => false,
    };
}

fn names_a_type(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.count() <= std.math.maxInt(u32));

    if (tree.kind_at(node) == .type_identifier) return !names_a_declaration(tree, node);

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        switch (tree.kind_at(parent)) {
            .type_query => return true,
            .instantiation_expression, .member_expression => {},
            .nested_identifier, .nested_type_identifier => {},
            else => return false,
        }

        if (tree.child_first_of(parent) != child) return false;

        child = parent;
    }

    return false;
}

fn qualifies_a_type(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (!context.dialect.typed()) return false;
    if (std.mem.eql(u8, context.node_text(tree, node), "function")) return false;

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;
        if (tree.child_first_of(parent) != child) return false;

        switch (tree.kind_at(parent)) {
            .nested_identifier => child = parent,
            .nested_type_identifier => return true,
            else => return false,
        }
    }

    return false;
}

fn is_exempt_ident_position(context: *const Context, tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const parent = tree.parent_of(node) orelse return false;

    switch (tree.kind_at(parent)) {
        .jsx_closing_element,
        .jsx_namespace_name,
        .jsx_opening_element,
        .jsx_self_closing_element,
        .namespace_export,
        => return true,
        .import_specifier => return tree.sibling_next_of(node) != null,
        .member_expression => return is_jsx_member_root(tree, node),
        .export_specifier => {
            if (tree.child_first_of(parent) != node) return true;

            const clause = tree.parent_of(parent) orelse return false;
            const statement = tree.parent_of(clause) orelse return false;
            if (context.interrupted(tree, statement)) return true;

            return nodes.child_first_of_kind(tree, statement, .string_node) != null;
        },
        .optional_parameter, .required_parameter => {
            const grand = tree.parent_of(parent) orelse return false;
            return tree.kind_at(grand) == .tuple_type;
        },
        .rest_pattern => {
            const grand = tree.parent_of(parent) orelse return false;

            switch (tree.kind_at(grand)) {
                .optional_parameter, .required_parameter => {},
                else => return false,
            }

            const great = tree.parent_of(grand) orelse return false;
            return tree.kind_at(great) == .tuple_type;
        },
        else => return false,
    }
}

fn is_jsx_member_root(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var child = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        assert(parent < child);

        if (tree.child_first_of(parent) != child) return false;

        switch (tree.kind_at(parent)) {
            .jsx_closing_element, .jsx_opening_element, .jsx_self_closing_element => return true,
            .member_expression => child = parent,
            else => return false,
        }
    }

    return false;
}

fn is_enum_or_namespace_name(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    var child = node;
    var parent = tree.parent_of(node) orelse return false;

    assert(parent < child);

    for (0..tree.count()) |_| {
        switch (tree.kind_at(parent)) {
            .enum_declaration, .internal_module => return tree.child_first_of(parent) == child,
            .member_expression, .nested_identifier => {
                child = parent;
                parent = tree.parent_of(parent) orelse return false;
            },
            else => return false,
        }
    }

    return false;
}

fn is_binding_position(
    context: *const Context,
    tree: *const Tree,
    start: u32,
    ambient_only_variable: bool,
) bool {
    assert(start < tree.count());
    assert(context.tokens.len == context.raw.len);

    var child = start;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return false;

        switch (tree.kind_at(parent)) {
            .array_pattern, .object_pattern, .rest_pattern => {
                child = parent;
            },
            .assignment_pattern, .object_assignment_pattern => {
                if (tree.child_first_of(parent) != child) return false;

                child = parent;
            },
            .pair_pattern => {
                if (nodes.child_second_of(tree, parent) != child) return false;

                child = parent;
            },
            .catch_clause,
            .class,
            .class_declaration,
            .abstract_class_declaration,
            .formal_parameters,
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            .import_clause,
            .index_signature,
            .namespace_import,
            => return !ambient_only_variable,
            .arrow_function => return !ambient_only_variable and tree.child_first_of(
                parent,
            ) == child,
            .optional_parameter, .required_parameter => {
                return !ambient_only_variable and
                    nodes.parameter_pattern_node(tree, parent) == child;
            },
            .variable_declarator => return tree.child_first_of(parent) == child,
            .for_in_statement => {
                if (ambient_only_variable) return false;
                if (tree.child_first_of(parent) != child) return false;
                return nodes.for_in_declaration_kind(context, tree, parent) != null;
            },
            else => return false,
        }
    }

    return false;
}
