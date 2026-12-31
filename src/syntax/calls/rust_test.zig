const rust_rows_expect = @import("../calls_test.zig").rust_rows_expect;

test "a rust alias is reached through a module an import and a glob" {
    const source =
        \\pub trait Go { fn go(&self) {} }
        \\pub mod system {
        \\    pub struct Held;
        \\    impl Held { pub fn new() -> Self { Held } }
        \\    impl Held { pub fn go(&self) {} }
        \\    pub type Plain = Held;
        \\    impl Plain { pub fn more(&self) {} }
        \\    pub mod inner { pub type Deep = super::Plain; }
        \\}
        \\pub struct Held;
        \\impl Held { pub fn go(&self) {} }
        \\#[allow(unused)]
        \\impl Held { pub fn more(&self) {} }
        \\pub fn a(plain: &system::Plain, deep: system::inner::Deep) {
        \\    plain.go();
        \\    plain.more();
        \\    deep.go();
        \\    deep.more();
        \\}
        \\pub fn b(own: Held, held: &system::Held) {
        \\    own.go();
        \\    own.more();
        \\    held.go();
        \\    held.more();
        \\}
        \\pub fn c() {
        \\    system::Plain::new().more();
        \\    system::inner::Deep::new().go();
        \\    system::Held::new().more();
        \\}
        \\use system::Plain as Renamed;
        \\impl Go for Renamed {}
        \\pub fn d(renamed: &Renamed, own: &Held) {
        \\    renamed.more();
        \\    Go::go(renamed);
        \\    own.go();
        \\}
        \\pub mod user {
        \\    use super::system::{inner::Deep, Plain};
        \\    pub fn e(plain: Plain, deep: &Deep) {
        \\        plain.go();
        \\        plain.more();
        \\        deep.go();
        \\        deep.more();
        \\        Plain::new().go();
        \\    }
        \\}
        \\pub mod globbed {
        \\    use super::system::*;
        \\    pub fn f(plain: Plain, held: &Held) {
        \\        plain.go();
        \\        plain.more();
        \\        held.more();
        \\        Plain::new().go();
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 3, 2, 3 },
        &.{ 4, 5, 2, 3 },
        &.{ 1, 3, 1, 2, 1, 3 },
        &.{ 3, 0, 4 },
        &.{ 2, 3, 2, 3, 1, 2 },
        &.{ 2, 3, 3, 1, 2 },
    });
}

test "a rust alias of a wrapper or a collection gives the type inside" {
    const source =
        \\use std::collections::HashMap;
        \\use std::rc::Rc;
        \\pub struct First;
        \\impl First { pub fn go(&self) {} pub fn next(&self) -> Held { todo!() } }
        \\pub struct Held { pub first: First, pub list: List, pub named: Option<First> }
        \\pub type List = Vec<First>;
        \\pub type Plain = Held;
        \\pub type Shared = Rc<Held>;
        \\pub type Table = HashMap<u8, First>;
        \\pub type Slice<'a> = &'a [First];
        \\pub type Fixed = [First; 4];
        \\pub type Maybe = Option<First>;
        \\pub type Tried<T> = Result<T, First>;
        \\pub fn a(plain: Plain, shared: &Shared) {
        \\    plain.first.go();
        \\    plain.list[0].go();
        \\    shared.first.go();
        \\    shared.list[1].go();
        \\    shared.first.next().first.go();
        \\}
        \\pub fn b(list: List, slice: Slice, fixed: &Fixed, table: Table) {
        \\    list[0].go();
        \\    slice[0].go();
        \\    fixed[0].go();
        \\    table[&1].go();
        \\}
        \\pub fn c(list: &List, slice: Slice, fixed: Fixed) {
        \\    for one in list { one.go(); }
        \\    for one in slice { one.go(); }
        \\    for one in &fixed { one.go(); }
        \\    for one in list.iter() { one.go(); }
        \\}
        \\pub fn d(maybe: Maybe, tried: Tried<Held>, held: &Maybe) {
        \\    if let Some(one) = &maybe { one.go(); }
        \\    maybe.unwrap().go();
        \\    if let Ok(one) = &tried { one.first.go(); }
        \\    if let Some(one) = held { one.go(); }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 0, 0, 0, 0, 1 },
        &.{ 0, 0, 0, 0 },
        &.{ 0, 0, 0, 0 },
        &.{ 0, 0, 0, 0 },
    });
}

test "a rust alias of an alias keeps the arguments of both" {
    const source =
        \\use std::marker::PhantomData;
        \\
        \\#[derive(Clone, Copy)]
        \\pub struct Wrapper<K, T> {
        \\    pub file: K,
        \\    pub value: T,
        \\}
        \\
        \\pub struct Ptr<N>(PhantomData<N>);
        \\
        \\#[derive(Clone, Copy)]
        \\pub struct Erased(u32);
        \\
        \\pub struct Local<N>(PhantomData<N>);
        \\
        \\pub type InFile<T> = Wrapper<u32, T>;
        \\pub type AstId<N> = crate::InFile<Local<N>>;
        \\pub type ErasedAstId = crate::InFile<Erased>;
        \\
        \\impl<N> AstId<N> {
        \\    pub fn to_node(&self) -> u32 {
        \\        self.to_ptr();
        \\        self.erase().to_range()
        \\    }
        \\
        \\    pub fn to_ptr(&self) -> Ptr<N> {
        \\        Ptr(PhantomData)
        \\    }
        \\
        \\    pub fn erase(&self) -> ErasedAstId {
        \\        crate::InFile { file: self.file, value: Erased(1) }
        \\    }
        \\}
        \\
        \\impl ErasedAstId {
        \\    pub fn to_range(&self) -> u32 {
        \\        self.to_ptr().0
        \\    }
        \\
        \\    pub fn to_ptr(&self) -> Erased {
        \\        self.value
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{ 1, 2, 3 },
        &.{},
        &.{},
        &.{4},
        &.{},
    });
}

test "a rust alias passes its own arguments to the alias it names" {
    const source =
        \\use std::marker::PhantomData;
        \\use std::rc::Rc;
        \\
        \\pub struct Wrap<K, T>(K, PhantomData<T>);
        \\pub struct Array<T, const N: usize>([T; N]);
        \\pub struct Held<'a, T>(&'a T);
        \\type Outer<T> = Inner<T, u8>;
        \\type Inner<A, B> = Wrap<B, A>;
        \\type Swapped<K, T> = Wrap<T, K>;
        \\type Four<T> = Array<T, 4>;
        \\type Size = u32;
        \\type Named = Wrap<Size, u64>;
        \\type Short<'a> = Held<'a, u8>;
        \\type Nested<T> = Wrap<Vec<T>, Option<Inner<T, u16>>>;
        \\
        \\impl Wrap<u8, u32> {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\
        \\    pub fn made() -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Wrap<u32, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        2
        \\    }
        \\
        \\    pub fn made() -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl Wrap<u32, u64> {
        \\    pub fn go(&self) -> u32 {
        \\        3
        \\    }
        \\
        \\    pub fn made() -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\impl Wrap<Vec<u8>, Option<Wrap<u16, u8>>> {
        \\    pub fn go(&self) -> u32 {
        \\        4
        \\    }
        \\
        \\    pub fn made() -> u32 {
        \\        4
        \\    }
        \\}
        \\
        \\impl Array<u8, 4> {
        \\    pub fn go(&self) -> u32 {
        \\        5
        \\    }
        \\}
        \\
        \\impl Array<u8, 5> {
        \\    pub fn go(&self) -> u32 {
        \\        6
        \\    }
        \\}
        \\
        \\impl<'a> Held<'a, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        7
        \\    }
        \\}
        \\
        \\impl Held<'_, u16> {
        \\    pub fn go(&self) -> u32 {
        \\        8
        \\    }
        \\}
        \\
        \\pub fn receivers(
        \\    a: Outer<u32>,
        \\    b: &Swapped<u8, u32>,
        \\    c: Rc<Named>,
        \\    d: Box<Nested<u8>>,
        \\    e: Four<u8>,
        \\    f: Array<u8, 5>,
        \\    g: Short<'_>,
        \\    h: Held<'static, u16>,
        \\) -> u32 {
        \\    a.go() + b.go() + c.go() + d.go() + e.go() + f.go() + g.go() + h.go()
        \\}
        \\
        \\pub fn paths() -> u32 {
        \\    Outer::<u32>::made()
        \\        + Swapped::<u8, u32>::made()
        \\        + Named::made()
        \\        + Nested::<u8>::made()
        \\        + <Inner<u32, u8>>::made()
        \\        + Wrap::<Size, u8>::made()
        \\}
        \\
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
        &.{ 0, 2, 4, 6, 8, 9, 10, 11 },
        &.{ 1, 3, 5, 7, 1, 3 },
    });
}

test "a rust alias stands for the type it names" {
    const source =
        \\use std::marker::PhantomData;
        \\pub struct Graph<const DIRECTED: bool, N> { kind: PhantomData<N> }
        \\pub struct Held;
        \\pub type DiGraph<N> = Graph<true, N>;
        \\pub type Plain = Held;
        \\pub type Twice = Plain;
        \\impl Held { pub fn new() -> Self { Held } pub fn go(&self) {} }
        \\impl Plain { pub fn more(&self) {} }
        \\impl<const D: bool, N> Default for Graph<D, N> { fn default() -> Self { todo!() } }
        \\impl<const D: bool, N> Graph<D, N> { pub fn add(&self) {} }
        \\impl<const D: bool, N> Graph<D, N> { pub fn itself(self) -> Self { self } }
        \\impl<N> DiGraph<N> { pub fn sccs(&self) {} }
        \\impl<N> DiGraph<N> { pub fn both(&self) { self.add(); self.sccs(); } }
        \\pub fn built() { let graph = DiGraph::<u8>::default(); graph.add(); graph.sccs(); }
        \\pub fn typed(graph: &DiGraph<u8>) { graph.add(); graph.sccs(); }
        \\pub fn chained(graph: DiGraph<u8>) { graph.itself().sccs(); }
        \\pub fn started() { DiGraph::<u8>::default().itself().add(); }
        \\pub fn plain(one: Plain, two: &Twice) { one.go(); one.more(); two.go(); }
        \\pub fn made() { Plain::new().go(); Plain::new().more(); Twice::new().go(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 4, 6 },
        &.{ 3, 4, 6 },
        &.{ 4, 6 },
        &.{ 5, 6 },
        &.{ 3, 4, 5 },
        &.{ 1, 2, 1 },
        &.{ 0, 1, 0, 2, 0, 1 },
    });
}

test "a rust alias takes its defaults and a method call the inherent method first" {
    const source =
        \\use std::fmt::Debug;
        \\
        \\pub struct List<T, const CAP: usize> {
        \\    pub held: [T; CAP],
        \\}
        \\
        \\type Narrow<T = u8, const N: usize = 4> = List<T, N>;
        \\type Paired<T, U = Vec<T>> = Wrap<T, U>;
        \\
        \\pub struct Wrap<K, T>(pub K, pub T);
        \\
        \\pub trait Listed {
        \\    fn len(&self) -> usize;
        \\    fn first(&self) -> u32;
        \\}
        \\
        \\impl<T, const CAP: usize> List<T, CAP> {
        \\    pub fn len(&self) -> usize {
        \\        CAP
        \\    }
        \\}
        \\
        \\impl<A, const N: usize> Listed for List<A, N> {
        \\    fn len(&self) -> usize {
        \\        self.len()
        \\    }
        \\
        \\    fn first(&self) -> u32 {
        \\        self.len() as u32 + Listed::first(self)
        \\    }
        \\}
        \\
        \\impl Narrow {
        \\    pub fn go(&self) -> u32 {
        \\        self.len() as u32
        \\    }
        \\}
        \\
        \\impl Narrow<u16> {
        \\    pub fn go(&self) -> u32 {
        \\        self.len() as u32
        \\    }
        \\}
        \\
        \\impl Narrow<u16, 8> {
        \\    pub fn go(&self) -> u32 {
        \\        self.first()
        \\    }
        \\}
        \\
        \\impl Paired<u8> {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Paired<u8, u16> {
        \\    pub fn go(&self) -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl<T: Debug> Wrap<Option<T>, T> {
        \\    pub fn go(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\pub fn all(one: Narrow, two: Narrow<u16>, three: List<u16, 8>, four: List<u8, 4>) -> u32 {
        \\    one.go() + two.go() + three.go() + four.go() + one.len() as u32
        \\}
        \\
        \\pub fn paired(one: Paired<u8>, two: Wrap<u8, u16>, three: Wrap<u8, Vec<u8>>) -> u32 {
        \\    one.go() + two.go() + three.go()
        \\}
        \\
        \\pub fn repeated<P: Debug>(one: Wrap<Option<P>, P>, two: &Wrap<Option<u8>, u8>) -> u32 {
        \\    one.go() + two.go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{ 2, 4 },
        &.{2},
        &.{2},
        &.{4},
        &.{},
        &.{},
        &.{},
        &.{ 5, 6, 7, 5, 2 },
        &.{ 8, 9, 8 },
        &.{ 10, 10 },
    });
}

test "a rust alias takes its defaults in a type and leaves them open in a call" {
    const source =
        \\pub struct General<C, S> {
        \\    held: C,
        \\    steps: S,
        \\}
        \\
        \\pub type Auto<C, S = Vec<u8>> = General<C, S>;
        \\
        \\impl<C> Auto<C> {
        \\    pub fn tracked(held: C) -> Self {
        \\        Self::made(held)
        \\    }
        \\
        \\    pub fn kind(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl<C> Auto<C, usize> {
        \\    pub fn new(held: C) -> Self {
        \\        Self::made(held)
        \\    }
        \\
        \\    pub fn count(&self) -> usize {
        \\        self.steps
        \\    }
        \\}
        \\
        \\impl<C, S: Default> General<C, S> {
        \\    fn made(held: C) -> Self {
        \\        General { held, steps: S::default() }
        \\    }
        \\}
        \\
        \\pub trait Steps {
        \\    fn first() -> u32;
        \\}
        \\
        \\impl<C> Steps for General<C, Vec<u8>> {
        \\    fn first() -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl<C> Steps for General<C, usize> {
        \\    fn first() -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\pub fn run(held: u8) -> usize {
        \\    let one = Auto::new(held);
        \\    let two = Auto::tracked(held);
        \\
        \\    one.count() + two.kind() as usize
        \\}
        \\
        \\pub fn typed(one: &Auto<u8>, two: &Auto<u8, usize>) -> usize {
        \\    let _ = <Auto<u8>>::first() + <Auto<u8, usize>>::first() + Auto::<u8>::first();
        \\    one.kind() as usize + two.count()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{4},
        &.{},
        &.{4},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 0, 3, 1 },
        &.{ 6, 7, 6, 1, 3 },
    });
}

test "a rust associated type decides the impl of a call" {
    const source =
        \\use std::marker::PhantomData;
        \\
        \\pub struct Wrap<K, T>(pub K, pub PhantomData<T>);
        \\
        \\pub trait Kind {
        \\    type Item;
        \\
        \\    fn kept(&self) -> Wrap<u32, Self::Item>;
        \\}
        \\
        \\pub struct Bytes;
        \\pub struct Words;
        \\
        \\type Of<I> = Wrap<u32, <I as Kind>::Item>;
        \\
        \\impl Wrap<u32, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Wrap<u32, u16> {
        \\    pub fn go(&self) -> u32 {
        \\        2
        \\    }
        \\
        \\    pub fn only(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\impl Kind for Bytes {
        \\    type Item = u8;
        \\
        \\    fn kept(&self) -> Wrap<u32, Self::Item> {
        \\        let made: Wrap<u32, Self::Item> = Wrap(1, PhantomData);
        \\        let _ = made.go();
        \\
        \\        made
        \\    }
        \\}
        \\
        \\impl Kind for Words {
        \\    type Item = u16;
        \\
        \\    fn kept(&self) -> Wrap<u32, u16> {
        \\        let made: Wrap<u32, Self::Item> = Wrap(1, PhantomData);
        \\        let _ = made.only();
        \\
        \\        made
        \\    }
        \\}
        \\
        \\pub fn aliased(held: &Of<Words>, other: &Of<Bytes>) -> u32 {
        \\    held.only() + held.go() + other.go()
        \\}
        \\
        \\pub fn generic<I: Kind<Item = u16>>(held: Wrap<u32, I::Item>) -> u32 {
        \\    held.only()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{3},
        &.{ 3, 2, 1 },
        &.{3},
    });
}

test "a rust call in a loop hands off only when nothing leaves before it" {
    const source =
        \\use std::net::TcpListener;
        \\
        \\pub trait Accepts {
        \\    fn accept(&self) -> u32;
        \\
        \\    fn local(&self) -> u32;
        \\
        \\    fn again(&self) -> u32;
        \\
        \\    fn twice(&self) -> u32;
        \\}
        \\
        \\impl Accepts for TcpListener {
        \\    fn accept(&self) -> u32 {
        \\        loop {
        \\            match Self::accept(self) {
        \\                Ok(_) => return 1,
        \\                Err(_) => continue,
        \\            }
        \\        }
        \\    }
        \\
        \\    fn local(&self) -> u32 {
        \\        for _ in 0..3 {
        \\            self.local();
        \\        }
        \\
        \\        1
        \\    }
        \\
        \\    fn again(&self) -> u32 {
        \\        let mut count = 0;
        \\
        \\        loop {
        \\            count += 1;
        \\
        \\            if count > 3 {
        \\                break;
        \\            }
        \\
        \\            self.again();
        \\        }
        \\
        \\        count
        \\    }
        \\
        \\    fn twice(&self) -> u32 {
        \\        let mut count = 0;
        \\
        \\        loop {
        \\            count += 1;
        \\
        \\            if count > 3 {
        \\                return count;
        \\            }
        \\
        \\            self.twice();
        \\        }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{5},
        &.{6},
        &.{7},
    });
}

test "a rust call unifies the type arguments of an impl with its receiver" {
    const source =
        \\use std::fmt::Debug;
        \\
        \\pub struct Wrap<K, T = u8>(pub K, pub T);
        \\pub struct Both<T> {
        \\    pub left: Wrap<u32, T>,
        \\    pub right: Wrap<T, u16>,
        \\}
        \\
        \\pub trait Go {
        \\    fn go(&self) -> u32;
        \\}
        \\
        \\impl Wrap<u32, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\
        \\    pub fn turned(&self) -> u32 {
        \\        self.to().go() + Wrap(1u32, 2u32).go()
        \\    }
        \\
        \\    pub fn to(&self) -> Wrap<u32, u16> {
        \\        Wrap(self.0, 2)
        \\    }
        \\}
        \\
        \\impl<A: Debug> Go for Wrap<A, u16> {
        \\    fn go(&self) -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl<T: Debug> Go for Wrap<T, u32> {
        \\    fn go(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\impl<T> Both<T> {
        \\    pub fn plain(&self) -> &Wrap<u32, T> {
        \\        &self.left
        \\    }
        \\}
        \\
        \\pub fn fields(held: &Both<u8>) -> u32 {
        \\    held.left.go() + held.right.go() + held.plain().go()
        \\}
        \\
        \\pub fn defaulted(held: Wrap<u32>) -> u32 {
        \\    held.go()
        \\}
        \\
        \\pub fn caller<T: Debug>(held: Wrap<T, u16>, other: Wrap<T, u32>) -> u32 {
        \\    held.go() + other.go()
        \\}
        \\
        \\pub fn second<U: Debug>(held: &Wrap<Vec<U>, u32>, other: Wrap<Vec<U>, u16>) -> u32 {
        \\    held.go() + other.go()
        \\}
        \\
        \\pub struct Only<T>(pub T);
        \\
        \\impl Only<u8> {
        \\    pub fn go(&self) -> u32 {
        \\        4
        \\    }
        \\
        \\    pub fn wide(&self) -> Only<u16> {
        \\        Only(1)
        \\    }
        \\
        \\    pub fn step(&self) -> u32 {
        \\        self.wide().go()
        \\    }
        \\}
        \\
        \\macro_rules! only {
        \\    ($held:ty) => {
        \\        impl Only<$held> {
        \\            pub fn go(&self) -> u32 {
        \\                5
        \\            }
        \\        }
        \\    };
        \\}
        \\
        \\only!(u16);
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 3, 4, 5 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 1, 4, 1, 6 },
        &.{1},
        &.{ 4, 5 },
        &.{ 5, 4 },
        &.{},
        &.{},
        &.{12},
    });
}

test "a rust call with several closures types each parameter by its own input" {
    const source =
        \\pub struct Left(u32);
        \\pub struct Right(u32);
        \\
        \\impl Left {
        \\    fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\}
        \\
        \\impl Right {
        \\    fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\}
        \\
        \\fn both(
        \\    one: impl Fn(&Left, &Right) -> u32,
        \\    two: fn(&Right) -> u32,
        \\    three: &dyn Fn(&Left) -> u32,
        \\) -> u32 {
        \\    one(&Left(1), &Right(2)) + two(&Right(3)) + three(&Left(4))
        \\}
        \\
        \\fn each(held: &Right, call: impl Fn(&Right) -> u32) -> u32 {
        \\    call(held)
        \\}
        \\
        \\pub fn run() -> u32 {
        \\    both(
        \\        |a, b| each(b, |c| c.go()) + a.go() + b.go(),
        \\        |a| a.go(),
        \\        &|a| a.go(),
        \\    )
        \\}
        \\
        \\pub fn more(count: u32) -> u32 {
        \\    both(|_, b| b.go(), |b| each(b, |b| b.go()), &|b| b.go()) + count
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 3, 1, 0, 1, 1, 0 },
        &.{ 2, 1, 3, 1, 0 },
    });
}

test "a rust closure parameter follows Self references and nested closures" {
    const source =
        \\trait Shape {
        \\    fn area(&self) -> usize;
        \\
        \\    fn each(&self, f: impl Fn(&Self) -> usize) -> usize {
        \\        f(self)
        \\    }
        \\}
        \\
        \\struct Circle(usize);
        \\
        \\impl Circle {
        \\    fn grow(&self) -> usize {
        \\        Shape::each(self, |this| this.grow())
        \\    }
        \\
        \\    fn side(&self) -> usize {
        \\        self.0
        \\    }
        \\}
        \\
        \\impl Shape for Circle {
        \\    fn area(&self) -> usize {
        \\        self.0
        \\    }
        \\}
        \\
        \\struct Pool {
        \\    items: Vec<Circle>,
        \\    first: Option<Circle>,
        \\}
        \\
        \\impl Pool {
        \\    fn visit(&self, f: &mut dyn FnMut(&Vec<Circle>, Option<&Circle>)) {
        \\        f(&self.items, self.first.as_ref())
        \\    }
        \\
        \\    fn walk(&self) {
        \\        self.visit(&mut |items, first| {
        \\            for item in items {
        \\                item.grow();
        \\            }
        \\
        \\            if let Some(held) = first {
        \\                held.side();
        \\            }
        \\
        \\            items[0].grow();
        \\        });
        \\    }
        \\
        \\    fn deep(&self, f: impl FnOnce(&Self, &dyn Fn(&Circle))) {
        \\        f(self, &|_| {})
        \\    }
        \\
        \\    fn dive(&self) {
        \\        self.deep(|pool, call| {
        \\            pool.walk();
        \\            call(&pool.items[0]);
        \\            pool.deep(|inner, _| inner.dive());
        \\        });
        \\    }
        \\}
        \\
        \\pub fn run(pool: &Pool, circle: &Circle) -> usize {
        \\    pool.walk();
        \\    pool.dive();
        \\    circle.grow() + circle.side()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 1, 2 },
        &.{},
        &.{},
        &.{},
        &.{ 5, 2, 3, 2 },
        &.{},
        &.{ 7, 6, 7, 8 },
        &.{ 6, 8, 2, 3 },
    });
}

test "a rust closure parameter takes the type its callee declares" {
    const source =
        \\struct Inner {
        \\    items: Vec<u8>,
        \\}
        \\
        \\impl Inner {
        \\    fn with<R>(&self, f: impl FnOnce(&Inner) -> R) -> R {
        \\        f(self)
        \\    }
        \\
        \\    fn len(&self) -> usize {
        \\        self.items.len()
        \\    }
        \\}
        \\
        \\struct Outer {
        \\    inner: Inner,
        \\    depth: usize,
        \\}
        \\
        \\impl Outer {
        \\    fn len(&self) -> usize {
        \\        self.inner.with(|this| this.len())
        \\    }
        \\
        \\    fn size(&self) -> usize {
        \\        self.inner.with(|held| held.len()) + self.itself(|this| this.len())
        \\    }
        \\
        \\    fn itself<R>(&self, f: impl FnOnce(&Self) -> R) -> R {
        \\        f(self)
        \\    }
        \\
        \\    fn generic<F: FnOnce(&Inner, &Outer) -> usize>(&self, f: F) -> usize {
        \\        f(&self.inner, self)
        \\    }
        \\
        \\    fn clause<F>(&mut self, count: usize, mut f: F) -> usize
        \\    where
        \\        F: FnMut(usize, &mut Outer) -> usize,
        \\    {
        \\        f(count, self)
        \\    }
        \\
        \\    fn higher<F>(&self, f: F) -> usize
        \\    where
        \\        F: for<'a> Fn(&'a Inner) -> usize + Copy,
        \\    {
        \\        f(&self.inner)
        \\    }
        \\
        \\    fn object(&self, f: &dyn Fn(&Inner) -> usize) -> usize {
        \\        f(&self.inner)
        \\    }
        \\
        \\    fn pointer(&self, f: fn(&Inner) -> usize) -> usize {
        \\        f(&self.inner)
        \\    }
        \\
        \\    fn boxed(&self, f: &mut dyn FnMut(Box<Inner>) -> usize) -> usize {
        \\        f(Box::new(Inner { items: Vec::new() }))
        \\    }
        \\
        \\    fn doubled(&self, f: impl Fn(&&Inner) -> usize) -> usize {
        \\        f(&&self.inner)
        \\    }
        \\
        \\    fn walk(&mut self) -> usize {
        \\        let one = self.generic(|a, b| a.len() + b.size());
        \\        let two = self.clause(1, |n, this| n + this.size());
        \\        let three = self.higher(|this| this.len());
        \\        let four = self.object(&|this| this.len());
        \\        let five = self.pointer(|this| this.len());
        \\        let six = self.boxed(&mut |this| this.len());
        \\        let seven = self.doubled(|&this| this.len());
        \\        let eight = self.doubled(|this| this.len());
        \\        one + two + three + four + five + six + seven + eight
        \\    }
        \\
        \\    fn nested(&mut self) -> usize {
        \\        self.itself(|a| a.itself(|b| b.inner.with(|c| c.len()) + b.size()))
        \\    }
        \\
        \\    fn path(&self) -> usize {
        \\        Self::itself(self, |this| this.len())
        \\            + Inner::with(&self.inner, |this| this.len())
        \\    }
        \\
        \\    fn again(&mut self) -> usize {
        \\        self.clause(self.depth, |n, this| if n == 0 { 0 } else { this.again() })
        \\    }
        \\}
        \\
        \\fn plain<F: Fn(&Inner) -> usize>(inner: &Inner, f: F) -> usize {
        \\    f(inner)
        \\}
        \\
        \\pub fn run(held: &mut Outer) -> usize {
        \\    let direct = plain(&held.inner, |this| this.len());
        \\    direct + held.len() + held.size() + held.walk()
        \\        + held.nested() + held.path() + held.again()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 0, 1, 4, 2 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 5, 1, 3, 6, 3, 7, 1, 8, 1, 9, 1, 10, 1, 11, 1, 11, 1 },
        &.{ 4, 4, 0, 1, 3 },
        &.{ 4, 2, 0, 1 },
        &.{ 6, 15 },
        &.{},
        &.{ 16, 1, 2, 3, 12, 13, 14, 15 },
    });
}

test "a rust closure takes its types from the named inputs of a bound" {
    const source =
        \\struct Node(u8);
        \\
        \\impl Node {
        \\    fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\
        \\    fn put(&mut self, value: u8) {
        \\        self.0 = value;
        \\    }
        \\}
        \\
        \\trait Runs {
        \\    fn runs(&self) -> u8;
        \\}
        \\
        \\impl Runs for Box<dyn Fn(u8) -> u8> {
        \\    fn runs(&self) -> u8 {
        \\        self(1)
        \\    }
        \\}
        \\
        \\impl Runs for Box<dyn Fn(value: u16) -> u8> {
        \\    fn runs(&self) -> u8 {
        \\        self(1)
        \\    }
        \\}
        \\
        \\fn mixed(run: impl Fn(u8, node: &Node, &mut Node) -> u8) -> u8 {
        \\    run(1, &Node(1), &mut Node(2))
        \\}
        \\
        \\fn bounded<F: FnOnce(first: &Node, second: Node)>(run: F) {
        \\    run(&Node(1), Node(2));
        \\}
        \\
        \\fn claused<F>(run: F)
        \\where
        \\    F: FnMut(node: &mut Node),
        \\{
        \\    let mut run = run;
        \\    run(&mut Node(1));
        \\}
        \\
        \\fn pointed(run: fn(node: Node) -> u8) -> u8 {
        \\    run(Node(1))
        \\}
        \\
        \\pub fn closures() {
        \\    mixed(|_, first, second| {
        \\        second.put(1);
        \\        first.go()
        \\    });
        \\    bounded(|first, second| {
        \\        first.go();
        \\        second.go();
        \\    });
        \\    claused(|node| node.put(1));
        \\    pointed(|node| node.go());
        \\}
        \\
        \\pub fn receivers(one: Box<dyn Fn(held: u8) -> u8>, two: Box<dyn Fn(u16) -> u8>) {
        \\    one.runs();
        \\    two.runs();
        \\}
        \\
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
        &.{ 5, 1, 0, 6, 0, 0, 7, 1, 8, 0 },
        &.{ 3, 4 },
    });
}

test "a rust closure takes its types from the where clause that bounds it" {
    const source =
        \\pub struct Node(u8);
        \\
        \\impl Node {
        \\    fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\}
        \\
        \\pub struct Leaf(u8);
        \\
        \\impl Leaf {
        \\    fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\}
        \\
        \\fn plain<F>(run: F) -> u8
        \\where
        \\    F: Copy,
        \\    F: Send + Fn(&Node) -> u8,
        \\{
        \\    run(&Node(1))
        \\}
        \\
        \\fn higher<T, F>(held: T, run: F) -> u8
        \\where
        \\    T: Into<Leaf>,
        \\    for<'a> F: Fn(&'a Leaf) -> u8,
        \\{
        \\    run(&held.into())
        \\}
        \\
        \\pub struct Held<F>(F);
        \\
        \\impl<F> Held<F>
        \\where
        \\    F: Fn(&Node) -> u8,
        \\{
        \\    fn made(run: F) -> u8 {
        \\        run(&Node(2))
        \\    }
        \\}
        \\
        \\pub struct Other<F>(F);
        \\
        \\impl<F> Other<F> {
        \\    fn first(run: F) -> u8
        \\    where
        \\        F: Fn(&Leaf) -> u8,
        \\    {
        \\        run(&Leaf(3))
        \\    }
        \\
        \\    fn second(run: F) -> u8
        \\    where
        \\        F: Fn(&Node) -> u8,
        \\    {
        \\        run(&Node(4))
        \\    }
        \\}
        \\
        \\pub trait Runs<F>
        \\where
        \\    F: Fn(&Leaf) -> u8,
        \\{
        \\    fn runs(&self, run: F) -> u8;
        \\}
        \\
        \\fn shadowed<F>(run: F) -> u8
        \\where
        \\    F: Fn(&Leaf) -> u8,
        \\{
        \\    fn inner<F>(run: F) -> u8
        \\    where
        \\        F: Fn(&Node) -> u8,
        \\    {
        \\        run(&Node(5))
        \\    }
        \\
        \\    inner(|node| node.go()) + run(&Leaf(6))
        \\}
        \\
        \\fn nested<F, G>(run: F, held: G) -> u8
        \\where
        \\    Option<F>: Clone,
        \\    G: Fn(F) -> u8,
        \\    F: Fn(&Node) -> u8,
        \\{
        \\    held(run)
        \\}
        \\
        \\pub fn run() -> u8 {
        \\    let one = plain(|node| node.go());
        \\    let two = higher(Leaf(1), |leaf| leaf.go());
        \\    let three = Held::made(|node| node.go());
        \\    let four = Other::first(|leaf| leaf.go());
        \\    let five = Other::second(|node| node.go());
        \\    let six = shadowed(|leaf| leaf.go());
        \\    let seven = nested(|node| node.go(), |_| 1);
        \\
        \\    one + two + three + four + five + six + seven
        \\}
        \\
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
        &.{ 9, 0 },
        &.{},
        &.{},
        &.{ 2, 0, 3, 1, 4, 0, 5, 1, 6, 0, 8, 1, 10, 0 },
    });
}

test "a rust conversion leads to the impl its argument fits" {
    const source =
        \\pub struct Text(pub String);
        \\
        \\pub enum Any {
        \\    Line(String),
        \\    Word(Text),
        \\}
        \\
        \\type Whole = String;
        \\
        \\impl From<Text> for String {
        \\    fn from(value: Text) -> Self {
        \\        value.0
        \\    }
        \\}
        \\
        \\impl From<String> for Text {
        \\    fn from(value: String) -> Self {
        \\        Text(value)
        \\    }
        \\}
        \\
        \\impl Any {
        \\    pub fn all(&self) -> String {
        \\        match self {
        \\            Any::Line(held) => String::from(held),
        \\            Any::Word(held) => String::from(&held.0),
        \\        }
        \\    }
        \\
        \\    pub fn whole(self) -> Whole {
        \\        match self {
        \\            Any::Line(held) => Whole::from(held),
        \\            Any::Word(_) => Whole::new(),
        \\        }
        \\    }
        \\}
        \\
        \\pub fn run(text: Text, line: String) -> [String; 6] {
        \\    let raw = "raw";
        \\    let word = Text::from(line);
        \\    let part = &raw[1..];
        \\
        \\    [
        \\        String::from("text"),
        \\        String::from(r#"text"#),
        \\        String::from(raw),
        \\        String::from(part),
        \\        String::from(text),
        \\        Whole::from(word),
        \\    ]
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 1, 0, 0 },
    });
}

test "a rust crate path in a submodule reaches no private item of the file" {
    const source =
        \\use crate::Symbol;
        \\
        \\enum Frame {
        \\    Raw(crate::Frame),
        \\}
        \\
        \\pub struct Shown(u32);
        \\
        \\impl Shown {
        \\    fn ip(&self, held: &crate::Shown) -> u32 {
        \\        held.ip(self)
        \\    }
        \\}
        \\
        \\impl Frame {
        \\    fn at(&self) -> u32 {
        \\        trace() + crate::trace() + crate::Frame::new() + self::Frame::new()
        \\    }
        \\
        \\    fn ip(&self, other: &crate::Frame) -> u32 {
        \\        match self {
        \\            Frame::Raw(held) => held.ip(other) + other.ip(held),
        \\        }
        \\    }
        \\
        \\    fn new() -> u32 {
        \\        0
        \\    }
        \\}
        \\
        \\fn trace() -> u32 {
        \\    0
        \\}
        \\
        \\mod inner {
        \\    pub struct Held;
        \\
        \\    impl Held {
        \\        pub fn go(&self) -> u32 {
        \\            0
        \\        }
        \\    }
        \\}
        \\
        \\mod tests {
        \\    use crate::Frame;
        \\    use crate::inner::Held;
        \\
        \\    fn run(held: &Frame, own: &super::Frame) -> u32 {
        \\        held.at() + own.at()
        \\    }
        \\
        \\    fn step(held: &Held) -> u32 {
        \\        held.go()
        \\    }
        \\}
        \\
        \\mod whole {
        \\    use crate::capture::Frame;
        \\
        \\    fn run(held: &Frame) -> u32 {
        \\        held.at()
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{0},
        &.{ 4, 3 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{1},
    });
}

test "a rust crate path in the root of a crate reaches a private item of the file" {
    const source =
        \\struct Symbol;
        \\
        \\enum Frame {
        \\    None,
        \\    Raw(Box<crate::Frame>),
        \\}
        \\
        \\impl Frame {
        \\    fn at(&self) -> u32 {
        \\        trace() + crate::trace() + crate::Frame::new() + self::Frame::new()
        \\    }
        \\
        \\    fn ip(&self, other: &crate::Frame) -> u32 {
        \\        match self {
        \\            Frame::None => 0,
        \\            Frame::Raw(held) => held.ip(other) + other.ip(held),
        \\        }
        \\    }
        \\
        \\    fn new() -> u32 {
        \\        0
        \\    }
        \\}
        \\
        \\fn trace() -> u32 {
        \\    0
        \\}
        \\
        \\mod tests {
        \\    use crate::Frame;
        \\    use crate::Symbol;
        \\
        \\    fn run(held: &Frame, own: &super::Frame) -> u32 {
        \\        held.at() + own.at()
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{ 3, 3, 2, 2 },
        &.{ 1, 1 },
        &.{},
        &.{},
        &.{ 0, 0 },
    });
}

test "a rust impl is told from its siblings by its pointer or reference" {
    const source =
        \\pub trait Fetch {
        \\    fn set(first: u8) -> u32;
        \\
        \\    fn all(first: u8) -> u32;
        \\}
        \\
        \\impl<T: Copy> Fetch for &T {
        \\    fn set(first: u8) -> u32 {
        \\        first as u32
        \\    }
        \\
        \\    fn all(first: u8) -> u32 {
        \\        Self::set(first)
        \\    }
        \\}
        \\
        \\impl<'w, T: Copy> Fetch for &'w mut T {
        \\    fn set(first: u8) -> u32 {
        \\        first as u32 + 1
        \\    }
        \\
        \\    fn all(first: u8) -> u32 {
        \\        Self::set(first)
        \\    }
        \\}
        \\
        \\impl<T: Copy> Fetch for *const T {
        \\    fn set(first: u8) -> u32 {
        \\        first as u32 + 2
        \\    }
        \\
        \\    fn all(first: u8) -> u32 {
        \\        Self::set(first)
        \\    }
        \\}
        \\
        \\impl<T: Copy> Fetch for *mut T {
        \\    fn set(first: u8) -> u32 {
        \\        first as u32 + 3
        \\    }
        \\
        \\    fn all(first: u8) -> u32 {
        \\        Self::set(first)
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{4},
        &.{},
        &.{6},
        &.{},
        &.{8},
    });
}

test "a rust impl is told from its siblings by states constants and slices" {
    const source =
        \\use std::fmt::Debug;
        \\use std::marker::PhantomData;
        \\
        \\pub mod open {
        \\    pub struct State;
        \\}
        \\
        \\pub mod shut {
        \\    pub struct State;
        \\}
        \\
        \\use open::State as Opened;
        \\
        \\pub struct Door<S>(pub PhantomData<S>);
        \\pub struct Grid<const N: usize, T>(pub [T; N]);
        \\pub struct Lent<'a, T: ?Sized>(pub &'a T);
        \\
        \\const WIDE: usize = 8;
        \\
        \\impl Door<open::State> {
        \\    pub fn go(self) -> u32 {
        \\        self.close().go()
        \\    }
        \\
        \\    pub fn close(self) -> Door<shut::State> {
        \\        Door(PhantomData)
        \\    }
        \\}
        \\
        \\impl Door<shut::State> {
        \\    pub fn go(self) -> u32 {
        \\        self.open().go()
        \\    }
        \\
        \\    pub fn open(self) -> Door<Opened> {
        \\        Door(PhantomData)
        \\    }
        \\}
        \\
        \\impl Grid<WIDE, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Grid<4, u8> {
        \\    pub fn go(&self) -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl Lent<'_, str> {
        \\    pub fn go(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\impl Lent<'_, [u8]> {
        \\    pub fn go(&self) -> u32 {
        \\        4
        \\    }
        \\}
        \\
        \\impl Lent<'_, dyn Debug> {
        \\    pub fn go(&self) -> u32 {
        \\        5
        \\    }
        \\}
        \\
        \\impl<T> Lent<'_, [T; 3]> {
        \\    pub fn go(&self) -> u32 {
        \\        6
        \\    }
        \\}
        \\
        \\impl<A, B> Lent<'_, fn(A) -> B> {
        \\    pub fn go(&self) -> u32 {
        \\        7
        \\    }
        \\}
        \\
        \\impl<A, B> Lent<'_, (A, B)> {
        \\    pub fn go(&self) -> u32 {
        \\        8
        \\    }
        \\}
        \\
        \\pub fn doors(one: Door<Opened>, two: Door<shut::State>, three: Door<open::State>) -> u32 {
        \\    one.go() + two.go() + three.go()
        \\}
        \\
        \\pub fn grids(one: &Grid<8, u8>, two: &Grid<4, u8>, three: &Grid<WIDE, u8>) -> u32 {
        \\    one.go() + two.go() + three.go()
        \\}
        \\
        \\pub fn lent(
        \\    one: Lent<'_, str>,
        \\    two: Lent<'static, [u8]>,
        \\    three: &Lent<'_, dyn Debug>,
        \\    four: Lent<'_, [u8; 3]>,
        \\    five: Lent<'_, fn(u8) -> u16>,
        \\    six: Lent<'_, (u8, Vec<u16>)>,
        \\) -> u32 {
        \\    one.go() + two.go() + three.go() + four.go() + five.go() + six.go()
        \\}
        \\
        \\pub fn projected<I: Iterator<Item = u8>>(held: Lent<'_, [I::Item]>) -> u32 {
        \\    held.go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{ 1, 2 },
        &.{},
        &.{ 0, 3 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 2, 0 },
        &.{ 4, 5, 4 },
        &.{ 6, 7, 8, 9, 10, 11 },
        &.{7},
    });
}

test "a rust impl on a wrapper of an instance keeps its type arguments" {
    const source =
        \\use std::rc::Rc;
        \\use std::sync::Arc;
        \\
        \\pub struct Wrap<K, T>(K, T);
        \\pub struct Plain(u32);
        \\type InFile<T> = Wrap<u32, T>;
        \\type Shared<T> = Rc<InFile<T>>;
        \\
        \\pub trait Go {
        \\    fn go(&self) -> u32;
        \\    fn made() -> u32;
        \\}
        \\
        \\impl Go for Rc<Wrap<u32, u8>> {
        \\    fn go(&self) -> u32 {
        \\        1
        \\    }
        \\
        \\    fn made() -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Go for Rc<Wrap<u32, u16>> {
        \\    fn go(&self) -> u32 {
        \\        2
        \\    }
        \\
        \\    fn made() -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl Go for Arc<InFile<u16>> {
        \\    fn go(&self) -> u32 {
        \\        3
        \\    }
        \\
        \\    fn made() -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\impl Go for Box<Plain> {
        \\    fn go(&self) -> u32 {
        \\        4
        \\    }
        \\
        \\    fn made() -> u32 {
        \\        4
        \\    }
        \\}
        \\
        \\impl Go for Shared<u64> {
        \\    fn go(&self) -> u32 {
        \\        5
        \\    }
        \\
        \\    fn made() -> u32 {
        \\        5
        \\    }
        \\}
        \\
        \\pub fn calls(a: Rc<Wrap<u32, u8>>, b: Rc<Wrap<u32, u16>>, c: Arc<Wrap<u32, u16>>) -> u32 {
        \\    a.go() + b.go() + c.go()
        \\}
        \\
        \\pub fn aliased(
        \\    a: Rc<InFile<u8>>,
        \\    b: Shared<u16>,
        \\    c: Arc<InFile<u16>>,
        \\    d: Shared<u64>,
        \\) -> u32 {
        \\    a.go() + b.go() + c.go() + d.go()
        \\}
        \\
        \\pub fn single(a: Box<Plain>, b: &Box<Plain>) -> u32 {
        \\    a.go() + b.go()
        \\}
        \\
        \\pub fn paths() -> u32 {
        \\    Shared::<u16>::made() + <Rc<Wrap<u32, u8>>>::made() + <Shared<u64> as Go>::made()
        \\}
        \\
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
        &.{ 2, 4, 6 },
        &.{ 2, 4, 6, 10 },
        &.{ 8, 8 },
        &.{ 5, 3, 11 },
    });
}

test "a rust impl on an alias belongs to the type the alias names" {
    const source =
        \\use std::marker::PhantomData;
        \\use std::rc::Rc;
        \\pub struct First;
        \\pub struct Second;
        \\pub struct Writer<T> { kind: PhantomData<T> }
        \\pub type One = Writer<First>;
        \\pub type Two = Writer<Second>;
        \\impl One { pub fn write(&self) {} }
        \\#[allow(unused)]
        \\impl Two { pub fn write(&self) {} }
        \\impl<T> Writer<T> { pub fn new() -> Self { todo!() } }
        \\pub fn a(one: Writer<First>, two: Writer<Second>) {
        \\    one.write();
        \\    two.write();
        \\}
        \\pub fn b(one: One, two: &Two) {
        \\    one.write();
        \\    two.write();
        \\}
        \\pub fn c() {
        \\    One::new().write();
        \\    Two::new().write();
        \\    Writer::<Second>::new().write();
        \\}
        \\pub trait Go { fn go(&self) {} }
        \\pub type Shared = Rc<First>;
        \\impl Go for Shared { fn go(&self) { (**self).go() } }
        \\impl Go for First { fn go(&self) {} }
        \\pub fn d(shared: Shared, first: First, rc: Rc<First>) {
        \\    shared.go();
        \\    first.go();
        \\    rc.go();
        \\}
        \\pub type Borrowed<'a> = &'a Second;
        \\impl Go for Borrowed<'_> { fn go(&self) { (**self).go() } }
        \\impl Go for Second { fn go(&self) {} }
        \\pub fn e(held: Borrowed, second: Second) {
        \\    held.go();
        \\    second.go();
        \\}
        \\pub mod system {
        \\    pub struct Held;
        \\    impl Held { pub fn go(&self) {} }
        \\    pub type Plain = Held;
        \\    impl Plain { pub fn more(&self) {} }
        \\}
        \\pub fn f(held: system::Held, plain: &system::Plain) {
        \\    held.go();
        \\    held.more();
        \\    plain.go();
        \\    plain.more();
        \\}
        \\pub type List = Vec<First>;
        \\impl Go for List { fn go(&self) { for one in self { one.go() } } }
        \\pub fn g(list: List, vec: Vec<First>) {
        \\    list.go();
        \\    vec.go();
        \\    list[0].go();
        \\    vec[0].go();
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 0, 1 },
        &.{ 0, 2, 1, 2, 1, 2 },
        &.{},
        &.{8},
        &.{},
        &.{ 7, 8, 7 },
        &.{11},
        &.{},
        &.{ 11, 11 },
        &.{},
        &.{},
        &.{ 13, 14, 13, 14 },
        &.{8},
        &.{ 16, 16, 8, 8 },
    });
}

test "a rust impl on one instance of an alias keeps its type arguments" {
    const source =
        \\use std::marker::PhantomData;
        \\use std::rc::Rc;
        \\
        \\pub struct Wrap<K, T>(K, T);
        \\pub struct Local<N>(PhantomData<N>);
        \\pub struct Erased(u32);
        \\type Byte = u8;
        \\
        \\impl Wrap<u32, Byte> {
        \\    fn go(&self) -> u32 {
        \\        self.again()
        \\    }
        \\
        \\    fn again(&self) -> u32 {
        \\        11
        \\    }
        \\
        \\    fn new() -> Self {
        \\        Wrap(1, 2)
        \\    }
        \\}
        \\
        \\impl Wrap<u32, u16> {
        \\    fn go(&self) -> u32 {
        \\        self.again()
        \\    }
        \\
        \\    fn again(&self) -> u32 {
        \\        12
        \\    }
        \\
        \\    fn new() -> Self {
        \\        Self(1, 2)
        \\    }
        \\
        \\    fn twice() -> (Self, Self) {
        \\        (Self::new(), Self::new())
        \\    }
        \\}
        \\
        \\impl<N> Wrap<u32, Local<N>> {
        \\    fn go(&self) -> u32 {
        \\        self.again()
        \\    }
        \\
        \\    fn again(&self) -> u32 {
        \\        13
        \\    }
        \\
        \\    fn new() -> Self {
        \\        Self(1, Local(PhantomData))
        \\    }
        \\
        \\    fn twice() -> (Self, Self) {
        \\        (Self::new(), Self::new())
        \\    }
        \\}
        \\
        \\type InFile<T> = Wrap<u32, T>;
        \\type Other = InFile<Erased>;
        \\
        \\impl Other {
        \\    fn go(&self) -> u32 {
        \\        self.again()
        \\    }
        \\
        \\    fn again(&self) -> u32 {
        \\        14
        \\    }
        \\
        \\    fn new() -> Self {
        \\        Wrap(1, Erased(2))
        \\    }
        \\
        \\    fn twice() -> (Self, Other) {
        \\        (Self::new(), Other::new())
        \\    }
        \\}
        \\
        \\trait Run {
        \\    fn run(&self) -> u32;
        \\
        \\    fn make() -> u32;
        \\}
        \\
        \\impl Run for Wrap<u32, u8> {
        \\    fn run(&self) -> u32 {
        \\        self.go()
        \\    }
        \\
        \\    fn make() -> u32 {
        \\        Self::new().run()
        \\    }
        \\}
        \\
        \\impl Run for InFile<u16> {
        \\    fn run(&self) -> u32 {
        \\        let _ = Self::twice();
        \\        self.go()
        \\    }
        \\
        \\    fn make() -> u32 {
        \\        Self::new().run()
        \\    }
        \\}
        \\
        \\impl Run for Other {
        \\    fn run(&self) -> u32 {
        \\        self.go()
        \\    }
        \\
        \\    fn make() -> u32 {
        \\        Self::new().run()
        \\    }
        \\}
        \\
        \\pub fn direct(a: &Wrap<u32, u8>, b: &Wrap<u32, u16>, c: &Wrap<u32, Local<u8>>) -> u32 {
        \\    a.go() + b.go() + c.go()
        \\}
        \\
        \\pub fn erased(a: &Wrap<u32, Erased>, b: &Other, c: InFile<Erased>) -> u32 {
        \\    a.go() + b.go() + c.go()
        \\}
        \\
        \\pub fn aliased(a: &InFile<u8>, b: &InFile<Byte>, c: &InFile<u16>) -> u32 {
        \\    a.go() + b.go() + c.go()
        \\}
        \\
        \\pub fn nested(a: &InFile<Local<u16>>, b: &InFile<Local<InFile<u8>>>) -> u32 {
        \\    a.go() + b.go()
        \\}
        \\
        \\pub fn held(a: &Rc<InFile<u16>>, b: Box<Other>, c: Option<&InFile<Local<u8>>>) -> u32 {
        \\    a.go() + b.go() + c.unwrap().go()
        \\}
        \\
        \\pub fn paths() -> u32 {
        \\    Wrap::<u32, u8>::new().go()
        \\        + Wrap::<u32, u16>::new().go()
        \\        + InFile::<u8>::new().go()
        \\        + InFile::<Local<u8>>::new().go()
        \\        + Other::new().go()
        \\        + Wrap::<u32, Erased>::new().go()
        \\        + <Other>::new().go()
        \\}
        \\
        \\pub fn qualified() -> Wrap<u32, u16> {
        \\    let _ = InFile::<u16>::twice();
        \\    <Wrap<u32, u16>>::new()
        \\}
        \\
        \\pub fn traits(a: &InFile<u16>, b: &Other) -> u32 {
        \\    a.run() + b.run() + Other::make() + InFile::<u8>::make() + <Other as Run>::make()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{},
        &.{},
        &.{4},
        &.{},
        &.{},
        &.{ 5, 5 },
        &.{8},
        &.{},
        &.{},
        &.{ 9, 9 },
        &.{12},
        &.{},
        &.{},
        &.{ 13, 13 },
        &.{},
        &.{},
        &.{0},
        &.{ 2, 17 },
        &.{ 6, 3 },
        &.{ 5, 19 },
        &.{11},
        &.{ 13, 21 },
        &.{ 0, 3, 7 },
        &.{ 11, 11, 11 },
        &.{ 0, 0, 3 },
        &.{ 7, 7 },
        &.{ 3, 11, 7 },
        &.{ 0, 2, 3, 5, 0, 2, 7, 9, 11, 13, 11, 13, 11, 13 },
        &.{ 6, 5 },
        &.{ 19, 21, 22, 18, 22 },
    });
}

test "a rust import calls the item it leads to" {
    const source =
        \\pub struct Held;
        \\impl Held { pub fn new() -> Self { Held } }
        \\impl Held { pub fn go(&self) {} }
        \\pub fn free() {}
        \\pub mod tests {
        \\    use super::Held;
        \\    use super::free;
        \\    pub fn a(held: &Held) {
        \\        held.go();
        \\        Held::new().go();
        \\        let one = Held::new();
        \\        one.go();
        \\        free();
        \\    }
        \\}
        \\pub mod renamed {
        \\    use super::Held as Other;
        \\    pub fn b(other: &Other) {
        \\        other.go();
        \\        Other::new().go();
        \\        let one = Other::new();
        \\        one.go();
        \\    }
        \\}
        \\pub mod system {
        \\    pub struct Held;
        \\    impl Held { pub fn new() -> Self { Held } }
        \\    impl Held { pub fn go(&self) {} }
        \\    pub struct Only;
        \\    impl Only { pub fn new() -> Self { Only } }
        \\    impl Only { pub fn go(&self) {} }
        \\}
        \\pub mod deep {
        \\    use super::system::{self, Held, Only};
        \\    pub fn c(held: &Held, only: Only, own: system::Only) {
        \\        held.go();
        \\        only.go();
        \\        own.go();
        \\        Held::new().go();
        \\        Only::new().go();
        \\        system::Held::new().go();
        \\    }
        \\}
        \\pub mod user {
        \\    use crate::system::Held;
        \\    pub fn d(held: &Held) { held.go(); Held::new().go(); }
        \\    pub mod inner {
        \\        use super::Held;
        \\        pub fn e(held: &Held) { held.go(); }
        \\    }
        \\}
        \\pub mod exported {
        \\    pub use super::system::Only as Shown;
        \\}
        \\pub fn f(shown: &exported::Shown) { shown.go(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 1, 0, 1, 0, 1, 2 },
        &.{ 1, 0, 1, 0, 1 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 6, 8, 8, 5, 6, 7, 8, 5, 6 },
        &.{ 6, 5, 6 },
        &.{6},
        &.{8},
    });
}

test "a rust item declared under two conditions keeps its calls" {
    const source =
        \\pub struct Lazy<T, F>(lazy::Lazy<T, F>);
        \\
        \\impl<T, F> Lazy<T, F> {
        \\    pub const fn new(create: F) -> Lazy<T, F> {
        \\        Lazy(lazy::Lazy::new(create))
        \\    }
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\mod lazy {
        \\    pub struct Lazy<T, F> {
        \\        create: F,
        \\        held: Option<T>,
        \\    }
        \\
        \\    impl<T, F> Lazy<T, F> {
        \\        pub(super) const fn new(create: F) -> Lazy<T, F> {
        \\            Lazy { create, held: None }
        \\        }
        \\    }
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\mod lazy {
        \\    pub struct Lazy<T, F> {
        \\        create: F,
        \\        held: Option<T>,
        \\    }
        \\
        \\    impl<T, F> Lazy<T, F> {
        \\        pub(super) const fn new(create: F) -> Lazy<T, F> {
        \\            Lazy { create, held: None }
        \\        }
        \\    }
        \\}
        \\
        \\pub struct Str {
        \\    name: Inner,
        \\}
        \\
        \\impl Str {
        \\    pub fn from_string(name: String) -> Self {
        \\        Self { name: Inner::from_string(name) }
        \\    }
        \\
        \\    pub fn length(&self) -> usize {
        \\        self.name.length()
        \\    }
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\pub(crate) mod inner {
        \\    pub(crate) enum Inner {
        \\        Static(&'static str),
        \\        Owned(Box<str>),
        \\    }
        \\
        \\    impl Inner {
        \\        pub(crate) fn from_string(name: String) -> Self {
        \\            Self::Owned(name.into_boxed_str())
        \\        }
        \\
        \\        pub(crate) fn length(&self) -> usize {
        \\            match self {
        \\                Self::Static(held) => held.len(),
        \\                Self::Owned(held) => held.len(),
        \\            }
        \\        }
        \\    }
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub(crate) mod inner {
        \\    pub(crate) struct Inner(pub(crate) &'static str);
        \\
        \\    impl Inner {
        \\        pub(crate) fn length(&self) -> usize {
        \\            self.0.len()
        \\        }
        \\    }
        \\}
        \\
        \\pub(crate) use inner::Inner;
        \\
        \\pub struct Failure {
        \\    kind: FailureKind,
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub use std::collections::TryReserveError as Failure;
        \\
        \\impl Failure {
        \\    pub fn kind(&self) -> FailureKind {
        \\        self.kind.clone()
        \\    }
        \\
        \\    pub fn again(held: &Failure) -> FailureKind {
        \\        held.kind.clone()
        \\    }
        \\}
        \\
        \\pub enum FailureKind {
        \\    One,
        \\}
        \\
        \\impl Clone for FailureKind {
        \\    fn clone(&self) -> Self {
        \\        FailureKind::One
        \\    }
        \\}
        \\
        \\pub mod cells {
        \\    pub struct Cell(pub u8);
        \\
        \\    impl Cell {
        \\        pub fn new(held: u8) -> Cell {
        \\            Cell(held)
        \\        }
        \\
        \\        pub fn twice(&self) -> u8 {
        \\            self.0 * 2
        \\        }
        \\    }
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\use std::cell::Cell;
        \\#[cfg(feature = "small")]
        \\use std::cell::RefCell as Cell;
        \\
        \\pub fn cell(held: &cells::Cell) -> Cell<u8> {
        \\    Cell::new(held.twice())
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\use std::cell::Ref as Part;
        \\
        \\#[cfg(not(feature = "small"))]
        \\use cells::Cell as Part;
        \\
        \\pub fn part(held: Part) -> Part {
        \\    Part::new(held.twice())
        \\}
        \\
        \\pub mod others {
        \\    #[cfg(not(feature = "small"))]
        \\    use super::cells::Cell;
        \\    #[cfg(feature = "small")]
        \\    use std::cell::Cell;
        \\
        \\    pub fn other(held: &super::cells::Cell) -> Cell {
        \\        Cell::new(held.twice())
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{},
        &.{},
        &.{5},
        &.{7},
        &.{},
        &.{},
        &.{},
        &.{10},
        &.{10},
        &.{},
        &.{},
        &.{},
        &.{12},
        &.{ 11, 12 },
        &.{ 11, 12 },
    });
}

test "a rust macro hides the names its tokens mention and no others" {
    const source =
        \\macro_rules! make {
        \\    ($($name:ident)*) => {
        \\        pub fn round() -> u32 {
        \\            ceil()
        \\        }
        \\
        \\        $(
        \\            pub fn $name() -> u32 {
        \\                floor()
        \\            }
        \\        )*
        \\    };
        \\}
        \\
        \\pub fn floor() -> u32 {
        \\    1
        \\}
        \\
        \\pub fn ceil() -> u32 {
        \\    2
        \\}
        \\
        \\pub fn round() -> u32 {
        \\    3
        \\}
        \\
        \\pub fn trunc() -> u32 {
        \\    4
        \\}
        \\
        \\pub mod sealed {
        \\    pub use super::*;
        \\
        \\    make! { trunc }
        \\
        \\    pub fn first() -> u32 {
        \\        self::floor() + self::ceil() + self::round() + self::trunc()
        \\    }
        \\}
        \\
        \\pub mod quiet {
        \\    pub use super::*;
        \\
        \\    std::thread_local! {
        \\        static HELD: u32 = floor();
        \\    }
        \\
        \\    pub fn second() -> u32 {
        \\        self::ceil() + self::round() + self::trunc() + HELD.with(|held| *held)
        \\    }
        \\}
        \\
        \\pub fn run() -> u32 {
        \\    sealed::ceil() + sealed::floor() + sealed::round() + sealed::trunc() + quiet::ceil()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 1, 3 },
        &.{ 1, 0, 1 },
    });
}

test "a rust method call on an associated constant reaches its type" {
    const source =
        \\#[derive(Clone, Copy)]
        \\pub enum Layout {
        \\    One,
        \\    Two,
        \\}
        \\
        \\impl Layout {
        \\    pub fn own(self) -> u32 {
        \\        match self {
        \\            Self::One => 1,
        \\            Self::Two => 2,
        \\        }
        \\    }
        \\
        \\    pub fn tag(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\pub trait Space {
        \\    const LAYOUT: Layout = Layout::One;
        \\
        \\    fn own(&self) -> u32 {
        \\        Self::LAYOUT.own()
        \\    }
        \\
        \\    fn tag(&self) -> u32;
        \\}
        \\
        \\pub struct Srgb;
        \\
        \\pub struct Oklch;
        \\
        \\impl Srgb {
        \\    const FIRST: Layout = Layout::One;
        \\
        \\    pub fn first(&self) -> u32 {
        \\        Srgb::FIRST.own() + Self::FIRST.own() + <Self>::FIRST.own() + <Srgb>::FIRST.tag()
        \\    }
        \\}
        \\
        \\impl Space for Srgb {
        \\    fn tag(&self) -> u32 {
        \\        4
        \\    }
        \\}
        \\
        \\impl Space for Oklch {
        \\    const LAYOUT: Layout = Layout::Two;
        \\
        \\    fn own(&self) -> u32 {
        \\        Oklch::LAYOUT.own()
        \\    }
        \\
        \\    fn tag(&self) -> u32 {
        \\        Self::LAYOUT.tag()
        \\    }
        \\}
        \\
        \\pub fn check<CS: Space>(_: &CS) -> u32 {
        \\    CS::LAYOUT.own() + CS::LAYOUT.tag()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{ 0, 0, 0, 1 },
        &.{},
        &.{0},
        &.{1},
        &.{ 0, 1 },
    });
}

test "a rust method call takes the impl whose own type is the receiver" {
    const source =
        \\use std::collections::BTreeMap;
        \\
        \\pub trait Twin {
        \\    fn twin(&self) -> Self;
        \\
        \\    fn again(&mut self, source: &Self);
        \\}
        \\
        \\impl<T: Clone> Twin for Box<T> {
        \\    fn twin(&self) -> Self {
        \\        self.clone()
        \\    }
        \\
        \\    fn again(&mut self, source: &Self) {
        \\        *self = source.twin();
        \\    }
        \\}
        \\
        \\impl<T: Clone> Twin for Box<[T]> {
        \\    fn twin(&self) -> Self {
        \\        self.clone()
        \\    }
        \\
        \\    fn again(&mut self, source: &Self) {
        \\        *self = source.twin();
        \\    }
        \\}
        \\
        \\pub struct Held<T>(pub T);
        \\
        \\impl<T: Copy> Twin for Held<T> {
        \\    fn twin(&self) -> Self {
        \\        Held(self.0)
        \\    }
        \\
        \\    fn again(&mut self, source: &Self) {
        \\        *self = source.twin();
        \\    }
        \\}
        \\
        \\pub fn direct(one: Box<u8>, two: Held<u8>) -> (Box<u8>, Held<u8>) {
        \\    (one.twin(), two.twin())
        \\}
        \\
        \\pub struct Keys(pub u8);
        \\
        \\pub struct Pair {
        \\    pub keys: Keys,
        \\    pub value: u8,
        \\}
        \\
        \\pub trait Places<V> {
        \\    fn place(&self, keys: &Keys, with: impl FnOnce(&V) -> u32) -> u32;
        \\
        \\    fn placed(&self, keys: Keys) -> u32;
        \\}
        \\
        \\impl<V> Places<V> for BTreeMap<u8, V> {
        \\    fn place(&self, keys: &Keys, with: impl FnOnce(&V) -> u32) -> u32 {
        \\        self.get(&keys.0).map(with).unwrap_or(0)
        \\    }
        \\
        \\    fn placed(&self, keys: Keys) -> u32 {
        \\        self.place(&keys, |_| 1)
        \\    }
        \\}
        \\
        \\pub fn run(held: &BTreeMap<u8, u16>, pair: Pair) -> u32 {
        \\    let Pair { keys, .. } = pair;
        \\
        \\    held.place(&keys, |value| *value as u32) + held.placed(keys)
        \\}
        \\
        \\pub struct Bag<T>(pub Vec<T>);
        \\
        \\pub trait Adds<T> {
        \\    fn adds<I: Iterator<Item = T>>(&mut self, held: I);
        \\}
        \\
        \\impl<T> Adds<T> for Bag<T> {
        \\    fn adds<I: Iterator<Item = T>>(&mut self, held: I) {
        \\        self.0.extend(held);
        \\    }
        \\}
        \\
        \\impl<'a, T: Copy + 'a> Adds<&'a T> for Bag<T> {
        \\    fn adds<I: Iterator<Item = &'a T>>(&mut self, held: I) {
        \\        self.adds(held.copied());
        \\    }
        \\}
        \\
        \\impl From<&[u8]> for Bag<u8> {
        \\    fn from(held: &[u8]) -> Self {
        \\        Bag(held.to_vec())
        \\    }
        \\}
        \\
        \\impl From<&[u8; 4]> for Bag<u8> {
        \\    fn from(held: &[u8; 4]) -> Self {
        \\        Self::from(held.as_slice())
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{4},
        &.{},
        &.{6},
        &.{ 2, 6 },
        &.{},
        &.{},
        &.{},
        &.{11},
        &.{ 11, 12 },
        &.{},
        &.{},
        &.{15},
        &.{},
        &.{17},
    });
}

test "a rust method result keeps the type arguments of its receiver" {
    const source =
        \\use std::marker::PhantomData;
        \\use std::rc::Rc;
        \\pub struct First;
        \\pub struct Second;
        \\pub struct Writer<T> { kind: PhantomData<T> }
        \\pub type Shared = Rc<Writer<First>>;
        \\impl<T> Writer<T> { pub fn new() -> Self { todo!() } }
        \\impl<T> Writer<T> { pub fn seen(&self) -> &Self { self } }
        \\impl<T> Writer<T> { pub fn itself(self) -> Self { self } }
        \\impl Writer<First> { pub fn write(&self) {} }
        \\impl Writer<First> { pub fn next(self) -> Writer<Second> { todo!() } }
        \\#[allow(unused)]
        \\impl Writer<Second> { pub fn write(&self) {} }
        \\pub fn built() { Writer::<First>::new().write(); Writer::<Second>::new().write(); }
        \\pub fn itself(one: Writer<Second>, two: &Writer<First>) {
        \\    one.itself().write();
        \\    two.seen().write();
        \\}
        \\pub fn chained(one: Writer<First>) { one.itself().next().itself().seen().write(); }
        \\pub fn bound() {
        \\    let held = Writer::<Second>::new().itself();
        \\    held.write();
        \\    held.seen().write();
        \\}
        \\pub fn shared(held: Shared) { held.clone(); held.write(); held.seen().write(); }
        \\pub fn inferred() -> Writer<First> { let held = Writer::<_>::new(); held.seen(); held }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 3, 0, 5 },
        &.{ 2, 5, 1, 3 },
        &.{ 1, 2, 2, 4, 5 },
        &.{ 0, 2, 5, 1, 5 },
        &.{ 3, 1, 3 },
        &.{ 0, 1 },
    });
}

test "a rust method that calls itself on a name bound by a pattern calls itself" {
    const source =
        \\pub enum Expr {
        \\    Many(Vec<Expr>),
        \\    Not(Box<Expr>),
        \\    Pair { left: Box<Expr>, right: Box<Expr> },
        \\}
        \\
        \\impl Expr {
        \\    pub fn not(&self) -> u32 {
        \\        match self {
        \\            Expr::Not(inner) => inner.not(),
        \\            _ => 0,
        \\        }
        \\    }
        \\
        \\    pub fn pair(&self) -> u32 {
        \\        match self {
        \\            Self::Pair { left, right } => left.pair() + right.pair(),
        \\            _ => 0,
        \\        }
        \\    }
        \\
        \\    pub fn many(&self) {
        \\        if let Expr::Many(all) = self {
        \\            for one in all {
        \\                one.many();
        \\            }
        \\        }
        \\    }
        \\
        \\    pub fn named(&self) -> u32 {
        \\        match self {
        \\            Self::Not(inner) => Self::named(inner),
        \\            _ => 0,
        \\        }
        \\    }
        \\}
        \\
        \\pub struct Tree(Vec<Tree>, u32);
        \\
        \\impl Tree {
        \\    pub fn depth(&self, level: u32) -> u32 {
        \\        if level > self.1 {
        \\            return level;
        \\        }
        \\        self.0[0].depth(level + 1)
        \\    }
        \\}
        \\
        \\pub struct Chain(Option<Box<Chain>>, u32);
        \\
        \\impl Chain {
        \\    pub fn length(&self) -> u32 {
        \\        match &self.0 {
        \\            Some(rest) => rest.length() + 1,
        \\            None => self.1,
        \\        }
        \\    }
        \\
        \\    pub fn total(&self) -> u32 {
        \\        let Chain(rest, count) = self;
        \\        match rest {
        \\            Some(rest) => rest.total() + count,
        \\            None => 0,
        \\        }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{0},
        &.{ 1, 1 },
        &.{2},
        &.{3},
        &.{4},
        &.{5},
        &.{6},
    });
}

test "a rust name bound by a pattern on a generic type takes its type arguments" {
    const source =
        \\use std::rc::Rc;
        \\use std::sync::{Arc, Mutex};
        \\
        \\pub struct Node(u32);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\
        \\    pub fn length(&self, next: &Holder<Node>) -> u32 {
        \\        match next {
        \\            Holder::One(next) => next.length(&Holder::None) + 1,
        \\            Holder::Two { held } => held.length(next),
        \\            _ => 0,
        \\        }
        \\    }
        \\}
        \\
        \\pub enum Holder<T> {
        \\    None,
        \\    One(Box<T>),
        \\    Two { held: Rc<T> },
        \\    Three(Vec<T>, (u32, T)),
        \\}
        \\
        \\pub struct Wrap<T> {
        \\    boxed: Box<T>,
        \\    inner: Arc<Mutex<T>>,
        \\    list: Vec<T>,
        \\    pair: (Rc<T>, u32),
        \\}
        \\
        \\pub struct Plain<T>(pub T, pub Box<T>);
        \\
        \\pub fn variants(held: Holder<Node>) -> u32 {
        \\    match held {
        \\        Holder::None => 0,
        \\        Holder::One(node) => node.go(),
        \\        Holder::Two { held } => held.go(),
        \\        Holder::Three(all, (_, node)) => all[0].go() + node.go(),
        \\    }
        \\}
        \\
        \\pub fn fields(held: &Wrap<Node>) -> u32 {
        \\    let Wrap { boxed, list, .. } = held;
        \\    let sum = boxed.go() + list[0].go() + held.boxed.go();
        \\    sum + held.inner.lock().unwrap().go() + held.pair.0.go()
        \\}
        \\
        \\pub fn wrapped(held: Wrap<Rc<Node>>, plain: Plain<Option<Node>>) -> u32 {
        \\    let Plain(Some(node), _) = plain else {
        \\        return 0;
        \\    };
        \\    held.boxed.go() + held.list[0].go() + node.go()
        \\}
        \\
        \\pub fn numbered(plain: Plain<Node>, nested: Plain<Plain<Node>>) -> u32 {
        \\    plain.0.go() + plain.1.go() + nested.0.0.go() + nested.1 .1.go()
        \\}
        \\
        \\pub fn listed(held: Holder<Vec<Node>>) -> u32 {
        \\    match held {
        \\        Holder::One(all) => all[0].go(),
        \\        Holder::Two { held } => held[0].go(),
        \\        _ => 0,
        \\    }
        \\}
        \\
        \\pub fn stepped(boxed: Wrap<Wrap<Node>>, mixed: Wrap<Plain<Node>>) -> u32 {
        \\    let one = boxed.boxed.boxed.go() + boxed.boxed.pair.0.go();
        \\    one + mixed.pair.0.1.go() + mixed.boxed.0.go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{ 1, 1 },
        &.{ 0, 0, 0, 0 },
        &.{ 0, 0, 0, 0, 0 },
        &.{ 0, 0, 0 },
        &.{ 0, 0, 0, 0 },
        &.{ 0, 0 },
        &.{ 0, 0, 0, 0 },
    });
}

test "a rust name bound by a std variant has the type of the payload" {
    const source =
        \\use std::sync::Mutex;
        \\
        \\pub struct Node(u32);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\
        \\    pub fn next(&self) -> Option<Node> {
        \\        None
        \\    }
        \\
        \\    pub fn find(&self) -> Result<(Node, Fault), Fault> {
        \\        Err(Fault)
        \\    }
        \\}
        \\
        \\pub struct Fault;
        \\
        \\impl Fault {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\pub type Answer<T> = std::result::Result<T, Fault>;
        \\
        \\pub fn nested(held: Option<Option<Node>>, answer: Answer<Option<Box<Node>>>) -> u32 {
        \\    if let Some(Some(node)) = &held {
        \\        return node.go();
        \\    }
        \\    match answer {
        \\        Ok(Some(node)) => node.go(),
        \\        Ok(None) => 0,
        \\        Err(fault) => fault.go(),
        \\    }
        \\}
        \\
        \\pub fn called(node: &Node) -> Result<u32, Fault> {
        \\    let (one, two) = node.find()?;
        \\    let sum = match node.find() {
        \\        Ok((node, fault)) => node.go() + fault.go(),
        \\        Err(fault) => fault.go(),
        \\    };
        \\    while let Some(node) = node.next() {
        \\        node.go();
        \\    }
        \\    Ok(one.go() + two.go() + sum)
        \\}
        \\
        \\pub fn shadowed(node: Option<Node>, fault: Option<Fault>) -> u32 {
        \\    let Some(node) = node else {
        \\        return 0;
        \\    };
        \\    let sum = node.go();
        \\    if let Some(node) = fault {
        \\        return sum + node.go();
        \\    }
        \\    sum + node.go()
        \\}
        \\
        \\pub fn locked(held: &Mutex<Option<Node>>) -> u32 {
        \\    let one = match held.lock().unwrap().as_ref() {
        \\        Some(node) => node.go(),
        \\        None => 0,
        \\    };
        \\    match &*held.lock().unwrap() {
        \\        Some(node) => one + node.go(),
        \\        None => one,
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 0, 3 },
        &.{ 2, 2, 0, 3, 3, 1, 0, 0, 3 },
        &.{ 0, 3, 0 },
        &.{ 0, 0 },
    });
}

test "a rust name bound by a struct pattern has the type of the field" {
    const source =
        \\pub struct Node(u32);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\}
        \\
        \\pub struct Leaf;
        \\
        \\impl Leaf {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\pub struct Held {
        \\    node: Node,
        \\    leaf: Leaf,
        \\    pair: (Leaf, Node),
        \\    list: [Leaf; 3],
        \\    next: Option<Box<Held>>,
        \\}
        \\
        \\pub type Alias = Held;
        \\
        \\impl Held {
        \\    pub fn all(&self) -> u32 {
        \\        let Self { node, leaf, .. } = self;
        \\        node.go() + leaf.go()
        \\    }
        \\
        \\    pub fn deep(&self) -> u32 {
        \\        let Held {
        \\            next: Some(next),
        \\            pair: (one, two),
        \\            list: [first, .., last],
        \\            ..
        \\        } = self
        \\        else {
        \\            return 0;
        \\        };
        \\        next.deep() + one.go() + two.go() + first.go() + last.go()
        \\    }
        \\
        \\    pub fn mutable(&mut self) -> u32 {
        \\        let Alias {
        \\            ref node,
        \\            ref mut leaf,
        \\            ..
        \\        } = *self;
        \\        node.go() + leaf.go()
        \\    }
        \\}
        \\
        \\pub fn taken(Alias { node: held, .. }: Alias, Node(count): Node) -> u32 {
        \\    held.go() + count
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 3, 1, 0, 1, 1 },
        &.{ 0, 1 },
        &.{0},
    });
}

test "a rust name bound by a tuple or slice pattern has the type of its place" {
    const source =
        \\use std::rc::Rc;
        \\
        \\pub struct Node(u32);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\}
        \\
        \\pub struct Leaf;
        \\
        \\impl Leaf {
        \\    pub fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\pub fn pair() -> (Node, Leaf) {
        \\    (Node(1), Leaf)
        \\}
        \\
        \\pub fn returned() -> u32 {
        \\    let (node, leaf) = pair();
        \\    node.go() + leaf.go()
        \\}
        \\
        \\pub fn written(value: u32) -> u32 {
        \\    let (node, leaf): (Node, Leaf) = (Node(value), Leaf);
        \\    node.go() + leaf.go()
        \\}
        \\
        \\pub fn matched(node: Option<Node>, leaf: Node) -> u32 {
        \\    match (&node, leaf) {
        \\        (Some(one), two) => one.go() + two.go(),
        \\        (None, two) => two.go(),
        \\    }
        \\}
        \\
        \\pub fn ended(held: &(Leaf, u32, Node), rest: Rc<((Leaf, Node), u8)>) -> u32 {
        \\    let (first, .., last) = held;
        \\    let (.., node) = held;
        \\    let ((_, inner), _) = &*rest;
        \\    first.go() + last.go() + node.go() + inner.go()
        \\}
        \\
        \\pub fn listed(nodes: &[Node], leaves: Vec<Leaf>, both: [(Node, Leaf); 2]) -> u32 {
        \\    let [(node, _), (_, leaf)] = both;
        \\    let sum = node.go() + leaf.go();
        \\    match (nodes, leaves.as_slice()) {
        \\        ([first, rest @ ..], [.., last]) => sum + first.go() + rest[0].go() + last.go(),
        \\        _ => sum,
        \\    }
        \\}
        \\
        \\pub fn walked(pairs: Vec<(Node, Leaf)>, leaves: &[(u32, Leaf)]) -> u32 {
        \\    let mut sum = 0;
        \\    for (node, leaf) in &pairs {
        \\        sum += node.go() + leaf.go();
        \\    }
        \\    for &(count, ref leaf) in leaves {
        \\        sum += count + leaf.go();
        \\    }
        \\    sum
        \\}
        \\
        \\pub fn closed(pair: (Node, Leaf)) -> u32 {
        \\    let sum = |(node, leaf): (Node, Leaf)| node.go() + leaf.go();
        \\    sum(pair)
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 2, 0, 1 },
        &.{ 0, 1 },
        &.{ 0, 0, 0 },
        &.{ 1, 0, 0, 0 },
        &.{ 0, 1, 0, 0, 1 },
        &.{ 0, 1, 1 },
        &.{10},
        &.{ 0, 1 },
    });
}

test "a rust name bound by a variant pattern has the type of the payload" {
    const source =
        \\use shapes::Kind::{self as Sort, One};
        \\use shapes::{Kind, Node};
        \\
        \\pub mod shapes {
        \\    pub struct Node(pub u32);
        \\
        \\    impl Node {
        \\        pub fn go(&self) -> u32 {
        \\            self.0
        \\        }
        \\    }
        \\
        \\    pub enum Kind {
        \\        One(Node),
        \\        Two { node: Node, count: u32 },
        \\        Three(Node, u32, Box<Kind>),
        \\    }
        \\}
        \\
        \\pub mod other {
        \\    pub struct Node;
        \\
        \\    impl Node {
        \\        pub fn go(&self) -> u32 {
        \\            1
        \\        }
        \\    }
        \\
        \\    pub fn first(kind: &super::shapes::Kind) -> u32 {
        \\        match kind {
        \\            super::shapes::Kind::One(node) => node.go(),
        \\            super::Kind::Two { node, count } => node.go() + count,
        \\            super::Sort::Three(first, .., last) => first.go() + self::first(last),
        \\        }
        \\    }
        \\}
        \\
        \\pub fn imported(kind: Kind) -> u32 {
        \\    match kind {
        \\        One(node) => node.go(),
        \\        Kind::Two { node: held, .. } => held.go(),
        \\        Kind::Three(..) => 0,
        \\    }
        \\}
        \\
        \\pub fn borrowed(kind: &Kind) -> u32 {
        \\    match *kind {
        \\        Kind::One(ref node) | Kind::Three(ref node, ..) => node.go(),
        \\        Sort::Two { ref node, .. } => node.go(),
        \\    }
        \\}
        \\
        \\pub fn bound(kind: Kind) -> u32 {
        \\    let Kind::One(first @ Node(_)) = kind else {
        \\        return 0;
        \\    };
        \\    first.go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 0, 0, 2 },
        &.{ 0, 0 },
        &.{ 0, 0 },
        &.{0},
    });
}

test "a rust path stops at the glob of a module that expands a macro" {
    const source =
        \\macro_rules! declare {
        \\    ($name:ident) => {
        \\        pub fn $name() -> u32 {
        \\            1
        \\        }
        \\    };
        \\}
        \\
        \\pub fn floor() -> u32 {
        \\    sealed::floor()
        \\}
        \\
        \\pub fn third() -> u32 {
        \\    3
        \\}
        \\
        \\mod sealed {
        \\    use super::*;
        \\
        \\    declare!(floor);
        \\
        \\    pub fn round() -> u32 {
        \\        inner::again()
        \\    }
        \\
        \\    pub mod inner {
        \\        pub fn again() -> u32 {
        \\            super::floor() + super::super::floor()
        \\        }
        \\    }
        \\}
        \\
        \\mod open {
        \\    pub use super::sealed::*;
        \\    pub use super::third;
        \\}
        \\
        \\mod closed {
        \\    use super::*;
        \\
        \\    pub fn first() -> u32 {
        \\        self::third() + self::second::fourth()
        \\    }
        \\
        \\    pub mod second {
        \\        pub fn fourth() -> u32 {
        \\            super::third() + super::floor()
        \\        }
        \\    }
        \\}
        \\
        \\mod top {
        \\    pub use super::open::*;
        \\}
        \\
        \\mod user {
        \\    use super::top::*;
        \\
        \\    pub fn go() -> u32 {
        \\        floor() + round() + third()
        \\    }
        \\}
        \\
        \\pub fn run() -> u32 {
        \\    floor() + sealed::round() + sealed::inner::again() + closed::first() + user::go()
        \\}
        \\
        \\pub fn opened() -> u32 {
        \\    open::floor() + open::round() + open::third() + top::floor() + top::round()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{3},
        &.{0},
        &.{ 1, 5 },
        &.{ 1, 0 },
        &.{ 2, 1 },
        &.{ 0, 2, 3, 4, 6 },
        &.{ 2, 1, 2 },
    });
}

test "a rust path through an alias picks the impl on its instance" {
    const source =
        \\pub struct Atomic<T>(T);
        \\pub type AtomicBool = Atomic<bool>;
        \\pub type AtomicPtr<T> = Atomic<*mut T>;
        \\
        \\impl Default for AtomicBool {
        \\    fn default() -> Self {
        \\        Self::new(false)
        \\    }
        \\}
        \\
        \\impl<T> Default for AtomicPtr<T> {
        \\    fn default() -> AtomicPtr<T> {
        \\        AtomicPtr::new(core::ptr::null_mut())
        \\    }
        \\}
        \\
        \\impl AtomicBool {
        \\    pub fn new(v: bool) -> AtomicBool {
        \\        Atomic(v)
        \\    }
        \\
        \\    pub fn load(&self) -> bool {
        \\        self.0
        \\    }
        \\
        \\    pub fn twice(&self) -> bool {
        \\        self.load() && self.load()
        \\    }
        \\}
        \\
        \\impl<T> AtomicPtr<T> {
        \\    pub fn new(p: *mut T) -> AtomicPtr<T> {
        \\        Atomic(p)
        \\    }
        \\
        \\    pub fn null() -> AtomicPtr<T> {
        \\        AtomicPtr::new(core::ptr::null_mut())
        \\    }
        \\
        \\    pub fn load(&self) -> *mut T {
        \\        self.0
        \\    }
        \\
        \\    pub fn twice(&self) -> bool {
        \\        self.load().is_null() && self.load().is_null()
        \\    }
        \\}
        \\
        \\pub fn run(a: &AtomicBool, b: &AtomicPtr<u8>) -> bool {
        \\    a.load() && b.load().is_null() && a.twice() && b.twice()
        \\}
        \\
        \\pub fn make() -> (AtomicBool, AtomicPtr<u8>) {
        \\    (AtomicBool::new(true), AtomicPtr::<u8>::null())
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{2},
        &.{5},
        &.{},
        &.{},
        &.{ 3, 3 },
        &.{},
        &.{5},
        &.{},
        &.{ 7, 7 },
        &.{ 3, 7, 4, 8 },
        &.{ 2, 6 },
    });
}

test "a rust path to a constant that holds a closure reaches the closure" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub const MADE: fn() -> Node = || Node(1);
        \\pub mod inner {
        \\    pub const MADE: fn() -> super::Node = || super::Node(2);
        \\    pub static KEPT: fn(u8) -> u8 = |held| held;
        \\    pub fn own() -> u8 { self::KEPT(1) + super::MADE().go() }
        \\}
        \\pub fn outer() -> u8 { self::MADE().go() + inner::MADE().go() + crate::inner::KEPT(3) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 3, 0, 1 },
        &.{ 0, 1, 0, 2, 3 },
    });
}

test "a rust path with type arguments picks the impl that has them" {
    const source =
        \\use std::marker::PhantomData;
        \\pub struct First;
        \\pub struct Second;
        \\pub struct Writer<T> { kind: PhantomData<T> }
        \\impl<T> Writer<T> { pub fn new() -> Self { todo!() } }
        \\impl<T> Writer<T> { pub fn made() -> Writer<T> { todo!() } }
        \\impl<T> Writer<T> { pub fn itself(self) -> Self { self } }
        \\impl Writer<First> { pub fn write(&self) {} pub fn only() -> Self { todo!() } }
        \\#[allow(unused)]
        \\impl Writer<Second> { pub fn write(&self) {} pub fn only() -> Self { todo!() } }
        \\pub fn a() { Writer::<First>::new().itself(); }
        \\pub fn b() { Writer::<First>::made().itself(); }
        \\pub fn c() { Writer::<Second>::new().write(); }
        \\pub fn d() { Writer::<Second>::made().write(); }
        \\pub fn e() { Writer::<Second>::only().write(); Writer::<First>::only().write(); }
        \\pub fn f() { let held = Writer::<Second>::only(); held.write(); }
        \\pub mod system {
        \\    pub struct Lock<T> { pub kind: T }
        \\    impl<T> Lock<T> { pub fn new() -> Self { todo!() } pub fn go(&self) {} }
        \\    impl Lock<u8> { pub fn own(&self) {} }
        \\}
        \\pub struct Lock<T> { pub kind: T }
        \\impl<T> Lock<T> { pub fn new() -> Self { todo!() } pub fn go(&self) {} }
        \\impl Lock<u8> { pub fn own(&self) {} }
        \\pub fn g() { system::Lock::<u8>::new().go(); system::Lock::<u8>::new().own(); }
        \\pub fn h() { Lock::<u8>::new().go(); Lock::<u8>::new().own(); }
        \\pub fn i() { let list = Vec::<Lock<u8>>::new(); list[0].go(); list[0].own(); }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 2 },
        &.{ 1, 2 },
        &.{ 0, 5 },
        &.{ 1, 5 },
        &.{ 5, 6, 3, 4 },
        &.{ 6, 5 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 13, 14, 13, 15 },
        &.{ 16, 17, 16, 18 },
        &.{ 17, 18 },
    });
}

test "a rust reexport calls the item it leads to" {
    const source =
        \\pub mod system {
        \\    pub mod inner {
        \\        pub struct Deep;
        \\        impl Deep { pub fn new() -> Self { Deep } pub fn go(&self) {} }
        \\        pub fn free() -> Deep { Deep }
        \\        pub fn made() -> Deep { free() }
        \\    }
        \\    pub use self::inner::Deep;
        \\    pub use self::inner::{free as released, made};
        \\    pub struct Held(pub Deep);
        \\    impl Held {
        \\        pub fn new() -> Self { Held(Deep::new()) }
        \\        pub fn deep(&self) -> &Deep { &self.0 }
        \\    }
        \\}
        \\pub mod prelude {
        \\    pub use super::system::*;
        \\    pub use super::system::inner::Deep as Deepest;
        \\}
        \\pub mod a {
        \\    use super::system::released;
        \\    use super::system::{made as built, Held};
        \\    pub fn released_go() {
        \\        released().go();
        \\        built().go();
        \\        Held::new().deep().go();
        \\    }
        \\}
        \\pub mod b {
        \\    use super::prelude::{Deep, Deepest, Held};
        \\    pub fn through_prelude(deep: &Deep, deepest: Deepest, held: Held) {
        \\        deep.go();
        \\        deepest.go();
        \\        held.deep().go();
        \\        Deepest::new().go();
        \\    }
        \\}
        \\pub mod c {
        \\    use super::prelude::*;
        \\    pub fn through_glob(deep: &Deep, deepest: Deepest) {
        \\        deep.go();
        \\        deepest.go();
        \\        made().go();
        \\    }
        \\}
        \\pub mod d {
        \\    pub fn in_body() {
        \\        use super::system::{self, inner};
        \\        use crate::system::inner::free;
        \\        free().go();
        \\        inner::made().go();
        \\        system::made().go();
        \\        inner::Deep::new().go();
        \\    }
        \\}
        \\pub struct Deep;
        \\impl Deep { pub fn new() -> Self { Deep } pub fn go(&self) {} }
        \\pub fn free() {}
        \\pub mod e {
        \\    use super::system::Deep as Other;
        \\    use super::{free, Deep};
        \\    pub fn side_by_side(one: Deep, two: Other) {
        \\        one.go();
        \\        two.go();
        \\        free();
        \\        Deep::new().go();
        \\        Other::new().go();
        \\    }
        \\}
        \\pub mod f {
        \\    use super::system::Held;
        \\    pub trait Go { fn go(&self) {} fn more(&self) {} }
        \\    impl Go for Held { fn go(&self) { self.deep().go() } }
        \\    pub fn by_trait(held: Held) {
        \\        held.go();
        \\        Held::go(&held);
        \\        <Held as Go>::go(&held);
        \\    }
        \\}
        \\pub mod g {
        \\    use super::system as sys;
        \\    use sys::inner as deeper;
        \\    pub fn by_alias(held: sys::Held, deep: deeper::Deep) {
        \\        held.deep().go();
        \\        deep.go();
        \\        deeper::free().go();
        \\        sys::released().go();
        \\    }
        \\}
        \\pub mod h {
        \\    use super::system::Held as Kept;
        \\    impl Kept { pub fn extra(&self) { self.deep().go(); self.other() } }
        \\    impl super::system::Held { pub fn other(&self) { self.extra() } }
        \\    pub fn extended(kept: &Kept) { kept.extra(); kept.other(); Kept::extra(kept); }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{0},
        &.{},
        &.{ 1, 2, 1, 3, 1, 4, 5 },
        &.{ 1, 1, 1, 5, 0, 1 },
        &.{ 1, 1, 1, 3 },
        &.{ 1, 2, 1, 3, 1, 3, 0, 1 },
        &.{},
        &.{},
        &.{},
        &.{ 11, 1, 12, 10, 11, 0, 1 },
        &.{},
        &.{},
        &.{ 1, 5 },
        &.{ 16, 16, 16 },
        &.{ 1, 5, 1, 1, 2, 1, 2 },
        &.{ 1, 5, 20 },
        &.{19},
        &.{ 19, 20, 19 },
    });
}

test "a rust tuple that opens with a wrapper or a list keeps its element types" {
    const source =
        \\use std::collections::HashMap;
        \\use std::rc::Rc;
        \\
        \\pub struct Node(u32);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u32 {
        \\        self.0
        \\    }
        \\}
        \\
        \\pub trait Pair {
        \\    fn pair(&self) -> u32;
        \\}
        \\
        \\impl Pair for (Rc<Node>, u32) {
        \\    fn pair(&self) -> u32 {
        \\        self.0.go() + self.1
        \\    }
        \\}
        \\
        \\impl Pair for (Vec<Node>, u32) {
        \\    fn pair(&self) -> u32 {
        \\        self.0[0].go() + self.1
        \\    }
        \\}
        \\
        \\impl Pair for (Node, u32) {
        \\    fn pair(&self) -> u32 {
        \\        self.0.go()
        \\    }
        \\}
        \\
        \\impl Pair for [(Rc<Node>, u32)] {
        \\    fn pair(&self) -> u32 {
        \\        self[0].0.go() + self[0].pair()
        \\    }
        \\}
        \\
        \\pub struct Held {
        \\    map: HashMap<u32, (Vec<Node>, Rc<Node>)>,
        \\    pair: (Vec<Node>, u32),
        \\    unit: (),
        \\    paren: (Rc<Node>),
        \\    one: (Node,),
        \\}
        \\
        \\pub fn a(held: &(Rc<Node>, u32)) -> u32 {
        \\    held.pair() + held.0.go()
        \\}
        \\
        \\pub fn b(held: (Vec<Node>, u32)) -> u32 {
        \\    let (all, _) = &held;
        \\    held.pair() + held.0[0].go() + all[0].go()
        \\}
        \\
        \\pub fn c(held: &[(Rc<Node>, u32)]) -> u32 {
        \\    held.pair() + held[0].0.go() + held[0].pair()
        \\}
        \\
        \\pub fn d(held: &Held) -> u32 {
        \\    held.map[&1].0[0].go() + held.map[&1].1.go() + held.pair.0[0].go() + held.pair.pair()
        \\}
        \\
        \\pub fn e(held: &Held) -> u32 {
        \\    held.paren.go() + held.one.0.go()
        \\}
        \\
        \\pub fn f(held: Vec<(Rc<Node>, u32)>) -> u32 {
        \\    let mut sum = 0;
        \\    for (node, _) in &held {
        \\        sum += node.go();
        \\    }
        \\    for pair in &held {
        \\        sum += pair.0.go() + pair.pair();
        \\    }
        \\    sum
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{0},
        &.{0},
        &.{ 0, 2 },
        &.{ 2, 0 },
        &.{ 3, 0, 0 },
        &.{ 5, 0, 2 },
        &.{ 0, 0, 0, 3 },
        &.{ 0, 0 },
        &.{ 0, 0, 2 },
    });
}

test "a rust type declared under two conditions keeps the fields of both" {
    const source =
        \\#[cfg(not(feature = "small"))]
        \\pub mod inner {
        \\    pub struct Part(pub u8);
        \\
        \\    impl Part {
        \\        pub fn go(&self) -> u8 {
        \\            self.0
        \\        }
        \\    }
        \\
        \\    pub struct Inner {
        \\        pub part: Part,
        \\        pub both: Part,
        \\    }
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub mod inner {
        \\    pub struct Part(pub u8);
        \\
        \\    impl Part {
        \\        pub fn go(&self) -> u8 {
        \\            self.0
        \\        }
        \\    }
        \\
        \\    pub struct Inner {
        \\        pub other: Part,
        \\        pub both: Part,
        \\    }
        \\}
        \\
        \\pub use inner::Inner;
        \\pub use inner::Part;
        \\
        \\pub fn run(held: &Inner) -> u8 {
        \\    held.part.go() + held.both.go()
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\pub struct Whole {
        \\    pub one: Part,
        \\    pub two: Part,
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub struct Whole {
        \\    pub two: Part,
        \\}
        \\
        \\pub fn whole(held: &Whole) -> u8 {
        \\    held.one.go() + held.two.go()
        \\}
        \\
        \\pub fn first() -> u8 {
        \\    struct Local {
        \\        part: Part,
        \\    }
        \\
        \\    let held = Local { part: Part(1) };
        \\
        \\    held.part.go()
        \\}
        \\
        \\pub fn second() -> u8 {
        \\    struct Local {
        \\        name: Part,
        \\    }
        \\
        \\    let held = Local { name: Part(1) };
        \\
        \\    held.name.go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 1, 1 },
        &.{1},
        &.{1},
    });
}

test "a rust type declared under two conditions keeps the methods of both" {
    const source =
        \\pub struct Str {
        \\    name: Inner,
        \\}
        \\
        \\impl Str {
        \\    pub fn owned(&self) -> bool {
        \\        self.name.owned()
        \\    }
        \\
        \\    pub fn length(&self) -> usize {
        \\        self.name.length()
        \\    }
        \\
        \\    pub fn first(held: &Inner) -> usize {
        \\        held.length() + Inner::measure(held) + <Inner>::measure(held)
        \\    }
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\pub(crate) mod inner {
        \\    pub enum Inner {
        \\        Static(&'static str),
        \\        Owned(Box<str>),
        \\    }
        \\
        \\    impl Inner {
        \\        pub(crate) fn owned(&self) -> bool {
        \\            matches!(self, Self::Owned(_))
        \\        }
        \\
        \\        pub(crate) fn length(&self) -> usize {
        \\            Self::measure(self)
        \\        }
        \\
        \\        pub(crate) fn measure(held: &Self) -> usize {
        \\            match held {
        \\                Self::Static(held) => held.len(),
        \\                Self::Owned(held) => held.len(),
        \\            }
        \\        }
        \\    }
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub(crate) mod inner {
        \\    pub struct Inner(pub(crate) &'static str);
        \\
        \\    impl Inner {
        \\        pub(crate) fn length(&self) -> usize {
        \\            Self::measure(self)
        \\        }
        \\
        \\        pub(crate) fn measure(held: &Self) -> usize {
        \\            held.0.len()
        \\        }
        \\    }
        \\}
        \\
        \\pub use inner::Inner;
        \\
        \\#[cfg(not(feature = "small"))]
        \\pub struct Whole {
        \\    held: Vec<u8>,
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\pub struct Whole {
        \\    held: &'static [u8],
        \\}
        \\
        \\#[cfg(not(feature = "small"))]
        \\impl Whole {
        \\    pub fn total(&self) -> usize {
        \\        self.held.len()
        \\    }
        \\
        \\    pub fn grow(&mut self) {
        \\        self.held.push(1);
        \\    }
        \\}
        \\
        \\#[cfg(feature = "small")]
        \\impl Whole {
        \\    pub fn total(&self) -> usize {
        \\        self.held.len()
        \\    }
        \\}
        \\
        \\pub fn run(held: &mut Whole) -> usize {
        \\    held.grow();
        \\    held.total()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{3},
        &.{6},
        &.{ 6, 7, 7 },
        &.{},
        &.{5},
        &.{},
        &.{7},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 9, 8 },
    });
}

test "a rust type of another crate is told from the one with its name here" {
    const source =
        \\use std::fmt;
        \\use std::io::Error as Broken;
        \\
        \\pub struct Error(pub u8);
        \\
        \\pub trait Go {
        \\    fn go(&self) -> u32;
        \\}
        \\
        \\impl Error {
        \\    pub fn kind(&self) -> u32 {
        \\        0
        \\    }
        \\}
        \\
        \\impl Go for Box<Error> {
        \\    fn go(&self) -> u32 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Go for Box<fmt::Error> {
        \\    fn go(&self) -> u32 {
        \\        2
        \\    }
        \\}
        \\
        \\impl Go for Box<Broken> {
        \\    fn go(&self) -> u32 {
        \\        3
        \\    }
        \\}
        \\
        \\pub fn outer(one: Box<Error>, two: Box<fmt::Error>, last: Box<std::io::Error>) -> u32 {
        \\    one.go() + two.go() + last.go()
        \\}
        \\
        \\pub mod first {
        \\    use super::Go;
        \\    use std::io::Error;
        \\
        \\    pub fn inner(one: Box<Error>, two: Box<super::Error>, up: Box<super::Broken>) -> u32 {
        \\        one.go() + two.go() + up.go()
        \\    }
        \\
        \\    pub fn kinds(one: &Error, two: &super::Error) -> u32 {
        \\        one.kind() as u32 + two.kind() + Error::kind(one) as u32 + super::Error::kind(two)
        \\    }
        \\}
        \\
        \\pub mod outside {
        \\    pub mod deep {
        \\        pub type Error = super::super::Error;
        \\        pub type Held = super::streams::Held;
        \\
        \\        pub fn inner(one: Box<Error>, two: &Held) -> u32 {
        \\            use super::super::Go;
        \\
        \\            one.go() + one.kind() + two.handle()
        \\        }
        \\    }
        \\
        \\    pub mod streams {
        \\        pub type Held = super::error::Held;
        \\    }
        \\
        \\    pub mod error {
        \\        pub struct Held(pub u8);
        \\
        \\        impl Held {
        \\            pub fn handle(&self) -> u32 {
        \\                4
        \\            }
        \\        }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 3, 4 },
        &.{ 4, 2, 4 },
        &.{ 1, 1 },
        &.{ 2, 1, 9 },
        &.{},
    });
}

test "two rust impls on aliases of one alias stay apart" {
    const source =
        \\use std::marker::PhantomData;
        \\
        \\#[derive(Clone, Copy)]
        \\pub struct Wrapper<K, T> {
        \\    pub file: K,
        \\    pub value: T,
        \\}
        \\
        \\pub struct Ptr<N>(PhantomData<N>);
        \\
        \\#[derive(Clone, Copy)]
        \\pub struct Erased(u32);
        \\
        \\pub struct Local<N>(PhantomData<N>);
        \\
        \\pub type InFile<T> = Wrapper<u32, T>;
        \\pub type AstId<N> = crate::InFile<Local<N>>;
        \\pub type ErasedAstId = crate::InFile<Erased>;
        \\
        \\impl<N> AstId<N> {
        \\    pub fn to_node(&self) -> u32 {
        \\        self.to_ptr();
        \\        self.erase().to_range()
        \\    }
        \\
        \\    pub fn to_ptr(&self) -> Ptr<N> {
        \\        Ptr(PhantomData)
        \\    }
        \\
        \\    pub fn erase(&self) -> ErasedAstId {
        \\        crate::InFile { file: self.file, value: Erased(1) }
        \\    }
        \\}
        \\
        \\impl ErasedAstId {
        \\    pub fn to_range(&self) -> u32 {
        \\        self.to_ptr().0
        \\    }
        \\
        \\    pub fn to_ptr(&self) -> Erased {
        \\        self.value
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{ 1, 2, 3 },
        &.{},
        &.{},
        &.{4},
        &.{},
    });
}
