open_atx_heading :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    advance_to_nonspace(scanner, line_info);

    start_column := scanner.pos + 1;

    level := scan_atx_heading_start(scanner);
    if !level return null, .NO_CHILDREN;

    node := make_node(Heading_Node, scanner.line_num, start_column, content_column = scanner.pos + 1,, parser.allocator);
    node.level = level;

    begin_line(*parser.line_builder, scanner);

    // Remove closing sequence
    rest := trim_right(slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));

    i := rest.count;
    while i > 0 && rest[i - 1] == #char "#" i -= 1;

    if i < rest.count && i > 0 && is_space_or_tab(rest[i - 1]) {
        rest.count = i - 1; // Remove closing sequence (including preceding space)
    } else if i == 0 && rest.count > 0 {
        rest.count = 0;     // Rest is all # characters (closing sequence only)
    }

    append(*parser.line_builder, trim(rest));
    finish_line(parser, node);

    return node, .NO_CHILDREN;
}

close_atx_heading :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    parser.last_line_length += node.end_column;

    node.end_line   = scanner.line_num - 1;
    node.end_column = parser.last_line_length;
}

scan_atx_heading_start :: (scanner: *Block_Scanner) -> (level: u8 = 0) {
    hashes_pos := scanner.pos;
    while match(scanner, #char "#") {}

    hashes := slice(scanner.source, hashes_pos, scanner.pos - hashes_pos);
    if hashes.count < 1 || hashes.count > 6 return;

    if is_space_or_tab(peek(scanner)) {
        while match_if(scanner, is_space_or_tab) {}
        return xx hashes.count;
    }

    if at_eol(scanner) {
        return xx hashes.count;
    }

    return;
}

default_atx_heading_parser :: Block_Parser.{
    trigger = "#",
    open = open_atx_heading,
    close = close_atx_heading,
    can_interrupt_paragraph = true
};
