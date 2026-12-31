const std = @import("std");
const assert = std.debug.assert;
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Charmap = @import("../../text.zig").charmap.Charmap;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
pub const Chinese = @import("encoding/chinese.zig").Chinese;
pub const Japanese = @import("encoding/japanese.zig").Japanese;
pub const Korean = @import("encoding/korean.zig").Korean;
pub const SingleByte = @import("encoding/charmap.zig").SingleByte;
pub const Special = @import("encoding/special.zig").Special;

pub const Codec = union(enum) {
    ascii,
    charmap: Charmap,
    chinese: Chinese,
    invalid,
    japanese: Japanese,
    korean: Korean,
    single_byte: SingleByte,
    special: Special,
    unsupported,
    utf_8,
};

pub const Declaration = struct {
    codec: Codec,
    name: Span,
};

pub const DecodeError = Charmap.DecodeError || NullError || UnsupportedError;
pub const EncodeError = Charmap.EncodeError || UnsupportedError;
pub const NullError = error{NullByte};
pub const UnsupportedError = error{EncodingUnsupported};

const Alias = struct {
    codec: Codec,
    since: PythonVersion = .py38,
};

const Normal = enum {
    latin_1,
    other,
    utf_8,
};

const Spec = union(enum) {
    code,
    comment,
    named: Span,
};

const cookie_lines_max: u32 = 2;
const latin_names = [_][]const u8{ "iso-8859-1", "iso-latin-1", "latin-1" };
const latin_prefixes = [_][]const u8{ "iso-8859-1-", "iso-latin-1-", "latin-1-" };
const name_length_max: u32 = 64;
const normal_length_max: u32 = 12;

const aliases = std.StaticStringMap(Alias).initComptime(.{
    .{ "1125", Alias{ .codec = .{ .single_byte = .cp1125 } } },
    .{ "1250", Alias{ .codec = .{ .charmap = .cp1250 } } },
    .{ "1251", Alias{ .codec = .{ .charmap = .cp1251 } } },
    .{ "1252", Alias{ .codec = .{ .charmap = .cp1252 } } },
    .{ "1253", Alias{ .codec = .{ .charmap = .cp1253 } } },
    .{ "1254", Alias{ .codec = .{ .charmap = .cp1254 } } },
    .{ "1255", Alias{ .codec = .{ .charmap = .cp1255 } } },
    .{ "1256", Alias{ .codec = .{ .charmap = .cp1256 } } },
    .{ "1257", Alias{ .codec = .{ .charmap = .cp1257 } } },
    .{ "1258", Alias{ .codec = .{ .charmap = .cp1258 } } },
    .{ "437", Alias{ .codec = .{ .single_byte = .cp437 } } },
    .{ "646", Alias{ .codec = .ascii } },
    .{ "775", Alias{ .codec = .{ .single_byte = .cp775 } } },
    .{ "850", Alias{ .codec = .{ .single_byte = .cp850 } } },
    .{ "852", Alias{ .codec = .{ .single_byte = .cp852 } } },
    .{ "855", Alias{ .codec = .{ .single_byte = .cp855 } } },
    .{ "857", Alias{ .codec = .{ .single_byte = .cp857 } } },
    .{ "858", Alias{ .codec = .{ .single_byte = .cp858 } } },
    .{ "860", Alias{ .codec = .{ .single_byte = .cp860 } } },
    .{ "861", Alias{ .codec = .{ .single_byte = .cp861 } } },
    .{ "862", Alias{ .codec = .{ .single_byte = .cp862 } } },
    .{ "863", Alias{ .codec = .{ .single_byte = .cp863 } } },
    .{ "864", Alias{ .codec = .{ .single_byte = .cp864 } } },
    .{ "865", Alias{ .codec = .{ .single_byte = .cp865 } } },
    .{ "866", Alias{ .codec = .{ .single_byte = .cp866 } } },
    .{ "869", Alias{ .codec = .{ .single_byte = .cp869 } } },
    .{ "874", Alias{ .codec = .{ .single_byte = .cp874 }, .since = .py314 } },
    .{ "8859", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "932", Alias{ .codec = .{ .japanese = .cp932 } } },
    .{ "936", Alias{ .codec = .{ .chinese = .gbk } } },
    .{ "949", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "950", Alias{ .codec = .{ .chinese = .cp950 } } },
    .{ "ansi_x3.4_1968", Alias{ .codec = .ascii } },
    .{ "ansi_x3.4_1986", Alias{ .codec = .ascii } },
    .{ "ansi_x3_4_1968", Alias{ .codec = .ascii } },
    .{ "arabic", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "asmo_708", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "big5_hkscs", Alias{ .codec = .{ .chinese = .big5hkscs } } },
    .{ "big5_tw", Alias{ .codec = .{ .chinese = .big5 } } },
    .{ "ccsid00858", Alias{ .codec = .{ .single_byte = .cp858 }, .since = .py315 } },
    .{ "chinese", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "cp00858", Alias{ .codec = .{ .single_byte = .cp858 }, .since = .py313 } },
    .{ "cp1051", Alias{ .codec = .{ .single_byte = .hp_roman8 } } },
    .{ "cp1361", Alias{ .codec = .{ .korean = .johab } } },
    .{ "cp154", Alias{ .codec = .{ .single_byte = .ptcp154 } } },
    .{ "cp367", Alias{ .codec = .ascii } },
    .{ "cp65001", Alias{ .codec = .utf_8 } },
    .{ "cp819", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "cp866u", Alias{ .codec = .{ .single_byte = .cp1125 } } },
    .{ "cp936", Alias{ .codec = .{ .chinese = .gbk } } },
    .{ "cp_gr", Alias{ .codec = .{ .single_byte = .cp869 } } },
    .{ "cp_is", Alias{ .codec = .{ .single_byte = .cp861 } } },
    .{ "csascii", Alias{ .codec = .ascii } },
    .{ "csbig5", Alias{ .codec = .{ .chinese = .big5 } } },
    .{ "csbig5hkscs", Alias{ .codec = .{ .chinese = .big5hkscs }, .since = .py315 } },
    .{ "cseuckr", Alias{ .codec = .{ .korean = .euc_kr }, .since = .py314 } },
    .{ "cseucpkdfmtjapanese", Alias{ .codec = .{ .japanese = .euc_jp }, .since = .py315 } },
    .{ "csgb18030", Alias{ .codec = .{ .chinese = .gb18030 }, .since = .py315 } },
    .{ "csgb2312", Alias{ .codec = .{ .chinese = .gb2312 }, .since = .py315 } },
    .{ "csgbk", Alias{ .codec = .{ .chinese = .gbk }, .since = .py315 } },
    .{ "cshproman8", Alias{ .codec = .{ .single_byte = .hp_roman8 }, .since = .py315 } },
    .{ "csibm00858", Alias{ .codec = .{ .single_byte = .cp858 }, .since = .py313 } },
    .{ "csibm855", Alias{ .codec = .{ .single_byte = .cp855 } } },
    .{ "csibm857", Alias{ .codec = .{ .single_byte = .cp857 } } },
    .{ "csibm858", Alias{ .codec = .{ .single_byte = .cp858 } } },
    .{ "csibm860", Alias{ .codec = .{ .single_byte = .cp860 } } },
    .{ "csibm861", Alias{ .codec = .{ .single_byte = .cp861 } } },
    .{ "csibm863", Alias{ .codec = .{ .single_byte = .cp863 } } },
    .{ "csibm864", Alias{ .codec = .{ .single_byte = .cp864 } } },
    .{ "csibm865", Alias{ .codec = .{ .single_byte = .cp865 } } },
    .{ "csibm866", Alias{ .codec = .{ .single_byte = .cp866 } } },
    .{ "csibm869", Alias{ .codec = .{ .single_byte = .cp869 } } },
    .{ "csiso2022jp", Alias{ .codec = .{ .japanese = .iso2022_jp } } },
    .{ "csiso2022jp2", Alias{ .codec = .{ .japanese = .iso2022_jp_2 }, .since = .py315 } },
    .{ "csiso2022kr", Alias{ .codec = .{ .korean = .iso2022_kr } } },
    .{ "csiso58gb231280", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "csiso885913", Alias{ .codec = .{ .charmap = .iso8859_13 }, .since = .py315 } },
    .{ "csiso885914", Alias{ .codec = .{ .charmap = .iso8859_14 }, .since = .py315 } },
    .{ "csiso885915", Alias{ .codec = .{ .charmap = .iso8859_15 }, .since = .py315 } },
    .{ "csiso885916", Alias{ .codec = .{ .charmap = .iso8859_16 }, .since = .py315 } },
    .{ "csiso88598e", Alias{ .codec = .{ .charmap = .iso8859_8 }, .since = .py315 } },
    .{ "csiso88598i", Alias{ .codec = .{ .charmap = .iso8859_8 }, .since = .py315 } },
    .{ "csisolatin1", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "csisolatin2", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "csisolatin3", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "csisolatin4", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "csisolatin5", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "csisolatin6", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "csisolatinarabic", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "csisolatincyrillic", Alias{ .codec = .{ .charmap = .iso8859_5 } } },
    .{ "csisolatingreek", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "csisolatinhebrew", Alias{ .codec = .{ .charmap = .iso8859_8 } } },
    .{ "cskoi8r", Alias{ .codec = .{ .single_byte = .koi8_r } } },
    .{ "cskoi8u", Alias{ .codec = .{ .single_byte = .koi8_u }, .since = .py315 } },
    .{ "csksc56011987", Alias{ .codec = .{ .korean = .cp949 }, .since = .py315 } },
    .{ "cskz1048", Alias{ .codec = .{ .single_byte = .kz1048 }, .since = .py315 } },
    .{ "csmacintosh", Alias{ .codec = .{ .single_byte = .mac_roman }, .since = .py315 } },
    .{ "cspc775baltic", Alias{ .codec = .{ .single_byte = .cp775 } } },
    .{ "cspc850multilingual", Alias{ .codec = .{ .single_byte = .cp850 } } },
    .{ "cspc862latinhebrew", Alias{ .codec = .{ .single_byte = .cp862 } } },
    .{ "cspc8codepage437", Alias{ .codec = .{ .single_byte = .cp437 } } },
    .{ "cspcp852", Alias{ .codec = .{ .single_byte = .cp852 } } },
    .{ "csptcp154", Alias{ .codec = .{ .single_byte = .ptcp154 } } },
    .{ "csshiftjis", Alias{ .codec = .{ .japanese = .shift_jis } } },
    .{ "cstis620", Alias{ .codec = .{ .single_byte = .tis_620 }, .since = .py315 } },
    .{ "csunicode11utf7", Alias{ .codec = .{ .special = .utf_7 }, .since = .py315 } },
    .{ "csutf7", Alias{ .codec = .{ .special = .utf_7 }, .since = .py315 } },
    .{ "csutf8", Alias{ .codec = .utf_8, .since = .py315 } },
    .{ "cswindows1250", Alias{ .codec = .{ .charmap = .cp1250 }, .since = .py315 } },
    .{ "cswindows1251", Alias{ .codec = .{ .charmap = .cp1251 }, .since = .py315 } },
    .{ "cswindows1252", Alias{ .codec = .{ .charmap = .cp1252 }, .since = .py315 } },
    .{ "cswindows1253", Alias{ .codec = .{ .charmap = .cp1253 }, .since = .py315 } },
    .{ "cswindows1254", Alias{ .codec = .{ .charmap = .cp1254 }, .since = .py315 } },
    .{ "cswindows1255", Alias{ .codec = .{ .charmap = .cp1255 }, .since = .py315 } },
    .{ "cswindows1256", Alias{ .codec = .{ .charmap = .cp1256 }, .since = .py315 } },
    .{ "cswindows1257", Alias{ .codec = .{ .charmap = .cp1257 }, .since = .py315 } },
    .{ "cswindows1258", Alias{ .codec = .{ .charmap = .cp1258 }, .since = .py315 } },
    .{ "cswindows31j", Alias{ .codec = .{ .japanese = .cp932 }, .since = .py315 } },
    .{ "cswindows874", Alias{ .codec = .{ .single_byte = .cp874 }, .since = .py315 } },
    .{ "cyrillic", Alias{ .codec = .{ .charmap = .iso8859_5 } } },
    .{ "cyrillic_asian", Alias{ .codec = .{ .single_byte = .ptcp154 } } },
    .{ "ecma_114", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "ecma_118", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "elot_928", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "euc_cn", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "euc_jis2004", Alias{ .codec = .{ .japanese = .euc_jis_2004 } } },
    .{ "euccn", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "eucgb2312_cn", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "eucjis2004", Alias{ .codec = .{ .japanese = .euc_jis_2004 } } },
    .{ "eucjisx0213", Alias{ .codec = .{ .japanese = .euc_jisx0213 } } },
    .{ "eucjp", Alias{ .codec = .{ .japanese = .euc_jp } } },
    .{ "euckr", Alias{ .codec = .{ .korean = .euc_kr } } },
    .{ "gb18030_2000", Alias{ .codec = .{ .chinese = .gb18030 } } },
    .{ "gb2312_1980", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "gb2312_80", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "gb_2312_80", Alias{ .codec = .{ .chinese = .gb2312 }, .since = .py315 } },
    .{ "greek", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "greek8", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "hebrew", Alias{ .codec = .{ .charmap = .iso8859_8 } } },
    .{ "hkscs", Alias{ .codec = .{ .chinese = .big5hkscs } } },
    .{ "hz_gb", Alias{ .codec = .{ .chinese = .hz } } },
    .{ "hz_gb_2312", Alias{ .codec = .{ .chinese = .hz } } },
    .{ "hzgb", Alias{ .codec = .{ .chinese = .hz } } },
    .{ "ibm00858", Alias{ .codec = .{ .single_byte = .cp858 }, .since = .py313 } },
    .{ "ibm1051", Alias{ .codec = .{ .single_byte = .hp_roman8 } } },
    .{ "ibm1125", Alias{ .codec = .{ .single_byte = .cp1125 } } },
    .{ "ibm367", Alias{ .codec = .ascii } },
    .{ "ibm437", Alias{ .codec = .{ .single_byte = .cp437 } } },
    .{ "ibm775", Alias{ .codec = .{ .single_byte = .cp775 } } },
    .{ "ibm819", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "ibm850", Alias{ .codec = .{ .single_byte = .cp850 } } },
    .{ "ibm852", Alias{ .codec = .{ .single_byte = .cp852 } } },
    .{ "ibm855", Alias{ .codec = .{ .single_byte = .cp855 } } },
    .{ "ibm857", Alias{ .codec = .{ .single_byte = .cp857 } } },
    .{ "ibm858", Alias{ .codec = .{ .single_byte = .cp858 } } },
    .{ "ibm860", Alias{ .codec = .{ .single_byte = .cp860 } } },
    .{ "ibm861", Alias{ .codec = .{ .single_byte = .cp861 } } },
    .{ "ibm862", Alias{ .codec = .{ .single_byte = .cp862 } } },
    .{ "ibm863", Alias{ .codec = .{ .single_byte = .cp863 } } },
    .{ "ibm864", Alias{ .codec = .{ .single_byte = .cp864 } } },
    .{ "ibm865", Alias{ .codec = .{ .single_byte = .cp865 } } },
    .{ "ibm866", Alias{ .codec = .{ .single_byte = .cp866 } } },
    .{ "ibm869", Alias{ .codec = .{ .single_byte = .cp869 } } },
    .{ "iso2022jp", Alias{ .codec = .{ .japanese = .iso2022_jp } } },
    .{ "iso2022jp_1", Alias{ .codec = .{ .japanese = .iso2022_jp_1 } } },
    .{ "iso2022jp_2", Alias{ .codec = .{ .japanese = .iso2022_jp_2 } } },
    .{ "iso2022jp_2004", Alias{ .codec = .{ .japanese = .iso2022_jp_2004 } } },
    .{ "iso2022jp_3", Alias{ .codec = .{ .japanese = .iso2022_jp_3 } } },
    .{ "iso2022jp_ext", Alias{ .codec = .{ .japanese = .iso2022_jp_extension } } },
    .{ "iso2022kr", Alias{ .codec = .{ .korean = .iso2022_kr } } },
    .{ "iso646_us", Alias{ .codec = .ascii } },
    .{ "iso8859", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "iso8859_1", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "iso_2022_jp", Alias{ .codec = .{ .japanese = .iso2022_jp } } },
    .{ "iso_2022_jp_1", Alias{ .codec = .{ .japanese = .iso2022_jp_1 } } },
    .{ "iso_2022_jp_2", Alias{ .codec = .{ .japanese = .iso2022_jp_2 } } },
    .{ "iso_2022_jp_2004", Alias{ .codec = .{ .japanese = .iso2022_jp_2004 } } },
    .{ "iso_2022_jp_3", Alias{ .codec = .{ .japanese = .iso2022_jp_3 } } },
    .{ "iso_2022_jp_ext", Alias{ .codec = .{ .japanese = .iso2022_jp_extension } } },
    .{ "iso_2022_kr", Alias{ .codec = .{ .korean = .iso2022_kr } } },
    .{ "iso_646.irv_1991", Alias{ .codec = .ascii } },
    .{ "iso_8859_1", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "iso_8859_10", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "iso_8859_10_1992", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "iso_8859_11", Alias{ .codec = .{ .charmap = .iso8859_11 } } },
    .{ "iso_8859_11_2001", Alias{ .codec = .{ .charmap = .iso8859_11 } } },
    .{ "iso_8859_13", Alias{ .codec = .{ .charmap = .iso8859_13 } } },
    .{ "iso_8859_14", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "iso_8859_14_1998", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "iso_8859_15", Alias{ .codec = .{ .charmap = .iso8859_15 } } },
    .{ "iso_8859_16", Alias{ .codec = .{ .charmap = .iso8859_16 } } },
    .{ "iso_8859_16_2001", Alias{ .codec = .{ .charmap = .iso8859_16 } } },
    .{ "iso_8859_1_1987", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "iso_8859_2", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "iso_8859_2_1987", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "iso_8859_3", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "iso_8859_3_1988", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "iso_8859_4", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "iso_8859_4_1988", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "iso_8859_5", Alias{ .codec = .{ .charmap = .iso8859_5 } } },
    .{ "iso_8859_5_1988", Alias{ .codec = .{ .charmap = .iso8859_5 } } },
    .{ "iso_8859_6", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "iso_8859_6_1987", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "iso_8859_7", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "iso_8859_7_1987", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "iso_8859_8", Alias{ .codec = .{ .charmap = .iso8859_8 } } },
    .{ "iso_8859_8_1988", Alias{ .codec = .{ .charmap = .iso8859_8 } } },
    .{ "iso_8859_8_e", Alias{ .codec = .{ .charmap = .iso8859_8 }, .since = .py314 } },
    .{ "iso_8859_8_i", Alias{ .codec = .{ .charmap = .iso8859_8 }, .since = .py314 } },
    .{ "iso_8859_9", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "iso_8859_9_1989", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "iso_celtic", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "iso_ir_100", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "iso_ir_101", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "iso_ir_109", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "iso_ir_110", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "iso_ir_126", Alias{ .codec = .{ .charmap = .iso8859_7 } } },
    .{ "iso_ir_127", Alias{ .codec = .{ .charmap = .iso8859_6 } } },
    .{ "iso_ir_138", Alias{ .codec = .{ .charmap = .iso8859_8 } } },
    .{ "iso_ir_144", Alias{ .codec = .{ .charmap = .iso8859_5 } } },
    .{ "iso_ir_148", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "iso_ir_149", Alias{ .codec = .{ .korean = .cp949 }, .since = .py315 } },
    .{ "iso_ir_157", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "iso_ir_166", Alias{ .codec = .{ .single_byte = .tis_620 } } },
    .{ "iso_ir_199", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "iso_ir_226", Alias{ .codec = .{ .charmap = .iso8859_16 } } },
    .{ "iso_ir_58", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "iso_ir_6", Alias{ .codec = .ascii } },
    .{ "jisx0213", Alias{ .codec = .{ .japanese = .euc_jis_2004 } } },
    .{ "korean", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ks_c_5601", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ks_c_5601_1987", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ks_c_5601_1989", Alias{ .codec = .{ .korean = .cp949 }, .since = .py315 } },
    .{ "ks_x_1001", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ksc5601", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ksc_5601", Alias{ .codec = .{ .korean = .cp949 }, .since = .py315 } },
    .{ "ksx1001", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "kz_1048", Alias{ .codec = .{ .single_byte = .kz1048 } } },
    .{ "l1", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "l10", Alias{ .codec = .{ .charmap = .iso8859_16 } } },
    .{ "l2", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "l3", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "l4", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "l5", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "l6", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "l7", Alias{ .codec = .{ .charmap = .iso8859_13 } } },
    .{ "l8", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "l9", Alias{ .codec = .{ .charmap = .iso8859_15 } } },
    .{ "latin", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "latin1", Alias{ .codec = .{ .charmap = .latin_1 } } },
    .{ "latin10", Alias{ .codec = .{ .charmap = .iso8859_16 } } },
    .{ "latin2", Alias{ .codec = .{ .charmap = .iso8859_2 } } },
    .{ "latin3", Alias{ .codec = .{ .charmap = .iso8859_3 } } },
    .{ "latin4", Alias{ .codec = .{ .charmap = .iso8859_4 } } },
    .{ "latin5", Alias{ .codec = .{ .charmap = .iso8859_9 } } },
    .{ "latin6", Alias{ .codec = .{ .charmap = .iso8859_10 } } },
    .{ "latin7", Alias{ .codec = .{ .charmap = .iso8859_13 } } },
    .{ "latin8", Alias{ .codec = .{ .charmap = .iso8859_14 } } },
    .{ "latin9", Alias{ .codec = .{ .charmap = .iso8859_15 } } },
    .{ "latin_10", Alias{ .codec = .{ .charmap = .iso8859_16 }, .since = .py315 } },
    .{ "latin_2", Alias{ .codec = .{ .charmap = .iso8859_2 }, .since = .py315 } },
    .{ "latin_3", Alias{ .codec = .{ .charmap = .iso8859_3 }, .since = .py315 } },
    .{ "latin_4", Alias{ .codec = .{ .charmap = .iso8859_4 }, .since = .py315 } },
    .{ "latin_5", Alias{ .codec = .{ .charmap = .iso8859_9 }, .since = .py315 } },
    .{ "latin_6", Alias{ .codec = .{ .charmap = .iso8859_10 }, .since = .py315 } },
    .{ "latin_7", Alias{ .codec = .{ .charmap = .iso8859_13 }, .since = .py315 } },
    .{ "latin_8", Alias{ .codec = .{ .charmap = .iso8859_14 }, .since = .py315 } },
    .{ "latin_9", Alias{ .codec = .{ .charmap = .iso8859_15 }, .since = .py315 } },
    .{ "mac", Alias{ .codec = .{ .single_byte = .mac_roman }, .since = .py315 } },
    .{ "mac_centeuro", Alias{ .codec = .{ .single_byte = .mac_latin2 } } },
    .{ "maccentraleurope", Alias{ .codec = .{ .single_byte = .mac_latin2 } } },
    .{ "maccyrillic", Alias{ .codec = .{ .single_byte = .mac_cyrillic } } },
    .{ "macgreek", Alias{ .codec = .{ .single_byte = .mac_greek } } },
    .{ "maciceland", Alias{ .codec = .{ .single_byte = .mac_iceland } } },
    .{ "macintosh", Alias{ .codec = .{ .single_byte = .mac_roman } } },
    .{ "maclatin2", Alias{ .codec = .{ .single_byte = .mac_latin2 } } },
    .{ "macroman", Alias{ .codec = .{ .single_byte = .mac_roman } } },
    .{ "macturkish", Alias{ .codec = .{ .single_byte = .mac_turkish } } },
    .{ "ms1361", Alias{ .codec = .{ .korean = .johab } } },
    .{ "ms874", Alias{ .codec = .{ .single_byte = .cp874 }, .since = .py314 } },
    .{ "ms932", Alias{ .codec = .{ .japanese = .cp932 } } },
    .{ "ms936", Alias{ .codec = .{ .chinese = .gbk } } },
    .{ "ms949", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ms950", Alias{ .codec = .{ .chinese = .cp950 } } },
    .{ "ms_kanji", Alias{ .codec = .{ .japanese = .cp932 } } },
    .{ "mskanji", Alias{ .codec = .{ .japanese = .cp932 } } },
    .{ "pc_multilingual_850_euro", Alias{ .codec = .{ .single_byte = .cp858 }, .since = .py313 } },
    .{ "pt154", Alias{ .codec = .{ .single_byte = .ptcp154 } } },
    .{ "r8", Alias{ .codec = .{ .single_byte = .hp_roman8 } } },
    .{ "rk1048", Alias{ .codec = .{ .single_byte = .kz1048 } } },
    .{ "roman8", Alias{ .codec = .{ .single_byte = .hp_roman8 } } },
    .{ "ruscii", Alias{ .codec = .{ .single_byte = .cp1125 } } },
    .{ "s_jis", Alias{ .codec = .{ .japanese = .shift_jis } } },
    .{ "s_jis_2004", Alias{ .codec = .{ .japanese = .shift_jis_2004 } } },
    .{ "s_jisx0213", Alias{ .codec = .{ .japanese = .shift_jisx0213 } } },
    .{ "shiftjis", Alias{ .codec = .{ .japanese = .shift_jis } } },
    .{ "shiftjis2004", Alias{ .codec = .{ .japanese = .shift_jis_2004 } } },
    .{ "shiftjisx0213", Alias{ .codec = .{ .japanese = .shift_jisx0213 } } },
    .{ "sjis", Alias{ .codec = .{ .japanese = .shift_jis } } },
    .{ "sjis_2004", Alias{ .codec = .{ .japanese = .shift_jis_2004 } } },
    .{ "sjisx0213", Alias{ .codec = .{ .japanese = .shift_jisx0213 } } },
    .{ "strk1048_2002", Alias{ .codec = .{ .single_byte = .kz1048 } } },
    .{ "thai", Alias{ .codec = .{ .charmap = .iso8859_11 } } },
    .{ "tis620", Alias{ .codec = .{ .single_byte = .tis_620 } } },
    .{ "tis_620_0", Alias{ .codec = .{ .single_byte = .tis_620 } } },
    .{ "tis_620_2529_0", Alias{ .codec = .{ .single_byte = .tis_620 } } },
    .{ "tis_620_2529_1", Alias{ .codec = .{ .single_byte = .tis_620 } } },
    .{ "u7", Alias{ .codec = .{ .special = .utf_7 } } },
    .{ "u8", Alias{ .codec = .utf_8 } },
    .{ "u_jis", Alias{ .codec = .{ .japanese = .euc_jp } } },
    .{ "uhc", Alias{ .codec = .{ .korean = .cp949 } } },
    .{ "ujis", Alias{ .codec = .{ .japanese = .euc_jp } } },
    .{ "unicode_1_1_utf_7", Alias{ .codec = .{ .special = .utf_7 } } },
    .{ "us", Alias{ .codec = .ascii } },
    .{ "us_ascii", Alias{ .codec = .ascii } },
    .{ "utf", Alias{ .codec = .utf_8 } },
    .{ "utf7", Alias{ .codec = .{ .special = .utf_7 } } },
    .{ "utf8", Alias{ .codec = .utf_8 } },
    .{ "utf8_sig", Alias{ .codec = .utf_8, .since = .py315 } },
    .{ "utf8_ucs2", Alias{ .codec = .utf_8 } },
    .{ "utf8_ucs4", Alias{ .codec = .utf_8 } },
    .{ "windows_1250", Alias{ .codec = .{ .charmap = .cp1250 } } },
    .{ "windows_1251", Alias{ .codec = .{ .charmap = .cp1251 } } },
    .{ "windows_1252", Alias{ .codec = .{ .charmap = .cp1252 } } },
    .{ "windows_1253", Alias{ .codec = .{ .charmap = .cp1253 } } },
    .{ "windows_1254", Alias{ .codec = .{ .charmap = .cp1254 } } },
    .{ "windows_1255", Alias{ .codec = .{ .charmap = .cp1255 } } },
    .{ "windows_1256", Alias{ .codec = .{ .charmap = .cp1256 } } },
    .{ "windows_1257", Alias{ .codec = .{ .charmap = .cp1257 } } },
    .{ "windows_1258", Alias{ .codec = .{ .charmap = .cp1258 } } },
    .{ "windows_31j", Alias{ .codec = .{ .japanese = .cp932 }, .since = .py313 } },
    .{ "windows_874", Alias{ .codec = .{ .single_byte = .cp874 }, .since = .py314 } },
    .{ "windows_936", Alias{ .codec = .{ .chinese = .gbk }, .since = .py315 } },
    .{ "x_mac_japanese", Alias{ .codec = .{ .japanese = .shift_jis } } },
    .{ "x_mac_korean", Alias{ .codec = .{ .korean = .euc_kr } } },
    .{ "x_mac_simp_chinese", Alias{ .codec = .{ .chinese = .gb2312 } } },
    .{ "x_mac_trad_chinese", Alias{ .codec = .{ .chinese = .big5 } } },
});

const modules = std.StaticStringMap(Codec).initComptime(.{
    .{ "ascii", .ascii },
    .{ "big5", Codec{ .chinese = .big5 } },
    .{ "big5hkscs", Codec{ .chinese = .big5hkscs } },
    .{ "charmap", Codec{ .charmap = .latin_1 } },
    .{ "cp1006", Codec{ .single_byte = .cp1006 } },
    .{ "cp1125", Codec{ .single_byte = .cp1125 } },
    .{ "cp1250", Codec{ .charmap = .cp1250 } },
    .{ "cp1251", Codec{ .charmap = .cp1251 } },
    .{ "cp1252", Codec{ .charmap = .cp1252 } },
    .{ "cp1253", Codec{ .charmap = .cp1253 } },
    .{ "cp1254", Codec{ .charmap = .cp1254 } },
    .{ "cp1255", Codec{ .charmap = .cp1255 } },
    .{ "cp1256", Codec{ .charmap = .cp1256 } },
    .{ "cp1257", Codec{ .charmap = .cp1257 } },
    .{ "cp1258", Codec{ .charmap = .cp1258 } },
    .{ "cp437", Codec{ .single_byte = .cp437 } },
    .{ "cp720", Codec{ .single_byte = .cp720 } },
    .{ "cp737", Codec{ .single_byte = .cp737 } },
    .{ "cp775", Codec{ .single_byte = .cp775 } },
    .{ "cp850", Codec{ .single_byte = .cp850 } },
    .{ "cp852", Codec{ .single_byte = .cp852 } },
    .{ "cp855", Codec{ .single_byte = .cp855 } },
    .{ "cp856", Codec{ .single_byte = .cp856 } },
    .{ "cp857", Codec{ .single_byte = .cp857 } },
    .{ "cp858", Codec{ .single_byte = .cp858 } },
    .{ "cp860", Codec{ .single_byte = .cp860 } },
    .{ "cp861", Codec{ .single_byte = .cp861 } },
    .{ "cp862", Codec{ .single_byte = .cp862 } },
    .{ "cp863", Codec{ .single_byte = .cp863 } },
    .{ "cp864", Codec{ .single_byte = .cp864 } },
    .{ "cp865", Codec{ .single_byte = .cp865 } },
    .{ "cp866", Codec{ .single_byte = .cp866 } },
    .{ "cp869", Codec{ .single_byte = .cp869 } },
    .{ "cp874", Codec{ .single_byte = .cp874 } },
    .{ "cp932", Codec{ .japanese = .cp932 } },
    .{ "cp949", Codec{ .korean = .cp949 } },
    .{ "cp950", Codec{ .chinese = .cp950 } },
    .{ "euc_jis_2004", Codec{ .japanese = .euc_jis_2004 } },
    .{ "euc_jisx0213", Codec{ .japanese = .euc_jisx0213 } },
    .{ "euc_jp", Codec{ .japanese = .euc_jp } },
    .{ "euc_kr", Codec{ .korean = .euc_kr } },
    .{ "gb18030", Codec{ .chinese = .gb18030 } },
    .{ "gb2312", Codec{ .chinese = .gb2312 } },
    .{ "gbk", Codec{ .chinese = .gbk } },
    .{ "hp_roman8", Codec{ .single_byte = .hp_roman8 } },
    .{ "hz", Codec{ .chinese = .hz } },
    .{ "idna", Codec{ .special = .idna } },
    .{ "iso2022_jp", Codec{ .japanese = .iso2022_jp } },
    .{ "iso2022_jp_1", Codec{ .japanese = .iso2022_jp_1 } },
    .{ "iso2022_jp_2", Codec{ .japanese = .iso2022_jp_2 } },
    .{ "iso2022_jp_2004", Codec{ .japanese = .iso2022_jp_2004 } },
    .{ "iso2022_jp_3", Codec{ .japanese = .iso2022_jp_3 } },
    .{ "iso2022_jp_ext", Codec{ .japanese = .iso2022_jp_extension } },
    .{ "iso2022_kr", Codec{ .korean = .iso2022_kr } },
    .{ "iso8859_10", Codec{ .charmap = .iso8859_10 } },
    .{ "iso8859_11", Codec{ .charmap = .iso8859_11 } },
    .{ "iso8859_13", Codec{ .charmap = .iso8859_13 } },
    .{ "iso8859_14", Codec{ .charmap = .iso8859_14 } },
    .{ "iso8859_15", Codec{ .charmap = .iso8859_15 } },
    .{ "iso8859_16", Codec{ .charmap = .iso8859_16 } },
    .{ "iso8859_2", Codec{ .charmap = .iso8859_2 } },
    .{ "iso8859_3", Codec{ .charmap = .iso8859_3 } },
    .{ "iso8859_4", Codec{ .charmap = .iso8859_4 } },
    .{ "iso8859_5", Codec{ .charmap = .iso8859_5 } },
    .{ "iso8859_6", Codec{ .charmap = .iso8859_6 } },
    .{ "iso8859_7", Codec{ .charmap = .iso8859_7 } },
    .{ "iso8859_8", Codec{ .charmap = .iso8859_8 } },
    .{ "iso8859_9", Codec{ .charmap = .iso8859_9 } },
    .{ "johab", Codec{ .korean = .johab } },
    .{ "koi8_r", Codec{ .single_byte = .koi8_r } },
    .{ "koi8_t", Codec{ .single_byte = .koi8_t } },
    .{ "koi8_u", Codec{ .single_byte = .koi8_u } },
    .{ "kz1048", Codec{ .single_byte = .kz1048 } },
    .{ "latin_1", Codec{ .charmap = .latin_1 } },
    .{ "mac_arabic", Codec{ .single_byte = .mac_arabic } },
    .{ "mac_croatian", Codec{ .single_byte = .mac_croatian } },
    .{ "mac_cyrillic", Codec{ .single_byte = .mac_cyrillic } },
    .{ "mac_farsi", Codec{ .single_byte = .mac_farsi } },
    .{ "mac_greek", Codec{ .single_byte = .mac_greek } },
    .{ "mac_iceland", Codec{ .single_byte = .mac_iceland } },
    .{ "mac_latin2", Codec{ .single_byte = .mac_latin2 } },
    .{ "mac_roman", Codec{ .single_byte = .mac_roman } },
    .{ "mac_romanian", Codec{ .single_byte = .mac_romanian } },
    .{ "mac_turkish", Codec{ .single_byte = .mac_turkish } },
    .{ "palmos", Codec{ .single_byte = .palmos } },
    .{ "ptcp154", Codec{ .single_byte = .ptcp154 } },
    .{ "raw_unicode_escape", Codec{ .special = .raw_unicode_escape } },
    .{ "shift_jis", Codec{ .japanese = .shift_jis } },
    .{ "shift_jis_2004", Codec{ .japanese = .shift_jis_2004 } },
    .{ "shift_jisx0213", Codec{ .japanese = .shift_jisx0213 } },
    .{ "tis_620", Codec{ .single_byte = .tis_620 } },
    .{ "unicode_escape", Codec{ .special = .unicode_escape } },
    .{ "utf_7", Codec{ .special = .utf_7 } },
    .{ "utf_8", .utf_8 },
    .{ "utf_8_sig", .utf_8 },
});

pub fn declaration(source: []const u8) Declaration {
    assert(source.len <= std.math.maxInt(u32));

    return declaration_for(source, .py314);
}

pub fn declaration_for(source: []const u8, version: PythonVersion) Declaration {
    assert(source.len <= std.math.maxInt(u32));

    const marked = scan.mark_width(source) > 0;
    var start = scan.mark_width(source);

    for (0..cookie_lines_max) |_| {
        if (start >= source.len) break;

        const end = line_end(source, start);

        switch (specification_of(source[start..end])) {
            .code => break,
            .comment => {},
            .named => |named| {
                const name = named.shifted(start);

                return .{
                    .codec = named_codec(name.text(source), marked, version),
                    .name = name,
                };
            },
        }

        start = end + scan.line_break_width(source, end);
    }

    return .{ .codec = .utf_8, .name = .empty };
}

pub fn decode(buffer: *Buffer) DecodeError!void {
    assert(buffer.count() <= buffer.capacity());

    return decode_for(buffer, .py314);
}

pub fn decode_for(buffer: *Buffer, version: PythonVersion) DecodeError!void {
    assert(buffer.count() <= buffer.capacity());

    const bytes = buffer.const_slice();
    if (null_at(bytes) != null) return error.NullByte;

    const declared = declaration_for(bytes, version);

    switch (declared.codec) {
        .ascii => if (ascii_invalid(bytes) != null) return error.ByteUndefined,
        .charmap => |charmap| try charmap.decode(buffer),
        .chinese => |chinese| try chinese.decode(buffer),
        .invalid, .unsupported => return error.EncodingUnsupported,
        .japanese => |japanese| try japanese.decode(buffer),
        .korean => |korean| try korean.decode(buffer),
        .single_byte => |single_byte| try single_byte.decode(buffer),
        .special => |special| try special.decode(buffer, version),
        .utf_8 => if (is_strict(bytes, declared)) {
            if (utf_8_invalid(bytes) != null) return error.ByteUndefined;
        },
    }
}

pub fn decodes_strictly(source: []const u8, version: PythonVersion) bool {
    assert(source.len <= std.math.maxInt(u32));

    const declared = declaration_for(source, version);

    assert(declared.name.end() <= source.len);

    return is_strict(source, declared);
}

pub fn encode(buffer: *Buffer) EncodeError!void {
    assert(buffer.count() <= buffer.capacity());

    return encode_for(buffer, .py314);
}

pub fn encode_for(buffer: *Buffer, version: PythonVersion) EncodeError!void {
    assert(buffer.count() <= buffer.capacity());

    switch (declaration_for(buffer.const_slice(), version).codec) {
        .ascii => if (ascii_invalid(buffer.const_slice()) != null) return error.CharacterUndefined,
        .charmap => |charmap| try charmap.encode(buffer),
        .chinese => |chinese| try chinese.encode(buffer),
        .invalid, .unsupported => return error.EncodingUnsupported,
        .japanese => |japanese| try japanese.encode(buffer),
        .korean => |korean| try korean.encode(buffer),
        .single_byte => |single_byte| try single_byte.encode(buffer),
        .special => |special| try special.encode(buffer),
        .utf_8 => {},
    }
}

pub fn null_at(source: []const u8) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    const index = std.mem.findScalar(u8, source, 0) orelse return null;
    const offset: u32 = @intCast(index);

    assert(source[offset] == 0);

    return offset;
}

pub fn origins(text: []const u8) Charmap.Origins {
    assert(text.len <= std.math.maxInt(u32));

    return origins_for(text, .py314);
}

pub fn origins_for(text: []const u8, version: PythonVersion) Charmap.Origins {
    assert(text.len <= std.math.maxInt(u32));

    const charmap: ?Charmap = switch (declaration_for(text, version).codec) {
        .ascii, .chinese, .invalid, .japanese, .korean, .special, .unsupported, .utf_8 => null,
        .charmap => |held| held,
        .single_byte => .latin_1,
    };

    return .init(text, charmap);
}

pub fn rejected(source: []const u8) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    return rejected_for(source, .py314);
}

pub fn rejected_for(source: []const u8, version: PythonVersion) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    if (null_at(source)) |held| return held;

    const offset = switch (declaration_for(source, version).codec) {
        .ascii => ascii_invalid(source),
        .charmap,
        .chinese,
        .japanese,
        .korean,
        .single_byte,
        .special,
        .utf_8,
        => utf_8_invalid(source),
        .invalid, .unsupported => null,
    };

    if (offset) |held| assert(held < source.len);

    return offset;
}

pub fn undefined_at(source: []const u8) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    return undefined_at_for(source, .py314);
}

pub fn undefined_at_for(source: []const u8, version: PythonVersion) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    const declared = declaration_for(source, version);

    const offset = switch (declared.codec) {
        .ascii => ascii_invalid(source),
        .charmap => |charmap| charmap.undefined_at(source),
        .chinese => |chinese| chinese.undefined_at(source),
        .invalid, .unsupported => null,
        .japanese => |japanese| japanese.undefined_at(source),
        .korean => |korean| korean.undefined_at(source),
        .single_byte => |single_byte| single_byte.undefined_at(source),
        .special => |special| special.undefined_at(source, version),
        .utf_8 => if (is_strict(source, declared)) utf_8_invalid(source) else null,
    };

    if (offset) |held| assert(held < source.len);

    return offset;
}

fn is_strict(source: []const u8, declared: Declaration) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(declared.name.end() <= source.len);

    return switch (declared.codec) {
        .ascii => true,
        .utf_8 => declared.name.length > 0 and normal_of(declared.name.text(source)) != .utf_8,
        .charmap,
        .chinese,
        .invalid,
        .japanese,
        .korean,
        .single_byte,
        .special,
        .unsupported,
        => false,
    };
}

fn specification_of(line: []const u8) Spec {
    assert(line.len <= std.math.maxInt(u32));

    const hash = std.mem.findNone(u8, line, " \t\x0c") orelse return .comment;
    if (line[hash] != '#') return .code;

    var position = hash;

    for (0..line.len) |_| {
        const found = std.mem.findPos(u8, line, position, "coding") orelse break;

        position = found + 1;

        const after = found + "coding".len;
        if (after >= line.len) break;
        if (std.mem.findScalar(u8, ":=", line[after]) == null) continue;

        const begin = std.mem.findNonePos(u8, line, after + 1, " \t") orelse line.len;
        var end = begin;

        while (end < line.len) : (end += 1) {
            if (!is_name_byte(line[end])) break;
        }

        if (end == begin) continue;

        assert(begin < end);
        assert(end <= line.len);

        return .{ .named = .between(.{ .start = @intCast(begin), .stop = @intCast(end) }) };
    }

    return .comment;
}

fn is_name_byte(byte: u8) bool {
    if (std.ascii.isAlphanumeric(byte)) return true;
    return byte == '-' or byte == '_' or byte == '.';
}

fn named_codec(name: []const u8, marked: bool, version: PythonVersion) Codec {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    const normal = normal_of(name);

    if (normal == .utf_8) return .utf_8;
    if (marked) return .invalid;
    if (normal == .latin_1) return .{ .charmap = .latin_1 };

    return codec_of(name, version) orelse .invalid;
}

fn normal_of(name: []const u8) Normal {
    assert(name.len > 0);

    var buffer: [normal_length_max]u8 = undefined;
    const length = @min(name.len, normal_length_max);

    for (name[0..length], buffer[0..length]) |byte, *lowered| {
        lowered.* = if (byte == '_') '-' else std.ascii.toLower(byte);
    }

    const head = buffer[0..length];

    if (std.mem.eql(u8, head, "utf-8")) return .utf_8;
    if (std.mem.startsWith(u8, head, "utf-8-")) return .utf_8;

    for (latin_names) |spelled| {
        if (std.mem.eql(u8, head, spelled)) return .latin_1;
    }

    for (latin_prefixes) |prefix| {
        if (std.mem.startsWith(u8, head, prefix)) return .latin_1;
    }

    return .other;
}

fn codec_of(name: []const u8, version: PythonVersion) ?Codec {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    var buffer: [name_length_max]u8 = undefined;
    var dotless_buffer: [name_length_max]u8 = undefined;
    const normalized = normalize(name, &buffer) orelse return null;
    const dotless = dotless_buffer[0..normalized.len];

    for (normalized, dotless) |byte, *replaced| replaced.* = if (byte == '.') '_' else byte;

    return alias_of(normalized, version) orelse
        alias_of(dotless, version) orelse
        modules.get(normalized);
}

fn alias_of(name: []const u8, version: PythonVersion) ?Codec {
    assert(name.len <= name_length_max);

    const entry = aliases.get(name) orelse return null;
    if (!version.at_least(entry.since)) return null;

    assert(version.at_least(entry.since));

    return entry.codec;
}

fn normalize(name: []const u8, buffer: *[name_length_max]u8) ?[]const u8 {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    var length: u32 = 0;
    var punctuated = false;

    for (name) |byte| {
        const kept = std.ascii.isAlphanumeric(byte) or byte == '.';

        if (!kept) {
            punctuated = length > 0;

            continue;
        }

        const needed: u32 = if (punctuated) 2 else 1;
        if (length + needed > buffer.len) return null;

        if (punctuated) {
            buffer[length] = '_';
            length += 1;
        }

        buffer[length] = std.ascii.toLower(byte);
        length += 1;
        punctuated = false;
    }

    assert(length <= buffer.len);
    assert(length <= name.len);

    return buffer[0..length];
}

fn ascii_invalid(source: []const u8) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    for (source, 0..) |byte, index| {
        if (byte < 0x80) continue;

        const offset: u32 = @intCast(index);

        assert(source[offset] >= 0x80);

        return offset;
    }

    return null;
}

fn utf_8_invalid(source: []const u8) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < source.len) {
        const scalar = unicode.decode(source, offset) orelse return offset;

        assert(scalar.width > 0);

        offset += scalar.width;
    }

    assert(offset == source.len);

    return null;
}

fn line_end(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    const end: u32 = @intCast(std.mem.findAnyPos(u8, source, start, "\n\r") orelse source.len);

    assert(end >= start);

    return end;
}

test "a declaration names its codec and the span that spells it" {
    const vim = "#!/usr/bin/env python\n# vim: set fileencoding=cp1252 :\nname = 1\n";

    const named = [_]struct { codec: Codec, name: []const u8, source: []const u8 }{
        .{ .codec = .{ .charmap = .latin_1 }, .name = "latin-1", .source = "# coding: latin-1\n" },
        .{ .codec = .{ .charmap = .iso8859_15 }, .name = "L9", .source = "#coding=L9" },
        .{ .codec = .{ .charmap = .cp1252 }, .name = "cp1252", .source = vim },
        .{ .codec = .utf_8, .name = "UTF-8", .source = "\xef\xbb\xbf# coding: UTF-8\n" },
        .{ .codec = .ascii, .name = "us-ascii", .source = "# \xff\n# coding: us-ascii\n" },
        .{
            .codec = .{ .japanese = .shift_jis },
            .name = "shift_jis",
            .source = "# coding: shift_jis\n",
        },
        .{
            .codec = .{ .japanese = .shift_jis },
            .name = "x-mac-japanese",
            .source = "# coding: x-mac-japanese",
        },
        .{ .codec = .invalid, .name = "not-a-codec", .source = "# coding: not-a-codec\n" },
        .{ .codec = .invalid, .name = "latin-1", .source = "\xef\xbb\xbf# coding: latin-1\n" },
        .{ .codec = .invalid, .name = "rot13", .source = "# coding: rot13\n" },
    };

    for (named) |case| {
        const found = declaration(case.source);

        try std.testing.expectEqual(case.codec, found.codec);
        try std.testing.expectEqualStrings(case.name, found.name.text(case.source));
    }

    const unnamed = [_][]const u8{
        "",
        "name = 1\n",
        "name = 1\n# coding: latin-1\nother = 1\n",
        "\n\n# coding: latin-1\nname = 1\n",
        "# coding latin-1\nname = 1\n",
    };

    for (unnamed) |source| {
        const found = declaration(source);

        try std.testing.expectEqual(Codec.utf_8, found.codec);
        try std.testing.expectEqual(0, found.name.length);
    }
}

test "a byte the declared encoding does not define is found where CPython reports it" {
    const vim = "#!/usr/bin/python\n# vim: set fileencoding=windows-1252 :\nx = '\x9d'\n";
    const crlf = "# coding: cp1252\r\n\r\n# \xe9\r\nx = '\x8d'\r\n";

    const samples = [_]struct { position: u32, source: []const u8, start: u32 }{
        .{ .position = 22, .source = "# coding: cp1252\nx = '\x81'\n", .start = 22 },
        .{ .position = 31, .source = "# coding: cp1252\ncaf\xe9 = 1\nx = '\x81'\n", .start = 31 },
        .{ .position = 2, .source = "# \x81\n# coding: cp1252\nx = 1\n", .start = 2 },
        .{ .position = 24, .source = "# coding: cp1252\r\nx = '\xe9\xe9\x81'\r\n", .start = 25 },
        .{ .position = 27, .source = crlf, .start = 30 },
        .{ .position = 62, .source = vim, .start = 62 },
        .{ .position = 27, .source = "# coding: iso-8859-7\nx = '\xe1\xae'\n", .start = 27 },
        .{ .position = 23, .source = "# coding: iso8859_11\n# \xdb\n", .start = 23 },
        .{ .position = 22, .source = "# coding: arabic\nx = '\xa1'\n", .start = 22 },
        .{ .position = 23, .source = "# coding: hebrew\nx = '\xe0\xff'\n", .start = 23 },
        .{ .position = 22, .source = "# coding: cp1253\nx = '\xaa'\n", .start = 22 },
        .{ .position = 22, .source = "# coding: latin3\nx = '\xa5'\n", .start = 22 },
        .{ .position = 21, .source = "# coding: ascii\nx = '\xe9'\n", .start = 21 },
        .{ .position = 2, .source = "# \xe9\n# coding: us-ascii\nx = 1\n", .start = 2 },
        .{ .position = 25, .source = "# coding: shift_jis\nx = '\x82'\n", .start = 25 },
    };

    for (samples) |sample| {
        errdefer std.debug.print("\"{f}\"\n", .{std.zig.fmtString(sample.source)});

        const offset = undefined_at(sample.source) orelse return error.TestExpectedOffset;
        const pairs = std.mem.count(u8, sample.source[0..offset], "\r\n");

        try std.testing.expectEqual(sample.start, offset);
        try std.testing.expectEqual(sample.position, offset - pairs);
    }

    const decoded = [_][]const u8{
        "# coding: latin-1\nx = '\x81\xff'\n",
        "# coding: cp1256\nx = '\x81\xff'\n",
        "# coding: utf-8\nx = '\x81'\n",
        "# coding: shift_jis\nx = '\x82\xa0'\n",
    };

    for (decoded) |source| try std.testing.expectEqual(null, undefined_at(source));
}

test "a coding name longer than 64 bytes normalizes before lookup" {
    const dashes: [64]u8 = @splat('-');
    const underscores: [64]u8 = @splat('_');
    const letters: [70]u8 = @splat('a');
    var buffer: [256]u8 = undefined;

    const cases = [_]struct { codec: Codec, name: []const u8 }{
        .{ .codec = .{ .charmap = .cp1252 }, .name = "cp1252" },
        .{ .codec = .{ .charmap = .latin_1 }, .name = "latin1" },
        .{ .codec = .{ .charmap = .latin_1 }, .name = "cp819" },
        .{ .codec = .{ .charmap = .iso8859_15 }, .name = "iso8859_15" },
        .{ .codec = .{ .charmap = .cp1250 }, .name = "windows-1250" },
        .{ .codec = .{ .charmap = .iso8859_2 }, .name = "iso-8859-2" },
        .{ .codec = .ascii, .name = "ascii" },
        .{ .codec = .ascii, .name = "us-ascii" },
        .{ .codec = .{ .charmap = .latin_1 }, .name = "l1" },
        .{ .codec = .{ .charmap = .latin_1 }, .name = "8859" },
    };

    for (cases) |case| {
        const trailing = try std.mem.print(&buffer, "# coding: {s}{s}\n", .{
            case.name,
            &underscores,
        });

        try std.testing.expectEqual(case.codec, declaration(trailing).codec);

        const leading = try std.mem.print(&buffer, "# coding: {s}{s}\n", .{
            &dashes,
            case.name,
        });

        try std.testing.expectEqual(case.codec, declaration(leading).codec);
    }

    const spanned = try std.mem.print(&buffer, "# coding: iso{s}8859{s}2\n", .{
        &dashes,
        &underscores,
    });

    try std.testing.expectEqual(Codec{ .charmap = .iso8859_2 }, declaration(spanned).codec);

    const overflowed = try std.mem.print(&buffer, "# coding: {s}\n", .{&letters});

    try std.testing.expectEqual(Codec.invalid, declaration(overflowed).codec);
    try std.testing.expectEqual(Codec.invalid, declaration("# coding: ---\n").codec);
}

test "a codec alias resolves only on Python versions that define it" {
    const cases = [_]struct { codec: Codec, name: []const u8, since: PythonVersion }{
        .{ .codec = .{ .single_byte = .cp858 }, .name = "cp00858", .since = .py313 },
        .{ .codec = .{ .japanese = .cp932 }, .name = "windows-31j", .since = .py313 },
        .{ .codec = .{ .single_byte = .cp874 }, .name = "874", .since = .py314 },
        .{ .codec = .{ .korean = .euc_kr }, .name = "cseuckr", .since = .py314 },
        .{ .codec = .{ .charmap = .iso8859_8 }, .name = "iso-8859-8-e", .since = .py314 },
        .{ .codec = .{ .charmap = .iso8859_8 }, .name = "iso-8859-8-i", .since = .py314 },
        .{ .codec = .{ .charmap = .iso8859_2 }, .name = "latin-2", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_3 }, .name = "latin-3", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_4 }, .name = "latin-4", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_9 }, .name = "latin-5", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_10 }, .name = "latin-6", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_13 }, .name = "latin-7", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_14 }, .name = "latin-8", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_15 }, .name = "latin-9", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_16 }, .name = "latin-10", .since = .py315 },
        .{ .codec = .{ .charmap = .cp1250 }, .name = "cswindows1250", .since = .py315 },
        .{ .codec = .{ .charmap = .cp1258 }, .name = "cswindows1258", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_13 }, .name = "csiso885913", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_16 }, .name = "csiso885916", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_8 }, .name = "csiso88598e", .since = .py315 },
        .{ .codec = .{ .charmap = .iso8859_8 }, .name = "csiso88598i", .since = .py315 },
        .{ .codec = .utf_8, .name = "csutf8", .since = .py315 },
        .{ .codec = .utf_8, .name = "utf8_sig", .since = .py315 },
    };

    var buffer: [64]u8 = undefined;

    for (cases) |case| {
        const source = try std.mem.print(&buffer, "# coding: {s}\nx = 1\n", .{case.name});

        for (std.enums.values(PythonVersion)) |version| {
            const expected: Codec = if (version.at_least(case.since)) case.codec else .invalid;

            try std.testing.expectEqual(expected, declaration_for(source, version).codec);
        }
    }

    try std.testing.expectEqual(
        Codec.invalid,
        declaration_for("\xef\xbb\xbf# coding: csutf8\nx = 1\n", .py315).codec,
    );

    try std.testing.expectEqual(
        Codec.invalid,
        declaration_for("\xef\xbb\xbf# coding: utf8_sig\nx = 1\n", .py315).codec,
    );

    const invalid_bytes = "# coding: latin-2\nx = '\xff'\n";

    try std.testing.expectEqual(@as(?u32, null), rejected_for(invalid_bytes, .py314));
    try std.testing.expectEqual(@as(?u32, 23), rejected_for(invalid_bytes, .py315));
}

test "decode_for decodes version-gated aliases only on versions that define them" {
    var text: Buffer = try .init(std.testing.allocator, 64);
    defer text.deinit(std.testing.allocator);

    try text.push("# coding: latin-2\nx = '\xb1'\n");
    try std.testing.expectError(error.EncodingUnsupported, decode_for(&text, .py314));

    try decode_for(&text, .py315);
    try std.testing.expectEqualStrings("# coding: latin-2\nx = '\u{0105}'\n", text.const_slice());
}

test "every module codec CPython 3.14 compiles decodes clean" {
    var storage: [128]u8 = undefined;
    var header: [64]u8 = undefined;

    for (modules.keys()) |name| {
        const source = try std.mem.print(&header, "# coding: {s}\nx = 1\n", .{name});
        const declared = declaration(source);

        try std.testing.expect(declared.codec != .invalid);
        try std.testing.expect(declared.codec != .unsupported);

        var text: Buffer = .init_storage(&storage);

        try text.push(source);
        try decode(&text);
        try std.testing.expectEqualStrings(source, text.const_slice());
    }
}

test "all 68 newly supported codecs decode non-ASCII payloads as CPython 3.14 does" {
    const samples = [_]struct { expected: []const u8, raw: []const u8 }{
        .{
            .raw = "# coding: big5\na = '\xa4@\xa4G'\n",
            .expected = "# coding: big5\na = '\xe4\xb8\x80\xe4\xba\x8c'\n",
        },
        .{
            .raw = "# coding: big5hkscs\na = '\xa4@\x88b'\n",
            .expected = "# coding: big5hkscs\na = '\xe4\xb8\x80\xc3\x8a\xcc\x84'\n",
        },
        .{
            .raw = "# coding: charmap\na = 'caf\xe9'\n",
            .expected = "# coding: charmap\na = 'caf\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp1006\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp1006\na = '\xc2\x80\xc2\x81\xc2\x82'\n",
        },
        .{
            .raw = "# coding: cp1125\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp1125\na = '\xd0\x90\xd0\x91\xd0\x92'\n",
        },
        .{
            .raw = "# coding: cp437\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp437\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp720\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp720\na = '\xc2\x80\xc2\x81\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp737\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp737\na = '\xce\x91\xce\x92\xce\x93'\n",
        },
        .{
            .raw = "# coding: cp775\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp775\na = '\xc4\x86\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp850\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp850\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp852\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp852\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp855\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp855\na = '\xd1\x92\xd0\x82\xd1\x93'\n",
        },
        .{
            .raw = "# coding: cp856\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp856\na = '\xd7\x90\xd7\x91\xd7\x92'\n",
        },
        .{
            .raw = "# coding: cp857\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp857\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp858\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp858\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp860\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp860\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp861\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp861\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp862\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp862\na = '\xd7\x90\xd7\x91\xd7\x92'\n",
        },
        .{
            .raw = "# coding: cp863\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp863\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp864\na = '%\x80\x81\x82'\n",
            .expected = "# coding: cp864\na = '\xd9\xaa\xc2\xb0\xc2\xb7\xe2\x88\x99'\n",
        },
        .{
            .raw = "# coding: cp865\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp865\na = '\xc3\x87\xc3\xbc\xc3\xa9'\n",
        },
        .{
            .raw = "# coding: cp866\na = '\x80\x81\x82'\n",
            .expected = "# coding: cp866\na = '\xd0\x90\xd0\x91\xd0\x92'\n",
        },
        .{
            .raw = "# coding: cp869\na = '\x86\x88\x89'\n",
            .expected = "# coding: cp869\na = '\xce\x86\xc2\xb7\xc2\xac'\n",
        },
        .{
            .raw = "# coding: cp874\na = '\x80\x85\x91'\n",
            .expected = "# coding: cp874\na = '\xe2\x82\xac\xe2\x80\xa6\xe2\x80\x98'\n",
        },
        .{
            .raw = "# coding: cp932\na = '\x87@\x82\xa0\xb1'\n",
            .expected = "# coding: cp932\na = '\xe2\x91\xa0\xe3\x81\x82\xef\xbd\xb1'\n",
        },
        .{
            .raw = "# coding: cp949\na = '\xb0\xa1\xb3\xaa\xb4\xd9'\n",
            .expected = "# coding: cp949\na = '\xea\xb0\x80\xeb\x82\x98\xeb\x8b\xa4'\n",
        },
        .{
            .raw = "# coding: cp950\na = '\xa3\xe1\xa4@'\n",
            .expected = "# coding: cp950\na = '\xe2\x82\xac\xe4\xb8\x80'\n",
        },
        .{
            .raw = "# coding: euc_jis_2004\na = '\xa4\xa2\x8e\xb1\xcf\xd4'\n",
            .expected = "# coding: euc_jis_2004\na = '\xe3\x81\x82\xef\xbd\xb1\xf0\xa0\xae\x9f'\n",
        },
        .{
            .raw = "# coding: euc_jisx0213\na = '\xa4\xa2\x8e\xb1\x8f\xfd\xbb'\n",
            .expected = "# coding: euc_jisx0213\na = '\xe3\x81\x82\xef\xbd\xb1\xe9\xac\x9d'\n",
        },
        .{
            .raw = "# coding: euc_jp\na = '\xa4\xa2\x8e\xb1\x8f\xb0\xa1'\n",
            .expected = "# coding: euc_jp\na = '\xe3\x81\x82\xef\xbd\xb1\xe4\xb8\x82'\n",
        },
        .{
            .raw = "# coding: euc_kr\na = '\xb0\xa1\xb3\xaa\xb4\xd9'\n",
            .expected = "# coding: euc_kr\na = '\xea\xb0\x80\xeb\x82\x98\xeb\x8b\xa4'\n",
        },
        .{
            .raw = "# coding: gb18030\na = '\xb0\xa1\x900\x810\x810\x810'\n",
            .expected = "# coding: gb18030\na = '\xe5\x95\x8a\xf0\x90\x80\x80\xc2\x80'\n",
        },
        .{
            .raw = "# coding: gb2312\na = '\xb0\xa1\xa1\xa4\xa1\xaa'\n",
            .expected = "# coding: gb2312\na = '\xe5\x95\x8a\xe3\x83\xbb\xe2\x80\x95'\n",
        },
        .{
            .raw = "# coding: gbk\na = '\x81@\xb0\xa1'\n",
            .expected = "# coding: gbk\na = '\xe4\xb8\x82\xe5\x95\x8a'\n",
        },
        .{
            .raw = "# coding: hp_roman8\na = '\x80\x81\x82'\n",
            .expected = "# coding: hp_roman8\na = '\xc2\x80\xc2\x81\xc2\x82'\n",
        },
        .{
            .raw = "# coding: hz\na = '~{0!~}~~'\n",
            .expected = "# coding: hz\na = '\xe5\x95\x8a~'\n",
        },
        .{
            .raw = "# coding: idna\na = 'a.xn--bcher-kva.'\n",
            .expected = "# coding: idna\na = 'a.b\xc3\xbccher.'\n",
        },
        .{
            .raw = "# coding: iso2022_jp\na = '\x1b$B$\"$$$&\x1b(B'\n",
            .expected = "# coding: iso2022_jp\na = '\xe3\x81\x82\xe3\x81\x84\xe3\x81\x86'\n",
        },
        .{
            .raw = "# coding: iso2022_jp_1\na = '\x1b$B$\"\x1b$(D0!\x1b(B'\n",
            .expected = "# coding: iso2022_jp_1\na = '\xe3\x81\x82\xe4\xb8\x82'\n",
        },
        .{
            .raw = "# coding: iso2022_jp_2\na = '\x1b$B$\"\x1b$(D\"B\x1b$(C0!\x1b(B'\n",
            .expected = "# coding: iso2022_jp_2\na = '\xe3\x81\x82\xc2\xa1\xea\xb0\x80'\n",
        },
        .{
            .raw = "# coding: iso2022_jp_2004\na = '\x1b$B$\"\x1b$(QOT\x1b(B'\n",
            .expected = "# coding: iso2022_jp_2004\na = '\xe3\x81\x82\xf0\xa0\xae\x9f'\n",
        },
        .{
            .raw = "# coding: iso2022_jp_3\na = '\x1b$B$\"\x1b$(P!!\x1b(B'\n",
            .expected = "# coding: iso2022_jp_3\na = '\xe3\x81\x82\xf0\xa0\x82\x89'\n",
        },
        .{
            .raw = "# coding: iso2022_jp_ext\na = '\x1b$B$\"\x1b(I1\x1b$(D0!\x1b(B'\n",
            .expected = "# coding: iso2022_jp_ext\na = '\xe3\x81\x82\xef\xbd\xb1\xe4\xb8\x82'\n",
        },
        .{
            .raw = "# coding: iso2022_kr\na = '\x1b$)C\x0e0!3*\x0f'\n",
            .expected = "# coding: iso2022_kr\na = '\xea\xb0\x80\xeb\x82\x98'\n",
        },
        .{
            .raw = "# coding: johab\na = '\x88a\x90a\x94a'\n",
            .expected = "# coding: johab\na = '\xea\xb0\x80\xeb\x82\x98\xeb\x8b\xa4'\n",
        },
        .{
            .raw = "# coding: koi8_r\na = '\x80\x81\x82'\n",
            .expected = "# coding: koi8_r\na = '\xe2\x94\x80\xe2\x94\x82\xe2\x94\x8c'\n",
        },
        .{
            .raw = "# coding: koi8_t\na = '\x80\x81\x82'\n",
            .expected = "# coding: koi8_t\na = '\xd2\x9b\xd2\x93\xe2\x80\x9a'\n",
        },
        .{
            .raw = "# coding: koi8_u\na = '\x80\x81\x82'\n",
            .expected = "# coding: koi8_u\na = '\xe2\x94\x80\xe2\x94\x82\xe2\x94\x8c'\n",
        },
        .{
            .raw = "# coding: kz1048\na = '\x80\x81\x82'\n",
            .expected = "# coding: kz1048\na = '\xd0\x82\xd0\x83\xe2\x80\x9a'\n",
        },
        .{
            .raw = "# coding: mac_arabic\na\xa0\xbd\xa0\xa7\x80\x81\x82\xa7\n",
            .expected = "# coding: mac_arabic\na = '\xc3\x84\xc2\xa0\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_croatian\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_croatian\na = '\xc3\x84\xc3\x85\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_cyrillic\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_cyrillic\na = '\xd0\x90\xd0\x91\xd0\x92'\n",
        },
        .{
            .raw = "# coding: mac_farsi\na\xa0\xbd\xa0\xa7\x80\x81\x82\xa7\n",
            .expected = "# coding: mac_farsi\na = '\xc3\x84\xc2\xa0\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_greek\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_greek\na = '\xc3\x84\xc2\xb9\xc2\xb2'\n",
        },
        .{
            .raw = "# coding: mac_iceland\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_iceland\na = '\xc3\x84\xc3\x85\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_latin2\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_latin2\na = '\xc3\x84\xc4\x80\xc4\x81'\n",
        },
        .{
            .raw = "# coding: mac_roman\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_roman\na = '\xc3\x84\xc3\x85\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_romanian\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_romanian\na = '\xc3\x84\xc3\x85\xc3\x87'\n",
        },
        .{
            .raw = "# coding: mac_turkish\na = '\x80\x81\x82'\n",
            .expected = "# coding: mac_turkish\na = '\xc3\x84\xc3\x85\xc3\x87'\n",
        },
        .{
            .raw = "# coding: palmos\na = '\x80\x81\x82'\n",
            .expected = "# coding: palmos\na = '\xe2\x82\xac\xc2\x81\xe2\x80\x9a'\n",
        },
        .{
            .raw = "# coding: ptcp154\na = '\x80\x81\x82'\n",
            .expected = "# coding: ptcp154\na = '\xd2\x96\xd2\x92\xd3\xae'\n",
        },
        .{
            .raw = "# coding: raw_unicode_escape\na = 'caf\xe9\\u65e5\\u672c\\u8a9e'\n",
            .expected = "# coding: raw_unicode_escape\n" ++
                "a = 'caf\xc3\xa9\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e'\n",
        },
        .{
            .raw = "# coding: shift_jis\na = '\x82\xa0\xb1'\n",
            .expected = "# coding: shift_jis\na = '\xe3\x81\x82\xef\xbd\xb1'\n",
        },
        .{
            .raw = "# coding: shift_jis_2004\na = '\x82\xa0\xb1\x98s'\n",
            .expected = "# coding: shift_jis_2004\n" ++
                "a = '\xe3\x81\x82\xef\xbd\xb1\xf0\xa0\xae\x9f'\n",
        },
        .{
            .raw = "# coding: shift_jisx0213\na = '\x82\xa0\xb1\xfcZ'\n",
            .expected = "# coding: shift_jisx0213\na = '\xe3\x81\x82\xef\xbd\xb1\xe9\xac\x9d'\n",
        },
        .{
            .raw = "# coding: tis_620\na = '\x80\x81\x82'\n",
            .expected = "# coding: tis_620\na = '\xc2\x80\xc2\x81\xc2\x82'\n",
        },
        .{
            .raw = "# coding: unicode_escape\na = 'caf\\xe9\\u65e5\\u672c\\u8a9e'\\n",
            .expected = "# coding: unicode_escape\n" ++
                "a = 'caf\xc3\xa9\xe6\x97\xa5\xe6\x9c\xac\xe8\xaa\x9e'\n",
        },
        .{
            .raw = "# coding: utf_7\na = 'caf+AOkAK9g93gA'\n",
            .expected = "# coding: utf_7\na = 'caf\xc3\xa9+\xf0\x9f\x98\x80'\n",
        },
    };

    var storage: [256]u8 = undefined;

    for (samples) |sample| {
        var text: Buffer = .init_storage(&storage);

        try text.push(sample.raw);
        try decode(&text);
        try std.testing.expectEqualStrings(sample.expected, text.const_slice());
    }
}

test {
    _ = @import("encoding/charmap.zig");
    _ = @import("encoding/chinese.zig");
    _ = @import("encoding/japanese.zig");
    _ = @import("encoding/korean.zig");
    _ = @import("encoding/special.zig");
    _ = @import("encoding/writer.zig");
}
