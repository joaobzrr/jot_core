open_list_item :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    if parent.kind != NODE_KIND_LIST {
        return null, .HAS_CHILDREN;
    }

    line_info := scan_indent(scanner);

    data: List_Data;
    data.marker_offset = line_info.indent;

    start_column := scanner.col + 1;
    advance_to_nonspace(scanner, line_info);

    if !scan_list_marker(scanner, *data) {
        return null, .HAS_CHILDREN;
    }

    measure_list_indent(parser, scanner, *data);

    node := make_node(List_Item_Node, scanner.line_num, start_column,, parser.allocator);
    node.data = data;

    list_context := create_list_context(parser);
    list_context.seen_empty_list_item_with_blank_lines = false;

    return node, .HAS_CHILDREN;
}

continue_list_item :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    list := cast(*List_Item_Node, node);

    line_info := scan_indent(scanner);
    if line_info.indent >= list.marker_offset + list.padding {
        advance_columns(scanner, list.marker_offset + list.padding);
        return .CONTINUE | .HAS_CHILDREN;
    }

    if line_info.blank && node.first_child {
        advance_to_nonspace(scanner, line_info);
        return .CONTINUE | .HAS_CHILDREN;
    }

    return .CLOSE;
}

close_list_item :: (node: *Node, scanner: *Block_Scanner, parser: *Parser)  {
    if !node.last_child return;

    node.end_line   = node.last_child.end_line;
    node.end_column = node.last_child.end_column;

    // TODO: Do we really want to do this here?
    node.parent.end_line   = node.end_line;
    node.parent.end_column = node.end_column;
}

default_list_item_parser :: Block_Parser.{
    trigger = "-+*0123456789",
    open = open_list_item,
    continue_ = continue_list_item,
    close = close_list_item,
    can_interrupt_paragraph = true
};
