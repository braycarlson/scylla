pub const css = struct {
    pub const Kind = @import("css.zig").Kind;
    pub const Parser = @import("css.zig").parse.Parser;
    pub const Semantic = @import("css.zig").semantic.Semantic;
    pub const ast = @import("css.zig").ast;
    pub const expression = @import("css.zig").expression;
    pub const kind = @import("css.zig").kind;
    pub const semantic = @import("css.zig").semantic;
};

pub const go = struct {
    pub const Kind = @import("go.zig").Kind;
    pub const Parser = @import("go.zig").parse.Parser;
    pub const Semantic = @import("go.zig").semantic.Semantic;
    pub const ast = @import("go.zig").ast;
    pub const expression = @import("go.zig").expression;
    pub const kind = @import("go.zig").kind;
    pub const semantic = @import("go.zig").semantic;
};

pub const javascript = struct {
    pub const Dialect = @import("javascript.zig").dialect.Dialect;
    pub const Kind = @import("javascript.zig").Kind;
    pub const Parser = @import("javascript.zig").parse.Parser;
    pub const Semantic = @import("javascript.zig").semantic.Semantic;
    pub const ast = @import("javascript.zig").ast;
    pub const dialect = @import("javascript.zig").dialect;
    pub const expression = @import("javascript.zig").expression;
    pub const kind = @import("javascript.zig").kind;
    pub const semantic = @import("javascript.zig").semantic;
};

pub const odin = struct {
    pub const Kind = @import("odin.zig").Kind;
    pub const Parser = @import("odin.zig").parse.Parser;
    pub const Semantic = @import("odin.zig").semantic.Semantic;
    pub const ast = @import("odin.zig").ast;
    pub const expression = @import("odin.zig").expression;
    pub const kind = @import("odin.zig").kind;
    pub const semantic = @import("odin.zig").semantic;
};

pub const python = struct {
    pub const AnnotationScratch = @import("python.zig").semantic.AnnotationScratch;
    pub const Flow = @import("python.zig").Flow;
    pub const Kind = @import("python.zig").Kind;
    pub const Parser = @import("python.zig").parse.Parser;
    pub const Semantic = @import("python.zig").Semantic;
    pub const ast = @import("python.zig").ast;
    pub const bind = @import("python.zig").bind;
    pub const check = @import("python.zig").check;
    pub const confirm = @import("python.zig").confirm;
    pub const expression = @import("python.zig").expression;
    pub const kind = @import("python.zig").kind;
    pub const lex = @import("python.zig").lex;
    pub const literal = @import("python.zig").literal;
    pub const semantic = @import("python.zig").semantic;
    pub const stdlib = @import("python.zig").stdlib;
};

pub const rust = struct {
    pub const Edition = @import("rust.zig").Edition;
    pub const Kind = @import("rust.zig").Kind;
    pub const Parser = @import("rust.zig").parse.Parser;
    pub const Semantic = @import("rust.zig").semantic.Semantic;
    pub const ast = @import("rust.zig").ast;
    pub const edition = @import("rust.zig").edition;
    pub const expression = @import("rust.zig").expression;
    pub const kind = @import("rust.zig").kind;
    pub const lex = @import("rust.zig").lex;
    pub const semantic = @import("rust.zig").semantic;
};

pub const zig = struct {
    pub const Kind = @import("zig.zig").Kind;
    pub const Parser = @import("zig.zig").parse.Parser;
    pub const Semantic = @import("zig.zig").semantic.Semantic;
    pub const ast = @import("zig.zig").ast;
    pub const astgen = @import("zig.zig").astgen;
    pub const expression = @import("zig.zig").expression;
    pub const kind = @import("zig.zig").kind;
    pub const semantic = @import("zig.zig").semantic;
};
