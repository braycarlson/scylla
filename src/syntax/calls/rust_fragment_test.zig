const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;
const rust_rows_expect = @import("../calls_test.zig").rust_rows_expect;

const Program = struct {
    front: Front,
    scratch: Front.Scratch,

    fn init(program: *Program, gpa: std.mem.Allocator) !void {
        try program.scratch.init(gpa, &capacity, .initOne(.rust));
        errdefer program.scratch.deinit(gpa);

        try program.front.init(gpa, &capacity, .rust);
    }

    fn deinit(program: *Program, gpa: std.mem.Allocator) void {
        assert(program.front.language == .rust);
        assert(program.front.outcome != null);

        program.front.deinit(gpa);
        program.scratch.deinit(gpa);
        program.* = undefined;
    }

    fn edge_count(program: *Program, calls: *Calls) u32 {
        assert(program.front.outcome.? == .complete);
        assert(program.front.diagnostics().len == 0);

        calls.build(&program.front, &returns);

        var count: u32 = 0;

        for (calls.functions()) |*function| count += @intCast(calls.edges_of(function).len);

        assert(count == calls.edges.count());

        return count;
    }

    fn is_read(program: *Program, source: []const u8) !bool {
        assert(source.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        program.front.parse(&program.scratch, .of(.rust), source, &.{}) catch |err| switch (err) {
            error.NodesExhausted => return false,
            else => return err,
        };

        return true;
    }
};

const Room = enum { both, first, none };

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 12,
    .semantic = .{
        .binding_count_max = 1 << 8,
        .fact_count_max = 1 << 8,
        .reference_count_max = 1 << 10,
        .scope_count_max = 1 << 8,
    },
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 13,
};

const returns: Calls.Returns = .{
    .nothing_words = &.{},
    .optional_markers = &.{},
    .spelled = true,
};

const statement_count_max: u32 = 1 << 10;
const statement_count_min: u32 = 600;

fn limited(options: struct { edges: u32, functions: u32, nodes: u32 }) Calls.Capacity {
    assert(options.functions > 0);
    assert(options.nodes > 0);

    return .{
        .edge_count_max = options.edges,
        .function_count_max = options.functions,
        .node_count_max = options.nodes,
    };
}

test "a rust closure called in the arguments of a macro has an edge" {
    const source =
        \\const fn width() -> usize { 4 }
        \\fn bound() -> u32 {
        \\    let made = |value: u32| value + 1;
        \\    let kept = |value: u32| { println!("{}", made(value)); value };
        \\    assert!(made(1) < kept(2));
        \\    vec![made(3)].len() as u32
        \\}
        \\fn shadowed() -> u32 {
        \\    let made = |value: u32| value + 1;
        \\    println!("{}", { let made = 2; made });
        \\    println!("{}", [1].iter().map(|made| *made).sum::<u32>());
        \\    made(1)
        \\}
        \\fn constant() -> usize {
        \\    const WIDTH: usize = width();
        \\    const CHECKED: () = assert!(width() == 4);
        \\    static LISTED: &[bool] = &[matches!(width(), 4)];
        \\    WIDTH
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{ 2, 3, 2 },
        &.{},
        &.{2},
        &.{5},
        &.{},
        &.{ 0, 0, 0 },
    });
}

test "a rust macro of std has the calls of its arguments" {
    const source =
        \\use std::fmt::{self, Write as _};
        \\#[derive(Debug)]
        \\pub struct Tree { left: Option<Box<Tree>>, value: u32 }
        \\impl Tree {
        \\    fn depth(&self) -> u32 { println!("{}", self.value()); 1 }
        \\    fn value(&self) -> u32 { self.value }
        \\    fn root(&self) -> &Tree { self }
        \\    fn is_ok(&self) -> bool {
        \\        assert!(self.left.as_ref().map_or(true, |tree| tree.is_ok()));
        \\        true
        \\    }
        \\    fn walk(&self) -> Vec<&Tree> { vec![self.root(), self.root()] }
        \\    fn walked(&self) -> Vec<u32> { vec![self.depth(); 3] }
        \\    fn write(&self, out: &mut String) {
        \\        write!(out, "{}", self.value()).unwrap();
        \\        writeln!(out, "{} {}", self.depth(), self.value()).unwrap();
        \\    }
        \\    fn matched(&self) -> bool { matches!(self.peek(), Some(3)) }
        \\    fn peek(&self) -> Option<u32> { None }
        \\    fn asserted(&self) {
        \\        assert_eq!(self.value(), self.depth(), "{}", self.root().value());
        \\        assert_ne!(self.value(), 0);
        \\        debug_assert!(self.is_ok(), "{}", self.depth());
        \\        debug_assert_eq!(self.value(), 1);
        \\        debug_assert_ne!(self.depth(), 2);
        \\    }
        \\    fn printed(&self) {
        \\        print!("{}", self.value());
        \\        eprint!("{}", self.depth());
        \\        eprintln!("{held}", held = self.value());
        \\    }
        \\    fn failed(&self) -> ! {
        \\        if self.value() > 1 { panic!("{}", self.depth()) }
        \\        if self.value() > 2 { todo!("{}", self.depth()) }
        \\        if self.value() > 3 { unimplemented!("{}", self.depth()) }
        \\        unreachable!("{}", self.value())
        \\    }
        \\    fn again(&self, depth: u32) -> u32 { assert!(self.again(depth - 1) < depth); depth }
        \\}
        \\impl fmt::Display for Tree {
        \\    fn fmt(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
        \\        f.write_fmt(format_args!("{}:{}", self.value(), hidden(2)))
        \\    }
        \\}
        \\fn hidden(count: u32) -> u32 { assert!(hidden(count - 1) < count); count }
        \\pub trait Decode { fn decode(from: &[u8]) -> Self; fn encode(&self) -> u8; }
        \\fn decoded<T: Decode>(from: &[u8]) -> Vec<T> {
        \\    vec![T::decode(from), <T as Decode>::decode(from)]
        \\}
        \\fn encoded<T: Decode>(one: T) -> String { format!("{}", one.encode()) }
    ;

    try rust_rows_expect(source, &.{
        &.{1},
        &.{},
        &.{},
        &.{3},
        &.{ 2, 2 },
        &.{0},
        &.{ 1, 0, 1 },
        &.{8},
        &.{},
        &.{ 1, 0, 1, 2, 1, 3, 0, 1, 0 },
        &.{ 1, 0, 1 },
        &.{ 1, 0, 1, 0, 1, 0, 1 },
        &.{12},
        &.{ 1, 14 },
        &.{14},
        &.{},
        &.{},
        &.{ 15, 15 },
        &.{16},
    });
}

test "a rust macro of std keeps the types of its arguments" {
    const source =
        \\pub struct Node(u32);
        \\impl Node {
        \\    fn go(&self) -> u32 { 1 }
        \\    fn new() -> Node { Node(1) }
        \\    fn me(&self) -> &Node { self }
        \\}
        \\#[derive(Debug)]
        \\pub struct Other(u32);
        \\impl Other { fn go(&self) -> u32 { 1 } fn new() -> Other { Other(1) } }
        \\trait Go { fn goes(&self) -> u32; }
        \\impl Go for Node { fn goes(&self) -> u32 { self.go() } }
        \\impl Go for Other { fn goes(&self) -> u32 { self.go() } }
        \\fn listed() -> u32 { let list = vec![Node::new(), Node::new()]; list[0].go() }
        \\fn repeated() -> usize {
        \\    let nodes = vec![0u8; 3];
        \\    let grid = vec![[Node::new()]];
        \\    grid[0][0].go() as usize
        \\}
        \\fn iterated() -> u32 {
        \\    let mut sum = 0;
        \\    for one in vec![Other::new()] { sum += one.go(); }
        \\    sum
        \\}
        \\fn borrowed(node: &Node) -> u32 {
        \\    let list = vec![node.me()];
        \\    list.first().unwrap().go()
        \\}
        \\fn boxed() -> u32 {
        \\    let all: Vec<Box<dyn Go>> = vec![Box::new(Node::new()), Box::new(Other::new())];
        \\    all.iter().map(|one| one.goes()).sum()
        \\}
        \\fn debugged(node: &Node) -> u32 {
        \\    let made = dbg!(Other(node.go()));
        \\    made.go() + dbg!(&made).go()
        \\}
        \\fn printed(node: &Node) -> usize {
        \\    format!("{}", node.go()).len() + vec![node.go()].iter().count()
        \\}
        \\fn questioned(node: &Node) -> Option<u32> { println!("{}", some(node)?.go()); None }
        \\fn some(node: &Node) -> Option<&Node> { Some(node) }
        \\fn asked() -> bool { matches!(same::<u32, u8>(1), 1) }
        \\fn same<A, B>(value: A) -> A { value }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{3},
        &.{ 1, 1, 0 },
        &.{ 1, 0 },
        &.{ 4, 3 },
        &.{ 2, 0 },
        &.{ 1, 4, 5 },
        &.{ 0, 3, 3 },
        &.{ 0, 0 },
        &.{ 0, 16 },
        &.{},
        &.{18},
        &.{},
    });
}

test "a rust macro of std is read between each pair of delimiters" {
    const source =
        \\use std::pin::pin;
        \\use std::ptr::{addr_of, addr_of_mut};
        \\use std::task::{ready, Poll};
        \\#[derive(Debug)]
        \\pub struct Node(pub u32);
        \\impl Node {
        \\    fn go(&self) -> u32 { self.0 }
        \\    fn me(&self) -> &Node { self }
        \\    fn poll(&self) -> Poll<u32> { Poll::Ready(1) }
        \\}
        \\fn round(node: &Node) -> u32 { dbg!(node.me()).go() }
        \\fn square(node: &Node) -> u32 { dbg![node.me()].go() }
        \\fn curly(node: &Node) -> u32 { let held = dbg! { node.me() }; held.go() }
        \\fn matched(node: &Node) -> bool { matches! { node.go(), 1 | 2 } }
        \\fn readied(node: &Node) -> Poll<u32> { Poll::Ready(ready!(node.poll())) }
        \\fn pinned(node: &Node) -> u32 { *pin!(node.go()) + *std::pin::pin!(node.go()) }
        \\fn shared(list: &[u32; 4], node: &Node) -> *const u32 {
        \\    addr_of!(list[node.go() as usize])
        \\}
        \\fn exclusive(list: &mut [u32; 4], node: &Node) -> *mut u32 {
        \\    addr_of_mut!(list[node.go() as usize])
        \\}
        \\fn empty() { dbg![]; dbg! {} }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 0, 1 },
        &.{ 1, 0 },
        &.{0},
        &.{2},
        &.{ 0, 0 },
        &.{0},
        &.{0},
        &.{},
    });
}

test "a rust macro of the file hides the type that it declares" {
    const source =
        \\macro_rules! declare {
        \\    ($name:ident) => {
        \\        pub struct $name(pub u32);
        \\        impl $name { pub fn go(&self) -> u32 { 5 } pub fn new() -> u32 { 5 } }
        \\    };
        \\}
        \\pub struct Node(pub u32);
        \\impl Node { pub fn go(&self) -> u32 { 6 } pub fn new() -> u32 { 6 } }
        \\mod types {
        \\    use super::*;
        \\    declare!(Node);
        \\    fn go(node: &Node) -> u32 { node.go() + Node(1).go() + Node::new() }
        \\    fn upper(node: &super::Node) -> u32 { node.go() + super::Node::new() }
        \\}
        \\mod plain {
        \\    use super::*;
        \\    declare!(Other);
        \\    fn go(node: &Node) -> u32 { node.go() + Node(1).go() + Node::new() }
        \\}
        \\mod beside {
        \\    use super::*;
        \\    declare!(Node);
        \\    impl Node { fn round(&self) -> u32 { 7 } fn made() -> u32 { 8 } }
        \\    fn go(node: &Node) -> u32 { node.round() + Node::made() }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{ 0, 0, 1 },
        &.{},
        &.{},
        &.{ 5, 6 },
    });
}

test "a rust macro of the file hides the calls of its arguments" {
    const source =
        \\pub struct Node(u32);
        \\impl Node { fn go(&self) -> u32 { 1 } fn kind(&self) -> u32 { 2 } }
        \\macro_rules! vec { ($($item:tt)*) => { 0u32 }; }
        \\macro_rules! format { ($name:ident . $call:ident ()) => { String::new() }; }
        \\macro_rules! twice { ($value:expr) => { $value + $value }; }
        \\fn own(node: &Node) -> u32 { vec![node.go()] }
        \\fn own_format(node: &Node) -> String { format!(node.go()) }
        \\fn other(node: &Node) -> u32 { twice!(node.go()) }
        \\fn around(node: &Node) -> u32 { twice!(dbg!(node.go())) }
        \\fn std_vec(node: &Node) -> Vec<u32> { std::vec![node.go()] }
        \\fn std_format(node: &Node) -> String { ::std::format!("{}", node.go()) }
        \\fn alloc_vec(node: &Node) -> std::vec::Vec<u32> { std::vec!(node.go(), node.kind()) }
        \\mod imported {
        \\    use super::Node;
        \\    use std::{assert as check, println as print_line};
        \\    fn renamed(node: &Node) { check!(node.go() == 1); print_line!("{}", node.kind()); }
        \\}
        \\fn bracketed(node: &Node) { println!["{} {}", node.go(), node.kind()]; }
        \\fn trailing(node: &Node) { println!("{}", node.go(),); assert!(node.go() == 1,); }
        \\fn commented(node: &Node) { println!("{}", /* node.kind() */ node.go()); }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{0},
        &.{0},
        &.{ 0, 1 },
        &.{ 0, 1 },
        &.{ 0, 1 },
        &.{ 0, 0 },
        &.{0},
    });
}

test "a rust macro in a block hides the function that it declares" {
    const source =
        \\macro_rules! declare { ($name:ident) => { fn $name() -> u32 { 1 } }; }
        \\macro_rules! literal { () => { fn round() -> u32 { 7 } }; }
        \\macro_rules! value { ($name:ident) => { $name() }; }
        \\fn floor() -> u32 { 2 }
        \\fn round() -> u32 { 4 }
        \\fn named() -> u32 { declare!(floor); floor() + round() }
        \\fn nested() -> u32 { let first = { literal!(); round() + floor() }; first + round() }
        \\fn above() -> u32 { declare![floor]; { floor() + round() } }
        \\fn read() -> u32 { value!(floor); floor() + round() }
        \\fn beside() -> u32 { floor() + round() }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{ 0, 1 },
        &.{1},
        &.{ 0, 1 },
        &.{ 0, 1 },
    });
}

test "a rust macro that calls another hides what the other declares" {
    const source =
        \\macro_rules! declare { ($name:ident) => { pub fn $name() -> u32 { 1 } }; }
        \\macro_rules! literal { () => { pub fn round() -> u32 { 7 } }; }
        \\macro_rules! outer { ($($held:tt)*) => { declare! { $($held)* } }; }
        \\macro_rules! outermost { ($($held:tt)*) => { outer! { $($held)* } }; }
        \\macro_rules! passes { () => { literal!(); }; }
        \\macro_rules! value { ($name:ident) => { $name() }; }
        \\macro_rules! calls { ($name:ident) => { pub fn held() -> u32 { value!($name) } }; }
        \\pub fn floor() -> u32 { 2 }
        \\pub fn round() -> u32 { 4 }
        \\mod forwarded {
        \\    use super::*;
        \\    outer! { floor }
        \\    pub fn go() -> u32 { floor() + round() }
        \\}
        \\mod twice {
        \\    use super::*;
        \\    outermost! { floor }
        \\    pub fn go() -> u32 { floor() + round() }
        \\}
        \\mod passing {
        \\    use super::*;
        \\    passes!();
        \\    pub fn go() -> u32 { floor() + round() }
        \\}
        \\mod reading {
        \\    use super::*;
        \\    calls!(floor);
        \\    pub fn go() -> u32 { floor() + round() }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{1},
        &.{1},
        &.{0},
        &.{ 0, 1 },
    });
}

test "a rust name bound in the arguments of a macro ends there" {
    const source =
        \\pub struct Tree { names: Vec<Name> }
        \\pub struct Name(u32);
        \\impl Name { fn go(&self) -> bool { true } }
        \\impl Tree {
        \\    fn go(&self) -> bool { true }
        \\    fn first(&self) -> Option<&Name> { self.names.first() }
        \\    fn all(&self, name: &Tree) {
        \\        assert!(self.names.iter().all(|name| name.go()));
        \\        name.go();
        \\    }
        \\    fn typed(&self) {
        \\        assert!([1].iter().all(|_| (|name: &Name| name.go())(&self.names[0])));
        \\    }
        \\    fn blocked(&self, name: &Tree) {
        \\        assert!({ let name = &self.names[0]; name.go() });
        \\        assert!({ { let name = &self.names[0]; } name.go() });
        \\        assert!({ let name = &self.names[usize::from(name.go())]; true });
        \\    }
        \\    fn matched(&self, name: &Tree) {
        \\        assert!(match self.first() {
        \\            Some(name) if name.go() => name.go(),
        \\            _ => name.go(),
        \\        });
        \\        assert!(if let Some(name) = self.first() { name.go() } else { name.go() });
        \\        assert!(if name.go() && let Some(name) = self.first() && name.go() {
        \\            name.go()
        \\        } else {
        \\            false
        \\        });
        \\        assert!({ while let Some(name) = self.first() { name.go(); } name.go() });
        \\        assert!({ for name in &self.names { name.go(); } name.go() });
        \\        assert!({ let Some(name) = self.first() else { return; }; name.go() });
        \\    }
        \\    fn outside(&self, name: &Tree) {
        \\        println!("{}", { let name = &self.names[0]; 1 });
        \\        name.go();
        \\    }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 1 },
        &.{0},
        &.{ 0, 1, 1 },
        &.{ 2, 0, 0, 1, 2, 0, 1, 1, 2, 0, 0, 2, 0, 1, 0, 1, 2, 0 },
        &.{1},
    });
}

test "a rust name that a let condition binds in a macro ends with its branch" {
    const source =
        \\pub fn far() -> u32 { 1 }
        \\pub fn near() -> Option<fn() -> u32> { None }
        \\pub fn has(held: u32) -> bool { held > 0 }
        \\pub fn first() {
        \\    println!("{}", if let Some(far) = near() && has(far()) { far() } else { far() });
        \\}
        \\pub fn second() {
        \\    println!("{}", if has(far()) && let Some(far) = near() && has(far()) {
        \\        1
        \\    } else {
        \\        far()
        \\    });
        \\}
        \\pub fn both() {
        \\    println!("{}", if let Some(far) = near() && let Some(near) = Some(far) {
        \\        near()
        \\    } else {
        \\        2
        \\    });
        \\}
        \\pub fn repeated() {
        \\    println!("{}", {
        \\        let mut n = 0;
        \\        while has(far()) && let Some(far) = near() && has(far()) { n += far(); }
        \\        n
        \\    });
        \\}
        \\pub fn guarded() {
        \\    println!("{}", match near() {
        \\        Some(far) if has(far()) => far(),
        \\        None if has(far()) => far(),
        \\        Some(held) if has(far()) && let Some(far) = near() && has(far()) => far(),
        \\        Some(_) => has(far()) as u32,
        \\        None => far(),
        \\    });
        \\}
        \\pub fn chained() {
        \\    println!("{}", match near() {
        \\        Some(_) => has(far()) && has(far()) && has(far()),
        \\        None => has(far()),
        \\    });
        \\}
        \\pub fn closed(list: Vec<u32>) {
        \\    println!("{}", if let Some(held) = near() && list.iter().any(|far| has(*far)) {
        \\        far()
        \\    } else {
        \\        0
        \\    });
        \\}
        \\pub fn grouped() {
        \\    println!("{}", if (has(far()) || has(far())) && let Some(far) = near() {
        \\        far() + { far() }
        \\    } else {
        \\        { far() }
        \\    });
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 1, 2, 0 },
        &.{ 2, 0, 1, 2, 0 },
        &.{1},
        &.{ 2, 0, 1, 2 },
        &.{ 1, 2, 2, 0, 0, 2, 0, 1, 2, 2, 0, 0 },
        &.{ 1, 2, 0, 2, 0, 2, 0, 2, 0 },
        &.{ 1, 2, 0 },
        &.{ 2, 0, 2, 0, 1, 0 },
    });
}

test "a rust path in the arguments of a macro starts at the module around it" {
    const source =
        \\pub struct Node(u32);
        \\impl Node { fn go(&self) -> u32 { 1 } fn new() -> Node { Node(1) } }
        \\pub struct Other(u32);
        \\impl Other { fn go(&self) -> u32 { 1 } fn new() -> Other { Other(1) } }
        \\pub fn floor() -> u32 { 0 }
        \\mod outer {
        \\    pub fn floor() -> u32 { 1 }
        \\    pub mod inner {
        \\        pub fn floor() -> u32 { 2 }
        \\        pub fn both() -> String {
        \\            format!("{} {} {}", floor(), super::floor(), self::floor())
        \\        }
        \\    }
        \\    pub fn both() -> String { format!("{} {}", floor(), super::outer::inner::floor()) }
        \\    pub fn root() -> String { format!("{} {}", super::floor(), crate::floor()) }
        \\}
        \\use outer::floor as level;
        \\fn aliased() -> String { format!("{} {}", level(), outer::inner::both()) }
        \\fn before(node: Node) {
        \\    println!("{}", node.go());
        \\    let node = Other::new();
        \\    println!("{}", node.go());
        \\}
        \\fn block(node: &Node) {
        \\    { let node = Other::new(); println!("{}", node.go()); }
        \\    println!("{}", node.go());
        \\}
        \\fn nested() -> u32 { fn floor() -> u32 { 3 } println!("{}", floor()); 1 }
        \\fn passed(floor: fn() -> u32) -> u32 { println!("{}", floor()); 1 }
        \\fn named() { let floor = 1; println!("{floor}"); println!("{}", { floor }); }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 6, 5, 6 },
        &.{ 5, 6 },
        &.{ 4, 4 },
        &.{ 5, 7 },
        &.{ 0, 3, 2 },
        &.{ 3, 2, 0 },
        &.{14},
        &.{},
        &.{},
        &.{},
    });
}

test "a rust macro has no edges when the tables have no room for its arguments" {
    const gpa = std.testing.allocator;
    const macro = "println!(\"{}\", a(a(a(a(1)))));\n";
    const statements: [statement_count_max][5]u8 = @splat("a::a;".*);
    const written: []const u8 = @ptrCast(&statements);
    var calls: Calls = undefined;
    var program: Program = undefined;
    var seen: std.EnumSet(Room) = .empty;

    try calls.init(
        gpa,
        limited(.{ .edges = 16, .functions = 4, .nodes = capacity.node_count_max }),
    );

    defer calls.deinit(gpa);

    try program.init(gpa);
    defer program.deinit(gpa);

    for (statement_count_min..statement_count_max) |count| {
        errdefer std.debug.print("{d} statements\n", .{count});

        const source = try std.mem.concat(gpa, u8, &.{
            "fn a(v: u32) -> u32 { v }\nfn b() {\n",
            written[0 .. count * 5],
            macro,
            macro,
            "}\n",
        });

        defer gpa.free(source);

        if (!try program.is_read(source)) break;

        switch (program.edge_count(&calls)) {
            0 => seen.insert(.none),
            4 => {
                try std.testing.expect(!seen.contains(.none));

                seen.insert(.first);
            },
            8 => {
                try std.testing.expect(!seen.contains(.first));

                seen.insert(.both);
            },
            else => return error.TestUnexpectedResult,
        }
    } else return error.TestUnexpectedResult;

    try std.testing.expect(seen.eql(.full));
}

test "a rust file is read with every limit on its nodes and its macros" {
    const gpa = std.testing.allocator;
    const source =
        \\struct Held;
        \\impl Held { fn go(&self, held: u32) -> u32 { held } }
        \\fn a(v: u32) -> u32 { v }
        \\fn b(held: &Held) -> bool {
        \\    println!("{}", a(format!("{}", held.go(a(1))).len() as u32) + a(1) + a(2) + a(3));
        \\    let list = vec![a(2), held.go(3)];
        \\    matches!(a(4), 1 | 2) && list.len() == 2
        \\}
    ;

    var program: Program = undefined;

    try program.init(gpa);
    defer program.deinit(gpa);

    try std.testing.expect(try program.is_read(source));

    const nodes = program.front.node_count();

    for ([_]u32{ 3, 4, 5, 6, 8 }) |functions| {
        var most: u32 = 0;

        for (nodes..nodes * 4) |limit| {
            errdefer std.debug.print("{d} functions, {d} nodes\n", .{ functions, limit });

            var calls: Calls = undefined;

            try calls.init(
                gpa,
                limited(.{ .edges = 16, .functions = functions, .nodes = @intCast(limit) }),
            );

            defer calls.deinit(gpa);

            const count = program.edge_count(&calls);

            if (limit == nodes) try std.testing.expectEqual(0, count);

            most = @max(most, count);

            if (limit + 1 == nodes * 4) try std.testing.expectEqual(most, count);
        }

        try std.testing.expectEqual(if (functions == 3) @as(usize, 7) else 9, most);
    }
}

test "a rust macro with several arguments is read between each pair of delimiters" {
    const source =
        \\use std::fmt::Write as _;
        \\#[derive(Debug)]
        \\pub struct Node(u32);
        \\impl Node { fn go(&self) -> u32 { self.0 } fn me(&self) -> &Node { self } }
        \\#[derive(Debug)]
        \\pub struct Other(u32);
        \\impl Other { fn go(&self) -> u32 { self.0 } }
        \\fn printed(node: &Node) { println! { "{} {held}", node.go(), held = node.me().go() } }
        \\fn asserted(node: &Node) {
        \\    assert! { node.go() == 1 } assert_eq! { node.go(), 1, "{:?}", node.me() }
        \\}
        \\fn written(node: &Node, out: &mut String) { write! { out, "{}", node.go() }.unwrap(); }
        \\fn formatted(node: &Node) -> usize {
        \\    let held = format! { "{}", node.go(), };
        \\    held.len()
        \\}
        \\fn listed(node: &Node) -> u32 { let held = vec! { node.me(), node.me() }; held[0].go() }
        \\fn repeated(node: &Node) -> u32 {
        \\    let held = vec! { node.me(); 3 };
        \\    held[0].go() + vec!(node.go(); 3)[0]
        \\}
        \\fn nested(node: &Node) {
        \\    println! { "{}", format! { "{:?}", vec! { Node(node.go()) } } }
        \\}
        \\fn commented(node: &Node) { println! { /* node.me() */ "{}", node.go() /* one */ } }
        \\fn two(node: &Node) -> u32 {
        \\    let held = dbg![node.me(), Other(node.go())];
        \\    held.0.go() + held.1.go()
        \\}
        \\fn pair(node: &Node) -> u32 {
        \\    let (one, two) = dbg! { node.me(), Other(1) };
        \\    one.go() + two.go()
        \\}
        \\fn comma(node: &Node) -> u32 { dbg!(node.me(),).go() + dbg![node.me(),].go() }
        \\fn listing(node: &Node) -> u32 {
        \\    dbg!([node.me()])[0].go() + dbg!((node.me(), 1)).0.go()
        \\}
        \\fn empty() { println! {} println![]; let _held: Vec<u32> = vec! {}; }
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{ 0, 0, 1 },
        &.{ 0, 0, 1 },
        &.{0},
        &.{0},
        &.{ 1, 1, 0 },
        &.{ 1, 0, 0 },
        &.{0},
        &.{0},
        &.{ 1, 0, 0, 2 },
        &.{ 1, 0, 2 },
        &.{ 0, 1, 0, 1 },
        &.{ 0, 1, 0, 1 },
        &.{},
    });
}

test "a rust matches guard reads the names of its pattern" {
    const source =
        \\pub struct Node(u32);
        \\pub struct Other(u32);
        \\impl Node {
        \\    fn go(&self) -> u32 { self.0 }
        \\    fn is_ok(&self) -> bool { matches!(self, Node(1) if self.go() == 1) }
        \\    fn some(&self) -> Option<Node> { None }
        \\}
        \\impl Other { fn is_ok(&self) -> bool { self.0 > 0 } }
        \\pub enum Kind { One(Node), Two { held: Other, node: Node } }
        \\fn check(count: u32) -> bool { count > 1 }
        \\fn plain(node: &Node) -> bool { matches!(node.some(), Some(held) if held.is_ok()) }
        \\fn counted(node: &Node) -> bool { matches!(node.go(), count if check(count)) }
        \\fn either(node: &Node) -> bool {
        \\    matches!(node.go(), 1 | 2..=4 if node.is_ok() && check(2))
        \\}
        \\fn kinds(kind: &Kind) -> bool {
        \\    matches!(kind, Kind::One(held) if held.is_ok())
        \\        || matches! { kind, Kind::Two { held, node: one } if held.is_ok() && one.is_ok() }
        \\}
        \\fn outer(node: &Node) -> bool {
        \\    let held = Other(1);
        \\    matches!(node.some(), Some(held) if held.is_ok())
        \\        && matches![node.some(), Some(_) if held.is_ok()]
        \\}
        \\fn inner(node: &Node) -> bool {
        \\    matches!(node.some(), Some(held) if {
        \\        matches!(held.some(), Some(one) if one.is_ok() && held.is_ok())
        \\    })
        \\}
        \\fn block(node: &Node) -> bool {
        \\    matches!(node.some(), Some(held) if { let held = Other(held.go()); held.is_ok() })
        \\}
        \\fn comma(node: &Node) -> bool {
        \\    matches!(node.some(), /* a */ Some(held) /* b */ if held.is_ok(), /* c */)
        \\}
        \\fn turbofish(node: &Node) -> bool {
        \\    matches!(two::<u8, u8>(node), Some(held) if held.is_ok())
        \\}
        \\fn two<A, B>(node: &Node) -> Option<&Node> { Some(node) }
        \\fn chain(node: &Node) -> Vec<bool> {
        \\    let held = Other(1);
        \\    vec![match node.some() {
        \\        Some(one) /* a */ if let Some(held) = one.some() && held.is_ok() => held.is_ok(),
        \\        _ => held.is_ok(),
        \\    }]
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{0},
        &.{},
        &.{},
        &.{},
        &.{ 2, 1 },
        &.{ 0, 4 },
        &.{ 0, 1, 4 },
        &.{ 1, 3, 1 },
        &.{ 2, 1, 2, 3 },
        &.{ 2, 2, 1, 1 },
        &.{ 2, 0, 3 },
        &.{ 2, 1 },
        &.{ 14, 1 },
        &.{},
        &.{ 2, 2, 1, 1, 3 },
    });
}

test "the result of a rust ready, try or pin macro has a type" {
    const source =
        \\use std::pin::pin;
        \\use std::ptr::{addr_of, addr_of_mut};
        \\use std::task::{ready, Poll};
        \\pub struct Node(u32);
        \\impl Node {
        \\    fn go(&self) -> u32 { self.0 }
        \\    fn ok(&self) -> Result<Node, ()> { Err(()) }
        \\    fn poll(&self) -> Poll<Node> { Poll::Pending }
        \\    fn polled(&self) -> Poll<Result<Node, ()>> { Poll::Pending }
        \\}
        \\fn readied(node: &Node) -> Poll<u32> {
        \\    let held = ready!(node.poll());
        \\    Poll::Ready(held.go())
        \\}
        \\fn here(node: &Node) -> Poll<u32> { Poll::Ready(std::task::ready!(node.poll()).go()) }
        \\fn matched(node: &Node) -> Poll<u32> {
        \\    match ready!(node.polled()) {
        \\        Ok(held) => Poll::Ready(held.go()),
        \\        Err(()) => Poll::Pending,
        \\    }
        \\}
        \\fn tried(node: &Node) -> Result<u32, ()> { let held = r#try!(node.ok()); Ok(held.go()) }
        \\fn pinned(node: &Node) -> u32 {
        \\    let held = pin!(Node(node.go()));
        \\    held.go() + held.as_ref().go()
        \\}
        \\fn shared(node: &Node) -> u32 { let held = addr_of!(*node); unsafe { (*held).go() } }
        \\fn exclusive(node: &mut Node) -> u32 {
        \\    let held = addr_of_mut!(*node);
        \\    unsafe { (*held).go() }
        \\}
        \\mod own {
        \\    use super::Node;
        \\    pub struct Other(u32);
        \\    impl Other { fn go(&self) -> u32 { self.0 } }
        \\    macro_rules! ready { ($value:expr) => { Other($value) }; }
        \\    fn made(node: &Node) -> u32 { ready!(node.go()).go() }
        \\}
    ;

    try rust_rows_expect(source, &.{
        &.{},
        &.{},
        &.{},
        &.{},
        &.{ 2, 0 },
        &.{ 0, 2 },
        &.{ 3, 0 },
        &.{ 1, 0 },
        &.{ 0, 0, 0 },
        &.{0},
        &.{0},
        &.{},
        &.{},
    });
}
