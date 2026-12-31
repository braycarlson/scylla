const std = @import("std");
const rust_rows_expect = @import("../calls_test.zig").rust_rows_expect;

test "a rust Self of a trait is not the object of that trait" {
    const source =
        \\use crate::paths::TypePath;
        \\pub trait Partial {
        \\    fn name(&self) -> usize;
        \\    fn cloned(&self) -> usize where Self: TypePath + Sized {
        \\        <Self as TypePath>::type_path()
        \\    }
        \\    fn dotted(&self) -> usize where Self: TypePath + Sized {
        \\        self.reflect_path() + self.name()
        \\    }
        \\    fn pathed(&self) -> usize where Self: TypePath + Sized {
        \\        Self::type_path()
        \\    }
        \\    fn traited(&self) -> usize where Self: TypePath + Sized {
        \\        TypePath::reflect_path(self)
        \\    }
        \\}
        \\impl TypePath for dyn Partial {
        \\    fn type_path() -> usize { 3 }
        \\    fn reflect_path(&self) -> usize { <Self as TypePath>::type_path() + self.name() }
        \\}
        \\impl dyn Partial {
        \\    fn outer(&self) -> usize { self.reflect_path() + <dyn Partial>::type_path() }
        \\}
        \\pub fn erased(held: &'static dyn Partial) -> usize { held.reflect_path() + held.outer() }
        \\pub fn hidden(held: &(impl Partial + TypePath)) -> usize {
        \\    held.reflect_path() + held.name()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{ 5, 0 },
        &.{ 6, 5 },
        &.{ 6, 7 },
        &.{0},
    });
}

test "a rust associated type comes from the trait that binds the parameter" {
    const source =
        \\use std::ops::{Add, Index, Sub};
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub trait Shape { fn area(&self) -> u8; }
        \\impl Shape for Node { fn area(&self) -> u8 { self.go() } }
        \\pub trait Graph: Index<Self::Id, Output = Node> {
        \\    type Id: Copy;
        \\    fn root(&self) -> Self::Id;
        \\}
        \\pub fn a<G: Graph>(graph: &G) -> u8 {
        \\    let id = graph.root();
        \\    graph[id].go() + graph[graph.root()].go()
        \\}
        \\pub struct Tree(Vec<Node>);
        \\impl Index<usize> for Tree {
        \\    type Output = Node;
        \\    fn index(&self, place: usize) -> &Node { &self.0[place] }
        \\}
        \\impl Graph for Tree { type Id = usize; fn root(&self) -> usize { 0 } }
        \\pub fn b(tree: &Tree) -> u8 { a(tree) + tree[tree.root()].go() }
        \\pub trait Base { type Out: Shape; fn made(&self) -> Self::Out; }
        \\pub trait Above: Base { fn above(&self) -> u8 { self.made().area() } }
        \\pub fn c<T: Above<Out = Node>>(held: T) -> u8 { held.made().go() + held.above() }
        \\pub trait Service<R> { type Out; type Error; fn call(&mut self, held: R) -> Self::Out; }
        \\pub trait Http<B> { type Out; type Error; fn send(&mut self, held: B) -> Self::Out; }
        \\impl<T, B> Http<B> for T where T: Service<(B,)>, T::Error: Into<Node> {
        \\    type Out = T::Out;
        \\    type Error = T::Error;
        \\    fn send(&mut self, held: B) -> Self::Out { self.call((held,)) }
        \\}
        \\pub struct Echo;
        \\impl Service<(Node,)> for Echo {
        \\    type Out = Node;
        \\    type Error = Node;
        \\    fn call(&mut self, held: (Node,)) -> Node { held.0 }
        \\}
        \\pub fn d(echo: &mut Echo) -> u8 { echo.send(Node(1)).go() + echo.call((Node(1),)).go() }
        \\pub fn e<S: Service<u8, Out = Node>>(held: &mut S) -> u8 { held.call(1).go() }
        \\pub fn f<T: Copy + Add<Output = Node>>(one: T, two: T) -> u8 { (one + two).go() }
        \\pub fn g<'a, T>(one: &'a T, two: &'a T) -> u8 where &'a T: Sub<Output = Node> {
        \\    (one - two).go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{ 3, 0, 0, 3 },
        &.{},
        &.{},
        &.{ 4, 0, 6 },
        &.{},
        &.{ 1, 8 },
        &.{ 0, 8, 9 },
        &.{},
        &.{},
        &.{11},
        &.{},
        &.{ 0, 13, 0, 14 },
        &.{ 0, 11 },
        &.{0},
        &.{0},
    });
}

test "a rust associated type that needs itself leaves the other calls alone" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub trait Stream { type Out; fn out(&self) -> Self::Out; }
        \\impl<S, F, B> Stream for S where F: Fn(S::Out) -> B { type Out = B; }
        \\pub fn argued(held: Option<Node>, other: <Node as Stream>::Out) -> u8 {
        \\    let Some(one) = &held else { return 0 };
        \\    drop(other);
        \\    one.go()
        \\}
        \\pub fn returned(held: &Node) -> u8 {
        \\    let first = held.out();
        \\    let second = Some(held);
        \\    drop(first);
        \\    second.unwrap().go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{ 1, 0 },
    });
}

test "a rust blanket impl waits for the type that its bounds ask for" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub trait Service<R> { type Out; fn call(&mut self, held: R) -> Self::Out; }
        \\pub trait Http<B> { type Out; fn send(&mut self, held: B) -> Self::Out; }
        \\impl<T: Service<(B,)>, B> Http<B> for T {
        \\    type Out = T::Out;
        \\    fn send(&mut self, held: B) -> Self::Out { self.call((held,)) }
        \\}
        \\pub struct Echo;
        \\impl Service<(Node,)> for Echo {
        \\    type Out = Node;
        \\    fn call(&mut self, held: (Node,)) -> Node { held.0 }
        \\}
        \\pub fn a(echo: &mut Echo) -> u8 { echo.send(Node(1)).go() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{ 0, 3 },
    });
}

test "a rust bound leads a call to the trait and a known type to its impl" {
    const source =
        \\pub trait Go { fn go(&self) -> u8; }
        \\pub struct First;
        \\pub struct Second;
        \\impl Go for First { fn go(&self) -> u8 { 1 } }
        \\impl Go for Second { fn go(&self) -> u8 { 2 } }
        \\pub fn same<T>(held: T) -> T { held }
        \\pub fn both<T: Go>(held: &T) -> u8 { held.go() }
        \\pub fn any(held: &dyn Go, list: &[Box<dyn Go>]) -> u8 { held.go() + list[0].go() }
        \\pub fn known(list: Vec<First>) -> u8 { same(Second).go() + same(&list)[0].go() }
        \\pub fn made() -> impl Go { First }
        \\pub fn held() -> u8 { made().go() + both(&First) }
        \\pub trait Each { type Item; fn each(&self) -> Self::Item; }
        \\impl Each for First { type Item = Second; fn each(&self) -> Second { Second } }
        \\pub fn first<E: Each>(held: &E) -> u8 where E::Item: Go { held.each().go() }
        \\pub fn second<E: Each<Item = T>, T: Go>(held: &E) -> u8 { held.each().go() }
        \\pub fn third(held: &First) -> u8 { held.each().go() + first(held) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{ 0, 0 },
        &.{ 2, 3, 1, 3 },
        &.{},
        &.{ 0, 7, 4 },
        &.{},
        &.{},
        &.{ 0, 9 },
        &.{ 0, 9 },
        &.{ 2, 10, 11 },
    });
}

test "a rust bound on a trait from another file takes the impl that covers every type" {
    const source =
        \\use crate::walks::{Goes, Walk};
        \\impl<T: Walk> Walk for T {
        \\    fn bare(&self, depth: u32) -> u32 {
        \\        if depth == 0 { 0 } else { T::bare(self, depth - 1) }
        \\    }
        \\    fn dot(&self, depth: u32) -> u32 { if depth == 0 { 0 } else { self.dot(depth - 1) } }
        \\    fn whole(&self, depth: u32) -> u32 {
        \\        if depth == 0 { 0 } else { <T as Walk>::whole(self, depth - 1) }
        \\    }
        \\    fn through(&self, depth: u32) -> u32 {
        \\        if depth == 0 { 0 } else { Walk::through(self, depth - 1) }
        \\    }
        \\}
        \\impl<T: Walk + Copy> Goes for T { fn goes(&self) -> u32 { self.dot(1) } }
        \\pub fn proven<T: Walk>(held: &T) -> u32 {
        \\    held.dot(1) + T::bare(held, 2) + Walk::whole(held, 1)
        \\}
        \\pub fn both<T: Goes + Walk + Copy>(held: &T) -> u32 { held.goes() + T::goes(held) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{0},
        &.{1},
        &.{2},
        &.{3},
        &.{1},
        &.{ 1, 0, 2 },
        &.{ 4, 4 },
    });
}

test "a rust bound outranks a blanket impl of the file" {
    const source =
        \\use std::io::{Read, Seek, SeekFrom};
        \\pub trait Cached { fn seek(&mut self, to: u64) -> u64; fn end(&mut self) -> u64; }
        \\impl<T: Read + Seek> Cached for T {
        \\    fn seek(&mut self, to: u64) -> u64 { self.seek(SeekFrom::Start(to)).unwrap_or(0) }
        \\    fn end(&mut self) -> u64 { self.seek(SeekFrom::End(0)).unwrap_or(0) }
        \\}
        \\pub trait Saver { fn save(&self, held: &u8) -> u8; }
        \\pub trait Erased { fn save(&self, held: u8) -> u8; }
        \\impl<S: Saver> Erased for S { fn save(&self, held: u8) -> u8 { self.save(&held) } }
        \\pub fn a(saver: &dyn Erased) -> u8 { saver.save(1) }
        \\pub fn b<R: Cached>(held: &mut R) -> u64 { held.seek(1) + held.end() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{4},
        &.{5},
        &.{ 0, 1 },
    });
}

test "a rust box of a trait of the file takes the impl for all its types" {
    const source =
        \\pub trait Shape { fn area(&self) -> f64; }
        \\pub struct Circle(pub f64);
        \\impl Shape for Circle { fn area(&self) -> f64 { self.0 } }
        \\impl<T: Shape + 'static> From<T> for Box<dyn Shape> {
        \\    fn from(held: T) -> Box<dyn Shape> { Box::new(held) }
        \\}
        \\pub fn written(one: Circle) -> Box<dyn Shape> { Box::<dyn Shape>::from(one) }
        \\pub fn expected(one: Circle) -> Box<dyn Shape> { Box::from(one) }
        \\pub fn measured() -> f64 {
        \\    let held: Box<dyn Shape> = Box::<dyn Shape>::from(Circle(1.0));
        \\    held.area()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{2},
        &.{ 2, 0 },
    });
}

test "a rust call has one edge however its callee is written" {
    const source =
        \\pub fn free() -> u8 { 1 }
        \\pub struct Node(pub u8);
        \\impl Node {
        \\    pub fn made() -> Node { Node(free()) }
        \\    pub fn go(&self) -> u8 { free() + self::free() + Self::made().0 + self.next().0 }
        \\    fn next(&self) -> Node { Node::made() }
        \\}
        \\pub mod inner {
        \\    use super::free as other;
        \\    use super::Node;
        \\    pub fn a() -> u8 { other() + super::free() + Node::made().go() }
        \\}
        \\use inner::a as named;
        \\pub fn b(held: Vec<Node>) -> u8 { named() + held[0].go() + (free)() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{ 0, 0, 1, 3 },
        &.{1},
        &.{ 0, 0, 1, 2 },
        &.{ 4, 2, 0 },
    });
}

test "a rust call in broken code leaves the calls around it alone" {
    const source =
        \\pub struct Node(u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub enum Kind { One(Node), Two { node: Node } }
        \\pub fn before(node: &Node) -> u8 { node.go() }
        \\pub fn pattern(kind: &Kind) -> u8 {
        \\    match *kind {
        \\        Kind::One(ref node) => node.go(),
        \\        Kind::Two { let count = 1; ref node, .. } => node.go(),
        \\    }
        \\}
        \\pub fn local(node: &Node) -> u8 {
        \\    let std::rc::Rc<held> = made::<u8>(1);
        \\    held.take();
        \\    node.go()
        \\}
        \\impl<self::T> *const T { pub fn add(self) -> Self { self.add().add() } }
        \\pub fn after(node: &Node) -> u8 { node.go() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{0},
        &.{},
        &.{0},
    });
}

test "a rust call on the result of a std method reaches its type" {
    const source =
        \\use std::cell::RefCell;
        \\use std::collections::HashMap;
        \\use std::rc::Rc;
        \\use std::sync::{Arc, Mutex};
        \\pub struct Node(pub u8);
        \\impl Node {
        \\    pub fn go(&self) -> u8 { self.0 }
        \\    pub fn next(&self) -> Option<Node> { None }
        \\}
        \\pub fn a(mut held: Vec<Node>, rc: Rc<Node>) -> u8 {
        \\    held.pop().unwrap().go() + Rc::clone(&rc).go() + Rc::new(Node(1)).go()
        \\}
        \\pub fn b(table: &HashMap<u8, Node>, held: &[Node]) -> Option<u8> {
        \\    let one = table.get(&1)?.go() + held.iter().rev().next()?.go();
        \\    let two = held.first().and_then(|node| node.next())?.go();
        \\    Some(one + two + table.values().max_by_key(|node| node.go())?.go())
        \\}
        \\pub fn c(shared: Arc<Mutex<Node>>, cell: RefCell<Vec<Node>>) -> u8 {
        \\    shared.lock().unwrap().go() + cell.borrow()[0].go() + cell.borrow_mut().remove(0).go()
        \\}
        \\pub fn d(held: Option<&Node>, text: &str) -> Result<u8, std::num::ParseIntError> {
        \\    let node = Node(text.parse()?);
        \\    let all: Vec<Node> = text.bytes().map(Node).collect();
        \\    Ok(node.go() + held.unwrap_or(&node).go() + all[0].go() + all.split_at(1).1[0].go())
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 0, 0 },
        &.{ 0, 0, 0, 1, 0, 0 },
        &.{ 0, 0, 0 },
        &.{ 0, 0, 0, 0 },
    });
}

test "a rust call reaches the function named between parentheses" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } pub fn new() -> Self { Node(1) } }
        \\pub mod inner { pub fn free() -> u8 { 1 } }
        \\pub fn free() -> u8 { 1 }
        \\pub fn a() -> u8 { (free)() + ((free))() + (self::inner::free)() + (crate::free)() }
        \\pub fn b() -> u8 { (Node::go)(&Node(1)) + (<Node>::go)(&(Node::new)()) }
        \\pub fn c(held: fn() -> u8) -> u8 { (held)() + (|| 1)() }
        \\pub struct Held { go: fn() -> u8 }
        \\impl Held { pub fn go(&self) -> u8 { (self.go)() } }
        \\pub fn d() -> u8 { if false { (d)() } else { ((d))() } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 3, 3, 2, 3 },
        &.{ 0, 0, 1 },
        &.{},
        &.{},
        &.{ 8, 8 },
    });
}

test "a rust call through Deref or Index reaches the type behind it" {
    const source =
        \\use std::ops::{Deref, Index};
        \\pub struct Node(pub u8);
        \\pub struct Size(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\impl Size { pub fn go(&self) -> u8 { self.0 } }
        \\pub struct Handle { node: Node, size: Size }
        \\impl Handle { pub fn own(&self) -> u8 { 1 } }
        \\impl Deref for Handle {
        \\    type Target = Node;
        \\    fn deref(&self) -> &Node { &self.node }
        \\}
        \\pub struct Table { nodes: Vec<Node>, sizes: Vec<Size> }
        \\impl Index<usize> for Table {
        \\    type Output = Node;
        \\    fn index(&self, place: usize) -> &Node { &self.nodes[place] }
        \\}
        \\impl Index<&str> for Table {
        \\    type Output = Size;
        \\    fn index(&self, name: &str) -> &Size { &self.sizes[name.len()] }
        \\}
        \\pub fn a(held: &Handle, list: &[Handle]) -> u8 {
        \\    held.go() + held.own() + held.size.go() + list[0].go() + (**held).go()
        \\}
        \\pub fn b(table: &Table, place: usize, held: &Handle) -> u8 {
        \\    table[0].go() + table["a"].go() + table[place].go() + table.index("b").go()
        \\        + held.deref().go()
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
        &.{ 0, 2, 1, 0, 0 },
        &.{ 0, 1, 0, 1, 5, 0, 3 },
    });
}

test "a rust closure parameter takes its type from the std method it is given to" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub fn a(held: &[Node]) -> u8 { held.iter().map(|node| node.go()).sum() }
        \\pub fn b(held: Vec<(u8, Node)>) -> Vec<u8> {
        \\    held.iter().filter(|(_, node)| node.go() > 1).map(|held| held.1.go()).collect()
        \\}
        \\pub fn c(held: &[Node], more: &[Node]) -> u8 {
        \\    let mut sum = 0;
        \\    for (one, (place, two)) in held.iter().zip(more.iter().enumerate()) {
        \\        sum += one.go() + two.go() + place as u8;
        \\    }
        \\    held.iter().fold(sum, |sum, node| sum + node.go())
        \\}
        \\pub fn d(held: &mut [Node]) {
        \\    held.sort_by_key(|node| node.go());
        \\    held.sort_by(|one, two| one.go().cmp(&two.go()));
        \\}
        \\pub fn e(held: Option<Node>) -> u8 { held.as_ref().map_or(0, |node| node.go()) }
        \\pub fn f(held: Vec<Node>) -> u8 {
        \\    let mut all = Vec::new();
        \\    for node in held { all.push(node); }
        \\    all.iter().for_each(|node| { node.go(); });
        \\    std::thread::spawn(move || all[0].go()).join().unwrap()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{ 0, 0 },
        &.{ 0, 0, 0 },
        &.{ 0, 0, 0 },
        &.{0},
        &.{ 0, 0 },
    });
}

test "a rust comparison with a number takes the impl for the number" {
    const source =
        \\pub struct Held(pub u8);
        \\#[derive(PartialEq)]
        \\pub struct Plain(pub u8);
        \\impl PartialEq for Held { fn eq(&self, other: &Held) -> bool { self.eq(&other.0) } }
        \\impl PartialEq<u8> for Held { fn eq(&self, other: &u8) -> bool { self.0 == *other } }
        \\impl PartialEq<u16> for Plain {
        \\    fn eq(&self, other: &u16) -> bool { *other > 9 && self.eq(&Plain(*other as u8)) }
        \\}
        \\pub fn a(one: Held) -> bool { one.eq(&1) && one.eq(&one) }
        \\pub fn b(two: Plain) -> bool { two.eq(&2) && two.eq(&two) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{},
        &.{},
        &.{ 1, 0 },
        &.{2},
    });
}

test "a rust conversion into a number has an edge only for a type of the file" {
    const source =
        \\pub struct Held(pub u8);
        \\impl Held { pub fn wide(&self) -> u32 { u32::from(self.0) + u32::from(self.0) } }
        \\impl From<Held> for u32 { fn from(held: Held) -> u32 { held.wide() + u32::from(held.0) } }
        \\impl From<Held> for u16 { fn from(held: Held) -> u16 { u32::from(held) as u16 } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{1},
    });
}

test "a rust conversion of a type from another file takes no impl of this file" {
    const source =
        \\use crate::{Hwba, Lcha, Other};
        \\pub struct Okhwba(pub f32);
        \\pub struct Okhsva(pub f32);
        \\impl From<Okhwba> for Okhsva { fn from(Okhwba(x): Okhwba) -> Self { Okhsva(x) } }
        \\impl From<Okhsva> for Okhwba { fn from(Okhsva(x): Okhsva) -> Self { Okhwba(x) } }
        \\impl From<Hwba> for Okhwba { fn from(value: Hwba) -> Self { Okhsva::from(value).into() } }
        \\impl From<Okhwba> for Hwba {
        \\    fn from(value: Okhwba) -> Self { Okhsva::from(value).into() }
        \\}
        \\impl From<Lcha> for Okhwba { fn from(value: Lcha) -> Self { Other::from(value).into() } }
        \\pub fn all(one: Lcha, two: Hwba) -> [Okhwba; 2] { [Okhwba::from(one), Okhwba::from(two)] }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{ 4, 2 },
    });
}

test "a rust conversion of the standard library has no edge" {
    const source =
        \\pub struct Size(pub u32);
        \\impl TryFrom<Size> for char {
        \\    type Error = ();
        \\    fn try_from(held: Size) -> Result<char, ()> { char::try_from(held.0).map_err(|_| ()) }
        \\}
        \\impl From<Size> for Vec<u8> {
        \\    fn from(held: Size) -> Vec<u8> { Vec::from([held.0 as u8]) }
        \\}
        \\impl From<[u8; 2]> for Size {
        \\    fn from(held: [u8; 2]) -> Size { Size(u16::from_be_bytes(held).into()) }
        \\}
        \\pub fn a(held: Size) -> Vec<u8> { Vec::from(held) }
        \\pub fn b(held: Size) -> Option<char> { held.try_into().ok() }
        \\pub fn c(held: u32) -> Option<char> { char::try_from(held).ok() }
        \\pub fn d() -> Size { Size::from([1, 2]) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{},
        &.{2},
    });
}

test "a rust conversion picks the impl for the type of its argument" {
    const source =
        \\use std::collections::HashSet;
        \\pub struct Bag(pub Vec<u8>);
        \\impl Extend<u8> for Bag {
        \\    fn extend<I: IntoIterator<Item = u8>>(&mut self, held: I) {
        \\        for one in held { self.0.push(one); }
        \\    }
        \\}
        \\impl<'a> Extend<&'a u8> for Bag {
        \\    fn extend<I: IntoIterator<Item = &'a u8>>(&mut self, held: I) {
        \\        self.extend(held.into_iter().cloned())
        \\    }
        \\}
        \\impl From<Vec<u8>> for Bag { fn from(held: Vec<u8>) -> Self { Bag(held) } }
        \\impl From<&[u8]> for Bag { fn from(held: &[u8]) -> Self { Self::from(held.to_vec()) } }
        \\impl From<&str> for Bag { fn from(held: &str) -> Self { Bag::from(held.as_bytes()) } }
        \\impl From<String> for Bag { fn from(held: String) -> Self { Bag::from(held.as_str()) } }
        \\impl From<HashSet<u8>> for Bag {
        \\    fn from(held: HashSet<u8>) -> Self {
        \\        Bag::from(held.into_iter().collect::<Vec<u8>>())
        \\    }
        \\}
        \\pub fn all(held: Vec<u8>, text: &str) -> Bag {
        \\    let mut bag = Bag::from(held.clone());
        \\    bag.extend(held.iter());
        \\    bag.extend(held);
        \\    bag.extend(vec![1u8, 2]);
        \\    let other = Bag::from(text);
        \\    bag.extend(other.0);
        \\    Bag::from(text.to_string())
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{},
        &.{2},
        &.{3},
        &.{4},
        &.{2},
        &.{ 2, 1, 0, 0, 4, 0, 5 },
    });
}

test "a rust conversion with an argument of an unknown type has no edge" {
    const source =
        \\use far::Far;
        \\pub mod far { pub use far_away::Far; }
        \\pub struct Node(pub u8);
        \\pub struct Size(pub u8);
        \\impl From<Node> for Size { fn from(held: Node) -> Self { Size(held.0) } }
        \\impl From<Far> for Size { fn from(held: Far) -> Self { Size::from(Node(held.byte())) } }
        \\pub fn a(node: Node) -> Size { Size::from(node) }
        \\pub fn b(held: far_away::Other) -> Size { Size::from(held.inner()) }
        \\pub fn c(held: Far) -> Size { Size::from(held) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{},
        &.{1},
    });
}

test "a rust default method runs where the type has none of its own" {
    const source =
        \\pub trait Twice {
        \\    fn once(&self) -> u8;
        \\    fn twice(&self) -> u8 { self.once() + self.once() }
        \\    fn made() -> u8 where Self: Sized { 1 }
        \\}
        \\pub struct Node(pub u8);
        \\pub struct Other;
        \\impl Twice for Node { fn once(&self) -> u8 { self.0 } }
        \\impl Twice for Other {
        \\    fn once(&self) -> u8 { 1 }
        \\    fn twice(&self) -> u8 { 2 }
        \\    fn made() -> u8 { 3 }
        \\}
        \\pub fn a(node: &Node, other: Other) -> u8 { node.twice() + other.twice() + node.once() }
        \\pub fn b<T: Twice>(held: T) -> u8 { held.twice() + T::made() }
        \\pub fn c(held: &dyn Twice) -> u8 { held.twice() }
        \\pub fn d(held: Vec<Node>) -> u8 { held[0].twice() + Node::made() + Other::made() }
        \\pub fn e(node: &Node) -> u8 { Twice::twice(node) + <Node as Twice>::made() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{ 0, 0 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 1, 5, 3 },
        &.{ 1, 2 },
        &.{1},
        &.{ 1, 2, 6 },
        &.{ 1, 2 },
    });
}

test "a rust downcast gives the type written after its name" {
    const source =
        \\use std::any::Any;
        \\use std::error::Error;
        \\use std::fmt::{Display, Formatter, Result as Shown};
        \\#[derive(Debug)]
        \\pub struct Failure(pub u8);
        \\impl Failure { pub fn go(&self) -> u8 { self.0 } }
        \\impl Display for Failure {
        \\    fn fmt(&self, f: &mut Formatter) -> Shown { f.write_str("failure") }
        \\}
        \\impl Error for Failure {}
        \\pub trait Is { fn is(&self, other: u8) -> bool; }
        \\impl Is for Failure { fn is(&self, other: u8) -> bool { self.go() == other } }
        \\pub fn a(held: &dyn Any) -> u8 { held.downcast_ref::<Failure>().map_or(0, Failure::go) }
        \\pub fn b(held: Box<dyn Any + Send>) -> u8 {
        \\    match held.downcast::<Failure>() {
        \\        Ok(held) => held.go(),
        \\        Err(held) => held.downcast_ref::<Failure>().map_or(0, |held| held.go()),
        \\    }
        \\}
        \\pub fn c(held: &(dyn Error + 'static)) -> u8 {
        \\    let mut current = held.source();
        \\    while let Some(held) = current {
        \\        if let Some(held) = held.downcast_ref::<Failure>() { return held.go(); }
        \\        current = held.source();
        \\    }
        \\    0
        \\}
        \\pub fn d() -> u8 {
        \\    let Err(held) = std::thread::spawn(|| 1).join() else { return 0 };
        \\    held.downcast_ref::<Failure>().map_or(0, |held| held.go())
        \\}
        \\pub fn e(held: &Failure) -> bool { held.is(1) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{ 0, 0 },
        &.{0},
        &.{0},
        &.{3},
    });
}

test "a rust generic type from another file takes no impl while two of them fit" {
    const source =
        \\use crate::held::Wrap;
        \\impl<T> From<T> for Wrap<T> { fn from(held: T) -> Self { Wrap(Box::new(held)) } }
        \\impl<T: Clone> From<&[T]> for Wrap<[T]> {
        \\    fn from(slice: &[T]) -> Wrap<[T]> { Wrap(Box::from(slice)) }
        \\}
        \\impl<T: Clone> From<&mut [T]> for Wrap<[T]> {
        \\    fn from(slice: &mut [T]) -> Wrap<[T]> { Self::from(&*slice) }
        \\}
        \\pub fn open(one: &[u8]) -> Wrap<[u8]> { Wrap::from(one) }
        \\pub fn written(one: &[u8]) -> Wrap<[u8]> { Wrap::<[u8]>::from(one) }
        \\pub fn sized(one: u8) -> Wrap<u8> { Wrap::from(one) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{1},
        &.{0},
    });
}

test "a rust impl for a reference or a wrapper calls the impl for the type inside" {
    const source =
        \\use std::ops::Deref;
        \\use std::pin::Pin;
        \\pub trait Reply { fn reply(self) -> u8; }
        \\impl Reply for u8 { fn reply(self) -> u8 { self } }
        \\impl<A: Reply> Reply for (A,) { fn reply(self) -> u8 { self.0.reply() } }
        \\impl<A: Reply, B: Reply> Reply for (A, B) {
        \\    fn reply(self) -> u8 { self.0.reply() + self.1.reply() }
        \\}
        \\impl<A: Reply> Reply for Option<A> {
        \\    fn reply(self) -> u8 {
        \\        match self { Some(held) => held.reply(), None => 0u8.reply() }
        \\    }
        \\}
        \\impl Reply for &str { fn reply(self) -> u8 { (1u8, Some(2u8)).reply() } }
        \\pub trait Pull { fn pull(&mut self) -> u8; }
        \\impl<P> Pull for Pin<P> where P: Deref + Unpin, P::Target: Pull + Sized {
        \\    fn pull(&mut self) -> u8 { 1 }
        \\}
        \\impl<T: Pull + ?Sized> Pull for Box<T> { fn pull(&mut self) -> u8 { (**self).pull() } }
        \\impl<T: ?Sized + Pull> Pull for &mut T { fn pull(&mut self) -> u8 { (**self).pull() } }
        \\pub struct Tree(pub u8);
        \\pub trait Visit { fn visit(&self, depth: u8) -> u8; }
        \\impl Visit for Tree { fn visit(&self, depth: u8) -> u8 { self.0 + depth } }
        \\impl Visit for &Tree { fn visit(&self, depth: u8) -> u8 { (**self).visit(depth) } }
        \\impl Visit for Box<Tree> {
        \\    fn visit(&self, depth: u8) -> u8 { self.as_ref().visit(depth) }
        \\}
        \\impl Visit for [Tree] {
        \\    fn visit(&self, depth: u8) -> u8 { self.iter().map(|tree| tree.visit(depth)).sum() }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{ 0, 0 },
        &.{ 0, 1 },
        &.{3},
        &.{},
        &.{},
        &.{6},
        &.{6},
        &.{},
        &.{},
        &.{11},
        &.{11},
        &.{11},
    });
}

test "a rust iterator of the file keeps its own methods" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub struct Bag<T> { held: Vec<T> }
        \\pub struct Iter<'a, T> { held: std::slice::Iter<'a, T> }
        \\pub struct Drain<T> { held: Vec<T> }
        \\impl<T> Bag<T> {
        \\    pub fn new() -> Self { Bag { held: Vec::new() } }
        \\    pub fn iter(&self) -> Iter<'_, T> { Iter { held: self.held.iter() } }
        \\    pub fn first(&self) -> Option<&T> { self.iter().next() }
        \\    pub fn push(&mut self, held: T) -> &mut Self { self.held.push(held); self }
        \\}
        \\impl<'a, T> Iterator for Iter<'a, T> {
        \\    type Item = &'a T;
        \\    fn next(&mut self) -> Option<&'a T> { self.held.next() }
        \\}
        \\impl<T> Drain<T> { fn rest(self) -> Vec<T> { self.held } }
        \\impl<T> Iterator for Drain<T> {
        \\    type Item = T;
        \\    fn next(&mut self) -> Option<T> { self.held.pop() }
        \\}
        \\impl<'a, T> IntoIterator for &'a Bag<T> {
        \\    type Item = &'a T;
        \\    type IntoIter = Iter<'a, T>;
        \\    fn into_iter(self) -> Iter<'a, T> { self.iter() }
        \\}
        \\impl<T> IntoIterator for Bag<T> {
        \\    type Item = T;
        \\    type IntoIter = Drain<T>;
        \\    fn into_iter(self) -> Self::IntoIter { Drain { held: self.held } }
        \\}
        \\impl<T> Extend<T> for Bag<T> {
        \\    fn extend<I: IntoIterator<Item = T>>(&mut self, held: I) {
        \\        for one in held { self.push(one); }
        \\    }
        \\}
        \\impl<T> FromIterator<T> for Bag<T> {
        \\    fn from_iter<I: IntoIterator<Item = T>>(held: I) -> Self {
        \\        let mut bag = Bag::new();
        \\        bag.extend(held);
        \\        bag
        \\    }
        \\}
        \\pub fn a(bag: &Bag<Node>) -> u8 {
        \\    let mut sum = 0;
        \\    for node in bag { sum += node.go(); }
        \\    for (place, node) in bag.into_iter().enumerate() { sum += node.go() + place as u8; }
        \\    sum + bag.first().map(|node| node.go()).unwrap_or(0)
        \\}
        \\pub fn b(bag: Bag<Node>, more: Vec<Node>) -> u8 {
        \\    let mut other: Bag<Node> = more.into_iter().collect();
        \\    other.push(Node(1)).push(Node(2)).extend(bag);
        \\    let mut rest = other.into_iter();
        \\    rest.next().unwrap().go() + rest.rest()[0].go()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 2, 5 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
        &.{4},
        &.{ 1, 10 },
        &.{ 0, 8, 0, 3, 0 },
        &.{ 4, 4, 10, 9, 0, 7, 0, 6 },
    });
}

test "a rust method of a trait counts only where the trait is in scope" {
    const source =
        \\pub struct Node(pub u8);
        \\pub mod ext {
        \\    pub trait Step { fn next(&self) -> u8 { 1 } }
        \\    impl<T: ?Sized> Step for T {}
        \\    pub fn inside(held: &super::Node) -> u8 { held.next() }
        \\}
        \\impl Iterator for Node { type Item = u8; fn next(&mut self) -> Option<u8> { None } }
        \\pub fn a(node: &mut Node) -> Option<u8> { node.next() }
        \\pub fn b(node: &Node) -> u8 { use ext::Step; node.next() }
        \\pub fn c(node: &Node) -> u8 { use ext::*; (&node).next() }
        \\pub fn d(node: &Node) -> u8 { ext::Step::next(node) }
        \\pub mod named { use super::ext::Step as _; pub fn e(held: &str) -> u8 { held.next() } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{},
        &.{2},
        &.{0},
        &.{0},
        &.{0},
        &.{0},
    });
}

test "a rust method of a trait impl calls itself in each form of the receiver" {
    const source =
        \\#[derive(Clone)]
        \\pub struct Tree(pub u32);
        \\pub type Link<'a> = &'a Tree;
        \\pub struct Pair<Item> { pub held: Item }
        \\pub fn made() -> Tree { Tree(3) }
        \\pub trait Visit { fn visit(&self, depth: u8) -> u8; }
        \\pub mod owned {
        \\    use super::{made, Link, Pair, Tree, Visit};
        \\    impl Visit for Tree {
        \\        fn visit(&self, depth: u8) -> u8 {
        \\            if depth == 0 { return self.clone().visit(1); }
        \\            let link: Link = self;
        \\            let pair: Pair<Tree> = Pair { held: Tree(3) };
        \\            let trees = [Tree(4)];
        \\            let boxed = Box::new(Tree(5));
        \\            let held = Visit::visit(self, depth - 1) + (*link).visit(depth - 1);
        \\            let kept = pair.held.visit(depth - 1) + Tree(3).visit(depth - 1);
        \\            held + kept + trees[0].visit(1) + (*boxed).visit(1) + made().visit(1)
        \\        }
        \\    }
        \\    impl Visit for &&Tree { fn visit(&self, depth: u8) -> u8 { (***self).visit(depth) } }
        \\}
        \\pub mod borrowed {
        \\    use super::{Tree, Visit};
        \\    impl Visit for &Tree {
        \\        fn visit(&self, depth: u8) -> u8 {
        \\            if depth == 0 { return Tree(3).visit(1); }
        \\            <&Tree as Visit>::visit(self, depth - 1)
        \\        }
        \\    }
        \\    impl Visit for &mut Tree {
        \\        fn visit(&self, depth: u8) -> u8 {
        \\            if depth == 0 { 0 } else { self.visit(depth - 1) }
        \\        }
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 2, 2, 2, 2, 2, 2, 2, 0, 2 },
        &.{2},
        &.{ 2, 4 },
        &.{5},
    });
}

test "a rust method that a trait impl repeats calls itself only with its own arguments" {
    const source =
        \\pub struct Simd<T, const N: usize>(pub [T; N]);
        \\pub trait Scale<T> { fn scale(&self, by: T) -> f64; }
        \\impl Scale<f64> for Simd<f64, 2> { fn scale(&self, by: f64) -> f64 { by } }
        \\impl Scale<u8> for Simd<f64, 2> {
        \\    fn scale(&self, by: u8) -> f64 { self.scale(f64::from(by)) }
        \\}
        \\impl Scale<&str> for Simd<f64, 2> {
        \\    fn scale(&self, by: &str) -> f64 { self.scale(by.len() as u8) }
        \\}
        \\impl Scale<i8> for Simd<f64, 2> {
        \\    fn scale(&self, by: i8) -> f64 { if by > 0 { self.scale(by - 1) } else { 0.0 } }
        \\}
        \\pub fn scaled(held: &Simd<f64, 2>) -> f64 {
        \\    held.scale(1.0) + held.scale(1u8) + held.scale("a") + Scale::scale(held, 2u8)
        \\        + <Simd<f64, 2> as Scale<f64>>::scale(held, 1.0)
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{2},
        &.{4},
        &.{ 1, 2, 3, 2, 1 },
    });
}

test "a rust number literal takes the type of the one impl that fits" {
    const source =
        \\pub struct Total(pub u64);
        \\impl Extend<u32> for Total {
        \\    fn extend<T: IntoIterator<Item = u32>>(&mut self, held: T) {
        \\        for one in held { self.push(one) }
        \\    }
        \\}
        \\impl Total { pub fn push(&mut self, one: u32) { self.extend([one]); } }
        \\impl From<[u16; 2]> for Total {
        \\    fn from(held: [u16; 2]) -> Self { Total(held[0] as u64) }
        \\}
        \\pub fn all() -> Total {
        \\    let mut total = Total::from([1, 2]);
        \\    total.extend([10, 11]);
        \\    total.extend(vec![12, 13]);
        \\    total
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{0},
        &.{},
        &.{ 2, 0, 0 },
    });
}

test "a rust operator between several impls follows its operands" {
    const source =
        \\use std::ops::{Add, Mul};
        \\#[derive(Clone, Copy)]
        \\pub struct Vec2 { pub x: f32, pub y: f32 }
        \\impl Vec2 {
        \\    pub fn new(x: f32, y: f32) -> Self { Self { x, y } }
        \\    pub fn lerp(self, other: Self, by: f32) -> Self { Vec2::new(other.x + by, self.y) }
        \\}
        \\impl Add for Vec2 {
        \\    type Output = Vec2;
        \\    fn add(self, other: Vec2) -> Vec2 { Vec2::new(self.x + other.x, self.y + other.y) }
        \\}
        \\impl Add<f32> for Vec2 {
        \\    type Output = Vec2;
        \\    fn add(self, other: f32) -> Vec2 { self.add(Vec2::new(other, other)) }
        \\}
        \\impl Mul<Vec2> for f32 {
        \\    type Output = Vec2;
        \\    fn mul(self, by: Vec2) -> Vec2 { by.mul(self) }
        \\}
        \\impl Mul<f32> for Vec2 {
        \\    type Output = Vec2;
        \\    fn mul(self, by: f32) -> Vec2 { self.mul(by) }
        \\}
        \\impl Mul<i8> for Vec2 { type Output = f32; fn mul(self, _: i8) -> f32 { self.y } }
        \\pub fn a(one: Vec2, two: Vec2) -> Vec2 { (one + 1.0).lerp(two, 0.5) }
        \\pub fn b(one: Vec2, two: Vec2) -> Vec2 { (2.0 * one).lerp(two, one * 1i8) }
        \\pub fn c(one: Vec2, two: Vec2) -> Vec2 { one.add(1.0).add(two).lerp(two, one.mul(2i8)) }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{ 2, 0 },
        &.{5},
        &.{5},
        &.{},
        &.{1},
        &.{1},
        &.{ 1, 2, 3, 6 },
    });
}

test "a rust operator gives the type that its impl names" {
    const source =
        \\use std::ops::{Add, Mul, Neg};
        \\pub struct Point(pub i32);
        \\pub struct Far(pub i32);
        \\impl Point { pub fn go(&self) -> i32 { self.0 } }
        \\impl Far { pub fn go(&self) -> i32 { self.0 } }
        \\impl Add for Point {
        \\    type Output = Point;
        \\    fn add(self, other: Point) -> Point { Point(other.0) }
        \\}
        \\impl Mul<i32> for Point { type Output = Far; fn mul(self, by: i32) -> Far { Far(by) } }
        \\impl Neg for Far { type Output = Point; fn neg(self) -> Point { Point(-self.0) } }
        \\pub fn a(one: Point, two: Point, three: Point) -> i32 {
        \\    (one + two).go() + (three * 2).go() + (-Far(1)).go()
        \\}
        \\pub fn b(one: Point) -> i32 { let far = one * 2; let near = -far; near.go() }
        \\pub fn c(one: i32, two: Point) -> i32 { (one + 1 + two.go()).abs() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 0, 1, 0 },
        &.{0},
        &.{0},
    });
}

test "a rust owned form is the type that ToOwned names" {
    const source =
        \\use std::path::{Path, PathBuf};
        \\pub struct Held(pub u32);
        \\impl From<PathBuf> for Held { fn from(_: PathBuf) -> Self { Held(1) } }
        \\impl From<String> for Held { fn from(_: String) -> Self { Held(2) } }
        \\impl From<Vec<u8>> for Held { fn from(_: Vec<u8>) -> Self { Held(3) } }
        \\pub fn all(path: &Path, text: &str, bytes: &[u8]) -> [Held; 3] {
        \\    let owned = Held::from(path.to_owned());
        \\    [owned, Held::from(text.to_owned()), Held::from(bytes.to_owned())]
        \\}
        \\pub struct Whole(pub [u32]);
        \\pub struct Kept(pub Vec<u32>);
        \\impl Kept { pub fn go(&self) -> u32 { self.0.len() as u32 } }
        \\impl Whole { pub fn go(&self) -> u32 { self.0.len() as u32 } }
        \\impl std::borrow::Borrow<Whole> for Kept { fn borrow(&self) -> &Whole { panic!() } }
        \\impl ToOwned for Whole {
        \\    type Owned = Kept;
        \\    fn to_owned(&self) -> Kept { Kept(self.0.to_vec()) }
        \\}
        \\pub fn owned(held: std::borrow::Cow<'_, Whole>, whole: &Whole) -> u32 {
        \\    held.go() + held.into_owned().go() + whole.to_owned().go()
        \\}
        \\pub fn named<T: ToOwned<Owned = Kept> + ?Sized>(held: &T) -> u32 { held.to_owned().go() }
        \\pub struct Secret<T>(pub T);
        \\impl<T> From<T> for Secret<T> { fn from(held: T) -> Self { Secret(held) } }
        \\impl<T: ToOwned + ?Sized> Secret<&T> {
        \\    pub fn to_owned(&self) -> Secret<<T as ToOwned>::Owned> {
        \\        Secret::from(self.0.to_owned())
        \\    }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1, 2 },
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 5, 4, 4, 7 },
        &.{4},
        &.{},
        &.{10},
    });
}

test "a rust reexport under a new name is followed" {
    const source =
        \\pub mod system {
        \\    pub mod inner {
        \\        pub fn free() -> u8 { 1 }
        \\        pub struct Held;
        \\        impl Held { pub fn go(&self) -> u8 { 2 } }
        \\    }
        \\    pub use self::inner::free as released;
        \\    pub use self::inner::Held as Kept;
        \\}
        \\pub use system::released as gone;
        \\pub fn a() -> u8 { system::released() + gone() + self::gone() }
        \\pub fn b(held: &system::Kept) -> u8 { held.go() + system::Kept.go() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 0, 0 },
        &.{ 1, 1 },
    });
}

test "a rust result of another crate gives the type of its value" {
    const source =
        \\pub mod inner {
        \\    use far_away::Result;
        \\    pub struct Node(pub u32);
        \\    impl Node { pub fn go(&self) -> u32 { self.0 } }
        \\    fn made(held: u32) -> Result<Node> { Ok(Node(held)) }
        \\    fn many(held: &[u32]) -> Result<Vec<Node>> {
        \\        held.iter().map(|one| made(*one)).collect()
        \\    }
        \\    pub fn direct() -> Result<u32> { Ok(made(1)?.go() + many(&[1])?[0].go()) }
        \\    pub fn mapped() -> Result<u32> { made(1).map(|node| node.go()) }
        \\    pub fn matched() -> u32 {
        \\        let Ok(node) = made(1) else { return 0; };
        \\        match made(2) { Ok(other) => other.go() + node.go(), Err(_) => 0 }
        \\    }
        \\    pub async fn later() -> Result<Node> { made(1) }
        \\    pub async fn awaited() -> Result<u32> { Ok(later().await?.go()) }
        \\}
        \\pub mod renamed {
        \\    use far_away::Fallible;
        \\    pub struct Node(pub u32);
        \\    impl Node { pub fn go(&self) -> u32 { self.0 } }
        \\    fn made(held: u32) -> Fallible<Node> { Ok(Node(held)) }
        \\    pub fn direct() -> Fallible<u32> { Ok(made(1)?.go()) }
        \\    pub fn matched() -> u32 { if let Ok(node) = made(1) { node.go() } else { 0 } }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{ 0, 1, 0, 2 },
        &.{ 1, 0 },
        &.{ 1, 1, 0, 0 },
        &.{1},
        &.{ 0, 6 },
        &.{},
        &.{},
        &.{ 8, 9 },
        &.{ 9, 8 },
    });
}

test "a rust std method gives the type written after its name" {
    const source =
        \\use std::collections::HashMap;
        \\use std::iter::Sum;
        \\use std::str::FromStr;
        \\pub struct Node(pub u8);
        \\pub struct Total(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\impl Total { pub fn go(&self) -> u8 { self.0 } }
        \\impl Sum<Node> for Total {
        \\    fn sum<I: Iterator<Item = Node>>(all: I) -> Total { Total(all.map(|a| a.0).sum()) }
        \\}
        \\impl FromStr for Node {
        \\    type Err = ();
        \\    fn from_str(_: &str) -> Result<Node, ()> { Err(()) }
        \\}
        \\pub fn a(list: Vec<Node>) -> u8 { list.into_iter().collect::<Vec<_>>()[0].go() }
        \\pub fn b(list: Vec<Node>) -> u8 { list.into_iter().sum::<Total>().go() }
        \\pub fn c(text: &str) -> u8 { text.parse::<Node>().map_or(0, |node| node.go()) }
        \\pub fn d(list: Vec<Node>) -> u8 {
        \\    let (few, many) = list.into_iter().partition::<Vec<_>, _>(|node| node.go() > 3);
        \\    let held = few.into_iter().map(|node| (node.go(), node)).collect::<HashMap<_, _>>();
        \\    held[&1].go() + many[0].go()
        \\}
        \\pub fn e(held: *const u8) -> u8 { unsafe { (*held.cast::<Node>()).go() } }
        \\pub fn f(list: Vec<Option<Node>>) -> u8 {
        \\    let held = list.into_iter().collect::<Option<Box<[_]>>>();
        \\    held.unwrap()[0].go() + std::iter::empty::<Node>().map(|node| node.go()).sum::<u8>()
        \\}
        \\pub fn g() -> u8 {
        \\    Ok::<Node, Total>(Node(1)).map_or_else(|all| all.go(), |node| node.go())
        \\}
        \\pub fn h(list: Vec<Node>) -> u8 { Iterator::collect::<Vec<_>>(list.into_iter())[0].go() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{1},
        &.{0},
        &.{ 0, 0, 0, 0 },
        &.{0},
        &.{ 0, 0 },
        &.{ 1, 0 },
        &.{0},
    });
}

test "a rust std method runs where a trait of the file repeats its name" {
    const source =
        \\use std::collections::BTreeSet;
        \\pub trait Bag: Sized {
        \\    fn new() -> Self;
        \\    fn len(&self) -> usize;
        \\    fn remove(&mut self, held: u8) -> bool;
        \\    fn sized(count: usize) -> Self { let _ = count; Self::new() }
        \\}
        \\impl Bag for BTreeSet<u8> {
        \\    fn new() -> Self { Self::new() }
        \\    fn len(&self) -> usize { self.len() }
        \\    fn remove(&mut self, held: u8) -> bool { self.remove(&held) }
        \\}
        \\impl Bag for Vec<u8> {
        \\    fn new() -> Self { Vec::new() }
        \\    fn len(&self) -> usize { Vec::len(self) + Bag::len(self) }
        \\    fn remove(&mut self, held: u8) -> bool {
        \\        let at = self.len() - 1;
        \\        self.remove(at) == held
        \\    }
        \\}
        \\pub trait Ops { fn wrapping_add(self, other: Self) -> Self; fn twice(self) -> Self; }
        \\impl Ops for u64 {
        \\    fn wrapping_add(self, other: Self) -> Self { self.wrapping_add(other) }
        \\    fn twice(self) -> Self { Ops::wrapping_add(self, self) }
        \\}
        \\pub struct Span { start: usize, end: usize }
        \\impl Span {
        \\    fn len(&self) -> usize { self.end - self.start }
        \\    fn take(&mut self) -> usize { self.len() + (*self).len() }
        \\}
        \\impl Iterator for Span { type Item = u8; fn next(&mut self) -> Option<u8> { None } }
        \\impl ExactSizeIterator for Span { fn len(&self) -> usize { self.len() } }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{8},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{12},
        &.{},
        &.{14},
        &.{},
        &.{14},
    });
}

test "a rust std type takes an impl of the file only for an argument of the file" {
    const source =
        \\use far_away::{Many, Text};
        \\use std::ops::Mul;
        \\pub struct Id(pub String);
        \\impl Id { pub fn text(&self) -> &str { &self.0 } }
        \\impl PartialEq<Id> for str {
        \\    fn eq(&self, other: &Id) -> bool { PartialEq::eq(self, other.text()) }
        \\}
        \\impl PartialEq<Text> for Id {
        \\    fn eq(&self, other: &Text) -> bool { PartialEq::eq(self.text(), other.text()) }
        \\}
        \\impl From<Id> for String { fn from(held: Id) -> String { String::from(held.text()) } }
        \\pub struct Part<T>([T]);
        \\impl<T: PartialEq<U>, U> PartialEq<Part<U>> for [T] {
        \\    fn eq(&self, other: &Part<U>) -> bool { self.eq(&other.0) }
        \\}
        \\impl<T: PartialEq<U>, U> PartialEq<Many<U>> for Part<T> {
        \\    fn eq(&self, other: &Many<U>) -> bool { self.0.eq(other.list()) }
        \\}
        \\pub struct Wide(pub f32);
        \\impl Wide { pub fn go(&self) -> f32 { self.0 } }
        \\impl Mul<Wide> for f32 {
        \\    type Output = Wide;
        \\    fn mul(self, other: Wide) -> Wide { Wide(self.mul(other.0)) }
        \\}
        \\pub fn open(one: &str, two: f32, held: &Text) -> (bool, f32, String) {
        \\    (one.eq(held.text()), two.mul(held.size()), String::from(held.text()))
        \\}
        \\pub fn known(one: &str, two: f32, held: Id) -> (bool, f32, String) {
        \\    (one.eq(&held), two.mul(Wide(two)).go(), String::from(held))
        \\}
        \\pub fn list(one: &[u8], two: &Part<u8>, held: &Many<u8>) -> bool {
        \\    one.eq(two) && one.eq(&held.0)
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{0},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 1, 6, 7, 3 },
        &.{4},
    });
}

test "a rust trait object keeps the methods of its own impl" {
    const source =
        \\use std::any::{Any, TypeId};
        \\pub struct Node(pub u32);
        \\impl Node { pub fn go(&self) -> u32 { self.0 } }
        \\pub trait Reflect: Any {
        \\    fn as_any(&self) -> &dyn Any;
        \\    fn into_any(self: Box<Self>) -> Box<dyn Any>;
        \\}
        \\impl dyn Reflect {
        \\    pub fn is<T: Any>(&self) -> bool { self.as_any().type_id() == TypeId::of::<T>() }
        \\    pub fn taken<T: Any>(self: Box<dyn Reflect>) -> Result<Box<T>, Box<dyn Reflect>> {
        \\        if self.is::<T>() { Ok(self.into_any().downcast().unwrap()) } else { Err(self) }
        \\    }
        \\}
        \\pub fn all(held: Box<dyn Reflect>, any: &(dyn Any + Send)) -> u32 {
        \\    let one = any.downcast_ref::<Node>().unwrap().go();
        \\    if held.is::<Node>() { one + held.taken::<Node>().ok().unwrap().go() } else { one }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{ 3, 2 },
        &.{ 0, 3, 0, 4 },
    });
}

test "a rust trait stays in scope behind another item of its name" {
    const source =
        \\pub struct Node(pub u8);
        \\pub trait Step { fn step(&self) -> u8; }
        \\impl Step for Node { fn step(&self) -> u8 { 1 } }
        \\pub mod other {
        \\    pub trait Walk { fn walk(&self) -> u8 { 2 } }
        \\    impl Walk for super::Node {}
        \\}
        \\pub fn a(node: &Node) -> u8 { struct Step; let _ = Step; node.step() }
        \\pub fn b<Step>(node: &Node, _held: Step) -> u8 { node.step() }
        \\pub fn c(list: &[Node]) -> u8 {
        \\    let mut sum = 0;
        \\    for node in list.iter().filter(|node| node.0 > 1) {
        \\        use other::Walk;
        \\        sum += node.walk();
        \\    }
        \\    sum
        \\}
        \\pub fn d(node: Option<&Node>) -> u8 {
        \\    if let Some(node) = node.filter(|node| node.0 > 1) {
        \\        use other::Walk as _;
        \\        return node.walk();
        \\    }
        \\    0
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{1},
        &.{2},
        &.{2},
    });
}

test "a rust type parameter of a for binder leaves the calls around it alone" {
    const source =
        \\pub struct Node(pub u8);
        \\impl Node { pub fn go(&self) -> u8 { self.0 } }
        \\pub trait Shape<T> { fn area(&self, held: T) -> Node; }
        \\pub struct Held<F>(F);
        \\pub fn bounded<F: for<T> Shape<T>>(run: F) -> u8 { run.area(1).go() }
        \\pub fn called<F>(run: F) -> u8 where F: for<T> Fn(T) -> Node { run(1).go() }
        \\pub fn headed<F>(run: F) -> u8 where for<T> F: Shape<T> { run.area(1).go() }
        \\impl<F: for<T> Shape<T>> Held<F> {
        \\    pub fn walk(&self) -> u8 { self.0.area(1).go() + self.walk() }
        \\}
        \\pub fn closed() -> u8 { let run = for<T> |_: T| -> Node { Node(1) }; run(1).go() }
        \\pub fn object(run: &dyn for<T> Shape<T>) -> u8 { run.area(1).go() }
        \\pub fn pointer(run: for<T> fn(T) -> Node) -> u8 { run(1).go() }
        \\pub fn sized<F: for<const N: usize> Shape<[u8; N]>>(run: F) -> u8 { run.area([1]).go() }
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{0},
        &.{ 0, 1 },
        &.{ 0, 1, 5 },
        &.{ 0, 7 },
        &.{},
        &.{ 0, 1 },
        &.{0},
        &.{ 0, 1 },
    });
}

test "a rust variant is a value of its enum" {
    const source =
        \\pub enum Kind { Free, Held(u8), Named { size: u8 } }
        \\impl Kind {
        \\    pub fn open(&self) -> u8 { 1 }
        \\    pub fn next(self) -> Kind { self }
        \\}
        \\pub fn a() -> u8 {
        \\    Kind::Free.open() + Kind::Held(1).open() + Kind::Named { size: 1 }.next().open()
        \\}
        \\pub fn b() -> u8 {
        \\    use Kind::*;
        \\    let held = [Free, Held(2)];
        \\    held[0].open() + held.iter().map(|kind| kind.open()).sum::<u8>() + Free.next().open()
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{ 0, 0, 0, 1 },
        &.{ 0, 0, 0, 1 },
    });
}

test "a rust where clause on a type of the file leaves its impl the target" {
    const source =
        \\pub struct Bad;
        \\#[derive(Debug, PartialEq)]
        \\#[cfg_attr(feature = "reflect", derive(Reflect), reflect(Clone, Default, PartialEq))]
        \\pub struct Held<S>(pub S);
        \\impl<S> Clone for Held<S> { fn clone(&self) -> Self { panic!() } }
        \\impl Default for Held<u8> { fn default() -> Self { Held(1) } }
        \\pub fn a<S>(held: &Held<S>) -> Held<S> where Held<S>: Clone, S: Clone { held.clone() }
        \\pub fn b() -> Held<u8> { Held::<u8>::default().clone() }
        \\pub struct Report<E> { pub error: E }
        \\impl<E: std::error::Error> From<E> for Report<E> {
        \\    fn from(error: E) -> Self { Report { error } }
        \\}
        \\impl<E> Report<E> where Report<E>: From<E> {
        \\    pub fn new(error: E) -> Self { Self::from(error) }
        \\}
        \\
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
        &.{ 0, 1 },
        &.{},
        &.{4},
    });
}

test "a rust function with more types than the table holds keeps no inferred call" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "pub struct Node(pub u8);\n");
    try source.appendSlice(gpa, "impl Node { pub fn go(&self) -> u8 { self.0 } }\n");
    try source.appendSlice(gpa, "pub type Wide<T> = (");

    for (0..60) |_| try source.appendSlice(gpa, "Vec<T>, ");

    try source.appendSlice(gpa, ");\npub fn before(held: &[Node]) -> u8 {\n");
    try source.appendSlice(gpa, "    held.iter().map(|one| one.go()).sum()\n}\n");
    try source.appendSlice(gpa, "pub fn wide(held: &[Node]) -> u8 {\n");

    for (0..140) |_| try source.appendSlice(gpa, "    let _: Option<Wide<u8>> = None;\n");

    try source.appendSlice(gpa, "    held.iter().map(|one| one.go()).sum()\n}\n");
    try source.appendSlice(gpa, "pub fn after(held: &[Node]) -> u8 {\n");
    try source.appendSlice(gpa, "    held.iter().map(|one| one.go()).sum()\n}\n");

    try rust_rows_expect(source.items, &.{
        &.{},
        &.{0},
        &.{},
        &.{0},
    });
}

test "a rust pattern is still read after the table of types is full" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "pub struct Node(pub u8);\n");
    try source.appendSlice(gpa, "impl Node { pub fn go(&self) -> u8 { self.0 } }\n");
    try source.appendSlice(gpa, "pub struct Pair { pub first: Node }\n");
    try source.appendSlice(gpa, "pub struct Held(pub Node);\npub type Wide = (");

    for (0..60) |_| try source.appendSlice(gpa, "Node, ");

    try source.appendSlice(gpa,
        \\);
        \\pub fn full(a: Node, b: Option<Node>, c: Pair, d: Held) -> u8 {
        \\    let count = 1;
        \\
    );

    for (0..140) |_| try source.appendSlice(gpa, "    let _: Option<Wide> = None;\n");

    try source.appendSlice(gpa,
        \\    let Some(first) = b else { return 1 };
        \\    let Pair { first: second } = c;
        \\    let Held(third) = d;
        \\    let total = count + a.go();
        \\    total + first.go() + second.go() + third.go() + Some(a).unwrap().go()
        \\}
        \\
    );

    try rust_rows_expect(source.items, &.{
        &.{},
        &.{ 0, 0, 0, 0 },
    });
}

test "a rust glob import gives way to a function that a macro declares" {
    const source =
        \\macro_rules! declare {
        \\    ($($name:ident)*) => {
        \\        $(
        \\            pub fn $name() -> u32 {
        \\                1
        \\            }
        \\        )*
        \\    };
        \\}
        \\
        \\pub fn floor() -> u32 {
        \\    2
        \\}
        \\
        \\pub fn ceil() -> u32 {
        \\    3
        \\}
        \\
        \\pub struct Held;
        \\
        \\impl Held {
        \\    pub fn go(&self) -> u32 {
        \\        4
        \\    }
        \\}
        \\
        \\pub mod sealed {
        \\    pub use super::*;
        \\
        \\    declare! { floor }
        \\
        \\    pub fn round(held: &Held) -> u32 {
        \\        floor() + ceil() + held.go()
        \\    }
        \\
        \\    pub fn paths() -> u32 {
        \\        self::floor() + self::ceil() + super::floor() + super::ceil()
        \\    }
        \\}
        \\
        \\pub mod nested {
        \\    use super::*;
        \\
        \\    pub fn round() -> u32 {
        \\        sealed::floor() + sealed::ceil() + floor() + ceil()
        \\    }
        \\}
        \\
        \\pub fn run() -> u32 {
        \\    sealed::floor() + sealed::ceil() + floor()
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 1, 2 },
        &.{ 1, 0, 1 },
        &.{ 1, 0, 1 },
        &.{ 1, 0 },
    });
}

test "a rust glob import stays open for names that a macro only reads" {
    const source =
        \\macro_rules! check {
        \\    ($name:ident, $value:expr) => {
        \\        fn $name() -> bool {
        \\            $value == 1
        \\        }
        \\    };
        \\}
        \\
        \\macro_rules! passed {
        \\    ($($item:item)*) => {
        \\        $($item)*
        \\    };
        \\}
        \\
        \\macro_rules! pair {
        \\    ($first:ident, $second:ident) => {
        \\        fn $first() -> u32 {
        \\            $second()
        \\        }
        \\    };
        \\}
        \\
        \\macro_rules! labeled {
        \\    (name: $name:ident, call: $call:ident, $($more:ident: $value:expr),*) => {
        \\        fn $name() -> u32 {
        \\            $call()
        \\        }
        \\    };
        \\}
        \\
        \\macro_rules! named {
        \\    ($name:ident) => {
        \\        named!($name, 1);
        \\    };
        \\    ($name:ident, $value:expr) => {
        \\        fn $name() -> u32 {
        \\            $value
        \\        }
        \\    };
        \\}
        \\
        \\macro_rules! munched {
        \\    () => {};
        \\    ($name:ident; $($rest:tt)*) => {
        \\        fn $name() -> u32 {
        \\            1
        \\        }
        \\
        \\        munched! { $($rest)* }
        \\    };
        \\}
        \\
        \\pub fn floor() -> u32 {
        \\    2
        \\}
        \\
        \\pub fn ceil() -> u32 {
        \\    3
        \\}
        \\
        \\pub fn round() -> u32 {
        \\    4
        \\}
        \\
        \\mod checked {
        \\    use super::*;
        \\
        \\    check!(floor_works, floor() + ceil());
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil()
        \\    }
        \\}
        \\
        \\mod items {
        \\    use super::*;
        \\
        \\    passed! {
        \\        pub fn floor() -> u32 {
        \\            ceil()
        \\        }
        \\    }
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil()
        \\    }
        \\}
        \\
        \\mod pairs {
        \\    use super::*;
        \\
        \\    pair!(floor, ceil);
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil()
        \\    }
        \\}
        \\
        \\mod labels {
        \\    use super::*;
        \\
        \\    labeled!(name: floor, call: ceil, more: round());
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil() + round()
        \\    }
        \\}
        \\
        \\mod names {
        \\    use super::*;
        \\
        \\    named!(floor);
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil()
        \\    }
        \\}
        \\
        \\mod munches {
        \\    use super::*;
        \\
        \\    munched! { floor; ceil; }
        \\
        \\    fn calls() -> u32 {
        \\        floor() + ceil() + round()
        \\    }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{1},
        &.{1},
        &.{ 1, 2 },
        &.{1},
        &.{2},
    });
}

test "a rust receiver that forwards to an outside trait has no edge" {
    const source =
        \\use crate::io::Read;
        \\use crate::sync::Arc;
        \\
        \\impl<R: Read + ?Sized> Read for &mut R {
        \\    fn read(&mut self) -> u8 {
        \\        (**self).read()
        \\    }
        \\
        \\    fn is_vectored(&self) -> bool {
        \\        (**self).is_vectored()
        \\    }
        \\}
        \\
        \\impl<R: Read + ?Sized> Read for Arc<R> {
        \\    fn read(&mut self) -> u8 {
        \\        0
        \\    }
        \\
        \\    fn is_vectored(&self) -> bool {
        \\        (&**self).is_vectored()
        \\    }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
    });
}

test "a rust method of the library wins over a method that the file adds" {
    const source =
        \\use std::ops::Index;
        \\use std::path::{Path, PathBuf};
        \\use std::process::Child;
        \\use std::task::Waker;
        \\
        \\pub trait Kill {
        \\    fn kill(&mut self) -> std::io::Result<()>;
        \\    fn stop(&mut self);
        \\}
        \\
        \\impl Kill for Child {
        \\    fn kill(&mut self) -> std::io::Result<()> {
        \\        self.kill()
        \\    }
        \\
        \\    fn stop(&mut self) {
        \\        let _ = self.kill();
        \\        self.stop()
        \\    }
        \\}
        \\
        \\pub trait Wakes {
        \\    fn wake(self);
        \\    fn wake_all(self);
        \\}
        \\
        \\impl Wakes for Waker {
        \\    fn wake(self) {
        \\        self.wake()
        \\    }
        \\
        \\    fn wake_all(self) {
        \\        self.clone().wake();
        \\        self.wake_all()
        \\    }
        \\}
        \\
        \\pub struct Node(pub PathBuf);
        \\
        \\impl Node {
        \\    fn exists(&self) -> bool {
        \\        self.0.exists() && self.0.join("a").exists()
        \\    }
        \\}
        \\
        \\impl From<&Path> for Node {
        \\    fn from(held: &Path) -> Node {
        \\        Node(held.to_path_buf())
        \\    }
        \\}
        \\
        \\impl From<PathBuf> for Node {
        \\    fn from(held: PathBuf) -> Node {
        \\        Node(held)
        \\    }
        \\}
        \\
        \\pub fn joined(path: &Path) -> Node {
        \\    Node::from(path.join("a"))
        \\}
        \\
        \\pub fn parent(path: &Path) -> Option<Node> {
        \\    path.parent().map(|held| Node::from(held))
        \\}
        \\
        \\pub struct Slot(pub usize);
        \\
        \\impl Index<Slot> for Vec<Node> {
        \\    type Output = Node;
        \\
        \\    fn index(&self, slot: Slot) -> &Node {
        \\        &self[slot.0]
        \\    }
        \\}
        \\
        \\pub fn listed(list: &Vec<Node>) -> bool {
        \\    list.index(2).exists() && list.index(2..3).is_empty()
        \\}
        \\
        \\pub fn slotted(list: &Vec<Node>, slot: Slot) -> bool {
        \\    list.index(slot).exists()
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{3},
        &.{},
        &.{},
        &.{},
        &.{7},
        &.{},
        &.{},
        &.{},
        &.{10},
        &.{9},
        &.{},
        &.{8},
        &.{ 8, 13 },
    });
}

test "a rust call has no edge when its function is in another file" {
    const source =
        \\mod far;
        \\
        \\use far::{Blue, Red};
        \\
        \\pub struct Paint;
        \\
        \\pub struct Wrapper(pub Red);
        \\
        \\impl From<Blue> for Paint {
        \\    fn from(held: Blue) -> Paint {
        \\        Paint
        \\    }
        \\}
        \\
        \\pub fn same(held: Blue) -> Paint {
        \\    Paint::from(held)
        \\}
        \\
        \\pub fn unpacked(Wrapper(held): Wrapper) -> Paint {
        \\    Paint::from(held)
        \\}
        \\
        \\pub struct Node(pub u8);
        \\
        \\pub struct Other(pub u8);
        \\
        \\impl Node {
        \\    pub fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\}
        \\
        \\impl Other {
        \\    pub fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\}
        \\
        \\pub fn first(held: <Node as far::Missing>::Out) -> u8 {
        \\    held.go()
        \\}
        \\
        \\pub fn second(held: Option<<Node as far::Missing>::Out>) -> u8 {
        \\    held.unwrap().go()
        \\}
        \\
        \\pub fn third(held: Node) -> u8 {
        \\    held.go()
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{3},
    });
}

test "a rust method has no edge when another file holds the impl for its argument" {
    const source =
        \\mod far;
        \\
        \\use far::{Blue, Outer, Red};
        \\use std::ops::Add;
        \\
        \\pub trait Paints<T> {
        \\    fn paint(&self, held: T) -> u8;
        \\}
        \\
        \\pub struct Wall;
        \\
        \\pub struct Wrapper(pub Red);
        \\
        \\impl Paints<Blue> for Wall {
        \\    fn paint(&self, held: Blue) -> u8 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Outer<Blue> for Wall {
        \\    fn outer(&self, held: Blue) -> u8 {
        \\        1
        \\    }
        \\}
        \\
        \\impl Add<Blue> for Wall {
        \\    type Output = u8;
        \\
        \\    fn add(self, held: Blue) -> u8 {
        \\        1
        \\    }
        \\}
        \\
        \\impl PartialEq<Blue> for Wall {
        \\    fn eq(&self, held: &Blue) -> bool {
        \\        true
        \\    }
        \\}
        \\
        \\impl Extend<Blue> for Wall {
        \\    fn extend<I: IntoIterator<Item = Blue>>(&mut self, held: I) {}
        \\}
        \\
        \\pub fn painted(wall: &Wall, Wrapper(held): Wrapper) -> u8 {
        \\    wall.paint(held)
        \\}
        \\
        \\pub fn outed(wall: &Wall, Wrapper(held): Wrapper) -> u8 {
        \\    wall.outer(held)
        \\}
        \\
        \\pub fn typed(wall: &Wall, Wrapper(held): Wrapper) -> u8 {
        \\    Wall::outer(wall, held)
        \\}
        \\
        \\pub fn added(wall: Wall, Wrapper(held): Wrapper) -> u8 {
        \\    wall.add(held)
        \\}
        \\
        \\pub fn same(wall: &Wall, Wrapper(held): Wrapper) -> bool {
        \\    wall.eq(&held)
        \\}
        \\
        \\pub fn extended(wall: &mut Wall, Wrapper(held): Wrapper) {
        \\    wall.extend(Some(held))
        \\}
        \\
        \\pub fn extended_by(wall: &mut Wall, Wrapper(held): Wrapper) {
        \\    wall.extend(vec![held])
        \\}
        \\
        \\pub fn painted_blue(wall: &Wall, held: Blue) -> u8 {
        \\    wall.paint(held) + wall.outer(Blue) + wall.eq(&Blue) as u8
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
        &.{},
        &.{ 1, 2, 4 },
    });
}

test "a rust argument that is coerced reaches the only impl for the type" {
    const source =
        \\use std::future::{ready, Future};
        \\use std::pin::Pin;
        \\use std::rc::Rc;
        \\use std::sync::Arc;
        \\pub trait Take<A> {
        \\    fn take(&self, held: A) -> u8;
        \\    fn twice(&self, held: A) -> u8 { 2 }
        \\}
        \\pub trait Shape {}
        \\pub struct Dot;
        \\impl Shape for Dot {}
        \\pub struct Bytes;
        \\pub struct Counted;
        \\pub struct Later;
        \\pub struct Mapped;
        \\pub struct Named;
        \\pub struct Shaped;
        \\pub struct Text;
        \\impl Take<&[u8]> for Bytes { fn take(&self, held: &[u8]) -> u8 { 1 } }
        \\impl Take<Option<Rc<dyn Shape>>> for Counted {
        \\    fn take(&self, held: Option<Rc<dyn Shape>>) -> u8 { 2 }
        \\}
        \\impl Take<Pin<Box<dyn Future<Output = u8>>>> for Later {
        \\    fn take(&self, held: Pin<Box<dyn Future<Output = u8>>>) -> u8 { 3 }
        \\}
        \\impl Take<Box<dyn Fn(u8) -> u8>> for Mapped {
        \\    fn take(&self, held: Box<dyn Fn(u8) -> u8>) -> u8 { 4 }
        \\}
        \\impl Take<fn(u8) -> u8> for Named { fn take(&self, held: fn(u8) -> u8) -> u8 { 5 } }
        \\impl Take<&dyn Shape> for Shaped { fn take(&self, held: &dyn Shape) -> u8 { 6 } }
        \\impl Take<&str> for Text { fn take(&self, held: &str) -> u8 { 7 } }
        \\fn doubled(held: u8) -> u8 { held * 2 }
        \\pub fn bytes(list: Vec<u8>, shared: Arc<[u8]>) -> u8 {
        \\    Bytes.take(&list) + Bytes.take(&[1, 2]) + Bytes.take(b"ab") + Bytes.twice(&shared)
        \\}
        \\pub fn counted(dot: Rc<Dot>) -> u8 {
        \\    Counted.take(Some(dot)) + Counted.take(None) + Counted.twice(Some(Rc::new(Dot)))
        \\}
        \\pub fn futures(held: Pin<Box<dyn Future<Output = u8>>>) -> u8 {
        \\    Later.take(Box::pin(async { 1 })) + Later.take(Box::pin(ready(1))) + Later.take(held)
        \\}
        \\pub fn mapped(base: u8) -> u8 {
        \\    Mapped.take(Box::new(move |held| held + base)) + Mapped.take(Box::new(doubled))
        \\}
        \\pub fn named() -> u8 {
        \\    Named.take(doubled) + Named.take(|held| held + 1) + Named.twice(doubled)
        \\}
        \\pub fn shaped(dot: Dot, boxed: Box<dyn Shape>) -> u8 {
        \\    Shaped.take(&dot) + Shaped.take(&*boxed) + Shaped.take(boxed.as_ref())
        \\}
        \\pub fn text(text: String, shared: Rc<String>) -> u8 {
        \\    Text.take(&text) + Text.take(&shared) + Text.take("a") + Text.twice(&text)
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
        &.{ 2, 2, 2, 1 },
        &.{ 3, 3, 1 },
        &.{ 4, 4, 4 },
        &.{ 5, 5 },
        &.{ 6, 6, 1 },
        &.{ 7, 7, 7 },
        &.{ 8, 8, 8, 1 },
    });
}

test "a rust coerced argument has no edge when another file can hold a closer impl" {
    const source =
        \\mod far;
        \\
        \\pub struct Held;
        \\
        \\pub trait Take<T> {
        \\    fn take(&self, held: T);
        \\}
        \\
        \\impl Take<&str> for Held {
        \\    fn take(&self, held: &str) {
        \\    }
        \\}
        \\
        \\pub fn coerced(held: &Held, text: String) {
        \\    held.take(&text);
        \\}
        \\
        \\pub fn exact(held: &Held, text: &str) {
        \\    held.take(text);
        \\}
        \\
        \\pub trait Reads<T: ?Sized> {
        \\    fn read(&self, held: *const T);
        \\    fn read_all(&self, held: impl IntoIterator<Item = char>);
        \\}
        \\
        \\impl Reads<str> for Held {
        \\    fn read(&self, held: *const str) {
        \\    }
        \\
        \\    fn read_all(&self, held: impl IntoIterator<Item = char>) {
        \\    }
        \\}
        \\
        \\pub fn pointed(held: &Held, text: &str) {
        \\    held.read(text);
        \\    held.read_all(['a']);
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{1},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 6, 7 },
    });
}

test "a rust conversion has no edge when another file holds the impl for its argument" {
    const source =
        \\mod far;
        \\
        \\pub struct Wall;
        \\
        \\impl From<&str> for Wall {
        \\    fn from(held: &str) -> Wall {
        \\        Wall
        \\    }
        \\}
        \\
        \\pub fn made(held: String) -> Wall {
        \\    Wall::from(&held)
        \\}
        \\
        \\pub fn written(held: &str) -> Wall {
        \\    Wall::from(held)
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{0},
    });
}

test "a rust coerced argument leaves the call to the impl for the other argument" {
    const source =
        \\mod far;
        \\use far::Red;
        \\pub struct Blue;
        \\pub struct Wall;
        \\pub trait Put<A> {
        \\    fn put<I: IntoIterator<Item = A>>(&self, name: &str, items: I) -> u8;
        \\    fn one(&self, name: &str, item: A) -> u8 { 1 }
        \\}
        \\impl Put<Blue> for Wall {
        \\    fn put<I: IntoIterator<Item = Blue>>(&self, name: &str, items: I) -> u8 { 2 }
        \\}
        \\pub fn red(wall: &Wall, name: String, held: Red) -> u8 { wall.put(&name, vec![held]) }
        \\pub fn blue(wall: &Wall, name: String, held: Blue) -> u8 { wall.put(&name, vec![held]) }
        \\pub fn one(wall: &Wall, name: String, held: Red) -> u8 { wall.one(&name, held) }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{2},
        &.{},
    });
}

test "a rust type of std keeps its own methods beside a trait of the file" {
    const source =
        \\use std::io::{BufRead, BufReader, BufWriter, Cursor, Read, Seek, SeekFrom, Write};
        \\use std::net::TcpStream;
        \\use std::ops::Index;
        \\use std::path::{Path, PathBuf};
        \\
        \\pub trait Source {
        \\    fn position(&self) -> u64;
        \\    fn into_inner(self) -> Vec<u8>;
        \\    fn get_ref(&self) -> &[u8];
        \\}
        \\
        \\impl Source for Cursor<Vec<u8>> {
        \\    fn position(&self) -> u64 {
        \\        self.position()
        \\    }
        \\
        \\    fn into_inner(self) -> Vec<u8> {
        \\        self.into_inner()
        \\    }
        \\
        \\    fn get_ref(&self) -> &[u8] {
        \\        self.get_ref()
        \\    }
        \\}
        \\
        \\pub struct Wire<S> {
        \\    reader: BufReader<S>,
        \\}
        \\
        \\impl<S: Read> Wire<S> {
        \\    fn buffer(&self) -> &[u8] {
        \\        self.reader.buffer()
        \\    }
        \\
        \\    fn capacity(&self) -> usize {
        \\        self.reader.capacity() + self.buffer().len()
        \\    }
        \\
        \\    fn read_line(&mut self) -> String {
        \\        let mut line = String::new();
        \\        self.reader.read_line(&mut line).unwrap();
        \\        line
        \\    }
        \\
        \\    fn get_ref(&self) -> &S {
        \\        self.reader.get_ref()
        \\    }
        \\}
        \\
        \\pub fn wired(stream: TcpStream) -> usize {
        \\    let wire = Wire { reader: BufReader::new(stream) };
        \\    wire.capacity()
        \\}
        \\
        \\pub struct Sink<W: Write>(BufWriter<W>);
        \\
        \\impl<W: Write> Sink<W> {
        \\    fn flush(&mut self) -> std::io::Result<()> {
        \\        self.0.flush()
        \\    }
        \\
        \\    fn write_all(&mut self, bytes: &[u8]) -> std::io::Result<()> {
        \\        self.0.write_all(bytes)?;
        \\        self.flush()
        \\    }
        \\}
        \\
        \\pub trait Rewind {
        \\    fn rewind(&mut self) -> u64;
        \\}
        \\
        \\impl<T: Seek> Rewind for T {
        \\    fn rewind(&mut self) -> u64 {
        \\        self.seek(SeekFrom::Start(0)).unwrap()
        \\    }
        \\}
        \\
        \\pub trait Joined {
        \\    fn joined(&self, name: &str) -> PathBuf;
        \\}
        \\
        \\impl Joined for Path {
        \\    fn joined(&self, name: &str) -> PathBuf {
        \\        self.join(name)
        \\    }
        \\}
        \\
        \\pub fn joined(held: &PathBuf, other: &str) -> PathBuf {
        \\    held.joined(other).joined("b")
        \\}
        \\
        \\pub struct Table(Vec<Node>);
        \\
        \\pub struct Node(u8);
        \\
        \\impl Node {
        \\    fn go(&self) -> u8 {
        \\        self.0
        \\    }
        \\}
        \\
        \\impl Index<usize> for Table {
        \\    type Output = Node;
        \\
        \\    fn index(&self, place: usize) -> &Node {
        \\        self.0.index(place)
        \\    }
        \\}
        \\
        \\pub fn indexed(table: &Table, list: &[Node]) -> u8 {
        \\    let count = list.index(1..2).len() as u8;
        \\    table.index(1).go() + list.index(1).go() + table[2].go() + count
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
        &.{6},
        &.{},
        &.{},
        &.{7},
        &.{},
        &.{11},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 16, 16 },
        &.{},
        &.{},
        &.{ 18, 19, 18, 18 },
    });
}
