const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Front = @import("front.zig").Front;
const Fronts = @import("fronts.zig").Fronts;
const Span = @import("../stdx.zig").bounded.Span;
const Token = @import("token.zig");
const category_module = @import("category.zig");
const frame_depth_max = @import("tree.zig").frame_depth_max;
const go = @import("go.zig").ast;
const javascript = @import("javascript.zig").ast;
const odin = @import("odin.zig").ast;
const python = @import("python.zig").ast;
const rust = @import("rust.zig").ast;
const zig = @import("zig.zig").ast;
const Categories = std.EnumSet(category_module.Category);
const Tag = enum { go, javascript, odin, python, rust, zig };

pub const View = union(Tag) {
    go: go.View,
    javascript: javascript.View,
    odin: odin.View,
    python: python.View,
    rust: rust.View,
    zig: zig.View,

    pub const Category = category_module.Category;
    pub const boundary_categories = boundary_categories_shared();

    pub const Literal = enum {
        boolean,
        bytes,
        character,
        nil,
        number,
        other,
        regex,
        template,
        text,
    };

    pub const Call = struct {
        view: View,

        pub fn arguments(call: Call) Children {
            assert(call.view.category() == .call);

            const inner: ChildrenInner = switch (call.view) {
                .go => |held| .{ .go = skip_first(held.children(), 1) },
                .javascript => |held| .{
                    .javascript = if (held.as_call()) |found|
                        found.arguments()
                    else
                        empty_of(held),
                },
                .odin => |held| .{ .odin = skip_first(odin_call(held).children(), 1) },
                .python => |held| .{ .python = skip_first(held.children(), 1) },
                .rust => |held| .{ .rust = rust_arguments(held) },
                .zig => |held| .{
                    .zig = skip_first(held.children(), @intFromBool(held.kind() == .call)),
                },
            };

            assert(std.meta.activeTag(inner) == std.meta.activeTag(call.view));

            return .of(.any, inner);
        }

        pub fn callee(call: Call) ?View {
            assert(call.view.category() == .call);

            const held: ?View = switch (call.view) {
                .go => |inner| wrap_optional(.go, (inner.as_call() orelse return null).callee()),
                .javascript => |inner| wrap_optional(
                    .javascript,
                    (inner.as_call() orelse return null).callee(),
                ),
                .odin => |inner| wrap_optional(.odin, odin_call(inner).child_first()),
                .python => |inner| wrap_optional(
                    .python,
                    (inner.as_call() orelse return null).callee(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_callee(inner)),
                .zig => |inner| wrap_optional(.zig, (inner.as_call() orelse return null).callee()),
            };

            if (held) |found| assert(found.index() > call.view.index());

            return held;
        }

        pub fn name_span(call: Call, source: []const u8) ?Span {
            assert(call.view.category() == .call);
            assert(source.len <= std.math.maxInt(u32));

            const position = call.name_token() orelse return null;
            const token = call.view.token_at(position);

            assert(token.end() <= source.len);

            if (token.kind != .string) return token.span();
            if (token.length <= 2) return token.span();

            const templated = switch (call.view) {
                .javascript => |held| held.raw[position] == .template_chars,
                else => false,
            };

            if (templated) return token.span();

            const first = source[token.offset];
            const last = source[token.end() - 1];
            const quoted = (first == '"' or first == '\'') and first == last;
            if (!quoted) return token.span();

            return .{ .offset = token.offset + 1, .length = token.length - 2 };
        }

        pub fn name_text(call: Call, source: []const u8) ?[]const u8 {
            assert(call.view.category() == .call);
            assert(source.len <= std.math.maxInt(u32));

            const held = call.name_span(source) orelse return null;
            return held.text(source);
        }

        pub fn name_token(call: Call) ?u32 {
            assert(call.view.category() == .call);

            const position: ?u32 = switch (call.view) {
                .go => |held| (held.as_call() orelse return null).name_token(),
                .javascript => |held| script_call_name(held),
                .odin => |held| (odin_call(held).as_call() orelse return null).name_token(),
                .python => |held| python_call_name(held),
                .rust => |held| rust_call_name(held),
                .zig => |held| (held.as_call() orelse return null).name_token(),
            };

            if (position) |found| assert(found < call.view.token_end());

            return position;
        }

        pub fn receiver(call: Call) ?View {
            assert(call.view.category() == .call);

            const held: ?View = switch (call.view) {
                .go => |inner| wrap_optional(.go, go_receiver(inner)),
                .javascript => |inner| wrap_optional(.javascript, script_receiver(inner)),
                .odin => |inner| wrap_optional(.odin, odin_receiver(inner)),
                .python => |inner| wrap_optional(.python, python_receiver(inner)),
                .rust => |inner| wrap_optional(.rust, rust_receiver(inner)),
                .zig => |inner| wrap_optional(.zig, zig_receiver(inner)),
            };

            if (held) |found| assert(std.meta.activeTag(found) == std.meta.activeTag(call.view));

            return held;
        }
    };

    pub const Constant = struct {
        view: View,

        pub fn literal_class(constant: Constant, source: []const u8) Literal {
            assert(source.len <= std.math.maxInt(u32));
            assert(constant.view.index() < constant.view.node_count());

            const class: Literal = switch (constant.view) {
                .go => |held| switch (go.literal_class(held.text(source))) {
                    .number => .number,
                    .rune => .character,
                    .text => .text,
                },
                .javascript => |held| script_literal(held),
                .odin => |held| switch (odin.literal_class(held.text(source))) {
                    .character => .character,
                    .number => .number,
                    .raw, .text => .text,
                },
                .python => |held| python_literal(held),
                .rust => |held| rust_literal(held),
                .zig => |held| switch (zig.literal_class(held.text(source))) {
                    .character => .character,
                    .multiline, .text => .text,
                    .number => .number,
                },
            };

            if (constant.view == .go) assert(class != .other);

            return class;
        }
    };

    pub const Container = struct {
        view: View,

        pub fn bases(container: Container) Bases {
            assert(container.view.index() < container.view.node_count());

            const inner: BasesInner = switch (container.view) {
                .go, .odin, .rust, .zig => .empty,
                .javascript => |held| .{ .javascript = script_bases(held) },
                .python => |held| .{
                    .python = (held.as_class() orelse return .{
                        .inner = .empty,
                        .remaining = 0,
                    }).bases(),
                },
            };

            const remaining = container.view.node_count() - container.view.index();

            assert(remaining > 0);
            assert(remaining <= child_count_max);

            return .{ .inner = inner, .remaining = remaining };
        }

        pub fn body(container: Container) View {
            assert(container.view.index() < container.view.node_count());

            const held: ?View = switch (container.view) {
                .go => |inner| wrap_optional(.go, go_container_body(inner)),
                .javascript => |inner| wrap_optional(.javascript, script_body(inner)),
                .odin, .zig => null,
                .python => |inner| wrap_optional(
                    .python,
                    (inner.as_class() orelse return container.view).body(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_fields_of(inner)),
            };

            const found = held orelse return container.view;

            assert(found.index() > container.view.index());
            assert(std.meta.activeTag(found) == std.meta.activeTag(container.view));

            return found;
        }

        pub fn fields(container: Container) Children {
            assert(container.view.index() < container.view.node_count());

            const inner: ChildrenInner = switch (container.view) {
                .go => |held| .{
                    .go = if (go_container_body(held)) |found| found.children() else empty_of(held),
                },
                .javascript => |held| .{ .javascript = script_body_children(held) },
                .odin => |held| .{ .odin = held.children_of(.field) },
                .python => |held| .{ .python = empty_of(held) },
                .rust => |held| .{ .rust = rust_fields(held) },
                .zig => |held| .{ .zig = held.children_of(.container_field) },
            };

            const enum_body = container.view == .javascript and
                container.view.javascript.kind() == .enum_declaration;

            const filter: ChildrenFilter = if (enum_body) .any else .{ .category = .declaration };

            assert(std.meta.activeTag(inner) == std.meta.activeTag(container.view));

            return .of(filter, inner);
        }

        pub fn members(container: Container) Children {
            assert(container.view.index() < container.view.node_count());

            const inner: ChildrenInner = switch (container.view) {
                .go => |held| .{ .go = empty_of(held) },
                .javascript => |held| .{ .javascript = script_body_children(held) },
                .odin => |held| .{ .odin = empty_of(held) },
                .python => |held| .{ .python = python_class_children(held) },
                .rust => |held| .{ .rust = held.children() },
                .zig => |held| .{ .zig = held.children() },
            };

            const filter: ChildrenFilter = if (container.view == .zig)
                .zig_functions
            else
                .{ .category = .function };

            assert(std.meta.activeTag(inner) == std.meta.activeTag(container.view));

            return .of(filter, inner);
        }

        pub fn name_token(container: Container) ?u32 {
            assert(container.view.index() < container.view.node_count());

            const position: ?u32 = switch (container.view) {
                .go => |held| position_first((held.child_first_of(.ident) orelse return null)),
                .javascript => |held| script_container_name(held),
                .odin => |held| (held.as_container() orelse return null).name_token(),
                .python => |held| (held.as_class() orelse return null).name_token(),
                .rust => |held| (held.as_definition() orelse return null).name_token(),
                .zig => |held| zig_container_name(held),
            };

            if (position) |found| assert(found < container.view.token_limit());

            return position;
        }
    };

    pub const Declaration = struct {
        view: View,

        pub fn is_constant(declaration: Declaration) bool {
            assert(declaration.view.index() < declaration.view.node_count());

            const held = switch (declaration.view) {
                .go => |inner| go_is_constant(inner),
                .javascript => |inner| script_is_constant(inner),
                .odin => |inner| if (inner.as_declaration()) |found| found.is_constant() else false,
                .python => false,
                .rust => |inner| inner.kind() == .item_const,
                .zig => |inner| if (inner.as_declaration()) |found| !found.is_mutable() else false,
            };

            if (declaration.view == .python) assert(!held);

            return held;
        }

        pub fn is_mutable(declaration: Declaration) bool {
            assert(declaration.view.index() < declaration.view.node_count());

            const held = switch (declaration.view) {
                .rust => |inner| rust_is_mutable(inner),
                else => !declaration.is_constant(),
            };

            if (declaration.view == .python) assert(held);

            return held;
        }

        pub fn is_public(declaration: Declaration) bool {
            assert(declaration.view.index() < declaration.view.node_count());

            const held = switch (declaration.view) {
                .rust => |inner| rust_is_public(inner),
                .zig => |inner| if (inner.as_declaration()) |found| found.is_public() else false,
                .go, .javascript, .odin, .python => false,
            };

            if (held) assert(declaration.view == .rust or declaration.view == .zig);

            return held;
        }

        pub fn name_token(declaration: Declaration) ?u32 {
            assert(declaration.view.index() < declaration.view.node_count());

            const position: ?u32 = switch (declaration.view) {
                .go => |held| position_first((held.child_first_of(.ident) orelse return null)),
                .javascript => |held| script_declared_name(held),
                .odin => |held| odin_declared_name(held),
                .python => |held| python_declared_name(held),
                .rust => |held| rust_declared_name(held),
                .zig => |held| (held.as_declaration() orelse return null).name_token(),
            };

            if (position) |found| assert(found < declaration.view.token_limit());

            return position;
        }

        pub fn names(declaration: Declaration) Names {
            assert(declaration.view.index() < declaration.view.node_count());

            const found: Names = switch (declaration.view) {
                .go, .odin => .{ .children = declaration.view.children_of(.name) },
                .javascript => |held| script_names(held),
                .python => |held| python_names(held),
                .rust => |held| rust_names(rust_declared(held)),
                .zig => |held| .{
                    .positions = .of(.{ .zig = held.positions_of(.identifier) }, false),
                },
            };

            if (declaration.view == .zig) assert(found == .positions);

            return found;
        }

        pub fn type_of(declaration: Declaration) ?View {
            assert(declaration.view.index() < declaration.view.node_count());

            const held: ?View = switch (declaration.view) {
                .go => |inner| wrap_optional(.go, go_declared_type(inner)),
                .javascript => |inner| wrap_optional(
                    .javascript,
                    inner.child_first_of(.type_annotation),
                ),
                .odin => |inner| wrap_optional(
                    .odin,
                    (inner.as_declaration() orelse return null).type_of(),
                ),
                .python => |inner| wrap_optional(
                    .python,
                    (inner.as_assign() orelse return null).annotation(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_declared_type(inner)),
                .zig => |inner| wrap_optional(
                    .zig,
                    (inner.as_declaration() orelse return null).type_of(),
                ),
            };

            if (held) |found| assert(found.index() > declaration.view.index());

            return held;
        }

        pub fn value(declaration: Declaration) ?View {
            assert(declaration.view.index() < declaration.view.node_count());

            const held: ?View = switch (declaration.view) {
                .go => |inner| wrap_optional(.go, go_declared_value(inner)),
                .javascript => |inner| wrap_optional(.javascript, script_declared_value(inner)),
                .odin => |inner| wrap_optional(.odin, odin_declared_value(inner)),
                .python => |inner| wrap_optional(
                    .python,
                    (inner.as_assign() orelse return null).value(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_declared_value(inner)),
                .zig => |inner| wrap_optional(
                    .zig,
                    (inner.as_declaration() orelse return null).value(),
                ),
            };

            if (held) |found| assert(found.index() > declaration.view.index());

            return held;
        }
    };

    pub const Field = struct {
        view: View,

        pub fn name_token(field: Field) ?u32 {
            assert(field.view.index() < field.view.node_count());

            const position: ?u32 = switch (field.view) {
                .go => |held| go_field_name(held),
                .javascript => |held| script_field_name(held),
                .odin => |held| odin_field_name(held),
                .python => null,
                .rust => |held| (held.as_field() orelse return null).name_token(),
                .zig => |held| (held.as_field() orelse return null).name_token(),
            };

            if (field.view == .python) assert(position == null);
            if (position) |found| assert(found < field.view.token_limit());

            return position;
        }

        pub fn type_of(field: Field) ?View {
            assert(field.view.index() < field.view.node_count());

            const held: ?View = switch (field.view) {
                .go => |inner| wrap_optional(.go, (inner.as_field() orelse return null).type_of()),
                .javascript => |inner| wrap_optional(
                    .javascript,
                    inner.child_first_of(.type_annotation),
                ),
                .odin => |inner| wrap_optional(
                    .odin,
                    (inner.as_field() orelse return null).type_of(),
                ),
                .python => null,
                .rust => |inner| wrap_optional(
                    .rust,
                    (inner.as_field() orelse return null).type_of(),
                ),
                .zig => |inner| wrap_optional(
                    .zig,
                    (inner.as_field() orelse return null).type_of(),
                ),
            };

            if (held) |found| assert(found.index() > field.view.index());

            return held;
        }

        pub fn value(field: Field) ?View {
            assert(field.view.index() < field.view.node_count());

            const held: ?View = switch (field.view) {
                .javascript => |inner| wrap_optional(.javascript, script_field_value(inner)),
                .zig => |inner| wrap_optional(.zig, (inner.as_field() orelse return null).value()),
                .go, .odin, .python, .rust => null,
            };

            if (held) |found| assert(found.index() > field.view.index());
            if (field.view == .go) assert(held == null);

            return held;
        }
    };

    pub const Function = struct {
        view: View,

        fn parameters_holder(function: Function) ?View {
            assert(function.view.index() < function.view.node_count());

            const holder: ?View = switch (function.view) {
                .python => |held| if (held.kind() == .lambda)
                    function.view
                else
                    wrap_optional(.python, held.child_first_of(.arguments)),
                .go => go_parameters_holder(function),
                .odin => |held| wrap_optional(
                    .odin,
                    (held.as_function() orelse return null).parameters(),
                ),
                .javascript, .rust => parenthesised_parameters(function.view),
                .zig => |held| wrap_optional(
                    .zig,
                    (held.as_function() orelse return null).prototype(),
                ),
            };

            if (holder) |found| assert(found.index() >= function.view.index());

            return holder;
        }

        pub fn body(function: Function) ?View {
            assert(function.view.index() < function.view.node_count());

            const typed: ?View = switch (function.view) {
                .go => |held| wrap_optional(
                    .go,
                    if (held.as_function()) |found| found.body() else null,
                ),
                .javascript => |held| wrap_optional(
                    .javascript,
                    if (held.as_function()) |found| found.body() else null,
                ),
                .odin => |held| wrap_optional(
                    .odin,
                    if (held.as_function()) |found| found.body() else null,
                ),
                .python => |held| wrap_optional(.python, python_function_body(held)),
                .rust => |held| wrap_optional(
                    .rust,
                    if (held.as_function()) |found| found.body() else null,
                ),
                .zig => |held| wrap_optional(
                    .zig,
                    if (held.as_function()) |found| found.body() else null,
                ),
            };

            if (typed) |found| return found;

            if (function.view == .zig) {
                if (function.view.zig.kind() == .fn_proto) return null;
            }

            const blocks = function.view.children_of(.block);
            const held = blocks.last() orelse return null;

            assert(held.category() == .block);
            assert(held.index() > function.view.index());

            return held;
        }

        pub fn is_anonymous(function: Function) bool {
            if (function.view.category() == .lambda) return true;

            assert(function.view.as_function() != null);
            assert(function.view.index() < function.view.node_count());

            return function.name_token() == null;
        }

        pub fn is_async(function: Function) bool {
            assert(function.view.index() < function.view.node_count());

            const held = switch (function.view) {
                .javascript => |inner| inner.holds(.async_keyword),
                .python => |inner| if (inner.as_function()) |found| found.is_async() else false,
                .rust => |inner| if (inner.as_function()) |found| found.is_async() else false,
                .go, .odin, .zig => false,
            };

            if (function.view == .go) assert(!held);

            return held;
        }

        pub fn is_public(function: Function) bool {
            assert(function.view.index() < function.view.node_count());

            const held = switch (function.view) {
                .rust => |inner| rust_is_public(inner),
                .zig => |inner| if (inner.as_function()) |found| found.is_public() else false,
                .go, .javascript, .odin, .python => false,
            };

            if (held) assert(function.view == .rust or function.view == .zig);

            return held;
        }

        pub fn name_token(function: Function) ?u32 {
            assert(function.view.index() < function.view.node_count());

            if (function.view.category() == .lambda) return null;

            switch (function.view) {
                .odin => |held| {
                    if (odin_function_name(held)) |position| {
                        assert(position < function.view.token_limit());

                        return position;
                    }
                },
                .zig => |held| {
                    if (held.as_function()) |found| {
                        const position = found.name_token() orelse return null;

                        assert(position < function.view.token_limit());

                        return position;
                    }
                },
                inline else => |held| {
                    if (held.as_function()) |found| {
                        if (found.name_token()) |position| {
                            assert(position < function.view.token_limit());

                            return position;
                        }
                    }
                },
            }

            const name = function.view.child_first_of(.name) orelse return null;

            assert(name.index() > function.view.index());

            return position_first_of(name);
        }

        pub fn parameter_nodes(function: Function) Children {
            assert(function.view.index() < function.view.node_count());

            const holder = parenthesised_parameters(function.view);

            const found = if (holder) |held|
                held.children_of(.parameter)
            else
                function.view.children_of(.parameter);

            assert(found.filter == .category);
            assert(found.filter.category == .parameter);
            assert(found.remaining <= function.view.node_count());

            return found;
        }

        pub fn parameters(function: Function) Parameters {
            assert(function.view.index() < function.view.node_count());

            const inner: ParametersInner = switch (function.view) {
                .go => |held| go_parameters(held),
                .javascript => |held| script_parameters(held),
                .odin => |held| odin_parameters(held),
                .python => |held| python_parameters(held),
                .rust => |held| rust_parameters(held),
                .zig => |held| zig_parameters(held),
            };

            if (inner != .empty) assert(std.mem.eql(u8, @tagName(inner), @tagName(function.view)));

            return .{ .inner = inner, .remaining = parameter_count_max };
        }

        fn parameters_hold(function: Function, descent: *const Descent) bool {
            assert(function.view.index() < descent.child.index());
            assert(descent.child.index() <= descent.grandchild.index());

            const child = descent.child;
            const grandchild = descent.grandchild;

            switch (function.view) {
                .javascript => |held| {
                    if (script_bare_parameter(held)) |bare| return bare.node == child.index();
                },
                .python => |held| if (held.kind() == .lambda) return !is_last_child(child),
                .rust => |held| if (held.kind() == .expr_closure) {
                    const bar = held.token_first(.@"or") orelse return false;
                    return child.token_start() > bar and rust_closure_holds(child);
                },
                .zig => |held| if (held.kind() == .fn_proto) return zig_prototype_holds(child),
                .go, .odin => {},
            }

            const holder = function.parameters_holder() orelse return false;
            const nested = child.index() == holder.index() and child.index() != grandchild.index();

            return switch (function.view) {
                .go => grandchild.index() == holder.index(),
                .javascript, .odin, .python => child.index() == holder.index(),
                .rust => nested and rust_signature_holds(grandchild),
                .zig => nested and zig_prototype_holds(grandchild),
            };
        }

        pub fn parameters_span(function: Function) ?Span {
            assert(function.view.index() < function.view.node_count());

            if (function.view == .python) {
                if (function.view.python.kind() == .lambda) {
                    return python_lambda_parameters(function.view.python);
                }
            }

            if (function.view == .javascript) {
                if (script_bare_parameter(function.view.javascript)) |parameter| {
                    assert(parameter.node > function.view.javascript.node);

                    return parameter.span();
                }
            }

            if (function.view == .rust) {
                if (function.view.rust.kind() == .expr_closure) {
                    return rust_closure_parameters(function.view.rust);
                }
            }

            const holder = function.parameters_holder() orelse return null;
            var found = holder.positions();
            var open: ?u32 = null;
            var close: ?u32 = null;
            var depth: u32 = 0;

            for (0..child_count_max) |_| {
                const position = found.next() orelse break;
                const token = holder.token_at(position);

                if (token.is_punctuation(.paren_open)) {
                    if (open == null) open = position;

                    depth += 1;
                }

                if (open == null) continue;
                if (!token.is_punctuation(.paren_close)) continue;

                depth -= 1;

                if (depth == 0) {
                    close = position;

                    break;
                }
            }

            const first = holder.token_at(open orelse return null);
            const last = holder.token_at(close orelse return null);

            assert(holder.index() >= function.view.index());
            assert(depth == 0);
            assert(last.end() >= first.offset);

            return .{ .length = last.end() - first.offset, .offset = first.offset };
        }

        pub fn receiver(function: Function) ?View {
            assert(function.view.index() < function.view.node_count());

            const held: ?View = switch (function.view) {
                .go => |inner| wrap_optional(
                    .go,
                    (inner.as_function() orelse return null).receiver(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_receiver_of(inner)),
                .javascript, .odin, .python, .zig => null,
            };

            if (held) |found| assert(found.index() > function.view.index());
            if (function.view == .zig) assert(held == null);

            return held;
        }

        pub fn returns(function: Function) ?View {
            assert(function.view.index() < function.view.node_count());

            const held: ?View = switch (function.view) {
                .go => |inner| wrap_optional(.go, go_returns(inner)),
                .javascript => |inner| wrap_optional(.javascript, script_returns(inner)),
                .odin => |inner| wrap_optional(
                    .odin,
                    (inner.as_function() orelse return null).returns(),
                ),
                .python => |inner| wrap_optional(
                    .python,
                    (inner.as_function() orelse return null).returns_annotation(),
                ),
                .rust => |inner| wrap_optional(.rust, rust_returns(inner)),
                .zig => |inner| wrap_optional(
                    .zig,
                    (inner.as_function() orelse return null).returns(),
                ),
            };

            if (held) |found| assert(found.index() > function.view.index());

            return held;
        }

        pub fn returns_span(function: Function) ?Span {
            assert(function.view.index() < function.view.node_count());

            const node = function.returns() orelse return null;
            const extent = node.span();

            assert(node.index() > function.view.index());

            const held = switch (function.view) {
                .zig => |inner| inner,
                else => return extent,
            };

            const declared = held.as_function() orelse return null;
            const prototype = declared.prototype() orelse return null;
            const close = prototype.positions_of(.paren_close).last() orelse return null;

            assert(close < node.token_start());

            return zig_returns_span(
                prototype,
                .{ .end = node.token_start(), .start = close },
                extent,
            );
        }
    };

    pub const Import = struct {
        view: View,

        pub const CapacityError = error{Truncated};

        pub fn is_wildcard(import: Import) bool {
            assert(import.view.index() < import.view.node_count());

            const held = switch (import.view) {
                .go => |inner| inner.token_first(.dot) != null,
                .javascript => |inner| inner.token_first(.star) != null,
                .python => |inner| if (inner.as_import()) |found| found.is_wildcard() else false,
                .rust => |inner| inner.token_first(.star) != null or rust_use_glob(inner),
                .odin, .zig => false,
            };

            if (import.view == .odin) assert(!held);

            return held;
        }

        pub fn segments(import: Import, out: *ArrayType(Span)) CapacityError!void {
            out.clear();

            assert(out.capacity() > 0);
            assert(import.view.index() < import.view.node_count());

            switch (import.view) {
                .go => |held| {
                    const specification = held.as_specification() orelse return;
                    const path = specification.path() orelse return;

                    try segment_push(out, path.span());
                },
                .javascript => |held| {
                    const statement = held.as_import() orelse return;
                    const source = statement.source() orelse return;

                    try segment_push(out, source.span());
                },
                .odin => |held| {
                    const path = held.child_first_of(.string) orelse return;

                    try segment_push(out, path.span());
                },
                .python => |held| try python_import_segments(held, out),
                .rust => |held| try rust_use_segments(held, out),
                .zig => {},
            }
        }
    };

    pub const Operation = struct {
        view: View,

        pub fn operands(operation: Operation) Children {
            assert(operation.view.as_operation() != null);

            const found = operation.view.children();

            assert(found.filter == .any);

            return found;
        }

        pub fn operator_tokens(operation: Operation) Positions {
            assert(operation.view.as_operation() != null);

            const inner: PositionsInner = switch (operation.view) {
                .python => |held| .{ .python = held.as_operation().?.operator_tokens() },
                .zig => |held| .{ .zig = held.as_operation().?.operator_tokens() },
                inline else => |held, tag| @unionInit(
                    PositionsInner,
                    @tagName(tag),
                    held.positions(),
                ),
            };

            const found = Positions.of(inner, true);

            assert(found.remaining <= operation.view.token_end());
            assert(found.skip_trivia);

            return found;
        }
    };

    pub const Parameter = struct {
        default: ?View,
        group: u32,
        name: ?u32,
        node: View,
        span: Span,
        type_of: ?View,
        type_span: ?Span,
        variadic: bool,
    };

    pub const Statement = struct {
        view: View,

        pub fn body(statement: Statement) ?View {
            assert(statement.view.index() < statement.view.node_count());

            switch (statement.view) {
                inline else => |held, tag| {
                    const found = held.as_statement() orelse return null;
                    const inner = found.body() orelse return null;

                    assert(inner.node >= held.node);
                    assert(inner.tree == held.tree);

                    return wrap(tag, inner);
                },
            }
        }

        pub fn clauses(statement: Statement) Clauses {
            assert(statement.view.index() < statement.view.node_count());

            const found: Clauses = switch (statement.view) {
                .python => |held| python_clauses(held),
                .zig => |held| zig_clauses(held),
                .go, .javascript, .odin, .rust => generic_clauses(statement),
            };

            assert(found.remaining <= statement.view.node_count());

            return found;
        }

        pub fn header(statement: Statement) ?View {
            assert(statement.view.index() < statement.view.node_count());

            switch (statement.view) {
                inline else => |held, tag| {
                    const found = held.as_statement() orelse return null;
                    const inner = found.header() orelse return null;

                    assert(inner.node > held.node);
                    assert(inner.tree == held.tree);

                    return wrap(tag, inner);
                },
            }
        }
    };

    pub const Ancestors = struct {
        current: View,
        remaining: u32,

        pub fn count(iterator: *const Ancestors) u32 {
            var rest = iterator.*;
            var total: u32 = 0;

            for (0..iterator.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= iterator.remaining);

            const rest_next = rest.next();

            assert(rest_next == null);

            return total;
        }

        pub fn next(iterator: *Ancestors) ?View {
            assert(iterator.remaining <= iterator.current.index());

            if (iterator.remaining == 0) return null;

            const above = iterator.current.parent() orelse return null;

            assert(above.index() < iterator.current.index());

            iterator.current = above;
            iterator.remaining = @min(iterator.remaining - 1, above.index());

            return above;
        }
    };

    pub const Bases = struct {
        inner: BasesInner,
        remaining: u32,

        pub fn count(iterator: *const Bases) u32 {
            var rest = iterator.*;
            var total: u32 = 0;

            for (0..iterator.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= iterator.remaining);

            const rest_next = rest.next();

            assert(rest_next == null);

            return total;
        }

        pub fn next(iterator: *Bases) ?View {
            assert(iterator.remaining <= child_count_max);

            if (iterator.remaining == 0) return null;

            const found: ?View = switch (iterator.inner) {
                .empty => null,
                .javascript => |*inner| wrap_optional(.javascript, script_base_next(inner)),
                .python => |*inner| wrap_optional(.python, inner.next()),
            };

            const held = found orelse {
                iterator.remaining = 0;

                return null;
            };

            iterator.remaining -= 1;

            return held;
        }
    };

    pub const Children = struct {
        filter: ChildrenFilter,
        inner: ChildrenInner,
        remaining: u32,

        fn of(filter: ChildrenFilter, inner: ChildrenInner) Children {
            assert(switch (inner) {
                inline else => |*held| held.current == null or held.current.? <= held.tree.count(),
            });

            switch (filter) {
                .any => {},
                .category => |held| assert(held != .other),
                .zig_functions => assert(inner == .zig),
            }

            const remaining: u32 = switch (inner) {
                inline else => |*held| if (held.current) |first| held.tree.count() - first else 0,
            };

            const found: Children = .{ .filter = filter, .inner = inner, .remaining = remaining };

            assert(found.remaining <= found.node_count());

            return found;
        }

        fn covers_every_child(iterator: *const Children) bool {
            assert(iterator.remaining <= iterator.node_count());

            if (iterator.filter != .any) return false;

            return switch (iterator.inner) {
                inline else => |*inner| covered: {
                    const current = inner.current orelse break :covered true;

                    break :covered iterator.remaining >= inner.tree.count() - current;
                },
            };
        }

        fn inner_last(iterator: *const Children) ?View {
            assert(iterator.covers_every_child());

            switch (iterator.inner) {
                inline else => |*inner, tag| {
                    const held = inner.last() orelse return null;

                    assert(held.node < held.tree.count());

                    return wrap(tag, held);
                },
            }
        }

        fn inner_next(iterator: *Children) ?View {
            switch (iterator.inner) {
                inline else => |*inner, tag| {
                    const held = inner.next() orelse return null;

                    assert(held.node < held.tree.count());
                    assert(held.tokens.len == held.raw.len);

                    return wrap(tag, held);
                },
            }
        }

        fn node_count(iterator: *const Children) u32 {
            const result = switch (iterator.inner) {
                inline else => |*inner| inner.tree.count(),
            };

            assert(result <= child_count_max);

            return result;
        }

        pub fn count(iterator: *const Children) u32 {
            var rest = iterator.*;
            var total: u32 = 0;

            for (0..iterator.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= iterator.remaining);

            const rest_next = rest.next();

            assert(rest_next == null);

            return total;
        }

        pub fn last(iterator: *const Children) ?View {
            if (iterator.covers_every_child()) return iterator.inner_last();

            var rest = iterator.*;
            var found: ?View = null;

            for (0..iterator.remaining) |_| {
                found = rest.next() orelse break;
            }

            const rest_next = rest.next();

            assert(rest_next == null);
            if (found) |held| assert(held.index() < held.node_count());

            return found;
        }

        pub fn next(iterator: *Children) ?View {
            assert(iterator.remaining <= iterator.node_count());

            for (0..iterator.remaining) |_| {
                iterator.remaining -= 1;

                const held = iterator.inner_next() orelse {
                    iterator.remaining = 0;

                    return null;
                };

                switch (iterator.filter) {
                    .any => return held,
                    .category => |wanted| if (held.category() == wanted) return held,
                    .zig_functions => if (held.zig.as_function() != null) return held,
                }
            }

            assert(iterator.remaining == 0);

            return null;
        }
    };

    pub const Clauses = struct {
        inner: ClausesInner,
        remaining: u32,

        pub fn count(clauses: *const Clauses) u32 {
            var rest = clauses.*;
            var total: u32 = 0;

            for (0..clauses.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= clauses.remaining);

            const rest_next = rest.next();

            assert(rest_next == null);

            return total;
        }

        pub fn next(clauses: *Clauses) ?View {
            assert(clauses.remaining <= child_count_max);

            if (clauses.remaining == 0) return null;

            const found: ?View = switch (clauses.inner) {
                .empty => null,
                .generic => |*inner| generic_clause_next(inner),
                .python => |*inner| wrap_optional(.python, python_clause_next(inner)),
                .single => |*inner| single_clause_next(inner),
                .zig_cases => |*inner| wrap_optional(.zig, inner.next()),
            };

            const held = found orelse {
                clauses.remaining = 0;

                return null;
            };

            assert(held.index() < held.node_count());

            clauses.remaining -= 1;

            return held;
        }
    };

    pub const Names = union(enum) {
        children: Children,
        javascript: ScriptNames,
        positions: Positions,
        python: PythonNames,
        rust: rust.Children,

        pub fn count(names: *const Names) u32 {
            const bound = names.remaining();
            var rest = names.*;
            var total: u32 = 0;

            for (0..bound) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= bound);
            assert(std.meta.activeTag(rest) == std.meta.activeTag(names.*));

            return total;
        }

        pub fn remaining(names: *const Names) u32 {
            const result = switch (names.*) {
                .children => |*held| held.remaining,
                .javascript => |*held| held.remaining,
                .positions => |*held| held.remaining,
                .python => |*held| held.remaining,
                .rust => |*held| if (held.current) |first| held.tree.count() - first else 0,
            };

            assert(result <= child_count_max);

            return result;
        }

        pub fn next(names: *Names) ?u32 {
            switch (names.*) {
                .children => |*walk| {
                    for (0..walk.remaining) |_| {
                        const held = walk.next() orelse return null;

                        assert(held.index() < held.node_count());

                        if (name_position_of(held)) |position| return position;
                    }

                    assert(walk.remaining == 0);

                    return null;
                },
                .javascript => |*walk| {
                    const position = script_names_next(walk) orelse return null;

                    assert(position < walk.view.token_end());

                    return position;
                },
                .positions => |*walk| {
                    const position = walk.next() orelse return null;

                    assert(position < walk.inner_limit());

                    return position;
                },
                .python => |*walk| {
                    const position = python_names_next(walk) orelse return null;

                    assert(position < walk.view.token_end());

                    return position;
                },
                .rust => |*walk| {
                    for (0..walk.tree.count()) |_| {
                        const held = walk.next() orelse return null;

                        assert(held.node < held.tree.count());

                        if (rust_name_of(held)) |position| return position;
                    }

                    return null;
                },
            }
        }
    };

    pub const Parameters = struct {
        inner: ParametersInner,
        remaining: u32,

        pub fn count(parameters: *const Parameters) u32 {
            var rest = parameters.*;
            var total: u32 = 0;

            for (0..parameters.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= parameter_count_max);
            assert(total <= parameters.remaining);

            return total;
        }

        pub fn next(parameters: *Parameters) ?Parameter {
            assert(parameters.remaining <= parameter_count_max);

            if (parameters.remaining == 0) return null;

            parameters.remaining -= 1;

            const found: ?Parameter = switch (parameters.inner) {
                .empty => null,
                .go => |*inner| go_parameter_next(inner),
                .javascript => |*inner| script_parameter(
                    script_parameter_next(inner) orelse return null,
                ),
                .odin => |*inner| odin_parameter_next(inner),
                .python => |*inner| python_parameter(inner.next() orelse return null),
                .rust => |*inner| rust_parameter_next(inner),
                .zig => |*inner| zig_parameter_next(inner),
            };

            if (parameters.inner == .empty) assert(found == null);

            return found;
        }

        pub fn truncated(parameters: *const Parameters) bool {
            assert(parameters.remaining <= parameter_count_max);

            if (parameters.remaining > 0) return false;

            var rest: Parameters = .{ .inner = parameters.inner, .remaining = 1 };
            return rest.next() != null;
        }
    };

    pub const Positions = struct {
        inner: PositionsInner,
        remaining: u32,
        skip_trivia: bool,

        fn of(inner: PositionsInner, skip_trivia: bool) Positions {
            assert(switch (inner) {
                inline else => |*held| held.limit <= held.raw.len,
            });

            const remaining: u32 = switch (inner) {
                inline else => |*held| held.limit -| held.position,
            };

            const found: Positions = .{
                .inner = inner,
                .remaining = remaining,
                .skip_trivia = skip_trivia,
            };

            assert(found.remaining <= found.inner_limit());

            return found;
        }

        fn inner_limit(iterator: *const Positions) u32 {
            const limit = switch (iterator.inner) {
                inline else => |*held| held.limit,
            };

            assert(limit <= std.math.maxInt(u32));

            return limit;
        }

        pub fn count(iterator: *const Positions) u32 {
            var rest = iterator.*;
            var total: u32 = 0;

            for (0..iterator.remaining) |_| {
                _ = rest.next() orelse break;

                total += 1;
            }

            assert(total <= iterator.remaining);

            const rest_next = rest.next();

            assert(rest_next == null);

            return total;
        }

        pub fn next(iterator: *Positions) ?u32 {
            assert(iterator.remaining <= iterator.inner_limit());

            for (0..iterator.remaining) |_| {
                iterator.remaining -= 1;

                switch (iterator.inner) {
                    inline else => |*inner| {
                        const position = inner.next() orelse {
                            iterator.remaining = 0;

                            return null;
                        };

                        assert(position < inner.limit);

                        if (iterator.skip_trivia) {
                            if (inner.raw[position].token_kind() == .comment) continue;
                        }

                        return position;
                    },
                }
            }

            assert(iterator.remaining == 0);

            return null;
        }
    };

    fn children_filtered(view: View, wanted: ?Category) Children {
        assert(view.index() < view.node_count());
        if (wanted) |held| assert(held != .other);

        const inner: ChildrenInner = switch (view) {
            inline else => |held, tag| @unionInit(ChildrenInner, @tagName(tag), held.children()),
        };

        const filter: ChildrenFilter = if (wanted) |held| .{ .category = held } else .any;

        assert(std.meta.activeTag(inner) == std.meta.activeTag(view));

        return .of(filter, inner);
    }

    fn token_limit(view: View) u32 {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held| {
                assert(held.node < held.tree.count());
                assert(held.tokens.len == held.raw.len);

                return @intCast(held.tokens.len);
            },
        }
    }

    pub fn node_count(view: *const View) u32 {
        switch (view.*) {
            inline else => |held| {
                assert(held.node < held.tree.count());
                assert(held.tokens.len == held.raw.len);

                return held.tree.count();
            },
        }
    }

    pub fn ancestor_of(view: View, wanted: Category) ?View {
        assert(view.index() < view.node_count());
        assert(wanted != .other);

        const found = view.ancestor_among(.initOne(wanted));

        if (found) |held| assert(held.category() == wanted);

        return found;
    }

    pub fn ancestor_among(view: View, wanted: Categories) ?View {
        assert(view.index() < view.node_count());
        assert(!wanted.contains(.other));

        switch (view) {
            inline else => |held, tag| {
                const covered = comptime boundary_categories_of(@TypeOf(held.kind()));
                const is_covered = covered.supersetOf(wanted);
                var child = held.node;

                for (0..frame_depth_max) |_| {
                    const top = if (is_covered) held.tree.rise_of(child).top else child;
                    const above = held.tree.parent_of(top) orelse return null;

                    assert(above < child);

                    const category_above = held.tree.kind_at(above).category();
                    if (wanted.contains(category_above)) return wrap(tag, held.at(above));

                    child = above;
                }

                assert(held.tree.parent_of(child) != null);

                return null;
            },
        }
    }

    pub fn ancestors(view: View) Ancestors {
        assert(view.index() < view.node_count());

        return .{ .current = view, .remaining = view.index() };
    }

    pub fn as_call(view: View) ?Call {
        if (view.category() != .call) return null;

        if (view == .javascript) {
            if (script_is_import_type(view.javascript)) return null;
        }

        assert(view.category() == .call);
        assert(view.index() < view.node_count());

        return .{ .view = view };
    }

    pub fn as_constant(view: View) ?Constant {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            .go => |inner| inner.kind() == .basic_lit,
            .javascript => |inner| inner.as_constant() != null,
            .odin => |inner| switch (inner.kind()) {
                .boolean, .character, .float, .nil, .number, .string => true,
                else => false,
            },
            .python => |inner| inner.as_constant() != null,
            .rust => |inner| inner.as_constant() != null,
            .zig => |inner| switch (inner.kind()) {
                .char_literal,
                .multiline_string_literal,
                .number_literal,
                .string_literal,
                => true,
                else => false,
            },
        };

        if (!held) return null;

        assert(held);

        return .{ .view = view };
    }

    pub fn as_container(view: View) ?Container {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            .go => |inner| inner.kind() == .type_spec,
            .javascript => |inner| script_is_container(inner),
            .odin => |inner| inner.as_container() != null,
            .python => |inner| inner.as_class() != null,
            .rust => |inner| inner.as_definition() != null,
            .zig => |inner| inner.as_container() != null,
        };

        if (!held) return null;

        assert(held);

        return .{ .view = view };
    }

    pub fn as_declaration(view: View) ?Declaration {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            .go => |inner| go_is_declaration(inner),
            .javascript => |inner| script_is_declaration(inner),
            .odin => |inner| odin_is_declaration(inner),
            .python => |inner| inner.as_assign() != null and inner.kind() != .aug_assign,
            .rust => |inner| switch (inner.kind()) {
                .item_const, .item_static, .local => true,
                else => false,
            },
            .zig => |inner| inner.as_declaration() != null,
        };

        if (!held) return null;

        assert(held);

        return .{ .view = view };
    }

    pub fn as_field(view: View) ?Field {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            .go => |inner| inner.as_field() != null,
            .javascript => |inner| script_is_field(inner),
            .odin => |inner| inner.as_field() != null,
            .python => false,
            .rust => |inner| inner.as_field() != null,
            .zig => |inner| inner.as_field() != null,
        };

        if (!held) return null;

        assert(view != .python);

        assert(view.index() < view.node_count());

        return .{ .view = view };
    }

    pub fn as_function(view: View) ?Function {
        assert(view.index() < view.node_count());

        if (view == .zig) {
            if (zig_is_standalone_proto(view.zig)) return .{ .view = view };
        }

        const class = view.category();

        if (class != .function) {
            if (class != .lambda) return null;
        }

        assert(class == .function or class == .lambda);

        return .{ .view = view };
    }

    pub fn as_import(view: View) ?Import {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            .go => |inner| inner.kind() == .import_spec,
            .javascript => |inner| inner.as_import() != null,
            .odin => |inner| inner.kind() == .import_declaration,
            .python => |inner| inner.as_import() != null,
            .rust => |inner| inner.as_use() != null,
            .zig => false,
        };

        if (!held) return null;

        assert(view != .zig);

        assert(view.index() < view.node_count());

        return .{ .view = view };
    }

    pub fn as_operation(view: View) ?Operation {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            inline else => |inner| inner.as_operation() != null,
        };

        if (!held) return null;

        assert(held);

        return .{ .view = view };
    }

    pub fn as_statement(view: View) ?Statement {
        assert(view.index() < view.node_count());

        const held = switch (view) {
            inline else => |inner| inner.as_statement() != null,
        };

        if (!held) return null;

        assert(held);

        return .{ .view = view };
    }

    pub fn attributes_before(view: View) Children {
        assert(view.index() < view.node_count());

        const holder = view.parent() orelse view;
        var count: u32 = 0;
        var first = view;

        for (0..view.index()) |_| {
            const before = first.sibling_previous() orelse break;
            if (before.category() != .attribute) break;

            count += 1;
            first = before;
        }

        var found = holder.children();

        found.remaining = count;

        switch (found.inner) {
            inline else => |*inner| inner.current = first.index(),
        }

        assert(first.index() + count <= view.index());

        return found;
    }

    pub fn boundary_above(view: View) ?View {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held, tag| {
                const top = held.tree.rise_of(held.node).top;
                const above = held.tree.parent_of(top) orelse return null;

                assert(above < held.node);
                assert(held.tree.kind_at(above).is_boundary());

                return wrap(tag, held.at(above));
            },
        }
    }

    pub fn category(view: View) Category {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held| {
                const kind = held.kind();

                assert(kind.is_node());
                assert(held.node < held.tree.count());

                return kind.category();
            },
        }
    }

    pub fn child_first(view: View) ?View {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held, tag| {
                const child = held.child_first() orelse return null;

                assert(child.node > held.node);
                assert(child.tree == held.tree);

                return wrap(tag, child);
            },
        }
    }

    pub fn child_first_of(view: View, wanted: Category) ?View {
        assert(view.index() < view.node_count());
        assert(wanted != .other);

        var found = view.children_of(wanted);
        const held = found.next() orelse return null;

        assert(held.category() == wanted);
        assert(held.index() > view.index());

        return held;
    }

    pub fn child_last(view: View) ?View {
        assert(view.index() < view.node_count());

        const held = view.children().last() orelse return null;

        assert(held.index() > view.index());

        return held;
    }

    pub fn children(view: View) Children {
        assert(view.index() < view.node_count());

        const any_category: ?Category = null;
        const found = view.children_filtered(any_category);

        assert(found.filter == .any);
        assert(found.remaining <= view.node_count());

        return found;
    }

    pub fn children_of(view: View, wanted: Category) Children {
        assert(view.index() < view.node_count());
        assert(wanted != .other);

        const found = view.children_filtered(wanted);

        assert(found.filter == .category);
        assert(found.filter.category == wanted);
        assert(found.remaining <= view.node_count());

        return found;
    }

    pub fn child_covering(view: View, wanted: Span) ?View {
        assert(view.index() < view.node_count());
        assert(wanted.length > 0);

        var held = view.covering(wanted) orelse return null;
        if (held.index() == view.index()) return null;

        for (view.index()..held.index()) |_| {
            const above = held.parent().?;
            if (above.index() == view.index()) return held;

            held = above;
        }

        unreachable;
    }

    pub fn covering(view: View, wanted: Span) ?View {
        assert(view.index() < view.node_count());
        assert(wanted.length > 0);

        if (!spans_over(view, wanted)) return null;

        const first = view.index();
        var current = switch (view) {
            inline else => |held, tag| found: {
                const until = held.tree.descendant_last_of(held.node) + 1;
                var base = first;
                var size = until - first;

                for (0..64) |_| {
                    if (size <= 1) break;

                    const half = @divFloor(size, 2);
                    const middle = held.at(base + half);
                    if (middle.span().offset <= wanted.offset) base += half;

                    size -= half;
                }

                assert(size == 1);

                break :found wrap(tag, held.at(base));
            },
        };

        for (first..current.index() + 1) |_| {
            if (spans_over(current, wanted)) {
                assert(current.index() >= first);

                return current;
            }

            current = current.parent() orelse break;
        }

        unreachable;
    }

    fn spans_over(view: View, wanted: Span) bool {
        assert(view.index() < view.node_count());
        assert(wanted.length > 0);

        const held = view.span();

        return held.offset <= wanted.offset and wanted.end() <= held.end();
    }

    pub fn declares_a_container(view: View) bool {
        assert(view.index() < view.node_count());

        const declaration = view.as_declaration() orelse return false;
        const value = declaration.value() orelse return false;

        assert(value.index() > view.index());
        assert(std.meta.activeTag(value) == std.meta.activeTag(view));

        return value.category() == .@"struct";
    }

    pub fn declaring_of(view: View) View {
        assert(view.index() < view.node_count());

        var current = view;

        for (0..frame_depth_max) |_| {
            if (current.category() != .name) return current;

            const above = current.parent() orelse return current;

            assert(above.index() < current.index());

            current = above;
        }

        assert(current.index() < view.index());

        return current;
    }

    pub fn enclosing_function(view: View) ?View {
        assert(view.index() < view.node_count());

        const found = view.ancestor_among(comptime .initMany(&.{ .function, .lambda }));

        if (found) |held| assert(held.index() < view.index());

        return found;
    }

    pub fn holds(view: View, wanted: Category) bool {
        assert(view.index() < view.node_count());
        assert(wanted != .other);

        const held = view.child_first_of(wanted) orelse return false;

        assert(held.category() == wanted);
        assert(held.index() > view.index());

        return true;
    }

    pub fn index(view: *const View) u32 {
        switch (view.*) {
            inline else => |held| {
                assert(held.node < held.tree.count());
                assert(held.tokens.len == held.raw.len);

                return held.node;
            },
        }
    }

    pub fn is_an_arm(view: View) bool {
        assert(view.index() < view.node_count());

        const above = view.parent() orelse return false;

        assert(above.index() < view.index());

        if (above.category() == .match) return true;
        if (above.category() != .block) return false;

        const outer = above.parent() orelse return false;

        assert(outer.index() < above.index());

        return outer.category() == .match;
    }

    pub fn is_inside_parameters(view: View) bool {
        assert(view.index() < view.node_count());

        const above = view.parent() orelse return false;
        const outer = above.parent() orelse return false;

        assert(above.index() < view.index());
        assert(outer.index() < above.index());

        return outer.category() == .parameters;
    }

    pub fn is_inside_signature(view: View) bool {
        if (view.is_inside_parameters()) return true;

        var descent: Descent = .{ .child = view, .grandchild = view };
        var current = view.parent();

        for (0..frame_depth_max) |_| {
            const held = current orelse return false;

            assert(held.index() < descent.child.index());

            if (held.as_function()) |function| {
                if (function.parameters_hold(&descent)) return true;
            }

            descent.grandchild = descent.child;
            descent.child = held;
            current = held.parent();
        }

        assert(current != null);

        return false;
    }

    pub fn name_token(view: View) ?u32 {
        assert(view.index() < view.node_count());

        if (view.as_declaration()) |declaration| {
            var names = declaration.names();
            return names.next();
        }

        if (view.as_function()) |function| return function.name_token();
        if (view.as_field()) |field| return field.name_token();
        if (view.as_container()) |container| return container.name_token();

        var name = view.child_first_of(.name) orelse return null;

        for (0..frame_depth_max) |_| {
            const inner = name.child_first_of(.name) orelse break;

            assert(inner.index() > name.index());

            name = inner;
        }

        assert(name.category() == .name);

        var found = name.positions();
        return found.next();
    }

    pub fn parent(view: View) ?View {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held, tag| {
                const above = held.parent() orelse return null;

                assert(above.node < held.node);
                assert(above.tree == held.tree);

                return wrap(tag, above);
            },
        }
    }

    pub fn positions(view: View) Positions {
        assert(view.token_start() <= view.token_end());

        const inner: PositionsInner = switch (view) {
            inline else => |held, tag| @unionInit(PositionsInner, @tagName(tag), held.positions()),
        };

        assert(std.meta.activeTag(inner) == std.meta.activeTag(view));

        return .of(inner, false);
    }

    pub fn sibling_next(view: View) ?View {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held, tag| {
                const after = held.tree.sibling_next_of(held.node) orelse return null;

                assert(after > held.node);

                return wrap(tag, held.at(after));
            },
        }
    }

    pub fn sibling_previous(view: View) ?View {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held, tag| {
                const before = held.tree.sibling_previous_of(held.node) orelse return null;

                assert(before < held.node);

                return wrap(tag, held.at(before));
            },
        }
    }

    pub fn signature_covers(view: View, offset: u32) bool {
        assert(view.index() < view.node_count());

        const function = view.as_function() orelse return false;
        const extent = view.span();
        if (!span_covers(extent, offset)) return false;

        assert(offset >= extent.offset);

        if (function.body()) |body| {
            assert(body.index() > view.index());

            return offset < body.span().offset;
        }

        if (view.category() == .lambda) {
            const parameters = function.parameters_span() orelse return false;
            return offset < parameters.end();
        }

        return true;
    }

    pub fn span(view: View) Span {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held| {
                const extent = held.span();

                assert(extent.length <= std.math.maxInt(u32) - extent.offset);
                assert(held.node < held.tree.count());

                return extent;
            },
        }
    }

    pub fn spread_call(view: View) ?Call {
        assert(view.index() < view.node_count());

        const held: ?View = switch (view) {
            .go => |inner| wrap_optional(.go, go_spread_call(inner)),
            .javascript => |inner| wrap_optional(.javascript, script_spread_call(inner)),
            .odin => |inner| wrap_optional(.odin, odin_spread_call(inner)),
            .python => |inner| wrap_optional(.python, python_spread_call(inner)),
            .rust, .zig => null,
        };

        const call = held orelse return null;

        assert(call.index() < view.index());
        assert(std.meta.activeTag(call) == std.meta.activeTag(view));

        return call.as_call();
    }

    pub fn text(view: View, source: []const u8) []const u8 {
        assert(view.span().end() <= source.len);

        switch (view) {
            inline else => |held| {
                const bytes = held.text(source);

                assert(bytes.len <= source.len);
                assert(held.node < held.tree.count());

                return bytes;
            },
        }
    }

    pub fn token_at(view: View, position: u32) Token {
        assert(view.index() < view.node_count());
        assert(position < std.math.maxInt(u32));

        switch (view) {
            inline else => |held| {
                assert(position < held.tokens.len);
                assert(held.tokens.len == held.raw.len);

                return held.token_at(position);
            },
        }
    }

    pub fn token_end(view: View) u32 {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held| {
                const end = held.token_end();

                assert(end <= held.tokens.len);
                assert(held.token_start() <= end);

                return end;
            },
        }
    }

    pub fn token_start(view: View) u32 {
        assert(view.index() < view.node_count());

        switch (view) {
            inline else => |held| {
                const start = held.token_start();

                assert(start <= held.tokens.len);
                assert(start <= held.token_end());

                return start;
            },
        }
    }

    pub fn type_of(view: View) ?View {
        assert(view.index() < view.node_count());

        if (view.as_declaration()) |declaration| return declaration.type_of();
        if (view.as_field()) |field| return field.type_of();

        const class = view.category();
        if (class == .declaration) return view.child_first_of(.type);
        if (class != .parameter) return null;

        assert(class == .parameter);

        assert(view.index() < view.node_count());

        if (view.child_first_of(.type)) |held| return held;
        return view.child_first();
    }
};

const BasesInner = union(enum) {
    empty,
    javascript: javascript.Children,
    python: python.Excluding,
};

const ChildrenFilter = union(enum) {
    any,
    category: View.Category,
    zig_functions,
};

const ChildrenInner = union(Tag) {
    go: go.Children,
    javascript: javascript.Children,
    odin: odin.Children,
    python: python.Children,
    rust: rust.Children,
    zig: zig.Children,
};

const ClausesInner = union(enum) {
    empty,
    generic: GenericClauses,
    python: python.Children,
    single: ?View,
    zig_cases: zig.Children,
};

const GenericClauses = struct {
    body: ?u32,
    children: View.Children,
    header: ?u32,
};

const Descent = struct {
    child: View,
    grandchild: View,
};

const GoNames = struct {
    children: go.Children,
    owner: go.View,
    remaining: u32,
};

const GoParameters = struct {
    fields: go.Children,
    names: ?GoNames,
};

const OdinNames = struct {
    children: odin.Children,
    close: u32,
    owner: odin.View,
};

const OdinParameters = struct {
    names: ?OdinNames,
    parameters: odin.Children,
};

const ParametersInner = union(enum) {
    empty,
    go: GoParameters,
    javascript: ScriptParameters,
    odin: OdinParameters,
    python: python.Children,
    rust: rust.Matching,
    zig: ZigParameters,
};

const PositionsInner = union(Tag) {
    go: go.Positions,
    javascript: javascript.Positions,
    odin: odin.Positions,
    python: python.Positions,
    rust: rust.Positions,
    zig: zig.Positions,
};

const PythonNames = struct {
    current: ?u32,
    remaining: u32,
    root: u32,
    targets: python.Targets,
    view: python.View,
};

const ScriptNames = struct {
    current: ?u32,
    declarators: javascript.Children,
    remaining: u32,
    root: u32,
    view: javascript.View,
};

const ScriptNamesStep = struct {
    node: u32,
    root: u32,
};

const ScriptParameters = union(enum) {
    list: javascript.Children,
    single: ?javascript.View,
};

const ZigParameters = struct {
    close: u32,
    cursor: u32,
    prototype: zig.View,
};

const ScriptDefault = struct {
    held: javascript.View,
    pattern: javascript.View,
};

const PythonNamesStep = struct {
    descend: bool,
    node: u32,
    root: u32,
};

const TokenRange = struct {
    end: u32,
    start: u32,
};

pub const child_count_max: u32 = 1 << 22;
pub const parameter_count_max: u32 = 1 << 8;
pub const segment_count_max: u32 = 1 << 6;

fn boundary_categories_of(comptime Kind: type) Categories {
    comptime {
        @setEvalBranchQuota(1 << 14);

        var covered: Categories = .full;

        for (std.enums.values(Kind)) |kind| {
            if (!kind.is_node()) continue;
            if (!kind.is_boundary()) covered.remove(kind.category());
        }

        return covered;
    }
}

fn boundary_categories_shared() Categories {
    comptime {
        var shared: Categories = .full;

        for (@typeInfo(View).@"union".field_types) |Held| {
            const Kind = @typeInfo(@TypeOf(Held.kind)).@"fn".return_type.?;

            shared.setIntersection(boundary_categories_of(Kind));
        }

        assert(shared.supersetOf(.initMany(&.{ .function, .lambda, .@"struct" })));

        return shared;
    }
}

fn wrap(comptime tag: Tag, held: anytype) View {
    assert(held.node < held.tree.count());

    const view = @unionInit(View, @tagName(tag), held);

    assert(std.meta.activeTag(view) == tag);

    return view;
}

fn wrap_optional(comptime tag: Tag, held: anytype) ?View {
    if (held) |inner| assert(inner.node < inner.tree.count());

    const inner = held orelse return null;

    assert(inner.node < inner.tree.count());
    assert(inner.tokens.len == inner.raw.len);

    return wrap(tag, inner);
}

fn span_covers(span: Span, offset: u32) bool {
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    if (offset < span.offset) return false;

    assert(offset >= span.offset);

    return offset < span.end();
}

fn skip_first(children: anytype, skipped: u32) @TypeOf(children) {
    assert(children.current == null or children.current.? < children.tree.count());

    var rest = children;

    assert(skipped <= 2);

    for (0..skipped) |_| {
        if (rest.next() == null) break;
    }

    if (rest.current) |current| assert(current < rest.tree.count());

    return rest;
}

fn empty_of(held: anytype) @TypeOf(held.children()) {
    assert(held.node < held.tree.count());

    const found = held.children_of(.error_node);

    assert(found.kind.? == .error_node);

    return found;
}

fn position_first(held: anytype) ?u32 {
    assert(held.node < held.tree.count());

    var found = held.positions();
    const position = found.next() orelse return null;

    assert(position >= held.token_start());
    assert(position < held.token_end());

    return position;
}

fn position_first_of(view: View) ?u32 {
    assert(view.index() < view.node_count());

    var found = view.positions();
    const position = found.next() orelse return null;

    assert(position >= view.token_start());
    assert(position < view.token_end());

    return position;
}

fn name_position_of(held: View) ?u32 {
    assert(held.index() < held.node_count());

    if (held.category() == .name) {
        if (position_first_of(held)) |position| return position;
    }

    const name = held.child_first_of(.name) orelse return null;

    assert(name.index() > held.index());
    assert(name.category() == .name);

    return position_first_of(name);
}

fn is_last_child(held: View) bool {
    assert(held.index() < held.node_count());
    assert(held.parent() != null);

    return switch (held) {
        inline else => |inner| inner.tree.sibling_next_of(inner.node) == null,
    };
}

fn significant_before(held: View, position: u32) ?u32 {
    assert(held.index() < held.node_count());
    assert(position <= held.token_end());

    var before = position;

    for (0..position) |_| {
        before -= 1;

        if (Token.is_significant(held.token_at(before).kind)) break;
    } else return null;

    assert(before < position);

    return before;
}

fn is_parenthesised(held: View) bool {
    assert(held.token_start() <= held.token_end());

    var found = held.positions();

    for (0..found.remaining) |_| {
        const position = found.next() orelse return false;
        if (held.token_at(position).is_punctuation(.paren_open)) return true;
    }

    assert(found.remaining == 0);

    return false;
}

fn parenthesised_parameters(view: View) ?View {
    assert(view.index() < view.node_count());

    var found = view.children_of(.parameters);

    for (0..child_count_max) |_| {
        const held = found.next() orelse break;

        assert(held.category() == .parameters);

        if (is_parenthesised(held)) return held;
    }

    return view.child_first_of(.parameters);
}

fn segment_push(out: *ArrayType(Span), span: Span) error{Truncated}!void {
    if (out.full()) return error.Truncated;
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    const before = out.count();

    out.push(span);

    assert(out.count() == before + 1);
    assert(out.count() <= out.capacity());
}

fn generic_clauses(statement: View.Statement) View.Clauses {
    assert(statement.view.index() < statement.view.node_count());
    assert(statement.view != .python);
    assert(statement.view != .zig);

    const header_index = if (statement.header()) |held| held.index() else null;
    const body_index = if (statement.body()) |held| held.index() else null;
    const cases = statement.view.category() == .match;

    const holder: View = switch (statement.view) {
        .javascript => |held| wrap(
            .javascript,
            held.child_first_of(.switch_body) orelse held,
        ),
        .go, .odin, .rust => if (cases)
            statement.body() orelse statement.view
        else
            statement.view,
        .python, .zig => unreachable,
    };

    const inside_body = holder.index() != statement.view.index();
    const children = holder.children();

    assert(holder.index() >= statement.view.index());
    if (inside_body) assert(holder.index() > statement.view.index());

    return .{
        .inner = .{
            .generic = .{
                .body = if (inside_body) null else body_index,
                .children = children,
                .header = if (inside_body) null else header_index,
            },
        },
        .remaining = children.remaining,
    };
}

fn generic_clause_next(clauses: *GenericClauses) ?View {
    assert(clauses.children.remaining <= clauses.children.node_count());

    for (0..clauses.children.remaining) |_| {
        const held = clauses.children.next() orelse return null;
        const node = held.index();

        if (clauses.body) |skipped| {
            if (node == skipped) continue;
        }

        if (clauses.header) |skipped| {
            if (node == skipped) continue;
        }

        switch (held.category()) {
            .block, .branch, .except => {
                assert(node != clauses.body);
                assert(node != clauses.header);

                return held;
            },
            else => {},
        }
    }

    return null;
}

fn single_clause_next(slot: *?View) ?View {
    const held = slot.* orelse return null;

    assert(held.index() < held.node_count());

    slot.* = null;

    assert(slot.* == null);

    return held;
}

fn go_container_body(held: go.View) ?go.View {
    assert(held.kind() == .type_spec);

    var found = held.children();

    for (0..child_count_max) |_| {
        const declared = found.next() orelse return null;

        switch (declared.kind()) {
            .interface_type, .struct_type => {
                assert(declared.node > held.node);

                return declared.child_first_of(.field_list);
            },
            else => {},
        }
    }

    return null;
}

fn go_declared_type(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    const specification = held.as_specification() orelse return null;
    if (specification.view.kind() != .value_spec) return null;

    const spelled = specification.type_of() orelse return null;

    assert(spelled.node > held.node);
    assert(spelled.tree == held.tree);

    return spelled;
}

fn go_declared_value(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    if (held.as_specification()) |specification| {
        var values = specification.values();
        return values.next();
    }

    const assigned = held.token_first(.colon_equal) orelse return null;

    assert(assigned >= held.token_start());
    assert(assigned < held.token_end());

    return child_starting_after(held, assigned);
}

fn go_field_name(held: go.View) ?u32 {
    assert(held.node < held.tree.count());

    const field = held.as_field() orelse return null;
    var names = field.names();
    const name = names.next() orelse return null;

    assert(name.node > held.node);
    assert(name.tree == held.tree);

    return position_first(name);
}

fn go_is_constant(held: go.View) bool {
    assert(held.node < held.tree.count());

    const above = held.parent() orelse return false;
    const declaration = above.as_declaration() orelse return false;
    const keyword = declaration.keyword() orelse return false;

    assert(above.node < held.node);
    assert(keyword.is_token());

    return keyword == .const_keyword;
}

fn go_is_declaration(held: go.View) bool {
    if (held.kind() == .value_spec) return true;
    if (held.kind() != .assign_stmt) return false;

    assert(held.kind() == .assign_stmt);
    assert(held.node < held.tree.count());

    return held.token_first(.colon_equal) != null;
}

fn go_parameter_list(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return null;
    const signature = function.signature() orelse return null;
    var skipped: u32 = @intFromBool(function.receiver() != null);
    var lists = signature.children_of(.field_list);

    assert(signature.node >= held.node);

    for (0..child_count_max) |_| {
        const list = lists.next() orelse return null;
        if (list.token_first(.paren_open) == null) continue;
        if (skipped == 0) return list;

        skipped -= 1;
    }

    assert(skipped <= 1);

    return null;
}

fn go_parameters(held: go.View) ParametersInner {
    assert(held.node < held.tree.count());

    const list = go_parameter_list(held) orelse return .empty;

    assert(list.kind() == .field_list);
    assert(list.node > held.node);

    return .{ .go = .{ .fields = list.children_of(.field), .names = null } };
}

fn go_parameters_holder(function: View.Function) ?View {
    assert(function.view.index() < function.view.node_count());

    const signature = function.view.child_first_of(.parameters) orelse return null;
    var skipped: u32 = @intFromBool(function.receiver() != null);
    var lists = signature.children_of(.parameters);

    assert(signature.index() > function.view.index());

    for (0..child_count_max) |_| {
        const list = lists.next() orelse return null;
        if (!is_parenthesised(list)) continue;
        if (skipped == 0) return list;

        skipped -= 1;
    }

    assert(skipped <= 1);

    return null;
}

fn go_parameter_next(state: *GoParameters) ?View.Parameter {
    for (0..parameter_count_max) |_| {
        if (state.names) |*names| {
            assert(names.remaining <= parameter_count_max);

            if (names.remaining > 0) {
                names.remaining -= 1;

                const name = names.children.next() orelse return null;
                return go_parameter(names.owner, position_first(name));
            }

            state.names = null;
        }

        const field = state.fields.next() orelse return null;
        const wrapped = field.as_field() orelse continue;
        var leading = wrapped.names();
        var total: u32 = 0;

        for (0..parameter_count_max) |_| {
            _ = leading.next() orelse break;

            total += 1;
        }

        const name_none: ?u32 = null;
        if (total == 0) return go_parameter(field, name_none);

        assert(total <= parameter_count_max);

        state.names = .{ .children = field.children(), .owner = field, .remaining = total };
    }

    return null;
}

fn go_spread_call(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    const call = held.parent() orelse return null;
    if (call.kind() != .call_expr) return null;

    const callee = call.child_first() orelse return null;
    if (callee.node == held.node) return null;

    var position = held.token_end();

    assert(callee.node < held.node);

    for (0..held.raw.len) |_| {
        if (position >= call.token_end()) return null;
        if (!held.token_kind(position).is_trivia()) break;

        position += 1;
    }

    if (position >= call.token_end()) return null;
    if (held.token_kind(position) != .dot_dot_dot) return null;
    return call;
}

fn go_parameter(field: go.View, name: ?u32) View.Parameter {
    assert(field.kind() == .field);

    const typed = (field.as_field() orelse unreachable).type_of();
    const type_of = wrap_optional(.go, typed);
    const node = wrap(.go, field);
    const variadic = if (typed) |held| held.kind() == .ellipsis else false;

    if (name) |position| assert(position >= field.token_start());

    return .{
        .default = null,
        .group = node.index(),
        .name = name,
        .node = node,
        .span = node.span(),
        .type_of = type_of,
        .type_span = if (type_of) |held| held.span() else null,
        .variadic = variadic,
    };
}

fn go_receiver(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    const call = held.as_call() orelse return null;
    const callee = (call.callee() orelse return null).unparenthesized();

    assert(callee.node > held.node);

    if (callee.kind() != .selector_expr) return null;

    assert(callee.kind() == .selector_expr);

    return callee.child_first();
}

fn go_returns(held: go.View) ?go.View {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return null;
    const signature = function.signature() orelse return null;
    const expected = @as(u32, 1) + @intFromBool(function.receiver() != null);
    var lists = signature.children_of(.field_list);
    var list_count: u32 = 0;

    assert(expected <= 2);

    for (0..child_count_max) |_| {
        const list = lists.next() orelse break;
        if (list_count == expected) return list;
        if (list.raw[list.token_start()] == .bracket_open) continue;

        list_count += 1;
    }

    return null;
}

fn child_starting_after(held: anytype, position: u32) ?@TypeOf(held) {
    assert(position >= held.token_start());

    var found = held.children();

    assert(position < held.token_end());

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.token_start() > position) return child;
    }

    return null;
}

fn script_unwrap_callee(callee: javascript.View) javascript.View {
    assert(callee.index() < callee.node_count());
    assert(callee.tokens.len == callee.raw.len);

    var current = callee;

    for (0..frame_depth_max) |_| {
        const inner = switch (current.kind()) {
            .as_expression,
            .instantiation_expression,
            .non_null_expression,
            .parenthesized_expression,
            .satisfies_expression,
            => current.child_first() orelse return current,
            .type_assertion => current.child_at(1) orelse return current,
            else => return current,
        };

        assert(inner.node > current.node);

        current = inner;
    }

    return current;
}

fn script_call_name(held: javascript.View) ?u32 {
    assert(held.node < held.tree.count());

    const call = held.as_call() orelse return null;
    const raw_callee = call.callee() orelse return null;
    const callee = script_unwrap_callee(raw_callee);

    assert(callee.node > held.node);

    return switch (callee.kind()) {
        .identifier_node, .import_node, .super, .this => position_first(callee),
        .member_expression => found: {
            const member = callee.as_member() orelse break :found null;
            const property = member.property() orelse break :found null;

            assert(property.node > callee.node);

            break :found position_first(property);
        },
        .subscript_expression => script_subscript_name(callee),
        else => null,
    };
}

fn script_subscript_name(subscript: javascript.View) ?u32 {
    assert(subscript.node < subscript.tree.count());
    assert(subscript.kind() == .subscript_expression);

    const member = subscript.as_member() orelse return null;
    const raw_index = member.property() orelse return null;
    const index = script_unwrap_callee(raw_index);

    if (index.kind() == .string_node) {
        const position = position_first(index) orelse return null;
        if (index.tokens[position].length <= 2) return null;
        return position;
    }

    if (index.kind() == .template_string) {
        if (index.child_first_of(.template_substitution) != null) return null;

        var positions = index.positions();

        for (0..child_count_max) |_| {
            const position = positions.next() orelse return null;
            if (index.raw[position] != .template_chars) continue;
            if (index.tokens[position].length == 0) return null;
            return position;
        }
    }

    return null;
}

fn script_is_import_type(held: javascript.View) bool {
    assert(held.index() < held.node_count());

    if (held.kind() != .call_expression) return false;

    const callee = held.child_first() orelse return false;

    assert(callee.node > held.node);

    if (callee.kind() != .import_node) return false;

    var current = held;

    for (0..frame_depth_max) |_| {
        const above = current.parent() orelse return false;

        assert(above.node < current.node);

        switch (above.kind()) {
            .instantiation_expression, .member_expression => {
                const object = above.child_first() orelse return false;
                if (object.node != current.node) return false;

                current = above;
            },
            .as_expression, .satisfies_expression => {
                const expression = above.child_first() orelse return false;
                return expression.node != current.node;
            },
            .type_assertion => {
                const asserted = above.child_first() orelse return false;
                return asserted.node == current.node;
            },
            .extends_type_clause, .implements_clause, .type_alias_declaration => return true,
            else => return above.kind().category() == .type,
        }
    }

    return false;
}

fn script_declared_name(held: anytype) ?u32 {
    assert(held.node < held.tree.count());

    const declarator = held.as_declarator() orelse return null;
    const target = declarator.target() orelse return null;

    assert(target.node > held.node);

    if (target.kind() != .identifier_node) return null;

    assert(target.kind() == .identifier_node);

    return position_first(target);
}

fn script_declared_value(held: anytype) @TypeOf(held.child_first()) {
    assert(held.node < held.tree.count());

    const declarator = held.as_declarator() orelse found: {
        const child = held.child_first_of(.variable_declarator) orelse return null;

        break :found child.as_declarator() orelse return null;
    };

    const value = declarator.value() orelse return null;

    assert(value.node > held.node);
    assert(value.tree == held.tree);

    return value;
}

fn script_is_constant_declaration(held: javascript.View) bool {
    assert(held.node < held.tree.count());
    assert(held.tokens.len == held.raw.len);

    if (held.kind() != .lexical_declaration) return false;
    if (held.holds(.const_keyword)) return true;
    if (held.holds(.let_keyword)) return false;

    const identifier = held.token_first(.identifier) orelse return false;
    return held.token_at(identifier).length == "using".len;
}

fn script_is_constant(held: javascript.View) bool {
    assert(held.node < held.tree.count());

    if (script_is_constant_declaration(held)) return true;

    const above = held.parent() orelse return false;

    assert(above.node < held.node);
    assert(above.tree == held.tree);

    return script_is_constant_declaration(above);
}

fn script_is_declaration(held: anytype) bool {
    if (held.as_declarator() != null) return true;

    const kind = held.kind();

    assert(kind.is_node());
    assert(held.node < held.tree.count());

    return kind == .lexical_declaration or kind == .variable_declaration;
}

fn script_literal(held: anytype) View.Literal {
    assert(held.node < held.tree.count());

    const constant = held.as_constant() orelse return .other;

    const class: View.Literal = switch (constant.literal_class()) {
        .boolean => .boolean,
        .null, .undefined => .nil,
        .number => .number,
        .regex => .regex,
        .template => .template,
        .text => .text,
    };

    assert(class != .other);
    assert(class != .bytes);

    return class;
}

fn script_names(held: javascript.View) View.Names {
    assert(held.index() < held.node_count());
    assert(script_is_declaration(held));

    const remaining = held.node_count() - held.index() - 1;

    assert(remaining < held.node_count());

    if (held.as_declarator()) |declarator| {
        const target = declarator.target() orelse return .{
            .javascript = .{
                .current = null,
                .declarators = empty_of(held),
                .remaining = 0,
                .root = held.node,
                .view = held,
            },
        };

        return .{
            .javascript = .{
                .current = target.node,
                .declarators = empty_of(held),
                .remaining = remaining,
                .root = target.node,
                .view = held,
            },
        };
    }

    return .{
        .javascript = .{
            .current = null,
            .declarators = held.children_of(.variable_declarator),
            .remaining = remaining,
            .root = held.node,
            .view = held,
        },
    };
}

fn script_names_child(view: javascript.View, node: u32) ?u32 {
    assert(node < view.tree.count());

    const kind = view.tree.kind_at(node);

    assert(kind.is_node());

    return switch (kind) {
        .array_pattern,
        .assignment_pattern,
        .object_assignment_pattern,
        .object_pattern,
        .rest_pattern,
        => view.tree.child_first_of(node),
        .pair_pattern => found: {
            const key = view.tree.child_first_of(node) orelse break :found null;

            break :found view.tree.sibling_next_of(key);
        },
        else => null,
    };
}

fn script_names_advance(view: javascript.View, step: ScriptNamesStep) ?u32 {
    assert(step.root < view.tree.count());
    assert(step.node >= step.root);
    assert(step.node < view.tree.count());

    if (script_names_child(view, step.node)) |child| {
        assert(child > step.node);

        return child;
    }

    var cursor = step.node;

    for (0..view.tree.count()) |_| {
        if (cursor == step.root) return null;

        const above = view.tree.parent_of(cursor) orelse return null;

        assert(above >= step.root);

        switch (view.tree.kind_at(above)) {
            .array_pattern, .object_pattern => {
                if (view.tree.sibling_next_of(cursor)) |sibling| {
                    assert(sibling > step.node);

                    return sibling;
                }
            },
            else => {},
        }

        cursor = above;
    }

    return null;
}

fn script_names_next(state: *ScriptNames) ?u32 {
    assert(state.view.index() < state.view.node_count());
    assert(state.remaining <= state.view.node_count());

    const limit = state.view.node_count();

    for (0..limit) |_| {
        const node = state.current orelse next_target: {
            const declarator = state.declarators.next() orelse {
                state.remaining = 0;

                return null;
            };

            const wrapped = declarator.as_declarator() orelse continue;
            const target = wrapped.target() orelse continue;

            state.root = target.node;

            break :next_target target.node;
        };

        const held = state.view.at(node);

        state.current = script_names_advance(state.view, .{
            .node = node,
            .root = state.root,
        });

        switch (held.kind()) {
            .identifier_node, .shorthand_property_identifier_pattern, .undefined => {
                if (position_first(held)) |position| {
                    assert(state.remaining > 0);

                    state.remaining -= 1;

                    return position;
                }
            },
            else => {},
        }
    }

    state.remaining = 0;

    return null;
}

fn script_bare_parameter(held: javascript.View) ?javascript.View {
    assert(held.index() < held.node_count());

    if (held.kind() != .arrow_function) return null;
    if (held.child_first_of(.formal_parameters) != null) return null;

    const arrow = held.token_first(.arrow) orelse return null;
    const first = held.child_first() orelse return null;

    assert(first.node > held.node);

    if (first.token_end() > arrow) return null;
    if (first.kind() != .identifier_node) return null;
    return first;
}

fn script_parameters(held: javascript.View) ParametersInner {
    assert(held.node < held.tree.count());

    if (held.child_first_of(.formal_parameters)) |parameters| {
        assert(parameters.node > held.node);

        return .{ .javascript = .{ .list = parameters.children() } };
    }

    const bare = script_bare_parameter(held) orelse return .empty;

    assert(bare.node > held.node);

    return .{ .javascript = .{ .single = bare } };
}

fn script_parameter_next(state: *ScriptParameters) ?javascript.View {
    switch (state.*) {
        .list => |*children| {
            assert(children.remaining <= children.tree.count());

            const held = children.next() orelse return null;

            assert(held.node < held.tree.count());

            return held;
        },
        .single => |*slot| {
            const held = slot.* orelse return null;

            assert(held.node < held.tree.count());

            slot.* = null;

            assert(slot.* == null);

            return held;
        },
    }
}

fn script_receiver(held: javascript.View) ?javascript.View {
    assert(held.node < held.tree.count());

    const call = held.as_call() orelse return null;
    const raw_callee = call.callee() orelse return null;
    const callee = script_unwrap_callee(raw_callee);

    assert(callee.node > held.node);

    if (callee.kind() == .subscript_expression) {
        if (script_subscript_name(callee) == null) return null;

        const object = callee.child_first() orelse return null;

        assert(object.node > callee.node);

        return object;
    }

    if (callee.kind() != .member_expression) return null;

    const member = callee.as_member() orelse return null;
    const object = member.object() orelse return null;

    assert(object.node > callee.node);

    return object;
}

fn script_nested_name(held: javascript.View) ?u32 {
    assert(held.node < held.tree.count());

    const child = held.child_first() orelse return null;

    assert(child.node > held.node);
    assert(child.tree == held.tree);

    return switch (child.kind()) {
        .identifier_node, .undefined => position_first(child),
        else => null,
    };
}

fn script_body(held: javascript.View) ?javascript.View {
    assert(held.index() < held.node_count());

    if (held.as_class()) |class| return class.body();

    const found = held.children();
    const last = found.last() orelse return null;

    assert(last.node > held.node);
    assert(last.tree == held.tree);

    return last;
}

fn script_body_children(held: javascript.View) javascript.Children {
    assert(held.index() < held.node_count());

    const found = script_body(held) orelse return empty_of(held);

    assert(found.node > held.node);
    assert(found.tree == held.tree);

    return found.children();
}

fn script_returns(held: javascript.View) ?javascript.View {
    assert(held.index() < held.node_count());

    const found = held.child_first_of(.type_annotation) orelse
        held.child_first_of(.type_predicate_annotation) orelse
        held.child_first_of(.asserts_annotation) orelse
        return null;

    assert(found.node > held.node);
    assert(found.tree == held.tree);

    return found;
}

fn script_container_name(held: javascript.View) ?u32 {
    assert(held.index() < held.node_count());

    const name = held.child_first_of(.identifier_node) orelse
        held.child_first_of(.type_identifier) orelse
        return null;

    assert(name.node > held.node);
    assert(name.kind() == .identifier_node or name.kind() == .type_identifier);

    return position_first(name);
}

fn script_field_name(held: javascript.View) ?u32 {
    assert(held.node < held.tree.count());
    assert(script_is_field(held));

    if (script_is_bare_enum_member(held)) return position_first(held);

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;

        switch (child.kind()) {
            .accessibility_modifier, .decorator, .override_modifier, .type_annotation => {},
            else => {
                assert(child.node > held.node);

                return position_first(child);
            },
        }
    }

    return null;
}

fn script_field_value(held: javascript.View) ?javascript.View {
    assert(script_is_field(held));

    switch (held.kind()) {
        .enum_assignment, .field_definition, .public_field_definition => {},
        else => return null,
    }

    const equal = held.token_first(.equal) orelse return null;

    assert(equal >= held.token_start());

    const found = child_starting_after(held, equal) orelse return null;

    assert(found.node > held.node);

    return found;
}

fn script_is_container(held: javascript.View) bool {
    if (held.as_class() != null) return true;

    const kind = held.kind();

    assert(kind.is_node());
    assert(held.node < held.tree.count());

    return switch (kind) {
        .abstract_class_declaration, .enum_declaration, .interface_declaration => true,
        else => false,
    };
}

fn script_bases(held: javascript.View) javascript.Children {
    assert(held.index() < held.node_count());

    if (held.child_first_of(.extends_type_clause)) |extends| {
        assert(extends.node > held.node);

        return extends.children();
    }

    const heritage = held.child_first_of(.class_heritage) orelse return empty_of(held);
    const extends = heritage.child_first_of(.extends_clause) orelse return heritage.children();

    assert(heritage.node > held.node);
    assert(extends.node > heritage.node);

    return extends.children();
}

fn script_base_next(children: *javascript.Children) ?javascript.View {
    assert(children.remaining <= children.tree.count());

    for (0..child_count_max) |_| {
        const held = children.next() orelse return null;

        assert(held.node < held.tree.count());

        switch (held.kind()) {
            .implements_clause, .type_arguments => continue,
            .generic_type => return held.child_first() orelse held,
            else => return held,
        }
    }

    return null;
}

fn script_spread_call(held: javascript.View) ?javascript.View {
    assert(held.index() < held.node_count());

    const spread = held.parent() orelse return null;
    if (spread.kind() != .spread_element) return null;

    const arguments = spread.parent() orelse return null;
    if (arguments.kind() != .arguments) return null;

    const call = arguments.parent() orelse return null;

    assert(arguments.node > call.node);

    switch (call.kind()) {
        .call_expression, .new_expression => return call,
        else => return null,
    }
}

fn script_parameter(held: javascript.View) View.Parameter {
    assert(held.index() < held.node_count());

    const pattern = script_pattern(held);
    const node = wrap(.javascript, held);

    const name: ?u32 = switch (pattern.kind()) {
        .assignment_pattern, .rest_pattern => script_nested_name(pattern),
        .identifier_node, .undefined => position_first(pattern),
        else => null,
    };

    const default = script_default(&.{ .held = held, .pattern = pattern });
    const annotation = held.child_first_of(.type_annotation);
    const annotated = if (annotation) |found| found.child_first() else null;
    const type_of = wrap_optional(.javascript, annotated);
    const variadic = held.kind() == .rest_pattern or pattern.kind() == .rest_pattern;

    assert(pattern.node >= held.node);
    if (default) |value| assert(value.node > held.node);

    return .{
        .default = wrap_optional(.javascript, default),
        .group = node.index(),
        .name = name,
        .node = node,
        .span = node.span(),
        .type_of = type_of,
        .type_span = if (type_of) |found| found.span() else null,
        .variadic = variadic,
    };
}

fn script_default(pair: *const ScriptDefault) ?javascript.View {
    assert(pair.held.index() < pair.held.node_count());
    assert(pair.pattern.index() < pair.pattern.node_count());

    const owner = if (pair.pattern.kind() == .assignment_pattern)
        pair.pattern
    else
        pair.held;

    const equal = owner.token_first(.equal) orelse return null;
    const found = child_starting_after(owner, equal) orelse return null;

    assert(found.node > pair.held.node);

    return found;
}

fn script_pattern(held: javascript.View) javascript.View {
    assert(held.node < held.tree.count());

    switch (held.kind()) {
        .optional_parameter, .required_parameter => {},
        else => return held,
    }

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse break;

        switch (child.kind()) {
            .accessibility_modifier, .decorator, .override_modifier, .type_annotation => {},
            else => {
                assert(child.node > held.node);

                return child;
            },
        }
    }

    return held;
}

fn script_is_bare_enum_member(held: javascript.View) bool {
    assert(held.node < held.tree.count());

    if (held.kind() == .enum_assignment) return false;

    const above = held.parent() orelse return false;

    assert(above.node < held.node);

    return above.kind() == .enum_body;
}

fn script_is_field(held: javascript.View) bool {
    assert(held.node < held.tree.count());

    const kind = held.kind();

    assert(kind.is_node());

    return switch (kind) {
        .enum_assignment, .field_definition, .public_field_definition => true,
        else => script_is_bare_enum_member(held),
    };
}

fn odin_call(held: odin.View) odin.View {
    assert(held.node < held.tree.count());

    if (held.kind() != .selector_call_expression) return held;

    const call = held.child_first_of(.call_expression) orelse return held;

    assert(call.node > held.node);
    assert(call.kind() == .call_expression);

    return call;
}

fn odin_declared_name(held: odin.View) ?u32 {
    assert(held.node < held.tree.count());

    if (held.as_declaration()) |declaration| {
        var names = declaration.names();
        const identifier = names.next() orelse return null;

        return identifier.name_position();
    }

    const assigned = held.token_first(.colon_equal) orelse return null;
    var found = held.children();

    assert(assigned < held.token_end());

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;

        assert(child.node > held.node);

        if (child.token_start() < assigned) return child.name_position();
    }

    return null;
}

fn odin_declared_value(held: odin.View) ?odin.View {
    assert(held.node < held.tree.count());

    if (held.as_declaration()) |declaration| return declaration.value();

    const assigned = held.token_first(.colon_equal) orelse return null;

    assert(assigned >= held.token_start());
    assert(assigned < held.token_end());

    return child_starting_after(held, assigned);
}

fn odin_default(parameter: odin.View) ?View {
    assert(parameter.node < parameter.tree.count());

    const equal = parameter.token_first(.colon_equal) orelse
        parameter.token_first(.equal) orelse return null;

    assert(equal >= parameter.token_start());
    assert(equal < parameter.token_end());

    return wrap_optional(.odin, child_starting_after(parameter, equal));
}

fn odin_field_name(held: odin.View) ?u32 {
    assert(held.node < held.tree.count());

    const field = held.as_field() orelse return null;
    var names = field.names();
    const identifier = names.next() orelse return null;

    assert(identifier.node > held.node);
    assert(identifier.tree == held.tree);

    return identifier.name_position();
}

fn odin_function_name(held: odin.View) ?u32 {
    assert(held.node < held.tree.count());

    if (held.kind() == .procedure) {
        const above = held.parent() orelse return null;
        const identifier = above.child_first_of(.identifier_node) orelse return null;

        assert(above.node < held.node);
        assert(identifier.kind() == .identifier_node);

        return identifier.name_position();
    }

    const function = held.as_function() orelse return null;
    return function.name_token();
}

fn odin_is_declaration(held: odin.View) bool {
    assert(held.node < held.tree.count());

    if (held.as_declaration() != null) {
        if (held.kind() != .import_declaration) return true;
    }

    if (held.kind() != .assignment_statement) return false;

    assert(held.kind() == .assignment_statement);

    assert(held.node < held.tree.count());

    return held.token_first(.colon_equal) != null;
}

fn odin_names_close(parameter: odin.View) u32 {
    assert(parameter.kind() == .parameter or parameter.kind() == .default_parameter);

    const close = parameter.token_first(.colon) orelse
        parameter.token_first(.colon_equal) orelse return parameter.token_end();

    assert(close > parameter.token_start());
    assert(close < parameter.token_end());

    return close;
}

fn odin_parameters(held: odin.View) ParametersInner {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return .empty;
    const parameters = function.parameters() orelse return .empty;

    assert(parameters.node > held.node);
    assert(parameters.tree == held.tree);

    return .{ .odin = .{ .names = null, .parameters = parameters.children() } };
}

fn odin_parameter_next(state: *OdinParameters) ?View.Parameter {
    for (0..parameter_count_max) |_| {
        if (state.names) |*names| {
            if (names.children.next()) |identifier| {
                assert(identifier.node > names.owner.node);

                if (identifier.token_start() < names.close) {
                    return odin_parameter(names.owner, identifier.name_position(), true);
                }
            }

            state.names = null;
        }

        const parameter = state.parameters.next() orelse return null;

        assert(parameter.node < parameter.tree.count());

        switch (parameter.kind()) {
            .default_parameter, .parameter => {},
            else => continue,
        }

        if (parameter.child_first_of(.identifier_node) == null) {
            const name_none: ?u32 = null;

            return odin_parameter(parameter, name_none, false);
        }

        state.names = .{
            .children = parameter.children_of(.identifier_node),
            .close = odin_names_close(parameter),
            .owner = parameter,
        };
    }

    return null;
}

fn odin_spread_call(held: odin.View) ?odin.View {
    assert(held.node < held.tree.count());

    const spread = held.parent() orelse return null;
    if (spread.kind() != .variadic_expression) return null;

    const call = spread.parent() orelse return null;
    if (call.kind() != .call_expression) return null;

    assert(spread.node > call.node);
    assert(held.node > spread.node);

    return call;
}

fn odin_parameter(parameter: odin.View, name: ?u32, named: bool) View.Parameter {
    assert(parameter.kind() == .parameter or parameter.kind() == .default_parameter);

    const typed = parameter.child_first_of(.type);
    const type_of = wrap_optional(.odin, typed);
    const node = wrap(.odin, parameter);
    const variadic = if (typed) |held| held.child_first_of(.variadic_type) != null else false;

    if (!named) assert(name == null);

    return .{
        .default = if (named) odin_default(parameter) else null,
        .group = node.index(),
        .name = name,
        .node = node,
        .span = node.span(),
        .type_of = type_of,
        .type_span = if (type_of) |held| held.span() else null,
        .variadic = variadic,
    };
}

fn odin_receiver(held: odin.View) ?odin.View {
    assert(held.node < held.tree.count());

    if (held.kind() == .selector_call_expression) return held.child_first();

    const above = held.parent() orelse return null;

    assert(above.node < held.node);
    assert(above.tree == held.tree);

    if (above.kind() != .member_expression) return null;
    return above.child_first();
}

fn python_call_name(held: python.View) ?u32 {
    assert(held.index() < held.node_count());

    const call = held.as_call() orelse return null;
    const raw_callee = call.callee() orelse return null;
    const callee = raw_callee.unwrap_parenthesized();

    assert(callee.node > held.node);

    switch (callee.kind()) {
        .name_node => return callee.token_first(.identifier),
        .attribute => {
            var found = callee.positions_of(.identifier);
            var last: ?u32 = null;

            for (0..child_count_max) |_| {
                last = found.next() orelse break;
            }

            if (last) |position| assert(position < callee.token_end());

            return last;
        },
        else => return null,
    }
}

fn python_clauses(held: python.View) View.Clauses {
    assert(held.index() < held.node_count());

    const children = held.children();

    assert(children.remaining < held.node_count());

    return .{ .inner = .{ .python = children }, .remaining = children.remaining };
}

fn python_clause_next(children: *python.Children) ?python.View {
    assert(children.remaining <= children.tree.count());
    assert(children.kind == null);

    for (0..children.tree.count()) |_| {
        const held = children.next() orelse return null;

        switch (held.kind()) {
            .else_clause, .except_handler, .finally_clause, .match_case => return held,
            else => {},
        }
    }

    return null;
}

fn python_class_children(held: python.View) python.Children {
    assert(held.index() < held.node_count());

    const class = held.as_class() orelse return empty_of(held);
    const found = class.body() orelse return empty_of(held);

    assert(found.node > held.node);
    assert(found.tree == held.tree);

    return found.children();
}

fn python_declared_name(held: python.View) ?u32 {
    assert(held.index() < held.node_count());

    const assign = held.as_assign() orelse return null;
    var targets = assign.targets();
    const first = targets.next() orelse return null;
    const target = first.unwrap_parenthesized();

    assert(target.node >= first.node);
    assert(target.node > held.node);

    if (target.kind() != .name_node) return null;

    return target.token_first(.identifier);
}

fn python_function_body(held: python.View) ?python.View {
    assert(held.index() < held.node_count());

    if (held.as_function()) |function| {
        if (function.body()) |found| return found;
    }

    if (held.kind() != .lambda) return null;

    const found = held.children();
    const last = found.last() orelse return null;

    assert(last.node > held.node);

    assert(held.kind() == .lambda);

    return last;
}

fn python_import_segments(held: python.View, out: *ArrayType(Span)) error{Truncated}!void {
    assert(held.index() < held.node_count());

    const import = held.as_import() orelse return;

    assert(out.count() == 0);

    if (held.kind() == .import_from) return import.module_segments(out);

    var aliases = import.aliases();
    const alias = aliases.next() orelse return;

    assert(alias.view.node > held.node);

    return alias.name_segments(out);
}

fn python_literal(held: python.View) View.Literal {
    assert(held.index() < held.node_count());

    const constant = held.as_constant() orelse return .other;

    const class: View.Literal = switch (constant.literal_class()) {
        .boolean => .boolean,
        .bytes => .bytes,
        .ellipsis => .other,
        .none => .nil,
        .number => .number,
        .text => .text,
    };

    assert(class != .regex);
    assert(class != .template);

    return class;
}

fn python_names(held: python.View) View.Names {
    assert(held.index() < held.node_count());

    const assign = held.as_assign() orelse {
        return .{ .children = wrap(.python, held).children_of(.name) };
    };

    const remaining = held.node_count() - held.index() - 1;

    assert(remaining < held.node_count());

    return .{
        .python = .{
            .current = null,
            .remaining = remaining,
            .root = held.node,
            .targets = assign.targets(),
            .view = held,
        },
    };
}

fn python_names_advance(view: python.View, step: PythonNamesStep) ?u32 {
    assert(step.root < view.tree.count());
    assert(step.node >= step.root);
    assert(step.node < view.tree.count());

    if (step.descend) {
        if (view.tree.child_first_of(step.node)) |child| {
            assert(child > step.node);

            return child;
        }
    }

    var cursor = step.node;

    for (0..view.tree.count()) |_| {
        if (cursor == step.root) return null;

        if (view.tree.sibling_next_of(cursor)) |sibling| {
            assert(sibling > step.node);

            return sibling;
        }

        cursor = view.tree.parent_of(cursor) orelse return null;

        assert(cursor >= step.root);
    }

    return null;
}

fn python_names_next(state: *PythonNames) ?u32 {
    assert(state.view.index() < state.view.node_count());
    assert(state.remaining <= state.view.node_count());

    const limit = state.view.node_count();

    for (0..limit) |_| {
        const node = state.current orelse next_target: {
            const target = state.targets.next() orelse {
                state.remaining = 0;

                return null;
            };

            state.root = target.node;

            break :next_target target.node;
        };

        const held = state.view.at(node);

        const descend = switch (held.kind()) {
            .list, .parenthesized, .starred, .tuple => true,
            else => false,
        };

        state.current = python_names_advance(state.view, .{
            .descend = descend,
            .node = node,
            .root = state.root,
        });

        if (held.kind() == .name_node) {
            if (held.token_first(.identifier)) |position| {
                assert(state.remaining > 0);

                state.remaining -= 1;

                return position;
            }
        }
    }

    state.remaining = 0;

    return null;
}

fn python_spread_call(held: python.View) ?python.View {
    assert(held.index() < held.node_count());

    const spread = held.parent() orelse return null;
    const call = spread.parent() orelse return null;
    if (call.kind() != .call) return null;

    assert(held.node > spread.node);
    assert(spread.node > call.node);

    switch (spread.kind()) {
        .starred => return call,
        .keyword => {
            if (spread.token_kind(spread.token_start()) != .star_star) return null;
            return call;
        },
        else => return null,
    }
}

fn python_variadic(held: python.View) bool {
    assert(held.kind() == .arg);

    var position = held.token_start();

    for (0..position) |_| {
        position -= 1;

        const kind = held.token_kind(position);
        if (kind.is_trivia()) continue;
        return kind == .star or kind == .star_star;
    }

    return false;
}

fn python_parameter(held: python.View) View.Parameter {
    assert(held.kind() == .arg);

    const argument = held.as_argument();
    const node = wrap(.python, held);
    const annotation = if (argument) |found| found.annotation() else null;
    const type_of = wrap_optional(.python, annotation);
    const default = if (argument) |found| found.default() else null;

    if (type_of) |found| assert(found.index() > node.index());

    return .{
        .default = wrap_optional(.python, default),
        .group = node.index(),
        .name = if (argument) |found| found.name_token() else null,
        .node = node,
        .span = node.span(),
        .type_of = type_of,
        .type_span = if (type_of) |found| found.span() else null,
        .variadic = python_variadic(held),
    };
}

fn python_lambda_parameters(held: python.View) ?Span {
    assert(held.index() < held.node_count());
    assert(held.kind() == .lambda);

    var keywords = held.positions_of(.lambda_keyword);
    var colons = held.positions_of(.colon);
    const keyword = keywords.next() orelse return null;
    const colon = colons.next() orelse return null;
    var first: ?u32 = null;
    var last: ?u32 = null;

    assert(keyword < colon);

    for (keyword + 1..colon) |position| {
        const kind = held.token_kind(@intCast(position));
        if (kind.is_trivia()) continue;

        if (first == null) first = @intCast(position);

        last = @intCast(position);
    }

    const start = held.token_at(first orelse return null);
    const end = held.token_at(last.?);

    assert(end.end() >= start.offset);

    return .{ .length = end.end() - start.offset, .offset = start.offset };
}

fn python_parameters(held: python.View) ParametersInner {
    assert(held.index() < held.node_count());

    if (held.kind() == .lambda) return .{ .python = held.children_of(.arg) };

    const arguments = held.child_first_of(.arguments) orelse return .empty;

    assert(arguments.node > held.node);
    assert(arguments.kind() == .arguments);

    return .{ .python = arguments.children_of(.arg) };
}

fn python_receiver(held: python.View) ?python.View {
    assert(held.index() < held.node_count());

    const call = held.as_call() orelse return null;
    const raw_callee = call.callee() orelse return null;
    const callee = raw_callee.unwrap_parenthesized();

    assert(callee.node > held.node);

    if (callee.kind() != .attribute) return null;

    assert(callee.kind() == .attribute);

    return callee.child_first();
}

fn rust_arguments(held: rust.View) rust.Children {
    assert(held.node < held.tree.count());

    if (held.kind() != .expr_macro) {
        if (held.as_call()) |call| return call.arguments();
    }

    const found = rust_macro(held) orelse return skip_first(held.children(), 1);

    assert(found.kind() == .macro);
    assert(found.node >= held.node);

    return found.children();
}

fn rust_call_name(held: rust.View) ?u32 {
    assert(held.node < held.tree.count());

    if (held.as_call()) |call| return call.name_token();

    const found = rust_macro(held) orelse return null;
    const path = found.child_first_of(.path) orelse return null;
    const segment = path.children_of(.path_segment).last() orelse return null;
    const name = segment.child_first_of(.ident) orelse return null;

    assert(path.node > found.node);
    assert(name.node > segment.node);

    return position_first(name);
}

fn rust_callee(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    if (held.as_call()) |call| return call.callee();

    const found = rust_macro(held) orelse return null;
    const path = found.child_first_of(.path) orelse return null;

    assert(found.kind() == .macro);
    assert(path.node > found.node);

    return path;
}

fn rust_declared(held: rust.View) rust.View {
    assert(held.node < held.tree.count());

    const local = held.as_local() orelse return held;
    var declared = local.target() orelse return held;

    assert(declared.node > held.node);
    assert(declared.tree == held.tree);

    for (0..frame_depth_max) |_| {
        switch (declared.kind()) {
            .pat_paren, .pat_type => declared = declared.child_first() orelse return declared,
            else => return declared,
        }
    }

    return declared;
}

fn rust_declared_name(held: rust.View) ?u32 {
    assert(held.node < held.tree.count());

    const declared = rust_declared(held);

    assert(declared.node >= held.node);

    switch (declared.kind()) {
        .foreign_item_static,
        .ident,
        .impl_item_const,
        .item_const,
        .item_static,
        .pat_ident,
        .trait_item_const,
        => {},
        else => return null,
    }

    var names = rust_names(declared);

    assert(names == .positions or names == .rust);

    return names.next();
}

fn rust_declared_type(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    if (held.as_local()) |local| {
        const target = local.target() orelse return null;
        if (target.kind() != .pat_type) return null;
        return target.child_at(1);
    }

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.kind().is_type()) return child;
    }

    assert(found.current == null);

    return null;
}

fn rust_declared_value(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    if (held.as_local()) |local| {
        if (local.value()) |found| return found;
    }

    switch (held.kind()) {
        .item_const, .item_static => {},
        else => return null,
    }

    const equal = held.token_first(.equal) orelse return null;

    assert(equal >= held.token_start());
    assert(equal < held.token_end());

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.token_start() < equal) continue;
        if (child.kind() != .attribute) return child;
    }

    return null;
}

fn rust_fields(held: rust.View) rust.Children {
    assert(held.node < held.tree.count());

    const found = rust_fields_of(held) orelse return held.children_of(.variant);

    assert(found.node > held.node);
    assert(found.tree == held.tree);

    return found.children();
}

fn rust_fields_of(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;

        switch (child.kind()) {
            .fields_named, .fields_unnamed => {
                assert(child.node > held.node);

                return child;
            },
            else => {},
        }
    }

    return null;
}

fn rust_is_mutable(held: rust.View) bool {
    assert(held.node < held.tree.count());

    if (held.kind() == .item_static) {
        if (held.token_first(.mut_keyword) != null) return true;
    }

    if (held.as_local() == null) return false;

    const declared = rust_declared(held);

    assert(declared.node >= held.node);

    assert(held.kind() == .local);

    return declared.token_first(.mut_keyword) != null;
}

fn rust_is_public(held: rust.View) bool {
    if (held.token_first(.pub_keyword) != null) return true;

    assert(held.node < held.tree.count());
    assert(held.tokens.len == held.raw.len);

    return held.child_first_of(.vis_restricted) != null;
}

fn rust_macro(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    if (held.kind() == .macro) return held;

    const found = held.child_first_of(.macro) orelse return null;

    assert(found.node > held.node);
    assert(found.kind() == .macro);

    return found;
}

fn rust_name_of(held: rust.View) ?u32 {
    assert(held.node < held.tree.count());

    const name = switch (held.kind()) {
        .ident => held,
        .pat_ident => held.child_first_of(.ident) orelse return null,
        else => return null,
    };

    assert(name.kind() == .ident);
    assert(name.node >= held.node);

    return position_first(name);
}

fn rust_names(declared: rust.View) View.Names {
    assert(declared.node < declared.tree.count());

    if (declared.kind() != .pat_ident) return .{ .rust = declared.children() };

    const name = declared.child_first_of(.ident) orelse declared;

    assert(name.node >= declared.node);

    assert(declared.kind() == .pat_ident);

    return .{ .positions = .of(.{ .rust = name.positions() }, false) };
}

fn rust_closure_parameters(held: rust.View) ?Span {
    assert(held.node < held.tree.count());
    assert(held.kind() == .expr_closure);

    const function = held.as_function() orelse return null;
    const bars = function.closure_bars() orelse return null;
    const first = held.token_at(bars.open);
    const last = held.token_at(bars.close);

    assert(bars.open <= bars.close);
    assert(last.end() >= first.offset);

    return .{ .length = last.end() - first.offset, .offset = first.offset };
}

fn rust_closure_holds(child: View) bool {
    assert(child == .rust);

    if (is_last_child(child)) return false;

    const before = significant_before(child, child.token_start()) orelse return false;
    return child.rust.token_kind(before) != .r_arrow;
}

fn rust_signature_holds(child: View) bool {
    assert(child == .rust);

    const before = significant_before(child, child.token_start()) orelse return false;

    return switch (child.rust.token_kind(before)) {
        .comma, .paren_open => true,
        else => false,
    };
}

fn rust_parameters(held: rust.View) ParametersInner {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return .empty;

    assert(function.view.node == held.node);

    return .{ .rust = function.parameters() };
}

fn rust_parameter_next(matching: *rust.Matching) ?View.Parameter {
    assert(matching.remaining <= matching.children.tree.count());

    const held = matching.next() orelse return null;

    assert(held.node < held.tree.count());
    assert(held.tokens.len == held.raw.len);

    return switch (held.kind()) {
        .pat_type => rust_parameter(held),
        .receiver => rust_receiver_parameter(held),
        else => rust_untyped_parameter(held),
    };
}

fn rust_untyped_parameter(held: rust.View) View.Parameter {
    assert(held.node < held.tree.count());
    assert(held.kind() != .pat_type);
    assert(held.kind() != .receiver);

    const node = wrap(.rust, held);

    return .{
        .default = null,
        .group = held.node,
        .name = rust_pattern_name(held),
        .node = node,
        .span = node.span(),
        .type_of = null,
        .type_span = null,
        .variadic = false,
    };
}

fn rust_parameter(held: rust.View) View.Parameter {
    assert(held.node < held.tree.count());

    const pattern = rust_pattern(held);
    const node = wrap(.rust, held);
    const whole = node.span();
    const offset = if (pattern) |found| found.span().offset else whole.offset;
    const type_of = wrap_optional(.rust, rust_type_child(held));

    assert(offset >= whole.offset);
    assert(offset <= whole.end());

    return .{
        .default = null,
        .group = held.node,
        .name = rust_pattern_name(pattern),
        .node = node,
        .span = .{ .length = whole.end() - offset, .offset = offset },
        .type_of = type_of,
        .type_span = if (type_of) |found| found.span() else null,
        .variadic = false,
    };
}

fn rust_pattern(held: rust.View) ?rust.View {
    assert(held.kind() == .pat_type);

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.kind() == .attribute) continue;

        assert(child.node > held.node);

        return child;
    }

    return null;
}

fn rust_pattern_name(pattern: ?rust.View) ?u32 {
    if (pattern == null) return null;

    const candidate = pattern.?;

    assert(candidate.node < candidate.tree.count());

    if (candidate.kind() != .pat_ident) return null;

    const ident = candidate.child_first_of(.ident) orelse return null;

    assert(ident.node > candidate.node);
    assert(ident.kind() == .ident);

    return position_first(ident);
}

fn rust_receiver_parameter(held: rust.View) View.Parameter {
    assert(held.kind() == .receiver);

    const node = wrap(.rust, held);
    var name: ?u32 = null;
    var position = held.token_end();

    for (0..held.tokens.len + 1) |_| {
        if (position <= held.token_start()) break;

        position -= 1;

        switch (held.token_kind(position)) {
            .ident, .self_lower => {
                name = position;

                break;
            },
            else => {},
        }
    }

    if (name) |found| assert(found < held.token_end());

    return .{
        .default = null,
        .group = node.index(),
        .name = name,
        .node = node,
        .span = node.span(),
        .type_of = null,
        .type_span = null,
        .variadic = false,
    };
}

fn rust_receiver(held: rust.View) ?rust.View {
    if (held.kind() != .expr_method_call) return null;

    const found = held.child_first() orelse return null;

    assert(found.node > held.node);
    assert(found.tree == held.tree);

    return found;
}

fn rust_receiver_of(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return null;
    const signature = function.signature() orelse return null;
    const found = signature.child_first_of(.receiver) orelse return null;

    assert(found.node > signature.node);
    assert(signature.node > held.node);

    return found;
}

fn rust_returns(held: rust.View) ?rust.View {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return null;
    const closure = held.kind() == .expr_closure;
    const holder = if (closure) held else function.signature() orelse return null;
    const arrow = holder.token_first(.r_arrow) orelse return null;
    var found = holder.children();

    assert(arrow < holder.token_end());

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;

        assert(child.node > holder.node);

        if (child.token_start() <= arrow) continue;
        if (closure) {
            if (!child.kind().is_type()) return null;
        }

        return child;
    }

    return null;
}

fn rust_literal(held: rust.View) View.Literal {
    assert(held.node < held.tree.count());

    const constant = held.as_constant() orelse return .other;

    const class: View.Literal = switch (constant.literal_class()) {
        .boolean => .boolean,
        .byte, .character => .character,
        .byte_string, .c_string => .bytes,
        .float, .integer => .number,
        .text => .text,
    };

    assert(class != .other);
    assert(class != .nil);

    return class;
}

fn rust_type_child(held: rust.View) ?rust.View {
    assert(held.kind() == .pat_type);

    var found = held.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.kind().category() != .type) continue;

        assert(child.node > held.node);

        return child;
    }

    return null;
}

fn rust_use_glob(held: rust.View) bool {
    assert(held.node < held.tree.count());

    var pending: [segment_count_max]u32 = undefined;
    var pending_count: u32 = 1;

    pending[0] = held.node;

    for (0..child_count_max) |_| {
        if (pending_count == 0) break;

        pending_count -= 1;

        const current = held.at(pending[pending_count]);
        if (current.kind() == .use_glob) return true;

        var found = current.children();

        for (0..child_count_max) |_| {
            if (pending_count >= segment_count_max) break;

            const child = found.next() orelse break;

            pending[pending_count] = child.node;
            pending_count += 1;
        }

        assert(pending_count <= segment_count_max);
    }

    assert(pending_count <= segment_count_max);

    return false;
}

fn rust_use_segments(held: rust.View, out: *ArrayType(Span)) error{Truncated}!void {
    assert(held.node < held.tree.count());

    const use = held.as_use() orelse return;
    var current = use.tree() orelse return;

    assert(out.count() == 0);

    for (0..segment_count_max) |_| {
        switch (current.kind()) {
            .use_name, .use_path, .use_rename => {},
            else => return,
        }

        const name = current.child_first_of(.ident) orelse return;

        try segment_push(out, name.span());

        assert(out.count() <= segment_count_max);

        current = rust_use_next(current) orelse return;
    }
}

fn rust_use_next(current: rust.View) ?rust.View {
    assert(current.node < current.tree.count());

    var found = current.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.kind() == .ident) continue;

        assert(child.node > current.node);

        return child;
    }

    return null;
}

fn zig_clauses(held: zig.View) View.Clauses {
    assert(held.node < held.tree.count());

    const statement = held.as_statement() orelse return .{ .inner = .empty, .remaining = 0 };

    assert(statement.view.node == held.node);

    switch (held.kind()) {
        .@"for", .@"if", .@"while" => {
            const branch = wrap_optional(.zig, statement.else_branch());

            return .{ .inner = .{ .single = branch }, .remaining = @intFromBool(branch != null) };
        },
        .@"switch" => {
            const cases = held.children_of(.switch_case);

            return .{ .inner = .{ .zig_cases = cases }, .remaining = cases.remaining };
        },
        .block, .@"defer", .@"errdefer", .test_decl => return .{ .inner = .empty, .remaining = 0 },
        else => unreachable,
    }
}

fn zig_container_name(held: zig.View) ?u32 {
    assert(held.node < held.tree.count());

    const above = held.parent() orelse return null;
    const declaration = above.as_declaration() orelse return null;

    assert(above.node < held.node);
    assert(above.kind() == .var_decl);

    return declaration.name_token();
}

fn zig_is_standalone_proto(held: zig.View) bool {
    assert(held.node < held.tree.count());

    if (held.kind() != .fn_proto) return false;

    const above = held.parent() orelse return true;

    assert(above.node < held.node);

    return above.kind() != .fn_decl;
}

fn zig_prototype_holds(child: View) bool {
    assert(child == .zig);

    const before = significant_before(child, child.token_start()) orelse return false;

    switch (child.zig.token_kind(before)) {
        .colon, .comma, .comptime_keyword, .noalias_keyword => return true,
        .paren_open => {},
        else => return false,
    }

    const opener = significant_before(child, before) orelse return false;

    return switch (child.zig.token_kind(opener)) {
        .addrspace_keyword, .align_keyword, .callconv_keyword, .linksection_keyword => false,
        else => true,
    };
}

fn zig_receiver(held: zig.View) ?zig.View {
    assert(held.node < held.tree.count());

    const call = held.as_call() orelse return null;
    const callee = call.callee() orelse return null;

    assert(callee.node > held.node);

    if (callee.kind() != .field_access) return null;

    assert(callee.kind() == .field_access);

    return callee.child_first();
}

fn zig_parameters(held: zig.View) ParametersInner {
    assert(held.node < held.tree.count());

    const function = held.as_function() orelse return .empty;
    const prototype = function.prototype() orelse return .empty;
    const open = prototype.token_first(.paren_open) orelse return .empty;
    const close = prototype.token_first(.paren_close) orelse prototype.token_end();

    assert(prototype.node >= held.node);
    assert(open < close);

    return .{ .zig = .{ .close = close, .cursor = open + 1, .prototype = prototype } };
}

fn zig_parameter_next(state: *ZigParameters) ?View.Parameter {
    if (state.cursor >= state.close) return null;

    const prototype = state.prototype;
    const start = state.cursor;
    const end = zig_parameter_end(prototype, .{ .end = state.close, .start = start });

    state.cursor = end +| 1;

    assert(start <= end);
    assert(end <= state.close);

    const range: TokenRange = .{ .end = end, .start = start };
    if (!zig_has_parameter_token(prototype, range)) return null;

    const name = zig_parameter_name(prototype, range);
    const type_of = zig_parameter_type(prototype, range);
    const type_span = if (type_of) |held| held.span() else zig_anytype_span(prototype, range);
    const node = if (type_of) |held| wrap(.zig, held) else wrap(.zig, prototype);
    const variadic = zig_parameter_is_variadic(prototype, range);

    return .{
        .default = null,
        .group = name orelse start,
        .name = name,
        .node = node,
        .span = zig_parameter_span(prototype, name, type_span),
        .type_of = if (type_of) |held| wrap(.zig, held) else null,
        .type_span = type_span,
        .variadic = variadic,
    };
}

fn zig_has_parameter_token(prototype: zig.View, range: TokenRange) bool {
    assert(range.start <= range.end);
    assert(range.end <= prototype.raw.len);

    for (range.start..range.end) |position| {
        if (!prototype.token_kind(@intCast(position)).is_trivia()) return true;
    }

    return false;
}

fn zig_parameter_is_variadic(prototype: zig.View, range: TokenRange) bool {
    assert(prototype.node < prototype.tree.count());
    assert(range.start <= range.end);

    var found = prototype.positions_of(.dot_dot_dot);

    for (0..prototype.tokens.len + 1) |_| {
        const position = found.next() orelse return false;
        if (position < range.start) continue;
        if (position >= range.end) return false;

        assert(prototype.token_kind(position) == .dot_dot_dot);

        return true;
    }

    return false;
}

fn zig_anytype_span(prototype: zig.View, range: TokenRange) ?Span {
    assert(range.start <= range.end);
    assert(range.end <= prototype.tokens.len);

    for (range.start..range.end) |position| {
        switch (prototype.token_kind(@intCast(position))) {
            .anytype_keyword, .dot_dot_dot => {
                return prototype.token_at(@intCast(position)).span();
            },
            else => {},
        }
    }

    return null;
}

fn zig_parameter_end(prototype: zig.View, range: TokenRange) u32 {
    assert(prototype.node < prototype.tree.count());
    assert(range.start < range.end);

    var found = prototype.positions();

    for (0..prototype.tokens.len + 1) |_| {
        const position = found.next() orelse break;
        if (position <= range.start) continue;
        if (position >= range.end) break;

        if (prototype.token_kind(position) == .comma) {
            assert(position > range.start);

            return position;
        }
    }

    return range.end;
}

fn zig_parameter_name(prototype: zig.View, range: TokenRange) ?u32 {
    assert(prototype.node < prototype.tree.count());
    assert(range.start <= range.end);

    var found = prototype.positions();
    var name: ?u32 = null;

    for (0..prototype.tokens.len + 1) |_| {
        const position = found.next() orelse break;
        if (position < range.start) continue;
        if (position >= range.end) continue;
        if (prototype.token_kind(position) != .identifier) continue;
        if (position + 1 >= prototype.raw.len) continue;

        if (prototype.token_kind(position + 1) == .colon) name = position;
    }

    if (name) |position| assert(position >= range.start);

    return name;
}

fn zig_parameter_span(prototype: zig.View, name: ?u32, type_span: ?Span) Span {
    assert(prototype.node < prototype.tree.count());
    if (name) |held| assert(held < std.math.maxInt(u32));
    if (type_span) |held| assert(held.length <= std.math.maxInt(u32) - held.offset);

    const start: Span = if (name) |position|
        prototype.token_at(position).span()
    else
        type_span orelse wrap(.zig, prototype).span();

    const tail = if (type_span) |held| held.end() else start.end();
    const end = @max(tail, start.end());

    assert(end >= start.offset);
    assert(end >= start.end());

    return .{ .length = end - start.offset, .offset = start.offset };
}

fn zig_parameter_type(prototype: zig.View, range: TokenRange) ?zig.View {
    assert(prototype.node < prototype.tree.count());
    assert(range.start <= range.end);

    var found = prototype.children();

    for (0..child_count_max) |_| {
        const child = found.next() orelse return null;
        if (child.token_start() < range.start) continue;
        if (child.token_start() >= range.end) continue;

        assert(child.node > prototype.node);

        return child;
    }

    return null;
}

fn zig_returns_span(prototype: zig.View, range: TokenRange, span: Span) Span {
    assert(prototype.node < prototype.tree.count());
    assert(range.start < range.end);
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    var found = prototype.positions();
    var widened = span;

    for (0..prototype.tokens.len + 1) |_| {
        const position = found.next() orelse break;
        if (position <= range.start) continue;
        if (position >= range.end) continue;

        switch (prototype.token_kind(position)) {
            .bang, .question => {},
            else => continue,
        }

        const token = prototype.token_at(position);

        if (token.offset < widened.offset) {
            widened = .{ .length = widened.end() - token.offset, .offset = token.offset };
        }
    }

    assert(widened.end() == span.end());
    assert(widened.offset <= span.offset);

    return widened;
}

test View {
    const gpa = std.testing.allocator;
    const fronts = try gpa.create(Fronts);
    defer gpa.destroy(fronts);

    try fronts.init(gpa, &capacity_test, .initOne(.python), &.{});
    defer fronts.deinit(gpa);

    const source = "def greet(name, punctuation='!'):\n    return name + punctuation\n";
    const front = try fronts.parse(.of(.python), source);
    const node = front.nodes_of(.function)[0];
    const function = front.view(node).?.as_function().?;
    var parameters = function.parameters();

    try std.testing.expectEqual(View.Category.function, front.view(node).?.category());
    try std.testing.expectEqual(2, parameters.count());

    const first = parameters.next().?;

    try std.testing.expectEqualStrings("name", front.tokens()[first.name.?].text(source));
}

const capacity_test: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 12,
    .node_count_max = 1 << 10,
    .semantic = null,
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 10,
};
