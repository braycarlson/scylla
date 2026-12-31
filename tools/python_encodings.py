import ast
import codecs
import encodings
import encodings.aliases
import pkgutil
import sys

import charmaps

SAMPLE = b'x = 1\n'


def main() -> None:
    aliases = encodings.aliases.aliases
    names = sorted(held.name for held in pkgutil.iter_modules(encodings.__path__))
    unaliased = [name for name in names if name not in aliases]
    modules = [name for name in unaliased if loads(name)]

    print(f'Python {sys.version.split()[0]}', file=sys.stderr)
    print('\n'.join(table('aliases', sorted(aliases))))
    print()
    print('\n'.join(table('modules', modules)))


def accepted(name: str) -> bool:
    if not name:
        message = 'accepted needs a module name or an alias'
        raise ValueError(message)

    declared = b'# coding: ' + name.encode('ascii') + b'\n' + SAMPLE

    try:
        ast.parse(declared, 'sample.py')
    except SyntaxError:
        return False

    return True


def codec_of(name: str) -> str | None:
    if not name:
        message = 'codec_of needs a module name or an alias'
        raise ValueError(message)

    canonical = codecs.lookup(name).name

    if canonical in ('utf-8', 'utf-8-sig'):
        return '.utf_8'

    if canonical == 'ascii':
        return '.ascii'

    for module in charmaps.modules():
        if codecs.lookup(module).name == canonical:
            return f'Codec{{ .charmap = .{module} }}'

    if accepted(name):
        return '.unsupported'

    return None


def entry(name: str, *, codec: str) -> str:
    if not name:
        message = 'entry needs a module name or an alias'
        raise ValueError(message)

    if not codec.startswith(('.', 'Codec{')):
        message = f'{codec!r} is not a Codec value'
        raise ValueError(message)

    declared = b'# coding: ' + name.encode('ascii') + b'\n' + SAMPLE

    ast.parse(declared, 'sample.py')

    return f'    .{{ "{name}", {codec} }},'


def loads(module: str) -> bool:
    if not module:
        message = 'loads needs a module name or an alias'
        raise ValueError(message)

    try:
        codecs.lookup(module)
    except LookupError:
        return False

    return True


def table(title: str, names: list[str]) -> list[str]:
    if not title:
        message = 'table needs a title'
        raise ValueError(message)

    if not names:
        message = 'table needs names'
        raise ValueError(message)

    held = [(name, codec_of(name)) for name in names if loads(name)]
    entries = [entry(name, codec=codec) for name, codec in held if codec is not None]

    return [
        f'const {title} = std.StaticStringMap(Codec).initComptime(.{{',
        *entries,
        '});',
    ]


main()
