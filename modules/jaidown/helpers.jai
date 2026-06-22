Savepoint :: struct(T: Type) {
    using state: T;
    pointer:    *T;
    committed:   bool;
}

save :: inline (pointer: *$T) -> Savepoint(T) {
    return Savepoint(T).{
        state   = pointer.*,
        pointer = pointer,
    };
}

commit :: inline (savepoint: *Savepoint) {
    savepoint.committed = true;
}

restore :: inline (savepoint: *Savepoint) {
    if !savepoint.committed {
        savepoint.pointer.* = savepoint.state;
        savepoint.committed = true;
    }
}

Prioritized :: struct(T: Type) {
    value:    T;
    priority: int;
}

align_of :: ($T: Type) -> int #expand {
    return #run -> int {
        info := type_info(struct{ p: u8; t: T; });
        return info.members[1].offset_in_bytes.(int);
    };
}

binary_search :: (array: []$T, target: $U, compare: #type (target: U, element: T) -> int) -> s64 {
    lo := 0;
    hi := array.count;

    while lo < hi {
        mid := lo + ((hi - lo) >> 1);
        element := array[mid];
        res := compare(target, element);

        if res < 0 {
            hi = mid;
        } else if res > 0 {
            lo = mid + 1;
        } else {
            return mid;
        }
    }

    return -1;
}

is_line_end_char :: inline (char: u8) -> bool {
    return is_any(char, "\r\n");
}

is_space_or_tab :: inline (char: u8) -> bool {
    return is_any(char, " \t");
}

is_blank :: (s: string) -> bool {
    for s if !is_space(it) return false;
    return true;
}

flag_exists :: inline (flags: $T, flag: T) -> bool {
    return (flags & flag) != 0;
}

slice :: inline (s: string, start: s64) -> string {
    return slice(s, start, s.count - start);
}

repeat :: (char: u8, width: s64) -> string {
    result: string;
    for 0..width-1 {
        result = tprint("%0%", result, string.{1, *char});
    }
    return result;
}

is_hex_digit :: inline (char: u8) -> bool {
    return is_digit(char) || (char >= #char "A" && char <= #char "F") || (char >= #char "a" && char <= #char "f");
}

ASCII_Char_Class_Flags :: enum_flags u8 {
    SPACE;
    PUNCT;
    DIGIT;
    ALPHA;
    CONTROL;
    SPECIAL;
    SMART;
}

jaidown_is_space :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .SPACE);
}

jaidown_is_alpha :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .ALPHA);
}

jaidown_is_digit :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .DIGIT);
}

jaidown_is_alphanum :: inline (char: u8) -> bool {
    return is_alpha(char) || is_digit(char);
}

jaidown_is_punct :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .PUNCT);
}

jaidown_is_control_char :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .CONTROL);
}

jaidown_is_special_char :: inline (char: u8) -> bool {
   return flag_exists(ascii_char_class[char], .SPECIAL);
}

jaidown_is_smart_char :: inline (char: u8) -> bool {
    return flag_exists(ascii_char_class[char], .SMART);
}

ascii_char_class :: ASCII_Char_Class_Flags.[
    16, 16, 16, 16, 16, 16, 16, 16, 16, 17, 49, 17, 17, 49, 16, 16,
    16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16, 16,
    01, 34, 66, 02, 02, 02, 34, 02, 02, 02, 34, 02, 02, 66, 66, 02,
    04, 04, 04, 04, 04, 04, 04, 04, 04, 04, 02, 02, 34, 02, 02, 02,
    02, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08,
    08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 34, 34, 34, 02, 34,
    34, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08,
    08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 08, 02, 02, 02, 02, 16,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
    00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00, 00,
];
