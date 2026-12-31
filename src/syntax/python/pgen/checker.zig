const std = @import("std");
const assert = std.debug.assert;
const cpython = @import("../cpython.zig");
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const convert = @import("convert.zig");
const fault_module = cpython.fault;
const machine = cpython.machine;
const parser_module = @import("parser.zig");
const raise = cpython.raise;
const strings = @import("strings.zig");
const token_module = cpython.token;
const tokenizer_module = cpython.tokenizer;
const tree_module = @import("tree.zig");
const utf8 = cpython.utf8;
const Fault = fault_module.Fault;
const Node = tree_module.Node;
const Outcome = machine.Outcome;
const Parser = parser_module.Parser;
const Request = machine.Request;
const Rule = @import("grammar.zig").Rule;
const Tasks = @import("tasks.zig").Tasks;
const Token = token_module.Token;
const TokenKind = token_module.TokenKind;
const Tokenizer = tokenizer_module.Tokenizer;
const Tree = tree_module.Tree;
const Window = tokenizer_module.Window;

pub const Checker = struct {
    fault: ?Fault,
    field: Reader,
    is_exhausted: bool,
    jobs: strings.Jobs,
    program: Reader,
    source: []const u8,
    tasks: Tasks,
    tree: Tree,

    pub fn check(checker: *Checker, request: *const Request) Outcome {
        assert(!request.version.at_least(.py39));
        assert(request.start == 0);

        const has_bom = std.mem.startsWith(u8, request.source, fault_module.bom);
        const start: u32 = if (has_bom) fault_module.bom.len else 0;

        checker.fault = null;
        checker.is_exhausted = false;
        checker.source = request.source;
        checker.tree.reset();

        checker.program.reset(request.source, .file_input, .{
            .end = @intCast(request.source.len),
            .start = start,
        });

        const steps_max = @as(u64, request.source.len + 2) * 4;

        for (0..steps_max) |_| {
            const progress = checker.program.step(&checker.tree);

            switch (progress) {
                .accepted, .running => checker.statement_convert(),
                .exhausted => unreachable,
                .fault => |fault| return .{ .fault = fault },
            }

            if (progress == .accepted) return checker.outcome();
        }

        unreachable;
    }

    pub fn fail(checker: *Checker, index: u32, message: raise.Message) void {
        assert(index < checker.tree.count);
        assert(checker.fault == null);
        assert(message.format.len > 0);

        const node = checker.tree.at(index);

        assert(node.column >= -1);

        checker.fault = .{
            .characters = message.characters,
            .column = @intCast(node.column + 1),
            .counts_bytes = true,
            .end = node.end,
            .format = message.format,
            .line = node.line,
            .name = message.name,
            .numbers = message.numbers,
            .version = version,
        };
    }

    pub fn field_parse(checker: *Checker, window: Window) u32 {
        assert(checker.fault == null);
        assert(window.is_field);

        const first = checker.tree.count;

        checker.field.reset(checker.source, .eval_input, window);

        for (0..@as(u64, window.end - window.start + 2) * 4) |_| {
            switch (checker.field.step(&checker.tree)) {
                .accepted => {
                    assert(checker.tree.count > first);

                    return checker.field.parser.entries[0].first;
                },
                .exhausted => {
                    checker.is_exhausted = true;

                    return 0;
                },
                .fault => |fault| {
                    checker.fault = fault;

                    return 0;
                },
                .running => {},
            }
        }

        unreachable;
    }

    pub fn text_of(checker: *const Checker, index: u32) []const u8 {
        assert(index < checker.tree.count);

        const node = checker.tree.at(index);

        assert(node.end <= checker.source.len);

        return checker.source[node.start..node.end];
    }

    fn outcome(checker: *const Checker) Outcome {
        if (checker.is_exhausted) return .exhausted;

        return if (checker.fault) |fault| .{ .fault = fault } else .accepted;
    }

    fn statement_convert(checker: *Checker) void {
        const parser = &checker.program.parser;
        const is_lost = parser.is_full and parser.depth == 1;
        const statement = parser.statement_take();

        if (is_lost) {
            parser.is_full = false;
            checker.is_exhausted = checker.is_exhausted or checker.fault == null;
            checker.tree.reset();
        }

        if (statement == 0) return;

        const is_open = checker.fault == null and !checker.is_exhausted;
        if (is_open) convert.run(checker, statement);

        checker.tree.reset();
    }
};

const Reader = struct {
    held: ?Node,
    is_started: bool,
    parser: Parser,
    tokenizer: Tokenizer,

    fn reset(reader: *Reader, source: []const u8, rule: Rule, window: Window) void {
        assert(window.start <= window.end);
        assert(window.end <= source.len);

        reader.held = null;
        reader.is_started = false;
        reader.parser.begin(rule);

        reader.tokenizer.reset(&.{
            .line = 0,
            .source = source,
            .version = version,
            .window = window,
        });
    }

    fn grammar_fault(
        reader: *const Reader,
        leaf: *const Node,
        options: struct { expected: ?TokenKind },
    ) Fault {
        const tokenizer = &reader.tokenizer;
        var category: fault_module.Category = .indentation;

        const format = if (tokenizer.done == .ended)
            format_ended
        else if (options.expected == .indent)
            "expected an indented block"
        else switch (leaf.kind) {
            .dedent => "unexpected unindent",
            .indent => "unexpected indent",
            else => "invalid syntax",
        };

        const is_ended = format.ptr == format_ended.ptr;
        const is_plain = is_ended or std.mem.eql(u8, format, "invalid syntax");
        if (is_plain) category = .syntax;

        const size = if (leaf.column >= 0)
            @as(u32, @intCast(leaf.column + 1))
        else
            tokenizer.size_between(.{ .end = tokenizer.cursor, .start = tokenizer.buffer_start });

        return .{
            .category = category,
            .column = reader.characters_of(size),
            .end = leaf.end,
            .format = format,
            .line = tokenizer.line,
            .version = version,
        };
    }

    fn characters_of(reader: *const Reader, size: u32) u32 {
        assert(size <= reader.tokenizer.source.len + 1);

        const tokenizer = &reader.tokenizer;
        const start = @min(tokenizer.buffer_start, tokenizer.window.end);
        const end = @min(tokenizer.line_end, tokenizer.window.end);
        const text = tokenizer.source[start..end];
        var characters: u32 = 0;
        var offset: u32 = 0;
        var remaining = size;

        for (0..text.len) |_| {
            const is_done = offset >= text.len or remaining == 0;
            if (is_done) break;

            const rest = text[offset..];
            const width = utf8.width_of(rest);

            characters += 1;
            offset += width + @intFromBool(std.mem.startsWith(u8, rest, "\r\n"));
            remaining -|= width;
        }

        assert(characters + remaining <= size);

        return characters + remaining;
    }

    fn leaf_of(reader: *Reader, token: *const Token) Node {
        assert(token.kind != .failed);

        const is_line_end = token.kind == .end_marker and reader.is_started;
        var kind = token.kind;

        if (kind == .name) kind = .of_name(reader.tokenizer.source[token.start..token.end]);
        if (kind == .keyword_peg_parser) kind = .name;
        if (is_line_end) kind = .newline;

        reader.is_started = !is_line_end;

        return .{
            .column = token.column,
            .end = token.end,
            .kind = kind,
            .line = token.line,
            .start = token.start,
        };
    }

    fn step(reader: *Reader, tree: *Tree) Progress {
        var leaf = reader.held orelse token: {
            const token = reader.tokenizer.next();

            if (token.kind == .failed) return .{ .fault = reader.token_fault() };

            break :token reader.leaf_of(&token);
        };

        reader.held = null;

        const text = reader.tokenizer.source[leaf.start..leaf.end];
        const is_diamond = leaf.kind == .not_equal and text[0] == '<';
        const is_unknown = leaf.kind == .operator or is_diamond;

        if (is_diamond) leaf.column = token_module.Token.column_none;
        if (is_unknown) return .{ .fault = reader.grammar_fault(&leaf, .{ .expected = null }) };

        const parser = &reader.parser;

        switch (parser.push(tree, &leaf)) {
            .accepted => return .accepted,
            .refused => return .{ .fault = reader.grammar_fault(&leaf, .{
                .expected = parser.expected,
            }) },
            .retry => reader.held = leaf,
            .running => {
                const is_lost = parser.is_full and parser.entries[0].rule == .eval_input;
                if (is_lost) return .exhausted;
            },
            .too_deep => return .{ .fault = fault_memory },
        }

        return .running;
    }

    fn token_fault(reader: *const Reader) Fault {
        const tokenizer = &reader.tokenizer;

        assert(tokenizer.done != .ready);

        if (tokenizer.fault) |fault| {
            var held = fault;

            held.version = version;

            return held;
        }

        const category: fault_module.Category = switch (tokenizer.done) {
            .dedent, .too_deep => .indentation,
            .tab_space => .tab,
            else => .syntax,
        };

        const size = tokenizer.size_between(.{
            .end = tokenizer.cursor,
            .start = tokenizer.buffer_start,
        });

        return .{
            .category = category,
            .column = reader.characters_of(size),
            .end = @min(tokenizer.cursor, tokenizer.window.end),
            .format = switch (tokenizer.done) {
                .continuation_text => "unexpected character after line continuation character",
                .dedent => "unindent does not match any outer indentation level",
                .ended => format_ended,
                .failed, .ready => "invalid token",
                .string_end_file => "EOF while scanning triple-quoted string literal",
                .string_end_line => "EOL while scanning string literal",
                .tab_space => "inconsistent use of tabs and spaces in indentation",
                .too_deep => "too many levels of indentation",
                .undecodable => "invalid character in identifier",
            },
            .line = tokenizer.line,
            .version = version,
        };
    }
};

const Progress = union(enum) {
    accepted,
    exhausted,
    fault: Fault,
    running,
};

const format_ended = "unexpected EOF while parsing";
const version: PythonVersion = .py38;

const fault_memory: Fault = .{
    .category = .memory,
    .column = 0,
    .end = 0,
    .format = "s_push: parser stack overflow",
    .line = 0,
};
