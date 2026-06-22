NODE_KIND_BLOCK_ID :: #run Jaidown.register_node_type();

Block_ID_Node :: struct {
    #as using base: Jaidown.Node;
    type = .INLINE;
    kind = NODE_KIND_BLOCK_ID;

    value: string;
}

parse_block_id :: (scanner: *Jaidown.Inline_Scanner, parser: *Jaidown.Parser) -> *Jaidown.Node {
    savepoint := Jaidown.save(scanner);
    Jaidown.advance(scanner);

    start_pos := scanner.pos;
    start_col := scanner.col;

    while !Jaidown.at_end(scanner) {
        c := Jaidown.peek(scanner);
        if !Jaidown.jaidown_is_alphanum(c) && c != #char "-" && c != #char "_" break;
        Jaidown.advance(scanner);
    }

    id_count := scanner.pos - start_pos;
    if !id_count {
        Jaidown.restore(*savepoint);
        return null;
    }

    node := Jaidown.make_node(Block_ID_Node, scanner.line_num, start_col, end_column = scanner.col,, parser.allocator);
    node.value = slice(scanner.source, start_pos, id_count);

    return node;
}

block_id_parser := Jaidown.Inline_Parser.{
    trigger = "^",
    parse = parse_block_id
};
