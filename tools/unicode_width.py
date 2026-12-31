import re
import sys


CONTROLS = range(0x80, 0xA0)
DEVANAGARI_CARET = 0xA8FA
HANGUL_CHOSEONG_FILLER = 0x115F
IGNORED = ('Default_Ignorable_Code_Point', 'Grapheme_Extend')
KHMER_INDEPENDENT_VOWEL_QAA = 0x17A4
PREPENDED = (0x0605, 0x070F, 0x0890, 0x0891, 0x08E2)
SCALAR_MAX = 0x10FFFF
TIFINAGH_CONSONANT_JOINER = 0x2D7F
VERSION = re.compile(r'-(\d+\.\d+\.\d+)\.txt$')


def main() -> None:
    if len(sys.argv) != 2:
        message = 'usage: python3 tools/unicode_width.py UCD_DIRECTORY'
        raise ValueError(message)

    directory = sys.argv[1]
    version = version_of(directory)
    zero = zero_of(directory)

    print(f'// Unicode {version}, unicode-width 0.2.2', file=sys.stderr)
    emit('wide_ranges', ranges_of(wide_of(directory, zero)))
    emit('zero_ranges', ranges_of(zero))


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


def property_of(directory: str, *, name: str, values: tuple[str, ...]) -> set[int]:
    if not directory:
        message = 'property_of needs the directory of the Unicode data files'
        raise ValueError(message)

    if not name:
        message = f'property_of needs the name of a file in {directory}'
        raise ValueError(message)

    if not values:
        message = f'property_of needs the values to read from {name}'
        raise ValueError(message)

    scalars = set()

    with open(f'{directory}/{name}', encoding='utf-8') as held:
        for line in held:
            fields = [field.strip() for field in line.split('#')[0].split(';')]

            if len(fields) != 2:
                continue

            if fields[1] not in values:
                continue

            bounds = fields[0].split('..')

            scalars.update(range(int(bounds[0], 16), int(bounds[-1], 16) + 1))

    if not scalars:
        message = f'{name} gives no scalar the value {" or ".join(values)}'
        raise ValueError(message)

    return scalars


def ranges_of(scalars: set[int]) -> list[tuple[int, int]]:
    if not scalars:
        message = 'ranges_of needs at least one scalar'
        raise ValueError(message)

    if max(scalars) > SCALAR_MAX:
        message = f'{max(scalars):#x} is not a Unicode scalar'
        raise ValueError(message)

    ranges = []
    first = min(scalars)
    last = first

    for scalar in sorted(scalars):
        if scalar > last + 1:
            ranges.append((first, last))
            first = scalar

        last = scalar

    ranges.append((first, last))

    return ranges


def version_of(directory: str) -> str:
    if not directory:
        message = 'version_of needs the directory of the Unicode data files'
        raise ValueError(message)

    found = set()

    for name in (
        'DerivedCoreProperties.txt',
        'EastAsianWidth.txt',
        'GraphemeBreakProperty.txt',
        'HangulSyllableType.txt',
        'PropList.txt',
    ):
        with open(f'{directory}/{name}', encoding='utf-8') as held:
            header = held.readline().strip()

        match = VERSION.search(header)

        if match is None:
            message = f'{name} names no Unicode version on its first line'
            raise ValueError(message)

        found.add(match.group(1))

    if len(found) != 1:
        message = f'the data files mix the Unicode versions {sorted(found)}'
        raise ValueError(message)

    return found.pop()


def wide_of(directory: str, zero: set[int]) -> set[int]:
    if not directory:
        message = 'wide_of needs the directory of the Unicode data files'
        raise ValueError(message)

    if not zero:
        message = 'wide_of needs the scalars of no width'
        raise ValueError(message)

    wide = property_of(directory, name='EastAsianWidth.txt', values=('F', 'W'))

    wide.add(KHMER_INDEPENDENT_VOWEL_QAA)

    return wide - zero


def zero_of(directory: str) -> set[int]:
    if not directory:
        message = 'zero_of needs the directory of the Unicode data files'
        raise ValueError(message)

    joined = property_of(directory, name='HangulSyllableType.txt', values=('T', 'V'))
    marks = property_of(
        directory,
        name='PropList.txt',
        values=('Prepended_Concatenation_Mark',),
    )
    prepended = property_of(directory, name='GraphemeBreakProperty.txt', values=('Prepend',))
    zero = property_of(directory, name='DerivedCoreProperties.txt', values=IGNORED)

    zero.update(joined)
    zero.update(prepended - marks)
    zero.update(CONTROLS)
    zero.update(PREPENDED)
    zero.add(DEVANAGARI_CARET)

    return zero - {HANGUL_CHOSEONG_FILLER, TIFINAGH_CONSONANT_JOINER}


if __name__ == '__main__':
    main()
