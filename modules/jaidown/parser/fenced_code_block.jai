open_fenced_code_block :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    line_info := scan_indent(scanner);
    fence_offset := line_info.nonspace_pos - scanner.pos;
    start_column := line_info.nonspace_pos + 1;

    advance_to_nonspace(scanner, line_info);

    fence := scan_open_code_fence(scanner);
    if !fence {
        return null, .NO_CHILDREN;
    }

    node := make_node(Code_Block_Node, scanner.line_num, start_column,, parser.allocator);
    node.fence_char   = fence[0];
    node.fence_length = min(fence.count, 255);
    node.fence_offset = cast(u8, fence_offset);

    begin_line(*parser.line_builder, scanner);
    append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
    finish_line(parser, node);

    return node, .NO_CHILDREN;
}

continue_fenced_code_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    code_block := cast(*Code_Block_Node, node);

    scan :: (scanner: *Block_Scanner, code_block: *Code_Block_Node) -> bool {
        line_info := scan_indent(scanner);
        if line_info.indent > 3 return false;

        advance_to_nonspace(scanner, line_info);
        return scan_close_code_fence(scanner, code_block);
    }

    if !try(scan(scanner, code_block)) {
        for 0 .. code_block.fence_offset - 1 {
            if !is_space_or_tab(peek(scanner)) break;
            advance_columns(scanner, 1);
        }

        begin_line(*parser.line_builder, scanner);
        append(*parser.line_builder, slice(scanner.source, scanner.pos, scanner.line_end - scanner.pos));
        finish_line(parser, node);

        return .CONTINUE | .NO_CHILDREN;
    }

    return .CLOSE;
}

close_fenced_code_block :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    code_block := cast(*Code_Block_Node, node);
 
    if node.lines.count > 0 {
        first_line := node.lines[0];

        i := 0;
        while i < first_line.count {
            if is_line_end_char(first_line[i]) break;
            if !is_space_or_tab(first_line[i]) break;
            i += 1;
        }

        info_end := i;
        while i < first_line.count {
            if is_space_or_tab(first_line[i])  break;
            i, info_end += 1;
        }

        if info_end > 0 {
            code_block.info = trim(slice(first_line, 0, info_end));
            code_block.info = html_unescape(code_block.info,, parser.allocator);
            html_unescape_punct(*code_block.info);
        }
    }

    array_ordered_remove_by_index(*node.lines, 0);

    node.end_line   = scanner.line_num;
    node.end_column = scanner.source.count;
}

scan_open_code_fence :: (scanner: *Block_Scanner) -> (fence := "") {
    fence_char := peek(scanner);
    if !is_any(fence_char, "`~") return;

    fence_pos := scanner.pos;
    while match(scanner, fence_char) {}

    fence := slice(scanner.source, fence_pos, scanner.pos - fence_pos);
    if fence.count < 3 return;

    savepoint := save(scanner);
    defer restore(*savepoint);

    while !at_eol(scanner) {
        char := peek(scanner);
        if fence_char == #char "`" && char == #char "`" return;
        advance(scanner);
    }

    return fence;
}

scan_close_code_fence :: (scanner: *Block_Scanner, code_block: *Code_Block_Node) -> bool {
    if peek(scanner) != code_block.fence_char return false;

    fence_pos := scanner.pos;
    while match(scanner, code_block.fence_char) {}

    fence := slice(scanner.source, fence_pos, scanner.pos - fence_pos);
    if fence.count < code_block.fence_length return false;

    while !at_eol(scanner) {
        if !match_if(scanner, is_space_or_tab) return false;
    }

    return true;
}

default_fenced_code_block_parser :: Block_Parser.{
    trigger = "~`",
    open = open_fenced_code_block,
    continue_ = continue_fenced_code_block,
    close = close_fenced_code_block,
    can_interrupt_paragraph = true
};
