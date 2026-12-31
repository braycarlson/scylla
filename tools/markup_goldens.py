import argparse
import collections
import functools
import itertools
import json
import pathlib
import re
import subprocess
import tempfile
import types

import django
import html5lib
from django.conf import settings

FIXTURES = pathlib.Path(__file__).resolve().parent.parent / 'tests' / 'fixtures'
DJANGO_FIXTURE = FIXTURES / 'golden-django-diagnostics.json'
HTML_FIXTURE = FIXTURES / 'golden-html-diagnostics.json'

APPLICATIONS = (
    'django.contrib.admin',
    'django.contrib.auth',
    'django.contrib.contenttypes',
    'django.contrib.flatpages',
    'django.contrib.humanize',
    'django.contrib.sites',
)

DJANGO_ADVANCING = ('do_block_translate', 'do_if')

DJANGO_MESSAGES = (
    (r'appears more than once$', 'repeated_block_name'),
    (r'^Partial .* is already defined', 'repeated_block_name'),
    (r'cannot appear more than once', 'repeated_extends'),
    (r'must be the first tag', 'misplaced_extends'),
    (r'^Empty block tag', 'empty_template_tag'),
    (r'^Empty variable tag', 'empty_template_variable'),
    (r"^Invalid block tag.*: '(?:elif|else|empty|plural)'", 'unmatched_intermediate'),
    (r'^Invalid block tag', 'unmatched_closer'),
    (r'^Malformed template tag.*"end', 'unmatched_closer'),
    (r'^Malformed template tag', 'unmatched_intermediate'),
    (r"doesn't allow other block tags \(seen 'plural'\)", 'unmatched_intermediate'),
    (r"doesn't allow other block tags \(seen", 'tag_not_allowed'),
    (r"doesn't allow other block tags inside it", 'missing_intermediate'),
    (r'^Unclosed tag', 'unmatched_opener'),
)

HTML5LIB_CODES = types.MappingProxyType({
    'invalid-codepoint': 'invalid_input_character',
    'unexpected-bang-after-double-dash-in-comment': 'invalid_comment',
})

NU_IGNORED = (
    r'^A table row was',
    r'^An? .* element with no child',
    r'^Attribute .* not allowed',
    r'^Bad value',
    r'^Cannot recover',
    r'^Element .* (?:is missing|not allowed)',
    r'^End of file seen',
    r'^End tag .* seen, but there were open elements',
    r'^Table column',
    r'^Text not allowed',
    r'^The .* element is',
    r'without seeing a doctype first',
)

NU_MESSAGES = (
    (r'^(?:Bogus|Legacy|Obsolete|Quirky) doctype', 'invalid_doctype', 'doctype'),
    (r'^(?:Expected a public|No space between the doctype)', 'invalid_doctype', 'doctype'),
    (r'^(?:Saw “<\?”|Saw “<!--” within|Premature end of comment)', 'invalid_comment', 'none'),
    (r'^A slash was not immediately followed', 'unexpected_solidus_in_tag', 'none'),
    (r'^Attribute value missing', 'missing_attribute_value', 'none'),
    (r'^Bad character', 'invalid_tag_name', 'none'),
    (r'^Character reference|^Named character reference', 'invalid_character_reference', 'none'),
    (r'^Duplicate attribute', 'duplicate_attribute', 'name'),
    (r'^End tag .* implied', 'unexpected_open_tag', 'tag'),
    (r'^End tag .* violates nesting rules', 'unclosed_element', 'none'),
    (r'^End tag had attributes', 'end_tag_with_attributes', 'none'),
    (r'^Forbidden code point', 'invalid_input_character', 'none'),
    (r'^HTML start tag', 'unexpected_open_tag', 'tag'),
    (r'^Misplaced non-space', 'unexpected_table_text', 'none'),
    (r'^No .* element in scope but', 'unexpected_close_tag', 'tag'),
    (r'^No space between attributes', 'missing_whitespace_between_attributes', 'none'),
    (r'^Non-space character after body', 'unexpected_text', 'none'),
    (r'^Quote .* in attribute name', 'unexpected_character_in_attribute_name', 'last'),
    (r'^Saw “<>”', 'invalid_tag_name', 'none'),
    (r'^Saw “</>”', 'empty_close_tag', 'none'),
    (r'^Saw “=” when expecting', 'unexpected_equals_before_attribute_name', 'last'),
    (r'^Saw a “form” start tag', 'unexpected_open_tag', 'tag'),
    (r'^Saw an end tag after', 'unexpected_close_tag', 'tag'),
    (r'^Self-closing syntax', 'self_closing_non_void', 'tag'),
    (r'^Start tag', 'unexpected_open_tag', 'tag'),
    (r'^Stray “/”', 'end_tag_with_trailing_solidus', 'none'),
    (r'^Stray doctype', 'unexpected_doctype', 'tag'),
    (r'^Stray end tag', 'unexpected_close_tag', 'tag'),
    (r'^Stray start tag', 'unexpected_open_tag', 'tag'),
    (r'^Unclosed children in', 'unexpected_open_tag', 'tag'),
    (r'^Unclosed element', 'unclosed_element', 'tag'),
    (
        r'^“.*” in an unquoted attribute value',
        'unexpected_character_in_unquoted_attribute_value',
        'last',
    ),
    (r'^“.*” start tag with “select” open', 'unclosed_element', 'none'),
)

NU_PLACES = ('doctype', 'last', 'name', 'none', 'tag')


def main():
    parser = argparse.ArgumentParser()

    parser.add_argument('jar', help='path of vnu.jar, the Nu Html Checker')

    arguments = parser.parse_args()

    for path, fill in (
        (DJANGO_FIXTURE, django_rows),
        (HTML_FIXTURE, functools.partial(html_rows, jar=arguments.jar)),
    ):
        rows = fill(json.loads(path.read_text(encoding='utf-8')))
        text = ',\n'.join('    ' + json.dumps(row, ensure_ascii=False) for row in rows)

        path.write_text(f'[\n{text}\n]\n', encoding='utf-8')


def django_error(engine, source):
    if not engine.debug:
        message = 'django_error needs an engine with debug on, which is what records positions'
        raise ValueError(message)

    if not isinstance(source, str):
        message = f'django_error needs the text of a page and not {source!r}'
        raise TypeError(message)

    from django.template import TemplateSyntaxError
    from django.template.base import Origin, Template
    from django.template.defaulttags import PartialNode

    origin = Origin('golden.html', template_name='golden.html')

    try:
        template = Template(source, origin=origin, engine=engine)
    except (IndexError, TemplateSyntaxError, ValueError) as error:
        message = str(error).removeprefix('Template: golden.html, ')
        offset = django_position(error)
        kind = django_kind(message, source, offset)

        return {'kind': kind, 'offset': django_offset(message, source, offset)}

    for node in template.nodelist.get_nodes_by_type(PartialNode):
        try:
            node.partial_mapping[node.partial_name]
        except KeyError:
            return {'kind': 'invalid_tag_arguments', 'offset': node.token.position[0]}

    return None


def django_kind(message, source, offset):
    if message is None:
        message = 'django_kind needs the message of an error'
        raise ValueError(message)

    if not 0 <= offset <= len(source):
        message = f'the offset {offset} is outside the template {source!r}'
        raise ValueError(message)

    for pattern, kind in DJANGO_MESSAGES:
        if re.search(pattern, message, re.DOTALL):
            return kind

    if source.startswith('{{', offset):
        return 'invalid_template_variable'

    return 'invalid_tag_arguments'


def django_offset(message, source, offset):
    if message is None:
        message = 'django_offset needs the message of an error'
        raise ValueError(message)

    if not 0 <= offset <= len(source):
        message = f'the offset {offset} is outside the template {source!r}'
        raise ValueError(message)

    if malformed := re.search(r'^Malformed template tag at line \d+: "(.*)"$', message):
        return source.index(f'{{% {malformed[1]} %}}')

    if 'cannot appear more than once' in message:
        return source.index('{% extends', offset + 1)

    return offset


def django_position(error):
    if not hasattr(error, 'token'):
        message = f'django_position needs an error with a token and not {error!r}'
        raise ValueError(message)

    from django.template.base import Token

    offset = error.token.position[0]
    step = error.__traceback__

    while step:
        if step.tb_frame.f_code.co_name in DJANGO_ADVANCING:
            token = step.tb_frame.f_locals.get('token')

            if isinstance(token, Token):
                offset = max(offset, token.position[0])

        step = step.tb_next

    return offset


def django_rows(rows):
    if any(not {'id', 'source'} <= row.keys() for row in rows):
        message = 'django_rows needs rows that hold id, source'
        raise ValueError(message)

    settings.configure(INSTALLED_APPS=APPLICATIONS, TEMPLATES=[], USE_I18N=True)
    django.setup()

    from django.template import Engine

    engine = Engine(
        debug=True,
        libraries={
            'admin_filters': 'django.contrib.admin.templatetags.admin_filters',
            'admin_list': 'django.contrib.admin.templatetags.admin_list',
            'admin_modify': 'django.contrib.admin.templatetags.admin_modify',
            'admin_urls': 'django.contrib.admin.templatetags.admin_urls',
            'auth': 'django.contrib.auth.templatetags.auth',
            'cache': 'django.templatetags.cache',
            'flatpages': 'django.contrib.flatpages.templatetags.flatpages',
            'humanize': 'django.contrib.humanize.templatetags.humanize',
            'i18n': 'django.templatetags.i18n',
            'l10n': 'django.templatetags.l10n',
            'log': 'django.contrib.admin.templatetags.log',
            'static': 'django.templatetags.static',
            'tz': 'django.templatetags.tz',
        },
    )

    return [
        {'id': row['id'], 'error': django_error(engine, row['source']), 'source': row['source']}
        for row in rows
    ]


def html5lib_errors(source):
    if not isinstance(source, str):
        message = f'html5lib_errors needs the text of a page and not {source!r}'
        raise TypeError(message)

    parser = html5lib.HTMLParser()

    parser.parse(source)

    return [
        {'kind': HTML5LIB_CODES[code], 'offset': None}
        for _, code, _ in parser.errors
        if code in HTML5LIB_CODES
    ]


def html_renderings(source):
    if not isinstance(source, str):
        message = f'html_renderings needs the text of a page and not {source!r}'
        raise TypeError(message)

    from django.template import Context, Engine

    if '{%' not in source:
        return [source]

    parent = {'b.html': '{% block p %}{% endblock %}'}
    placed = source + '{% partial p %}' if '{% partialdef p %}' in source else source
    engine = Engine(
        libraries={'static': 'django.templatetags.static'},
        loaders=[('django.template.loaders.locmem.Loader', parent)],
    )
    template = engine.from_string(placed)
    names = sorted(set(re.findall(r'\b(?:if|if not|in|elif) (\w+)', source)) - {'not'})
    choices = itertools.product(([], [1], [1, 2]), repeat=len(names))

    return [template.render(Context(dict(zip(names, choice)))) for choice in choices]


def html_rows(rows, jar):
    if any(not {'dialect', 'id', 'source'} <= row.keys() for row in rows):
        message = 'html_rows needs rows that hold dialect, id, source'
        raise ValueError(message)

    if not pathlib.Path(jar).is_file():
        message = f'html_rows needs the path of vnu.jar and not {jar!r}'
        raise ValueError(message)

    sources = sorted({row['source'] for row in rows})
    renderings = {source: html_renderings(source) for source in sources}
    pages = sorted({page for held in renderings.values() for page in held})
    messages = nu_messages(pages, jar)
    verdicts = {}

    for source in sources:
        held = [nu_verdict(page, messages[page]) for page in renderings[source]]

        if len(held) == 1:
            verdicts[source] = held[0]
        else:
            verdicts[source] = nu_union(held)

    return [
        {
            'id': row['id'],
            'dialect': row['dialect'],
            'errors': verdicts[row['source']]['errors'],
            'recovered': verdicts[row['source']]['recovered'],
            'source': row['source'],
        }
        for row in rows
    ]


def nu_error(source, message):
    if not isinstance(source, str):
        message = f'nu_error needs the text of a page and not {source!r}'
        raise TypeError(message)

    if 'message' not in message:
        text = f'nu_error needs a message of the Nu Html Checker and not {message!r}'
        raise ValueError(text)

    text = message['message']

    if any(re.search(pattern, text) for pattern in NU_IGNORED):
        return None

    for pattern, kind, place in NU_MESSAGES:
        if re.search(pattern, text):
            return {'kind': kind, 'offset': nu_offset(source, message, place)}

    raise ValueError(f'unknown Nu Html Checker message: {text!r}')


def nu_messages(sources, jar):
    if not sources:
        message = 'nu_messages needs at least one page'
        raise ValueError(message)

    if not pathlib.Path(jar).is_file():
        message = f'nu_messages needs the path of vnu.jar and not {jar!r}'
        raise ValueError(message)

    found = collections.defaultdict(list)

    with tempfile.TemporaryDirectory() as directory:
        paths = {}

        for index, source in enumerate(sources):
            path = pathlib.Path(directory) / f'{index:06d}.html'

            path.write_text(source, encoding='utf-8', newline='')

            paths[path.name] = source

        result = subprocess.run(
            [
                'java',
                '-Xmx1g',
                '-jar',
                jar,
                '--exit-zero-always',
                '--format',
                'json',
                '--stdout',
                *sorted(str(pathlib.Path(directory) / name) for name in paths),
            ],
            capture_output=True,
            check=True,
            text=True,
        )

    for message in json.loads(result.stdout)['messages']:
        if message['type'] != 'error':
            if message.get('subType') != 'fatal':
                continue

        found[paths[message['url'].rsplit('/', 1)[1]]].append(message)

    return found


def nu_offset(source, message, place):
    if not isinstance(source, str):
        message = f'nu_offset needs the text of a page and not {source!r}'
        raise TypeError(message)

    if not {'lastColumn', 'lastLine', 'message'} <= message.keys():
        text = f'nu_offset needs a message with a position and not {message!r}'
        raise ValueError(text)

    if place not in NU_PLACES:
        text = f'the place {place!r} is not in NU_PLACES'
        raise ValueError(text)

    lines = source.split('\n')
    last = sum(len(line) + 1 for line in lines[: message['lastLine'] - 1])
    last += message['lastColumn'] - 1

    match place:
        case 'doctype':
            return source.lower().rindex('<!doctype', 0, last + 1)
        case 'last':
            if last > len(source):
                text = f'the position of {message!r} is outside the page {source!r}'
                raise ValueError(text)

            return last
        case 'name':
            name = re.search(r'“(.*?)”', message['message'])[1]

            return source.lower().rindex(name, 0, last + 1)
        case 'none':
            return None
        case 'tag':
            return source.rindex('<', 0, last + 1)
        case _:
            raise ValueError(place)


def nu_union(verdicts):
    if not verdicts:
        message = 'nu_union needs at least one verdict'
        raise ValueError(message)

    errors = []

    for verdict in verdicts:
        for error in verdict['errors']:
            placeless = {'kind': error['kind'], 'offset': None}

            if placeless not in errors:
                errors.append(placeless)

    return {'errors': errors, 'recovered': all(verdict['recovered'] for verdict in verdicts)}


def nu_verdict(source, messages):
    if not isinstance(source, str):
        message = f'nu_verdict needs the text of a page and not {source!r}'
        raise TypeError(message)

    if any('message' not in message for message in messages):
        text = f'nu_verdict needs messages of the Nu Html Checker and not {messages!r}'
        raise ValueError(text)

    errors = []
    implied = False

    for message in messages:
        text = message['message']

        if implied:
            if text.startswith('Unclosed element'):
                continue

        implied = re.search(r'^End tag .* implied', text) is not None
        error = nu_error(source, message)

        if error is None:
            continue

        if error not in errors:
            errors.append(error)

    recovered = not any(message['message'].startswith('Cannot recover') for message in messages)

    for error in html5lib_errors(source):
        if error['kind'] not in {held['kind'] for held in errors}:
            errors.append(error)

    return {'errors': errors, 'recovered': recovered}


if __name__ == '__main__':
    main()
