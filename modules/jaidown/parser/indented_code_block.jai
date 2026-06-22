open_indented_code_block :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    if line_info.indent < CODE_BLOCK_INDENT_WIDTH || line_info.blank {
        return null, .NO_CHILDREN;
    }

    last_opened_block := get_last_opened_block(parser);
    if last_opened_block.node.kind == NODE_KIND_PARAGRAPH {
        return null, .NO_CHILDREN;
    }

    advance_columns(scanner, CODE_BLOCK_INDENT_WIDTH);

    node := make_node(Code_Block_Node, scanner.line_num, line_info.nonspace_pos + 1,, parser.allocator);

    begin_line(*parser.line_builder, scanner);
    append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
    finish_line(parser, node);

    advance_to_eol(scanner);

    return node, .NO_CHILDREN;
}

continue_indented_code_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    line_info := scan_indent(scanner);

    is_indented := line_info.indent >= CODE_BLOCK_INDENT_WIDTH;
    if is_indented || line_info.blank {
        if is_indented {
            advance_columns(scanner, CODE_BLOCK_INDENT_WIDTH);
        } else {
            advance_to_eol(scanner);
        }

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
        finish_line(parser, node);

        return .CONTINUE | .NO_CHILDREN;
    }

    return .CLOSE;
}

close_indented_code_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    while node.lines.count > 0 {
        if is_blank(peek(node.lines)) {
            node.lines.count -= 1;
        } else {
            break;
        }
    }

    node.end_line   = scanner.line_num - 1;
    node.end_column = parser.last_line_length;
}

default_indented_code_block_parser :: Block_Parser.{
    open = open_indented_code_block,
    continue_ = continue_indented_code_block,
    close = close_indented_code_block,
    can_interrupt_paragraph = false,
    can_open_on_indented_line = true
};
