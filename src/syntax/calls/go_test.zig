const std = @import("std");
const assert = std.debug.assert;
const Calls = @import("../calls.zig").Calls;
const Front = @import("../front.zig").Front;

const Line = struct {
    end: u32,
    start: u32,
};

const Program = struct {
    calls: Calls,
    front: Front,
    scratch: Front.Scratch,

    fn init(program: *Program, gpa: std.mem.Allocator, source: []const u8) !void {
        assert(source.len > 0);
        assert(source.len <= std.math.maxInt(u32));

        try program.scratch.init(gpa, &capacity, .initOne(.go));
        errdefer program.scratch.deinit(gpa);

        try program.front.init(gpa, &capacity, .go);
        errdefer program.front.deinit(gpa);

        try program.front.parse(&program.scratch, .of(.go), source, &.{});

        try program.calls.init(gpa, .{
            .edge_count_max = 1 << 10,
            .function_count_max = 1 << 10,
            .node_count_max = capacity.node_count_max,
        });

        program.calls.build(&program.front, &returns);
    }

    fn deinit(program: *Program, gpa: std.mem.Allocator) void {
        program.calls.deinit(gpa);
        program.front.deinit(gpa);
        program.scratch.deinit(gpa);
        program.* = undefined;
    }

    fn targets_write(program: *const Program, line: Line, out: *std.Io.Writer) !void {
        const source = program.front.source;
        const functions = program.calls.functions();

        assert(line.start <= line.end);
        assert(line.end <= source.len);

        for (functions) |*caller| {
            for (program.calls.edges_of(caller)) |edge| {
                if (edge.call.offset < line.start) continue;
                if (edge.call.offset >= line.end) continue;

                const target = &functions[edge.target];

                if (out.end > 0) try out.writeByte(' ');
                if (target.container) |owner| try out.print("{s}.", .{owner.text(source)});

                try out.writeAll(target.name.text(source));
            }
        }
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 4,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 13,
    .semantic = .{
        .binding_count_max = 1 << 10,
        .fact_count_max = 1 << 6,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 10,
    },
    .tag_count_max = 1 << 4,
    .token_count_max = 1 << 13,
};

const returns: Calls.Returns = .{
    .nothing_words = &.{},
    .optional_markers = &.{},
    .spelled = true,
};

fn targets_expect(source: []const u8) !void {
    const gpa = std.testing.allocator;

    assert(source.len > 0);

    var program: Program = undefined;

    try program.init(gpa, source);
    defer program.deinit(gpa);

    try std.testing.expect(program.front.outcome.? == .complete);
    try std.testing.expect(!program.calls.truncated.any());

    var lines = std.mem.splitScalar(u8, source, '\n');
    var start: u32 = 0;

    for (0..source.len + 1) |_| {
        const text = lines.next() orelse break;
        const end = start + @as(u32, @intCast(text.len));
        const marked = std.mem.find(u8, text, " // ");
        const expected = if (marked) |position| text[position + " // ".len ..] else "";
        var buffer: [256]u8 = undefined;
        var found: std.Io.Writer = .fixed(&buffer);

        errdefer std.debug.print("at {s}\n", .{text});

        try program.targets_write(.{ .end = end, .start = start }, &found);
        try std.testing.expectEqualStrings(expected, found.buffered());

        start = end + 1;
    }
}

test "a go call of a promoted method follows the embedded fields" {
    const source =
        \\package calls
        \\
        \\import (
        \\    "bytes"
        \\    "sync"
        \\)
        \\
        \\type Node struct {
        \\    next  *Node
        \\    value int
        \\}
        \\
        \\func (n *Node) set(v int) bool { n.value = v; return true }
        \\
        \\func (n Node) get() int { return n.value }
        \\
        \\func (n *Node) Len() int { return n.value }
        \\
        \\func (n *Node) walk(outer *Outer, depth int) int {
        \\    if depth == 0 {
        \\        return outer.Node.walk(outer, 1) // Node.walk
        \\    }
        \\
        \\    return outer.walk(outer, depth-1) // Node.walk
        \\}
        \\
        \\type Outer struct{ Node }
        \\
        \\type Pointer struct{ *Node }
        \\
        \\type Deep struct {
        \\    name string
        \\    *Outer `json:"outer"`
        \\}
        \\
        \\type Deeper struct{ Deep }
        \\
        \\func values(outer Outer, pointer *Pointer, deep Deep, deeper []Deeper) {
        \\    outer.set(1) // Node.set
        \\    outer.get() // Node.get
        \\    (&outer).set(2) // Node.set
        \\    (outer.set)(3) // Node.set
        \\    pointer.set(4) // Node.set
        \\    pointer.Node.set(5) // Node.set
        \\    deep.set(6) // Node.set
        \\    deep.Outer.set(7) // Node.set
        \\    deep.Outer.Node.set(8) // Node.set
        \\    deeper[0].set(9) // Node.set
        \\    deeper[0].Deep.get() // Node.get
        \\    defer deep.set(10) // Node.set
        \\    go deep.set(11) // Node.set
        \\}
        \\
        \\func expressions(outer *Outer) {
        \\    Outer.get(*outer) // Node.get
        \\    (*Outer).set(outer, 1) // Node.set
        \\    ((*Deeper).set)(nil, 2) // Node.set
        \\}
        \\
        \\type Hidden struct {
        \\    Node
        \\    set func(v int) bool
        \\}
        \\
        \\type HiddenTwo struct {
        \\    Node
        \\    get, set func(v int) bool
        \\}
        \\
        \\type HiddenAbove struct {
        \\    Deep
        \\    Hidden
        \\}
        \\
        \\type Answered struct{ Node }
        \\
        \\func (a *Answered) set(v int) bool { return a.Node.set(v) } // Node.set
        \\
        \\type AnsweredAbove struct{ Answered }
        \\
        \\type Setter interface{ set(v int) bool }
        \\
        \\type Held struct {
        \\    Setter
        \\    Deep
        \\}
        \\
        \\func hidden(a Hidden, b HiddenTwo, c HiddenAbove, d Answered, e AnsweredAbove, f Held) {
        \\    a.set(1)
        \\    a.get() // Node.get
        \\    a.Node.set(2) // Node.set
        \\    b.set(3)
        \\    b.get(4)
        \\    c.set(5)
        \\    c.Deep.set(6) // Node.set
        \\    d.set(7) // Answered.set
        \\    d.get() // Node.get
        \\    e.set(8) // Answered.set
        \\    e.get() // Node.get
        \\    f.set(9)
        \\    f.get() // Node.get
        \\    f.Deep.set(10) // Node.set
        \\}
        \\
        \\type Left struct{ Node }
        \\
        \\type Right struct{ Node }
        \\
        \\type Both struct {
        \\    Left
        \\    Right
        \\}
        \\
        \\func (b *Both) set(v int) bool { return b.Left.set(v) } // Node.set
        \\
        \\type Cycle struct{ *Back }
        \\
        \\type Back struct {
        \\    *Cycle
        \\    Node
        \\}
        \\
        \\func shapes(both Both, cycle Cycle) {
        \\    both.set(1) // Both.set
        \\    both.Right.set(2) // Node.set
        \\    cycle.set(3) // Node.set
        \\    cycle.Back.Cycle.set(4) // Node.set
        \\}
        \\
        \\type Alias = Node
        \\
        \\type EmbedsAlias struct{ *Alias }
        \\
        \\type OuterAlias = Outer
        \\
        \\type Defined Outer
        \\
        \\type DefinedNode Node
        \\
        \\func (d DefinedNode) get() int { return 1 }
        \\
        \\func names(a EmbedsAlias, b OuterAlias, c Defined, d DefinedNode) {
        \\    a.set(1) // Node.set
        \\    a.Alias.set(2) // Node.set
        \\    b.set(3) // Node.set
        \\    c.set(4) // Node.set
        \\    c.Node.set(5) // Node.set
        \\    d.get() // DefinedNode.get
        \\}
        \\
        \\type Box[T any] struct{ item T }
        \\
        \\func (b *Box[T]) put(item T) { b.item = item }
        \\
        \\type Crate[T any] struct{ Box[T] }
        \\
        \\type Boxes struct{ *Crate[int] }
        \\
        \\func generics(crate *Crate[string], boxes Boxes) {
        \\    crate.put("") // Box.put
        \\    crate.Box.put("") // Box.put
        \\    boxes.put(1) // Box.put
        \\    boxes.Crate.put(2) // Box.put
        \\    (*Crate[int]).put(boxes.Crate, 3) // Box.put
        \\}
        \\
        \\type Buffered struct {
        \\    bytes.Buffer
        \\    Outer
        \\}
        \\
        \\type Locked struct {
        \\    sync.Mutex
        \\    Node
        \\}
        \\
        \\func foreign(buffered Buffered, locked *Locked) {
        \\    buffered.Len()
        \\    buffered.set(1) // Node.set
        \\    locked.Lock()
        \\    locked.Len() // Node.Len
        \\}
        \\
    ;

    try targets_expect(source);
}

test "a go call through a parenthesized name reaches what the name declares" {
    const source =
        \\package calls
        \\
        \\func Plain[T any](x T, n int) T {
        \\    if n == 0 {
        \\        return (Plain[T])(x, n) // Plain
        \\    }
        \\
        \\    ((Plain[T]))(x, n) // Plain
        \\    return Plain[T](x, n-1) // Plain
        \\}
        \\
        \\func Pair[K comparable, V any](k K, v V) {
        \\    (Pair[K, V])(k, v) // Pair
        \\    ((Pair[K, V]))(k, v) // Pair
        \\    Pair[K, V](k, v) // Pair
        \\}
        \\
        \\type Tree[T any] struct {
        \\    left  *Tree[T]
        \\    value T
        \\}
        \\
        \\func (t *Tree[T]) Walk(visit func(T)) {
        \\    (t.left).Walk(visit) // Tree.Walk
        \\    (t.left.Walk)(visit) // Tree.Walk
        \\    ((t.left).Walk)(visit) // Tree.Walk
        \\    (*Tree[T]).Walk(t.left, visit) // Tree.Walk
        \\    ((*Tree[T]).Walk)(t.left, visit) // Tree.Walk
        \\}
        \\
        \\func (t Tree[T]) Value() T {
        \\    (Tree[T]).Value(t) // Tree.Value
        \\    return Tree[T].Value(t) // Tree.Value
        \\}
        \\
        \\type Table[K comparable, V any] struct{ held map[K]V }
        \\
        \\func (t *Table[K, V]) Size(more *Table[K, V]) int {
        \\    (*Table[string, int]).Size(nil, nil) // Table.Size
        \\    return (*Table[K, V]).Size(more, t) // Table.Size
        \\}
        \\
        \\type Count int
        \\
        \\func (c Count) Next() Count {
        \\    (Count).Next(c) // Count.Next
        \\    (*Count).Next(&c) // Count.Next
        \\    ((Count).Next)(c) // Count.Next
        \\    return (c).Next() // Count.Next
        \\}
        \\
        \\func converted(count *Count) {
        \\    _ = (uint32)(1)
        \\    _ = (*Count)(count)
        \\    (Count)(1).Next() // Count.Next
        \\    (func(n int) int { return Plain[int](n, 1) })(2) // Plain
        \\    held := func(n int) int { return n }
        \\    (held)(3) // held
        \\    ((held))(4) // held
        \\}
        \\
        \\func other(n int) int {
        \\    if n > 0 {
        \\        return (other)(n - 1) // other
        \\    }
        \\
        \\    return ((other))(n) // other
        \\}
        \\
    ;

    try targets_expect(source);
}

test "a go method declared through an alias belongs to the named type" {
    const source =
        \\package p
        \\
        \\type D struct{ E }
        \\
        \\type C = D
        \\
        \\type G = *C
        \\
        \\func (c C) set() {}
        \\
        \\func (d D) run() {}
        \\
        \\type E struct{}
        \\
        \\func (e E) set() {}
        \\
        \\func (e *E) run() {}
        \\
        \\type F = E
        \\
        \\func (f F) walk() {}
        \\
        \\type Outer struct{ D }
        \\
        \\func (o Outer) walk() {}
        \\
        \\func uses(c C, d D, e E, f F, g G, o Outer) {
        \\    c.set() // C.set
        \\    d.set() // C.set
        \\    e.set() // E.set
        \\    c.run() // D.run
        \\    d.run() // D.run
        \\    c.walk() // F.walk
        \\    d.walk() // F.walk
        \\    d.E.set() // E.set
        \\    e.walk() // F.walk
        \\    f.run() // E.run
        \\    g.set() // C.set
        \\    g.walk() // F.walk
        \\    o.set() // C.set
        \\    o.D.walk() // F.walk
        \\    o.walk() // Outer.walk
        \\    C.set(d) // C.set
        \\    (*D).walk(&d) // F.walk
        \\}
        \\
    ;

    try targets_expect(source);
}

test "a go type is the one its name declares in the scope of the name" {
    const source =
        \\package calls
        \\
        \\type Local struct{ held Inner }
        \\
        \\func (l *Local) Called() int { return 1 }
        \\
        \\type Inner struct{ count int }
        \\
        \\func (i Inner) Called() int { return i.count }
        \\
        \\type Other struct{ count int }
        \\
        \\func (o Other) Called() int { return o.count }
        \\
        \\func bound() int {
        \\    type Local struct{ Called func() int }
        \\    var other Local
        \\    return other.Called()
        \\}
        \\
        \\func (l *Local) method() int {
        \\    type Local struct{ method func() int }
        \\    var other Local
        \\    return other.method() + l.method() // Local.method
        \\}
        \\
        \\func after() int {
        \\    var other Local
        \\    type Local struct{ Called func() int }
        \\    var inner Local
        \\    return inner.Called() + other.Called() // Local.Called
        \\}
        \\
        \\func block(ok bool) int {
        \\    if ok {
        \\        type Local struct{ Called func() int }
        \\        other := &Local{}
        \\        return other.Called()
        \\    }
        \\
        \\    other := &Local{}
        \\    return other.Called() // Local.Called
        \\}
        \\
        \\func parameter[Local interface{ Called() int }](other Local) int {
        \\    return other.Called()
        \\}
        \\
        \\func alias() int {
        \\    type Mine = Local
        \\    var other Mine
        \\    return other.Called() // Local.Called
        \\}
        \\
        \\func renamed() int {
        \\    type Local = Other
        \\    var other Local
        \\    return other.Called() // Other.Called
        \\}
        \\
        \\func defined() int {
        \\    type Local Other
        \\    type Mine struct{ Local }
        \\    var other Local
        \\    var mine Mine
        \\    return other.count + mine.count
        \\}
        \\
        \\func embedded() int {
        \\    type Local struct{ Other }
        \\    var other Local
        \\    return other.Called() + other.Other.Called() // Other.Called Other.Called
        \\}
        \\
        \\func field() int {
        \\    type Base struct{ held Other }
        \\    type Local struct{ held *Base }
        \\    var other Local
        \\    return other.held.held.Called() // Other.Called
        \\}
        \\
        \\func fields(given Local) int {
        \\    type args struct{ held Inner }
        \\    var held args
        \\    return held.held.Called() + given.held.Called() // Inner.Called Inner.Called
        \\}
        \\
        \\func fields_too() int {
        \\    type args struct{ held Other }
        \\    var held args
        \\    return held.held.Called() // Other.Called
        \\}
        \\
        \\func interfaces() int {
        \\    type Local interface{ Called() int }
        \\    var other Local
        \\    return other.Called() + Local.Called(other)
        \\}
        \\
        \\func expression() int {
        \\    type Local struct{ Called func(other int) int }
        \\    return Local{}.Called(1) + (&Local{}).Called(2)
        \\}
        \\
        \\func shadowed(Local Other) int {
        \\    return Local.Called() // Other.Called
        \\}
        \\
        \\type Self struct{}
        \\
        \\func (s Self) Called() int { return 3 }
        \\
        \\func (i Inner) spelled(this Self, self Other) int {
        \\    this.Called() // Self.Called
        \\    return self.Called() + Self{}.Called() // Other.Called Self.Called
        \\}
        \\
        \\func switched() int {
        \\    switch made := func() any { type T int; return T(1) }; held := made().(type) { // made
        \\    case Other:
        \\        return held.Called() // Other.Called
        \\    case *Local, Inner:
        \\        return 0
        \\    default:
        \\        return made().(Inner).count // made
        \\    }
        \\}
        \\
    ;

    try targets_expect(source);
}

test "the names of one go list take the value and the type at their place" {
    const source =
        \\package calls
        \\
        \\type Node struct{ value int }
        \\
        \\func (n *Node) set(v int) bool { n.value = v; return true }
        \\
        \\type Leaf struct{ value int }
        \\
        \\func (l *Leaf) set(v int) bool { l.value = v; return true }
        \\
        \\func pair() (*Node, *Leaf) { return nil, nil }
        \\
        \\func named() (first, second *Node, third Leaf, err error) { return }
        \\
        \\func single() *Leaf { return nil }
        \\
        \\func plain(v int) int { return v }
        \\
        \\func short() {
        \\    a, b := Node{}, &Leaf{}
        \\    a.set(1) // Node.set
        \\    b.set(2) // Leaf.set
        \\    c, d := pair() // pair
        \\    c.set(3) // Node.set
        \\    d.set(4) // Leaf.set
        \\    e, f, g, _ := named() // named
        \\    e.set(5) // Node.set
        \\    f.set(6) // Node.set
        \\    g.set(7) // Leaf.set
        \\    _, h := pair() // pair
        \\    h.set(8) // Leaf.set
        \\    i, j := (&Leaf{}), (single()) // single
        \\    i.set(9) // Leaf.set
        \\    j.set(10) // Leaf.set
        \\}
        \\
        \\func variables() {
        \\    var a, b = Node{}, Leaf{}
        \\    a.set(1) // Node.set
        \\    b.set(2) // Leaf.set
        \\    var c, d *Node
        \\    c.set(3) // Node.set
        \\    d.set(4) // Node.set
        \\    var e, f = pair() // pair
        \\    e.set(5) // Node.set
        \\    f.set(6) // Leaf.set
        \\    var g, h Leaf = Leaf{}, Leaf{}
        \\    g.set(7) // Leaf.set
        \\    h.set(8) // Leaf.set
        \\    var (
        \\        i, j = &Leaf{}, &Node{}
        \\        k, l = single(), Node{} // single
        \\    )
        \\    i.set(9) // Leaf.set
        \\    j.set(10) // Node.set
        \\    k.set(11) // Leaf.set
        \\    l.set(12) // Node.set
        \\}
        \\
        \\func parameters(a, b *Node, c Leaf, d, e *Leaf) (f, g *Node, h Leaf) {
        \\    a.set(1) // Node.set
        \\    b.set(2) // Node.set
        \\    c.set(3) // Leaf.set
        \\    d.set(4) // Leaf.set
        \\    e.set(5) // Leaf.set
        \\    f.set(6) // Node.set
        \\    g.set(7) // Node.set
        \\    h.set(8) // Leaf.set
        \\    return
        \\}
        \\
        \\func functions() {
        \\    first, second := func(v int) int { return v }, plain
        \\    first(1) // first
        \\    third, fourth := plain, func(v int) int { return plain(v) } // plain
        \\    fourth(2) // fourth
        \\    var fifth, sixth = plain, func(v int) int { return v }
        \\    sixth(3) // sixth
        \\    _, _, _ = second, third, fifth
        \\}
        \\
        \\var packaged = func() int { const inner = 1; return inner }
        \\
        \\var left, right = func() int { return 1 }, single
        \\
        \\func uses() {
        \\    packaged() // packaged
        \\    left() // left
        \\}
        \\
        \\type Kind int
        \\
        \\func (k Kind) name() string { return "" }
        \\
        \\type Tagged struct {
        \\    kind Kind
        \\    node *Node
        \\}
        \\
        \\func (t Tagged) walk() {}
        \\
        \\func tagged() (Tagged, *Leaf) { return Tagged{}, nil }
        \\
        \\func switches(value any, table map[Kind]*Node) {
        \\    switch x, y := tagged(); x.kind { // tagged
        \\    case 1:
        \\        x.walk() // Tagged.walk
        \\        x.node.set(1) // Node.set
        \\        y.set(2) // Leaf.set
        \\        x.kind.name() // Kind.name
        \\    }
        \\
        \\    switch x := value.(type) {
        \\    case *Node:
        \\        x.set(3) // Node.set
        \\    case Leaf:
        \\        x.set(4) // Leaf.set
        \\    }
        \\
        \\    node, ok := table[1]
        \\    node.set(5) // Node.set
        \\
        \\    for kind, node := range table {
        \\        kind.name() // Kind.name
        \\        ok = node.set(6) // Node.set
        \\    }
        \\
        \\    if x, y := pair(); ok { // pair
        \\        x.set(7) // Node.set
        \\    } else if z := single(); z.set(8) { // single Leaf.set
        \\        y.set(9) // Leaf.set
        \\    }
        \\}
        \\
        \\func shadows(value *Node) {
        \\    value.set(1) // Node.set
        \\    {
        \\        value, other := single(), value // single
        \\        value.set(2) // Leaf.set
        \\        other.set(3) // Node.set
        \\    }
        \\    func(value, other *Leaf) { value.set(4) }(nil, nil) // Leaf.set
        \\    value.set(5) // Node.set
        \\}
        \\
    ;

    try targets_expect(source);
}

test "the receiver of a go call takes its type from each form of expression" {
    const source =
        \\package p
        \\
        \\type Tree struct {
        \\    left, right *Tree
        \\    items       []Tree
        \\    named       map[string]*Tree
        \\    value       int
        \\}
        \\
        \\func (t *Tree) set(value int) *Tree { return t }
        \\
        \\func (t *Tree) pair() (*Tree, *Leaf) { return t, nil }
        \\
        \\type Leaf struct{ held Tree }
        \\
        \\func (l *Leaf) set(value int) *Tree { return &l.held }
        \\
        \\type Outer struct {
        \\    Leaf
        \\    *Tree
        \\}
        \\
        \\func fresh() {
        \\    new(Tree).set(1) // Tree.set
        \\    (new(Leaf)).set(1) // Leaf.set
        \\
        \\    made := new(Tree)
        \\
        \\    made.set(1) // Tree.set
        \\}
        \\
        \\func asserted(value any) {
        \\    value.(*Tree).set(2) // Tree.set
        \\
        \\    held, ok := value.(Leaf)
        \\
        \\    held.set(2) // Leaf.set
        \\
        \\    if other, ok := value.(interface{ set(int) *Tree }); ok {
        \\        other.set(2)
        \\    }
        \\
        \\    _ = ok
        \\}
        \\
        \\func fielded(t *Tree) {
        \\    t.left.set(3) // Tree.set
        \\    t.right.set(3) // Tree.set
        \\    t.right.left.right.set(3) // Tree.set
        \\}
        \\
        \\func elements(t *Tree, list []*Leaf, more ...Leaf) {
        \\    t.items[0].set(4) // Tree.set
        \\    t.named["a"].set(4) // Tree.set
        \\    list[0].set(4) // Leaf.set
        \\    list[1:][0].set(4) // Leaf.set
        \\    more[0].set(4) // Leaf.set
        \\
        \\    for index, item := range list {
        \\        item.set(index) // Leaf.set
        \\    }
        \\
        \\    for key := range map[*Tree]int{} {
        \\        key.set(4) // Tree.set
        \\    }
        \\
        \\    cases := []struct{ first, second Leaf }{}
        \\
        \\    for _, one := range cases {
        \\        one.second.set(4) // Leaf.set
        \\    }
        \\
        \\    queue := make(chan *Tree)
        \\
        \\    (<-queue).set(4) // Tree.set
        \\
        \\    for item := range queue {
        \\        item.set(4) // Tree.set
        \\    }
        \\}
        \\
        \\func promoted(o Outer) {
        \\    o.Leaf.set(5) // Leaf.set
        \\    o.Tree.set(5) // Tree.set
        \\    o.Leaf.held.set(5) // Tree.set
        \\    o.held.set(5) // Tree.set
        \\    o.right.set(5) // Tree.set
        \\}
        \\
        \\func results(t *Tree) {
        \\    first, second := t.pair() // Tree.pair
        \\
        \\    first.set(6) // Tree.set
        \\    second.set(6) // Leaf.set
        \\    t.set(1).set(2).set(3) // Tree.set Tree.set Tree.set
        \\
        \\    for item := range func(yield func(*Leaf) bool) {} {
        \\        item.set(6) // Leaf.set
        \\    }
        \\}
        \\
    ;

    try targets_expect(source);
}
