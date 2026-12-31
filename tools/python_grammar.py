import dataclasses
import itertools
import pathlib
import struct
import sys
import types

from collections.abc import Iterable, Iterator

ACTION_NAMES = (
    'arguments_collect',
    'arguments_keywords',
    'barry_token',
    'comparison',
    'composite',
    'comprehension',
    'constant_string',
    'conversion',
    'dummy',
    'format_specification',
    'formatted_value',
    'imaginary',
    'import_from',
    'joined_string',
    'keyword',
    'name_join',
    'node',
    'nothing',
    'pair',
    'pattern_or',
    'raise_arguments',
    'raise_comma',
    'raise_dictionary_key',
    'raise_from',
    'raise_generator',
    'raise_indentation',
    'raise_known',
    'raise_last',
    'raise_legacy',
    'raise_next',
    'raise_noteq',
    'raise_target',
    'raise_type_parameter',
    'real',
    'register',
    'sequence_back',
    'sequence_front',
    'sequence_join',
    'singleton',
    'strings',
    'template_string',
    'token_constant',
)

ALTERNATIVE_INVALID = '    if (p->call_invalid_rules) { // '
ALTERNATIVE_VALID = '    { // '
ARGUMENT_NAMES = ('none', 'expression_name', 'line', 'text')

CONSTANTS = types.MappingProxyType({
    'Py_Ellipsis': 'constant_ellipsis',
    'Py_False': 'constant_false',
    'Py_None': 'constant_none',
    'Py_True': 'constant_true',
})

DUMMY_CALLS = frozenset({
    'Expression',
    'FunctionType',
    '_PyAST_Expression',
    '_PyAST_FunctionType',
    '_PyAST_match_case',
    '_PyAST_withitem',
    '_PyPegen_augoperator',
    '_PyPegen_class_def_decorators',
    '_PyPegen_dummy_name',
    '_PyPegen_empty_arguments',
    '_PyPegen_function_def_decorators',
    '_PyPegen_interactive_exit',
    '_PyPegen_key_pattern_pair',
    '_PyPegen_key_value_pair',
    '_PyPegen_make_arguments',
    '_PyPegen_make_module',
    '_PyPegen_name_default_pair',
    '_PyPegen_register_stmts',
    '_PyPegen_seq_flatten',
    '_PyPegen_slash_with_default',
    '_PyPegen_star_etc',
    '_Py_withitem',
})

ENTRY_NAMES = ('file', 'fstring')

HELPERS_BINARY = types.MappingProxyType({
    'check_fstring_conversion': 'conversion',
    'collect_call_seqs': 'arguments_collect',
    'join_names_with_dot': 'name_join',
    'join_sequences': 'sequence_join',
    'joined_str': 'joined_string',
    'seq_append_to_end': 'sequence_back',
    'seq_insert_in_front': 'sequence_front',
    'template_str': 'template_string',
})

HELPERS_UNARY = types.MappingProxyType({
    'concatenate_strings': 'strings',
    'concatenate_tstrings': 'strings',
    'constant_from_string': 'constant_string',
    'ensure_imaginary': 'imaginary',
    'ensure_real': 'real',
    'singleton_seq': 'singleton',
})

ITEM_NAMES = (
    'and_name',
    'and_rule',
    'and_soft',
    'and_string',
    'and_token',
    'cut',
    'name',
    'not_name',
    'not_rule',
    'not_soft',
    'not_string',
    'not_token',
    'number',
    'optional_rule',
    'optional_soft',
    'optional_token',
    'rule',
    'soft',
    'soft_any',
    'string',
    'token',
    'token_forced',
)

NODE_KINDS = types.MappingProxyType({
    'Attribute': 'attribute',
    'Await': 'await_expression',
    'BinOp': 'operation',
    'BoolOp': 'operation',
    'Call': 'call',
    'Dict': 'dictionary',
    'DictComp': 'dictionary_comprehension',
    'GeneratorExp': 'generator',
    'IfExp': 'conditional',
    'Lambda': 'lambda',
    'ListComp': 'list_comprehension',
    'NamedExpr': 'named_expression',
    'Set': 'set',
    'SetComp': 'set_comprehension',
    'Subscript': 'subscript',
    'UnaryOp': 'operation',
    'Yield': 'yield_expression',
    'YieldFrom': 'yield_expression',
})

NODE_NAMES = (
    'none',
    'arguments',
    'attribute',
    'await_expression',
    'call',
    'comparison',
    'comprehension',
    'conditional',
    'constant_bytes',
    'constant_ellipsis',
    'constant_false',
    'constant_none',
    'constant_number',
    'constant_string',
    'constant_true',
    'dictionary',
    'dictionary_comprehension',
    'dummy',
    'generator',
    'joined_string',
    'keyword',
    'keyword_unpacking',
    'lambda',
    'list',
    'list_comprehension',
    'name',
    'named_expression',
    'operation',
    'other',
    'pair',
    'pair_in',
    'sequence',
    'set',
    'set_comprehension',
    'starred',
    'subscript',
    'template_string',
    'token',
    'tuple',
    'yield_expression',
)

RULE_NAMES = ('plain', 'loop_any', 'loop_some', 'recursive')

CLOSING_NAMES = ('plain', 'raise_comma', 'raise_legacy', 'raise_next', 'raise_noteq')

SOFT_NAMES = ('_', 'case', 'lazy', 'match', 'type')

TARGET_NAMES = ('STAR_TARGETS', 'DEL_TARGETS', 'FOR_TARGETS')

TOKEN_NAMES = (
    'ENDMARKER',
    'NAME',
    'NUMBER',
    'STRING',
    'NEWLINE',
    'INDENT',
    'DEDENT',
    'FSTRING_START',
    'FSTRING_MIDDLE',
    'FSTRING_END',
    'TSTRING_START',
    'TSTRING_MIDDLE',
    'TSTRING_END',
    'TYPE_COMMENT',
    'OP',
    '!',
    '!=',
    '%',
    '%=',
    '&',
    '&=',
    '(',
    ')',
    '*',
    '**',
    '**=',
    '*=',
    '+',
    '+=',
    ',',
    '-',
    '-=',
    '->',
    '.',
    '...',
    '/',
    '//',
    '//=',
    '/=',
    ':',
    ':=',
    ';',
    '<',
    '<<',
    '<<=',
    '<=',
    '=',
    '==',
    '>',
    '>=',
    '>>',
    '>>=',
    '@',
    '@=',
    '[',
    ']',
    '^',
    '^=',
    '{',
    '|',
    '|=',
    '}',
    '~',
    'False',
    'None',
    'True',
    '__peg_parser__',
    'and',
    'as',
    'assert',
    'async',
    'await',
    'break',
    'class',
    'continue',
    'def',
    'del',
    'elif',
    'else',
    'except',
    'finally',
    'for',
    'from',
    'global',
    'if',
    'import',
    'in',
    'is',
    'lambda',
    'nonlocal',
    'not',
    'or',
    'pass',
    'raise',
    'return',
    'try',
    'while',
    'with',
    'yield',
)

TREE_KINDS = (
    'binary',
    'call',
    'conditional',
    'index',
    'member',
    'name',
    'number',
    'string',
    'type',
)

TOKEN_ALIASES = types.MappingProxyType({'ASYNC': 'async', 'AWAIT': 'await'})

VERSIONS = ('3.9', '3.10', '3.11', '3.12', '3.13', '3.14', '3.15')

REGISTER_NONE = 0xFF
WORD_HALF_MAX = 0xFF
WORD_MAX = 0xFFFF

CASTS = ('(Token*)', '(expr_ty)', '(stmt_ty)')
ESCAPE = '\\'
LEXEMES_DOUBLE = ('->', '==')
LEXEMES_SINGLE = '-+().,?:*[]'
NULL = ('name', 'NULL')
OPERATORS = ('-', '+', '==')
QUOTE = '"'
STEPS_PER_CHARACTER_MAX = 8
STEPS_PER_LEXEME_MAX = 2


@dataclasses.dataclass(frozen=True)
class Item:
    argument: str
    kind: str
    name: str | None


@dataclasses.dataclass(frozen=True)
class Alternative:
    action: str | None
    invalid: bool
    items: tuple[Item, ...]


@dataclasses.dataclass(frozen=True)
class Rule:
    alternatives: tuple[Alternative, ...]
    kind: str
    memo: bool
    name: str
    quiet: bool


@dataclasses.dataclass
class ExpressionFrame:
    kind: str
    held: list[tuple | str] = dataclasses.field(default_factory=list)
    left: tuple | None = None
    operator: str | None = None


@dataclasses.dataclass(frozen=True)
class RaisedCall:
    call: tuple
    closing: str
    tree: tuple


@dataclasses.dataclass(frozen=True)
class LoweringFrame:
    closing: str
    parts: Iterator[int | tuple | RaisedCall]
    tree: tuple
    words: list[int] = dataclasses.field(default_factory=list)


class Reader:
    def __init__(self, text: str) -> None:
        if not text:
            message = 'Reader needs the text of an action'
            raise ValueError(message)

        self.lexemes = lexemes_of(text)
        self.position = 0
        self.text = text

    def accept(self, lexeme: str) -> bool:
        if not lexeme:
            message = 'accept needs a lexeme, because the end of the action reads as an empty one'
            raise ValueError(message)

        if self.peek() != lexeme:
            return False

        self.position += 1

        return True

    def arguments(self, frames: list[ExpressionFrame]) -> tuple | None:
        if frames[-1].kind != 'call':
            message = f'the {frames[-1].kind} of {self.text!r} takes no arguments'
            raise ValueError(message)

        held = frames[-1].held

        for _ in self.lexemes:
            if self.accept(')'):
                frames.pop()
                return ('call', held[0], tuple(held[1:]))

            kind = self.type_name(closer=',')

            if kind is None:
                break

            held.append(('type', kind))
            self.accept(',')

        return None

    def closed(self, frames: list[ExpressionFrame], value: tuple) -> tuple | None:
        if not frames:
            message = f'no expression of {self.text!r} is open'
            raise ValueError(message)

        if value[0] not in TREE_KINDS:
            message = f'no expression of {self.text!r} is a {value[0]!r}'
            raise ValueError(message)

        frame = frames[-1]

        if frame.kind == 'call':
            frame.held.append(value)
            self.accept(',')

            return self.arguments(frames)

        if frame.kind == 'first':
            self.expect(':')
            frame.held.append(value)
            frame.kind = 'second'

            return None

        frames.pop()

        if frame.kind == 'group':
            self.expect(')')
            return value

        if frame.kind == 'index':
            self.expect(']')
            return ('index', *frame.held, value)

        if frame.kind == 'second':
            return ('conditional', *frame.held, value)

        return value

    def expect(self, lexeme: str) -> None:
        if not self.accept(lexeme):
            message = f'expected {lexeme!r} but found {self.peek()!r} in {self.text!r}'
            raise ValueError(message)

    def expression(self) -> tuple:
        frames = [ExpressionFrame(kind='whole')]
        value = None

        for _ in range(STEPS_PER_LEXEME_MAX * (len(self.lexemes) + 1)):
            value = self.primary(frames) if value is None else self.extended(frames, value)

            if not frames:
                return value

        message = f'the action {self.text!r} takes more steps than its lexemes allow'
        raise ValueError(message)

    def extended(self, frames: list[ExpressionFrame], value: tuple) -> tuple | None:
        if not frames:
            message = f'no expression of {self.text!r} is open'
            raise ValueError(message)

        if value[0] not in TREE_KINDS:
            message = f'no expression of {self.text!r} is a {value[0]!r}'
            raise ValueError(message)

        if self.peek() in ('->', '.'):
            self.take()
            return ('member', value, self.take())

        if self.accept('['):
            frame = ExpressionFrame(kind='index', held=[value])
            frames.append(frame)

            return None

        frame = frames[-1]

        if frame.left is not None:
            value = ('binary', frame.operator, frame.left, value)
            frame.left = None

        if self.peek() in OPERATORS:
            frame.left = value
            frame.operator = self.take()

            return None

        if self.accept('?'):
            frame = ExpressionFrame(kind='first', held=[value])
            frames.append(frame)

            return None

        return self.closed(frames, value)

    def peek(self) -> str:
        if self.position == len(self.lexemes):
            return ''

        return self.lexemes[self.position]

    def primary(self, frames: list[ExpressionFrame]) -> tuple | None:
        if not frames:
            message = f'no expression of {self.text!r} is open'
            raise ValueError(message)

        if self.accept('('):
            if self.type_name(closer=')') is None:
                frame = ExpressionFrame(kind='group')
                frames.append(frame)

            return None

        if self.accept('-'):
            return ('number', '-' + self.take())

        held = self.take()

        if held.startswith('"'):
            return ('string', held)

        if held.isdigit():
            return ('number', held)

        if not self.accept('('):
            return ('name', held)

        frame = ExpressionFrame(kind='call', held=[held])
        frames.append(frame)

        return self.arguments(frames)

    def take(self) -> str:
        held = self.peek()

        if not held:
            message = f'the action {self.text!r} ended early'
            raise ValueError(message)

        self.position += 1

        return held

    def type_name(self, closer: str) -> str | None:
        if closer not in (')', ','):
            message = f'no type name ends at {closer!r}'
            raise ValueError(message)

        start = self.position
        name = self.peek()

        if not name.endswith(('_ty', '_seq')):
            if name not in ('AugOperator', 'Token', 'void'):
                return None

        self.position += 1

        for lexeme in self.lexemes[self.position :]:
            if lexeme != '*':
                break

            self.position += 1

        if self.peek() == closer:
            if closer == ')':
                self.position += 1

            return name

        self.position = start

        return None


class Lowering:
    def __init__(self, *, messages: dict[str, int], registers: dict[str, int], text: str) -> None:
        if messages is None:
            message = 'Lowering needs the messages that earlier actions raise'
            raise ValueError(message)

        if REGISTER_NONE in registers.values():
            message = f'the register {REGISTER_NONE} stands for no register'
            raise ValueError(message)

        if not text:
            message = 'Lowering needs the text of an action'
            raise ValueError(message)

        self.messages = messages
        self.registers = registers
        self.text = text

    def argument(self, rest: tuple) -> int:
        if not isinstance(rest, tuple):
            message = f'the arguments {rest!r} are not a tuple of trees'
            raise ValueError(message)

        if not rest:
            return ARGUMENT_NAMES.index('none')

        first = rest[0]

        if first[0] == 'call':
            if first[1] == '_PyPegen_get_expr_name':
                kind = ARGUMENT_NAMES.index('expression_name')
                return pair(high=self.register(first[2][0]), low=kind)

            if first[1] == 'PyBytes_AS_STRING':
                kind = ARGUMENT_NAMES.index('text')
                return pair(high=self.register(first[2][0][1]), low=kind)

        if first[0] == 'member':
            if first[2] == 'lineno':
                kind = ARGUMENT_NAMES.index('line')
                return pair(high=self.register(first[1]), low=kind)

            if first[2] == 'id':
                kind = ARGUMENT_NAMES.index('text')
                return pair(high=self.register(first[1][1][1]), low=kind)

        raise self.refusal(first)

    def call(self, tree: tuple) -> Iterable[int | tuple]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name in ('CHECK', 'CHECK_NULL_ALLOWED', 'CHECK_VERSION'):
            return (arguments[-1],)

        if name in DUMMY_CALLS:
            return (operation('dummy'),)

        if name.startswith(('RAISE_', '_PyPegen_arguments_', '_PyPegen_nonparen_')):
            return self.raising(tree)

        if name.startswith('_PyAST_'):
            return self.node(('call', name.removeprefix('_PyAST_'), arguments))

        if name.startswith('_Py_'):
            return self.node(('call', name.removeprefix('_Py_'), arguments))

        if name.startswith('_PyPegen_'):
            return self.helper(('call', name.removeprefix('_PyPegen_'), arguments[1:]))

        raise self.refusal(tree)

    def closed(self, frame: LoweringFrame) -> list[int]:
        if frame.closing not in CLOSING_NAMES:
            message = f'no lowering closes with {frame.closing!r}'
            raise ValueError(message)

        words = frame.words

        if frame.closing == 'raise_next':
            if words[0] != operation('raise_next'):
                raise self.refusal(frame.tree)

            return [operation('raise_next', 1), *words[1:]]

        if frame.closing == 'raise_comma':
            return [operation('raise_comma'), words[1], words[2]]

        if frame.closing == 'raise_legacy':
            return [operation('raise_legacy'), *words[1:]]

        if frame.closing == 'raise_noteq':
            return [operation('raise_noteq'), *words[1:3]]

        return words

    def conditional(self, tree: tuple) -> tuple[int | tuple | RaisedCall, ...]:
        if tree[0] != 'conditional':
            raise self.refusal(tree)

        condition, first, second = tree[1:]

        if condition[0] == 'name':
            if first == condition:
                return (operation('dummy'),)

        if condition[0] == 'binary':
            if condition[2][:2] == ('call', 'asdl_seq_LEN'):
                return (condition[2][2][0], operation('pattern_or'))

        if condition[0] != 'call':
            raise self.refusal(tree)

        called = condition[1]

        if called == '_PyPegen_check_barry_as_flufl':
            return (operation('barry_token', self.register(second)),)

        if first == NULL:
            if called == 'PyErr_Occurred':
                return (RaisedCall(call=second, closing='raise_next', tree=tree),)

            if called == '_PyPegen_check_legacy_stmt':
                return (RaisedCall(call=second[3], closing='raise_comma', tree=tree),)

        if second == NULL:
            if called == '_PyPegen_check_legacy_stmt':
                return (RaisedCall(call=first, closing='raise_legacy', tree=tree),)

            if called == '_PyPegen_tokens_are_adjacent':
                return (RaisedCall(call=first, closing='raise_noteq', tree=tree),)

        raise self.refusal(tree)

    def frame(self, part: tuple | RaisedCall) -> LoweringFrame:
        if not part:
            message = f'an empty part has no lowering in {self.text!r}'
            raise ValueError(message)

        if isinstance(part, RaisedCall):
            parts = iter(self.call(('call', part.call[1], part.call[2])))
            return LoweringFrame(closing=part.closing, parts=parts, tree=part.tree)

        return LoweringFrame(closing='plain', parts=iter(self.parts(part)), tree=part)

    def helper(self, tree: tuple) -> Iterable[int | tuple]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name in HELPERS_BINARY:
            return (arguments[0], arguments[1], operation(HELPERS_BINARY[name]))

        if name in HELPERS_UNARY:
            return (arguments[0], operation(HELPERS_UNARY[name]))

        if name in ('add_type_comment_to_arg', 'keyword_or_starred', 'set_expr_context'):
            return (arguments[0],)

        if name in ('constant_from_token', 'decoded_constant_from_token'):
            decoded = int(name.startswith('decoded'))
            return (arguments[0], operation('token_constant', decoded))

        if name == 'setup_full_format_spec':
            return (arguments[1], operation('format_specification'))

        return self.helper_words(tree)

    def helper_words(self, tree: tuple) -> list[int]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name == 'alias_for_star':
            return [operation('node', NODE_NAMES.index('other'))]

        if name in ('checked_from_import', 'checked_future_import'):
            return self.import_from(tree)

        if name == 'cmpop_expr_pair':
            return [operation('pair', int(arguments[0] == ('name', 'In')))]

        if name in ('formatted_value', 'interpolation'):
            return [operation('formatted_value', self.register(arguments[2]))]

        if name == 'raise_error_for_missing_comma':
            message = self.message(('string', '"invalid syntax. Perhaps you forgot a comma?"'))
            first, second = (self.register(held) for held in arguments[:2])
            operands = pair(high=second, low=first)

            return [operation('raise_comma', 1), message, operands]

        raise self.refusal(tree)

    def import_from(self, tree: tuple) -> list[int]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name == 'checked_from_import':
            dots, module, names, lazy = (self.register(held) for held in arguments[:4])
        else:
            module = self.register(arguments[0][1][1][1])
            names = self.register(arguments[1])
            dots = self.register(arguments[2][2][0])
            lazy = REGISTER_NONE

        return [operation('import_from'), pair(high=module, low=dots), pair(high=lazy, low=names)]

    def lower(self, tree: tuple) -> list[int]:
        if tree[0] not in TREE_KINDS:
            raise self.refusal(tree)

        frames = [self.frame(tree)]

        for _ in range(STEPS_PER_CHARACTER_MAX * len(self.text)):
            part = next(frames[-1].parts, None)

            if part is None:
                words = self.closed(frames.pop())

                if not frames:
                    return words

                frames[-1].words.extend(words)
            elif isinstance(part, int):
                frames[-1].words.append(part)
            else:
                frames.append(self.frame(part))

        message = f'the lowering of {self.text!r} takes more steps than its length allows'
        raise ValueError(message)

    def message(self, tree: tuple) -> int:
        if tree[0] != 'string':
            raise self.refusal(tree)

        text = tree[1][1:-1].replace('\\"', '"')

        if '\\' in text:
            raise self.refusal(tree)

        return self.messages.setdefault(text, len(self.messages))

    def node(self, tree: tuple) -> tuple[int | tuple, ...]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name == 'Compare':
            return (arguments[0], arguments[1][2][-1][2][1], operation('comparison'))

        if name == 'Constant':
            return (operation('node', NODE_NAMES.index(CONSTANTS[arguments[0][1]])),)

        if name == 'Call':
            if arguments[0][0] == 'call':
                return (arguments[1][2][-1][2][1], operation('arguments_keywords'))

        if name == 'comprehension':
            return (arguments[1], arguments[2], operation('comprehension'))

        if name == 'keyword':
            return (operation('keyword', int(arguments[0] == NULL)),)

        if name in ('List', 'Starred', 'Tuple'):
            kind = NODE_NAMES.index(name.lower())
            return (arguments[0], operation('composite', kind))

        if name != 'alias':
            if ('name', 'EXTRA') not in arguments:
                raise self.refusal(tree)

        return (operation('node', NODE_NAMES.index(NODE_KINDS.get(name, 'other'))),)

    def parts(self, tree: tuple) -> Iterable[int | tuple | RaisedCall]:
        if tree[0] not in ('call', 'conditional', 'name'):
            raise self.refusal(tree)

        if tree == NULL:
            return (operation('nothing'),)

        if tree[0] == 'name':
            return (operation('register', self.register(tree)),)

        if tree[0] == 'call':
            return self.call(tree)

        return self.conditional(tree)

    def raising(self, tree: tuple) -> list[int]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        name, arguments = tree[1:]

        if name == '_PyPegen_arguments_parsing_error':
            return [operation('raise_arguments', self.register(arguments[1]))]

        if name == '_PyPegen_nonparen_genexp_in_call':
            last = self.register(arguments[2]) if len(arguments) > 2 else REGISTER_NONE
            operands = pair(high=last, low=self.register(arguments[1]))

            return [operation('raise_generator'), operands]

        if name == 'RAISE_SYNTAX_ERROR':
            return [operation('raise_last'), self.message(arguments[0])]

        if name == 'RAISE_SYNTAX_ERROR_ON_NEXT_TOKEN':
            return [operation('raise_next'), self.message(arguments[0])]

        if name == 'RAISE_INDENTATION_ERROR':
            held = self.message(arguments[0])
            return [operation('raise_indentation'), held, self.argument(arguments[1:])]

        if name == 'RAISE_SYNTAX_ERROR_INVALID_TARGET':
            target = TARGET_NAMES.index(arguments[0][1])
            return [operation('raise_target', target), self.register(arguments[1])]

        if name == 'RAISE_SYNTAX_ERROR_STARTING_FROM':
            return self.raising_from(tree)

        if name == 'RAISE_SYNTAX_ERROR_KNOWN_LOCATION':
            held = self.message(arguments[1])
            first = self.register(arguments[0])

            return [
                operation('raise_known'),
                held,
                pair(high=first, low=first),
                self.argument(arguments[2:]),
            ]

        if name == 'RAISE_SYNTAX_ERROR_KNOWN_RANGE':
            held = self.message(arguments[2])
            first, second = self.range(first=arguments[0], second=arguments[1])
            from_last = arguments[0][:2] == ('call', 'PyPegen_last_item')

            return [
                operation('raise_known', int(from_last)),
                held,
                pair(high=second, low=first),
                self.argument(arguments[3:]),
            ]

        if name == 'RAISE_ERROR_KNOWN_LOCATION':
            held = self.message(arguments[-1])
            return [operation('raise_dictionary_key', self.register(arguments[2][1])), held]

        raise self.refusal(tree)

    def raising_from(self, tree: tuple) -> list[int]:
        if tree[0] != 'call':
            raise self.refusal(tree)

        arguments = tree[2]
        start = self.register(arguments[0])

        if arguments[1][0] != 'conditional':
            return [operation('raise_from', start), self.message(arguments[1])]

        condition, first, second = arguments[1][1:]
        held = self.register(condition[2][1])

        return [
            operation('raise_type_parameter'),
            pair(high=held, low=start),
            self.message(first),
            self.message(second),
        ]

    def range(self, *, first: tuple, second: tuple) -> tuple[int, int]:
        if first[0] not in TREE_KINDS:
            raise self.refusal(first)

        if second[:2] == ('call', 'PyPegen_first_item'):
            raise self.refusal(second)

        held = [self.register(self.ranged(tree)) for tree in (first, second)]

        return held[0], held[1]

    def ranged(self, tree: tuple) -> tuple:
        if tree[0] not in TREE_KINDS:
            raise self.refusal(tree)

        while tree[0] == 'call':
            known = (
                'PyPegen_first_item',
                'PyPegen_last_item',
                '_PyPegen_get_last_comprehension_item',
            )

            if tree[1] not in known:
                raise self.refusal(tree)

            tree = tree[2][0]

        return tree

    def refusal(self, tree: tuple) -> ValueError:
        if tree is None:
            message = 'refusal needs the tree that has no lowering'
            raise ValueError(message)

        return ValueError(f'no lowering for {tree!r} in {self.text!r}')

    def register(self, tree: tuple) -> int:
        if tree[0] != 'name':
            raise self.refusal(tree)

        if tree[1] not in self.registers:
            raise self.refusal(tree)

        return self.registers[tree[1]]


class RuleReader:
    def __init__(self, tokens: dict[str, str]) -> None:
        if not all(is_number(number) for number in tokens):
            message = 'RuleReader needs the token names by number'
            raise ValueError(message)

        self.tokens = tokens

    def alternative_of(self, lines: list[str], *, invalid: bool) -> Alternative:
        if not lines:
            message = 'alternative_of needs the lines of an alternative'
            raise ValueError(message)

        opener = next(
            index for index, line in enumerate(lines) if line in ('        if (', '        while (')
        )
        closer = lines.index('        )', opener)
        held = [line.strip() for line in lines[opener + 1 : closer]]
        items = tuple(self.item_of(line) for line in held if line != '&&')
        text = None

        for line in lines[closer:]:
            action = between(line, closer=';', opener='            _res = ')

            if action is not None:
                text = action
                break

        return Alternative(action=text, invalid=invalid, items=items)

    def alternatives_of(self, lines: list[str]) -> list[Alternative]:
        if not lines:
            message = 'alternatives_of needs the lines of a function'
            raise ValueError(message)

        found = []
        index = 0

        while index < len(lines):
            if not lines[index].startswith((ALTERNATIVE_INVALID, ALTERNATIVE_VALID)):
                index += 1
                continue

            end = lines.index('    }', index)
            invalid = lines[index].startswith(ALTERNATIVE_INVALID)
            found.append(self.alternative_of(lines[index:end], invalid=invalid))
            index = end

        return found

    def item_of(self, line: str) -> Item:
        if not line:
            message = 'item_of needs the text of a condition'
            raise ValueError(message)

        code, _, comment = line.partition('  // ')
        code = uncast(code)
        look = look_parts(code)

        if look is not None:
            return self.look_of(look, comment)

        assigned = between(code, closer=')', opener='(')
        name, separator, called = (assigned or '').partition(' = ')
        message = f'no reading for the condition {line!r}'

        if not separator:
            raise ValueError(message)

        if not is_name(name):
            raise ValueError(message)

        optional = called.endswith(', !p->error_indicator')
        called = called.removesuffix(', !p->error_indicator')

        if called == '1':
            return Item(argument='', kind='cut', name=None)

        function, _, rest = called.partition('(p')
        argument = argument_text(rest)
        message = f'no reading for the call {called!r}'

        if not is_name(function):
            raise ValueError(message)

        if argument is None:
            raise ValueError(message)

        kind, argument = self.kind_of(function, argument=argument, comment=comment)

        if optional:
            if kind not in ('rule', 'soft', 'token'):
                message = f'the condition {line!r} cannot be optional'
                raise ValueError(message)

            kind = f'optional_{kind}'

        return Item(argument=argument, kind=kind, name=name)

    def kind_of(self, called: str, *, argument: str, comment: str) -> tuple[str, str]:
        if not is_name(called):
            message = f'no reading for the function {called!r}'
            raise ValueError(message)

        if argument is None:
            message = f'kind_of needs the argument of {called}, which is empty when it takes none'
            raise ValueError(message)

        if comment is None:
            message = f'kind_of needs the comment after {called}, which is empty when it has none'
            raise ValueError(message)

        if called.endswith('_rule'):
            return 'rule', called.removesuffix('_rule')

        if called == '_PyPegen_expect_token':
            return 'token', self.token_of(argument, comment=comment)

        if called == '_PyPegen_expect_forced_token':
            return 'token_forced', argument.split(', ')[1].strip('"')

        if called == '_PyPegen_expect_soft_keyword':
            return 'soft', argument.strip('"')

        named = {
            '_PyPegen_name_token': 'name',
            '_PyPegen_number_token': 'number',
            '_PyPegen_soft_keyword_token': 'soft_any',
            '_PyPegen_string_token': 'string',
        }

        if called not in named:
            message = f'no reading for the function {called!r}'
            raise ValueError(message)

        return named[called], ''

    def look_of(self, look: tuple[bool, str, str], comment: str) -> Item:
        if len(look) != 3:
            message = f'the lookahead {look!r} is not a sign, a function, and an argument'
            raise ValueError(message)

        if comment is None:
            message = 'look_of needs the comment after a lookahead, which is empty when it has none'
            raise ValueError(message)

        positive, called, argument = look
        kind, held = self.kind_of(called, argument=argument, comment=comment)

        if kind not in ('name', 'rule', 'soft', 'string', 'token'):
            message = f'no lookahead for {called!r}'
            raise ValueError(message)

        prefix = 'and' if positive else 'not'

        return Item(argument=held, kind=f'{prefix}_{kind}', name=None)

    def rule_of(self, name: str, lines: list[str]) -> Rule:
        if not lines[0].startswith(name):
            message = f'the lines of the rule {name} open with {lines[0]!r}'
            raise ValueError(message)

        text = '\n'.join(lines)

        if 'p->level++ == MAXSTACK' not in text:
            message = f'the rule {name} does not count its level'
            raise ValueError(message)

        if '_PyPegen_update_memo' in text:
            held = Alternative(
                action=None,
                invalid=False,
                items=(Item(argument=f'{name}_raw', kind='rule', name='raw_var'),),
            )

            return Rule(
                alternatives=(held,),
                kind='recursive',
                memo=True,
                name=name,
                quiet=False,
            )

        kind = 'plain'

        if name.startswith('_loop0_'):
            kind = 'loop_any'

        if name.startswith('_loop1_'):
            kind = 'loop_some'

        return Rule(
            alternatives=tuple(self.alternatives_of(lines)),
            kind=kind,
            memo='_PyPegen_is_memoized' in text,
            name=name,
            quiet='    p->call_invalid_rules = 0;' in text,
        )

    def token_of(self, argument: str, *, comment: str) -> str:
        if not argument:
            message = 'token_of needs the number or the name of a token'
            raise ValueError(message)

        if comment is None:
            message = f'token_of needs the comment after {argument}, which may be empty'
            raise ValueError(message)

        name = self.tokens.get(argument, argument)

        if argument not in self.tokens:
            if argument.isdigit():
                name = between(comment, closer="'", opener="token='")

                if name is None:
                    message = f'no token name in {comment!r} for {argument}'
                    raise ValueError(message)

        name = TOKEN_ALIASES.get(name, name)

        if name not in TOKEN_NAMES:
            message = f'the token {name!r} is not in TOKEN_NAMES'
            raise ValueError(message)

        return name


class RuleWriter:
    def __init__(self, names: dict[str, int]) -> None:
        if 'file' not in names:
            message = 'the grammar has no file rule'
            raise ValueError(message)

        self.messages: dict[str, int] = {}
        self.names = names

    def action_of(self, text: str, registers: dict[str, int]) -> list[int]:
        if not text:
            message = 'action_of needs the text of an action'
            raise ValueError(message)

        if registers is None:
            message = f'action_of needs the registers that {text!r} reads'
            raise ValueError(message)

        reader = Reader(text)
        tree = reader.expression()

        if reader.peek():
            message = f'the action {text!r} has text after its expression'
            raise ValueError(message)

        return Lowering(messages=self.messages, registers=registers, text=text).lower(tree)

    def argument_of(self, item: Item) -> int:
        if item.kind not in ITEM_NAMES:
            message = f'the item kind {item.kind!r} is not in ITEM_NAMES'
            raise ValueError(message)

        if item.kind.endswith('rule'):
            return self.names[item.argument]

        if item.kind.endswith(('token', 'token_forced')):
            return TOKEN_NAMES.index(TOKEN_ALIASES.get(item.argument, item.argument))

        if item.kind.endswith('soft'):
            return SOFT_NAMES.index(item.argument)

        return 0

    def body_of(self, rule: Rule) -> tuple[int, ...]:
        if not rule.alternatives:
            message = f'the rule {rule.name} has no alternatives'
            raise ValueError(message)

        is_statements = rule.kind == 'loop_some' and any(
            item.argument == 'statement' for item in rule.alternatives[0].items
        )

        flags = int(rule.memo) | int(is_statements) << 1 | int(rule.quiet) << 2
        words = [
            pair(high=flags, low=RULE_NAMES.index(rule.kind)),
            len(rule.alternatives),
        ]

        for alternative in rule.alternatives:
            words.extend(self.words_of(alternative, rule.kind))

        return tuple(words)

    def words_of(self, alternative: Alternative, kind: str) -> list[int]:
        if alternative.action is None:
            if kind != 'recursive':
                message = f'an alternative with the items {alternative.items!r} has no action'
                raise ValueError(message)

        registers = {}

        for item in alternative.items:
            if item.name is not None:
                registers[item.name] = len(registers)

        text = 'NULL' if alternative.action is None else alternative.action
        action = self.action_of(text, registers)
        items = []

        for item in alternative.items:
            register = REGISTER_NONE if item.name is None else registers[item.name]
            kind = ITEM_NAMES.index(item.kind)
            items.extend((pair(high=register, low=kind), self.argument_of(item)))

        head = pair(high=int(alternative.invalid), low=len(alternative.items))
        size = 3 + len(items) + len(action)

        return [head, len(registers), size, *items, *action]


def main() -> None:
    if len(sys.argv) != 3:
        message = 'usage: python_grammar.py <directory of CPython sources> <output file>'
        raise ValueError(message)

    root = pathlib.Path(sys.argv[1])
    names: dict[str, int] = {}
    parsed = [rules_of(source_of(root, version)) for version in VERSIONS]

    for rules in parsed:
        for name in sorted(rules):
            names.setdefault(name, len(names))

    writer = RuleWriter(names)
    bodies: dict[tuple[int, ...], int] = {}
    words: list[int] = []
    table: list[int] = []

    for rules in parsed:
        row = [0xFFFFFFFF] * len(names)

        for name in sorted(rules):
            body = writer.body_of(rules[name])

            if body not in bodies:
                bodies[body] = len(words)
                words.extend(body)

            row[names[name]] = bodies[body]

        table.extend(row)

    held = packed(messages=writer.messages, names=names, table=table, words=words)

    pathlib.Path(sys.argv[2]).write_bytes(held)
    print(f'{len(names)} rules, {len(bodies)} bodies, {len(words)} words', file=sys.stderr)


def canonical(rules: dict[str, Rule]) -> dict[str, str]:
    if 'file' not in rules:
        message = 'the grammar has no file rule'
        raise ValueError(message)

    found = {name: name for name in rules if not is_auxiliary(name)}
    pending = [name for name in rules if is_auxiliary(name)]

    while pending:
        remaining = []

        for name in pending:
            rule = rules[name]
            needed = [
                item.argument
                for alternative in rule.alternatives
                for item in alternative.items
                if item.kind.endswith('rule')
            ]

            if all(held in found for held in needed):
                found[name] = signature(rule, found)
            else:
                remaining.append(name)

        if len(remaining) == len(pending):
            message = f'the auxiliary rules {remaining} refer to each other'
            raise ValueError(message)

        pending = remaining

    return found


def functions_of(text: str) -> dict[str, list[str]]:
    if '_PyPegen_parse(Parser *p)' not in text:
        message = 'the source is not a parser that pegen generated'
        raise ValueError(message)

    lines = text.split('\n')
    found = {}

    for index, line in enumerate(lines):
        declared = line.removesuffix('(Parser *p)')

        if declared == line:
            continue

        if not is_name(declared):
            continue

        if declared.endswith(('_raw', '_rule')):
            name = declared.removesuffix('_rule')
            found[name] = lines[index : lines.index('}', index)]

    return found


def argument_text(rest: str) -> str | None:
    if rest is None:
        message = 'argument_text needs the text after the parser argument'
        raise ValueError(message)

    if rest == ')':
        return ''

    return between(rest, closer=')', opener=', ')


def between(text: str, *, closer: str, opener: str) -> str | None:
    if text is None:
        message = 'between needs a text'
        raise ValueError(message)

    if not opener:
        message = 'between needs an opener'
        raise ValueError(message)

    if not closer:
        message = 'between needs a closer'
        raise ValueError(message)

    if len(text) < len(opener) + len(closer):
        return None

    if not text.startswith(opener):
        return None

    if not text.endswith(closer):
        return None

    return text[len(opener) : -len(closer)]


def is_auxiliary(name: str) -> bool:
    if not name:
        message = 'is_auxiliary needs the name of a rule'
        raise ValueError(message)

    kind, separator, number = name.removeprefix('_').rpartition('_')

    return (
        name.startswith('_')
        and kind in ('gather', 'loop0', 'loop1', 'tmp')
        and separator == '_'
        and is_number(number)
    )


def is_name(text: str) -> bool:
    if text is None:
        message = 'is_name needs a text'
        raise ValueError(message)

    return text.isascii() and text.replace('_', 'a').isalnum()


def is_number(text: str) -> bool:
    if text is None:
        message = 'is_number needs a text'
        raise ValueError(message)

    return text.isascii() and text.isdecimal()


def lexeme_at(text: str, start: int) -> str:
    if not 0 <= start < len(text):
        message = 'lexeme_at needs a position inside the text'
        raise ValueError(message)

    if text[start] == QUOTE:
        return string_at(text, start)

    if text.startswith(LEXEMES_DOUBLE, start):
        return text[start : start + 2]

    if text[start] in LEXEMES_SINGLE:
        return text[start]

    accepts = is_number if is_number(text[start]) else is_name
    lexeme = ''.join(itertools.takewhile(accepts, text[start:]))

    if not lexeme:
        message = f'no lexeme at {text[start:]!r}'
        raise ValueError(message)

    return lexeme


def lexemes_of(text: str) -> list[str]:
    if not text:
        message = 'lexemes_of needs the text of an action'
        raise ValueError(message)

    found = []
    position = 0

    while position < len(text):
        if text[position].isspace():
            position += 1
            continue

        lexeme = lexeme_at(text, position)
        found.append(lexeme)
        position += len(lexeme)

    return found


def string_at(text: str, start: int) -> str:
    if text[start] != QUOTE:
        message = 'string_at needs the position of an opening quote'
        raise ValueError(message)

    position = start + 1

    while position < len(text):
        if text[position] == QUOTE:
            return text[start : position + 1]

        position += 2 if text[position] == ESCAPE else 1

    message = f'the string at {text[start:]!r} has no closing quote'
    raise ValueError(message)


def look_parts(code: str) -> tuple[bool, str, str] | None:
    if code is None:
        message = 'look_parts needs the text of a condition'
        raise ValueError(message)

    if not code.startswith('_PyPegen_lookahead'):
        return None

    parts = between(code[code.index('(') :], closer=')', opener='(').split(', ', 3)
    message = f'no reading for the lookahead {code!r}'

    if len(parts) < 3:
        raise ValueError(message)

    if parts[0] not in ('0', '1'):
        raise ValueError(message)

    if parts[2] != 'p':
        raise ValueError(message)

    return parts[0] == '1', parts[1], parts[3] if len(parts) == 4 else ''


def operation(name: str, argument: int = 0) -> int:
    if name not in ACTION_NAMES:
        message = f'the action {name!r} is not in ACTION_NAMES'
        raise ValueError(message)

    if not 0 <= argument <= WORD_HALF_MAX:
        message = f'{ACTION_NAMES.index(name)} and {argument} do not fit a word'
        raise ValueError(message)

    return pair(high=argument, low=ACTION_NAMES.index(name))


def packed(
    *,
    messages: dict[str, int],
    names: dict[str, int],
    table: list[int],
    words: list[int],
) -> bytes:
    if len(table) != len(names) * len(VERSIONS):
        message = 'the version table does not cover every rule'
        raise ValueError(message)

    if any(not 0 <= word <= WORD_MAX for word in words):
        message = f'a word is over {WORD_MAX}'
        raise ValueError(message)

    if len(set(messages.values())) != len(messages):
        message = 'two messages share an index'
        raise ValueError(message)

    texts = [text.encode('ascii') for text in messages]
    vocabulary = '\n'.join(
        ' '.join(group)
        for group in (
            ACTION_NAMES,
            ARGUMENT_NAMES,
            ITEM_NAMES,
            NODE_NAMES,
            RULE_NAMES,
            SOFT_NAMES,
            TARGET_NAMES,
            TOKEN_NAMES,
        )
    ).encode('ascii')

    offsets = [0]

    for text in texts:
        offsets.append(offsets[-1] + len(text))

    header = (
        len(names),
        names['file'],
        names.get('fstring', 0),
        len(words),
        len(texts),
        offsets[-1],
        len(vocabulary),
        0,
    )

    return b''.join((
        struct.pack(f'<{len(header)}I', *header),
        struct.pack(f'<{len(table)}I', *table),
        struct.pack(f'<{len(offsets)}I', *offsets),
        struct.pack(f'<{len(words)}H', *words),
        *texts,
        vocabulary,
    ))


def pair(*, high: int, low: int) -> int:
    if not 0 <= low <= WORD_HALF_MAX:
        message = f'{low} and {high} do not fit a word'
        raise ValueError(message)

    if not 0 <= high <= WORD_HALF_MAX:
        message = f'{low} and {high} do not fit a word'
        raise ValueError(message)

    return low | high << 8


def reachable(rules: dict[str, Rule]) -> set[str]:
    if 'file' not in rules:
        message = 'the grammar has no file rule'
        raise ValueError(message)

    found = {name for name in ENTRY_NAMES if name in rules}
    pending = sorted(found)

    while pending:
        rule = rules[pending.pop()]
        called = [
            item.argument
            for alternative in rule.alternatives
            for item in alternative.items
            if item.kind.endswith('rule')
        ]

        if rule.kind == 'recursive':
            called.append(f'{rule.name}_raw')

        for name in called:
            if name not in found:
                found.add(name)
                pending.append(name)

    return found


def rules_of(text: str) -> dict[str, Rule]:
    if not text:
        message = 'the source is not a parser that pegen generated'
        raise ValueError(message)

    reader = RuleReader(tokens_of(text))
    functions = functions_of(text)
    rules = {name: reader.rule_of(name, lines) for name, lines in functions.items()}
    kept = reachable(rules)
    named = canonical({name: rules[name] for name in kept})
    found = {}

    for name in sorted(kept):
        rule = rules[name]
        alternatives = tuple(
            dataclasses.replace(
                alternative,
                items=tuple(
                    dataclasses.replace(item, argument=named[item.argument])
                    if item.kind.endswith('rule')
                    else item
                    for item in alternative.items
                ),
            )
            for alternative in rule.alternatives
        )

        found[named[name]] = dataclasses.replace(
            rule,
            alternatives=alternatives,
            name=named[name],
        )

    return found


def renamed(action: str, *, name: str, replacement: str) -> str:
    if action is None:
        message = 'renamed needs an action, which is empty when an alternative has none'
        raise ValueError(message)

    if not name:
        message = 'renamed needs a name'
        raise ValueError(message)

    if not replacement:
        message = f'renamed needs a replacement for {name}'
        raise ValueError(message)

    parts = []

    for _, characters in itertools.groupby(action, key=is_name):
        word = ''.join(characters)
        parts.append(replacement if word == name else word)

    return ''.join(parts)


def signature(rule: Rule, named: dict[str, str]) -> str:
    if not is_auxiliary(rule.name):
        message = f'the rule {rule.name} is not an auxiliary rule'
        raise ValueError(message)

    if rule.name in named:
        message = f'the rule {rule.name} already has a signature'
        raise ValueError(message)

    parts = []

    for alternative in rule.alternatives:
        items = [
            f'{item.kind}:{named[item.argument]}'
            if item.kind.endswith('rule')
            else f'{item.kind}:{item.argument}'
            for item in alternative.items
        ]

        names = [item.name or '' for item in alternative.items]
        prefix = '?' if alternative.invalid else ''
        action = alternative.action or ''

        for index, name in enumerate(names):
            if name:
                action = renamed(action, name=name, replacement=f'${index}')

        parts.append(f'{prefix}{" ".join(items)} => {action}')

    return f'({rule.kind} {" | ".join(parts)})'


def source_of(root: pathlib.Path, version: str) -> str:
    if not isinstance(root, pathlib.Path):
        message = f'source_of needs the path of a directory and not {root!r}'
        raise TypeError(message)

    if version not in VERSIONS:
        message = f'the version {version} is not in VERSIONS'
        raise ValueError(message)

    found = sorted(root.glob(f'{version}.*/Parser/parser.c'))
    found.extend(sorted(root.glob(f'{version}.*/Parser/pegen/parse.c')))
    generated = [path for path in found if b'@generated by pegen' in path.read_bytes()[:200]]

    if len(generated) != 1:
        message = f'{root} holds {len(generated)} generated parsers for Python {version}'
        raise ValueError(message)

    return generated[0].read_text(encoding='utf-8')


def tokens_of(text: str) -> dict[str, str]:
    if not text:
        message = 'tokens_of needs the source of a parser'
        raise ValueError(message)

    found = {}
    lines = text.splitlines()

    for line in lines:
        entry = between(line, closer='},', opener='        {"')
        name, separator, number = (entry or '').partition('", ')

        if not separator:
            continue

        if not is_name(name):
            continue

        if is_number(number):
            found[number] = name

    for line in lines:
        called, separator, name = line.partition("  // token='")
        number = called.partition('_PyPegen_expect_token(p, ')[2].partition(')')[0]

        if not separator:
            continue

        if not is_number(number):
            continue

        name = name.removesuffix("'")

        if found.setdefault(number, name) != name:
            message = f'the token {number} is both {found[number]!r} and {name!r}'
            raise ValueError(message)

    return found


def uncast(code: str) -> str:
    if code is None:
        message = 'uncast needs the text of a condition'
        raise ValueError(message)

    for cast in CASTS:
        code = code.replace(cast, '')

    head, opener, rest = code.partition('(asdl_')

    while opener:
        name, closer, tail = rest.partition('_seq*)')

        message = f'no reading for the cast in {code!r}'

        if not closer:
            raise ValueError(message)

        if not is_name(name):
            raise ValueError(message)

        code = head + tail
        head, opener, rest = code.partition('(asdl_')

    return code


if __name__ == '__main__':
    main()
