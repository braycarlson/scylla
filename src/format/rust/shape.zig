const std = @import("std");
const assert = std.debug.assert;

pub const Config = struct {
    array_width: u32,
    attribute_width: u32,
    call_width: u32,
    chain_width: u32,
    choice_width: u32,
    hard_tabs: bool,
    let_else_width: u32,
    literal_width: u32,
    margin: u32 = 0,
    width_max: u32,
    tab_spaces: u32,
    variant_width: u32,

    pub const Limits = struct {
        hard_tabs: bool,
        width_max: u32,
        tab_spaces: u32,
    };

    pub fn init(limits: Limits) Config {
        assert(limits.width_max > 0);
        assert(limits.width_max < width_unlimited);
        assert(limits.tab_spaces > 0);

        const tenths = tenths_of(limits.width_max);

        assert(tenths >= tenths_default);

        return .{
            .array_width = scaled(.{ .tenths = tenths, .width = 60 }),
            .attribute_width = scaled(.{ .tenths = tenths, .width = 70 }),
            .call_width = scaled(.{ .tenths = tenths, .width = 60 }),
            .chain_width = scaled(.{ .tenths = tenths, .width = 60 }),
            .choice_width = scaled(.{ .tenths = tenths, .width = 50 }),
            .hard_tabs = limits.hard_tabs,
            .let_else_width = scaled(.{ .tenths = tenths, .width = 50 }),
            .literal_width = scaled(.{ .tenths = tenths, .width = 18 }),
            .width_max = limits.width_max,
            .tab_spaces = limits.tab_spaces,
            .variant_width = scaled(.{ .tenths = tenths, .width = 35 }),
        };
    }

    pub fn resized(config: *const Config, width_max: u32) Config {
        assert(width_max > 0);
        assert(config.valid());

        var held: Config = .init(.{
            .hard_tabs = config.hard_tabs,
            .width_max = width_max,
            .tab_spaces = config.tab_spaces,
        });

        held.margin = config.margin;

        return held;
    }

    pub fn valid(config: *const Config) bool {
        if (config.width_max == 0) return false;
        if (config.width_max >= width_unlimited) return false;
        return config.tab_spaces > 0;
    }
};

pub const Indent = struct {
    alignment: u32,
    block: u32,

    pub const empty: Indent = .{ .alignment = 0, .block = 0 };

    pub fn block_only(indent: Indent) Indent {
        assert(indent.valid());

        return .{ .alignment = 0, .block = indent.block };
    }

    pub fn deeper(indent: Indent, config: *const Config) Indent {
        assert(indent.valid());
        assert(config.valid());

        return .{ .alignment = indent.alignment, .block = indent.block + config.tab_spaces };
    }

    pub fn of_width(config: *const Config, held: u32) Indent {
        assert(config.valid());
        assert(held < width_unlimited);

        if (!config.hard_tabs) return .{ .alignment = 0, .block = held };

        const alignment = held % config.tab_spaces;

        assert(alignment <= held);

        return .{ .alignment = alignment, .block = held - alignment };
    }

    pub fn shallower(indent: Indent, config: *const Config) Indent {
        assert(indent.valid());
        assert(config.valid());

        if (indent.block < config.tab_spaces) return indent.block_only();

        return .{ .alignment = indent.alignment, .block = indent.block - config.tab_spaces };
    }

    pub fn valid(indent: Indent) bool {
        if (indent.block > width_unlimited) return false;
        return indent.alignment <= width_unlimited;
    }

    pub fn width(indent: Indent) u32 {
        assert(indent.valid());

        const held = indent.block + indent.alignment;

        assert(held >= indent.block);

        return held;
    }
};

pub const Shape = struct {
    indent: Indent,
    offset: u32,
    width: u32,

    pub fn block(shape: Shape) Shape {
        assert(shape.valid());

        return .{
            .indent = shape.indent.block_only(),
            .offset = shape.offset,
            .width = shape.width,
        };
    }

    pub fn block_indent(shape: Shape, delta: u32) Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        if (shape.indent.alignment == 0) {
            return .{
                .indent = .{ .alignment = 0, .block = shape.indent.block + delta },
                .offset = 0,
                .width = shape.width,
            };
        }

        const alignment = shape.indent.alignment + delta;

        return .{
            .indent = .{ .alignment = alignment, .block = shape.indent.block },
            .offset = alignment,
            .width = shape.width,
        };
    }

    pub fn block_left(shape: Shape, delta: u32) error{Unfit}!Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return shape.block_indent(delta).sub_width(delta);
    }

    pub fn indented(indent: Indent, config: *const Config) Shape {
        assert(indent.valid());
        assert(config.valid());

        return .{
            .indent = indent,
            .offset = indent.alignment,
            .width = config.width_max -| indent.width(),
        };
    }

    pub fn infinite(shape: Shape) Shape {
        assert(shape.valid());

        return .{ .indent = shape.indent, .offset = shape.offset, .width = width_infinite };
    }

    pub fn legacy(held: u32, indent: Indent) Shape {
        assert(held <= width_unlimited);
        assert(indent.valid());

        return .{ .indent = indent, .offset = indent.alignment, .width = held };
    }

    pub fn offset_added(shape: Shape, delta: u32) Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return .{ .indent = shape.indent, .offset = shape.offset + delta, .width = shape.width };
    }

    pub fn offset_left(shape: Shape, delta: u32) error{Unfit}!Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return shape.offset_left_fit(delta) orelse error.Unfit;
    }

    pub fn offset_left_fit(shape: Shape, delta: u32) ?Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return shape.offset_added(delta).sub_width_fit(delta);
    }

    pub fn overhead(shape: Shape, config: *const Config) u32 {
        assert(shape.valid());
        assert(config.valid());

        const held = config.width_max -| (shape.used_width() + shape.width);

        assert(held <= config.width_max);

        return held;
    }

    pub fn shrink_left(shape: Shape, delta: u32) error{Unfit}!Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        if (delta > shape.width) return error.Unfit;

        return .{
            .indent = .{
                .alignment = shape.indent.alignment + delta,
                .block = shape.indent.block,
            },
            .offset = shape.offset + delta,
            .width = shape.width - delta,
        };
    }

    pub fn sub_width(shape: Shape, delta: u32) error{Unfit}!Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return shape.sub_width_fit(delta) orelse error.Unfit;
    }

    pub fn sub_width_fit(shape: Shape, delta: u32) ?Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        if (delta > shape.width) return null;

        return shape.sub_width_most(delta);
    }

    pub fn sub_width_most(shape: Shape, delta: u32) Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        return .{ .indent = shape.indent, .offset = shape.offset, .width = shape.width -| delta };
    }

    pub fn used_width(shape: Shape) u32 {
        assert(shape.valid());

        const held = shape.indent.block + shape.offset;

        assert(held >= shape.offset);

        return held;
    }

    pub fn valid(shape: Shape) bool {
        if (!shape.indent.valid()) return false;
        if (shape.offset > width_unlimited) return false;
        return shape.width <= width_unlimited;
    }

    pub fn visual_indent(shape: Shape, delta: u32) Shape {
        assert(shape.valid());
        assert(delta <= width_unlimited);

        const alignment = shape.offset + delta;

        assert(alignment >= delta);

        return .{
            .indent = .{ .alignment = alignment, .block = shape.indent.block },
            .offset = alignment,
            .width = shape.width,
        };
    }

    pub fn with_width(shape: Shape, held: u32) Shape {
        assert(shape.valid());
        assert(held <= width_unlimited);

        return .{ .indent = shape.indent, .offset = shape.offset, .width = held };
    }

    pub fn with_width_max(shape: Shape, config: *const Config) Shape {
        assert(shape.valid());
        assert(config.valid());

        return .{
            .indent = shape.indent,
            .offset = shape.offset,
            .width = config.width_max -| shape.indent.width(),
        };
    }
};

pub const comment_width: u32 = 80;
const tenths_default: u32 = 10;
const width_default: u32 = 100;
pub const width_infinite: u32 = 8_096;
pub const width_unlimited: u32 = 1 << 24;

fn scaled(options: struct { tenths: u32, width: u32 }) u32 {
    assert(options.width > 0);
    assert(options.tenths >= tenths_default);

    const held = @divFloor(options.width * options.tenths + tenths_default / 2, tenths_default);

    assert(held >= options.width);

    return held;
}

fn tenths_of(width_max: u32) u32 {
    assert(width_max > 0);
    assert(width_max < width_unlimited);

    if (width_max <= width_default) return tenths_default;

    const step = @divFloor(width_default, tenths_default);
    const held = @divFloor(width_max + @divFloor(step, 2), step);

    assert(held >= tenths_default);

    return held;
}
