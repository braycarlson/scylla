import itertools
import json
import subprocess
import sys
import unicodedata


COLUMNS_MAX = 100
HANGUL_FIRST = 0xAC00
HANGUL_LAST = 0xD7A3
PLAIN = frozenset(chr(scalar) for scalar in range(0x20, 0x7F)) - frozenset('"\\')
SCALAR_MAX = 0x10FFFF
SCALARS = range(SCALAR_MAX + 1)
BASE_PROBE_SCRIPT = (
    'import json, unicodedata\n'
    'comb = {s: unicodedata.combining(chr(s)) for s in range(0x110000) '
    'if unicodedata.combining(chr(s))}\n'
    'decomp = {}\n'
    'for s in range(0x80, 0x110000):\n'
    '    if 0xAC00 <= s <= 0xD7A3:\n'
    '        continue\n'
    '    held = unicodedata.normalize("NFKD", chr(s))\n'
    '    if held != chr(s):\n'
    '        decomp[s] = held\n'
    'comp = []\n'
    'for s in range(0x110000):\n'
    '    mapping = unicodedata.decomposition(chr(s))\n'
    '    if not mapping or mapping.startswith("<"):\n'
    '        continue\n'
    '    parts = [int(part, 16) for part in mapping.split()]\n'
    '    if len(parts) == 2 and unicodedata.normalize("NFC", chr(s)) == chr(s):\n'
    '        comp.append([parts[0], parts[1], s])\n'
    'payload = {"combining": comb, "compositions": sorted(comp), "decompositions": decomp}\n'
    'print(json.dumps(payload))\n'
)


def main() -> None:
    if len(sys.argv) == 1:
        emit_full()
    elif len(sys.argv) == 2:
        emit_delta(sys.argv[1])
    else:
        message = 'usage: python3 tools/unicode_nfkc.py [base_python]'
        raise ValueError(message)


def combining_of(scalar: int) -> int:
    if scalar not in SCALARS:
        message = f'{scalar:#x} is not a Unicode scalar'
        raise ValueError(message)

    return unicodedata.combining(chr(scalar))


def combining_ranges() -> list[tuple[int, int, int]]:
    ranges = []

    for held, run in itertools.groupby(SCALARS, key=combining_of):
        if held == 0:
            continue

        scalars = list(run)
        entry = (scalars[0], scalars[-1], held)

        ranges.append(entry)

    return ranges


def compositions() -> list[tuple[int, int, int]]:
    pairs = []

    for scalar in range(SCALAR_MAX + 1):
        mapping = unicodedata.decomposition(chr(scalar))

        if not mapping:
            continue

        if mapping.startswith('<'):
            continue

        parts = [int(part, 16) for part in mapping.split()]

        if len(parts) != 2:
            continue

        if unicodedata.normalize('NFC', chr(scalar)) != chr(scalar):
            continue

        entry = (parts[0], parts[1], scalar)

        pairs.append(entry)

    return sorted(pairs)


def decompositions() -> list[tuple[int, str]]:
    mapped = []

    for scalar in range(0x80, SCALAR_MAX + 1):
        if HANGUL_FIRST <= scalar <= HANGUL_LAST:
            continue

        held = unicodedata.normalize('NFKD', chr(scalar))

        if held == chr(scalar):
            continue

        entry = (scalar, held)

        mapped.append(entry)

    return mapped


def escaped(text: str) -> list[str]:
    if not text:
        message = 'escaped needs a mapping'
        raise ValueError(message)

    pieces = []

    for character in text:
        if character in PLAIN:
            pieces.append(character)

            continue

        pieces.append(f'\\u{{{ord(character):x}}}')

    return pieces


def emit_decomposition(scalar: int, text: str) -> None:
    if scalar not in SCALARS:
        message = f'{scalar:#x} is not a Unicode scalar'
        raise ValueError(message)

    if not text:
        message = f'{scalar:#x} has no mapping'
        raise ValueError(message)

    pieces = escaped(text)
    line = f'    .{{ .mapped = "{"".join(pieces)}", .scalar = 0x{scalar:04x} }},'

    if len(line) <= COLUMNS_MAX:
        print(line)

        return

    chunks = ['']

    for piece in pieces:
        if len(chunks[-1]) + len(piece) > COLUMNS_MAX - 24:
            chunks.append('')

        chunks[-1] += piece

    print('    .{')
    print(f'        .mapped = "{chunks[0]}" ++')

    for index, chunk in enumerate(chunks[1:], start=1):
        tail = ',' if index == len(chunks) - 1 else ' ++'
        print(f'            "{chunk}"{tail}')

    print(f'        .scalar = 0x{scalar:04x},')
    print('    },')


def combining_delta_ranges(base_combining: dict[int, int]) -> list[tuple[int, int, int]]:
    if not base_combining:
        message = 'combining_delta_ranges needs base combining classes'
        raise ValueError(message)

    grouped = []

    for scalar in SCALARS:
        held = combining_of(scalar)
        prior = base_combining.get(scalar, 0)

        if held == prior:
            continue

        if prior != 0:
            message = f'combining class changed for {scalar:#x}: {prior} -> {held}'
            raise ValueError(message)

        if grouped:
            first, last, group_class = grouped[-1]

            if last == scalar - 1:
                if group_class == held:
                    grouped[-1] = (first, scalar, held)

                    continue

        entry = (scalar, scalar, held)

        grouped.append(entry)

    return grouped


def emit_delta(base_executable: str) -> None:
    if not base_executable:
        message = 'emit_delta needs a base Python executable path'
        raise ValueError(message)

    command = [
        base_executable,
        '-c',
        BASE_PROBE_SCRIPT,
    ]

    completed = subprocess.run(
        command,
        check=True,
        stdout=subprocess.PIPE,
        text=True,
    )

    base = json.loads(completed.stdout)
    base_combining = {int(key): value for key, value in base['combining'].items()}
    base_compositions = {tuple(item) for item in base['compositions']}
    compositions_current = set(compositions())

    if compositions_current != base_compositions:
        message = 'composition delta is non-empty; full composition tables are required'
        raise ValueError(message)

    grouped = combining_delta_ranges(base_combining)
    edition = unicodedata.unidata_version.split('.')[0]

    print(f'// Unicode {unicodedata.unidata_version} delta', file=sys.stderr)
    print(f'pub const combining_classes_{edition} = [_]Combining{{')

    for first, last, held in grouped:
        print(f'    .{{ .class = {held}, .first = 0x{first:04x}, .last = 0x{last:04x} }},')

    print('};')
    print()
    print('pub const decomposition_delta = [_]Decomposition{')

    base_decompositions = {int(key): value for key, value in base['decompositions'].items()}

    for scalar, text in decompositions():
        if base_decompositions.get(scalar) != text:
            emit_decomposition(scalar, text)

    print('};')


def emit_full() -> None:
    print(f'// Unicode {unicodedata.unidata_version}', file=sys.stderr)
    print('pub const combining_classes = [_]Combining{')

    for first, last, held in combining_ranges():
        print(f'    .{{ .class = {held}, .first = 0x{first:04x}, .last = 0x{last:04x} }},')

    print('};')
    print()
    print('pub const compositions = [_]Composition{')

    for first, second, composite in compositions():
        line = (
            f'    .{{ .composite = 0x{composite:04x}, .first = 0x{first:04x}, '
            f'.second = 0x{second:04x} }},'
        )

        print(line)

    print('};')
    print()
    print('pub const decompositions = [_]Decomposition{')

    for scalar, text in decompositions():
        emit_decomposition(scalar, text)

    print('};')


if __name__ == '__main__':
    main()
