import json
import pathlib
import subprocess
import sys

COLUMNS = 8
SCALAR_COUNT = 0x110000
SINCE_BITS = 4
VERSIONS = ('3.8', '3.9', '3.10', '3.11', '3.12', '3.13', '3.14', '3.15')

HEADER = """const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const scalar_max: u21 = 0x10ffff;
const since_bits = 4;

"""

FOOTER = """
comptime {
    @setEvalBranchQuota(8_000);

    assert(@backingInt(PythonVersion.py38) == 0);
    assert(runs[0] >> since_bits == 0);

    for (runs[1..], runs[0 .. runs.len - 1]) |run, previous| {
        assert(run >> since_bits > previous >> since_bits);
        assert(run >> since_bits <= scalar_max);
    }
}

pub fn is_printable(scalar: u21, version: PythonVersion) bool {
    assert(scalar <= scalar_max);

    const index = std.sort.partitionPoint(u32, &runs, scalar, starts_by);

    assert(index > 0);

    const since = runs[index - 1] & ((1 << since_bits) - 1);

    if (since == 0) return false;

    return @as(u32, @backingInt(version)) + 1 >= since;
}

fn starts_by(scalar: u21, run: u32) bool {
    return run >> since_bits <= scalar;
}

test "printable scalars follow the Unicode data of each version" {
    try std.testing.expect(is_printable(' ', .py38));
    try std.testing.expect(!is_printable(0x1f, .py315));
    try std.testing.expect(!is_printable(0x200b, .py315));
    try std.testing.expect(!is_printable(0xe000, .py315));
    try std.testing.expect(!is_printable(0x08be, .py38));
    try std.testing.expect(is_printable(0x08be, .py39));
    try std.testing.expect(!is_printable(0x0870, .py310));
    try std.testing.expect(is_printable(0x0870, .py311));
    try std.testing.expect(!is_printable(scalar_max, .py315));
}
"""


def main() -> None:
    directory = pathlib.Path(sys.argv[1])
    runs = runs_of([printable_of(directory / f'python{version}') for version in VERSIONS])
    lines = []

    for start in range(0, len(runs), COLUMNS):
        row = ', '.join(f'0x{run:07x}' for run in runs[start : start + COLUMNS])
        lines.append(f'    {row},\n')

    sys.stdout.write(f'{HEADER}const runs = [_]u32{{\n{"".join(lines)}}};\n{FOOTER}')


def printable_of(interpreter: pathlib.Path) -> frozenset[int]:
    if not interpreter.is_file():
        message = f'{interpreter} is not an interpreter'
        raise ValueError(message)

    script = (
        'import json;'
        f'print(json.dumps([held for held in range({SCALAR_COUNT}) if chr(held).isprintable()]))'
    )

    result = subprocess.run(
        [str(interpreter), '-I', '-c', script],
        capture_output=True,
        check=True,
        text=True,
    )

    scalars = frozenset(json.loads(result.stdout))

    assert ord(' ') in scalars, f'{interpreter} does not print a space'
    assert 0 not in scalars, f'{interpreter} prints the null character'

    return scalars


def runs_of(versions: list[frozenset[int]]) -> list[int]:
    if len(versions) != len(VERSIONS):
        message = f'runs_of needs {len(VERSIONS)} versions'
        raise ValueError(message)

    for older, newer in zip(versions, versions[1:]):
        assert older <= newer, 'a printable scalar became non-printable in a newer version'

    runs = []
    previous = None

    for scalar in range(SCALAR_COUNT):
        since = 0

        for index, scalars in enumerate(versions):
            if scalar in scalars:
                since = index + 1

                break

        if since != previous:
            runs.append(scalar << SINCE_BITS | since)

        previous = since

    return runs


main()
