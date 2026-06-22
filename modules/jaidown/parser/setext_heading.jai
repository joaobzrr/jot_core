setext_heading_context_key :: #run register_context_key();

Setext_Heading_Context :: struct {
    paragraph: *Node;
}

get_setext_context :: (parser: *Parser) -> *Setext_Heading_Context {
    return context_get(parser, setext_heading_context_key, Setext_Heading_Context);
}

create_setext_context :: (parser: *Parser) -> *Setext_Heading_Context {
    return context_create(parser, setext_heading_context_key, Setext_Heading_Context);
}

clear_setext_context :: (parser: *Parser) {
    context_clear(parser, setext_heading_context_key);
}

open_setext_heading :: (parent: *Node, scanner: *Block_Scanner, parser: *Parser) -> *Node, Block_Parser_Status {
    paragraph := get_last_opened_block(parser).node;
    if paragraph.kind != NODE_KIND_PARAGRAPH || paragraph.parent != parent {
        return null, .NO_CHILDREN;
    }

    line_info := scan_indent(scanner);
    advance_to_nonspace(scanner, line_info);

    level, ok := scan_setext_heading(scanner);
    if !ok return null, .NO_CHILDREN;

    node := New(Heading_Node,, parser.allocator);
    node.level    = level;
    node.position = paragraph.position;

    setext_context := create_setext_context(parser);
    setext_context.paragraph = paragraph;

    return node, .NO_CHILDREN | .REQUIRES_PARAGRAPH;
}

close_setext_heading :: (node: *Node, scanner: *Block_Scanner, parser: *Parser) {
    node.end_line   = scanner.line_num - 1;
    node.end_column = parser.last_line_length;

    setext_context := get_setext_context(parser);
    clear_setext_context(parser);

    paragraph := setext_context.paragraph;
    node.lines = paragraph.lines;
    if precedes_blank_line(paragraph) {
        set_precedes_blank_line(node, true);
    }
    replace_child(paragraph, node);
}

scan_setext_heading :: (scanner: *Block_Scanner) -> (level: u8 = 0, ok := false) {
    char := peek(scanner);
    if !is_any(char, "=-") return;

    while match(scanner, char) {}

    while !at_eol(scanner) {
        c := peek(scanner);
        if !is_space_or_tab(c) return;
        advance(scanner);
    }

    level := ifx char == #char "=" then 1 else 2;

    return xx level, true;
}

default_setext_heading_parser :: Block_Parser.{
    trigger = "-=",
    open = open_setext_heading,
    close = close_setext_heading,
    can_interrupt_paragraph = true
};
