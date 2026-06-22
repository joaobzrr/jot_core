open_paragraph :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    if line_info.blank || parent.kind == NODE_KIND_PARAGRAPH {
        return null, .NO_CHILDREN;
    }

    last_opened_node := get_last_opened_block(parser).node;
    if last_opened_node.kind == NODE_KIND_PARAGRAPH {
        return null, .NO_CHILDREN;
    }

    node := make_node(Paragraph_Node, scanner.line_num, scanner.col + 1,, parser.allocator);
    advance_to_nonspace(scanner, line_info);

    begin_line(*parser.line_builder, scanner);
    append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
    finish_line(parser, node);

    return node, .NO_CHILDREN;
}

continue_paragraph :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    line_info := scan_indent(scanner);
    if line_info.blank return .CLOSE;

    advance_to_nonspace(scanner, line_info);

    begin_line(*parser.line_builder, scanner);
    for slice(scanner.source, scanner.line_start, scanner.pos - scanner.line_start) {
        char := ifx it == #char ">" then #char " " else it;
        append(*parser.line_builder, char);
    }
    append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
    finish_line(parser, node);

    return .CONTINUE | .NO_CHILDREN;
}

close_paragraph :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    node.end_line   = scanner.line_num - 1;
    node.end_column = parser.last_line_length + 1;
}

default_paragraph_parser :: Block_Parser.{
    open = open_paragraph,
    continue_ = continue_paragraph,
    close = close_paragraph,
    can_interrupt_paragraph = false
};
