const std = @import("std");
const Case = @import("rust_test.zig").Case;
const Runner = @import("rust_test.zig").Runner;

test "a one-line tuple field list drops its trailing comma, as rustfmt prints it" {
    const cases = [_]Case{
        .{ .source = "struct T(u32,);\n", .wanted = "struct T(u32);\n" },
        .{
            .source = "struct T(pub u32, pub(crate) u64,);\n",
            .wanted = "struct T(pub u32, pub(crate) u64);\n",
        },
        .{
            .source = "enum E { D(u32,) }\n",
            .wanted = "enum E {\n" ++
                "    D(u32),\n" ++
                "}\n",
        },
        .{
            .source = "enum E { D(u32, u64,), F { a: u32 } }\n",
            .wanted = "enum E {\n" ++
                "    D(u32, u64),\n" ++
                "    F { a: u32 },\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line tuple type drops its trailing comma unless it holds one element" {
    const cases = [_]Case{
        .{ .source = "type A = (u32, u64,);\n", .wanted = "type A = (u32, u64);\n" },
        .{ .source = "type B = (u32,);\n", .wanted = "type B = (u32,);\n" },
        .{ .source = "impl Tr for (A, B,) {}\n", .wanted = "impl Tr for (A, B) {}\n" },
        .{
            .source = "fn f() {\n" ++
                "    let a: [(u32, u32,); 2] = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a: [(u32, u32); 2] = x;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line tuple expression or pattern drops its trailing comma unless it holds one element" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let a = (1, 2,);\n" ++
                "    let b = (1,);\n" ++
                "    let c = (..,);\n" ++
                "    g((1, 2,));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = (1, 2);\n" ++
                "    let b = (1,);\n" ++
                "    let c = (..,);\n" ++
                "    g((1, 2));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let (a, b,) = x;\n" ++
                "    let (c,) = y;\n" ++
                "    let (..,) = z;\n" ++
                "    let (d, ..,) = w;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let (a, b) = x;\n" ++
                "    let (c,) = y;\n" ++
                "    let (..) = z;\n" ++
                "    let (d, ..) = w;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        (a, b,) | (b, a,) => {}\n" ++
                "    }\n" ++
                "    for (a, b,) in x {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        (a, b) | (b, a) => {}\n" ++
                "    }\n" ++
                "    for (a, b) in x {}\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line tuple struct or slice pattern drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let T(a, b,) = t;\n" ++
                "    let S(_,) = s;\n" ++
                "    let U(a, ..,) = u;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let T(a, b) = t;\n" ++
                "    let S(_) = s;\n" ++
                "    let U(a, ..) = u;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Some(y,) => {}\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Some(y) => {}\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let [a, b,] = s;\n" ++
                "    let [c, ..,] = t;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let [a, b] = s;\n" ++
                "    let [c, ..] = t;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line argument list drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    g(a, b,);\n" ++
                "    x.g(a,);\n" ++
                "    x.0.f(a,).g(b,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(a, b);\n" ++
                "    x.g(a);\n" ++
                "    x.0.f(a).g(b);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let a = f::<u8>(1,);\n" ++
                "    let b = <S as T<u8>>::f(1,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = f::<u8>(1);\n" ++
                "    let b = <S as T<u8>>::f(1);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let _ = f()(1)(1, 2,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let _ = f()(1)(1, 2);\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line parameter list drops its trailing comma after a variadic or in a closure" {
    const cases = [_]Case{
        .{
            .source = "extern \"C\" {\n" ++
                "    fn p(a: u8, ...,);\n" ++
                "}\n",
            .wanted = "extern \"C\" {\n" ++
                "    fn p(a: u8, ...);\n" ++
                "}\n",
        },
        .{
            .source = "unsafe extern \"C\" fn f(a: u8, ...,) {}\n",
            .wanted = "unsafe extern \"C\" fn f(a: u8, ...) {}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let c = |a, b,| a + b;\n" ++
                "    let d = move |a,| a;\n" ++
                "    let e = |a: u32,| -> u32 { a };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let c = |a, b| a + b;\n" ++
                "    let d = move |a| a;\n" ++
                "    let e = |a: u32| -> u32 { a };\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line function pointer or Fn sugar list drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "type F = fn(u32, u64,) -> u32;\n",
            .wanted = "type F = fn(u32, u64) -> u32;\n",
        },
        .{ .source = "type G = fn(u32,) -> u32;\n", .wanted = "type G = fn(u32) -> u32;\n" },
        .{
            .source = "type H = Box<dyn Fn(u32, u64,) -> u32>;\n",
            .wanted = "type H = Box<dyn Fn(u32, u64) -> u32>;\n",
        },
        .{
            .source = "struct S {\n" ++
                "    f: fn(u32,),\n" ++
                "}\n",
            .wanted = "struct S {\n" ++
                "    f: fn(u32),\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line attribute argument list drops its trailing comma at its top level only" {
    const cases = [_]Case{
        .{
            .source = "#[derive(Debug, Clone,)]\n" ++
                "struct S;\n",
            .wanted = "#[derive(Debug, Clone)]\n" ++
                "struct S;\n",
        },
        .{
            .source = "#[allow(dead_code,)]\n" ++
                "fn f() {}\n",
            .wanted = "#[allow(dead_code)]\n" ++
                "fn f() {}\n",
        },
        .{ .source = "#![allow(dead_code,)]\n", .wanted = "#![allow(dead_code)]\n" },
        .{
            .source = "#[cfg(unix, windows,)]\n" ++
                "fn f() {}\n",
            .wanted = "#[cfg(unix, windows)]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[foo(a, bar(b,),)]\n" ++
                "fn f() {}\n",
            .wanted = "#[foo(a, bar(b,))]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[serde(rename = \"a\",)]\n" ++
                "struct S;\n",
            .wanted = "#[serde(rename = \"a\")]\n" ++
                "struct S;\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "an attribute that is no meta item keeps its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "#[cfg(any(unix, windows,))]\n" ++
                "fn f() {}\n",
            .wanted = "#[cfg(any(unix, windows,))]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[foo(a = b,)]\n" ++
                "fn f() {}\n",
            .wanted = "#[foo(a = b,)]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[foo(a = -1,)]\n" ++
                "fn f() {}\n",
            .wanted = "#[foo(a = -1,)]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[foo(a = (1, 2),)]\n" ++
                "fn f() {}\n",
            .wanted = "#[foo(a = (1, 2),)]\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "#[foo(a /* c */,)]\n" ++
                "fn f() {}\n",
            .wanted = "#[foo(a /* c */,)]\n" ++
                "fn f() {}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line array or vec macro drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let a = [1, 2, 3,];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = [1, 2, 3];\n" ++
                "}\n",
        },
        .{ .source = "const C: [u8; 2] = [1, 2,];\n", .wanted = "const C: [u8; 2] = [1, 2];\n" },
        .{
            .source = "fn f() {\n" ++
                "    vec![1, 2,];\n" ++
                "    let x = vec![1, 2,].len();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    vec![1, 2];\n" ++
                "    let x = vec![1, 2].len();\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a macro other than a bare vec keeps its trailing comma" {
    const source = "fn f() {\n" ++
        "    foo![1, 2,];\n" ++
        "    let x = std::vec![1, 2,];\n" ++
        "    println!(\"{}\", a,);\n" ++
        "    foo!(vec![1, 2,]);\n" ++
        "}\n";

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    try std.testing.expectEqualStrings(source, try runner.format(source));
    try std.testing.expectEqualStrings(source, try runner.format(source));
}

test "a one-line struct literal, struct pattern, or struct variant drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let s = S { a: 1, b: 2, };\n" ++
                "    let t = S { a, b, };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let s = S { a: 1, b: 2 };\n" ++
                "    let t = S { a, b };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let S { a, b, } = s;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let S { a, b } = s;\n" ++
                "}\n",
        },
        .{
            .source = "enum E { F { a: u32, } }\n",
            .wanted = "enum E {\n" ++
                "    F { a: u32 },\n" ++
                "}\n",
        },
        .{
            .source = "struct S { a: u32, }\n",
            .wanted = "struct S {\n" ++
                "    a: u32,\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a trailing comma beside a comment on one line drops as rustfmt drops it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = foo(a, b, /* c */);\n" ++
                "    let y = foo(a, b /* c */,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = foo(a, b /* c */);\n" ++
                "    let y = foo(a, b /* c */);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    vec![1, 2, /* c */];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    vec![1, 2 /* c */];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a list whose trailing comma shares the line of its close joins without the comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = foo(\n" ++
                "        a,\n" ++
                "        b,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = foo(a, b);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = (\n" ++
                "        a,\n" ++
                "        b,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = (a, b);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![\n" ++
                "        1, 2,];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![1, 2];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line list too wide for its line breaks with a trailing comma" {
    const cases = [_]Case{
        .{
            .source = "struct T(pub SomeLongTypeName, pub AnotherLongTypeName, pub " ++
                "YetAnotherLongTypeName, pub FinalTypeName,);\n",
            .wanted = "struct T(\n" ++
                "    pub SomeLongTypeName,\n" ++
                "    pub AnotherLongTypeName,\n" ++
                "    pub YetAnotherLongTypeName,\n" ++
                "    pub FinalTypeName,\n" ++
                ");\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let a = (some_long_value_name, another_long_value_name, " ++
                "yet_another_long_value_name_here,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = (\n" ++
                "        some_long_value_name,\n" ++
                "        another_long_value_name,\n" ++
                "        yet_another_long_value_name_here,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    some_function_name(some_long_argument_name, another_long" ++
                "_argument_name, yet_another_one_here,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    some_function_name(\n" ++
                "        some_long_argument_name,\n" ++
                "        another_long_argument_name,\n" ++
                "        yet_another_one_here,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "#[cfg(any(target_os = \"linux\", target_os = \"macos\", target_o" ++
                "s = \"freebsd\", target_os = \"openbsd\",))]\n" ++
                "fn f() {}\n",
            .wanted = "#[cfg(any(\n" ++
                "    target_os = \"linux\",\n" ++
                "    target_os = \"macos\",\n" ++
                "    target_os = \"freebsd\",\n" ++
                "    target_os = \"openbsd\",\n" ++
                "))]\n" ++
                "fn f() {}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line rustfmt leaves alone keeps its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = foo.bar(a, b,).baz(\"a very long string literal t" ++
                "hat is going to exceed the maximum width of the line even on" ++
                " its own line yes\");\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = foo.bar(a, b,).baz(\"a very long string literal t" ++
                "hat is going to exceed the maximum width of the line even on" ++
                " its own line yes\");\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo(a, b,).bar(\"a very long string literal that is going" ++
                " to exceed the maximum width of the line even on its own lin" ++
                "e yes\").baz(c, d,);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(a, b,).bar(\"a very long string literal that is going" ++
                " to exceed the maximum width of the line even on its own lin" ++
                "e yes\").baz(c, d,);\n" ++
                "}\n",
        },
        .{
            .source = "#[rustfmt::skip]\n" ++
                "fn f() {\n" ++
                "    if a { if b { if c { if d { match x { _ => {   foo(1, 2 " ++
                " ,); } } } } } }\n" ++
                "}\n",
            .wanted = "#[rustfmt::skip]\n" ++
                "fn f() {\n" ++
                "    if a { if b { if c { if d { match x { _ => {   foo(1, 2 " ++
                " ,); } } } } } }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a list inside macro arguments keeps its trailing comma when it joins, as rustfmt keeps it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    assert_eq!(\n" ++
                "        x,\n" ++
                "        Span::new(\n" ++
                "            a,\n" ++
                "            b,\n" ++
                "        )\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    assert_eq!(x, Span::new(a, b,));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!((\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    ));\n" ++
                "    foo!([\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    ]);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!((a, b,));\n" ++
                "    foo!([a, b,]);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(x.bar(\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    ));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(x.bar(a, b,));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(S {\n" ++
                "        a: 1,\n" ++
                "    });\n" ++
                "    let v = vec![foo(\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    )];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(S { a: 1 });\n" ++
                "    let v = vec![foo(a, b)];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical list ending in a rest pattern takes a trailing comma unless a brace closes it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let Foo(\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding_name,\n" ++
                "        ..\n" ++
                "    ) = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let Foo(\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding_name,\n" ++
                "        ..,\n" ++
                "    ) = x;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let [\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding_name,\n" ++
                "        ..\n" ++
                "    ] = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let [\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding_name,\n" ++
                "        ..,\n" ++
                "    ] = x;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let Foo {\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding,\n" ++
                "        ..\n" ++
                "    } = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let Foo {\n" ++
                "        some_long_binding_name_here,\n" ++
                "        another_long_binding_name_here,\n" ++
                "        yet_another_binding,\n" ++
                "        ..\n" ++
                "    } = x;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a sole argument too long for its line takes a trailing comma on a line of its own" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = Text::new(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or right sides.\"\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Text::new(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or ri" ++
                "ght sides.\",\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = [\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or right sides.\"\n" ++
                "    ];\n" ++
                "    let y = foo::<T>(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or right sides.\"\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = [\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or ri" ++
                "ght sides.\",\n" ++
                "    ];\n" ++
                "    let y = foo::<T>(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or ri" ++
                "ght sides.\",\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let y = foo!(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or right sides.\"\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let y = foo!(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off the left or right sides.\"\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a hugged last argument after a turbofish drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    server.notification::<DidChangeTextDocumentNotification>(\n" ++
                "        DidChangeTextDocumentParams {\n" ++
                "            text_document: VersionedTextDocumentIdentifier {" ++
                " version: 0 },\n" ++
                "            content_changes: Vec::new(),\n" ++
                "        },\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    server.notification::<DidChangeTextDocumentNotification>" ++
                "(DidChangeTextDocumentParams {\n" ++
                "        text_document: VersionedTextDocumentIdentifier { version: 0 },\n" ++
                "        content_changes: Vec::new(),\n" ++
                "    });\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    notification::<DidChangeTextDocumentNotification>(\n" ++
                "        DidChangeTextDocumentParams {\n" ++
                "            text_document: VersionedTextDocumentIdentifier {" ++
                " version: 0 },\n" ++
                "            content_changes: Vec::new(),\n" ++
                "        },\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    notification::<DidChangeTextDocumentNotification>(DidCha" ++
                "ngeTextDocumentParams {\n" ++
                "        text_document: VersionedTextDocumentIdentifier { version: 0 },\n" ++
                "        content_changes: Vec::new(),\n" ++
                "    });\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a where clause on lines of its own takes a trailing comma before a function body" {
    const cases = [_]Case{
        .{
            .source = "fn foo<T>(t: T) -> T\n" ++
                "where\n" ++
                "    T: Copy + Clone\n" ++
                "{\n" ++
                "    t\n" ++
                "}\n",
            .wanted = "fn foo<T>(t: T) -> T\n" ++
                "where\n" ++
                "    T: Copy + Clone,\n" ++
                "{\n" ++
                "    t\n" ++
                "}\n",
        },
        .{
            .source = "fn foo<T, U>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Iterator<Item = u32>\n" ++
                "{}\n",
            .wanted = "fn foo<T, U>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Iterator<Item = u32>,\n" ++
                "{\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a where clause on lines of its own takes a trailing comma before a type or impl body" {
    const cases = [_]Case{
        .{
            .source = "struct S<T>\n" ++
                "where\n" ++
                "    T: Copy\n" ++
                "{\n" ++
                "    t: T,\n" ++
                "}\n",
            .wanted = "struct S<T>\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "    t: T,\n" ++
                "}\n",
        },
        .{
            .source = "enum E<T>\n" ++
                "where\n" ++
                "    T: Copy\n" ++
                "{\n" ++
                "    A(T),\n" ++
                "}\n",
            .wanted = "enum E<T>\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "    A(T),\n" ++
                "}\n",
        },
        .{
            .source = "trait Tr<T>: Sized\n" ++
                "where\n" ++
                "    T: Copy\n" ++
                "{\n" ++
                "    fn f();\n" ++
                "}\n",
            .wanted = "trait Tr<T>: Sized\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "    fn f();\n" ++
                "}\n",
        },
        .{
            .source = "impl<T> Foo for Bar<T>\n" ++
                "where\n" ++
                "    T: Copy\n" ++
                "{\n" ++
                "    fn f() {}\n" ++
                "}\n",
            .wanted = "impl<T> Foo for Bar<T>\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "    fn f() {}\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a where clause predicate holding a bracket group takes the trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn foo<const N: usize>()\n" ++
                "where\n" ++
                "    [u8; N]: Sized\n" ++
                "{\n" ++
                "}\n",
            .wanted = "fn foo<const N: usize>()\n" ++
                "where\n" ++
                "    [u8; N]: Sized,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn for_trait<F>()\n" ++
                "where\n" ++
                "   for<'a> F: Fn(&'a str)\n" ++
                "{ }\n",
            .wanted = "fn for_trait<F>()\n" ++
                "where\n" ++
                "    for<'a> F: Fn(&'a str),\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn foo()\n" ++
                "where\n" ++
                "   'a: 'b + 'c,\n" ++
                "   <T as Iterator>::Item: 'a\n" ++
                "{}\n",
            .wanted = "fn foo()\n" ++
                "where\n" ++
                "    'a: 'b + 'c,\n" ++
                "    <T as Iterator>::Item: 'a,\n" ++
                "{\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a where clause ended by a semicolon or already holding its comma stays as it is" {
    const cases = [_]Case{
        .{
            .source = "trait Tr {\n" ++
                "    fn f<T>(t: T)\n" ++
                "    where\n" ++
                "        T: Copy;\n" ++
                "}\n",
            .wanted = "trait Tr {\n" ++
                "    fn f<T>(t: T)\n" ++
                "    where\n" ++
                "        T: Copy;\n" ++
                "}\n",
        },
        .{
            .source = "struct S<T>(T)\n" ++
                "where\n" ++
                "    T: Copy;\n",
            .wanted = "struct S<T>(T)\n" ++
                "where\n" ++
                "    T: Copy;\n",
        },
        .{
            .source = "fn foo<T>(t: T)\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "}\n",
            .wanted = "fn foo<T>(t: T)\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "an impl with no items and one where predicate keeps the predicate without a comma" {
    const cases = [_]Case{
        .{
            .source = "impl<E: EventPattern, Out, T> ObserverSystem<E, Out> for T where\n" ++
                "    T: System<In = On<'static, E>, Out = Out> + Send + 'static\n" ++
                "{\n" ++
                "}\n",
            .wanted = "impl<E: EventPattern, Out, T> ObserverSystem<E, Out> for T where\n" ++
                "    T: System<In = On<'static, E>, Out = Out> + Send + 'static\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "impl<T> Foooooooooooooooooooooooooooooooooooo for Baaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaar<T> where\n" ++
                "    T: Coooooooooopy<A, B>\n" ++
                "{\n" ++
                "}\n",
            .wanted = "impl<T> Foooooooooooooooooooooooooooooooooooo for Baaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaar<T> where\n" ++
                "    T: Coooooooooopy<A, B>\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "impl<T> Foo for Bar<T>\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Clone\n" ++
                "{\n" ++
                "}\n",
            .wanted = "impl<T> Foo for Bar<T>\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Clone,\n" ++
                "{\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a body brace after a header with no where clause takes no comma" {
    const cases = [_]Case{
        .{
            .source = "fn f<T>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "}\n" ++
                "\n" ++
                "impl<'w, 's, D: ReadOnlyQueryData, F: QueryFilter, E: Entity" ++
                "Equivalent + Sync>\n" ++
                "    QueryParManyIter<'w, 's, D, F, E>\n" ++
                "{\n" ++
                "    fn g() {}\n" ++
                "}\n",
            .wanted = "fn f<T>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "{\n" ++
                "}\n" ++
                "\n" ++
                "impl<'w, 's, D: ReadOnlyQueryData, F: QueryFilter, E: Entity" ++
                "Equivalent + Sync>\n" ++
                "    QueryParManyIter<'w, 's, D, F, E>\n" ++
                "{\n" ++
                "    fn g() {}\n" ++
                "}\n",
        },
        .{
            .source = "#[expect(clippy::disallowed_types, reason = \"generic allows " ++
                "for `FxHashMap`\")]\n" ++
                "impl<V: UpmapFromRaFixture, S: BuildHasher + Default> UpmapFromRaFixture\n" ++
                "    for std::collections::HashMap<FileId, V, S>\n" ++
                "{\n" ++
                "    fn g() {}\n" ++
                "}\n",
            .wanted = "#[expect(clippy::disallowed_types, reason = \"generic allows " ++
                "for `FxHashMap`\")]\n" ++
                "impl<V: UpmapFromRaFixture, S: BuildHasher + Default> UpmapFromRaFixture\n" ++
                "    for std::collections::HashMap<FileId, V, S>\n" ++
                "{\n" ++
                "    fn g() {}\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical parameter list ending in a C variadic takes no trailing comma" {
    const cases = [_]Case{
        .{
            .source = "type F = extern \"C\" fn(\n" ++
                "    schema: *const SecretSchema,\n" ++
                "    cancellable: *mut GCancellable,\n" ++
                "    error: *mut *mut GError,\n" ++
                "    ...\n" ++
                ") -> gboolean;\n",
            .wanted = "type F = extern \"C\" fn(\n" ++
                "    schema: *const SecretSchema,\n" ++
                "    cancellable: *mut GCancellable,\n" ++
                "    error: *mut *mut GError,\n" ++
                "    ...\n" ++
                ") -> gboolean;\n",
        },
        .{
            .source = "unsafe extern \"C\" {\n" ++
                "    fn secret_password_store_sync(\n" ++
                "        schema: *const SecretSchema,\n" ++
                "        collection: *const gchar,\n" ++
                "        label: *const gchar,\n" ++
                "        ...\n" ++
                "    ) -> gboolean;\n" ++
                "}\n",
            .wanted = "unsafe extern \"C\" {\n" ++
                "    fn secret_password_store_sync(\n" ++
                "        schema: *const SecretSchema,\n" ++
                "        collection: *const gchar,\n" ++
                "        label: *const gchar,\n" ++
                "        ...\n" ++
                "    ) -> gboolean;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a sole argument rustfmt overflows takes no added comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    if b {\n" ++
                "        if c {\n" ++
                "            if d {\n" ++
                "                if e {\n" ++
                "                    return Err(\n" ++
                "                        meta.error(format_args!(\"unknown ser" ++
                "de variant attribute `{}`\", path))\n" ++
                "                    );\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if b {\n" ++
                "        if c {\n" ++
                "            if d {\n" ++
                "                if e {\n" ++
                "                    return Err(\n" ++
                "                        meta.error(format_args!(\"unknown ser" ++
                "de variant attribute `{}`\", path))\n" ++
                "                    );\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if a {\n" ++
                "        if b {\n" ++
                "            if c {\n" ++
                "                if d {\n" ++
                "                    if e {\n" ++
                "                        if g {\n" ++
                "                            return Err(\n" ++
                "                                (previous_summary.package_id" ++
                "(), ConflictReason::Semver).into()\n" ++
                "                            );\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if a {\n" ++
                "        if b {\n" ++
                "            if c {\n" ++
                "                if d {\n" ++
                "                    if e {\n" ++
                "                        if g {\n" ++
                "                            return Err(\n" ++
                "                                (previous_summary.package_id" ++
                "(), ConflictReason::Semver).into()\n" ++
                "                            );\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a sole argument too long for a chain or spelled as bytes takes no added comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off.\"\n" ++
                "    ).unwrap();\n" ++
                "    let y = from_str(\n" ++
                "        r#\"{\"name\":\"a\",\"vers\":\"0.0.1\",\"deps\":[],\"cksum\":\"bae" ++
                "3\",\"features\":{\"test\":[\"k\",\"q\"]},\"links\":\"a-sys\"}\"#\n" ++
                "    ).unwrap();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off.\"\n" ++
                "    ).unwrap();\n" ++
                "    let y = from_str(\n" ++
                "        r#\"{\"name\":\"a\",\"vers\":\"0.0.1\",\"deps\":[],\"cksum\":\"bae" ++
                "3\",\"features\":{\"test\":[\"k\",\"q\"]},\"links\":\"a-sys\"}\"#\n" ++
                "    ).unwrap();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        b\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        b\"xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\"\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a sole simple argument takes the trailing comma when it fits its line or is a string" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    if b {\n" ++
                "        if c {\n" ++
                "            if d {\n" ++
                "                if e {\n" ++
                "                    return Err(\n" ++
                "                        unknown_serde_variant_attribute_and_" ++
                "more_text_here_to_make_it_long_x\n" ++
                "                    );\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if b {\n" ++
                "        if c {\n" ++
                "            if d {\n" ++
                "                if e {\n" ++
                "                    return Err(\n" ++
                "                        unknown_serde_variant_attribute_and_" ++
                "more_text_here_to_make_it_long_x,\n" ++
                "                    );\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    some_function_name_that_is_rather_long_too_and_longer_st" ++
                "ill_and_more_and_more_xx(\n" ++
                "        Some::Path::VALUE\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    some_function_name_that_is_rather_long_too_and_longer_st" ++
                "ill_and_more_and_more_xx(\n" ++
                "        Some::Path::VALUE,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        r#\"{\"name\":\"a\",\"vers\":\"0.0.1\",\"deps\":[],\"cksum\":\"bae" ++
                "3\",\"features\":{\"test\":[\"k\",\"q\"]},\"links\":\"a-sys\"}\"#\n" ++
                "    );\n" ++
                "    let y = from_str(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off.\"\n" ++
                "    )?;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = from_str(\n" ++
                "        r#\"{\"name\":\"a\",\"vers\":\"0.0.1\",\"deps\":[],\"cksum\":\"bae" ++
                "3\",\"features\":{\"test\":[\"k\",\"q\"]},\"links\":\"a-sys\"}\"#,\n" ++
                "    );\n" ++
                "    let y = from_str(\n" ++
                "        \"Vertical movements disabled on each button, but you" ++
                " can still navigate between rows by going off.\",\n" ++
                "    )?;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a one-line struct literal or turbofish inside macro arguments drops its trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo!(x, S { a: 1, b: 2, }, y);\n" ++
                "    foo!(x, S { a, b, });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(x, S { a: 1, b: 2 }, y);\n" ++
                "    foo!(x, S { a, b });\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    assert_eq!(x, Foo::<A, B,>::new());\n" ++
                "    foo!(x, Vec::<A, B,>::new());\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    assert_eq!(x, Foo::<A, B>::new());\n" ++
                "    foo!(x, Vec::<A, B>::new());\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(x, |a| S { a, b, });\n" ++
                "    let v = vec![S { a: 1, }];\n" ++
                "    bar![Self { a, }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(x, |a| S { a, b });\n" ++
                "    let v = vec![S { a: 1 }];\n" ++
                "    bar![Self { a }];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a comma inside macro arguments rustfmt keeps stays in place" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo!(x, bar(a, b,));\n" ++
                "    foo!(x, [a, b,], (c, d,));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(x, bar(a, b,));\n" ++
                "    foo!(x, [a, b,], (c, d,));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2,\n" ++
                "    });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2,\n" ++
                "    });\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo! { S { a, b, } }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo! { S { a, b, } }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a broken parameter list puts its trailing comma before a line comment on the last parameter" {
    const cases = [_]Case{
        .{
            .source = "fn f(\n" ++
                "    some_long_parameter_name_one: u32,\n" ++
                "    some_long_parameter_name_two: u32,\n" ++
                "    some_long_parameter_name_three: u32 // c\n" ++
                ") {\n" ++
                "}\n",
            .wanted = "fn f(\n" ++
                "    some_long_parameter_name_one: u32,\n" ++
                "    some_long_parameter_name_two: u32,\n" ++
                "    some_long_parameter_name_three: u32, // c\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "trait T {\n" ++
                "    fn f(\n" ++
                "        some_long_parameter_name_one: u32,\n" ++
                "        some_long_parameter_name_two: u32,\n" ++
                "        some_long_parameter_name_three: u32 // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "trait T {\n" ++
                "    fn f(\n" ++
                "        some_long_parameter_name_one: u32,\n" ++
                "        some_long_parameter_name_two: u32,\n" ++
                "        some_long_parameter_name_three: u32, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f(\n" ++
                "    some_long_parameter_name_one: u32,\n" ++
                "    some_long_parameter_name_two: u32,\n" ++
                "    some_long_parameter_name_three: u32, // c\n" ++
                ") {\n" ++
                "}\n",
            .wanted = "fn f(\n" ++
                "    some_long_parameter_name_one: u32,\n" ++
                "    some_long_parameter_name_two: u32,\n" ++
                "    some_long_parameter_name_three: u32, // c\n" ++
                ") {\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line comment after the last argument of a broken call takes the comma before it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    x.foo(\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    x.foo(\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_one // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_one, // c\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line comment after the last element of a broken tuple or array takes the comma before it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = (\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = (\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = [\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two // c\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = [\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two, // c\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two // c\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![\n" ++
                "        some_long_argument_name_one,\n" ++
                "        some_long_argument_name_two, // c\n" ++
                "    ];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line comment after the last field of a broken tuple type or pattern takes the comma first" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let S(\n" ++
                "        some_long_binding_name_one,\n" ++
                "        some_long_binding_name_two // c\n" ++
                "    ) = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let S(\n" ++
                "        some_long_binding_name_one,\n" ++
                "        some_long_binding_name_two, // c\n" ++
                "    ) = x;\n" ++
                "}\n",
        },
        .{
            .source = "enum E {\n" ++
                "    V(\n" ++
                "        SomeLongTypeNameNumberOne,\n" ++
                "        SomeLongTypeNameNumberTwo // c\n" ++
                "    ),\n" ++
                "}\n",
            .wanted = "enum E {\n" ++
                "    V(\n" ++
                "        SomeLongTypeNameNumberOne,\n" ++
                "        SomeLongTypeNameNumberTwo, // c\n" ++
                "    ),\n" ++
                "}\n",
        },
        .{
            .source = "type T = (\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo // c\n" ++
                ");\n",
            .wanted = "type T = (\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo, // c\n" ++
                ");\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line comment after the last where predicate or match arm takes the comma before it" {
    const cases = [_]Case{
        .{
            .source = "fn f<T, U>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Copy // c\n" ++
                "{\n" ++
                "}\n",
            .wanted = "fn f<T, U>()\n" ++
                "where\n" ++
                "    T: Copy,\n" ++
                "    U: Copy, // c\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2 // c\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2, // c\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a block comment after the last item of a broken list takes the comma before it" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_number_one,\n" ++
                "        some_long_argument_name_number_two,\n" ++
                "        some_long_argument_name_number_three /* c */\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(\n" ++
                "        some_long_argument_name_number_one,\n" ++
                "        some_long_argument_name_number_two,\n" ++
                "        some_long_argument_name_number_three, /* c */\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3 /* c */\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3, /* c */\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2 /* c */\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2, /* c */\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line comment after the last field or import of a broken brace list takes the comma first" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2 // c\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2, // c\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "use a::{\n" ++
                "    some_long_module_name_number_one,\n" ++
                "    some_long_module_name_number_two // x\n" ++
                "};\n",
            .wanted = "use a::{\n" ++
                "    some_long_module_name_number_one,\n" ++
                "    some_long_module_name_number_two, // x\n" ++
                "};\n",
        },
        .{
            .source = "enum E {\n" ++
                "    V {\n" ++
                "        some_long_field_name_one: u32,\n" ++
                "        some_long_field_name_two: u32 // c\n" ++
                "    },\n" ++
                "}\n",
            .wanted = "enum E {\n" ++
                "    V {\n" ++
                "        some_long_field_name_one: u32,\n" ++
                "        some_long_field_name_two: u32, // c\n" ++
                "    },\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical struct literal without a trailing comma takes one unless it joins" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        #[cfg(x)]\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        #[cfg(x)]\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = S {\n" ++
                "        a: 1,\n" ++
                "        b: 2\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = S { a: 1, b: 2 };\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical struct literal holding another or ending in a rest takes the comma rustfmt gives" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: Inner {\n" ++
                "            some_long_field_name_four: 4,\n" ++
                "            some_long_field_name_five: 5\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: Inner {\n" ++
                "            some_long_field_name_four: 4,\n" ++
                "            some_long_field_name_five: 5,\n" ++
                "        },\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        ..some_long_base_expression\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        ..some_long_base_expression\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical struct pattern without a trailing comma takes one" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let Struct {\n" ++
                "        some_long_field_name_one,\n" ++
                "        some_long_field_name_two,\n" ++
                "        some_long_field_name_three\n" ++
                "    } = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let Struct {\n" ++
                "        some_long_field_name_one,\n" ++
                "        some_long_field_name_two,\n" ++
                "        some_long_field_name_three,\n" ++
                "    } = x;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Struct {\n" ++
                "            some_long_field_name_one,\n" ++
                "            some_long_field_name_two,\n" ++
                "            some_long_field_name_three\n" ++
                "        } => 1,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Struct {\n" ++
                "            some_long_field_name_one,\n" ++
                "            some_long_field_name_two,\n" ++
                "            some_long_field_name_three,\n" ++
                "        } => 1,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if let Struct {\n" ++
                "        some_long_field_name_one,\n" ++
                "        some_long_field_name_two,\n" ++
                "        some_long_field_name_three\n" ++
                "    } = x\n" ++
                "    {\n" ++
                "        y();\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if let Struct {\n" ++
                "        some_long_field_name_one,\n" ++
                "        some_long_field_name_two,\n" ++
                "        some_long_field_name_three,\n" ++
                "    } = x\n" ++
                "    {\n" ++
                "        y();\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical struct variant or guarded struct pattern without a trailing comma takes one" {
    const cases = [_]Case{
        .{
            .source = "enum E {\n" ++
                "    V {\n" ++
                "        some_long_field_name_one: u32,\n" ++
                "        some_long_field_name_two: u32\n" ++
                "    },\n" ++
                "}\n",
            .wanted = "enum E {\n" ++
                "    V {\n" ++
                "        some_long_field_name_one: u32,\n" ++
                "        some_long_field_name_two: u32,\n" ++
                "    },\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Struct {\n" ++
                "            some_long_field_name_one: 1,\n" ++
                "            some_long_field_name_two: 2,\n" ++
                "            some_long_field_name_three\n" ++
                "        } if y => 1,\n" ++
                "        _ => 2,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Struct {\n" ++
                "            some_long_field_name_one: 1,\n" ++
                "            some_long_field_name_two: 2,\n" ++
                "            some_long_field_name_three,\n" ++
                "        } if y => 1,\n" ++
                "        _ => 2,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical import group that keeps its comments takes a trailing comma" {
    const cases = [_]Case{
        .{
            .source = "use a::{\n" ++
                "    some_long_module_name_number_one, // x\n" ++
                "    some_long_module_name_number_two\n" ++
                "};\n",
            .wanted = "use a::{\n" ++
                "    some_long_module_name_number_one, // x\n" ++
                "    some_long_module_name_number_two,\n" ++
                "};\n",
        },
        .{
            .source = "use a::{\n" ++
                "    // leading\n" ++
                "    some_long_module_name_number_one,\n" ++
                "    some_long_module_name_number_two\n" ++
                "};\n",
            .wanted = "use a::{\n" ++
                "    // leading\n" ++
                "    some_long_module_name_number_one,\n" ++
                "    some_long_module_name_number_two,\n" ++
                "};\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical generic parameter list without a trailing comma takes one unless it joins" {
    const cases = [_]Case{
        .{
            .source = "fn f<\n" ++
                "    SomeLongTypeNameNumberOne: Copy,\n" ++
                "    SomeLongTypeNameNumberTwo: Copy,\n" ++
                "    SomeLongTypeNameNumberThree: Copy\n" ++
                ">() {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f<\n" ++
                "    SomeLongTypeNameNumberOne: Copy,\n" ++
                "    SomeLongTypeNameNumberTwo: Copy,\n" ++
                "    SomeLongTypeNameNumberThree: Copy,\n" ++
                ">() {\n" ++
                "    x();\n" ++
                "}\n",
        },
        .{
            .source = "struct S<\n" ++
                "    SomeLongTypeNameNumberOne: Copy,\n" ++
                "    SomeLongTypeNameNumberTwo: Copy,\n" ++
                "    SomeLongTypeNameNumberThree: Copy\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
            .wanted = "struct S<\n" ++
                "    SomeLongTypeNameNumberOne: Copy,\n" ++
                "    SomeLongTypeNameNumberTwo: Copy,\n" ++
                "    SomeLongTypeNameNumberThree: Copy,\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
        },
        .{
            .source = "struct S<\n" ++
                "    SomeLongTypeNameNumberOne = u32,\n" ++
                "    SomeLongTypeNameNumberTwo = u32,\n" ++
                "    SomeLongTypeNameNumberThree = u32\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
            .wanted = "struct S<\n" ++
                "    SomeLongTypeNameNumberOne = u32,\n" ++
                "    SomeLongTypeNameNumberTwo = u32,\n" ++
                "    SomeLongTypeNameNumberThree = u32,\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
        },
        .{
            .source = "fn f<\n" ++
                "    T,\n" ++
                "    U\n" ++
                ">() {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f<T, U>() {\n" ++
                "    x();\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical generic argument list without a trailing comma takes one" {
    const cases = [_]Case{
        .{
            .source = "type T = Foo<\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo,\n" ++
                "    SomeLongTypeNameNumberThree,\n" ++
                "    SomeLongTypeNameNumberFour\n" ++
                ">;\n",
            .wanted = "type T = Foo<\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo,\n" ++
                "    SomeLongTypeNameNumberThree,\n" ++
                "    SomeLongTypeNameNumberFour,\n" ++
                ">;\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x: SomeType<\n" ++
                "        SomeLongTypeNameNumberOne,\n" ++
                "        SomeLongTypeNameNumberTwo,\n" ++
                "        SomeLongTypeNameNumberThree,\n" ++
                "        SomeLongTypeNameNumberFour\n" ++
                "    > = y;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x: SomeType<\n" ++
                "        SomeLongTypeNameNumberOne,\n" ++
                "        SomeLongTypeNameNumberTwo,\n" ++
                "        SomeLongTypeNameNumberThree,\n" ++
                "        SomeLongTypeNameNumberFour,\n" ++
                "    > = y;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a generic parameter list that fits the line limit joins with or without a source comma" {
    const cases = [_]Case{
        .{
            .source = "fn f<\n" ++
                "    const SOME_LONG_CONSTANT_NAME: usize,\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo,\n" ++
                ">() {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f<const SOME_LONG_CONSTANT_NAME: usize, SomeLongTypeNameN" ++
                "umberOne, SomeLongTypeNameNumberTwo>() {\n" ++
                "    x();\n" ++
                "}\n",
        },
        .{
            .source = "fn f<\n" ++
                "    const SOME_LONG_CONSTANT_NAME: usize,\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo\n" ++
                ">() {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f<const SOME_LONG_CONSTANT_NAME: usize, SomeLongTypeNameN" ++
                "umberOne, SomeLongTypeNameNumberTwo>() {\n" ++
                "    x();\n" ++
                "}\n",
        },
        .{
            .source = "struct S<\n" ++
                "    MessageFactory: Clone,\n" ++
                "    MessageAdapter: Clone,\n" ++
                "    PayloadDecoder: Clone,\n" ++
                "    CacheHandler: Clone,\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
            .wanted = "struct S<MessageFactory: Clone, MessageAdapter: Clone, Paylo" ++
                "adDecoder: Clone, CacheHandler: Clone> {\n" ++
                "    x: u32,\n" ++
                "}\n",
        },
        .{
            .source = "struct S<\n" ++
                "    MessageFactory: Clone,\n" ++
                "    MessageAdapter: Clone,\n" ++
                "    PayloadDecoder: Clone,\n" ++
                "    CacheHandler: Clone\n" ++
                "> {\n" ++
                "    x: u32,\n" ++
                "}\n",
            .wanted = "struct S<MessageFactory: Clone, MessageAdapter: Clone, Paylo" ++
                "adDecoder: Clone, CacheHandler: Clone> {\n" ++
                "    x: u32,\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a generic argument list that fits the line limit joins with or without a source comma" {
    const cases = [_]Case{
        .{
            .source = "type T = Pipeline<\n" ++
                "    RequestHandler,\n" ++
                "    RequestListener,\n" ++
                "    ResponseSettings,\n" ++
                "    MessageBuilder,\n" ++
                "    BufferHandler,\n" ++
                ">;\n",
            .wanted = "type T = Pipeline<RequestHandler, RequestListener, ResponseS" ++
                "ettings, MessageBuilder, BufferHandler>;\n",
        },
        .{
            .source = "type T = Pipeline<\n" ++
                "    RequestHandler,\n" ++
                "    RequestListener,\n" ++
                "    ResponseSettings,\n" ++
                "    MessageBuilder,\n" ++
                "    BufferHandler\n" ++
                ">;\n",
            .wanted = "type T = Pipeline<RequestHandler, RequestListener, ResponseS" ++
                "ettings, MessageBuilder, BufferHandler>;\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x: Pipeline<\n" ++
                "        HandlerEncoder,\n" ++
                "        BufferFactory,\n" ++
                "        BufferAdapter,\n" ++
                "        ContextDecoder,\n" ++
                "        CacheHandler,\n" ++
                "    > = y;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x: Pipeline<HandlerEncoder, BufferFactory, BufferAda" ++
                "pter, ContextDecoder, CacheHandler> = y;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x: Pipeline<\n" ++
                "        HandlerEncoder,\n" ++
                "        BufferFactory,\n" ++
                "        BufferAdapter,\n" ++
                "        ContextDecoder,\n" ++
                "        CacheHandler\n" ++
                "    > = y;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x: Pipeline<HandlerEncoder, BufferFactory, BufferAda" ++
                "pter, ContextDecoder, CacheHandler> = y;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a generic list ending a broken parameter list counts the comma after it" {
    const cases = [_]Case{
        .{
            .source = "fn f(\n" ++
                "    mut query: Query<\n" ++
                "        CustomQuery<ComponentC, ComponentD>,\n" ++
                "        CustomQueryFilter<ComponentC, ComponentD>,\n" ++
                "    >,\n" ++
                ") {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f(\n" ++
                "    mut query: Query<\n" ++
                "        CustomQuery<ComponentC, ComponentD>,\n" ++
                "        CustomQueryFilter<ComponentC, ComponentD>,\n" ++
                "    >,\n" ++
                ") {\n" ++
                "    x();\n" ++
                "}\n",
        },
        .{
            .source = "fn f(\n" ++
                "    mut query: Query<\n" ++
                "        CustomQuery<ComponentC, ComponentD>,\n" ++
                "        CustomQueryFilter<ComponentC, ComponentD>\n" ++
                "    >,\n" ++
                ") {\n" ++
                "    x();\n" ++
                "}\n",
            .wanted = "fn f(\n" ++
                "    mut query: Query<\n" ++
                "        CustomQuery<ComponentC, ComponentD>,\n" ++
                "        CustomQueryFilter<ComponentC, ComponentD>,\n" ++
                "    >,\n" ++
                ") {\n" ++
                "    x();\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical struct literal inside a vec macro takes a trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo(vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }]);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }]);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![a::Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![a::Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    });\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a struct literal in a vec macro takes the comma before a comment or after a turbofish" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3 // c\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3, // c\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![Struct::<T> {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![Struct::<T> {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![a::Struct::<[u8; 4]> {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![a::Struct::<[u8; 4]> {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a struct literal inside a vec macro takes the comma and a block there takes none" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![foo(Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    })];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![foo(Struct {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    })];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![for item in some_long_iterator_name {\n" ++
                "        some_long_function_name(item)\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![for item in some_long_iterator_name {\n" ++
                "        some_long_function_name(item)\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![while some_long_condition_name {\n" ++
                "        some_long_function_name()\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![while some_long_condition_name {\n" ++
                "        some_long_function_name()\n" ++
                "    }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = vec![Foo {\n" ++
                "        a\n" ++
                "    }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = vec![Foo { a }];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a path-qualified vec macro adds no trailing comma when it breaks" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let liked_by = LikedBy(alloc::vec![\n" ++
                "        world.spawn_empty().id(),\n" ++
                "        world.spawn_empty().id(),\n" ++
                "        world.spawn_empty().id()\n" ++
                "    ]);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let liked_by = LikedBy(alloc::vec![\n" ++
                "        world.spawn_empty().id(),\n" ++
                "        world.spawn_empty().id(),\n" ++
                "        world.spawn_empty().id()\n" ++
                "    ]);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three()\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three()\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = ::std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three()\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = ::std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three()\n" ++
                "    ];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a path-qualified vec macro keeps the trailing comma its source gives" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three(),\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = std::vec![\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "        some_long_function_name_three(),\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = alloc::vec![\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = alloc::vec![a, b,];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = foo![\n" ++
                "        a,\n" ++
                "        b,\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = foo![a, b,];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = alloc::vec![a, b,];\n" ++
                "    let y = alloc::vec![a, b];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = alloc::vec![a, b,];\n" ++
                "    let y = alloc::vec![a, b];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a tuple, call or array nested in a vec macro drops its one-line trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![(1, 2,), (3,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![(1, 2), (3,)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![f(a,), g(b, c,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![f(a), g(b, c)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![[1, 2,], [3,]];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![[1, 2], [3]];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![x.method(a,), y.call(b, c,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![x.method(a), y.call(b, c)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![Some((1, 2,)), Foo::new(a,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![Some((1, 2)), Foo::new(a)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![f::<u8>(a,), (g)(b,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![f::<u8>(a), (g)(b)];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a list nested in a vec macro inside a block, closure or repeat drops the comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![if a { (1, 2,) } else { (3, 4,) }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![if a { (1, 2) } else { (3, 4) }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![(1, 2, /* c */), (3, 4 /* d */,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![(1, 2 /* c */), (3, 4 /* d */)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![Foo(a,), Foo { a: (1, 2,) }];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![Foo(a), Foo { a: (1, 2) }];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![return (1, 2,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![return (1, 2)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![(1, 2,); 3];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![(1, 2,); 3];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![!(a, b,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![!(a, b)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![Self(a,), Self::new(b,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![Self(a), Self::new(b)];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a list nested in a vec macro keeps the comma rustfmt keeps" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![foo!(a, b,), bar!(c,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![foo!(a, b,), bar!(c,)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = std::vec![(1, 2,), f(a,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = std::vec![(1, 2,), f(a,)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    assert_eq!(x, vec![(1, 2,), f(a,)]);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    assert_eq!(x, vec![(1, 2,), f(a,)]);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![a[0], (b,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![a[0], (b,)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![return (a,)];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![return (a,)];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![(\n" ++
                "        some_long_function_name_one(),\n" ++
                "        some_long_function_name_two(),\n" ++
                "    )];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![(some_long_function_name_one(), some_long_f" ++
                "unction_name_two())];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vec macro nested in a vec macro drops its comma and takes the struct comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![vec![(1, 2,)], vec![1, 2,]];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![vec![(1, 2)], vec![1, 2]];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![vec![S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    }]];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![vec![S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3,\n" ++
                "    }]];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a struct literal in a path-qualified vec or in a macro inside vec takes no comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = alloc::vec![\n" ++
                "        Foo {\n" ++
                "            some_long_field_name_one: 1,\n" ++
                "            some_long_field_name_two: 2,\n" ++
                "            some_long_field_name_three: 3\n" ++
                "        },\n" ++
                "        b\n" ++
                "    ];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = alloc::vec![\n" ++
                "        Foo {\n" ++
                "            some_long_field_name_one: 1,\n" ++
                "            some_long_field_name_two: 2,\n" ++
                "            some_long_field_name_three: 3\n" ++
                "        },\n" ++
                "        b\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![foo!(S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    })];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![foo!(S {\n" ++
                "        some_long_field_name_one: 1,\n" ++
                "        some_long_field_name_two: 2,\n" ++
                "        some_long_field_name_three: 3\n" ++
                "    })];\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a comment after a broken list's last element follows rustfmt placement and sorting" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two\n" ++
                "        // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two,\n" ++
                "        // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two,\n" ++
                "        // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two, // c1\n" ++
                "        // c2\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two, // c1\n" ++
                "                                // c2\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two\n" ++
                "        // c1\n" ++
                "        // c2\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        some_long_argument_one,\n" ++
                "        some_long_argument_two, // c1\n" ++
                "                                // c2\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => { 2 } // c\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2, // c\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => {\n" ++
                "            2\n" ++
                "        } // c\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => 1,\n" ++
                "        B => 2, // c\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        B => {\n" ++
                "            2\n" ++
                "        } // c\n" ++
                "        A => 1,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        B => 2, // c\n" ++
                "        A => 1,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "use foo::{\n" ++
                "    b,\n" ++
                "    a // c\n" ++
                "};\n",
            .wanted = "use foo::{\n" ++
                "    a, // c\n" ++
                "    b,\n" ++
                "};\n",
        },
        .{
            .source = "use foo::{\n" ++
                "    // lead b\n" ++
                "    b,\n" ++
                "    a, // trail a\n" ++
                "};\n",
            .wanted = "use foo::{\n" ++
                "    a, // trail a\n" ++
                "    // lead b\n" ++
                "    b,\n" ++
                "};\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a body brace after a broken header moves onto its own line or expands" {
    const cases = [_]Case{
        .{
            .source = "impl<\n" ++
                "    VeryLongTypeParameterOne: SomeVeryLongTraitBoundOne,\n" ++
                "    VeryLongTypeParameterTwo: SomeVeryLongTraitBoundTwo,\n" ++
                "    VeryLongTypeParameterThree: SomeVeryLongTraitBoundThree,\n" ++
                "> X for Y {}\n",
            .wanted = "impl<\n" ++
                "    VeryLongTypeParameterOne: SomeVeryLongTraitBoundOne,\n" ++
                "    VeryLongTypeParameterTwo: SomeVeryLongTraitBoundTwo,\n" ++
                "    VeryLongTypeParameterThree: SomeVeryLongTraitBoundThree,\n" ++
                "> X for Y\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if let StructName {\n" ++
                "        very_long_field_name_one,\n" ++
                "        very_long_field_name_two,\n" ++
                "        very_long_field_name_three,\n" ++
                "    } = s {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if let StructName {\n" ++
                "        very_long_field_name_one,\n" ++
                "        very_long_field_name_two,\n" ++
                "        very_long_field_name_three,\n" ++
                "    } = s\n" ++
                "    {}\n" ++
                "}\n",
        },
        .{
            .source = "fn f<\n" ++
                "    VeryLongTypeParameterOne: SomeVeryLongTraitBoundOne,\n" ++
                "    VeryLongTypeParameterTwo: SomeVeryLongTraitBoundTwo,\n" ++
                "    VeryLongTypeParameterThree: SomeVeryLongTraitBoundThree,\n" ++
                ">() {}\n",
            .wanted = "fn f<\n" ++
                "    VeryLongTypeParameterOne: SomeVeryLongTraitBoundOne,\n" ++
                "    VeryLongTypeParameterTwo: SomeVeryLongTraitBoundTwo,\n" ++
                "    VeryLongTypeParameterThree: SomeVeryLongTraitBoundThree,\n" ++
                ">() {\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a vertical pattern or fn pointer type joins, a slice pattern up to 60 columns" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let (\n" ++
                "        some_long_binding_one,\n" ++
                "        some_long_binding_two,\n" ++
                "        some_long_binding_three,\n" ++
                "    ) = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let (some_long_binding_one, some_long_binding_two, " ++
                "some_long_binding_three) = x;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let T(\n" ++
                "        some_long_binding_one,\n" ++
                "        some_long_binding_two,\n" ++
                "        some_long_binding_three,\n" ++
                "    ) = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let T(some_long_binding_one, some_long_binding_two, " ++
                "some_long_binding_three) = x;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let [\n" ++
                "        some_long_binding_one,\n" ++
                "        some_long_binding_two,\n" ++
                "        some_long_binding_three,\n" ++
                "    ] = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let [\n" ++
                "        some_long_binding_one,\n" ++
                "        some_long_binding_two,\n" ++
                "        some_long_binding_three,\n" ++
                "    ] = x;\n" ++
                "}\n",
        },
        .{
            .source = "type F = fn(\n" ++
                "    SomeLongTypeNameNumberOne,\n" ++
                "    SomeLongTypeNameNumberTwo,\n" ++
                "    SomeLongTypeNameNumberThree,\n" ++
                ");\n",
            .wanted = "type F = fn(SomeLongTypeNameNumberOne, SomeLongTypeNameNumberTwo, " ++
                "SomeLongTypeNameNumberThree);\n",
        },
        .{
            .source = "fn g() -> fn(\n" ++
                "    SomeLongTypeNameOne,\n" ++
                "    SomeLongTypeNameTwo,\n" ++
                "    SomeLongTypeNameThree,\n" ++
                ") {\n" ++
                "    todo!()\n" ++
                "}\n",
            .wanted = "fn g() -> fn(" ++
                "SomeLongTypeNameOne, SomeLongTypeNameTwo, SomeLongTypeNameThree) {\n" ++
                "    todo!()\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a wide field type moves to the line after its colon when it fits there" {
    const cases = [_]Case{
        .{
            .source = "struct S {\n" ++
                "    some_very_long_field_name_here: Query<" ++
                "CustomQuery<Alpha, Beta>, CustomQueryFilter<Alpha, Gamma>>,\n" ++
                "}\n",
            .wanted = "struct S {\n" ++
                "    some_very_long_field_name_here:\n" ++
                "        Query<CustomQuery<Alpha, Beta>, CustomQueryFilter<Alpha, Gamma>>,\n" ++
                "}\n",
        },
        .{
            .source = "struct S {\n" ++
                "    some_very_long_field_name_here: Query<\n" ++
                "        CustomQuery<Alpha, Beta>,\n" ++
                "        CustomQueryFilter<Alpha, Gamma>,\n" ++
                "    >,\n" ++
                "}\n",
            .wanted = "struct S {\n" ++
                "    some_very_long_field_name_here:\n" ++
                "        Query<CustomQuery<Alpha, Beta>, CustomQueryFilter<Alpha, Gamma>>,\n" ++
                "}\n",
        },
        .{
            .source = "struct S {\n" ++
                "    some_very_long_field_name_here: Query<" ++
                "CustomQuery<AlphaVeryLong, BetaVeryLong>, " ++
                "CustomQueryFilter<AlphaVeryLong, GammaVeryLong>>,\n" ++
                "}\n",
            .wanted = "struct S {\n" ++
                "    some_very_long_field_name_here: Query<\n" ++
                "        CustomQuery<AlphaVeryLong, BetaVeryLong>,\n" ++
                "        CustomQueryFilter<AlphaVeryLong, GammaVeryLong>,\n" ++
                "    >,\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "closure parameters are spaced, broken, and visually aligned like rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let g = |a|foo(a);\n" ++
                "    let h = |location|format!(\"{}\", location);\n" ++
                "    let k = ||foo();\n" ++
                "    let m = |x: T<U>|bar(x);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let g = |a| foo(a);\n" ++
                "    let h = |location| format!(\"{}\", location);\n" ++
                "    let k = || foo();\n" ++
                "    let m = |x: T<U>| bar(x);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = vec![|a: u8| a, |b: u32, c: String| b];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![|a: u8| a, |b: u32, c: String| b];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let g = |very_long_parameter_name_one: u32, " ++
                "very_long_parameter_name_two: u32, " ++
                "very_long_parameter_name_three: u32| 1;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let g = |very_long_parameter_name_one: u32,\n" ++
                "             very_long_parameter_name_two: u32,\n" ++
                "             very_long_parameter_name_three: u32| 1;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    iter.map(|very_long_parameter_name_one: u32, " ++
                "very_long_parameter_name_two: u32, " ++
                "very_long_parameter_name_three: u32| 1);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    iter.map(\n" ++
                "        |very_long_parameter_name_one: u32,\n" ++
                "         very_long_parameter_name_two: u32,\n" ++
                "         very_long_parameter_name_three: u32| 1,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let g = |S { very_long_field_one, very_long_field_two, " ++
                "very_long_field_three, very_long_field_four }| 1;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let g = |S {\n" ++
                "                 very_long_field_one,\n" ++
                "                 very_long_field_two,\n" ++
                "                 very_long_field_three,\n" ++
                "                 very_long_field_four,\n" ++
                "             }| 1;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo(|S { very_long_field_one, very_long_field_two, " ++
                "very_long_field_three, very_long_field_four }| 1);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(\n" ++
                "        |S {\n" ++
                "             very_long_field_one,\n" ++
                "             very_long_field_two,\n" ++
                "             very_long_field_three,\n" ++
                "             very_long_field_four,\n" ++
                "         }| 1,\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a struct literal in a match guard stays joined when it fits" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        _ if Test > Test{field: 0} => (),\n" ++
                "        _ => (),\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        _ if Test > Test { field: 0 } => (),\n" ++
                "        _ => (),\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        S { a } if Test > Test{field: 0} && c => (),\n" ++
                "        _ if Test { a: 0 } == Test { b: 1 } => (),\n" ++
                "        _ if let S { a } = y => (),\n" ++
                "        _ if if c { a } else { b } => (),\n" ++
                "        _ => (),\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        S { a } if Test > Test { field: 0 } && c => (),\n" ++
                "        _ if Test { a: 0 } == Test { b: 1 } => (),\n" ++
                "        _ if let S { a } = y => (),\n" ++
                "        _ if if c { a } else { b } => (),\n" ++
                "        _ => (),\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a parenthesized string past the line limit stays on one line" {
    const a20 = "aaaaaaaaaaaaaaaaaaaa";
    const s105 = "\"" ++ a20 ++ a20 ++ a20 ++ a20 ++ a20 ++ "aaaaa\"";
    const s88 = "\"" ++ a20 ++ a20 ++ a20 ++ a20 ++ "aaaaaaaa\"";
    const s85 = "\"" ++ a20 ++ a20 ++ a20 ++ a20 ++ "aaaaa\"";
    const r105 = "r#\"" ++ a20 ++ a20 ++ a20 ++ a20 ++ a20 ++ "aaaaa\"#";
    const b105 = "b\"" ++ a20 ++ a20 ++ a20 ++ a20 ++ a20 ++ "aaaaa\"";

    const cases = [_]Case{
        .{
            .source = "fn f() {\n    let r = (" ++ s105 ++ ");\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ s105 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ s105 ++ "\n    );\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ s105 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r =\n        (" ++ s105 ++ ");\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ s105 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (" ++ s88 ++ ");\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ s88 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ s88 ++ "\n    );\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ s88 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ s85 ++ "\n    );\n}\n",
            .wanted = "fn f() {\n    let r =\n        (" ++ s85 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (" ++ s85 ++ ");\n}\n",
            .wanted = "fn f() {\n    let r =\n        (" ++ s85 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ r105 ++ "\n    );\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ r105 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (" ++ b105 ++ ");\n}\n",
            .wanted = "fn f() {\n    let r = (" ++ b105 ++ ");\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ b105 ++ "\n    );\n}\n",
            .wanted = "fn f() {\n    let r = (\n        " ++ b105 ++ "\n    );\n}\n",
        },
        .{
            .source = "fn f() {\n    let r = (\n        " ++ s105 ++ "\n    ).len();\n}\n",
            .wanted = "fn f() {\n    let r = (\n        " ++ s105 ++ "\n    ).len();\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "fields sharing a line in a broken struct literal move to separate lines" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        aa: 1, bb: 2,\n" ++
                "        cc: 3,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        aa: 1,\n" ++
                "        bb: 2,\n" ++
                "        cc: 3,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        a: 1, b: 2,\n" ++
                "        c: 3, d: 4,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        a: 1,\n" ++
                "        b: 2,\n" ++
                "        c: 3,\n" ++
                "        d: 4,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Param { aa: 1, bb: 2,\n" ++
                "        cc: 3 };\n" ++
                "    foo(Param { aa: 1, bb: 2,\n" ++
                "        cc: 3 });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        aa: 1,\n" ++
                "        bb: 2,\n" ++
                "        cc: 3,\n" ++
                "    };\n" ++
                "    foo(Param {\n" ++
                "        aa: 1,\n" ++
                "        bb: 2,\n" ++
                "        cc: 3,\n" ++
                "    });\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        a: 1, b: 2,\n" ++
                "        ..default\n" ++
                "    };\n" ++
                "    let y = Param {\n" ++
                "        a: 1, b: 2, // c\n" ++
                "        c: 3,\n" ++
                "    };\n" ++
                "    let z = Param {\n" ++
                "        a: 1, b: 2,\n" ++
                "        c: 3,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Param {\n" ++
                "        a: 1,\n" ++
                "        b: 2,\n" ++
                "        ..default\n" ++
                "    };\n" ++
                "    let y = Param {\n" ++
                "        a: 1,\n" ++
                "        b: 2, // c\n" ++
                "        c: 3,\n" ++
                "    };\n" ++
                "    let z = Param { a: 1, b: 2, c: 3 };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let Param {\n" ++
                "        first_field, second_field,\n" ++
                "        third_field,\n" ++
                "    } = x;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let Param {\n" ++
                "        first_field,\n" ++
                "        second_field,\n" ++
                "        third_field,\n" ++
                "    } = x;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a nested generic list in a turbofish breaks the outer list first like rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo::<Vec<\n" ++
                "        SomeLongTypeArgumentOneXxxx,\n" ++
                "        SomeLongTypeArgumentTwoXxxx,\n" ++
                "        SomeLongTypeArgumentThreeXxx,\n" ++
                "    >>();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo::<\n" ++
                "        Vec<SomeLongTypeArgumentOneXxxx, SomeLongTypeArgumentTwoXxxx, " ++
                "SomeLongTypeArgumentThreeXxx>,\n" ++
                "    >();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo::<Vec<\n" ++
                "        SomeLongTypeArgumentOneXxxx,\n" ++
                "        SomeLongTypeArgumentTwoXxxx,\n" ++
                "        SomeLongTypeArgumentThreeXxxx,\n" ++
                "    >>();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo::<\n" ++
                "        Vec<\n" ++
                "            SomeLongTypeArgumentOneXxxx,\n" ++
                "            SomeLongTypeArgumentTwoXxxx,\n" ++
                "            SomeLongTypeArgumentThreeXxxx,\n" ++
                "        >,\n" ++
                "    >();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = foo::<Vec<\n" ++
                "        SomeLongTypeArgumentOneXx,\n" ++
                "        SomeLongTypeArgumentTwoXx,\n" ++
                "        SomeLongTypeArgumentThreeX,\n" ++
                "    >>();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = foo::<\n" ++
                "        Vec<SomeLongTypeArgumentOneXx, SomeLongTypeArgumentTwoXx, " ++
                "SomeLongTypeArgumentThreeX>,\n" ++
                "    >();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    bar(foo::<Vec<\n" ++
                "        SomeLongTypeArgumentOneXx,\n" ++
                "        SomeLongTypeArgumentTwoXx,\n" ++
                "        SomeLongTypeArgumentThreeX,\n" ++
                "    >>());\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    bar(foo::<\n" ++
                "        Vec<SomeLongTypeArgumentOneXx, SomeLongTypeArgumentTwoXx, " ++
                "SomeLongTypeArgumentThreeX>,\n" ++
                "    >());\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo::<Vec<SomeLongTypeArgumentOneXxxx, SomeLongTypeArgumentTwoXxxx, " ++
                "SomeLongTypeArgumentThreeXxxx>>();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo::<\n" ++
                "        Vec<\n" ++
                "            SomeLongTypeArgumentOneXxxx,\n" ++
                "            SomeLongTypeArgumentTwoXxxx,\n" ++
                "            SomeLongTypeArgumentThreeXxxx,\n" ++
                "        >,\n" ++
                "    >();\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "macro argument turbofish struct literal formats and spaces field colons" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    foo!(Struct::<T>{a:1,b:2});\n" ++
                "    foo!(Struct::<T> { a: 1, b: 2, });\n" ++
                "    let v = vec![Struct::<T> { a: 1, b: 2, }];\n" ++
                "    foo!(Struct{a:1,b:2});\n" ++
                "    foo!(Struct { a: 1, b: 2, });\n" ++
                "    foo!(Struct::<Vec<T>>{a:1,b:2,});\n" ++
                "    foo!(Struct::<A, B>{a:1,b:2,});\n" ++
                "    foo!(mod_a::Struct::<T>{a:1,b:2,});\n" ++
                "    foo!(Struct::<T> { a: x::y, b: 2 });\n" ++
                "    foo!(Struct::<T> { a, b: 2, });\n" ++
                "    foo!(Struct::<T> { a: 1, ..default });\n" ++
                "    assert_eq!(Struct::<T>{a:1,b:2}, expected);\n" ++
                "    format!(\"{:?}\", Struct::<T>{a:1,b:2});\n" ++
                "    foo!(a:1);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(Struct::<T> { a: 1, b: 2 });\n" ++
                "    foo!(Struct::<T> { a: 1, b: 2 });\n" ++
                "    let v = vec![Struct::<T> { a: 1, b: 2 }];\n" ++
                "    foo!(Struct { a: 1, b: 2 });\n" ++
                "    foo!(Struct { a: 1, b: 2 });\n" ++
                "    foo!(Struct::<Vec<T>> { a: 1, b: 2 });\n" ++
                "    foo!(Struct::<A, B> { a: 1, b: 2 });\n" ++
                "    foo!(mod_a::Struct::<T> { a: 1, b: 2 });\n" ++
                "    foo!(Struct::<T> { a: x::y, b: 2 });\n" ++
                "    foo!(Struct::<T> { a, b: 2 });\n" ++
                "    foo!(Struct::<T> { a: 1, ..default });\n" ++
                "    assert_eq!(Struct::<T> { a: 1, b: 2 }, expected);\n" ++
                "    format!(\"{:?}\", Struct::<T> { a: 1, b: 2 });\n" ++
                "    foo!(a:1);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo!(Struct::<VeryLongTypeNameOne, VeryLongTypeNameTwo> { " ++
                "first_long_field: 1, second_long_field: 2, });\n" ++
                "    foo!(Struct { a: 1, b: Nested{c:2} });\n" ++
                "    foo!(Struct::<A> { a: 1, b: Nested::<B>{c:2,} });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo!(Struct::<VeryLongTypeNameOne, VeryLongTypeNameTwo> {\n" ++
                "        first_long_field: 1,\n" ++
                "        second_long_field: 2,\n" ++
                "    });\n" ++
                "    foo!(Struct {\n" ++
                "        a: 1,\n" ++
                "        b: Nested { c: 2 }\n" ++
                "    });\n" ++
                "    foo!(Struct::<A> {\n" ++
                "        a: 1,\n" ++
                "        b: Nested::<B> { c: 2 }\n" ++
                "    });\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "bare vec macro rewrites parentheses and braces to brackets and formats elements" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let a = vec!((1, 2,), f(a,));\n" ++
                "    let b = vec!(1, 2, 3,);\n" ++
                "    let c = vec!(0; 10);\n" ++
                "    let d = vec!(0; 10,);\n" ++
                "    let e = vec!();\n" ++
                "    let g = vec!{1, 2, 3,};\n" ++
                "    let h = vec! (1, 2,);\n" ++
                "    let i = vec! { 1, 2, };\n" ++
                "    let j = vec!(vec!(1, 2,), vec!{3, 4,});\n" ++
                "    let k = vec![vec!(1, 2,), vec!{3, 4,}];\n" ++
                "    let l = vec!((1,), (1, 2,));\n" ++
                "    let m = vec!(bar!(1, 2,), (3, 4,));\n" ++
                "    let n = vec!((1, 2,); 3);\n" ++
                "    let o = vec!(Struct::<T> { a: 1, b: 2, });\n" ++
                "    let p = vec!(|x: i32| x + 1,);\n" ++
                "    let q = alloc::vec!(1, 2, 3,);\n" ++
                "    let r = std::vec!((1, 2,), f(a,));\n" ++
                "    let s = vec!(a => b);\n" ++
                "    let t = vec!(a: b);\n" ++
                "    let u = vec!(1 2);\n" ++
                "    foo!(vec!(1, 2,));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = vec![(1, 2), f(a)];\n" ++
                "    let b = vec![1, 2, 3];\n" ++
                "    let c = vec![0; 10];\n" ++
                "    let d = vec![0; 10];\n" ++
                "    let e = vec![];\n" ++
                "    let g = vec![1, 2, 3];\n" ++
                "    let h = vec![1, 2];\n" ++
                "    let i = vec![1, 2];\n" ++
                "    let j = vec![vec![1, 2], vec![3, 4]];\n" ++
                "    let k = vec![vec![1, 2], vec![3, 4]];\n" ++
                "    let l = vec![(1,), (1, 2)];\n" ++
                "    let m = vec![bar!(1, 2,), (3, 4)];\n" ++
                "    let n = vec![(1, 2,); 3];\n" ++
                "    let o = vec![Struct::<T> { a: 1, b: 2 }];\n" ++
                "    let p = vec![|x: i32| x + 1];\n" ++
                "    let q = alloc::vec!(1, 2, 3,);\n" ++
                "    let r = std::vec!((1, 2,), f(a,));\n" ++
                "    let s = vec!(a => b);\n" ++
                "    let t = vec!(a: b);\n" ++
                "    let u = vec!(1 2);\n" ++
                "    foo!(vec!(1, 2,));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let a = vec!(\n" ++
                "        S {\n" ++
                "            some_long_field_one: 1,\n" ++
                "            some_long_field_two: 2\n" ++
                "        }\n" ++
                "    );\n" ++
                "    let b = vec!(very_long_expression_name_one, " ++
                "very_long_expression_name_two, very_long_expression_name_three);\n" ++
                "}\n" ++
                "\n" ++
                "#[rustfmt::skip]\n" ++
                "fn g() { vec!(1, 2,); }\n",
            .wanted = "fn f() {\n" ++
                "    let a = vec![S {\n" ++
                "        some_long_field_one: 1,\n" ++
                "        some_long_field_two: 2,\n" ++
                "    }];\n" ++
                "    let b = vec![\n" ++
                "        very_long_expression_name_one,\n" ++
                "        very_long_expression_name_two,\n" ++
                "        very_long_expression_name_three,\n" ++
                "    ];\n" ++
                "}\n" ++
                "\n" ++
                "#[rustfmt::skip]\n" ++
                "fn g() { vec!(1, 2,); }\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "attributed element in vec or array breaks onto separate lines" {
    const source = "fn f() {\n" ++
        "    let a = vec![#[cfg(a)] (1, 2)];\n" ++
        "    let b = vec!(#[cfg(a)] (1, 2,));\n" ++
        "    let c = vec!{#[cfg(a)] (1, 2,)};\n" ++
        "    let d = vec![#[cfg(a)] x, #[cfg(b)] y];\n" ++
        "    let e = vec![x, #[cfg(b)] y];\n" ++
        "    let g = vec![#[cfg(a)] #[allow(unused)] (1, 2)];\n" ++
        "    let h = vec![#[cfg(a)] S { a: 1, }];\n" ++
        "    let i = vec![#[cfg(a)] 1, 2, 3];\n" ++
        "    let j = vec![#[cfg(a)] 0; 10];\n" ++
        "    let k = vec![#[cfg(a)] // c\n" ++
        "    (1, 2)];\n" ++
        "    let l = alloc::vec![#[cfg(a)] (1, 2)];\n" ++
        "    let m = [#[cfg(a)] (1, 2)];\n" ++
        "    let n = [#[cfg(a)] 1, 2, 3];\n" ++
        "}\n";

    const wanted = "fn f() {\n" ++
        "    let a = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let b = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let c = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let d = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        x,\n" ++
        "        #[cfg(b)]\n" ++
        "        y,\n" ++
        "    ];\n" ++
        "    let e = vec![\n" ++
        "        x,\n" ++
        "        #[cfg(b)]\n" ++
        "        y,\n" ++
        "    ];\n" ++
        "    let g = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        #[allow(unused)]\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let h = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        S { a: 1 },\n" ++
        "    ];\n" ++
        "    let i = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        1,\n" ++
        "        2,\n" ++
        "        3,\n" ++
        "    ];\n" ++
        "    let j = vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        0;\n" ++
        "        10\n" ++
        "    ];\n" ++
        "    let k = vec![\n" ++
        "        #[cfg(a)] // c\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let l = alloc::vec![\n" ++
        "        #[cfg(a)]\n" ++
        "        (1, 2)\n" ++
        "    ];\n" ++
        "    let m = [\n" ++
        "        #[cfg(a)]\n" ++
        "        (1, 2),\n" ++
        "    ];\n" ++
        "    let n = [\n" ++
        "        #[cfg(a)]\n" ++
        "        1,\n" ++
        "        2,\n" ++
        "        3,\n" ++
        "    ];\n" ++
        "}\n";

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    try std.testing.expectEqualStrings(wanted, try runner.format(source));
    try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
}

test "macro_rules transcriber drops one-line commas and adds vertical struct commas" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        foo($a, b,);\n" ++
                "        let t = (1, 2,);\n" ++
                "        let one = ($a,);\n" ++
                "        let (x, y,) = $a;\n" ++
                "        let (..,) = $a;\n" ++
                "        let s = S { a: $a, };\n" ++
                "        let p = S::<T> { a: 1, b: 2, };\n" ++
                "        let S { a, b, } = $a;\n" ++
                "        let arr = [1, 2,];\n" ++
                "        let v = vec!($a, b,);\n" ++
                "        let w = bar!($a, b,);\n" ++
                "        let q = bar!(S { a: 1, b: 2, });\n" ++
                "        let f = |a, b,| a + b;\n" ++
                "        use foo::{a, b,};\n" ++
                "        foo::<T, U,>();\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        foo($a, b);\n" ++
                "        let t = (1, 2);\n" ++
                "        let one = ($a,);\n" ++
                "        let (x, y) = $a;\n" ++
                "        let (..) = $a;\n" ++
                "        let s = S { a: $a };\n" ++
                "        let p = S::<T> { a: 1, b: 2 };\n" ++
                "        let S { a, b } = $a;\n" ++
                "        let arr = [1, 2];\n" ++
                "        let v = vec![$a, b];\n" ++
                "        let w = bar!($a, b,);\n" ++
                "        let q = bar!(S { a: 1, b: 2 });\n" ++
                "        let f = |a, b| a + b;\n" ++
                "        use foo::{a, b};\n" ++
                "        foo::<T, U>();\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! structs {\n" ++
                "    ($name:ident, $a:expr) => {\n" ++
                "        let a = S {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2\n" ++
                "        };\n" ++
                "        let b = $name {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2\n" ++
                "        };\n" ++
                "        let c = $name { a: $a, b: 2, };\n" ++
                "        let d = S {\n" ++
                "            long_field_a: $a,\n" ++
                "            ..default\n" ++
                "        };\n" ++
                "        if let S {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2\n" ++
                "        } = x {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! structs {\n" ++
                "    ($name:ident, $a:expr) => {\n" ++
                "        let a = S {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2,\n" ++
                "        };\n" ++
                "        let b = $name {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2,\n" ++
                "        };\n" ++
                "        let c = $name { a: $a, b: 2 };\n" ++
                "        let d = S {\n" ++
                "            long_field_a: $a,\n" ++
                "            ..default\n" ++
                "        };\n" ++
                "        if let S {\n" ++
                "            long_field_a: $a,\n" ++
                "            long_field_b: 2,\n" ++
                "        } = x\n" ++
                "        {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! defs {\n" ++
                "    ($t:ty) => {\n" ++
                "        #[derive(Debug, Clone,)]\n" ++
                "        #[cfg(all(unix, debug_assertions,))]\n" ++
                "        struct Tuple($t,);\n" ++
                "        struct Named {\n" ++
                "            a: $t,\n" ++
                "            b: u32\n" ++
                "        }\n" ++
                "        enum E {\n" ++
                "            A($t,),\n" ++
                "            B { x: $t, y: u32 }\n" ++
                "        }\n" ++
                "        fn f<T, U,>(x: Vec<$t,>) {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! defs {\n" ++
                "    ($t:ty) => {\n" ++
                "        #[derive(Debug, Clone)]\n" ++
                "        #[cfg(all(unix, debug_assertions,))]\n" ++
                "        struct Tuple($t);\n" ++
                "        struct Named {\n" ++
                "            a: $t,\n" ++
                "            b: u32,\n" ++
                "        }\n" ++
                "        enum E {\n" ++
                "            A($t),\n" ++
                "            B { x: $t, y: u32 },\n" ++
                "        }\n" ++
                "        fn f<T, U>(x: Vec<$t>) {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! nested {\n" ++
                "    ($a:expr) => {\n" ++
                "        macro_rules! inner {\n" ++
                "            ($b:expr) => {\n" ++
                "                foo($b, 1,)\n" ++
                "            };\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n" ++
                "\n" ++
                "macro_rules! bailed_rep {\n" ++
                "    ($a:expr) => {\n" ++
                "        foo($a, b,);\n" ++
                "    };\n" ++
                "    ($($b:expr),*) => {\n" ++
                "        foo($($b,)*);\n" ++
                "    };\n" ++
                "}\n" ++
                "\n" ++
                "macro_rules! bailed_matcher {\n" ++
                "    ($a:expr) => { foo($a, b,); };\n" ++
                "    [$b:expr] => { bar($b, c,); };\n" ++
                "}\n",
            .wanted = "macro_rules! nested {\n" ++
                "    ($a:expr) => {\n" ++
                "        macro_rules! inner {\n" ++
                "            ($b:expr) => {\n" ++
                "                foo($b, 1)\n" ++
                "            };\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n" ++
                "\n" ++
                "macro_rules! bailed_rep {\n" ++
                "    ($a:expr) => {\n" ++
                "        foo($a, b,);\n" ++
                "    };\n" ++
                "    ($($b:expr),*) => {\n" ++
                "        foo($($b,)*);\n" ++
                "    };\n" ++
                "}\n" ++
                "\n" ++
                "macro_rules! bailed_matcher {\n" ++
                "    ($a:expr) => { foo($a, b,); };\n" ++
                "    [$b:expr] => { bar($b, c,); };\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "operators, colons, macro bangs, angles, bars, unary sigils, and ranges follow syntax" {
    const cases = [_]Case{
        .{
            .source = "fn f(a:u8) -> u8 { let x:u8 = 1+2*3; let y = a&&b; x }\n",
            .wanted = "fn f(a: u8) -> u8 {\n    let x: u8 = 1 + 2 * 3;\n" ++
                "    let y = a && b;\n    x\n}\n",
        },
        .{
            .source = "struct S { a:u8 }\nconst C:u8 = 1;\nfn g<T:Clone>(t:T) {}\n",
            .wanted = "struct S {\n    a: u8,\n}\nconst C: u8 = 1;\n" ++
                "fn g<T: Clone>(t: T) {}\n",
        },
        .{
            .source = "type D = dyn A+Send;\nfn h() -> impl A+B { todo!() }\n",
            .wanted = "type D = dyn A + Send;\nfn h() -> impl A + B {\n    todo!()\n}\n",
        },
        .{
            .source = "fn m() { foo !(x); foo ! (x); bar ![x]; bar ! [x]; " ++
                "qux!{ a }; bar!{ a }; }\n",
            .wanted = "fn m() {\n    foo!(x);\n    foo!(x);\n    bar![x];\n" ++
                "    bar![x];\n    qux! { a };\n    bar! { a };\n}\n",
        },
        .{
            .source = "thread_local!{ static X: u8 = 1; }\nfoo!{}\n",
            .wanted = "thread_local! { static X: u8 = 1; }\nfoo! {}\n",
        },
        .{
            .source = "fn v() { let o: Vec < u8 > = Vec::< u8 >::new(); " ++
                "let a: Vec<Vec<u8>> = v; let b = x>>1; let c = x<<1; }\n",
            .wanted = "fn v() {\n    let o: Vec<u8> = Vec::<u8>::new();\n" ++
                "    let a: Vec<Vec<u8>> = v;\n    let b = x >> 1;\n    let c = x << 1;\n}\n",
        },
        .{
            .source = "fn bars() { let a = b|c; let f = move|x| x; " ++
                "let g = async move|x| x; let h = | | 1; let i = |  x  | x; }\n",
            .wanted = "fn bars() {\n    let a = b | c;\n    let f = move |x| x;\n" ++
                "    let g = async move |x| x;\n    let h = || 1;\n    let i = |x| x;\n}\n",
        },
        .{
            .source = "fn match_bars() {\n    match x { 1|2 => (), Some(3|4) => (), _ => () }\n" ++
                "    if let A|B = x {}\n}\n",
            .wanted = "fn match_bars() {\n    match x {\n        1 | 2 => (),\n" ++
                "        Some(3 | 4) => (),\n        _ => (),\n    }\n" ++
                "    if let A | B = x {}\n}\n",
        },
        .{
            .source = "fn un() { let v = - a; let w = ! a; let y = * a; let z = & a; " ++
                "let zz = & mut a; let q = & & a; let t = x * - y; if let & x = y {} }\n",
            .wanted = "fn un() {\n    let v = -a;\n    let w = !a;\n    let y = *a;\n" ++
                "    let z = &a;\n    let zz = &mut a;\n    let q = &&a;\n" ++
                "    let t = x * -y;\n    if let &x = y {}\n}\n",
        },
        .{
            .source = "fn types(a: & u8, b: & mut u8, c: * const u8, d: * mut u8, " ++
                "e: & & u8, f: & 'a u8) {}\n",
            .wanted = "fn types(a: &u8, b: &mut u8, c: *const u8, d: *mut u8, " ++
                "e: &&u8, f: &'a u8) {}\n",
        },
        .{
            .source = "fn rng() { let a = x ..y; let b = x.. y; let c = .. y; " ++
                "let d = x .. ; let e = x ..= y; let g = arr[1 .. 2]; for i in 0 .. n {} }\n",
            .wanted = "fn rng() {\n    let a = x..y;\n    let b = x..y;\n" ++
                "    let c = ..y;\n    let d = x..;\n    let e = x..=y;\n" ++
                "    let g = arr[1..2];\n    for i in 0..n {}\n}\n",
        },
        .{
            .source = "fn upd() { let s = S { a: 1, .. b }; let S{a,..} = s; " ++
                "match x { 1 ..= 5 => (), _ => () } }\n",
            .wanted = "fn upd() {\n    let s = S { a: 1, ..b };\n    let S { a, .. } = s;\n" ++
                "    match x {\n        1..=5 => (),\n        _ => (),\n    }\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "width checks measure printed spacing and keep macro argument commas stable" {
    const cases = [_]Case{
        .{
            .source = "fn f() -> S { Self{container,index:0} }\n",
            .wanted = "fn f() -> S {\n    Self {\n        container,\n" ++
                "        index: 0,\n    }\n}\n",
        },
        .{
            .source = "fn f() { assert_eq!(*Big::from_u64(0x2ffe).add_small(0x35)," ++
                "Big::from_u64(0x3033)); }\n",
            .wanted = "fn f() {\n    assert_eq!(\n" ++
                "        *Big::from_u64(0x2ffe).add_small(0x35),\n" ++
                "        Big::from_u64(0x3033)\n    );\n}\n",
        },
        .{
            .source = "fn f() {\n    x.map(|(first, rest)| {\n        (\n" ++
                "            first,\n            // SAFETY: ...\n" ++
                "            unsafe { Self::from_slice_unchecked(rest) }\n" ++
                "        )\n    })\n}\n",
            .wanted = "fn f() {\n    x.map(|(first, rest)| {\n        (\n" ++
                "            first,\n            // SAFETY: ...\n" ++
                "            unsafe { Self::from_slice_unchecked(rest) },\n" ++
                "        )\n    })\n}\n",
        },
        .{
            .source = "fn f() {\n    patterns_from_reader(file).map_err(|err| {\n" ++
                "        io::Error::new(\n            io::ErrorKind::Other,\n" ++
                "            format!(\"{}:{}\", path.display(), err)\n        )\n" ++
                "    })\n}\n",
            .wanted = "fn f() {\n    patterns_from_reader(file)\n" ++
                "        .map_err(|err| io::Error::new(io::ErrorKind::Other, " ++
                "format!(\"{}:{}\", path.display(), err)))\n}\n",
        },
        .{
            .source = "fn f() {\n    foo!(\n        slider_value(&app, slider,),\n" ++
                "        0.0,\n        \"Home jumps to range start\"\n    );\n}\n",
            .wanted = "fn f() {\n    foo!(\n        slider_value(&app, slider,),\n" ++
                "        0.0,\n        \"Home jumps to range start\"\n    );\n}\n",
        },
        .{
            .source = "fn f() {\n    foo!(slider_value(&app, slider,), 0.0, " ++
                "\"Home jumps to range start\");\n}\n",
            .wanted = "fn f() {\n    foo!(\n        slider_value(&app, slider,),\n" ++
                "        0.0,\n        \"Home jumps to range start\"\n    );\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "extern gets explicit C ABI and redundant semicolons, empty generics, and nested parens drop" {
    const cases = [_]Case{
        .{
            .source = "extern { fn g(); }\nextern fn h() {}\npub extern fn p() {}\n" ++
                "unsafe extern fn u() {}\nunsafe extern { fn ug(); }\n" ++
                "type F = extern fn();\ntype G = unsafe extern fn(u8) -> u8;\n" ++
                "extern crate foo;\nextern \"system\" fn s() {}\n",
            .wanted = "extern \"C\" {\n    fn g();\n}\nextern \"C\" fn h() {}\n" ++
                "pub extern \"C\" fn p() {}\nunsafe extern \"C\" fn u() {}\n" ++
                "unsafe extern \"C\" {\n    fn ug();\n}\ntype F = extern \"C\" fn();\n" ++
                "type G = unsafe extern \"C\" fn(u8) -> u8;\nextern crate foo;\n" ++
                "extern \"system\" fn s() {}\n",
        },
        .{
            .source = "fn ktulhu() { ;;;();;;;;;;;;() }\nfn empty_only() { ;;; }\n" ++
                "fn after_expr() { foo();;; bar(); }\n",
            .wanted = "fn ktulhu() {\n    ();\n    ()\n}\nfn empty_only() {}\n" ++
                "fn after_expr() {\n    foo();\n    bar();\n}\n",
        },
        .{
            .source = "fn f<>() -> Query<> { String::<>::from::<>(\"a\") }\n" ++
                "struct S<> {}\nimpl<> S<> {}\ntrait T<> {}\ntype F = for<> fn();\n" ++
                "fn g() { let x = foo::<>(1); let y: Vec<> = v; }\n",
            .wanted = "fn f() -> Query {\n    String::from(\"a\")\n}\n" ++
                "struct S {}\nimpl S {}\ntrait T {}\ntype F = fn();\n" ++
                "fn g() {\n    let x = foo(1);\n    let y: Vec = v;\n}\n",
        },
        .{
            .source = "fn p() { let y = ((a)); let z = (((a + b))); let u = (()); " ++
                "let t = ((a,)); let d = ((a) + (b)); }\n",
            .wanted = "fn p() {\n    let y = (a);\n    let z = (a + b);\n" ++
                "    let u = (());\n    let t = ((a,));\n    let d = ((a) + (b));\n}\n",
        },
        .{
            .source = "fn p2() { let ((x)) = y; type T = ((u8)); let w = ( ( a ) ); }\n",
            .wanted = "fn p2() {\n    let ((x)) = y;\n    type T = ((u8));\n" ++
                "    let w = (a);\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "rustfmt skip handles fields, variants, arms, inner attributes, and cfg_attr forms" {
    const cases = [_]Case{
        .{
            .source = "struct T {\n    #[rustfmt::skip]\n    x :  u8,\n" ++
                "    y :  u8,\n    z :  u8,\n}\n",
            .wanted = "struct T {\n    #[rustfmt::skip]\n    x :  u8,\n" ++
                "    y: u8,\n    z: u8,\n}\n",
        },
        .{
            .source = "enum E {\n    #[rustfmt::skip]\n    A ( u8 ),\n" ++
                "    B ( u8 ),\n    C ( u8 ),\n}\n",
            .wanted = "enum E {\n    #[rustfmt::skip]\n    A ( u8 ),\n" ++
                "    B(u8),\n    C(u8),\n}\n",
        },
        .{
            .source = "fn f() {\n    let s = T {\n        #[rustfmt::skip]\n" ++
                "        x :  1,\n        y :  2,\n    };\n    match x {\n" ++
                "        #[rustfmt::skip]\n        1  =>  2,\n        3  =>  4,\n" ++
                "    }\n}\n",
            .wanted = "fn f() {\n    let s = T {\n        #[rustfmt::skip]\n" ++
                "        x :  1,\n        y: 2,\n    };\n    match x {\n" ++
                "        #[rustfmt::skip]\n        1  =>  2,\n        3 => 4,\n" ++
                "    }\n}\n",
        },
        .{
            .source = "mod m {\n    #![rustfmt::skip]\n    fn  h ( ) { }\n}\n" ++
                "fn  after ( ) { }\n",
            .wanted = "mod m {\n    #![rustfmt::skip]\n    fn  h ( ) { }\n}\n" ++
                "fn after() {}\n",
        },
        .{
            .source = "#[cfg_attr(rustfmt, rustfmt::skip)]\nfn j ( ) { }\n" ++
                "#[cfg_attr(rustfmt, rustfmt_skip)]\nfn k ( ) { }\nfn l ( ) { }\n",
            .wanted = "#[cfg_attr(rustfmt, rustfmt::skip)]\nfn j ( ) { }\n" ++
                "#[cfg_attr(rustfmt, rustfmt_skip)]\nfn k ( ) { }\nfn l() {}\n",
        },
        .{
            .source = "#![cfg_attr(rustfmt, rustfmt::skip)]\nfn  m ( ) { }\n",
            .wanted = "#![cfg_attr(rustfmt, rustfmt::skip)]\nfn  m ( ) { }\n",
        },
        .{
            .source = "mod n {\n    #![cfg_attr(rustfmt, rustfmt::skip)]\n" ++
                "    fn  p ( ) { }\n}\n",
            .wanted = "mod n {\n    #![cfg_attr(rustfmt, rustfmt::skip)]\n" ++
                "    fn  p ( ) { }\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "top-level items split cleanly and use, mod, and extern crate sort safely" {
    const cases = [_]Case{
        .{
            .source = "const A: u8 = 1; fn f() {}\n" ++
                "struct S; struct T;\n" ++
                "extern crate c; type U = u8;\n" ++
                "use a::b; fn g() {}\n",
            .wanted = "const A: u8 = 1;\nfn f() {}\n" ++
                "struct S;\nstruct T;\n" ++
                "extern crate c;\ntype U = u8;\n" ++
                "use a::b;\nfn g() {}\n",
        },
        .{
            .source = "fn f() {} fn g() {}\n" ++
                "struct S {} struct T {}\n" ++
                "enum E {} trait Q {}\n" ++
                "mod m {} fn h() {}\n",
            .wanted = "fn f() {}\nfn g() {}\n" ++
                "struct S {}\nstruct T {}\n" ++
                "enum E {}\ntrait Q {}\n" ++
                "mod m {}\nfn h() {}\n",
        },
        .{
            .source = "use a::b; fn f(it: &mut I) -> S {\n" ++
                "    S {\n        b: it.next(),\n        a: it.next(),\n    }\n}\n" ++
                "static X: u8 = 1;\n",
            .wanted = "use a::b;\nfn f(it: &mut I) -> S {\n" ++
                "    S {\n        b: it.next(),\n        a: it.next(),\n    }\n}\n" ++
                "static X: u8 = 1;\n",
        },
        .{
            .source = "use a::b; fn f() -> C {\n    c(\"z, y\", \"b, a\")\n}\n" ++
                "static X: u8 = 1;\n",
            .wanted = "use a::b;\nfn f() -> C {\n    c(\"z, y\", \"b, a\")\n}\n" ++
                "static X: u8 = 1;\n",
        },
        .{
            .source = "extern crate b;\nextern crate a;\n",
            .wanted = "extern crate a;\nextern crate b;\n",
        },
        .{
            .source = "pub extern crate z;\nextern crate b as x;\n" ++
                "extern crate a;\nextern crate b as w;\n",
            .wanted = "extern crate a;\nextern crate b as w;\n" ++
                "extern crate b as x;\npub extern crate z;\n",
        },
        .{
            .source = "#[macro_use]\nextern crate z;\nextern crate a;\n",
            .wanted = "#[macro_use]\nextern crate z;\nextern crate a;\n",
        },
        .{
            .source = "mod d;\nmod c;\npub mod f;\nmod e;\n",
            .wanted = "mod c;\nmod d;\nmod e;\npub mod f;\n",
        },
        .{
            .source = "pub(crate) mod z;\npub mod b;\nmod a;\npub(super) mod m;\n",
            .wanted = "mod a;\npub mod b;\npub(super) mod m;\npub(crate) mod z;\n",
        },
        .{
            .source = "mod d;\nmod b {}\nmod c;\nmod a;\n",
            .wanted = "mod d;\nmod b {}\nmod a;\nmod c;\n",
        },
        .{
            .source = "#[cfg(test)]\nmod z;\nmod a;\n#[cfg(unix)]\nmod b;\n",
            .wanted = "mod a;\n#[cfg(unix)]\nmod b;\n#[cfg(test)]\nmod z;\n",
        },
        .{
            .source = "/// doc\nmod z;\nmod a;\n",
            .wanted = "mod a;\n/// doc\nmod z;\n",
        },
        .{
            .source = "#[macro_use]\nmod z;\nmod a;\n",
            .wanted = "#[macro_use]\nmod z;\nmod a;\n",
        },
        .{
            .source = "mod outer {\n    mod b;\n    mod a;\n}\n",
            .wanted = "mod outer {\n    mod a;\n    mod b;\n}\n",
        },
        .{
            .source = "mod b; mod a;\nextern crate b; extern crate a;\n",
            .wanted = "mod a;\nmod b;\nextern crate a;\nextern crate b;\n",
        },
        .{
            .source = "mod b;\nmod r#a;\nmod a;\n",
            .wanted = "mod r#a;\nmod a;\nmod b;\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "where clauses, macro_rules bodies, and Allman braces match rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn g<T>(x: T) -> T where T: Copy { x }\n",
            .wanted = "fn g<T>(x: T) -> T\nwhere\n    T: Copy,\n{\n    x\n}\n",
        },
        .{
            .source = "fn g<T>(x: T) where T: Copy {}\n",
            .wanted = "fn g<T>(x: T)\nwhere\n    T: Copy,\n{\n}\n",
        },
        .{
            .source = "fn g<T, U>(x: T, y: U) -> T where T: Copy, U: Clone { x }\n",
            .wanted = "fn g<T, U>(x: T, y: U) -> T\nwhere\n    T: Copy,\n" ++
                "    U: Clone,\n{\n    x\n}\n",
        },
        .{
            .source = "impl<T> X for Y<T> where T: Copy { fn a() {} }\n",
            .wanted = "impl<T> X for Y<T>\nwhere\n    T: Copy,\n{\n    fn a() {}\n}\n",
        },
        .{
            .source = "impl<T> X for Y<T> where T: Copy {}\n",
            .wanted = "impl<T> X for Y<T> where T: Copy {}\n",
        },
        .{
            .source = "struct S<T> where T: Copy { a: T }\n",
            .wanted = "struct S<T>\nwhere\n    T: Copy,\n{\n    a: T,\n}\n",
        },
        .{
            .source = "struct S<T> where T: Copy {}\n",
            .wanted = "struct S<T>\nwhere\n    T: Copy, {}\n",
        },
        .{
            .source = "struct S<T>(T) where T: Copy;\n",
            .wanted = "struct S<T>(T)\nwhere\n    T: Copy;\n",
        },
        .{
            .source = "trait Q where Self: Sized { fn a(&self); }\n",
            .wanted = "trait Q where\n    Self: Sized,\n{\n    fn a(&self);\n}\n",
        },
        .{
            .source = "trait Q<T> where T: Copy { fn a(&self); }\n",
            .wanted = "trait Q<T>\nwhere\n    T: Copy,\n{\n    fn a(&self);\n}\n",
        },
        .{
            .source = "enum E<T> where T: Copy { A(T) }\n",
            .wanted = "enum E<T>\nwhere\n    T: Copy,\n{\n    A(T),\n}\n",
        },
        .{
            .source = "type A<T> where T: Copy = T;\n",
            .wanted = "type A<T>\nwhere\n    T: Copy,\n= T;\n",
        },
        .{
            .source = "macro_rules! m { () => {} }\n",
            .wanted = "macro_rules! m {\n    () => {};\n}\n",
        },
        .{
            .source = "macro_rules! p{() => {}}\n",
            .wanted = "macro_rules! p {\n    () => {};\n}\n",
        },
        .{
            .source = "macro_rules! m { () => { 1 } }\n",
            .wanted = "macro_rules! m {\n    () => {\n        1\n    };\n}\n",
        },
        .{
            .source = "macro_rules! n { ($x:expr) => { $x + 1 }; " ++
                "($x:expr, $y:expr) => { $x + $y } }\n",
            .wanted = "macro_rules! n {\n    ($x:expr) => {\n        $x + 1\n    };\n" ++
                "    ($x:expr, $y:expr) => {\n        $x + $y\n    };\n}\n",
        },
        .{
            .source = "macro_rules! q {\n    () => {}; (a) => {}\n}\n",
            .wanted = "macro_rules! q {\n    () => {};\n    (a) => {};\n}\n",
        },
        .{
            .source = "macro_rules! empty {}\n",
            .wanted = "macro_rules! empty {}\n",
        },
        .{
            .source = "fn k()\n{\n    loop\n    {\n        e();\n    }\n}\n",
            .wanted = "fn k() {\n    loop {\n        e();\n    }\n}\n",
        },
        .{
            .source = "fn k() {\n    'a: loop\n    {\n        break 'a;\n    }\n}\n",
            .wanted = "fn k() {\n    'a: loop {\n        break 'a;\n    }\n}\n",
        },
        .{
            .source = "enum E\n{\n    A,\n}\nstruct S\n{\n    a: u8,\n}\n" ++
                "trait T\n{\n    fn a();\n}\n",
            .wanted = "enum E {\n    A,\n}\nstruct S {\n    a: u8,\n}\ntrait T {\n    fn a();\n}\n",
        },
        .{
            .source = "mod m\n{\n    fn a() {}\n}\nextern \"C\"\n{\n    fn b();\n}\n",
            .wanted = "mod m {\n    fn a() {}\n}\nextern \"C\" {\n    fn b();\n}\n",
        },
        .{
            .source = "fn f() {\n    if a {\n        b();\n    }\n    else\n    {\n" ++
                "        c();\n    }\n    let x = unsafe\n    {\n        d()\n    };\n" ++
                "    let y = async move\n    {\n        e()\n    };\n}\n",
            .wanted = "fn f() {\n    if a {\n        b();\n    } else {\n" ++
                "        c();\n    }\n    let x = unsafe { d() };\n" ++
                "    let y = async move { e() };\n}\n",
        },
        .{
            .source = "fn f() {\n    match x {\n        A =>\n        {\n" ++
                "            a();\n            b();\n        }\n        _ => {}\n    }\n" ++
                "    let s = S\n    {\n        a: 1,\n    };\n}\n",
            .wanted = "fn f() {\n    match x {\n        A => {\n" ++
                "            a();\n            b();\n        }\n        _ => {}\n    }\n" ++
                "    let s = S { a: 1 };\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "signatures broken outside params and lists with line comments match rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn f(a: u8,\n    b: u8) -> X<A,\n    B> {\n    body()\n}\n",
            .wanted = "fn f(a: u8, b: u8) -> X<A, B> {\n    body()\n}\n",
        },
        .{
            .source = "fn f(\n    a: u8,\n)\n    -> u8 {\n    a\n}\n",
            .wanted = "fn f(a: u8) -> u8 {\n    a\n}\n",
        },
        .{
            .source = "fn f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: u8,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: u8,\n" ++
                ")\n    -> X<A,\n    B> {\n    body()\n}\n",
            .wanted = "fn f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: u8,\n" ++
                "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: u8,\n" ++
                ") -> X<A, B> {\n    body()\n}\n",
        },
        .{
            .source = "fn g() { foo(a, // c\nb, c); }\n",
            .wanted = "fn g() {\n    foo(\n        a, // c\n        b, c,\n    );\n}\n",
        },
        .{
            .source = "fn g() { foo(a(), // c\nb(), c()); }\n",
            .wanted = "fn g() {\n    foo(\n        a(), // c\n        b(),\n" ++
                "        c(),\n    );\n}\n",
        },
        .{
            .source = "fn g() { let v = vec![a, // c\nb]; }\n",
            .wanted = "fn g() {\n    let v = vec![\n        a, // c\n        b,\n    ];\n}\n",
        },
        .{
            .source = "fn g() { let v = [a, // c\nb]; }\n",
            .wanted = "fn g() {\n    let v = [\n        a, // c\n        b,\n    ];\n}\n",
        },
        .{
            .source = "fn h(a: u8, // c\nb: u8) {}\n",
            .wanted = "fn h(\n    a: u8, // c\n    b: u8,\n) {\n}\n",
        },
        .{
            .source = "fn h(a: u8, // c\nb: u8) { a + b; }\n",
            .wanted = "fn h(\n    a: u8, // c\n    b: u8,\n) {\n    a + b;\n}\n",
        },
        .{
            .source = "fn g() { let t = (a, // c\nb); }\n",
            .wanted = "fn g() {\n    let t = (\n        a, // c\n        b,\n    );\n}\n",
        },
        .{
            .source = "fn g() { foo(a, /* c */ b); }\n",
            .wanted = "fn g() {\n    foo(a, /* c */ b);\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "match arm flattening and closure closing braces match rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn f() { match x { A => { foo() } C => { return } " ++
                "D => { break } _ => { continue } } }\n",
            .wanted = "fn f() {\n    match x {\n        A => foo(),\n" ++
                "        C => return,\n        D => break,\n" ++
                "        _ => continue,\n    }\n}\n",
        },
        .{
            .source = "fn f() { match x { A => { return 1 } B => { break 1 } " ++
                "C => { break 'a } D => { continue 'a } } }\n",
            .wanted = "fn f() {\n    match x {\n        A => return 1,\n" ++
                "        B => break 1,\n        C => break 'a,\n" ++
                "        D => continue 'a,\n    }\n}\n",
        },
        .{
            .source = "fn f() { match x { A => { return; } B => { break; } } }\n",
            .wanted = "fn f() {\n    match x {\n        A => {\n            return;\n" ++
                "        }\n        B => {\n            break;\n        }\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    match x {\n        Err(tick) => {\n" ++
                "            unsafe {\n                g(tick);\n            }\n" ++
                "            some_long_function_name(\n" ++
                "                aaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "                bbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "                cccccccccccccccccccccccc,\n" ++
                "            )\n        }\n    }\n}\n",
            .wanted = "fn f() {\n    match x {\n        Err(tick) => {\n" ++
                "            unsafe {\n                g(tick);\n            }\n" ++
                "            some_long_function_name(\n" ++
                "                aaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
                "                bbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
                "                cccccccccccccccccccccccc,\n" ++
                "            )\n        }\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    match x {\n        A => {\n" ++
                "            loop {\n                b();\n            }\n" ++
                "            tail()\n        }\n    }\n}\n",
            .wanted = "fn f() {\n    match x {\n        A => {\n" ++
                "            loop {\n                b();\n            }\n" ++
                "            tail()\n        }\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    match x {\n        Err(tick) => {\n" ++
                "            S { a: 1 }.foo()\n        }\n    }\n}\n",
            .wanted = "fn f() {\n    match x {\n        Err(tick) => S { a: 1 }.foo(),\n" ++
                "    }\n}\n",
        },
        .{
            .source = "fn g(x: u8) -> u8 {\n    match x {\n        1 => 1, // c23\n" ++
                "        n if n > 3 => { n } // c25\n    }\n}\n",
            .wanted = "fn g(x: u8) -> u8 {\n    match x {\n        1 => 1,          // c23\n" ++
                "        n if n > 3 => n, // c25\n    }\n}\n",
        },
        .{
            .source = "fn f() {\nlet search = |input: &InputValue, patset: &mut PatternSet|\n" ++
                "{\nOk(re.which_overlapping_matches(input, patset))\n};\n" ++
                "run_search(&mut table);\n}\n",
            .wanted = "fn f() {\n" ++
                "    let search = |input: &InputValue, patset: &mut PatternSet| {\n" ++
                "        Ok(re.which_overlapping_matches(input, patset))\n    };\n" ++
                "    run_search(&mut table);\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "closure seats and give-up marks do not spill across statements or comments" {
    const x113: [113]u8 = @splat('x');
    const x95: [95]u8 = @splat('x');

    const cases = [_]Case{
        .{
            .source = "fn c() {\n    x(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n" ++
                "    let compute = |point| { sprite.compute_pixel_space_point(" ++
                "point, anchor, &image_assets, &texture_atlas_assets) };\n}\n",
            .wanted = "fn c() {\n    x(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n" ++
                "    let compute = |point| {\n" ++
                "        sprite.compute_pixel_space_point(" ++
                "point, anchor, &image_assets, &texture_atlas_assets)\n    };\n}\n",
        },
        .{
            .source = "fn registry_loc() -> SourceId {\n" ++
                "let example_dot = EXAMPLE_DOT_COM.get_or_init(|| {\n" ++
                "SourceId::for_registry(&\"https://example.com\".into_url().unwrap()).unwrap()\n" ++
                "});\n*example_dot\n}\n",
            .wanted = "fn registry_loc() -> SourceId {\n" ++
                "    let example_dot = EXAMPLE_DOT_COM.get_or_init(|| {\n" ++
                "        SourceId::for_registry(&\"https://example.com\".into_url().unwrap())" ++
                ".unwrap()\n    });\n    *example_dot\n}\n",
        },
        .{
            .source = "fn f() {\n    let p = project()\n        .file()\n        .build();\n" ++
                "    let q = project().with(\"" ++ x113 ++ "\");\n}\n",
            .wanted = "fn f() {\n    let p = project().file().build();\n" ++
                "    let q = project().with(\"" ++ x113 ++ "\");\n}\n",
        },
        .{
            .source = "             #![cfg(not(miri))] // Miri does not support " ++
                "custom allocators (also, Miri is \"odd\" by default with 50% chance)\n" ++
                "         use std::alloc::System;\nfn f() {}\n",
            .wanted = "#![cfg(not(miri))] // Miri does not support " ++
                "custom allocators (also, Miri is \"odd\" by default with 50% chance)\n" ++
                "use std::alloc::System;\nfn f() {}\n",
        },
        .{
            .source = "fn f() {\n             let a = 1; // " ++ x95 ++ "\n" ++
                "         let b = 2;\n}\n",
            .wanted = "fn f() {\n    let a = 1; // " ++ x95 ++ "\n    let b = 2;\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "vertical tuple patterns, attributes, let-else, let-chains, and comments match rustfmt" {
    const cases = [_]Case{
        .{
            .source = "const A: &[&str] = &[\n" ++
                "    \"hang-on-deeply-nested-dyn.rs\", // exponential time\n" ++
                "    \"dyn-rpit-and-let.rs\", // unexpected free variable with depth ^1.0 " ++
                "with outer binder ^0 xx\n" ++
                "    \"issue-16098.rs\", // Huge recursion limit for macros?\n" ++
                "];\n",
            .wanted = "const A: &[&str] = &[\n" ++
                "    \"hang-on-deeply-nested-dyn.rs\", // exponential time\n" ++
                "    \"dyn-rpit-and-let.rs\", // unexpected free variable with depth ^1.0 " ++
                "with outer binder ^0 xx\n" ++
                "    \"issue-16098.rs\",      // Huge recursion limit for macros?\n" ++
                "];\n",
        },
        .{
            .source = "fn f() {\n    let (\n" ++
                "        mut a_very_long_binding_name_one,\n" ++
                "        mut a_very_long_binding_name_two,\n" ++
                "        mut a_very_long_binding_name_three\n" ++
                "    ) = x;\n}\n",
            .wanted = "fn f() {\n    let (\n" ++
                "        mut a_very_long_binding_name_one,\n" ++
                "        mut a_very_long_binding_name_two,\n" ++
                "        mut a_very_long_binding_name_three,\n" ++
                "    ) = x;\n}\n",
        },
        .{
            .source = "#[diagnostic::on_unimplemented(\n" ++
                "    message = \"{Self}xx is not a valid system\",\n" ++
                "    label = \"invalid system\"\n" ++
                ")]\n" ++
                "pub trait SystemParamFunction<Marker>: Send + Sync + 'static {}\n",
            .wanted = "#[diagnostic::on_unimplemented(\n" ++
                "    message = \"{Self}xx is not a valid system\",\n" ++
                "    label = \"invalid system\"\n" ++
                ")]\n" ++
                "pub trait SystemParamFunction<Marker>: Send + Sync + 'static {}\n",
        },
        .{
            .source = "fn f() {\n    {\n        {\n            {\n" ++
                "                #[cfg(not(all(\n" ++
                "                    not(loom),\n" ++
                "                    feature = \"sync\",\n" ++
                "                    any(feature = \"rt\", feature = \"macros\")\n" ++
                "                )))]\n" ++
                "                fn g() {}\n" ++
                "            }\n        }\n    }\n}\n",
            .wanted = "fn f() {\n    {\n        {\n            {\n" ++
                "                #[cfg(not(all(\n" ++
                "                    not(loom),\n" ++
                "                    feature = \"sync\",\n" ++
                "                    any(feature = \"rt\", feature = \"macros\")\n" ++
                "                )))]\n" ++
                "                fn g() {}\n" ++
                "            }\n        }\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    let Some(y) = v else {\n" ++
                "        panic!(\"no\")\n    };\n}\n",
            .wanted = "fn f() {\n    let Some(y) = v else { panic!(\"no\") };\n}\n",
        },
        .{
            .source = "fn f() {\n    let Some(y) = v else {\n        return\n    };\n}\n",
            .wanted = "fn f() {\n    let Some(y) = v else { return };\n}\n",
        },
        .{
            .source = "fn f() {\n    let Some(y) = v else {\n        return;\n    };\n}\n",
            .wanted = "fn f() {\n    let Some(y) = v else {\n        return;\n    };\n}\n",
        },
        .{
            .source = "fn f() {\n    if let Some(a) = v && a > 1 {\n        x();\n    }\n}\n",
            .wanted = "fn f() {\n    if let Some(a) = v\n        && a > 1\n    {\n" ++
                "        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    if let Some(a) = v && let Ok(b) = r {\n" ++
                "        x();\n    }\n}\n",
            .wanted = "fn f() {\n    if let Some(a) = v\n        && let Ok(b) = r\n    {\n" ++
                "        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    while let Some(a) = v.pop() && a.is_ok() {\n" ++
                "        x();\n    }\n}\n",
            .wanted = "fn f() {\n    while let Some(a) = v.pop()\n        && a.is_ok()\n    {\n" ++
                "        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    if a\n        && let Some(b) = v\n    {\n" ++
                "        x();\n    }\n}\n",
            .wanted = "fn f() {\n    if a && let Some(b) = v {\n        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    if a && b && let Some(c) = v {\n        x();\n    }\n}\n",
            .wanted = "fn f() {\n    if a && b\n        && let Some(c) = v\n    {\n" ++
                "        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    if a && let Some(b) = v && c {\n        x();\n    }\n}\n",
            .wanted = "fn f() {\n    if a && let Some(b) = v\n        && c\n    {\n" ++
                "        x();\n    }\n}\n",
        },
        .{
            .source = "fn f() {\n    if let Some(a) = &&x {\n        y();\n    }\n}\n",
            .wanted = "fn f() {\n    if let Some(a) = &&x {\n        y();\n    }\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "impl headers, impl Fn parameters, and trait bound pluses match rustfmt" {
    const cases = [_]Case{
        .{
            .source = "impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>, " ++
                "Neighbors: Iterator<Item = N>> TarjanScc<'graph, N, S, A, Neighbors> {\n" ++
                "    fn f() {}\n}\n",
            .wanted = "impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>, " ++
                "Neighbors: Iterator<Item = N>>\n" ++
                "    TarjanScc<'graph, N, S, A, Neighbors>\n{\n    fn f() {}\n}\n",
        },
        .{
            .source = "impl<\n    'graph,\n    N: GraphNodeId,\n    S: BuildHasher,\n" ++
                "    A: Iterator<Item = N>,\n    Neighbors: Iterator<Item = N>,\n" ++
                "> TarjanScc<'graph, N, S, A, Neighbors> {\n    fn f() {}\n}\n",
            .wanted = "impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>, " ++
                "Neighbors: Iterator<Item = N>>\n" ++
                "    TarjanScc<'graph, N, S, A, Neighbors>\n{\n    fn f() {}\n}\n",
        },
        .{
            .source = "impl X {\n    pub unsafe fn add_create_instance_callback(\n" ++
                "        &mut self,\n" ++
                "        callback: impl Fn(&mut wgpu::hal::vulkan::CreateInstanceCallbackArgs, " ++
                "&mut AdditionalVulkanFeatures)\n" ++
                "            + Send\n            + Sync\n            + 'static,\n" ++
                "    ) {\n    }\n}\n",
            .wanted = "impl X {\n    pub unsafe fn add_create_instance_callback(\n" ++
                "        &mut self,\n" ++
                "        callback: impl Fn(\n" ++
                "            &mut wgpu::hal::vulkan::CreateInstanceCallbackArgs,\n" ++
                "            &mut AdditionalVulkanFeatures,\n" ++
                "        ) + Send\n        + Sync\n        + 'static,\n" ++
                "    ) {\n    }\n}\n",
        },
        .{
            .source = "impl X {\n    pub fn with_watcher(\n        mut self,\n" ++
                "        watcher: impl FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>>\n" ++
                "            + Send\n            + Sync\n            + 'static,\n" ++
                "    ) -> Self {\n        self\n    }\n}\n",
            .wanted = "impl X {\n    pub fn with_watcher(\n        mut self,\n" ++
                "        watcher: impl FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>>\n" ++
                "        + Send\n        + Sync\n        + 'static,\n" ++
                "    ) -> Self {\n        self\n    }\n}\n",
        },
        .{
            .source = "struct S {\n    f: Box<\n" ++
                "        dyn FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>>\n" ++
                "        + Send\n        + Sync,\n    >,\n}\n",
            .wanted = "struct S {\n    f: Box<\n" ++
                "        dyn FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>>\n" ++
                "            + Send\n            + Sync,\n    >,\n}\n",
        },
        .{
            .source = "impl X {\n    pub fn with_watcher(mut self, watcher: " ++
                "impl FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>> + Send + Sync + 'static) -> Self {\n" ++
                "        self\n    }\n}\n",
            .wanted = "impl X {\n    pub fn with_watcher(\n        mut self,\n" ++
                "        watcher: impl FnMut(async_channel::Sender<AssetSourceEvent>) -> " ++
                "Option<Box<dyn AssetWatcher>>\n" ++
                "        + Send\n        + Sync\n        + 'static,\n" ++
                "    ) -> Self {\n        self\n    }\n}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "return Err breaks at rustfmt exact 100 and 101 column thresholds" {
    const a78 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a79 = a78 ++ "a";
    const a82 = a79 ++ "aaa";
    const a83 = a82 ++ "a";
    const cases = [_]Case{
        .{
            .source = "fn f() -> R {\n" ++
                "    return Err(s.e(" ++ a78 ++ "));\n" ++
                "}\n",
            .wanted = "fn f() -> R {\n" ++
                "    return Err(s.e(" ++ a78 ++ "));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() -> R {\n" ++
                "    return Err(s.e(" ++ a79 ++ "));\n" ++
                "}\n",
            .wanted = "fn f() -> R {\n" ++
                "    return Err(\n" ++
                "        s.e(" ++ a79 ++ ")\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() -> R {\n" ++
                "    return Err(" ++ a82 ++ ");\n" ++
                "}\n",
            .wanted = "fn f() -> R {\n" ++
                "    return Err(" ++ a82 ++ ");\n" ++
                "}\n",
        },
        .{
            .source = "fn f() -> R {\n" ++
                "    return Err(" ++ a83 ++ ");\n" ++
                "}\n",
            .wanted = "fn f() -> R {\n" ++
                "    return Err(\n" ++
                "        " ++ a83 ++ ",\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if b0 {\n" ++
                "        if b1 {\n" ++
                "            if b2 {\n" ++
                "                if b3 {\n" ++
                "                    if b4 {\n" ++
                "                        if b5 {\n" ++
                "                            return Err(io::const_error!(io::ErrorKind::Other" ++
                ", \"unable to connec\"));\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if b0 {\n" ++
                "        if b1 {\n" ++
                "            if b2 {\n" ++
                "                if b3 {\n" ++
                "                    if b4 {\n" ++
                "                        if b5 {\n" ++
                "                            return Err(io::const_error!(io::ErrorKind::Other" ++
                ", \"unable to connec\"));\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if b0 {\n" ++
                "        if b1 {\n" ++
                "            if b2 {\n" ++
                "                if b3 {\n" ++
                "                    if b4 {\n" ++
                "                        if b5 {\n" ++
                "                            return Err(io::const_error!(io::ErrorKind::Other" ++
                ", \"unable to connect\"));\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if b0 {\n" ++
                "        if b1 {\n" ++
                "            if b2 {\n" ++
                "                if b3 {\n" ++
                "                    if b4 {\n" ++
                "                        if b5 {\n" ++
                "                            return Err(io::const_error!(\n" ++
                "                                io::ErrorKind::Other,\n" ++
                "                                \"unable to connect\"\n" ++
                "                            ));\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a value opening with a flat block breaks after equals past the width" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let param =\n" ++
                "        unsafe { Param::get_param(&mut self.param_state, &self.meta, world, " ++
                "change_tick_x) }?;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let param =\n" ++
                "        unsafe { Param::get_param(&mut self.param_state, &self.meta, world, " ++
                "change_tick_x) }?;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let param = unsafe { Param::get_param(&mut self.param_state, &self.meta," ++
                " world, change_tick_x) }?;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let param =\n" ++
                "        unsafe { Param::get_param(&mut self.param_state, &self.meta, world, " ++
                "change_tick_x) }?;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let p: *const *mut libc::aiocb =\n" ++
                "        unsafe { self.aiocb.as_mut().get_unchecked_mut() } as *const _ as " ++
                "*const *mut _;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let p: *const *mut libc::aiocb =\n" ++
                "        unsafe { self.aiocb.as_mut().get_unchecked_mut() } as *const _ as " ++
                "*const *mut _;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "an assignment of a call holding a call stays broken past the width" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    downsample_depth_pipelines.first_multisample.pipeline_id =\n" ++
                "        Some(specialized_compute_pipelines.specialize(\n" ++
                "            &pipeline_cache,\n" ++
                "            &downsample_depth_pipelines.first_multisample,\n" ++
                "            DownsampleDepthPipelineKey::MULTISAMPLE,\n" ++
                "        ));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    downsample_depth_pipelines.first_multisample.pipeline_id =\n" ++
                "        Some(specialized_compute_pipelines.specialize(\n" ++
                "            &pipeline_cache,\n" ++
                "            &downsample_depth_pipelines.first_multisample,\n" ++
                "            DownsampleDepthPipelineKey::MULTISAMPLE,\n" ++
                "        ));\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "an if value whose head passes the width moves after equals" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_aa) {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_aa) {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_aaa) {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_aaa)\n" ++
                "        {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_ignore) {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        let ig_matcher =\n" ++
                "            if !self.inner.opts.ignore || " ++
                "!ignore_files_list.is_none_or(|i| i.has_ignore) {\n" ++
                "                Gitignore::empty()\n" ++
                "            } else {\n" ++
                "                m\n" ++
                "            };\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "an arm block holding one call respects its trailing comma width" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match v {\n" ++
                "        ValidateShader::Disabled => unsafe {\n" ++
                "            render_device.create_shader_module(module_descriptor)\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match v {\n" ++
                "        ValidateShader::Disabled => unsafe {\n" ++
                "            render_device.create_shader_module(module_descriptor)\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match v {\n" ++
                "        ValidateShader::Disabled => unsafe {\n" ++
                "            render_device.create_shader_module(module_descripto)\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match v {\n" ++
                "        ValidateShader::Disabled => unsafe { " ++
                "render_device.create_shader_module(module_descripto) },\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "arm lines past the width keep or receive a block" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match e {\n" ++
                "        AssetLoadError::RequestedHandleTypeMismatchXXXXXXXXXXXXXX(err) => " ++
                "Self::RequestedHandleTypeMismatch {\n" ++
                "            requested: err.requested,\n" ++
                "            actual_asset_name: err.actual_asset_name,\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match e {\n" ++
                "        AssetLoadError::RequestedHandleTypeMismatchXXXXXXXXXXXXXX(err) => {\n" ++
                "            Self::RequestedHandleTypeMismatch {\n" ++
                "                requested: err.requested,\n" ++
                "                actual_asset_name: err.actual_asset_name,\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match e {\n" ++
                "        SomeVeryLongVariantNameWithMoreChars(variant_id, f, args, extra) => {\n" ++
                "            infcx.interner.db().field_types(variant_id)" ++
                "[f.to_local_field_id()]\n" ++
                "                .ty()\n" ++
                "                .instantiate(infcx.interner, args)\n" ++
                "                .skip_norm_wip()\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match e {\n" ++
                "        SomeVeryLongVariantNameWithMoreChars(variant_id, f, args, extra) => {\n" ++
                "            infcx.interner.db().field_types(variant_id)" ++
                "[f.to_local_field_id()]\n" ++
                "                .ty()\n" ++
                "                .instantiate(infcx.interner, args)\n" ++
                "                .skip_norm_wip()\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match node {\n" ++
                "        SomeLongPatternNameHere::Variant(node)\n" ++
                "            if <Either<ast::Item, ast::Variant>>::can_cast(node.kind()) =>\n" ++
                "        {\n" ++
                "            match ast::Item::cast(node.clone()) {\n" ++
                "                Some(it) => it,\n" ++
                "                None => return,\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match node {\n" ++
                "        SomeLongPatternNameHere::Variant(node)\n" ++
                "            if <Either<ast::Item, ast::Variant>>::can_cast(node.kind()) =>\n" ++
                "        {\n" ++
                "            match ast::Item::cast(node.clone()) {\n" ++
                "                Some(it) => it,\n" ++
                "                None => return,\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a single-line macro argument is not hugged into its call past the width" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(\n" ++
                "                json!({ \"app_name\": \"demo\", " ++
                "\"bevy_version\": \"0.20.0-dev\", \"sub_app\": \"main\" }),\n" ++
                "            )\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(\n" ++
                "                json!({ \"app_name\": \"demo\", " ++
                "\"bevy_version\": \"0.20.0-dev\", \"sub_app\": \"main\" }),\n" ++
                "            )\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(\n" ++
                "                json!({ \"a\": 1 }),\n" ++
                "            )\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(json!({ \"a\": 1 })).unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(\n" ++
                "                json!({\n" ++
                "                    \"app_name\": \"demo\",\n" ++
                "                    \"bevy_version\": \"0.20.0-dev\",\n" ++
                "                    \"sub_app\": \"main\"\n" ++
                "                }),\n" ++
                "            )\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(json!({\n" ++
                "                \"app_name\": \"demo\",\n" ++
                "                \"bevy_version\": \"0.20.0-dev\",\n" ++
                "                \"sub_app\": \"main\"\n" ++
                "            }))\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a broken call holding a call with a simple block argument is joined" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get({ b }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get({ b }));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(unsafe { b }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get(unsafe { b }));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(async { b }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get(async { b }));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(|param: Path<Param>| async move { param.0.0 }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get(|param: Path<Param>| async move { param.0.0 }));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get({}),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get({}));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get({\n" ++
                "            x();\n" ++
                "            b\n" ++
                "        }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get({\n" ++
                "            x();\n" ++
                "            b\n" ++
                "        }),\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a logical or operand after a turbofish call keeps steady indentation" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        || b::<S>()\n" ++
                "        ||ddddddddddddddddddddddddddddddddddddddddd;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "        || b::<S>()\n" ++
                "        || ddddddddddddddddddddddddddddddddddddddddd;\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a single-line call with shifted source indent gets no stray comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let p = 1;\n" ++
                "         p.cargo(\"vendor --respect-source-config -s bar/Cargo.toml " ++
                "--manifest-path foo/Cargo.toml\")\n" ++
                ".run();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let p = 1;\n" ++
                "    p.cargo(\"vendor --respect-source-config -s bar/Cargo.toml " ++
                "--manifest-path foo/Cargo.toml\")\n" ++
                "        .run();\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "chain overflow layout is independent of source indentation" {
    const wanted = "mod tests {\n" ++
        "    fn f() {\n" ++
        "        let res = SearcherBuilder::new().build().search_reader(\n" ++
        "            &matcher,\n" ++
        "            SHERLOCK,\n" ++
        "            printer.sink(&matcher),\n" ++
        "        );\n" ++
        "    }\n" ++
        "}\n";
    const cases = [_]Case{
        .{
            .source = "mod tests {\n" ++
                "fn f() {\n" ++
                "let res = SearcherBuilder::new().build().search_reader(\n" ++
                "&matcher,\n" ++
                "SHERLOCK,\n" ++
                "printer.sink(&matcher),\n" ++
                ");\n" ++
                "}\n" ++
                "}\n",
            .wanted = wanted,
        },
        .{
            .source = "mod tests {\n" ++
                "    fn f() {\n" ++
                "    let res = SearcherBuilder::new().build().search_reader(\n" ++
                "        &matcher,\n" ++
                "        SHERLOCK,\n" ++
                "        printer.sink(&matcher),\n" ++
                "    );\n" ++
                "    }\n" ++
                "}\n",
            .wanted = wanted,
        },
        .{
            .source = wanted,
            .wanted = wanted,
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a chain head of exactly 100 columns with semicolon breaks its call" {
    const head = "fn f() {\n" ++
        "    if b0 {\n" ++
        "        if b1 {\n" ++
        "            if b2 {\n" ++
        "                if b3 {\n";
    const tail = "                }\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";
    const cases = [_]Case{
        .{
            .source = head ++
                "                    let w =\n" ++
                "                        super::file::FileWatcher::new(path.clone(), sender, " ++
                "file_debounce_wait_time)\n" ++
                "                            .unwrap_or_else(|e| e);\n" ++
                tail,
            .wanted = head ++
                "                    let w = super::file::FileWatcher::new(\n" ++
                "                        path.clone(),\n" ++
                "                        sender,\n" ++
                "                        file_debounce_wait_time,\n" ++
                "                    )\n" ++
                "                    .unwrap_or_else(|e| e);\n" ++
                tail,
        },
        .{
            .source = head ++
                "                    let w =\n" ++
                "                        super::file::FileWatcher::new(path.clone(), sender, " ++
                "file_debounce_wait_tim)\n" ++
                "                            .unwrap_or_else(|e| e);\n" ++
                tail,
            .wanted = head ++
                "                    let w =\n" ++
                "                        super::file::FileWatcher::new(path.clone(), sender, " ++
                "file_debounce_wait_tim)\n" ++
                "                            .unwrap_or_else(|e| e);\n" ++
                tail,
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a call holding a string with a method call breaks past the width" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = Err(\"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\".to_string());\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x =\n" ++
                "        Err(\"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\".to_string());\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        let x = Err(\"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\".to_string());\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        let x = Err(\n" ++
                "            \"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\".to_string(),\n" ++
                "        );\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match s {\n" ++
                "        \"basic_scheduler\" => Err(\"The basic_scheduler runtime flavor has " ++
                "been renamed to current_thread.\".to_string()),\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match s {\n" ++
                "        \"basic_scheduler\" => Err(\n" ++
                "            \"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\".to_string(),\n" ++
                "        ),\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        match s {\n" ++
                "            \"basic_scheduler\" => Err(\"The basic_scheduler runtime flavor " ++
                "has been renamed to current_thread.\".to_string()),\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        match s {\n" ++
                "            \"basic_scheduler\" => Err(\n" ++
                "                \"The basic_scheduler runtime flavor has been renamed to " ++
                "current_thread.\"\n" ++
                "                    .to_string(),\n" ++
                "            ),\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a statement rustfmt gives up on is left unchanged" {
    const s96 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    for feature in enabled_features {\n" ++
                "        writeln!(s, \"" ++ s96 ++ "\",\n" ++
                "            feature=feature).unwrap();\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    for feature in enabled_features {\n" ++
                "        writeln!(s, \"" ++ s96 ++ "\",\n" ++
                "            feature=feature).unwrap();\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    cmd!(sh, \"" ++ s96 ++ "\")\n" ++
                "        .run().expect(\"failed\");\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    cmd!(sh, \"" ++ s96 ++ "\")\n" ++
                "        .run().expect(\"failed\");\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo( a , " ++ s96 ++ " , b );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo( a , " ++ s96 ++ " , b );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a tuple struct pattern uses the full line width instead of call width" {
    const a37 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const a35 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Some(" ++ a37 ++ "(tt::Punct(char, xxxxxxxxx))) => {}\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Some(" ++ a37 ++ "(tt::Punct(char, xxxxxxxxx))) => {}\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if let Some(" ++ a35 ++ "(tt::Punct { char: 1, .. })) = src.peek() {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if let Some(" ++ a35 ++ "(tt::Punct { char: 1, .. })) = src.peek() {}\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a line that fits only by breaking empty parentheses breaks inside them" {
    const head = "fn f() {\n" ++
        "    if b0 {\n" ++
        "        if b1 {\n" ++
        "            if b2 {\n" ++
        "                if b3 {\n" ++
        "                    if b4 {\n" ++
        "                        if b5 {\n" ++
        "                            if b6 {\n" ++
        "                                if b7 {\n" ++
        "                                    if b8 {\n" ++
        "                                        if b9 {\n" ++
        "                                            if b10 {\n";
    const tail = "                                            }\n" ++
        "                                        }\n" ++
        "                                    }\n" ++
        "                                }\n" ++
        "                            }\n" ++
        "                        }\n" ++
        "                    }\n" ++
        "                }\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";
    const cases = [_]Case{
        .{
            .source = head ++
                "                                                let l10 = *ptr\n" ++
                "                                                    .add(16 + 2 * " ++
                "::core::mem::size_of::<*const u8>())\n" ++
                "                                                    .cast::<*mut u8>();\n" ++
                tail,
            .wanted = head ++
                "                                                let l10 = *ptr\n" ++
                "                                                    .add(\n" ++
                "                                                        16 + 2 * " ++
                "::core::mem::size_of::<*const u8>(\n" ++
                "                                                        ),\n" ++
                "                                                    )\n" ++
                "                                                    .cast::<*mut u8>();\n" ++
                tail,
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "arguments sharing a line in a broken call or macro split one per line" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    some_function(\n" ++
                "        first_argument_value_that_is_rather_long,\n" ++
                "        second_argument_value, third_argument_value,\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    some_function(\n" ++
                "        first_argument_value_that_is_rather_long,\n" ++
                "        second_argument_value,\n" ++
                "        third_argument_value,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    assert!(\n" ++
                "        component_access.is_subset(&self_access),\n" ++
                "        \"short format string {} {} {}\",\n" ++
                "        DebugName::type_name::<(NewD, NewF)>(), " ++
                "DebugName::type_name::<(D, F)>(), " ++
                "DebugName::type_name::<(OtherD, OtherF)>()\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    assert!(\n" ++
                "        component_access.is_subset(&self_access),\n" ++
                "        \"short format string {} {} {}\",\n" ++
                "        DebugName::type_name::<(NewD, NewF)>(),\n" ++
                "        DebugName::type_name::<(D, F)>(),\n" ++
                "        DebugName::type_name::<(OtherD, OtherF)>()\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a call holding a call with a 59-column callee overflows the inner call" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    app.add_plugins(HierarchyPropagatePlugin::<ComputedUiRenderTargetInfo>" ++
                "::new(PostUpdate));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    app.add_plugins(HierarchyPropagatePlugin::<ComputedUiRenderTargetInfo>" ++
                "::new(\n" ++
                "        PostUpdate,\n" ++
                "    ));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    app.add_plugins(HierarchyPropagatePluginXXXXComputedUiRenderTargetInfo" ++
                "::new(PostUpdate));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    app.add_plugins(HierarchyPropagatePluginXXXXComputedUiRenderTargetInfo" ++
                "::new(\n" ++
                "        PostUpdate,\n" ++
                "    ));\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

test "a call holding a call breaks or joins the same parenthesis as rustfmt" {
    const cases = [_]Case{
        .{
            .source = "pub const FIXUP_ERASED_FILE_AST_ID_MARKER: ErasedFileAstId = " ++
                "ErasedFileAstId(pack_hash_index_and_kind(0, 0, ErasedFileAstIdKind::Fixup " ++
                "as u32));\n",
            .wanted = "pub const FIXUP_ERASED_FILE_AST_ID_MARKER: ErasedFileAstId = " ++
                "ErasedFileAstId(\n" ++
                "    pack_hash_index_and_kind(0, 0, ErasedFileAstIdKind::Fixup as u32),\n" ++
                ");\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    Ok(\n" ++
                "        core::ptr::NonNull::new(\n" ++
                "            core::ptr::slice_from_raw_parts(ptr, size) as *mut _,\n" ++
                "        ),\n" ++
                "    )\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    Ok(core::ptr::NonNull::new(\n" ++
                "        core::ptr::slice_from_raw_parts(ptr, size) as *mut _,\n" ++
                "    ))\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    Ok(\n" ++
                "        core::ptr::NonNull::new(\n" ++
                "            core::ptr::slice_from(ptr, size) as *mut _,\n" ++
                "        ).unwrap(),\n" ++
                "    )\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    Ok(core::ptr::NonNull::new(core::ptr::slice_from(ptr, size) as *mut _)" ++
                ".unwrap())\n" ++
                "}\n",
        },
    };

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}
