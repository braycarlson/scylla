const std = @import("std");
const expect_tsx = @import("typescript_test.zig").expect_formatted_tsx;
const expect_typescript = @import("typescript_test.zig").expect_formatted;

test "a keyword keeps its space where the source has none" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "async () => { await(await b); }\n",
            .wanted = "async () => {\n    await await b;\n};\n",
        },
        .{ .source = "new(new Foo())();\n", .wanted = "new new Foo()();\n" },
        .{ .source = "x = typeof(typeof a);\n", .wanted = "x = typeof typeof a;\n" },
        .{ .source = "x = void(void a);\n", .wanted = "x = void void a;\n" },
        .{ .source = "x = typeof(a);\n", .wanted = "x = typeof a;\n" },
        .{ .source = "delete(a.b);\n", .wanted = "delete a.b;\n" },
        .{ .source = "delete(await a);\n", .wanted = "delete (await a);\n" },
        .{ .source = "x = a in(await b);\n", .wanted = "x = a in (await b);\n" },
        .{ .source = "x = a instanceof(new B);\n", .wanted = "x = a instanceof new B();\n" },
        .{ .source = "x = (a)in b;\n", .wanted = "x = a in b;\n" },
        .{ .source = "x = (await a)in(b);\n", .wanted = "x = (await a) in b;\n" },
        .{ .source = "x = typeof!a;\n", .wanted = "x = typeof !a;\n" },
        .{ .source = "x = void-a;\n", .wanted = "x = void -a;\n" },
        .{ .source = "x = typeof+a;\n", .wanted = "x = typeof +a;\n" },
        .{ .source = "x = typeof++a;\n", .wanted = "x = typeof ++a;\n" },
        .{ .source = "x = typeof~a;\n", .wanted = "x = typeof ~a;\n" },
        .{ .source = "x = b as-1;\n", .wanted = "x = b as -1;\n" },
        .{ .source = "x = b as\"c\";\n", .wanted = "x = b as \"c\";\n" },
        .{ .source = "x = b as[a];\n", .wanted = "x = b as [a];\n" },
        .{ .source = "x = b as{ a: 1 };\n", .wanted = "x = b as { a: 1 };\n" },
        .{ .source = "x = a!as any;\n", .wanted = "x = a! as any;\n" },
        .{ .source = "x = (a)as any;\n", .wanted = "x = a as any;\n" },
        .{ .source = "x = [a]as any;\n", .wanted = "x = [a] as any;\n" },
        .{ .source = "x = f(a)as any;\n", .wanted = "x = f(a) as any;\n" },
        .{ .source = "x = a`b`as any;\n", .wanted = "x = a`b` as any;\n" },
        .{ .source = "x = \"a\"as any;\n", .wanted = "x = \"a\" as any;\n" },
        .{ .source = "x = {a}satisfies B;\n", .wanted = "x = { a } satisfies B;\n" },
        .{ .source = "async () => { await!a; }\n", .wanted = "async () => {\n    await !a;\n};\n" },
        .{ .source = "async () => { await-a; }\n", .wanted = "async () => {\n    await -a;\n};\n" },
        .{
            .source = "async () => { await[a]; }\n",
            .wanted = "async () => {\n    await [a];\n};\n",
        },
        .{ .source = "async () => { await(a); }\n", .wanted = "async () => {\n    await a;\n};\n" },
        .{
            .source = "async () => { await<T>a; }\n",
            .wanted = "async () => {\n    await (<T>a);\n};\n",
        },
        .{
            .source = "async () => { for await(const a of b) c; }\n",
            .wanted = "async () => {\n    for await (const a of b) c;\n};\n",
        },
        .{
            .source = "function* f() { yield!a; }\n",
            .wanted = "function* f() {\n    yield !a;\n}\n",
        },
        .{
            .source = "function* f() { yield-a; }\n",
            .wanted = "function* f() {\n    yield -a;\n}\n",
        },
        .{
            .source = "function* f() { yield[a]; }\n",
            .wanted = "function* f() {\n    yield [a];\n}\n",
        },
        .{
            .source = "function* f() { yield(await_); }\n",
            .wanted = "function* f() {\n    yield await_;\n}\n",
        },
        .{
            .source = "function f() { return!a; }\n",
            .wanted = "function f() {\n    return !a;\n}\n",
        },
        .{
            .source = "function f() { return-a; }\n",
            .wanted = "function f() {\n    return -a;\n}\n",
        },
        .{
            .source = "function f() { return<T>a; }\n",
            .wanted = "function f() {\n    return <T>a;\n}\n",
        },
        .{
            .source = "function f() { return[a]; }\n",
            .wanted = "function f() {\n    return [a];\n}\n",
        },
        .{
            .source = "function f() { return(a); }\n",
            .wanted = "function f() {\n    return a;\n}\n",
        },
        .{
            .source = "function f() { return\"a\"; }\n",
            .wanted = "function f() {\n    return \"a\";\n}\n",
        },
        .{
            .source = "function f() { return/a/; }\n",
            .wanted = "function f() {\n    return /a/;\n}\n",
        },
        .{
            .source = "function f() { throw!a; }\n",
            .wanted = "function f() {\n    throw !a;\n}\n",
        },
        .{
            .source = "switch (a) { case!b: case-1: case\"c\": case[d]: case(e): case<T>f: " ++
                "g; }\n",
            .wanted =
            \\switch (a) {
            \\    case !b:
            \\    case -1:
            \\    case "c":
            \\    case [d]:
            \\    case e:
            \\    case <T>f:
            \\        g;
            \\}
            \\
            ,
        },
        .{ .source = "for (const a of!b) c;\n", .wanted = "for (const a of !b) c;\n" },
        .{ .source = "for (const a of[b]) c;\n", .wanted = "for (const a of [b]) c;\n" },
        .{ .source = "for (const a of(b)) c;\n", .wanted = "for (const a of b) c;\n" },
        .{ .source = "for (const a of\"b\") c;\n", .wanted = "for (const a of \"b\") c;\n" },
        .{ .source = "for (const a in!b) c;\n", .wanted = "for (const a in !b) c;\n" },
        .{
            .source = "x = a ? async<T>(b: T): c => d : e;\n",
            .wanted = "x = a ? async <T>(b: T): c => d : e;\n",
        },
        .{ .source = "x = async<T>(b: T) => d;\n", .wanted = "x = async <T>(b: T) => d;\n" },
        .{
            .source = "x = class<T>extends A<T> {};\n",
            .wanted = "x = class<T> extends A<T> {};\n",
        },
        .{ .source = "class A<T>extends B<T> {}\n", .wanted = "class A<T> extends B<T> {}\n" },
        .{
            .source = "class A<T>implements B<T> {}\n",
            .wanted = "class A<T> implements B<T> {}\n",
        },
        .{
            .source = "class A extends B<T>implements C<T> {}\n",
            .wanted = "class A extends B<T> implements C<T> {}\n",
        },
        .{ .source = "class A extends(b) {}\n", .wanted = "class A extends b {}\n" },
        .{
            .source = "interface A<T>extends B<T> {}\n",
            .wanted = "interface A<T> extends B<T> {}\n",
        },
        .{ .source = "export default!a;\n", .wanted = "export default !a;\n" },
        .{ .source = "export default-a;\n", .wanted = "export default -a;\n" },
        .{ .source = "export default(a);\n", .wanted = "export default a;\n" },
        .{ .source = "export default[a];\n", .wanted = "export default [a];\n" },
        .{
            .source = "export default<T>(a: T) => b;\n",
            .wanted = "export default <T>(a: T) => b;\n",
        },
        .{ .source = "export default\"a\";\n", .wanted = "export default \"a\";\n" },
        .{ .source = "export*from\"a\";\n", .wanted = "export * from \"a\";\n" },
        .{ .source = "import{ a }from\"b\";\n", .wanted = "import { a } from \"b\";\n" },
        .{ .source = "import*as a from\"b\";\n", .wanted = "import * as a from \"b\";\n" },
        .{ .source = "import a,{ b }from\"b\";\n", .wanted = "import a, { b } from \"b\";\n" },
        .{ .source = "type A = keyof(B);\n", .wanted = "type A = keyof B;\n" },
        .{ .source = "type A = keyof{ a: 1 };\n", .wanted = "type A = keyof { a: 1 };\n" },
        .{ .source = "type A = readonly[a];\n", .wanted = "type A = readonly [a];\n" },
        .{
            .source = "type A = B<C>extends D<E>? F : G;\n",
            .wanted = "type A = B<C> extends D<E> ? F : G;\n",
        },
        .{
            .source = "type A = [a]extends[b]? c : d;\n",
            .wanted = "type A = [a] extends [b] ? c : d;\n",
        },
        .{
            .source = "type A = { [K in keyof T<U>as V]: W };\n",
            .wanted = "type A = { [K in keyof T<U> as V]: W };\n",
        },
        .{ .source = "type A = { [K in(B)]: W };\n", .wanted = "type A = { [K in B]: W };\n" },
        .{
            .source = "type A = typeof import(\"a\");\n",
            .wanted = "type A = typeof import(\"a\");\n",
        },
        .{
            .source = "type A = B extends(infer C)? C : D;\n",
            .wanted = "type A = B extends infer C ? C : D;\n",
        },
        .{ .source = "type A = unique symbol;\n", .wanted = "type A = unique symbol;\n" },
        .{
            .source = "let a = new(class implements B {})();\n",
            .wanted = "let a = new (class implements B {})();\n",
        },
        .{ .source = "let a = new(b.c);\n", .wanted = "let a = new b.c();\n" },
        .{ .source = "let a = new(b());\n", .wanted = "let a = new (b())();\n" },
        .{ .source = "let a = new(foo().bar)();\n", .wanted = "let a = new (foo().bar)();\n" },
        .{ .source = "x = a<(b);\n", .wanted = "x = a < b;\n" },
        .{ .source = "if (a) b; else(c);\n", .wanted = "if (a) b;\nelse c;\n" },
        .{ .source = "if (a) b; else!c;\n", .wanted = "if (a) b;\nelse !c;\n" },
        .{ .source = "if (a) b; else[c] = d;\n", .wanted = "if (a) b;\nelse [c] = d;\n" },
        .{ .source = "do(a); while(b)\n", .wanted = "do a;\nwhile (b);\n" },
        .{ .source = "do{ a }while(b)\n", .wanted = "do {\n    a;\n} while (b);\n" },
        .{
            .source = "if (a) { b }else{ c }\n",
            .wanted = "if (a) {\n    b;\n} else {\n    c;\n}\n",
        },
        .{
            .source = "if (a) { b }else if(c) d;\n",
            .wanted = "if (a) {\n    b;\n} else if (c) d;\n",
        },
        .{
            .source = "try{ a }catch{ b }finally{ c }\n",
            .wanted = "try {\n    a;\n} catch {\n    b;\n} finally {\n    c;\n}\n",
        },
        .{
            .source = "try{ a }catch(e) { b }\n",
            .wanted = "try {\n    a;\n} catch (e) {\n    b;\n}\n",
        },
        .{
            .source = "class A { static{ a } }\n",
            .wanted = "class A {\n    static {\n        a;\n    }\n}\n",
        },
        .{
            .source = "class A { static[a] = 1; }\n",
            .wanted = "class A {\n    static [a] = 1;\n}\n",
        },
        .{
            .source = "class A { static*a() {} }\n",
            .wanted = "class A {\n    static *a() {}\n}\n",
        },
        .{
            .source = "class A { static async*a() {} }\n",
            .wanted = "class A {\n    static async *a() {}\n}\n",
        },
        .{ .source = "class A { get[a]() {} }\n", .wanted = "class A {\n    get [a]() {}\n}\n" },
        .{
            .source = "class A { async[a]() {} }\n",
            .wanted = "class A {\n    async [a]() {}\n}\n",
        },
        .{ .source = "class A { async*a() {} }\n", .wanted = "class A {\n    async *a() {}\n}\n" },
        .{
            .source = "class A { private readonly a = async<T>(b: T) => c; }\n",
            .wanted = "class A {\n    private readonly a = async <T>(b: T) => c;\n}\n",
        },
        .{
            .source = "class A { static\"a\" = 1; }\n",
            .wanted = "class A {\n    static a = 1;\n}\n",
        },
        .{ .source = "x = { async*a() {} };\n", .wanted = "x = { async *a() {} };\n" },
        .{
            .source = "x = { get[a]() { return 1; } };\n",
            .wanted = "x = {\n    get [a]() {\n        return 1;\n    },\n};\n",
        },
        .{ .source = "x = { async\"a\"() {} };\n", .wanted = "x = { async a() {} };\n" },
        .{ .source = "function*f() {}\n", .wanted = "function* f() {}\n" },
        .{ .source = "x = function*() {};\n", .wanted = "x = function* () {};\n" },
        .{ .source = "x = function*f() {};\n", .wanted = "x = function* f() {};\n" },
        .{ .source = "x = async function*() {};\n", .wanted = "x = async function* () {};\n" },
        .{ .source = "var{ a } = b;\n", .wanted = "var { a } = b;\n" },
        .{ .source = "let[a] = b;\n", .wanted = "let [a] = b;\n" },
        .{ .source = "const{ a } = b;\n", .wanted = "const { a } = b;\n" },
        .{ .source = "var[a] = b;\n", .wanted = "var [a] = b;\n" },
        .{ .source = "x = a+ +b;\n", .wanted = "x = a + +b;\n" },
        .{ .source = "x = a- -b;\n", .wanted = "x = a - -b;\n" },
        .{ .source = "x = a+ ++b;\n", .wanted = "x = a + ++b;\n" },
        .{ .source = "x = a-(-b);\n", .wanted = "x = a - -b;\n" },
        .{ .source = "x = a+(+b);\n", .wanted = "x = a + +b;\n" },
        .{ .source = "x = a+(++b);\n", .wanted = "x = a + ++b;\n" },
        .{ .source = "x = a-(--b);\n", .wanted = "x = a - --b;\n" },
        .{ .source = "x = -(-b);\n", .wanted = "x = -(-b);\n" },
        .{ .source = "x = +(+b);\n", .wanted = "x = +(+b);\n" },
        .{ .source = "x = -(--b);\n", .wanted = "x = -(--b);\n" },
        .{ .source = "x = +(++b);\n", .wanted = "x = +(++b);\n" },
        .{ .source = "x = !(!b);\n", .wanted = "x = !!b;\n" },
        .{ .source = "x = a/(/b/);\n", .wanted = "x = a / /b/;\n" },
        .{ .source = "x = (a++)+b;\n", .wanted = "x = a++ + b;\n" },
        .{ .source = "x = (a--)-b;\n", .wanted = "x = a-- - b;\n" },
        .{ .source = "x = a--- b;\n", .wanted = "x = a-- - b;\n" },
        .{ .source = "x = a in{ b };\n", .wanted = "x = a in { b };\n" },
        .{ .source = "x = a in[b];\n", .wanted = "x = a in [b];\n" },
        .{ .source = "declare module\"a\" {}\n", .wanted = "declare module \"a\" {}\n" },
        .{ .source = "declare global{ }\n", .wanted = "declare global {}\n" },
        .{ .source = "enum A{ B }\n", .wanted = "enum A {\n    B,\n}\n" },
        .{ .source = "namespace A{ }\n", .wanted = "namespace A {}\n" },
        .{ .source = "let a: asserts;\n", .wanted = "let a: asserts;\n" },
        .{
            .source = "function f(a): asserts a is(b) {}\n",
            .wanted = "function f(a): asserts a is b {}\n",
        },
        .{ .source = "function f(a): a is[b] {}\n", .wanted = "function f(a): a is [b] {}\n" },
        .{
            .source = "abstract class A { abstract[a](): void; }\n",
            .wanted = "abstract class A {\n    abstract [a](): void;\n}\n",
        },
        .{ .source = "x = <T>(await a);\n", .wanted = "x = <T>await a;\n" },
        .{ .source = "x = (<T>a)in b;\n", .wanted = "x = <T>a in b;\n" },
        .{ .source = "x = async(a) => b;\n", .wanted = "x = async (a) => b;\n" },
        .{ .source = "x = async(a);\n", .wanted = "x = async(a);\n" },
        .{ .source = "debugger;a\n", .wanted = "debugger;\na;\n" },
        .{ .source = "label:for(;;) break label;\n", .wanted = "label: for (;;) break label;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a suffix or a prefix loses the spaces of the source" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "a !;\n", .wanted = "a!;\n" },
        .{ .source = "x = a ! . b;\n", .wanted = "x = a!.b;\n" },
        .{ .source = "x = a ! ! . b;\n", .wanted = "x = a!!.b;\n" },
        .{ .source = "x = a ! ?. b;\n", .wanted = "x = a!?.b;\n" },
        .{ .source = "x = a ! [b];\n", .wanted = "x = a![b];\n" },
        .{ .source = "x = a ! (b);\n", .wanted = "x = a!(b);\n" },
        .{ .source = "x = a ! <T> (b);\n", .wanted = "x = a!<T>(b);\n" },
        .{ .source = "x = a ! ++;\n", .wanted = "x = a!++;\n" },
        .{ .source = "x = a ++;\n", .wanted = "x = a++;\n" },
        .{ .source = "x = -- a;\n", .wanted = "x = --a;\n" },
        .{ .source = "x = a - - b;\n", .wanted = "x = a - -b;\n" },
        .{ .source = "x = a + + b;\n", .wanted = "x = a + +b;\n" },
        .{ .source = "x = a + ++ b;\n", .wanted = "x = a + ++b;\n" },
        .{ .source = "x = a - -- b;\n", .wanted = "x = a - --b;\n" },
        .{ .source = "x = a -- - b;\n", .wanted = "x = a-- - b;\n" },
        .{ .source = "x = a ++ + b;\n", .wanted = "x = a++ + b;\n" },
        .{ .source = "x = - (- b);\n", .wanted = "x = -(-b);\n" },
        .{ .source = "x = + - b;\n", .wanted = "x = +-b;\n" },
        .{ .source = "x = ! ! b;\n", .wanted = "x = !!b;\n" },
        .{ .source = "x = ~ ! b;\n", .wanted = "x = ~!b;\n" },
        .{ .source = "for (const a of ! b) c;\n", .wanted = "for (const a of !b) c;\n" },
        .{
            .source = "for (const a of /* c */ !b) c;\n",
            .wanted = "for (const a of /* c */ !b) c;\n",
        },
        .{
            .source = "async function f() { await ! b; }\n",
            .wanted = "async function f() {\n    await !b;\n}\n",
        },
        .{
            .source = "function* f() { yield ! b; }\n",
            .wanted = "function* f() {\n    yield !b;\n}\n",
        },
        .{ .source = "if (a) ! b;\n", .wanted = "if (a) !b;\n" },
        .{ .source = "while (a) ! b;\n", .wanted = "while (a) !b;\n" },
        .{ .source = "do ! b; while (c)\n", .wanted = "do !b;\nwhile (c);\n" },
        .{ .source = "if (a) b; else ! c;\n", .wanted = "if (a) b;\nelse !c;\n" },
        .{ .source = "x = typeof ! b;\n", .wanted = "x = typeof !b;\n" },
        .{ .source = "x = a in ! b;\n", .wanted = "x = a in (!b);\n" },
        .{ .source = "x = b instanceof ! c;\n", .wanted = "x = b instanceof (!c);\n" },
        .{ .source = "case_ = () => ! b;\n", .wanted = "case_ = () => !b;\n" },
        .{
            .source = "switch (a) { case ! b: ! c; }\n",
            .wanted = "switch (a) {\n    case !b:\n        !c;\n}\n",
        },
        .{ .source = "x = {} ! ;\n", .wanted = "x = {}!;\n" },
        .{ .source = "x = [] ! ;\n", .wanted = "x = []!;\n" },
        .{ .source = "x = (a) ! ;\n", .wanted = "x = a!;\n" },
        .{ .source = "x = this ! . b;\n", .wanted = "x = this!.b;\n" },
        .{ .source = "x = \"a\" ! . b;\n", .wanted = "x = \"a\"!.b;\n" },
        .{ .source = "x = 1 ! ;\n", .wanted = "x = 1!;\n" },
        .{ .source = "x = a ! as any;\n", .wanted = "x = a! as any;\n" },
        .{ .source = "class A { m ? () : void; }\n", .wanted = "class A {\n    m?(): void;\n}\n" },
        .{
            .source = "interface A { m ? () : void; }\n",
            .wanted = "interface A {\n    m?(): void;\n}\n",
        },
        .{
            .source = "interface A { m ? <T> () : void; }\n",
            .wanted = "interface A {\n    m?<T>(): void;\n}\n",
        },
        .{
            .source = "interface A { b ? : string; }\n",
            .wanted = "interface A {\n    b?: string;\n}\n",
        },
        .{ .source = "class A { b ! : string; }\n", .wanted = "class A {\n    b!: string;\n}\n" },
        .{ .source = "let b ! : string;\n", .wanted = "let b!: string;\n" },
        .{
            .source = "type A = { - readonly [K in keyof X] - ? : T };\n",
            .wanted = "type A = { -readonly [K in keyof X]-?: T };\n",
        },
        .{
            .source = "type A = { + readonly [K in keyof X] + ? : T };\n",
            .wanted = "type A = { +readonly [K in keyof X]+?: T };\n",
        },
        .{
            .source = "type A = [ (B) ? , C ? , ... D ];\n",
            .wanted = "type A = [B?, C?, ...D];\n",
        },
        .{ .source = "class A extends (b.c) <D> {}\n", .wanted = "class A extends b.c<D> {}\n" },
        .{ .source = "x = a <T> `b`;\n", .wanted = "x = a<T>`b`;\n" },
        .{ .source = "x = a.as <T> (b);\n", .wanted = "x = a.as<T>(b);\n" },
        .{ .source = "x = a.in <T> (b);\n", .wanted = "x = a.in<T>(b);\n" },
        .{ .source = "x = a.of <T> (b);\n", .wanted = "x = a.of<T>(b);\n" },
        .{ .source = "x = new A <T> (b);\n", .wanted = "x = new A<T>(b);\n" },
        .{ .source = "x = (a) <T> (b);\n", .wanted = "x = a<T>(b);\n" },
        .{ .source = "x = a [b] <T> (c);\n", .wanted = "x = a[b]<T>(c);\n" },
        .{ .source = "x = a < b;\n", .wanted = "x = a < b;\n" },
        .{ .source = "x = (a) < b;\n", .wanted = "x = a < b;\n" },
        .{ .source = "x = a ! < b;\n", .wanted = "x = a! < b;\n" },
        .{ .source = "x = a [b] < c;\n", .wanted = "x = a[b] < c;\n" },
        .{ .source = "x = a . b ` c `;\n", .wanted = "x = a.b` c `;\n" },
        .{ .source = "x = a ! ` c `;\n", .wanted = "x = a!` c `;\n" },
        .{ .source = "x = a ? (b) : c;\n", .wanted = "x = a ? b : c;\n" },
        .{
            .source = "class A { x = a ? (b) : c; }\n",
            .wanted = "class A {\n    x = a ? b : c;\n}\n",
        },
        .{
            .source = "class A { x = a ? <T>(b) => c : d; }\n",
            .wanted = "class A {\n    x = a ? <T>(b) => c : d;\n}\n",
        },
        .{ .source = "type A = B [ \"c\" ] [ ];\n", .wanted = "type A = B[\"c\"][];\n" },
        .{ .source = "x = a /  /b/;\n", .wanted = "x = a / /b/;\n" },
        .{ .source = "x = <T> a;\n", .wanted = "x = <T>a;\n" },
        .{ .source = "x = async <T> (a: T) => a;\n", .wanted = "x = async <T>(a: T) => a;\n" },
        .{ .source = "x = function <T> (a: T) {};\n", .wanted = "x = function <T>(a: T) {};\n" },
        .{ .source = "type A = typeof a <T>;\n", .wanted = "type A = typeof a<T>;\n" },
        .{
            .source = "type A = import (\"a\") . B <T>;\n",
            .wanted = "type A = import(\"a\").B<T>;\n",
        },
        .{ .source = "f ( ... a );\n", .wanted = "f(...a);\n" },
        .{ .source = "const { ... a } = b;\n", .wanted = "const { ...a } = b;\n" },
        .{ .source = "x = [ ... a ];\n", .wanted = "x = [...a];\n" },
        .{ .source = "@ a class A {}\n", .wanted = "@a\nclass A {}\n" },
        .{ .source = "@ a . b ( c ) class A {}\n", .wanted = "@a.b(c)\nclass A {}\n" },
        .{ .source = "label : for (;;) {}\n", .wanted = "label: for (;;) {}\n" },
        .{ .source = "x = a ?. ( b );\n", .wanted = "x = a?.(b);\n" },
        .{ .source = "x = a ?. [ b ];\n", .wanted = "x = a?.[b];\n" },
        .{ .source = "x = a ?. b;\n", .wanted = "x = a?.b;\n" },
        .{ .source = "x = import . meta;\n", .wanted = "x = import.meta;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a keyword keeps its space before an element" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "function f() { return<X />; }\n",
            .wanted = "function f() {\n    return <X />;\n}\n",
        },
        .{
            .source = "function f() { return<X>a</X>; }\n",
            .wanted = "function f() {\n    return <X>a</X>;\n}\n",
        },
        .{
            .source = "function f() { return(<X />); }\n",
            .wanted = "function f() {\n    return <X />;\n}\n",
        },
        .{ .source = "x = a ?<X />:<Y />;\n", .wanted = "x = a ? <X /> : <Y />;\n" },
        .{ .source = "x = a &&<X />;\n", .wanted = "x = a && <X />;\n" },
        .{ .source = "new(<div />)();\n", .wanted = "new (<div />)();\n" },
        .{ .source = "class A extends(<div />) {}\n", .wanted = "class A extends (<div />) {}\n" },
        .{ .source = "x = typeof<X />;\n", .wanted = "x = typeof (<X />);\n" },
        .{
            .source = "x = async () => { await<X />; };\n",
            .wanted = "x = async () => {\n    await (<X />);\n};\n",
        },
        .{
            .source = "function* f() { yield<X />; }\n",
            .wanted = "function* f() {\n    yield <X />;\n}\n",
        },
        .{ .source = "export default<X />;\n", .wanted = "export default <X />;\n" },
        .{ .source = "x = a in<X />;\n", .wanted = "x = a in <X />;\n" },
        .{
            .source = "switch (a) { case<X />: b; }\n",
            .wanted = "switch (a) {\n    case <X />:\n        b;\n}\n",
        },
        .{ .source = "if (a) b; else<X />;\n", .wanted = "if (a) b;\nelse <X />;\n" },
        .{ .source = "x = () =><X />;\n", .wanted = "x = () => <X />;\n" },
        .{ .source = "x =<X />;\n", .wanted = "x = <X />;\n" },
        .{ .source = "f(<X />);\n", .wanted = "f(<X />);\n" },
        .{ .source = "x = [<X />,<Y />];\n", .wanted = "x = [<X />, <Y />];\n" },
        .{ .source = "x = { a:<X /> };\n", .wanted = "x = { a: <X /> };\n" },
        .{ .source = "x =<X a=<Y /> />;\n", .wanted = "x = <X a=<Y /> />;\n" },
        .{ .source = "for (a of<X />) b;\n", .wanted = "for (a of <X />) b;\n" },
        .{
            .source = "x = <A><B />{a}</A>;\n",
            .wanted = "x = (\n    <A>\n        <B />\n        {a}\n    </A>\n);\n",
        },
        .{ .source = "x = <A b={c}d=\"e\"/>;\n", .wanted = "x = <A b={c} d=\"e\" />;\n" },
        .{ .source = "x = <A {...b}/>;\n", .wanted = "x = <A {...b} />;\n" },
        .{ .source = "x = <A b/>;\n", .wanted = "x = <A b />;\n" },
        .{ .source = "throw<X />;\n", .wanted = "throw <X />;\n" },
        .{ .source = "x = <A.b/>;\n", .wanted = "x = <A.b />;\n" },
        .{ .source = "x = <a:b/>;\n", .wanted = "x = <a:b />;\n" },
        .{ .source = "x = <>a</>;\n", .wanted = "x = <>a</>;\n" },
        .{ .source = "return_(<X />, a);\n", .wanted = "return_(<X />, a);\n" },
        .{ .source = "x = a ? (<X />) : b;\n", .wanted = "x = a ? <X /> : b;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operator at the start of a template hole stays a prefix" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "x = `${!c}`;\n", .wanted = "x = `${!c}`;\n" },
        .{ .source = "x = `${~b}${!c}${-d}`;\n", .wanted = "x = `${~b}${!c}${-d}`;\n" },
        .{ .source = "x = `${++c}`;\n", .wanted = "x = `${++c}`;\n" },
        .{ .source = "x = `${--c}${++d}`;\n", .wanted = "x = `${--c}${++d}`;\n" },
        .{ .source = "x = `${! c}`;\n", .wanted = "x = `${!c}`;\n" },
        .{ .source = "x = `a${!c}b${ - d }`;\n", .wanted = "x = `a${!c}b${-d}`;\n" },
        .{ .source = "x = `${!!c}`;\n", .wanted = "x = `${!!c}`;\n" },
        .{ .source = "x = `${c!}`;\n", .wanted = "x = `${c!}`;\n" },
        .{ .source = "x = `${c++}`;\n", .wanted = "x = `${c++}`;\n" },
        .{ .source = "x = `${typeof(typeof c)}`;\n", .wanted = "x = `${typeof typeof c}`;\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a keyword that names a method or a function takes no space" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { delete<T>(a: T) {} of<U>(b: U) {} in<V>() {} }\n",
            .wanted =
            \\class A {
            \\    delete<T>(a: T) {}
            \\    of<U>(b: U) {}
            \\    in<V>() {}
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { delete<T>(a: T): void; of<T>(): T; typeof<T>(): T; }" ++
                "\n",
            .wanted =
            \\interface A {
            \\    delete<T>(a: T): void;
            \\    of<T>(): T;
            \\    typeof<T>(): T;
            \\}
            \\
            ,
        },
        .{ .source = "a = of<B>({ c: 1 });\n", .wanted = "a = of<B>({ c: 1 });\n" },
        .{
            .source = "x = { delete<T>() {}, void<T>() {}, await<T>() {} };\n",
            .wanted = "x = { delete<T>() {}, void<T>() {}, await<T>() {} };\n",
        },
        .{ .source = "a.delete<T>(b);\n", .wanted = "a.delete<T>(b);\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a statement behind a header keeps its space" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "while (a)!x;\n", .wanted = "while (a) !x;\n" },
        .{ .source = "while (a)++x;\n", .wanted = "while (a) ++x;\n" },
        .{ .source = "while (a)[x] = y;\n", .wanted = "while (a) [x] = y;\n" },
        .{ .source = "while (a)(x || y)();\n", .wanted = "while (a) (x || y)();\n" },
        .{ .source = "while (a) /* c */!x;\n", .wanted = "while (a) /* c */ !x;\n" },
        .{ .source = "while (a) /* c */++x;\n", .wanted = "while (a) /* c */ ++x;\n" },
        .{ .source = "while (a) /* c */[x] = y;\n", .wanted = "while (a) /* c */ [x] = y;\n" },
        .{
            .source = "while (a) /* c */(x || y)();\n",
            .wanted = "while (a) /* c */ (x || y)();\n",
        },
        .{ .source = "if (a)!x;\n", .wanted = "if (a) !x;\n" },
        .{ .source = "if (a)++x;\n", .wanted = "if (a) ++x;\n" },
        .{ .source = "if (a)[x] = y;\n", .wanted = "if (a) [x] = y;\n" },
        .{ .source = "if (a)(x || y)();\n", .wanted = "if (a) (x || y)();\n" },
        .{ .source = "if (a) /* c */!x;\n", .wanted = "if (a) /* c */ !x;\n" },
        .{ .source = "if (a) /* c */++x;\n", .wanted = "if (a) /* c */ ++x;\n" },
        .{ .source = "if (a) /* c */[x] = y;\n", .wanted = "if (a) /* c */ [x] = y;\n" },
        .{ .source = "if (a) /* c */(x || y)();\n", .wanted = "if (a) /* c */ (x || y)();\n" },
        .{ .source = "for (a of b)!x;\n", .wanted = "for (a of b) !x;\n" },
        .{ .source = "for (a of b)++x;\n", .wanted = "for (a of b) ++x;\n" },
        .{ .source = "for (a of b)[x] = y;\n", .wanted = "for (a of b) [x] = y;\n" },
        .{ .source = "for (a of b)(x || y)();\n", .wanted = "for (a of b) (x || y)();\n" },
        .{ .source = "for (a of b) /* c */!x;\n", .wanted = "for (a of b) /* c */ !x;\n" },
        .{ .source = "for (a of b) /* c */++x;\n", .wanted = "for (a of b) /* c */ ++x;\n" },
        .{
            .source = "for (a of b) /* c */[x] = y;\n",
            .wanted = "for (a of b) /* c */ [x] = y;\n",
        },
        .{
            .source = "for (a of b) /* c */(x || y)();\n",
            .wanted = "for (a of b) /* c */ (x || y)();\n",
        },
        .{ .source = "for (;;)!x;\n", .wanted = "for (;;) !x;\n" },
        .{ .source = "for (;;)++x;\n", .wanted = "for (;;) ++x;\n" },
        .{ .source = "for (;;)[x] = y;\n", .wanted = "for (;;) [x] = y;\n" },
        .{ .source = "for (;;)(x || y)();\n", .wanted = "for (;;) (x || y)();\n" },
        .{ .source = "for (;;) /* c */!x;\n", .wanted = "for (;;) /* c */ !x;\n" },
        .{ .source = "for (;;) /* c */++x;\n", .wanted = "for (;;) /* c */ ++x;\n" },
        .{ .source = "for (;;) /* c */[x] = y;\n", .wanted = "for (;;) /* c */ [x] = y;\n" },
        .{ .source = "for (;;) /* c */(x || y)();\n", .wanted = "for (;;) /* c */ (x || y)();\n" },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an operand in a hole of an element stays in the hole" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = <D>{v.map((a, i) => { return <A b={aaaaaaaaaaaaaaaaaaaaaaaaaa " ++
                "&& bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb ? dddddddddddddd : undefin" ++
                "ed} />; })}</D>;\n",
            .wanted =
            \\x = (
            \\    <D>
            \\        {v.map((a, i) => {
            \\            return (
            \\                <A
            \\                    b={
            \\                        aaaaaaaaaaaaaaaaaaaaaaaaaa &&
            \\                        bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
            \\                            ? dddddddddddddd
            \\                            : undefined
            \\                    }
            \\                />
            \\            );
            \\        })}
            \\    </D>
            \\);
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_tsx(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a line is measured with the spaces it prints" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "const deserializer=new class implements IViewDeserializer<ISeriali" ++
                "zableViewLong>{a=1};\n",
            .wanted =
            \\const deserializer = new (class implements IViewDeserializer<ISerializableViewLong> {
            \\    a = 1;
            \\})();
            \\
            ,
        },
        .{
            .source = "const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=bbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbb+cccccccccccc;\n",
            .wanted =
            \\const aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa =
            \\    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb + cccccccccccc;
            \\
            ,
        },
        .{
            .source = "f(aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa=>bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" ++
                ",ccccccccccccccc,ddd);\n",
            .wanted =
            \\f(
            \\    (aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa) => bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,
            \\    ccccccccccccccc,
            \\    ddd,
            \\);
            \\
            ,
        },
        .{
            .source = "function f(a:T):Promise < { first:string; second:Held; third: numb" ++
                "er } | undefined > {return a}\n",
            .wanted = "function f(a: T): Promise<{ first: string; second: Held; third: nu" ++
                "mber } | undefined> {\n" ++
                "    return a;\n" ++
                "}\n",
        },
        .{
            .source = "const  f :  Map < Aaaaaaaaaaaaaaaaaaaaaaaaaaa ,  Bbbbbbbbbbbbbbbbb" ++
                "bbbbbbbbbbbb >  =  Xxxxxxxxxxxx ;\n",
            .wanted = "const f: Map<Aaaaaaaaaaaaaaaaaaaaaaaaaaa, Bbbbbbbbbbbbbbbbbbbbbbbb" ++
                "bbbbb> = Xxxxxxxxxxxx;\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a class extends a member of one name on one line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A extends M.Q { a; }\n",
            .wanted = "class A extends M.Q {\n    a;\n}\n",
        },
        .{ .source = "x = class extends M.Q {};\n", .wanted = "x = class extends M.Q {};\n" },
        .{
            .source = "class A extends M.Q implements C {}\n",
            .wanted = "class A extends M.Q implements C {}\n",
        },
        .{
            .source = "class A extends M.b.Q { a; }\n",
            .wanted = "class A extends M.b.Q {\n    a;\n}\n",
        },
        .{
            .source = "class A extends MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM.QQQQQQQQQ" ++
                "QQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQ { a; }\n",
            .wanted = "class A extends MMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMMM.QQQQQQQQQ" ++
                "QQQQQQQQQQQQQQQQQQQQQQQQQQQQQQQ {\n" ++
                "    a;\n" ++
                "}\n",
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "the parameters of a constructor type break with the conditional type around them" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A<B> = C extends new (a: b) => c ? DDDDDDDDDDDDDDDDDDDD" ++
                "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD : e;\n",
            .wanted =
            \\type A<B> = C extends new (
            \\    a: b,
            \\) => c
            \\    ? DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    : e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends abstract new (a: b) => c ? DDDDDDDDDDD" ++
                "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD : e;\n",
            .wanted =
            \\type A<B> = C extends abstract new (
            \\    a: b,
            \\) => c
            \\    ? DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    : e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new <T>(a: T) => c ? DDDDDDDDDDDDDDDDD" ++
                "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD : e;\n",
            .wanted =
            \\type A<B> = C extends new <T>(
            \\    a: T,
            \\) => c
            \\    ? DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    : e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new () => c ? DDDDDDDDDDDDDDDDDDDDDDDD" ++
                "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD : e;\n",
            .wanted =
            \\type A<B> = C extends new () => c
            \\    ? DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\    : e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new (a: b) => c ? D : e;\n",
            .wanted =
            \\type A<B> = C extends new (a: b) => c ? D : e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new (a: b) => c ? D : // c\ne;\n",
            .wanted =
            \\type A<B> = C extends new (
            \\    a: b,
            \\) => c
            \\    ? D
            \\    : // c
            \\      e;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new (...args: any[]) => { p: infer P }" ++
                " ? E extends F ? G : h : D;\n",
            .wanted =
            \\type A<B> = C extends new (
            \\    ...args: any[]
            \\) => { p: infer P }
            \\    ? E extends F
            \\        ? G
            \\        : h
            \\    : D;
            \\
            ,
        },
        .{
            .source = "type A<B> = C extends new (a: b) => c ? E extends F ? G : h " ++
                ": D;\n",
            .wanted =
            \\type A<B> = C extends new (a: b) => c ? (E extends F ? G : h) : D;
            \\
            ,
        },
        .{
            .source = "type A<B> = B extends { p: infer C } ? CCCCCCCCCCCCCCCCCCCCC" ++
                "CCCCCCCCC : S extends new (a: any) => DDDDDDDDDDDDDDDDDDDDDD" ++
                "DDD ? P : never;\n",
            .wanted =
            \\type A<B> = B extends { p: infer C }
            \\    ? CCCCCCCCCCCCCCCCCCCCCCCCCCCCCC
            \\    : S extends new (
            \\            a: any,
            \\        ) => DDDDDDDDDDDDDDDDDDDDDDDDD
            \\      ? P
            \\      : never;
            \\
            ,
        },
        .{
            .source = "type A = { b: C extends new (a: b) => c ? DDDDDDDDDDDDDDDDDD" ++
                "DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD : e };\n",
            .wanted =
            \\type A = {
            \\    b: C extends new (
            \\        a: b,
            \\    ) => c
            \\        ? DDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDDD
            \\        : e;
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

test "an ignored member keeps its decorators, its body and its semicolon" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "class A { // biome-ignore format: y\n@b( c ) d( e ) { f( g )" ++
                "; }\nh( i ) {} }\n",
            .wanted =
            \\class A {
            \\    // biome-ignore format: y
            \\    @b( c ) d( e ) { f( g ); }
            \\    h(i) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { // biome-ignore format: y\n@b( c ) @d( e )\nf : g " ++
                ";\nh( i ) {} }\n",
            .wanted =
            \\class A {
            \\    // biome-ignore format: y
            \\    @b( c ) @d( e )
            \\f : g ;
            \\    h(i) {}
            \\}
            \\
            ,
        },
        .{
            .source = "class A { @b( c ) // biome-ignore format: y\nd( e ) { f( g )" ++
                "; }\nh( i ) {} }\n",
            .wanted =
            \\class A {
            \\    @b( c ) // biome-ignore format: y
            \\    d(e) {
            \\        f(g);
            \\    }
            \\    h(i) {}
            \\}
            \\
            ,
        },
        .{
            .source = "interface A { // biome-ignore format: y\nf : g ;\nh( i ) : j" ++
                " ; }\n",
            .wanted =
            \\interface A {
            \\    // biome-ignore format: y
            \\    f : g ;
            \\    h(i): j;
            \\}
            \\
            ,
        },
        .{
            .source = "// biome-ignore format: y\nf( a );\n// biome-ignore format: " ++
                "y\nh( c );\ng( b );\n",
            .wanted =
            \\// biome-ignore format: y
            \\f( a );
            \\// biome-ignore format: y
            \\h( c );
            \\g(b);
            \\
            ,
        },
        .{
            .source = "x = { // biome-ignore format: y\na: [ 1,  2 ], b: [ 1,  2 ] " ++
                "};\n",
            .wanted =
            \\x = {
            \\    // biome-ignore format: y
            \\    a: [ 1,  2 ],
            \\    b: [1, 2],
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

test "a constructor type in a member is measured from its own line" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A<T> = {\n  [K in keyof T]: T[K] extends new (...args: " ++
                "any[]) => any ? K : never\n}[keyof T] &\n  (string | symbol)" ++
                "\n",
            .wanted =
            \\type A<T> = {
            \\    [K in keyof T]: T[K] extends new (...args: any[]) => any ? K : never;
            \\}[keyof T] &
            \\    (string | symbol);
            \\
            ,
        },
        .{
            .source = "type A<T> = {\na: T[K] extends new (...args: any[]) => any ?" ++
                " KKKKKKKKKKKKKKKKKKKKKKKKKKKKKK : never\n} & C;\n",
            .wanted =
            \\type A<T> = {
            \\    a: T[K] extends new (
            \\        ...args: any[]
            \\    ) => any
            \\        ? KKKKKKKKKKKKKKKKKKKKKKKKKKKKKK
            \\        : never;
            \\} & C;
            \\
            ,
        },
        .{
            .source = "type A<T> = {\n  z: 1;\nreadonly a?: T[K] extends new (...ar" ++
                "gs: any[]) => any ? K : never\n} & C;\n",
            .wanted =
            \\type A<T> = {
            \\    z: 1;
            \\    readonly a?: T[K] extends new (...args: any[]) => any ? K : never;
            \\} & C;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "a postfix operator keeps its distance from a type operator" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "x = y++as T;\n",
            .wanted =
            \\x = y++ as T;
            \\
            ,
        },
        .{
            .source = "x = y--satisfies T;\n",
            .wanted =
            \\x = y-- satisfies T;
            \\
            ,
        },
        .{
            .source = "x = (y++)as T;\n",
            .wanted =
            \\x = y++ as T;
            \\
            ,
        },
        .{
            .source = "x = a++?b:c;\n",
            .wanted =
            \\x = a++ ? b : c;
            \\
            ,
        },
    };

    for (cases) |case| {
        errdefer std.debug.print("{s}", .{case.source});

        try expect_typescript(&.{ .source = case.source, .wanted = case.wanted });
    }
}

test "an object type at the head of a union return type keeps its shape" {
    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{
            .source = "type A = { f(a: b): { a: X<Y>} | undefined };\n",
            .wanted =
            \\type A = { f(a: b): { a: X<Y> } | undefined };
            \\
            ,
        },
        .{
            .source = "interface A {\n" ++
                " getLine(y: number): { translateToString(trimRight: boolean, start: " ++
                "number): string } | undefined;\n" ++
                "}\n",
            .wanted =
            \\interface A {
            \\    getLine(
            \\        y: number,
            \\    ): { translateToString(trimRight: boolean, start: number): string } | undefined;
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
