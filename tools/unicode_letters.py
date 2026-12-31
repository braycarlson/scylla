import sys

from unicode_ranges import SCALAR_MAX, derived_of, emit, ranges_of

DIGIT_CATEGORIES = ('Nd',)
LETTER_CATEGORIES = ('Ll', 'Lm', 'Lo', 'Lt', 'Lu')
VERSION_GO = '15.0.0'
VERSION_ODIN = '9.0.0'


def main() -> None:
    if len(sys.argv) != 6:
        message = (
            'usage: python3 tools/unicode_letters.py VERSION DerivedCoreProperties.txt '
            'DerivedGeneralCategory.txt DerivedGeneralCategory-15.0.0.txt '
            'DerivedGeneralCategory-9.0.0.txt'
        )
        raise ValueError(message)

    version, derived_path, path, path_go, path_odin = sys.argv[1:]
    derived = derived_of(derived_path, name='Alphabetic')
    alphabetic = {scalar for scalar in derived if scalar >= 0x80}
    digits = scalars_of(path, categories=DIGIT_CATEGORIES, version=version)
    letters = scalars_of(path, categories=LETTER_CATEGORIES, version=version)
    letters_beyond_ascii = {scalar for scalar in letters if scalar >= 0x80}

    emit_difference(
        'alphabetic_beyond_letter_ranges',
        held=alphabetic,
        removed=letters_beyond_ascii,
    )

    for name, held, version_held, path_held in (
        ('digit_after_15_ranges', digits, VERSION_GO, path_go),
        ('digit_after_9_ranges', digits, VERSION_ODIN, path_odin),
        ('letter_after_15_ranges', letters, VERSION_GO, path_go),
        ('letter_after_9_ranges', letters, VERSION_ODIN, path_odin),
    ):
        categories = DIGIT_CATEGORIES if held is digits else LETTER_CATEGORIES
        removed = scalars_of(path_held, categories=categories, version=version_held)

        emit_difference(name, held=held, removed=removed)


def scalars_of(path: str, *, categories: tuple[str, ...], version: str) -> set[int]:
    if not path:
        message = 'scalars_of needs the path of DerivedGeneralCategory.txt'
        raise ValueError(message)

    if not categories:
        message = 'scalars_of needs at least one category'
        raise ValueError(message)

    if not version:
        message = f'scalars_of needs the Unicode version of {path}'
        raise ValueError(message)

    scalars = set()

    with open(path, encoding='utf-8') as held:
        header = held.readline()

        assert version in header, f'{path} is not Unicode {version}'

        for line in held:
            fields = line.split('#')[0].split(';')

            if len(fields) != 2:
                continue

            if fields[1].strip() not in categories:
                continue

            bounds = fields[0].strip().split('..')
            scalars.update(range(int(bounds[0], 16), int(bounds[-1], 16) + 1))

    assert max(scalars) <= SCALAR_MAX

    return scalars


def emit_difference(name: str, *, held: set[int], removed: set[int]) -> None:
    if not name:
        message = 'emit_difference needs a table name'
        raise ValueError(message)

    if not held:
        message = f'{name} has nothing to start from'
        raise ValueError(message)

    assert removed <= held, f'{name}: a newer Unicode version lost a scalar'

    emit(name, ranges_of((held - removed).__contains__))


if __name__ == '__main__':
    main()
