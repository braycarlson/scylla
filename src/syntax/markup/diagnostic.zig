const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;

pub const Diagnostic = struct {
    is_recovered: bool = false,
    kind: Kind,
    name: Span,
    span: Span,

    pub const Kind = enum {
        duplicate_attribute,
        empty_close_tag,
        empty_template_tag,
        empty_template_variable,
        end_tag_with_attributes,
        end_tag_with_trailing_solidus,
        invalid_character_reference,
        invalid_comment,
        invalid_doctype,
        invalid_input_character,
        invalid_tag_arguments,
        invalid_tag_name,
        invalid_template_variable,
        misplaced_extends,
        missing_attribute_value,
        missing_intermediate,
        missing_whitespace_between_attributes,
        repeated_block_name,
        repeated_extends,
        self_closing_non_void,
        source_too_large,
        tag_not_allowed,
        unclosed_element,
        unexpected_character_in_attribute_name,
        unexpected_character_in_unquoted_attribute_value,
        unexpected_close_tag,
        unexpected_doctype,
        unexpected_equals_before_attribute_name,
        unexpected_open_tag,
        unexpected_solidus_in_tag,
        unexpected_table_text,
        unexpected_text,
        unmatched_closer,
        unmatched_intermediate,
        unmatched_opener,
        unterminated_attribute_value,
        unterminated_html_comment,
        unterminated_tag,
        unterminated_template_comment,
        unterminated_template_tag,
        unterminated_template_variable,

        pub fn title(kind: Kind) []const u8 {
            const held = switch (kind) {
                .duplicate_attribute => "DuplicateAttribute",
                .empty_close_tag => "EmptyCloseTag",
                .empty_template_tag => "EmptyTemplateTag",
                .empty_template_variable => "EmptyTemplateVariable",
                .end_tag_with_attributes => "EndTagWithAttributes",
                .end_tag_with_trailing_solidus => "EndTagWithTrailingSolidus",
                .invalid_character_reference => "InvalidCharacterReference",
                .invalid_comment => "InvalidComment",
                .invalid_doctype => "InvalidDoctype",
                .invalid_input_character => "InvalidInputCharacter",
                .invalid_tag_arguments => "InvalidTagArguments",
                .invalid_tag_name => "InvalidTagName",
                .invalid_template_variable => "InvalidTemplateVariable",
                .misplaced_extends => "MisplacedExtends",
                .missing_attribute_value => "MissingAttributeValue",
                .missing_intermediate => "MissingIntermediate",
                .missing_whitespace_between_attributes => "MissingWhitespaceBetweenAttributes",
                .repeated_block_name => "RepeatedBlockName",
                .repeated_extends => "RepeatedExtends",
                .self_closing_non_void => "SelfClosingNonVoid",
                .source_too_large => "SourceTooLarge",
                .tag_not_allowed => "TagNotAllowed",
                .unclosed_element => "UnclosedElement",
                .unexpected_character_in_attribute_name => "UnexpectedCharacterInAttributeName",
                .unexpected_character_in_unquoted_attribute_value => "UnexpectedCharacterIn" ++
                    "UnquotedAttributeValue",
                .unexpected_close_tag => "UnexpectedCloseTag",
                .unexpected_doctype => "UnexpectedDoctype",
                .unexpected_equals_before_attribute_name => "UnexpectedEqualsBeforeAttributeName",
                .unexpected_open_tag => "UnexpectedOpenTag",
                .unexpected_solidus_in_tag => "UnexpectedSolidusInTag",
                .unexpected_table_text => "UnexpectedTableText",
                .unexpected_text => "UnexpectedText",
                .unmatched_closer => "UnmatchedCloser",
                .unmatched_intermediate => "UnmatchedIntermediate",
                .unmatched_opener => "UnmatchedOpener",
                .unterminated_attribute_value => "UnterminatedAttributeValue",
                .unterminated_html_comment => "UnterminatedHTMLComment",
                .unterminated_tag => "UnterminatedTag",
                .unterminated_template_comment => "UnterminatedTemplateComment",
                .unterminated_template_tag => "UnterminatedTemplateTag",
                .unterminated_template_variable => "UnterminatedTemplateVariable",
            };

            assert(held.len > 0);
            assert(std.ascii.isUpper(held[0]));

            return held;
        }
    };

    pub fn is_blocking(diagnostics: []const Diagnostic) bool {
        assert(diagnostics.len <= std.math.maxInt(u32));

        for (diagnostics) |*held| {
            if (!held.is_recovered) return true;
        }

        return false;
    }
};
