const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "type arguments of the last call break before the chain does" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { return host.a.sw().get<{ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: " ++
                "string }>(); }\n",
            .wanted =
            \\function f() {
            \\    return host.a.sw().get<{
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\    }>();
            \\}
            \\
            ,
        },
        .{
            .source = "const xxxxx = host.a.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>();\n",
            .wanted =
            \\const xxxxx = host.a.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>();
            \\
            ,
        },
        .{
            .source = "const xxxxx = host.sw().b().get<{ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>();\n",
            .wanted =
            \\const xxxxx = host.sw().b().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>();
            \\
            ,
        },
        .{
            .source = "const x = host.sw().b().c.get<{\n a: b }>();\n",
            .wanted =
            \\const x = host.sw().b().c.get<{
            \\    a: b;
            \\}>();
            \\
            ,
        },
        .{
            .source = "function f() { return host.sw(a).get<{ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: " ++
                "string }>({ a: 1 }); }\n",
            .wanted =
            \\function f() {
            \\    return host.sw(a).get<{
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\    }>({ a: 1 });
            \\}
            \\
            ,
        },
        .{
            .source = "const x = host.sw().get<A<{\n a: b }>>();\n",
            .wanted =
            \\const x = host.sw().get<
            \\    A<{
            \\        a: b;
            \\    }>
            \\>();
            \\
            ,
        },
        .{
            .source = "host.sw().get<Aaaaaaaaa<aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Bbbbbbbbbbbbbbbbbbbbbbb>>(a).c;\n",
            .wanted = "host\n" ++
                "    .sw()\n" ++
                "    .get<\n" ++
                "        Aaaaaaaaa<aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Bbbbbbbbbbbbbbbbbbbbbbb>\n" ++
                "    >(a).c;\n",
        },
        .{
            .source = "const xxxxx = host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>(a).c;\n",
            .wanted =
            \\const xxxxx = host.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>(a).c;
            \\
            ,
        },
        .{
            .source = "const x = host.sw().b().get<{\n a: b } | null>();\n",
            .wanted =
            \\const x = host.sw().b().get<{
            \\    a: b;
            \\} | null>();
            \\
            ,
        },
        .{
            .source = "host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>().c;\n",
            .wanted =
            \\host.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>().c;
            \\
            ,
        },
        .{
            .source = "const xxxxx = host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaaaaaaaaaaaa: string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>(() => " ++
                "{});\n",
            .wanted =
            \\const xxxxx = host.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>(() => {});
            \\
            ,
        },
        .{
            .source = "const xxxxx = host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>().c;\n",
            .wanted =
            \\const xxxxx = host.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>().c;
            \\
            ,
        },
        .{
            .source = "function f() { return this.host.sw().get<{ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>(); }\n",
            .wanted =
            \\function f() {
            \\    return this.host.sw().get<{
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\    }>();
            \\}
            \\
            ,
        },
        .{
            .source = "this.host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>();\n",
            .wanted =
            \\this.host.sw().get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>();
            \\
            ,
        },
        .{
            .source = "const x = host.sw().b().get<A, {\n a: b }>();\n",
            .wanted =
            \\const x = host.sw().b().get<
            \\    A,
            \\    {
            \\        a: b;
            \\    }
            \\>();
            \\
            ,
        },
        .{
            .source = "function f() { return host.sw().get<{ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: " ++
                "string; bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>().c; }\n",
            .wanted =
            \\function f() {
            \\    return host.sw().get<{
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\    }>().c;
            \\}
            \\
            ,
        },
        .{
            .source = "x = () => host.sw().b().get<{\n a: b }>();\n",
            .wanted =
            \\x = () =>
            \\    host.sw().b().get<{
            \\        a: b;
            \\    }>();
            \\
            ,
        },
        .{
            .source = "const xxxxx = host.sw(a).get<{ " ++
                "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string; " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string }>({ a: 1 });\n",
            .wanted =
            \\const xxxxx = host.sw(a).get<{
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: string;
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbb: string;
            \\}>({ a: 1 });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain behind another call is measured without the last arguments" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "abcde.runIf(Number(major) <= 20).each(a)(ccccccccccccccccccccccccccccccc" ++
                "cccccccccccccccccc, ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\abcde.runIf(Number(major) <= 20).each(a)(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "x.b(c).each([\"threads\", \"forks\", " ++
                "\"vmThreads\"])(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\x.b(c).each(["threads", "forks", "vmThreads"])(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "itt.skipIf(!a).each([\"threads\", \"forks\", " ++
                "\"vmThreads\"])(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\itt.skipIf(!a).each(["threads", "forks", "vmThreads"])(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "itt.b(c).each(a)(\"importing from network in " ++
                "%saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", async (pool) => { " ++
                "a; });\n",
            .wanted =
            \\itt.b(c).each(a)(
            \\    "importing from network in %saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\    async (pool) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "x.runIf(Number(major) <= 20).each([\"threads\", \"forks\", " ++
                "\"vmThreads\"])(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\x.runIf(Number(major) <= 20).each(["threads", "forks", "vmThreads"])(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "itt.skipIf(!a).each(a)(ccccccccccccccccccccccccccccccccccccccccccccccccc" ++
                ", ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\itt.skipIf(!a).each(a)(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "describe.runIf(Number(major) <= 20).each(a)(\"importing from network in " ++
                "%saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", async (pool) => { " ++
                "a; });\n",
            .wanted =
            \\describe.runIf(Number(major) <= 20).each(a)(
            \\    "importing from network in %saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\    async (pool) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "it.b(c).each(a)(\"importing from network in " ++
                "%saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", async (pool) => { " ++
                "a; });\n",
            .wanted =
            \\it.b(c).each(a)(
            \\    "importing from network in %saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\    async (pool) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "itt.b(c).each([\"threads\", \"forks\", \"vmThreads\"])(\"importing from " ++
                "network in %saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\", async " ++
                "(pool) => { a; });\n",
            .wanted =
            \\itt.b(c).each(["threads", "forks", "vmThreads"])(
            \\    "importing from network in %saaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            \\    async (pool) => {
            \\        a;
            \\    },
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain behind another call is measured without the last arguments in typescript" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "describe.b(c).for([\"vmThreads\", \"vmForks\"] as " ++
                "const)(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\describe.b(c).for(["vmThreads", "vmForks"] as const)(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "test.b(c).for([\"vmThreads\", \"vmForks\"] as " ++
                "const)(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\test.b(c).for(["vmThreads", "vmForks"] as const)(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
        .{
            .source = "a.skipIf(!a).for([\"vmThreads\", \"vmForks\"] as " ++
                "const)(ccccccccccccccccccccccccccccccccccccccccccccccccc, " ++
                "ddddddddddddddddddddddddddd);\n",
            .wanted =
            \\a.skipIf(!a).for(["vmThreads", "vmForks"] as const)(
            \\    ccccccccccccccccccccccccccccccccccccccccccccccccc,
            \\    ddddddddddddddddddddddddddd,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in nested arrow bodies counts every body around it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async () => { await page.evaluate(() => window.builtins.setTimeout(() " ++
                "=> document.querySelector(\"#toggqqq\")!.setAttribute(\"aria-expanded\"," ++
                " \"true\"), 1000)); };\n",
            .wanted =
            \\async () => {
            \\    await page.evaluate(() =>
            \\        window.builtins.setTimeout(
            \\            () =>
            \\                document
            \\                    .querySelector("#toggqqq")!
            \\                    .setAttribute("aria-expanded", "true"),
            \\            1000,
            \\        ),
            \\    );
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { await page.evaluate(() => window.builtins.setTimeout(() " ++
                "=> document.querySelector(\"#toggqq\")!.setAttribute(\"aria-expanded\", " ++
                "\"true\"), 1000)); };\n",
            .wanted =
            \\async () => {
            \\    await page.evaluate(() =>
            \\        window.builtins.setTimeout(
            \\            () =>
            \\                document
            \\                    .querySelector("#toggqq")!
            \\                    .setAttribute("aria-expanded", "true"),
            \\            1000,
            \\        ),
            \\    );
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a cast to a union starts behind the chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = db.prepare(\"SELECT version FROM " ++
                "schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq\").get() as { version: number " ++
                "}[\"a\"];\n",
            .wanted =
            \\x = db
            \\    .prepare("SELECT version FROM schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq")
            \\    .get() as { version: number }["a"];
            \\
            ,
        },
        .{
            .source = "f(() => db.prepare(\"SELECT version FROM schema_versionqqq\").get() as " ++
                "Array<{ version: number }>);\n",
            .wanted =
            \\f(
            \\    () =>
            \\        db.prepare("SELECT version FROM schema_versionqqq").get() as Array<{
            \\            version: number;
            \\        }>,
            \\);
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM schema_versionqqq\").get() as " ++
                "Array<{ version: number }>, a);\n",
            .wanted =
            \\f(
            \\    db.prepare("SELECT version FROM schema_versionqqq").get() as Array<{
            \\        version: number;
            \\    }>,
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM " ++
                "schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq\").get() as { version: number " ++
                "}, a);\n",
            .wanted =
            \\f(
            \\    db
            \\        .prepare("SELECT version FROM schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq")
            \\        .get() as { version: number },
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM " ++
                "schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq\").get() as { version: " ++
                "number; aaaaaaaaaaaaaaaaaaa: string }, a);\n",
            .wanted =
            \\f(
            \\    db
            \\        .prepare("SELECT version FROM schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq")
            \\        .get() as { version: number; aaaaaaaaaaaaaaaaaaa: string },
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "const versionRow = (() => { return db.prepare(\"SELECT version FROM " ++
                "schema_version\").get() as Array<{ version: number }>; })();\n",
            .wanted =
            \\const versionRow = (() => {
            \\    return db.prepare("SELECT version FROM schema_version").get() as Array<{
            \\        version: number;
            \\    }>;
            \\})();
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM schema_versionqqqqqq\").get() as " ++
                "Array<{ version: number }>, a);\n",
            .wanted =
            \\f(
            \\    db.prepare("SELECT version FROM schema_versionqqqqqq").get() as Array<{
            \\        version: number;
            \\    }>,
            \\    a,
            \\);
            \\
            ,
        },
        .{
            .source = "x = db.prepare(\"SELECT version FROM schema_version\").get() as Array<{ " ++
                "version: number }>;\n",
            .wanted =
            \\x = db.prepare("SELECT version FROM schema_version").get() as Array<{
            \\    version: number;
            \\}>;
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM schema_versionqqqqqqqqq\").get() as " ++
                "Array<{ version: number }>);\n",
            .wanted =
            \\f(
            \\    db.prepare("SELECT version FROM schema_versionqqqqqqqqq").get() as Array<{
            \\        version: number;
            \\    }>,
            \\);
            \\
            ,
        },
        .{
            .source = "f(db.prepare(\"SELECT version FROM " ++
                "schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq\").get() as { version: " ++
                "number; aaaaaaaaaaaaaaaaaaa: string });\n",
            .wanted =
            \\f(
            \\    db
            \\        .prepare("SELECT version FROM schema_versionqqqqqqqqqqqqqqqqqqqqqqqqqqq")
            \\        .get() as { version: number; aaaaaaaaaaaaaaaaaaa: string },
            \\);
            \\
            ,
        },
        .{
            .source = "x = db.prepare(\"SELECT version FROM schema_versionqqq\").get() as " ++
                "Array<{ version: number }>;\n",
            .wanted =
            \\x = db.prepare("SELECT version FROM schema_versionqqq").get() as Array<{
            \\    version: number;
            \\}>;
            \\
            ,
        },
        .{
            .source = "const versionRow = (() => { return db.prepare(\"SELECT version FROM " ++
                "schema_versionqqq\").get() as Array<{ version: number }>; })();\n",
            .wanted =
            \\const versionRow = (() => {
            \\    return db.prepare("SELECT version FROM schema_versionqqq").get() as Array<{
            \\        version: number;
            \\    }>;
            \\})();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("source: {s}\n", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}
