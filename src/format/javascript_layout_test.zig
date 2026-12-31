const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "only the names of a test framework make a test call" {
    const source_a = "describe.only.only(\"does something really long and complicated so I " ++
        "have to write a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "describe.skip.only(\"does something really long and complicated so I have to write " ++
        "a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fit.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.only.skip(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.skip.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "Deno.test(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "describe.skip(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "describe.test(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fdescribe(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fdescribe.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fit(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fit.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_a = "describe.only.only(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "describe.skip\n" ++
        "    .only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "fit.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.only\n" ++
        "    .skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "it.skip\n" ++
        "    .only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "Deno.test(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "describe.skip(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "describe.test(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "fdescribe(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fdescribe.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fit(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "fit.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "ftest(\"does something really long and complicated so I have to write " ++
        "a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "ftest.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.test(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "skip(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe.only(\"does something really long and complicated so I have to write " ++
        "a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe.parallel.only(\"does something really long and complicated so I have " ++
        "to write a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xdescribe(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xdescribe.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xit(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_b = "ftest(\"does something really long and complicated so I have to write " ++
        "a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "ftest.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.test(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "skip(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe\n" ++
        "    .only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.describe.parallel\n" ++
        "    .only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.skip(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xdescribe(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xdescribe.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xit(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "xit.skip(\"does something really long and complicated so I have to " ++
        "write a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xtest(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xtest.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.skip.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.step.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xit.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe.serial(\"a fairly long description string that pushes this call past " ++
        "the limit\", () => { x(); });\n" ++
        "test.describe.only(\"a fairly long description string that pushes this call past " ++
        "the limit\", () => { x(); });\n" ++
        "test.describe.parallel.only(\"a fairly long description string that pushes this " ++
        "call past the limit\", () => { x(); });\n" ++
        "describe.only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n" ++
        "test.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n" ++
        "test.describe.skip(\"a fairly long description string that pushes this call past " ++
        "the limit\", () => { x(); });\n";

    const wanted_c = "xit.skip(\"does something really long and complicated so I have to " ++
        "write a very long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xtest(\"does something really long and complicated so I have to write a very long " ++
        "name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "xtest.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.skip\n" ++
        "    .only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.step.only(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "xit.only(\"does something really long and complicated so I have to write a very " ++
        "long name\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe\n" ++
        "    .serial(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.describe\n" ++
        "    .only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.describe.parallel\n" ++
        "    .only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "describe.only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe\n" ++
        "    .skip(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "test.describe.serial.only(\"a fairly long description string that " ++
        "pushes this call past the limit\", () => { x(); });\n" ++
        "test.describe.parallel(\"a fairly long description string that pushes this call " ++
        "past the limit\", () => { x(); });\n" ++
        "test.describe.fixme(\"a fairly long description string that pushes this call past " ++
        "the limit\", () => { x(); });\n" ++
        "foo.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n" ++
        "test.step(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n" ++
        "test.describe(\"short\", () => { x(); });\n" ++
        "test.describe.configure(\"a fairly long description string that pushes this call " ++
        "past the limit\", () => { x(); });\n" ++
        "describe.describe(\"a fairly long description string that pushes this call past " ++
        "the limit\", () => { x(); });\n" ++
        "test.describe(`a fairly long description template that pushes this call past the " ++
        "limit`, () => { x(); });\n" ++
        "test.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", function () { x(); });\n" ++
        "it.only(\"a fairly long description string that pushes this call past the limit\", " ++
        "() => { x(); });\n" ++
        "test.only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n" ++
        "a.test.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => { x(); });\n";

    const wanted_d = "test.describe.serial\n" ++
        "    .only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.describe\n" ++
        "    .parallel(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "        x();\n" ++
        "    });\n" ++
        "test.describe.fixme(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "foo.describe(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "test.step(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe(\"short\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe.configure(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "describe.describe(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "test.describe(`a fairly long description template that pushes this call past the " ++
        "limit`, () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe(\"a fairly long description string that pushes this call past the " ++
        "limit\", function () {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it.only(\"a fairly long description string that pushes this call past the limit\", " ++
        "() => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.only(\"a fairly long description string that pushes this call past the " ++
        "limit\", () => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "a.test.describe(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "test.describe.only.serial(\"a fairly long description string that " ++
        "pushes this call past the limit\", () => { x(); });\n" ++
        "it.only.only(\"does something really long and complicated so I have to write a " ++
        "very long name for the test\", () => {\n" ++
        "    console.log(\"hello!\");\n" ++
        "});\n" ++
        "test.only.only(\"does something really long and complicated so I have to write a " ++
        "very long name\", () => {});\n" ++
        "foo.bar.baz(\"does something really long and complicated so I have to write a very " ++
        "long name for the test\", () => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_e = "test.describe.only.serial(\n" ++
        "    \"a fairly long description string that pushes this call past the limit\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "it.only.only(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name for the test\",\n" ++
        "    () => {\n" ++
        "        console.log(\"hello!\");\n" ++
        "    },\n" ++
        ");\n" ++
        "test.only.only(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name\",\n" ++
        "    () => {},\n" ++
        ");\n" ++
        "foo.bar.baz(\n" ++
        "    \"does something really long and complicated so I have to write a very long " ++
        "name for the test\",\n" ++
        "    () => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "test.describe(\"a fairly long description string that pushes this " ++
        "call past the limit\", async ({ page }) => { x(); });\n";

    const wanted_f = "test.describe(\"a fairly long description string that pushes this " ++
        "call past the limit\", async ({\n" ++
        "    page,\n" ++
        "}) => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });
}

test "an ignored element, property, argument, child or attribute stays as written" {
    const source_a = "const a = [/* c */ [1, 2], [3, 4]];\n" ++
        "f(/* biome-ignore format: keep */ [1,   2], [3,   4]);\n" ++
        "const o = { /* biome-ignore format: keep */ a:   [1,   2], b:   [3,   4] };\n";

    const wanted_a = "const a = [\n" ++
        "    /* c */ [1, 2],\n" ++
        "    [3, 4],\n" ++
        "];\n" ++
        "f(/* biome-ignore format: keep */ [1,   2], [3, 4]);\n" ++
        "const o = { /* biome-ignore format: keep */ a:   [1,   2], b: [3, 4] };\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    m( ) {  return   1 },\n" ++
        "    n() {},\n" ++
        "};\n" ++
        "const a = [\n" ++
        "    /* biome-ignore format: keep */ { a:   1 },\n" ++
        "    { b:   2 },\n" ++
        "];\n" ++
        "f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    [3,   4],\n" ++
        ");\n";

    const wanted_b = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    m( ) {  return   1 },\n" ++
        "    n() {},\n" ++
        "};\n" ++
        "const a = [/* biome-ignore format: keep */ { a:   1 }, { b: 2 }];\n" ++
        "f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    [3, 4],\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const o = {\n" ++
        "    b:   1,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2]\n" ++
        "};\n" ++
        "function f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b,\n" ++
        ") {}\n";

    const wanted_c = "const o = {\n" ++
        "    b: 1,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "};\n" ++
        "function f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b,\n" ++
        ") {}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b:   [3,   4],\n" ++
        "    c:   [5,   6],\n" ++
        "};\n";

    const wanted_d = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b:   [3,   4],\n" ++
        "    c: [5, 6],\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   f(1,   2), b:   [3,   4],\n" ++
        "};\n";

    const wanted_e = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   f(1,   2),\n" ++
        "    b: [3, 4],\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "    b:   [3,   4],\n" ++
        "};\n" ++
        "const a = [\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    [3,   4],\n" ++
        "];\n";

    const wanted_f = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "    b: [3, 4],\n" ++
        "};\n" ++
        "const a = [\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    [3, 4],\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "const o = {\n" ++
        "    b: 1,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2]\n" ++
        "};\n";

    const wanted_g = "const o = {\n" ++
        "    b: 1,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   [1,   2],\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    m( ) {   return 1 },\n" ++
        "    n( ) { return 2 },\n" ++
        "};\n" ++
        "const {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b   =   2,\n" ++
        "} = o;\n" ++
        "function f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b   =   2,\n" ++
        ") {}\n";

    const wanted_h = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    m( ) {   return 1 },\n" ++
        "    n() {\n" ++
        "        return 2;\n" ++
        "    },\n" ++
        "};\n" ++
        "const {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b = 2,\n" ++
        "} = o;\n" ++
        "function f(\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a   =   1,\n" ++
        "    b = 2,\n" ++
        ") {}\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "const a = [/* biome-ignore format: keep */ [1,   2], [3,   4]];\n";

    const wanted_i = "const a = [\n" ++
        "    /* biome-ignore format: keep */ [1,   2],\n" ++
        "    [3, 4],\n" ++
        "];\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "const a = [\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    ,\n" ++
        "    [3,   4],\n" ++
        "];\n" ++
        "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   { b:   [1,   2], c: 3 },\n" ++
        "    d:   [3,   4],\n" ++
        "};\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2]\n" ++
        ");\n";

    const wanted_j = "const a = [\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        "    ,\n" ++
        "    [3, 4],\n" ++
        "];\n" ++
        "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   { b:   [1,   2], c: 3 },\n" ++
        "    d: [3, 4],\n" ++
        "};\n" ++
        "f(\n" ++
        "    a,\n" ++
        "    // biome-ignore format: keep\n" ++
        "    [1,   2],\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   1, b:   2,\n" ++
        "    c:   3,\n" ++
        "};\n";

    const wanted_k = "const o = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   1,\n" ++
        "    b: 2,\n" ++
        "    c: 3,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "x = <div /* biome-ignore format: keep */ a = { 1 } b = { 2 } />;\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        {...  props}\n" ++
        "        b = { 2 }\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        a = \"x\"\n" ++
        "        b = { 2 }\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        a = { [1,   2] }\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" />\n" ++
        "        <b   c = \"2\" />\n" ++
        "    </div>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" />\n" ++
        "        <span   b = \"2\" />\n" ++
        "    </div>\n" ++
        ");\n" ++
        "x = <div\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a = { 1 }\n" ++
        "    b = { 2 }\n" ++
        "/>;\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" >  text  </span>\n" ++
        "        <span   b = \"2\" />\n" ++
        "    </div>\n" ++
        ");\n";

    const wanted_l = "x = <div /* biome-ignore format: keep */ a={1} b={2} />;\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        {...  props}\n" ++
        "        b={2}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        a = \"x\"\n" ++
        "        b={2}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        a = { [1,   2] }\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" />\n" ++
        "        <b c=\"2\" />\n" ++
        "    </div>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" />\n" ++
        "        <span b=\"2\" />\n" ++
        "    </div>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div\n" ++
        "        // biome-ignore format: keep\n" ++
        "        a = { 1 }\n" ++
        "        b={2}\n" ++
        "    />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <div>\n" ++
        "        {/* biome-ignore format: keep */}\n" ++
        "        <span   a = \"1\" >  text  </span>\n" ++
        "        <span b=\"2\" />\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "interface I {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   string;\n" ++
        "    b:   number;\n" ++
        "}\n" ++
        "interface I {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a :   number;\n" ++
        "    b :   string;\n" ++
        "}\n" ++
        "enum E {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    A   =   1,\n" ++
        "    B   =   2,\n" ++
        "}\n" ++
        "type T = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a :   number;\n" ++
        "    b :   string;\n" ++
        "};\n";

    const wanted_m = "interface I {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a:   string;\n" ++
        "    b: number;\n" ++
        "}\n" ++
        "interface I {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a :   number;\n" ++
        "    b: string;\n" ++
        "}\n" ++
        "enum E {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    A   =   1,\n" ++
        "    B = 2,\n" ++
        "}\n" ++
        "type T = {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    a :   number;\n" ++
        "    b: string;\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_m, .wanted = wanted_m });
}

test "a statement after an ignored one without a semicolon keeps its level" {
    const source_a = "// biome-ignore format: keep\n" ++
        "const   a  =  1\n" ++
        "y()\n" ++
        "// biome-ignore format: keep\n" ++
        "x  ++\n" ++
        "y()\n" ++
        "// biome-ignore format: keep\n" ++
        "while (a)   x++\n" ++
        "y()\n" ++
        "// biome-ignore format: keep\n" ++
        "if (a)   x( )\n" ++
        "y()\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    if (a)   return   1\n" ++
        "    return 2\n" ++
        "}\n" ++
        "// biome-ignore format: keep\n" ++
        "do   x++\n" ++
        "while (x < 5)\n" ++
        "const b = 1\n";

    const wanted_a = "// biome-ignore format: keep\n" ++
        "const   a  =  1\n" ++
        "y();\n" ++
        "// biome-ignore format: keep\n" ++
        "x  ++\n" ++
        "y();\n" ++
        "// biome-ignore format: keep\n" ++
        "while (a)   x++\n" ++
        "y();\n" ++
        "// biome-ignore format: keep\n" ++
        "if (a)   x( )\n" ++
        "y();\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    if (a)   return   1\n" ++
        "    return 2;\n" ++
        "}\n" ++
        "// biome-ignore format: keep\n" ++
        "do   x++\n" ++
        "while (x < 5)\n" ++
        "const b = 1;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "// biome-ignore format: keep\n" ++
        "for (;;)   x++\n" ++
        "const b = 1\n" ++
        "// biome-ignore format: keep\n" ++
        "label:   x++\n" ++
        "y()\n" ++
        "// biome-ignore format: keep\n" ++
        "if (a)   x( )\n" ++
        "else   y( )\n" ++
        "z()\n" ++
        "// biome-ignore format: keep\n" ++
        "for (const k of o)   x(k)\n" ++
        "y()\n" ++
        "// biome-ignore format: keep\n" ++
        "b( )\n" ++
        "c();\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    c();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        b( )\n" ++
        "        c();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        b( );\n" ++
        "        break;\n" ++
        "}\n" ++
        "for (;;) {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    break;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        x  =  1\n" ++
        "        break;\n" ++
        "}\n";

    const wanted_b = "// biome-ignore format: keep\n" ++
        "for (;;)   x++\n" ++
        "const b = 1;\n" ++
        "// biome-ignore format: keep\n" ++
        "label:   x++\n" ++
        "y();\n" ++
        "// biome-ignore format: keep\n" ++
        "if (a)   x( )\n" ++
        "else   y( )\n" ++
        "z();\n" ++
        "// biome-ignore format: keep\n" ++
        "for (const k of o)   x(k)\n" ++
        "y();\n" ++
        "// biome-ignore format: keep\n" ++
        "b( )\n" ++
        "c();\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    c();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        b( )\n" ++
        "        c();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        b( );\n" ++
        "        break;\n" ++
        "}\n" ++
        "for (;;) {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    break;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    // biome-ignore format: keep\n" ++
        "    b( )\n" ++
        "    return 1;\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        // biome-ignore format: keep\n" ++
        "        x  =  1\n" ++
        "        break;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "an ignore comment that trails a node suppresses that node" {
    const source_a = "x = [\n" ++
        "    a  +  b, // biome-ignore format: aligned\n" ++
        "    c  +  d,\n" ++
        "];\n" ++
        "x = {\n" ++
        "    a :  b, // biome-ignore format: aligned\n" ++
        "    c :  d,\n" ++
        "};\n" ++
        "f(\n" ++
        "    a  +  b, // biome-ignore format: aligned\n" ++
        "    c  +  d,\n" ++
        ");\n" ++
        "a( ); // biome-ignore format: aligned\n" ++
        "b( );\n" ++
        "a( ); /* biome-ignore format: aligned */ b( );\n" ++
        "const a = /* biome-ignore format: aligned */ b  +  c\n" ++
        "d( )\n" ++
        "let e = /* biome-ignore format: aligned */ [ 1,2 ]\n" ++
        "f( )\n" ++
        "if (a)\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    b( )\n" ++
        "else c( );\n" ++
        "switch (a) {\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    case   b: c( )\n" ++
        "    case d: e( );\n" ++
        "}\n";

    const wanted_a = "x = [\n" ++
        "    a  +  b, // biome-ignore format: aligned\n" ++
        "    c + d,\n" ++
        "];\n" ++
        "x = {\n" ++
        "    a :  b, // biome-ignore format: aligned\n" ++
        "    c: d,\n" ++
        "};\n" ++
        "f(\n" ++
        "    a  +  b, // biome-ignore format: aligned\n" ++
        "    c + d,\n" ++
        ");\n" ++
        "a( ); // biome-ignore format: aligned\n" ++
        "b();\n" ++
        "a( ); /* biome-ignore format: aligned */\n" ++
        "b();\n" ++
        "const a = /* biome-ignore format: aligned */ b  +  c;\n" ++
        "d();\n" ++
        "let e = /* biome-ignore format: aligned */ [ 1,2 ];\n" ++
        "f();\n" ++
        "if (a)\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    b( )\n" ++
        "else c();\n" ++
        "switch (a) {\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    case   b: c( )\n" ++
        "    case d:\n" ++
        "        e();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = (\n" ++
        "    <a\n" ++
        "        b  =  \"c\" // biome-ignore format: aligned\n" ++
        "        d  = \"e\"\n" ++
        "    />\n" ++
        ");\n" ++
        "x = <a /* biome-ignore format: aligned */ b  =  \"c\" d  = \"e\" />;\n";

    const wanted_b = "x = (\n" ++
        "    <a\n" ++
        "        b  =  \"c\" // biome-ignore format: aligned\n" ++
        "        d=\"e\"\n" ++
        "    />\n" ++
        ");\n" ++
        "x = <a /* biome-ignore format: aligned */ b=\"c\" d=\"e\" />;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "type A = {\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    a  :  string\n" ++
        "    b: string\n" ++
        "};\n" ++
        "type B = | B |\n" ++
        "// biome-ignore format: aligned\n" ++
        "{  a : 1 } | D;\n" ++
        "type C =\n" ++
        "    | B\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    | {  a : 1 }\n" ++
        "    | D;\n" ++
        "type D = B | /* biome-ignore format: aligned */ {  a : 1 } | D;\n";

    const wanted_c = "type A = {\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    a  :  string\n" ++
        "    b: string;\n" ++
        "};\n" ++
        "type B =\n" ++
        "    | B\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    | {  a : 1 }\n" ++
        "    | D;\n" ++
        "type C =\n" ++
        "    | B\n" ++
        "    // biome-ignore format: aligned\n" ++
        "    | {  a : 1 }\n" ++
        "    | D;\n" ++
        "type D = B | /* biome-ignore format: aligned */ {  a : 1 } | D;\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });
}

test "a literal value stays on the line of its assignment" {
    const source_a = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxx[0].yyy = 123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx.yyy = 123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy = 123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(() => " ++
        "1).yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yyy = " ++
        "class {\n" ++
        "    m() {}\n" ++
        "};\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx().yyy += 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[a + " ++
        "b].yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[0][" ++
        "1][2].yyy = 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx()" ++
        ".yyy = 1.5e10;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy = 0xff;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx()." ++
        "aaa().bbb = 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "x().yyy = f();\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ").yyy = /abc/;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx().yyy = -1;\n";

    const wanted_a = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxx[0].yyy =\n" ++
        "    123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx.yyy =\n" ++
        "    123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy =\n" ++
        "    123n;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(\n" ++
        "    () => 1,\n" ++
        ").yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yyy = " ++
        "class {\n" ++
        "    m() {}\n" ++
        "};\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx().yyy += 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[\n" ++
        "    a + b\n" ++
        "].yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[0][" ++
        "1][2].yyy = 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx()" ++
        ".yyy = 1.5e10;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy = 0xff;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx()." ++
        "aaa().bbb = 1;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "x().yyy =\n" ++
        "    f();\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ").yyy =\n" ++
        "    /abc/;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xx().yyy =\n" ++
        "    -1;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxx.yyy = 123;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yy" ++
        "y = 1_000_000;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "x().yyy = \"a\";\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ").yyy = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[i" ++
        "].yyy = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy = this;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yy" ++
        "y = undefined;\n";

    const wanted_b = "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxxxxxxxxxxx.yyy = 123;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yy" ++
        "y = 1_000_000;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "x().yyy =\n" ++
        "    \"a\";\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ").yyy = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx[\n" ++
        "    i\n" ++
        "].yyy = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "().yyy =\n" ++
        "    this;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx().yy" ++
        "y =\n" ++
        "    undefined;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxx: string[] = 1;\n" ++
        "const " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "Taaa = 123n;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "T<Aaa> = 123n;\n";

    const wanted_c = "const " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxx: string[] = 1;\n" ++
        "const " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "Taaa =\n" ++
        "    123n;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "T<Aaa> =\n" ++
        "    123n;\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "let " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxx: T<A>[] = true;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "Array<Map<string, number>> = 1;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: { " ++
        "a: number } = 1;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "T<Aaa> = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx<T>" ++
        "().yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ")!.yyy = true;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "Record<string, A> = 1;\n";

    const wanted_d = "let " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx" ++
        "xxxxxxx: T<A>[] = true;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: Array<\n" ++
        "    Map<string, number>\n" ++
        "> = 1;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: {\n" ++
        "    a: number;\n" ++
        "} = 1;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "T<Aaa> = `abc`;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx<T>" ++
        "().yyy = true;\n" ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx(" ++
        ")!.yyy = true;\n" ++
        "const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx: " ++
        "Record<\n" ++
        "    string,\n" ++
        "    A\n" ++
        "> = 1;\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });
}

test "an array after an arrow argument is hugged only when it is the last argument" {
    const source_a = "useEffectWithAVeryLongName(() => {}, [modelWithLongName, " ++
        "actionsFilterWithLongName, anotherOneX]);\n" ++
        "useMemoWithAVeryLongName((a) => a, [modelWithLongName, actionsFilterWithLongName, " ++
        "anotherOne]);\n" ++
        "useMemoWithAVeryLongName(() => x, [modelWithLongName, actionsFilterWithLongName, " ++
        "anotherOne]);\n" ++
        "useMemoWithAVeryLongName(first, () => x, [modelWithLongName, " ++
        "actionsFilterWithLongName, anoth]);\n" ++
        "useCallbackWithAVeryLongName(async function () {}, [modelWithLongName, " ++
        "actionsFilterWithLongN]);\n" ++
        "useMemoWithAVeryLongName(makeCallback(), [modelWithLongName, " ++
        "actionsFilterWithLongName, another]);\n" ++
        "useMemoWithAVeryLongName(class {}, [modelWithLongName, actionsFilterWithLongName, " ++
        "anotherOneXX]);\n" ++
        "useCallbackWithAVeryLongName(function () { return 1; }, [modelWithLongName, " ++
        "actionsFilterWi]);\n" ++
        "useCallbackWithAVeryLongName(function () {}, [modelWithLongName, " ++
        "actionsFilterWithLongName, x]);\n" ++
        "useCallbackWithAVeryLongName(function named() {}, [modelWithLongName, " ++
        "actionsFilterWithLongName]);\n" ++
        "useCallbackWithAVeryLongName(function* () {}, [modelWithLongName, " ++
        "actionsFilterWithLongName, x]);\n" ++
        "useMemoWithAVeryLongName(callbackName, [modelWithLongName, " ++
        "actionsFilterWithLongName, anotherO]);\n";

    const wanted_a = "useEffectWithAVeryLongName(() => {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    anotherOneX,\n" ++
        "]);\n" ++
        "useMemoWithAVeryLongName(\n" ++
        "    (a) => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLongName, anotherOne],\n" ++
        ");\n" ++
        "useMemoWithAVeryLongName(\n" ++
        "    () => x,\n" ++
        "    [modelWithLongName, actionsFilterWithLongName, anotherOne],\n" ++
        ");\n" ++
        "useMemoWithAVeryLongName(first, () => x, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    anoth,\n" ++
        "]);\n" ++
        "useCallbackWithAVeryLongName(async function () {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongN,\n" ++
        "]);\n" ++
        "useMemoWithAVeryLongName(makeCallback(), [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    another,\n" ++
        "]);\n" ++
        "useMemoWithAVeryLongName(class {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    anotherOneXX,\n" ++
        "]);\n" ++
        "useCallbackWithAVeryLongName(\n" ++
        "    function () {\n" ++
        "        return 1;\n" ++
        "    },\n" ++
        "    [modelWithLongName, actionsFilterWi],\n" ++
        ");\n" ++
        "useCallbackWithAVeryLongName(function () {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    x,\n" ++
        "]);\n" ++
        "useCallbackWithAVeryLongName(function named() {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "]);\n" ++
        "useCallbackWithAVeryLongName(function* () {}, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    x,\n" ++
        "]);\n" ++
        "useMemoWithAVeryLongName(callbackName, [\n" ++
        "    modelWithLongName,\n" ++
        "    actionsFilterWithLongName,\n" ++
        "    anotherO,\n" ++
        "]);\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "useMemoWithAVeryLongName(<T>(a: T) => a, [modelWithLongName, " ++
        "actionsFilterWithLongName, anothe]);\n" ++
        "useMemoWithAVeryLongName(<T,>(a: T) => a, [modelWithLongName, " ++
        "actionsFilterWithLongName, anoth]);\n" ++
        "useMemoWithAVeryLongName((a: number): number => a, [modelWithLongName, " ++
        "actionsFilterWithLongN]);\n";

    const wanted_b = "useMemoWithAVeryLongName(\n" ++
        "    <T>(a: T) => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLongName, anothe],\n" ++
        ");\n" ++
        "useMemoWithAVeryLongName(\n" ++
        "    <T>(a: T) => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLongName, anoth],\n" ++
        ");\n" ++
        "useMemoWithAVeryLongName(\n" ++
        "    (a: number): number => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLongN],\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "useMemoWithAVeryLongName(<T,>(a: T) => a, [modelWithLongName, " ++
        "actionsFilterWithLongName, anoth]);\n" ++
        "useMemoWithAVeryLongName(<T extends X>(a: T) => a, [modelWithLongName, " ++
        "actionsFilterWithLong]);\n";

    const wanted_c = "useMemoWithAVeryLongName(\n" ++
        "    <T,>(a: T) => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLongName, anoth],\n" ++
        ");\n" ++
        "useMemoWithAVeryLongName(\n" ++
        "    <T extends X>(a: T) => a,\n" ++
        "    [modelWithLongName, actionsFilterWithLong],\n" ++
        ");\n";

    try expect_tsx(&.{ .source = source_c, .wanted = wanted_c });
}

test "a wide operand in an object literal method breaks after its operator" {
    const source_a = "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNodeXtype === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode(type) === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNodeXtype + " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "class C {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "x0 = {\n" ++
        "    m: function () {\n" ++
        "        if (\n" ++
        "            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        while (\n" ++
        "            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n";

    const wanted_a = "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNodeXtype ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode.type ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode(type) ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNodeXtype +\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "class C {\n" ++
        "    m() {\n" ++
        "        if (\n" ++
        "            flagsNode.type ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "x0 = {\n" ++
        "    m: function () {\n" ++
        "        if (\n" ++
        "            flagsNode.type ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    m() {\n" ++
        "        while (\n" ++
        "            flagsNode.type ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b\n" ++
        "        ) {\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    },\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "f(function () {\n" ++
        "    if (\n" ++
        "        flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "        b\n" ++
        "    ) {\n" ++
        "        f();\n" ++
        "    }\n" ++
        "});\n" ++
        "function g() {\n" ++
        "    if (\n" ++
        "        flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "        b\n" ++
        "    ) {\n" ++
        "        f();\n" ++
        "    }\n" ++
        "}\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                f();\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            m() {\n" ++
        "                if (\n" ++
        "                    flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                    b\n" ++
        "                ) {\n" ++
        "                    f();\n" ++
        "                }\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                m() {\n" ++
        "                    if (\n" ++
        "                        flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                        b\n" ++
        "                    ) {\n" ++
        "                        f();\n" ++
        "                    }\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    const wanted_b = "f(function () {\n" ++
        "    if (\n" ++
        "        flagsNode.type ===\n" ++
        "            \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "        b\n" ++
        "    ) {\n" ++
        "        f();\n" ++
        "    }\n" ++
        "});\n" ++
        "function g() {\n" ++
        "    if (\n" ++
        "        flagsNode.type ===\n" ++
        "            \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "        b\n" ++
        "    ) {\n" ++
        "        f();\n" ++
        "    }\n" ++
        "}\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                flagsNode.type ===\n" ++
        "                    \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                f();\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            m() {\n" ++
        "                if (\n" ++
        "                    flagsNode.type ===\n" ++
        "                        \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" " ++
        "&&\n" ++
        "                    b\n" ++
        "                ) {\n" ++
        "                    f();\n" ++
        "                }\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                m() {\n" ++
        "                    if (\n" ++
        "                        flagsNode.type ===\n" ++
        "                            " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                        b\n" ++
        "                    ) {\n" ++
        "                        f();\n" ++
        "                    }\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                a4: {\n" ++
        "                    m() {\n" ++
        "                        if (\n" ++
        "                            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                            b\n" ++
        "                        ) {\n" ++
        "                            f();\n" ++
        "                        }\n" ++
        "                    },\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                a4: {\n" ++
        "                    a5: {\n" ++
        "                        m() {\n" ++
        "                            if (\n" ++
        "                                flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                                b\n" ++
        "                            ) {\n" ++
        "                                f();\n" ++
        "                            }\n" ++
        "                        },\n" ++
        "                    },\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    m() {\n" ++
        "        y =\n" ++
        "            flagsNode.type === " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "            b;\n" ++
        "    },\n" ++
        "};\n";

    const wanted_c = "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                a4: {\n" ++
        "                    m() {\n" ++
        "                        if (\n" ++
        "                            flagsNode.type ===\n" ++
        "                                " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                            b\n" ++
        "                        ) {\n" ++
        "                            f();\n" ++
        "                        }\n" ++
        "                    },\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x0 = {\n" ++
        "    a1: {\n" ++
        "        a2: {\n" ++
        "            a3: {\n" ++
        "                a4: {\n" ++
        "                    a5: {\n" ++
        "                        m() {\n" ++
        "                            if (\n" ++
        "                                flagsNode.type ===\n" ++
        "                                    " ++
        "\"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" &&\n" ++
        "                                b\n" ++
        "                            ) {\n" ++
        "                                f();\n" ++
        "                            }\n" ++
        "                        },\n" ++
        "                    },\n" ++
        "                },\n" ++
        "            },\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    m() {\n" ++
        "        y =\n" ++
        "            flagsNode.type ===\n" ++
        "                \"TemplateLiteralxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" && b;\n" ++
        "    },\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const p = () => {\n" ++
        "    return {\n" ++
        "        visitor: {\n" ++
        "            ThrowStatement(path) {\n" ++
        "                if (args && args[0]) {\n" ++
        "                    if (\n" ++
        "                        path.node.argument.arguments[0].type === \"Identifier\" ||\n" ++
        "                        path.node.argument.arguments[0].type === " ++
        "\"ConditionalExpression\" ||\n" ++
        "                        b\n" ++
        "                    ) {\n" ++
        "                        return;\n" ++
        "                    }\n" ++
        "                }\n" ++
        "            },\n" ++
        "        },\n" ++
        "    };\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.argumentsxxx.type === " ++
        "\"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments[0].type === " ++
        "\"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments[key].type === " ++
        "\"ConditionalExpressionxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    const wanted_d = "const p = () => {\n" ++
        "    return {\n" ++
        "        visitor: {\n" ++
        "            ThrowStatement(path) {\n" ++
        "                if (args && args[0]) {\n" ++
        "                    if (\n" ++
        "                        path.node.argument.arguments[0].type === \"Identifier\" ||\n" ++
        "                        path.node.argument.arguments[0].type ===\n" ++
        "                            \"ConditionalExpression\" ||\n" ++
        "                        b\n" ++
        "                    ) {\n" ++
        "                        return;\n" ++
        "                    }\n" ++
        "                }\n" ++
        "            },\n" ++
        "        },\n" ++
        "    };\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.argumentsxxx.type ===\n" ++
        "                    \"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments[0].type ===\n" ++
        "                    \"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments[key].type ===\n" ++
        "                    \"ConditionalExpressionxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments(0).type === " ++
        "\"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                error.parentSchema?.properties === " ++
        "\"objectxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    const wanted_e = "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                path.node.argument.arguments(0).type ===\n" ++
        "                    \"ConditionalExpressionxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "x = {\n" ++
        "    a: {\n" ++
        "        m() {\n" ++
        "            if (\n" ++
        "                error.parentSchema?.properties ===\n" ++
        "                    \"objectxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx\" ||\n" ++
        "                b\n" ++
        "            ) {\n" ++
        "                return;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a member chain keeps a name with the call that follows it" {
    const source_a = "const error = expect(locator).not.toBeChecked({ timeout: 100000 " ++
        "}).catch((e) => e).then(g);\n";

    const wanted_a = "const error = expect(locator)\n" ++
        "    .not.toBeChecked({ timeout: 100000 })\n" ++
        "    .catch((e) => e)\n" ++
        "    .then(g);\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "async function f() {\n" ++
        "    const error = await expect(locator).not.toBeChecked({ timeout: 1000 " ++
        "}).catch((e) => e);\n" ++
        "}\n";

    const wanted_b = "async function f() {\n" ++
        "    const error = await expect(locator)\n" ++
        "        .not.toBeChecked({ timeout: 1000 })\n" ++
        "        .catch((e) => e);\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "async function f() {\n" ++
        "    const error = await expect(locator).resolves.toBeChecked({ timeout: 1000 " ++
        "}).catch((e) => e);\n" ++
        "}\n";

    const wanted_c = "async function f() {\n" ++
        "    const error = await expect(locator)\n" ++
        "        .resolves.toBeChecked({ timeout: 1000 })\n" ++
        "        .catch((e) => e);\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });
}

test "the arguments of define stay on the line of the call" {
    const source_a = "define(\n" ++
        "    [\"a\", \"b\"],\n" ++
        "    function (a, b) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        ");\n" ++
        "require(\n" ++
        "    [\"a\", \"b\"],\n" ++
        "    function (a, b) {\n" ++
        "        x();\n" ++
        "    }\n" ++
        ");\n";

    const wanted_a = "define([\"a\", \"b\"], function (a, b) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "require([\"a\", \"b\"], function (a, b) {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "define([\"jquery\", \"common/global.context\", \"common/log.event\", " ++
        "\"some_project/square\"], function ($, Context, EventLogger, Square) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "require([\"jquery\", \"common/global.context\", \"common/log.event\", " ++
        "\"some_project/square\"], function ($, Context, EventLogger, Square) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "x = f(\n" ++
        "    \"a\", // c\n" ++
        ");\n" ++
        "x = f(\n" ++
        "    \"a\",\n" ++
        "    // c\n" ++
        ");\n";

    const wanted_b = "define([\n" ++
        "    \"jquery\",\n" ++
        "    \"common/global.context\",\n" ++
        "    \"common/log.event\",\n" ++
        "    \"some_project/square\",\n" ++
        "], function ($, Context, EventLogger, Square) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "require([\n" ++
        "    \"jquery\",\n" ++
        "    \"common/global.context\",\n" ++
        "    \"common/log.event\",\n" ++
        "    \"some_project/square\",\n" ++
        "], function ($, Context, EventLogger, Square) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "x = f(\n" ++
        "    \"a\", // c\n" ++
        ");\n" ++
        "x = f(\n" ++
        "    \"a\",\n" ++
        "    // c\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "a tag with spaces around its slash is written without them" {
    const source_a = "x = <a>b< /a>;\n";
    const wanted_a = "x = <a>b</a>;\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = <a>b< / a>;\n";
    const wanted_b = "x = <a>b</a>;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "x = <a>b</ a>;\n";
    const wanted_c = "x = <a>b</a>;\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "x = <a / >;\n";
    const wanted_d = "x = <a />;\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "x = <a b / >;\n";
    const wanted_e = "x = <a b />;\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "x = <\n" ++
        "a />;\n";

    const wanted_f = "x = <a />;\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });
}

test "a label stays on the line of the statement it names" {
    const source = "function f() { a: for (;;) {} }\n" ++
        "function f() { a:\n" ++
        " for (;;) {} }\n" ++
        "function f() { a:\n" ++
        " for (let i = 0; i < 1; i++) {} }\n" ++
        "function f() { b(); a: for (let lineNumber = startLine, lineCount = endLine; " ++
        "lineNumber <= lineCount; lineNumber++) {} }\n" ++
        "a: for (let lineNumber = startLine, lineCount = endLine; lineNumber <= lineCount; " ++
        "lineNumber++) {}\n" ++
        "function f() { b(); a: while (lineNumbexxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx && " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx <= lineCount) {} }\n" ++
        "function f() { b(); a: for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccccccccc(ddddddd)) {} }\n" ++
        "function f() { b(); a: if (lineNumbexxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx && " ++
        "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx <= lineCount) {} }\n" ++
        "rules: semi: error;\n" ++
        "yoda: error;\n" ++
        "a:\n" ++
        "b:\n" ++
        "c;\n" ++
        "function f() {\n" ++
        "    a:\n" ++
        "    {\n" ++
        "        b;\n" ++
        "    }\n" ++
        "    c:\n" ++
        "    while (d) {}\n" ++
        "    e:;\n" ++
        "    g: // c\n" ++
        "    while (d) {}\n" ++
        "    // c\n" ++
        "    h:\n" ++
        "    // d\n" ++
        "    while (d) {}\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        b:\n" ++
        "        c;\n" ++
        "}\n";

    const wanted = "function f() {\n" ++
        "    a: for (;;) {}\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a: for (;;) {}\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a: for (let i = 0; i < 1; i++) {}\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    b();\n" ++
        "    a: for (\n" ++
        "        let lineNumber = startLine, lineCount = endLine;\n" ++
        "        lineNumber <= lineCount;\n" ++
        "        lineNumber++\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "a: for (\n" ++
        "    let lineNumber = startLine, lineCount = endLine;\n" ++
        "    lineNumber <= lineCount;\n" ++
        "    lineNumber++\n" ++
        ") {}\n" ++
        "function f() {\n" ++
        "    b();\n" ++
        "    a: while (\n" ++
        "        lineNumbexxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx &&\n" ++
        "        xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx <= lineCount\n" ++
        "    ) {}\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    b();\n" ++
        "    a: for (const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa of " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbb.ccccccccccccccccccc(\n" ++
        "        ddddddd,\n" ++
        "    )) {\n" ++
        "    }\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    b();\n" ++
        "    a: if (\n" ++
        "        lineNumbexxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx &&\n" ++
        "        xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx <= lineCount\n" ++
        "    ) {\n" ++
        "    }\n" ++
        "}\n" ++
        "rules: semi: error;\n" ++
        "yoda: error;\n" ++
        "a: b: c;\n" ++
        "function f() {\n" ++
        "    a: {\n" ++
        "        b;\n" ++
        "    }\n" ++
        "    c: while (d) {}\n" ++
        "    e:;\n" ++
        "    // c\n" ++
        "    g: while (d) {}\n" ++
        "    // c\n" ++
        "    // d\n" ++
        "    h: while (d) {}\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "        b: c;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a test callback breaks its pattern when its parameters do not fit" {
    const source_a = "test(\"should record video via page.screencast.start\", async ({ " ++
        "launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_a = "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "test(\"should record video via page.screencast.start\", async ({ " ++
        "launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it(\"should record video via page.screencast.start\", async ({ launchElectronApp " ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.only(\"should record video via page.screencast.start\", async ({ " ++
        "launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async function ({ " ++
        "launchElectronApp }, testInfo) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ launchElectronApp " ++
        "}, testInfo) => x());\n" ++
        "test(\"should record video via page.screencast.start\", async ({ " ++
        "launchElectronApp, anotherFixture }) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ page }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ page }, testInfo) " ++
        "=> {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ page }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ " ++
        "launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ server }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_b = "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.only(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async function ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => x());\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "    anotherFixture,\n" ++
        "}) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    page,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ page }, testInfo) " ++
        "=> {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    page,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_typescript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "test(\"should record video via page.screencast.start\", async ({ " ++
        "server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ " ++
        "contextFactory }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ contextFactory }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ contextFactory }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ browserName " ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ browserName }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ browserName }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ page, " ++
        "server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ page, server }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ page, server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ a }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_c = "test(\"should record video via page.screencast.start\", async ({ " ++
        "server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    contextFactory,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    contextFactory,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    contextFactory,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    browserName,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    browserName,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    browserName,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({\n" ++
        "    page,\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    page,\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    page,\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start123456\", async ({ a }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_typescript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "test(\"should record video via page.screencast.start\", async ({ a }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({ a }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast\", async ({ launchElectronApp, " ++
        "page, server }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video\", async ({ launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "foo(\"should record video via page.screencast.start\", async ({ launchElectronApp " ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ([launchElectronApp, " ++
        "b], testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async (testInfo, { " ++
        "launchElectronApp }) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe(\"should record video via page.screencast.start\", async ({ " ++
        "launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({ launchElectronApp " ++
        "}: Fixtures, testInfo: TestInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it(\"works\", async ({ a }, b) => {\n" ++
        "    x();\n" ++
        "});\n";

    const wanted_d = "test(\"should record video via page.screencast.start\", async ({ a }, " ++
        "testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should work with a long name that pushes the call past the line limit\", " ++
        "async ({\n" ++
        "    a,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "    page,\n" ++
        "    server,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video\", async ({ launchElectronApp }, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "foo(\n" ++
        "    \"should record video via page.screencast.start\",\n" ++
        "    async ({ launchElectronApp }, testInfo) => {\n" ++
        "        x();\n" ++
        "    },\n" ++
        ");\n" ++
        "test(\"should record video via page.screencast.start\", async ([\n" ++
        "    launchElectronApp,\n" ++
        "    b,\n" ++
        "], testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async (testInfo, {\n" ++
        "    launchElectronApp,\n" ++
        "}) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test.describe(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}, testInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "test(\"should record video via page.screencast.start\", async ({\n" ++
        "    launchElectronApp,\n" ++
        "}: Fixtures, testInfo: TestInfo) => {\n" ++
        "    x();\n" ++
        "});\n" ++
        "it(\"works\", async ({ a }, b) => {\n" ++
        "    x();\n" ++
        "});\n";

    try expect_typescript(&.{ .source = source_d, .wanted = wanted_d });
}

test "a comparison after a call keeps its operator on the line of the call" {
    const source = "function f() {\n" ++
        "    if (a) {\n" ++
        "        while (b) {\n" ++
        "            if (\n" ++
        "                ifNoneMatch &&\n" ++
        "                " ++
        "(environment.moduleGraph.getModuleByUrl(urlurlurlurlurlurlurlurlurlurlurlurlurlurlu" ++
        "rl))\n" ++
        "                    ?.transformResult?.etag === ifNoneMatch\n" ++
        "            ) {\n" ++
        "                c();\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    " ++
        "environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(urlurlurlurlurlurlurlurlurlurlu" ++
        "rlurl).c === d\n" ++
        ") {\n" ++
        "    e();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    " ++
        "environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(urlurlurlurlurlurlurlurlurlurlu" ++
        "rlurlurl) === d\n" ++
        ") {\n" ++
        "    e();\n" ++
        "}\n" ++
        "x = a &&\n" ++
        "    " ++
        "environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(urlurlurlurlurlurlurlurlurlurlu" ++
        "rlurlurl) === d;\n" ++
        "x = " ++
        "environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(urlurlurlurlurlurlurlurlurlurlu" ++
        "rlurlurl) === d;\n" ++
        "if " ++
        "(environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(urlurlurlurlurlurlurlurlurlurl" ++
        "urlurlurl) === d) e;\n";

    const wanted = "function f() {\n" ++
        "    if (a) {\n" ++
        "        while (b) {\n" ++
        "            if (\n" ++
        "                ifNoneMatch &&\n" ++
        "                environment.moduleGraph.getModuleByUrl(\n" ++
        "                    urlurlurlurlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "                )?.transformResult?.etag === ifNoneMatch\n" ++
        "            ) {\n" ++
        "                c();\n" ++
        "            }\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(\n" ++
        "        urlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "    ).c === d\n" ++
        ") {\n" ++
        "    e();\n" ++
        "}\n" ++
        "if (\n" ++
        "    a &&\n" ++
        "    environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(\n" ++
        "        urlurlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "    ) === d\n" ++
        ") {\n" ++
        "    e();\n" ++
        "}\n" ++
        "x =\n" ++
        "    a &&\n" ++
        "    environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(\n" ++
        "        urlurlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "    ) === d;\n" ++
        "x =\n" ++
        "    environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(\n" ++
        "        urlurlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "    ) === d;\n" ++
        "if (\n" ++
        "    environmentxxxxxxxxxxxxxxxxxxxxxxxxx.getModuleByUrl(\n" ++
        "        urlurlurlurlurlurlurlurlurlurlurlurlurl,\n" ++
        "    ) === d\n" ++
        ")\n" ++
        "    e;\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "the attributes of an import are a list that fits its line or breaks" {
    const source = "import a22 from \"./a.json\" with {\n" ++
        "type: \"json\" };\n" ++
        "import a23 from \"./a.json\" with { type: \"json\", bbbbbbbbbbbbbbbbbbbbbbbbbb: " ++
        "\"cccccccccccccccccccccccccccccccccc\" };\n" ++
        "import a24 from \"./a.json\" with {\n" ++
        "    // c\n" ++
        "    type: \"json\", bbbbbbbbbbbbbbbbbbbbbbbbbb: " ++
        "\"cccccccccccccccccccccccccccccccccc\" };\n" ++
        "import a25 from " ++
        "\"./aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js" ++
        "on\" with { type: \"json\" };\n" ++
        "export * from " ++
        "\"./aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js" ++
        "on\" with { type: \"json\" };\n" ++
        "import a26 from \"./a.json\" with { type: \"json\" // c\n" ++
        "};\n" ++
        "import {\n" ++
        "    a } from \"b\";\n" ++
        "export {\n" ++
        "    a };\n" ++
        "import c from \"b\" with {\n" ++
        "    d: \"e\" };\n" ++
        "import {\n" ++
        "    \"a b\" as d } from \"b\";\n" ++
        "import {\n" ++
        "    \"a b\" as d2, // c\n" ++
        "    e } from \"b\";\n" ++
        "import e5, {\n" ++
        "    \"a b\" as d3 } from \"b\";\n" ++
        "export {\n" ++
        "    e as \"a b\" };\n" ++
        "import {\n" ++
        "    /* d */ e7 } from \"e\";\n" ++
        "import {\n" ++
        "    // d\n" ++
        "    e8 } from \"e\";\n" ++
        "import {\n" ++
        "} from \"e\";\n" ++
        "import {\n" ++
        "    e9,\n" ++
        "\n" ++
        "    // d\n" ++
        "    e10 } from \"e\";\n";

    const wanted = "import a22 from \"./a.json\" with { type: \"json\" };\n" ++
        "import a23 from \"./a.json\" with {\n" ++
        "    type: \"json\",\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbb: \"cccccccccccccccccccccccccccccccccc\",\n" ++
        "};\n" ++
        "import a24 from \"./a.json\" with {\n" ++
        "    // c\n" ++
        "    type: \"json\",\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbb: \"cccccccccccccccccccccccccccccccccc\",\n" ++
        "};\n" ++
        "import a25 from " ++
        "\"./aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js" ++
        "on\" with {\n" ++
        "    type: \"json\",\n" ++
        "};\n" ++
        "export * from " ++
        "\"./aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.js" ++
        "on\" with {\n" ++
        "    type: \"json\",\n" ++
        "};\n" ++
        "import a26 from \"./a.json\" with {\n" ++
        "    type: \"json\", // c\n" ++
        "};\n" ++
        "import { a } from \"b\";\n" ++
        "export { a };\n" ++
        "import c from \"b\" with { d: \"e\" };\n" ++
        "import { \"a b\" as d } from \"b\";\n" ++
        "import {\n" ++
        "    \"a b\" as d2, // c\n" ++
        "    e,\n" ++
        "} from \"b\";\n" ++
        "import e5, { \"a b\" as d3 } from \"b\";\n" ++
        "export { e as \"a b\" };\n" ++
        "import { /* d */ e7 } from \"e\";\n" ++
        "import {\n" ++
        "    // d\n" ++
        "    e8,\n" ++
        "} from \"e\";\n" ++
        "import {} from \"e\";\n" ++
        "import {\n" ++
        "    e9,\n" ++
        "    // d\n" ++
        "    e10,\n" ++
        "} from \"e\";\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a blank line between the members of a printed list is dropped" {
    const source_a = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    const wanted_a = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    try expect_javascript(&.{ .source = source_b, .wanted = source_b });

    const source_c = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    const wanted_c = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    const wanted_d = "import {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "} from \"a\";\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n";

    const wanted_e = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });

    const source_g = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n";

    const wanted_g = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });

    const source_h = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n";

    const wanted_h = "import { alphaBetaGammaDelta1EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta2EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "import { alphaBetaGammaDelta3EpsilonZetaEtaThetaIota } from \"a\";\n" ++
        "\n" ++
        "export {\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "};\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n" ++
        "for (\n" ++
        "    let alphaBetaGammaDelta1EpsilonZetaEtaThetaIota = 0;\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota < 1;\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota++\n" ++
        ") {}\n";

    try expect_javascript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    const wanted_i = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "        // note\n" ++
        "\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = source_j });

    const source_k = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "\n" ++
        "        // note\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    const wanted_k = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "        // note\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "\n" ++
        "        // note\n" ++
        "\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    const wanted_l = "const a = (\n" ++
        "    <div\n" ++
        "        alphaBetaGammaDelta1EpsilonZetaEtaThetaIota=\"one\"\n" ++
        "        // note\n" ++
        "\n" ++
        "        alphaBetaGammaDelta2EpsilonZetaEtaThetaIota=\"two\"\n" ++
        "    >\n" ++
        "        b\n" ++
        "    </div>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_l, .wanted = wanted_l });

    const source_m = "type A =\n" ++
        "    | B\n" ++
        "\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "    // note\n" ++
        "\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "\n" ++
        "    // note\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "    // note\n" ++
        "\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "\n" ++
        "    // note\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n";

    const wanted_m = "type A = B | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "    // note\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "\n" ++
        "    // note\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | B\n" ++
        "\n" ++
        "    // note\n" ++
        "    | C;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "    // note\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "\n" ++
        "    // note\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A =\n" ++
        "    | alphaBetaGammaDelta1EpsilonZetaEtaThetaIota\n" ++
        "\n" ++
        "    // note\n" ++
        "    | alphaBetaGammaDelta2EpsilonZetaEtaThetaIota\n" ++
        "    | alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n";

    try expect_typescript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n";

    const wanted_n = "type A = alphaBetaGammaDelta1EpsilonZetaEtaThetaIota &\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota &\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota;\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n" ++
        "type A = [\n" ++
        "    alphaBetaGammaDelta1EpsilonZetaEtaThetaIota,\n" ++
        "    // note\n" ++
        "\n" ++
        "    alphaBetaGammaDelta2EpsilonZetaEtaThetaIota,\n" ++
        "    alphaBetaGammaDelta3EpsilonZetaEtaThetaIota,\n" ++
        "];\n";

    try expect_typescript(&.{ .source = source_n, .wanted = wanted_n });
}

test "a blank line after a decorator or before else is dropped" {
    const source_a = "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "// note\n" ++
        "\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "class A {\n" ++
        "    @d()\n" ++
        "\n" ++
        "    b() {}\n" ++
        "}\n";

    const wanted_a = "if (a) {\n" ++
        "    b();\n" ++
        "} else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "// note\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "if (a) {\n" ++
        "    b();\n" ++
        "}\n" ++
        "\n" ++
        "// note\n" ++
        "else {\n" ++
        "    c();\n" ++
        "}\n" ++
        "class A {\n" ++
        "    @d()\n" ++
        "    b() {}\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    @d()\n" ++
        "    // note\n" ++
        "\n" ++
        "    b() {}\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = source_b });

    const source_c = "class A {\n" ++
        "    @d()\n" ++
        "\n" ++
        "    // note\n" ++
        "    b() {}\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    @d()\n" ++
        "    // note\n" ++
        "    b() {}\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "class A {\n" ++
        "    @d()\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    b() {}\n" ++
        "}\n" ++
        "if (a) b();\n" ++
        "\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "// note\n" ++
        "\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "\n" ++
        "// note\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "\n" ++
        "// note\n" ++
        "\n" ++
        "else c();\n";

    const wanted_d = "class A {\n" ++
        "    @d()\n" ++
        "    // note\n" ++
        "\n" ++
        "    b() {}\n" ++
        "}\n" ++
        "if (a) b();\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "// note\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "// note\n" ++
        "else c();\n" ++
        "if (a) b();\n" ++
        "// note\n" ++
        "else c();\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "\n" ++
        "class A {}\n";

    const wanted_e = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "class A {}\n";

    try expect_typescript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "// note\n" ++
        "\n" ++
        "class A {}\n";

    const wanted_f = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "// note\n" ++
        "class A {}\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "\n" ++
        "// note\n" ++
        "class A {}\n";

    try expect_typescript(&.{ .source = source_g, .wanted = source_g });

    const source_h = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "\n" ++
        "// note\n" ++
        "\n" ++
        "class A {}\n";

    const wanted_h = "@d({\n" ++
        "    a: 1,\n" ++
        "})\n" ++
        "\n" ++
        "// note\n" ++
        "class A {}\n";

    try expect_typescript(&.{ .source = source_h, .wanted = wanted_h });

    const source_i = "class A {\n" ++
        "    @a.b\n" ++
        "\n" ++
        "    c: string;\n" ++
        "}\n";

    const wanted_i = "class A {\n" ++
        "    @a.b\n" ++
        "    c: string;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "class A {\n" ++
        "    @a.b\n" ++
        "    // note\n" ++
        "\n" ++
        "    c: string;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_j, .wanted = source_j });

    const source_k = "class A {\n" ++
        "    @a.b\n" ++
        "\n" ++
        "    // note\n" ++
        "    c: string;\n" ++
        "}\n";

    const wanted_k = "class A {\n" ++
        "    @a.b\n" ++
        "    // note\n" ++
        "    c: string;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_k, .wanted = wanted_k });

    const source_l = "class A {\n" ++
        "    @a.b\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    c: string;\n" ++
        "}\n";

    const wanted_l = "class A {\n" ++
        "    @a.b\n" ++
        "    // note\n" ++
        "\n" ++
        "    c: string;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_l, .wanted = wanted_l });
}

test "a blank line between empty cases is kept" {
    const source_a = "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "    // note\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    // note\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = source_a });

    const source_b = "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "    // note\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    // note\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case 1:\n" ++
        "\n" ++
        "    // note\n" ++
        "\n" ++
        "    case 2:\n" ++
        "        b();\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source_b, .wanted = source_b });
}

test "parentheses that span lines around the body of an arrow are removed" {
    const source_a = "x = (a) => (\n" ++
        "    f(a)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b.c(d).e(f)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a ? b : c\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a && b\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    new A()\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    [a]\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    `a`\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    !a\n" ++
        ");\n" ++
        "x = async (a) => (\n" ++
        "    await a\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    <a />\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b`c`\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    function () { a; }\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    class {}\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a?.b?.()\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    import(\"a\")\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a++\n" ++
        ");\n" ++
        "a ? (b) =>\n" ++
        "    d : (e) =>\n" ++
        "    g;\n" ++
        "x = (a) => (\n" ++
        "    a.b[c]\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && ccccccccccccccccc\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && \n" ++
        "    bbb\n" ++
        ");\n" ++
        "f((a) => (\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && ccccccccccccccccc\n" ++
        "));\n" ++
        "f((a) => (\n" ++
        "    aaa && bbb\n" ++
        "));\n" ++
        "x = (a) => (\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccc" ++
        "ccccccccccc(d, e)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    aaaaaaaaaaaaaaa(b).bbbbbbbbbbbbbbbbbbbb(c).bbbbbbbbbbbbbb.ccccccccccccccccc(d, " ++
        "e).aaaaaaaaaaaaaaaaa()\n" ++
        ");\n" ++
        "f((a) => (\n" ++
        "    aaaaaaaaaaaaaaa(b).bbbbbbbbbbbbbbbbbbbb(c).bbbbbbbbbbbbbb.ccccccccccccccccc(d, " ++
        "e).aaaaaaaaaaaaaaaaa()\n" ++
        "));\n" ++
        "const mapStateToProps = (state) => (\n" ++
        "    Object.assign({}, state, { a: 1,\n" ++
        "        b: 2 })\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    // c\n" ++
        "    f(a)\n" ++
        ");\n";

    const wanted_a = "x = (a) => f(a);\n" ++
        "x = (a) => a.b;\n" ++
        "x = (a) => a.b.c(d).e(f);\n" ++
        "x = (a) => (a ? b : c);\n" ++
        "x = (a) => a && b;\n" ++
        "x = (a) => new A();\n" ++
        "x = (a) => [a];\n" ++
        "x = (a) => `a`;\n" ++
        "x = (a) => !a;\n" ++
        "x = async (a) => await a;\n" ++
        "x = (a) => <a />;\n" ++
        "x = (a) => a.b`c`;\n" ++
        "x = (a) =>\n" ++
        "    function () {\n" ++
        "        a;\n" ++
        "    };\n" ++
        "x = (a) => class {};\n" ++
        "x = (a) => a?.b?.();\n" ++
        "x = (a) => import(\"a\");\n" ++
        "x = (a) => a++;\n" ++
        "a ? (b) => d : (e) => g;\n" ++
        "x = (a) => a.b[c];\n" ++
        "x = (a) =>\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &&\n" ++
        "    ccccccccccccccccc;\n" ++
        "x = (a) => aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbb;\n" ++
        "f(\n" ++
        "    (a) =>\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &&\n" ++
        "        ccccccccccccccccc,\n" ++
        ");\n" ++
        "f((a) => aaa && bbb);\n" ++
        "x = (a) =>\n" ++
        "    " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccc" ++
        "ccccccccccc(\n" ++
        "        d,\n" ++
        "        e,\n" ++
        "    );\n" ++
        "x = (a) =>\n" ++
        "    aaaaaaaaaaaaaaa(b)\n" ++
        "        .bbbbbbbbbbbbbbbbbbbb(c)\n" ++
        "        .bbbbbbbbbbbbbb.ccccccccccccccccc(d, e)\n" ++
        "        .aaaaaaaaaaaaaaaaa();\n" ++
        "f((a) =>\n" ++
        "    aaaaaaaaaaaaaaa(b)\n" ++
        "        .bbbbbbbbbbbbbbbbbbbb(c)\n" ++
        "        .bbbbbbbbbbbbbb.ccccccccccccccccc(d, e)\n" ++
        "        .aaaaaaaaaaaaaaaaa(),\n" ++
        ");\n" ++
        "const mapStateToProps = (state) => Object.assign({}, state, { a: 1, b: 2 });\n" ++
        "x = (a) =>\n" ++
        "    // c\n" ++
        "    f(a);\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = (a) => (\n" ++
        "    f(a)\n" ++
        ") // c\n" ++
        "y;\n" ++
        "x = (a) => ( // c\n" ++
        "    f(a)\n" ++
        ");\n" ++
        "x = (a) => /* c */ (\n" ++
        "    f(a)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a, b\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    (b) => 1\n" ++
        ") /* b */;\n" ++
        "x = (a) => (\n" ++
        "    (b) => 1\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    b\n" ++
        ") /* b */;\n" ++
        "x = (a) => (\n" ++
        "    (b) => 1 /* b */\n" ++
        ");\n" ++
        "x = (a) => ((b) => 1\n" ++
        ") /* b */;\n" ++
        "f((a) => (\n" ++
        "  (b) => (1, 2, 3) /* b */\n" ++
        "));\n" ++
        "f((a) => (\n" ++
        "  (b) => (1, 2, 3)\n" ++
        ") /* b */);\n" ++
        "const middleware = (store) => (\n" ++
        "    (next) => (\n" ++
        "        (action) => {\n" ++
        "            a();\n" ++
        "            return next(action);\n" ++
        "        }\n" ++
        "    )\n" ++
        ");\n";

    const wanted_b = "x = (a) => f(a); // c\n" ++
        "y;\n" ++
        "x = (\n" ++
        "    a, // c\n" ++
        ") => f(a);\n" ++
        "x = (a) => /* c */ f(a);\n" ++
        "x = (a) => (a, b);\n" ++
        "x = (a) => (b) => 1 /* b */;\n" ++
        "x = (a) => (b) => 1;\n" ++
        "x = (a) => b /* b */;\n" ++
        "x = (a) => (b) => 1 /* b */;\n" ++
        "x = (a) => (b) => 1 /* b */;\n" ++
        "f((a) => (b) => (1, 2, 3) /* b */);\n" ++
        "f((a) => (b) => (1, 2, 3) /* b */);\n" ++
        "const middleware = (store) => (next) => (action) => {\n" ++
        "    a();\n" ++
        "    return next(action);\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const middleware = (store) => (\n" ++
        "    (next) => (\n" ++
        "        async (action) => (\n" ++
        "            next(action)\n" ++
        "        )\n" ++
        "    )\n" ++
        ");\n";

    const wanted_c = "const middleware = (store) => (next) => async (action) => " ++
        "next(action);\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const middleware = (storeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee) => (\n" ++
        "    (nextttttttttttttttttttttttttttttttttttttttttttttttttttttt) => (\n" ++
        "        next(action)\n" ++
        "    )\n" ++
        ");\n" ++
        "foo(bar, (store) => (\n" ++
        "    (next) => (\n" ++
        "        (action) => {\n" ++
        "            a();\n" ++
        "            return next(action);\n" ++
        "        }\n" ++
        "    )\n" ++
        "));\n" ++
        "export default (a) => (\n" ++
        "    // c\n" ++
        "    (b) => {\n" ++
        "        c;\n" ++
        "    }\n" ++
        ");\n";

    const wanted_d = "const middleware =\n" ++
        "    (storeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee) =>\n" ++
        "    (nextttttttttttttttttttttttttttttttttttttttttttttttttttttt) =>\n" ++
        "        next(action);\n" ++
        "foo(bar, (store) => (next) => (action) => {\n" ++
        "    a();\n" ++
        "    return next(action);\n" ++
        "});\n" ++
        "export default (a) =>\n" ++
        "    // c\n" ++
        "    (b) => {\n" ++
        "        c;\n" ++
        "    };\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "export default (a) => (\n" ++
        "    /* c */ (b) => {\n" ++
        "        c;\n" ++
        "    }\n" ++
        ");\n";

    const wanted_e = "export default (a) => /* c */ (b) => {\n" ++
        "    c;\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "export default (a) => (\n" ++
        "    /** c\n" ++
        "     */\n" ++
        "    (b) => {\n" ++
        "        c;\n" ++
        "    }\n" ++
        ");\n";

    const wanted_f = "export default (a) =>\n" ++
        "    /** c\n" ++
        "     */\n" ++
        "    (b) => {\n" ++
        "        c;\n" ++
        "    };\n";

    try expect_javascript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "x = (a) => (\n" ++
        "    f(a)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b.c(d).e(f)\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a ? b : c\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a && b\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    new A()\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    [a]\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    `a`\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    !a\n" ++
        ");\n" ++
        "x = async (a) => (\n" ++
        "    await a\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a.b`c`\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    function () { a; }\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    class {}\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a?.b?.()\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    import(\"a\")\n" ++
        ");\n" ++
        "x = (a) => (\n" ++
        "    a++\n" ++
        ");\n" ++
        "a ? (b) =>\n" ++
        "    d : (e) =>\n" ++
        "    g;\n" ++
        "x = (a) => (\n" ++
        "    a.b[c]\n" ++
        ");\n" ++
        "const middleware = (store: A) => (\n" ++
        "    (next: B): C => (\n" ++
        "        (action) => {\n" ++
        "            a();\n" ++
        "            return next(action);\n" ++
        "        }\n" ++
        "    )\n" ++
        ");\n";

    const wanted_g = "x = (a) => f(a);\n" ++
        "x = (a) => a.b;\n" ++
        "x = (a) => a.b.c(d).e(f);\n" ++
        "x = (a) => (a ? b : c);\n" ++
        "x = (a) => a && b;\n" ++
        "x = (a) => new A();\n" ++
        "x = (a) => [a];\n" ++
        "x = (a) => `a`;\n" ++
        "x = (a) => !a;\n" ++
        "x = async (a) => await a;\n" ++
        "x = (a) => a.b`c`;\n" ++
        "x = (a) =>\n" ++
        "    function () {\n" ++
        "        a;\n" ++
        "    };\n" ++
        "x = (a) => class {};\n" ++
        "x = (a) => a?.b?.();\n" ++
        "x = (a) => import(\"a\");\n" ++
        "x = (a) => a++;\n" ++
        "a ? (b) => d : (e) => g;\n" ++
        "x = (a) => a.b[c];\n" ++
        "const middleware =\n" ++
        "    (store: A) =>\n" ++
        "    (next: B): C =>\n" ++
        "    (action) => {\n" ++
        "        a();\n" ++
        "        return next(action);\n" ++
        "    };\n";

    try expect_typescript(&.{ .source = source_g, .wanted = wanted_g });
}

test "the parentheses of a setter never break" {
    const source_a = "class A {\n" ++
        "    set foo({ aaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
        "ccccccccccccccccccccccc }) {}\n" ++
        "}\n";

    const wanted_a = "class A {\n" ++
        "    set foo({\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        ccccccccccccccccccccccc,\n" ++
        "    }) {}\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "class A {\n" ++
        "    set foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc) {}\n" ++
        "}\n" ++
        "x = {\n" ++
        "    set foo(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb.cccccccccccccccc) {},\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_b, .wanted = source_b });
}

test "the body of an arrow in a conditional branch follows the arrow" {
    const source_a = "x = a ? (b) =>\n" ++
        "  ({ a: b }) : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  (c) : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  [c] : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  (c, d) : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  ({ a: b }.c) : e;\n" ++
        "x = a ? b =>\n" ++
        "  `c` : e;\n" ++
        "x = a ? b =>\n" ++
        "  c`c` : e;\n" ++
        "x = a ? b =>\n" ++
        "  function () { d; } : e;\n" ++
        "x = a ? b =>\n" ++
        "  class {} : e;\n" ++
        "x = a ? b =>\n" ++
        "  { c; } : e;\n" ++
        "x = a ? b =>\n" ++
        "  await_(c) : e;\n" ++
        "x = a ? b =>\n" ++
        "  new C({ a: 1 }) : e;\n" ++
        "x = a ? b =>\n" ++
        "  // c\n" ++
        "  d : e;\n" ++
        "x = a ? b =>\n" ++
        "  /* c */ d : e;\n" ++
        "x = a ? (b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd) : e;\n" ++
        "x = (b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd);\n" ++
        "x = (b) =>\n" ++
        "  (c, d);\n" ++
        "f((b) =>\n" ++
        "  (c, d));\n" ++
        "f((b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd));\n" ++
        "f((b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd), 1);\n" ++
        "f(1, (b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd));\n" ++
        "x = { a: (b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd) };\n" ++
        "x = [(b) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd)];\n" ++
        "(b) =>\n" ++
        "  (c, d);\n" ++
        "x = (b) => (c) =>\n" ++
        "  (cccccccccccccccccccccccccccccccccccccccccccc, " ++
        "dddddddddddddddddddddddddddddddddddddddddddddddd);\n";

    const wanted_a = "x = a ? (b) => ({ a: b }) : e;\n" ++
        "x = a ? (b) => c : e;\n" ++
        "x = a ? (b) => [c] : e;\n" ++
        "x = a ? (b) => (c, d) : e;\n" ++
        "x = a ? (b) => ({ a: b }).c : e;\n" ++
        "x = a ? (b) => `c` : e;\n" ++
        "x = a ? (b) => c`c` : e;\n" ++
        "x = a\n" ++
        "    ? (b) =>\n" ++
        "          function () {\n" ++
        "              d;\n" ++
        "          }\n" ++
        "    : e;\n" ++
        "x = a ? (b) => class {} : e;\n" ++
        "x = a\n" ++
        "    ? (b) => {\n" ++
        "          c;\n" ++
        "      }\n" ++
        "    : e;\n" ++
        "x = a ? (b) => await_(c) : e;\n" ++
        "x = a ? (b) => new C({ a: 1 }) : e;\n" ++
        "x = a\n" ++
        "    ? (b) =>\n" ++
        "          // c\n" ++
        "          d\n" ++
        "    : e;\n" ++
        "x = a ? (b) => /* c */ d : e;\n" ++
        "x = a\n" ++
        "    ? (b) => (\n" ++
        "          cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "          dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "      )\n" ++
        "    : e;\n" ++
        "x = (b) => (\n" ++
        "    cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "    dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        ");\n" ++
        "x = (b) => (c, d);\n" ++
        "f((b) => (c, d));\n" ++
        "f(\n" ++
        "    (b) => (\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "    ),\n" ++
        ");\n" ++
        "f(\n" ++
        "    (b) => (\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "    ),\n" ++
        "    1,\n" ++
        ");\n" ++
        "f(\n" ++
        "    1,\n" ++
        "    (b) => (\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "    ),\n" ++
        ");\n" ++
        "x = {\n" ++
        "    a: (b) => (\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "    ),\n" ++
        "};\n" ++
        "x = [\n" ++
        "    (b) => (\n" ++
        "        cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "        dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        "    ),\n" ++
        "];\n" ++
        "(b) => (c, d);\n" ++
        "x = (b) => (c) => (\n" ++
        "    cccccccccccccccccccccccccccccccccccccccccccc,\n" ++
        "    dddddddddddddddddddddddddddddddddddddddddddddddd\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = (b) =>\n" ++
        "  (c, d).e;\n";

    const wanted_b = "x = (b) => (c, d).e;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });
}

test "the declarators of a block inside a block stand on their own lines" {
    const source_a = "f();\n" ++
        "{\n" ++
        "  var a = b.c, d = a.e;\n" ++
        "}\n" ++
        "f()\n" ++
        "{\n" ++
        "  var a = b.c, d = a.e;\n" ++
        "}\n" ++
        "function g() {\n" ++
        "  f();\n" ++
        "  {\n" ++
        "    var a = b.c, d = a.e;\n" ++
        "  }\n" ++
        "}\n" ++
        "{\n" ++
        "  {\n" ++
        "    var a = b.c, d = a.e;\n" ++
        "  }\n" ++
        "  {\n" ++
        "    var a = b.c, d = a.e;\n" ++
        "  }\n" ++
        "}\n" ++
        "{\n" ++
        "  {\n" ++
        "    if (a) b = c, d = e;\n" ++
        "    a(b ? c : d, function () { var a = 1, b = 2; });\n" ++
        "    const x = { a, b }, y = 1;\n" ++
        "    for (var i = 0, j = 1; i < j; i++) { let q = 1, r = 2; }\n" ++
        "  }\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "  case b: {\n" ++
        "    {\n" ++
        "      let c = 1, d = 2;\n" ++
        "    }\n" ++
        "    {\n" ++
        "      let c = 1, d = 2;\n" ++
        "    }\n" ++
        "  }\n" ++
        "}\n" ++
        "a: {\n" ++
        "  {\n" ++
        "    let c = 1, d = 2;\n" ++
        "  }\n" ++
        "}\n" ++
        "{\n" ++
        "  // c\n" ++
        "  {\n" ++
        "    let c = 1, d = 2;\n" ++
        "  }\n" ++
        "}\n" ++
        "{ /* c */ {\n" ++
        "    let c = 1, d = 2;\n" ++
        "  }\n" ++
        "}\n" ++
        "f(); // c\n" ++
        "{\n" ++
        "  let c = 1, d = 2;\n" ++
        "}\n" ++
        "class A { static { { let c = 1, d = 2; } } }\n";

    const wanted_a = "f();\n" ++
        "{\n" ++
        "    var a = b.c,\n" ++
        "        d = a.e;\n" ++
        "}\n" ++
        "f();\n" ++
        "{\n" ++
        "    var a = b.c,\n" ++
        "        d = a.e;\n" ++
        "}\n" ++
        "function g() {\n" ++
        "    f();\n" ++
        "    {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "    }\n" ++
        "    {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    {\n" ++
        "        if (a) (b = c), (d = e);\n" ++
        "        a(b ? c : d, function () {\n" ++
        "            var a = 1,\n" ++
        "                b = 2;\n" ++
        "        });\n" ++
        "        const x = { a, b },\n" ++
        "            y = 1;\n" ++
        "        for (var i = 0, j = 1; i < j; i++) {\n" ++
        "            let q = 1,\n" ++
        "                r = 2;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case b: {\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "a: {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    // c\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    /* c */ {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "f(); // c\n" ++
        "{\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "class A {\n" ++
        "    static {\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "() => { { let c = 1, d = 2; } };\n" ++
        "class A { static { let c = 1, d = 2; } }\n";

    const wanted_b = "() => {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "};\n" ++
        "class A {\n" ++
        "    static {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "class A { static async *a() { let c = 1, d = 2; } static b = { c, d " ++
        "}; static c() { { let c = 1, d = 2; } } }\n" ++
        "x = { a: { b, c }, d: { e() { { let c = 1, d = 2; } } } };\n" ++
        "if (a) { { let c = 1, d = 2; } } else { { let c = 1, d = 2; } }\n" ++
        "try { { let c = 1, d = 2; } } catch { { let c = 1, d = 2; } } finally { { let c = " ++
        "1, d = 2; } }\n" ++
        "do { { let c = 1, d = 2; } } while (a); for (;;) { { let c = 1, d = 2; } } a: { " ++
        "let c = 1, d = 2; }\n" ++
        "switch (a) { case b: { let c = 1, d = 2; } default: { let c = 1, d = 2; { let c = " ++
        "1, d = 2; } } }\n" ++
        "f({ a, b }); { let c = 1, d = 2; } g(function () { { let c = 1, d = 2; } }, { c, d " ++
        "});\n" ++
        "switch (x) {\n" ++
        "  case A:\n" ++
        "    {\n" ++
        "      var a = b.c,\n" ++
        "          d = a.e;\n" ++
        "      f();\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  case A: {\n" ++
        "    var a = b.c,\n" ++
        "        d = a.e;\n" ++
        "    f();\n" ++
        "  }\n" ++
        "}\n" ++
        "{\n" ++
        "  {\n" ++
        "    var a = b.c,\n" ++
        "        d = a.e;\n" ++
        "  }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  case A:\n" ++
        "    {\n" ++
        "      {\n" ++
        "      var a = b.c,\n" ++
        "          d = a.e;\n" ++
        "      f();\n" ++
        "      }\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  case A:\n" ++
        "    var a = b.c,\n" ++
        "        d = a.e;\n" ++
        "    f();\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  default:\n" ++
        "    {\n" ++
        "      var a = b.c,\n" ++
        "          d = a.e;\n" ++
        "      f();\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  case A:\n" ++
        "    {\n" ++
        "      {\n" ++
        "        var a = b.c, d = a.e;\n" ++
        "      }\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "  case A:\n" ++
        "  case B:\n" ++
        "    {\n" ++
        "      g();\n" ++
        "      {\n" ++
        "        // c\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "        f();\n" ++
        "      }\n" ++
        "    }\n" ++
        "}\n";

    const wanted_c = "class A {\n" ++
        "    static async *a() {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "    static b = { c, d };\n" ++
        "    static c() {\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "x = {\n" ++
        "    a: { b, c },\n" ++
        "    d: {\n" ++
        "        e() {\n" ++
        "            {\n" ++
        "                let c = 1,\n" ++
        "                    d = 2;\n" ++
        "            }\n" ++
        "        },\n" ++
        "    },\n" ++
        "};\n" ++
        "if (a) {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "} else {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "try {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "} catch {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "} finally {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "do {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "} while (a);\n" ++
        "for (;;) {\n" ++
        "    {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "}\n" ++
        "a: {\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "switch (a) {\n" ++
        "    case b: {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "    }\n" ++
        "    default: {\n" ++
        "        let c = 1,\n" ++
        "            d = 2;\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "f({ a, b });\n" ++
        "{\n" ++
        "    let c = 1,\n" ++
        "        d = 2;\n" ++
        "}\n" ++
        "g(\n" ++
        "    function () {\n" ++
        "        {\n" ++
        "            let c = 1,\n" ++
        "                d = 2;\n" ++
        "        }\n" ++
        "    },\n" ++
        "    { c, d },\n" ++
        ");\n" ++
        "switch (x) {\n" ++
        "    case A: {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "        f();\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    case A: {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "        f();\n" ++
        "    }\n" ++
        "}\n" ++
        "{\n" ++
        "    {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    case A: {\n" ++
        "        {\n" ++
        "            var a = b.c,\n" ++
        "                d = a.e;\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    case A:\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "        f();\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    default: {\n" ++
        "        var a = b.c,\n" ++
        "            d = a.e;\n" ++
        "        f();\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    case A: {\n" ++
        "        {\n" ++
        "            var a = b.c,\n" ++
        "                d = a.e;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n" ++
        "switch (x) {\n" ++
        "    case A:\n" ++
        "    case B: {\n" ++
        "        g();\n" ++
        "        {\n" ++
        "            // c\n" ++
        "            var a = b.c,\n" ++
        "                d = a.e;\n" ++
        "            f();\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() {\n" ++
        "  switch (x) {\n" ++
        "  case A:\n" ++
        "    {\n" ++
        "      {\n" ++
        "        var _a = b.c,\n" ++
        "            d = _a.e,\n" ++
        "            g = _a.h;\n" ++
        "        f();\n" ++
        "      }\n" ++
        "      return;\n" ++
        "    }\n" ++
        "  }\n" ++
        "}\n";

    const wanted_d = "function f() {\n" ++
        "    switch (x) {\n" ++
        "        case A: {\n" ++
        "            {\n" ++
        "                var _a = b.c,\n" ++
        "                    d = _a.e,\n" ++
        "                    g = _a.h;\n" ++
        "                f();\n" ++
        "            }\n" ++
        "            return;\n" ++
        "        }\n" ++
        "    }\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "x = <a b={{ c: d }}>{{ e: f }}</a>;\n" ++
        "<A a={{ b: 1, c: 2 }}>{{ d: 1, e: 2 }}{f}</A>;\n";

    const wanted_e = "x = <a b={{ c: d }}>{{ e: f }}</a>;\n" ++
        "<A a={{ b: 1, c: 2 }}>\n" ++
        "    {{ d: 1, e: 2 }}\n" ++
        "    {f}\n" ++
        "</A>;\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });
}

test "a logical chain that ends in a JSX element keeps the line of its value" {
    const source_a = "const x = a && b && (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = source_a });

    const source_b = "const x = a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = source_b });

    const source_c = "const x = a && b && (\n" ++
        "    /* c */\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = <a>{a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ")}</a>;\n" ++
        "function f() {\n" ++
        "    return a && b && (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n" ++
        "}\n" ++
        "f(a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        "));\n";

    const wanted_c = "const x = a && b && (\n" ++
        "    /* c */\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {a && b && (\n" ++
        "            // c\n" ++
        "            <b />\n" ++
        "        )}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        a &&\n" ++
        "        b && (\n" ++
        "            // c\n" ++
        "            <b />\n" ++
        "        )\n" ++
        "    );\n" ++
        "}\n" ++
        "f(\n" ++
        "    a && b && (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const x = { a: a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ") };\n";

    const wanted_d = "const x = {\n" ++
        "    a: a && b && (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    ),\n" ++
        "};\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "const x = () => a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    const wanted_e = "const x = () =>\n" ++
        "    a &&\n" ++
        "    b && (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "const x = (a && b) || (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_f, .wanted = source_f });

    const source_g = "const x = a && b && c && (\n" ++
        "    // c\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_g, .wanted = source_g });

    const source_h = "const x = a && b && /* c */ <b />;\n";

    try expect_javascript(&.{ .source = source_h, .wanted = source_h });

    const source_i = "const x = a && aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    const wanted_i = "const x = a &&\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "        // c\n" ++
        "        <b />\n" ++
        "    );\n";

    try expect_javascript(&.{ .source = source_i, .wanted = wanted_i });

    const source_j = "const x = a && aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "    <b />\n" ++
        ");\n" ++
        "a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    const wanted_j = "const x = a &&\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && <b />;\n" ++
        "a && b && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_j, .wanted = wanted_j });

    const source_k = "const x = a.b(c) && b.c(d) && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_k, .wanted = source_k });

    const source_l = "const x = !a && b === c && (\n" ++
        "    // c\n" ++
        "    <b />\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_l, .wanted = source_l });

    const source_m = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && <b " ++
        "c=\"dddddddddddddddddddddddddddddddddddddddd\" " ++
        "e=\"ffffffffffffffffffffffffffffffffffffffff\" />;\n";

    const wanted_m = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &&\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && (\n" ++
        "        <b\n" ++
        "            c=\"dddddddddddddddddddddddddddddddddddddddd\"\n" ++
        "            e=\"ffffffffffffffffffffffffffffffffffffffff\"\n" ++
        "        />\n" ++
        "    );\n";

    try expect_javascript(&.{ .source = source_m, .wanted = wanted_m });

    const source_n = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && <b />;\n";

    const wanted_n = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &&\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && <b />;\n";

    try expect_javascript(&.{ .source = source_n, .wanted = wanted_n });

    const source_o = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ");\n" ++
        "function f() { return p && q && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "); }\n" ++
        "export default p && q && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ");\n" ++
        "x = a ? p && q && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ") : b;\n" ++
        "class A { b = p && q && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "); }\n";

    const wanted_o = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb &&\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        p &&\n" ++
        "        q && (\n" ++
        "            <b>\n" ++
        "                <c />\n" ++
        "                <d />\n" ++
        "            </b>\n" ++
        "        )\n" ++
        "    );\n" ++
        "}\n" ++
        "export default p && q && (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n" ++
        "x = a\n" ++
        "    ? p &&\n" ++
        "      q && (\n" ++
        "          <b>\n" ++
        "              <c />\n" ++
        "              <d />\n" ++
        "          </b>\n" ++
        "      )\n" ++
        "    : b;\n" ++
        "class A {\n" ++
        "    b = p && q && (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_o, .wanted = wanted_o });

    const source_p = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ");\n";

    const wanted_p = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_p, .wanted = wanted_p });

    const source_q = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ");\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
        "&& (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
        "&& (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "x = <a>{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
        "&& (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ")}</a>;\n" ++
        "x = <a>{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ")}</a>;\n";

    const wanted_q = "const x = aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "f(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        ");\n" ++
        "f(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "            <b>\n" ++
        "                <c />\n" ++
        "                <d />\n" ++
        "            </b>\n" ++
        "        ),\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa && " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "            <b>\n" ++
        "                <c />\n" ++
        "                <d />\n" ++
        "            </b>\n" ++
        "        )}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa &&\n" ++
        "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb && (\n" ++
        "                <b>\n" ++
        "                    <c />\n" ++
        "                    <d />\n" ++
        "                </b>\n" ++
        "            )}\n" ++
        "    </a>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_q, .wanted = wanted_q });
}

test "a call chain in front of an arrow with a JSX element breaks when the element breaks" {
    const source_a = "x = items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "x = items.filter(a).map((d) => <b><c>{d}</c><c>{e}</c></b>);\n" ++
        "return_(items.filter((a) => a.b).map((d) => (<b><c>{d}</c><c>{e}</c></b>)));\n" ++
        "x = <a>{items.filter((a) => a.b).map((d) => (<b><c>{d}</c><c>{e}</c></b>))}</a>;\n" ++
        "function f() { return items.filter((a) => a.b).map((d) => " ++
        "(<b><c>{d}</c><c>{e}</c></b>)); }\n" ++
        "x = items.filter((a) => a.b).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "x = Object.keys(items).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "x = this.items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "x = a.items.filter(a).map((d) => (<b><c>{d}</c><c>{e}</c></b>));\n" ++
        "x = itemsss.filter(a).map((d) => { return <b><c>{d}</c><c>{e}</c></b>; });\n" ++
        "x = itemsss.filter(a).map((d) => { return 1; });\n" ++
        "x = items.filter(a).map((d) => { return 1; });\n" ++
        "x = items.filter(a).map((d) => (\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddddddddddddddddddddddd</c><c>dddddd" ++
        "dddddddddddddddddddddddd</c>\n" ++
        "</b>));\n" ++
        "x = items.filter(a).map((d) => (\n" ++
        "<b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddd</c>\n" ++
        "</b>));\n" ++
        "x = <b>\n" ++
        "<c>dddddddddddddddddddddddddddddd</c><c>dddddddddd</c>\n" ++
        "</b>;\n";

    const wanted_a = "x = items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "return_(\n" ++
        "    items\n" ++
        "        .filter((a) => a.b)\n" ++
        "        .map((d) => (\n" ++
        "            <b>\n" ++
        "                <c>{d}</c>\n" ++
        "                <c>{e}</c>\n" ++
        "            </b>\n" ++
        "        )),\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {items\n" ++
        "            .filter((a) => a.b)\n" ++
        "            .map((d) => (\n" ++
        "                <b>\n" ++
        "                    <c>{d}</c>\n" ++
        "                    <c>{e}</c>\n" ++
        "                </b>\n" ++
        "            ))}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "function f() {\n" ++
        "    return items\n" ++
        "        .filter((a) => a.b)\n" ++
        "        .map((d) => (\n" ++
        "            <b>\n" ++
        "                <c>{d}</c>\n" ++
        "                <c>{e}</c>\n" ++
        "            </b>\n" ++
        "        ));\n" ++
        "}\n" ++
        "x = items\n" ++
        "    .filter((a) => a.b)\n" ++
        "    .map((d) => (\n" ++
        "        <b>\n" ++
        "            <c>{d}</c>\n" ++
        "            <c>{e}</c>\n" ++
        "        </b>\n" ++
        "    ));\n" ++
        "x = Object.keys(items).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = this.items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = a.items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>{d}</c>\n" ++
        "        <c>{e}</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = itemsss.filter(a).map((d) => {\n" ++
        "    return (\n" ++
        "        <b>\n" ++
        "            <c>{d}</c>\n" ++
        "            <c>{e}</c>\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "});\n" ++
        "x = itemsss.filter(a).map((d) => {\n" ++
        "    return 1;\n" ++
        "});\n" ++
        "x = items.filter(a).map((d) => {\n" ++
        "    return 1;\n" ++
        "});\n" ++
        "x = items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = items.filter(a).map((d) => (\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddd</c>\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = (\n" ++
        "    <b>\n" ++
        "        <c>dddddddddddddddddddddddddddddd</c>\n" ++
        "        <c>dddddddddd</c>\n" ++
        "    </b>\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "x = " ++
        "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        ").map((d) => (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "x = " ++
        "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) " ++
        "=> (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "f(items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa).map((d) " ++
        "=> (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        ")));\n";

    const wanted_b = "x = " ++
        "items.filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        ").map((d) => (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        "));\n" ++
        "x = items\n" ++
        "    .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n" ++
        "    .map((d) => (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    ));\n" ++
        "f(\n" ++
        "    items\n" ++
        "        .filter(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa)\n" ++
        "        .map((d) => (\n" ++
        "            <b>\n" ++
        "                <c />\n" ++
        "                <d />\n" ++
        "            </b>\n" ++
        "        )),\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa, (d) => (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
        "(d) => (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "const x = " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map((d) => (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n";

    const wanted_c = "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
        "aaaaaaaa, (d) => (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        "));\n" ++
        "f(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    (d) => (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        ");\n" ++
        "const x = " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map((d) => (\n" ++
        "    <b>\n" ++
        "        <c />\n" ++
        "        <d />\n" ++
        "    </b>\n" ++
        "));\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "const x = " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map" ++
        "((d) => (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "));\n" ++
        "x = " ++
        "<a>{aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map((d) => " ++
        "(\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "))}</a>;\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, function () { " ++
        "return (\n" ++
        "<b>\n" ++
        "<c />\n" ++
        "<d />\n" ++
        "</b>\n" ++
        "); });\n";

    const wanted_d = "const x = " ++
        "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map" ++
        "(\n" ++
        "    (d) => (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    ),\n" ++
        ");\n" ++
        "x = (\n" ++
        "    <a>\n" ++
        "        {aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa.map(\n" ++
        "            (d) => (\n" ++
        "                <b>\n" ++
        "                    <c />\n" ++
        "                    <d />\n" ++
        "                </b>\n" ++
        "            ),\n" ++
        "        )}\n" ++
        "    </a>\n" ++
        ");\n" ++
        "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, function () {\n" ++
        "    return (\n" ++
        "        <b>\n" ++
        "            <c />\n" ++
        "            <d />\n" ++
        "        </b>\n" ++
        "    );\n" ++
        "});\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });
}

test "the members of an object in a JSX attribute keep their level behind a comment" {
    const source_a = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: 'absolute',\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n" ++
        "const ContextMenu = () => {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: 'absolute',\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "};\n";

    const wanted_a = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: \"absolute\",\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n" ++
        "const ContextMenu = () => {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: \"absolute\",\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "};\n";

    try expect_tsx(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const ContextMenu = () => {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            className={styles.container}\n" ++
        "            style={{\n" ++
        "                position: 'absolute',\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        >\n" ++
        "            <MenuList />\n" ++
        "        </div>\n" ++
        "    );\n" ++
        "};\n" ++
        "const x = {\n" ++
        "    position: 'absolute',\n" ++
        "    top: a.b,\n" ++
        "    left: a.c,\n" ++
        "    // border: '1px solid gray',\n" ++
        "    zIndex: 1000,\n" ++
        "};\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: absolute,\n" ++
        "                top: menuPosition,\n" ++
        "                left: menuPosition,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    const wanted_b = "const ContextMenu = () => {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            className={styles.container}\n" ++
        "            style={{\n" ++
        "                position: \"absolute\",\n" ++
        "                top: menuPosition.y,\n" ++
        "                left: menuPosition.x,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        >\n" ++
        "            <MenuList />\n" ++
        "        </div>\n" ++
        "    );\n" ++
        "};\n" ++
        "const x = {\n" ++
        "    position: \"absolute\",\n" ++
        "    top: a.b,\n" ++
        "    left: a.c,\n" ++
        "    // border: '1px solid gray',\n" ++
        "    zIndex: 1000,\n" ++
        "};\n" ++
        "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: absolute,\n" ++
        "                top: menuPosition,\n" ++
        "                left: menuPosition,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    try expect_tsx(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: 'absolute',\n" ++
        "                top: menuPosition,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    const wanted_c = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: \"absolute\",\n" ++
        "                top: menuPosition,\n" ++
        "                // border: '1px solid gray',\n" ++
        "                zIndex: 1000,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    try expect_tsx(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: a,\n" ++
        "                top: b,\n" ++
        "                left: c,\n" ++
        "                // d\n" ++
        "                zIndex: 1,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    try expect_tsx(&.{ .source = source_d, .wanted = source_d });

    const source_e = "function f() {\n" ++
        "    return (\n" ++
        "        <div\n" ++
        "            style={{\n" ++
        "                position: a,\n" ++
        "                top: b,\n" ++
        "                // d\n" ++
        "                zIndex: 1,\n" ++
        "            }}\n" ++
        "        />\n" ++
        "    );\n" ++
        "}\n";

    try expect_tsx(&.{ .source = source_e, .wanted = source_e });
}

test "the parentheses of an assignment keep no line break of the source" {
    const source_a = "x = y + (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "if ((\n" ++
        "  a = b\n" ++
        ")) c;\n" ++
        "while ((\n" ++
        "  m = re.exec(s)\n" ++
        ")) c;\n" ++
        "while ((\n" ++
        "  m = re.exec(s)\n" ++
        ") !== null) c;\n" ++
        "foo((\n" ++
        "  a = b\n" ++
        "));\n" ++
        "foo((\n" ++
        "  a = b\n" ++
        "), c);\n" ++
        "x = (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "const x = (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "return_ && (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "c ? (\n" ++
        "  a = b\n" ++
        ") : (\n" ++
        "  d = e\n" ++
        ");\n" ++
        "function f() { return (\n" ++
        "  a = b\n" ++
        "); }\n" ++
        "x = [(\n" ++
        "  a = b\n" ++
        ")];\n" ++
        "x = { c: (\n" ++
        "  a = b\n" ++
        ") };\n" ++
        "(\n" ++
        "  a = b\n" ++
        ");\n" ++
        "(\n" ++
        "  a = b\n" ++
        ").c;\n" ++
        "(\n" ++
        "  { a } = b\n" ++
        ");\n" ++
        "!(\n" ++
        "  a = b\n" ++
        ");\n" ++
        "throw (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "for (;(\n" ++
        "  a = b\n" ++
        ");) c;\n" ++
        "`${(\n" ++
        "  a = b\n" ++
        ")}`;\n" ++
        "<a b={(\n" ++
        "  a = b\n" ++
        ")} />;\n" ++
        "export default (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "async () => { await (\n" ++
        "  a = b\n" ++
        "); }\n" ++
        "foo(() => (\n" ++
        "  a = b\n" ++
        "));\n" ++
        "foo(() => (\n" ++
        "  this.a = b\n" ++
        "));\n";

    const wanted_a = "x = y + (a = b);\n" ++
        "if ((a = b)) c;\n" ++
        "while ((m = re.exec(s))) c;\n" ++
        "while ((m = re.exec(s)) !== null) c;\n" ++
        "foo((a = b));\n" ++
        "foo((a = b), c);\n" ++
        "x = a = b;\n" ++
        "const x = (a = b);\n" ++
        "return_ && (a = b);\n" ++
        "c ? (a = b) : (d = e);\n" ++
        "function f() {\n" ++
        "    return (a = b);\n" ++
        "}\n" ++
        "x = [(a = b)];\n" ++
        "x = { c: (a = b) };\n" ++
        "a = b;\n" ++
        "(a = b).c;\n" ++
        "({ a } = b);\n" ++
        "!(a = b);\n" ++
        "throw (a = b);\n" ++
        "for (; (a = b); ) c;\n" ++
        "`${(a = b)}`;\n" ++
        "<a b={(a = b)} />;\n" ++
        "export default (a = b);\n" ++
        "async () => {\n" ++
        "    await (a = b);\n" ++
        "};\n" ++
        "foo(() => (a = b));\n" ++
        "foo(() => (this.a = b));\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "const f = async (a) => (\n" ++
        "  a = b\n" ++
        ");\n";

    const wanted_b = "const f = async (a) => (a = b);\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "const f = (a) => (b) => (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "class A { b = (c) => (\n" ++
        "  this.c = c\n" ++
        ") }\n" ++
        "x = { b: (c) => (\n" ++
        "  this.c = c\n" ++
        ") }\n" ++
        "foo(() => (\n" ++
        "  this.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "));\n" ++
        "foo(() => (\n" ++
        "  this.a = { b: c, d }\n" ++
        "));\n" ++
        "foo(() => (\n" ++
        "  this.a = {\n" ++
        "    b: c, d }\n" ++
        "));\n" ++
        "foo(() => (\n" ++
        "  this.a = () => { b }\n" ++
        "));\n";

    const wanted_c = "const f = (a) => (b) => (a = b);\n" ++
        "class A {\n" ++
        "    b = (c) => (this.c = c);\n" ++
        "}\n" ++
        "x = { b: (c) => (this.c = c) };\n" ++
        "foo(\n" ++
        "    () =>\n" ++
        "        (this.aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =\n" ++
        "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb),\n" ++
        ");\n" ++
        "foo(() => (this.a = { b: c, d }));\n" ++
        "foo(\n" ++
        "    () =>\n" ++
        "        (this.a = {\n" ++
        "            b: c,\n" ++
        "            d,\n" ++
        "        }),\n" ++
        ");\n" ++
        "foo(\n" ++
        "    () =>\n" ++
        "        (this.a = () => {\n" ++
        "            b;\n" ++
        "        }),\n" ++
        ");\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "f = (x) => (\n" ++
        "  a = b\n" ++
        ");\n" ++
        "f = (x) => (\n" ++
        "  a = b);\n" ++
        "f = (x) => (a = b\n" ++
        ");\n" ++
        "f = (x) => (\n" ++
        "  a = b\n" ++
        ") /* c */;\n" ++
        "f = (x) => (\n" ++
        "  aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
        "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        ");\n" ++
        "f = (x) => (\n" ++
        "  a = b\n" ++
        ") // c\n" ++
        ";\n" ++
        "f((x) => (\n" ++
        "  a = b\n" ++
        "), c);\n" ++
        "f((x) => (\n" ++
        "  a = b /* d */\n" ++
        "), c);\n" ++
        "<a ref={(x) => (\n" ++
        "  a = b\n" ++
        ")} />;\n" ++
        "f = (x) => (\n" ++
        "  a += b\n" ++
        ");\n";

    const wanted_d = "f = (x) => (a = b);\n" ++
        "f = (x) => (a = b);\n" ++
        "f = (x) => (a = b);\n" ++
        "f = (x) => (a = b) /* c */;\n" ++
        "f = (x) =>\n" ++
        "    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n" ++
        "f = (x) => (a = b); // c\n" ++
        "f((x) => (a = b), c);\n" ++
        "f((x) => (a = b) /* d */, c);\n" ++
        "<a ref={(x) => (a = b)} />;\n" ++
        "f = (x) => (a += b);\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });
}

test "the parentheses around a whole expression statement are dropped" {
    const source_a = "(foo());\n" ++
        "(foo);\n" ++
        "(a.b);\n" ++
        "(a + b);\n" ++
        "(a && b());\n" ++
        "(a || b);\n" ++
        "(a ?? b);\n" ++
        "(await_ (x()));\n" ++
        "(new Foo());\n" ++
        "(new Foo);\n" ++
        "(!a);\n" ++
        "(a ? b : c);\n" ++
        "(`t`);\n" ++
        "([a] = b);\n" ++
        "([a]);\n" ++
        "([a].map(b));\n" ++
        "(/re/);\n" ++
        "(1);\n" ++
        "(\"use strict\");\n" ++
        "('a');\n" ++
        "(function () {});\n" ++
        "(function () {}());\n" ++
        "(function () {}.call(this));\n" ++
        "(function* () {});\n" ++
        "(class {});\n" ++
        "(class {}.a);\n" ++
        "(() => {});\n" ++
        "(async () => {});\n" ++
        "(async () => { await a });\n" ++
        "((() => {})());\n";

    const wanted_a = "foo();\n" ++
        "foo;\n" ++
        "a.b;\n" ++
        "a + b;\n" ++
        "a && b();\n" ++
        "a || b;\n" ++
        "a ?? b;\n" ++
        "await_(x());\n" ++
        "new Foo();\n" ++
        "new Foo();\n" ++
        "!a;\n" ++
        "a ? b : c;\n" ++
        "`t`;\n" ++
        "[a] = b;\n" ++
        "[a];\n" ++
        "[a].map(b);\n" ++
        "/re/;\n" ++
        "1;\n" ++
        "(\"use strict\");\n" ++
        "(\"a\");\n" ++
        "(function () {});\n" ++
        "(function () {})();\n" ++
        "(function () {}).call(this);\n" ++
        "(function* () {});\n" ++
        "(class {});\n" ++
        "(class {}).a;\n" ++
        "() => {};\n" ++
        "async () => {};\n" ++
        "async () => {\n" ++
        "    await a;\n" ++
        "};\n" ++
        "(() => {})();\n";

    try expect_javascript(&.{ .source = source_a, .wanted = wanted_a });

    const source_b = "({});\n" ++
        "({}.a);\n" ++
        "({ a } = x);\n" ++
        "({ a: 1 }.b());\n" ++
        "(a++);\n" ++
        "(++a);\n" ++
        "(-a);\n" ++
        "(typeof a);\n" ++
        "(void 0);\n" ++
        "(delete a.b);\n" ++
        "(import(\"x\"));\n" ++
        "(this);\n" ++
        "(this.a());\n" ++
        "(a``);\n" ++
        "(a?.b);\n" ++
        "(a?.b());\n" ++
        "((a));\n" ++
        "((a, b));\n" ++
        "(a, b);\n" ++
        "(a, b());\n" ++
        "(a = b);\n" ++
        "(a += b);\n" ++
        "(a in b);\n" ++
        "(a instanceof b);\n" ++
        "(a == b);\n" ++
        "(a.b.c.d());\n" ++
        "(a[0]);\n" ++
        "(a()());\n" ++
        "(a.b(function () {}));\n" ++
        "(foo(() => { a }));\n" ++
        "(null);\n" ++
        "(true);\n" ++
        "(undefined);\n" ++
        "(a());\n" ++
        "(of);\n";

    const wanted_b = "({});\n" ++
        "({}).a;\n" ++
        "({ a } = x);\n" ++
        "({ a: 1 }).b();\n" ++
        "a++;\n" ++
        "++a;\n" ++
        "-a;\n" ++
        "typeof a;\n" ++
        "void 0;\n" ++
        "delete a.b;\n" ++
        "import(\"x\");\n" ++
        "this;\n" ++
        "this.a();\n" ++
        "a``;\n" ++
        "a?.b;\n" ++
        "a?.b();\n" ++
        "a;\n" ++
        "a, b;\n" ++
        "a, b;\n" ++
        "a, b();\n" ++
        "a = b;\n" ++
        "a += b;\n" ++
        "a in b;\n" ++
        "a instanceof b;\n" ++
        "a == b;\n" ++
        "a.b.c.d();\n" ++
        "a[0];\n" ++
        "a()();\n" ++
        "a.b(function () {});\n" ++
        "foo(() => {\n" ++
        "    a;\n" ++
        "});\n" ++
        "null;\n" ++
        "true;\n" ++
        "undefined;\n" ++
        "a();\n" ++
        "of;\n";

    try expect_javascript(&.{ .source = source_b, .wanted = wanted_b });

    const source_c = "if (z) (foo());\n" ++
        "else (foo());\n" ++
        "if (z) (foo);\n" ++
        "else (foo);\n" ++
        "if (z) (a.b);\n" ++
        "else (a.b);\n" ++
        "if (z) (a + b);\n" ++
        "else (a + b);\n" ++
        "if (z) (a && b());\n" ++
        "else (a && b());\n" ++
        "if (z) (a || b);\n" ++
        "else (a || b);\n" ++
        "if (z) (a ?? b);\n" ++
        "else (a ?? b);\n" ++
        "if (z) (await_ (x()));\n" ++
        "else (await_ (x()));\n" ++
        "if (z) (new Foo());\n" ++
        "else (new Foo());\n" ++
        "if (z) (new Foo);\n" ++
        "else (new Foo);\n" ++
        "x()\n" ++
        ";(foo())\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(foo)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a.b)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a + b)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a && b())\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a || b)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a ?? b)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(await_ (x()))\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(new Foo())\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(new Foo)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(!a)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(a ? b : c)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(`t`)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";([a] = b)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";([a])\n" ++
        "y()\n" ++
        "x()\n" ++
        ";([a].map(b))\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(/re/)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(1)\n" ++
        "y()\n" ++
        "x()\n" ++
        ";(\"use strict\")\n" ++
        "y()\n" ++
        "x()\n" ++
        ";('a')\n" ++
        "y()\n";

    const wanted_c = "if (z) foo();\n" ++
        "else foo();\n" ++
        "if (z) foo;\n" ++
        "else foo;\n" ++
        "if (z) a.b;\n" ++
        "else a.b;\n" ++
        "if (z) a + b;\n" ++
        "else a + b;\n" ++
        "if (z) a && b();\n" ++
        "else a && b();\n" ++
        "if (z) a || b;\n" ++
        "else a || b;\n" ++
        "if (z) a ?? b;\n" ++
        "else a ?? b;\n" ++
        "if (z) await_(x());\n" ++
        "else await_(x());\n" ++
        "if (z) new Foo();\n" ++
        "else new Foo();\n" ++
        "if (z) new Foo();\n" ++
        "else new Foo();\n" ++
        "x();\n" ++
        "foo();\n" ++
        "y();\n" ++
        "x();\n" ++
        "foo;\n" ++
        "y();\n" ++
        "x();\n" ++
        "a.b;\n" ++
        "y();\n" ++
        "x();\n" ++
        "a + b;\n" ++
        "y();\n" ++
        "x();\n" ++
        "a && b();\n" ++
        "y();\n" ++
        "x();\n" ++
        "a || b;\n" ++
        "y();\n" ++
        "x();\n" ++
        "a ?? b;\n" ++
        "y();\n" ++
        "x();\n" ++
        "await_(x());\n" ++
        "y();\n" ++
        "x();\n" ++
        "new Foo();\n" ++
        "y();\n" ++
        "x();\n" ++
        "new Foo();\n" ++
        "y();\n" ++
        "x();\n" ++
        "!a;\n" ++
        "y();\n" ++
        "x();\n" ++
        "a ? b : c;\n" ++
        "y();\n" ++
        "x();\n" ++
        "`t`;\n" ++
        "y();\n" ++
        "x();\n" ++
        "[a] = b;\n" ++
        "y();\n" ++
        "x();\n" ++
        "[a];\n" ++
        "y();\n" ++
        "x();\n" ++
        "[a].map(b);\n" ++
        "y();\n" ++
        "x();\n" ++
        "/re/;\n" ++
        "y();\n" ++
        "x();\n" ++
        "1;\n" ++
        "y();\n" ++
        "x();\n" ++
        "(\"use strict\");\n" ++
        "y();\n" ++
        "x();\n" ++
        "(\"a\");\n" ++
        "y();\n";

    try expect_javascript(&.{ .source = source_c, .wanted = wanted_c });

    const source_d = "function f() {\n" ++
        "    (foo())\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (foo)\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (a.b)\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (a + b)\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (a && b())\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (a || b)\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (a ?? b)\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (await_ (x()))\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (new Foo())\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    (new Foo)\n" ++
        "}\n" ++
        "async function f() { (await x()); }\n" ++
        "function* f() { (yield a); }\n" ++
        "function* f() { (yield); }\n" ++
        "class A extends B { constructor() { (super.a()); }}\n" ++
        "async function f() { (await x); }\n" ++
        "function f() { (new.target); }\n";

    const wanted_d = "function f() {\n" ++
        "    foo();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    foo;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a.b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a + b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a && b();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a || b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    a ?? b;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    await_(x());\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    new Foo();\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    new Foo();\n" ++
        "}\n" ++
        "async function f() {\n" ++
        "    await x();\n" ++
        "}\n" ++
        "function* f() {\n" ++
        "    yield a;\n" ++
        "}\n" ++
        "function* f() {\n" ++
        "    yield;\n" ++
        "}\n" ++
        "class A extends B {\n" ++
        "    constructor() {\n" ++
        "        super.a();\n" ++
        "    }\n" ++
        "}\n" ++
        "async function f() {\n" ++
        "    await x;\n" ++
        "}\n" ++
        "function f() {\n" ++
        "    new.target;\n" ++
        "}\n";

    try expect_javascript(&.{ .source = source_d, .wanted = wanted_d });

    const source_e = "class A extends B { constructor() { (super(a)); }}\n" ++
        "(\n" ++
        "    foo()\n" ++
        ");\n" ++
        "(\n" ++
        "    foo\n" ++
        ");\n" ++
        "(\n" ++
        "    a.b\n" ++
        ");\n" ++
        "(\n" ++
        "    a + b\n" ++
        ");\n" ++
        "(\n" ++
        "    a && b()\n" ++
        ");\n" ++
        "(\n" ++
        "    a || b\n" ++
        ");\n" ++
        "(\n" ++
        "    a ?? b\n" ++
        ");\n" ++
        "(\n" ++
        "    await_ (x())\n" ++
        ");\n" ++
        "(\n" ++
        "    new Foo()\n" ++
        ");\n" ++
        "(\n" ++
        "    new Foo\n" ++
        ");\n" ++
        "(foo()) // c\n" ++
        "foo();\n" ++
        "(foo) // c\n" ++
        "foo();\n" ++
        "(a.b) // c\n" ++
        "foo();\n" ++
        "(a + b) // c\n" ++
        "foo();\n" ++
        "(a && b()) // c\n" ++
        "foo();\n" ++
        "(a || b) // c\n" ++
        "foo();\n" ++
        "(a ?? b) // c\n" ++
        "foo();\n" ++
        "(await_ (x())) // c\n" ++
        "foo();\n" ++
        "(new Foo()) // c\n" ++
        "foo();\n" ++
        "(new Foo) // c\n" ++
        "foo();\n" ++
        "(!a) // c\n" ++
        "foo();\n" ++
        "(a ? b : c) // c\n" ++
        "foo();\n" ++
        "(`t`) // c\n" ++
        "foo();\n" ++
        "([a] = b) // c\n" ++
        "foo();\n" ++
        "([a]) // c\n" ++
        "foo();\n" ++
        "([a].map(b)) // c\n" ++
        "foo();\n" ++
        "(/re/) // c\n" ++
        "foo();\n" ++
        "(1) // c\n" ++
        "foo();\n" ++
        "(\"use strict\") // c\n" ++
        "foo();\n" ++
        "('a') // c\n" ++
        "foo();\n";

    const wanted_e = "class A extends B {\n" ++
        "    constructor() {\n" ++
        "        super(a);\n" ++
        "    }\n" ++
        "}\n" ++
        "foo();\n" ++
        "foo;\n" ++
        "a.b;\n" ++
        "a + b;\n" ++
        "a && b();\n" ++
        "a || b;\n" ++
        "a ?? b;\n" ++
        "await_(x());\n" ++
        "new Foo();\n" ++
        "new Foo();\n" ++
        "foo(); // c\n" ++
        "foo();\n" ++
        "foo; // c\n" ++
        "foo();\n" ++
        "a.b; // c\n" ++
        "foo();\n" ++
        "a + b; // c\n" ++
        "foo();\n" ++
        "a && b(); // c\n" ++
        "foo();\n" ++
        "a || b; // c\n" ++
        "foo();\n" ++
        "a ?? b; // c\n" ++
        "foo();\n" ++
        "await_(x()); // c\n" ++
        "foo();\n" ++
        "new Foo(); // c\n" ++
        "foo();\n" ++
        "new Foo(); // c\n" ++
        "foo();\n" ++
        "!a; // c\n" ++
        "foo();\n" ++
        "a ? b : c; // c\n" ++
        "foo();\n" ++
        "`t`; // c\n" ++
        "foo();\n" ++
        "[a] = b; // c\n" ++
        "foo();\n" ++
        "[a]; // c\n" ++
        "foo();\n" ++
        "[a].map(b); // c\n" ++
        "foo();\n" ++
        "/re/; // c\n" ++
        "foo();\n" ++
        "1; // c\n" ++
        "foo();\n" ++
        "(\"use strict\"); // c\n" ++
        "foo();\n" ++
        "(\"a\"); // c\n" ++
        "foo();\n";

    try expect_javascript(&.{ .source = source_e, .wanted = wanted_e });

    const source_f = "(a as b);\n" ++
        "(a!);\n" ++
        "(a satisfies b);\n" ++
        "(a.b!);\n" ++
        "(<T>a);\n" ++
        "(a as any as b);\n" ++
        "((a as b).c);\n" ++
        "((a as b)());\n" ++
        "(a<b>());\n" ++
        "((a as any).b = c);\n" ++
        "(foo());\n" ++
        "(foo);\n" ++
        "(a.b);\n" ++
        "(a + b);\n" ++
        "(a && b());\n" ++
        "(a || b);\n" ++
        "(a ?? b);\n" ++
        "(await_ (x()));\n" ++
        "(new Foo());\n" ++
        "(new Foo);\n" ++
        "(!a);\n" ++
        "(a ? b : c);\n" ++
        "(`t`);\n" ++
        "([a] = b);\n" ++
        "([a]);\n" ++
        "([a].map(b));\n" ++
        "(/re/);\n" ++
        "(1);\n" ++
        "(\"use strict\");\n" ++
        "('a');\n" ++
        "(function () {});\n" ++
        "(function () {}());\n" ++
        "(function () {}.call(this));\n" ++
        "(function* () {});\n" ++
        "(class {});\n" ++
        "(class {}.a);\n" ++
        "(() => {});\n" ++
        "(async () => {});\n" ++
        "(async () => { await a });\n" ++
        "((() => {})());\n" ++
        "({});\n" ++
        "({}.a);\n" ++
        "({ a } = x);\n" ++
        "({ a: 1 }.b());\n" ++
        "(a++);\n" ++
        "(++a);\n" ++
        "(-a);\n" ++
        "(typeof a);\n" ++
        "(void 0);\n" ++
        "(delete a.b);\n" ++
        "(import(\"x\"));\n" ++
        "(this);\n" ++
        "(this.a());\n" ++
        "(a``);\n" ++
        "(a?.b);\n" ++
        "(a?.b());\n" ++
        "((a));\n" ++
        "((a, b));\n" ++
        "(a, b);\n" ++
        "(a, b());\n" ++
        "(a = b);\n" ++
        "(a += b);\n" ++
        "(a in b);\n" ++
        "(a instanceof b);\n" ++
        "(a == b);\n" ++
        "(a.b.c.d());\n" ++
        "(a[0]);\n" ++
        "(a()());\n" ++
        "(a.b(function () {}));\n" ++
        "(foo(() => { a }));\n" ++
        "(null);\n" ++
        "(true);\n" ++
        "(undefined);\n" ++
        "(a());\n" ++
        "(of);\n";

    const wanted_f = "a as b;\n" ++
        "a!;\n" ++
        "a satisfies b;\n" ++
        "a.b!;\n" ++
        "<T>a;\n" ++
        "a as any as b;\n" ++
        "(a as b).c;\n" ++
        "(a as b)();\n" ++
        "a<b>();\n" ++
        "(a as any).b = c;\n" ++
        "foo();\n" ++
        "foo;\n" ++
        "a.b;\n" ++
        "a + b;\n" ++
        "a && b();\n" ++
        "a || b;\n" ++
        "a ?? b;\n" ++
        "await_(x());\n" ++
        "new Foo();\n" ++
        "new Foo();\n" ++
        "!a;\n" ++
        "a ? b : c;\n" ++
        "`t`;\n" ++
        "[a] = b;\n" ++
        "[a];\n" ++
        "[a].map(b);\n" ++
        "/re/;\n" ++
        "1;\n" ++
        "(\"use strict\");\n" ++
        "(\"a\");\n" ++
        "(function () {});\n" ++
        "(function () {})();\n" ++
        "(function () {}).call(this);\n" ++
        "(function* () {});\n" ++
        "(class {});\n" ++
        "(class {}).a;\n" ++
        "() => {};\n" ++
        "async () => {};\n" ++
        "async () => {\n" ++
        "    await a;\n" ++
        "};\n" ++
        "(() => {})();\n" ++
        "({});\n" ++
        "({}).a;\n" ++
        "({ a } = x);\n" ++
        "({ a: 1 }).b();\n" ++
        "a++;\n" ++
        "++a;\n" ++
        "-a;\n" ++
        "typeof a;\n" ++
        "void 0;\n" ++
        "delete a.b;\n" ++
        "import(\"x\");\n" ++
        "this;\n" ++
        "this.a();\n" ++
        "a``;\n" ++
        "a?.b;\n" ++
        "a?.b();\n" ++
        "a;\n" ++
        "a, b;\n" ++
        "a, b;\n" ++
        "a, b();\n" ++
        "a = b;\n" ++
        "a += b;\n" ++
        "a in b;\n" ++
        "a instanceof b;\n" ++
        "a == b;\n" ++
        "a.b.c.d();\n" ++
        "a[0];\n" ++
        "a()();\n" ++
        "a.b(function () {});\n" ++
        "foo(() => {\n" ++
        "    a;\n" ++
        "});\n" ++
        "null;\n" ++
        "true;\n" ++
        "undefined;\n" ++
        "a();\n" ++
        "of;\n";

    try expect_typescript(&.{ .source = source_f, .wanted = wanted_f });

    const source_g = "(<div />);\n" ++
        "(<a>b</a>);\n" ++
        "(<></>);\n";

    const wanted_g = "<div />;\n" ++
        "<a>b</a>;\n" ++
        "<></>;\n";

    try expect_javascript(&.{ .source = source_g, .wanted = wanted_g });
}

test "an optional chain has no space behind its mark" {
    const source = "call?. (a);\n" ++
        "call?.\n" ++
        "(a);\n" ++
        "a?. b;\n" ++
        "a?. [b];\n" ++
        "a?.\n" ++
        "[b];\n" ++
        "a?.\n" ++
        "b;\n" ++
        "a\n" ++
        "?. b;\n" ++
        "a ?. (b);\n" ++
        "a ? .5 : .6;\n" ++
        "a?. b?. (c)?. [d];\n" ++
        "a?. /* c */ b;\n" ++
        "call?./* 210 */();\n" ++
        "call?./* 210 */(a);\n" ++
        "call /* 210 */ ?.();\n" ++
        "call?.\n" ++
        "/* 210 */\n" ++
        "();\n" ++
        "call?.// 210\n" ++
        "();\n" ++
        "a?./* 210 */[b];\n" ++
        "a?./* 210 */b;\n" ++
        "a.b?./* 210 */(c).d;\n";

    const wanted = "call?.(a);\n" ++
        "call?.(a);\n" ++
        "a?.b;\n" ++
        "a?.[b];\n" ++
        "a?.[b];\n" ++
        "a?.b;\n" ++
        "a?.b;\n" ++
        "a?.(b);\n" ++
        "a ? 0.5 : 0.6;\n" ++
        "a?.b?.(c)?.[d];\n" ++
        "a?./* c */ b;\n" ++
        "call?.(/* 210 */);\n" ++
        "call?.(/* 210 */ a);\n" ++
        "call?.(/* 210 */);\n" ++
        "call?.(/* 210 */);\n" ++
        "call?.(\n" ++
        "    // 210\n" ++
        ");\n" ++
        "a?.[/* 210 */ b];\n" ++
        "a?./* 210 */ b;\n" ++
        "a.b?.(/* 210 */ c).d;\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a template that is a statement keeps the space in front of it" {
    const source = "if (z) `t`;\n" ++
        "if (z) { a } else `t`;\n" ++
        "while (z) `t`;\n" ++
        "if (a) (`t`);\n" ++
        "for (;;) `t`;\n" ++
        "f(a)`t`;\n" ++
        "f(a) `t`;\n" ++
        "(a) `t`;\n" ++
        "if (z) [a] = b;\n" ++
        "if (z) (a)(b);\n" ++
        "if (z) /re/.test(a);\n" ++
        "if (z) -a;\n" ++
        "if (z) ({}).a;\n";

    const wanted = "if (z) `t`;\n" ++
        "if (z) {\n" ++
        "    a;\n" ++
        "} else `t`;\n" ++
        "while (z) `t`;\n" ++
        "if (a) `t`;\n" ++
        "for (;;) `t`;\n" ++
        "f(a)`t`;\n" ++
        "f(a)`t`;\n" ++
        "a`t`;\n" ++
        "if (z) [a] = b;\n" ++
        "if (z) a(b);\n" ++
        "if (z) /re/.test(a);\n" ++
        "if (z) -a;\n" ++
        "if (z) ({}).a;\n";

    try expect_javascript(&.{ .source = source, .wanted = wanted });
}

test "a member chain of hundreds of calls breaks before every call" {
    const gpa = std.testing.allocator;

    for ([_]u32{ 200, 256, 257, 300, 1000 }) |count| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        var wanted: std.ArrayList(u8) = .empty;
        defer wanted.deinit(gpa);

        try source.appendSlice(gpa, "x = a");
        try wanted.appendSlice(gpa, "x = a");

        for (0..count) |_| {
            try source.appendSlice(gpa, ".b()");
            try wanted.appendSlice(gpa, "\n    .b()");
        }

        try source.appendSlice(gpa, ";\n");
        try wanted.appendSlice(gpa, ";\n");
        try expect_javascript(&.{ .source = source.items, .wanted = wanted.items });
    }
}

test "every one of hundreds of nested constructor calls gets its parentheses" {
    const gpa = std.testing.allocator;

    for ([_]u32{ 127, 128, 200, 255, 256, 257 }) |count| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        var wanted: std.ArrayList(u8) = .empty;
        defer wanted.deinit(gpa);

        try source.appendSlice(gpa, "x =");
        try wanted.appendSlice(gpa, "x =\n    ");

        for (0..count) |_| {
            try source.appendSlice(gpa, " new");
            try wanted.appendSlice(gpa, "new ");
        }

        try source.appendSlice(gpa, " a;\n");
        try wanted.append(gpa, 'a');
        for (0..count) |_| try wanted.appendSlice(gpa, "()");
        try wanted.appendSlice(gpa, ";\n");
        try expect_javascript(&.{ .source = source.items, .wanted = wanted.items });
    }
}

test "an element with thousands of children keeps one child on each line" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    var wanted: std.ArrayList(u8) = .empty;
    defer wanted.deinit(gpa);

    try source.appendSlice(gpa, "<a>");
    try wanted.appendSlice(gpa, "<a>\n");

    for (0..5000) |_| {
        try source.appendSlice(gpa, "<b />");
        try wanted.appendSlice(gpa, "    <b />\n");
    }

    try source.appendSlice(gpa, "</a>;\n");
    try wanted.appendSlice(gpa, "</a>;\n");
    try expect_javascript(&.{ .source = source.items, .wanted = wanted.items });
}

test "a superclass keeps the parentheses its second type arguments need" {
    const source = "class A extends (B<C>)<D> {}\n" ++
        "class E extends (F<G>) {}\n" ++
        "class H extends (I) {}\n";

    const wanted = "class A extends (B<C>)<D> {}\n" ++
        "class E extends F<G> {}\n" ++
        "class H extends I {}\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a signature without a return type keeps its rest parameter last" {
    const source = "interface A {\n" ++
        "  b(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]);\n" ++
        "  <T>(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]);\n" ++
        "  new (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]);\n" ++
        "}\n" ++
        "declare class C {\n" ++
        "  constructor(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]);\n" ++
        "}\n" ++
        "declare function d(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb);\n";

    const wanted = "interface A {\n" ++
        "    b(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "        ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]\n" ++
        "    );\n" ++
        "    <T>(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "        ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]\n" ++
        "    );\n" ++
        "    new (\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "        ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]\n" ++
        "    );\n" ++
        "}\n" ++
        "declare class C {\n" ++
        "    constructor(\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa: T,\n" ++
        "        ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: T[]\n" ++
        "    );\n" ++
        "}\n" ++
        "declare function d(\n" ++
        "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a signature without a return type parts destructured names by commas" {
    const source = "interface A {\n" ++
        "  b({ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb }: T, c: U);\n" ++
        "}\n" ++
        "declare function d({ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb }, e);\n" ++
        "abstract class F {\n" ++
        "  abstract g([aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb], h);\n" ++
        "}\n";

    const wanted = "interface A {\n" ++
        "    b(\n" ++
        "        {\n" ++
        "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "            bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "        }: T,\n" ++
        "        c: U,\n" ++
        "    );\n" ++
        "}\n" ++
        "declare function d(\n" ++
        "    {\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
        "    },\n" ++
        "    e,\n" ++
        ");\n" ++
        "abstract class F {\n" ++
        "    abstract g(\n" ++
        "        [\n" ++
        "            aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "            ...bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
        "        ],\n" ++
        "        h,\n" ++
        "    );\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a signature without a return type keeps a short pattern on one line" {
    const source = "interface A {\n" ++
        "  b({ aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb }: aaaaaaaaaaaaaaaaaaaa,\n" ++
        "    c: bbbbbbbbbbbbbbbbbbbb);\n" ++
        "}\n" ++
        "declare function d([aaaaaaaaaaaaaaaaaaaa, ...bbbbbbbbbbbbbbbbbbbb],\n" ++
        "    aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb);\n";

    const wanted = "interface A {\n" ++
        "    b(\n" ++
        "        { aaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbb }: aaaaaaaaaaaaaaaaaaaa,\n" ++
        "        c: bbbbbbbbbbbbbbbbbbbb,\n" ++
        "    );\n" ++
        "}\n" ++
        "declare function d(\n" ++
        "    [aaaaaaaaaaaaaaaaaaaa, ...bbbbbbbbbbbbbbbbbbbb],\n" ++
        "    aaaaaaaaaaaaaaaaaaaa,\n" ++
        "    bbbbbbbbbbbbbbbbbbbb,\n" ++
        ");\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a sole destructured parameter with a nested pattern hugs its parentheses" {
    const source = "interface A {\n" ++
        "  b({ aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "    c: { bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb } }: T): void;\n" ++
        "}\n";

    const wanted = "interface A {\n" ++
        "    b({\n" ++
        "        aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
        "        c: { bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb },\n" ++
        "    }: T): void;\n" ++
        "}\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a comment that leads a pattern keeps its space" {
    const source = "function a({ /* b */ c }) {}\n" ++
        "const { /* d */ e } = f;\n" ++
        "({ /* g */ h } = i);\n" ++
        "const j = ({ /* k */ l, ...m }: N) => 1;\n";

    try expect_typescript(&.{ .source = source, .wanted = source });
}

test "a comment after default keeps the parentheses of a class expression" {
    const source = "export default /* a */ (class {}).b;\n";
    try expect_typescript(&.{ .source = source, .wanted = source });
}

test "a comment after default keeps the parentheses of a function expression" {
    const source = "export default /* a */ (async function () {}).b;\n";
    try expect_typescript(&.{ .source = source, .wanted = source });
}

test "a block comment behind a line comment keeps its name in an import or export list" {
    const source = "import { a, // b\n" ++
        " /* c */ d } from \"e\";\n" ++
        "export {\n" ++
        "// f\n" ++
        " /* g */ h } from \"i\";\n" ++
        "import { j,\n" ++
        "/* k */ // l\n" ++
        " /* m */ n } from \"o\";\n";

    const wanted = "import {\n" ++
        "    a, // b\n" ++
        "    /* c */ d,\n" ++
        "} from \"e\";\n" ++
        "export {\n" ++
        "    // f\n" ++
        "    /* g */ h,\n" ++
        "} from \"i\";\n" ++
        "import {\n" ++
        "    j,\n" ++
        "    /* k */ // l\n" ++
        "    /* m */ n,\n" ++
        "} from \"o\";\n";

    try expect_typescript(&.{ .source = source, .wanted = wanted });
    try expect_typescript(&.{ .source = wanted, .wanted = wanted });
}

test "a comment that holds an equals sign keeps its own line" {
    try expect_javascript(&.{
        .source =
        \\const a = 1; // b
        \\
        \\// ===
        \\f(1); // c
        \\// +=
        \\f(2);
        \\
        ,
        .wanted =
        \\const a = 1; // b
        \\
        \\// ===
        \\f(1); // c
        \\// +=
        \\f(2);
        \\
        ,
    });
}

test "a sole tuple member keeps its label and the comments of its union" {
    try expect_typescript(&.{
        .source =
        \\type A = [
        \\    // a
        \\    | B
        \\    // b
        \\    | C
        \\];
        \\
        ,
        .wanted =
        \\type A = [
        \\    // a
        \\    | B
        \\    // b
        \\    | C,
        \\];
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\type A = [
        \\    k: | B
        \\    // b
        \\    // c
        \\    | C
        \\];
        \\
        ,
        .wanted =
        \\type A = [
        \\    k:
        \\        | B
        \\        // b
        \\        // c
        \\        | C,
        \\];
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\type A = [B // a
        \\    // b
        \\    | C
        \\];
        \\
        ,
        .wanted =
        \\type A = [
        \\    | B // a
        \\    // b
        \\    | C,
        \\];
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\type A = [
        \\    k: Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccccccccc | Dddddddddddddddddddd
        \\];
        \\
        ,
        .wanted =
        \\type A = [
        \\    k: Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccccccccc | Dddddddddddddddddddd,
        \\];
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\type A = [
        \\    k: Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Ccccccccccccccccccccccccccc | Dddddddddddddddddddd
        \\];
        \\
        ,
        .wanted =
        \\type A = [
        \\    k:
        \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbb
        \\        | Ccccccccccccccccccccccccccc
        \\        | Dddddddddddddddddddd,
        \\];
        \\
        ,
    });
}

test "a union in a list breaks only when the line is too long" {
    try expect_typescript(&.{
        .source =
        \\a = [
        \\    b,
        \\    c as Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccccccc | Dddddddddddddddddddd
        \\];
        \\
        ,
        .wanted =
        \\a = [
        \\    b,
        \\    c as Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccccccc | Dddddddddddddddddddd,
        \\];
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\a = [
        \\    b,
        \\    c as Bbbbbbbbbbbbbbbbbbbbbbbbbbbb | Ccccccccccccccccccccccccc | Dddddddddddddddddddd
        \\];
        \\
        ,
        .wanted =
        \\a = [
        \\    b,
        \\    c as
        \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbb
        \\        | Ccccccccccccccccccccccccc
        \\        | Dddddddddddddddddddd,
        \\];
        \\
        ,
    });
}

test "a union in a tuple of type arguments breaks only when the line is too long" {
    try expect_typescript(&.{
        .source =
        \\let stub: Stub<
        \\    [
        \\        id: string,
        \\        scopes: readonly string[] | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
        \\        options?: Options,
        \\    ],
        \\    Session
        \\>;
        \\
        ,
        .wanted =
        \\let stub: Stub<
        \\    [
        \\        id: string,
        \\        scopes: readonly string[] | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
        \\        options?: Options,
        \\    ],
        \\    Session
        \\>;
        \\
        ,
    });

    try expect_typescript(&.{
        .source =
        \\let stub: Stub<
        \\    [
        \\        id: string,
        \\        scopes: readonly string[] | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
        \\        options?: Options,
        \\    ],
        \\    Session
        \\>;
        \\
        ,
        .wanted =
        \\let stub: Stub<
        \\    [
        \\        id: string,
        \\        scopes:
        \\            | readonly string[]
        \\            | Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
        \\        options?: Options,
        \\    ],
        \\    Session
        \\>;
        \\
        ,
    });
}

test "a comment inside the parentheses of a loop's first clause moves in front of them" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for ((/* c */b in a);;) {}\n",
            .wanted = "for (/* c */ (b in a); ; ) {}\n",
        },
        .{
            .source = "for ((/* c\n * d\n */b in a);;) {}\n",
            .wanted = "for (\n    /* c\n     * d\n     */ (b in a);\n    ;\n) {}\n",
        },
        .{
            .source = "for ((\n/* c */\nb in a);;) {}\n",
            .wanted = "for (\n    /* c */\n    (b in a);\n    ;\n) {}\n",
        },
        .{
            .source = "for (( // c\nb in a); d; e) { f; }\n",
            .wanted = "for (\n    // c\n    (b in a);\n    d;\n    e\n) {\n    f;\n}\n",
        },
        .{
            .source = "for ((\n// c\nb in a);;);\n",
            .wanted = "for (\n    // c\n    (b in a);\n    ;\n);\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union inside a conditional branch breaks at its own column" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const value = index === -1 ? localRefExtractor(<TElementNode | " ++
                "TContainerNode | TElementContainerNodeLongerName1234567>tNode, viewData) " ++
                ": viewData[index];\n",
            .wanted = "const value =\n" ++
                "    index === -1\n" ++
                "        ? localRefExtractor(\n" ++
                "              <TElementNode | TContainerNode | " ++
                "TElementContainerNodeLongerName1234567>(\n" ++
                "                  tNode\n" ++
                "              ),\n" ++
                "              viewData,\n" ++
                "          )\n" ++
                "        : viewData[index];\n",
        },
        .{
            .source = "const value = index === -1 ? localRefExtractor((x: TElementNode | " ++
                "TContainerNode | TElementContainerNodeLongerName12345) => 1) : " ++
                "viewData[index];\n",
            .wanted =
            \\const value =
            \\    index === -1
            \\        ? localRefExtractor(
            \\              (
            \\                  x:
            \\                      | TElementNode
            \\                      | TContainerNode
            \\                      | TElementContainerNodeLongerName12345,
            \\              ) => 1,
            \\          )
            \\        : viewData[index];
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a call with arguments at the start of a chain moves the value below the equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const eventEmittersXXXXXXXXXXXXXX: " ++
                "Observable<NgElementStrategyEvent>[] = " ++
                "reflectComponentType(this.component)!.outputs.map(({ propName, " ++
                "templateName }) => {\n" ++
                "    return 1;\n" ++
                "});\n",
            .wanted = "const eventEmittersXXXXXXXXXXXXXX: " ++
                "Observable<NgElementStrategyEvent>[] =\n" ++
                "    reflectComponentType(this.component)!.outputs.map(({ propName, " ++
                "templateName }) => {\n" ++
                "        return 1;\n" ++
                "    });\n",
        },
        .{
            .source = "const eventEmittersXXXXXXXXXXXXXX: " ++
                "Observable<NgElementStrategyEvent>[] = " ++
                "reflectComponentType(this.component).outputs.map(({ propName, " ++
                "templateName }) => {\n" ++
                "    return 1;\n" ++
                "});\n",
            .wanted =
            \\const eventEmittersXXXXXXXXXXXXXX: Observable<NgElementStrategyEvent>[] =
            \\    reflectComponentType(this.component).outputs.map(({ propName, templateName }) => {
            \\        return 1;
            \\    });
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comparison inside a parenthesized operand of a branch breaks after its operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ? r.textContent !== s && (!0 !== " ++
                "oooooooooooooooooooooooooooooooooooooooooooooooooo.suppressHydrationWarni" ++
                "ng && Zr(r.textContent, s, e), (l = [\"children\", s])) : d;\n",
            .wanted = "x = a\n" ++
                "    ? r.textContent !== s &&\n" ++
                "      (!0 !==\n" ++
                "          " ++
                "oooooooooooooooooooooooooooooooooooooooooooooooooo.suppressHydrationWarni" ++
                "ng &&\n" ++
                "          Zr(r.textContent, s, e),\n" ++
                "      (l = [\"children\", s]))\n" ++
                "    : d;\n",
        },
        .{
            .source = "a ? b ? r.textContent !== s && (!0 !== " ++
                "oooooooooooooooooooooooooooooooooooooooooooooooooo.suppressHydrationWarni" ++
                "ng && Zr(r.textContent, s, e), (l = [\"children\", s])) : c : d;\n",
            .wanted = "a\n" ++
                "    ? b\n" ++
                "        ? r.textContent !== s &&\n" ++
                "          (!0 !==\n" ++
                "              " ++
                "oooooooooooooooooooooooooooooooooooooooooooooooooo.suppressHydrationWarni" ++
                "ng &&\n" ++
                "              Zr(r.textContent, s, e),\n" ++
                "          (l = [\"children\", s]))\n" ++
                "        : c\n" ++
                "    : d;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an index led by an assignment breaks inside its brackets under another assignment" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = (_d = this.getAliases()[(_c2 = __classPrivateFieldGet(this, " ++
                "_YargsInstance_completion, \"f\")) === null || _c2 === void 0 ? void 0 : " ++
                "_c2.completionKey]) !== null && _d !== void 0 ? _d : [];\n",
            .wanted =
            \\x =
            \\    (_d =
            \\        this.getAliases()[
            \\            (_c2 = __classPrivateFieldGet(this, _YargsInstance_completion, "f")) ===
            \\                null || _c2 === void 0
            \\                ? void 0
            \\                : _c2.completionKey
            \\        ]) !== null && _d !== void 0
            \\        ? _d
            \\        : [];
            \\
            ,
        },
        .{
            .source =
            \\function g() {
            \\    const ok = aaaaaaaaaa && this.getAliases()[(_c2 = __classPrivateFieldGet(
            \\        this,
            \\        _YargsInstance_completion,
            \\        "f"
            \\    )) === null || _c2 === void 0 ? void 0 : _c2.completionKey] &&
            \\        bbbbbbbbbbbbbbbbbbbbbbbbb;
            \\}
            \\
            ,
            .wanted =
            \\function g() {
            \\    const ok =
            \\        aaaaaaaaaa &&
            \\        this.getAliases()[
            \\            (_c2 = __classPrivateFieldGet(this, _YargsInstance_completion, "f")) ===
            \\                null || _c2 === void 0
            \\                ? void 0
            \\                : _c2.completionKey
            \\        ] &&
            \\        bbbbbbbbbbbbbbbbbbbbbbbbb;
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a chain of targets in parentheses breaks after its equals signs" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const xx = (eb = " ++
                "a._emscripten_bind_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX " ++
                "= a.asm.p);\n",
            .wanted =
            \\const xx =
            \\    (eb =
            \\    a._emscripten_bind_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX =
            \\        a.asm.p);
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "    return (eb = " ++
                "a._emscripten_bind_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX " ++
                "= a.asm.p);\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return (eb =
            \\        a._emscripten_bind_XXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXXX =
            \\            a.asm.p);
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() {\n" ++
                "    return !(eb = " ++
                "a._emscripten_bind_AttributeTransformData_transform_typ = a.asm(p, q));\n" ++
                "}\n",
            .wanted =
            \\async function f() {
            \\    return !(eb = a._emscripten_bind_AttributeTransformData_transform_typ =
            \\        a.asm(p, q));
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() {\n" ++
                "    (eb = " ++
                "a._emscripten_bind_AttributeTransformData_transform_type_0123456 = " ++
                "a.asm(p, q)) === b;\n" ++
                "}\n",
            .wanted =
            \\async function f() {
            \\    (eb = a._emscripten_bind_AttributeTransformData_transform_type_0123456 =
            \\        a.asm(p, q)) === b;
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() {\n" ++
                "    return { a: (eb = " ++
                "a._emscripten_bind_AttributeTransformData_transform_type_012 = a.asm.p) };\n" ++
                "}\n",
            .wanted =
            \\async function f() {
            \\    return {
            \\        a:
            \\            (eb = a._emscripten_bind_AttributeTransformData_transform_type_012 =
            \\                a.asm.p),
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "async function f() {\n" ++
                "    return (eb = " ++
                "a._emscripten_bind_AttributeTransformData_transform_type_0 = a.asm(p, " ++
                "q)) || c;\n" ++
                "}\n",
            .wanted =
            \\async function f() {
            \\    return (
            \\        (eb = a._emscripten_bind_AttributeTransformData_transform_type_0 =
            \\            a.asm(p, q)) || c
            \\    );
            \\}
            \\
            ,
        },
        .{
            .source = "for (a = b = c; iiiiiiiiiiiiiiiiiiiiiiiiiiii < " ++
                "jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjj; kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk++) {}\n",
            .wanted =
            \\for (
            \\    a = b = c;
            \\    iiiiiiiiiiiiiiiiiiiiiiiiiiii < jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjj;
            \\    kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk++
            \\) {}
            \\
            ,
        },
        .{
            .source = "for (a = b = c = d; iiiiiiiiiiiiiiiiiiiiiiiiiiii < " ++
                "jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjj; kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk++) {}\n",
            .wanted =
            \\for (
            \\    a = b = c = d;
            \\    iiiiiiiiiiiiiiiiiiiiiiiiiiii < jjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjjj;
            \\    kkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkkk++
            \\) {}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a line break inside the value of a chain of targets breaks the whole chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const xx = (a = b = d(\n// c\n e));\n",
            .wanted =
            \\const xx =
            \\    (a =
            \\    b =
            \\        d(
            \\            // c
            \\            e,
            \\        ));
            \\
            ,
        },
        .{
            .source = "foo((a = b = `d\ne`));\n",
            .wanted = "foo(\n    (a = b =\n        `d\ne`),\n);\n",
        },
        .{
            .source = "class A { a = (a = b = d(\n// c\n e)); }\n",
            .wanted =
            \\class A {
            \\    a =
            \\        (a =
            \\        b =
            \\            d(
            \\                // c
            \\                e,
            \\            ));
            \\}
            \\
            ,
        },
        .{
            .source = "x = <a>{(a = b = [\n// c\n e])}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {
            \\            (a = b =
            \\                [
            \\                    // c
            \\                    e,
            \\                ])
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "const xx = (a = <div>\n<a>b</a>\n<c/></div>);\n",
            .wanted =
            \\const xx = (a = (
            \\    <div>
            \\        <a>b</a>
            \\        <c />
            \\    </div>
            \\));
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in a chain of targets keeps the levels of the chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const xx = (a = // c\n b = c);\n",
            .wanted = "const xx =\n    (a = // c\n    b =\n        c);\n",
        },
        .{
            .source = "const xx = (a = b // c\n = c = d);\n",
            .wanted = "const xx =\n    (a =\n    b = // c\n    c =\n        d);\n",
        },
        .{
            .source = "if (a = // c\n b = c) { y; }\n",
            .wanted = "if (\n    (a = // c\n        b =\n            c)\n) {\n    y;\n}\n",
        },
        .{
            .source = "for (// c\n a = b = c; ; ) { y; }\n",
            .wanted = "for (\n    // c\n    a = b = c;\n    ;\n) {\n    y;\n}\n",
        },
        .{
            .source = "for (a = b = c // c\n; ; ) { y; }\n",
            .wanted = "for (\n    a = b = c; // c\n    ;\n) {\n    y;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a parenthesized assignment in a JSX hole is measured from the hole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <a>{(r) => (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "d.e(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb).f(cccccccccccccccccccccccccccccc).g(d" ++
                "ddddddddddddddddddd))}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {(r) =>
            \\            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = d
            \\                .e(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb)
            \\                .f(cccccccccccccccccccccccccccccc)
            \\                .g(dddddddddddddddddddd))
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a>{(r) => (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? cccccccccccccccccccccccccccccc : " ++
                "dddddddddddddddddddd)}</a>;\n",
            .wanted =
            \\x = (
            \\    <a>
            \\        {(r) =>
            \\            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\                ? cccccccccccccccccccccccccccccc
            \\                : dddddddddddddddddddd)
            \\        }
            \\    </a>
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={(r) => (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? cccccccccccccccccccccccccccccc : " ++
                "dddddddddddddddddddd)} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={(r) =>
            \\            (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaa = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\                ? cccccccccccccccccccccccccccccc
            \\                : dddddddddddddddddddd)
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = <a b={a = // c\n c} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={
            \\            (a = // c
            \\                c)
            \\        }
            \\    />
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an index in a broken argument breaks at its printed column" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = [\n" ++
                "    function () {\n" ++
                "        var _ref = " ++
                "wrapAsyncGeneratorWithAMuchLongerNameHereXXXXX(function* (queue, events, " ++
                "possible, r) {\n" ++
                "            var _ref5 = " ++
                "wrapAsyncGeneratorWithAMuchLongerNameHereXXXXXXXXXXXXXXXXXXXXXXXXX(functi" ++
                "on* (data, more) {\n" ++
                "_ref7 = bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb[_i5++];\n" ++
                "            });\n" ++
                "        });\n" ++
                "    },\n" ++
                "];\n",
            .wanted = "x = [\n" ++
                "    function () {\n" ++
                "        var _ref = wrapAsyncGeneratorWithAMuchLongerNameHereXXXXX(\n" ++
                "            function* (queue, events, possible, r) {\n" ++
                "                var _ref5 =\n" ++
                "                    " ++
                "wrapAsyncGeneratorWithAMuchLongerNameHereXXXXXXXXXXXXXXXXXXXXXXXXX(\n" ++
                "                        function* (data, more) {\n" ++
                "                            _ref7 =\n" ++
                "                                " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb[\n" ++
                "                                    _i5++\n" ++
                "                                ];\n" ++
                "                        },\n" ++
                "                    );\n" ++
                "            },\n" ++
                "        );\n" ++
                "    },\n" ++
                "];\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "type arguments nested past a hundred levels break on every level" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { argument: []const u8, depth: u32 }{
        .{ .argument = "A.B.C.D.E", .depth = 40 },
        .{ .argument = "T", .depth = 120 },
    };

    for (cases) |case| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        var wanted: std.ArrayList(u8) = .empty;
        defer wanted.deinit(gpa);

        try source.appendSlice(gpa, "type R = ");
        try wanted.appendSlice(gpa, "type R = _R<\n");

        for (0..case.depth) |_| {
            try source.print(gpa, "_R<{s}, ", .{case.argument});
        }

        for (1..case.depth) |level| {
            try wanted.appendNTimes(gpa, ' ', level * 4);
            try wanted.print(gpa, "{s},\n", .{case.argument});
            try wanted.appendNTimes(gpa, ' ', level * 4);
            try wanted.appendSlice(gpa, "_R<\n");
        }

        try source.append(gpa, 'B');
        try source.appendNTimes(gpa, '>', case.depth);
        try source.appendSlice(gpa, ";\n");

        try wanted.appendNTimes(gpa, ' ', case.depth * 4);
        try wanted.print(gpa, "{s},\n", .{case.argument});
        try wanted.appendNTimes(gpa, ' ', case.depth * 4);
        try wanted.appendSlice(gpa, "B\n");

        for (1..case.depth) |level| {
            try wanted.appendNTimes(gpa, ' ', (case.depth - level) * 4);
            try wanted.appendSlice(gpa, ">\n");
        }

        try wanted.appendSlice(gpa, ">;\n");

        try expect_typescript(&.{ .source = source.items, .wanted = wanted.items });
    }
}

test "a curried arrow chain with a literal body is hugged as the last argument" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "foo((argument1) => (argument2) => (argument3) => (argument4) => " ++
                "(argument5) => ({ a: 1 }));\n",
            .wanted =
            \\foo((argument1) => (argument2) => (argument3) => (argument4) => (argument5) => ({
            \\    a: 1,
            \\}));
            \\
            ,
        },
        .{
            .source = "foo((argument1) => (argument2) => (argument3) => (argument4) => " ++
                "(argument5) => ({ a: 1, b: 2 }));\n",
            .wanted =
            \\foo((argument1) => (argument2) => (argument3) => (argument4) => (argument5) => ({
            \\    a: 1,
            \\    b: 2,
            \\}));
            \\
            ,
        },
        .{
            .source = "foo((argument1) => (argument2) => (argument3) => (argument4) => " ++
                "(argument5) => [aaaaa, bbbbbb]);\n",
            .wanted =
            \\foo((argument1) => (argument2) => (argument3) => (argument4) => (argument5) => [
            \\    aaaaa,
            \\    bbbbbb,
            \\]);
            \\
            ,
        },
        .{
            .source = "foo((a) => (b) => ({ aaaaaaaaaaaaaaaaaaaaaaa: 1, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2, ccccccccccccccccc: 3 }));\n",
            .wanted =
            \\foo((a) => (b) => ({
            \\    aaaaaaaaaaaaaaaaaaaaaaa: 1,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbb: 2,
            \\    ccccccccccccccccc: 3,
            \\}));
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "both branches of a broken conditional with JSX are put in parentheses" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const f = () => c ? \"inserted\" : <Row key={id === 100 ? undefined : " ++
                "id} id={id} className=\"aaaaaaaaaaaa\" />;\n",
            .wanted =
            \\const f = () =>
            \\    c ? (
            \\        "inserted"
            \\    ) : (
            \\        <Row key={id === 100 ? undefined : id} id={id} className="aaaaaaaaaaaa" />
            \\    );
            \\
            ,
        },
        .{
            .source = "const f = () => c ? <Inserted className=\"bbbbbbbbbbbbbbbbbbb\" /> : " ++
                "<Row key={id === 100 ? undefined : id} id={id} className=\"aaaaaaaaaaaa\" />;\n",
            .wanted =
            \\const f = () =>
            \\    c ? (
            \\        <Inserted className="bbbbbbbbbbbbbbbbbbb" />
            \\    ) : (
            \\        <Row key={id === 100 ? undefined : id} id={id} className="aaaaaaaaaaaa" />
            \\    );
            \\
            ,
        },
        .{
            .source = "function f() {\n" ++
                "    return c ? \"inserted\" : <Row key={id === 100 ? undefined : id} " ++
                "id={id} className=\"aaaaaaaaaaaa\" />;\n" ++
                "}\n",
            .wanted =
            \\function f() {
            \\    return c ? (
            \\        "inserted"
            \\    ) : (
            \\        <Row key={id === 100 ? undefined : id} id={id} className="aaaaaaaaaaaa" />
            \\    );
            \\}
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an assigned string with a line continuation moves below the equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "let s = \"a\\\nb\";\n",
            .wanted = "let s =\n    \"a\\\nb\";\n",
        },
        .{
            .source =
            \\let s = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\
            \\b";
            \\
            ,
            .wanted =
            \\let s =
            \\    "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\
            \\b";
            \\
            ,
        },
        .{
            .source = "f(\"a\\\nb\");\n",
            .wanted = "f(\n    \"a\\\nb\",\n);\n",
        },
        .{
            .source = "s = \"a\\\nb\";\n",
            .wanted = "s =\n    \"a\\\nb\";\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a member chain with a numeric index stays on the line of the equals sign" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function t() {\n" ++
                "    const gitHubInfoObs = " ++
                "provider.getSessions().workspaceX.get()!.foldersXYZ.gitRepository!.gitHub" ++
                "Info;\n" ++
                "}\n",
            .wanted =
            \\function t() {
            \\    const gitHubInfoObs = provider.getSessions().workspaceX.get()!.foldersXYZ
            \\        .gitRepository!.gitHubInfo;
            \\}
            \\
            ,
        },
        .{
            .source = "function t() {\n" ++
                "    const gitHubInfoObs = " ++
                "provider.getSessions().workspace.get().folders[0].gitRepository.gitHubInf" ++
                "oXYZ;\n" ++
                "}\n",
            .wanted =
            \\function t() {
            \\    const gitHubInfoObs = provider.getSessions().workspace.get().folders[0]
            \\        .gitRepository.gitHubInfoXYZ;
            \\}
            \\
            ,
        },
        .{
            .source = "function t() {\n" ++
                "    const gitHubInfoObs = " ++
                "provider.getSessions()[0].workspace.get().folders.gitRepository.gitHubInf" ++
                "oXYZW;\n" ++
                "}\n",
            .wanted =
            \\function t() {
            \\    const gitHubInfoObs = provider.getSessions()[0].workspace.get().folders
            \\        .gitRepository.gitHubInfoXYZW;
            \\}
            \\
            ,
        },
        .{
            .source = "function t() {\n" ++
                "    gitHubInfoO = " ++
                "z.object().optional().workspace.get()!.folders.gitRepository.gitHubInfo;\n" ++
                "}\n",
            .wanted =
            \\function t() {
            \\    gitHubInfoO = z.object().optional().workspace.get()!.folders
            \\        .gitRepository.gitHubInfo;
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

test "a comment in front of an arrow body keeps its line and its level" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((a) =>\n/* c */\n{\n  b;\n});\n",
            .wanted = "f((a) =>\n    /* c */\n    {\n        b;\n    },\n);\n",
        },
        .{
            .source = "f((a) =>\n// c\n{\n  b;\n});\n",
            .wanted = "f((a) =>\n    // c\n    {\n        b;\n    },\n);\n",
        },
        .{
            .source = "f(() => // c\n{\n  b;\n});\n",
            .wanted = "f(() =>\n    // c\n    {\n        b;\n    },\n);\n",
        },
        .{
            .source = "f((a) =>\n/* c */\nb(c));\n",
            .wanted = "f((a) =>\n    /* c */\n    b(c),\n);\n",
        },
        .{
            .source = "f((a) =>\n/* c */\n({ a }));\n",
            .wanted = "f((a) =>\n    /* c */\n    ({ a }),\n);\n",
        },
        .{
            .source = "f((a) =>\n/* c */\nb ? c : d);\n",
            .wanted = "f((a) =>\n    /* c */\n    b ? c : d,\n);\n",
        },
        .{
            .source = "f((a) =>\n/* c */\n\nb(c));\n",
            .wanted = "f((a) =>\n    /* c */\n\n    b(c),\n);\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "f((a): b =>\n/* c */\n{\n  b;\n});\n",
            .wanted = "f((a): b =>\n    /* c */\n    {\n        b;\n    },\n);\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment in front of a branch keeps its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = a ?\n/* c */\n \n// c\nb : c;\n",
            .wanted = "x = a\n    ? /* c */\n\n      // c\n      b\n    : c;\n",
        },
        .{
            .source = "x = a ? b : /* c */\n\n// c\nc;\n",
            .wanted = "x = a\n    ? b\n    : /* c */\n\n      // c\n      c;\n",
        },
        .{
            .source = "x = a ? /* c */\n\n// c\nb : c;\n",
            .wanted = "x = a\n    ? /* c */\n\n      // c\n      b\n    : c;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind await or new keeps its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async function f() {\nawait /* c */\na();\n}\n",
            .wanted = "async function f() {\n    await /* c */\n    a();\n}\n",
        },
        .{
            .source = "async function f() {\nreturn await\n/* c */\na();\n}\n",
            .wanted = "async function f() {\n    return await /* c */\n    a();\n}\n",
        },
        .{
            .source = "new /* c */\nA();\n",
            .wanted = "new /* c */\nA();\n",
        },
        .{
            .source = "new\n/* c */\nA();\n",
            .wanted = "new /* c */\nA();\n",
        },
        .{
            .source = "async function f() {\nawait\n/* c */\n(a || b);\n}\n",
            .wanted = "async function f() {\n    await /* c */\n    (a || b);\n}\n",
        },
        .{
            .source = "async function f() {\nawait a\n/* c */\n.b;\n}\n",
            .wanted = "async function f() {\n    await /* c */\n    a.b;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind a cast keyword moves in front of the cast" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "(a as\n// c\nB).c;\n",
            .wanted = "(\n    a as\n        // c\n        B\n).c;\n",
        },
        .{
            .source = "a = new (B as\n// c\nany)(\"\", b);\n",
            .wanted = "a = new (\n    B as\n        // c\n        any\n)(\"\", b);\n",
        },
        .{
            .source = "(a as\n/* c */\nB).c;\n",
            .wanted = "(\n    a as\n        /* c */\n        B\n).c;\n",
        },
        .{
            .source = "x = a as // c\nB as C;\n",
            .wanted = "x = a as B as C; // c\n",
        },
        .{
            .source = "x = (a as // c\nB) as C;\n",
            .wanted = "x = a as B as C; // c\n",
        },
        .{
            .source = "x = a satisfies // c\nB as C;\n",
            .wanted = "x = a satisfies B as C; // c\n",
        },
        .{
            .source = "if (d && (a as // c\nB) && e) { d }\n",
            .wanted = "if (\n    d &&\n    (a as B) && // c\n    e\n) {\n    d;\n}\n",
        },
        .{
            .source = "x = (a as // c\nB) ? d : e;\n",
            .wanted = "x = (a as B) // c\n    ? d\n    : e;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind an operator in a condition keeps its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "if (guess ===\n/* c */\nnextGuess - 1n) { a }\n",
            .wanted = "if (\n    guess ===\n    /* c */\n    nextGuess - 1n\n) {\n    a;\n}\n",
        },
        .{
            .source = "if (guess\n/* c */\n!== nextGuess - 1n) { a }\n",
            .wanted = "if (\n    guess !==\n    /* c */\n    nextGuess - 1n\n) {\n    a;\n}\n",
        },
        .{
            .source = "if (guess ===\n// c\nnextGuess - 1n) { a }\n",
            .wanted = "if (\n    guess ===\n    // c\n    nextGuess - 1n\n) {\n    a;\n}\n",
        },
        .{
            .source = "if (guess ===\n\n/* c */\n\nnextGuess - 1n) { a }\n",
            .wanted = "if (\n    guess ===\n    /* c */\n\n    nextGuess - 1n\n) {\n    a;\n}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a comment behind a separator of type members starts the next line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = {key: string; /* c\n * d\n */value: string};\n",
            .wanted =
            \\type A = {
            \\    key: string /* c
            \\     * d
            \\     */;
            \\    value: string;
            \\};
            \\
            ,
        },
        .{
            .source = "interface A {key: string; /* c\n * d\n */value: string}\n",
            .wanted =
            \\interface A {
            \\    key: string /* c
            \\     * d
            \\     */;
            \\    value: string;
            \\}
            \\
            ,
        },
        .{
            .source = "type A = {key: string; /* c\n * d\n */};\n",
            .wanted = "type A = {\n    key: string /* c\n     * d\n     */;\n};\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an ignore comment keeps the parentheses and separators around the node it suppresses" {
    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = `${a = \n// biome-ignore format: x\n  c}`;\n",
            .wanted = "x = `${(a =\n    // biome-ignore format: x\n    c)}`;\n",
        },
        .{
            .source = "const x = a = \n// biome-ignore format: x\n b;\n",
            .wanted = "const x = (a =\n    // biome-ignore format: x\n    b);\n",
        },
        .{
            .source = "x = () => a = \n// biome-ignore format: x\n  c;\n",
            .wanted = "x = () =>\n    (a =\n        // biome-ignore format: x\n        c);\n",
        },
        .{
            .source = "foo(a = \n// biome-ignore format: x\n b);\n",
            .wanted = "foo(\n    (a =\n        // biome-ignore format: x\n        b),\n);\n",
        },
        .{
            .source = "if (a\n// biome-ignore format: x\n = b) { y; }\n",
            .wanted =
            \\if (
            \\    (a =
            \\        // biome-ignore format: x
            \\        b)
            \\) {
            \\    y;
            \\}
            \\
            ,
        },
        .{
            .source = "x = <a b={a = \n// biome-ignore format: x\n  c} />;\n",
            .wanted =
            \\x = (
            \\    <a
            \\        b={
            \\            (a =
            \\                // biome-ignore format: x
            \\                c)
            \\        }
            \\    />
            \\);
            \\
            ,
        },
        .{
            .source = "x = [a // biome-ignore format: x\n, b  ];\n",
            .wanted = "x = [\n    a, // biome-ignore format: x\n    b,\n];\n",
        },
        .{
            .source = "foo(a // biome-ignore format: x\n, b  );\n",
            .wanted = "foo(\n    a, // biome-ignore format: x\n    b,\n);\n",
        },
        .{
            .source = "import { a // biome-ignore format: x\n, b  } from  \"b\";\n",
            .wanted = "import {\n    a, // biome-ignore format: x\n    b,\n} from \"b\";\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "enum A { b // biome-ignore format: x\n, c  }\n",
            .wanted = "enum A {\n    b, // biome-ignore format: x\n    c,\n}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an awaited chain assigned in a condition breaks as a chain" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async function t() {\n" ++
                "    if ((gitHubInfoObsWithAVeryLongNameThatFillsTheLineToTheWidthW = " ++
                "await provider.getSessions().workspace.get())) { }\n" ++
                "}\n",
            .wanted =
            \\async function t() {
            \\    if (
            \\        (gitHubInfoObsWithAVeryLongNameThatFillsTheLineToTheWidthW = await provider
            \\            .getSessions()
            \\            .workspace.get())
            \\    ) {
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

test "a binary expression in an array keeps the line it fits" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "y = [d.eeee && " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.nodeType(a, b)];\n",
            .wanted = "y = [d.eeee && " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.nodeType(a, b)];\n",
        },
        .{
            .source = "y = [d.eeee && " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.nodeType(a, b)];\n",
            .wanted = "y = [\n" ++
                "    d.eeee && " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx.nodeType(a, b),\n" ++
                "];\n",
        },
        .{
            .source = "y = [key.value === clauseName && typeof value.value === " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxx, b];\n",
            .wanted =
            \\y = [
            \\    key.value === clauseName && typeof value.value === xxxxxxxxxxxxxxxxxxxxxxxxxxxx,
            \\    b,
            \\];
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a clause of a for header keeps its semicolon behind a body" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "for (function () { b; }; ; ) {}\n",
            .wanted = "for (\n    function () {\n        b;\n    };\n    ;\n) {}\n",
        },
        .{
            .source = "for (; function () { b; }; ) {}\n",
            .wanted = "for (\n    ;\n    function () {\n        b;\n    };\n) {}\n",
        },
        .{
            .source = "for (; class { a = 1 }; ) {}\n",
            .wanted = "for (\n    ;\n    class {\n        a = 1;\n    };\n) {}\n",
        },
        .{
            .source = "for (function () { b; } // c\n; ; ) {}\n",
            .wanted = "for (\n    function () {\n        b;\n    }; // c\n    ;\n) {}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object behind a keyword takes one property per line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function g() {\n" ++
                "    throw { aaaa: bbbb, cccc: " ++
                "xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx };\n" ++
                "}\n",
            .wanted =
            \\function g() {
            \\    throw {
            \\        aaaa: bbbb,
            \\        cccc: xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "function g() {\n    throw {\n aaaa: bbbb, cccc: ddd };\n}\n",
            .wanted =
            \\function g() {
            \\    throw {
            \\        aaaa: bbbb,
            \\        cccc: ddd,
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "switch (a) {\n    case { aaaa: bbbb,\n cccc: ddd }:\n}\n",
            .wanted = "switch (a) {\n    case { aaaa: bbbb, cccc: ddd }:\n}\n",
        },
        .{
            .source = "y = a in {\n aaaa: bbbb, cccc: ddd };\n",
            .wanted = "y =\n    a in\n    {\n        aaaa: bbbb,\n        cccc: ddd,\n    };\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}
