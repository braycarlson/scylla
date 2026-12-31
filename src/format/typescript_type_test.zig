const std = @import("std");
const expect_javascript = @import("javascript_test.zig").expect_formatted;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a union that a conditional type tests gives each member a line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A<T> = T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A<T> = T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A<T> = Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd extends T ? E : F;\n",
            .wanted =
            \\type A<T> =
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd extends T
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A<T> = Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A<T> =
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends Aaaaaaaaaaaaaaaaaaaaaaa & " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb & Cccccccccccccccccccc & " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A<T> = T extends Aaaaaaaaaaaaaaaaaaaaaaa &
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb &
            \\    Cccccccccccccccccccc &
            \\    Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends G ? T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F : H;\n",
            .wanted =
            \\type A<T> = T extends G
            \\    ? T extends
            \\          | Aaaaaaaaaaaaaaaaaaaaaaa
            \\          | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\          | Cccccccccccccccccccc
            \\          | Ddddddddddddddddddd
            \\        ? E
            \\        : F
            \\    : H;
            \\
            ,
        },
        .{
            .source = "type A<T> = T extends | Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A<T> = T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "function f(): Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd extends T ? E : F {}\n",
            .wanted =
            \\function f():
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd extends T
            \\    ? E
            \\    : F {}
            \\
            ,
        },
        .{
            .source = "interface I { a: T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F; b: c }\n",
            .wanted =
            \\interface I {
            \\    a: T extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd
            \\        ? E
            \\        : F;
            \\    b: c;
            \\}
            \\
            ,
        },
        .{
            .source = "function f(a: Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F) {}\n",
            .wanted =
            \\function f(
            \\    a:
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd
            \\        ? E
            \\        : F,
            \\) {}
            \\
            ,
        },
        .{
            .source = "type A<T> = G<T extends G ? H : T extends Aaaaaaaaaaaaaaaaaaaaaaa " ++
                "| Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F>;\n",
            .wanted =
            \\type A<T> = G<
            \\    T extends G
            \\        ? H
            \\        : T extends
            \\                | Aaaaaaaaaaaaaaaaaaaaaaa
            \\                | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\                | Cccccccccccccccccccc
            \\                | Ddddddddddddddddddd
            \\          ? E
            \\          : F
            \\>;
            \\
            ,
        },
        .{
            .source = "type A<T> = [T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F, b];\n",
            .wanted =
            \\type A<T> = [
            \\    T extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd
            \\        ? E
            \\        : F,
            \\    b,
            \\];
            \\
            ,
        },
        .{
            .source = "type A<T> = { [K in T]: T extends { aaaaaaaaaaaaaaaaaa: b } | { " ++
                "cccccccccccccccccc: d } | { eeeeeeeeeeeeeeeeeee: f; gggg: h } ? E : F };\n",
            .wanted =
            \\type A<T> = {
            \\    [K in T]: T extends
            \\        | { aaaaaaaaaaaaaaaaaa: b }
            \\        | { cccccccccccccccccc: d }
            \\        | { eeeeeeeeeeeeeeeeeee: f; gggg: h }
            \\        ? E
            \\        : F;
            \\};
            \\
            ,
        },
        .{
            .source = "type A<T> = () => T extends G ? Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd : F;\n",
            .wanted =
            \\type A<T> = () => T extends G
            \\    ?
            \\          | Aaaaaaaaaaaaaaaaaaaaaaa
            \\          | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\          | Cccccccccccccccccccc
            \\          | Ddddddddddddddddddd
            \\    : F;
            \\
            ,
        },
        .{
            .source = "export type Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<T, UUUUUUUUUUUUUUU> " ++
                "= T extends Aaaaaaaaaaaaaaaaaaaaaaa | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? " ++
                "Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\export type Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa<T, UUUUUUUUUUUUUUU> = T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A6<T> = T /* c */ extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A6<T> = T /* c */ extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "function f37(a: T extends Aaaaaaaaaaaaaaaaaaaaaaa // c\n" ++
                " | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F) {}\n",
            .wanted =
            \\function f37(
            \\    a: T extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa // c
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd
            \\        ? E
            \\        : F,
            \\) {}
            \\
            ,
        },
        .{
            .source = "interface I122 {\n" ++
                "    a: T extends Aaaaaaaaaaaaaaaaaaaaaaa | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb " ++
                "| Cccccccccccccccccccc | Ddddddddddddddddddd ? // c\n" ++
                " E : F;\n" ++
                "}\n",
            .wanted =
            \\interface I122 {
            \\    a: T extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\        | Cccccccccccccccccccc
            \\        | Ddddddddddddddddddd
            \\        ? // c
            \\          E
            \\        : F;
            \\}
            \\
            ,
        },
        .{
            .source = "type A184 = () => Aaaaaaaaaaaaaaaaaaaaaaa | // c\n" ++
                " Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd extends T ? E : F;\n",
            .wanted =
            \\type A184 = () =>
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa // c
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd extends T
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "function f215(): Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc /* c */ | " ++
                "Ddddddddddddddddddd extends T ? E : F {}\n",
            .wanted =
            \\function f215():
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc /* c */
            \\    | Ddddddddddddddddddd extends T
            \\    ? E
            \\    : F {}
            \\
            ,
        },
        .{
            .source = "type A264<T> = T extends infer U extends Aaaaaaaaaaaaaaaaaaaaaaa " ++
                "| Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A264<T> = T extends infer U extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A306<T> = T extends `Aaaaaaaaaaaaaaaaaaaaaaa${string}` | " ++
                "`Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb` | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A306<T> = T extends
            \\    | `Aaaaaaaaaaaaaaaaaaaaaaa${string}`
            \\    | `Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb`
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A324<T> = T extends { a: Aaaaaaaaaaaaaaaaaaaaaaa } | { b: " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb } | Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd ? E : F;\n",
            .wanted =
            \\type A324<T> = T extends
            \\    | { a: Aaaaaaaaaaaaaaaaaaaaaaa }
            \\    | { b: Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb }
            \\    | Cccccccccccccccccccc
            \\    | Ddddddddddddddddddd
            \\    ? E
            \\    : F;
            \\
            ,
        },
        .{
            .source = "type A348<T> = T extends (Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb) & (Cccccccccccccccccccc | " ++
                "Ddddddddddddddddddd) ? E : F;\n",
            .wanted =
            \\type A348<T> = T extends (Aaaaaaaaaaaaaaaaaaaaaaa | Bbbbbbbbbbbbbbbbbbbbbbbbbbbbb) &
            \\    (Cccccccccccccccccccc | Ddddddddddddddddddd)
            \\    ? E
            \\    : F;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a return type ends at the body, whatever the next member extends" {
    const cases = [_][]const u8{
        \\class A<T> {
        \\    static from(handle: B): C {
        \\        return handle;
        \\    }
        \\
        \\    static held(handle: B | undefined): C | null {
        \\        return handle;
        \\    }
        \\
        \\    static both(handle: B): C & D {
        \\        return handle;
        \\    }
        \\
        \\    element(): T extends B ? C<T> : null {
        \\        return this;
        \\    }
        \\}
        \\
        ,
        \\function a(): B | C {}
        \\function b<T>(): T extends A ? b : c {}
        \\
        ,
        \\const a = function (): B | C {
        \\    return d;
        \\};
        \\class E extends F {}
        \\
        ,
        \\class A {
        \\    override async setStorageItems(items: { [key: string]: unknown }): Promise<void> {
        \\        this.items = items;
        \\    }
        \\
        \\    cleared(callback: () => void): () => void {}
        \\}
        \\
        ,
    };

    for (cases) |source| {
        errdefer std.debug.print("{s}", .{source});

        try expect_typescript(&.{ .source = source, .wanted = source });
    }
}

test "a function type that returns a union or a conditional breaks behind its arrow" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A<T> = () => T extends Aaaaaaaaaaaaaaaaaaaaaaa ? " ++
                "Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = () => T extends Aaaaaaaaaaaaaaaaaaaaaaa
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = () => T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = () => T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = () => T extends { a: b } ? " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa : " ++
                "Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = () => T extends { a: b }
            \\    ? EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = () => Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee | " ++
                "Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee;\n",
            .wanted =
            \\type A<T> = () =>
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    | Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee;
            \\
            ,
        },
        .{
            .source = "type A<T> = (a: b) => T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = (
            \\    a: b,
            \\) => T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = (a: b) => T extends Promise<infer U extends string | " ++
                "number> ? EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa " ++
                ": Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = (
            \\    a: b,
            \\) => T extends Promise<infer U extends string | number>
            \\    ? EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = new () => Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee extends T ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted = "type A<T> = new () =>\n" ++
                "    | Aaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee extends T\n" ++
                "    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
                "    : Fffffffffffffffffff;\n",
        },
        .{
            .source = "type A<T> = abstract new () => T extends Aaaaaaaaaaaaaaaaaaaaaaa " ++
                "| " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = abstract new () => T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = <K>() => T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = <K>() => T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = <K extends string>(a: K) => T extends " ++
                "Aaaaaaaaaaaaaaaaaaaaaaa & " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = <K extends string>(
            \\    a: K,
            \\) => T extends Aaaaaaaaaaaaaaaaaaaaaaa &
            \\    EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = () => () => Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee extends T ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted = "type A<T> = () => () =>\n" ++
                "    | Aaaaaaaaaaaaaaaaaaaaaaa\n" ++
                "    | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee extends T\n" ++
                "    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee\n" ++
                "    : Fffffffffffffffffff;\n",
        },
        .{
            .source = "type A<T> = (a: b) => (c: d) => T extends Promise<infer U extends " ++
                "string | number> ? " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa : " ++
                "Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = (
            \\    a: b,
            \\) => (
            \\    c: d,
            \\) => T extends Promise<infer U extends string | number>
            \\    ? EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeAaaaaaaaaaaaaaaaaaaaaaa
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = /* c */ () => T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = /* c */ () => T extends
            \\    | Aaaaaaaaaaaaaaaaaaaaaaa
            \\    | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "type A<T> = () /* c */ => T extends Aaaaaaaaaaaaaaaaaaaaaaa & " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n",
            .wanted =
            \\type A<T> = () /* c */ => T extends Aaaaaaaaaaaaaaaaaaaaaaa &
            \\    EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\    : Fffffffffffffffffff;
            \\
            ,
        },
        .{
            .source = "interface A {\n" ++
                "    aaaa: () => T extends Aaaaaaaaaaaaaaaaaaaaaaa | " ++
                "EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee" ++
                "eee ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee : Fffffffffffffffffff;\n" ++
                "}\n",
            .wanted =
            \\interface A {
            \\    aaaa: () => T extends
            \\        | Aaaaaaaaaaaaaaaaaaaaaaa
            \\        | EeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeEeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\        ? Eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee
            \\        : Fffffffffffffffffff;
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

test "an arrow without parameters keeps its long return type behind the colon" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x0 = (): Aaaaaaaaaaaa<b, c> | Bbbbbbbbbbbbbbbbbbbbbbbb<b, " ++
                "c> | Cccccccccccccccccc<b, c> => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x0 = ():
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "const x28 = async (): 'aaaaaaaaaaaaaaaaaaaaaaaaa' | " ++
                "'bbbbbbbbbbbbbbbbbbbbbbbbbbbbb' | 'cccccccccccccccccc' => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x28 = async ():
            \\    | "aaaaaaaaaaaaaaaaaaaaaaaaa"
            \\    | "bbbbbbbbbbbbbbbbbbbbbbbbbbbbb"
            \\    | "cccccccccccccccccc" => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "const x44 = <T,>(): T extends Aaaaaaaaaaaa<b, c> ? " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbb : Cccccccccccccccccccccccccccc => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x44 = <T>(): T extends Aaaaaaaaaaaa<b, c>
            \\    ? Bbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\    : Cccccccccccccccccccccccccccc => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "export const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx85 = (): " ++
                "Aaaaaaaaaaaa<b, c> | Bbbbbb => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\export const xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx85 = ():
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbb => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "class A117 {\n" ++
                "    x = (): Aaaaaaaaaaaa<b, c> | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | " ++
                "Cccccccccccccccccc<b, c> => {\n" ++
                "        a();\n" ++
                "    };\n" ++
                "}\n",
            .wanted =
            \\class A117 {
            \\    x = ():
            \\        | Aaaaaaaaaaaa<b, c>
            \\        | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\        | Cccccccccccccccccc<b, c> => {
            \\        a();
            \\    };
            \\}
            \\
            ,
        },
        .{
            .source = "const x288 = () /* c */ : Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x288 = () /* c */:
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "const x347 = (a: b): { a0: b<c, d>; a1: b<c, d>; a2: b<c, d>; a3: " ++
                "b<c, d>; a4: b<c, d>; a5: b<c, d>; a6: b<c, d>; a7: b<c, d> } => {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x347 = (
            \\    a: b,
            \\): {
            \\    a0: b<c, d>;
            \\    a1: b<c, d>;
            \\    a2: b<c, d>;
            \\    a3: b<c, d>;
            \\    a4: b<c, d>;
            \\    a5: b<c, d>;
            \\    a6: b<c, d>;
            \\    a7: b<c, d>;
            \\} => {
            \\    a();
            \\};
            \\
            ,
        },
        .{
            .source = "x338((a): { a0: b<c, d>; a1: b<c, d>; a2: b<c, d>; a3: b<c, d>; " ++
                "a4: b<c, d>; a5: b<c, d>; a6: b<c, d> } => {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x338(
            \\    (
            \\        a,
            \\    ): {
            \\        a0: b<c, d>;
            \\        a1: b<c, d>;
            \\        a2: b<c, d>;
            \\        a3: b<c, d>;
            \\        a4: b<c, d>;
            \\        a5: b<c, d>;
            \\        a6: b<c, d>;
            \\    } => {
            \\        a();
            \\    },
            \\);
            \\
            ,
        },
        .{
            .source = "const o5001 = {\n" ++
                "    a: (a: b): { a0: b<c, d>; a1: b<c, d>; a2: b<c, d>; a3: b<c, d>; a4: " ++
                "b<c, d>; a5: b<c, d>; a6: b<c, d>; a7: b<c, d>; a8: b<c, d>; a9: b<c, " ++
                "d>; a10: b<c, d>; a11: b<c, d>; a12: b<c, d>; a13: b<c, d>; a14: b<c, " ++
                "d>; a15: b<c, d>; a16: b<c, d>; a17: b<c, d>; a18: b<c, d>; a19: b<c, " ++
                "d>; a20: b<c, d>; a21: b<c, d>; a22: b<c, d>; a23: b<c, d>; a24: b<c, " ++
                "d>; a25: b<c, d>; a26: b<c, d>; a27: b<c, d>; a28: b<c, d>; a29: b<c, d> " ++
                "} => {\n" ++
                "        a();\n" ++
                "    },\n" ++
                "};\n",
            .wanted =
            \\const o5001 = {
            \\    a: (
            \\        a: b,
            \\    ): {
            \\        a0: b<c, d>;
            \\        a1: b<c, d>;
            \\        a2: b<c, d>;
            \\        a3: b<c, d>;
            \\        a4: b<c, d>;
            \\        a5: b<c, d>;
            \\        a6: b<c, d>;
            \\        a7: b<c, d>;
            \\        a8: b<c, d>;
            \\        a9: b<c, d>;
            \\        a10: b<c, d>;
            \\        a11: b<c, d>;
            \\        a12: b<c, d>;
            \\        a13: b<c, d>;
            \\        a14: b<c, d>;
            \\        a15: b<c, d>;
            \\        a16: b<c, d>;
            \\        a17: b<c, d>;
            \\        a18: b<c, d>;
            \\        a19: b<c, d>;
            \\        a20: b<c, d>;
            \\        a21: b<c, d>;
            \\        a22: b<c, d>;
            \\        a23: b<c, d>;
            \\        a24: b<c, d>;
            \\        a25: b<c, d>;
            \\        a26: b<c, d>;
            \\        a27: b<c, d>;
            \\        a28: b<c, d>;
            \\        a29: b<c, d>;
            \\    } => {
            \\        a();
            \\    },
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a function that is an argument breaks its header where biome does" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x156(function (): Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x156(function ():
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x159(function (): Promise<Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c>> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x159(function (): Promise<
            \\    Aaaaaaaaaaaa<b, c> | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c>
            \\> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x162(function (): { aaaaa0: b; aaaaa1: b; aaaaa2: b; aaaaa3: b; " ++
                "aaaaa4: b; aaaaa5: b; aaaaa6: b } {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x162(function (): {
            \\    aaaaa0: b;
            \\    aaaaa1: b;
            \\    aaaaa2: b;
            \\    aaaaa3: b;
            \\    aaaaa4: b;
            \\    aaaaa5: b;
            \\    aaaaa6: b;
            \\} {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x168(function (): [Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, Cccccccccccc] {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x168(function (): [
            \\    Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    Cccccccccccc,
            \\] {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x179(function foo(): (Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c>)[] {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x179(function foo(): (
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c>
            \\)[] {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x182(function (a: b): Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x182(function (
            \\    a: b,
            \\): Aaaaaaaaaaaa<b, c> | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x204(a, function (): Promise<Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x204(a, function (): Promise<
            \\    Aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    Bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x208(function (): Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "}, 1);\n",
            .wanted =
            \\x208(function ():
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> {
            \\    a();
            \\}, 1);
            \\
            ,
        },
        .{
            .source = "new X258(function (): () => Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\new X258(function (): () =>
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x300(async function* (): Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x300(async function* ():
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "function x245(): () => Aaaaaaaaaaaa<b, c> | " ++
                "Bbbbbbbbbbbbbbbbbbbbbbbb<b, c> | Cccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "}\n",
            .wanted =
            \\function x245(): () =>
            \\    | Aaaaaaaaaaaa<b, c>
            \\    | Bbbbbbbbbbbbbbbbbbbbbbbb<b, c>
            \\    | Cccccccccccccccccc<b, c> {
            \\    a();
            \\}
            \\
            ,
        },
        .{
            .source = "x2(function (aaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb = 1, cccccccccccccccccccc) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x2(function (
            \\    aaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb = 1,
            \\    cccccccccccccccccccc,
            \\) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x12(function (aaaaaaaaaaaaaaaaaaaaaaaa): { a: " ++
                "aaaaaaaaaaaaaaaaaaaaaaaa; b: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb } {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x12(function (aaaaaaaaaaaaaaaaaaaaaaaa): {
            \\    a: aaaaaaaaaaaaaaaaaaaaaaaa;
            \\    b: bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb;
            \\} {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x89('some string that is rather long', aaaaaaaa, function " ++
                "foo<aaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, " ++
                "cccccccccccccccccccc>(a, b) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x89("some string that is rather long", aaaaaaaa, function foo<
            \\    aaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    cccccccccccccccccccc,
            \\>(a, b) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x315(() => {\n" ++
                "    y(function (aaaaaaaaaaaaaaaaaaaaaaaa: b, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c): cccccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "});\n" ++
                "});\n",
            .wanted =
            \\x315(() => {
            \\    y(function (
            \\        aaaaaaaaaaaaaaaaaaaaaaaa: b,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c,
            \\    ): cccccccccccccccccccc<b, c> {
            \\        a();
            \\    });
            \\});
            \\
            ,
        },
        .{
            .source = "a238.b.c(function* (aaaaaaaaaaaaaaaaaaaaaaaa = 1, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb = 2, cccccccccccccccccccc = 3) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\a238.b.c(function* (
            \\    aaaaaaaaaaaaaaaaaaaaaaaa = 1,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb = 2,
            \\    cccccccccccccccccccc = 3,
            \\) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x566(function (aaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ...cccccccccccccccccccc1 /* c */) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x566(function (
            \\    aaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ...cccccccccccccccccccc1 /* c */
            \\) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "const c450 = a ? x(function " ++
                "foo<aaaaaaaaaaaaaaaaaaaaaaaa>(bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c, " ++
                "cccccccccccccccccccc: d) {\n" ++
                "    a();\n" ++
                "}) : 1;\n",
            .wanted =
            \\const c450 = a
            \\    ? x(function foo<aaaaaaaaaaaaaaaaaaaaaaaa>(
            \\          bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c,
            \\          cccccccccccccccccccc: d,
            \\      ) {
            \\          a();
            \\      })
            \\    : 1;
            \\
            ,
        },
        .{
            .source = "x115(function (aaaaaaaaaaaaaaaaaaaaaaaa: b, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c): cccccccccccccccccccc<b, c> {\n" ++
                "    a();\n" ++
                "}, 100);\n",
            .wanted =
            \\x115(function (
            \\    aaaaaaaaaaaaaaaaaaaaaaaa: b,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb: c,
            \\): cccccccccccccccccccc<b, c> {
            \\    a();
            \\}, 100);
            \\
            ,
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x(function (a = 1, bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {}, " ++
                "ccccccccccccccccccccccccccccc = []) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\x(function (
            \\    a = 1,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {},
            \\    ccccccccccccccccccccccccccccc = [],
            \\) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "a.b(function (a = 1, bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {}, " ++
                "ccccccccccccccccccccccccccccc = []) {\n" ++
                "    a();\n" ++
                "}).c(function (a = 1, bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {}, " ++
                "ccccccccccccccccccccccccccccc = []) {\n" ++
                "    a();\n" ++
                "}).d();\n",
            .wanted =
            \\a.b(function (
            \\    a = 1,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {},
            \\    ccccccccccccccccccccccccccccc = [],
            \\) {
            \\    a();
            \\})
            \\    .c(function (
            \\        a = 1,
            \\        bbbbbbbbbbbbbbbbbbbbbbbbbbbbb = {},
            \\        ccccccccccccccccccccccccccccc = [],
            \\    ) {
            \\        a();
            \\    })
            \\    .d();
            \\
            ,
        },
        .{
            .source = "() => ({}).a(function " ++
                "(...aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
                "aaaa) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\() =>
            \\    ({}).a(function (
            \\        ...aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
            \\    ) {
            \\        a();
            \\    });
            \\
            ,
        },
        .{
            .source = "(function () {}).a(function ({ aaaaaaaaaaaaaaaaaaaaaaaaaa, " ++
                "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, ccccccccccccc }) {\n" ++
                "    a();\n" ++
                "});\n",
            .wanted =
            \\(function () {}).a(function ({
            \\    aaaaaaaaaaaaaaaaaaaaaaaaaa,
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccc,
            \\}) {
            \\    a();
            \\});
            \\
            ,
        },
        .{
            .source = "x(function (a, // c\n b) {\n    a();\n}, 1);\n",
            .wanted = "x(function (\n    a, // c\n    b,\n) {\n    a();\n}, 1);\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the block behind an object that a function returns closes its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const x227 = function (): { aaaaa0: b; aaaaa1: b; aaaaa2: b; " ++
                "aaaaa3: b; aaaaa4: b; aaaaa5: b; aaaaa6: b } {\n" ++
                "    a();\n" ++
                "};\n",
            .wanted =
            \\const x227 = function (): {
            \\    aaaaa0: b;
            \\    aaaaa1: b;
            \\    aaaaa2: b;
            \\    aaaaa3: b;
            \\    aaaaa4: b;
            \\    aaaaa5: b;
            \\    aaaaa6: b;
            \\} {
            \\    a();
            \\};
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the decorators of a class member share one line or take one each" {
    const cases_typescript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A288 {\n    @Input()\n    @Required() name: string;\n}\n",
            .wanted = "class A288 {\n    @Input()\n    @Required()\n    name: string;\n}\n",
        },
        .{
            .source = "class A289 {\n    @Input() @Required()\n    other: string;\n}\n",
            .wanted = "class A289 {\n    @Input()\n    @Required()\n    other: string;\n}\n",
        },
        .{
            .source = "class A14 {\n    x = 1;\n    @A()\n    @B() name: string;\n    z = 1;\n}\n",
            .wanted =
            \\class A14 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A32 {
            \\    x = 1;
            \\    @A() @B()
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A32 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A19 {
            \\    x = 1;
            \\    @A()
            \\    @B() get a() { return 1; }
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A19 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    get a() {
            \\        return 1;
            \\    }
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source = "class A67 {\n    x = 1;\n    @A()\n    [a] = 1;\n    z = 1;\n}\n",
            .wanted = "class A67 {\n    x = 1;\n    @A()\n    [a] = 1;\n    z = 1;\n}\n",
        },
        .{
            .source = "class A74 {\n    x = 1;\n    @A @B\n    name: string;\n    z = 1;\n}\n",
            .wanted = "class A74 {\n    x = 1;\n    @A\n    @B\n    name: string;\n    z = 1;\n}\n",
        },
        .{
            .source =
            \\class A76 {
            \\    x = 1;
            \\    @A({
            \\        a: 1,
            \\    }) name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A76 {
            \\    x = 1;
            \\    @A({
            \\        a: 1,
            \\    })
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A79 {
            \\    x = 1;
            \\    @A({
            \\        a: 1,
            \\    }) @B() go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A79 {
            \\    x = 1;
            \\    @A({
            \\        a: 1,
            \\    })
            \\    @B()
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A184 {
            \\    @A({ a: 1 })
            \\    @B({ b: 2 }) name: string;
            \\
            \\    @A({ a: 1 })
            \\    @B({ b: 2 }) other: string;
            \\}
            \\
            ,
            .wanted =
            \\class A184 {
            \\    @A({ a: 1 })
            \\    @B({ b: 2 })
            \\    name: string;
            \\
            \\    @A({ a: 1 })
            \\    @B({ b: 2 })
            \\    other: string;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A86 {
            \\    x = 1;
            \\    @a.b.C() @d.e
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A86 {
            \\    x = 1;
            \\    @a.b.C()
            \\    @d.e
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source = "class A90 {\n    x = 1;\n    @A<b>() @c\n    name: string;\n    z = 1;\n}\n",
            .wanted =
            \\class A90 {
            \\    x = 1;
            \\    @A<b>()
            \\    @c
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A82 {
            \\    x = 1;
            \\    @A()
            \\
            \\    @B()
            \\
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A82 {
            \\    x = 1;
            \\    @A()
            \\
            \\    @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A85 {
            \\    x = 1;
            \\    @A() @B()
            \\
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A85 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A92 {
            \\    x = 1;
            \\    @A() /* c */ @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A92 {
            \\    x = 1;
            \\    @A() /* c */
            \\    @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A96 {
            \\    x = 1;
            \\    @A() @B() // c
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A96 {
            \\    x = 1;
            \\    @A()
            \\    @B() // c
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A99 {
            \\    x = 1;
            \\    @A() @B()
            \\    // c
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A99 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    // c
            \\    go(a: b): void {}
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A102 {
            \\    x = 1;
            \\    @A() @B()
            \\    /* c */ name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A102 {
            \\    x = 1;
            \\    @A()
            \\    @B()
            \\    /* c */ name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A118 {
            \\    x = 1;
            \\    @A()
            \\    /* c */ @B() name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A118 {
            \\    x = 1;
            \\    @A()
            \\    /* c */ @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A122 {
            \\    x = 1;
            \\    @A() @B() /* c */
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A122 {
            \\    x = 1;
            \\    @A()
            \\    @B() /* c */
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\class A124 {
            \\    x = 1;
            \\    @A()
            \\    // c
            \\    @B() name: string;
            \\    z = 1;
            \\}
            \\
            ,
            .wanted =
            \\class A124 {
            \\    x = 1;
            \\    @A()
            \\    // c
            \\    @B()
            \\    name: string;
            \\    z = 1;
            \\}
            \\
            ,
        },
        .{
            .source = "const x141 = class {\n    @A()\n    @B() name: string;\n};\n",
            .wanted = "const x141 = class {\n    @A()\n    @B()\n    name: string;\n};\n",
        },
        .{
            .source =
            \\class A {
            \\    @Input({ a: 1 }) name: string;
            \\    @Input()
            \\    @Other({ a: 1, b: 2 }) set x(a: b) {}
            \\    @A(() => {
            \\        a();
            \\    }) @B() n() {}
            \\    @a.b<d>({ e: f }) g;
            \\}
            \\
            ,
            .wanted =
            \\class A {
            \\    @Input({ a: 1 }) name: string;
            \\    @Input()
            \\    @Other({ a: 1, b: 2 })
            \\    set x(a: b) {}
            \\    @A(() => {
            \\        a();
            \\    })
            \\    @B()
            \\    n() {}
            \\    @a.b<d>({ e: f }) g;
            \\}
            \\
            ,
        },
        .{
            .source =
            \\@A()
            \\
            \\@B()
            \\
            \\class X {}
            \\
            \\@A()
            \\
            \\@B()
            \\
            \\export class Y {}
            \\
            ,
            .wanted = "@A()\n@B()\nclass X {}\n\n@A()\n\n@B()\nexport class Y {}\n",
        },
    };

    for (cases_typescript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }

    const cases_javascript = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A190 {\n    @A()\n\n    @B()\n\n    name = 1;\n}\n",
            .wanted = "class A190 {\n    @A()\n\n    @B()\n    name = 1;\n}\n",
        },
    };

    for (cases_javascript) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_javascript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a union in a list of types breaks when no list around it fits its line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A11 = X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>;\n",
            .wanted =
            \\type A11 = X<
            \\    [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]
            \\>;
            \\
            ,
        },
        .{
            .source = "type A13 = X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>;\n",
            .wanted = "type A13 = X<\n" ++
                "    [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]\n" ++
                ">;\n",
        },
        .{
            .source = "type A14 = X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>;\n",
            .wanted =
            \\type A14 = X<
            \\    [
            \\        k:
            \\            | Aaaaaaaaaa
            \\            | Bbbbbbbbbbbbbbbb
            \\            | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD,
            \\    ]
            \\>;
            \\
            ,
        },
        .{
            .source = "interface I786 {\n" ++
                "    a: X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD], Y>;\n" ++
                "}\n",
            .wanted = "interface I786 {\n" ++
                "    a: X<\n" ++
                "        [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD],\n" ++
                "        Y\n" ++
                "    >;\n" ++
                "}\n",
        },
        .{
            .source = "interface I1048 {\n" ++
                "    a: X<Y, [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>;\n" ++
                "}\n",
            .wanted = "interface I1048 {\n" ++
                "    a: X<\n" ++
                "        Y,\n" ++
                "        [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]\n" ++
                "    >;\n" ++
                "}\n",
        },
        .{
            .source = "type A39 = X<Y<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>>;\n",
            .wanted = "type A39 = X<\n" ++
                "    Y<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>\n" ++
                ">;\n",
        },
        .{
            .source = "function f1504(): X<Y<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>> {}\n",
            .wanted = "function f1504(): X<\n" ++
                "    Y<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>\n" ++
                "> {}\n",
        },
        .{
            .source = "interface I809 {\n" ++
                "    a: [[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDD]];\n" ++
                "}\n",
            .wanted = "interface I809 {\n" ++
                "    a: [\n" ++
                "        [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDD],\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "type A116 = [[[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]]];\n",
            .wanted = "type A116 = [\n" ++
                "    [[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]],\n" ++
                "];\n",
        },
        .{
            .source = "interface I861 {\n" ++
                "    a: [X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDD]>];\n" ++
                "}\n",
            .wanted = "interface I861 {\n" ++
                "    a: [\n" ++
                "        X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDD]>,\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "interface I892 {\n" ++
                "    a: [Z, X<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDD], Y>];\n" ++
                "}\n",
            .wanted = "interface I892 {\n" ++
                "    a: [\n" ++
                "        Z,\n" ++
                "        X<\n" ++
                "            [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDD],\n" ++
                "            Y\n" ++
                "        >,\n" ++
                "    ];\n" ++
                "}\n",
        },
        .{
            .source = "interface I923 {\n" ++
                "    a: Xxxx | B<[k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDD, c: d], E>;\n" ++
                "}\n",
            .wanted =
            \\interface I923 {
            \\    a:
            \\        | Xxxx
            \\        | B<
            \\              [
            \\                  k:
            \\                      | Aaaaaaaaaa
            \\                      | Bbbbbbbbbbbbbbbb
            \\                      | CcccccccccccccDDDDDDDDDDDDDDDDDDDDD,
            \\                  c: d,
            \\              ],
            \\              E
            \\          >;
            \\}
            \\
            ,
        },
        .{
            .source = "interface I1282 {\n" ++
                "    a: X<Y<Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD>>;\n" ++
                "}\n",
            .wanted =
            \\interface I1282 {
            \\    a: X<
            \\        Y<
            \\            | Aaaaaaaaaa
            \\            | Bbbbbbbbbbbbbbbb
            \\            | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\        >
            \\    >;
            \\}
            \\
            ,
        },
        .{
            .source = "type A455 = X<(k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD) => e>;\n",
            .wanted = "type A455 = X<\n" ++
                "    (k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD) => e\n" ++
                ">;\n",
        },
        .{
            .source = "type A460 = X<(k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD) => e>;\n",
            .wanted =
            \\type A460 = X<
            \\    (
            \\        k:
            \\            | Aaaaaaaaaa
            \\            | Bbbbbbbbbbbbbbbb
            \\            | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD,
            \\    ) => e
            \\>;
            \\
            ,
        },
        .{
            .source = "interface I953 {\n" ++
                "    a: X<(k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD, c: d) => e, E>;\n" ++
                "}\n",
            .wanted =
            \\interface I953 {
            \\    a: X<
            \\        (
            \\            k:
            \\                | Aaaaaaaaaa
            \\                | Bbbbbbbbbbbbbbbb
            \\                | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD,
            \\            c: d,
            \\        ) => e,
            \\        E
            \\    >;
            \\}
            \\
            ,
        },
        .{
            .source = "interface I1233 {\n" ++
                "    a: X<(k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD) => e, E>;\n" ++
                "}\n",
            .wanted =
            \\interface I1233 {
            \\    a: X<
            \\        (
            \\            k:
            \\                | Aaaaaaaaaa
            \\                | Bbbbbbbbbbbbbbbb
            \\                | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDD,
            \\        ) => e,
            \\        E
            \\    >;
            \\}
            \\
            ,
        },
        .{
            .source = "interface I1440 {\n" ++
                "    a: X<(k: [k: Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDD]) => e>;\n" ++
                "}\n",
            .wanted =
            \\interface I1440 {
            \\    a: X<
            \\        (
            \\            k: [
            \\                k:
            \\                    | Aaaaaaaaaa
            \\                    | Bbbbbbbbbbbbbbbb
            \\                    | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDD,
            \\            ],
            \\        ) => e
            \\    >;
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

test "the type of a rest member of a tuple takes parentheses" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source =
            \\type A = [...A | B];
            \\type B = [...A & B];
            \\type C = [...() => void];
            \\type D = [...keyof A];
            \\
            ,
            .wanted =
            \\type A = [...(A | B)];
            \\type B = [...(A & B)];
            \\type C = [...(() => void)];
            \\type D = [...(keyof A)];
            \\
            ,
        },
        .{
            .source =
            \\type A = [...A extends b ? c : d];
            \\type B = [...new () => void];
            \\type C = [...a: A | B];
            \\
            ,
            .wanted =
            \\type A = [...(A extends b ? c : d)];
            \\type B = [...(new () => void)];
            \\type C = [...a: A | B];
            \\
            ,
        },
        .{
            .source =
            \\type A = [...| A | B];
            \\type B = [.../* c */ A | B];
            \\type C = [...A | B /* c */];
            \\type D = [...readonly A[]];
            \\
            ,
            .wanted =
            \\type A = [...(A | B)];
            \\type B = [.../* c */ (A | B)];
            \\type C = [...(A | B) /* c */];
            \\type D = [...(readonly A[])];
            \\
            ,
        },
        .{
            .source = "type A = [...A // c\n| B];\n",
            .wanted = "type A = [\n    ...(\n        | A // c\n        | B\n    ),\n];\n",
        },
        .{
            .source =
            \\type A = X extends [...infer U] ? U : never;
            \\type B = [...{ a: b } | null, ...A[]];
            \\
            ,
            .wanted =
            \\type A = X extends [...infer U] ? U : never;
            \\type B = [...({ a: b } | null), ...A[]];
            \\
            ,
        },
        .{
            .source = "type A = [...A | B | {\n a: b }];\n",
            .wanted =
            \\type A = [
            \\    ...(
            \\        | A
            \\        | B
            \\        | {
            \\              a: b;
            \\          }
            \\    ),
            \\];
            \\
            ,
        },
        .{
            .source = "type A12 = [...Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD];\n",
            .wanted =
            \\type A12 = [
            \\    ...(
            \\        | Aaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbb
            \\        | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    ),
            \\];
            \\
            ,
        },
        .{
            .source = "type A42 = [...Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD, a];\n",
            .wanted =
            \\type A42 = [
            \\    ...(
            \\        | Aaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbb
            \\        | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    ),
            \\    a,
            \\];
            \\
            ,
        },
        .{
            .source = "function f1606(a: [a, ...Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]) {}\n",
            .wanted =
            \\function f1606(
            \\    a: [
            \\        a,
            \\        ...(
            \\            | Aaaaaaaaaa
            \\            | Bbbbbbbbbbbbbbbb
            \\            | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\        ),
            \\    ],
            \\) {}
            \\
            ,
        },
        .{
            .source = "type A124 = [...(Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD)];\n",
            .wanted =
            \\type A124 = [
            \\    ...(
            \\        | Aaaaaaaaaa
            \\        | Bbbbbbbbbbbbbbbb
            \\        | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    ),
            \\];
            \\
            ,
        },
        .{
            .source = "type A95 = X<[...Aaaaaaaaaa | Bbbbbbbbbbbbbbbb | " ++
                "CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD]>;\n",
            .wanted =
            \\type A95 = X<
            \\    [
            \\        ...(
            \\            | Aaaaaaaaaa
            \\            | Bbbbbbbbbbbbbbbb
            \\            | CcccccccccccccDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\        ),
            \\    ]
            \\>;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}
