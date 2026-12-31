const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const FormatCase = @import("go_test.zig").FormatCase;
const Held = @import("go_test.zig").Held;
const out_bytes_max = @import("go_test.zig").out_bytes_max;

const Depth = struct {
    count: u32,
    is_indented: bool,

    fn tabs(depth: Depth, level: u32) u32 {
        assert(level > 0);
        assert(level <= depth.count + 1);

        return if (depth.is_indented) level else 0;
    }
};

const Nested = struct {
    close: []const u8,
    open: []const u8,

    fn push(nested: *const Nested, depth: Depth, out: *Buffer) error{Overflow}!void {
        assert(depth.count > 0);
        assert(nested.open.len > 0);

        out.clear();

        try out.push("package p\n\nfunc f() {\n");

        for (0..depth.count) |index| {
            const level: u32 = @intCast(index + 1);

            try lines_push(out, nested.open, depth.tabs(level));
        }

        try lines_push(out, "g()", depth.tabs(depth.count + 1));

        for (0..depth.count) |index| {
            const level: u32 = @intCast(depth.count - index);

            try lines_push(out, nested.close, depth.tabs(level));
        }

        try out.push("}\n");
    }
};

const Parenthesized = struct {
    count: u32,

    fn push(parenthesized: Parenthesized, out: *Buffer) error{Overflow}!void {
        assert(parenthesized.count > 0);

        out.clear();

        try out.push("package p\n\nvar x = ");

        for (0..parenthesized.count) |_| try out.push("(");

        try out.push("1");

        for (0..parenthesized.count) |_| try out.push(")");

        try out.push("\n");
    }
};

const arguments = [_]FormatCase{
    .{
        .source = "package p\n\nfunc h() {\n\tf(f(), /* b */ \"s\")\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tf(f() /* b */, \"s\")\n}\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\tf(a, b, /* c */ g(x))\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tf(a, b /* c */, g(x))\n}\n",
    },
    .{
        .source = "package p\n\nfunc g(a struct {\n\tx int\n}, /* c */ b int) {\n}\n",
        .wanted = "package p\n\nfunc g(a struct {\n\tx int\n} /* c */, b int) {\n}\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\tf(a, /* c */ b)\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tf(a /* c */, b)\n}\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\tf(/* x= */ true, /* y= */ false)\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tf( /* x= */ true /* y= */, false)\n}\n",
    },
    .{
        .source = "package p\n\nfunc g(a int, /* c */ b int) {}\n",
        .wanted = "package p\n\nfunc g(a int /* c */, b int) {}\n",
    },
    .{
        .source = "package p\n\nvar s = []int{1, /* c */ 2}\n",
        .wanted = "package p\n\nvar s = []int{1 /* c */, 2}\n",
    },
    .{
        .source = "package p\n\nvar a, /* c */ b = 1, 2\n",
        .wanted = "package p\n\nvar a /* c */, b = 1, 2\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\tf(\n\t\ttrue /* c */,\n\t\tfalse /* dd */,\n\t)\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tf(\n\t\ttrue,  /* c */\n\t\tfalse, /* dd */\n\t)\n" ++
            "}\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\ta, b := g(x,\n\t\ty), /* c */ z\n\t_, _ = a, b\n}\n",
        .wanted = "package p\n\nfunc h() {\n\ta, b := g(x,\n\t\ty), /* c */ z\n\t_, _ = a, b\n}\n",
    },
    .{
        .source = "package p\n\nfunc h() {\n\tx = f(g(a,\n\t\tb), /* c */ d)\n}\n",
        .wanted = "package p\n\nfunc h() {\n\tx = f(g(a,\n\t\tb), /* c */ d)\n}\n",
    },
    .{
        .source = "package p\n\nvar v = T{k: f(a,\n\tb), /* c */ j: 2}\n",
        .wanted = "package p\n\nvar v = T{k: f(a,\n\tb), /* c */ j: 2}\n",
    },
    .{
        .source = "package p\n\nfunc h() (int, int) {\n\treturn g(x,\n\t\ty), /* c */ z\n}\n",
        .wanted = "package p\n\nfunc h() (int, int) {\n\treturn g(x,\n\t\ty), /* c */ z\n}\n",
    },
    .{
        .source = "package p\n\nvar a, b = g(x,\n\ty), /* c */ z\n",
        .wanted = "package p\n\nvar a, b = g(x,\n\ty), /* c */ z\n",
    },
};

const blank_closes = [_]FormatCase{
    .{
        .source = "package p\n\nfunc f() {\nL:\n\n}\n",
        .wanted = "package p\n\nfunc f() {\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tgoto L\nL:\n\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tgoto L\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor {\n\tL:\n\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor {\n\tL:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc _() {\n\tgoto L\n\tx := 1\n\t_ = x\nL:\n\n\n}\n",
        .wanted = "package p\n\nfunc _() {\n\tgoto L\n\tx := 1\n\t_ = x\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nL:\n\n\n}\n",
        .wanted = "package p\n\nfunc f() {\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx()\nL:\n\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx()\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor {\n\t\tx()\n\tL:\n\n\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor {\n\t\tx()\n\tL:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg()\n\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg()\n\n}\n",
    },
    .{
        .source = "package p\n\nvar f = func() {\n\tg()\n\n}\n",
        .wanted = "package p\n\nvar f = func() {\n\tg()\n\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\th(func() {\n\t\tg()\n\n\t})\n}\n",
        .wanted = "package p\n\nfunc f() {\n\th(func() {\n\t\tg()\n\n\t})\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x {\n\t\tg()\n\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x {\n\t\tg()\n\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() func() {\n\treturn func() {\n\t\tg()\n\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() func() {\n\treturn func() {\n\t\tg()\n\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nvar (\n\tf = func() {\n\t\tg()\n\n\t}\n)\n",
        .wanted = "package p\n\nvar (\n\tf = func() {\n\t\tg()\n\n\t}\n)\n",
    },
    .{
        .source = "package p\n\nvar x = h(func() {\n\tg()\n\n})\n",
        .wanted = "package p\n\nvar x = h(func() {\n\tg()\n\n})\n",
    },
    .{
        .source = "package p\n\nvar m = map[int]func(){\n\t1: func() {\n\t\tg()\n\n\t},\n}\n",
        .wanted = "package p\n\nvar m = map[int]func(){\n\t1: func() {\n\t\tg()\n\n\t},\n}\n",
    },
    .{
        .source = "package p\n\nvar f = func() {\n\n\tg()\n}\n",
        .wanted = "package p\n\nvar f = func() {\n\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nvar f = func() {\n\tif x {\n\t\tg()\n\n\t}\n}\n",
        .wanted = "package p\n\nvar f = func() {\n\tif x {\n\t\tg()\n\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar h = func() {\n\t\tg()\n\n\t}\n\t_ = h\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar h = func() {\n\t\tg()\n\n\t}\n\t_ = h\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\th := func() {\n\t\tg()\n\n\t}\n\t_ = h\n}\n",
        .wanted = "package p\n\nfunc f() {\n\th := func() {\n\t\tg()\n\n\t}\n\t_ = h\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar h func() = func() {\n\t\tg()\n\n\t}\n\t_ = h\n" ++
            "}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar h func() = func() {\n\t\tg()\n\n\t}\n\t_ = h\n" ++
            "}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar h = func() int {\n\t\treturn 1\n\n\t}\n" ++
            "\t_ = h\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar h = func() int {\n\t\treturn 1\n\n\t}\n" ++
            "\t_ = h\n}\n",
    },
    .{
        .source = "package p\n\nvar f, g = func() {\n\tx()\n\n}, 1\n",
        .wanted = "package p\n\nvar f, g = func() {\n\tx()\n\n}, 1\n",
    },
    .{ .source = "package p\n\nfunc f() {\nL:\n}\n", .wanted = "package p\n\nfunc f() {\nL:\n}\n" },
    .{
        .source = "package p\n\nfunc _() {\n\tgoto L\n\tx := 1\n\t_ = x\nL:\n}\n",
        .wanted = "package p\n\nfunc _() {\n\tgoto L\n\tx := 1\n\t_ = x\nL:\n}\n",
    },
};

const bodies = [_]FormatCase{
    .{
        .source = "package p\n\nvar g = func() { var s struct{ a int \"tag\" }; _ = s }\n",
        .wanted = "package p\n\nvar g = func() {\n\tvar s struct {\n\t\ta int \"tag\"\n\t}\n" ++
            "\t_ = s\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f() { var i interface{ Method(a, b, c int) (string, error) }; _ = i }\n",
        .wanted = "package p\n\nfunc f() {\n\tvar i interface {\n" ++
            "\t\tMethod(a, b, c int) (string, error)\n\t}\n\t_ = i\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { if true { var s struct{ a int \"tag\" }; _ = s } }\n",
        .wanted = "package p\n\nfunc f() {\n\tif true {\n\t\tvar s struct {\n" ++
            "\t\t\ta int \"tag\"\n\t\t}\n\t\t_ = s\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { _ = struct{ a int `json:\"a\"` }{1} }\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = struct {\n\t\ta int `json:\"a\"`\n\t}{1}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(s struct{ a int \"tag\" }) {}\n",
        .wanted = "package p\n\nfunc f(s struct {\n\ta int \"tag\"\n}) {}\n",
    },
    .{
        .source = "package p\n\nfunc f() { var s struct{ a int \"tag\" } }\n",
        .wanted = "package p\n\nfunc f() {\n\tvar s struct {\n\t\ta int \"tag\"\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { var s struct{ a int \"tag\" }; _ = s }\n",
        .wanted = "package p\n\nfunc f() {\n\tvar s struct {\n\t\ta int \"tag\"\n\t}\n\t_ = s\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { _ = struct{ a int \"tag\" }{1} }\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = struct {\n\t\ta int \"tag\"\n\t}{1}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a int) struct{ a, b int \"t\" } { g() }\n",
        .wanted = "package p\n\nfunc f(a int) struct {\n\ta, b int \"t\"\n} { g() }\n",
    },
    .{
        .source = "package p\n\nfunc f(a struct{ a, b int \"t\" }) { g() }\n",
        .wanted = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) { g() }\n",
    },
    .{
        .source = "package p\n\nfunc f(a struct{ a, b int \"t\" }) { g(); h() }\n",
        .wanted = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) { g(); h() }\n",
    },
    .{
        .source = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) { g() }\n",
        .wanted = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) {\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { _ = new(func(TTTT) a); g(xx" ++
            "xx); h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = new(func(TTTT) a); g(xxxx); h() }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { _ = 1; g(xxxxxxxxx); hhhhhh" ++
            "hhhhhhhhhhhhhhhhhhhhhhhh() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { g(); /* c */ h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { g(); /* c */ h() }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { g(); h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { g(); h() }\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int; /* c */ bbbb string; /* d */ c int\n)\n",
        .wanted = "package p\n\nvar (\n\ta    int /* c */\n\tbbbb string /* d */\n\tc    int\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"a\"; /* c */ \"bbbbbb\"; /* d */ \"c\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\" /* c */\n\t\"bbbbbb\" /* d */\n\t\"c\"\n)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\ta(); (b)()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\t(b)()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\ta(); ((b))()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\t(b)()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\ta(); ((b)).c()\n\tx := 1; ((*p)).y = 2\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\t(b).c()\n\tx := 1\n\t(*p).y = 2\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\ta()\n\t((b))()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\t(b)()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\ta(); ((b)).c()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\t(b).c()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := 1; ((*p)).y = 2\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx := 1\n\t(*p).y = 2\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { _ = 1; g(xxxxxxxxx); hhhhhh" ++
            "hhhhhhhhhhhhhhhhhhhhhhhh() }\n\n" ++
            "func f(a interface{ M(xxxxxxxx) TTTTTTTTTTTTTTTTTT }) { _ = 1; g(xxxxxxxxx); hhhhhh" ++
            "hhhhhhhhhh() }\n\n" ++
            "func f(a struct{ M int \"t\" }) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhh" ++
            "hhhhhhhhhhhhhhhhhhhhh() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n\n" ++
            "func f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhh() }\n\nfunc f(a struct {\n" ++
            "\tM int \"t\"\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n",
    },
    .{
        .source = "package p\n\n" ++
            "var x = func() struct{ a, b int } { g(); g(); g(); g(); g(); g() }\n",
        .wanted = "package p\n\nvar x = func() struct{ a, b int } {\n\tg()\n\tg()\n\tg()\n" ++
            "\tg()\n\tg()\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nvar x = func() struct{ a, b int } { g()\n g() }\n",
        .wanted = "package p\n\nvar x = func() struct{ a, b int } {\n\tg()\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(h struct{ a, b int }) { g()\n g() }\n",
        .wanted = "package p\n\nfunc f(h struct{ a, b int }) {\n\tg()\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\tif func() interface{ M(); N() } { g(); g(); g(); g(); g(); g() }() != nil {\n" ++
            "\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif func() interface {\n\t\tM()\n\t\tN()\n" ++
            "\t} { g(); g(); g(); g(); g(); g() }() != nil {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor x := func(a struct{ b, c int }) { g()\n" ++
            " g() }; ; {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor x := func(a struct{ b, c int }) {\n\t\tg()\n" ++
            "\t\tg()\n\t}; ; {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { a(); b(); c(); d(); e(); f() }\n",
        .wanted = "package p\n\nfunc f() {\n\ta()\n\tb()\n\tc()\n\td()\n\te()\n\tf()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {/* c */}\n",
        .wanted = "package p\n\nfunc f() { /* c */ }\n",
    },
    .{
        .source = "package p\n\nfunc f() {/* c */ g() }\n",
        .wanted = "package p\n\nfunc f() { /* c */ g() }\n",
    },
    .{
        .source = "package p\n\nfunc f(s struct {\n\ta int \"tag\"\n}) {}\n",
        .wanted = "package p\n\nfunc f(s struct {\n\ta int \"tag\"\n}) {\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a int) struct {\n\ta, b int \"t\"\n} { g() }\n",
        .wanted = "package p\n\nfunc f(a int) struct {\n\ta, b int \"t\"\n} {\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) { g(); h() }\n",
        .wanted = "package p\n\nfunc f(a struct {\n\ta, b int \"t\"\n}) {\n\tg()\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = new(func(TTTT) a); g(xxxx); h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n" ++
            "\t_ = new(func(TTTT) a)\n\tg(xxxx)\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n" ++
            "\t_ = 1\n\tg(xxxxxxxxx)\n\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { g(); /* c */ h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n" ++
            "\tg() /* c */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { g(); h() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n" ++
            "\tg()\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta    int /* c */\n\tbbbb string /* d */\n\tc    int\n)\n",
        .wanted = "package p\n\nvar (\n\ta    int    /* c */\n\tbbbb string /* d */\n" ++
            "\tc    int\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"a\" /* c */\n\t\"bbbbbb\" /* d */\n\t\"c\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"      /* c */\n\t\"bbbbbb\" /* d */\n\t\"c\"\n)\n",
    },
    .{
        .source = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n\n" ++
            "func f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhh() }\n\nfunc f(a struct {\n" ++
            "\tM int \"t\"\n" ++
            "}) { _ = 1; g(xxxxxxxxx); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n",
        .wanted = "package p\n\nfunc f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n" ++
            "\t_ = 1\n\tg(xxxxxxxxx)\n\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n\n" ++
            "func f(a interface {\n\tM(xxxxxxxx) TTTTTTTTTTTTTTTTTT\n}) {\n\t_ = 1\n" ++
            "\tg(xxxxxxxxx)\n\thhhhhhhhhhhhhhhh()\n}\n\nfunc f(a struct {\n\tM int \"t\"\n}) {\n" ++
            "\t_ = 1\n\tg(xxxxxxxxx)\n\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() interface {\n\t\tM()\n\t\tN()\n" ++
            "\t} { g(); g(); g(); g(); g(); g() }() != nil {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif func() interface {\n\t\tM()\n\t\tN()\n\t} {\n" ++
            "\t\tg()\n\t\tg()\n\t\tg()\n\t\tg()\n\t\tg()\n\t\tg()\n\t}() != nil {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() { var s struct{ a int }; _ = s }\n",
        .wanted = "package p\n\nfunc f() { var s struct{ a int }; _ = s }\n",
    },
    .{
        .source = "package p\n\nfunc f(a int) { g(); /* c */ h() }\n",
        .wanted = "package p\n\nfunc f(a int) { g(); /* c */ h() }\n",
    },
    .{
        .source = "package p\n\nfunc f() { a(); b(); c(); d(); e() }\n",
        .wanted = "package p\n\nfunc f() { a(); b(); c(); d(); e() }\n",
    },
    .{
        .source = "package p\n\nfunc f() { g() /* c */ }\n",
        .wanted = "package p\n\nfunc f() { g() /* c */ }\n",
    },
    .{
        .source = "package p\n\nfunc f() { // c\n}\n",
        .wanted = "package p\n\nfunc f() { // c\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhh) }\n",
        .wanted = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhh) }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhh) }\n",
        .wanted = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhh) }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhhh) }\n",
        .wanted = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhhh) }\n",
    },
    .{
        .source = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhhhh) }\n",
        .wanted = "package p\n\n" ++
            "func ffffffffffffffffffffffffffffffffffffffffffff() { ggggggggggggggggggggggggggggg" ++
            "(hhhhhhhhhhhhhh) }\n",
    },
};

const comment_columns = [_]FormatCase{
    .{
        .source = "package p\n\nconst (\n\ta = 1 // one\n\tlonger = 2 // two\n)\n",
        .wanted = "package p\n\nconst (\n\ta      = 1 // one\n\tlonger = 2 // two\n)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nx = 1 // one\nlonger = 2 // two\ni++ // three\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx = 1      // one\n\tlonger = 2 // two\n" ++
            "\ti++        // three\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nx = 1 /* a */ // one\nlonger = 2 // two\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx = 1      /* a */ // one\n\tlonger = 2 // two\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nswitch x {\ncase 1: // one\n\ty = 1 // a\n" ++
            "\tlonger = 2 // b\n}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x {\n\tcase 1: // one\n" ++
            "\t\ty = 1      // a\n\t\tlonger = 2 // b\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\na := `raw\nmore // not` // one\nlonger = 2 // two\n" ++
            "c = 3 // three\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta := `raw\nmore // not` // one\n" ++
            "\tlonger = 2 // two\n\tc = 3      // three\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA int `json:\"a\"` // one\n" ++
            "\tB string // two\n\tC int // three\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tA int    `json:\"a\"` // one\n" ++
            "\tB string // two\n\tC int    // three\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nx := []int{\n\t1, // one\n\t22, 33, // two\n" ++
            "\t4444, // three\n}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx := []int{\n\t\t1,      // one\n" ++
            "\t\t22, 33, // two\n\t\t4444, // three\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\na = f( // one\n\tx)\nlonger = 2 // two\n}\n",
        .wanted = "package p\n\nfunc f() {\n\ta = f( // one\n\t\tx)\n\tlonger = 2 // two\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nfoo(\n    a, // one\n    bbbbb, // two\n);\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfoo(\n\t\ta,     // one\n\t\tbbbbb, // two\n\t)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nx(\n    a, b, // one\n    ccccc, // two\n" ++
            "    d, // three\n);\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx(\n\t\ta, b, // one\n\t\tccccc, // two\n" ++
            "\t\td,     // three\n\t)\n}\n",
    },
    .{
        .source = "package p\n\nfunc a() { return 1 }\nfunc longer() { return 2 }\n",
        .wanted = "package p\n\nfunc a()      { return 1 }\nfunc longer() { return 2 }\n",
    },
};

const constraints = [_]FormatCase{
    .{
        .source = "// +build linux darwin\n\npackage p\n",
        .wanted = "//go:build linux || darwin\n// +build linux darwin\n\npackage p\n",
    },
    .{
        .source = "// +build !windows\n// +build amd64\n\npackage p\n",
        .wanted = "//go:build !windows && amd64\n// +build !windows,amd64\n\npackage p\n",
    },
    .{
        .source = "// +build linux,386 darwin,!cgo\n\npackage p\n",
        .wanted = "//go:build (linux && 386) || (darwin && !cgo)\n" ++
            "// +build linux,386 darwin,!cgo\n\npackage p\n",
    },
    .{
        .source = "//go:build (a && b) || (c && !d)\n// +build x\n\npackage p\n",
        .wanted = "//go:build (a && b) || (c && !d)\n// +build a,b c,!d\n\npackage p\n",
    },
    .{
        .source = "//go:build !(!(a))\n// +build x\n\npackage p\n",
        .wanted = "//go:build !!a\n// +build a\n\npackage p\n",
    },
    .{ .source = "//go:build ((((a))))\n\npackage p\n", .wanted = "//go:build a\n\npackage p\n" },
    .{
        .source = "//go:build a0&&b1\n\npackage p\n",
        .wanted = "//go:build a0 && b1\n\npackage p\n",
    },
    .{ .source = "//go:build a ||b\n\npackage p\n", .wanted = "//go:build a || b\n\npackage p\n" },
    .{
        .source = "//go:build \xc3\xa9t\xc3\xa9 && go1.18\n// +build x\n\npackage p\n",
        .wanted = "//go:build \xc3\xa9t\xc3\xa9 && go1.18\n// +build \xc3\xa9t\xc3\xa9,go1.18\n" ++
            "\npackage p\n",
    },
    .{
        .source = "//go:build !(a || b) && c\n// +build x\n\npackage p\n",
        .wanted = "//go:build !(a || b) && c\n// +build !a,!b,c\n\npackage p\n",
    },
    .{
        .source = "//go:build a && (b || c) && !d\n// +build x\n\npackage p\n",
        .wanted = "//go:build a && (b || c) && !d\n// +build a\n// +build b c\n// +build !d\n\n" ++
            "package p\n",
    },
    .{
        .source = "//go:build a || b && c || d\n// +build x\n\npackage p\n",
        .wanted = "//go:build a || (b && c) || d\n// +build a b,c d\n\npackage p\n",
    },
    .{
        .source = "// +build a b\n// +build c\n// +build !d,e\n\npackage p\n",
        .wanted = "//go:build (a || b) && c && !d && e\n// +build a b\n// +build c\n" ++
            "// +build !d\n// +build e\n\npackage p\n",
    },
    .{ .source = "//go:buildlinux \n\npackage p\n", .wanted = "//go:buildlinux\n\npackage p\n" },
    .{
        .source = "// +build !!x\n\npackage p\n",
        .wanted = "//go:build ignore\n// +build ignore\n\npackage p\n",
    },
    .{
        .source = "//   +build linux\n\npackage p\n",
        .wanted = "//go:build linux\n// +build linux\n\npackage p\n",
    },
    .{
        .source = "// +build\tlinux\n\npackage p\n",
        .wanted = "//go:build linux\n// +build linux\n\npackage p\n",
    },
    .{
        .source = "// +build\n\npackage p\n",
        .wanted = "//go:build ignore\n// +build ignore\n\npackage p\n",
    },
    .{
        .source = "// +build lin#ux !\n\npackage p\n",
        .wanted = "//go:build ignore || ignore\n// +build ignore ignore\n\npackage p\n",
    },
    .{
        .source = "// +build linux\n//go:build linux\n\npackage p\n",
        .wanted = "// +build linux\n//go:build linux\n// +build linux\n\npackage p\n",
    },
    .{ .source = "//go:build linux\n\npackage p\n\n", .wanted = "//go:build linux\n\npackage p\n" },
    .{ .source = "package p\n\n//go:build linux\n", .wanted = "//go:build linux\n\npackage p\n" },
    .{ .source = "  //go:build linux\n\npackage p\n", .wanted = "//go:build linux\n\npackage p\n" },
    .{
        .source = "//go:build linux\n\n\n\npackage p\n\n\nfunc f() {}\n",
        .wanted = "//go:build linux\n\npackage p\n\nfunc f() {}\n",
    },
    .{
        .source = "// Copyright.\n//go:build linux\n// More.\n\npackage p\n",
        .wanted = "// Copyright.\n//go:build linux\n\n// More.\n\npackage p\n",
    },
    .{
        .source = "package p\n\n//go:build linux\n   ",
        .wanted = "//go:build linux\n\npackage p\n",
    },
    .{ .source = "//go:build a)\n\npackage p\n", .wanted = "//go:build a\n\npackage p\n" },
    .{ .source = "//go:build a b\n\npackage p\n", .wanted = "//go:build a\n\npackage p\n" },
    .{
        .source = "//go:build linux || darwin windows\n\npackage p\n",
        .wanted = "//go:build linux || darwin\n\npackage p\n",
    },
    .{
        .source = "//go:build !linux !darwin\n\npackage p\n",
        .wanted = "//go:build !linux\n\npackage p\n",
    },
    .{
        .source = "//go:build (a || b) && c || d\n// +build x\n\npackage p\n",
        .wanted = "//go:build ((a || b) && c) || d\n" ++
            "// +build error: expression too complex for // +build lines\n\npackage p\n",
    },
    .{ .source = "//go:build linux\n\npackage p\n", .wanted = "//go:build linux\n\npackage p\n" },
    .{
        .source = "//go:build linux && !cgo\n// +build linux,!cgo\n\npackage p\n",
        .wanted = "//go:build linux && !cgo\n// +build linux,!cgo\n\npackage p\n",
    },
    .{
        .source = "//go:build (linux || darwin) && amd64\n\npackage p\n",
        .wanted = "//go:build (linux || darwin) && amd64\n\npackage p\n",
    },
    .{
        .source = "//go:build (linux || darwin) && amd64\n// +build linux darwin\n" ++
            "// +build amd64\n\npackage p\n",
        .wanted = "//go:build (linux || darwin) && amd64\n// +build linux darwin\n" ++
            "// +build amd64\n\npackage p\n",
    },
    .{
        .source = "//go:build !(linux && amd64)\n// +build !linux !amd64\n\npackage p\n",
        .wanted = "//go:build !(linux && amd64)\n// +build !linux !amd64\n\npackage p\n",
    },
    .{ .source = "package p\n", .wanted = "package p\n" },
    .{
        .source = "// Package p does.\n\n//go:build linux\n\npackage p\n",
        .wanted = "// Package p does.\n\n//go:build linux\n\npackage p\n",
    },
    .{
        .source = "package p\n\nvar s = `\n//go:build linux\n`\n",
        .wanted = "package p\n\nvar s = `\n//go:build linux\n`\n",
    },
    .{
        .source = "//go:build linux\n//go:build darwin\n\npackage p\n",
        .wanted = "//go:build linux\n//go:build darwin\n\npackage p\n",
    },
    .{
        .source = "//go:build linux &\n\npackage p\n",
        .wanted = "//go:build linux &\n\npackage p\n",
    },
    .{ .source = "//go:buildlinux\n\npackage p\n", .wanted = "//go:buildlinux\n\npackage p\n" },
    .{ .source = "//go:build a | b\n\npackage p\n", .wanted = "//go:build a | b\n\npackage p\n" },
    .{ .source = "//go:build a &&\n\npackage p\n", .wanted = "//go:build a &&\n\npackage p\n" },
    .{ .source = "//go:build (a\n\npackage p\n", .wanted = "//go:build (a\n\npackage p\n" },
    .{ .source = "//go:build !\n\npackage p\n", .wanted = "//go:build !\n\npackage p\n" },
    .{ .source = "//go:build ()\n\npackage p\n", .wanted = "//go:build ()\n\npackage p\n" },
    .{ .source = "//go:build\n\npackage p\n", .wanted = "//go:build\n\npackage p\n" },
    .{ .source = "//go:build !!a\n\npackage p\n", .wanted = "//go:build !!a\n\npackage p\n" },
};

const declaration_columns = [_]FormatCase{
    .{
        .source = "package p\n\nconst (\n\ta = 1\n\tlonger = 2\n)\n",
        .wanted = "package p\n\nconst (\n\ta      = 1\n\tlonger = 2\n)\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta = 1\n\tlonger = 2\n)\n",
        .wanted = "package p\n\nvar (\n\ta      = 1\n\tlonger = 2\n)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nx = 1\nlonger = 2\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx = 1\n\tlonger = 2\n}\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int = 1\n\tlonger string = \"x\"\n)\n",
        .wanted = "package p\n\nvar (\n\ta      int    = 1\n\tlonger string = \"x\"\n)\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int = 1\n\tb = 2\n\tlonger string = \"x\"\n)\n",
        .wanted = "package p\n\nvar (\n\ta      int    = 1\n\tb             = 2\n" ++
            "\tlonger string = \"x\"\n)\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int\n\tlonger string\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta      int\n\tlonger string\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta, b int\n\tlonger string\n\t*Embedded\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta, b   int\n\tlonger string\n\t*Embedded\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA int `json:\"a\"`\n" ++
            "\tLonger string `json:\"longer\"`\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tA      int    `json:\"a\"`\n" ++
            "\tLonger string `json:\"longer\"`\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA int `json:\"a\"`\n\tB string `json:\"b\"`\n" ++
            "}\n",
        .wanted = "package p\n\ntype T struct {\n\tA int    `json:\"a\"`\n" ++
            "\tB string `json:\"b\"`\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA int // one\n\tLonger string // two\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tA      int    // one\n" ++
            "\tLonger string // two\n}\n",
    },
    .{
        .source = "package p\n\nconst (\n\ta = 1\n\n\tlonger = 2\n)\n",
        .wanted = "package p\n\nconst (\n\ta = 1\n\n\tlonger = 2\n)\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tA()\n\tLonger(x int) error\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tA()\n\tLonger(x int) error\n}\n",
    },
};

const directives = [_]FormatCase{
    .{
        .source = "package p\n\t//line foo.go:10\nvar x int\n",
        .wanted = "package p\n\n//line foo.go:10\nvar x int\n",
    },
    .{ .source = "package p\nvar x int\n", .wanted = "package p\n\nvar x int\n" },
    .{
        .source = "package p\n\n\t//line a.go:1\nvar x int",
        .wanted = "package p\n\n//line a.go:1\nvar x int\n",
    },
    .{
        .source = "package p\n\n\t//line a.go:1\n\t//line b.go:2\n",
        .wanted = "package p\n\n//line a.go:1\n//line b.go:2\n",
    },
    .{
        .source = "package p\n\n\t//line a.go:1\n\t//line b.go:2\n\t//line c.go:3\n",
        .wanted = "package p\n\n//line a.go:1\n//line b.go:2\n//line c.go:3\n",
    },
    .{
        .source = "package p\n//line foo.go:10\nvar x int\n",
        .wanted = "package p\n\n//line foo.go:10\nvar x int\n",
    },
    .{
        .source = "package p\n\n//line a.go:1\nvar x int",
        .wanted = "package p\n\n//line a.go:1\nvar x int\n",
    },
    .{
        .source = "package p\n\n//line a.go:1\n\t//line b.go:2\n//line c.go:3\n",
        .wanted = "package p\n\n//line a.go:1\n//line b.go:2\n//line c.go:3\n",
    },
    .{
        .source = "package p\n\n //line x.go:5\nvar a = 1\n",
        .wanted = "package p\n\n//line x.go:5\nvar a = 1\n",
    },
    .{
        .source = "package p\n\n //line x.go:5 \nvar a=1\n",
        .wanted = "package p\n\n//line x.go:5\nvar a = 1\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n  //line x.go:0\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t//line x.go:0\n}\n",
    },
    .{
        .source = "package p\n\nvar a=1 //line x.go:0\n",
        .wanted = "package p\n\nvar a = 1 //line x.go:0\n",
    },
    .{
        .source = "package p\n\n /*line x.go:7*/ var a=1\n",
        .wanted = "package p\n\n/*line x.go:7*/\nvar a = 1\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n //line x.go:0\n\ta int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\t//line x.go:0\n\ta int\n}\n",
    },
    .{
        .source = "package p\n\nimport (\n \"b\" //line x.go:0\n \"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\" //line x.go:0\n)\n",
    },
    .{
        .source = "package p\n\nvar s = `\n\t//line a.go:1\n`\n",
        .wanted = "package p\n\nvar s = `\n\t//line a.go:1\n`\n",
    },
    .{
        .source = "package p\n\nvar s = `\n//line a.go:1\n`\n",
        .wanted = "package p\n\nvar s = `\n//line a.go:1\n`\n",
    },
    .{ .source = "package p\n\n//line a.go:1\n", .wanted = "package p\n\n//line a.go:1\n" },
    .{
        .source = "package p\n\nvar a = 1 //line x.go:0\n",
        .wanted = "package p\n\nvar a = 1 //line x.go:0\n",
    },
    .{
        .source = "package p\n\nvar x = `\n//line x.go:0\n`\n",
        .wanted = "package p\n\nvar x = `\n//line x.go:0\n`\n",
    },
};

const doc_comments = [_]FormatCase{
    .{
        .source = "package p\n\n//foo bar\nfunc f() {}\n",
        .wanted = "package p\n\n// foo bar\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//  indented two\n//  more\nfunc f() {}\n",
        .wanted = "package p\n\n// indented two\n// more\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//foo\n//bar\ntype T int\n",
        .wanted = "package p\n\n// foo\n// bar\ntype T int\n",
    },
    .{
        .source = "package p\n\n// Text:\n//\n//     four()\n//     more()\nfunc f() {}\n",
        .wanted = "package p\n\n// Text:\n//\n//\tfour()\n//\tmore()\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// Use it:\n//   a()\n//   b()\n// Done.\nvar v int\n",
        .wanted = "package p\n\n// Use it:\n//\n//\ta()\n//\tb()\n//\n// Done.\nvar v int\n",
    },
    .{
        .source = "package p\n\n//   a\n// b\nfunc f() {}\n",
        .wanted = "package p\n\n//\ta\n//\n// b\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//a\nfunc f() {}\n//b\nfunc g() {}\n",
        .wanted = "package p\n\n// a\nfunc f() {}\n\n// b\nfunc g() {}\n",
    },
    .{
        .source = "package p\n\n// One.\n//\n// Two.\n//\n//\n// Three.\nfunc f() {}\n",
        .wanted = "package p\n\n// One.\n//\n// Two.\n//\n// Three.\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// One.\n//\nfunc f() {}\n",
        .wanted = "package p\n\n// One.\nfunc f() {}\n",
    },
    .{ .source = "package p\n\n//\n//\nfunc f() {}\n", .wanted = "package p\n\nfunc f() {}\n" },
    .{
        .source = "package p\n\n// Doc.\n//go:noinline\nfunc f() {}\n",
        .wanted = "package p\n\n// Doc.\n//\n//go:noinline\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// Doc\n//extern x\nfunc f() {}\n",
        .wanted = "package p\n\n// Doc\n//\n//extern x\nfunc f() {}\n",
    },
    .{ .source = "package p\n\n//foo", .wanted = "package p\n\n//foo\n" },
    .{
        .source = "package p\n\n//[link]: http://x\nfunc f() {}\n",
        .wanted = "package p\n\n//\n// [link]: http://x\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//\tcode()\n//\tmore()\n// }\nfunc f() {}\n",
        .wanted = "package p\n\n//\t\tcode()\n//\t\tmore()\n//\t}\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// open {\n//\tbody\nfunc f() {}\n",
        .wanted = "package p\n\n//\topen {\n//\t\tbody\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// line one \\\n//\tcode\nfunc f() {}\n",
        .wanted = "package p\n\n//\tline one \\\n//\t\tcode\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\nvar s = `\n//foo\n`\nfunc f() {}\n",
        .wanted = "package p\n\nvar s = `\n//foo\n`\n\nfunc f() {}\n",
    },
    .{
        .source = "// Package p does things.\n//\n// It is good.\npackage p\n",
        .wanted = "// Package p does things.\n//\n// It is good.\npackage p\n",
    },
    .{
        .source = "package p\n\n// Example:\n//\n//\tx := 1\n//\ty := 2\nfunc f() {}\n",
        .wanted = "package p\n\n// Example:\n//\n//\tx := 1\n//\ty := 2\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// Text:\n//\n//\t\tdeep\n//\tshallow\nfunc f() {}\n",
        .wanted = "package p\n\n// Text:\n//\n//\t\tdeep\n//\tshallow\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// T:\n//\n//\ta()\n//\n//\tb()\n//\n// End.\nfunc f() {}\n",
        .wanted = "package p\n\n// T:\n//\n//\ta()\n//\n//\tb()\n//\n// End.\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//go:generate stringer -type=X\nfunc f() {}\n",
        .wanted = "package p\n\n//go:generate stringer -type=X\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//line foo.go:1\nfunc f() {}\n",
        .wanted = "package p\n\n//line foo.go:1\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//export Foo\nfunc Foo() {}\n",
        .wanted = "package p\n\n//export Foo\nfunc Foo() {}\n",
    },
    .{
        .source = "package p\n\n//nolint:errcheck\nfunc f() {}\n",
        .wanted = "package p\n\n//nolint:errcheck\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// see: http://x\nfunc f() {}\n",
        .wanted = "package p\n\n// see: http://x\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// x\n\nfunc f() {}\n",
        .wanted = "package p\n\n// x\n\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n//foo\nimport \"fmt\"\n",
        .wanted = "package p\n\n//foo\nimport \"fmt\"\n",
    },
    .{ .source = "package p\n\n//foo\n/* x */\n", .wanted = "package p\n\n//foo\n/* x */\n" },
    .{
        .source = "package p\n\nfunc f() {\n\t//foo\n\tx()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t//foo\n\tx()\n}\n",
    },
    .{
        .source = "package p\n\n// - item one\n// - item two\nfunc f() {}\n",
        .wanted = "package p\n\n// - item one\n// - item two\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// 1. first\n// 2. second\nfunc f() {}\n",
        .wanted = "package p\n\n// 1. first\n// 2. second\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// \xe2\x80\xa2 item\nfunc f() {}\n",
        .wanted = "package p\n\n// \xe2\x80\xa2 item\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n// #heading\nfunc f() {}\n",
        .wanted = "package p\n\n// #heading\nfunc f() {}\n",
    },
    .{
        .source = "package p\n\n/*\n//foo\n*/\nfunc f() {}\n",
        .wanted = "package p\n\n/*\n//foo\n*/\nfunc f() {}\n",
    },
};

const dropped_semicolons = [_]FormatCase{
    .{
        .source = "package p\n\nfunc f() {\n\tf(); /* c */ g()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tf() /* c */\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := 1; /* c */ y := 2\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx := 1 /* c */\n\ty := 2\n}\n",
    },
    .{
        .source = "package p\n\nvar a = 1; /* c */ var b = 2\n",
        .wanted = "package p\n\nvar a = 1 /* c */\nvar b = 2\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tf(); /* c */ ggggggg(); /* d */ h()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tf() /* c */\n\tggggggg() /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := 1; /* c */ yyyyyy := 2; /* d */ z := 3\n}\n\n" ++
            "var a = 1; /* c */ var bbbbbb = 2; /* d */ var c = 3\n",
        .wanted = "package p\n\nfunc f() {\n\tx := 1 /* c */\n\tyyyyyy := 2 /* d */\n\tz := 3\n" ++
            "}\n\nvar a = 1 /* c */\nvar bbbbbb = 2 /* d */\nvar c = 3\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\tcheck(\"foo.go\", 20); /*line :30:1*/ check(\":30\", 1)\n" ++
            "\tcheck(\"??\", 10); /*line foo.go:20*/ check(\"foo.go\", 20)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tcheck(\"foo.go\", 20) /*line :30:1*/\n" ++
            "\tcheck(\":30\", 1)\n\tcheck(\"??\", 10) /*line foo.go:20*/\n" ++
            "\tcheck(\"foo.go\", 20)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\taaaaaaaa(); /* c */ g()\n\th()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\taaaaaaaa() /* c */\n\tg()\n\th()\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tx int\n" ++
            "\taaaaa int; /* c */ bbbb string; /* d */ c int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tx     int\n\taaaaa int /* c */\n" ++
            "\tbbbb  string /* d */\n\tc     int\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\tvar s struct { a int; /* c */ bbbb string; /* d */ c int }\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar s struct {\n\t\ta    int /* c */\n" ++
            "\t\tbbbb string /* d */\n\t\tc    int\n\t}\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA; /* c */ Bbbbb; /* d */ C\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tA /* c */\n\tBbbbb /* d */\n\tC\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int; /* c */ bbbb string // d\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string // d\n}\n",
    },
    .{
        .source = "package p\n\nconst (\n\ta = iota; /* c */ bbbb; /* d */ c\n)\n",
        .wanted = "package p\n\nconst (\n\ta = iota /* c */\n\tbbbb /* d */\n\tc\n)\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int; /* c */ b string; /* d */ c int\n)\n",
        .wanted = "package p\n\nvar (\n\ta int /* c */\n\tb string /* d */\n\tc int\n)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar (\n\t\ta int; /* c */ bbbb string // d\n\t)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar (\n\t\ta    int /* c */\n" ++
            "\t\tbbbb string // d\n\t)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = new(struct {\n\t\ta int\n" ++
            "\t}); /* c */ g(x); /* d */ h()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = new(struct {\n\t\ta int\n\t}) /* c */\n" ++
            "\tg(x) /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tggggggggggggggggggg(); /* c */ g(x); /* d */ h()\n" ++
            "}\n",
        .wanted = "package p\n\nfunc f() {\n\tggggggggggggggggggg() /* c */\n\tg(x) /* d */\n" ++
            "\th()\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f() { _ = gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg" ++
            "gggggg(); /* c */ g(x); /* d */ h() }\n",
        .wanted = "package p\n\nfunc f() {\n" ++
            "\t_ = gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg() " ++
            "/* c */\n\tg(x) /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\n" ++
            "func f(a int) { _ = map[interface{ M(aaaaaaaaaa int) }]int{}; /* c */ g(x); /* d */" ++
            " h(); hhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh() }\n",
        .wanted = "package p\n\nfunc f(a int) {\n" ++
            "\t_ = map[interface{ M(aaaaaaaaaa int) }]int{} /* c */\n\tg(x) /* d */\n\th()\n" ++
            "\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\t_ = func(int) int(nil); /* c */ g(xxx); /* d */ h()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = (func(int) int)(nil) /* c */\n" ++
            "\tg(xxx) /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\t_ = (func(int) int)(nil); /* c */ g(xxx); /* d */ h()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = (func(int) int)(nil) /* c */\n" ++
            "\tg(xxx) /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct { a int; /* c */ bbbb string; /* d */ c int }\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string /* d */\n" ++
            "\tc    int\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct { a int; /* c */ bbbb string }\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int; /* c */ bbbb string\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int; /* c */ bbbb string; d int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string\n\td    int\n" ++
            "}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int /* c */\n\tbbbb string\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int \"t\"; /* c */ bbbb string\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int \"t\" /* c */\n\tbbbb string\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta int /* c */; bbbb string /* d */; e int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string /* d */\n" ++
            "\te    int\n}\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int; /* c */ bbbb string\n)\n",
        .wanted = "package p\n\nvar (\n\ta    int /* c */\n\tbbbb string\n)\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n" ++
            "\ta int \"x\"; /* c */ bbbb string \"yyyyy\"; /* d */ c int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int    \"x\" /* c */\n" ++
            "\tbbbb string \"yyyyy\" /* d */\n\tc    int\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tf() /* c */\n\tggggggg() /* d */\n\th()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tf()       /* c */\n\tggggggg() /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := 1 /* c */\n\tyyyyyy := 2 /* d */\n\tz := 3\n" ++
            "}\n\nvar a = 1 /* c */\nvar bbbbbb = 2 /* d */\nvar c = 3\n",
        .wanted = "package p\n\nfunc f() {\n\tx := 1      /* c */\n\tyyyyyy := 2 /* d */\n" ++
            "\tz := 3\n}\n\nvar a = 1      /* c */\nvar bbbbbb = 2 /* d */\nvar c = 3\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tx     int\n\taaaaa int /* c */\n" ++
            "\tbbbb  string /* d */\n\tc     int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tx     int\n\taaaaa int    /* c */\n" ++
            "\tbbbb  string /* d */\n\tc     int\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar s struct {\n\t\ta    int /* c */\n" ++
            "\t\tbbbb string /* d */\n\t\tc    int\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar s struct {\n\t\ta    int    /* c */\n" ++
            "\t\tbbbb string /* d */\n\t\tc    int\n\t}\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\tA /* c */\n\tBbbbb /* d */\n\tC\n}\n",
        .wanted = "package p\n\ntype T struct {\n\tA     /* c */\n\tBbbbb /* d */\n\tC\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string // d\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int    /* c */\n\tbbbb string // d\n}\n",
    },
    .{
        .source = "package p\n\nconst (\n\ta = iota /* c */\n\tbbbb /* d */\n\tc\n)\n",
        .wanted = "package p\n\nconst (\n\ta    = iota /* c */\n\tbbbb        /* d */\n\tc\n)\n",
    },
    .{
        .source = "package p\n\nvar (\n\ta int /* c */\n\tb string /* d */\n\tc int\n)\n",
        .wanted = "package p\n\nvar (\n\ta int    /* c */\n\tb string /* d */\n\tc int\n)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar (\n\t\ta    int /* c */\n" ++
            "\t\tbbbb string // d\n\t)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tvar (\n\t\ta    int    /* c */\n" ++
            "\t\tbbbb string // d\n\t)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tggggggggggggggggggg() /* c */\n\tg(x) /* d */\n" ++
            "\th()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tggggggggggggggggggg() /* c */\n" ++
            "\tg(x)                  /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n" ++
            "\t_ = gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg() " ++
            "/* c */\n\tg(x) /* d */\n\th()\n}\n",
        .wanted = "package p\n\nfunc f() {\n" ++
            "\t_ = gggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggggg() " ++
            "/* c */\n" ++
            "\tg(x)                                                                             " ++
            "/* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(a int) {\n" ++
            "\t_ = map[interface{ M(aaaaaaaaaa int) }]int{} /* c */\n\tg(x) /* d */\n\th()\n" ++
            "\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n",
        .wanted = "package p\n\nfunc f(a int) {\n" ++
            "\t_ = map[interface{ M(aaaaaaaaaa int) }]int{} /* c */\n" ++
            "\tg(x)                                         /* d */\n\th()\n" ++
            "\thhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhhh()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = (func(int) int)(nil) /* c */\n" ++
            "\tg(xxx) /* d */\n\th()\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = (func(int) int)(nil) /* c */\n" ++
            "\tg(xxx)                   /* d */\n\th()\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string /* d */\n" ++
            "\tc    int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int    /* c */\n\tbbbb string /* d */\n" ++
            "\tc    int\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta    int /* c */\n\tbbbb string /* d */\n" ++
            "\te    int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int    /* c */\n\tbbbb string /* d */\n" ++
            "\te    int\n}\n",
    },
    .{
        .source = "package p\n\ntype T struct {\n\ta    int    \"x\" /* c */\n" ++
            "\tbbbb string \"yyyyy\" /* d */\n\tc    int\n}\n",
        .wanted = "package p\n\ntype T struct {\n\ta    int    \"x\"     /* c */\n" ++
            "\tbbbb string \"yyyyy\" /* d */\n\tc    int\n}\n",
    },
};

const ellipses = [_]FormatCase{
    .{
        .source = "package p\n\nvar _ = g(1.5 ...)\n",
        .wanted = "package p\n\nvar _ = g(1.5...)\n",
    },
    .{ .source = "package p\n\nvar _ = g(x ...)\n", .wanted = "package p\n\nvar _ = g(x...)\n" },
    .{
        .source = "package p\n\nvar _ = g(\"s\" ...)\n",
        .wanted = "package p\n\nvar _ = g(\"s\"...)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(0x1p4 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(0x1p4...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(10e1 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(10e1...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(10i ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(10i...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(1.5 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(1.5...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg('a' ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg('a'...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(\"s\" ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(\"s\"...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(x ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(x...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(10e1 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(10e1...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(1.5 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(1.5...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g('a' ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g('a'...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(x ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(x...)\n}\n",
    },
    .{
        .source = "package p\n\nvar _ = make([]byte, 10 ...)\n",
        .wanted = "package p\n\nvar _ = make([]byte, 10 ...)\n",
    },
    .{ .source = "package p\n\nvar _ = g(1 ...)\n", .wanted = "package p\n\nvar _ = g(1 ...)\n" },
    .{
        .source = "package p\n\nvar _ = g(0x10 ...)\n",
        .wanted = "package p\n\nvar _ = g(0x10 ...)\n",
    },
    .{
        .source = "package p\n\nvar _ = g(x, 07 ...)\n",
        .wanted = "package p\n\nvar _ = g(x, 07 ...)\n",
    },
    .{
        .source = "package p\n\nvar _ = g(0b1 ...)\n",
        .wanted = "package p\n\nvar _ = g(0b1 ...)\n",
    },
    .{
        .source = "package p\n\nvar _ = g(1_000 ...)\n",
        .wanted = "package p\n\nvar _ = g(1_000 ...)\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(07 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(07 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(0 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(0 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(0b1 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(0b1 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(0o7 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(0o7 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(0x10 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(0x10 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(10 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(10 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(1_000 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(1_000 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(07 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(07 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(0 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(0 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(0b1 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(0b1 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(0x10 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(0x10 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(10 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(10 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t_ = g(1_000 ...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t_ = g(1_000 ...)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(10i...)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(10i...)\n}\n",
    },
};

const headers = [_]FormatCase{
    .{
        .source = "package p\n\nfunc f() {\n\tif\n\tx {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor\n\tx {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch\n\tx {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor _, v := range\n\tx {\n\t\t_ = v\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor _, v := range x {\n\t\t_ = v\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x {\n\t} else\n\tif y {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x {\n\t} else if y {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tselect\n\t{\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tselect {}\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface\n{\n\tM()\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg := func\n\t() {}\n\t_ = g\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg := func() {\n\t}\n\t_ = g\n}\n",
    },
    .{ .source = "package p\n\nvar c chan<-\nint\n", .wanted = "package p\n\nvar c chan<- int\n" },
    .{ .source = "package p\n\nvar p *\nint\n", .wanted = "package p\n\nvar p *int\n" },
    .{
        .source = "package p\n\nfunc g(a ...\nint) {}\n",
        .wanted = "package p\n\nfunc g(a ...int) {\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(-\n\t\ty)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(-y)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := ^\n\t\ty\n\t_ = x\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx := ^y\n\t_ = x\n}\n",
    },
    .{ .source = "package p\n\nvar x = m[\n\t1,\n]\n", .wanted = "package p\n\nvar x = m[1]\n" },
    .{
        .source = "package p\n\nvar x = f[\n\tint,\n]\n",
        .wanted = "package p\n\nvar x = f[int]\n",
    },
    .{ .source = "package p\n\nvar x = (\n\ty)\n", .wanted = "package p\n\nvar x = (y)\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch y.(\n\t\ttype) {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch y.(type) {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nvar x = struct\n{}{}\n",
        .wanted = "package p\n\nvar x = struct{}{}\n",
    },
    .{
        .source = "package p\n\nvar f func() (\nint)\n",
        .wanted = "package p\n\nvar f func() int\n",
    },
    .{ .source = "package p\n\nconst\nc = 1\n", .wanted = "package p\n\nconst c = 1\n" },
    .{
        .source = "package p\n\nimport\n\"fmt\"\n\nvar _ = fmt.Println\n",
        .wanted = "package p\n\nimport \"fmt\"\n\nvar _ = fmt.Println\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nL:\n\tgoto\n\tL\n}\n",
        .wanted = "package p\n\nfunc f() {\nL:\n\tgoto L\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\t*\n\t\tp = 1\n}\n",
        .wanted = "package p\n\nfunc f() {\n\t*p = 1\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := &\n\t\tT{}\n\t_ = x\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tx := &T{}\n\t_ = x\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(<-\n\t\tc)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(<-c)\n}\n",
    },
    .{
        .source = "package p\n\nvar a [\n\t2 + 1]int\n",
        .wanted = "package p\n\nvar a [2 + 1]int\n",
    },
    .{
        .source = "package p\n\nfunc\n(r T) M() {}\n",
        .wanted = "package p\n\nfunc (r T) M() {\n}\n",
    },
    .{
        .source = "package p\n\ntype\n(\n\tA int\n)\n",
        .wanted = "package p\n\ntype (\n\tA int\n)\n",
    },
    .{
        .source = "package p\n\nvar\n(\n\ta int\n)\n",
        .wanted = "package p\n\nvar (\n\ta int\n)\n",
    },
    .{
        .source = "package p\n\nfunc (r *\n\tT) M() {}\n",
        .wanted = "package p\n\nfunc (r *T) M() {\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase\n\t\t<-c:\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tselect {\n\tcase <-c:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nL:\n\tfor {\n\t\tgoto\n\t\tL\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\nL:\n\tfor {\n\t\tgoto L\n\t}\n}\n",
    },
    .{ .source = "package p\n\nvar x = [\n\t]int{}\n", .wanted = "package p\n\nvar x = []int{}\n" },
    .{
        .source = "package p\n\nvar x = m[\n\t1 :\n\t2]\n",
        .wanted = "package p\n\nvar x = m[1:2]\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tgoto\n\tL\nL:\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tgoto L\nL:\n}\n",
    },
    .{ .source = "package\np\n", .wanted = "package p\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase\n\t\tc <- 1:\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tselect {\n\tcase c <- 1:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nif ;\nx {}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\nswitch ;\nx {}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor ;\n\tx; {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x := 1;\n\tx > 0 {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x := 1; x > 0 {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch x := 1;\n\tx {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x := 1; x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif ; x {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(n int) {\n\tfor i := 0;\n\ti < n; i++ {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(n int) {\n\tfor i := 0; i < n; i++ {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(n int) {\n\tfor i := 0; i < n;\n\ti++ {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(n int) {\n\tfor i := 0; i < n; i++ {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(v any) {\n\tswitch y := v;\n\tx := y.(type) {\n" ++
            "\tdefault:\n\t\t_ = x\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(v any) {\n\tswitch y := v; x := y.(type) {\n\tdefault:\n" ++
            "\t\t_ = x\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nimport (\n\t.\n\t\"time\"\n)\n\nvar _ = Now\n",
        .wanted = "package p\n\nimport (\n\t. \"time\"\n)\n\nvar _ = Now\n",
    },
    .{
        .source = "package p\n\nimport .\n\t\"time\"\n\nvar _ = Now\n",
        .wanted = "package p\n\nimport . \"time\"\n\nvar _ = Now\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: 1, b:\n\t\t2},\n\t{a: 10, b:\n\t\t3},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: 1, b: 2},\n\t{a: 10, b: 3},\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: 1, b:\n\t\t2},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: 1, b: 2},\n}\n",
    },
    .{ .source = "package p\n\nvar x = T{a:\n\t1}\n", .wanted = "package p\n\nvar x = T{a: 1}\n" },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a:\n`xx`, b:\n2, c:\ntrue},\n\t{a:\n`xx`, b:\n" ++
            "10, c:\ntrue},\n\t{a:\n`xx`, b:\n100, c:\nfalse},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c:   true},\n" ++
            "\t{a: `xx`, b: 10, c:  true},\n\t{a: `xx`, b: 100, c: false},\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: `xx`, b:\n2, c: true},\n\t{a: `xx`, b:\n" ++
            "10, c: true},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c:  true},\n" ++
            "\t{a: `xx`, b: 10, c: true},\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c:\ntrue},\n" ++
            "\t{a: `xx`, b: 10, c:\ntrue},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c: true},\n" ++
            "\t{a: `xx`, b: 10, c: true},\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: 1, b:\n2, c: true},\n" ++
            "\t{a: 1, b: 10, c: true},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: 1, b: 2, c: true},\n" ++
            "\t{a: 1, b: 10, c: true},\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(m map[int]int) {\n\tfor k,\n\t\tv := range m {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(m map[int]int) {\n\tfor k, v := range m {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(m map[int]int) {\n\tfor k, v :=\n\t\trange m {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(m map[int]int) {\n\tfor k, v := range m {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(m map[int]int) {\n\tfor k, v := range\n\t\tm {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(m map[int]int) {\n\tfor k, v := range m {\n" ++
            "\t\t_, _ = k, v\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x := h()\n\tx > 0 {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x := h(); x > 0 {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch x := h()\n\tx {\n\tcase 1:\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x := h(); x {\n\tcase 1:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0\n\ti < 3\n\ti++ {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor i := 0; i < 3; i++ {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0\n\t; i++ {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor i := 0; ; i++ {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor j := 1\n\t; j++ {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor j := 1; ; j++ {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0\n\ti < 3\n\t{\n\t\ti++\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor i := 0; i < 3; {\n\t\ti++\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0;\n\ti < 3; i++ {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tfor i := 0; i < 3; i++ {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x := h();\n\tx > 0 {\n\t\tg()\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x := h(); x > 0 {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c:   true},\n" ++
            "\t{a: `xx`, b: 10, c:  true},\n\t{a: `xx`, b: 100, c: false},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c: true},\n" ++
            "\t{a: `xx`, b: 10, c: true},\n\t{a: `xx`, b: 100, c: false},\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c:  true},\n" ++
            "\t{a: `xx`, b: 10, c: true},\n}\n",
        .wanted = "package p\n\nvar x = []T{\n\t{a: `xx`, b: 2, c: true},\n" ++
            "\t{a: `xx`, b: 10, c: true},\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch x {\n\tcase\n\t\t1:\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tswitch x {\n\tcase\n\t\t1:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg()\nL:\n\tfor {\n\t\tbreak L\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg()\nL:\n\tfor {\n\t\tbreak L\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tgoto /* c */\n\tL\nL:\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tgoto /* c */\n\tL\nL:\n}\n",
    },
    .{
        .source = "package p\n\nvar x = f[\n\tint, string,\n]\n",
        .wanted = "package p\n\nvar x = f[\n\tint, string,\n]\n",
    },
    .{
        .source = "package p\n\nvar x = f(\n\tint,\n)\n",
        .wanted = "package p\n\nvar x = f(\n\tint,\n)\n",
    },
    .{
        .source = "package p\n\nfunc f(x int) {\n\tswitch x {\n\tcase\n\t\t1:\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(x int) {\n\tswitch x {\n\tcase\n\t\t1:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x := 1; x > 0 {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tif x := 1; x > 0 {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(m map[int]int) {\n\tk, v := 1,\n\t\t2\n\t_, _ = k, v\n}\n",
        .wanted = "package p\n\nfunc f(m map[int]int) {\n\tk, v := 1,\n\t\t2\n\t_, _ = k, v\n}\n",
    },
};

const imports = [_]FormatCase{
    .{
        .source = "package p\n\nimport (\n\t\"os\"\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\t\"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"os\"\n\t\"fmt\"\n\n\t\"github.com/x/y\"\n" ++
            "\t\"bytes\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\t\"os\"\n\n\t\"bytes\"\n" ++
            "\t\"github.com/x/y\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"os\" // os\n\t\"fmt\" // fmt\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\" // fmt\n\t\"os\"  // os\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"os\"\n\t// group\n\t\"fmt\"\n\t\"bytes\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"os\"\n\t// group\n\t\"bytes\"\n\t\"fmt\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"a\\\"b\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"a\\\"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t`os`\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\t\"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t_ \"os\"\n\t. \"fmt\"\n\t\"bytes\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"bytes\"\n\t. \"fmt\"\n\t_ \"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"fmt\" // b\n\t\"fmt\" // a\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\" // a\n\t\"fmt\" // b\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"ab\"\n\t\"a\"\n\t\"a/b\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"a/b\"\n\t\"ab\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\tb \"fmt\"\n\ta \"fmt\"\n\t\"fmt\"\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\ta \"fmt\"\n\tb \"fmt\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"fmt\" // one\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\" // one\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t/* c */ \"os\"\n\tx /* d */ \"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\tx \"fmt\" /* d */\n\t/* c */ \"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\tx/* c */\"os\"\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\tx \"os\" /* c */\n)\n",
    },
    .{
        .source = "package p\n\nimport ( // c\n\t\"os\"\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport ( // c\n\t\"fmt\"\n\t\"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport ( /* c */\n\t\"os\"\n\t\"fmt\"\n)\n",
        .wanted = "package p\n\nimport ( /* c */\n\t\"fmt\"\n\t\"os\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"os\"\n\t\"fmt\"\n)\nimport (\n\t\"b\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n\t\"os\"\n)\nimport (\n\t\"a\"\n\t\"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"b\"\n\t\"a\" // a\n\n\t\"d\"\n\t\"c\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\" // a\n\t\"b\"\n\n\t\"c\"\n\t\"d\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t`b\r`\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"\\u00e9\"\n\t\"\xc3\xa9\"\n\t\"z\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"z\"\n\t\"\xc3\xa9\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"b\xe2\x80\xa8\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\xe2\x80\xa8\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"b c\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b c\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"b\\x00\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\\x00\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"b\xef\xbf\xbd\"\n\t\"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\xef\xbf\xbd\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\"b\"; \"a\")\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\"b\"; \"a\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"a\"\n\t\"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\tc \"b\"\n\t_ \"b\"\n\t\"b\"\n\t. \"b\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"b\"\n\t. \"b\"\n\t_ \"b\"\n\tc \"b\"\n)\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"fmt\"\n) // c\n\nvar s = `\n\t\"b\"\n\t\"a\"\n`\n",
        .wanted = "package p\n\nimport (\n\t\"fmt\"\n) // c\n\nvar s = `\n\t\"b\"\n\t\"a\"\n`\n",
    },
    .{
        .source = "package p\n\nimport (\n\t\"os\"\n)\n",
        .wanted = "package p\n\nimport (\n\t\"os\"\n)\n",
    },
};

const labels = [_]FormatCase{
    .{
        .source = "package p\n\nfunc g() {\n\tx()\n\t;\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\n\nL:\n\t;\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx();;\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\nL:\n\t;\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tfor {\n\t\t;\n\tL:\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tfor {\n\n\tL:\n\t\t;\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\nL: ;\n}\n",
        .wanted = "package p\n\nfunc g() {\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\n\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tif true {\n\t\t;\n\tL:\n\t\t;\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tif true {\n\n\tL:\n\t\t;\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tswitch {\n\tcase true:\n\t\t;\n\tL:\n\t\t;\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tswitch {\n\tcase true:\n\n\tL:\n\t\t;\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\t;\n\tx()\nL:\n}\n",
        .wanted = "package p\n\nfunc g() {\n\n\tx()\nL:\n\t;\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\nL:\n\t;\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\nL:\n\t;\n\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\nM:\n\t;\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\nM:\n\t;\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\n\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\n\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tfor {\n\n\tL:\n\t\t;\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tfor {\n\n\tL:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tif true {\n\n\tL:\n\t\t;\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tif true {\n\n\tL:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tswitch {\n\tcase true:\n\n\tL:\n\t\t;\n\t}\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tswitch {\n\tcase true:\n\n\tL:\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\n\tx()\nL:\n\t;\n}\n",
        .wanted = "package p\n\nfunc g() {\n\n\tx()\nL:\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\n\tx()\nL:\n\t;\n\n}\n",
        .wanted = "package p\n\nfunc g() {\n\tx()\nL:\n\n}\n",
    },
    .{
        .source = "package p\n\nfunc g() {\nL:\n\t;\n\tx()\n}\n",
        .wanted = "package p\n\nfunc g() {\nL:\n\t;\n\tx()\n}\n",
    },
};

const signatures = [_]FormatCase{
    .{
        .source = "package p\n\nfunc M(\n\tx int) bool { return true }\n",
        .wanted = "package p\n\nfunc M(\n\tx int) bool {\n\treturn true\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(v any) {\n\t_ = v.\n\t\t(int)\n}\n",
        .wanted = "package p\n\nfunc f(v any) {\n\t_ = v.(int)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(v any) {\n\tswitch v.\n\t(type) {\n\t}\n}\n",
        .wanted = "package p\n\nfunc f(v any) {\n\tswitch v.(type) {\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(v any) {\n\t_ = v.(\n\t\tint)\n}\n",
        .wanted = "package p\n\nfunc f(v any) {\n\t_ = v.(int)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\ng(); /* c */ (x)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\ng(); /* c */\n(x)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg(1, string(nil)); /* c */ (any)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(1, string(nil)) /* c */\n\t(any)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\ng(1, string(nil)); /* c */ (any)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg(1, string(nil)) /* c */\n\t(any)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\ng(); /* c */ (x)(nil)\n}",
        .wanted = "package p\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\ntype a int\nfunc f() {\ng(); /* c */ (x)(nil)\n}\n",
        .wanted = "package p\n\ntype a int\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc h() { x(); y() }\nfunc f() {\n\tg(); /* c */ (x)(nil)\n}\n",
        .wanted = "package p\n\nfunc h() { x(); y() }\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nvar z <- chan int\nfunc f() {\n\tg(); /* c */ (x)(nil)\n}\n",
        .wanted = "package p\n\nvar z <-chan int\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\ng(); (x)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg()\n\t(x)(nil)\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM(\n\t\tx int) bool\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM(\n\t\tx int) bool\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM(\n\t\tx int,\n\t) bool\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM(\n\t\tx int,\n\t) bool\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM(x int,\n\t\ty int) bool\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM(x int,\n\t\ty int) bool\n}\n",
    },
    .{
        .source = "package p\n\ntype F func(\n\tx int) bool\n",
        .wanted = "package p\n\ntype F func(\n\tx int) bool\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM(x int) (\n\t\tbool, error)\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM(x int) (\n\t\tbool, error)\n}\n",
    },
    .{
        .source = "package p\n\nvar _ = struct {\n\tf func(\n\t\tx int) bool\n}{}\n",
        .wanted = "package p\n\nvar _ = struct {\n\tf func(\n\t\tx int) bool\n}{}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM( // c\n\t\tx int) bool\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM( // c\n\t\tx int) bool\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tN() int\n\tM(\n\t\tx int) bool\n\tO()\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tN() int\n\tM(\n\t\tx int) bool\n\tO()\n}\n",
    },
    .{
        .source = "package p\n\ntype I interface {\n\tM(\n\t\tx int, y int) bool\n}\n",
        .wanted = "package p\n\ntype I interface {\n\tM(\n\t\tx int, y int) bool\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg() /* c */\n\t(x)(nil)\n}\n",
    },
};

const type_braces = [_]FormatCase{
    .{
        .source = "package p\n\nfunc f() {\n\tg([]any{struct{ /* c */ A, B int }{1, 2}})\n}\n",
        .wanted = "package p\n\nfunc f() {\n\tg([]any{struct { /* c */ A, B int\n\t}{1, 2}})\n}\n",
    },
    .{
        .source = "package p\n\nvar x = []any{(*interface{ /* c */ M() })(nil)}\n",
        .wanted = "package p\n\nvar x = []any{(*interface { /* c */ M()\n})(nil)}\n",
    },
    .{
        .source = "package p\n\nvar x = []any{struct{ /* c */ X, Y int }{1, 2}}\n",
        .wanted = "package p\n\nvar x = []any{struct { /* c */ X, Y int\n}{1, 2}}\n",
    },
    .{
        .source = "package p\n\nvar x = T{f: func() any { return struct{ /* c */ A int }{1} }}\n",
        .wanted = "package p\n\nvar x = T{f: func() any { return struct { /* c */\n\tA int\n" ++
            "}{1} }}\n",
    },
    .{
        .source = "package p\n\nvar x = map[string]any{\"k\": struct{ /* c */ A int }{1}}\n",
        .wanted = "package p\n\nvar x = map[string]any{\"k\": struct { /* c */ A int\n}{1}}\n",
    },
    .{
        .source = "package p\n\nvar x = struct{ /* c */ A int }{1}\n",
        .wanted = "package p\n\nvar x = struct { /* c */\n\tA int\n}{1}\n",
    },
    .{
        .source = "package p\n\nvar x = T{f: func() any { return struct { /* c */\n\tA int\n" ++
            "}{1} }}\n",
        .wanted = "package p\n\nvar x = T{f: func() any {\n\treturn struct { /* c */\n" ++
            "\t\tA int\n\t}{1}\n}}\n",
    },
};

const directives_refused = [_][]const u8{
    "package p\n\n //line x.go:5 y\nvar a=1\n",
    "package p\n\n //line x.go:1:0\nvar a=1\n",
    "package p\n\nvar a=1\n\t//line :0\n\n\tvar b=2\n",
    "package p\n\n // a\n //line x.go:0\nfunc f() {}\n",
    "package p\n\n// a\n //line x.go:0\nfunc f() {}\n",
    "package p\n\nfunc f() {\n\tg()\n}\n\t//line x.go:0",
    "package p\n\n //line x.go:abc\nvar a = 1\n",
    "package p\n\n //line x.go:0\nvar a = 1\n",
    "package p\n\n\t//line x.go:0\nvar a = 1\n",
};

const label_count: u32 = 4_100;
const nested_bytes_max: u32 = 1 << 20;
const nested_counts = [_]u32{ 255, 256, 257, 300, 513, 600 };
const nested_shapes = [_]Nested{
    .{ .close = "}", .open = "_ = func() {" },
    .{ .close = "}", .open = "for {" },
    .{ .close = "}", .open = "if x {" },
    .{ .close = "}", .open = "select {\ndefault:" },
    .{ .close = "}", .open = "switch {\ncase x:" },
    .{ .close = "}", .open = "{" },
};

const paren_depth_max: u32 = 8_192;

fn expect_layouts(cases: []const FormatCase) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (cases) |*case| {
        errdefer std.debug.print("source:\n{s}\n", .{case.source});

        try held.format(case.source, &out);
        try std.testing.expectEqualStrings(case.wanted, out.const_slice());
    }
}

fn lines_push(out: *Buffer, text: []const u8, tabs: u32) error{Overflow}!void {
    assert(text.len > 0);
    assert(tabs < out.capacity());

    var lines = std.mem.splitScalar(u8, text, '\n');

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;

        for (0..tabs) |_| try out.push_byte('\t');

        try out.push(line);
        try out.push_byte('\n');
    }
}

test "a block comment beside a comma or a parenthesis keeps its place" {
    try expect_layouts(&arguments);
}

test "a blank line in front of a closing brace stays only where gofmt keeps it" {
    try expect_layouts(&blank_closes);
}

test "a one line body is measured from the column its signature starts in" {
    try expect_layouts(&bodies);
}

test "trailing comments share a column until a line ends the run" {
    try expect_layouts(&comment_columns);
}

test "build constraints are written from the expression they spell" {
    try expect_layouts(&constraints);
}

test "the names, types, and values of a group share their columns" {
    try expect_layouts(&declaration_columns);
}

test "a line directive keeps the column it starts in" {
    try expect_layouts(&directives);
}

test "a doc comment is laid out from the blocks it holds" {
    try expect_layouts(&doc_comments);
}

test "a comment behind a dropped semicolon stays on the line of its statement" {
    try expect_layouts(&dropped_semicolons);
}

test "an ellipsis keeps its blank behind an integer alone" {
    try expect_layouts(&ellipses);
}

test "a header written over several lines is joined and keeps its semicolons" {
    try expect_layouts(&headers);
}

test "the specs of an import group are sorted by path, name, and comment" {
    try expect_layouts(&imports);
}

test "a label keeps an empty statement only where gofmt does" {
    try expect_layouts(&labels);
}

test "a line break behind the parenthesis of a signature stays in an interface" {
    try expect_layouts(&signatures);
}

test "a comment behind the brace of a type stays beside it inside an expression" {
    try expect_layouts(&type_braces);
}

test "a line directive that would turn invalid in the first column is refused" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    for (directives_refused) |source| {
        errdefer std.debug.print("source:\n{s}\n", .{source});

        try std.testing.expectError(error.SourceInvalid, held.format(source, &out));
        try std.testing.expect(out.empty());
    }
}

test "blocks nested hundreds deep keep one tab for each level" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var source: Buffer = try .init(gpa, nested_bytes_max);
    defer source.deinit(gpa);

    var wanted: Buffer = try .init(gpa, nested_bytes_max);
    defer wanted.deinit(gpa);

    for (&nested_shapes) |*shape| {
        for (nested_counts) |count| {
            errdefer std.debug.print("{s} {d} deep\n", .{ shape.open, count });

            try shape.push(.{ .count = count, .is_indented = false }, &source);
            try shape.push(.{ .count = count, .is_indented = true }, &wanted);
            try held.format(source.const_slice(), &out);
            try std.testing.expectEqualStrings(wanted.const_slice(), out.const_slice());
        }
    }
}

test "parentheses nested past the limit report their depth" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var source: Buffer = try .init(gpa, nested_bytes_max);
    defer source.deinit(gpa);

    const deepest: Parenthesized = .{ .count = paren_depth_max };
    const deeper: Parenthesized = .{ .count = paren_depth_max + 1 };

    try deepest.push(&source);
    try held.format(source.const_slice(), &out);
    try std.testing.expectEqualStrings("package p\n\nvar x = (1)\n", out.const_slice());
    try deeper.push(&source);
    try std.testing.expectError(error.DepthExceeded, held.format(source.const_slice(), &out));
}

test "thousands of labels in a row stand on their own lines" {
    const gpa = std.testing.allocator;
    var held: Held = undefined;

    try held.init(gpa);
    defer held.deinit(gpa);

    var out: Buffer = try .init(gpa, out_bytes_max);
    defer out.deinit(gpa);

    var source: Buffer = try .init(gpa, nested_bytes_max);
    defer source.deinit(gpa);

    try source.push("package p\n\nfunc f() {\n");

    for (0..label_count) |index| try source.print("L{d}:\n", .{index});

    try source.push("}\n");
    try held.format(source.const_slice(), &out);
    try std.testing.expectEqualStrings(source.const_slice(), out.const_slice());
}
