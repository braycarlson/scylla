import collections.abc
import sys
import unicodedata

SCALAR_MAX = 0x10FFFF
SCALARS = range(SCALAR_MAX + 1)


def main() -> None:
    xid_continue = derived_of(sys.argv[1], name='XID_Continue')
    xid_start = derived_of(sys.argv[1], name='XID_Start')

    print(f'// Python Unicode {unicodedata.unidata_version}', file=sys.stderr)
    emit('xid_continue_since_17_ranges', ranges_of(since(xid_continue, is_xid_continue)))
    emit('xid_start_since_17_ranges', ranges_of(since(xid_start, is_xid_start)))


def derived_of(path: str, *, name: str) -> set[int]:
    if not path:
        message = 'derived_of needs the path of DerivedCoreProperties.txt'
        raise ValueError(message)

    if not name:
        message = 'derived_of needs a property name'
        raise ValueError(message)

    scalars = set()

    with open(path, encoding='utf-8') as held:
        header = held.readline()

        assert '17.0.0' in header, f'{path} is not Unicode 17.0.0'

        for line in held:
            fields = line.split('#')[0].split(';')

            if len(fields) != 2:
                continue

            if fields[1].strip() != name:
                continue

            bounds = fields[0].strip().split('..')

            scalars.update(range(int(bounds[0], 16), int(bounds[-1], 16) + 1))

    return scalars


def ranges_of(scalars: set[int]) -> list[tuple[int, int]]:
    if not scalars:
        message = 'ranges_of needs at least one scalar'
        raise ValueError(message)

    ordered = sorted(scalars)
    ranges = [(ordered[0], ordered[0])]

    for scalar in ordered[1:]:
        first, last = ranges[-1]

        if last == scalar - 1:
            ranges[-1] = (first, scalar)

            continue

        ranges.append((scalar, scalar))

    return ranges


def since(derived: set[int], holds: collections.abc.Callable[[int], bool]) -> set[int]:
    if not derived:
        message = 'since needs the scalars of the newer property'
        raise ValueError(message)

    newer = {scalar for scalar in derived if not holds(scalar)}
    older = {scalar for scalar in range(0x80, SCALAR_MAX + 1) if holds(scalar)}

    assert older <= derived, 'a Python identifier scalar is missing from the newer property'

    return newer


def is_xid_start(scalar: int) -> bool:
    if scalar not in SCALARS:
        message = f'{scalar:#x} is not a Unicode scalar'
        raise ValueError(message)

    return chr(scalar).isidentifier()


def is_xid_continue(scalar: int) -> bool:
    if scalar not in SCALARS:
        message = f'{scalar:#x} is not a Unicode scalar'
        raise ValueError(message)

    return ('a' + chr(scalar)).isidentifier()


def emit(name: str, ranges: list[tuple[int, int]]) -> None:
    if not name:
        message = 'emit needs a table name'
        raise ValueError(message)

    if not ranges:
        message = f'{name} has no ranges'
        raise ValueError(message)

    print(f'const {name} = [_]Range{{')

    for first, last in ranges:
        print(f'    .{{ .first = 0x{first:04x}, .last = 0x{last:04x} }},')

    print('};')
    print()


main()
