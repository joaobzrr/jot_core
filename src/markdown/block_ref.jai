NODE_KIND_BLOCK_REFERENCE :: #run Jaidown.register_node_type();

Block_Reference_Node :: struct {
    #as using base: Jaidown.Node;
    type = .INLINE;
    kind = NODE_KIND_BLOCK_REFERENCE;

    block_id: string;
}

parse_block_reference :: (scanner: *Jaidown.Inline_Scanner, parser: *Jaidown.Parser) -> *Jaidown.Node {
    savepoint := Jaidown.save(scanner);

    start_col := scanner.col;

    // Check for opening "(("
    Jaidown.advance(scanner);
    if Jaidown.at_end(scanner) || Jaidown.peek(scanner) != #char "(" {
        Jaidown.restore(*savepoint);
        return null;
    }
    Jaidown.advance(scanner);

    id_pos := scanner.pos;

    // Parse the identifier
    while !Jaidown.at_end(scanner) {
        c := Jaidown.peek(scanner);
        if !Jaidown.jaidown_is_alphanum(c) && c != #char "-" && c != #char "_" break;
        Jaidown.advance(scanner);
    }

    id_count := scanner.pos - id_pos;
    if !id_count {
        Jaidown.restore(*savepoint);
        return null;
    }

    // Check for closing "))"
    if Jaidown.at_end(scanner) || Jaidown.peek(scanner) != #char ")" {
        Jaidown.restore(*savepoint);
        return null;
    }
    Jaidown.advance(scanner);

    if Jaidown.at_end(scanner) || Jaidown.peek(scanner) != #char ")" {
        Jaidown.restore(*savepoint);
        return null;
    }
    Jaidown.advance(scanner);

    node := Jaidown.make_node(Block_Reference_Node, scanner.line_num, start_col, end_column = scanner.col,, parser.allocator);
    node.block_id = slice(scanner.source, id_pos, id_count);

    return node;
}

block_reference_parser := Jaidown.Inline_Parser.{
    trigger = "(",
    parse = parse_block_reference
};
