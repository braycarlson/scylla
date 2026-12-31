import encodings
import encodings.aliases
import pkgutil
import re
import sys

BYTE_FIRST = 0x80
BYTE_LAST = 0xFF
COLUMNS = 16
FAMILIES = re.compile(r'cp125\d|iso8859_\d+|latin_1')
UNDEFINED = '----'


def main() -> None:
    held = modules()

    print(f'Python {sys.version.split()[0]}, {len(held)} encodings', file=sys.stderr)
    sys.stdout.write(''.join(coded(module) for module in held))


def coded(module: str) -> str:
    if not FAMILIES.fullmatch(module):
        message = f'{module!r} is no single byte encoding to carry'
        raise ValueError(message)

    if any(decoded(module, byte) != chr(byte) for byte in range(BYTE_FIRST)):
        message = f'{module!r} decodes an ASCII byte to another character'
        raise ValueError(message)

    scalars = [decoded(module, byte) for byte in range(BYTE_FIRST, BYTE_LAST + 1)]
    defined = [scalar for scalar in scalars if scalar is not None]

    if len(set(defined)) != len(defined):
        message = f'{module!r} decodes two bytes to one character'
        raise ValueError(message)

    entries = [UNDEFINED if scalar is None else f'{ord(scalar):04x}' for scalar in scalars]

    if any(len(entry) != len(UNDEFINED) for entry in entries):
        message = f'{module!r} decodes a byte past U+FFFF'
        raise ValueError(message)

    rows = [' '.join(entries[at:at + COLUMNS]) for at in range(0, len(entries), COLUMNS)]

    return '\n'.join([module, *rows, ''])


def decoded(module: str, byte: int) -> str | None:
    if not module:
        message = 'decoded needs a module name'
        raise ValueError(message)

    if byte not in range(BYTE_LAST + 1):
        message = f'{byte} is not a byte'
        raise ValueError(message)

    try:
        return bytes([byte]).decode(module)
    except UnicodeDecodeError:
        return None


def modules() -> list[str]:
    aliases = encodings.aliases.aliases
    names = [held.name for held in pkgutil.iter_modules(encodings.__path__)]
    carried = [name for name in names if FAMILIES.fullmatch(name)]

    return sorted(name for name in carried if aliases.get(name, name) == name)


if __name__ == '__main__':
    main()
