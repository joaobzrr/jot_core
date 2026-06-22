NODE_KIND_IDENTIFIER :: #run register_node_type();

Identifier_Node :: struct {
    #as using base: Node;
    type = .INLINE;
    kind = NODE_KIND_IDENTIFIER;

    name: string;
}

parse_identifier :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    savepoint := save(scanner);
    advance(scanner);

    start_pos := scanner.pos;
    start_col := scanner.col;

    while !at_end(scanner) {
        c := peek(scanner);
        if !jaidown_is_alphanum(c) && c != #char "-" && c != #char "_" break;
        advance(scanner);
    }

    id_count := scanner.pos - start_pos;
    if !id_count {
        restore(*savepoint);
        return null;
    }

    node := make_node(Identifier_Node, scanner.line_num, start_col, end_column = scanner.col,, parser.allocator);
    node.name = slice(scanner.source, start_pos, id_count);

    return node;
}

identifier_parser := Inline_Parser.{
    trigger = "^",
    parse = parse_identifier
};
