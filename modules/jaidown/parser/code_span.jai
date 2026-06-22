parse_code_span :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    start_pos    := scanner.pos;
    start_column := scanner.col;

    while match(scanner, #char "`") {}
    content_start := scanner.pos;

    ticks := slice(scanner.source, start_pos, scanner.pos - start_pos);

    // If no closing ticks found, treat the opener as plain text.
    closed := try(scan_backtick_closer(parser, scanner, ticks.count));
    if !closed {
        return make_node(Text_Node, scanner.line_num, start_column, end_column = start_column + ticks.count, first_line = ticks,, parser.allocator);
    }

    content_end := scanner.pos - ticks.count;
    raw_content := slice(scanner.source, content_start, content_end - content_start);
    content     := copy_string(raw_content,, parser.allocator);
    normalize_code_span_content(*content);

    node := make_node(Code_Span_Node, scanner.line_num, start_column, end_column = scanner.col,, parser.allocator);

    text := New(Text_Node,, parser.allocator);
    text.position = node.position;
    append_child(node, text);

    array_add(*text.lines, content);

    adjust_newlines(parser, scanner, node, raw_content);

    return node;
}

scan_backtick_closer :: (using parser: *Parser, using scanner: *Inline_Scanner, opener_length: s64) -> (ok := false) {
    if opener_length > MAX_BACKTICK_LENGTH return;

    // Return if we already know there's no closer.
    if backticks_exhausted && last_backtick_positions[opener_length] <= pos return;

    while !at_end(scanner) {
        if peek(scanner) != #char "`" {
            advance(scanner);
            continue;
        }

        backticks_pos := scanner.pos;
        while match(scanner, #char "`") {}

        backticks := slice(scanner.source, backticks_pos, scanner.pos - backticks_pos);
        if backticks.count <= MAX_BACKTICK_LENGTH {
            parser.last_backtick_positions[backticks.count] = pos - opener_length;
        }

        if backticks.count == opener_length return true;
    }

    // Got through whole source without finding closer.
    backticks_exhausted = true;
    return;
}

// TODO: Rewrite this using a String_Builder.
normalize_code_span_content :: (s: *string) {
    read := 0;
    write := 0;
    has_nonspace := false;

    while read < s.count {
        char := s.data[read];

        if char == #char "\n" || char == #char "\r" {
            s.data[write] = #char " ";
            write += 1;

            if char == #char "\r" && read + 1 < s.count && s.data[read + 1] == #char "\n" {
                read += 1;
            }
        } else {
            if char != #char " " {
                has_nonspace = true;
            }
            s.data[write] = char;
            write += 1;
        }

        read += 1;
    }

    if has_nonspace && write > 1 && s.data[0] == #char " " && s.data[write - 1] == #char " " {
        advance(s);
        s.count -= 1;
    }
}

default_code_span_parser :: Inline_Parser.{
    trigger = "`",
    parse = parse_code_span
};
