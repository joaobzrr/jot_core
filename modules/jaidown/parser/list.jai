list_context_key :: #run register_context_key();

List_Context :: struct {
    seen_empty_list_item_with_blank_lines: bool;
}

get_list_context :: inline (parser: *Parser) -> *List_Context {
    return context_get(parser, list_context_key, List_Context);
}

create_list_context :: inline (parser: *Parser) -> *List_Context {
    return context_create(parser, list_context_key, List_Context);
}

clear_list_context :: inline (parser: *Parser) {
    return context_clear(parser, list_context_key);
}

open_list :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    savepoint := save(scanner);
    defer restore(*savepoint);

    line_info := scan_indent(scanner);

    data: List_Data;
    data.marker_offset = line_info.indent;

    start_column := scanner.col + 1;
    advance_to_nonspace(scanner, line_info);

    if !scan_list_marker(scanner, *data) {
        return null, .HAS_CHILDREN;
    }

    if parent.kind == NODE_KIND_LIST && lists_match(cast(*List_Node, parent).data, data) {
        return null, .HAS_CHILDREN;
    }

    last_opened_node := get_last_opened_block(parser).node;
    if last_opened_node.kind == NODE_KIND_PARAGRAPH && last_opened_node.parent == parent {
        // Empty list items cannot interrupt paragraphs.
        if line_info.nonspace_pos + data.marker_length >= scanner.line_end {
            return null, .HAS_CHILDREN;
        }
        // An ordered list can interrupt a paragraph only if it starts with 1.
        if data.ordered && data.start != 1 {
            return null, .HAS_CHILDREN;
        }
    }

    measure_list_indent(parser, scanner, *data);

    node := make_node(List_Node, scanner.line_num, start_column,, parser.allocator);
    node.data = data;

    list_context := create_list_context(parser);
    list_context.seen_empty_list_item_with_blank_lines = false;

    return node, .HAS_CHILDREN;
}

continue_list :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) -> Block_Parser_Status {
    list := cast(*List_Node, node);

    last_item := cast(*List_Item_Node, list.last_child);
    last_item_is_empty := !last_item.first_child;

    line_info := scan_indent(scanner);

    if line_info.blank {
        list.flags |= .LIST_LAST_LINE_BLANK;
        if last_item_is_empty {
            create_list_context(parser).seen_empty_list_item_with_blank_lines = true;
        }
        return .CONTINUE | .HAS_CHILDREN;
    }
    list.flags &= ~.LIST_LAST_LINE_BLANK;

    savepoint := save(scanner);
    defer restore(*savepoint);

    advance_to_nonspace(scanner, line_info);

    required_indent := last_item.marker_offset + last_item.padding;
    list_context := get_list_context(parser);

    should_check_marker := line_info.indent < 4 && (line_info.indent < required_indent || last_item_is_empty || (list_context && list_context.seen_empty_list_item_with_blank_lines));
    if should_check_marker {
        data: List_Data;
        if try(scan_list_marker(scanner, *data), lookahead = true) {
            if lists_match(list.data, data) {
                if !try(scan_thematic_break(scanner, parser)) {
                    if list_context list_context.seen_empty_list_item_with_blank_lines = false;
                    return .CONTINUE | .HAS_CHILDREN;
                }
            }
            return .CLOSE;
        }
    }

    if !last_item_is_empty && line_info.indent < required_indent {
        return .CLOSE;
    }

    if list_context && list_context.seen_empty_list_item_with_blank_lines {
        return .CLOSE;
    }

    return .CONTINUE | .HAS_CHILDREN;
}

close_list :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    if node.last_child {
        node.end_line   = node.last_child.end_line;
        node.end_column = node.last_child.end_column;
    }

    list := cast(*List_Node, node);
    list.tight = true;

    item := list.first_child;
    while item {
        if item != list.first_child && precedes_blank_line(item) {
            list.tight = false;
            return;
        }

        child := item.first_child;
        if child  child = child.next;
        while child {
            if precedes_blank_line(child) {
                list.tight = false;
                return;
            }
            child = child.next;
        }

        item = item.next;
    }
}

scan_list_marker :: (scanner: *Block_Scanner, data: *List_Data) -> bool {
    char := peek(scanner);
    if is_any(char, "-*+") {
        advance(scanner);

        if !at_eol(scanner) && !is_space(peek(scanner)) {
            return false;
        }

        data.marker_char   = char;
        data.marker_length = 1;

        return true;
    }

    digits_pos := scanner.pos;
    while match_if(scanner, is_digit) {}

    digits := slice(scanner.source, digits_pos, scanner.pos - digits_pos);
    if digits.count < 1 || digits.count > 9 return false;

    char = peek(scanner);
    if is_any(char, ".)") {
        advance(scanner);

        if !at_eol(scanner) && !is_space(peek(scanner)) {
            return false;
        }

        data.marker_char   = char;
        data.marker_length = digits.count + 1;
        data.start         = to_integer(digits);
        data.ordered       = true;

        return true;
    }

    return false;
}

measure_list_indent :: (parser: *Parser, scanner: *Block_Scanner, data: *List_Data) {
    savepoint := save(scanner);
    saved_col := scanner.col;

    indent := 0;
    while indent < 5 && is_space_or_tab(peek(scanner)) {
        advance_columns(scanner);
        indent = scanner.col - saved_col;
    }

    if indent >= 1 && indent < 5 && !at_eol(scanner) {
        data.padding = data.marker_length + indent;
        return;
    }

    restore(*savepoint);
    if indent > 0 advance_columns(scanner);

    data.padding = data.marker_length + 1;
}

lists_match :: inline (a: List_Data, b: List_Data) -> bool {
    return a.ordered == b.ordered && a.marker_char == b.marker_char;
}

default_list_parser :: Block_Parser.{
    trigger = "-+*0123456789",
    open = open_list,
    continue_ = continue_list,
    close = close_list,
    can_interrupt_paragraph = true
};
