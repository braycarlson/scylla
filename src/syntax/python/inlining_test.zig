const std = @import("std");
const assert = std.debug.assert;
const Built = @import("identifier_test.zig").Built;
const CheckKind = @import("check_kind.zig").CheckKind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Semantic = @import("semantic.zig").Semantic;
const none = @import("../semantic.zig").none;
const python_checks_of = @import("../front.zig").python_checks_of;
const Reference = Semantic.Reference;

const Compilation = struct {
    failing: []const PythonVersion = &.{},
    source: []const u8,

    fn is_failing(compilation: *const Compilation, version: PythonVersion) bool {
        assert(version.at_least(.py312));
        assert(compilation.source.len > 0);

        return for (compilation.failing) |held| {
            if (held == version) break true;
        } else false;
    }
};

const Read = struct {
    name: []const u8,
    seen: Outcomes = .{},
    source: []const u8,
    text: []const u8 = "value",

    const Outcomes = struct {
        py311: Seen = .outer,
        py312: Seen = .captured,
        py313: Seen = .captured,
        py314: Seen = .captured,
        py315: Seen = .captured,

        fn at(outcomes: *const Outcomes, version: PythonVersion) Seen {
            assert(version.at_least(.py311));
            assert(PythonVersion.py315.at_least(version));

            return switch (version) {
                .py311 => outcomes.py311,
                .py312 => outcomes.py312,
                .py313 => outcomes.py313,
                .py314 => outcomes.py314,
                .py315 => outcomes.py315,
                else => unreachable,
            };
        }

        fn same(seen: Seen) Outcomes {
            assert(seen != .captured);
            assert(seen != .refused);

            return .{ .py311 = seen, .py312 = seen, .py313 = seen, .py314 = seen, .py315 = seen };
        }
    };

    const Seen = enum {
        captured,
        cell,
        class,
        global,
        outer,
        own,
        refused,
        stored,
        type_parameter,
        unbound,
    };
};

const Store = struct {
    name: []const u8,
    reached: Outcomes,
    source: []const u8,
    text: []const u8 = "value = 8",

    const Outcomes = struct {
        py311: Reached,
        py312: Reached,
        py313: Reached,
        py314: Reached,
        py315: Reached,

        const inlined: Outcomes = .{
            .py311 = .outer,
            .py312 = .comprehension,
            .py313 = .comprehension,
            .py314 = .comprehension,
            .py315 = .comprehension,
        };

        fn at(outcomes: *const Outcomes, version: PythonVersion) Reached {
            assert(version.at_least(.py311));
            assert(PythonVersion.py315.at_least(version));

            return switch (version) {
                .py311 => outcomes.py311,
                .py312 => outcomes.py312,
                .py313 => outcomes.py313,
                .py314 => outcomes.py314,
                .py315 => outcomes.py315,
                else => unreachable,
            };
        }

        fn same(reached: Reached) Outcomes {
            assert(reached != .refused);
            assert(@sizeOf(Outcomes) == 5);

            return .{
                .py311 = reached,
                .py312 = reached,
                .py313 = reached,
                .py314 = reached,
                .py315 = reached,
            };
        }
    };

    const Reached = enum {
        comprehension,
        middle,
        module,
        outer,
        refused,
        type_parameter,
    };
};

const probe = "probe(";
const versions = [_]PythonVersion{ .py311, .py312, .py313, .py314, .py315 };

const reads_in_functions = [_]Read{
    .{
        .name = "a comprehension after the one that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        return [probe(value) for other in (1,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a comprehension before the one that binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        result = [probe(value) for other in (1,)]
        \\        swept = [value for value in (5,)]
        \\        return result
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda beside the comprehension in the element of another",
        .source =
        \\value = 3
        \\def outer(value):
        \\    return [([value for value in (5,)], (lambda: probe(value))()) for other in (1,)]
        \\
        ,
    },
    .{
        .name = "a comprehension beside the comprehension in the element of another",
        .source =
        \\value = 3
        \\def outer(value):
        \\    return [([value for value in (5,)], [probe(value) for a in (1,)]) for b in (1,)]
        \\
        ,
    },
    .{
        .name = "a direct read beside the comprehension in the element of another",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    return [([value for value in (5,)], probe(value)) for other in (1,)]
        \\
        ,
    },
    .{
        .name = "a lambda after the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda before the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        result = (lambda: probe(value))()
        \\        swept = [value for value in (5,)]
        \\        return result
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda in an earlier comprehension",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        result = [(lambda: probe(value))() for other in (1,)]
        \\        swept = [value for value in (5,)]
        \\        return result
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda in a later comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        return [(lambda: probe(value))() for other in (1,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a generator expression after the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        return list(probe(value) for other in (1,))
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a generator expression binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = list(value for value in (5,))
        \\        return [probe(value) for other in (1,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a function nested in the one with the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            return probe(value)
        \\        return held()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a class body nested in the function with the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        class Held:
        \\            taken = probe(value)
        \\        return Held.taken
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a direct read in the function with the comprehension",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        return probe(value)
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a nonlocal declaration in the function with the comprehension",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        nonlocal value
        \\        swept = [value for value in (5,)]
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a global declaration in the function with the comprehension",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        global value
        \\        swept = [value for value in (5,)]
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a name that only the module binds",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(other):
        \\    swept = [value for value in (5,)]
        \\    return [probe(value) for other in (1,)]
        \\
        ,
    },
    .{
        .name = "a lambda inside the comprehension that binds the name",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return [(lambda: probe(value))() for value in (5,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda that the comprehension calls",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        held = lambda: probe(value)
        \\        return [held() for value in (5,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a nonlocal declaration below the function with the comprehension",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            nonlocal value
        \\            return probe(value)
        \\        return held()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a comprehension two functions above the read",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            return [probe(value) for other in (1,)]
        \\        return held()
        \\    return inner()
        \\
        ,
    },
};

const reads_in_order = [_]Read{
    .{
        .name = "the outermost iterable of the comprehension",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return [value for value in (probe(value),)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a comprehension over the one that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return [probe(value) for other in [value for value in (5,)]]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "the key of a dict comprehension whose value binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return {
        \\            tuple([probe(value) for a in (1,)]): tuple([value for value in (5,)])
        \\            for b in (1,)
        \\        }
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "the value of a dict comprehension whose key binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return {
        \\            tuple([value for value in (5,)]): tuple([probe(value) for a in (1,)])
        \\            for b in (1,)
        \\        }
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a value before a key that binds the name in a dict display",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return {1: [probe(value) for a in (1,)], tuple([value for value in (5,)]): 2}
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a key before a key that binds the name in a dict display",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return {
        \\            tuple([probe(value) for a in (1,)]): 1,
        \\            tuple([value for value in (5,)]): 2,
        \\        }
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "the body of a conditional expression whose test binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return [probe(value) for a in (1,)] if [value for value in (5,)] else None
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a keyword argument before unpacked arguments that bind the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def keep(*a, **b): return a, b
        \\        return keep(first=[probe(value) for a in (1,)], *[value for value in (5,)])
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "unpacked arguments after a keyword argument that binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def keep(*a, **b): return a, b
        \\        return keep(first=[value for value in (5,)], *[probe(value) for a in (1,)])
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a decorator above a default that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def keep(mark): return lambda held: mark
        \\        @keep([probe(value) for other in (1,)])
        \\        def held(first=[value for value in (5,)]): return first
        \\        return held
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a default below a decorator that binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def keep(mark): return lambda held: held
        \\        @keep([value for value in (5,)])
        \\        def held(first=[probe(value) for other in (1,)]): return first
        \\        return held()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "an else block below a handler that binds the name",
        .seen = .{ .py312 = .outer },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        try:
        \\            pass
        \\        except [value for value in (5,)] and ValueError:
        \\            pass
        \\        else:
        \\            return [probe(value) for other in (1,)]
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a second condition below a first one that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        return [
        \\            1
        \\            for a in (1,)
        \\            if [value for value in (5,)]
        \\            if [probe(value) for b in (1,)]
        \\        ]
        \\    return inner()
        \\
        ,
    },
};

const reads_in_annotations = [_]Read{
    .{
        .name = "a lambda in the annotation of a later parameter",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(first: [value for value in (5,)], second: (lambda: probe(value))()): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a direct read in the annotation of a later parameter",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(first: [value for value in (5,)], second: probe(value)): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda below a function whose annotation binds the name",
        .seen = .{ .py314 = .outer, .py315 = .outer },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(first: [value for value in (5,)]): pass
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda below a local variable whose annotation binds the name",
        .seen = .{ .py314 = .outer, .py315 = .outer },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        held: [value for value in (5,)] = 1
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda below a local variable whose annotation reads the name",
        .seen = .{ .py312 = .outer, .py313 = .outer },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        held: value = 1
        \\        swept = [value for value in (5,)]
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda below a function whose postponed annotation binds the name",
        .seen = .same(.outer),
        .source =
        \\from __future__ import annotations
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(first: [value for value in (5,)]): pass
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda below a local variable whose postponed annotation reads the name",
        .source =
        \\from __future__ import annotations
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        held: value = 1
        \\        swept = [value for value in (5,)]
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a keyword-only parameter before keywords that bind the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(*, a: [probe(value) for b in (1,)], **c: [value for value in (5,)]): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "keywords after a keyword-only parameter that binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(*, a: [value for value in (5,)], **b: [probe(value) for c in (1,)]): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "keywords after a parameter below a default with a product",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            a=2 * 3,
        \\            b: [probe(value) for c in (1,)] = 1,
        \\            **d: [value for value in (5,)],
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "unpacked arguments after a parameter below a default with a product",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            a=2 * 3,
        \\            b: [value for value in (5,)] = 1,
        \\            *c: [probe(value) for d in (1,)],
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a parameter after a positional-only parameter that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            a: [value for value in (5,)],
        \\            /,
        \\            b: [probe(value) for c in (1,)],
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a keyword-only parameter after unpacked arguments that bind the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            *a: [value for value in (5,)],
        \\            b: [probe(value) for c in (1,)],
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a parameter with a quotient as its default after one that binds the name",
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            a: [value for value in (5,)] = 1,
        \\            b: [probe(value) for c in (1,)] = 4 / 2,
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a parameter before one that binds the name with a quotient as its default",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        def held(
        \\            a: [probe(value) for c in (1,)] = 1,
        \\            b: [value for value in (5,)] = 4 / 2,
        \\        ): pass
        \\        return held.__annotations__
        \\    return inner()
        \\
        ,
    },
};

const reads_in_classes = [_]Read{
    .{
        .name = "a comprehension beside the one that binds the name in a class body",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [value for value in (5,)]
        \\        taken = [probe(value) for other in (1,)]
        \\    return Held.taken
        \\
        ,
    },
    .{
        .name = "a comprehension in the element of another in a class body",
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        taken = [([value for value in (5,)], [probe(value) for a in (1,)]) for b in (1,)]
        \\    return Held.taken
        \\
        ,
    },
    .{
        .name = "a type alias after the comprehension in a class body",
        .seen = .{
            .py311 = .refused,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [value for value in (5,)]
        \\        type Alias = probe(value)
        \\    return Held.Alias.__value__
        \\
        ,
    },
    .{
        .name = "a type alias before the comprehension in a class body",
        .seen = .{
            .py311 = .refused,
            .py312 = .outer,
            .py313 = .outer,
            .py314 = .outer,
            .py315 = .outer,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        type Alias = probe(value)
        \\        swept = [value for value in (5,)]
        \\    return Held.Alias.__value__
        \\
        ,
    },
    .{
        .name = "the bound of a method after the comprehension in a class body",
        .seen = .{
            .py311 = .refused,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [value for value in (5,)]
        \\        def method[T: probe(value)](self): pass
        \\    return Held.method.__type_params__[0].__bound__
        \\
        ,
    },
    .{
        .name = "the bound of a method whose default binds the name",
        .seen = .{
            .py311 = .refused,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        def method[T: probe(value)](self, first=[value for value in (5,)]): pass
        \\    return Held.method.__type_params__[0].__bound__
        \\
        ,
    },
    .{
        .name = "the annotation of a method after the comprehension in a class body",
        .seen = .{ .py312 = .outer, .py313 = .outer, .py314 = .global, .py315 = .global },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [value for value in (5,)]
        \\        def method(self, first: probe(value)): pass
        \\    return Held.method.__annotations__
        \\
        ,
    },
    .{
        .name = "the annotation of a variable after the comprehension in a class body",
        .seen = .{ .py312 = .outer, .py313 = .outer, .py314 = .global, .py315 = .global },
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [value for value in (5,)]
        \\        first: probe(value)
        \\    return Held.__annotations__
        \\
        ,
    },
    .{
        .name = "the annotation of a variable in a class body whose first annotation is earlier",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        zero: 1
        \\        swept = [value for value in (5,)]
        \\        first: probe(value)
        \\    return Held.__annotations__
        \\
        ,
    },
    .{
        .name = "a type alias in the function with the comprehension",
        .seen = .{ .py311 = .refused },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        type Alias = probe(value)
        \\        return Alias.__value__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "the bound of a type alias whose value binds the name",
        .seen = .{
            .py311 = .refused,
            .py312 = .outer,
            .py313 = .outer,
            .py314 = .outer,
            .py315 = .outer,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        type Alias[T: [probe(value) for other in (1,)]] = [value for value in (5,)]
        \\        return Alias.__type_params__[0].__bound__
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a type parameter between the comprehension and the read",
        .seen = .{
            .py311 = .refused,
            .py312 = .type_parameter,
            .py313 = .type_parameter,
            .py314 = .type_parameter,
            .py315 = .type_parameter,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held[value](): return [probe(value) for other in (1,)]
        \\        return held()
        \\    return inner()
        \\
        ,
    },
};

const reads_after_stores = [_]Read{
    .{
        .name = "a lambda after a nonlocal store in a nested function",
        .seen = .{
            .py311 = .outer,
            .py312 = .stored,
            .py313 = .stored,
            .py314 = .stored,
            .py315 = .stored,
        },
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a lambda in the comprehension that a nested function stores to",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        swept = [(lambda: probe(value))() for value in (5,)]
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\        return swept
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a function whose nested walrus stores to a later comprehension variable",
        .seen = .{
            .py311 = .outer,
            .py312 = .unbound,
            .py313 = .unbound,
            .py314 = .unbound,
            .py315 = .unbound,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    made = [([value for value in (5,)], [(value := 8) for a in (1,)]) for b in (1,)]
        \\    return probe(value)
        \\
        ,
    },
    .{
        .name = "a function whose nested walrus comes before the comprehension",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    made = [([(value := 8) for a in (1,)], [value for value in (5,)]) for b in (1,)]
        \\    return probe(value)
        \\
        ,
    },
    .{
        .name = "a lambda beside a nested walrus after the comprehension",
        .seen = .{
            .py311 = .outer,
            .py312 = .stored,
            .py313 = .stored,
            .py314 = .stored,
            .py315 = .stored,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    return [
        \\        (
        \\            [value for value in (5,)],
        \\            [(value := 8) for a in (1,)],
        \\            (lambda: probe(value))(),
        \\        )
        \\        for b in (1,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "an element that binds the name below a condition that stores to it",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(value):
        \\    return [
        \\        [probe(value) for value in (5, 5)]
        \\        for a in (1, 2) if tuple((value := 8) for b in (1,))
        \\    ]
        \\
        ,
    },
    .{
        .name = "a condition before the target, after a generator that stores to the variable",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(value):
        \\    return [
        \\        (
        \\            tuple((value := 8) for a in (1,)),
        \\            [value for b in (1, 2) if b == 1 or probe(value) for value in (5,)],
        \\        )
        \\        for c in (1,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a parameter above a nested walrus before the target that binds the name",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(value):
        \\    made = [value for a in (1,) if tuple((value := 8) for b in (1,)) for value in (5,)]
        \\    return probe(value)
        \\
        ,
    },
    .{
        .name = "a function whose only store is a walrus before the target that binds the name",
        .seen = .same(.unbound),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    made = [value for a in (1,) if tuple((value := 8) for b in (1,)) for value in (5,)]
        \\    return probe(value)
        \\
        ,
    },
};

const reads_beside_global_walruses = [_]Read{
    .{
        .name = "a read before the walrus in the same comprehension",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [(probe(value), (value := 8)) for b in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a read before the walrus in the same generator",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return tuple(
        \\        value
        \\        for a in (1,)
        \\        if tuple((probe(value), (value := 8)) for b in (1,))
        \\        for value in (5,)
        \\    )
        \\
        ,
    },
    .{
        .name = "a lambda in the comprehension with the walrus",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [((lambda: probe(value))(), (value := 8)) for b in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a comprehension in a lambda in the comprehension with the walrus",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [((lambda: [probe(value) for c in (1,)])(), (value := 8)) for b in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a lambda beside a comprehension that binds the name and the walrus",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [
        \\            ([value for value in (6,)], (lambda: probe(value))(), (value := 8))
        \\            for b in (1,)
        \\        ]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a read before the walrus in a comprehension of the module",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\taken = [
        \\    value
        \\    for a in (1,)
        \\    if [(probe(value), (value := 8)) for b in (1,)]
        \\    for value in (5,)
        \\]
        \\def outer(ignored):
        \\    return taken
        \\
        ,
    },
    .{
        .name = "a comprehension after the comprehension with the walrus",
        .seen = .{
            .py311 = .own,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1, 2)
        \\        if a == 1 or [
        \\            ([(value := 3) for b in (1,)], [probe(value) for c in (1,)])
        \\            for d in (1,)
        \\        ]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a comprehension in a generator after the comprehension with the walrus",
        .seen = .{
            .py311 = .own,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1, 2)
        \\        if a == 1 or tuple(
        \\            ([(value := 3) for b in (1,)], [probe(value) for c in (1,)])
        \\            for d in (1,)
        \\        )
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a comprehension before the comprehension with the walrus",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1, 2)
        \\        if a == 1 or [
        \\            ([probe(value) for c in (1,)], [(value := 3) for b in (1,)])
        \\            for d in (1,)
        \\        ]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .name = "a read above the comprehension with the walrus",
        .seen = .same(.own),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1, 2)
        \\        if a == 1 or [([(value := 3) for b in (1,)], probe(value)) for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
};

const reads_without_values = [_]Read{
    .{
        .name = "a function that deletes the name on a condition",
        .seen = .same(.unbound),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        if 0:
        \\            del value
        \\        return probe(value)
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a function nested in one that deletes the name on a condition",
        .seen = .same(.unbound),
        .source =
        \\value = 3
        \\def outer(value):
        \\    def inner():
        \\        if 0:
        \\            del value
        \\        return (lambda: probe(value))()
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a class body that deletes the name on a condition",
        .seen = .same(.global),
        .source =
        \\value = 3
        \\def outer(value):
        \\    class Held:
        \\        if 0:
        \\            del value
        \\        taken = probe(value)
        \\    return Held.taken
        \\
        ,
    },
    .{
        .name = "a function that deletes the name below a global declaration",
        .seen = .same(.unbound),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    def inner():
        \\        if 0:
        \\            del value
        \\        return probe(value)
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a function that only annotates the name below a global declaration",
        .seen = .same(.unbound),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    global value
        \\    def inner():
        \\        value: int
        \\        return probe(value)
        \\    return inner()
        \\
        ,
    },
    .{
        .name = "a function that deletes a name it also binds",
        .seen = .same(.outer),
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    value = 8
        \\    if 0:
        \\        del value
        \\    return probe(value)
        \\
        ,
    },
};

const reads_of_class_cells = [_]Read{
    .{
        .name = "a walrus value in a comprehension that binds the class dictionary name",
        .seen = .same(.own),
        .source =
        \\global __classdict__
        \\made = [(kept := probe(__classdict__)) for __classdict__ in (5,)]
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a module variable beside a walrus that stores to the class cell name",
        .seen = .same(.global),
        .source =
        \\made = [(__class__ := value) for value in (5,)]
        \\value = 3
        \\class Held(metaclass=type):
        \\    def method(self):
        \\        return probe(value)
        \\
        ,
    },
    .{
        .name = "a lambda after a comprehension that binds the class cell name",
        .seen = .{ .py311 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a comprehension after the one that binds the class cell name",
        .seen = .{ .py311 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return [probe(__class__) for other in (1,)]
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a comprehension before the one that binds the class cell name",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            result = [probe(__class__) for other in (1,)]
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return result
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a direct read in the method with the comprehension",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return probe(__class__)
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda in a method that also reads super",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            held = super
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda in a method that only assigns to super",
        .seen = .{ .py311 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            super = 1
        \\            super += 1
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda below an earlier comprehension that reads super",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            held = [super for other in (1,)]
        \\            swept = [__class__ for __class__ in (5,)]
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda below a later comprehension that reads super",
        .seen = .{ .py311 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            held = [super for other in (1,)]
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda after a nonlocal store to the class cell name",
        .seen = .{
            .py311 = .cell,
            .py312 = .stored,
            .py313 = .stored,
            .py314 = .stored,
            .py315 = .stored,
        },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__class__ for __class__ in (5,)]
        \\            def held():
        \\                nonlocal __class__
        \\                __class__ = 8
        \\            held()
        \\            return (lambda: probe(__class__))()
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a method that deletes the class cell name on a condition",
        .seen = .same(.unbound),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            if 0:
        \\                del __class__
        \\            return probe(__class__)
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda in a function outside of a class",
        .seen = .same(.global),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    swept = [__class__ for __class__ in (5,)]
        \\    return (lambda: probe(__class__))()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a nonlocal declaration below a function with a parameter of that name",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        def method(self):
        \\            nonlocal __class__
        \\            return probe(__class__)
        \\    return Held().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda after a comprehension that binds the class dictionary name",
        .seen = .{ .py311 = .global },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [__classdict__ for __classdict__ in (5,)]
        \\            return (lambda: probe(__classdict__))()
        \\    return Held().method()
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a lambda after a comprehension that binds the conditional annotations name",
        .seen = .{ .py311 = .global, .py312 = .global, .py313 = .global },
        .source =
        \\__conditional_annotations__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self):
        \\            swept = [1 for __conditional_annotations__ in (5,)]
        \\            return (lambda: probe(__conditional_annotations__))()
        \\    return Held().method()
        \\
        ,
        .text = "__conditional_annotations__",
    },
};

const reads_in_class_comprehensions = [_]Read{
    .{
        .name = "a class body that does not read the class cell name",
        .seen = .{
            .py311 = .cell,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        taken = [probe(__class__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body that also reads the class cell name",
        .seen = .{
            .py311 = .cell,
            .py312 = .outer,
            .py313 = .outer,
            .py314 = .outer,
            .py315 = .outer,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        taken = [probe(__class__) for other in (1,)]
        \\        kept = __class__
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body that also reads the class cell name of a class above it",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Above:
        \\        def method(self):
        \\            class Held:
        \\                taken = [probe(__class__) for other in (1,)]
        \\                kept = __class__
        \\            return Held.taken
        \\    return Above().method()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body that binds the class cell name",
        .seen = .{
            .py311 = .cell,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        __class__ = 4
        \\        taken = [probe(__class__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body whose annotation reads the class cell name",
        .seen = .{
            .py311 = .cell,
            .py312 = .outer,
            .py313 = .outer,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        first: __class__ = 1
        \\        taken = [probe(__class__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body whose earlier comprehension variable a lambda reads",
        .seen = .{ .py311 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        swept = [(lambda: __class__)() for __class__ in (5,)]
        \\        taken = [probe(__class__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body whose earlier comprehension variable no function reads",
        .seen = .{
            .py311 = .cell,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        swept = [__class__ for __class__ in (5,)]
        \\        taken = [probe(__class__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a class body whose earlier class dictionary variable a lambda reads",
        .seen = .{ .py311 = .global, .py312 = .refused },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [(lambda: __classdict__)() for __classdict__ in (5,)]
        \\        taken = [probe(__classdict__) for other in (1,)]
        \\    return Held.taken
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a class body with such a variable and a method that reads the class dictionary",
        .seen = .{
            .py311 = .global,
            .py312 = .refused,
            .py313 = .cell,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [(lambda: __classdict__)() for __classdict__ in (5,)]
        \\        taken = [probe(__classdict__) for other in (1,)]
        \\        def method(self): return __classdict__
        \\    return Held.taken
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a class body with such a variable and a method that reads nothing",
        .seen = .{ .py311 = .global, .py312 = .refused, .py314 = .cell, .py315 = .cell },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [(lambda: __classdict__)() for __classdict__ in (5,)]
        \\        taken = [probe(__classdict__) for other in (1,)]
        \\        def method(self): pass
        \\    return Held.taken
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a class body with such a variable and a postponed annotation",
        .seen = .{ .py311 = .global, .py312 = .refused },
        .source =
        \\from __future__ import annotations
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [(lambda: __classdict__)() for __classdict__ in (5,)]
        \\        taken = [probe(__classdict__) for other in (1,)]
        \\        first: int = 1
        \\    return Held.taken
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a class body with a conditional annotation",
        .seen = .{
            .py311 = .outer,
            .py312 = .outer,
            .py313 = .global,
            .py314 = .outer,
            .py315 = .outer,
        },
        .source =
        \\__conditional_annotations__ = 3
        \\def outer(__conditional_annotations__):
        \\    class Held:
        \\        taken = [probe(__conditional_annotations__) for other in (1,)]
        \\        if other:
        \\            first: int = 1
        \\    return Held.taken
        \\other = 1
        \\
        ,
        .text = "__conditional_annotations__",
    },
    .{
        .name = "a class body with an unconditional annotation",
        .seen = .{
            .py311 = .outer,
            .py312 = .outer,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__conditional_annotations__ = 3
        \\def outer(__conditional_annotations__):
        \\    class Held:
        \\        taken = [probe(__conditional_annotations__) for other in (1,)]
        \\        first: int = 1
        \\    return Held.taken
        \\
        ,
        .text = "__conditional_annotations__",
    },
    .{
        .name = "a lambda in a comprehension of a class body without a method",
        .seen = .{
            .py311 = .cell,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        kept = [lambda: probe(__class__) for other in (1,)]
        \\    return Held.kept[0]()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda in a comprehension of a class body with a method that reads the cell",
        .seen = .same(.cell),
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        kept = [lambda: probe(__class__) for other in (1,)]
        \\        def method(self): return __class__
        \\    return Held.kept[0]()
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a lambda in a comprehension after a variable that another lambda reads",
        .seen = .{ .py311 = .cell, .py314 = .cell, .py315 = .cell },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [(lambda: __class__)() for __class__ in (5,)]
        \\        kept = [lambda: probe(__class__) for other in (1,)]
        \\    return Held.kept[0]()
        \\
        ,
        .text = "__class__",
    },
};

const reads_beside_class_variables = [_]Read{
    .{
        .name = "a type alias in a class body that does not bind the class cell name",
        .seen = .{
            .py311 = .refused,
            .py312 = .cell,
            .py313 = .cell,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        type Alias = probe(__class__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a type alias in a class body that binds the class cell name",
        .seen = .{
            .py311 = .refused,
            .py312 = .class,
            .py313 = .class,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        __class__ = 4
        \\        type Alias = probe(__class__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a type alias in a class body that declares the class cell name nonlocal",
        .seen = .{
            .py311 = .refused,
            .py312 = .cell,
            .py313 = .cell,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__class__ = 3
        \\def outer(__class__):
        \\    class Held:
        \\        nonlocal __class__
        \\        type Alias = probe(__class__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "an annotation of a method in a class body that does not bind the class cell name",
        .seen = .{
            .py311 = .global,
            .py312 = .global,
            .py313 = .global,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__class__ = 3
        \\def outer(value):
        \\    class Held:
        \\        def method(self, first: probe(__class__)): pass
        \\    return Held.method.__annotations__
        \\
        ,
        .text = "__class__",
    },
    .{
        .name = "a type alias in a class body that declares the class dictionary name global",
        .seen = .{
            .py311 = .refused,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        global __classdict__
        \\        type Alias = (value, probe(__classdict__))
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a type alias in a class body that binds the class dictionary name",
        .seen = .{
            .py311 = .refused,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(value):
        \\    class Held:
        \\        __classdict__ = 4
        \\        type Alias = probe(__classdict__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a type alias in a class body that only deletes the class dictionary name",
        .seen = .{
            .py311 = .refused,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(__classdict__):
        \\    class Held:
        \\        if 0:
        \\            del __classdict__
        \\        type Alias = probe(__classdict__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a keyword argument of a generic class above the class dictionary name",
        .seen = .{
            .py311 = .refused,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(__classdict__):
        \\    class Base:
        \\        def __init_subclass__(self, key): pass
        \\    class Held:
        \\        class Deep[T](Base, key=probe(__classdict__)): pass
        \\        __classdict__ = 4
        \\    return Held
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a keyword argument of a generic class below the class dictionary name",
        .seen = .{
            .py311 = .refused,
            .py312 = .refused,
            .py313 = .refused,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\__classdict__ = 3
        \\def outer(__classdict__):
        \\    class Base:
        \\        def __init_subclass__(self, key): pass
        \\    class Held:
        \\        __classdict__ = 4
        \\        class Deep[T](Base, key=probe(__classdict__)): pass
        \\    return Held
        \\
        ,
        .text = "__classdict__",
    },
    .{
        .name = "a type alias below a comprehension that binds the conditional annotations name",
        .seen = .{
            .py311 = .refused,
            .py312 = .global,
            .py313 = .global,
            .py314 = .global,
            .py315 = .global,
        },
        .source =
        \\__conditional_annotations__ = 3
        \\def outer(value):
        \\    class Held:
        \\        swept = [1 for __conditional_annotations__ in (5,)]
        \\        type Alias = probe(__conditional_annotations__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__conditional_annotations__",
    },
    .{
        .name = "a type alias below such a comprehension and a conditional annotation",
        .seen = .{
            .py311 = .refused,
            .py312 = .global,
            .py313 = .global,
            .py314 = .cell,
            .py315 = .cell,
        },
        .source =
        \\__conditional_annotations__ = 3
        \\def outer(value):
        \\    class Held:
        \\        if value:
        \\            first: int = 1
        \\        swept = [1 for __conditional_annotations__ in (5,)]
        \\        type Alias = probe(__conditional_annotations__)
        \\    return Held.Alias.__value__
        \\
        ,
        .text = "__conditional_annotations__",
    },
    .{
        .name = "a return annotation of a method whose body reads the type parameter",
        .seen = .{
            .py311 = .refused,
            .py312 = .class,
            .py313 = .class,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    class Held:
        \\        value = 4
        \\        def method[value](self) -> probe(value): return value
        \\    return Held.method.__annotations__
        \\
        ,
    },
    .{
        .name = "a return annotation of a method whose body does not read the type parameter",
        .seen = .{
            .py311 = .refused,
            .py312 = .type_parameter,
            .py313 = .type_parameter,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    class Held:
        \\        value = 4
        \\        def method[value](self) -> probe(value): pass
        \\    return Held.method.__annotations__
        \\
        ,
    },
    .{
        .name = "a return annotation of a method above the class variable",
        .seen = .{
            .py311 = .refused,
            .py312 = .type_parameter,
            .py313 = .type_parameter,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    class Held:
        \\        def method[value](self) -> probe(value): return value
        \\        value = 4
        \\    return Held.method.__annotations__
        \\
        ,
    },
    .{
        .name = "a keyword argument of a class whose method reads the type parameter",
        .seen = .{
            .py311 = .refused,
            .py312 = .class,
            .py313 = .class,
            .py314 = .class,
            .py315 = .class,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    class Base:
        \\        def __init_subclass__(self, key): pass
        \\    class Held:
        \\        value = 4
        \\        class Deep[value](Base, key=probe(value)):
        \\            def method(self): return value
        \\    return Held
        \\
        ,
    },
    .{
        .name = "a keyword argument of a class that does not read the type parameter",
        .seen = .{
            .py311 = .refused,
            .py312 = .type_parameter,
            .py313 = .type_parameter,
            .py314 = .type_parameter,
            .py315 = .type_parameter,
        },
        .source =
        \\value = 3
        \\def outer(ignored):
        \\    class Base:
        \\        def __init_subclass__(self, key): pass
        \\    class Held:
        \\        value = 4
        \\        class Deep[value](Base, key=probe(value)): pass
        \\    return Held
        \\
        ,
    },
};

const comprehension_cells = [_]Compilation{
    .{
        .source =
        \\class C:
        \\    def m(self):
        \\        t = [super for b in (1,)]
        \\        s = [__class__ for __class__ in (5,)]
        \\        return lambda: super
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m(self):
        \\        s = [__class__ for __class__ in (5,)]
        \\        return lambda: __class__
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    class D:
        \\        y = __class__
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    class D:
        \\        def m(self): super()
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m(self):
        \\        global __class__
        \\        return lambda: super
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m(self, __class__): return lambda: super
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m(self):
        \\        super += 1
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    type A = super
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    def m[T: super](self): pass
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    def m(self):
        \\        nonlocal __class__
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __class__ = 1
        \\    x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\def f(__class__):
        \\    class C:
        \\        y = __class__
        \\        x = [lambda: super() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    y = [(lambda: __class__)() for __class__ in (1,)]
        \\    x = [lambda: __class__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    y = [__class__ for __class__ in (1,)]
        \\    x = [lambda: __class__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    x = [(lambda: super)() for __class__ in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    x = [[lambda: super() for b in (1,)] for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    x = [1 for a in (1,) for b in ((lambda: super),)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\def f(__classdict__):
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class D:
        \\    def m(self): return __classdict__
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class D:
        \\    def m(self):
        \\        y = __classdict__
        \\        class C:
        \\            x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class D:
        \\    class C[T]:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    x = [lambda: __classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\class C:
        \\    y = [__classdict__ for __classdict__ in (1,)]
        \\    x = [lambda: __classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\def f(__conditional_annotations__):
        \\    class C:
        \\        x = [(lambda: __conditional_annotations__)() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\def f(__classdict__):
        \\    class C:
        \\        nonlocal __classdict__
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        __classdict__ = 2
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        global __classdict__
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        z = [__classdict__ for __classdict__ in (3,)]
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\        z = [__classdict__ for __classdict__ in (3,)]
        \\
        ,
    },
    .{
        .source =
        \\def f():
        \\    z = [(lambda: __classdict__)() for __classdict__ in (4,)]
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        x = [(__classdict__, lambda: __classdict__) for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\def f(__classdict__):
        \\    y = lambda: __classdict__
        \\    class C:
        \\        __classdict__ = 2
        \\        x = [(__classdict__, lambda: __classdict__) for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\def f(__conditional_annotations__):
        \\    class C:
        \\        y = __conditional_annotations__
        \\        x = [(lambda: __conditional_annotations__)() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\def f(__conditional_annotations__):
        \\    class C:
        \\        __conditional_annotations__ = 2
        \\        x = [(lambda: __conditional_annotations__)() for a in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\def f(__conditional_annotations__):
        \\    class C:
        \\        z = [
        \\            (lambda: __conditional_annotations__)()
        \\            for __conditional_annotations__ in (3,)
        \\        ]
        \\        x = [(lambda: __conditional_annotations__)() for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py313},
        .source =
        \\def f(__conditional_annotations__):
        \\    class C:
        \\        x = [(lambda: __conditional_annotations__)() for a in (1,)]
        \\        z = [
        \\            (lambda: __conditional_annotations__)()
        \\            for __conditional_annotations__ in (3,)
        \\        ]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    x = [lambda: __conditional_annotations__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\def f():
        \\    z = [__classdict__ for __classdict__ in (4,)]
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
    .{
        .failing = &.{.py312},
        .source =
        \\__classdict__ = 9
        \\def f():
        \\    y = lambda: __classdict__
        \\    class C:
        \\        x = [__classdict__ for a in (1,)]
        \\
        ,
    },
};

const annotation_scopes = [_]Compilation{
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    type A = int
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    type A = 1
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\def f(w):
        \\    class C:
        \\        type A = w
        \\        __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    type A[T] = T
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    global __classdict__
        \\    type A = int
        \\
        ,
    },
    .{
        .source =
        \\def f(__classdict__):
        \\    class C:
        \\        nonlocal __classdict__
        \\        type A = int
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    if 0: del __classdict__
        \\    type A = int
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__: int
        \\    type A = int
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    y = [__classdict__ for __classdict__ in (1,)]
        \\    type A = int
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    type A = int
        \\    y = [__classdict__ for __classdict__ in (1,)]
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    y = [(lambda: __classdict__)() for __classdict__ in (1,)]
        \\    type A = int
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    def m[T](self): pass
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m[T](self, a: int): pass
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    def m[T: int](self): pass
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    def m[T](self, a: T): pass
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    class D[T]: pass
        \\    __classdict__ = 1
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    type A = int
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    def m[T](self, a: int): pass
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    def m[T: int](self): pass
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def m[T](self, a: T): return T
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    def m[T](self, a: T): return T
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def m[T](self, a: 'T', b: 'int'): pass
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    class D[T](int): pass
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    type A = __debug__
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    global int
        \\    type A = int
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def g(self): return __classdict__
        \\    global T
        \\    def m[T](self, a: T): return T
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def h(self):
        \\        type A = int
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    class D:
        \\        type A = int
        \\
        ,
    },
    .{
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    global T
        \\    def m[T](self, a: T): pass
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313 },
        .source =
        \\class C:
        \\    __classdict__ = 1
        \\    def m[T, U](self, a: int, b: U) -> T: return U
        \\
        ,
    },
};

const closures = [_]Compilation{
    .{
        .failing = &.{ .py312, .py313, .py314, .py315 },
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [([(value := 8) for b in (1,)], lambda: value) for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313, .py314, .py315 },
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [(lambda: value, [(value := 8) for b in (1,)]) for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313, .py314, .py315 },
        .source =
        \\taken = [
        \\    value
        \\    for a in (1,)
        \\    if [([(value := 8) for b in (1,)], (value for d in (1,))) for c in (1,)]
        \\    for value in (5,)
        \\]
        \\
        ,
    },
    .{
        .failing = &.{ .py312, .py313, .py314, .py315 },
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return tuple(
        \\        value
        \\        for a in (1,)
        \\        if tuple(([(value := 8) for b in (1,)], lambda: value) for c in (1,))
        \\        for value in (5,)
        \\    )
        \\
        ,
    },
    .{
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [((value := 8), lambda: value) for b in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [
        \\            ([value for d in ()], [(value := 8) for b in (1,)], lambda: value)
        \\            for c in (1,)
        \\        ]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [(tuple((value := 8) for b in (1,)), lambda: value) for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .source =
        \\def outer(ignored):
        \\    global value
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if tuple(
        \\            (a and value, [([(value := 8) for b in (1,)], lambda: value) for c in (1,)])
        \\            for d in (1,)
        \\        )
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
    .{
        .source =
        \\def outer(value):
        \\    return [
        \\        value
        \\        for a in (1,)
        \\        if [([(value := 8) for b in (1,)], lambda: value) for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\
        ,
    },
};

const stores = [_]Store{
    .{
        .name = "a nonlocal store below a function with the comprehension",
        .reached = .inlined,
        .source =
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\    inner()
        \\    return value
        \\
        ,
    },
    .{
        .name = "a nonlocal store below a function without a comprehension",
        .reached = .same(.outer),
        .source =
        \\def outer(value):
        \\    def inner():
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\    inner()
        \\    return value
        \\
        ,
    },
    .{
        .name = "a nonlocal store in a class body",
        .reached = .inlined,
        .source =
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        class Held:
        \\            nonlocal value
        \\            value = 8
        \\    inner()
        \\    return value
        \\
        ,
    },
    .{
        .name = "an import under a nonlocal declaration",
        .reached = .inlined,
        .source =
        \\def outer(value):
        \\    def inner():
        \\        swept = [value for value in (5,)]
        \\        def held():
        \\            nonlocal value
        \\            import sys as value; held = 1
        \\        held()
        \\    inner()
        \\    return value
        \\
        ,
        .text = "value; held",
    },
    .{
        .name = "a nonlocal store in a generic function whose annotation binds the name",
        .reached = .{
            .py311 = .refused,
            .py312 = .comprehension,
            .py313 = .comprehension,
            .py314 = .outer,
            .py315 = .outer,
        },
        .source =
        \\def outer(value):
        \\    def held[T](first: [value for value in (5,)]):
        \\        nonlocal value
        \\        value = 8
        \\    held(1)
        \\    return value
        \\
        ,
    },
    .{
        .name = "a walrus beside the comprehension under a nonlocal declaration",
        .reached = .inlined,
        .source =
        \\def outer(value):
        \\    def inner():
        \\        nonlocal value
        \\        return [([value for value in (5,)], [(value := 8) for a in (1,)]) for b in (1,)]
        \\    inner()
        \\    return value
        \\
        ,
        .text = "value := 8",
    },
    .{
        .name = "a walrus before the target that binds the name",
        .reached = .same(.comprehension),
        .source =
        \\def outer(value):
        \\    made = [value for a in (1,) if tuple((value := 8) for b in (1,)) for value in (5,)]
        \\    return value
        \\
        ,
        .text = "value := 8",
    },
    .{
        .name = "a walrus two comprehensions below the target that binds the name",
        .reached = .same(.comprehension),
        .source =
        \\def outer(value):
        \\    made = [
        \\        value
        \\        for a in (1,) if [[(value := 8) for b in (1,)] for c in (1,)]
        \\        for value in (5,)
        \\    ]
        \\    return value
        \\
        ,
        .text = "value := 8",
    },
    .{
        .name = "a walrus before the target under a nonlocal declaration",
        .reached = .same(.comprehension),
        .source =
        \\def outer(value):
        \\    def inner():
        \\        nonlocal value
        \\        return [
        \\            value
        \\            for a in (1,)
        \\            if tuple((value := 8) for b in (1,))
        \\            for value in (5,)
        \\        ]
        \\    inner()
        \\    return value
        \\
        ,
        .text = "value := 8",
    },
    .{
        .name = "a walrus before the target under a global declaration",
        .reached = .same(.module),
        .source =
        \\value = 7
        \\def outer(ignored):
        \\    global value
        \\    made = [value for a in (1,) if [(value := 8) for b in (1,)] for value in (5,)]
        \\    return value
        \\
        ,
        .text = "value := 8",
    },
    .{
        .name = "a nonlocal store below a function that deletes the name on a condition",
        .reached = .same(.middle),
        .source =
        \\def outer(value):
        \\    def middle(flag):
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\        if flag:
        \\            del value
        \\        return value
        \\    middle(0)
        \\    return value
        \\
        ,
    },
    .{
        .name = "a nonlocal store below a function that only annotates the name",
        .reached = .same(.middle),
        .source =
        \\def outer(value):
        \\    def middle():
        \\        value: int
        \\        def held():
        \\            nonlocal value
        \\            value = 8
        \\        held()
        \\        return value
        \\    middle()
        \\    return value
        \\
        ,
    },
    .{
        .name = "a nonlocal store below a class that also binds its type parameter",
        .reached = .{
            .py311 = .refused,
            .py312 = .type_parameter,
            .py313 = .type_parameter,
            .py314 = .type_parameter,
            .py315 = .type_parameter,
        },
        .source =
        \\def outer(value):
        \\    class Held[value]:
        \\        value = 1
        \\        def method(self):
        \\            nonlocal value
        \\            value = 8
        \\    Held().method()
        \\    return value
        \\
        ,
    },
};

test "reads in functions with an inlined comprehension see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_in_functions);
}

test "reads follow the order in which cpython 3.11 through 3.15 visits an expression" {
    try reads_expect(&reads_in_order);
}

test "reads beside annotations with a comprehension see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_in_annotations);
}

test "reads in class bodies and type scopes see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_in_classes);
}

test "reads after a store to an inlined comprehension variable see the stored value" {
    try reads_expect(&reads_after_stores);
}

test "reads beside a walrus that stores to a global see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_beside_global_walruses);
}

test "reads of a name that a function never gives a value resolve to nothing" {
    try reads_expect(&reads_without_values);
}

test "reads of a class cell see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_of_class_cells);
}

test "reads of a class cell in a comprehension of a class body see what cpython reads" {
    try reads_expect(&reads_in_class_comprehensions);
}

test "reads beside a class variable of the same name see what cpython 3.11 through 3.15 reads" {
    try reads_expect(&reads_beside_class_variables);
}

test "a comprehension is rejected where cpython 3.12 or 3.13 has no class cell for its reads" {
    try compilations_expect(&comprehension_cells, .class_cell_in_comprehension);
}

test "an annotation scope is rejected where cpython 3.12 or 3.13 has no class dictionary for it" {
    try compilations_expect(&annotation_scopes, .class_lookup_in_annotation_scope);
}

test "a closure is rejected where cpython 3.12 through 3.15 has no free variable for its reads" {
    try compilations_expect(&closures, .free_variable_in_comprehension);
}

test "stores reach the variable that cpython 3.11 through 3.15 stores to" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    for (&stores) |*store| {
        for (versions) |version| {
            errdefer std.debug.print("{s} on {t}\n", .{ store.name, version });

            const expected = store.reached.at(version);

            if (expected == .refused) {
                try std.testing.expect(try is_refused(&built, store.source, version));

                continue;
            }

            const semantic = try built.build(store.source, version);

            try std.testing.expectEqual(0, python_checks_of(&built.front).len);
            try std.testing.expectEqual(expected, reached_by(semantic, store));
        }
    }
}

test "a store to an inlined comprehension variable is hidden inside of that comprehension" {
    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    const source =
        \\def outer(ignored):
        \\    return [
        \\        ([value for value in (5,)], [(value := 8) for a in (1,)], (lambda: value)())
        \\        for b in (1,)
        \\    ]
        \\
    ;

    const semantic = try built.build(source, .py314);
    var variable: ?u32 = null;
    var walrus: ?u32 = null;

    for (semantic.binding_slice(), 0..) |*held, index| {
        if (!std.mem.eql(u8, held.name.text(source), "value")) continue;

        switch (held.kind) {
            .annotation => try std.testing.expectEqual(1, held.scope),
            .comprehension_variable => variable = @intCast(index),
            .named => walrus = @intCast(index),
            else => return error.TestUnexpectedResult,
        }
    }

    try std.testing.expectEqual(semantic.at(variable.?).scope, semantic.at(walrus.?).scope);
    try std.testing.expectEqual(none, semantic.at(walrus.?).from);
    try std.testing.expect(semantic.at(variable.?).extension.flags.stored_outside);
    try std.testing.expectEqual(0, semantic.at(walrus.?).reference_count);
    try std.testing.expectEqual(2, semantic.at(variable.?).reference_count);
}

fn compilations_expect(compilations: []const Compilation, kind: CheckKind) !void {
    var built: Built = undefined;

    assert(compilations.len > 0);
    assert(kind.message().len > 0);

    try built.init();
    defer built.deinit();

    for (compilations) |*compilation| {
        for (versions[1..]) |version| {
            errdefer std.debug.print("{s} on {t}\n", .{ compilation.source, version });

            _ = try built.build(compilation.source, version);

            const rows = python_checks_of(&built.front);

            try std.testing.expectEqual(compilation.is_failing(version), rows.len > 0);

            for (rows) |*row| try std.testing.expectEqual(kind, row.kind);
        }
    }
}

fn reads_expect(reads: []const Read) !void {
    assert(reads.len > 0);
    assert(reads.len <= std.math.maxInt(u32));

    var built: Built = undefined;

    try built.init();
    defer built.deinit();

    for (reads) |*read| {
        for (versions) |version| {
            errdefer std.debug.print("{s} on {t}\n", .{ read.name, version });

            const expected = read.seen.at(version);

            if (expected == .refused) {
                try std.testing.expect(try is_refused(&built, read.source, version));

                continue;
            }

            const semantic = try built.build(read.source, version);

            try std.testing.expectEqual(0, python_checks_of(&built.front).len);
            try std.testing.expectEqual(expected, seen_by(semantic, read));
        }
    }
}

fn seen_by(semantic: *const Semantic, read: *const Read) Read.Seen {
    const reference = reference_probed(semantic, read);

    assert(reference.context == .load);

    const index = switch (reference.resolution) {
        .bound => |held| held,
        .builtin => return .cell,
        .external, .maybe, .unresolved => return .unbound,
    };

    const scope = semantic.at(index).scope;
    const kind = semantic.scope_at(scope).kind;

    if (reference.dead_zone) {
        assert(kind == .comprehension);
        assert(semantic.at(index).kind == .comprehension_variable);

        return .captured;
    }

    return switch (kind) {
        .class => .class,
        .comprehension => if (encloses(semantic, .{
            .scope = reference.scope,
            .target = scope,
        })) .own else .stored,
        .function => if (scope == 1) .outer else unreachable,
        .module => .global,
        .type => .type_parameter,
        else => unreachable,
    };
}

fn reference_probed(semantic: *const Semantic, read: *const Read) *const Reference {
    const offset = std.mem.find(u8, read.source, probe).? + probe.len;

    assert(std.mem.startsWith(u8, read.source[offset..], read.text));
    assert(std.mem.findPos(u8, read.source, offset, probe) == null);

    for (semantic.reference_slice()) |*held| {
        if (held.name.offset == offset) return held;
    }

    unreachable;
}

fn encloses(semantic: *const Semantic, options: struct { scope: u32, target: u32 }) bool {
    assert(options.scope < semantic.scope_count());
    assert(options.target < semantic.scope_count());

    var scope = options.scope;

    for (0..semantic.scope_count()) |_| {
        if (scope == options.target) return true;
        if (scope == 0) return false;

        scope = semantic.scope_at(scope).parent;
    }

    unreachable;
}

fn reached_by(semantic: *const Semantic, store: *const Store) Store.Reached {
    const offset = std.mem.find(u8, store.source, store.text).?;

    assert(std.mem.findPos(u8, store.source, offset + 1, store.text) == null);
    assert(std.mem.startsWith(u8, store.text, "value"));

    const scope = store_scope_of(semantic, @intCast(offset));

    return switch (semantic.scope_at(scope).kind) {
        .comprehension => .comprehension,
        .function => if (scope == 1) .outer else .middle,
        .module => .module,
        .type => .type_parameter,
        else => unreachable,
    };
}

fn store_scope_of(semantic: *const Semantic, offset: u32) u32 {
    assert(offset > 0);
    assert(semantic.count() > 0);

    for (semantic.binding_slice()) |*held| {
        if (held.name.offset != offset) continue;
        if (held.kind.binds()) return held.scope;
    }

    for (semantic.reference_slice()) |*held| {
        if (held.name.offset != offset) continue;
        if (held.context == .store) return semantic.at(held.resolution.bound).scope;
    }

    unreachable;
}

fn is_refused(built: *Built, source: []const u8, version: PythonVersion) !bool {
    assert(source.len > 0);
    assert(version.at_least(.py311));

    try built.front.parse(&built.scratch, .of(.python), source, &.{
        .globals = &.{},
        .python_version = version,
        .vocabulary = .empty,
    });

    if (built.front.diagnostics().len > 0) return true;
    return python_checks_of(&built.front).len > 0;
}
