pub const fault = @import("cpython/fault.zig");
pub const literal = @import("cpython/literal.zig");
pub const machine = @import("cpython/machine.zig");
pub const raise = @import("cpython/raise.zig");
pub const scanner = @import("cpython/scanner.zig");
pub const token = @import("cpython/token.zig");
pub const tokenizer = @import("cpython/tokenizer.zig");
pub const utf8 = @import("cpython/utf8.zig");
pub const Fault = fault.Fault;
pub const Machine = machine.Machine;
pub const Outcome = machine.Outcome;
pub const Request = machine.Request;
pub const bom = fault.bom;
pub const detail: u8 = 255;

test {
    _ = @import("cpython/fault.zig");
    _ = @import("cpython/grammar.zig");
    _ = @import("cpython/utf8.zig");
}
