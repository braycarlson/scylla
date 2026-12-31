const std = @import("std");
const assert = std.debug.assert;
const Fixture = @import("parity_test.zig").Fixture;
const PythonVersion = @import("stdlib.zig").PythonVersion;

const Case = struct {
    first: PythonVersion,
    last: PythonVersion,
    message: []const u8,
    offset: u32,
    source: []const u8,
};

const cases = [_]Case{
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 1-2: invalid " ++
            "continuation byte",
        .offset = 10,
        .source = "\"\"\na\xe4\xb8\xe4\xb8\xad\xc0\x80\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 1-2: invalid " ++
            "continuation byte",
        .offset = 9,
        .source = "\"\"\na\xe4\xb8\xe4\xb8\xad\xc0\x80\n",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "unterminated triple-quoted string literal (detected at line 2)",
        .offset = 0,
        .source = "\"\"\"\n\xb1",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "unterminated triple-quoted string literal (detected at line 2)",
        .offset = 0,
        .source = "\"\"\"\n\xb1\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 9,
        .source = "\"\"\"\r\n\xb1\"\"\"\r\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 0,
        .source = "\"\"\"\r\n\xb1\"\"\"\r\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 8,
        .source = "\"\"\"\r\xb1\"\"\"\r",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 0,
        .source = "\"\"\"\r\xb1\"\"\"\r",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 0: " ++
            "invalid start byte",
        .offset = 4,
        .source = "\"\xc0\x80\"\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 0: " ++
            "invalid start byte",
        .offset = 2,
        .source = "\"\xc0\x80\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 0: " ++
            "invalid start byte",
        .offset = 0,
        .source = "\"\xc0\x80\"\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "invalid continuation byte",
        .offset = 4,
        .source = "\"\xe9 \"\r\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "invalid continuation byte",
        .offset = 2,
        .source = "\"\xe9 \"\r\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "invalid continuation byte",
        .offset = 0,
        .source = "\"\xe9 \"\r\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 3,
        .source = "\"\xe9\"\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 1,
        .source = "\"\xe9\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 0,
        .source = "\"\xe9\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 28,
        .source = "# coding: utf-8\nf(\"\xc3\xa9\xc3\xa9\", 1 2, 3, 4)\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "invalid syntax. Perhaps you forgot a comma?",
        .offset = 26,
        .source = "# coding: utf-8\nf(\"\xc3\xa9\xc3\xa9\", 1 2, 3, 4)\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 6,
        .source = "'a\\\n\xb1'\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 0,
        .source = "'a\\\n\xb1'\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 5,
        .source = "'\x80\xf5' )\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 0: " ++
            "invalid continuation byte",
        .offset = 9,
        .source = "'\xed\xb3\x9c\xe4\xb8\xad' +)",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 10,
        .source = "'\xed\xb3\x9c\xe4\xb8\xad' +)",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 12,
        .source = "1\nf('\xb1\xb2\\n'\r\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 3,
        .source = "1\nf('\xb1\xb2\\n'\r\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 4,
        .source = "1\nf('\xb1\xb2\\n'\r\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 1-2: " ++
            "unexpected end of data",
        .offset = 8,
        .source = "1\nx = a\xe4\xb8\r\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 1-2: " ++
            "unexpected end of data",
        .offset = 7,
        .source = "1\nx = a\xe4\xb8\r\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 2,
        .source = "1 '\xf5\xf5\\n\xb1\xb2'\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 0: " ++
            "invalid start byte",
        .offset = 10,
        .source = "1 '\xf5\xf5\\n\xb1\xb2'\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 0: " ++
            "invalid start byte",
        .offset = 6,
        .source = "1 '\xf5\xf5\\n\xb1\xb2'\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 0: " ++
            "invalid start byte",
        .offset = 2,
        .source = "1 '\xf5\xf5\\n\xb1\xb2'\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 1: " ++
            "invalid continuation byte",
        .offset = 4,
        .source = "A\xed\xb3\x9cB\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 1: " ++
            "invalid continuation byte",
        .offset = 2,
        .source = "A\xed\xb3\x9cB\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 3: " ++
            "invalid start byte",
        .offset = 3,
        .source = "abc\x80)\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 2: " ++
            "invalid continuation byte",
        .offset = 10,
        .source = "az9\nf(x_\xed\xb3\x9c\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 2: " ++
            "invalid continuation byte",
        .offset = 8,
        .source = "az9\nf(x_\xed\xb3\x9c\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 1: " ++
            "invalid start byte",
        .offset = 3,
        .source = "a\xc0\x80a\ndef 1\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 1: " ++
            "invalid start byte",
        .offset = 1,
        .source = "a\xc0\x80a\ndef 1\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 1: " ++
            "invalid continuation byte",
        .offset = 4,
        .source = "a\xe9\xe9\xc3\xa9",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 1: " ++
            "invalid continuation byte",
        .offset = 2,
        .source = "a\xe9\xe9\xc3\xa9",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 1: " ++
            "invalid start byte",
        .offset = 1,
        .source = "a\xf5 # \r\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 1: " ++
            "invalid start byte",
        .offset = 1,
        .source = "a\xf5)\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 6,
        .source = "b\"\xc0\x80\" if)\n",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 8,
        .source = "b\"\xc0\x80\" if)\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 10,
        .source = "b\"\xc0\x80\xf0\x9f\x98\xe4\xb8\"\r\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 10,
        .source = "b\"\xc0\x80\xf0\x9f\x98\xe4\xb8\"\r\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 0,
        .source = "b\"\xc0\x80\xf0\x9f\x98\xe4\xb8\"\r\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 4,
        .source = "b\"\xe9\"\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 4,
        .source = "b\"\xe9\"\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 0,
        .source = "b\"\xe9\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 9,
        .source = "b'''\n\xb1'''\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 9,
        .source = "b'''\n\xb1'''\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 0,
        .source = "b'''\n\xb1'''\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 4,
        .source = "def \"\xe9a\")",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 8,
        .source = "def \"\xe9a\")",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "invalid syntax",
        .offset = 4,
        .source = "def b\"\xc0\x80\"",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 4: " ++
            "unexpected end of data",
        .offset = 8,
        .source = "def def_\xe9\r\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "invalid syntax",
        .offset = 4,
        .source = "def u'\xe9'\n1\r\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "expression cannot contain assignment, perhaps you meant \"==\"?",
        .offset = 2,
        .source = "f(\"\" =  # \xe9\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 0: " ++
            "invalid start byte",
        .offset = 10,
        .source = "f(\"bc\\n\xf5a\"\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(\"bc\\n\xf5a\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 0: " ++
            "invalid start byte",
        .offset = 2,
        .source = "f(\"bc\\n\xf5a\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 12,
        .source = "f(\"\xc3\xa9\xc3\xa9\", 1 2, 3, 4)\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "invalid syntax. Perhaps you forgot a comma?",
        .offset = 10,
        .source = "f(\"\xc3\xa9\xc3\xa9\", 1 2, 3, 4)\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 0: " ++
            "invalid start byte",
        .offset = 11,
        .source = "f('\xff\xe4\xb8bc\xb1\xb2'",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f('\xff\xe4\xb8bc\xb1\xb2'",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 0: " ++
            "invalid start byte",
        .offset = 2,
        .source = "f('\xff\xe4\xb8bc\xb1\xb2'",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "unexpected EOF while parsing",
        .offset = 10,
        .source = "f(1 # \xe4\xb8\r\n",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(1 # \xe4\xb8\r\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 4,
        .source = "f(1 b'\x80z9')\n",
    },
    .{
        .first = .py310,
        .last = .py310,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 10,
        .source = "f(1 b'\x80z9')\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 4,
        .source = "f(1 b'\x80z9')\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "unexpected EOF while parsing",
        .offset = 9,
        .source = "f(b\"\" # \xf5\n",
    },
    .{
        .first = .py310,
        .last = .py313,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(b\"\" # \xf5\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 7,
        .source = "f(b'\xffa'\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(b'\xffa'\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 2,
        .source = "f(b'\xffa'\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 1: " ++
            "invalid start byte",
        .offset = 10,
        .source = "f(r\" \xc0\x80bc\"\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(r\" \xc0\x80bc\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 1: " ++
            "invalid start byte",
        .offset = 2,
        .source = "f(r\" \xc0\x80bc\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 2: " ++
            "invalid continuation byte",
        .offset = 11,
        .source = "f(r'\xc3\xa9\xe9\xed\xb3\x9c'\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(r'\xc3\xa9\xe9\xed\xb3\x9c'\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 2: " ++
            "invalid continuation byte",
        .offset = 2,
        .source = "f(r'\xc3\xa9\xe9\xed\xb3\x9c'\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: invalid " ++
            "continuation byte",
        .offset = 10,
        .source = "f(r'\xe4\xb8a\xb1\xb2'",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 1,
        .source = "f(r'\xe4\xb8a\xb1\xb2'",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: invalid " ++
            "continuation byte",
        .offset = 2,
        .source = "f(r'\xe4\xb8a\xb1\xb2'",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 2: " ++
            "invalid start byte",
        .offset = 4,
        .source = "f(x_\xff\nf(b''\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 6,
        .source = "r'\xc0\x80a')\r\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 1,
        .source = "t'''\n\xb1'''\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 9,
        .source = "t'''\n\xb1'''\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 1: " ++
            "invalid start byte",
        .offset = 1,
        .source = "t'''\n\xb1'''\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 7,
        .source = "x = \"\xb1\"\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 5,
        .source = "x = \"\xb1\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 4,
        .source = "x = \"\xb1\"\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "unmatched ')'",
        .offset = 11,
        .source = "x = \"\xc3\xa9\" + ) + 1 + 2\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "invalid syntax",
        .offset = 16,
        .source = "x = \"\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e\" y z w v\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 7,
        .source = "x = \"\xf2\"\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 5,
        .source = "x = \"\xf2\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 4,
        .source = "x = \"\xf2\"\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xa4 in position 0: " ++
            "invalid start byte",
        .offset = 8,
        .source = "x = '\xa4\xe1'\n",
    },
    .{
        .first = .py311,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xa4 in position 0: " ++
            "invalid start byte",
        .offset = 6,
        .source = "x = '\xa4\xe1'\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xa4 in position 0: " ++
            "invalid start byte",
        .offset = 4,
        .source = "x = '\xa4\xe1'\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 9,
        .source = "x = (\"\xf2\"\n)\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 5,
        .source = "x = (\"\xf2\"\n)\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: " ++
            "unexpected end of data",
        .offset = 7,
        .source = "x = 1\n\xe0\xa0\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: " ++
            "unexpected end of data",
        .offset = 6,
        .source = "x = 1\n\xe0\xa0\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "invalid syntax",
        .offset = 6,
        .source = "x = 1 2\n# \xff\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 2: " ++
            "invalid start byte",
        .offset = 6,
        .source = "x = x_\x80\r\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "invalid syntax",
        .offset = 8,
        .source = "x = \xe4\xb8\xad b\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 2: " ++
            "invalid start byte",
        .offset = 2,
        .source = "x_\x80)\n1\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 2: " ++
            "invalid start byte",
        .offset = 8,
        .source = "x_\xc0\x80\xf0\x9f\x98\xe4\xb8\r\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 2: " ++
            "invalid start byte",
        .offset = 4,
        .source = "x_\xc0\x80\xf0\x9f\x98\xe4\xb8\r\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 2: " ++
            "invalid continuation byte",
        .offset = 8,
        .source = "x_\xed\xb3\x9c\xf0\x9f\x98\x80)\r\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xed in position 2: " ++
            "invalid continuation byte",
        .offset = 4,
        .source = "x_\xed\xb3\x9c\xf0\x9f\x98\x80)\r\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 2: " ++
            "invalid start byte",
        .offset = 2,
        .source = "x_\xf5\nb\"\"\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 2: " ++
            "invalid start byte",
        .offset = 2,
        .source = "x_\xff)\ndef 1\r\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 10,
        .source = "y = (r\"\xb1\xb2\"\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 4,
        .source = "y = (r\"\xb1\xb2\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 5,
        .source = "y = (r\"\xb1\xb2\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 9,
        .source = "y = (r\"\xe9\"",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 4,
        .source = "y = (r\"\xe9\"",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 5,
        .source = "y = (r\"\xe9\"",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc3 in position 0: " ++
            "unexpected end of data",
        .offset = 0,
        .source = "\xc3\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "invalid syntax",
        .offset = 7,
        .source = "\xc3\xa9 = 1 2 3 4 5\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: " ++
            "unexpected end of data",
        .offset = 1,
        .source = "\xe0\xa0\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: " ++
            "unexpected end of data",
        .offset = 0,
        .source = "\xe0\xa0\n",
    },
    .{
        .first = .py39,
        .last = .py310,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: invalid " ++
            "continuation byte",
        .offset = 4,
        .source = "\xe0\xa0\xe0\xa0x\n",
    },
    .{
        .first = .py311,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 0-1: invalid " ++
            "continuation byte",
        .offset = 2,
        .source = "\xe0\xa0\xe0\xa0x\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "invalid syntax",
        .offset = 12,
        .source = "\xe4\xb8\xad\xe4\xb8\xad = (a b, c, d, e)\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "invalid syntax. Perhaps you forgot a comma?",
        .offset = 10,
        .source = "\xe4\xb8\xad\xe4\xb8\xad = (a b, c, d, e)\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "unmatched ')'",
        .offset = 8,
        .source = "\xef\xbb\xbf'\xed\xb3\x9c')\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 2-3: " ++
            "unexpected end of data",
        .offset = 5,
        .source = "\xef\xbb\xbfaa\xe4\xb8\n1",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 2-3: " ++
            "unexpected end of data",
        .offset = 4,
        .source = "\xef\xbb\xbfaa\xe4\xb8\n1",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode bytes in position 2-3: " ++
            "unexpected end of data",
        .offset = 5,
        .source = "\xef\xbb\xbfaa\xe4\xb8\n1",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 2: " ++
            "invalid start byte",
        .offset = 9,
        .source = "\xef\xbb\xbfdef x_\xc0\x80\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 2: " ++
            "invalid start byte",
        .offset = 8,
        .source = "\xef\xbb\xbfdef x_\xc0\x80\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xc0 in position 2: " ++
            "invalid start byte",
        .offset = 9,
        .source = "\xef\xbb\xbfdef x_\xc0\x80\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 4: " ++
            "invalid start byte",
        .offset = 7,
        .source = "\xef\xbb\xbfdef_\xf5\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 4: " ++
            "invalid start byte",
        .offset = 5,
        .source = "\xef\xbb\xbfdef_\xf5\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf5 in position 4: " ++
            "invalid start byte",
        .offset = 7,
        .source = "\xef\xbb\xbfdef_\xf5\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 7,
        .source = "\xef\xbb\xbff(\"\xb1\xb2\"\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 3,
        .source = "\xef\xbb\xbff(\"\xb1\xb2\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb1 in position 0: " ++
            "invalid start byte",
        .offset = 5,
        .source = "\xef\xbb\xbff(\"\xb1\xb2\"\n",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "bytes can only contain ASCII literal characters.",
        .offset = 10,
        .source = "\xef\xbb\xbff(b\" \xffz9\"",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "'(' was never closed",
        .offset = 3,
        .source = "\xef\xbb\xbff(b\" \xffz9\"",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "bytes can only contain ASCII literal characters",
        .offset = 5,
        .source = "\xef\xbb\xbff(b\" \xffz9\"",
    },
    .{
        .first = .py39,
        .last = .py39,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 2: " ++
            "invalid start byte",
        .offset = 7,
        .source = "\xef\xbb\xbff(x_\x80\n",
    },
    .{
        .first = .py310,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 2: " ++
            "invalid start byte",
        .offset = 5,
        .source = "\xef\xbb\xbff(x_\x80\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0x80 in position 2: " ++
            "invalid start byte",
        .offset = 7,
        .source = "\xef\xbb\xbff(x_\x80\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb2 in position 4: " ++
            "invalid start byte",
        .offset = 9,
        .source = "\xef\xbb\xbfr'\xf0\x9f\x98\xb1\xb2'",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xb2 in position 4: " ++
            "invalid start byte",
        .offset = 3,
        .source = "\xef\xbb\xbfr'\xf0\x9f\x98\xb1\xb2'",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 8,
        .source = "\xef\xbb\xbfx = \"\xe9\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xe9 in position 0: " ++
            "unexpected end of data",
        .offset = 7,
        .source = "\xef\xbb\xbfx = \"\xe9\"\n",
    },
    .{
        .first = .py39,
        .last = .py311,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 8,
        .source = "\xef\xbb\xbfx = \"\xf2\"\n",
    },
    .{
        .first = .py312,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xf2 in position 0: " ++
            "unexpected end of data",
        .offset = 7,
        .source = "\xef\xbb\xbfx = \"\xf2\"\n",
    },
    .{
        .first = .py39,
        .last = .py313,
        .message = "(unicode error) 'utf-8' codec can't decode byte 0xff in position 0: " ++
            "invalid start byte",
        .offset = 0,
        .source = "\xff\n",
    },
};

const cases_declared = [_]Case{
    .{
        .first = .py39,
        .last = .py315,
        .message = "'ascii' codec can't decode byte 0xc3 in position 21: ordinal not in range(128)",
        .offset = 21,
        .source = "# coding: ascii\nx = \"\xc3\xa9\"\n",
    },
    .{
        .first = .py39,
        .last = .py315,
        .message = "'ascii' codec can't decode byte 0xe9 in position 21: ordinal not in range(128)",
        .offset = 22,
        .source = "# coding: ascii\r\nx = \"\xe9\"\n",
    },
    .{
        .first = .py39,
        .last = .py315,
        .message = "'utf-8' codec can't decode byte 0xe9 in position 20: invalid continuation byte",
        .offset = 20,
        .source = "# coding: utf8\nx = \"\xe9\" +\n",
    },
    .{
        .first = .py39,
        .last = .py315,
        .message = "'utf-8' codec can't decode bytes in position 20-21: invalid continuation byte",
        .offset = 20,
        .source = "# coding: utf8\nx = \"\xe4\xb8",
    },
};

test "an undecodable byte is reported where cpython 3.9 through 3.13 reports it" {
    try cases_expect(&cases);
}

test "a byte the declared encoding cannot decode is reported as cpython reports it" {
    try cases_expect(&cases_declared);
}

fn cases_expect(list: []const Case) !void {
    assert(list.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    for (list) |*case| {
        assert(case.last.at_least(case.first));

        for ([_]PythonVersion{ case.first, case.last }) |version| {
            errdefer std.debug.print("{t} {f}\n", .{ version, std.zig.fmtString(case.source) });

            const found = try fixture.reconciled_offset(case.source, version);

            try std.testing.expectEqual(case.offset, found.offset);

            var storage: [256]u8 = undefined;
            var out: std.Io.Writer = .fixed(&storage);

            try fixture.parser.confirmation.fault.?.write(case.source, &out);
            try std.testing.expectEqualStrings(case.message, out.buffered());
        }
    }
}
