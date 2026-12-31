const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Case = @import("rust_test.zig").Case;
const Clock = @import("../stdx.zig").timing.Clock;
const Runner = @import("rust_test.zig").Runner;
const digest_of = @import("rust.zig").digest_of;

const Repeated = struct {
    head: []const u8,
    item: []const u8,
    tail: []const u8,

    fn push(kind: *const Repeated, count: u32, out: *Buffer) error{Overflow}!void {
        assert(count > 0);
        assert(kind.item.len > 0);

        out.clear();

        try out.push(kind.head);

        for (0..count) |_| try out.push(kind.item);

        try out.push(kind.tail);
    }
};

const RepeatedCase = struct {
    source: Repeated,
    wanted: Repeated,
};

const WidthCase = struct {
    columns: u32,
    text: []const u8,

    fn push(case: *const WidthCase, count: u32, out: *Buffer) error{Overflow}!void {
        assert(count > 0);
        assert(case.text.len > 0);

        out.clear();

        try out.push("fn f() {\n    call(\"");
        try out.push(case.text);
        try out.push("\", ");

        for (0..count) |_| try out.push("a");

        try out.push(");\n}\n");
    }
};

const argument_columns_max: u32 = 60;
const quoted_columns: u32 = 4;
const repeated_bytes_max: u32 = 1 << 17;
const attempt_count_max: u32 = 5;
const run_count: u32 = 3;

fn digest(runner: *Runner, source: []const u8) u64 {
    assert(source.len > 0);

    const held = &runner.held;

    held.classified(source);

    assert(held.raw.count() > 0);

    return digest_of(source, held.tokens.slice(), held.raw.const_slice());
}

fn expect_kept(sources: []const []const u8) !void {
    assert(sources.len > 0);

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (sources) |source| {
        try std.testing.expectEqualStrings(source, try runner.format(source));
    }
}

fn expect_layouts(cases: []const Case) !void {
    assert(cases.len > 0);

    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    for (cases) |case| {
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(case.wanted, try runner.format(case.wanted));
    }
}

fn expect_repeated(count: u32, case: *const RepeatedCase) !void {
    assert(count > 0);

    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    var source: Buffer = try .init(gpa, repeated_bytes_max);
    defer source.deinit(gpa);

    var wanted: Buffer = try .init(gpa, repeated_bytes_max);
    defer wanted.deinit(gpa);

    try case.source.push(count, &source);
    try case.wanted.push(count, &wanted);

    const text = try runner.format(source.const_slice());

    try std.testing.expectEqualStrings(wanted.const_slice(), text);
}

fn grows_linearly(kind: *const Repeated, runner: *Runner, source: *Buffer) !bool {
    assert(kind.item.len > 0);

    const count: u32 = 500;
    const growth: u32 = 4;
    var long_ns: u64 = std.math.maxInt(u64);
    var short_ns: u64 = std.math.maxInt(u64);

    for (0..attempt_count_max) |_| {
        try kind.push(count, source);

        short_ns = @min(short_ns, try shortest_ns(runner, source.const_slice()));

        try kind.push(count * growth, source);

        long_ns = @min(long_ns, try shortest_ns(runner, source.const_slice()));

        if (long_ns < short_ns * growth * 2) return true;
    }

    return false;
}

fn shortest_ns(runner: *Runner, source: []const u8) !u64 {
    assert(source.len > 0);

    var shortest: u64 = std.math.maxInt(u64);

    for (0..run_count) |_| {
        const clock: Clock = .fine(std.testing.io);

        _ = try runner.format(source);

        shortest = @min(shortest, clock.nanoseconds());
    }

    assert(shortest < std.math.maxInt(u64));

    return shortest;
}

test "a body brace after a broken generic list or pattern stands where rustfmt puts it" {
    const cases = [_]Case{
        .{
            .source = "fn ff<AAAAAAAAAAAAAAAAAAAAAAA: Clone + Debug, " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBB: Clone + Debug, CCCCCCCCCCCCCCCCCCCCCC: Clone + " ++
                "Debug>() { a }\n",
            .wanted = "fn ff<\n" ++
                "    AAAAAAAAAAAAAAAAAAAAAAA: Clone + Debug,\n" ++
                "    BBBBBBBBBBBBBBBBBBBBBBBBB: Clone + Debug,\n" ++
                "    CCCCCCCCCCCCCCCCCCCCCC: Clone + Debug,\n" ++
                ">() {\n" ++
                "    a\n" ++
                "}\n",
        },
        .{
            .source = "impl<AAAAAAAAAAAAAAAAAAAAAAA: Clone + Debug, " ++
                "BBBBBBBBBBBBBBBBBBBBBBBBB: Clone + Debug, CCCCCCCCCCCCCCCCCCCCCC: Clone + " ++
                "Debug> X for Y {}\n",
            .wanted = "impl<\n" ++
                "    AAAAAAAAAAAAAAAAAAAAAAA: Clone + Debug,\n" ++
                "    BBBBBBBBBBBBBBBBBBBBBBBBB: Clone + Debug,\n" ++
                "    CCCCCCCCCCCCCCCCCCCCCC: Clone + Debug,\n" ++
                "> X for Y\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    rt.spawn(async move {while rx.next().await.is_some()\n" ++
                "        {} });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    rt.spawn(async move { while rx.next().await.is_some() {} });\n" ++
                "}\n",
        },
        .{
            .source = "pub(crate) enum E\n" ++
                "{\n" ++
                "    A,\n" ++
                "    B(u8),\n" ++
                "}\n" ++
                "\n" ++
                "mod m\n" ++
                "{\n" ++
                "    unsafe extern \"C\"\n" ++
                "    {\n" ++
                "        fn g();\n" ++
                "    }\n" ++
                "}\n" ++
                "\n" ++
                "fn f()\n" ++
                "{\n" ++
                "    let x = unsafe\n" ++
                "    {\n" ++
                "        g()\n" ++
                "    };\n" ++
                "    loop\n" ++
                "    {\n" ++
                "        if a\n" ++
                "        {\n" ++
                "            break;\n" ++
                "        }\n" ++
                "        else\n" ++
                "        {\n" ++
                "            h();\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "pub(crate) enum E {\n" ++
                "    A,\n" ++
                "    B(u8),\n" ++
                "}\n" ++
                "\n" ++
                "mod m {\n" ++
                "    unsafe extern \"C\" {\n" ++
                "        fn g();\n" ++
                "    }\n" ++
                "}\n" ++
                "\n" ++
                "fn f() {\n" ++
                "    let x = unsafe { g() };\n" ++
                "    loop {\n" ++
                "        if a {\n" ++
                "            break;\n" ++
                "        } else {\n" ++
                "            h();\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    if self.dirty\n" ++
            "        && self.display.window.has_frame\n" ++
            "        && !self.occluded\n" ++
            "        && !matches!(\n" ++
            "            event,\n" ++
            "            WinitEvent::WindowEvent {\n" ++
            "                event: WindowEvent::RedrawRequested,\n" ++
            "                ..\n" ++
            "            }\n" ++
            "        )\n" ++
            "    {\n" ++
            "        self.display.window.request_redraw();\n" ++
            "    }\n" ++
            "}\n",
        "macro_rules! warning\n" ++
            "{\n" ++
            "    ($($arg:tt)*) => {\n" ++
            "        eprintln!($($arg)*);\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a vertical let pattern joins beside a value that breaks and a slice pattern stays wide" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let Wrapper(\n" ++
                "        mut first_binding_name,\n" ++
                "        mut second_binding_name,\n" ++
                "        mut third_binding_name\n" ++
                "    ) = Wrapper(Value::Default, Value::Default, Value::Default, " ++
                "Value::Default);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let Wrapper(mut first_binding_name, mut second_binding_name, mut " ++
                "third_binding_name) = Wrapper(\n" ++
                "        Value::Default,\n" ++
                "        Value::Default,\n" ++
                "        Value::Default,\n" ++
                "        Value::Default,\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let (\n" ++
                "        mut m_custom_ignore,\n" ++
                "        mut m_ignore,\n" ++
                "        mut m_gi,\n" ++
                "        mut m_gi_exclude\n" ++
                "    ) = compute_all_the_matches(first_argument, second_argument, " ++
                "third_argument, fourth);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let (mut m_custom_ignore, mut m_ignore, mut m_gi, mut m_gi_exclude) =\n" ++
                "        compute_all_the_matches(first_argument, second_argument, " ++
                "third_argument, fourth);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let (\n" ++
                "        mut m_custom_ignore,\n" ++
                "        mut m_ignore,\n" ++
                "        mut m_gi,\n" ++
                "        mut m_gi_exclude,\n" ++
                "        mut m_explicit,\n" ++
                "    ) = (Match::None, Match::None, Match::None, Match::None, Match::None);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let (mut m_custom_ignore, mut m_ignore, mut m_gi, mut m_gi_exclude, mut " ++
                "m_explicit) = (\n" ++
                "        Match::None,\n" ++
                "        Match::None,\n" ++
                "        Match::None,\n" ++
                "        Match::None,\n" ++
                "        Match::None,\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    let [\n" ++
            "        mut a1,\n" ++
            "        mut b2,\n" ++
            "        mut c3,\n" ++
            "        mut dxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx,\n" ++
            "    ] = value;\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a let closure whose parameters pass the width moves after its equals sign" {
    const cases = [_]Case{
        .{
            .source = "impl S {\n" ++
                "    fn f(&self) {\n" ++
                "        let mut reload_path = |path: PathBuf, source: " ++
                "&AssetSourceId<'static>, infos: &AssetInfos| {\n" ++
                "            let path = AssetPath::from(path).with_source(source);\n" ++
                "            paths_to_reload.insert(path);\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl S {\n" ++
                "    fn f(&self) {\n" ++
                "        let mut reload_path =\n" ++
                "            |path: PathBuf, source: &AssetSourceId<'static>, infos: " ++
                "&AssetInfos| {\n" ++
                "                let path = AssetPath::from(path).with_source(source);\n" ++
                "                paths_to_reload.insert(path);\n" ++
                "            };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "impl S {\n" ++
                "    fn f(&self) {\n" ++
                "        let mut reload_path = |path: PathBuf, sourcee: " ++
                "&AssetSourceIdStatics123, infos: &AssetInfos| {\n" ++
                "            let path = AssetPath::from(path).with_source(source);\n" ++
                "            paths_to_reload.insert(path);\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl S {\n" ++
                "    fn f(&self) {\n" ++
                "        let mut reload_path =\n" ++
                "            |path: PathBuf, sourcee: &AssetSourceIdStatics123, infos: " ++
                "&AssetInfos| {\n" ++
                "                let path = AssetPath::from(path).with_source(source);\n" ++
                "                paths_to_reload.insert(path);\n" ++
                "            };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "let search_with_extra = |input: &InputValue, patset: &mut PatternSet, extra: " ++
                "&mut ExtraState|\n" ++
                "{\n" ++
                "Ok(re.which_overlapping_matches(input, patset, extra))\n" ++
                "};\n" ++
                "run_search(&mut table);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let search_with_extra =\n" ++
                "        |input: &InputValue, patset: &mut PatternSet, extra: &mut " ++
                "ExtraState| {\n" ++
                "            Ok(re.which_overlapping_matches(input, patset, extra))\n" ++
                "        };\n" ++
                "    run_search(&mut table);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let search = |input: &InputValue|\n" ++
                "    {\n" ++
                "        Ok(input)\n" ++
                "    };\n" ++
                "    run_search(&mut table);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let search = |input: &InputValue| Ok(input);\n" ++
                "    run_search(&mut table);\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "let search = |input: &InputValue, patset: &mut PatternSet|\n" ++
                "{\n" ++
                "Ok(re.which_overlapping_matches(input, patset))\n" ++
                "};\n" ++
                "run_search(&mut table);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let search = |input: &InputValue, patset: &mut PatternSet| {\n" ++
                "        Ok(re.which_overlapping_matches(input, patset))\n" ++
                "    };\n" ++
                "    run_search(&mut table);\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "closure bars stand tight after an attribute and around a broken list" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let a = |a|foo(a);\n" ++
                "    let b = vec![|a:u8|a];\n" ++
                "    register(|first_parameter: FirstParameterType, second_parameter: " ++
                "SecondParameterType, third: T| {\n" ++
                "        run(first_parameter);\n" ++
                "    });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = |a| foo(a);\n" ++
                "    let b = vec![|a: u8| a];\n" ++
                "    register(\n" ++
                "        |first_parameter: FirstParameterType, second_parameter: " ++
                "SecondParameterType, third: T| {\n" ++
                "            run(first_parameter);\n" ++
                "        },\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    let write = #[inline]\n" ++
            "    |x: u8| x;\n" ++
            "}\n",
        "fn f() {\n" ++
            "    let write = #[inline] /* c */ |x: u8| x;\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a parenthesized string past the width breaks the list that holds it" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    foo((\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"));\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    foo(\n" ++
                "        (\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"),\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let r = " ++
                "vec![(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\")];\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let r = vec![\n" ++
                "        (\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"),\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let r = " ++
                "[(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\")];\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let r = [\n" ++
                "        (\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"),\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let r = " ++
                "(\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",);\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let r = (\n" ++
                "        \"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a nested generic list in a turbofish breaks as rustfmt breaks it" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    foo::<Vec<\n" ++
                "        AAAAAAAAAAAAAAAAAAAAAAAAAA,\n" ++
                "        BBBBBBBBBBBBBBBBBBBBBBBBBB,\n" ++
                "        CCCCCCCCCCCCCCCCCCCCCCCCCC,\n" ++
                "    >>();\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    foo::<Vec<AAAAAAAAAAAAAAAAAAAAAAAAAA, BBBBBBBBBBBBBBBBBBBBBBBBBB, " ++
                "CCCCCCCCCCCCCCCCCCCCCCCCCC>>(\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn main() {\n" ++
            "    let r = it.collect::<Vec<\n" ++
            "        AAAAAAAAAAAAAAAAAAAAAAAAAA,\n" ++
            "        BBBBBBBBBBBBBBBBBBBBBBBBBB,\n" ++
            "        CCCCCCCCCCCCCCCCCCCCCCCCCC,\n" ++
            "    >>();\n" ++
            "}\n",
        "fn main() {\n" ++
            "    let r = it.collect::<Vec<\n" ++
            "        AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA,\n" ++
            "        BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBB,\n" ++
            "        CCCCCCCCCCCCCCCCCCCCCCCCCCCCCCC,\n" ++
            "    >>();\n" ++
            "}\n",
        "unsafe fn f(dtor: unsafe extern \"C\" fn(*mut u8)) {\n" ++
            "    unsafe {\n" ++
            "        if a {\n" ++
            "            register(\n" ++
            "                transmute::<unsafe extern \"C\" fn(*mut u8), unsafe extern \"C\" " ++
            "fn(*mut libc::c_void)>(\n" ++
            "                    dtor,\n" ++
            "                ),\n" ++
            "                t.cast(),\n" ++
            "            );\n" ++
            "        }\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a macro definition with a rule that does not parse stays as written" {
    const kept = [_][]const u8{
        "macro_rules! q {\n" ++
            "    ($a:expr) => {\n" ++
            "        foo($a, b,);\n" ++
            "    };\n" ++
            "    ($b:tt) => {\n" ++
            "        $b + + ,\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! s {\n" ++
            "    () => {\n" ++
            "        let v = [1, 2,];\n" ++
            "    };\n" ++
            "    ($x:ident) => {\n" ++
            "        impl $x for {}\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! r {\n" ++
            "    ($b:tt) => {\n" ++
            "        $b => ;\n" ++
            "    };\n" ++
            "    ($a:expr) => {\n" ++
            "        let t = (1, 2,);\n" ++
            "        let s = S { a: $a, };\n" ++
            "    };\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "macro rules stand one per line with braces around each transcriber" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! w { ($e:expr) => [ $e ] }\n",
            .wanted = "macro_rules! w {\n" ++
                "    ($e:expr) => {\n" ++
                "        $e\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! y { () => { 1 }; (a) => ( 2 ) }\n",
            .wanted = "macro_rules! y {\n" ++
                "    () => {\n" ++
                "        1\n" ++
                "    };\n" ++
                "    (a) => {\n" ++
                "        2\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m { () => {} }\n" ++
                "macro_rules! p{() => {}}\n" ++
                "macro_rules! n { ($x:expr) => { $x + 1 }; ($x:expr, $y:expr) => { $x + $y } }\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {};\n" ++
                "}\n" ++
                "macro_rules! p {\n" ++
                "    () => {};\n" ++
                "}\n" ++
                "macro_rules! n {\n" ++
                "    ($x:expr) => {\n" ++
                "        $x + 1\n" ++
                "    };\n" ++
                "    ($x:expr, $y:expr) => {\n" ++
                "        $x + $y\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! impl_short{\n" ++
            "    ($($ty:ident)*) => {\n" ++
            "        $(\n" ++
            "            impl Search for $ty {\n" ++
            "                fn f(self) -> i32 {\n" ++
            "                    let PackedTuple { x,y } = intr(self);\n" ++
            "                    x\n" ++
            "                }\n" ++
            "            }\n" ++
            "        )*\n" ++
            "    }\n" ++
            "}\n",
        "macro_rules! simple{\n" ++
            "    ($($a:expr),*) => {\n" ++
            "        $(f($a);)*\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a macro transcriber is formatted as code" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        mod d;\n" ++
                "        mod c;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        mod c;\n" ++
                "        mod d;\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        use b::c;\n" ++
                "        use a::b;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        use a::b;\n" ++
                "        use b::c;\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern crate b;\n" ++
                "        extern crate a;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern crate a;\n" ++
                "        extern crate b;\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern { fn g(); }\n" ++
                "        type F = extern fn();\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern \"C\" {\n" ++
                "            fn g();\n" ++
                "        }\n" ++
                "        type F = extern \"C\" fn();\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        let y = ((a));\n" ++
                "        f::<>();;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        let y = (a);\n" ++
                "        f();\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        let a = 1+2*3;\n" ++
                "        let b = & a;\n" ++
                "        let c = x .. y;\n" ++
                "        let d = b|c;\n" ++
                "        fn f(a:u8) {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        let a = 1 + 2 * 3;\n" ++
                "        let b = &a;\n" ++
                "        let c = x..y;\n" ++
                "        let d = b | c;\n" ++
                "        fn f(a: u8) {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        match x { A => { foo() } _ => { bar() } }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        match x {\n" ++
                "            A => foo(),\n" ++
                "            _ => bar(),\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        match x { A => { return } _ => { break } }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        match x {\n" ++
                "            A => return,\n" ++
                "            _ => break,\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "impl<T> [T] {\n" ++
                "    pub fn sort_by_cached_key<K, F>(&mut self, f: F)\n" ++
                "    where\n" ++
                "        F: FnMut(&T) -> K,\n" ++
                "        K: Ord,\n" ++
                "    {\n" ++
                "        // Helper macro for indexing our vector by the smallest possible " ++
                "type, to reduce allocation.\n" ++
                "        macro_rules! sort_by_key {\n" ++
                "            ($t:ty, $slice:ident, $f:ident) => {{\n" ++
                "                let mut indices: Vec<_> =\n" ++
                "                    $slice.iter().map($f).enumerate().map(|(i, k)| (k, i as " ++
                "$t)).collect();\n" ++
                "                // The elements of `indices` are unique, as they are " ++
                "indexed, so any sort will be\n" ++
                "                // stable with respect to the original slice. We use " ++
                "`sort_unstable` here because\n" ++
                "                // it requires no memory allocation.\n" ++
                "                indices.sort_unstable();\n" ++
                "                for i in 0..$slice.len() {\n" ++
                "                    let mut index = indices[i].1;\n" ++
                "                    while (index as usize) < i {\n" ++
                "                        index = indices[index as usize].1;\n" ++
                "                    }\n" ++
                "                    indices[i].1 = index;\n" ++
                "                    $slice.swap(i, index as usize);\n" ++
                "                }\n" ++
                "            }};\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl<T> [T] {\n" ++
                "    pub fn sort_by_cached_key<K, F>(&mut self, f: F)\n" ++
                "    where\n" ++
                "        F: FnMut(&T) -> K,\n" ++
                "        K: Ord,\n" ++
                "    {\n" ++
                "        // Helper macro for indexing our vector by the smallest possible " ++
                "type, to reduce allocation.\n" ++
                "        macro_rules! sort_by_key {\n" ++
                "            ($t:ty, $slice:ident, $f:ident) => {{\n" ++
                "                let mut indices: Vec<_> = $slice\n" ++
                "                    .iter()\n" ++
                "                    .map($f)\n" ++
                "                    .enumerate()\n" ++
                "                    .map(|(i, k)| (k, i as $t))\n" ++
                "                    .collect();\n" ++
                "                // The elements of `indices` are unique, as they are " ++
                "indexed, so any sort will be\n" ++
                "                // stable with respect to the original slice. We use " ++
                "`sort_unstable` here because\n" ++
                "                // it requires no memory allocation.\n" ++
                "                indices.sort_unstable();\n" ++
                "                for i in 0..$slice.len() {\n" ++
                "                    let mut index = indices[i].1;\n" ++
                "                    while (index as usize) < i {\n" ++
                "                        index = indices[index as usize].1;\n" ++
                "                    }\n" ++
                "                    indices[i].1 = index;\n" ++
                "                    $slice.swap(i, index as usize);\n" ++
                "                }\n" ++
                "            }};\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! diagnostic_child_methods {\n" ++
            "    ($spanned:ident, $regular:ident, $level:expr) => {\n" ++
            "        #[doc = concat!(\"Adds a new child diagnostics message to `self` with " ++
            "the [`\",\n" ++
            "                        stringify!($level), \"`] level, and the given `spans` " ++
            "and `message`.\")]\n" ++
            "        pub fn a() {\n" ++
            "            self.children;\n" ++
            "            self\n" ++
            "        }\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a where clause stands where rustfmt puts it after every header" {
    const cases = [_]Case{
        .{
            .source = "fn extract_instances<EI>(mut commands: Commands, mut previous_len: " ++
                "Local<usize>, query: Extract<Query<(Entity, EI::QueryData), " ++
                "EI::QueryFilter>>) where EI: ExtractInstance {}\n",
            .wanted = "fn extract_instances<EI>(\n" ++
                "    mut commands: Commands,\n" ++
                "    mut previous_len: Local<usize>,\n" ++
                "    query: Extract<Query<(Entity, EI::QueryData), EI::QueryFilter>>,\n" ++
                ") where\n" ++
                "    EI: ExtractInstance,\n" ++
                "{\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "impl Display {\n" ++
            "    pub fn handle_update<T>(\n" ++
            "        &mut self,\n" ++
            "        terminal: &mut Term<T>,\n" ++
            "        pty_resize_handle: &mut dyn OnResize,\n" ++
            "        message_buffer: &MessageBuffer,\n" ++
            "        config: &UiConfig,\n" ++
            "    ) where\n" ++
            "        T: EventListener,\n" ++
            "    {\n" ++
            "        let pending_update = 1;\n" ++
            "    }\n" ++
            "}\n",
        "unsafe impl<I, const N: usize> TrustedFused for ArrayChunks<I, N> where I: " ++
            "TrustedFused + Iterator {}\n",
        "unsafe impl<const N: usize, I, T> TrustedLen\n" ++
            "    for FlattenCompat<I, <[T; N] as IntoIterator>::IntoIter>\n" ++
            "where\n" ++
            "    I: TrustedLen<Item = [T; N]>,\n" ++
            "{\n" ++
            "}\n",
        "trait Tr {\n" ++
            "    const C: i32 where i32: Copy;\n" ++
            "}\n",
        "impl S {\n" ++
            "    fn fold_over_storage_range<T, FN>(\n" ++
            "        &self,\n" ++
            "        accum: T,\n" ++
            "        func: &mut FN,\n" ++
            "        last_run: Tick,\n" ++
            "        this_run: Tick,\n" ++
            "    ) where\n" ++
            "        FN: Fn(T, u8) -> T + Send + Sync + Clone,\n" ++
            "    {\n" ++
            "        let x = 1;\n" ++
            "    }\n" ++
            "}\n",
        "impl<'w, 's, D: IterQueryData, F: QueryFilter, I: Iterator> FusedIterator\n" ++
            "    for QuerySortedIter<'w, 's, D, F, I>\n" ++
            "where\n" ++
            "    I: FusedIterator<Item = Entity>,\n" ++
            "{\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "an operator glued to its neighbours is spaced by its syntax" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    let v: Vec<u8>= x;\n" ++
                "    let w: Option<Vec<u8>>=None;\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let v: Vec<u8> = x;\n" ++
                "    let w: Option<Vec<u8>> = None;\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let y = a.b:: < T >();\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let y = a.b::<T>();\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let y = a.b :: < T > ();\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let y = a.b::<T>();\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let a = &mut[1, 2];\n" ++
                "    let b = &mut(x, y);\n" ++
                "    let c = &mut*d;\n" ++
                "    let e = &mut!f;\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let a = &mut [1, 2];\n" ++
                "    let b = &mut (x, y);\n" ++
                "    let c = &mut *d;\n" ++
                "    let e = &mut !f;\n" ++
                "}\n",
        },
        .{
            .source = "fn f(a: *const[u8; 4], b: *mut(u8, u8), c: &mut[u8]) {}\n",
            .wanted = "fn f(a: *const [u8; 4], b: *mut (u8, u8), c: &mut [u8]) {}\n",
        },
        .{
            .source = "fn f(a:u8) {\n" ++
                "    let a = 1+2*3;\n" ++
                "    let x:u8 = 1;\n" ++
                "    foo !(x);\n" ++
                "    let o: Vec < u8 > = v;\n" ++
                "    let p = a&&b;\n" ++
                "    thread_local!{ static X: u8 = 1; }\n" ++
                "}\n",
            .wanted = "fn f(a: u8) {\n" ++
                "    let a = 1 + 2 * 3;\n" ++
                "    let x: u8 = 1;\n" ++
                "    foo!(x);\n" ++
                "    let o: Vec<u8> = v;\n" ++
                "    let p = a && b;\n" ++
                "    thread_local! { static X: u8 = 1; }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "the leading bar of an or-pattern is dropped" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        | A|B => (),\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        A | B => (),\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        | A | B => (),\n" ++
                "        | C => (),\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        A | B => (),\n" ++
                "        C => (),\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    if let | A | B = x {}\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    if let A | B = x {}\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a struct pattern with a rest breaks the same from a tight source" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match x { Projection::Perspective(perspective) => {\n" ++
                "    if let " ++
                "Projection::Perspective(PerspectiveProjection{fov:target_fov,..})=event.targe" ++
                "t_projection{\n" ++
                "    return;\n" ++
                "    }\n" ++
                "    } }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Projection::Perspective(perspective) => {\n" ++
                "            if let Projection::Perspective(PerspectiveProjection {\n" ++
                "                fov: target_fov, ..\n" ++
                "            }) = event.target_projection\n" ++
                "            {\n" ++
                "                return;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Projection::Perspective(perspective) => {\n" ++
                "            if let Projection::Perspective(PerspectiveProjection { " ++
                "fov:target_fov, .. }) = event.target_projection {\n" ++
                "                return;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Projection::Perspective(perspective) => {\n" ++
                "            if let Projection::Perspective(PerspectiveProjection {\n" ++
                "                fov: target_fov, ..\n" ++
                "            }) = event.target_projection\n" ++
                "            {\n" ++
                "                return;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        Projection::Perspective(perspective) => {\n" ++
                "            if let Projection::Perspective(PerspectiveProjection { fov: " ++
                "target_fov,.. }) = event.target_projection {\n" ++
                "                return;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        Projection::Perspective(perspective) => {\n" ++
                "            if let Projection::Perspective(PerspectiveProjection {\n" ++
                "                fov: target_fov, ..\n" ++
                "            }) = event.target_projection\n" ++
                "            {\n" ++
                "                return;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "an unindented source formats like an indented one" {
    const cases = [_]Case{
        .{
            .source = "impl Tool {\n" ++
                "fn new() -> Self {\n" ++
                "fn detect_family_inner(out_dir: &Path) -> Result<ToolFamily, Error> {\n" ++
                "std::fs::create_dir_all(&out_dir).map_err(|err| Error {\n" ++
                "kind: ErrorKind::IOError,\n" ++
                "message: format!(\"failed to create OUT_DIR '{}': {}\", out_dir.display(), " ++
                "err)\n" ++
                ".into(),\n" ++
                "})?;\n" ++
                "Ok(ToolFamily::Gnu)\n" ++
                "}\n" ++
                "}\n" ++
                "}\n",
            .wanted = "impl Tool {\n" ++
                "    fn new() -> Self {\n" ++
                "        fn detect_family_inner(out_dir: &Path) -> Result<ToolFamily, Error> {\n" ++
                "            std::fs::create_dir_all(&out_dir).map_err(|err| Error {\n" ++
                "                kind: ErrorKind::IOError,\n" ++
                "                message: format!(\"failed to create OUT_DIR '{}': {}\", " ++
                "out_dir.display(), err)\n" ++
                "                    .into(),\n" ++
                "            })?;\n" ++
                "            Ok(ToolFamily::Gnu)\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn c() {\n" ++
                "    x(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n" ++
                "    let compute = |point| { sprite.compute_pixel_space_point(point, anchor, " ++
                "&image_assets, &texture_atlas_assets) };\n" ++
                "}\n",
            .wanted = "fn c() {\n" ++
                "    x(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa);\n" ++
                "    let compute = |point| {\n" ++
                "        sprite.compute_pixel_space_point(point, anchor, &image_assets, " ++
                "&texture_atlas_assets)\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn registry_loc() -> SourceId {\n" ++
                "let example_dot = EXAMPLE_DOT_COM.get_or_init(|| {\n" ++
                "SourceId::for_registry(&\"https://example.com\".into_url().unwrap()).unwrap()\n" ++
                "});\n" ++
                "*example_dot\n" ++
                "}\n",
            .wanted = "fn registry_loc() -> SourceId {\n" ++
                "    let example_dot = EXAMPLE_DOT_COM.get_or_init(|| {\n" ++
                "        SourceId::for_registry(&\"https://example.com\".into_url().unwrap())." ++
                "unwrap()\n" ++
                "    });\n" ++
                "    *example_dot\n" ++
                "}\n",
        },
        .{
            .source = "fn f() -> bool {\n" ++
                "    let done = |m: u8| {\n" ++
                "        match_point.line>start.line\n" ++
                "            ||match_point.line<origin.line\n" ++
                "            ||(match_point.line==origin.line&&match_point.column<=origin.colu" ++
                "mn)\n" ++
                "    };\n" ++
                "    done(1)\n" ++
                "}\n",
            .wanted = "fn f() -> bool {\n" ++
                "    let done = |m: u8| {\n" ++
                "        match_point.line > start.line\n" ++
                "            || match_point.line < origin.line\n" ++
                "            || (match_point.line == origin.line && match_point.column <= " ++
                "origin.column)\n" ++
                "    };\n" ++
                "    done(1)\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a width is measured on the printed spacing" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    if a {\n" ++
                "        let one_based=if " ++
                "self.modifiers.is_empty()&&!self.kitty_event_type&&!has_associated_text{\n" ++
                "            \"\"\n" ++
                "        }else{\n" ++
                "            \"1\"\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if a {\n" ++
                "        let one_based =\n" ++
                "            if self.modifiers.is_empty() && !self.kitty_event_type && " ++
                "!has_associated_text {\n" ++
                "                \"\"\n" ++
                "            } else {\n" ++
                "                \"1\"\n" ++
                "            };\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f(c: char) -> (u8, u8) {\n" ++
                "    match a {\n" ++
                "        _ => match b {\n" ++
                "            _ => match c {\n" ++
                "                '\\u{2561}'..='\\u{2563}'|'\\u{256a}'|'\\u{256c}'=>(v_left_bo" ++
                "unds.1,v_left_bounds.1),\n" ++
                "                _=>(0,0),\n" ++
                "            },\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f(c: char) -> (u8, u8) {\n" ++
                "    match a {\n" ++
                "        _ => match b {\n" ++
                "            _ => match c {\n" ++
                "                '\\u{2561}'..='\\u{2563}' | '\\u{256a}' | '\\u{256c}' => {\n" ++
                "                    (v_left_bounds.1, v_left_bounds.1)\n" ++
                "                }\n" ++
                "                _ => (0, 0),\n" ++
                "            },\n" ++
                "        },\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if a {\n" ++
                "        if b {\n" ++
                "            if c {\n" ++
                "                let elapsed_f=elapsed.as_secs() as " ++
                "f64+f64::from(elapsed.subsec_nanos())/1e9f64;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if a {\n" ++
                "        if b {\n" ++
                "            if c {\n" ++
                "                let elapsed_f =\n" ++
                "                    elapsed.as_secs() as f64 + " ++
                "f64::from(elapsed.subsec_nanos()) / 1e9f64;\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() -> S { Self{container,index:0} }\n",
            .wanted = "fn f() -> S {\n" ++
                "    Self {\n" ++
                "        container,\n" ++
                "        index: 0,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a chain of sixty columns stays whole beside macros" {
    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    assert_eq!(\n" ++
            "        all_jobs.iter().map(|job| job.count_ones(xx)).sum::<usize>(),\n" ++
            "        expected_value_here_long,\n" ++
            "    );\n" ++
            "}\n",
        "fn f() {\n" ++
            "    world.spawn_scene(bsn! { ~{Size { width: 10 }} }).unwrap();\n" ++
            "}\n",
        "fn f() {\n" ++
            "    vec![placed.iter().all(|placed| placed.index() != entity.index())];\n" ++
            "}\n",
        "fn f() {\n" ++
            "    assert!(v.iter().map(|a| a.x()).all(|b| b.y() != e.zzzzzzzzzzzzz()));\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "an extern without an abi is given its string in every position" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern fn f() {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern \"C\" fn f() {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    m! { extern fn f() {} }\n" ++
                "    n!(extern fn() -> u8);\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    m! { extern fn f() {} }\n" ++
                "    n!(extern \"C\" fn() -> u8);\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "an empty statement or generic list is dropped in every position" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = 1;\n" ++
                "    ;\n" ++
                "    g();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = 1;\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g();\n" ++
                "    {\n" ++
                "        ;;\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g();\n" ++
                "    {}\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g();\n" ++
                "    { ; }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g();\n" ++
                "    {}\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    x.parse::<>().unwrap();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    x.parse().unwrap();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let x = Vec::<>::new();\n" ++
                "    let y = x.collect::<>();\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = Vec::new();\n" ++
                "    let y = x.collect();\n" ++
                "}\n",
        },
        .{ .source = "type A = B<C<> = D, E<>: F>;\n", .wanted = "type A = B<C = D, E: F>;\n" },
    };

    return expect_layouts(&cases);
}

test "a statement that cannot be laid out stays as written" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    warn!(\"Frame time graph is not supported with WebGL. " ++
                "Consider if WebGPU is viable for your usecase.\");\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    warn!(\n" ++
                "                        \"Frame time graph is not supported with WebGL. " ++
                "Consider if WebGPU is viable for your usecase.\"\n" ++
                "                    );\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f(change: C) -> T {\n" ++
                "    match change {\n" ++
                "        lsp_types::TextDocumentContentChangeEvent::TextDocumentContentChangeP" ++
                "artial(partial) => partial.text,\n" ++
                "        lsp_types::TextDocumentContentChangeEvent::TextDocumentContentChangeW" ++
                "holeDocument(whole) => whole.text,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f(change: C) -> T {\n" ++
                "    match change {\n" ++
                "        lsp_types::TextDocumentContentChangeEvent::TextDocumentContentChangeP" ++
                "artial(partial) => {\n" ++
                "            partial.text\n" ++
                "        }\n" ++
                "        lsp_types::TextDocumentContentChangeEvent::TextDocumentContentChangeW" ++
                "holeDocument(\n" ++
                "            whole,\n" ++
                "        ) => whole.text,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn generate() {\n" ++
            "    let from_components_impl = attributes.impl_from_components.then(|| quote! {\n" ++
            "        unsafe impl #impl_generics #ecs_path::bundle::BundleFromComponents for " ++
            "#struct_name #ty_generics #where_clause {\n" ++
            "        }\n" ++
            "    });\n" ++
            "}\n",
        "fn generate() {\n" ++
            "    let from_components_impl = attributes.impl_from_components.then(|| quote! {\n" ++
            "        unsafe impl #impl_generics #ecs_path::bundle::BundleFromComponents for " ++
            "#struct_name #ty_generics #where_clause_long_name\n" ++
            "    });\n" ++
            "}\n",
        "impl BinExpr {\n" ++
            "    pub fn op_details(&self) -> Option<(SyntaxToken, BinaryOp)> {\n" ++
            "        self.syntax().children_with_tokens().filter_map(|it| " ++
            "it.into_token()).find_map(|c| {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            let bin_op = match c.kind() {\n" ++
            "                T![==] => BinaryOp::CmpOp(CmpOp::Eq { negated: false }),\n" ++
            "                T![<=] => BinaryOp::CmpOp(CmpOp::Ord { ordering: Ordering::Less, " ++
            "   strict: false }),\n" ++
            "                _ => return None,\n" ++
            "            };\n" ++
            "            Some((c, bin_op))\n" ++
            "        })\n" ++
            "    }\n" ++
            "}\n",
        "fn f() {\n" ++
            "    p.cargo(\"check\").with_stderr_data(str![[r#\"\n" ++
            "[WARNING] Cargo.toml: `dev_dependencies` is deprecated in favor of " ++
            "`dev-dependencies` and will not work in the 2024 edition\n" ++
            "[CHECKING] foo v0.1.0 ([ROOT]/foo)\n" ++
            "\"#]]).run();\n" ++
            "}\n",
        "fn f() {\n" ++
            "    for feature in enabled_features {\n" ++
            "        writeln!(s, " ++
            "\"aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
            "aaaaaaaaaaaaaaaaaaaaaaa {feature}\",\n" ++
            "            feature=feature).unwrap();\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a skipped field, variant or arm ends at its own comma" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  1 ,\n" ++
                "        B  =>  2 ,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  1,\n" ++
                "        B => 2,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "struct T {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    x :  u8 ,\n" ++
                "    y :  u8 ,\n" ++
                "}\n",
            .wanted = "struct T {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    x :  u8,\n" ++
                "    y: u8,\n" ++
                "}\n",
        },
        .{
            .source = "enum E {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    A ( u8 ) ,\n" ++
                "    B ( u8 ) ,\n" ++
                "}\n",
            .wanted = "enum E {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    A ( u8 ),\n" ++
                "    B(u8),\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  { 1 }\n" ++
                "        B  =>  2 ,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  { 1 },\n" ++
                "        B => 2,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let t = T {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        x :  |a, b| a  +  b,\n" ++
                "        y :  2,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let t = T {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        x :  |a, b| a  +  b,\n" ++
                "        y: 2,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  |a, b|  a,\n" ++
                "        B  =>  2,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[rustfmt::skip]\n" ++
                "        A  =>  |a, b|  a,\n" ++
                "        B => 2,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a skip attribute holds under any predicate and for the calls of a named macro" {
    const cases = [_]Case{
        .{
            .source = "#[cfg_attr(feature = \"x\", rustfmt::skip)]\n" ++
                "fn  j ( ) { }\n" ++
                "fn  k ( ) { }\n",
            .wanted = "#[cfg_attr(feature = \"x\", rustfmt::skip)]\n" ++
                "fn  j ( ) { }\n" ++
                "fn k() {}\n",
        },
        .{
            .source = "#[cfg_attr(not(feature = \"nightly\"), rustfmt::skip)]\n" ++
                "fn  j ( ) { }\n" ++
                "fn  k ( ) { }\n",
            .wanted = "#[cfg_attr(not(feature = \"nightly\"), rustfmt::skip)]\n" ++
                "fn  j ( ) { }\n" ++
                "fn k() {}\n",
        },
        .{
            .source = "#[rustfmt::skip::macros(foo)]\n" ++
                "fn  j ( ) { foo!( a ) ; }\n",
            .wanted = "#[rustfmt::skip::macros(foo)]\n" ++
                "fn j() {\n" ++
                "    foo!( a );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "#[cfg_attr(any(), rustfmt_skip)]\n" ++
            "struct  P { a :  u8 }\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a comment inside a list decides its layout as in rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    foo(a, b // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    foo(\n" ++
                "        a, b, // c\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    foo(a, b, // c\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    foo(\n" ++
                "        a, b, // c\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn main() {\n" ++
            "    foo(\n" ++
            "        a, b, // c\n" ++
            "    );\n" ++
            "}\n",
        "fn main() {\n" ++
            "    let indices = [\n" ++
            "        0, 1, 2, 2, 3, 0, // front\n" ++
            "        4, 5, 6, 6, 7, 4, // back\n" ++
            "    ];\n" ++
            "}\n",
        "fn main() {\n" ++
            "    let v = vec![\n" ++
            "        tln, trn, brn, bln, // Near\n" ++
            "        tln, tlf, // Top Left Near to Far\n" ++
            "    ];\n" ++
            "}\n",
        "fn f() {\n" ++
            "    match x {\n" ++
            "        Some(values) => Ok(values\n" ++
            "            .into_vals_flatten()\n" ++
            "            // enforced by `try_get_arg_t`\n" ++
            "            .map(unwrap_downcast_into)\n" ++
            "            .next()),\n" ++
            "        None => Ok(None),\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a signature broken anywhere is laid out from its parts" {
    const cases = [_]Case{
        .{
            .source = "fn f(a: Vec<\n" ++
                "u8>,\n" ++
                "    b: u8) -> X<A,\n" ++
                "    B> {\n" ++
                "    body()\n" ++
                "}\n",
            .wanted = "fn f(a: Vec<u8>, b: u8) -> X<A, B> {\n" ++
                "    body()\n" ++
                "}\n",
        },
        .{
            .source = "fn f(\n" ++
                "a: &[\n" ++
                "u8],\n" ++
                "b: u8) -> Result<(),\n" ++
                "String> {\n" ++
                "    body()\n" ++
                "}\n",
            .wanted = "fn f(a: &[u8], b: u8) -> Result<(), String> {\n" ++
                "    body()\n" ++
                "}\n",
        },
        .{
            .source = "fn f(\n" ++
                "a: u8,\n" ++
                "b: &[\n" ++
                "u8]) -> Result<(\n" ++
                "),\n" ++
                "String> {\n" ++
                "    body()\n" ++
                "}\n",
            .wanted = "fn f(a: u8, b: &[u8]) -> Result<(), String> {\n" ++
                "    body()\n" ++
                "}\n",
        },
        .{
            .source = "fn doit(credential: impl Credential) -> Result<(), Box<dyn " ++
                "std::error::Error + Send + Sync + 'static>> {\n" ++
                "    let hello = 1;\n" ++
                "}\n",
            .wanted = "fn doit(\n" ++
                "    credential: impl Credential,\n" ++
                ") -> Result<(), Box<dyn std::error::Error + Send + Sync + 'static>> {\n" ++
                "    let hello = 1;\n" ++
                "}\n",
        },
        .{
            .source = "fn unwrap_infallible<T>(result: Result<T, Infallible>) -> T { match " ++
                "result { Ok(value) => value, Err(err) => match err {}, } }\n",
            .wanted = "fn unwrap_infallible<T>(result: Result<T, Infallible>) -> T {\n" ++
                "    match result {\n" ++
                "        Ok(value) => value,\n" ++
                "        Err(err) => match err {},\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn doit(\n" ++
            "    credential: impl Credential,\n" ++
            ") -> Result<(), Box<dyn std::error::Error + Send + Sync + 'static>> {\n" ++
            "    let hello = 1;\n" ++
            "    loop {\n" ++
            "        println!();\n" ++
            "    }\n" ++
            "}\n",
        "unsafe extern \"C\" {\n" ++
            "    pub fn EVP_CIPHER_meth_get_init(\n" ++
            "        cipher: *const EVP_CIPHER,\n" ++
            "    ) -> Option<unsafe extern \"C\" fn(c_int, *const c_char)>;\n" ++
            "}\n" ++
            "\n" ++
            "trait T {\n" ++
            "    fn from_request(\n" ++
            "        req: Request,\n" ++
            "        state: &S,\n" ++
            "    ) -> impl Future<Output = Result<Self, Self::Rejection>> + Send;\n" ++
            "}\n",
        "impl Command {\n" ++
            "    pub fn get_arg_conflicts_with(&self, arg: &Arg) -> Vec<&Arg> // FIXME: This " ++
            "could probably have been an iterator\n" ++
            "    {\n" ++
            "        if arg.is_global_set() {\n" ++
            "            self.get_global_arg_conflicts_with(arg)\n" ++
            "        } else {\n" ++
            "            Vec::new()\n" ++
            "        }\n" ++
            "    }\n" ++
            "}\n",
        "trait T {\n" ++
            "    fn rename_meta<'a>(\n" ++
            "        &'a self,\n" ++
            "        old_path: &'a Path,\n" ++
            "        new_path: &'a Path,\n" ++
            "    ) -> BoxedFuture<'a, Result<(), AssetWriterErr>>;\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "an impl header past the width breaks before its trait and its type" {
    const cases = [_]Case{
        .{
            .source = "impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>> " ++
                "Iterator for TarjanScc<'graph, N, S, A> {\n" ++
                "    fn f() {}\n" ++
                "}\n",
            .wanted = "impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>> " ++
                "Iterator\n" ++
                "    for TarjanScc<'graph, N, S, A>\n" ++
                "{\n" ++
                "    fn f() {}\n" ++
                "}\n",
        },
        .{
            .source = "mod m {\n" ++
                "    impl<'graph, N: GraphNodeId, S: BuildHasher, A: Iterator<Item = N>, " ++
                "Neighbors: Iterator<Item = N>> TarjanScc<'graph, N, S, A, Neighbors> {\n" ++
                "        fn f() {}\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "mod m {\n" ++
                "    impl<\n" ++
                "        'graph,\n" ++
                "        N: GraphNodeId,\n" ++
                "        S: BuildHasher,\n" ++
                "        A: Iterator<Item = N>,\n" ++
                "        Neighbors: Iterator<Item = N>,\n" ++
                "    > TarjanScc<'graph, N, S, A, Neighbors>\n" ++
                "    {\n" ++
                "        fn f() {}\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a bound list past the width breaks before each plus sign" {
    const cases = [_]Case{
        .{
            .source = "impl X {\n" ++
                "    pub fn add_callback(\n" ++
                "        &mut self,\n" ++
                "        callback: Box<dyn Fn(&mut " ++
                "wgpu::hal::vulkan::CreateInstanceCallbackArgs, &mut " ++
                "AdditionalVulkanFeatures) + Send>,\n" ++
                "    ) {\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl X {\n" ++
                "    pub fn add_callback(\n" ++
                "        &mut self,\n" ++
                "        callback: Box<\n" ++
                "            dyn Fn(\n" ++
                "                    &mut wgpu::hal::vulkan::CreateInstanceCallbackArgs,\n" ++
                "                    &mut AdditionalVulkanFeatures,\n" ++
                "                ) + Send,\n" ++
                "        >,\n" ++
                "    ) {\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f(\n" ++
                "    load: impl FnOnce(&ShaderCacheSource, &ShaderDefVal, &Device) -> " ++
                "Result<ShaderModule, ShaderCacheError>,\n" ++
                ") {\n" ++
                "}\n",
            .wanted = "fn f(\n" ++
                "    load: impl FnOnce(\n" ++
                "        &ShaderCacheSource,\n" ++
                "        &ShaderDefVal,\n" ++
                "        &Device,\n" ++
                "    ) -> Result<ShaderModule, ShaderCacheError>,\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn f<T>(a: T)\n" ++
                "where\n" ++
                "    T: FnMut(async_channel::Sender<AssetSourceEvent>) -> Option<Box<dyn " ++
                "AssetWatcher>> + Send + Sync,\n" ++
                "{\n" ++
                "}\n",
            .wanted = "fn f<T>(a: T)\n" ++
                "where\n" ++
                "    T: FnMut(async_channel::Sender<AssetSourceEvent>) -> Option<Box<dyn " ++
                "AssetWatcher>>\n" ++
                "        + Send\n" ++
                "        + Sync,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "trait T: Bound00Long + Bound01Long + Bound02Long + Bound03Long + " ++
                "Bound04Long + Bound05Long + Bound06Long + Bound07Long + Bound08Long + " ++
                "Bound09Long + Bound10Long + Bound11Long + Bound12Long + Bound13Long {\n" ++
                "    fn f(&self) -> u8 {\n" ++
                "        1\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "trait T:\n" ++
                "    Bound00Long\n" ++
                "    + Bound01Long\n" ++
                "    + Bound02Long\n" ++
                "    + Bound03Long\n" ++
                "    + Bound04Long\n" ++
                "    + Bound05Long\n" ++
                "    + Bound06Long\n" ++
                "    + Bound07Long\n" ++
                "    + Bound08Long\n" ++
                "    + Bound09Long\n" ++
                "    + Bound10Long\n" ++
                "    + Bound11Long\n" ++
                "    + Bound12Long\n" ++
                "    + Bound13Long\n" ++
                "{\n" ++
                "    fn f(&self) -> u8 {\n" ++
                "        1\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "impl S {\n" ++
            "    pub fn sort_by_cached_key(\n" ++
            "        self,\n" ++
            "        sort: impl FnOnce(\n" ++
            "            &mut Vec<Result<(L::Item<'_, '_>, NeutralOrd<Entity>), " ++
            "NeutralOrd<QueryEntityError>>>,\n" ++
            "        ),\n" ++
            "    ) {\n" ++
            "    }\n" ++
            "}\n",
        "fn main_loop(\n" ++
            "    connection: Connection,\n" ++
            "    params: serde_json::Value,\n" ++
            ") -> std::result::Result<(), Box<dyn Error + Sync + Send>> {\n" ++
            "    let x = 1;\n" ++
            "    g(x);\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a tuple struct whose one field passes the width breaks its list" {
    const cases = [_]Case{
        .{
            .source = "struct S(pub Query<CustomQueryWithLongName<CCCCCCCCC, DDDDDDDDD>, " ++
                "CustomQueryFilter<CCCCCCC, EEEEEEEEEE>>);\n",
            .wanted = "struct S(\n" ++
                "    pub Query<CustomQueryWithLongName<CCCCCCCCC, DDDDDDDDD>, " ++
                "CustomQueryFilter<CCCCCCC, EEEEEEEEEE>>,\n" ++
                ");\n",
        },
        .{
            .source = "struct S<T>(Query<CustomQueryWithLongName<CCCCCCCCC, DDDDDDDDD>, " ++
                "CustomQueryFilter<T, EEEEEEEEEEEEEE>>);\n",
            .wanted = "struct S<T>(\n" ++
                "    Query<CustomQueryWithLongName<CCCCCCCCC, DDDDDDDDD>, " ++
                "CustomQueryFilter<T, EEEEEEEEEEEEEE>>,\n" ++
                ");\n",
        },
    };

    return expect_layouts(&cases);
}

test "a let chain in any position is laid out as rustfmt lays it out" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = if let Some(a) = v && a > 1 { a } else { 0 };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = if let Some(a) = v\n" ++
                "        && a > 1\n" ++
                "    {\n" ++
                "        a\n" ++
                "    } else {\n" ++
                "        0\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g(if let Some(a) = v && a > 1 { a } else { 0 });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        if let Some(a) = v\n" ++
                "            && a > 1\n" ++
                "        {\n" ++
                "            a\n" ++
                "        } else {\n" ++
                "            0\n" ++
                "        },\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    x = if let Some(a) = v && a > 1 { a } else { 0 };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    x = if let Some(a) = v\n" ++
                "        && a > 1\n" ++
                "    {\n" ++
                "        a\n" ++
                "    } else {\n" ++
                "        0\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a returned call keeps its overflow and its commas" {
    const cases = [_]Case{
        .{
            .source = "fn f() -> Result<Response, E> {\n" ++
                "    return " ++
                "Ok(receiver_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.into_" ++
                "response());\n" ++
                "}\n",
            .wanted = "fn f() -> Result<Response, E> {\n" ++
                "    return Ok(\n" ++
                "        receiver_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx." ++
                "into_response(),\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() -> R {\n" ++
            "    return expect_fragment(db, input, parser::PrefixEntryPoint::Path, delim_span)\n" ++
            "        .map(Fragment::Path);\n" ++
            "}\n",
        "fn f() -> Result<Response, E> {\n" ++
            "    {\n" ++
            "        {\n" ++
            "            return Ok((StatusCode::RANGE_NOT_SATISFIABLE, \"Range Not " ++
            "Satisfiable\").into_response());\n" ++
            "        }\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "an attribute list breaks and joins at the attribute width" {
    const cases = [_]Case{
        .{
            .source = "#[\n" ++
                "derive(\n" ++
                "Debug,\n" ++
                "Clone,\n" ++
                "Copy)]\n" ++
                "pub enum WrappingMode {\n" ++
                "    Character,\n" ++
                "}\n",
            .wanted = "#[derive(Debug, Clone, Copy)]\n" ++
                "pub enum WrappingMode {\n" ++
                "    Character,\n" ++
                "}\n",
        },
        .{
            .source = "#[derive(Debug,\n" ++
                "    Clone)]\n" ++
                "struct S;\n",
            .wanted = "#[derive(Debug, Clone)]\n" ++
                "struct S;\n",
        },
        .{
            .source = "#[serde(\n" ++
                "    rename_all = \"camelCase\",\n" ++
                "    deny_unknown_fields,\n" ++
                ")]\n" ++
                "struct S;\n",
            .wanted = "#[serde(rename_all = \"camelCase\", deny_unknown_fields)]\n" ++
                "struct S;\n",
        },
        .{
            .source = "mod a {\n" ++
                "    #[derive(\n" ++
                "        Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, " ++
                "Serialize, Deserializ\n" ++
                "    )]\n" ++
                "    struct S;\n" ++
                "}\n",
            .wanted = "mod a {\n" ++
                "    #[derive(\n" ++
                "        Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord, Hash, Default, " ++
                "Serialize, Deserializ,\n" ++
                "    )]\n" ++
                "    struct S;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                #[cfg(not(all(not(loom), feature = \"sync\", any(feature = " ++
                "\"rt\", feature = \"macros\"))))]\n" ++
                "                g();\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                #[cfg(not(all(\n" ++
                "                    not(loom),\n" ++
                "                    feature = \"sync\",\n" ++
                "                    any(feature = \"rt\", feature = \"macros\")\n" ++
                "                )))]\n" ++
                "                g();\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a value that does not fit after its equals sign moves to the next line" {
    const cases = [_]Case{
        .{
            .source = "impl Semaphore {\n" ++
                "    fn poll(&mut self) {\n" ++
                "        while curr {\n" ++
                "            {\n" ++
                "                if let Some(waker) = unsafe { " ++
                "waiter.as_mut().waker.with_mut(|waker| (*waker).take()) } {\n" ++
                "                    wakers.push(waker);\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl Semaphore {\n" ++
                "    fn poll(&mut self) {\n" ++
                "        while curr {\n" ++
                "            {\n" ++
                "                if let Some(waker) =\n" ++
                "                    unsafe { waiter.as_mut().waker.with_mut(|waker| " ++
                "(*waker).take()) }\n" ++
                "                {\n" ++
                "                    wakers.push(waker);\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let param = unsafe { Param::get_param(&mut self.param_state, &self.meta, " ++
                "world, change_tick_x) }?;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let param =\n" ++
                "        unsafe { Param::get_param(&mut self.param_state, &self.meta, world, " ++
                "change_tick_x) }?;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    downsample_depth_pipelines.first_multisample.pipeline_id = " ++
                "Some(specialized_compute_pipelines.specialize(&pipeline_cache, " ++
                "&downsample_depth_pipelines.first_multisample, " ++
                "DownsampleDepthPipelineKey::MULTISAMPLE));\n" ++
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
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                let coroutine_closure_sig = " ++
                "autoderef.ctx().infcx().instantiate_binder_with_fresh_vars(\n" ++
                "                    call_expr_span,\n" ++
                "                    BoundRegionConversionTime::FnCall,\n" ++
                "                    coroutine_closure_args_as_coroutine_closure.coroutine_clo" ++
                "sure_signature(),\n" ++
                "                );\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                let coroutine_closure_sig =\n" ++
                "                    autoderef.ctx().infcx().instantiate_binder_with_fresh_var" ++
                "s(\n" ++
                "                        call_expr_span,\n" ++
                "                        BoundRegionConversionTime::FnCall,\n" ++
                "                        coroutine_closure_args_as_coroutine_closure.coroutine" ++
                "_closure_signature(),\n" ++
                "                    );\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "pub const FIXUP_ERASED_FILE_AST_ID_MARKER: ErasedFileAstId =\n" ++
                "    ErasedFileAstId(pack_hash_index_and_kind(0, 0, " ++
                "ErasedFileAstIdKind::Fixup as u32));\n",
            .wanted = "pub const FIXUP_ERASED_FILE_AST_ID_MARKER: ErasedFileAstId = " ++
                "ErasedFileAstId(\n" ++
                "    pack_hash_index_and_kind(0, 0, ErasedFileAstIdKind::Fixup as u32),\n" ++
                ");\n",
        },
        .{
            .source = "impl D {\n" ++
                "    fn f(&self) {\n" ++
                "        let ig_matcher = if !self.inner.opts.ignore\n" ++
                "            || !ignore_files_list.is_none_or(|i| i.has_ignore)\n" ++
                "        {\n" ++
                "            Gitignore::empty()\n" ++
                "        } else {\n" ++
                "            let (m, err) = create_gitignore(\n" ++
                "                &dir,\n" ++
                "                &dir,\n" ++
                "                &[\".ignore\"],\n" ++
                "                self.inner.opts.ignore_case_insensitive,\n" ++
                "            );\n" ++
                "            errs.maybe_push(err);\n" ++
                "            m\n" ++
                "        };\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "impl D {\n" ++
                "    fn f(&self) {\n" ++
                "        let ig_matcher =\n" ++
                "            if !self.inner.opts.ignore || !ignore_files_list.is_none_or(|i| " ++
                "i.has_ignore) {\n" ++
                "                Gitignore::empty()\n" ++
                "            } else {\n" ++
                "                let (m, err) = create_gitignore(\n" ++
                "                    &dir,\n" ++
                "                    &dir,\n" ++
                "                    &[\".ignore\"],\n" ++
                "                    self.inner.opts.ignore_case_insensitive,\n" ++
                "                );\n" ++
                "                errs.maybe_push(err);\n" ++
                "                m\n" ++
                "            };\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    {\n" ++
            "        {\n" ++
            "            {\n" ++
            "                {\n" ++
            "                    {\n" ++
            "                        if let Some(waker) =\n" ++
            "                            unsafe { waiter.waker.with_mut(|waker| " ++
            "(*waker).take()) }\n" ++
            "                        {\n" ++
            "                            waker.wake();\n" ++
            "                        }\n" ++
            "                    }\n" ++
            "                }\n" ++
            "            }\n" ++
            "        }\n" ++
            "    }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a call is hugged, packed or spread over its arguments as in rustfmt" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(serde_json::from_value(json!({ \"app_name\": " ++
                "\"demo\", \"bevy_version\": \"0.20.0-dev\", \"sub_app\": \"main\" " ++
                "})).unwrap()))\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(\n" ++
                "                json!({ \"app_name\": \"demo\", \"bevy_version\": " ++
                "\"0.20.0-dev\", \"sub_app\": \"main\" }),\n" ++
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
                "                vec![\"app_name\", \"demo\", \"bevy_version\", " ++
                "\"0.20.0-dev\", \"sub_app\", \"main\", \"xx\"],\n" ++
                "            )\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        Ok(Reply::Info(\n" ++
                "            serde_json::from_value(vec![\n" ++
                "                \"app_name\",\n" ++
                "                \"demo\",\n" ++
                "                \"bevy_version\",\n" ++
                "                \"0.20.0-dev\",\n" ++
                "                \"sub_app\",\n" ++
                "                \"main\",\n" ++
                "                \"xx\",\n" ++
                "            ])\n" ++
                "            .unwrap(),\n" ++
                "        ))\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    foo(Reply::Info(serde_json::from_value(some_value_with_a_long_name_here_x" ++
                ", other_value_long_name_y).unwrap()));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    foo(Reply::Info(\n" ++
                "        serde_json::from_value(some_value_with_a_long_name_here_x, " ++
                "other_value_long_name_y)\n" ++
                "            .unwrap(),\n" ++
                "    ));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    {\n" ++
                "                        {\n" ++
                "                            {\n" ++
                "                                {\n" ++
                "                                    {\n" ++
                "                                        {\n" ++
                "                                            {\n" ++
                "                                                {\n" ++
                "                                                    let l10 = *ptr\n" ++
                "                                                        .add(16 + 2 * " ++
                "::core::mem::size_of::<*const u8>())\n" ++
                "                                                        .cast::<*mut u8>();\n" ++
                "                                                }\n" ++
                "                                            }\n" ++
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
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    {\n" ++
                "                        {\n" ++
                "                            {\n" ++
                "                                {\n" ++
                "                                    {\n" ++
                "                                        {\n" ++
                "                                            {\n" ++
                "                                                {\n" ++
                "                                                    let l10 = *ptr\n" ++
                "                                                        .add(\n" ++
                "                                                            16 + 2 * " ++
                "::core::mem::size_of::<\n" ++
                "                                                                *const u8,\n" ++
                "                                                            >(\n" ++
                "                                                            ),\n" ++
                "                                                        )\n" ++
                "                                                        .cast::<*mut u8>();\n" ++
                "                                                }\n" ++
                "                                            }\n" ++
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
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if c {\n" ++
                "        log::info!(\"Missing vertex normals in indexed geometry, computing " ++
                "them as flat. Vertex count from {} to {}\", vertex_count_before, " ++
                "vertex_count_after);\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if c {\n" ++
                "        log::info!(\n" ++
                "            \"Missing vertex normals in indexed geometry, computing them as " ++
                "flat. Vertex count from {} to {}\",\n" ++
                "            vertex_count_before,\n" ++
                "            vertex_count_after\n" ++
                "        );\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(if c { 1 } else { 2 }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(a, get(if c { 1 } else { 2 }));\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(for x in y { g(x) }),\n" ++
                "    );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(for x in y {\n" ++
                "            g(x)\n" ++
                "        }),\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    route(a, get(loop { break 1 }));\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    route(\n" ++
                "        a,\n" ++
                "        get(loop {\n" ++
                "            break 1;\n" ++
                "        }),\n" ++
                "    );\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() -> Option<Color> {\n" ++
            "    if true_color {\n" ++
            "        Some(Rgb(color.r, color.g, color.b))\n" ++
            "    } else {\n" ++
            "        Some(Fixed(ansi_colours::ansi256_from_rgb((\n" ++
            "            color.r, color.g, color.b,\n" ++
            "        ))))\n" ++
            "    }\n" ++
            "}\n",
        "impl S {\n" ++
            "    fn f(&mut self) -> Result<(), E> {\n" ++
            "        self.resolved = Some(Arc::new(ResolvedSceneRoot::resolve(\n" ++
            "            scene, assets, patches,\n" ++
            "        )?));\n" ++
            "        Ok(())\n" ++
            "    }\n" ++
            "}\n",
        "fn f() {\n" ++
            "    let indices = Indices::U32(vec![\n" ++
            "        0, 1, 2, 2, 3, 0, // front\n" ++
            "        4, 5, 6, 6, 7, 4, // back\n" ++
            "    ]);\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a chain whose head fills the width breaks inside its head" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    let w = super::file::FileWatcher::new(path.clone(), " ++
                "sender, file_debounce_wait_time).unwrap_or_else(|e| e);\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    let w = super::file::FileWatcher::new(\n" ++
                "                        path.clone(),\n" ++
                "                        sender,\n" ++
                "                        file_debounce_wait_time,\n" ++
                "                    )\n" ++
                "                    .unwrap_or_else(|e| e);\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a nested tuple struct pattern is held to the pattern width" {
    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    if let Some(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(tt::Punct(char, " ++
            "xxxxxxxxx))) = src.peek() {}\n" ++
            "}\n",
        "fn f() {\n" ++
            "    let Some(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa(tt::Punct(char, xxxxxxxxx))) " ++
            "= src.peek() else {\n" ++
            "        return;\n" ++
            "    };\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "an array of short elements fills its rows at any length" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    let v = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, " ++
                "18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, " ++
                "37, 38, 39, 40, 41, 42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54, 55, " ++
                "56, 57, 58, 59, 60, 61, 62, 63, 64, 65, 66, 67, 68, 69, 70, 71, 72, 73, 74, " ++
                "75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, " ++
                "94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, " ++
                "110, 111, 112, 113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, " ++
                "125, 126, 127, 128, 129, 130, 131, 132, 133, 134, 135, 136, 137, 138, 139, " ++
                "140, 141, 142, 143, 144, 145, 146, 147, 148, 149, 150, 151, 152, 153, 154, " ++
                "155, 156, 157, 158, 159, 160, 161, 162, 163, 164, 165, 166, 167, 168, 169, " ++
                "170, 171, 172, 173, 174, 175, 176, 177, 178, 179, 180, 181, 182, 183, 184, " ++
                "185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, 198, 199, " ++
                "200, 201, 202, 203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, " ++
                "215, 216, 217, 218, 219, 220, 221, 222, 223, 224, 225, 226, 227, 228, 229, " ++
                "230, 231, 232, 233, 234, 235, 236, 237, 238, 239, 240, 241, 242, 243, 244, " ++
                "245, 246, 247, 248, 249, 250, 251, 252, 253, 254, 255, 256];\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let v = [\n" ++
                "        0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, " ++
                "19, 20, 21, 22, 23, 24,\n" ++
                "        25, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41, " ++
                "42, 43, 44, 45, 46, 47,\n" ++
                "        48, 49, 50, 51, 52, 53, 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 64, " ++
                "65, 66, 67, 68, 69, 70,\n" ++
                "        71, 72, 73, 74, 75, 76, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, " ++
                "88, 89, 90, 91, 92, 93,\n" ++
                "        94, 95, 96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, " ++
                "109, 110, 111, 112,\n" ++
                "        113, 114, 115, 116, 117, 118, 119, 120, 121, 122, 123, 124, 125, " ++
                "126, 127, 128, 129, 130,\n" ++
                "        131, 132, 133, 134, 135, 136, 137, 138, 139, 140, 141, 142, 143, " ++
                "144, 145, 146, 147, 148,\n" ++
                "        149, 150, 151, 152, 153, 154, 155, 156, 157, 158, 159, 160, 161, " ++
                "162, 163, 164, 165, 166,\n" ++
                "        167, 168, 169, 170, 171, 172, 173, 174, 175, 176, 177, 178, 179, " ++
                "180, 181, 182, 183, 184,\n" ++
                "        185, 186, 187, 188, 189, 190, 191, 192, 193, 194, 195, 196, 197, " ++
                "198, 199, 200, 201, 202,\n" ++
                "        203, 204, 205, 206, 207, 208, 209, 210, 211, 212, 213, 214, 215, " ++
                "216, 217, 218, 219, 220,\n" ++
                "        221, 222, 223, 224, 225, 226, 227, 228, 229, 230, 231, 232, 233, " ++
                "234, 235, 236, 237, 238,\n" ++
                "        239, 240, 241, 242, 243, 244, 245, 246, 247, 248, 249, 250, 251, " ++
                "252, 253, 254, 255, 256,\n" ++
                "    ];\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a control header past the width breaks before its operators" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    if cond_00_long && cond_01_long && cond_02_long && cond_03_long && " ++
                "cond_04_long && cond_05_long && cond_06_long && cond_07_long {\n" ++
                "        foo(1)\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    if cond_00_long\n" ++
                "        && cond_01_long\n" ++
                "        && cond_02_long\n" ++
                "        && cond_03_long\n" ++
                "        && cond_04_long\n" ++
                "        && cond_05_long\n" ++
                "        && cond_06_long\n" ++
                "        && cond_07_long\n" ++
                "    {\n" ++
                "        foo(1)\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    while cond_00_long && cond_01_long && cond_02_long && cond_03_long && " ++
                "cond_04_long && cond_05_long {\n" ++
                "        foo(1)\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    while cond_00_long\n" ++
                "        && cond_01_long\n" ++
                "        && cond_02_long\n" ++
                "        && cond_03_long\n" ++
                "        && cond_04_long\n" ++
                "        && cond_05_long\n" ++
                "    {\n" ++
                "        foo(1)\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    for x in a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + a8 + a9 + a10 + a11 + " ++
                "a12 + a13 + a14 + a15 + a16 + a17 + a18 + a19 + a20 + a21 + a22 + a23 + a24 " ++
                "+ a25 + a26 + a27 + a28 + a29 + a30 + a31 + a32 + a33 + a34 + a35 {\n" ++
                "        foo(x)\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    for x in a0\n" ++
                "        + a1\n" ++
                "        + a2\n" ++
                "        + a3\n" ++
                "        + a4\n" ++
                "        + a5\n" ++
                "        + a6\n" ++
                "        + a7\n" ++
                "        + a8\n" ++
                "        + a9\n" ++
                "        + a10\n" ++
                "        + a11\n" ++
                "        + a12\n" ++
                "        + a13\n" ++
                "        + a14\n" ++
                "        + a15\n" ++
                "        + a16\n" ++
                "        + a17\n" ++
                "        + a18\n" ++
                "        + a19\n" ++
                "        + a20\n" ++
                "        + a21\n" ++
                "        + a22\n" ++
                "        + a23\n" ++
                "        + a24\n" ++
                "        + a25\n" ++
                "        + a26\n" ++
                "        + a27\n" ++
                "        + a28\n" ++
                "        + a29\n" ++
                "        + a30\n" ++
                "        + a31\n" ++
                "        + a32\n" ++
                "        + a33\n" ++
                "        + a34\n" ++
                "        + a35\n" ++
                "    {\n" ++
                "        foo(x)\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match a0 + a1 + a2 + a3 + a4 + a5 + a6 + a7 + a8 + a9 + a10 + a11 + a12 " ++
                "+ a13 + a14 + a15 + a16 + a17 + a18 + a19 + a20 + a21 + a22 + a23 + a24 + " ++
                "a25 + a26 + a27 + a28 + a29 + a30 + a31 + a32 + a33 + a34 + a35 {\n" ++
                "        0 => foo(1),\n" ++
                "        _ => {\n" ++
                "            bar(2)\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match a0\n" ++
                "        + a1\n" ++
                "        + a2\n" ++
                "        + a3\n" ++
                "        + a4\n" ++
                "        + a5\n" ++
                "        + a6\n" ++
                "        + a7\n" ++
                "        + a8\n" ++
                "        + a9\n" ++
                "        + a10\n" ++
                "        + a11\n" ++
                "        + a12\n" ++
                "        + a13\n" ++
                "        + a14\n" ++
                "        + a15\n" ++
                "        + a16\n" ++
                "        + a17\n" ++
                "        + a18\n" ++
                "        + a19\n" ++
                "        + a20\n" ++
                "        + a21\n" ++
                "        + a22\n" ++
                "        + a23\n" ++
                "        + a24\n" ++
                "        + a25\n" ++
                "        + a26\n" ++
                "        + a27\n" ++
                "        + a28\n" ++
                "        + a29\n" ++
                "        + a30\n" ++
                "        + a31\n" ++
                "        + a32\n" ++
                "        + a33\n" ++
                "        + a34\n" ++
                "        + a35\n" ++
                "    {\n" ++
                "        0 => foo(1),\n" ++
                "        _ => bar(2),\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a pattern or guard past the width breaks before the arm body does" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        Alpha::LongVariantNumberOne | Alpha::LongVariantNumberTwo | " ++
                "Alpha::LongVariantNumberThree => 1,\n" ++
                "        _ => 0,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        Alpha::LongVariantNumberOne\n" ++
                "        | Alpha::LongVariantNumberTwo\n" ++
                "        | Alpha::LongVariantNumberThree => 1,\n" ++
                "        _ => 0,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    if let Alpha::LongVariantNumberOne | Alpha::LongVariantNumberTwo | " ++
                "Alpha::LongVariantNumberThree = x {\n" ++
                "        y();\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    if let Alpha::LongVariantNumberOne\n" ++
                "    | Alpha::LongVariantNumberTwo\n" ++
                "    | Alpha::LongVariantNumberThree = x\n" ++
                "    {\n" ++
                "        y();\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let ws_contains_file = match &ws.kind {\n" ++
                "        project_model::workspace_kinds::ProjectWorkspaceKindXXXXXXXXXXX::Json" ++
                "(project) => true,\n" ++
                "        project_model::workspace_kinds::ProjectWorkspaceKindXXXXXXXXXXX::Deta" ++
                "chedFile { .. } => false,\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let ws_contains_file = match &ws.kind {\n" ++
                "        project_model::workspace_kinds::ProjectWorkspaceKindXXXXXXXXXXX::Json" ++
                "(project) => true,\n" ++
                "        project_model::workspace_kinds::ProjectWorkspaceKindXXXXXXXXXXX::Deta" ++
                "chedFile {\n" ++
                "            ..\n" ++
                "        } => false,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    {\n" ++
                "                        {\n" ++
                "                            {\n" ++
                "                                let ws_contains_file = match &ws.kind {\n" ++
                "                                    project_model::ProjectWorkspaceKind::Carg" ++
                "o { cargo, .. }\n" ++
                "                                    | " ++
                "project_model::ProjectWorkspaceKind::DetachedFile {\n" ++
                "                                        cargo: Some((cargo, _, _)),\n" ++
                "                                        ..\n" ++
                "                                    } => cargo.packages().any(|pkg| " ++
                "pkg.is_member()),\n" ++
                "                                    _ => false,\n" ++
                "                                };\n" ++
                "                            }\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    {\n" ++
                "        {\n" ++
                "            {\n" ++
                "                {\n" ++
                "                    {\n" ++
                "                        {\n" ++
                "                            {\n" ++
                "                                let ws_contains_file = match &ws.kind {\n" ++
                "                                    project_model::ProjectWorkspaceKind::Carg" ++
                "o {\n" ++
                "                                        cargo, ..\n" ++
                "                                    }\n" ++
                "                                    | " ++
                "project_model::ProjectWorkspaceKind::DetachedFile {\n" ++
                "                                        cargo: Some((cargo, _, _)),\n" ++
                "                                        ..\n" ++
                "                                    } => cargo.packages().any(|pkg| " ++
                "pkg.is_member()),\n" ++
                "                                    _ => false,\n" ++
                "                                };\n" ++
                "                            }\n" ++
                "                        }\n" ++
                "                    }\n" ++
                "                }\n" ++
                "            }\n" ++
                "        }\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match value {\n" ++
                "        Some(current_value) if current_value > Threshold{minimum_level: 10, " ++
                "maximum_level: 200} => current_value,\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match value {\n" ++
                "        Some(current_value)\n" ++
                "            if current_value\n" ++
                "                > Threshold {\n" ++
                "                    minimum_level: 10,\n" ++
                "                    maximum_level: 200,\n" ++
                "                } =>\n" ++
                "        {\n" ++
                "            current_value\n" ++
                "        }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match value {\n" ++
                "        Some(current_value) if current_value > threshold_value_aaaaaaaa + " ++
                "another_value_bbbbbbbbbbb => current_value,\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    match value {\n" ++
                "        Some(current_value)\n" ++
                "            if current_value > threshold_value_aaaaaaaa + " ++
                "another_value_bbbbbbbbbbb =>\n" ++
                "        {\n" ++
                "            current_value\n" ++
                "        }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "an import list is sorted and flattened at every depth" {
    const cases = [_]Case{
        .{
            .source = "use a::{self, b::{c, d as e}, ::f::*, {g}};\n" ++
                "use ::a::b;\n" ++
                "use ::{a, b};\n" ++
                "use ::*;\n" ++
                "pub(crate) use a as _;\n" ++
                "use {a, b};\n" ++
                "use r#a::r#b as r#c;\n" ++
                "use a::b::{};\n" ++
                "use self::x;\n",
            .wanted = "use self::x;\n" ++
                "use ::*;\n" ++
                "use ::{a, b};\n" ++
                "use ::a::b;\n" ++
                "pub(crate) use a as _;\n" ++
                "use r#a::r#b as r#c;\n" ++
                "use a::{\n" ++
                "    self,\n" ++
                "    ::f::*,\n" ++
                "    b::{c, d as e},\n" ++
                "    g,\n" ++
                "};\n" ++
                "use {a, b};\n",
        },
        .{
            .source = "use std::sync::{mpsc, Arc};\n" ++
                "use std::sync::{Mutex, Barrier, mpsc, Arc};\n",
            .wanted = "use std::sync::{Arc, Barrier, Mutex, mpsc};\n" ++
                "use std::sync::{Arc, mpsc};\n",
        },
        .{
            .source = "mod d;\n" ++
                "mod c;\n" ++
                "pub mod f;\n" ++
                "mod e;\n" ++
                "\n" ++
                "extern crate b;\n" ++
                "extern crate a;\n",
            .wanted = "mod c;\n" ++
                "mod d;\n" ++
                "mod e;\n" ++
                "pub mod f;\n" ++
                "\n" ++
                "extern crate a;\n" ++
                "extern crate b;\n",
        },
        .{
            .source = "fn  a( ){}\n" ++
                "pub use b::{};\n" ++
                "use c::{d, Self  };\n",
            .wanted = "fn a() {}\n" ++
                "use c::{Self, d};\n",
        },
        .{
            .source = "use b::c; // d\n" ++
                "use a::e; // f\n" ++
                "\n" ++
                "use ::  h;\n" ++
                "use ::  g as i;\n",
            .wanted = "use a::e;\n" ++
                "use b::c; // d // f\n" ++
                "\n" ++
                "use ::  g as i;\n" ++
                "use ::  h;\n",
        },
        .{
            .source = "use a::{ union , b as c, d::{self}};\n",
            .wanted = "use a::{\n" ++
                "    b as c,\n" ++
                "    d::{self},\n" ++
                "    union,\n" ++
                "};\n",
        },
    };

    return expect_layouts(&cases);
}

test "a type keeps its parts and loses its gaps" {
    const cases = [_]Case{
        .{
            .source = "type A = dyn;\n" ++
                "fn f(a: & dyn , b: Box< dyn >) {}\n",
            .wanted = "type A = dyn ;\n" ++
                "fn f(a: &dyn , b: Box<dyn >) {}\n",
        },
        .{
            .source = "type A = Foo<Item(T): Bound>;\n" ++
                "type B = Foo<Item(T) = U>;\n" ++
                "type C = Foo<Item(..): Bound>;\n" ++
                "type D  =   Foo<Item(..)>;\n" ++
                "type E  =   Foo<Item(..) = U>;\n",
            .wanted = "type A = Foo<Item(T): Bound>;\n" ++
                "type B = Foo<Item(T) = U>;\n" ++
                "type C = Foo<Item(..): Bound>;\n" ++
                "type D = Foo<Item(..)>;\n" ++
                "type E = Foo<Item(..) = U>;\n",
        },
        .{
            .source = "fn f() { |x||y| z; |x| || y; x as Vec<u8>>= y; x as Vec<u8>= y; |x: " ++
                "A<B>| y; let v = a::<b>>= c; if let A::<B>= c {} || || c; }\n" ++
                "type A<T: B += C> = D;\n" ++
                "type E<T: B<C>+= D> = D;\n",
            .wanted = "fn f() {\n" ++
                "    |x| |y| z;\n" ++
                "    |x| || y;\n" ++
                "    x as Vec<u8> >= y;\n" ++
                "    x as Vec<u8> = y;\n" ++
                "    |x: A<B>| y;\n" ++
                "    let v = a::<b> >= c;\n" ++
                "    if let A::<B> = c {}\n" ++
                "    || || c;\n" ++
                "}\n" ++
                "type A<T: B = C> = D;\n" ++
                "type E<T: B<C> = D> = D;\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment between the tokens of a statement stays in place" {
    const cases = [_]Case{
        .{
            .source = "struct S<T /* a */>(T);\n" ++
                "enum E { A /* b */, B }\n",
            .wanted = "struct S<T /* a */>(T);\n" ++
                "enum E {\n" ++
                "    A, /* b */\n" ++
                "    B,\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if /* a */ a { b() } else /* c */ { d() }\n" ++
                "    for x /* e */ in y {}\n" ++
                "    while /* f */ g {}\n" ++
                "    loop /* h */ {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if\n" ++
                "    /* a */\n" ++
                "    a {\n" ++
                "        b()\n" ++
                "    } else\n" ++
                "    /* c */\n" ++
                "    {\n" ++
                "        d()\n" ++
                "    }\n" ++
                "    for x /* e */ in y {}\n" ++
                "    while\n" ++
                "    /* f */\n" ++
                "    g {}\n" ++
                "    loop\n" ++
                "    /* h */\n" ++
                "    {}\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    a /* b */ . c();\n" ++
                "    a. /* d */ c();\n" ++
                "    f /* e */ (1);\n" ++
                "    S /* g */ { a: 1 };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    a /* b */\n" ++
                "        .c();\n" ++
                "    a. /* d */ c();\n" ++
                "    f /* e */ (1);\n" ++
                "    S /* g */ { a: 1 };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    ($a:expr) => { $a/* c */ + b };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($a/* c */,b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($a// x\n" ++
                ",b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($/* c */a,b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($ a,b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($_a,$a_b,$crate::x) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($$a,b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($é,b) };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        /* c */\n" ++
                "        $a + b\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f(/* c */ $a, b)\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f(\n" ++
                "            // x\n" ++
                "            $a, b,\n" ++
                "        )\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f(/* c */ $a, b)\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f($a, b)\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f($_a, $a_b, $crate::x)\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => { f($$a,b) };\n" ++
                "}\n" ++
                "macro_rules! m {\n" ++
                "    ($a:expr) => {\n" ++
                "        f($é, b)\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let x = vec![\n" ++
                "/* qq */\n" ++
                "fn f() {}];\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let x = vec![\n" ++
                "        /* qq */\n" ++
                "        fn f() {}\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    while !matches!(sock.peek(&mut peek), Ok(m // c\n" ++
                ") if m >= 5) {\n" ++
                "        assert!  (  a );\n" ++
                "    }\n" ++
                "    while !matches!(sock.peek(&mut peek), Ok(m // c\n" ++
                ") if m >= 5) {\n" ++
                "        assert! // c\n" ++
                " (  std::time::Instant::now() < deadline);\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while a {\n" ++
                "        assert! // c\n" ++
                " (  std::time::Instant::now() < deadline);\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while a {\n" ++
                "        a  (  b );\n" ++
                "        assert! /* c */ (a);\n" ++
                "    }\n" ++
                "}\n" ++
                "fn g() {\n" ++
                "    while a {\n" ++
                "        use b /* c */ ::d;\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    let x = {\n" ++
                "        use b /* c */ ::d;\n" ++
                "        a  (  b );\n" ++
                "    };\n" ++
                "    while a {\n" ++
                "        fn h() {\n" ++
                "            a  (  b );\n" ++
                "            assert! /* c */ (a);\n" ++
                "        }\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while c {\n" ++
                "        while a {\n" ++
                "            a  (  b );\n" ++
                "            assert! /* c */ (a);\n" ++
                "        }\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    while !matches!(sock.peek(&mut peek), Ok(m // c\n" ++
                ") if m >= 5)\n" ++
                "    {\n" ++
                "        assert!(a);\n" ++
                "    }\n" ++
                "    while !matches!(sock.peek(&mut peek), Ok(m // c\n" ++
                ") if m >= 5) {\n" ++
                "        assert! // c\n" ++
                " (  std::time::Instant::now() < deadline);\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while a {\n" ++
                "        assert! // c\n" ++
                " (  std::time::Instant::now() < deadline);\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while a {\n" ++
                "        a  (  b );\n" ++
                "        assert! /* c */ (a);\n" ++
                "    }\n" ++
                "}\n" ++
                "fn g() {\n" ++
                "    while a {\n" ++
                "        use b /* c */ ::d;\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    let x = {\n" ++
                "        use b /* c */ ::d;\n" ++
                "        a  (  b );\n" ++
                "    };\n" ++
                "    while a {\n" ++
                "        fn h() {\n" ++
                "            a  (  b );\n" ++
                "            assert! /* c */ (a);\n" ++
                "        }\n" ++
                "        a  (  b );\n" ++
                "    }\n" ++
                "    while c {\n" ++
                "        while a {\n" ++
                "            a  (  b );\n" ++
                "            assert! /* c */ (a);\n" ++
                "        }\n" ++
                "        a(b);\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f(/* a */) {}\n" ++
            "fn g(a: u8 /* b */) {}\n" ++
            "fn h(/* c */ a: u8) {}\n",
        "fn f() {\n" ++
            "    let a /* c */ = 1;\n" ++
            "    let /* d */ b = 2;\n" ++
            "    return /* e */ 3;\n" ++
            "}\n",
        "//! docs\n" ++
            "\n" ++
            "// Serde types\n" ++
            "#![allow(\n" ++
            "    // clippy bug\n" ++
            "    clippy::a,\n" ++
            "    clippy::b, // x\n" ++
            "    // integer\n" ++
            "    clippy::c,\n" ++
            ")]\n" ++
            "fn f() {}\n",
        "#[cfg(feature = a!(\"x\"))]\n" ++
            "#[path = concat!(\"a\", \"b\")]\n" ++
            "mod m;\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a repeat list in a macro call takes brackets with or without a trailing comma" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let v = vec!(0; 10,);\n" ++
                "    let w = vec![0; 10,];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = vec![0; 10];\n" ++
                "    let w = vec![0; 10];\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a one-line block takes its final layout on the first pass" {
    const cases = [_]Case{
        .{
            .source = "fn f() { foo(); return }\n",
            .wanted = "fn f() {\n" ++
                "    foo();\n" ++
                "    return;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => { foo(); return }\n" ++
                "        B => { bar(); break }\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => {\n" ++
                "            foo();\n" ++
                "            return;\n" ++
                "        }\n" ++
                "        B => {\n" ++
                "            bar();\n" ++
                "            break;\n" ++
                "        }\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x { A => { y.map(|z| match z { B => 1, _ => 2 }) } _ => 0 }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => y.map(|z| match z {\n" ++
                "            B => 1,\n" ++
                "            _ => 2,\n" ++
                "        }),\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let v = { fn g() -> u8 { 1 } g() };\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let v = {\n" ++
                "        fn g() -> u8 {\n" ++
                "            1\n" ++
                "        }\n" ++
                "        g()\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => { m! { x } y }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => {\n" ++
                "            m! { x }\n" ++
                "            y\n" ++
                "        }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => { m!(x) }\n" ++
                "        B => { vec![1] }\n" ++
                "        C => { format!(\"a\") }\n" ++
                "        D => { m! { x } }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        A => {\n" ++
                "            m!(x)\n" ++
                "        }\n" ++
                "        B => {\n" ++
                "            vec![1]\n" ++
                "        }\n" ++
                "        C => {\n" ++
                "            format!(\"a\")\n" ++
                "        }\n" ++
                "        D => {\n" ++
                "            m! { x }\n" ++
                "        }\n" ++
                "        _ => 0,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a closing bar glued to the next closure is told from an empty closure" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    |x| #[b] || c;\n" ++
                "    |x||y||z| a;\n" ++
                "    a(|x||y| #[b] || c);\n" ++
                "    |x||||y| z;\n" ++
                "    |x||| a;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    |x| {\n" ++
                "        #[b]\n" ++
                "        || c\n" ++
                "    };\n" ++
                "    |x| |y| |z| a;\n" ++
                "    a(|x| {\n" ++
                "        |y| {\n" ++
                "            #[b]\n" ++
                "            || c\n" ++
                "        }\n" ++
                "    });\n" ++
                "    |x| || |y| z;\n" ++
                "    |x| || a;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "an attribute before any node is printed once" {
    const cases = [_]Case{
        .{
            .source = "#[a = b] #[c] struct S;\n",
            .wanted = "#[a = b]\n" ++
                "#[c]\n" ++
                "struct S;\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    #[qq] const { a }\n" ++
                "    #[qq] const { a };\n" ++
                "    #[qq]\n" ++
                "    unsafe { a }\n" ++
                "    #[qq] unsafe { a };\n" ++
                "    #[qq] { a }\n" ++
                "    #[qq] async { a };\n" ++
                "    #[qq]\n" ++
                "    const { a }\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    #[qq]\n" ++
                "    const {\n" ++
                "        a\n" ++
                "    }\n" ++
                "    #[qq]\n" ++
                "    const {\n" ++
                "        a\n" ++
                "    };\n" ++
                "    #[qq]\n" ++
                "    unsafe {\n" ++
                "        a\n" ++
                "    }\n" ++
                "    #[qq]\n" ++
                "    unsafe {\n" ++
                "        a\n" ++
                "    };\n" ++
                "    #[qq]\n" ++
                "    {\n" ++
                "        a\n" ++
                "    }\n" ++
                "    #[qq]\n" ++
                "    async {\n" ++
                "        a\n" ++
                "    };\n" ++
                "    #[qq]\n" ++
                "    const {\n" ++
                "        a\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        const { a }\n" ++
                "    };\n" ++
                "    (a) => {\n" ++
                "        const {   a  ;  }\n" ++
                "    };\n" ++
                "    (b) => {\n" ++
                "        #[a] const {   a  +  b  }\n" ++
                "    };\n" ++
                "    (c) => {\n" ++
                "        const {   a  +  b  };\n" ++
                "    };\n" ++
                "    (d) => {\n" ++
                "        fn f() {}\n" ++
                "        const {   a  +  b  }\n" ++
                "    };\n" ++
                " (e) => {\n" ++
                "        #[b] const {   a  +  b;   c  +  d  }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        const { a }\n" ++
                "    };\n" ++
                "    (a) => {\n" ++
                "        const {\n" ++
                "            a;\n" ++
                "        }\n" ++
                "    };\n" ++
                "    (b) => {\n" ++
                "        #[a]\n" ++
                "        const { a + b }\n" ++
                "    };\n" ++
                "    (c) => {\n" ++
                "        const { a + b };\n" ++
                "    };\n" ++
                "    (d) => {\n" ++
                "        fn f() {}\n" ++
                "        const { a + b }\n" ++
                "    };\n" ++
                "    (e) => {\n" ++
                "        #[b]\n" ++
                "        const {\n" ++
                "            a + b;\n" ++
                "            c + d\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[a] -1 => a,\n" ++
                "        #[a] -1..=5 => a,\n" ++
                "        #[a] A::B..=C => b,\n" ++
                "        #[a] ..=2 => c,\n" ++
                "        #[a] 1.. => c,\n" ++
                "        #[a] | 1.. => c,\n" ++
                "   }\n" ++
                "    f(|#[a] -1..=5, #[b] 1| x);\n" ++
                "    f(|#[a] -1..=5: T, #[b] 1: T| x);\n" ++
                "}\n" ++
                "fn f(#[a] -1..=5: u8, #[b] 1: u8, #[c] A::B..: u8) {}\n",
            .wanted = "fn main() {\n" ++
                "    match x {\n" ++
                "        #[a]\n" ++
                "        -1 => a,\n" ++
                "        #[a]\n" ++
                "        -1..=5 => a,\n" ++
                "        #[a]\n" ++
                "        A::B..=C => b,\n" ++
                "        #[a]\n" ++
                "        ..=2 => c,\n" ++
                "        #[a]\n" ++
                "        1.. => c,\n" ++
                "        #[a]\n" ++
                "        1.. => c,\n" ++
                "    }\n" ++
                "    f(|#[a] -1..=5, #[b] 1| x);\n" ++
                "    f(|#[a] -1..=5: T, #[b] 1: T| x);\n" ++
                "}\n" ++
                "fn f(#[a] -1..=5: u8, #[b] 1: u8, #[c] A::B..: u8) {}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        #[a] const { #![b] a }\n" ++
                "    };\n" ++
                "    () => {\n" ++
                "        #[a] const { }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        #[a]\n" ++
                "        const {\n" ++
                "            #![b]\n" ++
                "            a\n" ++
                "        }\n" ++
                "    };\n" ++
                "    () => {\n" ++
                "        #[a]\n" ++
                "        const {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "#[derive(b,a)] use  a::b ;\n" ++
                "#[derive( c )]\n" ++
                "use d::{b, a};\n" ++
                "use c;\n",
            .wanted = "#[derive(b, a)]\n" ++
                "use a::b;\n" ++
                "use c;\n" ++
                "#[derive(c)]\n" ++
                "use d::{a, b};\n",
        },
        .{
            .source = "#[derive(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaa)] struct S;\n" ++
                "\n" ++
                "fn f() {\n" ++
                "    #[derive(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaaaaaaa)] let x = y;\n" ++
                "    match x { #[a(b, c = " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa)] A => b }\n" ++
                "}\n",
            .wanted = "#[derive(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa,\n" ++
                ")]\n" ++
                "struct S;\n" ++
                "\n" ++
                "fn f() {\n" ++
                "    #[derive(\n" ++
                "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa,\n" ++
                "    )]\n" ++
                "    let x = y;\n" ++
                "    match x {\n" ++
                "        #[a(b, c = " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa)]\n" ++
                "        A => b,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    m!(a,  b, #[c]);\n" ++
                "    m![a,b,c];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    m!(a,  b, #[c]);\n" ++
                "    m![a, b, c];\n" ++
                "}\n",
        },
        .{
            .source = "trait T { #![a] /* b */ fn f(); }\n" ++
                "impl T { #![a] // b\n" ++
                "    fn f(); }\n" ++
                "mod m { #![a] // b\n" ++
                "}\n" ++
                "#[a] #[b] /* c */ #[d] fn f() {}\n",
            .wanted = "trait T {\n" ++
                "    #![a] /* b */\n" ++
                "    fn f();\n" ++
                "}\n" ++
                "impl T {\n" ++
                "    #![a] // b\n" ++
                "    fn f();\n" ++
                "}\n" ++
                "mod m {\n" ++
                "    #![a] // b\n" ++
                "}\n" ++
                "#[a]\n" ++
                "#[b] /* c */\n" ++
                "#[d]\n" ++
                "fn f() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment in the header of a macro definition is copied" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! /* a */ m { (a;b) => { a;b }; }\n" ++
                "macro_rules! // a\n" ++
                "m { (a;b) => { a;b }; }\n" ++
                "macro  /* a */  m($a:ident) { $a }\n" ++
                "pub  /* a */  macro  m($a:ident) { $a }\n" ++
                "pub  macro  /* a */  m($a:ident) { $a }\n" ++
                "pub(crate)  macro  m($a:ident) { $a }\n" ++
                "pub(in crate::a)  /* b */ macro /* a */  m { ($a:ident) => { $a } }\n",
            .wanted = "macro_rules! /* a */ m {\n" ++
                "    (a;b) => {\n" ++
                "        a;\n" ++
                "        b\n" ++
                "    };\n" ++
                "}\n" ++
                "macro_rules! // a\n" ++
                "m {\n" ++
                "    (a;b) => {\n" ++
                "        a;\n" ++
                "        b\n" ++
                "    };\n" ++
                "}\n" ++
                "macro  /* a */  m($a:ident) {\n" ++
                "    $a\n" ++
                "}\n" ++
                "pub  /* a */  macro m($a:ident) {\n" ++
                "    $a\n" ++
                "}\n" ++
                "pub macro  /* a */  m($a:ident) {\n" ++
                "    $a\n" ++
                "}\n" ++
                "pub(crate) macro m($a:ident) {\n" ++
                "    $a\n" ++
                "}\n" ++
                "pub(in crate::a)  /* b */ macro /* a */  m($a:ident) {\n" ++
                "    $a\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a separator character of Unicode is white space" {
    const cases = [_]Case{
        .{
            .source = "fn main() {\u{2028}\n" ++
                "    a ;\u{2028}\n" ++
                "    /* c */ b;\u{2029}\n" ++
                "\u{2028}\u{2029}\n" ++
                "}\u{2028}\n",
            .wanted = "fn main() {\n" ++
                "    a;\n" ++
                "    /* c */\n" ++
                "    b;\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! a {\u{2028}\n" ++
                "    ($e:expr) => {\u{2028}\n" ++
                "        $e  + + 1\u{2028}\n" ++
                "    };\u{2028}\n" ++
                "}\n",
            .wanted = "macro_rules! a {\n" ++
                "    ($e:expr) => {\n" ++
                "        $e  + + 1\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment before the leading colons of a use list item is kept" {
    const cases = [_]Case{
        .{
            .source = "use  a::{b, /* c */ ::f};\n" ++
                "use  ::{/* c */ ::f, b};\n",
            .wanted = "use ::{/* c */ ::f, b};\n" ++
                "use a::{/* c */ ::f, b};\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment after the name of a skip attribute does not hide it" {
    const cases = [_]Case{
        .{
            .source = "#[cfg_attr /* c */ (x, rustfmt::skip)]\n" ++
                "fn  f ( ) {}\n" ++
                "fn  g ( ) {}\n",
            .wanted = "#[cfg_attr /* c */ (x, rustfmt::skip)]\n" ++
                "fn  f ( ) {}\n" ++
                "fn g() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a layout that rustfmt changes on every pass keeps its first form" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "let search_with_extra = |input: &InputValue, patset: &mut PatternSet, extra: " ++
                "&mut ExtraState|\n" ++
                "{\n" ++
                "Ok( /* one\n" ++
                " two */ re.which_overlapping_matches(input, patset, extra))\n" ++
                "};\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let search_with_extra =\n" ++
                "        |input: &InputValue, patset: &mut PatternSet, extra: &mut " ++
                "ExtraState| {\n" ++
                "            Ok(\n" ++
                "                /* one\n" ++
                "                two */ re.which_overlapping_matches(input, patset, extra),\n" ++
                "            )\n" ++
                "        };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a transcriber with an item that would lose a comment stays as written" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn  f ( ) {}\n" ++
                "        trait A: /* c */ B {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn f() {}\n" ++
                "        trait A: /* c */ B {}\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        fn  f ( ) {}\n" ++
            "        static A: /* c */ u8 = 1;\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        fn  f ( ) {}\n" ++
            "        static mut A // c\n" ++
            ": u8 = 1;\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a line break has no width in a list item of several lines" {
    const kept = [_][]const u8{
        "macro_rules! m {\n" ++
            "    /* c */ ($a:expr) => {\n" ++
            "        fn f() {\n" ++
            "            call(a as u8 as u16);\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "the named arguments of a function bound are laid out as in a function type" {
    const cases = [_]Case{
        .{
            .source = "type A=Box<dyn Fn(event:E)->R>;\n",
            .wanted = "type A = Box<dyn Fn(event: E) -> R>;\n",
        },
        .{
            .source = "fn f<F:Fn(a : u8 , b:u16)>(x:F,y:impl FnMut(mut a:u8,&b:&u8,),z:&dyn " ++
                "FnOnce(self:Box<Self>)){}\n",
            .wanted = "fn f<F: Fn(a: u8, b: u16)>(\n" ++
                "    x: F,\n" ++
                "    y: impl FnMut(mut a: u8, &b: &u8),\n" ++
                "    z: &dyn FnOnce(self: Box<Self>),\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn g<F>(x: F) where F: FnMut( _: &str,name:&mut Vec<u8> " ++
                ")->Result<(),E>+Send,for<'a>&'a F:Fn(a:&'a u8){}\n",
            .wanted = "fn g<F>(x: F)\n" ++
                "where\n" ++
                "    F: FnMut(_: &str, name: &mut Vec<u8>) -> Result<(), E> + Send,\n" ++
                "    for<'a> &'a F: Fn(a: &'a u8),\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "type B = Box<dyn Fn(first_of_the_two_events: FirstEventOfTheList, u8, " ++
                "second_of_the_two_events: Second) -> E>;\n",
            .wanted = "type B = Box<\n" ++
                "    dyn Fn(first_of_the_two_events: FirstEventOfTheList, u8, " ++
                "second_of_the_two_events: Second) -> E,\n" ++
                ">;\n",
        },
        .{
            .source = "fn h(call: impl FnOnce(first_of_the_events: FirstEventOfTheList, " ++
                "second_of_the_events: Second) -> E) {}\n",
            .wanted = "fn h(\n" ++
                "    call: impl FnOnce(first_of_the_events: FirstEventOfTheList, " ++
                "second_of_the_events: Second) -> E,\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn i<F>(x: F) where F: FnMut(first_of_the_two_events: " ++
                "FirstEventOfTheList, second_of_the_events: Second) -> E {}\n",
            .wanted = "fn i<F>(x: F)\n" ++
                "where\n" ++
                "    F: FnMut(first_of_the_two_events: FirstEventOfTheList, " ++
                "second_of_the_events: Second) -> E,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn j(x: impl Fn(/* one */ a:u8, b /* two */ : impl Fn(c:u8)->u8)) { " ++
                "call::<dyn Fn(a:u8)->u8>(x); }\n",
            .wanted = "fn j(x: impl Fn(/* one */ a: u8, b /* two */: impl Fn(c: u8) -> u8)) {\n" ++
                "    call::<dyn Fn(a: u8) -> u8>(x);\n" ++
                "}\n",
        },
        .{
            .source = "type C = Box<dyn Fn(a: u8, // one\n" ++
                " b:u16,\n" ++
                " // three\n" ++
                ")>;\n",
            .wanted = "type C = Box<\n" ++
                "    dyn Fn(\n" ++
                "        a: u8, // one\n" ++
                "        b: u16,\n" ++
                "        // three\n" ++
                "    ),\n" ++
                ">;\n",
        },
        .{
            .source = "type D = fn(mut  a:u8,&b:u8,&&c:u8,_:u8); type E = fn(mut  self:F,mut " ++
                "g: ...); type H = fn(&mut  self);\n",
            .wanted = "type D = fn(mut a: u8, &b: u8, &&c: u8, _: u8);\n" ++
                "type E = fn(mut self: F, mut g: ...);\n" ++
                "type H = fn(&mut self);\n",
        },
        .{
            .source = "type I = fn(mut /* c */ a:u8, #[b]  c:u8);\n",
            .wanted = "type I = fn(mut /* c */ a: u8, #[b] c: u8);\n",
        },
    };

    return expect_layouts(&cases);
}

test "a function type near the margin is refused where rustfmt refuses it" {
    const cases = [_]Case{
        .{
            .source = "struct A { " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa: fn(), b  : u8 }\n",
            .wanted = "struct A {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: fn(),\n" ++
                "    b: u8,\n" ++
                "}\n",
        },
        .{
            .source = "struct A { " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa: fn(), b  : u8 }\n",
            .wanted = "struct A {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa:\n" ++
                "        fn(),\n" ++
                "    b: u8,\n" ++
                "}\n",
        },
        .{
            .source = "struct A { " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: fn(), b  : u8 }\n",
            .wanted = "struct A {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa:\n" ++
                "        fn(),\n" ++
                "    b: u8,\n" ++
                "}\n",
        },
        .{
            .source = "struct A { " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa: fn(), b  : u8 }\n",
            .wanted = "struct A {\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaaa:\n" ++
                "        fn(),\n" ++
                "    b: u8,\n" ++
                "}\n",
        },
        .{
            .source = "fn " ++
                "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa: impl Fn(u8), b  : u8) {}\n",
            .wanted = "fn f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: impl Fn(u8),\n" ++
                "    b: u8,\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn " ++
                "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaa: impl Fn(u8), b  : u8) {}\n",
            .wanted = "fn f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa: impl Fn(u8),\n" ++
                "    b: u8,\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn " ++
                "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa: impl Fn(u8), b  : u8) {}\n",
            .wanted = "fn f(\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaaaa: impl Fn(u8),\n" ++
                "    b: u8,\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa: fn() = a; let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaa: fn() =\n" ++
                "        a;\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa: fn() = a; let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaa: fn() = a;\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaa: fn() = a; let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaa: fn() = a;\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f<A>() where " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaa: Fn(), A  : B {}\n",
            .wanted = "fn f<A>()\n" ++
                "where\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: Fn(),\n" ++
                "    A: B,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f<A>() where " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaa: Fn(), A  : B {}\n",
            .wanted = "fn f<A>()\n" ++
                "where\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa:\n" ++
                "        Fn(),\n" ++
                "    A: B,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f<A>() where " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaa: Fn(), A  : B {}\n",
            .wanted = "fn f<A>()\n" ++
                "where\n" ++
                "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa:\n" ++
                "        Fn(),\n" ++
                "    A: B,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " = a as fn(); let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                " = a as fn();\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a = a as fn(); let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "a =\n" ++
                "        a as fn();\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa = a as fn(); let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aa =\n" ++
                "        a as fn();\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a bound behind a binder fills the whole width" {
    const cases = [_]Case{
        .{
            .source = "fn f(x: impl for<'a> " ++
                "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA))" ++
                " {}\n",
            .wanted = "fn f(x: impl for<'a> " ++
                "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA))" ++
                " {\n" ++
                "}\n",
        },
        .{
            .source = "fn f(x: impl for<'a> " ++
                "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)" ++
                ") {}\n",
            .wanted = "fn f(\n" ++
                "    x: impl for<'a> " ++
                "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)" ++
                ",\n" ++
                ") {\n" ++
                "}\n",
        },
        .{
            .source = "trait A { type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>; }\n",
            .wanted = "trait A {\n" ++
                "    type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>;\n" ++
                "}\n",
        },
        .{
            .source = "trait A { type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>; }\n",
            .wanted = "trait A {\n" ++
                "    type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>;\n" ++
                "}\n",
        },
        .{
            .source = "trait A { type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>; }\n",
            .wanted = "trait A {\n" ++
                "    type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>;\n" ++
                "}\n",
        },
        .{
            .source = "trait A { type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>; }\n",
            .wanted = "trait A {\n" ++
                "    type B: for<'a> " ++
                "C<DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>;\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f(x: impl for<'a> " ++
            "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)) {}\n",
        "fn f(x: impl for<'a> " ++
            "Fn(AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA)) {}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a qualifier is printed wherever it stands" {
    const cases = [_]Case{
        .{
            .source = "fn f(&pin  mut self,a:&pin  const u8)->&'a  pin mut A{ let &pin  mut " ++
                "b=&pin  const c; }\n",
            .wanted = "fn f(&pin mut self, a: &pin const u8) -> &'a pin mut A {\n" ++
                "    let &pin mut b = &pin const c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ let ref  pin mut a=b; &raw  const a; &pin  mut a.b; }\n",
            .wanted = "fn f() {\n" ++
                "    let ref pin mut a = b;\n" ++
                "    &raw const a;\n" ++
                "    &pin mut a.b;\n" ++
                "}\n",
        },
        .{
            .source = "impl A{ fn f(&'a  pin const  self){} }\n",
            .wanted = "impl A {\n" ++
                "    fn f(&'a pin const self) {}\n" ++
                "}\n",
        },
        .{
            .source = "trait A{ final  const B:u8=1; final  fn f(){} }\n",
            .wanted = "trait A {\n" ++
                "    final const B: u8 = 1;\n" ++
                "    final fn f() {}\n" ++
                "}\n",
        },
        .{
            .source = "impl A for B{ default  type C=D; default  const E:u8=1; }\n",
            .wanted = "impl A for B {\n" ++
                "    default type C = D;\n" ++
                "    default const E: u8 = 1;\n" ++
                "}\n",
        },
        .{
            .source = "pub(in a::default)  type A=B;\n" ++
                "pub(in a::auto)  trait C{}\n" ++
                "pub(in a::safe)  static D:u8=1;\n",
            .wanted = "pub(in a::default) type A = B;\n" ++
                "pub(in a::auto) trait C {}\n" ++
                "pub(in a::safe) static D: u8 = 1;\n",
        },
        .{
            .source = "fn f(){ a.match{ b=>c }; a.await.match{ d=>{ e } }.g(); }\n",
            .wanted = "fn f() {\n" ++
                "    a.match {\n" ++
                "        b => c,\n" ++
                "    };\n" ++
                "    a.await.match {\n" ++
                "        d => e,\n" ++
                "    }\n" ++
                "    .g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ let a=b.match{ #![c]  d=>e }; }\n",
            .wanted = "fn f() {\n" ++
                "    let a = b.match {\n" ++
                "        #![c]\n" ++
                "        d => e,\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ match a{ [e,f  if g]=>h, A(i  if j,)=>k, B{l:m  if n}=>o, (p,q " ++
                " if r)=>s } }\n",
            .wanted = "fn f() {\n" ++
                "    match a {\n" ++
                "        [e, f  if g] => h,\n" ++
                "        A(i  if j) => k,\n" ++
                "        B { l: m  if n } => o,\n" ++
                "        (p, q  if r) => s,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ match a{ (b if  c)|(d if  e) if  g=>h } }\n",
            .wanted = "fn f() {\n" ++
                "    match a {\n" ++
                "        (b if  c) | (d if  e) if g => h,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ let ! =a; let b  = c; }\n",
            .wanted = "fn f() {\n" ++
                "    let ! =a;\n" ++
                "    let b = c;\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ match a{ b=>c, ! } let d  = e; }\n",
            .wanted = "fn f() {\n" ++
                "    match a{ b=>c, ! }\n" ++
                "    let d = e;\n" ++
                "}\n",
        },
        .{
            .source = "type A=unsafe<'a>  fn(&'a u8); type B=unsafe< >C;\n",
            .wanted = "type A = unsafe<'a> fn(&'a u8);\n" ++
                "type B = unsafe<> C;\n",
        },
        .{
            .source = "macro_rules! a{ ()=>{ macro_rules! b{ ($$c:expr)=>{ $$c+1 } } } }\n",
            .wanted = "macro_rules! a {\n" ++
                "    () => {\n" ++
                "        macro_rules! b {\n" ++
                "            ($$c:expr) => {\n" ++
                "                $$c + 1\n" ++
                "            };\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "impl A for  ..{} impl<T>B<T> for  ..where T:C{ fn f( ){} }\n",
            .wanted = "impl A for .. {}\n" ++
                "impl<T> B<T> for ..\n" ++
                "where\n" ++
                "    T: C,\n" ++
                "{\n" ++
                "    fn f() {}\n" ++
                "}\n",
        },
        .{
            .source = "final  impl A for B {}\n" ++
                "pub final unsafe  impl C for D { fn e( ){} }\n",
            .wanted = "final impl A for B {}\n" ++
                "pub final unsafe impl C for D {\n" ++
                "    fn e() {}\n" ++
                "}\n",
        },
        .{
            .source = "type A = safe  fn(b: C);\n" ++
                "type D = for<'a>  safe extern  fn(&'a E);\n",
            .wanted = "type A = safe fn(b: C);\n" ++
                "type D = for<'a> safe extern \"C\" fn(&'a E);\n",
        },
        .{
            .source = "struct A<T, const N: usize =  M>(T);\n" ++
                "fn  f<const N: usize =  a>( ){}\n",
            .wanted = "struct A<T, const N: usize = M>(T);\n" ++
                "fn f<const N: usize = a>() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a string literal of several lines keeps its value" {
    const cases = [_]Case{
        .{
            .source = "fn f(){ g(r\"a\\\n" ++
                "   b\", \"c\\\n" ++
                "   d\", b\"e  \n" ++
                "   f\", \"h\n" ++
                "  i\"); }\n",
            .wanted = "fn f() {\n" ++
                "    g(\n" ++
                "        r\"a\\\n" ++
                "   b\",\n" ++
                "        \"c\\\n" ++
                "   d\",\n" ++
                "        b\"e  \n" ++
                "   f\",\n" ++
                "        \"h\n" ++
                "  i\",\n" ++
                "    );\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ m!{a \"b\n" ++
                "   c  \n" ++
                "  d\" e} m!(a \"b\n" ++
                "   c\" d); }\n",
            .wanted = "fn f() {\n" ++
                "    m! {a \"b\n" ++
                "   c  \n" ++
                "  d\" e}\n" ++
                "    m!(a \"b\n" ++
                "   c\" d);\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m { () => { let a = r\"b\\\n" ++
                "   c\"; let d = \"e\\\n" ++
                "   f\"; }; }\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        let a = r\"b\\\n" ++
                "   c\";\n" ++
                "        let d = \"e\\\n" ++
                "   f\";\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ m!{a \"b\\\n" ++
                "   c\\\n" ++
                "  d\",\n" ++
                "  e} }\n",
            .wanted = "fn f() {\n" ++
                "    m! {a \"b\\\n" ++
                "     c\\\n" ++
                "    d\",\n" ++
                "    e}\n" ++
                "}\n",
        },
        .{
            .source = "extern r\"system\" fn  f(){}\n" ++
                "type A=extern r#\"C\"# fn();\n",
            .wanted = "extern \"system\" fn f() {}\n" ++
                "type A = extern \"C\" fn();\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment without words is dropped" {
    const cases = [_]Case{
        .{
            .source = "fn f(){ let a=b//\n" ++
                "; let c=d/**/; e/* */; }\n",
            .wanted = "fn f() {\n" ++
                "    let a = b;\n" ++
                "    let c = d;\n" ++
                "    e;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "text that has no layout of its own stays as written" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m { ($a:ident) => { f( $\"c\" ) }; }\n" ++
                "fn  f( ){}\n",
            .wanted = "macro_rules! m { ($a:ident) => { f( $\"c\" ) }; }\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "macro_rules! m { ($a:ident) => { f( a $ ) }; }\n" ++
                "fn  f( ){}\n",
            .wanted = "macro_rules! m { ($a:ident) => { f( a $ ) }; }\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let a = [4 /* b */ , // c\n" ++
                "        5];\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = [\n" ++
                "        4, /* b */\n" ++
                "        // c\n" ++
                "        5,\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {{ a // b\n" ++
                "    }};\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {{\n" ++
                "        a // b\n" ++
                "    }};\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    m!(a,  b, #[c]);\n" ++
                "    m!{a,  b, #[c]}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    m!(a,  b, #[c]);\n" ++
                "    m! {a,  b, #[c]}\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        #[rustfmt::skip] let a = [\n" ++
                "   1,\n" ++
                "        ];\n" ++
                "        g( );\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "#[rustfmt::skip] let a = [\n" ++
                "   1,\n" ++
                "        ];\n" ++
                "        g();\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        fn g() {\n" ++
            "            a();\n" ++
            "            b();\n" ++
            "        }\n" ++
            "\n" ++
            "        fn f() {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            let a = [\n" ++
            "                1,\n" ++
            "            ];\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a macro call that does not parse in the header of an item leaves its definition formatted" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    ($a:ident) => {\n" ++
                "        pub struct $a {\n" ++
                "            b: Token![=],\n" ++
                "            c:  D,\n" ++
                "        }\n" ++
                "        fn  e(f: G, h: Token![=]) -> Token![,] {\n" ++
                "            i\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    ($a:ident) => {\n" ++
                "        pub struct $a {\n" ++
                "    b: Token![=],\n" ++
                "            c: D,\n" ++
                "        }\n" ++
                "fn e(f: G, h: Token![=]) -> Token![,] {\n" ++
                "            i\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn  a() {}\n" ++
                "        const  B: C = d![e  =>  f];\n" ++
                "        type  G = Token![=];\n" ++
                "        static  H: Token![,] = i;\n" ++
                "        fn  j() {}\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn a() {}\n" ++
                "const B: C = d![e  =>  f];\n" ++
                "type G = Token![=];\n" ++
                "static H: Token![,] = i;\n" ++
                "        fn j() {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        impl A for B {\n" ++
                "            const  C: Token![=] = d;\n" ++
                "            fn  e(&self, f: Token![=]);\n" ++
                "        }\n" ++
                "        trait  G { type  H = Token![=]; }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        impl A for B {\n" ++
                "            const C: Token![=] = d;\n" ++
                "            fn e(&self, f: Token![=]);\n" ++
                "        }\n" ++
                "        trait G {\n" ++
                "            type H = Token![=];\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        const  A: u8 = {\n" ++
                "            let b: Token![=] =  c;\n" ++
                "            d\n" ++
                "        };\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        const A: u8 = {\n" ++
                "    let b: Token![=] = c;\n" ++
                "            d\n" ++
                "        };\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        impl A for Token![=] { fn  b() {} }\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        fn  a() { let b: Token![=] =  c; }\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a delegated item stays as written" {
    const cases = [_]Case{
        .{
            .source = "reuse  a::b;\n" ++
                "fn  f( ){}\n" ++
                "impl A{ reuse  a::{b,c} { self .0 } fn  g( ){} }\n" ++
                "trait B{ #[c]  reuse  d::*; }\n",
            .wanted = "reuse  a::b;\n" ++
                "fn f() {}\n" ++
                "impl A {\n" ++
                "    reuse  a::{b,c} { self .0 }\n" ++
                "    fn g() {}\n" ++
                "}\n" ++
                "trait B {\n" ++
                "    #[c]\n" ++
                "    reuse  d::*;\n" ++
                "}\n",
        },
        .{
            .source = "mod a{ pub  reuse  b::c  as d ;\n" ++
                "reuse  impl A for B ; }\n",
            .wanted = "mod a {\n" ++
                "    pub  reuse  b::c  as d ;\n" ++
                "    reuse  impl A for B ;\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! a{ ()=>{ reuse  b::c { self.0\n" ++
                ".1 } fn  d( ){} } }\n",
            .wanted = "macro_rules! a {\n" ++
                "    () => {\n" ++
                "        reuse  b::c { self.0\n" ++
                "        .1 }\n" ++
                "        fn d() {}\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "impl A{ default  reuse a::b; final  reuse a::{b, c}; default  fn " ++
                "reuse( ){} }\n",
            .wanted = "impl A {\n" ++
                "    default  reuse a::b;\n" ++
                "    final  reuse a::{b, c};\n" ++
                "    default fn reuse() {}\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a match or an if whose head holds a generic list breaks after its brace" {
    const cases = [_]Case{
        .{
            .source = "fn f() { match a::<B>() { _ => {} } }\n" ++
                "fn g() { match a.b::<C>() { c => d, e => f } }\n" ++
                "fn h() { match A::<B>::c { _ => {} } }\n",
            .wanted = "fn f() {\n" ++
                "    match a::<B>() {\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n" ++
                "fn g() {\n" ++
                "    match a.b::<C>() {\n" ++
                "        c => d,\n" ++
                "        e => f,\n" ++
                "    }\n" ++
                "}\n" ++
                "fn h() {\n" ++
                "    match A::<B>::c {\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() { match y as A<B> { _ => {} } }\n" ++
                "fn g() { let x = match a::<B>() { _ => c }; }\n" ++
                "fn h() { if y as A<B> { c } }\n",
            .wanted = "fn f() {\n" ++
                "    match y as A<B> {\n" ++
                "        _ => {}\n" ++
                "    }\n" ++
                "}\n" ++
                "fn g() {\n" ++
                "    let x = match a::<B>() {\n" ++
                "        _ => c,\n" ++
                "    };\n" ++
                "}\n" ++
                "fn h() {\n" ++
                "    if y as A<B> {\n" ++
                "        c\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a range behind a generic list has no space before its dots" {
    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    let x = a::<B>..z;\n" ++
            "    let x = y as A<B>..=z;\n" ++
            "    for a in b as A<B>..c {}\n" ++
            "    &y[b as A<B>..];\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "a generic list of a type loses the colons before it" {
    const cases = [_]Case{
        .{
            .source = "type A = B::<C>;\n" ++
                "type D = b::B::<C>::D;\n" ++
                "type E = Box<dyn Fn::<(B,)>>;\n" ++
                "struct F { b: B::<C> }\n" ++
                "struct G<A: B::<C>>(A);\n",
            .wanted = "type A = B<C>;\n" ++
                "type D = b::B<C>::D;\n" ++
                "type E = Box<dyn Fn<(B,)>>;\n" ++
                "struct F {\n" ++
                "    b: B<C>,\n" ++
                "}\n" ++
                "struct G<A: B<C>>(A);\n",
        },
        .{
            .source = "fn f(a: B::<C>) -> D::<E> {\n" ++
                "    let a: B::<C> = b::<B::<C>>();\n" ++
                "    b as B::<C>\n" ++
                "}\n",
            .wanted = "fn f(a: B<C>) -> D<E> {\n" ++
                "    let a: B<C> = b::<B<C>>();\n" ++
                "    b as B<C>\n" ++
                "}\n",
        },
        .{
            .source = "impl B::<C> {}\n" ++
                "impl A::<B> {}\n" ++
                "impl A for B::<C> {}\n",
            .wanted = "impl B<C> {}\n" ++
                "impl A<B> {}\n" ++
                "impl A for B<C> {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a const block that is not one plain expression breaks its generic list" {
    const cases = [_]Case{
        .{
            .source = "struct A<const B: u8 = { c; d }>;\n" ++
                "struct B<B, const C: u8 = { c; d }> { e: B }\n" ++
                "trait C<const B: u8 = { c; d }> {}\n" ++
                "type D = B<{ c; d }>;\n" ++
                "struct E<const B: u8 = { c }>;\n",
            .wanted = "struct A<\n" ++
                "    const B: u8 = {\n" ++
                "        c;\n" ++
                "        d\n" ++
                "    },\n" ++
                ">;\n" ++
                "struct B<\n" ++
                "    B,\n" ++
                "    const C: u8 = {\n" ++
                "        c;\n" ++
                "        d\n" ++
                "    },\n" ++
                "> {\n" ++
                "    e: B,\n" ++
                "}\n" ++
                "trait C<\n" ++
                "    const B: u8 = {\n" ++
                "        c;\n" ++
                "        d\n" ++
                "    },\n" ++
                ">\n" ++
                "{\n" ++
                "}\n" ++
                "type D = B<\n" ++
                "    {\n" ++
                "        c;\n" ++
                "        d\n" ++
                "    },\n" ++
                ">;\n" ++
                "struct E<const B: u8 = { c }>;\n",
        },
        .{
            .source = "struct A<const B: u8 = { /* a */ c }>;\n" ++
                "struct B<const B: u8 = { c /* a */ }>;\n" ++
                "type C = B<{ /* a */ c }>;\n" ++
                "struct D<const B: u8 = { #![a] c }>;\n",
            .wanted = "struct A<\n" ++
                "    const B: u8 = {\n" ++
                "        /* a */\n" ++
                "        c\n" ++
                "    },\n" ++
                ">;\n" ++
                "struct B<\n" ++
                "    const B: u8 = {\n" ++
                "        c /* a */\n" ++
                "    },\n" ++
                ">;\n" ++
                "type C = B<\n" ++
                "    {\n" ++
                "        /* a */\n" ++
                "        c\n" ++
                "    },\n" ++
                ">;\n" ++
                "struct D<\n" ++
                "    const B: u8 = {\n" ++
                "        #![a]\n" ++
                "        c\n" ++
                "    },\n" ++
                ">;\n",
        },
        .{
            .source = "struct A<const B: u8 = #[a] { c }>;\n" ++
                "struct B<const B: u8 = #[a] 1>;\n" ++
                "struct C<const B: u8 = unsafe { c }>;\n" ++
                "struct D<const B: u8 = unsafe { c; d }>;\n",
            .wanted = "struct A<\n" ++
                "    const B: u8 = #[a]\n" ++
                "    {\n" ++
                "        c\n" ++
                "    },\n" ++
                ">;\n" ++
                "struct B<\n" ++
                "    const B: u8 = #[a]\n" ++
                "    1,\n" ++
                ">;\n" ++
                "struct C<const B: u8 = unsafe { c }>;\n" ++
                "struct D<\n" ++
                "    const B: u8 = unsafe {\n" ++
                "        c;\n" ++
                "        d\n" ++
                "    },\n" ++
                ">;\n",
        },
    };

    return expect_layouts(&cases);
}

test "a brace macro in the generic list of a cast stays on the line" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    let x = A { a: y as A<B! {a}> };\n" ++
                "    if y as A<B! {a},> {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let x = A { a: y as A<B! {a}> };\n" ++
                "    if y as A<B! {a}> {}\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment behind a return type keeps the brace on its line" {
    const cases = [_]Case{
        .{
            .source = "impl A {\n" ++
                "    fn f(&self, s: &str) -> fmt::Result\n" ++
                "/* c */\n" ++
                " {\n" ++
                "        a\n" ++
                "    }\n" ++
                "\n" ++
                "    fn g(&self) -> Key\n" ++
                "    // d\n" ++
                "    {\n" ++
                "        a.b.c()\n" ++
                "    }\n" ++
                "\n" ++
                "    fn h(&self) -> Key /* e\n" ++
                "     * f\n" ++
                "     */\n" ++
                "    { a }\n" ++
                "}\n" ++
                "\n" ++
                "fn i(s: &str) -> fmt::Result\n" ++
                "/* c */\n" ++
                "{\n" ++
                "    a + b; c\n" ++
                "}\n",
            .wanted = "impl A {\n" ++
                "    fn f(&self, s: &str) -> fmt::Result\n" ++
                "/* c */ {\n" ++
                "        a\n" ++
                "    }\n" ++
                "\n" ++
                "    fn g(&self) -> Key\n" ++
                "// d\n" ++
                "    {\n" ++
                "        a.b.c()\n" ++
                "    }\n" ++
                "\n" ++
                "    fn h(&self) -> Key /* e\n" ++
                "     * f\n" ++
                "     */ {\n" ++
                "        a\n" ++
                "    }\n" ++
                "}\n" ++
                "\n" ++
                "fn i(s: &str) -> fmt::Result\n" ++
                "/* c */\n" ++
                "{\n" ++
                "    a + b;\n" ++
                "    c\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "the bars behind a closure binder stand tight" {
    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    let g = for<'a> |x: &'a u8| -> u8 { 1 };\n" ++
            "    b(for<'a> |x| 1);\n" ++
            "    for<'a> |x, y| 1;\n" ++
            "    for<'a> |x| 1\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "a string behind a minus sign keeps its line break" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match x { " ++
                "-\"qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq" ++
                "qqqqqqqqqqqqqqqqqqqqqq\\\n" ++
                "   r\" => y, }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match x {\n" ++
                "        -\"qqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqqq" ++
                "qqqqqqqqqqqqqqqqqqqqqqqqqqqqqq\\\n" ++
                "   r\" => y,\n" ++
                "    }\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a sign joined to an equals sign is split from it" {
    const cases = [_]Case{
        .{
            .source = "fn f(){ let a:dyn B+=c; let d:impl E+=g; }\n",
            .wanted = "fn f() {\n" ++
                "    let a: dyn B = c;\n" ++
                "    let d: impl E = g;\n" ++
                "}\n",
        },
        .{
            .source = "type A:B+=C; impl D{ type E:F+=G; const H:dyn I+=j; } trait K{ type " ++
                "L:M+=N; }\n",
            .wanted = "type A: B = C;\n" ++
                "impl D {\n" ++
                "    type E: F = G;\n" ++
                "    const H: dyn I = j;\n" ++
                "}\n" ++
                "trait K {\n" ++
                "    type L: M = N;\n" ++
                "}\n",
        },
        .{
            .source = "struct A<T:B+=C>(T); static D:dyn E+=f;\n",
            .wanted = "struct A<T: B = C>(T);\n" ++
                "static D: dyn E = f;\n",
        },
        .{
            .source = "fn f(){ let a:impl B+use<>=c; let d:impl E+use<'a,T>=g; let " ++
                "h:I<J<K>>=l; }\n",
            .wanted = "fn f() {\n" ++
                "    let a: impl B + use<> = c;\n" ++
                "    let d: impl E + use<'a, T> = g;\n" ++
                "    let h: I<J<K>> = l;\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! a{ ($b:ty)=>{ let c:D<$b>=e; let g:impl H+use<$b>=i; } }\n",
            .wanted = "macro_rules! a {\n" ++
                "    ($b:ty) => {\n" ++
                "        let c: D<$b> = e;\n" ++
                "        let g: impl H + use<$b> = i;\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment that rustfmt drops stays in place" {
    const kept = [_][]const u8{
        "struct A<const B: u8 = /* a */ { c }>;\n" ++
            "type D = E /* f */ ::<G>;\n",
        "pub /* c */ fn f() {}\n",
        "impl /* a */ T for /* b */ S {}\n",
        "trait /* c */ U {}\n",
        "type C = /* c */ u8;\n",
        "use /* c */ a::b;\n",
        "use a::{b /* c */ ::d, e};\n",
        "pub(crate /* c */) mod a;\n",
        "mod a /* c */ {}\n",
        "extern /* c */ \"C\" {}\n",
        "# /* c */ [derive(A)]\n" ++
            "struct S;\n",
        "m! /* c */ (a);\n",
        "macro_rules! m /* c */ {\n" ++
            "    () => {};\n" ++
            "}\n",
    };

    return expect_kept(&kept);
}

test "a word that rustfmt drops is printed" {
    const cases = [_]Case{
        .{
            .source = "enum A { pub B, pub(crate)  C(u8), }\n",
            .wanted = "enum A {\n" ++
                "    pub B,\n" ++
                "    pub(crate) C(u8),\n" ++
                "}\n",
        },
        .{ .source = "unsafe  mod a;\n", .wanted = "unsafe mod a;\n" },
        .{
            .source = "fn f(){ async use{ a }; gen use{ yield  a; }; async use{ ; b }; }\n",
            .wanted = "fn f() {\n" ++
                "    async use { a };\n" ++
                "    gen use {\n" ++
                "        yield a;\n" ++
                "    };\n" ++
                "    async use { b };\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ a . b::<C  = D, E, F:  G>( ).h( ); }\n",
            .wanted = "fn f() {\n" ++
                "    a.b::<C = D, E, F: G>().h();\n" ++
                "}\n",
        },
        .{ .source = "extern  \"\\x43\" fn  f(){}\n", .wanted = "extern \"\\x43\" fn f() {}\n" },
        .{
            .source = "fn f(){ ||{ #![a]  b }; }\n",
            .wanted = "fn f() {\n" ++
                "    || {\n" ++
                "        #![a]\n" ++
                "        b\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f(){ let a:B<impl C+use<D>>=e; }\n",
            .wanted = "fn f() {\n" ++
                "    let a: B<impl C + use<D>> = e;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a skipped module declaration in a block is kept" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    mod   a;\n" ++
                "  g( );\n" ++
                "    #[rustfmt::skip] mod   b;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    #[rustfmt::skip]\n" ++
                "    mod   a;\n" ++
                "    g();\n" ++
                "    #[rustfmt::skip] mod   b;\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn  f ( ) {}\n" ++
                "        \n" ++
                "        #[rustfmt::skip]\n" ++
                "        mod  a;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        fn f() {}\n" ++
                "\n" ++
                "        #[rustfmt::skip]\n" ++
                "        mod  a;\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "the former place of const in an impl header is printed" {
    const cases = [_]Case{
        .{
            .source = "impl  const A for B { fn f( ){} }\n",
            .wanted = "impl const A for B {\n" ++
                "    fn f() {}\n" ++
                "}\n",
        },
        .{
            .source = "impl<T: [const]  A> const  A for B<T> where T: C { fn f( ){} }\n",
            .wanted = "impl<T: [const] A> const A for B<T>\n" ++
                "where\n" ++
                "    T: C,\n" ++
                "{\n" ++
                "    fn f() {}\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a lifetime predicate without bounds keeps its colon" {
    const cases = [_]Case{
        .{
            .source = "fn  f() where 'a: , 'b: 'c {}\n",
            .wanted = "fn f()\n" ++
                "where\n" ++
                "    'a:,\n" ++
                "    'b: 'c,\n" ++
                "{\n" ++
                "}\n",
        },
        .{
            .source = "struct A<'a> where 'a: ;\n",
            .wanted = "struct A<'a>\n" ++
                "where\n" ++
                "    'a:;\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment that rustfmt drops keeps the statement as written" {
    const cases = [_]Case{
        .{
            .source = "use a /* b */ ::c;\n" ++
                "use  d;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "use a /* b */ ::c;\n" ++
                "use d;\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "type A = B<C</* d */> = E>;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "type A = B<C</* d */> = E>;\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "pub use a::{b /* c */ ::d, e} ; // f\n" ++
                "use  g;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "pub use a::{b /* c */ ::d, e}; // f\n" ++
                "use g;\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "m!({\n" ++
                "  a: b,\n" ++
                "}) // c\n" ++
                ";\n" ++
                "#[macro_use]\n" ++
                "mod  d\n" ++
                "// e\n" ++
                ";\n" ++
                "fn  z ( ) {}\n",
            .wanted = "m!({\n" ++
                "  a: b,\n" ++
                "}) // c\n" ++
                ";\n" ++
                "#[macro_use]\n" ++
                "mod  d\n" ++
                "// e\n" ++
                ";\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "impl<T> A for T where B(..\n" ++
                "// c\n" ++
                "): D {}\n" ++
                "fn  z ( ) {}\n",
            .wanted = "impl<T> A for T where B(..\n" ++
                "// c\n" ++
                "): D {}\n" ++
                "fn z() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "the text of a frontmatter is copied" {
    const cases = [_]Case{
        .{
            .source = "#!/usr/bin/env cargo\n" ++
                "---\n" ++
                "a = 'https://b.c' # d\n" ++
                "e = \"\"\"  \n" ++
                "\"\"\"\n" ++
                "---\n" ++
                "\n" ++
                "\n" ++
                "\n" ++
                "fn  f( ){}\n",
            .wanted = "#!/usr/bin/env cargo\n" ++
                "---\n" ++
                "a = 'https://b.c' # d\n" ++
                "e = \"\"\"  \n" ++
                "\"\"\"\n" ++
                "---\n" ++
                "\n" ++
                "\n" ++
                "\n" ++
                "fn f() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a macro call over lines that does not parse keeps its columns in a definition" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        struct  A;\n" ++
                "        impl B for C {\n" ++
                "            fn  d(e: t![=\n" ++
                "        > ], f: g) {}\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        struct A;\n" ++
                "        impl B for C {\n" ++
                "            fn d(\n" ++
                "                e: t![=\n" ++
                "        > ],\n" ++
                "                f: g,\n" ++
                "            ) {\n" ++
                "            }\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern \"C\" {\n" ++
                "            type  A;\n" ++
                "            static  B: Token![=];\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern \"C\" {\n" ++
                "            type A;\n" ++
                "    static B: Token![=];\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a foreign static with a value stays as written" {
    const cases = [_]Case{
        .{
            .source = "extern \"C\" { static  a: B = c; static  d: E; }\n",
            .wanted = "extern \"C\" {\n" ++
                "    static  a: B = c;\n" ++
                "    static d: E;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a macro call in an extern block keeps its semicolon" {
    const cases = [_]Case{
        .{
            .source = "extern \"C\" { m!(a:\n" ++
                "  b\n" ++
                "); fn  f( ); }\n",
            .wanted = "extern \"C\" {\n" ++
                "    m!(a:\n" ++
                "      b\n" ++
                "    );\n" ++
                "    fn f();\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a line comment that rustfmt puts code behind keeps the statement as written" {
    const cases = [_]Case{
        .{
            .source = "use a::{ /* b */ // c\n" ++
                "d, e};\n" ++
                "use  f;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "use a::{ /* b */ // c\n" ++
                "d, e};\n" ++
                "use f;\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "trait A = B /* c */ // d\n" ++
                " + E;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "trait A = B /* c */ // d\n" ++
                " + E;\n" ++
                "fn z() {}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    m!( /* a */ // b\n" ++
                "c, d);\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    m!( /* a */ // b\n" ++
                "c, d);\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m { () => { 1 };  /* a\n" ++
                " b */ // c\n" ++
                "(d) => ( 2 ) }\n" ++
                "fn  z ( ) {}\n",
            .wanted = "macro_rules! m { () => { 1 };  /* a\n" ++
                " b */ // c\n" ++
                "(d) => ( 2 ) }\n" ++
                "fn z() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a kept header with a function type takes no comma" {
    const cases = [_]Case{
        .{
            .source = "impl<T> A for T where fn(a // b\n" ++
                "// c\n" ++
                ": A): B {}\n" ++
                "fn  z ( ) {}\n",
            .wanted = "impl<T> A for T where fn(a // b\n" ++
                "// c\n" ++
                ": A): B {}\n" ++
                "fn z() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a path, a struct base and a lazy static that rustfmt changes keep their meaning" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    a::Fn::(b)  -> C > ( );\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    a::Fn::(b) -> C > ();\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    A { b, ..  ..c  };\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    A { b, .. ..c };\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    let a = &  1. ..2.;\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    let a = &1. ..2.;\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    f::<&mut  A, dyn  B + 'a>  !  ( );\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    f::<&mut  A, dyn  B + 'a>!();\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    lazy_static! { static   A: u8 = 1; }\n" ++
                "  g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    lazy_static! { static   A: u8 = 1; }\n" ++
                "    g();\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a word that rustfmt drops from a function type or a const block is printed" {
    const cases = [_]Case{
        .{
            .source = "type A = gen  fn(b: C);\n" ++
                "pub  const { d }\n" ++
                "pub  extern \"C\" { fn  e( ); }\n",
            .wanted = "type A = gen fn(b: C);\n" ++
                "pub const { d }\n" ++
                "pub extern \"C\" {\n" ++
                "    fn e();\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "an item whose layout does not parse stays as written beside the others" {
    const cases = [_]Case{
        .{
            .source = "fn  a( ) {}\n" ++
                "\n" ++
                "\n" ++
                "\n" ++
                "// b\n" ++
                "type C = ~const  D; // e\n" ++
                "\n" ++
                "\n" ++
                "fn  f ( ) {}\n",
            .wanted = "fn a() {}\n" ++
                "\n" ++
                "\n" ++
                "\n" ++
                "// b\n" ++
                "type C = ~const  D; // e\n" ++
                "\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "mod a { type B = (~const  C, D); fn  e( ){} }\n" ++
                "use  g;\n" ++
                "use  f;\n",
            .wanted = "mod a { type B = (~const  C, D); fn  e( ){} }\n" ++
                "use f;\n" ++
                "use g;\n",
        },
    };

    return expect_layouts(&cases);
}

test "a braced vec before another statement keeps its braces" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    vec! { a, }\n" ++
                "  b( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    vec! { a, }\n" ++
                "    b();\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a derive of one name with a line comment closes on a line of its own" {
    const cases = [_]Case{
        .{
            .source = "#[derive(A // b\n" ++
                ")] struct C;\n" ++
                "fn  z ( ) {}\n",
            .wanted = "#[derive(\n" ++
                "    A, // b\n" ++
                ")]\n" ++
                "struct C;\n" ++
                "fn z() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment before the bounds of an associated type keeps the item as written" {
    const cases = [_]Case{
        .{
            .source = "trait A { type B<T: C> /* d */ : E<T> + F where T: G; type  H: I = J; }\n",
            .wanted = "trait A {\n" ++
                "    type B<T: C> /* d */ : E<T> + F where T: G;\n" ++
                "    type H: I = J;\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a string literal that rustfmt changes keeps its value" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "  m!{ a,\n" ++
                " \"b\n" ++
                "   c\", d }\n" ++
                " g( );\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    m! { a,\n" ++
                "    \"b\n" ++
                "   c\", d }\n" ++
                "    g();\n" ++
                "}\n",
        },
        .{
            .source = "m!{ r\"a\\\n" ++
                "   b\", c }\n",
            .wanted = "m! { r\"a\\\n" ++
                "   b\", c }\n",
        },
        .{
            .source = "fn f() {\n" ++
                "  m!{ a \"b  \n" ++
                "   c\\\\\n" ++
                "  d\" }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    m! { a \"b  \n" ++
                "   c\\\\\n" ++
                "  d\" }\n" ++
                "}\n",
        },
        .{
            .source = "extern r\"a\\b\" fn  f() {}\n" ++
                "extern r#\"a\"b\"# fn  g() {}\n",
            .wanted = "extern r\"a\\b\" fn f() {}\n" ++
                "extern r#\"a\"b\"# fn g() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a rule whose names would change stays as written" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m { ($a:ident) => { f( $a/* c */b ) }; }\n" ++
                "fn  f( ){}\n",
            .wanted = "macro_rules! m { ($a:ident) => { f( $a/* c */b ) }; }\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "macro_rules! m { ($a:ident) => { f( $b\"c\" ) }; }\n" ++
                "fn  f( ){}\n",
            .wanted = "macro_rules! m { ($a:ident) => { f( $b\"c\" ) }; }\n" ++
                "fn f() {}\n",
        },
        .{
            .source = "macro_rules! m { ($a:ident) => { f( $+a ) }; }\n" ++
                "fn  f( ){}\n",
            .wanted = "macro_rules! m { ($a:ident) => { f( $+a ) }; }\n" ++
                "fn f() {}\n",
        },
    };

    return expect_layouts(&cases);
}

test "text that rustfmt would lose or break is kept" {
    const cases = [_]Case{
        .{
            .source = "fn f() {\n" ++
                "    match a {\n" ++
                "        b => c /* d */ ,\n" ++
                "        e => f,\n" ++
                "    }\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    match a {\n" ++
                "        b => c, /* d */\n" ++
                "        e => f,\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    a(b\n" ++
                "/* c */\n" ++
                ", d);\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    a(b /* c */, d);\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn f() {\n" ++
            "    let v = vec!(0; 10 a);\n" ++
            "}\n",
        "use a::{::b};\n",
        "const A /* c */ : u8 = 1;\n",
        "type A<T: B += /* c */ C> = D;\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "a layout that a second pass would change settles in one pass" {
    const cases = [_]Case{
        .{
            .source = "use b::c;\n" ++
                "use a /* c */ ;\n",
            .wanted = "use a; /* c */\n" ++
                "use b::c;\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern crate b\n" ++
                "        /* c */\n" ++
                "        ;\n" ++
                "        extern crate a;\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        extern crate a;\n" ++
                "        extern crate b\n" ++
                "        /* c */\n" ++
                "        ;\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    g(); /* c */ ;\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    g(); /* c */\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "a comment of several lines in a macro transcriber keeps its column" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        type F = fn( // b\n" ++
                "// c\n" ++
                ");\n" ++
                "        fn f() -> A /* b\n" ++
                " c */ ;\n" ++
                "        fn g() -> A\n" ++
                "        /* b\n" ++
                "         * c */\n" ++
                "        {}\n" ++
                "        macro /* b\n" ++
                " c */ n($a:ident) { $a }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        type F = fn(\n" ++
                "            // b\n" ++
                "            // c\n" ++
                "        );\n" ++
                "        fn f() -> A /* b\n" ++
                "        c */;\n" ++
                "        fn g() -> A\n" ++
                "        /* b\n" ++
                "         * c */ {\n" ++
                "        }\n" ++
                "        macro /* b\n" ++
                "        c */ n($a:ident) {\n" ++
                "            $a\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    return expect_layouts(&cases);
}

test "skipped code in a macro transcriber keeps its columns" {
    const cases = [_]Case{
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "\n" ++
                "        #[rustfmt::skip]\n" ++
                "        const A: [u8; 2] = [\n" ++
                "            1,\n" ++
                "            2,\n" ++
                "        ];\n" ++
                "\n" ++
                "\n" ++
                "        #[a]\n" ++
                "        #[rustfmt::skip]\n" ++
                "        const B: [u8; 2] = [\n" ++
                "            1,\n" ++
                "            2,\n" ++
                "        ];\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "#[rustfmt::skip]\n" ++
                "        const A: [u8; 2] = [\n" ++
                "            1,\n" ++
                "            2,\n" ++
                "        ];\n" ++
                "\n" ++
                "#[a]\n" ++
                "        #[rustfmt::skip]\n" ++
                "        const B: [u8; 2] = [\n" ++
                "            1,\n" ++
                "            2,\n" ++
                "        ];\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        impl A {\n" ++
                "            fn g() {\n" ++
                "                a();\n" ++
                "            }\n" ++
                "\n" ++
                "            #[a]\n" ++
                "            #[rustfmt::skip]\n" ++
                "            #[b]\n" ++
                "            fn f() {\n" ++
                "                let a = [\n" ++
                "     1,   \n" ++
                "    2,\n" ++
                " 3,\n" ++
                "                ];\n" ++
                "            }\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        impl A {\n" ++
                "            fn g() {\n" ++
                "                a();\n" ++
                "            }\n" ++
                "\n" ++
                "            #[a]\n" ++
                "            #[rustfmt::skip]\n" ++
                "            #[b]\n" ++
                "            fn f() {\n" ++
                "                       let a = [\n" ++
                "            1,\n" ++
                "           2,\n" ++
                "        3,\n" ++
                "                       ];\n" ++
                "                   }\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        macro_rules! n {\n" ++
                "            () => {\n" ++
                "                fn f() {\n" ++
                "                    b();\n" ++
                "                    #[rustfmt::skip]\n" ++
                "                    let a = [\n" ++
                "                        1,\n" ++
                "   2,\n" ++
                "                    ];\n" ++
                "                    c(|| {\n" ++
                "                        #[rustfmt::skip]\n" ++
                "                        let a = [\n" ++
                "                            1,\n" ++
                "                        ];\n" ++
                "                    });\n" ++
                "                }\n" ++
                "            };\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
            .wanted = "macro_rules! m {\n" ++
                "    () => {\n" ++
                "        macro_rules! n {\n" ++
                "            () => {\n" ++
                "                fn f() {\n" ++
                "                    b();\n" ++
                "                    #[rustfmt::skip]\n" ++
                "                         let a = [\n" ++
                "                             1,\n" ++
                "        2,\n" ++
                "                         ];\n" ++
                "                    c(|| {\n" ++
                "                        #[rustfmt::skip]\n" ++
                "                        let a = [\n" ++
                "                            1,\n" ++
                "                        ];\n" ++
                "                    });\n" ++
                "                }\n" ++
                "            };\n" ++
                "        }\n" ++
                "    };\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        fn f() {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            let  a = [\n" ++
            "                1,0,\n" ++
            "                0,1,\n" ++
            "            ];\n" ++
            "            let b = #[rustfmt::skip] [\n" ++
            "                1,0,\n" ++
            "              0,1,\n" ++
            "            ];\n" ++
            "            match x {\n" ++
            "                #[rustfmt::skip]\n" ++
            "                1  =>  {\n" ++
            "                    a;\n" ++
            "                  b;\n" ++
            "                }\n" ++
            "                _ => {}\n" ++
            "            }\n" ++
            "        }\n" ++
            "        struct S {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            a:  (u8,\n" ++
            "                u8),\n" ++
            "        }\n" ++
            "        enum E {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            A  { a: u8,\n" ++
            "                b: u8 },\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! outer {\n" ++
            "    () => {\n" ++
            "        macro_rules! inner {\n" ++
            "            ($a:expr) => {\n" ++
            "                $a = 1 +\n" ++
            "                    2 => 3\n" ++
            "            };\n" ++
            "        }\n" ++
            "    };\n" ++
            "    ($b:ident) => {\n" ++
            "        fn $b() {\n" ++
            "            #[rustfmt::skip]\n" ++
            "            let  a = [\n" ++
            "                1,0,\n" ++
            "              0,1,\n" ++
            "            ];\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! outer {\n" ++
            "    () => {\n" ++
            "        macro_rules! inner {\n" ++
            "            ($a:expr) => {\n" ++
            "                fn f() {\n" ++
            "                    #[rustfmt::skip]\n" ++
            "                    let  a = [\n" ++
            "                        1,0,\n" ++
            "                      0,1,\n" ++
            "                    ];\n" ++
            "                    let b = #[rustfmt::skip] [\n" ++
            "                        1,0,\n" ++
            "                      0,1,\n" ++
            "                    ];\n" ++
            "                }\n" ++
            "            };\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
        "macro_rules! m {\n" ++
            "    () => {\n" ++
            "        impl A {\n" ++
            "            fn g() {\n" ++
            "                a();\n" ++
            "            }\n" ++
            "\n" ++
            "            fn f() {\n" ++
            "                b();\n" ++
            "                #[rustfmt::skip]\n" ++
            "                let a = [\n" ++
            "                    1,\n" ++
            "                ];\n" ++
            "            }\n" ++
            "        }\n" ++
            "    };\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "an attribute that rustfmt drops or doubles is printed once" {
    const cases = [_]Case{
        .{
            .source = "trait T { #![qq] }\n",
            .wanted = "trait T {\n" ++
                "    #![qq]\n" ++
                "}\n",
        },
        .{
            .source = "impl T { #![qq] }\n",
            .wanted = "impl T {\n" ++
                "    #![qq]\n" ++
                "}\n",
        },
        .{
            .source = "extern \"C\" { #![qq] }\n",
            .wanted = "extern \"C\" {\n" ++
                "    #![qq]\n" ++
                "}\n",
        },
        .{
            .source = "fn main() {\n" ++
                "    let x = || { #![qq] a };\n" ++
                "}\n",
            .wanted = "fn main() {\n" ++
                "    let x = || {\n" ++
                "        #![qq]\n" ++
                "        a\n" ++
                "    };\n" ++
                "}\n",
        },
        .{
            .source = "#[a = #[b] \"c\"] struct S;\n",
            .wanted = "#[a = #[b] \"c\"]\n" ++
                "struct S;\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if /* a */ #[b] c {}\n" ++
                "    while /* a */ #[b] c {}\n" ++
                "    match /* a */ #[b] c {}\n" ++
                "    for a in /* a */ #[b] c {}\n" ++
                "    if /* a */ c {}\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if\n" ++
                "    /* a */\n" ++
                "    #[b]\n" ++
                "    c\n" ++
                "    {}\n" ++
                "    while\n" ++
                "    /* a */\n" ++
                "    #[b]\n" ++
                "    c\n" ++
                "    {}\n" ++
                "    match /* a */ #[b] c {}\n" ++
                "    for a in /* a */\n" ++
                "        #[b]\n" ++
                "        c\n" ++
                "    {}\n" ++
                "    if\n" ++
                "    /* a */\n" ++
                "    c {}\n" ++
                "}\n",
        },
        .{
            .source = "fn f() {\n" ++
                "    if #[a] let b = c {}\n" ++
                "    a((#[b] (c)));\n" ++
                "    a(|| #[b] { c });\n" ++
                "    a(|| { #![b] c });\n" ++
                "    a(|c| { #![b] c.d().e() });\n" ++
                "}\n",
            .wanted = "fn f() {\n" ++
                "    if #[a]\n" ++
                "    let b = c\n" ++
                "    {}\n" ++
                "    a((#[b]\n" ++
                "    (c)));\n" ++
                "    a(|| #[b]\n" ++
                "    {\n" ++
                "        c\n" ++
                "    });\n" ++
                "    a(|| {\n" ++
                "        #![b]\n" ++
                "        c\n" ++
                "    });\n" ++
                "    a(|c| {\n" ++
                "        #![b]\n" ++
                "        c.d().e()\n" ++
                "    });\n" ++
                "}\n",
        },
    };

    const kept = [_][]const u8{
        "fn main() {\n" ++
            "    match x { #![qq] }\n" ++
            "}\n",
    };

    try expect_layouts(&cases);
    try expect_kept(&kept);
}

test "code with an attribute that has no target is refused" {
    var runner: Runner = try .init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const found = runner.format("fn f() {\n    a.b(#[c]);\n}\n");

    try std.testing.expectError(error.SourceInvalid, found);
}

test "a body holds more macro calls than the formatter keeps parsed at once" {
    try expect_repeated(5_000, &.{
        .source = .{ .head = "fn  f() {\n", .item = "m!( a);\n", .tail = "}\n" },
        .wanted = .{ .head = "fn f() {\n", .item = "    m!(a);\n", .tail = "}\n" },
    });
}

test "an awaited loop keeps the word behind its keyword" {
    const head = "async fn a() {\n    for await b in ";
    const narrow: [79]u8 = @splat('d');
    const wide: [80]u8 = @splat('d');

    try expect_layouts(&.{
        .{
            .source =
            \\async fn a() { for await b in c { d(); } }
            \\
            ,
            .wanted =
            \\async fn a() {
            \\    for await b in c {
            \\        d();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\async fn a() { 'b: for   await (c, d)   in e() { f; } }
            \\
            ,
            .wanted =
            \\async fn a() {
            \\    'b: for await (c, d) in e() {
            \\        f;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\async fn a() { for /* b */ await /* c */ d in e {} }
            \\
            ,
            .wanted =
            \\async fn a() {
            \\    for /* b */ await
            \\    /* c */
            \\    d in e {}
            \\}
            \\
            ,
        },
        .{
            .source =
            \\async fn a() { for // b
            \\await c in d {} }
            \\
            ,
            .wanted =
            \\async fn a() {
            \\    for // b
            \\    await c in d {}
            \\}
            \\
            ,
        },
        .{
            .source = "async fn a() { for await b in " ++ narrow ++ " { c(); } }\n",
            .wanted = head ++ narrow ++ " {\n        c();\n    }\n}\n",
        },
        .{
            .source = "async fn a() { for await b in " ++ wide ++ " { c(); } }\n",
            .wanted = head ++ wide ++ "\n    {\n        c();\n    }\n}\n",
        },
    });
}

test "a call nested too deep for its budget stays as written" {
    const depth: u32 = 24;
    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 12);
    defer source.deinit(gpa);

    try source.push("fn f() {\n    ");

    for (0..depth) |_| try source.push("value.method(");

    try source.push("argument");

    for (0..depth) |_| try source.push(")");

    try source.push(";\n}\n");

    const text = source.const_slice();

    try std.testing.expectEqualStrings(text, try runner.format(text));
}

test "a file settles in one pass at any line width and indentation" {
    const source =
        \\#[derive(Clone)] #[derive(Copy)]
        \\pub struct A<T> where T: B { a: u8, #[b(c)] d: Vec<T>, e: fn(u8, u8) -> u8 }
        \\pub(crate) enum C { D(u8, u16), E { f: u8, g: u16 }, H = 1 }
        \\use a::{c, b, d::{self, e}};
        \\macro_rules! m { ($a:expr) => { g( $a ) }; ($($a:ident),*) => { $(fn $a() { h() })* }; }
        \\impl<'a, T: for<'b> Fn(&'b u8) -> U + 'a, U> A<T> for C<U> where T: B, U: D<E> {
        \\ const A: u8 = 1; type B = C<D>; #[rustfmt::skip] fn  s( ) {}
        \\ fn f(&self, mut b: u8, c: impl FnMut(a: u8, &b: &u8) -> u8) -> Result<u8, E> { // note
        \\ let c = self.a.method_one(b).method_two(|x| { x + 1 }).method_three("text").method()?;
        \\ let Some(d) = c else { return Err(e.into()) }; let (e, f, ..) = &mut g[1..=2];
        \\ for i in 0..10 { while a && b || !c { break 'a d; } } /* inner */
        \\ if let Some(x) = y { a } else if z { b } else { c };
        \\ let h = A { b: 1, c, ..d }; let i = vec![1, 2, 3]; let j = [[0; 3]; 4];
        \\ match c { 1 | 2 if b => vec![1,2, 3], A { b, .. } => { m!(c) } _ => return m!(c+1), } } }
        \\
    ;

    const widths = [_]u32{ 1, 2, 5, 9, 12, 16, 24, 33, 50, 72, 100, std.math.maxInt(u32) };
    const indents = [_]u32{ 1, 2, 4, 8, 16, std.math.maxInt(u32) };
    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    var first: Buffer = try .init(gpa, 1 << 16);
    defer first.deinit(gpa);

    for (widths) |line_width| {
        for (indents) |indent_width| {
            for ([_]bool{ false, true }) |tabs| {
                runner.held.options = .{
                    .indent_width = indent_width,
                    .line_width = line_width,
                    .tabs = tabs,
                };

                first.clear();

                try first.push(try runner.format(source));

                const text = first.const_slice();

                try std.testing.expectEqualStrings(text, try runner.format(text));
            }
        }
    }
}

test "a macro call longer than the parser of macro texts holds stays as written" {
    try expect_repeated(20_000, &.{
        .source = .{
            .head = "fn  f() {\n    let v = vec![",
            .item = "a,",
            .tail = "];\n  g( );\n}\n",
        },
        .wanted = .{
            .head = "fn f() {\n    let v = vec![",
            .item = "a,",
            .tail = "];\n    g();\n}\n",
        },
    });
}

test "a digest tells a lost word, sign, literal or comment from a new layout" {
    const layouts = [_]Case{
        .{ .source = "fn f(a:u8,)->(){}", .wanted = "fn f(a: u8) {}" },
        .{ .source = "#[derive(A)] #[derive(B)] mod c;", .wanted = "#[derive(A, B)]\nmod c;" },
        .{ .source = "use a::{c, b, b};", .wanted = "use a::{b, c};" },
        .{ .source = "extern fn f();", .wanted = "extern \"C\" fn f();" },
        .{ .source = "fn f() { a.0 .1 }", .wanted = "fn f() {\n    a.0.1\n}" },
        .{ .source = "/* a\n      b */", .wanted = "/* a\n b */" },
        .{ .source = "// a\u{a0}\nfn f() {}", .wanted = "// a\nfn f() {}" },
    };

    const losses = [_]Case{
        .{ .source = "fn f(mut a: u8) {}", .wanted = "fn f(a: u8) {}" },
        .{ .source = "fn f() { let a = b; }", .wanted = "fn f() { let a; }" },
        .{ .source = "fn f() { &&a }", .wanted = "fn f() { &a }" },
        .{ .source = "fn f() { 1.5 }", .wanted = "fn f() { 1.6 }" },
        .{ .source = "fn f() { \"a\" }", .wanted = "fn f() { \"b\" }" },
        .{ .source = "fn f() {} // a", .wanted = "fn f() {}" },
        .{ .source = "use a::b; use c;", .wanted = "use a::b; mod c;" },
    };

    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    for (&layouts) |*case| {
        try std.testing.expectEqual(digest(&runner, case.source), digest(&runner, case.wanted));
    }

    for (&losses) |*case| {
        const source = digest(&runner, case.source);

        try std.testing.expect(source != digest(&runner, case.wanted));
    }
}

test "a list of any kind formats in time linear in its length" {
    const kinds = [_]Repeated{
        .{ .head = "fn f() { let v = [", .item = "(0, 1), ", .tail = "]; }\n" },
        .{ .head = "fn f() { let v = vec![", .item = "[0, 1], ", .tail = "]; }\n" },
        .{ .head = "fn f() { let v = [", .item = "element, // note\n", .tail = "]; }\n" },
        .{ .head = "fn f() { let v = (", .item = "element, ", .tail = "); }\n" },
        .{ .head = "fn f() { g(", .item = "argument, ", .tail = "); }\n" },
        .{ .head = "fn f() { a", .item = ".method()", .tail = "; }\n" },
        .{ .head = "fn f() { let v = a", .item = " + element", .tail = "; }\n" },
        .{ .head = "fn f() { ", .item = "let a = 1; ", .tail = "}\n" },
        .{ .head = "fn f() { match x { ", .item = "1 => a, ", .tail = "} }\n" },
        .{ .head = "macro_rules! m { ", .item = "(a) => { b }; ", .tail = "}\n" },
        .{ .head = "macro_rules! m { (a) => { ", .item = "f($a); ", .tail = "} }\n" },
        .{ .head = "use a::{", .item = "b, ", .tail = "};\n" },
        .{ .head = "", .item = "#[a(b)] ", .tail = "fn f() {}\n" },
        .{
            .head = "#![rustfmt::skip::attributes(a)]\n",
            .item = "#[a(b)] ",
            .tail = "fn f() {}\n",
        },
        .{ .head = "fn f() { ", .item = "m!(a); ", .tail = "}\n" },
    };

    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 16);
    defer source.deinit(gpa);

    for (&kinds) |*kind| try std.testing.expect(try grows_linearly(kind, &runner, &source));
}

test "a sequence of characters is as wide as the terminal shows it" {
    const cases = [_]WidthCase{
        .{ .columns = 1, .text = "\u{26a0}" },
        .{ .columns = 2, .text = "\u{26a0}\u{fe0f}" },
        .{ .columns = 1, .text = "\u{2713}\u{fe0f}" },
        .{ .columns = 1, .text = "\u{2764}\u{fe0e}" },
        .{ .columns = 1, .text = "\u{231a}\u{fe0e}" },
        .{ .columns = 2, .text = "\u{1f468}\u{200d}\u{1f469}\u{200d}\u{1f467}" },
        .{ .columns = 2, .text = "\u{1f3f3}\u{fe0f}\u{200d}\u{1f308}" },
        .{ .columns = 2, .text = "\u{1f44d}\u{1f3fd}" },
        .{ .columns = 4, .text = "\u{1f600}\u{1f3fd}" },
        .{ .columns = 2, .text = "1\u{fe0f}\u{20e3}" },
        .{ .columns = 1, .text = "\u{644}\u{627}" },
        .{ .columns = 1, .text = "\u{644}\u{64e}\u{627}" },
        .{ .columns = 1, .text = "\u{2630}" },
        .{ .columns = 4, .text = "\u{6f22}\u{5b57}" },
    };

    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    var source: Buffer = try .init(gpa, 1 << 8);
    defer source.deinit(gpa);

    for (&cases) |*case| {
        const room = argument_columns_max - quoted_columns - case.columns;

        try case.push(room, &source);

        const text = source.const_slice();

        try std.testing.expectEqualStrings(text, try runner.format(text));

        try case.push(room + 1, &source);

        const lines = std.mem.countScalar(u8, try runner.format(source.const_slice()), '\n');

        try std.testing.expectEqual(6, lines);
    }
}

test "a text arena that fills refuses the file and leaves no layout half done" {
    const source =
        \\//! The first line of the file.
        \\//! The second line of the file.
        \\#![allow(  dead_code)]
        \\use a::{c, b, d::{self, e}};
        \\/// The first line of the type.
        \\/// The second line of the type.
        \\#[derive(Clone)] #[derive(Copy)]
        \\pub struct A<T> where T: B { /// The field.
        \\ a: u8, #[b(c)] d: Vec<T> }
        \\macro_rules! m { ($a:expr) => { g( $a ) }; }
        \\impl<T> A<T> { fn f(&self, b: u8) -> u8 { // note
        \\ let c = self.a.method_one(b).method_two(|x| { x + 1 }).method_three("text").method();
        \\ match c { 1 | 2 if b => vec![1,2, 3], _ => return m!(c+1), } } }
        \\
    ;

    const step: u32 = 97;
    const step_count: u32 = 256;
    const gpa = std.testing.allocator;
    var runner: Runner = try .init(gpa);
    defer runner.deinit(gpa);

    const wanted = try gpa.dupe(u8, try runner.format(source));
    defer gpa.free(wanted);

    const engine = &runner.held.formatter.engine;
    const bytes = engine.arena.bytes;
    defer engine.arena.bytes = bytes;

    var refused_count: u32 = 0;

    for (0..step_count) |index| {
        engine.clear();
        engine.arena.bytes = bytes[0 .. 1 + index * step];

        const text = runner.format(source) catch |failure| {
            try std.testing.expectEqual(error.OutputExhausted, failure);

            refused_count += 1;
            continue;
        };

        try std.testing.expectEqualStrings(wanted, text);
    }

    try std.testing.expect(refused_count > 0);
    try std.testing.expect(refused_count < step_count);
}
