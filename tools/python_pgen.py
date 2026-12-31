import dataclasses
import pathlib
import struct
import sys

from python_grammar import TOKEN_ALIASES, TOKEN_NAMES

ACCEPT = 0xFFFF
KIND_COUNT = 128
NONTERMINAL_FIRST = 256
SYMBOL_NONTERMINAL = 0x100
WORD_BITS = 16


@dataclasses.dataclass(frozen=True)
class Automaton:
    first: frozenset[int]
    name: str
    states: tuple[tuple[tuple[int, int], ...], ...]


class Grammar:
    def __init__(self, labels: tuple[tuple[int, str | None], ...], tokens: list[str]) -> None:
        if labels is None:
            message = 'Grammar needs the labels of a grammar'
            raise ValueError(message)

        if tokens is None:
            message = 'Grammar needs the names of the tokens'
            raise ValueError(message)

        self.labels = labels
        self.tokens = tokens

    def automata_of(self, text: str) -> tuple[Automaton, ...]:
        if text is None:
            message = 'automata_of needs the source of a grammar'
            raise ValueError(message)

        block = between(text, end='\n};', start='static const dfa dfas[')
        states = states_of(text)
        found = []

        for entry in block.split('    {')[1:]:
            head, _, rest = entry.partition('states_')
            number, name = (part.strip().strip('"') for part in head.split(',')[:2])
            index, _, encoded = rest.partition(',')

            if int(number) != NONTERMINAL_FIRST + len(found):
                message = f'the automaton {name} is out of order'
                raise ValueError(message)

            automaton = Automaton(
                first=self.kinds_of(encoded.partition('"')[2].partition('"')[0]),
                name=name,
                states=states[int(index)],
            )

            found.append(automaton)

        return tuple(found)

    def kind_of(self, label: int) -> int:
        if not 0 <= label < len(self.labels):
            message = f'the grammar has no label {label}'
            raise ValueError(message)

        number, text = self.labels[label]
        name = self.tokens[number] if text is None else text

        return TOKEN_NAMES.index(TOKEN_ALIASES.get(name, name))

    def kinds_of(self, encoded: str) -> frozenset[int]:
        if encoded is None:
            message = 'kinds_of needs the bits of a first set'
            raise ValueError(message)

        octets = [int(part, 8) for part in encoded.split('\\')[1:]]

        return frozenset(
            self.kind_of(label)
            for label in range(len(self.labels))
            if octets[label // 8] >> (label % 8) & 1
        )

    def packed(self, automata: tuple[Automaton, ...]) -> bytes:
        if len(automata) > ACCEPT - SYMBOL_NONTERMINAL:
            message = f'the grammar has {len(automata)} automata, more than the symbols can name'
            raise ValueError(message)

        arcs = []
        firsts = []
        starts = []
        states = [0]

        for automaton in automata:
            base = len(states) - 1

            firsts.extend(bits_of(automaton.first))
            starts.append(base)

            for state in automaton.states:
                pairs = ((self.symbol_of(label), base + target) for label, target in state)

                for pair in dict.fromkeys(pairs):
                    arcs.extend(pair)

                states.append(len(arcs) // 2)

        vocabulary = ' '.join(automaton.name for automaton in automata).encode('ascii')
        header = (len(automata), len(states) - 1, len(arcs) // 2, len(vocabulary))
        words = (*header, *starts, *firsts, *states, *arcs)

        return struct.pack(f'<{len(words)}H', *words) + vocabulary

    def symbol_of(self, label: int) -> int:
        if not 0 <= label < len(self.labels):
            message = f'the grammar has no label {label}'
            raise ValueError(message)

        if label == 0:
            return ACCEPT

        number, _ = self.labels[label]

        if number < NONTERMINAL_FIRST:
            return self.kind_of(label)

        symbol = SYMBOL_NONTERMINAL + number - NONTERMINAL_FIRST

        if symbol >= ACCEPT:
            message = f'the nonterminal {number} does not fit a symbol'
            raise ValueError(message)

        return symbol


def main() -> None:
    if len(sys.argv) != 3:
        message = 'usage: python_pgen.py <directory of CPython 3.8 sources> <output file>'
        raise ValueError(message)

    root = pathlib.Path(sys.argv[1])
    tokens = tokens_of((root / 'Grammar/Tokens').read_text(encoding='utf-8'))
    text = (root / 'Python/graminit.c').read_text(encoding='utf-8')
    grammar = Grammar(labels_of(text), tokens)

    pathlib.Path(sys.argv[2]).write_bytes(grammar.packed(grammar.automata_of(text)))


def between(text: str, *, end: str, start: str) -> str:
    if text is None:
        message = 'between needs a text'
        raise ValueError(message)

    if not start:
        message = 'between needs a start'
        raise ValueError(message)

    if not end:
        message = 'between needs an end'
        raise ValueError(message)

    _, opening, rest = text.partition(start)
    found, closing, _ = rest.partition(end)
    message = f'no text between {start!r} and {end!r}'

    if not opening:
        raise ValueError(message)

    if not closing:
        raise ValueError(message)

    return found


def bits_of(kinds: frozenset[int]) -> list[int]:
    if any(kind >= KIND_COUNT for kind in kinds):
        message = f'the kinds {sorted(kinds)} do not fit {KIND_COUNT} bits'
        raise ValueError(message)

    return [
        sum(1 << bit for bit in range(WORD_BITS) if word * WORD_BITS + bit in kinds)
        for word in range(KIND_COUNT // WORD_BITS)
    ]


def labels_of(text: str) -> tuple[tuple[int, str | None], ...]:
    if text is None:
        message = 'labels_of needs the source of a grammar'
        raise ValueError(message)

    block = between(text, end='\n};', start='static const label labels[')
    found = []

    for entry in block.split('    {')[1:]:
        number, value = (part.strip() for part in entry.partition('}')[0].split(','))
        label = (int(number), None if value == '0' else value.strip('"'))

        found.append(label)

    return tuple(found)


def states_of(text: str) -> tuple[tuple[tuple[tuple[int, int], ...], ...], ...]:
    if text is None:
        message = 'states_of needs the source of a grammar'
        raise ValueError(message)

    arcs = {}
    found = []

    for block in text.split('static const arc arcs_')[1:]:
        name, _, rest = block.partition('[')
        pairs = between(rest, end='\n};', start='= {').split('{')[1:]

        arcs[name] = tuple(
            tuple(int(part) for part in pair.partition('}')[0].split(',')) for pair in pairs
        )

    for block in text.split('static state states_')[1:]:
        entries = between(block, end='\n};', start='= {').split('arcs_')[1:]

        found.append(tuple(arcs[entry.partition('}')[0]] for entry in entries))

    return tuple(found)


def tokens_of(text: str) -> list[str]:
    if text is None:
        message = 'tokens_of needs the text of Grammar/Tokens'
        raise ValueError(message)

    lines = [line.split() for line in text.splitlines()]

    return [
        parts[1].strip("'") if len(parts) == 2 else parts[0]
        for parts in lines
        if parts
        if not parts[0].startswith('#')
    ]


if __name__ == '__main__':
    main()
