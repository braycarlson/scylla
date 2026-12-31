const rust_rows_expect = @import("../calls_test.zig").rust_rows_expect;

test "a rust function that a let holds is called by the name of the local" {
    const source =
        \\pub struct Node(u32);
        \\pub struct Other(u32);
        \\pub trait Go { fn goes(&self) -> u32; fn made() -> u32 { 3 } }
        \\impl Node {
        \\    fn go(&self) -> u32 { self.0 }
        \\    fn new() -> Node { Node(1) }
        \\    fn own(&self) -> u32 { let f = Self::go; f(self) }
        \\}
        \\impl Go for Node { fn goes(&self) -> u32 { 1 } }
        \\impl Go for Other { fn goes(&self) -> u32 { 2 } }
        \\fn plain() -> u32 { 1 }
        \\fn other() -> u32 { 2 }
        \\fn same<T>(value: T) -> T { value }
        \\fn once() -> u32 { let f = plain; f() + f() }
        \\fn chained() -> u32 { let f = plain; let g = (f); (g)() }
        \\fn again() -> u32 {
        \\    let f = plain;
        \\    { let f = other; f(); }
        \\    let held = f();
        \\    let f = other;
        \\    held + f()
        \\}
        \\fn over() -> u32 { let plain = other; plain() }
        \\fn associated() -> u32 { let f = Node::new; let g = Node::go; g(&f()) + f().go() }
        \\fn bound(one: &Node, two: &Other) -> u32 {
        \\    let f = Go::goes;
        \\    let g = Go::goes;
        \\    f(one) + g(two)
        \\}
        \\fn generic<T: Go>(one: &T) -> u32 { let f = T::goes; let g = T::made; f(one) + g() }
        \\fn typed() -> u32 { let f = same; f(Node(1)).go() }
        \\fn captured() -> u32 {
        \\    let f = plain;
        \\    let g = || f();
        \\    g() + (|f: fn() -> u32| f())(other)
        \\}
        \\fn printed() {
        \\    let f = plain;
        \\    println!("{}", f());
        \\    assert!({ let f = other; f() } == f());
        \\}
        \\fn turned(count: u32) -> u32 {
        \\    let f = turned;
        \\    if count == 0 { 0 } else { f(count - 1) }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 7, 7 },
        &.{7},
        &.{ 8, 7, 8 },
        &.{8},
        &.{ 2, 3, 2, 3 },
        &.{ 5, 6 },
        &.{ 0, 1 },
        &.{ 2, 9 },
        &.{19},
        &.{7},
        &.{ 7, 8, 7 },
        &.{21},
    });
}

test "a rust local that can hold another function has no edge" {
    const source =
        \\pub struct Node(u32);
        \\fn plain() -> u32 { 1 }
        \\fn other() -> u32 { 2 }
        \\fn typed() -> u32 { let f: fn() -> u32 = plain; f() }
        \\fn cast() -> u32 { let mut f = plain as fn() -> u32; f(); f = other; f() }
        \\fn chosen(flag: bool) -> u32 { let f = if flag { plain } else { other }; f() }
        \\fn given(f: fn() -> u32) -> u32 { let g = f; g() }
        \\fn listed() -> u32 { let f = [plain, other]; f[0]() }
        \\fn built() -> Node { let f = Node; f(1) }
        \\fn library() -> String { let f = String::from; f("a") }
        \\fn taken(plain: fn() -> u32) -> u32 { let f = plain; f() }
        \\fn configured() -> u32 { let f = plain; #[cfg(any())] let f = other; f() }
        \\fn some(held: Option<fn() -> u32>) -> u32 {
        \\    let f = plain;
        \\    if let Some(f) = held { f() } else { 0 }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
    });
}

test "a rust local has no edge in a file whose macro binds a name again" {
    const source =
        \\macro_rules! declare { ($name:ident) => { let mut $name = other; }; }
        \\fn plain() -> u32 { 1 }
        \\fn other() -> u32 { 2 }
        \\fn rebound() -> u32 { let f = plain; declare!(f); f() }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
    });
}
