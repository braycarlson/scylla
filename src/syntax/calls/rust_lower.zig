const std = @import("std");
const assert = std.debug.assert;
const Bounds = @import("rust_bound.zig").Bounds;
const Inference = @import("rust_infer.zig").Inference;
const Kind = rust_type.Kind;
const Primitive = rust_name.Primitive;
const RustView = @import("../rust.zig").View;
const Segments = rust_name.Segments;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_library = @import("rust_library.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const scan = @import("../../text.zig").scan;

pub const Collected = struct {
    count: u32 = 0,
    list: [collected_max]Type = undefined,

    pub fn push(collected: *Collected, held: Type) void {
        assert(collected.count <= collected_max);
        assert(collected.list.len == collected_max);

        if (collected.count == collected_max) return;

        collected.list[collected.count] = held;
        collected.count += 1;
    }

    pub fn slice(collected: *const Collected) []const Type {
        assert(collected.count <= collected_max);
        assert(collected.list.len == collected_max);

        return collected.list[0..collected.count];
    }
};

pub const Job = struct {
    node: u32,
    scope: u32,
    variable: Type,
};

pub const Letters = struct {
    itself: Type = .unknown,
    list: [letters_max]Type = @splat(.unknown),

    pub fn at(letters: *Letters, inference: *Inference, letter: u8) Type {
        assert(std.ascii.isUpper(letter));
        assert(letters.list.len == letters_max);

        const slot = &letters.list[letter - 'A'];
        if (slot.* == .unknown) slot.* = inference.fresh();
        return slot.*;
    }

    pub fn of(inference: *const Inference, held: Type, parameters: []const u8) Letters {
        assert(parameters.len <= letters_max);
        assert(held != .unknown);

        var letters: Letters = .{ .itself = held };

        for (parameters, 0..) |letter, index| {
            letters.set(letter, inference.types().part_at(held, @intCast(index)));
        }

        return letters;
    }

    pub fn set(letters: *Letters, letter: u8, held: Type) void {
        assert(std.ascii.isUpper(letter));
        assert(letters.list.len == letters_max);

        letters.list[letter - 'A'] = held;
    }
};

pub const Opening = struct {
    arguments: ?[]const Type = null,
    itself: Type = .unknown,
    node: u32,
    outer: u32 = 0,
};

pub const Parameters = struct {
    children: Children,

    const Children = @TypeOf(@as(RustView, undefined).children());

    pub fn next(parameters: *Parameters) ?RustView {
        assert(child_count_max > 0);

        for (0..child_count_max) |_| {
            const child = parameters.children.next() orelse return null;

            switch (child.kind()) {
                .const_param, .type_param => return child,
                else => {},
            }
        }

        return null;
    }

    pub fn of(generics: RustView) Parameters {
        assert(generics.kind() == .generics);
        assert(generics.index() > 0);

        return .{ .children = generics.children() };
    }
};

pub const Projection = enum(u8) {
    collect,
    each,
    named,
    owned,
    slot,
    target,

    fn of(name: []const u8) ?Projection {
        assert(name.len > 0);
        assert(@typeInfo(Projection).@"enum".field_names.len == 6);

        if (std.mem.eql(u8, name, "Collect")) return .collect;
        if (std.mem.eql(u8, name, "Each")) return .each;
        if (std.mem.eql(u8, name, "Owned")) return .owned;
        if (std.mem.eql(u8, name, "Slot")) return .slot;
        return if (std.mem.eql(u8, name, "Target")) .target else null;
    }
};

pub const Scope = struct {
    arguments: Type = .unknown,
    itself: Type = .unknown,
    node: u32 = 0,
    outer: u32 = 0,
};

const Stack = struct {
    count: u32 = 0,
    list: [stack_max]Entry = undefined,

    const Entry = union(enum) {
        angle,
        array,
        held: Type,
        round: bool,
        square,
    };

    fn push(stack: *Stack, entry: Entry) void {
        assert(stack.count < stack_max);
        assert(stack.list.len == stack_max);

        stack.list[stack.count] = entry;
        stack.count += 1;
    }

    fn take(stack: *Stack) Type {
        assert(stack.count > 0);
        assert(stack.count <= stack_max);

        stack.count -= 1;

        return stack.list[stack.count].held;
    }

    fn unwind(stack: *Stack, out: *Collected) Entry {
        assert(stack.count > 0);
        assert(out.count == 0);

        for (0..stack_max) |_| {
            stack.count -= 1;

            switch (stack.list[stack.count]) {
                .held => |held| out.push(held),
                else => |marker| return marker,
            }
        }

        unreachable;
    }
};

const Values = struct {
    base: u32,
    list: [lowered_nodes_max]Type,

    fn type_first(values: *const Values, view: RustView) Type {
        assert(view.index() >= values.base);
        assert(values.list.len == lowered_nodes_max);

        const child = type_child_of(view) orelse return .unknown;

        return values.of(child.index());
    }

    fn of(values: *const Values, node: u32) Type {
        assert(node >= values.base);
        assert(node - values.base < lowered_nodes_max);

        return values.list[node - values.base];
    }
};

pub const collected_max: u32 = 64;
pub const jobs_max: u32 = 256;
const constants_followed_max: u32 = 8;
const letters_max: u32 = 26;
const lowered_nodes_max: u32 = 1024;
const stack_max: u32 = 64;

const closure_traits = [_][]const u8{
    "AsyncFn",
    "AsyncFnMut",
    "AsyncFnOnce",
    "Fn",
    "FnMut",
    "FnOnce",
};

const iterator_traits = [_][]const u8{
    "DoubleEndedIterator",
    "ExactSizeIterator",
    "IntoIterator",
    "Iterator",
};

pub fn assigned_of(inference: *const Inference, segment: RustView, wanted: []const u8) ?RustView {
    assert(segment.kind() == .path_segment);
    assert(wanted.len > 0);

    var held = segment.children_of(.assoc_type);

    for (0..child_count_max) |_| {
        const child = held.next() orelse return null;
        const name = rust_name.name_of(child, .ident) orelse continue;
        if (std.mem.eql(u8, name.text(inference.front.source), wanted)) return child;
    }

    return null;
}

pub fn clause_of(view: RustView) ?RustView {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    if (view.child_first_of(.where_clause)) |clause| return clause;

    const signature = view.child_first_of(.signature) orelse return null;

    return signature.child_first_of(.where_clause);
}

pub fn constructor_of(inference: *Inference, options: struct { node: u32, scope: u32 }) Type {
    assert(options.node > 0);
    assert(options.scope < inference.storage.scopes.count());

    const view = inference.view_at(options.node);
    const built = inference.storage.scopes.get(options.scope).itself;
    const fields = view.child_first_of(.fields_unnamed) orelse return built;
    var inputs: Collected = .{};
    var held = fields.children_of(.field);

    for (0..collected_max) |_| {
        const field = held.next() orelse break;
        const spelled = type_child_of(field) orelse return .unknown;

        inputs.push(lowered(inference, .{ .node = spelled.index(), .scope = options.scope }));
    }

    if (held.next() != null) return .unknown;

    inputs.push(built);

    return inference.types().make(&.{ .kind = .callable }, inputs.slice());
}

pub fn default_of(parameter: RustView) ?RustView {
    assert(parameter.kind() == .const_param or parameter.kind() == .type_param);
    assert(parameter.index() > 0);

    if (parameter.kind() == .type_param) return type_child_of(parameter);

    const last = parameter.children().last() orelse return null;

    return if (last.kind().is_type()) null else last;
}

pub fn family_index(name: []const u8) ?u32 {
    assert(name.len > 0);
    assert(rust_library.families.len < std.math.maxInt(u16));

    const index = std.sort.binarySearch(
        rust_library.Family,
        &rust_library.families,
        name,
        family_order,
    ) orelse return null;

    assert(index < rust_library.families.len);

    return @intCast(index);
}

pub fn family_make(inference: *Inference, name: []const u8, arguments: []const Type) Type {
    assert(name.len > 0);
    assert(arguments.len <= collected_max);

    const index = family_index(name) orelse return .unknown;
    const wanted = rust_library.families[index].parameters.len;
    var parts: Collected = .{};

    for (0..wanted) |position| {
        parts.push(if (position < arguments.len) arguments[position] else inference.fresh());
    }

    return inference.types().make(&.{ .datum = index, .kind = .library }, parts.slice());
}

pub fn generics_open(
    inference: *Inference,
    generics: []const u8,
    arguments: []const Type,
    letters: *Letters,
) void {
    assert(generics.len <= std.math.maxInt(u16));
    assert(arguments.len <= collected_max);

    var parts = std.mem.splitSequence(u8, generics, " | ");

    for (0..letters_max) |index| {
        const part = parts.next() orelse break;
        const is_named = part.len > 0 and part[0] != '?';
        if (!is_named) continue;

        const given: Type = if (index < arguments.len) arguments[index] else .unknown;

        const template = std.mem.cutPrefix(u8, part[1..], " = ") orelse {
            if (given != .unknown) letters.set(part[0], given);
            continue;
        };

        const held = instance_of(inference, template, letters);

        if (given != .unknown) _ = rust_unify.unify(inference, .{ .from = held, .to = given });
        letters.set(part[0], if (given == .unknown) held else given);
    }
}

pub fn instance_of(inference: *Inference, text: []const u8, letters: *Letters) Type {
    assert(text.len > 0);
    assert(letters.list.len == letters_max);

    var held: Collected = .{};

    instances_of(inference, text, letters, &held);

    assert(held.count == 1);

    return held.list[0];
}

pub fn instances_of(
    inference: *Inference,
    text: []const u8,
    letters: *Letters,
    out: *Collected,
) void {
    assert(out.count == 0);
    assert(text.len <= std.math.maxInt(u16));

    var stack: Stack = .{};
    var end: u32 = @intCast(text.len);

    for (0..text.len) |_| {
        if (end == 0) break;

        end = instance_step(inference, text, end, letters, &stack);
    }

    assert(end == 0);

    for (0..stack.count) |_| out.push(stack.take());
}

pub fn is_argument(kind: @TypeOf(@as(RustView, undefined).kind())) bool {
    assert(kind.is_node() or kind.is_token());

    return switch (kind) {
        .expr_block, .expr_lit, .expr_macro, .expr_path => true,
        else => kind.is_type(),
    };
}

pub fn is_closure_bound(inference: *const Inference, bound: RustView) bool {
    assert(bound.kind() == .trait_bound);
    assert(closure_traits.len > 0);

    if (!is_special(inference, bound)) return false;

    const path = bound.child_first_of(.path) orelse return false;
    const segments = Segments.of(path) orelse return false;
    const name = segments.name_at(segments.count - 1) orelse return false;

    return scan.word_in(&closure_traits, name.text(inference.front.source));
}

pub fn is_exclusive_before(view: RustView, stop: u32) bool {
    assert(view.token_start() <= stop);
    assert(stop <= view.token_end());

    for (view.raw[view.token_start()..stop]) |kind| {
        if (kind == .mut_keyword) return true;
    }

    return false;
}

pub fn is_special(inference: *const Inference, bound: RustView) bool {
    const source = inference.front.source;

    assert(bound.kind() == .trait_bound);
    assert(source.len > 0);

    const path = bound.child_first_of(.path) orelse return false;
    const segments = Segments.of(path) orelse return false;
    const name = segments.name_at(segments.count - 1) orelse return false;
    const text = name.text(source);

    const is_named = std.mem.eql(u8, text, "Future") or
        scan.word_in(&closure_traits, text) or
        scan.word_in(&iterator_traits, text);
    if (!is_named) return false;
    if (rust_name.found_of(inference.front, path, .type).item == .declared) return false;
    if (scan.word_in(&closure_traits, text)) return true;

    const segment = segments.list[segments.count - 1];
    const wanted = if (std.mem.eql(u8, text, "Future")) "Output" else "Item";

    return assigned_of(inference, segment, wanted) != null;
}

pub fn itself_of(inference: *const Inference, scope: u32) Type {
    const scopes = &inference.storage.scopes;

    assert(scope < scopes.count());
    assert(scopes.count() > 0);

    var current = scope;

    for (0..scopes.count()) |_| {
        const held = scopes.get(current);
        if (held.itself != .unknown) return held.itself;
        if (current == 0) return .unknown;

        current = held.outer;
    }

    return .unknown;
}

pub fn letters_given(parameters: []const u8, arguments: *const Collected) Letters {
    assert(parameters.len <= letters_max);
    assert(arguments.count <= collected_max);

    var letters: Letters = .{};

    for (parameters, 0..) |letter, index| {
        if (index < arguments.count) letters.set(letter, arguments.list[index]);
    }

    return letters;
}

pub fn lowered(inference: *Inference, options: struct { node: u32, scope: u32 }) Type {
    assert(options.scope < inference.storage.scopes.count());
    assert(inference.storage.jobs.empty());
    assert(options.node > 0);

    const held = tree_lowered(inference, .{ .node = options.node, .scope = options.scope });

    jobs_run(inference);

    return held;
}

pub fn named(
    inference: *Inference,
    found: *const rust_name.Found,
    arguments: *const Collected,
) Type {
    assert(inference.storage.jobs.empty());
    assert(arguments.count <= collected_max);

    const held = named_lowered(inference, found, arguments, 0);

    jobs_run(inference);

    return held;
}

pub fn parameter_count_of(view: RustView) u32 {
    assert(view.index() < view.tree.count());

    const generics = parameters_of(view) orelse return 0;
    var parameters: Parameters = .of(generics);
    var count: u32 = 0;

    for (0..child_count_max) |_| {
        _ = parameters.next() orelse break;

        count += 1;
    }

    assert(count < view.tree.count());

    return count;
}

pub fn parameter_of(inference: *Inference, view: RustView, scope: u32) Type {
    assert(view.kind() == .const_param or view.kind() == .type_param);
    assert(scope < inference.storage.scopes.count());
    assert(inference.storage.jobs.empty());

    const held = parameter_lowered(inference, view, scope);

    jobs_run(inference);

    return held;
}

pub fn parameters_of(view: RustView) ?RustView {
    assert(view.index() > 0);
    assert(view.index() < view.tree.count());

    if (view.child_first_of(.generics)) |generics| return generics;

    const signature = view.child_first_of(.signature) orelse return null;

    return signature.child_first_of(.generics);
}

pub fn scope_open(inference: *Inference, opening: *const Opening) u32 {
    const storage = inference.storage;

    assert(opening.node > 0);
    assert(opening.outer < storage.scopes.count());

    if (storage.scopes.full()) {
        inference.types().truncated = true;
        return 0;
    }

    const view = inference.view_at(opening.node);
    const count = parameter_count_of(view);
    var arguments: Collected = .{};

    for (0..@min(count, collected_max)) |index| {
        const given: ?Type = if (opening.arguments) |held|
            if (index < held.len) held[index] else null
        else
            null;

        arguments.push(given orelse inference.fresh());
    }

    storage.scopes.push(.{
        .arguments = inference.types().make(&.{ .kind = .tuple }, arguments.slice()),
        .itself = opening.itself,
        .node = opening.node,
        .outer = opening.outer,
    });

    const scope = storage.scopes.count() - 1;

    assert(scope > opening.outer);

    return scope;
}

pub fn signature_instance(inference: *Inference, text: []const u8, letters: *Letters) Type {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u16));

    const signature = std.mem.cutPrefix(u8, text, "self: ") orelse text;
    const arrow = std.mem.find(u8, signature, "-> ");
    const inputs = std.mem.trimEnd(u8, signature[0 .. arrow orelse signature.len], " ");
    var parts: Collected = .{};

    if (inputs.len > 0) instances_of(inference, inputs, letters, &parts);

    const output = if (arrow) |start|
        instance_of(inference, signature[start + 3 ..], letters)
    else
        inference.types().make(&.{ .kind = .tuple }, &.{});

    parts.push(output);

    return inference.types().make(&.{ .kind = .callable }, parts.slice());
}

pub fn signature_of(inference: *Inference, options: struct { function: u32, scope: u32 }) Type {
    assert(options.scope < inference.storage.scopes.count());
    assert(options.function > 0);

    const view = inference.view_at(options.function);
    const signature = view.child_first_of(.signature) orelse return .unknown;
    var inputs: Collected = .{};
    var output: ?RustView = null;
    var held = signature.children();

    for (0..child_count_max) |_| {
        const child = held.next() orelse break;

        switch (child.kind()) {
            .pat_type, .receiver => {
                if (inputs.count + 1 >= collected_max) return .unknown;

                const spelled = type_last_of(child) orelse return .unknown;

                inputs.push(
                    lowered(inference, .{ .node = spelled.index(), .scope = options.scope }),
                );
            },
            else => |kind| if (kind.is_type()) {
                output = child;
            },
        }
    }

    const plain = if (output) |spelled|
        lowered(inference, .{ .node = spelled.index(), .scope = options.scope })
    else
        inference.types().make(&.{ .kind = .tuple }, &.{});
    const is_async = signature.token_first(.async_keyword) != null;

    inputs.push(if (is_async) inference.types().single(&.{ .kind = .future }, plain) else plain);

    return inference.types().make(&.{ .kind = .callable }, inputs.slice());
}

pub fn subtree_end(inference: *const Inference, node: u32) u32 {
    const tree = inference.tree;

    assert(node < tree.count());

    const region = inference.storage.fragments.region_of(inference.front, node);
    var current = node;

    for (0..tree.count()) |_| {
        if (tree.sibling_next_of(current)) |sibling| {
            assert(sibling > node);

            if (sibling < region.end) return sibling;
        }

        current = tree.parent_of(current) orelse return region.end;

        if (current < region.start) return region.end;
    }

    return region.end;
}

pub fn type_child_of(view: RustView) ?RustView {
    assert(view.index() < view.tree.count());

    var held = view.children();

    for (0..child_count_max) |_| {
        const child = held.next() orelse return null;
        if (child.kind().is_type()) return child;
    }

    return null;
}

pub fn type_last_of(view: RustView) ?RustView {
    assert(view.index() < view.tree.count());

    var held = view.children();
    var found: ?RustView = null;

    for (0..child_count_max) |_| {
        const child = held.next() orelse break;
        if (child.kind().is_type()) found = child;
    }

    return found;
}

fn arguments_of(values: *const Values, segment: RustView) Collected {
    assert(segment.kind() == .path_segment);
    assert(segment.index() >= values.base);

    var arguments: Collected = .{};
    var held = segment.children();

    for (0..child_count_max) |_| {
        const child = held.next() orelse break;
        if (is_argument(child.kind())) arguments.push(values.of(child.index()));
    }

    return arguments;
}

fn associated_of(inference: *Inference, base: Type, name: RustView) Type {
    assert(name.kind() == .ident);
    assert(@backingInt(base) < inference.types().terms.count());

    if (base == .unknown) return .unknown;
    return inference.project(.named, name.index(), &.{base});
}

fn bound_lowered(inference: *Inference, values: *const Values, bound: RustView) Type {
    assert(bound.kind() == .trait_bound);
    assert(bound.index() >= values.base);

    if (!is_special(inference, bound)) return .unknown;

    const path = bound.child_first_of(.path) orelse return .unknown;
    const segments = Segments.of(path) orelse return .unknown;
    const segment = segments.list[segments.count - 1];
    const name = (segments.name_at(segments.count - 1) orelse return .unknown);
    const text = name.text(inference.front.source);

    if (scan.word_in(&closure_traits, text)) return closure_lowered(inference, values, segment);

    const wanted = if (std.mem.eql(u8, text, "Future")) "Output" else "Item";
    const held = assigned_of(inference, segment, wanted) orelse return .unknown;
    const item = values.type_first(held);

    if (std.mem.eql(u8, text, "Future")) {
        return inference.types().single(&.{ .kind = .future }, item);
    }

    return family_make(inference, "Iter", &.{item});
}

fn bounds_lowered(inference: *Inference, values: *const Values, view: RustView, scope: u32) Type {
    assert(view.index() >= values.base);
    assert(scope < inference.storage.scopes.count());

    var held = view.children_of(.trait_bound);
    var principal: ?u32 = null;

    for (0..child_count_max) |_| {
        const bound = held.next() orelse break;
        const special = values.of(bound.index());
        if (special != .unknown) return special;
        if (principal == null) principal = identity_of(inference, bound);
    }

    return inference.types().make(
        &.{
            .datum = principal orelse return .unknown,
            .kind = .bounded,
            .node = view.index(),
            .start = scope,
        },
        &.{},
    );
}

fn closure_lowered(inference: *Inference, values: *const Values, segment: RustView) Type {
    assert(segment.kind() == .path_segment);
    assert(segment.index() >= values.base);

    var inputs: Collected = .{};
    var output: Type = .unknown;
    var is_given = false;
    var held = segment.children();

    for (0..child_count_max) |_| {
        const child = held.next() orelse break;
        const holds = child.kind().is_type() or child.kind() == .bare_fn_arg;
        if (!holds) continue;

        if (segment.raw[child.token_start() - 1] == .r_arrow) {
            output = values.of(child.index());
            is_given = true;
            continue;
        }

        if (inputs.count + 1 >= collected_max) return .unknown;

        inputs.push(values.of(child.index()));
    }

    inputs.push(if (is_given) output else inference.types().make(&.{ .kind = .tuple }, &.{}));

    return inference.types().make(&.{ .kind = .callable }, inputs.slice());
}

fn closure_type_lowered(inference: *Inference, values: *const Values, view: RustView) Type {
    assert(view.kind() == .type_bare_fn);
    assert(view.index() >= values.base);

    var inputs: Collected = .{};
    var arguments = view.children_of(.bare_fn_arg);

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse break;
        if (inputs.count + 1 >= collected_max) return .unknown;

        inputs.push(values.of(argument.index()));
    }

    const output = if (type_child_of(view)) |held|
        values.of(held.index())
    else
        inference.types().make(&.{ .kind = .tuple }, &.{});

    inputs.push(output);

    return inference.types().make(&.{ .kind = .callable }, inputs.slice());
}

fn constant_of(inference: *Inference, item: RustView) Type {
    const front = inference.front;

    assert(item.kind() == .item_const);
    assert(item.index() > 0);

    var current = item;

    for (0..constants_followed_max) |_| {
        const value = current.children().last() orelse return .unknown;

        switch (value.kind()) {
            .expr_lit => return literal_of(inference, value),
            .expr_path => {
                const path = value.child_first_of(.path) orelse return .unknown;

                const next = switch (rust_name.found_of(front, path, .value).item) {
                    .declared => |node| inference.view_at(node),
                    else => return .unknown,
                };

                if (next.kind() != .item_const) return .unknown;

                current = next;
            },
            else => return .unknown,
        }
    }

    return .unknown;
}

fn declared_lowered(
    inference: *Inference,
    arguments: *const Collected,
    options: struct { node: u32, scope: u32 },
) Type {
    assert(options.node > 0);
    assert(options.scope < inference.storage.scopes.count());

    const view = inference.view_at(options.node);

    switch (view.kind()) {
        .const_param, .type_param => return parameter_lowered(inference, view, options.scope),
        .item_const => return constant_of(inference, view),
        .item_enum, .item_struct, .item_union => return nominal_make(
            inference,
            options.node,
            arguments,
        ),
        .item_type => {
            const spelled = type_last_of(view) orelse return .unknown;
            if (inference.storage.jobs.count() == jobs_max) return .unknown;

            const variable = inference.fresh();

            const opened = scope_open(inference, &.{
                .arguments = arguments.slice(),
                .node = options.node,
            });

            inference.storage.jobs.push(.{
                .node = spelled.index(),
                .scope = opened,
                .variable = variable,
            });

            return variable;
        },
        .variant => {
            const above = view.parent() orelse return .unknown;
            return nominal_make(inference, above.index(), arguments);
        },
        else => return .unknown,
    }
}

fn family_name_of(library: rust_name.Library) ?[]const u8 {
    assert(library.name.len > 0);
    assert(rust_library.families.len > 0);

    if (std.mem.eql(u8, library.name, "Iter")) return null;

    const is_shared = rust_name.is_namesake(library.name);

    if (family_index(library.name)) |index| {
        const family = &rust_library.families[index];
        const is_other = is_shared and !std.mem.eql(u8, family.module, library.module);
        return if (is_other) null else family.name;
    }

    if (!is_shared) return null;

    for (&rust_library.families) |*family| {
        if (!std.mem.eql(u8, family.module, library.module)) continue;

        const held: rust_name.Library = .of(family.name);
        if (std.mem.eql(u8, held.name, library.name)) return family.name;
    }

    return null;
}

fn family_order(name: []const u8, family: rust_library.Family) std.math.Order {
    assert(name.len > 0);
    assert(family.name.len > 0);

    return std.mem.order(u8, name, family.name);
}

fn identity_of(inference: *const Inference, bound: RustView) ?u32 {
    assert(bound.kind() == .trait_bound);
    assert(bound.index() > 0);

    const path = bound.child_first_of(.path) orelse return null;

    return rust_member.trait_identity_of(inference, path);
}

fn instance_group(inference: *Inference, text: []const u8, start: u32, stack: *Stack) u32 {
    assert(text[start] == '(');
    assert(stack.count > 0);

    const types = inference.types();
    var parts: Collected = .{};
    const has_output = stack.unwind(&parts).round;

    if (!std.mem.endsWith(u8, text[0..start], "fn")) {
        stack.push(.{ .held = types.make(&.{ .kind = .tuple }, parts.slice()) });
        return start;
    }

    parts.push(if (has_output) stack.take() else types.make(&.{ .kind = .tuple }, &.{}));
    stack.push(.{ .held = types.make(&.{ .kind = .callable }, parts.slice()) });

    return start - 2;
}

fn instance_name(
    inference: *Inference,
    name: []const u8,
    letters: *Letters,
    arguments: *const Collected,
) Type {
    assert(name.len > 0);
    assert(arguments.count <= collected_max);

    const held = arguments.slice();
    const is_letter = name.len == 1 and std.ascii.isUpper(name[0]);

    if (is_letter) return letters.at(inference, name[0]);
    if (scan.word_in(&.{ "Self", "self" }, name)) return letters.itself;

    if (Primitive.of(name)) |primitive| {
        return inference.types().make(
            &.{ .datum = @backingInt(primitive), .kind = .primitive },
            &.{},
        );
    }

    if (Projection.of(name)) |projection| {
        return inference.project(projection, 0, held);
    }

    if (std.mem.cutPrefix(u8, name, "dyn::")) |trait| {
        return inference.types().make(
            &.{ .datum = rust_member.library_trait(trait), .kind = .bounded },
            &.{},
        );
    }

    if (family_index(name) != null) return family_make(inference, name, held);

    return inference.types().make(
        &.{ .datum = rust_name.Library.of(name).identity(), .kind = .foreign },
        held,
    );
}

fn instance_step(
    inference: *Inference,
    text: []const u8,
    end: u32,
    letters: *Letters,
    stack: *Stack,
) u32 {
    assert(end > 0);
    assert(end <= text.len);

    const types = inference.types();
    const last = end - 1;

    switch (text[last]) {
        ' ', ',' => return last,
        '!' => stack.push(.{ .held = types.make(&.{ .kind = .never }, &.{}) }),
        '&' => stack.push(.{ .held = types.single(&.{ .kind = .reference }, stack.take()) }),
        '(' => return instance_group(inference, text, last, stack),
        ')' => stack.push(.{ .round = end < text.len and text[end] == ' ' }),
        '*' => stack.push(.{ .held = types.single(&.{ .kind = .pointer }, stack.take()) }),
        '<' => {
            var arguments: Collected = .{};
            const marker = stack.unwind(&arguments);

            assert(marker == .angle);

            return instance_word(inference, text, last, letters, &arguments, stack);
        },
        '>' => stack.push(.angle),
        '?' => stack.push(.{ .held = .unknown }),
        '[' => {
            var parts: Collected = .{};
            const kind: Kind = if (stack.unwind(&parts) == .array) .array else .slice;

            stack.push(.{ .held = types.make(&.{ .kind = kind }, parts.slice()) });
        },
        ']' => {
            if (std.mem.endsWith(u8, text[0..last], "; N")) {
                stack.push(.array);

                const rest = last - 3;

                assert(rest > 0);

                return rest;
            }

            stack.push(.square);
        },
        else => return instance_word(inference, text, end, letters, &.{}, stack),
    }

    return last;
}

fn instance_word(
    inference: *Inference,
    text: []const u8,
    end: u32,
    letters: *Letters,
    arguments: *const Collected,
    stack: *Stack,
) u32 {
    assert(end > 0);
    assert(end <= text.len);

    var start = end;

    for (0..end) |_| {
        if (start == 0) break;

        const byte = text[start - 1];
        const holds = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == ':';
        if (!holds) break;

        start -= 1;
    }

    assert(start < end);

    const word = text[start..end];

    if (std.mem.eql(u8, word, "mut")) {
        const term: rust_type.Term = .{
            .datum = 1,
            .kind = if (text[start - 1] == '&') .reference else .pointer,
        };

        stack.push(.{ .held = inference.types().single(&term, stack.take()) });

        return start - 1;
    }

    stack.push(.{ .held = instance_name(inference, word, letters, arguments) });

    return start;
}

fn jobs_run(inference: *Inference) void {
    const storage = inference.storage;

    assert(storage.jobs.capacity() >= jobs_max);
    assert(storage.jobs.count() <= jobs_max);

    for (0..jobs_max) |_| {
        const job = storage.jobs.pop() orelse return;
        const held = tree_lowered(inference, .{ .node = job.node, .scope = job.scope });

        inference.bind(.{ .from = job.variable, .to = held });
    }

    storage.jobs.clear();
}

fn library_lowered(
    inference: *Inference,
    library: rust_name.Library,
    arguments: *const Collected,
) Type {
    assert(library.name.len > 0);
    assert(arguments.count <= collected_max);

    if (std.mem.eql(u8, library.name, "Peekable")) {
        if (arguments.count == 0) return .unknown;

        const each = inference.project(.each, 0, arguments.slice()[0..1]);
        return family_make(inference, library.name, &.{each});
    }

    if (row_in(rust_library.Alias, &rust_library.aliases, library)) |alias| {
        var letters = letters_given(alias.parameters, arguments);

        return instance_of(inference, alias.spelled, &letters);
    }

    if (family_name_of(library)) |name| return family_make(inference, name, arguments.slice());

    if (row_in(rust_library.Iterator, &rust_library.iterators, library)) |iterator| {
        var letters = letters_given(iterator.parameters, arguments);
        const item = instance_of(inference, iterator.item, &letters);

        return family_make(inference, "Iter", &.{item});
    }

    return inference.types().make(
        &.{ .datum = library.identity(), .kind = .foreign },
        arguments.slice(),
    );
}

fn literal_of(inference: *Inference, literal: RustView) Type {
    assert(literal.kind() == .expr_lit);
    assert(literal.index() > 0);

    const text = literal.text(inference.front.source);
    const held = literal.child_first() orelse return .unknown;

    const datum = if (held.kind() == .lit_int)
        whole_hash_of(text) orelse return .unknown
    else
        rust_name.hash_of(text, false);

    return inference.types().make(&.{ .datum = datum, .kind = .constant }, &.{});
}

fn named_lowered(
    inference: *Inference,
    found: *const rust_name.Found,
    arguments: *const Collected,
    scope: u32,
) Type {
    assert(scope < inference.storage.scopes.count());
    assert(arguments.count <= collected_max);

    return switch (found.item) {
        .declared => |node| declared_lowered(inference, arguments, .{
            .node = node,
            .scope = scope,
        }),
        .foreign => |hash| inference.types().make(
            &.{ .datum = hash, .kind = .foreign },
            arguments.slice(),
        ),
        .itself => itself_of(inference, scope),
        .library => |library| library_lowered(inference, library, arguments),
        .primitive => |primitive| inference.types().make(
            &.{ .datum = @backingInt(primitive), .kind = .primitive },
            &.{},
        ),
        .unknown => .unknown,
    };
}

fn node_lowered(inference: *Inference, values: *const Values, view: RustView, scope: u32) Type {
    assert(view.index() >= values.base);
    assert(scope < inference.storage.scopes.count());

    const types = inference.types();

    switch (view.kind()) {
        .bare_fn_arg, .type_group, .type_paren => return values.type_first(view),
        .block, .expr_block => {
            const held = view.child_first() orelse return .unknown;
            const is_sole = view.tree.sibling_next_of(held.index()) == null;
            return if (is_sole) values.of(held.index()) else .unknown;
        },
        .expr_lit => return literal_of(inference, view),
        .expr_path => {
            const path = view.child_first_of(.path) orelse return .unknown;
            const found = rust_name.found_of(inference.front, path, .value);
            const is_whole = found.tail == null and found.item == .declared;
            return if (is_whole) named_lowered(inference, &found, &.{}, scope) else .unknown;
        },
        .trait_bound => return bound_lowered(inference, values, view),
        .type_array => return types.single(&.{ .kind = .array }, values.type_first(view)),
        .type_bare_fn => return closure_type_lowered(inference, values, view),
        .type_impl_trait, .type_trait_object => {
            return bounds_lowered(inference, values, view, scope);
        },
        .type_infer => return inference.fresh(),
        .type_never => return types.make(&.{ .kind = .never }, &.{}),
        .type_path => return path_lowered(inference, values, view, scope),
        .type_ptr, .type_reference => {
            const inner = type_child_of(view) orelse return .unknown;
            const is_exclusive = is_exclusive_before(view, inner.token_start());

            const term: rust_type.Term = .{
                .datum = @intFromBool(is_exclusive),
                .kind = if (view.kind() == .type_ptr) .pointer else .reference,
            };

            return types.single(&term, values.of(inner.index()));
        },
        .type_slice => return types.single(&.{ .kind = .slice }, values.type_first(view)),
        .type_tuple => {
            var parts: Collected = .{};
            var held = view.children();

            for (0..child_count_max) |_| {
                const child = held.next() orelse break;
                if (child.kind().is_type()) parts.push(values.of(child.index()));
            }

            return types.make(&.{ .kind = .tuple }, parts.slice());
        },
        else => return .unknown,
    }
}

fn nominal_defaulted(inference: *Inference, held: Type, given: u32) void {
    assert(inference.holds(held));

    const jobs = &inference.storage.jobs;
    const types = inference.types();
    const term = types.at(held);

    assert(jobs.count() <= jobs_max);
    assert(term.kind == .nominal);

    const generics = parameters_of(inference.view_at(term.datum)) orelse return;
    if (given >= term.count) return;

    const scope = scope_open(inference, &.{
        .arguments = types.parts_of(held),
        .itself = held,
        .node = term.datum,
    });

    var parameters: Parameters = .of(generics);

    for (0..term.count) |index| {
        const parameter = parameters.next() orelse return;
        if (index < given) continue;

        const spelled = default_of(parameter) orelse continue;
        if (jobs.full()) return;

        jobs.push(.{
            .node = spelled.index(),
            .scope = scope,
            .variable = types.part_at(held, @intCast(index)),
        });
    }
}

fn nominal_make(inference: *Inference, node: u32, arguments: *const Collected) Type {
    assert(node > 0);
    assert(arguments.count <= collected_max);

    const wanted = parameter_count_of(inference.view_at(node));
    var parts: Collected = .{};

    for (0..@min(wanted, collected_max)) |index| {
        const given = index < arguments.count;

        parts.push(if (given) arguments.list[index] else inference.fresh());
    }

    return inference.types().make(&.{ .datum = node, .kind = .nominal }, parts.slice());
}

fn parameter_lowered(inference: *Inference, view: RustView, scope: u32) Type {
    const storage = inference.storage;

    assert(view.kind() == .const_param or view.kind() == .type_param);
    assert(scope < storage.scopes.count());

    const generics = view.parent() orelse return .unknown;
    if (generics.kind() != .generics) return .unknown;

    var owner = generics.parent() orelse return .unknown;
    if (owner.kind() == .signature) owner = owner.parent() orelse return .unknown;

    var ordinal: u32 = 0;
    var held: Parameters = .of(generics);

    for (0..child_count_max) |_| {
        const child = held.next() orelse return .unknown;
        if (child.index() == view.index()) break;

        ordinal += 1;
    }

    var current = scope;

    for (0..storage.scopes.count()) |_| {
        const row = storage.scopes.get(current);

        if (row.node == owner.index()) return inference.types().part_at(row.arguments, ordinal);

        if (current == 0) break;

        current = row.outer;
    }

    const is_type = view.kind() == .type_param;
    const special = if (is_type) special_bound_of(inference, view.index()) else null;

    if (special) |bound| {
        if (storage.jobs.count() == jobs_max) return .unknown;

        const variable = inference.fresh();

        storage.jobs.push(.{ .node = bound, .scope = scope, .variable = variable });

        return variable;
    }

    return inference.types().make(&.{ .datum = view.index(), .kind = .parameter }, &.{});
}

fn path_lowered(inference: *Inference, values: *const Values, view: RustView, scope: u32) Type {
    assert(view.kind() == .type_path);
    assert(scope < inference.storage.scopes.count());

    const path = view.child_first_of(.path) orelse return .unknown;
    const segments = Segments.of(path) orelse return .unknown;

    if (type_child_of(view)) |qualified| {
        const last = segments.list[segments.count - 1];
        const name = rust_name.name_of(last, .ident) orelse return .unknown;
        return associated_of(inference, values.of(qualified.index()), name);
    }

    const found = rust_name.found_of(inference.front, path, .type);

    const arguments: Collected = if (found.segment) |held|
        arguments_of(values, segments.list[held])
    else
        .{};

    const base = named_lowered(inference, &found, &arguments, scope);
    const is_nominal = found.item == .declared and inference.types().at(base).kind == .nominal;

    if (is_nominal) nominal_defaulted(inference, base, arguments.count);

    const tail = found.tail orelse return base;
    const name = rust_name.name_of(segments.list[tail], .ident) orelse return .unknown;

    return associated_of(inference, base, name);
}

fn row_in(comptime Row: type, rows: []const Row, library: rust_name.Library) ?*const Row {
    assert(rows.len > 0);
    assert(library.name.len > 0);

    const Order = struct {
        fn of(wanted: []const u8, row: Row) std.math.Order {
            assert(wanted.len > 0);
            assert(row.name.len > 0);

            return std.mem.order(u8, wanted, row.name);
        }
    };

    const start, const stop = std.sort.equalRange(Row, rows, library.name, Order.of);

    for (rows[start..stop]) |*row| {
        if (std.mem.eql(u8, row.module, library.module)) return row;
    }

    return null;
}

fn special_bound_of(inference: *const Inference, parameter: u32) ?u32 {
    assert(parameter > 0);

    const view = inference.view_at(parameter);

    assert(view.kind() == .type_param);

    const bounds: Bounds = .of(inference, parameter);

    for (bounds.slice()) |bound| {
        if (is_special(inference, inference.view_at(bound))) return bound;
    }

    return null;
}

fn tree_lowered(inference: *Inference, options: struct { node: u32, scope: u32 }) Type {
    assert(options.node > 0);
    assert(options.scope < inference.storage.scopes.count());

    const end = subtree_end(inference, options.node);

    assert(end > options.node);

    if (end - options.node > lowered_nodes_max) return .unknown;

    var values: Values = .{ .base = options.node, .list = undefined };

    for (0..end - options.node) |back| {
        const index = end - 1 - @as(u32, @intCast(back));
        const view = inference.view_at(index);

        values.list[index - options.node] = node_lowered(inference, &values, view, options.scope);
    }

    return values.list[0];
}

fn whole_hash_of(text: []const u8) ?u32 {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    var end = text.len;

    for (0..text.len) |index| {
        const suffix = Primitive.of(text[index..]) orelse continue;

        if (suffix.is_integer()) end = index;
        break;
    }

    if (end == 0) return null;

    const value = std.fmt.parseInt(i128, text[0..end], 0) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    const hash: u32 = @truncate(std.hash.Wyhash.hash(0, std.mem.asBytes(&value)));

    return @max(hash, 1);
}
