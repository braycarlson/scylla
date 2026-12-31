import ast
import json
import subprocess
import sys
import unicodedata


ALGORITHMIC = (
    'CJK UNIFIED IDEOGRAPH-',
    'EGYPTIAN HIEROGLYPH-',
    'HANGUL SYLLABLE ',
    'TANGUT IDEOGRAPH-',
)
BASE_MINOR = 8
BLOCK_LENGTH = 16
MARKER_FIRST = ord('!')
MARKER_LAST = ord('~')
PROBE_SCRIPT = (
    'import json, sys, unicodedata\n'
    'names = json.loads(sys.stdin.read())\n'
    'found = {}\n'
    'for name in names:\n'
    '    try:\n'
    '        character = unicodedata.lookup(name)\n'
    '    except KeyError:\n'
    '        continue\n'
    '    else:\n'
    '        found[name] = ord(character)\n'
    'payload = {"minor": sys.version_info.minor, "found": found}\n'
    'print(json.dumps(payload))\n'
)
SCALAR_MAX = 0x10FFFF


def main() -> None:
    if len(sys.argv) < 3:
        message = (
            'usage: python3.15 tools/unicode_names.py '
            'NameAliases.txt python3.8 python3.9 ...'
        )

        raise ValueError(message)

    aliases_path = sys.argv[1]
    executables = sys.argv[2:]
    scalars = explicit() | aliases_of(aliases_path)

    for name, scalar in scalars.items():
        if decoded(name) != scalar:
            message = f'{name!r} decodes to {decoded(name):x} rather than {scalar:x}'
            raise ValueError(message)

    since = since_of(scalars, executables)
    summary = f'Unicode {unicodedata.unidata_version}, {len(scalars)} names'

    print(summary, file=sys.stderr)
    sys.stdout.write(coded(scalars, since=since))


def aliases_of(path: str) -> dict[str, int]:
    if not path:
        message = 'aliases_of needs the path of NameAliases.txt'
        raise ValueError(message)

    aliases = {}

    with open(path, encoding='utf-8') as held:
        for line in held:
            line = line.strip()

            if not line:
                continue

            if line.startswith('#'):
                continue

            fields = line.split(';')
            aliases[fields[1]] = int(fields[0], 16)

    return aliases


def common_prefix_length(*, left: str, right: str) -> int:
    if not left:
        message = 'common_prefix_length needs a non-empty left name'
        raise ValueError(message)

    if not right:
        message = 'common_prefix_length needs a non-empty right name'
        raise ValueError(message)

    limit = min(len(left), len(right))

    for index in range(limit):
        if left[index] != right[index]:
            return index

    return limit


def coded(scalars: dict[str, int], *, since: dict[str, int]) -> str:
    if not scalars:
        message = 'coded needs at least one name'
        raise ValueError(message)

    if set(scalars) != set(since):
        message = 'coded needs a since minor version for every name'
        raise ValueError(message)

    lines = []
    previous = ''

    for index, name in enumerate(sorted(scalars)):
        opens_block = index % BLOCK_LENGTH == 0
        shared = 0 if opens_block else common_prefix_length(left=previous, right=name)
        marker = MARKER_FIRST + shared

        if marker > MARKER_LAST:
            message = f'{name!r} shares {shared} characters with the name before it'
            raise ValueError(message)

        minor = since[name]
        tag = '' if minor == BASE_MINOR else f';{minor}'

        lines.append(f'{chr(marker)}{name[shared:]};{scalars[name]:x}{tag}\n')
        previous = name

    return ''.join(lines)


def decoded(name: str) -> int:
    if not name:
        message = 'decoded needs a character name'
        raise ValueError(message)

    return ord(ast.literal_eval(f'"\\N{{{name}}}"'))


def explicit() -> dict[str, int]:
    scalars = {}

    for scalar in range(SCALAR_MAX + 1):
        name = unicodedata.name(chr(scalar), None)

        if name is None:
            continue

        if name.startswith(ALGORITHMIC):
            continue

        scalars[name] = scalar

    return scalars


def probe_version(executable: str, *, names_json: str) -> tuple[int, dict[str, int]]:
    if not executable:
        message = 'probe_version needs a Python executable path'
        raise ValueError(message)

    if not names_json:
        message = 'probe_version needs a JSON list of names'
        raise ValueError(message)

    command = [
        executable,
        '-c',
        PROBE_SCRIPT,
    ]

    completed = subprocess.run(
        command,
        check=True,
        input=names_json,
        stdout=subprocess.PIPE,
        text=True,
    )

    payload = json.loads(completed.stdout)
    minor = int(payload['minor'])
    found = payload['found']

    return (minor, found)


def since_of(scalars: dict[str, int], executables: list[str]) -> dict[str, int]:
    if not scalars:
        message = 'since_of needs at least one name'
        raise ValueError(message)

    if not executables:
        message = 'since_of needs per-version Python executables starting at 3.8'
        raise ValueError(message)

    names = sorted(scalars)
    names_json = json.dumps(names)
    probed = [probe_version(executable, names_json=names_json) for executable in executables]
    ordered = sorted(probed, key=lambda entry: entry[0])

    if ordered[0][0] != BASE_MINOR:
        message = f'earliest interpreter must be Python 3.{BASE_MINOR}, got 3.{ordered[0][0]}'
        raise ValueError(message)

    since = {}

    for minor, found in ordered:
        for name, scalar in found.items():
            if scalar != scalars[name]:
                continue

            if name not in since:
                since[name] = minor

    missing = set(scalars) - set(since)

    if missing:
        sample = sorted(missing)[0]
        message = (
            f'{len(missing)} names did not resolve in any interpreter, '
            f'starting with {sample!r}'
        )

        raise ValueError(message)

    return since


if __name__ == '__main__':
    main()
