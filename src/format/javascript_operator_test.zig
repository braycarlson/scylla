const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "an operand below another operator is indented once" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = q && a < currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >> " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a <
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >>
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;
            \\
            ,
        },
        .{
            .source = "x = q && a < currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] << " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a <
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] <<
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;
            \\
            ,
        },
        .{
            .source = "x = q && a === currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] + " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a ===
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] +
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;
            \\
            ,
        },
        .{
            .source = "x = q && a & currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >> " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a &
            \\        (currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >>
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt);
            \\
            ,
        },
        .{
            .source = "x = q && a + currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] * " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a +
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] *
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;
            \\
            ,
        },
        .{
            .source = "x = q && a === currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] < " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;\n",
            .wanted =
            \\x =
            \\    q &&
            \\    a ===
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] <
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operator behind a broken operand stays on the last line that has room" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a === currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] + " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;\n",
            .wanted =
            \\x =
            \\    a ===
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] +
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;
            \\
            ,
        },
        .{
            .source = "x = a < currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >> " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;\n",
            .wanted =
            \\x =
            \\    a <
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] >>
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;
            \\
            ,
        },
        .{
            .source = "x = a & (currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] + " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt) && z;\n",
            .wanted =
            \\x =
            \\    a &
            \\        (currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] +
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt) && z;
            \\
            ,
        },
        .{
            .source = "x = (c & a) === currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] + " ++
                "PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;\n",
            .wanted =
            \\x =
            \\    (c & a) ===
            \\        currentViewwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww[PREORDER] +
            \\            PreOrderHookFlags.NumberOfInitHooksCalledShiftttttttt && z;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the target of an assignment breaks without indenting its value" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "db.transaction(\"test-object-store\").objectStore(\"test-object-store\")" ++
                ".get(1).onsuccess = function (event) { " ++
                "expect(zone).toBeDirectChildOf(testZone); };\n",
            .wanted = "db.transaction(\"test-object-store\").objectStore(\"test-object-store\")" ++
                ".get(1).onsuccess =\n" ++
                "    function (event) {\n" ++
                "        expect(zone).toBeDirectChildOf(testZone);\n" ++
                "    };\n",
        },
        .{
            .source = "database.transaction(\"test-object-store\").objectStore(\"test-object-st" ++
                "ore\").get(1).onsuccess = function (event) { " ++
                "expect(zone).toBeDirectChildOf(testZone); };\n",
            .wanted =
            \\database
            \\    .transaction("test-object-store")
            \\    .objectStore("test-object-store")
            \\    .get(1).onsuccess = function (event) {
            \\    expect(zone).toBeDirectChildOf(testZone);
            \\};
            \\
            ,
        },
        .{
            .source = "{ { db.transaction(\"test-object-store\").objectStore(\"test-object-stor" ++
                "e\").get(1).onsuccess = function (event) { " ++
                "expect(zone).toBeDirectChildOf(testZone); }; } }\n",
            .wanted =
            \\{
            \\    {
            \\        db
            \\            .transaction("test-object-store")
            \\            .objectStore("test-object-store")
            \\            .get(1).onsuccess = function (event) {
            \\            expect(zone).toBeDirectChildOf(testZone);
            \\        };
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "db.transaction(\"test-object-store\").objectStore(\"test-object-store\")" ++
                ".get(1111111111111111111).onsuccess = aaaaaaa;\n",
            .wanted =
            \\db
            \\    .transaction("test-object-store")
            \\    .objectStore("test-object-store")
            \\    .get(1111111111111111111).onsuccess = aaaaaaa;
            \\
            ,
        },
        .{
            .source = "db.transaction(\"test-object-store\").objectStore(\"test-object-store\")" ++
                ".get(1).onsuccesssssssssssssssssssssssss += b(c);\n",
            .wanted =
            \\db
            \\    .transaction("test-object-store")
            \\    .objectStore("test-object-store")
            \\    .get(1).onsuccesssssssssssssssssssssssss += b(c);
            \\
            ,
        },
        .{
            .source = "db.transaction(\"test-object-store\").objectStore(\"test-object-store\")" ++
                ".get(11111111111111111111111111111111);\n",
            .wanted =
            \\db.transaction("test-object-store")
            \\    .objectStore("test-object-store")
            \\    .get(11111111111111111111111111111111);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence that is assigned inside parentheses starts its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a || (root.underscore = ((_ = " ++
                "load(\"../vendor/underscore/underscoreeeee.js\") || root._), _._ || _));\n",
            .wanted =
            \\x =
            \\    a ||
            \\    (root.underscore =
            \\        ((_ = load("../vendor/underscore/underscoreeeee.js") || root._), _._ || _));
            \\
            ,
        },
        .{
            .source = "f((root.underscore = ((_ = load(\"../vendor/underscore/underscoreeeee.js" ++
                "\") || root._), b)));\n",
            .wanted =
            \\f(
            \\    (root.underscore =
            \\        ((_ = load("../vendor/underscore/underscoreeeee.js") || root._), b)),
            \\);
            \\
            ,
        },
        .{
            .source = "x = [a, (root.underscore = (b, (_ = " ++
                "load(\"../vendor/underscore/underscoreeeee.js\") || root._)))];\n",
            .wanted =
            \\x = [
            \\    a,
            \\    (root.underscore =
            \\        (b, (_ = load("../vendor/underscore/underscoreeeee.js") || root._))),
            \\];
            \\
            ,
        },
        .{
            .source = "{ { x = a || (root.underscore = ((_ = " ++
                "load(\"../vendor/underscore/underscoreeeee.js\") || root._), _._ || " ++
                "_)); } }\n",
            .wanted =
            \\{
            \\    {
            \\        x =
            \\            a ||
            \\            (root.underscore =
            \\                ((_ = load("../vendor/underscore/underscoreeeee.js") || root._),
            \\                _._ || _));
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "if ((root.underscore = ((_ = load(\"../vendor/underscore/underscoreeeee." ++
                "js\") || root._), b(c), d))) b;\n",
            .wanted =
            \\if (
            \\    (root.underscore =
            \\        ((_ = load("../vendor/underscore/underscoreeeee.js") || root._), b(c), d))
            \\)
            \\    b;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member that is too long breaks inside the brackets of a lookup" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = rule.messages[wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwwwwwwwwwwwwww.messageId];\n",
            .wanted =
            \\x =
            \\    rule.messages[
            \\        wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww
            \\            .messageId
            \\    ];
            \\
            ,
        },
        .{
            .source = "x = rule[wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwwwww.messageId](a);\n",
            .wanted =
            \\x =
            \\    rule[
            \\        wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww
            \\            .messageId
            \\    ](a);
            \\
            ,
        },
        .{
            .source = "f(rule[wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwww?.message]);\n",
            .wanted =
            \\f(
            \\    rule[
            \\        wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww
            \\            ?.message
            \\    ],
            \\);
            \\
            ,
        },
        .{
            .source = "f(wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwww.messageId);\n",
            .wanted = "f(\n" ++
                "    wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwww.messageId,\n" ++
                ");\n",
        },
        .{
            .source = "rule[wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwww.messageId] = a;\n",
            .wanted = "rule[\n" ++
                "    wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwww.messageId\n" ++
                "] = a;\n",
        },
        .{
            .source = "rule[this.wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwwwwww.message] = a;\n",
            .wanted = "rule[\n" ++
                "    this.wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwwwww.message\n" ++
                "] = a;\n",
        },
        .{
            .source = "x = { [wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwwwww.messageId]: a };\n",
            .wanted = "x = {\n" ++
                "    [wwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwwww" ++
                "wwwwwwwwwww.messageId]:\n" ++
                "        a,\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a callback in front of other arguments does not part the chain before it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async () => { const result = await " ++
                "page.locator(\"#target\").evaluate(async (element, { double }) => { " ++
                "return await double(+element.textContent); }, { a: 1 }); };\n",
            .wanted =
            \\async () => {
            \\    const result = await page.locator("#target").evaluate(
            \\        async (element, { double }) => {
            \\            return await double(+element.textContent);
            \\        },
            \\        { a: 1 },
            \\    );
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const result = await " ++
                "page.locator(\"#target\").evaluate(async (element, { double }) => { " ++
                "return await double(+element.textContent); }, x, { exposeFunctions: " ++
                "true }); };\n",
            .wanted =
            \\async () => {
            \\    const result = await page.locator("#target").evaluate(
            \\        async (element, { double }) => {
            \\            return await double(+element.textContent);
            \\        },
            \\        x,
            \\        { exposeFunctions: true },
            \\    );
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const result = await " ++
                "page.locator(\"#target\").evaluate(async (element, { double }) => { " ++
                "return await double(+element.textContent); }, [a]); };\n",
            .wanted =
            \\async () => {
            \\    const result = await page.locator("#target").evaluate(
            \\        async (element, { double }) => {
            \\            return await double(+element.textContent);
            \\        },
            \\        [a],
            \\    );
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const result = await " ++
                "page.locator(\"#target\").evaluate(async (element, { double }) => { " ++
                "return await double(+element.textContent); }, x); };\n",
            .wanted =
            \\async () => {
            \\    const result = await page
            \\        .locator("#target")
            \\        .evaluate(async (element, { double }) => {
            \\            return await double(+element.textContent);
            \\        }, x);
            \\};
            \\
            ,
        },
        .{
            .source = "async () => { const result = await " ++
                "page.locator(\"#target\").evaluate(async (element, { double }) => { " ++
                "return await double(+element.textContent); }, { a: 1 }, { b: 2 }); };\n",
            .wanted =
            \\async () => {
            \\    const result = await page.locator("#target").evaluate(
            \\        async (element, { double }) => {
            \\            return await double(+element.textContent);
            \\        },
            \\        { a: 1 },
            \\        { b: 2 },
            \\    );
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a lookup behind an asserted call starts the next line of the chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const response = await this.routerrrrrrrrrr.handlers.get(pathWithSearch)" ++
                "![fulfillSymbol].call(null, request);\n",
            .wanted =
            \\const response = await this.routerrrrrrrrrr.handlers
            \\    .get(pathWithSearch)!
            \\    [fulfillSymbol].call(null, request);
            \\
            ,
        },
        .{
            .source = "x = this.routerrrrrrrrrr.handlers.get(pathWithSearch)![fulfillSymbol].ca" ++
                "ll(null, request).then(aaaaaaaa);\n",
            .wanted =
            \\x = this.routerrrrrrrrrr.handlers
            \\    .get(pathWithSearch)!
            \\    [fulfillSymbol].call(null, request)
            \\    .then(aaaaaaaa);
            \\
            ,
        },
        .{
            .source = "x = this.routerrrrrrrrrr.handlers.get(pathWithSearch)![0].call(null, " ++
                "request).then(aaaaaaaaaaaaaaaaa);\n",
            .wanted =
            \\x = this.routerrrrrrrrrr.handlers
            \\    .get(pathWithSearch)![0]
            \\    .call(null, request)
            \\    .then(aaaaaaaaaaaaaaaaa);
            \\
            ,
        },
        .{
            .source = "x = wwwwwwwwwwwww.aaaaaaaaaaaaaaaaaaaaa.get(pathWithSearch)![b]!.call(nu" ++
                "ll, request).then(aaaaaaaaaaaa);\n",
            .wanted =
            \\x = wwwwwwwwwwwww.aaaaaaaaaaaaaaaaaaaaa
            \\    .get(pathWithSearch)!
            \\    [b]!.call(null, request)
            \\    .then(aaaaaaaaaaaa);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence keeps no line break of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = r || (r.l = (a,\nb));\n",
            .wanted =
            \\x = r || (r.l = (a, b));
            \\
            ,
        },
        .{
            .source = "x = typeof (a,\nb);\n",
            .wanted =
            \\x = typeof (a, b);
            \\
            ,
        },
        .{
            .source = "f(void (\na,\nb\n), c);\n",
            .wanted =
            \\f(void (a, b), c);
            \\
            ,
        },
        .{
            .source = "x = (a,\nb)();\n",
            .wanted =
            \\x = (a, b)();
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the condition of a header is laid out like the clauses of a loop" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { if (aaaaaaaaaaaaaaaaaaaaaaaaaa * " ++
                "(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) + " ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeee) b; }\n",
            .wanted =
            \\function f() {
            \\    if (
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa *
            \\            (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) +
            \\        eeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    )
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { while (q && aaaaaaaaaaaaaaaaaaaaaaaaaa * " ++
                "(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) + " ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeee) b; }\n",
            .wanted =
            \\function f() {
            \\    while (
            \\        q &&
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa *
            \\            (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) +
            \\            eeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    )
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { while (aaaaaaaaaaaaaaaaaaaaaaaaaa * " ++
                "(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) + " ++
                "eeeeeeeeeeeeeeeeeeeeeeeeeeeeee && q) b; }\n",
            .wanted =
            \\function f() {
            \\    while (
            \\        aaaaaaaaaaaaaaaaaaaaaaaaaa *
            \\            (bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb << cccccccccccccccccccccccccccccc) +
            \\            eeeeeeeeeeeeeeeeeeeeeeeeeeeeee &&
            \\        q
            \\    )
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "if (isArrayEqual(this.directiveLikeUsages.aaaaa, " ++
                "previousSymbol.directiveLikes, isDirectiveUnaffectedByAnything) === " ++
                "g(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "c_ddd)) b;\n",
            .wanted =
            \\if (
            \\    isArrayEqual(
            \\        this.directiveLikeUsages.aaaaa,
            \\        previousSymbol.directiveLikes,
            \\        isDirectiveUnaffectedByAnything,
            \\    ) === g(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c_ddd)
            \\)
            \\    b;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an awaited chain counts what follows its parentheses" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async function f() { x = (await " ++
                "this._endpoint.acquireTokenizer().tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrr)) ?? 0; }\n",
            .wanted =
            \\async function f() {
            \\    x =
            \\        (await this._endpoint
            \\            .acquireTokenizer()
            \\            .tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr)) ?? 0;
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { x = (await " ++
                "this._endpoint.acquireTokenizer().tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrrrr)) ?? 0; }\n",
            .wanted =
            \\async function f() {
            \\    x =
            \\        (await this._endpoint
            \\            .acquireTokenizer()
            \\            .tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr)) ?? 0;
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { return (await " ++
                "this._endpoint.acquireTokenizer().tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrr)) + 1; }\n",
            .wanted =
            \\async function f() {
            \\    return (
            \\        (await this._endpoint
            \\            .acquireTokenizer()
            \\            .tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrrrrrr)) + 1
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { if ((await " ++
                "this._endpoint.acquireTokenizer().tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrr)) > 1) b; }\n",
            .wanted =
            \\async function f() {
            \\    if (
            \\        (await this._endpoint
            \\            .acquireTokenizer()
            \\            .tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrrrrrr)) > 1
            \\    )
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() { x = a && (await " ++
                "this._endpoint.acquireTokenizer().tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrr" ++
                "rrrrrrrr)); }\n",
            .wanted =
            \\async function f() {
            \\    x =
            \\        a &&
            \\        (await this._endpoint
            \\            .acquireTokenizer()
            \\            .tokenLength(rrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrrr));
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a key breaks before a member whose last operand hugs" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = { trigger: session.capabilities.completionTriggerCharacterssssssssss" ++
                "ssssssss || [\".\"], b: 1 };\n",
            .wanted = "x = {\n" ++
                "    trigger: session.capabilities.completionTriggerCharacterssssssssssss" ++
                "ssssss || [\".\"],\n" ++
                "    b: 1,\n" ++
                "};\n",
        },
        .{
            .source = "x = { trigger: session.capabilities.completionTriggerCharacterssssssssss" ++
                "ssssssssssssssssssss || [\".\"], b: 1 };\n",
            .wanted =
            \\x = {
            \\    trigger: session.capabilities
            \\        .completionTriggerCharacterssssssssssssssssssssssssssssss || ["."],
            \\    b: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { trigger: this.a.b.completionTriggerCharacterssssssssssssssssssssss" ++
                "ssssssss ?? { a }, b: 1 };\n",
            .wanted = "x = {\n" ++
                "    trigger: this.a.b.completionTriggerCharacterssssssssssssssssssssssss" ++
                "ssssss ?? { a },\n" ++
                "    b: 1,\n" ++
                "};\n",
        },
        .{
            .source = "x = { trigger: session.a().b.completionTriggerCharactersssssssssssssssss" ++
                "sssssss || [], b: 1 };\n",
            .wanted =
            \\x = {
            \\    trigger: session.a().b.completionTriggerCharacterssssssssssssssssssssssss || [],
            \\    b: 1,
            \\};
            \\
            ,
        },
        .{
            .source = "x = { trigger: session.capabilities.completionTriggerCharacterssssssssss" ++
                "ssssssssssssssssssss || b, b: 1 };\n",
            .wanted = "x = {\n" ++
                "    trigger:\n" ++
                "        session.capabilities.completionTriggerCharactersssssssssssssssss" ++
                "sssssssssssss ||\n" ++
                "        b,\n" ++
                "    b: 1,\n" ++
                "};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a negated group is measured on the line it is joined to" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted = "{\n" ++
                "    if (\n" ++
                "        a &&\n" ++
                "        !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxx))\n" ++
                "    ) {\n" ++
                "        b();\n" ++
                "    }\n" ++
                "}\n",
        },
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted =
            \\{
            \\    if (
            \\        a &&
            \\        !(
            \\            Object.hasOwn(value, TVIEW) ||
            \\            Object.hasOwn(value, xxxxxxxxxxxxxxxxxxxxxxxxx)
            \\        )
            \\    ) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted =
            \\{
            \\    if (
            \\        a &&
            \\        !(
            \\            Object.hasOwn(value, TVIEW) ||
            \\            Object.hasOwn(value, xxxxxxxxxxxxxxxxxxxxxxxxxx)
            \\        )
            \\    ) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted =
            \\{
            \\    if (
            \\        a &&
            \\        !(
            \\            Object.hasOwn(value, TVIEW) ||
            \\            Object.hasOwn(value, xxxxxxxxxxxxxxxxxxxxxxxxxxx)
            \\        )
            \\    ) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted =
            \\{
            \\    if (
            \\        a &&
            \\        !(
            \\            Object.hasOwn(value, TVIEW) ||
            \\            Object.hasOwn(value, xxxxxxxxxxxxxxxxxxxxxxxxxxxx)
            \\        )
            \\    ) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ if (a && !(Object.hasOwn(value, TVIEW) || Object.hasOwn(value, " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxx))) { b(); } }\n",
            .wanted =
            \\{
            \\    if (
            \\        a &&
            \\        !(
            \\            Object.hasOwn(value, TVIEW) ||
            \\            Object.hasOwn(value, xxxxxxxxxxxxxxxxxxxxxxxxxxxxx)
            \\        )
            \\    ) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "{ if (a && !(providedSession.isCompleteObsssssssssssssssssss?.get() ?? " ++
                "false)) { b(); } }\n",
            .wanted =
            \\{
            \\    if (a && !(providedSession.isCompleteObsssssssssssssssssss?.get() ?? false)) {
            \\        b();
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an opening brace stays behind a logical operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a.b ??\n{ c: 1, d: 2 };\n",
            .wanted =
            \\x = a.b ?? { c: 1, d: 2 };
            \\
            ,
        },
        .{
            .source =
            \\const n = options.notebookOptions ??
            \\{
            \\isInNotebookMarkdownInput: true,
            \\isInNotebookPreview: true };
            \\
            ,
            .wanted =
            \\const n = options.notebookOptions ?? {
            \\    isInNotebookMarkdownInput: true,
            \\    isInNotebookPreview: true,
            \\};
            \\
            ,
        },
        .{
            .source = "x = a.b ||\n[\n1, 2];\n",
            .wanted =
            \\x = a.b || [1, 2];
            \\
            ,
        },
        .{
            .source = "x = q ? a.b ||\n{\nc: 1, d: 2 } : 0;\n",
            .wanted =
            \\x = q
            \\    ? a.b || {
            \\          c: 1,
            \\          d: 2,
            \\      }
            \\    : 0;
            \\
            ,
        },
        .{
            .source = "function f() { return this.tttttttttttttt?.privacyOptions.find((e) => " ++
                "e.id === this._privacy) ??\n" ++
                "{\n" ++
                "id: \"\",\n" ++
                "label: nls.localize(\"tunnelPrivacy.unknown\", \"Unknown\")\n" ++
                "}; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        this.tttttttttttttt?.privacyOptions.find((e) => e.id === this._privacy) ?? {
            \\            id: "",
            \\            label: nls.localize("tunnelPrivacy.unknown", "Unknown"),
            \\        }
            \\    );
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the star of a generator method hugs its name behind every modifier" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\class A { private * b() {} protected override * c<T>(): T {} static async * [d]() {} }
            \\
            ,
            .wanted =
            \\class A {
            \\    private *b() {}
            \\    protected override *c<T>(): T {}
            \\    static async *[d]() {}
            \\}
            \\
            ,
        },
        .{
            .source = "x = { async * b() {}, * c() {} };\n",
            .wanted =
            \\x = { async *b() {}, *c() {} };
            \\
            ,
        },
        .{
            .source = "function f() { get * b(c); }\n",
            .wanted =
            \\function f() {
            \\    get * b(c);
            \\}
            \\
            ,
        },
        .{
            .source = "x = override * b(c);\n",
            .wanted =
            \\x = override * b(c);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence behind a compound assignment is laid out like an assigned one" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x += (a,\nb);\n",
            .wanted =
            \\x += (a, b);
            \\
            ,
        },
        .{
            .source = "x -= (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n",
            .wanted =
            \\x -=
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);
            \\
            ,
        },
        .{
            .source =
            \\function f() { x.y ??= (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb); }
            \\
            ,
            .wanted =
            \\function f() {
            \\    x.y ??=
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);
            \\}
            \\
            ,
        },
        .{
            .source = "x >>>= ((aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb), c);\n",
            .wanted =
            \\x >>>=
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    c);
            \\
            ,
        },
        .{
            .source = "if (x **= (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)) c;\n",
            .wanted =
            \\if (
            \\    (x **=
            \\        (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb))
            \\)
            \\    c;
            \\
            ,
        },
        .{
            .source = "x &&= c || (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n",
            .wanted =
            \\x &&=
            \\    c ||
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence that is a default of a pattern keeps its seat" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const { a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) } = c;\n",
            .wanted =
            \\const {
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\} = c;
            \\
            ,
        },
        .{
            .source =
            \\[a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)] = b;
            \\
            ,
            .wanted =
            \\[
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\] = b;
            \\
            ,
        },
        .{
            .source = "({ a = (a,\nb) } = c);\n",
            .wanted =
            \\({ a = (a, b) } = c);
            \\
            ,
        },
        .{
            .source = "function f({ a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c) }) {}\n",
            .wanted =
            \\function f({
            \\    a = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    c),
            \\}) {}
            \\
            ,
        },
        .{
            .source = "const { a: { b = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb) } } = c;\n",
            .wanted =
            \\const {
            \\    a: {
            \\        b = (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),
            \\    },
            \\} = c;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operand behind a comparison with a broken call stays on its last line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = index === Math.min(this._indexOfLastAttachedContextDeletedWithKeyboa" ++
                "rd, attachments.length) && this._indexOfLast > -1;\n",
            .wanted =
            \\x =
            \\    index ===
            \\        Math.min(
            \\            this._indexOfLastAttachedContextDeletedWithKeyboard,
            \\            attachments.length,
            \\        ) && this._indexOfLast > -1;
            \\
            ,
        },
        .{
            .source = "function f() { return index === " ++
                "Math.min(this._indexOfLastAttachedContextDeletedWithKeyboard, " ++
                "attachments.length) && this._indexOfLast > -1; }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        index ===
            \\            Math.min(
            \\                this._indexOfLastAttachedContextDeletedWithKeyboard,
            \\                attachments.length,
            \\            ) && this._indexOfLast > -1
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "if (index === Math.min(this._indexOfLastAttachedContextDeletedWithKeyboa" ++
                "rd, attachments.length) && this._indexOfLast > -1) b;\n",
            .wanted =
            \\if (
            \\    index ===
            \\        Math.min(
            \\            this._indexOfLastAttachedContextDeletedWithKeyboard,
            \\            attachments.length,
            \\        ) &&
            \\    this._indexOfLast > -1
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "x = index === Math.min(this._indexOfLastAttachedContextDeletedWithKeyboa" ++
                "rd, attachments.length) && b;\n",
            .wanted =
            \\x =
            \\    index ===
            \\        Math.min(
            \\            this._indexOfLastAttachedContextDeletedWithKeyboard,
            \\            attachments.length,
            \\        ) && b;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member named like a header is a call" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "$.if(node, ($$render) => { if (true) $$render(consequent); });\n",
            .wanted =
            \\$.if(node, ($$render) => {
            \\    if (true) $$render(consequent);
            \\});
            \\
            ,
        },
        .{
            .source = "f(a, b.if(b.binary(\"!==\", id, b.assignment(\"=\", id, value)), " ++
                "b.block([build_update(id)]), b.block([build_update(id)])));\n",
            .wanted =
            \\f(
            \\    a,
            \\    b.if(
            \\        b.binary("!==", id, b.assignment("=", id, value)),
            \\        b.block([build_update(id)]),
            \\        b.block([build_update(id)]),
            \\    ),
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a matrix in front of short calls keeps the chain joined" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = [[\"boundary\", [\"error\"]],[\"boundary\", " ++
                "[\"error\"]],[\"boundary\", [\"error\"]],[\"boundary\", " ++
                "[\"error\"]]].map((parts) => parts.join(\"\")).join(\", \");\n",
            .wanted =
            \\x = [
            \\    ["boundary", ["error"]],
            \\    ["boundary", ["error"]],
            \\    ["boundary", ["error"]],
            \\    ["boundary", ["error"]],
            \\]
            \\    .map((parts) => parts.join(""))
            \\    .join(", ");
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a wrapped header does not count as a level of the groups inside it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function g() { { if (path.match(a) || (isObjectType(node) && " ++
                "(path.match(undefined, (node, name) => name === \"typeAnnotation\", " ++
                "(node, name) => name === \"typeAnnotation\", should) || " ++
                "path.match(undefined, (node, name) => node.type === " ++
                "\"FunctionTypeParam\" && name === \"typeAnnotation\", " ++
                "shouldHugTheOnlyParameter))) || c) d; } }\n",
            .wanted =
            \\function g() {
            \\    {
            \\        if (
            \\            path.match(a) ||
            \\            (isObjectType(node) &&
            \\                (path.match(
            \\                    undefined,
            \\                    (node, name) => name === "typeAnnotation",
            \\                    (node, name) => name === "typeAnnotation",
            \\                    should,
            \\                ) ||
            \\                    path.match(
            \\                        undefined,
            \\                        (node, name) =>
            \\                            node.type === "FunctionTypeParam" &&
            \\                            name === "typeAnnotation",
            \\                        shouldHugTheOnlyParameter,
            \\                    ))) ||
            \\            c
            \\        )
            \\            d;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source =
            \\if (!completionLine || !(docLine && (isLastCompletionLine ? // c
            \\ docLine.startsWith(completionLine) : // d
            \\docLine === completionLine && completionLine.trim() === blockCloseToken))) { b; }
            \\
            ,
            .wanted =
            \\if (
            \\    !completionLine ||
            \\    !(
            \\        docLine &&
            \\        (isLastCompletionLine
            \\            ? // c
            \\              docLine.startsWith(completionLine)
            \\            : // d
            \\              docLine === completionLine && completionLine.trim() === blockCloseToken)
            \\    )
            \\) {
            \\    b;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a second negated group is measured behind the first one" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { return !!(other.modelUri.fragment && " ++
                "other.modelUri.fragment === this.modelUri.fragment) || " ++
                "!!(other.backingUri && isEqual(other.backingUri, this.backingUri)); }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        !!(
            \\            other.modelUri.fragment &&
            \\            other.modelUri.fragment === this.modelUri.fragment
            \\        ) || !!(other.backingUri && isEqual(other.backingUri, this.backingUri))
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return !!(other.modelUri.fragment && " ++
                "other.modelUri.fragment === this.modelUri.fragment) || " ++
                "!!(other.backingUri && isEqual(other.backingUri, " ++
                "this.backingUri.qqqqq)); }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        !!(
            \\            other.modelUri.fragment &&
            \\            other.modelUri.fragment === this.modelUri.fragment
            \\        ) || !!(other.backingUri && isEqual(other.backingUri, this.backingUri.qqqqq))
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "function f() { return !!(other.modelUri.fragment && " ++
                "other.modelUri.fragment === this.modelUri.fragment) || " ++
                "!!(other.backingUri && isEqual(other.backingUri, " ++
                "this.backingUri.qqqqqqqqqqqqqqqqqqqqqq)); }\n",
            .wanted =
            \\function f() {
            \\    return (
            \\        !!(
            \\            other.modelUri.fragment &&
            \\            other.modelUri.fragment === this.modelUri.fragment
            \\        ) ||
            \\        !!(
            \\            other.backingUri &&
            \\            isEqual(other.backingUri, this.backingUri.qqqqqqqqqqqqqqqqqqqqqq)
            \\        )
            \\    );
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in a later object is measured from its own object" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const a = f({ args: z.object({ code: " ++
                "z.string().optional().describe(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\") }), " ++
                "options: z.object({ filename: z.string().optional().describe(\"ppppppppp" ++
                "ppppppppppppppppppp\") }) });\n",
            .wanted = "const a = f({\n" ++
                "    args: z.object({\n" ++
                "        code: z\n" ++
                "            .string()\n" ++
                "            .optional()\n" ++
                "            .describe(\n" ++
                "                \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
                "            ),\n" ++
                "    }),\n" ++
                "    options: z.object({\n" ++
                "        filename: z.string().optional().describe(\"ppppppppppppppppppppp" ++
                "ppppppp\"),\n" ++
                "    }),\n" ++
                "});\n",
        },
        .{
            .source = "const a = f({ args: z.object({ code: " ++
                "z.string().optional().describe(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\") }), " ++
                "options: z.object({ filename: z.string().optional().describe(\"ppppppppp" ++
                "ppppppppppppppppppppppp\") }) });\n",
            .wanted = "const a = f({\n" ++
                "    args: z.object({\n" ++
                "        code: z\n" ++
                "            .string()\n" ++
                "            .optional()\n" ++
                "            .describe(\n" ++
                "                \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
                "            ),\n" ++
                "    }),\n" ++
                "    options: z.object({\n" ++
                "        filename: z.string().optional().describe(\"ppppppppppppppppppppp" ++
                "ppppppppppp\"),\n" ++
                "    }),\n" ++
                "});\n",
        },
        .{
            .source = "const a = f({ args: z.object({ code: " ++
                "z.string().optional().describe(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\") }), " ++
                "options: z.object({ filename: z.string().optional().describe(\"ppppppppp" ++
                "ppppppppppppppppppppppppp\") }) });\n",
            .wanted = "const a = f({\n" ++
                "    args: z.object({\n" ++
                "        code: z\n" ++
                "            .string()\n" ++
                "            .optional()\n" ++
                "            .describe(\n" ++
                "                \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
                "            ),\n" ++
                "    }),\n" ++
                "    options: z.object({\n" ++
                "        filename: z.string().optional().describe(\"ppppppppppppppppppppp" ++
                "ppppppppppppp\"),\n" ++
                "    }),\n" ++
                "});\n",
        },
        .{
            .source = "const a = f({ args: z.object({ code: " ++
                "z.string().optional().describe(\"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\") }), " ++
                "options: z.object({ filename: z.string().optional().describe(\"ppppppppp" ++
                "ppppppppppppppppppppppppppp\") }) });\n",
            .wanted = "const a = f({\n" ++
                "    args: z.object({\n" ++
                "        code: z\n" ++
                "            .string()\n" ++
                "            .optional()\n" ++
                "            .describe(\n" ++
                "                \"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\n" ++
                "            ),\n" ++
                "    }),\n" ++
                "    options: z.object({\n" ++
                "        filename: z\n" ++
                "            .string()\n" ++
                "            .optional()\n" ++
                "            .describe(\"pppppppppppppppppppppppppppppppppppp\"),\n" ++
                "    }),\n" ++
                "});\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a sequence in a header is measured with the operator behind it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED || ((isHydrating = " ++
                "oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compeeeeeeeee)) || c) " ++
                "{ a; }\n",
            .wanted = "while (\n" ++
                "    oldVNode._flags & MODE_SUSPENDED ||\n" ++
                "    ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeee)) ||\n" ++
                "    c\n" ++
                ") {\n" ++
                "    a;\n" ++
                "}\n",
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED || ((isHydrating = " ++
                "oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compeeeeeeeeee)) || " ++
                "c) { a; }\n",
            .wanted =
            \\while (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._compeeeeeeeeee)) ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if (((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeee)) || oldVNode._flags & MODE_SUSPENDED || c) { " ++
                "a; }\n",
            .wanted = "if (\n" ++
                "    ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeee)) ||\n" ++
                "    oldVNode._flags & MODE_SUSPENDED ||\n" ++
                "    c\n" ++
                ") {\n" ++
                "    a;\n" ++
                "}\n",
        },
        .{
            .source = "if (((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeeee)) || oldVNode._flags & MODE_SUSPENDED || c) { " ++
                "a; }\n",
            .wanted =
            \\if (
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._compeeeeeeeeee)) ||
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if ((d && eee && ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp " ++
                "= oldVNode._compe))) || oldVNode._flags & MODE_SUSPENDED || c) { a; }\n",
            .wanted =
            \\if (
            \\    (d &&
            \\        eee &&
            \\        ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compe))) ||
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if ((d && eee && ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp " ++
                "= oldVNode._compee))) || oldVNode._flags & MODE_SUSPENDED || c) { a; }\n",
            .wanted =
            \\if (
            \\    (d &&
            \\        eee &&
            \\        ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compee))) ||
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    c
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED ||\n" ++
                " // c\n" ++
                " ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeeeeee))) { a; }\n",
            .wanted = "while (\n" ++
                "    oldVNode._flags & MODE_SUSPENDED ||\n" ++
                "    // c\n" ++
                "    ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeeeeee))\n" ++
                ") {\n" ++
                "    a;\n" ++
                "}\n",
        },
        .{
            .source = "while (oldVNode._flags & MODE_SUSPENDED ||\n" ++
                " // c\n" ++
                " ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeeeeeeeeeeee))) { a; }\n",
            .wanted =
            \\while (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    // c
            \\    ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._compeeeeeeeeeeeee))
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
        .{
            .source = "if (oldVNode._flags & MODE_SUSPENDED || /* c */ ((isHydrating = " ++
                "oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compeeee))) { a; }\n",
            .wanted = "if (\n" ++
                "    oldVNode._flags & MODE_SUSPENDED ||\n" ++
                "    /* c */ ((isHydrating = oldVNode._flags & MODE_HYDRATE), (tmp = " ++
                "oldVNode._compeeee))\n" ++
                ") {\n" ++
                "    a;\n" ++
                "}\n",
        },
        .{
            .source = "if (oldVNode._flags & MODE_SUSPENDED || /* c */ ((isHydrating = " ++
                "oldVNode._flags & MODE_HYDRATE), (tmp = oldVNode._compeeeee))) { a; }\n",
            .wanted =
            \\if (
            \\    oldVNode._flags & MODE_SUSPENDED ||
            \\    /* c */ ((isHydrating = oldVNode._flags & MODE_HYDRATE),
            \\    (tmp = oldVNode._compeeeee))
            \\) {
            \\    a;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain in a later element is measured from the body that holds it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "register(() => { { e.openEditor({ resource: undefined, contents: " ++
                "measurements.map(MeasureExtHostLatencyAction._print).join(\"aaa\"), " ++
                "options: { pinned: true } }); } });\n",
            .wanted = "register(() => {\n" ++
                "    {\n" ++
                "        e.openEditor({\n" ++
                "            resource: undefined,\n" ++
                "            contents: measurements.map(MeasureExtHostLatencyAction._prin" ++
                "t).join(\"aaa\"),\n" ++
                "            options: { pinned: true },\n" ++
                "        });\n" ++
                "    }\n" ++
                "});\n",
        },
        .{
            .source = "register(() => { { e.openEditor({ resource: undefined, contents: " ++
                "measurements.map(MeasureExtHostLatencyAction._print).join(\"aaaa\"), " ++
                "options: { pinned: true } }); } });\n",
            .wanted = "register(() => {\n" ++
                "    {\n" ++
                "        e.openEditor({\n" ++
                "            resource: undefined,\n" ++
                "            contents: measurements.map(MeasureExtHostLatencyAction._prin" ++
                "t).join(\"aaaa\"),\n" ++
                "            options: { pinned: true },\n" ++
                "        });\n" ++
                "    }\n" ++
                "});\n",
        },
        .{
            .source = "register(() => { { e.openEditor({ resource: undefined, contents: " ++
                "measurements.map(MeasureExtHostLatencyAction._print).join(\"aaaaa\"), " ++
                "options: { pinned: true } }); } });\n",
            .wanted =
            \\register(() => {
            \\    {
            \\        e.openEditor({
            \\            resource: undefined,
            \\            contents: measurements
            \\                .map(MeasureExtHostLatencyAction._print)
            \\                .join("aaaaa"),
            \\            options: { pinned: true },
            \\        });
            \\    }
            \\});
            \\
            ,
        },
        .{
            .source = "register(class A { async run() { { e.openEditor({ resource: undefined, " ++
                "contents: measurements.map(MeasureExtHostLatencyAction._print).join(\"aa" ++
                "a\"), options: { pinned: true } }); } } });\n",
            .wanted =
            \\register(
            \\    class A {
            \\        async run() {
            \\            {
            \\                e.openEditor({
            \\                    resource: undefined,
            \\                    contents: measurements
            \\                        .map(MeasureExtHostLatencyAction._print)
            \\                        .join("aaa"),
            \\                    options: { pinned: true },
            \\                });
            \\            }
            \\        }
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "register(class A { async run() { { e.openEditor({ resource: undefined, " ++
                "contents: measurements.map(MeasureExtHostLatencyAction._print).join(\"aa" ++
                "aa\"), options: { pinned: true } }); } } });\n",
            .wanted =
            \\register(
            \\    class A {
            \\        async run() {
            \\            {
            \\                e.openEditor({
            \\                    resource: undefined,
            \\                    contents: measurements
            \\                        .map(MeasureExtHostLatencyAction._print)
            \\                        .join("aaaa"),
            \\                    options: { pinned: true },
            \\                });
            \\            }
            \\        }
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "register(class A { async run() { { e.openEditor({ resource: undefined, " ++
                "contents: measurements.map(MeasureExtHostLatencyAction._print).join(\"aa" ++
                "aaa\"), options: { pinned: true } }); } } });\n",
            .wanted =
            \\register(
            \\    class A {
            \\        async run() {
            \\            {
            \\                e.openEditor({
            \\                    resource: undefined,
            \\                    contents: measurements
            \\                        .map(MeasureExtHostLatencyAction._print)
            \\                        .join("aaaaa"),
            \\                    options: { pinned: true },
            \\                });
            \\            }
            \\        }
            \\    },
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the implements list of a class in parentheses is not a sequence" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\const provider = new (class extends N implements
            \\    IFileSystemProviderWithFileAtomicReadCapability,
            \\    IFileSystemProviderWithFileAtomicReadCapabilityB {})();
            \\
            ,
            .wanted =
            \\const provider = new (class
            \\    extends N
            \\    implements
            \\        IFileSystemProviderWithFileAtomicReadCapability,
            \\        IFileSystemProviderWithFileAtomicReadCapabilityB {})();
            \\
            ,
        },
        .{
            .source = "const provider = new (class extends N implements " ++
                "IFileSystemProviderWithFileAtomicReadCapability, " ++
                "IFileSystemProviderWithFileAtomicReadCapabilityB {})();\n",
            .wanted =
            \\const provider = new (class
            \\    extends N
            \\    implements
            \\        IFileSystemProviderWithFileAtomicReadCapability,
            \\        IFileSystemProviderWithFileAtomicReadCapabilityB {})();
            \\
            ,
        },
        .{
            .source = "x = (class implements A,\nB {});\n",
            .wanted =
            \\x = class implements A, B {};
            \\
            ,
        },
        .{
            .source = "x = (a.implements,\nb);\n",
            .wanted =
            \\x = (a.implements, b);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a logical condition breaks with the header that holds it" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (list.some((a) => { b; }) || dd) b;\n",
            .wanted =
            \\if (
            \\    list.some((a) => {
            \\        b;
            \\    }) ||
            \\    dd
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "while (!list.some((a) => { b; }) && dd === 1) b;\n",
            .wanted =
            \\while (
            \\    !list.some((a) => {
            \\        b;
            \\    }) &&
            \\    dd === 1
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "do { b; } while (list.some((a) => { b; }) ?? dd);\n",
            .wanted =
            \\do {
            \\    b;
            \\} while (
            \\    list.some((a) => {
            \\        b;
            \\    }) ??
            \\    dd
            \\);
            \\
            ,
        },
        .{
            .source = "switch (list.some((a) => { b; }) || dd) { case 1: b; }\n",
            .wanted =
            \\switch (
            \\    list.some((a) => {
            \\        b;
            \\    }) ||
            \\    dd
            \\) {
            \\    case 1:
            \\        b;
            \\}
            \\
            ,
        },
        .{
            .source = "if (list.some((a) => { b; }) === dd) b;\n",
            .wanted =
            \\if (
            \\    list.some((a) => {
            \\        b;
            \\    }) === dd
            \\)
            \\    b;
            \\
            ,
        },
        .{
            .source = "$.if(list.some((a) => { b; }) || dd);\n",
            .wanted =
            \\$.if(
            \\    list.some((a) => {
            \\        b;
            \\    }) || dd,
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a shift is one operator behind a broken operand" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (clkhhgbaaelemcdZ.cheilhaZ(deacbhmcmgflgehfhambfmhZ, " ++
                "eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa).cZ() >> b) c;\n",
            .wanted =
            \\if (
            \\    clkhhgbaaelemcdZ
            \\        .cheilhaZ(deacbhmcmgflgehfhambfmhZ, eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa)
            \\        .cZ() >> b
            \\)
            \\    c;
            \\
            ,
        },
        .{
            .source = "if (clkhhgbaaelemcdZ.cheilhaZ(deacbhmcmgflgehfhambfmhZ, " ++
                "eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa).cZ() >>> b) c;\n",
            .wanted =
            \\if (
            \\    clkhhgbaaelemcdZ
            \\        .cheilhaZ(deacbhmcmgflgehfhambfmhZ, eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa)
            \\        .cZ() >>> b
            \\)
            \\    c;
            \\
            ,
        },
        .{
            .source = "if (clkhhgbaaelemcdZ.cheilhaZ(deacbhmcmgflgehfhambfmhZ, " ++
                "eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa).cZ() << b) c;\n",
            .wanted =
            \\if (
            \\    clkhhgbaaelemcdZ
            \\        .cheilhaZ(deacbhmcmgflgehfhambfmhZ, eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa)
            \\        .cZ() << b
            \\)
            \\    c;
            \\
            ,
        },
        .{
            .source = "if (clkhhgbaaelemcdZ.cheilhaZ(deacbhmcmgflgehfhambfmhZ, " ++
                "eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa).cZ() > b) c;\n",
            .wanted =
            \\if (
            \\    clkhhgbaaelemcdZ
            \\        .cheilhaZ(deacbhmcmgflgehfhambfmhZ, eclcdmcfbigehkghhkgcaibZaaaaaaaaaaaaaaa)
            \\        .cZ() > b
            \\)
            \\    c;
            \\
            ,
        },
        .{
            .source = "const v9 = ((sssss === cijfikhbgbcgfafbmlfehelZ) && " ++
                "deZ.hgkjdgdcmckcafiZ(cimlekcZ, diZ, baZZZ)(1)(bbeigifiagcjicfZ, 1) && " ++
                "diZ) >> (this[akeglmidkeZ].cekjabfZ instanceof adZ);\n",
            .wanted =
            \\const v9 =
            \\    (sssss === cijfikhbgbcgfafbmlfehelZ &&
            \\        deZ.hgkjdgdcmckcafiZ(cimlekcZ, diZ, baZZZ)(1)(bbeigifiagcjicfZ, 1) &&
            \\        diZ) >>
            \\    (this[akeglmidkeZ].cekjabfZ instanceof adZ);
            \\
            ,
        },
        .{
            .source = "const v9 = ((sssss === cijfikhbgbcgfafbmlfehelZ) && " ++
                "deZ.hgkjdgdcmckcafiZ(cimlekcZ, diZ, baZZZ)(1)(bbeigifiagcjicfZ, 1) && " ++
                "diZ) >>> (this[akeglmidkeZ].cekjabfZ instanceof adZ);\n",
            .wanted =
            \\const v9 =
            \\    (sssss === cijfikhbgbcgfafbmlfehelZ &&
            \\        deZ.hgkjdgdcmckcafiZ(cimlekcZ, diZ, baZZZ)(1)(bbeigifiagcjicfZ, 1) &&
            \\        diZ) >>>
            \\    (this[akeglmidkeZ].cekjabfZ instanceof adZ);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member behind a leading bar is measured once from its object" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type T = | { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXX[] | undefined; } } | undefined;\n",
            .wanted = "type T =\n" ++
                "    | {\n" ++
                "          frozen: {\n" ++
                "              value: string;\n" ++
                "              toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXX[] | undefined;\n" ++
                "          };\n" ++
                "      }\n" ++
                "    | undefined;\n",
        },
        .{
            .source = "type T = | { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXX[] | undefined; } } | undefined;\n",
            .wanted = "type T =\n" ++
                "    | {\n" ++
                "          frozen: {\n" ++
                "              value: string;\n" ++
                "              toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXX[] | undefined;\n" ++
                "          };\n" ++
                "      }\n" ++
                "    | undefined;\n",
        },
        .{
            .source = "type T = | { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXXX[] | undefined; } } | undefined;\n",
            .wanted =
            \\type T =
            \\    | {
            \\          frozen: {
            \\              value: string;
            \\              toolReferences:
            \\                  | readonly ChatLanguageModelToolReferenceXXXXX[]
            \\                  | undefined;
            \\          };
            \\      }
            \\    | undefined;
            \\
            ,
        },
        .{
            .source = "type T = { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXX[] | undefined; } } | undefined;\n",
            .wanted = "type T =\n" ++
                "    | {\n" ++
                "          frozen: {\n" ++
                "              value: string;\n" ++
                "              toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXX[] | undefined;\n" ++
                "          };\n" ++
                "      }\n" ++
                "    | undefined;\n",
        },
        .{
            .source = "type T = { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXX[] | undefined; } } | undefined;\n",
            .wanted = "type T =\n" ++
                "    | {\n" ++
                "          frozen: {\n" ++
                "              value: string;\n" ++
                "              toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXX[] | undefined;\n" ++
                "          };\n" ++
                "      }\n" ++
                "    | undefined;\n",
        },
        .{
            .source = "type T = { frozen: { value: string; toolReferences: readonly " ++
                "ChatLanguageModelToolReferenceXXXXX[] | undefined; } } | undefined;\n",
            .wanted =
            \\type T =
            \\    | {
            \\          frozen: {
            \\              value: string;
            \\              toolReferences:
            \\                  | readonly ChatLanguageModelToolReferenceXXXXX[]
            \\                  | undefined;
            \\          };
            \\      }
            \\    | undefined;
            \\
            ,
        },
        .{
            .source = "class A { private index(): | { frozen: { drift?: { value: string; " ++
                "toolReferences: readonly ChatLanguageModelToolReference[] | undefined } " ++
                "} } | undefined { a; } }\n",
            .wanted =
            \\class A {
            \\    private index():
            \\        | {
            \\              frozen: {
            \\                  drift?: {
            \\                      value: string;
            \\                      toolReferences:
            \\                          | readonly ChatLanguageModelToolReference[]
            \\                          | undefined;
            \\                  };
            \\              };
            \\          }
            \\        | undefined {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
        .{
            .source = "class A { private index(): | { frozen: { drift?: { value: string; " ++
                "toolReferences: readonly ChatLanguageModelToolReferenceX[] | undefined " ++
                "} } } | undefined { a; } }\n",
            .wanted =
            \\class A {
            \\    private index():
            \\        | {
            \\              frozen: {
            \\                  drift?: {
            \\                      value: string;
            \\                      toolReferences:
            \\                          | readonly ChatLanguageModelToolReferenceX[]
            \\                          | undefined;
            \\                  };
            \\              };
            \\          }
            \\        | undefined {
            \\        a;
            \\    }
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}
