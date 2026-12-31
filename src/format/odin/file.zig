const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Builder = @import("build.zig").Builder;
const Error = @import("document.zig").Error;
const Handle = @import("document.zig").Handle;
const Nodes = @import("nodes.zig").Nodes;
const Run = @import("statement.zig").Run;
const declarations = @import("declaration.zig");
const offset_beyond = @import("../lines.zig").offset_beyond;
const run_of = @import("statement.zig").run_of;

pub const Import = struct {
    path: []const u8,
    run: Run,

    fn is_before(_: void, import: Import, other: Import) bool {
        assert(import.path.len > 0);
        assert(other.path.len > 0);

        return std.mem.order(u8, import.path, other.path) == .lt;
    }
};

pub fn document(builder: *Builder, imports: *ArrayType(Import)) Error!Handle {
    const machine = builder.machine;
    const nodes = builder.nodes;
    const root = 0;

    assert(nodes.kind_of(root) == .source_file);

    imports.clear();
    machine.position = .start;

    if (nodes.tree.child_first_of(root) == null) return machine.documents.concatenate(&.{});

    const head = try heading(builder, root);
    var held = head.document;
    var child = head.following;
    var line_previous: ?u32 = null;

    for (0..nodes.tree.count()) |_| {
        const node = child orelse break;
        const run = run_of(nodes, node);
        const start = nodes.position_of(&machine.lines, declarations.start_of(nodes, run.last));

        child = nodes.tree.sibling_next_of(run.last);

        if (import_of(nodes, run)) |import| {
            const is_adjacent = if (line_previous) |line| line + 1 == start.line else false;

            if (!is_adjacent) held = try imports_flushed(builder, imports, held);

            try imports.pushed(import);
        } else {
            held = try imports_flushed(builder, imports, held);

            if (line_previous == start.line) {
                if (machine.comments.region_at(start.line) == null) {
                    const separator = try machine.documents.space(&.{ .text = "; " });

                    held = try machine.documents.concatenate(&.{ held, separator });
                }
            }

            const inner = try builder.run(&.{ .statement = run });

            held = try machine.documents.concatenate(&.{ held, inner });
        }

        line_previous = builder.end_position(run.last).line;
    }

    held = try imports_flushed(builder, imports, held);

    const tail = try machine.comments_before(.{ .offset = offset_beyond });
    const newline = try machine.documents.newline(1);

    return machine.documents.concatenate(&.{ held, tail.document, newline });
}

const Heading = struct { document: Handle, following: ?u32 };

fn heading(builder: *Builder, root: u32) Error!Heading {
    assert(root < builder.nodes.tree.count());

    const machine = builder.machine;
    const nodes = builder.nodes;
    var child = nodes.tree.child_first_of(root);
    var held: Handle = .nil;

    for (0..nodes.tree.count()) |index| {
        const node = child.?;
        const position = nodes.position_of(&machine.lines, nodes.start_of(node));

        child = nodes.tree.sibling_next_of(node);

        if (nodes.kind_of(node) == .package_declaration) {
            const move = try machine.moved(.{ .position = position });
            const name = nodes.token_beyond(nodes.start_of(node) + 1);

            const document_held = try machine.documents.concatenate(&.{
                held,
                move.document,
                try machine.documents.text("package "),
                try machine.documents.text(nodes.token_text(name)),
            });

            return .{ .document = document_held, .following = child };
        }

        assert(nodes.kind_of(node) == .build_tag);

        if (index == 0) held = (try machine.moved(.{ .position = position })).document;

        held = try machine.documents.concatenate(&.{
            held,
            try machine.documents.text(std.mem.trim(u8, nodes.text_of(node), "\r\n")),
            try machine.documents.newline(1),
        });

        machine.position = .{
            .column = position.column,
            .line = position.line + 1,
            .offset = position.offset,
        };
    } else unreachable;
}

fn import_of(nodes: *const Nodes, run: Run) ?Import {
    if (nodes.kind_of(run.last) != .import_declaration) return null;
    if (!nodes.is_token(declarations.start_of(nodes, run.last), .import_keyword)) return null;

    const path = nodes.token_behind(nodes.end_of(run.last));

    return .{ .path = nodes.token_text(path), .run = run };
}

fn imports_flushed(
    builder: *Builder,
    imports: *ArrayType(Import),
    document_held: Handle,
) Error!Handle {
    if (imports.empty()) return document_held;

    const machine = builder.machine;
    const nodes = builder.nodes;
    const first = declarations.start_of(nodes, imports.get(0).run.last);
    const line_first = nodes.position_of(&machine.lines, first).line;
    var held = document_held;

    std.sort.block(Import, imports.slice(), {}, Import.is_before);

    for (imports.const_slice(), 0..) |import, index| {
        var run = import.run;

        run.line = line_first + @as(u32, @intCast(index));

        const inner = try builder.run(&.{ .statement = run });

        held = try machine.documents.concatenate(&.{ held, inner });
    }

    imports.clear();

    return held;
}
