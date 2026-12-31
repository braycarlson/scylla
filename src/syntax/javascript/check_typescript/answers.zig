const Ascent = @import("ascent.zig").Ascent;
const Surroundings = @import("surroundings.zig").Surroundings;
const TrieType = @import("../trie.zig").TrieType;
const entities = @import("entities.zig");
const enums = @import("enums.zig");
const expressions = @import("expressions.zig");
const index_keys = @import("index_keys.zig");
const member_index = @import("member_index.zig");
const parameters = @import("parameters.zig");
const symbols = @import("symbols.zig");

pub const Answers = struct {
    aliases: TrieType(entities.Answer) = .empty,
    ascents: TrieType(Ascent) = .empty,
    bodies: TrieType(member_index.Body) = .empty,
    constants: TrieType(enums.Answer) = .empty,
    enum_values: TrieType(expressions.EnumAnswer) = .empty,
    infers: TrieType(symbols.InferAnswer) = .empty,
    keys: TrieType(index_keys.Answer) = .empty,
    members: TrieType(member_index.Member) = .empty,
    named: TrieType(symbols.Named) = .empty,
    names_collected: bool align(4) = false,
    operands: TrieType(expressions.OperandAnswer) = .empty,
    shapes: TrieType(index_keys.ShapeAnswer) = .empty,
    spaces: TrieType(u32) = .empty,
    surroundings: TrieType(Surroundings) = .empty,
    variances: TrieType(parameters.Answer) = .empty,

    pub const empty: Answers = .{};
};

pub const Progress = enum(u32) {
    closed,
    open,
};
