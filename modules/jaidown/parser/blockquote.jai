open_blockquote :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    node := make_node(Blockquote_Node, scanner.line_num, line_info.nonspace_pos + 1,, parser.allocator);

    advance_to_nonspace(scanner, line_info);
    advance(scanner);

    if is_space_or_tab(peek(scanner)) {
        advance_columns(scanner);
    }

    return node, .HAS_CHILDREN;
}

continue_blockquote :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    line_info := scan_indent(scanner);
    if line_info.indent > 3 || line_info.blank || scanner.source[line_info.nonspace_pos] != #char ">" {
        return .CLOSE;
    }

    advance_to_nonspace(scanner, line_info);
    advance(scanner);

    if is_space_or_tab(peek(scanner)) {
        advance_columns(scanner);
    }

    return .CONTINUE | .HAS_CHILDREN;
}

close_blockquote :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    node.end_line   = scanner.line_num - 1;
    node.end_column = parser.last_line_length;
}

default_blockquote_parser :: Block_Parser.{
    trigger = ">",
    open = open_blockquote,
    continue_ = continue_blockquote,
    close = close_blockquote,
    can_interrupt_paragraph = true
};
