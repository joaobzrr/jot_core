match :: inline (using scanner: *$T, char: u8) -> bool {
    matched := peek(scanner) == char;
    if matched {
        advance(scanner);
        return true;
    }
    return false;
}

match_any :: inline (using scanner: *$T, chars: string) -> u8 {
    for chars {
        if peek(scanner) == it {
            advance(scanner);
            return it;
        }
    }
    return 0;
}

match_string :: inline (using scanner: *$T, s: string) -> bool {
    for s {
        if peek(scanner) != it return false;
        advance(scanner);
    }
    return true;
}

match_if :: (scanner: *$T, predicate: #type (c: u8) -> bool) -> bool {
    c := peek(scanner);
    matched := predicate(c);
    if matched {
        advance(scanner);
        return true;
    }
    return false;
}

Block_Scanner :: struct {
    source: string;
    pos:    s64;

    line_start: s64;
    line_end:   s64;
    line_num:   s64;

    col:      s64;
    tab_fill: s64;

    info:       Line_Info;
    info_valid: bool;
}

init :: (scanner: *Block_Scanner, source: string) {
    scanner.source = source;
    advance_line(scanner);
}

at_end :: inline (using scanner: *Block_Scanner) -> bool {
    return pos >= source.count;
}

at_eol :: inline (using scanner: *Block_Scanner) -> bool {
    return pos >= line_end;
}

peek :: inline (using scanner: *Block_Scanner) -> u8 {
    if at_eol(scanner) return 0;
    return source[pos];
}

peek_next :: inline (using scanner: *Block_Scanner) -> u8 {
    if pos + 1 >= line_end return 0;
    return source[pos + 1];
}

advance_line :: (using scanner: *Block_Scanner) {
    i := line_end;
    if i < source.count && source[i] == #char "\r"  i += 1;
    if i < source.count && source[i] == #char "\n"  i += 1;

    line_start = i;
    line_num  += 1;
    pos        = line_start;
    col        = 0;
    tab_fill   = 0;
    info_valid = false;

    while i < source.count && !is_line_end_char(source[i])  i += 1;
    line_end = i;
}

advance :: (using scanner: *Block_Scanner, count: s64 = 1) {
    assert(pos + count <= line_end);

    pos        = pos + count;
    col       += count;
    info_valid = false;
}

advance_to_nonspace :: inline (scanner: *Block_Scanner, info: Line_Info) {
    advance(scanner, info.nonspace_pos - scanner.pos);
}

advance_to_eol :: inline (using scanner: *Block_Scanner) {
    pos        = line_end;
    tab_fill   = 0;
    info_valid = false;
}

advance_columns :: (using scanner: *Block_Scanner, count: s64 = 1) {
    assert(tab_fill == 0 || peek(scanner) == #char "\t", "advance_columns: tab_fill > 0 but pos does not point at a tab byte. Was advance() called when advance_columns() should have been used?");

    info_valid = false;

    remaining := count;
    while remaining > 0 {
        if tab_fill > 0 {
            consume   := min(remaining, tab_fill);
            col       += consume;
            tab_fill  -= consume;
            remaining -= consume;
            if tab_fill == 0  pos += 1;
        } else {
            if pos >= line_end  break;
            ch := source[pos];
            if ch == #char "\t" {
                width := tab_width(col);
                if width <= remaining {
                    pos       += 1;
                    col       += width;
                    remaining -= width;
                } else {
                    tab_fill   = width - remaining;
                    col       += remaining;
                    remaining  = 0;
                }
            } else {
                pos       += 1;
                col       += 1;
                remaining -= 1;
            }
        }
    }
}

Line_Info :: struct {
    indent:       s64;
    nonspace_pos: s64;
    blank:        bool;
}

scan_indent :: (using scanner: *Block_Scanner) -> Line_Info {
    assert(tab_fill == 0 || (!at_end(scanner) && source[pos] == #char "\t"), "tab_fill > 0 but pos does not point at a tab byte. Was advance() called when advance_columns() should have been used?");
    if info_valid  return info;

    scan_pos := pos;
    scan_col := col + tab_fill;
    if tab_fill  scan_pos += 1;

    while scan_pos < line_end {
        ch := source[scan_pos];
        if ch == {
        case #char " ";
            scan_pos += 1;
            scan_col += 1;
        case #char "\t";
            scan_col += tab_width(scan_col);
            scan_pos += 1;
        case;
            break;
        }
    }

    info.nonspace_pos = scan_pos;
    info.indent       = scan_col - col;
    info.blank        = scan_pos >= line_end;
    info_valid        = true;

    return info;
}

tab_width :: inline (column: s64) -> s64 {
    return 4 - (column % 4);
}

Inline_Scanner :: struct {
    source:         string;
    pos:            s64;
    line_num:       s64;
    line_start:     s64;
    block_indent:   s64;
    col:            s64;
}

init :: (scanner: *Inline_Scanner, source: string, line_num: s64, block_indent: s64) {
    scanner.source       = source;
    scanner.pos          = 0;
    scanner.line_num     = line_num;
    scanner.line_start   = 0;
    scanner.block_indent = block_indent;
    scanner.col          = block_indent;
}

at_end :: inline (using scanner: *Inline_Scanner) -> bool {
    return pos >= source.count;
}

// TODO: Replace this with an actual implementation later.
at_eol :: inline (using scanner: *Inline_Scanner) -> bool {
    return at_end(scanner);
}

peek :: inline (using scanner: *Inline_Scanner) -> u8 {
    if at_end(scanner) return 0;
    return source[pos];
}

peek_next :: inline (using scanner: *Inline_Scanner) -> u8 {
    if pos + 1 >= source.count return 0;
    return source[pos + 1];
}

advance :: inline (using scanner: *Inline_Scanner, count: s64 = 1) {
    pos += count;
    col += count;
}

advance_line :: (using scanner: *Inline_Scanner) {
    line_num  += 1;
    line_start = scanner.pos;
    col        = block_indent;

    while match_if(scanner, is_space_or_tab) {}
}
