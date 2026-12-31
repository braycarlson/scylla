const std = @import("std");
const assert = std.debug.assert;
const Machine = @import("syntax_test.zig").Machine;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const walk = @import("../tree.zig").walk;

const Case = struct {
    offsets: []const u32 = &.{},
    source: []const u8,
};

const Shape = struct {
    source: []const u8,
    tree: []const u8,
};

const cases = [_]Case{
    .{ .source = "package p\n\nfunc f() {\n\tif func() chan []T { return x } {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif func() <-chan []T { return x } {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif func() map[K]V { return x } {\n\t}\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() struct{ y error } { return x } {\n" ++
            "\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tif func() func() { return x } {\n\t}\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch func() *[]error { return nil }.(type) {\n" ++
            "\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tif func(int) error(x) {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tfor func(int) error(x) {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch func(int) error(x) {\n\t}\n}\n" },
    .{ .source = "package p; func f(s string) { if []byte(s) != nil {}; g(); h() }\n" },
    .{ .source = "package p; func f(m map[int]int) { for map[int]int(m) != nil {}; g(); h() }\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif [2]int(a)[0] == 1 {\n\t}\n\tg()\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch []byte(s)[0] {\n\t}\n\tg()\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif map[string]int(m)[\"a\"] > 0 {\n\t}\n\tg()\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif chan int(c) != nil {\n\t}\n\tg()\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tfor _, b := range []byte(s) {\n\t\t_ = b\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tif x := []byte(s); len(x) > 0 {\n\t}\n\tg()\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tif []byte(s)[0] == 'a' {\n\t\tg()\n\t} else {\n" ++
            "\t\th()\n\t}\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0; []int(nil) != nil; i++ {\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() []T { return nil }() != nil {\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch map[int]int(m) {\n\t}\n\tg()\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() map[K]V { return x }() != nil {\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif func(a []int) bool { return a == nil }(x) {\n" ++
            "\t}\n\tg()\n}\n",
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor func() chan int { return nil }() != nil {\n" ++
            "\t}\n\tg()\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tif x == func() []int { return nil } {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tif T{} == x {\n\t}\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() int { return 1 }() == 1 {\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x := []byte(s); x[0] {\n\t}\n\tg()\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() (a []int) { return } != nil {\n\t}\n" ++
            "\tg()\n}\n",
    },
    .{ .offsets = &.{20}, .source = "package p\n\nvar _ = (struct{}){}\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar _ = (T){}\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar _ = ((T)){}\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar _ = (T[int]){}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t_ = f(){}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t_ = \"a\"{}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t_ = T{}{}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = 1{}\n}\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() {\n\t_ = (a + b){}\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\t_ = x.(T){}\n}\n" },
    .{ .offsets = &.{ 36, 40 }, .source = "package p\n\nfunc f() {\n\t_ = []int{f(){}}\n}\n" },
    .{ .offsets = &.{ 32, 33 }, .source = "package p\n\nfunc f() {\n\tg((t *T) {})\n}\n" },
    .{ .offsets = &.{37}, .source = "package p\n\nfunc f() {\n\tlen(seq) == 0 {}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = (T){}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = (struct{}){}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = ([42]int){}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = T{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = p.T{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = T[int]{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = []int{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = map[K]V{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = struct{}{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = [...]int{1}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = p.T[int, string]{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = []T{{}}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = [][]int{{1}}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = &T{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = a[0]{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = a.b.c{}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = (p.T){}\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\t_ = (*T){}\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\t_ = f()(){}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = x.(T)[0]{}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = ([]int){}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = (map[K]V){}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = (p.T[int]){}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = *p.T{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = T{}.a{}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t_ = 'a'{}\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\t_ = x++{}\n}\n" },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\t_ = func() {}{}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\t_ = [](T){}\n}\n" },
    .{ .source = "package p\n\nvar f0 = func() int(f)\n" },
    .{ .source = "package p\n\nvar f1 = func() chan int(x)\n" },
    .{ .offsets = &.{ 30, 35 }, .source = "package p\n\nvar x = a[b < c, d > (e)]\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nvar x 1\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nvar x \"s\"\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nvar x f()\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x a + b\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x a == b\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar x *T * U\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar x a.b.c\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x a[1]\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nvar x !T\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nvar x -T\n" },
    .{ .offsets = &.{ 19, 20 }, .source = "package p\n\nvar x <-T\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x <-<-chan int\n" },
    .{ .offsets = &.{ 25, 28 }, .source = "package p\n\nvar x <-chan<-int\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x []1\n" },
    .{ .offsets = &.{ 21, 23 }, .source = "package p\n\nvar x map[1]2\n" },
    .{ .offsets = &.{ 22, 24 }, .source = "package p\n\nvar x [](a + b)\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar _ (T)[int]\n" },
    .{ .offsets = &.{18}, .source = "package p\n\ntype T 1\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nfunc f() g() {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc f(\"1\" *testing.T) {}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\ntype S struct { a b * c }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { _ = y.(\"s\") }\n" },
    .{ .offsets = &.{ 30, 31 }, .source = "package p\n\nfunc f() { _ = y.(i*8) }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nconst (\n\tmaxAlign 32\n)\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nvar (\n\terr errors.New(\"x\")\n)\n" },
    .{ .offsets = &.{24}, .source = "package p\n\ntype _ [P*T-T,]struct{}\n" },
    .{ .source = "package p\n\nvar x T\n" },
    .{ .source = "package p\n\nvar x *T\n" },
    .{ .source = "package p\n\nvar x p.T\n" },
    .{ .source = "package p\n\nvar x T[int]\n" },
    .{ .source = "package p\n\nvar x []T\n" },
    .{ .source = "package p\n\nvar x [N]T\n" },
    .{ .source = "package p\n\nvar x [N+1]T\n" },
    .{ .source = "package p\n\nvar x map[K]V\n" },
    .{ .source = "package p\n\nvar x chan<- int\n" },
    .{ .source = "package p\n\nvar x <-chan int\n" },
    .{ .source = "package p\n\nvar x func(int) error\n" },
    .{ .source = "package p\n\nvar x (T)\n" },
    .{ .source = "package p\n\nvar x struct{}\n" },
    .{ .source = "package p\n\nvar x interface{ M() }\n" },
    .{ .source = "package p\n\ntype T[P any] []P\n" },
    .{ .source = "package p\n\nvar x = a[b, c]\n" },
    .{ .source = "package p\n\nvar x = a[b < c, d]\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.(T) }\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.(*T) }\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.([]int) }\n" },
    .{ .source = "package p\n\nvar x [P*T-T]int\n" },
    .{ .source = "package p\n\ntype _ [P*T-T]struct{}\n" },
    .{ .source = "package p\n\nvar x <-chan <-chan int\n" },
    .{ .source = "package p\n\nvar x chan<- <-chan int\n" },
    .{ .source = "package p\n\nvar x chan (<-chan int)\n" },
    .{ .source = "package p\n\nvar x [](int)\n" },
    .{ .source = "package p\n\nvar x *(T)\n" },
    .{ .source = "package p\n\nvar x p.T[int]\n" },
    .{ .source = "package p\n\nvar x func() (a, b int)\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nvar x (1)\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar x [](1)\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nvar x *1\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar x T.M()\n" },
    .{ .offsets = &.{ 26, 28 }, .source = "package p\n\nvar x = a[b, c + d]\n" },
    .{ .source = "package p\n\nvar x = a[b, []int]\n" },
    .{ .source = "package p\n\nvar x = a[b, *c]\n" },
    .{ .source = "package p\n\nvar x = a[b, c[d]]\n" },
    .{ .source = "package p\n\nvar x = a[b, c.d]\n" },
    .{ .source = "package p\n\nvar x = a[b, func()]\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nvar x = a[b, 1]\n" },
    .{ .offsets = &.{ 25, 26 }, .source = "package p\n\nvar x = a[b, c(d)]\n" },
    .{ .source = "package p\n\nvar f2 = func() []int(nil)\n" },
    .{ .source = "package p\n\nvar f3 = func() (int)(f)\n" },
    .{ .source = "package p\n\nvar x [](T)\n" },
    .{ .source = "package p\n\nvar x [2](T)\n" },
    .{ .source = "package p\n\nvar x map[(K)](V)\n" },
    .{ .source = "package p\n\ntype T (int)\n" },
    .{ .source = "package p\n\ntype T *(int)\n" },
    .{ .source = "package p\n\nfunc f(x (int)) {}\n" },
    .{ .source = "package p\n\nfunc f() (int) { return 0 }\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nvar x ...int\n" },
    .{ .offsets = &.{ 19, 20 }, .source = "package p\n\nvar x p.(T)\n" },
    .{ .source = "package p\n\nvar x chan<- chan int\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.(T[int]) }\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.(p.T) }\n" },
    .{ .source = "package p\n\nfunc f() { _ = y.(func()) }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { _ = y.(1) }\n" },
    .{ .offsets = &.{ 31, 33 }, .source = "package p\n\nfunc f() { _ = y.(a + b) }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { _ = y.(!T) }\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[16]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA [16]\n\t*B\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[1 + 2]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[16] // c\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\ntype S struct {\n\tp.A[16]\n}\n" },
    .{ .source = "package p\n\ntype S struct{ T[\"s\"] }\n" },
    .{ .source = "package p\n\ntype S struct{ T[f()] }\n" },
    .{ .source = "package p\n\ntype S struct{ T[a, 1] }\n" },
    .{ .source = "package p\n\ntype S struct{ T[[]int, 1] }\n" },
    .{ .source = "package p\n\ntype S struct{ T[16] \"tag\" }\n" },
    .{ .source = "package p\n\ntype I interface{ T[1] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[1, a] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[f()] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[\"s\"] }\n" },
    .{ .offsets = &.{34}, .source = "package p\n\ntype I interface{ T[a, 1] }\n" },
    .{ .offsets = &.{ 28, 29 }, .source = "package p\n\ntype S struct {\n\t[4]byte\n}\n" },
    .{ .offsets = &.{ 28, 29 }, .source = "package p\n\ntype S struct {\n\t[]int\n}\n" },
    .{ .offsets = &.{ 28, 31 }, .source = "package p\n\ntype S struct {\n\tmap[int]int\n}\n" },
    .{ .offsets = &.{ 28, 32 }, .source = "package p\n\ntype S struct {\n\tfunc()\n}\n" },
    .{ .offsets = &.{ 28, 33 }, .source = "package p\n\ntype S struct {\n\tchan int\n}\n" },
    .{ .offsets = &.{ 28, 34 }, .source = "package p\n\ntype S struct {\n\tstruct{}\n}\n" },
    .{ .offsets = &.{ 28, 37 }, .source = "package p\n\ntype S struct {\n\tinterface{}\n}\n" },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\ntype S struct {\n\t*[]int\n}\n" },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\ntype S struct {\n\t**T\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\ntype S struct {\n\ta.b.c\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\ntype S struct {\n\t(complex128)\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\ntype S struct {\n\t*(bool)\n}\n" },
    .{ .offsets = &.{ 31, 32 }, .source = "package p\n\ntype S struct {\n\tA\n\t[2]int\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tT\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\t*T\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tp.T\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\t*p.T\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tT[int]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\t*T[int]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tp.T[int]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tT \"tag\"\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA [16]int\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA [N]T\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\ntype S struct {\n\t*p.T.U\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\ntype S struct {\n\t(T)\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\ntype S struct {\n\t(*T)\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\ntype S struct {\n\t*(p.T)\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[N]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[N, M]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA [16]int // c\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\ntype S struct {\n\t*A[16]\n}\n" },
    .{ .offsets = &.{37}, .source = "package p\n\ntype S struct {\n\tp.A[int, 1]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[1, int]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[a.b, c]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tT[int] \"tag\"\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\t*T \"tag\"\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[x * y]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[*x]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[-1]\n}\n" },
    .{ .source = "package p\n\ntype S struct {\n\tA[16]\n\tB int\n}\n" },
    .{ .offsets = &.{34}, .source = "package p\n\ntype I interface{ T[1, 2] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[a, b] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[a, []int] }\n" },
    .{ .offsets = &.{ 35, 36 }, .source = "package p\n\ntype I interface{ T[1, f()] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[f(), a] }\n" },
    .{ .offsets = &.{ 35, 36 }, .source = "package p\n\ntype I interface{ T[a, f()] }\n" },
    .{ .source = "package p\n\ntype I interface{ T[x * y] }\n" },
    .{ .offsets = &.{38}, .source = "package p\n\ntype I interface{ T[[]int, 1] }\n" },
    .{ .offsets = &.{36}, .source = "package p\n\ntype I interface{ T[a.b, 1] }\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() { go x }\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() { defer x.y }\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() { go f()() + 1 }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { go &T{} }\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f() { go (f()) }\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() { defer ((f())) }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() { go x.(T) }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { defer x }\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() { defer T{} }\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() { defer a[0] }\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() { defer f()[0] }\n" },
    .{ .offsets = &.{33}, .source = "package p\n\nfunc f() { defer f().x }\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() { go func() {} }\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() { defer (f()) }\n" },
    .{ .source = "package p\n\nfunc f() { go f() }\n" },
    .{ .source = "package p\n\nfunc f() { defer f() }\n" },
    .{ .source = "package p\n\nfunc f() { go func() {}() }\n" },
    .{ .source = "package p\n\nfunc f() { defer x.y() }\n" },
    .{ .source = "package p\n\nfunc f() { go f()() }\n" },
    .{ .source = "package p\n\nfunc f() { defer f(a)(b) }\n" },
    .{ .source = "package p\n\nfunc f() { go x.(func())() }\n" },
    .{ .source = "package p\n\nfunc f() { defer p.m[0]() }\n" },
    .{ .source = "package p\n\nfunc f() { go (f)() }\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() { defer <-c }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() { defer *p }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { go -f() }\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() { go 1 }\n" },
    .{ .offsets = &.{33}, .source = "package p\n\nfunc f() { defer x.(T) }\n" },
    .{ .source = "package p\n\nfunc f() { go f()[0]() }\n" },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() { defer []int{1} }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() { go a + b }\n" },
    .{ .offsets = &.{37}, .source = "package p\n\nfunc f() { defer f() + g() }\n" },
    .{ .offsets = &.{ 25, 27 }, .source = "package p\n\nfunc f() { go (f) }\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() { defer x[i:j] }\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() { go T[int] }\n" },
    .{ .source = "package p\n\nfunc f() { go f[int]() }\n" },
    .{ .offsets = &.{ 28, 32 }, .source = "package p\n\nfunc f() { defer (x.y) }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { go !f() }\n" },
    .{ .source = "package p\n\nfunc f() { defer f()\n }\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x.(type) + 1 { }\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x.(type).y { }\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x.(type)() { }\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x.(type); y { }\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch y := x.(type); y { }\n}\n" },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type) + 1 {\n\t}\n}\n",
    },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch x.(type), y {\n\t}\n}\n" },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch a, b := x.(type) {\n\t}\n}\n",
    },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tswitch y = x.(type) {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x := y.(type) {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch v.(type) {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x := 1; y := x.(type) {\n\t}\n}\n" },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch t := v.(type) {\n\tcase int:\n\t\t_ = t\n" ++
            "\t}\n}\n",
    },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type), 1 {\n\t}\n}\n",
    },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y, z = x.(type) {\n\t}\n}\n",
    },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type).z {\n\t}\n}\n",
    },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := (x.(type)) {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch (x.(type)) {\n\t}\n}\n" },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type)[0] {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x.(type)[0] {\n\t}\n}\n" },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := -x.(type) {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch -x.(type) {\n\t}\n}\n" },
    .{
        .offsets = &.{30},
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type)() {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x := 1; x.(type) + 1 {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch y += x.(type) {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch y := x.(int) {\n\t}\n}\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar x = a :\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tx := 1 @ 2\n}\n" },
    .{
        .offsets = &.{ 84, 85 },
        .source = "package p\n\nvar tests = []struct {\n\ts string\n\tx int\n\tn int\n}{\n" ++
            "\t{\"a\", x.a, 12},\n\t{\"b\" x.b, 13},\n\t{\"c\", x.c, 17},\n}\n",
    },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nvar tests = []T{\n\t{\"b\" x.b, 13},\n}\n",
    },
    .{ .offsets = &.{ 25, 26 }, .source = "package p\n\nvar t = T{\"b\" x, 1}\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar x = a : b\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar x = a ::\n" },
    .{ .offsets = &.{ 29, 31 }, .source = "package p\n\nfunc f() { x := 1 @ @ 2 }\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar x = a }\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar x = a ,\n" },
    .{ .offsets = &.{ 29, 31 }, .source = "package p\n\nfunc f() { x := a = = b }\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar x = a .\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() { x := 1 # 2 }\n" },
    .{ .offsets = &.{ 22, 23 }, .source = "package p\n\nvar x = (a :)\n" },
    .{ .offsets = &.{22}, .source = "package p\n\nfunc f[a, b]() {}\n" },
    .{ .offsets = &.{22}, .source = "package p\n\ntype t[a, b] struct{}\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nfunc f[a]() {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc f[]() {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\ntype _[A, interface{}] int\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc _[A, interface{}]() {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\ntype _[A, B, interface{}] int\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc _[A, *int]() {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\ntype _[A, ~int] struct{}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc _[A, B, C, []int]() {}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\ntype _[A B, interface{}] int\n" },
    .{ .offsets = &.{22}, .source = "package p\n\nfunc (T) m[]() {}\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nfunc (T) m[P any]() {}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f[a, b any, c]() {}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nfunc f[a b, c]() {}\n" },
    .{ .offsets = &.{25}, .source = "package p\n\ntype t[a, b, c] struct{}\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nfunc f[a,]() {}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\ntype t[a, b,] struct{}\n" },
    .{ .source = "package p\n\nfunc f[a b]() {}\n" },
    .{ .source = "package p\n\nfunc f[a, b c]() {}\n" },
    .{ .source = "package p\n\ntype t[a] struct{}\n" },
    .{ .source = "package p\n\ntype t[a, b any] struct{}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f[a, b,]() {}\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nfunc f[ ]() {}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f[a any, b]() {}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\ntype t[a any, b] int\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f[\n\ta,\n]() {}\n" },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nfunc f() {\n\tif i := g()); i == j {\n\t}\n}\n",
    },
    .{ .offsets = &.{42}, .source = "package p\n\nfunc f() {\n\tif err := g( // c\n\t}\n}\n" },
    .{
        .offsets = &.{ 27, 35, 49 },
        .source = "package p\n\nfunc f() {\n\tfor i := g()); i < n; i++ {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 30, 38, 39, 41 },
        .source = "package p\n\nfunc f() {\n\tswitch x := g()); x {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 33, 34 },
        .source = "package p\n\nfunc f() {\n\tif i = g()); i == j {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 35, 37 },
        .source = "package p\n\nfunc f() {\n\tif x := (g(); x {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nfunc f() {\n\tif i := g()]; i == j {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nfunc f() {\n\tif i := g()); i {\n\t}\n}\n",
    },
    .{ .offsets = &.{45}, .source = "package p\n\nfunc f() {\n\tif err := g( /* c */\n\t}\n}\n" },
    .{
        .offsets = &.{42},
        .source = "package p\n\nfunc f() {\n\tfor i := g(); i < n); i++ {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 37, 38 },
        .source = "package p\n\nfunc f() {\n\tif a, b := g()); a {\n\t}\n}\n",
    },
    .{
        .offsets = &.{33},
        .source = "package p\n\nfunc f() {\n\tfor a, b, c := range x {\n\t}\n}\n",
    },
    .{
        .offsets = &.{33},
        .source = "package p\n\nfunc f() {\n\tfor a, b, c = range x {\n\t}\n}\n",
    },
    .{
        .offsets = &.{36},
        .source = "package p\n\nfunc f() {\n\tfor a, b, c, d := range x {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tfor a, b := range x {\n\t}\n}\n" },
    .{
        .offsets = &.{33},
        .source = "package p\n\nfunc f() {\n\tfor a, b, c := range x {\n\t}\n\tg()\n}\n",
    },
    .{
        .offsets = &.{35},
        .source = "package p\n\nfunc f() {\n\tfor a, b,\n\t\tc := range x {\n\t}\n}\n",
    },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tif a = 1 x {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tif a++ x {\n\t}\n}\n" },
    .{
        .offsets = &.{ 30, 37, 38, 40 },
        .source = "package p\n\nfunc f() {\n\tswitch a = 1. x; {\n\t}\n}\n",
    },
    .{
        .offsets = &.{32},
        .source = "package p\n\nfunc f() {\n" ++
            "\tswitch a[...] = make(any, 1)() << 1.x(func() {}...); {\n\t}\n}\n",
    },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif c <- v {\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x := 1 {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch c <- v {\n\t}\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor c <- v {\n\t}\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x := 1 {\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x++ {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch x := 1 {\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x = 1 {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch x++ {\n\t}\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x++ {\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x, y := 1, 2 {\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x += 1 {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch c <- v; {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif c <- v; x {\n\t}\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x = 1 {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tswitch x = 1; x {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tif a = 1; x {\n\t}\n}\n" },
    .{
        .offsets = &.{ 30, 36, 38, 43 },
        .source = "package p\n\nfunc f() {\n\tswitch a = 1 x {\n\t}\n}\n",
    },
    .{ .offsets = &.{ 27, 33 }, .source = "package p\n\nfunc f() {\n\tfor a = 1 x {\n\t}\n}\n" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tif a, b = 1, 2 x {\n\t}\n}\n" },
    .{ .offsets = &.{33}, .source = "package p\n\nfunc f() {\n\tif x := f(]; x {\n\t}\n}\n" },
    .{ .offsets = &.{ 33, 42 }, .source = "package p\n\nfunc f() {\n\tif x := [1; x {\n\t}\n}\n" },
    .{
        .offsets = &.{ 52, 53 },
        .source = "package p\n\nfunc f() {\n\tif true {\n\t} else if i := g()); i == j {\n" ++
            "\t}\n}\n",
    },
    .{
        .offsets = &.{ 38, 39 },
        .source = "package p\n\nfunc f() {\n\tif i := g(a, b)); i {\n\t}\n}\n",
    },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\nfunc f() {\n\tif i++); i {\n\t}\n}\n" },
    .{ .offsets = &.{ 32, 33 }, .source = "package p\n\nfunc f() {\n\tif c <- v); x {\n\t}\n}\n" },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nfunc f() {\n\tif a += g()); a {\n\t}\n}\n",
    },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\nfunc f() {\n\tif x--); y {\n\t}\n}\n" },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\nfunc f() {\n\tif f()); x {\n\t}\n}\n" },
    .{
        .offsets = &.{ 36, 37 },
        .source = "package p\n\nfunc f() {\n\tif a <<= g(1)); a {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 36, 37 },
        .source = "package p\n\nfunc f() {\n\tif a, b = g()); a {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 34, 35 },
        .source = "package p\n\nfunc f() {\n\tif c <- g()); x {\n\t}\n}\n",
    },
    .{ .offsets = &.{30}, .source = "package p\n\ntype I interface{ m[P any]() }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\ntype I interface{ m[P any, Q any]() }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\ntype I interface{ m[P interface{}]() }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\ntype I interface{ m[P comparable]() int }\n" },
    .{ .offsets = &.{37}, .source = "package p\n\ntype I interface {\n\tM()\n\tm[P any]()\n}\n" },
    .{
        .offsets = &.{ 39, 46 },
        .source = "package p\n\ntype t interface {\n\tt[a]\n\tm [_ _, _]()\n\tt[a, b]\n}\n",
    },
    .{ .offsets = &.{ 25, 27 }, .source = "package p\n\nfunc f() {\n\t(a, b)\n}\n" },
    .{ .offsets = &.{ 27, 29, 31 }, .source = "package p\n\nfunc f() {\n\tf((a, b))\n}\n" },
    .{ .offsets = &.{ 27, 29 }, .source = "package p\n\nfunc f() {\n\tx.(a, b)\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tif a == , {\n\t}\n}\n" },
    .{
        .offsets = &.{ 31, 33, 34 },
        .source = "package p\n\nfunc f() {\n\tif !s.(a, b) {\n\t}\n}\n",
    },
    .{ .offsets = &.{ 30, 32, 34 }, .source = "package p\n\nfunc f() {\n\tg(a, (b, c))\n}\n" },
    .{ .offsets = &.{ 25, 27 }, .source = "package p\n\nfunc f() {\n\t(a, b, c)\n}\n" },
    .{
        .offsets = &.{42},
        .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\tx := .a\n\t}()\n}\n",
    },
    .{
        .offsets = &.{44},
        .source = "package p\n\nfunc f() {\n\tdefer func() {\n\t\tif  != nil {\n\t\t}\n\t}()\n}\n",
    },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\tg(\n\t}()\n}\n" },
    .{
        .offsets = &.{ 35, 38, 40, 41, 42, 43 },
        .source = "package p\n\nfunc f() {\n\tdefer func( {\n\t}()\n}\n",
    },
    .{
        .offsets = &.{53},
        .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\tfor {\n\t\t\tg()\n\n\t}()\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\tx := 1\n\t}()\n}\n" },
    .{
        .offsets = &.{ 32, 34, 35, 41, 43, 48 },
        .source = "package p\n\nfunc f() {\n\tswitch e T x.(type) {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 32, 42, 45, 62, 64, 69 },
        .source = "package p\n\nfunc f() {\n\tswitch e Signature ast.Unparen(e).(type) {\n" ++
            "\t}\n}\n",
    },
    .{
        .offsets = &.{ 32, 33, 34, 39, 41, 46 },
        .source = "package p\n\nfunc f() {\n\tswitch x y.(type) {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 40, 47, 48, 49 },
        .source = "package p\n\nfunc f(a string, list [string) bool {}\n",
    },
    .{ .offsets = &.{ 30, 32, 33, 34 }, .source = "package p\n\nfunc f(list [string) {}\n" },
    .{ .offsets = &.{ 25, 31, 33, 34, 35 }, .source = "package p\n\nfunc f(a int, b [int) {}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() (data [)byte, err error) {}\n" },
    .{
        .offsets = &.{ 46, 48, 53 },
        .source = "package p\n\ntype I interface{ Get(b string) ([T, error) }\n",
    },
    .{ .offsets = &.{ 37, 39, 40, 41 }, .source = "package p\n\nfunc f(a int, b map[string) {}\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = \"\\z\"\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar a = \"ab\\qcd\"\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar a = \"\\x0g\"\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nvar a = '\\u12'\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = \"\\400\"\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = '\\U00110000'\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = '\\z'\n" },
    .{ .offsets = &.{22}, .source = "package p\n\ntype _ func[T any]()\n" },
    .{ .offsets = &.{23}, .source = "package p\n\ntype _ func[]()\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar _ = func[T any]() {}\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nfunc f(a ...int, b int) {}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f(a, b ...int, c int) {}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc f(...int, int) {}\n" },
    .{
        .offsets = &.{ 46, 51 },
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x := <-c, <-d:\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 45, 50 },
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x = <-c, <-d:\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 49, 54 },
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x, y := <-c, <-d:\n\t}\n}\n",
    },
    .{
        .offsets = &.{38},
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase <-c, <-d:\n\t}\n}\n",
    },
    .{
        .offsets = &.{45},
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x = <-c, y:\n\t}\n}\n",
    },
    .{
        .offsets = &.{46},
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x := <-c, y:\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 45, 50 },
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x = <-c, f():\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 45, 47, 53 },
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase x = <-c, <-d, e:\n\t}\n}\n",
    },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = 1__0\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar a = 1_\n" },
    .{ .offsets = &.{ 21, 22 }, .source = "package p\n\nvar a = 0x_\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nvar a = 1_.5\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = 1._5\n" },
    .{ .offsets = &.{ 20, 21 }, .source = "package p\n\nvar a = 0_x1\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar a = 1e_1\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar a = 0b1__0\n" },
    .{ .offsets = &.{ 21, 32 }, .source = "package p\n\nvar a = 0x\nvar b = 0b\n" },
    .{ .offsets = &.{35}, .source = "package p\n\nfunc f() {\n\tfor ; ; x = range y {\n\t}\n}\n" },
    .{
        .offsets = &.{46},
        .source = "package p\n\nfunc f() {\n\tfor x := 0; x < 1; x = range y {\n\t}\n}\n",
    },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() {\n\tfor ; x == range y; {\n\t}\n}\n" },
    .{
        .offsets = &.{49},
        .source = "package p\n\nfunc f() {\n\tfor i := 0; i < n; i, j = range y {\n\t}\n}\n",
    },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tfor ; ; x <- range y {\n\t}\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tfor ; f(range y); {\n\t}\n}\n" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tfor x = range y; ; {\n\t}\n}\n" },
    .{
        .offsets = &.{43},
        .source = "package p\n\nfunc f() {\n\tfor i := 0; i < len(range y); i++ {\n\t}\n}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x <- y {\n\t}\n}\n" },
    .{
        .offsets = &.{ 27, 32 },
        .source = "package p\n\nfunc f() {\n\tfor x <- range y {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 27, 31 },
        .source = "package p\n\nfunc f() {\n\tfor x++ range y {\n\t}\n}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x += y {\n\t}\n}\n" },
    .{
        .offsets = &.{ 27, 32 },
        .source = "package p\n\nfunc f() {\n\tfor x += range y {\n\t}\n}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tfor x, y += z {\n\t}\n}\n" },
    .{
        .offsets = &.{ 27, 35 },
        .source = "package p\n\nfunc f() {\n\tfor x, y += range z {\n\t}\n}\n",
    },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x <- y {\n\t}\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tif x += range y {\n\t}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tswitch x += y {\n\t}\n}\n" },
    .{
        .offsets = &.{ 30, 35 },
        .source = "package p\n\nfunc f() {\n\tswitch x += range y {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 27, 32 },
        .source = "package p\n\nfunc f() {\n\tfor x -= range y {\n\t}\n}\n",
    },
    .{ .offsets = &.{29}, .source = "package p\n\ntype T struct{ x [...]int }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\ntype T struct{ x [...][2]int }\n" },
    .{ .offsets = &.{ 18, 21 }, .source = "package p\n\nfunc f[P [...]int]() {}\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nvar f func(x [...]int)\n" },
    .{ .offsets = &.{34}, .source = "package p\n\ntype I interface{ M(x [...]int) }\n" },
    .{ .source = "package p\n\nvar y = f([...]int{1})\n" },
    .{ .source = "package p\n\nvar x = [...]int{1, 2}\n" },
    .{ .source = "package p\n\nfunc f(x [][...]int) {}\n" },
    .{ .source = "package p\n\nfunc f(x [4]int) {}\n" },
    .{ .source = "package p\n\ntype T struct{ a, b [...]int }\n" },
    .{ .source = "package p\n\ntype T [...]int\n" },
    .{ .source = "package p\n\nfunc f([...]int) {}\n" },
    .{ .source = "package p\n\nvar x [...]int\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nfunc f(x [...]int) {}\n" },
    .{ .offsets = &.{ 25, 28 }, .source = "package p\n\nfunc f(x int, y [...]int) {}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nfunc f(a, b [...]int) {}\n" },
    .{
        .offsets = &.{ 24, 35, 42, 43 },
        .source = "package p\n\nfunc f() (x [...]int) { return }\n",
    },
    .{ .offsets = &.{ 18, 21 }, .source = "package p\n\ntype T[P [...]int] int\n" },
    .{ .offsets = &.{26}, .source = "package p\n\ntype F func(x [...]int)\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nvar f = func(x [...]int) {}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f[P any](x [...]P) {}\n" },
    .{ .source = "package p\n\nfunc f(x map[int][...]int) {}\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nfunc (r [...]int) m() {}\n" },
    .{ .source = "package p\n\ntype T struct{ x [2][...]int }\n" },
    .{ .source = "package p\n\nfunc f(x *[...]int) {}\n" },
    .{ .source = "package p\n\nfunc f() [...]int { return x }\n" },
    .{ .offsets = &.{ 25, 28 }, .source = "package p\n\ntype T[P any, Q [...]int] int\n" },
    .{ .offsets = &.{ 26, 27 }, .source = "package p\n\ntype T struct{ [...]int }\n" },
    .{ .source = "package p\n\nfunc f(x ...[...]int) {}\n" },
    .{
        .source = "package p\n\nfunc f(c chan int) {\n\tvar x int\n\tx = <-chan<- int(c)\n" ++
            "\t_ = x\n}\n",
    },
    .{
        .source = "package p\n\nfunc f(c chan int) {\n\tvar x chan int\n" ++
            "\tx = <-chan<- chan int(c)\n\t_ = x\n}\n",
    },
    .{
        .offsets = &.{45},
        .source = "package p\n\nfunc f(c chan int) {\n\tx := (<-chan<- int)(c)\n\t_ = x\n}\n",
    },
    .{
        .offsets = &.{51},
        .source = "package p\n\nfunc f(c chan int) {\n\tgo <-chan int(c)()\n}\n",
    },
    .{
        .offsets = &.{54},
        .source = "package p\n\nfunc f(c chan int) {\n\tdefer <-chan int(c)()\n}\n",
    },
    .{ .source = "package p\n\nfunc f(c chan int) {\n\tx := <-chan int(nil)\n\t_ = x\n}\n" },
    .{ .source = "package p\n\nfunc f(c chan int) {\n\tx := (<-chan int)(c)\n\t_ = x\n}\n" },
    .{
        .source = "package p\n\nfunc f(c chan chan int) {\n\tx := (<-chan<- chan int)(c)\n" ++
            "\t_ = x\n}\n",
    },
    .{ .source = "package p\n\nvar y = make(<-chan <-chan int)\n" },
    .{ .source = "package p\n\nvar y <-chan <-chan int\n" },
    .{ .source = "package p\n\nfunc g(x <-chan <-chan int) {}\n" },
    .{ .source = "package p\n\nvar y = []<-chan <-chan int{}\n" },
    .{ .source = "package p\n\nvar y = (chan<- <-chan int)(nil)\n" },
    .{ .source = "package p\n\nvar y = (<-chan chan<- int)(nil)\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f(a, b ... int) {}\n" },
    .{ .offsets = &.{ 36, 37, 39 }, .source = "package p\n\nvar x func(f[int, string](1))\n" },
    .{
        .offsets = &.{ 60, 61 },
        .source = "package p\n\nfunc f() {\n\tswitch func() **any { return nil } { g() }\n}\n",
    },
    .{ .offsets = &.{15}, .source = "package example.com/what\n" },
    .{ .offsets = &.{44}, .source = "package p\ntype T struct{}\nfunc f() { if T{} == T{} {} }\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() {\n\tif T{}[0] == 1 {\n\t}\n}\n" },
    .{ .offsets = &.{ 23, 24 }, .source = "package p\n\nvar x = s[:2,]\n" },
    .{ .offsets = &.{35}, .source = "package p\n\nfunc f() {\n\tif x == T{} {\n\t}\n}\n" },
    .{ .offsets = &.{ 24, 26 }, .source = "package p\n\nvar x = s[1:2, 3]\n" },
    .{ .offsets = &.{ 26, 28 }, .source = "package p\n\nvar x = s[1:2:3, 4]\n" },
    .{ .offsets = &.{ 33, 34 }, .source = "package p\n\nfunc f() {\n\t_ = m[a, b:c]\n}\n" },
    .{ .offsets = &.{ 28, 29 }, .source = "package p\n\nvar x = s[a, b, c:d]\n" },
    .{ .offsets = &.{34}, .source = "package p\n\ntype S struct{ f [a, b]int }\n" },
    .{ .offsets = &.{37}, .source = "package p\n\ntype S struct{ f [a, b, c]string }\n" },
    .{ .offsets = &.{ 16, 23 }, .source = "package p\n\nvar\n\nimport \"fmt\"\n" },
    .{ .offsets = &.{ 25, 26 }, .source = "package p\n\nvar x = s[a, b:]\n" },
    .{ .offsets = &.{ 21, 23, 24 }, .source = "package p\n\ntype T[N+1, M] int\n" },
    .{ .offsets = &.{21}, .source = "package p\nvar v = (<-<-chan int)(nil)\n" },
    .{ .offsets = &.{ 29, 31, 34 }, .source = "package p\n\nfunc f() {\nselect ; {}\n}\n" },
    .{
        .offsets = &.{ 38, 44, 46, 48 },
        .source = "package p\n\nfunc f() {\n\tswitch x := 1\n\ty := 2\n\tx {\n\t}\n}\n",
    },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() {\n\tif x := T{}; x {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nvar v = (<-chan<- int)(nil)\n" },
    .{ .offsets = &.{ 19, 20 }, .source = "package p\n\nvar s []\nint\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nvar x = s[1:,]\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tx := a - --b\n\t_ = x\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\nswitch ; ; {}\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tfor x\n\t{\n\t}\n}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nvar _ = g(1...)\n" },
    .{
        .offsets = &.{ 50, 51, 55 },
        .source = "package p\n\nfunc h() { return [4]func()(f[int, p.T](1).f) }\n",
    },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f() {\n\timport \"fmt\"\n}\n" },
    .{ .offsets = &.{ 24, 25 }, .source = "package p\n\nvar x = s[1, :]\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nfunc f[P (~int)]() {}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nvar x func(f[int](1))\n" },
    .{
        .offsets = &.{ 32, 40, 42 },
        .source = "package p\n\nfunc f(x int) {\n\tgo x\n\tdefer (x)\n}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tgo x\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\t_ = s[1:2:]\n}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nconst c = 1\n\nimport ()\n" },
    .{ .offsets = &.{25}, .source = "package p\n\n//line x.go:1:0\nvar a = 1\n" },
    .{ .offsets = &.{25}, .source = "package p\n\n//line x.go:1:1073741825\nvar a = 1\n" },
    .{ .offsets = &.{19}, .source = "package p\n\n//line :\nvar a = 1\n" },
    .{ .offsets = &.{33}, .source = "package p\n\nvar a = 1 /*line x.go:\n0*/\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:+5\nvar a = 1\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:-1\nvar a = 1\n" },
    .{ .offsets = &.{12}, .source = "//line x.go:0\npackage p\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:0x10\nvar a = 1\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:1 \nvar a = 1\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:1073741825\nvar a = 1\n" },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:1_0\nvar a = 1\n" },
    .{
        .offsets = &.{23},
        .source = "package p\n\n//line x.go:99999999999999999999999\nvar a = 1\n",
    },
    .{ .offsets = &.{23}, .source = "package p\n\n//line x.go:abc\nvar a = 1\n" },
    .{ .offsets = &.{ 28, 30 }, .source = "package p\n\nfunc f() {\n\tg(0b1...)\n}\n" },
    .{ .offsets = &.{ 28, 30 }, .source = "package p\n\nfunc f() {\n\tg(0o7...)\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t_ = s[1::3]\n}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nfunc (r\n\t*T) M() {}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nvar x func(x [a, b]int)\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f() {\nif ; {}\n}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\ntype T[N*2, M] int\n" },
    .{ .offsets = &.{ 25, 33 }, .source = "package p\n\nfunc g[P any, Q [a, b]int]() {}\n" },
    .{ .offsets = &.{ 18, 26 }, .source = "package p\n\ntype T[P [a, b]int] int\n" },
    .{ .offsets = &.{20}, .source = "package p\n\ntype T[10,] struct{}\n" },
    .{ .offsets = &.{29}, .source = "package p\nfunc f() {\n\tif true\n\t{\n\t}\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f(a int, b) {}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f(a, b int, c, d) {}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f() (a ...int) {}\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nfunc f() (int, ...int) {}\n" },
    .{ .offsets = &.{35}, .source = "package p\n\ntype I interface{ int | }\n" },
    .{ .offsets = &.{31}, .source = "package p\n\ntype I interface{ ~ }\n" },
    .{ .offsets = &.{46}, .source = "package p\n\ntype I interface{ ~int | ~string | }\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\tif var x = 1; x {\n\t}\n}\n" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tif a {\n\t} else g()\n}\n" },
    .{ .offsets = &.{39}, .source = "package p\n\nfunc f() {\n\tif a {\n\t} else\n\tg()\n}\n" },
    .{
        .offsets = &.{38},
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase a, b, c := <-d:\n\t}\n}\n",
    },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tselect {\n\tcase a, b:\n\t}\n}\n" },
    .{ .offsets = &.{18}, .source = "package p\n\nimport 1\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nimport x\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nimport x 1\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nimport (\n\t\"a\"\n\t1\n)\n" },
    .{ .offsets = &.{20}, .source = "package p\n\nfunc f()\n{\n}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nfunc f() int\n{\n}\n" },
    .{ .source = "package _\n" },
    .{ .offsets = &.{ 0, 7 }, .source = "import \"a\"\n" },
    .{ .offsets = &.{8}, .source = "package\n" },
    .{ .offsets = &.{9}, .source = "package p.q\n" },
    .{ .offsets = &.{10}, .source = "package p;;\n" },
    .{ .offsets = &.{10}, .source = "package p x\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x = \"a\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x = 'ab'\n" },
    .{ .offsets = &.{11}, .source = "package p\n\n/* open\n" },
    .{ .offsets = &.{11}, .source = "package p\n\nx = 1\n" },
    .{ .offsets = &.{22}, .source = "package p\n\nfunc f() {\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f() { g(\n" },
    .{ .offsets = &.{27}, .source = "package p\n\ntype T struct {\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nfunc\n" },
    .{ .offsets = &.{16}, .source = "package p\n\ntype\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nvar x =\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tvar a, b\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\ta := b := c\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\ta, b := <-c, d\n}\n" },
    .{ .offsets = &.{39}, .source = "package p\n\nfunc f() {\n\tfor a := range b, c {\n\t}\n}\n" },
    .{
        .offsets = &.{42},
        .source = "package p\n\nfunc f() {\n\tfor a, b := range c; ; {\n\t}\n}\n",
    },
    .{ .source = "package p\n\nfunc f() {\n\tswitch a, b := 1, 2; {\n\t}\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tL:\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\tL: }\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\tgoto 1\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tbreak L M\n}\n" },
    .{ .offsets = &.{35}, .source = "package p\n\nfunc f() {\n\tfallthrough L\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tx++ + 1\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() {\n\tx = y = z\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\treturn a b\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f() {\n\ta b\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\t\"a\" \"b\"\n}\n" },
    .{ .offsets = &.{ 23, 28 }, .source = "package p\n\nfunc f() {\n\tcase a:\n}\n" },
    .{ .offsets = &.{ 23, 30 }, .source = "package p\n\nfunc f() {\n\tdefault:\n}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc f() {\n\telse {\n\t}\n}\n" },
    .{ .offsets = &.{ 33, 38 }, .source = "package p\n\nfunc f() {\n\tswitch {\n\tx\n\t}\n}\n" },
    .{ .offsets = &.{ 33, 38 }, .source = "package p\n\nfunc f() {\n\tselect {\n\tx\n\t}\n}\n" },
    .{ .offsets = &.{39}, .source = "package p\n\nfunc f() {\n\tswitch {\n\tcase a\n\t}\n}\n" },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tswitch {\n\tcase a, :\n\t}\n}\n" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tx := []int{1, 2\n}\n" },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tx := []int{1 2}\n}\n" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tx := []int{\n\t\t1\n\t}\n}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nfunc f() {\n\tg(a b)\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\n\nfunc f() {\n\tg(\n\t\ta\n\t)\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tg(a...,)\n}\n" },
    .{ .offsets = &.{ 31, 32 }, .source = "package p\n\nfunc f() {\n\tg(a..., b)\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tg(a, b...)\n}\n" },
    .{ .source = "package p\n\nfunc f() {\n\tx := map[string]int{\"a\": 1, \"b\"}\n}\n" },
    .{ .offsets = &.{45}, .source = "package p\n\nfunc f() {\n\tx := T{a: {b: 1}, c: d: e}\n}\n" },
    .{ .offsets = &.{19}, .source = "package p\n\nconst (\n" },
    .{ .source = "package p\n\nconst (\n\ta = iota\n\tb\n\tc int = 1\n)\n" },
    .{ .source = "package p\n\nvar ()\n" },
    .{ .source = "package p\n\ntype ()\n" },
    .{ .source = "package p\n\ntype (\n\tA int\n\tB = string\n)\n" },
    .{ .source = "package p\n\nvar a, b = 1, 2; var c int\n" },
    .{ .source = "package p\n\nfunc (t T) m() {}\n\nfunc (T) n()\n" },
    .{ .source = "package p\n\nfunc (a, b T) m() {}\n" },
    .{ .source = "package p\n\nfunc () m() {}\n" },
    .{ .offsets = &.{23}, .source = "package p\n\nfunc (t T) m[P any]() {}\n" },
    .{ .source = "package p\n\nfunc (t T,) m() {}\n" },
    .{
        .source = "package p\n\n" ++
            "func f[P any, Q interface{ ~int }](p P) (q Q, err error) { return }\n",
    },
    .{ .offsets = &.{ 29, 30 }, .source = "package p\n\nfunc f() {\n\tgo x.\n}\n" },
    .{ .offsets = &.{ 32, 33 }, .source = "package p\n\nfunc f() {\n\tdefer x.\n}\n" },
    .{ .offsets = &.{ 28, 29 }, .source = "package p\n\nfunc f() {\n\tgo x.\"abc\"\n}\n" },
    .{ .offsets = &.{ 30, 31 }, .source = "package p\n\nfunc f() {\n\tgo x.\n\treturn\n}\n" },
    .{ .offsets = &.{ 30, 33 }, .source = "package p\n\nfunc f() {\n\tgo x + )\n\treturn\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tgo x + []\n}\n" },
    .{ .offsets = &.{ 30, 31 }, .source = "package p\n\nfunc f() {\n\tgo x[1 foo\n}\n" },
    .{ .offsets = &.{ 26, 28, 29, 32 }, .source = "package p\n\nfunc f() {\n\tgo (x foo)\n}\n" },
    .{ .offsets = &.{ 29, 33 }, .source = "package p\n\nfunc f() {\n\tdefer (f()\n}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f() {\n\tgo []\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tgo map[k]\n}\n" },
    .{ .offsets = &.{ 31, 32 }, .source = "package p\n\nfunc f() {\n\tgo x.(T foo\n}\n" },
    .{ .offsets = &.{47}, .source = "package p\n\nfunc f() {\n\tdefer func() (int) { a }\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nfunc f() {\n\tdefer -\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\n\nfunc f() {\n\tgo func()\n}\n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() {\n\tgo func() { " },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tgo func() { a" },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tgo func() { a;" },
    .{ .offsets = &.{ 35, 36 }, .source = "package p\n\nfunc f() {\n\tgo func() { a, bcd;" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tgo func() { f();" },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tgo func() { x--;" },
    .{ .offsets = &.{44}, .source = "package p\n\nfunc f() {\n\tgo func() { x := 1, 2" },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tgo func() { c <- v;" },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tgo func() { return;" },
    .{ .offsets = &.{47}, .source = "package p\n\nfunc f() {\n\tgo func() { return a, bc" },
    .{ .offsets = &.{40}, .source = "package p\n\nfunc f() {\n\tgo func() { break;" },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tgo func() { goto L" },
    .{ .offsets = &.{40}, .source = "package p\n\nfunc f() {\n\tgo func() { goto 5" },
    .{ .offsets = &.{39}, .source = "package p\n\nfunc f() {\n\tgo func() { L: }" },
    .{ .offsets = &.{39}, .source = "package p\n\nfunc f() {\n\tgo func() { L: x;" },
    .{ .offsets = &.{ 38, 39, 40 }, .source = "package p\n\nfunc f() {\n\tgo func() { a.b: c" },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tgo func() { ;" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() {\n\tgo func() { \n" },
    .{ .offsets = &.{34}, .source = "package p\n\nfunc f() {\n\tgo func() { \n\t// c\n" },
    .{ .offsets = &.{35}, .source = "package p\n\nfunc f() {\n\tgo func() { )   return" },
    .{ .offsets = &.{44}, .source = "package p\n\nfunc f() {\n\tgo func() { var a int;" },
    .{ .offsets = &.{44}, .source = "package p\n\nfunc f() {\n\tgo func() { var a = 1" },
    .{ .offsets = &.{48}, .source = "package p\n\nfunc f() {\n\tgo func() { var ( a int ); " },
    .{
        .offsets = &.{57},
        .source = "package p\n\nfunc f() {\n\tgo func() { type T struct{ a int }",
    },
    .{ .offsets = &.{44}, .source = "package p\n\nfunc f() {\n\tgo func() { type T = " },
    .{ .offsets = &.{46}, .source = "package p\n\nfunc f() {\n\tgo func() { const a = 1" },
    .{ .offsets = &.{40}, .source = "package p\n\nfunc f() {\n\tgo func() { { a }; " },
    .{ .offsets = &.{38}, .source = "package p\n\nfunc f() {\n\tgo func() { { a " },
    .{ .offsets = &.{36}, .source = "package p\n\nfunc f() {\n\tgo func() { { " },
    .{ .offsets = &.{43}, .source = "package p\n\nfunc f() {\n\tgo func() { if x { a " },
    .{ .offsets = &.{52}, .source = "package p\n\nfunc f() {\n\tgo func() { if x { a } else  foo" },
    .{
        .offsets = &.{59},
        .source = "package p\n\nfunc f() {\n\tgo func() { if x { a } else if y { b ",
    },
    .{ .offsets = &.{42}, .source = "package p\n\nfunc f() {\n\tgo func() { for { a " },
    .{
        .offsets = &.{45},
        .source = "package p\n\nfunc f() {\n\tgo func() { for a, b, c := range x { d }",
    },
    .{
        .offsets = &.{56},
        .source = "package p\n\nfunc f() {\n\tgo func() { switch x { case 1: a ",
    },
    .{
        .offsets = &.{57},
        .source = "package p\n\nfunc f() {\n\tgo func() { switch x { case 1: a }",
    },
    .{ .offsets = &.{55}, .source = "package p\n\nfunc f() {\n\tgo func() { select { case <-c: a" },
    .{ .offsets = &.{41}, .source = "package p\n\nfunc f() {\n\tgo func() { go f();" },
    .{ .offsets = &.{ 37, 39 }, .source = "package p\n\nfunc f() {\n\tgo func() { go x;" },
    .{ .offsets = &.{ 38, 42 }, .source = "package p\n\nfunc f() {\n\tgo func() { go (f());" },
    .{ .offsets = &.{ 40, 41, 43 }, .source = "package p\n\nfunc f() {\n\tgo func() { defer (x)" },
    .{ .offsets = &.{37}, .source = "package p\n\nfunc f() {\n\tgo func() { go func() { a" },
    .{ .offsets = &.{52}, .source = "package p\n\nfunc f() {\n\tgo func() { x := func() { a }" },
    .{ .offsets = &.{47}, .source = "package p\n\nfunc f() {\n\tgo func() { f(func() { a" },
    .{ .offsets = &.{52}, .source = "package p\n\nfunc f() {\n\tgo func() { return func() { a" },
    .{
        .offsets = &.{ 40, 42 },
        .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\ta(b\n\t}()\n\tc()\n}\n",
    },
    .{
        .offsets = &.{56},
        .source = "package p\n\nfunc f() {\n\tdefer func() {\n\t\tif a {\n\t\t\tb()\n\t}()\n" ++
            "\tc()\n}\n",
    },
    .{
        .offsets = &.{ 42, 58 },
        .source = "package p\n\nfunc f() {\n\tgo func() {\n\t\tdefer func() {\n\t\t\ta()\n",
    },
    .{ .offsets = &.{26}, .source = "package p\n\nvar x = <-chan\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nvar x = <-chan )\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nvar x = <-chan ] int(y)\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nvar x = <-chan + y\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nvar x = <-chan<-\n" },
    .{ .offsets = &.{ 25, 28 }, .source = "package p\n\nvar x = <-chan<- + y\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nvar x = <-<-chan\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nvar x = (<-chan)(y)\n" },
    .{ .offsets = &.{30}, .source = "package p\n\nfunc f() {\n\t<-chan\n}\n" },
    .{ .offsets = &.{35}, .source = "package p\n\nfunc f() {\n\tx := <-chan\n}\n" },
    .{ .offsets = &.{ 25, 33, 36 }, .source = "package p\n\nfunc f(P int, (p), q, ...)\n" },
    .{ .offsets = &.{ 25, 33 }, .source = "package p\n\nfunc f(P int, (p), q, ...T)\n" },
    .{ .source = "package p\n\nfunc f((p), q, ...T)\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nfunc f(P int, q, ...T)\n" },
    .{ .source = "package p\n\nfunc f(q, ...T)\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f(P int, (p), ...T)\n" },
    .{ .offsets = &.{ 24, 32 }, .source = "package p\n\nfunc (P int, (p), q, ...T) f()\n" },
    .{ .offsets = &.{ 28, 36 }, .source = "package p\n\nfunc f() (P int, (p), q, ...T)\n" },
    .{ .offsets = &.{ 14, 15 }, .source = "package p\nfunc:$\n" },
    .{
        .offsets = &.{43},
        .source = "package p\n\nfunc f() {\n\tswitch x {\n\tcase 1: $\n\t\ta()\n\t}\n}\n",
    },
    .{ .offsets = &.{ 25, 27 }, .source = "package p\n\nfunc f() {\nL: $ #\n\ta()\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\n\nfunc f() {\n\ta $\n\tb()\n}\n" },
};

const shapes = [_]Shape{
    .{
        .source = "package p\n\nvar x = func() int(f)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..32
        \\    value_spec 15..32
        \\      ident 15..16
        \\      call_expr 19..32
        \\        func_type 19..29
        \\          field_list 23..25
        \\          field_list 26..29
        \\            field 26..29
        \\              ident 26..29
        \\        ident 30..31
        ,
    },
    .{
        .source = "package p\n\nvar x = func() chan int(x)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..37
        \\    value_spec 15..37
        \\      ident 15..16
        \\      call_expr 19..37
        \\        func_type 19..34
        \\          field_list 23..25
        \\          field_list 26..34
        \\            field 26..34
        \\              chan_type 26..34
        \\                ident 31..34
        \\        ident 35..36
        ,
    },
    .{
        .source = "package p\n\nvar x = <-chan int(nil)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    value_spec 15..34
        \\      ident 15..16
        \\      unary_expr 19..34
        \\        call_expr 21..34
        \\          chan_type 21..29
        \\            ident 26..29
        \\          ident 30..33
        ,
    },
    .{
        .source = "package p\n\nvar x = <-chan<- int(c)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    value_spec 15..34
        \\      ident 15..16
        \\      unary_expr 19..34
        \\        call_expr 21..34
        \\          chan_type 21..31
        \\            ident 28..31
        \\          ident 32..33
        ,
    },
    .{
        .source = "package p\n\nvar y = (<-chan <-chan int)(nil)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..43
        \\    value_spec 15..43
        \\      ident 15..16
        \\      call_expr 19..43
        \\        paren_expr 19..38
        \\          chan_type 20..37
        \\            chan_type 27..37
        \\              ident 34..37
        \\        ident 39..42
        ,
    },
    .{
        .source = "package p\n\nvar y = (<-chan <-chan <-chan int)(nil)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..50
        \\    value_spec 15..50
        \\      ident 15..16
        \\      call_expr 19..50
        \\        paren_expr 19..45
        \\          chan_type 20..44
        \\            chan_type 27..44
        \\              chan_type 34..44
        \\                ident 41..44
        \\        ident 46..49
        ,
    },
    .{
        .source = "package p\n\nvar y chan<- chan<- int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    value_spec 15..34
        \\      ident 15..16
        \\      chan_type 17..34
        \\        chan_type 24..34
        \\          ident 31..34
        ,
    },
    .{
        .source = "package p\n\nvar y chan (<-chan int)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    value_spec 15..34
        \\      ident 15..16
        \\      chan_type 17..34
        \\        paren_expr 22..34
        \\          chan_type 23..33
        \\            ident 30..33
        ,
    },
    .{
        .source = "package p\n\nvar y <-chan (chan<- int)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..36
        \\    value_spec 15..36
        \\      ident 15..16
        \\      chan_type 17..36
        \\        paren_expr 24..36
        \\          chan_type 25..35
        \\            ident 32..35
        ,
    },
    .{
        .source = "package p\n\ntype T [N]int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..24
        \\    type_spec 16..24
        \\      ident 16..17
        \\      array_type 18..24
        \\        ident 19..20
        \\        ident 21..24
        ,
    },
    .{
        .source = "package p\n\ntype T []int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..23
        \\    type_spec 16..23
        \\      ident 16..17
        \\      array_type 18..23
        \\        ident 20..23
        ,
    },
    .{
        .source = "package p\n\ntype T [P * C]int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..28
        \\    type_spec 16..28
        \\      ident 16..17
        \\      array_type 18..28
        \\        binary_expr 19..24
        \\          ident 19..20
        \\          ident 23..24
        \\        ident 25..28
        ,
    },
    .{
        .source = "package p\n\ntype T [P(C)]int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..27
        \\    type_spec 16..27
        \\      ident 16..17
        \\      array_type 18..27
        \\        call_expr 19..23
        \\          ident 19..20
        \\          ident 21..22
        \\        ident 24..27
        ,
    },
    .{
        .source = "package p\n\ntype T[P *C] struct{}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..32
        \\    type_spec 16..32
        \\      ident 16..17
        \\      array_type 17..32
        \\        binary_expr 18..22
        \\          ident 18..19
        \\          ident 21..22
        \\        struct_type 24..32
        \\          field_list 30..32
        ,
    },
    .{
        .source = "package p\n\ntype T[P *C, Q any] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    type_spec 16..34
        \\      ident 16..17
        \\      field_list 17..30
        \\        field 18..22
        \\          ident 18..19
        \\          star_expr 20..22
        \\            ident 21..22
        \\        field 24..29
        \\          ident 24..25
        \\          ident 26..29
        \\      ident 31..34
        ,
    },
    .{
        .source = "package p\n\ntype T[P (C)] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..28
        \\    type_spec 16..28
        \\      ident 16..17
        \\      array_type 17..28
        \\        call_expr 18..23
        \\          ident 18..19
        \\          ident 21..22
        \\        ident 25..28
        ,
    },
    .{
        .source = "package p\n\ntype T[P *C | D] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..31
        \\    type_spec 16..31
        \\      ident 16..17
        \\      array_type 17..31
        \\        binary_expr 18..26
        \\          binary_expr 18..22
        \\            ident 18..19
        \\            ident 21..22
        \\          ident 25..26
        \\        ident 28..31
        ,
    },
    .{
        .source = "package p\n\ntype T[P *struct{}] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..34
        \\    type_spec 16..34
        \\      ident 16..17
        \\      field_list 17..30
        \\        field 18..29
        \\          ident 18..19
        \\          star_expr 20..29
        \\            struct_type 21..29
        \\              field_list 27..29
        \\      ident 31..34
        ,
    },
    .{
        .source = "package p\n\ntype T[P any, Q interface{ *P }] = []P\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..49
        \\    type_spec 16..49
        \\      ident 16..17
        \\      field_list 17..43
        \\        field 18..23
        \\          ident 18..19
        \\          ident 20..23
        \\        field 25..42
        \\          ident 25..26
        \\          interface_type 27..42
        \\            field_list 36..42
        \\              field 38..40
        \\                star_expr 38..40
        \\                  ident 39..40
        \\      array_type 46..49
        \\        ident 48..49
        ,
    },
    .{
        .source = "package p\n\ntype T[P, Q ~int | ~string] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..42
        \\    type_spec 16..42
        \\      ident 16..17
        \\      field_list 17..38
        \\        field 18..37
        \\          ident 18..19
        \\          ident 21..22
        \\          binary_expr 23..37
        \\            unary_expr 23..27
        \\              ident 24..27
        \\            unary_expr 30..37
        \\              ident 31..37
        \\      ident 39..42
        ,
    },
    .{
        .source = "package p\n\ntype T[P C[P]] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..29
        \\    type_spec 16..29
        \\      ident 16..17
        \\      field_list 17..25
        \\        field 18..24
        \\          ident 18..19
        \\          index_expr 20..24
        \\            ident 20..21
        \\            ident 22..23
        \\      ident 26..29
        ,
    },
    .{
        .source = "package p\n\ntype T[P [2]int] int\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..31
        \\    type_spec 16..31
        \\      ident 16..17
        \\      field_list 17..27
        \\        field 18..26
        \\          ident 18..19
        \\          array_type 20..26
        \\            basic_lit 21..22
        \\            ident 23..26
        \\      ident 28..31
        ,
    },
    .{
        .source = "package p\n\nfunc f[P any, Q P](a P, b ...Q) (c P, err error) {\n\treturn\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..71
        \\    func_type 11..59
        \\      ident 16..17
        \\      field_list 17..29
        \\        field 18..23
        \\          ident 18..19
        \\          ident 20..23
        \\        field 25..28
        \\          ident 25..26
        \\          ident 27..28
        \\      field_list 29..42
        \\        field 30..33
        \\          ident 30..31
        \\          ident 32..33
        \\        field 35..41
        \\          ident 35..36
        \\          ellipsis 37..41
        \\            ident 40..41
        \\      field_list 43..59
        \\        field 44..47
        \\          ident 44..45
        \\          ident 46..47
        \\        field 49..58
        \\          ident 49..52
        \\          ident 53..58
        \\    block_stmt 60..71
        \\      return_stmt 63..69
        ,
    },
    .{
        .source = "package p\n\nfunc (r *T[P]) m(int, []string) error\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..48
        \\    func_type 11..48
        \\      field_list 16..25
        \\        field 17..24
        \\          ident 17..18
        \\          star_expr 19..24
        \\            index_expr 20..24
        \\              ident 20..21
        \\              ident 22..23
        \\      ident 26..27
        \\      field_list 27..42
        \\        field 28..31
        \\          ident 28..31
        \\        field 33..41
        \\          array_type 33..41
        \\            ident 35..41
        \\      field_list 43..48
        \\        field 43..48
        \\          ident 43..48
        ,
    },
    .{
        .source = "package p\n\nfunc f(a, b int, T [2]int, c T[int]) {}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..50
        \\    func_type 11..47
        \\      ident 16..17
        \\      field_list 17..47
        \\        field 18..26
        \\          ident 18..19
        \\          ident 21..22
        \\          ident 23..26
        \\        field 28..36
        \\          ident 28..29
        \\          array_type 30..36
        \\            basic_lit 31..32
        \\            ident 33..36
        \\        field 38..46
        \\          ident 38..39
        \\          index_expr 40..46
        \\            ident 40..41
        \\            ident 42..45
        \\    block_stmt 48..50
        ,
    },
    .{
        .source = "package p\n\nfunc f(T[int], p.T[int], []T)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..40
        \\    func_type 11..40
        \\      ident 16..17
        \\      field_list 17..40
        \\        field 18..24
        \\          index_expr 18..24
        \\            ident 18..19
        \\            ident 20..23
        \\        field 26..34
        \\          index_expr 26..34
        \\            selector_expr 26..29
        \\              ident 26..27
        \\              ident 28..29
        \\            ident 30..33
        \\        field 36..39
        \\          array_type 36..39
        \\            ident 38..39
        ,
    },
    .{
        .source = "package p\n\nfunc f(a.b, *c.d, func(int) (x int), ...int)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..55
        \\    func_type 11..55
        \\      ident 16..17
        \\      field_list 17..55
        \\        field 18..21
        \\          selector_expr 18..21
        \\            ident 18..19
        \\            ident 20..21
        \\        field 23..27
        \\          star_expr 23..27
        \\            selector_expr 24..27
        \\              ident 24..25
        \\              ident 26..27
        \\        field 29..46
        \\          func_type 29..46
        \\            field_list 33..38
        \\              field 34..37
        \\                ident 34..37
        \\            field_list 39..46
        \\              field 40..45
        \\                ident 40..41
        \\                ident 42..45
        \\        field 48..54
        \\          ellipsis 48..54
        \\            ident 51..54
        ,
    },
    .{
        .source = "package p\n\ntype S struct {\n\ta, b int\n\tc []int\n\td [2]int\n" ++
            "\te E[int]\n\tE[int, string]\n\t*F\n\tp.G `tag`\n\tH \"tag\"\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..107
        \\    type_spec 16..107
        \\      ident 16..17
        \\      struct_type 18..107
        \\        field_list 25..107
        \\          field 28..36
        \\            ident 28..29
        \\            ident 31..32
        \\            ident 33..36
        \\          field 38..45
        \\            ident 38..39
        \\            array_type 40..45
        \\              ident 42..45
        \\          field 47..55
        \\            ident 47..48
        \\            array_type 49..55
        \\              basic_lit 50..51
        \\              ident 52..55
        \\          field 57..65
        \\            ident 57..58
        \\            index_expr 59..65
        \\              ident 59..60
        \\              ident 61..64
        \\          field 67..81
        \\            index_list_expr 67..81
        \\              ident 67..68
        \\              ident 69..72
        \\              ident 74..80
        \\          field 83..85
        \\            star_expr 83..85
        \\              ident 84..85
        \\          field 87..96
        \\            selector_expr 87..90
        \\              ident 87..88
        \\              ident 89..90
        \\            basic_lit 91..96
        \\          field 98..105
        \\            ident 98..99
        \\            basic_lit 100..105
        ,
    },
    .{
        .source = "package p\n\ntype I interface {\n\tm()\n\tn(a int) (b, c int)\n\tE\n\tp.F\n" ++
            "\tG[int]\n\t~int | ~string\n\t*T | []T\n\tH[a.b, c] | d\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..114
        \\    type_spec 16..114
        \\      ident 16..17
        \\      interface_type 18..114
        \\        field_list 28..114
        \\          field 31..34
        \\            ident 31..32
        \\            func_type 32..34
        \\              field_list 32..34
        \\          field 36..55
        \\            ident 36..37
        \\            func_type 37..55
        \\              field_list 37..44
        \\                field 38..43
        \\                  ident 38..39
        \\                  ident 40..43
        \\              field_list 45..55
        \\                field 46..54
        \\                  ident 46..47
        \\                  ident 49..50
        \\                  ident 51..54
        \\          field 57..58
        \\            ident 57..58
        \\          field 60..63
        \\            selector_expr 60..63
        \\              ident 60..61
        \\              ident 62..63
        \\          field 65..71
        \\            index_expr 65..71
        \\              ident 65..66
        \\              ident 67..70
        \\          field 73..87
        \\            binary_expr 73..87
        \\              unary_expr 73..77
        \\                ident 74..77
        \\              unary_expr 80..87
        \\                ident 81..87
        \\          field 89..97
        \\            binary_expr 89..97
        \\              star_expr 89..91
        \\                ident 90..91
        \\              array_type 94..97
        \\                ident 96..97
        \\          field 99..112
        \\            binary_expr 99..112
        \\              index_list_expr 99..108
        \\                ident 99..100
        \\                selector_expr 101..104
        \\                  ident 101..102
        \\                  ident 103..104
        \\                ident 106..107
        \\              ident 111..112
        ,
    },
    .{
        .source = "package p\n\nvar x = a[b, c](d)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..29
        \\    value_spec 15..29
        \\      ident 15..16
        \\      call_expr 19..29
        \\        index_list_expr 19..26
        \\          ident 19..20
        \\          ident 21..22
        \\          ident 24..25
        \\        ident 27..28
        ,
    },
    .{
        .source = "package p\n\nvar x = a[b].c[d:e:f]\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..32
        \\    value_spec 15..32
        \\      ident 15..16
        \\      slice_expr 19..32
        \\        selector_expr 19..25
        \\          index_expr 19..23
        \\            ident 19..20
        \\            ident 21..22
        \\          ident 24..25
        \\        ident 26..27
        \\        ident 28..29
        \\        ident 30..31
        ,
    },
    .{
        .source = "package p\n\nvar x, y = a[:], a[b:]\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..33
        \\    value_spec 15..33
        \\      ident 15..16
        \\      ident 18..19
        \\      slice_expr 22..26
        \\        ident 22..23
        \\      slice_expr 28..33
        \\        ident 28..29
        \\        ident 30..31
        ,
    },
    .{
        .source = "package p\n\nvar x = a[:b][:c:d]\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..30
        \\    value_spec 15..30
        \\      ident 15..16
        \\      slice_expr 19..30
        \\        slice_expr 19..24
        \\          ident 19..20
        \\          ident 22..23
        \\        ident 26..27
        \\        ident 28..29
        ,
    },
    .{
        .source = "package p\n\nvar x = f(a, []int, map[K]V{}, b...)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..47
        \\    value_spec 15..47
        \\      ident 15..16
        \\      call_expr 19..47
        \\        ident 19..20
        \\        ident 21..22
        \\        array_type 24..29
        \\          ident 26..29
        \\        composite_lit 31..40
        \\          map_type 31..38
        \\            ident 35..36
        \\            ident 37..38
        \\        ident 42..43
        ,
    },
    .{
        .source = "package p\n\nvar x = T{a: 1, {2}, \"b\": {c: {}}, [2]int{}: x}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..58
        \\    value_spec 15..58
        \\      ident 15..16
        \\      composite_lit 19..58
        \\        ident 19..20
        \\        key_value_expr 21..25
        \\          ident 21..22
        \\          basic_lit 24..25
        \\        composite_lit 27..30
        \\          basic_lit 28..29
        \\        key_value_expr 32..44
        \\          basic_lit 32..35
        \\          composite_lit 37..44
        \\            key_value_expr 38..43
        \\              ident 38..39
        \\              composite_lit 41..43
        \\        key_value_expr 46..57
        \\          composite_lit 46..54
        \\            array_type 46..52
        \\              basic_lit 47..48
        \\              ident 49..52
        \\          ident 56..57
        ,
    },
    .{
        .source = "package p\n\nvar x = [...]T{{1}, {2}}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..35
        \\    value_spec 15..35
        \\      ident 15..16
        \\      composite_lit 19..35
        \\        array_type 19..25
        \\          ellipsis 20..23
        \\          ident 24..25
        \\        composite_lit 26..29
        \\          basic_lit 27..28
        \\        composite_lit 31..34
        \\          basic_lit 32..33
        ,
    },
    .{
        .source = "package p\n\nvar x = p.T[int]{}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..29
        \\    value_spec 15..29
        \\      ident 15..16
        \\      composite_lit 19..29
        \\        index_expr 19..27
        \\          selector_expr 19..22
        \\            ident 19..20
        \\            ident 21..22
        \\          ident 23..26
        ,
    },
    .{
        .source = "package p\n\nvar x = &T{}.a\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..25
        \\    value_spec 15..25
        \\      ident 15..16
        \\      unary_expr 19..25
        \\        selector_expr 20..25
        \\          composite_lit 20..23
        \\            ident 20..21
        \\          ident 24..25
        ,
    },
    .{
        .source = "package p\n\nvar x = -a*b + c.d<<e&^f\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..35
        \\    value_spec 15..35
        \\      ident 15..16
        \\      binary_expr 19..35
        \\        binary_expr 19..23
        \\          unary_expr 19..21
        \\            ident 20..21
        \\          ident 22..23
        \\        binary_expr 26..35
        \\          binary_expr 26..32
        \\            selector_expr 26..29
        \\              ident 26..27
        \\              ident 28..29
        \\            ident 31..32
        \\          ident 34..35
        ,
    },
    .{
        .source = "package p\n\nvar x = a || b && c == d\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..35
        \\    value_spec 15..35
        \\      ident 15..16
        \\      binary_expr 19..35
        \\        ident 19..20
        \\        binary_expr 24..35
        \\          ident 24..25
        \\          binary_expr 29..35
        \\            ident 29..30
        \\            ident 34..35
        ,
    },
    .{
        .source = "package p\n\nvar x = (((a)))\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..26
        \\    value_spec 15..26
        \\      ident 15..16
        \\      paren_expr 19..26
        \\        paren_expr 20..25
        \\          paren_expr 21..24
        \\            ident 22..23
        ,
    },
    .{
        .source = "package p\n\nvar x = *a.b[c]()\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..28
        \\    value_spec 15..28
        \\      ident 15..16
        \\      star_expr 19..28
        \\        call_expr 20..28
        \\          index_expr 20..26
        \\            selector_expr 20..23
        \\              ident 20..21
        \\              ident 22..23
        \\            ident 24..25
        ,
    },
    .{
        .source = "package p\n\nvar x = []byte(\"a\")[0]\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..33
        \\    value_spec 15..33
        \\      ident 15..16
        \\      index_expr 19..33
        \\        call_expr 19..30
        \\          array_type 19..25
        \\            ident 21..25
        \\          basic_lit 26..29
        \\        basic_lit 31..32
        ,
    },
    .{
        .source = "package p\n\nvar x = interface{ m() }(nil).(T)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..44
        \\    value_spec 15..44
        \\      ident 15..16
        \\      type_assert_expr 19..44
        \\        call_expr 19..40
        \\          interface_type 19..35
        \\            field_list 28..35
        \\              field 30..33
        \\                ident 30..31
        \\                func_type 31..33
        \\                  field_list 31..33
        \\          ident 36..39
        \\        ident 42..43
        ,
    },
    .{
        .source = "package p\n\nvar x = struct{ a int }{1}.a\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..39
        \\    value_spec 15..39
        \\      ident 15..16
        \\      selector_expr 19..39
        \\        composite_lit 19..37
        \\          struct_type 19..34
        \\            field_list 25..34
        \\              field 27..32
        \\                ident 27..28
        \\                ident 29..32
        \\          basic_lit 35..36
        \\        ident 38..39
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch y := x.(type) {\n" ++
            "\tcase nil, *T, func(int) string:\n\t\tg()\n\tdefault:\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..99
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..99
        \\      type_switch_stmt 23..97
        \\        assign_stmt 30..43
        \\          ident 30..31
        \\          type_assert_expr 35..43
        \\            ident 35..36
        \\        block_stmt 44..97
        \\          case_clause 47..84
        \\            ident 52..55
        \\            star_expr 57..59
        \\              ident 58..59
        \\            func_type 61..77
        \\              field_list 65..70
        \\                field 66..69
        \\                  ident 66..69
        \\              field_list 71..77
        \\                field 71..77
        \\                  ident 71..77
        \\            expr_stmt 81..84
        \\              call_expr 81..84
        \\                ident 81..82
        \\          case_clause 86..94
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch x.(type) + 1 {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..49
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..49
        \\      switch_stmt 23..47
        \\        binary_expr 30..42
        \\          type_assert_expr 30..38
        \\            ident 30..31
        \\          basic_lit 41..42
        \\        block_stmt 43..47
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch x := f(); x.(type) {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..55
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..55
        \\      type_switch_stmt 23..53
        \\        assign_stmt 30..38
        \\          ident 30..31
        \\          call_expr 35..38
        \\            ident 35..36
        \\        expr_stmt 40..48
        \\          type_assert_expr 40..48
        \\            ident 40..41
        \\        block_stmt 49..53
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch a, b := f(); {\n\tcase a > b:\n" ++
            "\t\tfallthrough\n\tcase true, false:\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..95
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..95
        \\      switch_stmt 23..93
        \\        assign_stmt 30..41
        \\          ident 30..31
        \\          ident 33..34
        \\          call_expr 38..41
        \\            ident 38..39
        \\        block_stmt 43..93
        \\          case_clause 46..71
        \\            binary_expr 51..56
        \\              ident 51..52
        \\              ident 55..56
        \\            branch_stmt 60..71
        \\          case_clause 73..90
        \\            ident 78..82
        \\            ident 84..89
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tswitch {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..36
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..36
        \\      switch_stmt 23..34
        \\        block_stmt 30..34
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor range x {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..41
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..41
        \\      range_stmt 23..39
        \\        ident 33..34
        \\        block_stmt 35..39
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := range x {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..46
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..46
        \\      range_stmt 23..44
        \\        ident 27..28
        \\        ident 38..39
        \\        block_stmt 40..44
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor a[0], b = range x {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..51
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..51
        \\      range_stmt 23..49
        \\        index_expr 27..31
        \\          ident 27..28
        \\          basic_lit 29..30
        \\        ident 33..34
        \\        ident 43..44
        \\        block_stmt 45..49
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..33
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..33
        \\      for_stmt 23..31
        \\        block_stmt 27..31
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor a {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..35
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..35
        \\      for_stmt 23..33
        \\        ident 27..28
        \\        block_stmt 29..33
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor ; ; {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..37
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..37
        \\      for_stmt 23..35
        \\        block_stmt 31..35
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor i := 0; i < n; i++ {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..52
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..52
        \\      for_stmt 23..50
        \\        assign_stmt 27..33
        \\          ident 27..28
        \\          basic_lit 32..33
        \\        binary_expr 35..40
        \\          ident 35..36
        \\          ident 39..40
        \\        inc_dec_stmt 42..45
        \\          ident 42..43
        \\        block_stmt 46..50
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tfor ; a; b() {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..42
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..42
        \\      for_stmt 23..40
        \\        ident 29..30
        \\        expr_stmt 32..35
        \\          call_expr 32..35
        \\            ident 32..33
        \\        block_stmt 36..40
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif x := g(); x > 0 {\n\t} else if y {\n\t\th()\n" ++
            "\t} else {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..79
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..79
        \\      if_stmt 23..77
        \\        assign_stmt 26..34
        \\          ident 26..27
        \\          call_expr 31..34
        \\            ident 31..32
        \\        binary_expr 36..41
        \\          ident 36..37
        \\          basic_lit 40..41
        \\        block_stmt 42..46
        \\        if_stmt 52..77
        \\          ident 55..56
        \\          block_stmt 57..67
        \\            expr_stmt 61..64
        \\              call_expr 61..64
        \\                ident 61..62
        \\          block_stmt 73..77
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif []byte(s) != nil {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..49
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..49
        \\      if_stmt 23..47
        \\        binary_expr 26..42
        \\          call_expr 26..35
        \\            array_type 26..32
        \\              ident 28..32
        \\            ident 33..34
        \\          ident 39..42
        \\        block_stmt 43..47
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif func() *[]T { return x } {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..57
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..57
        \\      if_stmt 23..55
        \\        func_lit 26..50
        \\          func_type 26..37
        \\            field_list 30..32
        \\            field_list 33..37
        \\              field 33..37
        \\                star_expr 33..37
        \\                  array_type 34..37
        \\                    ident 36..37
        \\          block_stmt 38..50
        \\            return_stmt 40..48
        \\              ident 47..48
        \\        block_stmt 51..55
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tif (T{} == x) {\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..43
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..43
        \\      if_stmt 23..41
        \\        paren_expr 26..36
        \\          binary_expr 27..35
        \\            composite_lit 27..30
        \\              ident 27..28
        \\            ident 34..35
        \\        block_stmt 37..41
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tselect {\n\tcase v, ok := <-c:\n\t\tg()\n" ++
            "\tcase d <- 1:\n\tcase <-e:\n\tcase x = (<-f):\n\tdefault:\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..114
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..114
        \\      select_stmt 23..112
        \\        block_stmt 30..112
        \\          comm_clause 33..57
        \\            assign_stmt 38..50
        \\              ident 38..39
        \\              ident 41..43
        \\              unary_expr 47..50
        \\                ident 49..50
        \\            expr_stmt 54..57
        \\              call_expr 54..57
        \\                ident 54..55
        \\          comm_clause 59..71
        \\            send_stmt 64..70
        \\              ident 64..65
        \\              basic_lit 69..70
        \\          comm_clause 73..82
        \\            expr_stmt 78..81
        \\              unary_expr 78..81
        \\                ident 80..81
        \\          comm_clause 84..99
        \\            assign_stmt 89..98
        \\              ident 89..90
        \\              paren_expr 93..98
        \\                unary_expr 94..97
        \\                  ident 96..97
        \\          comm_clause 101..109
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tL:\n\tfor {\n\t\tbreak L\n\t\tcontinue L\n" ++
            "\t\tgoto L\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..69
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..69
        \\      labeled_stmt 23..67
        \\        ident 23..24
        \\        for_stmt 27..67
        \\          block_stmt 31..67
        \\            branch_stmt 35..42
        \\              ident 41..42
        \\            branch_stmt 45..55
        \\              ident 54..55
        \\            branch_stmt 58..64
        \\              ident 63..64
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tgo g()\n\tdefer func() {}()\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..50
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..50
        \\      go_stmt 23..29
        \\        call_expr 26..29
        \\          ident 26..27
        \\      defer_stmt 31..48
        \\        call_expr 37..48
        \\          func_lit 37..46
        \\            func_type 37..43
        \\              field_list 41..43
        \\            block_stmt 44..46
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx, y = y, x\n\tx += 1\n\tx--\n\tc <- x\n\t{\n" ++
            "\t\t;\n\t}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..67
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..67
        \\      assign_stmt 23..34
        \\        ident 23..24
        \\        ident 26..27
        \\        ident 30..31
        \\        ident 33..34
        \\      assign_stmt 36..42
        \\        ident 36..37
        \\        basic_lit 41..42
        \\      inc_dec_stmt 44..47
        \\        ident 44..45
        \\      send_stmt 49..55
        \\        ident 49..50
        \\        ident 54..55
        \\      block_stmt 57..65
        \\        empty_stmt 61..62
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tvar a, b int = 1, 2\n\tconst c = 3\n" ++
            "\ttype T struct{}\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..74
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..74
        \\      decl_stmt 23..42
        \\        gen_decl 23..42
        \\          value_spec 27..42
        \\            ident 27..28
        \\            ident 30..31
        \\            ident 32..35
        \\            basic_lit 38..39
        \\            basic_lit 41..42
        \\      decl_stmt 44..55
        \\        gen_decl 44..55
        \\          value_spec 50..55
        \\            ident 50..51
        \\            basic_lit 54..55
        \\      decl_stmt 57..72
        \\        gen_decl 57..72
        \\          type_spec 62..72
        \\            ident 62..63
        \\            struct_type 64..72
        \\              field_list 70..72
        ,
    },
    .{
        .source = "package p\n\nfunc f() {\n\tx := func(a int) (b int) { return a }(1)\n}\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  func_decl 11..65
        \\    func_type 11..19
        \\      ident 16..17
        \\      field_list 17..19
        \\    block_stmt 20..65
        \\      assign_stmt 23..63
        \\        ident 23..24
        \\        call_expr 28..63
        \\          func_lit 28..60
        \\            func_type 28..47
        \\              field_list 32..39
        \\                field 33..38
        \\                  ident 33..34
        \\                  ident 35..38
        \\              field_list 40..47
        \\                field 41..46
        \\                  ident 41..42
        \\                  ident 43..46
        \\            block_stmt 48..60
        \\              return_stmt 50..58
        \\                ident 57..58
        \\          basic_lit 61..62
        ,
    },
    .{
        .source = "package p\n\nimport (\n\t\"a\"\n\t. \"b\"\n\t_ \"c\"\n\td \"e\"\n)\n\n" ++
            "const (\n\tx = iota\n\ty\n)\n",
        .tree =
        \\file
        \\  ident 8..9
        \\  gen_decl 11..47
        \\    import_spec 21..24
        \\      basic_lit 21..24
        \\    import_spec 26..31
        \\      ident 26..27
        \\      basic_lit 28..31
        \\    import_spec 33..38
        \\      ident 33..34
        \\      basic_lit 35..38
        \\    import_spec 40..45
        \\      ident 40..41
        \\      basic_lit 42..45
        \\  gen_decl 49..71
        \\    value_spec 58..66
        \\      ident 58..59
        \\      ident 62..66
        \\    value_spec 68..69
        \\      ident 68..69
        ,
    },
};

const tree_bytes_max: u32 = 1 << 12;

fn capacities_expect(machine: *Machine, source: []const u8) !void {
    const events = &machine.events.items;
    const whole = events.buffer;
    defer events.buffer = whole;

    assert(source.len > 0);
    try std.testing.expectEqual(.complete, try machine.parse(source));

    const event_count = events.count();

    assert(event_count > 0);

    for (1..event_count) |capacity| {
        events.clear();
        events.buffer = whole[0..capacity];

        const outcome = try machine.parse(source);

        try std.testing.expectEqual(Structure{ .truncated = .events }, outcome);
    }
}

fn offsets_match(machine: *const Machine, expected: []const u32) bool {
    assert(expected.len <= machine.tree.diagnostics.capacity());
    assert(machine.tree.diagnostic_slice().len <= machine.tree.diagnostics.capacity());

    var count: u32 = 0;

    for (machine.tree.diagnostic_slice()) |diagnostic| {
        const offset = diagnostic.span.offset;

        if (count > 0) {
            if (offset == expected[count - 1]) continue;
        }

        if (count == expected.len) return false;
        if (offset != expected[count]) return false;

        count += 1;
    }

    return count == expected.len;
}

fn tree_print(machine: *const Machine, out: *std.Io.Writer) !void {
    assert(machine.tree.count() > 0);
    assert(machine.tree.kind_at(0) == .file);

    const tokens = machine.tokens.slice();
    var depth: u32 = 1;
    var steps = walk(@TypeOf(machine.tree), &machine.tree);

    try out.writeAll("file");

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        switch (step) {
            .enter => |index| {
                if (index == 0) continue;

                const node = machine.tree.at(index);
                const span = node.span(Token, tokens);

                try out.writeByte('\n');
                try out.splatByteAll(' ', depth * 2);
                try out.print("{t} {d}..{d}", .{ node.kind, span.offset, span.end() });

                depth += 1;
            },
            .leave => |index| {
                if (index > 0) depth -= 1;
            },
        }
    }

    assert(depth == 1);
}

test "each source reports its errors where go/parser 1.26 reports them" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var mismatches: u32 = 0;

    for (&cases) |*case| {
        const outcome = try machine.parse(case.source);

        try std.testing.expectEqual(.complete, outcome);

        if (offsets_match(machine, case.offsets)) continue;

        mismatches += 1;

        std.debug.print("MISMATCH \"{s}\": go/parser {any}, scylla", .{
            case.source,
            case.offsets,
        });

        for (machine.tree.diagnostic_slice()) |diagnostic| {
            std.debug.print(" {d} {t}", .{ diagnostic.span.offset, diagnostic.kind });
        }

        std.debug.print("\n", .{});
    }

    try std.testing.expectEqual(0, mismatches);
}

test "each source parses into the tree that go/parser 1.26 builds" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&shapes) |*shape| {
        const outcome = try machine.parse(shape.source);

        try std.testing.expectEqual(.complete, outcome);
        try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

        var buffer: [tree_bytes_max]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try tree_print(machine, &out);
        try std.testing.expectEqualStrings(shape.tree, out.buffered());
    }
}

test "each source that runs out of events says so at every capacity" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&cases) |*case| {
        try capacities_expect(machine, case.source);
    }

    for (&shapes) |*shape| {
        try capacities_expect(machine, shape.source);
    }
}
