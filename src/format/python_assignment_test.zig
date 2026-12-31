const std = @import("std");
const Case = @import("python_test.zig").Case;
const Runner = @import("python_test.zig").Runner;

test "an annotation in parentheses splits before a value that can stay whole" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x: (A) | None = getattr(value, \"an_attribute_name_long_enough_to_pass_th" ++
                "e_limit\", None, 1)\n",
            .wanted = "x: (\n    A\n) | None = getattr(value, \"an_attribute_name_long_enough_to" ++
                "_pass_the_limit\", None, 1)\n",
        },
        .{
            .source = "x: (A) | None = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvv\n",
            .wanted = "x: (\n    A\n) | None = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvvv\n",
        },
        .{
            .source = "x: (A | None) = getattr(value, \"an_attribute_name_long_enough_to_pass_th" ++
                "e_limit\", None, 1)\n",
            .wanted = "x: A | None = getattr(value, \"an_attribute_name_long_enough_to_pass_the_" ++
                "limit\", None, 1)\n",
        },
        .{
            .source = "x: (Dict)[str, int] | None = getattr(value, \"an_attribute_name_that_is_l" ++
                "ong_enough\", None)\n",
            .wanted = "x: (Dict)[\n    str, int\n] | None = getattr(value, \"an_attribute_name_t" ++
                "hat_is_long_enough\", None)\n",
        },
        .{
            .source = "x: (A)[B] | None = getattr(value, \"an_attribute_name_that_is_long_enough" ++
                "_for_it\", None, 1)\n",
            .wanted = "x: (A)[\n    B\n] | None = getattr(value, \"an_attribute_name_that_is_lon" ++
                "g_enough_for_it\", None, 1)\n",
        },
        .{
            .source = "x: (A)(b) | None = getattr(value, \"an_attribute_name_that_is_long_enough" ++
                "_for_it\", None, 1)\n",
            .wanted = "x: (A)(\n    b\n) | None = getattr(value, \"an_attribute_name_that_is_lon" ++
                "g_enough_for_it\", None, 1)\n",
        },
        .{
            .source = "x: dict[str, int] | (None) = value.attribute_name_that_is_long_enough_her" ++
                "e.another_attribute\n",
            .wanted = "x: dict[str, int] | (\n    None\n) = value.attribute_name_that_is_long_en" ++
                "ough_here.another_attribute\n",
        },
        .{
            .source = "x: (A) | None = value_that_is_long_enough_for_the_limit[another_value_lon" ++
                "g_enough][index_at]\n",
            .wanted = "x: (\n    A\n) | None = value_that_is_long_enough_for_the_limit[another_v" ++
                "alue_long_enough][index_at]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a value that can stay whole breaks when its annotation cannot open" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x: A | B | None = getattr(value, \"an_attribute_name_long_enough_to_pass_" ++
                "the_limit\", None)\n",
            .wanted = "x: A | B | None = getattr(\n    value, \"an_attribute_name_long_enough_to" ++
                "_pass_the_limit\", None\n)\n",
        },
        .{
            .source = "x: (A) | (B) | None = getattr(value, \"an_attribute_name_long_enough_to_p" ++
                "ass_the_limi\", 1)\n",
            .wanted = "x: (A) | (B) | None = getattr(\n    value, \"an_attribute_name_long_enoug" ++
                "h_to_pass_the_limi\", 1\n)\n",
        },
        .{
            .source = "x: A | None = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvv\n",
            .wanted = "x: A | None = (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvv\n)\n",
        },
        .{
            .source = "x: (\"A\") | None = \"a string that is long enough to need the whole widt" ++
                "h of the line it is on\"\n",
            .wanted = "x: (\n    \"A\"\n) | None = \"a string that is long enough to need the wh" ++
                "ole width of the line it is on\"\n",
        },
        .{
            .source = "x: (A)[B] = getattr(value, \"an_attribute_name_long_enough_to_pass_the_li" ++
                "mit_of_it\", None)\n",
            .wanted = "x: (A)[B] = getattr(\n    value, \"an_attribute_name_long_enough_to_pass_" ++
                "the_limit_of_it\", None\n)\n",
        },
        .{
            .source = "x: A = getattr(value, \"an_attribute_name_long_enough_to_pass_the_limit_o" ++
                "f_it\", None, None)\n",
            .wanted = "x: A = getattr(\n    value, \"an_attribute_name_long_enough_to_pass_the_l" ++
                "imit_of_it\", None, None\n)\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "an annotation too long for its line is wrapped whole" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | None = value\n",
            .wanted = "x: (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n    | bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\n    | None\n) = value\n",
        },
        .{
            .source = "x: (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) | (bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbb) | None = value\n",
            .wanted = "x: (\n    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n    | (bbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb)\n    | None\n) = value\n",
        },
        .{
            .source = "x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | None = [value]\n",
            .wanted = "x: (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n    | bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\n    | None\n) = [value]\n",
        },
        .{
            .source = "x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa | bbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbb | None = left + right\n",
            .wanted = "x: (\n    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n    | bbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbb\n    | None\n) = left + right\n",
        },
        .{
            .source = "x: (-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa) = value\n",
            .wanted = "x: -aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaa = value\n",
        },
        .{
            .source = "x: aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaaaa = value\n",
        },
        .{
            .source = "class A:\n    x: dict[aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb] = value\n",
            .wanted = "class A:\n    x: dict[\n        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa," ++
                "\n        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n    ] = value\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a value with a break of its own splits before its annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "class M(BaseModel):\n    p: list[(str)] | (None) = (Field)(None, alias=(" ++
                "\"p_alias\"), validation_alias=\"p_val_alias\")\n",
            .wanted = "class M(BaseModel):\n    p: list[(str)] | (None) = (Field)(\n        None" ++
                ", alias=(\"p_alias\"), validation_alias=\"p_val_alias\"\n    )\n",
        },
        .{
            .source = "class M:\n    callbacks: (dict[str, (dict[str, PathItem]) | (Reference) |" ++
                " (Any)]) | (None) = (None)\n",
            .wanted = "class M:\n    callbacks: (dict[str, (dict[str, PathItem]) | (Reference) |" ++
                " (Any)]) | (None) = None\n",
        },
        .{
            .source = "def f():\n    if offset:\n        tz: tzinfo | (None) = (cached_tz)(offse" ++
                "t_hour_str, (offset_minute_str), (offset_sign_str))\n",
            .wanted = "def f():\n    if offset:\n        tz: tzinfo | (None) = (cached_tz)(\n   " ++
                "         offset_hour_str, (offset_minute_str), (offset_sign_str)\n        )\n",
        },
        .{
            .source = "x: (Annotation) | None = [vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvv]\n",
            .wanted = "x: (Annotation) | None = [\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvv\n]\n",
        },
        .{
            .source = "x: (Annotation) | None = {vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvv: b}\n",
            .wanted = "x: (Annotation) | None = {\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvv: b\n}\n",
        },
        .{
            .source = "x: (Annotation) | None = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvv, b\n",
            .wanted = "x: (Annotation) | None = (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvv,\n    b,\n)\n",
        },
        .{
            .source = "x: (Annotation) | None = [a for a in vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvv]\n",
            .wanted = "x: (Annotation) | None = [\n    a for a in vvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvv\n]\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a value of operators splits before its annotation" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "x: (Annotation) | None = a if vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvv else b\n",
            .wanted = "x: (Annotation) | None = (\n    a if vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvv else b\n)\n",
        },
        .{
            .source = "x: (Annotation) | None = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvv + bbbbbbbbbb\n",
            .wanted = "x: (Annotation) | None = (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvv + bbbbbbbbbb\n)\n",
        },
        .{
            .source = "x: (Annotation) | None = lambda: vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvv\n",
            .wanted = "x: (Annotation) | None = lambda: (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvvv\n)\n",
        },
        .{
            .source = "async def f():\n    x: (Annotation) | None = await g(vvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv)\n",
            .wanted = "async def f():\n    x: (Annotation) | None = await g(\n        vvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv\n    )\n",
        },
        .{
            .source = "x: (Annotation) | None = (Field)(vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvv)\n",
            .wanted = "x: (Annotation) | None = (Field)(\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvv\n)\n",
        },
        .{
            .source = "x: (Annotation) | None = not vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvv\n",
            .wanted = "x: (\n    Annotation\n) | None = not vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvvv\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a tuple target counts the pair it gains" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "a, = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvv\n",
            .wanted = "(a,) = (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvv\n)\n",
        },
        .{
            .source = "a, = vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvv()\n",
            .wanted = "(a,) = (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvv()\n)\n",
        },
        .{
            .source = "a, = lambda: vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvv\n",
            .wanted = "(a,) = lambda: (\n    vvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvvv" ++
                "vvvvvvvvvvvvvvvvvvvvvvv\n)\n",
        },
        .{
            .source = "aaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbbbb], = value.attribute_name_long" ++
                "_enough_here[index]\n",
            .wanted = "(aaaaaaaaaaaaaaaaaaaa[bbbbbbbbbbbbbbbbbbbbbb],) = value.attribute_name_lo" ++
                "ng_enough_here[\n    index\n]\n",
        },
        .{ .source = "a, b, = c\n", .wanted = "(\n    a,\n    b,\n) = c\n" },
        .{ .source = "a, b, = lambda x: x\n", .wanted = "(\n    a,\n    b,\n) = lambda x: x\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a chained target in parentheses keeps the brackets after it flat" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "def f():\n    converters[\"NNNNNNNNNN\"] = converters[\"Number2\"] = (con" ++
                "verters)[\"Number3\"] = lambda x: float(x.replace(\",\", \".\"))\n",
            .wanted = "def f():\n    converters[\"NNNNNNNNNN\"] = converters[\"Number2\"] = (con" ++
                "verters)[\"Number3\"] = (\n        lambda x: float(x.replace(\",\", \".\"))\n  " ++
                "  )\n",
        },
        .{
            .source = "def f():\n    (converters)[\"Number1\"] = (converters)[(\"Number2\")] = (" ++
                "converters)[\"Number3\"] = (lambda x: (float)(x.replace(\",\", \".\")))\n",
            .wanted = "def f():\n    (converters)[\"Number1\"] = (converters)[(\"Number2\")] = (" ++
                "converters)[\"Number3\"] = (\n        lambda x: (float)(x.replace(\",\", \".\")" ++
                ")\n    )\n",
        },
        .{
            .source = "def f():\n    a.n1 = a.n2 = a.n3 = lambda x: some_function_name_here_long" ++
                "(x.replace(\",\", \".\"), x, y)\n",
            .wanted = "def f():\n    a.n1 = a.n2 = a.n3 = lambda x: some_function_name_here_long" ++
                "(\n        x.replace(\",\", \".\"), x, y\n    )\n",
        },
        .{
            .source = "def f():\n    (converters)[\"Number3\"] = lambda xxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxx: float(x.replace(\",\", \".\"))\n",
            .wanted = "def f():\n    (converters)[\"Number3\"] = lambda xxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxx: float(\n        x.replace(\",\", \".\")\n    )\n",
        },
        .{
            .source = "def f():\n    (converters)[\"Number3\"] = xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
                "xx if float(x.replace(\",\", \".\")) else y\n",
            .wanted = "def f():\n    (converters)[\"Number3\"] = (\n        xxxxxxxxxxxxxxxxxxxx" ++
                "xxxxxxxxxxxxx if float(x.replace(\",\", \".\")) else y\n    )\n",
        },
        .{
            .source = "def f():\n    aaaaaaaaaaaaaaaaaaaaaaaa[\"n1\"] = (converters)[\"Number3\"" ++
                "] = xxxxxxxxxxxxxxx + float(x.replace(\",\", \".\"))\n",
            .wanted = "def f():\n    aaaaaaaaaaaaaaaaaaaaaaaa[\"n1\"] = (converters)[\"Number3\"" ++
                "] = xxxxxxxxxxxxxxx + float(\n        x.replace(\",\", \".\")\n    )\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a value after a split target drops its parentheses when it fits" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{
            .source = "first(name=value).attribute = (second[key, another_key]) = [element, anot" ++
                "her_element_of_it] = third, fourth = (left + right)\n",
            .wanted = "first(name=value).attribute = second[key, another_key] = [\n    element," ++
                "\n    another_element_of_it,\n] = third, fourth = left + right\n",
        },
        .{
            .source = "first, second = third[another_key_of_the_table, a_key_of_the_table, a_thi" ++
                "rd_key_of_the_table].name = (left if right else other)\n",
            .wanted = "first, second = third[\n    another_key_of_the_table, a_key_of_the_table," ++
                " a_third_key_of_the_table\n].name = left if right else other\n",
        },
        .{
            .source = "first[key_of_the_table, another_key_of_the_table, a_third_key] = second[k" ++
                "ey, another] = (left and right)\n",
            .wanted = "first[key_of_the_table, another_key_of_the_table, a_third_key] = second[" ++
                "\n    key, another\n] = left and right\n",
        },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}

test "a comprehension target keeps one pair of parentheses" {
    var runner: Runner = undefined;

    try runner.init(std.testing.allocator);
    defer runner.deinit(std.testing.allocator);

    const cases = [_]Case{
        .{ .source = "z = [a for ((a, b)) in data]\n", .wanted = "z = [a for (a, b) in data]\n" },
        .{
            .source = "z = {a: b for ((a, b)) in data}\n",
            .wanted = "z = {a: b for (a, b) in data}\n",
        },
        .{ .source = "z = (a for ((a, b)) in data)\n", .wanted = "z = (a for (a, b) in data)\n" },
        .{ .source = "z = {a for (((a, b))) in data}\n", .wanted = "z = {a for (a, b) in data}\n" },
        .{ .source = "z = [a for (a, b) in data]\n" },
        .{ .source = "z = [a for ((a), (b)) in data]\n" },
        .{
            .source = "z = [a for (((a), (b))) in data]\n",
            .wanted = "z = [a for ((a), (b)) in data]\n",
        },
        .{ .source = "z = [a for ((a,)) in data]\n", .wanted = "z = [a for (a,) in data]\n" },
        .{ .source = "z = [a for ((a, b)), c in data]\n" },
        .{
            .source = "z = [a for ((a, b,)) in data]\n",
            .wanted = "z = [\n    a\n    for (\n        a,\n        b,\n    ) in data\n]\n",
        },
        .{
            .source = "z = [a for ((a, ((b, c)))) in data]\n",
            .wanted = "z = [a for (a, ((b, c))) in data]\n",
        },
        .{
            .source = "async def f():\n    return [a async for ((a, b)) in data for ((c, d)) in " ++
                "a]\n",
            .wanted = "async def f():\n    return [a async for (a, b) in data for (c, d) in a]\n",
        },
        .{ .source = "z = [a for (a) in data]\n" },
        .{ .source = "z = [a for ((a)) in data]\n", .wanted = "z = [a for (a) in data]\n" },
    };

    for (cases) |case| {
        const wanted = case.wanted orelse case.source;

        try std.testing.expectEqualStrings(wanted, try runner.format(case.source));
        try std.testing.expectEqualStrings(wanted, try runner.format(wanted));
    }
}
