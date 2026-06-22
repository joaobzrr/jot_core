parse_emphasis :: (scanner: *Inline_Scanner, parser: *Parser) -> *Node {
    delim := scan_delimiter(scanner, parser, peek(scanner), *default_emphasis_delimiter_processor);
    push_delimiter(parser, delim);
    return delim;
}

emphasis_is_delimiter :: (char: u8) -> bool {
    return is_any(char, "*_");
}

emphasis_resolve :: (parser: *Parser, opener: *Delimiter, closer: *Delimiter) -> *Node {
    if opener.char != closer.char return null;

    consumes := calculate_consumption(opener, closer);
    if consumes <= 0 return null;

    node := make_node(Emphasis_Node, opener.line_num, opener.col, end_column = closer.col + closer.original_length,, parser.allocator);
    node.is_strong = consumes > 1;

    consume_characters(opener, consumes);
    consume_characters(closer, consumes);

    return node;
}

default_emphasis_parser :: Inline_Parser.{
    trigger = "*_",
    parse = parse_emphasis
};

default_emphasis_delimiter_processor :: Delimiter_Processor.{
    is_delimiter = emphasis_is_delimiter,
    resolve = emphasis_resolve
};
