open_thematic_break :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    start_column := line_info.nonspace_pos + 1;
    advance_to_nonspace(scanner, line_info);

    if !scan_thematic_break(scanner, parser) return null, .NO_CHILDREN;

    node := make_node(Thematic_Break, scanner.line_num, start_column, end_column = scanner.source.count,, parser.allocator);
    return node, .NO_CHILDREN;
}

scan_thematic_break :: (scanner: *Block_Scanner, parser: *Parser) -> (ok := false) {
    marker := peek(scanner);
    if !is_any(marker, "*_-") return;

    count := 0;
    while !at_eol(scanner) {
        c := peek(scanner);
        if c == marker {
            count += 1;
        } else if !is_space_or_tab(c) {
            break;
        }
        advance(scanner);
    }

    if count < 3 || !at_eol(scanner) return;

    return ok = true;
}

default_thematic_break_parser :: Block_Parser.{
    trigger = "-*_",
    open = open_thematic_break,
    can_interrupt_paragraph = true
};
