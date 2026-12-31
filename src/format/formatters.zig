const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Edition = @import("../syntax.zig").rust.Edition;
const Front = @import("../syntax.zig").front.Front;
const Fronts = @import("../syntax.zig").fronts.Fronts;
const Language = @import("../syntax.zig").language.Language;
const LineIndex = @import("../text.zig").line_index.LineIndex;
const Pragmas = @import("pragma.zig").Pragmas;
const PrintOptions = @import("print.zig").Options;
const SourceType = @import("../syntax.zig").language.SourceType;
const Vocabulary = @import("../syntax.zig").markup.Vocabulary;
const css = @import("css.zig");
const go = @import("go.zig");
const javascript = @import("javascript.zig");
const markup = @import("markup.zig");
const odin = @import("odin.zig");
const python = @import("python.zig");
const rust = @import("rust.zig");
const style = @import("../syntax.zig").python.style;
const syntax_of = @import("../syntax.zig").front.syntax_of;
const text = @import("../text.zig");
const typescript = @import("typescript.zig");
const zig = @import("zig.zig");

pub const Formatters = struct {
    css: ?css.Formatter,
    fronts: Fronts,
    go: ?go.Formatter,
    javascript: ?javascript.Formatter,
    markup: ?MarkupFormatter,
    odin: ?odin.Formatter,
    options: Options,
    python: ?PythonFormatter,
    rust: ?rust.Formatter,
    typescript: ?typescript.Formatter,
    zig: ?zig.Formatter,

    pub const Capacity = struct {
        arena_bytes_max: u32,
        element_count_max: u32,
        front: Front.Capacity,
        line_count_max: u32,
        pragma_count_max: u32,
    };

    pub const CapacityError = error{
        DepthExceeded,
        DiagnosticsExhausted,
        EventsExhausted,
        LinesExhausted,
        NodesExhausted,
        OutputExhausted,
        PragmasExhausted,
        TagsExhausted,
        TokensExhausted,
    };

    pub const Error = CapacityError || SyntaxError;

    pub const Options = struct {
        indent_width: u32 = PrintOptions.default.indent_width,
        line_ending: ?LineEnding = null,
        line_width: ?u32 = null,
        magic_trailing_comma: bool = true,
        python_version: PythonVersion = .py310,
        quote: Quote = .double,
        tabs: bool = PrintOptions.default.tabs,
        vocabulary: Vocabulary = .empty,

        pub const LineEnding = text.line_ending.LineEnding;
        pub const PythonVersion = Front.Options.PythonVersion;
        pub const Quote = python.QuotePreference;

        fn printed(options: *const Options, language: Language) PrintOptions {
            assert(options.indent_width > 0);
            assert(@backingInt(language) < Language.count);
            if (options.line_width) |width| assert(width > 0);

            return .{
                .indent_width = options.indent_width,
                .line_width = options.line_width orelse default_line_width(language),
                .tabs = options.tabs,
            };
        }
    };

    pub const SyntaxError = error{SourceInvalid};

    fn engines_deinit(formatters: *Formatters, gpa: std.mem.Allocator) void {
        if (formatters.css) |*held| held.deinit(gpa);
        if (formatters.go) |*held| held.deinit(gpa);
        if (formatters.javascript) |*held| held.deinit(gpa);
        if (formatters.markup) |*held| held.deinit(gpa);
        if (formatters.odin) |*held| held.deinit(gpa);
        if (formatters.python) |*held| held.deinit(gpa);
        if (formatters.rust) |*held| held.deinit(gpa);
        if (formatters.typescript) |*held| held.deinit(gpa);
        if (formatters.zig) |*held| held.deinit(gpa);
    }

    fn format_css(
        formatters: *Formatters,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(front.language == .css);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.css.?;
        const options = &formatters.options;

        if (!css.escape_unfinished(source)) {
            return format_brace(css, formatter, front, source, options, out);
        }

        const ended = try formatter.end_source(source);
        const front_ended = try formatters.parsed(.of(.css), ended);

        return format_brace(css, formatter, front_ended, ended, options, out);
    }

    fn format_javascript(
        formatters: *Formatters,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(front.language == .javascript);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.javascript.?;

        try formatters.format_javascript_placed(front, source, out);

        if (!formatter.inner.unsettled) return;

        const passed = try formatter.take_output(out);
        const front_passed = try formatters.parsed(.of(.javascript), passed);

        return formatters.format_javascript_placed(front_passed, passed, out);
    }

    fn format_javascript_placed(
        formatters: *Formatters,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(front.language == .javascript);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.javascript.?;
        const options = &formatters.options;
        const input = brace_input_of(javascript, front, source, options);
        const placed = try formatter.placed(&input);
        if (!placed.moved) return formatter.format(&input, out);

        const front_placed = try formatters.parsed(.of(.javascript), placed.text);
        const input_placed = brace_input_of(javascript, front_placed, placed.text, options);

        if (javascript.holds(&input_placed, &placed)) return formatter.format(&input_placed, out);

        const front_source = try formatters.parsed(.of(.javascript), source);
        return format_brace(javascript, formatter, front_source, source, options, out);
    }

    fn format_python(
        formatters: *Formatters,
        source_type: SourceType,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(source_type.language == .python);
        assert(front.language == .python);
        assert(source.len <= std.math.maxInt(u32));

        const held = &formatters.python.?;

        try held.format(front, source, &formatters.options, out);

        if (held.formatter.settled) return;

        const passed = try held.formatter.take_output(out);
        const front_passed = try formatters.parsed(source_type, passed);

        return held.format(front_passed, passed, &formatters.options, out);
    }

    fn format_rust(
        formatters: *Formatters,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) BraceFormatterError!void {
        assert(front.language == .rust);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.rust.?;

        formatter.edition = formatters.fronts.options.rust_edition;

        return format_lined(rust, formatter, front, source, &formatters.options, out);
    }

    fn format_typescript(
        formatters: *Formatters,
        source_type: SourceType,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(front.language == .typescript);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.typescript.?;

        try formatters.format_typescript_placed(source_type, front, source, out);

        if (!formatter.inner.unsettled) return;

        const passed = try formatter.take_output(out);
        const front_passed = try formatters.parsed(source_type, passed);

        return formatters.format_typescript_placed(source_type, front_passed, passed, out);
    }

    fn format_typescript_placed(
        formatters: *Formatters,
        source_type: SourceType,
        front: *const Front,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(front.language == .typescript);
        assert(source_type.language == .typescript);
        assert(source.len <= std.math.maxInt(u32));

        const formatter = &formatters.typescript.?;
        const options = &formatters.options;
        const input = typescript_input_of(front, source, options);
        const placed = try formatter.placed(&input);
        if (!placed.moved) return formatter.format(&input, out);

        const front_placed = try formatters.parsed(source_type, placed.text);
        const input_placed = typescript_input_of(front_placed, placed.text, options);

        if (typescript.holds(&input_placed, &placed)) return formatter.format(&input_placed, out);

        const front_source = try formatters.parsed(source_type, source);
        const input_source = typescript_input_of(front_source, source, options);

        return formatter.format(&input_source, out);
    }

    fn init_brace(
        comptime Module: type,
        gpa: std.mem.Allocator,
        capacity: *const Capacity,
    ) std.mem.Allocator.Error!Module.Formatter {
        comptime assert(@hasDecl(Module, "Formatter"));
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);

        return Module.Formatter.init(gpa, .{
            .element_count_max = capacity.element_count_max,
            .scratch_bytes_max = capacity.arena_bytes_max,
        });
    }

    fn parsed(
        formatters: *Formatters,
        source_type: SourceType,
        source: []const u8,
    ) CapacityError!*const Front {
        assert(source_type.valid());
        assert(source.len <= std.math.maxInt(u32));

        formatters.fronts.options.python_version = python_version_parsed;

        const front = formatters.fronts.parse(source_type, source) catch |err| switch (err) {
            error.BindingsExhausted,
            error.ChecksExhausted,
            error.FactsExhausted,
            error.ReferencesExhausted,
            error.ScopesExhausted,
            => unreachable,
            error.DepthExceeded,
            error.DiagnosticsExhausted,
            error.EventsExhausted,
            error.NodesExhausted,
            error.TagsExhausted,
            error.TokensExhausted,
            => |exhausted| return exhausted,
        };

        assert(front.language == source_type.language);
        assert(front.outcome.? == .complete);

        return front;
    }

    fn supports(formatters: *const Formatters, language: Language) bool {
        assert(@backingInt(language) < Language.count);

        const supported = switch (language) {
            .css => formatters.css != null,
            .go => formatters.go != null,
            .javascript => formatters.javascript != null,
            .markup => formatters.markup != null,
            .odin => formatters.odin != null,
            .python => formatters.python != null,
            .rust => formatters.rust != null,
            .typescript => formatters.typescript != null,
            .zig => formatters.zig != null,
        };

        if (language == .markup) assert(supported == (formatters.markup != null));

        return supported;
    }

    pub fn init(
        formatters: *Formatters,
        gpa: std.mem.Allocator,
        capacity: *const Capacity,
        reserved: std.EnumSet(Language),
        options: *const Options,
    ) std.mem.Allocator.Error!void {
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);
        assert(capacity.front.semantic == null);
        assert(reserved.count() > 0);
        assert(options.indent_width > 0);
        if (options.line_width) |width| assert(width > 0);

        const front_options: Front.Options = .{
            .globals = &.{},
            .python_version = python_version_parsed,
            .vocabulary = options.vocabulary,
        };

        try formatters.fronts.init(gpa, &capacity.front, reserved, &front_options);
        errdefer formatters.fronts.deinit(gpa);

        formatters.css = null;
        formatters.go = null;
        formatters.javascript = null;
        formatters.markup = null;
        formatters.odin = null;
        formatters.options = options.*;
        formatters.python = null;
        formatters.rust = null;
        formatters.typescript = null;
        formatters.zig = null;
        errdefer formatters.engines_deinit(gpa);

        if (reserved.contains(.css)) formatters.css = try init_brace(css, gpa, capacity);
        if (reserved.contains(.go)) formatters.go = try init_brace(go, gpa, capacity);

        if (reserved.contains(.javascript)) {
            formatters.javascript = try init_brace(javascript, gpa, capacity);
        }

        if (reserved.contains(.markup)) {
            formatters.markup = try MarkupFormatter.init(gpa, capacity);
        }

        if (reserved.contains(.odin)) formatters.odin = try init_brace(odin, gpa, capacity);

        if (reserved.contains(.python)) {
            formatters.python = try PythonFormatter.init(gpa, capacity);
        }

        if (reserved.contains(.rust)) formatters.rust = try init_brace(rust, gpa, capacity);

        if (reserved.contains(.typescript)) {
            formatters.typescript = try init_brace(typescript, gpa, capacity);
        }

        if (reserved.contains(.zig)) formatters.zig = try init_brace(zig, gpa, capacity);

        assert(formatters.languages().eql(reserved));
    }

    pub fn deinit(formatters: *Formatters, gpa: std.mem.Allocator) void {
        assert(formatters.options.indent_width > 0);
        if (formatters.options.line_width) |width| assert(width > 0);

        formatters.engines_deinit(gpa);
        formatters.fronts.deinit(gpa);
        formatters.* = undefined;
    }

    pub fn format(
        formatters: *Formatters,
        source_type: SourceType,
        source: []const u8,
        out: *Buffer,
    ) Error!void {
        assert(source_type.valid());

        const language = source_type.language;
        const options = &formatters.options;

        assert(source.len <= std.math.maxInt(u32));
        assert(formatters.supports(language));

        const front = try formatters.parsed(source_type, source);

        return switch (language) {
            .css => formatters.format_css(front, source, out),
            .go => format_brace(go, &formatters.go.?, front, source, options, out),
            .javascript => formatters.format_javascript(front, source, out),
            .markup => formatters.markup.?.format(front, source, options, out),
            .odin => format_lined(odin, &formatters.odin.?, front, source, options, out),
            .python => formatters.format_python(source_type, front, source, out),
            .rust => formatters.format_rust(front, source, out),
            .typescript => formatters.format_typescript(source_type, front, source, out),
            .zig => format_brace(zig, &formatters.zig.?, front, source, options, out),
        };
    }

    pub fn languages(formatters: *const Formatters) std.EnumSet(Language) {
        var reserved: std.EnumSet(Language) = .empty;

        for (std.enums.values(Language)) |language| {
            if (formatters.supports(language)) reserved.insert(language);
        }

        assert(reserved.count() > 0);

        return reserved;
    }

    test Capacity {
        const gpa = std.testing.allocator;

        const capacity: Capacity = .{
            .arena_bytes_max = 1 << 14,
            .element_count_max = 1 << 12,
            .front = .{
                .diagnostic_count_max = 1 << 6,
                .event_count_max = 1 << 12,
                .node_count_max = 1 << 10,
                .semantic = null,
                .tag_count_max = 1 << 6,
                .token_count_max = 1 << 10,
            },
            .line_count_max = 1 << 8,
            .pragma_count_max = 1 << 4,
        };

        var formatters: Formatters = undefined;

        try formatters.init(gpa, &capacity, .initOne(.python), &.{});
        defer formatters.deinit(gpa);

        var out: Buffer = try .init(gpa, 1 << 12);
        defer out.deinit(gpa);

        const line = "import a\n";
        const repeated: [1 << 7][line.len]u8 = @splat(line.*);
        const source: []const u8 = std.mem.asBytes(&repeated);

        try formatters.format(.of(.python), source, &out);

        try std.testing.expectEqualStrings(source, out.const_slice());
    }
};

pub const BraceFormatterError = error{DepthExceeded} || FormatterError;
pub const FormatterError = error{OutputExhausted} || Formatters.SyntaxError;

const MarkupFormatter = struct {
    formatter: markup.Formatter,
    lines: LineIndex,

    fn init(
        gpa: std.mem.Allocator,
        capacity: *const Formatters.Capacity,
    ) std.mem.Allocator.Error!MarkupFormatter {
        assert(capacity.arena_bytes_max > 0);
        assert(capacity.element_count_max > 0);
        assert(capacity.line_count_max > 0);

        var formatter: markup.Formatter = try .init(gpa, .{
            .element_count_max = capacity.element_count_max,
            .line_count_max = capacity.line_count_max,
            .scratch_bytes_max = capacity.arena_bytes_max,
        });

        errdefer formatter.deinit(gpa);

        const lines: LineIndex = try .init(gpa, capacity.line_count_max);

        assert(lines.capacity() == capacity.line_count_max);

        return .{ .formatter = formatter, .lines = lines };
    }

    fn deinit(held: *MarkupFormatter, gpa: std.mem.Allocator) void {
        assert(held.lines.capacity() > 0);
        assert(held.lines.count() <= held.lines.capacity());

        held.lines.deinit(gpa);
        held.formatter.deinit(gpa);
        held.* = undefined;
    }

    fn format(
        held: *MarkupFormatter,
        front: *const Front,
        source: []const u8,
        options: *const Formatters.Options,
        out: *Buffer,
    ) Formatters.Error!void {
        assert(front.language == .markup);
        assert(front.outcome.? == .complete);
        assert(source.len <= std.math.maxInt(u32));

        held.lines.build(source) catch |err| switch (err) {
            error.Truncated => return error.LinesExhausted,
        };

        const tables = front.markup().?;
        const ending = options.line_ending orelse Formatters.Options.LineEnding.of_source(source);

        const markup_input: markup.Input = .{
            .index = &held.lines,
            .line_ending = ending,
            .map = tables.blocks(),
            .options = options.printed(.markup),
            .source = source,
            .tokens = tables.tokens(),
            .tree = tables.tree(),
        };

        return held.formatter.format(&markup_input, out);
    }
};

const PythonFormatter = struct {
    formatter: python.Formatter,
    lines: LineIndex,
    pragmas: Pragmas,

    fn init(
        gpa: std.mem.Allocator,
        capacity: *const Formatters.Capacity,
    ) std.mem.Allocator.Error!PythonFormatter {
        assert(capacity.arena_bytes_max > 0);
        assert(capacity.element_count_max > 0);
        assert(capacity.line_count_max > 0);
        assert(capacity.pragma_count_max > 0);

        var formatter: python.Formatter = try .init(gpa, .{
            .arena_bytes_max = capacity.arena_bytes_max,
            .element_count_max = capacity.element_count_max,
        });

        errdefer formatter.deinit(gpa);

        var lines: LineIndex = try .init(gpa, capacity.line_count_max);
        errdefer lines.deinit(gpa);

        const pragmas: Pragmas = try .init(gpa, capacity.pragma_count_max);
        return .{ .formatter = formatter, .lines = lines, .pragmas = pragmas };
    }

    fn deinit(held: *PythonFormatter, gpa: std.mem.Allocator) void {
        assert(held.pragmas.items.capacity() > 0);
        assert(held.pragmas.items.count() <= held.pragmas.items.capacity());

        held.pragmas.deinit(gpa);
        held.lines.deinit(gpa);
        held.formatter.deinit(gpa);
        held.* = undefined;
    }

    fn format(
        held: *PythonFormatter,
        front: *const Front,
        source: []const u8,
        options: *const Formatters.Options,
        out: *Buffer,
    ) Formatters.Error!void {
        assert(front.language == .python);
        assert(source.len <= std.math.maxInt(u32));

        const syntax = syntax_of(front, python.Kind).?;
        const tokens = syntax.tokens;

        held.lines.build(source) catch |err| switch (err) {
            error.Truncated => return error.LinesExhausted,
        };

        held.pragmas.scan(source, tokens, &held.lines) catch |err| switch (err) {
            error.Overflow => return error.PragmasExhausted,
        };

        const detected = style.detect(source, tokens);

        const python_input: python.Input = .{
            .line_ending = options.line_ending orelse detected.line_ending,
            .magic_trailing_comma = options.magic_trailing_comma,
            .options = options.printed(.python),
            .outcome = front.outcome.?,
            .pragmas = held.pragmas.const_slice(),
            .python_version = options.python_version,
            .quote = options.quote,
            .raw = syntax.kinds,
            .source = source,
            .stub = front.flavor == .stub,
            .tokens = tokens,
            .tree = syntax.tree,
        };

        assert(python_input.raw.len == python_input.tokens.len);

        return held.formatter.format(&python_input, out);
    }
};

const python_version_parsed: Front.Options.PythonVersion = .py315;

comptime {
    for (std.enums.values(Front.Options.PythonVersion)) |version| {
        assert(python_version_parsed.at_least(version));
    }
}

const capacity_test: Formatters.Capacity = .{
    .arena_bytes_max = 1 << 14,
    .element_count_max = 1 << 12,
    .front = front_capacity_test,
    .line_count_max = 1 << 8,
    .pragma_count_max = 1 << 4,
};

const front_capacity_test: Front.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 12,
    .node_count_max = 1 << 10,
    .semantic = null,
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 10,
};

const options_test: Formatters.Options = .{
    .vocabulary = .{
        .dialect = .html,
        .end_prefix = "end",
        .extends_tags = &.{},
        .only_word = null,
        .raw_text_tags = &.{},
        .specifications = &.{.{ .intermediates = &.{.{ .name = "else" }}, .name = "if" }},
        .template_imports = &.{},
    },
};

fn format_brace(
    comptime Module: type,
    formatter: *Module.Formatter,
    front: *const Front,
    source: []const u8,
    options: *const Formatters.Options,
    out: *Buffer,
) BraceFormatterError!void {
    comptime assert(@hasDecl(Module, "Formatter"));
    assert(source.len <= std.math.maxInt(u32));
    assert(front.outcome.? == .complete);

    const input = brace_input_of(Module, front, source, options);
    return formatter.format(&input, out);
}

fn brace_input_of(
    comptime Module: type,
    front: *const Front,
    source: []const u8,
    options: *const Formatters.Options,
) Module.Input {
    comptime assert(@hasDecl(Module, "Input"));
    comptime assert(@hasDecl(Module, "Kind"));
    assert(source.len <= std.math.maxInt(u32));

    const syntax = syntax_of(front, Module.Kind).?;

    const input: Module.Input = .{
        .options = options.printed(front.language),
        .outcome = front.outcome.?,
        .raw = syntax.kinds,
        .source = source,
        .tokens = syntax.tokens,
        .tree = syntax.tree,
    };

    assert(input.raw.len == input.tokens.len);

    return input;
}

fn default_line_width(language: Language) u32 {
    assert(@backingInt(language) < Language.count);

    const width = switch (language) {
        .rust => rust.line_width_default,
        .css,
        .go,
        .javascript,
        .markup,
        .odin,
        .python,
        .typescript,
        .zig,
        => PrintOptions.default.line_width,
    };

    assert(width > 0);

    return width;
}

fn format_lined(
    comptime Module: type,
    formatter: *Module.Formatter,
    front: *const Front,
    source: []const u8,
    options: *const Formatters.Options,
    out: *Buffer,
) BraceFormatterError!void {
    comptime assert(@hasField(Module.Input, "line_ending"));
    comptime assert(@hasDecl(Module, "Kind"));
    assert(source.len <= std.math.maxInt(u32));

    const syntax = syntax_of(front, Module.Kind).?;
    const detected = Formatters.Options.LineEnding.of_source(source);

    const auto: Formatters.Options.LineEnding = switch (detected) {
        .carriage_return_line_feed => .carriage_return_line_feed,
        .carriage_return, .line_feed => .line_feed,
    };

    const module_input: Module.Input = .{
        .line_ending = options.line_ending orelse auto,
        .options = options.printed(front.language),
        .outcome = front.outcome.?,
        .raw = syntax.kinds,
        .source = source,
        .tokens = syntax.tokens,
        .tree = syntax.tree,
    };

    assert(module_input.raw.len == module_input.tokens.len);

    return formatter.format(&module_input, out);
}

fn typescript_input_of(
    front: *const Front,
    source: []const u8,
    options: *const Formatters.Options,
) typescript.Input {
    assert(front.language == .typescript);
    assert(source.len <= std.math.maxInt(u32));

    const syntax = syntax_of(front, typescript.Kind).?;

    const input: typescript.Input = .{
        .options = options.printed(.typescript),
        .outcome = front.outcome.?,
        .raw = syntax.kinds,
        .source = source,
        .tokens = syntax.tokens,
        .tree = syntax.tree,
        .tsx = front.flavor == .tsx,
    };

    assert(input.raw.len == input.tokens.len);

    return input;
}

test Formatters {
    const gpa = std.testing.allocator;
    var formatters: Formatters = undefined;

    try formatters.init(gpa, &capacity_test, .initOne(.zig), &.{});
    defer formatters.deinit(gpa);

    var out: Buffer = try .init(gpa, 1 << 10);
    defer out.deinit(gpa);

    try formatters.format(.of(.zig), "const  answer=42;\n", &out);

    try std.testing.expectEqualStrings("const answer = 42;\n", out.const_slice());

    const refused = formatters.format(.of(.zig), "const = ;\n", &out);

    try std.testing.expectError(error.SourceInvalid, refused);
}

const ZonCase = struct {
    source: []const u8,
    wanted: []const u8,
};

const TestFormatted = struct {
    formatters: Formatters,
    out: Buffer,

    fn init(held: *TestFormatted, reserved: std.EnumSet(Language)) !void {
        const gpa = std.testing.allocator;

        assert(reserved.count() > 0);

        try held.formatters.init(gpa, &capacity_test, reserved, &options_test);
        errdefer held.formatters.deinit(gpa);

        held.out = try .init(gpa, 1 << 12);

        assert(held.out.empty());
    }

    fn deinit(held: *TestFormatted) void {
        const gpa = std.testing.allocator;

        assert(held.out.capacity() == 1 << 12);

        held.out.deinit(gpa);
        held.formatters.deinit(gpa);
        held.* = undefined;
    }

    fn format(held: *TestFormatted, language: Language, source: []const u8) Formatters.Error!void {
        assert(source.len > 0);
        assert(held.formatters.supports(language));

        return held.formatters.format(.of(language), source, &held.out);
    }

    fn format_zon(held: *TestFormatted, source: []const u8) Formatters.Error!void {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.formatters.supports(.zig));

        const source_type: SourceType = .{ .flavor = .zon, .language = .zig };
        return held.formatters.format(source_type, source, &held.out);
    }

    fn expect_zon(held: *TestFormatted, case: *const ZonCase) !void {
        assert(case.source.len > 0);
        assert(case.wanted.len > 0);

        try held.format_zon(case.source);
        try std.testing.expectEqualStrings(case.wanted, held.out.const_slice());

        try held.format_zon(case.wanted);
        try std.testing.expectEqualStrings(case.wanted, held.out.const_slice());
    }
};

test "a zon source formats as the one expression it holds" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.zig));
    defer held.deinit();

    try held.expect_zon(&.{
        .source = ".{.x=1,\n    .y = \"a\"}\n",
        .wanted = ".{ .x = 1, .y = \"a\" }\n",
    });

    try held.expect_zon(&.{ .source = "  \"a\"  \n", .wanted = "\"a\"\n" });
    try held.expect_zon(&.{ .source = "&.{1,2}", .wanted = "&.{ 1, 2 }\n" });

    try held.expect_zon(&.{
        .source = ".{ // first\n.a = 1 }",
        .wanted = ".{ // first\n    .a = 1,\n}\n",
    });

    try held.expect_zon(&.{
        .source = "// a manifest\n" ++
            ".{.name=.arc,.paths=.{\"src\",\"build.zig\",},.hash=\"a\"  }  // end\n",
        .wanted = "// a manifest\n" ++
            ".{ .name = .arc, .paths = .{\n" ++
            "    \"src\",\n" ++
            "    \"build.zig\",\n" ++
            "}, .hash = \"a\" } // end\n",
    });

    try held.expect_zon(&.{
        .source = ".{\n.a = .{ .b = -1, .c = 'x' },\n\n\n.d = .{1,2,\n3,4,},}\n",
        .wanted = ".{\n" ++
            "    .a = .{ .b = -1, .c = 'x' },\n" ++
            "\n" ++
            "    .d = .{\n" ++
            "        1, 2,\n" ++
            "        3, 4,\n" ++
            "    },\n" ++
            "}\n",
    });
}

test "a zon manifest without trailing commas formats as zig fmt formats it" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.zig));
    defer held.deinit();

    const source = ".{\n" ++
        "  .name = .arc,\n" ++
        "  .dependencies = .{\n" ++
        "  },\n" ++
        "  .x = .{ .y = .{ .z = 1 }},\n" ++
        "  .paths = .{\n" ++
        "    \"src\",\n" ++
        "    \"build.zig\"\n" ++
        "  } // end\n" ++
        "}\n";

    const wanted = ".{\n" ++
        "    .name = .arc,\n" ++
        "    .dependencies = .{},\n" ++
        "    .x = .{ .y = .{ .z = 1 } },\n" ++
        "    .paths = .{ \"src\", \"build.zig\" }, // end\n" ++
        "}\n";

    try held.expect_zon(&.{ .source = source, .wanted = wanted });
}

test "a zon field name unquotes and a renamed builtin upgrades as zig fmt does" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.zig));
    defer held.deinit();

    try held.expect_zon(&.{
        .source = ".{ .@\"0\" = 1.5, .@\"foo\" = 2 }\n",
        .wanted = ".{ .@\"0\" = 1.5, .foo = 2 }\n",
    });

    try held.expect_zon(&.{
        .source = ".{ .@\"type\" = .@\"_\", .@\"a b\" = .@\"c\", .@\"\\x61\" = @enumFromInt(1) }\n",
        .wanted = ".{ .type = ._, .@\"a b\" = .c, .a = @fromBackingInt(@intCast(1)) }\n",
    });

    try held.expect_zon(&.{
        .source = ".{\n    .@\"foo\" = 1,\n    .@\"bar\" = .{ .@\"baz\" = .@\"qux\" },\n}\n",
        .wanted = ".{\n    .foo = 1,\n    .bar = .{ .baz = .qux },\n}\n",
    });
}

test "a zon multiline string drops its blank lines and a trailing comma row parts as zig fmt does" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.zig));
    defer held.deinit();

    try held.expect_zon(&.{
        .source = ".{\n" ++
            "    .a =\n" ++
            "\n" ++
            "        \\\\x\n" ++
            "\n" ++
            "        \\\\y\n" ++
            "\n" ++
            "    ,\n" ++
            "}\n",
        .wanted = ".{\n" ++
            "    .a =\n" ++
            "    \\\\x\n" ++
            "    \\\\y\n" ++
            "    ,\n" ++
            "}\n",
    });

    try held.expect_zon(&.{
        .source = "\\\\x\n" ++
            "\n" ++
            "\\\\y\n" ++
            "\n",
        .wanted = "\\\\x\n" ++
            "\\\\y\n",
    });

    try held.expect_zon(&.{
        .source = ".{\n" ++
            "    .a = 1,\n" ++
            "    .b =\n" ++
            "        \\\\x\n" ++
            "\n" ++
            "    ,\n" ++
            "}\n",
        .wanted = ".{\n" ++
            "    .a = 1,\n" ++
            "    .b =\n" ++
            "    \\\\x\n" ++
            "    ,\n" ++
            "}\n",
    });

    try held.expect_zon(&.{
        .source = ".{\n" ++
            "    .@\"\\x00\", 10, }\n",
        .wanted = ".{\n" ++
            "    .@\"\\x00\",\n" ++
            "    10,\n" ++
            "}\n",
    });
}

test "a zon source that is not one expression is refused" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.zig));
    defer held.deinit();

    const sources = [_][]const u8{
        "",
        "// c\n",
        ".{};",
        ".{} .{}",
        "//! a\n.{}",
        ".{ .a = 1 .b = 2 }",
        "const a = 1;",
    };

    for (sources) |source| {
        try std.testing.expectError(error.SourceInvalid, held.format_zon(source));
    }
}

test "a markup front formats through the table" {
    var held: TestFormatted = undefined;

    try held.init(.initMany(&.{ .markup, .python }));
    defer held.deinit();

    try held.format(.markup, "{% if a %}\n<p>b</p>\n{% endif %}\n");

    const wanted = "{% if a %}\n    <p>b</p>\n{% endif %}\n";

    try std.testing.expectEqualStrings(wanted, held.out.const_slice());
}

test "a source formats in one call" {
    var held: TestFormatted = undefined;

    try held.init(.initMany(&.{ .markup, .python }));
    defer held.deinit();

    try held.format(.python, "x  =  1\n");

    try std.testing.expectEqualStrings("x = 1\n", held.out.const_slice());
}

test "the formatters report the languages they reserved" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.python));
    defer held.deinit();

    const reserved = held.formatters.languages();

    try std.testing.expect(reserved.contains(.python));
    try std.testing.expect(!reserved.contains(.markup));
    try std.testing.expectEqual(1, reserved.count());
}

test "a stylesheet that ends in a backslash formats as it does with a final newline" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.css));
    defer held.deinit();

    var wanted: Buffer = try .init(std.testing.allocator, 1 << 12);
    defer wanted.deinit(std.testing.allocator);

    const sources = [_][]const u8{
        "\\\n",
        "@\\\n",
        "@-\\\n",
        "@gin ol\\\n",
        "@import\\\n",
        "@import \"a\"\\\n",
        "@layer a\\\n",
        "@page&/**/\\\n",
        "@page:/**/\\\n",
        "@scope*/**/\\\n",
        "a\\\n",
        "a{}\\\n",
        "a{b:c}\\\\\\\n",
    };

    for (sources) |source| {
        wanted.clear();
        held.out.clear();

        const outcome = held.format(.css, source);

        try wanted.push(held.out.const_slice());

        held.out.clear();

        try std.testing.expectEqual(outcome, held.format(.css, source[0 .. source.len - 1]));
        try std.testing.expectEqualStrings(wanted.const_slice(), held.out.const_slice());

        if (wanted.empty()) continue;

        try held.format(.css, wanted.const_slice());
        try std.testing.expectEqualStrings(wanted.const_slice(), held.out.const_slice());
    }
}

test "a python source past its pragma table is a capacity error" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.python));
    defer held.deinit();

    const line = "x = 1  # type: ignore\n";
    const repeated: [capacity_test.pragma_count_max + 1][line.len]u8 = @splat(line.*);
    const source: []const u8 = std.mem.asBytes(&repeated);

    try std.testing.expectError(error.PragmasExhausted, held.format(.python, source));
}

test "a source past the front's token table is the front's capacity error" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.python));
    defer held.deinit();

    const line = "x\n";
    const repeated: [front_capacity_test.token_count_max][line.len]u8 = @splat(line.*);
    const source: []const u8 = std.mem.asBytes(&repeated);

    try std.testing.expectError(error.TokensExhausted, held.format(.python, source));
    try std.testing.expect(held.out.empty());
}

test "a markup source past the line table is a capacity error" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.markup));
    defer held.deinit();

    const line = "a\n";
    const repeated: [capacity_test.line_count_max + 1][line.len]u8 = @splat(line.*);
    const source: []const u8 = std.mem.asBytes(&repeated);

    try std.testing.expectError(error.LinesExhausted, held.format(.markup, source));
}

test "a formatted source larger than the output buffer is a capacity error" {
    const gpa = std.testing.allocator;
    var formatters: Formatters = undefined;

    try formatters.init(gpa, &capacity_test, .initOne(.zig), &.{});
    defer formatters.deinit(gpa);

    var out: Buffer = try .init(gpa, 4);
    defer out.deinit(gpa);

    const formatted = formatters.format(.of(.zig), "const answer = 42;\n", &out);

    try std.testing.expectError(error.OutputExhausted, formatted);
}

test "a markup front with errors is refused" {
    var held: TestFormatted = undefined;

    try held.init(.initMany(&.{ .markup, .python }));
    defer held.deinit();

    try std.testing.expectError(error.SourceInvalid, held.format(.markup, "<p><span>a</p>\n"));
}

fn expect_python_version(
    version: Formatters.Options.PythonVersion,
    pair: *const struct { source: []const u8, wanted: []const u8 },
) !void {
    assert(pair.source.len > 0);
    assert(pair.wanted.len > 0);

    const gpa = std.testing.allocator;
    const options: Formatters.Options = .{ .python_version = version };
    var formatters: Formatters = undefined;

    try formatters.init(gpa, &capacity_test, .initOne(.python), &options);
    defer formatters.deinit(gpa);

    var out: Buffer = try .init(gpa, 1 << 12);
    defer out.deinit(gpa);

    try formatters.format(.of(.python), pair.source, &out);
    try std.testing.expectEqualStrings(pair.wanted, out.const_slice());

    out.clear();

    try formatters.format(.of(.python), pair.wanted, &out);
    try std.testing.expectEqualStrings(pair.wanted, out.const_slice());
}

test "a python target version accepts 3.14 syntax and unparenthesizes except tuples" {
    const tstring = "x = t\"hello {name}\"\n";
    const unicode14 = "\xea\x9f\x80 = 1\n";
    const bare_except = "try:\n    pass\nexcept A, B:\n    pass\n";
    const paren_except = "try:\n    pass\nexcept (A, B):\n    pass\n";
    const paren_star = "try:\n    pass\nexcept* (A, B):\n    pass\n";
    const bare_star = "try:\n    pass\nexcept* A, B:\n    pass\n";
    const as_except = "try:\n    pass\nexcept (A, B) as e:\n    pass\n";
    const as_star = "try:\n    pass\nexcept* (A, B) as e:\n    pass\n";
    const a45 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b45 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";

    try expect_python_version(.py310, &.{ .source = tstring, .wanted = tstring });
    try expect_python_version(.py310, &.{ .source = unicode14, .wanted = unicode14 });
    try expect_python_version(.py310, &.{ .source = paren_except, .wanted = paren_except });
    try expect_python_version(.py314, &.{ .source = tstring, .wanted = tstring });
    try expect_python_version(.py314, &.{ .source = unicode14, .wanted = unicode14 });
    try expect_python_version(.py314, &.{ .source = bare_except, .wanted = bare_except });
    try expect_python_version(.py314, &.{ .source = paren_except, .wanted = bare_except });
    try expect_python_version(.py314, &.{ .source = paren_star, .wanted = bare_star });
    try expect_python_version(.py314, &.{ .source = as_except, .wanted = as_except });
    try expect_python_version(.py314, &.{ .source = as_star, .wanted = as_star });

    const long_except_in = "try:\n    pass\nexcept " ++ a45 ++ ", " ++ b45 ++ ":\n    pass\n";

    const long_except_out = "try:\n    pass\nexcept (\n    " ++ a45 ++ ",\n    " ++ b45 ++
        ",\n):\n    pass\n";

    try expect_python_version(.py314, &.{ .source = long_except_in, .wanted = long_except_out });

    const long_star_in = "try:\n    pass\nexcept* " ++ a45 ++ ", " ++ b45 ++ ":\n    pass\n";

    const long_star_out = "try:\n    pass\nexcept* (\n    " ++ a45 ++ ",\n    " ++ b45 ++
        ",\n):\n    pass\n";

    try expect_python_version(.py314, &.{ .source = long_star_in, .wanted = long_star_out });
    try expect_python_version(.py313, &.{ .source = paren_except, .wanted = paren_except });
    try expect_python_version(.py313, &.{ .source = paren_star, .wanted = paren_star });

    try expect_python_version(.py314, &.{
        .source = "try:\n    pass\nexcept (A,):\n    pass\n",
        .wanted = "try:\n    pass\nexcept (A,):\n    pass\n",
    });

    try expect_python_version(.py314, &.{
        .source = "try:\n    pass\nexcept A,:\n    pass\n",
        .wanted = "try:\n    pass\nexcept (A,):\n    pass\n",
    });

    try expect_python_version(.py314, &.{
        .source = "try:\n    pass\nexcept* A,:\n    pass\n",
        .wanted = "try:\n    pass\nexcept* (A,):\n    pass\n",
    });

    try expect_python_version(.py314, &.{
        .source = "try:\n    pass\nexcept (*A, B):\n    pass\n",
        .wanted = "try:\n    pass\nexcept (*A, B):\n    pass\n",
    });

    try expect_python_version(.py314, &.{
        .source = "try:\n    pass\nexcept (A, *B):\n    pass\n",
        .wanted = "try:\n    pass\nexcept (A, *B):\n    pass\n",
    });
}

test "a python target version refuses a field that a comment leaves open" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "x = (f\"a{x # d}\")\n",
        "x = (f\"a\" f\"{x # d}\")\n",
        "x = [f\"{x # d}\", 1]\n",
        "x = f\"{\n",
    };

    const versions = [_]Formatters.Options.PythonVersion{ .py38, .py310, .py312, .py314 };

    for (versions) |version| {
        const options: Formatters.Options = .{ .python_version = version };
        var formatters: Formatters = undefined;

        try formatters.init(gpa, &capacity_test, .initOne(.python), &options);
        defer formatters.deinit(gpa);

        var out: Buffer = try .init(gpa, 1 << 12);
        defer out.deinit(gpa);

        for (sources) |source| {
            const refused = formatters.format(.of(.python), source, &out);

            try std.testing.expectError(error.SourceInvalid, refused);
        }
    }
}

test "a python 3.8 target leaves multi-item with headers bare and wraps before as" {
    const a45 = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
    const b45 = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
    const multi_bare = "with " ++ a45 ++ ", " ++ b45 ++ ":\n    pass\n";
    const multi_wrapped = "with (\n    " ++ a45 ++ ",\n    " ++ b45 ++ ",\n):\n    pass\n";
    const async_bare = "async def f():\n    async with " ++ a45 ++ ", " ++ b45 ++
        ":\n        pass\n";
    const async_wrapped = "async def f():\n    async with (\n        " ++ a45 ++ ",\n        " ++
        b45 ++ ",\n    ):\n        pass\n";

    try expect_python_version(.py38, &.{ .source = multi_bare, .wanted = multi_bare });
    try expect_python_version(.py39, &.{ .source = multi_bare, .wanted = multi_wrapped });
    try expect_python_version(.py310, &.{ .source = multi_bare, .wanted = multi_wrapped });
    try expect_python_version(.py38, &.{ .source = async_bare, .wanted = async_bare });
    try expect_python_version(.py39, &.{ .source = async_bare, .wanted = async_wrapped });

    const single_as_in = "with " ++ a45 ++ " + " ++ b45 ++ " as x:\n    pass\n";
    const single_as_py38 = "with (\n    " ++ a45 ++ "\n    + " ++ b45 ++ "\n) as x:\n    pass\n";

    try expect_python_version(.py38, &.{ .source = single_as_in, .wanted = single_as_py38 });

    const single_as_py39 = "with (\n    " ++ a45 ++ "\n    + " ++ b45 ++ " as x\n):\n    pass\n";

    try expect_python_version(.py39, &.{ .source = single_as_in, .wanted = single_as_py39 });

    try expect_python_version(.py38, &.{
        .source = "with (a, b):\n    pass\n",
        .wanted = "with a, b:\n    pass\n",
    });

    try expect_python_version(.py39, &.{
        .source = "with (a, b):\n    pass\n",
        .wanted = "with a, b:\n    pass\n",
    });
}

test "Formatters preserves markup CRLF and honors line_ending options" {
    const gpa = std.testing.allocator;
    const crlf_in = "<div>\r\n<p>x</p>\r\n</div>\r\n";
    const crlf_out = "<div>\r\n    <p>x</p>\r\n</div>\r\n";
    const lf_in = "<div>\n<p>x</p>\n</div>\n";
    const lf_out = "<div>\n    <p>x</p>\n</div>\n";
    var out: Buffer = try .init(gpa, 1 << 12);
    defer out.deinit(gpa);

    var auto: Formatters = undefined;

    try auto.init(gpa, &capacity_test, .initOne(.markup), &.{});
    defer auto.deinit(gpa);

    try auto.format(.of(.markup), crlf_in, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    try auto.format(.of(.markup), lf_in, &out);
    try std.testing.expectEqualStrings(lf_out, out.const_slice());

    var forced_crlf: Formatters = undefined;

    try forced_crlf.init(
        gpa,
        &capacity_test,
        .initOne(.markup),
        &.{ .line_ending = .carriage_return_line_feed },
    );

    defer forced_crlf.deinit(gpa);

    try forced_crlf.format(.of(.markup), lf_in, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    var forced_lf: Formatters = undefined;

    try forced_lf.init(gpa, &capacity_test, .initOne(.markup), &.{ .line_ending = .line_feed });
    defer forced_lf.deinit(gpa);

    try forced_lf.format(.of(.markup), crlf_in, &out);
    try std.testing.expectEqualStrings(lf_out, out.const_slice());
}

test "Formatters defaults Rust to 100 columns and preserves CRLF line endings" {
    const gpa = std.testing.allocator;

    const wide_rust = "fn main() {\n" ++
        "    let result = some_function_name(first_argument_value, second_argument_value, " ++
        "third_arg);\n" ++
        "}\n";

    const narrow_rust = "fn main() {\n" ++
        "    let result =\n" ++
        "        some_function_name(first_argument_value, second_argument_value, third_arg);\n" ++
        "}\n";

    const wide_python = "result = some_function_name(" ++
        "first_argument_value, second_argument_value, third_argument_v)\n";

    const wrapped_python = "result = some_function_name(\n" ++
        "    first_argument_value, second_argument_value, third_argument_v\n" ++
        ")\n";

    var out: Buffer = try .init(gpa, 1 << 12);
    defer out.deinit(gpa);

    var defaults: Formatters = undefined;

    try defaults.init(gpa, &capacity_test, .initMany(&.{ .python, .rust }), &.{});
    defer defaults.deinit(gpa);

    try defaults.format(.of(.rust), wide_rust, &out);
    try std.testing.expectEqualStrings(wide_rust, out.const_slice());

    try defaults.format(.of(.python), wide_python, &out);
    try std.testing.expectEqualStrings(wrapped_python, out.const_slice());

    var narrow: Formatters = undefined;

    try narrow.init(gpa, &capacity_test, .initOne(.rust), &.{ .line_width = 88 });
    defer narrow.deinit(gpa);

    try narrow.format(.of(.rust), wide_rust, &out);
    try std.testing.expectEqualStrings(narrow_rust, out.const_slice());

    const crlf_in = "fn main() {\r\n    let x=1;\r\n}\r\n";
    const crlf_out = "fn main() {\r\n    let x = 1;\r\n}\r\n";
    const lf_in = "fn main() {\n    let x=1;\n}\n";
    const lf_out = "fn main() {\n    let x = 1;\n}\n";

    try defaults.format(.of(.rust), crlf_in, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());
    try defaults.format(.of(.rust), crlf_out, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    try defaults.format(.of(.rust), lf_in, &out);
    try std.testing.expectEqualStrings(lf_out, out.const_slice());

    var forced_crlf: Formatters = undefined;

    try forced_crlf.init(
        gpa,
        &capacity_test,
        .initOne(.rust),
        &.{ .line_ending = .carriage_return_line_feed },
    );

    defer forced_crlf.deinit(gpa);

    try forced_crlf.format(.of(.rust), lf_in, &out);
    try std.testing.expectEqualStrings(crlf_out, out.const_slice());

    var forced_lf: Formatters = undefined;

    try forced_lf.init(gpa, &capacity_test, .initOne(.rust), &.{ .line_ending = .line_feed });
    defer forced_lf.deinit(gpa);

    try forced_lf.format(.of(.rust), crlf_in, &out);
    try std.testing.expectEqualStrings(lf_out, out.const_slice());
}

test "a python source whose comment rides a call is formatted until it settles" {
    var held: TestFormatted = undefined;

    try held.init(.initOne(.python));
    defer held.deinit();

    const argument: [80]u8 = @splat('d');
    const source = "assert d, (foo  # c\n(" ++ argument ++ "))\n";
    const wanted = "assert d, foo(  # c\n    " ++ argument ++ "\n)\n";

    try held.format(.python, source);
    try std.testing.expectEqualStrings(wanted, held.out.const_slice());

    try held.format(.python, wanted);
    try std.testing.expectEqualStrings(wanted, held.out.const_slice());
}

test "a rust source is checked under the edition it was parsed with" {
    const bound = "type A = dyn  B;\ntype C = dyn(D);\ntype E = dyn::F;\n";

    const named = "fn f() {\n" ++
        "  let gen  = 1;\n" ++
        "  m!(gen ,  a);\n" ++
        "}\n" ++
        "\n" ++
        "macro_rules! n {\n" ++
        "    () => { let  gen = 2; };\n" ++
        "}\n";

    const named_wanted = "fn f() {\n" ++
        "    let gen = 1;\n" ++
        "    m!(gen, a);\n" ++
        "}\n" ++
        "\n" ++
        "macro_rules! n {\n" ++
        "    () => {\n" ++
        "        let gen = 2;\n" ++
        "    };\n" ++
        "}\n";

    const cases = [_]struct { Edition, []const u8, []const u8 }{
        .{ .r2015, bound, "type A = dyn B;\ntype C = dyn (D);\ntype E = dyn::F;\n" },
        .{ .r2015, named, named_wanted },
        .{ .r2021, bound, "type A = dyn B;\ntype C = dyn (D);\ntype E = dyn ::F;\n" },
        .{ .r2021, named, named_wanted },
    };

    var held: TestFormatted = undefined;

    try held.init(.initOne(.rust));
    defer held.deinit();

    const edition = &held.formatters.fronts.options.rust_edition;

    for (&cases) |case| {
        edition.* = case[0];

        try held.format(.rust, case[1]);
        try std.testing.expectEqualStrings(case[2], held.out.const_slice());
    }

    edition.* = .r2024;

    try std.testing.expectError(error.SourceInvalid, held.format(.rust, named));
}

test "an odin source keeps the line ending of its first line throughout" {
    const returned = "package p\r\n" ++
        "\r\n" ++
        "/*\r\n" ++
        "block\r\n" ++
        "*/\r\n" ++
        "main :: proc() {\r\n" ++
        "\tx := `a\r\nb`\r\n" ++
        "}\r\n";

    const returned_wanted = "package p\r\n" ++
        "\r\n" ++
        "/*\r\n" ++
        "block\r\n" ++
        "*/\r\n" ++
        "main :: proc() {\r\n" ++
        "    x := `a\r\nb`\r\n" ++
        "}\r\n";

    const plain = "package p\n\nmain :: proc() {\n\tx := 1\n}\n";
    const plain_wanted = "package p\n\nmain :: proc() {\n    x := 1\n}\n";
    var held: TestFormatted = undefined;

    try held.init(.initOne(.odin));
    defer held.deinit();

    for ([_][]const u8{ returned, returned_wanted }) |source| {
        try held.format(.odin, source);
        try std.testing.expectEqualStrings(returned_wanted, held.out.const_slice());
    }

    for ([_][]const u8{ plain, plain_wanted }) |source| {
        try held.format(.odin, source);
        try std.testing.expectEqualStrings(plain_wanted, held.out.const_slice());
    }
}
