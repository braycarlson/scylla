const std = @import("std");
const assert = std.debug.assert;
const Diagnostics = @import("../lint.zig").Diagnostics;
const FileID = @import("../stdx.zig").file_id.FileID;
const Graph = @import("graph.zig");
const Language = @import("../syntax.zig").language.Language;
const NameContext = @import("../syntax.zig").binding.NameContext;
const Node = @import("view.zig").Node;
const Severity = @import("../lint.zig").Diagnostics.Severity;
const Span = @import("../stdx.zig").bounded.Span;
const Store = @import("store.zig");
const Target = @import("resolve.zig").Target;
const hash_of = std.hash.Fnv1a_64.hash;
const resolve = @import("resolve.zig");
const view = @import("view.zig");

const Mix = struct {
    language: Language,
    slots: u32,
};

const Keyed = struct {
    key: []const u8,
    path: []const u8,
};

const Import = struct {
    bound: ?[]const u8,
    file: []const u8,
    loaded: []const []const u8,
    name: []const u8,
};

const Named = struct {
    file: []const u8,
    name: []const u8,
};

const Sourced = struct {
    key: []const u8,
    source: []const u8,
};

const Spelled = struct {
    file: []const u8,
    name: []const u8,
    owner: []const u8,
    spelling: []const u8,
};

const Project = struct {
    graph: Graph,
    store: Store,

    fn deinit(project: *Project, gpa: std.mem.Allocator) void {
        assert(project.graph.file_count_max > 0);

        project.graph.deinit(gpa);
        project.store.deinit(gpa);
        project.* = undefined;
    }
};

const ModuleResolver = struct {
    files: []const Keyed,

    pub fn resolve(
        resolver: *const ModuleResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        assert(specifier.len > 0);
        assert(@backingInt(from) != std.math.maxInt(u32));

        if (store.language_of(from) != .python) return store.find(hash_of(specifier));
        if (specifier[0] != '.') return store.find(hash_of(specifier));

        var buffer: [path_bytes_max]u8 = undefined;
        const absolute = resolver.absolute_of(specifier, from, store, &buffer) orelse return null;

        return store.find(hash_of(absolute));
    }

    fn absolute_of(
        resolver: *const ModuleResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
        buffer: *[path_bytes_max]u8,
    ) ?[]const u8 {
        assert(specifier[0] == '.');
        assert(@backingInt(from) != std.math.maxInt(u32));

        const importer = resolver.keyed_of(from, store) orelse return null;
        const dots = std.mem.findNone(u8, specifier, ".") orelse specifier.len;
        const rest = specifier[dots..];
        var base = importer.key;

        if (!std.mem.endsWith(u8, importer.path, "__init__.py")) base = parent_of(base) orelse "";

        for (1..dots) |_| base = parent_of(base) orelse return null;

        if (base.len == 0) return if (rest.len == 0) null else rest;
        if (rest.len == 0) return base;

        return std.mem.print(buffer, "{s}.{s}", .{ base, rest }) catch |err| switch (err) {
            error.NoSpaceLeft => null,
        };
    }

    fn keyed_of(resolver: *const ModuleResolver, file: FileID, store: *const Store) ?Keyed {
        assert(@backingInt(file) != std.math.maxInt(u32));
        assert(resolver.files.len <= std.math.maxInt(u32));

        const path_hash = store.path_hash_of(file);

        for (resolver.files) |held| {
            if (hash_of(held.key) == path_hash) return held;
        }

        return null;
    }

    fn parent_of(key: []const u8) ?[]const u8 {
        if (key.len == 0) return null;

        const cut = std.mem.findScalarLast(u8, key, '.') orelse return "";

        assert(cut < key.len);

        return key[0..cut];
    }
};

const SpecifierResolver = struct {
    pub fn resolve(
        resolver: *const SpecifierResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = resolver;
        _ = from;
        assert(specifier.len <= std.math.maxInt(u32));

        return store.find(hash_of(specifier));
    }
};

const source_main =
    "import helper\nfrom missing import thing\n\n\ndef run():\n    return helper\n";

const source_helper = "def thing():\n    return 1\n\n\ndef other():\n    return 2\n";
const diagnostic_count_max: u32 = 64;
const diagnostic_bytes_max: u32 = 1 << 12;
const fixture_bytes_max: u32 = 1 << 13;
const path_bytes_max: u32 = 256;
const walk_step_max: u32 = 1 << 16;
const fixture_root = "tests/fixtures/project";

const chain = [_]Keyed{
    .{ .key = "m00", .path = "m00.py" },
    .{ .key = "m01", .path = "m01.py" },
    .{ .key = "m02", .path = "m02.py" },
    .{ .key = "m03", .path = "m03.py" },
    .{ .key = "m04", .path = "m04.py" },
    .{ .key = "m05", .path = "m05.py" },
    .{ .key = "m06", .path = "m06.py" },
    .{ .key = "m07", .path = "m07.py" },
    .{ .key = "m08", .path = "m08.py" },
    .{ .key = "m09", .path = "m09.py" },
    .{ .key = "m10", .path = "m10.py" },
    .{ .key = "m11", .path = "m11.py" },
    .{ .key = "m12", .path = "m12.py" },
    .{ .key = "m13", .path = "m13.py" },
    .{ .key = "m14", .path = "m14.py" },
    .{ .key = "m15", .path = "m15.py" },
    .{ .key = "m16", .path = "m16.py" },
    .{ .key = "m17", .path = "m17.py" },
    .{ .key = "m18", .path = "m18.py" },
    .{ .key = "m19", .path = "m19.py" },
};

const cycle = [_]Keyed{
    .{ .key = "a", .path = "a.py" },
    .{ .key = "b", .path = "b.py" },
};

const django = [_]Keyed{
    .{ .key = "base.html", .path = "base.html" },
    .{ .key = "page.html", .path = "page.html" },
    .{ .key = "partial.html", .path = "partial.html" },
};

const package = [_]Keyed{
    .{ .key = "main", .path = "main.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.models", .path = "pkg/models.py" },
};

const star = [_]Keyed{
    .{ .key = "main", .path = "main.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.models", .path = "pkg/models.py" },
};

const module_tree = [_]Keyed{
    .{ .key = "alpha", .path = "alpha.py" },
    .{ .key = "main", .path = "main.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.mod", .path = "pkg/mod.py" },
};

const submodule_tree = [_]Keyed{
    .{ .key = "main", .path = "main.py" },
    .{ .key = "ns.nsmod", .path = "ns/nsmod.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.a", .path = "pkg/a.py" },
    .{ .key = "pkg.b", .path = "pkg/b.py" },
    .{ .key = "pkg.mod", .path = "pkg/mod.py" },
    .{ .key = "pkg.sub", .path = "pkg/sub/__init__.py" },
    .{ .key = "pkg.sub.leaf", .path = "pkg/sub/leaf.py" },
};

const parent_tree = [_]Keyed{
    .{ .key = "a", .path = "a.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.mod", .path = "pkg/mod.py" },
};

const deferred_tree = [_]Keyed{
    .{ .key = "a", .path = "a.py" },
    .{ .key = "b", .path = "b.py" },
    .{ .key = "c", .path = "c.py" },
    .{ .key = "d", .path = "d.py" },
};

const rebinding_tree = [_]Keyed{
    .{ .key = "alpha", .path = "alpha.py" },
    .{ .key = "beta", .path = "beta.py" },
    .{ .key = "main", .path = "main.py" },
};

const self_tree = [_]Keyed{
    .{ .key = "own", .path = "own/__init__.py" },
    .{ .key = "pkg", .path = "pkg/__init__.py" },
    .{ .key = "pkg.piece", .path = "pkg/piece.py" },
    .{ .key = "sub", .path = "sub/__init__.py" },
    .{ .key = "sub.leaf", .path = "sub/leaf.py" },
};

const zig_module_sources = [_]Sourced{
    .{ .key = "lib.zig", .source = "pub const value = 1;\n" },
    .{ .key = "main.zig", .source = "const lib = @import(\"lib.zig\");\n" },
};

const zig_quoted_sources = [_]Sourced{
    .{
        .key = "widget.zig",
        .source = "pub const @\"Widget\" = struct {};\n" ++
            "pub const Plain = struct {};\n" ++
            "pub const @\"\\x45scaped\" = struct {};\n" ++
            "pub const @\"odd name\" = struct {};\n",
    },
    .{
        .key = "middle.zig",
        .source = "pub const @\"Again\" = @import(\"widget.zig\").Widget;\n" ++
            "pub const Renamed = @import(\"widget.zig\").@\"\\x57idget\";\n",
    },
    .{
        .key = "main.zig",
        .source = "const Widget = @import(\"widget.zig\").Widget;\n" ++
            "const @\"Quoted\" = @import(\"widget.zig\").@\"Plain\";\n" ++
            "const Escaped = @import(\"widget.zig\").Escaped;\n" ++
            "const odd = @import(\"widget.zig\").@\"odd name\";\n" ++
            "const Again = @import(\"middle.zig\").Again;\n" ++
            "const Renamed = @import(\"middle.zig\").Renamed;\n" ++
            "const Gone = @import(\"widget.zig\").@\"widget\";\n",
    },
};

const zig_quoted_targets = [_]Spelled{
    .{ .file = "main.zig", .name = "Widget", .owner = "widget.zig", .spelling = "@\"Widget\"" },
    .{
        .file = "main.zig",
        .name = "@\"Widget\"",
        .owner = "widget.zig",
        .spelling = "@\"Widget\"",
    },
    .{ .file = "main.zig", .name = "Quoted", .owner = "widget.zig", .spelling = "Plain" },
    .{ .file = "main.zig", .name = "@\"Quoted\"", .owner = "widget.zig", .spelling = "Plain" },
    .{
        .file = "main.zig",
        .name = "Escaped",
        .owner = "widget.zig",
        .spelling = "@\"\\x45scaped\"",
    },
    .{ .file = "main.zig", .name = "odd", .owner = "widget.zig", .spelling = "@\"odd name\"" },
    .{ .file = "main.zig", .name = "Again", .owner = "widget.zig", .spelling = "@\"Widget\"" },
    .{ .file = "main.zig", .name = "Renamed", .owner = "widget.zig", .spelling = "@\"Widget\"" },
    .{ .file = "widget.zig", .name = "@\"\\x50lain\"", .owner = "widget.zig", .spelling = "Plain" },
};

const python_spelled_sources = [_]Sourced{
    .{
        .key = "alpha",
        .source = "def file():\n    pass\n\n\ndef held():\n    pass\n",
    },
    .{ .key = "beta", .source = "def \u{FB01}le():\n    pass\n" },
    .{
        .key = "gamma",
        .source = "__all__ = [\"file\"]\n\n\ndef \u{FB01}le():\n    pass\n\n\nother = 1\n",
    },
    .{
        .key = "delta",
        .source = "__all__ = [\"\u{FB01}le\"]\n\n\ndef \u{FB01}le():\n    pass\n",
    },
    .{
        .key = "epsilon",
        .source = "class Owner:\n    global __value\n    __value = 1\n",
    },
    .{ .key = "bare", .source = "from alpha import \u{FB01}le\n" },
    .{ .key = "plain", .source = "from beta import file\n" },
    .{ .key = "renamed", .source = "from alpha import \u{FB01}le as \u{FB02}ag\n" },
    .{ .key = "starred", .source = "from gamma import *\n" },
    .{ .key = "refused", .source = "from delta import *\n" },
    .{ .key = "rebound", .source = "from alpha import \u{FB01}le\n\nfile = 2\n" },
    .{
        .key = "repeated",
        .source = "from alpha import file\nfrom beta import \u{FB01}le\n",
    },
    .{
        .key = "repeated_back",
        .source = "from beta import \u{FB01}le\nfrom alpha import file\n",
    },
    .{ .key = "mangled", .source = "from epsilon import _Owner__value\n" },
    .{ .key = "unmangled", .source = "from epsilon import __value\n" },
    .{ .key = "chained", .source = "from bare import file as again\n" },
};

const python_spelled_targets = [_]Spelled{
    .{ .file = "bare", .name = "file", .owner = "alpha", .spelling = "file" },
    .{ .file = "bare", .name = "\u{FB01}le", .owner = "alpha", .spelling = "file" },
    .{ .file = "plain", .name = "file", .owner = "beta", .spelling = "\u{FB01}le" },
    .{ .file = "plain", .name = "\u{FB01}le", .owner = "beta", .spelling = "\u{FB01}le" },
    .{ .file = "renamed", .name = "flag", .owner = "alpha", .spelling = "file" },
    .{ .file = "starred", .name = "file", .owner = "gamma", .spelling = "\u{FB01}le" },
    .{ .file = "starred", .name = "\u{FB01}le", .owner = "gamma", .spelling = "\u{FB01}le" },
    .{ .file = "rebound", .name = "file", .owner = "rebound", .spelling = "file" },
    .{ .file = "rebound", .name = "\u{FB01}le", .owner = "rebound", .spelling = "file" },
    .{ .file = "repeated", .name = "file", .owner = "beta", .spelling = "\u{FB01}le" },
    .{ .file = "repeated_back", .name = "file", .owner = "alpha", .spelling = "file" },
    .{ .file = "mangled", .name = "_Owner__value", .owner = "epsilon", .spelling = "__value" },
    .{ .file = "chained", .name = "again", .owner = "alpha", .spelling = "file" },
};

const python_spelled_absent = [_]Named{
    .{ .file = "bare", .name = "held" },
    .{ .file = "mangled", .name = "__value" },
    .{ .file = "refused", .name = "file" },
    .{ .file = "refused", .name = "\u{FB01}le" },
    .{ .file = "starred", .name = "other" },
    .{ .file = "unmangled", .name = "__value" },
};

const python_module_sources = [_]Sourced{
    .{ .key = "file", .source = "thing = 1\n" },
    .{ .key = "pkg", .source = "" },
    .{ .key = "pkg.file", .source = "thing = 2\n" },
    .{ .key = "whole", .source = "import \u{FB01}le\n" },
    .{ .key = "aliased", .source = "import pkg.\u{FB01}le as held\n" },
    .{ .key = "dotted", .source = "import pkg.\u{FB01}le\n" },
    .{ .key = "member", .source = "from pkg import \u{FB01}le\n" },
    .{ .key = "nested", .source = "from pkg.\u{FB01}le import thing\n" },
    .{ .key = "spaced", .source = "import pkg . file\n" },
    .{ .key = "spaced_alias", .source = "import pkg . file as held\n" },
    .{ .key = "spaced_from", .source = "from pkg . file import thing\n" },
    .{ .key = "continued", .source = "from pkg.\\\nfile import thing\n" },
};

const python_module_imports = [_]Import{
    .{ .bound = "file", .file = "whole", .loaded = &.{"file"}, .name = "file" },
    .{ .bound = "pkg.file", .file = "aliased", .loaded = &.{ "pkg", "pkg.file" }, .name = "held" },
    .{ .bound = "pkg", .file = "dotted", .loaded = &.{ "pkg", "pkg.file" }, .name = "pkg" },
    .{ .bound = "pkg.file", .file = "member", .loaded = &.{ "pkg", "pkg.file" }, .name = "file" },
    .{ .bound = null, .file = "nested", .loaded = &.{ "pkg", "pkg.file" }, .name = "thing" },
    .{ .bound = "pkg", .file = "spaced", .loaded = &.{ "pkg", "pkg.file" }, .name = "pkg" },
    .{
        .bound = "pkg.file",
        .file = "spaced_alias",
        .loaded = &.{ "pkg", "pkg.file" },
        .name = "held",
    },
    .{ .bound = null, .file = "spaced_from", .loaded = &.{ "pkg", "pkg.file" }, .name = "thing" },
    .{ .bound = null, .file = "continued", .loaded = &.{ "pkg", "pkg.file" }, .name = "thing" },
};

const namespace_sources = [_]Sourced{
    .{
        .key = "lib",
        .source = "export class Widget {}\n\nexport function lib() {\n    return 1;\n}\n",
    },
    .{
        .key = "main",
        .source = "import * as lib from \"lib\";\nexport * as bundle from \"lib\";\n\n" ++
            "export const held = new lib.Widget();\n",
    },
    .{
        .key = "user",
        .source = "import { bundle } from \"main\";\n\nexport const kept = bundle;\n",
    },
};

const barrel = [_]Keyed{
    .{ .key = "lib", .path = "lib.ts" },
    .{ .key = "lib/inner", .path = "inner.ts" },
    .{ .key = "lib/inner/widget", .path = "widget.ts" },
    .{ .key = "main", .path = "main.ts" },
};

fn recorded(
    diagnostics: *Diagnostics,
    code: []const u8,
    severity: Severity,
    span: Span,
) !void {
    assert(code.len > 0);

    try diagnostics.push(&.{
        .code = code,
        .fix = null,
        .message = .{ .static = "a recorded finding" },
        .related_count = 0,
        .related_start = 0,
        .rule = null,
        .severity = severity,
        .span = span,
    });
}

fn rule_definitions(store: *const Store, file: FileID, out: *Diagnostics) !void {
    assert(@backingInt(file) != std.math.maxInt(u32));

    var walk = view.walk(store, file);

    for (0..walk_step_max) |_| {
        const step = walk.next() orelse break;

        const node = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        const held = view.python(store, file, node) orelse continue;
        if (held.kind() != .function_def) continue;

        try recorded(out, "PRJ001", .warning, held.span());
    }
}

fn rule_imports(store: *const Store, file: FileID, out: *Diagnostics) !void {
    assert(@backingInt(file) != std.math.maxInt(u32));

    const source = store.source_of(file);

    for (store.facts_of(file)) |fact| {
        if (!fact.kind.imports()) continue;

        var path_buffer: [path_bytes_max]u8 = undefined;
        const specifier = fact.specifier.text(source);
        const path = try std.mem.print(&path_buffer, "{s}.py", .{specifier});
        if (store.find(hash_of(path)) != null) continue;

        try recorded(out, "PRJ002", .@"error", fact.specifier);
    }
}

fn rule_collected(
    gpa: std.mem.Allocator,
    store: *const Store,
    file: FileID,
    out: *Diagnostics,
) !void {
    assert(@backingInt(file) != std.math.maxInt(u32));

    var collected: std.ArrayList(Node) = .empty;
    defer collected.deinit(gpa);

    var walk = view.walk(store, file);

    for (0..walk_step_max) |_| {
        const step = walk.next() orelse break;

        const node = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        const held = view.python(store, file, node) orelse continue;
        if (held.kind() != .function_def) continue;

        try collected.append(gpa, .init(file, node));
    }

    for (collected.items) |held| {
        const found = view.python(store, held.file, held.index).?;

        try recorded(out, "PRJ003", .hint, found.span());
    }
}

fn limits_of(mix: []const Mix) Store.Limits {
    assert(mix.len <= std.math.maxInt(u32));

    var slots: [Language.count][Store.class_count]u32 = @splat(@splat(0));
    var total: u32 = 0;

    for (mix) |held| {
        slots[@backingInt(held.language)][Store.Limits.class_of(8_192)] = held.slots;
        total += held.slots;
    }

    return .{
        .file_count_max = total,
        .front = .{
            .diagnostic_count_max = 64,
            .event_count_max = 8_192,
            .node_count_max = 4_096,
            .semantic = .{
                .binding_count_max = 512,
                .fact_count_max = 512,
                .reference_count_max = 512,
                .scope_count_max = 128,
            },
            .tag_count_max = 512,
            .token_count_max = 2_048,
        },
        .line_count_max = 512,
        .slots = slots,
        .source_bytes_max = 8_192,
    };
}

fn project_init(store: *Store, gpa: std.mem.Allocator) !void {
    const limits = limits_of(&.{.{ .language = .python, .slots = 4 }});

    try store.init(gpa, &limits, .reject);
    errdefer store.deinit(gpa);

    _ = try store.insert(hash_of("main.py"), .of(.python), source_main);
    _ = try store.insert(hash_of("helper.py"), .of(.python), source_helper);
}

fn file_of(store: *const Store, key: []const u8) FileID {
    assert(key.len <= std.math.maxInt(u32));

    const index = store.find(hash_of(key)).?;

    assert(store.resident(.of(index)));

    return .of(index);
}

fn tree_of(
    project: *Project,
    gpa: std.mem.Allocator,
    name: []const u8,
    files: []const Keyed,
    language: Language,
) !void {
    assert(name.len > 0);
    assert(files.len <= std.math.maxInt(u32));

    const limits = limits_of(&.{.{ .language = language, .slots = @intCast(files.len) }});

    try project.store.init(gpa, &limits, .reject);
    errdefer project.store.deinit(gpa);

    project.store.template_imports_set(&.{ "extends", "include" });

    for (files) |held| {
        var path_buffer: [path_bytes_max]u8 = undefined;

        const path = try std.mem.print(&path_buffer, "{s}/{s}/{s}", .{
            fixture_root,
            name,
            held.path,
        });

        const limit: std.Io.Limit = .limited(fixture_bytes_max);
        const source = try std.Io.Dir.cwd().readFileAlloc(std.testing.io, path, gpa, limit);
        defer gpa.free(source);

        const index = try project.store.insert(hash_of(held.key), .of(language), source);

        try std.testing.expectEqual(.complete, project.store.structure_of(.of(index)));
    }

    project.graph = try .init(gpa, .{
        .edge_count_max = 64,
        .file_count_max = @intCast(files.len),
    });

    errdefer project.graph.deinit(gpa);

    try project.graph.build(&project.store, ModuleResolver, &.{ .files = files });
}

fn sourced_project(
    project: *Project,
    gpa: std.mem.Allocator,
    language: Language,
    files: []const Sourced,
) !void {
    assert(files.len > 0);
    assert(files.len <= std.math.maxInt(u32));

    const limits = limits_of(&.{.{ .language = language, .slots = @intCast(files.len) }});

    try project.store.init(gpa, &limits, .reject);
    errdefer project.store.deinit(gpa);

    for (files) |held| {
        const index = try project.store.insert(hash_of(held.key), .of(language), held.source);

        try std.testing.expectEqual(.complete, project.store.structure_of(.of(index)));
    }

    project.graph = try .init(gpa, .{
        .edge_count_max = 64,
        .file_count_max = @intCast(files.len),
    });

    errdefer project.graph.deinit(gpa);

    try project.graph.build(&project.store, SpecifierResolver, &.{});
}

fn reaches(store: *const Store, node: Node) bool {
    assert(node.index != std.math.maxInt(u32));

    var walk = view.walk(store, node.file);

    for (0..walk_step_max) |_| {
        const step = walk.next() orelse return false;

        switch (step) {
            .enter => |held| if (held == node.index) return true,
            .leave => {},
        }
    }

    return false;
}

fn node_of(store: *const Store, file: FileID, name: []const u8) u32 {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const node = store.declaration_of(file, name).?;

    assert(node < store.front_of(file).node_count());

    return node;
}

fn spelled_node_of(store: *const Store, file: FileID, spelling: []const u8) !u32 {
    assert(spelling.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const bindings = store.bindings_of(file);
    const source = store.source_of(file);

    for (0..bindings.count()) |index| {
        const binding = bindings.at(@intCast(index));
        if (binding.scope != 0) continue;
        if (std.mem.eql(u8, binding.name.text(source), spelling)) return binding.node;
    }

    return error.TestUnexpectedResult;
}

fn targets_expect(project: *const Project, expected: []const Spelled) !void {
    assert(expected.len > 0);
    assert(expected.len <= std.math.maxInt(u32));

    const store = &project.store;

    for (expected) |held| {
        const owner = file_of(store, held.owner);
        const node = try spelled_node_of(store, owner, held.spelling);
        const file = file_of(store, held.file);
        const target: Target = .{ .binding = .init(owner, node) };
        const found = resolve.target_of(store, &project.graph, file, held.name);

        try std.testing.expectEqual(target, found);
    }
}

test "an intra file rule reads one slot" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try project_init(&store, gpa);
    defer store.deinit(gpa);

    var diagnostics: Diagnostics = try .init(gpa, .{
        .related_count_max = diagnostic_count_max,
        .row_count_max = diagnostic_count_max,
        .text_bytes_max = diagnostic_bytes_max,
    });

    defer diagnostics.deinit(gpa);

    try rule_definitions(&store, file_of(&store, "main.py"), &diagnostics);
    try std.testing.expectEqual(1, diagnostics.count());

    var second: Diagnostics = try .init(gpa, .{
        .related_count_max = diagnostic_count_max,
        .row_count_max = diagnostic_count_max,
        .text_bytes_max = diagnostic_bytes_max,
    });

    defer second.deinit(gpa);

    try rule_definitions(&store, file_of(&store, "helper.py"), &second);
    try std.testing.expectEqual(2, second.count());

    for (second.slice()) |held| try std.testing.expectEqualStrings("PRJ001", held.code);
}

test "a cross file rule reaches the second slot through the store" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try project_init(&store, gpa);
    defer store.deinit(gpa);

    var diagnostics: Diagnostics = try .init(gpa, .{
        .related_count_max = diagnostic_count_max,
        .row_count_max = diagnostic_count_max,
        .text_bytes_max = diagnostic_bytes_max,
    });

    defer diagnostics.deinit(gpa);

    const main = file_of(&store, "main.py");

    try rule_imports(&store, main, &diagnostics);

    const found = diagnostics.slice();

    try std.testing.expectEqual(1, found.len);
    try std.testing.expectEqualStrings("PRJ002", found[0].code);
    try std.testing.expectEqualStrings("missing", found[0].span.text(store.source_of(main)));
}

test "a rule holds node handles past the traversal" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try project_init(&store, gpa);
    defer store.deinit(gpa);

    var diagnostics: Diagnostics = try .init(gpa, .{
        .related_count_max = diagnostic_count_max,
        .row_count_max = diagnostic_count_max,
        .text_bytes_max = diagnostic_bytes_max,
    });

    defer diagnostics.deinit(gpa);

    try rule_collected(gpa, &store, file_of(&store, "helper.py"), &diagnostics);

    const found = diagnostics.slice();

    try std.testing.expectEqual(2, found.len);
    try std.testing.expectEqualStrings("PRJ003", found[0].code);
    try std.testing.expectEqualStrings("PRJ003", found[1].code);
    try std.testing.expect(found[0].span.offset < found[1].span.offset);
}

test "a view of the wrong language is none" {
    const gpa = std.testing.allocator;

    const limits = limits_of(&.{
        .{ .language = .python, .slots = 1 },
        .{ .language = .rust, .slots = 1 },
    });

    var store: Store = undefined;

    try store.init(gpa, &limits, .reject);
    defer store.deinit(gpa);

    const script: FileID = .of(try store.insert(
        hash_of("a.py"),
        .of(.python),
        source_helper,
    ));

    const crate: FileID = .of(try store.insert(hash_of("a.rs"), .of(.rust), "fn run() {}\n"));

    try std.testing.expect(view.python(&store, script, 0) != null);
    try std.testing.expect(view.rust(&store, script, 0) == null);
    try std.testing.expect(view.rust(&store, crate, 0) != null);
    try std.testing.expect(view.python(&store, crate, 0) == null);
    try std.testing.expect(view.markup(&store, crate, 0) == null);
}

test "a node past the tree is none" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try project_init(&store, gpa);
    defer store.deinit(gpa);

    const main = file_of(&store, "main.py");

    try std.testing.expect(view.python(&store, main, 0) != null);
    try std.testing.expect(view.python(&store, main, std.math.maxInt(u32) - 1) == null);
}

test "the facts table is the shared shape every front end fills" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try project_init(&store, gpa);
    defer store.deinit(gpa);

    const facts = store.facts_of(file_of(&store, "main.py"));

    try std.testing.expectEqual(2, facts.len);

    for (facts) |held| try std.testing.expect(held.kind.imports());
}

test "a package reexport resolves to the class it names" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-package", &package, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const models = file_of(store, "pkg.models");
    const found = resolve.target_of(store, &project.graph, main, "Widget");
    const node = found.binding;

    try std.testing.expectEqual(models, node.file);
    try std.testing.expectEqual(store.declaration_of(models, "Widget").?, node.index);
    try std.testing.expect(reaches(store, node));

    const hidden = resolve.target_of(store, &project.graph, main, "Hidden");

    try std.testing.expectEqual(Target.missing, hidden);
}

test "a barrel two levels deep follows the rename" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "typescript-barrel", &barrel, .typescript);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const widget = file_of(store, "lib/inner/widget");
    const found = resolve.target_of(store, &project.graph, main, "Widget");
    const node = found.binding;

    try std.testing.expectEqual(widget, node.file);
    try std.testing.expectEqual(store.declaration_of(widget, "Thing").?, node.index);
    try std.testing.expect(reaches(store, node));
}

test "a star reexport without all resolves a public name" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "star-reexport", &star, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const models = file_of(store, "pkg.models");
    const found = resolve.target_of(store, &project.graph, main, "Widget");
    const expected: Target = .{ .binding = .init(models, node_of(store, models, "Widget")) };

    try std.testing.expectEqual(expected, found);
}

test "a star reexport follows the all of its target" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-star-all", &star, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const models = file_of(store, "pkg.models");
    const widget = resolve.target_of(store, &project.graph, main, "Widget");
    const hidden = resolve.target_of(store, &project.graph, main, "Hidden");
    const expected: Target = .{ .binding = .init(models, node_of(store, models, "Widget")) };

    try std.testing.expectEqual(expected, widget);
    try std.testing.expectEqual(Target.missing, hidden);
}

test "an import of a whole module answers the module" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-module", &module_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const alpha = resolve.target_of(store, &project.graph, main, "alpha");
    const parent = resolve.target_of(store, &project.graph, main, "pkg");
    const aliased = resolve.target_of(store, &project.graph, main, "aliased");

    try std.testing.expectEqual(Target{ .module = file_of(store, "alpha") }, alpha);
    try std.testing.expectEqual(Target{ .module = file_of(store, "pkg") }, parent);
    try std.testing.expectEqual(Target{ .module = file_of(store, "pkg.mod") }, aliased);
}

test "a zig import of a file answers the file" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .zig, &zig_module_sources);
    defer project.deinit(gpa);

    const store = &project.store;
    const found = resolve.target_of(store, &project.graph, file_of(store, "main.zig"), "lib");

    try std.testing.expectEqual(Target{ .module = file_of(store, "lib.zig") }, found);
}

test "a zig name resolves through every spelling of it" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .zig, &zig_quoted_sources);
    defer project.deinit(gpa);

    const store = &project.store;
    const gone = resolve.target_of(store, &project.graph, file_of(store, "main.zig"), "Gone");

    try targets_expect(&project, &zig_quoted_targets);
    try std.testing.expectEqual(Target.missing, gone);
}

test "a python name resolves through every spelling of it" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .python, &python_spelled_sources);
    defer project.deinit(gpa);

    try targets_expect(&project, &python_spelled_targets);

    for (python_spelled_absent) |held| {
        const file = file_of(&project.store, held.file);
        const found = resolve.target_of(&project.store, &project.graph, file, held.name);

        try std.testing.expectEqual(Target.missing, found);
    }
}

test "a python name past 256 bytes resolves through its normal form" {
    const gpa = std.testing.allocator;
    const plain: [100]u8 = @splat('a');
    const wide: [100][3]u8 = @splat("\u{FF41}".*);
    const spelled = std.mem.sliceAsBytes(&wide);
    var alpha_buffer: [path_bytes_max * 2]u8 = undefined;
    var main_buffer: [path_bytes_max * 2]u8 = undefined;
    const alpha_source = try std.mem.print(&alpha_buffer, "{s} = 1\n", .{spelled});
    const main_source = try std.mem.print(&main_buffer, "from alpha import {s}\n", .{spelled});
    var project: Project = undefined;

    try sourced_project(&project, gpa, .python, &.{
        .{ .key = "alpha", .source = alpha_source },
        .{ .key = "main", .source = main_source },
    });

    defer project.deinit(gpa);

    try std.testing.expect(spelled.len > 256);

    try targets_expect(&project, &.{
        .{ .file = "main", .name = &plain, .owner = "alpha", .spelling = spelled },
        .{ .file = "main", .name = spelled, .owner = "alpha", .spelling = spelled },
    });
}

test "a python import loads the modules its normal form names" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .python, &python_module_sources);
    defer project.deinit(gpa);

    const store = &project.store;
    const thing = try spelled_node_of(store, file_of(store, "pkg.file"), "thing");

    for (python_module_imports) |held| {
        const file = file_of(store, held.file);
        const edges = project.graph.edges_of(file);
        const found = resolve.target_of(store, &project.graph, file, held.name);

        const target: Target = if (held.bound) |module|
            .{ .module = file_of(store, module) }
        else
            .{ .binding = .init(file_of(store, "pkg.file"), thing) };

        try std.testing.expectEqual(held.loaded.len, edges.len);

        for (held.loaded, edges) |module, edge| {
            try std.testing.expectEqual(file_of(store, module).index(), edge.to);
        }

        try std.testing.expectEqual(target, found);
    }
}

test "a namespace import or export answers the module it names" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .typescript, &namespace_sources);
    defer project.deinit(gpa);

    const store = &project.store;
    const lib = file_of(store, "lib");
    const imported = resolve.target_of(store, &project.graph, file_of(store, "main"), "lib");
    const exported = resolve.target_of(store, &project.graph, file_of(store, "user"), "bundle");

    try std.testing.expectEqual(Target{ .module = lib }, imported);
    try std.testing.expectEqual(Target{ .module = lib }, exported);
}

test "a from import of a submodule binds the submodule" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-submodule", &submodule_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const sub = file_of(store, "pkg.sub");
    const module = resolve.target_of(store, &project.graph, main, "mod");
    const namespaced = resolve.target_of(store, &project.graph, main, "nsmod");
    const leaf = resolve.target_of(store, &project.graph, sub, "leaf");

    try std.testing.expectEqual(Target{ .module = file_of(store, "pkg.mod") }, module);
    try std.testing.expectEqual(Target{ .module = file_of(store, "ns.nsmod") }, namespaced);
    try std.testing.expectEqual(Target{ .module = file_of(store, "pkg.sub.leaf") }, leaf);

    var cycles = project.graph.cycles();
    const looped = cycles.next();
    const extra = cycles.next();
    const members = [_]FileID{ file_of(store, "pkg.a"), file_of(store, "pkg.b") };

    try std.testing.expect(looped != null);
    try std.testing.expectEqual(null, extra);
    try std.testing.expectEqualSlices(FileID, &members, looped.?);
}

test "a self import is a cycle unless it names a submodule" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-self", &self_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const expected = [_]FileID{ file_of(store, "own"), file_of(store, "sub.leaf") };
    var found: [expected.len]FileID = undefined;
    var cycles = project.graph.cycles();

    for (&found) |*member| {
        const looped = cycles.next();

        try std.testing.expect(looped != null);
        try std.testing.expectEqual(1, looped.?.len);

        member.* = looped.?[0];
    }

    const extra = cycles.next();

    try std.testing.expectEqual(null, extra);

    for (expected) |file| {
        try std.testing.expect(std.mem.findScalar(FileID, &found, file) != null);
    }
}

test "a dotted import depends on each parent package" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-parent", &parent_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const first = file_of(store, "a");
    const module = file_of(store, "pkg.mod");
    const found = resolve.target_of(store, &project.graph, first, "thing");
    const expected: Target = .{ .binding = .init(module, node_of(store, module, "thing")) };

    try std.testing.expectEqual(expected, found);

    var cycles = project.graph.cycles();
    const looped = cycles.next();
    const extra = cycles.next();
    const members = [_]FileID{ first, file_of(store, "pkg") };

    try std.testing.expect(looped != null);
    try std.testing.expectEqual(null, extra);
    try std.testing.expectEqualSlices(FileID, &members, looped.?);
}

test "an import inside a body binds nothing at module level" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-deferred", &deferred_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const first = file_of(store, "a");
    const value = resolve.target_of(store, &project.graph, first, "value");
    const other = resolve.target_of(store, &project.graph, first, "other");
    const deferred = project.graph.edges_of(file_of(store, "d"));
    var cycles = project.graph.cycles();
    const looped = cycles.next();

    try std.testing.expectEqual(Target.missing, value);
    try std.testing.expectEqual(Target.missing, other);
    try std.testing.expectEqual(null, looped);
    try std.testing.expectEqual(1, deferred.len);
    try std.testing.expect(deferred[0].resolved());
    try std.testing.expectEqual(file_of(store, "c").index(), deferred[0].to.?);
    try std.testing.expect(!deferred[0].eager);
}

test "the last module level binding of a name decides its target" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "python-rebinding", &rebinding_tree, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const beta = file_of(store, "beta");
    const duplicated = resolve.target_of(store, &project.graph, main, "dup");
    const shadowed = resolve.target_of(store, &project.graph, main, "shadowed");
    const duplicated_expected: Target = .{ .binding = .init(beta, node_of(store, beta, "dup")) };
    const shadowed_expected: Target = .{ .binding = .init(main, node_of(store, main, "shadowed")) };

    try std.testing.expectEqual(duplicated_expected, duplicated);
    try std.testing.expectEqual(shadowed_expected, shadowed);
}

test "a cycle still terminates" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "cycle", &cycle, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const first = file_of(store, "a");
    const second = file_of(store, "b");
    var cycles = project.graph.cycles();
    const looped = cycles.next();
    const extra = cycles.next();

    try std.testing.expect(looped != null);
    try std.testing.expect(extra == null);

    const value = resolve.target_of(store, &project.graph, first, "value");
    const other = resolve.target_of(store, &project.graph, second, "other");
    const value_expected: Target = .{ .binding = .init(second, node_of(store, second, "value")) };
    const other_expected: Target = .{ .binding = .init(first, node_of(store, first, "other")) };

    try std.testing.expectEqual(value_expected, value);
    try std.testing.expectEqual(other_expected, other);
}

test "a chain past the bound answers maybe" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "chain", &chain, .python);
    defer project.deinit(gpa);

    const store = &project.store;
    const head = file_of(store, "m00");
    const near = file_of(store, "m17");
    const far = resolve.target_of(store, &project.graph, head, "value");

    try std.testing.expectEqual(Target.maybe, far);

    const found = resolve.target_of(store, &project.graph, near, "value");

    try std.testing.expectEqual(file_of(store, "m19"), found.binding.file);
}

test "a template tree resolves through the same machinery" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try tree_of(&project, gpa, "django", &django, .markup);
    defer project.deinit(gpa);

    const store = &project.store;
    const base = file_of(store, "base.html");
    const page = file_of(store, "page.html");
    const partial = file_of(store, "partial.html");
    const edges = project.graph.edges_of(page);

    try std.testing.expectEqual(2, edges.len);

    for (edges) |*held| try std.testing.expect(held.resolved());

    try std.testing.expectEqual(base.index(), edges[0].to.?);
    try std.testing.expectEqual(partial.index(), edges[1].to.?);
    try std.testing.expectEqual(0, project.graph.edges_of(base).len);

    var dependents = project.graph.dependents_of(base);
    const dependent = dependents.next();
    const extra = dependents.next();

    try std.testing.expect(dependent != null);
    try std.testing.expect(extra == null);

    const body = resolve.target_of(store, &project.graph, page, "body");

    try std.testing.expectEqual(Target.missing, body);
}

const barrel_module_count: u32 = 50;
const barrel_importer_count: u32 = 3;
const generated_bytes_max: u32 = 4_096;
const collision_probe_max: u32 = 1 << 16;

fn module_key(buffer: []u8, index: u32) ![]const u8 {
    assert(buffer.len <= std.math.maxInt(u32));
    assert(index < std.math.maxInt(u32));

    return std.mem.print(buffer, "m{d}", .{index});
}

fn generated_project(project: *Project, gpa: std.mem.Allocator) !void {
    const file_count = 1 + barrel_module_count + barrel_importer_count;
    const limits = limits_of(&.{.{ .language = .python, .slots = file_count }});

    try project.store.init(gpa, &limits, .reject);
    errdefer project.store.deinit(gpa);

    var source_buffer: [generated_bytes_max]u8 = undefined;
    var barrel_source: std.ArrayList(u8) = .empty;
    defer barrel_source.deinit(gpa);

    for (0..barrel_module_count) |index| {
        var key_buffer: [16]u8 = undefined;
        const key = try module_key(&key_buffer, @intCast(index));

        const source = try std.mem.print(
            &source_buffer,
            "def x{d}():\n    return {d}\n",
            .{ index, index },
        );

        _ = try project.store.insert(hash_of(key), .of(.python), source);

        try barrel_source.print(gpa, "from {s} import x{d}\n", .{ key, index });
    }

    _ = try project.store.insert(hash_of("barrel"), .of(.python), barrel_source.items);

    for (0..barrel_importer_count) |index| {
        var key_buffer: [16]u8 = undefined;
        const key = try std.mem.print(&key_buffer, "importer{d}", .{index});
        const wanted: u32 = barrel_module_count - 1 - @as(u32, @intCast(index));
        const source = try std.mem.print(&source_buffer, "from barrel import x{d}\n", .{wanted});

        _ = try project.store.insert(hash_of(key), .of(.python), source);
    }

    project.graph = try .init(gpa, .{ .edge_count_max = 256, .file_count_max = file_count });
    errdefer project.graph.deinit(gpa);

    try project.graph.build(&project.store, SpecifierResolver, &.{});
}

test "a barrel of many reexports resolves each importer through two hops" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try generated_project(&project, gpa);
    defer project.deinit(gpa);

    const store = &project.store;

    for (0..barrel_importer_count) |index| {
        var key_buffer: [16]u8 = undefined;
        var name_buffer: [16]u8 = undefined;
        const key = try std.mem.print(&key_buffer, "importer{d}", .{index});
        const wanted: u32 = barrel_module_count - 1 - @as(u32, @intCast(index));
        const name = try std.mem.print(&name_buffer, "x{d}", .{wanted});
        const importer = file_of(store, key);
        const found = resolve.target_of(store, &project.graph, importer, name);
        const module = file_of(store, try module_key(&key_buffer, wanted));

        try std.testing.expectEqual(module, found.binding.file);
        try std.testing.expectEqual(store.declaration_of(module, name).?, found.binding.index);
        try std.testing.expectEqual(wanted, store.forward_of(file_of(store, "barrel"), name).?);
    }

    const absent = resolve.target_of(store, &project.graph, file_of(store, "importer0"), "absent");

    try std.testing.expectEqual(Target.missing, absent);
}

fn module_letter(index: u32) u8 {
    assert(index < 26);

    return 'a' + @as(u8, @intCast(index));
}

fn colliding_names(buffers: *[3][16]u8, mask: u32) ![3][]const u8 {
    const context: NameContext = .{ .language = .python };
    var names: [3][]const u8 = undefined;
    var found: u32 = 0;
    const first = try std.mem.print(&buffers[0], "n{d}", .{0});
    const bucket = context.hash(first) & mask;

    names[0] = first;
    found = 1;

    for (1..collision_probe_max) |index| {
        if (found == names.len) break;

        var probe_buffer: [16]u8 = undefined;
        const probe = try std.mem.print(&probe_buffer, "n{d}", .{index});
        if (context.hash(probe) & mask != bucket) continue;

        names[found] = try std.mem.print(&buffers[found], "{s}", .{probe});
        found += 1;
    }

    try std.testing.expectEqual(names.len, found);

    for (names) |name| try std.testing.expectEqual(bucket, context.hash(name) & mask);

    return names;
}

fn colliding_project(
    project: *Project,
    gpa: std.mem.Allocator,
    limits: *const Store.Limits,
    names: *const [3][]const u8,
) !void {
    assert(limits.file_count_max == names.len + 1);

    try project.store.init(gpa, limits, .reject);
    errdefer project.store.deinit(gpa);

    var source_buffer: [generated_bytes_max]u8 = undefined;

    const main_source = try std.mem.print(
        &source_buffer,
        "from a import {s}\nfrom b import {s}\nfrom c import {s}\n",
        .{ names[0], names[1], names[2] },
    );

    _ = try project.store.insert(hash_of("main"), .of(.python), main_source);

    for (names, 0..) |name, index| {
        var key_buffer: [16]u8 = undefined;
        const key = try std.mem.print(&key_buffer, "{c}", .{module_letter(@intCast(index))});
        var module_buffer: [generated_bytes_max]u8 = undefined;

        const source = try std.mem.print(
            &module_buffer,
            "{s} = 1\n{s}_other = 2\n",
            .{ name, name },
        );

        _ = try project.store.insert(hash_of(key), .of(.python), source);
    }

    project.graph = try .init(gpa, .{
        .edge_count_max = 64,
        .file_count_max = limits.file_count_max,
    });

    errdefer project.graph.deinit(gpa);

    try project.graph.build(&project.store, SpecifierResolver, &.{});
}

test "names sharing a hash bucket each resolve to their own fact and declaration" {
    const gpa = std.testing.allocator;
    const limits = limits_of(&.{.{ .language = .python, .slots = 4 }});
    const mask = std.math.ceilPowerOfTwoAssert(u32, limits.front.semantic.?.fact_count_max * 2) - 1;
    var buffers: [3][16]u8 = undefined;
    const names = try colliding_names(&buffers, mask);
    var project: Project = undefined;

    try colliding_project(&project, gpa, &limits, &names);
    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");

    for (names, 0..) |name, index| {
        var key_buffer: [16]u8 = undefined;
        const key = try std.mem.print(&key_buffer, "{c}", .{module_letter(@intCast(index))});
        const module = file_of(store, key);
        const found = resolve.target_of(store, &project.graph, main, name);

        try std.testing.expectEqual(@as(u32, @intCast(index)), store.forward_of(main, name).?);
        try std.testing.expectEqual(module, found.binding.file);
        try std.testing.expectEqual(store.declaration_of(module, name).?, found.binding.index);
    }

    try std.testing.expectEqual(null, store.forward_of(main, "n1"));
}

test "removing a literal from all excludes it from star import provision" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .python, &.{
        .{ .key = "main", .source = "from mod import *\n" },
        .{
            .key = "mod",
            .source = "__all__ = [\"a\", \"b\"]\n__all__.remove(\"b\")\na = b = 1\n",
        },
    });

    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main");
    const mod = file_of(store, "mod");
    const expected_a: Target = .{ .binding = .init(mod, store.declaration_of(mod, "a").?) };

    try std.testing.expectEqual(expected_a, resolve.target_of(store, &project.graph, main, "a"));
    try std.testing.expectEqual(
        Target.missing,
        resolve.target_of(store, &project.graph, main, "b"),
    );
    try std.testing.expectEqual(
        Target.missing,
        resolve.target_of(store, &project.graph, main, "other"),
    );
}

test "a zig alias through quoted and nested container members follows its target" {
    const gpa = std.testing.allocator;
    var project: Project = undefined;

    try sourced_project(&project, gpa, .zig, &.{
        .{
            .key = "sub.zig",
            .source = "pub const val = 9;\n",
        },
        .{
            .key = "a.zig",
            .source = "pub const @\"odd name\" = 1;\n" ++
                "pub const @\"a.b\" = struct {\n" ++
                "    pub const @\"c.d\" = 2;\n" ++
                "};\n" ++
                "pub const Inner = struct {\n" ++
                "    pub const sub = @import(\"sub.zig\");\n" ++
                "    pub const direct = @import(\"sub.zig\").val;\n" ++
                "    pub const alias = sub.val;\n" ++
                "};\n",
        },
        .{
            .key = "main.zig",
            .source = "const a = @import(\"a.zig\");\n" ++
                "const odd = a.@\"odd name\";\n" ++
                "const dotted = @import(\"a.zig\").@\"a.b\".@\"c.d\";\n" ++
                "const sub_mod = a.Inner.sub;\n" ++
                "const sub_val = a.Inner.sub.val;\n" ++
                "const sub_direct = a.Inner.direct;\n" ++
                "const sub_alias = a.Inner.alias;\n",
        },
    });

    defer project.deinit(gpa);

    const store = &project.store;
    const main = file_of(store, "main.zig");
    const a_file = file_of(store, "a.zig");
    const sub_file = file_of(store, "sub.zig");
    const sub_value: Target = .{
        .binding = .init(sub_file, store.declaration_of(sub_file, "val").?),
    };
    const a_odd: Target = .{
        .binding = .init(a_file, store.declaration_of(a_file, "@\"odd name\"").?),
    };

    try std.testing.expectEqual(a_odd, resolve.target_of(store, &project.graph, main, "odd"));
    try std.testing.expectEqual(
        Target{ .module = sub_file },
        resolve.target_of(store, &project.graph, main, "sub_mod"),
    );

    try std.testing.expectEqual(
        sub_value,
        resolve.target_of(store, &project.graph, main, "sub_val"),
    );

    try std.testing.expectEqual(
        sub_value,
        resolve.target_of(store, &project.graph, main, "sub_direct"),
    );
    try std.testing.expectEqual(
        sub_value,
        resolve.target_of(store, &project.graph, main, "sub_alias"),
    );

    const dotted = resolve.target_of(store, &project.graph, main, "dotted");

    try std.testing.expectEqual(a_file, dotted.binding.file);
    try std.testing.expect(dotted.binding.index != store.declaration_of(a_file, "@\"a.b\"").?);
}
