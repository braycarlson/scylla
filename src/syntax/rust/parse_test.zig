const std = @import("std");
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Structure = @import("../tree.zig").Structure;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const lex = @import("lex.zig").lex;
const raw_of = @import("../raw.zig").raw_of;
const Parser = @import("parse.zig").Parser;
const assert = std.debug.assert;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

fn test_parse_diagnostics(
    gpa: std.mem.Allocator,
    source: []const u8,
    kind_first: *?Diagnostic.Kind,
) !u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(source.len > 0);

    var tokens: Tokens = try .init(gpa, 1_024);
    defer tokens.deinit(gpa);

    try lex(source, &tokens);

    var raw: ArrayType(Kind) = try .init(gpa, 1_024);
    defer raw.deinit(gpa);

    try raw_of(Kind, tokens.slice(), &raw);

    var events: Events = undefined;

    try events.init(gpa, 4_096);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 64, .node_count_max = 1_024 });
    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    const outcome = parser.build(source, tokens.slice(), raw.const_slice(), &events, &tree);

    try std.testing.expectEqual(Structure.complete, outcome);

    const diagnostics = tree.diagnostic_slice();

    kind_first.* = if (diagnostics.len > 0) diagnostics[0].kind else null;

    const count: u32 = @intCast(diagnostics.len);

    assert(count <= 64);

    return count;
}

test "missing initializers after equals report expected_expression" {
    const gpa = std.testing.allocator;

    const broken = [_][]const u8{
        "fn main() { let x = ; }\n",
        "fn main() { let x: u8 = ; }\n",
        "fn main() { let Some(x) = ; }\n",
        "fn main() { let x = else { return; }; }\n",
        "fn main() { let x = }\n",
        "static X: u8 = ;\n",
        "const X: u8 = ;\n",
        "const X: u8 =",
        "const X<T>: u8 = where T: Copy;\n",
        "trait T { const X: u8 = ; }\n",
        "impl S { const X: u8 = ; }\n",
        "enum E { A = }\n",
        "struct S { a: u8 = }\n",
    };

    for (broken) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expect(count > 0);
        try std.testing.expectEqual(@as(?Diagnostic.Kind, .expected_expression), first);
    }

    const valid = [_][]const u8{
        "fn main() { let x; let y = 1; let Some(z) = y else { return; }; }\n",
        "trait T { const X: u8; const Y: u8 = 1; }\n",
        "unsafe extern \"C\" { static X: u8; }\n",
        "static X: u8 = 1;\nconst Y: u8 = 2;\n",
        "enum E { A, B = 1, _ = .. }\n",
        "struct S { a: u8 = 1 }\n",
    };

    for (valid) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expectEqual(@as(u32, 0), count);
    }
}

test "misplaced inner attributes and inner doc comments report errors" {
    const gpa = std.testing.allocator;

    const broken = [_][]const u8{
        "pub fn a() {}\n#![allow(unused)]\npub fn b() {}\n",
        "pub fn a() {\n    let x = 1;\n    #![allow(unused)]\n}\n",
        "impl S {\n    fn a() {}\n    #![allow(unused)]\n    fn b() {}\n}\n",
        "#[inline]\n#![allow(unused)]\npub fn a() {}\n",
        "/// Doc.\n#![allow(unused)]\npub fn a() {}\n",
        "pub fn a() {}\n//! Doc.\npub fn b() {}\n",
        "pub fn a() {}\n/*! Doc. */\npub fn b() {}\n",
        "pub fn a() {\n    let x = 1;\n    //! Doc.\n}\n",
        "struct S {\n    //! Doc.\n    a: u8,\n}\n",
        "struct S {\n    #![allow(unused)]\n    a: u8,\n}\n",
        "fn f() { let _ = S { //! Doc.\n    a: 1 }; }\n",
        "/// Outer.\n//! Inner.\npub fn a() {}\n",
        "#[inline]\n//! Inner.\npub fn a() {}\n",
        "fn f(c: bool) { if c { #![allow(unused)] } }\n",
        "fn f(c: bool) { if c {} else { //! Doc.\n } }\n",
        "fn f(x: Option<u8>) { let Some(_) = x else { #![allow(unused)] return; }; }\n",
    };

    for (broken) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expect(count > 0);
    }

    const valid = [_][]const u8{
        "//! Crate doc.\n#![allow(unused)]\npub fn a() {}\n",
        "#![allow(unused)]\n//! Crate doc.\npub fn a() {}\n",
        "//! Crate doc.\n/// Item doc.\npub fn a() {}\n",
        "mod m {\n    //! Mod doc.\n    #![allow(unused)]\n    fn a() {}\n}\n",
        "fn f() {\n    #![allow(unused)]\n    //! Block doc.\n    let x = 1;\n}\n",
        "impl S {\n    #![allow(unused)]\n    //! Impl doc.\n    fn a() {}\n}\n",
        "trait T {\n    #![allow(unused)]\n    //! Trait doc.\n    fn a();\n}\n",
        "unsafe extern \"C\" {\n    #![allow(unused)]\n    //! Extern doc.\n    fn a();\n}\n",
        "fn f(x: u8) {\n    match x {\n        #![allow(unused)]\n" ++
            "        //! Match doc.\n        _ => {}\n    }\n}\n",
        "fn f() { m! { //! Inside macro.\n }; }\n",
    };

    for (valid) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expectEqual(@as(u32, 0), count);
    }
}

test "dangling outer attributes and outer doc comments report errors" {
    const gpa = std.testing.allocator;

    const broken = [_][]const u8{
        "pub fn f() {\n    let x = 1;\n    /// Doc.\n}\n",
        "pub fn f() {\n    let x = 1;\n    /** Doc. */\n}\n",
        "struct S {\n    a: u8,\n    /// Doc.\n}\n",
        "enum E {\n    A,\n    /// Doc.\n}\n",
        "trait T {\n    fn a();\n    /// Doc.\n}\n",
        "impl S {\n    fn a() {}\n    /// Doc.\n}\n",
        "fn f(x: u8) {\n    match x {\n        _ => {},\n        /// Doc.\n    }\n}\n",
        "pub fn a() {}\n#[inline]\n",
        "pub fn a() {}\n/// Doc.\n",
        "fn f() {\n    #[allow(unused)]\n    ;\n}\n",
        "fn f() {\n    /// Doc.\n    ;\n}\n",
        "fn f<T, #[allow(unused)]>() {}\n",
        "fn f() { let _ = S { a: 1, #[allow(unused)] }; }\n",
        "fn f(s: S) { let S { a, #[allow(unused)] } = s; }\n",
    };

    for (broken) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expect(count > 0);
    }

    const valid = [_][]const u8{
        "pub fn f() {\n    let x = 1;\n    //// Not doc.\n    /***/\n    /**/\n}\n",
        "pub fn f() -> u8 {\n    /// Doc.\n    1\n}\n",
        "fn f() { m!(/// Inside macro.\n); }\n",
    };

    for (valid) |source| {
        var first: ?Diagnostic.Kind = null;
        const count = try test_parse_diagnostics(gpa, source, &first);

        try std.testing.expectEqual(@as(u32, 0), count);
    }
}
