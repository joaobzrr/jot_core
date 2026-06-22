Delimiter :: struct {
    #as using base: Node;

    processor:          *Delimiter_Processor;
    previous_delimiter: *Delimiter;
    next_delimiter:     *Delimiter;
    pos:                s64;
    col:                s64;
    line_num:           s64;
    length:             s64;
    original_length:    s64;
    char:               u8;
    can_open:           bool;
    can_close:          bool;
}

Delimiter_Processor :: struct {
    is_delimiter: #type (char: u8) -> bool;
    resolve:      #type (parser: *Parser, opener: *Delimiter, closer: *Delimiter) -> *Node;
}

push_delimiter :: (parser: *Parser, delimiter: *Delimiter) {
    last := parser.last_delimiter;
    parser.last_delimiter = delimiter;

    if last {
        last.next_delimiter      = delimiter;
        delimiter.previous_delimiter = last;
    }
}

remove_delimiter :: (parser: *Parser, delim: *Delimiter) {
    prev := delim.previous_delimiter;
    next := delim.next_delimiter;

    if prev  prev.next_delimiter      = next;
    if next  next.previous_delimiter  = prev;

    if !next {
        parser.last_delimiter = prev;
        if prev  prev.next_delimiter = null;
    }
}

// NOTE: This function is susceptible to pathological inputs (O(N^2) complexity)
// as it scans back to the bottom of the delimiter stack for every closer.
resolve_delimiters :: (parser: *Parser, bottom: *Delimiter) {
    closer: *Delimiter;
    delim := parser.last_delimiter;
    while delim && delim != bottom {
        closer = delim;
        delim = delim.previous_delimiter;
    }

    while closer {
        if !closer.can_close {
            closer = closer.next_delimiter;
            continue;
        }

        Match :: struct {
            node:   *Node;
            opener: *Delimiter;
        }

        node:    *Node;
        opener:  *Delimiter;

        delim := closer.previous_delimiter;
        while delim && delim != bottom {
            if delim.can_open && delim.processor == closer.processor {
                node = delim.processor.resolve(parser, delim, closer);
                if node {
                    opener = delim;
                    break;
                }
            }
            delim = delim.previous_delimiter;
        }

        if !node {
            next_closer := closer.next_delimiter;
            if !closer.can_open {
                remove_delimiter(parser, closer);
            }
            closer = next_closer;
            continue;
        }

        child := opener.next;
        while child && child != closer {
            next := child.next;
            append_child(node, child);
            child = next;
        }
        insert_after(opener, node);

        d := opener.next_delimiter;
        while d && d != closer {
            next := d.next_delimiter;
            remove_delimiter(parser, d);
            d = next;
        }

        if !opener.length {
            remove_delimiter(parser, opener); 
        }

        if !closer.length {
            next := closer.next_delimiter;
            remove_delimiter(parser, closer);
            closer = next;
        }
    }

    // Remove remaining delimiters in range
    while parser.last_delimiter && parser.last_delimiter != bottom {
        remove_delimiter(parser, parser.last_delimiter);
    }
}

// TODO: Add test
scan_delimiter :: (scanner: *Inline_Scanner, parser: *Parser, delim_char: u8, processor: *Delimiter_Processor) -> *Delimiter {
    before_char: u32 = #char "\n";
    if scanner.pos > 0 {
        // Step back to the start of UTF-8 sequence.
        back := scanner.pos - 1;
        while back > 0 && (scanner.source[back] >> 6) == 2 {
            back -= 1;
        }

        cp, _, res := character_utf8_to_utf32(scanner.source.data + back, scanner.source.count - back);
        if res != .CONVERSION_OK cp = #char "\n";

        before_char = cp;
    }

    delim_pos := scanner.pos;
    delim_col := scanner.col;
    while match(scanner, delim_char) {}

    delim_string := slice(scanner.source, delim_pos, scanner.pos - delim_pos);
    delim_count  := delim_string.count;

    after_char, _, res := character_utf8_to_utf32(scanner.source.data + scanner.pos, scanner.source.count - scanner.pos);
    if res != .CONVERSION_OK after_char = #char "\n";

    left_flanking  := delim_count > 0 && !unicode_is_space(after_char)  && (!unicode_is_punct_or_symbol(after_char)  || unicode_is_space(before_char) || unicode_is_punct_or_symbol(before_char));
    right_flanking := delim_count > 0 && !unicode_is_space(before_char) && (!unicode_is_punct_or_symbol(before_char) || unicode_is_space(after_char)  || unicode_is_punct_or_symbol(after_char));

    can_open  := false;
    can_close := false;

    if delim_char == #char "_" {
        can_open  = left_flanking  && (!right_flanking || unicode_is_punct_or_symbol(before_char));
        can_close = right_flanking && (!left_flanking  || unicode_is_punct_or_symbol(after_char));
    } else {
        can_open  = left_flanking;
        can_close = right_flanking;
    }

    delimiter := New(Delimiter,, parser.allocator);
    delimiter.kind = NODE_KIND_TEXT;
    delimiter.lines.allocator = parser.allocator;

    content := slice(scanner.source, scanner.pos - delim_count, delim_count);
    array_add(*delimiter.lines, content);

    delimiter.processor = processor;
    delimiter.char = delim_char;
    delimiter.can_open = can_open;
    delimiter.can_close = can_close;
    delimiter.pos = delim_pos;
    delimiter.col = delim_col;
    delimiter.line_num = scanner.line_num;
    delimiter.length = content.count;
    delimiter.original_length = delimiter.length;

    return delimiter;
}

calculate_consumption :: (opener: *Delimiter, closer: *Delimiter) -> int {
	if (opener.can_close || closer.can_open) && (opener.original_length + closer.original_length) % 3 == 0 && closer.original_length % 3 != 0 {
        return 0;
	}

	if opener.length >= 2 && closer.length >= 2 {
        return 2;
	}

    return 1;
}

consume_characters :: (delimiter: *Delimiter, count: int) {
    delimiter.length -= count;
    delimiter.lines[0].count -= count;

    // NOTE: For closers, we might need to add the consumed
    // count to start_column instead.
    delimiter.end_column -= count;
}
