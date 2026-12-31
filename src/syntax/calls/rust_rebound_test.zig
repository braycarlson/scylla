const rust_rows_expect = @import("../calls_test.zig").rust_rows_expect;

test "a rust let hides an item of its block from its own end on" {
    const source =
        \\pub struct Node(u32);
        \\pub struct Other(u32);
        \\impl Node { fn go(&self) -> u32 { self.0 } }
        \\impl Other { fn go(&self) -> u32 { self.0 } }
        \\type Held = Option<fn() -> u32>;
        \\fn plain() -> u32 { 1 }
        \\fn after() -> u32 { let f = plain; let held = f(); fn f() -> u32 { 2 } held }
        \\fn before() -> u32 { let held = f(); let f = plain; fn f() -> u32 { 2 } held + f() }
        \\fn first() -> u32 { fn f() -> u32 { 2 } let held = f(); let f = plain; held + f() }
        \\fn itself() -> u32 { let f = f; fn f() -> u32 { 2 } f() }
        \\fn closed() -> u32 { let f = plain; let g = || f(); fn f() -> u32 { 2 } g() }
        \\fn inner() -> u32 { let f = plain; { let held = f(); fn f() -> u32 { 2 } held } }
        \\fn given(f: fn() -> u32) -> u32 { fn f() -> u32 { 2 } f() }
        \\fn replaced(f: fn() -> u32) -> u32 { let f = plain; fn f() -> u32 { 2 } f() }
        \\fn matched(held: Held) -> u32 {
        \\    match held { Some(f) => { fn f() -> u32 { 2 } f() } None => 0 }
        \\}
        \\fn looped() -> u32 { for f in [plain] { fn f() -> u32 { 2 } return f(); } 0 }
        \\fn printed() { let f = plain; println!("{}", f()); fn f() -> u32 { 2 } }
        \\fn typed() -> u32 {
        \\    let (f, g) = (Node(1), Other(2));
        \\    fn f() -> Other { Other(1) }
        \\    fn g() -> Node { Node(1) }
        \\    f.go() + g.go()
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{ 6, 2 },
        &.{},
        &.{ 8, 2 },
        &.{},
        &.{10},
        &.{},
        &.{12},
        &.{2},
        &.{},
        &.{15},
        &.{},
        &.{17},
        &.{},
        &.{2},
        &.{},
        &.{21},
        &.{},
        &.{23},
        &.{},
        &.{2},
        &.{},
        &.{ 0, 1 },
        &.{},
        &.{},
    });
}

test "a rust local has no type after a macro that binds its name again" {
    const source =
        \\pub struct Node(u32);
        \\pub struct Other(u32);
        \\impl Node { fn go(&self) -> u32 { self.0 } }
        \\impl Other { fn go(&self) -> u32 { self.0 } }
        \\macro_rules! make { ($name:ident) => { let $name = Other(1); }; }
        \\macro_rules! through { ($name:ident) => { make!($name); }; }
        \\fn simple() -> u32 { let node = Node(1); make!(node); node.go() }
        \\fn earlier() -> u32 {
        \\    let node = Node(1);
        \\    let held = node.go();
        \\    make!(node);
        \\    held + node.go()
        \\}
        \\fn passed() -> u32 { let node = Node(1); through!(node); node.go() }
        \\fn again() -> u32 { make!(node); let _held = node.go(); let node = Node(2); node.go() }
        \\fn elsewhere() -> u32 { let node = Node(1); make!(one); node.go() + one.0 }
        \\fn given(node: &Node) -> u32 { make!(node); node.go() }
        \\fn shared() -> u32 { let node = Node(1); make!(node); let held = &node; held.go() }
        \\fn printed() { let node = Node(1); make!(node); println!("{}", node.go()); }
        \\fn captured() -> u32 { let node = Node(1); make!(node); let held = || node.go(); held() }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{0},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{11},
        &.{},
    });
}
