const std = @import("std");
const assert = std.debug.assert;
const Machine = @import("syntax_test.zig").Machine;
const Structure = @import("../tree.zig").Structure;
const Case = struct {
    offsets: []const u32 = &.{},
    source: []const u8,
};

const cases = [_]Case{
    .{ .offsets = &.{1}, .source = " $ package p\nx: !\n" },
    .{ .offsets = &.{1}, .source = " )  p\nx: ^T\n" },
    .{ .offsets = &.{10}, .source = "package \nx := 1\n" },
    .{ .offsets = &.{ 9, 10, 32 }, .source = "package  ~ p\nf :: proc() {\n\tfor in y { }\n}\n" },
    .{ .offsets = &.{ 11, 14 }, .source = "package p\n #  :: $x\n" },
    .{ .offsets = &.{ 11, 29 }, .source = "package p\n #partial x: typeid/T\n" },
    .{ .offsets = &.{11}, .source = "package p\n ++ x := .A\n" },
    .{ .offsets = &.{ 11, 14 }, .source = "package p\n :  import lib \"system:c\"\n" },
    .{ .offsets = &.{11}, .source = "package p\n := : !\n" },
    .{ .offsets = &.{ 14, 15, 17, 18 }, .source = "package p\n @  :: #unroll\n" },
    .{ .offsets = &.{11}, .source = "package p\n defer  :: ---\n" },
    .{ .offsets = &.{11}, .source = "package p\n else x := (a)\n" },
    .{ .offsets = &.{11}, .source = "package p\n for x := ^int(x)\n" },
    .{ .offsets = &.{ 11, 20 }, .source = "package p\n foreign  :: (a)\n" },
    .{ .offsets = &.{11}, .source = "package p\n if A :: 1\n" },
    .{ .offsets = &.{ 11, 16, 18, 24 }, .source = "package p\n proc x := ~a\n" },
    .{ .offsets = &.{18}, .source = "package p\n return x := 1\n" },
    .{ .offsets = &.{11}, .source = "package p\n switch : p.T\n" },
    .{ .offsets = &.{11}, .source = "package p\n { x: int\n" },
    .{ .offsets = &.{21}, .source = "package p\n@(private) ; foo :: 1\n" },
    .{ .offsets = &.{ 10, 11, 13, 15 }, .source = "package p\nA  # :: 1\n" },
    .{ .offsets = &.{ 10, 11, 13, 23 }, .source = "package p\nA  #partial  a[:]\n" },
    .{ .offsets = &.{ 10, 16, 17 }, .source = "package p\nA  .  $x\n" },
    .{ .offsets = &.{ 25, 26 }, .source = "package p\nA ::  #partial 0..<3 = 1}\n" },
    .{ .offsets = &.{ 20, 21, 23, 24 }, .source = "package p\nA ::  asm 1, 2}\n" },
    .{ .offsets = &.{ 20, 22, 23 }, .source = "package p\nA :: #soa # 4]T{}\n" },
    .{ .offsets = &.{ 16, 24 }, .source = "package p\nA :: 1 return \n" },
    .{ .offsets = &.{ 19, 21 }, .source = "package p\nA :: T{{\n}\n" },
    .{ .offsets = &.{31}, .source = "package p\nA :: T{{1,  #partial 2}, {3}}\n" },
    .{ .offsets = &.{ 20, 23, 26, 28 }, .source = "package p\nA :: a.b{ ;  = 1}\n" },
    .{ .offsets = &.{ 19, 23 }, .source = "package p\nA :: a[i .. \n" },
    .{ .offsets = &.{ 18, 33, 35 }, .source = "package p\nA :: f( , (h(1)), ..T{})\n" },
    .{ .offsets = &.{26}, .source = "package p\nA :: proc()  do {}\n" },
    .{ .offsets = &.{ 19, 25 }, .source = "package p\nA, B ::  ? 1, 2\n" },
    .{ .offsets = &.{25}, .source = "package p\nB ::  #partial bit_set[0..<8; u8]\n\nz := 1\n" },
    .{ .offsets = &.{ 24, 26, 31, 32 }, .source = "package p\nB :: bit_set[ | ]\n\nz := 1\n" },
    .{ .offsets = &.{ 17, 19 }, .source = "package p\nL :: [\n}\n" },
    .{ .offsets = &.{35}, .source = "package p\nL :: [dynamic;  #partial 4]int\n" },
    .{ .offsets = &.{ 26, 27, 28, 30 }, .source = "package p\nQ :: [ #partial ^]u8\n\nz := 1\n" },
    .{
        .offsets = &.{25},
        .source = "package p\nS ::  #partial struct {\n\ta: ^^T,\n\tb: int,\n}\n",
    },
    .{ .offsets = &.{16}, .source = "package p\nS ::  asm  {}\n\nz := 1\n" },
    .{
        .offsets = &.{ 27, 28, 30 },
        .source = "package p\nS :: struct  # \n\ta: T(int, 4),\n\tb: int,\n}\n",
    },
    .{
        .offsets = &.{26},
        .source = "package p\nS :: struct {\n\t $ a: T(int, 4),\n\tb: int,\n}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\nS :: struct {\n\ta , : ^^T,\n\tb: int,\n}\n" },
    .{
        .offsets = &.{ 32, 33 },
        .source = "package p\nS :: struct {\n\ta:  = E]T,\n\tb: int,\n}\n",
    },
    .{
        .offsets = &.{ 15, 31, 37, 39, 44, 45 },
        .source = "package p\nS :: struct {\n\ta: ^T [ ,\n\tb: int,\n}\n",
    },
    .{
        .offsets = &.{47},
        .source = "package p\nS :: struct {\n\ta: ^^T,\n\tb:  #partial int,\n}\n",
    },
    .{
        .offsets = &.{ 33, 35, 38, 39, 40 },
        .source = "package p\nS :: struct { struct \n\nz := 1\n",
    },
    .{
        .offsets = &.{42},
        .source = "package p\nS :: struct( /* c */ T: typeid, $N: int) where N > 1 { a: [N]T }\n",
    },
    .{
        .offsets = &.{43},
        .source = "package p\n" ++
            "S :: struct($T: typeid,  using $N: int) where N > 1 { a: [N]T }\n\nz := 1\n",
    },
    .{ .offsets = &.{ 11, 13 }, .source = "package p\nT  =  $T\n" },
    .{ .offsets = &.{25}, .source = "package p\nT ::  #partial enum { A }\n" },
    .{ .offsets = &.{34}, .source = "package p\nT :: [dynamic] #partial T\n" },
    .{ .offsets = &.{18}, .source = "package p\nT :: p. ; \n" },
    .{
        .offsets = &.{25},
        .source = "package p\nU ::  #partial union #no_nil { int, bool }\n\nz := 1\n",
    },
    .{ .offsets = &.{ 10, 12 }, .source = "package p\nW\n}\n" },
    .{ .offsets = &.{ 10, 11, 13, 23 }, .source = "package p\nf  #partial  proc() {\n\t;\n}\n" },
    .{
        .offsets = &.{ 11, 27, 43 },
        .source = "package p\nf  ]  proc() {\n\t#no_bounds_check { a[0] = 1 }\n}\n",
    },
    .{ .offsets = &.{32}, .source = "package p\nf ::  + proc() {\n\tfor in y { }\n}\n" },
    .{
        .offsets = &.{ 28, 40, 49 },
        .source = "package p\nf ::  asm () {\n\tx = #location()\n\tg()\n}\n",
    },
    .{ .offsets = &.{ 24, 26 }, .source = "package p\nf ::  struct ()\n" },
    .{
        .offsets = &.{ 29, 46, 49, 57, 65, 67, 83 },
        .source = "package p\n" ++
            "f :: #force_inline proc(using a: ^T }  #any_int b: int) #no_bounds_check { }\n" ++
            "\nz := 1\n",
    },
    .{
        .offsets = &.{ 29, 62, 65, 81, 83 },
        .source = "package p\n" ++
            "f :: #force_inline proc(using a: ^T, #any_int b:  [ ) #no_bounds_check { }\n",
    },
    .{
        .offsets = &.{81},
        .source = "package p\n" ++
            "f :: #force_inline proc(using a: ^T, #any_int b: int) " ++
            "#no_bounds_check #no_bounds_check { }\n",
    },
    .{
        .offsets = &.{ 22, 24, 27, 39 },
        .source = "package p\nf :: proc \n ) {\n\t#panic(\"s\")\n}\n",
    },
    .{
        .offsets = &.{ 30, 32, 42, 81, 83 },
        .source = "package p\n" ++
            "f :: proc \"c\" ( asm : ^T, args: ..any) -> (int, bool) { return 1, true }\n",
    },
    .{
        .offsets = &.{ 20, 24, 26, 29, 38 },
        .source = "package p\nf :: proc \"s\" ) {\n\tg($x, 1)\n}\n",
    },
    .{
        .offsets = &.{ 20, 23, 26, 29, 37, 38 },
        .source = "package p\nf :: proc .. () {\n\t#reverse for x in y { }\n}\n",
    },
    .{
        .offsets = &.{ 20, 22, 25, 28, 41, 47 },
        .source = "package p\nf :: proc = () {\n\t#force_inline f(x)\n}\n",
    },
    .{ .offsets = &.{ 23, 25, 38 }, .source = "package p\nf :: proc( # ) {\n\tx: ^T = 1\n}\n" },
    .{
        .offsets = &.{ 15, 21, 24, 43, 44 },
        .source = "package p\nf :: proc( +  {\n\t#no_bounds_check for x in y { }\n}\n",
    },
    .{ .offsets = &.{21}, .source = "package p\nf :: proc( .. ) {\n\treturn\n}\n" },
    .{ .offsets = &.{ 21, 26, 35 }, .source = "package p\nf :: proc( [  {}\n\nz := 1\n" },
    .{ .offsets = &.{21}, .source = "package p\nf :: proc( context : ^^T, b: int) -> ^^T {}\n" },
    .{
        .offsets = &.{ 21, 24, 27, 34, 35 },
        .source = "package p\nf :: proc( }  {\n\t#unroll for i in 0..<4 { }\n}\n",
    },
    .{
        .offsets = &.{ 21, 24, 27, 52 },
        .source = "package p\nf :: proc( ~  {\n\t#assert(size_of(T) == 4)\n}\n",
    },
    .{
        .offsets = &.{ 54, 75, 86, 94, 96 },
        .source = "package p\n" ++
            "f :: proc($T: typeid, x: T, y: $U/[]T) -> T where size_of(T)  ---  " ++
            "1, true { return x }\n",
    },
    .{ .offsets = &.{ 23, 27, 34 }, .source = "package p\nf :: proc()  # \n\treturn\n}\n" },
    .{ .offsets = &.{23}, .source = "package p\nf :: proc()  #force_inline {\n\tg(---, 1)\n}\n" },
    .{
        .offsets = &.{ 23, 35, 36, 42, 46 },
        .source = "package p\nf :: proc()  #partial \n\tx = $x\n\tg()\n}\n",
    },
    .{
        .offsets = &.{ 28, 57, 59 },
        .source = "package p\nf :: proc()  ( \n\t#no_bounds_check { a[0] = 1 }\n}\n",
    },
    .{ .offsets = &.{ 28, 41 }, .source = "package p\nf :: proc()  do \n\tswitch x { }\n}\n" },
    .{
        .offsets = &.{ 21, 23, 34, 36, 40 },
        .source = "package p\nf :: proc()  using \n\tx: ! = 1\n}\n",
    },
    .{ .offsets = &.{ 23, 29 }, .source = "package p\nf :: proc()  where }\n" },
    .{ .offsets = &.{ 27, 43 }, .source = "package p\nf :: proc() {\n\t #partial \n\ta()\n}\n}\n" },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t #partial #partial switch v in x {\n" ++
            "case T, ^U:\n\ta()\ncase nil:\n}\n\ta()\n}\n\ng :: proc() {}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\nf :: proc() {\n\t #partial ;\n}\n" },
    .{ .offsets = &.{ 26, 37 }, .source = "package p\nf :: proc() {\n\t +=  import \"c\"\n}\n" },
    .{
        .offsets = &.{ 30, 32, 34, 37, 40 },
        .source = "package p\nf :: proc() {\n\t asm x = a[i]\n\tg()\n}\n",
    },
    .{ .offsets = &.{26}, .source = "package p\nf :: proc() {\n\t defer return\n}\n" },
    .{ .offsets = &.{ 33, 34, 35 }, .source = "package p\nf :: proc() {\n\t import g(~a, 1)\n}\n" },
    .{
        .offsets = &.{ 26, 32, 33, 36 },
        .source = "package p\nf :: proc() {\n\t proc  1..<2 {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 26, 35 },
        .source = "package p\nf :: proc() {\n\t using L: {\n\tx()\n}\n}\n",
    },
    .{
        .offsets = &.{ 26, 57 },
        .source = "package p\nf :: proc() {\n\t#no_bounds_check  \n  a[0] = 1 }\n}\n",
    },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#reverse  !  x in y { }\n}\n" },
    .{
        .offsets = &.{44},
        .source = "package p\nf :: proc() {\n\tdefer if  #partial x { a() }\n}\n",
    },
    .{ .offsets = &.{ 30, 32, 34 }, .source = "package p\nf :: proc() {\n\tfor  & ; { }\n}\n" },
    .{
        .offsets = &.{ 40, 50, 51, 59, 92 },
        .source = "package p\nf :: proc() {\n\tfor i := 0; i  #partial  n; i += 1 { a(i) }\n" ++
            "\ta()\n}\n\ng :: proc() {}\n",
    },
    .{
        .offsets = &.{ 41, 52 },
        .source = "package p\nf :: proc() {\n\tfor k, v  ::  m { a(k, v) }\n}\n",
    },
    .{
        .offsets = &.{48},
        .source = "package p\nf :: proc() {\n\tfor x in a +  #partial b*c {\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 25, 41, 42, 47 },
        .source = "package p\nf :: proc() {\n\tforeign import  :: \n}\n",
    },
    .{ .offsets = &.{50}, .source = "package p\nf :: proc() {\n\tg :: transmute([4]u8)a, 1)\n}\n" },
    .{ .offsets = &.{37}, .source = "package p\nf :: proc() {\n\tg( #partial a.(T).b, 1)\n}\n" },
    .{ .offsets = &.{36}, .source = "package p\nf :: proc() {\n\tg( .. ---, 1)\n}\n" },
    .{
        .offsets = &.{43},
        .source = "package p\nf :: proc() {\n\tg('c' +  #partial 1.5e3, 1)\n}\n",
    },
    .{ .offsets = &.{39}, .source = "package p\nf :: proc() {\n\tg(a[ #partial i:], 1)\n}\n" },
    .{
        .offsets = &.{50},
        .source = "package p\nf :: proc() {\n\tg(f([]T, map[k] #partial v, ^int, [^]u8), 1)\n}\n",
    },
    .{
        .offsets = &.{38},
        .source = "package p\nf :: proc() {\n\tif  #partial !a && b || c {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .offsets = &.{38},
        .source = "package p\nf :: proc() {\n\tif  #partial #load(\"a\") {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 40, 43, 45, 49, 51, 54, 55, 58 },
        .source = "package p\nf :: proc() {\n\tif #load( proc \"a\") {\n\t\tg()\n\t}\n}\n",
    },
    .{
        .offsets = &.{49},
        .source = "package p\nf :: proc() {\n\tif (a) {\n\t\tg()\n\t}\n else }\n",
    },
    .{
        .offsets = &.{58},
        .source = "package p\nf :: proc() {\n\tif a or_else b or_else  #partial c {\n\t\tg()\n" ++
            "\t}\n}\n",
    },
    .{
        .offsets = &.{ 34, 37, 38, 40 },
        .source = "package p\nf :: proc() {\n\tif x do  ; (); else do b()\n}\n",
    },
    .{ .offsets = &.{45}, .source = "package p\nf :: proc() {\n\treturn a,  #partial b\n}\n" },
    .{
        .offsets = &.{42},
        .source = "package p\nf :: proc() {\n\tswitch  #partial context.user_ptr {\n" ++
            "\tcase context.user_ptr:\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 63, 72, 75, 76, 79 },
        .source = "package p\nf :: proc() {\n\tswitch []byte(\"s\") {\n" ++
            "\tcase [ #partial byte(\"s\"):\n\t}\n}\n",
    },
    .{
        .offsets = &.{90},
        .source = "package p\nf :: proc() {\n\tswitch x := f(); x {\ncase 1, 2:\n\ta()\n" ++
            "\tfallthrough\ncase  #partial 3..<5:\ncase:\n}\n\ta()\n}\n\n" ++
            "g :: proc() {}\n",
    },
    .{
        .offsets = &.{ 46, 55 },
        .source = "package p\nf :: proc() {\n\twhen A { x() } else  !  y() }\n}\n",
    },
    .{
        .offsets = &.{40},
        .source = "package p\nf :: proc() {\n\tx :=  #partial f() or_break\n}\n",
    },
    .{ .offsets = &.{38}, .source = "package p\nf :: proc() {\n\tx:  #partial ^T = 1\n}\n" },
    .{ .offsets = &.{43}, .source = "package p\nf :: proc() {\n\tx: $T/[] #partial E = 1\n}\n" },
    .{
        .offsets = &.{43},
        .source = "package p\nf :: proc() {\n\tx: [dynamic]int;  defer defer delete(x)\n" ++
            "\ta()\n}\n\ng :: proc() {}\n",
    },
    .{ .offsets = &.{36}, .source = "package p\nf :: proc() { for x = &T{}\n\tg()\n}\n" },
    .{
        .offsets = &.{ 22, 25, 33, 48, 49 },
        .source = "package p\nf :: proc(a }  #simd[4]f32, b: int) -> #simd[4]f32 {}\n",
    },
    .{
        .offsets = &.{ 24, 27, 31, 32 },
        .source = "package p\nf :: proc(a:  }  \"c\" (), b: int) -> proc \"c\" () {}\n",
    },
    .{
        .offsets = &.{ 60, 63, 65, 68, 78 },
        .source = "package p\nf :: proc(a: #row_major matrix[2, 2]f32, b // c\n" ++
            "  int) -> #row_major matrix[2, 2]f32 {}\n",
    },
    .{
        .offsets = &.{ 31, 36, 38, 41, 46 },
        .source = "package p\nf :: proc(a: #soa[]T [ , b: int) -> #soa[]T {}\n",
    },
    .{
        .offsets = &.{ 44, 46, 51, 52 },
        .source = "package p\nf :: proc(a: #soa[]T, b: int) ->  ~ #soa[]T {}\n",
    },
    .{
        .offsets = &.{ 49, 51, 56 },
        .source = "package p\nf :: proc(a: #type proc(), b: int) ->  ? #type proc() {}\n",
    },
    .{
        .offsets = &.{ 36, 41, 43 },
        .source = "package p\nf :: proc(a: ..int, b: int) -> ..int {\n",
    },
    .{
        .offsets = &.{39},
        .source = "package p\n" ++
            "f :: proc(a: int,  using b, c: string) -> (d: Error) { return }\n\nz := 1\n",
    },
    .{
        .offsets = &.{32},
        .source = "package p\nf :: proc(a: int, b,  $ c: string) -> (d: Error) { return }\n\n" ++
            "z := 1\n",
    },
    .{
        .offsets = &.{ 23, 47, 48 },
        .source = "package p\nf :: proc(a: typeid/T, b: int) ->  # /T {}\n",
    },
    .{
        .offsets = &.{ 45, 50, 52 },
        .source = "package p\nf :: proc(a: union { int }, b: int \"s\"  -> union { int } {}\n",
    },
    .{ .offsets = &.{25}, .source = "package p\nforeign lib {\n\tf  *  proc() ---\n\tx: int\n}\n" },
    .{ .offsets = &.{ 10, 18, 20 }, .source = "package p\nimport f \n" },
    .{ .offsets = &.{ 10, 11, 14, 28 }, .source = "package p\nx  #force_inline  1\n" },
    .{ .offsets = &.{20}, .source = "package p\nx  ,  a[i]\n" },
    .{ .offsets = &.{10}, .source = "package p\nx  or_break  (a)\n" },
    .{ .offsets = &.{ 14, 19 }, .source = "package p\nx , : p.T\n" },
    .{ .offsets = &.{25}, .source = "package p\nx :=  #partial a[i:j]\n" },
    .{ .offsets = &.{25}, .source = "package p\nx :=  #partial proc() ---\n" },
    .{ .offsets = &.{ 19, 21 }, .source = "package p\nx := &T{} #partial \n" },
    .{ .offsets = &.{ 15, 22 }, .source = "package p\nx := a.b , c\n" },
    .{ .offsets = &.{33}, .source = "package p\nx := a.b{c =  #partial 1}\n" },
    .{ .offsets = &.{19}, .source = "package p\nx := a[i ++ ]\n" },
    .{
        .offsets = &.{ 20, 33, 36, 38 },
        .source = "package p\nx := asm( @ ) -> i32 { \"a\", \"b\" }\n",
    },
    .{ .offsets = &.{ 32, 33 }, .source = "package p\nx := asm(i32) -> i32  *  \"a\", \"b\" }\n" },
    .{ .offsets = &.{ 34, 36, 38 }, .source = "package p\nx := asm(i32) -> i32 {  { , \"b\" }\n" },
    .{
        .offsets = &.{ 33, 43 },
        .source = "package p\nx := asm(i32) -> i32 { \"a\" when  \"b\" }\n",
    },
    .{ .offsets = &.{ 35, 39, 40, 41 }, .source = "package p\nx := bit_set[E]{ bit_set .A, .B}\n" },
    .{ .offsets = &.{ 39, 41 }, .source = "package p\nx := map[string]int{\"a\" = 1 ; \n" },
    .{ .offsets = &.{ 21, 26, 28 }, .source = "package p\nx := proc( :  ---\n" },
    .{ .offsets = &.{ 17, 24 }, .source = "package p\nx := {0.. [ 3 = 1}\n" },
    .{ .offsets = &.{ 19, 20 }, .source = "package p\nx:  \"s\" []T\n" },
    .{ .offsets = &.{ 28, 29 }, .source = "package p\nx:  #force_inline 4]T\n" },
    .{ .offsets = &.{14}, .source = "package p\nx:  ) \n" },
    .{ .offsets = &.{ 21, 24, 25, 26 }, .source = "package p\nx:  union #soa[]T\n" },
    .{ .offsets = &.{ 11, 12, 14 }, .source = "package p\nx:  { ]T\n" },
    .{ .offsets = &.{34}, .source = "package p\nx: #row_major  #partial matrix[2, 2]f32\n" },
    .{ .offsets = &.{ 25, 39, 41 }, .source = "package p\nx: #row_major  bit_set [2, 2]f32\n" },
    .{ .offsets = &.{ 21, 22, 23 }, .source = "package p\nx: #simd ( 4]f32\n" },
    .{ .offsets = &.{27}, .source = "package p\nx: #soa #partial []T\n" },
    .{ .offsets = &.{22}, .source = "package p\nx: T(int, 4 < )\n" },
    .{ .offsets = &.{25}, .source = "package p\nx: [dynamic;  #partial ]T\n" },
    .{ .offsets = &.{ 14, 15 }, .source = "package p\nx: ^]int\n" },
    .{ .offsets = &.{24}, .source = "package p\nx: bit_field  return  { a: int | 1 }\n" },
    .{ .offsets = &.{ 33, 37, 41, 43 }, .source = "package p\nx: bit_field u8 { a ,  int | 1 }\n" },
    .{ .offsets = &.{ 13, 23, 27, 29 }, .source = "package p\nx: bit_set[ ] E; u8]\n" },
    .{ .offsets = &.{ 25, 27, 28 }, .source = "package p\nx: bit_set[E;  ( ]\n" },
    .{ .offsets = &.{21}, .source = "package p\nx: enum {  ..< A }\n" },
    .{ .offsets = &.{ 19, 22, 23, 25 }, .source = "package p\nx: proc  =  ()\n" },
    .{ .offsets = &.{ 9, 10 }, .source = "package p defer \nx: !\n" },
    .{ .offsets = &.{ 9, 10 }, .source = "package p for \nA :: (a)\n" },
    .{ .offsets = &.{ 9, 19, 21, 28 }, .source = "package p foreign x: ^[]int\n" },
    .{ .offsets = &.{ 9, 10 }, .source = "package p switch x: []T\n" },
    .{
        .offsets = &.{ 53, 54, 56 },
        .source = "package p\nf :: proc() {\n\tx := asm(a: int) {\n\t\tmov %fs:[a], a\n\t}\n}\n",
    },
    .{
        .offsets = &.{ 39, 40, 64 },
        .source = "package p\nA :: asm(a: int) -> (b: int) #volatile, 1 {\n\tmov b, a\n}\n",
    },
    .{
        .offsets = &.{ 39, 40, 56 },
        .source = "package p\nA :: asm(a: int) -> (b: int) #foo {\n\tmov b, a\n}\n",
    },
    .{
        .offsets = &.{ 45, 47, 50, 64 },
        .source = "package p\nA :: asm(a: int) -> (b: int) [a = b: int] {\n\tmov b, a\n}\n",
    },
    .{
        .offsets = &.{ 44, 45 },
        .source = "package p\nA :: asm(a: int) -> (b: int) [a = 1] {\n\tmov b, a\n}\n",
    },
    .{ .offsets = &.{35}, .source = "package p\nA :: asm(a: int) {\n\tmov [a:a], a\n}\n" },
    .{ .offsets = &.{ 16, 18 }, .source = "package p\nx := 1 \\ 2\n" },
    .{ .source = "package p\nx := 1 \\\n" },
    .{ .offsets = &.{13}, .source = "package p\nx :\xef\xbb\xbf= 1\n" },
    .{ .offsets = &.{27}, .source = "package p\nf :: proc() {\n\tg(..a = 1)\n}\n" },
    .{ .offsets = &.{ 31, 36, 38 }, .source = "package p\nf :: proc() {\n\tg(a = ..b)\n}\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := \xc2\xa7\n" },
    .{ .offsets = &.{ 15, 18 }, .source = "package p\nx := ` \n" },
    .{ .offsets = &.{15}, .source = "package p\nx := \x01\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := \x001\n" },
    .{ .source = "package p\nf :: proc() {\n\tg(\n\t\ta\n\t)\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\tx := T{\n\t\ta\n\t}\n}\n" },
    .{ .source = "package p\nx :: enum {\n\tA\n}\n" },
    .{ .offsets = &.{18}, .source = "package p\n/* open\n" },
    .{ .offsets = &.{30}, .source = "package p\nx := 1 /* a /* b */\n" },
    .{
        .offsets = &.{ 28, 31, 33, 34, 35 },
        .source = "package p\nf :: proc() {\n\tif {\n\t}\n}\n",
    },
    .{ .offsets = &.{ 34, 37 }, .source = "package p\nf :: proc() {\n\tif ; {\n\t}\n}\n" },
    .{ .offsets = &.{ 40, 43 }, .source = "package p\nf :: proc() {\n\tif x := 1; {\n\t}\n}\n" },
    .{ .offsets = &.{ 34, 37 }, .source = "package p\nf :: proc() {\n\twhen {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\tdefer ;\n}\n" },
    .{ .offsets = &.{ 31, 33 }, .source = "package p\nf :: proc() {\n\tdefer\n}\n" },
    .{ .offsets = &.{18}, .source = "package p\n#define A 1\n" },
    .{ .offsets = &.{10}, .source = "package p\n#include \"a\"\n" },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t#bounds_check #no_bounds_check x = 1\n}\n",
    },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t#no_bounds_check #bounds_check {\n\t}\n}\n",
    },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t#type_assert #no_type_assert x = 1\n}\n",
    },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t#bounds_check #bounds_check x = 1\n}\n",
    },
    .{
        .offsets = &.{26},
        .source = "package p\nf :: proc() {\n\t#type_assert #type_assert x = 1\n}\n",
    },
    .{ .offsets = &.{26}, .source = "package p\nf :: proc() {\n\t#bounds_check x :: 1\n}\n" },
    .{ .offsets = &.{26}, .source = "package p\nf :: proc() {\n\t#no_bounds_check break\n}\n" },
    .{ .offsets = &.{35}, .source = "package p\nf :: proc() {\n\tif x do\n\t\tg()\n}\n" },
    .{ .offsets = &.{36}, .source = "package p\nf :: proc() {\n\tfor x do\n\t\tg()\n}\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := \"\\q\"\n" },
    .{ .offsets = &.{ 15, 18 }, .source = "package p\nx := \"\\x\"\n" },
    .{ .offsets = &.{ 15, 19 }, .source = "package p\nx := \"\\x1\"\n" },
    .{ .source = "package p\nx := \"\\uD800\"\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := \"\\400\"\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := '\\q'\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := '\\\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := \"\\\n" },
    .{ .offsets = &.{ 15, 20 }, .source = "package p\nx := \"\\u12\"\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := \"\\U00110000\"\n" },
    .{ .offsets = &.{38}, .source = "package p\nf :: proc(#any_int #any_int a: int) {}\n" },
    .{ .offsets = &.{32}, .source = "package p\nf :: proc(using using a: T) {}\n" },
    .{ .offsets = &.{20}, .source = "package p\nf :: proc($T/U, a: int) {}\n" },
    .{ .offsets = &.{20}, .source = "package p\nf :: proc($T/U: int) {}\n" },
    .{ .offsets = &.{23}, .source = "package p\nf :: proc(a, $b/c: int) {}\n" },
    .{
        .offsets = &.{0},
        .source = "#+feature integer-division-by-zero:trap, integer-division-by-zero:zero\n" ++
            "package p\n",
    },
    .{ .offsets = &.{0}, .source = "#+feature nope\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+feature !integer-division-by-zero:trap\npackage p\n" },
    .{ .source = "#+feature !dynamic-literals\npackage p\n" },
    .{ .source = "#+feature\npackage p\n" },
    .{ .offsets = &.{10}, .source = "package p\n#+private\n" },
    .{ .offsets = &.{10}, .source = "package p\n#+build linux\n" },
    .{ .offsets = &.{0}, .source = "#+build !\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+vet !\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+build nope\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+build linux amd64 windows\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+build linux windows\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+build linux:nope\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+build ios:generic\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+buildx linux\npackage p\n" },
    .{ .source = "#+private:file\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+nope\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+vet nope\npackage p\n" },
    .{ .offsets = &.{0}, .source = "#+vet !unused, shadowing\npackage p\n" },
    .{ .source = "#+private nope\npackage p\n" },
    .{ .source = "#+lazy\npackage p\n" },
    .{ .source = "#+no-instrumentation\npackage p\n" },
    .{ .offsets = &.{18}, .source = "package p\nx := 0h1\n" },
    .{ .offsets = &.{26}, .source = "package p\nx := 0h123456789\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := 1.0e\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := 1e\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := 0b2\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := 0o9\n" },
    .{ .source = "package p\nx := 1_\n" },
    .{ .offsets = &.{18}, .source = "package p\nx := 1.2.3\n" },
    .{ .source = "package p\nf :: proc() {\n\tfor a, b, c in d {\n\t}\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\tfor a, b, c, e in d {\n\t}\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\nf :: proc() {\n\tfor in d {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nforeign import _ \"a\"\n" },
    .{ .offsets = &.{25}, .source = "package p\nforeign import a {}\n" },
    .{ .offsets = &.{10}, .source = "package p\nforeign import {}\n" },
    .{ .source = "package p\nforeign import a {\"b\", \"c\"}\n" },
    .{ .source = "package p\nimport \"core:builtin\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"vendor:intrinsics\"\n" },
    .{ .source = "package p\nimport \"base:intrinsics\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \":a\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"a:\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"/a\"\n" },
    .{ .source = "package p\nimport \"a b\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"a|b\"\n" },
    .{ .source = "package p\nforeign import \"system:c\"\n" },
    .{ .offsets = &.{10}, .source = "package p\nimport \"system:c\"\n" },
    .{ .offsets = &.{27}, .source = "package p\nwhen A {\n\timport \"b\"\n}\n" },
    .{ .offsets = &.{23}, .source = "package p\nusing import \"b\"\n" },
    .{ .offsets = &.{32}, .source = "package p\nf :: proc() {\n\timport \"b\"\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\tforeign import \"b\"\n}\n" },
    .{ .offsets = &.{46}, .source = "package p\nf :: #force_inline #force_no_inline proc() {}\n" },
    .{
        .offsets = &.{56},
        .source = "package p\nf :: proc() {\n\t#force_inline #force_no_inline g()\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\tx := #force_inline #force_inline g()\n}\n" },
    .{ .offsets = &.{39}, .source = "package p\nf :: proc() {\n\t#force_inline x\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\nf :: proc() {\n\tx := a notin b\n}\n" },
    .{ .offsets = &.{30}, .source = "package p\nf :: proc() {\n\tif a notin b {\n\t}\n}\n" },
    .{ .offsets = &.{8}, .source = "package _\n" },
    .{ .offsets = &.{8}, .source = "package builtin\n" },
    .{ .offsets = &.{8}, .source = "package intrinsics\n" },
    .{ .source = "package core\n" },
    .{ .offsets = &.{29}, .source = "package p\nf :: proc(a, b := 1) {}\n" },
    .{ .offsets = &.{33}, .source = "package p\nf :: proc(a, b: int = 1) {}\n" },
    .{ .offsets = &.{33}, .source = "package p\nf :: proc(a: ..int, b: ..int) {}\n" },
    .{ .offsets = &.{27}, .source = "package p\nf :: proc(..int, ..int) {}\n" },
    .{ .offsets = &.{36}, .source = "package p\nf :: proc(a: ..int, b: int) {}\n" },
    .{ .source = "package p\nf :: proc(a: ..int, b := 1) {}\n" },
    .{ .offsets = &.{26}, .source = "package p\nf :: proc(a, b: ..int) {}\n" },
    .{ .offsets = &.{ 25, 27 }, .source = "package p\nf :: proc() -> ..int {}\n" },
    .{ .source = "package p\nf :: proc() {\n\t#partial a: switch b {\n\t}\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\ta: #partial switch b {\n\t}\n}\n" },
    .{
        .offsets = &.{25},
        .source = "package p\nf :: proc() {\n\t#partial #partial switch b {\n\t}\n}\n",
    },
    .{ .offsets = &.{21}, .source = "package p\nf :: proc($_: typeid) {}\n" },
    .{ .offsets = &.{24}, .source = "package p\nf :: proc(a: $_) {}\n" },
    .{ .offsets = &.{39}, .source = "package p\nf :: proc() #require_results {}\n" },
    .{
        .offsets = &.{46},
        .source = "package p\nf :: proc() -> int #require_results {\n\treturn 1\n}\n",
    },
    .{ .offsets = &.{13}, .source = "package p\nx: #relative ^int\n" },
    .{ .offsets = &.{13}, .source = "package p\nx: #relative(u32) ^int\n" },
    .{ .offsets = &.{ 13, 27 }, .source = "package p\nx: #relative(u32)\n" },
    .{ .offsets = &.{ 31, 37 }, .source = "package p\nf :: proc() {\n\tx := (return)\n}\n" },
    .{ .offsets = &.{ 27, 33 }, .source = "package p\nf :: proc() {\n\tg(return)\n}\n" },
    .{
        .offsets = &.{25},
        .source = "package p\nf :: proc() {\n\t#reverse #reverse for a in b {\n\t}\n}\n",
    },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#reverse for {\n\t}\n}\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := ''\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := 'ab'\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := 'a\n" },
    .{ .offsets = &.{ 15, 16 }, .source = "package p\nx := '\n" },
    .{ .offsets = &.{ 15, 17 }, .source = "package p\nx := \"a\n" },
    .{ .offsets = &.{ 15, 17, 18, 19, 20 }, .source = "package p\nx := \"a\nb\"\n" },
    .{ .offsets = &.{ 15, 18 }, .source = "package p\nx := `a\n" },
    .{ .offsets = &.{18}, .source = "package p\nx := \"\"\"a\n\"\"\"\n" },
    .{ .offsets = &.{19}, .source = "package p\nx := \"\"\"\na\"\"\"\n" },
    .{ .offsets = &.{20}, .source = "package p\nx := \"\"\"\n\ta\n\t\t\"\"\"\n" },
    .{ .offsets = &.{21}, .source = "package p\nx := \"\"\"\n  a\n\t\"\"\"\n" },
    .{ .offsets = &.{ 15, 21 }, .source = "package p\nx := \"\"\"\na\\q\n\"\"\"\n" },
    .{ .offsets = &.{ 15, 21 }, .source = "package p\nx := \"\"\"\na\n" },
    .{ .source = "package p\nx := \"\"\"\na\n\"\"\"\n" },
    .{ .source = "package p\nx := \"\"\"\n\ta\n\n\tb\n\t\"\"\"\n" },
    .{ .source = "package p\nx := \"\"\"\"\"\"\n" },
    .{ .source = "package p\nx := ```\na\n```\n" },
    .{ .offsets = &.{15}, .source = "package p\nS :: struct #raw_union #all_or_none {}\n" },
    .{ .offsets = &.{31}, .source = "package p\nS :: struct #packed #packed {}\n" },
    .{ .offsets = &.{23}, .source = "package p\nS :: struct #nope {}\n" },
    .{ .offsets = &.{33}, .source = "package p\nS :: struct #align(4) #align(8) {}\n" },
    .{ .source = "package p\nS :: struct #min_field_align(1) #max_field_align(2) #raw_union {}\n" },
    .{ .offsets = &.{41}, .source = "package p\nU :: union #shared_nil #no_nil {}\n" },
    .{ .offsets = &.{30}, .source = "package p\nU :: union #no_nil #no_nil {}\n" },
    .{ .offsets = &.{34}, .source = "package p\nU :: union #shared_nil #shared_nil {int}\n" },
    .{ .offsets = &.{28}, .source = "package p\nU :: union #maybe {int}\n" },
    .{ .offsets = &.{22}, .source = "package p\nU :: union #nope {int}\n" },
    .{ .offsets = &.{32}, .source = "package p\nU :: union #align(4) #align(8) {int}\n" },
    .{ .offsets = &.{21}, .source = "package p\nx: #sparse int\n" },
    .{ .source = "package p\nx: #sparse [E]int\n" },
    .{ .offsets = &.{18}, .source = "package p\nx: #soa int\n" },
    .{ .offsets = &.{19}, .source = "package p\nx: #simd int\n" },
    .{ .source = "package p\nx: #simd [4]f32\n" },
    .{ .offsets = &.{18}, .source = "package p\nx: #nope int\n" },
    .{ .source = "package p\nx := #partial [E]int{}\n" },
    .{ .offsets = &.{22}, .source = "package p\nx := #sparse{}\n" },
    .{
        .offsets = &.{33},
        .source = "package p\nf :: proc() {\n\t#unroll() for a in b {\n\t}\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\t#unroll(1) for a in b {\n\t}\n}\n" },
    .{
        .offsets = &.{33},
        .source = "package p\nf :: proc() {\n\t#unroll(1 = 2) for a in b {\n\t}\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\t#unroll(n = 2) for a in b {\n\t}\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\t#unroll for a in b {\n\t}\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\t#unroll for a in 0..<4 {\n\t}\n}\n" },
    .{
        .offsets = &.{ 33, 38, 39, 40, 41 },
        .source = "package p\nf :: proc() {\n\t#unroll while\n}\n",
    },
    .{ .offsets = &.{ 33, 36, 38, 39 }, .source = "package p\nU :: union($T: typeid, int) {T}\n" },
    .{
        .offsets = &.{ 36, 38, 39, 40, 41 },
        .source = "package p\nS :: struct($T: typeid, $U) {}\n",
    },
    .{ .offsets = &.{27}, .source = "package p\nS :: struct(int, $T: typeid) {}\n" },
    .{ .offsets = &.{30}, .source = "package p\nS :: struct(N: int, $T: typeid) {}\n" },
    .{ .source = "package p\nx: = 1\n" },
    .{ .source = "package p\nx : : 1\n" },
    .{ .offsets = &.{ 18, 19 }, .source = "package p\nA, B :: 1\n" },
    .{ .offsets = &.{18}, .source = "package p\nA, B := 1\n" },
    .{ .offsets = &.{ 15, 19 }, .source = "package p\nA :: 1, 2\n" },
    .{ .offsets = &.{20}, .source = "package p\nf :: proc(a\n: int) {}\n" },
    .{ .source = "package p\nf :: proc() {\n\t#no_bounds_check #unroll for a in b {\n\t}\n}\n" },
    .{
        .offsets = &.{ 33, 42, 48, 52, 60 },
        .source = "package p\nf :: proc() {\n\t#unroll #reverse for a in b {\n\t}\n}\n",
    },
    .{
        .offsets = &.{25},
        .source = "package p\nf :: proc() {\n\t#reverse #unroll for a in b {\n\t}\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\tdefer a: for {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\tproc() ---\n}\n" },
    .{ .source = "package p\nx: [dynamic; 4]int\n" },
    .{
        .offsets = &.{ 40, 46, 47, 49 },
        .source = "package p\nf :: proc() {\n\tx := [dynamic; ]int{}\n}\n",
    },
    .{ .offsets = &.{ 23, 26 }, .source = "package p\nA :: enum {\n\tB\n\t, C\n}\n" },
    .{
        .offsets = &.{ 25, 28, 30, 31, 33, 36 },
        .source = "package p\nf :: proc(a: int\n\t, b: int) {}\n",
    },
    .{ .offsets = &.{32}, .source = "package p\nf :: proc() {\n\tg(..a, b)\n}\n" },
    .{ .source = "package p\nf :: proc() {\n\tg(..a, b = c)\n}\n" },
    .{ .offsets = &.{ 12, 13 }, .source = "package p\nx: ..int\n" },
    .{ .offsets = &.{15}, .source = "package p\nx := ..a\n" },
    .{
        .offsets = &.{ 15, 28, 30, 35, 36 },
        .source = "package p\nS :: struct {\n\ta: ..int,\n}\n",
    },
    .{ .offsets = &.{30}, .source = "package p\nf :: proc(#subtype a: T) {}\n" },
    .{ .source = "package p\nS :: struct {\n\t#subtype a: T,\n}\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) { mov r, a; }\n" },
    .{ .offsets = &.{40}, .source = "package p\nA :: asm(a: i32) -> (r: i32) [1] { mov r, a; }\n" },
    .{
        .offsets = &.{41},
        .source = "package p\nA :: asm(a: i32) -> (r: i32) [#foo] { mov r, a; }\n",
    },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [#volatile] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [#clobber x] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [a = r] { mov r, a; }\n" },
    .{
        .offsets = &.{ 45, 47, 50, 64 },
        .source = "package p\nA :: asm(a: i32) -> (r: i32) [a = r: i32] { mov r, a; }\n",
    },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [a: i32 = r] { mov r, a; }\n" },
    .{
        .offsets = &.{ 41, 44 },
        .source = "package p\nA :: asm(a: i32) -> (r: i32) [a, r] { mov r, a; }\n",
    },
    .{
        .offsets = &.{51},
        .source = "package p\nA :: asm(a: i32) -> (r: i32) [#volatile, 1] { mov r, a; }\n",
    },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [x: i32] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [x: i32 = eax] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [a -> r] { mov r, a; }\n" },
    .{
        .offsets = &.{51},
        .source = "package p\nA :: asm(a: i32) -> (r: i32) [a -> r: i32] { mov r, a; }\n",
    },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [#align_stack] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [#pure] { mov r, a; }\n" },
    .{ .source = "package p\nA :: asm(a: i32) -> (r: i32) [] { mov r, a; }\n" },
    .{ .source = "package p\nf :: proc() {\n\tx: for {\n\t}\n}\n" },
    .{ .offsets = &.{29}, .source = "package p\nf :: proc() {\n\tfor x := 1; ; {\n\t}\n}\n" },
    .{ .offsets = &.{ 29, 38 }, .source = "package p\nf :: proc() {\n\tif () {\n\t}\n}\n" },
    .{ .offsets = &.{32}, .source = "package p\nf :: proc() {\n\tswitch ; {\n\t}\n}\n" },
    .{
        .offsets = &.{ 36, 42, 45 },
        .source = "package p\nf :: proc() {\n\tif x := 1; do g()\n}\n",
    },
    .{
        .offsets = &.{33},
        .source = "package p\nf :: proc() {\n\t#unroll for a, b, c in d {\n\t}\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\t#unroll for a, b in d {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#partial a: for {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#partial a: if b {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#partial a: {\n\t}\n}\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#partial a: g()\n}\n" },
    .{ .offsets = &.{ 28, 35 }, .source = "package p\nf :: proc() {\n\tg((return))\n}\n" },
    .{ .offsets = &.{ 31, 37 }, .source = "package p\nf :: proc() {\n\tx := (return 1)\n}\n" },
    .{
        .offsets = &.{ 41, 47 },
        .source = "package p\nf :: proc() {\n\tx := a or_else (return)\n}\n",
    },
    .{
        .offsets = &.{ 42, 48 },
        .source = "package p\nf :: proc() {\n\tx := g(a or_else return)\n}\n",
    },
    .{
        .offsets = &.{ 39, 40 },
        .source = "package p\nf :: proc() {\n\tx := a or_else return\n}\n",
    },
    .{ .source = "package p\nf :: proc() {\n\tg(proc() { return })\n}\n" },
    .{
        .offsets = &.{0},
        .source = "#+feature integer-division-by-zero:trap integer-division-by-zero:zero\n" ++
            "package p\n",
    },
    .{
        .offsets = &.{0},
        .source = "#+feature integer-division-by-zero:trap,integer-division-by-zero:self\n" ++
            "package p\n",
    },
    .{ .source = "#+feature dynamic-literals\npackage p\n" },
    .{ .source = "#+feature integer-division-by-zero:zero\npackage p\n" },
    .{ .source = "package p\nx := g(\n\ta\n)\n" },
    .{ .source = "package p\nx := T{\n\ta\n}\n" },
    .{ .source = "package p\nx := (\n\ta\n)\n" },
    .{ .source = "package p\nx := [2]int{\n\t1,\n\t2\n}\n" },
    .{ .source = "package p\nf :: proc(\n\ta: int\n) {}\n" },
    .{ .source = "package p\nE :: enum {\n\tA,\n\tB\n}\n" },
    .{ .source = "package p\nx := a[\n\t1\n]\n" },
    .{ .offsets = &.{17}, .source = "package p\n\nx := 1 #+build linux\n" },
    .{ .offsets = &.{26}, .source = "package p\n\nf :: proc() {\n}#+build linux\n" },
    .{
        .offsets = &.{ 31, 45, 47 },
        .source = "package p\n\nf :: proc() {\n\tcall(#+build linux\n}\n",
    },
    .{ .offsets = &.{ 26, 40, 42 }, .source = "package p\n\nx := [2]int{1, #+build linux\n}\n" },
    .{
        .offsets = &.{ 25, 40, 41 },
        .source = "package p\n\nx :: struct { #+build linux\n a: int }\n",
    },
    .{ .offsets = &.{ 14, 15 }, .source = "package p\n\nx : #+build linux\n" },
    .{ .offsets = &.{8}, .source = "package #+build linux\n" },
    .{ .offsets = &.{0}, .source = "import #+x\npackage p\n" },
    .{ .offsets = &.{ 10, 17 }, .source = "package p\nimport #+x\n" },
    .{ .offsets = &.{ 27, 36 }, .source = "package p\nf :: proc() { if #+x {} }\n" },
    .{ .offsets = &.{ 26, 32 }, .source = "package p\nf :: proc() { a.#+x }\n" },
    .{ .offsets = &.{ 26, 30, 32 }, .source = "package p\nx :: enum { a = #+x\n}\n" },
    .{ .offsets = &.{ 20, 28 }, .source = "package p\nf :: proc(#+x) {}\n" },
    .{ .offsets = &.{18}, .source = "package p\nx := 1; #+build linux\n" },
    .{ .offsets = &.{11}, .source = "package p\n\n#+build linux\nx := 1\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() {\n\t#+build linux\n}\n" },
    .{ .offsets = &.{ 40, 49 }, .source = "package p\nf :: proc() { switch x { case #+x: } }\n" },
    .{ .offsets = &.{ 20, 31 }, .source = "package p\nx := a if #+x else b\n" },
    .{ .offsets = &.{25}, .source = "package p\nf :: proc() -> #+x\n" },
    .{ .offsets = &.{ 12, 24 }, .source = "package p\n@(#+x) y := 1\n" },
    .{ .offsets = &.{ 11, 17, 18 }, .source = "package p\n@#+x\ny := 1\n" },
    .{ .offsets = &.{ 16, 20 }, .source = "package p\n\nx := \"abc" },
    .{ .offsets = &.{ 31, 35, 36 }, .source = "package p\n\nf :: proc() {\n\tx := \"abc\n" },
    .{ .offsets = &.{ 31, 35 }, .source = "package p\n\nf :: proc() {\n\tx := `abc" },
    .{ .offsets = &.{17}, .source = "package p\n\n/* abc" },
    .{ .offsets = &.{37}, .source = "package p\n\nf :: proc() {\n\tx := 1 /* c" },
    .{ .offsets = &.{ 38, 39 }, .source = "package p\n\nf :: proc() {\n\tx := f(1 /* c" },
    .{ .offsets = &.{ 16, 18 }, .source = "package p\n\nx := 'a" },
    .{ .offsets = &.{ 16, 22 }, .source = "package p\n\nx := \"\"\"abc" },
    .{ .offsets = &.{35}, .source = "package p\n\nf :: proc() {\n\tx := g(1," },
    .{ .offsets = &.{ 33, 34 }, .source = "package p\n\nf :: proc() {\n\tx := T{1" },
    .{ .offsets = &.{32}, .source = "package p\n\nf :: proc() {\n\tif x {" },
    .{ .offsets = &.{ 31, 32 }, .source = "package p\n\nS :: struct {\n\ta: int" },
    .{ .offsets = &.{32}, .source = "package p\n\nf :: proc() {\n\tx := 1" },
    .{ .source = "package p\n\nx :: 1" },
    .{ .source = "package p" },
    .{ .offsets = &.{7}, .source = "package" },
    .{ .offsets = &.{25}, .source = "package p\n\nS :: struct {a, : int}\n" },
    .{ .offsets = &.{22}, .source = "package p\n\nf :: proc(a, : int) {}\n" },
    .{ .offsets = &.{24}, .source = "package p\n\nS :: struct {: int}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nf :: proc() -> (a, : int) {}\n" },
    .{ .offsets = &.{28}, .source = "package p\n\nS :: struct {a, b, : int, c: int}\n" },
    .{ .offsets = &.{27}, .source = "package p\n\nS :: struct {int, : int}\n" },
    .{ .offsets = &.{31}, .source = "package p\n\nS :: struct {using a, : int}\n" },
    .{ .source = "package p\n\nx := 1e5abc\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1eabc\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1e309a\n" },
    .{ .source = "package p\n\nx := 1e0a\n" },
    .{ .source = "package p\n\nx := 0d1e5a\n" },
    .{ .source = "package p\n\nx := 1e5a_\n" },
    .{ .source = "package p\n\nx := 1e5af0\n" },
    .{ .source = "package p\n\nx := 1e_5a\n" },
    .{ .source = "package p\n\nx := 1e5_a\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1.5e5a\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1e-5a\n" },
    .{ .source = "package p\n\nx := 1e5i\n" },
    .{ .source = "package p\n\nx := 1e5ai\n" },
    .{ .offsets = &.{21}, .source = "package p\n\nx := 0x1e5g\n" },
    .{ .source = "package p\n\nx := 1e+5a\n" },
    .{ .source = "package p\n\nx := 1e308f\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1e\n" },
    .{ .offsets = &.{16}, .source = "package p\n\nx := 1ea5\n" },
    .{ .source = "package p\n\nx := 12e3e4\n" },
    .{ .source = "\n" },
    .{ .offsets = &.{2}, .source = "//" },
    .{ .offsets = &.{5}, .source = "// a\n" },
    .{ .offsets = &.{7}, .source = "/* a */" },
    .{ .offsets = &.{9}, .source = "/* a */\n\n" },
    .{ .offsets = &.{14}, .source = "#+build linux\n" },
    .{ .source = "// a\n/* b */\npackage p\n" },
};

const literal_bytes_max: u32 = 64;

const literals_accepted = [_][]const u8{
    "0",
    "1_000",
    "1__0",
    "1_",
    "0_1",
    "007",
    "0b10",
    "0b_1",
    "0o17",
    "0d19",
    "0z1b",
    "0x1F",
    "0x_F",
    "0xF_",
    "0h3f80",
    "0h3f800000",
    "0h3ff0000000000000",
    "0h3f_80",
    "1.5",
    "1.5e3",
    "1.5e-3",
    "1e3",
    "1e+3",
    "1.",
    "1.e3",
    "1.5i",
    "1i",
    "1j",
    "1k",
    "1.5j",
    "1.5k",
    "1e3i",
    "1_0.5_0",
    "1._5",
    "1e_3",
    "340282366920938463463374607431768211455",
    "340282366920938463463374607431768211456",
    "'a'",
    "'\\n'",
    "'\\x41'",
    "'\\u0041'",
    "'\\U00000041'",
    "'\\uD800'",
    "'\\101'",
    "'\\''",
    "'\"'",
    "'\\\"'",
    "'\\\\'",
    "'\xc3\xa9'",
    "'\\e'",
    "\"\"",
    "\"a\"",
    "\"\\n\\t\\a\\b\\f\\v\\r\\e\\\\\"",
    "\"\\x41\"",
    "\"\\xff\"",
    "\"\\u00e9\"",
    "\"\\U0010FFFF\"",
    "\"\\uDC00\"",
    "\"\\377\"",
    "\"\\'\"",
    "\"'\"",
    "`a`",
    "`\\q`",
    "``",
    "`\"`",
    "\"`\"",
};

const literals_refused = [_][]const u8{
    "0b12",
    "0b",
    "0o18",
    "0o",
    "0d1a",
    "0d",
    "0z1c",
    "0z",
    "0x1G",
    "0x",
    "0h3f8",
    "0h3f80000",
    "0h3ff00000000000000",
    "0h",
    "1.5e",
    "1.5e+",
    "0x1i",
    "1.5l",
    "1ee3",
    "1e3.5",
    "1e999",
    "0b1.5",
    "0x1.5",
    "0xi",
    "'ab'",
    "''",
    "'\\q'",
    "'\\x4'",
    "'\\x4g'",
    "'\\u041'",
    "'\\U00110000'",
    "'\\400'",
    "'\xc3\xa9a'",
    "'\\0'",
    "'\\018'",
    "\"\\q\"",
    "\"\\x4\"",
    "\"\\u00e\"",
    "\"\\U00110000\"",
    "\"\\378\"",
    "\"\\400\"",
    "\"\\0\"",
};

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

fn literal_expect(machine: *Machine, literal: []const u8, is_refused: bool) !void {
    assert(literal.len > 0);
    assert(literal.len < literal_bytes_max);

    var buffer: [literal_bytes_max + 16]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    try out.print("package p\nx := {s}\n", .{literal});
    try std.testing.expectEqual(.complete, try machine.parse(out.buffered()));

    if ((machine.tree.diagnostic_slice().len > 0) == is_refused) return;

    std.debug.print("MISMATCH {s}\n", .{literal});

    return error.TestUnexpectedResult;
}

fn offsets_match(machine: *const Machine, expected: []const u32) bool {
    assert(expected.len <= machine.tree.diagnostics.capacity());
    assert(std.sort.isSorted(u32, expected, {}, std.sort.asc(u32)));

    const diagnostics = machine.tree.diagnostic_slice();

    for (diagnostics) |diagnostic| {
        if (std.mem.findScalar(u32, expected, diagnostic.span.offset) == null) return false;
    }

    for (expected) |offset| {
        const is_reported = for (diagnostics) |diagnostic| {
            if (diagnostic.span.offset == offset) break true;
        } else false;

        if (!is_reported) return false;
    }

    return true;
}
test "each source reports its errors where the Odin compiler reports them" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var mismatches: u32 = 0;

    for (&cases) |*case| {
        const outcome = try machine.parse(case.source);

        try std.testing.expectEqual(.complete, outcome);

        if (offsets_match(machine, case.offsets)) continue;

        mismatches += 1;

        std.debug.print("MISMATCH \"{s}\": odin {any}, scylla", .{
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

test "each literal is accepted or refused as the Odin compiler does it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&literals_accepted) |literal| {
        try literal_expect(machine, literal, false);
    }

    for (&literals_refused) |literal| {
        try literal_expect(machine, literal, true);
    }
}

test "each source that runs out of events says so at every capacity" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&cases) |*case| {
        try capacities_expect(machine, case.source);
    }
}
