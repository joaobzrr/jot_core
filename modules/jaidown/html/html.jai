// Converts HTML-encoded entities in a string back to their literal characters.
html_unescape :: (input: string) -> string {
    builder: String_Builder;
    i := 0;

    while i < input.count {
        c := input[i];
        if input[i] != #char "&" {
            append(*builder, c);
            i += 1;
            continue;
        }

        i += 1;
        if i >= input.count {
            append(*builder, #char "&");
            break;
        }

        unescaped, adv := html_unescape_entity(input, i);
        if adv {
            append(*builder, unescaped);
            i += adv;
            continue;
        }

        append(*builder, #char "&");
    }

    return builder_to_string(*builder);
}

// Unescapes a single HTML entity (numeric or named) and returns the character
// and the advance.
html_unescape_entity :: (input: string, offset: s64) -> (char := "", adv: s64 = 0) {
    if offset >= input.count || input.count - offset < 3 return;

    // Numeric entity: &#... or &#x...
    if input[offset] == #char "#" {
        i := offset + 1;

        base: u32 = 10;
        start := i;
        if input[i] == #char "x" || input[i] == #char "X" {
            base = 16;
            start += 1;
        }

        i = start;

        codepoint: u32;
        while i < input.count {
            c := input[i];

            valid := ifx base == 10 then jaidown_is_digit(c) else is_hex_digit(c);
            if !valid break;

            digit := ifx base == 10 then (c - #char "0") else hex_digit_to_int(c);
            codepoint = codepoint * base + digit;

            if codepoint >= UNICODE_MAX_CODEPOINT {
                codepoint = UNICODE_MAX_CODEPOINT;
            }

            i += 1;
        }

        digit_count := i - start;
        max_digits := ifx base == 10 then 7 else 6;

        if i < input.count && digit_count >= 1 && digit_count <= max_digits && input[i] == #char ";" {
            if !codepoint || (codepoint >= UNICODE_SURROGATE_START && codepoint < UNICODE_SURROGATE_END) || codepoint >= UNICODE_MAX_CODEPOINT {
                codepoint = UNICODE_REPLACEMENT_CHAR;
            }

            char := character_utf32_to_utf8(codepoint);
            return char, i - offset + 1;
        }

        return;
    }

    // Named entity: &amp;, &quot;, etc.
    for offset..input.count-1 {
        c := input[it];
        if c == #char " " break;
        if c == #char ";" {
            name := slice(input, offset, it - offset);
            ptr, len, found := html_lookup_entity(name);
            if found {
                char := string.{len, ptr};
                return char, it - offset + 1;
            }
            break;
        }
    }

    return;
}

// Escapes special HTML characters in a string (like <, >, &, etc.) for safe output.
html_escape :: (input: string, secure := false) -> string {
    builder: String_Builder;
    i := 0;

    while i < input.count {
        escape_id: u8;
        start := i;

        while i < input.count {
            escape_id = html_escape_lookup[input[i]];
            if escape_id break;

            i += 1;
        }

        // Copy regular characters.
        if i > start append(*builder, slice(input, start, i - start));

        // NOTE: Forward slash and apostrophe are only escaped in secure mode.
        if i < input.count && is_any(input[i], "/'") && !secure {
            append(*builder, input[i]);
        } else if escape_id {
            append(*builder, html_escapes[escape_id]);
        }

        i += 1;
    }

    return builder_to_string(*builder);
}

// Escapes a string for use in an HTML href attribute.
html_escape_href :: (input: string) -> string {
    hex_chars :: "0123456789ABCDEF";
    builder: String_Builder;

    for c: input {
        if href_safe_chars[c] {
            append(*builder, string.{1, *c});
        } else if c == #char "&" {
            append(*builder, "&amp;");
        } else if c == #char "'" {
            append(*builder, "&#x27;");
        } else {
            append(*builder, "%");
            append(*builder, string.{1, *hex_chars[(c >> 4) & 0xF]});
            append(*builder, string.{1, *hex_chars[c & 0xF]});
        }
    }

    return builder_to_string(*builder);
}

// Removes escape backslashes before punctuation characters in-place,
// collapsing sequences like `\!` into `!` while leaving other characters unchanged.
html_unescape_punct :: (s: *string) {
    read, write := 0;
    while read < s.count {
        c := s.data[read];

        if c == #char "\\" && read + 1 < s.count && jaidown_is_punct(s.data[read + 1]) {
            read += 1;
            c = s.data[read];
        }

        s.data[write] = c;

        write += 1;
        read += 1;
    }
    s.count = write;
}

#scope_file

hex_digit_to_int :: (c: u8) -> u32 {
    return ((c | 32) % 39) - 9;
}

html_escapes :: string.["", "&quot;", "&amp;", "&#39;", "&#47;", "&lt;", "&gt;"];

html_escape_lookup :: u8.[
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 2, 3, 0, 0, 0, 0, 0, 0, 0, 4,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 5, 0, 6, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
];

href_safe_chars :: u8.[
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 1, 0, 1, 1, 1, 0, 0, 1, 1, 1, 1, 1, 1, 1, 1,
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 1, 0, 1, 1, 1, 1, 1, 1, 1, 1, 1,
    1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 1,
    0, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1,
    1, 1, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
    0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
];
