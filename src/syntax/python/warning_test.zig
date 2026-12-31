const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const CheckWarning = @import("warning.zig").CheckWarning;
const Front = @import("../front.zig").Front;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const WarningCategory = @import("warning.zig").WarningCategory;
const WarningKind = @import("warning.zig").WarningKind;
const python_warnings_of = @import("../front.zig").python_warnings_of;

const Case = struct {
    first: PythonVersion,
    last: PythonVersion,
    rows: []const Row,
    source: []const u8,
};

const Row = struct {
    WarningCategory,
    WarningKind,
    u32,
};

const cases = [_]Case{
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\n\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 3 }},
        .source = "x = f'''\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''a\n\nb\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 5 }},
        .source = "x = f'''a\n\nb\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\n{y}\n\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 4 }},
        .source = "x = f'''\n{y}\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''{y}\n\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 3 }},
        .source = "x = f'''{y}\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\\d\n'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = f'''\\d\n'''\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "x = f'''\n\n\\777'''\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_octal_escape, 1 }},
        .source = "x = f'''\n\n\\777'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_octal_escape, 5 }},
        .source = "x = f'''\n\n\\777'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 2 }},
        .source = "x = 1\ny = f'''\n\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 4 }},
        .source = "x = 1\ny = f'''\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''a\n\\d{y}'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 3 }},
        .source = "x = f'''a\n\\d{y}'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''{y}\na\\d\nb'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 4 }},
        .source = "x = f'''{y}\na\\d\nb'''\n",
    },
    .{
        .first = .py38,
        .last = .py39,
        .rows = &.{},
        .source = "x = t'''a\n{y}\n\\d'''\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = t'''a\n{y}\n\\d'''\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .rows = &.{},
        .source = "x = t'''a\n{y}\n\\d'''\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 4 }},
        .source = "x = t'''a\n{y}\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\\d\n{y}\n'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 3 }},
        .source = "x = f'''\\d\n{y}\n'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''{y:\n\\d}\n'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = f'''{y:\n\\d}\n'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''{y:\n\\N{BULLET}\n\\d}\n'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 3 }},
        .source = "x = f'''{y:\n\\N{BULLET}\n\\d}\n'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = f'''{f'\\d'}\n\\w'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{
            .{ .syntax, .invalid_escape, 1 },
            .{ .syntax, .invalid_escape, 3 },
        },
        .source = "x = f'''{f'\\d'}\n\\w'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\\d{{\n\\w}}\n\\q'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{
            .{ .syntax, .invalid_escape, 3 },
            .{ .syntax, .invalid_escape, 4 },
        },
        .source = "x = f'''\\d{{\n\\w}}\n\\q'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'''\n\\{y}\n\\}}'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{
            .{ .syntax, .invalid_escape, 2 },
            .{ .syntax, .invalid_escape, 3 },
        },
        .source = "x = f'''\n\\{y}\n\\}}'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '''\n\\d'''\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = '''\n\\d'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = b'''\r\n\\d'''\r\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = b'''\r\n\\d'''\r\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = ('a'\nf'\\d')\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 2 }},
        .source = "x = ('a'\nf'\\d')\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = ('a'\nf'\\d')\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '\\\n\\d'\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "x = '\\\n\\d'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = fr'{x:\\d}'\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = fr'{x:\\d}'\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'{x:\\d}'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = rf'{x:>\\q}'\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = rf'{x:>\\q}'\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = rf'{x:>\\q}'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = fr'{x:{y}\\d}'\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = fr'{x:{y}\\d}'\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'{x:{y}\\d}'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = fr'\\d{x:\\w}'\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = fr'\\d{x:\\w}'\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'\\d{x:\\w}'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = fr'{x:{y:\\d}}'\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = fr'{x:{y:\\d}}'\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'{x:{y:\\d}}'\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{},
        .source = "x = fr'''{x:\\d}'''\n",
    },
    .{
        .first = .py312,
        .last = .py312,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = fr'''{x:\\d}'''\n",
    },
    .{
        .first = .py313,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'''{x:\\d}'''\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'{x:\\d}'\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = f'{x:\\d}'\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "x = fr'{x:\\{y}}'\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import x\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import x\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from .lazy import x\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy import\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy as y import x\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy import x,\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy import (x\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import x y\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import x y\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import *, x\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import *, x\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import x as\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import x as\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import (x, y as z,)\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import (x, y as z,)\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "from . lazy import ()\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from .. lazy import (x # c\n, y)\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from .. lazy import (x # c\n, y)\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . \\\nlazy import x\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 2 }},
        .source = "from . \\\nlazy import x\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "y = )\nfrom . lazy import x\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import x.y\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import x.y\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "x = 1 2\ny = '\\d'\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{},
        .source = "y = '\\d'\nx = 1 2\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "y = '\\d'\nx = 1 2\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "y = '\\d'\nx = 1 2\n",
    },
    .{
        .first = .py38,
        .last = .py39,
        .rows = &.{},
        .source = "x = a '\\d'\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = a '\\d'\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{},
        .source = "x = a '\\d'\n",
    },
    .{
        .first = .py38,
        .last = .py39,
        .rows = &.{},
        .source = "x = t'\\{x}'\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = t'\\{x}'\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .rows = &.{},
        .source = "x = t'\\{x}'\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = t'\\{x}'\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{},
        .source = "x = '\\d' 1\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '\\d' 1\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = '\\d' 1\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{},
        .source = "def f():\n    y = '\\d'\nx = )\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 2 }},
        .source = "def f():\n    y = '\\d'\nx = )\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 2 }},
        .source = "def f():\n    y = '\\d'\nx = )\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "x is 1\ny = )\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "assert (x, 1)\ny = )\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "x = [1 2]\nx is 1\n",
    },
    .{
        .first = .py38,
        .last = .py39,
        .rows = &.{},
        .source = "x = 1 if 1else 2\ny = )\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .rows = &.{.{ .deprecation, .number_followed_by_keyword, 1 }},
        .source = "x = 1 if 1else 2\ny = )\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{.{ .syntax, .number_followed_by_keyword, 1 }},
        .source = "x = 1 if 1else 2\ny = )\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "y = )\nx = 1 if 1else 2\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{},
        .source = "x = ['\\d' 2]\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = ['\\d' 2]\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = ['\\d' 2]\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = f'\\d{a b}\\e'\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{},
        .source = "x = f'\\d{a b}\\e'\n",
    },
    .{
        .first = .py38,
        .last = .py38,
        .rows = &.{},
        .source = "x = '\\d' $\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '\\d' $\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = '\\d' $\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '\\d' '\\x'\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = '\\d' '\\x'\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "1()\nreturn 1\n2()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "1()\nnonlocal x\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "1()\nfrom __future__ import nope\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{},
        .source = "1()\nfrom __future__ import nope\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{},
        .source = "def f():\n    try: pass\n    finally: return 1\nfrom __future__ import nope\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .finally_return, 3 }},
        .source = "def f():\n    try: pass\n    finally: return 1\nfrom __future__ import nope\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{},
        .source = "def f():\n    try: pass\n    finally: return 1\nnonlocal x\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .finally_return, 3 }},
        .source = "def f():\n    try: pass\n    finally: return 1\nnonlocal x\n",
    },
    .{
        .first = .py38,
        .last = .py314,
        .rows = &.{},
        .source = "from . lazy import x\n1 = 2\n",
    },
    .{
        .first = .py315,
        .last = .py315,
        .rows = &.{.{ .syntax, .relative_lazy_import, 1 }},
        .source = "from . lazy import x\n1 = 2\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "'\\d' = 1\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "'\\d' = 1\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "'\\d'\ndel f()\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "'\\d'\ndel f()\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "f(a='\\d', '\\e')\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "f(a='\\d', '\\e')\n",
    },
    .{
        .first = .py38,
        .last = .py311,
        .rows = &.{.{ .deprecation, .invalid_escape, 1 }},
        .source = "x = '\\d'\nx = f'{}'\n",
    },
    .{
        .first = .py312,
        .last = .py315,
        .rows = &.{.{ .syntax, .invalid_escape, 1 }},
        .source = "x = '\\d'\nx = f'{}'\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "('%s' % (x,))()\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "('%s' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%d' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%s' % (x, y))[0]\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "('%-10.3s%%' % (x,))['a']\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{.{ .syntax, .sequence_index_invalid, 1 }},
        .source = "('%-10.3s%%' % (x,))['a']\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "[1]['\\x25s' % (x,)]\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{.{ .syntax, .sequence_index_invalid, 1 }},
        .source = "[1]['\\x25s' % (x,)]\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%123s' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{},
        .source = "('a' % ())()\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "('a' % ())()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('a' + '%s') % (x,)\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "(('a' + '%s') % (x,))()\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "(('a' + '%s') % (x,))()\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{},
        .source = "(('a' + '%s') % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%s' % (*x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%*s' % (x, y))()\n",
    },
    .{
        .first = .py38,
        .last = .py310,
        .rows = &.{},
        .source = "(r'%s\\d' % (x,))()\n",
    },
    .{
        .first = .py311,
        .last = .py315,
        .rows = &.{.{ .syntax, .literal_not_callable, 1 }},
        .source = "(r'%s\\d' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "(b'%s' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "('%' % (x,))()\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{},
        .source = "def f():\n    for x in y:\n        try: pass\n" ++
            "        finally:\n            class A: return 1\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .finally_return, 5 }},
        .source = "def f():\n    for x in y:\n        try: pass\n" ++
            "        finally:\n            class A: return 1\n",
    },
    .{
        .first = .py38,
        .last = .py313,
        .rows = &.{},
        .source = "def f():\n    for x in y:\n        try: pass\n" ++
            "        finally:\n            class A: break\n",
    },
    .{
        .first = .py314,
        .last = .py315,
        .rows = &.{.{ .syntax, .finally_break, 5 }},
        .source = "def f():\n    for x in y:\n        try: pass\n" ++
            "        finally:\n            class A: break\n",
    },
    .{
        .first = .py38,
        .last = .py315,
        .rows = &.{},
        .source = "def f():\n    try: pass\n    finally:\n" ++
            "        class A:\n            def g(self): return 1\n",
    },
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 12,
    .node_count_max = 1 << 10,
    .semantic = .{
        .binding_count_max = 1 << 8,
        .fact_count_max = 1 << 6,
        .reference_count_max = 1 << 8,
        .scope_count_max = 1 << 6,
    },
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 10,
};

fn case_expect(front: *Front, scratch: *Front.Scratch, case: *const Case) !void {
    assert(case.source.len > 0);
    assert(case.last.at_least(case.first));

    for (std.enums.values(PythonVersion)) |version| {
        const is_covered = version.at_least(case.first) and case.last.at_least(version);
        if (!is_covered) continue;

        try front.parse(scratch, .of(.python), case.source, &.{ .python_version = version });

        const warnings = python_warnings_of(front);

        errdefer std.debug.print("{s} at {t}: {any}\n", .{ case.source, version, warnings });

        for (case.rows) |row| try std.testing.expect(holds(warnings, row));
        for (warnings) |warning| try std.testing.expect(owes(case.rows, &warning));
    }
}

fn holds(warnings: []const CheckWarning, row: Row) bool {
    assert(row[2] >= 1);

    for (warnings) |warning| {
        if (matches(&warning, row)) return true;
    }

    return false;
}

fn matches(warning: *const CheckWarning, row: Row) bool {
    assert(row[2] >= 1);
    assert(warning.line >= 1);

    return warning.category == row[0] and warning.kind == row[1] and warning.line == row[2];
}

fn owes(rows: []const Row, warning: *const CheckWarning) bool {
    assert(rows.len <= cases.len);
    assert(warning.line >= 1);

    for (rows) |row| {
        if (matches(warning, row)) return true;
    }

    return false;
}

test "every warning stands on the line and in the files cpython gives it" {
    const gpa = std.testing.allocator;
    var front: Front = undefined;
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.python));
    defer scratch.deinit(gpa);

    try front.init(gpa, &capacity, .python);
    defer front.deinit(gpa);

    for (&cases) |*case| try case_expect(&front, &scratch, case);
}
