import collections
import functools
import json
import os
import pathlib
import shutil
import subprocess
import sys
import tempfile
import types
from collections.abc import Callable
from typing import NamedTuple

ABOVE = ('getopts', 'proc_macro', 'rustc_std_workspace_std', 'std', 'sysroot', 'test')
CLOSURES = ('Fn', 'FnMut', 'FnOnce')
COLLECTING = ('Extend', 'FromIterator')
CRATES = ('core', 'alloc', 'std')
FLOATS = ('f16', 'f32', 'f64', 'f128')
FLOAT_TRAITS = 'Clone Copy Debug Default Display From<?> FromStr PartialEq PartialOrd'
INTEGERS = ('i8', 'i16', 'i32', 'i64', 'i128', 'isize', 'u8', 'u16', 'u32', 'u64', 'u128', 'usize')
INTEGER_TRAITS = f'{FLOAT_TRAITS} Eq Hash Ord TryFrom<?>'
ITERATING = ('IntoIterator', 'Iterator')
LETTERS = 'UVWXYZABCDEFGHIJKLMNOPQRST'
LINE_COLUMNS_MAX = 100
MACROS = ('macro', 'proc_attribute', 'proc_derive')
MODULES = ('array', 'cmp', 'convert', 'future', 'iter', 'mem', 'panic', 'ptr', 'slice', 'thread')
MODULES_HIDDEN = ('arch', 'legacy', 'nonpoison', 'os', 'poison', 'prelude', 'simd')
PLAIN = (
    'core::num::nonzero::NonZero',
    'core::num::saturating::Saturating',
    'core::num::wrapping::Wrapping',
)
PLATFORM_ALIASES = ('c_char', 'c_long', 'c_ulong')
PRIMITIVES = (*FLOATS, *INTEGERS, 'bool', 'char', 'str')
STEP_COUNT_MAX = 1 << 16

ASSOCIATED = types.MappingProxyType({
    'core::iter::traits::collect::IntoIterator': 'Item',
    'core::ops::deref::Deref': 'Target',
    'core::ops::index::Index': 'Output',
})

BUILTINS = types.MappingProxyType({
    'array': ('array', 'array', 'T'),
    'bool': ('bool', 'primitive', ''),
    'char': ('char', 'char', ''),
    'raw_pointer': ('pointer', 'ptr', 'T'),
    'raw_pointer_mut': ('pointer_mut', 'ptr', 'T'),
    'slice': ('slice', 'slice', 'T'),
    'str': ('str', 'str', ''),
})

FAMILIES = types.MappingProxyType({
    'alloc::borrow::Cow': ('Cow', 'borrow', 'T'),
    'alloc::boxed::Box': ('Box', 'boxed', 'T'),
    'alloc::collections::binary_heap::BinaryHeap': ('BinaryHeap', 'collections', 'T'),
    'alloc::collections::binary_heap::PeekMut': ('PeekMut', 'binary_heap', 'T'),
    'alloc::collections::btree::map::BTreeMap': ('BTreeMap', 'collections', 'KV'),
    'alloc::collections::btree::map::entry::Entry': ('btree_map::Entry', 'btree_map', 'KV'),
    'alloc::collections::btree::map::entry::OccupiedEntry': (
        'btree_map::OccupiedEntry',
        'btree_map',
        'KV',
    ),
    'alloc::collections::btree::map::entry::VacantEntry': (
        'btree_map::VacantEntry',
        'btree_map',
        'KV',
    ),
    'alloc::collections::btree::set::BTreeSet': ('BTreeSet', 'collections', 'T'),
    'alloc::collections::linked_list::LinkedList': ('LinkedList', 'collections', 'T'),
    'alloc::collections::vec_deque::VecDeque': ('VecDeque', 'collections', 'T'),
    'alloc::rc::Rc': ('Rc', 'rc', 'T'),
    'alloc::rc::Weak': ('rc::Weak', 'rc', 'T'),
    'alloc::string::String': ('String', 'string', ''),
    'alloc::sync::Arc': ('Arc', 'sync', 'T'),
    'alloc::sync::Weak': ('sync::Weak', 'sync', 'T'),
    'alloc::vec::Vec': ('Vec', 'vec', 'T'),
    'core::cell::Cell': ('Cell', 'cell', 'T'),
    'core::cell::Ref': ('Ref', 'cell', 'T'),
    'core::cell::RefCell': ('RefCell', 'cell', 'T'),
    'core::cell::RefMut': ('RefMut', 'cell', 'T'),
    'core::cell::UnsafeCell': ('UnsafeCell', 'cell', 'T'),
    'core::cell::lazy::LazyCell': ('LazyCell', 'cell', 'T'),
    'core::cell::once::OnceCell': ('OnceCell', 'cell', 'T'),
    'core::cmp::Reverse': ('Reverse', 'cmp', 'T'),
    'core::iter::adapters::peekable::Peekable': ('Peekable', 'iter', 'T'),
    'core::mem::manually_drop::ManuallyDrop': ('ManuallyDrop', 'mem', 'T'),
    'core::mem::maybe_uninit::MaybeUninit': ('MaybeUninit', 'mem', 'T'),
    'core::num::nonzero::NonZero': ('NonZero', 'num', 'T'),
    'core::num::wrapping::Wrapping': ('Wrapping', 'num', 'T'),
    'core::ops::control_flow::ControlFlow': ('ControlFlow', 'ops', 'BC'),
    'core::ops::range::Bound': ('Bound', 'ops', 'T'),
    'core::ops::range::Range': ('Range', 'ops', 'T'),
    'core::ops::range::RangeFrom': ('RangeFrom', 'ops', 'T'),
    'core::ops::range::RangeInclusive': ('RangeInclusive', 'ops', 'T'),
    'core::ops::range::RangeTo': ('RangeTo', 'ops', 'T'),
    'core::ops::range::RangeToInclusive': ('RangeToInclusive', 'ops', 'T'),
    'core::option::Option': ('Option', 'option', 'T'),
    'core::panic::unwind_safe::AssertUnwindSafe': ('AssertUnwindSafe', 'panic', 'T'),
    'core::pin::Pin': ('Pin', 'pin', 'T'),
    'core::ptr::non_null::NonNull': ('NonNull', 'ptr', 'T'),
    'core::result::Result': ('Result', 'result', 'TE'),
    'core::task::poll::Poll': ('Poll', 'task', 'T'),
    'std::collections::hash::map::Entry': ('hash_map::Entry', 'hash_map', 'KV'),
    'std::collections::hash::map::HashMap': ('HashMap', 'collections', 'KV'),
    'std::collections::hash::map::OccupiedEntry': ('hash_map::OccupiedEntry', 'hash_map', 'KV'),
    'std::collections::hash::map::VacantEntry': ('hash_map::VacantEntry', 'hash_map', 'KV'),
    'std::collections::hash::set::HashSet': ('HashSet', 'collections', 'T'),
    'std::sync::lazy_lock::LazyLock': ('LazyLock', 'sync', 'T'),
    'std::sync::mpsc::Receiver': ('Receiver', 'mpsc', 'T'),
    'std::sync::mpsc::Sender': ('Sender', 'mpsc', 'T'),
    'std::sync::mpsc::SyncSender': ('SyncSender', 'mpsc', 'T'),
    'std::sync::once_lock::OnceLock': ('OnceLock', 'sync', 'T'),
    'std::sync::poison::PoisonError': ('PoisonError', 'sync', 'T'),
    'std::sync::poison::mutex::Mutex': ('Mutex', 'sync', 'T'),
    'std::sync::poison::mutex::MutexGuard': ('MutexGuard', 'sync', 'T'),
    'std::sync::poison::rwlock::RwLock': ('RwLock', 'sync', 'T'),
    'std::sync::poison::rwlock::RwLockReadGuard': ('RwLockReadGuard', 'sync', 'T'),
    'std::sync::poison::rwlock::RwLockWriteGuard': ('RwLockWriteGuard', 'sync', 'T'),
    'std::thread::join_handle::JoinHandle': ('JoinHandle', 'thread', 'T'),
    'std::thread::local::LocalKey': ('LocalKey', 'thread', 'T'),
    'std::thread::scoped::ScopedJoinHandle': ('ScopedJoinHandle', 'thread', 'T'),
})

HEADS = types.MappingProxyType(BUILTINS | FAMILIES)

HEADER = """pub const Alias = struct {
    module: []const u8,
    name: []const u8,
    parameters: []const u8 = "",
    spelled: []const u8,
};

pub const Constructor = struct {
    family: []const u8,
    name: []const u8,
    signature: []const u8,
};

pub const Family = struct {
    exclusive: []const u8 = "",
    methods: []const Method,
    module: []const u8,
    name: []const u8,
    output: []const u8 = "",
    parameters: []const u8 = "",
    shared: []const u8 = "",
    target: []const u8 = "",
    traits: []const []const u8 = &.{},
    value: []const u8 = "",
};

pub const Field = struct {
    family: []const u8,
    name: []const u8,
    spelled: []const u8,
};

pub const Function = struct {
    generics: []const u8 = "",
    module: []const u8,
    name: []const u8,
    signature: []const u8,
};

pub const Iterator = struct {
    item: []const u8,
    module: []const u8,
    name: []const u8,
    parameters: []const u8,
};

pub const Method = struct {
    generics: []const u8 = "",
    name: []const u8,
    signature: []const u8,
};

pub const Trait = struct {
    is_auto: bool = false,
    is_prelude: bool,
    methods: []const Method = &.{},
    module: []const u8,
    name: []const u8,
    object_methods: []const Method = &.{},
    parameters: []const u8 = "",
    supertraits: []const []const u8 = &.{},
    types: []const []const u8 = &.{},
};
"""

IMPLIED = types.MappingProxyType({
    'Clone': ('Copy',),
})

ITERATORS = (
    'core::iter::traits::double_ended::DoubleEndedIterator',
    'core::iter::traits::exact_size::ExactSizeIterator',
    'core::iter::traits::iterator::Iterator',
)

OUTPUTS = types.MappingProxyType({
    'array': 'Slot<I, Self>',
})

SLICE_PAGE = '''
#[rustc_doc_primitive = "slice"]
/// slice
#[stable(feature = "rust1", since = "1.0.0")]
const SLICE_PAGE: () = ();
'''

SPELLINGS = types.MappingProxyType({
    'addr': 'address',
    'buf': 'buffer',
    'cmp': 'comparison',
    'dir': 'directory',
    'info': 'information',
    'ref': 'reference',
    'str': 'string_slice',
    'sync': 'synchronized',
    'vec': 'vector',
})

TRAITS = types.MappingProxyType({
    'alloc::borrow::ToOwned': True,
    'alloc::io::buf_read::BufRead': False,
    'alloc::io::read::Read': False,
    'alloc::string::ToString': True,
    'core::any::Any': False,
    'core::borrow::Borrow': False,
    'core::borrow::BorrowMut': False,
    'core::clone::Clone': True,
    'core::cmp::Eq': True,
    'core::cmp::Ord': True,
    'core::cmp::PartialEq': True,
    'core::cmp::PartialOrd': True,
    'core::convert::AsMut': True,
    'core::convert::AsRef': True,
    'core::convert::From': True,
    'core::convert::Into': True,
    'core::convert::TryFrom': True,
    'core::convert::TryInto': True,
    'core::default::Default': True,
    'core::error::Error': False,
    'core::fmt::Debug': False,
    'core::fmt::Display': False,
    'core::future::future::Future': True,
    'core::future::into_future::IntoFuture': True,
    'core::hash::Hash': False,
    'core::hash::Hasher': False,
    'core::io::seek::Seek': False,
    'core::io::write::Write': False,
    'core::iter::traits::collect::Extend': True,
    'core::iter::traits::collect::FromIterator': True,
    'core::iter::traits::collect::IntoIterator': True,
    'core::iter::traits::double_ended::DoubleEndedIterator': True,
    'core::iter::traits::exact_size::ExactSizeIterator': True,
    'core::iter::traits::iterator::Iterator': True,
    'core::marker::Copy': True,
    'core::marker::Send': True,
    'core::marker::Sized': True,
    'core::marker::Sync': True,
    'core::marker::Unpin': True,
    'core::ops::deref::Deref': False,
    'core::ops::deref::DerefMut': False,
    'core::ops::function::Fn': True,
    'core::ops::function::FnMut': True,
    'core::ops::function::FnOnce': True,
    'core::ops::index::Index': False,
    'core::ops::index::IndexMut': False,
    'core::panic::unwind_safe::RefUnwindSafe': False,
    'core::panic::unwind_safe::UnwindSafe': False,
    'core::str::traits::FromStr': False,
})


class Members(NamedTuple):
    constructors: list
    fields: list


class Method(NamedTuple):
    name: str
    generics: str
    signature: str


class Row(NamedTuple):
    exclusive: str
    methods: list
    module: str
    name: str
    output: str
    parameters: str
    shared: str
    target: str
    traits: list[str]
    value: str


class Scope(NamedTuple):
    bounds: dict
    crate: str
    item: Tree | None
    names: dict


class Tree(NamedTuple):
    kind: str
    name: str = ''
    parts: tuple = ()


class Plan(NamedTuple):
    finish: Callable[..., Tree | Plan | None]
    parts: tuple[tuple[Scope, dict | str] | Tree, ...]


type Step = Tree | Plan | None

ITEM = Tree('parameter', 'T')
NEVER = Tree('never')
SELF = Tree('parameter', 'Self')
UNIT = Tree('tuple')
UNKNOWN = Tree('unknown')

OBJECT_METHODS = types.MappingProxyType({
    'core::any::Any': (
        Method('downcast_mut', 'U', '&mut self -> Option<&mut U>'),
        Method('downcast_ref', 'U', '&self -> Option<&U>'),
        Method('is', '', '&self -> bool'),
    ),
    'core::error::Error': (
        Method('downcast', 'U', 'self: Box<Self> -> Result<Box<U>, Box<Self>>'),
        Method('downcast_mut', 'U', '&mut self -> Option<&mut U>'),
        Method('downcast_ref', 'U', '&self -> Option<&U>'),
        Method('is', '', '&self -> bool'),
    ),
})


class Library:
    def __init__(self, folder: pathlib.Path) -> None:
        assert folder.is_dir(), folder

        self.crates = {name: crate_read(folder / f'{name}.json') for name in CRATES}
        self.impls = collections.defaultdict(list)
        self.modules = collections.defaultdict(set)
        self.named = {}

        for crate in CRATES:
            self._names_add(crate)
            self._impls_add(crate)
            self._modules_add(crate)

        self.namesakes = self._namesakes()
        self.heads = {**HEADS, **self._plain_heads()}

    def _impls_add(self, crate: str) -> None:
        assert crate in self.crates, crate

        for item in self.crates[crate]['index'].values():
            block = item['inner'].get('impl')

            if block is None:
                continue

            if any(block.get(name) for name in ('blanket_impl', 'is_negative', 'is_synthetic')):
                continue

            self.impls[self.head_of(crate, block['for'])].append((crate, block))

    def _module_items(self, crate: str, key: int) -> list[tuple[int, str]]:
        assert crate in self.crates, crate
        assert key is not None

        held = self.crates[crate]
        found = []
        queue = [key]

        for step in queue:
            assert len(queue) <= STEP_COUNT_MAX

            item = held['index'].get(str(step)) or {'inner': {}}
            keys = item['inner'].get('module', {'items': []})['items']

            for child in (held['index'].get(str(name)) for name in keys):
                if (child or {}).get('visibility') != 'public':
                    continue

                used = child['inner'].get('use')

                if used is None:
                    found.append((child['id'], child['name']))
                elif used['id'] is None:
                    continue
                elif used['is_glob']:
                    queue.append(used['id'])
                else:
                    found.append((used['id'], used['name']))

        return found

    def _modules_add(self, crate: str) -> None:
        assert crate in self.crates, crate

        held = self.crates[crate]
        queue = [(held['root'], crate)]
        seen = set(queue)

        for key, module in queue:
            assert len(queue) <= STEP_COUNT_MAX

            for child in self._module_items(crate, key):
                summary = held['paths'].get(str(child[0]))

                if None in (summary, child[1]):
                    continue

                if summary['kind'] != 'module':
                    self.modules['::'.join(summary['path'])].add((module, child[1]))
                    continue

                if child[1] in MODULES_HIDDEN:
                    continue

                if child not in seen:
                    seen.add(child)
                    queue.append(child)

    def _names_add(self, crate: str) -> None:
        assert crate in self.crates, crate

        held = self.crates[crate]

        for key, summary in held['paths'].items():
            if summary['crate_id'] != 0:
                continue

            if summary['kind'] in MACROS:
                continue

            if key in held['index']:
                self.named['::'.join(summary['path'])] = (crate, key)

    def _has_method(self, crate: str, block: dict) -> bool:
        assert crate in self.crates, crate
        assert block

        items = [] if block['trait'] else self.items_of(crate, block['items'])

        return any('function' in item['inner'] and is_stable(item) for item in items)

    def _namesakes(self) -> list[str]:
        found = collections.defaultdict(set)

        for path in self.modules:
            if path not in self.named:
                continue

            item = self.item_named(path)

            if not is_stable(item):
                continue

            if {'enum', 'struct', 'union'} & set(item['inner']):
                found[name_last(path)].add(self.module_of(path))

        return sorted(name for name, modules in found.items() if len(modules) > 1)

    def _plain_heads(self) -> dict[str, tuple[str, str, str]]:
        found = {}

        for path, blocks in self.impls.items():
            is_public = path in self.named and self.modules.get(path)
            is_plain = is_public and path not in HEADS

            if not is_plain:
                continue

            item = self.item_named(path)
            kind, value = next(iter(item['inner'].items()))
            is_type = kind in {'enum', 'struct', 'union'} and is_stable(item)

            if not is_type:
                continue

            kinds = [part['kind'] for part in value['generics']['params']]
            formal = [part for part in kinds if 'lifetime' not in part]
            is_typed = all('type' in part for part in formal)

            if not is_typed:
                continue

            traits = [(crate, block['trait']) for crate, block in blocks if block['trait']]

            if any(name_last(self.path_of(*trait)) == 'Iterator' for trait in traits):
                continue

            if any(self._has_method(crate, block) for crate, block in blocks):
                found[path] = (self.name_of(path), self.module_of(path), 'TUV'[:len(formal)])

        return found

    def blocks_of(self, trait: str) -> list[tuple[str, tuple[str, dict]]]:
        assert trait

        found = []

        for path, blocks in self.impls.items():
            for crate, block in blocks:
                held = self.path_of(crate, block['trait']) if block['trait'] else ''

                if name_last(held) == trait:
                    found.append((path, (crate, block)))

        return found

    def head_of(self, crate: str, held: dict) -> str:
        assert crate in self.crates, crate
        assert held

        kind, value = next(iter(held.items()))

        match kind:
            case 'borrowed_ref':
                return '&mut' if value['is_mutable'] else '&'
            case 'primitive':
                return value
            case 'raw_pointer':
                return 'raw_pointer_mut' if value['is_mutable'] else kind
            case 'resolved_path':
                return self.path_of(crate, value)
            case _:
                return kind

    def item_named(self, path: str) -> dict:
        assert path in self.named, path

        return self.item_of(*self.named[path])

    def item_of(self, crate: str, key: int | str) -> dict | None:
        assert crate in self.crates, crate
        assert key is not None

        return self.crates[crate]['index'].get(str(key))

    def items_of(self, crate: str, keys: list) -> list[dict]:
        assert crate in self.crates, crate
        assert keys is not None

        held = (self.item_of(crate, key) for key in keys)

        return [item for item in held if item is not None]

    def module_of(self, path: str) -> str:
        assert path in self.modules, path

        return min(module for module, name in self.modules[path] if name == name_last(path))

    def name_of(self, path: str) -> str:
        assert path in self.named, path

        name = name_last(path)

        return f'{self.module_of(path)}::{name}' if name in self.namesakes else name

    def path_of(self, crate: str, held: dict) -> str:
        assert crate in self.crates, crate
        assert held

        summary = self.crates[crate]['paths'].get(str(held['id']))

        return held['path'] if summary is None else '::'.join(summary['path'])

    def trait_of(self, path: str) -> dict:
        assert path in self.named, path

        return self.item_named(path)['inner']['trait']


class Speller:
    def __init__(self, library: Library) -> None:
        assert library.named

        self.library = library

    def _aliased(self, crate: str, *, alias: dict, arguments: list[Tree]) -> Plan:
        assert crate in CRATES, crate
        assert alias
        assert arguments is not None

        names = [held['name'] for held in alias['generics']['params'] if 'type' in held['kind']]
        arguments_named = dict(zip(names, arguments, strict=False))
        inner = Scope(bounds={}, crate=crate, item=None, names=arguments_named)

        return Plan(finish=tree_only, parts=((inner, alias['type']),))

    def _bounded(self, scope: Scope, bounds: list) -> Tree | Plan:
        assert scope.crate in CRATES, scope.crate
        assert bounds is not None

        inner = Scope({'impl': bounds}, scope.crate, scope.item, scope.names)
        closure = bound_of(inner, 'impl', CLOSURES)

        if closure:
            return self._closure(scope, closure)

        item = item_bound_of(inner, 'impl', ITERATING)

        return Plan(finish=iterator_over, parts=((scope, item),)) if item else UNKNOWN

    def _closure(self, scope: Scope, trait: dict) -> Plan:
        assert scope.crate in CRATES, scope.crate
        assert trait

        held = trait['args']['parenthesized']
        inputs = [(scope, part) for part in held['inputs']]
        output = (scope, held['output']) if held['output'] else UNIT

        return Plan(finish=functools.partial(tree_over, 'closure'), parts=(*inputs, output))

    def _generic(self, scope: Scope, name: str) -> Tree | Plan:
        assert scope.crate in CRATES, scope.crate
        assert name

        if name in scope.names:
            return scope.names[name]

        closure = bound_of(scope, name, CLOSURES) or {}

        if 'parenthesized' in (closure.get('args') or {}):
            return self._closure(scope, closure)

        item = item_bound_of(scope, name, ITERATING)

        if item:
            finish = functools.partial(name_iterated, scope, name)
            return Plan(finish=finish, parts=((scope, item),))

        used = set().union(*(letters_of(held) for held in scope.names.values()))
        free = [held for held in (name, *LETTERS) if held not in used]
        letter = next(held for held in free if len(held) == 1)

        scope.names[name] = Tree('parameter', letter)
        collecting = bound_of(scope, name, COLLECTING)

        if collecting:
            finish = functools.partial(name_collected, scope, name)
            return Plan(finish=finish, parts=((scope, arguments_of(collecting['args'])[0]),))

        return scope.names[name]

    def _iterated(self, path: str, arguments: list[Tree]) -> Step:
        assert path
        assert arguments is not None

        if path == 'core::iter::adapters::flatten::Flatten':
            return each_of(each_of(arguments[0]))

        for crate, block in self.library.impls.get(path, []):
            if name_last((block['trait'] or {'path': ''})['path']) != 'Iterator':
                continue

            items = self.library.items_of(crate, block['items'])
            item = next(held for held in items if held['name'] == 'Item')
            formal = arguments_of(block['for']['resolved_path']['args'])
            names = {}

            for part, held in zip(formal, arguments, strict=False):
                names |= matched(part, held)

            bounds = bounds_of(block['generics'])
            scope = Scope(bounds=bounds, crate=crate, item=None, names=names)
            names_add(scope)

            return Plan(finish=tree_only, parts=((scope, item['inner']['assoc_type']['type']),))

        return None

    def _named(self, scope: Scope, held: dict) -> Plan:
        assert scope.crate in CRATES, scope.crate
        assert held

        finish = functools.partial(self._named_over, scope, held)

        return Plan(finish=finish, parts=parts_of(scope, arguments_of(held['args'])))

    def _named_over(self, scope: Scope, held: dict, *arguments: Tree) -> Tree | Plan:
        assert scope.crate in CRATES, scope.crate
        assert held
        assert len(arguments) == len(arguments_of(held['args']))

        path = self.library.path_of(scope.crate, held)

        if scope.item:
            itself = Tree('name', 'Iter', (scope.item,))
            arguments = [itself if part == SELF else part for part in arguments]

        if path == 'core::iter::adapters::peekable::Peekable':
            return Tree('name', 'Peekable', (each_of(arguments[0]),))

        if path in self.library.heads:
            name, _, parameters = self.library.heads[path]
            return Tree('name', name, tuple(arguments[:len(parameters)]))

        item = self._iterated(path, arguments)

        if item:
            parts = item.parts if isinstance(item, Plan) else (item,)
            return Plan(finish=iterator_over, parts=parts)

        if path not in self.library.named:
            return UNKNOWN

        alias = self.library.item_named(path)['inner'].get('type_alias')

        if alias:
            crate, _ = self.library.named[path]
            return self._aliased(crate, alias=alias, arguments=arguments)

        if arguments:
            return UNKNOWN

        return Tree('name', self.library.name_of(path)) if self.library.modules[path] else UNKNOWN

    def _pointed(self, scope: Scope, kind: str, value: dict) -> Plan:
        assert scope.crate in CRATES, scope.crate
        assert kind in ('borrowed_ref', 'raw_pointer'), kind
        assert value

        names = ('reference', 'exclusive') if kind == 'borrowed_ref' else ('pointer', 'writable')
        finish = functools.partial(tree_over, names[value['is_mutable']])

        return Plan(finish=finish, parts=((scope, value['type']),))

    def _projected(self, scope: Scope, held: dict) -> Plan:
        assert scope.crate in CRATES, scope.crate
        assert held

        finish = functools.partial(self._projected_over, scope, held)

        return Plan(finish=finish, parts=((scope, held['self_type']),))

    def _projected_over(self, scope: Scope, held: dict, itself: Tree) -> Tree | Plan:
        assert scope.crate in CRATES, scope.crate
        assert held
        assert itself.kind

        trait = self.library.path_of(scope.crate, held['trait']) if held['trait'] else ''

        match held['name']:
            case 'Item':
                return (scope.item if itself == SELF else None) or each_of(itself)
            case 'IntoIter':
                return Tree('name', 'Iter', (each_of(itself),))
            case 'Output' if trait.endswith('::SliceIndex'):
                return Tree('name', 'Slot', (itself, SELF))
            case 'Output' if trait.endswith('::Index'):
                given = arguments_of(held['trait']['args']) or [{'generic': 'Idx'}]
                return Plan(finish=slot_over, parts=((scope, given[0]), itself))
            case 'Owned' | 'Target':
                return Tree('name', held['name'], (itself,))
            case _:
                return UNKNOWN

    def _settled(self, step: Step) -> Tree | None:
        assert step is None or step

        stack = []

        for _ in range(STEP_COUNT_MAX):
            if isinstance(step, Plan):
                stack.append((step, []))
            elif stack:
                stack[-1][1].append(step)
            else:
                return step

            plan, found = stack[-1]

            if len(found) == len(plan.parts):
                stack.pop()
                step = plan.finish(*found)
                continue

            part = plan.parts[len(found)]
            step = part if isinstance(part, Tree) else self._step(*part)

        message = f'a type takes more than {STEP_COUNT_MAX} steps'
        raise ValueError(message)

    def _step(self, scope: Scope, held: dict | str) -> Tree | Plan:
        assert scope.crate in CRATES, scope.crate
        assert held

        if held == 'infer':
            return UNKNOWN

        kind, value = next(iter(held.items()))

        match kind:
            case 'array':
                finish = functools.partial(tree_over, 'array')
                return Plan(finish=finish, parts=((scope, value['type']),))
            case 'borrowed_ref' | 'raw_pointer':
                return self._pointed(scope, kind, value)
            case 'dyn_trait':
                path = self.library.path_of(scope.crate, value['traits'][0]['trait'])
                named = Tree('name', f'dyn::{name_last(path)}')
                return named if path in OBJECT_METHODS else UNKNOWN
            case 'generic':
                return self._generic(scope, value)
            case 'impl_trait':
                return self._bounded(scope, value)
            case 'primitive':
                own = Tree('primitive', value) if value in PRIMITIVES else UNKNOWN
                return NEVER if value == 'never' else scope.names.get(value, own)
            case 'qualified_path':
                return self._projected(scope, value)
            case 'resolved_path':
                return self._named(scope, value)
            case 'slice':
                return Plan(finish=functools.partial(tree_over, 'slice'), parts=((scope, value),))
            case 'tuple':
                finish = functools.partial(tree_over, 'tuple')
                return Plan(finish=finish, parts=parts_of(scope, value))
            case _:
                return UNKNOWN

    def iterated(self, path: str, arguments: list[Tree]) -> Tree | None:
        assert path in self.library.named, path
        assert arguments is not None

        return self._settled(self._iterated(path, arguments))

    def lowered(self, scope: Scope, held: dict | str) -> Tree:
        assert scope.crate in CRATES, scope.crate
        assert held

        return self._settled(self._step(scope, held))

    def method_of(self, scope: Scope, function: dict) -> Method:
        assert scope.crate in CRATES, scope.crate
        assert 'function' in function['inner'], function['name']

        held = function['inner']['function']
        written = bounds_of({'params': [], 'where_predicates': []}, held['generics'])
        inner = scope._replace(bounds=written | dict(scope.bounds), names=dict(scope.names))

        for name, bounds in bounds_of(held['generics']).items():
            inner.bounds[name] = scope.bounds.get(name, []) + bounds

        item = item_bound_of(inner, 'Self', ('Iterator',))

        if item:
            inner = inner._replace(item=self.lowered(inner, item))

        inputs = []

        for name, part in held['sig']['inputs']:
            itself = self.lowered(inner, part)

            if name != 'self':
                inputs.append(spelled(itself))
            elif item:
                inputs.append(f'self: Iter<{spelled(inner.item)}>')
            else:
                inputs.append(receiver_of(inner, itself))

        output = self.lowered(inner, held['sig']['output']) if held['sig']['output'] else UNIT
        suffix = '' if output == UNIT else f' -> {spelled(output)}'

        return Method(
            function['name'],
            generics_of(inner, held, output),
            f'{", ".join(inputs)}{suffix}'.strip(),
        )


class Table:
    def __init__(self, library: Library) -> None:
        assert library.named

        self.library = library
        self.speller = Speller(library)

    def _alias_of(self, path: str) -> tuple[str, str, str, str] | None:
        assert path in self.library.named, path

        crate, _ = self.library.named[path]
        alias = self.library.item_named(path)['inner'].get('type_alias')

        if not alias:
            return None

        if not self.library.modules[path]:
            return None

        name = name_last(path)

        if name in PLATFORM_ALIASES:
            return None

        formal = [held['name'] for held in alias['generics']['params'] if 'type' in held['kind']]
        pairs = zip(formal, 'TUV', strict=False)
        names = {held: Tree('parameter', letter) for held, letter in pairs}
        scope = Scope(bounds={}, crate=crate, item=None, names=names)
        lowered = self.speller.lowered(scope, alias['type'])
        row = (self.library.module_of(path), name, 'TUV'[:len(formal)], spelled(lowered))

        return None if lowered == UNKNOWN else row

    def _associated_of(self, head: str, *, trait: str) -> Tree | None:
        assert head in self.library.heads, head
        assert trait in ASSOCIATED, trait

        parameters = self.library.heads[head][2]

        for crate, block in self.library.impls.get(head, []):
            if self._trait_path(crate, block) != trait:
                continue

            parts = parameters_of(block['for'], parameters)

            if is_generic(parts):
                return self._associated_type(crate, block, names=names_of(parts, parameters))

        return None

    def _associated_type(self, crate: str, block: dict, *, names: dict) -> Tree:
        assert crate in CRATES, crate
        assert block['trait']
        assert names is not None

        trait = self._trait_path(crate, block)
        items = self.library.items_of(crate, block['items'])
        held = next(item for item in items if item['name'] == ASSOCIATED[trait])
        bounds = bounds_of(block['generics'])
        scope = Scope(bounds=bounds, crate=crate, item=None, names={'Self': SELF, **names})

        return self.speller.lowered(scope, held['inner']['assoc_type']['type'])

    def _borrowed_items(self, head: str) -> dict[str, str]:
        assert head in self.library.heads, head

        found = {'&': '', '&mut': ''}
        parameters = self.library.heads[head][2]

        for reference in found:
            for crate, block in self.library.impls[reference]:
                if ASSOCIATED.get(self._trait_path(crate, block)) != 'Item':
                    continue

                held = block['for']['borrowed_ref']['type']

                if self.library.head_of(crate, held) != head:
                    continue

                parts = parameters_of(held, parameters)

                if is_generic(parts):
                    names = names_of(parts, parameters)
                    item = self._associated_type(crate, block, names=names)
                    found[reference] = spelled(item)

        return found

    def _families_print(self) -> None:
        rows = [self._family_row(head) for head in self.library.heads]

        for name, written, traits in (
            ('float', FLOATS, FLOAT_TRAITS),
            ('integer', INTEGERS, INTEGER_TRAITS),
        ):
            methods = self._number_methods(written)
            held = sorted(traits.split(' '))
            rows.append(Row('', methods, 'primitive', name, '', '', '', '', held, ''))

        names = ['Clone', *sorted(name_last(path) for path in ITERATORS)]
        rows.append(Row('', [], 'iter', 'Iter', '', 'T', '', '', names, 'T'))
        rows.sort(key=lambda row: row.name)

        for row in rows:
            if row.methods:
                methods_print(constant_of(row.name), row.methods)

        print('pub const families = [_]Family{')

        for row in rows:
            family_print(row)

        print('};')
        print()

    def _family_members(self, head: str) -> Members:
        assert head in FAMILIES, head

        name, _, parameters = FAMILIES[head]
        crate, _ = self.library.named[head]
        item = self.library.item_named(head)
        found = Members([], [])
        kind = next(iter(item['inner']))

        if kind not in ('enum', 'struct'):
            return found

        held = item['inner'][kind]
        shapes = [(item['name'], held.get('kind'))]

        if kind == 'enum':
            variants = self.library.items_of(crate, held['variants'])
            shapes = [(part['name'], part['inner']['variant']['kind']) for part in variants]

        formal = [part['name'] for part in held['generics']['params'] if 'type' in part['kind']]
        pairs = zip(formal, parameters, strict=False)
        names = {part: Tree('parameter', letter) for part, letter in pairs}
        scope = Scope(bounds={}, crate=crate, item=None, names=names)
        itself = Tree('name', name, tuple(Tree('parameter', letter) for letter in parameters))

        for shape_name, shape in shapes:
            fields = self._fields_of(crate, shape)

            if fields is None:
                continue

            is_named = isinstance(shape, dict) and 'plain' in shape
            spellings = [spelled(self.speller.lowered(scope, part)) for _, part in fields]

            if is_named:
                names = (field for field, _ in fields)
                found.fields.extend(zip((name,) * len(fields), names, spellings, strict=True))
                continue

            signature = f'{", ".join(spellings)} -> {spelled(itself)}'.strip()
            found.constructors.append((name, shape_name, signature))

        return found

    def _family_methods(self, head: str, *, parameters: str) -> list[Method]:
        assert head
        assert parameters is not None

        rows = []

        for crate, block in self.library.impls.get(head, []):
            if block['trait'] is not None:
                continue

            parts = parameters_of(block['for'], parameters)
            is_plain = is_generic(parts)
            names = {f'{letter} of the family': Tree('parameter', letter) for letter in parameters}

            if is_plain:
                names = names_of(parts, parameters)
            elif head in PLAIN:
                continue
            else:
                assert parts

            if head.endswith('::Peekable'):
                names = {'I': Tree('name', 'Iter', (ITEM,))}

            if head in PRIMITIVES:
                names[head] = SELF

            bounds = bounds_of(block['generics'])
            scope = Scope(bounds=bounds, crate=crate, item=None, names=names)
            names['Self'] = SELF if is_plain else self.speller.lowered(scope, block['for'])
            rows += self._functions_of(block['items'], scope)

        return sorted(set(rows))

    def _family_row(self, head: str) -> Row:
        assert head in self.library.heads, head

        name, module, parameters = self.library.heads[head]
        borrowed = self._borrowed_items(head)
        found = {ASSOCIATED[trait]: self._associated_of(head, trait=trait) for trait in ASSOCIATED}
        held = {kind: spelled(tree) if tree else '' for kind, tree in found.items()}
        traits = self._family_traits(head)

        return Row(
            exclusive=borrowed['&mut'],
            methods=self._family_methods(head, parameters=parameters),
            module=module,
            name=name,
            output=OUTPUTS.get(name, held['Output']),
            parameters=parameters,
            shared=borrowed['&'],
            target=held['Target'],
            traits=traits,
            value=held['Item'] or ('T' if 'Iterator' in traits else ''),
        )

    def _family_trait(
        self,
        head: str,
        *,
        block: dict,
        crate: str,
        indexed: dict[str, Tree],
    ) -> str:
        assert head in self.library.heads, head
        assert crate in CRATES, crate
        assert block['trait']
        assert indexed is not None

        path = self._trait_path(crate, block)
        name = name_last(path)
        parameters = self.library.heads[head][2]
        parts = parameters_of(block['for'], parameters)

        if not is_generic(parts):
            return f'{name}<?>'

        bounds = bounds_of(block['generics'])
        names = names_of(parts, parameters)
        names_held = {'Self': SELF, **names, **indexed}
        scope = Scope(bounds=bounds, crate=crate, item=None, names=names_held)
        given = [] if name in CLOSURES else arguments_of(block['trait']['args'])
        arguments = ', '.join(spelled(self.speller.lowered(scope, part)) for part in given)
        letters = ''
        wanted = (name, *IMPLIED.get(name, ()))

        for generic, held in names.items():
            if bound_of(scope, generic, wanted):
                letters += held.name.lower() if is_relaxed(scope, generic) else held.name

        if head.endswith('::Peekable'):
            letters = '' if path in ITERATORS else letters

        return f'{name}{f"<{arguments}>" if arguments else ""}{f"({letters})" if letters else ""}'

    def _family_traits(self, head: str) -> list[str]:
        assert head in self.library.heads, head

        found = set()

        for crate, block in self.library.impls.get(head, []):
            path = self._trait_path(crate, block)

            if path not in TRAITS:
                continue

            if self.library.trait_of(path)['is_auto']:
                continue

            for indexed in self._indexes_of(crate, block):
                trait = self._family_trait(head, block=block, crate=crate, indexed=indexed)
                found.add(trait)

        return sorted(found)

    def _fields_of(self, crate: str, shape: dict | str) -> list | None:
        assert crate in CRATES, crate
        assert shape

        if shape in ('plain', 'unit'):
            return [] if shape == 'plain' else None

        kind, value = next(iter(shape.items()))
        keys = value if kind == 'tuple' else value['fields']

        if None in keys:
            return None

        held = [self.library.item_of(crate, key) or {} for key in keys]
        is_whole = kind == 'tuple' or not value['has_stripped_fields']

        if any(field.get('visibility', 'restricted') == 'restricted' for field in held):
            return None

        fields = [(field['name'], field['inner']['struct_field']) for field in held]

        return fields if is_whole else None

    def _free_function(self, path: str) -> tuple[str, Method] | None:
        assert path in self.library.named, path

        crate, _ = self.library.named[path]
        held = self.library.item_named(path)
        parts = path.split('::')

        if len(parts) < 3:
            return None

        if not parts[-2][0].islower():
            return None

        if parts[1] not in MODULES:
            return None

        if 'function' not in held['inner']:
            return None

        if any(name == 'self' for name, _ in held['inner']['function']['sig']['inputs']):
            return None

        scope = Scope(bounds={}, crate=crate, item=None, names={})
        function = self.speller.method_of(scope, held)
        output = function.signature.partition('-> ')[2]

        return (parts[1], function) if any(letter in output for letter in LETTERS) else None

    def _functions_of(self, keys: list, scope: Scope) -> list[Method]:
        assert keys is not None
        assert scope.crate in CRATES, scope.crate

        held = [item for item in self.library.items_of(scope.crate, keys) if is_stable(item)]

        return [self.speller.method_of(scope, item) for item in held if 'function' in item['inner']]

    def _indexes_of(self, crate: str, block: dict) -> list[dict[str, Tree]]:
        assert crate in CRATES, crate
        assert block['trait']

        scope = Scope(bounds=bounds_of(block['generics']), crate=crate, item=None, names={})
        found = {name: bound_of(scope, name, ('SliceIndex',)) for name in scope.bounds}
        name, bound = next((pair for pair in found.items() if pair[1]), ('', None))

        if bound is None:
            return [{}]

        wanted = self.library.head_of(crate, arguments_of(bound['args'])[0])
        rows = []

        for path, (owner, implemented) in self.library.blocks_of('SliceIndex'):
            given = arguments_of(implemented['trait']['args'])[0]
            is_named = path in self.library.named
            is_hidden = is_named and not is_stable(self.library.item_named(path))
            is_other = self.library.head_of(owner, given) != wanted

            if is_hidden:
                continue

            if is_other:
                continue

            owned = Scope(bounds={}, crate=owner, item=None, names={})
            lowered = self.speller.lowered(owned, implemented['for'])

            if lowered != UNKNOWN:
                rows.append({name: lowered})

        return rows

    def _iterator_of(self, path: str) -> tuple[str, str, str, str] | None:
        assert path in self.library.impls, path

        if path in FAMILIES:
            return None

        if path not in self.library.named:
            return None

        item = self.library.item_named(path)

        if 'struct' not in item['inner']:
            return None

        if not is_stable(item):
            return None

        traits = [block['trait'] for _, block in self.library.impls[path] if block['trait']]

        if not any(trait['path'].endswith('Iterator') for trait in traits):
            return None

        parameters = item['inner']['struct']['generics']['params']
        formal = [part['name'] for part in parameters if 'type' in part['kind']]

        if any(len(name) != 1 for name in formal):
            return None

        held = self.speller.iterated(path, [Tree('parameter', name) for name in formal])

        if held is None:
            return None

        if not self.library.modules[path]:
            return None

        known = {*formal, 'N'}
        words = words_of(spelled(held))
        spelling = ''.join('?' if word in {*LETTERS} - known else word for word in words)

        return (spelling, self.library.module_of(path), name_last(path), ''.join(formal))

    def _members_print(self) -> None:
        held = [self._family_members(head) for head in FAMILIES]
        constructors = [row for members in held for row in members.constructors]

        print('pub const constructors = [_]Constructor{')

        for family, name, signature in sorted(constructors, key=lambda row: (row[1], *row)):
            row_print({'family': family, 'name': name, 'signature': signature})

        print('};')
        print()
        print('pub const fields = [_]Field{')

        fields = [row for members in held for row in members.fields]

        for family, name, spelling in sorted(fields, key=lambda row: (row[1], *row)):
            row_print({'family': family, 'name': name, 'spelled': spelling})

        print('};')
        print()

    def _number_methods(self, names: tuple[str, ...]) -> list[Method]:
        assert names

        found = collections.defaultdict(dict)

        for name in names:
            for method in self._family_methods(name, parameters=''):
                found[method.name, method.generics][name] = method.signature

        return sorted(Method(*held, merged_of(signatures)) for held, signatures in found.items())

    def _supertraits_of(self, path: str) -> list[str]:
        assert path in TRAITS, path

        bounds = self.library.trait_of(path)['bounds']
        held = [bound['trait_bound']['trait']['path'] for bound in bounds if 'trait_bound' in bound]

        return sorted({name_last(name) for name in held} & {name_last(name) for name in TRAITS})

    def _trait_methods(self, path: str) -> list[Method]:
        assert path in TRAITS, path

        items = self.library.trait_of(path)['items']

        return sorted(set(self._functions_of(items, self._trait_scope(path))))

    def _trait_parameters(self, path: str) -> list[dict]:
        assert path in TRAITS, path

        parameters = self.library.trait_of(path)['generics']['params']

        return [part for part in parameters if 'type' in part['kind']]

    def _trait_path(self, crate: str, block: dict) -> str:
        assert crate in CRATES, crate
        assert block

        return self.library.path_of(crate, block['trait']) if block['trait'] else ''

    def _trait_print(self, path: str, methods: list[Method]) -> None:
        assert path in TRAITS, path
        assert methods is not None

        name = name_last(path)

        print('    .{')

        if self.library.trait_of(path)['is_auto']:
            print('        .is_auto = true,')

        print(f'        .is_prelude = {str(TRAITS[path]).lower()},')

        if methods:
            print(f'        .methods = &trait_{constant_of(name)},')

        print(f'        .module = "{path.split("::")[1]}",')
        print(f'        .name = "{name}",')

        if path in OBJECT_METHODS:
            print(f'        .object_methods = &object_{constant_of(name)},')

        scope = self._trait_scope(path)
        letters = [scope.names[part['name']].name for part in self._trait_parameters(path)]

        if all((letters, methods)):
            print(f'        .parameters = "{"".join(letters)}",')

        names_print('supertraits', self._supertraits_of(path))

        crate, _ = self.library.named[path]
        items = self.library.items_of(crate, self.library.trait_of(path)['items'])
        types = [item['name'] for item in items if 'assoc_type' in item['inner']]

        names_print('types', sorted(types))
        print('    },')

    def _trait_scope(self, path: str) -> Scope:
        assert path in TRAITS, path

        crate, _ = self.library.named[path]
        item = ITEM if path in ITERATORS else None
        names = {'Self': SELF, 'Item': item} if item else {'Self': SELF}

        for part in self._trait_parameters(path):
            used = {held.name for held in names.values()}
            free = next(held for held in LETTERS if held not in used)
            names[part['name']] = Tree('parameter', free if part['name'][1:] else part['name'])

        return Scope(bounds_of(self.library.trait_of(path)['generics']), crate, item, names)

    def _traits_print(self) -> None:
        found = {path: self._trait_methods(path) for path in sorted(TRAITS, key=name_last)}

        for path, methods in found.items():
            if methods:
                methods_print(f'trait_{constant_of(name_last(path))}', methods)

            if path in OBJECT_METHODS:
                methods_print(f'object_{constant_of(name_last(path))}', OBJECT_METHODS[path])

        print('pub const traits = [_]Trait{')

        for path, methods in found.items():
            self._trait_print(path, methods)

        print('};')
        print()

    def table_print(self) -> None:
        stable = [path for path in self.library.named if is_stable(self.library.item_named(path))]
        aliases = [row for path in stable if (row := self._alias_of(path))]
        functions = [row for path in stable if (row := self._free_function(path))]
        paths = [path for path in self.library.impls if '::' in path]
        iterators = [row for path in paths if (row := self._iterator_of(path))]

        print(HEADER)
        print('pub const aliases = [_]Alias{')

        for module, name, letters, held in sorted(aliases, key=lambda row: (row[1], row[0])):
            row = {'module': module, 'name': name, 'parameters': letters, 'spelled': held}
            row_print(row if letters else row | {'parameters': None})

        print('};')
        print()
        print('pub const namesakes = [_][]const u8{')

        for name in self.library.namesakes:
            print(f'    "{name}",')

        print('};')
        print()
        self._members_print()
        self._families_print()
        self._traits_print()
        print('pub const functions = [_]Function{')

        for module, function in sorted(functions):
            row_print({
                'generics': function.generics or None,
                'module': module,
                'name': function.name,
                'signature': function.signature,
            })

        print('};')
        print()
        print('pub const iterators = [_]Iterator{')

        for item, module, name, letters in sorted(iterators, key=lambda row: (row[2], row[1])):
            row_print({'item': item, 'module': module, 'name': name, 'parameters': letters})

        print('};')


def main() -> None:
    assert len(sys.argv) == 1, 'python3 tools/rust_library.py > src/syntax/calls/rust_library.zig'

    with tempfile.TemporaryDirectory() as name:
        folder = pathlib.Path(name)
        crates_document(folder)
        library = Library(folder)

    print(rustc_told('--version'), file=sys.stderr)
    Table(library).table_print()


def arguments_of(held: dict | None) -> list[dict]:
    assert held is None or held is not False

    angled = (held or {}).get('angle_bracketed') or {}

    return [argument['type'] for argument in angled.get('args', []) if 'type' in argument]


def bound_of(scope: Scope, name: str, wanted: tuple[str, ...]) -> dict | None:
    assert scope.crate in CRATES, scope.crate
    assert name
    assert wanted

    for bound in scope.bounds.get(name, []):
        trait = bound.get('trait_bound')

        if trait is None:
            continue

        if name_last(trait['trait']['path']) in wanted:
            return trait['trait']

    return None


def bounds_of(*groups: dict) -> dict:
    assert groups

    bounds = collections.defaultdict(list)

    for generics in groups:
        for parameter in generics['params']:
            held = parameter['kind'].get('type')

            if held:
                bounds[parameter['name']] += held['bounds']

        for predicate in generics['where_predicates']:
            held = predicate.get('bound_predicate') or {'type': {}}

            if 'generic' in held['type']:
                bounds[held['type']['generic']] += held['bounds']

    return bounds


def constant_of(name: str) -> str:
    assert name

    letters = []

    for spelling, joined in (('::', '_'), ('BTree', 'Btree'), ('NumBuffer', 'Numbuffer')):
        name = name.replace(spelling, joined)

    for character in name:
        is_start = character.isupper() and letters[-1:] not in ([], ['_'])
        letters += ['_', character.lower()] if is_start else [character.lower()]

    words = [SPELLINGS.get(word, word) for word in ''.join(letters).split('_')]

    return f'{"_".join(words)}_methods'


def constraint_of(trait: dict, name: str) -> dict | None:
    assert trait
    assert name

    angled = (trait.get('args') or {}).get('angle_bracketed') or {}

    for held in angled.get('constraints', []):
        if held['name'] == name:
            return (held['binding'].get('equality') or {}).get('type')

    return None


def crate_document(
    name: str,
    *,
    folder: pathlib.Path,
    options: list[str],
    source: pathlib.Path,
) -> None:
    assert name in CRATES, name
    assert source.is_file(), f'{source} is missing: rustup component add rust-src'
    assert folder.is_dir(), folder
    assert options is not None

    command = [
        'rustdoc',
        str(source),
        '--crate-name',
        name,
        '--edition',
        '2024',
        '-Z',
        'unstable-options',
        '-Z',
        'force-unstable-if-unmarked',
        '--output-format',
        'json',
        '--cap-lints',
        'allow',
        '-o',
        str(folder),
        *options,
    ]

    environment = {**os.environ, 'RUSTC_BOOTSTRAP': '1', 'STD_ENV_ARCH': 'x86_64'}

    subprocess.run(command, check=True, cwd=folder, env=environment)


def crate_read(file: pathlib.Path) -> dict:
    assert file.is_file(), file

    held = json.loads(file.read_text())

    for item in held['index'].values():
        if isinstance(item['inner'], str):
            item['inner'] = {item['inner']: {}}

    return held


def crates_document(folder: pathlib.Path) -> None:
    assert folder.is_dir(), folder

    sysroot = pathlib.Path(rustc_told('--print', 'sysroot'))
    library = sysroot / 'lib/rustlib/src/rust/library'
    copy = folder / 'alloc/src/lib.rs'

    crate_document('core', folder=folder, options=[], source=library / 'core/src/lib.rs')
    shutil.copytree(library / 'alloc', folder / 'alloc')

    with copy.open('a') as source:
        source.write(SLICE_PAGE)

    crate_document('alloc', folder=folder, options=[], source=copy)

    crate_document(
        'std',
        folder=folder,
        options=dependencies_of(sysroot, folder=folder),
        source=library / 'std/src/lib.rs',
    )


def dependencies_of(sysroot: pathlib.Path, *, folder: pathlib.Path) -> list[str]:
    assert sysroot.is_dir(), sysroot
    assert folder.is_dir(), folder

    inner = f'lib/rustlib/{rustc_told("--print", "host-tuple")}/lib'
    linked = folder / 'sysroot' / inner
    options = ['--cfg', 'backtrace_in_libstd', '--sysroot', str(folder / 'sysroot')]

    linked.mkdir(parents=True)

    for file in sorted((sysroot / inner).iterdir()):
        name = file.stem.removeprefix('lib').rpartition('-')[0]

        if name in ABOVE:
            continue

        (linked / file.name).symlink_to(file)

        if name.startswith('rustc_std_workspace'):
            continue

        if file.suffix == '.rmeta':
            options += ['--extern', f'{name}={linked / file.name}']

    return options


def each_of(held: Tree) -> Tree:
    assert held.kind

    is_iterated = (held.kind, held.name) == ('name', 'Iter')

    return held.parts[0] if is_iterated else Tree('name', 'Each', (held,))


def family_print(row: Row) -> None:
    assert row.name

    print('    .{')

    for field, value in row._asdict().items():
        if field == 'methods':
            print(f'        .methods = &{constant_of(row.name) if value else ".{}"},')
        elif field == 'traits':
            names_print('traits', value)
        elif value:
            print(f'        .{field} = "{value}",')
        else:
            continue

    print('    },')


def field_print(name: str, *, value: str) -> None:
    assert name
    assert value is not None

    head = f'        .{name} = "'
    line = f'{head}{value}",'

    if len(line) <= LINE_COLUMNS_MAX:
        print(line)
        return

    pieces = [[]]

    for word in value.split(' '):
        if len(head) + len(' '.join([*pieces[-1], word])) + len(' " ++') > LINE_COLUMNS_MAX:
            pieces.append([])

        pieces[-1].append(word)

    texts = [' '.join(words) for words in pieces]

    print(f'{head}{texts[0]} " ++')

    for text in texts[1:-1]:
        print(f'            "{text} " ++')

    print(f'            "{texts[-1]}",')


def generics_of(scope: Scope, function: dict, output: Tree) -> str:
    assert scope.crate in CRATES, scope.crate
    assert function
    assert output.kind

    letters = letters_of(output)
    rows = []

    for part in function['generics']['params']:
        kind, value = next(iter(part['kind'].items()))

        if (value if kind == 'type' else {}).get('is_synthetic', kind == 'lifetime'):
            continue

        held = scope.names.get(part['name'], UNKNOWN)
        written = f'{held.name} = {spelled(held.parts[0])}' if held.parts else held.name
        is_letter = held.kind == 'parameter' and held.name in letters
        rows.append(written if is_letter else '?')

    while rows[-1:] == ['?']:
        rows.pop()

    return ' | '.join(rows)


def is_generic(parts: list[dict]) -> bool:
    assert parts is not None

    return all('generic' in part for part in parts)


def is_relaxed(scope: Scope, name: str) -> bool:
    assert scope.crate in CRATES, scope.crate
    assert name

    bounds = [bound.get('trait_bound') or {} for bound in scope.bounds.get(name, [])]

    return any(bound.get('modifier') == 'maybe' for bound in bounds)


def is_stable(item: dict) -> bool:
    assert item

    level = (item.get('stability') or {'level': 'stable'})['level']

    return 'stable' in level if isinstance(level, dict) else level == 'stable'


def item_bound_of(scope: Scope, name: str, wanted: tuple[str, ...]) -> dict | None:
    assert scope.crate in CRATES, scope.crate
    assert name
    assert wanted

    bound = bound_of(scope, name, wanted)

    return constraint_of(bound, 'Item') if bound else None


def iterator_over(item: Tree) -> Tree:
    assert item.kind

    return Tree('name', 'Iter', (item,))


def letters_of(held: Tree) -> set[str]:
    assert held.kind

    return {part.name for part in trees_of(held) if part.kind == 'parameter'}


def matched(pattern: dict, held: Tree) -> dict:
    assert pattern
    assert held.kind

    names = {}
    stack = [(pattern, held)]

    while stack:
        form, tree = stack.pop()
        kind, value = next(iter(form.items()))

        if kind == 'generic':
            names[value] = tree
        elif kind == 'borrowed_ref':
            wanted = 'exclusive' if value['is_mutable'] else 'reference'
            inner = tree.parts[0] if tree.kind == wanted else Tree('name', 'Target', (tree,))
            stack.append((value['type'], inner))
        else:
            stack += reversed(pairs_of(kind, value, tree))

    return names


def merged_of(signatures: dict[str, str]) -> str:
    assert signatures

    first, *others = [(name, words_of(held)) for name, held in signatures.items()]
    words = first[1]

    for name, other in others:
        assert len(other) == len(words), f'{words} and {other} differ in more than names'

        words = [
            held if part in ({held, 'Self'} if held == name else {held}) else '?'
            for held, part in zip(words, other, strict=True)
        ]

    return ''.join(words)


def methods_print(name: str, rows: list[Method]) -> None:
    assert name
    assert rows, f'{name} has no methods'

    print(f'const {name} = [_]Method{{')

    for method in rows:
        row_print({
            'generics': method.generics or None,
            'name': method.name,
            'signature': method.signature,
        })

    print('};')
    print()


def name_collected(scope: Scope, name: str, held: Tree) -> Tree:
    assert name in scope.names, name
    assert held.kind

    collected = Tree('name', 'Collect', (held,))
    scope.names[name] = scope.names[name]._replace(parts=(collected,))

    return scope.names[name]


def name_iterated(scope: Scope, name: str, item: Tree) -> Tree:
    assert scope.crate in CRATES, scope.crate
    assert name
    assert item.kind

    scope.names[name] = iterator_over(item)

    return scope.names[name]


def name_last(path: str) -> str:
    assert path is not None

    return path.rpartition('::')[2]


def names_add(scope: Scope) -> None:
    assert scope.crate in CRATES, scope.crate

    for name, held in list(scope.names.items()):
        closure = bound_of(scope, name, CLOSURES) if held.kind == 'closure' else None

        if closure:
            output = closure['args']['parenthesized']['output']
            found = matched(output, held.parts[-1]) if output else {}
            scope.names.update({**found, **scope.names})

        item = item_bound_of(scope, name, ITERATING)

        if item:
            scope.names.update({**matched(item, each_of(held)), **scope.names})


def names_of(parts: list[dict], parameters: str) -> dict[str, Tree]:
    assert is_generic(parts)
    assert parameters is not None

    pairs = zip(parts, parameters, strict=True)

    return {part['generic']: Tree('parameter', letter) for part, letter in pairs}


def names_print(field: str, names: list[str]) -> None:
    assert field
    assert names is not None

    if not names:
        return

    held = ', '.join(f'"{name}"' for name in names)
    space = ' ' if len(names) > 1 else ''
    line = f'        .{field} = &.{{{space}{held}{space}}},'

    if len(line) <= LINE_COLUMNS_MAX:
        print(line)
        return

    print(f'        .{field} = &.{{')

    for name in names:
        print(f'            "{name}",')

    print('        },')


def pairs_of(kind: str, value: dict | list | str, tree: Tree) -> list[tuple[dict, Tree]]:
    assert kind
    assert value is not None
    assert tree.kind

    if (kind, tree.kind) == ('tuple', 'tuple'):
        parts = value
    elif (kind, tree.kind) == ('resolved_path', 'name'):
        parts = arguments_of(value['args']) if name_last(value['path']) == tree.name else []
    else:
        parts = []

    return list(zip(parts, tree.parts, strict=True)) if len(parts) == len(tree.parts) else []


def parameters_of(held: dict, parameters: str) -> list[dict]:
    assert held
    assert parameters is not None

    kind, value = next(iter(held.items()))

    match kind:
        case 'array' | 'raw_pointer':
            return [value['type']]
        case 'resolved_path':
            return arguments_of(value['args'])[:len(parameters)]
        case 'slice':
            return [value]
        case _:
            return []


def parts_of(scope: Scope, parts: list) -> tuple[tuple[Scope, dict | str], ...]:
    assert scope.crate in CRATES, scope.crate
    assert parts is not None

    return tuple((scope, part) for part in parts)


def receiver_of(scope: Scope, itself: Tree) -> str:
    assert scope.crate in CRATES, scope.crate
    assert itself.kind

    forms = {
        SELF: 'self',
        Tree('exclusive', '', (SELF,)): '&mut self',
        Tree('reference', '', (SELF,)): '&self',
    }

    is_plain = scope.names.get('Self') == SELF

    return (forms if is_plain else {}).get(itself, f'self: {spelled(itself)}')


def row_print(values: dict[str, str | None]) -> None:
    assert values

    held = {name: value for name, value in values.items() if value is not None}
    line = f'    .{{ {", ".join(f'.{name} = "{value}"' for name, value in held.items())} }},'

    if len(line) <= LINE_COLUMNS_MAX:
        print(line)
        return

    print('    .{')

    for name, value in held.items():
        field_print(name, value=value)

    print('    },')


def rustc_told(*arguments: str) -> str:
    assert arguments

    held = subprocess.run(('rustc', *arguments), capture_output=True, check=True, text=True)

    return held.stdout.strip()


def slot_over(index: Tree, itself: Tree) -> Tree:
    assert index.kind
    assert itself.kind

    return Tree('name', 'Slot', (index, itself))


def spelled(held: Tree) -> str:
    assert held.kind

    texts = {}

    for part in reversed(trees_of(held)):
        texts[part] = spelling_of(part, [texts[inner] for inner in part.parts])

    return texts[held]


def spelling_of(held: Tree, parts: list[str]) -> str:
    assert held.kind
    assert len(parts) == len(held.parts)

    first, *_ = (*parts, '')
    joined = ', '.join(parts)

    match held.kind:
        case 'array':
            return f'[{first}; N]'
        case 'closure':
            suffix = '' if parts[-1] == '()' else f' {parts[-1]}'
            return f'fn({", ".join(parts[:-1])}){suffix}'
        case 'exclusive':
            return f'&mut {first}'
        case 'name':
            return f'{held.name}<{joined}>' if parts else held.name
        case 'never':
            return '!'
        case 'parameter' | 'primitive':
            return held.name
        case 'pointer':
            return f'*{first}'
        case 'reference':
            return f'&{first}'
        case 'slice':
            return f'[{first}]'
        case 'tuple':
            return f'({joined})'
        case 'unknown':
            return '?'
        case 'writable':
            return f'*mut {first}'
        case _:
            message = f'no spelling for a type of the kind {held.kind}'
            raise ValueError(message)


def tree_only(held: Tree) -> Tree:
    assert held.kind

    return held


def tree_over(kind: str, *parts: Tree) -> Tree:
    assert kind
    assert all(part.kind for part in parts)

    return Tree(kind, '', parts)


def trees_of(held: Tree) -> list[Tree]:
    assert held.kind

    found = [held]

    for part in found:
        assert len(found) <= STEP_COUNT_MAX

        found += part.parts

    return found


def words_of(text: str) -> list[str]:
    assert text is not None

    words = []

    for character in text:
        last = words[-1] if words else ' '
        is_same = character.isalnum() and last[-1].isalnum()
        words[len(words) - is_same:] = [f'{last if is_same else ""}{character}']

    return words


if __name__ == '__main__':
    main()
