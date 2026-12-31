const std = @import("std");
const assert = std.debug.assert;
const Bounds = @import("../walk.zig").Bounds;
const Emitter = @import("../python.zig").Emitter;
const Token = @import("../../syntax.zig").Token;
const text_columns = @import("../../text.zig").unicode.text_columns;

pub fn columns(emitter: *const Emitter, bounds: Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.source.len);

    return text_columns(emitter.source[bounds.from..bounds.to], emitter.indent_width);
}

pub fn token_columns(emitter: *const Emitter, token: Token) u32 {
    assert(token.end() <= emitter.source.len);
    assert(emitter.indent_width > 0);

    return text_columns(token.text(emitter.source), emitter.indent_width);
}
